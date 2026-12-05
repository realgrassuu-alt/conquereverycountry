--!nocheck
-- Daily challenges and the login streak (this fork, 2026-12-04): shared/Data/Daily (the pick by date, the
-- counting, the caps, the streak), server/Progress (merged writes, paid once), Data/Stars' tracker
-- (buildings and nukes), server/Rewards (the mode reaches Progress). Run: .bin/lune run tests/daily.luau
local F = require("./simsys_fixture")
local Defs, Ev = F.Defs, F.Ev
local Daily = require("../src/shared/Data/Daily")
local Stars = require("../src/shared/Data/Stars")
local Progress = require("../src/server/Progress")
local Rewards = require("../src/server/Rewards")
local Campaign = require("../src/shared/Data/Campaign")
local Passport = require("../src/shared/Data/Passport")

local fails = 0
local function expect(cond: any, what: string)
	if cond then
		print("  ok   " .. what)
	else
		fails += 1
		print("FAIL " .. what)
	end
end

local DAY = Daily.day(1796342400) -- 2026-12-04 00:00 UTC
local function result(t: any): any
	local r = { spawned = true, left = false, won = false, minutes = 10, shares = 0, kills = 0, place = 5, field = 10, codes = {} }
	for k, v in t or {} do
		r[k] = v
	end
	return r
end
--- The slot of day `day` whose challenge is of `kind` (nil: none that day).
local function slot_of(day: number, kind: string): number?
	for i, d in Daily.pick(day) do
		if d.kind == kind then
			return i
		end
	end
	return nil
end
--- A day (from `from`) that has a challenge of `kind`.
local function day_with(kind: string, from: number?): number
	local d = from or DAY
	for _ = 1, 400 do
		if slot_of(d, kind) ~= nil then
			return d
		end
		d += 1
	end
	error("no day has " .. kind)
end

-- =============================================================================================
print("days and dates")
expect(Daily.date(0) == "1970-01-01" and Daily.date(365) == "1971-01-01", "day 0 and 365")
expect(Daily.date(DAY) == "2026-12-04", "2026-12-04 from its unix time")
expect(Daily.date(DAY + 28) == "2027-01-01" and Daily.date(Daily.day(951782400)) == "2000-02-29", "a new year, a leap day")
expect(Daily.left(1796342400) == 86400 and Daily.left(1796342400 + 86399) == 1, "seconds to midnight")

-- =============================================================================================
print("the pick by date")
do
	local a, b = Daily.pick(DAY), Daily.pick(DAY)
	expect(#a == 3 and a[1].id == b[1].id and a[2].id == b[2].id and a[3].id == b[3].id, "the same day: the same three")
	local ok_tiers, ok_kinds, ok_text = true, true, true
	local sets, repeats = {}, 0
	local seen_ids = {}
	for d = DAY, DAY + 59 do
		local p = Daily.pick(d)
		local kinds = {}
		for i, c in p do
			if c.tier ~= i then
				ok_tiers = false
			end
			if kinds[c.kind] then
				ok_kinds = false
			end
			kinds[c.kind] = true
			seen_ids[c.id] = true
		end
		sets[p[1].id .. p[2].id .. p[3].id] = true
		local q = Daily.pick(d - 1)
		for i = 1, 3 do
			if p[i].id == q[i].id then
				repeats += 1
			end
		end
	end
	for _, c in Daily.POOL do
		if #c.text > 26 or string.find(c.text, "[^%w %%']") ~= nil or c.stars ~= Daily.TIER_STARS[c.tier] then
			ok_text = false
		end
	end
	local n_sets, n_ids = 0, 0
	for _ in sets do
		n_sets += 1
	end
	for _ in seen_ids do
		n_ids += 1
	end
	expect(ok_tiers, "one easy, one medium, one hard, in that order")
	expect(ok_kinds, "never two of the same kind in a day")
	expect(ok_text, "texts short and plain, Stars by tier")
	expect(n_sets >= 45 and n_ids == #Daily.POOL, "60 days: " .. n_sets .. " different days, every challenge used")
	expect(repeats <= 6, "a challenge seldom comes back the next day (" .. repeats .. " of 180)")
end

-- =============================================================================================
print("counting")
do
	local f = Daily.fact(result({ kills = 4, builds = 7, factories = 2, nukes = 1, shares = 3, place = 2 }), "public", nil, { stamps = 1 })
	expect(f.played and f.kills == 4 and f.builds == 7 and f.factories == 2 and f.nukes == 1, "a public result is taken whole")
	expect(f.land == 30 and f.top3 and not f.won and f.stamps == 1, "land 3 of 10 shares = 30%, second of 10 = top 3")
	local d_kill = Daily.get("conquer6")
	expect(Daily.after(d_kill, 0, f) == 4 and Daily.after(d_kill, 4, f) == 6, "kills add up, never past the goal")
	local d_land = Daily.get("land40")
	expect(Daily.after(d_land, 35, f) == 35 and Daily.after(d_land, 10, f) == 30, "land is the best single match")
	local d_alive = Daily.get("alive10")
	expect(Daily.after(d_alive, 0, Daily.fact(result({ minutes = 12.7 }), "solo1", 20)) == 10, "alive: minutes of one match")
	local d_pub = Daily.get("public1")
	expect(Daily.after(d_pub, 0, f) == 1 and Daily.after(d_pub, 0, Daily.fact(result(), "solo1", 20)) == 0, "a public match only for 'public'")
	local d_play = Daily.get("play2")
	expect(Daily.after(d_play, 0, Daily.fact(result({ minutes = 0.5 }), "solo1", 5)) == 0, "half a minute alive is not a match played")
	local d_brutal = Daily.get("brutal1")
	local d_win = Daily.get("win1")
	local w1 = Daily.fact(result({ won = true }), "solo1", 15)
	local w2 = Daily.fact(result({ won = true }), "solo2", 15)
	expect(Daily.after(d_win, 0, w1) == 1 and Daily.after(d_brutal, 0, w1) == 0 and Daily.after(d_brutal, 0, w2) == 1, "a win; on Brutal only solo2")
	local left = Daily.fact(result({ won = true, left = true, place = 1 }), "solo2", 15)
	expect(not left.won and not left.top3, "a player who left neither won nor placed")
	local junk = Daily.fact({ spawned = true, minutes = 0 / 0, kills = "x", shares = 1e9, field = -3, place = {} }, "nope", nil, nil)
	expect(junk.mode == nil and junk.kills == 0 and junk.land == 100 and not junk.played, "junk is made safe")
	expect(not Daily.fact({ spawned = false, kills = 9 }, "public").played, "never spawned: nothing")
	expect(Daily.fact(nil, "public", nil, { mission = true }).mission, "a mission's win counts without a result's fields")
end

-- =============================================================================================
print("a solo report is capped by real time")
do
	local big = result({ kills = 60, builds = 200, factories = 200, nukes = 40, shares = 10, won = true, place = 1 })
	local f = Daily.fact(big, "solo2", 0.5)
	expect(f.kills == Daily.KILLS_FLOOR + 2 and f.nukes == Daily.NUKES_FLOOR + 1, "kills and nukes: the floor and the rate")
	expect(f.builds == Daily.BUILDS_FLOOR + 4 and f.factories == f.builds, "buildings too, factories no more than buildings")
	expect(f.land == Daily.LAND_FLOOR + 5, "land: 100% claimed in half a minute is 20%")
	expect(not f.won and not f.top3, "no win and no place in half a minute")
	local g = Daily.fact(big, "solo2", 30)
	expect(g.won and g.top3 and g.kills == 60 and g.land == 100, "half an hour: all of it")
	local p = Daily.fact(big, "public", nil)
	expect(p.won and p.kills == 60 and p.nukes == 40, "a public match (no real minutes): whole")
end

-- =============================================================================================
print("a record counts the day's three")
do
	local day = day_with("kills")
	local s = slot_of(day, "kills")
	local d = Daily.pick(day)[s]
	local rec = { paid = {} }
	local f = Daily.fact(result({ kills = 1 }), "public")
	local done, changed = Daily.count(rec, day, f)
	expect(changed and rec.daily.day == day and rec.daily.n[s] == 1 and #done == 0, "one conquest: 1 of " .. d.goal)
	local f2 = Daily.fact(result({ kills = 50 }), "public")
	done, changed = Daily.count(rec, day, f2)
	expect(changed and rec.daily.n[s] == d.goal and table.find(done, s) ~= nil, "then complete, at its goal")
	done, changed = Daily.count(rec, day, f2)
	expect(rec.daily.n[s] == d.goal and table.find(done, s) == nil, "a complete one stays and is not done again")
	local _, ch = Daily.count(rec, day + 1, Daily.fact(result(), "public"))
	expect(Daily.progress(rec.daily, day + 1)[s] == 0, "a new day starts from nothing")
	expect(Daily.claimable(Daily.state(rec, day, 0)) >= 1, "claimable counts it")
	local _ = ch
end

-- =============================================================================================
print("claims and the streak")
do
	local day = DAY
	local rec = { paid = {}, daily = { day = day, n = { 99, 0, 0 } } }
	local r1 = Daily.claim(rec, day, 1)
	expect(r1 ~= nil and r1.stars == Daily.pick(day)[1].stars and rec.paid[Daily.claim_key(day, 1)], "a complete one pays its tier's Stars")
	expect(Daily.claim(rec, day, 1) == nil, "once")
	expect(Daily.claim(rec, day, 2) == nil and Daily.claim(rec, day, 4) == nil and Daily.claim(rec, day, "x") == nil, "not complete / no such slot: nothing")
	expect(Daily.claim(rec, day + 1, 1) == nil, "yesterday's progress does not pay today")
	-- the streak
	local paid = {}
	local r = { paid = paid }
	local s1 = Daily.claim_streak(r, day)
	expect(s1 ~= nil and s1.streak == 1 and s1.stars == Daily.STREAK[1], "the first day: day 1")
	expect(Daily.claim_streak(r, day) == nil, "once a day")
	local s2 = Daily.claim_streak(r, day + 1)
	expect(s2 ~= nil and s2.streak == 2, "the next day: day 2")
	local s3 = Daily.claim_streak(r, day + 3)
	expect(s3 ~= nil and s3.streak == 1, "a missed day starts again at day 1")
	local total = 0
	for k = 4, 10 do
		local x = Daily.claim_streak(r, day + k)
		total += x.stars
		if k == 9 then
			expect(x.streak == 7 and x.stars == 1000, "day 7 is the big one")
		end
		if k == 10 then
			expect(x.streak == 1, "after day 7 a new strip starts")
		end
	end
	local st = Daily.state(r, day + 10, 0)
	expect(st.streak.claimed and st.streak.day == 1, "the state says today's is claimed, day 1")
	local nx = Daily.roll(st)
	expect(nx.day == day + 11 and nx.streak.day == 2 and not nx.streak.claimed and nx.n[1] == 0, "the client's roll: the next day")
	local miss = Daily.roll(Daily.state({ paid = {} }, day, 0))
	expect(miss.streak.day == 1, "a roll after a day without a claim: day 1")
	-- prune
	Daily.prune(paid, day + 10)
	local old = 0
	for k in paid do
		if string.find(k, Daily.date(day), 1, true) then
			old += 1
		end
	end
	expect(old == 0 and paid["streak:" .. Daily.date(day + 10) .. ":1"], "old keys are dropped, today's kept")
end

-- =============================================================================================
print("the tracker counts buildings and nukes")
do
	local sim = F.new_sim(1)
	local H = F.owner(sim, "Human", Defs.KIND_HUMAN, 0, 10000)
	local N1 = F.owner(sim, "N1", Defs.KIND_NATION, 0, 10000)
	F.claim(sim, H, 690, 100, 6)
	F.claim(sim, N1, 716, 100, 10)
	local tr = Stars.Tracker.new(sim)
	tr:watch(H)
	tr:step({})
	tr:step({
		{ Ev.STRUCT_ADD, 1, Defs.S_FACTORY, H, 5 },
		{ Ev.STRUCT_ADD, 2, Defs.S_CITY, H, 6 },
		{ Ev.STRUCT_ADD, 3, Defs.S_FACTORY, N1, 7 },
		{ Ev.NUKE, 9, 0, H, 1, 2, 3, 4 },
		{ Ev.NUKE, 10, 0, N1, 1, 2, 3, 4 },
	})
	local r = tr:result(H)
	expect(r.builds == 2 and r.factories == 1 and r.nukes == 1, "its own: 2 buildings, 1 factory, 1 nuke (not the AI's)")
	local s = Stars.sanitize({ spawned = true, builds = 1e9, factories = -3, nukes = "x", field = 5, minutes = 3 }, 3)
	expect(s.builds == Stars.MAX_BUILDS and s.factories == 0 and s.nukes == 0, "a report's counts are bounded")
end

-- =============================================================================================
-- server/Progress
-- =============================================================================================

local function fake_store()
	local s = { data = {}, calls = 0, writes = 0, fail = 0 }
	local function deep(v)
		if type(v) ~= "table" then
			return v
		end
		local o = {}
		for k, x in v do
			o[k] = deep(x)
		end
		return o
	end
	s.deep = deep
	-- lihfolk-ignore: datastore-no-pcall (the fake store's own method, not a call to a DataStore)
	function s:GetAsync(key)
		if self.fail > 0 then
			self.fail -= 1
			error("store down")
		end
		return deep(self.data[key])
	end
	-- lihfolk-ignore: datastore-no-pcall (the fake store's own method, not a call to a DataStore)
	function s:UpdateAsync(key, fn)
		self.calls += 1
		if self.fail > 0 then
			self.fail -= 1
			error("store down")
		end
		local v = fn(deep(self.data[key]))
		if v ~= nil then
			self.writes += 1
			self.data[key] = deep(v)
		end
		return v
	end
	return s
end

local NOW = 1796342400 + 3600 -- 2026-12-04 01:00 UTC
local store, sent, paid, events
local function setup()
	Progress.reset()
	Progress.day_offset = 0
	store = fake_store()
	sent, paid, events = {}, {}, {}
	Progress.configure({
		datastore = store,
		time = function()
			return NOW
		end,
		send = function(player, payload)
			table.insert(sent, { player = player, payload = payload })
		end,
		add_stars = function(player, n)
			table.insert(paid, n)
			return true, n
		end,
		on_daily = function(_player, what, value, detail)
			table.insert(events, { what, value, detail })
		end,
		log = function() end,
		warn = function() end,
	})
end
local function total_paid(): number
	local n = 0
	for _, x in paid do
		n += x
	end
	return n
end
local function last(): any
	return sent[#sent].payload
end

print("Progress: the payload, counting, claiming")
do
	setup()
	local ann = { UserId = 21, Name = "ann" }
	Progress.load(ann)
	local d = last().daily
	expect(d ~= nil and d.day == DAY and d.left == 86400 - 3600 and #d.n == 3 and d.streak.day == 1 and not d.streak.claimed, "a new player's payload has today's state")
	-- a public match that conquers 50 nations completes any kills challenge; one that does nothing writes nothing
	local calls = store.calls
	Progress.result(ann, result({ spawned = false }), nil, nil, "public")
	expect(store.calls == calls, "a result that moves nothing costs no request")
	-- complete every challenge of today the honest way? Use the dev path for the ones a result can't reach.
	Progress.result(ann, result({ kills = 50, builds = 50, factories = 50, nukes = 50, shares = 9, won = true, place = 1, minutes = 30 }), nil, nil, "solo2")
	local n = last().daily.n
	local defs = Daily.pick(DAY)
	local moved = 0
	for i, c in defs do
		if n[i] > 0 then
			moved += 1
		end
	end
	expect(moved >= 2 and store.data.u21.daily.day == DAY, "a big match moves today's challenges (" .. moved .. " of 3), in the store")
	expect(total_paid() == 0, "counting pays nothing")
	-- claims
	Progress.daily_dev(ann, "done", 1)
	Progress.daily_dev(ann, "done", 2)
	Progress.daily_dev(ann, "done", 3)
	expect(Daily.claimable(last().daily) == 4, "three complete and the streak: 4 to claim")
	Progress.daily(ann, "claim", 1)
	expect(total_paid() == defs[1].stars and last().daily.claimed[1], "a claim pays and the payload says so")
	expect(last().rewards ~= nil and last().rewards[1].key == Daily.claim_key(DAY, 1), "the payload names the reward")
	Progress.daily(ann, "claim", 1)
	expect(total_paid() == defs[1].stars, "a second press pays nothing")
	Progress.daily(ann, "claim", 0)
	Progress.daily(ann, "claim", "2; drop")
	Progress.daily(ann, "nope", 2)
	expect(total_paid() == defs[1].stars, "junk presses pay nothing")
	Progress.daily(ann, "streak")
	Progress.daily(ann, "streak")
	expect(total_paid() == defs[1].stars + Daily.STREAK[1], "the streak's day 1, once")
	local ev = {}
	for _, e in events do
		ev[e[1]] = (ev[e[1]] or 0) + 1
	end
	expect(ev.claimed == 1 and ev.streak == 1, "analytics: one claim, one streak day")
end

print("Progress: merges and two servers")
do
	setup()
	local bo = { UserId = 22, Name = "bo" }
	Progress.load(bo)
	local day = DAY
	local s = slot_of(day, "kills") or slot_of(day, "land") or 1
	-- another server (a public match) wrote progress meanwhile: this server's write adds to it
	store.data.u22 = { stamps = {}, campaign = {}, paid = {}, daily = { day = day, n = { 0, 0, 0 } } }
	store.data.u22.daily.n[s] = 1
	Progress.result(bo, result({ kills = 1, shares = 1 }), nil, nil, "public")
	local kind = Daily.pick(day)[s].kind
	if kind == "kills" then
		expect(store.data.u22.daily.n[s] == 2, "the other server's progress is kept and added to")
	else
		expect(store.data.u22.daily.n[s] >= 1, "the other server's progress is kept")
	end
	-- a server running an old build wrote the record without `daily`: the streak and the payments survive
	Progress.daily_dev(bo, "done", 3)
	Progress.daily(bo, "claim", 3)
	Progress.daily(bo, "streak")
	local before = total_paid()
	local keep = store.data.u22.paid
	store.data.u22 = { stamps = {}, campaign = {}, paid = keep }
	Progress.release(bo)
	Progress.load(bo)
	Progress.daily(bo, "claim", 3)
	Progress.daily(bo, "streak")
	expect(total_paid() == before, "after an old server's write: nothing paid twice")
	expect(last().daily.claimed[3] and last().daily.streak.claimed, "and the payload still says claimed")
	-- two servers press at once: the store decides, paid once
	setup()
	local cy = { UserId = 23, Name = "cy" }
	store.data.u23 = { stamps = {}, campaign = {}, paid = {}, daily = { day = day, n = { 99, 99, 99 } } }
	Progress.daily(cy, "claim", 2) -- (a server that never read the record)
	Progress.reset()
	Progress.daily(cy, "claim", 2)
	expect(total_paid() == Daily.pick(day)[2].stars, "the same claim from two servers: paid once")
	-- the store failing: nothing paid, the next press works
	setup()
	local di = { UserId = 24, Name = "di" }
	store.data.u24 = { stamps = {}, campaign = {}, paid = {}, daily = { day = day, n = { 99, 0, 0 } } }
	store.fail = 99
	Progress.daily(di, "claim", 1)
	expect(total_paid() == 0, "a write that fails pays nothing")
	store.fail = 0
	Progress.daily(di, "claim", 1)
	expect(total_paid() == Daily.pick(day)[1].stars, "the next press does")
end

print("Progress: the day turns, old keys go")
do
	setup()
	local ed = { UserId = 25, Name = "ed" }
	Progress.load(ed)
	Progress.daily(ed, "streak")
	Progress.daily_dev(ed, "done", 1)
	Progress.day_offset = 1
	Progress.send(ed)
	local d = last().daily
	expect(d.day == DAY + 1 and d.n[1] == 0 and not d.claimed[1] and d.streak.day == 2 and not d.streak.claimed, "the next day: new progress, streak day 2")
	Progress.daily(ed, "streak")
	expect(last().daily.streak.day == 2 and last().daily.streak.claimed, "day 2 claimed")
	Progress.day_offset = 9
	Progress.daily(ed, "streak")
	local old = 0
	for k in store.data.u25.paid do
		if string.find(k, Daily.date(DAY), 1, true) then
			old += 1
		end
	end
	expect(last().daily.streak.day == 1 and old == 0, "a week later: day 1 again, the old keys dropped")
	Progress.day_offset = 0
end

print("Progress: stamps and missions count, and the last payload keeps a mission's reward")
do
	setup()
	local fy = { UserId = 26, Name = "fy" }
	Progress.load(fy)
	-- find a day with a "missions" challenge and a day with "stamps"
	local mday = day_with("missions")
	Progress.day_offset = mday - DAY
	local ms = slot_of(mday, "missions")
	local l1 = Campaign.LEVELS[1]
	Progress.result(fy, result({ kills = 0 }), 12, { campaign = { level = l1.id, won = true, stars = 1, minutes = 60 } }, "solo0")
	expect(last().daily.n[ms] == 1, "a won story mission counts")
	local rw = last().rewards
	expect(rw ~= nil and rw[1].key == "mission:" .. l1.id, "the daily payload still names the mission's reward")
	local sday = day_with("stamps")
	Progress.day_offset = sday - DAY
	local ss = slot_of(sday, "stamps")
	Progress.result(fy, result({ kills = 1, codes = { Passport.COUNTRIES[5].code } }), 12, {}, "solo1")
	expect(last().daily.n[ss] == 1, "a new Passport stamp counts")
	Progress.result(fy, result({ kills = 1, codes = { Passport.COUNTRIES[5].code } }), 12, {}, "solo1")
	expect(last().daily.n[ss] == 1, "the same stamp again does not")
	Progress.day_offset = 0
end

print("Rewards hands the mode to Progress")
do
	local got = {}
	Rewards.reset()
	local clock = 0
	Rewards.configure({
		add_stars = function(_p, n)
			return true, n
		end,
		double = function()
			return false
		end,
		general = function()
			return false
		end,
		send = function() end,
		now = function()
			return clock
		end,
		progress = function(_p, _r, real, _rep, mode)
			table.insert(got, { real = real, mode = mode })
		end,
	})
	local gus = { UserId = 27 }
	Rewards.pay(gus, result(), "public")
	Rewards.solo_started(gus, "solo2")
	clock = 600
	Rewards.solo_result(gus, result({ minutes = 9 }))
	expect(got[1].mode == "public" and got[1].real == nil, "a public match: 'public'")
	expect(got[2].mode == "solo2" and got[2].real ~= nil, "a solo match: its mode and real minutes")
end

print(if fails == 0 then "daily: all ok" else ("daily: " .. fails .. " FAILED"))
if fails > 0 then
	error("daily tests failed")
end
