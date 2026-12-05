--!strict
-- This fork (round 5, 2026-12-04): what a story mission asks of the player beyond "hold N% of the map",
-- the unit a mission lends for its match, and what a first win gives. The owner: "make campaign levels
-- more fun/have more stuff you can do instead of playing normal and rewards for playing campaign such
-- as special unit etc".
--
-- Every mission (Data/Campaign LEVELS, by id) has:
--   main    ONE twist the player must complete to win (with the land goal), or must not fail
--   bonus   TWO bonus objectives: each one done at the moment of the win is one more star
--   lend?   Arsenal keys the mission's solo match plays with, for that match only (Session.start_solo
--           `opts.lend`; no record is touched)
--   reward? { unit = Arsenal key }: what the mission's FIRST win unlocks for good (act ends)
--   lines?  radio lines for the objectives (who = a CAST id the player has met by then)
--
-- STARS (the round 5 rule; replaces Data/Campaign's par-time stars for a new client): 1 for the win, +1
-- for each bonus objective done at the win. Where a mission has one real bonus, its other slot is "win
-- within N match minutes" (kind `par`), so par time is still one way to a star. The server cannot see
-- the objectives (a solo match is the client's word, like its Stars): CampaignOps.sanitize caps a claim
-- to 1 + the bonus flags it carries, and a `par` flag counts only when the claim's minutes are within
-- the par (the one bonus the server can check). An old client's claim (no `bonus`) goes through
-- Data/Campaign.sanitize as before.
--
-- OBJECTIVE KINDS (UI/ObjectiveRun runs them on the solo match's local Sim; tests/campaign_ops.luau
-- checks the data). Positions are 0..1 of the map picture (x right, y down, as Data/Campaign stages);
-- distances and radii are shares of the map's WIDTH (so they hold on every map size).
--   capture     take tiles: `targets` = { { x, y, coast? } } (fixed spots, snapped to the nearest land
--               or coast tile) or `near` = "player" | "boss" with `count` and `dist` = { min, max }
--               (spots placed on land around that capital once it stands). `need` of them (default
--               all); a spot counts once the player has held it. `label` names a spot on the map.
--   hold        a zone { x, y, r }: the player holds `share` (default 0.5) of its land for `seconds`
--               in all (the clock runs only while held)
--   destroy     `count` structures of kind `struct` are built for the boss (rival 1) inside his land
--               once it is big enough; each counts once it is gone or the player's
--   protect     an allied commander (`ally` = { name, smart }) joins the match beside you; it must not
--               fall (main: the mission is lost; bonus: the star is lost). `waves` = { at = { s.. },
--               share }: the boss attacks it then.
--   survive     the boss (and `others` share of the other rivals) attack the player at `waves` = { s.. }
--               (match seconds) with `share` of their troops; done once the last wave is `settle`
--               seconds past and the player holds their capital
--   charge      the Eraser charges: `seconds` on the clock; when it runs out it pulses (a disk of the
--               player's land of radius `wipe` goes blank) and charges again for `again` seconds.
--               Holding its site (`x`, `y`, `r`, `share`) for `hold` seconds switches it off (done).
--   boss_capital  hold the boss's starting capital once (or the boss falls)
--   par         win within `minutes` match minutes (bonus only)
--   build       build (or upgrade) `n` structures of kind `struct` (bonus)
--   no_build    never build a structure of kind `struct` (bonus: lost the moment one is placed)
--   ally_with   be allied with rival number `rival` (Data/Campaign opts.rivals order) once (bonus)
--   conquer     end `n` nations or commanders (not tribes) (bonus)
--
--   CampaignOps.OPS[level_id]               the table above
--   CampaignOps.get(level_id) -> ops?       CampaignOps.list(level_id) -> { Objective } (main first)
--   CampaignOps.text(obj) -> string         the line a player reads ("Win within 12 min")
--   CampaignOps.stars(level_id, won, done)  done = { [1] = bool, [2] = bool } (bonus slots) -> 0..3
--   CampaignOps.sanitize(claim)             a client's claim made safe (see STARS) or nil
--   CampaignOps.reward(level_id)            { unit = key?, stars = first win's Stars, label }
--   CampaignOps.REWARD_UNITS                { [level_id] = Arsenal key }: m03 fortress, m07 commandos,
--                                           m10 eraser (Data/Arsenal items with `campaign` = that id)
--   CampaignOps.campaign_keys(progress)     Arsenal keys a record's missions have unlocked (only items
--                                           Data/Arsenal has)
--   CampaignOps.campaign_bits(progress)     their Defs.UNLOCK mask (Arsenal.campaign_bits when it exists)
--   CampaignOps.lend(level_id) -> { key }   CampaignOps.lend_bits(level_id) -> mask
--   CampaignOps.unit_of(level_id) -> item?  the Arsenal item the mission's first win unlocks
local IS_ROBLOX = typeof(game) == "Instance"
local Shared: any = if IS_ROBLOX then (game :: any):GetService("ReplicatedStorage"):WaitForChild("Airfront") else nil
local Campaign: any = if Shared then require(Shared.Data.Campaign) else require("./Campaign")
local Arsenal: any = if Shared then require(Shared.Data.Arsenal) else require("./Arsenal")
local Defs: any = if Shared then require(Shared.Core.Defs) else require("../Core/Defs")

local CampaignOps = {}

--- Structure names the data uses -> Defs.S_*.
CampaignOps.STRUCTS = {
	city = Defs.S_CITY,
	port = Defs.S_PORT,
	factory = Defs.S_FACTORY,
	defense = Defs.S_DEFENSE,
	sam = Defs.S_SAM,
	silo = Defs.S_SILO,
}
--- The kinds a main objective / a bonus objective may be.
CampaignOps.MAIN_KINDS = {
	capture = true,
	hold = true,
	destroy = true,
	protect = true,
	survive = true,
	charge = true,
	boss_capital = true,
}
CampaignOps.BONUS_KINDS = {
	par = true,
	build = true,
	no_build = true,
	ally_with = true,
	conquer = true,
	boss_capital = true,
	protect = true,
	capture = true,
}
--- The map marks a spot may wear (UI/ObjectiveMarkers draws them).
CampaignOps.MARKS = { flare = true, flag = true, crossroads = true, depot = true, dock = true, school = true, capital = true, antenna = true, relay = true, key = true }
--- Sizes the tracker and the mission card are built for.
CampaignOps.TEXT_MAX = 34
CampaignOps.LABEL_MAX = 14
CampaignOps.LINE_MAX = 80

--- The units the act ends unlock (the round 5 design: Data/Arsenal `campaign` = this mission's id).
CampaignOps.REWARD_UNITS = { m03 = "fortress", m07 = "commandos", m10 = "eraser" }

local function line(who: string, text: string, mood: string?): any
	return { who = who, text = text, mood = mood }
end

CampaignOps.OPS = {
	-- Act I
	m01 = {
		-- (the tutorial mission: a light touch, after its steps)
		main = {
			kind = "capture",
			text = "Reach the signal flare",
			near = "player",
			count = 1,
			dist = { 0.035, 0.05 },
			label = "Flare",
			mark = "flare",
		},
		bonus = {
			{ kind = "build", text = "Build a City", struct = "city", n = 1 },
			{ kind = "par", minutes = 9 },
		},
		lines = {
			start = line("atlas", "A signal flare just went up near you. Push your border out to it."),
			done = line("atlas", "Flare reached. That is how a map grows: one marked point at a time.", "happy"),
		},
	},
	m02 = {
		main = {
			kind = "capture",
			text = "Take the ground under 3 flags",
			near = "boss",
			count = 3,
			dist = { 0.03, 0.055 },
			label = "Flag",
			mark = "flag",
		},
		bonus = {
			{ kind = "build", text = "Build a Port", struct = "port", n = 1 },
			{ kind = "par", minutes = 9 },
		},
		lend = { "reinforce" },
		lines = {
			start = line("pixel", "Dot marked three Iron Compass flags. Take that ground and they come down."),
			done = line("boulder", "Last flag is down. This coast keeps its own names."),
			lend = line("boulder", "Reinforcements are yours for this mission. Use them when a line is thin."),
		},
	},
	m03 = {
		main = {
			kind = "hold",
			text = "Hold the crossroads for 60 s",
			x = 0.56,
			y = 0.42,
			r = 0.035,
			seconds = 60,
			share = 0.5,
			label = "Crossroads",
			mark = "crossroads",
		},
		bonus = {
			{ kind = "boss_capital", text = "Take Rust's capital" },
			{ kind = "par", minutes = 12 },
		},
		reward = { unit = "fortress" },
		lines = {
			start = line("atlas", "All of Rust's roads meet at the marked crossroads. Hold it for one minute."),
			done = line("pixel", "Crossroads held. His trucks have to go the long way round now."),
			lost = line("boulder", "We lost the crossroads. Take it back."),
		},
	},
	-- Act II
	m04 = {
		main = {
			kind = "destroy",
			text = "Take Rust's 3 supply depots",
			struct = "factory",
			count = 3,
			dist = { 0.012, 0.03 },
			label = "Depot",
			mark = "depot",
		},
		bonus = {
			{ kind = "ally_with", text = "Make an alliance with Rook", rival = 2 },
			{ kind = "par", minutes = 12 },
		},
		lend = { "paratroopers" },
		lines = {
			start = line("pixel", "Rust built three supply depots for the machine. Take every one of them."),
			done = line("atlas", "No depots, no parts. That machine is not going anywhere."),
			lend = line("atlas", "Paratroopers are on loan for this mission. Drop them behind his lines."),
		},
	},
	m05 = {
		main = {
			kind = "capture",
			text = "Take 2 of Tide's 3 island docks",
			targets = {
				{ x = 0.355, y = 0.41, coast = true },
				{ x = 0.455, y = 0.49, coast = true },
				{ x = 0.69, y = 0.62, coast = true },
			},
			need = 2,
			label = "Dock",
			mark = "dock",
		},
		bonus = {
			{ kind = "build", text = "Build 2 Ports", struct = "port", n = 2 },
			{ kind = "par", minutes = 13 },
		},
		lines = {
			start = line("gull", "Tide's ships load at three island docks. Take two and his fleet is stranded."),
			done = line("gull", "The docks are ours. His ships have nowhere left to put in."),
		},
	},
	m06 = {
		main = {
			kind = "protect",
			text = "Keep the Map School standing",
			ally = { name = "Map School", smart = true },
			waves = { at = { 150, 270, 390 }, share = 0.3 },
			label = "Map School",
			mark = "school",
		},
		bonus = {
			{ kind = "no_build", text = "Win without a Missile Silo", struct = "silo" },
			{ kind = "par", minutes = 15 },
		},
		lend = { "emp" },
		lines = {
			start = line("atlas", "The school is with us now. If it falls, the last paper map falls with it."),
			wave = line("pixel", "The school is under attack. Send it troops, or hit the attackers."),
			fail = line("atlas", "The school is gone. So is the map in its cellar.", "sad"),
			lend = line("pixel", "The Council lent us an EMP. It shuts her buildings down for a while."),
		},
	},
	m07 = {
		main = {
			kind = "survive",
			text = "Hold your capital through 4 waves",
			waves = { 120, 210, 300, 390 },
			share = 0.3,
			others = 0.2,
			settle = 30,
			label = "Capital",
			mark = "capital",
		},
		bonus = {
			{ kind = "boss_capital", text = "Take Vex's capital" },
			{ kind = "par", minutes = 17 },
		},
		reward = { unit = "commandos" },
		lines = {
			start = line("boulder", "Vex will hit our capital in waves. Four of them. Dig in."),
			wave = line("atlas", "Wave incoming. Hold the capital."),
			done = line("boulder", "Four waves, and the capital still stands."),
			lost = line("boulder", "They have our capital. Take it back before the next wave."),
		},
	},
	-- Act III
	m08 = {
		main = {
			kind = "charge",
			text = "Switch off the antenna",
			x = 0.42,
			y = 0.16,
			r = 0.03,
			share = 0.5,
			hold = 30,
			seconds = 600,
			again = 240,
			wipe = 0.022,
			label = "Antenna",
			mark = "antenna",
		},
		bonus = {
			{ kind = "build", text = "Build 2 Defense Posts", struct = "defense", n = 2 },
			{ kind = "par", minutes = 18 },
		},
		lend = { "orbital" },
		lines = {
			start = line("pixel", "The antenna is charging the Eraser. Hold its site for 30 s to switch it off."),
			fire = line("pixel", "The Eraser pulsed. We lost ground. It is charging again.", "shock"),
			done = line("pixel", "The antenna is dark. The Eraser lost its signal up here.", "happy"),
			lend = line("atlas", "The Council lent us an orbital strike. One line of light. Aim it well."),
		},
	},
	m09 = {
		main = {
			kind = "capture",
			text = "Take 2 of 3 relay masts",
			targets = {
				{ x = 0.48, y = 0.41 },
				{ x = 0.57, y = 0.47 },
				{ x = 0.62, y = 0.36 },
			},
			need = 2,
			label = "Relay",
			mark = "relay",
		},
		bonus = {
			{ kind = "conquer", text = "Conquer 4 nations", n = 4 },
			{ kind = "par", minutes = 19 },
		},
		lend = { "artillery" },
		lines = {
			start = line("pixel", "The control room talks through three relay masts. Cut two and it goes deaf."),
			done = line("pixel", "Two relays down. The control room cannot reach the Eraser.", "happy"),
			lend = line("boulder", "Artillery on loan. It fires on its own. Put it on the front."),
		},
	},
	m10 = {
		main = {
			kind = "boss_capital",
			text = "Take Vex's capital",
			label = "Master key",
			mark = "key",
		},
		bonus = {
			{
				kind = "protect",
				text = "Keep the Council standing",
				ally = { name = "Council", smart = true },
				waves = { at = { 240, 420 }, share = 0.25 },
				label = "Council",
				mark = "school",
			},
			{ kind = "par", minutes = 26 },
		},
		reward = { unit = "eraser" },
		lines = {
			start = line("pixel", "The master key is in Vex's capital. Take it and the Eraser cannot fire."),
			done = line("atlas", "The key is ours. Now finish the map."),
			wave = line("plume", "The Council is under attack. Commander, we need troops!", "shock"),
			fail = line("plume", "The Council has fallen. Finish this without us.", "sad"),
		},
	},
}

local OPS: { [string]: any } = CampaignOps.OPS

--- The mission's ops (nil: unknown mission).
function CampaignOps.get(id: any): any
	return if type(id) == "string" then OPS[id] else nil
end

--- The mission's objectives, main first then the two bonus slots: { { obj, slot = 0 | 1 | 2 } }.
function CampaignOps.list(id: any): { any }
	local ops = CampaignOps.get(id)
	local out = {}
	if ops == nil then
		return out
	end
	if type(ops.main) == "table" then
		table.insert(out, { obj = ops.main, slot = 0 })
	end
	for i, b in (if type(ops.bonus) == "table" then ops.bonus else {}) do
		table.insert(out, { obj = b, slot = i })
	end
	return out
end

--- The line a player reads for objective `obj`.
function CampaignOps.text(obj: any): string
	if type(obj) ~= "table" then
		return ""
	end
	if type(obj.text) == "string" and obj.text ~= "" then
		return obj.text
	end
	if obj.kind == "par" then
		return string.format("Win within %d min", math.floor(tonumber(obj.minutes) or 0))
	end
	return ""
end

--- The stars of a result: 0 not won; 1 + each bonus slot done (`done[slot]`).
function CampaignOps.stars(id: any, won: any, done: any): number
	if won ~= true then
		return 0
	end
	local ops = CampaignOps.get(id)
	local n = 1
	if ops ~= nil and type(done) == "table" then
		for i = 1, #(ops.bonus or {}) do
			if done[i] == true then
				n += 1
			end
		end
	end
	return math.clamp(n, 0, 3)
end

--- A client's claim made safe: { level, won, stars, minutes } with stars never above 1 + the bonus
--- flags it carries (a `par` flag only when `minutes` is within it), or nil. A claim without `bonus`
--- (an older client) is Data/Campaign's (par-time stars).
function CampaignOps.sanitize(c: any): any
	local base = Campaign.sanitize(c)
	if base == nil then
		return nil
	end
	local ops = CampaignOps.get(base.level)
	if ops == nil or type(c.bonus) ~= "table" then
		return base
	end
	local most = 0
	if base.won then
		most = 1
		for i, b in (ops.bonus or {}) do
			if c.bonus[i] == true then
				if b.kind ~= "par" or base.minutes <= (tonumber(b.minutes) or 0) + 1e-6 then
					most += 1
				end
			end
		end
	end
	local stars = c.stars
	return {
		level = base.level,
		won = base.won,
		stars = math.clamp(math.floor(stars), 0, math.min(most, 3)),
		minutes = base.minutes,
	}
end

--- What mission `id`'s first win gives: { unit = Arsenal key? (only when Data/Arsenal has it), stars =
--- the first win's Stars (Data/Campaign.reward), label = one short line }.
function CampaignOps.reward(id: any): any
	local stars = 0
	local ok, pay = pcall(Campaign.reward, id, 0, 1)
	if ok and type(pay) == "number" then
		stars = pay
	end
	local key = if type(id) == "string" then CampaignOps.REWARD_UNITS[id] else nil
	local item = if key ~= nil then Arsenal.item(key) else nil
	return {
		unit = if item ~= nil then key else nil,
		stars = stars,
		label = if item ~= nil then "New unit: " .. tostring(item.title) else string.format("+%d Stars", stars),
	}
end

--- The Arsenal item the first win of mission `id` unlocks (nil: none, or Data/Arsenal does not have it).
function CampaignOps.unit_of(id: any): any
	local key = if type(id) == "string" then CampaignOps.REWARD_UNITS[id] else nil
	return if key ~= nil then Arsenal.item(key) else nil
end

local function stars_of(progress: any, id: string): number
	local s = if type(progress) == "table" then progress[id] else nil
	if type(s) ~= "number" or s ~= s then
		return 0
	end
	return math.floor(s)
end

--- The Arsenal keys a record's missions have unlocked (`progress` = { [level_id] = stars }): the units
--- of REWARD_UNITS whose mission has a star, and any Data/Arsenal item whose `campaign` mission has one.
function CampaignOps.campaign_keys(progress: any): { string }
	local out: { string } = {}
	local seen: { [string]: boolean } = {}
	local function add(key: string)
		if not seen[key] and Arsenal.item(key) ~= nil then
			seen[key] = true
			table.insert(out, key)
		end
	end
	for _, level in Campaign.LEVELS do
		local key = CampaignOps.REWARD_UNITS[level.id]
		if key ~= nil and stars_of(progress, level.id) >= 1 then
			add(key)
		end
	end
	for _, it in Arsenal.ITEMS do
		local c = (it :: any).campaign
		if type(c) == "string" and stars_of(progress, c) >= 1 then
			add(it.key)
		end
	end
	table.sort(out)
	return out
end

--- Their Defs.UNLOCK mask (with Arsenal.campaign_bits, agent N's, when it exists).
function CampaignOps.campaign_bits(progress: any): number
	local m = Arsenal.mask(CampaignOps.campaign_keys(progress))
	local f = (Arsenal :: any).campaign_bits
	if type(f) == "function" then
		local ok, b = pcall(f, if type(progress) == "table" then progress else {})
		if ok and type(b) == "number" then
			m = bit32.bor(m, b)
		end
	end
	return m
end

--- The Arsenal keys mission `id` lends to its match (only those Data/Arsenal has).
function CampaignOps.lend(id: any): { string }
	local ops = CampaignOps.get(id)
	local out: { string } = {}
	for _, key in (if ops ~= nil and type(ops.lend) == "table" then ops.lend else {}) do
		if type(key) == "string" and Arsenal.item(key) ~= nil then
			table.insert(out, key)
		end
	end
	return out
end

function CampaignOps.lend_bits(id: any): number
	return Arsenal.mask(CampaignOps.lend(id))
end

return CampaignOps
