--!strict
-- (ours, 2026-12-03, redrawn 2026-12-04) What the land around a structure looks like: the pure half of
-- Map/StructureDecor. The owner: "make it so placing buildings have affects on the area you built it on
-- ... if you put a barrack there will be little soldiers surrounding that barrack ... if you put a
-- factory you can see little factories (upgrades look based on level)".
-- 2026-12-04, after the first look in Studio ("too small to read at normal zoom ... scattered tiny bars
-- with random rotations read as debris ... no soldiers are visible"): about twice the size, laid out on
-- the map's axes (no rotation, rows and blocks), fewer and clearer things, each with a dark outline, and
-- drawn as pixel-art SPRITES (tools/art/make_decor_sprites.py) once their atlas is uploaded; until then
-- every sprite is drawn as a few outlined Frames (FALLBACK).
--
-- A plan is a list of items in FULL-SIZE TILES round the structure's centre (x right, y down):
--   a sprite { spr, x, y, w, h, z, tint }: SPRITES[spr] (its size: px / PX_PER_TILE), `tint` = the
--     owner token its white / grey art takes (tint sprites only);
--   a frame  { x, y, w, h, z, col, ol, t, corner, grad, tn, tnrot }: `col` a colour token, `ol` a dark
--     1 px outline, `t` transparency, `corner` a UICorner scale, `grad` = { a, b, n, rot } n crisp blocks
--     alternating a and b, `tn` = n blocks alternating opaque / clear (merlons, dashes) along `tnrot`.
-- Colour tokens: "D" / "M" / "L" / "W" = the owner's colour darker to lighter (the layer works them out),
-- the rest are NEUTRAL below. `lower(items, cells)` turns sprites into images (an uploaded atlas: `cells`)
-- or into their FALLBACK frames.
-- `anim` (at most one) is drawn by the layer in the map's moving ScreenGui: "march" = a squad of soldiers
-- marching to and fro across the parade ground (one Position write a frame, a pose swap a step), "smoke"
-- = puffs rising from chimneys (one Position write a frame).
--
-- Layout rules (StructureLayer draws the plates; StructureDecor sits under them):
--   * everything lies outside the plate (radius `plate_r` = 4.3 x the kind's shape scale at gameplay
--     zoom) and within R_GROUP of the centre (structures stand >= 15 full-size tiles apart);
--   * the animated parts (drawn ABOVE the plates) keep off the plate and the level number above it;
--   * level scales the counts (COUNTS[name][level], level 5 and up = the last entry).
-- No Roblox types here: tests/structure_decor.luau runs it in Lune.
local Plan = {}

--- Half the side of a structure's decor square (full-size tiles): everything fits inside it.
Plan.R_GROUP = 10.5
--- A plate's radius (full-size tiles) per unit of its kind's shape scale at gameplay zoom
--- (StructureLayer: ICON_SIZE 30 x DEVICE_RATIO 2 / GROW_ZOOM 7 / 2); the layer reads the real one.
Plan.PLATE_R_PER_SCALE = 4.3
--- Items a plan may hold, and the GUI objects its frame stand-ins make (the worst case: no atlas).
Plan.MAX_ITEMS = 40
Plan.MAX_INSTANCES = 64
--- The level a plan is drawn at: 1 .. LEVEL_CAP (more levels look like the last).
Plan.LEVEL_CAP = 5
--- Sprite pixels a full-size tile (normal play zoom is about 7.4 GUI px a tile: near 1:1).
Plan.PX_PER_TILE = 7

--- The sprites (px, as tools/art/make_decor_sprites.py draws them; the test checks the atlas): w, h,
--- tint (white / grey art for the owner's colour).
Plan.SPRITES = {
	soldier_a = { 8, 12, true },
	soldier_b = { 8, 12, true },
	soldier_s = { 8, 12, true },
	flag = { 9, 14, true },
	tower = { 10, 12, true },
	tent = { 16, 12, false },
	house_r = { 16, 14, false },
	house_b = { 16, 14, false },
	house_o = { 16, 14, false },
	tree = { 10, 11, false },
	factory = { 24, 18, false },
	smoke = { 8, 8, false },
	coins = { 8, 10, false },
	bar = { 12, 7, false },
	vault = { 16, 16, false },
	boat_h = { 16, 8, false },
	boat_v = { 8, 16, false },
	crane = { 14, 16, false },
	shed = { 18, 12, false },
	radar = { 12, 12, false },
	pad = { 14, 14, false },
	hatch = { 14, 14, false },
	gun = { 16, 14, false },
	crate = { 7, 7, false },
	plane = { 16, 16, false },
	hangar = { 22, 16, false },
	cell = { 10, 12, false },
}
--- The two marching poses the layer swaps (an uploaded atlas only).
Plan.MARCH_POSES = { "soldier_a", "soldier_b" }

--- Counts per level (index = level 1 .. 5).
Plan.COUNTS = {
	city = { houses = { 3, 4, 6, 8, 10 }, trees = { 1, 1, 2, 2, 3 } },
	port = { piers = { 1, 2, 2, 3, 3 }, boats = { 1, 2, 3, 4, 4 }, sheds = { 0, 0, 1, 1, 2 } },
	factory = { factories = { 2, 2, 3, 4, 5 }, chimneys = { 2, 2, 2, 2, 3 } },
	defense = { walls = { 5, 5, 5, 5, 5 }, towers = { 6, 6, 6, 6, 6 } },
	sam = { pads = { 2, 3, 4, 5, 5 } },
	silo = { hatches = { 1, 2, 3, 4, 5 } },
	artillery = { guns = { 3, 3, 3, 3, 3 } },
	airfield = { planes = { 1, 1, 1, 1, 1 } },
	railgun = { cells = { 3, 3, 3, 3, 3 } },
	-- (a squad marches on the parade ground, sentries stand guard either side of the barracks)
	barracks = { soldiers = { 4, 6, 8, 8, 10 }, sentries = { 2, 2, 2, 4, 4 }, tents = { 1, 1, 2, 3, 4 } },
	bank = { stacks = { 2, 3, 4, 5, 6 }, bars = { 0, 1, 2, 2, 3 } },
}

--- The neutral colour tokens (RGB 0..255). The owner tokens are D, M, L, W.
Plan.NEUTRAL = {
	stone = { 214, 210, 196 },
	concrete = { 170, 172, 176 },
	asphalt = { 56, 58, 64 },
	road = { 118, 120, 126 },
	sand = { 214, 194, 142 },
	wood = { 142, 98, 60 },
	wood_l = { 198, 148, 94 },
	gold = { 255, 204, 64 },
	gold_d = { 200, 140, 30 },
	gold_l = { 255, 238, 150 },
	metal = { 122, 128, 138 },
	metal_l = { 172, 178, 188 },
	steel_l = { 222, 228, 234 },
	tree = { 70, 142, 70 },
	smoke = { 236, 236, 236 },
	white = { 246, 246, 246 },
	army = { 122, 132, 82 },
	army_d = { 88, 96, 58 },
	wall = { 242, 230, 204 },
	roof_r = { 200, 74, 54 },
	roof_b = { 82, 112, 152 },
	roof_o = { 190, 120, 62 },
	brick = { 172, 82, 60 },
	brick_d = { 132, 60, 46 },
	crane = { 242, 192, 42 },
	cyan = { 120, 232, 255 },
	ink = { 24, 22, 28 },
}
Plan.OWNER_TOKENS = { D = true, M = true, L = true, W = true }

-- ---------------------------------------------------------------------------------------------
-- Small helpers
-- ---------------------------------------------------------------------------------------------

--- A deterministic 0 .. 2^31 hash of an integer (a structure's tile: it keeps its look when captured).
function Plan.hash(n: number): number
	local h = (math.floor(n) * 2654435761) % 4294967296
	h = bit32.bxor(h, bit32.rshift(h, 15))
	h = (h * 2246822519) % 4294967296
	h = bit32.bxor(h, bit32.rshift(h, 13))
	return h % 2147483648
end

--- A small deterministic generator: returns a function giving 0 <= x < 1.
function Plan.rng(seed: number): () -> number
	local s = Plan.hash(seed) % 2147483647
	if s <= 0 then
		s = 1
	end
	return function(): number
		s = (s * 48271) % 2147483647
		return (s - 1) / 2147483646
	end
end

local function polar(r: number, deg: number): (number, number)
	local a = math.rad(deg)
	return r * math.cos(a), r * math.sin(a)
end
Plan.polar = polar

--- On / off with hysteresis: on from `on_at` up, off below `off_at` (on_at > off_at).
function Plan.toggle(was_on: boolean, value: number, on_at: number, off_at: number): boolean
	if was_on then
		return value >= off_at
	end
	return value >= on_at
end

--- Budgets by device (phones: 64% of the players). groups = structures dressed at once (the nearest
--- to the view's centre), anims = animated ones, builds = groups made or re-made a frame, wall_runs =
--- wall pieces drawn, wall_towers = towers on their joints, wall_tiles = tiles a frame the wall scan
--- may look at, wall_edges = border edges gathered at most, wall_every = seconds between two scans of
--- one post (it is scanned again only when a tile within its reach changed hands, an alliance of its
--- owner changed, or it was built).
Plan.BUDGETS = {
	phone = {
		groups = 14,
		anims = 10,
		builds = 3,
		wall_runs = 140,
		wall_towers = 70,
		wall_tiles = 2500,
		wall_edges = 1600,
		wall_every = 1.0,
	},
	desktop = {
		groups = 30,
		anims = 20,
		builds = 6,
		wall_runs = 320,
		wall_towers = 180,
		wall_tiles = 6000,
		wall_edges = 3200,
		wall_every = 0.5,
	},
}
function Plan.budget(phone: boolean): { [string]: number }
	return if phone then Plan.BUDGETS.phone else Plan.BUDGETS.desktop
end

--- The `cap` nearest of `n` candidates: sorts ids[1..n] by dist[id] (nearest first) when there are
--- more than `cap`, and returns how many to keep.
function Plan.select_nearest(ids: { number }, n: number, cap: number, dist: { [number]: number }): number
	if n <= cap then
		return n
	end
	local tmp = table.create(n)
	for i = 1, n do
		tmp[i] = ids[i]
	end
	table.sort(tmp, function(a: number, b: number): boolean
		local da, db = dist[a], dist[b]
		if da ~= db then
			return da < db
		end
		return a < b
	end)
	for i = 1, cap do
		ids[i] = tmp[i]
	end
	return cap
end

--- Direction (degrees) from tile `tile` toward the water within `radius` tiles (the mean offset of the
--- water tiles), nil when there is none or it lies evenly all round.
function Plan.sea_angle(is_water: (number) -> boolean, tile: number, W: number, H: number, radius: number): number?
	local cx, cy = tile % W, tile // W
	local r = math.max(1, math.ceil(radius))
	local r2 = radius * radius
	local sx, sy, n = 0, 0, 0
	for dy = -r, r do
		local y = cy + dy
		if y < 0 or y >= H then
			continue
		end
		for dx = -r, r do
			local x = cx + dx
			if x < 0 or x >= W or (dx == 0 and dy == 0) or dx * dx + dy * dy > r2 then
				continue
			end
			if is_water(y * W + x) then
				sx += dx
				sy += dy
				n += 1
			end
		end
	end
	if n == 0 or (math.abs(sx) < 1e-9 and math.abs(sy) < 1e-9) then
		return nil
	end
	return math.deg(math.atan2(sy, sx)) % 360
end

function Plan.level_of(level: any): number
	local l = tonumber(level) or 1
	return math.clamp(math.floor(l), 1, Plan.LEVEL_CAP)
end

--- The count `what` of kind `name` at `level` (0 for an unknown kind or count).
function Plan.count(name: string, what: string, level: any): number
	local c = Plan.COUNTS[name]
	local row = if c ~= nil then c[what] else nil
	if row == nil then
		return 0
	end
	return row[Plan.level_of(level)] or row[#row]
end

--- A sprite's size in full-size tiles.
function Plan.sprite_size(name: string): (number, number)
	local s = Plan.SPRITES[name]
	return s[1] / Plan.PX_PER_TILE, s[2] / Plan.PX_PER_TILE
end

-- ---------------------------------------------------------------------------------------------
-- Items
-- ---------------------------------------------------------------------------------------------

type Grad = { a: string, b: string, n: number, rot: number? }
type Item = {
	x: number,
	y: number,
	w: number,
	h: number,
	z: number,
	rot: number,
	col: string?,
	ol: boolean?,
	t: number?,
	corner: number?,
	grad: Grad?,
	tn: number?,
	tnrot: number?,
	spr: string?,
	tint: string?,
	img: string?,
	sub: number?,
}

local function add(out: { Item }, x: number, y: number, w: number, h: number, col: string, z: number, o: any?)
	local it: Item = { x = x, y = y, w = w, h = h, z = z, rot = 0, col = col }
	if o ~= nil then
		it.ol = o.ol
		it.t = o.t
		it.corner = o.corner
		it.grad = o.grad
		it.tn = o.tn
		it.tnrot = o.tnrot
	end
	table.insert(out, it)
end

local function spr(out: { Item }, name: string, x: number, y: number, z: number, tint: string?, scale: number?)
	local w, h = Plan.sprite_size(name)
	local k = scale or 1
	table.insert(out, { spr = name, x = x, y = y, w = w * k, h = h * k, z = z, rot = 0, tint = tint })
end

--- An odd count of crisp blocks (opaque at both ends) about `size` tiles each along `len` tiles, 9 at
--- most (a UIGradient holds 20 keypoints; a crisp block takes 2).
local function blocks_along(len: number, size: number): number
	local n = math.floor(len / size)
	if n % 2 == 0 then
		n -= 1
	end
	return math.clamp(n, 1, 9)
end

--- A stretch of crenellated wall: dark stone in the owner's colour with an outline, light merlons
--- along its top (a row) or its middle (a column).
local function wall(out: { Item }, x: number, y: number, w: number, h: number)
	add(out, x, y, w, h, "D", 1, { ol = true })
	if w >= h then
		add(out, x, y - h * 0.3, w, h * 0.4, "L", 2, { tn = blocks_along(w, 0.9), tnrot = 0 })
	else
		add(out, x, y, w * 0.4, h, "L", 2, { tn = blocks_along(h, 0.9), tnrot = 90 })
	end
end

-- Smoke: puffs a chimney, how far apart they rise (full-size tiles; the column also moves up by one
-- `rise` as it animates), puff k's centre and size (tiles).
local SMOKE_RISE = 1.0
local SMOKE_PUFFS = 3
function Plan.puff(sx: number, sy: number, rise: number, k: number): (number, number, number)
	-- (every other puff drifts a little away from the structure)
	return sx + (k % 2) * (if sx < 0 then -0.15 else 0.15), sy - k * rise, 0.85 + 0.3 * k
end

--- Keeps a chimney's smoke (every puff, all the way up its rise) off the plate (radius `pr`) and off
--- the level number above it (|x| < 1.6, from 0.8 to 2.1 plate radii up).
function Plan.smoke_clear(sx: number, sy: number, rise: number, puffs: number, pr: number): boolean
	for k = 0, puffs - 1 do
		local x, y0, size = Plan.puff(sx, sy, rise, k)
		local b = size * 0.71
		for _, y in { y0, y0 - rise } do
			if math.sqrt(x * x + y * y) - b < pr + 0.2 then
				return false
			end
			if math.abs(x) - b < 1.6 and y - b < -0.8 * pr and y + b > -2.1 * pr - 1.0 then
				return false
			end
		end
	end
	return true
end

--- Where the smoke leaves a factory sprite (its chimney's top), from the sprite's centre (tiles).
Plan.CHIMNEY = { (20.5 - 12) / Plan.PX_PER_TILE, (1 - 9) / Plan.PX_PER_TILE }

local BUILDERS: { [string]: (number, () -> number, number, any) -> ({ Item }, any?) } = {}

-- City: a high street through it with houses lining both sides (more with each level; from level 5 a
-- lane down with two more), trees on the corners. -------------------------------------------------
BUILDERS.city = function(L, rnd, pr, _opts)
	local out: { Item } = {}
	local reach = Plan.R_GROUP - 0.3
	-- (in two halves, left and right of the plate: nothing is drawn under it)
	local r0 = pr - 0.8
	for _, side in { -1, 1 } do
		add(out, side * (r0 + reach) / 2, 0, reach - r0, 0.8, "road", 0, { ol = true })
		add(out, side * (r0 + reach) / 2, 0, reach - r0 - 0.4, 0.12, "white", 1, { tn = 5, tnrot = 0 })
	end
	local n = Plan.count("city", "houses", L)
	local hw, hh = Plan.sprite_size("house_r")
	local r = 0.4 + hh / 2 + 0.15
	local c1 = pr + hw / 2 + 0.2
	local c2 = c1 + hw + 0.25
	local slots = {
		{ -c1, -r },
		{ c1, -r },
		{ -c1, r },
		{ c1, r },
		{ -c2, -r },
		{ c2, -r },
		{ -c2, r },
		{ c2, r },
		{ -1.55, pr + 1.4 },
		{ 1.55, pr + 1.4 },
	}
	if n > 8 then
		add(out, 0, (pr - 0.5 + reach) / 2, 0.8, reach - (pr - 0.5), "road", 0, { ol = true })
	end
	local roofs = { "house_r", "house_b", "house_o" }
	local k0 = math.floor(rnd() * 3)
	for i = 1, n do
		local s = slots[i]
		spr(out, roofs[(k0 + i + math.floor(rnd() * 2)) % 3 + 1], s[1], s[2], 2)
	end
	local trees = Plan.count("city", "trees", L)
	local tslots = { { -(pr + 1.0), -3.5 }, { pr + 1.0, 3.5 }, { -(pr + 1.0), 3.5 } }
	for i = 1, trees do
		spr(out, "tree", tslots[i][1], tslots[i][2], 2)
	end
	return out, nil
end

-- Port: plank piers out to sea, boats moored between them (more with each level), a crane at the
-- quay, warehouses on the land side. `opts.sea`: the direction of the water (snapped to the map's
-- axes); `opts.water(x, y)`: is that point water. -----------------------------------------------------
BUILDERS.port = function(L, _rnd, pr, opts)
	local out: { Item } = {}
	local sea = if opts ~= nil and type(opts.sea) == "number" then opts.sea else 90
	local water = if opts ~= nil then opts.water else nil
	local q = math.floor(((sea % 360) + 45) / 90) % 4
	local dx = ({ 1, 0, -1, 0 })[q + 1]
	local dy = ({ 0, 1, 0, -1 })[q + 1]
	local horiz = dx ~= 0
	local function at(a: number, c: number): (number, number)
		return dx * a - dy * c, dy * a + dx * c
	end
	local piers = Plan.count("port", "piers", L)
	local offs = { 0, -2.9, 2.9 }
	local plen, pw = 4.4, 0.9
	for i = 1, piers do
		local x, y = at(pr + 1.6, offs[i])
		local w, h = if horiz then plen else pw, if horiz then pw else plen
		add(out, x, y, w, h, "wood", 0, { ol = true })
		add(out, x, y, w - (if horiz then 0.2 else 0.36), h - (if horiz then 0.36 else 0.2), "wood_l", 1, {
			grad = { a = "wood_l", b = "wood", n = 8, rot = if horiz then 0 else 90 },
		})
	end
	local boats = Plan.count("port", "boats", L)
	local slots = {
		{ pr + 2.9, -1.45 },
		{ pr + 2.9, 1.45 },
		{ pr + 2.9, -4.35 },
		{ pr + 2.9, 4.35 },
		{ pr + 5.0, 0 },
		{ pr + 5.0, -2.9 },
		{ pr + 5.0, 2.9 },
	}
	local boat = if horiz then "boat_h" else "boat_v"
	local placed = 0
	for _, sl in slots do
		if placed >= boats then
			break
		end
		local x, y = at(sl[1], sl[2])
		if water ~= nil and not water(x, y) then
			continue
		end
		placed += 1
		spr(out, boat, x, y, 2)
	end
	if L >= 2 then
		local x, y = at(pr + 0.6, 1.45)
		spr(out, "crane", x, y, 3)
	end
	local sheds = Plan.count("port", "sheds", L)
	for i = 1, sheds do
		local x, y = at(-(pr + 1.5), if i == 1 then -1.6 else 1.6)
		spr(out, "shed", x, y, 2)
	end
	return out, nil
end

-- Factory: little factories (sawtooth roofs, a chimney each; more with each level) on concrete yards
-- either side of it and under it, smoke rising from the chimneys that are clear of the plate. -----------
BUILDERS.factory = function(L, rnd, pr, _opts)
	local out: { Item } = {}
	local n = Plan.count("factory", "factories", L)
	local chim = Plan.count("factory", "chimneys", L)
	local slots = {
		{ -(pr + 2.0), 0.5 },
		{ pr + 2.0, 0.5 },
		{ -2.0, pr + 1.65 },
		{ 2.0, pr + 1.65 },
		{ -(pr + 2.0), 3.35 },
	}
	local sources = {}
	for i = 1, n do
		local x, y = slots[i][1], slots[i][2]
		add(out, x, y + 0.1, 3.9, 2.85, "concrete", 0, { ol = true })
		spr(out, "factory", x, y, 2)
		local cx, cy = x + Plan.CHIMNEY[1], y + Plan.CHIMNEY[2] - 0.35
		-- (a works right under the plate keeps its chimney cold: its smoke would rise over the plate)
		if #sources < chim and Plan.smoke_clear(cx, cy, SMOKE_RISE, SMOKE_PUFFS, pr) then
			table.insert(sources, { cx, cy })
		end
	end
	local anim = if #sources > 0
		then {
			kind = "smoke",
			x = 0,
			y = 0,
			sources = sources,
			rise = SMOKE_RISE,
			puffs = SMOKE_PUFFS,
			period = 1.7,
			phase = rnd(),
		}
		else nil
	return out, anim
end

-- Defense post: a square of crenellated wall round it with a tower at each corner, an open gate with
-- a plank bridge and two gate towers at the bottom. (Posts don't level up; their border walls are
-- BorderWalls'.) ----------------------------------------------------------------------------------
BUILDERS.defense = function(_L, _rnd, pr, _opts)
	local out: { Item } = {}
	local d = pr + 1.0
	local t = 0.9
	local len = 2 * d + t
	wall(out, 0, -d, len, t)
	wall(out, -d, 0, t, len)
	wall(out, d, 0, t, len)
	local gap = 2.4
	local seg = (len - gap) / 2
	wall(out, -(gap / 2 + seg / 2), d, seg, t)
	wall(out, gap / 2 + seg / 2, d, seg, t)
	add(out, 0, d, gap, 0.7, "wood", 1, { ol = true })
	add(out, 0, d, gap - 0.2, 0.46, "wood_l", 2, { grad = { a = "wood_l", b = "wood", n = 6, rot = 0 } })
	for _, c in { { -d, -d }, { d, -d }, { -d, d }, { d, d }, { -(gap / 2 + 0.55), d }, { gap / 2 + 0.55, d } } do
		spr(out, "tower", c[1], c[2] - 0.2, 3, "L")
	end
	return out, nil
end

-- (agent N, round 5) Fortress: a Defense Post's square of wall, wider and thicker, with a tower at each
-- corner, halfway along three sides and either side of the gate and its plank bridge. --------------
BUILDERS.fortress = function(_L, _rnd, pr, _opts)
	local out: { Item } = {}
	local d = math.min(pr + 1.8, Plan.R_GROUP - 1.4)
	local t = 1.2
	local len = 2 * d + t
	wall(out, 0, -d, len, t)
	wall(out, -d, 0, t, len)
	wall(out, d, 0, t, len)
	local gap = 2.6
	local seg = (len - gap) / 2
	wall(out, -(gap / 2 + seg / 2), d, seg, t)
	wall(out, gap / 2 + seg / 2, d, seg, t)
	add(out, 0, d, gap, 0.8, "wood", 1, { ol = true })
	add(out, 0, d, gap - 0.2, 0.5, "wood_l", 2, { grad = { a = "wood_l", b = "wood", n = 6, rot = 0 } })
	for _, c in {
		{ -d, -d },
		{ d, -d },
		{ -d, d },
		{ d, d },
		{ 0, -d },
		{ -d, 0 },
		{ d, 0 },
		{ -(gap / 2 + 0.6), d },
		{ gap / 2 + 0.6, d },
	} do
		spr(out, "tower", c[1], c[2] - 0.2, 3, "L")
	end
	return out, nil
end

-- SAM launcher: concrete pads with two missiles each (more with each level), a radar. ---------------
BUILDERS.sam = function(L, _rnd, pr, _opts)
	local out: { Item } = {}
	local x0 = pr + 1.5
	local slots = { { -x0, 0 }, { x0, 0 }, { -x0, -2.3 }, { x0, -2.3 }, { -x0, 2.3 } }
	for i = 1, Plan.count("sam", "pads", L) do
		spr(out, "pad", slots[i][1], slots[i][2], 2)
	end
	spr(out, "radar", pr + 3.4, -1.15, 2)
	return out, nil
end

-- Missile silo: a hazard-striped blast hatch for each missile it holds (its level). -----------------
BUILDERS.silo = function(L, _rnd, pr, _opts)
	local out: { Item } = {}
	local x0 = pr + 1.4
	local slots = { { -x0, 0 }, { x0, 0 }, { -x0, -2.3 }, { x0, -2.3 }, { -x0, 2.3 } }
	for i = 1, Plan.count("silo", "hatches", L) do
		spr(out, "hatch", slots[i][1], slots[i][2], 2)
	end
	return out, nil
end

-- Artillery: three sandbagged gun pits and ammo crates. -------------------------------------------
BUILDERS.artillery = function(_L, _rnd, pr, _opts)
	local out: { Item } = {}
	local x0 = pr + 1.6
	for _, s in { { -x0, 0 }, { x0, 0 }, { -x0, -2.3 } } do
		spr(out, "gun", s[1], s[2], 2)
	end
	spr(out, "crate", pr + 1.2, 2.0, 2)
	spr(out, "crate", pr + 2.3, 2.0, 2)
	return out, nil
end

-- Airfield: a runway beside it (dashed centre line, striped thresholds) with a jet on it, a hangar on
-- its apron on the other side. ---------------------------------------------------------------------
BUILDERS.airfield = function(_L, _rnd, pr, _opts)
	local out: { Item } = {}
	local rx = pr + 1.7
	add(out, rx, 0, 2.2, 13, "asphalt", 0, { ol = true })
	add(out, rx, 0, 0.18, 10.4, "white", 1, { tn = 9, tnrot = 90 })
	add(out, rx, -5.95, 1.7, 0.6, "white", 1, { tn = 5, tnrot = 0 })
	add(out, rx, 5.95, 1.7, 0.6, "white", 1, { tn = 5, tnrot = 0 })
	spr(out, "plane", rx, -3.4, 2)
	local hx = -(pr + 2.0)
	add(out, hx, 1.0, 3.8, 3.4, "concrete", 0, { ol = true })
	spr(out, "hangar", hx, 0.6, 2)
	return out, nil
end

-- Railgun: long rails on a concrete bed, three glowing capacitor banks. -----------------------------
BUILDERS.railgun = function(_L, _rnd, pr, _opts)
	local out: { Item } = {}
	local rx = -(pr + 1.5)
	add(out, rx, 0, 2.2, 12, "concrete", 0, { ol = true })
	add(out, rx - 0.5, 0, 0.3, 11.4, "metal", 1, { ol = true })
	add(out, rx + 0.5, 0, 0.3, 11.4, "metal", 1, { ol = true })
	local n = Plan.count("railgun", "cells", 1)
	for i = 1, n do
		spr(out, "cell", pr + 1.3, (i - (n + 1) / 2) * 2.3, 2)
	end
	return out, nil
end

-- Barracks: a parade ground under it with a squad marching to and fro across it (animated), the flag
-- beside it, sentries either side of the barracks, tents beyond them (all more with each level). ------
BUILDERS.barracks = function(L, rnd, pr, _opts)
	local out: { Item } = {}
	local soldiers = Plan.count("barracks", "soldiers", L)
	local rows = 2
	local cols = math.max(1, soldiers // rows)
	local sx, sy = 1.4, 1.9
	local travel = 1.6
	local fw, fh = cols * sx, rows * sy
	local gw, gh = fw + 2 * travel + 1.0, fh + 0.8
	local gy = pr + 0.45 + gh / 2
	add(out, 0, gy, gw, gh, "sand", 0, { ol = true })
	spr(out, "flag", -(gw / 2 + 0.75), gy - 0.6, 2, "M")
	local sentries = Plan.count("barracks", "sentries", L)
	local sxs = pr + 0.8
	local posts = { { -sxs, 0.6 }, { sxs, 0.6 }, { -sxs, -1.6 }, { sxs, -1.6 } }
	for i = 1, sentries do
		spr(out, "soldier_s", posts[i][1], posts[i][2], 2, "M")
	end
	local tents = Plan.count("barracks", "tents", L)
	local tx = pr + 2.9
	local tslots = { { -tx, -1.0 }, { tx, -1.0 }, { -tx, 1.1 }, { tx, 1.1 } }
	for i = 1, tents do
		spr(out, "tent", tslots[i][1], tslots[i][2], 2)
	end
	local anim = {
		kind = "march",
		x = 0,
		y = gy,
		rows = rows,
		cols = cols,
		sx = sx,
		sy = sy,
		travel = travel,
		period = 7,
		step = 0.3,
		phase = rnd(),
	}
	return out, anim
end

-- Bank: a vault door on one side, coin stacks on a stone yard on the other (more with each level),
-- gold bars under the vault. -----------------------------------------------------------------------
BUILDERS.bank = function(L, _rnd, pr, _opts)
	local out: { Item } = {}
	local vx = -(pr + 1.6)
	spr(out, "vault", vx, 0, 2)
	add(out, pr + 2.3, 0.2, 3.6, 4.8, "stone", 0, { ol = true })
	local c1, c2 = pr + 1.45, pr + 3.15
	local slots = { { c1, -1.3 }, { c2, -1.3 }, { c1, 0.3 }, { c2, 0.3 }, { c1, 1.9 }, { c2, 1.9 } }
	for i = 1, Plan.count("bank", "stacks", L) do
		spr(out, "coins", slots[i][1], slots[i][2], 2)
	end
	local bslots = { { vx, 2.0 }, { vx, 3.1 }, { -(pr + 3.4), 2.55 } }
	for i = 1, Plan.count("bank", "bars", L) do
		spr(out, "bar", bslots[i][1], bslots[i][2], 2)
	end
	return out, nil
end

--- Is there a plan for structure kind `name` (Defs.STRUCT_NAMES)?
function Plan.has(name: string?): boolean
	return name ~= nil and BUILDERS[name] ~= nil
end

--- The plan of a structure: kind `name`, `level`, `seed` (its tile: Plan.hash'ed), `plate_r` (its
--- plate's radius, full-size tiles), `opts` ({ sea = degrees, water = fn(x, y) } for a port). nil for a
--- kind without one. { name, level, items = { Item }, anim = march / smoke or nil }.
function Plan.build(name: string?, level: any, seed: number, plate_r: number?, opts: any?): any?
	if name == nil then
		return nil
	end
	local b = BUILDERS[name]
	if b == nil then
		return nil
	end
	local L = Plan.level_of(level)
	local items, anim = b(L, Plan.rng(seed), plate_r or Plan.PLATE_R_PER_SCALE, opts)
	-- (a cap: a plan never grows past what the budget counted)
	while #items > Plan.MAX_ITEMS do
		table.remove(items)
	end
	return { name = name, level = L, items = items, anim = anim }
end

--- The animated parts' items, in the animated group's own square (half side `half`, full-size tiles,
--- centred on (anim.x, anim.y) from the structure): march = the squad in rows (the layer moves the
--- square `travel` tiles either way); smoke = puffs over each chimney, growing as they rise.
function Plan.anim_items(anim: any): ({ Item }, number)
	local out: { Item } = {}
	if anim == nil then
		return out, 1
	end
	if anim.kind == "march" then
		for r = 1, anim.rows do
			for c = 1, anim.cols do
				spr(out, Plan.MARCH_POSES[1], (c - (anim.cols + 1) / 2) * anim.sx, (r - (anim.rows + 1) / 2) * anim.sy, 1, "M")
			end
		end
		return out, math.max(anim.cols * anim.sx, anim.rows * anim.sy) / 2 + 0.6
	end
	local w = Plan.sprite_size("smoke")
	for _, src in anim.sources do
		for k = 0, anim.puffs - 1 do
			local x, y, s = Plan.puff(src[1], src[2], anim.rise, k)
			spr(out, "smoke", x, y, 3 - k, nil, s / w)
		end
	end
	return out, Plan.R_GROUP
end

-- ---------------------------------------------------------------------------------------------
-- Frame stand-ins and lowering
-- ---------------------------------------------------------------------------------------------

--- How each sprite is drawn without the atlas: parts { fx, fy, fw, fh (fractions of the sprite's box
--- from its top left), colour token ("T" = the item's tint, else M), ol, corner, grad }. A dark outline
--- on the main body; the details plain.
local function part(fx: number, fy: number, fw: number, fh: number, col: string, o: any?): any
	return { fx, fy, fw, fh, col, ol = o and o.ol, corner = o and o.corner, grad = o and o.grad }
end
local OL = { ol = true }
local SOLDIER = { part(0.12, 0.33, 0.76, 0.45, "T", OL), part(0.18, 0.02, 0.64, 0.33, "D") }
local function house_fb(roof: string): { any }
	return { part(0.1, 0.44, 0.8, 0.54, "wall", OL), part(0.02, 0.04, 0.96, 0.44, roof, OL) }
end
Plan.FALLBACK = {
	soldier_a = SOLDIER,
	soldier_b = SOLDIER,
	soldier_s = SOLDIER,
	flag = { part(0.1, 0, 0.18, 1, "asphalt"), part(0.3, 0.06, 0.64, 0.38, "T", OL) },
	tower = { part(0.06, 0.24, 0.88, 0.74, "M", OL), part(0, 0, 1, 0.3, "L", OL) },
	tent = { part(0.04, 0.12, 0.92, 0.84, "army", OL), part(0.4, 0.46, 0.2, 0.5, "army_d") },
	house_r = house_fb("roof_r"),
	house_b = house_fb("roof_b"),
	house_o = house_fb("roof_o"),
	tree = { part(0.06, 0.04, 0.88, 0.78, "tree", { ol = true, corner = 0.5 }) },
	factory = {
		part(0.04, 0.4, 0.72, 0.56, "brick", OL),
		part(0.04, 0.16, 0.72, 0.26, "metal_l", { grad = { a = "metal_l", b = "metal", n = 6, rot = 0 } }),
		part(0.8, 0.04, 0.13, 0.92, "brick_d", OL),
	},
	smoke = { part(0, 0, 1, 1, "smoke", { corner = 0.5 }) },
	coins = { part(0.12, 0.08, 0.76, 0.84, "gold", { ol = true, corner = 0.25 }), part(0.12, 0.5, 0.76, 0.12, "gold_d") },
	bar = { part(0.04, 0.12, 0.92, 0.76, "gold", OL), part(0.2, 0.12, 0.6, 0.3, "gold_l") },
	vault = {
		part(0.04, 0.04, 0.92, 0.92, "metal", OL),
		part(0.14, 0.14, 0.72, 0.72, "steel_l", { corner = 0.5 }),
		part(0.26, 0.45, 0.48, 0.1, "asphalt"),
		part(0.45, 0.26, 0.1, 0.48, "asphalt"),
	},
	boat_h = { part(0.04, 0.14, 0.9, 0.72, "white", { ol = true, corner = 0.4 }), part(0.2, 0.3, 0.26, 0.4, "roof_b") },
	boat_v = { part(0.14, 0.04, 0.72, 0.9, "white", { ol = true, corner = 0.4 }), part(0.3, 0.2, 0.4, 0.26, "roof_b") },
	crane = { part(0.14, 0.16, 0.22, 0.8, "crane", OL), part(0.08, 0.06, 0.84, 0.14, "crane", OL) },
	shed = { part(0.04, 0.06, 0.92, 0.52, "metal_l", OL), part(0.04, 0.58, 0.92, 0.36, "concrete", OL) },
	radar = { part(0.06, 0.06, 0.76, 0.68, "steel_l", { ol = true, corner = 0.5 }), part(0.34, 0.72, 0.3, 0.2, "metal") },
	pad = {
		part(0.06, 0.06, 0.88, 0.88, "concrete", OL),
		part(0.24, 0.14, 0.14, 0.64, "white"),
		part(0.6, 0.14, 0.14, 0.64, "white"),
	},
	hatch = {
		part(0.06, 0.06, 0.88, 0.88, "concrete", OL),
		part(0.22, 0.22, 0.56, 0.56, "gold", { corner = 0.5, grad = { a = "gold", b = "asphalt", n = 6, rot = 45 } }),
	},
	gun = {
		part(0.04, 0.26, 0.92, 0.62, "sand", { ol = true, corner = 0.5 }),
		part(0.36, 0.42, 0.28, 0.28, "army_d"),
		part(0.56, 0.16, 0.36, 0.12, "asphalt"),
	},
	crate = { part(0.1, 0.1, 0.8, 0.8, "wood_l", OL) },
	plane = { part(0.42, 0.04, 0.16, 0.9, "metal_l", OL), part(0.1, 0.52, 0.8, 0.14, "metal_l", OL) },
	hangar = { part(0.04, 0.06, 0.92, 0.9, "metal_l", { ol = true, corner = 0.25 }), part(0.28, 0.56, 0.44, 0.38, "asphalt") },
	cell = { part(0.08, 0.1, 0.84, 0.84, "metal", OL), part(0.28, 0.24, 0.44, 0.5, "cyan") },
}

--- `items` drawn: a sprite becomes an image when `cells` (the uploaded atlas' cells) has it, else its
--- FALLBACK frames (`sub` orders them within the sprite's z); frames pass through.
function Plan.lower(items: { Item }, cells: { [string]: any }?): { Item }
	local out: { Item } = {}
	for _, it in items do
		local name = it.spr
		if name == nil then
			table.insert(out, it)
		elseif cells ~= nil and cells[name] ~= nil then
			table.insert(out, { img = name, x = it.x, y = it.y, w = it.w, h = it.h, z = it.z, rot = 0, tint = it.tint })
		else
			for j, p in Plan.FALLBACK[name] do
				local col = if p[5] == "T" then (it.tint or "M") else p[5]
				table.insert(out, {
					x = it.x + (p[1] + p[3] / 2 - 0.5) * it.w,
					y = it.y + (p[2] + p[4] / 2 - 0.5) * it.h,
					w = p[3] * it.w,
					h = p[4] * it.h,
					z = it.z,
					sub = j - 1,
					rot = 0,
					col = col,
					ol = p.ol,
					corner = p.corner,
					grad = p.grad,
				})
			end
		end
	end
	return out
end

--- GUI objects drawn items make: an image 1; a frame 1 + its UICorner, UIGradient, UIStroke.
function Plan.cost(items: { Item }): number
	local n = 0
	for _, it in items do
		if it.img ~= nil then
			n += 1
		else
			n += 1 + (if it.corner then 1 else 0) + (if it.grad or it.tn then 1 else 0) + (if it.ol then 1 else 0)
		end
	end
	return n
end

--- GUI objects a plan makes, drawn with `cells` (nil: the frame stand-ins): the group's frame, its
--- items, the animated group's frame and its items.
function Plan.instances(plan: any, cells: { [string]: any }?): number
	if plan == nil then
		return 0
	end
	local n = 1 + Plan.cost(Plan.lower(plan.items, cells))
	if plan.anim ~= nil then
		local items = Plan.anim_items(plan.anim)
		n += 1 + Plan.cost(Plan.lower(items, cells))
	end
	return n
end

--- Every colour token a plan uses is known (an owner token or a NEUTRAL one), every sprite drawn and
--- with a stand-in.
function Plan.tokens_ok(plan: any): (boolean, string?)
	local function ok(tok: string?): boolean
		return tok ~= nil and (Plan.OWNER_TOKENS[tok] == true or Plan.NEUTRAL[tok] ~= nil)
	end
	local items = table.clone(plan.items)
	for _, it in (Plan.anim_items(plan.anim)) do
		table.insert(items, it)
	end
	for _, it in items do
		if it.spr ~= nil then
			if Plan.SPRITES[it.spr] == nil or Plan.FALLBACK[it.spr] == nil then
				return false, "sprite " .. it.spr
			end
			if it.tint ~= nil and not ok(it.tint) then
				return false, it.tint
			end
		end
	end
	for _, it in Plan.lower(items, nil) do
		if not ok(it.col) then
			return false, it.col
		end
		local g = it.grad
		if g ~= nil and (not ok(g.a) or not ok(g.b)) then
			return false, g.a .. "/" .. g.b
		end
		if g ~= nil and (g.n < 1 or g.n > 10) then
			return false, "grad n " .. g.n
		end
		if it.tn ~= nil and (it.tn < 1 or it.tn > 10) then
			return false, "tn " .. it.tn
		end
		if it.grad ~= nil and it.tn ~= nil then
			return false, "grad and tn on one frame"
		end
		if it.grad ~= nil and it.ol then
			-- (a frame's UIGradient would colour its outline too)
			return false, "grad and outline on one frame"
		end
	end
	return true, nil
end

return Plan
