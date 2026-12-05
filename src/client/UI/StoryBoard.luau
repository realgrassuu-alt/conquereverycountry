--!nonstrict
-- The story stage's map board (this fork: story): the console screen every scene is played over. The
-- scene's map (its thumbnail from Assets/MapThumbs, or a hi-res board picture once StoryStage.BOARD_ART
-- has one) lies on a dark slate table inside a console frame (1 px hairline, a signal-cyan line along
-- its top and two corner ticks, as UI/GlassPanel), and shows what the step's `stage` says
-- (UI/StoryStage works out the state; Data/Campaign writes it):
--   * the camera pans and zooms smoothly to the step's focus (the free room's middle: what the
--     portraits, the motive strip or the dialogue strip cover is left out of it);
--   * marks are tokens in their owner's colour (Campaign CAST colour; "player" = the player's colour, a
--     neutral grey when nobody owns it) with a white ring, a glyph (capital: crown, base: shield, eraser:
--     atom, antenna: dish, crate, target, star) and the label under it; they drop in one after another;
--   * arrows grow from their start, get a head, and small dots march along them (troops on the way);
--   * zones are soft circles in their owner's colour with a ring that pulses outwards;
--   * a key in the corner says whose colour is whose ("You", then names in the order they came; never a
--     side tag), and the map's name;
--   * effects: whiteout (a white sheet wipes over the map: a ghost of it shows through), redraw (the
--     colour comes back behind a pen line in the player's colour), eraser_charge (rings pulse out of
--     the Eraser while it hums), eraser_fire (a flash, a white blast from the Eraser over the whole map,
--     the table shakes; the map stays wiped), scan (a radar sweeps round the focus; marks blink as it
--     passes them).
-- Everything is raw Roblox instances in the node's own Frame (the board's look needs rotated frames,
-- gradients and clipping); each one's opacity goes through Control._part, so the stage's fade reaches
-- it. Nothing here takes a press: the stage's scrim takes them all.
--
--   StoryBoard.new(ctx)
--   :place(x, y, w, h, bezel)   its rect (logical px) and the frame's width around the map (0: full bleed)
--   :set_room(l, t, r, b)       what covers the board's edges (logical px from each edge of the map area)
--   :set_compact(on)            phone sizes
--   :reset(map)                 a new scene: nothing drawn, the whole of `map`, at once
--   :show(state, fx, instant)   the step's StoryStage state; `fx` plays now; instant: no pan, no stagger
--   :status() -> string         "europe z1.6 marks=3 arrows=1 zones=0 white" (dev)

local UITheme = require("./UITheme")
local W = require("./Widgets")
local UICtx = require("./UICtx")
local UIMaps = require("./UIMaps")
local StoryCast = require("./StoryCast")
local StoryStage = require("./StoryStage")

local StoryBoard = W.class(W.Control)

--- A token's size (logical px; desktop, phone), and how much bigger a capital's and the Eraser's are.
StoryBoard.TOKEN = 34
StoryBoard.TOKEN_COMPACT = 26
StoryBoard.BIG = 1.28
--- A pan takes between these (seconds), more for a longer way.
StoryBoard.PAN_MIN_S = 0.75
StoryBoard.PAN_MAX_S = 1.45
--- A token's drop, the gap between two new ones, an arrow's growth (seconds).
StoryBoard.POP_S = 0.4
StoryBoard.STAGGER_S = 0.14
StoryBoard.GROW_S = 0.65
--- The effects (seconds): the white wipe, the colour coming back, the blast, one turn of the radar,
--- one ring of the charge.
StoryBoard.WIPE_S = 1.1
StoryBoard.REDRAW_S = 1.6
StoryBoard.BLAST_S = 0.85
StoryBoard.SCAN_S = 2.6
StoryBoard.CHARGE_S = 1.3
--- A wiped map: this much white over it (a ghost of the map shows through).
StoryBoard.WHITE_A = 0.88
--- The closest zoom on a map that has no board picture yet (StoryStage.BOARD_ART): the map picker's
--- 512 px thumbnail goes soft past this. The focus point stays in the middle; a board picture (1024 px)
--- gets the data's full zoom.
StoryBoard.THUMB_ZOOM_MAX = 2.2
--- Logical px kept clear round a step's marks when the board frames them in the free room
--- (StoryStage.frame: at the sides and above; below, the mark's name hangs under its token, so its
--- room too), and the pan's length when the free room changes under a step.
StoryBoard.FRAME_PAD = 24.0
StoryBoard.REFRAME_S = 0.4
--- Logical px between two marks' names: a name that would come closer to one drawn before it is
--- hidden (its token stays).
StoryBoard.LABEL_GAP = 2.0
--- A mark's glyph by kind (UiIcons / ArsenalArt / CrateArt names; a missing one leaves a plain token).
StoryBoard.ICON = {
	capital = "crown",
	base = "defense",
	eraser = "atom",
	antenna = "sam",
	crate = "crate",
	target = "target",
	star = "star",
}

local WHITE = Color3.new(1, 1, 1)
local BLACK = Color3.new(0, 0, 0)
--- A mark nobody owns, and the Eraser's glow.
local NEUTRAL = Color3.fromRGB(176, 186, 206)
local ERASER = Color3.fromRGB(222, 206, 255)

local make = UICtx.make

local function px(v: number): number
	return math.floor(v * UITheme.scale + 0.5)
end

local function c3(token: any): Color3
	return UITheme.color3(UITheme.to_rgba(token))
end

--- The marks' own ink over the map. (The theme's OUTLINE is a 1 px slate hairline with no shadow
--- since the console look of 2026-12-03: right for a panel, too faint round a token on a bright map,
--- so the board keeps a near-black edge 2 px wide and a small drop shadow of its own.)
StoryBoard.INK = Color3.fromRGB(4, 8, 12)
StoryBoard.INK_W = 2.0
StoryBoard.DROP_DY = 2.0
StoryBoard.DROP_A = 0.55
--- The frame's corner ticks and top line (as UI/GlassPanel draws a panel's): arm length, thickness,
--- the line's share of the width and its longest (logical px).
StoryBoard.TICK_LEN = 12.0
StoryBoard.TICK_W = 2.0
StoryBoard.HILITE_SHARE = 0.32
StoryBoard.HILITE_MAX = 160.0

local function ink(): Color3
	return StoryBoard.INK
end
local function ink_w(): number
	return math.max(1, px(StoryBoard.INK_W))
end
--- A panel's hairline (the theme's EDGE): its colour and opacity.
local function edge_c(): (Color3, number)
	return UITheme.color3(UITheme.EDGE), UITheme.alpha(UITheme.EDGE)
end

local function round(parent: Instance, r: UDim?)
	make("UICorner", { CornerRadius = r or UDim.new(0.5, 0) }, parent)
end

--- A raw text's font: the theme's display face when it has one, else its own font at `weight`.
local function display(weight: number): any
	local d = rawget(UITheme :: any, "display")
	if type(d) == "function" then
		local ok, f = pcall(d, weight)
		if ok and f ~= nil then
			return f
		end
	elseif typeof(d) == "Font" then
		return d
	end
	return UITheme.font(weight)
end
StoryBoard.display = display

--- Text size (render px) of a raw label of font size `size` (body face; `face` "display" for the
--- display face), never under the touch floor.
local function ts(size: number, face: string?): number
	return UITheme.text_size(math.max(size, UITheme.min_font_size or 0), face)
end
StoryBoard.ts = ts

--- The colour of a `who`, and who it is.
local function who_color(who: string?): Color3
	if who == nil then
		return NEUTRAL
	end
	return StoryCast.info(who).color
end

local function ease_out(k: number): number
	return W.ease(W.TRANS_CUBIC, W.EASE_OUT, k)
end

local function ease_back(k: number): number
	-- (an overshoot: a token lands with a little bounce)
	local t = math.clamp(k, 0, 1)
	local s = 1.9
	local u = t - 1
	return 1 + u * u * ((s + 1) * u + s)
end

function StoryBoard.new(c: any)
	local self = setmetatable({}, StoryBoard.__mt)
	W.Control._init(self)
	self.ctx = c
	self.name = "StoryBoard"
	self:set_mouse_filter(W.MOUSE_IGNORE)
	self._compact = false
	--- the board's size and its frame (logical px), the map area's size, the free room in it
	self._w, self._h, self._bezel = 800.0, 450.0, 8.0
	self._cw, self._ch = 784.0, 434.0
	self._room = { l = 0.0, t = 0.0, r = 0.0, b = 0.0 }
	self._room_to = { l = 0.0, t = 0.0, r = 0.0, b = 0.0 }
	--- the map on show, its picture's width / height, the focus now and the pan on its way
	self._map = ""
	self._aspect = 2.0
	self._focus = { x = 0.5, y = 0.5, zoom = 1.0 }
	self._pan = nil :: any
	--- the step's focus as written (zoom capped) and the map points it frames: { focus, points }
	self._frame = nil :: any
	--- an instant change waits for the next frame's placing
	self._dirty = false
	--- the closest zoom the map's picture allows (THUMB_ZOOM_MAX without a board picture)
	self._zoom_cap = StoryBoard.THUMB_ZOOM_MAX
	self._view = StoryStage.view(2.0, 784.0, 434.0, self._focus, nil)
	self._pic_k = 1.0
	--- what is drawn: key -> record (marks, arrows, zones), and the order they came in
	self._recs = {} :: { [string]: any }
	self._order = {} :: { any }
	--- the wiped map: shown, the white's span over the picture [a, b] (0..1), and the wipe running
	self._white = false
	self._wa, self._wb = 0.0, 0.0
	self._wipe = nil :: any
	self._charging = false
	self._charge_t = 0.0
	self._scan = false
	self._scan_k = 0.0
	self._scan_t = 0.0
	self._blast = nil :: any
	self._flash = 0.0
	self._shake = 0.0
	self._t = 0.0
	self._legend_key = ""
	self:_build()
	self:set_process(true)
	return self
end

-- ---------------------------------------------------------------------------------------------
-- Building
-- ---------------------------------------------------------------------------------------------

--- `inst`'s `prop` follows the stage's fade at opacity `a` (0..1).
function StoryBoard._op(self, inst: Instance, prop: string, a: number)
	self:_part(inst, prop, math.clamp(a, 0, 1))
end

--- Destroys `inst` and forgets the opacities of it and everything in it.
function StoryBoard._kill(self, inst: Instance?)
	if inst == nil then
		return
	end
	for _, d in inst:GetDescendants() do
		self:_drop_part(d)
	end
	self:_drop_part(inst)
	inst:Destroy()
end

function StoryBoard._build(self)
	local T = UITheme
	local root = self.gui
	root.ClipsDescendants = false
	-- the frame: a console panel (slate, a 1 px hairline, a soft shadow round it)
	local sh = T.to_rgba(T.SHADOW)
	local hard = make("Frame", {
		Name = "Shadow",
		BackgroundColor3 = sh.color,
		BorderSizePixel = 0,
		AnchorPoint = Vector2.new(0.5, 0.5),
		Position = UDim2.new(0.5, 0, 0.5, px(3)),
		Size = UDim2.new(1, px(6), 1, px(6)),
		ZIndex = 1,
	}, root)
	round(hard, UDim.new(0, px(T.R_LG + 2)))
	self:_op(hard, "BackgroundTransparency", sh.alpha * 0.8)
	local bezel = make("Frame", {
		Name = "Bezel",
		BackgroundColor3 = c3(T.WINDOW),
		BorderSizePixel = 0,
		Size = UDim2.fromScale(1, 1),
		ZIndex = 2,
	}, root)
	round(bezel, UDim.new(0, px(T.R_LG)))
	local ec, ea = edge_c()
	local edge = make("UIStroke", {
		ApplyStrokeMode = Enum.ApplyStrokeMode.Border,
		Color = ec,
		Thickness = 1,
	}, bezel)
	self:_op(bezel, "BackgroundTransparency", 0.97)
	self:_op(edge, "Transparency", ea)
	self._bezel_f = bezel
	self._bezel_hard = hard
	self._bezel_edge = edge
	-- the console's signal line along the frame's top, fading out to the right
	local tick = T.to_rgba(T.TICK)
	local hilite = make("Frame", {
		Name = "Hilite",
		BackgroundColor3 = c3(T.AMBER),
		BorderSizePixel = 0,
		ZIndex = 5,
	}, root)
	make("UIGradient", {
		Transparency = NumberSequence.new({
			NumberSequenceKeypoint.new(0.0, 0.0),
			NumberSequenceKeypoint.new(0.6, 0.35),
			NumberSequenceKeypoint.new(1.0, 1.0),
		}),
	}, hilite)
	self:_op(hilite, "BackgroundTransparency", 1.0)
	self._hilite = hilite
	-- the table: the map area (clips everything drawn on it)
	local clip = make("Frame", {
		Name = "Table",
		BackgroundColor3 = c3(T.GLASS_RAISED),
		BorderSizePixel = 0,
		ClipsDescendants = true,
		ZIndex = 3,
	}, root)
	make("UIGradient", {
		Rotation = 90,
		Color = ColorSequence.new(Color3.new(1, 1, 1), Color3.new(0.55, 0.6, 0.7)),
	}, clip)
	self:_op(clip, "BackgroundTransparency", 1.0)
	self._clip = clip
	-- the map's picture, its grid, and the white sheet over it
	local pic = make("ImageLabel", {
		Name = "Map",
		BackgroundTransparency = 1,
		BorderSizePixel = 0,
		ScaleType = Enum.ScaleType.Stretch,
		-- (crisp pixels like the game's map: the owner, 2026-12-04: "why is stuff blrured now unblur it")
		ResampleMode = Enum.ResamplerMode.Pixelated,
		Image = "",
		ZIndex = 1,
	}, clip)
	self:_op(pic, "ImageTransparency", 1.0)
	self._pic = pic
	for k = 1, 9 do
		for _, vertical in { true, false } do
			local line = make("Frame", {
				Name = "Grid",
				BackgroundColor3 = WHITE,
				BorderSizePixel = 0,
				AnchorPoint = Vector2.new(0.5, 0.5),
				Position = if vertical then UDim2.fromScale(k / 10, 0.5) else UDim2.fromScale(0.5, k / 10),
				Size = if vertical then UDim2.new(0, 1, 1, 0) else UDim2.new(1, 0, 0, 1),
				ZIndex = 2,
			}, pic)
			self:_op(line, "BackgroundTransparency", 0.07)
		end
	end
	local white = make("Frame", {
		Name = "Whiteout",
		BackgroundColor3 = Color3.fromRGB(248, 250, 255),
		BorderSizePixel = 0,
		Size = UDim2.fromScale(0, 1),
		Visible = false,
		ZIndex = 3,
	}, pic)
	self:_op(white, "BackgroundTransparency", StoryBoard.WHITE_A)
	self._white_f = white
	-- the wipe's leading edge: a bright band (white for the wipe, the player's colour for the redraw)
	local band = make("Frame", {
		Name = "Edge",
		BackgroundColor3 = WHITE,
		BorderSizePixel = 0,
		AnchorPoint = Vector2.new(0.5, 0),
		Size = UDim2.new(0, px(10), 1, 0),
		Visible = false,
		ZIndex = 4,
	}, pic)
	make("UIGradient", {
		Transparency = NumberSequence.new({
			NumberSequenceKeypoint.new(0, 1),
			NumberSequenceKeypoint.new(0.5, 0),
			NumberSequenceKeypoint.new(1, 1),
		}),
	}, band)
	self:_op(band, "BackgroundTransparency", 1.0)
	self._band = band
	-- the layers: zones under arrows under marks under the effects
	local function layer(name: string, z: number): Frame
		return make("Frame", {
			Name = name,
			BackgroundTransparency = 1,
			BorderSizePixel = 0,
			Size = UDim2.fromScale(1, 1),
			ZIndex = z,
		}, clip)
	end
	self._zones_l = layer("Zones", 3)
	self._arrows_l = layer("Arrows", 4)
	self._marks_l = layer("Marks", 5)
	self._fx_l = layer("Fx", 6)
	-- a shade round the table's edges: the eye goes to the middle
	for _, side in { "top", "bottom", "left", "right" } do
		local horiz = side == "top" or side == "bottom"
		local f = make("Frame", {
			Name = "Shade",
			BackgroundColor3 = BLACK,
			BorderSizePixel = 0,
			AnchorPoint = Vector2.new(if side == "right" then 1 else 0, if side == "bottom" then 1 else 0),
			Position = UDim2.fromScale(if side == "right" then 1 else 0, if side == "bottom" then 1 else 0),
			Size = if horiz then UDim2.fromScale(1, 0.14) else UDim2.fromScale(0.08, 1),
			ZIndex = 7,
		}, clip)
		local rot = if side == "top" then 90 elseif side == "bottom" then -90 elseif side == "left" then 0 else 180
		make("UIGradient", {
			Rotation = rot,
			Transparency = NumberSequence.new(0.0, 1.0),
		}, f)
		self:_op(f, "BackgroundTransparency", 0.42)
	end
	-- the flash of a blast (over everything on the table)
	local flash = make("Frame", {
		Name = "Flash",
		BackgroundColor3 = WHITE,
		BorderSizePixel = 0,
		Size = UDim2.fromScale(1, 1),
		Visible = false,
		ZIndex = 9,
	}, clip)
	self:_op(flash, "BackgroundTransparency", 0.0)
	self._flash_f = flash
	-- the map's name, bottom right
	local plate = make("TextLabel", {
		Name = "MapName",
		BackgroundColor3 = c3(T.WINDOW),
		BorderSizePixel = 0,
		AnchorPoint = Vector2.new(1, 1),
		AutomaticSize = Enum.AutomaticSize.X,
		FontFace = display(700),
		TextColor3 = c3(T.TEXT_2),
		Text = "",
		ZIndex = 8,
	}, clip)
	round(plate, UDim.new(0, px(T.R_MD)))
	make("UIPadding", { PaddingLeft = UDim.new(0, px(10)), PaddingRight = UDim.new(0, px(10)) }, plate)
	local plate_edge = make("UIStroke", {
		ApplyStrokeMode = Enum.ApplyStrokeMode.Border,
		Color = ec,
		Thickness = 1,
	}, plate)
	self:_op(plate, "BackgroundTransparency", 0.92)
	self:_op(plate, "TextTransparency", 1.0)
	self:_op(plate_edge, "Transparency", ea)
	self._plate = plate
	-- a compass, top right (desktop)
	local compass = make("Frame", {
		Name = "Compass",
		BackgroundColor3 = c3(T.WINDOW),
		BorderSizePixel = 0,
		AnchorPoint = Vector2.new(1, 0),
		ZIndex = 8,
	}, clip)
	round(compass)
	local ring = make("UIStroke", { Color = ec, Thickness = 1 }, compass)
	local needle = make("Frame", {
		Name = "Needle",
		BackgroundColor3 = c3(T.RED),
		BorderSizePixel = 0,
		AnchorPoint = Vector2.new(0.5, 1),
		Position = UDim2.fromScale(0.5, 0.5),
		Size = UDim2.new(0, px(3), 0.36, 0),
		ZIndex = 9,
	}, compass)
	local n = make("TextLabel", {
		Name = "N",
		BackgroundTransparency = 1,
		AnchorPoint = Vector2.new(0.5, 0),
		Position = UDim2.new(0.5, 0, 0.5, px(1)),
		Size = UDim2.fromScale(1, 0.4),
		FontFace = display(700),
		Text = "N",
		TextColor3 = c3(T.AMBER),
		TextScaled = true,
		ZIndex = 9,
	}, compass)
	self:_op(compass, "BackgroundTransparency", 0.92)
	self:_op(ring, "Transparency", ea)
	self:_op(needle, "BackgroundTransparency", 0.95)
	self:_op(n, "TextTransparency", 0.95)
	self._compass = compass
	-- the console's corner ticks: top left and bottom right, in the accent
	self._brackets = {}
	for _, corner_at in { { 0, 0 }, { 1, 1 } } do
		for _, horiz in { true, false } do
			local b = make("Frame", {
				Name = "Tick",
				BackgroundColor3 = tick.color,
				BorderSizePixel = 0,
				AnchorPoint = Vector2.new(corner_at[1], corner_at[2]),
				Position = UDim2.fromScale(corner_at[1], corner_at[2]),
				ZIndex = 5,
			}, root)
			self:_op(b, "BackgroundTransparency", tick.alpha)
			table.insert(self._brackets, { frame = b, horiz = horiz })
		end
	end
	-- the key: whose colour is whose
	local legend = make("Frame", {
		Name = "Key",
		BackgroundColor3 = c3(T.WINDOW),
		BorderSizePixel = 0,
		AnchorPoint = Vector2.new(0, 1),
		AutomaticSize = Enum.AutomaticSize.XY,
		Visible = false,
		ZIndex = 8,
	}, clip)
	round(legend, UDim.new(0, px(T.R_LG)))
	local legend_edge = make("UIStroke", {
		ApplyStrokeMode = Enum.ApplyStrokeMode.Border,
		Color = ec,
		Thickness = 1,
	}, legend)
	self:_op(legend, "BackgroundTransparency", 0.92)
	self:_op(legend_edge, "Transparency", ea)
	self._legend = legend
	self._legend_rows = {} :: { Instance }
end

-- ---------------------------------------------------------------------------------------------
-- Layout
-- ---------------------------------------------------------------------------------------------

function StoryBoard.set_compact(self, on: boolean)
	self._compact = on == true
end

--- The board's rect (logical px, in its parent) and its frame's width (0: the map runs to the edges).
function StoryBoard.place(self, x: number, y: number, w: number, h: number, bezel: number?)
	local b = math.max(0, bezel or 0)
	self._w, self._h, self._bezel = w, h, b
	self._cw, self._ch = math.max(1, w - 2 * b), math.max(1, h - 2 * b)
	self:set_offsets(x, y, x + w, y + h)
	local clip = self._clip
	clip.Position = UDim2.fromOffset(px(b), px(b))
	clip.Size = UDim2.new(1, -2 * px(b), 1, -2 * px(b))
	local framed = b > 0
	self._bezel_f.Visible = framed
	self._bezel_hard.Visible = framed
	for _, br in self._brackets do
		br.frame.Visible = framed
		local len, thick = px(StoryBoard.TICK_LEN), math.max(1, px(StoryBoard.TICK_W))
		br.frame.Size = if br.horiz then UDim2.fromOffset(len, thick) else UDim2.fromOffset(thick, len)
	end
	self._hilite.Visible = framed
	local hw = math.min(StoryBoard.HILITE_MAX, w * StoryBoard.HILITE_SHARE)
	self._hilite.Position = UDim2.fromOffset(px(UITheme.R_LG), 0)
	self._hilite.Size = UDim2.fromOffset(px(hw), math.max(1, px(1.5)))
	-- the corner pieces: the map's name, the compass, the key
	local fs = if self._compact then 10 else 12
	self._plate.TextSize = ts(fs, "display")
	self._plate.Size = UDim2.fromOffset(0, px(fs + 12))
	local cs = if self._compact then 0 else 34
	self._compass.Visible = cs > 0
	self._compass.Size = UDim2.fromOffset(px(cs), px(cs))
	self._legend_key = "" -- (its type size may have changed)
	self:_place_corners()
	self:_refresh_legend()
	self:_reframe(true)
	self:_update(0.0, true)
end

--- What covers the map area's edges (logical px): the focus is centred in what is left and the step's
--- marks are panned into it (the picture still covers the whole map area). A change slides there.
function StoryBoard.set_room(self, l: number, t: number, r: number, b: number, instant: boolean?)
	local was = self._room_to
	self._room_to = { l = math.max(0, l), t = math.max(0, t), r = math.max(0, r), b = math.max(0, b) }
	local rt = self._room_to
	if instant then
		self._room = table.clone(rt)
		self._dirty = true
	end
	self:_place_corners()
	if instant or was.l ~= rt.l or was.t ~= rt.t or was.r ~= rt.r or was.b ~= rt.b then
		self:_reframe(instant)
	end
end

-- (what the board frames: a step's marks (rank 1: a capital or a mark with a name of its own; 2: the
-- others), its arrows' ends and its zones' middles (3))
local function frame_points(state: any): { any }
	local pts = {}
	for _, m in state.marks or {} do
		table.insert(pts, { x = m.x, y = m.y, rank = if m.kind == "capital" or m.label ~= nil then 1 else 2 })
	end
	for _, a in state.arrows or {} do
		table.insert(pts, { x = a.from.x, y = a.from.y, rank = 3 })
		table.insert(pts, { x = a.to.x, y = a.to.y, rank = 3 })
	end
	for _, z in state.zones or {} do
		table.insert(pts, { x = z.x, y = z.y, rank = 3 })
	end
	return pts
end

--- The focus the step wants on this board and free room: its own, moved so its marks lie in the free
--- room when they fit there (StoryStage.frame).
function StoryBoard._framed(self): any
	local fr = self._frame
	local focus = if fr ~= nil then fr.focus else { x = 0.5, y = 0.5, zoom = 1.0 }
	return StoryStage.frame(self._aspect, self._cw, self._ch, focus, self._room_to, if fr ~= nil then fr.points else nil, self:_frame_pad())
end

--- The room kept clear round the framed marks: FRAME_PAD, and below a mark its token's lower half and
--- its name.
function StoryBoard._frame_pad(self): any
	local g = StoryBoard.FRAME_PAD
	local fs = if self._compact then 10 else 12
	local hang = self:_token_px("capital") * 0.5 + 4.0 + fs + 9.0
	return { l = g, t = g, r = g, b = math.max(g, hang + 6.0) }
end

--- The free room or the board's size changed under a step: the pan on its way ends at the new framing,
--- or a short pan there starts (`instant`: there at once).
function StoryBoard._reframe(self, instant: boolean?)
	if self._frame == nil then
		return
	end
	local to = self:_framed()
	local pan = self._pan
	if instant then
		self._focus = to
		self._pan = nil
		self._dirty = true
	elseif pan ~= nil then
		pan.to = to
	else
		local from = StoryStage.frame(self._aspect, self._cw, self._ch, self._focus, self._room, nil)
		local far = math.abs(to.x - from.x) + math.abs(to.y - from.y) + math.abs(math.log(to.zoom / from.zoom)) + math.abs(math.log(to.boost / from.boost))
		if far > 1e-4 then
			self._pan = { from = from, to = to, t = 0.0, d = StoryBoard.REFRAME_S }
		end
	end
end

--- The key, the name and the compass inside the free room's corners.
function StoryBoard._place_corners(self)
	local r = self._room_to
	local m = if self._compact then 6 else 10
	self._legend.Position = UDim2.new(0, px(r.l + m), 1, -px(r.b + m))
	self._plate.Position = UDim2.new(1, -px(r.r + m), 1, -px(r.b + m))
	self._compass.Position = UDim2.new(1, -px(r.r + m), 0, px(r.t + m))
end

-- ---------------------------------------------------------------------------------------------
-- The map
-- ---------------------------------------------------------------------------------------------

--- The map `id`'s picture and its shape. (No picture: the table and its grid alone.)
function StoryBoard._set_map(self, id: string)
	self._map = id
	local entry = UIMaps.get(id)
	local key = UIMaps.norm(id)
	local art = StoryStage.BOARD_ART[key] or StoryStage.BOARD_ART[id]
	local has_art = type(art) == "string" and art ~= ""
	self._pic.Image = if has_art
		then art
		elseif entry ~= nil and type(entry.thumb) == "string" then entry.thumb
		else ""
	self._zoom_cap = if has_art then StoryStage.ZOOM_MAX else math.min(StoryStage.ZOOM_MAX, StoryBoard.THUMB_ZOOM_MAX)
	local w = if entry ~= nil then tonumber(entry.width) else nil
	local h = if entry ~= nil then tonumber(entry.height) else nil
	self._aspect = if w ~= nil and h ~= nil and h > 0 then w / h elseif key == "world" then 2.0 else 1.4
	self._plate.Text = if entry ~= nil and type(entry.name) == "string" then entry.name else UIMaps.name_of(id)
	self._pic_k = 0.0
end

--- A new scene: nothing drawn, no effect, the whole of `map` at once.
function StoryBoard.reset(self, map: string?)
	for key in self._recs do
		self:_drop_rec(key, true)
	end
	table.clear(self._order)
	self:_set_map(if type(map) == "string" and map ~= "" then map else StoryStage.DEFAULT_MAP)
	self._focus = { x = 0.5, y = 0.5, zoom = 1.0 }
	self._pan = nil
	self._frame = nil
	self._room = table.clone(self._room_to)
	self:_set_white(false, nil)
	self._charging = false
	self._scan = false
	self._scan_k = 0.0
	self:_kill_fx()
	self._flash = 0.0
	self._shake = 0.0
	self._legend_key = ""
	self:_update(0.0, true)
end

-- ---------------------------------------------------------------------------------------------
-- A step
-- ---------------------------------------------------------------------------------------------

local function mark_key(m: any): string
	return string.format("m|%s|%.4f|%.4f|%s|%s", m.kind, m.x, m.y, tostring(m.who), tostring(m.label))
end

local function arrow_key(a: any): string
	return string.format("a|%.4f|%.4f|%.4f|%.4f|%s", a.from.x, a.from.y, a.to.x, a.to.y, tostring(a.who))
end

local function zone_key(z: any): string
	return string.format("z|%.4f|%.4f|%.4f|%s", z.x, z.y, z.r, tostring(z.who))
end

--- The step's state (StoryStage): the map, a pan to its focus, what is new drawn in (what is gone
--- fades), the white and the Eraser's hum, and `fx`. `instant`: all of it at once (a jump).
function StoryBoard.show(self, state: any, fx: string?, instant: boolean?)
	if type(state) ~= "table" then
		return
	end
	local ctx = self.ctx
	local new_map = state.map ~= self._map
	if new_map then
		-- (another map: what was drawn on the old one goes with it)
		for key in self._recs do
			self:_drop_rec(key, instant)
		end
		self:_set_map(state.map)
		self._focus = { x = 0.5, y = 0.5, zoom = 1.0 }
		self._pan = nil
		self:_set_white(false, nil)
		if instant then
			self._pic_k = 1.0
		end
	end
	-- the pan (no closer than the map's picture allows), to the step's focus moved so its marks lie in
	-- the free room (from the focus the board shows now: a pan never stands still at a map's edge)
	local want_focus = state.focus or { x = 0.5, y = 0.5, zoom = 1.0 }
	self._frame = {
		focus = { x = want_focus.x, y = want_focus.y, zoom = math.min(want_focus.zoom, self._zoom_cap) },
		points = frame_points(state),
	}
	local to = self:_framed()
	local from = StoryStage.frame(self._aspect, self._cw, self._ch, self._focus, self._room, nil)
	local far = math.abs(to.x - from.x)
		+ math.abs(to.y - from.y)
		+ (math.abs(math.log(to.zoom / from.zoom)) + math.abs(math.log(to.boost / from.boost))) * 0.6
	local pan_s = 0.0
	if instant then
		self._focus = table.clone(to)
		self._pan = nil
	elseif far > 1e-4 then
		pan_s = StoryBoard.PAN_MIN_S + (StoryBoard.PAN_MAX_S - StoryBoard.PAN_MIN_S) * math.clamp(far / 0.8, 0, 1)
		-- (on a new map, a beat on the whole map first)
		self._pan = { from = table.clone(from), to = table.clone(to), t = if new_map then -0.35 else 0.0, d = pan_s }
	else
		-- (already there: an older pan must not carry on past it)
		self._pan = nil
	end
	-- what is drawn: the new comes in after most of the pan, one after another
	local want = {} :: { [string]: any }
	local fresh = {} :: { any }
	local function want_rec(key: string, kind: string, data: any)
		want[key] = true
		if self._recs[key] == nil or self._recs[key].dying then
			if self._recs[key] ~= nil then
				self:_drop_rec(key, true)
			end
			table.insert(fresh, { key = key, kind = kind, data = data })
		end
	end
	for _, z in state.zones or {} do
		want_rec(zone_key(z), "zone", z)
	end
	for _, m in state.marks or {} do
		want_rec(mark_key(m), "mark", m)
	end
	for _, a in state.arrows or {} do
		want_rec(arrow_key(a), "arrow", a)
	end
	for key, rec in self._recs do
		if not want[key] and not rec.dying then
			self:_drop_rec(key, instant)
		end
	end
	local delay = if instant then 0.0 else pan_s * 0.55 + (if new_map then 0.35 else 0.0)
	local popped = false
	for i, f in fresh do
		local d = if instant then 0.0 else delay + (i - 1) * StoryBoard.STAGGER_S
		local rec
		if f.kind == "mark" then
			rec = self:_new_mark(f.data, d)
			popped = true
		elseif f.kind == "arrow" then
			rec = self:_new_arrow(f.data, d)
		else
			rec = self:_new_zone(f.data, d)
		end
		rec.key = f.key
		if instant then
			rec.k = 1.0
			rec.grow = 1.0
			rec.delay = 0.0
			self:_alpha(rec, 1.0)
		end
		self._recs[f.key] = rec
		table.insert(self._order, rec)
	end
	if popped and not instant then
		task.delay(delay, function()
			if self.visible then
				ctx:sfx("expand_pop", -12.0)
			end
		end)
	end
	-- the white, the hum, the radar
	local wipe_fx = if fx == "whiteout" or fx == "redraw" or fx == "eraser_fire" then fx else nil
	if instant or wipe_fx == nil then
		if state.white ~= self._white or instant then
			self:_set_white(state.white == true, nil)
		end
	end
	self._charging = state.charging == true
	self._scan = fx == "scan" and not instant
	if fx == "scan" and instant then
		self._scan = true
	end
	if not instant and wipe_fx ~= nil then
		self:_play_fx(wipe_fx, pan_s)
	elseif not instant and fx == "eraser_charge" then
		ctx:sfx("alarm", -14.0)
	elseif not instant and fx == "scan" then
		ctx:sfx("tick", -10.0)
	end
	self:_refresh_legend()
	self:_update(0.0, true)
end

-- ---------------------------------------------------------------------------------------------
-- Marks, arrows, zones
-- ---------------------------------------------------------------------------------------------

--- A record's look at opacity `a` (each part at its own share of it).
function StoryBoard._alpha(self, rec: any, a: number)
	rec.a = a
	for _, p in rec.parts do
		self:_part(p[1], p[2], math.clamp(p[3] * a, 0, 1))
	end
end

function StoryBoard._drop_rec(self, key: string, now: boolean?)
	local rec = self._recs[key]
	if rec == nil then
		return
	end
	if now then
		self._recs[key] = nil
		local i = table.find(self._order, rec)
		if i ~= nil then
			table.remove(self._order, i)
		end
		self:_kill(rec.root)
		if rec.extra ~= nil then
			for _, inst in rec.extra do
				self:_kill(inst)
			end
		end
		return
	end
	rec.dying = true
	rec.die_k = 0.0
end

local function part(list: { any }, inst: Instance, prop: string, a: number)
	table.insert(list, { inst, prop, a })
end

function StoryBoard._token_px(self, kind: string): number
	local base = if self._compact then StoryBoard.TOKEN_COMPACT else StoryBoard.TOKEN
	return if kind == "capital" or kind == "eraser" then base * StoryBoard.BIG else base
end

function StoryBoard._new_mark(self, m: any, delay: number): any
	local T = UITheme
	local size = self:_token_px(m.kind)
	local col = who_color(m.who)
	local parts = {}
	local root = make("Frame", {
		Name = "Mark",
		BackgroundTransparency = 1,
		AnchorPoint = Vector2.new(0.5, 0.5),
		Size = UDim2.fromOffset(px(size), px(size)),
		ZIndex = 1,
	}, self._marks_l)
	local scale = make("UIScale", { Scale = 0.01 }, root)
	local target = m.kind == "target"
	-- a soft glow behind the big ones (and the ring a target pulses with)
	local halo = nil
	if m.kind == "capital" or m.kind == "eraser" or target then
		halo = make("Frame", {
			Name = "Halo",
			BackgroundColor3 = if m.kind == "eraser" then ERASER else col,
			BorderSizePixel = 0,
			AnchorPoint = Vector2.new(0.5, 0.5),
			Position = UDim2.fromScale(0.5, 0.5),
			Size = UDim2.fromScale(1.9, 1.9),
			ZIndex = 1,
		}, root)
		round(halo)
		part(parts, halo, "BackgroundTransparency", if target then 0.0 else 0.28)
		if target then
			local hs = make("UIStroke", { Color = col, Thickness = math.max(2, px(2.5)) }, halo)
			part(parts, hs, "Transparency", 0.9)
		end
	end
	-- the token, a flat console marker: a small drop shadow, the face in the owner's colour with the
	-- board's dark ink round it, a thin light rim inside, the glyph
	local hard = make("Frame", {
		Name = "Shadow",
		BackgroundColor3 = BLACK,
		BorderSizePixel = 0,
		AnchorPoint = Vector2.new(0.5, 0.5),
		Position = UDim2.new(0.5, 0, 0.5, px(StoryBoard.DROP_DY)),
		Size = UDim2.new(1, px(2), 1, px(2)),
		ZIndex = 2,
	}, root)
	round(hard)
	part(parts, hard, "BackgroundTransparency", if target then 0.0 else StoryBoard.DROP_A)
	local disc = make("Frame", {
		Name = "Disc",
		BackgroundColor3 = if target then WHITE else col,
		BorderSizePixel = 0,
		AnchorPoint = Vector2.new(0.5, 0.5),
		Position = UDim2.fromScale(0.5, 0.5),
		Size = UDim2.fromScale(1, 1),
		ZIndex = 3,
	}, root)
	round(disc)
	if not target then
		make("UIGradient", {
			Rotation = 90,
			Color = ColorSequence.new(WHITE, Color3.new(0.86, 0.88, 0.9)),
		}, disc)
	end
	local ring = make("UIStroke", {
		ApplyStrokeMode = Enum.ApplyStrokeMode.Border,
		Color = if target then col else ink(),
		Thickness = if target then math.max(2, px(3)) else math.max(2, ink_w()),
	}, disc)
	part(parts, disc, "BackgroundTransparency", if target then 0.0 else 1.0)
	part(parts, ring, "Transparency", 1.0)
	if not target then
		-- (a thin light rim inside the outline: the token reads on the dark sea too)
		local rim = make("Frame", {
			Name = "Rim",
			BackgroundTransparency = 1,
			BorderSizePixel = 0,
			AnchorPoint = Vector2.new(0.5, 0.5),
			Position = UDim2.fromScale(0.5, 0.5),
			Size = UDim2.new(1, -px(3), 1, -px(3)),
			ZIndex = 4,
		}, disc)
		round(rim)
		local rs = make("UIStroke", { Color = WHITE, Thickness = 1 }, rim)
		part(parts, rs, "Transparency", 0.55)
	end
	local icon = T.icon(StoryBoard.ICON[m.kind] or "")
	if icon ~= nil then
		local glyph = make("ImageLabel", {
			Name = "Glyph",
			BackgroundTransparency = 1,
			Image = icon,
			ImageColor3 = if target then col else WHITE,
			AnchorPoint = Vector2.new(0.5, 0.5),
			Position = UDim2.fromScale(0.5, 0.5),
			Size = UDim2.fromScale(if target then 0.9 else 0.6, if target then 0.9 else 0.6),
			ZIndex = 5,
		}, disc)
		part(parts, glyph, "ImageTransparency", 1.0)
	end
	-- the label: the data's, or for a capital or a base its owner's name
	local text = m.label
	if text == nil and m.who ~= nil and (m.kind == "capital" or m.kind == "base") then
		local i = StoryCast.info(m.who)
		text = if i.player then "You" else i.short
	end
	local label = nil
	local label_w, label_h = 0.0, 0.0
	if text ~= nil then
		local fs = if self._compact then 10 else 12
		label_w = T.measure_text(text, fs, 700, nil, false, "display") + 12.0
		label_h = fs + 9.0
		label = make("TextLabel", {
			Name = "Label",
			BackgroundColor3 = c3(T.WINDOW),
			BorderSizePixel = 0,
			AnchorPoint = Vector2.new(0.5, 0),
			Position = UDim2.new(0.5, 0, 1, px(4)),
			Size = UDim2.fromOffset(0, px(fs + 9)),
			AutomaticSize = Enum.AutomaticSize.X,
			FontFace = display(700),
			TextSize = ts(fs, "display"),
			TextColor3 = WHITE,
			Text = text,
			ZIndex = 5,
		}, root)
		round(label, UDim.new(0, px(T.R_SM)))
		make("UIPadding", { PaddingLeft = UDim.new(0, px(6)), PaddingRight = UDim.new(0, px(6)) }, label)
		local ls = make("UIStroke", {
			ApplyStrokeMode = Enum.ApplyStrokeMode.Border,
			Color = ink(),
			Thickness = 1,
		}, label)
		-- (the owner's colour as a stripe along the name's foot)
		local stripe = make("Frame", {
			Name = "Stripe",
			BackgroundColor3 = col,
			BorderSizePixel = 0,
			AnchorPoint = Vector2.new(0.5, 1),
			Position = UDim2.fromScale(0.5, 1),
			Size = UDim2.new(1, 0, 0, math.max(2, px(2))),
			ZIndex = 6,
		}, label)
		part(parts, label, "BackgroundTransparency", 0.94)
		part(parts, label, "TextTransparency", 1.0)
		part(parts, ls, "Transparency", 1.0)
		part(parts, stripe, "BackgroundTransparency", 1.0)
	end
	local rec = {
		kind = "mark",
		data = m,
		root = root,
		scale = scale,
		halo = halo,
		size = size,
		label = label,
		label_w = label_w,
		label_h = label_h,
		parts = parts,
		k = 0.0,
		delay = delay,
		dying = false,
		ping = -10.0,
		phase = math.random() * 6.0,
	}
	self:_alpha(rec, 0.0)
	return rec
end

function StoryBoard._new_arrow(self, a: any, delay: number): any
	local T = UITheme
	local col = who_color(a.who)
	local parts = {}
	local root = make("Frame", {
		Name = "Arrow",
		BackgroundTransparency = 1,
		Size = UDim2.fromScale(1, 1),
		ZIndex = 1,
	}, self._arrows_l)
	local under = make("Frame", {
		Name = "Under",
		BackgroundColor3 = ink(),
		BorderSizePixel = 0,
		AnchorPoint = Vector2.new(0.5, 0.5),
		ZIndex = 1,
	}, root)
	round(under)
	local line = make("Frame", {
		Name = "Line",
		BackgroundColor3 = col,
		BorderSizePixel = 0,
		AnchorPoint = Vector2.new(0.5, 0.5),
		ZIndex = 2,
	}, root)
	round(line)
	make("UIGradient", {
		Transparency = NumberSequence.new({
			NumberSequenceKeypoint.new(0, 0.55),
			NumberSequenceKeypoint.new(0.35, 0.0),
			NumberSequenceKeypoint.new(1, 0.0),
		}),
	}, line)
	part(parts, under, "BackgroundTransparency", 0.75)
	part(parts, line, "BackgroundTransparency", 1.0)
	-- the head: the kit's "play" triangle (two bars when the place has no such glyph)
	local icon = T.icon("play")
	local head_under, head
	if icon ~= nil then
		head_under = make("ImageLabel", {
			Name = "HeadUnder",
			BackgroundTransparency = 1,
			Image = icon,
			ImageColor3 = ink(),
			AnchorPoint = Vector2.new(0.5, 0.5),
			ZIndex = 3,
		}, root)
		head = make("ImageLabel", {
			Name = "Head",
			BackgroundTransparency = 1,
			Image = icon,
			ImageColor3 = col,
			AnchorPoint = Vector2.new(0.5, 0.5),
			ZIndex = 4,
		}, root)
		part(parts, head_under, "ImageTransparency", 0.8)
		part(parts, head, "ImageTransparency", 1.0)
	end
	local bars = {}
	if icon == nil then
		for _ = 1, 2 do
			local b = make("Frame", {
				Name = "Barb",
				BackgroundColor3 = col,
				BorderSizePixel = 0,
				AnchorPoint = Vector2.new(0.5, 0.5),
				ZIndex = 4,
			}, root)
			round(b)
			part(parts, b, "BackgroundTransparency", 1.0)
			table.insert(bars, b)
		end
	end
	-- three dots marching along it
	local dots = {}
	for _ = 1, 3 do
		local d = make("Frame", {
			Name = "Dot",
			BackgroundColor3 = WHITE,
			BorderSizePixel = 0,
			AnchorPoint = Vector2.new(0.5, 0.5),
			ZIndex = 5,
		}, root)
		round(d)
		table.insert(dots, d)
	end
	local rec = {
		kind = "arrow",
		data = a,
		root = root,
		under = under,
		line = line,
		head = head,
		head_under = head_under,
		bars = bars,
		dots = dots,
		parts = parts,
		k = 0.0,
		grow = 0.0,
		delay = delay,
		dying = false,
		phase = math.random(),
	}
	self:_alpha(rec, 0.0)
	for _, d in dots do
		self:_part(d, "BackgroundTransparency", 0.0)
	end
	return rec
end

function StoryBoard._new_zone(self, z: any, delay: number): any
	local col = who_color(z.who)
	local parts = {}
	local root = make("Frame", {
		Name = "Zone",
		BackgroundColor3 = col,
		BorderSizePixel = 0,
		AnchorPoint = Vector2.new(0.5, 0.5),
		ZIndex = 1,
	}, self._zones_l)
	round(root)
	local edge = make("UIStroke", { Color = col, Thickness = math.max(2, px(2)) }, root)
	part(parts, root, "BackgroundTransparency", 0.2)
	part(parts, edge, "Transparency", 0.85)
	local pulse = make("Frame", {
		Name = "Pulse",
		BackgroundTransparency = 1,
		BorderSizePixel = 0,
		AnchorPoint = Vector2.new(0.5, 0.5),
		Position = UDim2.fromScale(0.5, 0.5),
		Size = UDim2.fromScale(1, 1),
		ZIndex = 2,
	}, root)
	round(pulse)
	local pulse_edge = make("UIStroke", { Color = col:Lerp(WHITE, 0.3), Thickness = math.max(2, px(2)) }, pulse)
	local pscale = make("UIScale", { Scale = 1 }, pulse)
	local rec = {
		kind = "zone",
		data = z,
		root = root,
		pulse_edge = pulse_edge,
		pscale = pscale,
		parts = parts,
		k = 0.0,
		delay = delay,
		dying = false,
		phase = math.random(),
	}
	self:_alpha(rec, 0.0)
	self:_part(pulse_edge, "Transparency", 0.0)
	return rec
end

-- ---------------------------------------------------------------------------------------------
-- The key
-- ---------------------------------------------------------------------------------------------

--- Who is on the board (marks, arrows, zones that are not going): the player first, then everybody
--- else in the order they came on the board. Names and colours only: the key never says whose side
--- anybody is on (no "Bad guy" tag; the player works that out). -> { { who, name, color, tag } }
--- (`tag` is always nil now; the row still draws one if a later caller sets it.)
function StoryBoard._who_list(self): { any }
	local seen = {}
	local list = {}
	for _, rec in self._order do
		local who = if rec.dying then nil else rec.data.who
		if who ~= nil and not seen[who] then
			seen[who] = true
			local i = StoryCast.info(who)
			table.insert(list, {
				who = who,
				name = if i.player then "You" else i.short,
				color = i.color,
				tag = nil,
				rank = if i.player then 0 else 1,
				at = #list + 1,
			})
		end
	end
	table.sort(list, function(a, b)
		if a.rank ~= b.rank then
			return a.rank < b.rank
		end
		return a.at < b.at
	end)
	return list
end

function StoryBoard._refresh_legend(self)
	local T = UITheme
	local list = self:_who_list()
	local parts = {}
	for _, e in list do
		table.insert(parts, e.who)
	end
	local key = table.concat(parts, ",") .. (if self._compact then "|c" else "|d")
	if key == self._legend_key then
		return
	end
	self._legend_key = key
	for _, row in self._legend_rows do
		self:_kill(row)
	end
	table.clear(self._legend_rows)
	local legend = self._legend
	-- (the layout objects are made once)
	if legend:FindFirstChild("List") == nil then
		make("UIListLayout", {
			Name = "List",
			FillDirection = Enum.FillDirection.Vertical,
			SortOrder = Enum.SortOrder.LayoutOrder,
			Padding = UDim.new(0, px(3)),
		}, legend)
		make("UIPadding", {
			Name = "Pad",
			PaddingLeft = UDim.new(0, px(8)),
			PaddingRight = UDim.new(0, px(9)),
			PaddingTop = UDim.new(0, px(6)),
			PaddingBottom = UDim.new(0, px(6)),
		}, legend)
	end
	legend.Visible = #list > 0
	local fs = if self._compact then 10 else 12
	local h = px(fs + 6)
	for i, e in list do
		local row = make("Frame", {
			Name = "Row",
			BackgroundTransparency = 1,
			AutomaticSize = Enum.AutomaticSize.X,
			Size = UDim2.fromOffset(0, h),
			LayoutOrder = i,
			ZIndex = 9,
		}, legend)
		make("UIListLayout", {
			FillDirection = Enum.FillDirection.Horizontal,
			SortOrder = Enum.SortOrder.LayoutOrder,
			VerticalAlignment = Enum.VerticalAlignment.Center,
			Padding = UDim.new(0, px(6)),
		}, row)
		local dot = make("Frame", {
			BackgroundColor3 = e.color,
			BorderSizePixel = 0,
			Size = UDim2.fromOffset(px(fs - 1), px(fs - 1)),
			LayoutOrder = 1,
			ZIndex = 9,
		}, row)
		round(dot)
		local ring = make("UIStroke", { Color = WHITE, Thickness = 1 }, dot)
		local name = make("TextLabel", {
			BackgroundTransparency = 1,
			AutomaticSize = Enum.AutomaticSize.X,
			Size = UDim2.fromOffset(0, h),
			FontFace = display(700),
			TextSize = ts(fs, "display"),
			TextColor3 = WHITE,
			Text = e.name,
			LayoutOrder = 2,
			ZIndex = 9,
		}, row)
		self:_op(dot, "BackgroundTransparency", 1.0)
		self:_op(ring, "Transparency", 0.8)
		self:_op(name, "TextTransparency", 1.0)
		if e.tag ~= nil then
			local tag = make("TextLabel", {
				BackgroundColor3 = c3(T.RED),
				BorderSizePixel = 0,
				AutomaticSize = Enum.AutomaticSize.X,
				Size = UDim2.fromOffset(0, px(fs + 3)),
				FontFace = display(700),
				TextSize = ts(fs - 1, "display"),
				TextColor3 = WHITE,
				Text = e.tag,
				LayoutOrder = 3,
				ZIndex = 9,
			}, row)
			round(tag, UDim.new(0, px(T.R_SM)))
			make("UIPadding", { PaddingLeft = UDim.new(0, px(5)), PaddingRight = UDim.new(0, px(5)) }, tag)
			self:_op(tag, "BackgroundTransparency", 0.9)
			self:_op(tag, "TextTransparency", 1.0)
		end
		table.insert(self._legend_rows, row)
	end
end

-- ---------------------------------------------------------------------------------------------
-- Effects
-- ---------------------------------------------------------------------------------------------

--- The white over the map: on (all of it) or off, at once; `wipe` = a wipe in progress or nil.
function StoryBoard._set_white(self, on: boolean, wipe: any)
	self._white = on
	self._wipe = wipe
	if wipe == nil then
		self._wa, self._wb = 0.0, if on then 1.0 else 0.0
	end
	self:_draw_white()
end

function StoryBoard._draw_white(self)
	local f, band = self._white_f, self._band
	local a, b = self._wa, self._wb
	local shown = b - a > 0.0005
	f.Visible = shown
	if shown then
		f.Position = UDim2.fromScale(a, 0)
		f.Size = UDim2.fromScale(b - a, 1)
	end
	local w = self._wipe
	band.Visible = w ~= nil
	if w ~= nil then
		band.Position = UDim2.fromScale(if w.kind == "redraw" then a else b, 0)
	end
end

function StoryBoard._kill_fx(self)
	for _, f in self._fx_l:GetChildren() do
		self:_kill(f)
	end
	self._blast = nil
	self._charge_rings = nil
	self._scan_parts = nil
	self._flash_f.Visible = false
	self._wipe = nil
	self._band.Visible = false
end

--- The board position (logical px) of the Eraser's mark (the newest one), or of the focus.
function StoryBoard._eraser_at(self): (number, number)
	for i = #self._order, 1, -1 do
		local rec = self._order[i]
		if rec.kind == "mark" and rec.data.kind == "eraser" and not rec.dying then
			return StoryStage.to_board(self._view, rec.data.x, rec.data.y)
		end
	end
	local r = self._room
	return r.l + (self._cw - r.l - r.r) * 0.5, r.t + (self._ch - r.t - r.b) * 0.5
end

--- whiteout / redraw / eraser_fire, after `wait` seconds (the pan).
function StoryBoard._play_fx(self, fx: string, wait: number)
	local ctx = self.ctx
	if fx == "whiteout" then
		self._white = true
		self._wipe = { kind = "whiteout", t = -wait * 0.5, d = StoryBoard.WIPE_S }
		self._band.BackgroundColor3 = WHITE
		self._wa, self._wb = 0.0, 0.0
		self._flash = 0.55
		ctx:sfx("crate_shimmer", -6.0)
	elseif fx == "redraw" then
		-- (a map that was not wiped: only the pen line sweeps over it)
		local ghost = not self._white and self._wipe == nil
		self._white = false
		self._wipe = { kind = "redraw", t = -wait * 0.5, d = StoryBoard.REDRAW_S, ghost = ghost }
		self._band.BackgroundColor3 = StoryCast.info("player").color
		self._wa, self._wb = 0.0, if ghost then 0.0 else 1.0
		ctx:sfx("unlock", -6.0)
	elseif fx == "eraser_fire" then
		self._white = true
		self._charging = false
		local x, y = self:_eraser_at()
		local blast = make("Frame", {
			Name = "Blast",
			BackgroundColor3 = WHITE,
			BorderSizePixel = 0,
			AnchorPoint = Vector2.new(0.5, 0.5),
			ZIndex = 1,
		}, self._fx_l)
		round(blast)
		local glow = make("UIStroke", { Color = ERASER, Thickness = math.max(3, px(6)) }, blast)
		self:_op(blast, "BackgroundTransparency", 0.0)
		self:_op(glow, "Transparency", 0.0)
		self._blast = { f = blast, glow = glow, x = x, y = y, t = -wait * 0.5 }
		ctx:sfx("explosion", -12.0)
	end
	self._draw_white(self)
end

--- The charge's rings, made once and kept while the Eraser hums.
function StoryBoard._charge_rings_made(self): { any }
	if self._charge_rings ~= nil then
		return self._charge_rings
	end
	local rings = {}
	for i = 1, 3 do
		local f = make("Frame", {
			Name = "Charge",
			BackgroundTransparency = 1,
			BorderSizePixel = 0,
			AnchorPoint = Vector2.new(0.5, 0.5),
			ZIndex = 2,
		}, self._fx_l)
		round(f)
		local s = make("UIStroke", { Color = ERASER, Thickness = math.max(2, px(3)) }, f)
		self:_op(s, "Transparency", 0.0)
		table.insert(rings, { f = f, s = s, off = (i - 1) / 3 })
	end
	self._charge_rings = rings
	return rings
end

--- The radar's rings and arm, made once a sweep.
function StoryBoard._scan_made(self): any
	if self._scan_parts ~= nil then
		return self._scan_parts
	end
	local T = UITheme
	local cyan = c3(T.CYAN)
	local p = { rings = {}, arms = {} }
	for _ = 1, 3 do
		local f = make("Frame", {
			Name = "ScanRing",
			BackgroundTransparency = 1,
			BorderSizePixel = 0,
			AnchorPoint = Vector2.new(0.5, 0.5),
			ZIndex = 3,
		}, self._fx_l)
		round(f)
		local s = make("UIStroke", { Color = cyan, Thickness = 1.5 }, f)
		table.insert(p.rings, { f = f, s = s })
	end
	for i = 1, 6 do
		local arm = make("Frame", {
			Name = "ScanArm",
			BackgroundColor3 = cyan,
			BorderSizePixel = 0,
			AnchorPoint = Vector2.new(0.5, 0.5),
			ZIndex = 4,
		}, self._fx_l)
		-- (a bar through the middle, half of it hidden: a radius that turns about the centre)
		make("UIGradient", {
			Transparency = NumberSequence.new({
				NumberSequenceKeypoint.new(0, 1),
				NumberSequenceKeypoint.new(0.499, 1),
				NumberSequenceKeypoint.new(0.5, 0.0),
				NumberSequenceKeypoint.new(1, 0.35),
			}),
		}, arm)
		table.insert(p.arms, { f = arm, lag = (i - 1) * 5.0, a = if i == 1 then 0.95 else 0.4 * (1 - (i - 1) / 6) })
	end
	self._scan_parts = p
	return p
end

-- ---------------------------------------------------------------------------------------------
-- Per frame
-- ---------------------------------------------------------------------------------------------

--- `p` (board px, the map area's top left = 0, 0) as a position in the map area.
function StoryBoard._at(self, x: number, y: number): UDim2
	return UDim2.fromScale(x / self._cw, y / self._ch)
end

function StoryBoard._update(self, dt: number, force: boolean?)
	self._t += dt
	-- (moved: the picture is placed again; an instant change of the room or the focus asks for it)
	local moved = force == true or self._dirty
	self._dirty = false
	-- the pan
	local pan = self._pan
	if pan ~= nil then
		pan.t += dt
		local k = if pan.t <= 0 then 0.0 else math.min(1.0, pan.t / pan.d)
		self._focus = StoryStage.lerp_focus(pan.from, pan.to, W.ease(W.TRANS_CUBIC, W.EASE_IN_OUT, k))
		if k >= 1.0 then
			self._pan = nil
		end
		moved = true
	end
	-- the room slides to its new size
	local rt, r = self._room_to, self._room
	if r.l ~= rt.l or r.t ~= rt.t or r.r ~= rt.r or r.b ~= rt.b then
		local a = if force then 1.0 else 1.0 - math.exp(-dt * 9.0)
		for _, side in { "l", "t", "r", "b" } do
			local v = r[side] + (rt[side] - r[side]) * a
			r[side] = if math.abs(v - rt[side]) < 0.5 then rt[side] else v
		end
		moved = true
	end
	-- the picture fades in on a new map
	if self._pic_k < 1.0 then
		self._pic_k = math.min(1.0, self._pic_k + dt / 0.45)
		self:_op(self._pic, "ImageTransparency", ease_out(self._pic_k))
	elseif force then
		self:_op(self._pic, "ImageTransparency", 1.0)
	end
	-- the table shakes after a blast
	if self._shake > 0.0 then
		self._shake = math.max(0.0, self._shake - dt)
		local m = if self._shake > 0.0 then px(6) * (self._shake / 0.5) else 0
		local b = px(self._bezel)
		self._clip.Position = UDim2.fromOffset(b + math.floor((math.random() - 0.5) * 2 * m), b + math.floor((math.random() - 0.5) * 2 * m))
	end
	if moved then
		self._view = StoryStage.view(self._aspect, self._cw, self._ch, self._focus, self._room)
		local v = self._view
		self._pic.Position = self:_at(v.x, v.y)
		self._pic.Size = UDim2.fromScale(v.w / self._cw, v.h / self._ch)
	end
	local v = self._view
	local t = self._t
	-- what is drawn
	local gone = {}
	for _, rec in self._order do
		if rec.dying then
			rec.die_k += dt / 0.28
			if rec.die_k >= 1.0 then
				table.insert(gone, rec.key)
				continue
			end
			self:_alpha(rec, (1.0 - rec.die_k) * math.min(1.0, rec.k))
		elseif rec.k < 1.0 or (rec.kind == "arrow" and rec.grow < 1.0) then
			if rec.delay > 0.0 then
				rec.delay -= dt
			else
				rec.k = math.min(1.0, rec.k + dt / StoryBoard.POP_S)
				if rec.kind == "arrow" and rec.k >= 0.4 then
					rec.grow = math.min(1.0, rec.grow + dt / StoryBoard.GROW_S)
				end
				self:_alpha(rec, math.min(1.0, rec.k * 1.6))
			end
		end
		if rec.kind == "mark" then
			self:_draw_mark(rec, v, t, moved)
		elseif rec.kind == "arrow" then
			self:_draw_arrow(rec, v, t)
		else
			self:_draw_zone(rec, v, t, moved)
		end
	end
	for _, key in gone do
		self:_drop_rec(key, true)
	end
	if #gone > 0 then
		self:_refresh_legend()
	end
	if moved or #gone > 0 then
		self:_declutter(v)
	end
	self:_step_fx(dt, v, t)
end

--- The marks' names never pile up: a name that would lie over (or within LABEL_GAP of) one drawn
--- before it is hidden, and so is a name already on the board (three bases of Lt Rook's: one "Lt
--- Rook"); its token stays. Capitals and the data's own names come first, then owners' names on
--- bases, each in the order they came. (A mark fading out keeps what it showed and blocks nothing.)
function StoryBoard._declutter(self, v: any)
	local g = StoryBoard.LABEL_GAP
	local taken = {} :: { { number } }
	local said = {} :: { [string]: boolean }
	for pass = 1, 2 do
		for _, rec in self._order do
			local label = rec.label
			if rec.kind ~= "mark" or label == nil or rec.dying then
				continue
			end
			local first = rec.data.kind == "capital" or rec.data.label ~= nil
			if first ~= (pass == 1) then
				continue
			end
			local x, y = StoryStage.to_board(v, rec.data.x, rec.data.y)
			local r = { x - rec.label_w * 0.5 - g, y + rec.size * 0.5 + 4.0 - g, rec.label_w + 2.0 * g, rec.label_h + 2.0 * g }
			local free = not said[label.Text]
			if free then
				for _, o in taken do
					if r[1] < o[1] + o[3] and o[1] < r[1] + r[3] and r[2] < o[2] + o[4] and o[2] < r[2] + r[4] then
						free = false
						break
					end
				end
			end
			if free then
				table.insert(taken, r)
				said[label.Text] = true
			end
			if label.Visible ~= free then
				label.Visible = free
			end
		end
	end
end

function StoryBoard._draw_mark(self, rec: any, v: any, t: number, moved: boolean)
	local m = rec.data
	local x, y = StoryStage.to_board(v, m.x, m.y)
	local k = rec.k
	local drop = if k < 1.0 then (1.0 - ease_out(k)) * 16.0 else 0.0
	if moved or k < 1.0 or rec.dying then
		rec.root.Position = self:_at(x, y - drop)
	end
	local s = if k < 1.0 then math.max(0.01, ease_back(k)) else 1.0
	-- the big ones breathe, a target pulses, the Eraser swells while it hums
	if m.kind == "capital" and rec.halo ~= nil then
		rec.halo.Size = UDim2.fromScale(1.75 + 0.18 * math.sin(t * 2.2 + rec.phase), 1.75 + 0.18 * math.sin(t * 2.2 + rec.phase))
	elseif m.kind == "target" and rec.halo ~= nil then
		local p = (t * 0.9 + rec.phase) % 1.0
		rec.halo.Size = UDim2.fromScale(1.2 + p * 1.1, 1.2 + p * 1.1)
		if not rec.dying and k >= 1.0 then
			self:_alpha(rec, 1.0)
			local stroke = rec.halo:FindFirstChildOfClass("UIStroke")
			if stroke ~= nil then
				self:_part(stroke, "Transparency", (1.0 - p) * 0.9)
			end
		end
	elseif m.kind == "eraser" and self._charging then
		s *= 1.0 + 0.08 * math.sin(t * 9.0)
	end
	-- the radar passed it: a blink
	local since = t - rec.ping
	if since < 0.45 then
		s *= 1.0 + 0.25 * math.sin(since / 0.45 * math.pi)
	end
	rec.scale.Scale = s
end

function StoryBoard._draw_arrow(self, rec: any, v: any, t: number)
	local a = rec.data
	local x0, y0 = StoryStage.to_board(v, a.from.x, a.from.y)
	local x1, y1 = StoryStage.to_board(v, a.to.x, a.to.y)
	local dx, dy = x1 - x0, y1 - y0
	local len = math.sqrt(dx * dx + dy * dy)
	if len < 2 then
		rec.root.Visible = false
		return
	end
	rec.root.Visible = true
	local ux, uy = dx / len, dy / len
	-- (off the tokens at both ends)
	local tok = self:_token_px("base") * 0.55
	local start = math.min(tok, len * 0.25)
	local stop = math.min(tok + 4, len * 0.25)
	local full = math.max(4, len - start - stop)
	local g = ease_out(rec.grow)
	local cur = full * g
	local thick = if self._compact then 4 else 5
	local sx, sy = x0 + ux * start, y0 + uy * start
	local mx, my = sx + ux * cur * 0.5, sy + uy * cur * 0.5
	local deg = math.deg(math.atan2(dy, dx))
	rec.line.Position = self:_at(mx, my)
	rec.line.Size = UDim2.fromOffset(px(cur), px(thick))
	rec.line.Rotation = deg
	rec.under.Position = rec.line.Position
	rec.under.Size = UDim2.fromOffset(px(cur + 3), px(thick + 3))
	rec.under.Rotation = deg
	local hx, hy = sx + ux * cur, sy + uy * cur
	local hs = (if self._compact then 16 else 20) * math.clamp((g - 0.2) / 0.3, 0, 1)
	if rec.head ~= nil then
		rec.head.Position = self:_at(hx, hy)
		rec.head.Size = UDim2.fromOffset(px(hs), px(hs))
		rec.head.Rotation = deg
		rec.head_under.Position = self:_at(hx + 1, hy + 2)
		rec.head_under.Size = UDim2.fromOffset(px(hs + 4), px(hs + 4))
		rec.head_under.Rotation = deg
	else
		for i, b in rec.bars do
			local turn = math.rad(if i == 1 then 150 else -150)
			local bx = math.cos(turn) * ux - math.sin(turn) * uy
			local by = math.sin(turn) * ux + math.cos(turn) * uy
			local bl = hs * 0.75
			b.Position = self:_at(hx + bx * bl * 0.5, hy + by * bl * 0.5)
			b.Size = UDim2.fromOffset(px(bl), px(thick))
			b.Rotation = math.deg(math.atan2(by, bx))
		end
	end
	-- the dots march once the line is drawn
	local on = g >= 1.0 and not rec.dying
	local ds = if self._compact then 5 else 6
	for i, d in rec.dots do
		if on then
			local f = ((t * 0.55 + rec.phase) + (i - 1) / #rec.dots) % 1.0
			d.Visible = true
			d.Position = self:_at(sx + ux * full * f, sy + uy * full * f)
			d.Size = UDim2.fromOffset(px(ds), px(ds))
			self:_part(d, "BackgroundTransparency", 0.95 * math.sin(f * math.pi) * (rec.a or 1))
		else
			d.Visible = false
		end
	end
end

function StoryBoard._draw_zone(self, rec: any, v: any, t: number, moved: boolean)
	local z = rec.data
	if moved or rec.k < 1.0 or rec.dying then
		local x, y = StoryStage.to_board(v, z.x, z.y)
		local r = z.r * v.w * (0.7 + 0.3 * ease_out(rec.k))
		rec.root.Position = self:_at(x, y)
		rec.root.Size = UDim2.fromOffset(px(r * 2), px(r * 2))
	end
	local p = (t * 0.55 + rec.phase) % 1.0
	rec.pscale.Scale = 1.0 + 0.3 * p
	self:_part(rec.pulse_edge, "Transparency", (1.0 - p) * 0.75 * (rec.a or 1))
end

function StoryBoard._step_fx(self, dt: number, v: any, t: number)
	-- the white wipe / the colour coming back
	local w = self._wipe
	if w ~= nil then
		w.t += dt
		local k = math.clamp(w.t / w.d, 0, 1)
		local e = W.ease(W.TRANS_SINE, W.EASE_IN_OUT, k)
		if w.kind == "whiteout" then
			self._wa, self._wb = 0.0, e
		else
			self._wa, self._wb = e, if w.ghost then e else 1.0
		end
		self:_op(self._band, "BackgroundTransparency", if w.t <= 0 then 0.0 else 0.95 * math.sin(k * math.pi) + 0.05)
		if k >= 1.0 then
			self._wipe = nil
			self._wa, self._wb = 0.0, if self._white then 1.0 else 0.0
		end
		self:_draw_white()
	end
	-- the flash
	if self._flash > 0.0 then
		self._flash = math.max(0.0, self._flash - dt * 1.4)
		self._flash_f.Visible = self._flash > 0.0
		self:_op(self._flash_f, "BackgroundTransparency", self._flash)
	end
	-- the blast
	local b = self._blast
	if b ~= nil then
		b.t += dt
		local diag = math.sqrt(self._cw * self._cw + self._ch * self._ch) * 1.1
		if b.t < 0 then
			b.f.Visible = false
		elseif b.t < StoryBoard.BLAST_S then
			if not b.lit then
				b.lit = true
				self._flash = 0.9
				self._shake = 0.5
			end
			local k = ease_out(b.t / StoryBoard.BLAST_S)
			b.f.Visible = true
			b.f.Position = self:_at(b.x, b.y)
			b.f.Size = UDim2.fromOffset(px(diag * 2 * k), px(diag * 2 * k))
			self:_op(b.f, "BackgroundTransparency", 0.95)
			self:_op(b.glow, "Transparency", 1.0 - k)
		else
			if not b.done then
				b.done = true
				self._wa, self._wb = 0.0, 1.0
				self:_draw_white()
			end
			local k = (b.t - StoryBoard.BLAST_S) / 0.45
			if k >= 1.0 then
				self:_kill(b.f)
				self._blast = nil
			else
				self:_op(b.f, "BackgroundTransparency", 0.95 * (1.0 - k))
				self:_op(b.glow, "Transparency", 0.0)
			end
		end
	end
	-- the Eraser hums: rings out of it
	if self._charging then
		local rings = self:_charge_rings_made()
		local x, y = self:_eraser_at()
		local base = self:_token_px("eraser")
		for _, r in rings do
			local p = (t / StoryBoard.CHARGE_S + r.off) % 1.0
			local d = base * (1.0 + p * 4.0)
			r.f.Visible = true
			r.f.Position = self:_at(x, y)
			r.f.Size = UDim2.fromOffset(px(d), px(d))
			self:_op(r.s, "Transparency", (1.0 - p) * 0.9)
		end
	elseif self._charge_rings ~= nil then
		for _, r in self._charge_rings do
			self:_kill(r.f)
		end
		self._charge_rings = nil
	end
	-- the radar
	local to = if self._scan then 1.0 else 0.0
	if self._scan_k ~= to then
		self._scan_k = if to > self._scan_k then math.min(1.0, self._scan_k + dt / 0.4) else math.max(0.0, self._scan_k - dt / 0.4)
	end
	if self._scan_k > 0.0 then
		local p = self:_scan_made()
		local r = self._room
		local cx = r.l + (self._cw - r.l - r.r) * 0.5
		local cy = r.t + (self._ch - r.t - r.b) * 0.5
		local rad = 0.44 * math.min(self._cw - r.l - r.r, self._ch - r.t - r.b)
		local ka = self._scan_k
		for i, ring in p.rings do
			local d = rad * 2 * i / #p.rings
			ring.f.Position = self:_at(cx, cy)
			ring.f.Size = UDim2.fromOffset(px(d), px(d))
			self:_op(ring.s, "Transparency", 0.35 * ka)
		end
		self._scan_t += dt
		local ang = (self._scan_t / StoryBoard.SCAN_S) * 360.0
		for _, arm in p.arms do
			arm.f.Position = self:_at(cx, cy)
			arm.f.Size = UDim2.fromOffset(px(rad * 2), math.max(2, px(2.5)))
			arm.f.Rotation = (ang - arm.lag) % 360
			self:_op(arm.f, "BackgroundTransparency", arm.a * ka)
		end
		-- a mark the arm passes blinks
		local now = ang % 360
		for _, rec in self._order do
			if rec.kind == "mark" and not rec.dying then
				local x, y = StoryStage.to_board(v, rec.data.x, rec.data.y)
				local dx, dy = x - cx, y - cy
				if dx * dx + dy * dy <= rad * rad then
					local at = math.deg(math.atan2(dy, dx)) % 360
					local diff = (now - at) % 360
					if diff < 360 * dt / StoryBoard.SCAN_S + 0.5 and t - rec.ping > 0.6 then
						rec.ping = t
					end
				end
			end
		end
	elseif self._scan_parts ~= nil then
		for _, ring in self._scan_parts.rings do
			self:_kill(ring.f)
		end
		for _, arm in self._scan_parts.arms do
			self:_kill(arm.f)
		end
		self._scan_parts = nil
		self._scan_t = 0.0
	end
end

function StoryBoard._process(self, dt: number)
	if not self.visible or not self:is_visible_in_tree() then
		return
	end
	self:_update(dt, false)
end

--- "europe z1.6 marks=3 arrows=1 zones=0 white charging scan" (dev).
function StoryBoard.status(self): string
	local n = { mark = 0, arrow = 0, zone = 0 }
	for _, rec in self._order do
		if not rec.dying then
			n[rec.kind] += 1
		end
	end
	return string.format(
		"%s x%.2f y%.2f z%.1f marks=%d arrows=%d zones=%d%s%s%s",
		self._map,
		self._focus.x,
		self._focus.y,
		self._focus.zoom,
		n.mark,
		n.arrow,
		n.zone,
		if self._white then " white" else "",
		if self._charging then " charging" else "",
		if self._scan then " scan" else ""
	)
end

return StoryBoard
