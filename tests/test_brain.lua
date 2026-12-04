-- Exercise the real round summary, adaptation and second-wind code with engine-result fixtures.
-- Run with Lua 5.1 from the repository root; the same file can run as an isolated engine module.
local f = assert(io.open('external/mods/woo_brain.lua', 'r'))
local source = f:read('*a')
f:close()
local selected, outcomes, messages, maps = 1, {}, {}, {}
local hooks = {}
local sink = {write = function(_, line) messages[#messages + 1] = line end, close = function() end}
local env = setmetatable({
	getCommandLineValue = function() return nil end,
	io = {open = function(_, mode) if mode == 'a' then return sink end end},
	hook = {add = function(_, name, fn) hooks[name] = fn end}, addHotkey = function() end,
	player = function(pn) selected = pn return outcomes[pn] ~= nil end,
	win = function() return outcomes[selected] == 'win' end,
	lose = function() return outcomes[selected] == 'loss' end,
	drawGame = function() return outcomes[selected] == 'draw' end,
	mapSet = function(key, value) maps[key] = value end, setAILevel = function() end,
}, {__index = _G})
local chunk = assert(loadstring(source .. '\nreturn W, summary, applyRound, step, heart, resonance, knowOf, met, standDown'))
setfenv(chunk, env)
local W, summary, applyRound, step, heart, resonance, knowOf, met, standDown = chunk()

local function fighter(pn)
	return {def = 'fixture' .. pn .. '.def', mode = 'overmind', ban = {}, stats = {},
		tries = 0, landed = 0, guards = 0, iq = 0.5, roundsLost = 0, opp = {}, adapt = {},
		mem = {enemy = {dmg = {melee = 100}, rounds = 0}}, T = {atk = 1, def = 1, ai = 6}}
end

local function run(result, lives)
	outcomes, messages, maps = result, {}, {}
	W.F, W.round, W.verbose = {}, 1, false
	local snapshots = {}
	for pn, value in ipairs(lives) do
		W.F[pn] = fighter(pn)
		snapshots[pn] = {pn = pn, side = pn % 2 == 1 and 1 or 2, life = value, lifeMax = 1000}
	end
	summary(snapshots)
	return table.concat(messages)
end

-- Both fighters can survive a time-over; zero life is not the loss criterion.
local text = run({'win', 'loss'}, {900, 500})
assert(W.F[2].roundsLost == 1, 'time-over loser must receive a loss')
assert(W.F[1].roundsLost == 0, 'time-over winner must not receive a loss')
assert(math.abs(W.F[2].adapt.enemy.melee - 0.60) < 1e-9, 'loser must learn at the loss rate')
assert(math.abs(W.F[1].adapt.enemy.melee - 0.27) < 1e-9, 'winner must learn at the win rate')
assert(text:find('result=loss', 1, true), 'round log must expose the authoritative outcome')
applyRound(W.F[2], {pn = 2}, true, 2)
assert(W.F[2].secondWind > 0, 'eligible time-over loser must receive second wind next round')
assert(maps._woo_atk > 1 and maps._woo_def > 1, 'second wind must reach the fighter maps')

run({'loss', 'win'}, {400, 800})
assert(W.F[1].roundsLost == 1 and W.F[2].roundsLost == 0, 'either side can lose on time')
run({'loss', 'win'}, {0, 800})
assert(W.F[1].roundsLost == 1 and W.F[2].roundsLost == 0, 'KO outcomes must remain correct')
text = run({'draw', 'draw'}, {0, 0})
assert(W.F[1].roundsLost == 0 and W.F[2].roundsLost == 0, 'double KO is a draw, not two losses')
assert(text:find('result=draw', 1, true) and not text:find('won round', 1, true), 'draws must be labelled as draws')
run({'draw', 'draw'}, {500, 500})
assert(W.F[1].roundsLost == 0 and W.F[2].roundsLost == 0, 'time-over draw must not increment losses')
run({'win', 'loss', 'win', 'loss'}, {0, 500, 800, 0})
assert(W.F[1].roundsLost == 0 and W.F[3].roundsLost == 0, 'KO member of winning team still wins')
assert(W.F[2].roundsLost == 1 and W.F[4].roundsLost == 1, 'all losing-team members receive the loss')

-- Morale: who a fighter is decides how it takes a blow.
local function soul(persona, ...)
	local F = {persona = persona, traits = {}, morale = 0}
	for _, tr in ipairs({...}) do F.traits[tr] = true end
	return F
end
local plain, proud, wild, calm, loyal = soul('brawler'), soul('warrior', 'proud'), soul('berserker'), soul('effortless'), soul('brawler', 'loyal')
for _, F in ipairs({plain, proud, wild, calm}) do heart(F, -0.5) end
assert(math.abs(plain.morale + 0.5) < 1e-9, 'a setback costs a plain fighter its full weight')
assert(math.abs(proud.morale + 0.3) < 1e-9, 'the proud shrug off part of a setback')
assert(math.abs(wild.morale - 0.25) < 1e-9, 'pain feeds a berserker')
assert(math.abs(calm.morale + 0.2) < 1e-9, 'the effortless barely move')
heart(loyal, -0.2, true)
assert(math.abs(loyal.morale + 0.3) < 1e-9, 'the loyal feel a teammate fall half again as much')
heart(plain, 5)
assert(plain.morale == 1, 'morale is clamped')

-- Team resonance: partners 3%, a shared faction 2%, one series 1%, a full set 2% more, 8% at most, none for strangers.
local function member(key, groups, partners, series)
	return {lore = {key = key, groups = groups, partners = partners, rivals = {}}, prof = {series = series}}
end
local function team(...)
	local S = {}
	W.F = {}
	for i, F in ipairs({...}) do
		local pn = 2 * i - 1
		W.F[pn], S[pn] = F, {pn = pn, side = 1}
	end
	W.F[2], S[2] = member('enemy', {}, {}, 'naruto'), {pn = 2, side = 2}
	return S
end
local S = team(member('naruto', {'team 7'}, {'sasuke'}, 'naruto'), member('sasuke', {'team 7'}, {}, 'naruto'))
local r, why = resonance(W.F[1], S[1], S)
assert(math.abs(r - 0.03) < 1e-9 and why == 'PARTNERS', 'canon partners resonate at 3%')
S = team(member('a', {'crew'}, {}, 'x'), member('b', {'crew'}, {}, 'y'), member('c', {'crew'}, {}, 'z'))
r, why = resonance(W.F[1], S[1], S)
assert(math.abs(r - 0.06) < 1e-9 and why == 'CREW', 'a full faction set: 2% per teammate plus 2%')
S = team(member('a', {}, {}, 'bleach'), member('b', {}, {}, 'bleach'), member('c', {}, {}, 'other anime'))
r, why = resonance(W.F[1], S[1], S)
assert(math.abs(r - 0.01) < 1e-9 and why == 'BLEACH', 'one series is worth 1%, a stranger breaks the set')
S = team(member('a', {}, {}, 'original'), member('b', {}, {}, 'original'))
assert(resonance(W.F[1], S[1], S) == 0, 'a collective bucket is not a universe')
S = team(member('a', {'g'}, {'b', 'c', 'd'}, 'x'), member('b', {}, {}, 'x'), member('c', {}, {}, 'x'), member('d', {}, {}, 'x'))
assert(resonance(W.F[1], S[1], S) == 0.08, 'resonance is capped at 8%')
maps = {}
local scaled = fighter(1)
applyRound(scaled, {pn = 1}, true, 0, 0.05)
assert(math.abs(maps._woo_atk - 1.05) < 1e-9 and math.abs(maps._woo_def - 1.05) < 1e-9, 'resonance must reach the fighter maps')

-- The record between fighters: a 1v1 round is written down and makes old opponents know each other.
local w0, l0 = met('fixture1.def', 'fixture2.def') -- the rounds played further up are on the record already
run({'win', 'loss'}, {900, 0})
run({'win', 'loss'}, {900, 0})
run({'loss', 'win'}, {0, 900})
local w, l = met('fixture1.def', 'fixture2.def')
assert(w == w0 + 2 and l == l0 + 1, 'rounds between two fighters are counted per winner')
local journal = run({'win', 'loss'}, {900, 0})
assert(journal:find('fixture1.def\tfixture2.def\t1\n', 1, true), 'each 1v1 round is appended to the record file')
run({'draw', 'draw'}, {0, 0})
run({'win', 'loss', 'win', 'loss'}, {0, 500, 800, 0})
w, l = met('fixture1.def', 'fixture2.def')
assert(w == w0 + 3 and l == l0 + 1, 'a draw or a team round is not a record between two fighters')
W.F = {[1] = {def = 'fixture1.def', know = {}}, [2] = {def = 'fixture2.def', know = {}}}
assert(math.abs(knowOf(W.F[1], {pn = 2}) - math.min(0.30, 0.04 * (w + l))) < 1e-9, 'every round on the record teaches strangers 4%, 30% at most')

-- Standing down (after an error, or for another director) gives back the meter the finisher gate was holding.
local given
env.isHelper = function() return false end
env.power, env.powerMax = function() return 400 end, function() return 3000 end
env.setPower = function(v) given = v end
env.getRemapInput, env.remapInput = function() return 1 end, function() end
W.F, outcomes = {[1] = fighter(1)}, {'win'}
W.F[1].clampSet, W.F[1].real, W.F[1].eligible = 400, 1900, true
standDown()
assert(given == 1900, 'gated meter must be paid back when the brain stands down')
assert(W.F[1].clampSet == nil and W.F[1].applied == -1, 'a fighter the brain let go is re-applied when it comes back')

-- The first end-of-round frame may still change to a draw; summarize only once the result settles.
local count, state, tick, round = 0, 3, 1, 1
for i = 1, 100 do
	local name = debug.getupvalue(step, i)
	if not name then break end
	if name == 'summary' then debug.setupvalue(step, i, function() count = count + 1 end) end
	if name == 'snap' then debug.setupvalue(step, i, function() return nil end) end
	if name == 'overlay' or name == 'drawCaptions' then debug.setupvalue(step, i, function() end) end
end
W.F, W.round, W.matchNo, W.logged = {}, 1, 1, false
env.player = function() return true end
env.gameTime = function() tick = tick + 1 return tick end
env.roundState = function() return state end
env.roundNo = function() return round end
env.matchNo = function() return 1 end
step()
assert(count == 0, 'transient roundState 3 must not update learning')
state = 4
step(); step()
assert(count == 1, 'settled round must be summarized exactly once')
round, state = 2, 3
step()
assert(count == 1, 'next round must also wait for the settled result')
state = 4
step()
assert(count == 2, 'each completed round must be summarized once')

-- The error count is per match: two recovered errors in one match must not make the first error of the
-- next match the third (which keeps the brain off for that whole match).
do
	local st = {mn = 1, rn = 1, fault = false} -- one table: the stubs below read it on every call
	local realGameTime = env.gameTime
	env.paused = function() return false end
	env.matchNo = function() return st.mn end
	env.roundNo = function() return st.rn end
	env.roundState = function() return 2 end
	env.gameTime = function() if st.fault then error('injected') end return 0 end
	outcomes = {'win', 'loss'}
	W.director, W.stoodDown, W.err, W.errN, W.errMatch, W.errRound = nil, false, nil, 0, nil, nil
	local tick = assert(hooks.woo_brain, 'the brain must register its loop hook')
	st.fault = true
	tick() -- match 1 round 1: error 1
	assert(W.err and W.errN == 1, 'first error must be counted')
	st.rn = 2
	tick() -- next round: the brain comes back
	assert(W.err == nil, 'the brain must come back in the next round')
	tick() -- match 1 round 2: error 2
	assert(W.errN == 2, 'second error of the match must be counted')
	st.rn = 3
	tick()
	assert(W.err == nil, 'the brain must come back after the second error')
	st.mn, st.rn = 2, 1
	tick() -- match 2 round 1: this is error 1 of a new match
	assert(W.errN == 1, 'the error count must start over in a new match, got ' .. tostring(W.errN))
	st.rn = 2
	tick()
	assert(W.err == nil, 'one error in a new match must cost one round, not the match')
	env.gameTime = realGameTime
	W.err, W.errN, W.errMatch, W.errRound = nil, 0, nil, nil
end
print('brain outcome/adaptation/second-wind regressions passed')
-- A direct engine module run must finish without entering the menu loop.
if getCommandLineValue then os.exit(0) end
