--!strict
-- Daily challenges and the login streak (this fork, 2026-12-04): the reason to come back TOMORROW.
--
-- Challenges: three a day, the same three for everyone that UTC day (Daily.pick: one easy, one medium,
-- one hard from POOL, chosen by the day's number, never two of the same kind). They count what the server
-- learns at a match's end (server/Rewards -> server/Progress.result): the match's result (Data/Stars: kills,
-- land, place, win, and since this feature buildings and nukes), its mode, the new Passport stamps and a
-- won story mission. Each pays its tier's Stars once, when the player presses Claim. A new day = three new
-- challenges and zero progress.
--
-- Streak: a strip of 7 days (STREAK Stars, the 7th the big one). One press a day claims today's; a day
-- missed starts the strip again at day 1; after day 7 the next day is day 1 of a new strip.
--
-- Where it is kept (server/Progress, the player's progress record; every write a merged UpdateAsync):
--   record.daily = { day = <UTC day number>, n = { a, b, c } }   today's progress of the three
--   record.paid["daily:2026-12-04:2"] = true                      slot 2 of that day was paid
--   record.paid["streak:2026-12-04:3"] = true                     that day's streak was claimed: day 3
-- A paid key can be set once, whichever server writes: nothing is paid twice. Keys older than KEEP_DAYS
-- are dropped (prune). The streak lives in paid keys only, so a server running an older build (whose
-- record cleaner keeps `paid` but not `daily`) can lose a day's unclaimed progress, never a streak or a
-- payment.
--
-- Trust: a public match is the server's measurement. A solo match is the client's word, like its Stars:
-- Daily.fact caps what one report can count by the real minutes the match lasted on the server's clock
-- (KILLS / BUILDS / NUKES / LAND floors + per-minute rates, a win needs WIN_MIN_MINUTES). The most a made-up
-- report can win is the day's three challenges, once a day.
--
-- Pure: no Roblox, no clock (callers pass the day). tests/daily.luau.

local Daily = {}

Daily.SLOTS = 3
Daily.DAY_S = 86400
--- Paid keys of days older than this many are dropped (only today's can be claimed; the streak looks
--- one day back).
Daily.KEEP_DAYS = 3

--- Stars by tier: easy, medium, hard. A day's three pay 1,050 (a public match pays an average seat about
--- 1,000; a first mission win 450 to 1,800; the cheapest Arsenal item is 20,000).
Daily.TIER_STARS = { 200, 350, 500 }
--- The streak's days 1..7 (2,400 a full week).
Daily.STREAK = { 100, 150, 200, 250, 300, 400, 1000 }
Daily.STREAK_DAYS = 7

--- A match counts as played from this many minutes alive (a spawn and a quit is not a match).
Daily.PLAY_MIN_MINUTES = 1.0
--- A solo report (the client's word): what one report may count, from the real minutes it lasted.
Daily.KILLS_FLOOR = 2
Daily.KILLS_PER_MIN = 4
Daily.BUILDS_FLOOR = 4
Daily.BUILDS_PER_MIN = 8
Daily.NUKES_FLOOR = 1
Daily.NUKES_PER_MIN = 2
Daily.LAND_FLOOR = 15
Daily.LAND_PER_MIN = 10
Daily.WIN_MIN_MINUTES = 3.0
Daily.TOP_MIN_MINUTES = 2.0
--- Sanity bounds for a count from any report.
Daily.MAX_COUNT = 500

--- The modes a result is paid in (Data/Stars.MODE_MULT): solo0 Relaxed, solo1 Standard, solo2 Brutal.
Daily.MODES = { public = true, solo0 = true, solo1 = true, solo2 = true }

export type Def = {
	id: string,
	tier: number,
	kind: string,
	goal: number,
	text: string,
	icon: string,
	stars: number,
	unit: string?,
}

--- kind -> how a match adds to it: "sum" (each match adds) or "max" (the best single match).
Daily.KINDS = {
	matches = "sum", -- a match played (PLAY_MIN_MINUTES alive)
	public = "sum", -- a public match played
	kills = "sum", -- nations and players conquered (Data/Stars: tribes don't count)
	builds = "sum", -- buildings placed (not upgrades)
	factories = "sum", -- factories placed
	nukes = "sum", -- bombs launched (any kind)
	stamps = "sum", -- new Passport stamps (server/Progress)
	missions = "sum", -- story missions won (server/Progress took the result)
	wins = "sum", -- matches won (any mode)
	brutal_wins = "sum", -- solo matches won on Brutal
	top3 = "sum", -- matches ended in the top 3 of 4 or more
	land = "max", -- the most of the map's land held in one match, percent
	alive = "max", -- the longest life in one match, minutes
}

local function def(id: string, tier: number, kind: string, goal: number, text: string, icon: string, unit: string?): Def
	return { id = id, tier = tier, kind = kind, goal = goal, text = text, icon = icon, stars = Daily.TIER_STARS[tier], unit = unit }
end

--- Every challenge a day can have. Text: sentence case, plain ASCII, short (a phone row holds ~26
--- characters). Icons: UITheme.icon names (Assets/UiIcons, ArsenalArt.ui, MapSprites.ui).
Daily.POOL = {
	-- easy
	def("play2", 1, "matches", 2, "Play 2 matches", "play"),
	def("conquer3", 1, "kills", 3, "Conquer 3 nations", "attack"),
	def("build5", 1, "builds", 5, "Build 5 buildings", "city"),
	def("alive10", 1, "alive", 10, "Survive 10 minutes", "clock", "min"),
	def("public1", 1, "public", 1, "Play a public match", "users"),
	def("land10", 1, "land", 10, "Hold 10% of the map", "globe", "%"),
	-- medium
	def("conquer6", 2, "kills", 6, "Conquer 6 nations", "attack"),
	def("factory3", 2, "factories", 3, "Build 3 factories", "factory"),
	def("nuke1", 2, "nukes", 1, "Launch a nuke", "atom"),
	def("land20", 2, "land", 20, "Hold 20% of the map", "globe", "%"),
	def("top3", 2, "top3", 1, "Finish in the top 3", "leaderboard"),
	def("stamp1", 2, "stamps", 1, "Get a new Passport stamp", "check"),
	def("mission1", 2, "missions", 1, "Win a story mission", "target"),
	-- hard
	def("win1", 3, "wins", 1, "Win a match", "crown"),
	def("brutal1", 3, "brutal_wins", 1, "Win on Brutal", "skull"),
	def("conquer10", 3, "kills", 10, "Conquer 10 nations", "attack"),
	def("land40", 3, "land", 40, "Hold 40% of the map", "globe", "%"),
	def("nuke3", 3, "nukes", 3, "Launch 3 nukes", "atom"),
	def("mission2", 3, "missions", 2, "Win 2 story missions", "target"),
}

local BY_ID: { [string]: Def } = {}
local BY_TIER: { { Def } } = { {}, {}, {} }
for _, d in Daily.POOL do
	BY_ID[d.id] = d
	table.insert(BY_TIER[d.tier], d)
end

function Daily.get(id: string): Def?
	return BY_ID[id]
end

-- =============================================================================================
-- Days
-- =============================================================================================

--- The UTC day number of unix time `t` (seconds): day 0 = 1970-01-01.
function Daily.day(t: number): number
	return math.floor(t / Daily.DAY_S)
end

--- Seconds from unix time `t` to the next UTC midnight (1..DAY_S).
function Daily.left(t: number): number
	return Daily.DAY_S - (math.floor(t) % Daily.DAY_S)
end

--- "2026-12-04" for a UTC day number (the civil calendar, without os.date: Roblox's formats differ).
function Daily.date(day: number): string
	local z = math.floor(day) + 719468
	local era = math.floor(z / 146097)
	local doe = z - era * 146097
	local yoe = math.floor((doe - math.floor(doe / 1460) + math.floor(doe / 36524) - math.floor(doe / 146096)) / 365)
	local y = yoe + era * 400
	local doy = doe - (365 * yoe + math.floor(yoe / 4) - math.floor(yoe / 100))
	local mp = math.floor((5 * doy + 2) / 153)
	local d = doy - math.floor((153 * mp + 2) / 5) + 1
	local m = if mp < 10 then mp + 3 else mp - 9
	if m <= 2 then
		y += 1
	end
	return string.format("%04d-%02d-%02d", y, m, d)
end

local TWO32 = 4294967296

--- a * b mod 2^32, exact in doubles (16-bit halves).
local function mul32(a: number, b: number): number
	local al, ah = a % 65536, math.floor(a / 65536)
	local bl, bh = b % 65536, math.floor(b / 65536)
	return (((al * bh + ah * bl) % 65536) * 65536 + al * bl) % TWO32
end

--- A 32-bit number from (day, salt), well stirred (a "lowbias32" integer hash): the same on every server
--- and client.
local function mix(day: number, salt: number): number
	local x = (math.floor(day) * 2654435761 + salt * 40503 + 12345) % TWO32
	x = bit32.bxor(x, bit32.rshift(x, 16))
	x = mul32(x, 0x7feb352d)
	x = bit32.bxor(x, bit32.rshift(x, 15))
	x = mul32(x, 0x846ca68b)
	x = bit32.bxor(x, bit32.rshift(x, 16))
	return x
end

--- A day's three from the hash: each tier from its hashed index on, the first that is not of a kind
--- already taken that day and not in `avoid` (ids).
local function choose(day: number, avoid: { [string]: boolean }?): { Def }
	local out: { Def } = {}
	local kinds: { [string]: boolean } = {}
	for tier = 1, 3 do
		local list = BY_TIER[tier]
		local k = #list
		local i = mix(day, tier) % k
		local pick: Def? = nil
		for _ = 1, k do
			local d = list[i + 1]
			if not kinds[d.kind] then
				pick = pick or d
				if avoid == nil or not avoid[d.id] then
					pick = d
					break
				end
			end
			i = (i + 1) % k
		end
		local d = pick or list[1]
		kinds[d.kind] = true
		table.insert(out, d)
	end
	return out
end

--- Day `day`'s three challenges: one easy, one medium, one hard, never two of the same kind, and (as far
--- as one look back can tell) none of yesterday's.
function Daily.pick(day: number): { Def }
	local avoid: { [string]: boolean } = {}
	for _, d in choose(day - 1, nil) do
		avoid[d.id] = true
	end
	return choose(day, avoid)
end

-- =============================================================================================
-- Counting
-- =============================================================================================

export type Fact = {
	mode: string?,
	played: boolean,
	kills: number,
	builds: number,
	factories: number,
	nukes: number,
	stamps: number,
	mission: boolean,
	won: boolean,
	top3: boolean,
	land: number,
	minutes: number,
}

local function num(v: any, lo: number, hi: number): number
	if type(v) ~= "number" or v ~= v then
		return lo
	end
	return math.clamp(v, lo, hi)
end

local function int(v: any, hi: number): number
	return math.floor(num(v, 0, hi))
end

--- What one match's result counts for the challenges. `result`: a Data/Stars result (a Tracker's, or a
--- sanitized solo report); `mode`: "public" | "solo0".."solo2"; `real_minutes`: a solo match's real time
--- on the server's clock (nil = a public match the server measured: taken whole); `extra`: { stamps =
--- new Passport stamps, mission = a story mission's win was taken }.
function Daily.fact(result: any, mode: any, real_minutes: number?, extra: any?): Fact
	local r = if type(result) == "table" then result else {}
	local x = if type(extra) == "table" then extra else {}
	local f: Fact = {
		mode = if type(mode) == "string" and Daily.MODES[mode] then mode else nil,
		played = false,
		kills = 0,
		builds = 0,
		factories = 0,
		nukes = 0,
		stamps = int(x.stamps, Daily.MAX_COUNT),
		mission = x.mission == true,
		won = false,
		top3 = false,
		land = 0,
		minutes = 0,
	}
	if r.spawned ~= true then
		return f
	end
	local field = math.max(1, int(r.field, 1024))
	local left = r.left == true
	f.minutes = num(r.minutes, 0, 240)
	f.played = f.minutes >= Daily.PLAY_MIN_MINUTES
	f.kills = int(r.kills, Daily.MAX_COUNT)
	f.builds = int(r.builds, Daily.MAX_COUNT)
	f.factories = math.min(int(r.factories, Daily.MAX_COUNT), f.builds)
	f.nukes = int(r.nukes, Daily.MAX_COUNT)
	f.won = r.won == true and not left
	f.top3 = not left and field >= 4 and int(r.place, 1024) >= 1 and int(r.place, 1024) <= 3
	f.land = math.floor(100 * num(num(r.shares, 0, field) / field, 0, 1))
	if real_minutes ~= nil then
		-- a solo match: the client's word, no more than that much real time can do
		local m = math.max(0, real_minutes)
		f.kills = math.min(f.kills, Daily.KILLS_FLOOR + math.floor(m * Daily.KILLS_PER_MIN))
		f.builds = math.min(f.builds, Daily.BUILDS_FLOOR + math.floor(m * Daily.BUILDS_PER_MIN))
		f.factories = math.min(f.factories, f.builds)
		f.nukes = math.min(f.nukes, Daily.NUKES_FLOOR + math.floor(m * Daily.NUKES_PER_MIN))
		f.land = math.min(f.land, Daily.LAND_FLOOR + math.floor(m * Daily.LAND_PER_MIN))
		if m < Daily.WIN_MIN_MINUTES then
			f.won = false
		end
		if m < Daily.TOP_MIN_MINUTES then
			f.top3 = false
		end
	end
	return f
end

--- What fact `f` adds to challenge `d`: (amount, true when it is a "best single match" kind).
function Daily.gain(d: Def, f: Fact): (number, boolean)
	local k = d.kind
	if k == "matches" then
		return if f.played then 1 else 0, false
	elseif k == "public" then
		return if f.played and f.mode == "public" then 1 else 0, false
	elseif k == "kills" then
		return f.kills, false
	elseif k == "builds" then
		return f.builds, false
	elseif k == "factories" then
		return f.factories, false
	elseif k == "nukes" then
		return f.nukes, false
	elseif k == "stamps" then
		return f.stamps, false
	elseif k == "missions" then
		return if f.mission then 1 else 0, false
	elseif k == "wins" then
		return if f.won then 1 else 0, false
	elseif k == "brutal_wins" then
		return if f.won and f.mode == "solo2" then 1 else 0, false
	elseif k == "top3" then
		return if f.top3 then 1 else 0, false
	elseif k == "land" then
		return f.land, true
	elseif k == "alive" then
		return math.floor(f.minutes), true
	end
	return 0, false
end

--- Progress `cur` of challenge `d` after fact `f` (never over its goal).
function Daily.after(d: Def, cur: number, f: Fact): number
	local g, best = Daily.gain(d, f)
	local v = if best then math.max(cur, g) else cur + g
	return math.clamp(math.floor(v), 0, d.goal)
end

--- A clean daily record (anything else in `v` is dropped): { day, n = { a, b, c } }, or nil.
function Daily.clean(v: any): { day: number, n: { number } }?
	if type(v) ~= "table" or type(v.day) ~= "number" or v.day ~= v.day or type(v.n) ~= "table" then
		return nil
	end
	local n = {}
	for i = 1, Daily.SLOTS do
		n[i] = int(v.n[i], 1000000)
	end
	return { day = math.floor(v.day), n = n }
end

--- Day `day`'s progress of the three in a (clean) daily record: zeros when the record is of another day.
function Daily.progress(d: any, day: number): { number }
	if type(d) ~= "table" or d.day ~= day or type(d.n) ~= "table" then
		return { 0, 0, 0 }
	end
	return { d.n[1] or 0, d.n[2] or 0, d.n[3] or 0 }
end

--- Counts fact `f` into record `rec` (it gets rec.daily for day `day`, a new one for a new day). Returns
--- the slots it made complete ({ slot }) and whether anything changed.
function Daily.count(rec: any, day: number, f: Fact): ({ number }, boolean)
	local cur = Daily.progress(rec.daily, day)
	local defs = Daily.pick(day)
	local done: { number } = {}
	local changed = false
	for i, d in defs do
		local was = cur[i]
		if was < d.goal then
			local now = Daily.after(d, was, f)
			if now ~= was then
				cur[i] = now
				changed = true
				if now >= d.goal then
					table.insert(done, i)
				end
			end
		end
	end
	if changed then
		rec.daily = { day = day, n = cur }
	end
	return done, changed
end

--- Would fact `f` move any of day `day`'s challenges on from `n` (the progress the caller knows)?
function Daily.moves(n: { number }, day: number, f: Fact): boolean
	for i, d in Daily.pick(day) do
		local was = n[i] or 0
		if was < d.goal and Daily.after(d, was, f) ~= was then
			return true
		end
	end
	return false
end

-- =============================================================================================
-- Paying (claims and the streak)
-- =============================================================================================

function Daily.claim_key(day: number, slot: number): string
	return "daily:" .. Daily.date(day) .. ":" .. tostring(slot)
end

local function streak_prefix(day: number): string
	return "streak:" .. Daily.date(day) .. ":"
end

--- The streak's day claimed on `day` (1..7) in a paid-key set, or nil.
local function streak_on(paid: { [string]: boolean }, day: number): number?
	local pre = streak_prefix(day)
	local n = #pre
	for k in paid do
		if string.sub(k, 1, n) == pre then
			local v = tonumber(string.sub(k, n + 1))
			if v ~= nil then
				return math.clamp(math.floor(v), 1, Daily.STREAK_DAYS)
			end
		end
	end
	return nil
end

--- The streak on `day`: (the day of the strip claimed today or nil, the day a claim today gives:
--- yesterday's + 1 after a claim yesterday, else 1; after 7 a new strip starts at 1).
function Daily.streak(paid: any, day: number): (number?, number)
	local p = if type(paid) == "table" then paid else {}
	local today = streak_on(p, day)
	local y = streak_on(p, day - 1)
	local nxt = if y ~= nil then (y % Daily.STREAK_DAYS) + 1 else 1
	return today, today or nxt
end

--- Claims challenge `slot` of `day` in record `rec` (sets its paid key). The reward { key, label, stars,
--- slot } or nil: not complete, already paid, no such slot.
function Daily.claim(rec: any, day: number, slot: any): any
	local s = tonumber(slot)
	if s == nil or s ~= math.floor(s) or s < 1 or s > Daily.SLOTS then
		return nil
	end
	local d = Daily.pick(day)[s]
	if Daily.progress(rec.daily, day)[s] < d.goal then
		return nil
	end
	local key = Daily.claim_key(day, s)
	if rec.paid[key] then
		return nil
	end
	rec.paid[key] = true
	return { key = key, label = d.text, stars = d.stars, slot = s, id = d.id }
end

--- Claims `day`'s streak in record `rec` (sets its paid key). The reward { key, label, stars, streak }
--- or nil: claimed already today.
function Daily.claim_streak(rec: any, day: number): any
	local today, nxt = Daily.streak(rec.paid, day)
	if today ~= nil then
		return nil
	end
	local key = streak_prefix(day) .. tostring(nxt)
	rec.paid[key] = true
	return { key = key, label = "Day " .. tostring(nxt) .. " streak", stars = Daily.STREAK[nxt], streak = nxt }
end

--- Drops the daily and streak paid keys of days before `day` - KEEP_DAYS.
function Daily.prune(paid: { [string]: boolean }, day: number)
	local cutoff = Daily.date(day - Daily.KEEP_DAYS)
	local drop: { string } = {}
	for k in paid do
		local kind, date = string.match(k, "^(%a+):(%d%d%d%d%-%d%d%-%d%d):")
		if (kind == "daily" or kind == "streak") and date ~= nil and date < cutoff then
			table.insert(drop, k)
		end
	end
	for _, k in drop do
		paid[k] = nil
	end
end

-- =============================================================================================
-- What the client is told (server/Progress's payload, OP.PROGRESS `daily`)
-- =============================================================================================

--- { day, left = seconds to the next day, n = { a, b, c }, claimed = { bool x3 }, streak = { day = 1..7,
--- claimed } } for record `rec` on `day` at unix time `t`.
function Daily.state(rec: any, day: number, t: number): any
	local paid = if type(rec.paid) == "table" then rec.paid else {}
	local claimed = {}
	for i = 1, Daily.SLOTS do
		claimed[i] = paid[Daily.claim_key(day, i)] == true
	end
	local today, pos = Daily.streak(paid, day)
	return {
		day = day,
		left = Daily.left(t),
		n = Daily.progress(rec.daily, day),
		claimed = claimed,
		streak = { day = pos, claimed = today ~= nil },
	}
end

--- The client's state for the next day once `s` (a state above) runs out: new challenges, nothing done,
--- the streak's next day (or day 1 when today's was not claimed).
function Daily.roll(s: any): any
	local st = if type(s.streak) == "table" then s.streak else { day = 1, claimed = false }
	local pos = if st.claimed then ((tonumber(st.day) or 1) % Daily.STREAK_DAYS) + 1 else 1
	return {
		day = (tonumber(s.day) or 0) + 1,
		left = Daily.DAY_S,
		n = { 0, 0, 0 },
		claimed = { false, false, false },
		streak = { day = pos, claimed = false },
	}
end

--- How many presses wait in state `s`: complete challenges not claimed, plus today's streak.
function Daily.claimable(s: any): number
	if type(s) ~= "table" or type(s.n) ~= "table" then
		return 0
	end
	local c = 0
	for i, d in Daily.pick(s.day) do
		if (s.n[i] or 0) >= d.goal and not (type(s.claimed) == "table" and s.claimed[i]) then
			c += 1
		end
	end
	if type(s.streak) == "table" and not s.streak.claimed then
		c += 1
	end
	return c
end

return Daily
