--!nocheck
-- Ours (2026-12-03): the Barracks and the Bank, the two structure kinds this game adds to upstream's.
--   1. Defs and Rules: kinds, names, prices, the troop boost and the gold, capture rules.
--   2. SimStructures (fixture sim): build, price growth, construction, upgrade, capture, a nuke.
--   3. A real Sim: build intents through the wire format, the troop boost and the gold tick for
--      tick, and a client GameState fed only from encoded deltas sees the same buildings and income.
--   4. UIRules: the build menu, blurbs, the troop boost the HUD shows.
--   5. A real AI-only match: the AI builds neither (2026-12-04 balance), and with one of each allowed
--      (SimAIEconomy.BANK_MAX / BARRACKS_MAX 1) it builds both.
--   6. A public match's server (MatchServer on a real Sim): a participant's Barracks / Bank intents go
--      through; an unknown kind, a locked Arsenal kind and a kind name too long for the wire are
--      refused by the server's Sim and cost nothing; junk bytes never reach it.
-- Run: .bin/lune run tests/buildings.luau
require("./prelude")
require("./fixtures/fixture_maps") -- the test-only maps (Pangaea, Onion)
local F = require("./simsys_fixture")
local Defs, Ev, Rules = F.Defs, F.Ev, F.Rules
local expect, near = F.expect, F.near
local WorldMap = require("../src/shared/Core/WorldMap")
local GameState = require("../src/shared/Core/GameState")
local Sim = require("../src/shared/Core/Sim")
local Protocol = require("../src/shared/Net/Protocol")
local UICtx = require("../src/client/UI/UICtx")
local UIRules = require("../src/client/UI/UIRules")

local K = 16 -- SimState.STRUCT_KINDS: per-owner arrays are id * 16 + kind
local BAR, BANK = Defs.S_BARRACKS, Defs.S_BANK
local HUMAN = Defs.KIND_HUMAN

-- =============================================================================================
print("1. Defs and Rules")
do
	-- (round 5: kind 11 is the Arsenal's Fortress, agent N)
	expect(BAR == 9 and BANK == 10 and Defs.STRUCT_KIND_COUNT == 12, "kinds 9 and 10, 12 in all with the Fortress")
	expect(
		Defs.STRUCT_NAMES[BAR] == "barracks"
			and Defs.STRUCT_NAMES[BANK] == "bank"
			and Defs.STRUCT_TITLES[BAR] == "Barracks"
			and Defs.STRUCT_TITLES[BANK] == "Bank"
			and Defs.struct_kind_from_name("barracks") == BAR
			and Defs.struct_kind_from_name("bank") == BANK,
		"names and titles"
	)
	expect(Defs.STRUCT_UNLOCK[BAR] == 0 and Defs.STRUCT_UNLOCK[BANK] == 0, "no Arsenal unlock needed")
	expect(
		not Defs.capture_destroys(BAR)
			and not Defs.capture_destroys(BANK)
			and not Defs.capture_destroys(Defs.S_CITY)
			and Defs.capture_destroys(Defs.S_DEFENSE)
			and Defs.capture_destroys(Defs.S_ARTILLERY)
			and Defs.capture_destroys(Defs.S_RAILGUN),
		"captured Barracks and Banks change hands; posts and the Arsenal's are destroyed (as upstream)"
	)
	local bar, bank = {}, {}
	for n = 0, 5 do
		table.insert(bar, Rules.build_cost("barracks", n))
		table.insert(bank, Rules.build_cost("bank", n))
	end
	expect(table.concat(bar, ",") == "100000,200000,400000,800000,1000000,1000000", "Barracks 100K doubling to 1M")
	expect(table.concat(bank, ",") == "150000,300000,600000,1000000,1000000,1000000", "Bank 150K doubling to 1M")
	expect(
		Rules.build_cost_kind(BAR, 1) == 200000 and Rules.build_cost_kind(BANK, 1) == 300000,
		"build_cost_kind by kind number"
	)
	expect(
		Rules.is_upgradable(BAR) and Rules.is_upgradable(BANK) and not Rules.is_upgradable(Defs.S_DEFENSE),
		"both upgradable"
	)
	expect(
		Rules.BUILD_TICKS[BAR] == 40 and Rules.BUILD_TICKS[BANK] == 40 and Rules.STRUCT_HP[BAR] == 1000,
		"4 s to build, 1000 HP"
	)
	-- the troop boost: +10 %, then each level adds 0.65 x the one before, at most +25 % (2026-12-04
	-- balance; was +15 % / 0.7 / +40 %)
	expect(Rules.barracks_boost(0) == 0 and near(Rules.barracks_boost(1), 0.1), "one Barracks level: +10%")
	expect(
		near(Rules.barracks_boost(2), 0.165) and near(Rules.barracks_boost(3), 0.20725) and near(Rules.barracks_boost(4), 0.2347125),
		"diminishing: +16.5%, +20.7%, +23.5%"
	)
	expect(Rules.barracks_boost(5) == 0.25 and Rules.barracks_boost(50) == 0.25, "capped at +25%")
	local g0 = Rules.troop_growth(HUMAN, 25000, 100000, 1)
	expect(near(Rules.troop_growth(HUMAN, 25000, 100000, 1, 0.255), g0 * 1.255, 1e-9), "troop_growth x (1 + boost)")
	expect(Rules.troop_growth(HUMAN, 200000, 100000, 1, 0.4) == -100000, "over the cap it still snaps to the cap")
	expect(
		Rules.troop_growth_applied(HUMAN, 25000, 100000, 1, 0.15) >= Rules.troop_growth_applied(HUMAN, 25000, 100000, 1),
		"troop_growth_applied takes the boost"
	)
	-- the gold: 250 a second, each level 0.8 x the one before, at most 1,000 (2026-12-04 balance; was
	-- 500 up to 2,000)
	local gold = {}
	for n = 0, 4 do
		table.insert(gold, Rules.bank_income(n))
	end
	expect(table.concat(gold, ",") == "0,250,450,610,738", "Bank gold 250, 450, 610, 738 a second")
	expect(Rules.bank_income(30) == 1000 and Rules.bank_income(nil) == 0, "capped at 1,000; none without a Bank")
	expect(
		Rules.passive_income(HUMAN, 10, 2) == 1000 + 450
			and Rules.passive_income(Defs.KIND_TRIBE, 5, 1) == 500 + 250
			and Rules.passive_income(HUMAN, 0, 3) == 0,
		"passive_income + Bank gold (none without land)"
	)
end

-- =============================================================================================
print("2. SimStructures: build, prices, upgrade, capture, a nuke")
do
	local sim = F.new_sim(1)
	local A = F.owner(sim, "Alpha", HUMAN, 10000000)
	local B = F.owner(sim, "Bravo", HUMAN, 10000000)
	local c = F.claim(sim, A, 700, 120, 15)
	F.clear(sim)
	expect(sim:try_build(A, "barracks", c), "try_build barracks")
	local s1 = sim.structs[1]
	expect(
		s1 ~= nil and s1.kind == BAR and s1.owner == A and s1.level == 1 and s1.tile == c,
		"a Barracks at the click"
	)
	expect(not s1.active and s1.active_tick == sim.tick + 40, "under construction for 40 ticks")
	expect(near(sim.o_gold[A], 10000000 - 100000), "the first Barracks costs 100K")
	local adds = F.events(sim, Ev.STRUCT_ADD)
	expect(#adds == 1 and adds[1][3] == BAR and adds[1][4] == A, "STRUCT_ADD carries kind 9")
	local g = sim.o_gold[A]
	expect(sim:try_build(A, "barracks", F.tile(700, 128)), "a second Barracks")
	local s2 = sim.structs[2]
	expect(s2 ~= nil and s2.kind == BAR and near(g - sim.o_gold[A], 200000), "the second costs 200K")
	g = sim.o_gold[A]
	expect(sim:try_build(A, "bank", F.tile(692, 114)), "a Bank")
	local s3 = sim.structs[3]
	expect(
		s3 ~= nil and s3.kind == BANK and near(g - sim.o_gold[A], 150000),
		"the first Bank costs 150K (its own count, not the Barracks')"
	)
	expect(sim.o_alevel[A * K + BAR] == 0 and sim.o_slevel[A * K + BAR] == 2, "nothing active yet; 2 levels counted")
	F.advance(sim, 40)
	sim:construction_tick()
	expect(s1.active and s2.active and s3.active, "all three active after 40 ticks")
	expect(sim.o_alevel[A * K + BAR] == 2 and sim.o_alevel[A * K + BANK] == 1, "active levels 2 and 1")
	F.clear(sim)
	g = sim.o_gold[A]
	local ok, up = sim:try_build(A, "bank", s3.tile)
	expect(ok and up and s3.level == 2 and sim.structs[4] == nil, "a click on the Bank upgrades it")
	expect(near(g - sim.o_gold[A], 300000) and sim.o_alevel[A * K + BANK] == 2, "the upgrade costs 300K, level 2 at once")
	local lv = F.events(sim, Ev.STRUCT_LEVEL)
	expect(#lv == 1 and lv[1][2] == s3.sid and lv[1][3] == 2, "STRUCT_LEVEL on the upgrade")
	-- capture: the buildings change hands with their levels
	F.clear(sim)
	sim:set_owner(s3.tile, B)
	expect(not s3.dead and s3.owner == B and sim.structs[s3.sid] == s3, "a captured Bank changes hands")
	expect(
		sim.o_alevel[A * K + BANK] == 0 and sim.o_alevel[B * K + BANK] == 2 and sim.o_scount[B * K + BANK] == 1,
		"its levels go with it"
	)
	local own = F.events(sim, Ev.STRUCT_OWNER)
	expect(#own == 1 and own[1][2] == s3.sid and own[1][3] == B, "STRUCT_OWNER")
	expect(F.has_msg(sim, "Bravo captured your Bank", A), "the loser is told")
	sim:set_owner(s1.tile, B)
	expect(s1.owner == B and sim.o_alevel[B * K + BAR] == 1 and sim.o_alevel[A * K + BAR] == 1, "a captured Barracks")
	-- land lost to nobody (a nuke's crater) destroys it; so does the blast
	F.clear(sim)
	local n = sim:_spawn_nuke(Defs.N_ATOM, B, s2.tile, s2.tile, 1)
	sim:_detonate(n)
	expect(s2.dead and sim.o_alevel[A * K + BAR] == 0 and sim.o_scount[A * K + BAR] == 0, "an Atom Bomb destroys a Barracks")
	expect(#F.events(sim, Ev.STRUCT_DEL) >= 1, "STRUCT_DEL")
end

-- =============================================================================================
print("3. A real Sim over the wire: intents, troops, gold, the client's mirror")
do
	local map = WorldMap.get("onion")
	local W = map.W
	-- an inland spot: land all around within r tiles
	local function inland(r: number): number
		for y = r, map.H - r - 1, 6 do
			for x = r, W - r - 1, 6 do
				local t = y * W + x
				local all = true
				for dy = -r, r, 3 do
					for dx = -r, r, 3 do
						if not map:is_land(t + dy * W + dx) then
							all = false
							break
						end
					end
					if not all then
						break
					end
				end
				if all then
					return t
				end
			end
		end
		return -1
	end
	local start, room = -1, 0
	for _, r in { 40, 32, 26, 22 } do
		start = inland(r)
		if start >= 0 then
			room = r
			break
		end
	end
	expect(start >= 0, ("an inland start on Onion (land %d tiles around)"):format(room))
	local sim = Sim.new(map, { seed = 3, difficulty = 1, tribes = 0, max_humans = 1, nations = false })
	local h = sim:add_human("me", "Me")
	expect(sim:human_start(h, start), "spawn accepted")
	local n = 0
	while sim.phase ~= Defs.PHASE_PLAYING and n < 600 do
		sim:step()
		n += 1
	end
	expect(sim.phase == Defs.PHASE_PLAYING, "playing")
	-- more land, then the client's mirror from a snapshot through the wire format
	for _, t in sim:disk_tiles(start, room - 2, true) do
		if map:is_land(t) and buffer.readi32(sim.owner, t * 4) == 0 then
			sim:set_owner(t, h)
		end
	end
	sim.o_gold[h] = 5000000
	local gs = GameState.new(map)
	gs:load_snapshot(Protocol.decode_snapshot(Protocol.encode_snapshot(sim:snapshot())))
	gs.local_owner = h
	local function step()
		local d = sim:step()
		gs:apply_delta(Protocol.decode_delta(Protocol.encode_delta(d, nil, W)))
		return d
	end
	local function send(it): any
		local back = Protocol.decode_intent(Protocol.encode_intent(it))
		if back ~= nil then
			sim:submit(h, back)
		end
		return back
	end
	local i1 = send({ type = "build", kind = "barracks", tile = start })
	local i2 = send({ type = "build", kind = "bank", tile = start + 18 })
	expect(
		i1 ~= nil and i1.kind == "barracks" and i1.tile == start and i2 ~= nil and i2.kind == "bank",
		"build intents round-trip the wire with the new kind names"
	)
	step()
	local bar, bank
	for _, s in sim.struct_list do
		if not s.dead and s.owner == h then
			if s.kind == BAR then
				bar = s
			elseif s.kind == BANK then
				bank = s
			end
		end
	end
	expect(bar ~= nil and bank ~= nil, "the Sim built both")
	expect(near(sim.o_gold[h], 5000000 - 100000 - 150000 + sim.o_income[h] / Defs.TICK_RATE, 1e-6), "and charged 250K")
	local mb, mk = gs.structures[bar and bar.sid or -1], gs.structures[bank and bank.sid or -1]
	expect(
		mb ~= nil and mb.kind == BAR and mb.owner == h and mk ~= nil and mk.kind == BANK and mk.owner == h,
		"the client's mirror has both, kinds 9 and 10"
	)
	for _ = 1, 40 do
		step()
	end
	expect(bar.active and bank.active, "both finished")
	send({ type = "build", kind = "barracks", tile = bar.tile, amount = 2 })
	step()
	expect(bar.level == 3 and sim.o_alevel[h * K + BAR] == 3, "a bulk upgrade intent: Barracks level 3")
	expect(gs.structures[bar.sid].level == 3, "the mirror sees level 3")
	-- troops: the boost of 3 levels, tick for tick
	local troops = sim.o_troops[h]
	local plain = troops
	local exact = true
	for _ = 1, 100 do
		local cap = sim.R.max_troops(HUMAN, sim.o_tiles[h], sim.o_alevel[h * K + Defs.S_CITY], sim.difficulty)
		troops += Rules.troop_growth_applied(HUMAN, troops, cap, sim.difficulty, Rules.barracks_boost(3))
		plain += Rules.troop_growth_applied(HUMAN, plain, cap, sim.difficulty)
		step()
		exact = exact and sim.o_troops[h] == troops
	end
	expect(exact, ("100 ticks of troop growth with 3 Barracks levels, tick for tick (%d troops)"):format(troops))
	expect(troops > plain, ("more than without (%d vs %d)"):format(troops, plain))
	-- gold: the Bank's 250 a second on top of the 1,000
	expect(sim.o_income[h] == Rules.passive_income(HUMAN, sim.o_tiles[h], 1), "income = passive + one Bank level")
	expect(sim.o_income[h] == 1250, "1,000 + 250 gold a second")
	local g0 = sim.o_gold[h]
	step()
	expect(near(sim.o_gold[h] - g0, 125, 1e-6), "125 gold a tick")
	for _ = 1, 5 do
		step()
	end
	local mo = gs:get_owner(h)
	expect(mo ~= nil and mo.income == 1250, "the client's mirror shows 1,250 a second")
	-- the HUD's numbers on the mirror
	local ctx = setmetatable({
		state = gs,
		session = {
			has_unlock = function()
				return true
			end,
		},
	}, { __index = UICtx })
	ctx.me = function()
		return h
	end
	local ur = UIRules.new(ctx)
	expect(near(ur:troop_boost(), Rules.barracks_boost(3)), "UIRules.troop_boost = the Sim's boost")
	expect(ur:cost("barracks") == 800000 and ur:cost("bank") == 300000, "next prices: Barracks 800K, Bank 300K")
	expect(sim.phase == Defs.PHASE_PLAYING, "still playing")
end

-- =============================================================================================
print("4. UIRules: the build menu")
do
	local function has(list, v)
		return table.find(list, v) ~= nil
	end
	expect(has(UIRules.BUILD_KINDS, "barracks") and has(UIRules.BUILD_KINDS, "bank"), "both in BUILD_KINDS")
	expect(has(UIRules.ACTIONS, "barracks") and has(UIRules.ACTIONS, "bank"), "both in ACTIONS")
	expect(#UIRules.HOTKEYS == #UIRules.ACTIONS, "a hotkey slot for every action")
	local seen, dup, zoom = {}, false, false
	for _, k in UIRules.HOTKEYS do
		if k ~= "" then
			dup = dup or seen[k] ~= nil
			seen[k] = true
		end
		zoom = zoom or k == "-" or k == "="
	end
	expect(not dup and not zoom, "no hotkey twice, none on the zoom keys (- and =)")
	expect(has(UIRules.UPGRADABLE, "barracks") and has(UIRules.UPGRADABLE, "bank"), "both upgradable in the UI")
	expect(UIRules.TITLES.barracks == "Barracks" and UIRules.TITLES.bank == "Bank", "titles")
	expect(UIRules.SHORT.barracks ~= nil and UIRules.SHORT.bank ~= nil, "short labels")
	local b1, b2 = UIRules.blurb("barracks"), UIRules.blurb("bank")
	print("    " .. b1)
	print("    " .. b2)
	expect(
		b1:find("10%", 1, true) ~= nil and b1:find("25%", 1, true) ~= nil and not b1:find("{", 1, true),
		"Barracks blurb with its numbers"
	)
	expect(b2:find("250", 1, true) ~= nil and not b2:find("{", 1, true), "Bank blurb with its number")
	local function ascii(text: string): boolean
		for i = 1, #text do
			local c = string.byte(text, i)
			if c < 32 or c > 126 then
				return false
			end
		end
		return true
	end
	expect(ascii(b1) and ascii(b2) and #b1 <= 100 and #b2 <= 100, "plain ASCII, short")
end

-- =============================================================================================
print("5. The AI and both kinds (Pangaea, Standard, AI only)")
do
	local SimAIEconomy = require("../src/shared/Core/SimAIEconomy")
	-- the minute (of play) a nation first had a Bank / a Barracks in the first 10 min, -1 never
	local function first_seen(): (number, number)
		local map = WorldMap.get("pangaea")
		local sim = Sim.new(map, { seed = 2, difficulty = 1, max_humans = 0 })
		local seen_bank, seen_bar = -1, -1
		for i = 1, 6000 do
			sim:step()
			if i % 60 == 0 and sim.phase == Defs.PHASE_PLAYING then
				for id = 1, sim.owner_total do
					if sim.o_kind[id] == Defs.KIND_NATION then
						if seen_bank < 0 and sim.o_slevel[id * K + BANK] > 0 then
							seen_bank = sim.tick - sim.playing_since
						end
						if seen_bar < 0 and sim.o_slevel[id * K + BAR] > 0 then
							seen_bar = sim.tick - sim.playing_since
						end
					end
				end
				if seen_bank >= 0 and seen_bar >= 0 then
					break
				end
			end
		end
		return seen_bank, seen_bar
	end
	-- 2026-12-04 balance: any AI Bank or Barracks made AI-only matches end faster than upstream's
	expect(SimAIEconomy.BANK_MAX == 0 and SimAIEconomy.BARRACKS_MAX == 0, "the AI builds no Bank and no Barracks")
	local b0, k0 = first_seen()
	expect(b0 < 0 and k0 < 0, "no nation builds either in 10 min")
	local bank_max, bar_max = SimAIEconomy.BANK_MAX, SimAIEconomy.BARRACKS_MAX
	SimAIEconomy.BANK_MAX, SimAIEconomy.BARRACKS_MAX = 1, 1
	local seen_bank, seen_bar = first_seen()
	SimAIEconomy.BANK_MAX, SimAIEconomy.BARRACKS_MAX = bank_max, bar_max
	expect(seen_bank >= 0, ("one allowed: a nation builds a Bank (%.1f min into play)"):format(seen_bank / 600))
	expect(seen_bar >= 0, ("one allowed: a nation builds a Barracks (%.1f min into play)"):format(seen_bar / 600))
	expect(seen_bar < 0 or seen_bar > 1200, "no Barracks before the land grab is over (NATION_WAR_AGE)")
end

-- =============================================================================================
print("6. MatchServer: what a participant may build")
do
	local U = require("./net_util")
	local MatchServer = require("../src/server/MatchServer")
	local Stars = require("../src/shared/Data/Stars")
	U.use_zstd(Protocol)
	local server = MatchServer.new({
		send = function(peer, op, ...)
			table.insert(peer.inbox, table.pack(op, ...))
		end,
		peers = function()
			return {}
		end,
		now_ms = function()
			return 0
		end,
		make_sim = function()
			return nil
		end,
		unlocks_of = function(peer)
			return peer.mask
		end,
		on_result = function() end,
	})
	local map = WorldMap.get("onion")
	local sim = Sim.new(map, { seed = 5, difficulty = 0, tribes = 0, nations = false, max_humans = 2, spawn_ticks = 30 })
	server._mp_sim = sim
	server._tracker = Stars.Tracker.new(sim)
	server._stage = "spawn"
	local peer = { name = "Alice", inbox = {}, mask = 0 }
	server._participants[peer] =
		{ uid = "1", key = "Alice", name = "Alice", owner = 0, active_msec = 0, spectator = false, voted = false }
	table.insert(server._order, peer)
	server:_ensure_owner(peer)
	local a = server._participants[peer].owner
	expect(a > 0 and sim.o_unlock[a] == 0, "a participant with no Arsenal unlocks")
	-- a start with room around it
	local start = -1
	for k = 0, map.land_count - 1, 97 do
		local t = map:land_tile(k)
		local x, y = t % map.W, t // map.W
		if x > 40 and y > 40 and x < map.W - 40 and y < map.H - 40 and map:is_contestable(t) then
			local ok = true
			for _, d in { -30, 30, -30 * map.W, 30 * map.W } do
				ok = ok and map:is_land(t + d)
			end
			if ok then
				start = t
				break
			end
		end
	end
	sim:submit(a, { type = "spawn", tile = start })
	for _ = 1, 200 do
		server:_step_once()
		if sim.phase == Defs.PHASE_PLAYING and sim.o_spawned[a] == 1 then
			break
		end
	end
	expect(sim.phase == Defs.PHASE_PLAYING and sim.o_spawned[a] == 1, "playing")
	for _, t in sim:disk_tiles(start, 26, true) do
		if map:is_land(t) and buffer.readi32(sim.owner, t * 4) == 0 then
			sim:set_owner(t, a)
		end
	end
	sim.o_gold[a] = 1000000
	local function send(it): boolean
		local b = Protocol.encode_intent(it)
		return b ~= nil and server:intent(peer, b)
	end
	local function count(kind: number): number
		return sim:struct_count(a, kind)
	end
	-- refused: an unknown kind, a locked Arsenal kind; neither costs anything
	local g0 = sim.o_gold[a]
	expect(send({ type = "build", kind = "castle", tile = start }), "an unknown kind reaches the Sim (the wire allows any name)")
	expect(send({ type = "build", kind = "railgun", tile = start }), "so does a locked one")
	server:_step_once()
	local total = 0
	for k = 0, Defs.STRUCT_KIND_COUNT - 1 do
		total += count(k)
	end
	expect(total == 0 and sim.o_gold[a] >= g0, "the Sim builds neither and takes no gold")
	-- a kind name longer than the wire allows; junk bytes (refused before the Sim)
	local dropped = server.stats.intents_dropped
	local long = Protocol.encode_intent({ type = "build", kind = string.rep("b", 40), tile = start })
	local back = if long ~= nil then Protocol.decode_intent(long) else nil
	expect(long == nil or (back ~= nil and #back.kind <= 16), "a kind name too long is cut to 16 characters on the wire")
	if long ~= nil then
		server:intent(peer, long)
		server:_step_once()
		expect(sim:struct_total() == 0, "and the Sim refuses it as unknown")
	end
	local junk = buffer.create(6)
	buffer.writeu32(junk, 0, 0xFFFFFFFF)
	expect(not server:intent(peer, junk), "junk bytes are dropped")
	expect(server.stats.intents_dropped > dropped, "and counted as dropped")
	-- allowed: Barracks and Bank need no unlock
	g0 = sim.o_gold[a]
	expect(send({ type = "build", kind = "barracks", tile = start }), "a Barracks intent")
	expect(send({ type = "build", kind = "bank", tile = start + 18 }), "a Bank intent")
	server:_step_once()
	expect(count(BAR) == 1 and count(BANK) == 1, "both built from a participant's intents")
	expect(sim.o_gold[a] < g0 - 249000, "and paid for (250K)")
	-- no gold, no Bank
	sim.o_gold[a] = 0
	send({ type = "build", kind = "bank", tile = start - 18 })
	server:_step_once()
	expect(count(BANK) == 1, "a Bank the player can't pay for is refused")
end

F.finish("buildings")
