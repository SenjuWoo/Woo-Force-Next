--[[ Woo Force Next - Clash Watch director (Ikemen GO 1.0, Lua 5.1).

A cinematic AI-versus-AI watch mode. When a Clash Watch round reaches the fight, the director takes every
fighter (the Woo brain stands down: woo_brain.director = 'clash') and plays the fight as a chain of
directed scenes: speed rolls, clashes of coins with impact freezes, the winner's real move landing,
staggers, partner follow-ups, team resonance banners. The rules core (woo_clash_rules.lua) decides every
outcome and keeps the ledger; engine hits are the show and the life bars mirror the ledger. A fighter
whose ledger reaches 0 is knocked out for real, so wins, rounds and the test tools stay normal.

Teams:  up to 6 a side. Players 1-8 carry 4 a side; fighters 5 and 6 of a side ride the stage's attached
        slots (players 9-12): the director writes a copy of the chosen stage with attachedchar lines into
        woo/logs/ (the stage itself is never touched) and puts them on their side through the bridge.
Start:  main menu CLASH WATCH (two lore-matched teams of 6, picked for the viewer), CLASH WATCH PICK (the
        select screen; a short side is filled with lore matches, 1 vs 1 stays a duel), the command line
        flag -woo.clash 1 (run_match.py --clash), or a module that sets WOO_CLASH_FORCE = true.
        -woo.seed N (or WOO_CLASH_SEED) replays a fight. Test aids: WOO_CLASH_TEAMS = {{defs}, {defs}}
        fields exact teams, WOO_CLASH_AUTO = {size = n, seed = s} fields lore teams (command-line launch).
Bridge: data/woo_brain.zss, block "Clash director bridge" (maps _wc_*).
Fails open: any error logs " CLASH ERROR ", hands every fighter back and the round goes on as a normal
watch fight. Every scene has a tick budget; a stuck scene is cut and the ledger result still stands.
]]

local VERSION = '0.5.0'

local function req(name, path)
	local ok, m = pcall(require, name)
	if ok and type(m) == 'table' then return m end
	return dofile(path)
end
local R = req('external.mods.woo_clash_rules', 'external/mods/woo_clash_rules.lua')
local V = req('external.mods.woo_clash_show', 'external/mods/woo_clash_show.lua')
local Live = req('external.mods.woo_clash_live', 'external/mods/woo_clash_live.lua')

local D = {VERSION = VERSION, R = R, V = V, E = {}, owned = false, stats = {}}
woo_clash = D

-- Scenes run as coroutines, but Ikemen's Lua bindings read their arguments from the main Lua state, so an
-- engine call made inside a coroutine sees the wrong stack ("Argument 1 is not a number: thread"). Every
-- engine function this file uses goes through a proxy: on the main thread it is the function itself, inside
-- a scene it yields the call to the main loop, which runs it and resumes the scene with the results.
local yield = coroutine.yield
local running = coroutine.running
local CALL = {}
local function proxy(name)
	local f = _G[name]
	if type(f) ~= 'function' then return f end
	return function(...)
		if running() then return yield(CALL, f, select('#', ...), ...) end
		return f(...)
	end
end
local player, mapSet, screenPosX, screenPosY, facing, moveType, stateType = proxy('player'), proxy('mapSet'),
	proxy('screenPosX'), proxy('screenPosY'), proxy('facing'), proxy('moveType'), proxy('stateType')
local getStateOwnerPlayerNo, selfState, changeState, selfStateNoExist = proxy('getStateOwnerPlayerNo'),
	proxy('selfState'), proxy('changeState'), proxy('selfStateNoExist')
local playSnd, receivedHits, ctrl, alive, life, setLife = proxy('playSnd'), proxy('receivedHits'), proxy('ctrl'),
	proxy('alive'), proxy('life'), proxy('setLife')
local setGameSpeed, setTime, screenshot = proxy('setGameSpeed'), proxy('setTime'), proxy('screenshot')
local stateNo = proxy('stateNo')
local mapGet, gameOption, modifyGameOption = proxy('map'), proxy('gameOption'), proxy('modifyGameOption')
-- resume a scene, serving its engine calls, until it waits for the next tick or ends
local function resumeScene(co, arg)
	local r = {coroutine.resume(co, arg)}
	local guard = 0
	while r[1] and r[2] == CALL and coroutine.status(co) == 'suspended' do
		guard = guard + 1
		if guard > 5000 then return false, 'scene made more than 5000 engine calls in one tick' end
		local f, n = r[3], r[4]
		local out = {pcall(f, unpack(r, 5, 4 + n))}
		if not out[1] then return false, 'engine call failed: ' .. tostring(out[2]) end
		r = {coroutine.resume(co, unpack(out, 2, table.maxn(out)))}
	end
	return r[1], r[2]
end

local floor, min, max, abs = math.floor, math.min, math.max, math.abs
local clamp = R.clamp
local DEAD_INPUT_SLOT = 8
local ROSTER_DIR = 'woo/roster/chars/'
local MAPS = {'_wc_on', '_wc_mv', '_wc_vx', '_wc_turn', '_wc_inv', '_wc_noko', '_wc_kill', '_wc_ai', '_wc_dim',
	'_wc_tint', '_wc_fl', '_wc_spk', '_wc_cond', '_wc_tf', '_wc_zs', '_wc_bg', '_wc_shk', '_wc_hs', '_wc_team',
	'_wc_home', '_wc_hx', '_wc_hv', '_wc_back', '_wc_wx', '_wc_stop', '_wc_kb', '_wc_np'}
-- common states every character has (selfStateNoExist only sees a character's own states)
local COMMON = {[0] = true, [10] = true, [11] = true, [12] = true, [20] = true, [40] = true, [100] = true,
	[105] = true, [120] = true, [130] = true, [131] = true, [132] = true, [140] = true}
-- The engine's Lua changeState only enters a state the character defines itself, and does nothing for a common
-- state (run, hop back, idle, guard) the character inherits. Those go through selfState, which reaches common
-- states but sets control; only idle and walk keep it (a run with control turns back into a walk).
local rawChangeState = changeState
changeState = function(st)
	if rawChangeState(st) then return true end
	if not COMMON[st] then return false end
	selfState(st)
	if st ~= 0 and st ~= 20 then mapSet('_woo_ctrl', -1) end
	return true
end

-- ------------------------------------------------------------------ log (one handle, buffered per scene)
local LOG_PATH = getCommandLineValue('-woo.log') or 'woo/logs/brain.log'
local logf, buf = nil, {}
local function log(msg) buf[#buf + 1] = os.date('%Y-%m-%d %H:%M:%S ') .. 'CLASH ' .. msg end
local function flush()
	if #buf == 0 then return end
	logf = logf or io.open(LOG_PATH, 'a')
	if logf then
		logf:write(table.concat(buf, '\n') .. '\n')
		logf:flush()
	end
	buf = {}
end
D.log, D.flush = log, flush

-- ------------------------------------------------------------------ profiles (same slug as the brain)
local function slug(def)
	return (def:gsub('\\', '/'):gsub('%u', string.lower):gsub('[^a-z0-9]', function(c)
		return string.format('_%02x', c:byte())
	end))
end
local function loadProfile(def)
	local path = ROSTER_DIR .. slug(def) .. '.json'
	if not fileExists(path) then return nil end
	local ok, prof = pcall(jsonDecode, path)
	if ok and type(prof) == 'table' then return prof end
	return nil
end

-- ------------------------------------------------------------------ activation
local function flagOn(v) return v ~= nil and v ~= '' and v ~= '0' and v ~= 'off' end
local function wanted()
	if flagOn(getCommandLineValue('-woo.clash')) then return true, 'flag' end
	if WOO_CLASH_FORCE then return true, 'force' end
	if D.armed and gameMode() == 'watch' then return true, 'menu' end
	return false
end

local function seedFor()
	local s = tonumber(getCommandLineValue('-woo.seed') or '') or tonumber(WOO_CLASH_SEED or '')
		or (woo_brain and tonumber(woo_brain.seed)) or os.time()
	return s
end

-- ------------------------------------------------------------------ engine helpers
local function P(pn) return player(pn) end
local function setMap(pn, k, v) if player(pn) then mapSet(k, v) end end
local function sx(pn) player(pn) return screenPosX() end
local function sy(pn) player(pn) return screenPosY() end
local function gap(a, b) return abs(sx(a) - sx(b)) end
local function validState(pn, st)
	if type(st) ~= 'number' then return false end
	player(pn)
	return COMMON[st] or selfStateNoExist(st)
end
local function free(pn) -- standing and not in another fighter's custom state
	player(pn)
	local mt, stt = moveType(), stateType()
	return mt ~= 'H' and stt ~= 'L' and stt ~= 'A'
end
local function ownState(pn)
	player(pn)
	return getStateOwnerPlayerNo() == pn
end
local function stand(pn)
	player(pn)
	if not ownState(pn) then selfState(0) return end
	if moveType() ~= 'H' and stateType() ~= 'L' then
		changeState(0)
		mapSet('_woo_ctrl', 1) -- idle with control, as the state's own entry would give: held input walks again
	end
end
local function face(pn, other)
	local d = sx(other) - sx(pn)
	player(pn)
	if d * facing() < 0 then mapSet('_wc_turn', 1) end
end
local function keys(pn, k) if player(pn) then mapSet('_woo_on', k ~= 0 and 1 or 0) mapSet('_woo_keys', k) end end
local function snd(pn, g, n, vol) if player(pn) then playSnd(g, n, vol or 100, true) end end

-- Test aid: -woo.clashshots N (or WOO_CLASH_SHOTS = N) saves frames at the scene moments that show the look
-- (resonance banner, dash-in, beat impact, finisher hit, follow-up, knock-out), at most 3 per kind and N in all.
local SHOTS = tonumber(getCommandLineValue('-woo.clashshots') or '')
local function shot(kind)
	local cap = SHOTS or tonumber(WOO_CLASH_SHOTS or '')
	if not cap then return end
	D.shotN = D.shotN or {total = 0}
	local n = D.shotN[kind] or 0
	if n >= 3 or D.shotN.total >= cap then return end
	D.shotN[kind], D.shotN.total = n + 1, D.shotN.total + 1
	screenshot()
	log(string.format('shot %d %s scene %d tick %d', D.shotN.total - 1, kind, D.scenes or 0, D.t or 0))
end
D.shot = shot

-- ------------------------------------------------------------------ take-over / release
local function E(pn) return D.E[pn] end

-- Players 9-12 come from the generated stage's attachedchar lines. Their slot order is not stable, so each
-- one is matched by its character name against the defs the launch asked for (as a multiset).
local function attachedDefs()
	local plan = D.plan
	if type(plan) ~= 'table' or type(plan.attached) ~= 'table' then return {} end
	local left = {}
	for _, a in ipairs(plan.attached) do left[#left + 1] = a end
	return left
end
local function claimAttached(left)
	local nm, dn = name(), displayName()
	for i, a in ipairs(left) do
		if (a.name and a.name == nm) or (a.disp and a.disp == dn) then return table.remove(left, i) end
	end
	return nil
end

local function buildFighters()
	local list = {}
	local left = attachedDefs()
	for pn = 1, 12 do
		if player(pn) and not isHelper() then
			local def, side, attached, slot
			if pn <= 8 then
				slot = type(D.plan) == 'table' and type(D.plan.slot) == 'table' and D.plan.slot[pn] or nil
				if standby() then return nil, 'tag team standby fighter present' end
				def = getCharFileName(getSelectNo()):gsub('\\', '/')
				local at = def:lower():find('chars[^/]*/')
				if at then def = def:sub(at) end
				side = teamSide()
			else
				-- an attached character the launch did not ask for (a stage's own) is left alone
				local a = claimAttached(left)
				if a then def, side, attached, slot = a.def, a.side, true, a.slot end
			end
			if def then
			local prof = loadProfile(def)
			-- test aid: WOO_CLASH_KITFILE[pn] = a Lua file returning {clash = ..., lines = ...} (a sidecar kit)
			local kf = type(WOO_CLASH_KITFILE) == 'table' and WOO_CLASH_KITFILE[pn]
			if kf then
				local okK, fx = pcall(dofile, kf)
				if okK and type(fx) == 'table' then
					local merged = {}
					for k, v in pairs(prof or {}) do merged[k] = v end
					merged.clash, merged.lines = fx.clash, fx.lines
					prof = merged
				end
			end
			local e = {pn = pn, side = side, def = def, prof = prof, name = displayName(), attached = attached, slot = slot,
				lifeMax = lifeMax(), powerMax = powerMax(), lc = localCoordX(), alive = true}
			e.scale = e.lc / 320
			if e.scale <= 0 then e.scale = 1 end
			table.insert(list, e)
			end
		end
	end
	if #left > 0 then log(string.format('%d attached fighter(s) asked for but not found on the stage', #left)) end
	if #list < 2 then return nil, 'fewer than two fighters' end
	local sides = {}
	for _, e in ipairs(list) do sides[e.side] = true end
	if not (sides[1] and sides[2]) then return nil, 'one side is empty' end
	return list
end

-- The overlay is drawn by loop(), which runs on logic ticks only, and the engine empties the Lua draw queue
-- on every rendered frame. With a render frame rate above the logic rate (config Framerate 144-280 is common)
-- the HUD, banners and letterbox would show on one frame in two to five: a flashing overlay and grey-looking
-- bars. While the director owns the fight the render rate is pinned to the logic rate (an in-memory option,
-- never written to config.ini) and put back on release and while the pause menu is open.
local function logicFps()
	local ok1, sp = pcall(gameOption, 'Options.GameSpeed')
	local ok2, st = pcall(gameOption, 'Options.GameSpeedStep')
	sp, st = ok1 and tonumber(sp) or 0, ok2 and tonumber(st) or 5
	return max(1, floor(60 + sp * st))
end
local function pinFramerate(on)
	if not gameOption or not modifyGameOption then return end
	if on then
		if D.fpsPinned then return end
		local ok, v = pcall(gameOption, 'Video.Framerate')
		local want = logicFps()
		v = ok and tonumber(v) or nil
		if v and v ~= want and pcall(modifyGameOption, 'Video.Framerate', want) then
			D.fps0, D.fpsPinned = v, true
			log(string.format('render frame rate pinned to %d (config %d) while the director owns the fight', want, v))
		end
	elseif D.fpsPinned then
		pcall(modifyGameOption, 'Video.Framerate', D.fps0)
		D.fpsPinned, D.fps0 = false, nil
	end
end
D.pinFramerate = pinFramerate

-- BATTLE: LIVE (woo_clash_live.lua) shares the fighter list, logging, test shots and the render-rate pin
Live.init({D = D, R = R, V = V, log = log, flush = flush, shot = shot, setMap = setMap, pinFramerate = pinFramerate,
	buildFighters = buildFighters, seedFor = seedFor})
D.live = Live

local function freeze(e)
	player(e.pn)
	if aiLevel() ~= 0 then setAILevel(0) end
	if getRemapInput(e.pn) ~= DEAD_INPUT_SLOT then remapInput(e.pn, DEAD_INPUT_SLOT) end
end

local function take()
	local list, why = buildFighters()
	if not list then
		log('not taking this round: ' .. why)
		D.owned = false
		if woo_brain then woo_brain.director = nil end
		return false
	end
	D.E, D.order = {}, {}
	local units = {}
	for _, e in ipairs(list) do
		player(e.pn)
		e.ai0 = aiLevel()
		local cur = getRemapInput(e.pn)
		e.remap0 = cur ~= DEAD_INPUT_SLOT and cur or (woo_brain and woo_brain.remap0 and woo_brain.remap0[e.pn]) or e.pn
		if e.ai0 <= 0 then e.ai0 = 8 end -- the brain pilots at 0; anyone watched is AI-controlled
		D.E[e.pn] = e
		table.insert(D.order, e.pn)
		local u = R.newUnit({pn = e.pn, side = e.side, slot = e.slot, prof = e.prof, name = e.name, power = power(), powerMax = e.powerMax})
		e.u = u
		table.insert(units, u)
		for _, k in ipairs(MAPS) do mapSet(k, 0) end
		mapSet('_wc_on', 1)
		mapSet('_wc_noko', 1)
		mapSet('_wc_inv', 1)
		if e.attached then mapSet('_wc_team', e.side) end
		freeze(e)
		if ownState(e.pn) and moveType() ~= 'H' then changeState(0) end
	end
	D.seed = seedFor()
	local fightSeed = D.seed + matchNo() * 1000 + roundNo() * 17
	D.S = R.newFight(units, fightSeed, D.currentSetup())
	log(string.format('setup: matchups %s, lineup %s', D.S.setup.match, D.S.setup.lineup))
	for _, e in ipairs(list) do e.disp = e.u.hp end
	D.owned = true
	D.t, D.scenes, D.watchdogs, D.killQ, D.co = 0, 0, 0, {}, nil
	D.holds, D.faultDone = 0, false
	D.shotN = nil -- test shots count per round, so a later round is framed too
	D.vrng = R.rng((seedFor() or 1) + 7919) -- staging only (idle shuffles); the ledger keeps its own dice
	D.prof = {sum = 0, n = 0, max = 0, slow = 0, ph = {}, slowAt = {}}
	D.speed0 = D.speed0 or (gameOption and gameOption('Options.GameSpeed')) or 0
	D.slowUntil = nil
	V.init()
	V.reset()
	V.prewarm() -- first use of a font size costs a frame or more; pay it here, before the first scene
	V.now = 0
	pinFramerate(true)
	-- the team HUD replaces the engine's fight screen (bars, timer, combo counters) while the director owns
	-- the fight; restored on release, before the KO and win screens
	if setFightScreenElements then pcall(setFightScreenElements, {active = false, bars = false}) D.barsHidden = true end
	log(string.format('take round %d match %d seed %d fighters %d (%dv%d) director %s', roundNo(), matchNo(), fightSeed, #list,
		#D.S.sides[1], #D.S.sides[2], VERSION))
	for _, e in ipairs(list) do
		local u, k = e.u, e.u.kit
		local st = {}
		for _, sk in ipairs(k.skills) do st[#st + 1] = tostring(sk.state) end
		local names = {}
		for _, sk in ipairs(k.skills) do names[#names + 1] = sk.name end
		log(string.format('fighter P%d %s side %d tier %d %s series %s kit %s%s%s hp %d profile %s%s skills %s', e.pn, e.def, e.side, u.tier, u.persona,
			tostring(u.series), table.concat(st, '/'), k.super and ('+' .. tostring(k.super.state)) or '',
			k.explicit and ' explicit' or (k.skills[1].fallback and ' fallback' or ''), u.hpMax, tostring(e.prof ~= nil),
			e.attached and ' attached' or '', table.concat(names, ' / ') .. (k.super and (' / ' .. k.super.name) or '')))
		V.plates[e.pn] = {name = e.name:upper(), side = e.side, morale = 0, alive = true, hp = u.hp, hpMax = u.hpMax, th = u.th,
			res = #u.res.tags > 0 and table.concat(u.res.tags, ' ') or nil}
	end
	for side = 1, 2 do
		for _, b in ipairs(D.S.banners[side]) do
			log(string.format('resonance side %d %s %s members %s', side, b.kind, b.label, table.concat(b.members, ',')))
		end
	end
	for _, rp in ipairs(D.S.rivalPairs) do log(string.format('rivals P%d P%d', rp[1], rp[2])) end
	flush()
	return true
end

local function release(why)
	for pn, e in pairs(D.E) do
		if player(pn) then
			for _, k in ipairs(MAPS) do mapSet(k, 0) end
			mapSet('_woo_on', 0)
			mapSet('_woo_keys', 0)
			if alive() then
				setAILevel(e.ai0 or 8)
				if getRemapInput(pn) == DEAD_INPUT_SLOT then remapInput(pn, e.remap0 or pn) end
				-- a fighter held down for its side (see holdOrKill) gets back up when the fight is handed back
				if e.held and why == 'error' then selfState(0) end
			end
		end
	end
	if D.barsHidden and setFightScreenElements then pcall(setFightScreenElements, {active = true, bars = true}) D.barsHidden = false end
	pinFramerate(false)
	if setGameSpeed then setGameSpeed(D.speed0 or 0) end
	D.owned, D.co = false, nil
	if woo_brain then woo_brain.director = nil end
	if D.prof and D.prof.n > 0 then
		log(string.format('release (%s) after %d ticks: scenes %d watchdog %d perf avg %.3f ms max %.3f ms slow %d', why, D.t or 0,
			D.scenes or 0, D.watchdogs or 0, D.prof.sum / D.prof.n * 1000, D.prof.max * 1000, D.prof.slow or 0))
		local ph = {}
		for _, k in ipairs({'sync', 'kills', 'pick', 'scene', 'cleanup', 'flush', 'draw'}) do
			local m = D.prof.ph and D.prof.ph[k]
			if m then ph[#ph + 1] = string.format('%s %.2f ms (tick %d %s)', k, m.v * 1000, m.t, m.kind) end
		end
		local slowT = {}
		for _, x in ipairs(D.prof.slowAt or {}) do slowT[#slowT + 1] = x end
		log('perf phase max: ' .. table.concat(ph, ', ') .. (#slowT > 0 and ('; slow ticks ' .. table.concat(slowT, ' ')) or ''))
	else
		log('release (' .. why .. ')')
	end
	V.reset()
	flush()
end

-- ------------------------------------------------------------------ per-tick sync
local function lifeFor(e)
	local u = e.u
	if e.held then return 1 end -- beaten on the ledger, kept standing in the engine for its side (holdOrKill)
	if e.disp <= 0 then return 0 end
	return max(1, floor(e.disp / u.hpMax * e.lifeMax + 0.5))
end

local function conductor()
	for _, pn in ipairs(D.order) do
		local e = D.E[pn]
		if e and not e.u.dead then return pn end
	end
	return D.order[1]
end

local aimZoom -- defined with the zoom helpers below
local walkTick, ambient, separate -- defined with the walking helpers below
local function sync()
	local killing = #D.killQ > 0
	local cond = conductor()
	D.cond = cond
	aimZoom()
	local Z = D.zoomT
	for _, pn in ipairs(D.order) do
		local e = D.E[pn]
		if player(pn) then
			freeze(e)
			if e.attached then mapSet('_wc_team', e.side) end
			mapSet('_wc_back', (e.back and not e.inScene and not e.u.dead) and 1 or 0)
			mapSet('_wc_np', (e.walkX and not e.u.dead) and 1 or 0)
			if e.held then
				if life() ~= 1 and alive() then setLife(1) end
				if stateNo() ~= 5150 and ownState(pn) then selfState(5150) end
			end
			if not e.u.dead then
				local want = lifeFor(e)
				local lf = life()
				e.hitSeen = (e.lastLife and lf < e.lastLife) or false
				if lf ~= want and alive() then setLife(want) end
				e.lastLife = want
				if power() ~= floor(e.u.power) then setPower(floor(e.u.power)) end
			end
			mapSet('_wc_on', 1)
			mapSet('_wc_noko', (killing or e.u.dead) and 0 or 1)
			mapSet('_wc_inv', (e.vuln and not killing and not e.held) and 0 or 1)
			mapSet('_wc_dim', e.dim and 1 or 0)
			mapSet('_wc_tint', e.tint or 0)
			mapSet('_wc_cond', pn == cond and 1 or 0)
			if pn == cond then
				mapSet('_wc_tf', 1)
				mapSet('_wc_bg', D.bg or 0)
				if Z then
					mapSet('_wc_zs', Z.s)
					mapSet('_wc_zx', Z.x * e.scale)
					mapSet('_wc_zy', Z.y * e.scale)
				else
					mapSet('_wc_zs', 0)
				end
			end
			local P = V.plates[pn]
			P.morale = e.u.morale
			P.alive = not e.u.dead
			P.hp = e.disp
			P.status = e.u.dead and 'DOWN' or (e.u.panic and 'PANIC' or ((e.u.stagger and e.u.stagger >= D.S.turn) and 'STAGGER' or nil))
			P.speed, P.acted, P.focus = e.u.speed, e.u.acted, e.inScene
		end
	end
	for _, pn in ipairs(D.order) do
		local e = D.E[pn]
		if e.walkX then walkTick(pn, e) end
	end
	ambient()
	separate()
	-- Test aid: WOO_CLASH_POSLOG = n logs every fighter's world x, state and walk target every n ticks
	local PL = tonumber(WOO_CLASH_POSLOG or '')
	if PL and D.t % PL == 0 then
		local parts = {}
		for _, pn in ipairs(D.order) do
			local e = D.E[pn]
			if player(pn) and not e.u.dead then
				parts[#parts + 1] = string.format('P%d:%d%s%s@%.0f%s', pn, e.side, e.inScene and '*' or '', e.walkRun and 'R' or '',
					(tonumber(mapGet('_wc_wx')) or 0) / e.scale, e.walkX and string.format('>%.0f', e.walkX) or '') .. '/' .. stateNo() .. (facing() > 0 and 'r' or 'l') .. (ctrl() and 'c' or '') .. (e.walkT and ('t' .. e.walkT) or '') .. (e.walkKeys and 'k' or '')
			end
		end
		log('pos ' .. D.t .. ' scene ' .. (D.scenes or 0) .. ' ' .. table.concat(parts, ' '))
	end
end

-- screen-wide effects through the conductor
local function shake(t, a) setMap(D.cond, '_wc_shk', t) setMap(D.cond, '_wc_sha', a) end
local function hitstop(t) setMap(D.cond, '_wc_hs', t) end
local function spark(pn, anim, dx, dy, scale)
	if player(pn) then
		local e = D.E[pn]
		mapSet('_wc_spk', anim + 1)
		mapSet('_wc_spx', dx * e.scale)
		mapSet('_wc_spy', dy * e.scale)
		mapSet('_wc_sps', scale or 1)
	end
end

-- zoom onto the fighters in the shot; the target is re-aimed every tick on the main thread (aimZoom)
-- so the camera follows dash-ins. Calibrated in-engine (woo/test/clash-dev/zoomspike.lua):
-- the Zoom controller's pos is (stage screen units) * cameraZoom(), x centres on the fighters'
-- midpoint; y stays at or above the camera centre, because a downward shift shows the black
-- area below the stage floor.
local function zoomOn(pns, scale)
	D.zoomPns, D.zoomS = pns, scale
end
local function zoomOff()
	D.zoomPns, D.zoomT = nil, nil
	V.zoom.tz, V.zoom.tpx, V.zoom.tpy = 1, 0, 0
end
aimZoom = function()
	local pns = D.zoomPns
	if not pns then D.zoomT = nil return end
	local lo, hi, my, n = math.huge, -math.huge, 0, 0
	for _, pn in ipairs(pns) do
		if player(pn) and not (D.E[pn] and D.E[pn].u.dead) then
			local x = screenPosX()
			lo, hi, my, n = min(lo, x), max(hi, x), my + screenPosY(), n + 1
		end
	end
	if n == 0 then return end
	my = my / n
	local mx = (lo + hi) / 2
	local G = V.G
	local cz = cameraZoom() or 1
	if cz <= 0 then cz = 1 end
	local gx = mx - G.W / 2
	-- team fights pull the camera wide (more stage units on screen), so the shot zooms in further to keep
	-- the pair the same size as in a 1v1 (about 470 units wide at the default camera); everyone in the shot
	-- stays in it (their extent plus a body width each side)
	local s = clamp(D.zoomS * G.W / 470, D.zoomS, 2.4)
	s = max(1, min(s, G.W / max(1, hi - lo + 130)))
	-- Vertical framing. The engine zooms about the ground line, not the screen centre (calibrated 2026-12-19
	-- from logged numbers against frames): a fighter's feet at screen y `my` land at (my - gy * s) of the
	-- unzoomed screen height. Feet go at FEET of the height, and gy never moves the view below the unzoomed
	-- screen's bottom edge, which the stage bounds at its floor; past it the dark area under the stage
	-- showed as a band along the bottom of the screen.
	local ground = my
	for _, pn in ipairs(D.order) do
		local e = D.E[pn]
		if e and not e.u.dead and player(pn) then ground = max(ground, screenPosY()) end
	end
	local gy = clamp((ground - D.FEET * G.H) / s, -90, max(0, (G.H - ground) * (1 - 1 / s)))
	if WOO_CLASH_ZOOMLOG and D.t % 60 == 0 then
		log(string.format('zoomlog t %d my %.1f ground %.1f GH %.1f cz %.3f s %.3f gy %.1f', D.t, my, ground, G.H, cz, s, gy))
	end
	D.zoomT = {s = s, x = gx * cz, y = gy * cz}
	V.zoom.tz, V.zoom.tpx, V.zoom.tpy, V.zoom.ay = s, gx, gy, ground
end

D.FEET = 0.78 -- where the fighters' feet sit in a zoomed shot, as a share of the screen height

-- the neutral shot: the whole formation framed about as wide as a 1v1 camera (470 stage units), so 12
-- fighters stay readable instead of shrinking into a stage-wide view
local function frameAll()
	local living = {}
	for _, pn in ipairs(D.order or {}) do if D.E[pn] and not D.E[pn].u.dead then living[#living + 1] = pn end end
	if #living > 2 then zoomOn(living, 1.0) else zoomOff() end
end

local function dimOthers(pns)
	local keep = {}
	for _, pn in ipairs(pns) do keep[pn] = true end
	for pn, e in pairs(D.E) do e.dim = not keep[pn] and not e.u.dead end
end
local function undim() for _, e in pairs(D.E) do e.dim, e.tint = false, nil end end

-- ------------------------------------------------------------------ formation
-- Each side stands in a line facing the other, the first half (rounded up) in the front rank and the rest in
-- the back rank (drawn behind, through map _wc_back). Places are distances from the stage centre in stage
-- units; the centre stays open for the exchanges. Recomputed every turn and when someone falls.
-- Places come from the rules' tactical formation (R.formation): close-range fighters in front, ranged and
-- support fighters, the hurt and the shaken behind, the side with the momentum pressing toward the centre.
local function computeHomes()
	for side = 1, 2 do
		for pn, p in pairs(R.formation(D.S, side)) do
			local e = D.E[pn]
			if e then
				e.home = side == 1 and -p.d or p.d
				e.anchor = e.home
				e.back = p.rank == 2
			end
		end
	end
end

local function faceDir(pn, dir)
	if player(pn) and facing() ~= dir then mapSet('_wc_turn', 1) end
end
local function faceFoe(pn)
	local e = D.E[pn]
	if e then faceDir(pn, e.side == 1 and 1 or -1) end
end

-- ------------------------------------------------------------------ walking (tactical movement)
-- Fighters cross the stage on their own legs: the director holds forward or back (facing-relative, so a
-- fighter backs off still facing the enemy) through the brain's input bridge until the bridge's world x
-- (map _wc_wx) is within a step of the place, then the bridge glides the last units. A long way, or a
-- fighter whose walk does not answer held input, glides instead and leaves an afterimage. A fighter that is
-- down or busy keeps its target and walks once it is back on its feet. Runs on the main thread (sync).
local RUN_FROM, WALK_MAX = 64, 160
local function worldX(pn, e)
	if not player(pn) then return 0 end
	return (tonumber(mapGet('_wc_wx')) or 0) / e.scale
end
local function glide(pn, e, x, v, trail)
	if not player(pn) then return end
	mapSet('_wc_hx', x * e.scale)
	mapSet('_wc_hv', v * e.scale)
	mapSet('_wc_home', 1)
	mapSet('_wc_vx', 0)
	if trail then mapSet('_wc_ai', trail) end
end
local function stopWalk(pn, e)
	e = e or D.E[pn]
	if not e then return end
	if e.walkX and player(pn) then
		mapSet('_wc_vx', 0)
		if e.walkRun then mapSet('_wc_stop', 1) end
	end
	e.walkX, e.walkRun, e.walkScene, e.ran = nil, nil, nil, nil
	if e.walkKeys then keys(pn, 0) e.walkKeys = false end
	setMap(pn, '_wc_home', 0)
end
local function walkTo(pn, x, inScene)
	local e = D.E[pn]
	if not e or e.u.dead then return end
	if e.walkX then stopWalk(pn, e) end
	setMap(pn, '_wc_home', 0)
	e.walkX, e.walkT, e.walkFrom, e.walkRun, e.walkScene = x, 0, nil, nil, inScene or nil
end
local function arrive(pn, e, x, f)
	if e.walkKeys then keys(pn, 0) e.walkKeys = false end
	mapSet('_wc_vx', 0)
	if e.walkRun then
		mapSet('_wc_stop', 1)
		stand(pn)
	end
	e.walkX, e.walkRun, e.walkScene, e.ran = nil, nil, nil, nil
	glide(pn, e, x, 1.5)
	player(pn)
	if facing() ~= f then mapSet('_wc_turn', 1) end
end
local function wantFacing(e) return e.watch or (e.side == 1 and 1 or -1) end
function walkTick(pn, e)
	local x0 = e.walkX
	if not x0 then return end
	if (e.inScene and not e.walkScene) or e.dashing or e.u.dead or e.held or e.killing then stopWalk(pn, e) return end
	if not player(pn) then return end
	local x = worldX(pn, e)
	local dx = x0 - x
	if e.walkT == 0 then
		-- a long way is a run, facing the way it goes; a short one a walk, facing the enemy (a step back stays
		-- a step back)
		e.walkRun = abs(dx) > RUN_FROM or nil
		e.walkSign = dx > 0 and 1 or -1
		e.walkFrom, e.walkSlide = x, nil
	end
	local fEnd = wantFacing(e)
	if abs(dx) <= (e.walkRun and 10 or 5) or dx * e.walkSign < 0 then
		arrive(pn, e, x0, fEnd)
		return
	end
	if not ownState(pn) or moveType() == 'H' or (stateType() ~= 'S' and not e.ran) then
		if e.walkKeys then keys(pn, 0) e.walkKeys = false end
		return
	end
	e.walkT = e.walkT + 1
	if e.walkT > WALK_MAX then
		arrive(pn, e, x0, fEnd)
		return
	end
	local st = stateNo()
	-- a fighter put back to idle by the director has no control yet, and without it held input does nothing
	if not e.walkRun and not ctrl() and (st == 0 or st == 20) then mapSet('_woo_ctrl', 1) end
	local fc = facing()
	if e.walkRun then
		local run = validState(pn, e.u.kit.dash) and e.u.kit.dash or 100
		-- turn and start the run in the same tick: an idle fighter would turn back to the enemy on its own
		if fc ~= e.walkSign then mapSet('_wc_turn', 1) fc = e.walkSign end
		if st ~= run then changeState(run) mapSet('_woo_ctrl', -1) end
		e.ran = true
		keys(pn, 8)
	else
		keys(pn, dx * fc > 0 and 8 or 4)
	end
	e.walkKeys = true
	-- progress check: a run that hops in place or a walk the character does not answer slides the rest of the
	-- way at its own pace (the keys stay held, so the walk or run animation keeps playing)
	if e.walkT % 12 == 0 then
		if (x - e.walkFrom) * e.walkSign < (e.walkRun and 24 or 6) then e.walkSlide = true end
		e.walkFrom = x
	end
	if e.walkSlide then
		local v = min(abs(dx), e.walkRun and 6 or 2.4)
		mapSet('_wc_mv', e.walkSign * v * e.scale * fc)
	end
end

-- back to the formation place, walking
local function goHome(pns)
	for _, pn in ipairs(pns) do
		local e = D.E[pn]
		if e and not e.u.dead and e.home then
			e.anchor = e.home
			setMap(pn, '_wc_vx', 0)
			walkTo(pn, e.home)
		end
	end
end

-- Idle life between and around scenes: a fighter out of the exchange shifts its stance now and then (a step
-- or two around its place), so a waiting team never stands like a row of statues.
function ambient()
	local rng = D.vrng
	if not rng then return end
	for _, pn in ipairs(D.order) do
		local e = D.E[pn]
		if not e.u.dead and not e.inScene and not e.dashing and not e.walkX and not e.held and e.anchor then
			e.nextIdle = e.nextIdle or (D.t + rng:int(30, 150))
			if D.t >= e.nextIdle then
				e.nextIdle = D.t + rng:int(100, 230)
				walkTo(pn, e.anchor + rng:int(-10, 10))
			end
		end
	end
end

-- No two opposing fighters stand inside each other: an idle standing fighter that overlaps an enemy is eased
-- toward its own side (fighters in the exchange are left to the scene; teammates may overlap in depth).
local SEP = 24
function separate()
	local list = {}
	for _, pn in ipairs(D.order) do
		local e = D.E[pn]
		if not e.u.dead and not e.held and player(pn) then
			local standing = ownState(pn) and moveType() ~= 'H' and stateType() == 'S'
			list[#list + 1] = {pn = pn, e = e, x = worldX(pn, e), can = standing and not e.inScene and not e.dashing}
		end
	end
	for i = 1, #list do
		for j = i + 1, #list do
			local a, b = list[i], list[j]
			if a.e.side ~= b.e.side and (a.can or b.can) then
				local d = abs(b.x - a.x)
				if d < SEP then
					local n = (a.can and 1 or 0) + (b.can and 1 or 0)
					local step = min(3, (SEP - d) / n)
					for _, o in ipairs({a, b}) do
						if o.can and player(o.pn) then
							local dir = o.e.side == 1 and -1 or 1
							mapSet('_wc_mv', dir * step * o.e.scale * facing())
							o.x = o.x + dir * step
						end
					end
				end
			end
		end
	end
end

-- ------------------------------------------------------------------ scene coroutine helpers
local function wait(n) for _ = 1, max(1, floor(n * (D.pace or 1) + 0.5)) do yield() end end
local function waitRaw(n) for _ = 1, n do yield() end end
local function waitUntil(fn, budget)
	for _ = 1, budget do
		if fn() then return true end
		yield()
	end
	return false
end

local function pace()
	local living = 0
	for _, e in pairs(D.E) do if not e.u.dead then living = living + 1 end end
	D.pace = living > 4 and 0.7 or (living > 2 and 0.85 or 1)
end

-- Bring a fighter back to neutral before a scene: out of hit states (bounded wait), then standing.
local function settle(pns, budget)
	waitUntil(function()
		for _, pn in ipairs(pns) do if not free(pn) then return false end end
		return true
	end, budget or 50)
	for _, pn in ipairs(pns) do stand(pn) end
end

-- Dash fighter `pn` toward `target` until within `dist` stage units (afterimage, run held forward).
local function dashTo(pns, target, dist, budget)
	for _, pn in ipairs(pns) do
		stopWalk(pn)
		face(pn, target[pn] or target)
	end
	yield()
	for _, pn in ipairs(pns) do
		local e = D.E[pn]
		local tg = target[pn] or target
		if gap(pn, tg) > dist + 4 then
			player(pn)
			mapSet('_wc_ai', 26)
			local dash = e.u.kit.dash
			if validState(pn, dash) then changeState(dash) else changeState(100) end
			keys(pn, 8)
			e.dashing, e.dashStart, e.dashG = true, D.t, gap(pn, tg)
		end
	end
	local moving = true
	for _ = 1, budget do
		moving = false
		for _, pn in ipairs(pns) do
			local e = D.E[pn]
			if e.dashing then
				local tg = target[pn] or target
				local g = gap(pn, tg)
				if g <= dist then
					e.dashing = false
					keys(pn, 0)
					setMap(pn, '_wc_vx', 0)
					setMap(pn, '_wc_stop', 1) -- a run's momentum would carry it into the other fighter
					stand(pn)
				else
					moving = true
					-- a run that hops, or a fighter that ignores the held input: push it along
					if D.t - e.dashStart > 5 and e.dashG - g < (D.t - e.dashStart) * 1.2 then
						setMap(pn, '_wc_vx', (g > 120 and 9 or 6) * e.scale)
					end
				end
			end
		end
		if not moving then break end
		D.dashT = (D.dashT or 0) + 1
		if D.dashT % 40 == 8 then shot('dash') end
		yield()
	end
	for _, pn in ipairs(pns) do
		local e = D.E[pn]
		if e.dashing then e.dashing = false keys(pn, 0) setMap(pn, '_wc_vx', 0) setMap(pn, '_wc_stop', 1) stand(pn) end
	end
	yield()
	for _, pn in ipairs(pns) do face(pn, target[pn] or target) end
end

-- Exact spacing: one step along the facing so the pair stands `dist` apart (small corrections only).
-- A short correction slides over a few ticks (a jump of 20-40 units read as a teleport); scene coroutines only.
local function space(pn, other, dist)
	local g = gap(pn, other)
	local e = D.E[pn]
	if abs(g - dist) > 3 then
		face(pn, other)
		local d = g - dist
		local steps = abs(d) <= 48 and clamp(math.ceil(abs(d) / 6), 1, 6) or 1
		for i = 1, steps do
			setMap(pn, '_wc_mv', d / steps * e.scale)
			if i < steps then yield() end
		end
	end
end

-- ------------------------------------------------------------------ hits
local function popAt(pn, text, col, size, dur, scale0, clear)
	if not player(pn) then return end
	V.pop({text = text, sx = screenPosX(), sy = screenPosY() - 95, col = col, size = size or 34, dur = dur or 40, scale0 = scale0,
		clear = clear})
end
-- a call-out anchored to a fighter that may be walking (drawn on the main thread, so direct engine calls)
local function tracker(pn, lift)
	return function()
		if player(pn) then return screenPosX(), screenPosY() - lift end
	end
end

-- Knock-outs with attached fighters. The engine ends the round when every fighter of a side in players
-- 1-8 is down; players 9-12 do not count. So when the last of a side's players 1-8 is beaten on the ledger
-- while an attached teammate still stands, that fighter is held down instead (life 1, lying in state 5150,
-- untouchable) and only falls for real once the side's ledger is wiped. Attached fighters fall for real.
local function engineUp(e) return e.alive ~= false and not e.killing end
local function queueKill(pn, by)
	local e = D.E[pn]
	if not e or e.killing then return end
	e.killing, e.held = true, false
	table.insert(D.killQ, {pn = pn, t0 = D.t, by = by})
end
local function holdOrKill(pn, by)
	local e = D.E[pn]
	if not e then return end
	if not e.attached then
		local otherUp, attachedLive = false, false
		for _, o in pairs(D.E) do
			if o ~= e and o.side == e.side then
				if not o.attached and engineUp(o) then otherUp = true end
				if o.attached and not o.u.dead then attachedLive = true end
			end
		end
		if not otherUp and attachedLive then
			e.held = true
			e.disp = 0
			D.holds = (D.holds or 0) + 1
			log(string.format('hold P%d down for side %d (attached teammates still stand)', pn, e.side))
			return
		end
	end
	queueKill(pn, by)
	-- a side whose ledger is wiped: its held fighter falls too, which ends the round
	for side = 1, 2 do
		if R.alive(D.S, side) == 0 then
			for hp, o in pairs(D.E) do
				if o.side == side and o.held then log(string.format('release hold P%d: side %d is out', hp, side)) queueKill(hp, by) end
			end
		end
	end
end

local function noteCallouts(h)
	for _, n in ipairs(h.notes or {}) do
		if n.t == 'stagger' then
			local e = D.E[n.pn]
			-- a killing blow shows only its K.O. call-out (the two used to stack on one spot)
			if not h.kill then popAt(n.pn, n.deep and 'STAGGER +' or 'STAGGERED', V.COL.violet, 40, 60, 2.2) end
			spark(n.pn, 40, 0, -60, 1.4)
			shake(10, 4)
			if e then e.tint = 2 end
			log(string.format('stagger P%d%s hp %d', n.pn, n.deep and ' deep' or '', h.hp))
		elseif n.t == 'kill' then
			log(string.format('kill P%d by P%d%s', n.pn, n.by, D.E[n.pn] and D.E[n.pn].attached and ' (attached)' or ''))
			holdOrKill(n.pn, n.by)
		end
	end
end

local function landHit(h, driven)
	local v = D.E[h.to]
	if not v then return end
	v.disp = h.hp
	D.dmgTotal = (D.dmgTotal or 0) + (h.dmg or 0)
	if h.evaded then
		popAt(h.to, 'EVADE', V.COL.cyan, 30, 30)
	else
		local col = h.guarded and V.COL.grey or (h.dmg >= 20 and V.COL.red or V.COL.gold)
		popAt(h.to, (h.guarded and 'GUARD ' or '') .. tostring(h.dmg), col, h.dmg >= 20 and 46 or 36, 42)
		if driven then
			spark(h.to, h.guarded and 40 or (h.dmg >= 18 and 2 or 1), 0, -55, 1)
			setMap(h.to, '_wc_fl', 3)
			snd(h.to, 5, h.guarded and 0 or (h.dmg >= 18 and 3 or 2))
		end
		shake(h.kill and 22 or 6, h.kill and 7 or 3)
	end
	noteCallouts(h)
	if h.kill then
		V.flashT, V.flashCol = V.now or 0, V.COL.white
		-- a long impact freeze, not engine slow motion: below 60 logic ticks a second the engine renders frames
		-- that run no Lua, so the overlay (HUD, pops, banners) would flicker for the whole slowdown
		hitstop(20)
		popAt(h.to, 'K.O.', V.COL.crimson, 56, 70, 2.5, true)
	end
end

-- The attacker's real move on the victim: engine hits release the ledger coins one by one; whatever the
-- move did not deliver lands as director-driven strikes so the ledger always arrives in full.
local function strikeWith(a, b, sk, hits, opts)
	opts = opts or {}
	local ea, eb = D.E[a], D.E[b]
	if not ea or not eb or #hits == 0 then return end
	local st = sk.state
	if not validState(a, st) then
		st = nil
		for _, alt in ipairs(ea.u.kit.poses) do if validState(a, alt) then st = alt break end end
	end
	-- spacing to the move's reach
	local reach = clamp(sk.reach or 40, 26, sk.proj and 140 or 70)
	if not opts.noSpace then space(a, b, reach) end
	yield()
	face(a, b)
	eb.vuln = not opts.evade
	if opts.guard then
		player(b)
		if ownState(b) and moveType() ~= 'H' then
			if validState(b, eb.u.kit.guard) then changeState(eb.u.kit.guard) end
			keys(b, 4) -- hold back: the engine guards the real hits
		end
	end
	if st then player(a) changeState(st) end
	ea.tint = sk.class == 'super' and 1 or ea.tint
	player(b)
	local lastRh = receivedHits()
	local budget = clamp(sk.total or 90, 45, sk.class == 'super' and 170 or 140)
	local i, lastT, t = 1, -99, 0
	while t < budget and i <= #hits do
		yield()
		t = t + 1
		player(b)
		local rh = receivedHits()
		local hitNow = eb.hitSeen or rh > lastRh or (moveType() == 'H' and t > 1 and eb.lastMt ~= 'H')
		eb.lastMt = moveType()
		lastRh = rh
		if hitNow and t - lastT >= 4 then
			landHit(hits[i], false)
			if i == 1 then yield() shot(opts.follow and 'followup-hit' or 'finisher') end
			i, lastT = i + 1, t
		elseif opts.evade and t % 14 == 6 and hits[i] and hits[i].evaded then
			player(b)
			if ownState(b) and moveType() ~= 'H' then changeState(105) end
			landHit(hits[i], false)
			i, lastT = i + 1, t
		end
		player(a)
		if t > 14 and moveType() == 'I' and ctrl() then break end
	end
	-- the rest of the coins: director-driven strikes
	while i <= #hits do
		landHit(hits[i], true)
		if i == 1 then yield() shot('driven') end
		i = i + 1
		if i <= #hits then wait(8) end
	end
	keys(b, 0)
	eb.vuln = false
	wait(6)
end

-- ------------------------------------------------------------------ scenes
local function caption(side, text, sub, col, dur)
	V.cap[side] = {text = text, sub = sub, col = col or V.COL[side], untilT = (V.now or 0) + (dur or 120)}
end
local function coinsShow(side, n, left)
	V.coins[side] = {n = n, left = left, flash = {}, untilT = (V.now or 0) + 600}
end

local function opening()
	local S = D.S
	settle(D.order, 30)
	computeHomes()
	for _, pn in ipairs(D.order) do faceFoe(pn) end
	goHome(D.order)
	frameAll()
	local shown = 0
	for side = 1, 2 do
		local perSide = 0
		for _, b in ipairs(S.banners[side]) do
			if perSide >= 3 then break end -- a 6-a-side team can match many ways; the strongest three are shown
			perSide = perSide + 1
			shown = shown + 1
			local head = 'TEAM RESONANCE  -  SIDE ' .. side
			local title, sub = b.label, nil
			if b.kind == 'series' then sub = string.format('%d fighters from one series', b.size)
			elseif b.kind == 'group' then sub = string.format('%d fighters of one lore team', b.size)
			elseif b.kind == 'partners' then title, sub = b.label, 'CANON PARTNERS - follow-ups unlocked'
			elseif b.kind == 'perfect' then sub = 'every fighter matches: +1 speed' end
			V.showBanner(head, title, V.COL[side], 62, sub)
			local first = b.members[1]
			for _, pn in ipairs(b.members) do if D.E[pn] then D.E[pn].tint = 1 end end
			if first and D.E[first] then
				local line = R.line(S, D.E[first].u, b.kind == 'partners' and 'partner' or 'intro',
					b.members[2] and D.E[b.members[2]] and D.E[b.members[2]].u)
				if line then caption(side, '"' .. line .. '"', D.E[first].name, V.COL[side], 70) end
			end
			waitRaw(22)
			shot('banner')
			waitRaw(30)
			undim()
		end
	end
	for _, rp in ipairs(S.rivalPairs) do
		local a, b = D.E[rp[1]], D.E[rp[2]]
		V.showBanner('RIVALS', a.name:upper() .. '  VS  ' .. b.name:upper(), V.COL.crimson, 60, 'a fated clash awaits')
		local line = R.line(S, a.u, 'rival', b.u)
		if line then caption(a.side, '"' .. line .. '"', a.name, V.COL[a.side], 60) end
		waitRaw(54)
		shown = shown + 1
		if shown >= 8 then break end
	end
	if shown == 0 then
		V.showBanner('WOO FORCE NEXT', 'CLASH WATCH', V.COL.gold, 55, 'coins decide - the fighters deliver')
		waitRaw(55)
	end
end

local function turnScene(order, notes)
	local strip = {}
	for i, u in ipairs(order) do
		if i > 8 then break end
		strip[#strip + 1] = string.format('%d %s', u.speed, (D.E[u.pn] and D.E[u.pn].name or '?'):upper())
	end
	local note, ncol
	for _, n in ipairs(notes) do
		if n.t == 'panic' then
			note, ncol = (D.E[n.pn].name:upper() .. ' PANICS'), V.COL.red
			log(string.format('panic P%d morale %d', n.pn, D.E[n.pn].u.morale))
		elseif n.t == 'suddendeath' then
			note, ncol = 'SUDDEN DEATH - damage climbs', V.COL.crimson
			log('sudden death turn ' .. D.S.turn)
		elseif n.t == 'recover' then
			if D.E[n.pn] then D.E[n.pn].tint = nil end
		end
	end
	V.turn = {text = 'TURN ' .. D.S.turn, strip = #order <= 6 and table.concat(strip, '   >   ') or nil, note = note, noteCol = ncol, t0 = V.now, dur = 56}
	local pairsTxt = {}
	for _, u in ipairs(order) do
		if u.target then pairsTxt[#pairsTxt + 1] = string.format('P%d>P%d', u.pn, u.target) end
	end
	log(string.format('turn %d order %s targets %s', D.S.turn, table.concat(strip, ' > '), table.concat(pairsTxt, ' ')))
	-- the wide shot: everyone back in formation, each fighter's speed die (and with up to three a side its
	-- target) over its head
	computeHomes()
	frameAll()
	local living = {}
	for _, pn in ipairs(D.order) do if not D.E[pn].u.dead then living[#living + 1] = pn end end
	goHome(living)
	yield()
	for i, u in ipairs(order) do
		local e = D.E[u.pn]
		if e and player(u.pn) then
			local x, y = screenPosX(), screenPosY()
			local lift = e.back and 26 or 0
			V.pop({text = tostring(u.speed), sx = x, sy = y - 118 - lift, track = tracker(u.pn, 118 + lift), col = V.COL.gold, size = 30,
				dur = 58, rise = 6, scale0 = 1.6})
			local tg = u.target and D.E[u.target]
			if tg and #order <= 6 then
				V.pop({text = '> ' .. tg.name:upper():sub(1, 9), sx = x, sy = y - 96 - lift, track = tracker(u.pn, 96 + lift),
					col = V.COL[e.side], size = 14, dur = 58, rise = 4, scale0 = 1})
			end
		end
	end
	shot('turn')
	-- the new formation forms while the card is up; the first action goes once the lines are (nearly) set
	wait(note and 40 or 30)
	waitUntil(function()
		for _, pn in ipairs(living) do if D.E[pn].walkX then return false end end
		return true
	end, 24)
end

local function skipScene(sc)
	local e = D.E[sc.a]
	if not e then return end
	popAt(sc.a, sc.why == 'panic' and 'PANIC - frozen' or 'STAGGERED - no action', sc.why == 'panic' and V.COL.red or V.COL.violet, 32, 50)
	e.dim = true
	wait(30)
	e.dim = false
end

-- The exchange is played in the open centre between the two lines (the formation keeps it clear): the
-- fighters in it run to marks either side of the centre, everyone else holds the line and turns to watch.
local MARK = 50 -- stage units from the centre where a fighter waits before the dash-in
local function runToMarks(marks, budget)
	for pn, x in pairs(marks) do walkTo(pn, x, true) end
	waitUntil(function()
		for pn in pairs(marks) do if D.E[pn] and D.E[pn].walkX then return false end end
		return true
	end, budget or 70)
	-- a fighter that arrived keeps its last short glide onto the mark; one still on its way stops here
	for pn in pairs(marks) do if D.E[pn] and D.E[pn].walkX then stopWalk(pn) end end
end
local function markFor(pn, dist)
	local e = D.E[pn]
	return (e.side == 1 and -1 or 1) * (dist or MARK)
end
local function sceneOpen(pns, scale)
	V.lb.want = 1
	D.bg = 150
	dimOthers(pns)
	zoomOn(pns, scale)
	for _, pn in ipairs(pns) do
		local e = D.E[pn]
		if e then
			e.inScene = true
			stopWalk(pn)
			-- who is in the exchange: the name rides over each fighter while the scene opens
			V.pop({text = e.name:upper():sub(1, 16), sx = sx(pn), sy = sy(pn) - 104, track = tracker(pn, 104),
				col = V.COL[e.side], size = 18, dur = 70, rise = 4, scale0 = 1.2})
		end
	end
	for _, pn in ipairs(D.order) do
		local e = D.E[pn]
		if not e.inScene and not e.u.dead and player(pn) then
			e.watch = e.side == 1 and 1 or -1
			faceDir(pn, e.watch)
		end
	end
end
local function sceneClose(pns)
	for _, e in pairs(D.E) do e.inScene, e.watch = false, nil end
	V.lb.want = 0
	D.bg = 0
	frameAll()
	undim()
	V.power[1], V.power[2] = nil, nil
	for side = 1, 2 do if V.coins[side] then V.coins[side].untilT = V.now + 20 end end
end

-- The scene fighters slide back to their places (afterimage) while the next scene opens.
-- Nobody waits for them: the next scene opens at once, and a fighter still down walks back once it is up.
local function disengage(pns)
	computeHomes()
	local living = {}
	for _, pn in ipairs(D.order) do if not D.E[pn].u.dead then living[#living + 1] = pn end end
	goHome(living)
	wait(4)
end

local function clashScene(sc)
	local a, b = sc.a, sc.b
	local ea, eb = D.E[a], D.E[b]
	local pns = {a, b}
	sceneOpen(pns, sc.fated and 1.45 or 1.3)
	settle(pns, 45)
	local sideA, sideB = ea.side, eb.side
	local title = sc.fated and 'FATED CLASH' or 'CLASH'
	V.showBanner(sc.fated and 'RIVALS MEET' or nil, title, sc.fated and V.COL.crimson or V.COL.gold, sc.fated and 46 or 30,
		sc.fated and (ea.name:upper() .. '  VS  ' .. eb.name:upper()) or nil)
	if sc.fated then
		local line = R.line(D.S, ea.u, 'rival', eb.u)
		if line then caption(sideA, '"' .. line .. '"', ea.name, V.COL[sideA], 50) end
		wait(30)
	end
	caption(sideA, sc.skA.name, ea.name, V.COL[sideA], 900)
	caption(sideB, sc.skB.name, eb.name, V.COL[sideB], 900)
	local fc = sc.fated and R.K.fatedCoin or 0
	coinsShow(sideA, sc.skA.coins + fc, sc.skA.coins + fc)
	coinsShow(sideB, sc.skB.coins + fc, sc.skB.coins + fc)
	if sc.skA.class == 'super' or sc.skB.class == 'super' then
		for _, pn in ipairs(pns) do
			local sk = pn == a and sc.skA or sc.skB
			if sk.class == 'super' then spark(pn, 100, 0, -50, 1) popAt(pn, 'SUPER', V.COL.gold, 40, 40) D.E[pn].tint = 1 end
		end
		D.bg = 90
		wait(20)
		D.bg = 150
	end
	-- into the arena: both run to their marks, then dash in and meet in the centre
	runToMarks({[a] = markFor(a), [b] = markFor(b)}, 80)
	dashTo(pns, {[a] = b, [b] = a}, 52, 50)
	space(a, b, 46)
	-- beats
	local poseA, poseB = {}, {}
	for _, st in ipairs(ea.u.kit.poses) do if validState(a, st) then poseA[#poseA + 1] = st end end
	for _, st in ipairs(eb.u.kit.poses) do if validState(b, st) then poseB[#poseB + 1] = st end end
	for i, bt in ipairs(sc.beats) do
		local d = max(13, 27 - 3 * (i - 1)) + (sc.fated and 3 or 0)
		local imp = min(8, d - 5)
		face(a, b) face(b, a)
		if #poseA > 0 then player(a) if ownState(a) then changeState(poseA[(i - 1) % #poseA + 1]) end end
		if #poseB > 0 then player(b) if ownState(b) then changeState(poseB[(i - 1) % #poseB + 1]) end end
		V.power[sideA] = {rolling = true, t0 = V.now, untilT = V.now + 600}
		V.power[sideB] = {rolling = true, t0 = V.now, untilT = V.now + 600}
		for k = 1, imp do
			V.power[sideA].roll = D.S.rng:int(sc.skA.base, sc.skA.base + sc.skA.coins * sc.skA.coin)
			V.power[sideB].roll = D.S.rng:int(sc.skB.base, sc.skB.base + sc.skB.coins * sc.skB.coin)
			yield()
		end
		-- impact: freeze, spark at the contact point, shake, clang, the numbers lock
		local last = i == #sc.beats
		local g = gap(a, b)
		hitstop(last and 9 or 6)
		spark(a, last and 3 or 2, g / 2, -58, last and 1.3 or 1)
		shake(last and 14 or 8, last and 6 or 4)
		snd(a, 6, 0, 110)
		if last then snd(b, 5, 3) end
		V.power[sideA] = {val = bt.pa, win = bt.w == 1 or (bt.w ~= 0 and false) or nil, t0 = V.now, untilT = V.now + d + 6}
		V.power[sideB] = {val = bt.pb, win = bt.w == 2 or (bt.w ~= 0 and false) or nil, t0 = V.now, untilT = V.now + d + 6}
		if bt.w == 0 then
			V.pop({text = 'CLASH!', x = V.ax(0.5), y = 360, col = V.COL.white, size = 30, dur = 24})
		else
			local loseSide = bt.w == 1 and sideB or sideA
			local C = V.coins[loseSide]
			if C then C.broke, C.brokeT, C.left = C.left, V.now, bt.w == 1 and bt.cb or bt.ca end
			setMap(bt.w == 1 and b or a, '_wc_fl', 4)
		end
		local Ca, Cb = V.coins[sideA], V.coins[sideB]
		if Ca then for c = 1, min(bt.ha, Ca.left) do Ca.flash[c] = V.now end end
		if Cb then for c = 1, min(bt.hb, Cb.left) do Cb.flash[c] = V.now end end
		if not last then
			local kb = bt.w == 0 and {3, 3} or (bt.w == 1 and {2, 4.5} or {4.5, 2})
			setMap(a, '_wc_kb', kb[1] * ea.scale)
			setMap(b, '_wc_kb', kb[2] * eb.scale)
		end
		yield()
		yield()
		if i == 1 or last then shot(last and 'impact-final' or 'impact') end
		waitRaw(max(1, d - imp - 2))
		-- recoil and reset for the next beat
		if not last then
			stand(a) stand(b)
			space(a, b, 46)
			yield()
		end
	end
	-- result
	local w, l = sc.win, sc.lose
	local ew, el = D.E[w], D.E[l]
	V.pop({text = (#sc.beats > 1 and (#sc.beats .. ' CLASHES  -  ') or '') .. ew.name:upper() .. ' WINS', x = V.ax(0.5), y = 395,
		col = V.COL[ew.side], size = 36, dur = 46, scale0 = 1.5})
	local line = R.line(D.S, ew.u, 'clash_win', el.u)
	if line then caption(ew.side, '"' .. line .. '"', ew.name, V.COL[ew.side], 60) end
	stand(w) stand(l)
	wait(14)
	caption(ew.side, sc.winSkill.name, ew.name .. (sc.clashCount > 1 and string.format('  -  +%d%% clash bonus', floor(R.K.clashRound * sc.clashCount * 100)) or ''), V.COL[ew.side], 400)
	strikeWith(w, l, sc.winSkill, sc.hits)
	return pns
end

local function oneSidedScene(sc)
	local a, b = sc.a, sc.b
	local ea, eb = D.E[a], D.E[b]
	local pns = {a, b}
	sceneOpen(pns, 1.22)
	settle(pns, 45)
	caption(ea.side, sc.skA.name, ea.name .. '  -  ONE-SIDED ATTACK', V.COL[ea.side], 600)
	coinsShow(ea.side, sc.skA.coins, sc.skA.coins)
	if sc.defense ~= 'none' then
		caption(eb.side, sc.defense == 'guard' and 'GUARD' or 'EVADE', eb.name, V.COL[eb.side], 600)
	end
	if sc.skA.class == 'super' then spark(a, 100, 0, -50, 1) popAt(a, 'SUPER', V.COL.gold, 40, 40) D.bg = 90 wait(20) D.bg = 150 end
	local reach = clamp(sc.skA.reach or 40, 26, sc.skA.proj and 140 or 70)
	runToMarks({[a] = markFor(a, max(MARK, reach / 2 + 14)), [b] = markFor(b, 30)}, 80)
	dashTo({a}, {[a] = b}, reach + 6, 60)
	strikeWith(a, b, sc.skA, sc.hits, {guard = sc.defense == 'guard', evade = sc.defense == 'evade'})
	return pns
end

local function followScene(sc, pns)
	local f = sc.follow
	if not f then return pns end
	local ep, ev = D.E[f.by], D.E[f.to]
	if not ep or not ev or ev.u.dead and #f.hits == 0 then return pns end
	local isF = f.kind == 'followup'
	V.showBanner(isF and 'CANON PARTNERS' or 'TEAM ASSIST', isF and 'FOLLOW-UP' or 'ASSIST', isF and V.COL.gold or V.COL.cyan, isF and 40 or 30,
		ep.name:upper() .. '  -  ' .. f.sk.name)
	ep.tint, ep.dim, ep.inScene, ep.watch = 1, false, true, nil
	stopWalk(f.by)
	table.insert(pns, f.by)
	zoomOn({f.by, f.to}, 1.25)
	local line = R.line(D.S, ep.u, 'followup', D.E[sc.win] and D.E[sc.win].u)
	caption(ep.side, line and ('"' .. line .. '"') or f.sk.name, ep.name .. (isF and '  -  FOLLOW-UP' or '  -  ASSIST'), V.COL[ep.side], 300)
	coinsShow(ep.side, f.sk.coins, f.sk.coins)
	settle({f.by}, 30)
	local reach = clamp(f.sk.reach or 40, 26, f.sk.proj and 140 or 70)
	dashTo({f.by}, {[f.by] = f.to}, reach + 6, 70)
	shot('followup')
	strikeWith(f.by, f.to, f.sk, f.hits, {follow = true})
	log(string.format('%s P%d on P%d skill %s state %s dmg %d', f.kind, f.by, f.to, f.sk.name, tostring(f.sk.state),
		(function() local s = 0 for _, h in ipairs(f.hits) do s = s + h.dmg end return s end)()))
	return pns
end

local function sceneSummary(sc)
	local dmg = 0
	for _, h in ipairs(sc.hits or {}) do dmg = dmg + h.dmg end
	local s = string.format('scene %d turn %d %s P%d', D.scenes, D.S.turn, sc.kind, sc.a)
	if sc.b then s = s .. string.format(' vs P%d', sc.b) end
	if sc.kind == 'clash' then
		s = s .. string.format('%s beats %d win P%d skill %s(%s) dmg %d', sc.fated and ' FATED' or '', #sc.beats, sc.win,
			sc.winSkill.name, tostring(sc.winSkill.state), dmg)
	elseif sc.kind == 'onesided' then
		s = s .. string.format(' def %s skill %s(%s) dmg %d', sc.defense, sc.skA.name, tostring(sc.skA.state), dmg)
	elseif sc.kind == 'skip' then
		s = s .. ' ' .. sc.why
	end
	if sc.follow then s = s .. ' ' .. sc.follow.kind .. ' P' .. sc.follow.by end
	local hp = {}
	for _, pn in ipairs(D.order) do hp[#hp + 1] = string.format('P%d=%d', pn, D.E[pn].u.hp) end
	return s .. ' hp ' .. table.concat(hp, ' ')
end

-- One scene as a coroutine body. Every phase above waits with a bounded budget; the outer loop also
-- enforces a whole-scene deadline (watchdog) and cleans up whatever the scene left behind.
local function playScene(sc)
	-- Test aid: WOO_CLASH_FAULT = {stall = n, error = m} makes action scene n hang (the watchdog must cut it)
	-- and scene m raise an error (the director must fail open and hand the round back as a normal fight).
	local F = WOO_CLASH_FAULT
	if type(F) == 'table' and sc.kind ~= 'opening' and sc.kind ~= 'turn' then
		if F.stall == D.scenes then while true do yield() end end
		if F.error == D.scenes then error('injected fault (WOO_CLASH_FAULT.error)') end
		-- afterHold: fail the first scene that starts while a fighter is held down (attached KO path)
		if F.afterHold and D.holds and D.holds > 0 and not D.faultDone then
			D.faultDone = true
			error('injected fault while a fighter is held down (WOO_CLASH_FAULT.afterHold)')
		end
	end
	if sc.kind == 'opening' then opening() return end
	if sc.kind == 'turn' then turnScene(sc.order, sc.notes) return end
	if sc.kind == 'skip' then skipScene(sc) return end
	local pns
	if sc.kind == 'clash' then pns = clashScene(sc) else pns = oneSidedScene(sc) end
	pns = followScene(sc, pns)
	sceneClose(pns)
	disengage(pns)
end

local function budgetFor(sc)
	if sc.kind == 'opening' then return 900 end
	if sc.kind == 'turn' then return 160 end
	if sc.kind == 'skip' then return 120 end
	local b = 320 + 40 * #(sc.beats or {}) + 30 * #(sc.hits or {})
	if sc.follow then b = b + 260 + 30 * #sc.follow.hits end
	return b
end

-- Abandoned or finished scene: nothing it set may linger; the ledger wins on screen.
local function cleanup()
	for _, pn in ipairs(D.order) do
		local e = D.E[pn]
		e.vuln, e.dashing = false, false
		if player(pn) then
			mapSet('_wc_vx', 0)
			mapSet('_woo_on', 0)
			mapSet('_woo_keys', 0)
		end
		if not e.u.dead and e.disp ~= e.u.hp then e.disp = e.u.hp end
		if e.u.dead and not e.killing and not e.held and e.alive ~= false then
			e.disp = 0
			if player(pn) and alive() then holdOrKill(pn) end
		end
	end
	sceneClose(D.order)
end

-- ------------------------------------------------------------------ knock-outs
-- Proven route (spike 2026-12-04): with noKO cleared on EVERY fighter (a legacy character's assertSpecial
-- noKO is global), setLife(0) is a real KO on the next tick. Fallback: the ZSS lifeAdd kill. Last resort:
-- a time over, which the engine decides on life (the beaten side has 0).
local function processKills()
	local i = 1
	while i <= #D.killQ do
		local k = D.killQ[i]
		local e = D.E[k.pn]
		e.disp = 0
		local age = D.t - k.t0
		if player(k.pn) and alive() then
			if life() > 0 then setLife(0) end
			if age == 30 then mapSet('_wc_kill', 1) log(string.format('ko P%d: setLife route slow, ZSS kill', k.pn)) end
			if age == 240 then
				log(string.format('ko P%d did not fall in 240 ticks (character asserts noKO?): time over', k.pn))
				for _, pn in ipairs(D.order) do setMap(pn, '_wc_tf', 0) end
				D.timeOver = true
				setTime(0)
			end
			i = i + 1
		else
			log(string.format('ko P%d down after %d ticks%s', k.pn, age, e.attached and ' (attached)' or ''))
			-- frame it once the white K.O. flash has faded, so the sheet shows the fall, not the flash
			D.koShot = {kind = e.attached and 'ko-attached' or 'ko', at = math.max(D.t, (V.flashT or 0) + 8)}
			e.alive, e.killing = false, false
			table.remove(D.killQ, i)
		end
	end
end

-- ------------------------------------------------------------------ the director tick
local function nextScene()
	local S = D.S
	if not D.opened then
		D.opened = true
		return {kind = 'opening'}
	end
	if R.over(S) then return nil end
	local sc = R.step(S)
	if sc then return sc end
	local order, notes = R.newTurn(S)
	-- Test aid: WOO_CLASH_FAULT.focusEngine = side sends every foe at that side's engine-slot
	-- fighters (players 1-8) while any stands, so its attached fighters outlive them and the
	-- KO hold path runs deterministically. Off unless a test sets it.
	local F = WOO_CLASH_FAULT
	if type(F) == 'table' and F.focusEngine then
		local marks = {}
		for _, v in ipairs(S.sides[F.focusEngine] or {}) do
			if not v.dead and v.pn <= 8 then table.insert(marks, v) end
		end
		if #marks > 0 then
			for i, u in ipairs(order) do
				if u.side ~= F.focusEngine then u.target = marks[(i - 1) % #marks + 1].pn end
			end
		end
	end
	return {kind = 'turn', order = order, notes = notes}
end

-- per-phase cost, so a slow tick can be traced to sync, knock-outs, the scene or the overlay
local clock = os.clock
local function phase(k, t0)
	local dt = clock() - t0
	local P = D.prof.ph
	if not P[k] or dt > P[k].v then P[k] = {v = dt, t = D.t, kind = D.cur and D.cur.kind or '-'} end
	return clock()
end

local function tick()
	D.t = D.t + 1
	V.now = D.t
	local t0 = clock()
	V.geom()
	sync()
	t0 = phase('sync', t0)
	processKills()
	if D.koShot and D.t >= D.koShot.at then shot(D.koShot.kind) D.koShot = nil end
	-- Test aid: WOO_CLASH_FILM = {from = tick, to = tick, every = n} saves a frame every n ticks (motion review)
	local FILM = WOO_CLASH_FILM
	if type(FILM) == 'table' and D.t >= (FILM.from or 0) and D.t <= (FILM.to or 600) and (D.t - (FILM.from or 0)) % (FILM.every or 4) == 0 then
		screenshot()
		log(string.format('film tick %d scene %d', D.t, D.scenes or 0))
	end
	t0 = phase('kills', t0)
	if D.slowUntil and D.t >= D.slowUntil then setGameSpeed(D.speed0 or 0) D.slowUntil = nil end
	if #D.killQ == 0 then
		if not D.co then
			t0 = clock()
			pace()
			local sc = nextScene()
			t0 = phase('pick', t0)
			if sc then
				if sc.kind ~= 'opening' and sc.kind ~= 'turn' then D.scenes = D.scenes + 1 end
				D.cur, D.deadline = sc, D.t + budgetFor(sc)
				D.co = coroutine.create(playScene)
				D.coArg = sc
				if sc.kind ~= 'opening' and sc.kind ~= 'turn' then D.sceneLog = sceneSummary(sc) end
			else
				-- the ledger has a winner: the knock-out ends the round through the engine
				D.endT = D.endT or D.t
				if D.t - D.endT == 300 and not D.timeOver then
					log('ledger decided but the round is still running after 300 ticks: time over')
					for _, pn in ipairs(D.order) do setMap(pn, '_wc_tf', 0) end
					D.timeOver = true
					setTime(0)
				end
			end
		end
		if D.co then
			t0 = clock()
			local ok, e = resumeScene(D.co, D.coArg)
			t0 = phase('scene', t0)
			D.coArg = nil
			local dead = coroutine.status(D.co) == 'dead'
			if not ok then error('scene ' .. tostring(D.cur and D.cur.kind) .. ': ' .. tostring(e), 0) end
			if not dead and D.t > D.deadline then
				D.watchdogs = D.watchdogs + 1
				log(string.format('watchdog: %s scene cut after %d ticks', D.cur.kind, budgetFor(D.cur)))
				dead = true
			end
			if dead then
				D.co = nil
				t0 = clock()
				cleanup()
				t0 = phase('cleanup', t0)
				if D.sceneLog then log(D.sceneLog) D.sceneLog = nil end
				flush()
				phase('flush', t0)
			end
		end
	end
	t0 = clock()
	V.draw(D.t)
	phase('draw', t0)
end

-- ------------------------------------------------------------------ fail open
local function failOpen(e)
	local msg = tostring(e)
	buf[#buf + 1] = os.date('%Y-%m-%d %H:%M:%S ') .. 'CLASH ERROR ' .. msg .. ' (fighters handed back; the round goes on as a normal watch fight)'
	D.errors = (D.errors or 0) + 1
	D.failedKey = D.key
	pcall(release, 'error')
	flush()
end

local function idleCheck()
	if not player(1) then return end
	local rs = roundState()
	local key = matchNo() * 1000 + roundNo()
	if D.key ~= key then D.key, D.armState, D.opened, D.endT, D.timeOver = key, nil, false, nil, false end
	if rs ~= 2 or D.armState == 'done' or D.failedKey == key then return end
	if not D.armState then
		local on, how = wanted()
		if not on then D.armState = 'done' return end
		if not D.selftested then
			D.selftested = true
			local ok, fails, n = R.selftest()
			log(ok and string.format('SELFTEST PASS (%d checks)', n) or ('SELFTEST FAIL ' .. table.concat(fails, ', ')))
		end
		log('clash watch on (' .. how .. ')')
		local setup = D.currentSetup()
		if setup.battle == 'live' then
			-- everyone fights at once: the brain keeps piloting, the live module directs (duels, camera, moments)
			D.armState = 'done'
			if woo_brain then woo_brain.director = nil end
			D.prof = {sum = 0, n = 0, max = 0, slow = 0, ph = {}, slowAt = {}}
			D.t = 0
			-- fail open: an error while taking over leaves the round to the brain, with the live maps and HUD restored
			local ok, took = pcall(Live.take, setup)
			if ok and took then
				D.owned = 'live'
			elseif not ok then
				log('CLASH ERROR live take: ' .. tostring(took))
				D.failedKey = key
				pcall(Live.release, 'error')
			end
			return
		end
		if woo_brain then woo_brain.director = 'clash' end
		D.armState, D.armT = 'arming', 0
		return
	end
	if D.armState == 'arming' then
		-- give the brain one tick to stand down, then freeze everyone ourselves
		D.armT = D.armT + 1
		if D.armT >= 2 then
			D.armState = 'done'
			take()
		end
	end
end

hook.add('loop', 'woo_clash', function()
	if paused() then
		if D.owned then
			-- the pause menu reads every controller: hand the real mappings back until play resumes
			for pn, e in pairs(D.E) do
				if player(pn) and getRemapInput(pn) == DEAD_INPUT_SLOT then remapInput(pn, e.remap0 or pn) end
			end
			-- an options save from the pause menu must store the player's own frame rate
			pinFramerate(false)
		end
		return
	end
	if D.owned and not D.fpsPinned then pinFramerate(true) end
	if D.owned == 'live' then
		if not player(1) or roundState() >= 3 then
			pcall(Live.release, roundState and roundState() >= 3 and 'round over' or 'match over')
			D.owned = false
			return
		end
		local t0 = os.clock()
		local ok, e = pcall(Live.tick)
		local dt = os.clock() - t0
		D.t = (D.t or 0) + 1
		D.prof.sum, D.prof.n, D.prof.max = D.prof.sum + dt, D.prof.n + 1, max(D.prof.max, dt)
		if dt > 1 / 60 then D.prof.slow = D.prof.slow + 1 end
		if not ok then
			buf[#buf + 1] = os.date('%Y-%m-%d %H:%M:%S ') .. 'CLASH ERROR ' .. tostring(e) .. ' (live: duels lifted; the round goes on as a normal watch fight)'
			D.errors = (D.errors or 0) + 1
			D.failedKey = D.key
			pcall(Live.release, 'error')
			D.owned = false
			flush()
		elseif D.t % 600 == 0 then
			log(string.format('live perf avg %.3f ms max %.3f ms slow %d', D.prof.sum / D.prof.n * 1000, D.prof.max * 1000, D.prof.slow))
		end
		return
	end
	if not D.owned then
		local ok, e = pcall(idleCheck)
		if not ok then failOpen(e) end
		return
	end
	if not player(1) or roundState() >= 3 then
		release(roundState and roundState() >= 3 and 'round over' or 'match over')
		return
	end
	local t0 = os.clock()
	local ok, e = pcall(tick)
	local dt = os.clock() - t0
	D.prof.sum, D.prof.n, D.prof.max = D.prof.sum + dt, D.prof.n + 1, max(D.prof.max, dt)
	if dt > 1 / 60 then -- ticks that cost a whole frame
		D.prof.slow = D.prof.slow + 1
		if #D.prof.slowAt < 12 then
			table.insert(D.prof.slowAt, string.format('%d:%.0fms:%s', D.t, dt * 1000, D.cur and D.cur.kind or '-'))
		end
	end
	if not ok then failOpen(e) end
end)

-- ------------------------------------------------------------------ team launch (up to 6 a side)
-- Players 1-8 carry 4 a side; fighters 5 and 6 of a side are attached characters of a generated copy of the
-- chosen stage (woo/logs/clash-stage-<log>-a.def / -b.def, alternating, because the engine reuses a loaded stage
-- with the same path). Every path in the copy that resolves next to the original def is rewritten to that
-- folder, so the copy loads the same art and music. One routine (applyTeams + attachStage) serves the
-- command line (hook main.f_commandLine), the select screen (hook launchFight) and the menu's own launch.
-- one pair per log stream, so two engines running side by side (test tools) never share a stage copy
local STAGE_TAG = (LOG_PATH:gsub('\\', '/'):match('([^/]+)%.%w+$') or 'brain'):gsub('[^%w%-]', '')
local STAGE_OUT = {'woo/logs/clash-stage-' .. STAGE_TAG .. '-a.def', 'woo/logs/clash-stage-' .. STAGE_TAG .. '-b.def'}
local TEAM_MAX, ENGINE_SIDE = 6, 4

local function readFile(path)
	local f = io.open(path, 'rb')
	if not f then return nil end
	local s = f:read('*a')
	f:close()
	return s
end
local function normDef(def)
	def = tostring(def or ''):gsub('\\', '/')
	local at = def:lower():find('chars[^/]*/')
	if at then def = def:sub(at) end
	return def
end
local function isGenerated(def) return type(def) == 'string' and def:lower():find('woo/logs/clash%-stage%-') ~= nil end

-- [Info] name and displayname of a character def: players 9-12 are recognised by these at the fight
local function defNames(def)
	local txt = readFile(def)
	if not txt then return nil, nil end
	txt = '\n' .. txt:gsub('\r', '')
	local function field(k)
		local v = txt:match('\n%s*' .. k .. '%s*=%s*"([^"\n]*)"') or txt:match('\n%s*' .. k .. '%s*=%s*([^;\n]*)')
		return v and (v:gsub('^%s+', ''):gsub('%s+$', '')) or nil
	end
	return field('[Nn][Aa][Mm][Ee]'), field('[Dd][Ii][Ss][Pp][Ll][Aa][Yy][Nn][Aa][Mm][Ee]')
end

local SUMMARY
local function summary()
	if SUMMARY then return SUMMARY end
	SUMMARY = {}
	local first = true
	for line in (readFile('woo/roster/summary.csv') or ''):gmatch('[^\r\n]+') do
		if first then first = false else
			local def, disp, series, tier = line:match('^([^,]*),([^,]*),([^,]*),([^,]*)')
			if def then SUMMARY[def:lower()] = {def = def, display = disp, series = series, tier = tonumber(tier) or 3} end
		end
	end
	return SUMMARY
end

-- everyone on the select list that has a roster profile
local function candidates()
	local sum, out, seen = summary(), {}, {}
	for _, c in ipairs((type(main) == 'table' and main.t_selChars) or {}) do
		if type(c) == 'table' and c.def and c.char_ref and c.skip ~= 1 then
			local def = normDef(c.def)
			local k = def:lower()
			local row = sum[k]
			if row and not seen[k] then
				seen[k] = true
				out[#out + 1] = {def = def, ref = c.char_ref, series = row.series, tier = row.tier, name = row.display}
			end
		end
	end
	-- a short select list (a test sandbox, a small custom roster): the whole profiled roster on disk joins in;
	-- those fighters are added to the select list when picked (charRef)
	if #out < 4 * 6 then
		local keys = {}
		for k in pairs(sum) do keys[#keys + 1] = k end
		table.sort(keys)
		for _, k in ipairs(keys) do
			local row = sum[k]
			if not seen[k] and fileExists(row.def) then
				seen[k] = true
				out[#out + 1] = {def = row.def, series = row.series, tier = row.tier, name = row.display}
			end
		end
	end
	return out
end

local function loreEntry(c)
	local prof = loadProfile(c.def)
	local lore = prof and type(prof.lore) == 'table' and prof.lore or {}
	local function list(v) return type(v) == 'table' and v or {} end
	return {def = c.def, ref = c.ref, pal = c.pal, name = prof and prof.display or c.name, series = prof and prof.series or c.series,
		tier = prof and tonumber(prof.tier) or c.tier or 3, key = type(lore.key) == 'string' and lore.key or c.def:lower(),
		groups = list(lore.groups), partners = list(lore.partners), rivals = list(lore.rivals)}
end

local function seriesPool(cands, series, pool, have)
	for _, c in ipairs(cands) do
		if c.series == series and not have[c.def] then
			have[c.def] = true
			pool[#pool + 1] = loreEntry(c)
		end
	end
end

local function distinctKeys(pool)
	local k, n = {}, 0
	for _, e in ipairs(pool) do if not k[e.key] then k[e.key] = true n = n + 1 end end
	return n
end

-- weighted pick of a series with at least `need` fighters (bigger series a little more often)
local function pickSeries(cands, need, rng, skip)
	local count = {}
	for _, c in ipairs(cands) do
		if c.series and c.series ~= '' and not R.COLLECTIVE[c.series] and c.series ~= skip then count[c.series] = (count[c.series] or 0) + 1 end
	end
	local names, total = {}, 0
	for s, n in pairs(count) do if n >= need then names[#names + 1] = s end end
	table.sort(names)
	for _, s in ipairs(names) do total = total + math.sqrt(count[s]) end
	if total <= 0 then return nil end
	local r = rng:next() * total
	for _, s in ipairs(names) do
		r = r - math.sqrt(count[s])
		if r <= 0 then return s end
	end
	return names[#names]
end

-- Two lore-matched teams for the viewer: a canon set from one series against its rivals or a second set.
local function autoTeams(size, rng)
	local cands = candidates()
	if #cands < 2 then return nil, 'no roster profiles on the select list' end
	size = clamp(size, 1, TEAM_MAX)
	local pool, have = {}, {}
	local a = pickSeries(cands, size, rng)
	if a then seriesPool(cands, a, pool, have) end
	if distinctKeys(pool) < 2 * size then
		local b = pickSeries(cands, size, rng, a) or pickSeries(cands, 1, rng, a)
		if b then seriesPool(cands, b, pool, have) end
	end
	if distinctKeys(pool) < 2 * size then
		for _, c in ipairs(cands) do if not have[c.def] then have[c.def] = true pool[#pool + 1] = loreEntry(c) end if #pool > 60 then break end end
	end
	local ta, tb = R.loreTeams(pool, size, rng)
	return {ta, tb}, a
end

-- Fill hand-picked sides to 6 with the best lore matches (partner, then group, then series).
local function fillTeams(picked, rng)
	local cands = candidates()
	local pool, have, series = {}, {}, {}
	local teams = {{}, {}}
	for side = 1, 2 do
		for _, m in ipairs(picked[side]) do
			local e = loreEntry(m)
			teams[side][#teams[side] + 1] = e
			if e.series then series[e.series] = true end
		end
	end
	for s in pairs(series) do seriesPool(cands, s, pool, have) end
	if distinctKeys(pool) < 2 * TEAM_MAX then
		local extra = pickSeries(cands, TEAM_MAX, rng)
		if extra then seriesPool(cands, extra, pool, have) end
	end
	local taken = {}
	for side = 1, 2 do for _, e in ipairs(teams[side]) do taken[e.key] = true end end
	for side = 1, 2 do
		teams[side] = R.fillTeam(teams[side], pool, TEAM_MAX, rng, taken, teams[3 - side])
		for _, e in ipairs(teams[side]) do taken[e.key] = true end
	end
	return teams
end

local function charRef(def)
	local k = def:lower()
	local r = main.t_charDef and main.t_charDef[k]
	if r then return r end
	for _, c in ipairs(main.t_selChars or {}) do
		if c.def and c.char_ref and normDef(c.def):lower() == k then return c.char_ref end
	end
	if fileExists(def) and start and start.f_getCharRef then return start.f_getCharRef(def) end
	return nil
end

-- Engine slots for the first 4 of a side, the plan for the rest (attached). selectNow: select them here
-- (command line, menu launch); otherwise the select screen's loader selects start.p[side].t_selected.
local function applyTeams(teams, selectNow)
	-- slot: the fighter's place in its side's list (pick order), which orders the lineup and the set pairs
	local plan = {attached = {}, size = {0, 0}, slot = {}}
	for side = 1, 2 do
		local eng = {}
		for _, m in ipairs(teams[side] or {}) do
			m.ref = m.ref or charRef(m.def)
			if m.ref and fileExists(m.def) and plan.size[side] < TEAM_MAX then
				plan.size[side] = plan.size[side] + 1
				m.slot = plan.size[side]
				if #eng < ENGINE_SIDE then
					eng[#eng + 1] = m
				else
					local nm, dn = defNames(m.def)
					plan.attached[#plan.attached + 1] = {def = m.def, side = side, name = nm, disp = dn, slot = m.slot}
				end
			end
		end
		local n = #eng
		if n == 0 then error('side ' .. side .. ' has no fighter that can be loaded') end
		start.p[side].teamMode = n > 1 and 1 or 0
		start.p[side].numChars = n
		start.p[side].t_selected = {}
		start.p[side].t_selTemp = {}
		setTeamMode(side, start.p[side].teamMode, n)
		for i, m in ipairs(eng) do
			local pn = start.f_getPlayerNo(side, i)
			plan.slot[pn] = m.slot
			local pal = m.pal or 1
			if selectNow then selectChar(side, m.ref, pal) end
			table.insert(start.p[side].t_selected, {ref = m.ref, pal = pal, pn = pn})
			setCom(pn, 8)
		end
	end
	return plan
end

-- the copy of the stage with the attached fighters
local function buildStage(src, attached)
	local txt = readFile(src)
	if not txt then return nil, 'cannot read ' .. src end
	local dir = src:gsub('\\', '/'):match('^(.*/)') or ''
	local adds = {}
	for i, a in ipairs(attached) do adds[#adds + 1] = string.format('attachedchar%s = %s', i == 1 and '' or tostring(i), a.def) end
	local out, inInfo, added = {}, false, false
	for line in (txt .. '\n'):gmatch('([^\n]*)\n') do
		line = line:gsub('\r$', '')
		local sec = line:match('^%s*%[([^%]]*)%]')
		if sec then
			inInfo = sec:lower():match('^%s*info%s*$') ~= nil
			out[#out + 1] = line
			if inInfo and not added then
				for _, l in ipairs(adds) do out[#out + 1] = l end
				added = true
			end
		elseif inInfo and line:lower():match('^%s*attachedchar%d*%s*=') then
			-- the stage's own attached characters give way to the team's
		else
			local key, eq, val, rest = line:match('^(%s*[^;=]-%s*)(=%s*)([^;]-)(%s*;.*)$')
			if not key then
				key, eq, val = line:match('^(%s*[^;=]-%s*)(=%s*)(.-)%s*$')
				rest = ''
			end
			if key and val and val ~= '' then
				val = val:gsub('%s+$', '')
				local q = val:match('^"(.*)"$')
				local raw = q or val
				if raw:find('%.%w+$') and not raw:find(',') and not raw:find('^[/\\]') and not raw:find('^%a:')
					and fileExists(dir .. raw) then
					line = key .. eq .. (q and ('"' .. dir .. raw .. '"') or (dir .. raw)) .. rest
				end
			end
			out[#out + 1] = line
		end
	end
	if not added then
		table.insert(out, 1, '[Info]')
		for i, l in ipairs(adds) do table.insert(out, 1 + i, l) end
	end
	D.stageFlip = (D.stageFlip or 0) % 2 + 1
	local path = STAGE_OUT[D.stageFlip]
	local f = io.open(path, 'wb')
	if not f then return nil, 'cannot write ' .. path end
	f:write(table.concat(out, '\r\n') .. '\r\n')
	f:close()
	return path
end

local function stageSource(rng)
	local no = getStageNo()
	local st = no and no > 0 and main.t_selStages and main.t_selStages[no]
	local def = st and st.def
	if isGenerated(def) then def = D.stageSrc end
	if def then return def end
	local pool = {}
	for _, ref in ipairs((main.t_includeStage and main.t_includeStage[1]) or {}) do
		local s2 = main.t_selStages[ref]
		if s2 and s2.def and not isGenerated(s2.def) then pool[#pool + 1] = s2.def end
	end
	if #pool == 0 then
		for _, s2 in ipairs(main.t_selStages or {}) do if s2.def and not isGenerated(s2.def) then pool[#pool + 1] = s2.def end end
	end
	if #pool == 0 then return nil end
	return pool[rng:int(1, #pool)]
end

local function attachStage(plan, rng)
	if #plan.attached == 0 then return true end
	local src = stageSource(rng)
	if not src then return false, 'no stage to copy' end
	local path, err = buildStage(src, plan.attached)
	if not path then return false, err end
	local ref = main.f_addStage(path, 1)
	if not ref then return false, 'the engine refused ' .. path end
	selectStage(ref)
	D.stageSrc = src
	plan.stage, plan.stageSrc = path, src
	return true
end

local function teamText(list)
	local t = {}
	for _, m in ipairs(list or {}) do t[#t + 1] = m.def end
	return table.concat(t, ' | ')
end

-- Shared tail of every launch path: field the teams, write the stage, keep the plan for take().
local function launchTeams(teams, selectNow, rng, how)
	local plan = applyTeams(teams, selectNow)
	local ok, err = attachStage(plan, rng)
	if not ok then
		log('attached fighters dropped (' .. tostring(err) .. '): the fight goes on with 4 a side')
		plan.attached = {}
	end
	plan.how = how
	D.plan = plan
	log(string.format('launch %s %dv%d stage %s from %s | side 1: %s | side 2: %s', how, plan.size[1], plan.size[2],
		tostring(plan.stage or 'as selected'), tostring(plan.stageSrc or '-'), teamText(teams[1]), teamText(teams[2])))
	flush()
	return plan
end
D.buildStage, D.autoTeams, D.fillTeams = buildStage, autoTeams, fillTeams

local function launchRng(seed) return R.rng(seed or seedFor()) end

-- command line (run_match.py): WOO_CLASH_TEAMS fields exact teams, WOO_CLASH_AUTO lore teams
local function prepareCommandLine()
	D.plan = nil
	local teams, how
	if type(WOO_CLASH_TEAMS) == 'table' then
		teams = {{}, {}}
		for side = 1, 2 do
			for _, def in ipairs(WOO_CLASH_TEAMS[side] or {}) do teams[side][#teams[side] + 1] = {def = normDef(def)} end
		end
		how = 'teams'
	elseif type(WOO_CLASH_AUTO) == 'table' then
		local rng = launchRng(tonumber(WOO_CLASH_AUTO.seed))
		local why
		teams, why = autoTeams(tonumber(WOO_CLASH_AUTO.size) or TEAM_MAX, rng)
		if not teams then log('lore teams: ' .. tostring(why)) return end
		how = 'lore ' .. tostring(why)
		return launchTeams(teams, true, rng, how)
	else
		return
	end
	return launchTeams(teams, true, launchRng(), how)
end

-- ------------------------------------------------------------------ match setup
-- The viewer's setup (matchups, lineup, pairs, fill) lasts the session: CLASH WATCH PICK's setup screen sets
-- it, CLASH WATCH 6V6 uses it too. Test aid: WOO_CLASH_SETUP = {match, lineup, fill, pairs} before any screen.
function D.currentSetup()
	return D.setup or R.setupDefaults(WOO_CLASH_SETUP)
end

local SETUP_KEYS = {up = {'U'}, down = {'D'}, left = {'L'}, right = {'R'}, ok = {'a', 'b', 'c', 'x', 'y', 'z', 's'}, back = {'m'}}
local function setupName(m)
	local nm, dn = defNames(m.def)
	local s = tostring(dn or nm or (m.def or ''):match('([^/]+)%.def$') or '?'):upper()
	if #s > 18 then s = s:sub(1, 17) .. '.' end
	return s
end
local function setupSnd(which)
	pcall(function()
		local c = motif.option_info.cursor[which].snd
		sndPlay(motif.Snd, c[1], c[2])
	end)
end
-- The setup screen, between the select screen and the fight. Test aid: WOO_CLASH_SETUP_KEYS = a list of
-- actions ('up', 'down', 'left', 'right', 'ok', 'back') played one every 8 frames, then 'back';
-- WOO_CLASH_SETUP_SHOTS = frame numbers to screenshot.
function D.runSetup(picked)
	local names = {{}, {}}
	for side = 1, 2 do
		for i, m in ipairs(picked[side]) do names[side][i] = setupName(m) end
	end
	local st = R.setupScreen(names, D.currentSetup())
	local script = type(WOO_CLASH_SETUP_KEYS) == 'table' and WOO_CLASH_SETUP_KEYS or nil
	local shots = {}
	for _, f in ipairs(type(WOO_CLASH_SETUP_SHOTS) == 'table' and WOO_CLASH_SETUP_SHOTS or {}) do shots[f] = true end
	V.init()
	resetKey()
	esc(false)
	local f, si = 0, 1
	while not st.done do
		f = f + 1
		local act
		if script then
			if f % 8 == 0 then act = script[si] or 'back' si = si + 1 end
		elseif f <= 12 then
			-- a button still held from the select screen's last pick must not change the first row
			resetKey()
			esc(false)
		elseif esc() then
			esc(false)
			act = 'back'
		else
			for _, k in ipairs({'up', 'down', 'left', 'right', 'ok', 'back'}) do
				if getInput(-1, SETUP_KEYS[k]) then act = k break end
			end
		end
		if act then
			local row = st.rows[st.cur]
			R.setupInput(st, act)
			setupSnd(st.done and 'done' or 'move')
			if script then log(string.format('setup key %s on %s', act, row.id)) end
		end
		clearColor(0, 0, 0)
		V.setupDraw(st, R, f)
		if shots[f] then screenshot() end
		refresh()
	end
	resetKey()
	esc(false)
	D.setup = st.s
	local pr = {}
	for a = 1, #names[1] do pr[#pr + 1] = a .. '>' .. tostring(st.s.pairs[a]) end
	log(string.format('setup chosen: battle %s, teams %s, matchups %s, lineup %s, pairs %s', st.s.battle or 'live',
		st.s.fill and 'fill' or 'as picked', st.s.match, st.s.lineup, table.concat(pr, ' ')))
	flush()
	return st.s
end

-- select screen (CLASH WATCH PICK): exactly the fighters picked, then the setup screen; FILL TO 6 there
-- fills short sides with lore matches; 1 vs 1 without fill stays a duel
local function preparePick()
	D.plan = nil
	local picked = {{}, {}}
	for side = 1, 2 do
		for _, v in ipairs(start.p[side].t_selected or {}) do
			local def = normDef(getCharFileName(v.ref))
			picked[side][#picked[side] + 1] = {def = def, ref = v.ref, pal = v.pal}
		end
	end
	local ok, s = pcall(D.runSetup, picked)
	if not ok then
		log('setup screen failed (' .. tostring(s) .. '): the fight goes on with the last setup')
		s = D.currentSetup()
	end
	if #picked[1] <= 1 and #picked[2] <= 1 and not s.fill then log('pick: 1 vs 1 stays a duel') flush() return end
	local rng = launchRng()
	if s.fill then return launchTeams(fillTeams(picked, rng), false, rng, 'pick filled') end
	return launchTeams(picked, false, rng, 'pick')
end

-- The CLASH WATCH entry's own launch (main.f_randomtest is the template): two lore teams of 6 straight
-- into the fight, then back to the menu.
function D.launchAuto()
	local size = tonumber(WOO_CLASH_MENU_SIZE or '') or TEAM_MAX
	main.f_default()
	setGameMode('watch')
	D.armed = true
	clearSelected()
	resetGameParams()
	local rng = launchRng()
	local ok, err = pcall(function()
		local teams, series = autoTeams(size, rng)
		if not teams then error(series) end
		start.f_setStage()
		launchTeams(teams, true, rng, 'menu lore ' .. tostring(series))
		start.f_setRounds(nil, {})
		-- one round: a Clash Watch battle is one long fight, not a best of three
		setMatchWins(1, 1)
		setMatchWins(2, 1)
	end)
	if not ok then
		log('menu launch failed: ' .. tostring(err))
		flush()
		D.armed = false
		return
	end
	loadStart(start.f_buildLoadStartParams())
	game()
	D.armed, D.plan = false, nil
	bgReset(motif[main.background].BGDef)
	playBgm({source = 'motif.title', interrupt = true})
	fadeInInit(motif[main.group].fadein.FadeData)
end

if type(hook) == 'table' and hook.add then
	hook.add('main.f_commandLine', 'woo_clash', function()
		if not wanted() then return end
		local ok, err = pcall(prepareCommandLine)
		if not ok then log('launch prep failed: ' .. tostring(err)) flush() end
	end)
	hook.add('launchFight', 'woo_clash', function()
		if not (D.armed and D.pick and gameMode() == 'watch') then return end
		local ok, err = pcall(preparePick)
		if not ok then log('pick prep failed: ' .. tostring(err)) flush() end
	end)
end

-- ------------------------------------------------------------------ main menu entries: CLASH WATCH
-- Added at load, before main.f_start() builds the menu. The motif files stay untouched: the entries are
-- appended to the parsed motif table after WATCH. CLASH WATCH launches two lore teams of 6 at once;
-- CLASH WATCH PICK is Watch mode's select screen plus the Clash Watch flag and the setup screen.
local ENTRIES = {
	{key = 'clashwatch', text = 'CLASH WATCH 6V6', card = 'auto'},
	{key = 'clashpick', text = 'CLASH WATCH PICK', card = 'pick'},
}
local function addMenuEntry()
	if type(main) ~= 'table' or type(main.t_itemname) ~= 'table' or type(motif) ~= 'table' then return false end
	local menu = motif.title_info and motif.title_info.menu
	if type(menu) ~= 'table' or type(menu.itemname) ~= 'table' or type(menu.itemname_order) ~= 'table' then return false end
	main.t_itemname.clashwatch = function(t, item)
		D.armed, D.pick = true, false
		setGameMode('watch')
		hook.run('main.t_itemname', t, item)
		return D.launchAuto
	end
	main.t_itemname.clashpick = function(t, item)
		D.armed, D.pick = true, true
		local r = main.t_itemname.watch(t, item)
		-- the select screen asks only how many fighters a side gets, 1 to 6 (the engine's team mode is the
		-- director's business: LIVE or TURNS is the setup screen's BATTLE row; fighters 5 and 6 join as
		-- attached characters). The engine counts the picks with its TURNS size, which can go to 6.
		main.numTurns = {1, TEAM_MAX}
		return r
	end
	-- CLASH WATCH PICK's team menu: one item, SIZE with the 1-6 size icons, instead of SINGLE / SIMUL /
	-- TURNS / TAG (a choice the setup screen makes again after the picks)
	local titles = {}
	local function setTitles(side, text)
		local tm = motif.select_info and motif.select_info['p' .. side] and motif.select_info['p' .. side].teammenu
		if type(tm) ~= 'table' then return end
		for _, k in ipairs({'selftitle', 'enemytitle'}) do
			local ti = tm[k]
			if type(ti) == 'table' and ti.TextSpriteData then
				titles[side .. k] = titles[side .. k] or ti.text or ''
				pcall(textImgSetText, ti.TextSpriteData, text or titles[side .. k])
			end
		end
	end
	hook.add('start.selectScreen.teamMenu', 'woo_clash', function(side, t)
		if not (D.armed and D.pick and gameMode() == 'watch') then
			setTitles(side, nil) -- every other mode keeps the motif's own title
			return
		end
		for i = #t, 1, -1 do table.remove(t, i) end
		t[1] = {itemname = 'turns', displayname = 'SIZE', mode = 2}
		main.numTurns = {1, TEAM_MAX}
		start.p[side].numTurns = clamp(start.p[side].numTurns or 2, 1, TEAM_MAX)
		setTitles(side, 'TEAM SIZE')
		if side == 2 then log(string.format('pick: team menu SIZE 1-%d (sizes %d and %d)', TEAM_MAX,
			start.p[1].numTurns or 0, start.p[2].numTurns or 0)) end
	end)
	hook.add('main.t_itemname', 'woo_clash', function(t, item)
		local k = type(t) == 'table' and type(t[item]) == 'table' and t[item].itemname or nil
		D.armed = k == 'clashwatch' or k == 'clashpick'
		D.pick = k == 'clashpick'
	end)
	local watchName = menu.itemname.watch
	-- picture menus (one glyph per item, like this pack's Jump Force motif) get a drawn card instead of text
	D.cardMenu = type(watchName) == 'string' and #watchName <= 1
	local before
	for i, k in ipairs(menu.itemname_order) do
		if k == 'watch' then before = menu.itemname_order[i + 1] break end
	end
	-- a picture menu shows the WATCH picture for these entries, with the card drawn on the WATCH tile
	local ok = true
	local cards = {}
	for _, en in ipairs(ENTRIES) do
		ok = main.f_appendItemname(menu, '', en.key, D.cardMenu and watchName or en.text, before) and ok
		cards[en.key] = en.card
	end
	if D.cardMenu then
		local draw = main.f_menuCommonDraw
		main.f_menuCommonDraw = function(t, item, cursorPosY, moveTxt, sec, bg, skipClear, opts)
			local card = not skipClear and type(t) == 'table' and type(t[item]) == 'table' and cards[t[item].itemname]
			if not card then return draw(t, item, cursorPosY, moveTxt, sec, bg, skipClear, opts) end
			clearColor(bg.bgclearcolor[1], bg.bgclearcolor[2], bg.bgclearcolor[3])
			draw(t, item, cursorPosY, moveTxt, sec, bg, true, opts)
			D.menuT = (D.menuT or 0) + 1
			V.menuCard(D.menuT, card)
			refresh()
		end
	end
	return ok
end
local okMenu, menuErr = pcall(addMenuEntry)
D.menuAdded = okMenu and menuErr

-- -woo.clashtest: run the rules self-test at load and log it (also runs on the first Clash Watch fight)
if flagOn(getCommandLineValue('-woo.clashtest')) then
	local ok, fails, n = R.selftest()
	log(ok and string.format('SELFTEST PASS (%d checks)', n) or ('SELFTEST FAIL ' .. table.concat(fails, ', ')))
	D.selftested = true
end
log(string.format('woo_clash %s loaded (rules %s, menu entry %s%s)', VERSION, R.VERSION, tostring(D.menuAdded),
	okMenu and '' or (': ' .. tostring(menuErr))))
flush()

return D
