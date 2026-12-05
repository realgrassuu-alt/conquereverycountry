--!native
-- Structure icons on the 2D map:
--   * a plate per structure in its kind's shape (Assets/MapSprites: City squircle, Port disc, Factory
--     cog, Defense Post shield, SAM Launcher dome, Missile Silo bullet, Artillery diamond, Airfield
--     runway, Railgun hexagon; ours, Sprites.extra: Railgun a slanted slab, Barracks the hexagon, Bank
--     a house front), fill = the owner's territory colour at HSV value x0.65, rim = the
--     border colour (the territory colour for the local player) at value x0.1, a white glyph inside;
--     under construction: grey fill 198 / rim 127;
--   * size: ICON_SIZE * iconScale px, iconScale = DOT_SCALE (0.3, no glyph)
--     when zoom <= DOTS_ZOOM, zoom / GROW_ZOOM above GROW_ZOOM, else
--     min(1, zoom / SCALE_FACTOR_OUT); per-kind shape scale; zoom = the camera zoom
--     (device px per full-size tile; a tile is k_lin full-size tiles, a GUI px DEVICE_RATIO
--     device px);
--   * level >= 2: the level number above the plate (0.4 plate sizes up);
--   * a progress bar, 14 x 3 full-size tiles centred 6 tiles below the structure
--     (1-tile black border; fill red < 25 % < orange < 50 % < yellow < 75 % < green): construction
--     progress, and a SAM's / silo's missile readiness while missiles reload (Ev.STRUCT_SHOTS).
-- Roblox: pooled plates, positions rewritten only when the camera or the structure set changed. A
-- plate is one ImageLabel with the glyph inside it: the shape's rim and fill in one image
-- (Sprites.shapes_one, tinted with the fill colour: its rim pixels are the grey that makes the rim's
-- tenth of the value). It was a Frame holding a rim image, a fill image, the glyph and a level
-- label, five objects for each of a late game's 500 structures, all laid out again on every camera
-- move (2026-10-08, docs/performance.md). The level label is made when a structure has a level to
-- show. While shapes_one has not loaded, every plate keeps a second image for the fill.
-- (2026-10-26, phones' slow frames: a plate and its bar remember what they were last given and are
-- written only what changed, read nothing back from Roblox; a structure's own event redraws that
-- structure alone, where every SAM shot on the map used to redraw every plate.)
-- (ours, 2026-12-03) Every kind has a plate shape of its own (the owner: "each building has its own
-- shape like barracks hexagon"): Sprites.extra holds all 11 plates and the glyphs of the two kinds the
-- old atlases lack, Barracks and Bank. Once that image is uploaded and has loaded every plate comes
-- from it. Until then the old atlases draw kinds 0-8 as before, a Barracks borrows their hexagon and a
-- Bank is a house built of Roblox frames (owner-coloured, the same dark rim, the same size as the
-- other plates), each with the troops / gold icon as its glyph.
-- (ours, perf round 6, 2026-12-04) The plates, and the bars in the moving ScreenGui, sit in frames
-- placed at the map's origin (whole px), each at its place in map px: a pan moves those two frames and
-- writes no plate (it wrote the place of every plate on the screen, every frame). A plate may sit 1 px
-- from where it sat: two roundings, the frame's and its own.
local RS = game:GetService("ReplicatedStorage")
local Airfront = RS:WaitForChild("Airfront")
local Rules = require(Airfront:WaitForChild("Core"):WaitForChild("Rules")) :: any
local Sprites = require(Airfront:WaitForChild("Assets"):WaitForChild("MapSprites")) :: any
local AtlasReady = require(script.Parent:WaitForChild("AtlasReady")) :: any
--- Sprites.shapes_one is used once it is known to have loaded (an image still in moderation would leave
--- every plate invisible).
local ONE: any = Sprites.shapes_one
local one_ready = false
if ONE ~= nil then
	AtlasReady.watch(ONE.id, function()
		one_ready = true
	end)
end
--- Sprites.extra (Barracks, Bank) likewise, once its id is filled in and the image loads.
local EXTRA: any = Sprites.extra
local extra_ready = false
if EXTRA ~= nil and type(EXTRA.id) == "string" and EXTRA.id ~= "" then
	AtlasReady.watch(EXTRA.id, function()
		extra_ready = true
	end)
end

local StructureLayer = {}
StructureLayer.__index = StructureLayer

-- icon sizes and zooms
StructureLayer.ICON_SIZE = 30 -- 60 device px at device pixel ratio 2
StructureLayer.DEVICE_RATIO = 2.0
StructureLayer.DOTS_ZOOM = 1.2
StructureLayer.DOT_SCALE = 0.3
StructureLayer.SCALE_FACTOR_OUT = 3.0
StructureLayer.GROW_ZOOM = 7.0
--- per structure kind (Defs.S_*, 0-based) — index with kind + 1: the plate's size (x ICON_SIZE) and
--- the share of it the glyph spans (ICON_FILL / SHAPE_SCALE of the plate), set with the art
StructureLayer.SHAPE_SCALE = table.clone(Sprites.shape_scale)
StructureLayer.ICON_FILL = table.clone(Sprites.icon_fill)
StructureLayer.FILL_V = 0.65
StructureLayer.BORDER_V = 0.1
StructureLayer.BORDER_DARKEN = 0.125
StructureLayer.CONSTRUCT_FILL = Color3.fromRGB(198, 198, 198)
StructureLayer.CONSTRUCT_BORDER = Color3.fromRGB(127, 127, 127)
StructureLayer.Z = 10
-- progress bar (full-size tiles)
StructureLayer.BAR_W = 14
StructureLayer.BAR_H = 3
StructureLayer.BAR_OFFSET_Y = 6
StructureLayer.BAR_BORDER = 1
StructureLayer.BAR_THRESHOLDS = { 0.25, 0.5, 0.75 }
StructureLayer.BAR_COLORS = {
	Color3.new(0.91, 0.098, 0.098),
	Color3.new(0.941, 0.478, 0.098),
	Color3.new(0.792, 0.906, 0.059),
	Color3.new(0.173, 0.937, 0.071),
}
--- Bars narrower than this (px) are not drawn (far zoomed out).
StructureLayer.BAR_MIN_PX = 10
local SHAPE_SCALE = StructureLayer.SHAPE_SCALE
local ICON_FILL = StructureLayer.ICON_FILL
if EXTRA ~= nil then
	for kind, v in EXTRA.shape_scale do
		SHAPE_SCALE[kind + 1] = v
	end
	for kind, v in EXTRA.icon_fill do
		ICON_FILL[kind + 1] = v
	end
end
--- (agent N, round 5) kinds drawn with another kind's plate and glyph, bigger: the Fortress (kind 11)
--- wears the Defense Post's (kind 3) until it has art of its own.
StructureLayer.LOOK_AS = { [11] = 3 }
SHAPE_SCALE[12] = SHAPE_SCALE[12] or 1.5
ICON_FILL[12] = ICON_FILL[12] or ICON_FILL[4] * 1.5 / SHAPE_SCALE[4]
--- Before Sprites.extra has loaded: the stand-in glyphs' size against the real art's, and the Bank's
--- house of frames (shares of the plate, centred like the art's house: a body HOUSE_W wide from the
--- eaves at HOUSE_EAVE to HOUSE_BASE under a 45 degree roof; the rim HOUSE_RIM wide, like the art's
--- RIM / shape scale).
StructureLayer.STAND_IN_GLYPH = 0.92
StructureLayer.HOUSE_W = 0.8
StructureLayer.HOUSE_EAVE = -0.05
StructureLayer.HOUSE_BASE = 0.42
StructureLayer.HOUSE_RIM = 0.056

type Plate = {
	--- the plate: the whole shape (rim and fill in one image, or the rim alone under `fill`)
	frame: ImageLabel,
	--- the inset shape over a two-image plate (made when one is needed)
	fill: ImageLabel?,
	glyph: ImageLabel,
	--- the level number (made when a structure has one)
	level: TextLabel?,
	x: number,
	y: number,
	bar: Frame?,
	bar_fill: Frame?,
	kind: number,
	owner: number,
	state_key: number,
	size: number,
	--- what the glyph and the bar were last given (Roblox's own values, kept here: a plate taken
	--- from the pool still shows them, so nothing needs resetting)
	glyph_on: boolean,
	bar_on: boolean,
	bar_w: number,
	bar_h: number,
	bar_x: number,
	bar_y: number,
	bar_edge: number,
	fill_w: number,
	fill_h: number,
	fill_c: number,
	--- the full pass that last saw it on screen
	pass: number,
	--- the Bank's house of frames before its art has loaded (made when one first needs it):
	--- rim body, rim roof, body, roof
	house: { Frame }?,
	house_on: boolean,
}

local function value_scale(c: Color3, k: number): Color3
	local h, s, v = c:ToHSV()
	return Color3.fromHSV(h, s, v * k)
end

--- The owner's border colour (HSL lightness - 0.125, like MapSurface).
local function border_color(c: Color3): Color3
	local r, g, b = c.R, c.G, c.B
	local mx, mn = math.max(r, g, b), math.min(r, g, b)
	local l = (mx + mn) / 2
	local s, h = 0.0, 0.0
	if mx ~= mn then
		local d = mx - mn
		s = if l > 0.5 then d / (2 - mx - mn) else d / (mx + mn)
		if mx == r then
			h = (g - b) / d + (if g < b then 6 else 0)
		elseif mx == g then
			h = (b - r) / d + 2
		else
			h = (r - g) / d + 4
		end
		h /= 6
	end
	l = math.max(0, l - StructureLayer.BORDER_DARKEN)
	if s == 0 then
		return Color3.new(l, l, l)
	end
	local q = if l < 0.5 then l * (1 + s) else l + s - l * s
	local p = 2 * l - q
	local function hue(t: number): number
		if t < 0 then
			t += 1
		elseif t > 1 then
			t -= 1
		end
		if t < 1 / 6 then
			return p + (q - p) * 6 * t
		elseif t < 1 / 2 then
			return q
		elseif t < 2 / 3 then
			return p + (q - p) * (2 / 3 - t) * 6
		end
		return p
	end
	return Color3.new(hue(h + 1 / 3), hue(h), hue(h - 1 / 3))
end

function StructureLayer.new(parent: Instance, view: any)
	local self = setmetatable({}, StructureLayer) :: any
	local root = Instance.new("Frame")
	root.Name = "Structures"
	root.BackgroundTransparency = 1
	root.Size = UDim2.fromScale(1, 1)
	root.ZIndex = StructureLayer.Z
	root.Parent = parent
	self.root = root
	--- (round 6) the plates' frame, at the map's origin (whole px)
	local plates = Instance.new("Frame")
	plates.Name = "Plates"
	plates.BackgroundTransparency = 1
	plates.BorderSizePixel = 0
	plates.Size = UDim2.fromOffset(0, 0)
	plates.ZIndex = StructureLayer.Z
	plates.Parent = root
	self._plate_root = plates
	self._ox, self._oy = nil :: number?, nil :: number?
	self.view = view
	self._state = nil :: any
	self._plates = {} :: { [number]: Plate }
	self._pool = {} :: { Plate }
	self._one_seen = false
	self._extra_seen = false
	-- The progress bars change every frame while something is built or reloads, and late games
	-- always have some: they live in the map's moving ScreenGui (MapView.moving_overlay), so the
	-- plates' own, some 2,500 objects by then, is left alone between camera moves.
	-- (round 6: at the map's origin too, as the plates' frame)
	local bars = Instance.new("Frame")
	bars.Name = "StructureBars"
	bars.BackgroundTransparency = 1
	bars.BorderSizePixel = 0
	bars.Size = UDim2.fromOffset(0, 0)
	bars.ZIndex = StructureLayer.Z
	bars.Parent = if view ~= nil and view.moving_overlay ~= nil then view.moving_overlay else root
	self._bar_root = bars
	self._dirty = true
	self._cam_version = -1
	self._pass = 0
	--- sids of on-screen plates being built or reloading (updated every frame between full passes)
	self._anim = {} :: { [number]: boolean }
	--- sids a structure event named since the last frame (drawn again on their own)
	self._touched = {} :: { [number]: boolean }
	return self
end

function StructureLayer.bind(self: any, state: any)
	self:unbind()
	self._state = state
	self._dirty = true
end

function StructureLayer.unbind(self: any)
	self._state = nil
	for sid, p in self._plates do
		self:_release(p)
		self._plates[sid] = nil
	end
	table.clear(self._anim)
	table.clear(self._touched)
end

function StructureLayer.destroy(self: any)
	self:unbind()
	self._bar_root:Destroy()
	self.root:Destroy()
end

-- WorldView forwards GameState structure signals by these names (sid first). Only that structure is
-- drawn again: structure_leveled also comes with every SAM / silo shot (Ev.STRUCT_SHOTS, for its
-- reload bar), and in a late game's missile exchange that redrew all 500 plates a frame.
function StructureLayer.on_structure_added(self: any, sid: number?)
	if type(sid) == "number" then
		self._touched[sid] = true
	else
		self._dirty = true
	end
end
StructureLayer.on_structure_changed = StructureLayer.on_structure_added
StructureLayer.on_structure_removed = StructureLayer.on_structure_added
StructureLayer.on_structure_leveled = StructureLayer.on_structure_added

function StructureLayer.mark_structures_dirty(self: any)
	self._dirty = true
end

local function image(parent: Instance, name: string, id: string, z: number): ImageLabel
	local l = Instance.new("ImageLabel")
	l.Name = name
	l.BackgroundTransparency = 1
	l.Image = id
	l.AnchorPoint = Vector2.new(0.5, 0.5)
	l.Position = UDim2.fromScale(0.5, 0.5)
	l.ZIndex = z
	l.Parent = parent
	return l
end

function StructureLayer._acquire(self: any): Plate
	local p = table.remove(self._pool)
	if p then
		p.frame.Visible = true
		return p
	end
	local f = Instance.new("ImageLabel")
	f.Name = "Structure"
	f.BackgroundTransparency = 1
	f.AnchorPoint = Vector2.new(0.5, 0.5)
	f.ZIndex = StructureLayer.Z
	local glyph = image(f, "Glyph", Sprites.icons.id, StructureLayer.Z + 2)
	f.Parent = self._plate_root
	return {
		frame = f,
		fill = nil,
		glyph = glyph,
		level = nil,
		kind = -1,
		owner = -1,
		state_key = -1,
		size = -1,
		x = -1e9,
		y = -1e9,
		glyph_on = true,
		bar_on = false,
		bar_w = -1,
		bar_h = -1,
		bar_x = -1e9,
		bar_y = -1e9,
		bar_edge = -1,
		fill_w = -1,
		fill_h = -1,
		fill_c = -1,
		pass = -1,
		house = nil,
		house_on = false,
	}
end

--- The Bank's house of frames on a plate (fill `fill`, rim `rim`), or off (`fill` nil). Four Frames:
--- the whole house's body and roof (a square turned 45 degrees) in the rim colour, under the same two
--- inset by HOUSE_RIM in the fill colour (so the two parts' seam never shows inside the house).
local function set_house(p: Plate, fill: Color3?, rim: Color3?)
	if fill == nil then
		if p.house_on then
			p.house_on = false
			for _, f in p.house :: { Frame } do
				f.Visible = false
			end
		end
		return
	end
	local parts = p.house
	if parts == nil then
		local L = StructureLayer
		local w, e, base, r = L.HOUSE_W, L.HOUSE_EAVE, L.HOUSE_BASE, L.HOUSE_RIM
		local side = w / math.sqrt(2) -- the roof square's side: its diagonal is the body's width
		local made = {}
		for i = 1, 4 do
			local rimp = i <= 2
			local inset = if rimp then 0 else r
			local f = Instance.new("Frame")
			f.Name = if i % 2 == 1 then "HouseBody" else "HouseRoof"
			f.BorderSizePixel = 0
			f.AnchorPoint = Vector2.new(0.5, 0.5)
			f.ZIndex = L.Z + (if rimp then 0 else 1)
			if i % 2 == 1 then
				-- the body: from the eaves (under the roof) to the base; the inset one's top where the
				-- inset roof crosses its sides (no step at the eaves)
				local top = e + inset * (math.sqrt(2) - 1)
				f.Position = UDim2.fromScale(0.5, 0.5 + (top + base - inset) / 2)
				f.Size = UDim2.fromScale(w - 2 * inset, base - inset - top)
			else
				f.Position = UDim2.fromScale(0.5, 0.5 + e)
				f.Size = UDim2.fromScale(side - 2 * inset, side - 2 * inset)
				f.Rotation = 45
			end
			f.Parent = p.frame
			made[i] = f
		end
		p.house = made
		parts = made
	end
	for i, f in parts :: { Frame } do
		f.BackgroundColor3 = if i <= 2 then rim :: Color3 else fill
		f.Visible = true
	end
	p.house_on = true
end

--- The level label of a plate, made on first use.
local function level_label(p: Plate): TextLabel
	local level = p.level
	if level == nil then
		local l = Instance.new("TextLabel")
		l.Name = "Level"
		l.AutoLocalize = false -- (ours: numbers only; Roblox's auto-translation looked at every new text, LocalizationService::attemptLocalization)
		l.BackgroundTransparency = 1
		l.AnchorPoint = Vector2.new(0.5, 1)
		l.Position = UDim2.fromScale(0.5, 0.1)
		l.Size = UDim2.fromScale(1, 0.6)
		l.FontFace = Font.new("rbxasset://fonts/families/Roboto.json", Enum.FontWeight.Bold) -- (this fork) UITheme's body face
		l.TextScaled = true
		l.TextColor3 = Color3.new(1, 1, 1)
		l.ZIndex = StructureLayer.Z + 3
		local stroke = Instance.new("UIStroke")
		stroke.Color = Color3.new(0, 0, 0)
		stroke.Thickness = 1.5
		stroke.Parent = l
		l.Parent = p.frame
		p.level = l
		level = l
	end
	return level :: TextLabel
end

function StructureLayer._release(self: any, p: Plate)
	p.frame.Visible = false
	if p.bar ~= nil and p.bar_on then
		p.bar.Visible = false
		p.bar_on = false
	end
	p.kind = -1
	p.owner = -1
	p.x, p.y = -1e9, -1e9
	p.state_key = -1
	table.insert(self._pool, p)
end

function StructureLayer._style(self: any, p: Plate, s: any, building: boolean)
	local st = self._state
	local k = StructureLayer.LOOK_AS[s.kind] or s.kind
	-- 2: every plate from Sprites.extra (loaded); 1: the old plates in one image; 0: in two images
	local mode = if extra_ready then 2 elseif one_ready then 1 else 0
	-- (a number, not a string: built for every plate on screen at every camera move, and a phone pays
	-- for the strings it made; 2026-10-12)
	local key = (((k * 1024 + s.owner) * 2 + (if building then 1 else 0)) * 4096 + math.min(s.level or 1, 4095)) * 4
		+ mode
	if key == p.state_key then
		return
	end
	p.state_key = key
	local fill_col, rim_col
	if building then
		fill_col, rim_col = StructureLayer.CONSTRUCT_FILL, StructureLayer.CONSTRUCT_BORDER
	else
		local c = st:owner_color(s.owner)
		fill_col = value_scale(c, StructureLayer.FILL_V)
		local b = if s.owner == st.local_owner then c else border_color(c)
		rim_col = value_scale(b, StructureLayer.BORDER_V)
	end
	local plate, glyph = p.frame, p.glyph
	-- the glyph spans ICON_FILL / SHAPE_SCALE of the plate
	local g = ICON_FILL[k + 1] / SHAPE_SCALE[k + 1]
	-- Barracks / Bank: their glyph's column in Sprites.extra (nil for the old kinds)
	local gc = if EXTRA ~= nil then EXTRA.glyph_col[k] else nil
	if mode == 2 then
		-- every kind's plate and the new kinds' glyphs from Sprites.extra
		set_house(p, nil)
		if p.fill ~= nil then
			p.fill.Visible = false
		end
		local cell, cols = EXTRA.cell, EXTRA.cols
		plate.Image = EXTRA.id
		plate.ImageRectSize = Vector2.new(cell, cell)
		plate.ImageRectOffset = Vector2.new((k % cols) * cell, (k // cols) * cell)
		plate.ImageColor3 = fill_col
		if gc ~= nil then
			glyph.Image = EXTRA.id
			glyph.ImageRectSize = Vector2.new(cell, cell)
			glyph.ImageRectOffset = Vector2.new(gc * cell, EXTRA.glyph_row * cell)
		else
			local ic = Sprites.icons.cell
			glyph.Image = Sprites.icons.id
			glyph.ImageRectSize = Vector2.new(ic, ic)
			glyph.ImageRectOffset = Vector2.new(k * ic, 0)
		end
		glyph.Size = UDim2.fromScale(g, g)
		StructureLayer._style_level(p, s)
		return
	end
	local col = k
	if gc ~= nil then
		-- a Barracks or a Bank before their art: the stand-in glyph, on a borrowed plate or the house
		glyph.Image = EXTRA.stand_in[k] or ""
		glyph.ImageRectSize = Vector2.zero
		glyph.ImageRectOffset = Vector2.zero
		g *= StructureLayer.STAND_IN_GLYPH
		glyph.Size = UDim2.fromScale(g, g)
		local borrowed = EXTRA.borrow[k]
		if borrowed == nil then
			plate.Image = ""
			if p.fill ~= nil then
				p.fill.Visible = false
			end
			set_house(p, fill_col, rim_col)
			StructureLayer._style_level(p, s)
			return
		end
		col = borrowed
	else
		local ic = Sprites.icons.cell
		glyph.Image = Sprites.icons.id
		glyph.ImageRectOffset = Vector2.new(col * ic, 0)
		glyph.ImageRectSize = Vector2.new(ic, ic)
		glyph.Size = UDim2.fromScale(g, g)
	end
	set_house(p, nil)
	local shapes = Sprites.shapes
	local cell = shapes.cell
	plate.ImageRectSize = Vector2.new(cell, cell)
	plate.ImageRectOffset = Vector2.new(col * cell, 0)
	if mode == 1 then
		plate.Image = ONE.id
		plate.ImageColor3 = fill_col
		if p.fill ~= nil then
			p.fill.Visible = false
		end
	else
		plate.Image = shapes.id
		plate.ImageColor3 = rim_col
		local fill = p.fill
		if fill == nil then
			local f = image(plate, "Fill", shapes.id, StructureLayer.Z + 1)
			f.Size = UDim2.fromScale(1, 1)
			p.fill = f
			fill = f
		end
		local f = fill :: ImageLabel
		f.Visible = true
		f.Image = shapes.id
		f.ImageRectOffset = Vector2.new(col * cell, cell)
		f.ImageRectSize = Vector2.new(cell, cell)
		f.ImageColor3 = fill_col
	end
	StructureLayer._style_level(p, s)
end

--- The level number over a plate (level 2 and up).
function StructureLayer._style_level(p: Plate, s: any)
	local lv = s.level or 1
	if lv >= 2 then
		local l = level_label(p)
		l.Visible = true
		l.Text = tostring(lv)
	elseif p.level ~= nil then
		p.level.Visible = false
	end
end

--- Construction progress, else (SAM / silo) missile
--- readiness while any missile reloads; nil = no bar.
function StructureLayer.progress(s: any, rt: number): number?
	local at = s.active_tick or 0
	if at > rt then
		local dur = Rules.BUILD_TICKS[s.kind] or 50
		return math.clamp(1 - (at - rt) / math.max(1, dur), 0, 1)
	end
	local shots = s.shots
	-- (a SAM's and a silo's missiles; an airfield rearming, a railgun reloading: Rules.RELOAD_TICKS)
	local reload = Rules.RELOAD_TICKS[s.kind] or 0
	if reload > 0 and shots ~= nil and #shots > 0 then
		local cd = reload
		local slots = math.max(1, s.level or 1)
		local reloading, done = 0, 0.0
		for _, t in shots do
			local e = rt - t
			if e < cd then
				reloading += 1
				done += math.max(0, e) / cd
			end
		end
		if reloading > 0 then
			local r = math.clamp((slots - reloading) / slots + done / slots, 0, 1)
			if r < 1 then
				return r
			end
		end
	end
	return nil
end

function StructureLayer._bar(self: any, p: Plate, progress: number?, x: number, y: number, ppt: number)
	local w = StructureLayer.BAR_W * ppt
	if progress == nil or w < StructureLayer.BAR_MIN_PX then
		if p.bar ~= nil and p.bar_on then
			p.bar.Visible = false
			p.bar_on = false
		end
		return
	end
	local bar, fill = p.bar, p.bar_fill
	if bar == nil or fill == nil then
		local b = Instance.new("Frame")
		b.Name = "Bar"
		b.BorderSizePixel = 0
		b.BackgroundColor3 = Color3.new(0, 0, 0)
		b.ZIndex = StructureLayer.Z + 4
		local f = Instance.new("Frame")
		f.Name = "Fill"
		f.BorderSizePixel = 0
		f.ZIndex = StructureLayer.Z + 5
		f.Parent = b
		b.Parent = self._bar_root
		p.bar, p.bar_fill = b, f
		bar, fill = b, f
	end
	local b = bar :: Frame
	local f = fill :: Frame
	local h = math.max(3, math.round(StructureLayer.BAR_H * ppt))
	local bw = math.max(1, math.round(StructureLayer.BAR_BORDER * ppt))
	local wr = math.round(w)
	-- (each written only when it changed: a pan moves the bar, a reload grows its fill now and then)
	if not p.bar_on then
		p.bar_on = true
		b.Visible = true
	end
	if p.bar_w ~= wr or p.bar_h ~= h then
		p.bar_w, p.bar_h = wr, h
		b.Size = UDim2.fromOffset(wr, h)
	end
	local bx, by = math.round(x - wr / 2), math.round(y + StructureLayer.BAR_OFFSET_Y * ppt)
	if p.bar_x ~= bx or p.bar_y ~= by then
		p.bar_x, p.bar_y = bx, by
		b.Position = UDim2.fromOffset(bx, by)
	end
	local inner = math.max(0, wr - 2 * bw)
	if p.bar_edge ~= bw then
		p.bar_edge = bw
		f.Position = UDim2.fromOffset(bw, bw)
	end
	local fw, fh = math.round(progress * inner), math.max(1, h - 2 * bw)
	if p.fill_w ~= fw or p.fill_h ~= fh then
		p.fill_w, p.fill_h = fw, fh
		f.Size = UDim2.fromOffset(fw, fh)
	end
	local th = StructureLayer.BAR_THRESHOLDS
	local ci = if progress < th[1] then 1 elseif progress < th[2] then 2 elseif progress < th[3] then 3 else 4
	if p.fill_c ~= ci then
		p.fill_c = ci
		f.BackgroundColor3 = StructureLayer.BAR_COLORS[ci]
	end
end

--- One structure's plate at (x, y) (map px: in the plates' frame), `size` px: style, size, position
--- (written only when they changed), its progress bar. Returns the progress (nil = no bar).
function StructureLayer._place(
	self: any,
	p: Plate,
	s: any,
	rt: number,
	x: number,
	y: number,
	size: number,
	dots: boolean,
	ppt: number
): number?
	self:_style(p, s, (s.active_tick or 0) > rt)
	local px = math.round(size)
	if p.size ~= px then
		p.size = px
		p.frame.Size = UDim2.fromOffset(px, px)
	end
	if p.glyph_on == dots then
		p.glyph_on = not dots
		p.glyph.Visible = not dots
	end
	local rx, ry = math.round(x), math.round(y)
	if rx ~= p.x or ry ~= p.y then
		p.x, p.y = rx, ry
		p.frame.Position = UDim2.fromOffset(rx, ry)
	end
	local progress = StructureLayer.progress(s, rt)
	self:_bar(p, progress, x, y, ppt)
	return progress
end

--- One structure drawn on its own (between full passes, the camera still): placed when on screen,
--- its plate let go when not or when it is gone. True while it is built or reloads.
function StructureLayer._visit(
	self: any,
	st: any,
	sid: number,
	rt: number,
	base: number,
	dots: boolean,
	ppt: number
): boolean
	local cam = self.view.rig
	local s = st.structures[sid]
	local p = self._plates[sid]
	if s ~= nil then
		local x, y = cam:tile_to_screen(s.tile)
		local size = base * (SHAPE_SCALE[s.kind + 1] or 1.0)
		if cam:on_screen(x, y, size) then
			if p == nil then
				p = self:_acquire()
				self._plates[sid] = p
			end
			local W, sc = cam.W, cam.scale
			local tile = s.tile
			local progress =
				self:_place(p :: Plate, s, rt, (tile % W + 0.5) * sc, (tile // W + 0.5) * sc, size, dots, ppt)
			return progress ~= nil or (s.active_tick or 0) > rt
		end
	end
	if p ~= nil then
		self:_release(p)
		self._plates[sid] = nil
	end
	return false
end

function StructureLayer.tick(self: any, _dt: number)
	local st = self._state
	if st == nil then
		return
	end
	-- (a structure added, captured, removed, upgraded or starting to reload is drawn again on its own
	-- next frame: on_structure_* above, forwarded from GameState's signals)
	local cam = self.view.rig
	local rt = st.render_tick or st.tick or 0
	local k = tonumber(st.map and st.map.k_lin) or Rules.K_LIN
	-- the zoom: device px per full-size tile
	local zoom = cam.scale / k * StructureLayer.DEVICE_RATIO
	local icon_scale
	if zoom <= StructureLayer.DOTS_ZOOM then
		icon_scale = StructureLayer.DOT_SCALE
	elseif zoom >= StructureLayer.GROW_ZOOM then
		icon_scale = zoom / StructureLayer.GROW_ZOOM
	else
		icon_scale = math.min(1.0, zoom / StructureLayer.SCALE_FACTOR_OUT)
	end
	local dots = zoom <= StructureLayer.DOTS_ZOOM
	local base = StructureLayer.ICON_SIZE * icon_scale
	local ppt = cam.scale / k
	-- (the one-image atlas, or the Barracks / Bank atlas, arrived: every plate is styled again)
	if one_ready ~= self._one_seen or extra_ready ~= self._extra_seen then
		self._one_seen = one_ready
		self._extra_seen = extra_ready
		self._dirty = true
	end
	local anim = self._anim
	local touched = self._touched
	if not self._dirty and cam.version == self._cam_version then
		-- nothing moved: only the plates being built or reloading change (their bar, and their
		-- style once finished) — late games always have some, and redrawing every plate each frame
		-- cost the most there — and those a structure event named (added, captured, removed,
		-- upgraded, a missile fired)
		for sid in touched do
			anim[sid] = true
		end
		table.clear(touched)
		for sid in anim do
			if not self:_visit(st, sid, rt, base, dots, ppt) then
				anim[sid] = nil
			end
		end
		return
	end
	self._dirty = false
	self._cam_version = cam.version
	table.clear(touched)
	table.clear(anim)
	local pass = self._pass + 1
	self._pass = pass
	-- (MapCamera.tile_to_screen and on_screen worked out here, the same sums: every structure on the
	-- map goes through them on every frame of a pan or a pinch, and off the screen that is all it
	-- costs; two method calls each were most of it on a phone, which runs Luau without native code)
	local ax, ay = cam:anchor()
	local sc, cu, cv, W = cam.scale, cam.cu, cam.cv, cam.W
	local vp = cam:viewport_size()
	local vw, vh = vp.X, vp.Y
	-- (round 6) the two frames at the map's origin; each plate at its place in map px
	local ox, oy = ax - cu * sc, ay - cv * sc
	local fx, fy = math.round(ox), math.round(oy)
	if fx ~= self._ox or fy ~= self._oy then
		self._ox, self._oy = fx, fy
		local at = UDim2.fromOffset(fx, fy)
		self._plate_root.Position = at
		self._bar_root.Position = at
	end
	local plates = self._plates
	for sid, s in st.structures do
		local tile = s.tile
		local mx = (tile % W + 0.5) * sc
		local my = (tile // W + 0.5) * sc
		local x, y = ox + mx, oy + my
		local size = base * (SHAPE_SCALE[s.kind + 1] or 1.0)
		if not (x >= -size and y >= -size and x <= vw + size and y <= vh + size) then
			continue
		end
		local p = plates[sid]
		if p == nil then
			p = self:_acquire()
			plates[sid] = p
		end
		p.pass = pass
		local progress = self:_place(p, s, rt, mx, my, size, dots, ppt)
		if progress ~= nil or (s.active_tick or 0) > rt then
			anim[sid] = true
		end
	end
	for sid, p in plates do
		if p.pass ~= pass then
			self:_release(p)
			plates[sid] = nil
		end
	end
end

return StructureLayer
