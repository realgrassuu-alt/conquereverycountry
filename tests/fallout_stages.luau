-- Fallout in three stages (ours, 2026-12-05, agent U; Core/SimFallout): HOT (nothing enters), ASH
-- (enterable at the fallout cost, pays salvage gold), HEAL (from the blast's rim inward back to free land,
-- counted toward the win share again). Also: the Eraser still clears fallout of every stage, the orbital
-- laser still leaves none, the budget per tick, re-heating by a second blast, determinism and the flags
-- mirror (GameState: counting by bit, snapshot and deltas).
-- Run: .bin/lune.exe run tests/fallout_stages.luau
local F = require("./simsys_fixture")
local Defs, Ev, Rules = F.Defs, F.Ev, F.Rules
local expect = F.expect
local GameState = require("../src/shared/Core/GameState")

local F_FALLOUT, F_HOT, F_HEAL = Defs.F_FALLOUT, Defs.F_HOT, Defs.F_HEAL
local U = Defs.UNLOCK

local function owned(sim, t)
	return buffer.readi32(sim.owner, t * 4)
end
local function flags(sim, t)
	return buffer.readu8(sim.flags, t)
end
local function has(sim, t, bit)
	return bit32.band(flags(sim, t), bit) ~= 0
end

--- Every tile of the map with fallout (the truth fallout_count must match).
local function count_fallout(sim)
	local n = 0
	for t = 0, sim.N - 1 do
		if bit32.band(buffer.readu8(sim.flags, t), F_FALLOUT) ~= 0 then
			n += 1
		end
	end
	return n
end

-- A in Kazakhstan, B right next to it (their lands touch), both rich; A has a silo.
local function setup(seed)
	local sim = F.new_sim(seed)
	local A = F.owner(sim, "Alpha", Defs.KIND_HUMAN, 100000000, 2000000)
	local B = F.owner(sim, "Bravo", Defs.KIND_HUMAN, 100000000, 400000)
	F.claim(sim, A, 690, 100, 12)
	F.claim(sim, B, 716, 100, 14)
	sim.o_cap[A] = 5000000
	sim.o_cap[B] = 1000000
	sim:add_struct(Defs.S_SILO, A, F.tile(684, 100))
	F.advance(sim, 400)
	sim:construction_tick()
	return sim, A, B
end

--- One tick of what the stages need (the Sim's step order: attacks, then nukes and fallout).
local function tick(sim, attacks: boolean?)
	F.advance(sim, 1)
	if attacks then
		sim:attacks_tick()
	end
	sim:arsenal_tick()
	sim:nukes_tick()
end

--- Launches `kind` from A at `aim` and runs until it has landed; returns the zone record.
local function blast(sim, A, kind, aim)
	assert(sim:launch_nuke(A, kind, aim), "launch " .. kind)
	for _ = 1, 600 do
		tick(sim)
		if #sim.nukes == 0 then
			break
		end
	end
	return sim.fo_zones[#sim.fo_zones]
end

--- The tiles of zone `z` (its list, rim first).
local function zone_tiles(z)
	local out = table.create(z.n)
	for i = 0, z.n - 1 do
		out[i + 1] = buffer.readi32(z.list, i * 4)
	end
	return out
end

local AIM = F.tile(712, 100)

-- =============================================================================================
print("the rules")
do
	expect(Defs.F_FALLOUT == 1 and Defs.F_HOT == 2 and Defs.F_HEAL == 4 and Defs.F_FALLOUT_ALL == 7, "flag bits 1 / 2 / 4")
	expect(Rules.FALLOUT_HOT_TICKS >= 150 and Rules.FALLOUT_HOT_TICKS <= 250, "hot for about 20 s")
	expect(Rules.FALLOUT_HEAL_TICKS >= 800 and Rules.FALLOUT_HEAL_TICKS <= 1000, "heals from about 90 s")
	-- a Hydrogen bomb's zone (outer radius 100 full-size tiles: 101 rings) healed 3-4 min after the blast
	local _, outer = Rules.nuke_radii(Defs.N_HYDROGEN)
	local full = Rules.FALLOUT_HEAL_TICKS + (math.floor(outer) + 1) * Rules.FALLOUT_HEAL_RING_TICKS
	expect(full >= 1800 and full <= 2400, string.format("a Hydrogen zone healed %.0f s after the blast", full / 10))
	expect(Rules.FALLOUT_SALVAGE > 0 and Rules.FALLOUT_SALVAGE_FULL * Rules.K_AREA == Rules.FALLOUT_SALVAGE, "salvage per tile")
	expect(Rules.fallout_modifier(0) > 1, "ash costs more than free land")
end

-- =============================================================================================
print("HOT: a fresh blast burns and nothing enters it")
local hot_zone
do
	local sim, A, B = setup(1)
	-- an expansion of A's already running when the bomb lands (it must skip the hot tiles)
	sim:start_attack(A, 0, 500000)
	F.clear(sim)
	local z = blast(sim, A, "atom", AIM)
	hot_zone = z
	expect(z ~= nil and z.n > 0, "the blast made a zone")
	local tiles = zone_tiles(z)
	local all_hot, all_free = true, true
	for _, t in tiles do
		all_hot = all_hot and flags(sim, t) == F_FALLOUT + F_HOT
		all_free = all_free and owned(sim, t) == 0
	end
	expect(all_hot and all_free, string.format("its %d tiles are hot fallout, no one's", z.n))
	expect(sim.fallout_count == z.n and count_fallout(sim) == z.n, "fallout_count counts them")
	local d3 = 0
	for _, v in sim.d_flags do
		if v % 256 == F_FALLOUT + F_HOT then
			d3 += 1
		end
	end
	expect(d3 == z.n, "the flags delta carries them as hot (3)")
	-- rim first: rings never grow along the list
	local ok = true
	local prev = math.huge
	for _, t in tiles do
		local r = math.floor(math.sqrt(sim.range_d2(AIM, t)))
		ok = ok and r <= prev
		prev = r
	end
	expect(ok, "the zone's tiles are sorted rim first")
	-- a hot tile next to A's land
	local edge = -1
	for _, t in tiles do
		if sim:touches(t, A) then
			edge = t
			break
		end
	end
	expect(edge >= 0, "A's land touches the zone")
	F.clear(sim)
	local troops = sim.o_troops[A]
	expect(
		not sim:intent_attack_troops(A, edge, 10000) and F.has_msg(sim, "That land is still burning. Wait for it to cool", A),
		"an order on a hot tile is refused, with why"
	)
	expect(sim.o_troops[A] == troops, "nothing left home")
	expect(not sim:_landable(A, edge), "no boat lands on it")
	sim:set_unlocks(A, U.paratroopers)
	F.clear(sim)
	expect(
		not sim:launch_nuke(A, "paratroopers", tiles[z.n]) and F.has_msg(sim, "That land is still burning. Wait for it to cool", A),
		"no paratroopers drop on it"
	)
	-- a new expansion and the running one, for the rest of the hot time: no hot tile is taken
	sim:start_attack(A, 0, 500000)
	local taken_hot = 0
	for _ = 1, Rules.FALLOUT_HOT_TICKS - 30 do
		tick(sim, true)
		for _, t in tiles do
			if owned(sim, t) ~= 0 then
				taken_hot += 1
			end
		end
		if taken_hot > 0 then
			break
		end
	end
	expect(taken_hot == 0, "expansions (running before and started after) skip every hot tile")
	expect(sim:is_hot(edge), "still hot near the end of the hot time")
	-- the AI's border scan (re-settling, tribes) never offers a hot tile
	sim:scan_border(A, 100000)
	expect(sim.sc_fallout_tile < 0, "the AI's border scan offers no hot tile")
	expect(Rules.FALLOUT_AI_FILL > 0 and Rules.FALLOUT_AI_FILL < 0.2, "the AI goes for ash before its trigger ratio")
end

-- =============================================================================================
print("ASH: cools, enterable at the fallout cost, pays salvage")
do
	local sim, A, B = setup(2)
	local z = blast(sim, A, "atom", AIM)
	local tiles = zone_tiles(z)
	local born = z.born
	while sim.tick < born + Rules.FALLOUT_HOT_TICKS + 5 do
		tick(sim)
	end
	local ash = 0
	for _, t in tiles do
		if flags(sim, t) == F_FALLOUT then
			ash += 1
		end
	end
	expect(ash == z.n and z.cooled == z.n, "every tile cooled to plain ash (1)")
	expect(sim.fallout_count == z.n, "still fallout: not in the win share yet")
	sim:scan_border(A, 100000)
	expect(sim.sc_fallout_tile >= 0 and flags(sim, sim.sc_fallout_tile) == F_FALLOUT, "the AI's border scan offers the ash")
	local gold0 = sim.o_gold[A]
	local paid0 = sim.salvage_paid
	F.clear(sim)
	expect(sim:intent_attack_troops(A, tiles[z.n], 1500000), "an order on ash is taken")
	local ash_taken = 0
	for _ = 1, 150 do
		tick(sim, true)
	end
	for _, t in tiles do
		if owned(sim, t) == A then
			ash_taken += 1
		end
	end
	expect(ash_taken > 0, string.format("A retook %d ash tiles", ash_taken))
	local salvage = sim.R.FALLOUT_SALVAGE
	expect(
		F.near(sim.o_gold[A] - gold0, ash_taken * salvage, 1e-6) and F.near(sim.salvage_paid - paid0, ash_taken * salvage, 1e-6),
		string.format("salvage paid: %d tiles x %d gold", ash_taken, salvage)
	)
	local cleared = true
	for _, t in tiles do
		if owned(sim, t) == A and flags(sim, t) ~= 0 then
			cleared = false
		end
	end
	expect(cleared and sim.fallout_count == count_fallout(sim), "retaken tiles carry no fallout bit, the count follows")
	-- the person hears about it (at most every FALLOUT_SALVAGE_MSG_TICKS)
	local heard = false
	for _ = 1, Rules.FALLOUT_SALVAGE_MSG_TICKS do
		F.clear(sim)
		tick(sim)
		for _, m in F.msgs(sim, A) do
			if string.find(m, "^Salvaged .+ gold from the ash$") then
				heard = true
			end
		end
		if heard then
			break
		end
	end
	expect(heard and sim.fo_salv[A] == 0, "\"Salvaged ... gold from the ash\"")
	-- the cost: one ash tile costs the attacker more than one free tile of the same ground
	expect(Rules.fallout_modifier(sim.fallout_count / sim.map.contestable_count) > 1.5, "the fallout cost multiplier holds")
end

-- =============================================================================================
print("HEAL: from the rim inward, back to free land, counted for the win again")
do
	local sim, A, B = setup(3)
	local z = blast(sim, A, "atom", AIM)
	local tiles = zone_tiles(z)
	local ring = {}
	for _, t in tiles do
		ring[t] = math.floor(math.sqrt(sim.range_d2(AIM, t)))
	end
	local need0 = Rules.WIN_SHARE * (sim.map.contestable_count - sim.fallout_count)
	-- up to the heal time: nothing heals; the fringe shows FALLOUT_FRINGE_TICKS before
	local fringe_seen_at = -1
	while sim.tick < z.heal_at - 1 do
		tick(sim)
		if fringe_seen_at < 0 then
			for _, t in tiles do
				if has(sim, t, F_HEAL) then
					fringe_seen_at = sim.tick
					break
				end
			end
		end
	end
	expect(sim.fallout_count == z.n, "nothing healed before the heal time")
	expect(
		fringe_seen_at >= z.heal_at - Rules.FALLOUT_FRINGE_TICKS - 1 and fringe_seen_at < z.heal_at,
		"the pale fringe shows just before"
	)
	local outer_ring = ring[tiles[1]]
	local fringe_ok = true
	for _, t in tiles do
		if has(sim, t, F_HEAL) and ring[t] < outer_ring - 4 then
			fringe_ok = false
		end
	end
	expect(fringe_ok, "the fringe is on the rim")
	-- healing: at every tick the healed tiles are the outer rings, what is left the inner ones
	local order_ok = true
	local per_tick_max = 0
	local healed_at = -1
	for _ = 1, 2000 do
		local before = #sim.d_flags
		tick(sim)
		per_tick_max = math.max(per_tick_max, #sim.d_flags - before)
		local min_healed, max_left = math.huge, -1
		for _, t in tiles do
			if bit32.band(flags(sim, t), F_FALLOUT) ~= 0 then
				max_left = math.max(max_left, ring[t])
			else
				min_healed = math.min(min_healed, ring[t])
			end
		end
		if min_healed < math.huge and max_left >= 0 and min_healed < max_left then
			order_ok = false
		end
		F.clear(sim)
		if max_left < 0 then
			healed_at = sim.tick
			break
		end
	end
	expect(order_ok, "always healed from the rim in: no inner tile before an outer one")
	local nr = outer_ring + 1
	local plan = z.heal_at + nr * math.floor(sim.R.FALLOUT_HEAL_RING_TICKS + 0.5)
	expect(
		healed_at > 0 and healed_at <= plan + 1,
		string.format("all healed %.1f s after the blast (plan %.1f s)", (healed_at - z.born) / 10, (plan - z.born) / 10)
	)
	expect(per_tick_max <= Rules.FALLOUT_TILES_PER_TICK, string.format("at most %d flag changes a tick", per_tick_max))
	local free = true
	for _, t in tiles do
		free = free and flags(sim, t) == 0 and owned(sim, t) == 0 and sim:claimable(t)
	end
	expect(free, "every tile is blank, free, claimable land again")
	expect(sim.fallout_count == 0 and count_fallout(sim) == 0, "fallout_count back to 0")
	local need1 = Rules.WIN_SHARE * (sim.map.contestable_count - sim.fallout_count)
	expect(F.near(need1 - need0, Rules.WIN_SHARE * z.n, 1e-6), "the healed land counts toward the win share again")
	expect(#sim.fo_zones == 0, "the zone is done and dropped")
end

-- =============================================================================================
print("a second blast re-heats the ash and restarts its clock")
do
	local sim, A, B = setup(4)
	local z1 = blast(sim, A, "atom", AIM)
	local t1 = zone_tiles(z1)
	while sim.tick < z1.born + 500 do
		tick(sim)
	end
	-- the second bomb on the first one's centre (the silo reloads; gold is plenty)
	sim.o_gold[A] = 100000000
	for _, s in sim.struct_list do
		if s.kind == Defs.S_SILO then
			s.cooldown_until = 0
			s.ready_tick = 0
		end
	end
	local before = #sim.fo_zones
	local ok = sim:launch_nuke(A, "atom", AIM)
	if not ok then
		-- (a silo still reloading: a second silo)
		sim:add_struct(Defs.S_SILO, A, F.tile(686, 106))
		F.advance(sim, 400)
		sim:construction_tick()
		ok = sim:launch_nuke(A, "atom", AIM)
	end
	expect(ok, "a second atom bomb on the same spot")
	for _ = 1, 600 do
		tick(sim)
		if #sim.nukes == 0 then
			break
		end
	end
	local z2 = sim.fo_zones[#sim.fo_zones]
	expect(z2 ~= z1 and z2.id ~= z1.id, "a new zone")
	local centre_hot = sim:is_hot(AIM) or not sim.map.land_count
	expect(centre_hot, "the centre is hot again")
	-- run to the first zone's full heal time: tiles of the second zone stay fallout
	local plan1 = z1.heal_at + (z1.nr + 2) * math.floor(sim.R.FALLOUT_HEAL_RING_TICKS + 0.5)
	while sim.tick < plan1 do
		tick(sim)
	end
	local zb = sim.fo_zone
	local kept, theirs = 0, 0
	for _, t in zone_tiles(z2) do
		if buffer.readu16(zb, t * 2) == z2.id then
			theirs += 1
			if has(sim, t, F_FALLOUT) then
				kept += 1
			end
		end
	end
	expect(theirs > 0 and kept == theirs, "the first zone's heal leaves the second zone's tiles alone")
	expect(sim.fallout_count == count_fallout(sim), "the count follows")
end

-- =============================================================================================
print("the Eraser still clears fallout (hot, ash and fringe); the orbital laser leaves none")
do
	local sim, A, B = setup(5)
	sim:set_unlocks(A, U.eraser + U.orbital)
	local z = blast(sim, A, "atom", AIM)
	local tiles = zone_tiles(z)
	-- mixed stages: let the rim reach the fringe, keep the centre hot by re-heating one tile by hand
	while sim.tick < z.heal_at - 5 do
		tick(sim)
	end
	local stages = { [1] = 0, [3] = 0, [5] = 0 }
	buffer.writeu8(sim.flags, tiles[z.n], F_FALLOUT + F_HOT)
	for _, t in tiles do
		local f = flags(sim, t)
		stages[f] = (stages[f] or 0) + 1
	end
	expect(stages[1] > 0 and stages[5] > 0 and stages[3] > 0, "ash, fringe and a hot tile in the zone")
	-- the Eraser over it (its disc is twice an atom bomb's)
	for _, s in sim.struct_list do
		if s.kind == Defs.S_SILO and s.owner == A then
			s.cooldown_until = 0
		end
	end
	local silo2 = sim:add_struct(Defs.S_SILO, A, F.tile(686, 106))
	F.advance(sim, 400)
	sim:construction_tick()
	local fo0 = sim.fallout_count
	F.clear(sim)
	expect(sim:launch_nuke(A, "eraser", AIM), "an Eraser leaves the silo")
	for _ = 1, 600 do
		tick(sim)
		if #sim.nukes == 0 then
			break
		end
	end
	local left = 0
	for _, t in tiles do
		if flags(sim, t) ~= 0 then
			left += 1
		end
	end
	expect(left == 0, string.format("every bit gone from the %d tiles (%d were fallout)", z.n, fo0))
	expect(sim.fallout_count == count_fallout(sim), "fallout_count follows")
	-- the zone runs on and finds nothing to do: the count never goes below the truth
	for _ = 1, 600 do
		tick(sim)
	end
	expect(sim.fallout_count == count_fallout(sim) and sim.fallout_count >= 0, "the zone's later stages skip the wiped tiles")
	-- the orbital laser on B's land: no fallout
	local fo1 = sim.fallout_count
	F.clear(sim)
	local aim2 = F.tile(722, 100)
	expect(sim:launch_nuke(A, "orbital", aim2), "an orbital laser")
	for _ = 1, 100 do
		tick(sim)
		if #sim.nukes == 0 then
			break
		end
	end
	expect(sim.fallout_count == fo1 and count_fallout(sim) == fo1, "the orbital laser leaves no fallout")
	local _ = silo2
end

-- =============================================================================================
print("a Hydrogen bomb: the per-tick budget holds through cooling and healing")
do
	local sim, A, B = setup(6)
	F.claim(sim, B, 760, 100, 40)
	local z = blast(sim, A, "hydrogen", F.tile(760, 100))
	expect(z ~= nil and z.n > 10000, string.format("a big zone (%d tiles)", z.n))
	local worst, ticks = 0, 0
	local t0 = os.clock()
	local slow = 0
	while #sim.fo_zones > 0 and ticks < 3000 do
		local before = #sim.d_flags
		local c0 = os.clock()
		tick(sim)
		slow = math.max(slow, os.clock() - c0)
		worst = math.max(worst, #sim.d_flags - before)
		F.clear(sim)
		ticks += 1
	end
	expect(#sim.fo_zones == 0, string.format("healed %.1f s after the blast", (sim.tick - z.born) / 10))
	expect(worst <= Rules.FALLOUT_TILES_PER_TICK, string.format("the worst tick changed %d flags", worst))
	print(string.format("  (slowest tick %.2f ms, %.0f ms in all)", slow * 1000, (os.clock() - t0) * 1000))
	expect(sim.fallout_count == 0 and count_fallout(sim) == 0, "nothing left")
end

-- =============================================================================================
print("the mirror: GameState counts fallout by its bit (snapshot and deltas), and the same seed plays the same")
do
	local function play(seed)
		local sim, A, B = setup(seed)
		local gs = GameState.new(F.map)
		gs.flags = buffer.create(F.N)
		buffer.copy(gs.flags, 0, sim.flags, 0, F.N)
		gs.fallout_count = count_fallout(sim)
		local mirror_ok = true
		sim:launch_nuke(A, "atom", AIM)
		sim:start_attack(A, 0, 800000)
		for k = 1, 1400 do
			tick(sim, true)
			gs:apply_delta({ t = sim.tick, flags = sim.d_flags })
			F.clear(sim)
			if k % 100 == 0 and (gs.fallout_count ~= sim.fallout_count or buffer.tostring(gs.flags) ~= buffer.tostring(sim.flags)) then
				mirror_ok = false
			end
			if k == 300 and gs.fallout_count > 0 then
				-- a late joiner's snapshot of this moment counts the same
				local snap = {
					map_id = F.map.id,
					map_w = F.W,
					map_h = F.H,
					t = sim.tick,
					phase = Defs.PHASE_PLAYING,
					phase_left = 0,
					time_limit_ticks = 0,
					playing_since = 0,
					mirvs_launched = 0,
					winner = 0,
					over_reason = -1,
					owner = buffer.create(F.N * 4),
					flags = sim.flags,
					owners = {},
					structs = {},
					roads = {},
					units = {},
					nukes = {},
					shells = {},
					sam_missiles = {},
					attacks = {},
					allies = {},
					requests = {},
				}
				local g2 = GameState.new(F.map)
				g2:load_snapshot(snap)
				if g2.fallout_count ~= sim.fallout_count then
					mirror_ok = false
				end
			end
		end
		return sim, mirror_ok, A
	end
	local s1, ok1, A1 = play(7)
	local s2, ok2, A2 = play(7)
	expect(ok1 and ok2, "the mirror matches the sim every 100 ticks; a snapshot counts hot and fringe tiles")
	expect(
		buffer.tostring(s1.flags) == buffer.tostring(s2.flags)
			and buffer.tostring(s1.owner) == buffer.tostring(s2.owner)
			and s1.o_gold[A1] == s2.o_gold[A2]
			and s1.salvage_paid == s2.salvage_paid,
		"the same seed: the same flags, land and gold"
	)
	-- GameState's stage helpers
	local gs = GameState.new(F.map)
	gs.flags = buffer.create(F.N)
	buffer.writeu8(gs.flags, 10, F_FALLOUT + F_HOT)
	buffer.writeu8(gs.flags, 11, F_FALLOUT)
	buffer.writeu8(gs.flags, 12, F_FALLOUT + F_HEAL)
	expect(
		gs:fallout_stage(10) == "hot" and gs:fallout_stage(11) == "ash" and gs:fallout_stage(12) == "heal" and gs:fallout_stage(13) == nil,
		"fallout_stage: hot / ash / heal / none"
	)
	expect(gs:is_hot(10) and not gs:is_hot(11) and gs:is_healing(12) and gs:has_fallout(12), "is_hot / is_healing / has_fallout")
end

local _ = { hot_zone, Ev }
F.finish("fallout_stages")
