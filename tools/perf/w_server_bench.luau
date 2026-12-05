--!nocheck
-- Public match server bench (round 8, agent W): one MatchServer running a real Sim the way the play
-- place runs a public lobby (World, 50 seats, Easy nations, war cards on), with N fake human peers
-- driven by tools/perf/r_human through the real intent path (encode -> on_client -> decode), and bot
-- players filling the rest of the seats. Measures what the server spends per tick and what it sends.
--
--   .bin/lune.exe run tools/perf/w_server_bench.luau [--minutes=12] [--humans=50] [--map=world]
--          [--seed=5] [--max=50] [--mode=ffa|team] [--profile=1] [--late=4]
--
-- Prints per minute: server step p50 / p99 / max (ms), split into Sim, encode (+ compress), the
-- rest (tracker, tails, the per-peer loop), and bytes per client per second by message (DELTA shared
-- part, DELTA tails, LOBBY, COSMETICS, SNAPSHOT). LOBBY / COSMETICS are tables: their size is
-- estimated (9 B a number, keys as strings; close to Roblox's remote encoding). The last
-- `--late` minutes are summed up at the end ("LATE"), plus the heap the server holds.
-- (no tests/prelude: its getfenv() turns off Luau's fast builtins for every module, which made buffer
-- loops 10-40x slower than on Roblox)
local process = require("@lune/process")
local U = require("../../tests/net_util")
local Protocol = require("../../src/shared/Net/Protocol")
local Defs = require("../../src/shared/Core/Defs")
local Ev = require("../../src/shared/Core/Ev")
local WorldMap = require("../../src/shared/Core/WorldMap")
local Sim = require("../../src/shared/Core/Sim")
local MatchServer = require("../../src/server/MatchServer")
local Human = require("./r_human")
local serde = require("@lune/serde")
local _ = U
-- zstd at level 3, as the server's EncodingService codec (Lune's default level is far slower)
Protocol.set_codec({
	compress = function(b: buffer): buffer
		return buffer.fromstring(serde.compress("zstd", buffer.tostring(b), 3))
	end,
	decompress = function(b: buffer, _n: number): buffer
		return buffer.fromstring(serde.decompress("zstd", buffer.tostring(b)))
	end,
})

local fmt = string.format
local minutes, humans, map_id, seed, max, mode, profile, late = 12, 50, "world", 5, 50, "ffa", false, 4
local timers: { string } = {}
for _, a in process.args do
	local k, v = string.match(a, "^%-%-([%w_]+)=(.*)$")
	if k == "timers" then
		-- Sim methods to time (inclusive): --timers=_random_start,_recolor_human
		for name in string.gmatch(v, "[^,]+") do
			table.insert(timers, name)
		end
	elseif k == "minutes" then
		minutes = tonumber(v) or minutes
	elseif k == "humans" then
		humans = tonumber(v) or humans
	elseif k == "map" then
		map_id = v
	elseif k == "seed" then
		seed = tonumber(v) or seed
	elseif k == "max" then
		max = tonumber(v) or max
	elseif k == "mode" then
		mode = v
	elseif k == "profile" then
		profile = v ~= "0"
	elseif k == "late" then
		late = tonumber(v) or late
	end
end
humans = math.min(humans, max)
math.randomseed(seed)

-- ------------------------------------------------------------------------------------------------
-- message sizes (approximate wire payload: what FireClient carries, without Roblox's own framing)
-- ------------------------------------------------------------------------------------------------
local function size_of(v: any): number
	local t = type(v)
	if t == "buffer" then
		return buffer.len(v) + 2
	elseif t == "number" then
		return 9
	elseif t == "string" then
		return #v + 2
	elseif t == "boolean" or t == "nil" then
		return 1
	elseif t == "table" then
		-- an array: a count and its values; a dictionary: each key as a string, then its value
		local n = #v
		local total = 2
		local seen = 0
		for i = 1, n do
			total += size_of(v[i])
		end
		for k, x in v do
			seen += 1
			if type(k) ~= "number" or k < 1 or k > n or k ~= math.floor(k) then
				total += #tostring(k) + 2 + size_of(x)
			end
		end
		return total
	end
	return 0
end

local OPN = {}
for name, id in Protocol.OP do
	OPN[id] = name
end

-- a checksum of every DELTA / tail / SNAPSHOT byte the server sent (A/B byte-identity checks)
local hash = 0
local hashed_bytes = 0
local last_hashed: buffer? = nil
local function hash_buf(b: buffer)
	local n = buffer.len(b)
	hashed_bytes += n
	local h = hash
	for i = 0, n - 1 do
		h = (h * 31 + buffer.readu8(b, i)) % 4294967291
	end
	hash = h
end

local now_ms = 0.0
local peers: { any } = {}
local bytes_by: { [string]: number } = {}
local msgs_by: { [string]: number } = {}
local function count(name: string, n: number)
	bytes_by[name] = (bytes_by[name] or 0) + n
	msgs_by[name] = (msgs_by[name] or 0) + 1
end

-- inclusive timers on Sim methods (total, calls, the longest call and its tick)
local timer_acc: { [string]: { ms: number, calls: number, max: number, max_tick: number } } = {}
local SimAI = require("../../src/shared/Core/SimAI")
for _, name in timers do
	-- "name" = a Sim method, "AI.name" = a SimAI method
	local owner_t, key = Sim, name
	local ai_key = string.match(name, "^AI%.(.+)$")
	if ai_key ~= nil then
		owner_t, key = SimAI, ai_key
	end
	local orig = owner_t[key]
	if type(orig) ~= "function" then
		error("no method " .. name)
	end
	local rec = { ms = 0, calls = 0, max = 0, max_tick = 0 }
	timer_acc[name] = rec
	owner_t[key] = function(self, ...)
		local t = os.clock()
		local r = table.pack(orig(self, ...))
		local ms = (os.clock() - t) * 1000
		rec.ms += ms
		rec.calls += 1
		if ms > rec.max then
			rec.max = ms
			rec.max_tick = if owner_t == Sim then self.tick else ((select(1, ...)) :: any).tick
		end
		return table.unpack(r, 1, r.n)
	end
end

-- (loaded outside the server's Coop job: Lune cannot yield across its file reads)
local MAP = WorldMap.get(map_id)
local server
server = MatchServer.new({
	make_sim = function(config)
		local sim = Sim.new(MAP, config)
		sim.profile = profile
		return sim
	end,
	send = function(peer, op, ...)
		local name = OPN[op] or tostring(op)
		if op == Protocol.OP.DELTA then
			local shared, tail = ...
			count("DELTA", buffer.len(shared) + 2 + 9)
			if shared ~= last_hashed then
				last_hashed = shared
				hash_buf(shared)
			end
			if tail ~= nil then
				count("TAIL", buffer.len(tail) + 2)
				hash_buf(tail)
			end
			return
		elseif op == Protocol.OP.SNAPSHOT then
			local _, snap = ...
			if snap ~= last_hashed then
				last_hashed = snap
				hash_buf(snap)
			end
		end
		local n = 9
		for i = 1, select("#", ...) do
			n += size_of((select(i, ...)))
		end
		count(name, n)
	end,
	peers = function()
		return peers
	end,
	now_ms = function()
		return now_ms
	end,
	log = function() end,
	seed = function()
		return seed
	end,
	unlocks_of = function()
		return Defs.UNLOCK_ALL
	end,
	card_perks_of = function()
		return { luck = false, extra = false }
	end,
	cosmetics_of = function()
		return { skin = "skin_common_1", flag = nil }
	end,
	bot_faces = (function()
		local t = {}
		for i = 1, 60 do
			t[i] = 1000000 + i
		end
		return t
	end)(),
	lobby = {
		countdown = function()
			return 0
		end,
		info = function()
			return {
				map_id = map_id,
				max = max,
				mode = mode,
				teams = if mode == "team" then 2 else nil,
			}
		end,
		on_start = function(h)
			return math.max(0, max - h)
		end,
		bot_names = function(n, taken)
			local out = {}
			local i = 0
			while #out < n do
				i += 1
				local nm = "Bot" .. tostring(i)
				if not taken[nm] then
					table.insert(out, nm)
				end
			end
			return out
		end,
		on_over = function() end,
		on_closed = function() end,
	},
})

-- humans join
local who_of = {}
for i = 1, humans do
	local peer = { id = i }
	table.insert(peers, peer)
	who_of[peer] = { uid = tostring(100000 + i), name = "Human" .. i }
	server:on_client(peer, who_of[peer], Protocol.OP.JOIN)
end

-- the server builds the match (a Coop job over frames)
local frames = 0
while server:stage() ~= "spawn" and server:stage() ~= "playing" do
	now_ms += 16
	server:process(0.016)
	frames += 1
	if frames > 100000 then
		error("the match never started: " .. server:stage())
	end
end
local sim = server:sim()
print(fmt("W start: map %s, %d humans + %d bot players, %d owners, build frames %d", map_id, humans, max - humans, sim.owner_total, frames))

-- the humans' brains (r_human), submitting through the real intent path
local brains = {}
local pending = {}
local function capture(_, owner, it)
	table.insert(pending, { owner, it })
end
local peer_of_owner = {}
for _, peer in peers do
	local part = server:participant(peer)
	if part and part.owner ~= 0 then
		peer_of_owner[part.owner] = peer
		table.insert(brains, { peer = peer, think = Human(sim, part.owner) })
	end
end

-- measurement wrappers
local clock = os.clock
local st_total, st_sim, st_enc = {}, {}, {}
local orig_step = MatchServer._server_step
local cur_total = 0.0
server._server_step = function(self)
	local t = clock()
	orig_step(self)
	cur_total = (clock() - t) * 1000
end

local function pct(list, p)
	if #list == 0 then
		return 0
	end
	local s = table.clone(list)
	table.sort(s)
	return s[math.max(1, math.floor(#s * p + 0.5))]
end
local function avg(list)
	local a = 0
	for _, x in list do
		a += x
	end
	return if #list > 0 then a / #list else 0
end

local ticks = minutes * 600
local late_from = math.max(0, ticks - late * 600)
local late_total, late_sim, late_enc = {}, {}, {}
local late_bytes, late_s = {}, 0
local minute_bytes = {}
local heap_peak = 0
local enc_before = 0
print("W minute | step p50 / p99 / max ms | sim avg | encode avg | rest avg | per client B/s: DELTA TAIL LOBBY COSM SNAP | owners alive, tiles/tick")
local tiles_sum = 0
local slow = {}
local wall0 = clock()
for tick = 1, ticks do
	-- the humans think and send their orders (not timed: that is the clients' work)
	local real_submit = sim.submit
	sim.submit = capture
	for _, b in brains do
		b.think()
	end
	sim.submit = nil
	for _, p in pending do
		local peer = peer_of_owner[p[1]]
		local payload = Protocol.encode_intent(p[2])
		if payload ~= nil and peer ~= nil then
			server:on_client(peer, who_of[peer], Protocol.OP.INTENT, payload)
		end
	end
	table.clear(pending)
	local _ = real_submit
	-- one server frame of one tick
	local enc0 = server.stats.encode_ms_total
	local sim_steps0 = server.stats.step_ms_total
	local prof0 = if profile then table.clone(sim.prof) else nil
	now_ms += 100
	cur_total = 0
	server:process(0.1)
	local sim_ms = server.stats.step_ms_total - sim_steps0
	local enc_ms = server.stats.encode_ms_total - enc0
	if prof0 ~= nil then
		-- the slowest ticks and where their time went
		local parts = {}
		for i, name in Sim.PROF_NAMES do
			local d = (sim.prof[i] - prof0[i]) / 1000
			if d >= 1 then
				table.insert(parts, fmt("%s %.1f", name, d))
			end
		end
		table.insert(slow, { ms = cur_total, line = fmt("tick %d (%.1f s): %.1f ms = sim %.1f + encode %.1f | %s", sim.tick, sim.tick / 10, cur_total, sim_ms, enc_ms, table.concat(parts, ", ")) })
		if #slow > 40 then
			table.sort(slow, function(a, b)
				return a.ms > b.ms
			end)
			for i = #slow, 13, -1 do
				slow[i] = nil
			end
		end
	end
	table.insert(st_total, cur_total)
	table.insert(st_sim, sim_ms)
	table.insert(st_enc, enc_ms)
	if tick > late_from then
		table.insert(late_total, cur_total)
		table.insert(late_sim, sim_ms)
		table.insert(late_enc, enc_ms)
	end
	local heap = collectgarbage("count")
	if heap > heap_peak then
		heap_peak = heap
	end
	if tick % 600 == 0 or server:stage() == "over" or server:sim() == nil then
		local n = math.max(1, #peers)
		local secs = #st_total / 10
		local row = {}
		for _, k in { "DELTA", "TAIL", "LOBBY", "COSMETICS", "SNAPSHOT" } do
			table.insert(row, fmt("%6.0f", (bytes_by[k] or 0) / n / secs))
			if tick > late_from then
				late_bytes[k] = (late_bytes[k] or 0) + (bytes_by[k] or 0)
			end
		end
		if tick > late_from then
			late_s += secs
		end
		local alive = 0
		local s2 = server:sim() or sim
		for id = 1, s2.owner_total do
			if s2.o_alive[id] == 1 and s2.o_kind[id] ~= Defs.KIND_TRIBE then
				alive += 1
			end
		end
		local rest = {}
		for i = 1, #st_total do
			rest[i] = st_total[i] - st_sim[i] - st_enc[i]
		end
		print(
			fmt(
				"W %2d | %6.2f / %6.2f / %6.2f | %6.2f | %5.2f | %5.2f | %s | %d alive",
				tick // 600,
				pct(st_total, 0.5),
				pct(st_total, 0.99),
				pct(st_total, 1.0),
				avg(st_sim),
				avg(st_enc),
				avg(rest),
				table.concat(row, " "),
				alive
			)
		)
		table.clear(st_total)
		table.clear(st_sim)
		table.clear(st_enc)
		table.clear(bytes_by)
		table.clear(msgs_by)
		if server:stage() == "over" or server:sim() == nil then
			print("W the match ended at tick " .. tick)
			break
		end
	end
end
local rest = {}
for i = 1, #late_total do
	rest[i] = late_total[i] - late_sim[i] - late_enc[i]
end
local n = math.max(1, #peers)
local lb = {}
local total_b = 0
for _, k in { "DELTA", "TAIL", "LOBBY", "COSMETICS", "SNAPSHOT" } do
	local v = (late_bytes[k] or 0) / n / math.max(late_s, 1)
	total_b += v
	table.insert(lb, fmt("%s %.0f", k, v))
end
print(
	fmt(
		"W LATE (last %d min): step avg %.2f p50 %.2f p99 %.2f max %.2f ms | sim avg %.2f | encode avg %.3f | rest avg %.3f | per client %.0f B/s (%s) | heap peak %.0f MB | wall %.1f s",
		late,
		avg(late_total),
		pct(late_total, 0.5),
		pct(late_total, 0.99),
		pct(late_total, 1.0),
		avg(late_sim),
		avg(late_enc),
		avg(rest),
		total_b,
		table.concat(lb, ", "),
		heap_peak / 1024,
		clock() - wall0
	)
)
print(fmt("W sent bytes checksum %d over %d bytes", hash, hashed_bytes))
for _, name in timers do
	local rec = timer_acc[name]
	print(fmt("W timer %s: %.1f ms in %d calls, longest %.2f ms (tick %d)", name, rec.ms, rec.calls, rec.max, rec.max_tick))
end
if profile then
	local s = server:sim() or sim
	local parts = {}
	for i, name in Sim.PROF_NAMES do
		table.insert(parts, fmt("%s %.0f ms", name, s.prof[i] / 1000))
	end
	print("W sim profile: " .. table.concat(parts, ", "))
	table.sort(slow, function(a, b)
		return a.ms > b.ms
	end)
	for i = 1, math.min(12, #slow) do
		print("W slow " .. slow[i].line)
	end
end
