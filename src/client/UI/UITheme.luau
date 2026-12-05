--!strict
-- Port of scripts/ui/ui_theme.gd
-- AIRFRONT design system: colour tokens, the 8 px spacing scale, Rubik weights, text metrics, the
-- icon cache, style factories and widget helpers. Everything is static so any component can use it.
--
-- Roblox notes (see build/notes/ui-kit.md):
--   * Colours: tokens are Color3; a translucent colour is an RGBA {color: Color3, alpha: number}
--     made with UITheme.c(col, a) (= Godot `Color(col, a)`) or UITheme.rgba(r, g, b, a). Every kit
--     function accepts Color3 or RGBA (or a Core RGBA8 int).
--   * Sizes are Godot logical px. The kit renders them at `UITheme.scale` (set by Widgets.Root).
--   * Godot font size S (em px) -> Roblox TextSize round(S * 1.185 * scale): Roblox TextSize is the
--     line height (ascent + descent), Rubik's is 1.185 em (verified: TextBounds == TTF advances).
--   * Text is measured synchronously with a hidden TextLabel once the Rubik weights are loaded
--     (UITheme.init() yields until they are); Lune falls back to approximate metrics.

local IS_ROBLOX = (game :: any) ~= nil

local UITheme = {}

UITheme.IS_ROBLOX = IS_ROBLOX

--- Shared Core module by name (ReplicatedStorage.Airfront.Core in Roblox, src/shared/Core in Lune),
--- required once and kept. A require later in a session can fail: in some live sessions every require
--- after some moment errors "Cannot require a RobloxScript module from a non RobloxScript context"
--- (from 2026-10-10, 34.6K a day by 10-23), so the client asks for what it needs at start
--- (UICtx.prime) and the kept module answers from then on.
local _core: { [string]: any } = {}
local function core(name: string): any
	local m = _core[name]
	if m ~= nil then
		return m
	end
	if IS_ROBLOX then
		local rs = game:GetService("ReplicatedStorage")
		m = require((rs:WaitForChild("Airfront") :: any):WaitForChild("Core"):WaitForChild(name))
	else
		m = (require :: any)("../../shared/Core/" .. name)
	end
	_core[name] = m
	return m
end
UITheme.core = core

local _Defs: any = nil
local function Defs(): any
	if _Defs == nil then
		local ok, d = pcall(core, "Defs")
		_Defs = if ok then d else false
	end
	return if _Defs then _Defs else nil
end

-- =============================================================================================
-- Colours
-- =============================================================================================

export type RGBA = { color: Color3, alpha: number }

local RGBA_MT = { __type = "RGBA" }
RGBA_MT.__index = RGBA_MT

local function rgba_of(c: Color3, a: number): RGBA
	return setmetatable({ color = c, alpha = a }, RGBA_MT) :: any
end

--- Color(r, g, b, a) with components 0..1.
function UITheme.rgba(r: number, g: number, b: number, a: number?): RGBA
	return rgba_of(Color3.new(r, g, b), if a == nil then 1.0 else a)
end

--- Godot `Color(col, alpha)`: the same colour with another alpha.
function UITheme.c(col: any, alpha: number): RGBA
	return rgba_of(UITheme.color3(col), alpha)
end

function UITheme.is_rgba(x: any): boolean
	return type(x) == "table" and getmetatable(x) == RGBA_MT
end

--- Color3 of any colour value (Color3 | RGBA | RGBA8 int).
function UITheme.color3(x: any): Color3
	if typeof(x) == "Color3" then
		return x
	end
	if type(x) == "table" and x.color ~= nil then
		return x.color
	end
	if type(x) == "number" then
		local r = bit32.band(bit32.rshift(x, 24), 255)
		local g = bit32.band(bit32.rshift(x, 16), 255)
		local b = bit32.band(bit32.rshift(x, 8), 255)
		return Color3.fromRGB(r, g, b)
	end
	return Color3.new(1, 1, 1)
end

--- Alpha (0..1) of any colour value.
function UITheme.alpha(x: any): number
	if type(x) == "table" and x.alpha ~= nil then
		return x.alpha
	end
	if type(x) == "number" then
		return bit32.band(x, 255) / 255.0
	end
	return 1.0
end

function UITheme.to_rgba(x: any): RGBA
	if UITheme.is_rgba(x) then
		return x
	end
	return rgba_of(UITheme.color3(x), UITheme.alpha(x))
end

--- Godot Color.lerp (alpha included). Returns a Color3 when both inputs are opaque Color3s.
function UITheme.lerp(a: any, b: any, t: number): any
	local ca, cb = UITheme.color3(a), UITheme.color3(b)
	local c = Color3.new(ca.R + (cb.R - ca.R) * t, ca.G + (cb.G - ca.G) * t, ca.B + (cb.B - ca.B) * t)
	if typeof(a) == "Color3" and typeof(b) == "Color3" then
		return c
	end
	local aa, ab = UITheme.alpha(a), UITheme.alpha(b)
	return rgba_of(c, aa + (ab - aa) * t)
end

--- Godot Color.get_luminance().
function UITheme.luminance(x: any): number
	local c = UITheme.color3(x)
	return 0.2126 * c.R + 0.7152 * c.G + 0.0722 * c.B
end

function UITheme.equal(a: any, b: any): boolean
	if a == b then
		return true
	end
	if a == nil or b == nil then
		return false
	end
	local ca, cb = UITheme.color3(a), UITheme.color3(b)
	return math.abs(ca.R - cb.R) < 1e-4
		and math.abs(ca.G - cb.G) < 1e-4
		and math.abs(ca.B - cb.B) < 1e-4
		and math.abs(UITheme.alpha(a) - UITheme.alpha(b)) < 1e-4
end

-- --- colour tokens ---------------------------------------------------------------------------
-- This fork's own identity, "the 2099 command console" (2026-12-03; the owner: "the ui is literally just
-- way too similar to roworld give the game its own identity", then, of a cartoon pass, "I DONT like the
-- ui cartoony style"). Upstream is translucent violet-navy glass, round pills, Rubik and amber. Ours is
-- the console of the campaign's year: near-opaque dark slate panels, small sharp corners, thin 1 px
-- edges with a signal-cyan highlight line and corner ticks, Titillium Web (a technical semi-condensed
-- face) for headings, numbers and button labels and Roboto for the rest, ONE accent (signal cyan) for
-- primary actions. The token NAMES stay upstream's (GLASS = "a panel", AMBER = "the primary action
-- colour", INK = "dark text on it"), so every component and every upstream patch keeps working. Gold
-- stays the colour of Stars and the shop buttons.
UITheme.GLASS = UITheme.rgba(0.051, 0.075, 0.098, 0.94) -- #0d1319 slate panel
UITheme.GLASS_SOLID = UITheme.rgba(0.039, 0.059, 0.078, 1.0) -- #0a0f14
UITheme.GLASS_RAISED = UITheme.rgba(0.086, 0.118, 0.149, 1.0) -- #161e26
--- the windows' own panel colour (upstream wrote it out in each window: 0.045 0.065 0.13)
UITheme.WINDOW = Color3.fromRGB(13, 19, 25) -- #0d1319
UITheme.LINE = UITheme.rgba(0.62, 0.78, 0.86, 0.14)
UITheme.LINE_2 = UITheme.rgba(0.62, 0.78, 0.86, 0.26)
UITheme.FILL = UITheme.rgba(0.62, 0.78, 0.86, 0.06)
UITheme.FILL_2 = UITheme.rgba(0.62, 0.78, 0.86, 0.11)
UITheme.TEXT = Color3.fromRGB(236, 243, 247)
UITheme.TEXT_2 = Color3.fromRGB(160, 178, 190)
UITheme.TEXT_3 = Color3.fromRGB(106, 125, 139)
UITheme.AMBER = Color3.fromRGB(24, 214, 232) -- #18d6e8 primary actions: signal cyan
UITheme.AMBER_HI = Color3.fromRGB(110, 234, 245)
UITheme.AMBER_LO = Color3.fromRGB(8, 128, 142)
UITheme.CYAN = Color3.fromRGB(90, 196, 255) -- info (a bluer cyan than the accent)
UITheme.GREEN = Color3.new(0.37, 0.89, 0.6)
UITheme.RED = Color3.new(1.0, 0.33, 0.39)
--- the solid SurrenderButton's fill, hover and pressed
UITheme.SURRENDER_RED = Color3.fromRGB(206, 40, 54)
UITheme.SURRENDER_RED_HI = Color3.fromRGB(228, 60, 72)
UITheme.SURRENDER_RED_LO = Color3.fromRGB(150, 24, 36)
UITheme.ORANGE = Color3.new(1.0, 0.58, 0.36)
UITheme.VIOLET = Color3.new(0.72, 0.62, 1.0)
UITheme.GOLD = Color3.new(1.0, 0.84, 0.4)
UITheme.INK = Color3.fromRGB(2, 22, 27) -- dark text on the primary colour
UITheme.WHITE = Color3.new(1, 1, 1)
UITheme.BLACK = Color3.new(0, 0, 0)
UITheme.CLEAR = UITheme.rgba(0, 0, 0, 0)

-- --- the console's own tokens (this fork) ----------------------------------------------------------
--- a raised control (secondary buttons, slots): face, hover face, pressed face
UITheme.RAISED = Color3.fromRGB(24, 33, 42) -- #18212a
UITheme.RAISED_HI = Color3.fromRGB(33, 46, 58)
UITheme.RAISED_LO = Color3.fromRGB(12, 17, 22)
--- the hairline every panel and control wears, and the accent's thin highlight / corner ticks
UITheme.EDGE = UITheme.rgba(0.62, 0.78, 0.86, 0.2)
UITheme.TICK = UITheme.rgba(0.094, 0.839, 0.91, 0.9)
--- a panel's soft drop shadow (no hard offset copy)
UITheme.SHADOW = UITheme.rgba(0.0, 0.01, 0.02, 0.45)
--- the close button's red (hover)
UITheme.CLOSE = Color3.fromRGB(226, 64, 74)
--- the largest corner radius anything gets (a "pill" of radius 999 is cut to this): the console has
--- small, sharp corners
UITheme.MAX_R = 5.0
--- (the earlier pass's names, read with a fallback by components that draw their own edges, e.g. the
--- story board: now the console's hairline, 1 px, and no offset shadow)
UITheme.OUTLINE = Color3.fromRGB(44, 62, 76)
UITheme.OUTLINE_W = 1.0
UITheme.TOKEN_OUTLINE_W = 1.0
UITheme.SHADOW_DY = 0.0
--- the title's wordmark: CONQUER (top, bottom of its gradient) and EVERY COUNTRY
UITheme.TITLE_TOP = Color3.new(1, 1, 1)
UITheme.TITLE_BOTTOM = Color3.new(0.76, 0.84, 0.9)
UITheme.TITLE2_TOP = Color3.new(0.55, 0.95, 1.0)
UITheme.TITLE2_BOTTOM = Color3.new(0.09, 0.84, 0.91)
--- a second accent (the holo preset's magenta edge; the console has none)
UITheme.MAGENTA = Color3.fromRGB(255, 46, 196)

-- --- the style preset's decoration (UITheme.apply_style sets these; the console's below) -------------
--- Panels (GlassPanel): `alpha` the least opacity of a solid panel (`fixed`: exactly that); `ticks` 0 / 2
--- (top left + bottom right) / 4 corner ticks, `tick_len` / `tick_w` / `tick_inset`; `hilite` "left" (a
--- line from the top-left corner, fading) / "full" / "center" / "none", `hilite_w`, `hilite_alpha`,
--- `hilite_color` (nil: TICK); `stroke_w` the edge's width, `stroke_grad` {a, b} a gradient edge;
--- `gloss` a white top-half sheen (alpha); `texture` "stripes" / "scan" + `tex_alpha`; `trim` an inner
--- hairline (RGBA) `trim_inset` px in; `lip` px of `lip_color` along the bottom; `rivets` (RGBA) four
--- bolts; the soft shadow's `shadow_size` / `shadow_alpha` / `shadow_dy` / `shadow_color`; `card_lip` a
--- small card's (UITheme.card) bottom lip.
UITheme.PANEL = {
	alpha = 0.93,
	fixed = false,
	ticks = 2,
	tick_len = 9.0,
	tick_w = 2.0,
	tick_inset = 0.0,
	hilite = "left",
	hilite_w = 1.0,
	hilite_alpha = 0.85,
	hilite_color = nil :: any,
	stroke_w = 1.0,
	stroke_grad = nil :: any,
	gloss = 0.0,
	texture = nil :: string?,
	tex_alpha = 0.0,
	trim = nil :: any,
	trim_inset = 4.0,
	lip = 0.0,
	lip_color = nil :: any,
	rivets = nil :: any,
	shadow_size = 14.0,
	shadow_alpha = 0.42,
	shadow_dy = 4.0,
	shadow_color = nil :: any,
	card_lip = 0.0,
}
--- Buttons and controls (UITheme.theme / control): `lip` px of a darker bottom lip (`lip_k` how much
--- darker), `gloss` a white top-half sheen, `texture` + `tex_alpha` a pattern on solid faces, `tiles`
--- the hub's bar as raised tiles with a lip in each tile's colour, `solid_chips` a chosen chip is a flat
--- pill of the accent, `prim_stroke` a dark rim on the primary label.
UITheme.BUTTON = {
	lip = 0.0,
	lip_k = 0.45,
	gloss = 0.0,
	texture = nil :: string?,
	tex_alpha = 0.0,
	tiles = false,
	solid_chips = false,
	prim_stroke = nil :: any,
}

-- --- spacing / radii (8 px scale with a 4 px half step) -----------------------------------------
UITheme.S1 = 4
UITheme.S2 = 8
UITheme.S3 = 12
UITheme.S4 = 16
UITheme.S5 = 24
UITheme.S6 = 32
UITheme.S7 = 48
UITheme.R_SM = 2
UITheme.R_MD = 3
UITheme.R_LG = 4

--- No backdrop blur in Roblox: glass panels take the GDScript no-frost path (tint alpha + 0.08,
--- "a slightly more opaque tint reads just as well" -- what the original used on phones) plus the
--- frost path's top sheen. Without the blur a lower alpha lets map icons / roads show through
--- sharply; 0.08 keeps the territory colour tinting the glass while hiding that detail.
UITheme.GLASS_BOOST = 0.08
--- Top sheen of the frosted glass (frost shader `sheen`, 0.045 when on).
UITheme.GLASS_SHEEN = 0.045

--- Frosted (screen-sampling) glass is unavailable in Roblox (kept for API parity).
UITheme.frost_enabled = false
--- Minimum text size applied to new labels (12 on phones, 0 = off).
UITheme.min_font_size = 0

--- Current UI scale (render px per logical px). Set by Widgets.Root / UITheme.set_scale.
UITheme.scale = 1.0

-- =============================================================================================
-- Fonts & text metrics
-- =============================================================================================

-- (this fork) Two faces instead of upstream's Rubik everywhere:
--   * "display" = Titillium Web (a technical semi-condensed face, tabular figures): headings, numbers,
--     button labels. A Label with weight >= AUTO_DISPLAY_WEIGHT (700) draws in it unless told otherwise
--     (Label.face), so the port's bold headings and figures became display text without touching
--     every call site.
--   * "body" = Roboto (400 / 500 / 700 / 900): everything else. UITheme.font(weight) is the body face.
-- The LAYOUT metrics stay the port's (LINE_EM / ASCENT_EM: a label's box and baseline), so every
-- panel keeps its size; each face only sets how big its glyphs are drawn in that box (ts_em: Roblox
-- TextSize per em of the box; Roblox's TextSize is the face's ascent + descent) and where Roblox puts
-- the baseline in a line of TextSize (baseline). Glyph widths come from the face's own table
-- (FACE_ADV, measured in Studio) or, once loaded, from Roblox itself.

--- Upstream's Rubik (kept: the "rubik" face, and code that still builds Font.fromId(FONT_ID, ...)).
UITheme.FONT_ID = 12187365977
UITheme.BODY_FAMILY = "rbxasset://fonts/families/Roboto.json"
UITheme.DISPLAY_FAMILY = "rbxasset://fonts/families/TitilliumWeb.json"
--- A Label at this weight or heavier draws in the display face (unless its face is set).
UITheme.AUTO_DISPLAY_WEIGHT = 700
--- Line height of a label's box in em (the port's Rubik metrics: hhea ascender 935 + descender 250).
UITheme.LINE_EM = 1.185
--- Baseline from the top of a line, in em.
UITheme.ASCENT_EM = 0.935

local WEIGHT_ENUM: { [number]: any } = {}
if IS_ROBLOX then
	WEIGHT_ENUM = {
		[100] = Enum.FontWeight.Thin,
		[200] = Enum.FontWeight.ExtraLight,
		[300] = Enum.FontWeight.Light,
		[400] = Enum.FontWeight.Regular,
		[500] = Enum.FontWeight.Medium,
		[600] = Enum.FontWeight.SemiBold,
		[700] = Enum.FontWeight.Bold,
		[800] = Enum.FontWeight.ExtraBold,
		[900] = Enum.FontWeight.Heavy,
	}
end

local function snap_weight(w: number?): number
	local v = math.clamp(math.floor(((w or 500) + 50) / 100) * 100, 100, 900)
	return v
end
UITheme.snap_weight = snap_weight

export type Face = {
	family: string?, -- a rbxasset font family (Font.new)
	id: number?, -- or a font asset id (Font.fromId)
	ts_em: number, -- Roblox TextSize per em of the label's font size
	baseline: number, -- baseline from the top of a Roblox line, as a fraction of TextSize
	weights: { [number]: number }, -- kit weight (snapped) -> the face's real weight
	spacing: number, -- letter spacing multiplier (the display face is set tight)
	adv: { [number]: { [number]: number } }?, -- real weight -> codepoint -> px at TextSize 100
	tnum: { [number]: number }?, -- real weight -> a tabular digit's px at TextSize 100
	kern: boolean?, -- Rubik's pair kerning table applies (UIKern)
}

--- The faces (adv tables are filled in under the generated metrics below).
local FACES: { [string]: Face } = {
	-- Roboto: hhea 1900 / -500 of 2048 (line 1.172 em); weights 100 300 400 500 700 900
	body = {
		family = UITheme.BODY_FAMILY,
		ts_em = 1.172,
		baseline = 1900 / 2400,
		weights = { [100] = 300, [200] = 300, [300] = 300, [400] = 400, [500] = 500, [600] = 500, [700] = 700, [800] = 900, [900] = 900 },
		spacing = 1.0,
	},
	-- Titillium Web: hhea 1133 / -388 of 1000 (line 1.521 em), drawn 5 % over the box's em (it is
	-- narrow, so headings and figures read as big as Rubik's); weights 200 300 400 600 700 900
	display = {
		family = UITheme.DISPLAY_FAMILY,
		ts_em = 1.521 * 1.05,
		baseline = 1133 / 1521,
		weights = { [100] = 300, [200] = 300, [300] = 300, [400] = 400, [500] = 600, [600] = 600, [700] = 700, [800] = 700, [900] = 900 },
		spacing = 1.0,
	},
	-- upstream's Rubik (the port's metrics; kept for anything that asks for it by name)
	rubik = {
		id = UITheme.FONT_ID,
		ts_em = 1.185,
		baseline = 0.935 / 1.185,
		weights = { [100] = 400, [200] = 400, [300] = 400, [400] = 400, [500] = 500, [600] = 600, [700] = 700, [800] = 800, [900] = 900 },
		spacing = 1.0,
		kern = true,
	},
}
UITheme.FACES = FACES

--- The face a label of this weight draws in: `face` when it names one, else display at
--- AUTO_DISPLAY_WEIGHT and heavier, body under it.
function UITheme.face_of(weight: number?, face: string?): string
	if face ~= nil and FACES[face] ~= nil then
		return face
	end
	return if (weight or 500) >= UITheme.AUTO_DISPLAY_WEIGHT then "display" else "body"
end

local function face_def(face: string?): Face
	return FACES[face or "body"] or FACES.body
end

--- The face's real weight for a kit weight (100..900).
function UITheme.face_weight(weight: number?, face: string?): number
	return face_def(face).weights[snap_weight(weight)] or 400
end

local _fonts: { [string]: any } = {}

--- A face at a weight (100..900) as a Roblox Font.
function UITheme.face_font(weight: number?, face: string?): any
	local fk = face or "body"
	local F = face_def(fk)
	local w = UITheme.face_weight(weight, fk)
	local key = fk .. w
	local f = _fonts[key]
	if f == nil and IS_ROBLOX then
		if F.family ~= nil then
			f = Font.new(F.family, WEIGHT_ENUM[w])
		else
			f = Font.fromId(F.id :: number, WEIGHT_ENUM[w])
		end
		_fonts[key] = f
	end
	return f
end

--- The body face (Roboto) at a weight (100..900). (GDScript font(weight, spacing, tabular): spacing
--- and tabular digits are properties of the label in the kit, see Widgets.Label.)
function UITheme.font(weight: number?): any
	return UITheme.face_font(weight, "body")
end

--- The display face (Titillium Web): headings, numbers, button labels.
function UITheme.display(weight: number?): any
	return UITheme.face_font(weight or 700, "display")
end

--- Roblox TextSize (render px) for a Godot font size (logical em px) at the current scale, in the
--- body face (or `face`).
function UITheme.text_size(size: number, face: string?): number
	return math.max(1, math.floor(size * face_def(face).ts_em * UITheme.scale + 0.5))
end

--- (this fork) Raw TextLabels (the shop cards, crates, Arsenal...) set their TextSize by hand, sized for
--- upstream's Rubik. Roboto draws as big at the same TextSize; the display face needs this factor (its
--- line is taller per em) to draw its glyphs as big as the kit's display labels.
UITheme.RAW_DISPLAY_K = FACES.display.ts_em / FACES.rubik.ts_em

--- A raw label's TextSize for its font: scaled by RAW_DISPLAY_K in the display face, else as is.
function UITheme.raw_ts(ts: number, font: any?): number
	if font ~= nil and IS_ROBLOX and typeof(font) == "Font" and font.Family == UITheme.DISPLAY_FAMILY then
		return math.max(1, math.floor(ts * UITheme.RAW_DISPLAY_K + 0.5))
	end
	return ts
end

--- The props of a raw TextLabel / TextButton before they are set: TextSize through raw_ts.
function UITheme.raw_props(props: { [string]: any }): { [string]: any }
	if type(props.TextSize) == "number" and props.FontFace ~= nil then
		props.TextSize = UITheme.raw_ts(props.TextSize, props.FontFace)
	end
	return props
end

--- Where Roblox puts the baseline inside a TextLabel line of TextSize `ts` (fraction of ts) for a face.
function UITheme.baseline(face: string?): number
	return face_def(face).baseline
end

--- Line height in logical px of a label of font size `size` (Godot Label min height). Godot takes
--- the font's ascent / descent from FreeType's size metrics, rounded outwards to whole pixels
--- (verified on the original's captures: a 10 px caption is 13 px tall, 11 px -> 14, 12 px -> 15).
function UITheme.line_height(size: number): number
	return math.ceil(size * UITheme.ASCENT_EM - 1e-6) + math.ceil(size * (UITheme.LINE_EM - UITheme.ASCENT_EM) - 1e-6)
end

--- Baseline offset in logical px from the top of a line (Godot: ceil(ascent)).
function UITheme.ascent(size: number): number
	return math.ceil(size * UITheme.ASCENT_EM - 1e-6)
end

--- Rubik's tabular figures (OpenType "tnum") are 0.975x as wide as its proportional "0" at every
--- weight (663 vs 680 units at 700); the kit centres each digit in a cell of that width.
UITheme.TNUM_RATIO = 0.975

--- Where Roblox puts the baseline inside a TextLabel line of TextSize `ts` (fraction of ts), in the
--- body face (UITheme.baseline(face) for another).
UITheme.RBX_BASELINE = FACES.body.baseline

-- Approximate Rubik advances (em/1000) for Lune / before fonts load: digits, upper, lower, other.
local APPROX = {
	[400] = { d = 581, u = 640, l = 530, o = 330 },
	[500] = { d = 608, u = 655, l = 545, o = 335 },
	[600] = { d = 621, u = 665, l = 552, o = 340 },
	[700] = { d = 636, u = 680, l = 560, o = 345 },
	[800] = { d = 659, u = 697, l = 575, o = 350 },
	[900] = { d = 682, u = 714, l = 590, o = 355 },
}

--- Approximate width in px of `text` for an em of `px_em` px (Rubik-shaped guesses: only used before
--- a face's table or Roblox can answer).
local function approx_width(text: string, px_em: number, weight: number): number
	local t = APPROX[math.clamp(weight, 400, 900)] or APPROX[500]
	local w = 0
	for _, cp in utf8.codes(text) do
		local k
		if cp >= 48 and cp <= 57 then
			k = t.d
		elseif cp >= 65 and cp <= 90 then
			k = t.u
		elseif cp >= 97 and cp <= 122 then
			k = t.l
		else
			k = t.o
		end
		w += k
	end
	return w * px_em / 1000.0
end

-- BEGIN GENERATED METRICS (tools/uikit/make_metrics.py) --
-- Rubik advances in em/1000: ADV[weight] = {codepoint -> advance}; TNUM[weight] = tabular digit.
local ADV: { [number]: { [number]: number } } = {}
local TNUM: { [number]: number } = {}
ADV[400] = {
	[32] = 245,
	[33] = 245,
	[34] = 374,
	[35] = 697,
	[36] = 618,
	[37] = 761,
	[38] = 694,
	[39] = 218,
	[40] = 339,
	[41] = 339,
	[42] = 446,
	[43] = 622,
	[44] = 249,
	[45] = 484,
	[46] = 252,
	[47] = 482,
	[48] = 635,
	[49] = 428,
	[50] = 587,
	[51] = 601,
	[52] = 621,
	[53] = 594,
	[54] = 603,
	[55] = 513,
	[56] = 636,
	[57] = 593,
	[58] = 256,
	[59] = 271,
	[60] = 492,
	[61] = 570,
	[62] = 491,
	[63] = 531,
	[64] = 832,
	[65] = 670,
	[66] = 668,
	[67] = 666,
	[68] = 689,
	[69] = 606,
	[70] = 584,
	[71] = 681,
	[72] = 714,
	[73] = 273,
	[74] = 634,
	[75] = 601,
	[76] = 563,
	[77] = 794,
	[78] = 695,
	[79] = 677,
	[80] = 642,
	[81] = 677,
	[82] = 655,
	[83] = 622,
	[84] = 579,
	[85] = 701,
	[86] = 655,
	[87] = 801,
	[88] = 633,
	[89] = 647,
	[90] = 600,
	[91] = 326,
	[92] = 481,
	[93] = 326,
	[94] = 432,
	[95] = 748,
	[96] = 337,
	[97] = 552,
	[98] = 595,
	[99] = 552,
	[100] = 595,
	[101] = 560,
	[102] = 385,
	[103] = 597,
	[104] = 609,
	[105] = 242,
	[106] = 254,
	[107] = 516,
	[108] = 243,
	[109] = 889,
	[110] = 606,
	[111] = 574,
	[112] = 596,
	[113] = 596,
	[114] = 380,
	[115] = 510,
	[116] = 391,
	[117] = 602,
	[118] = 554,
	[119] = 802,
	[120] = 539,
	[121] = 552,
	[122] = 509,
	[123] = 368,
	[124] = 233,
	[125] = 368,
	[126] = 560,
	[183] = 330,
	[215] = 559,
	[8230] = 617,
	[8722] = 649,
	[177] = 560,
	[8217] = 228,
	[8220] = 395,
	[8221] = 388,
	[8212] = 764,
	[8211] = 574,
	[8226] = 382,
}
TNUM[400] = 619
ADV[500] = {
	[32] = 229,
	[33] = 268,
	[34] = 413,
	[35] = 691,
	[36] = 643,
	[37] = 784,
	[38] = 718,
	[39] = 230,
	[40] = 361,
	[41] = 361,
	[42] = 445,
	[43] = 614,
	[44] = 264,
	[45] = 481,
	[46] = 268,
	[47] = 508,
	[48] = 657,
	[49] = 463,
	[50] = 619,
	[51] = 630,
	[52] = 652,
	[53] = 620,
	[54] = 627,
	[55] = 543,
	[56] = 656,
	[57] = 617,
	[58] = 274,
	[59] = 286,
	[60] = 504,
	[61] = 568,
	[62] = 504,
	[63] = 564,
	[64] = 838,
	[65] = 693,
	[66] = 686,
	[67] = 684,
	[68] = 703,
	[69] = 622,
	[70] = 601,
	[71] = 700,
	[72] = 729,
	[73] = 299,
	[74] = 652,
	[75] = 632,
	[76] = 580,
	[77] = 811,
	[78] = 707,
	[79] = 695,
	[80] = 659,
	[81] = 695,
	[82] = 673,
	[83] = 642,
	[84] = 605,
	[85] = 713,
	[86] = 674,
	[87] = 816,
	[88] = 662,
	[89] = 664,
	[90] = 625,
	[91] = 354,
	[92] = 507,
	[93] = 354,
	[94] = 448,
	[95] = 742,
	[96] = 367,
	[97] = 571,
	[98] = 613,
	[99] = 571,
	[100] = 613,
	[101] = 577,
	[102] = 414,
	[103] = 616,
	[104] = 629,
	[105] = 264,
	[106] = 279,
	[107] = 550,
	[108] = 265,
	[109] = 902,
	[110] = 624,
	[111] = 592,
	[112] = 614,
	[113] = 614,
	[114] = 417,
	[115] = 532,
	[116] = 429,
	[117] = 621,
	[118] = 574,
	[119] = 820,
	[120] = 564,
	[121] = 574,
	[122] = 531,
	[123] = 397,
	[124] = 249,
	[125] = 397,
	[126] = 557,
	[183] = 330,
	[215] = 581,
	[8230] = 679,
	[8722] = 647,
	[177] = 564,
	[8217] = 246,
	[8220] = 443,
	[8221] = 436,
	[8212] = 761,
	[8211] = 571,
	[8226] = 383,
}
TNUM[500] = 641
ADV[600] = {
	[32] = 221,
	[33] = 279,
	[34] = 432,
	[35] = 689,
	[36] = 655,
	[37] = 795,
	[38] = 730,
	[39] = 236,
	[40] = 372,
	[41] = 372,
	[42] = 445,
	[43] = 611,
	[44] = 271,
	[45] = 479,
	[46] = 276,
	[47] = 521,
	[48] = 668,
	[49] = 479,
	[50] = 634,
	[51] = 644,
	[52] = 667,
	[53] = 632,
	[54] = 638,
	[55] = 558,
	[56] = 666,
	[57] = 629,
	[58] = 283,
	[59] = 293,
	[60] = 510,
	[61] = 567,
	[62] = 510,
	[63] = 580,
	[64] = 841,
	[65] = 704,
	[66] = 695,
	[67] = 693,
	[68] = 709,
	[69] = 630,
	[70] = 609,
	[71] = 710,
	[72] = 737,
	[73] = 311,
	[74] = 661,
	[75] = 647,
	[76] = 588,
	[77] = 819,
	[78] = 713,
	[79] = 703,
	[80] = 667,
	[81] = 703,
	[82] = 682,
	[83] = 652,
	[84] = 617,
	[85] = 719,
	[86] = 683,
	[87] = 823,
	[88] = 676,
	[89] = 672,
	[90] = 637,
	[91] = 368,
	[92] = 520,
	[93] = 368,
	[94] = 456,
	[95] = 739,
	[96] = 382,
	[97] = 580,
	[98] = 622,
	[99] = 580,
	[100] = 622,
	[101] = 585,
	[102] = 428,
	[103] = 625,
	[104] = 639,
	[105] = 274,
	[106] = 290,
	[107] = 567,
	[108] = 275,
	[109] = 909,
	[110] = 633,
	[111] = 601,
	[112] = 622,
	[113] = 622,
	[114] = 435,
	[115] = 542,
	[116] = 448,
	[117] = 631,
	[118] = 584,
	[119] = 829,
	[120] = 575,
	[121] = 585,
	[122] = 541,
	[123] = 411,
	[124] = 256,
	[125] = 411,
	[126] = 556,
	[183] = 330,
	[215] = 591,
	[8230] = 709,
	[8722] = 646,
	[177] = 566,
	[8217] = 255,
	[8220] = 466,
	[8221] = 460,
	[8212] = 759,
	[8211] = 569,
	[8226] = 384,
}
TNUM[600] = 651
ADV[700] = {
	[32] = 213,
	[33] = 291,
	[34] = 452,
	[35] = 686,
	[36] = 668,
	[37] = 807,
	[38] = 742,
	[39] = 243,
	[40] = 384,
	[41] = 384,
	[42] = 445,
	[43] = 607,
	[44] = 278,
	[45] = 477,
	[46] = 284,
	[47] = 534,
	[48] = 680,
	[49] = 497,
	[50] = 650,
	[51] = 659,
	[52] = 683,
	[53] = 646,
	[54] = 651,
	[55] = 573,
	[56] = 677,
	[57] = 641,
	[58] = 292,
	[59] = 300,
	[60] = 517,
	[61] = 566,
	[62] = 516,
	[63] = 597,
	[64] = 845,
	[65] = 716,
	[66] = 704,
	[67] = 702,
	[68] = 716,
	[69] = 639,
	[70] = 618,
	[71] = 720,
	[72] = 745,
	[73] = 324,
	[74] = 671,
	[75] = 663,
	[76] = 597,
	[77] = 828,
	[78] = 719,
	[79] = 712,
	[80] = 676,
	[81] = 712,
	[82] = 691,
	[83] = 663,
	[84] = 630,
	[85] = 725,
	[86] = 693,
	[87] = 831,
	[88] = 690,
	[89] = 681,
	[90] = 650,
	[91] = 383,
	[92] = 533,
	[93] = 383,
	[94] = 464,
	[95] = 736,
	[96] = 398,
	[97] = 590,
	[98] = 631,
	[99] = 590,
	[100] = 631,
	[101] = 594,
	[102] = 443,
	[103] = 634,
	[104] = 650,
	[105] = 286,
	[106] = 303,
	[107] = 585,
	[108] = 286,
	[109] = 916,
	[110] = 643,
	[111] = 611,
	[112] = 631,
	[113] = 631,
	[114] = 454,
	[115] = 553,
	[116] = 467,
	[117] = 641,
	[118] = 595,
	[119] = 838,
	[120] = 588,
	[121] = 597,
	[122] = 553,
	[123] = 425,
	[124] = 265,
	[125] = 425,
	[126] = 554,
	[183] = 330,
	[215] = 602,
	[8230] = 740,
	[8722] = 645,
	[177] = 569,
	[8217] = 264,
	[8220] = 490,
	[8221] = 485,
	[8212] = 757,
	[8211] = 567,
	[8226] = 385,
}
TNUM[700] = 663
ADV[800] = {
	[32] = 200,
	[33] = 310,
	[34] = 485,
	[35] = 682,
	[36] = 689,
	[37] = 826,
	[38] = 763,
	[39] = 253,
	[40] = 404,
	[41] = 404,
	[42] = 444,
	[43] = 600,
	[44] = 291,
	[45] = 474,
	[46] = 298,
	[47] = 557,
	[48] = 699,
	[49] = 527,
	[50] = 677,
	[51] = 684,
	[52] = 709,
	[53] = 668,
	[54] = 671,
	[55] = 599,
	[56] = 694,
	[57] = 662,
	[58] = 307,
	[59] = 313,
	[60] = 527,
	[61] = 565,
	[62] = 527,
	[63] = 625,
	[64] = 850,
	[65] = 735,
	[66] = 719,
	[67] = 718,
	[68] = 728,
	[69] = 653,
	[70] = 632,
	[71] = 736,
	[72] = 759,
	[73] = 346,
	[74] = 686,
	[75] = 689,
	[76] = 611,
	[77] = 842,
	[78] = 730,
	[79] = 727,
	[80] = 691,
	[81] = 727,
	[82] = 707,
	[83] = 680,
	[84] = 652,
	[85] = 736,
	[86] = 710,
	[87] = 843,
	[88] = 715,
	[89] = 695,
	[90] = 672,
	[91] = 407,
	[92] = 556,
	[93] = 407,
	[94] = 478,
	[95] = 730,
	[96] = 424,
	[97] = 606,
	[98] = 646,
	[99] = 606,
	[100] = 646,
	[101] = 609,
	[102] = 467,
	[103] = 650,
	[104] = 667,
	[105] = 304,
	[106] = 324,
	[107] = 614,
	[108] = 305,
	[109] = 927,
	[110] = 658,
	[111] = 626,
	[112] = 646,
	[113] = 646,
	[114] = 486,
	[115] = 572,
	[116] = 500,
	[117] = 657,
	[118] = 612,
	[119] = 853,
	[120] = 609,
	[121] = 617,
	[122] = 571,
	[123] = 450,
	[124] = 278,
	[125] = 450,
	[126] = 552,
	[183] = 330,
	[215] = 621,
	[8230] = 793,
	[8722] = 644,
	[177] = 572,
	[8217] = 280,
	[8220] = 531,
	[8221] = 526,
	[8212] = 754,
	[8211] = 564,
	[8226] = 387,
}
TNUM[800] = 681
ADV[900] = {
	[32] = 186,
	[33] = 330,
	[34] = 519,
	[35] = 677,
	[36] = 711,
	[37] = 846,
	[38] = 783,
	[39] = 264,
	[40] = 423,
	[41] = 423,
	[42] = 444,
	[43] = 594,
	[44] = 303,
	[45] = 471,
	[46] = 312,
	[47] = 579,
	[48] = 718,
	[49] = 557,
	[50] = 704,
	[51] = 709,
	[52] = 735,
	[53] = 690,
	[54] = 692,
	[55] = 625,
	[56] = 712,
	[57] = 683,
	[58] = 322,
	[59] = 325,
	[60] = 538,
	[61] = 563,
	[62] = 538,
	[63] = 653,
	[64] = 856,
	[65] = 755,
	[66] = 734,
	[67] = 733,
	[68] = 740,
	[69] = 667,
	[70] = 646,
	[71] = 753,
	[72] = 772,
	[73] = 368,
	[74] = 702,
	[75] = 715,
	[76] = 626,
	[77] = 856,
	[78] = 740,
	[79] = 742,
	[80] = 705,
	[81] = 742,
	[82] = 722,
	[83] = 697,
	[84] = 674,
	[85] = 746,
	[86] = 726,
	[87] = 856,
	[88] = 739,
	[89] = 710,
	[90] = 693,
	[91] = 432,
	[92] = 578,
	[93] = 432,
	[94] = 492,
	[95] = 725,
	[96] = 450,
	[97] = 622,
	[98] = 661,
	[99] = 622,
	[100] = 661,
	[101] = 623,
	[102] = 492,
	[103] = 666,
	[104] = 685,
	[105] = 323,
	[106] = 345,
	[107] = 643,
	[108] = 323,
	[109] = 938,
	[110] = 674,
	[111] = 642,
	[112] = 661,
	[113] = 661,
	[114] = 518,
	[115] = 590,
	[116] = 532,
	[117] = 674,
	[118] = 630,
	[119] = 869,
	[120] = 630,
	[121] = 636,
	[122] = 590,
	[123] = 474,
	[124] = 292,
	[125] = 474,
	[126] = 549,
	[183] = 330,
	[215] = 639,
	[8230] = 846,
	[8722] = 642,
	[177] = 576,
	[8217] = 295,
	[8220] = 572,
	[8221] = 567,
	[8212] = 751,
	[8211] = 561,
	[8226] = 388,
}
TNUM[900] = 700
-- END GENERATED METRICS --

-- BEGIN GENERATED FACE METRICS (measured in Studio 2026-12-03: TextService bounds of I + glyph x20 + I, less II, at TextSize 100, / 20) --
-- FACE_ADV[face][weight] = { [codepoint] = advance in render px at TextSize 100 }
local FACE_ADV: { [string]: { [number]: { [number]: number } } } = { body = {}, display = {} }
FACE_ADV.display[400] = {
	[32]=14.6, [33]=16.4, [34]=24.75, [35]=37.15, [36]=37.15, [37]=37.15, [38]=45.65, [39]=13.8, [40]=17.5,
	[41]=17.5, [42]=27.85, [43]=37.15, [44]=14.8, [45]=29.05, [46]=14.35, [47]=9.6, [48]=37.15, [49]=37.15,
	[50]=37.15, [51]=37.15, [52]=37.15, [53]=37.15, [54]=37.15, [55]=37.15, [56]=37.15, [57]=37.15, [58]=14.4,
	[59]=16.45, [60]=37.15, [61]=37.15, [62]=37.15, [63]=29.65, [64]=64.85, [65]=39.55, [66]=40.9, [67]=35.6,
	[68]=42.8, [69]=36.7, [70]=34.9, [71]=40.9, [72]=44.8, [73]=16.3, [74]=19.15, [75]=37.75, [76]=31.8,
	[77]=55.75, [78]=44.85, [79]=43.8, [80]=39.35, [81]=43.8, [82]=40.9, [83]=35.95, [84]=34.9, [85]=42.75,
	[86]=38.6, [87]=58.8, [88]=37.05, [89]=35.7, [90]=35.6, [91]=21.85, [92]=28.95, [93]=21.85, [94]=37.15,
	[95]=41.95, [96]=15.65, [97]=33.25, [98]=34.9, [99]=28.55, [100]=35.1, [101]=33.5, [102]=21.95,
	[103]=34.05, [104]=35.65, [105]=14.55, [106]=14.55, [107]=31.8, [108]=15.35, [109]=55.5, [110]=35.65,
	[111]=35, [112]=34.95, [113]=34.9, [114]=22.95, [115]=30.85, [116]=23.3, [117]=35.25, [118]=31.9,
	[119]=50.6, [120]=30, [121]=32.05, [122]=30.2, [123]=22.15, [124]=15.25, [125]=22.15, [126]=37.15,
	[183]=14.4, [215]=37.15, [8230]=48.1, [8722]=37.15, [177]=37.15, [10003]=49.15, [8217]=14.35, [8220]=24.75,
	[8221]=25, [8212]=75.1, [8211]=41.9, [8226]=31.4, [169]=42.8,
}
FACE_ADV.display[600] = {
	[32]=14.6, [33]=17.65, [34]=26.2, [35]=37.15, [36]=37.15, [37]=37.15, [38]=46.2, [39]=14.9, [40]=19.15,
	[41]=19.15, [42]=28.1, [43]=37.15, [44]=16.3, [45]=27.95, [46]=15.85, [47]=11, [48]=37.15, [49]=37.15,
	[50]=37.15, [51]=37.15, [52]=37.15, [53]=37.15, [54]=37.15, [55]=37.15, [56]=37.15, [57]=37.15, [58]=15.85,
	[59]=17.65, [60]=37.15, [61]=37.15, [62]=37.15, [63]=29.25, [64]=64.75, [65]=39.75, [66]=40.65, [67]=35.9,
	[68]=42.55, [69]=36.7, [70]=35.1, [71]=40.7, [72]=44.9, [73]=17.85, [74]=19.65, [75]=38.7, [76]=31.55,
	[77]=56.4, [78]=45.55, [79]=43.55, [80]=39.25, [81]=43.55, [82]=41, [83]=36.05, [84]=34.9, [85]=43.15,
	[86]=39.4, [87]=60.5, [88]=37.45, [89]=36.45, [90]=35.45, [91]=22.85, [92]=31.25, [93]=22.85, [94]=37.15,
	[95]=41.5, [96]=16.85, [97]=33.65, [98]=35.55, [99]=29, [100]=35.85, [101]=33.7, [102]=22.95, [103]=34.8,
	[104]=36.25, [105]=16, [106]=16.05, [107]=33.15, [108]=16.8, [109]=55.65, [110]=36.25, [111]=35.15,
	[112]=35.65, [113]=35.5, [114]=23.95, [115]=31.15, [116]=23.75, [117]=36.05, [118]=32.6, [119]=50.95,
	[120]=30.8, [121]=32.65, [122]=30.15, [123]=22.75, [124]=16.7, [125]=22.75, [126]=37.15, [183]=15.85,
	[215]=37.15, [8230]=49.65, [8722]=37.15, [177]=37.15, [10003]=49.15, [8217]=15.8, [8220]=27.4,
	[8221]=27.35, [8212]=74.5, [8211]=41.3, [8226]=30.55, [169]=42.75,
}
FACE_ADV.display[700] = {
	[32]=14.6, [33]=18.6, [34]=27.3, [35]=37.2, [36]=37.2, [37]=37.2, [38]=46.55, [39]=15.85, [40]=20.45,
	[41]=20.45, [42]=28.2, [43]=37.2, [44]=17.45, [45]=27.1, [46]=17, [47]=12, [48]=37.2, [49]=37.2, [50]=37.2,
	[51]=37.2, [52]=37.2, [53]=37.2, [54]=37.2, [55]=37.2, [56]=37.2, [57]=37.2, [58]=17, [59]=18.55,
	[60]=37.2, [61]=37.2, [62]=37.2, [63]=29, [64]=64.6, [65]=39.95, [66]=40.45, [67]=36.05, [68]=42.35,
	[69]=36.8, [70]=35.25, [71]=40.6, [72]=44.95, [73]=19, [74]=20.05, [75]=39.35, [76]=31.35, [77]=56.95,
	[78]=46, [79]=43.3, [80]=39.1, [81]=43.3, [82]=41.15, [83]=36.1, [84]=34.9, [85]=43.4, [86]=40.05,
	[87]=61.75, [88]=37.8, [89]=37, [90]=35.35, [91]=23.6, [92]=33.05, [93]=23.6, [94]=37.2, [95]=41.15,
	[96]=17.8, [97]=33.95, [98]=36.1, [99]=29.35, [100]=36.45, [101]=33.85, [102]=23.7, [103]=35.4, [104]=36.7,
	[105]=17.1, [106]=17.2, [107]=34.2, [108]=17.9, [109]=55.7, [110]=36.7, [111]=35.3, [112]=36.1,
	[113]=36.05, [114]=24.7, [115]=31.35, [116]=24.15, [117]=36.7, [118]=33.05, [119]=51.2, [120]=31.45,
	[121]=33.2, [122]=30.15, [123]=23.2, [124]=17.8, [125]=23.2, [126]=37.2, [183]=17, [215]=37.2,
	[8230]=50.85, [8722]=37.2, [177]=37.2, [10003]=49.15, [8217]=16.85, [8220]=29.4, [8221]=29.15,
	[8212]=73.95, [8211]=40.75, [8226]=29.85, [169]=42.7,
}
FACE_ADV.display[900] = {
	[32]=14.25, [33]=19.25, [34]=36.1, [35]=36.5, [36]=36.5, [37]=44.2, [38]=46.6, [39]=17.65, [40]=20.85,
	[41]=20.85, [42]=27.55, [43]=36.5, [44]=19.2, [45]=23.65, [46]=18.7, [47]=22.5, [48]=36.5, [49]=36.5,
	[50]=36.5, [51]=36.5, [52]=36.5, [53]=36.5, [54]=36.5, [55]=36.5, [56]=36.5, [57]=36.5, [58]=19.1,
	[59]=19.5, [60]=36.5, [61]=36.5, [62]=36.5, [63]=31.4, [64]=68.2, [65]=42.45, [66]=40.3, [67]=35,
	[68]=43.4, [69]=36.45, [70]=34.6, [71]=41.1, [72]=43.5, [73]=19.4, [74]=21.3, [75]=40.45, [76]=32.45,
	[77]=56.75, [78]=45.7, [79]=44.45, [80]=40.65, [81]=44.3, [82]=40.95, [83]=38.35, [84]=34.45, [85]=42.55,
	[86]=39.7, [87]=60.75, [88]=38.7, [89]=39.15, [90]=37.75, [91]=22.65, [92]=36.5, [93]=22.5, [94]=42,
	[95]=39.85, [96]=28.1, [97]=36.95, [98]=37.75, [99]=30.85, [100]=37.85, [101]=36.65, [102]=23.75,
	[103]=37.3, [104]=38.35, [105]=18.6, [106]=18.6, [107]=36.7, [108]=18.6, [109]=57.15, [110]=38.35,
	[111]=37.45, [112]=37.85, [113]=37.85, [114]=24.45, [115]=32.45, [116]=24.65, [117]=38.3, [118]=36.3,
	[119]=52.6, [120]=35.7, [121]=36.25, [122]=33.2, [123]=23.95, [124]=18.95, [125]=23.85, [126]=36.5,
	[183]=17.6, [215]=36.5, [8230]=58.15, [8722]=36.5, [177]=36.5, [10003]=49.15, [8217]=18.25, [8220]=36.1,
	[8221]=35.9, [8212]=70.4, [8211]=37.2, [8226]=25, [169]=39.65,
}
FACE_ADV.body[400] = {
	[32]=21.35, [33]=22.15, [34]=23.25, [35]=53.05, [36]=48.4, [37]=63.1, [38]=53.55, [39]=10.75, [40]=29.45,
	[41]=29.95, [42]=37.1, [43]=48.85, [44]=16.9, [45]=23.8, [46]=22.7, [47]=26.55, [48]=48.4, [49]=48.4,
	[50]=48.4, [51]=48.4, [52]=48.4, [53]=48.4, [54]=48.4, [55]=48.4, [56]=48.4, [57]=48.4, [58]=20.85,
	[59]=18.2, [60]=43.8, [61]=47.3, [62]=45.05, [63]=40.7, [64]=77.4, [65]=56.25, [66]=53.65, [67]=56.1,
	[68]=56.5, [69]=49, [70]=47.65, [71]=58.7, [72]=61.45, [73]=23.45, [74]=47.55, [75]=54.05, [76]=46.35,
	[77]=75.25, [78]=61.45, [79]=59.25, [80]=54.35, [81]=59.25, [82]=53.05, [83]=51.1, [84]=52, [85]=55.9,
	[86]=54.8, [87]=76.45, [88]=54.05, [89]=52.4, [90]=51.6, [91]=22.85, [92]=35.35, [93]=22.85, [94]=36,
	[95]=38.9, [96]=26.65, [97]=46.85, [98]=48.35, [99]=45.1, [100]=48.6, [101]=45.65, [102]=29.9, [103]=48.35,
	[104]=47.45, [105]=20.9, [106]=20.55, [107]=43.7, [108]=20.9, [109]=75.55, [110]=47.55, [111]=49.15,
	[112]=48.35, [113]=49, [114]=29.15, [115]=44.45, [116]=28.15, [117]=47.5, [118]=41.75, [119]=64.75,
	[120]=42.7, [121]=40.8, [122]=42.7, [123]=29.15, [124]=21, [125]=29.15, [126]=58.6, [183]=22.45,
	[215]=45.95, [8230]=57.65, [8722]=49.25, [177]=46.05, [10003]=49.15, [8217]=12.9, [8220]=26.15,
	[8221]=26.45, [8212]=67.3, [8211]=56.55, [8226]=29.05, [169]=67.7,
}
FACE_ADV.body[500] = {
	[32]=21.45, [33]=23.1, [34]=26.45, [35]=52.6, [36]=48.95, [37]=63.3, [38]=55.1, [39]=13.05, [40]=30.05,
	[41]=30.35, [42]=38.05, [43]=48, [44]=18.9, [45]=28.25, [46]=24.05, [47]=24.15, [48]=48.95, [49]=48.95,
	[50]=48.95, [51]=48.95, [52]=48.95, [53]=48.95, [54]=48.95, [55]=48.95, [56]=48.95, [57]=48.95, [58]=22.85,
	[59]=20.5, [60]=43.8, [61]=48.2, [62]=44.85, [63]=41.9, [64]=77.1, [65]=57.4, [66]=54.35, [67]=56.25,
	[68]=56.3, [69]=48.7, [70]=47.35, [71]=58.65, [72]=61.2, [73]=24.3, [74]=47.85, [75]=54.3, [76]=46.6,
	[77]=75.45, [78]=61.15, [79]=59.5, [80]=55.1, [81]=59.5, [82]=53.75, [83]=52, [84]=52.85, [85]=56.15,
	[86]=55.75, [87]=75.8, [88]=54.55, [89]=53.15, [90]=51.85, [91]=23.6, [92]=36, [93]=23.6, [94]=36.8,
	[95]=38.85, [96]=27.75, [97]=46.6, [98]=48.5, [99]=45.1, [100]=48.6, [101]=46.25, [102]=30.55, [103]=48.85,
	[104]=47.85, [105]=22, [106]=21.6, [107]=44.95, [108]=22, [109]=75, [110]=47.9, [111]=49.05, [112]=48.5,
	[113]=48.9, [114]=30.3, [115]=44.45, [116]=28.65, [117]=47.85, [118]=42.6, [119]=64.05, [120]=43.35,
	[121]=41.95, [122]=43.35, [123]=28.9, [124]=21.6, [125]=28.9, [126]=57.25, [183]=24.3, [215]=45.95,
	[8230]=60.85, [8722]=48.6, [177]=46.2, [10003]=49.15, [8217]=17.2, [8220]=31.65, [8221]=31.95,
	[8212]=66.65, [8211]=55.6, [8226]=30.1, [169]=67.5,
}
FACE_ADV.body[700] = {
	[32]=21.5, [33]=23.45, [34]=26.2, [35]=51.35, [36]=49.45, [37]=63.65, [38]=56.6, [39]=12.45, [40]=30.3,
	[41]=30.4, [42]=39.05, [43]=47.05, [44]=21.05, [45]=33.45, [46]=25.05, [47]=22.3, [48]=49.45, [49]=49.45,
	[50]=49.45, [51]=49.45, [52]=49.45, [53]=49.45, [54]=49.45, [55]=49.45, [56]=49.45, [57]=49.45, [58]=24.35,
	[59]=22.6, [60]=43.85, [61]=49.35, [62]=44.55, [63]=42.9, [64]=77.15, [65]=58.05, [66]=55, [67]=56.4,
	[68]=56.05, [69]=48.5, [70]=47.25, [71]=58.7, [72]=60.9, [73]=25.15, [74]=48.15, [75]=54.7, [76]=46.7,
	[77]=75.5, [78]=60.85, [79]=59.5, [80]=55.6, [81]=59.5, [82]=55, [83]=53, [84]=53.9, [85]=56.75,
	[86]=56.35, [87]=75.4, [88]=54.8, [89]=53.95, [90]=52.25, [91]=23.95, [92]=36.35, [93]=23.95, [94]=37.7,
	[95]=38.5, [96]=28.5, [97]=46.2, [98]=48.55, [99]=44.95, [100]=48.6, [101]=46.6, [102]=30.9, [103]=49.2,
	[104]=48.25, [105]=22.85, [106]=22.4, [107]=46.05, [108]=22.85, [109]=74.6, [110]=48.3, [111]=48.75,
	[112]=48.55, [113]=48.7, [114]=31.45, [115]=44.35, [116]=29.15, [117]=48.25, [118]=43.6, [119]=63.35,
	[120]=43.85, [121]=43.3, [122]=43.85, [123]=28.45, [124]=21.8, [125]=28.45, [126]=55.9, [183]=26,
	[215]=45.8, [8230]=63.75, [8722]=47.9, [177]=46.3, [10003]=49.2, [8217]=18.3, [8220]=33.5, [8221]=33.75,
	[8212]=65.8, [8211]=54.45, [8226]=31, [169]=67.6,
}
FACE_ADV.body[900] = {
	[32]=21.45, [33]=23.8, [34]=25.85, [35]=50.1, [36]=49.9, [37]=63.95, [38]=58.1, [39]=11.8, [40]=30.4,
	[41]=30.35, [42]=40.05, [43]=46.05, [44]=23.25, [45]=38.75, [46]=26.05, [47]=20.35, [48]=49.9, [49]=49.9,
	[50]=49.9, [51]=49.9, [52]=49.9, [53]=49.9, [54]=49.9, [55]=49.9, [56]=49.9, [57]=49.9, [58]=25.9,
	[59]=24.85, [60]=43.95, [61]=50.45, [62]=44.2, [63]=43.9, [64]=77.2, [65]=58.75, [66]=55.6, [67]=56.55,
	[68]=55.7, [69]=48.25, [70]=47.15, [71]=58.7, [72]=60.55, [73]=26, [74]=48.45, [75]=55.15, [76]=46.7,
	[77]=75.55, [78]=60.5, [79]=59.5, [80]=56.1, [81]=59.5, [82]=56.2, [83]=53.95, [84]=54.9, [85]=57.3,
	[86]=56.95, [87]=74.9, [88]=55.05, [89]=54.8, [90]=52.55, [91]=24.3, [92]=36.75, [93]=24.3, [94]=38.55,
	[95]=38.05, [96]=29.25, [97]=45.75, [98]=48.5, [99]=44.8, [100]=48.5, [101]=46.9, [102]=31.2, [103]=49.6,
	[104]=48.65, [105]=23.7, [106]=23.25, [107]=47.15, [108]=23.7, [109]=74.25, [110]=48.6, [111]=48.4,
	[112]=48.5, [113]=48.45, [114]=32.65, [115]=44.15, [116]=29.6, [117]=48.6, [118]=44.55, [119]=62.6,
	[120]=44.35, [121]=44.65, [122]=44.35, [123]=28, [124]=22, [125]=28, [126]=54.5, [183]=27.65, [215]=45.6,
	[8230]=66.8, [8722]=47.15, [177]=46.4, [10003]=49.15, [8217]=19.45, [8220]=35.35, [8221]=35.6,
	[8212]=64.85, [8211]=53.3, [8226]=31.85, [169]=67.65,
}
-- END GENERATED FACE METRICS --

-- the faces' tables: Rubik's are em/1000 of its own em (= TextSize / 1.185), the others px at TextSize 100
FACES.body.adv = FACE_ADV.body
-- (both faces' figures are tabular already: every digit as wide as the "0")
FACES.body.tnum = { [400] = 48.4, [500] = 48.95, [700] = 49.45, [900] = 49.9 }
FACES.display.adv = FACE_ADV.display
FACES.display.tnum = { [400] = 37.15, [600] = 37.15, [700] = 37.2, [900] = 36.5 }
FACES.rubik.adv = ADV
FACES.rubik.tnum = TNUM
local RUBIK_UNIT = 100 / (1000 * 1.185)

-- Pair kerning (tools/uikit/make_kern.py -> UIKern.luau): Godot shaped letter-spaced text with the
-- font's kerning (HarfBuzz), so the per-glyph renderer applies the same pairs ("MULTIPLAYER": L|T).
local KERN_SRC: any = require("./UIKern")
local KERN: { [number]: { [number]: number } } = {}

local function kern_table(weight: number): { [number]: number }
	local w = math.clamp(weight, 400, 900)
	local t = KERN[w]
	if t ~= nil then
		return t
	end
	t = {}
	local src = if type(KERN_SRC) == "table" then KERN_SRC[w] else nil
	if type(src) == "string" then
		for i = 1, #src - 5, 6 do
			local a, b = string.byte(src, i, i + 1)
			local v = tonumber(string.sub(src, i + 2, i + 5))
			if v ~= nil then
				t[a * 128 + b] = v
			end
		end
	end
	KERN[w] = t
	return t
end

--- Pair kerning between code points `a` and `b` in em/1000 at `weight` (0 when none).
function UITheme.kern(a: number, b: number, weight: number?): number
	if a < 32 or a > 127 or b < 32 or b > 127 then
		return 0
	end
	return kern_table(snap_weight(weight))[a * 128 + b] or 0
end

--- Kerning table of a face at a kit weight, or nil (only Rubik's pairs are known: UIKern).
local function face_kern(face: string, weight: number): { [number]: number }?
	local F = face_def(face)
	if not F.kern then
		return nil
	end
	return kern_table(F.weights[snap_weight(weight)] or 400)
end

--- Advance of code point `cp` in px at TextSize 100 from a face's table (nil when it has no entry).
local function table_adv(face: string, w: number, cp: number, tabular: boolean?): number?
	local F = face_def(face)
	local unit = if face == "rubik" then RUBIK_UNIT else 1
	if tabular and cp >= 48 and cp <= 57 and F.tnum ~= nil then
		local tn = F.tnum[w]
		if tn ~= nil then
			return tn * unit
		end
	end
	local t = if F.adv ~= nil then F.adv[w] else nil
	local a = if t ~= nil then t[cp] else nil
	return if a ~= nil then a * unit else nil
end

--- Exact width in px at TextSize 100 from a face's own advances (tabular digits optional), or nil
--- when a character is not in its table. Proportional Rubik text includes its pair kerning (tabular
--- templates do not: fixed-width number boxes, like the original's tnum shaping).
local function table_width(text: string, weight: number, tabular: boolean?, face: string?): number?
	local fk = face or "body"
	local w = UITheme.face_weight(weight, fk)
	if fk == "rubik" then
		w = math.clamp(w, 400, 900)
	end
	local kt = if tabular then nil else face_kern(fk, weight)
	local t = 0
	local prev = -1
	for _, cp in utf8.codes(text) do
		local a = table_adv(fk, w, cp, tabular)
		if a == nil then
			return nil
		end
		t += a
		if kt ~= nil and prev >= 32 and prev < 128 and cp < 128 then
			t += (kt[prev * 128 + cp] or 0) * RUBIK_UNIT
		end
		prev = cp
	end
	return t
end

local _measure_label: any = nil
local _fonts_ready = false
local _cache: { [string]: number } = {}
local _cache_n = 0

local function measure_label(): any
	if _measure_label ~= nil or not IS_ROBLOX then
		return _measure_label
	end
	local holder = Instance.new("ScreenGui")
	holder.Name = "AirfrontTextMeasure"
	holder.Enabled = false
	holder.ResetOnSpawn = false
	local l = Instance.new("TextLabel")
	l.Name = "Measure"
	l.Visible = false
	l.TextWrapped = false
	l.RichText = false
	l.Size = UDim2.fromOffset(100000, 100000)
	l.Parent = holder
	local ok, pg = pcall(function()
		local lp = game:GetService("Players").LocalPlayer
		return if lp ~= nil then lp:FindFirstChildOfClass("PlayerGui") else nil
	end)
	holder.Parent = if ok and pg ~= nil then pg else game:GetService("StarterGui")
	_measure_label = l
	return l
end

--- Load the faces (yields). Call once at startup before building UI; afterwards all text metrics are
--- exact and synchronous.
-- Width of "aaaaaaaaaa" / 10 at TextSize 100 per face and real weight once the face is really loaded
-- (Roblox draws a fallback font until it is): used to verify the load. Measured in Studio 2026-12-03.
-- (a style preset with other faces clears this and lists its faces with no `want`: init() asks
-- TextService for their width, which waits for the real face)
local PROBE_A: { { face: string, w: number, want: number? } } = {
	{ face = "body", w = 400, want = 46.85 },
	{ face = "body", w = 500, want = 46.6 },
	{ face = "body", w = 700, want = 46.2 },
	{ face = "display", w = 400, want = 33.25 },
	{ face = "display", w = 600, want = 33.65 },
	{ face = "display", w = 700, want = 33.95 },
	{ face = "display", w = 900, want = 36.95 },
}
local _init_running = false

--- Fired once the faces are loaded and text metrics become exact (Widgets re-lays out every tree
--- then). UITheme.init() may be called by the app at startup (recommended: it yields ~1-2 s once);
--- if it is not, the kit starts it in the background on the first measurement and uses the tables /
--- approximate metrics until it completes -- never caching them.
UITheme.fonts_loaded = nil :: any

local function real_font(face: string, w: number): any
	local F = face_def(face)
	if F.family ~= nil then
		return Font.new(F.family, WEIGHT_ENUM[w])
	end
	return Font.fromId(F.id :: number, WEIGHT_ENUM[w])
end

local function probe_ok(): boolean
	local l = measure_label()
	if l == nil then
		return false
	end
	for _, p in PROBE_A do
		l.FontFace = real_font(p.face, p.w)
		l.TextSize = 100
		l.TextWrapped = false
		l.Size = UDim2.fromOffset(1000000, 100000)
		l.Text = ""
		l.Text = "aaaaaaaaaa"
		if p.want ~= nil and math.abs(l.TextBounds.X / 10 - p.want) > 1.0 then
			return false
		end
	end
	return true
end

--- Load the faces (yields). Afterwards all text metrics are exact and synchronous.
function UITheme.init()
	if _fonts_ready or not IS_ROBLOX then
		return
	end
	if _init_running then
		while _init_running do
			task.wait()
		end
		return
	end
	_init_running = true
	local TS = game:GetService("TextService")
	for attempt = 1, 20 do
		for _, p in PROBE_A do
			local q = Instance.new("GetTextBoundsParams")
			q.Text = if p.want == nil then "aaaaaaaaaa" else "a0"
			q.Font = real_font(p.face, p.w)
			q.Size = if p.want == nil then 100 else 20
			local ok, b = pcall(function()
				return TS:GetTextBoundsAsync(q)
			end)
			if p.want == nil and ok and typeof(b) == "Vector2" and b.X > 0 then
				p.want = b.X / 10
			end
		end
		measure_label()
		if probe_ok() then
			break
		end
		if attempt == 20 and IS_ROBLOX and game:GetService("RunService"):IsStudio() then
			-- (live: a slow font download, nothing to act on — it filled the error report)
			warn("[UITheme] font metrics could not be verified; text layout may be approximate")
		end
		task.wait(0.25)
	end
	_fonts_ready = true
	_init_running = false
	table.clear(_cache)
	_cache_n = 0
	if UITheme.fonts_loaded ~= nil then
		UITheme.fonts_loaded:Fire()
	end
end

function UITheme.fonts_ready(): boolean
	return _fonts_ready
end

--- Raw width in render px of `text` at Roblox TextSize `ts` and `weight` (kerning included).
UITheme.REF_TS = 100

--- Width of `text` at Roblox TextSize REF_TS (100) in `weight` and `face` (body when nil), kerning
--- included (cached). Large sizes are free of the small-size advance rounding, so scaling this down
--- gives the font's true (Godot-like, fractional) advances.
function UITheme.measure_ref(text: string, weight: number, face: string?): number
	if text == "" then
		return 0
	end
	local fk = face or "body"
	local w = snap_weight(weight)
	local key = fk .. w .. "|" .. text
	local v = _cache[key]
	if v ~= nil then
		return v
	end
	local l = if _fonts_ready then measure_label() else nil
	if l ~= nil then
		l.FontFace = UITheme.face_font(w, fk)
		l.TextSize = UITheme.REF_TS
		l.TextWrapped = false
		l.Size = UDim2.fromOffset(1000000, 100000)
		-- Roblox sometimes returns a stale TextBounds (e.g. a trailing "r" missing) when the text
		-- changes from a prefix of itself; clearing it first always gives the right value.
		-- (this fork) TextBounds leaves out trailing spaces: measure with a bar after them, then
		-- take the bar off (a word's pen positions: "EVERY " must end after its space)
		local probe = if string.find(text, "%s$") then text .. "I" else text
		l.Text = ""
		l.Text = probe
		v = l.TextBounds.X
		if probe ~= text then
			l.Text = ""
			l.Text = "I"
			v = (v :: number) - l.TextBounds.X
		end
	else
		-- fonts not loaded yet: the face's table (or a guess), not cached; load in the background
		if IS_ROBLOX and not _init_running then
			task.spawn(UITheme.init)
		end
		local tw = table_width(text, w, false, fk)
		if tw ~= nil then
			return tw
		end
		return approx_width(text, UITheme.REF_TS / face_def(fk).ts_em, w)
	end
	if _cache_n > 4000 then
		table.clear(_cache)
		_cache_n = 0
	end
	_cache[key] = v
	_cache_n += 1
	return v :: number
end

--- (this fork) Width in render px of `text` as Roblox draws it at TextSize `ts` (cached), or nil before
--- the faces are loaded. Roboto and Titillium round their advances at small sizes (a 12 px Roboto
--- line is ~6 % wider than its TextSize-100 width scaled down; Rubik's was not), so a label in these
--- faces must be at least this wide or its text runs out of its box.
function UITheme.measure_at(text: string, weight: number, face: string, ts: number): number?
	if text == "" then
		return 0
	end
	local l = if _fonts_ready then measure_label() else nil
	if l == nil then
		return nil
	end
	local w = snap_weight(weight)
	local key = "at|" .. face .. w .. "|" .. ts .. "|" .. text
	local v = _cache[key]
	if v ~= nil then
		return v
	end
	l.FontFace = UITheme.face_font(w, face)
	l.TextSize = ts
	l.TextWrapped = false
	l.Size = UDim2.fromOffset(1000000, 100000)
	local probe = if string.find(text, "%s$") then text .. "I" else text
	l.Text = ""
	l.Text = probe
	v = l.TextBounds.X
	if probe ~= text then
		l.Text = ""
		l.Text = "I"
		v = (v :: number) - l.TextBounds.X
	end
	if _cache_n > 4000 then
		table.clear(_cache)
		_cache_n = 0
	end
	_cache[key] = v
	_cache_n += 1
	return v
end

--- Width in render px of `text` at Roblox TextSize `ts` (true advances, see measure_ref).
function UITheme.measure_px(text: string, ts: number, weight: number, face: string?): number
	return UITheme.measure_ref(text, weight, face) * ts / UITheme.REF_TS
end

--- Height in logical px of `text` wrapped at `width` logical px (autowrap labels).
function UITheme.wrapped_height(text: string, size: number, weight: number, width: number, face: string?): number
	return UITheme.line_height(size) * UITheme.wrapped_lines(text, size, weight, width, face)
end

--- Number of lines `text` takes when word-wrapped at `width` logical px. `face`: the label's face
--- (nil: by weight, as a Label picks it).
function UITheme.wrapped_lines(text: string, size: number, weight: number, width: number, face: string?): number
	local fk = UITheme.face_of(weight, face)
	local ts = UITheme.text_size(size, fk)
	local s = UITheme.scale
	if text == "" then
		return 1
	end
	local l = if _fonts_ready then measure_label() else nil
	if l == nil then
		local wpx = table_width(text, snap_weight(weight), false, fk)
		local w = if wpx ~= nil
			then wpx * ts / UITheme.REF_TS / s
			else approx_width(text, ts / face_def(fk).ts_em, snap_weight(weight)) / s
		return math.max(1, math.ceil(w / math.max(width, 1)))
	end
	local key = "wrap|" .. fk .. snap_weight(weight) .. "|" .. ts .. "|" .. math.floor(width * s) .. "|" .. text
	local v = _cache[key]
	if v == nil then
		-- (this fork) never fewer lines than the one-line width needs: right after a face has loaded
		-- (a style preset's faces can arrive after the UI is built) Roblox answered a wrapped label with
		-- one line's height, and the panel kept that size (the party panel's hint ran under its button)
		local need = 1
		if not string.find(text, "\n", 1, true) then
			need = math.ceil(UITheme.measure_text(text, size, weight, 0, false, fk) / math.max(width, 1) - 0.02)
		end
		l.FontFace = UITheme.face_font(weight, fk)
		l.TextSize = ts
		l.LineHeight = 1
		l.TextWrapped = true
		l.Size = UDim2.fromOffset(math.max(1, math.floor(width * s)), 100000)
		l.Text = ""
		l.Text = text
		v = math.max(1, need, math.floor(l.TextBounds.Y / ts + 0.5))
		l.TextWrapped = false
		_cache[key] = v
		_cache_n += 1
	end
	return v :: number
end

--- Width in logical px of `text` rendered like a kit Label: the face (`face`, or by weight as a Label
--- picks it) at `size` / `weight`, `spacing` px after every glyph, `tabular` digits (each digit in a
--- cell of the face's tabular width, no kerning).
function UITheme.measure_text(
	text: string,
	size: number,
	weight: number?,
	spacing: number?,
	tabular: boolean?,
	face: string?
): number
	local w = weight or 500
	local fk = UITheme.face_of(w, face)
	-- design-space px: layout widths do not depend on the render scale / TextSize rounding
	local k = size * face_def(fk).ts_em / UITheme.REF_TS
	local px
	-- Tabular templates ("888.8M"): the face's own advances + its tabular digit width (exact, what
	-- Godot's tnum shaping gives). Other text: Roblox's kerned width at TextSize 100, scaled; the
	-- table when fonts are not loaded / Lune. (letter-spaced text renders per glyph from the same
	-- table, so it measures from it too)
	local exact = if tabular or (spacing or 0) ~= 0 or not _fonts_ready
		then table_width(text, snap_weight(w), tabular, fk)
		else nil
	if exact ~= nil then
		px = exact * k
	elseif tabular then
		local dw = UITheme.measure_ref("0", w, fk) * UITheme.TNUM_RATIO
		px = 0
		for _, cp in utf8.codes(text) do
			if cp >= 48 and cp <= 57 then
				px += dw
			else
				px += UITheme.measure_ref(utf8.char(cp), w, fk)
			end
		end
		px *= k
	else
		px = UITheme.measure_ref(text, w, fk) * k
	end
	-- (this fork) never narrower than Roblox draws it at the label's real TextSize (see measure_at;
	-- letter-spaced text is drawn glyph by glyph at the table's pens, so it keeps the table width)
	if fk ~= "rubik" and (spacing or 0) == 0 and _fonts_ready and UITheme.scale > 0 then
		local real = UITheme.measure_at(text, w, fk, UITheme.text_size(size, fk))
		if real ~= nil then
			px = math.max(px, real / UITheme.scale)
		end
	end
	local sp = (spacing or 0) * face_def(fk).spacing
	if sp ~= 0 then
		px += sp * math.max(0, utf8.len(text) or 0)
	end
	return math.ceil(px - 0.01)
end

--- Advance in render px of one character at Roblox TextSize `ts` (the face's own advances;
--- `tabular` digits take the tabular width). Used for tabular glyph layout.
function UITheme.char_adv_px(ch: string, ts: number, weight: number, tabular: boolean?, face: string?): number
	local fk = UITheme.face_of(weight, face)
	local w = UITheme.face_weight(weight, fk)
	if fk == "rubik" then
		w = math.clamp(w, 400, 900)
	end
	local cp = utf8.codepoint(ch)
	local a = table_adv(fk, w, cp, tabular)
	if a ~= nil then
		return a * ts / UITheme.REF_TS
	end
	return UITheme.measure_px(ch, ts, weight, fk)
end

--- GDScript text_width(template, size, weight = 700): width in logical px of `template` with tabular
--- digits (templates like "888.8M" size fixed-width number boxes), in the face a Label of that weight
--- draws in (or `face`).
function UITheme.text_width(template: string, size: number, weight: number?, spacing: number?, face: string?): number
	return UITheme.measure_text(template, size, weight or 700, spacing, true, face)
end

--- Pen positions (render px, fractional) of every glyph of `text` at TextSize `ts`: {x0, x1, ...}
--- (1-based, one per UTF-8 character) and the total advance. From the face's own advances (plus
--- Rubik's pair kerning, like HarfBuzz shaped the original; Roblox's TextBounds of prefixes is not
--- reliable).
function UITheme.glyph_positions(text: string, ts: number, weight: number, face: string?): ({ number }, number)
	local fk = UITheme.face_of(weight, face)
	local xs = {}
	local x = 0
	local kt = face_kern(fk, weight)
	local prev = -1
	for _, cp in utf8.codes(text) do
		if kt ~= nil and prev >= 32 and prev < 128 and cp < 128 then
			local k = kt[prev * 128 + cp]
			if k ~= nil then
				x += k * RUBIK_UNIT * ts / UITheme.REF_TS
			end
		end
		table.insert(xs, x)
		x += UITheme.char_adv_px(utf8.char(cp), ts, weight, false, fk)
		prev = cp
	end
	return xs, x
end

-- =============================================================================================
-- Scale
-- =============================================================================================

UITheme.DESIGN_W = 1600
UITheme.DESIGN_H = 900

--- UI scale for a viewport (render px). The original laid the HUD out in logical px on a 1600x900
--- design (Airship desktop); desktop screens scale that design to fit (1920x1080 -> 1.2,
--- 1366x768 -> 0.853, clamped to [0.75, 2.5]). Touch devices (phones / tablets) keep 1:1 points
--- like the original (so the phone layout rules apply) and only scale up on very large screens.
function UITheme.ui_scale(viewport: Vector2, touch_device: boolean?): number
	local s = math.min(viewport.X / UITheme.DESIGN_W, viewport.Y / UITheme.DESIGN_H)
	if touch_device then
		return math.clamp(s, 1.0, 2.0)
	end
	return math.clamp(s, 0.75, 2.5)
end

function UITheme.set_scale(s: number)
	UITheme.scale = s
end

-- =============================================================================================
-- Icons
-- =============================================================================================

local _icons: any = nil

--- Asset id of a white UI glyph (assets/icons/ui, assets/ui, "hud_*", "app_icon"), or nil when
--- the assets manifest does not have it (callers degrade gracefully: no icon).
--- Icons every Roblox client ships (rbxasset textures, white: tint with ImageColor3).
UITheme.BUILTIN_ICONS = {
	robux = "rbxasset://textures/ui/common/robux@3x.png",
}

local _crate_art: any = nil
--- The cosmetic crate's 2D art (Assets/CrateArt: white masks; the chest itself is 3D, ChestView).
function UITheme.crate_art(): any
	if _crate_art == nil then
		_crate_art = {}
		local ok, m = pcall(function()
			if IS_ROBLOX then
				return require((game:GetService("ReplicatedStorage"):WaitForChild("Airfront") :: any).Assets.CrateArt) :: any
			end
			return (require :: any)("../../shared/Assets/CrateArt")
		end)
		if ok and type(m) == "table" then
			_crate_art = m
		end
	end
	return _crate_art
end

function UITheme.icon(icon_name: string): string?
	local builtin = UITheme.BUILTIN_ICONS[icon_name]
	if builtin ~= nil then
		return builtin
	end
	if icon_name == "crate" then
		return UITheme.crate_art().icon
	end
	if _icons == nil then
		_icons = {}
		if IS_ROBLOX then
			local ok, m = pcall(function()
				local rs = game:GetService("ReplicatedStorage")
				local assets = (rs:WaitForChild("Airfront") :: any):FindFirstChild("Assets")
				local mod = assets and assets:FindFirstChild("UiIcons")
				return if mod then require(mod) :: any else nil
			end)
			if ok and type(m) == "table" then
				_icons = table.clone(m)
			end
			-- the Arsenal's glyphs (Assets/ArsenalArt.ui: artillery, mega, star, lock...)
			local ok2, a = pcall(function()
				local rs = game:GetService("ReplicatedStorage")
				local assets = (rs:WaitForChild("Airfront") :: any):FindFirstChild("Assets")
				local mod = assets and assets:FindFirstChild("ArsenalArt")
				return if mod then require(mod) :: any else nil
			end)
			if ok2 and type(a) == "table" and type(a.ui) == "table" then
				for k, v in a.ui do
					if _icons[k] == nil then
						_icons[k] = v
					end
				end
			end
			-- the structures' and units' glyphs as the map draws them (Assets/MapSprites.ui: city, port,
			-- warship, atom...), over the ones above, so the build bar and the menus show what the map
			-- shows (2026-10-25)
			local ok3, s = pcall(function()
				local rs = game:GetService("ReplicatedStorage")
				local assets = (rs:WaitForChild("Airfront") :: any):FindFirstChild("Assets")
				local mod = assets and assets:FindFirstChild("MapSprites")
				return if mod then require(mod) :: any else nil
			end)
			if ok3 and type(s) == "table" and type(s.ui) == "table" then
				for k, v in s.ui do
					_icons[k] = v
				end
			end
		else
			local ok, m = pcall(function()
				return (require :: any)("../../shared/Assets/UiIcons")
			end)
			if ok and type(m) == "table" then
				_icons = m
			end
		end
	end
	local id = _icons[icon_name]
	return if type(id) == "string" and id ~= "" then id else nil
end

-- =============================================================================================
-- Colours by meaning
-- =============================================================================================

function UITheme.msg_color(category: number): Color3
	local D = Defs()
	local good, bad, alert, alliance = 1, 2, 3, 4
	if D then
		good, bad, alert, alliance = D.MSG_GOOD, D.MSG_BAD, D.MSG_ALERT, D.MSG_ALLIANCE
	end
	if category == good then
		return UITheme.GREEN
	elseif category == bad then
		return UITheme.ORANGE
	elseif category == alert then
		return UITheme.RED
	elseif category == alliance then
		return UITheme.VIOLET
	end
	return UITheme.CYAN
end

function UITheme.msg_icon(category: number): string
	local D = Defs()
	local good, bad, alert, alliance = 1, 2, 3, 4
	if D then
		good, bad, alert, alliance = D.MSG_GOOD, D.MSG_BAD, D.MSG_ALERT, D.MSG_ALLIANCE
	end
	if category == good then
		return "crown"
	elseif category == bad then
		return "attack"
	elseif category == alert then
		return "target"
	elseif category == alliance then
		return "alliance"
	end
	return "info"
end

--- A readable UI variant of a nation colour (lifted when very dark). Accepts Color3 / RGBA8 int.
function UITheme.owner_ui_color(col: any): Color3
	local c = UITheme.color3(col)
	local l = UITheme.luminance(c)
	if l < 0.32 then
		return UITheme.lerp(c, UITheme.WHITE, 0.32 - l + 0.1)
	end
	return c
end

-- =============================================================================================
-- Style factories (StyleBoxFlat equivalents, drawn by Widgets)
-- =============================================================================================

export type Style = {
	kind: string, -- "flat" | "empty"
	bg: RGBA,
	radius: number,
	border: RGBA,
	bw: number,
	bw_bottom: number?, -- extra bottom border ("lip")
	mh: number,
	mv: number,
	margin: { number }?, -- explicit content margins {left, top, right, bottom}
	draw_center: boolean,
	shadow: { size: number, alpha: number, offset_y: number }?,
	-- (this fork; Widgets.StyleView)
	ow: number?, -- an outline this wide (logical px) around the whole shape, lip included
	outline: RGBA?, -- its colour
	dy: number?, -- the face drawn this far down (a pressed token: the lip shrinks under it)
}

function UITheme.flat(bg: any, radius: number?, border: any?, bw: number?, mh: number?, mv: number?): Style
	return {
		kind = "flat",
		bg = UITheme.to_rgba(bg),
		radius = radius or UITheme.R_MD,
		border = if border ~= nil then UITheme.to_rgba(border) else UITheme.CLEAR,
		bw = bw or 0,
		mh = mh or 0,
		mv = mv or 0,
		draw_center = true,
	}
end

function UITheme.empty_box(mh: number?, mv: number?): Style
	return {
		kind = "empty",
		bg = UITheme.CLEAR,
		radius = 0,
		border = UITheme.CLEAR,
		bw = 0,
		mh = mh or 0,
		mv = mv or 0,
		draw_center = false,
	}
end

function UITheme.shadow_box(radius: number, size: number?, alpha: number?, offset_y: number?): Style
	local s = UITheme.empty_box()
	s.kind = "flat"
	s.radius = radius
	s.shadow = { size = size or 18, alpha = alpha or 0.45, offset_y = offset_y or 6.0 }
	return s
end

--- Copy of a style (StyleBoxFlat.duplicate()).
function UITheme.dup(s: Style): Style
	local t = table.clone(s) :: any
	if s.margin then
		t.margin = table.clone(s.margin)
	end
	if s.shadow then
		t.shadow = table.clone(s.shadow)
	end
	return t
end

--- Content margins of a style: left, top, right, bottom.
function UITheme.margins(s: Style?): (number, number, number, number)
	if s == nil then
		return 0, 0, 0, 0
	end
	if s.margin then
		return s.margin[1], s.margin[2], s.margin[3], s.margin[4]
	end
	return s.mh, s.mv, s.mh, s.mv
end

--- (this fork) The style preset's treatment of a control style whose face is `face` (UITheme.BUTTON): a
--- darker bottom lip (`pressed`: the face sinks into it), a top-half gloss, a pattern. Faint faces
--- (washes, ghosts, tints under 0.5) stay as they are; the console adds nothing.
function UITheme.treat(s: Style, face: any, pressed: boolean?): Style
	local B = UITheme.BUTTON
	local f = UITheme.to_rgba(face)
	if f.alpha < 0.5 then
		return s
	end
	local x = s :: any
	if (B.lip or 0) > 0 then
		x.bw_bottom = B.lip
		x.border = UITheme.to_rgba(UITheme.lerp(f.color, UITheme.BLACK, B.lip_k or 0.45))
		x.bw = 0
		if pressed then
			x.dy = math.max(0, B.lip - 1)
		end
	end
	if (B.gloss or 0) > 0 then
		x.gloss = B.gloss
	end
	if B.texture ~= nil and (B.tex_alpha or 0) > 0 then
		x.texture = B.texture
		x.tex_alpha = B.tex_alpha
	end
	return s
end

--- (this fork) A console control: a flat face with a 1 px edge and small sharp corners.
function UITheme.control(face: any, edge: any?, radius: number?, mh: number?, mv: number?): Style
	return UITheme.treat(
		UITheme.flat(face, radius or UITheme.R_MD, if edge ~= nil then edge else UITheme.EDGE, 1, mh or 16.0, mv or 8.0),
		face
	)
end

--- (kept for callers of the earlier pass) a control; the lip and outline are ignored now.
function UITheme.token(face: any, _lip: any?, radius: number?, mh: number?, mv: number?, _outline: any?): Style
	return UITheme.control(face, nil, radius, mh, mv)
end

--- (kept for callers of the earlier pass) the same control pressed: `face` as its fill.
function UITheme.token_pressed(st: Style, face: any?): Style
	local p = UITheme.dup(st)
	if face ~= nil then
		p.bg = UITheme.to_rgba(face)
	end
	return p
end

--- A small panel: the solid slate with its hairline edge (Panel stylebox for cards and rows).
function UITheme.card(bg: any?, radius: number?, mh: number?, mv: number?): Style
	local s = UITheme.flat(if bg ~= nil then bg else UITheme.GLASS_SOLID, radius or UITheme.R_MD, UITheme.EDGE, 1, mh, mv)
	local lip = UITheme.PANEL.card_lip or 0
	if lip > 0 and s.bg.alpha >= 0.5 then
		s.bw_bottom = lip
		s.border = UITheme.to_rgba(UITheme.lerp(s.bg.color, UITheme.BLACK, 0.5))
	end
	return s
end

--- (this fork) The hub bar's tiles in a preset with `BUTTON.tiles` (raised faces with a lip in the
--- tile's own colour), nil otherwise: state -> style, for Button:add_theme_stylebox_override.
function UITheme.tile_styles(color: any): { [string]: Style }?
	local B = UITheme.BUTTON
	if not B.tiles then
		return nil
	end
	local lip = if (B.lip or 0) > 0 then B.lip else 3
	local edge = UITheme.to_rgba(UITheme.color3(color))
	local function one(face: any, dy: number): Style
		local s = UITheme.flat(face, UITheme.R_LG, nil, 0, 8.0, 6.0) :: any
		s.bw_bottom = lip
		s.border = edge
		s.dy = dy
		if (B.gloss or 0) > 0 then
			s.gloss = B.gloss
		end
		if B.texture ~= nil and (B.tex_alpha or 0) > 0 then
			s.texture = B.texture
			s.tex_alpha = B.tex_alpha
		end
		return s
	end
	return {
		normal = one(UITheme.RAISED, 0),
		hover = one(UITheme.RAISED_HI, 0),
		pressed = one(UITheme.RAISED_LO, lip - 1),
		hover_pressed = one(UITheme.RAISED_LO, lip - 1),
		disabled = UITheme.flat(UITheme.c(UITheme.RAISED, 0.5), UITheme.R_LG, nil, 0, 8.0, 6.0),
	}
end

-- =============================================================================================
-- Theme (button variations: normal / hover / pressed / hover_pressed / disabled styles + colours)
-- =============================================================================================

local _theme: any = nil

--- One variation: `face` / `hover` / `press` fills with `edge` / `edge_hi` hairlines, text `fg`.
local function console_styles(
	t: any,
	typ: string,
	face: any,
	hover: any,
	press: any,
	edge: any,
	edge_hi: any,
	fg: Color3,
	weight: number,
	radius: number?,
	mh: number?,
	mv: number?
)
	local r = radius or UITheme.R_MD
	local m = mh or 16.0
	local mvv = mv or 8.0
	local n = UITheme.treat(UITheme.flat(face, r, edge, 1, m, mvv), face)
	local h = UITheme.treat(UITheme.flat(hover, r, edge_hi, 1, m, mvv), hover)
	local p = UITheme.treat(UITheme.flat(press, r, edge_hi, 1, m, mvv), press, true)
	local d = UITheme.flat(UITheme.rgba(1, 1, 1, 0.03), r, UITheme.LINE, 1, m, mvv)
	local v = {
		styles = { normal = n, hover = h, pressed = p, hover_pressed = p, disabled = d },
		colors = {
			font_color = fg,
			font_hover_color = fg,
			font_pressed_color = fg,
			font_hover_pressed_color = fg,
			font_disabled_color = UITheme.c(UITheme.TEXT_3, 0.8),
			icon_normal_color = fg,
			icon_hover_color = fg,
			icon_pressed_color = fg,
			icon_hover_pressed_color = fg,
			icon_disabled_color = UITheme.c(UITheme.TEXT_3, 0.8),
		},
		font_weight = weight,
		font_spacing = 0,
		font_size = 15,
		h_separation = 10,
		-- button labels are display text (Titillium Web)
		font_face = "display",
	}
	t[typ] = v
	return v
end

--- Button variations (GDScript theme(): PrimaryButton, GlassButton, GhostButton, DangerButton,
--- ChipButton). This fork: console controls (flat slate faces, 1 px hairline edges that light up in the
--- accent under the pointer, small sharp corners, labels in the display face); plus CloseButton.
function UITheme.theme(): any
	if _theme ~= nil then
		return _theme
	end
	local t = {}
	local accent_edge = UITheme.c(UITheme.AMBER, 0.6)
	console_styles(t, "Button", UITheme.RAISED, UITheme.RAISED_HI, UITheme.RAISED_LO, UITheme.EDGE, accent_edge, UITheme.TEXT, 600)
	console_styles(t, "GlassButton", UITheme.RAISED, UITheme.RAISED_HI, UITheme.RAISED_LO, UITheme.EDGE, accent_edge, UITheme.TEXT, 600)
	-- the next public match (title): an info-cyan edge so it stands out next to Play
	console_styles(
		t,
		"PublicButton",
		UITheme.c(UITheme.CYAN, 0.12),
		UITheme.c(UITheme.CYAN, 0.2),
		UITheme.c(UITheme.CYAN, 0.08),
		UITheme.c(UITheme.CYAN, 0.55),
		UITheme.c(UITheme.CYAN, 0.95),
		UITheme.TEXT,
		600
	)
	local ghost = console_styles(
		t,
		"GhostButton",
		UITheme.rgba(1, 1, 1, 0.0),
		UITheme.FILL,
		UITheme.FILL_2,
		UITheme.CLEAR,
		UITheme.CLEAR,
		UITheme.TEXT_2,
		600
	)
	ghost.styles.normal.bw = 0
	ghost.styles.hover.bw = 0
	ghost.styles.pressed.bw = 0
	ghost.styles.disabled = UITheme.flat(UITheme.rgba(1, 1, 1, 0.0), UITheme.R_MD, nil, 0, 16.0, 8.0)
	ghost.colors.font_hover_color = UITheme.TEXT
	ghost.colors.icon_hover_color = UITheme.TEXT
	console_styles(
		t,
		"DangerButton",
		UITheme.c(UITheme.RED, 0.14),
		UITheme.c(UITheme.RED, 0.24),
		UITheme.c(UITheme.RED, 0.08),
		UITheme.c(UITheme.RED, 0.5),
		UITheme.c(UITheme.RED, 0.9),
		Color3.fromRGB(255, 204, 208),
		700
	)
	-- Chips (toggles, small choices): on = an accent edge over an accent tint
	local chip = console_styles(
		t,
		"ChipButton",
		UITheme.rgba(1, 1, 1, 0.03),
		UITheme.FILL_2,
		UITheme.c(UITheme.AMBER, 0.16),
		UITheme.EDGE,
		UITheme.LINE_2,
		UITheme.TEXT_2,
		600,
		UITheme.R_SM,
		12.0,
		5.0
	)
	chip.styles.pressed = UITheme.flat(UITheme.c(UITheme.AMBER, 0.16), UITheme.R_SM, UITheme.AMBER, 1, 12.0, 5.0)
	chip.styles.hover_pressed = UITheme.flat(UITheme.c(UITheme.AMBER, 0.24), UITheme.R_SM, UITheme.AMBER_HI, 1, 12.0, 5.0)
	chip.colors.font_hover_color = UITheme.TEXT
	chip.colors.font_pressed_color = UITheme.AMBER_HI
	chip.colors.font_hover_pressed_color = UITheme.AMBER_HI
	chip.colors.icon_pressed_color = UITheme.AMBER_HI
	chip.colors.icon_hover_pressed_color = UITheme.AMBER_HI
	chip.font_size = 13
	if UITheme.BUTTON.solid_chips then
		-- (a preset's flat coloured tag pills: a chosen chip is the accent, its text the ink)
		chip.styles.pressed = UITheme.flat(UITheme.AMBER, UITheme.R_SM, nil, 0, 12.0, 5.0)
		chip.styles.hover_pressed = UITheme.flat(UITheme.AMBER_HI, UITheme.R_SM, nil, 0, 12.0, 5.0)
		for _, k in { "font_pressed_color", "font_hover_pressed_color", "icon_pressed_color", "icon_hover_pressed_color" } do
			chip.colors[k] = UITheme.INK
		end
	end

	-- Primary: solid signal cyan, dark ink text; a lighter edge on top of it under the pointer.
	local white = Color3.new(1, 1, 1)
	local prim = console_styles(
		t,
		"PrimaryButton",
		UITheme.AMBER,
		UITheme.AMBER_HI,
		UITheme.AMBER_LO,
		UITheme.AMBER_HI,
		white,
		UITheme.INK,
		700,
		UITheme.R_MD,
		22.0,
		10.0
	)
	prim.font_size = 17
	prim.font_spacing = 1
	if UITheme.BUTTON.prim_stroke ~= nil then
		prim.font_stroke = { color = UITheme.BUTTON.prim_stroke, width = 1.5 }
	end
	prim.colors.font_pressed_color = white
	prim.colors.font_hover_pressed_color = white
	prim.colors.icon_pressed_color = white
	prim.colors.icon_hover_pressed_color = white
	local pd = UITheme.flat(UITheme.rgba(1, 1, 1, 0.06), UITheme.R_MD, UITheme.LINE, 1, 22.0, 10.0)
	prim.styles.disabled = pd
	prim.colors.font_disabled_color = UITheme.TEXT_3
	prim.colors.icon_disabled_color = UITheme.TEXT_3
	-- Surrender: solid red, shaped like Primary (the game menu's SURRENDER, made big and red on
	-- 2026-10-19). DangerButton is the quieter red.
	local sur = console_styles(
		t,
		"SurrenderButton",
		UITheme.SURRENDER_RED,
		UITheme.SURRENDER_RED_HI,
		UITheme.SURRENDER_RED_LO,
		UITheme.SURRENDER_RED_HI,
		Color3.fromRGB(255, 150, 156),
		white,
		700,
		UITheme.R_MD,
		22.0,
		10.0
	)
	sur.font_size = 17
	sur.font_spacing = 1
	sur.styles.disabled = pd
	sur.colors.font_disabled_color = UITheme.TEXT_3
	sur.colors.icon_disabled_color = UITheme.TEXT_3
	-- Close: a square hairline control that turns red under the pointer
	local close = console_styles(
		t,
		"CloseButton",
		UITheme.rgba(1, 1, 1, 0.03),
		UITheme.c(UITheme.CLOSE, 0.22),
		UITheme.c(UITheme.CLOSE, 0.36),
		UITheme.EDGE,
		UITheme.CLOSE,
		UITheme.TEXT_2,
		700,
		UITheme.R_SM,
		6.0,
		6.0
	)
	close.colors.font_hover_color = white
	close.colors.icon_hover_color = white
	close.colors.icon_pressed_color = white
	close.colors.icon_hover_pressed_color = white
	_theme = t
	return t
end

-- =============================================================================================
-- Widget helpers (return Widgets nodes; see Widgets.luau)
-- =============================================================================================

local _W: any = nil
local function W(): any
	if _W == nil then
		_W = require("./Widgets") :: any
	end
	return _W
end

function UITheme.label(text: string, size: number?, weight: number?, color: any?, spacing: number?): any
	local l = W().Label.new(text)
	l:set_mouse_filter(W().MOUSE_IGNORE)
	UITheme.style_label(l, size or 15, weight or 500, if color ~= nil then color else UITheme.TEXT, spacing or 0)
	return l
end

function UITheme.style_label(l: any, size: number, weight: number?, color: any?, spacing: number?)
	l:set_font(weight or 500, spacing or 0)
	l.base_fs = size
	l:set_font_size(math.max(size, UITheme.min_font_size))
	l:set_color(if color ~= nil then color else UITheme.TEXT)
end

--- Sentence case: the first letter upper, the rest as written ("world control" -> "World control").
function UITheme.sentence(text: string): string
	return (string.gsub(text, "^%l", string.upper))
end

--- Small caption ("Troops", "Gold"...). Upstream's were tracked-out capitals in Rubik; this fork's are
--- sentence case in the display face.
function UITheme.caption(text: string, size: number?, color: any?): any
	local l = UITheme.label(UITheme.sentence(text), size or 12, 700, if color ~= nil then color else UITheme.TEXT_3, 0)
	l:set_face("display")
	return l
end

--- A label in the display face (titles, numbers): Titillium Web.
function UITheme.display_label(text: string, size: number?, color: any?, spacing: number?): any
	local l = UITheme.label(text, size or 18, 700, color, spacing)
	l:set_face("display")
	return l
end

--- (this fork) The square close control every window has (red under the pointer). `px`: its side.
function UITheme.close_button(px: number?): any
	local b = W().Button.new("", "CloseButton")
	b:set_icon("close")
	b.expand_icon = true
	b.icon_alignment = W().ALIGN_CENTER
	local d = px or 34.0
	b:set_min_size(Vector2.new(d, d))
	b:add_theme_constant_override("icon_max_width", math.floor(d * 0.36 + 0.5))
	b.size_flags_vertical = W().SHRINK_CENTER
	b.size_flags_horizontal = W().SHRINK_END
	return b
end

--- Only re-applies a colour that really changed (GDScript set_font_color).
function UITheme.set_font_color(c: any, col: any, _prop: string?)
	if c.set_color then
		c:set_color(col)
	end
end

--- Lock a label to a fixed width: it clips instead of growing its container and (tabular) draws
--- digits in equal-width cells so animated numbers do not jitter.
function UITheme.fix_width(l: any, w: number, align: number?, tabular: boolean?)
	local tab = if tabular == nil then true else tabular
	l.clip_text = true
	l.text_overrun_behavior = if tab then W().OVERRUN_NONE else W().OVERRUN_ELLIPSIS
	l:set_min_size(Vector2.new(w, l.custom_minimum_size.Y))
	l.size_flags_horizontal = W().SHRINK_BEGIN
	l.horizontal_alignment = align or W().ALIGN_LEFT
	-- Roblox cannot use Rubik's tabular glyphs (its "1" has a foot there); equal-width digit
	-- cells are only used where numbers roll (CountLabel, clocks: `l.rolling = true`), which
	-- keeps them from jittering; static numbers render proportionally.
	l:set_tabular(tab and l.rolling == true)
	if tab and l.spacing ~= 0 then
		-- GDScript swaps in font(weight, 0, tabular): tabular labels lose their letter spacing
		l:set_font(l.weight, 0)
	end
	l:update_minimum_size()
end

function UITheme.icon_rect(icon_name: string, px: number, color: any?): any
	local r = W().Icon.new(icon_name)
	r:set_min_size(Vector2.new(px, px))
	r:set_color(if color ~= nil then color else UITheme.TEXT)
	r:set_mouse_filter(W().MOUSE_IGNORE)
	return r
end

function UITheme.hbox(sep: number?): any
	local b = W().Box.new(false)
	b.separation = if sep == nil then UITheme.S2 else sep
	b:set_mouse_filter(W().MOUSE_IGNORE)
	return b
end

function UITheme.vbox(sep: number?): any
	local b = W().Box.new(true)
	b.separation = if sep == nil then UITheme.S1 else sep
	b:set_mouse_filter(W().MOUSE_IGNORE)
	return b
end

--- Button in one of the theme variations: PrimaryButton, GlassButton, GhostButton, DangerButton,
--- ChipButton.
function UITheme.button(text: string, variation: string?, icon_name: string?, min_h: number?): any
	local b = W().Button.new(text, variation or "GlassButton")
	b:set_min_size(Vector2.new(0, min_h or 44.0))
	if icon_name ~= nil and icon_name ~= "" then
		b:set_icon(icon_name)
		b.expand_icon = false
		b:add_theme_constant_override("icon_max_width", 20)
	end
	return b
end

--- A thin vertical divider line.
function UITheme.vdivider(h: number?): any
	local d = W().ColorRect.new(UITheme.LINE)
	d:set_min_size(Vector2.new(1.0, h or 36.0))
	d.size_flags_vertical = W().SHRINK_CENTER
	d:set_mouse_filter(W().MOUSE_IGNORE)
	return d
end

function UITheme.hdivider(): any
	local d = W().ColorRect.new(UITheme.LINE)
	d:set_min_size(Vector2.new(0.0, 1.0))
	d:set_mouse_filter(W().MOUSE_IGNORE)
	return d
end

--- Rounded colour swatch (nation colour chip).
function UITheme.swatch(c: any, px: number?, radius: number?): any
	local p = W().Panel.new()
	local s = px or 12.0
	p:set_min_size(Vector2.new(s, s))
	p.size_flags_vertical = W().SHRINK_CENTER
	p:set_mouse_filter(W().MOUSE_IGNORE)
	p:add_theme_stylebox_override("panel", UITheme.flat(c, radius or 2, UITheme.rgba(0, 0, 0, 0.35), 1))
	return p
end

function UITheme.set_swatch_color(p: any, c: any)
	local sb = p:get_theme_stylebox("panel")
	if sb ~= nil and not UITheme.equal(sb.bg, c) then
		local n = UITheme.dup(sb)
		n.bg = UITheme.to_rgba(c)
		p:add_theme_stylebox_override("panel", n)
	end
end

-- =============================================================================================
-- Formatting
-- =============================================================================================

local function round(x: number): number
	return if x >= 0 then math.floor(x + 0.5) else -math.floor(-x + 0.5)
end

local function format_troops(value: number): string
	local D = Defs()
	if D and D.format_troops then
		return D.format_troops(value)
	end
	local v = math.abs(value)
	local s
	if v >= 1000000 then
		s = if v < 10000000 then string.format("%.2fM", v / 1000000) else string.format("%.1fM", v / 1000000)
	elseif v >= 1000 then
		s = if v < 100000 then string.format("%.1fK", v / 1000) else string.format("%dK", math.floor(v / 1000))
	else
		s = tostring(math.floor(v))
	end
	return (if value < 0 then "-" else "") .. s
end

function UITheme.fmt_num(v: number): string
	return format_troops(v)
end

--- Troops as players see them (Core/NumberFormat: render_troops = the internal count / 10, floored
--- like render_number, so a 25,000-troop start reads "2.50K"). Gold and other numbers use fmt_num.
function UITheme.fmt_troops(v: number): string
	return core("NumberFormat").render_troops(v)
end

--- Compact price: 50K, 125K, 1M, 1.5M, 25M.
function UITheme.fmt_cost(v: number): string
	if v >= 1000000 then
		local m = v / 1000000
		return if math.abs(m - round(m)) < 0.05 then string.format("%dM", round(m)) else string.format("%.1fM", m)
	end
	if v >= 1000 then
		local k = v / 1000
		return if (k >= 10 or math.abs(k - round(k)) < 0.05)
			then string.format("%dK", round(k))
			else string.format("%.1fK", k)
	end
	return tostring(math.floor(v))
end

function UITheme.fmt_pct(share: number): string
	local p = share * 100
	if p >= 10 then
		return string.format("%.1f%%", p)
	end
	return if p > 0 and p < 1 then string.format("%.2f%%", p) else string.format("%.1f%%", p)
end

function UITheme.fmt_time(seconds: number): string
	local s = math.max(0, math.floor(seconds))
	if s >= 3600 then
		return string.format("%d:%02d:%02d", s // 3600, (s // 60) % 60, s % 60)
	end
	return string.format("%d:%02d", s // 60, s % 60)
end

function UITheme.fmt_rate(v: number): string
	if math.abs(v) < 0.5 then
		return "±0/s"
	end
	return (if v > 0 then "+" else "−") .. format_troops(math.abs(v)) .. "/s"
end

-- =============================================================================================
-- Style presets (this fork, 2026-12-04)
-- =============================================================================================
-- The owner did not like the console ("the ui still isnt good"), and blind restyles have failed with
-- this owner before, so the look is a set of switchable presets to pick from (2026-12-04; the owner
-- picked "clean": the clean light preset's shapes and type in upstream's dark colours): the same LAYOUT
-- (upstream's), different paint, type and decoration. A preset sets the colour tokens, the two faces,
-- the radii and the decoration of panels (UITheme.PANEL) and buttons (UITheme.BUTTON); every component
-- reads those when it is built. Chosen once at boot (the end of this file): workspace attribute
-- `UiStyle` (Studio: to compare them), else DEFAULT_STYLE. apply_style later only reaches what is built
-- after it.

UITheme.DEFAULT_STYLE = "clean"
--- the preset in use (set by apply_style)
UITheme.style_id = "console"

local function fam(name: string): string
	return "rbxasset://fonts/families/" .. name .. ".json"
end

--- Faces a preset can use: family, Roblox TextSize per em of a label's box (the face's hhea line in em
--- times how big its glyphs are drawn: wide faces a little smaller so a label stays about as wide),
--- where Roblox puts the baseline (hhea ascent / line), kit weight -> the face's real weight (only
--- weights the family has). hhea / weights read from Roblox's own font files (content/fonts).
local FONT_SETS: { [string]: any } = {
	-- (roboto / titillium: the console's, with their measured advances: filled in below)
	montserrat = {
		family = fam("Montserrat"),
		ts_em = 1.219 * 0.92,
		baseline = 0.7941,
		weights = { [100] = 300, [200] = 300, [300] = 300, [400] = 500, [500] = 600, [600] = 700, [700] = 800, [800] = 800, [900] = 900 },
	},
	builder = {
		family = fam("BuilderSans"),
		ts_em = 1.26,
		baseline = 0.7778,
		weights = { [100] = 300, [200] = 300, [300] = 300, [400] = 400, [500] = 500, [600] = 600, [700] = 700, [800] = 800, [900] = 800 },
	},
	builder_display = {
		family = fam("BuilderSans"),
		ts_em = 1.26 * 0.98,
		baseline = 0.7778,
		weights = { [100] = 400, [200] = 400, [300] = 400, [400] = 500, [500] = 600, [600] = 700, [700] = 800, [800] = 800, [900] = 800 },
	},
	merriweather = {
		family = fam("Merriweather"),
		ts_em = 1.257 * 0.9,
		baseline = 0.7828,
		weights = { [100] = 400, [200] = 400, [300] = 400, [400] = 400, [500] = 400, [600] = 700, [700] = 700, [800] = 900, [900] = 900 },
	},
	sourcesans = {
		family = fam("SourceSansPro"),
		ts_em = 1.257 * 1.05,
		baseline = 0.7828,
		weights = { [100] = 300, [200] = 300, [300] = 300, [400] = 400, [500] = 600, [600] = 600, [700] = 700, [800] = 900, [900] = 900 },
	},
	oswald = {
		family = fam("Oswald"),
		ts_em = 1.482 * 0.95,
		baseline = 0.805,
		weights = { [100] = 300, [200] = 300, [300] = 300, [400] = 400, [500] = 500, [600] = 500, [700] = 600, [800] = 700, [900] = 700 },
	},
	robotocond = {
		family = fam("RobotoCondensed"),
		ts_em = 1.1719 * 1.02,
		baseline = 0.7917,
		weights = { [100] = 300, [200] = 300, [300] = 300, [400] = 400, [500] = 400, [600] = 700, [700] = 700, [800] = 700, [900] = 700 },
	},
	sarpanch = {
		family = fam("Sarpanch"),
		ts_em = 1.4 * 0.95,
		baseline = 0.75,
		weights = { [100] = 400, [200] = 400, [300] = 400, [400] = 500, [500] = 600, [600] = 600, [700] = 700, [800] = 800, [900] = 800 },
	},
	jura = {
		family = fam("Jura"),
		ts_em = 1.183 * 0.97,
		baseline = 0.8157,
		weights = { [100] = 400, [200] = 400, [300] = 400, [400] = 500, [500] = 600, [600] = 700, [700] = 700, [800] = 700, [900] = 700 },
	},
}
local function snapshot_face(F: Face): any
	return {
		family = F.family,
		ts_em = F.ts_em,
		baseline = F.baseline,
		weights = F.weights,
		adv = F.adv,
		tnum = F.tnum,
	}
end
FONT_SETS.roboto = snapshot_face(FACES.body)
FONT_SETS.titillium = snapshot_face(FACES.display)
UITheme.FONT_SETS = FONT_SETS

--- The tokens a preset may set (the console's values are taken from above before any preset).
local STYLE_KEYS = {
	"GLASS", "GLASS_SOLID", "GLASS_RAISED", "WINDOW", "LINE", "LINE_2", "FILL", "FILL_2",
	"TEXT", "TEXT_2", "TEXT_3", "AMBER", "AMBER_HI", "AMBER_LO", "CYAN", "GREEN", "RED", "ORANGE",
	"VIOLET", "GOLD", "INK", "RAISED", "RAISED_HI", "RAISED_LO", "EDGE", "TICK", "SHADOW", "CLOSE",
	"OUTLINE", "MAX_R", "R_SM", "R_MD", "R_LG", "TITLE_TOP", "TITLE_BOTTOM", "TITLE2_TOP",
	"TITLE2_BOTTOM", "MAGENTA",
}
local CONSOLE_TOKENS: { [string]: any } = {}
for _, k in STYLE_KEYS do
	CONSOLE_TOKENS[k] = (UITheme :: any)[k]
end
local CONSOLE_PANEL = table.clone(UITheme.PANEL)
local CONSOLE_BUTTON = table.clone(UITheme.BUTTON)

local C = Color3.fromRGB
local function c8(r: number, g: number, b: number, a: number): RGBA
	return UITheme.rgba(r / 255, g / 255, b / 255, a)
end

--- The presets (none cartoony, none upstream's violet glass and Rubik). `tokens` over the console's,
--- `panel` / `button` over the console's decoration, `display` / `body` = FONT_SETS keys.
UITheme.STYLES = {
	-- a) the 2099 command console (2026-12-03): dark slate, signal cyan, corner ticks, Titillium + Roboto
	console = {
		name = "Console",
		display = "titillium",
		body = "roboto",
		tokens = {},
		panel = {},
		button = {},
	},
	-- b) glossy navy (the family the owner liked on Police Sim): navy tiles with a darker / coloured
	-- bottom lip and a top gloss, a faint stripe on buttons, flat coloured pills, bold white type
	glossy = {
		name = "Glossy navy",
		display = "montserrat",
		body = "builder",
		tokens = {
			GLASS = c8(18, 36, 74, 0.95),
			GLASS_SOLID = c8(13, 28, 60, 1),
			GLASS_RAISED = c8(28, 54, 102, 1),
			WINDOW = C(16, 33, 68),
			LINE = c8(150, 190, 255, 0.16),
			LINE_2 = c8(150, 190, 255, 0.3),
			FILL = c8(150, 190, 255, 0.07),
			FILL_2 = c8(150, 190, 255, 0.13),
			TEXT = C(255, 255, 255),
			TEXT_2 = C(188, 206, 238),
			TEXT_3 = C(126, 148, 188),
			AMBER = C(46, 204, 96),
			AMBER_HI = C(92, 228, 136),
			AMBER_LO = C(26, 150, 66),
			INK = C(255, 255, 255),
			RAISED = C(34, 66, 124),
			RAISED_HI = C(46, 84, 152),
			RAISED_LO = C(24, 48, 92),
			EDGE = c8(140, 182, 255, 0.3),
			TICK = c8(88, 170, 255, 0.9),
			OUTLINE = C(10, 22, 48),
			CLOSE = C(232, 64, 72),
			R_SM = 4,
			R_MD = 6,
			R_LG = 8,
			MAX_R = 10.0,
			TITLE_TOP = C(255, 255, 255),
			TITLE_BOTTOM = C(196, 214, 246),
			TITLE2_TOP = C(130, 240, 160),
			TITLE2_BOTTOM = C(40, 196, 90),
		},
		panel = {
			ticks = 0,
			hilite = "full",
			hilite_color = Color3.new(1, 1, 1),
			hilite_alpha = 0.14,
			gloss = 0.06,
			lip = 3.0,
			lip_color = c8(7, 15, 36, 1),
			shadow_size = 16.0,
			shadow_alpha = 0.5,
			shadow_dy = 5.0,
			card_lip = 2.0,
		},
		button = {
			lip = 3.0,
			lip_k = 0.42,
			gloss = 0.16,
			texture = "stripes",
			tex_alpha = 0.07,
			tiles = true,
			solid_chips = true,
			prim_stroke = C(14, 92, 42),
		},
	},
	-- c) royal: deep navy and gold trim, a serif display face (Merriweather), empire strategy
	royal = {
		name = "Royal",
		display = "merriweather",
		body = "sourcesans",
		tokens = {
			GLASS = c8(12, 18, 44, 0.95),
			GLASS_SOLID = c8(9, 14, 36, 1),
			GLASS_RAISED = c8(22, 30, 66, 1),
			WINDOW = C(12, 18, 44),
			LINE = c8(214, 178, 96, 0.16),
			LINE_2 = c8(214, 178, 96, 0.3),
			FILL = c8(232, 206, 150, 0.06),
			FILL_2 = c8(232, 206, 150, 0.11),
			TEXT = C(248, 240, 222),
			TEXT_2 = C(202, 190, 162),
			TEXT_3 = C(146, 136, 112),
			AMBER = C(222, 180, 88),
			AMBER_HI = C(244, 212, 136),
			AMBER_LO = C(160, 120, 48),
			INK = C(30, 20, 6),
			RAISED = C(24, 32, 70),
			RAISED_HI = C(34, 45, 92),
			RAISED_LO = C(14, 20, 48),
			EDGE = c8(214, 178, 96, 0.5),
			TICK = c8(232, 196, 112, 0.95),
			OUTLINE = C(70, 56, 24),
			CLOSE = C(196, 52, 64),
			R_SM = 2,
			R_MD = 3,
			R_LG = 4,
			MAX_R = 4.0,
			TITLE_TOP = C(255, 250, 236),
			TITLE_BOTTOM = C(228, 216, 188),
			TITLE2_TOP = C(252, 224, 150),
			TITLE2_BOTTOM = C(206, 160, 66),
		},
		panel = {
			ticks = 4,
			tick_len = 12.0,
			tick_w = 2.0,
			tick_inset = 4.0,
			hilite = "center",
			hilite_alpha = 0.75,
			trim = c8(222, 186, 104, 0.32),
			trim_inset = 4.0,
			shadow_size = 18.0,
			shadow_alpha = 0.55,
			shadow_dy = 6.0,
		},
		button = {
			gloss = 0.07,
		},
	},
	-- d) field: olive / khaki plates, bolts, a condensed display face (Oswald), amber highlights
	field = {
		name = "Field",
		display = "oswald",
		body = "robotocond",
		tokens = {
			GLASS = c8(38, 42, 29, 0.95),
			GLASS_SOLID = c8(30, 34, 23, 1),
			GLASS_RAISED = c8(54, 60, 41, 1),
			WINDOW = C(35, 39, 27),
			LINE = c8(214, 204, 156, 0.14),
			LINE_2 = c8(214, 204, 156, 0.26),
			FILL = c8(214, 204, 156, 0.06),
			FILL_2 = c8(214, 204, 156, 0.11),
			TEXT = C(242, 236, 212),
			TEXT_2 = C(196, 188, 154),
			TEXT_3 = C(142, 136, 106),
			AMBER = C(255, 178, 36),
			AMBER_HI = C(255, 206, 102),
			AMBER_LO = C(196, 124, 12),
			INK = C(32, 22, 2),
			RAISED = C(60, 66, 43),
			RAISED_HI = C(74, 82, 53),
			RAISED_LO = C(42, 46, 31),
			EDGE = c8(214, 204, 156, 0.26),
			TICK = c8(255, 178, 36, 0.9),
			OUTLINE = C(18, 20, 12),
			CLOSE = C(214, 72, 48),
			R_SM = 1,
			R_MD = 2,
			R_LG = 2,
			MAX_R = 3.0,
			TITLE_TOP = C(248, 244, 226),
			TITLE_BOTTOM = C(214, 208, 180),
			TITLE2_TOP = C(255, 214, 120),
			TITLE2_BOTTOM = C(240, 160, 20),
		},
		panel = {
			ticks = 0,
			hilite = "left",
			hilite_w = 3.0,
			hilite_color = C(255, 178, 36),
			hilite_alpha = 0.95,
			texture = "stripes",
			tex_alpha = 0.035,
			rivets = c8(214, 204, 156, 0.45),
			lip = 2.0,
			lip_color = c8(16, 18, 11, 1),
			shadow_size = 12.0,
			shadow_alpha = 0.5,
			shadow_dy = 3.0,
			card_lip = 2.0,
		},
		button = {
			lip = 2.0,
			lip_k = 0.5,
			texture = "stripes",
			tex_alpha = 0.05,
		},
	},
	-- e) clean light: light cards, dark text, one crisp blue, soft shadows, a modern app
	light = {
		name = "Clean light",
		display = "builder_display",
		body = "builder",
		tokens = {
			GLASS = c8(248, 250, 253, 0.97),
			GLASS_SOLID = c8(255, 255, 255, 1),
			GLASS_RAISED = c8(240, 243, 248, 1),
			WINDOW = C(246, 248, 252),
			LINE = c8(16, 32, 64, 0.1),
			LINE_2 = c8(16, 32, 64, 0.18),
			FILL = c8(16, 32, 64, 0.04),
			FILL_2 = c8(16, 32, 64, 0.08),
			TEXT = C(20, 28, 42),
			TEXT_2 = C(78, 90, 110),
			TEXT_3 = C(128, 140, 158),
			AMBER = C(37, 99, 235),
			AMBER_HI = C(59, 130, 246),
			AMBER_LO = C(29, 78, 216),
			CYAN = C(2, 132, 199),
			GREEN = C(22, 163, 74),
			RED = C(220, 38, 38),
			ORANGE = C(234, 88, 12),
			VIOLET = C(124, 58, 237),
			GOLD = C(217, 151, 6),
			INK = C(255, 255, 255),
			RAISED = C(236, 240, 246),
			RAISED_HI = C(224, 231, 241),
			RAISED_LO = C(210, 218, 231),
			EDGE = c8(16, 32, 64, 0.13),
			TICK = c8(37, 99, 235, 0.9),
			SHADOW = c8(16, 32, 64, 0.16),
			OUTLINE = C(200, 208, 220),
			CLOSE = C(220, 38, 38),
			R_SM = 6,
			R_MD = 8,
			R_LG = 10,
			MAX_R = 12.0,
			TITLE_TOP = C(255, 255, 255),
			TITLE_BOTTOM = C(226, 234, 246),
			TITLE2_TOP = C(130, 176, 255),
			TITLE2_BOTTOM = C(59, 130, 246),
		},
		panel = {
			alpha = 0.97,
			ticks = 0,
			hilite = "none",
			shadow_size = 20.0,
			shadow_alpha = 0.22,
			shadow_dy = 6.0,
			shadow_color = C(16, 32, 64),
		},
		button = {},
	},
	-- THE GAME'S LOOK (the owner's pick, 2026-12-04: "use for the UI clean light but dark colors instead of
	-- white use roworld color template maybe", "just copy the old colors but keep this layout and make some
	-- stuff better"): the clean light preset's soft shapes, spacing and Builder Sans, in upstream's own
	-- dark colour template (navy glass, amber primary, dark ink on it, the same text tiers)
	clean = {
		name = "Clean",
		display = "builder_display",
		body = "builder",
		tokens = {
			GLASS = UITheme.rgba(0.051, 0.075, 0.149, 0.84),
			GLASS_SOLID = UITheme.rgba(0.043, 0.062, 0.125, 0.96),
			GLASS_RAISED = UITheme.rgba(0.1, 0.13, 0.24, 0.94),
			WINDOW = Color3.new(0.045, 0.065, 0.13),
			LINE = UITheme.rgba(1.0, 1.0, 1.0, 0.1),
			LINE_2 = UITheme.rgba(1.0, 1.0, 1.0, 0.18),
			FILL = UITheme.rgba(1.0, 1.0, 1.0, 0.06),
			FILL_2 = UITheme.rgba(1.0, 1.0, 1.0, 0.11),
			TEXT = Color3.new(0.94, 0.955, 1.0),
			TEXT_2 = Color3.new(0.68, 0.73, 0.86),
			TEXT_3 = Color3.new(0.48, 0.53, 0.67),
			AMBER = Color3.new(1.0, 0.71, 0.278),
			AMBER_HI = Color3.new(1.0, 0.8, 0.47),
			AMBER_LO = Color3.new(0.8, 0.49, 0.13),
			CYAN = Color3.new(0.31, 0.82, 1.0),
			GREEN = Color3.new(0.37, 0.89, 0.6),
			RED = Color3.new(1.0, 0.33, 0.39),
			ORANGE = Color3.new(1.0, 0.58, 0.36),
			VIOLET = Color3.new(0.72, 0.62, 1.0),
			GOLD = Color3.new(1.0, 0.84, 0.4),
			INK = Color3.new(0.1, 0.066, 0.02),
			-- (secondary controls: upstream's raised glass as a solid face)
			RAISED = Color3.fromRGB(28, 36, 66),
			RAISED_HI = Color3.fromRGB(38, 49, 86),
			RAISED_LO = Color3.fromRGB(18, 24, 46),
			EDGE = UITheme.rgba(1.0, 1.0, 1.0, 0.12),
			TICK = UITheme.rgba(1.0, 0.71, 0.278, 0.9),
			SHADOW = UITheme.rgba(0.0, 0.01, 0.04, 0.45),
			OUTLINE = Color3.fromRGB(30, 40, 72),
			CLOSE = Color3.fromRGB(226, 64, 74),
			R_SM = 6,
			R_MD = 8,
			R_LG = 10,
			MAX_R = 12.0,
			TITLE_TOP = Color3.new(1, 1, 1),
			TITLE_BOTTOM = Color3.new(0.86, 0.89, 0.97),
			TITLE2_TOP = Color3.new(1.0, 0.85, 0.56),
			TITLE2_BOTTOM = Color3.new(1.0, 0.71, 0.278),
		},
		panel = {
			alpha = 0.92,
			ticks = 0,
			hilite = "full",
			hilite_color = Color3.new(1, 1, 1),
			hilite_alpha = 0.08,
			shadow_size = 20.0,
			shadow_alpha = 0.4,
			shadow_dy = 6.0,
		},
		button = {},
	},
	-- f) holo 2099: translucent dark glass, neon cyan and magenta edges, thin scanlines, a techy face
	holo = {
		name = "Holo 2099",
		display = "sarpanch",
		body = "jura",
		tokens = {
			GLASS = c8(6, 14, 30, 0.8),
			GLASS_SOLID = c8(4, 10, 22, 0.92),
			GLASS_RAISED = c8(10, 24, 46, 0.9),
			WINDOW = C(6, 14, 30),
			LINE = c8(0, 240, 255, 0.16),
			LINE_2 = c8(0, 240, 255, 0.3),
			FILL = c8(0, 240, 255, 0.06),
			FILL_2 = c8(0, 240, 255, 0.12),
			TEXT = C(226, 252, 255),
			TEXT_2 = C(138, 206, 222),
			TEXT_3 = C(86, 142, 160),
			AMBER = C(0, 232, 255),
			AMBER_HI = C(130, 248, 255),
			AMBER_LO = C(0, 150, 186),
			INK = C(0, 18, 26),
			RAISED = C(10, 26, 48),
			RAISED_HI = C(16, 40, 72),
			RAISED_LO = C(6, 16, 32),
			EDGE = c8(0, 232, 255, 0.45),
			TICK = c8(255, 46, 196, 0.95),
			OUTLINE = C(0, 80, 100),
			CLOSE = C(255, 60, 120),
			R_SM = 2,
			R_MD = 3,
			R_LG = 4,
			MAX_R = 6.0,
			TITLE_TOP = C(235, 255, 255),
			TITLE_BOTTOM = C(120, 236, 255),
			TITLE2_TOP = C(255, 130, 228),
			TITLE2_BOTTOM = C(255, 46, 196),
		},
		panel = {
			alpha = 0.8,
			fixed = true,
			ticks = 2,
			tick_len = 11.0,
			hilite = "left",
			hilite_color = C(0, 232, 255),
			hilite_alpha = 0.9,
			stroke_grad = { C(0, 232, 255), C(255, 46, 196) },
			texture = "scan",
			tex_alpha = 0.07,
			shadow_size = 14.0,
			shadow_alpha = 0.28,
			shadow_dy = 0.0,
			shadow_color = C(0, 190, 255),
		},
		button = {
			texture = "scan",
			tex_alpha = 0.09,
		},
	},
}
--- The presets in showing order.
UITheme.STYLE_ORDER = { "clean", "console", "glossy", "royal", "field", "light", "holo" }

local function set_face(slot: string, set_name: string)
	local fs = FONT_SETS[set_name]
	local F = FACES[slot] :: any
	if fs == nil or F == nil then
		return
	end
	F.family = fs.family
	F.id = nil
	F.ts_em = fs.ts_em
	F.baseline = fs.baseline
	F.weights = fs.weights
	F.spacing = 1.0
	F.adv = fs.adv
	F.tnum = fs.tnum
end

--- Switch to the preset `id` (a key of STYLES): tokens, faces, panel / button decoration. Reaches what is
--- built afterwards (call it before building UI). False when there is no such preset.
function UITheme.apply_style(id: string?): boolean
	local st = UITheme.STYLES[id or ""]
	if st == nil then
		return false
	end
	local T = UITheme :: any
	for _, k in STYLE_KEYS do
		local v = st.tokens[k]
		T[k] = if v ~= nil then v else CONSOLE_TOKENS[k]
	end
	local P = table.clone(CONSOLE_PANEL)
	for k, v in st.panel do
		P[k] = v
	end
	UITheme.PANEL = P
	local B = table.clone(CONSOLE_BUTTON)
	for k, v in st.button do
		B[k] = v
	end
	UITheme.BUTTON = B
	set_face("body", st.body or "roboto")
	set_face("display", st.display or "titillium")
	UITheme.BODY_FAMILY = FACES.body.family :: string
	UITheme.DISPLAY_FAMILY = FACES.display.family :: string
	UITheme.RAW_DISPLAY_K = FACES.display.ts_em / FACES.rubik.ts_em
	UITheme.RBX_BASELINE = FACES.body.baseline
	-- the font check: the console's measured widths, or (other faces) asked of TextService at init
	if id ~= "console" then
		table.clear(PROBE_A)
		for _, slot in { "body", "display" } do
			local seen = {}
			for _, kw in { 400, 500, 700, 900 } do
				local w = UITheme.face_weight(kw, slot)
				if not seen[w] then
					seen[w] = true
					table.insert(PROBE_A, { face = slot, w = w, want = nil })
				end
			end
		end
	end
	UITheme.style_id = id :: string
	_theme = nil
	table.clear(_fonts)
	table.clear(_cache)
	_cache_n = 0
	return true
end

-- --- patterns (no upload: drawn on the client) ---------------------------------------------------

local _patterns: { [string]: any } = {}

--- A small tiling pattern drawn on the client (EditableImage; nothing uploaded): "stripes" (diagonal
--- bands, 8 px) or "scan" (a 1 px line every 3 px); white with alpha. nil where Roblox will not make one
--- (then there is no pattern: the look stays right without it). Returns {content, n}.
function UITheme.pattern(kind: string): any
	local p = _patterns[kind]
	if p ~= nil then
		return if p then p else nil
	end
	p = false
	if IS_ROBLOX then
		local ok, res = pcall(function()
			local n = if kind == "scan" then 3 else 8
			local img = (game:GetService("AssetService") :: any):CreateEditableImage({ Size = Vector2.new(n, n) })
			local buf = buffer.create(n * n * 4)
			for y = 0, n - 1 do
				for x = 0, n - 1 do
					local on = if kind == "scan" then y == 0 else (x + y) % n < 3
					local i = (y * n + x) * 4
					buffer.writeu8(buf, i, 255)
					buffer.writeu8(buf, i + 1, 255)
					buffer.writeu8(buf, i + 2, 255)
					buffer.writeu8(buf, i + 3, if on then 255 else 0)
				end
			end
			img:WritePixelsBuffer(Vector2.zero, Vector2.new(n, n), buf)
			return { content = (Content :: any).fromObject(img), n = n, img = img }
		end)
		if ok and res ~= nil then
			p = res
		end
	end
	_patterns[kind] = p
	return if p then p else nil
end

--- Lay a pattern over `frame` (an ImageLabel the caller owns): tiled at the UI scale, crisp. False when
--- there is no pattern.
function UITheme.paint_pattern(img: ImageLabel, kind: string): boolean
	local p = UITheme.pattern(kind)
	if p == nil then
		return false
	end
	local ok = pcall(function()
		(img :: any).ImageContent = p.content
	end)
	if not ok then
		return false
	end
	local t = p.n * math.max(1, math.floor(UITheme.scale + 0.5))
	img.ScaleType = Enum.ScaleType.Tile
	img.TileSize = UDim2.fromOffset(t, t)
	img.ResampleMode = Enum.ResamplerMode.Pixelated
	img.ImageColor3 = Color3.new(1, 1, 1)
	return true
end

-- the preset of this session (Studio: workspace attribute UiStyle)
do
	local want = UITheme.DEFAULT_STYLE
	if IS_ROBLOX then
		local ok, v = pcall(function()
			return workspace:GetAttribute("UiStyle")
		end)
		if ok and type(v) == "string" and UITheme.STYLES[v] ~= nil then
			want = v
		end
	end
	if want ~= "console" then
		UITheme.apply_style(want)
		-- its faces may still have to download: start loading them now (Main requires this module
		-- first thing), so the UI is not first laid out with guessed widths (UIRoot waits FONT_WAIT_S)
		if IS_ROBLOX then
			pcall(function()
				if game:GetService("RunService"):IsClient() then
					task.spawn(UITheme.init)
				end
			end)
		end
	end
end

return UITheme
