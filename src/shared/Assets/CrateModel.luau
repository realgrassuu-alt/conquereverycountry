-- The cosmetic crate's 3D chest: OURS (2026-12-04). An iron-banded plank supply chest, built only from plain
-- Parts (Block, Wedge, Cylinder, Ball) at runtime inside a ViewportFrame (UI/ChestView): no uploaded mesh,
-- no texture id, nothing of anyone else's. It replaced BedWars' voxel chest meshes (a third-party user
-- upload, docs/RELEASE.md item 2).
--   Plank walls over dark backing boards (the gaps show), corner posts, skids with turned-up ends, brass
--   corner caps, iron bands up the front, over the barrel lid and down the back (the back ends are the
--   hinge leaves), iron edging along the lid's curved ends, rivets, side handles, a brass lock plate
--   with a keyhole, a hasp hanging from the lid over a staple, an iron rim on both sides of the lid
--   seam, a lined inside. 130 parts (57 on the lid).
-- The numbers below are the whole model: each part is { name, shape, lid, size, cf, color, material }.
--   shape     "Block" | "Wedge" | "CornerWedge" | "Cylinder" | "Ball" (a Cylinder's axis is its local X;
--             a Wedge's slope falls toward its local -Z, its tall face at +Z)
--   cf        x, y, z then the 3x3 rotation row by row (as CFrame.new's 12 numbers)
--   color     0-255 RGB; material = an Enum.Material name
--   lid       true = moves with the lid (it opens about `hinge`)
-- Pivot at the bottom centre, front = -Z, lid closed; sizes in studs. The lid opens with a positive
-- rotation about X at `hinge` and flips far back (`lid_open`) so it stays out of the light coming out.
-- Plain numbers only (no Vector3 / CFrame here): the module loads anywhere.

local parts = {}

-- the chest's measures
local BX, BZ = 2.25, 2.3 -- the body's half width (x) and half depth (z), to the outside of the boards
local Y0, Y1 = 0.3, 2.85 -- the body's bottom (on the skids) and top (the lid seam)
local LX, LZ = 2.3, 2.35 -- the lid's half width / depth (it overhangs the body a little)
local LY1 = 3.6 -- the top of the lid's straight band; the barrel top sits on it
local PLANK = 0.08 -- a board's thickness
local WALL = 0.3 -- a wall's thickness (= the corner posts)
local GAP = 0.05 -- between two boards
local TRIM = 0.035 -- the iron rims stand this far out
local BAND = 0.045 -- the iron bands' thickness
local BAND_W = 0.3
local BAND_X = 1.3 -- the two iron bands' x
local SEAM_LO, SEAM_HI = 2.835, 2.865 -- the rims stop either side of the seam (a dark line)
-- the barrel lid's profile, front to back: (z, height above LY1)
local DOME = { { -2.35, 0 }, { -1.7, 0.62 }, { -0.7, 0.945 }, { 0.7, 0.945 }, { 1.7, 0.62 }, { 2.35, 0 } }

-- colours (picked for the crate views' light: ambient ~0.59 plus a warm key from the front, above, left)
local OAK = { 124, 82, 48 } -- the body's boards
local OAK_LID = { 132, 88, 52 } -- the lid's boards (the top catches the most light)
local POST = { 96, 62, 37 }
local BACKING = { 54, 36, 22 } -- behind the boards: the gaps, the inside
local DOME_CORE = { 96, 63, 38 } -- under the barrel boards: the gaps and the lid's ends
local FLOOR = { 70, 46, 28 }
local LINING = { 80, 53, 33 } -- the lid's inside
local SKID = { 62, 42, 26 }
local IRON = { 58, 61, 68 }
local IRON_RIM = { 72, 75, 83 } -- the rims, a touch lighter (edges catch light)
local IRON_DARK = { 44, 45, 50 }
local BRASS = { 182, 138, 64 }
local BRASS_LOW = { 142, 106, 48 } -- the bottom caps: darker toward the ground
local RIVET = { 204, 162, 84 }
local RIVET_DARK = { 112, 84, 40 } -- rivets on brass
local HOLE = { 18, 16, 14 }

-- a board's tone: each board a little different (5-10%), the lowest rows darker
local JITTER = { 1.0, 0.93, 1.06, 0.96, 1.03, 0.91, 1.08, 0.97, 1.04, 0.94 }
local jn = 0
local function tone(c: { number }, k: number?): { number }
	jn = jn % #JITTER + 1
	local f = JITTER[jn] * (k or 1)
	return {
		math.clamp(math.floor(c[1] * f + 0.5), 0, 255),
		math.clamp(math.floor(c[2] * f + 0.5), 0, 255),
		math.clamp(math.floor(c[3] * f + 0.5), 0, 255),
	}
end

-- rotations: 3x3, row by row
local I = { 1, 0, 0, 0, 1, 0, 0, 0, 1 }
local function rx(deg: number)
	local c, s = math.cos(math.rad(deg)), math.sin(math.rad(deg))
	return { 1, 0, 0, 0, c, -s, 0, s, c }
end
local function ry(deg: number)
	local c, s = math.cos(math.rad(deg)), math.sin(math.rad(deg))
	return { c, 0, s, 0, 1, 0, -s, 0, c }
end
local function rz(deg: number)
	local c, s = math.cos(math.rad(deg)), math.sin(math.rad(deg))
	return { c, -s, 0, s, c, 0, 0, 0, 1 }
end
local function mul(a: { number }, b: { number })
	local m = {}
	for r = 0, 2 do
		for c = 0, 2 do
			m[r * 3 + c + 1] = a[r * 3 + 1] * b[c + 1] + a[r * 3 + 2] * b[c + 4] + a[r * 3 + 3] * b[c + 7]
		end
	end
	return m
end
local ALONG_Y = rz(90) -- a cylinder standing up
local ALONG_Z = ry(90) -- a cylinder pointing front to back

local function round(v: number): number
	return math.floor(v * 10000 + 0.5) / 10000
end

local function add(name: string, shape: string, lid: boolean, size: { number }, pos: { number }, rot: { number }?, color: { number }, material: string)
	local r = rot or I
	local cf = { round(pos[1]), round(pos[2]), round(pos[3]) }
	for i = 1, 9 do
		cf[3 + i] = round(r[i])
	end
	table.insert(parts, {
		name = name,
		shape = shape,
		lid = lid,
		size = { round(size[1]), round(size[2]), round(size[3]) },
		cf = cf,
		color = color,
		material = material,
	})
end

local function rivet(pos: { number }, color: { number }?, d: number?)
	local s = d or 0.12
	add("Rivet", "Ball", false, { s, s, s }, pos, nil, color or RIVET, "Metal")
end
local function lid_rivet(pos: { number }, color: { number }?, d: number?)
	local s = d or 0.12
	add("Rivet", "Ball", true, { s, s, s }, pos, nil, color or RIVET, "Metal")
end

local IN_X, IN_Z = BX - WALL, BZ - WALL -- the inside's half width / depth
local H = Y1 - Y0
local ROWS = 4
local PH = (H - GAP * (ROWS - 1)) / ROWS -- a wall board's height
local ROW_K = { 0.9, 0.96, 1.0, 1.04 } -- bottom row darkest

---------------------------------------------------------------- the body (stays put)

-- skids: two runners under the body, their ends turned up (upside-down wedges, thin edge out)
for _, z in { -1.6, 1.6 } do
	add("Skid", "Block", false, { 3.8, 0.3, 0.55 }, { 0, 0.15, z }, nil, tone(SKID), "Wood")
	for _, sx in { -1, 1 } do
		add("SkidEnd", "Wedge", false, { 0.55, 0.3, 0.3 }, { sx * 2.05, 0.15, z }, mul(ry(-90 * sx), rz(180)), tone(SKID), "Wood")
	end
end

-- the floor (the inside's bottom)
add("Floor", "Block", false, { 4.4, 0.22, 4.5 }, { 0, Y0 + 0.11, 0 }, nil, FLOOR, "WoodPlanks")

-- corner posts
for _, sx in { -1, 1 } do
	for _, sz in { -1, 1 } do
		add("Post", "Block", false, { WALL, H, WALL }, { sx * (BX - WALL / 2), (Y0 + Y1) / 2, sz * (BZ - WALL / 2) }, nil, tone(POST), "Wood")
	end
end

-- walls: a dark backing board, then four boards with gaps
for _, sz in { -1, 1 } do -- front, back
	add("Backing", "Block", false, { 2 * IN_X, H, WALL - PLANK }, { 0, (Y0 + Y1) / 2, sz * (IN_Z + (WALL - PLANK) / 2) }, nil, BACKING, "Wood")
	for r = 1, ROWS do
		local y = Y0 + (r - 1) * (PH + GAP) + PH / 2
		add("Board", "Block", false, { 2 * IN_X, PH, PLANK }, { 0, y, sz * (BZ - PLANK / 2) }, nil, tone(OAK, ROW_K[r]), "Wood")
	end
end
for _, sx in { -1, 1 } do -- the sides
	add("Backing", "Block", false, { WALL - PLANK, H, 2 * IN_Z }, { sx * (IN_X + (WALL - PLANK) / 2), (Y0 + Y1) / 2, 0 }, nil, BACKING, "Wood")
	for r = 1, ROWS do
		local y = Y0 + (r - 1) * (PH + GAP) + PH / 2
		add("Board", "Block", false, { PLANK, PH, 2 * IN_Z }, { sx * (BX - PLANK / 2), y, 0 }, nil, tone(OAK, ROW_K[r]), "Wood")
	end
end

-- the iron rim round the body's top (the lower side of the seam)
do
	local h = SEAM_LO - 2.7
	local y = (2.7 + SEAM_LO) / 2
	for _, sz in { -1, 1 } do
		add("Rim", "Block", false, { 2 * (BX + TRIM), h, TRIM }, { 0, y, sz * (BZ + TRIM / 2) }, nil, IRON_RIM, "Metal")
	end
	for _, sx in { -1, 1 } do
		add("Rim", "Block", false, { TRIM, h, 2 * BZ }, { sx * (BX + TRIM / 2), y, 0 }, nil, IRON_RIM, "Metal")
	end
end

-- brass corner caps at the bottom (a rivet on each face the camera can meet)
for _, sx in { -1, 1 } do
	for _, sz in { -1, 1 } do
		-- outside: 0.06 proud of the boards; inside: flush with the post's inner faces
		local cx, cz = sx * (BX + 0.06 - 0.18), sz * (BZ + 0.06 - 0.18)
		add("Cap", "Block", false, { 0.36, 0.55, 0.36 }, { cx, Y0 + 0.275, cz }, nil, BRASS_LOW, "Metal")
		rivet({ sx * (BX + 0.06), Y0 + 0.3, cz }, RIVET_DARK, 0.11)
		if sz < 0 then
			rivet({ cx, Y0 + 0.3, -(BZ + 0.06) }, RIVET_DARK, 0.11)
		end
	end
end

-- iron bands up the front and the back (the back ones meet the hinges)
for _, sx in { -1, 1 } do
	for _, sz in { -1, 1 } do
		add("Band", "Block", false, { BAND_W, SEAM_LO - Y0, BAND }, { sx * BAND_X, (Y0 + SEAM_LO) / 2, sz * (BZ + BAND / 2) }, nil, IRON, "Metal")
	end
	for _, y in { 0.6, 1.57, 2.5 } do
		rivet({ sx * BAND_X, y, -(BZ + BAND) })
	end
end

-- side handles: a plate, two lugs, an iron grip
for _, sx in { -1, 1 } do
	add("HandlePlate", "Block", false, { 0.04, 0.4, 1.2 }, { sx * (BX + 0.02), 1.75, 0 }, nil, IRON, "DiamondPlate")
	for _, z in { -0.45, 0.45 } do
		add("HandleLug", "Cylinder", false, { 0.22, 0.15, 0.15 }, { sx * (BX + 0.15), 1.75, z }, nil, IRON, "Metal")
	end
	add("HandleGrip", "Cylinder", false, { 1.06, 0.14, 0.14 }, { sx * (BX + 0.2), 1.75, 0 }, ALONG_Z, IRON_DARK, "Metal")
end

-- the lock: a brass plate, four rivets, a keyhole, the staple the hasp drops over
add("LockPlate", "Block", false, { 0.84, 0.92, 0.06 }, { 0, 2.18, -(BZ + 0.03) }, nil, BRASS, "Metal")
for _, x in { -0.32, 0.32 } do
	for _, y in { 1.82, 2.54 } do
		rivet({ x, y, -(BZ + 0.06) }, RIVET_DARK, 0.09)
	end
end
add("Keyhole", "Cylinder", false, { 0.012, 0.14, 0.14 }, { 0, 1.99, -(BZ + 0.064) }, ALONG_Z, HOLE, "Metal")
add("KeySlot", "Block", false, { 0.06, 0.15, 0.012 }, { 0, 1.9, -(BZ + 0.064) }, nil, HOLE, "Metal")
add("Staple", "Block", false, { 0.12, 0.2, 0.16 }, { 0, 2.47, -(BZ + 0.12) }, nil, IRON, "Metal")

-- the hinge knuckles on the back (on the lid's axis, so they stay put)
for _, sx in { -1, 1 } do
	add("Hinge", "Cylinder", false, { 0.38, 0.18, 0.18 }, { sx * BAND_X, Y1, LZ + BAND + 0.005 }, nil, IRON, "Metal")
end

---------------------------------------------------------------- the lid (opens about the hinge)

-- the straight band: a dark core with a board on each face
local LB0 = Y1 + 0.005 -- the lid boards' bottom (just clear of the body's)
add("LidCore", "Block", true, { 2 * (LX - PLANK), LY1 - Y1, 2 * (LZ - PLANK) }, { 0, (Y1 + LY1) / 2, 0 }, nil, BACKING, "Wood")
for _, sz in { -1, 1 } do
	add("LidBoard", "Block", true, { 2 * LX, LY1 - LB0, PLANK }, { 0, (LB0 + LY1) / 2, sz * (LZ - PLANK / 2) }, nil, tone(OAK_LID, 0.96), "Wood")
end
for _, sx in { -1, 1 } do
	add("LidBoard", "Block", true, { PLANK, LY1 - LB0, 2 * (LZ - PLANK) }, { sx * (LX - PLANK / 2), (LB0 + LY1) / 2, 0 }, nil, tone(OAK_LID, 0.96), "Wood")
end
-- the inside of the lid, seen when it is open
add("Lining", "Block", true, { 2 * IN_X - 0.06, 0.05, 2 * IN_Z - 0.06 }, { 0, Y1 - 0.025, 0 }, nil, LINING, "WoodPlanks")

-- the barrel top's core: a block and two wedges a layer (it shows in the gaps and at the ends)
for k = 2, #DOME / 2 do
	local a, b = DOME[k - 1], DOME[k]
	local h0, h1 = a[2], b[2]
	local zb = b[1] -- the layer's block runs from zb to -zb
	add("DomeCore", "Block", true, { 2 * LX, h1 - h0, -2 * zb }, { 0, LY1 + (h0 + h1) / 2, 0 }, nil, DOME_CORE, "Wood")
	local depth = b[1] - a[1]
	local zc = (a[1] + b[1]) / 2
	add("DomeCore", "Wedge", true, { 2 * LX, h1 - h0, depth }, { 0, LY1 + (h0 + h1) / 2, zc }, nil, DOME_CORE, "Wood")
	add("DomeCore", "Wedge", true, { 2 * LX, h1 - h0, depth }, { 0, LY1 + (h0 + h1) / 2, -zc }, ry(180), DOME_CORE, "Wood")
end

-- the barrel boards (one a facet) and the iron bands over them
local function facet(i: number)
	local a, b = DOME[i], DOME[i + 1]
	local dz, dy = b[1] - a[1], b[2] - a[2]
	local len = math.sqrt(dz * dz + dy * dy)
	local ny, nz = dz / len, -dy / len -- the outward normal (y, z)
	local zm, ym = (a[1] + b[1]) / 2, LY1 + (a[2] + b[2]) / 2
	return len, ny, nz, zm, ym, rx(math.deg(math.atan2(nz, ny)))
end
for i = 1, #DOME - 1 do
	local len, ny, nz, zm, ym, rot = facet(i)
	local o = PLANK / 2
	add("LidStave", "Block", true, { 2 * LX, PLANK, len - GAP }, { 0, ym + ny * o, zm + nz * o }, rot, tone(OAK_LID), "Wood")
	o = PLANK + BAND / 2
	for _, sx in { -1, 1 } do
		add("LidBand", "Block", true, { BAND_W, BAND, len + 0.12 }, { sx * BAND_X, ym + ny * o, zm + nz * o }, rot, IRON, "Metal")
	end
end
-- iron edging along the barrel's curve on both ends of the lid
for i = 1, #DOME - 1 do
	local len, ny, nz, zm, ym, rot = facet(i)
	local o = PLANK - 0.06
	for _, sx in { -1, 1 } do
		add("LidEdge", "Block", true, { TRIM, 0.14, len + 0.05 }, { sx * (LX + TRIM / 2), ym + ny * o, zm + nz * o }, rot, IRON_RIM, "Metal")
	end
end
-- the bands down the lid's front and back (the back ones are the hinge leaves)
for _, sx in { -1, 1 } do
	for _, sz in { -1, 1 } do
		add("LidBand", "Block", true, { BAND_W, LY1 + 0.04 - SEAM_HI, BAND }, { sx * BAND_X, (SEAM_HI + LY1 + 0.04) / 2, sz * (LZ + BAND / 2) }, nil, IRON, "Metal")
	end
	lid_rivet({ sx * BAND_X, 3.25, -(LZ + BAND) })
end

-- the iron rim round the lid's bottom (the upper side of the seam)
do
	local h = 3.0 - SEAM_HI
	local y = (SEAM_HI + 3.0) / 2
	for _, sz in { -1, 1 } do
		add("LidRim", "Block", true, { 2 * (LX + TRIM), h, TRIM }, { 0, y, sz * (LZ + TRIM / 2) }, nil, IRON_RIM, "Metal")
	end
	for _, sx in { -1, 1 } do
		add("LidRim", "Block", true, { TRIM, h, 2 * LZ }, { sx * (LX + TRIM / 2), y, 0 }, nil, IRON_RIM, "Metal")
	end
end

-- brass caps on the lid's corners
for _, sx in { -1, 1 } do
	for _, sz in { -1, 1 } do
		local cx, cz = sx * (LX + 0.05 - 0.22), sz * (LZ + 0.05 - 0.22)
		add("LidCap", "Block", true, { 0.44, 0.5, 0.44 }, { cx, SEAM_HI + 0.25, cz }, nil, BRASS, "Metal")
		if sz < 0 then
			lid_rivet({ cx, SEAM_HI + 0.27, -(LZ + 0.05) }, RIVET_DARK, 0.11)
		end
	end
end

-- the hasp: a strap from the lid down over the lock's staple, a knuckle, a round end, a rivet
do
	local z = -(LZ + 0.045 + 0.0225)
	add("Hasp", "Block", true, { 0.34, 1.05, 0.045 }, { 0, 2.88, z }, nil, BRASS, "Metal")
	add("HaspKnuckle", "Cylinder", true, { 0.46, 0.13, 0.13 }, { 0, 3.42, z - 0.005 }, nil, BRASS, "Metal")
	add("HaspEnd", "Cylinder", true, { 0.045, 0.34, 0.34 }, { 0, 2.355, z }, ALONG_Z, BRASS, "Metal")
	lid_rivet({ 0, 3.18, z - 0.0225 }, RIVET_DARK, 0.09)
end

return {
	size = { 5, 4.67, 5 },
	-- the lid's axis: the hinge knuckles on the back, at the seam
	hinge = { 0, Y1, LZ + BAND + 0.005 },
	-- the open chest's mouth (the card comes out here) and the lid's front seam (light leaks there)
	mouth = { 0, 2.6, 0 },
	seam = { 0, Y1, -(BZ + TRIM) },
	lid_open = 140,
	parts = parts,
}
