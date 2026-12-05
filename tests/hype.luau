--!nocheck
-- (this fork, round 4) The match's hype moments: UI/HypeRules, the pure half of UI/Hype.
--   1. conquests: one card a conquest; "Double conquest!" / "Blitz!" inside the streak window, the
--      window slides; a batch (a nuke ending three at once) is one card; passport stamps ride on it.
--   2. land milestones: 10 / 25 / 50% once each, a jump tells the highest, never in a mission,
--      a takeover (rebase) does not tell what the new nation already holds.
--   3. #1: rivals, the first seconds, the hold, "Back to #1!", the cooldown swallows a quick regain.
--   4. comeback: armed by losing half the best, told when back near it, not twice in a row.
--   5. danger: the rising edge only, at most once per gap.
--   6. the queue: priority, a conquest joins a waiting conquest, the newer land replaces the older,
--      the cap, stale moments go (never one with a stamp), hold times.
-- Run: .bin/lune run tests/hype.luau
local R = require("../src/client/UI/HypeRules")

local fails = 0
local function expect(c: any, w: string)
	if c then
		print("  ok   " .. w)
	else
		fails += 1
		print("  FAIL " .. w)
	end
end

local function v(id, name, stamp)
	return { id = id, name = name, stamp = stamp }
end

-- =============================================================================================
print("1. conquests")
do
	local st = R.new()
	local m = R.conquest(st, 100, { v(5, "Brazil") })
	expect(m ~= nil and m.kind == "conquer", "a conquest is a moment")
	expect(m.head == "Conquered!" and m.line == "Brazil", "one: Conquered! / Brazil (" .. m.head .. " / " .. m.line .. ")")
	expect(m.streak == 1 and m.sub == nil and not m.keep, "streak 1, no stamp line")
	local m2 = R.conquest(st, 130, { v(6, "Peru") })
	expect(m2.streak == 2 and m2.line == "Double conquest!" and m2.head == "Peru conquered", "30 s later: Double conquest! (" .. m2.head .. ")")
	local m3 = R.conquest(st, 140, { v(7, "Chile") })
	expect(m3.streak == 3 and m3.line == "Blitz!", "a third inside the window: Blitz!")
	local m4 = R.conquest(st, 170, { v(8, "Bolivia") })
	-- 100 is out of the window (70 s ago), 130 / 140 / 170 are in
	expect(m4.streak == 3 and m4.line == "Blitz!", "the window slides: 3 in the last 45 s (" .. m4.streak .. ")")
	local m5 = R.conquest(st, 400, { v(9, "Ecuador") })
	expect(m5.streak == 1 and m5.line == "Ecuador", "a long quiet: back to one")
	expect(R.conquest(st, 401, {}) == nil, "nobody fell: no moment")
end
do
	local st = R.new()
	local m = R.conquest(st, 10, { v(1, "France"), v(2, "Spain"), v(3, "Italy") })
	expect(m.streak == 3 and m.line == "Blitz!" and m.head == "France +2 conquered", "three at once: one card, Blitz! (" .. m.head .. ")")
	local stamps = R.conquest(R.new(), 10, { v(1, "France", { code = "FR", count = 24, total = 144 }) })
	expect(stamps.sub == "New passport stamp  24 / 144" and stamps.keep, "a stamp rides on the card: " .. tostring(stamps.sub))
	local two = R.conquest(R.new(), 10, {
		v(1, "France", { code = "FR", count = 24, total = 144 }),
		v(2, "Spain", { code = "ES", count = 25, total = 144 }),
		v(3, "Texas"),
	})
	expect(two.sub == "+2 passport stamps  25 / 144", "two stamps: " .. tostring(two.sub))
	local long = R.conquest(R.new(), 10, { v(1, "The United Kingdom of Great Britain") })
	expect(utf8.len(long.line) <= R.NAME_MAX and string.sub(long.line, -2) == "..", "a long name is cut: " .. long.line)
	expect(R.short("Cote d'Ivoire") == "Cote d'Ivoire", "a short name stays")
	local accented = R.short(string.rep("\u{C9}", 25), 10)
	expect(utf8.len(accented) ~= nil and utf8.len(accented) <= 10, "cut on a character boundary (UTF-8)")
end

-- =============================================================================================
print("2. land milestones")
do
	local st = R.new()
	local function land(now, share, mission)
		local out = R.sample(st, now, { share = share, rank = 5, rivals = 10, play_s = now, mission = mission })
		for _, m in out do
			if m.kind == "land" then
				return m
			end
		end
		return nil
	end
	expect(land(1, 0.05) == nil, "5%: nothing")
	local a = land(2, 0.101)
	expect(a ~= nil and a.pct == 10 and a.line == "10% of the map!" and a.sub == "Win at 80%", "10%: told (" .. tostring(a and a.line) .. ")")
	expect(land(3, 0.12) == nil and land(4, 0.09) == nil and land(5, 0.11) == nil, "10% again (after a dip): not told twice")
	local b = land(6, 0.55)
	expect(b ~= nil and b.pct == 50 and b.line == "Half the map is yours!", "a jump over 25 and 50: the higher one")
	expect(land(7, 0.3) == nil, "25% after it: already passed, not told")
	local st2 = R.new()
	local m = R.sample(st2, 1, { share = 0.3, rank = 2, rivals = 9, play_s = 100, mission = true })
	expect(#m == 0, "in a mission: no land milestone")
	expect(#R.sample(st2, 2, { share = 0.31, rank = 2, rivals = 9, play_s = 101 }) == 0, "and not later either (passed in the mission)")
	local st3 = R.new()
	R.rebase(st3, 0.27)
	local after = R.sample(st3, 1, { share = 0.28, rank = 3, rivals = 9, play_s = 100 })
	expect(#after == 0, "a takeover at 27%: 10 and 25 are not told")
	local fifty = R.sample(st3, 2, { share = 0.5, rank = 3, rivals = 9, play_s = 101 })
	expect(#fifty == 1 and fifty[1].pct == 50, "50% after it is")
	local custom = R.sample(R.new(), 1, { share = 0.25, rank = 3, rivals = 9, play_s = 1, win = 0.7 })
	expect(custom[1] ~= nil and custom[1].sub == "Win at 70%", "the win share is the match's")
end

-- =============================================================================================
print("3. #1")
do
	local function rank_moment(st, now, rank, rivals, play_s)
		for _, m in R.sample(st, now, { share = 0.01, rank = rank, rivals = rivals, play_s = play_s }) do
			if m.kind == "rank" then
				return m
			end
		end
		return nil
	end
	local st = R.new()
	expect(rank_moment(st, 5, 1, 20, 5) == nil and rank_moment(st, 10, 1, 20, 10) == nil, "#1 in the first seconds: nothing")
	expect(rank_moment(st, 31, 1, 20, 31) == nil, "#1 past the start: held first")
	local a = rank_moment(st, 33, 1, 20, 33)
	expect(a ~= nil and a.line == "You're #1!" and not a.again, "held 2 s: You're #1!")
	expect(rank_moment(st, 40, 1, 20, 40) == nil, "still #1: told once")
	rank_moment(st, 50, 2, 20, 50)
	expect(rank_moment(st, 60, 1, 20, 60) == nil and rank_moment(st, 63, 1, 20, 63) == nil, "a regain 30 s later: swallowed")
	expect(rank_moment(st, 200, 1, 20, 200) == nil, "and not told later while it holds")
	rank_moment(st, 210, 3, 20, 210)
	rank_moment(st, 220, 1, 20, 220)
	local b = rank_moment(st, 223, 1, 20, 223)
	expect(b ~= nil and b.line == "Back to #1!" and b.again, "a regain after the cooldown: Back to #1!")
	local few = R.new()
	expect(rank_moment(few, 100, 1, 2, 100) == nil and rank_moment(few, 105, 1, 2, 105) == nil, "only two rivals left: nothing")
	local flick = R.new()
	rank_moment(flick, 40, 1, 9, 40)
	rank_moment(flick, 41, 2, 9, 41)
	expect(rank_moment(flick, 42, 1, 9, 42) == nil, "a flicker to #1 for a second: nothing yet")
end

-- =============================================================================================
print("4. comeback")
do
	local st = R.new()
	local function back(now, share)
		for _, m in R.sample(st, now, { share = share, rank = 4, rivals = 9, play_s = now }) do
			if m.kind == "comeback" then
				return m
			end
		end
		return nil
	end
	back(1, 0.02)
	back(2, 0.01)
	expect(back(3, 0.02) == nil, "a small nation losing half: not a comeback (best under 4%)")
	back(10, 0.08)
	expect(back(11, 0.05) == nil, "lost a bit: nothing")
	back(12, 0.035)
	expect(back(13, 0.06) == nil, "on the way back: not yet")
	local m = back(14, 0.073)
	expect(m ~= nil and m.line == "Comeback!", "back to 90% of the best after losing half: Comeback!")
	back(20, 0.03)
	expect(back(30, 0.08) == nil, "again 16 s later: not told (cooldown)")
	back(200, 0.03)
	expect(back(210, 0.08) ~= nil, "again much later: told")
end

-- =============================================================================================
print("5. danger")
do
	local st = R.new()
	expect(R.danger(st, 1, true), "a nuke aimed at you: pulse")
	expect(not R.danger(st, 2, true), "still incoming: no second pulse")
	expect(not R.danger(st, 3, false), "gone: nothing")
	expect(not R.danger(st, 10, true), "another 9 s later: inside the gap")
	R.danger(st, 11, false)
	expect(R.danger(st, 40, true), "40 s later: pulse")
end

-- =============================================================================================
print("6. the queue")
do
	local st = R.new()
	local land = { kind = "land", head = "Your land", line = "10% of the map!", pct = 10, at = 1 }
	local rank = { kind = "rank", head = "Leaderboard", line = "You're #1!", at = 1 }
	expect(#R.push(st, 1, rank) == 0 and #R.push(st, 1, land) == 0, "two moments wait")
	local c = R.conquest(st, 2, { v(4, "Peru") })
	R.push(st, 2, c)
	local first = R.next(st, 2)
	expect(first.kind == "conquer", "a conquest goes first")
	expect(R.next(st, 2).kind == "land", "then land")
	expect(R.next(st, 2).kind == "rank", "then rank")
	expect(R.next(st, 2) == nil, "then nothing")
	-- a conquest joins one that waits
	local st2 = R.new()
	R.push(st2, 1, R.conquest(st2, 1, { v(1, "Peru", { code = "PE", count = 3, total = 144 }) }))
	R.push(st2, 2, R.conquest(st2, 2, { v(2, "Chile") }))
	expect(#st2.queue == 1, "two conquests waiting: one card")
	local j = st2.queue[1]
	expect(j.streak == 2 and j.line == "Double conquest!" and j.head == "Chile +1 conquered", "the newer first, the streak: " .. j.head)
	expect(j.keep and j.sub == "New passport stamp  3 / 144", "the older one's stamp kept")
	-- a newer land milestone replaces the older one
	R.push(st2, 3, { kind = "land", line = "10%", pct = 10, at = 3, head = "" })
	R.push(st2, 4, { kind = "land", line = "25%", pct = 25, at = 4, head = "" })
	local lands = 0
	for _, m in st2.queue do
		if m.kind == "land" then
			lands += 1
			expect(m.pct == 25, "the newer land milestone stays")
		end
	end
	expect(lands == 1, "one land card waits")
	-- the cap
	local st3 = R.new()
	R.push(st3, 1, { kind = "comeback", line = "Comeback!", at = 1, head = "" })
	R.push(st3, 1, { kind = "rank", line = "#1", at = 1, head = "" })
	R.push(st3, 1, { kind = "land", line = "10%", at = 1, head = "" })
	local gone = R.push(st3, 1, R.conquest(st3, 1, { v(1, "Peru") }))
	expect(#st3.queue == R.QUEUE_MAX and #gone == 1 and gone[1].kind == "comeback", "over the cap: the lowest goes")
	-- stale ones go, a stamp's card never does
	local st4 = R.new()
	R.push(st4, 1, { kind = "rank", line = "#1", at = 1, head = "" })
	R.push(st4, 1, R.conquest(st4, 1, { v(1, "Peru", { code = "PE", count = 3, total = 144 }) }))
	local m, dropped = R.next(st4, 30)
	expect(m ~= nil and m.kind == "conquer" and #dropped == 1 and dropped[1].kind == "rank", "30 s later: the stamp's card shows, the old #1 goes")
	local st5 = R.new()
	R.push(st5, 1, R.conquest(st5, 1, { v(1, "Peru") }))
	local m5, d5 = R.next(st5, 30)
	expect(m5 == nil and #d5 == 1, "a plain conquest that waited 29 s: dropped")
	-- hold times
	expect(R.hold({ kind = "land" }, 0) == R.HOLD.land and R.hold({ kind = "land" }, 2) == R.HOLD_BUSY, "hold: shorter while others wait")
	expect(R.hold({ kind = "odd" }, 0) == R.HOLD_DEFAULT, "hold: a default")
end

-- every line a player sees: plain ASCII, short
do
	local st = R.new()
	local all = {}
	for _, m in R.sample(st, 100, { share = 0.6, rank = 1, rivals = 9, play_s = 100 }) do
		table.insert(all, m)
	end
	for _, m in R.sample(st, 103, { share = 0.6, rank = 1, rivals = 9, play_s = 103 }) do
		table.insert(all, m)
	end
	st.peak = 0.6
	R.sample(st, 104, { share = 0.2, rank = 2, rivals = 9, play_s = 104 })
	for _, m in R.sample(st, 105, { share = 0.59, rank = 2, rivals = 9, play_s = 105 }) do
		table.insert(all, m)
	end
	table.insert(all, R.conquest(st, 106, { v(1, "Peru", { code = "PE", count = 3, total = 144 }) }))
	table.insert(all, R.conquest(st, 107, { v(2, "Chile") }))
	table.insert(all, R.conquest(st, 108, { v(3, "Bolivia") }))
	local kinds = {}
	local ok = true
	for _, m in all do
		kinds[m.kind] = true
		for _, s in { m.head, m.line, m.sub or "" } do
			if string.find(s, "[^\32-\126]") or #s > 36 then
				ok = false
				print("    bad line: " .. s)
			end
		end
	end
	expect(kinds.land and kinds.rank and kinds.comeback and kinds.conquer, "every kind made")
	expect(ok, "every line plain ASCII, 36 characters at most")
end

print(if fails == 0 then "hype: all ok" else string.format("hype: %d FAILED", fails))
if fails > 0 then
	error("hype failed")
end
