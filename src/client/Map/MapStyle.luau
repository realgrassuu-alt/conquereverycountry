--!native
--!nonstrict
-- The terrain painter of this fork's map looks (Data/MapThemes): what MapSurface.terrain_pixel is to
-- upstream's one look. A theme gives colour stops per terrain class; on top of them
--   relief     a light from the north-west on the magnitude field: a tile higher than its west and
--              north neighbours is lit, a lower one is in shade (mountain ranges get an edge);
--   grain      a small, fixed brightness step per tile (a hash of x, y), so a zoomed-in tile is not
--              a flat square;
--   polar ice  on the World map (equirectangular) the ground past POLAR_FROM degrees turns to the
--              theme's snow: all of it on high ground, POLAR_PLAINS of it on the plains (times the
--              theme's `ice`: the free theme has none, as upstream);
--   rings      ripple lines round the coasts: open sea of a theme's ring magnitudes in their colour;
--   shadow     water with land one or two tiles north of it is mixed toward the theme's shadow (the
--              land looks lifted off the sea);
--   soft coast a land tile at the coast gets an alpha by how many of its 8 neighbours are land (a
--              corner of a pixel stair: about half), so the backdrop (the theme's background, the
--              sea's colour) shows through and the upscaled coast is smooth (MapSurface keeps the
--              alpha under an owner's fill).
-- A theme without grain or polar ice (the free one) is painted from tables by tile byte: the
-- shadow looks only at water near land, and the relief at land, where it reads the west and north
-- neighbours' bytes and takes its colour from a table by (byte, step). A phone paints the World map
-- at boot in about twice the time of a plain lookup (upstream's terrain_pixel did more a tile).
-- (The sea grid of 2026-12-03 is gone: the owner, 2026-12-04, "fix these little grids in the ocean".)
-- tools/maps/style_preview.py paints the same thing offline (the owner picked the looks from its
-- sheet): change both together.
--
--   MapStyle.active() -> theme            the theme this client shows (set_active(id))
--   MapStyle.fill(terrain, of, W, H, theme, polar, yield?)   RGBA8 per tile into `terrain`
--   MapStyle.thumb(of, W, H, tw, th, theme, polar) -> buffer  a small picture of the map (the
--                                                             Map Themes window's cards)
-- (Lune tests load this file with the shared modules from the repo.)
local IS_ROBLOX = (game :: any) ~= nil
local MapThemes: any = if IS_ROBLOX
	then require(game:GetService("ReplicatedStorage"):WaitForChild("Airfront"):WaitForChild("Data").MapThemes) :: any
	else (require :: any)("../../shared/Data/MapThemes")

local band, bxor = bit32.band, bit32.bxor
local readu8, writeu32 = buffer.readu8, buffer.writeu32
local floor, clamp, abs = math.floor, math.clamp, math.abs

local MapStyle = {}

--- Degrees of latitude where the polar ice starts, and over how many it becomes whole.
MapStyle.POLAR_FROM = 58.0
MapStyle.POLAR_OVER = 9.0
--- The share of the ice the plains get (tundra shows through).
MapStyle.POLAR_PLAINS = 0.45
--- The relief's reach: the summed height step it reads is held to +- this.
MapStyle.RELIEF_CLAMP = 6
--- Rows painted between two yields of fill() (a phone has no native code: 48 rows of the World map
--- are 96,000 tiles).
MapStyle.ROWS_PER_SLICE = 48
--- Water this close to land (magnitude) is looked at for the shadow (land two tiles north is a
--- magnitude of 1 at full size, 2 on a map built at half size, "world@50").
MapStyle.SHADOW_MAG = 2
--- Paint a theme without grain or polar ice from tables (false: the general path, tile by tile;
--- the tests compare the two).
MapStyle.LOOKUP = true

local _active: string = MapThemes.DEFAULT

--- The theme this client shows.
function MapStyle.active(): any
	return MapThemes.get(_active)
end

function MapStyle.active_id(): string
	return _active
end

--- Sets the theme this client shows (an unknown id: the default). Painting is the caller's
--- (MapView.set_theme -> MapSurface.restyle).
function MapStyle.set_active(id: any)
	_active = MapThemes.valid(id)
end

--- True for the World map (the only one that runs from pole to pole: the polar ice reads its rows as
--- latitude), at any size ("world@50": Core/WorldMap.split_id). A map without an id: one twice as
--- wide as it is high (the legacy Earth).
function MapStyle.is_polar(map: any, W: number, H: number): boolean
	if type(map) == "table" and type(map.id) == "string" and map.id ~= "" then
		return map.id == "world" or string.sub(map.id, 1, 6) == "world@"
	end
	return W == 2 * H and W >= 1000
end

-- ---------------------------------------------------------------------------------------------
-- Painters (a theme's stops as lookup tables), one per theme
-- ---------------------------------------------------------------------------------------------

local function ramp(stops: { any }, n: number): ({ number }, { number }, { number })
	local rs, gs, bs = table.create(n + 1, 0), table.create(n + 1, 0), table.create(n + 1, 0)
	for i = 0, n do
		local r, g, b
		local first, last = stops[1], stops[#stops]
		if i <= first[1] then
			r, g, b = MapThemes.rgb(first[2])
		elseif i >= last[1] then
			r, g, b = MapThemes.rgb(last[2])
		else
			for k = 1, #stops - 1 do
				local a, c = stops[k], stops[k + 1]
				if i >= a[1] and i <= c[1] then
					local t = if c[1] == a[1] then 0 else (i - a[1]) / (c[1] - a[1])
					local ar, ag, ab = MapThemes.rgb(a[2])
					local cr, cg, cb = MapThemes.rgb(c[2])
					r, g, b = ar + (cr - ar) * t, ag + (cg - ag) * t, ab + (cb - ab) * t
					break
				end
			end
		end
		rs[i + 1], gs[i + 1], bs[i + 1] = r, g, b
	end
	return rs, gs, bs
end

local _painters: { [string]: any } = {}

local function painter(theme: any): any
	local p = _painters[theme.id]
	if p ~= nil then
		return p
	end
	p = {}
	p.lr, p.lg, p.lb = ramp(theme.land, 30)
	p.sr, p.sg, p.sb = ramp(theme.ocean, 31)
	p.shore = { MapThemes.rgb(theme.shore_water) }
	p.lake = { MapThemes.rgb(theme.lake) }
	p.sand = { MapThemes.rgb(theme.sand) }
	p.snow = { MapThemes.rgb(theme.snow) }
	p.bg = { MapThemes.rgb(theme.background) }
	p.relief = theme.relief
	p.grain = theme.grain
	p.ice = if type(theme.ice) == "number" then theme.ice else 1
	-- ripple rings: the colour of open sea by magnitude (nil: the ramp's)
	p.ring = {}
	for _, r in theme.rings or {} do
		p.ring[r[1] + 1] = { MapThemes.rgb(r[2]) }
	end
	-- the shadow on the water south of land
	local near = tonumber(theme.shadow_near) or 0
	local far = tonumber(theme.shadow_far) or 0
	p.shadow = if near > 0 or far > 0 then { MapThemes.rgb(theme.shadow or 0) } else nil
	p.shadow_near, p.shadow_far = near, far
	-- the soft coast: a coast tile's alpha by its land neighbours (n of 8 -> soft[n + 1])
	local k = tonumber(theme.soft_coast) or 0
	if k > 0 then
		local lo = clamp(tonumber(theme.soft_min) or 0.5, 0, 1)
		p.soft = table.create(9, 255)
		for n = 0, 8 do
			p.soft[n + 1] = floor(clamp(0.5 + ((n + 1) / 9 - 0.5) * k, lo, 1) * 255 + 0.5)
		end
	end
	-- which tile bytes the coast pass looks at: 1 water near land (the shadow), 2 land at the
	-- coast (the soft coast), 0 none
	local look = table.create(256, 0)
	local any = false
	for tb = 0, 255 do
		if tb < 128 then
			if p.shadow ~= nil and band(tb, 31) <= MapStyle.SHADOW_MAG then
				look[tb + 1] = 1
				any = true
			end
		elseif p.soft ~= nil and band(tb, 64) ~= 0 and band(tb, 31) <= 30 then
			look[tb + 1] = 2
			any = true
		end
	end
	p.look = if any then look else nil
	_painters[theme.id] = p
	return p
end

local function pack(r: number, g: number, b: number): number
	r = clamp(floor(r + 0.5), 0, 255)
	g = clamp(floor(g + 0.5), 0, 255)
	b = clamp(floor(b + 0.5), 0, 255)
	return r + g * 256 + b * 65536 + 4278190080 -- (alpha 255)
end

--- The height the relief reads of a terrain byte: a land tile's magnitude (30 at most), water 0.
local function height(tb: number): number
	if tb < 128 then
		return 0
	end
	local m = band(tb, 31)
	return if m > 30 then 30 else m
end

--- The ice share of row `y` (0 on any map but the World).
local function ice_of(y: number, H: number, polar: boolean): number
	if not polar then
		return 0
	end
	local lat = abs(90.0 - (y + 0.5) / H * 180.0)
	return clamp((lat - MapStyle.POLAR_FROM) / MapStyle.POLAR_OVER, 0, 1)
end

-- One tile's colour: `tb` its byte, `ew` / `en` the heights west and north of it, `ice` its row's
-- ice share, `grain` its brightness step.
local function shade(p: any, tb: number, ew: number, en: number, ice: number, grain: number): number
	local mag = band(tb, 31)
	if tb >= 128 then
		if mag == 31 then
			local c = p.bg
			return pack(c[1], c[2], c[3])
		end
		local r, g, b
		if band(tb, 64) ~= 0 then
			local c = p.sand
			r, g, b = c[1], c[2], c[3]
		else
			r, g, b = p.lr[mag + 1], p.lg[mag + 1], p.lb[mag + 1]
		end
		if ice > 0 then
			local t = if mag >= 10 then ice else ice * MapStyle.POLAR_PLAINS
			local s = p.snow
			r, g, b = r + (s[1] - r) * t, g + (s[2] - g) * t, b + (s[3] - b) * t
		end
		local d = clamp(2 * mag - ew - en, -MapStyle.RELIEF_CLAMP, MapStyle.RELIEF_CLAMP) * p.relief + grain
		return pack(r + d, g + d, b + d)
	end
	local c
	if band(tb, 64) ~= 0 then
		c = p.shore
		return pack(c[1] + grain, c[2] + grain, c[3] + grain)
	elseif band(tb, 32) == 0 then
		c = p.lake
		return pack(c[1] + grain, c[2] + grain, c[3] + grain)
	end
	c = p.ring[mag + 1]
	if c ~= nil then
		return pack(c[1] + grain, c[2] + grain, c[3] + grain)
	end
	return pack(p.sr[mag + 1] + grain, p.sg[mag + 1] + grain, p.sb[mag + 1] + grain)
end

--- `px` (RGBA8) mixed `k` of the way to colour `c` ({ r, g, b }); its alpha is kept.
local function mix(px: number, c: { number }, k: number): number
	local r, g, b = px % 256, (px // 256) % 256, (px // 65536) % 256
	r = clamp(floor(r + (c[1] - r) * k + 0.5), 0, 255)
	g = clamp(floor(g + (c[2] - g) * k + 0.5), 0, 255)
	b = clamp(floor(b + (c[3] - b) * k + 0.5), 0, 255)
	return r + g * 256 + b * 65536 + (px - px % 16777216)
end

--- A coast tile's pixel (`kind`: the painter's `look` of its byte): water with land one or two
--- tiles north of it is in the shadow; land at the coast gets its alpha by how many of its 8
--- neighbours are land (off the map counts as land).
local function coast(p: any, of: buffer, i: number, W: number, H: number, kind: number, px: number): number
	local y = i // W
	if kind == 1 then
		if y >= 1 and readu8(of, i - W) >= 128 then
			return mix(px, p.shadow, p.shadow_near)
		elseif y >= 2 and readu8(of, i - 2 * W) >= 128 then
			return mix(px, p.shadow, p.shadow_far)
		end
		return px
	end
	local x = i - y * W
	if x > 0 and x < W - 1 and y > 0 and y < H - 1 then
		-- (inside the map: the eight reads, unrolled)
		local u, d = i - W, i + W
		local n = (if readu8(of, u - 1) >= 128 then 1 else 0)
			+ (if readu8(of, u) >= 128 then 1 else 0)
			+ (if readu8(of, u + 1) >= 128 then 1 else 0)
			+ (if readu8(of, i - 1) >= 128 then 1 else 0)
			+ (if readu8(of, i + 1) >= 128 then 1 else 0)
			+ (if readu8(of, d - 1) >= 128 then 1 else 0)
			+ (if readu8(of, d) >= 128 then 1 else 0)
			+ (if readu8(of, d + 1) >= 128 then 1 else 0)
		return px % 16777216 + p.soft[n + 1] * 16777216
	end
	local n = 0
	for yy = y - 1, y + 1 do
		local out_y = yy < 0 or yy >= H
		local row = yy * W
		for xx = x - 1, x + 1 do
			if xx == x and yy == y then
				continue
			end
			if out_y or xx < 0 or xx >= W or readu8(of, row + xx) >= 128 then
				n += 1
			end
		end
	end
	return px % 16777216 + p.soft[n + 1] * 16777216
end

--- The lookup path's tables (built once a theme): `flat` = each byte's colour on flat ground;
--- `fl` = the same, or minus the pass that decides the byte's tiles (1 the shadow, 2 the soft
--- coast, 3 the relief, 4 the relief then the soft coast); `sh_near` / `sh_far` = a byte's colour
--- in the shadow; `rel` = a land byte's colour by its relief step s (-RELIEF_CLAMP .. RELIEF_CLAMP,
--- at (tb - 128) * span + s + RELIEF_CLAMP + 1); `hgt` = the height the relief reads of a byte.
local function tables(p: any): any
	if p.fl ~= nil then
		return p
	end
	local RC = MapStyle.RELIEF_CLAMP
	local span = 2 * RC + 1
	local look = p.look
	local flat, fl, hgt = table.create(256, 0), table.create(256, 0), table.create(256, 0)
	local sh_near, sh_far = table.create(256, 0), table.create(256, 0)
	local rel = if p.relief ~= 0 then table.create(128 * span, 0) else nil
	for tb = 0, 255 do
		local h = height(tb)
		local c = shade(p, tb, h, h, 0, 0)
		flat[tb + 1], hgt[tb + 1] = c, h
		local kind = if look ~= nil then look[tb + 1] else 0
		if rel ~= nil and tb >= 128 and band(tb, 31) <= 30 then
			kind = if kind == 2 then 4 else 3
			for s = -RC, RC do
				-- (shade's step is 2 * height - west - north: these two give s)
				rel[(tb - 128) * span + s + RC + 1] = shade(p, tb, 2 * h - s, 0, 0, 0)
			end
		end
		fl[tb + 1] = if kind ~= 0 then -kind else c
		sh_near[tb + 1] = if p.shadow ~= nil then mix(c, p.shadow, p.shadow_near) else c
		sh_far[tb + 1] = if p.shadow ~= nil then mix(c, p.shadow, p.shadow_far) else c
	end
	p.flat, p.hgt, p.sh_near, p.sh_far, p.rel = flat, hgt, sh_near, sh_far, rel
	p.fl = fl
	return p
end

--- A tile's grain, -1 .. 1 in sevenths (fixed per x, y: the map never shimmers).
local function grain_of(x: number, y: number): number
	return (bxor((x * 73856093) % 4294967296, (y * 19349663) % 4294967296) % 7 - 3) / 3
end

--- Paints the whole map: `terrain` gets one RGBA8 pixel per tile of `of` (the map's terrain bytes,
--- W x H). `yield` is called between slices of ROWS_PER_SLICE rows when given.
function MapStyle.fill(terrain: buffer, of: buffer, W: number, H: number, theme: any, polar: boolean, yield: (() -> ())?)
	local p = painter(theme)
	local grain = p.grain
	local slice = MapStyle.ROWS_PER_SLICE
	local look = p.look
	if MapStyle.LOOKUP and grain == 0 and (p.ice == 0 or not polar) then
		-- The free theme (every new player's map is painted in it at boot): one lookup a tile, the
		-- byte's colour, or minus the pass that decides it (tables()): the shadow on water near
		-- land, the relief on land (its step from the west and north neighbours, the map's edge
		-- counting as the tile's own height), the soft coast. The same picture as the general
		-- path below, without its per-tile arithmetic.
		tables(p)
		local flat, fl, hgt, rel = p.flat, p.fl, p.hgt, p.rel
		local sh_near, sh_far = p.sh_near, p.sh_far
		local RC = MapStyle.RELIEF_CLAMP
		local span = 2 * RC + 1
		for y = 0, H - 1 do
			local row = y * W
			for i = row, row + W - 1 do
				local tb = readu8(of, i)
				local v = fl[tb + 1]
				if v >= 0 then
					writeu32(terrain, i * 4, v)
				elseif v == -1 then
					-- (water near land: coast()'s shadow, inline)
					if y >= 1 and readu8(of, i - W) >= 128 then
						writeu32(terrain, i * 4, sh_near[tb + 1])
					elseif y >= 2 and readu8(of, i - 2 * W) >= 128 then
						writeu32(terrain, i * 4, sh_far[tb + 1])
					else
						writeu32(terrain, i * 4, flat[tb + 1])
					end
				elseif v == -2 then
					writeu32(terrain, i * 4, coast(p, of, i, W, H, 2, flat[tb + 1]))
				else
					local h = hgt[tb + 1]
					local s = 2 * h
						- (if i > row then hgt[readu8(of, i - 1) + 1] else h)
						- (if y > 0 then hgt[readu8(of, i - W) + 1] else h)
					if s > RC then
						s = RC
					elseif s < -RC then
						s = -RC
					end
					local px = rel[(tb - 128) * span + s + RC + 1]
					writeu32(terrain, i * 4, if v == -4 then coast(p, of, i, W, H, 2, px) else px)
				end
			end
			if yield ~= nil and y % slice == slice - 1 then
				yield()
			end
		end
		return
	end
	for y = 0, H - 1 do
		local ice = ice_of(y, H, polar) * p.ice
		local row = y * W
		local up = if y > 0 then row - W else row
		local ew = height(readu8(of, row))
		for x = 0, W - 1 do
			local i = row + x
			local tb = readu8(of, i)
			local en = if y > 0 then height(readu8(of, up + x)) else height(tb)
			local px = shade(p, tb, ew, en, ice, grain_of(x, y) * grain)
			if look ~= nil and look[tb + 1] ~= 0 then
				px = coast(p, of, i, W, H, look[tb + 1], px)
			end
			writeu32(terrain, i * 4, px)
			ew = height(tb)
		end
		if yield ~= nil and y % slice == slice - 1 then
			yield()
		end
	end
end

--- A small picture of the map in `theme`: tw x th RGBA8 pixels, each the tile under its middle
--- (no grain: a thumbnail's pixel is many tiles; the relief reads the tiles one pixel away).
function MapStyle.thumb(of: buffer, W: number, H: number, tw: number, th: number, theme: any, polar: boolean): buffer
	local p = painter(theme)
	local out = buffer.create(tw * th * 4)
	local sx, sy = W / tw, H / th
	for ty = 0, th - 1 do
		local y = math.min(H - 1, floor((ty + 0.5) * sy))
		local yn = math.max(0, floor((ty - 0.5) * sy))
		local ice = ice_of(y, H, polar) * p.ice
		for tx = 0, tw - 1 do
			local x = math.min(W - 1, floor((tx + 0.5) * sx))
			local xw = math.max(0, floor((tx - 0.5) * sx))
			local tb = readu8(of, y * W + x)
			local ew = height(readu8(of, y * W + xw))
			local en = height(readu8(of, yn * W + x))
			writeu32(out, (ty * tw + tx) * 4, shade(p, tb, ew, en, ice, 0))
		end
	end
	return out
end

--- One tile's pixel with flat neighbours (tests, and a caller with a single byte).
function MapStyle.pixel(tb: number, theme: any): number
	local h = height(tb)
	return shade(painter(theme), tb, h, h, 0, 0)
end

return MapStyle
