--!nocheck
-- Q (perf round 6): Map/StructureDecor's cost while the camera pinches, pans or stands still, for one or
-- more versions of the layer file (old vs new), with Lune's Roblox instances.
-- Run: .bin/lune.exe run tools/perf/q_decor_bench.luau [file ...] [--frames=N] [--scale=S]
-- Prints, per mode and file: ms a frame (Lua side) and GUI property writes a frame (groups, walls,
-- towers, pan frames, counted by comparing each object's Position / Size before and after the frame).
local Plan = require("../../src/client/Map/StructureDecorPlan")
local Walls = require("../../src/client/Map/BorderWalls")
local Sprites = require("../../src/client/Map/StructureDecorSprites")
local Defs = require("../../src/shared/Core/Defs")
local Rules = require("../../src/shared/Core/Rules")
local Signal = require("../../src/shared/Core/Signal")
local FrameClock = require("../../src/client/Map/FrameClock")
local fs = require("@lune/fs")
local luau = require("@lune/luau")
local roblox = require("@lune/roblox")
local process = require("@lune/process")

local files, FRAMES, SCALE = {}, 300, 7.5
for _, a in process.args do
	local f = string.match(a, "^%-%-frames=(%d+)$")
	local s = string.match(a, "^%-%-scale=([%d%.]+)$")
	if f then
		FRAMES = tonumber(f)
	elseif s then
		SCALE = tonumber(s)
	else
		table.insert(files, a)
	end
end
if #files == 0 then
	files = { "src/client/Map/StructureDecor.luau" }
end

local function load_layer(path)
	local MODS = {
		StructureDecorPlan = Plan,
		BorderWalls = Walls,
		FrameClock = FrameClock,
		Defs = Defs,
		Rules = Rules,
		StructureDecorSprites = (function()
			local m = table.clone(Sprites)
			m.id = "1234567"
			return m
		end)(),
	}
	local function marker(name)
		local m = { __mod = name }
		function m.WaitForChild(_, n)
			return marker(n)
		end
		function m.FindFirstChild(_, n)
			return if MODS[n] ~= nil then marker(n) else nil
		end
		function m.IsA()
			return true
		end
		return m
	end
	local env = setmetatable({
		game = {
			GetService = function(_, name)
				if name == "UserInputService" then
					return { TouchEnabled = false, KeyboardEnabled = true }
				end
				return marker(name)
			end,
		},
		script = { Parent = marker("Map") },
		require = function(m)
			return MODS[m.__mod]
		end,
		Instance = roblox.Instance,
		UDim2 = roblox.UDim2,
		UDim = roblox.UDim,
		Vector2 = roblox.Vector2,
		Color3 = roblox.Color3,
		ColorSequence = roblox.ColorSequence,
		ColorSequenceKeypoint = roblox.ColorSequenceKeypoint,
		NumberSequence = roblox.NumberSequence,
		NumberSequenceKeypoint = roblox.NumberSequenceKeypoint,
		Enum = roblox.Enum,
	}, { __index = getfenv(1) })
	local Layer = luau.load(fs.readFile(path), { debugName = "StructureDecor", environment = env })()
	Layer.BUDGET = table.clone(Plan.BUDGETS.desktop)
	return Layer
end

-- a 400 x 240 map: 4 owners in vertical bands, structures every 9 tiles, a defense post every 4th
local W, H = 400, 240
local owners = buffer.create(W * H * 4)
for y = 0, H - 1 do
	for x = 0, W - 1 do
		buffer.writei32(owners, (y * W + x) * 4, 1 + math.min(3, x // 100))
	end
end
local KINDS = { Defs.S_CITY, Defs.S_FACTORY, Defs.S_BARRACKS, Defs.S_PORT, Defs.S_BANK, Defs.S_SAM, Defs.S_SILO }

local function new_world()
	local state = {
		map = {
			W = W,
			H = H,
			k_lin = 1,
			is_water = function()
				return false
			end,
		},
		rules = Rules.for_k(1),
		owner = owners,
		tick = 100,
		render_tick = 100,
		local_owner = 1,
		structures = {},
		snapshot_loaded = Signal.new(),
		tiles_changed = Signal.new(),
		alliance_changed = Signal.new(),
		owner_added = Signal.new(),
	}
	function state.owner_color(_, id)
		return roblox.Color3.fromHSV((id * 0.23) % 1, 0.6, 0.8)
	end
	function state.are_allies()
		return false
	end
	local sid, n = 0, 0
	for y = 4, H - 5, 9 do
		for x = 4, W - 5, 9 do
			sid += 1
			n += 1
			local kind = if n % 4 == 0 then Defs.S_DEFENSE else KINDS[(n % #KINDS) + 1]
			-- posts next to a band border so they have walls
			local px = if kind == Defs.S_DEFENSE then (math.round(x / 100) * 100 - 2) else x
			px = math.clamp(px, 2, W - 3)
			state.structures[sid] = {
				sid = sid,
				kind = kind,
				owner = 1 + math.min(3, px // 100),
				tile = y * W + px,
				level = 1 + n % 5,
				active_tick = 0,
			}
		end
	end
	return state
end

local function gui_props(root)
	local out = {}
	for _, d in root:GetDescendants() do
		if d:IsA("GuiObject") then
			out[d] = { d.Position, d.Size, d.Visible }
		end
	end
	return out
end
local function count_writes(a, b)
	local n = 0
	for d, v in b do
		local u = a[d]
		if u == nil then
			n += 1
		else
			for i = 1, 3 do
				if u[i] ~= v[i] then
					n += 1
				end
			end
		end
	end
	return n
end

local function run(path, mode)
	local Layer = load_layer(path)
	FrameClock.film = { t = 100, dt = 1 / 60 }
	local state = new_world()
	local cam = { scale = SCALE, cu = 200, cv = 120, _vp = roblox.Vector2.new(1429, 1004) }
	function cam.anchor(self)
		return self._vp.X / 2, self._vp.Y / 2
	end
	function cam.viewport_size(self)
		return self._vp
	end
	local overlay = roblox.Instance.new("Frame")
	local moving = roblox.Instance.new("Frame")
	local layer = Layer.new(overlay, {
		rig = cam,
		moving_overlay = moving,
		view_rules = {
			defense_range = function()
				return state.rules.defense_range()
			end,
		},
	})
	layer:bind(state)
	-- settle (every group built, every wall scanned)
	for _ = 1, 240 do
		FrameClock.film.t += 1 / 60
		layer:tick(1 / 60)
	end
	local total, writes = 0, 0
	local t = 0
	for f = 1, FRAMES do
		t += 1 / 60
		FrameClock.film.t += 1 / 60
		if mode == "pan" or mode == "both" then
			cam.cu = 200 + 30 * math.sin(t * 0.7)
			cam.cv = 120 + 15 * math.cos(t * 0.7)
		end
		if mode == "zoom" or mode == "both" then
			cam.scale = SCALE * math.exp(0.5 * math.sin(t * 1.3))
		end
		local count = f % 10 == 0
		local a = if count then { gui_props(overlay), gui_props(moving) } else nil
		local t0 = os.clock()
		layer:tick(1 / 60)
		total += os.clock() - t0
		if count then
			writes += count_writes(a[1], gui_props(overlay)) + count_writes(a[2], gui_props(moving))
		end
	end
	local st = layer:stats()
	layer:destroy()
	return total / FRAMES * 1000, writes / (FRAMES / 10), st
end

for _, mode in { "still", "pan", "zoom", "both" } do
	local parts = {}
	for _, f in files do
		local ms, w, st = run(f, mode)
		table.insert(
			parts,
			("%s %.3f ms, %.0f writes (groups %d, walls %d, towers %d)"):format(
				f:match("[^/\\]+$"),
				ms,
				w,
				st.groups,
				st.runs,
				st.towers
			)
		)
	end
	print(("%-5s sc %.1f | %s"):format(mode, SCALE, table.concat(parts, " | ")))
end
