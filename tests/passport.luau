--!nocheck
-- The Country Passport (this fork): the album's data and milestones (shared/Data/Passport, generated
-- by tools/data/make_passport.py), the countries a match's result names (shared/Data/Stars: the
-- Tracker's `codes` and `conquered`) and what a client's solo report may claim (Stars.sanitize).
-- Run: .bin/lune run tests/passport.luau
require("./prelude")
local F = require("./simsys_fixture")
local Defs, Ev = F.Defs, F.Ev
local expect = F.expect
local Passport = require("../src/shared/Data/Passport")
local Stars = require("../src/shared/Data/Stars")
local Flags = require("../src/shared/Assets/Flags")
local MapList = require("../src/shared/Data/MapList")
local WorldMap = require("../src/shared/Core/WorldMap")
local Sim = require("../src/shared/Core/Sim")

--- { [CODE] = true } of a list of codes
local function set_of(codes)
	local s = {}
	for _, c in codes do
		s[c] = true
	end
	return s
end

--- the first `n` countries of the album, as a set
local function first_n(n)
	local s = {}
	for i = 1, n do
		s[Passport.COUNTRIES[i].code] = true
	end
	return s
end

local function keys_of(rewards)
	local out = {}
	for _, r in rewards do
		table.insert(out, r.key)
	end
	return table.concat(out, ",")
end

-- =============================================================================================
print("the album's countries")
do
	local has_flag = {}
	for _, f in Flags.flags do
		has_flag[f.code] = true
	end
	local seen, shape, unique, flagged, named = {}, true, true, true, true
	for _, c in Passport.COUNTRIES do
		if type(c.code) ~= "string" or string.match(c.code, "^%u%u$") == nil then
			shape = false
		end
		if seen[c.code] then
			unique = false
		end
		seen[c.code] = true
		if not has_flag[string.lower(c.code)] then
			flagged = false
			print("     no flag: " .. tostring(c.code))
		end
		if type(c.name) ~= "string" or c.name == "" or #c.name > 24 then
			named = false
			print("     bad name: " .. tostring(c.code))
		end
	end
	expect(shape, "every code is two upper-case letters")
	expect(unique, "no code twice")
	expect(flagged, "every country has a flag in Assets/Flags")
	expect(named, "every country has a short name")
	expect(Passport.TOTAL == #Passport.COUNTRIES and Passport.TOTAL >= 100, "TOTAL counts them: " .. Passport.TOTAL)

	-- the continents: every country on exactly one page
	local on, once, right = {}, true, true
	local sum = 0
	for _, k in Passport.CONTINENTS do
		sum += #k.codes
		for _, code in k.codes do
			if on[code] ~= nil then
				once = false
			end
			on[code] = k.id
			local c = Passport.get(code)
			if c == nil or c.continent ~= k.id then
				right = false
			end
		end
		if Passport.continent(k.id) ~= k or #k.codes == 0 or k.name == "" then
			right = false
		end
	end
	local all_on = true
	for _, c in Passport.COUNTRIES do
		if on[c.code] ~= c.continent then
			all_on = false
		end
	end
	expect(once and sum == Passport.TOTAL, "the continents hold every country once")
	expect(right and all_on, "and each country is on its own continent's page")
	expect(#Passport.CONTINENTS == 6, "six continents")

	expect(Passport.get("FR") ~= nil and Passport.get("FR").name == "France", "get")
	expect(Passport.get("fr") == nil and Passport.get("ZZ") == nil and Passport.get(nil) == nil, "get: upper-case only")
	expect(Passport.valid("FR") and Passport.valid("US"), "valid")
	expect(
		not Passport.valid("fr")
			and not Passport.valid("AQ")
			and not Passport.valid("")
			and not Passport.valid(12)
			and not Passport.valid(nil)
			and not Passport.valid({}),
		"not valid: lower case, Antarctica, junk"
	)
end

-- =============================================================================================
print("the maps' nations")
do
	local ids = {}
	for _, m in MapList.maps do
		ids[m.id] = m
	end
	-- the album's `maps` are real maps
	local real = true
	for _, c in Passport.COUNTRIES do
		if #c.maps == 0 then
			real = false
		end
		for _, id in c.maps do
			if ids[id] == nil then
				real = false
			end
		end
	end
	expect(real, "every country names the maps it is conquered on")

	-- every nation of every map stamps a country of the album, or is no country at all; and every
	-- country can be conquered on the maps it names. (The map data modules are read as plain tables:
	-- building ten WorldMaps would take a minute.)
	local resolved, no_dup, found = true, true, {}
	for _, m in MapList.maps do
		local path = if m.replicated then "../src/shared/Data/Maps/" else "../src/server/MapData/"
		local data = require(path .. m.module)
		local names = {}
		expect(#data.nations == m.nations, m.name .. ": " .. #data.nations .. " nations")
		for _, nd in data.nations do
			if names[nd.name] then
				no_dup = false
				print("     twice on " .. m.id .. ": " .. nd.name)
			end
			names[nd.name] = true
			local code = Passport.code_of_flag(nd.flag)
			if code == nil then
				if nd.flag ~= "aq" and nd.flag ~= "" then
					resolved = false
					print("     no country for " .. m.id .. " / " .. nd.name .. " [" .. tostring(nd.flag) .. "]")
				end
			else
				found[code] = found[code] or {}
				found[code][m.id] = true
			end
		end
		local by_name = Passport.nation_codes(data.nations)
		local n = 0
		for name, code in by_name do
			n += 1
			if not names[name] or not Passport.valid(code) then
				resolved = false
			end
		end
		expect(n > 0, m.name .. ": nation_codes names " .. n)
	end
	expect(resolved, "every nation's flag is a country's (or Antarctica's)")
	expect(no_dup, "no map has a nation name twice (the Tracker finds a nation by its name)")
	local same = true
	for _, c in Passport.COUNTRIES do
		local f = found[c.code] or {}
		local n = 0
		for _ in f do
			n += 1
		end
		if n ~= #c.maps then
			same = false
		end
		for _, id in c.maps do
			if not f[id] then
				same = false
			end
		end
	end
	expect(same, "a country's maps are the maps that have it")

	expect(Passport.code_of_flag("fr") == "FR", "a flag is its country's code in lower case")
	expect(Passport.code_of_flag("california") == "US", "California stamps the United States")
	expect(
		Passport.code_of_flag("aq") == nil
			and Passport.code_of_flag("") == nil
			and Passport.code_of_flag("zz") == nil
			and Passport.code_of_flag(nil) == nil
			and Passport.code_of_flag(7) == nil,
		"no stamp for Antarctica, a blank flag or junk"
	)
	local nc = Passport.nation_codes({
		{ name = "Texas", flag = "us" },
		{ name = "France", flag = "fr" },
		{ name = "Ice", flag = "aq" },
		{ name = "Blank", flag = "" },
		{ flag = "de" },
		"junk",
	})
	expect(nc.Texas == "US" and nc.France == "FR" and nc.Ice == nil and nc.Blank == nil, "nation_codes")
	expect(next(Passport.nation_codes(nil)) == nil and next(Passport.nation_codes("x")) == nil, "nation_codes of junk")
end

-- =============================================================================================
print("counting stamps")
do
	expect(Passport.count({}) == 0 and Passport.count(nil) == 0 and Passport.count("x") == 0, "none")
	expect(Passport.count({ FR = true, DE = true }) == 2, "two")
	expect(Passport.count({ FR = true, ZZ = true, fr = true, AQ = true, [1] = "FR" }) == 1, "unknown codes don't count")
	expect(Passport.count({ FR = true, DE = false }) == 1, "a false entry is no stamp")
	expect(Passport.count(first_n(Passport.TOTAL)) == Passport.TOTAL, "all of them")
	local have, total = Passport.continent_progress({ FR = true, DE = true, JP = true }, "europe")
	expect(have == 2 and total == #Passport.continent("europe").codes, "continent progress: 2 of Europe")
	local h0, t0 = Passport.continent_progress({ FR = true }, "atlantis")
	expect(h0 == 0 and t0 == 0, "an unknown continent: 0 of 0")
	local h1, t1 = Passport.continent_progress(nil, "asia")
	expect(h1 == 0 and t1 == #Passport.continent("asia").codes, "no set: none of it")
end

-- =============================================================================================
print("milestones")
do
	local seen, ok, total = {}, true, 0
	for _, m in Passport.MILESTONES do
		if seen[m.key] or m.stars <= 0 or m.stars % 50 ~= 0 or m.label == "" or #m.label > 28 or m.need < 1 then
			ok = false
			print("     bad milestone " .. tostring(m.key))
		end
		seen[m.key] = true
		total += m.stars
	end
	expect(ok, "unique keys, a label and whole Stars each")
	expect(seen.first and seen.count_10 and seen.all, "first, every 10, all")
	local per = true
	for _, k in Passport.CONTINENTS do
		local m = nil
		for _, row in Passport.MILESTONES do
			if row.key == "continent_" .. k.id then
				m = row
			end
		end
		if m == nil or m.need ~= #k.codes or m.continent ~= k.id then
			per = false
		end
	end
	expect(per, "one for each continent, needing all of it")
	local tens = 0
	for _, m in Passport.MILESTONES do
		if m.kind == "count" then
			tens += 1
			if m.need % 10 ~= 0 or m.need >= Passport.TOTAL + 10 or m.key ~= "count_" .. m.need then
				per = false
			end
		end
	end
	expect(per and tens == Passport.TOTAL // 10, "every 10 countries: " .. tens)
	-- sized against a match (about 1,000 Stars): the whole album is worth tens of matches, not hundreds
	expect(total >= 10000 and total <= 40000, "the album pays " .. total .. " Stars in all")
	expect(Passport.MILESTONES[#Passport.MILESTONES].need == Passport.TOTAL, "the last is every country")

	expect(next(Passport.reached({})) == nil and next(Passport.reached(nil)) == nil, "nothing reached with no stamps")
	local r1 = Passport.reached({ FR = true })
	expect(r1.first and not r1.count_10, "one stamp: the first")
	local r10 = Passport.reached(first_n(10))
	expect(r10.first and r10.count_10 and not r10.count_20, "ten stamps")
	local everything = Passport.reached(first_n(Passport.TOTAL))
	local n = 0
	for _ in everything do
		n += 1
	end
	expect(n == #Passport.MILESTONES, "every stamp: every milestone")

	local nx = Passport.next_milestone({})
	expect(nx ~= nil and nx.key == "first", "next: the first country")
	local nx2 = Passport.next_milestone({ FR = true })
	expect(nx2 ~= nil and nx2.key == "count_10", "then 10 countries")
	expect(Passport.next_milestone(first_n(Passport.TOTAL)) == nil, "nothing left at the end")
	local have, need = Passport.milestone_progress({ FR = true, DE = true }, nx2)
	expect(have == 2 and need == 10, "2 of 10")
	local eu = nil
	for _, m in Passport.MILESTONES do
		if m.key == "continent_europe" then
			eu = m
		end
	end
	local he, ne = Passport.milestone_progress({ FR = true, DE = true, JP = true }, eu)
	expect(he == 2 and ne == eu.need, "a continent's milestone counts its own countries")
end

-- =============================================================================================
print("rewards")
do
	expect(#Passport.rewards({}, {}) == 0 and #Passport.rewards(nil, nil) == 0, "no stamps: nothing")
	local first = Passport.rewards({}, { FR = true })
	expect(#first == 1 and first[1].key == "first" and first[1].stars == 100, "the first stamp: 100 Stars")
	expect(first[1].label == "First country", "with a label to show")
	expect(#Passport.rewards({ FR = true }, { FR = true }) == 0, "the same stamps again: nothing twice")
	expect(#Passport.rewards({ FR = true }, { FR = true, DE = true }) == 0, "the second stamp: nothing yet")
	expect(#Passport.rewards({ FR = true, DE = true }, { FR = true }) == 0, "fewer stamps: nothing")

	local nine, ten = first_n(9), first_n(10)
	expect(keys_of(Passport.rewards(nine, ten)) == "count_10", "the tenth stamp: 10 countries")
	expect(#Passport.rewards(ten, first_n(11)) == 0, "the eleventh: nothing")
	-- several at once (a long match): each once, in the album's order
	expect(keys_of(Passport.rewards({}, first_n(21))) == "first,count_10,count_20", "21 stamps in one match")

	-- a continent finished
	local oc = Passport.continent("oceania")
	local before = set_of(oc.codes)
	before[oc.codes[#oc.codes]] = nil
	local after = set_of(oc.codes)
	local got = Passport.rewards(before, after)
	local hit = nil
	for _, r in got do
		if r.key == "continent_oceania" then
			hit = r
		end
	end
	expect(hit ~= nil and hit.label == "Oceania complete" and hit.stars >= 500, "the last of Oceania: Oceania complete")
	expect(#Passport.rewards(after, after) == 0, "and not again")
	local eu = set_of(Passport.continent("europe").codes)
	local eu_before = table.clone(eu)
	eu_before.FR = nil
	local eu_keys = keys_of(Passport.rewards(eu_before, eu))
	expect(string.find(eu_keys, "continent_europe", 1, true) ~= nil, "the last of Europe: " .. eu_keys)
	expect(string.find(eu_keys, "continent_asia", 1, true) == nil, "not another continent's")

	-- the last country of all
	local all = first_n(Passport.TOTAL)
	local but_one = table.clone(all)
	local last = Passport.COUNTRIES[Passport.TOTAL]
	but_one[last.code] = nil
	local fin = Passport.rewards(but_one, all)
	local keys = keys_of(fin)
	expect(fin[#fin].key == "all" and fin[#fin].stars == 10000, "the last country: Every country, 10,000 Stars")
	expect(
		string.find(keys, "continent_" .. last.continent, 1, true) ~= nil,
		"and its continent with it: " .. keys
	)
	expect(#Passport.rewards(all, all) == 0, "a full album pays nothing more")

	-- paid as the server does (server/Progress): stamp by stamp, each key once, the album's total
	local paid, sum, twice = {}, 0, false
	local have = {}
	for _, c in Passport.COUNTRIES do
		local was = table.clone(have)
		have[c.code] = true
		for _, r in Passport.rewards(was, have) do
			if paid[r.key] then
				twice = true
			end
			paid[r.key] = true
			sum += r.stars
		end
	end
	local whole = 0
	for _, m in Passport.MILESTONES do
		whole += m.stars
	end
	expect(not twice and sum == whole, "stamp by stamp: every milestone once, " .. sum .. " Stars")

	-- junk never errors and never pays
	expect(#Passport.rewards("x", 7) == 0 and #Passport.rewards({}, { ZZ = true, fr = true }) == 0, "junk sets: nothing")
end

-- =============================================================================================
print("the tracker names the countries conquered")
do
	-- a bare Sim on the World map: the owners are named after rows of its manifest
	local sim = F.new_sim(1)
	local H = F.owner(sim, "Human", Defs.KIND_HUMAN, 0, 10000)
	local france = F.owner(sim, "France", Defs.KIND_NATION, 0, 10000)
	local texas = F.owner(sim, "Texas", Defs.KIND_NATION, 0, 10000)
	local alaska = F.owner(sim, "Alaska", Defs.KIND_NATION, 0, 10000)
	local california = F.owner(sim, "California", Defs.KIND_NATION, 0, 10000)
	local ice = F.owner(sim, "Antarctica", Defs.KIND_NATION, 0, 10000)
	local japan = F.owner(sim, "Japan", Defs.KIND_NATION, 0, 10000)
	local germany = F.owner(sim, "Germany", Defs.KIND_NATION, 0, 10000)
	local made_up = F.owner(sim, "Atlantis", Defs.KIND_NATION, 0, 10000)
	local tribe = F.owner(sim, "Spain", Defs.KIND_TRIBE, 0, 10000)
	local rival = F.owner(sim, "Italy", Defs.KIND_HUMAN, 0, 10000)
	local bot = F.owner(sim, "Egypt", Defs.KIND_HUMAN, 0, 10000)
	sim.o_bot[bot] = 1
	F.claim(sim, H, 690, 100, 6)
	sim.winner = 0
	local tr = Stars.Tracker.new(sim)
	tr:watch(H)
	tr:watch(rival)
	local told = {}
	tr.conquered:Connect(function(owner, code)
		table.insert(told, owner .. ":" .. code)
	end)
	tr:step({})
	expect(#tr:result(H).codes == 0, "nothing conquered: no countries")

	tr:step({ { Ev.OWNER_OUT, france, H } })
	local r = tr:result(H)
	expect(r.kills == 1 and #r.codes == 1 and r.codes[1] == "FR", "France conquered: FR")
	expect(#told == 1 and told[1] == H .. ":FR", "conquered fires (owner, code) at once")

	-- the provinces of one country: one stamp
	tr:step({ { Ev.OWNER_OUT, texas, H }, { Ev.OWNER_OUT, alaska, H }, { Ev.OWNER_OUT, california, H } })
	r = tr:result(H)
	expect(r.kills == 4 and table.concat(r.codes, ",") == "FR,US", "Texas, Alaska and California: US once")
	expect(#told == 2 and told[2] == H .. ":US", "and told once")

	-- not a country, not a nation
	tr:step({
		{ Ev.OWNER_OUT, ice, H },
		{ Ev.OWNER_OUT, made_up, H },
		{ Ev.OWNER_OUT, tribe, H },
		{ Ev.OWNER_OUT, bot, H },
	})
	r = tr:result(H)
	expect(table.concat(r.codes, ",") == "FR,US" and #told == 2, "Antarctica, an unknown nation, a tribe, a bot player: no stamp")
	expect(#r.codes <= r.kills, "never more countries than conquests")

	-- somebody else's conquest is theirs
	tr:step({ { Ev.OWNER_OUT, japan, rival } })
	expect(table.concat(tr:result(H).codes, ",") == "FR,US", "another player's conquest is not mine")
	expect(tr:result(rival).codes[1] == "JP" and told[3] == rival .. ":JP", "it is theirs")
	-- nobody's (it fell to a nation nobody watches)
	tr:step({ { Ev.OWNER_OUT, germany, france } })
	expect(#told == 3, "a nation's own conquest fires nothing")

	-- a result is a copy: the caller may keep it
	local kept = tr:result(H).codes
	table.insert(kept, "ZZ")
	expect(#tr:result(H).codes == 2, "result().codes is a copy")

	-- a human player conquered: a conquest, never a stamp
	sim.o_alive[rival] = 0
	tr:step({ { Ev.OWNER_OUT, rival, H } })
	r = tr:result(H)
	expect(r.kills == 8 and #r.codes == 2, "a player conquered counts as a conquest, not a country")

	-- a takeover: the new life's list starts empty, and a country already told is not told again
	local spare = F.owner(sim, "Mexico", Defs.KIND_NATION, 0, 10000)
	local brazil = F.owner(sim, "Brazil", Defs.KIND_NATION, 0, 10000)
	local usa = F.owner(sim, "United States", Defs.KIND_NATION, 0, 10000)
	sim.o_alive[H] = 0
	tr:step({ { Ev.OWNER_OUT, H, spare } })
	expect(table.concat(tr:result(H).codes, ",") == "FR,US", "fallen: its countries stay in its result")
	tr:adopt(H, spare)
	sim.o_kind[spare] = Defs.KIND_HUMAN
	sim.o_name[spare] = "Human"
	tr:step({})
	expect(#tr:result(spare).codes == 0 and tr:result(spare).kills == 0, "a takeover starts with no countries")
	tr:step({ { Ev.OWNER_OUT, usa, spare }, { Ev.OWNER_OUT, brazil, spare } })
	local r2 = tr:result(spare)
	expect(table.concat(r2.codes, ",") == "US,BR", "the new life's conquests are its own")
	expect(#told == 4 and told[4] == spare .. ":BR", "told of Brazil, not of the United States again")
	-- the nation that was taken over is a player now: conquering it stamps nothing
	local taker = F.owner(sim, "Taker", Defs.KIND_HUMAN, 0, 10000)
	tr:watch(taker)
	tr:step({ { Ev.OWNER_OUT, spare, taker } })
	expect(#tr:result(taker).codes == 0 and tr:result(taker).kills == 1, "a taken-over nation is a player: no stamp")

	expect(#tr:result(999).codes == 0, "an owner never watched: no countries")
end

do
	-- a real Sim: the nations it made from its map's manifest (Pangaea, a cut of the World map),
	-- eliminated the way a match does it
	local map = WorldMap.get("pangaea")
	local sim = Sim.new(map, { seed = 3, difficulty = 1, tribes = 12, max_humans = 1 })
	local me = sim:add_human("k", "Tester")
	local by_name = Passport.nation_codes(map.nations)
	local picked, plain_tribe = {}, 0
	local want, want_set = {}, {}
	for id = 1, sim.owner_total do
		if sim.o_kind[id] == Defs.KIND_NATION and by_name[sim.o_name[id]] ~= nil and #picked < 6 then
			table.insert(picked, id)
			local code = by_name[sim.o_name[id]]
			if not want_set[code] then
				want_set[code] = true
				table.insert(want, code)
			end
		elseif sim.o_kind[id] == Defs.KIND_TRIBE and plain_tribe == 0 then
			plain_tribe = id
		end
	end
	expect(#picked == 6 and plain_tribe > 0, "the Sim made nations of the manifest and tribes")
	local tr = Stars.Tracker.new(sim)
	tr:watch(me)
	local fired = {}
	tr.conquered:Connect(function(owner, code)
		if owner == me then
			table.insert(fired, code)
		end
	end)
	sim.phase = Defs.PHASE_PLAYING
	sim.o_spawned[me] = 1
	tr:step({})
	for _, id in picked do
		sim:_eliminate(id, me)
	end
	sim:_eliminate(plain_tribe, me)
	tr:step(sim.d_ev)
	local r = tr:result(me)
	expect(r.spawned and r.kills == 6, "six nations conquered")
	expect(table.concat(r.codes, ",") == table.concat(want, ","), "their countries, in order: " .. table.concat(r.codes, ","))
	expect(table.concat(fired, ",") == table.concat(want, ","), "conquered fired for each")
	local valid = true
	for _, c in r.codes do
		if not Passport.valid(c) then
			valid = false
		end
	end
	expect(valid and #r.codes >= 1, "every one a country of the album")
	-- the result survives the report's cleaning as it is
	local clean = Stars.sanitize(r, 600)
	expect(table.concat(clean.codes, ",") == table.concat(r.codes, ","), "sanitize keeps a real result's countries")

	-- Humans vs Nations plays a shuffled part of the manifest: ids no longer follow its rows, the
	-- names still find them
	local hvn = Sim.new(map, { seed = 9, difficulty = 1, tribes = 0, max_humans = 1, nation_limit = 5 })
	local t2 = Stars.Tracker.new(hvn)
	local ok, n = true, 0
	for id = 1, hvn.owner_total do
		if hvn.o_kind[id] == Defs.KIND_NATION then
			n += 1
			if t2:_code_of(id) ~= by_name[hvn.o_name[id]] then
				ok = false
			end
		end
	end
	expect(n == 5 and ok, "a shuffled nation list: each nation still finds its own country")
end

do
	-- a map whose nations have no flag (Onion: our own design): conquests, no stamps
	local sim = Sim.new(WorldMap.get("onion"), { seed = 2, difficulty = 1, tribes = 4, max_humans = 1 })
	local me = sim:add_human("k", "Tester")
	local tr = Stars.Tracker.new(sim)
	tr:watch(me)
	sim.phase = Defs.PHASE_PLAYING
	sim.o_spawned[me] = 1
	tr:step({})
	local n = 0
	for id = 1, sim.owner_total do
		if sim.o_kind[id] == Defs.KIND_NATION then
			sim:_eliminate(id, me)
			n += 1
		end
	end
	tr:step(sim.d_ev)
	local r = tr:result(me)
	expect(n > 0 and r.kills == n and #r.codes == 0, "nations without a flag: conquests, no countries")
end

-- =============================================================================================
print("a client's report of countries is made safe")
do
	local base = { spawned = true, won = false, minutes = 10, shares = 2, kills = 3, place = 2, field = 50 }
	local function clean(codes, kills)
		local rep = table.clone(base)
		rep.codes = codes
		if kills ~= nil then
			rep.kills = kills
		end
		return Stars.sanitize(rep, 600)
	end
	expect(table.concat(clean({ "FR", "DE" }).codes, ",") == "FR,DE", "a good list passes")
	expect(table.concat(clean({ "FR", "USA" }).codes, ",") == "FR,USA", "two or three upper-case letters")
	expect(#clean(nil).codes == 0, "no list: an empty one")
	expect(#clean("FR").codes == 0 and #clean(7).codes == 0 and #clean(true).codes == 0, "not a list: empty")
	expect(table.concat(clean({ "FR", "FR", "DE", "FR" }).codes, ",") == "FR,DE", "each once")
	expect(
		table.concat(clean({ "fr", "F", "FRAN", "F1", "", " FR", "FR ", "DE" }).codes, ",") == "DE",
		"lower case, too short, too long, digits, blanks: dropped"
	)
	expect(
		table.concat(clean({ 7, true, {}, "FR", function() end }).codes, ",") == "FR",
		"numbers, tables and functions: dropped"
	)
	expect(#clean({ string.rep("A", 100000), "FR" }).codes == 1, "a huge string is dropped")
	expect(table.concat(clean({ "FR", "DE", "IT", "ES", "PT" }).codes, ",") == "FR,DE,IT", "never more than the conquests")
	expect(#clean({ "FR", "DE" }, 0).codes == 0, "no conquests: no countries")
	expect(#clean({ "FR", "DE" }, -5).codes == 0 and #clean({ "FR" }, 0 / 0).codes == 0, "junk conquests: none")
	expect(#clean({ FR = true, DE = true }).codes == 0, "a set is not a list")
	expect(table.concat(clean({ [1] = "FR", [3] = "DE" }).codes, ",") == "FR", "a list with a hole stops at the hole")

	-- a flood: bounded by MAX_KILLS however long the list and however many conquests are claimed
	local many = {}
	for a = 0, 25 do
		for b = 0, 25 do
			table.insert(many, string.char(65 + a, 65 + b))
		end
	end
	local flood = clean(many, 1e9)
	expect(flood.kills <= Stars.MAX_KILLS and #flood.codes <= flood.kills, "a flood of 676 codes: at most MAX_KILLS")
	expect(#flood.codes <= Stars.MAX_KILLS, "(" .. #flood.codes .. " kept)")
	local same = {}
	for i = 1, 5000 do
		same[i] = "FR"
	end
	expect(#clean(same, 99).codes == 1, "5,000 copies of one code: one")
	-- a table that answers every index (a metatable) is read at most MAX_KILLS times and never called
	local reads = 0
	local trap = setmetatable({}, {
		__index = function()
			reads += 1
			return "FR"
		end,
		__len = function()
			reads += 1
			return 1e9
		end,
	})
	local tc = clean(trap, 99)
	expect(#tc.codes == 0 and reads == 0, "a table with a metatable is read raw")
	-- the payout never reads the countries
	local with = Stars.payout(clean({ "FR", "DE", "IT" }), "public", false)
	local without = Stars.payout(clean(nil), "public", false)
	expect(with.total == without.total and with.total > 0, "the countries change no payout")
	expect(#Stars.sanitize(nil, 600).codes == 0, "no report: no countries")
	-- what the server stamps from a cleaned list: real countries only (server/Progress asks valid())
	local stamped = {}
	for _, c in clean({ "FR", "ZZ", "AQ", "USA", "DE" }, 9).codes do
		if Passport.valid(c) then
			table.insert(stamped, c)
		end
	end
	expect(table.concat(stamped, ",") == "FR,DE", "and only the album's countries are valid stamps")
end

F.finish("passport")
