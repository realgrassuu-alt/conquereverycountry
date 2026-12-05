-- The longest stretches of a local match's Sim step that cannot be cut, and where they are.
--
-- A solo match runs its Sim on the player's device (client/Session): every tick's `sim:step()` is a
-- Coop job resumed each frame with a few ms of budget (STEP_BUDGET_S, 4 ms on a phone), and it can
-- only stop where the Sim's loops call `Coop.check()`. Code between two checks runs in one frame
-- whatever the budget; on a phone (Luau without native code, about 4x slower than this PC) a 5 ms
-- stretch here is a 20 ms hitch there. This runs a bot match with a budget of 0 (the job stops at
-- EVERY check), times each stretch, and prints the longest ones with the check that ended them.
-- Also times GameState.apply_delta (one piece per tick on the client: "CEC apply tick").
--
--   .bin/lune.exe run tools/perf/slice_gaps.luau [--minutes=5] [--map=world] [--seed=1] [--top=12]
--          [--cards=1] (war cards on) [--act=1] (the human plays: tools/perf/r_human.luau, so attacks,
--          commandos, fortresses, paratroopers / EMP / orbital / eraser run too) [--from=N] (count from
--          tick N only: a mid-game read)
local process = require("@lune/process")

local Defs = require("../../src/shared/Core/Defs")
local Rules = require("../../src/shared/Core/Rules")
local WorldMap = require("../../src/shared/Core/WorldMap")
local GameState = require("../../src/shared/Core/GameState")
local Sim = require("../../src/shared/Core/Sim")
local Coop = require("../../src/shared/Net/Coop")

local minutes, map_id, seed, top, tribes = 5, "world", 1, 12, 80
local cards, act, from_tick = false, false, 0
for _, a in process.args do
	local k, v = string.match(a, "^%-%-([%w_]+)=(.*)$")
	if k == "cards" then
		cards = v ~= "0"
	elseif k == "act" then
		act = v ~= "0"
	elseif k == "from" then
		from_tick = tonumber(v) or 0
	elseif k == "minutes" then
		minutes = tonumber(v) or minutes
	elseif k == "map" then
		map_id = v
	elseif k == "seed" then
		seed = tonumber(v) or seed
	elseif k == "top" then
		top = tonumber(v) or top
	elseif k == "tribes" then
		tribes = tonumber(v) or tribes
	end
end

local clock = os.clock

-- --funcs=1: no Coop; every method of the Sim's class tables (Sim, SimAI, SimNav) is timed instead,
-- and the slowest single calls are printed (inclusive: a caller's time holds its callees')
local funcs = false
for _, a in process.args do
	if a == "--funcs=1" then
		funcs = true
	end
end
local fstat: { [string]: { n: number, total: number, max: number, tick: number } } = {}
local cur_tick = 0
if funcs then
	local SimAI = require("../../src/shared/Core/SimAI")
	local SimNav = require("../../src/shared/Core/SimNav")
	for label, cls in { Sim = Sim, SimAI = SimAI, SimNav = SimNav } :: { [string]: any } do
		local names = {}
		for k, v in cls do
			if type(v) == "function" and k ~= "new" and k ~= "__index" then
				table.insert(names, k)
			end
		end
		for _, k in names do
			local f = cls[k]
			local key = label .. "." .. k
			local s = { n = 0, total = 0.0, max = 0.0, tick = 0 }
			fstat[key] = s
			cls[k] = function(...)
				local t0 = clock()
				local r = table.pack(f(...))
				local ms = (clock() - t0) * 1000
				s.n += 1
				s.total += ms
				if ms > s.max then
					s.max, s.tick = ms, cur_tick
				end
				return table.unpack(r, 1, r.n)
			end
		end
	end
end

local map = WorldMap.get(map_id)
local sim = Sim.new(map, { seed = seed, difficulty = 1, tribes = tribes, max_humans = 1, time_limit_s = 0, cards = cards or nil })
local hid = sim:add_human("bench", "Bench Commander")
local think: () -> () = function() end
if act then
	sim:set_unlocks(hid, Defs.UNLOCK_ALL)
	think = require("./r_human")(sim, hid)
end
local gs = GameState.new(map)
gs:load_snapshot(sim:snapshot())
gs.local_owner = hid
-- a start on land somewhere in the middle of the land list (the bench's human does nothing after)
for k = math.floor(map.land_count / 2), map.land_count - 1, 997 do
	if sim:human_start(hid, map:land_tile(k)) then
		break
	end
end
for _ = 1, Rules.SOLO_COUNTDOWN_TICKS + 1 do
	gs:apply_delta(sim:step())
end

-- where a suspended job stopped: the innermost frame of ours under Coop.check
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

local gaps = {} -- { ms, from, to, tick }
local function keep(ms: number, from: string, to: string, tick: number)
	if #gaps < top * 4 or ms > gaps[#gaps][1] then
		table.insert(gaps, { ms, from, to, tick })
		table.sort(gaps, function(a, b)
			return a[1] > b[1]
		end)
		for i = #gaps, top * 4 + 1, -1 do
			gaps[i] = nil
		end
	end
end

local ticks = minutes * 600
if funcs then
	local t_all = clock()
	for i = 1, ticks do
		cur_tick = sim.tick
		think()
		gs:apply_delta(sim:step())
	end
	print(string.format("%s, %d ticks in %.1f s (timed methods). Slowest single calls:", map_id, ticks, clock() - t_all))
	local rows = {}
	for k, s in fstat do
		if s.n > 0 then
			table.insert(rows, { k, s })
		end
	end
	table.sort(rows, function(a, b)
		return a[2].max > b[2].max
	end)
	print("    max ms  (tick)   calls   avg ms   total ms  method")
	for i = 1, math.min(top * 3, #rows) do
		local k, s = rows[i][1], rows[i][2]
		print(string.format("%10.2f  (%5d) %7d  %7.3f  %9.1f  %s", s.max, s.tick, s.n, s.total / s.n, s.total, k))
	end
	process.exit(0)
end
local slices, slice_ms, over4, over2 = 0, 0.0, 0, 0
local apply_max, apply_sum, apply_tick = 0.0, 0.0, 0
local step_max, step_tick = 0.0, 0
local t_all = clock()
for i = 1, ticks do
	think()
	local counting = sim.tick >= from_tick
	local job = Coop.job(sim.step, sim)
	local from = "(start of the tick)"
	local step_ms = 0.0
	while true do
		local t0 = clock()
		local done = job:step(0)
		local ms = (clock() - t0) * 1000
		step_ms += ms
		local to = if done then "(end of the tick)" else where(job._co)
		if counting then
			slices += 1
			slice_ms += ms
			if ms > 4 then
				over4 += 1
			end
			if ms > 2 then
				over2 += 1
			end
			keep(ms, from, to, sim.tick)
		end
		from = to
		if done then
			break
		end
	end
	assert(job.ok, job.err)
	if counting and step_ms > step_max then
		step_max, step_tick = step_ms, sim.tick
	end
	local a0 = clock()
	gs:apply_delta(job.result)
	local ams = (clock() - a0) * 1000
	apply_sum += ams
	if ams > apply_max then
		apply_max, apply_tick = ams, sim.tick
	end
	if i % 600 == 0 then
		print(string.format("minute %d: %d slices so far, %d over 2 ms, %d over 4 ms", i // 600, slices, over2, over4))
	end
end
print(
	string.format(
		"%s, %d ticks in %.1f s: %d slices (avg %.3f ms), %d over 2 ms, %d over 4 ms; slowest tick %.1f ms (tick %d)",
		map_id,
		ticks,
		clock() - t_all,
		slices,
		slice_ms / slices,
		over2,
		over4,
		step_max,
		step_tick
	)
)
print(string.format("GameState.apply_delta: avg %.3f ms, max %.2f ms (tick %d)", apply_sum / ticks, apply_max, apply_tick))
print("longest uncuttable stretches (ms, tick, from -> to):")
local shown = {}
local n = 0
for _, g in gaps do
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
local _ = Defs
