--!nocheck
-- This fork's map themes: Data/MapThemes (every theme whole), Map/MapStyle (the painter: classes,
-- relief, grain, polar ice, the thumbnail) and MapSurface painting its terrain with the active one.
require("./prelude")
local MapThemes = require("../src/shared/Data/MapThemes")
local MapStyle = require("../src/client/Map/MapStyle")
local MapSurface = require("../src/client/Map/MapSurface")

local failed = 0
local function expect(cond: any, what: string)
	if not cond then
		failed += 1
		print("FAIL: " .. what)
	end
end
local function rgb(px: number): (number, number, number)
	return px % 256, (px // 256) % 256, (px // 65536) % 256
end

-- the data: every theme in ORDER is whole, the default is free, the others are priced
expect(MapThemes.THEMES[MapThemes.DEFAULT] ~= nil, "the default theme exists")
expect(MapThemes.free(MapThemes.DEFAULT), "the default theme is free")
expect(MapThemes.valid("nope") == MapThemes.DEFAULT, "an unknown id is the default")
expect(MapThemes.valid(nil) == MapThemes.DEFAULT, "no id is the default")
local passes = {}
for _, id in MapThemes.ORDER do
	local t = MapThemes.THEMES[id]
	expect(t ~= nil and t.id == id, id .. ": listed and named after its key")
	expect(#t.ocean >= 2 and #t.land >= 2, id .. ": colour stops")
	for _, stops in { t.ocean, t.land } do
		for k = 2, #stops do
			expect(stops[k][1] > stops[k - 1][1], id .. ": stops rise")
		end
	end
	expect(t.alpha > 0 and t.alpha <= 255, id .. ": alpha")
	expect(t.robux >= 0 and (t.robux == 0) == (id == MapThemes.DEFAULT), id .. ": only the default is free")
	if t.pass ~= 0 then
		expect(passes[t.pass] == nil, id .. ": its own game pass")
		passes[t.pass] = true
	end
end

-- the painter, on a 6 x 4 map: water | shore water | sand | plains | highland | mountain
local LAND, SHORE, OCEAN = 128, 64, 32
local W, H = 6, 4
local row = { OCEAN + 10, OCEAN + SHORE, LAND + SHORE, LAND + 3, LAND + 14, LAND + 28 }
local of = buffer.create(W * H)
for y = 0, H - 1 do
	for x = 0, W - 1 do
		buffer.writeu8(of, y * W + x, row[x + 1])
	end
end
for _, id in MapThemes.ORDER do
	local theme = MapThemes.get(id)
	local out = buffer.create(W * H * 4)
	MapStyle.fill(out, of, W, H, theme, false)
	for i = 0, W * H - 1 do
		-- (but a land tile at the coast of a theme with a soft coast)
		local tb = buffer.readu8(of, i)
		local soft = theme.soft_coast > 0 and tb >= LAND and bit32.band(tb, SHORE) ~= 0
		expect(soft or buffer.readu32(out, i * 4) // 16777216 == 255, id .. ": opaque")
	end
	-- a tile's colour is its class's, give or take the relief and the grain
	local reach = MapStyle.RELIEF_CLAMP * theme.relief + theme.grain + 1
	local function near(x: number, hex: number, slack: number, what: string)
		local r, g, b = rgb(buffer.readu32(out, (2 * W + x) * 4))
		local er, eg, eb = MapThemes.rgb(hex)
		expect(
			math.abs(r - er) <= slack and math.abs(g - eg) <= slack and math.abs(b - eb) <= slack,
			string.format("%s: %s is #%06X (got %d %d %d)", id, what, hex, r, g, b)
		)
	end
	near(0, theme.ocean[#theme.ocean][2], theme.grain + 1, "open sea")
	near(1, theme.shore_water, theme.grain + 1, "shore water")
	near(2, theme.sand, reach, "sand")
	-- (flat ground, no neighbours' step: pixel() is the bare class colour)
	local pr, pg, pb = rgb(MapStyle.pixel(LAND + 3, theme))
	local r, g, b = rgb(buffer.readu32(out, (2 * W + 3) * 4))
	expect(math.abs(r - pr) <= reach and math.abs(g - pg) <= reach and math.abs(b - pb) <= reach, id .. ": plains")
	-- impassable ground is the background, untouched
	local br, bg, bb = rgb(MapStyle.pixel(LAND + 31, theme))
	local er, eg, eb = MapThemes.rgb(theme.background)
	expect(br == er and bg == eg and bb == eb, id .. ": impassable is the background")
	-- a flat theme (no relief, grain or ice) is painted from a table: every tile is its byte's colour
	if theme.relief == 0 and theme.grain == 0 then
		local same = true
		for i = 0, W * H - 1 do
			-- (the colour: a soft coast tile's alpha is its neighbours', and no tile here has land
			-- north of it, so no shadow)
			same = same and buffer.readu32(out, i * 4) % 16777216 == MapStyle.pixel(buffer.readu8(of, i), theme) % 16777216
		end
		expect(same, id .. ": flat, each tile is its byte's colour")
	end
	-- the same map twice is the same picture (the grain is a hash, not a random number)
	local again = buffer.create(W * H * 4)
	MapStyle.fill(again, of, W, H, theme, false)
	expect(buffer.tostring(again) == buffer.tostring(out), id .. ": the painting repeats")
	-- the thumbnail has a pixel for each of its own
	local th = MapStyle.thumb(of, W, H, 3, 2, theme, false)
	expect(buffer.len(th) == 3 * 2 * 4, id .. ": thumbnail size")
end

-- relief: ground higher than its west and north neighbours is lit, lower is in shade
do
	local theme = MapThemes.get("earth")
	local m = buffer.create(9)
	for i = 0, 8 do
		buffer.writeu8(m, i, LAND + 12)
	end
	buffer.writeu8(m, 4, LAND + 18) -- (a peak in the middle; its east and south neighbours fall away)
	local flat = MapStyle.pixel(LAND + 18, theme)
	local out = buffer.create(9 * 4)
	local grain = theme.grain
	MapStyle.fill(out, m, 3, 3, theme, false)
	local pr = rgb(buffer.readu32(out, 4 * 4))
	local fr = rgb(flat)
	expect(pr > fr + grain, "relief: a peak is lit")
	local low = rgb(buffer.readu32(out, 5 * 4))
	local lowflat = rgb(MapStyle.pixel(LAND + 12, theme))
	expect(low < lowflat - grain, "relief: the ground behind it is in shade")
end

-- polar ice: only where it is asked for, and whole near the pole on high ground
do
	local theme = MapThemes.get("earth")
	local Hh = 180
	local m = buffer.create(Hh)
	for i = 0, Hh - 1 do
		buffer.writeu8(m, i, LAND + 12)
	end
	local a, b = buffer.create(Hh * 4), buffer.create(Hh * 4)
	MapStyle.fill(a, m, 1, Hh, theme, true)
	MapStyle.fill(b, m, 1, Hh, theme, false)
	local sr, sg, sb = MapThemes.rgb(theme.snow)
	local r, g, bl = rgb(buffer.readu32(a, 2 * 4))
	expect(math.abs(r - sr) <= 4 and math.abs(g - sg) <= 4 and math.abs(bl - sb) <= 4, "polar: the pole is snow")
	expect(buffer.readu32(a, 90 * 4) == buffer.readu32(b, 90 * 4), "polar: the equator is not")
	expect(buffer.readu32(a, 2 * 4) ~= buffer.readu32(b, 2 * 4), "polar: off, the pole is plain ground")
	expect(MapStyle.is_polar({ id = "world" }, 2000, 1000), "polar: the World map")
	expect(MapStyle.is_polar({ id = "world@50" }, 1000, 500), "polar: the World map at half size")
	expect(not MapStyle.is_polar({ id = "europe" }, 2000, 1000), "polar: no other map")
	-- the free theme shows no polar ice (`ice` 0): the pole is the ground's own colour
	local sunny = MapThemes.get("sunny")
	local c, d = buffer.create(Hh * 4), buffer.create(Hh * 4)
	MapStyle.fill(c, m, 1, Hh, sunny, true)
	MapStyle.fill(d, m, 1, Hh, sunny, false)
	expect(buffer.tostring(c) == buffer.tostring(d), "polar: a theme with ice 0 has none")
end

-- the free look ("Crisp", the owner's pick 2026-12-04, with their changes: "fix these little grids
-- in the ocean. and give back nations outlines"): pixel-crisp, a shadow under south coasts, a light
-- hill-shade painted from tables, no ring or grid on the sea, owners outlined along the coast too.
-- The passes a theme may still use (soft coast, rings, no coast border) are checked on test themes.
local function test_theme(id: string, over: { [string]: any }): any
	local t = table.clone(MapThemes.get("sunny"))
	t.id = id
	for k, v in over do
		t[k] = v
	end
	MapThemes.THEMES[id] = t
	return t
end
do
	local sunny = MapThemes.get("sunny")
	expect(not sunny.smooth and sunny.coast_border, "sunny: crisp (owner 2026-12-04: no blur), outlined along the coast")
	expect(#sunny.rings == 0 and sunny.grid == nil, "sunny: no ring and no grid on the sea")
	expect(sunny.relief > 0 and sunny.grain == 0 and sunny.ice == 0, "sunny: a hill-shade on the lookup path")
	-- land in the top left (x 0..4, y 0..2) over open sea, the bytes as the map files make them
	local Wb, Hb = 8, 8
	local function is_land(x: number, y: number): boolean
		return x >= 0 and y >= 0 and x <= 4 and y <= 2
	end
	local m = buffer.create(Wb * Hb)
	for y = 0, Hb - 1 do
		for x = 0, Wb - 1 do
			local land = is_land(x, y)
			local shore = false
			for _, d in { { 1, 0 }, { -1, 0 }, { 0, 1 }, { 0, -1 } } do
				local xx, yy = x + d[1], y + d[2]
				if xx >= 0 and yy >= 0 and xx < Wb and yy < Hb and is_land(xx, yy) ~= land then
					shore = true
				end
			end
			local tb
			if land then
				tb = LAND + 3
			else
				local dist = math.max(x - 4, 0) + math.max(y - 2, 0)
				tb = OCEAN + math.min(31, math.ceil(dist / 2))
			end
			buffer.writeu8(m, y * Wb + x, tb + (if shore then SHORE else 0))
		end
	end
	local out = buffer.create(Wb * Hb * 4)
	MapStyle.fill(out, m, Wb, Hb, sunny, false)
	local function px(x: number, y: number): number
		return buffer.readu32(out, (y * Wb + x) * 4)
	end
	local function bare(x: number, y: number): number
		return MapStyle.pixel(buffer.readu8(m, y * Wb + x), sunny)
	end
	local function toward(c: number, hex: number, k: number): (number, number, number)
		local r, g, b = rgb(c)
		local sr, sg, sb = MapThemes.rgb(hex)
		return math.floor(r + (sr - r) * k + 0.5), math.floor(g + (sg - g) * k + 0.5), math.floor(b + (sb - b) * k + 0.5)
	end
	local function is(c: number, r: number, g: number, b: number): boolean
		local cr, cg, cb = rgb(c)
		return math.abs(cr - r) <= 1 and math.abs(cg - g) <= 1 and math.abs(cb - b) <= 1
	end
	-- the shadow: water one tile south of land, then two (sunny: none on the second); three south
	-- and east of land is the sea's
	expect(sunny.shadow_near > 0, "sunny: a shadow")
	expect(is(px(1, 3), toward(bare(1, 3), sunny.shadow, sunny.shadow_near)), "shadow: the first water south of land")
	expect(is(px(1, 4), toward(bare(1, 4), sunny.shadow, sunny.shadow_far)), "shadow: the second, its own share")
	expect(px(1, 5) == bare(1, 5), "shadow: the third, none")
	expect(px(6, 1) == bare(6, 1), "shadow: water east of land, none")
	-- the shallows: water beside land is lighter than the open sea, and one colour on the open sea
	local function luma(c: number): number
		local r, g, b = rgb(c)
		return r + g + b
	end
	expect(luma(MapStyle.pixel(OCEAN + 1, sunny)) > luma(MapStyle.pixel(OCEAN + 5, sunny)), "sunny: the shallows are lighter")
	local Ws, Hs = 200, 100
	local sea = buffer.create(Ws * Hs)
	buffer.fill(sea, 0, OCEAN + 10)
	local so = buffer.create(Ws * Hs * 4)
	MapStyle.fill(so, sea, Ws, Hs, sunny, false)
	local plain = MapStyle.pixel(OCEAN + 10, sunny)
	local one = true
	for i = 0, Ws * Hs - 1 do
		one = one and buffer.readu32(so, i * 4) == plain
	end
	expect(one, "sunny: the open sea is one colour (no grid)")
	-- crisp: every tile opaque
	local opaque = true
	for i = 0, Wb * Hb - 1 do
		opaque = opaque and buffer.readu32(out, i * 4) // 16777216 == 255
	end
	expect(opaque, "sunny: no soft coast, every tile opaque")
	-- the hill-shade: ground higher than its west and north neighbours is lit, lower is in shade
	do
		local hm = buffer.create(9)
		buffer.fill(hm, 0, LAND + 12)
		buffer.writeu8(hm, 4, LAND + 18)
		local ho = buffer.create(9 * 4)
		MapStyle.fill(ho, hm, 3, 3, sunny, false)
		expect(luma(buffer.readu32(ho, 4 * 4)) > luma(MapStyle.pixel(LAND + 18, sunny)), "sunny: a peak is lit")
		expect(luma(buffer.readu32(ho, 5 * 4)) < luma(MapStyle.pixel(LAND + 12, sunny)), "sunny: behind it, shade")
	end
	-- the lookup path paints the same picture as the general one (a map of every byte kind with
	-- steps up and down, edges included), for sunny and for a theme with a soft coast and a ring too
	local soft = test_theme("test_soft", { soft_coast = 2.6, soft_min = 0.3, rings = { { 2, 0x52A0DB } }, shadow_far = 0.22 })
	do
		local Wr, Hr = 23, 17
		local rm = buffer.create(Wr * Hr)
		for y = 0, Hr - 1 do
			for x = 0, Wr - 1 do
				local land = ((x * 7 + y * 3) % 11 < 6) and not (x > 15 and y > 10)
				local tb
				if land then
					tb = LAND + ((x * 5 + y * 9) % 32)
				else
					tb = (if (x + y) % 5 == 0 then 0 else OCEAN) + ((x + 2 * y) % 12)
				end
				if (x * 3 + y) % 4 == 0 then
					tb += SHORE
				end
				buffer.writeu8(rm, y * Wr + x, tb)
			end
		end
		for _, t in { sunny, soft } do
			local a, b = buffer.create(Wr * Hr * 4), buffer.create(Wr * Hr * 4)
			MapStyle.fill(a, rm, Wr, Hr, t, false)
			MapStyle.LOOKUP = false
			MapStyle.fill(b, rm, Wr, Hr, t, false)
			MapStyle.LOOKUP = true
			expect(buffer.tostring(a) == buffer.tostring(b), t.id .. ": the lookup path is the general path's picture")
		end
	end
	-- the soft coast (test theme): a corner about half see-through, a straight coast nearly whole
	do
		local so2 = buffer.create(Wb * Hb * 4)
		MapStyle.fill(so2, m, Wb, Hb, soft, false)
		local corner = buffer.readu32(so2, (2 * Wb + 4) * 4) // 16777216
		local edge = buffer.readu32(so2, (2 * Wb + 1) * 4) // 16777216
		expect(corner > 40 and corner < 160, "soft coast: a corner's alpha (" .. corner .. ")")
		expect(edge > 200 and edge < 255, "soft coast: a straight coast's alpha (" .. edge .. ")")
		expect(buffer.readu32(so2, (1 * Wb + 1) * 4) // 16777216 == 255, "soft coast: inland opaque")
	end
	-- the ripple ring (test theme): open sea of its magnitude in its colour
	local rr, rg, rb = MapThemes.rgb(soft.rings[1][2])
	expect(is(MapStyle.pixel(OCEAN + 2, soft), rr, rg, rb), "ring: its magnitude in its colour")
	expect(not is(MapStyle.pixel(OCEAN + 5, soft), rr, rg, rb), "ring: other sea is not")
	-- the territory: sunny outlines an owner along the coast and where two owners meet; a theme
	-- without coast_border (test) has lines only where owners meet, and its fill keeps the soft
	-- coast's alpha
	local roblox = require("./prelude");
	(getfenv() :: any).Instance = (roblox :: any).Instance;
	(getfenv() :: any).Enum = (roblox :: any).Enum;
	(getfenv() :: any).task = require("@lune/task")
	local real_warn = warn;
	(getfenv() :: any).warn = function() end -- (no EditableImage here: the surface says so)
	local own = buffer.create(Wb * Hb * 4)
	for y = 0, 2 do
		for x = 0, 4 do
			buffer.writei32(own, (y * Wb + x) * 4, if x <= 2 then 1 else 2)
		end
	end
	local state = {
		owner = own,
		flags = buffer.create(Wb * Hb),
		owners = { [1] = { color = Color3.fromRGB(230, 70, 70), tiles = 9 }, [2] = { color = Color3.fromRGB(60, 100, 220), tiles = 6 } },
		alliances = {},
		cosmetics = {},
		fallout_count = 0,
		are_allies = function()
			return false
		end,
	}
	local function painted(theme_id: string): any
		MapStyle.set_active(theme_id)
		local s = MapSurface.new(nil)
		s:set_map({ W = Wb, H = Hb, tile_bytes = m, id = "test" })
		s:bind(state)
		while s._rebuild_active do
			s:step()
		end
		return s
	end
	local sn = painted("sunny")
	expect(buffer.readu32(sn.comp, (2 * Wb + 1) * 4) == buffer.readu32(sn.pal_border, 1 * 4), "sunny: an owner's south coast is border")
	expect(buffer.readu32(sn.comp, (1 * Wb + 1) * 4) // 16777216 == 255, "sunny: inland fill opaque")
	test_theme("test_political", { coast_border = false, soft_coast = 2.6, soft_min = 0.3 })
	local s = painted("test_political")
	local function comp(x: number, y: number): number
		return buffer.readu32(s.comp, (y * Wb + x) * 4)
	end
	local tp = buffer.create(Wb * Hb * 4)
	MapStyle.fill(tp, m, Wb, Hb, MapThemes.get("test_political"), false)
	local border1 = buffer.readu32(s.pal_border, 1 * 4)
	expect(comp(1, 2) % 16777216 ~= border1 % 16777216, "no coast border: an owner's south coast is fill, not border")
	expect(comp(2, 1) == border1, "no coast border: where two owners meet is border")
	expect(comp(1, 2) // 16777216 == buffer.readu32(tp, (2 * Wb + 1) * 4) // 16777216, "no coast border: the fill keeps the soft coast's alpha")
	expect(comp(1, 1) // 16777216 == 255, "no coast border: inland fill opaque")
	s:set_hover(1)
	while s:repaint_pending() > 0 do
		s:step()
	end
	local border1_hi = buffer.readu32(s.pal_border_hi, 1 * 4)
	expect(comp(2, 1) == border1_hi, "no coast border: hovered, the border is the highlight's")
	expect(comp(1, 2) % 16777216 ~= border1_hi % 16777216, "no coast border: hovered, a coast tile (water diagonals) is no border")
	local a = painted("atlas")
	expect(buffer.readu32(a.comp, (2 * Wb + 1) * 4) == buffer.readu32(a.pal_border, 1 * 4), "atlas: the coast is border (upstream)")
	expect(not MapSurface.SMOOTH == not MapThemes.get("atlas").smooth, "look: smooth follows the theme");
	(getfenv() :: any).warn = real_warn
	MapThemes.THEMES.test_soft = nil
	MapThemes.THEMES.test_political = nil
	MapStyle.set_active(MapThemes.DEFAULT)
end

-- the active theme: an unknown id is the default; the surface takes its territory look
MapStyle.set_active("night")
expect(MapStyle.active_id() == "night" and MapStyle.active().id == "night", "active: set")
MapSurface.apply_look(MapStyle.active())
expect(MapSurface.TERRITORY_ALPHA == MapThemes.get("night").alpha, "look: alpha")
expect(MapSurface.BORDER_DARKEN == MapThemes.get("night").border_darken, "look: border")
-- (a dark theme's border is lighter than the owner's colour, and never past white)
local r, g, b = MapSurface.darken(0.2, 0.4, 0.8, MapThemes.get("night").border_darken)
expect(r > 0.2 and g > 0.4 and b > 0.8 and b <= 1.0, "look: a negative darken lightens")
r, g, b = MapSurface.darken(0.9, 0.9, 0.9, -0.5)
expect(r <= 1.0 and g <= 1.0 and b <= 1.0, "look: lightening stops at white")
MapStyle.set_active("no such theme")
expect(MapStyle.active_id() == MapThemes.DEFAULT, "active: an unknown id is the default")

if failed > 0 then
	error(failed .. " map style check(s) failed")
end
print("map_style: ok")
