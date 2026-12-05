--!nocheck
-- Q (perf round 6): Map/RoadLayer's cost while the camera stands still, pans or pinches, for one or more
-- versions of the layer file (old vs new), with Lune's Roblox instances. A 2000 x 1000 map with ~280
-- railroads (late World), a 1429 x 1004 view.
-- Run: .bin/lune.exe run tools/perf/q_roads_bench.luau [file ...] [--frames=N]
-- Prints, per mode and file: Lua ms a frame, rails written a frame (Position / Size / Visible /
-- transparency changes, sampled every 10th frame) and the share of frames that wrote any rail.
local roblox = require("../../tests/prelude")
local luau = require("@lune/luau")
local fs = require("@lune/fs")
local process = require("@lune/process")
local Rules = require("../../src/shared/Core/Rules")
local RailArt = require("../../src/shared/Assets/RailArt")
local MapSurface = require("../../src/client/Map/MapSurface")
local MapCamera = require("../../src/client/Map/MapCamera")

local files, FRAMES = {}, 600
for _, a in process.args do
	local f = string.match(a, "^%-%-frames=(%d+)$")
	if f then
		FRAMES = tonumber(f)
	else
		table.insert(files, a)
	end
end
if #files == 0 then
	files = { "src/client/Map/RoadLayer.luau" }
end

local function load_layer(path)
	local MODS = { Rules = Rules, RailArt = RailArt, MapSurface = MapSurface }
	local function marker(name)
		local m = { __mod = name }
		function m.WaitForChild(_, n)
			return marker(n)
		end
		return m
	end
	local env = setmetatable({
		game = {
			GetService = function(_, name)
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
		Enum = roblox.Enum,
	}, { __index = getfenv(1) })
	local L = luau.load(fs.readFile(path), { debugName = "RoadLayer", environment = env })()
	L.DEVICE_RATIO = 1.0
	return L
end

local W, H = 2000, 1000
local function tile(x, y)
	return y * W + x
end
-- (a small LCG: Lune has no Random)
local seed = 7
local function rand(a, b)
	seed = (seed * 1103515245 + 12345) % 2147483648
	return a + seed % (b - a + 1)
end
local roads = {}
for i = 1, 280 do
	-- a staircase railroad between two cities 20-90 tiles apart, round (1300, 300)
	local x, y = rand(1000, 1600), rand(120, 480)
	local tx, ty = x + rand(-90, 90), y + rand(-60, 60)
	local p = { tile(x, y) }
	while x ~= tx or y ~= ty do
		if x ~= tx and (y == ty or math.abs(tx - x) >= math.abs(ty - y)) then
			x += if tx > x then 1 else -1
		else
			y += if ty > y then 1 else -1
		end
		table.insert(p, tile(x, y))
	end
	roads[i] = { tiles = p }
end
local colours = {}
for i = 1, 8 do
	colours[i] = roblox.Color3.fromHSV(i / 8, 0.6, 0.85)
end
local st = { map = { W = W, H = H, N = W * H, k_lin = 1 }, roads = roads, local_owner = 1 }
function st.owner_color(_, id)
	return colours[id] or roblox.Color3.new(0.6, 0.6, 0.6)
end
function st.tile_owner(_, t)
	return 1 + (t % W) // 250 % 8
end

local function props(pan)
	local m = {}
	for _, f in pan:GetChildren() do
		if f:IsA("GuiObject") then
			m[f] = { f.Position, f.Size, f.Visible, if f:IsA("ImageLabel") then f.ImageTransparency else f.BackgroundTransparency }
		end
	end
	return m
end
local function writes(a, b)
	local n = 0
	for f, v in b do
		local u = a[f]
		if u == nil then
			n += 1
		else
			for i = 1, 4 do
				if u[i] ~= v[i] then
					n += 1
				end
			end
		end
	end
	return n
end

local function run(path, mode)
	local RoadLayer = load_layer(path)
	local cam = MapCamera.new(nil, st.map)
	cam._vp = roblox.Vector2.new(1429, 1004)
	local function view(cu, cv, s)
		cam.cu, cam.cv, cam.scale = cu, cv, s
		cam.version += 1
	end
	local layer = RoadLayer.new(roblox.Instance.new("Frame"), { rig = cam })
	layer:bind(st)
	local SC = if mode == "zoom8" then 8 else 2.5
	view(1295, 286, SC)
	for _ = 1, 5 do
		layer:tick(1 / 60)
	end
	local pan = layer.root:FindFirstChild("Pan")
	local total, w, sampled, wrote = 0, 0, 0, 0
	local t = 0
	for f = 1, FRAMES do
		t += 1 / 60
		if mode == "pan" then
			view(1295 + 60 * math.sin(t * 0.7), 286 + 30 * math.cos(t * 0.7), SC)
		elseif mode == "zoom" or mode == "zoom8" then
			view(1295, 286, SC * math.exp(0.6 * math.sin(t * 1.3)))
		end
		local a = if f % 10 == 0 then props(pan) else nil
		local t0 = os.clock()
		layer:tick(1 / 60)
		total += os.clock() - t0
		if a ~= nil then
			local n = writes(a, props(pan))
			w += n
			sampled += 1
			if n > 0 then
				wrote += 1
			end
		end
	end
	layer:destroy()
	return total / FRAMES * 1000, w / sampled, wrote / sampled
end

for _, mode in { "still", "pan", "zoom", "zoom8" } do
	local parts = {}
	for _, f in files do
		local ms, w, share = run(f, mode)
		table.insert(parts, ("%s %.3f ms, %.0f writes, %.0f%% frames writing"):format(f:match("[^/\\]+$"), ms, w, share * 100))
	end
	print(("%-6s | %s"):format(mode, table.concat(parts, " | ")))
end
