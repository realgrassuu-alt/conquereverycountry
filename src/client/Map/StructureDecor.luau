--!native
-- (ours, 2026-12-03, redrawn 2026-12-04) Building changes the land round it: a map layer that dresses
-- every structure's surroundings and walls the borders a Defense Post covers. The owner: "make it so
-- placing buildings have affects on the area you built it on, for example, if you put a barrack there
-- will be little soldiers surrounding that barrack you put and if you put a factory you can see little
-- factories (upgrades look based on level) defense post puts little walls and if its put near a border
-- it puts wall borders between u and enemy etc. when allied becomes a bridge".
--
-- What a structure's area shows (Map/StructureDecorPlan: items in full-size tiles, counts by level),
-- laid out on the map's axes, each thing with a dark outline:
--   City: a high street lined with houses (3 at level 1 .. 10), trees.  Port: plank piers to the sea,
--   boats between them (1 .. 4), a crane, warehouses.  Factory: little factories with chimneys (2 .. 5)
--   on concrete yards, smoke rising.  Defense Post: a square of crenellated wall, corner and gate
--   towers, a plank gate.  SAM: missile pads (2 .. 5) and a radar.  Silo: a blast hatch per missile.
--   Artillery: sandbagged gun pits, crates.  Airfield: a runway with a jet, a hangar.  Railgun: rails
--   on a bed, capacitor banks.  Barracks: a squad marching to and fro on a parade ground (4 .. 10),
--   sentries either side (2 .. 4), tents (1 .. 4), the flag.  Bank: a vault door, coin stacks (2 .. 6)
--   on a yard, gold bars.
-- Sprites: once the pixel-art atlas is uploaded (Map/StructureDecorSprites.id, made by
-- tools/art/make_decor_sprites.py) each thing is one ImageLabel (tint sprites take the owner's colour);
-- until then a few Frames with a UIStroke outline stand in (StructureDecorPlan.FALLBACK).
-- Border walls (Map/BorderWalls): along every border with ANOTHER owner inside a finished post's
-- defense range, a thick crenellated wall in the post owner's dark shade (outlined, light merlons) on
-- its side of the border, a tower on the joints; a plank bridge across the border where the neighbour
-- is an ally or a teammate.
--
-- Where it draws: the things that do not move sit in the map's seldom-changing ScreenGui (the Overlay),
-- Z 6 like the rails (made after them), under the aim / range rings (7, 8) and the plates (10): a
-- plate, its level number and the aim previews stay on top. The two moving parts, the marching squad
-- (one Position write a frame, a pose swap a step) and the factory smoke (one Position write a frame),
-- sit in the map's moving ScreenGui (MapView.moving_overlay, under the bars, units and effects), where
-- every frame is laid out anyway (MapView's header: why the map is three ScreenGuis).
--
-- Cheap on purpose (64% of the players are on phones; StructureDecorPlan.BUDGETS):
--   * everything sits in one frame placed at the map's origin (like Map/RoadLayer's rails): a pan
--     writes that frame alone, until the view has moved PAN_SLACK px; a zoom writes each group's
--     position and size (its shapes are in scale units: they follow);
--   * (ours, perf round 6) a pinch rescales the pan frames (a UIScale) instead: they are laid out at
--     a reference zoom, again when the zoom leaves ZOOM_STEP of it, when the view leaves what was
--     laid out, or when the zoom stops (then the picture is the old one exactly);
--   * shown from DECOR_ON_PPT GUI px per full-size tile (gameplay zoom round your own land), hidden
--     below DECOR_OFF_PPT; walls from WALL_ON_PPT, their towers from TOWER_ON_PPT;
--   * only the structures in the view (and its slack) are dressed, the `groups` nearest the view's
--     centre at most, `builds` groups made a frame; groups, their shapes, wall pieces and towers are
--     pooled;
--   * a post's walls are worked out again only when a tile changed hands within its reach (a coarse
--     grid of cells), an alliance of its owner changed, or it was built / captured / removed; at most
--     every WALL_MIN_INTERVAL_S, only near the view, `wall_tiles` tiles a frame.
local RS = game:GetService("ReplicatedStorage")
local UserInputService = game:GetService("UserInputService")
local Airfront = RS:WaitForChild("Airfront")
local Core = Airfront:WaitForChild("Core")
local Defs = require(Core:WaitForChild("Defs")) :: any
local BaseRules = require(Core:WaitForChild("Rules")) :: any
local Plan = require(script.Parent:WaitForChild("StructureDecorPlan")) :: any
local Walls = require(script.Parent:WaitForChild("BorderWalls")) :: any
local FrameClock = require(script.Parent:WaitForChild("FrameClock")) :: any

local StructureDecor = {}
StructureDecor.__index = StructureDecor

--- In the Overlay: with the rails (6, made after them), under the aim / build preview rings (7, 8),
--- the range rings (8) and the plates (10).
StructureDecor.Z = 6
--- In the moving ScreenGui: under the structures' bars (10), the units (14) and the effects (16).
StructureDecor.ANIM_Z = 2
--- Zoom (GUI px per full-size tile) the area dressing shows from / hides below, the walls', the
--- towers on the walls'.
StructureDecor.DECOR_ON_PPT = 3.25
StructureDecor.DECOR_OFF_PPT = 2.9
StructureDecor.WALL_ON_PPT = 1.3
StructureDecor.WALL_OFF_PPT = 1.1
StructureDecor.TOWER_ON_PPT = 2.6
StructureDecor.TOWER_OFF_PPT = 2.3
--- A pan within this many px of the last layout moves the pan frames and nothing else.
StructureDecor.PAN_SLACK = 96
--- (ours, perf round 6) While a pinch stays within this factor of the zoom last laid out, the pan
--- frames' UIScale takes it (no group, wall or tower written); the frame the zoom stops lays out exactly.
StructureDecor.ZOOM_STEP = 1.15
--- Walls (full-size tiles): a wall's thickness; a bridge's length across the border and its width
--- along it; a tower's box. The thinnest a wall is drawn (px); the thinnest that gets its outline and
--- merlons (px); a piece's most tiles.
StructureDecor.WALL_T_FS = 0.9
StructureDecor.BRIDGE_LEN_FS = 2.2
StructureDecor.BRIDGE_W_FS = 1.3
StructureDecor.TOWER_W_FS = 10 / 7
StructureDecor.TOWER_H_FS = 12 / 7
StructureDecor.WALL_MIN_PX = 1.5
StructureDecor.DETAIL_MIN_PX = 3
StructureDecor.RUN_MAX = 6
--- The least distance (tiles) between two towers on the walls.
StructureDecor.TOWER_GAP = 3
--- A post's walls are worked out again at most this often (s), when the budget does not say.
StructureDecor.WALL_MIN_INTERVAL_S = 0.5
--- Edges one post may give at most.
StructureDecor.POST_EDGES_MAX = 600
--- Hidden pooled groups / wall pieces kept for reuse (the rest are destroyed).
StructureDecor.POOL_SPARE = 24
StructureDecor.WALL_SPARE = 96
--- Sprites drawn Pixelated (crisp, like the map's pixels) from this share of their own size up, smoothly
--- below (nearest-neighbour shrinking drops whole rows: an outline would go).
StructureDecor.PIXEL_FROM = 0.9

--- Caps (StructureDecorPlan.BUDGETS: phone or desktop, read at bind: at the client's start the
--- keyboard may not be known yet); set to a table to override.
StructureDecor.BUDGET = nil :: { [string]: number }?
local function budget(): { [string]: number }
	return StructureDecor.BUDGET
		or Plan.budget(UserInputService.TouchEnabled and not UserInputService.KeyboardEnabled)
end

-- the plates' radius (full-size tiles at gameplay zoom) per kind, from StructureLayer's numbers
local SHAPE_SCALE: { number } = {}
local PLATE_PER_SCALE: number = Plan.PLATE_R_PER_SCALE
do
	local m = script.Parent:FindFirstChild("StructureLayer")
	if m ~= nil and m:IsA("ModuleScript") then
		local ok, SL = pcall(require, m)
		if ok and type(SL) == "table" then
			if type(SL.SHAPE_SCALE) == "table" then
				SHAPE_SCALE = SL.SHAPE_SCALE
			end
			if
				type(SL.ICON_SIZE) == "number"
				and type(SL.DEVICE_RATIO) == "number"
				and type(SL.GROW_ZOOM) == "number"
				and SL.GROW_ZOOM > 0
			then
				PLATE_PER_SCALE = SL.ICON_SIZE * SL.DEVICE_RATIO / SL.GROW_ZOOM / 2
			end
		end
	end
end
local function plate_r(kind: number): number
	local sc = SHAPE_SCALE[kind + 1]
	return PLATE_PER_SCALE * (if type(sc) == "number" then sc else 1.15)
end

--- The sprite atlas (Map/StructureDecorSprites, generated): its cells and image once `id` is filled,
--- else nil (the Frame stand-ins). Read at bind; set them to try another atlas.
StructureDecor.CELLS = nil :: { [string]: any }?
StructureDecor.IMAGE = ""
do
	local m = script.Parent:FindFirstChild("StructureDecorSprites")
	if m ~= nil and m:IsA("ModuleScript") then
		local ok, S = pcall(require, m)
		if ok and type(S) == "table" and type(S.id) == "string" and S.id ~= "" and type(S.cells) == "table" then
			StructureDecor.CELLS = S.cells
			StructureDecor.IMAGE = if string.find(S.id, "://", 1, true) then S.id else "rbxassetid://" .. S.id
		end
	end
end

local WHITE = Color3.new(1, 1, 1)
local INK = Color3.fromRGB(Plan.NEUTRAL.ink[1], Plan.NEUTRAL.ink[2], Plan.NEUTRAL.ink[3])
local NEUTRAL: { [string]: Color3 } = {}
for name, rgb in Plan.NEUTRAL do
	NEUTRAL[name] = Color3.fromRGB(rgb[1], rgb[2], rgb[3])
end
local PIXELATED = Enum.ResamplerMode.Pixelated
local SMOOTH = Enum.ResamplerMode.Default

local function vscale(c: Color3, k: number): Color3
	local h, s, v = c:ToHSV()
	return Color3.fromHSV(h, s, math.clamp(v * k, 0, 1))
end

--- An owner's colours: D (dark) .. W (near white), and the colour sequences made from them.
local function new_palette(c: Color3): any
	return {
		base = c,
		D = vscale(c, 0.45),
		M = vscale(c, 0.74),
		L = c:Lerp(WHITE, 0.5),
		W = c:Lerp(WHITE, 0.82),
		seq = {},
	}
end

local function colour(pal: any, tok: string): Color3
	return pal[tok] or NEUTRAL[tok] or WHITE
end

local EPS = 0.002
--- Crisp blocks of colour, cols[1] .. cols[n] along a gradient (n <= 10).
local function blocks_seq(cols: { Color3 }): ColorSequence
	local n = #cols
	if n <= 1 then
		return ColorSequence.new(cols[1] or WHITE)
	end
	local kps = table.create(2 * n)
	for i = 1, n do
		local t0 = (i - 1) / n
		local t1 = i / n
		table.insert(kps, ColorSequenceKeypoint.new(if i == 1 then 0 else t0 + EPS, cols[i]))
		table.insert(kps, ColorSequenceKeypoint.new(if i == n then 1 else t1, cols[i]))
	end
	return ColorSequence.new(kps)
end

--- Crisp blocks alternating opaque and clear along a gradient (n <= 10): merlons, dashes.
local ALT: { [number]: NumberSequence } = {}
local function alt_seq(n: number): NumberSequence
	local s = ALT[n]
	if s == nil then
		if n <= 1 then
			s = NumberSequence.new(0)
		else
			local kps = table.create(2 * n)
			for i = 1, n do
				local v = if i % 2 == 1 then 0 else 1
				table.insert(kps, NumberSequenceKeypoint.new(if i == 1 then 0 else (i - 1) / n + EPS, v))
				table.insert(kps, NumberSequenceKeypoint.new(if i == n then 1 else i / n, v))
			end
			s = NumberSequence.new(kps)
		end
		ALT[n] = s
	end
	return s
end
local OPAQUE = NumberSequence.new(0)
local WHITE_SEQ = ColorSequence.new(WHITE)

--- A plan gradient's colour sequence (cached on the palette).
local function grad_seq(pal: any, g: any): ColorSequence
	local key = g.a .. "|" .. g.b .. "|" .. g.n
	local s = pal.seq[key]
	if s == nil then
		local ca, cb = colour(pal, g.a), colour(pal, g.b)
		local cols = table.create(g.n)
		for i = 1, g.n do
			cols[i] = if i % 2 == 1 then ca else cb
		end
		s = blocks_seq(cols)
		pal.seq[key] = s
	end
	return s
end

--- The dark 1 px outline round a Frame (a UIStroke on its border).
local function new_stroke(parent: Instance): UIStroke
	local s = Instance.new("UIStroke")
	s.Color = INK
	s.Thickness = 1
	s.Transparency = 0.05
	s.ApplyStrokeMode = Enum.ApplyStrokeMode.Border
	s.LineJoinMode = Enum.LineJoinMode.Miter
	s.Parent = parent
	return s
end

--- A sprite's cell in the atlas as (offset, size) Vector2s, cached.
local RECTS: { [string]: { Vector2 } } = {}
local function rect_of(cells: { [string]: any }, name: string): { Vector2 }
	local r = RECTS[name]
	if r == nil then
		local c = cells[name]
		r = { Vector2.new(c[1], c[2]), Vector2.new(c[3], c[4]) }
		RECTS[name] = r
	end
	return r
end

type Shape = { f: GuiObject, img: string?, is_img: boolean, corner: UICorner?, grad: UIGradient?, stroke: UIStroke? }
type Group = {
	frame: Frame,
	shapes: { Shape },
	used: number,
	sid: number,
	plan: any,
	pal: any,
	x: number,
	y: number,
	size: number,
	anim: any,
	resample: Enum.ResamplerMode,
}

local function new_frame(name: string, parent: Instance): Frame
	local f = Instance.new("Frame")
	f.Name = name
	f.BackgroundTransparency = 1
	f.BorderSizePixel = 0
	f.AnchorPoint = Vector2.new(0.5, 0.5)
	f.Parent = parent
	return f
end

--- Writes drawn items `items` (StructureDecorPlan.lower) into a group's frame (its shapes made as
--- needed, extras hidden): an ImageLabel from the atlas `cells` / `image`, or a Frame with its corner,
--- gradient (colour blocks or clear blocks) and outline. In the group's square (half side `half`,
--- full-size tiles), in scale units.
local function draw_shapes(g: any, items: { any }, half: number, pal: any, cells: any, image: string)
	local H2 = 2 * half
	local shapes = g.shapes
	for i, it in items do
		local img = it.img
		local sh = shapes[i]
		if sh ~= nil and sh.is_img ~= (img ~= nil) then
			sh.f:Destroy()
			sh = nil
		end
		if sh == nil then
			local f: GuiObject
			if img ~= nil then
				local l = Instance.new("ImageLabel")
				l.BackgroundTransparency = 1
				l.ScaleType = Enum.ScaleType.Stretch
				l.ResampleMode = g.resample or PIXELATED
				f = l
			else
				f = Instance.new("Frame")
			end
			f.Name = "S"
			f.BorderSizePixel = 0
			f.AnchorPoint = Vector2.new(0.5, 0.5)
			f.Parent = g.frame
			sh = { f = f, img = nil, is_img = img ~= nil, corner = nil, grad = nil, stroke = nil }
			shapes[i] = sh
		end
		local f: any = sh.f
		f.Visible = true
		f.Position = UDim2.fromScale(0.5 + it.x / H2, 0.5 + it.y / H2)
		f.Size = UDim2.fromScale(it.w / H2, it.h / H2)
		f.ZIndex = 1 + (it.z or 0) * 4 + (it.sub or 0)
		if img ~= nil then
			if sh.img ~= img then
				local r = rect_of(cells, img)
				f.Image = image
				f.ImageRectOffset = r[1]
				f.ImageRectSize = r[2]
				sh.img = img
			end
			f.ImageColor3 = if it.tint ~= nil then colour(pal, it.tint) else WHITE
			continue
		end
		f.Rotation = it.rot or 0
		f.BackgroundTransparency = it.t or 0
		local corner: any = sh.corner
		if it.corner ~= nil then
			if corner == nil then
				corner = Instance.new("UICorner")
				sh.corner = corner
			end
			corner.CornerRadius = UDim.new(it.corner, 0)
			corner.Parent = f
		elseif corner ~= nil then
			corner.Parent = nil
		end
		local gspec, tn = it.grad, it.tn
		local gr: any = sh.grad
		if gspec ~= nil or tn ~= nil then
			if gr == nil then
				gr = Instance.new("UIGradient")
				gr.Parent = f
				sh.grad = gr
			end
			if gspec ~= nil then
				-- (a UIGradient multiplies the frame's colour: white under it)
				f.BackgroundColor3 = WHITE
				gr.Color = grad_seq(pal, gspec)
				gr.Transparency = OPAQUE
				gr.Rotation = gspec.rot or 0
			else
				f.BackgroundColor3 = colour(pal, it.col)
				gr.Color = WHITE_SEQ
				gr.Transparency = alt_seq(tn)
				gr.Rotation = it.tnrot or 0
			end
			gr.Enabled = true
		else
			f.BackgroundColor3 = colour(pal, it.col)
			if gr ~= nil then
				gr.Enabled = false
			end
		end
		local stroke: any = sh.stroke
		if it.ol then
			if stroke == nil then
				stroke = new_stroke(f)
				sh.stroke = stroke
			end
			stroke.Enabled = true
		elseif stroke ~= nil then
			stroke.Enabled = false
		end
	end
	for i = #items + 1, g.used do
		shapes[i].f.Visible = false
	end
	g.used = #items
end

--- Every image of a group to `mode` (Pixelated near and above the sprites' own size, smooth below).
local function set_resample(g: any, mode: Enum.ResamplerMode)
	if g.resample == mode then
		return
	end
	g.resample = mode
	-- (the hidden ones too: draw_shapes takes them back as they are)
	for _, sh in g.shapes do
		if sh.is_img then
			(sh.f :: any).ResampleMode = mode
		end
	end
end

function StructureDecor.new(parent: Instance, view: any)
	local self = setmetatable({}, StructureDecor) :: any
	self.view = view
	local root = Instance.new("Frame")
	root.Name = "StructureDecor"
	root.BackgroundTransparency = 1
	root.Size = UDim2.fromScale(1, 1)
	root.ZIndex = StructureDecor.Z
	root.Parent = parent
	self.root = root
	--- the frame at the map's origin on the screen (whole px): walls and groups inside it
	local pan = Instance.new("Frame")
	pan.Name = "Pan"
	pan.BackgroundTransparency = 1
	pan.BorderSizePixel = 0
	pan.Size = UDim2.fromOffset(0, 0)
	pan.ZIndex = StructureDecor.Z
	pan.Parent = root
	self._pan = pan
	local walls = Instance.new("Frame")
	walls.Name = "Walls"
	walls.BackgroundTransparency = 1
	walls.Size = UDim2.fromOffset(0, 0)
	walls.ZIndex = 1
	walls.Visible = false
	walls.Parent = pan
	self._wall_root = walls
	local towers = Instance.new("Frame")
	towers.Name = "Towers"
	towers.BackgroundTransparency = 1
	towers.Size = UDim2.fromOffset(0, 0)
	towers.ZIndex = 2
	towers.Visible = false
	towers.Parent = pan
	self._tower_root = towers
	local decor = Instance.new("Frame")
	decor.Name = "Areas"
	decor.BackgroundTransparency = 1
	decor.Size = UDim2.fromOffset(0, 0)
	decor.ZIndex = 3
	decor.Visible = false
	decor.Parent = pan
	self._decor_root = decor
	-- the moving parts, in the moving ScreenGui
	local mroot = Instance.new("Frame")
	mroot.Name = "StructureDecorAnim"
	mroot.BackgroundTransparency = 1
	mroot.Size = UDim2.fromScale(1, 1)
	mroot.ZIndex = StructureDecor.ANIM_Z
	mroot.Visible = false
	mroot.Parent = if view ~= nil and view.moving_overlay ~= nil then view.moving_overlay else root
	self._anim_root = mroot
	local apan = Instance.new("Frame")
	apan.Name = "Pan"
	apan.BackgroundTransparency = 1
	apan.BorderSizePixel = 0
	apan.Size = UDim2.fromOffset(0, 0)
	apan.Parent = mroot
	self._apan = apan
	self._px, self._py = 0, 0
	-- (ours, perf round 6) the pinch between two layouts: both pan frames scaled by s / _ref_s
	local sc = Instance.new("UIScale")
	sc.Parent = pan
	local asc = Instance.new("UIScale")
	asc.Parent = apan
	self._scaler, self._ascaler = sc, asc
	self._k = 1.0
	--- the zoom laid out at, the zoom of the last frame, the map-unit box the last layout covers
	self._ref_s, self._prev_s = -1.0, -1.0
	self._cover = { math.huge, math.huge, -math.huge, -math.huge }

	self._state = nil :: any
	self._conns = {} :: { any }
	self._decor_on = false
	self._walls_on = false
	self._towers_on = false
	self._dirty = true
	--- the last layout: zoom, viewport, the map's origin on the screen
	self._lay_s, self._lay_vp = -1.0, nil :: Vector2?
	self._lay_x, self._lay_y = 0.0, 0.0
	--- the earliest tick a structure in the view finishes building (no event comes for that)
	self._next_active = math.huge
	--- sid -> Group drawn; pools by kind name; anims by kind
	self._groups = {} :: { [number]: Group }
	self._gpool = {} :: { [string]: { Group } }
	self._apool = {} :: { [string]: { any } }
	--- the animated groups on the screen (rebuilt by each layout)
	self._live = {} :: { any }
	--- sid -> { kind, level, tile, plan }
	self._plans = {} :: { [number]: any }
	--- owner -> palette
	self._pals = {} :: { [number]: any }
	--- groups to make, nearest first, and the set of sids the last layout chose
	self._queue = {} :: { number }
	self._keep = {} :: { [number]: boolean }
	self._cand = {} :: { number }
	self._dist = {} :: { [number]: number }
	--- structure snapshots (kind, owner, level, built) for telling a real change from a missile shot
	self._seen = {} :: { [number]: any }

	--- walls: posts (sid -> post), the cell grid (cell -> { [sid] = true }), posts still being built
	self._posts = {} :: { [number]: any }
	self._cells = {} :: { [number]: { [number]: boolean } }
	self._post_pending = {} :: { [number]: number }
	self._post_dirty = false
	self._walls_dirty = true
	self._wall_s, self._wall_k = -1.0, 1.0
	self._wall_live = {} :: { [number]: any }
	self._wall_next = {} :: { [number]: any }
	self._wall_free = {} :: { any }
	--- towers on the walls' joints: key -> tower drawn, the free ones
	self._tower_live = {} :: { [number]: any }
	self._tower_next = {} :: { [number]: any }
	self._tower_free = {} :: { any }
	self._codes = {} :: { number }
	self._code_seen = {} :: { [number]: boolean }
	self._R = 0.0
	self._C = 2
	self._W, self._H = 1, 1
	--- stats for dev checks (StructureDecor.stats)
	self._stats = { groups = 0, shapes = 0, anims = 0, posts = 0, runs = 0, towers = 0, scans = 0, scan_ms = 0.0, sprites = 0 }
	self._budget = budget()
	--- the sprite atlas (nil: the Frame stand-ins)
	self._sprite_cells = StructureDecor.CELLS
	self._sprite_image = StructureDecor.IMAGE
	return self
end

-- ---------------------------------------------------------------------------------------------
-- Binding and events
-- ---------------------------------------------------------------------------------------------

function StructureDecor.bind(self: any, state: any)
	self:unbind()
	self._state = state
	local function connect(sig: any, fn: (...any) -> ())
		if sig ~= nil and sig.Connect ~= nil then
			table.insert(self._conns, sig:Connect(fn))
		end
	end
	connect(state.snapshot_loaded, function()
		self:_reload()
	end)
	connect(state.tiles_changed, function(changed: { number })
		self:_on_tiles(changed)
	end)
	connect(state.alliance_changed, function(a: number, b: number)
		self:_owner_posts_dirty(a, b)
	end)
	connect(state.owner_added, function(id: number)
		-- (an owner sent again: maybe a slot that changed hands, in another colour)
		self._pals[id] = nil
		self:_owner_posts_dirty(id, id)
		self._dirty = true
	end)
	self:_reload()
end

function StructureDecor.unbind(self: any)
	for _, c in self._conns do
		c:Disconnect()
	end
	table.clear(self._conns)
	self:_clear()
	self._state = nil
end

function StructureDecor.destroy(self: any)
	self:unbind()
	self._anim_root:Destroy()
	self.root:Destroy()
end

--- Lets every group, wall piece and post go.
function StructureDecor._clear(self: any)
	for sid, g in self._groups do
		self:_release(g)
		self._groups[sid] = nil
	end
	table.clear(self._live)
	table.clear(self._queue)
	table.clear(self._keep)
	table.clear(self._plans)
	table.clear(self._pals)
	table.clear(self._seen)
	table.clear(self._posts)
	table.clear(self._cells)
	table.clear(self._post_pending)
	for key, w in self._wall_live do
		self:_wall_release(w)
		self._wall_live[key] = nil
	end
	for key, t in self._tower_live do
		self:_tower_release(t)
		self._tower_live[key] = nil
	end
	self._walls_dirty = true
	self._dirty = true
	self._next_active = math.huge
end

--- Everything again from the state (bound, or a new snapshot: perhaps another map).
function StructureDecor._reload(self: any)
	local st = self._state
	self:_clear()
	if st == nil then
		return
	end
	self._budget = budget()
	local map = st.map
	self._W = map.W or Defs.W
	self._H = map.H or Defs.H
	local VR = self.view and self.view.view_rules
	local R = if VR ~= nil then VR.defense_range() else (st.rules or BaseRules).defense_range()
	self._R = R
	self._C = Walls.cell_size(R)
	local rt = st.render_tick or st.tick or 0
	for sid in st.structures do
		self:_sync_post(sid, rt)
	end
end

-- GameState's structure signals, forwarded by MapView (sid first). structure_leveled also comes with
-- every SAM / silo shot: only a real change (kind, owner, level, built, tile) lays the areas out again.
function StructureDecor.on_structure_added(self: any, sid: number?)
	local st = self._state
	if st == nil then
		return
	end
	if type(sid) ~= "number" then
		self._dirty = true
		return
	end
	local s = st.structures[sid]
	local rt = st.render_tick or st.tick or 0
	local was = self._seen[sid]
	if s == nil then
		self._seen[sid] = nil
		self._plans[sid] = nil
		if was ~= nil or self._groups[sid] ~= nil then
			self._dirty = true
		end
		self:_sync_post(sid, rt)
		return
	end
	local built = (s.active_tick or 0) <= rt
	if
		was ~= nil
		and was.kind == s.kind
		and was.owner == s.owner
		and was.level == s.level
		and was.tile == s.tile
		and was.built == built
		and was.active == s.active_tick
	then
		return
	end
	self._seen[sid] = {
		kind = s.kind,
		owner = s.owner,
		level = s.level,
		tile = s.tile,
		built = built,
		active = s.active_tick,
	}
	self._dirty = true
	self:_sync_post(sid, rt)
end
StructureDecor.on_structure_changed = StructureDecor.on_structure_added
StructureDecor.on_structure_leveled = StructureDecor.on_structure_added

--- (GameState fires structure_removed while the structure is still in its table: it goes right after.)
function StructureDecor.on_structure_removed(self: any, sid: number?)
	if type(sid) == "number" then
		self._seen[sid] = nil
		self._plans[sid] = nil
		self._post_pending[sid] = nil
		self:_drop_post(sid)
	end
	self._dirty = true
end

function StructureDecor.mark_structures_dirty(self: any)
	self._dirty = true
end

-- ---------------------------------------------------------------------------------------------
-- Defense posts (the walls' sources)
-- ---------------------------------------------------------------------------------------------

function StructureDecor._drop_post(self: any, sid: number)
	local p = self._posts[sid]
	if p == nil then
		return
	end
	for _, cell in p.cells do
		local set = self._cells[cell]
		if set ~= nil then
			set[sid] = nil
			if next(set) == nil then
				self._cells[cell] = nil
			end
		end
	end
	self._posts[sid] = nil
	self._walls_dirty = true
end

--- Keeps the post record of structure `sid` in step with the state: a finished Defense Post has one
--- (registered in the cells round it), one being built waits in _post_pending, anything else none.
function StructureDecor._sync_post(self: any, sid: number, rt: number)
	local st = self._state
	local s = if st ~= nil then st.structures[sid] else nil
	if s == nil or s.kind ~= Defs.S_DEFENSE then
		self._post_pending[sid] = nil
		self:_drop_post(sid)
		return
	end
	if (s.active_tick or 0) > rt then
		self._post_pending[sid] = s.active_tick
		self:_drop_post(sid)
		return
	end
	self._post_pending[sid] = nil
	local p = self._posts[sid]
	if p ~= nil and p.tile == s.tile and p.owner == s.owner then
		p.dirty = true
		self._post_dirty = true
		return
	end
	self:_drop_post(sid)
	local W, H, C = self._W, self._H, self._C
	local R = self._R
	local cx, cy = s.tile % W, s.tile // W
	p = {
		sid = sid,
		tile = s.tile,
		owner = s.owner,
		edges = {},
		n = 0,
		sig = -1,
		dirty = true,
		last = -math.huge,
		inview = false,
		cells = Walls.post_cells(s.tile, W, H, C),
		u0 = cx - R,
		v0 = cy - R,
		u1 = cx + 1 + R,
		v1 = cy + 1 + R,
	}
	self._posts[sid] = p
	for _, cell in p.cells do
		local set = self._cells[cell]
		if set == nil then
			set = {}
			self._cells[cell] = set
		end
		set[sid] = true
	end
	self._post_dirty = true
	self._walls_dirty = true
	self._dirty = true
end

--- Tiles changed hands (GameState.tiles_changed: tile * 1024 + owner): the posts whose cells they fall
--- in are to look at their borders again.
function StructureDecor._on_tiles(self: any, changed: { number })
	local cells = self._cells
	if next(cells) == nil then
		return
	end
	local posts = self._posts
	local W, C = self._W, self._C
	local cw = (W + C - 1) // C
	local any = false
	for i = 1, #changed do
		local t = changed[i] // 1024
		local set = cells[((t // W) // C) * cw + (t % W) // C]
		if set ~= nil then
			for sid in set do
				local p = posts[sid]
				if p ~= nil and not p.dirty then
					p.dirty = true
					any = true
				end
			end
		end
	end
	if any then
		self._post_dirty = true
	end
end

--- The posts of owners `a` and `b` (an alliance between them was made or broken).
function StructureDecor._owner_posts_dirty(self: any, a: number, b: number)
	local any = false
	for _, p in self._posts do
		if p.owner == a or p.owner == b then
			p.dirty = true
			any = true
		end
	end
	if any then
		self._post_dirty = true
	end
end

-- ---------------------------------------------------------------------------------------------
-- Groups (a structure's dressing)
-- ---------------------------------------------------------------------------------------------

function StructureDecor._palette(self: any, st: any, owner: number): any
	local c = st:owner_color(owner)
	local pal = self._pals[owner]
	if pal == nil or pal.base ~= c then
		pal = new_palette(c)
		self._pals[owner] = pal
	end
	return pal
end

--- The plan of structure `s` (kept while its kind, level and tile stay).
function StructureDecor._plan_for(self: any, st: any, sid: number, s: any): any
	local rec = self._plans[sid]
	if rec ~= nil and rec.kind == s.kind and rec.level == s.level and rec.tile == s.tile then
		return rec.plan
	end
	local name = Defs.STRUCT_NAMES[s.kind]
	local opts = nil
	if s.kind == Defs.S_PORT then
		local map = st.map
		local W, H = self._W, self._H
		local k = tonumber(map.k_lin) or 1
		local tile = s.tile
		local ok, sea = pcall(Plan.sea_angle, function(t: number): boolean
			return map:is_water(t)
		end, tile, W, H, 10 / k)
		local u, v = tile % W + 0.5, tile // W + 0.5
		opts = {
			sea = if ok then sea else nil,
			water = function(x: number, y: number): boolean
				local tx, ty = math.floor(u + x / k), math.floor(v + y / k)
				if tx < 0 or ty < 0 or tx >= W or ty >= H then
					return false
				end
				return map:is_water(ty * W + tx)
			end,
		}
	end
	local plan = Plan.build(name, s.level, s.tile, plate_r(s.kind), opts)
	self._plans[sid] = { kind = s.kind, level = s.level, tile = s.tile, plan = plan }
	return plan
end

--- A plan as drawn with this layer's atlas (cached on the plan): its items and its animated items.
function StructureDecor._drawn(self: any, plan: any): any
	local cells = self._sprite_cells
	local d = plan._drawn
	if d == nil or d.cells ~= cells then
		local aitems, half = Plan.anim_items(plan.anim)
		d = {
			cells = cells,
			items = Plan.lower(plan.items, cells),
			anim_items = Plan.lower(aitems, cells),
			anim_half = half,
		}
		plan._drawn = d
	end
	return d
end

function StructureDecor._acquire(self: any, name: string): Group
	local pool = self._gpool[name]
	local g = if pool ~= nil then table.remove(pool) else nil
	if g ~= nil then
		g.frame.Visible = true
		return g
	end
	local f = new_frame("Area", self._decor_root)
	return {
		frame = f,
		shapes = {},
		used = 0,
		sid = -1,
		plan = nil,
		pal = nil,
		x = -1e9,
		y = -1e9,
		size = -1,
		anim = nil,
		resample = PIXELATED,
	}
end

function StructureDecor._release(self: any, g: Group)
	g.frame.Visible = false
	if g.anim ~= nil then
		self:_anim_release(g.anim)
		g.anim = nil
	end
	local name = if g.plan ~= nil then g.plan.name else "?"
	local pool = self._gpool[name]
	if pool == nil then
		pool = {}
		self._gpool[name] = pool
	end
	g.sid = -1
	g.x, g.y, g.size = -1e9, -1e9, -1
	if #pool < StructureDecor.POOL_SPARE then
		table.insert(pool, g)
	else
		g.frame:Destroy()
	end
end

function StructureDecor._anim_acquire(self: any, kind: string): any
	local pool = self._apool[kind]
	local a = if pool ~= nil then table.remove(pool) else nil
	if a ~= nil then
		a.frame.Visible = true
		return a
	end
	return {
		frame = new_frame(if kind == "march" then "March" else "Smoke", self._apan),
		shapes = {},
		used = 0,
		kind = kind,
		plan = nil,
		x = -1e9,
		y = -1e9,
		size = -1,
		off = -1,
		bob = 0,
		pose = -1,
		on = false,
		resample = PIXELATED,
	}
end

function StructureDecor._anim_release(self: any, a: any)
	a.frame.Visible = false
	a.on = false
	a.x, a.y, a.size, a.off, a.pose = -1e9, -1e9, -1, -1, -1
	local pool = self._apool[a.kind]
	if pool == nil then
		pool = {}
		self._apool[a.kind] = pool
	end
	if #pool < StructureDecor.POOL_SPARE then
		table.insert(pool, a)
	else
		a.frame:Destroy()
	end
end

--- Makes (or remakes) the group of structure `sid` from its plan.
function StructureDecor._build(self: any, st: any, sid: number, s: any, plan: any)
	local g = self._groups[sid]
	if g ~= nil and g.plan ~= nil and g.plan.name ~= plan.name then
		-- (another kind on the same id: start from a group of its own kind)
		self:_release(g)
		g = nil
	end
	if g == nil then
		g = self:_acquire(plan.name)
		self._groups[sid] = g
	end
	local grp = g :: Group
	local pal = self:_palette(st, s.owner)
	local drawn = self:_drawn(plan)
	local cells, image = self._sprite_cells, self._sprite_image
	grp.sid = sid
	draw_shapes(grp, drawn.items, Plan.R_GROUP, pal, cells, image)
	grp.plan = plan
	grp.pal = pal
	local spec = plan.anim
	if spec ~= nil then
		local a = grp.anim
		if a ~= nil and a.kind ~= spec.kind then
			self:_anim_release(a)
			a = nil
		end
		if a == nil then
			a = self:_anim_acquire(spec.kind)
			grp.anim = a
		end
		draw_shapes(a, drawn.anim_items, drawn.anim_half, pal, cells, image)
		a.plan = spec
		a.half = drawn.anim_half
		a.sprites = cells ~= nil
		a.size, a.x, a.y, a.off, a.pose = -1, -1e9, -1e9, -1, -1
	elseif grp.anim ~= nil then
		self:_anim_release(grp.anim)
		grp.anim = nil
	end
end

--- Sprites at `ppt` px per full-size tile are drawn Pixelated (else smoothly).
local function pixelated(ppt: number): boolean
	return ppt >= Plan.PX_PER_TILE * StructureDecor.PIXEL_FROM
end

--- A group (and its animated part) where structure tile `t` is at this zoom (pan-frame px).
local function place_group(g: any, t: number, W: number, s: number, ppt: number)
	local px, py = (t % W + 0.5) * s, (t // W + 0.5) * s
	local size = 2 * Plan.R_GROUP * ppt
	if g.x ~= px or g.y ~= py then
		g.x, g.y = px, py
		g.frame.Position = UDim2.fromOffset(px, py)
	end
	local mode = if pixelated(ppt) then PIXELATED else SMOOTH
	if g.size ~= size then
		g.size = size
		g.frame.Size = UDim2.fromOffset(size, size)
		set_resample(g, mode)
	end
	local a = g.anim
	if a ~= nil then
		local spec = a.plan
		local ax, ay = px + spec.x * ppt, py + spec.y * ppt
		local asz = 2 * a.half * ppt
		a.cx, a.cy = ax, ay
		-- (the march's and the smoke's movement are _animate's: here its resting place, on layouts only)
		if a.x ~= ax or a.y ~= ay then
			a.x, a.y = ax, ay
			a.frame.Position = UDim2.fromOffset(ax, ay)
			a.off = -1
		end
		if a.size ~= asz then
			a.size = asz
			a.frame.Size = UDim2.fromOffset(asz, asz)
			a.off = -1
			set_resample(a, mode)
		end
	end
end

-- ---------------------------------------------------------------------------------------------
-- Frame
-- ---------------------------------------------------------------------------------------------

function StructureDecor._place_pan(self: any, ox: number, oy: number, zk: number?)
	local x, y = math.round(ox), math.round(oy)
	if x ~= self._px or y ~= self._py then
		self._px, self._py = x, y
		self._pan.Position = UDim2.fromOffset(x, y)
		self._apan.Position = UDim2.fromOffset(x, y)
	end
	local z = zk or 1
	if z ~= self._k then
		self._k = z
		self._scaler.Scale = z
		self._ascaler.Scale = z
	end
end

function StructureDecor.tick(self: any, _dt: number)
	local st = self._state
	if st == nil then
		return
	end
	local cam = self.view.rig
	local k = tonumber(st.map and st.map.k_lin) or BaseRules.K_LIN
	local s = cam.scale
	local ppt = s / k
	local decor_on =
		Plan.toggle(self._decor_on, ppt, StructureDecor.DECOR_ON_PPT, StructureDecor.DECOR_OFF_PPT)
	local walls_on = Plan.toggle(self._walls_on, ppt, StructureDecor.WALL_ON_PPT, StructureDecor.WALL_OFF_PPT)
	if decor_on ~= self._decor_on then
		self._decor_on = decor_on
		self._decor_root.Visible = decor_on
		self._anim_root.Visible = decor_on
		self._dirty = true
	end
	if walls_on ~= self._walls_on then
		self._walls_on = walls_on
		self._wall_root.Visible = walls_on
		self._walls_dirty = true
		self._dirty = true
	end
	local towers_on = walls_on
		and Plan.toggle(self._towers_on, ppt, StructureDecor.TOWER_ON_PPT, StructureDecor.TOWER_OFF_PPT)
	if towers_on ~= self._towers_on then
		self._towers_on = towers_on
		self._tower_root.Visible = towers_on
		self._wall_s = -1
	end
	if not decor_on and not walls_on then
		return
	end
	local rt = st.render_tick or st.tick or 0
	-- (a structure finishing its construction sends no event: its tick is known)
	if rt >= self._next_active then
		self._next_active = math.huge
		self._dirty = true
	end
	if next(self._post_pending) ~= nil then
		for sid, at in self._post_pending do
			if rt >= at then
				self:_sync_post(sid, rt)
			end
		end
	end
	local ax, ay = cam:anchor()
	local cu, cv = cam.cu, cam.cv
	local ox, oy = ax - cu * s, ay - cv * s
	local vp = cam:viewport_size()
	-- (ours, perf round 6) the zoom laid out at: kept while a pinch stays within ZOOM_STEP of it (and
	-- on the same side of the sprites' Pixelated / smooth switch); the zoom stopping, a change or a
	-- new viewport lays out at the zoom itself
	local zooming = s ~= self._prev_s
	self._prev_s = s
	local ref = self._ref_s
	local step = StructureDecor.ZOOM_STEP
	if
		ref <= 0
		or not zooming
		or self._dirty
		or vp ~= self._lay_vp
		or s > ref * step
		or s < ref / step
		or pixelated(ppt) ~= pixelated(ref / k)
	then
		ref = s
	end
	self._ref_s = ref
	local zk = s / ref
	local ppt_ref = ref / k
	self:_place_pan(ox, oy, zk)
	-- the view (map units) inside the box the last layout covered: nothing to lay out (a pan within
	-- PAN_SLACK px, a pinch in)
	local vw, vh = vp.X, vp.Y
	local c = self._cover
	if
		self._dirty
		or ref ~= self._lay_s
		or vp ~= self._lay_vp
		or cu - ax / s < c[1]
		or cv - ay / s < c[2]
		or cu + (vw - ax) / s > c[3]
		or cv + (vh - ay) / s > c[4]
	then
		self._dirty = false
		self._lay_s, self._lay_vp, self._lay_x, self._lay_y = ref, vp, ox, oy
		local sl = StructureDecor.PAN_SLACK / s
		c[1], c[2] = cu - ax / s - sl, cv - ay / s - sl
		c[3], c[4] = cu + (vw - ax) / s + sl, cv + (vh - ay) / s + sl
		self:_layout(st, rt, s, ppt, ax, ay, cu, cv, vp, ref, ppt_ref)
	end
	if decor_on then
		self:_build_some(st, ref, ppt_ref)
		self:_animate(ppt_ref)
	end
	if walls_on then
		self:_walls_step(st, ref, ppt_ref, zk)
	end
end

--- Chooses the structures to dress (in the view and its slack, the nearest `groups`), lets the rest
--- go, places the kept ones and queues the ones to make; marks the posts near the view.
function StructureDecor._layout(
	self: any,
	st: any,
	rt: number,
	s: number,
	ppt: number,
	ax: number,
	ay: number,
	cu: number,
	cv: number,
	vp: Vector2,
	ref: number?,
	ppt_ref: number?
)
	-- (the view from the zoom `s`; the groups placed at the zoom laid out at, `ref`: the pan frames'
	-- UIScale takes the rest)
	local rs = ref or s
	local rppt = ppt_ref or ppt
	local W = self._W
	local vw, vh = vp.X, vp.Y
	local slack = StructureDecor.PAN_SLACK
	-- the view in map units (our tiles), grown by the slack and a group's half size
	local m = (slack + Plan.R_GROUP * ppt) / s
	local u0, v0 = cu - ax / s - m, cv - ay / s - m
	local u1, v1 = cu + (vw - ax) / s + m, cv + (vh - ay) / s + m
	-- (on the screen itself, for the animations)
	local mg = Plan.R_GROUP * ppt / s
	local su0, sv0 = cu - ax / s - mg, cv - ay / s - mg
	local su1, sv1 = cu + (vw - ax) / s + mg, cv + (vh - ay) / s + mg
	if self._walls_on then
		local wm = slack / s
		local changed = false
		for _, p in self._posts do
			local inv = p.u1 >= u0 + m - wm and p.u0 <= u1 - m + wm and p.v1 >= v0 + m - wm and p.v0 <= v1 - m + wm
			if inv ~= p.inview then
				p.inview = inv
				changed = true
			end
		end
		if changed then
			self._walls_dirty = true
		end
	end
	local live = self._live
	table.clear(live)
	if not self._decor_on then
		for sid, g in self._groups do
			self:_release(g)
			self._groups[sid] = nil
		end
		table.clear(self._queue)
		table.clear(self._keep)
		return
	end
	local cand, dist = self._cand, self._dist
	table.clear(dist)
	local n = 0
	local next_active = math.huge
	local names = Defs.STRUCT_NAMES
	for sid, str in st.structures do
		local t = str.tile
		local u, v = t % W + 0.5, t // W + 0.5
		if u < u0 or u > u1 or v < v0 or v > v1 then
			continue
		end
		local at = str.active_tick or 0
		if at > rt then
			if at < next_active then
				next_active = at
			end
			continue
		end
		if not Plan.has(names[str.kind]) then
			continue
		end
		n += 1
		cand[n] = sid
		local du, dv = u - cu, v - cv
		dist[sid] = du * du + dv * dv
	end
	for i = #cand, n + 1, -1 do
		cand[i] = nil
	end
	self._next_active = next_active
	n = Plan.select_nearest(cand, n, self._budget.groups, dist)
	local keep = self._keep
	table.clear(keep)
	for i = 1, n do
		keep[cand[i]] = true
	end
	for sid, g in self._groups do
		if not keep[sid] then
			self:_release(g)
			self._groups[sid] = nil
		end
	end
	local queue = self._queue
	table.clear(queue)
	for i = 1, n do
		local sid = cand[i]
		local str = st.structures[sid]
		local plan = self:_plan_for(st, sid, str)
		local g = self._groups[sid]
		if plan == nil then
			continue
		end
		if g == nil or g.plan ~= plan or g.pal ~= self:_palette(st, str.owner) then
			table.insert(queue, sid)
			if g == nil then
				continue
			end
		end
		place_group(g, str.tile, W, rs, rppt)
		local a = g.anim
		if a ~= nil then
			local u, v = str.tile % W + 0.5, str.tile // W + 0.5
			a.on = u >= su0 and u <= su1 and v >= sv0 and v <= sv1
			if a.on then
				table.insert(live, a)
			end
		end
	end
end

--- Makes up to `builds` queued groups this frame (nearest first).
function StructureDecor._build_some(self: any, st: any, s: number, ppt: number)
	local queue = self._queue
	if #queue == 0 then
		return
	end
	local W = self._W
	local made = 0
	local cap = self._budget.builds
	local i = 1
	while i <= #queue and made < cap do
		local sid = queue[i]
		i += 1
		local str = st.structures[sid]
		if str == nil or not self._keep[sid] then
			continue
		end
		local plan = self:_plan_for(st, sid, str)
		if plan == nil then
			continue
		end
		self:_build(st, sid, str, plan)
		made += 1
		local g = self._groups[sid]
		place_group(g, str.tile, W, s, ppt)
		local a = g.anim
		if a ~= nil and not a.on then
			-- (in the view's slack at least when made; the next layout says whether on the screen)
			a.on = true
			table.insert(self._live, a)
		end
	end
	-- (drop the i - 1 handled)
	local rest = #queue - (i - 1)
	table.move(queue, i, #queue, 1)
	for j = #queue, rest + 1, -1 do
		queue[j] = nil
	end
end

--- The squad marches to and fro across its parade ground (one Position a barracks; with the atlas the
--- soldiers swap between two poses each step, without it the squad bobs a pixel), the smoke rises (one
--- Position a factory).
function StructureDecor._animate(self: any, ppt: number)
	local now = FrameClock.now()
	local count = 0
	local cap = self._budget.anims
	local cells = self._sprite_cells
	for _, a in self._live do
		if not a.on or a.plan == nil or a.cx == nil then
			continue
		end
		if count >= cap then
			break
		end
		count += 1
		local spec = a.plan
		local ph = (now / spec.period + spec.phase) % 1
		local x, y
		if a.kind == "march" then
			local tri = 1 - 4 * math.abs(ph - 0.5)
			local off = math.floor(tri * spec.travel * ppt + 0.5)
			local pose = math.floor(now / spec.step) % 2
			x, y = a.cx + off, a.cy - (if a.sprites then 0 else pose)
			a.off = off
			if a.sprites and cells ~= nil and a.pose ~= pose then
				a.pose = pose
				local name = Plan.MARCH_POSES[pose + 1]
				local r = rect_of(cells, name)
				for i = 1, a.used do
					local sh = a.shapes[i]
					if sh.is_img then
						(sh.f :: any).ImageRectOffset = r[1]
						sh.img = name
					end
				end
			end
		else
			local off = math.floor(ph * spec.rise * ppt + 0.5)
			x, y = a.cx, a.cy - off
			a.off = off
		end
		if a.x ~= x or a.y ~= y then
			a.x, a.y = x, y
			a.frame.Position = UDim2.fromOffset(x, y)
		end
	end
	self._stats.anims = count
end

-- ---------------------------------------------------------------------------------------------
-- Walls
-- ---------------------------------------------------------------------------------------------

--- (`s` / `ppt`: the zoom laid out at; `zk`: the pan frames' UIScale)
function StructureDecor._walls_step(self: any, st: any, s: number, ppt: number, zk: number?)
	if self._post_dirty then
		local now = os.clock()
		local budget = self._budget.wall_tiles
		local every = self._budget.wall_every or StructureDecor.WALL_MIN_INTERVAL_S
		local still = false
		local W, H, R = self._W, self._H, self._R
		local owners = st.owner
		local P = 0
		local function allied(q: number): boolean
			return st:are_allies(P, q)
		end
		local t0 = os.clock()
		for _, p in self._posts do
			if not p.dirty then
				continue
			end
			if budget <= 0 or not p.inview or now - p.last < every then
				still = true
				continue
			end
			P = p.owner
			local edges = p.edges
			local n, visits = Walls.scan(owners, W, H, p.tile, R, P, allied, edges, StructureDecor.POST_EDGES_MAX)
			for i = n + 1, p.n do
				edges[i] = nil
			end
			local sig = Walls.signature(edges, n)
			if sig ~= p.sig or n ~= p.n then
				p.sig = sig
				self._walls_dirty = true
			end
			p.n = n
			p.dirty = false
			p.last = now
			budget -= visits
			self._stats.scans += 1
		end
		self._stats.scan_ms = (os.clock() - t0) * 1000
		self._post_dirty = still
	end
	if self._walls_dirty then
		self._walls_dirty = false
		self:_rebuild_walls(st)
		self._wall_s = -1
	end
	local z = zk or 1
	if self._wall_s ~= s or self._wall_k ~= z then
		self._wall_s, self._wall_k = s, z
		self:_place_walls(s, ppt, z)
	end
end

--- The pieces of wall the posts near the view give (one per edge, merged along the lines), each kept
--- in its frame while it stays the same, and a tower on every joint of the walls (at most
--- `wall_towers`).
function StructureDecor._rebuild_walls(self: any, st: any)
	local codes, seen = self._codes, self._code_seen
	table.clear(seen)
	local n = 0
	local cap = self._budget.wall_edges
	local posts = 0
	for _, p in self._posts do
		if not p.inview then
			continue
		end
		posts += 1
		local e = p.edges
		for i = 1, p.n do
			if n >= cap then
				break
			end
			local c = e[i]
			if not seen[c] then
				seen[c] = true
				n += 1
				codes[n] = c
			end
		end
	end
	for i = #codes, n + 1, -1 do
		codes[i] = nil
	end
	local runs = Walls.runs(codes, n, self._W, self._H, StructureDecor.RUN_MAX)
	local old, new = self._wall_live, self._wall_next
	table.clear(new)
	local kept = {}
	local maxr = self._budget.wall_runs
	for _, run in runs do
		if #kept >= maxr then
			break
		end
		table.insert(kept, run)
		local w = old[run.key]
		if w ~= nil then
			old[run.key] = nil
		else
			w = self:_wall_acquire()
			self:_wall_style(w, run, st)
		end
		w.run = run
		new[run.key] = w
	end
	for key, w in old do
		self:_wall_release(w)
		old[key] = nil
	end
	self._wall_live, self._wall_next = new, old
	-- the towers
	local towers = Walls.towers(kept, self._budget.wall_towers or 0, StructureDecor.TOWER_GAP)
	local told, tnew = self._tower_live, self._tower_next
	table.clear(tnew)
	for _, spec in towers do
		local t = told[spec.key]
		if t ~= nil then
			told[spec.key] = nil
		else
			t = self:_tower_acquire()
			self:_tower_style(t, spec, st)
		end
		t.spec = spec
		tnew[spec.key] = t
	end
	for key, t in told do
		self:_tower_release(t)
		told[key] = nil
	end
	self._tower_live, self._tower_next = tnew, told
	self._stats.posts = posts
	self._stats.runs = #kept
	self._stats.towers = #towers
end

function StructureDecor._wall_acquire(self: any): any
	local w = table.remove(self._wall_free)
	if w ~= nil then
		w.frame.Visible = true
		return w
	end
	local f = Instance.new("Frame")
	f.Name = "Wall"
	f.BorderSizePixel = 0
	f.AnchorPoint = Vector2.new(0.5, 0.5)
	f.ZIndex = 1
	local stroke = new_stroke(f)
	local top = Instance.new("Frame")
	top.Name = "Top"
	top.BorderSizePixel = 0
	top.ZIndex = 2
	top.Parent = f
	local g = Instance.new("UIGradient")
	g.Parent = top
	f.Parent = self._wall_root
	return { frame = f, stroke = stroke, top = top, grad = g, run = nil, x = -1e9, y = -1e9, w = -1, h = -1, detail = nil }
end

function StructureDecor._wall_release(self: any, w: any)
	w.frame.Visible = false
	w.run = nil
	w.x, w.y, w.w, w.h, w.detail = -1e9, -1e9, -1, -1, nil
	if #self._wall_free < StructureDecor.WALL_SPARE then
		table.insert(self._wall_free, w)
	else
		w.frame:Destroy()
	end
end

local PLANKS = { a = "wood_l", b = "wood", n = 7 }

--- A piece's look: a wall = dark stone in the owner's colour with its outline and light merlons along
--- the top (a row) or the middle (a column); a bridge = a plank deck across the border between two
--- dark rails.
function StructureDecor._wall_style(self: any, w: any, run: any, st: any)
	local pal = self:_palette(st, run.owner)
	local top, grad = w.top, w.grad
	w.frame.BackgroundTransparency = 0
	if run.style == Walls.BRIDGE then
		w.frame.BackgroundColor3 = NEUTRAL.wood
		top.BackgroundColor3 = WHITE
		grad.Color = grad_seq(pal, PLANKS)
		grad.Transparency = OPAQUE
		if run.horiz then
			-- (the border runs along a row: the deck crosses it up the screen, planks across the deck)
			top.Position = UDim2.fromScale(0.22, 0)
			top.Size = UDim2.fromScale(0.56, 1)
			grad.Rotation = 90
		else
			top.Position = UDim2.fromScale(0, 0.22)
			top.Size = UDim2.fromScale(1, 0.56)
			grad.Rotation = 0
		end
	else
		w.frame.BackgroundColor3 = pal.D
		top.BackgroundColor3 = pal.L
		grad.Color = WHITE_SEQ
		grad.Transparency = alt_seq(Walls.blocks(run.len, run.style))
		if run.horiz then
			top.Position = UDim2.fromScale(0, 0)
			top.Size = UDim2.fromScale(1, 0.42)
			grad.Rotation = 0
		else
			top.Position = UDim2.fromScale(0.29, 0)
			top.Size = UDim2.fromScale(0.42, 1)
			grad.Rotation = 90
		end
	end
	w.detail = nil
end

function StructureDecor._tower_acquire(self: any): any
	local t = table.remove(self._tower_free)
	if t ~= nil then
		t.frame.Visible = true
		return t
	end
	local cells = self._sprite_cells
	local f: any
	local top: any = nil
	if cells ~= nil and cells.tower ~= nil then
		f = Instance.new("ImageLabel")
		f.BackgroundTransparency = 1
		f.ScaleType = Enum.ScaleType.Stretch
		f.ResampleMode = PIXELATED
		local r = rect_of(cells, "tower")
		f.Image = self._sprite_image
		f.ImageRectOffset = r[1]
		f.ImageRectSize = r[2]
	else
		f = Instance.new("Frame")
		new_stroke(f)
		top = Instance.new("Frame")
		top.Name = "Top"
		top.BorderSizePixel = 0
		top.Position = UDim2.fromScale(-0.06, -0.06)
		top.Size = UDim2.fromScale(1.12, 0.34)
		top.ZIndex = 2
		new_stroke(top)
		top.Parent = f
	end
	f.Name = "Tower"
	f.BorderSizePixel = 0
	f.AnchorPoint = Vector2.new(0.5, 0.5)
	f.ZIndex = 1
	f.Parent = self._tower_root
	return { frame = f, top = top, spec = nil, x = -1e9, y = -1e9, w = -1, h = -1, is_img = top == nil }
end

function StructureDecor._tower_release(self: any, t: any)
	t.frame.Visible = false
	t.spec = nil
	t.x, t.y, t.w, t.h = -1e9, -1e9, -1, -1
	if #self._tower_free < StructureDecor.WALL_SPARE then
		table.insert(self._tower_free, t)
	else
		t.frame:Destroy()
	end
end

function StructureDecor._tower_style(self: any, t: any, spec: any, st: any)
	local pal = self:_palette(st, spec.owner)
	if t.is_img then
		t.frame.ImageColor3 = pal.L
	else
		t.frame.BackgroundColor3 = pal.M
		t.top.BackgroundColor3 = pal.L
	end
end

--- Every piece where it is at this zoom (pan-frame px): a wall inside its owner's tile against the
--- border, a bridge across it at the middle of its piece; outline and merlons from DETAIL_MIN_PX; the
--- towers on the joints, standing on the wall.
function StructureDecor._place_walls(self: any, s: number, ppt: number, zk: number?)
	-- (ours, perf round 6: `s` / `ppt` the zoom laid out at, `zk` the UIScale on top: the px floors
	-- below are screen px, so divided by it)
	local z = zk or 1
	local wt = math.max(StructureDecor.WALL_MIN_PX / z, StructureDecor.WALL_T_FS * ppt)
	local bl = math.max(3 / z, StructureDecor.BRIDGE_LEN_FS * ppt)
	local bwmax = StructureDecor.BRIDGE_W_FS * ppt
	local detail_px = StructureDecor.DETAIL_MIN_PX / z
	for _, w in self._wall_live do
		local run = w.run
		local mid = (run.start + run.len * 0.5) * s
		local x, y, sw, sh, thick
		if run.style == Walls.BRIDGE then
			local bw = math.max(2 / z, math.min(run.len * s, bwmax))
			if run.horiz then
				x, y, sw, sh = mid, run.edge * s, bw, bl
			else
				x, y, sw, sh = run.edge * s, mid, bl, bw
			end
			thick = bw
		else
			local off = run.inward * wt * 0.5
			local along = run.len * s
			if run.horiz then
				x, y, sw, sh = mid, run.edge * s + off, along, wt
			else
				x, y, sw, sh = run.edge * s + off, mid, wt, along
			end
			thick = wt
		end
		if w.x ~= x or w.y ~= y then
			w.x, w.y = x, y
			w.frame.Position = UDim2.fromOffset(x, y)
		end
		if w.w ~= sw or w.h ~= sh then
			w.w, w.h = sw, sh
			w.frame.Size = UDim2.fromOffset(sw, sh)
		end
		local detail = thick >= detail_px
		if w.detail ~= detail then
			w.detail = detail
			w.stroke.Enabled = detail
			w.top.Visible = detail
		end
	end
	if not self._towers_on then
		return
	end
	local tw, th = StructureDecor.TOWER_W_FS * ppt, StructureDecor.TOWER_H_FS * ppt
	local mode = if ppt >= Plan.PX_PER_TILE * StructureDecor.PIXEL_FROM then PIXELATED else SMOOTH
	for _, t in self._tower_live do
		local sp = t.spec
		local x = sp.u * s + sp.ox * wt * 0.5
		local y = sp.v * s + sp.oy * wt * 0.5 - th * 0.15
		if t.x ~= x or t.y ~= y then
			t.x, t.y = x, y
			t.frame.Position = UDim2.fromOffset(x, y)
		end
		if t.w ~= tw or t.h ~= th then
			t.w, t.h = tw, th
			t.frame.Size = UDim2.fromOffset(tw, th)
			if t.is_img then
				t.frame.ResampleMode = mode
			end
		end
	end
end

--- Counts for dev checks: groups and shapes drawn, animations running, posts near the view, wall
--- pieces, towers, post scans so far and the last scan pass's ms, whether the sprites are on.
function StructureDecor.stats(self: any): { [string]: number }
	local st = self._stats
	local groups, shapes = 0, 0
	for _, g in self._groups do
		groups += 1
		shapes += g.used + (if g.anim ~= nil then g.anim.used else 0)
	end
	st.groups = groups
	st.shapes = shapes
	st.sprites = if self._sprite_cells ~= nil then 1 else 0
	return table.clone(st)
end

return StructureDecor
