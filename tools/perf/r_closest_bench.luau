-- Micro-bench (round 6, agent R): SimAI._closest_two's sort, the old Luau comparator against the numeric
-- keys it uses now, on the coasts of a World match's biggest owners (fastest of 15 runs each).
--   .bin/lune.exe run tools/perf/r_closest_bench.luau [--ticks=3000]
local process = require("@lune/process")
local Defs = require("../../src/shared/Core/Defs")
local WorldMap = require("../../src/shared/Core/WorldMap")
local Sim = require("../../src/shared/Core/Sim")
local SimAI = require("../../src/shared/Core/SimAI")
local ticks = 3000
for _, a in process.args do
	local k, v = string.match(a, "^%-%-([%w_]+)=(.*)$")
	if k == "ticks" then
		ticks = tonumber(v) or ticks
	end
end
local map = WorldMap.get("world")
local sim = Sim.new(map, { seed = 1, difficulty = 1, tribes = 80, max_humans = 1, time_limit_s = 0, cards = true })
local hid = sim:add_human("bench", "Bench Commander")
sim:set_unlocks(hid, Defs.UNLOCK_ALL)
for k = math.floor(map.land_count / 2), map.land_count - 1, 997 do
	if sim:human_start(hid, map:land_tile(k)) then
		break
	end
end
local think = require("./r_human")(sim, hid)
for _ = 1, ticks do
	think()
	sim:step()
end
local W = sim.W
local function old_closest(xs, ys)
	local function by_x(a: number, b: number): boolean
		local ax, bx = a % W, b % W
		if ax ~= bx then
			return ax < bx
		end
		return a < b
	end
	table.sort(xs, by_x)
	table.sort(ys, by_x)
	return xs[1]
end
local owners = {}
for id = 1, sim.owner_total do
	if sim.o_alive[id] == 1 and sim.o_coast[id] > 0 then
		table.insert(owners, id)
	end
end
table.sort(owners, function(a, b)
	return sim.o_coast[a] > sim.o_coast[b]
end)
local small = owners[#owners]
for i = 1, math.min(4, #owners) do
	local p = owners[i]
	local best_old, best_new = math.huge, math.huge
	local same = true
	for _ = 1, 15 do
		local a1, b1 = sim:coast_tiles(small), sim:coast_tiles(p)
		local t0 = os.clock()
		old_closest(a1, b1)
		best_old = math.min(best_old, os.clock() - t0)
		local a2, b2 = sim:coast_tiles(small), sim:coast_tiles(p)
		t0 = os.clock()
		SimAI._closest_two(W, a2, b2)
		best_new = math.min(best_new, os.clock() - t0)
		for j = 1, #b1 do
			if b1[j] ~= b2[j] then
				same = false
			end
		end
	end
	print(string.format("owner %d coast %d tiles: sort old %.2f ms, new %.2f ms (whole _closest_two), same order %s", p, sim.o_coast[p], best_old * 1000, best_new * 1000, tostring(same)))
end
