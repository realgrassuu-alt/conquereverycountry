-- What the local player's border costs the client, for a big nation late in a match: UI/BorderTracker
-- (bind, the 400 ms neighbour refresh, the per-tick tile changes) and Map/FrontLayer's front scan (every
-- 200 ms while an attack runs). A bot match runs `minutes`, the nation with the most land becomes the
-- "local player", then each piece is timed `reps` times. Lune has no native code: Roblox runs these
-- files with --!native, so its numbers are lower, but before / after compare.
--
--   .bin/lune.exe run tools/perf/border_bench.luau [--minutes=14] [--map=world] [--seed=1] [--reps=20]
local process = require("@lune/process")

local Defs = require("../../src/shared/Core/Defs")
local Rules = require("../../src/shared/Core/Rules")
local WorldMap = require("../../src/shared/Core/WorldMap")
local GameState = require("../../src/shared/Core/GameState")
local Sim = require("../../src/shared/Core/Sim")
local BorderTracker = require("../../src/client/UI/BorderTracker")
local FrontScan = require("../../src/client/Map/FrontScan")

local minutes, map_id, seed, reps = 14, "world", 1, 20
for _, a in process.args do
	local k, v = string.match(a, "^%-%-([%w_]+)=(.*)$")
	if k == "minutes" then
		minutes = tonumber(v) or minutes
	elseif k == "map" then
		map_id = v
	elseif k == "seed" then
		seed = tonumber(v) or seed
	elseif k == "reps" then
		reps = tonumber(v) or reps
	end
end
local clock = os.clock

local map = WorldMap.get(map_id)
local sim = Sim.new(map, { seed = seed, difficulty = 1, tribes = 80, max_humans = 1, time_limit_s = 0 })
local hid = sim:add_human("bench", "Bench Commander")
local gs = GameState.new(map)
gs:load_snapshot(sim:snapshot())
-- (a human who does nothing after the start: the match needs one to begin, as tools/perf/slice_gaps)
for k = math.floor(map.land_count / 2), map.land_count - 1, 997 do
	if sim:human_start(hid, map:land_tile(k)) then
		break
	end
end
local t0 = clock()
for _ = 1, minutes * 600 do
	gs:apply_delta(sim:step())
	if gs.phase == Defs.PHASE_OVER then
		break
	end
end
print(string.format("%s: %d ticks in %.1f s", map_id, gs.tick, clock() - t0))

local best, me = 0, 0
for _, o in gs.owners do
	if o.alive and o.tiles > best then
		best, me = o.tiles, o.id
	end
end
gs.local_owner = me
local bt = BorderTracker.new()
local b0 = clock()
bt:bind(gs, me)
local bind_ms = (clock() - b0) * 1000
local nb = 0
for _ in bt.border do
	nb += 1
end
print(string.format("biggest nation %d: %d tiles, %d border tiles; bind %.1f ms", me, best, nb, bind_ms))

local function timed(label: string, fn: () -> ())
	fn()
	local t = clock()
	for _ = 1, reps do
		fn()
	end
	print(string.format("%-34s %8.3f ms", label, (clock() - t) * 1000 / reps))
end

timed("BorderTracker._refresh (forced)", function()
	bt._dirty = true
	bt._computed_msec = -1e9
	bt:_refresh()
end)
local ids = bt:neighbour_ids()
print(string.format("  neighbours %d, touches neutral %s, coast %s", #ids, tostring(bt._touches_neutral), tostring(bt:has_coast())))

-- the fronts: two attacked neighbours (the usual) and every neighbour (the worst)
local function wanted_of(n: number): { [number]: boolean }
	local w = {}
	for i = 1, math.min(n, #ids) do
		w[ids[i]] = true
	end
	return w
end
local out = {}
for _, n in { 2, #ids } do
	local w = wanted_of(n)
	timed(("FrontScan.by_owner (%d wanted)"):format(n), function()
		FrontScan.by_owner(gs, bt, w, out)
	end)
	local tiles = 0
	for _, l in out do
		tiles += #l
	end
	print(string.format("  front tiles %d", tiles))
end

-- the tracker following the match: tile changes a tick
local ch_ms, ch_max, ch_n = 0.0, 0.0, 0
local conn = gs.tiles_changed:Connect(function(changed)
	local c = clock()
	bt:on_tiles_changed(changed)
	local ms = (clock() - c) * 1000
	ch_ms += ms
	ch_max = math.max(ch_max, ms)
	ch_n += 1
end)
for _ = 1, 600 do
	gs:apply_delta(sim:step())
	if gs.phase == Defs.PHASE_OVER then
		break
	end
end
conn:Disconnect()
print(string.format("on_tiles_changed: %d ticks, avg %.3f ms, max %.2f ms", ch_n, ch_ms / math.max(ch_n, 1), ch_max))

-- the tracker's border still matches a fresh bind
local fresh = BorderTracker.new()
fresh:bind(gs, me)
local same = true
for t in fresh.border do
	if not bt.border[t] then
		same = false
	end
end
for t in bt.border do
	if not fresh.border[t] then
		same = false
	end
end
print("incremental border == fresh bind: " .. tostring(same))
local _ = Rules
