-- The Arsenal's round 5 units (agent N): paratroopers, EMP, orbital laser, Fortress, Commandos,
-- Eraser. Their Sim rules (Core/SimArsenal + small hunks in SimAttacks / Sim), costs, cooldowns,
-- unlock checks, the shop data (Data/Arsenal: campaign rewards, campaign_bits) and the wire.
-- Run: .bin/lune run tests/arsenal_units.luau
local F = require("./simsys_fixture")
local Defs, Ev, Rules = F.Defs, F.Ev, F.Rules
local expect = F.expect
local Arsenal = require("../src/shared/Data/Arsenal")
local Products = require("../src/shared/Data/Products")
local Protocol = require("../src/shared/Net/Protocol")
local GameState = require("../src/shared/Core/GameState")

local STRUCT_KINDS = 16
local U = Defs.UNLOCK

local function owned(sim, t)
	return buffer.readi32(sim.owner, t * 4)
end

local function run_until(sim, cond, max_ticks)
	for _ = 1, max_ticks or 1000 do
		F.advance(sim, 1)
		sim:construction_tick()
		sim:arsenal_tick()
		sim:nukes_tick()
		if cond() then
			return true
		end
	end
	return false
end

local function finish_building(sim)
	F.advance(sim, 400)
	sim:construction_tick()
end

local function landed(sim)
	return function()
		return #sim.nukes == 0
	end
end

-- A in Kazakhstan, B right next to it (their lands touch), both rich.
local function setup(seed)
	local sim = F.new_sim(seed)
	local A = F.owner(sim, "Alpha", Defs.KIND_HUMAN, 100000000, 100000)
	local B = F.owner(sim, "Bravo", Defs.KIND_HUMAN, 100000000, 400000)
	F.claim(sim, A, 690, 100, 12)
	F.claim(sim, B, 716, 100, 14)
	sim.o_cap[A] = 500000
	sim.o_cap[B] = 1000000
	return sim, A, B
end

local function count_owned(sim, tiles, id)
	local n = 0
	for _, t in tiles do
		if owned(sim, t) == id then
			n += 1
		end
	end
	return n
end

--- A message to `to` that starts with `prefix` (cooldown texts count down).
local function has_prefix(sim, prefix, to)
	for _, m in F.msgs(sim, to) do
		if string.sub(m, 1, #prefix) == prefix then
			return true
		end
	end
	return false
end

local function fallout(sim, t)
	return bit32.band(buffer.readu8(sim.flags, t), Defs.F_FALLOUT) ~= 0
end

-- =============================================================================================
print("Defs and Rules: kinds, bits, tables")
do
	expect(Defs.S_FORTRESS == 11 and Defs.STRUCT_KIND_COUNT == 12, "the Fortress is structure kind 11")
	expect(
		Defs.N_EMP == 9 and Defs.N_ERASER == 10 and Defs.N_ORBITAL == 11 and Defs.N_PARA == 12 and Defs.NUKE_KIND_COUNT == 13,
		"EMP, Eraser, orbital laser, paratroopers are munitions 9 to 12"
	)
	expect(
		Defs.nuke_kind_from_name("paratroopers") == Defs.N_PARA and Defs.struct_kind_from_name("fortress") == Defs.S_FORTRESS,
		"names"
	)
	local bits, sum = {}, 0
	for _, k in { "paratroopers", "emp", "orbital", "fortress", "commandos", "eraser" } do
		local b = U[k]
		expect(type(b) == "number" and b >= 128 and not bits[b], "a new bit for " .. k)
		bits[b] = true
		sum += b
	end
	expect(Defs.UNLOCK_ALL == 127 + sum, "UNLOCK_ALL has every bit")
	expect(
		Defs.STRUCT_UNLOCK[Defs.S_FORTRESS] == U.fortress
			and Defs.NUKE_UNLOCK[Defs.N_EMP] == U.emp
			and Defs.NUKE_UNLOCK[Defs.N_ERASER] == U.eraser
			and Defs.NUKE_UNLOCK[Defs.N_ORBITAL] == U.orbital
			and Defs.NUKE_UNLOCK[Defs.N_PARA] == U.paratroopers,
		"each kind asks for its bit"
	)
	expect(Defs.capture_destroys(Defs.S_FORTRESS), "a captured Fortress is destroyed")
	local ok = true
	for k = 0, Defs.STRUCT_KIND_COUNT - 1 do
		for _, t in { Rules.BUILD_TICKS, Rules.UPGRADABLE, Rules.RELOAD_TICKS, Rules.STRUCT_HP } do
			if t[k] == nil then
				ok = false
			end
		end
	end
	expect(ok, "every structure table covers kind 11")
	ok = true
	for k = 0, Defs.NUKE_KIND_COUNT - 1 do
		for _, t in {
			Rules.NUKE_COST,
			Rules.NUKE_INNER_FULL,
			Rules.NUKE_OUTER_FULL,
			Rules.NUKE_RADIUS,
			Rules.NUKE_INTERCEPT_P,
			Rules.NUKE_SPEED_FULL,
			Rules.NUKE_FLAT,
			Rules.NUKE_LAUNCHER,
			Rules.STRIKE_DAMAGE,
		} do
			if t[k] == nil then
				ok = false
			end
		end
	end
	expect(ok, "every munition table covers kinds 9 to 12")
	expect(
		Rules.NUKE_LAUNCHER[Defs.N_EMP] == Defs.S_SILO
			and Rules.NUKE_LAUNCHER[Defs.N_ERASER] == Defs.S_SILO
			and Rules.NUKE_LAUNCHER[Defs.N_ORBITAL] == -1
			and Rules.NUKE_LAUNCHER[Defs.N_PARA] == -1,
		"EMP and Eraser leave a silo, the others no launcher"
	)
	expect(
		Rules.NUKE_INTERCEPT_P[Defs.N_EMP] > 0
			and Rules.NUKE_INTERCEPT_P[Defs.N_ERASER] > 0
			and Rules.NUKE_INTERCEPT_P[Defs.N_ORBITAL] == 0
			and Rules.NUKE_INTERCEPT_P[Defs.N_PARA] == 0,
		"SAMs can stop an EMP and an Eraser only"
	)
	expect(
		Rules.nuke_cost("emp") == 1500000
			and Rules.nuke_cost("eraser") == 5000000
			and Rules.nuke_cost("orbital") == 1500000
			and Rules.nuke_cost("paratroopers") == 250000,
		"gold prices"
	)
	expect(
		Rules.build_cost("fortress", 0) == 600000
			and Rules.build_cost("fortress", 1) == 900000
			and Rules.build_cost("fortress", 9) == 1500000,
		"Fortress price ladder"
	)
	expect(not Rules.is_upgradable(Defs.S_FORTRESS), "a Fortress has no levels")
	expect(Rules.fortress_range() > Rules.defense_range(), "a Fortress guards further than a post")
	for _, k in { "paratroopers", "emp", "orbital", "commandos", "eraser" } do
		expect((Rules.ARSENAL_COOLDOWN[k] or 0) > 0, "a cooldown for " .. k)
	end
end

-- =============================================================================================
print("unlocks gate every new unit")
do
	local sim, A, _B = setup(1)
	local own = F.tile(690, 100)
	local enemy = F.tile(716, 100)
	sim:add_struct(Defs.S_SILO, A, own)
	finish_building(sim)
	F.clear(sim)
	expect(
		not sim:try_build(A, "fortress", F.tile(696, 100))
			and F.has_msg(sim, "Unlock Fortress in the Arsenal first", A),
		"the Fortress is locked"
	)
	for _, k in { "emp", "eraser", "orbital", "paratroopers" } do
		F.clear(sim)
		local title = Defs.NUKE_TITLES[Defs.nuke_kind_from_name(k)]
		expect(
			not sim:launch_nuke(A, k, enemy) and F.has_msg(sim, "Unlock the " .. title .. " in the Arsenal first", A),
			k .. " is locked"
		)
	end
	F.clear(sim)
	expect(
		not sim:reinforce(A, "commandos") and F.has_msg(sim, "Unlock Commandos in the Arsenal first", A),
		"Commandos are locked"
	)
	expect(#sim.nukes == 0 and sim.n_structs == 1 and sim.o_gold[A] == 100000000, "nothing launched, nothing charged")
	sim:set_unlocks(A, Defs.UNLOCK_ALL)
	expect(sim.o_unlock[A] == Defs.UNLOCK_ALL, "set_unlocks keeps the new bits")
end

-- =============================================================================================
print("EMP: enemy buildings go dark, then come back")
do
	local sim, A, B = setup(2)
	sim:set_unlocks(A, U.emp)
	sim:add_struct(Defs.S_SILO, A, F.tile(688, 100))
	local aim = F.tile(716, 100)
	local fac = sim:add_struct(Defs.S_FACTORY, B, F.tile(714, 98))
	local bank = sim:add_struct(Defs.S_BANK, B, F.tile(718, 102))
	local post = sim:add_struct(Defs.S_DEFENSE, B, F.tile(712, 102))
	local city = sim:add_struct(Defs.S_CITY, B, F.tile(720, 98))
	local mine = sim:add_struct(Defs.S_CITY, A, F.tile(700, 100))
	finish_building(sim)
	expect(fac.active and bank.active and post.active and city.active, "B's buildings work")
	local cover_at = post.tile
	expect(buffer.readu8(sim.def_cover, cover_at) > 0, "the post covers its tile")
	local bank_lv = sim.o_alevel[B * STRUCT_KINDS + Defs.S_BANK]
	F.clear(sim)
	local gold0 = sim.o_gold[A]
	expect(sim:launch_nuke(A, "emp", aim), "an EMP leaves the silo")
	expect(sim.o_gold[A] == gold0 - 1500000, "1.5M gold")
	local ev = F.events(sim, Ev.ARSENAL)
	expect(
		#ev == 1 and ev[1][2] == A and ev[1][3] == U.emp and ev[1][4] == sim.tick + Rules.ARSENAL_COOLDOWN.emp,
		"Ev.ARSENAL: the next EMP's tick"
	)
	F.clear(sim)
	expect(
		not sim:launch_nuke(A, "emp", aim) and F.has_msg(sim, "EMP ready again in 60 s", A),
		"cooldown: a second EMP waits"
	)
	expect(run_until(sim, landed(sim), 300), "the EMP lands")
	local t_hit = sim.tick
	expect(
		not fac.active and not bank.active and not post.active,
		"factory, bank and post are dark"
	)
	expect(city.active and mine.active, "cities and the launcher's own buildings are spared")
	expect(sim.o_alevel[B * STRUCT_KINDS + Defs.S_BANK] == bank_lv - bank.level, "a dark bank pays nothing")
	expect(table.find(sim.factory_list, fac) == nil, "a dark factory sends no trucks")
	expect(buffer.readu8(sim.def_cover, cover_at) == 0, "a dark post defends nothing")
	expect(fac.active_tick == t_hit + Rules.EMP_TICKS, "dark for EMP_TICKS")
	local lv = 0
	for _, e in F.events(sim, Ev.STRUCT_LEVEL) do
		if e[2] == fac.sid and e[4] == fac.active_tick then
			lv += 1
		end
	end
	expect(lv == 1, "the mirror hears when it comes back (STRUCT_LEVEL)")
	expect(#F.events(sim, Ev.BOOM) == 1 and F.events(sim, Ev.BOOM)[1][3] == Defs.N_EMP, "a BOOM for the effect")
	expect(owned(sim, aim) == B, "an EMP takes no land")
	expect(F.has_msg(sim, "Alpha's EMP shut down 3 of your buildings for 45 s", B), "B is told")
	F.advance(sim, Rules.EMP_TICKS)
	sim:construction_tick()
	expect(fac.active and bank.active and post.active, "they work again after 45 s")
	expect(sim.o_alevel[B * STRUCT_KINDS + Defs.S_BANK] == bank_lv, "the bank pays again")
	expect(table.find(sim.factory_list, fac) ~= nil, "the factory is back in the list")
	expect(buffer.readu8(sim.def_cover, cover_at) > 0, "the post defends again")
	F.advance(sim, Rules.ARSENAL_COOLDOWN.emp)
	expect(sim:arsenal_wait(A, "emp") == 0, "the cooldown ends")
end

-- =============================================================================================
print("EMP: a SAM can stop it")
do
	local sim, A, B = setup(3)
	sim:set_unlocks(A, U.emp)
	sim:add_struct(Defs.S_SILO, A, F.tile(688, 100))
	sim:add_struct(Defs.S_SAM, B, F.tile(716, 100))
	finish_building(sim)
	F.clear(sim)
	expect(sim:launch_nuke(A, "emp", F.tile(718, 100)), "launched")
	run_until(sim, landed(sim), 300)
	expect(#F.events(sim, Ev.SAM_LAUNCH) >= 1, "B's SAM fires at it")
end

-- =============================================================================================
print("Eraser: enemy land back to blank land, no fallout")
do
	local sim, A, B = setup(4)
	sim:set_unlocks(A, U.eraser)
	sim:add_struct(Defs.S_SILO, A, F.tile(686, 100))
	local bcity = sim:add_struct(Defs.S_CITY, B, F.tile(716, 98))
	finish_building(sim)
	local aim = F.tile(716, 100)
	local _, radius = sim.R.nuke_radii(Defs.N_ERASER)
	local disc = sim:disk_tiles(aim, radius, true)
	local a_in = count_owned(sim, disc, A)
	local b_in = count_owned(sim, disc, B)
	-- an old fallout tile in the disc (no one's land)
	local old = -1
	for _, t in disc do
		if owned(sim, t) == 0 then
			old = t
			break
		end
	end
	expect(old >= 0, "a no one's tile in the disc")
	buffer.writeu8(sim.flags, old, Defs.F_FALLOUT)
	sim.fallout_count += 1
	local tiles0, troops0 = sim.o_tiles[B], sim.o_troops[B]
	F.clear(sim)
	expect(sim:launch_nuke(A, "eraser", aim), "an Eraser leaves the silo")
	expect(sim.o_gold[A] == 100000000 - 5000000, "5M gold")
	expect(run_until(sim, landed(sim), 400), "it lands")
	expect(count_owned(sim, disc, B) == 0, "no B land left in the disc")
	expect(count_owned(sim, disc, A) == a_in, "the launcher's own land is spared")
	expect(sim.o_tiles[B] == tiles0 - b_in, "B lost exactly the disc")
	local keep = (tiles0 - b_in) / tiles0
	expect(math.abs(sim.o_troops[B] - troops0 * keep) < 1, "B's troops shrink in step with its land")
	local any_fallout = false
	for _, t in disc do
		if fallout(sim, t) then
			any_fallout = true
		end
	end
	expect(not any_fallout and sim.fallout_count == 0, "no fallout, the old fallout cleared")
	expect(bcity.dead, "B's city in the disc is destroyed")
	expect(F.has_msg(sim, "Alpha destroyed your City", B), "B is told")
	F.clear(sim)
	expect(
		not sim:launch_nuke(A, "eraser", F.tile(726, 100)) and has_prefix(sim, "Eraser ready again in 17", A),
		"3 minutes before the next"
	)
end

-- =============================================================================================
print("Eraser and EMP spare allies")
do
	local sim, A, B = setup(5)
	sim:set_unlocks(A, U.eraser)
	local C = F.owner(sim, "Charlie", Defs.KIND_HUMAN, 0, 50000)
	F.claim(sim, C, 716, 118, 4)
	sim.alliances[math.min(A, C) * 1024 + math.max(A, C)] = true
	expect(sim:allied(A, C), "A and C are allies")
	sim:add_struct(Defs.S_SILO, A, F.tile(686, 100))
	finish_building(sim)
	local aim = F.tile(716, 106)
	local _, radius = sim.R.nuke_radii(Defs.N_ERASER)
	local disc = sim:disk_tiles(aim, radius, true)
	local c_in = count_owned(sim, disc, C)
	expect(c_in > 0, "C has land in the disc")
	expect(sim:launch_nuke(A, "eraser", aim), "launched")
	run_until(sim, landed(sim), 400)
	expect(count_owned(sim, disc, C) == c_in and sim:allied(A, C), "the ally keeps its land and the alliance")
	expect(count_owned(sim, disc, B) == 0, "the enemy doesn't")
end

-- =============================================================================================
print("orbital laser: anywhere, unstoppable, no fallout")
do
	local sim, A, B = setup(6)
	sim:set_unlocks(A, U.orbital)
	local sam = sim:add_struct(Defs.S_SAM, B, F.tile(718, 102))
	local bfac = sim:add_struct(Defs.S_FACTORY, B, F.tile(716, 100))
	finish_building(sim)
	local aim = F.tile(716, 100)
	F.clear(sim)
	expect(sim:launch_nuke(A, "orbital", aim), "no launcher needed")
	expect(sim.o_gold[A] == 100000000 - 1500000, "1.5M gold")
	local n = sim.nukes[1]
	expect(
		n ~= nil and n.kind == Defs.N_ORBITAL and n.from_tile % F.W == aim % F.W and n.from_tile < aim,
		"it comes straight down onto the aim"
	)
	expect(n.flight == 20, "a 2-second charge")
	expect(F.has_msg(sim, "Alpha aimed an orbital laser at you!", B), "B is warned")
	local _, radius = sim.R.nuke_radii(Defs.N_ORBITAL)
	local disc = sim:disk_tiles(aim, radius, true)
	local b_in = count_owned(sim, disc, B)
	expect(b_in > 0, "B land under it")
	expect(run_until(sim, landed(sim), 100), "it fires")
	expect(#F.events(sim, Ev.SAM_LAUNCH) == 0 and sam.active, "B's SAM next to it never fires")
	expect(count_owned(sim, disc, B) == 0 and count_owned(sim, disc, 0) >= b_in, "the disc is no one's land")
	local any_fallout = false
	for _, t in disc do
		if fallout(sim, t) then
			any_fallout = true
		end
	end
	expect(not any_fallout, "no fallout")
	expect(bfac.dead, "the factory under it is destroyed")
	F.clear(sim)
	expect(
		not sim:launch_nuke(A, "orbital", F.tile(726, 100)) and has_prefix(sim, "Orbital Laser ready again in 8", A),
		"90 s before the next"
	)
	F.clear(sim)
	F.advance(sim, Rules.ARSENAL_COOLDOWN.orbital)
	expect(
		not sim:launch_nuke(A, "orbital", F.tile(690, 100)) and F.has_msg(sim, "You can't strike your own land", A),
		"not on your own land"
	)
	sim.o_gold[A] = 0
	F.clear(sim)
	expect(
		not sim:launch_nuke(A, "orbital", F.tile(726, 100))
			and F.has_msg(sim, "Not enough gold for the Orbital Laser", A),
		"gold first"
	)
	expect(sim:arsenal_wait(A, "orbital") == 0, "a refused shot starts no cooldown")
end

-- =============================================================================================
print("paratroopers: a drop, a pocket, an attack")
do
	local sim, A, B = setup(7)
	sim:set_unlocks(A, U.paratroopers)
	local aim = F.tile(722, 100)
	F.clear(sim)
	local troops0 = sim.o_troops[A]
	expect(sim:launch_nuke(A, "paratroopers", aim), "they take off")
	local n = sim.nukes[1]
	local drop = math.floor(troops0 * Rules.PARA_SHARE)
	expect(sim.o_troops[A] == troops0 - drop and n.troops == drop, "a quarter of the troops at home")
	expect(sim.o_gold[A] == 100000000 - 250000, "250K gold")
	expect(owned(sim, n.from_tile) == A, "from the nearest of A's land")
	expect(F.has_msg(sim, "Alpha is dropping paratroopers on your land!", B), "B is warned")
	local _, pocket = sim.R.nuke_radii(Defs.N_PARA)
	local disc = sim:disk_tiles(aim, pocket, true)
	expect(run_until(sim, landed(sim), 200), "they land")
	expect(owned(sim, aim) == A and count_owned(sim, disc, A) == #disc, "the pocket is A's")
	local a = sim:attack_between(A, B)
	expect(a ~= nil and a.front > 0, "and they attack B from it")
	expect(F.has_msg(sim, "Alpha dropped paratroopers on your land!", B), "B is told")
	F.clear(sim)
	expect(
		not sim:launch_nuke(A, "paratroopers", F.tile(724, 104))
			and F.has_msg(sim, "Paratroopers ready again in 45 s", A),
		"45 s before the next drop"
	)
	F.advance(sim, Rules.ARSENAL_COOLDOWN.paratroopers)
	-- too far from A's land
	local far = -1
	local reach = sim.R.para_range() + F.d(12) + 2
	local home = F.tile(690, 100)
	for _, t in F.land_tiles() do
		if owned(sim, t) == 0 and sim.range_d2(home, t) > reach * reach and sim.range_d2(home, t) < 4 * reach * reach then
			far = t
			break
		end
	end
	expect(far >= 0 and sim:_para_base(A, far) < 0, "a land tile out of reach")
	F.clear(sim)
	expect(
		not sim:launch_nuke(A, "paratroopers", far) and F.has_msg(sim, "That is too far from your land", A),
		"too far"
	)
	local water = -1
	for t = F.tile(716, 100), F.N - 1 do
		if buffer.readu8(sim.land, t) == 0 then
			water = t
			break
		end
	end
	F.clear(sim)
	expect(
		not sim:launch_nuke(A, "paratroopers", water) and F.has_msg(sim, "Paratroopers need land to jump on", A),
		"not into the sea"
	)
	F.clear(sim)
	expect(
		not sim:launch_nuke(A, "paratroopers", F.tile(690, 100)) and F.has_msg(sim, "Drop them on land that isn't yours", A),
		"not on your own land"
	)
	sim.o_shield_until[B] = sim.tick + 100
	F.clear(sim)
	expect(not sim:launch_nuke(A, "paratroopers", F.tile(724, 104)), "not on someone who just spawned")
	expect(sim:arsenal_wait(A, "paratroopers") == 0, "refused drops start no cooldown")
end

-- =============================================================================================
print("paratroopers: over the sea")
do
	local sim, A, _B = setup(8)
	sim:set_unlocks(A, U.paratroopers)
	-- a coast tile of A's land, and land across water within reach
	local coast = -1
	for _, t in F.coast_tiles() do
		if owned(sim, t) == 0 then
			coast = t
			break
		end
	end
	expect(coast >= 0, "a coast")
	local C = F.owner(sim, "Coast", Defs.KIND_HUMAN, 100000000, 100000)
	sim:set_owner(coast, C)
	-- the nearest land across water that isn't reachable on foot: any land within reach that is
	-- not connected through C's single tile is fine for the Sim (it never looks for a path)
	local target = -1
	for _, t in sim:disk_tiles(coast, sim.R.para_range() * 0.8, true) do
		if owned(sim, t) == 0 and sim.range_d2(coast, t) > 9 then
			target = t
			break
		end
	end
	sim:set_unlocks(C, U.paratroopers)
	expect(target >= 0 and sim:launch_nuke(C, "paratroopers", target), "a one-tile coast drops its troops anywhere in reach")
	run_until(sim, landed(sim), 300)
	expect(owned(sim, target) == C, "they hold the drop tile")
end

-- =============================================================================================
print("Fortress: a super defense post")
do
	local function duel(fortress: boolean)
		local sim, A, B = setup(9)
		sim:set_unlocks(A, U.fortress)
		local site = F.tile(693, 100)
		local s
		if fortress then
			local ok = sim:try_build(A, "fortress", site)
			expect(ok, "a Fortress is built")
			s = sim.structs[sim.next_sid - 1]
			expect(s.kind == Defs.S_FORTRESS and sim.o_gold[A] == 100000000 - 600000, "600K gold")
			expect(not s.active and s.active_tick == sim.tick + Rules.BUILD_TICKS[Defs.S_FORTRESS], "15 s to build")
		else
			s = sim:add_struct(Defs.S_DEFENSE, A, site)
		end
		finish_building(sim)
		sim.o_troops[B] = 400000
		sim.o_troops[A] = 100000
		local tiles0 = sim.o_tiles[B]
		local a = sim:start_attack(B, A, 200000, -1)
		local t0 = sim.tick
		for i = 1, 20 do
			sim.tick = t0 + i
			sim:attacks_tick()
		end
		local lost = 200000 - (if a.dead then 0 else a.troops)
		local taken = sim.o_tiles[B] - tiles0
		return sim, A, s, lost, taken
	end
	local sim, A, fort, lost_f, taken_f = duel(true)
	local _, _, _, lost_p, taken_p = duel(false)
	expect(sim.fortress_count == 1, "one Fortress at work")
	local edge = -1
	local rp, rf = sim.R.defense_range(), sim.R.fortress_range()
	for _, t in sim:disk_tiles(fort.tile, rf, true) do
		local d2 = sim.range_d2(fort.tile, t)
		if d2 > (rp + 1) * (rp + 1) and d2 <= rf * rf then
			edge = t
			break
		end
	end
	expect(edge >= 0 and buffer.readu8(sim.def_cover, edge) > 0, "it covers further than a post")
	expect(sim:_defense_post_covers(edge, A) and sim:_fortress_covers(edge, A), "and defends there")
	print(string.format("    post: %d lost for %d tiles; fortress: %d lost for %d tiles", lost_p, taken_p, lost_f, taken_f))
	expect(taken_f <= taken_p, "attackers take no more land past a Fortress")
	expect(
		lost_f / math.max(taken_f, 1) > 1.5 * lost_p / math.max(taken_p, 1),
		"attackers lose far more per tile against a Fortress"
	)
	sim:destroy_struct(fort)
	expect(sim.fortress_count == 0 and buffer.readu8(sim.def_cover, edge) == 0, "destroyed: the cover goes")
	expect(not sim:_defense_post_covers(edge, A), "and so does the defense")
end

-- =============================================================================================
print("Fortress: an EMP turns it off")
do
	local sim, A, B = setup(10)
	sim:set_unlocks(B, U.fortress)
	sim:set_unlocks(A, U.emp)
	sim:add_struct(Defs.S_SILO, A, F.tile(686, 100))
	local fort = sim:add_struct(Defs.S_FORTRESS, B, F.tile(716, 100))
	finish_building(sim)
	expect(sim.fortress_count == 1, "it works")
	sim:launch_nuke(A, "emp", F.tile(716, 100))
	run_until(sim, landed(sim), 300)
	expect(not fort.active and sim.fortress_count == 0, "dark")
	expect(buffer.readu8(sim.def_cover, fort.tile) == 0, "no cover while dark")
	F.advance(sim, Rules.EMP_TICKS)
	sim:construction_tick()
	expect(fort.active and sim.fortress_count == 1 and buffer.readu8(sim.def_cover, fort.tile) > 0, "back after 45 s")
	sim:set_owner(fort.tile, A)
	expect(fort.dead and sim.fortress_count == 0, "a captured Fortress is destroyed")
end

-- =============================================================================================
print("Commandos: the next attack fights at double strength")
do
	local function duel(elite: boolean)
		local sim, A, B = setup(11)
		sim:set_unlocks(A, U.commandos)
		sim.o_troops[B] = 300000
		if elite then
			F.clear(sim)
			sim:_apply_intent(A, { type = "reinforce", kind = "commandos" })
			expect(sim.o_elite_until[A] == sim.tick + Rules.COMMANDO_ARM_TICKS, "the intent readies them")
			expect(sim.o_gold[A] == 100000000 - Rules.COMMANDO_COST, "300K gold")
			local ev = F.events(sim, Ev.ARSENAL)
			expect(#ev == 1 and ev[1][3] == U.commandos and ev[1][5] == sim.o_elite_until[A], "Ev.ARSENAL: armed")
			F.clear(sim)
			expect(
				not sim:reinforce(A, "commandos") and F.has_msg(sim, "Your commandos are waiting: attack a country", A),
				"one at a time"
			)
		end
		F.clear(sim)
		local a = sim:start_attack(A, B, 100000, -1)
		if elite then
			expect(a.elite_until == sim.tick + Rules.COMMANDO_ELITE_TICKS and sim.o_elite_until[A] == 0, "the attack takes them")
			local ev = F.events(sim, Ev.ARSENAL)
			expect(#ev == 1 and ev[1][5] == 0, "Ev.ARSENAL: no longer armed")
			expect(F.has_msg(sim, "Your commandos lead the attack on Bravo", A), "A is told")
		else
			expect(a.elite_until == nil, "a plain attack")
		end
		local tiles0 = sim.o_tiles[A]
		local t0 = sim.tick
		for i = 1, 30 do
			sim.tick = t0 + i
			sim:attacks_tick()
		end
		return sim, A, B, 100000 - (if a.dead then 0 else a.troops), sim.o_tiles[A] - tiles0
	end
	local _, _, _, lost_e, taken_e = duel(true)
	local _, _, _, lost_n, taken_n = duel(false)
	print(string.format("    plain: %d lost for %d tiles; commandos: %d lost for %d tiles", lost_n, taken_n, lost_e, taken_e))
	expect(taken_e >= taken_n, "commandos take at least as much land")
	expect(lost_e / math.max(taken_e, 1) < 0.7 * lost_n / math.max(taken_n, 1), "and lose far fewer troops per tile")
	-- the window runs out
	local sim, A, B = setup(12)
	sim:set_unlocks(A, U.commandos)
	expect(sim:reinforce(A, "commandos"), "called")
	F.advance(sim, Rules.COMMANDO_ARM_TICKS + 1)
	local a = sim:start_attack(A, B, 1000, -1)
	expect(a ~= nil and a.elite_until == nil, "too late: a plain attack")
	F.clear(sim)
	expect(not sim:reinforce(A, "commandos") and F.has_msg(sim, "Commandos ready again in 30 s", A), "cooldown")
	-- an attack on no one's land doesn't use them
	local sim2, A2 = setup(13)
	sim2:set_unlocks(A2, U.commandos)
	sim2:reinforce(A2, "commandos")
	sim2:start_attack(A2, 0, 1000, -1)
	expect(sim2.o_elite_until[A2] > sim2.tick, "expanding into empty land keeps them waiting")
	-- plain Reinforcements still work through the same intent
	local sim3, A3 = setup(14)
	sim3:set_unlocks(A3, U.reinforce)
	sim3:_apply_intent(A3, { type = "reinforce" })
	expect(sim3.o_reinforce_tick[A3] == sim3.tick, "plain Reinforcements")
end

-- =============================================================================================
print("the shop data: campaign rewards")
do
	for _, k in { "paratroopers", "emp", "orbital" } do
		local it = Arsenal.item(k)
		expect(
			it ~= nil and it.stars ~= nil and it.stars >= 20000 and it.stars <= 60000 and it.campaign == nil,
			k .. ": Stars between 20K and 60K"
		)
		local p = Products[it.product]
		expect(p ~= nil and p.grants == "unlock:" .. k and p.robux > 0 and p.robux <= 999, k .. ": a Robux product")
		expect(Arsenal.item_for(k) == it and it.bit == U[k], k .. ": opens its kind, its bit")
	end
	expect(Arsenal.item("orbital").stars == 60000, "the orbital laser: the highest Stars")
	for k, m in { fortress = "m03", commandos = "m07", eraser = "m10" } do
		local it = Arsenal.item(k)
		expect(it ~= nil and it.stars == nil and it.campaign == m and Products[it.product] == nil, k .. ": campaign only")
		expect(Arsenal.CAMPAIGN_TEXT[m] ~= nil, k .. ": the shop's text")
		expect(Arsenal.item_for(k) == it and it.bit == U[k], k .. ": opens its kind, its bit")
	end
	expect(Arsenal.campaign_bits({}) == 0 and Arsenal.campaign_bits(nil) == 0, "no progress: no bits")
	expect(Arsenal.campaign_bits({ m01 = 3, m02 = 2 }) == 0, "Act I unfinished")
	expect(Arsenal.campaign_bits({ m03 = 1 }) == U.fortress, "Act I: the Fortress")
	expect(Arsenal.campaign_bits({ m03 = 0, m07 = 2 }) == U.commandos, "no stars is no win")
	expect(
		Arsenal.campaign_bits({ m03 = 3, m07 = 1, m10 = 1 }) == U.fortress + U.commandos + U.eraser,
		"the whole campaign: all three"
	)
	expect(Arsenal.campaign_bits({ m03 = "3", m10 = 0 / 0 }) == 0, "junk is no win")
	expect(Arsenal.campaign_has("eraser", { m10 = 2 }) and not Arsenal.campaign_has("eraser", { m03 = 2 }), "campaign_has")
	expect(not Arsenal.campaign_has("mega", { m03 = 3 }), "a shop item is no campaign reward")
	expect(Arsenal.next_goal({ mega = true }).key == "paratroopers", "the Stars ladder: paratroopers after the Mega Nuke")
	local all = {}
	for _, it in Arsenal.ITEMS do
		if it.stars ~= nil then
			all[it.key] = true
		end
	end
	expect(Arsenal.next_goal(all) == nil, "campaign rewards are never a Stars goal")
end

-- =============================================================================================
print("the wire and the mirror")
do
	local function roundtrip(it)
		local b = Protocol.encode_intent(it)
		if b == nil then
			return nil
		end
		return Protocol.decode_intent(b)
	end
	local c = roundtrip({ type = "reinforce", kind = "commandos" })
	expect(c ~= nil and c.type == "reinforce" and c.kind == "commandos", "a Commandos call travels")
	local p = roundtrip({ type = "nuke", kind = "paratroopers", tile = 1234 })
	expect(p ~= nil and p.kind == "paratroopers" and p.tile == 1234, "a paratrooper drop travels")
	local gs = GameState.new()
	expect(type(gs.arsenal_ready) == "table", "GameState keeps the cooldowns")
	local handlers = (GameState :: any).HANDLERS
	if handlers ~= nil and handlers[Ev.ARSENAL] ~= nil then
		handlers[Ev.ARSENAL](gs, { Ev.ARSENAL, 3, U.orbital, 900, 0 })
		handlers[Ev.ARSENAL](gs, { Ev.ARSENAL, 3, U.commandos, 1200, 700 })
		expect(gs.arsenal_ready[3 * 8192 + U.orbital] == 900 and gs.commandos_until[3] == 700, "Ev.ARSENAL is mirrored")
	end
end

F.finish("arsenal_units")
