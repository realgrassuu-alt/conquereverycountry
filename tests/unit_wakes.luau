--!nocheck
-- (ours, perf 2026-12-04) Map/UnitLayer's ship wakes after they moved into one frame placed at the map's
-- origin (each ship's bars in map px inside it; a pan moves the frame alone) and its sprites' projection
-- was written out: what reaches the screen must be what the old layer drew. The old layer (screen px
-- bars from one shared pool, MapCamera.map_to_screen per point) is reproduced here from its maths, and
-- both are compared bar for bar on screen, through moves, pans, zooms, a camera shake, new paths, ships
-- gone, a colour change and unbind. Lune's Roblox instances are real; services and modules are stand-ins.
-- A UDim's Offset is a whole number (Roblox and Lune drop the fraction, toward zero): the old bar's
-- place was one cut of its screen position, the new one is the frame's cut plus the bar's, so a bar may
-- sit 1 px from where the old one sat (as RoadLayer's rails and StructureDecor's pieces since their
-- pan frames); angles, widths and colours are the same, a length may be cut 1 px the other way.
-- Run: .bin/lune.exe run tests/unit_wakes.luau
local roblox = require("./prelude")
local luau = require("@lune/luau")
local fs = require("@lune/fs")
local Defs = require("../src/shared/Core/Defs")
local Rules = require("../src/shared/Core/Rules")
local Sprites = require("../src/shared/Assets/MapSprites")
local WakeRoute = require("../src/client/Map/WakeRoute")
local TrailBudget = require("../src/client/Map/TrailBudget")
local FrameClock = require("../src/client/Map/FrameClock")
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
	local MODS = {
		Defs = Defs,
		Rules = Rules,
		MapSprites = Sprites,
		WakeRoute = WakeRoute,
		TrailBudget = TrailBudget,
		FrameClock = FrameClock,
		AtlasReady = { watch = function() end },
	}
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
	local src = fs.readFile("src/client/Map/UnitLayer.luau")
	return luau.load(src, { debugName = "UnitLayer", environment = env })()
end

local UnitLayer = load_layer()
FrameClock.film = { t = 100, dt = 1 / 60 }

-- what a UDim keeps of an offset
local function cut(v: number): number
	return if v < 0 then math.ceil(v) else math.floor(v)
end

-- the old layer's wakes: every bar in screen px, culled by its own middle (the code before 2026-12-04)
local function old_bars(st, cam, wakes)
	local out = {}
	local k = st.map.k_lin
	local wake_w = math.max(UnitLayer.TRAIL_MIN_PX, cam.scale / k)
	for uid, u in st.units do
		if u.kind ~= Defs.U_TRANSPORT or #u.path < 2 then
			continue
		end
		local w = wakes[uid]
		if w == nil or w.path ~= u.path then
			w = { path = u.path, route = WakeRoute.build(u.path, st.map.W, k, nil) }
			wakes[uid] = w
		end
		local route = w.route
		local ux, uy, seg = WakeRoute.at(route, UnitLayer.path_done(u, st.render_tick))
		local c = st:owner_color(u.owner)
		local xs, ys = route.xs, route.ys
		local sx0, sy0 = cam:map_to_screen(xs[1], ys[1])
		for j = 1, seg do
			local sx1, sy1
			if j < seg then
				sx1, sy1 = cam:map_to_screen(xs[j + 1], ys[j + 1])
			else
				sx1, sy1 = cam:map_to_screen(ux, uy)
			end
			local half = math.abs(sx1 - sx0) + math.abs(sy1 - sy0)
			if half > 0 and cam:on_screen((sx0 + sx1) * 0.5, (sy0 + sy1) * 0.5, half * 0.5 + wake_w) then
				local dx, dy = sx1 - sx0, sy1 - sy0
				local len = math.sqrt(dx * dx + dy * dy)
				table.insert(out, {
					x = cut((sx0 + sx1) * 0.5),
					y = cut((sy0 + sy1) * 0.5),
					w = cut(math.max(len, wake_w)),
					h = cut(wake_w),
					r = if len > 0 then math.deg(math.atan2(dy, dx)) else 0,
					c = c,
				})
			end
			sx0, sy0 = sx1, sy1
		end
	end
	return out
end

-- the layer's shown wake bars, on the screen (the wake frame's place + the bar's, scaled by the frame's
-- UIScale: round 6, a zoom within a step scales the frame and writes no bar)
local function new_bars(layer)
	local out = {}
	local root = layer.root:FindFirstChild("Wakes")
	local o = root.Position
	local sc = root:FindFirstChildOfClass("UIScale")
	local k = if sc then sc.Scale else 1
	for _, f in root:GetChildren() do
		if f:IsA("GuiObject") and f.Visible then
			table.insert(out, {
				x = o.X.Offset + f.Position.X.Offset * k,
				y = o.Y.Offset + f.Position.Y.Offset * k,
				w = f.Size.X.Offset * k,
				h = f.Size.Y.Offset * k,
				r = f.Rotation,
				c = f.BackgroundColor3,
			})
		end
	end
	return out
end

-- a bar that puts a pixel on the screen (its box, half its width round it, meets the viewport)
local function on_view(b, vp)
	local hx = math.abs(math.cos(math.rad(b.r))) * b.w * 0.5 + math.abs(math.sin(math.rad(b.r))) * b.h * 0.5
	local hy = math.abs(math.sin(math.rad(b.r))) * b.w * 0.5 + math.abs(math.cos(math.rad(b.r))) * b.h * 0.5
	return b.x + hx >= 0 and b.y + hy >= 0 and b.x - hx <= vp.X and b.y - hy <= vp.Y
end

local EPS = 1e-3
local off_px, off_n = 0, 0
--- (round 6) while a zoom is within a step the bars are scaled: within this many px (else 1, and the
--- width exact)
local slack_px = 0
local function same_colour(a, b): boolean
	return math.abs(a.R - b.R) < EPS and math.abs(a.G - b.G) < EPS and math.abs(a.B - b.B) < EPS
end
local function same_bar(a, b): boolean
	local dr = math.abs(a.r - b.r) % 360
	dr = math.min(dr, 360 - dr)
	return math.abs(a.x - b.x) <= 1 + slack_px
		and math.abs(a.y - b.y) <= 1 + slack_px
		and math.abs(a.w - b.w) <= 1 + slack_px -- (a length a hair under a whole px one way, over it the other)
		and (a.h == b.h or math.abs(a.h - b.h) <= slack_px)
		and dr < 1e-3
		and same_colour(a.c, b.c)
end

-- every bar the old layer put on the screen is one the new layer shows, and the reverse
local function compare(st, cam, layer, wakes, tag)
	local vp = cam:viewport_size()
	local old, new = {}, {}
	for _, b in old_bars(st, cam, wakes) do
		if on_view(b, vp) then
			table.insert(old, b)
		end
	end
	for _, b in new_bars(layer) do
		if on_view(b, vp) then
			table.insert(new, b)
		end
	end
	local used = {}
	local missing = 0
	for _, a in old do
		local hit = false
		-- (the nearest match first: two bars of one route can lie within a pixel of each other)
		local best, best_d = nil, math.huge
		for i, b in new do
			if not used[i] and same_bar(a, b) then
				local d = math.abs(a.x - b.x) + math.abs(a.y - b.y)
				if d < best_d then
					best, best_d = i, d
				end
			end
		end
		if best ~= nil then
			used[best] = true
			hit = true
			off_n += 1
			if best_d > 0 then
				off_px += 1
			end
		end
		if not hit then
			missing += 1
		end
	end
	local extra = #new - (#old - missing)
	expect(#old > 0 or tag:find("none") ~= nil, tag .. ": wake bars on screen (" .. #old .. ")")
	expect(missing == 0 and extra == 0, ("%s: the same bars as the old layer (missing %d, extra %d)"):format(tag, missing, extra))
	return #old
end

-- the old layer's sprite places (MapCamera.map_to_screen + on_screen) against the layer's
local function compare_units(st, cam, layer, tag)
	local k = st.map.k_lin
	local px = math.max(UnitLayer.MIN_PX, math.round(UnitLayer.UNIT_SIZE / k * cam.scale))
	local cars_shown = cam.scale / k * UnitLayer.DEVICE_RATIO >= UnitLayer.CARS_MIN_ZOOM
	local want = {}
	local picks = {}
	for uid, u in st.units do
		if u.kind == Defs.U_TRUCK and cars_shown then
			local done = UnitLayer.path_done(u, st.render_tick)
			for j = UnitLayer.TRAIN_CARRIAGES + 1, 1, -1 do
				local x, y = cam:map_to_screen(UnitLayer.path_uv(st, u, done - j * UnitLayer.TRAIN_SPACING / k))
				if cam:on_screen(x, y, px) then
					want[uid * 16 + j] = { math.round(x), math.round(y) }
				end
			end
		end
		local mu, mv
		if u.kind == Defs.U_TRANSPORT then
			local w = layer._wakes[uid]
			mu, mv = w.x, w.y
		else
			mu, mv = UnitLayer.unit_uv(st, u, st.render_tick)
		end
		local x, y = cam:map_to_screen(mu, mv)
		if cam:on_screen(x, y, px) then
			want[uid * 16] = { math.round(x), math.round(y) }
			if u.kind == Defs.U_TRANSPORT or u.kind == Defs.U_WARSHIP then
				picks[uid] = roblox.Vector2.new(x, y)
			end
		end
	end
	-- (round 6: a sprite sits in the sprites' frame, at the map's origin in whole px, at its own place in
	-- map px: within 1 px of the old screen place)
	local o = layer.root.Sprites.Position
	local ok, n = true, 0
	for key, p in want do
		n += 1
		local s = layer._sprites[key]
		if s == nil or math.abs(o.X.Offset + s.x - p[1]) > 1 or math.abs(o.Y.Offset + s.y - p[2]) > 1 then
			ok = false
		end
	end
	for key in layer._sprites do
		if want[key] == nil then
			ok = false
		end
	end
	for uid, v in picks do
		local gx, gy = layer._sx[uid], layer._sy[uid]
		if gx == nil or math.abs(gx - v.X) > EPS or math.abs(gy - v.Y) > EPS then
			ok = false
		end
	end
	for uid in layer._sx do
		if picks[uid] == nil then
			ok = false
		end
	end
	expect(ok, ("%s: unit sprites where the old projection put them (%d)"):format(tag, n))
end

-- ---------------------------------------------------------------------------------------------
-- A sea of 600 x 400 tiles, ships sailing long bent routes, a warship and a train
-- ---------------------------------------------------------------------------------------------
local W, H = 600, 400
local function tile(x, y)
	return y * W + x
end
-- a path tile by tile through the given corners
local function path_of(corners)
	local p = { tile(corners[1][1], corners[1][2]) }
	for i = 2, #corners do
		local x, y = corners[i - 1][1], corners[i - 1][2]
		local tx, ty = corners[i][1], corners[i][2]
		while x ~= tx or y ~= ty do
			if x ~= tx then
				x += if tx > x then 1 else -1
			end
			if y ~= ty then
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
	[3] = roblox.Color3.fromRGB(90, 200, 120),
}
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
	local_owner = 1,
}
function st.owner_color(_, id)
	return colours[id] or roblox.Color3.new(0.6, 0.6, 0.6)
end
function st.tile_owner()
	return 0
end
local function ship(uid, owner, corners, start, tpt)
	st.units[uid] = {
		uid = uid,
		kind = Defs.U_TRANSPORT,
		owner = owner,
		path = path_of(corners),
		start_tick = start,
		ticks_per_tile_x100 = tpt,
	}
end
ship(1, 1, { { 40, 40 }, { 160, 40 }, { 220, 120 }, { 220, 260 }, { 380, 300 } }, 0, 60)
ship(2, 2, { { 500, 30 }, { 420, 110 }, { 300, 110 }, { 300, 200 } }, 20, 45)
ship(3, 3, { { 100, 350 }, { 260, 350 }, { 330, 280 }, { 560, 280 }, { 560, 120 } }, -200, 80)
ship(4, 1, { { 10, 200 }, { 90, 200 } }, 50, 100) -- (starts later: no wake at first)
st.units[5] = { uid = 5, kind = Defs.U_WARSHIP, owner = 2, path = { tile(250, 150) }, prev_tile = tile(249, 150), move_tick = 0 }
st.units[6] = {
	uid = 6,
	kind = Defs.U_TRUCK,
	owner = 3,
	path = path_of({ { 120, 100 }, { 200, 100 }, { 200, 180 } }),
	start_tick = 0,
	ticks_per_tile_x100 = 30,
}

local cam = MapCamera.new(nil, st.map)
local function view(cu, cv, s)
	cam.cu, cam.cv, cam.scale = cu, cv, s
	cam.version += 1
end
local parent = roblox.Instance.new("Frame")
local layer = UnitLayer.new(parent, { rig = cam })
layer:bind(st)
local wakes = {}
local function frame(rt)
	st.render_tick = rt
	st.tick = math.floor(rt)
	FrameClock.film.t += 1 / 60
	layer:tick(1 / 60)
end

-- the whole map in view, ships part way
view(W / 2, H / 2, cam:min_scale())
frame(80)
compare(st, cam, layer, wakes, "whole map, tick 80")
compare_units(st, cam, layer, "whole map, tick 80")

-- ships sail on (new route points pass, the last bar grows)
for rt = 81, 140, 3.7 do
	frame(rt)
end
compare(st, cam, layer, wakes, "sailing, tick ~140")
compare_units(st, cam, layer, "sailing, tick ~140")

-- zoomed in on ship 1's corner, cars shown
view(200, 100, 6)
frame(141)
compare(st, cam, layer, wakes, "zoom 6 at (200, 100)")
compare_units(st, cam, layer, "zoom 6 at (200, 100)")

-- a pan alone (the ships do not move): only the wake frame moves
local before = {}
for _, f in layer.root.Wakes:GetChildren() do
	if f:IsA("GuiObject") then
		before[f] = { f.Position, f.Size, f.Rotation, f.Visible }
	end
end
local p0 = layer.root.Wakes.Position
view(212.5, 93.25, 6)
frame(141)
local still = true
for _, f in layer.root.Wakes:GetChildren() do
	local b = before[f]
	if b ~= nil and f.Visible and b[4] and (b[1] ~= f.Position or b[2] ~= f.Size or b[3] ~= f.Rotation) then
		still = false
	end
end
expect(still and layer.root.Wakes.Position ~= p0, "a pan moves the wake frame, not its bars")
compare(st, cam, layer, wakes, "after the pan")
compare_units(st, cam, layer, "after the pan")

-- (round 6) a pinch within a step: the wakes' frame scales and no bar of a still ship is written; once
-- the view stops, every bar is where the old layer put it
local zb = {}
for _, f in layer.root.Wakes:GetChildren() do
	if f:IsA("GuiObject") then
		zb[f] = { f.Position, f.Size }
	end
end
local zoom_still = true
slack_px = 1.2
for i = 1, 4 do
	view(212.5, 93.25, 6 * (1 + 0.025 * i))
	frame(141)
	compare(st, cam, layer, wakes, ("pinch frame %d (scaled)"):format(i))
	compare_units(st, cam, layer, ("pinch frame %d"):format(i))
end
for _, f in layer.root.Wakes:GetChildren() do
	local b = zb[f]
	if f:IsA("GuiObject") and f.Visible and b ~= nil and (b[1] ~= f.Position or b[2] ~= f.Size) then
		zoom_still = false
	end
end
expect(zoom_still, "a zoom within a step writes no wake bar (the ships stand still)")
expect(math.abs(layer.root.Wakes.UIScale.Scale - 6.6 / 6) < 1e-6, "the wakes' UIScale is the zoom / the bars' scale")
slack_px = 0
frame(141) -- (the view stopped: written again at its own scale)
expect(layer.root.Wakes.UIScale.Scale == 1, "at rest the wakes' UIScale is 1")
compare(st, cam, layer, wakes, "pinch over, at rest")
compare_units(st, cam, layer, "pinch over, at rest")
view(212.5, 93.25, 6)
frame(141)

-- the title's drift: many small pans with the ships moving
for i = 1, 40 do
	view(212.5 + i * 0.37, 93.25 - i * 0.11, 6)
	frame(141 + i * 0.25)
end
compare(st, cam, layer, wakes, "drifting 40 frames")
compare_units(st, cam, layer, "drifting 40 frames")

-- a camera shake (the anchor moves)
cam._shake = 1
cam._shake_px = roblox.Vector2.new(7, -4)
cam.version += 1
frame(151.5)
compare(st, cam, layer, wakes, "shaking")
compare_units(st, cam, layer, "shaking")
cam._shake = 0
cam._shake_px = roblox.Vector2.zero
cam.version += 1

-- a view where some ships' routes are wholly off the screen, then back
view(560, 40, 9)
frame(152)
compare(st, cam, layer, wakes, "zoom 9 at the top right")
view(250, 200, 2.5)
frame(153)
compare(st, cam, layer, wakes, "back to zoom 2.5")
compare_units(st, cam, layer, "back to zoom 2.5")

-- a ship given a new path, a ship gone, an owner's colour changed
st.units[2].path = path_of({ { 300, 200 }, { 300, 320 }, { 450, 320 } })
st.units[2].start_tick = 150
st.units[3] = nil
colours[1] = roblox.Color3.fromRGB(240, 200, 40)
frame(190)
compare(st, cam, layer, wakes, "new path, ship gone, new colour")
compare_units(st, cam, layer, "new path, ship gone, new colour")
local kept = #layer._wake_free
expect(kept > 0 and kept <= UnitLayer.POOL_SPARE, "a gone ship's bars wait for reuse (" .. kept .. ")")

-- every ship at its journey's end
frame(2000)
compare(st, cam, layer, wakes, "journeys over")

-- a zoom far out on a phone-size screen
cam._vp = roblox.Vector2.new(844, 390)
cam._a_vp = nil
view(300, 200, 1.1)
frame(2001)
compare(st, cam, layer, wakes, "phone screen, zoom 1.1")
compare_units(st, cam, layer, "phone screen, zoom 1.1")

-- unbind: nothing shown
layer:unbind()
local shown = 0
for _, f in layer.root.Wakes:GetChildren() do
	if f:IsA("GuiObject") and f.Visible then
		shown += 1
	end
end
expect(shown == 0, "unbind hides every wake bar")
expect(#layer.root.Wakes:GetChildren() <= UnitLayer.POOL_SPARE + 1, "unbind keeps at most POOL_SPARE bars (and the UIScale)")

print(("(bars a pixel from the old place: %d of %d)"):format(off_px, off_n))
print(("%d/%d passed"):format(total - fails, total))
if fails > 0 then
	print(("%d failed"):format(fails))
end
