--!nocheck
-- (agent Q, perf round 6) Map/UnitLayer's tick in Lune, two versions side by side: a late World match's
-- units (130 transports, 300 trade ships, 30 warships, 20 trains on long routes over a 2000 x 1000 map)
-- under a camera that stands still, pans, zooms (a pinch) and drifts, at a gameplay zoom. Script side
-- only (Roblox's layout is not here); Lune has no native code, so phones' proportions more than a PC's.
--   .bin/lune.exe run tools/perf/q_units_bench.luau [old.luau] [new.luau] [--scale=2.5] [--frames=600]
local process = require("@lune/process")
local roblox = require("../../tests/prelude")
local luau = require("@lune/luau")
local fs = require("@lune/fs")
local Defs = require("../../src/shared/Core/Defs")
local Rules = require("../../src/shared/Core/Rules")
local Sprites = require("../../src/shared/Assets/MapSprites")
local WakeRoute = require("../../src/client/Map/WakeRoute")
local TrailBudget = require("../../src/client/Map/TrailBudget")
local FrameClock = require("../../src/client/Map/FrameClock")
local MapCamera = require("../../src/client/Map/MapCamera")

local files, scale, frames = {}, 2.5, 600
for _, a in process.args do
	local k, v = string.match(a, "^%-%-([%w_]+)=(.*)$")
	if k == "scale" then
		scale = tonumber(v) or scale
	elseif k == "frames" then
		frames = tonumber(v) or frames
	elseif k == nil then
		table.insert(files, a)
	end
end
if #files == 0 then
	files = { "src/client/Map/UnitLayer.luau" }
end

-- Fake instances: property writes are counted and stored, nothing else (Lune's real ones cost far more
-- than Roblox's; the count is what Roblox has to lay out again)
local writes = 0
local FakeMeta = {}
FakeMeta.__index = function(t, k)
	local raw = rawget(t, "_p")
	local v = raw[k]
	if v ~= nil then
		return v
	end
	if k == "Destroy" then
		return function() end
	elseif k == "FindFirstChildOfClass" or k == "FindFirstChild" then
		return function(self, name)
			for _, c in rawget(self, "_c") do
				if c._p.ClassName == name or c._p.Name == name then
					return c
				end
			end
			return nil
		end
	elseif k == "GetChildren" then
		return function(self)
			return rawget(self, "_c")
		end
	end
	return nil
end
FakeMeta.__newindex = function(t, k, v)
	writes += 1
	if k == "Parent" and v ~= nil then
		table.insert(rawget(v, "_c"), t)
	end
	rawget(t, "_p")[k] = v
end
local FakeInstance = {
	new = function(class)
		return setmetatable({ _p = { ClassName = class, Visible = true }, _c = {} }, FakeMeta)
	end,
}

local function load(path)
	local MODS = {
		Defs = Defs,
		Rules = Rules,
		MapSprites = Sprites,
		WakeRoute = WakeRoute,
		TrailBudget = TrailBudget,
		FrameClock = FrameClock,
		AtlasReady = { watch = function(_, cb) cb() end },
	}
	local function marker(name)
		local m = { __mod = name }
		function m.WaitForChild(_, n)
			return marker(n)
		end
		return m
	end
	local env = setmetatable({
		game = { GetService = function(_, n) return marker(n) end },
		script = { Parent = marker("Map") },
		require = function(m) return MODS[m.__mod] end,
		Instance = FakeInstance,
		UDim2 = roblox.UDim2,
		UDim = roblox.UDim,
		Vector2 = roblox.Vector2,
		Color3 = roblox.Color3,
		Enum = roblox.Enum,
	}, { __index = getfenv(1) })
	return luau.load(fs.readFile(path), { debugName = path, environment = env })()
end
FrameClock.film = { t = 100, dt = 1 / 60 }

local W, H = 2000, 1000
local seed = 12345
local function rnd(a, b)
	seed = (seed * 1103515245 + 12345) % 2147483648
	return a + (seed % (b - a + 1))
end
local function path_from(x, y, legs)
	local p = { y * W + x }
	for _ = 1, legs do
		local dx, dy = rnd(-1, 1), rnd(-1, 1)
		if dx == 0 and dy == 0 then
			dx = 1
		end
		for _ = 1, rnd(20, 140) do
			local nx, ny = x + dx, y + dy
			if nx < 1 or ny < 1 or nx > W - 2 or ny > H - 2 then
				break
			end
			x, y = nx, ny
			table.insert(p, y * W + x)
		end
	end
	return p
end
local function make_state()
	seed = 12345
	local st = {
		map = { W = W, H = H, N = W * H, k_lin = 1 },
		rules = Rules,
		units = {},
		nukes = {},
		shells = {},
		sam_missiles = {},
		structures = {},
		tick = 0,
		render_tick = 0,
		local_owner = 0,
	}
	local cols = {}
	for i = 1, 40 do
		cols[i] = roblox.Color3.fromHSV(i / 40, 0.6, 0.9)
	end
	function st.owner_color(_, id)
		return cols[id % 40 + 1]
	end
	function st.tile_owner()
		return 0
	end
	for uid = 1, 130 do
		local p = path_from(rnd(100, 1900), rnd(100, 900), rnd(2, 6))
		local tpt = rnd(150, 300)
		st.units[uid] = { uid = uid, kind = Defs.U_TRANSPORT, owner = rnd(1, 40), path = p, start_tick = -rnd(0, #p * tpt // 100), ticks_per_tile_x100 = tpt }
	end
	for uid = 131, 430 do
		local p = path_from(rnd(100, 1900), rnd(100, 900), rnd(1, 3))
		st.units[uid] = { uid = uid, kind = Defs.U_TRADE, owner = rnd(1, 40), path = p, start_tick = -rnd(0, 400), ticks_per_tile_x100 = rnd(150, 300) }
	end
	for uid = 431, 460 do
		local t = rnd(100, 900) * W + rnd(100, 1900)
		st.units[uid] = { uid = uid, kind = Defs.U_WARSHIP, owner = rnd(1, 40), path = { t }, prev_tile = t - 1, move_tick = 0 }
	end
	for uid = 461, 480 do
		local p = path_from(rnd(100, 1900), rnd(100, 900), rnd(2, 4))
		st.units[uid] = { uid = uid, kind = Defs.U_TRUCK, owner = rnd(1, 40), path = p, start_tick = -rnd(0, 200), ticks_per_tile_x100 = 60 }
	end
	return st
end

local function run(path, mode)
	local L = load(path)
	local st = make_state()
	local cam = MapCamera.new(nil, st.map)
	cam._vp = roblox.Vector2.new(1429, 1004)
	cam._a_vp = nil
	cam.scale = scale
	cam.cu, cam.cv = 1000, 500
	local layer = L.new(FakeInstance.new("Frame"), { rig = cam })
	layer:bind(st)
	-- (warm up: pools, routes)
	for f = 1, 30 do
		st.render_tick = f / 6
		cam.version += 1
		layer:tick(1 / 60)
	end
	writes = 0
	local t0 = os.clock()
	for f = 1, frames do
		st.render_tick = 5 + f / 6
		FrameClock.film.t += 1 / 60
		if mode == "pan" then
			cam.cu = 1000 + 60 * math.sin(f * 0.012)
			cam.cv = 500 + 30 * math.cos(f * 0.012)
			cam.version += 1
		elseif mode == "zoom" then
			cam.scale = scale * math.exp(0.6 * math.sin(f * 0.022))
			cam.version += 1
		end
		layer:tick(1 / 60)
	end
	return (os.clock() - t0) * 1000 / frames, writes / frames
end
for _, mode in { "still", "pan", "zoom" } do
	local parts = {}
	for _, f in files do
		local ms, w = run(f, mode)
		table.insert(parts, ("%s %.3f ms, %.0f writes"):format(f:match("[^/\\]+$"), ms, w))
	end
	print(("%-6s a frame: %s"):format(mode, table.concat(parts, "  |  ")))
end
