--!nocheck
-- What a public match's deltas are made of (round 8, agent W), and how much smaller other
-- encodings of the same data would be on the wire (zstd level 3, as the server's EncodingService).
-- Runs the play place's World setup (50 bot players, Easy nations, 400 tribes, cards on) and, every
-- tick, encodes the delta today's way and a few alternatives; prints KB/s per client.
--
--   .bin/lune.exe run tools/perf/w_delta_study.luau [--minutes=6] [--map=world] [--seed=5] [--from=0]
-- (no tests/prelude: its getfenv() turns off Luau's fast builtins for every module, which made buffer
-- loops 10-40x slower than on Roblox)
local process = require("@lune/process")
local serde = require("@lune/serde")
local Protocol = require("../../src/shared/Net/Protocol")
local WorldMap = require("../../src/shared/Core/WorldMap")
local Sim = require("../../src/shared/Core/Sim")

local fmt = string.format
local minutes, map_id, seed, from = 6, "world", 5, 0
for _, a in process.args do
	local k, v = string.match(a, "^%-%-([%w_]+)=(.*)$")
	if k == "minutes" then
		minutes = tonumber(v) or minutes
	elseif k == "map" then
		map_id = v
	elseif k == "seed" then
		seed = tonumber(v) or seed
	elseif k == "from" then
		from = tonumber(v) or from
	end
end
local function z(b: buffer): number
	if buffer.len(b) <= Protocol.COMPRESS_OVER_BYTES then
		return buffer.len(b)
	end
	return math.min(buffer.len(b), #serde.compress("zstd", buffer.tostring(b), 3) + 4)
end

local map = WorldMap.get(map_id)
local sim = Sim.new(map, {
	seed = seed,
	difficulty = 0,
	max_humans = 50,
	time_limit_s = 2400,
	spawn_ticks = 200,
	map_id = map_id,
	cards = true,
})
sim:add_bot_players(50)

local acc = {}
local function add(k: string, v: number)
	acc[k] = (acc[k] or 0) + v
end
local ticks = minutes * 600
local counted = 0
local dups, entries = 0, 0
local last_sent = {}
local rows_total, rows_same = 0, 0
local ev_bytes, ev_count = {}, {}
for tick = 1, ticks do
	local d = sim:step()
	if tick < from * 600 then
		continue
	end
	counted += 1
	local W = sim.W
	local raw = Protocol.encode_delta(d, nil, W)
	add("now raw", buffer.len(raw))
	add("now wire", z(raw))
	-- parts alone
	add("tiles raw", buffer.len(Protocol.encode_delta({ tiles = d.tiles })))
	if d.stats then
		add("stats raw", buffer.len(Protocol.encode_delta({ stats = d.stats })))
	end
	add("ev raw", buffer.len(Protocol.encode_delta({ ev = d.ev }, nil, W)))
	for _, e in d.ev do
		local k = "ev" .. tostring(e[1])
		ev_bytes[k] = (ev_bytes[k] or 0) + buffer.len(Protocol._write_value(e, W))
		ev_count[k] = (ev_count[k] or 0) + 1
	end
	add("flags raw", buffer.len(Protocol.encode_delta({ flags = d.flags })))
	-- alternative 1: tiles deduped (last value per tile wins) and sorted by (owner, tile)
	local last = {}
	for k, v in d.tiles do
		local t = v // 1024
		if last[t] ~= nil then
			dups += 1
		end
		last[t] = v
	end
	entries += #d.tiles
	local sorted = {}
	for _, v in last do
		table.insert(sorted, v)
	end
	table.sort(sorted, function(a, b)
		local va, vb = a % 1024, b % 1024
		if va ~= vb then
			return va < vb
		end
		return a < b
	end)
	local alt = table.clone(d)
	alt.tiles = sorted
	local raw1 = Protocol.encode_delta(alt, nil, W)
	add("sorted raw", buffer.len(raw1))
	add("sorted wire", z(raw1))
	-- alternative 2: stats rows whose used columns (troops, gold, cap, income: GameState ignores the
	-- tiles column) did not change since they were last sent are left out
	if d.stats then
		local rows = d.stats
		local kept = {}
		local n_rows = #rows // 6
		local same = 0
		for k = 0, n_rows - 1 do
			local b = k * 6
			local id = rows[b + 1]
			local prev = last_sent[id]
			if prev ~= nil and prev[1] == rows[b + 3] and prev[2] == rows[b + 4] and prev[3] == rows[b + 5] and prev[4] == rows[b + 6] then
				same += 1
				continue
			end
			last_sent[id] = { rows[b + 3], rows[b + 4], rows[b + 5], rows[b + 6] }
			for j = 1, 6 do
				table.insert(kept, rows[b + j])
			end
		end
		add("rows %", 0)
		rows_total += n_rows
		rows_same += same
		local alt2 = table.clone(d)
		alt2.stats = kept
		local raw2 = Protocol.encode_delta(alt2, nil, W)
		add("stats-changed-only wire", z(raw2))
		-- and the tiles column zeroed as well
		local zeroed = table.clone(kept)
		for k = 0, #zeroed // 6 - 1 do
			zeroed[k * 6 + 2] = 0
		end
		alt2.stats = zeroed
		add("stats-changed+notiles wire", z(Protocol.encode_delta(alt2, nil, W)))
		-- both changes
		alt2.stats = kept
		alt2.tiles = sorted
		add("both wire", z(Protocol.encode_delta(alt2, nil, W)))
	else
		add("stats-changed-only wire", z(raw))
		add("stats-changed+notiles wire", z(raw))
		add("both wire", z(raw1))
	end
	if tick % 600 == 0 then
		local secs = counted / 10
		local keys = {}
		for k in acc do
			table.insert(keys, k)
		end
		table.sort(keys)
		local parts = {}
		for _, k in keys do
			table.insert(parts, fmt("%s %.2f", k, acc[k] / 1024 / secs))
		end
		print(fmt("min %d (KB/s): %s | tile dups %.1f%% | unchanged stats rows %.0f%%", tick // 600, table.concat(parts, ", "), dups / math.max(1, entries) * 100, rows_same / math.max(1, rows_total) * 100))
		rows_total, rows_same = 0, 0
		local evs = {}
		for k, v in ev_bytes do
			table.insert(evs, { k, v })
		end
		table.sort(evs, function(a, b)
			return a[2] > b[2]
		end)
		local ep = {}
		for i = 1, math.min(8, #evs) do
			local k = evs[i][1]
			table.insert(ep, fmt("%s %.2f KB/s (%.0f/s)", k, evs[i][2] / 1024 / secs, ev_count[k] / secs))
		end
		print("   events: " .. table.concat(ep, ", "))
		table.clear(ev_bytes)
		table.clear(ev_count)
		table.clear(acc)
		counted = 0
	end
end
