--!strict
-- Stars: the currency a match pays, spent in the Arsenal (Data/Arsenal; 2026-10-04: an item is either
-- earned by playing or bought with Robux). The formula is Pixel Conquest's Money payout
-- (an average match pays an average seat about 1,000; about 3,300 an hour of play), line by line:
--
--   played     100                              not for a player who left early
--   survived   15 a minute alive
--   territory  30 x peak land in fair shares    (a share = the map's land / the nations and players)
--   conquests  54 a nation or player conquered  (tribes don't count: there are hundreds)
--   placed     14 a minute x place score        place score = (1 - (place - 1) / (field - 1))^2;
--                                               not for a player who left early
--   victory    18 a minute                      the winner
--
-- Every line is rounded to 5 (at least 5 when it pays at all). A player who never spawned gets
-- nothing. A solo match pays a share of this by difficulty (MODE_MULT: it runs on the player's own
-- device against the AI); 2x Stars (Data/Arsenal) doubles the total.
--
--   Stars.payout(result, mode, double) -> { lines = { { key, amount } }, total }
--   Stars.sanitize(report, real_minutes) -> result   a client's solo report, made safe
--   Stars.solo_cap(real_minutes)                     the most a solo match of that length may pay
--   Stars.Tracker.new(sim)                           follows a running Sim for its humans' results
--
-- This fork: a result also names the countries conquered, for the Country Passport (Data/Passport):
-- `codes`, upper-case ISO codes ("FR", "DE"), each once, of the nations among `kills` whose flag is a
-- country's (never a tribe, a player or a bot player). No payout reads it. The Tracker's `conquered`
-- Signal fires (owner_id, code) the moment a watched human conquers such a nation.
-- (this fork, daily challenges: Data/Daily) a result also counts `builds` (buildings placed, not
-- upgrades), `factories` (of those) and `nukes` (bombs launched). No payout reads them either.
local IS_ROBLOX = typeof(game) == "Instance"
local Core: any = if IS_ROBLOX then (game :: any):GetService("ReplicatedStorage"):WaitForChild("Airfront").Core else nil
local Defs: any = if IS_ROBLOX then require(Core.Defs) else require("../Core/Defs")
local Ev: any = if IS_ROBLOX then require(Core.Ev) else require("../Core/Ev")
local Signal: any = if IS_ROBLOX then require(Core.Signal) else require("../Core/Signal")
-- (this fork) Data/Passport says which country a nation's flag stamps. Stars loads without it (a
-- payout matters more than a stamp): then no result names a country.
local Passport: any = nil
do
	local ok, m = pcall(function(): any
		if IS_ROBLOX then
			return (require :: any)(Core.Parent.Data:FindFirstChild("Passport"))
		end
		return (require :: any)("./Passport")
	end)
	if ok and type(m) == "table" then
		Passport = m
	end
end

local Stars = {}

Stars.NAME = "Stars"
Stars.FLOOR = 100
Stars.PER_MINUTE = 15
Stars.PER_SHARE = 30
Stars.PER_KILL = 54
Stars.PLACE_RATE = 14
Stars.WIN_RATE = 18
Stars.QUANTUM = 5
--- What a mode pays of the formula. Solo runs on the player's device against the AI: Relaxed,
--- Standard, Brutal.
Stars.MODE_MULT = { public = 1.0, solo0 = 0.4, solo1 = 0.7, solo2 = 1.0 }
--- A solo match's result is the client's word: its Stars never exceed this much per real minute
--- (the server's clock) plus the floor. Generous for an honest fast win, a ceiling for a made-up one.
Stars.SOLO_CAP_PER_MIN = 220
--- The floor in that cap grows over this many real minutes (2026-11-13): paid in full from the start, a
--- client could start a match and claim its result at once, again and again, for the floor each time
--- (up to ~12,000 Stars a minute at the 2-a-second request cap).
Stars.SOLO_FLOOR_MIN = 1.0
--- Sanity bounds for a result.
Stars.MAX_MINUTES = 240
Stars.MAX_KILLS = 200
Stars.MAX_FIELD = 1024
--- (this fork) the most buildings / factories / bombs a report may name
Stars.MAX_BUILDS = 2000

Stars.LINES = { "played", "survived", "territory", "conquests", "placed", "victory" }
Stars.LABELS = {
	played = "Match played",
	survived = "Time survived",
	territory = "Land held",
	conquests = "Nations conquered",
	placed = "Final place",
	victory = "Victory",
	double = "2x Stars",
	general = "General +50%",
}

export type Result = {
	spawned: boolean,
	left: boolean,
	won: boolean,
	minutes: number,
	shares: number,
	kills: number,
	place: number,
	field: number,
	--- (this fork) the countries conquered, for the Passport: upper-case ISO codes, each once
	codes: { string }?,
	--- (this fork: daily challenges) buildings placed, factories among them, bombs launched
	builds: number?,
	factories: number?,
	nukes: number?,
}

local function quantum(x: number): number
	if x <= 0 then
		return 0
	end
	return math.max(Stars.QUANTUM, math.floor(x / Stars.QUANTUM + 0.5) * Stars.QUANTUM)
end

function Stars.place_score(place: number, field: number): number
	if field <= 1 then
		return 1
	end
	local s = math.clamp(1 - (place - 1) / (field - 1), 0, 1)
	return s * s
end

--- The Stars `r` pays in `mode` ("public" / "solo0".."solo2"); `double` = the player owns 2x Stars.
function Stars.payout(r: Result, mode: string?, double: boolean?): { lines: { { any } }, total: number }
	local lines: { { any } } = {}
	local total = 0
	if not r.spawned then
		return { lines = lines, total = 0 }
	end
	local mult = Stars.MODE_MULT[mode or "public"] or 1.0
	local minutes = math.clamp(r.minutes, 0, Stars.MAX_MINUTES)
	local function add(key: string, amount: number)
		local a = quantum(amount * mult)
		if a > 0 then
			table.insert(lines, { key, a })
			total += a
		end
	end
	if not r.left then
		add("played", Stars.FLOOR)
	end
	add("survived", Stars.PER_MINUTE * minutes)
	add("territory", Stars.PER_SHARE * math.max(r.shares, 0))
	add("conquests", Stars.PER_KILL * math.max(r.kills, 0))
	if not r.left then
		add("placed", Stars.PLACE_RATE * Stars.place_score(r.place, r.field) * minutes)
		if r.won then
			add("victory", Stars.WIN_RATE * minutes)
		end
	end
	if double and total > 0 then
		table.insert(lines, { "double", total })
		total *= 2
	end
	return { lines = lines, total = total }
end

--- The most a solo match that really lasted `real_minutes` may pay (before 2x Stars).
function Stars.solo_cap(real_minutes: number): number
	local m = math.max(real_minutes, 0)
	return math.floor(Stars.FLOOR * math.min(m / Stars.SOLO_FLOOR_MIN, 1) + Stars.SOLO_CAP_PER_MIN * m)
end

local function num(v: any, lo: number, hi: number): number
	if type(v) ~= "number" or v ~= v then
		return lo
	end
	return math.clamp(v, lo, hi)
end

--- (this fork) A report's `codes` made safe to handle: strings shaped like an upper-case ISO code
--- ("FR", "USA"), each once, in the order sent, and no more than `max` of them (the sanitized
--- conquests: a code is a conquered nation). Only the first MAX_KILLS slots of the list are read,
--- whatever else the client put there. Whether a code is a country is Data/Passport's word
--- (Passport.valid, asked by server/Progress): a well-formed code no map has stamps nothing.
local function clean_codes(v: any, max: number): { string }
	local out: { string } = {}
	if type(v) ~= "table" or max <= 0 then
		return out
	end
	local seen: { [string]: boolean } = {}
	for i = 1, Stars.MAX_KILLS do
		local c = rawget(v, i)
		if c == nil then
			break
		end
		if type(c) == "string" and #c <= 3 and string.match(c, "^%u%u%u?$") ~= nil and not seen[c] then
			seen[c] = true
			table.insert(out, c)
			if #out >= max then
				break
			end
		end
	end
	return out
end

--- A client's solo result made safe: every field typed and bounded, and no longer than the match
--- really lasted on the server's clock.
function Stars.sanitize(report: any, real_minutes: number): Result
	local rep = if type(report) == "table" then report else {}
	local field = math.floor(num(rep.field, 1, Stars.MAX_FIELD))
	local kills = math.floor(num(rep.kills, 0, math.min(field, Stars.MAX_KILLS)))
	return {
		spawned = rep.spawned == true,
		left = rep.left == true,
		won = rep.won == true and rep.left ~= true,
		minutes = num(rep.minutes, 0, math.min(Stars.MAX_MINUTES, math.max(real_minutes, 0))),
		shares = num(rep.shares, 0, field),
		kills = kills,
		place = math.floor(num(rep.place, 1, field)),
		field = field,
		codes = clean_codes(rep.codes, kills),
		-- (this fork: daily challenges; Data/Daily caps them again by real time)
		builds = math.floor(num(rep.builds, 0, Stars.MAX_BUILDS)),
		factories = math.floor(num(rep.factories, 0, Stars.MAX_BUILDS)),
		nukes = math.floor(num(rep.nukes, 0, Stars.MAX_BUILDS)),
	}
end

-- =============================================================================================
-- Tracker: a running Sim's results
-- =============================================================================================
-- Fed after every Sim step (step(delta.ev)): the peak land of each watched human, the nations and
-- players each one conquered, the order the field fell in. `field` = the nations and players that
-- took part (tribes are scenery).

local Tracker = {}
Tracker.__index = Tracker
Stars.Tracker = Tracker

local KIND_TRIBE = Defs.KIND_TRIBE
local KIND_NATION = Defs.KIND_NATION
local PHASE_PLAYING = Defs.PHASE_PLAYING
local PHASE_OVER = Defs.PHASE_OVER
local TICKS_PER_MINUTE = Defs.TICK_RATE * 60
local S_FACTORY = Defs.S_FACTORY

function Tracker.new(sim: any)
	local self = setmetatable({}, Tracker)
	self.sim = sim
	--- owner id -> { start, peak, kills, out_tick, place, codes, told }
	--- (this fork: codes = the countries this life conquered, in order, each once; told = the
	--- countries `conquered` has fired for, kept across a takeover)
	self.seats = {} :: { [number]: any }
	self.field = 0
	--- nations and players still standing
	self.live = 0
	self._counted = false
	--- (this fork) fires (owner_id, code) the moment a watched human conquers a nation whose flag is a
	--- Passport country: once a country for a player in a match, however many of its provinces fall
	--- and across a takeover (the client's "NEW COUNTRY" toast)
	self.conquered = Signal.new()
	--- nation name -> Passport code, from the map's manifest (made on first use: _code_of)
	self._nation_codes = nil :: { [string]: string }?
	return self
end

--- (this fork) The Passport code (Data/Passport) of the country owner `id` stands for, or nil: not a
--- nation (a tribe, a player, a bot player, a nation a player took over: all of another kind), or a
--- nation whose flag is no country's (Antarctica, a test map's).
--- A Sim keeps no flag per owner. A nation is one row of the map's manifest (WorldMap.nations:
--- { name, flag }) and carries that row's name (Sim._create_nations); no map has a name twice. So the
--- row is found by name, on every map (World and the regional ones alike) and whatever ids the
--- nations got (nation_limit plays a shuffled part of the manifest).
function Tracker._code_of(self: any, id: number): string?
	local sim = self.sim
	if Passport == nil or sim.o_kind[id] ~= KIND_NATION then
		return nil
	end
	local codes = self._nation_codes
	if codes == nil then
		local map = sim.map
		codes = Passport.nation_codes(if type(map) == "table" then map.nations else nil)
		self._nation_codes = codes
	end
	local names = sim.o_name
	local name = if type(names) == "table" then names[id] else nil
	return if type(name) == "string" then codes[name] else nil
end

--- Counts the field once the match is being played (nations and players with land).
function Tracker._count(self: any)
	local sim = self.sim
	if self._counted or sim.phase < PHASE_PLAYING then
		return
	end
	self._counted = true
	local n = 0
	for id = 1, sim.owner_total do
		if sim.o_kind[id] ~= KIND_TRIBE and sim.o_alive[id] == 1 and sim.o_spawned[id] == 1 then
			n += 1
		end
	end
	self.field = math.max(n, 1)
	self.live = n
	for _, seat in self.seats do
		seat.start = math.max(seat.start, sim.tick)
	end
end

--- Follow human `id` from now on (a second call keeps what it has).
function Tracker.watch(self: any, id: number)
	if id <= 0 or self.seats[id] ~= nil then
		return
	end
	local sim = self.sim
	self.seats[id] = {
		start = sim.tick,
		peak = sim.o_tiles[id] or 0,
		kills = 0,
		out_tick = nil,
		place = nil,
		codes = {},
		told = {},
		builds = 0,
		factories = 0,
		nukes = 0,
	}
	if self._counted and sim.o_spawned[id] ~= 1 then
		-- a late joiner makes the field one bigger once it lands (see step)
		self.seats[id].late = true
	end
end

function Tracker.unwatch(self: any, id: number)
	self.seats[id] = nil
end

--- A takeover: the player who was `old` commands `new` from now on — a new life, counted from here
--- (the land it starts with is not the player's doing: the peak starts at 0 above it).
function Tracker.adopt(self: any, old: number, new: number)
	-- (this fork) the new life's countries start empty like its conquests, but the player was told of
	-- the old life's already
	local was = self.seats[old]
	self.seats[old] = nil
	local sim = self.sim
	self.seats[new] = {
		start = sim.tick,
		peak = 0,
		base = sim.o_tiles[new] or 0,
		kills = 0,
		out_tick = nil,
		place = nil,
		codes = {},
		told = if was ~= nil then was.told else {},
		builds = 0,
		factories = 0,
		nukes = 0,
	}
end

--- After every Sim step, with the step's events.
function Tracker.step(self: any, events: { { any } }?)
	local sim = self.sim
	self:_count()
	if not self._counted then
		return
	end
	local o_tiles = sim.o_tiles
	for id, seat in self.seats do
		if seat.late and sim.o_spawned[id] == 1 then
			seat.late = nil
			seat.start = sim.tick
			self.field += 1
			self.live += 1
		end
		local t = (o_tiles[id] or 0) - (seat.base or 0)
		if t > seat.peak then
			seat.peak = t
		end
	end
	if events == nil then
		return
	end
	for _, e in events do
		if e[1] == Ev.OWNER_OUT then
			local id, killer = e[2], e[3]
			if sim.o_kind[id] ~= KIND_TRIBE then
				local seat = self.seats[id]
				if seat ~= nil and seat.out_tick == nil then
					seat.out_tick = sim.tick
					seat.place = math.max(self.live, 1)
				end
				self.live = math.max(self.live - 1, 0)
				local ks = self.seats[killer]
				if ks ~= nil and killer ~= id then
					ks.kills += 1
					-- (this fork) the country that was, for the Passport: at most one a conquest, so
					-- never more of them than conquests
					local code = self:_code_of(id)
					if code ~= nil and table.find(ks.codes, code) == nil then
						table.insert(ks.codes, code)
						if not ks.told[code] then
							ks.told[code] = true
							self.conquered:Fire(killer, code)
						end
					end
				end
			end
		elseif e[1] == Ev.STRUCT_ADD then
			-- (this fork: daily challenges) a building placed: { sid, kind, owner, tile }
			local seat = self.seats[e[4]]
			if seat ~= nil and seat.builds ~= nil then
				seat.builds += 1
				if e[3] == S_FACTORY then
					seat.factories += 1
				end
			end
		elseif e[1] == Ev.NUKE then
			-- (this fork: daily challenges) a bomb launched: { uid, kind, owner, ... }
			local seat = self.seats[e[4]]
			if seat ~= nil and seat.nukes ~= nil then
				seat.nukes += 1
			end
		end
	end
end

--- True once `id`'s result is final (it fell, or the match is over).
function Tracker.final(self: any, id: number): boolean
	local seat = self.seats[id]
	return seat ~= nil and (seat.out_tick ~= nil or self.sim.phase == PHASE_OVER)
end

--- `id`'s result so far; `left` = the player is leaving a match that goes on.
function Tracker.result(self: any, id: number, left: boolean?): Result
	local sim = self.sim
	local seat = self.seats[id]
	if seat == nil or not self._counted or sim.o_spawned[id] ~= 1 then
		return {
			spawned = false,
			left = left == true,
			won = false,
			minutes = 0,
			shares = 0,
			kills = 0,
			place = 1,
			field = 1,
			codes = {},
		}
	end
	local field = math.max(self.field, 1)
	local place = seat.place
	if place == nil then
		-- still standing: ranked by land among the nations and players still standing
		place = 1
		local mine = sim.o_tiles[id] or 0
		for o = 1, sim.owner_total do
			if o ~= id and sim.o_kind[o] ~= KIND_TRIBE and sim.o_alive[o] == 1 and (sim.o_tiles[o] or 0) > mine then
				place += 1
			end
		end
	end
	local land = if sim.map ~= nil then sim.map.land_count else 0
	local share = math.max(land, 1) / field
	local gone = left == true and seat.out_tick == nil and sim.phase ~= PHASE_OVER
	return {
		spawned = true,
		left = gone,
		-- (a team game: everyone on the winning team won)
		won = not gone
			and sim.phase == PHASE_OVER
			and (sim.winner == id or ((sim.winner_team or 0) ~= 0 and sim.o_team ~= nil and sim.o_team[id] == sim.winner_team)),
		minutes = math.max(0, (seat.out_tick or sim.tick) - seat.start) / TICKS_PER_MINUTE,
		shares = seat.peak / share,
		kills = seat.kills,
		place = math.min(place, field),
		field = field,
		-- (this fork; a copy: the seat's list goes on growing)
		codes = table.clone(seat.codes),
		-- (this fork: daily challenges)
		builds = seat.builds or 0,
		factories = seat.factories or 0,
		nukes = seat.nukes or 0,
	}
end

return Stars
