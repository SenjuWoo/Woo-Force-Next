-- Clash Watch rules core: unit tests and a headless balance check.
-- Run from the repository root with Lua 5.1:  lua5.1 tests/test_clash.lua   (or .tools/bin/glua.exe)
-- The rules file is pure Lua; the presentation checks stub the engine draw calls, so nothing here needs the engine.
local R = dofile('external/mods/woo_clash_rules.lua')

local failures = {}
local function check(name, ok, detail)
	if not ok then table.insert(failures, name .. (detail and (' (' .. detail .. ')') or '')) end
end

-- 1. the self-test the engine also runs
local ok, fails, n = R.selftest()
check('selftest', ok, table.concat(fails or {}, ', '))
print(string.format('selftest: %d checks, %d failed', n, #fails))

-- 2. fixtures: realistic, sparse and explicit-kit profiles
local naruto = dofile('tests/fixtures/clash_naruto.lua')
local sparse = dofile('tests/fixtures/clash_sparse.lua')
local kitted = dofile('tests/fixtures/clash_kit.lua')

local kn = R.deriveKit(naruto)
check('naruto.skills', #kn.skills == 3)
for i, sk in ipairs(kn.skills) do
	check('naruto.skill' .. i .. '.state', type(sk.state) == 'number')
	check('naruto.skill' .. i .. '.coins', sk.coins >= 1 and sk.coins <= 4)
	check('naruto.skill' .. i .. '.not_mode', not tostring(sk.name):lower():find('mode', 1, true), sk.name)
end
check('naruto.super', kn.super and kn.super.power >= 1000)
check('naruto.poses', #kn.poses >= 3)
check('naruto.prefers_base_form', kn.skills[1].state < 10000, tostring(kn.skills[1].state))

local ks = R.deriveKit(sparse)
check('sparse.fallback_kit', ks.skills[1].fallback and ks.skills[2].state == 210 and ks.skills[3].state == 230)
check('sparse.no_super', ks.super == nil)

local kk = R.deriveKit(kitted)
check('kit.explicit', kk.explicit)
check('kit.explicit_states', kk.skills[1].state == 200 and kk.skills[2].state == 1000 and kk.super.state == 3000)
check('kit.explicit_numbers', kk.skills[2].coins == 2 and kk.skills[2].base == 4 and kk.skills[2].coin == 5)
check('kit.explicit_resist', kk.resist.blunt == 2 and kk.resist.pierce == 0.5)
check('kit.explicit_lines', R.newUnit({pn = 1, side = 1, prof = kitted}).lines.clash[1] == 'Hold!')
check('kit.dash_guard', kk.dash == 100 and kk.guard == 120)

-- kit names: chain pieces ("Combo 2 - 1") never become a named skill or the finisher when named moves exist
local combo = {persona = 'brawler', moves = {
	{st = 200, name = 'Combo 2 - 1', hits = 1, dmg = 30, startup = 5, reach = 30},
	{st = 205, name = 'Combo 2 - 2', hits = 1, dmg = 30, startup = 5, reach = 30},
	{st = 210, name = 'Leaf Hurricane', hits = 1, dmg = 40, startup = 7, reach = 40},
	{st = 1000, name = 'Combo 3 - 1', hits = 2, dmg = 60, startup = 6, reach = 40},
	{st = 1050, name = 'Genjutsu - Start', hits = 1, dmg = 50, startup = 9, reach = 60},
	{st = 1100, name = 'Fire Release', hits = 1, dmg = 50, startup = 9, reach = 60, power = 500},
	{st = 3000, name = 'Combo Super 1', hits = 3, dmg = 90, startup = 9, reach = 60, power = 1000},
	{st = 3100, name = 'Eight Gates', hits = 3, dmg = 90, startup = 9, reach = 60, power = 1000},
}}
local kc = R.deriveKit(combo)
for i, sk in ipairs(kc.skills) do
	local n = tostring(sk.name):lower()
	check('kitname.no_combo_' .. i, not n:find('combo', 1, true) and not n:find('%d+%s*%-%s*%d+'), sk.name)
end
check('kitname.finisher_named', kc.skills[3].name == 'Fire Release' or kc.skills[3].name == 'Genjutsu', kc.skills[3].name)
check('kitname.start_suffix_cut', (function() for _, sk in ipairs(kc.skills) do if sk.name == 'Genjutsu - Start' then return false end end return true end)())
check('kitname.super_named', kc.super and kc.super.name == 'Eight Gates', kc.super and kc.super.name)
check('kitname.generic', R.cleanName('Rasengan - Start') == 'Rasengan' and R.cleanName('Lightning Blade') == 'Lightning Blade')
check('kitname.fragment', R.genericName('boxes at the same time.') and not R.genericName('ki blast')
	and not R.genericName('Rasengan'))
check('kitname.hitcount', R.cleanName('Stand 1 Sword - 1st Hit') == 'Stand 1 Sword' and R.cleanName('Rasengan: Hit 2') == 'Rasengan',
	tostring(R.cleanName('Stand 1 Sword - 1st Hit')))
local onlyCombo = R.deriveKit({moves = {{st = 200, name = 'Combo 1 - 1', hits = 1, dmg = 20}, {st = 1000, name = 'Combo 4 - 2', hits = 1, dmg = 20}}})
check('kitname.slot_label_when_unnamed', onlyCombo.skills[1].name == 'Strike' and onlyCombo.skills[2].name == 'Technique', onlyCombo.skills[1].name .. '/' .. onlyCombo.skills[2].name)

-- caption lines keyed by lore key
local Sx = R.newFight({R.newUnit({pn = 1, side = 1, prof = kitted}), R.newUnit({pn = 2, side = 2, prof = {lore = {key = 'frost'}}})}, 5)
check('lines.rival', R.line(Sx, Sx.byPn[1], 'rival', Sx.byPn[2]) == 'You again.')
check('lines.missing', R.line(Sx, Sx.byPn[2], 'clash') == nil)

-- 3. determinism: one seed, one fight
local function fight(profs1, profs2, seed)
	local units = {}
	for i, p in ipairs(profs1) do table.insert(units, R.newUnit({pn = 2 * i - 1, side = 1, prof = p})) end
	for i, p in ipairs(profs2) do table.insert(units, R.newUnit({pn = 2 * i, side = 2, prof = p})) end
	local S = R.newFight(units, seed)
	return S, R.simulate(S, 300)
end
local _, w1, t1, s1, b1 = fight({naruto}, {sparse}, 99)
local _, w2, t2, s2, b2 = fight({naruto}, {sparse}, 99)
check('replay.same', w1 == w2 and t1 == t2 and s1 == s2 and b1 == b2)

-- 4. balance: every tier can beat the tier above it, and upsets happen; identical fighters are even
local function tierProf(t, persona) return {tier = t, persona = persona or 'brawler', series = 'original'} end
local N = 400
local function rate(p1, p2)
	local wins = 0
	for seed = 1, N do
		local _, w = fight({p1}, {p2}, seed * 7919)
		if w == 1 then wins = wins + 1 end
	end
	return wins / N
end
for t = 1, 5 do
	local r = rate(tierProf(t), tierProf(t + 1))
	print(string.format('balance: tier %d beats tier %d in %.0f%% of 1v1 rounds', t, t + 1, r * 100))
	check('balance.upset_t' .. t, r >= 0.12 and r <= 0.48, string.format('%.2f', r))
end
local even = rate(tierProf(3), tierProf(3))
print(string.format('balance: mirror tier 3 side 1 wins %.0f%%', even * 100))
check('balance.mirror', even >= 0.40 and even <= 0.60, string.format('%.2f', even))
local farUp = rate(tierProf(1), tierProf(6))
print(string.format('balance: tier 1 beats tier 6 in %.0f%%', farUp * 100))
check('balance.far_gap_rare', farUp < 0.15, string.format('%.2f', farUp))
for name in pairs(R.PERSONA) do
	local r = rate(tierProf(3, name), tierProf(3, 'brawler'))
	print(string.format('balance: %s vs brawler (tier 3) %.0f%%', name, r * 100))
	check('balance.persona_' .. name, r >= 0.25 and r <= 0.75, string.format('%.2f', r))
end

-- 5. resonance: a full one-series team beats a mixed team of the same tiers more often, not always
local function setTeam(n)
	local t = {}
	for i = 1, n do t[i] = {tier = 3, persona = 'brawler', series = 'one piece', lore = {key = 'op' .. i, groups = {'straw hat pirates'}}} end
	return t
end
local function mixedTeam(n)
	local t = {}
	for i = 1, n do t[i] = {tier = 3, persona = 'brawler', series = 'other anime', lore = {key = 'mx' .. i}} end
	return t
end
for _, size in ipairs({2, 3, 4, 5, 6}) do
	local wins = 0
	local M = 200
	for seed = 1, M do
		local _, w = fight(setTeam(size), mixedTeam(size), seed * 104729)
		if w == 1 then wins = wins + 1 end
	end
	local r = wins / M
	print(string.format('balance: full set %dv%d beats mixed team in %.0f%%', size, size, r * 100))
	check('balance.resonance_' .. size, r >= 0.52 and r <= 0.82, string.format('%.2f', r))
end

-- tiers still count in a crowd: a team one tier up wins more often, never every round
for _, size in ipairs({4, 6}) do
	local wins, M = 0, 200
	for seed = 1, M do
		local up, down = {}, {}
		for i = 1, size do up[i] = tierProf(4) down[i] = tierProf(3) end
		local _, w = fight(down, up, seed * 15485863)
		if w == 1 then wins = wins + 1 end
	end
	local r = wins / M
	print(string.format('balance: tier 3 team beats tier 4 team %dv%d in %.0f%%', size, size, r * 100))
	check('balance.team_upset_' .. size, r >= 0.03 and r <= 0.45, string.format('%.2f', r))
end

-- 6. pacing: rounds stay bounded (turns, scenes) from 1v1 to 6v6; 1v1 is not over in a blink
local avgScenes = {}
for _, size in ipairs({1, 2, 4, 5, 6}) do
	local maxT, sumS, maxS = 0, 0, 0
	local M = 100
	for seed = 1, M do
		local t1p, t2p = {}, {}
		for i = 1, size do t1p[i] = tierProf(1 + (seed + i) % 6) t2p[i] = tierProf(1 + (seed * 3 + i) % 6) end
		local _, w, turns, scenes = fight(t1p, t2p, seed)
		check('pacing.winner_' .. size, w == 1 or w == 2)
		maxT, maxS, sumS = math.max(maxT, turns), math.max(maxS, scenes), sumS + scenes
	end
	avgScenes[size] = sumS / M
	print(string.format('pacing: %dv%d max %d turns, %.1f scenes avg, %d max', size, size, maxT, sumS / M, maxS))
	check('pacing.turns_' .. size, maxT <= 40, tostring(maxT))
	check('pacing.scenes_' .. size, maxS <= 30 + 18 * size, tostring(maxS))
end
-- engine time is about 3-4 s per action scene: 1v1 >= ~20 s, 4v4 ~1-3 min, 6v6 ~2-5 min
-- (these mixed teams have no canon partners, so no follow-up damage: the long end of the window)
check('pacing.duel_not_blink', avgScenes[1] >= 8, string.format('%.1f', avgScenes[1]))
check('pacing.4v4_window', avgScenes[4] >= 18 and avgScenes[4] <= 50, string.format('%.1f', avgScenes[4]))
check('pacing.6v6_window', avgScenes[6] >= 32 and avgScenes[6] <= 100, string.format('%.1f', avgScenes[6]))

-- 7. a canon duo with a fated rival: banners, follow-ups and a fated clash all occur over a few rounds
local sasuke = {tier = 3, persona = 'tactician', series = 'naruto', lore = {key = 'sasuke', groups = {'konoha', 'team 7'}, partners = {'naruto'}, rivals = {'naruto', 'itachi'}}}
local itachi = {tier = 4, persona = 'effortless', series = 'naruto', lore = {key = 'itachi', groups = {'akatsuki', 'uchiha'}, partners = {'kisame'}, rivals = {'sasuke'}}}
local kisame = {tier = 4, persona = 'warrior', series = 'naruto', lore = {key = 'kisame', groups = {'akatsuki'}, partners = {'itachi'}}}
local follow, fated, banner = 0, 0, 0
for seed = 1, 30 do
	local units = {R.newUnit({pn = 1, side = 1, prof = naruto}), R.newUnit({pn = 3, side = 1, prof = sasuke}),
		R.newUnit({pn = 2, side = 2, prof = itachi}), R.newUnit({pn = 4, side = 2, prof = kisame})}
	local S = R.newFight(units, seed)
	banner = banner + #S.banners[1] + #S.banners[2]
	while not R.over(S) and S.turn < 80 do
		R.newTurn(S)
		while true do
			local sc = R.step(S)
			if not sc then break end
			if sc.follow and sc.follow.kind == 'followup' then follow = follow + 1 end
			if sc.fated then fated = fated + 1 end
			if R.over(S) then break end
		end
	end
end
print(string.format('teams: %d banners, %d follow-ups, %d fated clashes over 30 rounds', banner, follow, fated))
check('teams.banners', banner >= 60)
check('teams.followups', follow >= 10)
check('teams.fated', fated >= 5)

-- 8. a canon 6v6 (Team 7 and friends against the Akatsuki): banners, follow-ups and fated clashes show up
local function nin(key, tier, persona, groups, partners, rivals)
	return {display = key, tier = tier, persona = persona, series = 'naruto', lore = {key = key, groups = groups, partners = partners or {}, rivals = rivals or {}}}
end
local konoha = {
	nin('naruto', 4, 'rushdown', {'konoha', 'team 7'}, {'sasuke', 'sakura', 'kakashi'}, {'sasuke', 'pain'}),
	nin('sasuke', 4, 'tactician', {'konoha', 'team 7'}, {'naruto'}, {'naruto', 'itachi'}),
	nin('sakura', 3, 'brawler', {'konoha', 'team 7'}, {'naruto', 'sasuke'}, {}),
	nin('kakashi', 4, 'tactician', {'konoha', 'team 7'}, {'naruto', 'guy'}, {'guy', 'obito'}),
	nin('guy', 4, 'warrior', {'konoha'}, {'kakashi', 'lee'}, {'kakashi', 'kisame'}),
	nin('lee', 3, 'rushdown', {'konoha'}, {'guy'}, {'gaara'}),
}
local akatsuki = {
	nin('itachi', 5, 'effortless', {'akatsuki', 'uchiha'}, {'kisame'}, {'sasuke'}),
	nin('kisame', 4, 'warrior', {'akatsuki'}, {'itachi'}, {'guy'}),
	nin('pain', 5, 'effortless', {'akatsuki'}, {'konan'}, {'naruto'}),
	nin('konan', 4, 'zoner', {'akatsuki'}, {'pain'}, {}),
	nin('deidara', 4, 'zoner', {'akatsuki'}, {'sasori'}, {}),
	nin('sasori', 4, 'trickster', {'akatsuki'}, {'deidara'}, {}),
}
local follow6, fated6, banner6, assists6, rounds6, scenes6 = 0, 0, 0, 0, 40, 0
for seed = 1, rounds6 do
	local units = {}
	for i = 1, 6 do
		table.insert(units, R.newUnit({pn = i <= 4 and 2 * i - 1 or 8 + 2 * (i - 4) - 1, side = 1, prof = konoha[i]}))
		table.insert(units, R.newUnit({pn = i <= 4 and 2 * i or 8 + 2 * (i - 4), side = 2, prof = akatsuki[i]}))
	end
	local S = R.newFight(units, seed * 31)
	banner6 = banner6 + #S.banners[1] + #S.banners[2]
	while not R.over(S) and S.turn < 120 do
		R.newTurn(S)
		while true do
			local sc = R.step(S)
			if not sc then break end
			if sc.follow and sc.follow.kind == 'followup' then follow6 = follow6 + 1 end
			if sc.follow and sc.follow.kind == 'assist' then assists6 = assists6 + 1 end
			if sc.fated then fated6 = fated6 + 1 end
			scenes6 = scenes6 + 1
			if R.over(S) then break end
		end
	end
	check('six.ends_' .. seed, R.over(S))
end
print(string.format('6v6: %d banners, %d follow-ups, %d assists, %d fated clashes over %d rounds, %.1f scenes avg', banner6, follow6, assists6, fated6, rounds6, scenes6 / rounds6))
check('six.canon_pace', scenes6 / rounds6 >= 30 and scenes6 / rounds6 <= 70, string.format('%.1f', scenes6 / rounds6))
check('six.banners', banner6 >= rounds6 * 2)
check('six.followups_every_round', follow6 >= rounds6 * 2, tostring(follow6))
check('six.fated', fated6 >= rounds6, tostring(fated6))

-- 9. lore teams: two canon sets for the viewer, seedable, one lore key per match; a hand-picked side is
-- filled with partners first
local pool = {}
for _, p in ipairs(konoha) do table.insert(pool, {def = p.lore.key .. '.def', key = p.lore.key, series = 'naruto', tier = p.tier, groups = p.lore.groups, partners = p.lore.partners, rivals = p.lore.rivals}) end
for _, p in ipairs(akatsuki) do table.insert(pool, {def = p.lore.key .. '.def', key = p.lore.key, series = 'naruto', tier = p.tier, groups = p.lore.groups, partners = p.lore.partners, rivals = p.lore.rivals}) end
table.insert(pool, {def = 'naruto2.def', key = 'naruto', series = 'naruto', tier = 4, groups = {'konoha'}})
for i = 1, 8 do table.insert(pool, {def = 'goku' .. i .. '.def', key = 'dbz' .. i, series = 'dragon ball', tier = 3 + i % 3, groups = {'z fighters'}}) end
local function keys(team) local t = {} for _, e in ipairs(team) do table.insert(t, e.key) end return table.concat(t, ',') end
local ta, tb = R.loreTeams(pool, 6, R.rng(77))
local ta2, tb2 = R.loreTeams(pool, 6, R.rng(77))
check('lore.sizes', #ta == 6 and #tb == 6, #ta .. 'v' .. #tb)
check('lore.seeded', keys(ta) == keys(ta2) and keys(tb) == keys(tb2))
local seenK, dup = {}, false
for _, e in ipairs(ta) do if seenK[e.key] then dup = true end seenK[e.key] = true end
for _, e in ipairs(tb) do if seenK[e.key] then dup = true end seenK[e.key] = true end
check('lore.unique_keys', not dup)
local function cohesive(team)
	local series = {}
	for _, e in ipairs(team) do series[e.series] = (series[e.series] or 0) + 1 end
	local top = 0
	for _, n in pairs(series) do top = math.max(top, n) end
	return top >= #team - 1
end
local coh, variety, sets, turncoats = 0, {}, 0, 0
local function tied(x, y) -- same lore group and not canon rivals: they belong on one side
	for _, r in ipairs(x.rivals or {}) do if r == y.key then return false end end
	for _, r in ipairs(y.rivals or {}) do if r == x.key then return false end end
	for _, g in ipairs(x.groups or {}) do for _, h in ipairs(y.groups or {}) do if g == h then return true end end end
	return false
end
for seed = 1, 60 do
	local a, b = R.loreTeams(pool, 6, R.rng(seed * 13))
	for _, x in ipairs(a) do for _, y in ipairs(b) do if tied(x, y) then turncoats = turncoats + 1 end end end
	if cohesive(a) and cohesive(b) then coh = coh + 1 end
	variety[keys(a)] = true
	local u1 = {}
	for i, e in ipairs(a) do u1[i] = R.newUnit({pn = i, side = 1, prof = {series = e.series, lore = {key = e.key, groups = e.groups, partners = e.partners}}}) end
	if #R.resonance(u1) > 0 then sets = sets + 1 end
end
local nVar = 0
for _ in pairs(variety) do nVar = nVar + 1 end
print(string.format('lore teams: %d/60 cohesive pairs, %d distinct first teams, %d/60 with a resonance banner', coh, nVar, sets))
check('lore.cohesive', coh >= 50, tostring(coh))
check('lore.no_turncoats', turncoats == 0, tostring(turncoats))
check('lore.random_each_time', nVar >= 3, tostring(nVar))
check('lore.resonance', sets == 60, tostring(sets))
local filled = R.fillTeam({pool[1]}, pool, 6, R.rng(5))
check('fill.size', #filled == 6)
check('fill.keeps_pick', filled[1].key == 'naruto')
check('fill.partner_first', filled[2].key == 'sasuke' or filled[2].key == 'sakura' or filled[2].key == 'kakashi', filled[2].key)
local seenF = {}
for _, e in ipairs(filled) do check('fill.unique_' .. e.key, not seenF[e.key]) seenF[e.key] = true end
local small = R.fillTeam({pool[1]}, {pool[1], pool[2]}, 6, R.rng(5))
check('fill.short_pool', #small == 2)

-- tactical formation: roles order the line, the hurt and shaken fall back, momentum moves the front
local function fUnit(pn, side, persona, tier)
	return R.newUnit({pn = pn, side = side, prof = {persona = persona, tier = tier or 3}})
end
local fu = {fUnit(1, 1, 'zoner'), fUnit(3, 1, 'rushdown'), fUnit(5, 1, 'tactician'), fUnit(7, 1, 'berserker'),
	fUnit(9, 1, 'warrior'), fUnit(11, 1, 'trickster'),
	fUnit(2, 2, 'brawler'), fUnit(4, 2, 'zoner'), fUnit(6, 2, 'rushdown'), fUnit(8, 2, 'warrior'), fUnit(10, 2, 'tactician'), fUnit(12, 2, 'effortless')}
local SF = R.newFight(fu, 9)
local F1 = R.formation(SF, 1)
check('form.rushdown_ahead_of_zoner', F1[3].d < F1[1].d, F1[3].d .. ' ' .. F1[1].d)
local ds, nFront = {}, 0
for _, p in pairs(F1) do ds[#ds + 1] = p.d if p.rank == 1 then nFront = nFront + 1 end end
table.sort(ds)
check('form.six_places', #ds == 6)
check('form.three_front', nFront == 3, tostring(nFront))
for i = 2, #ds do check('form.spaced_' .. i, ds[i] - ds[i - 1] >= 36, string.format('%.1f', ds[i] - ds[i - 1])) end
check('form.fits_stage', ds[#ds] <= 300, tostring(ds[#ds]))
check('form.open_centre', ds[1] >= R.FORM.frontMin, tostring(ds[1]))
local rush = SF.byPn[3]
rush.hp = rush.hpMax * 0.3
rush.stagger = SF.turn
local F1b = R.formation(SF, 1)
check('form.hurt_falls_back', F1b[3].d > F1[3].d, F1b[3].d .. ' ' .. F1[3].d)
rush.hp, rush.stagger = rush.hpMax, nil
local before = R.formation(SF, 2)[6].d
for _, u in ipairs(SF.sides[2]) do u.morale = 30 end
local after = R.formation(SF, 2)[6].d
check('form.momentum_presses_forward', after < before, after .. ' ' .. before)
check('form.front_floor', after >= R.FORM.frontMin)
for _, u in ipairs(SF.sides[1]) do u.morale = 0 end
for _, u in ipairs(SF.sides[2]) do u.morale = 60 end
local worst = 0
for _, p in pairs(R.formation(SF, 1)) do worst = math.max(worst, p.d) end
check('form.giving_ground_fits_stage', worst <= R.FORM.reach, tostring(worst))
SF.byPn[2].dead = true
local F2 = R.formation(SF, 2)
check('form.dead_left_out', F2[2] == nil)
local solo = R.newFight({fUnit(1, 1, 'zoner'), fUnit(2, 2, 'zoner')}, 3)
check('form.duel', R.formation(solo, 1)[1].d == R.FORM.solo)

-- match setup: the viewer's matchups, lineup and pairs
local function duo(setup, seed)
	local us = {fUnit(1, 1, 'brawler'), fUnit(3, 1, 'brawler'), fUnit(2, 2, 'brawler'), fUnit(4, 2, 'brawler')}
	return R.newFight(us, seed or 5, setup)
end
check('setup.default_mixup', duo().setup.match == 'mixup' and duo().setup.lineup == 'role' and not duo().setup.fill)
check('setup.junk_normalised', R.setupDefaults({match = 'x', lineup = 7, fill = 'yes', pairs = {['1'] = '2'}}).pairs[1] == 2
	and R.setupDefaults({match = 'x'}).match == 'mixup')
check('setup.slots_follow_order', duo().byPn[3].slot == 2 and duo().byPn[4].slot == 2)
-- rotate: turn 1 pairs slot i with slot i, turn 2 shifts by one, and both sides agree on the pairs
do
	local S = duo({match = 'rotate'})
	R.newTurn(S)
	local t1 = {S.byPn[1].target, S.byPn[3].target, S.byPn[2].target, S.byPn[4].target}
	for _, u in ipairs(S.units) do u.acted = true end
	R.newTurn(S)
	local t2 = {S.byPn[1].target, S.byPn[3].target, S.byPn[2].target, S.byPn[4].target}
	check('setup.rotate_turn1', t1[1] == 2 and t1[2] == 4 and t1[3] == 1 and t1[4] == 3, table.concat(t1, ' '))
	check('setup.rotate_turn2', t2[1] == 4 and t2[2] == 2 and t2[3] == 3 and t2[4] == 1, table.concat(t2, ' '))
end
-- set pairs: slot 1 -> slot 2 and slot 2 -> slot 1 hold every turn; a fighter whose foe is down still fights
do
	local S = duo({match = 'pairs', pairs = {[1] = 2, [2] = 1}})
	local held = true
	for _ = 1, 5 do
		R.newTurn(S)
		if S.byPn[1].target ~= 4 or S.byPn[3].target ~= 2 or S.byPn[4].target ~= 1 or S.byPn[2].target ~= 3 then held = false end
		for _, u in ipairs(S.units) do u.acted = true end
	end
	check('setup.pairs_hold', held)
	S.byPn[4].dead = true
	R.newTurn(S)
	check('setup.pairs_fallback', S.byPn[1].target == 2, tostring(S.byPn[1].target))
end
-- mix-up: over six turns of a 2v2 every fighter meets both foes (no fixed 1v1s)
do
	local S = duo({match = 'mixup'}, 11)
	for _ = 1, 6 do
		R.newTurn(S)
		while R.nextAction(S) do end
	end
	local all = true
	for _, u in ipairs(S.units) do
		local n = 0
		for _ in pairs(u.faced) do n = n + 1 end
		if n < 2 then all = false end
	end
	check('setup.mixup_varies', all)
end
-- by style keeps the old rival preference
do
	local a = R.newUnit({pn = 1, side = 1, prof = {lore = {key = 'a', rivals = {'b'}}}})
	local b = R.newUnit({pn = 2, side = 2, prof = {lore = {key = 'b', rivals = {'a'}}}})
	local c = R.newUnit({pn = 4, side = 2, prof = {}})
	local hits = 0
	for seed = 1, 40 do
		local S = R.newFight({a, b, c}, seed, {match = 'style'})
		if R.pickTarget(S, a) == b then hits = hits + 1 end
	end
	check('setup.style_rivals', hits >= 28, tostring(hits))
end
-- lineup as picked: places follow the pick slots, whatever the roles
do
	local us = {fUnit(1, 1, 'zoner'), fUnit(3, 1, 'rushdown'), fUnit(5, 1, 'tactician'), fUnit(2, 2, 'brawler')}
	local S = R.newFight(us, 3, {lineup = 'order'})
	local F = R.formation(S, 1)
	check('setup.lineup_order', F[1].d < F[3].d and F[3].d < F[5].d, F[1].d .. ' ' .. F[3].d .. ' ' .. F[5].d)
	local S2 = R.newFight(us, 3, {lineup = 'role'})
	local F2 = R.formation(S2, 1)
	check('setup.lineup_role', F2[3].d < F2[1].d)
end
-- live battlefield duels
do
	local function fs(n1, n2)
		local out = {}
		for i = 1, n1 do out[#out + 1] = {pn = 2 * i - 1, side = 1, slot = i} end
		for i = 1, n2 do out[#out + 1] = {pn = 2 * i, side = 2, slot = i} end
		return out
	end
	local function covered(duels, list)
		local seen, ok = {}, true
		for _, d in ipairs(duels) do
			if #d[1] < 1 or #d[2] < 1 or (#d[1] > 1 and #d[2] > 1) then ok = false end
			for s = 1, 2 do for _, pn in ipairs(d[s]) do if seen[pn] then ok = false end seen[pn] = true end end
		end
		for _, f in ipairs(list) do if not seen[f.pn] then ok = false end end
		return ok
	end
	local rng = R.rng(4)
	local P = R.assignDuels(fs(2, 2), {match = 'pairs', pairs = {[1] = 2, [2] = 1}}, rng)
	local F = R.duelFoes(P)
	check('duels.pairs', #P == 2 and F[1][1] == 4 and F[3][1] == 2 and F[4][1] == 1 and F[2][1] == 3)
	for _, n in ipairs({{3, 2}, {2, 3}, {6, 6}, {1, 3}, {6, 4}, {4, 6}}) do
		for _, m in ipairs(R.MATCHUPS) do
			local list = fs(n[1], n[2])
			local d = R.assignDuels(list, {match = m, pairs = {[1] = 1, [2] = 1, [3] = 1}}, rng, 3)
			check('duels.cover_' .. m .. '_' .. n[1] .. 'v' .. n[2], covered(d, list) and #d == math.min(n[1], n[2]))
		end
	end
	local r0 = R.duelFoes(R.assignDuels(fs(3, 3), {match = 'rotate'}, rng, 0))
	local r1 = R.duelFoes(R.assignDuels(fs(3, 3), {match = 'rotate'}, rng, 1))
	check('duels.rotate_shifts', r0[1][1] == 2 and r1[1][1] ~= 2, tostring(r0[1][1]) .. ' ' .. tostring(r1[1][1]))
	-- mix-up: the faced record spreads the duels; in six re-pairings of a 4v4 everyone meets at least three foes
	local list = fs(4, 4)
	for _ = 1, 6 do
		local d = R.duelFoes(R.assignDuels(list, {match = 'mixup'}, rng))
		for _, f in ipairs(list) do
			local e = d[f.pn][1]
			f.faced[e] = (f.faced[e] or 0) + 1
			f.lastFoe = e
		end
	end
	local spread = true
	for _, f in ipairs(list) do
		local n = 0
		for _ in pairs(f.faced) do n = n + 1 end
		if n < 3 then spread = false end
	end
	check('duels.mixup_spreads', spread)
	local a = {pn = 1, side = 1, slot = 1, key = 'a', rivals = {'b'}, groups = {}, partners = {}}
	local b = {pn = 4, side = 2, slot = 2, key = 'b', rivals = {'a'}, groups = {}, partners = {}}
	local c = {pn = 2, side = 2, slot = 1, groups = {}, partners = {}, rivals = {}}
	local c2 = {pn = 3, side = 1, slot = 2, groups = {}, partners = {}, rivals = {}}
	local hits = 0
	for i = 1, 20 do
		local d = R.duelFoes(R.assignDuels({a, b, c, c2}, {match = 'style'}, R.rng(i)))
		if d[1][1] == 4 then hits = hits + 1 end
	end
	check('duels.style_rivals', hits >= 18, tostring(hits))
	check('setup.battle_default', R.setupDefaults({}).battle == 'live' and R.setupDefaults({battle = 'turns'}).battle == 'turns')
end

-- the setup screen model
do
	local st = R.setupScreen({{'NARUTO', 'SAKURA'}, {'ITACHI', 'KISAME', 'PAIN'}})
	local ids = {}
	for _, r in ipairs(st.rows) do ids[#ids + 1] = r.id end
	check('screen.rows', table.concat(ids, ',') == 'battle,fill,match,lineup,start', table.concat(ids, ','))
	check('screen.live_default', st.s.battle == 'live')
	R.setupInput(st, 'right')
	check('screen.battle_turns', st.s.battle == 'turns')
	R.setupInput(st, 'right')
	R.setupInput(st, 'down') R.setupInput(st, 'down')
	R.setupInput(st, 'right') R.setupInput(st, 'right')
	check('screen.pairs_mode', st.s.match == 'pairs' and #st.rows == 7, st.s.match .. ' ' .. #st.rows)
	check('screen.cursor_kept', st.rows[st.cur].id == 'match')
	R.setupInput(st, 'down') R.setupInput(st, 'down')
	check('screen.on_pair_row', st.rows[st.cur].id == 'pair' and st.rows[st.cur].i == 1)
	R.setupInput(st, 'right')
	local _, v = R.setupText(st, st.rows[st.cur])
	check('screen.pair_cycles', st.s.pairs[1] == 2 and v == 'KISAME', tostring(v))
	R.setupInput(st, 'left') R.setupInput(st, 'left')
	check('screen.pair_wraps', st.s.pairs[1] == 3, tostring(st.s.pairs[1]))
	R.setupInput(st, 'up') R.setupInput(st, 'up') R.setupInput(st, 'up')
	R.setupInput(st, 'right')
	check('screen.fill_toggle', st.s.fill == true)
	check('screen.not_done', not st.done)
	R.setupInput(st, 'up') R.setupInput(st, 'up')
	check('screen.wrap_to_start', st.rows[st.cur].id == 'start')
	check('screen.start', R.setupInput(st, 'ok') == true)
	-- confirm on the first row (BATTLE, where the cursor opens) starts the fight and keeps LIVE
	local quick = R.setupScreen({{'A', 'B'}, {'C', 'D'}})
	check('screen.opens_on_battle', quick.rows[quick.cur].id == 'battle')
	check('screen.ok_starts', R.setupInput(quick, 'ok') == true and quick.s.battle == 'live', tostring(quick.s.battle))
	local duel = R.setupScreen({{'A'}, {'B'}})
	check('screen.duel_rows', #duel.rows == 3)
	local keep = R.setupScreen({{'A', 'B'}, {'C'}}, {match = 'rotate', pairs = {[1] = 5, [4] = 1}})
	check('screen.prev_kept', keep.s.match == 'rotate' and keep.s.pairs[1] == 1 and keep.s.pairs[4] == nil and keep.s.pairs[2] == 1)
end

-- presentation layer: a screen flash stamped on round 1's clock must not cover round 2 (V.now restarts each
-- round; the stale stamp gave a negative age and an alpha far past 255, a full-screen white or grey band)
do
	local V = dofile('external/mods/woo_clash_show.lua')
	local drawn = {}
	V.rect = function(key, x1, y1, x2, y2, col, a) drawn[key] = a end
	V.text = function() end
	V.shadow = function() end
	local function flashAt(now)
		for k in pairs(drawn) do drawn[k] = nil end
		V.draw(now)
		return drawn.flash
	end
	V.flashT = 1600
	check('show.stale_flash_hidden', flashAt(5) == nil, tostring(drawn.flash))
	V.reset()
	check('show.reset_clears_flash', V.flashT < 0)
	V.flashT = 3
	local a = flashAt(5)
	check('show.fresh_flash', a and a > 0 and a <= 110, tostring(a))
	check('show.flash_ends', flashAt(20) == nil)

	-- two call-outs on one spot stack instead of overprinting; a tracked one follows its fighter
	V.reset()
	local ys = {}
	V.shadow = function(key, size, str, x, y) ys[str] = {x, y} end
	local fx = 200
	V.now = 0
	V.pop({text = 'STAGGER', size = 30, sx = 200, sy = 150, track = function() return fx, 150 end})
	V.pop({text = 'STAGGERED - no action', size = 30, sx = 200, sy = 150})
	for t = 1, 20 do flashAt(t) end
	local a1, a2 = ys['STAGGER'], ys['STAGGERED - no action']
	check('show.pops_stack', a1 and a2 and math.abs(a1[2] - a2[2]) >= 27, a1 and a2 and (a1[2] .. ' ' .. a2[2]) or 'missing')
	local x0 = a1 and a1[1]
	fx = 260
	flashAt(21)
	check('show.pop_tracks', ys['STAGGER'] and x0 and ys['STAGGER'][1] > x0, tostring(ys['STAGGER'] and ys['STAGGER'][1]))
end

if #failures > 0 then
	print('CLASH TESTS FAILED: ' .. #failures)
	for _, f in ipairs(failures) do print('  ' .. f) end
	os.exit(1)
end
print('clash rules tests passed')
