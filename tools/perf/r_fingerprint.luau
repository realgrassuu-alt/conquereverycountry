-- Byte-identity check for perf work on the Sim (round 6, agent R).
--
-- Runs one local match (a scripted human that expands, attacks, builds every kind it may, calls
-- commandos, drops paratroopers, fires EMP / orbital / eraser; bots everywhere else) and hashes EVERY
-- delta the Sim returns (tiles, flags, events, stats) plus the full state every minute and the final
-- snapshot. Two runs of the same code print the same lines; a perf change that keeps the results
-- prints the same lines too. Compare the output of a run before and after a change (diff).
--
--   .bin/lune.exe run tools/perf/r_fingerprint.luau [--minutes=6] [--map=world] [--seed=3] [--cards=1]
--          [--difficulty=1] [--tribes=80] [--every=600] [--time=1] [--sliced=1]
-- --sliced=1 runs every step as a Coop job that stops at EVERY Coop.check (budget 0, as a slow phone's
-- local match does); its lines must equal a plain run's.
-- --cards=1 turns war cards on (the human takes the last card of each offer); --time=1 also prints the
-- run's wall time (not part of the fingerprint).
local process = require("@lune/process")

local Defs = require("../../src/shared/Core/Defs")
local WorldMap = require("../../src/shared/Core/WorldMap")
local Sim = require("../../src/shared/Core/Sim")
local Coop = require("../../src/shared/Net/Coop")

local minutes, map_id, seed, cards, difficulty, tribes, every, show_time = 6, "world", 3, false, 1, 80, 600, false
local sliced = false
for _, a in process.args do
	local k, v = string.match(a, "^%-%-([%w_]+)=(.*)$")
	if k == "sliced" then
		sliced = v ~= "0"
	elseif k == "minutes" then
		minutes = tonumber(v) or minutes
	elseif k == "map" then
		map_id = v
	elseif k == "seed" then
		seed = tonumber(v) or seed
	elseif k == "cards" then
		cards = v ~= "0"
	elseif k == "difficulty" then
		difficulty = tonumber(v) or difficulty
	elseif k == "tribes" then
		tribes = tonumber(v) or tribes
	elseif k == "every" then
		every = tonumber(v) or every
	elseif k == "time" then
		show_time = v ~= "0"
	end
end

-- ------------------------------------------------------------------------------------------------
-- hashing: a deterministic serialisation of any value, folded into a 32-bit sum (exact in doubles)
-- ------------------------------------------------------------------------------------------------
local fmt = string.format
local parts: { string } = {}
local np = 0
local function put(s: string)
	np += 1
	parts[np] = s
end
local ser: (v: any) -> ()
local function keystr(k: any): string
	return type(k) .. ":" .. tostring(k)
end
ser = function(v: any)
	local tv = type(v)
	if tv == "number" then
		if v == math.floor(v) and math.abs(v) < 2 ^ 53 then
			put(fmt("%d", v))
		else
			put(fmt("%.17g", v))
		end
	elseif tv == "string" then
		put("'" .. v)
	elseif tv == "boolean" then
		put(if v then "T" else "F")
	elseif tv == "nil" then
		put("_")
	elseif tv == "buffer" then
		put("B" .. buffer.tostring(v))
	elseif tv == "table" then
		put("{")
		local n = #v
		for i = 1, n do
			ser(v[i])
		end
		local keys = {}
		for k in v do
			if not (type(k) == "number" and k >= 1 and k <= n and k == math.floor(k)) then
				table.insert(keys, k)
			end
		end
		if #keys > 0 then
			table.sort(keys, function(a, b)
				return keystr(a) < keystr(b)
			end)
			put("|")
			for _, k in keys do
				put(keystr(k))
				put("=")
				ser(v[k])
			end
		end
		put("}")
	else
		put("?" .. tv)
	end
end

local function hash_value(v: any, h: number): number
	np = 0
	ser(v)
	local s = table.concat(parts, ",", 1, np)
	table.clear(parts)
	np = 0
	local b = buffer.fromstring(s)
	local len = buffer.len(b)
	local readu32, readu8 = buffer.readu32, buffer.readu8
	local i = 0
	while i + 4 <= len do
		h = (h * 33 + readu32(b, i)) % 4294967296
		i += 4
	end
	while i < len do
		h = (h * 33 + readu8(b, i)) % 4294967296
		i += 1
	end
	return (h * 33 + len) % 4294967296
end

-- ------------------------------------------------------------------------------------------------
-- the match
-- ------------------------------------------------------------------------------------------------
local map = WorldMap.get(map_id)
local cfg: { [string]: any } = { seed = seed, difficulty = difficulty, tribes = tribes, max_humans = 1, time_limit_s = 0 }
if cards then
	cfg.cards = true
end
local sim = Sim.new(map, cfg)
local hid = sim:add_human("bench", "Bench Commander")
sim:set_unlocks(hid, Defs.UNLOCK_ALL)
local start = -1
for k = math.floor(map.land_count * 0.37), map.land_count - 1, 211 do
	local t = map:land_tile(k)
	if sim:human_start(hid, t) then
		start = t
		break
	end
end
assert(start >= 0, "no start")

local human = require("./r_human")(sim, hid)

local h = 5381
local t_all = os.clock()
local ticks = minutes * 600
for i = 1, ticks do
	human()
	local d
	if sliced then
		local job = Coop.job(sim.step, sim)
		while not job:step(0) do
		end
		assert(job.ok, job.err)
		d = job.result
	else
		d = sim:step()
	end
	h = hash_value(d, h)
	if i % every == 0 then
		local st = { sim.tick, sim.owner, sim.flags }
		for id = 1, sim.owner_total do
			table.insert(st, { id, sim.o_tiles[id], sim.o_troops[id], sim.o_gold[id], sim.o_cap[id], sim.o_alive[id] })
		end
		local hs = hash_value(st, 7)
		print(fmt("tick %5d  delta-chain %08x  state %08x  structs %d  nukes %d  alive %d", sim.tick, h, hs, #sim:struct_rows(), #sim.nukes, sim.o_alive[hid]))
	end
end
local snap = sim:snapshot()
print(fmt("FINAL %s cards=%s seed=%d ticks=%d chain %08x snapshot %08x", map_id, tostring(cards), seed, ticks, h, hash_value(snap, 11)))
if show_time then
	print(fmt("(wall %.1f s)", os.clock() - t_all))
end
