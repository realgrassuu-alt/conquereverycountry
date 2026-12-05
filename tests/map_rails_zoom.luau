--!nocheck
-- (ours, perf 2026-12-04 round 6) Map/RoadLayer's rails after a zoom stopped rewriting them: the rails sit
-- in their frame where they are at the scale they were laid out at, and the frame's UIScale takes them to
-- the camera's; crossing a ZOOM_STEP, or the view coming to rest, lays them out again. What reaches the
-- screen must be what the old layer drew (every rail at the camera's scale, placed on every zoom frame),
-- reproduced here from its maths: at rest exactly; while zooming within about a pixel (a UDim's Offset is
-- a whole number: a place cut at the layout's scale, then scaled, can land up to a scale step of a px from
-- one cut at this scale) and the fade within half an ALPHA_STEP. And a zoom inside a step writes no rail.
-- Run: .bin/lune.exe run tests/map_rails_zoom.luau
local roblox = require("./prelude")
local luau = require("@lune/luau")
local fs = require("@lune/fs")
local Rules = require("../src/shared/Core/Rules")
local RailArt = require("../src/shared/Assets/RailArt")
local MapSurface = require("../src/client/Map/MapSurface")
local MapCamera = require("../src/client/Map/MapCamera")

local fails, total = 0, 0
local function expect(cond: any, what: string)
	total += 1
	if cond then
		print("  ok   " .. what)
	else
		fails += 1
		print("FAIL " .. what)
	end
end

local function load_layer()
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
	local src = fs.readFile("src/client/Map/RoadLayer.luau")
	return luau.load(src, { debugName = "RoadLayer", environment = env })()
end

local RoadLayer = load_layer()
RoadLayer.DEVICE_RATIO = 1.0

-- what a UDim keeps of an offset
local function cut(v: number): number
	return if v < 0 then math.ceil(v) else math.floor(v)
end

-- ---------------------------------------------------------------------------------------------
-- A 600 x 400 map, railroads of straight stretches and staircases, three owners' land
-- ---------------------------------------------------------------------------------------------
local W, H = 600, 400
local function tile(x, y)
	return y * W + x
end
local function path_of(corners, stairs)
	local p = { tile(corners[1][1], corners[1][2]) }
	for i = 2, #corners do
		local x, y = corners[i - 1][1], corners[i - 1][2]
		local tx, ty = corners[i][1], corners[i][2]
		while x ~= tx or y ~= ty do
			-- (a staircase: one step along x, then one along y, as the sim's rail search lays them)
			if x ~= tx and (not stairs or y == ty or (math.abs(tx - x) >= math.abs(ty - y))) then
				x += if tx > x then 1 else -1
			elseif y ~= ty then
				y += if ty > y then 1 else -1
			end
			table.insert(p, tile(x, y))
		end
	end
	return p
end
local colours = {
	[1] = roblox.Color3.fromRGB(70, 130, 220),
	[2] = roblox.Color3.fromRGB(220, 80, 60),
	[3] = roblox.Color3.fromRGB(240, 240, 235),
}
local st = {
	map = { W = W, H = H, N = W * H, k_lin = 1 },
	roads = {
		[1] = { tiles = path_of({ { 40, 40 }, { 200, 40 }, { 200, 160 } }, false) },
		[2] = { tiles = path_of({ { 220, 60 }, { 330, 170 }, { 420, 170 } }, true) },
		[3] = { tiles = path_of({ { 100, 300 }, { 150, 250 }, { 300, 330 }, { 500, 120 } }, true) },
		[4] = { tiles = path_of({ { 510, 20 }, { 510, 380 } }, false) },
	},
	local_owner = 1,
}
function st.owner_color(_, id)
	return colours[id] or roblox.Color3.new(0.6, 0.6, 0.6)
end
function st.tile_owner(_, t)
	local x, y = t % W, t // W
	if x < 200 and y < 200 then
		return 1
	elseif x >= 300 then
		return 2
	elseif y >= 250 then
		return 3
	end
	return 0
end

-- the old layer at the camera's scale (its maths before round 6), the rails a viewport shows
local function luminance(c)
	return 0.299 * c.R + 0.587 * c.G + 0.114 * c.B
end
local function old_rails(cam)
	local out = {}
	local k = st.map.k_lin
	local s = cam.scale
	local ax, ay = cam:anchor()
	local ox, oy = math.round(ax - cam.cu * s), math.round(ay - cam.cv * s)
	local zoom = s / k * RoadLayer.device_ratio()
	local a = math.clamp((zoom - (RoadLayer.MIN_ZOOM - RoadLayer.FADE_RANGE)) / RoadLayer.FADE_RANGE, 0, 1)
	if a <= 0.01 then
		return out, a
	end
	local mine = if luminance(st:owner_color(1)) > RoadLayer.LIGHT_ABOVE then RoadLayer.DARK else RoadLayer.LIGHT
	local function col_of(t)
		local own = st:tile_owner(t)
		if own == 0 then
			return RoadLayer.UNOWNED
		elseif own == 1 then
			return mine
		end
		local c = st:owner_color(own)
		return roblox.Color3.new(MapSurface.darken(c.R, c.G, c.B, RoadLayer.BORDER_DARKEN))
	end
	if zoom >= RoadLayer.DETAIL_ZOOM then
		for _, r in st.roads do
			for _, pc in ipairs(RoadLayer.build_pieces(r.tiles, W, RoadLayer.RUN_MAX)) do
				local tw, th = pc.x1 - pc.x0 + 1, pc.y1 - pc.y0 + 1
				table.insert(out, {
					x = ox + cut(pc.mu * s),
					y = oy + cut(pc.mv * s),
					w = cut(tw * s),
					h = cut(th * s),
					r = 0,
					c = col_of(pc.mid),
					a = a,
					img = RailArt[({ "h", "v", "tl", "tr", "bl", "br" })[pc.kind]],
				})
			end
		end
		return out, a
	end
	local thick = RoadLayer.THICKNESS * s / k
	local line_a = a
	if thick < 1 then
		line_a = a * thick
		thick = 1
	end
	for _, r in st.roads do
		for _, run in ipairs(RoadLayer.build_runs(r.tiles, W, RoadLayer.RUN_MAX)) do
			table.insert(out, {
				x = ox + cut(run.mu * s),
				y = oy + cut(run.mv * s),
				w = cut(run.lm * s + thick),
				h = cut(thick),
				r = run.rot,
				c = col_of(run.mid),
				a = line_a,
			})
		end
	end
	return out, line_a
end

-- the layer's shown rails on the screen (the frame's place + the rail's, scaled by the frame's UIScale)
local function new_rails(layer)
	local out = {}
	local pan = layer.root:FindFirstChild("Pan")
	local o = pan.Position
	local sc = pan:FindFirstChildOfClass("UIScale")
	local k = if sc then sc.Scale else 1
	for _, f in pan:GetChildren() do
		if f:IsA("GuiObject") and f.Visible then
			table.insert(out, {
				x = o.X.Offset + f.Position.X.Offset * k,
				y = o.Y.Offset + f.Position.Y.Offset * k,
				w = f.Size.X.Offset * k,
				h = f.Size.Y.Offset * k,
				r = f.Rotation,
				c = if f:IsA("ImageLabel") then f.ImageColor3 else f.BackgroundColor3,
				a = 1 - (if f:IsA("ImageLabel") then f.ImageTransparency else f.BackgroundTransparency),
				img = if f:IsA("ImageLabel") then f.Image else nil,
			})
		end
	end
	return out
end

local function on_view(b, vp)
	local hx = math.abs(math.cos(math.rad(b.r))) * b.w * 0.5 + math.abs(math.sin(math.rad(b.r))) * b.h * 0.5
	local hy = math.abs(math.sin(math.rad(b.r))) * b.w * 0.5 + math.abs(math.cos(math.rad(b.r))) * b.h * 0.5
	return b.x + hx >= 0 and b.y + hy >= 0 and b.x - hx <= vp.X and b.y - hy <= vp.Y
end

local EPS = 1e-3
local function same_colour(a, b)
	return math.abs(a.R - b.R) < EPS and math.abs(a.G - b.G) < EPS and math.abs(a.B - b.B) < EPS
end

-- every rail the old layer put on the screen is one the new layer shows (within `px` and `da`), and the
-- reverse (a new one off the viewport is allowed: the layout draws PAN_SLACK past it)
local function compare(cam, layer, tag, px, da)
	local vp = cam:viewport_size()
	local old = {}
	for _, b in (old_rails(cam)) do
		if on_view(b, vp) then
			table.insert(old, b)
		end
	end
	local new = new_rails(layer)
	local used = {}
	local missing = 0
	for _, a in old do
		local best, best_d = nil, math.huge
		for i, b in new do
			local dr = math.abs(a.r - b.r) % 360
			dr = math.min(dr, 360 - dr)
			if
				not used[i]
				and math.abs(a.x - b.x) <= px
				and math.abs(a.y - b.y) <= px
				and math.abs(a.w - b.w) <= px
				and math.abs(a.h - b.h) <= px
				and dr < 1e-3
				and same_colour(a.c, b.c)
				and math.abs(a.a - b.a) <= da + 1e-6
				and a.img == b.img
			then
				local d = math.abs(a.x - b.x) + math.abs(a.y - b.y)
				if d < best_d then
					best, best_d = i, d
				end
			end
		end
		if best ~= nil then
			used[best] = true
		else
			missing += 1
		end
	end
	local extra = 0
	for i, b in new do
		if not used[i] and on_view(b, vp) then
			extra += 1
		end
	end
	expect(#old > 0 or tag:find("none") ~= nil, tag .. ": rails on screen (" .. #old .. ")")
	expect(missing == 0 and extra == 0, ("%s: the old layer's rails (missing %d, extra %d)"):format(tag, missing, extra))
end

-- what every shown rail was last given (to tell which a frame wrote)
local function snapshot(layer)
	local m = {}
	for _, f in layer.root.Pan:GetChildren() do
		if f:IsA("GuiObject") then
			m[f] = { f.Position, f.Size, f.Visible, f.Rotation }
		end
	end
	return m
end
local function untouched(layer, before)
	for _, f in layer.root.Pan:GetChildren() do
		local b = before[f]
		if f:IsA("GuiObject") and f.Visible and (b == nil or b[1] ~= f.Position or b[2] ~= f.Size or not b[3]) then
			return false
		end
	end
	return true
end

local cam = MapCamera.new(nil, st.map)
local function view(cu, cv, s)
	cam.cu, cam.cv, cam.scale = cu, cv, s
	cam.version += 1
end
local parent = roblox.Instance.new("Frame")
local layer = RoadLayer.new(parent, { rig = cam })
layer:bind(st)
local function frame()
	layer:tick(1 / 60)
end

-- at rest, zoomed in on the lines (opaque)
view(260, 160, 4)
frame()
frame() -- (still: laid out at this scale)
compare(cam, layer, "rest, scale 4", 0, 0)

-- a pinch out inside one step: the frame's scale moves, no rail is written
local before = snapshot(layer)
for i = 1, 5 do
	view(260 + i * 0.3, 160, 4 * (1 + 0.02 * i))
	frame()
	compare(cam, layer, ("zooming out, frame %d"):format(i), 1.2, 0)
end
expect(untouched(layer, before), "a zoom within a step writes no rail (only the frame and its UIScale)")
expect(math.abs(layer.root.Pan.UIScale.Scale - 4.4 / 4) < 1e-6, "the frame's UIScale is the camera's scale / the layout's")

-- the view stops: laid out again at its own scale, exactly the old picture
frame()
compare(cam, layer, "stopped after the pinch", 0, 0)
expect(layer.root.Pan.UIScale.Scale == 1, "at rest the UIScale is 1 again")

-- a long pinch in: steps crossed (laid out again), always within a px
for i = 1, 30 do
	view(260 - i * 0.5, 160 + i * 0.2, 4.4 * (1.04 ^ i))
	frame()
	if i % 6 == 0 then
		compare(cam, layer, ("pinch in, frame %d (scale %.2f)"):format(i, cam.scale), 1.2, 0)
	end
end
frame()
compare(cam, layer, "stopped zoomed in (the detailed track)", 0, 0)

-- zoomed out into the fade: while zooming the fade lags by under half a step, at rest it is exact
view(260, 200, 2.2)
frame()
frame()
compare(cam, layer, "rest in the fade, scale 2.2", 0, 0)
for i = 1, 12 do
	view(260, 200, 2.2 * (0.985 ^ i))
	frame()
	compare(cam, layer, ("fading while zooming out, frame %d"):format(i), 1.2, RoadLayer.ALPHA_STEP * 0.5)
end
frame()
compare(cam, layer, "stopped in the fade", 0, 0)

-- a pan alone: only the frame moves
before = snapshot(layer)
local p0 = layer.root.Pan.Position
view(262.5, 201.25, cam.scale)
frame()
expect(untouched(layer, before) and layer.root.Pan.Position ~= p0, "a small pan moves the frame, not its rails")
frame()
compare(cam, layer, "after the pan", 0, 0)

-- a long pan (new rails come into view), then far out (none)
for i = 1, 20 do
	view(262.5 + i * 8, 201.25 - i * 3, cam.scale)
	frame()
end
frame()
compare(cam, layer, "after a long pan", 0, 0)
view(300, 200, 0.8)
frame()
frame()
compare(cam, layer, "far out: none", 0, 0)

-- unbind: nothing shown
layer:unbind()
local shown = 0
for _, f in layer.root.Pan:GetChildren() do
	if f:IsA("GuiObject") and f.Visible then
		shown += 1
	end
end
expect(shown == 0, "unbind hides every rail")

print(("%d / %d passed"):format(total - fails, total))
if fails > 0 then
	error(("%d failed"):format(fails))
end
