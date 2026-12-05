-- Fallout probe (agent U, 2026-12-05): plays one AI-only match like tools/balance/pace.luau and prints what
-- the fallout stages did in it: blasts by kind, fallout on the map minute by minute, salvage gold paid
-- (all, and the biggest earner against its passive income), and the slowest fallout_tick.
--
--   .bin/lune.exe run tools/balance/fallout_probe.luau -- [--root=build/pristine] [--map=pangaea] [--seed=1]
--       [--minutes=25] [--cards=1] [--set=Rules.FALLOUT_SALVAGE_FULL=20,...]
-- The last line is one machine-readable row:
--   FALLOUT map seed blasts atom hydro warhead other maxfo salvage top_salvage top_passive slow_ms
-- (salvage in K gold; top_passive = that nation's passive gold over the same minutes; slow_ms = the slowest
-- fallout_tick in ms, 0 on a tree without SimFallout).
local process = require("@lune/process")

local opts = { root = ".", map = "pangaea", seed = "1", minutes = "25", cards = "1", set = "" }
for _, a in process.args do
	local k, v = string.match(a, "^%-%-([%w_]+)=(.*)$")
	if k ~= nil then
		opts[k] = v
	end
end
local ROOT = "../../" .. opts.root
require(ROOT .. "/tests/fixtures/fixture_maps")
local Defs = require(ROOT .. "/src/shared/Core/Defs")
local WorldMap = require(ROOT .. "/src/shared/Core/WorldMap")
local Rules = require(ROOT .. "/src/shared/Core/Rules")
local Ev = require(ROOT .. "/src/shared/Core/Ev")
local Sim = require(ROOT .. "/src/shared/Core/Sim")
local WarCards = nil
pcall(function()
	WarCards = require(ROOT .. "/src/shared/Data/WarCards")
end)

local map = WorldMap.get(opts.map)
local R = Rules.for_map(map)
for item in string.gmatch(opts.set, "[^,]+") do
	local path, val = string.match(item, "^Rules%.([%w_]+)=(.+)$")
	assert(path ~= nil, "--set wants Rules.NAME=number")
	local v = tonumber(val)
	Rules[path] = v
	R[path] = v
	if path == "FALLOUT_SALVAGE_FULL" then
		Rules.FALLOUT_SALVAGE = v * Rules.K_AREA
		R.FALLOUT_SALVAGE = v * R.K_AREA
	end
end

local seed = tonumber(opts.seed) or 1
local cfg: { [string]: any } = { seed = seed, difficulty = 1, max_humans = 0 }
if opts.cards == "1" and WarCards ~= nil then
	cfg.cards = true
end
local sim = Sim.new(map, cfg)
local max_ticks = math.floor((tonumber(opts.minutes) or 25) * 600)

-- the slowest fallout_tick (wrapped on the instance)
local slow = 0.0
if sim.fallout_tick ~= nil then
	local inner = sim.fallout_tick
	sim.fallout_tick = function(self: any)
		local t0 = os.clock()
		inner(self)
		local dt = os.clock() - t0
		if dt > slow then
			slow = dt
		end
	end
end
-- salvage per owner: o_gold rises in set_owner; count it from fo_salv deltas (our tree) each tick
local salv_by: { [number]: number } = {}
local blasts: { [number]: number } = {}
local nblasts = 0
local maxfo = 0
local lines = {}
local prev_salv: { [number]: number } = {}
local i = 0
while i < max_ticks + 2000 do
	i += 1
	local d = sim:step()
	for _, e in d.ev do
		if e[1] == Ev.BOOM and (e[5] or 0) > 0 then
			nblasts += 1
			blasts[e[3]] = (blasts[e[3]] or 0) + 1
		end
	end
	if sim.fo_salv ~= nil then
		for id = 1, sim.owner_total do
			local v = sim.fo_salv[id] or 0
			local p = prev_salv[id] or 0
			if v > p then
				salv_by[id] = (salv_by[id] or 0) + (v - p)
			elseif v < p then
				-- (a person's message reset it to 0)
				salv_by[id] = (salv_by[id] or 0) + v
			end
			prev_salv[id] = v
		end
	end
	if sim.fallout_count > maxfo then
		maxfo = sim.fallout_count
	end
	if sim.phase == Defs.PHASE_PLAYING then
		local el = sim.tick - sim.playing_since
		if el > max_ticks then
			break
		end
		if el % 600 == 0 and el > 0 then
			table.insert(
				lines,
				string.format(
					"min %2d: fallout %6d tiles, zones %d, salvage so far %.0fK",
					el // 600,
					sim.fallout_count,
					if sim.fo_zones ~= nil then #sim.fo_zones else 0,
					(sim.salvage_paid or 0) / 1000
				)
			)
		end
	end
	if sim.phase == Defs.PHASE_OVER then
		break
	end
end
for _, l in lines do
	print(l)
end
local top, tg = 0, 0
for id, g in salv_by do
	if g > tg then
		top, tg = id, g
	end
end
local minutes = math.max(1, (sim.tick - math.max(sim.playing_since, 0)) / 600)
local passive = Rules.passive_income(Defs.KIND_NATION, 1) * 60 * minutes
print(
	string.format(
		"blasts %d (atom %d, hydrogen %d, warheads %d); max fallout %d; salvage %.0fK, most %s %.0fK vs passive %.0fK over %.1f min; slowest fallout tick %.2f ms",
		nblasts,
		blasts[Defs.N_ATOM] or 0,
		blasts[Defs.N_HYDROGEN] or 0,
		blasts[Defs.N_WARHEAD] or 0,
		maxfo,
		(sim.salvage_paid or 0) / 1000,
		if top > 0 then tostring(sim.o_name[top]) else "-",
		tg / 1000,
		passive / 1000,
		minutes,
		slow * 1000
	)
)
print(
	string.format(
		"FALLOUT %s %d %d %d %d %d %d %d %.0f %.0f %.0f %.2f",
		opts.map,
		seed,
		nblasts,
		blasts[Defs.N_ATOM] or 0,
		blasts[Defs.N_HYDROGEN] or 0,
		blasts[Defs.N_WARHEAD] or 0,
		nblasts - (blasts[Defs.N_ATOM] or 0) - (blasts[Defs.N_HYDROGEN] or 0) - (blasts[Defs.N_WARHEAD] or 0),
		maxfo,
		(sim.salvage_paid or 0) / 1000,
		tg / 1000,
		passive / 1000,
		slow * 1000
	)
)
