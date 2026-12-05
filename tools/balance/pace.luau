-- Match pace probe (agent T, 2026-12-04; grew out of agent B's match-length probe). Plays one match with
-- no person in it as fast as it can and prints how fast it went: the leader's share of the land every
-- minute, nations alive, when it ended, and (with --bot) how a smart bot in the player's seat did.
-- Works on our tree and on build/pristine (upstream), so the two can be compared seed by seed.
--
--   .bin/lune.exe run tools/balance/pace.luau -- [--root=build/pristine] [--map=pangaea] [--seed=1]
--       [--minutes=40] [--difficulty=1] [--cards=0|1] [--bot=0|1] [--knobs=a,b,...] [--quiet=1]
--
--   --root   the tree to measure, relative to the repo root (default: the repo itself). Any tree with
--            src/shared, src/server/MapData and tests/fixtures (a copy in the scratchpad works).
--   --cards  war cards on, as in every real solo / public match (our tree only; default 1)
--   --bot    a smart bot player in the player's seat (a solo match: max_humans 1), else AI only
--   --knobs  what-if switches for finding what made a match faster (see KNOBS below)
-- The last line is one machine-readable row:
--   PACE map seed over|open minutes s2 s5 s10 alive5 alive10 bot5 bot10 botbest winner_kind s15 s20 s30
--   (s = the leader's share of the land in %, bot = the bot's share, botbest = the bot's best share,
--   winner_kind: N nation, B the bot, H a human, - none). tools/balance/pace_batch.sh runs many seeds.
local process = require("@lune/process")

local opts = {
	root = ".",
	map = "pangaea",
	seed = "1",
	minutes = "40",
	difficulty = "1",
	cards = "1",
	bot = "0",
	knobs = "",
	quiet = "0",
}
for _, a in process.args do
	local k, v = string.match(a, "^%-%-([%w_]+)=(.*)$")
	if k ~= nil then
		opts[k] = v
	end
end

-- this file lives in tools/balance: the repo root is two folders up
local ROOT = "../../" .. opts.root
require(ROOT .. "/tests/fixtures/fixture_maps")
local Defs = require(ROOT .. "/src/shared/Core/Defs")
local WorldMap = require(ROOT .. "/src/shared/Core/WorldMap")
local Rules = require(ROOT .. "/src/shared/Core/Rules")
local E = require(ROOT .. "/src/shared/Core/SimAIEconomy")
local Sim = require(ROOT .. "/src/shared/Core/Sim")
local WarCards = nil
pcall(function()
	WarCards = require(ROOT .. "/src/shared/Data/WarCards")
end)

local map_id = opts.map
local seed = tonumber(opts.seed) or 1
local max_ticks = math.floor((tonumber(opts.minutes) or 40) * 600)
local diff = tonumber(opts.difficulty) or 1
local with_bot = opts.bot == "1"
local quiet = opts.quiet == "1"
local knobs: { [string]: boolean } = {}
for k in string.gmatch(opts.knobs, "[^,]+") do
	knobs[k] = true
end

local map = WorldMap.get(map_id)
local R = Rules.for_map(map)

-- KNOBS: each sets the value in Rules and in the map's scaled copy
local function both(k: string, v: any)
	Rules[k] = v
	R[k] = v
end
local function wrap_cost(fn: (string, number) -> number?)
	local orig = Rules.build_cost
	local function bc(name: string, n: number): number
		local v = fn(name, math.max(n, 0))
		if v ~= nil then
			return v
		end
		return orig(name, n)
	end
	Rules.build_cost = bc
	R.build_cost = bc
end
if knobs.nobank then
	E.BANK_MAX = 0
end
if knobs.nobar then
	E.BARRACKS_MAX = 0
end
if knobs.up_troops then
	both("CITY_TROOPS", 250000.0)
end
if knobs.up_gold then
	both("GOLD_PER_TICK", 100.0)
	both("TRIBE_GOLD_PER_TICK", 50.0)
end
if knobs.up_def then
	both("DEFENSE_POST_MAG", 5.0)
	wrap_cost(function(name, n)
		return if name == "defense" then math.min(250000, 50000 * (n + 1)) else nil
	end)
end
if knobs.up_sam then
	wrap_cost(function(name, n)
		return if name == "sam" then math.min(3000000, 1500000 * (n + 1)) else nil
	end)
end
if knobs.up_nuke then
	Rules.NUKE_COST[0] = 750000
	Rules.NUKE_COST[1] = 5000000
	R.NUKE_COST[0] = 750000
	R.NUKE_COST[1] = 5000000
end
if knobs.up_grace then
	both("HUMAN_GRACE_TICKS", { [0] = 3000, [1] = 1800, [2] = 1200 })
end
if knobs.card_nations_off and WarCards ~= nil then
	WarCards.NATIONS = false
end
-- --set=Rules.BANK_GOLD=300,E.BANK_MAX=2,E.BANK_PER_CITY.1=0.25,WarCards.AI_EVERY=2: any number in
-- Rules (and the map's copy), SimAIEconomy (E) or Data/WarCards; a trailing .n is a table index.
local MODS = { Rules = Rules, E = E, WarCards = WarCards }
for item in string.gmatch(opts.set or "", "[^,]+") do
	local path, val = string.match(item, "^([%w_%.]+)=(.+)$")
	local v: any = if val == "true" then true elseif val == "false" then false else tonumber(val)
	assert(path ~= nil and v ~= nil, "--set wants Module.NAME=number|true|false: " .. item)
	local parts = string.split(path, ".")
	local mod = MODS[parts[1]]
	assert(mod ~= nil and #parts >= 2, "--set: unknown module in " .. item)
	-- any depth: WarCards.ODDS.6.1=45, WarCards.by_key.blitz.mods.speed=0.4, Rules.ATTACK_MAG.4=150
	local function put(t: any)
		for i = 2, #parts - 1 do
			t = t[tonumber(parts[i]) or parts[i]]
		end
		t[tonumber(parts[#parts]) or parts[#parts]] = v
	end
	put(mod)
	if mod == Rules and R ~= Rules then
		put(R)
	end
end

local cfg: { [string]: any } = { seed = seed, difficulty = diff, max_humans = if with_bot then 1 else 0 }
if opts.cards == "1" and WarCards ~= nil then
	cfg.cards = true
end
local sim = Sim.new(map, cfg)

-- a smart bot in the player's seat (a solo match: it starts where a random start would put it)
local bot = 0
if with_bot then
	bot = sim:add_bot_player("Seat Bot", true)
	if sim.cards_on then
		-- the seat bot takes its cards like a person who always picks the rarest (every moment)
		local prev = sim._card_person
		sim._card_person = function(self: any, id: number): boolean
			return id == bot or prev(self, id)
		end
	end
	local t = sim:_random_start(bot)
	sim:submit(bot, { type = "spawn", tile = t })
	for _ = 1, 400 do
		if sim.phase == Defs.PHASE_PLAYING then
			break
		end
		sim:step()
	end
end

local t0 = os.clock()
local over_at = -1
local land = math.max(1, map.contestable_count)
local share_at: { [number]: number } = {}
local alive_at: { [number]: number } = {}
local bot_at: { [number]: number } = {}
local bot_best = 0.0
local lines = {}
local bot_picks: { string } = {}
local i = 0
while i < max_ticks + 2000 do
	i += 1
	sim:step()
	if bot > 0 and sim.cards_on then
		local rec = sim.card_recs[bot]
		local o = if rec ~= nil then rec.offer else nil
		if o ~= nil then
			local key = WarCards.choose(o.keys, false)
			table.insert(bot_picks, string.format("m%d %s", o.moment, key))
			sim:card_pick(bot, o.moment, key)
		end
	end
	if sim.phase == Defs.PHASE_PLAYING then
		local el = sim.tick - sim.playing_since
		if el > max_ticks then
			break
		end
		if el % 600 == 0 and el > 0 then
			local best, bt = 0, 0
			local alive = 0
			for id = 1, sim.owner_total do
				if sim.o_alive[id] == 1 then
					if sim.o_tiles[id] > bt then
						bt, best = sim.o_tiles[id], id
					end
					if sim.o_kind[id] ~= Defs.KIND_TRIBE then
						alive += 1
					end
				end
			end
			local m = el // 600
			share_at[m] = 100 * bt / land
			alive_at[m] = alive
			if bot > 0 then
				local bs = 100 * sim.o_tiles[bot] / land
				bot_at[m] = bs
				bot_best = math.max(bot_best, bs)
			end
			table.insert(
				lines,
				string.format(
					"min %2d: leader %5.1f%% (%s), %d nations alive, leader gold %.0fK troops %.0fK%s",
					m,
					share_at[m],
					tostring(sim.o_name[best]),
					alive,
					(sim.o_gold[best] or 0) / 1000,
					(sim.o_troops[best] or 0) / 1000,
					if bot > 0 then string.format(" | bot %.1f%%", bot_at[m]) else ""
				)
			)
		end
	end
	if sim.phase == Defs.PHASE_OVER then
		over_at = sim.tick - sim.playing_since
		break
	end
end

if not quiet then
	for _, l in lines do
		print(l)
	end
	local counts = {}
	for _, s in sim.struct_list do
		if not s.dead then
			counts[s.kind] = (counts[s.kind] or 0) + s.level
		end
	end
	local parts = {}
	for k = 0, Defs.STRUCT_KIND_COUNT - 1 do
		if (counts[k] or 0) > 0 then
			table.insert(parts, string.format("%s %d", Defs.STRUCT_NAMES[k], counts[k]))
		end
	end
	print("levels by kind: " .. table.concat(parts, ", "))
	if sim.cards_on then
		local picks: { [string]: number } = {}
		for _, rec in sim.card_recs do
			for _, e in rec.active do
				picks[e.key] = (picks[e.key] or 0) + 1
			end
			for k in rec.owned do
				picks[k] = (picks[k] or 0)
			end
		end
		local ps = {}
		for k, n in picks do
			table.insert(ps, k .. " " .. n)
		end
		table.sort(ps)
		print("card entries still held at the end: " .. table.concat(ps, ", "))
		if bot > 0 then
			print("seat bot picks: " .. table.concat(bot_picks, ", "))
		end
	end
	print(string.format("knobs: %s | %.1f s wall", opts.knobs, os.clock() - t0))
end

local function f(t: { [number]: number }, m: number): string
	local v = t[m]
	if v == nil then
		-- the match ended before minute m: the winner holds 80 %+ of the land then
		return if over_at >= 0 and over_at < m * 600 then "end" else "-"
	end
	return string.format("%.1f", v)
end
local wk = "-"
if over_at >= 0 and sim.winner > 0 then
	wk = if sim.winner == bot then "B" elseif sim.o_kind[sim.winner] == Defs.KIND_HUMAN then "H" else "N"
end
local played = if over_at >= 0 then over_at else math.min(max_ticks, sim.tick - (sim.playing_since or 0))
print(
	string.format(
		"PACE %s %d %s %.2f %s %s %s %s %s %s %s %.1f %s %s %s %s",
		map_id,
		seed,
		if over_at >= 0 then "over" else "open",
		played / 600,
		f(share_at, 2),
		f(share_at, 5),
		f(share_at, 10),
		tostring(alive_at[5] or "-"),
		tostring(alive_at[10] or "-"),
		if bot > 0 then f(bot_at, 5) else "-",
		if bot > 0 then f(bot_at, 10) else "-",
		bot_best,
		wk,
		f(share_at, 15),
		f(share_at, 20),
		f(share_at, 30)
	)
)
