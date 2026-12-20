--[[ Clash Watch live battlefield (BATTLE: LIVE on the setup screen, the default).

Everyone fights at once, for real. The Woo brain pilots players 1-8 and the engine AI players 9-12; this module
only directs: it pairs the fighters into duels (the setup's MATCHUPS), lets each fighter be hit by its current
duel foes only (bridge maps _wc_hb1..3, hitBy by player number) and shows the brain those foes alone
(woo_brain.duel), keeps the duels in lanes across the stage, follows the hottest fight with the camera and
stages the moments: K.O.s, supers, big hits, trades (CLASH!), fated rivals, partner switches.

Loaded by external/mods/woo_clash.lua, which hands it the shared pieces through L.init(ctx).
]]

local L = {}
local floor, min, max, abs = math.floor, math.min, math.max, math.abs
local function clamp(v, a, b) return v < a and a or (v > b and b or v) end

local C -- ctx: D, R, V, log, flush, shot, setMap, pinFramerate, buildFighters, seedFor, MAPS
local R, V

-- tuning (ticks at 60 a second)
L.OPEN = 150            -- opening: banners while everyone squares up
L.MIX_EVERY = {600, 960} -- MIX-UP: two calm duels swap partners every 10-16 s
L.ROTATE_EVERY = 900    -- ROTATE: every duel shifts one place every 15 s
L.TIMER_FREE = 240 * 60 -- the round timer is frozen for the first 4 minutes, then runs out the normal way
L.LANE_SPAN = 520       -- the duels spread over at most this many stage units
L.LANE_GAP = 170        -- and stand at most this far apart
L.FOCUS_HOLD = 120      -- the camera stays on a fight at least this long
L.RUSH_FAR = 170        -- a fighter idle this far from its duel foe ...
L.RUSH_WAIT = 40        -- ... for this many ticks dashes in (afterimage glide, no push)
L.RUSH_SPEED = 9        -- stage units a tick
L.RUSH_STOP = 75        -- and stops this far in front of its foe
L.GUARD_BREAK = 4       -- blocked hits within GUARD_WINDOW ticks break the guard for GUARD_DOWN ticks
L.GUARD_WINDOW = 300
L.TRADE = 20            -- both fighters of a duel take a fresh hit within this many ticks: CLASH!
L.GUARD_DOWN = 90
L.HOT = 6               -- below this heat the battlefield is calm: wide shot
-- Battle pace: every bit of life a fighter loses (hits, helpers, projectiles, throws) is multiplied by the pace, applied
-- by the director as extra life loss (never below 1 life: the next hit knocks out). By the larger side's size; a crowd
-- lands fewer hits (each fighter can only hurt its duel foe), so the pace grows with the battle. Lua-side on purpose:
-- DefenceMulSet means the opposite for MUGEN-format characters (Ikemen mulType 0) and a root's AttackMulSet misses
-- the damage its helpers deal.
L.PACE = {[1] = 1, [2] = 1.6, [3] = 1.8, [4] = 2.0, [5] = 2.4, [6] = 2.8}
L.PACE_MANY = 2.8
L.SUDDEN = 60 * 60     -- sudden death from 60 s: damage taken x SUDDEN_STEP every SUDDEN_EVERY ticks
L.SUDDEN_EVERY = 20 * 60
L.SUDDEN_STEP = 1.25

local LIVE_MAPS = {'_wc_live', '_wc_hb1', '_wc_hb2', '_wc_hb3', '_wc_team', '_wc_cond', '_wc_tf', '_wc_zs', '_wc_zx',
	'_wc_zy', '_wc_inv', '_wc_noko', '_wc_kill', '_wc_mv', '_wc_shk', '_wc_sha', '_wc_hs', '_wc_spk', '_wc_spx',
	'_wc_spy', '_wc_sps', '_wc_fl', '_wc_ai', '_wc_dim', '_wc_back', '_wc_np', '_wc_bg', '_wc_home', '_wc_hx', '_wc_hv', '_wc_turn', '_wc_ng'}

function L.init(ctx)
	C, R, V = ctx, ctx.R, ctx.V
end

local function log(m) C.log(m) end
local function nameOf(e) return (e and e.name or '?'):upper() end
local function attackerCol(side) return V.COL[side] or V.COL.white end

-- ------------------------------------------------------------------ fighters
local function readFighter(e)
	if not player(e.pn) then e.gone = true return end
	e.alive = alive()
	e.life, e.lifeMax = life(), lifeMax()
	e.power = power()
	e.mtype, e.stype, e.st = moveType(), stateType(), stateNo()
	e.wx = (tonumber(map('_wc_wx')) or 0) / e.scale
	e.sx, e.sy = screenPosX(), screenPosY()
end

local function standing(e) return e and not e.gone and not e.down and not e.held and e.alive end

local function engineAllies(side, but)
	local n = 0
	for _, e in pairs(L.E) do
		if e.side == side and e.pn <= 8 and e ~= but and standing(e) then n = n + 1 end
	end
	return n
end
local function attachedStanding(side)
	for _, e in pairs(L.E) do
		if e.side == side and e.attached and standing(e) then return true end
	end
	return false
end

-- ------------------------------------------------------------------ duels
local function duelOf(pn)
	for i, d in ipairs(L.duels) do
		for s = 1, 2 do for _, x in ipairs(d[s]) do if x == pn then return d, i end end end
	end
end

local function applyDuels(duels, why)
	local old = L.foes or {}
	-- heat and the camera's duel carry over through the fighters that stay (a K.O. cut survives the re-pair it causes)
	local heatOf, focusPn, secondPn = {}, {}, {}
	for _, d in ipairs(L.duels or {}) do
		for s = 1, 2 do
			for _, pn in ipairs(d[s]) do
				heatOf[pn] = max(heatOf[pn] or 0, d.heat or 0)
				if d == L.focus then focusPn[pn] = true end
				if d == L.second then secondPn[pn] = true end
			end
		end
	end
	local newFocus, newSecond
	for _, d in ipairs(duels) do
		for s = 1, 2 do
			for _, pn in ipairs(d[s]) do
				d.heat = max(d.heat or 0, heatOf[pn] or 0)
				if focusPn[pn] and standing(L.E[pn]) and not newFocus then newFocus = d end
				if secondPn[pn] and standing(L.E[pn]) and not newSecond then newSecond = d end
			end
		end
	end
	if L.focus then L.focus = newFocus end
	if L.second then L.second = newSecond ~= newFocus and newSecond or nil end
	L.duels = duels
	L.foes = R.duelFoes(duels)
	L.switches = (L.switches or 0) + (why == 'switch' and 1 or 0)
	local parts = {}
	for _, d in ipairs(duels) do
		d.t0 = L.t
		d.heat = d.heat or 0
		local a, b = {}, {}
		for _, pn in ipairs(d[1]) do a[#a + 1] = 'P' .. pn end
		for _, pn in ipairs(d[2]) do b[#b + 1] = 'P' .. pn end
		parts[#parts + 1] = table.concat(a, '+') .. ' vs ' .. table.concat(b, '+')
		-- a new foe: note it, and a small VS tag over the fighter (not at the opening, where banners talk)
		for s = 1, 2 do
			for _, pn in ipairs(d[s]) do
				local e = L.E[pn]
				local f = d[3 - s][1]
				local was = old[pn] and old[pn][1]
				if f and was ~= f then
					e.faced[f] = (e.faced[f] or 0) + 1
					e.lastFoe = f
					if L.t > L.OPEN and L.E[f] then
						V.pop({text = 'VS ' .. nameOf(L.E[f]), size = 18, dur = 70, rise = 10, scale0 = 1.2,
							col = attackerCol(3 - s), track = function()
								if player(pn) then return screenPosX(), screenPosY() - 118 end
							end})
					end
				end
			end
		end
	end
	if woo_brain then woo_brain.duel = L.foes end
	log(string.format('duels %s t %d: %s', why, L.t, table.concat(parts, ', ')))
end

local function fighterList(only)
	local fs = {}
	for _, e in pairs(L.E) do
		if standing(e) and (not only or only[e.pn]) then
			e.cur = L.foes and L.foes[e.pn] and L.foes[e.pn][1] or nil
			fs[#fs + 1] = e
		end
	end
	return fs
end

-- the whole battlefield again (start, a fall, a rotation): current duels are kept where the mode allows
local function repairAll(why)
	local fs = fighterList()
	local duels = R.assignDuels(fs, L.setup, L.rng, L.rot)
	applyDuels(duels, why)
end

-- MIX-UP: two calm duels swap partners (no one in hitstun, both duels at least 6 s old)
local function mixSwitch(force)
	if #L.duels < 2 then return false end
	local calm = {}
	for _, d in ipairs(L.duels) do
		local ok = force or L.t - (d.t0 or 0) >= 360
		for s = 1, 2 do
			for _, pn in ipairs(d[s]) do
				local e = L.E[pn]
				if not e or (e.mtype == 'H' and not force) then ok = false end
			end
		end
		if ok then calm[#calm + 1] = d end
	end
	if #calm < 2 then return false end
	table.sort(calm, function(a, b) return (a.t0 or 0) < (b.t0 or 0) end)
	local only = {}
	for k = 1, 2 do for s = 1, 2 do for _, pn in ipairs(calm[k][s]) do only[pn] = true end end end
	local fs = fighterList(only)
	for _, e in ipairs(fs) do e.cur = nil end
	local swapped = R.assignDuels(fs, {match = 'mixup'}, L.rng)
	local keep = {}
	for _, d in ipairs(L.duels) do if d ~= calm[1] and d ~= calm[2] then keep[#keep + 1] = d end end
	for _, d in ipairs(swapped) do keep[#keep + 1] = d end
	applyDuels(keep, 'switch')
	return true
end

-- ------------------------------------------------------------------ lanes
-- The duels are spread across the stage, ordered by where they already are. A duel away from its lane drifts
-- there while its fighters are not attacking or being hit, so fights never pile into one crowd.
local function lanes()
	local n = #L.duels
	if n < 2 then return end
	local mids = {}
	for _, d in ipairs(L.duels) do
		local sum, k = 0, 0
		for s = 1, 2 do for _, pn in ipairs(d[s]) do
			local e = L.E[pn]
			if standing(e) then sum, k = sum + e.wx, k + 1 end
		end end
		d.mid = k > 0 and sum / k or 0
		mids[#mids + 1] = d
	end
	table.sort(mids, function(a, b) return a.mid < b.mid end)
	local gap = min(L.LANE_GAP, L.LANE_SPAN / (n - 1))
	for i, d in ipairs(mids) do
		local want = (i - (n + 1) / 2) * gap
		local dx = want - d.mid
		if abs(dx) > 40 then
			local step = clamp(dx * 0.02, -1.4, 1.4)
			for s = 1, 2 do for _, pn in ipairs(d[s]) do
				local e = L.E[pn]
				if standing(e) and e.mtype == 'I' and player(pn) then mapSet('_wc_mv', step * e.scale * facing()) end
			end end
		end
	end
end

-- ------------------------------------------------------------------ heat and camera
local function duelScore(d)
	local lo = 1
	for s = 1, 2 do for _, pn in ipairs(d[s]) do
		local e = L.E[pn]
		if standing(e) and e.lifeMax and e.lifeMax > 0 then lo = min(lo, e.life / e.lifeMax) end
	end end
	return (d.heat or 0) + (d.rival and 5 or 0) + (1 - lo) * 6 + ((#d[1] > 1 or #d[2] > 1) and 2 or 0)
end

local function heatTick()
	for _, d in ipairs(L.duels) do
		d.heat = (d.heat or 0) * 0.985
		local att, hurt = false, false
		for s = 1, 2 do for _, pn in ipairs(d[s]) do
			local e = L.E[pn]
			if standing(e) then
				if e.mtype == 'A' then att = true end
				if e.mtype == 'H' then hurt = true end
			end
		end end
		if att and hurt then d.heat = d.heat + 0.35 end
		if att then d.heat = d.heat + 0.05 end
		d.rival = false
		local a, b = L.E[d[1][1]], L.E[d[2][1]]
		if a and b and a.u and b.u and R.rivals(a.u, b.u) then d.rival = true end
	end
end
local function heatAdd(pn, v)
	local d = duelOf(pn)
	if d then d.heat = (d.heat or 0) + v end
	return d
end

local function pickFocus()
	local best, bv, second, sv
	for _, d in ipairs(L.duels) do
		local v = duelScore(d)
		if not bv or v > bv then second, sv, best, bv = best, bv, d, v
		elseif not sv or v > sv then second, sv = d, v end
	end
	local cur = L.focus
	local alive = false
	for _, d in ipairs(L.duels) do if d == cur then alive = true end end
	if not alive then cur = nil end
	local cv = cur and duelScore(cur) or -1
	if not cur or L.t >= (L.focusLock or 0) and best ~= cur and bv > cv * 1.25 + 4 and L.t - (L.focusT or 0) >= L.FOCUS_HOLD then
		if best ~= cur then
			L.focus, L.focusT = best, L.t
			L.focusSwitches = (L.focusSwitches or 0) + 1
			if best and bv >= L.HOT then
				for s = 1, 2 do for _, pn in ipairs(best[s]) do
					local e = L.E[pn]
					if standing(e) then
						V.pop({text = nameOf(e), size = 16, dur = 50, rise = 6, scale0 = 1, col = attackerCol(s),
							track = function() if player(pn) then return screenPosX(), screenPosY() - 100 end end})
					end
				end end
				C.shot('focus')
			end
		end
	end
	L.second = (second and sv and bv and sv >= bv * 0.7 and sv >= L.HOT) and second or nil
	return L.focus and duelScore(L.focus) or 0
end

local function frame(pns)
	local lo, hi, my, n, ground = math.huge, -math.huge, 0, 0, 0
	for _, pn in ipairs(pns) do
		local e = L.E[pn]
		if standing(e) then
			lo, hi, my, n = min(lo, e.sx), max(hi, e.sx), my + e.sy, n + 1
		end
	end
	if n == 0 then return nil end
	for _, e in pairs(L.E) do if standing(e) then ground = max(ground, e.sy) end end
	my = my / n
	ground = max(ground, my)
	local G = V.G
	local cz = cameraZoom() or 1
	if cz <= 0 then cz = 1 end
	local s = clamp(G.W / max(1, hi - lo + 170), 1, 1.9)
	local gx = (lo + hi) / 2 - G.W / 2
	local gy = clamp((ground - C.D.FEET * G.H) / s, -90, max(0, (G.H - ground) * (1 - 1 / s)))
	return {s = s, x = gx * cz, y = gy * cz, gx = gx, gy = gy, ground = ground}
end

local function camera(score)
	local Z
	if score >= L.HOT or L.t < (L.focusLock or 0) then
		L.hotT = L.t
		local pns = {}
		local function add(d) if d then for s = 1, 2 do for _, pn in ipairs(d[s]) do pns[#pns + 1] = pn end end end end
		add(L.focus)
		local Z1 = frame(pns)
		if L.second then
			add(L.second)
			local Z2 = frame(pns)
			if Z2 and Z2.s >= 1.08 then Z1 = Z2 end
		end
		Z = Z1
	elseif L.t - (L.hotT or -999) < 90 and L.Z then
		Z = L.Z -- a beat after the action cools, then the wide shot
	end
	L.Z = Z
	if Z then
		V.zoom.tz, V.zoom.tpx, V.zoom.tpy, V.zoom.ay = Z.s, Z.gx, Z.gy, Z.ground
	else
		V.zoom.tz, V.zoom.tpx, V.zoom.tpy = 1, 0, 0
	end
	return Z
end

-- ------------------------------------------------------------------ moments
local function moment(kind, pn)
	L.moments[kind] = (L.moments[kind] or 0) + 1
	log(string.format('moment %s P%d t %d', kind, pn, L.t))
end

local function knockOut(e)
	e.down = true
	moment('ko', e.pn)
	local d = heatAdd(e.pn, 60)
	if d then L.focus, L.focusT, L.focusLock = d, L.t, L.t + 90 end
	V.pop({text = 'K.O.', size = 56, dur = 70, rise = 20, scale0 = 2.2, col = V.COL.red, clear = true,
		sx = e.sx, sy = e.sy - 95})
	V.flashT, V.flashCol = V.now, V.COL.white
	C.setMap(L.cond, '_wc_hs', 18)
	C.setMap(L.cond, '_wc_shk', 16)
	C.setMap(L.cond, '_wc_sha', 7)
	C.shot('ko')
end

local function hits()
	for _, e in pairs(L.E) do
		if standing(e) then
			local dmg = (e.lastLife or e.life) - e.life
			if dmg > 0 and L.mul > 1 and e.life > 1 and player(e.pn) then
				-- the battle pace (see L.PACE)
				local extra = floor(dmg * (L.mul - 1) + 0.5)
				local to = max(1, e.life - extra)
				if to < e.life then
					setLife(to)
					L.paceDmg = (L.paceDmg or 0) + (e.life - to)
					dmg = dmg + (e.life - to)
					e.life = to
				end
			end
			if dmg > 0 then
				e.hitT = L.t
				local frac = dmg / max(1, e.lifeMax)
				local d = heatAdd(e.pn, 120 * frac)
				if frac >= 0.12 and L.t - (e.bigT or -999) > 45 and d and (d == L.focus or d == L.second) then
					e.bigT = L.t
					moment('bighit', e.pn)
					V.pop({text = floor(frac * 100 + 0.5) .. '%', size = 30, dur = 40, rise = 26, scale0 = 1.6,
						col = attackerCol(3 - e.side), sx = e.sx, sy = e.sy - 90})
					C.setMap(L.cond, '_wc_shk', 6)
					C.setMap(L.cond, '_wc_sha', 3)
					C.shot('bighit')
				end
				-- a trade: both sides of one duel take a fresh hit (not already reeling) within a few ticks
				if e.mtypeWas ~= 'H' then e.freshT = L.t end
				if d and e.freshT == L.t and L.t - (d.clashT or -999) > 90 then
					for _, f in ipairs(L.foes[e.pn] or {}) do
						local o = L.E[f]
						if o and o ~= e and o.freshT and L.t - o.freshT <= L.TRADE then
							d.clashT = L.t
							d.heat = d.heat + 25
							moment('clash', e.pn)
							V.pop({text = 'CLASH!', size = 46, dur = 45, rise = 14, scale0 = 2, col = V.COL.gold, clear = true,
								sx = (e.sx + o.sx) / 2, sy = min(e.sy, o.sy) - 110})
							C.setMap(L.cond, '_wc_hs', 8)
							C.shot('clash')
							break
						end
					end
				end
			end
			-- a super: a big power spend while attacking (simul teams share one power bar: one call-out per side)
			if e.lastPower and e.lastPower - e.power >= 900 and e.mtype == 'A' and L.t - (e.superT or -999) > 120
				and (L.superSide[e.side] or -999) ~= L.t and (e.st ~= e.lastSt or L.t - (e.stT or 0) <= 3) then
				L.superSide[e.side] = L.t
				e.superT = L.t
				heatAdd(e.pn, 35)
				moment('super', e.pn)
				if L.focus ~= duelOf(e.pn) then V.pop({text = 'SUPER', size = 34, dur = 50, rise = 18, scale0 = 1.8, col = V.COL.violet,
					track = function() if player(e.pn) then return screenPosX(), screenPosY() - 130 end end}) end
				if L.focus == duelOf(e.pn) and not V.banner then V.showBanner(nameOf(e), 'SUPER MOVE', V.COL[e.side], 45) end
				C.shot('super')
			end
			-- the first exchange of a fated pair gets its banner
			local foe = L.foes[e.pn] and L.E[L.foes[e.pn][1]]
			if foe and e.u and foe.u and R.rivals(e.u, foe.u) and dmg > 0 then
				local key = min(e.pn, foe.pn) .. ':' .. max(e.pn, foe.pn)
				if not L.fated[key] then
					L.fated[key] = true
					moment('fated', e.pn)
					V.showBanner('FATED CLASH', nameOf(e) .. '  VS  ' .. nameOf(foe), V.COL.crimson, 70, 'rivals settle it')
					heatAdd(e.pn, 20)
					C.shot('fated')
				end
			end
		end
		if e.st ~= e.lastSt then e.stT = L.t end
		-- guard break: a fighter that blocks hit after hit (an AI guards almost everything) has its guard broken
		if standing(e) and e.st and e.st >= 150 and e.st <= 155 and not (e.lastSt and e.lastSt >= 150 and e.lastSt <= 155) then
			L.blocks = L.blocks + 1
			e.blocks = e.blocks or {}
			e.blocks[#e.blocks + 1] = L.t
			while e.blocks[1] and L.t - e.blocks[1] > L.GUARD_WINDOW do table.remove(e.blocks, 1) end
			if #e.blocks >= L.GUARD_BREAK and player(e.pn) then
				e.blocks = {}
				L.breaks = L.breaks + 1
				mapSet('_wc_ng', L.GUARD_DOWN)
				heatAdd(e.pn, 15)
				moment('guardbreak', e.pn)
				V.pop({text = 'GUARD BREAK!', size = 28, dur = 45, rise = 18, scale0 = 1.6, col = V.COL.gold,
					sx = e.sx, sy = e.sy - 110})
				C.setMap(L.cond, '_wc_shk', 5)
				C.setMap(L.cond, '_wc_sha', 3)
				C.shot('guardbreak')
			end
		end
		e.lastLife, e.lastPower, e.mtypeWas, e.lastSt = e.life, e.power, e.mtype, e.st
	end
end

-- The engine ends the round when every fighter of a side in players 1-8 is down; players 9-12 do not count.
-- The last of a side's players 1-8 can not be knocked out while an attached teammate stands: at 0 life it is
-- held down (lying, untouchable, K.O. on the HUD) and falls for real when its side's attached fighters are down.
local function holds()
	for _, e in pairs(L.E) do
		if player(e.pn) and not e.gone then
			if e.held then
				if not attachedStanding(e.side) then
					e.held, e.down = false, true
					mapSet('_wc_inv', 0)
					mapSet('_wc_noko', 0)
					mapSet('_wc_kill', 1)
					log(string.format('held P%d falls: its side has no attached fighter left', e.pn))
				else
					mapSet('_wc_inv', 1)
					mapSet('_wc_noko', 1)
					if life() ~= 1 and alive() then setLife(1) end
					if stateNo() ~= 5150 and getStateOwnerPlayerNo() == e.pn then selfState(5150) end
				end
			elseif e.pn <= 8 and standing(e) then
				local last = engineAllies(e.side, e) == 0 and attachedStanding(e.side)
				mapSet('_wc_noko', last and 1 or 0)
				if last and e.life <= 0 then
					e.held = true
					L.holds = (L.holds or 0) + 1
					knockOut(e)
					e.down = false -- held, not out: it keeps its side in the round
					log(string.format('hold P%d: last of side %d in players 1-8 while attached fighters stand', e.pn, e.side))
				end
			end
		end
	end
end

-- ------------------------------------------------------------------ take, tick, release
function L.take(setup)
	local list, why = C.buildFighters()
	if not list then
		log('live: not taking this round: ' .. tostring(why))
		return false
	end
	L.E, L.t, L.duels, L.foes, L.focus, L.second = {}, 0, {}, nil, nil, nil
	L.focusLock, L.focusT, L.hotT, L.Z, L.open = nil, nil, nil, nil, nil -- the module table lives across rounds
	L.setup = R.setupDefaults(setup)
	L.rot, L.moments, L.fated, L.holds, L.switches, L.focusSwitches = 0, {}, {}, 0, 0, 0
	L.superSide, L.passes, L.sudden, L.rushes, L.breaks, L.blocks, L.paceDmg = {}, 0, 0, 0, 0, 0, 0
	L.mixT = nil
	local seed = (C.seedFor() or 1) + matchNo() * 1000 + roundNo() * 17
	L.rng = R.rng(seed)
	local units = {}
	for _, e in ipairs(list) do
		L.E[e.pn] = e
		e.faced = {}
		local u = R.newUnit({pn = e.pn, side = e.side, slot = e.slot, prof = e.prof, name = e.name})
		e.u = u
		e.key, e.rivals, e.groups, e.partners = u.key, u.rivals, u.groups, u.partners
		units[#units + 1] = u
		if player(e.pn) then
			for _, k in ipairs(LIVE_MAPS) do mapSet(k, 0) end
			mapSet('_wc_live', 1)
			if e.attached then mapSet('_wc_team', e.side) end
		end
	end
	for _, u in ipairs(units) do if not u.slot then u.slot = 99 end end
	local size = 0
	for side = 1, 2 do
		local n = 0
		for _, e in ipairs(list) do if e.side == side then n = n + 1 end end
		size = max(size, n)
	end
	L.pace = L.PACE[size] or L.PACE_MANY
	L.mul = L.pace
	L.S = R.newFight(units, seed, L.setup)
	for _, e in ipairs(list) do e.slot = e.u.slot end
	V.init()
	V.reset()
	V.prewarm()
	V.now = 0
	C.pinFramerate(true)
	if setFightScreenElements then pcall(setFightScreenElements, {active = false, bars = false}) L.barsHidden = true end
	-- the brain's debug overlay (shown for the first seconds of a round) would print over the battle
	if woo_brain and WOO_CLASH_BRAINTRACE then woo_brain.trace = tonumber(WOO_CLASH_BRAINTRACE) end -- test aid
	if woo_brain and woo_brain.overlay == 'auto' then woo_brain.overlay, L.overlay0 = 'off', 'auto' end
	for _, e in ipairs(list) do
		V.plates[e.pn] = {name = nameOf(e), side = e.side, morale = 0, alive = true, hp = 1, hpMax = 1}
	end
	log(string.format('live take round %d match %d seed %d fighters %d (%dv%d) pace %.1f', roundNo(), matchNo(),
		seed, #list, #L.S.sides[1], #L.S.sides[2], L.pace))
	log(string.format('setup: battle live, matchups %s, lineup %s', L.setup.match, L.setup.lineup))
	for _, e in ipairs(list) do
		log(string.format('fighter P%d %s side %d slot %d tier %d %s%s', e.pn, e.def, e.side, e.slot, e.u.tier, e.u.persona,
			e.attached and ' attached' or ''))
	end
	for side = 1, 2 do
		for _, b in ipairs(L.S.banners[side]) do log(string.format('resonance side %d %s %s', side, b.kind, b.label)) end
	end
	for _, e in pairs(L.E) do readFighter(e) end
	repairAll('start')
	-- opening banners: the strongest resonance per side, then the rivals
	L.open = {}
	for side = 1, 2 do
		local b = L.S.banners[side][1]
		if b then L.open[#L.open + 1] = {'TEAM RESONANCE  -  SIDE ' .. side, b.label, V.COL[side], 'side ' .. side .. ' fights as one'} end
	end
	for i, rp in ipairs(L.S.rivalPairs) do
		if i > 2 then break end
		local a, b = L.E[rp[1]], L.E[rp[2]]
		if a and b then L.open[#L.open + 1] = {'RIVALS', nameOf(a) .. '  VS  ' .. nameOf(b), V.COL.crimson, 'a fated clash awaits'} end
	end
	if #L.open == 0 then L.open[1] = {'CLASH WATCH', 'LIVE BATTLE', V.COL.gold, #L.S.sides[1] .. ' VS ' .. #L.S.sides[2]} end
	C.flush()
	return true
end

local function conductor()
	for pn = 1, 8 do
		local e = L.E[pn]
		if e and standing(e) then return pn end
	end
	for _, e in pairs(L.E) do if standing(e) then return e.pn end end
end

function L.tick()
	L.t = L.t + 1
	V.now = L.t
	V.geom()
	for _, e in pairs(L.E) do readFighter(e) end
	-- falls the engine made (attached fighters, players 1-8 that are not the last of their side)
	for _, e in pairs(L.E) do
		if not e.down and not e.held and not e.gone and (not e.alive or e.life <= 0) and not (e.pn <= 8 and
			engineAllies(e.side, e) == 0 and attachedStanding(e.side)) then
			knockOut(e)
		end
	end
	L.cond = conductor()
	holds()
	-- duels: re-pair after a fall, on the mode's clock
	local broken = false
	for _, d in ipairs(L.duels) do
		for s = 1, 2 do
			local any = false
			for _, pn in ipairs(d[s]) do if standing(L.E[pn]) then any = true end end
			if not any then broken = true end
		end
	end
	if broken then
		repairAll('fall')
	elseif L.setup.match == 'mixup' and L.t > L.OPEN then
		L.mixT = L.mixT or (L.t + L.MIX_EVERY[1] + floor(L.rng:next() * (L.MIX_EVERY[2] - L.MIX_EVERY[1])))
		if L.t >= L.mixT and (mixSwitch(L.t >= L.mixT + 300) or L.t >= L.mixT + 300) then
			L.mixT = L.t + L.MIX_EVERY[1] + floor(L.rng:next() * (L.MIX_EVERY[2] - L.MIX_EVERY[1]))
		end
	elseif L.setup.match == 'rotate' and L.t > L.OPEN and L.t % L.ROTATE_EVERY == 0 then
		L.rot = L.rot + 1
		repairAll('rotate')
	end
	-- engage: a fighter standing idle far from its duel foe dashes in (an own or engine AI only fights the nearest enemy)
	for _, e in pairs(L.E) do
		local f = nil
		if standing(e) then
			local fd = math.huge
			for _, pn in ipairs(L.foes[e.pn] or {}) do
				local o = L.E[pn]
				if standing(o) and abs(o.wx - e.wx) < fd then f, fd = o, abs(o.wx - e.wx) end
			end
		end
		if e.rushing then
			if not f or not standing(e) or e.mtype == 'H' or abs(e.wx - e.rushX) <= 12 or L.t - e.rushT > 120 then
				e.rushing = false
				if player(e.pn) then
					mapSet('_wc_home', 0)
					if f and ((f.wx > e.wx) ~= (facing() > 0)) then mapSet('_wc_turn', 1) end
				end
			end
		elseif f and e.mtype == 'I' and e.stype ~= 'A' and abs(f.wx - e.wx) > L.RUSH_FAR then
			e.idleFar = (e.idleFar or 0) + 1
			if e.idleFar >= L.RUSH_WAIT and L.t - (e.rushT or -999) > 90 and player(e.pn) then
				local dir = f.wx > e.wx and 1 or -1
				e.rushing, e.rushT, e.rushX, e.idleFar = true, L.t, f.wx - dir * L.RUSH_STOP, 0
				L.rushes = L.rushes + 1
				mapSet('_wc_hx', e.rushX * e.scale)
				mapSet('_wc_hv', L.RUSH_SPEED * e.scale)
				mapSet('_wc_home', 1)
				mapSet('_wc_ai', 14)
				if (dir > 0) ~= (facing() > 0) then mapSet('_wc_turn', 1) end
			end
		else
			e.idleFar = 0
		end
	end
	-- who may hit whom, the conductor's screen-wide maps, the HUD
	for _, e in pairs(L.E) do
		if player(e.pn) and not e.gone then
			mapSet('_wc_live', 1)
			if e.attached then mapSet('_wc_team', e.side) end
			-- the bridge has three hitBy slots: a fighter with more foes (the last one standing) is open to the nearest three
			local foes = (standing(e) and L.foes[e.pn]) or {}
			if #foes > 3 then
				local near = {}
				for _, pn in ipairs(foes) do if standing(L.E[pn]) then near[#near + 1] = pn end end
				table.sort(near, function(a, b) return abs(L.E[a].wx - e.wx) < abs(L.E[b].wx - e.wx) end)
				foes = near
			end
			mapSet('_wc_hb1', foes[1] or 0)
			mapSet('_wc_hb2', foes[2] or 0)
			mapSet('_wc_hb3', foes[3] or 0)
			mapSet('_wc_cond', e.pn == L.cond and 1 or 0)
			local BF = woo_brain and woo_brain.F and woo_brain.F[e.pn]
			local passing = standing(e) and BF and BF.duelPass and BF.duelPass >= (BF.now or 0) - 2
			if passing == nil then passing = false end
			if passing and not e.passing then L.passes = L.passes + 1 end
			e.passing = passing
			mapSet('_wc_np', (passing or e.rushing) and 1 or 0)
			mapSet('_wc_tf', L.t < L.TIMER_FREE and 1 or 0)
			if passing and e.mtype == 'I' then
				local f = L.foes[e.pn] and L.E[L.foes[e.pn][1]]
				if f then mapSet('_wc_mv', (f.wx > e.wx and 1.6 or -1.6) * e.scale * facing()) end
			end
		end
		local P = V.plates[e.pn]
		if P then
			P.alive = standing(e)
			P.hp, P.hpMax = max(0, e.life or 0), max(1, e.lifeMax or 1)
			if not P.alive then P.hp = 0 end
			P.status = (e.down or e.held) and 'DOWN' or nil
			P.focus = false
		end
	end
	if L.t <= L.OPEN then
		local k = #L.open
		local per = floor(L.OPEN / max(1, k))
		local i = floor((L.t - 1) / per) + 1
		if (L.t - 1) % per == 0 and L.open[i] then
			local b = L.open[i]
			V.showBanner(b[1], b[2], b[3], per - 4, b[4])
			if i == 1 then C.shot('banner') end
		end
	end
	-- sudden death: from 60 s on, every 20 s the battle pace grows 25% (see L.PACE)
	if L.t >= L.SUDDEN and (L.t - L.SUDDEN) % L.SUDDEN_EVERY == 0 then
		L.sudden = (L.sudden or 0) + 1
		L.mul = L.mul * L.SUDDEN_STEP
		if L.sudden == 1 then V.showBanner('SUDDEN DEATH', 'EVERY HIT HURTS MORE', V.COL.red, 70) end
		log(string.format('sudden death step %d t %d damage x%.2f', L.sudden, L.t, L.mul))
	end
	hits()
	heatTick()
	lanes()
	local score = pickFocus()
	if L.focus then
		for s = 1, 2 do for _, pn in ipairs(L.focus[s]) do if V.plates[pn] then V.plates[pn].focus = true end end end
	end
	local Z = camera(score)
	if L.cond and player(L.cond) then
		mapSet('_wc_tf', L.t < L.TIMER_FREE and 1 or 0)
		if Z then
			local e = L.E[L.cond]
			mapSet('_wc_zs', Z.s)
			mapSet('_wc_zx', Z.x * e.scale)
			mapSet('_wc_zy', Z.y * e.scale)
		else
			mapSet('_wc_zs', 0)
		end
	end
	-- test aid: WOO_CLASH_FILM = {from, to, every} saves frames for motion review
	local FM = WOO_CLASH_FILM
	if type(FM) == 'table' and L.t >= (FM.from or 0) and L.t <= (FM.to or 0) and (L.t - (FM.from or 0)) % (FM.every or 6) == 0 then
		screenshot()
	end
	if WOO_CLASH_POSLOG and L.t % (tonumber(WOO_CLASH_POSLOG) or 60) == 0 then
		local parts = {}
		for pn = 1, 12 do
			local e = L.E[pn]
			if e and standing(e) then
				parts[#parts + 1] = string.format('P%d:%d@%.0f%s%s L%d>%s', pn, e.side, e.wx, e.mtype, e.stype, e.life or -1,
					table.concat(L.foes[pn] or {}, '+'))
			end
		end
		local cm = {}
		if L.cond and player(L.cond) then cm = {map('_wc_cond'), map('_wc_tf'), map('_wc_live'), stateNo(), getStateOwnerPlayerNo()} end
		log(string.format('livepos %d timer %s cond P%s [%s] focus %s heat %.1f %s', L.t, tostring(timeRemaining and timeRemaining()),
			tostring(L.cond), table.concat(cm, ','), L.focus and table.concat(L.focus[1], '+') or '-', score, table.concat(parts, ' ')))
	end
	V.draw(L.t)
	if L.t % 120 == 0 then C.flush() end
end

function L.release(why)
	for pn, e in pairs(L.E or {}) do
		if player(pn) then
			for _, k in ipairs(LIVE_MAPS) do mapSet(k, 0) end
			if e.held and alive() then selfState(0) end
		end
	end
	if woo_brain then
		woo_brain.duel = nil
		if L.overlay0 and woo_brain.overlay == 'off' then woo_brain.overlay = L.overlay0 end
		L.overlay0 = nil
	end
	if L.barsHidden and setFightScreenElements then pcall(setFightScreenElements, {active = true, bars = true}) L.barsHidden = false end
	C.pinFramerate(false)
	local m = {}
	for _, k in ipairs({'ko', 'clash', 'super', 'bighit', 'fated', 'guardbreak'}) do m[#m + 1] = k .. ' ' .. (L.moments and L.moments[k] or 0) end
	log(string.format('live release (%s) after %d ticks: switches %d focus %d holds %d passes %d rushes %d sudden %d moments %s', why,
		L.t or 0, L.switches or 0, L.focusSwitches or 0, L.holds or 0, L.passes or 0, L.rushes or 0, L.sudden or 0, table.concat(m, ' ')))
	log(string.format('live blocks %d guard breaks %d pace x%.1f extra damage %d', L.blocks or 0, L.breaks or 0, L.pace or 1,
		L.paceDmg or 0))
	V.reset()
	L.E = {}
	C.flush()
end

return L
