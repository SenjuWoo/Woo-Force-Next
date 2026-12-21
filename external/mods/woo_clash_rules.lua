--[[ Woo Force Next - Clash Watch rules core (pure Lua 5.1, no engine calls).

Everything that decides a Clash Watch fight lives here: kits from a fighter profile, speed, pairing,
coins, clash power, damage, morale, stagger, team resonance, follow-ups and assists. The director
(external/mods/woo_clash.lua) only plays the scenes this file resolves, so a scene that is cut short on
screen never changes who wins, and a seed replays a fight exactly.

Loaded three ways, always side-effect free: required by woo_clash.lua, auto-required by the engine's
module loader (same module name, so it runs once), and dofile'd by tests/test_clash.lua under plain Lua.
Rules are labelled in docs/CLASH.md as "extracted" (read from the reference game's files, see
artifacts/limbus-study/FINDINGS.md) or "designed" (ours).
]]

local R = {VERSION = '0.5.0'}

local floor, min, max, abs = math.floor, math.min, math.max, math.abs
local function clamp(v, a, b) return v < a and a or (v > b and b or v) end
R.clamp = clamp

-- ------------------------------------------------------------------ seedable RNG
-- Park-Miller minimal standard generator: exact in Lua's doubles, identical in every Lua 5.1 VM.
-- The brain owns math.random (it reseeds it), so the rules never touch it.
local Rng = {}
Rng.__index = Rng
function R.rng(seed)
	local s = floor(tonumber(seed) or 1) % 2147483647
	if s <= 0 then s = s + 2147483646 end
	local g = setmetatable({s = s}, Rng)
	-- warm up: Park-Miller's first draw is nearly the same for neighbouring seeds (seed, seed + 1, ...)
	for _ = 1, 6 do g:next() end
	return g
end
function Rng:next()
	self.s = (self.s * 16807) % 2147483647
	return self.s / 2147483647
end
function Rng:int(a, b) return a + floor(self:next() * (b - a + 1)) end
function Rng:chance(p) return self:next() < p end
function Rng:pick(t) if #t == 0 then return nil end return t[self:int(1, #t)] end

-- ------------------------------------------------------------------ tables
-- Tier 1 (street) .. 6 (cosmic). hp = ledger points; speed range rolled each turn; pow = flat clash power.
-- Extracted ranges: identity HP 60-108 (median 76), speed min mostly 3-4, max mostly 6-8.
-- The exact numbers per tier are designed: one tier step is worth about one coin face, so the tier below
-- still wins a fair share (see the balance test in tests/test_clash.lua).
R.TIER = {
	[1] = {hp = 84, smin = 2, smax = 6, pow = -2},
	[2] = {hp = 90, smin = 3, smax = 6, pow = -1},
	[3] = {hp = 96, smin = 3, smax = 7, pow = 0},
	[4] = {hp = 102, smin = 3, smax = 7, pow = 1},
	[5] = {hp = 108, smin = 4, smax = 8, pow = 2},
	[6] = {hp = 114, smin = 4, smax = 8, pow = 3},
}

-- Persona: speed shifts, head-chance shift, defence habits on a one-sided attack, damage, targeting.
R.PERSONA = {
	effortless = {smin = 1, smax = 0, heads = 0.00, guard = 0.60, evade = 0.10, dmg = 1.00, aim = 'strong'},
	tactician  = {smin = 0, smax = 0, heads = 0.03, guard = 0.50, evade = 0.15, dmg = 1.00, aim = 'weak'},
	zoner      = {smin = 0, smax = 0, heads = 0.00, guard = 0.40, evade = 0.25, dmg = 1.00, aim = 'any'},
	rushdown   = {smin = 0, smax = 1, heads = 0.00, guard = 0.15, evade = 0.35, dmg = 1.00, aim = 'any'},
	warrior    = {smin = 0, smax = 0, heads = 0.00, guard = 0.55, evade = 0.10, dmg = 1.05, aim = 'strong'},
	berserker  = {smin = 0, smax = 1, heads = -0.03, guard = 0.05, evade = 0.05, dmg = 1.10, aim = 'weak'},
	trickster  = {smin = 0, smax = 1, heads = 0.00, guard = 0.15, evade = 0.45, dmg = 1.00, aim = 'broken'},
	brawler    = {smin = 0, smax = 0, heads = 0.00, guard = 0.35, evade = 0.15, dmg = 1.05, aim = 'any'},
}

-- Stagger thresholds as HP fractions: the most common sets in the reference data (extracted), handed out
-- by tier (designed): tougher fighters break fewer times.
R.STAGGER_SETS = {
	[1] = {0.70, 0.40, 0.20}, [2] = {0.70, 0.40, 0.20}, [3] = {0.65, 0.35, 0.15},
	[4] = {0.65, 0.35, 0.15}, [5] = {0.65, 0.35}, [6] = {0.60, 0.30},
}

-- Skill shapes per class. Extracted medians: skill tier 1 base 3, 1-2 coins, max 11; tier 2 base 4,
-- 2-3 coins, max 16; tier 3 base 5, 3-4 coins, max 17; coin power mostly 4; E.G.O max power median 26.
R.CLASS = {
	normal  = {base = 3, coins = 2, coin = 4, weight = 3},
	special = {base = 4, coins = 3, coin = 4, weight = 2},
	finisher = {base = 5, coins = 3, coin = 4, weight = 1},
	super   = {base = 6, coins = 4, coin = 5, weight = 0, power = 1000},
}

R.COLLECTIVE = {original = true, ['other anime'] = true, ['other games'] = true} -- buckets, not one universe

-- Designed constants (documented in docs/CLASH.md).
R.K = {
	dmg = 0.42,            -- ledger points per clash power point (before the per-team-size pace factor)
	-- damage factor by team size (largest side): a duel runs slower so it is not over in a blink; big teams a
	-- little faster so 6 a side still ends in minutes (canon teams also deal follow-up damage)
	pace = {0.80, 1.00, 1.15, 1.45, 1.25, 1.20},
	clashRound = 0.03,     -- +3% winner damage per clash round (community figure, not extracted)
	staggerDmg = 1.5,      -- a staggered fighter takes this much more
	staggerDeep = 2.0,     -- staggered and pushed past the next threshold
	guardMul = 0.5,        -- a guarded coin
	moraleMin = -45, moraleMax = 45,
	panicAt = -30,
	headsMin = 0.10, headsMax = 0.90,
	winMorale = 3, loseMorale = -3, killMorale = 10, allyKillMorale = 5, allyDeathMorale = -10,
	followChance = 0.80, assistChance = 0.25, followMul = 0.45, assistMul = 0.35, followMorale = 3,
	fatedCoin = 1, fatedMorale = 5,
	resSet = 0.03, resBond = 0.03, resCap = 0.06,
	meterBeat = 40, meterWin = 120, meterHit = 3,
	suddenDeath = 14,      -- 1v1 turn at which damage starts to climb
	sdPerFighter = 1,      -- sudden death starts this many turns later per extra fighter a side
	maxBeats = 14,
}

-- ------------------------------------------------------------------ helpers
local function has(t, v)
	if type(t) ~= 'table' or v == nil then return false end
	for _, x in ipairs(t) do if x == v then return true end end
	return false
end
R.has = has

local function lower(s) return type(s) == 'string' and s:lower() or '' end

local function strHash(s) -- stable 31-bit hash for per-character variety
	local h = 5381
	for i = 1, #s do h = (h * 33 + s:byte(i)) % 2147483647 end
	return h
end
R.strHash = strHash

-- ------------------------------------------------------------------ kits
-- A clash kit is three skills (normal, special, finisher) plus an optional super, each with a state the
-- director plays, coins and power numbers, a damage kind and a reach. Built from the move CLASS (meter
-- cost and flags), frame data when present, tier and persona; dmg and hits counts are only a weak hint
-- because half the roster reports 0 for them.
local GENERIC_NAME = {'^%s*$', '^special%s*%d*$', '^super%s*%d*$', '^hyper%s*%d*$', '^skill[%s_]*%d*$',
	'^move%s*%d*$', '^attack%s*%d*$', '^sp%s*%d*$', '^ex%s*%d*$', '^s%d+$', '^%d+$',
	-- combo strings, hit counters and button names are pieces of a chain, not a skill anyone would name
	'^combo', '%scombo%s*%d', '%d+%s*%-%s*%d+', '%shit%s*%d', '^%d+%a%a%s+hit', '^[lmh][pk]%s*%d*$',
	'^light%s+[pk]', '^medium%s+[pk]', '^heavy%s+[pk]', '^strong%s+[pk]', '^weak%s+[pk]', '^stand%s+[lmh]',
	'^crouch%s+[lmh]', '^air%s+[lmh]', '^normal%s*%d*$', '^basic%s+attack', '^punch%s*%d*$', '^kick%s*%d*$',
	'^start$', '^end$', '^loop$', 'golpe normal', '%snormal%s*%d*$', '^strike$', '%a%s*%-%s*%d+$', '^%W*combos?%W*$',
	'^%d+%s+combos?$'}
-- input notation in front of a name ("Down + C Shuriken", "C - Tierra", "236C Fireball") is not part of it
local DIRS = {down = true, up = true, forward = true, back = true, fwd = true, bwd = true, d = true, u = true, f = true,
	b = true, df = true, db = true, uf = true, ub = true, qcf = true, qcb = true, dp = true, hcf = true, hcb = true,
	baixo = true, cima = true, frente = true, tras = true, abajo = true, arriba = true, adelante = true, atras = true}
-- words a name made only of inputs is built from ("Down + A", "SUPER BACK+B")
local INPUT_WORDS = {a = true, b = true, c = true, x = true, y = true, z = true, s = true, super = true, ex = true,
	hyper = true, special = true, button = true, hold = true, air = true, crouch = true, stand = true}
-- display name: chain suffixes off ("Genjutsu - Start" shows as "Genjutsu")
local function cleanName(name)
	if type(name) ~= 'string' then return name end
	local n = name:gsub('%s*[%-:]%s*[Ss]tart%s*$', ''):gsub('%s*%(%s*[Ss]tart%s*%)%s*$', ''):gsub('%s+[Ss]tart%s*$', '')
	-- trailing hit counters ("Stand 1 Sword - 1st Hit", "Rasengan: Hit 2") are a piece of the chain
	n = n:gsub('%s*[%-:]%s*%d+%a%a%s+[Hh][Ii][Tt]%s*$', ''):gsub('%s*[%-:]%s*[Hh][Ii][Tt]%s*%d+%s*$', '')
	n = n:gsub('^%s+', ''):gsub('%s+$', '')
	for _ = 1, 3 do
		n = n:gsub('%s*%([^%)]*%+[^%)]*%)?%s*$', ''):gsub('%s*%(%s*%d*%s*%)?%s*$', '')
		local first, rest = n:match('^([%w]+)%s*%+%s*%a[%s:]+(.+)$')
		if first and (DIRS[first:lower()] or first:match('^%d+$')) then n = rest end
		n = n:gsub('^[ABCXYZabcxyz]%s*[%-:]%s+', ''):gsub('^%d+[ABCXYZabcxyz]%s+', ''):gsub('^[ABCXYZ]%+[ABCXYZ]%s+', '')
	end
	if n == '' then return name end
	return n
end
R.cleanName = cleanName
local NOT_ATTACK = {'mode', 'transform', 'intro', 'taunt', 'win pose', 'charge', 'power up', 'powerup',
	'teleport', 'dash', 'run', 'jump', 'guard', 'counter', 'parry', 'kawarimi', 'substitut', 'awaken',
	'release', '%- fin$', '%-fin$', ' fin$', 'stance', 'heal', 'buff', 'aura', 'recover', 'summon'}
local KIND_WORDS = {
	slash = {'slash', 'sword', 'blade', 'cut', 'zan', 'kenjutsu', 'katana', 'slice', 'cleave', 'claw', 'scythe',
		'saber', 'sabre', 'getsuga', 'iai', 'tachi', 'edge', 'wind'},
	pierce = {'stab', 'pierce', 'spear', 'shot', 'beam', 'arrow', 'gun', 'bullet', 'lance', 'needle', 'thrust',
		'rasengan', 'chidori', 'ray', 'laser', 'cannon', 'kamehameha', 'blast', 'drill', 'spike', 'fang'},
}

local function genericName(name)
	local n = lower(name)
	for _, p in ipairs(GENERIC_NAME) do if n:find(p) then return true end end
	-- a stray comment fragment parsed as a name ("boxes at the same time."): starts lowercase and ends in a
	-- full stop (all-lowercase names without one, like "kage buushin cho odama rasengan", are real moves)
	if type(name) == 'string' and name:find('^%l.*%.%s*$') then return true end
	local words, inputOnly = 0, true
	for w in n:gmatch('%a+') do
		words = words + 1
		if not (INPUT_WORDS[w] or DIRS[w]) then inputOnly = false break end
	end
	return words > 0 and inputOnly
end

R.genericName = genericName

local function notAttackName(name)
	local n = lower(name)
	for _, p in ipairs(NOT_ATTACK) do if n:find(p) then return true end end
	return false
end

function R.kindOf(name)
	local n = lower(name)
	for _, kind in ipairs({'slash', 'pierce'}) do
		for _, w in ipairs(KIND_WORDS[kind]) do if n:find(w, 1, true) then return kind end end
	end
	return 'blunt'
end

local function isGroundAttack(m)
	if type(m) ~= 'table' or type(m.st) ~= 'number' then return false end
	if m.air or m.stype == 'A' or m.charge or m.shadow then return false end
	if m.st < 200 or (m.st >= 5000 and m.st < 6000) then return false end
	if notAttackName(m.name) then return false end
	return (m.hits or 0) > 0 or (m.dmg or 0) > 0 or m.proj or m.helper or m.throw or false
end

local function classOf(m)
	local p = m.power or 0
	if p >= 1000 then return 'super' end
	if p > 0 or m.super or m.st >= 1000 then return 'special' end
	return 'normal'
end

local function scoreMove(m, scale)
	local s = 0
	local direct = ((m.hits or 0) > 0 or (m.dmg or 0) > 0) and not m.proj and not m.helper
	if direct then s = s + 3 end
	if m.startup then s = s + 2 end
	if m.st < 10000 then s = s + 2 end -- 10000+ are mostly alternate-form copies (an extra mode's states)
	if m.reach and m.reach / scale <= 150 then s = s + 1 end
	if m.throw then s = s - 1 end
	if (m.hits or 0) == 0 and (m.dmg or 0) == 0 then s = s - 2 end
	if not genericName(m.name) then s = s + 1 end
	m.named = not genericName(m.name) and not genericName(cleanName(m.name))
	if m.startup and m.startup > 60 then s = s - 2 end -- a 1 s wind-up looks dead on screen
	if m.total and m.total > 240 then s = s - 2 end
	return s
end

local function shape(class, persona, slot)
	local c = R.CLASS[class]
	local sk = {class = class, base = c.base, coins = c.coins, coin = c.coin}
	if persona == 'berserker' then sk.coin, sk.base = sk.coin + 1, sk.base - 1
	elseif persona == 'effortless' and slot == 3 then sk.base = sk.base + 1
	elseif persona == 'rushdown' and slot == 1 then sk.coins, sk.coin = 3, 3
	elseif persona == 'warrior' and slot == 3 then sk.base = sk.base + 1
	elseif persona == 'tactician' and slot == 2 then sk.coins, sk.base = 2, sk.base + 2
	elseif persona == 'zoner' and slot == 2 then sk.coins, sk.coin, sk.base = 4, 3, sk.base - 1
	elseif persona == 'trickster' and slot == 3 then sk.coins, sk.coin, sk.base = 4, 3, sk.base
	end
	return sk
end

local FALLBACK = {
	{st = 200, name = 'Strike'}, {st = 210, name = 'Heavy Strike'}, {st = 230, name = 'Sweep'},
	{st = 220, name = 'Crushing Blow'}, {st = 240, name = 'Rising Blow'},
}

local function moveSkill(m, class, persona, slot, scale, sig)
	local sk = shape(class, persona, slot)
	local name = cleanName(m.name)
	-- the identity signature name, when the move's own is a placeholder (and the signature is not one too)
	if genericName(name) or genericName(m.name) then name = (sig and not genericName(cleanName(sig)) and cleanName(sig)) or nil end
	sk.state = m.st
	sk.name = name or ({'Strike', 'Technique', 'Signature', 'Ultimate'})[slot] or 'Strike'
	sk.kind = R.kindOf(m.name or '')
	sk.reach = m.reach and clamp(floor(m.reach / scale), 20, 160) or ((m.proj or m.helper) and 90 or 40)
	sk.proj = (m.proj or m.helper) and true or false
	sk.throw = m.throw and true or false
	sk.startup, sk.total = m.startup, m.total
	if class == 'super' then sk.power = max(1000, m.power or 1000) end
	return sk
end

local function fallbackSkill(i, persona, slot)
	local f = FALLBACK[i] or FALLBACK[1]
	local class = slot == 1 and 'normal' or (slot == 2 and 'special' or 'finisher')
	local sk = shape(class, persona, slot)
	sk.state, sk.name, sk.kind, sk.reach, sk.fallback = f.st, f.name, 'blunt', 40, true
	return sk
end

local function sidecarSkill(s, persona)
	if type(s) ~= 'table' then return nil end
	local class = ({normal = 'normal', special = 'special', super = 'super', finisher = 'finisher'})[lower(s.class)] or 'special'
	local sk = shape(class, persona, class == 'normal' and 1 or (class == 'special' and 2 or 3))
	sk.state = tonumber(s.state)
	sk.name = type(s.name) == 'string' and s.name ~= '' and s.name or 'Skill'
	sk.coins = clamp(floor(tonumber(s.coins) or sk.coins), 1, 4)
	sk.base = clamp(floor(tonumber(s.base) or sk.base), 0, 30)
	sk.coin = clamp(floor(tonumber(s.coin) or sk.coin), 1, 12)
	sk.kind = ({slash = 'slash', pierce = 'pierce', blunt = 'blunt'})[lower(s.kind)] or 'blunt'
	sk.reach = clamp(floor(tonumber(s.reach) or 40), 10, 200)
	sk.explicit = true
	if class == 'super' then sk.power = max(1, floor(tonumber(s.power) or 1000)) end
	return sk
end

-- prof: a woo/roster/chars/<slug>.json table (or nil). Returns the kit; never fails.
function R.deriveKit(prof)
	prof = type(prof) == 'table' and prof or {}
	local persona = R.PERSONA[prof.persona] and prof.persona or 'brawler'
	local scale = (tonumber(prof.localcoord) or 320) / 320
	if scale <= 0 then scale = 1 end
	local idt = type(prof.identity) == 'table' and prof.identity or {}
	local sigOf = {}
	if type(idt.roles) == 'table' and type(idt.sig) == 'table' then
		for role, st in pairs(idt.roles) do if type(idt.sig[role]) == 'string' then sigOf[st] = idt.sig[role] end end
	end
	local kit = {skills = {}, poses = {}, alt = {}, dash = 100, guard = 120, resist = {slash = 1, pierce = 1, blunt = 1}}
	local cs = type(prof.clash) == 'table' and prof.clash or nil
	if cs then
		kit.dash = tonumber(cs.dash) or kit.dash
		kit.guard = tonumber(cs.guard) or kit.guard
		if type(cs.resist) == 'table' then
			for _, k in ipairs({'slash', 'pierce', 'blunt'}) do
				local v = tonumber(cs.resist[k])
				if v then kit.resist[k] = clamp(v, 0.25, 3) end
			end
		end
	end
	-- an explicit kit from the character's sidecar wins over anything derived
	if cs and type(cs.skills) == 'table' and #cs.skills > 0 then
		for _, s in ipairs(cs.skills) do
			local sk = sidecarSkill(s, persona)
			if sk then
				if sk.class == 'super' then kit.super = kit.super or sk else table.insert(kit.skills, sk) end
			end
		end
		kit.explicit = true
	end
	-- derived candidates per class, best first
	local by = {normal = {}, special = {}, super = {}}
	local seen = {}
	for _, m in ipairs(type(prof.moves) == 'table' and prof.moves or {}) do
		if isGroundAttack(m) and not seen[m.st] then
			seen[m.st] = true
			local c = classOf(m)
			table.insert(by[c], {m = m, s = scoreMove(m, scale)})
		end
	end
	for _, list in pairs(by) do
		table.sort(list, function(a, b) if a.s ~= b.s then return a.s > b.s end return a.m.st < b.m.st end)
	end
	-- fast direct normals become the beat poses (both fighters swing on every clash beat)
	for _, e in ipairs(by.normal) do
		local m = e.m
		if not m.proj and not m.helper and not m.throw and (not m.startup or m.startup <= 20) and #kit.poses < 4 then
			table.insert(kit.poses, m.st)
		end
	end
	for _, st in ipairs({200, 210, 230}) do if #kit.poses < 3 and not has(kit.poses, st) then table.insert(kit.poses, st) end end
	if not kit.explicit then
		local used = {}
		-- named moves first: a skill called "Combo 2 - 1" only gets in when nothing with a real name is left
		local function take(list, class, slot, namedOnly)
			for _, e in ipairs(list) do
				if not used[e.m.st] and (not namedOnly or e.m.named or sigOf[e.m.st]) then
					used[e.m.st] = true
					return moveSkill(e.m, class, persona, slot, scale, sigOf[e.m.st])
				end
			end
		end
		local s1 = take(by.normal, 'normal', 1, true) or take(by.normal, 'normal', 1)
		local s3 = take(by.special, 'finisher', 3, true) or take(by.super, 'finisher', 3, true)
		local s2 = take(by.special, 'special', 2, true) or take(by.normal, 'special', 2, true)
		s2 = s2 or take(by.special, 'special', 2) or take(by.normal, 'special', 2)
		s3 = s3 or take(by.special, 'finisher', 3) or take(by.super, 'finisher', 3) or take(by.normal, 'finisher', 3, true)
			or take(by.normal, 'finisher', 3)
		kit.skills[1] = s1 or fallbackSkill(1, persona, 1)
		kit.skills[2] = s2 or fallbackSkill(2, persona, 2)
		kit.skills[3] = s3 or fallbackSkill(3, persona, 3)
		local sup = take(by.super, 'super', 4, true) or take(by.super, 'super', 4)
		if sup then kit.super = sup end
		-- runtime alternates: the director swaps in the next one if a state is missing or never connects
		for _, list in pairs(by) do
			for _, e in ipairs(list) do if not used[e.m.st] and #kit.alt < 6 then table.insert(kit.alt, e.m.st) end end
		end
	end
	if #kit.skills == 0 then kit.skills[1] = fallbackSkill(1, persona, 1) end
	for i, sk in ipairs(kit.skills) do
		sk.slot = i
		sk.weight = sk.weight or (R.CLASS[sk.class] and R.CLASS[sk.class].weight) or 1
		if sk.weight <= 0 then sk.weight = 1 end
	end
	if kit.super then kit.super.slot, kit.super.weight = 4, 0 end
	return kit
end

-- ------------------------------------------------------------------ units
-- info: {pn, side, prof, name, hpMax?, power?, powerMax?, lifeMax?}. The ledger keeps its own points
-- (tier HP); the director mirrors the fraction onto the engine life bar.
function R.newUnit(info)
	local prof = type(info.prof) == 'table' and info.prof or {}
	local tier = clamp(floor(tonumber(prof.tier) or 3), 1, 6)
	local persona = R.PERSONA[prof.persona] and prof.persona or 'brawler'
	local lore = type(prof.lore) == 'table' and prof.lore or {}
	local u = {
		pn = info.pn, side = info.side, slot = tonumber(info.slot), faced = {}, name = info.name or prof.display or prof.name or ('P' .. tostring(info.pn)),
		tier = tier, persona = persona, P = R.PERSONA[persona], T = R.TIER[tier],
		series = type(prof.series) == 'string' and prof.series or nil,
		key = type(lore.key) == 'string' and lore.key or nil,
		groups = type(lore.groups) == 'table' and lore.groups or {},
		partners = type(lore.partners) == 'table' and lore.partners or {},
		rivals = type(lore.rivals) == 'table' and lore.rivals or {},
		lines = type(prof.lines) == 'table' and prof.lines or nil,
		kit = R.deriveKit(prof),
		morale = 0, power = info.power or 0, powerMax = info.powerMax or 3000,
		stagger = nil, staggerDeep = false, nextTh = 1, dead = false, acted = false,
		res = {pow = 0, speed = 0, heads = 0, tags = {}},
		helped = -1, panic = false, kills = 0, wins = 0, losses = 0,
	}
	u.hpMax = R.TIER[tier].hp
	u.hp = u.hpMax
	u.th = R.STAGGER_SETS[tier]
	return u
end

-- ------------------------------------------------------------------ relations
function R.partners(a, b)
	return (b.key and has(a.partners, b.key)) or (a.key and has(b.partners, a.key)) or false
end
function R.rivals(a, b)
	return (b.key and has(a.rivals, b.key)) or (a.key and has(b.rivals, a.key)) or false
end
function R.sharedGroup(a, b)
	for _, g in ipairs(a.groups) do if has(b.groups, g) then return g end end
	return nil
end
function R.sameSeries(a, b)
	return a.series and a.series == b.series and not R.COLLECTIVE[a.series] and a.series or nil
end

-- ------------------------------------------------------------------ team resonance (the matching set)
-- Teammates from one series (not the collective buckets), one lore group, or canon partners power each
-- other up. Membership of a set: +3% coin heads. A canon partner on the team: +3% heads. A full set
-- (every member of a 2+ team shares one series or one group): PERFECT RESONANCE, +1 speed as well.
-- Cap +6% heads. A flat +1 clash power was worth a whole tier (84-88% wins in the headless check), so the
-- bonus rides on the coins instead and a mixed team still wins its share.
local function upper(s) return (s or ''):upper() end

function R.resonance(team)
	local banners = {}
	for _, u in ipairs(team) do u.res = {pow = 0, speed = 0, heads = 0, tags = {}} end
	if #team < 2 then return banners end
	local inSet, partnered = {}, {}
	-- series sets
	local bySeries, byGroup = {}, {}
	for _, u in ipairs(team) do
		if u.series and not R.COLLECTIVE[u.series] then
			bySeries[u.series] = bySeries[u.series] or {}
			table.insert(bySeries[u.series], u)
		end
		local seenG = {}
		for _, g in ipairs(u.groups) do
			if not seenG[g] then
				seenG[g] = true
				byGroup[g] = byGroup[g] or {}
				table.insert(byGroup[g], u)
			end
		end
	end
	local full = false
	local function addSet(kind, label, members)
		local pns = {}
		for _, u in ipairs(members) do inSet[u] = true table.insert(pns, u.pn) end
		local isFull = #members == #team
		if isFull then full = true end
		table.insert(banners, {kind = kind, label = upper(label), members = pns, full = isFull, size = #members})
	end
	local keys = {}
	for s, members in pairs(bySeries) do if #members >= 2 then table.insert(keys, s) end end
	table.sort(keys)
	for _, s in ipairs(keys) do addSet('series', s, bySeries[s]) end
	-- groups: only the largest group per member set is announced (Konoha and Team 7 both match Naruto + Sasuke)
	local gkeys = {}
	for g, members in pairs(byGroup) do if #members >= 2 then table.insert(gkeys, g) end end
	table.sort(gkeys, function(a, b)
		if #byGroup[a] ~= #byGroup[b] then return #byGroup[a] > #byGroup[b] end
		return a < b
	end)
	local announced = {}
	for _, g in ipairs(gkeys) do
		local sig = {}
		for _, u in ipairs(byGroup[g]) do table.insert(sig, u.pn) end
		table.sort(sig)
		local id = table.concat(sig, ',')
		if not announced[id] then
			announced[id] = true
			addSet('group', g, byGroup[g])
		end
	end
	for i = 1, #team do
		for j = i + 1, #team do
			local a, b = team[i], team[j]
			if R.partners(a, b) then
				partnered[a], partnered[b] = true, true
				table.insert(banners, {kind = 'partners', label = upper(a.name) .. ' & ' .. upper(b.name), members = {a.pn, b.pn}, size = 2})
			end
		end
	end
	for _, u in ipairs(team) do
		local r = u.res
		if inSet[u] then r.heads = r.heads + R.K.resSet table.insert(r.tags, 'SET') end
		if partnered[u] then r.heads = r.heads + R.K.resBond table.insert(r.tags, 'BOND') end
		if full then r.speed = 1 table.insert(r.tags, 'PERFECT') end
		r.heads = min(r.heads, R.K.resCap)
	end
	if full then table.insert(banners, 1, {kind = 'perfect', label = 'PERFECT RESONANCE', members = {}, full = true, size = #team}) end
	return banners
end

-- ------------------------------------------------------------------ the fight state
-- units: list from R.newUnit. Returns the state the director keeps for the whole round.
function R.newFight(units, seed, setup)
	local S = {units = units, byPn = {}, turn = 0, rng = R.rng(seed or 1), sides = {[1] = {}, [2] = {}}, log = {},
		setup = R.setupDefaults(setup), aimed = {}}
	for _, u in ipairs(units) do
		S.byPn[u.pn] = u
		table.insert(S.sides[u.side], u)
		u.faced = u.faced or {}
	end
	-- a unit without a pick slot takes its place in the side's list (slots order the lineup and the pairs)
	for side = 1, 2 do
		local used = {}
		for _, u in ipairs(S.sides[side]) do if u.slot then used[u.slot] = true end end
		local k = 0
		for _, u in ipairs(S.sides[side]) do
			if not u.slot then
				repeat k = k + 1 until not used[k]
				u.slot, used[k] = k, true
			end
		end
	end
	S.banners = {[1] = R.resonance(S.sides[1]), [2] = R.resonance(S.sides[2])}
	S.teamSize = max(#S.sides[1], #S.sides[2])
	S.pace = R.K.pace[clamp(S.teamSize, 1, #R.K.pace)]
	S.sdTurn = R.K.suddenDeath + R.K.sdPerFighter * (S.teamSize - 1)
	-- rival call-outs: canon rivals on opposite sides
	S.rivalPairs = {}
	for _, a in ipairs(S.sides[1]) do
		for _, b in ipairs(S.sides[2]) do
			if R.rivals(a, b) then table.insert(S.rivalPairs, {a.pn, b.pn}) end
		end
	end
	return S
end

function R.alive(S, side)
	local n = 0
	for _, u in ipairs(S.sides[side]) do if not u.dead then n = n + 1 end end
	return n
end

function R.over(S)
	local a, b = R.alive(S, 1), R.alive(S, 2)
	if a == 0 or b == 0 then return true, (a > 0 and 1 or (b > 0 and 2 or 0)) end
	return false
end

local function enemies(S, u)
	local out = {}
	for _, e in ipairs(S.sides[3 - u.side]) do if not e.dead then table.insert(out, e) end end
	return out
end

local function canAct(S, u)
	return not u.dead and not (u.stagger and u.stagger >= S.turn) and not u.panic
end
R.canAct = canAct

function R.headChance(u)
	return clamp(0.5 + u.morale / 100 + u.P.heads + u.res.heads, R.K.headsMin, R.K.headsMax)
end

function R.addMorale(u, d)
	u.morale = clamp(u.morale + d, R.K.moraleMin, R.K.moraleMax)
end

local function addMeter(u, d) u.power = clamp(u.power + d, 0, u.powerMax) end

-- Sudden death: damage climbs once the round has run long (designed: rounds stay bounded).
function R.dmgClimb(S)
	if S.turn < S.sdTurn then return 1 end
	return 1.5 + 0.5 * floor((S.turn - S.sdTurn) / 4)
end

-- ------------------------------------------------------------------ turns
-- Every living fighter rolls speed (extracted: random in a min..max range each turn); fastest acts first.
function R.newTurn(S)
	S.turn = S.turn + 1
	local order, notes = {}, {}
	for _, u in ipairs(S.units) do
		u.acted = false
		if u.stagger and u.stagger < S.turn then u.stagger, u.staggerDeep = nil, false table.insert(notes, {t = 'recover', pn = u.pn}) end
		if u.panicDone then u.panic, u.panicDone = false, nil end
		if not u.dead then
			local lo = u.T.smin + u.P.smin + u.res.speed
			local hi = max(lo, u.T.smax + u.P.smax + u.res.speed)
			u.speed = S.rng:int(lo, hi)
			u.tie = S.rng:next()
			table.insert(order, u)
			if u.morale <= R.K.panicAt and not u.panic then
				u.panic = true
				table.insert(notes, {t = 'panic', pn = u.pn})
			end
		end
	end
	table.sort(order, function(a, b) if a.speed ~= b.speed then return a.speed > b.speed end return a.tie > b.tie end)
	S.order = order
	-- targets are committed at the turn start (designed: the turn shot shows who faces whom); a fighter whose
	-- target falls before it acts picks again
	S.aimed = {}
	for _, u in ipairs(order) do
		local t = R.pickTarget(S, u)
		u.target = t and t.pn or nil
		if t then S.aimed[t.pn] = (S.aimed[t.pn] or 0) + 1 end
	end
	if S.turn == S.sdTurn then table.insert(notes, {t = 'suddendeath'}) end
	return order, notes
end

-- Target choice follows the match setup's matchups (designed; the viewer picks them on the setup screen):
--   mixup   a fresh foe: someone this fighter has faced least, not last turn's foe, not already swarmed;
--           a canon rival is a little more likely
--   rotate  the lineups shift one place every turn (slot i of side 1 meets slot i + turn - 1 of side 2)
--   pairs   the viewer's pairs (side 1 slot -> side 2 slot); a fighter whose foe is down mixes it up
--   style   each fighter by its own style: a canon rival 80% of the time, else its persona's aim
local function bySlot(S, side)
	local out = {}
	for _, e in ipairs(S.sides[side]) do if not e.dead then out[#out + 1] = e end end
	table.sort(out, function(a, b) return a.slot < b.slot end)
	return out
end
local function mixTarget(S, u, es)
	local best, bestV
	for _, e in ipairs(es) do
		local v = -(u.faced[e.pn] or 0) - (u.lastFoe == e.pn and 1.5 or 0) - 0.8 * (S.aimed[e.pn] or 0)
			+ (R.rivals(u, e) and 0.5 or 0) + S.rng:next() * 1.2
		if not bestV or v > bestV then best, bestV = e, v end
	end
	return best
end
local function rotateTarget(S, u, es)
	local mine = bySlot(S, u.side)
	local i = 1
	for k, e in ipairs(mine) do if e == u then i = k break end end
	local off = S.turn - 1
	local k = u.side == 1 and (i - 1 + off) or (i - 1 - off)
	return es[k % #es + 1]
end
local function pairTarget(S, u, es)
	local want
	if u.side == 1 then
		want = S.setup.pairs[u.slot]
	else
		for a, b in pairs(S.setup.pairs) do
			if b == u.slot and (not want or a < want) then want = a end
		end
	end
	if want then
		for _, e in ipairs(es) do if e.slot == want then return e end end
	end
	return mixTarget(S, u, es)
end
function R.pickTarget(S, u)
	local es = enemies(S, u)
	if #es == 0 then return nil end
	local mode = S.setup and S.setup.match or 'style'
	if mode == 'mixup' then return mixTarget(S, u, es) end
	if mode == 'rotate' then
		local sorted = bySlot(S, 3 - u.side)
		return rotateTarget(S, u, sorted)
	end
	if mode == 'pairs' then return pairTarget(S, u, es) end
	local rivals = {}
	for _, e in ipairs(es) do if R.rivals(u, e) then table.insert(rivals, e) end end
	if #rivals > 0 and S.rng:chance(0.8) then return S.rng:pick(rivals) end
	local aim = u.P.aim
	local best, bestV = nil, nil
	for _, e in ipairs(es) do
		local v
		if aim == 'weak' then v = -e.hp / e.hpMax
		elseif aim == 'strong' then v = e.tier + e.hp / e.hpMax
		elseif aim == 'broken' then v = (e.stagger and 2 or 0) + (e.panic and 1 or 0) - e.hp / e.hpMax * 0.5
		else v = 0 end
		v = v + S.rng:next() * 0.6 -- some spread, so a 4v4 does not funnel into one fighter
		if not bestV or v > bestV then best, bestV = e, v end
	end
	return best
end

-- Skill draw: weighted by class (normal 3, special 2, finisher 1); a super when the meter allows it and
-- the moment is right (enemy at half life or lower, or morale high).
function R.pickSkill(S, u, target)
	local k = u.kit
	if k.super and u.power >= (k.super.power or 1000) then
		local late = target and target.hp <= target.hpMax * 0.5
		if (late or u.morale >= 20) and S.rng:chance(0.7) then return k.super end
	end
	local total = 0
	for _, sk in ipairs(k.skills) do total = total + sk.weight end
	local r = S.rng:next() * total
	for _, sk in ipairs(k.skills) do
		r = r - sk.weight
		if r < 0 then return sk end
	end
	return k.skills[#k.skills]
end

-- Next action of the turn, or nil when everyone has acted.
function R.nextAction(S)
	for _, u in ipairs(S.order or {}) do
		if not u.acted and not u.dead then
			u.acted = true
			if u.panic then
				u.panicDone = true
				R.addMorale(u, 15) -- the panic passes; it comes back shaken, not broken
				return {kind = 'skip', a = u.pn, why = 'panic'}
			end
			if u.stagger and u.stagger >= S.turn then return {kind = 'skip', a = u.pn, why = 'stagger'} end
			local t = u.target and S.byPn[u.target]
			if not t or t.dead then t = R.pickTarget(S, u) end
			if not t then return nil end
			u.faced[t.pn] = (u.faced[t.pn] or 0) + 1
			u.lastFoe = t.pn
			if not t.acted and canAct(S, t) then
				t.acted = true
				t.faced[u.pn] = (t.faced[u.pn] or 0) + 1
				t.lastFoe = u.pn
				return {kind = 'clash', a = u.pn, b = t.pn}
			end
			return {kind = 'onesided', a = u.pn, b = t.pn}
		end
	end
	return nil
end

-- ------------------------------------------------------------------ damage
local function staggerCheck(S, u, notes)
	while u.th[u.nextTh] and u.hp > 0 and u.hp <= u.hpMax * u.th[u.nextTh] do
		if u.stagger and u.stagger >= S.turn then u.staggerDeep = true end
		u.stagger = S.turn + 1 -- cannot act until the end of the next turn (extracted rule text)
		u.nextTh = u.nextTh + 1
		table.insert(notes, {t = 'stagger', pn = u.pn, deep = u.staggerDeep})
	end
end

-- Kill bookkeeping: morale for the killer, its allies and the victim's allies (extracted events).
local function onKill(S, by, victim, notes)
	victim.dead, victim.hp = true, 0
	by.kills = by.kills + 1
	R.addMorale(by, R.K.killMorale)
	for _, a in ipairs(S.sides[by.side]) do if a ~= by and not a.dead then R.addMorale(a, R.K.allyKillMorale) end end
	for _, a in ipairs(S.sides[victim.side]) do if a ~= victim and not a.dead then R.addMorale(a, R.K.allyDeathMorale) end end
	table.insert(notes, {t = 'kill', pn = victim.pn, by = by.pn})
end

-- One coin of a skill landing. Returns the hit record (with the victim's ledger HP after it).
local function landCoin(S, by, to, sk, power, mul, clashCount, opts)
	local m = R.K.dmg * S.pace * (by.P.dmg or 1) * (to.kit.resist[sk.kind] or 1) * mul * R.dmgClimb(S)
	m = m * (1 + R.K.clashRound * (clashCount or 0))
	if to.stagger and to.stagger >= S.turn then m = m * (to.staggerDeep and R.K.staggerDeep or R.K.staggerDmg) end
	local hit = {by = by.pn, to = to.pn, power = power, notes = {}}
	if opts and opts.evaded then
		hit.dmg, hit.evaded = 0, true
	else
		if opts and opts.guarded then m, hit.guarded = m * R.K.guardMul, true end
		local dmg = max(1, floor(power * m + 0.5))
		hit.dmg = min(dmg, to.hp)
		hit.over = dmg
		to.hp = to.hp - hit.dmg
		addMeter(to, R.K.meterHit * hit.dmg)
		if to.hp <= 0 then onKill(S, by, to, hit.notes) else staggerCheck(S, to, hit.notes) end
	end
	hit.hp = to.hp
	hit.kill = to.dead
	return hit
end

local function basePower(u, sk, extra)
	return sk.base + u.T.pow + u.res.pow + (extra or 0)
end

-- Toss n coins; returns heads count.
local function toss(S, u, n)
	local p, h = R.headChance(u), 0
	for _ = 1, n do if S.rng:chance(p) then h = h + 1 end end
	return h
end

-- The attacker's coins land one by one; each coin's power is the running total (base + heads so far).
local function strike(S, by, to, sk, coins, mul, clashCount, defense)
	local hits = {}
	local p = R.headChance(by)
	local power = basePower(by, sk)
	for i = 1, coins do
		if to.dead then break end
		if S.rng:chance(p) then power = power + sk.coin end
		local opts
		if defense == 'guard' then opts = {guarded = true}
		elseif defense == 'evade' and S.rng:chance(to.P.evade + 0.15) then opts = {evaded = true} end
		local h = landCoin(S, by, to, sk, power, mul, clashCount, opts)
		h.coin = i
		table.insert(hits, h)
	end
	return hits
end

-- A partner (canon) or lore/series teammate joins in after a won exchange.
local function followUp(S, by, to)
	if to.dead then return nil end
	local best, kind
	for _, a in ipairs(S.sides[by.side]) do
		if a ~= by and canAct(S, a) and a.helped ~= S.turn then
			if R.partners(by, a) then
				if not best or kind ~= 'followup' then best, kind = a, 'followup' end
			elseif not best and (R.sharedGroup(by, a) or R.sameSeries(by, a)) then
				best, kind = a, 'assist'
			end
		end
	end
	if not best then return nil end
	if not S.rng:chance(kind == 'followup' and R.K.followChance or R.K.assistChance) then return nil end
	best.helped = S.turn
	local sk = best.kit.skills[min(3, #best.kit.skills)] or best.kit.skills[1]
	if kind == 'assist' then sk = best.kit.skills[min(2, #best.kit.skills)] or sk end
	local mul = kind == 'followup' and R.K.followMul or R.K.assistMul
	local f = {kind = kind, by = best.pn, sk = sk, to = to.pn}
	f.hits = strike(S, best, to, sk, sk.coins, mul, 0, 'none')
	if kind == 'followup' then
		R.addMorale(best, R.K.followMorale)
		R.addMorale(by, R.K.followMorale)
	end
	return f
end

-- ------------------------------------------------------------------ scenes
-- A clash: both toss their coins every beat; the higher power wins the beat and the loser loses a coin
-- (extracted flow: per-round clash result, "can the clash continue", total clash count). When one side has
-- no coins left the winner's remaining coins land on the loser, worth more the longer the clash ran.
function R.resolveClash(S, a, b)
	local sa, sb = R.pickSkill(S, a, b), R.pickSkill(S, b, a)
	local fated = R.rivals(a, b)
	local sc = {kind = 'clash', a = a.pn, b = b.pn, skA = sa, skB = sb, fated = fated, beats = {}, notes = {}}
	if sa.power then addMeter(a, -sa.power) end
	if sb.power then addMeter(b, -sb.power) end
	local ca = sa.coins + (fated and R.K.fatedCoin or 0)
	local cb = sb.coins + (fated and R.K.fatedCoin or 0)
	if fated then R.addMorale(a, R.K.fatedMorale) R.addMorale(b, R.K.fatedMorale) end
	local count, ties = 0, 0
	while ca > 0 and cb > 0 and #sc.beats < R.K.maxBeats do
		local ha, hb = toss(S, a, ca), toss(S, b, cb)
		local pa = basePower(a, sa, ha * sa.coin)
		local pb = basePower(b, sb, hb * sb.coin)
		local w = 0
		if pa > pb then w = 1 elseif pb > pa then w = 2
		else
			ties = ties + 1
			if ties >= 3 then w = S.rng:chance(0.5) and 1 or 2 end -- three stalemates: someone breaks
		end
		if w == 1 then cb = cb - 1 ties = 0 elseif w == 2 then ca = ca - 1 ties = 0 end
		count = count + 1
		addMeter(a, R.K.meterBeat)
		addMeter(b, R.K.meterBeat)
		table.insert(sc.beats, {pa = pa, pb = pb, ha = ha, hb = hb, w = w, ca = ca, cb = cb})
	end
	if ca > 0 and cb > 0 then -- beat cap: the one with more coins takes it
		if ca >= cb then cb = 0 else ca = 0 end
	end
	local win, lose, wsk, coins = a, b, sa, ca
	if ca <= 0 then win, lose, wsk, coins = b, a, sb, cb end
	sc.win, sc.lose, sc.winSkill, sc.clashCount = win.pn, lose.pn, wsk, count
	win.wins, lose.losses = win.wins + 1, lose.losses + 1
	R.addMorale(win, R.K.winMorale + min(count, 7))
	R.addMorale(lose, R.K.loseMorale)
	addMeter(win, R.K.meterWin)
	sc.hits = strike(S, win, lose, wsk, coins, 1, count, 'none')
	sc.follow = followUp(S, win, lose)
	return sc
end

-- One-sided attack: the target already acted. It guards or evades by persona, or simply takes it.
function R.resolveOneSided(S, a, b)
	local sa = R.pickSkill(S, a, b)
	if sa.power then addMeter(a, -sa.power) end
	local def = 'none'
	if canAct(S, b) or (not b.dead and not (b.stagger and b.stagger >= S.turn)) then
		local r = S.rng:next()
		if r < b.P.guard then def = 'guard' elseif r < b.P.guard + b.P.evade then def = 'evade' end
	end
	local sc = {kind = 'onesided', a = a.pn, b = b.pn, skA = sa, defense = def, notes = {}}
	sc.hits = strike(S, a, b, sa, sa.coins, 1, 0, def)
	sc.win, sc.lose, sc.winSkill = a.pn, b.pn, sa
	sc.follow = followUp(S, a, b)
	return sc
end

-- Resolve whatever comes next. Returns a scene, or nil when the turn is over.
function R.step(S)
	local act = R.nextAction(S)
	if not act then return nil end
	if act.kind == 'skip' then return {kind = 'skip', a = act.a, why = act.why, notes = {}} end
	local a, b = S.byPn[act.a], S.byPn[act.b]
	if act.kind == 'clash' then return R.resolveClash(S, a, b) end
	return R.resolveOneSided(S, a, b)
end

-- ------------------------------------------------------------------ tactical formation (designed staging)
-- Where each living fighter of a side stands between scenes: a distance from the stage centre in 320-wide
-- stage units, on its own side. Close-range fighters hold the front, ranged and support fighters hang back,
-- and the hurt, the staggered and the panicking fall back behind their team. The side with the momentum
-- (higher average morale) presses its line toward the centre and the other gives ground. The front never comes
-- closer than frontMin: the centre stays an open arena where the exchanges are played. Pure: the director walks
-- the fighters there.
R.ROLE = {rushdown = 1.0, berserker = 1.0, brawler = 0.8, warrior = 0.8, effortless = 0.6, trickster = 0.45,
	tactician = 0.25, zoner = 0.0}
R.FORM = {front = 86, solo = 74, span = 210, gapMax = 42, push = 16, frontMin = 66, reach = 290}

function R.frontness(S, u)
	local ranged, n = 0, 0
	for _, sk in ipairs((u.kit and u.kit.skills) or {}) do
		n = n + 1
		if sk.proj or (sk.reach or 40) >= 80 then ranged = ranged + 1 end
	end
	local f = (R.ROLE[u.persona] or 0.5) - (n > 0 and 0.6 * ranged / n or 0) + 0.08 * ((u.tier or 3) - 3)
	local hp = u.hpMax and u.hpMax > 0 and u.hp / u.hpMax or 1
	if hp < 0.35 then f = f - 0.5 elseif hp < 0.6 then f = f - 0.2 end
	if (u.stagger and u.stagger >= (S.turn or 0)) or u.panic then f = f - 0.8 end
	return f
end

local function avgMorale(S, side)
	local s, c = 0, 0
	for _, u in ipairs(S.sides[side]) do if not u.dead then s, c = s + u.morale, c + 1 end end
	return c > 0 and s / c or 0
end

-- Returns {[pn] = {d = distance from centre, rank = 1 front / 2 back, slot = k}} for the side's living fighters.
function R.formation(S, side)
	local list, out = {}, {}
	for _, u in ipairs(S.sides[side]) do if not u.dead then list[#list + 1] = u end end
	local n = #list
	if n == 0 then return out end
	if S.setup and S.setup.lineup == 'order' then
		-- the viewer's lineup: first pick nearest the centre, in pick order, whatever the fight does
		table.sort(list, function(a, b) return (a.slot or a.pn) < (b.slot or b.pn) end)
	else
		local fr = {}
		for _, u in ipairs(list) do fr[u] = R.frontness(S, u) end
		table.sort(list, function(a, b) if fr[a] ~= fr[b] then return fr[a] > fr[b] end return a.pn < b.pn end)
	end
	local F = R.FORM
	local lead = clamp((avgMorale(S, side) - avgMorale(S, 3 - side)) / 30, -1, 1)
	local front = max(F.frontMin, (n == 1 and F.solo or F.front) - lead * F.push)
	-- the last place stays on the stage: a side giving ground closes its gaps instead of backing off the edge
	local gap = n > 1 and min(F.gapMax, F.span / (n - 1), (F.reach - front) / (n - 1)) or 0
	local nFront = n >= 4 and math.ceil(n / 2) or n
	for k, u in ipairs(list) do
		out[u.pn] = {d = front + gap * (k - 1), rank = k <= nFront and 1 or 2, slot = k}
	end
	return out
end

-- ------------------------------------------------------------------ match setup (the viewer orchestrates)
-- CLASH WATCH PICK ends on a setup screen: whether short sides are filled, how fighters choose their foes,
-- how each side lines up, and (for SET PAIRS) who faces who. Pairs are by pick slot: side 1 slot -> side 2 slot.
R.BATTLES = {'live', 'turns'}
R.BATTLE_NAME = {live = 'LIVE', turns = 'TURNS'}
R.BATTLE_HINT = {live = 'everyone fights at once, the camera follows the best fights',
	turns = 'one exchange at a time: speed dice, coins and clashes'}
R.MATCHUPS = {'mixup', 'rotate', 'pairs', 'style'}
R.MATCHUP_NAME = {mixup = 'MIX-UP', rotate = 'ROTATE', pairs = 'SET PAIRS', style = 'BY STYLE'}
R.MATCHUP_HINT = {mixup = 'a fresh foe every turn', rotate = 'the pairs shift one place every turn',
	pairs = 'you set who faces who', style = 'each fighter picks by its own style and its rivals'}
R.LINEUPS = {'role', 'order'}
R.LINEUP_NAME = {role = 'BY ROLE', order = 'AS PICKED'}
R.LINEUP_HINT = {role = 'close-range fighters in front, the hurt fall back', order = 'first pick at the front, in pick order'}

function R.setupDefaults(s)
	s = type(s) == 'table' and s or {}
	local out = {battle = s.battle, match = s.match, lineup = s.lineup, fill = s.fill == true, pairs = {}}
	if not has(R.BATTLES, out.battle) then out.battle = 'live' end
	if not has(R.MATCHUPS, out.match) then out.match = 'mixup' end
	if not has(R.LINEUPS, out.lineup) then out.lineup = 'role' end
	if type(s.pairs) == 'table' then
		for a, b in pairs(s.pairs) do
			a, b = tonumber(a), tonumber(b)
			if a and b then out.pairs[a] = b end
		end
	end
	return out
end

-- names = {{side 1 names in pick order}, {side 2 names}}; prev = the last setup (kept for the session)
function R.setupScreen(names, prev)
	local st = {names = names, s = R.setupDefaults(prev), cur = 1}
	local n1, n2 = #names[1], max(1, #names[2])
	for i = 1, #names[1] do
		local b = st.s.pairs[i]
		if not b or b < 1 or b > n2 then st.s.pairs[i] = (i - 1) % n2 + 1 end
	end
	for k in pairs(st.s.pairs) do if k > n1 then st.s.pairs[k] = nil end end
	R.setupRows(st)
	return st
end

function R.setupRows(st)
	local rows = {{id = 'battle'}, {id = 'fill'}}
	local duel = #st.names[1] <= 1 and #st.names[2] <= 1 and not st.s.fill
	if not duel then
		rows[#rows + 1] = {id = 'match'}
		rows[#rows + 1] = {id = 'lineup'}
		if st.s.match == 'pairs' then
			for i = 1, #st.names[1] do rows[#rows + 1] = {id = 'pair', i = i} end
		end
	end
	rows[#rows + 1] = {id = 'start'}
	st.rows = rows
	st.cur = clamp(st.cur or 1, 1, #rows)
end

local function cycle(list, v, d)
	local i = 1
	for k, x in ipairs(list) do if x == v then i = k end end
	return list[(i - 1 + d) % #list + 1]
end

-- act: 'up', 'down', 'left', 'right', 'ok', 'back'. Returns true when the screen is done (START, or back:
-- start with the setup as it stands).
function R.setupInput(st, act)
	local row = st.rows[st.cur]
	if act == 'up' then
		st.cur = (st.cur - 2) % #st.rows + 1
	elseif act == 'down' then
		st.cur = st.cur % #st.rows + 1
	elseif act == 'back' or act == 'ok' then
		-- confirm starts the fight from any row: the cursor opens on BATTLE, and a confirm press there used to
		-- flip LIVE to TURNS (players press it to get going)
		st.done = true
	elseif act == 'left' or act == 'right' then
		local d = act == 'left' and -1 or 1
		if row.id == 'battle' then
			st.s.battle = cycle(R.BATTLES, st.s.battle, d)
		elseif row.id == 'fill' then
			st.s.fill = not st.s.fill
		elseif row.id == 'match' then
			st.s.match = cycle(R.MATCHUPS, st.s.match, d)
		elseif row.id == 'lineup' then
			st.s.lineup = cycle(R.LINEUPS, st.s.lineup, d)
		elseif row.id == 'pair' then
			local n2 = max(1, #st.names[2])
			st.s.pairs[row.i] = ((st.s.pairs[row.i] or 1) - 1 + d) % n2 + 1
		end
		R.setupRows(st)
		for k, r in ipairs(st.rows) do if r.id == row.id and r.i == row.i then st.cur = k end end
	end
	return st.done == true
end

-- label and value text of one row
function R.setupText(st, row)
	local s = st.s
	if row.id == 'battle' then return 'BATTLE', R.BATTLE_NAME[s.battle], R.BATTLE_HINT[s.battle] end
	if row.id == 'fill' then return 'TEAMS', s.fill and 'FILL TO 6' or 'AS PICKED',
		s.fill and 'short sides get lore teammates' or 'exactly the fighters you picked' end
	if row.id == 'match' then return 'MATCHUPS', R.MATCHUP_NAME[s.match], R.MATCHUP_HINT[s.match] end
	if row.id == 'lineup' then return 'LINEUP', R.LINEUP_NAME[s.lineup], R.LINEUP_HINT[s.lineup] end
	if row.id == 'pair' then return st.names[1][row.i] or '?', st.names[2][s.pairs[row.i] or 1] or '?', nil end
	return 'START', nil, nil
end

-- ------------------------------------------------------------------ live battlefield: duels
-- Everyone fights at once in small duels. fs = the standing fighters {pn, side, slot, faced = {[pn] = n},
-- lastFoe, key, rivals}; k = the rotation index (ROTATE). Every fighter of the larger side takes exactly one
-- foe on the smaller side and every fighter of the smaller side gets at least one, as evenly as it goes, so a
-- duel is a 1 vs 1 or an outnumbered fighter against two or three. Returns {{[1] = {pns}, [2] = {pns}}, ...}.
local function duelScore(S, a, b, mode, rng, count)
	local v = -(count[b.pn] or 0) * 2.5 + rng:next() * 1.0
	-- a duel already under way is kept when the battlefield is paired again (after a fall)
	if a.cur == b.pn then v = v + 3 end
	if mode == 'style' then
		if R.rivals(a, b) then v = v + 4 end
		return v
	end
	v = v - (a.faced[b.pn] or 0) - (a.lastFoe == b.pn and 1.5 or 0)
	if R.rivals(a, b) then v = v + 0.5 end
	return v
end
function R.assignDuels(fs, setup, rng, k)
	setup = R.setupDefaults(setup)
	local side = {{}, {}}
	for _, f in ipairs(fs) do
		f.faced = f.faced or {}
		table.insert(side[f.side], f)
	end
	for s = 1, 2 do table.sort(side[s], function(a, b) return (a.slot or a.pn) < (b.slot or b.pn) end) end
	if #side[1] == 0 or #side[2] == 0 then return {} end
	local si = #side[1] <= #side[2] and 1 or 2 -- the smaller side (side 1 on a tie)
	local small, large = side[si], side[3 - si]
	local foe, count = {}, {}
	local mode = setup.match
	if mode == 'rotate' then
		for i, l in ipairs(large) do
			local s = small[((i - 1 + (k or 0)) % #small) + 1]
			foe[l.pn], count[s.pn] = s, (count[s.pn] or 0) + 1
		end
	else
		if mode == 'pairs' then
			for _, l in ipairs(large) do
				local want
				if l.side == 1 then
					want = setup.pairs[l.slot]
					for _, s in ipairs(small) do if s.slot == want then foe[l.pn] = s end end
				else
					for _, s in ipairs(small) do
						if setup.pairs[s.slot] == l.slot and not foe[l.pn] then foe[l.pn] = s end
					end
				end
				if foe[l.pn] then count[foe[l.pn].pn] = (count[foe[l.pn].pn] or 0) + 1 end
			end
		end
		-- the rest choose: first every fighter of the smaller side gets one, then the leftovers join the
		-- duel that suits them best (fewest fighters already on that foe)
		local free = {}
		for _, l in ipairs(large) do if not foe[l.pn] then free[#free + 1] = l end end
		for i = #free, 2, -1 do
			local j = floor(rng:next() * i) + 1
			free[i], free[j] = free[j], free[i]
		end
		for _, l in ipairs(free) do
			local best, bv
			local need = false
			for _, s in ipairs(small) do if not count[s.pn] then need = true end end
			for _, s in ipairs(small) do
				if not need or not count[s.pn] then
					local v = duelScore(nil, l, s, mode, rng, count)
					if not bv or v > bv then best, bv = s, v end
				end
			end
			foe[l.pn], count[best.pn] = best, (count[best.pn] or 0) + 1
		end
		-- set pairs can leave a fighter of the smaller side alone: move it a partner from a crowded duel
		for _, s in ipairs(small) do
			if not count[s.pn] then
				for _, l in ipairs(large) do
					local cur = foe[l.pn]
					if (count[cur.pn] or 0) > 1 then
						count[cur.pn] = count[cur.pn] - 1
						foe[l.pn], count[s.pn] = s, 1
						break
					end
				end
			end
		end
	end
	local duels = {}
	for _, s in ipairs(small) do
		local d = {[si] = {s.pn}, [3 - si] = {}}
		for _, l in ipairs(large) do if foe[l.pn] == s then table.insert(d[3 - si], l.pn) end end
		if #d[3 - si] > 0 then duels[#duels + 1] = d end
	end
	return duels
end
-- pn -> the foes it fights (and the only fighters that may hit it)
function R.duelFoes(duels)
	local out = {}
	for _, d in ipairs(duels) do
		for s = 1, 2 do
			for _, pn in ipairs(d[s]) do out[pn] = d[3 - s] end
		end
	end
	return out
end

-- Headless round: used by the tests and the balance check. Returns winner side, turns, scenes, beats.
function R.simulate(S, maxTurns)
	local scenes, beats, hits = 0, 0, 0
	maxTurns = maxTurns or 200
	while S.turn < maxTurns do
		local over, w = R.over(S)
		if over then return w, S.turn, scenes, beats, hits end
		R.newTurn(S)
		while true do
			local sc = R.step(S)
			if not sc then break end
			scenes = scenes + 1
			beats = beats + #(sc.beats or {})
			hits = hits + #(sc.hits or {}) + (sc.follow and #sc.follow.hits or 0)
			if R.over(S) then break end
		end
	end
	local over, w = R.over(S)
	return over and w or 0, S.turn, scenes, beats, hits
end

-- Caption line: the sidecar `lines` (partner/rival keyed by lore key) or nil.
function R.line(S, u, kind, other)
	local L = u.lines
	if type(L) ~= 'table' then return nil end
	if other and other.key then
		local byKey = (kind == 'partner' or kind == 'followup') and L.partner or ((kind == 'rival' or kind == 'fated') and L.rival)
		if type(byKey) == 'table' and type(byKey[other.key]) == 'table' and #byKey[other.key] > 0 then
			return S.rng:pick(byKey[other.key])
		end
	end
	local list = L[kind]
	if type(list) == 'table' and #list > 0 then return S.rng:pick(list) end
	return nil
end

-- ------------------------------------------------------------------ lore teams (who the viewer gets to watch)
-- Pool entries: {def, name, key, series, tier, groups, partners, rivals}. Teams are grown one fighter at a
-- time by how well the next one belongs: a canon partner of a member weighs most, then a shared lore group,
-- then the same series; tiers stay close so the round is a contest. One lore key per match (a roster with
-- five Narutos fields one). Deterministic for one rng seed.
local function entryKey(e) return e.key or e.def end

local function fitScore(c, team)
	local s, tierSum = 0, 0
	for _, m in ipairs(team) do
		if (m.key and has(c.partners, m.key)) or (c.key and has(m.partners, c.key)) then s = s + 6 end
		for _, g in ipairs(c.groups or {}) do if has(m.groups, g) then s = s + 3 break end end
		if c.series and c.series == m.series and not R.COLLECTIVE[c.series] then s = s + 1.5 end
		tierSum = tierSum + (m.tier or 3)
	end
	if #team > 0 then s = s - 0.6 * math.abs((c.tier or 3) - tierSum / #team) end
	return s
end
R.fitScore = fitScore

local function rivalScore(c, other)
	local s = 0
	for _, m in ipairs(other or {}) do
		if (m.key and has(c.rivals, m.key)) or (c.key and has(m.rivals, c.key)) then s = s + 4 end
	end
	return s
end

-- how much c belongs with the other side: a canon partner or group-mate of a foe should not be fielded
-- against them (series fill-up used to put heroes among their villains). A canon rival is exempt: partners
-- who are also rivals may meet.
local function foeTies(c, other)
	local s = 0
	for _, m in ipairs(other or {}) do
		local rival = (m.key and has(c.rivals, m.key)) or (c.key and has(m.rivals, c.key))
		if not rival then
			if (m.key and has(c.partners, m.key)) or (c.key and has(m.partners, c.key)) then s = s + 6 end
			for _, g in ipairs(c.groups or {}) do if has(m.groups, g) then s = s + 3 break end end
		end
	end
	return s
end

local function avgTier(team)
	local t = 0
	for _, m in ipairs(team) do t = t + (m.tier or 3) end
	return #team > 0 and t / #team or 3
end

-- one entry per lore key, in an rng-shuffled order so duplicate versions take turns
local function uniquePool(pool, rng)
	local list = {}
	for _, e in ipairs(pool or {}) do
		if type(e) == 'table' and e.def then
			e.groups, e.partners, e.rivals = e.groups or {}, e.partners or {}, e.rivals or {}
			table.insert(list, e)
		end
	end
	for i = #list, 2, -1 do
		local j = rng:int(1, i)
		list[i], list[j] = list[j], list[i]
	end
	local seen, out = {}, {}
	for _, e in ipairs(list) do
		local k = entryKey(e)
		if not seen[k] then seen[k] = true table.insert(out, e) end
	end
	return out
end

-- grow team (a list of entries) to size from pool; used: lore key -> true (shared by both teams)
local function grow(team, pool, size, rng, used, other)
	for _, m in ipairs(team) do used[entryKey(m)] = true end
	while #team < size do
		local best, bestS
		for _, c in ipairs(pool) do
			if not used[entryKey(c)] then
				local sc = fitScore(c, team) + 0.5 * rivalScore(c, other) - foeTies(c, other) + rng:next() * 1.5
				if not bestS or sc > bestS then best, bestS = c, sc end
			end
		end
		if not best then break end
		used[entryKey(best)] = true
		table.insert(team, best)
	end
	return team
end

-- Fill a side picked by hand: members stay, the rest are the best lore matches (partner, group, series).
function R.fillTeam(members, pool, size, rng, taken, other)
	rng = rng or R.rng(1)
	local used = {}
	for k in pairs(taken or {}) do used[k] = true end
	for _, m in ipairs(other or {}) do used[entryKey(m)] = true end
	local team = {}
	for _, m in ipairs(members or {}) do table.insert(team, m) end
	return grow(team, uniquePool(pool, rng), size, rng, used, other)
end

-- Two lore-matched teams for the viewer. The first is a canon set grown from a seed that has a group; the
-- second leans on canon rivals of the first when the pool has them, else on its own set.
function R.loreTeams(pool, size, rng)
	rng = rng or R.rng(1)
	size = clamp(floor(tonumber(size) or 6), 1, 6)
	local list = uniquePool(pool, rng)
	if #list == 0 then return {}, {} end
	local used = {}
	local seeds = {}
	for _, e in ipairs(list) do if #e.groups > 0 then table.insert(seeds, e) end end
	if #seeds == 0 then seeds = list end
	local a = grow({seeds[rng:int(1, #seeds)]}, list, size, rng, used)
	-- the other side's first pick: a rival of team A if there is one, else someone with a set of their own
	-- ... and close to team A in tier, so the round is a contest and not over in a minute
	local best, bestS
	local tierA = avgTier(a)
	for _, c in ipairs(list) do
		if not used[entryKey(c)] then
			local sc = rivalScore(c, a) + (#c.groups > 0 and 1 or 0) - foeTies(c, a)
				- 1.5 * math.abs((c.tier or 3) - tierA) + rng:next() * 2
			if not bestS or sc > bestS then best, bestS = c, sc end
		end
	end
	if not best then return a, {} end
	used[entryKey(best)] = true
	local b = grow({best}, list, size, rng, used, a)
	return a, b
end

-- ------------------------------------------------------------------ self-test (pure; the engine runs it too)
local function profile(t) return t end
R.FIXTURE = {
	naruto = profile({display = 'Naruto', tier = 3, persona = 'rushdown', series = 'naruto', localcoord = 320,
		lore = {key = 'naruto', groups = {'konoha', 'team 7'}, partners = {'sasuke', 'sakura'}, rivals = {'sasuke', 'pain'}},
		moves = {
			{st = 200, name = 'Jab', power = 0, hits = 1, dmg = 20, startup = 4, reach = 30},
			{st = 1000, name = 'Rasengan', power = 0, hits = 1, dmg = 0, startup = 12, reach = 50},
			{st = 1100, name = 'SPECIAL 2', power = 500, helper = true, hits = 0},
			{st = 3000, name = 'Rasen Shuriken', power = 1000, super = true, proj = true, hits = 0},
			{st = 800, name = 'KCM Mode - Start', power = 1000, super = true, helper = true},
			{st = 600, name = 'A Aire', air = true, stype = 'A', hits = 1},
		}}),
	sasuke = profile({display = 'Sasuke', tier = 3, persona = 'tactician', series = 'naruto',
		lore = {key = 'sasuke', groups = {'konoha', 'team 7'}, partners = {'naruto'}, rivals = {'naruto', 'itachi'}},
		moves = {{st = 210, name = 'Kick', hits = 1, startup = 6}, {st = 1200, name = 'Chidori', hits = 1, power = 0}}}),
	sparse = profile({display = 'Nobody'}),
}

function R.selftest()
	local fails, n = {}, 0
	local function check(name, ok) n = n + 1 if not ok then table.insert(fails, name) end end
	-- rng is deterministic and in range
	local r1, r2 = R.rng(42), R.rng(42)
	local same, inRange = true, true
	for _ = 1, 50 do
		local x, y = r1:next(), r2:next()
		if x ~= y then same = false end
		if x < 0 or x >= 1 then inRange = false end
	end
	check('rng.replay', same)
	check('rng.range', inRange)
	-- kits
	local kn = R.deriveKit(R.FIXTURE.naruto)
	check('kit.three_skills', #kn.skills == 3)
	check('kit.super_found', kn.super ~= nil and kn.super.state == 3000)
	check('kit.no_mode_moves', kn.super == nil or kn.super.state ~= 800)
	check('kit.no_air', (function() for _, s in ipairs(kn.skills) do if s.state == 600 then return false end end return true end)())
	check('kit.generic_name_replaced', (function() for _, s in ipairs(kn.skills) do if s.name == 'SPECIAL 2' then return false end end return true end)())
	check('kit.kind', R.kindOf('Rasengan') == 'pierce' and R.kindOf('Iron Sword Slash') == 'slash' and R.kindOf('Punch') == 'blunt')
	local ks = R.deriveKit(R.FIXTURE.sparse)
	check('kit.fallback', #ks.skills == 3 and ks.skills[1].state == 200 and ks.skills[1].fallback)
	check('kit.nil_profile', #R.deriveKit(nil).skills == 3)
	local kx = R.deriveKit({persona = 'warrior', clash = {skills = {
		{name = 'A', state = 201, class = 'normal', coins = 9, base = 4, coin = 4},
		{name = 'U', state = 3001, class = 'super', coins = 3, base = 6, coin = 6, power = 2000}}, resist = {pierce = 0.5}}})
	check('kit.explicit', kx.explicit and kx.skills[1].state == 201 and kx.skills[1].coins == 4 and kx.super.power == 2000)
	check('kit.explicit_resist', kx.resist.pierce == 0.5 and kx.resist.slash == 1)
	-- relations and resonance
	local na = R.newUnit({pn = 1, side = 1, prof = R.FIXTURE.naruto})
	local sa = R.newUnit({pn = 3, side = 1, prof = R.FIXTURE.sasuke})
	check('rel.partners', R.partners(na, sa))
	check('rel.rivals', R.rivals(na, sa))
	local ban = R.resonance({na, sa})
	local kinds = {}
	for _, bn in ipairs(ban) do kinds[bn.kind] = true end
	check('res.series', kinds.series)
	check('res.group', kinds.group)
	check('res.partners', kinds.partners)
	check('res.perfect', kinds.perfect and na.res.speed == 1)
	check('res.cap', math.abs(na.res.heads - R.K.resCap) < 1e-9 and na.res.pow == 0)
	local solo = R.newUnit({pn = 1, side = 1, prof = R.FIXTURE.sparse})
	check('res.solo_none', #R.resonance({solo}) == 0 and solo.res.pow == 0)
	local orig = R.newUnit({pn = 5, side = 1, prof = {series = 'original'}})
	local orig2 = R.newUnit({pn = 7, side = 1, prof = {series = 'original'}})
	check('res.collective_bucket', #R.resonance({orig, orig2}) == 0)
	-- heads follow morale and stay clamped
	local u = R.newUnit({pn = 2, side = 2, prof = R.FIXTURE.sparse})
	u.morale = 100
	check('morale.clamp_heads', R.headChance(u) <= R.K.headsMax)
	R.addMorale(u, 500)
	check('morale.clamp', u.morale == R.K.moraleMax)
	-- a fated clash: rivals clash with an extra coin and someone wins
	local S = R.newFight({R.newUnit({pn = 1, side = 1, prof = R.FIXTURE.naruto}), R.newUnit({pn = 2, side = 2, prof = R.FIXTURE.sasuke})}, 7)
	check('fight.rival_callout', #S.rivalPairs == 1)
	R.newTurn(S)
	local sc = R.step(S)
	check('scene.clash', sc and sc.kind == 'clash' and sc.fated)
	check('scene.beats', sc and #sc.beats >= 1 and #sc.beats <= R.K.maxBeats)
	check('scene.winner', sc and (sc.win == 1 or sc.win == 2) and sc.win ~= sc.lose)
	check('scene.coins_lost', sc and (sc.beats[#sc.beats].ca == 0 or sc.beats[#sc.beats].cb == 0))
	check('scene.hits', sc and #sc.hits >= 1)
	check('scene.turn_done', R.step(S) == nil)
	-- stagger at the first threshold, extra damage while staggered, recovery after the next turn
	local S2 = R.newFight({R.newUnit({pn = 1, side = 1, prof = R.FIXTURE.sparse}), R.newUnit({pn = 2, side = 2, prof = R.FIXTURE.sparse})}, 3)
	R.newTurn(S2)
	local v = S2.byPn[2]
	local notes = {}
	v.hp = floor(v.hpMax * v.th[1]) + 1
	local h = landCoin(S2, S2.byPn[1], v, v.kit.skills[1], 5, 1, 0)
	check('stagger.enter', v.stagger == S2.turn + 1)
	check('stagger.note', (function() for _, x in ipairs(h.notes) do if x.t == 'stagger' then return true end end return false end)())
	local before = v.hp
	local h2 = landCoin(S2, S2.byPn[1], v, v.kit.skills[1], 5, 1, 0)
	check('stagger.extra_damage', h2.dmg > h.dmg or before - v.hp >= h.dmg)
	R.newTurn(S2)
	check('stagger.skips_turn', not canAct(S2, v))
	R.newTurn(S2)
	check('stagger.recovers', canAct(S2, v) or v.dead)
	-- kill: morale to the killer, the round ends
	v.hp = 1
	landCoin(S2, S2.byPn[1], v, v.kit.skills[1], 5, 1, 0)
	check('kill.dead', v.dead and v.hp == 0)
	check('kill.morale', S2.byPn[1].morale >= R.K.killMorale)
	check('kill.over', select(2, R.over(S2)) == 1)
	-- a whole round always ends, with a winner
	local S3 = R.newFight({R.newUnit({pn = 1, side = 1, prof = R.FIXTURE.naruto}), R.newUnit({pn = 2, side = 2, prof = R.FIXTURE.sparse})}, 11)
	local w, turns = R.simulate(S3, 200)
	check('round.ends', (w == 1 or w == 2) and turns < 60)
	-- follow-up: a canon duo gets one
	local got = false
	for seed = 1, 40 do
		local S4 = R.newFight({R.newUnit({pn = 1, side = 1, prof = R.FIXTURE.naruto}), R.newUnit({pn = 3, side = 1, prof = R.FIXTURE.sasuke}),
			R.newUnit({pn = 2, side = 2, prof = R.FIXTURE.sparse}), R.newUnit({pn = 4, side = 2, prof = R.FIXTURE.sparse})}, seed)
		R.newTurn(S4)
		for _ = 1, 4 do
			local s = R.step(S4)
			if s and s.follow and s.follow.kind == 'followup' then got = true end
		end
		if got then break end
	end
	check('followup.canon_duo', got)
	return #fails == 0, fails, n
end

return R
