--!strict
-- This fork's map looks ("themes"): how the terrain is coloured and how territory sits on it. The
-- game's rules never read this: a theme is what ONE player sees on their own screen.
--
--   sunny   the default, free: "Crisp", the owner's pick of six (2026-12-04), pixel-crisp with few
--           colours: pale land in three close tones (plains, highland, mountain) under a light
--           hill-shade, land lifted off the sea (a shadow on the water under every south coast), a
--           lighter band of shallow water round every coast, one flat sea, owners near opaque with
--           their outline all the way round, coasts too. History: a shaded many-coloured atlas ("way
--           too many colors and its too realistic"), RoWorld's flat look in brighter colours ("way
--           too similar to roworld doesnt feel unique"), a smooth one ("why is stuff blrured now
--           unblur it"); and on the Crisp concept: "fix these little grids in the ocean. and give
--           back nations outlines ... why does outline disappear" (the sea grid and the ripple ring
--           are gone, coast_border is back) "... make it slightly a little more detailed and better"
--   atlas   an old paper map            } each a game pass (`pass`), bought once, kept for good;
--   night   a dark war-room screen      } owned ones are picked in the Map Themes window
--   earth   a satellite photo           } (UI/ThemePicker; the choice is the setting "map_theme")
--
-- A theme's numbers (Map/MapStyle paints with them; tools/maps/style_preview.py draws the same
-- thing offline: change both together):
--   ocean        colour stops by water magnitude (0 = beside land .. ocean_span = open sea)
--   shore_water  the water tile that touches land; lake: water that is not ocean
--   sand         the land tile that touches water
--   land         colour stops by land magnitude (0..9 plains, 10..19 highland, 20..30 mountain)
--   snow         what the ground turns to past 58 degrees of latitude (World map only)
--   ice          how much of that polar snow the theme shows (0: none, the poles are plain ground)
--   background   impassable tiles and the screen beyond the map's edge
--   relief       how hard the light from the north-west models the magnitude field (0 = flat)
--   grain        +- this much brightness per tile, so a zoomed-in tile is not a flat square
--   alpha        owner colour over terrain, of 255 (MapSurface.TERRITORY_ALPHA)
--   saturation   of the owner colour (MapSurface.SATURATION)
--   border_darken  HSL lightness the border loses (negative: a lighter border, for a dark map)
--   smooth       the map picture is upscaled smoothly (bilinear: soft edges, no pixel stairs) or
--                pixel-crisp (upstream's look)
--   coast_border whether an owner's border runs along its coasts too (upstream) or only where it
--                meets another owner, unowned land or the map's edge (a political map)
--   rings        { { water magnitude, colour } }: ripple lines round the coasts (open sea only;
--                magnitude = distance to land / 2, so a ring is two tiles wide; in a narrow sea its
--                lines cross in diamonds: none of the themes has one now)
--   shadow       colour of the shadow land casts on the water south of it (the land looks lifted);
--                shadow_near / shadow_far: how much of it the first / second water tile gets (0: none)
--   soft_coast   0, or how strongly a coast tile's corners are cut (a land tile at the coast gets an
--                alpha by its land neighbours, and the map's backdrop, the `background`, shows
--                through: smooth coasts once upscaled; the background must be the sea's colour there)
--   soft_min     the least alpha (of 1) a coast tile keeps
local MapThemes = {}

MapThemes.DEFAULT = "sunny"
MapThemes.ORDER = { "sunny", "atlas", "night", "earth" }
--- The setting ([ui] section) that holds the chosen theme's id.
MapThemes.SETTING = "map_theme"

export type Stop = { number }
export type Theme = {
	id: string,
	name: string,
	tagline: string,
	pass: number,
	robux: number,
	ocean: { Stop },
	ocean_span: number,
	shore_water: number,
	lake: number,
	sand: number,
	land: { Stop },
	snow: number,
	ice: number,
	background: number,
	relief: number,
	grain: number,
	alpha: number,
	saturation: number,
	border_darken: number,
	smooth: boolean,
	coast_border: boolean,
	rings: { Stop },
	shadow: number,
	shadow_near: number,
	shadow_far: number,
	soft_coast: number,
	soft_min: number,
}

MapThemes.THEMES = {
	sunny = {
		id = "sunny",
		name = "Sunny",
		tagline = "Clean and bright",
		pass = 0,
		robux = 0,
		-- (two sea colours: a lighter shallow band, the water up to two tiles from land, and the
		-- open sea, which is the backdrop too; pale land in three close tones with a light
		-- hill-shade, mostly under owners' colours, which are near opaque and the loudest thing)
		ocean = { { 0, 0x4CA0DC }, { 1, 0x4CA0DC }, { 2, 0x3B8ED0 }, { 10, 0x3B8ED0 } },
		ocean_span = 10,
		shore_water = 0x4CA0DC,
		lake = 0x4A9FDC,
		sand = 0xD2E4AC,
		land = {
			{ 0, 0xD2E4AC },
			{ 9, 0xC8DC9F },
			{ 10, 0xE4DAB0 },
			{ 19, 0xDDD1A4 },
			{ 20, 0xECE7D8 },
			{ 30, 0xF4F1E8 },
		},
		snow = 0xFFFFFF,
		ice = 0,
		background = 0x3B8ED0,
		relief = 1.6, -- (a light hill-shade: +-10 at most; painted from tables, MapStyle's lookup path)
		grain = 0,
		alpha = 196,
		saturation = 0.9,
		border_darken = 0.16,
		smooth = false, -- (owner 2026-12-04: "why is stuff blrured now unblur it")
		coast_border = true, -- (owner 2026-12-04: "give back nations outlines")
		rings = {}, -- (owner 2026-12-04: "fix these little grids in the ocean")
		shadow = 0x1B4F80,
		shadow_near = 0.45,
		shadow_far = 0, -- (one tile: a second one made stairs on a slanted coast)
		soft_coast = 0, -- (needs the smooth upscale; off with crisp pixels)
		soft_min = 0.3,
	},
	atlas = {
		id = "atlas",
		name = "Atlas",
		tagline = "Old paper map",
		pass = 2108891876, -- ("Atlas Map Theme"; every pass: assets/products/manifest.json)
		robux = 99,
		ocean = { { 0, 0xC9DDD3 }, { 2, 0xBCD5CE }, { 5, 0xAFCCCA }, { 10, 0xA6C5C6 } },
		ocean_span = 10,
		shore_water = 0x7C9FA3,
		lake = 0xBBD6D0,
		sand = 0xF0E4C3,
		land = {
			{ 0, 0xECE0B8 },
			{ 9, 0xDFCF9E },
			{ 10, 0xD9BF88 },
			{ 19, 0xC6A06A },
			{ 20, 0xAF8659 },
			{ 30, 0x8C6748 },
		},
		snow = 0xF6F0DF,
		ice = 1,
		background = 0xA6C5C6,
		relief = 3.6,
		grain = 4,
		alpha = 138,
		saturation = 0.72,
		border_darken = 0.2,
		smooth = false, -- (owner 2026-12-04: "why is stuff blrured now unblur it")
		coast_border = true,
		rings = {},
		shadow = 0,
		shadow_near = 0,
		shadow_far = 0,
		soft_coast = 0,
		soft_min = 1,
	},
	night = {
		id = "night",
		name = "Night",
		tagline = "War-room screen",
		pass = 2105784544, -- ("Night Map Theme")
		robux = 99,
		ocean = { { 0, 0x17354F }, { 2, 0x122C45 }, { 5, 0x0E2238 }, { 10, 0x0B1B2E } },
		ocean_span = 10,
		shore_water = 0x2E86A8,
		lake = 0x1C4666,
		sand = 0x47566A,
		land = {
			{ 0, 0x33465A },
			{ 9, 0x2D3E50 },
			{ 10, 0x3E4F60 },
			{ 19, 0x4D5D6B },
			{ 20, 0x5E6C79 },
			{ 30, 0x9AA6B0 },
		},
		snow = 0xA9B4BD,
		ice = 1,
		background = 0x0B1B2E,
		relief = 2.4,
		grain = 2,
		alpha = 178,
		saturation = 1.0,
		border_darken = -0.16,
		smooth = false, -- (owner 2026-12-04: "why is stuff blrured now unblur it")
		coast_border = true,
		rings = {},
		shadow = 0,
		shadow_near = 0,
		shadow_far = 0,
		soft_coast = 0,
		soft_min = 1,
	},
	earth = {
		id = "earth",
		name = "Earth",
		tagline = "Satellite photo",
		pass = 2105724558, -- ("Earth Map Theme")
		robux = 99,
		ocean = { { 0, 0x3A7DB4 }, { 2, 0x2C68A2 }, { 5, 0x1F528C }, { 10, 0x18447C } },
		ocean_span = 10,
		shore_water = 0x6FB3D2,
		lake = 0x3F86B8,
		sand = 0xDCD3A6,
		land = {
			{ 0, 0x6BA956 },
			{ 9, 0x427F3D },
			{ 10, 0xCDB981 },
			{ 19, 0xB48D5C },
			{ 20, 0x917D6C },
			{ 25, 0xC2BAB2 },
			{ 30, 0xFFFFFF },
		},
		snow = 0xFFFFFF,
		ice = 1,
		background = 0x18447C,
		relief = 4.2,
		grain = 4,
		alpha = 150,
		saturation = 0.9,
		border_darken = 0.16,
		smooth = false, -- (owner 2026-12-04: "why is stuff blrured now unblur it")
		coast_border = true,
		rings = {},
		shadow = 0,
		shadow_near = 0,
		shadow_far = 0,
		soft_coast = 0,
		soft_min = 1,
	},
} :: { [string]: Theme }

--- `id` if it names a theme, else the default's.
function MapThemes.valid(id: any): string
	if type(id) == "string" and MapThemes.THEMES[id] ~= nil then
		return id
	end
	return MapThemes.DEFAULT
end

function MapThemes.get(id: any): Theme
	return MapThemes.THEMES[MapThemes.valid(id)]
end

--- True for a theme nobody has to buy.
function MapThemes.free(id: any): boolean
	return MapThemes.get(id).robux <= 0
end

--- (r, g, b) 0..255 of a 0xRRGGBB number.
function MapThemes.rgb(hex: number): (number, number, number)
	return bit32.band(bit32.rshift(hex, 16), 255), bit32.band(bit32.rshift(hex, 8), 255), bit32.band(hex, 255)
end

return MapThemes
