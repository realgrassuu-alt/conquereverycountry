--!strict
-- This fork: what a player keeps between matches that upstream RoWorld does not have.
--   * Passport stamps (shared/Data/Passport): every country the player has conquered, in any match
--   * Campaign stars (shared/Data/Campaign): the best result of each story mission
--   * Daily challenges and the login streak (shared/Data/Daily, 2026-12-04)
-- and the Stars their milestones pay, once each.
--
-- The record lives in a DataStore of its own, one key per player:
--   { stamps = { [CODE] = true }, campaign = { [level_id] = stars }, paid = { [milestone key] = true },
--     daily = { day, n = { a, b, c } }? }
-- (Daily: today's progress of the three challenges in `daily`; a claimed challenge and a claimed streak
-- day are paid keys, "daily:2026-12-04:2" / "streak:2026-12-04:3", so they are paid once like the rest.)
-- Every write is an UpdateAsync that MERGES into what the store holds (stamps and paid keys are unions,
-- a mission keeps its best stars), so two servers writing the same player, or a write that lands after
-- the player has moved to a match server, can never take anything away: no session lock is needed, and
-- nothing here rides the purchase record's handoff. A milestone's Stars are paid by the server whose
-- write added its key, so they are paid once.
--
-- Where the facts come from (server/Rewards calls Progress.result for every paid match):
--   * a public match: this server measured it (Stars.Tracker), its `codes` are taken as they are
--   * a solo match: the client's word, like its Stars. `codes` went through Stars.sanitize (never more
--     than its conquests), and here no more than STAMPS_FLOOR + STAMPS_PER_MIN x the real minutes the
--     match lasted on this server's clock are taken from one report. A mission's claim goes through
--     CampaignOps.sanitize (round 5: its stars capped by the bonus objectives it says were done, a par
--     bonus by its minutes; an older claim without them: Campaign.sanitize, par-time stars), must be
--     for a mission the record has unlocked, and is refused when the match
--     lasted under MISSION_MIN_MINUTES of real time (a made-up win costs at least the wait). Its stars
--     are not rated again on the real time: a player who paused to read the story would lose them.
--
--   Progress.configure(deps)   { datastore, send = fn(player, payload), add_stars = fn(player, n) ->
--                                (ok, balance), log?, warn?, on_stamps? = fn(player, new, total),
--                                on_mission? = fn(player, level_id, stars, stars_before),
--                                on_daily? = fn(player, what, value, detail), time? = fn() -> unix s,
--                                on_campaign? = fn(player) }
--                                (on_*: analytics, told after a write stored something new;
--                                on_campaign: round 5, the record's missions were read or a mission
--                                got better: the campaign units it unlocks may have changed)
--   Progress.load(player)      read the record (join; yields) and send it
--   Progress.send(player)      send the record again (HELLO), if it has been read
--   Progress.result(player, result, real_minutes?, report?, mode?)   a match's result (yields)
--   Progress.stamp(player, codes) -> { CODE } new ones        (yields)
--   Progress.mission(player, claim, real_minutes?) -> stars kept   (yields)
--   Progress.campaign(player) -> { [id] = stars }?   the record's missions (nil until it is read)
--   Progress.daily(player, what, slot?)   OP.DAILY: "claim" a challenge (slot 1..3), "streak", "sync"
--   Progress.release(player)   PlayerRemoving
-- The payload (OP.PROGRESS): { stamps = { CODE }, campaign = { [id] = stars }, new_stamps = { CODE }?,
--   rewards = { { key, label, stars } }?, daily = Daily.state(...)? }.
local IS_ROBLOX = typeof(game) == "Instance"

local Progress = {}

Progress.STORE = "progress_v1"
--- A solo report's stamps: this many, plus this many for each real minute the match lasted.
Progress.STAMPS_FLOOR = 2
Progress.STAMPS_PER_MIN = 4
--- A won mission is taken only from a solo match that lasted this long on the server's clock.
Progress.MISSION_MIN_MINUTES = 1.0
--- Tries of a read or a write before giving up (the gate in front of the store already retries
--- throttled requests: these are for other failures).
Progress.TRIES = 3
Progress.RETRY_S = 2

type Record = {
	stamps: { [string]: boolean },
	campaign: { [string]: number },
	paid: { [string]: boolean },
	daily: { day: number, n: { number } }?,
}

--- (Daily) Studio's dev `daily day +1`: days added to the server's real UTC day.
Progress.day_offset = 0

local deps: { [string]: any } = {}
local records: { [any]: Record } = {}
local present: { [any]: boolean } = {}

--- shared/Data/<name>, or nil while it does not load (the game runs without the feature then).
local _data: { [string]: any } = {}
local function data(name: string): any
	local m = _data[name]
	if m == nil then
		local ok, mod = pcall(function(): any
			if IS_ROBLOX then
				local rs = (game :: any):GetService("ReplicatedStorage")
				return (require :: any)(rs:WaitForChild("Airfront").Data:FindFirstChild(name))
			end
			return (require :: any)("../shared/Data/" .. name)
		end)
		m = if ok and type(mod) == "table" then mod else false
		_data[name] = m
		if m == false and deps.warn then
			deps.warn("[Progress] Data/" .. name .. " did not load: " .. tostring(mod))
		end
	end
	return if m then m else nil
end

function Progress.configure(d: { [string]: any })
	for k, v in d do
		deps[k] = v
	end
end

--- Tests: forget everyone and every module.
function Progress.reset()
	table.clear(records)
	table.clear(present)
	table.clear(_data)
end

local function key_of(player: any): string
	return "u" .. tostring(player.UserId)
end

--- A stored value made safe to use (anything else in it is dropped).
local function clean(v: any): Record
	local r: Record = { stamps = {}, campaign = {}, paid = {} }
	if type(v) ~= "table" then
		return r
	end
	if type(v.stamps) == "table" then
		for code, on in v.stamps do
			if type(code) == "string" and on == true then
				r.stamps[code] = true
			end
		end
	end
	if type(v.campaign) == "table" then
		for id, s in v.campaign do
			if type(id) == "string" and type(s) == "number" and s >= 1 then
				r.campaign[id] = math.clamp(math.floor(s), 1, 3)
			end
		end
	end
	if type(v.paid) == "table" then
		for k, on in v.paid do
			if type(k) == "string" and on == true then
				r.paid[k] = true
			end
		end
	end
	-- (Daily) today's progress of the three challenges; kept here, not by Data/Daily, so a record is
	-- never written without it while that module does not load
	local d = v.daily
	if type(d) == "table" and type(d.day) == "number" and d.day == d.day and type(d.n) == "table" then
		local n = {}
		for i = 1, 3 do
			local x = d.n[i]
			n[i] = if type(x) == "number" and x == x then math.clamp(math.floor(x), 0, 1000000) else 0
		end
		r.daily = { day = math.floor(d.day), n = n }
	end
	return r
end

--- (Daily) Unix time on this server, and the UTC day the challenges count in (dev: shifted).
local function unix_now(): number
	local t = if deps.time then tonumber(deps.time()) else nil
	return t or os.time()
end
local function today(): number
	local Daily = data("Daily")
	return (if Daily ~= nil then Daily.day(unix_now()) else math.floor(unix_now() / 86400)) + Progress.day_offset
end
Progress.today = today

local function payload_of(r: Record, new_stamps: { string }?, rewards: { any }?): any
	local list = {}
	for code in r.stamps do
		table.insert(list, code)
	end
	table.sort(list)
	local camp = {}
	for id, s in r.campaign do
		camp[id] = s
	end
	-- (Daily) today's challenges, what is claimed, the streak
	local Daily = data("Daily")
	local daily = nil
	if Daily ~= nil then
		local ok, st = pcall(Daily.state, r, today(), unix_now())
		daily = if ok then st else nil
	end
	return {
		stamps = list,
		campaign = camp,
		new_stamps = if new_stamps ~= nil and #new_stamps > 0 then new_stamps else nil,
		rewards = if rewards ~= nil and #rewards > 0 then rewards else nil,
		daily = daily,
	}
end

local function push(player: any, r: Record, new_stamps: { string }?, rewards: { any }?)
	if deps.send and present[player] then
		pcall(deps.send, player, payload_of(r, new_stamps, rewards))
	end
end

local function wait_s(s: number)
	if IS_ROBLOX then
		task.wait(s)
	end
end

--- After every try of a join's read failed, the record is read again this often, this many times, while
--- the player stays (Roblox only): a store outage at join must not leave their Passport and Campaign
--- empty for the whole session (a write in between brings the record too, and ends the retries).
Progress.LOAD_RETRY_S = 20
Progress.LOAD_RETRIES = 15

--- One read of the record. True when it is in (or the player left: nothing more to do).
local function read(player: any, store: any): (boolean, any)
	local ok, v = pcall(store.GetAsync, store, key_of(player))
	if not present[player] then
		return true, nil
	end
	if not ok then
		return false, v
	end
	-- (a write of this server may have landed first: keep whichever knows more)
	local got = clean(v)
	local have = records[player]
	if have ~= nil then
		for code in have.stamps do
			got.stamps[code] = true
		end
		for id, s in have.campaign do
			got.campaign[id] = math.max(got.campaign[id] or 0, s)
		end
		for k in have.paid do
			got.paid[k] = true
		end
		-- (Daily: the later day's progress; the same day: the most of each)
		local hd, gd = have.daily, got.daily
		if hd ~= nil and (gd == nil or hd.day > gd.day) then
			got.daily = { day = hd.day, n = table.clone(hd.n) }
		elseif hd ~= nil and gd ~= nil and hd.day == gd.day then
			for i = 1, 3 do
				gd.n[i] = math.max(gd.n[i] or 0, hd.n[i] or 0)
			end
		end
	end
	records[player] = got
	push(player, got)
	if deps.on_campaign then
		pcall(deps.on_campaign, player)
	end
	return true, nil
end

function Progress.load(player: any)
	present[player] = true
	local store = deps.datastore
	if store == nil then
		return
	end
	for try = 1, Progress.TRIES do
		local done, err = read(player, store)
		if done then
			return
		end
		if try < Progress.TRIES then
			wait_s(Progress.RETRY_S)
		elseif deps.warn then
			deps.warn("[Progress] could not read " .. key_of(player) .. ": " .. tostring(err))
		end
	end
	if IS_ROBLOX then
		task.spawn(function()
			for _ = 1, Progress.LOAD_RETRIES do
				task.wait(Progress.LOAD_RETRY_S)
				if not present[player] or records[player] ~= nil then
					return
				end
				if read(player, store) then
					return
				end
			end
		end)
	end
end

function Progress.send(player: any)
	present[player] = true
	local r = records[player]
	if r ~= nil then
		push(player, r)
	end
end

function Progress.release(player: any)
	present[player] = nil
	records[player] = nil
end

--- (round 5) The record's missions ({ [id] = stars }, a copy), nil until the record has been read:
--- the campaign units they unlock ride every match's unlock bits (ServerMain).
function Progress.campaign(player: any): { [string]: number }?
	local r = records[player]
	return if r ~= nil then table.clone(r.campaign) else nil
end

--- One merged write. `change(rec)` edits a clean copy of the stored record and returns the rewards
--- it earned ({ { key, label, stars } }, their keys already set in rec.paid) or nil for "nothing to
--- write". It may run more than once (UpdateAsync retries): it must only read its upvalues.
local function write(player: any, change: (Record) -> { any }?): (Record?, { any })
	local store = deps.datastore
	if store == nil then
		return nil, {}
	end
	local rewards: { any } = {}
	local out: Record? = nil
	for try = 1, Progress.TRIES do
		local ok, err = pcall(store.UpdateAsync, store, key_of(player), function(old: any): any
			local rec = clean(old)
			local got = change(rec)
			if got == nil then
				out, rewards = rec, {}
				return nil -- (nothing new: no write)
			end
			out, rewards = rec, got
			return rec
		end)
		if ok then
			break
		end
		out = nil
		if try < Progress.TRIES then
			wait_s(Progress.RETRY_S)
		elseif deps.warn then
			deps.warn("[Progress] could not write " .. key_of(player) .. ": " .. tostring(err))
		end
	end
	if out == nil then
		return nil, {}
	end
	if present[player] then
		records[player] = out
	end
	-- the milestones this write reached: their Stars, once (their keys are in the stored record now)
	local total = 0
	for _, rw in rewards do
		total += rw.stars
	end
	if total > 0 and deps.add_stars then
		local ok, paid = pcall(deps.add_stars, player, total)
		if deps.log then
			deps.log(
				string.format(
					"[Progress] %s +%d Stars for %d milestone(s)%s",
					tostring(player.UserId),
					total,
					#rewards,
					if ok and paid then "" else " (NOT paid)"
				)
			)
		end
	end
	return out, rewards
end

--- Stamp countries. Returns the ones that were new.
function Progress.stamp(player: any, codes: any): ({ string }, { any }?)
	local Passport = data("Passport")
	if Passport == nil or type(codes) ~= "table" then
		return {}
	end
	local want: { string } = {}
	local seen: { [string]: boolean } = {}
	for _, c in codes do
		if type(c) == "string" then
			local code = string.upper(c)
			if not seen[code] and Passport.valid(code) then
				seen[code] = true
				table.insert(want, code)
			end
		end
	end
	if #want == 0 then
		return {}
	end
	-- (nothing new by this server's copy: no request at all)
	local have = records[player]
	if have ~= nil then
		local any_new = false
		for _, code in want do
			if not have.stamps[code] then
				any_new = true
				break
			end
		end
		if not any_new then
			return {}
		end
	end
	local new: { string } = {}
	local rec, rewards = write(player, function(r: Record): { any }?
		new = {}
		local before = table.clone(r.stamps)
		for _, code in want do
			if not r.stamps[code] then
				r.stamps[code] = true
				table.insert(new, code)
			end
		end
		if #new == 0 then
			return nil
		end
		local earned: { any } = {}
		local ok, list = pcall(Passport.rewards, before, r.stamps)
		if ok and type(list) == "table" then
			for _, m in list do
				if
					type(m) == "table"
					and type(m.key) == "string"
					and type(m.stars) == "number"
					and not r.paid["passport:" .. m.key]
				then
					r.paid["passport:" .. m.key] = true
					table.insert(earned, {
						key = "passport:" .. m.key,
						label = tostring(m.label or m.key),
						stars = math.max(0, math.floor(m.stars)),
					})
				end
			end
		end
		return earned
	end)
	if rec == nil then
		return {}
	end
	if #new > 0 then
		push(player, rec, new, rewards)
		if deps.on_stamps then
			local total = 0
			for _ in rec.stamps do
				total += 1
			end
			pcall(deps.on_stamps, player, #new, total)
		end
	end
	-- (a second value: the milestones this write paid, for Progress.result)
	return new, rewards
end

--- A story mission's result. Returns the stars the record now holds for it (0 = not taken).
function Progress.mission(player: any, claim: any, real_minutes: number?): (number, { any }?)
	local Campaign = data("Campaign")
	if Campaign == nil then
		return 0
	end
	-- (round 5) the bonus objectives' cap (CampaignOps); without it, Data/Campaign's par-time stars
	local Ops = data("CampaignOps")
	local ok, c = pcall(if Ops ~= nil then Ops.sanitize else Campaign.sanitize, claim)
	if not ok or type(c) ~= "table" or type(c.level) ~= "string" or c.won ~= true then
		return 0
	end
	local level = Campaign.get(c.level)
	if level == nil then
		return 0
	end
	local stars = math.clamp(math.floor(tonumber(c.stars) or 0), 0, 3)
	if real_minutes ~= nil and real_minutes < Progress.MISSION_MIN_MINUTES then
		return 0
	end
	if stars < 1 then
		return 0
	end
	local have = records[player]
	if have ~= nil and (have.campaign[c.level] or 0) >= stars then
		return have.campaign[c.level]
	end
	local kept = 0
	local before = 0
	local rec, rewards = write(player, function(r: Record): { any }?
		kept = r.campaign[c.level] or 0
		before = kept
		local open_ok, open = pcall(Campaign.unlocked, r.campaign, c.level)
		if not open_ok or open ~= true or kept >= stars then
			return nil
		end
		local earned: { any } = {}
		local pay_ok, pay = pcall(Campaign.reward, c.level, kept, stars)
		if pay_ok and type(pay) == "number" and pay > 0 then
			table.insert(earned, {
				key = "mission:" .. c.level,
				label = tostring(level.title or c.level),
				stars = math.floor(pay),
			})
		end
		r.campaign[c.level] = stars
		kept = stars
		return earned
	end)
	if rec == nil then
		return 0
	end
	push(player, rec, nil, rewards)
	if kept > before and deps.on_mission then
		pcall(deps.on_mission, player, c.level, kept, before)
	end
	if kept > before and before < 1 and deps.on_campaign then
		pcall(deps.on_campaign, player) -- (round 5: a first win may unlock a unit)
	end
	-- (a second value: the reward this write paid, for Progress.result)
	return kept, rewards
end

--- (Daily) Counts one match's fact (Data/Daily.fact) into today's challenges: one merged write, only
--- when it moves one of them. `carry`: the rewards this result's earlier writes paid, sent again with
--- this payload (the payload that arrives last must still name them: a mission's result panel,
--- UI/CampaignRun, reads its reward from ProgressStore.last_rewards). Nothing is paid here: a challenge
--- pays when it is claimed (Progress.daily).
local function count_daily(player: any, fact: any, carry: { any })
	local Daily = data("Daily")
	if Daily == nil then
		return
	end
	local day = today()
	-- (nothing of today's moves, by this server's copy: no request)
	local have = records[player]
	if have ~= nil then
		local ok, moves = pcall(Daily.moves, Daily.progress(have.daily, day), day, fact)
		if ok and not moves then
			return
		end
	end
	local done: { number } = {}
	local changed = false
	local rec = write(player, function(r: Record): { any }?
		local ok, d, c = pcall(Daily.count, r, day, fact)
		done = if ok and type(d) == "table" then d else {}
		changed = ok and c == true
		if not changed then
			return nil
		end
		pcall(Daily.prune, r.paid, day)
		return {}
	end)
	if rec == nil or not changed then
		return
	end
	push(player, rec, nil, carry)
	if deps.on_daily and #done > 0 then
		local defs = Daily.pick(day)
		for _, i in done do
			pcall(deps.on_daily, player, "done", 1, defs[i].id)
		end
	end
end

--- A match's result, as server/Rewards saw it: `result` is a Tracker's (public) or a sanitized solo
--- report; `real_minutes` and the raw `report` come with a solo match only; `mode` = "public" |
--- "solo0".."solo2" (the daily challenges' "public match", "win on Brutal").
function Progress.result(player: any, result: any, real_minutes: number?, report: any?, mode: string?)
	if type(result) ~= "table" then
		return
	end
	local carry: { any } = {}
	local new_stamps = 0
	local codes = result.codes
	if type(codes) == "table" and #codes > 0 then
		if real_minutes ~= nil then
			local limit = Progress.STAMPS_FLOOR + math.floor(math.max(0, real_minutes) * Progress.STAMPS_PER_MIN)
			if #codes > limit then
				codes = table.move(codes, 1, limit, 1, {})
			end
		end
		local new, rw = Progress.stamp(player, codes)
		new_stamps = #new
		for _, x in rw or {} do
			table.insert(carry, x)
		end
	end
	local mission_won = false
	if type(report) == "table" and type(report.campaign) == "table" then
		local kept, rw = Progress.mission(player, report.campaign, real_minutes)
		mission_won = kept > 0
		for _, x in rw or {} do
			table.insert(carry, x)
		end
	end
	-- (Daily) the day's three challenges count this match too
	local Daily = data("Daily")
	if Daily ~= nil then
		local ok, fact = pcall(Daily.fact, result, mode, real_minutes, { stamps = new_stamps, mission = mission_won })
		if ok then
			count_daily(player, fact, carry)
		end
	end
end

--- (Daily) OP.DAILY. `what`: "claim" (challenge `slot` 1..3 of today), "streak" (today's streak day) or
--- "sync" (send the record again: the client's day ran out). A claim is one merged write that sets its
--- paid key and is paid only by the write that set it, so never twice, whichever server writes. A refused
--- claim still sends the record back (the client's copy was behind).
function Progress.daily(player: any, what: any, slot: any)
	local Daily = data("Daily")
	if Daily == nil then
		return
	end
	if what == "sync" then
		Progress.send(player)
		return
	end
	if what ~= "claim" and what ~= "streak" then
		return
	end
	local day = today()
	local got: any = nil
	local rec, rewards = write(player, function(r: Record): { any }?
		got = nil
		local ok, rw
		if what == "streak" then
			ok, rw = pcall(Daily.claim_streak, r, day)
		else
			ok, rw = pcall(Daily.claim, r, day, slot)
		end
		if not ok or type(rw) ~= "table" then
			return nil
		end
		got = rw
		pcall(Daily.prune, r.paid, day)
		return { { key = rw.key, label = rw.label, stars = rw.stars } }
	end)
	if rec == nil then
		return
	end
	push(player, rec, nil, rewards)
	if got ~= nil and #rewards > 0 and deps.on_daily then
		if what == "streak" then
			pcall(deps.on_daily, player, "streak", got.streak, "day " .. tostring(got.streak))
		else
			pcall(deps.on_daily, player, "claimed", got.stars, got.id)
		end
	end
end

--- (Daily) Studio only (server/Dev/SessionDiag `daily ...`): "done <slot>" makes that challenge of today
--- complete, "streak <n>" makes yesterday's streak day n (0: none) and today's unclaimed, "reset" drops
--- today's progress and every daily / streak key, "status" says what the record holds. Yields.
function Progress.daily_dev(player: any, op: string, arg: any): string
	local Daily = data("Daily")
	if Daily == nil then
		return "no Data/Daily"
	end
	local day = today()
	if op ~= "status" then
		write(player, function(r: Record): { any }?
			if op == "done" then
				local s = math.clamp(math.floor(tonumber(arg) or 1), 1, Daily.SLOTS)
				local n = Daily.progress(r.daily, day)
				n[s] = Daily.pick(day)[s].goal
				r.daily = { day = day, n = n }
			elseif op == "reset" or op == "streak" then
				local drop = {}
				for k in r.paid do
					local kind = string.match(k, "^(%a+):")
					if kind == "streak" or (op == "reset" and kind == "daily") then
						table.insert(drop, k)
					end
				end
				for _, k in drop do
					r.paid[k] = nil
				end
				if op == "reset" then
					r.daily = nil
				end
				local n = math.floor(tonumber(arg) or 0)
				if op == "streak" and n >= 1 then
					r.paid["streak:" .. Daily.date(day - 1) .. ":" .. tostring(math.clamp(n, 1, Daily.STREAK_DAYS))] = true
				end
			else
				return nil
			end
			return {}
		end)
		Progress.send(player)
	end
	local r = records[player]
	if r == nil then
		return "no record"
	end
	local st = Daily.state(r, day, unix_now())
	local parts = {}
	for i, d in Daily.pick(day) do
		table.insert(
			parts,
			string.format("%d %s %d/%d%s", i, d.id, st.n[i], d.goal, if st.claimed[i] then " paid" else "")
		)
	end
	return string.format(
		"%s (+%d) | %s | streak day %d%s | left %ds",
		Daily.date(day),
		Progress.day_offset,
		table.concat(parts, ", "),
		st.streak.day,
		if st.streak.claimed then " claimed" else "",
		st.left
	)
end

return Progress
