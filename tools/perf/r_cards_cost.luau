-- What war cards cost the Sim per tick (round 6, agent R). A local match (World, Hard, 80 tribes, the
-- scripted human of r_human.luau playing) runs with cards on; every method Core/SimCards puts on the Sim
-- is timed (outermost call only: a card moment's deal inside cards_tick counts once), so the card code's
-- own time per tick comes out with its worst tick. Then the same match (same seed) runs with cards on
-- and off `--runs` times each and the fastest step total of each is compared (cards change the match,
-- so that difference is cards + the different game they make).
--
--   .bin/lune.exe run tools/perf/r_cards_cost.luau [--minutes=8] [--map=world] [--seed=3] [--runs=2]
local process = require("@lune/process")

local Defs = require("../../src/shared/Core/Defs")
local WorldMap = require("../../src/shared/Core/WorldMap")
local Sim = require("../../src/shared/Core/Sim")
local SimCards = require("../../src/shared/Core/SimCards")

local minutes, map_id, seed, runs = 8, "world", 3, 2
for _, a in process.args do
	local k, v = string.match(a, "^%-%-([%w_]+)=(.*)$")
	if k == "minutes" then
		minutes = tonumber(v) or minutes
	elseif k == "map" then
		map_id = v
	elseif k == "seed" then
		seed = tonumber(v) or seed
	elseif k == "runs" then
		runs = math.max(1, tonumber(v) or runs)
	end
end

local clock = os.clock
local map = WorldMap.get(map_id)
local ticks = minutes * 600

local function new_match(cards: boolean): (any, () -> ())
	local cfg: { [string]: any } = { seed = seed, difficulty = 1, tribes = 80, max_humans = 1, time_limit_s = 0 }
	if cards then
		cfg.cards = true
	end
	local sim = Sim.new(map, cfg)
	local hid = sim:add_human("bench", "Bench Commander")
	sim:set_unlocks(hid, Defs.UNLOCK_ALL)
	for k = math.floor(map.land_count * 0.37), map.land_count - 1, 211 do
		if sim:human_start(hid, map:land_tile(k)) then
			break
		end
	end
	return sim, require("./r_human")(sim, hid)
end

-- 1. the card code's own time (every SimCards method on the Sim, outermost calls)
local names = {}
do
	local fake = {}
	SimCards.install(fake)
	for k, v in fake do
		if type(v) == "function" then
			table.insert(names, k)
		end
	end
	table.sort(names)
end
local depth, t_in, per_name = 0, 0.0, {}
local originals = {}
for _, k in names do
	local f = (Sim :: any)[k]
	originals[k] = f
	per_name[k] = 0.0
	;(Sim :: any)[k] = function(...)
		if depth > 0 then
			return f(...)
		end
		depth += 1
		local t0 = clock()
		local r = table.pack(f(...))
		local dt = clock() - t0
		depth -= 1
		t_in += dt
		per_name[k] += dt
		return table.unpack(r, 1, r.n)
	end
end
local sim, human = new_match(true)
local worst, worst_tick, step_total = 0.0, 0, 0.0
for _ = 1, ticks do
	human()
	local before = t_in
	local t0 = clock()
	sim:step()
	step_total += clock() - t0
	local d = t_in - before
	if d > worst then
		worst, worst_tick = d, sim.tick
	end
end
print(
	string.format(
		"%s seed %d, %d ticks, cards on: card code %.4f ms a tick (%.1f %% of the step's %.2f ms), worst tick %.2f ms (t%d)",
		map_id,
		seed,
		ticks,
		t_in / ticks * 1000,
		t_in / math.max(step_total, 1e-9) * 100,
		step_total / ticks * 1000,
		worst * 1000,
		worst_tick
	)
)
local rows = {}
for k, v in per_name do
	if v > 0 then
		table.insert(rows, { k, v })
	end
end
table.sort(rows, function(a, b)
	return a[2] > b[2]
end)
for i, r in rows do
	if i > 8 then
		break
	end
	print(string.format("  %-22s %.4f ms a tick", r[1], r[2] / ticks * 1000))
end
for _, k in names do
	(Sim :: any)[k] = originals[k]
end

-- 2. the whole step with cards on and off (fastest of `runs` each, alternating)
local best = { [true] = math.huge, [false] = math.huge }
for _ = 1, runs do
	for _, cards in { false, true } do
		local s, h = new_match(cards)
		local total = 0.0
		for _ = 1, ticks do
			h()
			local t0 = clock()
			s:step()
			total += clock() - t0
		end
		best[cards] = math.min(best[cards], total)
	end
end
print(
	string.format(
		"step avg (fastest of %d): cards off %.3f ms, cards on %.3f ms (%+.1f %%)",
		runs,
		best[false] / ticks * 1000,
		best[true] / ticks * 1000,
		(best[true] / best[false] - 1) * 100
	)
)
