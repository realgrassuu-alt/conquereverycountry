--!strict
-- (this fork, round 4: the owner, "overal make more fun") The rules of a match's hype moments, pure:
-- when a moment fires, what it says, how long it stays and which one waits. UI/Hype draws them and
-- feeds this the facts (a clock, the conquests, the land, the rank); nothing here reads the game or
-- Roblox, so tests/hype.luau runs it in Lune.
--
-- The moments (one card on screen at a time, a card of the top centre column):
--   conquer   the player's own nation ended a nation or a player (never a tribe: they fall all the time
--             early on): "Conquered! / Brazil". Two within STREAK_S: "Double conquest!", three or more:
--             "Blitz!" with a "x3" chip. A new passport stamp rides on the same card (`sub`), so one
--             conquest is one moment, not a conquest card and a stamp toast.
--   land      the first time the player holds 10 / 25 / 50% of the map's land (the win is at 80%).
--             Not in a campaign mission (its goal pill and radio already talk about the land).
--   rank      the player climbs to #1 of the leaderboard (with rivals left, after the first seconds,
--             held a moment); later regains say "Back to #1!", at most once per RANK_AGAIN_S.
--   comeback  the land is back near its best after the player lost half of it.
-- And a signal that is not a card: `danger` (a nuke aimed at the player: the screen's edges pulse red
-- once, on top of upstream's red alert banner and alarm, at most once per DANGER_GAP_S).
--
-- API (all times in seconds, any clock that only goes up):
--   HypeRules.new() -> State                    one per match
--   HypeRules.rebase(st, share)                 a new nation (a takeover, a match joined under way):
--                                               what it already holds is not told
--   HypeRules.conquest(st, now, victims) -> Moment?   victims = { { id, name, stamp? } } fallen at once
--   HypeRules.sample(st, now, facts) -> { Moment }    facts = { share, rank, rivals, play_s, mission?, win? }
--   HypeRules.danger(st, now, incoming) -> boolean     true: pulse now
--   HypeRules.push(st, now, m) -> { Moment }          queue it; returns the moments that had to go
--   HypeRules.next(st, now) -> (Moment?, { Moment })  the next to show; the stale ones dropped
--   HypeRules.hold(m, waiting) -> seconds             how long `m` stays (shorter while others wait)
--   HypeRules.merge(a, b) -> Moment                   two conquests as one card (b the newer)
--   HypeRules.short(name, max?) -> string             a name cut for a card
-- A dropped moment that carries a passport stamp (`keep`) is the caller's to show some other way
-- (UI/Hype hands its stamps back to UI/StampToast): `next` never drops one for being old.

local HypeRules = {}

--- Conquests this close together (seconds, sliding window) make a streak; its sizes.
HypeRules.STREAK_S = 45.0
HypeRules.DOUBLE = 2
HypeRules.BLITZ = 3
--- Land milestones: shares of the map's land (the match is won at 80%).
HypeRules.LAND = { 0.10, 0.25, 0.50 }
HypeRules.WIN = 0.80
--- #1: at least this many other nations hold land, this far into play, held this long; told again
--- (after losing it) at most this often.
HypeRules.RANK_MIN_RIVALS = 3
HypeRules.RANK_MIN_PLAY_S = 30.0
HypeRules.RANK_HOLD_S = 2.0
HypeRules.RANK_AGAIN_S = 90.0
--- Comeback: a best of at least this share; armed once the land falls to DIP of it, told when it is
--- back to BACK of it; again at most this often.
HypeRules.COMEBACK_MIN_PEAK = 0.04
HypeRules.COMEBACK_DIP = 0.5
HypeRules.COMEBACK_BACK = 0.9
HypeRules.COMEBACK_AGAIN_S = 120.0
--- The danger pulse at most this often (a MIRV's hundreds of warheads are one pulse).
HypeRules.DANGER_GAP_S = 20.0
--- The queue: at most this many wait; one that waited this long goes (unless it carries a stamp).
HypeRules.QUEUE_MAX = 3
HypeRules.STALE_S = 8.0
--- Seconds on screen (HOLD_BUSY at most while others wait), the gap between two cards.
HypeRules.HOLD = { conquer = 2.4, land = 2.8, rank = 2.4, comeback = 2.4 }
HypeRules.HOLD_DEFAULT = 2.4
HypeRules.HOLD_BUSY = 1.5
HypeRules.GAP_S = 0.25
--- Which shows first when several wait (higher first; equal: the older first).
HypeRules.PRIORITY = { conquer = 4, land = 3, rank = 2, comeback = 1 }
--- The most characters of a name on a card.
HypeRules.NAME_MAX = 22

export type Stamp = { code: string, count: number, total: number }
export type Victim = { id: number, name: string, stamp: Stamp? }
export type Moment = {
	kind: string,
	--- the small coloured line over the big one, the big line, the line under it (nil: none)
	head: string,
	line: string,
	sub: string?,
	--- conquer: the conquests in the window (this one included) and who fell (newest first)
	streak: number?,
	victims: { Victim }?,
	--- land: the milestone (25 for 25%); rank: true for a regain
	pct: number?,
	again: boolean?,
	--- when it was made; true: never dropped for age (a passport stamp rides on it)
	at: number,
	keep: boolean?,
}
export type State = {
	conquests: { number },
	land_told: { [number]: boolean },
	top_since: number?,
	top_told: boolean,
	rank_told_at: number?,
	peak: number,
	dipped: boolean,
	comeback_at: number?,
	danger_on: boolean,
	danger_at: number?,
	queue: { Moment },
}

function HypeRules.new(): State
	return {
		conquests = {},
		land_told = {},
		top_since = nil,
		top_told = false,
		rank_told_at = nil,
		peak = 0.0,
		dipped = false,
		comeback_at = nil,
		danger_on = false,
		danger_at = nil,
		queue = {},
	}
end

--- A new nation under the player (a takeover, a match joined under way): the milestones it already
--- holds are not told, its best is where it stands, #1 has to be climbed to again.
function HypeRules.rebase(st: State, share: number)
	for i, th in HypeRules.LAND do
		if share >= th then
			st.land_told[i] = true
		end
	end
	st.peak = share
	st.dipped = false
	st.top_since = nil
	st.top_told = false
end

--- `name` cut to `max` characters (UTF-8 aware), ".." at the end when it was cut.
function HypeRules.short(name: string, max: number?): string
	local m = max or HypeRules.NAME_MAX
	local n = utf8.len(name)
	if n == nil then
		-- (not valid UTF-8: bytes)
		return if #name > m then string.sub(name, 1, m - 2) .. ".." else name
	end
	if n <= m then
		return name
	end
	local cut = utf8.offset(name, m - 1)
	return string.sub(name, 1, (cut or (m - 1)) - 1) .. ".."
end

--- "Brazil", "Brazil +2" (more fell with it).
local function who(victims: { Victim }): string
	local first = victims[1]
	local name = HypeRules.short(if first ~= nil then first.name else "")
	if #victims > 1 then
		return string.format("%s +%d", name, #victims - 1)
	end
	return name
end

--- The card's lines for a conquest of `victims` (newest first) as conquest number `streak` in the window.
function HypeRules.conquer_text(victims: { Victim }, streak: number): (string, string, string?)
	local name = who(victims)
	local head, line
	if streak >= HypeRules.BLITZ then
		head, line = name .. " conquered", "Blitz!"
	elseif streak >= HypeRules.DOUBLE then
		head, line = name .. " conquered", "Double conquest!"
	else
		head, line = "Conquered!", name
	end
	-- the passport: one stamp says its country's number; several, how many and the album's count
	local stamps, best, total = 0, 0, 0
	for _, v in victims do
		local s = v.stamp
		if s ~= nil then
			stamps += 1
			best = math.max(best, s.count)
			total = math.max(total, s.total)
		end
	end
	local sub = nil
	if stamps == 1 then
		sub = string.format("New passport stamp  %d / %d", best, total)
	elseif stamps > 1 then
		sub = string.format("+%d passport stamps  %d / %d", stamps, best, total)
	end
	return head, line, sub
end

local function has_stamp(victims: { Victim }): boolean
	for _, v in victims do
		if v.stamp ~= nil then
			return true
		end
	end
	return false
end

--- The player's nation ended `victims` (all at once: one card). Nil when there is nobody.
function HypeRules.conquest(st: State, now: number, victims: { Victim }): Moment?
	if #victims == 0 then
		return nil
	end
	local keep = {}
	for _, t in st.conquests do
		if now - t <= HypeRules.STREAK_S then
			table.insert(keep, t)
		end
	end
	for _ = 1, #victims do
		table.insert(keep, now)
	end
	st.conquests = keep
	local n = #keep
	local list = table.clone(victims)
	local head, line, sub = HypeRules.conquer_text(list, n)
	return {
		kind = "conquer",
		head = head,
		line = line,
		sub = sub,
		streak = n,
		victims = list,
		at = now,
		keep = has_stamp(list),
	}
end

--- Two conquests as one card (`a` waited, `b` came): the newer's streak, everyone who fell (b's first).
function HypeRules.merge(a: Moment, b: Moment): Moment
	local list = table.clone(b.victims or {})
	for _, v in a.victims or {} do
		table.insert(list, v)
	end
	local n = math.max(b.streak or 1, a.streak or 1)
	local head, line, sub = HypeRules.conquer_text(list, n)
	return {
		kind = "conquer",
		head = head,
		line = line,
		sub = sub,
		streak = n,
		victims = list,
		at = math.min(a.at, b.at),
		keep = has_stamp(list),
	}
end

local LAND_LINE = {
	[10] = "10% of the map!",
	[25] = "A quarter of the map!",
	[50] = "Half the map is yours!",
}

--- The facts of the moment (UI/Hype once a second while the player is alive in a match):
---   share   the player's share of the map's land (0..1)
---   rank    the player's place on the leaderboard (1 = most land; 0 = none)
---   rivals  how many other owners hold land
---   play_s  seconds of play so far
---   mission true while a campaign mission runs (no land milestones then)
---   win     the share that wins (HypeRules.WIN when nil)
--- Returns the moments it brings (land, then rank, then comeback; usually none).
function HypeRules.sample(st: State, now: number, facts: { [string]: any }): { Moment }
	local out: { Moment } = {}
	local share = tonumber(facts.share) or 0.0
	local rank = tonumber(facts.rank) or 0
	local rivals = tonumber(facts.rivals) or 0
	local play_s = tonumber(facts.play_s) or 0.0
	local win = tonumber(facts.win) or HypeRules.WIN
	-- land: the highest milestone newly reached (a jump over two tells the higher one)
	local best = nil
	for i, th in HypeRules.LAND do
		if share >= th and not st.land_told[i] then
			st.land_told[i] = true
			best = th
		end
	end
	if best ~= nil and facts.mission ~= true then
		local pct = math.floor(best * 100 + 0.5)
		table.insert(out, {
			kind = "land",
			head = "Your land",
			line = LAND_LINE[pct] or string.format("%d%% of the map!", pct),
			sub = string.format("Win at %d%%", math.floor(win * 100 + 0.5)),
			pct = pct,
			at = now,
		})
	end
	-- #1: held RANK_HOLD_S with rivals left and the first seconds gone; a regain inside RANK_AGAIN_S of
	-- the last one told is swallowed (not told later either)
	if rank == 1 and rivals >= HypeRules.RANK_MIN_RIVALS and play_s >= HypeRules.RANK_MIN_PLAY_S then
		if st.top_since == nil then
			st.top_since = now
		end
		if not st.top_told and now - (st.top_since :: number) >= HypeRules.RANK_HOLD_S then
			st.top_told = true
			local last = st.rank_told_at
			if last == nil or now - last >= HypeRules.RANK_AGAIN_S then
				st.rank_told_at = now
				table.insert(out, {
					kind = "rank",
					head = "Leaderboard",
					line = if last == nil then "You're #1!" else "Back to #1!",
					sub = "Biggest nation on the map",
					again = last ~= nil,
					at = now,
				})
			end
		end
	elseif rank ~= 1 then
		st.top_since = nil
		st.top_told = false
	end
	-- comeback: back to BACK of the best after falling to DIP of it
	if share > st.peak then
		st.peak = share
	end
	if st.peak >= HypeRules.COMEBACK_MIN_PEAK then
		if not st.dipped and share <= st.peak * HypeRules.COMEBACK_DIP then
			st.dipped = true
		elseif st.dipped and share >= st.peak * HypeRules.COMEBACK_BACK then
			st.dipped = false
			local last = st.comeback_at
			if last == nil or now - last >= HypeRules.COMEBACK_AGAIN_S then
				st.comeback_at = now
				table.insert(out, {
					kind = "comeback",
					head = "Your land is back",
					line = "Comeback!",
					sub = nil,
					at = now,
				})
			end
		end
	end
	return out
end

--- `incoming`: a nuke is aimed at the player right now. True on the moment it starts (and not within
--- DANGER_GAP_S of the last pulse).
function HypeRules.danger(st: State, now: number, incoming: boolean): boolean
	local was = st.danger_on
	st.danger_on = incoming
	if incoming and not was then
		local last = st.danger_at
		if last == nil or now - last >= HypeRules.DANGER_GAP_S then
			st.danger_at = now
			return true
		end
	end
	return false
end

local function prio(m: Moment): number
	return HypeRules.PRIORITY[m.kind] or 0
end

local function order(q: { Moment })
	table.sort(q, function(a: Moment, b: Moment): boolean
		local pa, pb = prio(a), prio(b)
		if pa ~= pb then
			return pa > pb
		end
		return a.at < b.at
	end)
end

--- Queues `m`: a conquest joins a conquest that waits (one card), a land / rank / comeback replaces one
--- of its kind that waits (the newer says more). Over QUEUE_MAX the lowest goes (a stamp's card last).
--- Returns the moments that had to go.
function HypeRules.push(st: State, _now: number, m: Moment): { Moment }
	local q = st.queue
	local placed = false
	for i, w in q do
		if w.kind == m.kind then
			q[i] = if m.kind == "conquer" then HypeRules.merge(w, m) else m
			placed = true
			break
		end
	end
	if not placed then
		table.insert(q, m)
	end
	order(q)
	local dropped: { Moment } = {}
	while #q > HypeRules.QUEUE_MAX do
		-- the last one that carries no stamp, else the last
		local k = #q
		for i = #q, 1, -1 do
			if not q[i].keep then
				k = i
				break
			end
		end
		table.insert(dropped, table.remove(q, k) :: Moment)
	end
	return dropped
end

--- The next moment to show (nil: none), and the ones that waited too long (STALE_S; never one with a
--- stamp).
function HypeRules.next(st: State, now: number): (Moment?, { Moment })
	local q = st.queue
	local dropped: { Moment } = {}
	for i = #q, 1, -1 do
		local m = q[i]
		if not m.keep and now - m.at > HypeRules.STALE_S then
			table.insert(dropped, 1, table.remove(q, i) :: Moment)
		end
	end
	return table.remove(q, 1), dropped
end

--- Seconds `m` stays on screen; `waiting`: how many wait behind it.
function HypeRules.hold(m: Moment, waiting: number): number
	local h = HypeRules.HOLD[m.kind] or HypeRules.HOLD_DEFAULT
	if waiting > 0 then
		h = math.min(h, HypeRules.HOLD_BUSY)
	end
	return h
end

return HypeRules
