--[[ Woo Force Next - Clash Watch presentation layer (engine drawing only, no rules).

Letterbox bars, banners, power numbers, coin pips, damage call-outs, the turn strip and the team HUD
(up to 6 fighters a side). Everything is drawn in a 1280x720 overlay space; the fight area inside it follows the
fight screen's aspect (4:3 is pillarboxed at x 160..1120, 16:9 fills it). Side-effect free at load: the
engine's module loader requires it once, woo_clash.lua requires it under the same name.
]]

local V = {}
local floor, min, max = math.floor, math.min, math.max
local function clamp(v, a, b) return v < a and a or (v > b and b or v) end

V.COL = {
	[1] = {110, 190, 255}, [2] = {255, 140, 110}, gold = {255, 214, 90}, white = {255, 255, 255},
	red = {255, 70, 60}, crimson = {230, 30, 60}, grey = {150, 150, 160}, green = {120, 255, 150},
	violet = {200, 120, 255}, dark = {10, 10, 16}, cyan = {90, 230, 255},
}

-- ------------------------------------------------------------------ fonts and geometry
local fonts = {}
local function fontFile()
	for _, f in ipairs({'impact.def', 'Open_Sans.def', 'f-6x9.def'}) do
		if fileExists and fileExists('font/' .. f) then return f end
	end
	return 'f-6x9.def'
end
local function font(size)
	if not fonts[size] then fonts[size] = fontNew(V.fontName or fontFile(), size) end
	return fonts[size]
end
function V.init()
	V.fontName = V.fontName or fontFile()
end
-- every size the overlay draws, loaded once up front (a first fontNew mid-scene costs a frame or more)
V.SIZES = {12, 14, 15, 16, 18, 20, 26, 30, 32, 34, 36, 40, 46, 56, 64}
function V.prewarm()
	for _, sz in ipairs(V.SIZES) do font(sz) end
	V.warmI = 1
end
-- A glyph's first draw at a size is rasterized on the spot, and a K.O. call-out (size 56) first drawn
-- mid-round cost a 40-120 ms hitch. Draw every glyph the overlay uses once per size, one size per tick
-- during the opening, nearly transparent and under the bottom letterbox (drawn right after it), on screen so
-- the engine cannot cull it.
local GLYPHS = "ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789 +-.,:;!?'&>/()%"
local function warmGlyphs()
	local i = V.warmI
	if not i or i > #V.SIZES then return end
	V.text('warm', V.SIZES[i], GLYPHS, 640, 716, V.COL.white, 1, 1, 0)
	V.warmI = i + 1
end

-- G: overlay geometry for this tick. k = overlay units per stage screen unit (follows the camera zoom).
local G = {k = 2, offX = 160, areaW = 960, W = 461, H = 346}
V.G = G
V.zoom = {z = 1, px = 0, py = 0, tz = 1, tpx = 0, tpy = 0}
V.ZOOM_EASE = 0.12 -- keep in step with lag/endlag 0.88 of the zoom in data/woo_brain.zss
function V.geom()
	local sw, sh, cz = screenWidth(), screenHeight(), cameraZoom()
	if not sw or sw <= 0 or not sh or sh <= 0 then return G end
	if not cz or cz <= 0 then cz = 1 end
	G.areaW = 720 * sw / sh
	G.offX = (1280 - G.areaW) / 2
	G.W, G.H = sw / cz, sh / cz
	G.k = 720 / G.H
	-- mirror of the Zoom controller's lag and endlag (0.88: 12% of the way each tick), so call-outs stay on the
	-- fighters while the camera eases in, out and along
	local Z = V.zoom
	Z.z = Z.z + (Z.tz - Z.z) * V.ZOOM_EASE
	Z.px = Z.px + (Z.tpx - Z.px) * V.ZOOM_EASE
	Z.py = Z.py + (Z.tpy - Z.py) * V.ZOOM_EASE
	return G
end
-- stage screen position (screenPosX/Y units) -> overlay position. x zooms about the screen centre, y about
-- the ground line (Z.ay, the fighters' feet), as the engine's Zoom controller does.
function V.at(sx, sy)
	local Z = V.zoom
	local cx, ay = G.W / 2, Z.ay or G.H / 2
	local x = cx + (sx - cx - Z.px) * Z.z
	local y = ay + (sy - ay - Z.py) * Z.z
	return G.offX + x * G.k, y * G.k
end
-- horizontal position inside the fight area, 0 = left edge .. 1 = right edge
function V.ax(f) return G.offX + f * G.areaW end

-- ------------------------------------------------------------------ primitives (cached engine objects)
local texts, rects = {}, {}
function V.text(key, size, str, x, y, col, alpha, scale, align)
	local t = texts[key]
	if not t then
		t = {ts = textImgNew(), size = -1}
		textImgSetLocalcoord(t.ts, 1280, 720)
		texts[key] = t
	end
	if t.size ~= size then textImgSetFont(t.ts, font(size)) t.size = size end
	textImgSetText(t.ts, str)
	textImgSetPos(t.ts, x, y)
	textImgSetColor(t.ts, col[1], col[2], col[3], floor(clamp(alpha or 255, 0, 255)))
	textImgSetScale(t.ts, scale or 1, scale or 1)
	textImgSetAlign(t.ts, align or 0)
	textImgDraw(t.ts)
end
function V.rect(key, x1, y1, x2, y2, col, alpha)
	local r = rects[key]
	if not r then
		r = rectNew()
		rectSetLocalcoord(r, 1280, 720)
		rects[key] = r
	end
	local a = floor(clamp(alpha or 255, 0, 255))
	rectSetWindow(r, x1, y1, x2, y2)
	rectSetColor(r, col[1], col[2], col[3])
	rectSetAlpha(r, a, 255 - a)
	rectDraw(r)
end
-- text with a dark drop shadow, the look of every call-out
function V.shadow(key, size, str, x, y, col, alpha, scale, align)
	local s = (scale or 1) * size / 30
	V.text(key .. '#s', size, str, x + 3 * s, y + 3 * s, V.COL.dark, (alpha or 255) * 0.8, scale, align)
	V.text(key, size, str, x, y, col, alpha, scale, align)
end

-- ------------------------------------------------------------------ animated call-outs
-- V.pop{text, x, y, col, size, dur, rise, scale0, align, sx, sy}: sx/sy anchor the call-out to a stage point
-- (track: optional function returning a fresh sx, sy every frame)
local pops = {}
V.pops = pops
function V.pop(p)
	p.t0 = V.now
	p.dur = p.dur or 45
	p.size = p.size or 34
	p.col = p.col or V.COL.white
	p.rise = p.rise or 30
	p.scale0 = p.scale0 or 1.8
	-- clear = true: this call-out replaces any still showing on the same spot (a K.O. over a STAGGER +)
	if p.clear and p.sx then
		for i = #pops, 1, -1 do
			local q = pops[i]
			if q.sx and math.abs(q.sx - p.sx) < 60 and math.abs((q.sy or 0) - (p.sy or 0)) < 60 then table.remove(pops, i) end
		end
	end
	table.insert(pops, p)
	if #pops > 24 then table.remove(pops, 1) end
end
-- Call-outs that land on the same spot (a STAGGER over a "STAGGERED - no action" caption, two numbers on
-- one fighter) stack instead of printing over each other: a newer pop whose box meets an older one's is
-- lifted above it, easing there so it never jumps.
local function popBox(p, x, y, sc)
	local w = #p.text * p.size * 0.52 * sc
	local h = p.size * 0.95 * sc
	local al = p.align or 0
	local x1 = al == 0 and x - w / 2 or (al > 0 and x or x - w)
	return x1, y - h, x1 + w, y
end
local placed = {}
local function drawPops()
	local i, n = 1, 0
	while i <= #pops do
		local p = pops[i]
		local age = V.now - p.t0
		if age > p.dur or age < 0 then
			table.remove(pops, i)
		else
			local x, y = p.x, p.y
			if p.track then
				-- anchored to a fighter that may be walking: follow it, keep the last place if it is gone
				local ok, tx, ty = pcall(p.track)
				if ok and tx then p.sx, p.sy = tx, ty end
			end
			if p.sx then x, y = V.at(p.sx, p.sy) end
			local sc = 1 + (p.scale0 - 1) * max(0, 1 - age / 6)
			y = y - p.rise * age / p.dur
			local x1, y1, x2, y2 = popBox(p, x, y, 1)
			local want = 0
			for pass = 1, 3 do
				local moved = false
				for j = 1, n do
					local b = placed[j]
					if x1 < b[3] and x2 > b[1] and y1 - want < b[4] and y2 - want > b[2] then
						want = want + (y2 - want - b[2]) + 2
						moved = true
					end
				end
				if not moved then break end
			end
			p.lift = (p.lift or want) + (want - (p.lift or want)) * 0.35
			y = y - p.lift
			n = n + 1
			placed[n] = {x1, y1 - p.lift, x2, y2 - p.lift}
			local a = 255 * min(1, age / 3) * min(1, (p.dur - age) / 10)
			V.shadow('pop' .. i, p.size, p.text, x, y, p.col, a, sc, p.align or 0)
			i = i + 1
		end
	end
	for j = n + 1, #placed do placed[j] = nil end
end

-- ------------------------------------------------------------------ scene furniture
V.lb = {cur = 0, want = 0}
V.cap = {}          -- bottom-bar captions per side: {text, sub, col, until}
V.coins = {}        -- per side: {n, left, flash = {i = tick}, x}
V.power = {}        -- per side: {val, win, t0, rolling}
V.banner = nil      -- {head, title, col, t0, dur, sub}
V.turn = nil        -- {text, strip, t0, dur}
V.plates = {}       -- per pn: {name, side, morale, res, status, alive, hp, hpMax, th, speed, acted, focus}
V.flashT, V.flashCol = -99, V.COL.white

function V.showBanner(head, title, col, dur, sub)
	V.banner = {head = head, title = title, col = col or V.COL.gold, t0 = V.now, dur = dur or 70, sub = sub}
end

local function drawLetterbox()
	local L = V.lb
	L.cur = L.cur + (L.want - L.cur) * 0.22
	if L.cur < 0.01 then return end
	local top, bot = floor(34 * L.cur), floor(92 * L.cur)
	V.rect('lbT', 0, 0, 1280, top, V.COL.dark, 255)
	V.rect('lbB', 0, 720 - bot, 1280, 720, V.COL.dark, 255)
	V.rect('lbBl', 0, 720 - bot, 1280, 720 - bot + 2, V.COL.gold, 110 * L.cur)
end

local function drawCaptions()
	if V.lb.cur < 0.35 then return end
	for side = 1, 2 do
		local c = V.cap[side]
		if c and V.now < c.untilT then
			local a = 255 * min(1, (c.untilT - V.now) / 12) * clamp((V.lb.cur - 0.35) / 0.4, 0, 1)
			local x = side == 1 and V.ax(0.04) or V.ax(0.96)
			local al = side == 1 and 1 or -1
			V.shadow('capT' .. side, 30, c.text, x, 672, c.col, a, 1, al)
			if c.sub then V.text('capS' .. side, 18, c.sub, x, 696, V.COL.grey, a, 1, al) end
		end
	end
	-- coin pips beside the skill names
	for side = 1, 2 do
		local C = V.coins[side]
		if C and V.now < (C.untilT or 0) then
			for i = 1, C.n do
				local alive = i <= C.left
				local fl = C.flash and C.flash[i] and V.now - C.flash[i] < 10
				local x = side == 1 and (V.ax(0.04) + (i - 1) * 22) or (V.ax(0.96) - i * 22)
				local col = alive and (fl and V.COL.white or V.COL.gold) or {70, 60, 40}
				V.rect('coin' .. side .. '_' .. i, x, 620, x + 16, 636, col, alive and 255 or 170)
				if C.broke == i and V.now - (C.brokeT or 0) < 14 then
					local d = (V.now - C.brokeT) * 2
					V.rect('coinB' .. side, x - d, 628 - d, x + 16 + d, 628 + d, V.COL.red, 200 - d * 6)
				end
			end
		end
	end
end

local function drawPower()
	for side = 1, 2 do
		local P = V.power[side]
		if P and V.now < P.untilT then
			local age = V.now - P.t0
			local x = side == 1 and V.ax(0.30) or V.ax(0.70)
			local txt = P.rolling and tostring(P.roll or 0) or tostring(P.val)
			local col = P.win == true and V.COL.gold or (P.win == false and V.COL.grey or V.COL[side])
			local sc = P.rolling and 1 or (1 + 0.7 * max(0, 1 - age / 5))
			local a = 255 * min(1, (P.untilT - V.now) / 8)
			V.shadow('pow' .. side, 64, txt, x, 300, col, a, sc, 0)
		end
	end
end

local function drawBanner()
	local B = V.banner
	if not B then return end
	local age = V.now - B.t0
	-- the power numbers share this band: once they appear the banner clears out of their way
	local P1, P2 = V.power[1], V.power[2]
	if ((P1 and V.now < P1.untilT) or (P2 and V.now < P2.untilT)) and B.dur > age + 6 then B.dur = age + 6 end
	if age > B.dur then V.banner = nil return end
	local inT = clamp(age / 8, 0, 1)
	local a = 255 * inT * min(1, (B.dur - age) / 12)
	local band = 46 + 36 * inT
	V.rect('banBand', 0, 250 - band / 2, 1280, 250 + band / 2 + (B.sub and 22 or 0), V.COL.dark, 170 * inT * min(1, (B.dur - age) / 12))
	V.rect('banEdge1', V.ax(0.5) - 520 * inT, 250 - band / 2, V.ax(0.5) + 520 * inT, 250 - band / 2 + 3, B.col, a)
	V.rect('banEdge2', V.ax(0.5) - 520 * inT, 250 + band / 2 + (B.sub and 22 or 0) - 3, V.ax(0.5) + 520 * inT, 250 + band / 2 + (B.sub and 22 or 0), B.col, a)
	local slide = (1 - inT) * 120
	if B.head then V.text('banHead', 20, B.head, V.ax(0.5) - slide, 228, V.COL.white, a * 0.85, 1, 0) end
	V.shadow('banTitle', 56, B.title, V.ax(0.5) + slide, 274, B.col, a, 1 + 0.25 * (1 - inT), 0)
	if B.sub then V.text('banSub', 20, B.sub, V.ax(0.5), 300, V.COL.white, a * 0.9, 1, 0) end
end

local function drawTurn()
	local T = V.turn
	if not T then return end
	local age = V.now - T.t0
	if age > T.dur then V.turn = nil return end
	local a = 255 * min(1, age / 6) * min(1, (T.dur - age) / 10)
	V.shadow('turnT', 40, T.text, V.ax(0.5), 150, V.COL.white, a, 1, 0)
	if T.strip then V.text('turnS', 20, T.strip, V.ax(0.5), 178, V.COL.gold, a, 1, 0) end
	if T.note then V.shadow('turnN', 26, T.note, V.ax(0.5), 210, T.noteCol or V.COL.red, a, 1, 0) end
end

-- The team HUD: the engine's bars are hidden while the director owns the fight, so this is the only life
-- display. One row per fighter, up to 6 a side, side 1 top-left, side 2 top-right (mirrored): speed die,
-- name, life bar with the stagger thresholds marked, and the state (STAGGER, PANIC, K.O.) or morale.
V.HUD = {top = 10, row = 23, w = 410, nameW = 168, barW = 150}
local function drawHud()
	local H = V.HUD
	local bySide = {[1] = {}, [2] = {}}
	for pn = 1, 12 do
		local P = V.plates[pn]
		if P and bySide[P.side] then table.insert(bySide[P.side], P) end
	end
	for side = 1, 2 do
		local list = bySide[side]
		if #list > 0 then
			local dir = side == 1 and 1 or -1
			local x0 = side == 1 and V.ax(0.008) or V.ax(0.992)
			local al = side == 1 and 1 or -1
			local function X(off) return x0 + dir * off end
			local function box(key, o1, y1, o2, y2, col, a)
				local a1, a2 = X(o1), X(o2)
				V.rect(key, min(a1, a2), y1, max(a1, a2), y2, col, a)
			end
			local bottom = H.top + #list * H.row + 4
			box('hudBg' .. side, 0, H.top - 4, H.w, bottom, V.COL.dark, 150)
			box('hudEdge' .. side, 0, bottom - 2, H.w, bottom, V.COL[side], 200)
			for i, P in ipairs(list) do
				local y = H.top + (i - 1) * H.row
				local key = 'hud' .. side .. '_' .. i
				local down = not P.alive
				local frac = (P.hpMax and P.hpMax > 0) and clamp((P.hp or 0) / P.hpMax, 0, 1) or (down and 0 or 1)
				P.ghost = P.ghost and max(frac, P.ghost - 0.012) or frac
				if P.ghost < frac then P.ghost = frac end
				if P.focus and not down then box(key .. 'f', 0, y - 2, H.w, y + H.row - 3, V.COL.gold, 60) box(key .. 'fe', 0, y - 2, 4, y + H.row - 3, V.COL.gold, 255) end
				-- speed die for this turn
				if P.speed and not down then
					box(key .. 'd', 8, y + 1, 28, y + 19, P.acted and {60, 60, 70} or V.COL[side], P.acted and 200 or 235)
					V.text(key .. 'dt', 15, tostring(P.speed), X(18), y + 16, V.COL.dark, 255, 1, 0)
				end
				local ncol = down and V.COL.grey or V.COL.white
				-- a name longer than the column would run into the life bar: cut it at the column width
				local nm, fit = P.name, math.floor((H.nameW - 6) / 9)
				if #nm > fit then nm = (nm:sub(1, fit - 1):gsub('%s+$', '')) .. '.' end
				V.text(key .. 'ns', 16, nm, X(36) + 2, y + 18, V.COL.dark, down and 90 or 200, 1, al)
				V.text(key .. 'n', 16, nm, X(36), y + 16, ncol, down and 140 or 245, 1, al)
				if down then box(key .. 'x', 34, y + 10, 34 + min(H.nameW - 4, 9 * #nm), y + 12, V.COL.crimson, 220) end
				-- life bar
				local b0, bw = 36 + H.nameW, H.barW
				box(key .. 'bb', b0 - 1, y + 5, b0 + bw + 1, y + 15, {0, 0, 0}, 220)
				if not down then
					box(key .. 'bg', b0, y + 6, b0 + bw * P.ghost, y + 14, V.COL.white, 170)
					local col = frac < 0.25 and V.COL.red or V.COL[side]
					box(key .. 'bf', b0, y + 6, b0 + bw * frac, y + 14, col, 255)
					for k, t in ipairs(P.th or {}) do
						local tx = b0 + bw * t
						box(key .. 't' .. k, tx - 1, y + 4, tx + 1, y + 16, t > frac and V.COL.violet or {120, 90, 170}, 255)
					end
				end
				-- state, else morale
				local st, scol = P.status, V.COL.red
				if down then st, scol = 'K.O.', V.COL.crimson
				elseif st == 'STAGGER' then scol = V.COL.violet end
				if not st then
					local m = floor(P.morale or 0)
					st = (m >= 0 and '+' or '') .. m
					scol = m >= 15 and V.COL.gold or (m <= -15 and V.COL.red or V.COL.grey)
				end
				V.text(key .. 's', 15, st, X(b0 + bw + 10), y + 16, scol, 245, 1, al)
			end
		end
	end
end

local function drawFlash()
	local age = V.now - V.flashT
	-- age < 0 is a flash stamped on an earlier round's clock (V.now restarts each round): never draw it,
	-- its alpha would be far past 255 and cover the screen
	if age >= 0 and age < 7 then V.rect('flash', 0, 0, 1280, 720, V.flashCol, 110 * (1 - age / 7)) end
end

-- The menu card for the CLASH WATCH entry when the motif's menu items are pictures (glyph fonts): the entry
-- shows the WATCH picture (see woo_clash.lua) and this card sits on the WATCH tile. Tile rectangle measured
-- on this pack's Jump Force motif (1280x720 space); on another picture motif it still reads as a card.
V.menuTile = {x1 = 30, y1 = 500, x2 = 257, y2 = 595}
V.CARD = {
	auto = {'6 VS 6  -  lore teams picked for you', 'canon sets  -  follow-ups  -  rivals'},
	pick = {'PICK YOUR TEAMS  -  up to 6 a side', 'then set matchups, lineup and pairs'},
}
function V.menuCard(now, variant)
	V.init()
	local T = V.menuTile
	local cx = (T.x1 + T.x2) / 2
	local pulse = 0.8 + 0.2 * math.sin((now or 0) / 9)
	local lines = V.CARD[variant or 'auto'] or V.CARD.auto
	V.rect('mcFill', T.x1, T.y1, T.x2, T.y2, V.COL.dark, 215)
	V.rect('mcTop', T.x1, T.y1, T.x2, T.y1 + 3, V.COL.gold, 255)
	V.rect('mcBot', T.x1, T.y2 - 3, T.x2, T.y2, V.COL.gold, 255)
	V.rect('mcL', T.x1, T.y1, T.x1 + 3, T.y2, V.COL.gold, 255)
	V.rect('mcR', T.x2 - 3, T.y1, T.x2, T.y2, V.COL.gold, 255)
	V.shadow('mcTitle', 36, 'CLASH WATCH', cx, T.y1 + 48, V.COL.gold, 255 * pulse, 1, 0)
	V.text('mcSub1', 15, lines[1], cx, T.y1 + 70, V.COL.white, 235, 1, 0)
	V.text('mcSub2', 15, lines[2], cx, T.y1 + 87, V.COL.white, 235, 1, 0)
end

-- CLASH WATCH PICK's setup screen (the model and its rows live in the rules: R.setupScreen)
function V.setupDraw(st, R, now)
	local C = V.COL
	V.rect('suBg', 0, 0, 1280, 720, C.dark, 255)
	V.rect('suTop', 200, 64, 1080, 67, C.gold, 255)
	V.shadow('suTitle', 46, 'CLASH WATCH SETUP', 640, 54, C.gold, 255, 1, 0)
	local function roster(side)
		local s = table.concat(st.names[side], '  /  ')
		if #s > 96 then s = s:sub(1, 95) .. '.' end
		return s ~= '' and s or '-'
	end
	V.text('suS1', 18, roster(1), 640, 98, C[1], 255, 1, 0)
	V.text('suVs', 16, 'VS', 640, 120, C.white, 200, 1, 0)
	V.text('suS2', 18, roster(2), 640, 142, C[2], 255, 1, 0)
	-- six pairs and the BATTLE row still clear the hint line (y 648)
	local y0, step = 200, math.min(40, math.floor(360 / math.max(1, #st.rows - 1)))
	local pairsShown, gap = false, 0
	for i, row in ipairs(st.rows) do
		if row.id == 'pair' and not pairsShown then gap = 30 end
		local y = y0 + (i - 1) * step + gap + (row.id == 'start' and 18 or 0)
		local on = i == st.cur
		local label, value = R.setupText(st, row)
		if on then
			local pulse = 0.75 + 0.25 * math.sin(now / 8)
			V.rect('suCur', 240, y - 30, 1040, y + 8, C.gold, floor(70 * pulse))
			V.rect('suCurL', 240, y - 30, 244, y + 8, C.gold, 255)
		end
		local col = on and C.gold or C.white
		if row.id == 'pair' then
			if not pairsShown then
				V.text('suPairs', 16, 'WHO FACES WHO', 640, y - 36, C.grey, 230, 1, 0)
				pairsShown = true
			end
			V.text('suPL' .. i, 26, label, 600, y, C[1], 255, 1, -1)
			V.text('suPV' .. i, 16, 'VS', 640, y - 4, C.white, 200, 1, 0)
			V.text('suPR' .. i, 26, (on and '< ' or '') .. value .. (on and ' >' or ''), 680, y, on and C.gold or C[2], 255, 1, 1)
		elseif row.id == 'start' then
			V.shadow('suStart', 36, 'START', 640, y + 4, on and C.gold or C.white, 255, 1, 0)
		else
			V.text('suL' .. i, 26, label, 280, y, col, 255, 1, 1)
			V.text('suV' .. i, 26, (on and '<  ' or '') .. value .. (on and '  >' or ''), 1000, y, col, 255, 1, -1)
		end
	end
	local _, _, hint = R.setupText(st, st.rows[st.cur])
	if st.rows[st.cur].id == 'pair' then hint = 'fighters left without a pair mix it up' end
	if hint then V.text('suHint', 18, hint, 640, 648, C.cyan, 235, 1, 0) end
	V.text('suKeys', 15, 'UP / DOWN  choose     LEFT / RIGHT  change     CONFIRM  on START     BACK  start as set', 640, 690, C.grey, 220, 1, 0)
end

function V.draw(now)
	V.now = now
	warmGlyphs()
	drawLetterbox()
	drawHud()
	drawTurn()
	drawCaptions()
	drawPower()
	drawPops()
	drawBanner()
	drawFlash()
end

function V.reset()
	for k in pairs(V.cap) do V.cap[k] = nil end
	for k in pairs(V.coins) do V.coins[k] = nil end
	for k in pairs(V.power) do V.power[k] = nil end
	for k in pairs(V.plates) do V.plates[k] = nil end
	for i = #pops, 1, -1 do pops[i] = nil end
	V.banner, V.turn, V.lb.want, V.lb.cur = nil, nil, 0, 0
	V.flashT = -99
	V.zoom.z, V.zoom.tz, V.zoom.px, V.zoom.py, V.zoom.tpx, V.zoom.tpy = 1, 1, 0, 0, 0, 0
end

return V
