--!nocheck
-- (this fork, round 5) A mission's objectives, the units a mission lends and the rewards of a first win:
-- Data/CampaignOps (the data and the star rule) and UI/ObjectiveRun (the runner's pure half).
--   1. The data: every mission has one main twist and two bonus slots of known kinds, short texts,
--      lines from the cast, varied twists across the campaign; m01 stays light (the tutorial).
--   2. The places: every fixed spot snaps to land (a coast where it must be) close to where it was
--      written, on its mission's real map; every zone has land to hold.
--   3. Stars: 1 + the bonus slots; the server's sanitize caps a claim by its flags, checks par on the
--      claim's minutes, and keeps an old client's claim (no flags) on Data/Campaign's par stars.
--   4. Rewards and bits: the act ends name their units; campaign keys / bits come from the record
--      (only units Data/Arsenal has), lends only for the mission's match.
--   5. The runner on a real Sim (the Pangaea test map, the player and a boss side by side): capture
--      spots round the boss, a hold zone, the boss's depots built inside his land and taken, a protect
--      ally allied and attacked, survive waves, the Eraser's pulse (never near the capital), bonus
--      objectives (build, no_build, par, ally_with, conquer), and the stars a win would bring.
-- Run: .bin/lune run tests/campaign_ops.luau
require("./prelude")
require("./fixtures/fixture_maps")
local Ops = require("../src/shared/Data/CampaignOps")
local Campaign = require("../src/shared/Data/Campaign")
local Arsenal = require("../src/shared/Data/Arsenal")
local Defs = require("../src/shared/Core/Defs")
local WorldMap = require("../src/shared/Core/WorldMap")
local Sim = require("../src/shared/Core/Sim")
local ObjectiveRun = require("../src/client/UI/ObjectiveRun")

local fails = 0
local function expect(c: any, w: string)
	if c then
		print("  ok   " .. w)
	else
		fails += 1
		print("  FAIL " .. w)
	end
end

-- =============================================================================================
print("1. The data")
do
	local mains = {}
	local kinds_seen = {}
	for _, level in Campaign.LEVELS do
		local id = level.id
		local ops = Ops.get(id)
		expect(ops ~= nil, id .. ": has ops")
		if ops == nil then
			continue
		end
		local main = ops.main
		expect(type(main) == "table" and Ops.MAIN_KINDS[main.kind] == true, id .. ": a main twist of a known kind (" .. tostring(main and main.kind) .. ")")
		expect(type(ops.bonus) == "table" and #ops.bonus == 2, id .. ": two bonus slots")
		for i, b in ops.bonus or {} do
			expect(Ops.BONUS_KINDS[b.kind] == true, string.format("%s: bonus %d of a known kind (%s)", id, i, tostring(b.kind)))
		end
		local key = main.kind .. (if main.near then ":" .. main.near elseif main.targets then ":fixed" else "")
		mains[key] = (mains[key] or 0) + 1
		kinds_seen[main.kind] = true
		for _, e in Ops.list(id) do
			local text = Ops.text(e.obj)
			expect(#text > 0 and #text <= Ops.TEXT_MAX and not string.find(text, "[^\32-\126]"), string.format("%s: '%s' is short plain ASCII", id, text))
			if e.obj.label ~= nil then
				expect(#e.obj.label <= Ops.LABEL_MAX, id .. ": a short map label")
			end
			if e.obj.mark ~= nil then
				expect(Ops.MARKS[e.obj.mark] == true, id .. ": a known mark (" .. tostring(e.obj.mark) .. ")")
			end
			if e.obj.struct ~= nil then
				expect(Ops.STRUCTS[e.obj.struct] ~= nil, id .. ": a known structure (" .. tostring(e.obj.struct) .. ")")
			end
			if e.obj.kind == "par" then
				local par = level.par_minutes
				expect(e.obj.minutes >= par.three and e.obj.minutes <= par.two + 0.001, id .. ": the par bonus within the mission's old times")
			end
			if e.obj.kind == "ally_with" then
				local rivals = level.opts.rivals or {}
				expect(rivals[e.obj.rival] ~= nil, id .. ": ally_with names a rival the mission has")
			end
			if e.obj.kind == "protect" then
				expect(type(e.obj.ally) == "table" and type(e.obj.ally.name) == "string" and #e.obj.ally.name <= 12, id .. ": the ally has a short name")
				for _, r in level.opts.rivals or {} do
					expect(r.name ~= e.obj.ally.name, id .. ": the ally's name is no rival's")
				end
			end
			if e.obj.kind == "boss_capital" or e.obj.near == "boss" or e.obj.kind == "destroy" or e.obj.kind == "survive" then
				expect(type(level.opts.rivals) == "table" and #level.opts.rivals >= 1, id .. ": a boss objective in a mission with a boss")
			end
		end
		-- the lines: somebody the player knows by then, short, plain
		local met = Campaign.met({ [Campaign.LEVELS[math.max(1, level.number - 1)].id] = 1 })
		met.atlas = true
		for key, l in ops.lines or {} do
			expect(
				type(l) == "table" and Campaign.cast(l.who) ~= nil and met[l.who] == true and #l.text <= Ops.LINE_MAX and not string.find(l.text, "[^\32-\126]"),
				string.format("%s: line %s from a known speaker, short (%s)", id, key, tostring(l and l.who))
			)
			local low = string.lower(l.text or "")
			expect(not string.find(low, "bad guy") and not string.find(low, "vroom"), id .. ": line " .. key .. " is serious, no side labels")
		end
		for _, key in ops.lend or {} do
			expect(type(key) == "string" and #key > 0, id .. ": a lend key")
		end
	end
	local n = 0
	for _ in mains do
		n += 1
	end
	expect(n >= 8, "the twists are varied: " .. n .. " different main twists in 10 missions")
	for _, k in { "capture", "hold", "destroy", "protect", "survive", "charge", "boss_capital" } do
		expect(kinds_seen[k] == true, "some mission's main twist is " .. k)
	end
	expect(Ops.get("m01").main.kind == "capture" and Ops.get("m01").main.near == "player", "m01 stays light: a spot near the player's own capital")
	expect(Ops.get("m01").lend == nil and Ops.get("m01").reward == nil, "m01 lends nothing, its reward is the Stars")
end

-- =============================================================================================
print("2. The places, on each mission's real map")
do
	for _, level in Campaign.LEVELS do
		local ops = Ops.get(level.id)
		local map = WorldMap.get(level.map)
		for _, e in Ops.list(level.id) do
			local obj = e.obj
			if type(obj.targets) == "table" then
				for k, p in obj.targets do
					local t = ObjectiveRun.snap(map, p.x, p.y, p.coast == true)
					local ok = t >= 0 and map:is_contestable(t) and (not p.coast or map:is_coastal(t))
					local dx = (t % map.W) - p.x * map.W
					local dy = (t // map.W) - p.y * map.H
					local off = math.sqrt(dx * dx + dy * dy)
					expect(ok and off <= 24, string.format("%s: spot %d on %s within 24 tiles (%.0f)", level.id, k, if p.coast then "a coast" else "land", off))
				end
				local need = obj.need or #obj.targets
				expect(need >= 1 and need <= #obj.targets, level.id .. ": needs 1..all of its spots")
			end
			if obj.kind == "hold" or obj.kind == "charge" then
				local center = ObjectiveRun.snap(map, obj.x, obj.y, false)
				local tiles = ObjectiveRun.disk(map, center, obj.r * map.W)
				local all = math.pi * (obj.r * map.W) ^ 2
				expect(center >= 0 and #tiles >= all * 0.6, string.format("%s: its zone is mostly land (%d of ~%d tiles)", level.id, #tiles, math.floor(all)))
			end
		end
		local _ = ops
	end
end

-- =============================================================================================
print("3. Stars")
do
	expect(Ops.stars("m03", false, { true, true }) == 0, "a loss: no stars")
	expect(Ops.stars("m03", true, {}) == 1, "a win: one star")
	expect(Ops.stars("m03", true, { true }) == 2 and Ops.stars("m03", true, { false, true }) == 2, "one bonus: two")
	expect(Ops.stars("m03", true, { true, true }) == 3, "both: three")
	-- m03: bonus 1 = boss capital, bonus 2 = par 12 min
	local c = Ops.sanitize({ level = "m03", won = true, stars = 3, minutes = 20, bonus = { true, true } })
	expect(c ~= nil and c.stars == 2, "the server: par flag past the par does not count (" .. tostring(c and c.stars) .. ")")
	c = Ops.sanitize({ level = "m03", won = true, stars = 3, minutes = 11, bonus = { true, true } })
	expect(c ~= nil and c.stars == 3, "the server: both flags within the par: three")
	c = Ops.sanitize({ level = "m03", won = true, stars = 3, minutes = 11, bonus = { false, false } })
	expect(c ~= nil and c.stars == 1, "the server: no flags, one star whatever is claimed")
	c = Ops.sanitize({ level = "m03", won = true, stars = 3, minutes = 30, bonus = { true, false } })
	expect(c ~= nil and c.stars == 2, "the server: a non-par bonus counts at any time")
	c = Ops.sanitize({ level = "m03", won = true, stars = 3, minutes = 6 })
	expect(c ~= nil and c.stars == 3, "an old client's claim (no flags): Data/Campaign's par stars")
	c = Ops.sanitize({ level = "m03", won = false, stars = 3, minutes = 6, bonus = { true, true } })
	expect(c ~= nil and c.stars == 0, "a loss claims no stars")
	expect(Ops.sanitize({ level = "m99", won = true, stars = 1, minutes = 2, bonus = {} }) == nil, "an unknown mission: no claim")
	expect(Ops.sanitize({ level = "m03", won = true, stars = 1, minutes = 0 / 0, bonus = {} }) == nil, "NaN minutes: no claim")
end

-- =============================================================================================
print("4. Rewards, campaign units, lends")
do
	expect(Ops.REWARD_UNITS.m03 == "fortress" and Ops.REWARD_UNITS.m07 == "commandos" and Ops.REWARD_UNITS.m10 == "eraser", "the act ends: fortress, commandos, eraser")
	for _, id in { "m03", "m07", "m10" } do
		expect(Ops.get(id).reward ~= nil and Ops.get(id).reward.unit == Ops.REWARD_UNITS[id], id .. ": its ops name the same unit")
		local it = Arsenal.item(Ops.REWARD_UNITS[id])
		if it ~= nil then
			expect(it.stars == nil, id .. ": the unit has no Stars price (campaign only)")
			expect((it :: any).campaign == nil or (it :: any).campaign == id, id .. ": Data/Arsenal's `campaign` is this mission")
			expect(type(it.bit) == "number" and it.bit > 0, id .. ": the unit has a Sim unlock bit")
		else
			print("  note " .. id .. ": Data/Arsenal has no " .. Ops.REWARD_UNITS[id] .. " yet (agent N): its reward shows the Stars")
		end
	end
	for _, level in Campaign.LEVELS do
		local r = Ops.reward(level.id)
		expect(r.stars == Campaign.reward(level.id, 0, 1) and type(r.label) == "string" and #r.label > 0, level.id .. ": reward " .. r.label)
	end
	expect(#Ops.campaign_keys({}) == 0 and Ops.campaign_bits({}) == 0, "no record, no campaign units")
	local all = { m01 = 3, m02 = 3, m03 = 1, m04 = 1, m05 = 1, m06 = 1, m07 = 2, m08 = 1, m09 = 1, m10 = 1 }
	local keys = Ops.campaign_keys(all)
	local want = 0
	for _, id in { "m03", "m07", "m10" } do
		if Arsenal.item(Ops.REWARD_UNITS[id]) ~= nil then
			want += 1
		end
	end
	expect(#keys == want, string.format("the whole campaign: %d campaign units (of the %d Data/Arsenal has)", #keys, want))
	local mask = 0
	for _, k in keys do
		mask = bit32.bor(mask, Arsenal.item(k).bit)
	end
	expect(bit32.band(Ops.campaign_bits(all), mask) == mask, "their bits are in the mask")
	expect(#Ops.campaign_keys({ m03 = 0, m07 = 0 }) == 0, "a mission without a star unlocks nothing")
	expect(#Ops.campaign_keys({ m03 = 0 / 0 }) == 0, "a NaN record unlocks nothing")
	-- lends: only what Data/Arsenal has, only for that mission
	expect(#Ops.lend("m01") == 0, "m01 lends nothing")
	expect(table.find(Ops.lend("m02"), "reinforce") ~= nil and Ops.lend_bits("m02") == Defs.UNLOCK.reinforce, "m02 lends Reinforcements (its bit)")
	for _, level in Campaign.LEVELS do
		for _, k in Ops.lend(level.id) do
			expect(Arsenal.item(k) ~= nil, level.id .. ": lends a real Arsenal item (" .. k .. ")")
		end
	end
	local o = ObjectiveRun.opts(Campaign.get("m06"))
	local base = Campaign.get("m06").opts
	expect(#o.rivals == #base.rivals + 1 and o.rivals[1].name == base.rivals[1].name and o.rivals[#o.rivals].name == "Map School", "m06: the ally joins after the rivals (the boss stays rival 1)")
	expect(#base.rivals == #Campaign.get("m06").opts.rivals and o.rivals ~= base.rivals, "the level's own opts are not changed")
	o = ObjectiveRun.opts(Campaign.get("m02"))
	expect(type(o.lend) == "table" and o.lend[1] == "reinforce", "m02's match opts carry its lend")
	o = ObjectiveRun.opts(Campaign.get("m01"))
	expect(o.lend == nil and o.rivals == nil and o.tribes == Campaign.get("m01").opts.tribes, "m01's match opts are the level's")
end

-- =============================================================================================
print("5. The runner on a real Sim")
local function new_match(seed: number, extra: { string }?)
	local map = WorldMap.get("pangaea")
	local sim = Sim.new(map, { seed = seed, difficulty = 0, tribes = 0, nations = false, max_humans = 4, spawn_ticks = 20 })
	local me = sim:add_human("me", "Me")
	local boss = sim:add_human("boss", "Cpt Rust")
	local ids = { boss }
	for _, name in extra or {} do
		table.insert(ids, sim:add_human(name, name))
	end
	-- the player west, the boss east of the middle, the others north and south
	local W, H = map.W, map.H
	local function land_near(x: number, y: number): number
		return ObjectiveRun.snap(map, x / W, y / H, false)
	end
	local a = land_near(W * 0.38, H * 0.5)
	local b = land_near(W * 0.62, H * 0.5)
	sim:submit(me, { type = "spawn", tile = a })
	sim:submit(boss, { type = "spawn", tile = b })
	for i = 2, #ids do
		sim:submit(ids[i], { type = "spawn", tile = land_near(W * 0.5, H * (if i == 2 then 0.25 else 0.75)) })
	end
	for _ = 1, 400 do
		sim:step()
		if sim.phase == Defs.PHASE_PLAYING and sim.o_spawned[me] == 1 and sim.o_spawned[boss] == 1 then
			break
		end
	end
	return sim, me, ids, map
end

local function grow(sim, id, n)
	-- (the land round a tile, given straight to `id`: a test shortcut for "the player expanded")
	for _ = 1, n do
		sim:step()
	end
	local _ = id
end

do
	local sim, me, rivals, map = new_match(7)
	local boss = rivals[1]
	expect(sim.phase == Defs.PHASE_PLAYING, "the match runs")
	local view = ObjectiveRun.view_of_sim(sim, me, rivals)
	local sim_fn = function()
		return sim
	end

	-- capture round the boss (m02's kind)
	local run = { level = "test", items = {}, next_t = 0, logs = {} }
	local cap = { obj = { kind = "capture", near = "boss", count = 3, dist = { 0.05, 0.09 }, label = "Flag" }, slot = 0, kind = "capture", state = "wait", text = "x", progress = "", said = {} }
	table.insert(run.items, cap)
	local out = ObjectiveRun.step(run, view, sim_fn, 1.0)
	expect(cap.spots ~= nil and #cap.spots == 3 and cap.state == "active", "capture: 3 spots round the boss's capital, active")
	local ok_spots = true
	for _, s in cap.spots or {} do
		local d = math.sqrt(sim.range_d2(s.tile, sim.o_spawn_tile[boss]))
		if not map:is_contestable(s.tile) or d < 0.05 * map.W - 2 or d > 0.09 * map.W + 2 then
			ok_spots = false
		end
	end
	expect(ok_spots, "capture: the spots are land, at the asked distance")
	local pinged = false
	for _, e in out do
		pinged = pinged or e.ping ~= nil
	end
	expect(pinged, "capture: the camera is shown the first spot")
	for i, s in cap.spots do
		if i <= 2 then
			sim:set_owner(s.tile, me)
		end
	end
	ObjectiveRun.step(run, view, sim_fn, 2.0)
	expect(cap.progress == "2/3" and cap.state == "active", "capture: 2 of 3 taken (" .. cap.progress .. ")")
	sim:set_owner(cap.spots[1].tile, boss)
	sim:set_owner(cap.spots[3].tile, me)
	ObjectiveRun.step(run, view, sim_fn, 3.0)
	expect(cap.state == "done", "capture: a spot counts once held, even if lost after; all 3: done")
	expect(ObjectiveRun.main_ok(run), "capture done: the mission can be won")

	-- hold a zone round the player's capital
	local my_cap = sim.o_spawn_tile[me]
	local hold = {
		obj = { kind = "hold", x = (my_cap % map.W) / map.W, y = (my_cap // map.W) / map.H, r = 0.02, seconds = 3, share = 0.5 },
		slot = 0, kind = "hold", state = "wait", text = "x", progress = "", said = {},
	}
	run = { level = "test", items = { hold }, next_t = 0, logs = {} }
	ObjectiveRun.step(run, view, sim_fn, 10.0)
	local z = hold.zone
	expect(z ~= nil and #z.tiles > 10, "hold: a zone of land")
	for _, t in z.tiles do
		sim:set_owner(t, me)
	end
	ObjectiveRun.step(run, view, sim_fn, 11.0)
	ObjectiveRun.step(run, view, sim_fn, 12.5)
	expect(hold.state == "active" and hold.held >= 2.4 and hold.held < 3, "hold: the clock runs while held (" .. string.format("%.1f", hold.held) .. " s)")
	for i, t in z.tiles do
		if i % 3 ~= 0 then
			sim:set_owner(t, boss)
		end
	end
	ObjectiveRun.step(run, view, sim_fn, 20.0)
	expect(hold.state == "active" and hold.held < 3, "hold: lost the zone, the clock stops")
	for _, t in z.tiles do
		sim:set_owner(t, me)
	end
	ObjectiveRun.step(run, view, sim_fn, 21.0)
	ObjectiveRun.step(run, view, sim_fn, 22.0)
	expect(hold.state == "done", "hold: held long enough in all: done")
end

do
	-- destroy: the boss's depots inside his land, then taken
	local sim, me, rivals, map = new_match(11)
	local boss = rivals[1]
	-- the boss grows (a big disk of land round his capital, a test shortcut)
	for _, t in ObjectiveRun.disk(map, sim.o_spawn_tile[boss], 60) do
		if buffer.readi32(sim.owner, t * 4) == 0 then
			sim:set_owner(t, boss)
		end
	end
	expect(sim.o_tiles[boss] >= ObjectiveRun.DESTROY_MIN_TILES, "destroy: the boss has grown (" .. sim.o_tiles[boss] .. " tiles)")
	local view = ObjectiveRun.view_of_sim(sim, me, rivals)
	local item = { obj = { kind = "destroy", struct = "factory", count = 3, dist = { 0.012, 0.03 } }, slot = 0, kind = "destroy", state = "wait", text = "x", progress = "", said = {} }
	local run = { level = "test", items = { item }, next_t = 0, logs = {} }
	ObjectiveRun.step(run, view, function()
		return sim
	end, 30.0)
	expect(item.sids ~= nil and #item.sids == 3 and item.state == "active", "destroy: 3 depots built for the boss (" .. tostring(item.sids and #item.sids) .. ")")
	local inside = true
	for _, sid in item.sids or {} do
		local s = sim.structs[sid]
		inside = inside and s ~= nil and s.owner == boss and s.kind == Defs.S_FACTORY and buffer.readi32(sim.owner, s.tile * 4) == boss
	end
	expect(inside, "destroy: each is a Factory of the boss's, on his land")
	-- take two: their tiles to the player (they change hands), destroy the third
	for i, sid in item.sids or {} do
		local s = sim.structs[sid]
		if i <= 2 then
			sim:set_owner(s.tile, me)
		else
			sim:destroy_struct(s)
		end
	end
	ObjectiveRun.step(run, view, function()
		return sim
	end, 31.0)
	expect(item.state == "done", "destroy: taken or gone: done (" .. item.progress .. ")")
	-- the client's mirror shows a new structure a tick or two after the Sim builds it: not "gone" then
	do
		local simL, meL, rivalsL, mapL = new_match(13)
		local bossL = rivalsL[1]
		for _, t in ObjectiveRun.disk(mapL, simL.o_spawn_tile[bossL], 60) do
			if buffer.readi32(simL.owner, t * 4) == 0 then
				simL:set_owner(t, bossL)
			end
		end
		local real = ObjectiveRun.view_of_sim(simL, meL, rivalsL)
		local lag = true
		local viewL = table.clone(real)
		viewL.struct_owner = function(sid: number): number
			return if lag then -1 else real.struct_owner(sid)
		end
		local itemL = { obj = { kind = "destroy", struct = "factory", count = 3, dist = { 0.012, 0.03 } }, slot = 0, kind = "destroy", state = "wait", text = "x", progress = "", said = {} }
		local runL = { level = "test", items = { itemL }, next_t = 0, logs = {} }
		local fn = function()
			return simL
		end
		ObjectiveRun.step(runL, viewL, fn, 30.0)
		ObjectiveRun.step(runL, viewL, fn, 31.0)
		expect(itemL.state == "active", "destroy: depots the mirror has not shown yet are not taken (" .. itemL.state .. " " .. itemL.progress .. ")")
		lag = false
		ObjectiveRun.step(runL, viewL, fn, 32.0)
		expect(itemL.state == "active" and itemL.progress == "0/3", "destroy: shown: 0/3")
		simL:destroy_struct(simL.structs[itemL.sids[1]])
		ObjectiveRun.step(runL, viewL, fn, 33.0)
		expect(itemL.progress == "1/3", "destroy: seen, then gone: counts (" .. itemL.progress .. ")")
		-- never shown at all (a mirror that missed it): counted gone after DESTROY_SEEN_S
		local itemM = { obj = { kind = "destroy", struct = "factory", count = 1, dist = { 0.012, 0.03 } }, slot = 0, kind = "destroy", state = "wait", text = "x", progress = "", said = {} }
		local runM = { level = "test", items = { itemM }, next_t = 0, logs = {} }
		local viewM = table.clone(real)
		viewM.struct_owner = function(_sid: number): number
			return -1
		end
		ObjectiveRun.step(runM, viewM, fn, 40.0)
		expect(itemM.state == "active", "destroy: unseen, early: not taken")
		ObjectiveRun.step(runM, viewM, fn, 40.0 + ObjectiveRun.DESTROY_SEEN_S + 1)
		expect(itemM.state == "done", "destroy: unseen for long: gone")
	end
	-- a boss too small: nothing built yet, then given up
	local sim2, me2, rivals2 = new_match(12)
	local view2 = ObjectiveRun.view_of_sim(sim2, me2, rivals2)
	local item2 = { obj = { kind = "destroy", struct = "factory", count = 2 }, slot = 0, kind = "destroy", state = "wait", text = "x", progress = "", said = {} }
	local run2 = { level = "test", items = { item2 }, next_t = 0, logs = {} }
	ObjectiveRun.step(run2, view2, function()
		return sim2
	end, 5.0)
	expect(#item2.sids == 0 and item2.state == "wait", "destroy: a small boss gets no depots yet")
	ObjectiveRun.step(run2, view2, function()
		return sim2
	end, ObjectiveRun.DESTROY_GIVE_UP_S + 1)
	expect(item2.state == "done", "destroy: none could be built in time: nothing to take (not a mission that cannot be won)")
end

do
	-- protect: the ally (a commander named in the data) is allied, attacked by the boss, and its fall fails
	local sim, me, rivals = new_match(21, { "Map School" })
	local boss, ally = rivals[1], rivals[2]
	local view = ObjectiveRun.view_of_sim(sim, me, rivals)
	local item = {
		obj = { kind = "protect", ally = { name = "Map School" }, waves = { at = { 5 }, share = 0.3 } },
		slot = 0, kind = "protect", state = "wait", text = "x", progress = "", said = {},
		lines = nil,
	}
	local run = { level = "test", items = { item }, next_t = 0, logs = {} }
	ObjectiveRun.step(run, view, function()
		return sim
	end, 1.0)
	expect(item.ally == ally and item.state == "active", "protect: the ally found by its name")
	expect(sim:allied(me, ally), "protect: allied with the player")
	-- the boss reaches the ally (a test shortcut: they share a border) and the wave comes
	for i = 1, 300 do
		sim:step()
	end
	ObjectiveRun.step(run, view, function()
		return sim
	end, 6.0)
	expect(item.waves_fired == 1, "protect: the wave fired at its time")
	expect(ObjectiveRun.main_ok(run) and not ObjectiveRun.main_failed(run), "protect: standing: the mission can be won")
	-- a boss who cannot reach the ally: the wave comes from somebody who can (never the player)
	do
		local noboss = ObjectiveRun.view_of_sim(sim, me, { 0, ally })
		local ok, how, who = ObjectiveRun.wave_on(sim, noboss, ally, 0.3)
		expect(who ~= me and who ~= ally, "protect: a fallback wave never comes from the player or the ally")
		expect(not ok or (who ~= 0 and (how == "land" or how == "boat")), "protect: a fallback wave says who sent it (" .. tostring(ok) .. " " .. how .. " " .. who .. ")")
	end
	-- the ally falls
	for t = 0, sim.N - 1 do
		if buffer.readi32(sim.owner, t * 4) == ally then
			sim:set_owner(t, boss)
		end
	end
	sim:step()
	ObjectiveRun.step(run, view, function()
		return sim
	end, 7.0)
	expect(item.state == "failed" and ObjectiveRun.main_failed(run), "protect: the ally fell: the main has failed, the mission is lost")
	local _ = boss
end

do
	-- survive: waves at the player; done once past the last wave with the capital held
	local sim, me, rivals = new_match(31, { "Ember" })
	local view = ObjectiveRun.view_of_sim(sim, me, rivals)
	local item = { obj = { kind = "survive", waves = { 5, 8 }, share = 0.3, others = 0.2, settle = 4 }, slot = 0, kind = "survive", state = "wait", text = "x", progress = "", said = {} }
	local run = { level = "test", items = { item }, next_t = 0, logs = {} }
	for _ = 1, 260 do
		sim:step() -- (past the spawn shields)
	end
	local fx = false
	for t = 1, 14 do
		local out = ObjectiveRun.step(run, view, function()
			return sim
		end, t)
		for _, e in out do
			fx = fx or e.fx == "alarm"
		end
	end
	expect(item.waves_fired == 2 and fx, "survive: both waves fired, with the alarm")
	expect(item.state == "done", "survive: past the last wave, the capital held: done (" .. item.progress .. ")")
end

do
	-- the Eraser's pulse: a disk of the player's land goes blank, never near the capital
	local sim, me, rivals, map = new_match(41)
	local cap = sim.o_spawn_tile[me]
	for _, t in ObjectiveRun.disk(map, cap, 45) do
		if buffer.readi32(sim.owner, t * 4) == 0 then
			sim:set_owner(t, me)
		end
	end
	local view = ObjectiveRun.view_of_sim(sim, me, rivals)
	local before = sim.o_tiles[me]
	local site = ObjectiveRun.snap(map, 0.5, 0.15, false)
	local n, center = ObjectiveRun.pulse(sim, view, site, 12)
	expect(n > 50 and sim.o_tiles[me] == before - n, "pulse: " .. n .. " of the player's tiles went blank")
	expect(center >= 0 and math.sqrt(sim.range_d2(center, cap)) >= 12 + ObjectiveRun.CAPITAL_GAP, "pulse: its centre is far enough from the capital")
	expect(buffer.readi32(sim.owner, cap * 4) == me and sim.o_alive[me] == 1, "pulse: the capital stands, the player lives")
	local fallout = false
	for _, t in sim:disk_tiles(center, 12, true) do
		fallout = fallout or bit32.band(buffer.readu8(sim.flags, t), Defs.F_FALLOUT) ~= 0
	end
	expect(not fallout, "pulse: no fallout (blank land, not a nuke)")
	-- the charge item: a pulse when the clock runs out, then it charges again
	local item = { obj = { kind = "charge", x = 0.5, y = 0.15, r = 0.02, hold = 10, seconds = 5, again = 30, wipe = 0.02 }, slot = 0, kind = "charge", state = "wait", text = "x", progress = "", said = {} }
	local run = { level = "test", items = { item }, next_t = 0, logs = {} }
	ObjectiveRun.step(run, view, function()
		return sim
	end, 1.0)
	expect(item.state == "active" and item.fire_at == 6.0, "charge: active, fires at 6 s")
	ObjectiveRun.step(run, view, function()
		return sim
	end, 6.0)
	expect(item.pulses == 1 and item.fire_at == 36.0, "charge: pulsed once, charging again")
	for _, t in item.zone.tiles do
		sim:set_owner(t, me)
	end
	for t = 7, 18 do
		ObjectiveRun.step(run, view, function()
			return sim
		end, t)
	end
	expect(item.state == "done" and item.pulses == 1, "charge: the site held for its time: switched off, no more pulses")
end

do
	-- the bonus kinds and the stars
	local sim, me, rivals = new_match(51, { "Rook" })
	local view = ObjectiveRun.view_of_sim(sim, me, rivals)
	local function bonus(obj, slot)
		return { obj = obj, slot = slot, kind = obj.kind, state = "wait", text = "x", progress = "", said = {} }
	end
	local run = { level = "m03", items = {
		{ obj = { kind = "capture", targets = {} }, slot = 0, kind = "capture", state = "done", text = "x", progress = "", said = {} },
		bonus({ kind = "build", struct = "city", n = 1 }, 1),
		bonus({ kind = "par", minutes = 2 }, 2),
	}, next_t = 0, logs = {} }
	ObjectiveRun.step(run, view, function()
		return sim
	end, 10)
	expect(run.items[2].state == "active" and run.items[2].progress == "0/1", "build: counted (0/1)")
	expect(ObjectiveRun.stars_now(run, 10) == 2, "stars now: the win + the par")
	local site = sim:find_site(me, Defs.S_CITY, sim.o_spawn_tile[me], 6, 80)
	if site >= 0 then
		sim:add_struct(Defs.S_CITY, me, site)
	end
	ObjectiveRun.step(run, view, function()
		return sim
	end, 11)
	expect(run.items[2].state == "done", "build: a City built: done")
	expect(ObjectiveRun.stars_now(run, 11) == 3, "stars now: three")
	ObjectiveRun.step(run, view, function()
		return sim
	end, 121)
	expect(run.items[3].state == "failed" and ObjectiveRun.stars_now(run, 121) == 2, "par: past its minutes: failed, two stars")
	local done = ObjectiveRun.bonus_done(run, 121)
	expect(done[1] == true and done[2] == false, "bonus_done: the flags a claim carries")

	local run2 = { level = "m04", items = {
		bonus({ kind = "no_build", struct = "silo" }, 1),
		bonus({ kind = "ally_with", rival = 2 }, 2),
	}, next_t = 0, logs = {} }
	ObjectiveRun.step(run2, view, function()
		return sim
	end, 1)
	expect(run2.items[1].state == "active" and ObjectiveRun.bonus_done(run2, 1)[1] == true, "no_build: no silo yet: it counts")
	sim:form_alliance(me, rivals[2])
	ObjectiveRun.step(run2, view, function()
		return sim
	end, 2)
	expect(run2.items[2].state == "done", "ally_with: allied with rival 2 (Rook): done")
	local site2 = sim:find_site(me, Defs.S_SILO, sim.o_spawn_tile[me], 8, 120)
	if site2 >= 0 then
		sim:add_struct(Defs.S_SILO, me, site2)
	end
	ObjectiveRun.step(run2, view, function()
		return sim
	end, 3)
	expect(site2 < 0 or run2.items[1].state == "failed", "no_build: a silo built: lost")

	-- conquer: nations ended by the player
	local run3 = { level = "m09", items = { bonus({ kind = "conquer", n = 1 }, 1) }, next_t = 0, logs = {} }
	ObjectiveRun.step(run3, view, function()
		return sim
	end, 1)
	expect(run3.items[1].progress == "0/1", "conquer: 0/1")
	local boss = rivals[1]
	for t = 0, sim.N - 1 do
		if buffer.readi32(sim.owner, t * 4) == boss then
			sim:set_owner(t, me)
		end
	end
	sim.o_killer[boss] = me
	sim:step()
	ObjectiveRun.step(run3, view, function()
		return sim
	end, 2)
	expect(run3.items[1].state == "done", "conquer: the boss ended by the player: done")

	-- boss capital: main counts when the boss is out by anyone's hand; a bonus only by the player's
	local m = { obj = { kind = "boss_capital" }, slot = 0, kind = "boss_capital", state = "wait", text = "x", progress = "", said = {} }
	local b = { obj = { kind = "boss_capital" }, slot = 1, kind = "boss_capital", state = "wait", text = "x", progress = "", said = {} }
	local run4 = { level = "m10", items = { m, b }, next_t = 0, logs = {} }
	sim.o_killer[boss] = rivals[2]
	sim:set_owner(sim.o_spawn_tile[boss], rivals[2])
	ObjectiveRun.step(run4, view, function()
		return sim
	end, 1)
	expect(m.state == "done" and b.state == "failed", "boss capital: out by another's hand: main done, bonus lost")
end

-- =============================================================================================
print("6. Every mission on the runner (a made-up run: each starts, nothing errors)")
do
	for _, level in Campaign.LEVELS do
		local run = ObjectiveRun.new(level.id)
		expect(#run.items == 3 and run.items[1].slot == 0, level.id .. ": a main and two bonus items")
		local sim, me, rivals = new_match(60 + level.number, { "Map School", "Council" })
		local view = ObjectiveRun.view_of_sim(sim, me, rivals)
		local ok, err = pcall(function()
			for t = 1, 40, 2 do
				ObjectiveRun.step(run, view, function()
					return sim
				end, t)
			end
		end)
		expect(ok, level.id .. ": steps without an error " .. (if ok then "" else tostring(err)))
		local lines = ObjectiveRun.describe(run, 40)
		expect(#lines >= 4, level.id .. ": describes itself")
		local _ = lines
	end
end

-- =============================================================================================
print("7. The server: a claim's stars capped by its bonus flags, the record's missions, the hook")
do
	local Progress = require("../src/server/Progress")
	Progress.reset()
	local data = {}
	local store = {}
	-- lihfolk-ignore: datastore-no-pcall (the fake store's own method, not a call to a DataStore)
	function store:GetAsync(key)
		return data[key]
	end
	-- lihfolk-ignore: datastore-no-pcall (the fake store's own method, not a call to a DataStore)
	function store:UpdateAsync(key, fn)
		local v = fn(data[key])
		if v ~= nil then
			data[key] = { stamps = table.clone(v.stamps), campaign = table.clone(v.campaign), paid = table.clone(v.paid) }
		end
		return v
	end
	local told = 0
	Progress.configure({
		datastore = store,
		send = function() end,
		add_stars = function(_, n)
			return true, n
		end,
		log = function() end,
		warn = function() end,
		on_campaign = function()
			told += 1
		end,
	})
	local p = { UserId = 77, Name = "p" }
	expect(Progress.campaign(p) == nil, "no record read yet: no campaign")
	Progress.load(p)
	expect(told == 1, "the record read: on_campaign told")
	expect(next(Progress.campaign(p) or { x = 1 }) == nil, "a new record has no missions")
	local b1 = Ops.get("m01").bonus
	expect(b1[2].kind == "par", "m01's second bonus is its par time")
	local slow = (tonumber(b1[2].minutes) or 9) + 5
	local fast = (tonumber(b1[2].minutes) or 9) - 2
	expect(
		Progress.mission(p, { level = "m01", won = true, stars = 3, minutes = slow, bonus = { true, false } }, 10) == 2,
		"3 stars claimed with one bonus: 2 kept"
	)
	expect(told == 2, "a first win: on_campaign told")
	expect(
		Progress.mission(p, { level = "m01", won = true, stars = 3, minutes = slow, bonus = { true, true } }, 10) == 2,
		"a par bonus claimed past its minutes does not count"
	)
	expect(
		Progress.mission(p, { level = "m01", won = true, stars = 3, minutes = fast, bonus = { true, true } }, 10) == 3,
		"both bonuses, the par within its minutes: 3"
	)
	expect(told == 2, "a better result of a mission won before: not told again")
	expect((Progress.campaign(p) or {}).m01 == 3, "the record holds it")
	expect(
		Progress.mission(p, { level = "m02", won = true, stars = 2, minutes = 99, bonus = { false, false } }, 10) == 1,
		"no bonus flags: one star, whatever the claim says"
	)
	Progress.mission(p, { level = "m03", won = true, stars = 1, minutes = 99, bonus = { false, false } }, 10)
	local fort = Arsenal.item("fortress")
	local bits = Arsenal.campaign_bits(Progress.campaign(p))
	expect(fort ~= nil and bit32.band(bits, fort.bit) == fort.bit, "m03 won: the record's bits carry the Fortress (ServerMain.unlocks_of)")
	expect(bit32.band(Ops.campaign_bits(Progress.campaign(p)), fort and fort.bit or 0) ~= 0, "and CampaignOps' too")
	Progress.reset()
end

print(if fails == 0 then "campaign_ops: all passed" else string.format("campaign_ops: %d FAILED", fails))
if fails > 0 then
	error("campaign_ops failed")
end
