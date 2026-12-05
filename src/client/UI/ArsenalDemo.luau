--!nonstrict
-- The Arsenal's gameplay previews: each card's art plays a few seconds of what its item does in a
-- match, over and over (2026-10-12: the shop shows gameplay, as too few players were using it).
-- The scene is drawn like the
-- map: the player's land on the left, a nation's on the right with a city, its name and its troops,
-- the structures' plates (Assets/MapSprites, Assets/ArsenalArt). The ground is a piece of a real map
-- drawn the way a match draws it (Assets/ArsenalMaps: terrain, rivers and coasts, the territories
-- blended over them with their borders, a pixel a tile; 2026-10-24: a real map in place of
-- the solid background colours, which looked bad). Flat colours stand in without it.
--
-- What flies and what blows up is drawn art (the same day: real graphics in place of the pixel
-- circles, so that nukes and the other items look better): the shop
-- cards' own renders for the missiles and the bomber (Assets/ArsenalArt.renders), and effects drawn by
-- tools/assets/make_arsenal_fx.py (Assets/ArsenalFx): a fireball flipbook, a mushroom cloud, smoke
-- trails, shockwaves, scorch marks, a beam, tracers, bombs, warheads, a reticle, parachutes. Big hits
-- shake the scene.
--   mega       the missile arcs from the silo onto the city under a reticle: a white flash, a
--              shockwave, a mushroom cloud, the city gone, fallout
--   scatter    the missile splits over the city into five warheads, five fireballs
--   reinforce  three paratroopers drop in (+2.0K each), then the border advances into the nation
--   artillery  the battery fires a tracer every second or so into its range ring
--   airfield   a bomber takes off, crosses a marked spot and drops three bombs on it
--   railgun    it charges, then a beam crosses the whole scene: no range limit
--   stars2x    a payout, and a "2X" stamp doubling it
--   reload2x   two silos, the rapid one firing twice for the other's once
--   (round 5) paratroopers  a plane drops a squad deep in the nation: a pocket of the player's land
--   emp        a burst over the nation's buildings: blue rings, every building dark, then back on
--   orbital    a reticle locks from space, a beam straight down burns a circle away
--   fortress   a stronghold's ring; three waves of attacks break on the border wall
--   commandos  the border sweeps in twice as fast, the squad and gold arrows at its front
--   eraser     a heavy missile: a white-out, the land under it blank, the city gone, no fallout
--   (round 7) card_luck   three war cards dealt and turned; a lucky shine crosses them and each turns
--              again, rarer (common -> rare, common -> epic, rare -> legend)
--   card_extra three war cards dealt face up; they make room and a fourth slides in, "+1", and is picked
-- Everything is a function of the time into the loop (no state carried between frames), so a demo
-- starts anywhere and always shows a whole loop.
--
--   ArsenalDemo.new(parent, item, size_px, u, phase) -> demo;  demo:step(now);  demo:destroy()
--   ArsenalDemo.preload()  fetches the art once (the Arsenal calls it when it opens)
local IS_ROBLOX = typeof(game) == "Instance"
local function shared(folder: string, name: string): any
	if IS_ROBLOX then
		return require((game :: any):GetService("ReplicatedStorage"):WaitForChild("Airfront")[folder][name]) :: any
	end
	return (require :: any)("../../shared/" .. folder .. "/" .. name)
end
local Sprites = shared("Assets", "MapSprites")
local AA = shared("Assets", "ArsenalArt")
local FX: any = (function()
	local ok, m = pcall(shared, "Assets", "ArsenalFx")
	return if ok and type(m) == "table" then m else {}
end)()
--- the ground: pieces of real maps drawn like a match (tools/assets/make_arsenal_maps.py)
local MAPS: any = (function()
	local ok, m = pcall(shared, "Assets", "ArsenalMaps")
	return if ok and type(m) == "table" and type(m.scenes) == "table" then m else nil
end)()

local ArsenalDemo = {}
ArsenalDemo.__index = ArsenalDemo

--- One loop, seconds (Rapid Reload's: two of the normal reload, four of the rapid one).
ArsenalDemo.LOOP_S = 4.2
ArsenalDemo.LOOPS = { reload2x = 5.6, card_luck = 5.0, card_extra = 4.8 }
--- The nation the player's weapon is shown on, and its troops before it.
ArsenalDemo.ENEMY = "Northmark"
ArsenalDemo.ENEMY_TROOPS = 48000
ArsenalDemo.MY_TROOPS = 18000

-- (this fork) the map's labels' face, Roboto (UITheme's body face; upstream: Rubik): same size at the
-- same TextSize. (A string require: in Lune this module loads by path.)
local UITheme = require("./UITheme")
local FONT_H = UITheme.font(900)
local FONT_B = UITheme.font(700)
local WHITE = Color3.new(1, 1, 1)
local INK = Color3.fromRGB(14, 20, 38)
--- the player's land and the nation's (the map's pastel territories, each with a darker border)
local MINE = Color3.fromRGB(196, 160, 226)
local THEIRS = Color3.fromRGB(128, 204, 132)
local THEIRS_ALT = Color3.fromRGB(232, 150, 140)
local SCORCH = Color3.fromRGB(46, 34, 30)
--- under the map image while it loads
local NIGHT_GROUND = Color3.fromRGB(30, 38, 58)
local FIRE_GLOW = Color3.fromRGB(255, 168, 70)
local RED = Color3.fromRGB(255, 70, 70)
local PURPLE = Color3.fromRGB(176, 120, 255)
local GOLD = Color3.fromRGB(255, 205, 70)
local DUST = Color3.fromRGB(226, 204, 168)

-- structure columns: the map sprites' (city 0, silo 5), the Arsenal's (artillery 0, airfield 1, railgun 2)
local CITY_COL, SILO_COL = 0, 5
--- the renders stand a little tilted (the photographs' roll): turn them back this far when they fly
local RENDER_TILT = 10

local function clamp01(x: number): number
	return math.clamp(x, 0, 1)
end
local function lerp(a: number, b: number, t: number): number
	return a + (b - a) * t
end
--- 0 before a, 1 after b, eased between.
local function ramp(t: number, a: number, b: number): number
	local x = clamp01((t - a) / (b - a))
	return x * x * (3 - 2 * x)
end
local function dark(c: Color3, k: number): Color3
	return c:Lerp(Color3.new(0, 0, 0), k)
end
local function fmt_k(n: number): string
	if n >= 1000 then
		return string.format("%.1fK", n / 1000)
	end
	return tostring(math.floor(n + 0.5))
end

local function new(class: string, props: { [string]: any }, parent: Instance?): any
	local i = Instance.new(class)
	for k, v in props do
		(i :: any)[k] = v
	end
	if parent then
		i.Parent = parent
	end
	return i
end

--- A label's fade: its outline goes with it (a UIStroke keeps its own transparency).
local function fade(t: TextLabel, a: number)
	t.TextTransparency = a
	local st = t:FindFirstChildOfClass("UIStroke")
	if st ~= nil then
		st.Transparency = math.max(0.15, a)
	end
end

local preloaded = false
--- Fetches the art (once): the effects and the renders that fly. (By image labels: PreloadAsync given
--- the ids as strings fails for images.)
function ArsenalDemo.preload()
	if preloaded or not IS_ROBLOX then
		return
	end
	preloaded = true
	local labels = {}
	local function add(id: string)
		table.insert(labels, new("ImageLabel", { Image = id }))
	end
	for _, v in FX do
		if type(v) == "table" and type(v.id) == "string" then
			add(v.id)
		end
	end
	if MAPS ~= nil then
		add(MAPS.id)
	end
	for _, k in { "mega", "scatter", "airfield", "reinforce" } do
		local r = AA.renders and AA.renders[k]
		if r ~= nil then
			add(r.id)
		end
	end
	task.spawn(function()
		pcall(function()
			(game :: any):GetService("ContentProvider"):PreloadAsync(labels, function(id: string, status: any)
				-- (into the error report: whether players' clients get the map, 2026-10-24: a phone
				-- drew the previews' ground empty in production)
				if MAPS ~= nil and id == MAPS.id and status ~= Enum.AssetFetchStatus.Success then
					warn(("[Arsenal] the previews' map image did not load: %s"):format(tostring(status)))
				end
			end)
		end)
		for _, l in labels do
			l:Destroy()
		end
	end)
end

--- `under`: where the map ground goes, outside the scene's clipping group (CanvasGroup), the same size
--- and place as the group, `corner` px round; nil: in the scene.
function ArsenalDemo.new(
	parent: Instance,
	item: any,
	size: Vector2,
	u: number,
	phase: number?,
	under: Instance?,
	corner: number?
)
	local self = setmetatable({}, ArsenalDemo)
	self.key = item.key
	self.under, self.corner = under, corner
	self.W, self.H, self.u = size.X, size.Y, u
	self.phase = phase or 0
	self.loop = ArsenalDemo.LOOPS[item.key] or ArsenalDemo.LOOP_S
	self.parts = {}
	self._troops_shown = -1
	self._mine_shown = -1
	self._shake = 0
	--- how far the lands reach past the scene's edges (a shake must not show the card under them)
	self.M = math.ceil(8 * u)
	-- (not clipped: the card's CanvasGroup clips it, and a shaken root must not clip its own edge)
	local root = new("Frame", {
		Name = "Demo",
		BackgroundTransparency = 1,
		Size = UDim2.fromScale(1, 1),
		ZIndex = 5,
	}, parent)
	self.root = root
	local build = ArsenalDemo["_build_" .. item.key]
	if build ~= nil then
		build(self, item)
	else
		self:_land(0.42, THEIRS)
	end
	return self
end

function ArsenalDemo.destroy(self)
	if self.parts.map ~= nil then
		self.parts.map:Destroy()
	end
	self.root:Destroy()
end

-- ---------------------------------------------------------------------------------------------
-- Pieces (px, from fractions of the scene)
-- ---------------------------------------------------------------------------------------------

function ArsenalDemo._px(self, fx: number, fy: number): (number, number)
	return fx * self.W, fy * self.H
end

function ArsenalDemo._text(
	self,
	name: string,
	text: string,
	px: number,
	color: Color3,
	z: number,
	font: Font?
): TextLabel
	local t = new("TextLabel", {
		Name = name,
		BackgroundTransparency = 1,
		Text = text,
		FontFace = font or FONT_H,
		TextSize = math.max(8, math.floor(px)),
		TextColor3 = color,
		AnchorPoint = Vector2.new(0.5, 0.5),
		AutomaticSize = Enum.AutomaticSize.XY,
		ZIndex = z,
	}, self.root)
	new("UIStroke", { Color = INK, Thickness = math.max(1, px * 0.12), Transparency = 0.15 }, t)
	return t
end

--- Place `g` centred at scene fraction (fx, fy), `w` x `h` px.
function ArsenalDemo._at(self, g: GuiObject, fx: number, fy: number, w: number?, h: number?)
	local x, y = self:_px(fx, fy)
	g.Position = UDim2.fromOffset(x, y)
	if w ~= nil then
		g.Size = UDim2.fromOffset(w, h or w)
	end
end

--- An image, hidden until a script shows it.
function ArsenalDemo._img(self, name: string, image: string?, z: number, color: Color3?): ImageLabel
	return new("ImageLabel", {
		Name = name,
		BackgroundTransparency = 1,
		Image = image or "",
		ImageColor3 = color or WHITE,
		AnchorPoint = Vector2.new(0.5, 0.5),
		Visible = false,
		ZIndex = z,
	}, self.root)
end

--- One of the effects (Assets/ArsenalFx), hidden.
function ArsenalDemo._fx(self, name: string, key: string, z: number, color: Color3?): ImageLabel
	local f = FX[key]
	return self:_img(name, if f ~= nil then f.id else "", z, color)
end

--- Shows `g` at (fx, fy), `w` x `h` px, `a` transparent; nil `w` keeps its size.
function ArsenalDemo._show(self, g: ImageLabel, fx: number, fy: number, w: number?, h: number?, a: number?)
	g.Visible = true
	self:_at(g, fx, fy, w, h)
	g.ImageTransparency = a or 0
end

--- A flipbook (ArsenalFx explosion / mushroom), hidden.
function ArsenalDemo._flip(self, name: string, key: string, z: number): ImageLabel
	local f = FX[key]
	local g = self:_img(name, if f ~= nil then f.id else "", z)
	if f ~= nil then
		g.ImageRectSize = Vector2.new(f.cell, f.cell)
	end
	return g
end

--- Its frame at `k` of the way through (0..1); hidden outside.
function ArsenalDemo._flip_at(
	self,
	g: ImageLabel,
	key: string,
	fx: number,
	fy: number,
	d: number,
	k: number,
	a: number?
)
	local f = FX[key]
	if f == nil or k < 0 or k >= 1 then
		g.Visible = false
		return
	end
	local i = math.min(f.frames - 1, math.floor(k * f.frames))
	g.ImageRectOffset = Vector2.new((i % f.cols) * f.cell, (i // f.cols) * f.cell)
	self:_show(g, fx, fy, d, d, a)
end

--- One of the item renders (the shop cards' pictures), `h` px tall, hidden. `crop`: a part of it
--- (offset, size, in the render's pixels).
function ArsenalDemo._render(self, name: string, key: string, h: number, z: number, crop: { Vector2 }?): ImageLabel
	local r = AA.renders and AA.renders[key]
	local g = self:_img(name, if r ~= nil then r.id else "", z)
	local w, hh = if r ~= nil then r.w else 1, if r ~= nil then r.h else 1
	if crop ~= nil then
		g.ImageRectOffset = crop[1]
		g.ImageRectSize = crop[2]
		w, hh = crop[2].X, crop[2].Y
	end
	g.Size = UDim2.fromOffset(h * math.abs(w) / hh, h)
	return g
end

--- The scene shakes: `amp` px (of u), dying away over `dur` after `t0`.
function ArsenalDemo._kick(self, t: number, t0: number, amp: number, dur: number)
	local k = (t - t0) / dur
	if k >= 0 and k < 1 then
		self._shake = math.max(self._shake, amp * self.u * (1 - k) ^ 2)
	end
end

--- The two lands: the player's up to `split` of the width, the nation's after it, each with a few
--- darker specks (the map's terrain) and a border in its darker shade. They reach M px past the
--- scene's edges, for the shake. Keeps the parts the scripts move (`mine`, `theirs`, the borders).
function ArsenalDemo._land(self, split: number, theirs: Color3)
	if self:_map(split) then
		return
	end
	local p = self.parts
	local W, H, u, M = self.W, self.H, self.u, self.M
	p.theirs_col = theirs
	local function land(name: string, col: Color3): Frame
		return new("Frame", {
			Name = name,
			BackgroundColor3 = col,
			BorderSizePixel = 0,
			ClipsDescendants = true,
			ZIndex = 5,
		}, self.root)
	end
	p.mine, p.theirs = land("Mine", MINE), land("Theirs", theirs)
	p.bl = new(
		"Frame",
		{ Name = "BorderMine", BackgroundColor3 = dark(MINE, 0.38), BorderSizePixel = 0, ZIndex = 6 },
		self.root
	)
	p.br = new(
		"Frame",
		{ Name = "BorderTheirs", BackgroundColor3 = dark(theirs, 0.38), BorderSizePixel = 0, ZIndex = 6 },
		self.root
	)
	-- the specks: fixed, across the whole scene for each land (a land shows the ones over it), from
	-- the item's name
	local seed = 0
	for i = 1, #self.key do
		seed = (seed * 31 + string.byte(self.key, i)) % 9973
	end
	local function rnd(): number
		seed = (seed * 1103 + 12345) % 9973
		return seed / 9973
	end
	local sp = math.max(2, math.floor(2.2 * u))
	p.specks = {}
	for i = 1, 36 do
		local on_mine = i % 2 == 0
		local s = new("Frame", {
			Name = "Speck",
			BackgroundColor3 = dark(if on_mine then MINE else theirs, 0.07),
			BorderSizePixel = 0,
			Size = UDim2.fromOffset(sp * (1 + i % 3), sp),
			ZIndex = 5,
		}, if on_mine then p.mine else p.theirs)
		local fx, fy = rnd(), rnd()
		s.Position = UDim2.fromOffset(fx * W + M, fy * H + M)
		if not on_mine then
			table.insert(p.specks, { s = s, x = fx * W, y = fy * H + M })
		end
	end
	self:_split(split)
end

--- The border between the lands at `split` of the width.
function ArsenalDemo._split(self, split: number)
	local p = self.parts
	if p.split == split then
		return
	end
	p.split = split
	local W, H, u, M = self.W, self.H, self.u, self.M
	local x = math.floor(split * W + 0.5)
	local bw = math.max(1, math.floor(1.6 * u))
	p.mine.Position = UDim2.fromOffset(-M, -M)
	p.mine.Size = UDim2.fromOffset(x + M, H + 2 * M)
	p.theirs.Position = UDim2.fromOffset(x, -M)
	p.theirs.Size = UDim2.fromOffset(W - x + M, H + 2 * M)
	for _, sp in p.specks do
		sp.s.Position = UDim2.fromOffset(sp.x - x, sp.y)
	end
	p.bl.Size = UDim2.fromOffset(bw, H + 2 * M)
	p.br.Size = UDim2.fromOffset(bw, H + 2 * M)
	p.bl.Position = UDim2.fromOffset(x - bw, -M)
	p.br.Position = UDim2.fromOffset(x, -M)
end

--- The ground from Assets/ArsenalMaps (false: it has no scene for this item). Its rect is a window of
--- the scene's cell with the scene's shape (whole tiles), placed so the cell's border column lands at
--- `split` of the width.
---   * With `under` (the Arsenal), it lies under the scene's clipping group, rounded itself, and stays
---     put when the scene shakes. In the group, pixelated, it drew nothing on an iPhone in production
---     (v96, 2026-10-24: the Arsenal's map previews were empty in the card) while Studio
---     drew it; the game's other pixelated atlases (the Locker's skins, the map's units) are in no group.
---   * Without, it is in the scene and reaches M px past its edges (for the shake).
function ArsenalDemo._map(self, split: number?): boolean
	local sc = MAPS and MAPS.scenes[self.key]
	if sc == nil then
		return false
	end
	local p = self.parts
	local W, H = self.W, self.H
	local pad = if self.under ~= nil then 0 else self.M
	local cell: Vector2 = MAPS.cell
	local aspect = (W + 2 * pad) / (H + 2 * pad)
	local rw, rh
	if aspect <= cell.X / cell.Y then
		rh = cell.Y
		rw = math.max(1, math.floor(rh * aspect + 0.5))
	else
		rw = cell.X
		rh = math.max(1, math.floor(rw / aspect + 0.5))
	end
	local f = ((split or 0.5) * W + pad) / (W + 2 * pad)
	local rx = math.clamp(math.floor((sc.split or split or 0.5) * cell.X - f * rw + 0.5), 0, cell.X - rw)
	p.map_rect = Vector2.new(rx, (cell.Y - rh) // 2)
	p.map_rw = rw
	p.map_pad = pad
	p.map_scene = sc
	p.map_frame = 1
	p.theirs_col = sc.enemy or THEIRS
	p.map = new("ImageLabel", {
		Name = "Map",
		BackgroundColor3 = NIGHT_GROUND,
		BorderSizePixel = 0,
		Image = MAPS.id,
		ImageRectOffset = sc.frames[1] + p.map_rect,
		ImageRectSize = Vector2.new(rw, rh),
		ResampleMode = Enum.ResamplerMode.Pixelated,
		Position = UDim2.fromOffset(-pad, -pad),
		Size = UDim2.fromOffset(W + 2 * pad, H + 2 * pad),
		ZIndex = if self.under ~= nil then 40 else 5,
	}, self.under or self.root)
	if self.under ~= nil and self.corner ~= nil then
		new("UICorner", { CornerRadius = UDim.new(0, self.corner) }, p.map)
	end
	return true
end

--- Whether the scene's ground is the map (the Arsenal then clears its group's own ground).
function ArsenalDemo.has_map(self): boolean
	return self.parts.map ~= nil
end

--- Reinforcements: the border `push` (0..1) of the way through its advance. Returns where the border
--- now is (of the scene's width).
function ArsenalDemo._advance(self, from: number, to: number, push: number): number
	local p = self.parts
	local sc = p.map_scene
	if sc == nil then
		local split = math.floor((from + (to - from) * push) * 200 + 0.5) / 200
		self:_split(split)
		return split
	end
	if #sc.frames < 2 then
		return from
	end
	local n = #sc.frames
	local k = math.clamp(math.floor(push * (n - 1) + 0.5), 0, n - 1)
	if k + 1 ~= p.map_frame then
		p.map_frame = k + 1
		p.map.ImageRectOffset = sc.frames[k + 1] + p.map_rect
	end
	-- (the cell's border column for this frame, on screen)
	local bx = sc.split * MAPS.cell.X + sc.advance * k / (n - 1)
	local W, pad = self.W, p.map_pad
	return ((bx - p.map_rect.X) / p.map_rw * (W + 2 * pad) - pad) / W
end

--- A structure's plate (as Map/StructureLayer draws it: the whole shape in the rim's colour, the inset
--- shape over it in `fill`, the glyph in white), `d` px wide. `col`: the structure kind, counted from
--- the Arsenal's first (Defs.S_ARTILLERY) when `arsenal`.
function ArsenalDemo._plate(self, name: string, col: number, arsenal: boolean, fill: Color3, d: number): ImageLabel
	local shapes, icons = Sprites.shapes, Sprites.icons
	if arsenal then
		col += 6
	end
	local cell = shapes.cell
	local plate = new("ImageLabel", {
		Name = name,
		BackgroundTransparency = 1,
		Image = shapes.id,
		ImageRectOffset = Vector2.new(col * cell, 0),
		ImageRectSize = Vector2.new(cell, cell),
		ImageColor3 = dark(fill, 0.55),
		AnchorPoint = Vector2.new(0.5, 0.5),
		Size = UDim2.fromOffset(d, d),
		ZIndex = 9,
	}, self.root)
	new("ImageLabel", {
		Name = "Fill",
		BackgroundTransparency = 1,
		Image = shapes.id,
		ImageRectOffset = Vector2.new(col * cell, cell),
		ImageRectSize = Vector2.new(cell, cell),
		ImageColor3 = fill,
		Size = UDim2.fromScale(1, 1),
		ZIndex = 9,
	}, plate)
	new("ImageLabel", {
		Name = "Glyph",
		BackgroundTransparency = 1,
		Image = icons.id,
		ImageRectOffset = Vector2.new(col * icons.cell, 0),
		ImageRectSize = Vector2.new(icons.cell, icons.cell),
		ImageColor3 = WHITE,
		AnchorPoint = Vector2.new(0.5, 0.5),
		Position = UDim2.fromScale(0.5, 0.5),
		Size = UDim2.fromScale(0.62, 0.62),
		ZIndex = 10,
	}, plate)
	return plate
end

--- A structure's plate size for this scene.
function ArsenalDemo._plate_d(self): number
	return math.clamp(self.H * 0.28, 15 * self.u, 32 * self.u)
end

--- The nation: its name and troops over its land, its city. `fx`: where its middle is.
function ArsenalDemo._nation(self, fx: number, city_fx: number, city_fy: number)
	local p = self.parts
	local H, u = self.H, self.u
	local fs = math.clamp(H * 0.13, 9 * u, 15 * u)
	-- (over the blasts)
	p.name = self:_text("Nation", ArsenalDemo.ENEMY, fs, WHITE, 22)
	self:_at(p.name, fx, 0.2)
	p.troops =
		self:_text("Troops", fmt_k(ArsenalDemo.ENEMY_TROOPS), fs * 0.9, Color3.fromRGB(255, 236, 200), 22, FONT_B)
	self:_at(p.troops, fx, 0.2 + fs * 1.05 / H)
	local d = math.clamp(H * 0.3, 16 * u, 34 * u)
	p.city = self:_plate("City", CITY_COL, false, dark(p.theirs_col, 0.3), d)
	self:_at(p.city, city_fx, city_fy)
	p.city_at = Vector2.new(city_fx, city_fy)
	p.pop = self:_text("Pop", "", fs * 0.95, Color3.fromRGB(255, 96, 96), 23)
	p.pop.Visible = false
end

--- The nation's troops at `n`; a loss shows as a red figure rising from (fx, fy) for 0.9 s after `t0`.
function ArsenalDemo._troops(self, n: number, loss: number?, t: number?, t0: number?, fx: number?, fy: number?)
	local p = self.parts
	local shown = math.floor(n / 100)
	if shown ~= self._troops_shown then
		self._troops_shown = shown
		p.troops.Text = fmt_k(n)
	end
	local k = if loss ~= nil and t ~= nil and t0 ~= nil then (t - t0) / 0.9 else -1
	if k >= 0 and k <= 1 then
		p.pop.Visible = true
		p.pop.Text = "-" .. fmt_k(loss :: number)
		fade(p.pop, k * k)
		-- (from the hit, but under the nation's troops, which it would hide)
		self:_at(p.pop, fx or 0.75, math.max(fy or 0.5, 0.52) - 0.12 * k)
	else
		p.pop.Visible = false
	end
end

--- Along an arc from a to b (scene fractions), `lift` of the height at its top; `s` 0..1. Returns
--- the point and the heading on screen (degrees, 0 = right).
function ArsenalDemo._arc(self, a: Vector2, b: Vector2, lift: number, s: number): (number, number, number)
	local x = lerp(a.X, b.X, s)
	local y = lerp(a.Y, b.Y, s) - lift * math.sin(math.pi * s)
	local dx = (b.X - a.X) * self.W
	local dy = ((b.Y - a.Y) - lift * math.pi * math.cos(math.pi * s)) * self.H
	return x, y, math.deg(math.atan2(dy, dx))
end

--- An explosion: a flash, the fireball's flipbook, a shockwave, and the scorch it leaves.
function ArsenalDemo._boom(self, name: string, tint: Color3?): any
	return {
		scorch = self:_fx(name .. "Scorch", "scorch", 7, SCORCH),
		flash = self:_fx(name .. "Flash", "glow", 15, tint or FIRE_GLOW),
		fire = self:_flip(name .. "Fire", "explosion", 16),
		ring = self:_fx(name .. "Ring", "ring", 17, tint),
	}
end

--- It at (fx, fy), `r` px: `since` seconds after it went off (negative: not yet), the fireball lasting
--- `dur`; the scorch stays until the loop's end (`t`, the time into the loop).
function ArsenalDemo._boom_at(self, b: any, fx: number, fy: number, r: number, since: number, dur: number, t: number)
	if since < 0 then
		b.scorch.Visible, b.flash.Visible, b.fire.Visible, b.ring.Visible = false, false, false, false
		return
	end
	-- the flash: big and brief
	local fk = since / 0.3
	if fk < 1 then
		self:_show(b.flash, fx, fy, r * (2.4 + 1.6 * fk), nil, 0.05 + 0.95 * fk * fk)
	else
		b.flash.Visible = false
	end
	self:_flip_at(b.fire, "explosion", fx, fy, r * 2.6, since / dur)
	local rk = since / 0.5
	if rk < 1 then
		local d = r * (0.8 + 2.4 * (1 - (1 - rk) ^ 2))
		self:_show(b.ring, fx, fy, d, d, 0.1 + 0.9 * rk)
	else
		b.ring.Visible = false
	end
	if since > 0.12 then
		self:_show(b.scorch, fx, fy, r * 1.5, r * 1.5, 0.35 + 0.65 * ramp(t, self.loop - 0.4, self.loop))
	else
		b.scorch.Visible = false
	end
end

--- A smoke trail: `n` puffs, each left where the munition passed and fading.
function ArsenalDemo._trail(self, name: string, n: number, tint: Color3?): { ImageLabel }
	local out = {}
	for i = 1, n do
		out[i] = self:_fx(name .. i, "smoke", 10, tint)
	end
	return out
end

--- The trail of a flight from `t0` to `t1` along `path(s) -> (fx, fy)`, puffs `d` px, `life` s each.
function ArsenalDemo._trail_at(
	self,
	puffs: { ImageLabel },
	path: (number) -> (number, number),
	t0: number,
	t1: number,
	t: number,
	d: number,
	life: number
)
	local n = #puffs
	for i, g in puffs do
		local s = (i - 0.5) / n
		local age = t - lerp(t0, t1, s)
		if age < 0 or age > life then
			g.Visible = false
		else
			local k = age / life
			local x, y = path(s)
			self:_show(g, x, y - 0.04 * k, d * (0.55 + 0.9 * k), d * (0.55 + 0.9 * k), 0.2 + 0.8 * k)
			g.Rotation = i * 47 + k * 30
		end
	end
end

--- A puff of smoke at (fx, fy), `since` seconds after it was made, `life` s, `d` px.
function ArsenalDemo._puff_at(self, g: ImageLabel, fx: number, fy: number, d: number, since: number, life: number)
	local k = since / life
	if k < 0 or k >= 1 then
		g.Visible = false
		return
	end
	self:_show(g, fx, fy - 0.08 * k, d * (0.6 + 0.9 * k), d * (0.6 + 0.9 * k), 0.15 + 0.85 * k)
end

--- The loop's clock.
function ArsenalDemo._t(self, now: number): number
	return (now + self.phase) % self.loop
end

function ArsenalDemo.step(self, now: number)
	local f = ArsenalDemo["_step_" .. self.key]
	if f == nil then
		return
	end
	local t = self:_t(now)
	self._shake = 0
	f(self, t)
	local s = self._shake
	self.root.Position = if s > 0.3
		then UDim2.fromOffset(math.sin(t * 91) * s, math.cos(t * 73) * s)
		else UDim2.fromOffset(0, 0)
end

-- ---------------------------------------------------------------------------------------------
-- The scripts
-- ---------------------------------------------------------------------------------------------

-- Mega Nuke: from the silo onto the city under a reticle; a flash, a shockwave, a mushroom cloud.
local MEGA_FLY, MEGA_HIT = 0.35, 1.5
function ArsenalDemo._build_mega(self, _it: any)
	local p = self.parts
	local H = self.H
	self:_land(0.4, THEIRS)
	self:_nation(0.72, 0.72, 0.74)
	p.silo = self:_plate("Silo", SILO_COL, false, dark(MINE, 0.3), self:_plate_d())
	self:_at(p.silo, 0.15, 0.7)
	p.launch = { self:_fx("Launch1", "smoke", 8), self:_fx("Launch2", "smoke", 8) }
	p.fallout = self:_fx("Fallout", "glow", 7, Color3.fromRGB(255, 132, 36)) -- (ours: burning, not green; SimFallout)
	p.reticle = self:_fx("Reticle", "reticle", 12, RED)
	p.trail = self:_trail("Trail", 10)
	p.missile = self:_render("Missile", "mega", H * 0.36, 13)
	p.boom = self:_boom("Blast")
	p.wave = self:_fx("Wave", "ring", 18)
	p.cloud = self:_flip("Cloud", "mushroom", 19)
	-- (its ground is 86 % of the way down its cell)
	p.cloud.AnchorPoint = Vector2.new(0.5, 0.86)
	p.white = new("Frame", {
		Name = "Flash",
		BackgroundColor3 = WHITE,
		BackgroundTransparency = 1,
		BorderSizePixel = 0,
		Position = UDim2.fromOffset(-self.M, -self.M),
		Size = UDim2.new(1, 2 * self.M, 1, 2 * self.M),
		ZIndex = 21,
	}, self.root)
end

function ArsenalDemo._step_mega(self, t: number)
	local p = self.parts
	local H = self.H
	local a, b = Vector2.new(0.15, 0.62), p.city_at
	local lift = 0.46
	local function path(s: number): (number, number)
		local x, y = self:_arc(a, b, lift, s)
		return x, y
	end
	-- the launch: smoke at the silo
	for i, g in p.launch do
		self:_puff_at(g, 0.15 + (i - 1.5) * 0.05, 0.7, H * 0.26, t - MEGA_FLY + 0.05 * i, 1.0)
	end
	local s = (t - MEGA_FLY) / (MEGA_HIT - MEGA_FLY)
	if s > 0 and s < 1 then
		local x, y, h = self:_arc(a, b, lift, s)
		-- (nearer the camera at the top of its arc)
		local k = 1 + 0.3 * math.sin(math.pi * s)
		local r = AA.renders and AA.renders.mega
		local mh = H * 0.36 * k
		self:_show(p.missile, x, y, mh * (if r ~= nil then r.w / r.h else 0.6), mh)
		p.missile.Rotation = h + 90 - RENDER_TILT
	else
		p.missile.Visible = false
	end
	self:_trail_at(p.trail, path, MEGA_FLY, MEGA_HIT, t, H * 0.2, 1.1)
	-- the reticle on the city while it comes
	if t > 0.15 and t < MEGA_HIT then
		local pulse = 1 + 0.1 * math.sin(t * 14)
		self:_show(p.reticle, b.X, b.Y, H * 0.5 * pulse, H * 0.5 * pulse, 0.1)
		p.reticle.Rotation = t * 40
	else
		p.reticle.Visible = false
	end
	local since = t - MEGA_HIT
	-- the hit: the whole scene goes white for a moment and shakes
	p.white.BackgroundTransparency = if since >= 0 and since < 0.4 then 0.15 + 0.85 * (since / 0.4) else 1
	self:_kick(t, MEGA_HIT, 6, 0.8)
	self:_boom_at(p.boom, b.X, b.Y, H * 0.42, since, 1.0, t)
	local wk = since / 0.75
	if wk >= 0 and wk < 1 then
		local d = H * (0.4 + 2.4 * (1 - (1 - wk) ^ 2))
		self:_show(p.wave, b.X, b.Y, d, d, 0.05 + 0.95 * wk)
	else
		p.wave.Visible = false
	end
	-- the mushroom cloud rises and stays, and goes as the loop ends
	if since >= 0.05 then
		local ck = math.min(0.999, (since - 0.05) / 1.7)
		self:_flip_at(p.cloud, "mushroom", b.X, b.Y + 0.04, H * 0.92, ck, ramp(t, self.loop - 0.5, self.loop))
	else
		p.cloud.Visible = false
	end
	-- the fallout under it
	if since > 0.6 then
		self:_show(p.fallout, b.X, b.Y, H * 1.5, H * 1.2, 0.45 + 0.55 * ramp(t, self.loop - 0.5, self.loop))
	else
		p.fallout.Visible = false
	end
	local loss = 26400
	self:_troops(
		if since >= 0 then ArsenalDemo.ENEMY_TROOPS - loss else ArsenalDemo.ENEMY_TROOPS,
		loss,
		t,
		MEGA_HIT,
		b.X,
		0.42
	)
	-- (the city goes with it)
	p.city.Visible = since < 0.08
end

-- Scattershot: the missile splits over the city into five warheads.
local SCATTER = {
	Vector2.new(-0.14, -0.2),
	Vector2.new(0.12, -0.22),
	Vector2.new(-0.18, 0.12),
	Vector2.new(0.16, 0.14),
	Vector2.new(0.0, 0.0),
}
local SCAT_FLY, SCAT_SPLIT = 0.3, 1.15
function ArsenalDemo._build_scatter(self, _it: any)
	local p = self.parts
	local H = self.H
	self:_land(0.38, THEIRS)
	self:_nation(0.7, 0.7, 0.62)
	p.silo = self:_plate("Silo", SILO_COL, false, dark(MINE, 0.3), self:_plate_d())
	self:_at(p.silo, 0.14, 0.7)
	p.launch = self:_fx("Launch", "smoke", 8)
	p.trail = self:_trail("Trail", 8)
	p.missile = self:_render("Missile", "scatter", H * 0.34, 13)
	p.pop_flash = self:_fx("Split", "glow", 14, Color3.fromRGB(255, 236, 180))
	p.heads, p.booms, p.htrails = {}, {}, {}
	for i = 1, #SCATTER do
		p.heads[i] = self:_fx("Warhead" .. i, "warhead", 13)
		p.htrails[i] = self:_trail("HTrail" .. i, 3)
		p.booms[i] = self:_boom("Blast" .. i)
	end
end

function ArsenalDemo._step_scatter(self, t: number)
	local p = self.parts
	local H = self.H
	local a = Vector2.new(0.14, 0.62)
	local at = Vector2.new(0.52, 0.24)
	local lift = 0.24
	self:_puff_at(p.launch, 0.14, 0.7, H * 0.26, t - SCAT_FLY, 0.9)
	local s = (t - SCAT_FLY) / (SCAT_SPLIT - SCAT_FLY)
	if s > 0 and s < 1 then
		local x, y, h = self:_arc(a, at, lift, s)
		local r = AA.renders and AA.renders.scatter
		local mh = H * 0.34 * (1 + 0.2 * math.sin(math.pi * s))
		self:_show(p.missile, x, y, mh * (if r ~= nil then r.w / r.h else 0.45), mh)
		p.missile.Rotation = h + 90 - RENDER_TILT
	else
		p.missile.Visible = false
	end
	self:_trail_at(p.trail, function(q: number)
		local x, y = self:_arc(a, at, lift, q)
		return x, y
	end, SCAT_FLY, SCAT_SPLIT, t, H * 0.18, 1.0)
	-- the split: a flash where it opens
	local sk = (t - SCAT_SPLIT) / 0.3
	if sk >= 0 and sk < 1 then
		self:_show(p.pop_flash, at.X, at.Y, H * (0.4 + 0.4 * sk), H * (0.4 + 0.4 * sk), sk)
	else
		p.pop_flash.Visible = false
	end
	local c = p.city_at
	local left = ArsenalDemo.ENEMY_TROOPS
	local last_hit, last_loss = -1, 0
	for i, off in SCATTER do
		local tgt = Vector2.new(c.X + off.X * H / self.W * 1.6, c.Y + off.Y)
		local hit = SCAT_SPLIT + 0.32 + i * 0.07
		local hs = (t - SCAT_SPLIT) / (hit - SCAT_SPLIT)
		local head = p.heads[i]
		if hs > 0 and hs < 1 then
			local x, y, h = self:_arc(at, tgt, 0.05, hs)
			self:_show(head, x, y, H * 0.2, H * 0.2)
			head.Rotation = h
		else
			head.Visible = false
		end
		self:_trail_at(p.htrails[i], function(q: number)
			local x, y = self:_arc(at, tgt, 0.05, q)
			return x, y
		end, SCAT_SPLIT, hit, t, H * 0.1, 0.6)
		self:_boom_at(p.booms[i], tgt.X, tgt.Y, H * 0.2, t - hit, 0.85, t)
		self:_kick(t, hit, 3, 0.35)
		if t >= hit then
			left -= 3500
			last_hit, last_loss = hit, 3500
		end
	end
	self:_troops(left, last_loss, t, last_hit, c.X, 0.4)
	p.city.Visible = t < SCAT_SPLIT + 0.32 + 5 * 0.07 + 0.08
end

-- Reinforcements: three paratroopers drop in, each +2.0K, then the border advances.
local REIN_LAND = { 0.85, 1.05, 1.25 }
local REIN_FX = { 0.13, 0.25, 0.37 }
-- (one soldier of the squad's render)
local SOLDIER = { Vector2.new(0, 0), Vector2.new(150, 345) }
function ArsenalDemo._build_reinforce(self, _it: any)
	local p = self.parts
	local H, u = self.H, self.u
	self:_land(0.44, THEIRS_ALT)
	self:_nation(0.78, 0.82, 0.66)
	local fs = math.clamp(H * 0.13, 9 * u, 15 * u)
	p.mine_label =
		self:_text("Mine", fmt_k(ArsenalDemo.MY_TROOPS), fs * 0.95, Color3.fromRGB(255, 236, 200), 22, FONT_B)
	-- (low in the land: the card's sticker has the top left corner)
	self:_at(p.mine_label, 0.17, 0.5)
	p.gain = self:_text("Gain", "+2.0K", fs * 0.9, Color3.fromRGB(120, 255, 150), 23)
	p.gain.Visible = false
	p.men, p.chutes, p.dust = {}, {}, {}
	for i = 1, 3 do
		p.dust[i] = self:_fx("Dust" .. i, "smoke", 8, DUST)
		p.chutes[i] = self:_fx("Chute" .. i, "chute", 12)
		p.men[i] = self:_render("Soldier" .. i, "reinforce", H * 0.3, 11, SOLDIER)
	end
	-- arrows riding the border as it advances
	p.arrows = {}
	for i = 1, 3 do
		p.arrows[i] = self:_img("Arrow" .. i, AA.ui and AA.ui.reinforce or "", 12, WHITE)
	end
end

function ArsenalDemo._step_reinforce(self, t: number)
	local p = self.parts
	local H = self.H
	local landed = 0
	local last_land = -1
	for i, m in p.men do
		local land = REIN_LAND[i]
		local t0 = land - 0.7
		local k = (t - t0) / 0.7
		local fx = REIN_FX[i]
		local ground = 0.8
		local chute = p.chutes[i]
		if k > 0 and t < 2.2 then
			local y = lerp(-0.35, ground, math.min(1, k))
			local sway = if k < 1 then math.sin(t * 6 + i) * 8 else 0
			self:_show(m, fx, y, nil, nil, ramp(t, 1.8, 2.2))
			m.Rotation = sway * 0.6
			-- the canopy above, until it lands and folds
			local ck = (t - land) / 0.3
			if ck < 1 then
				local cw = H * 0.34 * (1 - 0.6 * clamp01(ck))
				self:_show(chute, fx, y - 0.3, cw, H * 0.34 * (1 - clamp01(ck)), clamp01(ck))
				chute.Rotation = sway
			else
				chute.Visible = false
			end
		else
			m.Visible = false
			chute.Visible = false
		end
		self:_puff_at(p.dust[i], fx, ground + 0.08, H * 0.3, t - land, 0.7)
		if t >= land then
			landed += 1
			last_land = land
		end
	end
	local mine = ArsenalDemo.MY_TROOPS + 2000 * landed
	local shown = math.floor(mine / 100)
	if shown ~= self._mine_shown then
		self._mine_shown = shown
		p.mine_label.Text = fmt_k(mine)
	end
	local gk = (t - last_land) / 0.6
	if last_land > 0 and gk >= 0 and gk <= 1 then
		p.gain.Visible = true
		fade(p.gain, gk * gk)
		-- (under the count, rising into it)
		self:_at(p.gain, 0.17, 0.66 - 0.08 * gk)
	else
		p.gain.Visible = false
	end
	-- then the border advances into the nation, which loses troops as it goes
	local push = ramp(t, 1.6, 3.4)
	local split = self:_advance(0.44, 0.6, push)
	for i, g in p.arrows do
		local on = t > 1.5 and t < 3.6
		if on then
			local a = 0.15 + 0.6 * (0.5 + 0.5 * math.sin(t * 9 - i))
			self:_show(g, split + 0.04, 0.3 + i * 0.16, H * 0.2, H * 0.2, a)
			g.Rotation = 90
		else
			g.Visible = false
		end
	end
	local loss = math.floor(5400 * push)
	self:_troops(ArsenalDemo.ENEMY_TROOPS - loss, nil)
	p.name.Position = UDim2.fromOffset((0.78 + 0.05 * push) * self.W, 0.2 * self.H)
	p.troops.Position = UDim2.fromOffset((0.78 + 0.05 * push) * self.W, p.troops.Position.Y.Offset)
end

-- Artillery: the battery fires a tracer into its range ring every second or so.
local SHELLS = {
	{ at = 0.4, tgt = Vector2.new(0.6, 0.52) },
	{ at = 1.3, tgt = Vector2.new(0.7, 0.78) },
	{ at = 2.2, tgt = Vector2.new(0.56, 0.7) },
	{ at = 3.1, tgt = Vector2.new(0.68, 0.6) },
}
local ART_AT = Vector2.new(0.3, 0.55)
function ArsenalDemo._build_artillery(self, _it: any)
	local p = self.parts
	local u = self.u
	self:_land(0.44, THEIRS)
	self:_nation(0.74, 0.86, 0.66)
	p.range = new("Frame", {
		Name = "Range",
		BackgroundTransparency = 1,
		AnchorPoint = Vector2.new(0.5, 0.5),
		ZIndex = 8,
	}, self.root)
	new("UICorner", { CornerRadius = UDim.new(0.5, 0) }, p.range)
	new("UIStroke", { Color = WHITE, Thickness = math.max(1, 1.2 * u), Transparency = 0.5 }, p.range)
	local rr = 0.36 * self.W
	self:_at(p.range, ART_AT.X, ART_AT.Y, 2 * rr, 2 * rr)
	p.battery = self:_plate("Battery", 0, true, dark(MINE, 0.3), self:_plate_d())
	self:_at(p.battery, ART_AT.X, ART_AT.Y)
	p.muzzle = self:_fx("Muzzle", "glow", 11, Color3.fromRGB(255, 220, 140))
	p.shells, p.booms, p.smoke = {}, {}, {}
	for i = 1, #SHELLS do
		p.shells[i] = self:_fx("Shell" .. i, "tracer", 13)
		p.booms[i] = self:_boom("Hit" .. i)
		p.smoke[i] = self:_fx("Smoke" .. i, "smoke", 10)
	end
end

function ArsenalDemo._step_artillery(self, t: number)
	local p = self.parts
	local H = self.H
	local a = Vector2.new(ART_AT.X, ART_AT.Y - 0.05)
	local left = ArsenalDemo.ENEMY_TROOPS
	local last_hit, last_loss, last_at = -1, 0, a
	local kick, muzzle = 0, -1
	for i, sh in ipairs(SHELLS) do
		local hit = sh.at + 0.38
		local s = (t - sh.at) / (hit - sh.at)
		local m = p.shells[i]
		if s > 0 and s < 1 then
			local x, y, h = self:_arc(a, sh.tgt, 0.14, s)
			self:_show(m, x, y, H * 0.3, H * 0.075)
			m.Rotation = h
		else
			m.Visible = false
		end
		self:_puff_at(p.smoke[i], a.X + 0.03, a.Y - 0.04, H * 0.2, t - sh.at, 0.8)
		self:_boom_at(p.booms[i], sh.tgt.X, sh.tgt.Y, H * 0.15, t - hit, 0.7, t)
		self:_kick(t, hit, 1.5, 0.25)
		if t >= hit then
			local loss = math.floor(left * 0.0288)
			left -= loss
			last_hit, last_loss, last_at = hit, loss, sh.tgt
		end
		local k = (t - sh.at) / 0.15
		if k >= 0 and k <= 1 then
			kick = 1 - k
			muzzle = k
		end
	end
	self:_troops(left, last_loss, t, last_hit, last_at.X, last_at.Y - 0.05)
	-- the battery's recoil and its muzzle flash on each shot
	p.battery.Rotation = -6 * kick
	if muzzle >= 0 then
		self:_show(p.muzzle, a.X + 0.04, a.Y - 0.04, H * 0.45, H * 0.45, muzzle)
	else
		p.muzzle.Visible = false
	end
end

-- Air Strike: a bomber takes off, crosses a marked spot and drops three bombs on it.
local AIR_GO, AIR_SPEED = 0.3, 0.62
local AIR_DROPS = { 0.72, 0.8, 0.88 }
local AIR_FALL = 0.32
local AIR_ALT = 0.2
local AIR_GROUND = 0.64
function ArsenalDemo._build_airfield(self, _it: any)
	local p = self.parts
	local H = self.H
	self:_land(0.4, THEIRS)
	self:_nation(0.78, 0.88, 0.7)
	p.airfield = self:_plate("Airfield", 1, true, dark(MINE, 0.3), self:_plate_d())
	self:_at(p.airfield, 0.12, 0.72)
	p.reticle = self:_fx("Reticle", "reticle", 12, RED)
	-- the bomber, nose right (its render faces left: mirrored), and its shadow on the ground
	local r = AA.renders and AA.renders.airfield
	p.jet = self:_render("Jet", "airfield", H * 0.24, 14)
	p.shadow = self:_render("Shadow", "airfield", H * 0.2, 11)
	for _, g in { p.jet, p.shadow } do
		if r ~= nil then
			g.ImageRectOffset = Vector2.new(r.w, 0)
			g.ImageRectSize = Vector2.new(-r.w, r.h)
		end
	end
	p.shadow.ImageColor3 = Color3.new(0, 0, 0)
	p.bombs, p.booms = {}, {}
	for i = 1, #AIR_DROPS do
		p.bombs[i] = self:_fx("Bomb" .. i, "bomb", 13)
		p.booms[i] = self:_boom("Blast" .. i)
	end
end

--- The bomber's x at `t` (scene fraction), and how high it is (0..1 of AIR_ALT).
local function air_x(t: number): (number, number)
	local x = 0.12 + (t - AIR_GO) * AIR_SPEED
	return x, ramp(t, AIR_GO, AIR_GO + 0.45)
end

function ArsenalDemo._step_airfield(self, t: number)
	local p = self.parts
	local H = self.H
	local x, up = air_x(t)
	local flying = t > AIR_GO and x < 1.3
	if flying then
		local alt = AIR_ALT * up
		local r = AA.renders and AA.renders.airfield
		local jh = H * 0.24 * (0.8 + 0.2 * up)
		self:_show(p.jet, x, AIR_GROUND - alt - 0.02, jh * (if r ~= nil then r.w / r.h else 2), jh)
		p.jet.Rotation = -8 * (1 - up) * up * 4
		self:_show(
			p.shadow,
			x + 0.03 * up,
			AIR_GROUND + 0.04,
			jh * 0.85 * (if r ~= nil then r.w / r.h else 2),
			jh * 0.85,
			0.55 + 0.2 * up
		)
	else
		p.jet.Visible = false
		p.shadow.Visible = false
	end
	-- the spot is marked while it comes
	local tgt_x = air_x(AIR_DROPS[2]) + AIR_SPEED * 0.6 * AIR_FALL
	if t > 0.1 and t < AIR_DROPS[3] + AIR_FALL then
		local pulse = 1 + 0.12 * math.sin(t * 12)
		self:_show(p.reticle, tgt_x, AIR_GROUND, H * 0.46 * pulse, H * 0.46 * pulse, 0.1)
		p.reticle.Rotation = -t * 50
	else
		p.reticle.Visible = false
	end
	local left = ArsenalDemo.ENEMY_TROOPS
	local last_hit, last_at = -1, tgt_x
	for i, drop in AIR_DROPS do
		local bx0 = air_x(drop)
		local k = (t - drop) / AIR_FALL
		local bomb = p.bombs[i]
		local bx = bx0 + AIR_SPEED * 0.6 * AIR_FALL * clamp01(k)
		if k >= 0 and k < 1 then
			local y = lerp(AIR_GROUND - AIR_ALT, AIR_GROUND, k * k)
			local d = H * 0.16 * (1 - 0.35 * k)
			self:_show(bomb, bx, y, d, d)
			bomb.Rotation = 20 + 60 * k
		else
			bomb.Visible = false
		end
		local hit = drop + AIR_FALL
		self:_boom_at(p.booms[i], bx, AIR_GROUND, H * 0.2, t - hit, 0.85, t)
		self:_kick(t, hit, 3, 0.35)
		if t >= hit then
			left -= 960
			last_hit, last_at = hit, bx
		end
	end
	self:_troops(
		left,
		if last_hit > 0 then ArsenalDemo.ENEMY_TROOPS - left else nil,
		t,
		last_hit,
		last_at,
		AIR_GROUND - 0.1
	)
end

-- Railgun: it charges, then a beam crosses the whole scene at once.
local RAIL_AT, RAIL_TGT = Vector2.new(0.11, 0.6), Vector2.new(0.9, 0.58)
local RAIL_FIRE = 1.25
function ArsenalDemo._build_railgun(self, _it: any)
	local p = self.parts
	self:_land(0.3, THEIRS)
	self:_nation(0.62, 0.66, 0.64)
	p.charge = self:_fx("Charge", "glow", 8, PURPLE)
	p.gun = self:_plate("Railgun", 2, true, dark(MINE, 0.3), self:_plate_d())
	self:_at(p.gun, RAIL_AT.X, RAIL_AT.Y)
	p.sparks = {}
	for i = 1, 4 do
		p.sparks[i] = self:_fx("Spark" .. i, "spark", 12, Color3.fromRGB(230, 210, 255))
	end
	p.glow_beam = self:_fx("BeamGlow", "beam", 13, PURPLE)
	p.beam = self:_fx("Beam", "beam", 14, Color3.fromRGB(240, 228, 255))
	for _, g in { p.glow_beam, p.beam } do
		g.ScaleType = Enum.ScaleType.Stretch
	end
	p.muzzle = self:_fx("Muzzle", "glow", 15, WHITE)
	p.boom = self:_boom("Hit", PURPLE)
	p.burst = {}
	for i = 1, 5 do
		p.burst[i] = self:_fx("Burst" .. i, "spark", 18, Color3.fromRGB(240, 220, 255))
	end
end

--- A beam from a to b (scene fractions), `thick` px.
function ArsenalDemo._beam_at(self, g: ImageLabel, a: Vector2, b: Vector2, thick: number, alpha: number)
	local x0, y0 = self:_px(a.X, a.Y)
	local x1, y1 = self:_px(b.X, b.Y)
	local len = math.sqrt((x1 - x0) ^ 2 + (y1 - y0) ^ 2)
	g.Visible = true
	-- (centred on its middle: Rotation turns it about its centre)
	g.Position = UDim2.fromOffset((x0 + x1) / 2, (y0 + y1) / 2)
	g.Size = UDim2.fromOffset(len, thick)
	g.Rotation = math.deg(math.atan2(y1 - y0, x1 - x0))
	g.ImageTransparency = alpha
end

function ArsenalDemo._step_railgun(self, t: number)
	local p = self.parts
	local H = self.H
	local a, b = RAIL_AT, RAIL_TGT
	-- charging: a glow grows on the gun, sparks are drawn in
	local ck = ramp(t, 0.2, RAIL_FIRE)
	if t < RAIL_FIRE + 0.1 and t > 0.15 then
		self:_show(p.charge, a.X, a.Y, H * (0.3 + 0.55 * ck), H * (0.3 + 0.55 * ck), 0.75 - 0.6 * ck)
	else
		p.charge.Visible = false
	end
	for i, g in p.sparks do
		local k = ((t * 1.6 + i / 4) % 1)
		if t > 0.2 and t < RAIL_FIRE then
			local ang = i * 1.7 + t
			local rad = 0.32 * (1 - k)
			self:_show(g, a.X + math.cos(ang) * rad * H / self.W, a.Y + math.sin(ang) * rad, H * 0.16, H * 0.16, 1 - k)
		else
			g.Visible = false
		end
	end
	p.gun.Position =
		UDim2.fromOffset(a.X * self.W + (if t < RAIL_FIRE then math.sin(t * 70) * ck * 1.5 * self.u else 0), a.Y * H)
	-- the beam: at once, from the gun to the far end, thinning and fading
	local bk = (t - RAIL_FIRE) / 0.55
	if bk >= 0 and bk < 1 then
		self:_beam_at(p.beam, a, b, H * (0.2 - 0.15 * bk), bk ^ 1.5)
		self:_beam_at(p.glow_beam, a, b, H * (0.55 - 0.3 * bk), 0.25 + 0.75 * bk)
	else
		p.beam.Visible = false
		p.glow_beam.Visible = false
	end
	local mk = (t - RAIL_FIRE) / 0.25
	if mk >= 0 and mk < 1 then
		self:_show(p.muzzle, a.X, a.Y, H * (0.5 + 0.3 * mk), H * (0.5 + 0.3 * mk), mk)
	else
		p.muzzle.Visible = false
	end
	self:_boom_at(p.boom, b.X, b.Y, H * 0.17, t - RAIL_FIRE, 0.8, t)
	self:_kick(t, RAIL_FIRE, 3.5, 0.4)
	for i, g in p.burst do
		local k = (t - RAIL_FIRE) / 0.45
		if k >= 0 and k < 1 then
			local ang = i / #p.burst * math.pi * 2 + 0.4
			local rad = 0.08 + 0.3 * (1 - (1 - k) ^ 2)
			self:_show(g, b.X + math.cos(ang) * rad * H / self.W, b.Y + math.sin(ang) * rad, H * 0.14, H * 0.14, k)
		else
			g.Visible = false
		end
	end
	local loss = 1920
	self:_troops(
		if t >= RAIL_FIRE then ArsenalDemo.ENEMY_TROOPS - loss else ArsenalDemo.ENEMY_TROOPS,
		loss,
		t,
		RAIL_FIRE,
		b.X - 0.05,
		b.Y - 0.08
	)
end

-- 2x Stars: a payout, and then the same payout doubled.
local STAMP_T = 1.3
function ArsenalDemo._build_stars2x(self, _it: any)
	local p = self.parts
	local H, u, M = self.H, self.u, self.M
	local fs = math.clamp(H * 0.22, 12 * u, 24 * u)
	if self:_map(nil) then
		-- the player's land after a match, dimmed under the payout
		p.ground = new("Frame", {
			Name = "Dim",
			BackgroundColor3 = Color3.fromRGB(24, 14, 2),
			BackgroundTransparency = 0.42,
			BorderSizePixel = 0,
			Position = UDim2.fromOffset(-M, -M),
			Size = UDim2.new(1, 2 * M, 1, 2 * M),
			ZIndex = 6,
		}, self.root)
	else
		p.ground = new("Frame", {
			Name = "Ground",
			BackgroundColor3 = WHITE,
			BorderSizePixel = 0,
			Position = UDim2.fromOffset(-M, -M),
			Size = UDim2.new(1, 2 * M, 1, 2 * M),
			ZIndex = 5,
		}, self.root)
		new("UIGradient", {
			Color = ColorSequence.new(Color3.fromRGB(104, 66, 12), Color3.fromRGB(36, 22, 4)),
			Rotation = 90,
		}, p.ground)
	end
	local star = (AA.ui and AA.ui.star) or ""
	p.halo = self:_fx("Halo", "glow", 8, GOLD)
	p.star = self:_img("Star", star, 9, GOLD)
	p.pay = self:_text("Pay", "+1,440", fs, Color3.fromRGB(255, 220, 110), 11)
	p.pay_scale = new("UIScale", {}, p.pay)
	p.label = self:_text("Label", "Match payout", fs * 0.45, WHITE, 11, FONT_B)
	p.stamp = self:_text("Stamp", "2X", fs * 1.25, Color3.fromRGB(255, 255, 255), 14)
	p.stamp_scale = new("UIScale", {}, p.stamp)
	p.stamp_ring = self:_fx("StampRing", "ring", 13, GOLD)
	p.twinkles, p.sparks = {}, {}
	for i = 1, 5 do
		p.twinkles[i] = self:_fx("Twinkle" .. i, "spark", 7, Color3.fromRGB(255, 230, 150))
	end
	for i = 1, 8 do
		p.sparks[i] = self:_img("Spark" .. i, star, 12, Color3.fromRGB(255, 225, 120))
	end
	self:_at(p.label, 0.5, 0.78)
end

local TWINKLE_AT = {
	Vector2.new(0.12, 0.2),
	Vector2.new(0.46, 0.14),
	Vector2.new(0.66, 0.82),
	Vector2.new(0.9, 0.62),
	Vector2.new(0.36, 0.86),
}
function ArsenalDemo._step_stars2x(self, t: number)
	local p = self.parts
	local H = self.H
	local sd = H * 0.42
	self:_show(p.star, 0.27, 0.45, sd, sd)
	p.star.Rotation = math.sin(t * 2) * 6
	local hp = 1 + 0.08 * math.sin(t * 3.2)
	self:_show(p.halo, 0.27, 0.45, sd * 2.2 * hp, sd * 2.2 * hp, 0.35)
	for i, g in p.twinkles do
		local k = ((t * 0.8 + i * 0.37) % 1)
		local v = math.sin(k * math.pi)
		local at = TWINKLE_AT[i]
		self:_show(g, at.X, at.Y, H * 0.16 * v, H * 0.16 * v, 1 - v)
		g.Rotation = k * 90
	end
	local count = ramp(t, STAMP_T + 0.15, STAMP_T + 0.75)
	local n = math.floor((1440 + 1440 * count) / 5 + 0.5) * 5
	local s = tostring(n)
	p.pay.Text = "+" .. (if #s > 3 then string.sub(s, 1, #s - 3) .. "," .. string.sub(s, -3) else s)
	self:_at(p.pay, 0.6, 0.45)
	fade(p.pay, 1 - ramp(t, 0.1, 0.4))
	-- (it swells as it counts)
	p.pay_scale.Scale = 1 + 0.15 * math.sin(math.pi * count)
	-- the stamp slams in
	local k = (t - STAMP_T) / 0.25
	p.stamp.Visible = k >= 0
	if k >= 0 then
		p.stamp_scale.Scale = if k < 1 then lerp(2.4, 1, 1 - (1 - k) ^ 3) else 1
		fade(p.stamp, ramp(t, self.loop - 0.4, self.loop))
		self:_at(p.stamp, 0.84, 0.3)
		p.stamp.Rotation = -12
	end
	self:_kick(t, STAMP_T + 0.2, 3, 0.3)
	local rk = (t - STAMP_T - 0.2) / 0.5
	if rk >= 0 and rk < 1 then
		local d = H * (0.3 + 0.9 * rk)
		self:_show(p.stamp_ring, 0.84, 0.3, d, d, rk)
	else
		p.stamp_ring.Visible = false
	end
	for i, sp in p.sparks do
		local a = i / #p.sparks * math.pi * 2
		local sk = (t - STAMP_T - 0.15) / 0.7
		if sk >= 0 and sk <= 1 then
			local r = 0.1 + 0.3 * (1 - (1 - sk) ^ 2)
			self:_show(sp, 0.84 + math.cos(a) * r * H / self.W * 1.4, 0.3 + math.sin(a) * r, H * 0.12, H * 0.12, sk)
			sp.Rotation = sk * 120
		else
			sp.Visible = false
		end
	end
end

-- Rapid Reload: two silos side by side; the one with Rapid Reload fires twice for the other's once.
-- (Right of the card's sticker, which takes the top left corner.)
local RELOAD_X, RELOAD_HIT = 0.3, 0.86
local RELOAD_FLY = 0.55
function ArsenalDemo._build_reload2x(self, _it: any)
	local p = self.parts
	self:_land(0.68, THEIRS)
	local H, u = self.H, self.u
	local d = math.clamp(H * 0.26, 14 * u, 30 * u)
	local fs = math.clamp(H * 0.1, 8 * u, 12 * u)
	p.rows = {}
	for i, row in { { y = 0.36, label = "Normal", period = 2.8 }, { y = 0.78, label = "Rapid", period = 1.4 } } do
		local silo = self:_plate("Silo" .. i, SILO_COL, false, dark(MINE, 0.3), d)
		self:_at(silo, RELOAD_X, row.y)
		local bar_bg = new("Frame", {
			Name = "Bar" .. i,
			BackgroundColor3 = INK,
			BackgroundTransparency = 0.35,
			BorderSizePixel = 0,
			AnchorPoint = Vector2.new(0, 0.5),
			Position = UDim2.fromOffset((RELOAD_X + 0.08) * self.W, row.y * H),
			Size = UDim2.fromOffset(0.24 * self.W, math.max(4, H * 0.1)),
			ZIndex = 9,
		}, self.root)
		new("UICorner", { CornerRadius = UDim.new(0.5, 0) }, bar_bg)
		local fill = new("Frame", {
			Name = "Fill",
			BackgroundColor3 = if i == 2 then Color3.fromRGB(255, 120, 200) else Color3.fromRGB(200, 200, 210),
			BorderSizePixel = 0,
			Size = UDim2.fromScale(0, 1),
			ZIndex = 10,
		}, bar_bg)
		new("UICorner", { CornerRadius = UDim.new(0.5, 0) }, fill)
		local label =
			self:_text("Label" .. i, row.label, fs, if i == 2 then Color3.fromRGB(255, 170, 225) else WHITE, 11, FONT_B)
		self:_at(label, RELOAD_X + 0.2, row.y - 0.15)
		p.rows[i] = {
			y = row.y,
			period = row.period,
			fill = fill,
			shot = self:_fx("Shot" .. i, "warhead", 13),
			trail = self:_trail("Trail" .. i, 4),
			puff = self:_fx("Puff" .. i, "smoke", 8),
			boom = self:_boom("Hit" .. i),
		}
	end
end

function ArsenalDemo._step_reload2x(self, t: number)
	local p = self.parts
	local H = self.H
	for _, r in p.rows do
		-- (the bars start part full: a shot leaves at period - LEAD, and the loop is a whole number of
		-- both periods, so no shot is cut off by the loop's end)
		local into = (t + 0.6) % r.period
		r.fill.Size = UDim2.fromScale(into / r.period, 1)
		local fired = t + 0.6 >= r.period
		local a, b = Vector2.new(RELOAD_X, r.y), Vector2.new(RELOAD_HIT, r.y)
		local fs = into / RELOAD_FLY
		if fired and fs < 1 then
			local x, y, h = self:_arc(a, b, 0.05, fs)
			self:_show(r.shot, x, y, H * 0.17, H * 0.17)
			r.shot.Rotation = h
		else
			r.shot.Visible = false
		end
		local t0 = t - into
		self:_trail_at(r.trail, function(q: number)
			local x, y = self:_arc(a, b, 0.05, q)
			return x, y
		end, t0, t0 + RELOAD_FLY, if fired then t else -1, H * 0.1, 0.5)
		self:_puff_at(r.puff, RELOAD_X, r.y, H * 0.22, if fired then into else -1, 0.6)
		self:_boom_at(r.boom, RELOAD_HIT, r.y, H * 0.13, if fired then into - RELOAD_FLY else -1, 0.6, t)
		if fired then
			self:_kick(into, RELOAD_FLY, 1.5, 0.25)
		end
	end
end

-- ---------------------------------------------------------------------------------------------
-- (round 5, agent N) the new units: Paratroopers, EMP, Orbital Laser, Fortress, Commandos, Eraser
-- ---------------------------------------------------------------------------------------------

local EMP_COLOR = Color3.fromRGB(110, 220, 255)
local ORB_COLOR = Color3.fromRGB(255, 150, 60)
local ORB_CORE = Color3.fromRGB(255, 246, 222)
local PARA_COLOR = Color3.fromRGB(120, 255, 150)
local BLANK = Color3.fromRGB(226, 230, 236)
--- the arrow glyph (Reinforcements' own: 90 degrees = pointing right)
local function arrow_id(): string
	return (AA.ui and AA.ui.reinforce) or ""
end

--- A round patch of ground (a Frame circle), hidden; `stroke`: its rim.
function ArsenalDemo._disc(self, name: string, color: Color3, z: number, stroke: Color3?): Frame
	local f = new("Frame", {
		Name = name,
		BackgroundColor3 = color,
		BorderSizePixel = 0,
		AnchorPoint = Vector2.new(0.5, 0.5),
		Visible = false,
		ZIndex = z,
	}, self.root)
	new("UICorner", { CornerRadius = UDim.new(0.5, 0) }, f)
	if stroke ~= nil then
		new("UIStroke", { Color = stroke, Thickness = math.max(1, 1.6 * self.u), Transparency = 0.1 }, f)
	end
	return f
end

--- It at (fx, fy), `d` px across, `a` transparent (its rim fades with it).
function ArsenalDemo._disc_at(self, f: Frame, fx: number, fy: number, d: number, a: number)
	f.Visible = d > 0.5 and a < 1
	self:_at(f, fx, fy, d, d)
	f.BackgroundTransparency = a
	local st = f:FindFirstChildOfClass("UIStroke")
	if st ~= nil then
		st.Transparency = math.max(0.1, a)
	end
end

--- The count over the player's land (Reinforcements' "Mine"): `n` troops.
function ArsenalDemo._mine_count(self, n: number)
	local shown = math.floor(n / 100)
	if shown ~= self._mine_shown then
		self._mine_shown = shown
		self.parts.mine_label.Text = fmt_k(n)
	end
end

-- Paratroopers: a plane crosses over the nation and drops a squad deep behind its border; the
-- player's troops at home pay for them (a quarter), and where they land becomes the player's.
local PARA_GO, PARA_CROSS = 0.35, 1.7
local PARA_FX = { 0.6, 0.68, 0.76 }
local PARA_GROUND = { 0.62, 0.72, 0.64 }
local PARA_FALL = 0.7
local PARA_AT = Vector2.new(0.68, 0.66)
local PARA_ALT = 0.15
local function para_x(t: number): number
	return lerp(-0.15, 1.2, (t - PARA_GO) / PARA_CROSS)
end
local function para_jump(i: number): number
	return PARA_GO + PARA_CROSS * (PARA_FX[i] + 0.15) / 1.35
end
function ArsenalDemo._build_paratroopers(self, _it: any)
	local p = self.parts
	local H, u = self.H, self.u
	self:_land(0.36, THEIRS)
	self:_nation(0.72, 0.9, 0.82)
	local fs = math.clamp(H * 0.13, 9 * u, 15 * u)
	p.mine_label =
		self:_text("Mine", fmt_k(ArsenalDemo.MY_TROOPS), fs * 0.95, Color3.fromRGB(255, 236, 200), 22, FONT_B)
	self:_at(p.mine_label, 0.17, 0.5)
	p.cost = self:_text("Cost", "", fs * 0.9, Color3.fromRGB(255, 120, 120), 23)
	p.cost.Visible = false
	p.pocket = self:_disc("Pocket", MINE, 7, dark(MINE, 0.38))
	p.pocket_ring = self:_fx("PocketRing", "ring", 17, PARA_COLOR)
	local r = AA.renders and AA.renders.airfield
	p.plane = self:_render("Plane", "airfield", H * 0.2, 15)
	if r ~= nil then
		p.plane.ImageRectOffset = Vector2.new(r.w, 0)
		p.plane.ImageRectSize = Vector2.new(-r.w, r.h)
	end
	p.men, p.chutes, p.dust = {}, {}, {}
	for i = 1, #PARA_FX do
		p.dust[i] = self:_fx("Dust" .. i, "smoke", 8, DUST)
		p.chutes[i] = self:_fx("Chute" .. i, "chute", 13)
		p.men[i] = self:_render("Soldier" .. i, "reinforce", H * 0.24, 12, SOLDIER)
	end
	p.arrows = {}
	for i = 1, 4 do
		p.arrows[i] = self:_img("Arrow" .. i, arrow_id(), 12, WHITE)
	end
end

function ArsenalDemo._step_paratroopers(self, t: number)
	local p = self.parts
	local H = self.H
	-- the plane, high over everything
	local px = para_x(t)
	if t > PARA_GO and px < 1.25 then
		local r = AA.renders and AA.renders.airfield
		local jh = H * 0.2
		self:_show(p.plane, px, PARA_ALT, jh * (if r ~= nil then r.w / r.h else 2), jh)
		p.plane.Rotation = 0
	else
		p.plane.Visible = false
	end
	-- a quarter of the troops at home jump
	local first = para_jump(1)
	local cost = math.floor(ArsenalDemo.MY_TROOPS * 0.25)
	self:_mine_count(if t >= first then ArsenalDemo.MY_TROOPS - cost else ArsenalDemo.MY_TROOPS)
	local ck = (t - first) / 0.9
	if ck >= 0 and ck <= 1 then
		p.cost.Visible = true
		p.cost.Text = "-" .. fmt_k(cost)
		fade(p.cost, ck * ck)
		self:_at(p.cost, 0.17, 0.62 + 0.06 * ck)
	else
		p.cost.Visible = false
	end
	local last_land = -1
	for i, m in p.men do
		local jump = para_jump(i)
		local land = jump + PARA_FALL
		local fx, ground = PARA_FX[i], PARA_GROUND[i]
		local k = (t - jump) / PARA_FALL
		local chute = p.chutes[i]
		if k > 0 then
			local y = lerp(PARA_ALT + 0.06, ground, math.min(1, k))
			local sway = if k < 1 then math.sin(t * 6 + i) * 8 else 0
			self:_show(m, fx, y, nil, nil, ramp(t, self.loop - 0.5, self.loop))
			m.Rotation = sway * 0.6
			local fk = (t - land) / 0.3
			if fk < 1 then
				local cw = H * 0.3 * math.min(1, k * 3) * (1 - 0.6 * clamp01(fk))
				self:_show(chute, fx, y - 0.26, cw, H * 0.3 * math.min(1, k * 3) * (1 - clamp01(fk)), clamp01(fk))
				chute.Rotation = sway
			else
				chute.Visible = false
			end
		else
			m.Visible = false
			chute.Visible = false
		end
		self:_puff_at(p.dust[i], fx, ground + 0.08, H * 0.26, t - land, 0.7)
		if t >= land then
			last_land = land
		end
	end
	-- where they land is the player's: a pocket that pushes out
	local landed_t = para_jump(1) + PARA_FALL
	local grow = ramp(t, landed_t, landed_t + 0.5)
	local push = ramp(t, landed_t + 0.5, self.loop - 0.4)
	local d = H * (0.62 * grow + 0.3 * push)
	self:_disc_at(p.pocket, PARA_AT.X, PARA_AT.Y, d, 0)
	local rk = (t - landed_t) / 0.6
	if rk >= 0 and rk < 1 then
		local rd = H * (0.3 + 0.9 * rk)
		self:_show(p.pocket_ring, PARA_AT.X, PARA_AT.Y, rd, rd, rk)
	else
		p.pocket_ring.Visible = false
	end
	for i, g in p.arrows do
		local on = push > 0 and t < self.loop - 0.3
		if on then
			local ang = (i - 1) * math.pi / 2 + math.pi / 4
			local rad = (d / 2 + H * 0.06) / H
			local a = 0.2 + 0.5 * (0.5 + 0.5 * math.sin(t * 9 - i))
			self:_show(g, PARA_AT.X + math.cos(ang) * rad * H / self.W, PARA_AT.Y + math.sin(ang) * rad, H * 0.14, H * 0.14, a)
			g.Rotation = math.deg(ang) + 90
		else
			g.Visible = false
		end
	end
	local loss = math.floor(7200 * (0.4 * grow + 0.6 * push))
	self:_troops(ArsenalDemo.ENEMY_TROOPS - loss, if last_land > 0 then loss else nil, t, landed_t, PARA_AT.X, 0.45)
end

-- EMP: a missile from the silo bursts over the nation's buildings: a blue flash and rings, and every
-- building under it but the city goes dark (switched off), then lights up again before the loop ends.
local EMP_FLY, EMP_HIT, EMP_BACK = 0.3, 1.3, 3.5
local EMP_AT = Vector2.new(0.72, 0.56)
local EMP_PLATES = {
	{ col = 2, at = Vector2.new(0.84, 0.4) },
	{ col = 4, at = Vector2.new(0.86, 0.76) },
	{ col = 3, at = Vector2.new(0.58, 0.42) },
	{ col = SILO_COL, at = Vector2.new(0.56, 0.8) },
}
function ArsenalDemo._build_emp(self, _it: any)
	local p = self.parts
	local H, u = self.H, self.u
	self:_land(0.4, THEIRS)
	self:_nation(0.7, 0.68, 0.66)
	p.silo = self:_plate("Silo", SILO_COL, false, dark(MINE, 0.3), self:_plate_d())
	self:_at(p.silo, 0.14, 0.7)
	p.launch = self:_fx("Launch", "smoke", 8)
	p.trail = self:_trail("Trail", 8, Color3.fromRGB(200, 236, 255))
	p.missile = self:_render("Missile", "scatter", H * 0.3, 13)
	p.flash = self:_fx("Flash", "glow", 15, EMP_COLOR)
	p.rings = {}
	for i = 1, 3 do
		p.rings[i] = self:_fx("Ring" .. i, "ring", 17, EMP_COLOR)
	end
	-- the buildings (an EMP leaves cities alone: Sim._emp_burst)
	p.plates = {}
	for i, pl in EMP_PLATES do
		local g = self:_plate("Building" .. i, pl.col, false, dark(p.theirs_col, 0.3), self:_plate_d())
		self:_at(g, pl.at.X, pl.at.Y)
		table.insert(p.plates, g)
	end
	p.lit = {}
	for i, g in p.plates do
		p.lit[i] = { rim = g.ImageColor3, fill = (g :: any).Fill.ImageColor3 }
	end
	p.zaps, p.pops = {}, {}
	for i = 1, #p.plates do
		p.zaps[i] = self:_fx("Zap" .. i, "spark", 12, EMP_COLOR)
		p.pops[i] = self:_fx("On" .. i, "glow", 11, Color3.fromRGB(255, 240, 170))
	end
	local fs = math.clamp(H * 0.11, 8 * u, 13 * u)
	p.off = self:_text("Off", "Offline", fs, EMP_COLOR, 22, FONT_B)
	p.off.Visible = false
end

function ArsenalDemo._step_emp(self, t: number)
	local p = self.parts
	local H = self.H
	local a, b = Vector2.new(0.14, 0.62), EMP_AT
	local lift = 0.36
	self:_puff_at(p.launch, 0.14, 0.7, H * 0.26, t - EMP_FLY, 0.9)
	local s = (t - EMP_FLY) / (EMP_HIT - EMP_FLY)
	if s > 0 and s < 1 then
		local x, y, h = self:_arc(a, b, lift, s)
		local r = AA.renders and AA.renders.scatter
		local mh = H * 0.3 * (1 + 0.2 * math.sin(math.pi * s))
		self:_show(p.missile, x, y, mh * (if r ~= nil then r.w / r.h else 0.45), mh)
		p.missile.Rotation = h + 90 - RENDER_TILT
	else
		p.missile.Visible = false
	end
	self:_trail_at(p.trail, function(q: number)
		local x, y = self:_arc(a, b, lift, q)
		return x, y
	end, EMP_FLY, EMP_HIT, t, H * 0.16, 0.9)
	local since = t - EMP_HIT
	local fk = since / 0.4
	if fk >= 0 and fk < 1 then
		self:_show(p.flash, b.X, b.Y, H * (0.8 + 1.4 * fk), H * (0.8 + 1.4 * fk), 0.05 + 0.95 * fk)
	else
		p.flash.Visible = false
	end
	for i, g in p.rings do
		local rk = (since - (i - 1) * 0.16) / 0.7
		if rk >= 0 and rk < 1 then
			local d = H * (0.3 + 1.5 * (1 - (1 - rk) ^ 2))
			self:_show(g, b.X, b.Y, d, d, 0.05 + 0.95 * rk)
		else
			g.Visible = false
		end
	end
	self:_kick(t, EMP_HIT, 3, 0.4)
	-- the buildings: dark from the burst until they come back
	local off = since >= 0.1 and t < EMP_BACK
	for i, g in p.plates do
		local lit = p.lit[i]
		local fill = (g :: any).Fill
		local glyph = (g :: any).Glyph
		if off then
			g.ImageColor3 = Color3.fromRGB(34, 38, 46)
			fill.ImageColor3 = Color3.fromRGB(70, 76, 88)
			glyph.ImageTransparency = 0.72
		else
			g.ImageColor3 = lit.rim
			fill.ImageColor3 = lit.fill
			glyph.ImageTransparency = 0
		end
		-- a spark crackling over each now and then
		local zap = p.zaps[i]
		local zk = ((t * 1.7 + i * 0.29) % 1) / 0.35
		if off and zk < 1 then
			local at = g.Position
			zap.Visible = true
			zap.Position = UDim2.fromOffset(at.X.Offset + H * 0.05 * math.sin(i * 3.1), at.Y.Offset - H * 0.06)
			zap.Size = UDim2.fromOffset(H * 0.16, H * 0.16)
			zap.ImageTransparency = zk
			zap.Rotation = i * 40 + t * 120
		else
			zap.Visible = false
		end
		local pk = (t - EMP_BACK - i * 0.06) / 0.4
		if pk >= 0 and pk < 1 then
			local at = g.Position
			p.pops[i].Visible = true
			p.pops[i].Position = at
			p.pops[i].Size = UDim2.fromOffset(H * (0.25 + 0.3 * pk), H * (0.25 + 0.3 * pk))
			p.pops[i].ImageTransparency = 0.2 + 0.8 * pk
		else
			p.pops[i].Visible = false
		end
	end
	if off then
		p.off.Visible = true
		fade(p.off, ramp(t, EMP_BACK - 0.3, EMP_BACK) * 0.9 + (1 - ramp(t, EMP_HIT + 0.1, EMP_HIT + 0.35)) * 0.9)
		self:_at(p.off, b.X, 0.9)
	else
		p.off.Visible = false
	end
	self:_troops(ArsenalDemo.ENEMY_TROOPS, nil)
end

-- Orbital Laser: a reticle locks onto a spot from space, a thin aiming line, then a beam straight
-- down burns a circle of the nation's land away: fire, a shockwave, the scorch it leaves.
local ORB_LOCK, ORB_FIRE, ORB_BEAM = 0.25, 1.45, 0.85
local ORB_AT = Vector2.new(0.68, 0.62)
function ArsenalDemo._build_orbital(self, _it: any)
	local p = self.parts
	local H = self.H
	self:_land(0.38, THEIRS)
	self:_nation(0.72, ORB_AT.X, ORB_AT.Y)
	p.burn = self:_disc("Burn", SCORCH, 7, Color3.fromRGB(255, 120, 50))
	p.reticle = self:_fx("Reticle", "reticle", 12, RED)
	p.aim = self:_fx("Aim", "beam", 13, RED)
	p.glow_beam = self:_fx("BeamGlow", "beam", 14, ORB_COLOR)
	p.beam = self:_fx("Beam", "beam", 15, ORB_CORE)
	for _, g in { p.aim, p.glow_beam, p.beam } do
		g.ScaleType = Enum.ScaleType.Stretch
	end
	p.spot = self:_fx("Spot", "glow", 16, ORB_CORE)
	p.boom = self:_boom("Hit", ORB_COLOR)
	p.wave = self:_fx("Wave", "ring", 18, ORB_COLOR)
	p.embers = {}
	for i = 1, 6 do
		p.embers[i] = self:_fx("Ember" .. i, "spark", 18, Color3.fromRGB(255, 190, 110))
	end
	p.smoke = { self:_fx("Smoke1", "smoke", 10), self:_fx("Smoke2", "smoke", 10) }
end

function ArsenalDemo._step_orbital(self, t: number)
	local p = self.parts
	local H = self.H
	local b = ORB_AT
	local top = Vector2.new(b.X, -0.2)
	-- the lock: a reticle closing in
	if t > ORB_LOCK and t < ORB_FIRE + 0.1 then
		local k = ramp(t, ORB_LOCK, ORB_FIRE - 0.15)
		local d = H * (0.95 - 0.5 * k) * (1 + 0.05 * math.sin(t * 16))
		self:_show(p.reticle, b.X, b.Y, d, d, 0.1 + 0.2 * (1 - k))
		p.reticle.Rotation = t * 90
	else
		p.reticle.Visible = false
	end
	-- the aiming line from space, flickering
	if t > ORB_FIRE - 0.5 and t < ORB_FIRE then
		self:_beam_at(p.aim, top, b, H * 0.035, 0.35 + 0.3 * (0.5 + 0.5 * math.sin(t * 60)))
	else
		p.aim.Visible = false
	end
	-- the beam
	local bk = (t - ORB_FIRE) / ORB_BEAM
	if bk >= 0 and bk < 1 then
		local swell = math.sin(math.pi * math.min(1, bk * 1.4))
		local pulse = 1 + 0.12 * math.sin(t * 50)
		self:_beam_at(p.beam, top, b, H * (0.04 + 0.1 * swell) * pulse, bk ^ 3)
		self:_beam_at(p.glow_beam, top, b, H * (0.1 + 0.26 * swell) * pulse, 0.2 + 0.8 * bk ^ 2)
		self:_show(p.spot, b.X, b.Y, H * (0.35 + 0.4 * swell), H * (0.35 + 0.4 * swell), 0.1 + 0.9 * bk ^ 2)
		self:_kick(t, ORB_FIRE + bk * ORB_BEAM - 0.01, 2.2, 0.05)
	else
		p.beam.Visible = false
		p.glow_beam.Visible = false
		p.spot.Visible = false
	end
	local since = t - ORB_FIRE
	self:_boom_at(p.boom, b.X, b.Y, H * 0.3, since - 0.15, 1.0, t)
	self:_kick(t, ORB_FIRE + 0.15, 5, 0.6)
	local wk = (since - 0.15) / 0.7
	if wk >= 0 and wk < 1 then
		local d = H * (0.3 + 1.8 * (1 - (1 - wk) ^ 2))
		self:_show(p.wave, b.X, b.Y, d, d, 0.05 + 0.95 * wk)
	else
		p.wave.Visible = false
	end
	-- the burnt circle it leaves, glowing at its rim, gone at the loop's end
	local grow = ramp(t, ORB_FIRE + 0.05, ORB_FIRE + 0.5)
	self:_disc_at(p.burn, b.X, b.Y, H * 0.66 * grow, 0.08 + 0.92 * ramp(t, self.loop - 0.4, self.loop))
	for i, g in p.embers do
		local k = (since - 0.1 - i * 0.03) / 0.6
		if k >= 0 and k < 1 then
			local ang = i / #p.embers * math.pi * 2 + 0.3
			local rad = 0.06 + 0.32 * (1 - (1 - k) ^ 2)
			self:_show(g, b.X + math.cos(ang) * rad * H / self.W, b.Y + math.sin(ang) * rad - 0.1 * k, H * 0.12, H * 0.12, k)
		else
			g.Visible = false
		end
	end
	for i, g in p.smoke do
		self:_puff_at(g, b.X + (i - 1.5) * 0.06, b.Y - 0.04, H * 0.36, since - 0.5 - i * 0.25, 1.4)
	end
	local loss = 9600
	self:_troops(
		if since >= 0.15 then ArsenalDemo.ENEMY_TROOPS - loss else ArsenalDemo.ENEMY_TROOPS,
		loss,
		t,
		ORB_FIRE + 0.15,
		b.X,
		0.42
	)
	p.city.Visible = since < 0.2
end

-- Fortress: a stronghold near the border with a wide ring; the nation's attacks break on its walls,
-- each wave losing troops, and the border holds.
local FORT_AT = Vector2.new(0.24, 0.6)
local FORT_SPLIT = 0.46
local FORT_WAVES = { 0.35, 1.55, 2.75 }
local FORT_RUN = 0.6
local FORT_ROWS = { 0.34, 0.54, 0.74 }
function ArsenalDemo._build_fortress(self, _it: any)
	local p = self.parts
	local u = self.u
	self:_land(FORT_SPLIT, THEIRS_ALT)
	self:_nation(0.78, 0.88, 0.74)
	p.range = new("Frame", {
		Name = "Range",
		BackgroundColor3 = GOLD,
		BackgroundTransparency = 0.9,
		AnchorPoint = Vector2.new(0.5, 0.5),
		ZIndex = 8,
	}, self.root)
	new("UICorner", { CornerRadius = UDim.new(0.5, 0) }, p.range)
	new("UIStroke", { Color = GOLD, Thickness = math.max(1, 1.4 * u), Transparency = 0.35 }, p.range)
	local rr = 0.3 * self.W
	self:_at(p.range, FORT_AT.X, FORT_AT.Y, 2 * rr, 2 * rr)
	-- the stronghold: the defense post's shape, half again as big, a gold rim
	p.fort = self:_plate("Fortress", 3, false, dark(MINE, 0.3), self:_plate_d() * 1.5)
	p.fort.ImageColor3 = Color3.fromRGB(150, 112, 30)
	self:_at(p.fort, FORT_AT.X, FORT_AT.Y)
	p.wall = new("Frame", {
		Name = "Wall",
		BackgroundColor3 = GOLD,
		BackgroundTransparency = 1,
		BorderSizePixel = 0,
		AnchorPoint = Vector2.new(0.5, 0.5),
		ZIndex = 9,
	}, self.root)
	p.pulse = self:_fx("Pulse", "ring", 10, GOLD)
	p.waves = {}
	for w = 1, #FORT_WAVES do
		local wave = { arrows = {}, sparks = {}, booms = {} }
		for i = 1, #FORT_ROWS do
			wave.arrows[i] = self:_img("Attack" .. w .. "_" .. i, arrow_id(), 12, Color3.fromRGB(255, 110, 100))
			wave.sparks[i] = self:_fx("Spark" .. w .. "_" .. i, "spark", 14, Color3.fromRGB(255, 230, 150))
		end
		wave.boom = self:_boom("Break" .. w)
		p.waves[w] = wave
	end
end

function ArsenalDemo._step_fortress(self, t: number)
	local p = self.parts
	local H = self.H
	local left = ArsenalDemo.ENEMY_TROOPS
	local last_hit, last_loss = -1, 0
	local hit_any = -1
	for w, start in FORT_WAVES do
		local wave = p.waves[w]
		local hit = start + FORT_RUN
		for i, g in wave.arrows do
			local k = (t - start) / FORT_RUN
			if k >= 0 and k < 1 then
				local x = lerp(0.74, FORT_SPLIT + 0.04, k * k)
				self:_show(g, x, FORT_ROWS[i], H * 0.18, H * 0.18, 0.1 + 0.3 * k)
				g.Rotation = -90
			else
				g.Visible = false
			end
			local sk = (t - hit - i * 0.04) / 0.35
			if sk >= 0 and sk < 1 then
				self:_show(wave.sparks[i], FORT_SPLIT + 0.02, FORT_ROWS[i], H * (0.16 + 0.12 * sk), H * (0.16 + 0.12 * sk), sk)
				wave.sparks[i].Rotation = sk * 90 + i * 30
			else
				wave.sparks[i].Visible = false
			end
		end
		self:_boom_at(wave.boom, FORT_SPLIT + 0.03, FORT_ROWS[2], H * 0.13, t - hit, 0.6, t)
		self:_kick(t, hit, 1.8, 0.3)
		if t >= hit then
			left -= 3100
			last_hit, last_loss = hit, 3100
			hit_any = hit
		end
	end
	-- the wall along the border lights up as each wave breaks
	local wk = if hit_any > 0 then (t - hit_any) / 0.5 else 1
	if wk >= 0 and wk < 1 then
		self:_at(p.wall, FORT_SPLIT, 0.5, math.max(3, H * 0.05), H * 1.2)
		p.wall.BackgroundTransparency = 0.2 + 0.8 * wk
		self:_show(p.pulse, FORT_AT.X, FORT_AT.Y, H * (0.4 + 0.8 * wk), H * (0.4 + 0.8 * wk), 0.2 + 0.8 * wk)
	else
		p.wall.BackgroundTransparency = 1
		p.pulse.Visible = false
	end
	self:_troops(left, last_loss, t, last_hit, FORT_SPLIT + 0.12, 0.5)
end

-- Commandos: an elite attack: the border sweeps into the nation twice as fast as a normal one, the
-- squad at its front, gold arrows, the nation losing troops all the way.
local COM_FROM, COM_TO = 0.34, 0.68
local COM_ROWS = { 0.4, 0.58, 0.76 }
function ArsenalDemo._build_commandos(self, _it: any)
	local p = self.parts
	local H, u = self.H, self.u
	self:_land(COM_FROM, THEIRS_ALT)
	self:_nation(0.8, 0.9, 0.7)
	local fs = math.clamp(H * 0.13, 9 * u, 15 * u)
	p.mine_label =
		self:_text("Mine", fmt_k(ArsenalDemo.MY_TROOPS), fs * 0.95, Color3.fromRGB(255, 236, 200), 22, FONT_B)
	self:_at(p.mine_label, 0.16, 0.5)
	p.badge = self:_text("Badge", "x2", fs * 1.2, GOLD, 22)
	p.badge_scale = new("UIScale", {}, p.badge)
	p.front = self:_fx("Front", "glow", 9, GOLD)
	p.front.ScaleType = Enum.ScaleType.Stretch
	p.men, p.arrows, p.dust = {}, {}, {}
	for i = 1, #COM_ROWS do
		p.men[i] = self:_render("Soldier" .. i, "reinforce", H * 0.22, 12, SOLDIER)
		p.arrows[i] = self:_img("Arrow" .. i, arrow_id(), 13, GOLD)
		p.dust[i] = self:_fx("Dust" .. i, "smoke", 8, DUST)
	end
end

function ArsenalDemo._step_commandos(self, t: number)
	local p = self.parts
	local H = self.H
	local push = ramp(t, 0.7, 3.0)
	local split = self:_advance(COM_FROM, COM_TO, push)
	local moving = t > 0.6 and t < 3.3
	-- the squad, just behind the front, marching
	for i, m in p.men do
		local bob = if moving then math.abs(math.sin(t * 10 + i)) * 0.025 else 0
		self:_show(m, split - 0.05 - (i % 2) * 0.03, COM_ROWS[i] - bob, nil, nil, ramp(t, self.loop - 0.4, self.loop))
		m.Rotation = if moving then math.sin(t * 10 + i) * 4 else 0
		if moving then
			self:_puff_at(p.dust[i], split - 0.08, COM_ROWS[i] + 0.08, H * 0.18, ((t * 2 + i * 0.33) % 1) * 0.5, 0.5)
		else
			p.dust[i].Visible = false
		end
	end
	for i, g in p.arrows do
		if moving then
			local a = 0.1 + 0.5 * (0.5 + 0.5 * math.sin(t * 12 - i))
			self:_show(g, split + 0.05, COM_ROWS[i] - 0.06, H * 0.18, H * 0.18, a)
			g.Rotation = 90
		else
			g.Visible = false
		end
	end
	if moving then
		self:_show(p.front, split, 0.5, H * 0.18, H * 1.3, 0.45 + 0.2 * math.sin(t * 8))
	else
		p.front.Visible = false
	end
	-- the badge slams in as they go
	local k = (t - 0.55) / 0.25
	p.badge.Visible = k >= 0
	if k >= 0 then
		p.badge_scale.Scale = if k < 1 then lerp(2.2, 1, 1 - (1 - k) ^ 3) else 1
		fade(p.badge, ramp(t, self.loop - 0.4, self.loop))
		self:_at(p.badge, 0.16, 0.3)
		p.badge.Rotation = -10
	end
	self:_kick(t, 0.75, 2.5, 0.3)
	self:_mine_count(ArsenalDemo.MY_TROOPS - math.floor(2400 * push))
	local loss = math.floor(14400 * push)
	self:_troops(ArsenalDemo.ENEMY_TROOPS - loss, nil)
	local nx = 0.8 + 0.06 * push
	p.name.Position = UDim2.fromOffset(nx * self.W, 0.2 * self.H)
	p.troops.Position = UDim2.fromOffset(nx * self.W, p.troops.Position.Y.Offset)
end

-- The Eraser: a heavy missile from the silo; the land it hits turns blank (nobody's), the city with
-- it, the nation's troops cut, and the ground clean: no fallout.
local ERASE_FLY, ERASE_HIT = 0.35, 1.55
local ERASE_AT = Vector2.new(0.7, 0.6)
function ArsenalDemo._build_eraser(self, _it: any)
	local p = self.parts
	local H = self.H
	self:_land(0.36, THEIRS)
	self:_nation(0.72, ERASE_AT.X, ERASE_AT.Y)
	p.silo = self:_plate("Silo", SILO_COL, false, dark(MINE, 0.3), self:_plate_d())
	self:_at(p.silo, 0.14, 0.7)
	p.launch = { self:_fx("Launch1", "smoke", 8), self:_fx("Launch2", "smoke", 8) }
	p.reticle = self:_fx("Reticle", "reticle", 12, WHITE)
	p.trail = self:_trail("Trail", 10)
	p.missile = self:_render("Missile", "mega", H * 0.4, 13)
	p.blank = self:_disc("Blank", BLANK, 8, Color3.fromRGB(150, 156, 168))
	p.flash = self:_fx("Flash", "glow", 15, WHITE)
	p.inward = self:_fx("Inward", "ring", 17, WHITE)
	p.ring = self:_fx("Ring", "ring", 18, Color3.fromRGB(210, 220, 240))
	p.dust = {}
	for i = 1, 6 do
		p.dust[i] = self:_fx("Dust" .. i, "spark", 16, WHITE)
	end
	p.white = new("Frame", {
		Name = "Whiteout",
		BackgroundColor3 = WHITE,
		BackgroundTransparency = 1,
		BorderSizePixel = 0,
		Position = UDim2.fromOffset(-self.M, -self.M),
		Size = UDim2.new(1, 2 * self.M, 1, 2 * self.M),
		ZIndex = 21,
	}, self.root)
end

function ArsenalDemo._step_eraser(self, t: number)
	local p = self.parts
	local H = self.H
	local a, b = Vector2.new(0.14, 0.62), ERASE_AT
	local lift = 0.46
	for i, g in p.launch do
		self:_puff_at(g, 0.14 + (i - 1.5) * 0.05, 0.7, H * 0.28, t - ERASE_FLY + 0.05 * i, 1.0)
	end
	local s = (t - ERASE_FLY) / (ERASE_HIT - ERASE_FLY)
	if s > 0 and s < 1 then
		local x, y, h = self:_arc(a, b, lift, s)
		local k = 1 + 0.3 * math.sin(math.pi * s)
		local r = AA.renders and AA.renders.mega
		local mh = H * 0.4 * k
		self:_show(p.missile, x, y, mh * (if r ~= nil then r.w / r.h else 0.6), mh)
		p.missile.Rotation = h + 90 - RENDER_TILT
	else
		p.missile.Visible = false
	end
	self:_trail_at(p.trail, function(q: number)
		local x, y = self:_arc(a, b, lift, q)
		return x, y
	end, ERASE_FLY, ERASE_HIT, t, H * 0.2, 1.1)
	if t > 0.15 and t < ERASE_HIT then
		local pulse = 1 + 0.1 * math.sin(t * 14)
		self:_show(p.reticle, b.X, b.Y, H * 0.56 * pulse, H * 0.56 * pulse, 0.15)
		p.reticle.Rotation = -t * 40
	else
		p.reticle.Visible = false
	end
	local since = t - ERASE_HIT
	-- the white-out, longer than a nuke's
	p.white.BackgroundTransparency = if since >= 0 and since < 0.7 then 0.05 + 0.95 * (since / 0.7) ^ 0.7 else 1
	self:_kick(t, ERASE_HIT, 8, 1.0)
	local fk = since / 0.5
	if fk >= 0 and fk < 1 then
		self:_show(p.flash, b.X, b.Y, H * (1.2 + 1.2 * fk), H * (1.2 + 1.2 * fk), 0.05 + 0.95 * fk)
	else
		p.flash.Visible = false
	end
	-- the land under it goes blank, to the rim at once, and stays until the loop ends
	local grow = ramp(t, ERASE_HIT, ERASE_HIT + 0.35)
	self:_disc_at(p.blank, b.X, b.Y, H * 1.25 * grow, ramp(t, self.loop - 0.4, self.loop))
	local rk = since / 0.8
	if rk >= 0 and rk < 1 then
		local d = H * (0.4 + 2.2 * (1 - (1 - rk) ^ 2))
		self:_show(p.ring, b.X, b.Y, d, d, 0.05 + 0.95 * rk)
	else
		p.ring.Visible = false
	end
	-- and a wave pulled back in, the land wiped clean
	local ik = (since - 0.5) / 0.6
	if ik >= 0 and ik < 1 then
		local d = H * (1.4 - 1.1 * ik * ik)
		self:_show(p.inward, b.X, b.Y, d, d, 0.3 + 0.7 * ik)
	else
		p.inward.Visible = false
	end
	for i, g in p.dust do
		local k = (since - 0.4 - i * 0.05) / 0.6
		if k >= 0 and k < 1 then
			local ang = i / #p.dust * math.pi * 2 + 0.5
			local rad = 0.5 * (1 - k)
			self:_show(g, b.X + math.cos(ang) * rad * H / self.W, b.Y + math.sin(ang) * rad, H * 0.12, H * 0.12, 0.2 + 0.8 * k)
		else
			g.Visible = false
		end
	end
	local loss = 28800
	self:_troops(
		if since >= 0 then ArsenalDemo.ENEMY_TROOPS - loss else ArsenalDemo.ENEMY_TROOPS,
		loss,
		t,
		ERASE_HIT,
		b.X,
		0.42
	)
	p.city.Visible = since < 0.05
end

-- ---------------------------------------------------------------------------------------------
-- (round 7, agent S) The war cards' boosters, Lucky Cards and Extra Card (the owner: "FIX stuff like
-- the extra card and lucky card thumbnails being weird, GIVE THEM proper backgrounds too like 2x
-- stars"): a card table in the item's colours, and war cards drawn the way UI/WarCards draws them
-- (the rarity on top, its glyph, the name; real cards of Data/WarCards).
-- ---------------------------------------------------------------------------------------------

--- Data/WarCards.RARITY's names and colours, as UI/WarCards prints them.
local RARITY = {
	common = { name = "COMMON", color = Color3.fromRGB(150, 214, 170) },
	rare = { name = "RARE", color = Color3.fromRGB(90, 180, 255) },
	epic = { name = "EPIC", color = Color3.fromRGB(190, 130, 255) },
	legend = { name = "LEGEND", color = Color3.fromRGB(255, 196, 70) },
}
--- how much a card of each rarity glows (1: not at all)
local RARITY_GLOW = { common = 1, rare = 0.62, epic = 0.5, legend = 0.34 }
--- a card's back: dark steel, a gold rim and the star
local CARD_BACK = Color3.fromRGB(30, 36, 48)
local CARD_TRIM = Color3.fromRGB(222, 182, 92)
local function hex(n: number): Color3
	return Color3.fromRGB((n // 65536) % 256, (n // 256) % 256, n % 256)
end

--- The card table: a dark ground in the item's colours (darker at its sides), a soft light over the
--- cards (`p.light`, placed by the script).
function ArsenalDemo._table(self, it: any)
	local p = self.parts
	local M = self.M
	local top, bottom = hex(it.color[1]), hex(it.color[2])
	p.ground = new("Frame", {
		Name = "Ground",
		BackgroundColor3 = WHITE,
		BorderSizePixel = 0,
		Position = UDim2.fromOffset(-M, -M),
		Size = UDim2.new(1, 2 * M, 1, 2 * M),
		ZIndex = 5,
	}, self.root)
	new("UIGradient", { Color = ColorSequence.new(dark(top, 0.48), dark(bottom, 0.8)), Rotation = 90 }, p.ground)
	local edges = new("Frame", {
		Name = "Edges",
		BackgroundColor3 = Color3.new(0, 0, 0),
		BorderSizePixel = 0,
		Position = UDim2.fromOffset(-M, -M),
		Size = UDim2.new(1, 2 * M, 1, 2 * M),
		ZIndex = 6,
	}, self.root)
	new("UIGradient", {
		Transparency = NumberSequence.new({
			NumberSequenceKeypoint.new(0, 0.4),
			NumberSequenceKeypoint.new(0.28, 1),
			NumberSequenceKeypoint.new(0.72, 1),
			NumberSequenceKeypoint.new(1, 0.4),
		}),
	}, edges)
	p.light = self:_fx("Light", "glow", 7, top)
end

--- A war card, hidden until placed (`_card_at`): its back, or the face `_card_face` gives it. `z`: the
--- ZIndex of its glow (the card is over it).
function ArsenalDemo._card(self, name: string, z: number): any
	local u = self.u
	local c: any = { face = false }
	c.aura = self:_fx(name .. "Glow", "glow", z, CARD_TRIM)
	c.frame = new("Frame", {
		Name = name,
		BackgroundColor3 = CARD_BACK,
		BorderSizePixel = 0,
		AnchorPoint = Vector2.new(0.5, 0.5),
		Visible = false,
		ZIndex = z + 1,
	}, self.root)
	new("UICorner", { CornerRadius = UDim.new(0.07, 0) }, c.frame)
	c.stroke = new("UIStroke", {
		Color = CARD_TRIM,
		Thickness = math.max(1.5, 2 * u),
		ApplyStrokeMode = Enum.ApplyStrokeMode.Border,
	}, c.frame)
	new("UIGradient", { Color = ColorSequence.new(WHITE, Color3.fromRGB(160, 164, 176)), Rotation = 90 }, c.frame)
	-- the back: an inner rim and the star
	c.inner = new("Frame", {
		Name = "Inner",
		BackgroundTransparency = 1,
		AnchorPoint = Vector2.new(0.5, 0.5),
		Position = UDim2.fromScale(0.5, 0.5),
		Size = UDim2.fromScale(0.8, 0.86),
		ZIndex = z + 2,
	}, c.frame)
	new("UICorner", { CornerRadius = UDim.new(0.06, 0) }, c.inner)
	c.inner_stroke = new("UIStroke", { Color = CARD_TRIM, Thickness = math.max(1, u), Transparency = 0.45 }, c.inner)
	c.emblem = new("ImageLabel", {
		Name = "Emblem",
		BackgroundTransparency = 1,
		Image = (AA.ui and AA.ui.star) or "",
		ImageColor3 = CARD_TRIM,
		ImageTransparency = 0.25,
		ScaleType = Enum.ScaleType.Fit,
		AnchorPoint = Vector2.new(0.5, 0.5),
		Position = UDim2.fromScale(0.5, 0.5),
		Size = UDim2.fromScale(0.5, 0.5),
		ZIndex = z + 2,
	}, c.frame)
	-- the face: the rarity, the card's glyph, its name
	c.rarity = new("TextLabel", {
		Name = "Rarity",
		BackgroundTransparency = 1,
		Text = "",
		FontFace = FONT_H,
		TextScaled = true,
		Position = UDim2.fromScale(0.08, 0.07),
		Size = UDim2.fromScale(0.84, 0.12),
		ZIndex = z + 3,
	}, c.frame)
	new("UITextSizeConstraint", { MaxTextSize = math.max(8, math.floor(11 * u)) }, c.rarity)
	c.icon = new("ImageLabel", {
		Name = "Icon",
		BackgroundTransparency = 1,
		ScaleType = Enum.ScaleType.Fit,
		AnchorPoint = Vector2.new(0.5, 0.5),
		Position = UDim2.fromScale(0.5, 0.46),
		Size = UDim2.fromScale(0.6, 0.38),
		ZIndex = z + 3,
	}, c.frame)
	c.name = new("TextLabel", {
		Name = "Title",
		BackgroundTransparency = 1,
		Text = "",
		FontFace = FONT_B,
		TextScaled = true,
		TextColor3 = WHITE,
		Position = UDim2.fromScale(0.06, 0.72),
		Size = UDim2.fromScale(0.88, 0.17),
		ZIndex = z + 3,
	}, c.frame)
	new("UITextSizeConstraint", { MaxTextSize = math.max(8, math.floor(12 * u)) }, c.name)
	return c
end

--- Card `c` shows `face` ({ r = rarity, icon, name }), or its back when nil.
function ArsenalDemo._card_face(_self, c: any, face: any)
	if c.face == face then
		return
	end
	c.face = face
	local on = face ~= nil
	c.inner.Visible, c.emblem.Visible = not on, not on
	c.rarity.Visible, c.icon.Visible, c.name.Visible = on, on, on
	if on then
		local r = RARITY[face.r] or RARITY.common
		local col = r.color
		-- (UI/WarCards' card: a dark tint of its rarity, rimmed in it)
		c.frame.BackgroundColor3 = Color3.new(0.045 + col.R * 0.16, 0.065 + col.G * 0.16, 0.13 + col.B * 0.16)
		c.stroke.Color = col
		c.rarity.Text = r.name
		c.rarity.TextColor3 = col
		c.icon.Image = UITheme.icon(face.icon) or (AA.ui and AA.ui.star) or ""
		c.icon.ImageColor3 = col
		c.name.Text = face.name
		c.aura.ImageColor3 = col
	else
		c.frame.BackgroundColor3 = CARD_BACK
		c.stroke.Color = CARD_TRIM
		c.aura.ImageColor3 = CARD_TRIM
	end
end

--- Card `c` centred at scene fraction (fx, fy), `w` x `h` px, `turn` of its width (a card turning
--- over narrows to nothing and back), `rot` degrees, `a` transparent; its glow `glow` transparent.
function ArsenalDemo._card_at(
	self,
	c: any,
	fx: number,
	fy: number,
	w: number,
	h: number,
	turn: number,
	rot: number,
	a: number,
	glow: number
)
	local cw = w * turn
	if a >= 0.99 or cw < 1 then
		c.frame.Visible = false
		c.aura.Visible = false
		return
	end
	c.frame.Visible = true
	self:_at(c.frame, fx, fy, cw, h)
	c.frame.Rotation = rot
	if c.alpha ~= a then
		c.alpha = a
		c.frame.BackgroundTransparency = a
		c.stroke.Transparency = a
		c.inner_stroke.Transparency = 0.45 + 0.55 * a
		c.emblem.ImageTransparency = 0.25 + 0.75 * a
		c.rarity.TextTransparency = a
		c.icon.ImageTransparency = a
		c.name.TextTransparency = a
	end
	local ga = math.max(glow, a)
	if ga < 0.99 then
		self:_show(c.aura, fx, fy, w * 2.1, h * 1.7, ga)
	else
		c.aura.Visible = false
	end
end

--- Where a row of `n` cards sits: the first one's centre and the step between centres (of the width),
--- the row's centre (of the height), a card's width and height (px). Clear of the item's sticker (top
--- left): a wide scene keeps the row to its right, a narrow one (a phone's) below it.
function ArsenalDemo._lane(self, n: number): (number, number, number, number, number)
	local W, H = self.W, self.H
	local wide = W / H >= 1.4
	local x0, x1 = if wide then 0.3 else 0.05, 0.96
	local cy = if wide then 0.54 else 0.68
	local maxh = (if wide then 0.66 else 0.5) * H
	local cw = (x1 - x0) * W / (n + 0.14 * (n - 1))
	local ch = cw / 0.7
	if ch > maxh then
		ch = maxh
		cw = ch * 0.7
	end
	local step = cw * 1.14 / W
	return (x0 + x1) / 2 - step * (n - 1) / 2, step, cy, cw, ch
end

--- A card turning over in `dur` from `t0`: its width (1 -> 0 -> 1), and whether it is past half way.
local function turning(t: number, t0: number, dur: number): (number, boolean)
	local k = (t - t0) / dur
	if k <= 0 then
		return 1, false
	end
	if k >= 1 then
		return 1, true
	end
	return math.abs(math.cos(math.pi * k)), k >= 0.5
end

--- A burst of `sparks` round (fx, fy), `k` (0..1) of the way through, `r` px out at most.
function ArsenalDemo._burst(self, sparks: { ImageLabel }, fx: number, fy: number, r: number, k: number, col: Color3, seed: number)
	for j, g in sparks do
		if k >= 0 and k < 1 then
			local a = j / #sparks * math.pi * 2 + seed
			local d = r * (0.35 + 0.65 * (1 - (1 - k) ^ 2))
			g.ImageColor3 = col
			self:_show(g, fx + math.cos(a) * d / self.W, fy + math.sin(a) * d / self.H, self.H * 0.11, self.H * 0.11, k)
			g.Rotation = k * 140 + j * 30
		else
			g.Visible = false
		end
	end
end

-- Lucky Cards: three cards dealt and turned up; a lucky shine crosses the row and each card it passes
-- turns over again, rarer (common -> rare, common -> epic, rare -> legend), with a burst.
local LUCK_FACES = {
	{ { r = "common", icon = "barracks", name = "Drill sergeant" }, { r = "rare", icon = "barracks", name = "Rally" } },
	{ { r = "common", icon = "gold", name = "Supply drop" }, { r = "epic", icon = "attack", name = "Veterans" } },
	{ { r = "rare", icon = "gold", name = "War chest" }, { r = "legend", icon = "crown", name = "Golden age" } },
}
local LUCK_DEAL, LUCK_TURN, LUCK_SWEEP, LUCK_PASS, LUCK_FLIP = 0.1, 0.72, 1.4, 0.36, 0.34
--- when the shine is over card i (it turns rarer)
local function luck_at(i: number): number
	return LUCK_SWEEP + 0.3 + LUCK_PASS * (i - 1)
end
function ArsenalDemo._build_card_luck(self, it: any)
	local p = self.parts
	self:_table(it)
	p.cards, p.rings, p.sparks = {}, {}, {}
	for i = 1, #LUCK_FACES do
		p.cards[i] = self:_card("Card" .. i, 6 + 4 * i)
		p.rings[i] = self:_fx("Ring" .. i, "ring", 25, WHITE)
		p.sparks[i] = {}
		for j = 1, 6 do
			p.sparks[i][j] = self:_fx("Spark" .. i .. "_" .. j, "spark", 27, WHITE)
		end
	end
	p.shine = self:_fx("Shine", "glow", 26, Color3.fromRGB(255, 238, 170))
	p.twinkles = {}
	for i = 1, 4 do
		p.twinkles[i] = self:_fx("Twinkle" .. i, "spark", 27, Color3.fromRGB(255, 236, 180))
	end
end

function ArsenalDemo._step_card_luck(self, t: number)
	local p = self.parts
	local H = self.H
	local n = #p.cards
	local x0, step, cy, cw, ch = self:_lane(n)
	local out = ramp(t, self.loop - 0.45, self.loop)
	self:_show(p.light, x0 + step * (n - 1) / 2, cy, H * 2.6, H * 1.7, 0.6 + 0.06 * math.sin(t * 2.4))
	for i, c in p.cards do
		local fx = x0 + step * (i - 1)
		local fan = i - (n + 1) / 2
		-- dealt: up from under the table, coming straight
		local d0 = LUCK_DEAL + 0.12 * (i - 1)
		local dk = ramp(t, d0, d0 + 0.42)
		local fy = cy + math.abs(fan) * 0.03 + (1 - dk) * 0.8
		local rot = fan * 4 + (1 - dk) * fan * 18
		-- turned face up, then over again by the luck, rarer
		local w1, past1 = turning(t, LUCK_TURN + 0.1 * (i - 1), 0.3)
		local up = luck_at(i)
		local w2, past2 = turning(t, up - LUCK_FLIP / 2, LUCK_FLIP)
		local face = if past2 then LUCK_FACES[i][2] elseif past1 then LUCK_FACES[i][1] else nil
		self:_card_face(c, face)
		local lk = (t - up + LUCK_FLIP / 2) / LUCK_FLIP
		local lift = if lk > 0 and lk < 1 then math.sin(math.pi * lk) * 0.06 else 0
		local glow = if face == nil then 1 else RARITY_GLOW[face.r] or 1
		if face ~= nil and face.r == "legend" then
			glow -= 0.1 * (0.5 + 0.5 * math.sin(t * 5))
		end
		self:_card_at(c, fx, fy - lift, cw, ch, w1 * w2, rot, out, glow)
		-- the burst as it turns rarer
		local col = RARITY[LUCK_FACES[i][2].r].color
		local bk = (t - up) / 0.55
		if bk >= 0 and bk < 1 then
			local d = ch * (0.7 + 1.1 * (1 - (1 - bk) ^ 2))
			p.rings[i].ImageColor3 = col
			self:_show(p.rings[i], fx, fy, d, d, 0.05 + 0.95 * bk)
		else
			p.rings[i].Visible = false
		end
		self:_burst(p.sparks[i], fx, fy, ch * 0.75, bk, col, i)
		self:_kick(t, up, if i == n then 3 else 1.5, 0.3)
	end
	-- the lucky shine, over each card as it turns
	local s0, s1 = LUCK_SWEEP, luck_at(n) + 0.3
	if t >= s0 and t < s1 then
		local k = (t - s0) / (s1 - s0)
		self:_show(p.shine, x0 + step * (t - luck_at(1)) / LUCK_PASS, cy, cw * 0.7, ch * 1.7, 0.15 + 0.85 * (1 - math.sin(math.pi * k)) ^ 2)
		p.shine.Rotation = 14
	else
		p.shine.Visible = false
	end
	-- and twinkles round the row once it has turned
	for i, g in p.twinkles do
		local k = ((t - s1) * 0.9 + i * 0.27) % 1
		if t >= s1 and t < self.loop - 0.3 then
			local v = math.sin(k * math.pi)
			local fx = x0 + step * ((i * 0.83) % n) - step * 0.35
			local fy = cy + (if i % 2 == 0 then -0.36 else 0.32) * ch / H
			self:_show(g, fx, fy, H * 0.15 * v, H * 0.15 * v, 1 - v)
			g.Rotation = k * 90
		else
			g.Visible = false
		end
	end
end

-- Extra Card: three cards dealt face up; they make room and a fourth slides in from the side, "+1";
-- then that fourth one is picked.
local EXTRA_FACES = {
	{ r = "common", icon = "bank", name = "Tax collectors" },
	{ r = "rare", icon = "factory", name = "Builders" },
	{ r = "epic", icon = "silo", name = "Free silo" },
	{ r = "legend", icon = "mega", name = "Doomsday kit" },
}
local EXTRA_DEAL, EXTRA_ROOM, EXTRA_IN, EXTRA_SLIDE, EXTRA_PICK = 0.1, 1.05, 1.25, 0.5, 2.75
function ArsenalDemo._build_card_extra(self, it: any)
	local p = self.parts
	local H, u = self.H, self.u
	self:_table(it)
	p.cards = {}
	for i = 1, #EXTRA_FACES do
		p.cards[i] = self:_card("Card" .. i, 6 + 4 * i)
		self:_card_face(p.cards[i], EXTRA_FACES[i])
	end
	p.trail = {}
	for i = 1, 6 do
		p.trail[i] = self:_fx("Trail" .. i, "spark", 9, Color3.fromRGB(255, 224, 150))
	end
	p.ring = self:_fx("Ring", "ring", 28, GOLD)
	p.tap = self:_fx("Tap", "ring", 28, WHITE)
	p.sparks = {}
	for i = 1, 6 do
		p.sparks[i] = self:_fx("Spark" .. i, "spark", 29, WHITE)
	end
	local fs = math.clamp(H * 0.16, 10 * u, 22 * u)
	p.plus = self:_text("Plus", "+1", fs, GOLD, 30)
	p.plus_scale = new("UIScale", {}, p.plus)
end

function ArsenalDemo._step_card_extra(self, t: number)
	local p = self.parts
	local H, W = self.H, self.W
	local x4, step, cy, cw, ch = self:_lane(4)
	-- (three cards: the four-card row's middle three spots, before they make room)
	local x3 = x4 + step / 2
	local out = ramp(t, self.loop - 0.45, self.loop)
	self:_show(p.light, x4 + step * 1.5, cy, H * 2.6, H * 1.7, 0.6 + 0.06 * math.sin(t * 2.4))
	local room = ramp(t, EXTRA_ROOM, EXTRA_ROOM + 0.45)
	local pick = ramp(t, EXTRA_PICK, EXTRA_PICK + 0.25)
	for i = 1, 3 do
		local fx = lerp(x3 + step * (i - 1), x4 + step * (i - 1), room)
		local fan = lerp(i - 2, i - 2.5, room)
		local d0 = EXTRA_DEAL + 0.12 * (i - 1)
		local dk = ramp(t, d0, d0 + 0.42)
		local fy = cy + math.abs(fan) * 0.025 + (1 - dk) * 0.8
		local rot = fan * 3.5 + (1 - dk) * fan * 18
		-- (the ones not picked step back)
		self:_card_at(p.cards[i], fx, fy, cw, ch, 1, rot, math.max(out, 0.5 * pick), math.max(RARITY_GLOW[EXTRA_FACES[i].r], pick))
	end
	-- the fourth: in from the right edge, coming straight, then picked (it rises, it glows)
	local slot = x4 + step * 3
	local k = clamp01((t - EXTRA_IN) / EXTRA_SLIDE)
	local e = 1 - (1 - k) ^ 3
	local fx = lerp(1.25, slot, e)
	local fy = cy + 1.5 * 0.025 - 0.07 * pick
	local grow = 1 + 0.08 * pick
	if t >= EXTRA_IN then
		local glow = RARITY_GLOW.legend - 0.1 * (0.5 + 0.5 * math.sin(t * 5)) - 0.15 * pick
		self:_card_at(p.cards[4], fx, fy, cw * grow, ch * grow, 1, lerp(30, 1.5 * 3.5, e), out, glow)
	else
		self:_card_at(p.cards[4], fx, fy, cw, ch, 1, 0, 1, 1)
	end
	-- its trail of sparks
	for i, g in p.trail do
		local ki = i / (#p.trail + 1)
		local age = t - (EXTRA_IN + EXTRA_SLIDE * ki)
		if age >= 0 and age < 0.45 then
			local x = lerp(1.25, slot, 1 - (1 - ki) ^ 3)
			local q = age / 0.45
			self:_show(g, x + 0.02 * q, fy + ((i % 3) - 1) * 0.12 * ch / H, H * 0.13 * (1 - 0.5 * q), H * 0.13 * (1 - 0.5 * q), q)
			g.Rotation = i * 50 + q * 90
		else
			g.Visible = false
		end
	end
	-- "+1" slams onto its corner as it lands
	local land = EXTRA_IN + EXTRA_SLIDE
	local sk = (t - land) / 0.25
	p.plus.Visible = sk >= 0 and out < 0.99
	if sk >= 0 then
		p.plus_scale.Scale = if sk < 1 then lerp(2.4, 1, 1 - (1 - sk) ^ 3) else 1
		fade(p.plus, out)
		self:_at(p.plus, slot + cw * grow * 0.36 / W, fy - ch * grow * 0.47 / H)
		p.plus.Rotation = -10
	end
	local rk = (t - land - 0.05) / 0.5
	if rk >= 0 and rk < 1 then
		local d = ch * (0.6 + 1.2 * (1 - (1 - rk) ^ 2))
		self:_show(p.ring, slot, fy, d, d, 0.05 + 0.95 * rk)
	else
		p.ring.Visible = false
	end
	self:_kick(t, land, 2.5, 0.3)
	-- the pick: a press on it, a burst
	local tk = (t - EXTRA_PICK + 0.12) / 0.4
	if tk >= 0 and tk < 1 then
		local d = ch * (0.25 + 0.5 * tk)
		self:_show(p.tap, slot, fy, d, d, 0.2 + 0.8 * tk)
	else
		p.tap.Visible = false
	end
	self:_burst(p.sparks, slot, fy, ch * 0.8, (t - EXTRA_PICK - 0.1) / 0.6, RARITY.legend.color, 0.4)
end

return ArsenalDemo
