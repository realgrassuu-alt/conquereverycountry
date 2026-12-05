--!nocheck
-- War cards (round 5, agent M): Data/WarCards (the pool, offers, odds, records), Core/SimCards (the
-- clock, offers, picks, the AI's picks, every card's effect, expiry), the mirror (GameState.cards over
-- encoded deltas and snapshots), the "card" intent on the wire and through MatchServer (a card that
-- was not offered is refused), and a match without cards (nothing of it runs).
-- Run: .bin/lune run tests/war_cards.luau
require("./prelude")
local U = require("./net_util")
local F = require("./simsys_fixture")
local Defs, Ev, Rules = F.Defs, F.Ev, F.Rules
local WarCards = require("../src/shared/Data/WarCards")
local Protocol = require("../src/shared/Net/Protocol")
local GameState = require("../src/shared/Core/GameState")
local WorldMap = require("../src/shared/Core/WorldMap")
local Sim = require("../src/shared/Core/Sim")
local MatchServer = require("../src/server/MatchServer")
U.use_zstd(Protocol)

local expect = F.expect

local function rows_equal(a, b): boolean
	local ok = U.deep_eq(a, b)
	return ok == true
end

-- =============================================================================================
print("the pool")
do
	local keys, ranks, ok = {}, { 0, 0, 0, 0 }, true
	for _, c in WarCards.LIST do
		if keys[c.key] or #c.key > 16 or WarCards.RARITY[c.rarity] == nil then
			ok = false
		end
		keys[c.key] = true
		ranks[WarCards.RARITY[c.rarity].rank] += 1
		if c.mods == nil and c.now == nil and c.free == nil then
			ok = false
		end
		if c.name == "" or #c.line > 44 or c.icon == "" or string.find(c.line, "[^%w%s%.,%%%-:']") then
			ok = false
		end
		if c.mods ~= nil then
			for k in c.mods do
				if WarCards.CLAMP[k] == nil then
					ok = false
				end
			end
		end
		if c.free ~= nil then
			for k in c.free do
				if not (WarCards.BUILDS[k] or WarCards.NUKES[k]) then
					ok = false
				end
			end
		end
	end
	expect(ok, "unique short keys, a rarity, an effect, plain short lines, known mods and kinds")
	expect(#WarCards.LIST == 24, "24 cards")
	expect(ranks[1] == 9 and ranks[2] == 7 and ranks[3] == 4 and ranks[4] == 4, "9 common, 7 rare, 4 epic, 4 legend")
	expect(WarCards.span_text(WarCards.get("rally")) == "2 min", "span: 2 min")
	expect(WarCards.span_text(WarCards.get("recruits")) == "90 s", "span: 90 s")
	expect(WarCards.span_text(WarCards.get("trenches")) == "Rest of match", "span: rest of match")
	-- (2026-12-04 balance) only small lasting cards: what snowballs is timed
	local lasting_ok = true
	for _, c in WarCards.LIST do
		if c.once and c.mods ~= nil and ((c.mods.growth or 0) > 0 or (c.mods.income or 0) > 0 or (c.mods.cap or 0) > 0 or (c.mods.attack or 0) > 0 or (c.mods.speed or 0) > 0) then
			lasting_ok = false
		end
	end
	expect(lasting_ok, "no lasting card adds growth, gold, room, attack or speed")
	expect(WarCards.span_text(WarCards.get("supply")) == "Right now", "span: right now")
	expect(WarCards.span_text(WarCards.get("free_city")) == "Until used", "span: until used")
end

-- =============================================================================================
print("offers are a pure function of seed, owner, moment and boosters")
do
	local a = WarCards.offer(1234, 7, 3)
	local b = WarCards.offer(1234, 7, 3)
	expect(#a == 3 and table.concat(a, ",") == table.concat(b, ","), "same inputs, same offer: " .. table.concat(a, ","))
	local differ = 0
	for m = 1, 20 do
		if table.concat(WarCards.offer(1234, 7, m), ",") ~= table.concat(WarCards.offer(1234, 8, m), ",") then
			differ += 1
		end
	end
	expect(differ >= 15, ("another owner, another offer (%d of 20 differ)"):format(differ))
	expect(#WarCards.offer(1234, 7, 3, { extra = true }) == 4, "card_extra: 4 cards")
	local fam_ok, risk_ok, first_ok, luck_ok = true, true, true, true
	for seed = 1, 60 do
		for m = 1, 8 do
			local keys = WarCards.offer(seed * 7919, seed % 13 + 1, m, { extra = seed % 2 == 0 })
			local fams, risky = {}, 0
			for i, k in keys do
				local c = WarCards.get(k)
				if fams[c.family] then
					fam_ok = false
				end
				fams[c.family] = true
				if c.risk then
					risky += 1
					if i == 1 then
						first_ok = false
					end
				end
			end
			if risky > 1 then
				risk_ok = false
			end
			local lk = WarCards.offer(seed * 7919, seed % 13 + 1, m, { luck = true })
			if WarCards.rank(lk[1]) < 2 then
				luck_ok = false
			end
		end
	end
	expect(fam_ok, "one card per family in an offer")
	expect(risk_ok and first_ok, "at most one risky card, never first")
	expect(luck_ok, "card_luck: the first card is rare or better")
	-- once-cards owned are never dealt again
	local owned = {}
	for _, c in WarCards.LIST do
		if c.once then
			owned[c.key] = true
		end
	end
	expect(owned.trenches and owned.tailwind, "Trenches and Tailwind are lasting cards")
	local again = false
	for s = 1, 200 do
		for _, k in WarCards.offer(s, 3, 1, nil, owned) do
			if owned[k] then
				again = true
			end
		end
	end
	expect(not again, "a lasting card is dealt once")
	-- everything owned that can be: still an offer
	local all = {}
	for _, c in WarCards.LIST do
		if c.once then
			all[c.key] = true
		end
	end
	expect(#WarCards.offer(5, 5, 9, { extra = true }, all) == 4, "an offer even when every lasting card is owned")
	-- the dev's odds_at deals with another moment's odds, from the same hash
	local dev = WarCards.offer(77, 2, 100001, nil, nil, 1)
	expect(#dev == 3, "an offer with another moment's odds")
end

-- =============================================================================================
print("odds")
do
	local function shares(moment: number, luck: boolean): { number }
		local n = { 0, 0, 0, 0 }
		local total = 0
		for s = 1, 4000 do
			local keys = WarCards.offer(s * 2654435761 % 2147483647, s % 50 + 1, moment, { luck = luck })
			n[WarCards.rank(keys[1])] += 1
			total += 1
		end
		for r = 1, 4 do
			n[r] = n[r] / total * 100
		end
		return n
	end
	local m1 = shares(1, false)
	expect(math.abs(m1[1] - 72) < 4 and math.abs(m1[2] - 25) < 4 and m1[4] == 0, ("moment 1 deals by its row: %.1f / %.1f / %.1f / %.1f"):format(m1[1], m1[2], m1[3], m1[4]))
	local m6 = shares(6, false)
	expect(math.abs(m6[4] - 8) < 3 and math.abs(m6[3] - 22) < 4, ("moment 6: %.1f / %.1f / %.1f / %.1f"):format(m6[1], m6[2], m6[3], m6[4]))
	local l1 = shares(1, true)
	expect(l1[1] == 0 and l1[4] > 0, ("card_luck at moment 1: no common first, legends possible (%.1f %%)"):format(l1[4]))
	local w9 = WarCards.odds(9)
	expect(w9 == WarCards.ODDS[#WarCards.ODDS], "the last row repeats")
	expect(WarCards.choose({ "drill", "rally", "shield" }, true) == "drill", "the AI takes the first card dealt, not the rarest")
	expect(WarCards.choose({ "shield", "war_chest", "rally" }, true) == "rally", "the AI never takes a shield or a risky card when there is another")
	expect(WarCards.choose({ "war_chest", "supply" }, false) == "supply", "nobody chose: never the risky card")
	expect(WarCards.choose({ "war_chest" }, false) == "war_chest", "unless it is the only one")
	expect(WarCards.choose({ "drill", "doomsday", "shield" }, false) == "doomsday", "the rarest")
end

-- =============================================================================================
print("records")
do
	local rec = WarCards.new_rec()
	local e = WarCards.add(rec, "rally", 100, 1)
	expect(e ~= nil and e.ends == 1300 and rec.picks == 1, "a timed card ends after its seconds")
	WarCards.add(rec, "total_war", 100, 2)
	local m = WarCards.mods(rec, 200)
	expect(F.near(m.growth, 0.8) and F.near(m.cap, 0.15), "mods sum and clamp (0.3 + 0.6 -> 0.8)")
	WarCards.add(rec, "trenches", 100, 3)
	expect(rec.owned.trenches == true and WarCards.get("trenches").once, "a lasting card is owned")
	WarCards.add(rec, "doomsday", 100, 4)
	expect(WarCards.price(rec, "silo", 1000000, 200) == 0 and WarCards.price(rec, "atom", 750000, 200) == 0, "credits: free")
	local used, gone = WarCards.use_credit(rec, "silo")
	expect(used and gone == nil, "one credit spent, the entry stays")
	used, gone = WarCards.use_credit(rec, "atom")
	expect(used and gone == "doomsday" and WarCards.price(rec, "atom", 750000, 200) == 750000, "the last one: the entry goes")
	WarCards.add(rec, "builders", 200, 5)
	expect(WarCards.price(rec, "city", 125000, 300) == 100000, "builders: 20% off")
	expect(WarCards.price(rec, "atom", 750000, 300) == 750000, "builders do not touch nukes")
	local row = WarCards.to_row(4, rec)
	local back = WarCards.from_rows({ row })[4]
	expect(rows_equal(WarCards.to_row(4, back), row), "a record survives the snapshot row")
	expect(#WarCards.expire(rec, 999) == 0, "nothing ends early")
	local gone_keys = WarCards.expire(rec, 1300)
	expect(#gone_keys == 2 and gone_keys[1] == "rally" and gone_keys[2] == "total_war", "expiry at its tick")
	expect(WarCards.next_end(rec) == 1400, "the next one ends at 1400")
	gone_keys = WarCards.expire(rec, 1500)
	expect(#gone_keys == 1 and gone_keys[1] == "builders", "the rest of the timed ones")
	m = WarCards.mods(rec, 1500)
	expect(F.near(m.defense, 0.1) and m.growth == 0 and m.cap == 0 and m.build == 0, "after expiry only the lasting card is left")
end

-- =============================================================================================
-- Every card's effect, on the fixture's bare sim (the world map, owners placed by hand)
-- =============================================================================================

-- A (Kazakhstan) and B (next to it), both persons; cards on.
local function setup(seed: number?)
	local sim = F.new_sim(seed or 4)
	-- (no moments here: the clock's own tests run a real match below)
	sim:_init_cards({ seed = seed or 4, cards = { every = 100000000 } })
	local A = F.owner(sim, "Alpha", Defs.KIND_HUMAN, 50000000, 200000)
	local B = F.owner(sim, "Bravo", Defs.KIND_HUMAN, 50000000, 200000)
	F.claim(sim, A, 690, 100, 12)
	local bc = F.claim(sim, B, 716, 100, 14)
	return sim, A, B, bc
end

local function econ(sim, n: number)
	for _ = 1, n do
		F.advance(sim, 1)
		sim:_economy_tick()
	end
end

print("growth, cap and gold")
do
	local base, A = setup()
	econ(base, 10)
	local cap0 = base.o_cap[A]
	local inc0 = base.o_income[A]
	expect(cap0 > 0 and inc0 > 0, "the economy runs")
	local function growth_after(key: string?): number
		local sim, id = setup()
		econ(sim, 10)
		sim.o_troops[id] = math.floor(sim.o_cap[id] * 0.3)
		if key ~= nil then
			sim:_card_take(id, key, 1, false)
		end
		local t0 = sim.o_troops[id]
		econ(sim, 20)
		return sim.o_troops[id] - t0
	end
	local g0 = growth_after(nil)
	local g1 = growth_after("drill")
	local g2 = growth_after("rally")
	local g3 = growth_after("total_war")
	expect(g1 > g0 * 1.05 and g2 > g1 and g3 > g2, ("troop growth: %d < drill %d < rally %d < total war %d"):format(g0, g1, g2, g3))
	for _, case in { { "bunks", 0.08 }, { "conscript", 0.12 }, { "recruits", 0.1 }, { "total_war", 0.15 } } do
		local sim, id = setup()
		econ(sim, 10)
		local c0 = sim.o_cap[id]
		sim:_card_take(id, case[1], 1, false)
		econ(sim, 1)
		expect(F.near(sim.o_cap[id], c0 * (1 + case[2]), 1e-6), ("%s: max troops +%d%%"):format(case[1], case[2] * 100))
	end
	for _, case in { { "recruits", 0.1 }, { "conscript", 0.12 } } do
		local sim, id = setup()
		econ(sim, 10)
		local c0, t0 = sim.o_cap[id], sim.o_troops[id]
		sim:_card_take(id, case[1], 1, false)
		local want = math.floor(c0 * (1 + case[2]) * case[2])
		expect(sim.o_troops[id] - t0 == want, ("%s: +%d troops now (%d)"):format(case[1], case[2] * 100, want))
	end
	for _, case in { { "taxes", 0.1 }, { "golden_age", 0.6 }, { "war_chest", -0.4 } } do
		local sim, id = setup()
		econ(sim, 10)
		local i0 = sim.o_income[id]
		sim:_card_take(id, case[1], 1, false)
		expect(F.near(sim.o_income[id], i0 * (1 + case[2]), 1e-6), ("%s: gold income x%.2f at once"):format(case[1], 1 + case[2]))
		local g0 = sim.o_gold[id]
		econ(sim, 30)
		expect(F.near(sim.o_gold[id] - g0, i0 * (1 + case[2]) * 3, 1.0), ("%s: and on every tick after"):format(case[1]))
	end
	for _, case in { { "supply", 30, 50000 }, { "war_chest", 90, 150000 } } do
		local sim, id = setup()
		econ(sim, 10)
		local g0 = sim.o_gold[id]
		local per_s = sim.o_income[id] + sim.o_bonus_rate[id]
		sim:_card_take(id, case[1], 1, false)
		local want = math.floor(math.max(case[3], per_s * case[2]))
		expect(sim.o_gold[id] - g0 == want, ("%s: %d gold now"):format(case[1], want))
	end
	-- trade / train gold follows the income cards (Sim's add_bonus_gold over SimState's)
	local sim, id = setup()
	sim:_card_take(id, "golden_age", 1, false)
	local g0 = sim.o_gold[id]
	Sim.add_bonus_gold(sim, id, 1000, nil)
	expect(F.near(sim.o_gold[id] - g0, 1600), "golden age: train and trade gold +60% too")
end

print("attack, defense and speed")
do
	-- A attacks B with half its army for `ticks` ticks; returns B's troops lost, A's attack troops left,
	-- tiles taken
	local function fight(card_a: string?, card_b: string?, ticks: number?): (number, number, number)
		local sim, A, B, bc = setup(9)
		if card_a ~= nil then
			sim:_card_take(A, card_a, 1, false)
		end
		if card_b ~= nil then
			sim:_card_take(B, card_b, 1, false)
		end
		local tiles0 = sim.o_tiles[A]
		local b0 = sim.o_troops[B]
		local ok = sim:intent_attack(A, bc, 0.5)
		assert(ok, "the attack starts")
		local sent = 0
		for _ = 1, ticks or 12 do
			F.advance(sim, 1)
			sim:attacks_tick()
		end
		local a = sim:attack_between(A, B)
		sent = if a ~= nil then a.troops else 0
		return b0 - sim.o_troops[B], sent, sim.o_tiles[A] - tiles0
	end
	local b0, a0, t0 = fight(nil, nil)
	expect(b0 > 0 and a0 > 0 and t0 > 0, ("a plain attack: B lost %d, %d tiles"):format(b0, t0))
	local b1 = fight("bayonets", nil)
	local b2 = fight("veterans", nil)
	expect(b1 > b0 and b2 > b1, ("defenders lose more: %d < bayonets %d < veterans %d"):format(b0, b1, b2))
	local _, a1 = fight(nil, "trenches")
	local _, a2 = fight(nil, "iron_wall")
	expect(a1 < a0 and a2 < a1, ("attackers lose more on guarded land: left %d > trenches %d > iron wall %d"):format(a0, a1, a2))
	local _, _, t1 = fight("march", nil)
	local _, _, t2 = fight("blitz", nil)
	expect(t1 > t0 and t2 > t1, ("attacks move faster: %d < march %d < blitz %d tiles"):format(t0, t1, t2))
	local sim, A, B = setup()
	sim:_card_take(A, "blitz", 1, false)
	local at, df, sp = sim:card_combat(A, B)
	expect(F.near(at, 1.15) and df == 1 and F.near(sp, 1.5), "card_combat: blitz is x1.5 speed, +15% attack")
end

print("boats")
do
	local function launch(card: string?): number
		local sim = F.new_sim(1)
		sim:_init_cards({ seed = 1, cards = { every = 100000000 } })
		local A = F.owner(sim, "Alpha", Defs.KIND_HUMAN, 0, 20000)
		local B = F.owner(sim, "Bravo", Defs.KIND_HUMAN, 0, 20000)
		F.claim(sim, A, 497, 146, 7)
		F.claim(sim, B, 500, 159, 7)
		if card ~= nil then
			sim:_card_take(A, card, 1, false)
		end
		-- B's coast far from A's
		local best = -1
		for k = 0, F.map.coast_count - 1 do
			local t = F.map:coast_tile(k)
			if buffer.readi32(sim.owner, t * 4) == B and sim.map:coast_body_of(t) == 1 then
				local far = true
				for k2 = 0, F.map.coast_count - 1 do
					local o = F.map:coast_tile(k2)
					if buffer.readi32(sim.owner, o * 4) == A and sim.dist2(t, o) <= 64 then
						far = false
						break
					end
				end
				if far then
					best = t
					break
				end
			end
		end
		F.clear(sim)
		assert(sim:launch_boat(A, best, 0.5), "a boat sails")
		local ua = F.events(sim, Ev.UNIT_ADD)
		return ua[#ua][7]
	end
	local t0 = launch(nil)
	local t1 = launch("tailwind")
	expect(t1 == math.floor(t0 / 1.25 + 0.5), ("tailwind: a tile in %d instead of %d (x100 ticks)"):format(t1, t0))
end

print("buildings, nukes and free cards")
do
	local sim, A = setup()
	local site = F.tile(690, 100)
	local cost = Rules.build_cost("defense", 0)
	sim:_card_take(A, "free_post", 1, false)
	F.clear(sim)
	local g0 = sim.o_gold[A]
	expect(sim:try_build(A, "defense", site), "a defense post")
	expect(sim.o_gold[A] == g0, "free post: it cost nothing")
	local uses = F.events(sim, Ev.CARD_USE)
	expect(#uses == 1 and uses[1][2] == A and uses[1][3] == "defense", "CARD_USE says which credit went")
	expect(#sim.card_recs[A].active == 0, "the free card is used up")
	local g1 = sim.o_gold[A]
	sim:try_build(A, "defense", F.tile(684, 96))
	expect(sim.o_gold[A] < g1, "the next one costs gold again")
	local _ = cost
	-- builders: 20% off a city
	local s2, A2 = setup()
	s2:_card_take(A2, "builders", 1, false)
	local c = Rules.build_cost("city", s2:cost_count(A2, Defs.S_CITY))
	local before = s2.o_gold[A2]
	expect(s2:try_build(A2, "city", F.tile(690, 100)), "a city under Builders")
	expect(before - s2.o_gold[A2] == math.floor(c * 0.8), ("builders: %d instead of %d"):format(before - s2.o_gold[A2], c))
	-- doomsday: a free silo and a free atom bomb; bomb sale: 25% off nukes
	local s3, A3, B3, bc3 = setup()
	s3:_card_take(A3, "doomsday", 1, false)
	local gs = s3.o_gold[A3]
	expect(s3:try_build(A3, "silo", F.tile(690, 100)), "a silo")
	expect(s3.o_gold[A3] == gs, "doomsday: the silo was free")
	F.advance(s3, 2000)
	s3:construction_tick()
	local ga = s3.o_gold[A3]
	expect(s3:launch_nuke(A3, "atom", bc3), "an atom bomb flies")
	expect(s3.o_gold[A3] == ga, "doomsday: the bomb was free")
	expect(#s3.card_recs[A3].active == 0, "the doomsday kit is used up")
	s3:_card_take(A3, "bomb_sale", 2, false)
	local price = s3:card_price(A3, "hydrogen", Rules.nuke_cost("hydrogen", 0))
	expect(price == math.floor(Rules.nuke_cost("hydrogen", 0) * 0.75), "bomb sale: 25% off")
	local _ = B3
end

print("the peace shield")
do
	local sim, A, B, bc = setup()
	sim:_card_take(B, "shield", 1, false)
	expect(sim:shielded(B), "B is shielded")
	F.clear(sim)
	expect(not sim:intent_attack(A, bc, 0.3), "an attack on a shield is refused")
	-- (the fixture's class has SimState's words; the Sim's own say it is a card's shield)
	local words = Sim.shield_text(sim, B)
	expect(words == "Bravo has a shield: you can attack them in 40 s", "with the card's words: " .. words)
	-- B attacks A: the shield drops, the card goes (CARD_END dropped)
	F.clear(sim)
	expect(sim:intent_attack(B, F.tile(690, 100), 0.2), "B attacks")
	sim:cards_tick()
	local ends = F.events(sim, Ev.CARD_END)
	expect(#ends == 1 and ends[1][3] == "shield" and ends[1][4] == 1, "the shield is dropped (CARD_END, dropped)")
	expect(not sim:shielded(B) and #sim.card_recs[B].active == 0, "and gone")
end

print("no effect after a card ends")
do
	local sim, A = setup()
	econ(sim, 10)
	for _, k in { "rally", "iron_wall", "march", "veterans", "builders", "bomb_sale", "golden_age", "recruits" } do
		sim:_card_take(A, k, 1, false)
	end
	expect(sim.c_growth[A] > 0 and sim.c_defense[A] > 1 and sim.c_speed[A] > 1 and sim.c_attack[A] > 1, "the cards work")
	F.clear(sim)
	for _ = 1, 1800 do
		F.advance(sim, 1)
		sim:cards_tick()
	end
	local ends = F.events(sim, Ev.CARD_END)
	expect(#ends == 8, ("each timed card ended (%d CARD_END)"):format(#ends))
	expect(
		sim.c_growth[A] == 0 and sim.c_income[A] == 0 and sim.c_cap[A] == 0 and sim.c_attack[A] == 1
			and sim.c_defense[A] == 1 and sim.c_speed[A] == 1 and sim.c_boats[A] == 1,
		"every number is back where it was"
	)
	expect(#sim.card_recs[A].active == 0 and sim:card_price(A, "city", 125000) == 125000, "prices too")
	econ(sim, 10)
	expect(F.near(sim.o_income[A], Rules.passive_income(Defs.KIND_HUMAN, sim.o_tiles[A], 0)), "income too")
end

-- =============================================================================================
-- A real match: the clock, offers, the AI's picks, a person's pick, the mirror
-- =============================================================================================

local map = WorldMap.get("pangaea")
local CFG_EVERY, CFG_PICK = 80, 30

local function new_match(cards: any, seed: number?)
	local sim = Sim.new(map, {
		seed = seed or 21,
		difficulty = 1,
		tribes = 6,
		nation_limit = 5,
		max_humans = 4,
		time_limit_s = 0,
		spawn_ticks = 20,
		cards = cards,
	})
	local h1 = sim:add_human("p1", "Pia")
	local h2 = sim:add_human("p2", "Quinn")
	local rs = 17
	for _, id in { h1, h2 } do
		for _ = 1, 4000 do
			rs = (rs * 1103515245 + 12345) % 2147483648
			local t = map:land_tile(rs % map.land_count)
			if map:is_contestable(t) and buffer.readi32(sim.owner, t * 4) == 0 then
				sim:submit(id, { type = "spawn", tile = t })
				break
			end
		end
	end
	return sim, h1, h2
end

--- Steps `sim` `n` times, feeding a mirror through encoded deltas; returns the events seen.
local function run(sim, mirror, n: number): { any }
	local seen = {}
	for _ = 1, n do
		local d = sim:step()
		for _, e in d.ev do
			table.insert(seen, e)
		end
		if mirror ~= nil then
			local wire = Protocol.decode_delta(Protocol.compress(Protocol.encode_delta(d, d.ev, sim.W)))
			mirror:apply_delta(wire)
		end
	end
	return seen
end

local function of_type(evs, t)
	local out = {}
	for _, e in evs do
		if e[1] == t then
			table.insert(out, e)
		end
	end
	return out
end

local function mirror_matches(sim, mirror): boolean
	for id = 1, sim.owner_total do
		local a = sim.card_recs[id]
		local b = mirror.cards[id]
		if (a == nil) ~= (b == nil) then
			return false
		end
		if a ~= nil and not rows_equal(WarCards.to_row(id, a), WarCards.to_row(id, b)) then
			return false
		end
	end
	return true
end

print("a match with cards")
local sim, h1, h2 = new_match({ every = CFG_EVERY, pick_ticks = CFG_PICK })
local mirror = GameState.new(map)
mirror:load_snapshot(Protocol.decode_snapshot(Protocol.encode_snapshot(sim:snapshot())))
expect(mirror.cards_on == true, "the mirror knows the match deals cards")
local evs = run(sim, mirror, 25)
for _ = 1, 400 do
	if sim.phase == Defs.PHASE_PLAYING and sim.o_spawned[h1] == 1 and sim.o_spawned[h2] == 1 then
		break
	end
	for _, e in run(sim, mirror, 1) do
		table.insert(evs, e)
	end
end
expect(sim.phase == Defs.PHASE_PLAYING and sim.o_spawned[h1] == 1, "the match is played")
local since = sim.playing_since
local before = sim.tick - since
evs = run(sim, mirror, CFG_EVERY - before - 1)
expect(#of_type(evs, Ev.CARD_OFFER) == 0, "no card before the first moment")
evs = run(sim, mirror, 1)
local offers = of_type(evs, Ev.CARD_OFFER)
local picks = of_type(evs, Ev.CARD)
expect(sim.tick - since == CFG_EVERY, "moment 1 at playing_since + every")
expect(#offers == 2 and offers[1][2] == h1 and offers[2][2] == h2, "each person is dealt an offer")
local nations = 0
for id = 1, sim.owner_total do
	if sim.o_kind[id] == Defs.KIND_NATION and sim.o_alive[id] == 1 and sim.o_tiles[id] > 0 then
		nations += 1
	end
end
local ai_ok = #picks == nations
for _, e in picks do
	local c = WarCards.get(e[3])
	if sim.o_kind[e[2]] ~= Defs.KIND_NATION or e[6] ~= 1 or c.risk then
		ai_ok = false
	end
end
expect(nations > 0 and ai_ok, ("every nation picked at once (%d), never a risky card"):format(nations))
local rec1 = sim.card_recs[h1]
local want = WarCards.offer(sim.card_seed, h1, 1, nil, {})
expect(table.concat(rec1.offer.keys, ",") == table.concat(want, ","), "the offer is WarCards.offer(seed, owner, moment)")
expect(rec1.offer.deadline == sim.tick + CFG_PICK, "a public offer has a deadline")
expect(mirror_matches(sim, mirror), "the mirror holds the same records")

print("picks are checked")
do
	local not_offered = "golden_age"
	for _, c in WarCards.LIST do
		if table.find(rec1.offer.keys, c.key) == nil then
			not_offered = c.key
			break
		end
	end
	expect(not sim:card_pick(h1, 1, not_offered), "a card that was not offered is refused")
	expect(not sim:card_pick(h1, 2, rec1.offer.keys[1]), "a card of another moment is refused")
	expect(not sim:card_pick(h2, 1, "nonsense"), "a card that does not exist is refused")
	expect(rec1.offer ~= nil and rec1.picks == 0, "nothing happened")
	-- the intent on the wire
	local wire = Protocol.encode_intent({ type = "card", uid = 1, kind = rec1.offer.keys[2] })
	local back = Protocol.decode_intent(wire)
	expect(back ~= nil and back.type == "card" and back.uid == 1 and back.kind == rec1.offer.keys[2], "the card intent survives the wire")
	local taken = rec1.offer.keys[2]
	sim:submit(h1, back)
	evs = run(sim, mirror, 1)
	local p = of_type(evs, Ev.CARD)
	expect(#p == 1 and p[1][2] == h1 and p[1][3] == taken and p[1][6] == 0, "the person's pick is taken: " .. taken)
	expect(rec1.offer == nil and rec1.picks == 1, "the offer is done")
	sim:submit(h1, back)
	evs = run(sim, mirror, 1)
	expect(#of_type(evs, Ev.CARD) == 0, "the same pick twice: nothing")
	expect(mirror.cards[h1].last ~= nil and mirror.cards[h1].last.key == taken, "the mirror saw the pick")
end

print("time runs out")
do
	local rec2 = sim.card_recs[h2]
	local keys = table.clone(rec2.offer.keys)
	evs = run(sim, mirror, CFG_PICK)
	local p = of_type(evs, Ev.CARD)
	local mine = nil
	for _, e in p do
		if e[2] == h2 then
			mine = e
		end
	end
	expect(mine ~= nil and mine[6] == 1 and mine[3] == WarCards.choose(keys, false), "the Sim takes the rarest for a person who did not pick")
	expect(rec2.offer == nil, "the offer is done")
	expect(mirror_matches(sim, mirror), "the mirror still holds the same records")
end

print("a snapshot carries the records")
do
	local fresh = GameState.new(map)
	fresh:load_snapshot(Protocol.decode_snapshot(Protocol.encode_snapshot(sim:snapshot())))
	expect(mirror_matches(sim, fresh), "a fresh mirror from the snapshot")
	-- a nation drew a legend card: a line for each person it concerns
	local top = sim:top_owners()
	local n = 0
	for _, id in top do
		if sim.o_kind[id] == Defs.KIND_NATION then
			n = id
			break
		end
	end
	if n ~= 0 then
		F.clear(sim)
		sim:_card_take(n, "golden_age", 2, true)
		local lines = F.msgs(sim, h1)
		local ok = false
		for _, l in lines do
			if string.find(l, "drew a legend card: Golden age", 1, true) then
				ok = true
			end
		end
		expect(ok, "a rival's legend card is news")
	end
end

print("the server refuses a card that was not offered")
do
	local s2, p1 = new_match({ every = CFG_EVERY, pick_ticks = CFG_PICK }, 33)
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
		card_perks_of = function(peer)
			return peer.perks
		end,
	})
	server._mp_sim = s2
	server._stage = "match"
	local peer = { name = "Pia", inbox = {}, perks = { luck = true, extra = true } }
	server._participants[peer] =
		{ uid = "1", key = "p1", name = "Pia", owner = p1, active_msec = 0, spectator = false, voted = false }
	table.insert(server._order, peer)
	server:_apply_unlocks(peer)
	expect(s2.card_perks[p1] ~= nil and s2.card_perks[p1].luck and s2.card_perks[p1].extra, "the boosters reach the Sim")
	for _ = 1, 600 do
		server:_step_once()
		local r = s2.card_recs[p1]
		if r ~= nil and r.offer ~= nil then
			break
		end
	end
	local r = s2.card_recs[p1]
	expect(r ~= nil and r.offer ~= nil and #r.offer.keys == 4, "card_extra: 4 cards")
	expect(WarCards.rank(r.offer.keys[1]) >= 2, "card_luck: the first is rare or better")
	local bad = nil
	for _, c in WarCards.LIST do
		if table.find(r.offer.keys, c.key) == nil then
			bad = c.key
			break
		end
	end
	server:intent(peer, Protocol.encode_intent({ type = "card", uid = r.offer.moment, kind = bad }))
	server:_step_once()
	expect(r.offer ~= nil and r.picks == 0, "a card that was not offered: refused")
	server:intent(peer, Protocol.encode_intent({ type = "card", uid = r.offer.moment + 1, kind = r.offer.keys[1] }))
	server:_step_once()
	expect(r.offer ~= nil and r.picks == 0, "the wrong moment: refused")
	local k = r.offer.keys[3]
	server:intent(peer, Protocol.encode_intent({ type = "card", uid = r.offer.moment, kind = k }))
	server:_step_once()
	expect(r.offer == nil and r.picks == 1 and (WarCards.get(k).once ~= true or r.owned[k]), "a card of the offer: taken")
end

print("determinism")
do
	local function fingerprint(cards: any): string
		local s, a, b = new_match(cards, 44)
		for _ = 1, 20 + CFG_EVERY * 3 + 10 do
			s:step()
			local ra = s.card_recs and s.card_recs[a]
			if ra ~= nil and ra.offer ~= nil then
				s:submit(a, { type = "card", uid = ra.offer.moment, kind = ra.offer.keys[#ra.offer.keys] })
			end
		end
		local parts = { tostring(s.tick) }
		for id = 1, s.owner_total do
			table.insert(parts, string.format("%d:%d:%d:%d", id, s.o_tiles[id], math.floor(s.o_troops[id]), math.floor(s.o_gold[id])))
		end
		if s.cards_on then
			for _, row in s:card_rows() do
				local keys = {}
				for _, e in row[5] do
					table.insert(keys, e[1])
				end
				table.insert(parts, row[1] .. "=" .. table.concat(keys, ","))
			end
		end
		local _ = b
		return table.concat(parts, "|")
	end
	local c1 = fingerprint({ every = CFG_EVERY, pick_ticks = CFG_PICK })
	local c2 = fingerprint({ every = CFG_EVERY, pick_ticks = CFG_PICK })
	expect(c1 == c2, "two matches with cards from one seed play out the same")
	local n1 = fingerprint(nil)
	local n2 = fingerprint(false)
	expect(n1 == n2 and n1 ~= c1, "cards change the match; without them it plays as before")
end

print("a match without cards")
do
	local s, a = new_match(nil, 5)
	local seen = run(s, nil, 20 + CFG_EVERY * 2)
	expect(not s.cards_on and s.c_growth == nil and s.card_recs == nil, "nothing of the cards exists")
	expect(
		#of_type(seen, Ev.CARD_OFFER) + #of_type(seen, Ev.CARD) + #of_type(seen, Ev.CARD_END) + #of_type(seen, Ev.CARD_USE) == 0,
		"no card events"
	)
	expect(s:snapshot().cards == nil, "no cards in the snapshot")
	s:submit(a, { type = "card", uid = 1, kind = "drill" })
	run(s, nil, 1)
	expect(s.card_recs == nil, "a card intent does nothing")
	local m = GameState.new(map)
	m:load_snapshot(s:snapshot())
	expect(m.cards_on == false and next(m.cards) == nil, "the mirror knows")
end

print("the price the screen shows")
do
	local st = GameState.new(map)
	st.tick = 100
	st.cards[3] = WarCards.new_rec()
	WarCards.add(st.cards[3], "free_city", 50, 1)
	expect(Rules.cost_of(st, 3, "city") == 0 and Rules.cost_of(st, 4, "city") > 0, "a free city shows as free, for its owner only")
	WarCards.add(st.cards[3], "bomb_sale", 60, 2)
	expect(Rules.cost_of(st, 3, "atom") == math.floor(Rules.nuke_cost("atom", 0) * 0.75), "bomb sale shows 25% off")
end

F.finish("war_cards")
