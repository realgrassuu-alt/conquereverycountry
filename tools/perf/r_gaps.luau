-- The longest stretches of a local match's Sim step that cannot pause, measured on a busy PC (round 6,
-- agent R). Like slice_gaps.luau (a bot match stepped as a Coop job with a budget of 0, so it stops at
-- EVERY Coop.check), but the same match runs `--runs` times and each stretch keeps its FASTEST time:
-- the job stops at the same checks in the same order every run (the Sim is deterministic), so stretch
-- number k is the same code each run, and the minimum strips the noise of other programs (a GC pause or
-- another process on the core only ever adds time). The first run only warms up (module caches shared
-- between Sims, e.g. the nav graph, change where the first run's job stops), the second finds the
-- stretches and where they are, the others time them again.
--
--   .bin/lune.exe run tools/perf/r_gaps.luau [--minutes=14] [--map=world] [--seed=1] [--runs=4]
--          [--cards=1] [--act=1] [--top=25] [--from=0]
-- --act=1: the human plays (tools/perf/r_human.luau: attacks, every building, commandos, paratroopers,
-- EMP, orbital, eraser, atoms, card picks). --from=N: only ticks from N on count. --wrap=1: every method of
-- Sim (and its mixins), SimAI and SimNav checks before it runs, so a long stretch left is one method's own
-- loop (a finder, not a measure of the real game: the real Sim does not stop there).
local process = require("@lune/process")

local Defs = require("../../src/shared/Core/Defs")
local Rules = require("../../src/shared/Core/Rules")
local WorldMap = require("../../src/shared/Core/WorldMap")
local Sim = require("../../src/shared/Core/Sim")
local Coop = require("../../src/shared/Net/Coop")

local minutes, map_id, seed, runs, top, cards, act, from_tick = 14, "world", 1, 4, 25, false, false, 0
local wrap = false
for _, a in process.args do
	local k, v = string.match(a, "^%-%-([%w_]+)=(.*)$")
	if k == "wrap" then
		wrap = v ~= "0"
	elseif k == "minutes" then
		minutes = tonumber(v) or minutes
	elseif k == "map" then
		map_id = v
	elseif k == "seed" then
		seed = tonumber(v) or seed
	elseif k == "runs" then
		runs = math.max(2, tonumber(v) or runs)
	elseif k == "top" then
		top = tonumber(v) or top
	elseif k == "cards" then
		cards = v ~= "0"
	elseif k == "act" then
		act = v ~= "0"
	elseif k == "from" then
		from_tick = tonumber(v) or 0
	end
end

local clock = os.clock
local map = WorldMap.get(map_id)

if wrap then
	local SimAI = require("../../src/shared/Core/SimAI")
	local SimNav = require("../../src/shared/Core/SimNav")
	for _, cls in { Sim, SimAI, SimNav } :: { any } do
		local names = {}
		for k, v in cls do
			if type(v) == "function" and k ~= "new" and k ~= "__index" and k ~= "shared" and k ~= "build" then
				table.insert(names, k)
			end
		end
		for _, k in names do
			local f = cls[k]
			cls[k] = function(...)
				Coop.check()
				return f(...)
			end
		end
	end
end

local function where(co: thread): string
	local tb = debug.traceback(co)
	local lines = {}
	for line in string.gmatch(tb, "[^\n]+") do
		if string.find(line, "src", 1, true) and not string.find(line, "Coop", 1, true) then
			local short = string.match(line, "([%w_]+%.?l?u?a?u?[\"']?, line %d+)")
				or string.match(line, "([%w_/]+:%d+)")
				or line
			table.insert(lines, short)
			if #lines >= 3 then
				break
			end
		end
	end
	return table.concat(lines, " < ")
end

-- slice index -> { min ms, from, to, tick } for every slice of run 1 over CAND_MS
local CAND_MS = 0.6
local cand: { [number]: { any } } = {}
local ticks = minutes * 600
local run_s = {}
local slices_of = {}

for pass = 1, runs do
	local sim = Sim.new(map, { seed = seed, difficulty = 1, tribes = 80, max_humans = 1, time_limit_s = 0, cards = cards or nil })
	local hid = sim:add_human("bench", "Bench Commander")
	local think: () -> () = function() end
	if act then
		sim:set_unlocks(hid, Defs.UNLOCK_ALL)
		think = require("./r_human")(sim, hid)
	end
	for k = math.floor(map.land_count / 2), map.land_count - 1, 997 do
		if sim:human_start(hid, map:land_tile(k)) then
			break
		end
	end
	for _ = 1, Rules.SOLO_COUNTDOWN_TICKS + 1 do
		sim:step()
	end
	local idx = 0
	local t_all = clock()
	for _ = 1, ticks do
		think()
		local counting = sim.tick >= from_tick
		local job = Coop.job(sim.step, sim)
		local from = "(start of the tick)"
		while true do
			local t0 = clock()
			local done = job:step(0)
			local ms = (clock() - t0) * 1000
			idx += 1
			if pass == 1 then
				-- (the warm-up run)
			elseif pass == 2 then
				-- (where each slice stopped: worked out in this run only, outside the timed part, and only
				-- for the ticks that count)
				if counting then
					local to = if done then "(end of the tick)" else where(job._co)
					if ms >= CAND_MS then
						cand[idx] = { ms, from, to, sim.tick }
					end
					from = to
				end
			else
				local c = cand[idx]
				if c ~= nil and ms < c[1] then
					c[1] = ms
				end
			end
			if done then
				break
			end
		end
		assert(job.ok, job.err)
	end
	run_s[pass] = clock() - t_all
	slices_of[pass] = idx
	print(string.format("run %d: %d ticks, %d slices in %.1f s", pass, ticks, idx, run_s[pass]))
	if pass > 2 and idx ~= slices_of[2] then
		print("WARNING: this run stopped at other checks than run 2: its times were matched to other stretches")
	end
end

local list = {}
local over2, over4 = 0, 0
for _, c in cand do
	table.insert(list, c)
	if c[1] > 2 then
		over2 += 1
	end
	if c[1] > 4 then
		over4 += 1
	end
end
table.sort(list, function(a, b)
	return a[1] > b[1]
end)
print(
	string.format(
		"%s seed %d cards=%s act=%s: stretches (fastest of %d runs) over 2 ms: %d, over 4 ms: %d",
		map_id,
		seed,
		tostring(cards),
		tostring(act),
		runs - 1,
		over2,
		over4
	)
)
print("longest uncuttable stretches (ms, tick, from -> to):")
local shown, n = {}, 0
for _, g in list do
	local key = g[2] .. "|" .. g[3]
	if shown[key] then
		continue
	end
	shown[key] = true
	n += 1
	print(string.format("%7.2f  t%-5d %s  ->  %s", g[1], g[4], g[2], g[3]))
	if n >= top then
		break
	end
end
