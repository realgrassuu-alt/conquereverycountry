--!nocheck
-- (this fork: story) The story while the player plays: UI/StoryEvents, the runner's pure half.
--   1. read(): the data's events checked; unknown fields ignored, broken ones left out.
--   2. due() / mark(): the match clock, the land shares, after + delay, once each, nothing after the
--      end, nothing in the tutorial, nothing over a story card, a line waits for room on the radio.
--   3. Every mission's events, on a made-up match that runs to the goal: each fires, once.
--   4. The local Sim (a real Sim on the Pangaea test map, the player and the boss side by side): the
--      bomb's target (the player's land, at the border, never near the capital), the launch (with no
--      silo and no gold: the boss is given the gold, then pays it), the attack over the border, the
--      gift (gold, troops up to the cap), the pings; a player too small for a bomb gets none.
-- Run: .bin/lune run tests/story_events.luau
require("./prelude")
require("./fixtures/fixture_maps")
local StoryEvents = require("../src/client/UI/StoryEvents")
local Campaign = require("../src/shared/Data/Campaign")
local Defs = require("../src/shared/Core/Defs")
local WorldMap = require("../src/shared/Core/WorldMap")
local Sim = require("../src/shared/Core/Sim")

local fails = 0
local function expect(c: any, w: string)
	if c then
		print("  ok   " .. w)
	else
		fails += 1
		print("  FAIL " .. w)
	end
end

local function line(who, text, mood)
	return { who = who, text = text, mood = mood }
end

-- =============================================================================================
print("1. read()")
do
	local level = {
		events = {
			{ id = "a", at = 30, say = line("atlas", "Hello"), wobble = 7 }, -- unknown field: ignored
			{ land = 0.1, ping = "player_capital", fx = "alarm" },
			{ after = "a", delay = 12, gift = { from = "boulder", gold = 1000 } },
			{ at = 10 }, -- nothing to do: dropped
			{ say = line("atlas", "When?") }, -- no WHEN: dropped
			{ after = "zzz", say = line("atlas", "Never") }, -- names nobody: dropped
			{ id = "late", after = "late", say = line("atlas", "Myself") }, -- itself: dropped
			{ at = 5, land = 0.2, say = line("atlas", "Both") }, -- two WHENs: the first (at)
			{ boss_land = 0.3, nuke = { kind = "mega", target = "player_border" }, ping = "moon", fx = "rain" }, -- nothing valid
			{ boss_land = 0.3, nuke = { kind = "hydrogen", target = "anywhere" }, attack = { share = 3 } },
			{
				at = 60,
				scene = {
					line("rust", string.rep("x", 140)),
					{ narrate = "Far away." },
					"not a step",
					line("rust", "3"),
					line("rust", "4"),
					line("rust", "5"),
				},
			},
			{ at = 1, gift = { from = "gull", gold = 0, troops = 0 } }, -- an empty gift: dropped
			{ after = "a", delay = 9000, say = line("atlas", "Much later") },
			"junk",
			{ at = 0 / 0, say = line("atlas", "NaN") }, -- a NaN clock: no WHEN
		},
	}
	local evs = StoryEvents.read(level)
	expect(#evs == 7, "7 events of 15 are usable (got " .. #evs .. ")")
	expect(evs[1].id == "a" and evs[1].when == "at" and evs[1].value == 30 and evs[1].say.text == "Hello", "an `at` with a line")
	expect(evs[1].wobble == nil, "an unknown field is not carried")
	expect(evs[2].when == "land" and evs[2].ping == "player_capital" and evs[2].fx == "alarm", "a land share with a ping and an fx")
	expect(evs[3].when == "after" and evs[3].after == "a" and evs[3].value == 12, "after + delay")
	expect(evs[3].gift.gold == 1000 and evs[3].gift.troops == 0 and evs[3].gift.from == "boulder", "a gift")
	expect(evs[4].when == "at" and evs[4].value == 5, "two WHENs: `at` wins")
	expect(evs[5].nuke.kind == "hydrogen" and evs[5].nuke.target == "player_border", "a nuke: its target is the player's border")
	expect(evs[5].attack.share == StoryEvents.SHARE_MAX, "an attack's share is clamped")
	local sc = evs[6].scene
	expect(#sc == StoryEvents.STEPS_MAX, "a scene keeps at most " .. StoryEvents.STEPS_MAX .. " usable steps")
	expect(#sc[1].text == StoryEvents.STEP_MAX and string.sub(sc[1].text, -3) == "...", "a long step is cut")
	expect(sc[2].narrate == "Far away.", "a narrator's step")
	expect(evs[7].value == StoryEvents.DELAY_MAX, "after's delay is clamped")
	for i, ev in evs do
		expect(ev.n == i, "event " .. i .. " is numbered " .. i)
	end
	expect(#StoryEvents.read(nil) == 0 and #StoryEvents.read({}) == 0 and #StoryEvents.read({ events = 5 }) == 0, "no events: none")
end

-- =============================================================================================
print("2. due() / mark()")
do
	local evs = StoryEvents.read({
		events = {
			{ id = "one", at = 10, say = line("atlas", "One") },
			{ land = 0.1, say = line("atlas", "Land") },
			{ boss_land = 0.2, scene = { line("rust", "Mine!") } },
			{ after = "one", delay = 5, ping = "boss_capital" },
		},
	})
	local run = StoryEvents.new_run(evs)
	local function facts(t, land, boss)
		return { t = t, land = land, boss_land = boss }
	end
	expect(StoryEvents.due(run, facts(0, 0, 0)) == nil, "nothing at the start")
	local e = StoryEvents.due(run, facts(10, 0, 0))
	expect(e ~= nil and e.n == 1, "the clock's event at 10 s")
	StoryEvents.mark(run, e, 10)
	expect(StoryEvents.due(run, facts(11, 0, 0)) == nil, "once: not again, and `after` waits its delay")
	e = StoryEvents.due(run, facts(15, 0, 0))
	expect(e ~= nil and e.n == 4, "after + 5 s")
	StoryEvents.mark(run, e, 15)
	expect(StoryEvents.due(run, facts(16, 0.099, nil)) == nil, "the land share below the mark: nothing")
	local f = facts(16, 0.1, nil)
	f.radio_full = true
	expect(StoryEvents.due(run, f) == nil, "a line waits while the radio is full")
	f.radio_full = false
	e = StoryEvents.due(run, f)
	expect(e ~= nil and e.n == 2, "the land share reached")
	StoryEvents.mark(run, e, 16)
	expect(StoryEvents.due(run, facts(17, 0.1, nil)) == nil, "no boss share (no boss, or he is out): his event waits")
	f = facts(17, 0.1, 0.25)
	f.busy = true
	expect(StoryEvents.due(run, f) == nil, "nothing over a story card")
	f.busy = false
	f.radio_full = true
	e = StoryEvents.due(run, f)
	expect(e ~= nil and e.n == 3, "a scene does not wait for the radio")
	f.over = true
	expect(StoryEvents.due(run, f) == nil, "nothing once the match is decided")
	f.over = false
	f.hold = true
	expect(StoryEvents.due(run, f) == nil, "nothing while the tutorial's steps run")
	StoryEvents.mark(run, e, 17)
	expect(run.count == 4 and StoryEvents.due(run, facts(999, 1, 1)) == nil, "all four fired, each once")
	-- the order: the first due event goes first, a later due one waits for it
	local run2 = StoryEvents.new_run(StoryEvents.read({
		events = {
			{ land = 0.2, say = line("atlas", "A") },
			{ at = 5, say = line("atlas", "B") },
		},
	}))
	local f2 = { t = 10, land = 0.5, radio_full = true }
	expect(StoryEvents.due(run2, f2) == nil, "the first due one waits for the radio: so does the next")
	f2.radio_full = false
	expect(StoryEvents.due(run2, f2).n == 1, "the data's order")
	-- a retry: a new run starts fresh
	local again = StoryEvents.new_run(evs)
	expect(again.count == 0 and StoryEvents.due(again, facts(10, 0, 0)).n == 1, "a new run: everything again")
	-- find / describe
	expect(StoryEvents.find(run, "one").n == 1 and StoryEvents.find(run, 3).n == 3 and StoryEvents.find(run, "3").n == 3, "find by id or number")
	expect(StoryEvents.find(run, "nope") == nil and StoryEvents.find(run, 99) == nil, "find: nothing")
	local d = StoryEvents.describe(evs[4], run)
	expect(string.find(d, "after=one+5s", 1, true) ~= nil and string.find(d, "ping=boss_capital", 1, true) ~= nil and string.find(d, "[fired 15s]", 1, true) ~= nil, "describe: " .. d)
end

-- =============================================================================================
print("3. Every mission's events")
do
	for _, level in Campaign.LEVELS do
		local raw = level.events or {}
		local evs = StoryEvents.read(level)
		expect(#evs == #raw, string.format("%s: all %d events read", level.id, #raw))
		local acts = 0
		for _, ev in evs do
			if ev.nuke or ev.attack or ev.gift then
				acts += 1
			end
			if level.tutorial then
				expect(ev.say ~= nil and ev.scene == nil and ev.nuke == nil and ev.attack == nil and ev.gift == nil, level.id .. " (the tutorial): radio lines only")
			end
		end
		if level.number >= 3 then
			expect(acts >= 1, string.format("%s: a real action (%d)", level.id, acts))
		end
		-- a made-up match: both shares climb to just under the goal in 15 minutes, a second a step
		local run = StoryEvents.new_run(evs)
		local goal = level.goal or 0.5
		for t = 0, 1200 do
			local k = math.min(t / 900, 1)
			local f = { t = t, land = k * (goal - 0.001), boss_land = if #(level.rivals or { 1 }) > 0 then k * (goal - 0.001) else nil }
			-- (one a step: a card or a line takes the step it fired on)
			local ev = StoryEvents.due(run, f)
			if ev ~= nil then
				StoryEvents.mark(run, ev, t)
			end
		end
		local missing = {}
		for _, ev in evs do
			if run.fired[ev.n] == nil then
				table.insert(missing, StoryEvents.describe(ev))
			end
		end
		expect(#missing == 0, string.format("%s: every event fires once (%d/%d) %s", level.id, run.count, #evs, table.concat(missing, "; ")))
	end
end

-- =============================================================================================
print("4. The local Sim")
local readi32 = buffer.readi32
local function new_match(r_me: number, r_boss: number)
	local map = WorldMap.get("pangaea")
	local sim = Sim.new(map, { seed = 4, difficulty = 0, tribes = 0, nations = false, max_humans = 2, spawn_ticks = 20 })
	local me = sim:add_human("me", "Me")
	local boss = sim:add_human("boss", "Cpt Rust")
	local W = map.W
	-- two starts side by side with land between them
	local a, b = -1, -1
	for k = 0, map.land_count - 1, 13 do
		local t = map:land_tile(k)
		local x, y = t % W, t // W
		if x > 40 and y > 40 and x < W - 120 and y < map.H - 40 and map:is_contestable(t) then
			local ok = true
			for dx = -30, 110, 10 do
				for dy = -30, 30, 15 do
					ok = ok and map:is_land(t + dy * W + dx)
				end
			end
			if ok then
				a, b = t, t + 100
				break
			end
		end
	end
	assert(a >= 0, "the Pangaea map has room for two")
	sim:submit(me, { type = "spawn", tile = a })
	sim:submit(boss, { type = "spawn", tile = b })
	for _ = 1, 200 do
		sim:step()
		if sim.phase == Defs.PHASE_PLAYING and sim.o_spawned[me] == 1 and sim.o_spawned[boss] == 1 then
			break
		end
	end
	for _, t in sim:disk_tiles(a, r_me, true) do
		if readi32(sim.owner, t * 4) == 0 then
			sim:set_owner(t, me)
		end
	end
	for _, t in sim:disk_tiles(b, r_boss, true) do
		if readi32(sim.owner, t * 4) == 0 then
			sim:set_owner(t, boss)
		end
	end
	-- a while in, past the spawn shields (Rules.SPAWN_SHIELD_TICKS)
	for _ = 1, 60 do
		sim:step()
	end
	sim.o_shield_until[me] = 0
	sim.o_shield_until[boss] = 0
	return sim, me, boss, a, b
end

do
	local sim, me, boss, a, b = new_match(70, 45)
	expect(sim.phase == Defs.PHASE_PLAYING, "a match in play")
	expect(sim:borders(me, boss), "the player and the boss touch")
	local inner, outer = sim.R.nuke_radii(Defs.N_ATOM)
	print(string.format("       (atom radii %.1f / %.1f tiles; player %d tiles, boss %d)", inner, outer, sim.o_tiles[me], sim.o_tiles[boss]))
	local cap = StoryEvents.capital(sim, me)
	expect(cap == a, "the player's capital is the tile they started on")
	expect(StoryEvents.capital(sim, boss) == b, "so is the boss's")
	local bt = StoryEvents.border_tile(sim, me, boss)
	expect(bt >= 0 and readi32(sim.owner, bt * 4) == me, "the border tile is the player's")
	local touches = false
	for _, d in { -1, 1, -sim.W, sim.W } do
		touches = touches or readi32(sim.owner, (bt + d) * 4) == boss
	end
	expect(touches, "and touches the boss's land")
	local bb = StoryEvents.border_tile(sim, boss, me)
	expect(bb >= 0 and readi32(sim.owner, bb * 4) == boss, "the boss's border tile is his")
	local t = StoryEvents.nuke_target(sim, boss, me, Defs.N_ATOM)
	expect(t >= 0 and readi32(sim.owner, t * 4) == me, "the bomb's target is the player's land")
	local gap = math.sqrt(sim.range_d2(t, cap))
	expect(gap >= outer + StoryEvents.CAPITAL_GAP - 1e-6, string.format("never near the capital (%.1f tiles away, blast %.1f)", gap, outer))
	local to_border = math.sqrt(sim.range_d2(t, bt))
	expect(to_border <= 40, string.format("near the border with the boss (%.1f tiles from it)", to_border))
	-- most of the blast falls on the player's side, not on the boss's own land
	local mine_n, his_n = 0, 0
	for _, c in sim:disk_tiles(t, outer, true) do
		local o = readi32(sim.owner, c * 4)
		if o == me then
			mine_n += 1
		elseif o == boss then
			his_n += 1
		end
	end
	expect(his_n * 4 <= mine_n + his_n, string.format("the blast is mostly the player's land (player %d, boss %d tiles)", mine_n, his_n))
	-- pings
	expect(StoryEvents.ping_tile(sim, "player_capital", me, boss) == cap, "ping: the player's capital")
	expect(StoryEvents.ping_tile(sim, "boss_capital", me, boss) == b, "ping: the boss's capital")
	expect(StoryEvents.ping_tile(sim, "player_border", me, boss, t) == t, "ping: the player's border is where the bomb lands")
	expect(StoryEvents.ping_tile(sim, "player_border", me, boss) == bt, "ping: the player's border, no bomb")
	expect(StoryEvents.ping_tile(sim, "boss_border", me, boss) == bb, "ping: the boss's border")
	expect(StoryEvents.ping_tile(sim, "moon", me, boss) == -1, "ping: nothing else")
	-- the launch: no silo, no gold
	sim.o_gold[boss] = 0
	local before = #sim.nukes
	local ok, at, how = StoryEvents.nuke(sim, boss, me, "atom", t)
	expect(ok and at == t and how == "capital", "the boss launches from his capital (" .. tostring(how) .. ")")
	expect(#sim.nukes == before + 1, "one missile in the air")
	local n = sim.nukes[#sim.nukes]
	expect(n.owner == boss and n.to_tile == t and n.from_tile == b and n.target_owner == me, "the boss's, at the target, from his capital")
	expect(sim.o_gold[boss] == 0, "given the gold first, then paid it")
	expect(sim:grudge_of(me, boss), "the player holds a grudge")
	local land_before = sim.o_tiles[me]
	for _ = 1, 400 do
		sim:step()
		if #sim.nukes == 0 then
			break
		end
	end
	expect(#sim.nukes == 0, "it came down")
	expect(sim.o_tiles[me] < land_before, string.format("the player lost land (%d -> %d)", land_before, sim.o_tiles[me]))
	expect(readi32(sim.owner, cap * 4) == me and sim.o_alive[me] == 1, "the capital stands")
	-- a hydrogen bomb on a player with room for an atom only: an atom
	local hinner, houter = sim.R.nuke_radii(Defs.N_HYDROGEN)
	local ok2, _, how2 = StoryEvents.nuke(sim, boss, me, "hydrogen")
	local m = sim.nukes[#sim.nukes]
	print(string.format("       (hydrogen radii %.1f / %.1f tiles: %s)", hinner, houter, tostring(how2)))
	expect(ok2 and m ~= nil and (m.kind == Defs.N_ATOM or houter + StoryEvents.CAPITAL_GAP <= math.sqrt(sim.range_d2(m.to_tile, cap))), "a hydrogen bomb with no room comes as an atom bomb")
	for _ = 1, 400 do
		sim:step()
		if #sim.nukes == 0 then
			break
		end
	end
	-- the attack
	sim.o_troops[boss] = 200000
	local troops0 = sim.o_troops[boss]
	local ok3, how3 = StoryEvents.attack(sim, boss, me, 0.3)
	expect(ok3 and how3 == "land", "the boss attacks over the border (" .. tostring(how3) .. ")")
	expect(math.abs(sim.o_troops[boss] - troops0 * 0.7) <= 1, "with 30% of his troops")
	-- the gift
	local g0 = sim.o_gold[me]
	sim.o_troops[me] = 1000
	local ok4, text = StoryEvents.gift(sim, me, "Boulder", 125000, 5000)
	expect(ok4 and sim.o_gold[me] == g0 + 125000, "the gold arrives")
	expect(sim.o_troops[me] == 1000 + 5000 * StoryEvents.TROOP_UNIT, "the troops arrive (the data's number is the one the player sees)")
	expect(text == "Boulder sent you 125K gold and 5.00K troops", "the message: " .. tostring(text))
	sim.o_troops[me] = sim.o_cap[me]
	local _, text2 = StoryEvents.gift(sim, me, "Boulder", 0, 5000)
	expect(sim.o_troops[me] == sim.o_cap[me], "never over the troop cap")
	expect(text2 == "Boulder sent help, but your army is full", "a full army: " .. tostring(text2))
	-- allies are not attacked or bombed
	sim:form_alliance(me, boss)
	expect(not StoryEvents.attack(sim, boss, me, 0.3), "no attack on an ally")
	expect(not StoryEvents.nuke(sim, boss, me, "atom"), "no bomb on an ally")
end

do
	-- a player too small for any bomb away from the capital
	local sim, me, boss = new_match(4, 45)
	local ok, t, how = StoryEvents.nuke(sim, boss, me, "atom")
	expect(not ok and t == -1 and how == "no room", "a tiny player: no bomb (" .. tostring(how) .. ")")
	-- not touching: the attack goes by boat or not at all, never errors
	local ok2, how2 = StoryEvents.attack(sim, boss, me, 0.3)
	expect(how2 ~= nil, string.format("not touching: %s (%s)", tostring(ok2), tostring(how2)))
	-- the boss is out: nothing
	sim.o_alive[boss] = 0
	expect(not StoryEvents.nuke(sim, boss, me, "atom") and not StoryEvents.attack(sim, boss, me, 0.3), "a boss who is out does nothing")
	expect(StoryEvents.ping_tile(sim, "boss_capital", me, boss) == -1, "and has no capital to ping")
end

print(if fails == 0 then "story_events: all ok" else string.format("story_events: %d FAILED", fails))
if fails > 0 then
	error("story_events failed")
end
