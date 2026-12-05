--!nocheck
-- (round 8, agent W, perf) The once-a-second lobby info: while a match is played (or the queue is
-- idle) a peer gets it only when it changed, and at least every LOBBY_KEEPALIVE_S; the waiting
-- room's countdown and event broadcasts still go out every time.
-- Run: .bin/lune.exe run tests/lobby_quiet.luau
local MatchServer = require("../src/server/MatchServer")
local Protocol = require("../src/shared/Net/Protocol")

local fails = 0
local function expect(cond: any, what: string)
	if cond then
		print("  ok   " .. what)
	else
		fails += 1
		print("FAIL " .. what)
	end
end

local now = 0
local got = {}
local peers = { { id = 1 }, { id = 2 } }
local srv = MatchServer.new({
	make_sim = function()
		return {}
	end,
	send = function(peer, op, info)
		if op == Protocol.OP.LOBBY then
			got[peer] = (got[peer] or 0) + 1
			peer.last = info
		end
	end,
	peers = function()
		return peers
	end,
	now_ms = function()
		return now
	end,
	seed = function()
		return 1
	end,
})
local function tick_seconds(n: number)
	for _ = 1, n do
		now += 1000
		srv:process(1.0)
	end
end
local function count(p)
	return got[p] or 0
end

-- idle: the first refresh goes out, the same info again only after the keepalive
tick_seconds(1)
expect(count(peers[1]) == 1 and count(peers[2]) == 1, "idle: the first refresh reaches everyone")
tick_seconds(5)
expect(count(peers[1]) == 1, "idle: the same info is not sent again within the keepalive")
tick_seconds(5)
expect(count(peers[1]) == 2, ("idle: sent again after %.0f s"):format(MatchServer.LOBBY_KEEPALIVE_S))

-- a join is an event: it goes out at once, and the countdown then goes every second
table.clear(got)
srv:join(peers[1], { uid = "1", name = "Ann" })
expect(count(peers[1]) >= 1 and count(peers[2]) >= 1, "a join is broadcast at once")
expect(srv:stage() == "lobby", "the queue counts down")
table.clear(got)
tick_seconds(3)
expect(count(peers[1]) == 3 and count(peers[2]) == 3, "lobby: the countdown goes every second")

-- a match being played: quiet unless something changes
srv._stage = "playing"
srv._mp_sim = {}
srv._mp_started_msec = now
srv._server_step = function() end
tick_seconds(1)
table.clear(got)
tick_seconds(9)
expect(count(peers[1]) == 0, "playing: nothing new, nothing sent for 9 s (only the clock moved)")
tick_seconds(1)
expect(count(peers[1]) == 1, "playing: the keepalive")
local el = peers[1].last.elapsed_s
expect(type(el) == "number" and el > 0, "the keepalive carries the match clock")
table.clear(got)
-- someone else in the list changes what everyone's info says
srv._participants[peers[2]] = {
	uid = "2",
	key = "2",
	name = "Bo",
	owner = 0,
	active_msec = now,
	spectator = true,
	voted = false,
}
table.insert(srv._order, peers[2])
tick_seconds(1)
expect(count(peers[1]) == 1 and peers[1].last.watchers == 1, "playing: a change goes out on the next refresh")
expect(count(peers[2]) == 1 and peers[2].last.spectating == true, "... to the peer whose own info changed too")
table.clear(got)
srv:broadcast_lobby()
expect(count(peers[1]) == 1 and count(peers[2]) == 1, "an event broadcast always goes out")

-- a peer that goes away is forgotten
srv:peer_disconnected(peers[2])
expect(srv._lobby_sent[peers[2]] == nil, "a disconnected peer's last info is dropped")

if fails > 0 then
	error(fails .. " failure(s)")
end
print("lobby_quiet: all ok")
