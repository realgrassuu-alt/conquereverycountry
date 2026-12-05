--!nonstrict
-- The story while the player plays (this fork: story): a mission's mid-match events (Data/Campaign
-- level.events; the data's header has their format). Pure logic, no instances: UI/CampaignRun runs
-- them, UI/StoryMoment shows them, tests/story_events.luau checks them.
--
-- When: every frame of a solo mission's match CampaignRun hands due() the facts (the match clock, the
-- player's and the boss's share of the land, whether something is on screen already); due() gives
-- back the first event whose moment has come, in the data's order, and mark() records that it fired.
-- Each event fires once a run (a retry is a new run); none fires once the match is decided, while the
-- tutorial's steps run (mission 1), or while another event's story card is up.
--
-- What the sim does (`nuke`, `attack`, `gift`): the boss is rival 1 of the solo match; every action
-- goes through the local Sim's own functions, the way SimAI and SimNukes do it:
--   * nuke: the boss's loaded silo launches it (Sim.launch_nuke, every rule of it); a boss with none
--     launches from its capital (launch_nuke's own steps: the missile, the grudge, the alert, the
--     alliances it breaks). The boss is given the gold first when it is short: the story happens
--     whatever its purse. The target is a tile of the player's land at the border with the boss,
--     pushed inland (PUSH: most of the blast on the player's side), never closer to the player's
--     capital than the blast's outer radius (CAPITAL_GAP more); a hydrogen bomb that has no such room
--     comes as an atom bomb; no room at all: no missile (the lines are still said).
--   * attack: the boss sends `share` of its troops over the shared border (Sim.intent_attack), or by
--     boat to the player's coast when the two do not touch.
--   * gift: gold (Sim.add_bonus_gold) and troops for the player, with a message from the giver. The
--     data's `troops` is the number the player sees: the Sim counts TROOP_UNIT times that (the HUD
--     shows a sim count / 10). Never over the player's troop cap (the Sim would snap them back the
--     next tick): a full army gets the gold alone, and a message that says so.
--
--   StoryEvents.read(level) -> { Event }       the level's events, checked (see read)
--   StoryEvents.new_run(events) -> Run          .fired[n] = match seconds it fired at
--   StoryEvents.due(run, facts) -> Event?       facts = { t, land, boss_land?, over?, hold?, busy?,
--                                               radio_full? }
--   StoryEvents.mark(run, ev, t)
--   StoryEvents.find(run, key) -> Event?        by number (1..n) or id
--   StoryEvents.describe(ev, run?) -> string    one line (the dev command `event list`)
--   StoryEvents.capital(sim, id), .border_tile(sim, a, b), .nuke_target(sim, boss, me, kind),
--   StoryEvents.ping_tile(sim, ping, me, boss, nuke_tile?)
--   StoryEvents.nuke(sim, boss, me, kind_name, tile?) -> (ok, tile, how)
--   StoryEvents.attack(sim, boss, me, share) -> (ok, how)
--   StoryEvents.gift(sim, me, name, gold, troops) -> (ok, text)

local UICtx = require("./UICtx")
local Defs = UICtx.core("Defs")
local Rules = UICtx.core("Rules")
local NumberFormat = UICtx.core("NumberFormat")
local Data = UICtx.data("Campaign")

local readi32 = buffer.readi32

local StoryEvents = {}

local function set_of(list: any, default: { string }): { [string]: boolean }
	local out = {}
	for _, v in (if type(list) == "table" then list else default) do
		if type(v) == "string" then
			out[v] = true
		end
	end
	return out
end

--- What a `ping`, an `fx` and a nuke's `kind` may be (Data/Campaign's lists).
StoryEvents.PINGS = set_of(Data.EVENT_PINGS, { "player_capital", "boss_capital", "player_border", "boss_border" })
StoryEvents.FX = set_of(Data.EVENT_FX, { "eraser_charge", "whiteout_pulse", "alarm" })
StoryEvents.NUKES = set_of(Data.NUKE_KINDS, { "atom", "hydrogen" })
--- A radio line's and a story step's most characters, a scene's most steps, `after`'s longest delay.
StoryEvents.SAY_MAX = 80
StoryEvents.STEP_MAX = 100
StoryEvents.STEPS_MAX = 4
StoryEvents.DELAY_MAX = 300
--- An attack's share of the boss's troops, at least and at most.
StoryEvents.SHARE_MIN = 0.05
StoryEvents.SHARE_MAX = 0.6
--- A nuke lands this many tiles further from the player's capital than its outer radius.
StoryEvents.CAPITAL_GAP = 3
--- A troop the player sees is this many of the Sim's (NumberFormat.render_troops: a count / 10).
StoryEvents.TROOP_UNIT = 10
--- How far inland from the border a nuke's target moves (share of its outer radius, at most
--- PUSH_MAX tiles: most of the blast falls on the player's side, not the boss's own), and how many
--- border tiles are tried. (Studio 2026-12-04: pushed by its inner radius only, half the crater was
--- the boss's own land.)
StoryEvents.PUSH = 0.6
StoryEvents.PUSH_MAX = 24
StoryEvents.CANDIDATES = 24

-- ---------------------------------------------------------------------------------------------
-- Reading the data
-- ---------------------------------------------------------------------------------------------

local function num(v: any): number?
	if type(v) == "number" and v == v and v ~= math.huge and v ~= -math.huge then
		return v
	end
	return nil
end

local function clip(text: string, most: number): string
	if #text <= most then
		return text
	end
	return string.sub(text, 1, most - 3) .. "..."
end

--- A line ({ who, text, mood? }), or nil.
local function line_of(v: any, most: number): any
	if type(v) ~= "table" or type(v.who) ~= "string" or v.who == "" or type(v.text) ~= "string" or v.text == "" then
		return nil
	end
	return { who = v.who, text = clip(v.text, most), mood = if type(v.mood) == "string" then v.mood else nil }
end

--- A scene's step: a line, or { narrate }; nil for anything else.
local function step_of(v: any): any
	if type(v) == "table" and type(v.narrate) == "string" and v.narrate ~= "" then
		return { narrate = clip(v.narrate, StoryEvents.STEP_MAX) }
	end
	return line_of(v, StoryEvents.STEP_MAX)
end

--- The level's events, checked: each comes out as { n (its number, 1..), id?, when ("at" | "land" |
--- "boss_land" | "after"), value (the seconds, the share, or `after`'s delay), after?, say?, scene?
--- (1 to STEPS_MAX steps), ping?, fx?, nuke? { kind, target }, attack? { share }, gift? { from, gold,
--- troops } }. Unknown fields are ignored; a field that is not what the format says is left out. An
--- event with no WHEN or nothing to do is dropped; one with several WHENs takes the first of at,
--- land, boss_land, after; an `after` that names no earlier event is dropped (it could never come).
function StoryEvents.read(level: any): { any }
	local raw = if type(level) == "table" then level.events else nil
	local out = {}
	if type(raw) ~= "table" then
		return out
	end
	local ids: { [string]: any } = {}
	for _, e in ipairs(raw) do
		if type(e) ~= "table" then
			continue
		end
		local ev: any = { id = if type(e.id) == "string" and e.id ~= "" then e.id else nil }
		if num(e.at) ~= nil then
			ev.when, ev.value = "at", math.max(0, e.at)
		elseif num(e.land) ~= nil then
			ev.when, ev.value = "land", math.clamp(e.land, 0, 1)
		elseif num(e.boss_land) ~= nil then
			ev.when, ev.value = "boss_land", math.clamp(e.boss_land, 0, 1)
		elseif type(e.after) == "string" and e.after ~= "" then
			ev.when, ev.after = "after", e.after
			ev.value = math.clamp(num(e.delay) or 0, 0, StoryEvents.DELAY_MAX)
		else
			continue
		end
		ev.say = line_of(e.say, StoryEvents.SAY_MAX)
		if type(e.scene) == "table" then
			local steps = {}
			for _, s in ipairs(e.scene) do
				local step = step_of(s)
				if step ~= nil and #steps < StoryEvents.STEPS_MAX then
					table.insert(steps, step)
				end
			end
			ev.scene = if #steps > 0 then steps else nil
		end
		ev.ping = if type(e.ping) == "string" and StoryEvents.PINGS[e.ping] then e.ping else nil
		ev.fx = if type(e.fx) == "string" and StoryEvents.FX[e.fx] then e.fx else nil
		if type(e.nuke) == "table" and type(e.nuke.kind) == "string" and StoryEvents.NUKES[e.nuke.kind] then
			-- (one target there is: a tile of the player's land near the boss, never the capital)
			ev.nuke = { kind = e.nuke.kind, target = "player_border" }
		end
		if type(e.attack) == "table" and num(e.attack.share) ~= nil then
			ev.attack = { share = math.clamp(e.attack.share, StoryEvents.SHARE_MIN, StoryEvents.SHARE_MAX) }
		end
		if type(e.gift) == "table" then
			local gold = math.max(0, math.floor(num(e.gift.gold) or 0))
			local troops = math.max(0, math.floor(num(e.gift.troops) or 0))
			if gold > 0 or troops > 0 then
				ev.gift = { from = if type(e.gift.from) == "string" then e.gift.from else "", gold = gold, troops = troops }
			end
		end
		if
			ev.say == nil
			and ev.scene == nil
			and ev.ping == nil
			and ev.fx == nil
			and ev.nuke == nil
			and ev.attack == nil
			and ev.gift == nil
		then
			continue
		end
		if ev.when == "after" then
			local src = ids[ev.after]
			if src == nil then
				continue
			end
		end
		table.insert(out, ev)
		ev.n = #out
		if ev.id ~= nil and ids[ev.id] == nil then
			ids[ev.id] = ev
		end
	end
	return out
end

-- ---------------------------------------------------------------------------------------------
-- When
-- ---------------------------------------------------------------------------------------------

function StoryEvents.new_run(events: { any }?): any
	return { events = events or {}, fired = {} :: { [number]: number }, by_id = {} :: { [string]: number }, count = 0 }
end

--- Has event `ev`'s moment come? (facts: see due)
function StoryEvents.ready(run: any, ev: any, facts: any): boolean
	local t = num(facts.t) or 0
	if ev.when == "at" then
		return t >= ev.value
	elseif ev.when == "land" then
		local v = num(facts.land)
		return v ~= nil and v >= ev.value - 1e-9
	elseif ev.when == "boss_land" then
		local v = num(facts.boss_land)
		return v ~= nil and v >= ev.value - 1e-9
	elseif ev.when == "after" then
		local t0 = run.by_id[ev.after]
		return t0 ~= nil and t >= t0 + ev.value
	end
	return false
end

--- The event to fire now, or nil. facts: t (match seconds: the on-screen clock), land (the player's
--- share of the land), boss_land (the boss's; nil: no boss, or he is out), over (the match is
--- decided), hold (the tutorial's steps run), busy (a story card is up, or has just gone), radio_full
--- (the radio has no room for another line). The first event whose moment has come, in the data's
--- order; when that one has to wait (busy; a line and no room on the radio), nothing does.
function StoryEvents.due(run: any, facts: any): any
	if run == nil or facts == nil or facts.over or facts.hold then
		return nil
	end
	for _, ev in run.events do
		if run.fired[ev.n] == nil and StoryEvents.ready(run, ev, facts) then
			if facts.busy or (ev.say ~= nil and facts.radio_full) then
				return nil
			end
			return ev
		end
	end
	return nil
end

--- Event `ev` fired at match second `t`.
function StoryEvents.mark(run: any, ev: any, t: number)
	if run.fired[ev.n] == nil then
		run.count += 1
	end
	run.fired[ev.n] = t
	if ev.id ~= nil then
		run.by_id[ev.id] = t
	end
end

--- Event number `key` (1..n, a number or its digits) or the event with id `key`.
function StoryEvents.find(run: any, key: any): any
	if run == nil then
		return nil
	end
	local n = tonumber(key)
	if n ~= nil then
		return run.events[math.floor(n)]
	end
	for _, ev in run.events do
		if ev.id == key then
			return ev
		end
	end
	return nil
end

--- "3 m02_plan boss_land=0.06: scene(3) ping=boss_border [fired 75s]"
function StoryEvents.describe(ev: any, run: any?): string
	local when = if ev.when == "after"
		then string.format("after=%s+%ds", ev.after, ev.value)
		elseif ev.when == "at" then string.format("at=%ds", ev.value)
		else string.format("%s=%.3g", ev.when, ev.value)
	local what = {}
	if ev.say ~= nil then
		table.insert(what, "say(" .. ev.say.who .. ")")
	end
	if ev.scene ~= nil then
		table.insert(what, string.format("scene(%d)", #ev.scene))
	end
	if ev.ping ~= nil then
		table.insert(what, "ping=" .. ev.ping)
	end
	if ev.nuke ~= nil then
		table.insert(what, "nuke=" .. ev.nuke.kind)
	end
	if ev.attack ~= nil then
		table.insert(what, string.format("attack=%.2f", ev.attack.share))
	end
	if ev.gift ~= nil then
		table.insert(what, string.format("gift=%s:%d/%d", ev.gift.from, ev.gift.gold, ev.gift.troops))
	end
	if ev.fx ~= nil then
		table.insert(what, "fx=" .. ev.fx)
	end
	local fired = if run ~= nil and run.fired[ev.n] ~= nil then string.format(" [fired %ds]", math.floor(run.fired[ev.n])) else ""
	return string.format("%d %s %s: %s%s", ev.n, ev.id or "-", when, table.concat(what, " "), fired)
end

-- ---------------------------------------------------------------------------------------------
-- Where (the local Sim)
-- ---------------------------------------------------------------------------------------------

local function owner_at(sim: any, t: number): number
	return readi32(sim.owner, t * 4)
end

local function alive(sim: any, id: number): boolean
	return id ~= nil and id > 0 and sim.o_alive[id] == 1 and (sim.o_tiles[id] or 0) > 0
end
StoryEvents.alive = alive

--- `id`'s capital: the tile it started on while it still holds it, else the middle of its land; -1
--- for an owner with no land.
function StoryEvents.capital(sim: any, id: number): number
	if id == nil or id <= 0 or (sim.o_tiles[id] or 0) <= 0 then
		return -1
	end
	local st = sim.o_spawn_tile[id]
	if st ~= nil and st >= 0 and owner_at(sim, st) == id then
		return st
	end
	return sim:centre_tile(id)
end

--- Calls f(t) for every tile of `id`'s border list.
local function each_border(sim: any, id: number, f: (number) -> ())
	local bnext = sim.bnext
	local t = sim.bhead[id]
	local guard = (sim.bcount[id] or 0) + 1
	while t ~= nil and t ~= -1 and guard > 0 do
		f(t)
		t = readi32(bnext, t * 4)
		guard -= 1
	end
end

--- Up to `limit` of `a`'s border tiles that touch `b`'s land, spread along the shared border.
function StoryEvents.front(sim: any, a: number, b: number, limit: number): { number }
	local out = {}
	if a <= 0 or b <= 0 or (sim.o_tiles[a] or 0) <= 0 or (sim.o_tiles[b] or 0) <= 0 then
		return out
	end
	local owner, W, NW = sim.owner, sim.W, sim.N - sim.W
	each_border(sim, a, function(t: number)
		local x = t % W
		if
			(x > 0 and readi32(owner, (t - 1) * 4) == b)
			or (x < W - 1 and readi32(owner, (t + 1) * 4) == b)
			or (t >= W and readi32(owner, (t - W) * 4) == b)
			or (t < NW and readi32(owner, (t + W) * 4) == b)
		then
			table.insert(out, t)
		end
	end)
	if #out > limit then
		local picked = table.create(limit)
		for k = 1, limit do
			picked[k] = out[math.floor((k - 0.5) * #out / limit) + 1]
		end
		out = picked
	end
	return out
end

--- Up to `limit` of `id`'s border tiles, the nearest to tile `to` first.
local function nearest_border(sim: any, id: number, to: number, limit: number): { number }
	local all = {}
	if to < 0 then
		return all
	end
	local range_d2 = sim.range_d2
	each_border(sim, id, function(t: number)
		table.insert(all, { t, range_d2(t, to) })
	end)
	table.sort(all, function(p, q)
		return p[2] < q[2] or (p[2] == q[2] and p[1] < q[1])
	end)
	local out = {}
	for k = 1, math.min(limit, #all) do
		out[k] = all[k][1]
	end
	return out
end

--- A tile of `a`'s land on its border with `b` (the one nearest `b`'s capital); not touching: `a`'s
--- border tile nearest `b`'s capital; -1 when either has no land.
function StoryEvents.border_tile(sim: any, a: number, b: number): number
	if not alive(sim, a) or not alive(sim, b) then
		return -1
	end
	local bcap = StoryEvents.capital(sim, b)
	local cands = StoryEvents.front(sim, a, b, StoryEvents.CANDIDATES)
	if #cands == 0 then
		cands = nearest_border(sim, a, bcap, 1)
	end
	local best, best_d = -1, math.huge
	for _, t in cands do
		local d = if bcap >= 0 then sim.range_d2(t, bcap) else 0
		if d < best_d then
			best, best_d = t, d
		end
	end
	return best
end

--- Where the boss's bomb of `kind` lands (see the header): -1 when the player's land has no such room.
function StoryEvents.nuke_target(sim: any, boss: number, me: number, kind: number): number
	if not alive(sim, me) then
		return -1
	end
	local _, outer = sim.R.nuke_radii(kind)
	local cap = StoryEvents.capital(sim, me)
	if cap < 0 then
		return -1
	end
	local bcap = if alive(sim, boss) then StoryEvents.capital(sim, boss) else -1
	local cands = if bcap >= 0 then StoryEvents.front(sim, me, boss, StoryEvents.CANDIDATES) else {}
	if #cands == 0 then
		cands = nearest_border(sim, me, bcap, StoryEvents.CANDIDATES)
	end
	local range_d2 = sim.range_d2
	local push = math.min(outer * StoryEvents.PUSH, StoryEvents.PUSH_MAX)
	local need = outer + StoryEvents.CAPITAL_GAP
	local need2 = need * need
	local best, best_d = -1, math.huge
	for _, b in cands do
		-- the tile of the player's within `push` of the border tile that is nearest the capital and
		-- still `need` away from it: as far inland as the capital allows
		local pick, pd = -1, math.huge
		local d0 = range_d2(b, cap)
		if d0 >= need2 then
			pick, pd = b, d0
		end
		if push >= 1 then
			for _, t in sim:disk_tiles(b, push, true) do
				if owner_at(sim, t) == me then
					local d = range_d2(t, cap)
					if d >= need2 and d < pd then
						pick, pd = t, d
					end
				end
			end
		end
		if pick >= 0 then
			-- (of those, the one at the front facing the boss)
			local score = if bcap >= 0 then range_d2(b, bcap) else -d0
			if score < best_d then
				best, best_d = pick, score
			end
		end
	end
	return best
end

--- The tile ping `ping` (Data/Campaign EVENT_PINGS) points at, or -1. `nuke_tile`: where this event's
--- bomb lands (its "player_border").
function StoryEvents.ping_tile(sim: any, ping: string, me: number, boss: number, nuke_tile: number?): number
	if ping == "player_capital" then
		return StoryEvents.capital(sim, me)
	elseif ping == "boss_capital" then
		return if alive(sim, boss) then StoryEvents.capital(sim, boss) else -1
	elseif ping == "player_border" then
		if nuke_tile ~= nil and nuke_tile >= 0 then
			return nuke_tile
		end
		local t = StoryEvents.border_tile(sim, me, boss)
		return if t >= 0 then t else StoryEvents.capital(sim, me)
	elseif ping == "boss_border" then
		local t = StoryEvents.border_tile(sim, boss, me)
		return if t >= 0 then t elseif alive(sim, boss) then StoryEvents.capital(sim, boss) else -1
	end
	return -1
end

-- ---------------------------------------------------------------------------------------------
-- What the sim does
-- ---------------------------------------------------------------------------------------------

--- The boss launches a bomb of `kind_name` at the player (see the header). `tile`: the target worked out
--- before (it is used while it is still the player's). -> launched, the target, how ("silo" |
--- "capital" | why not: "nobody" | "allied" | "no room")
function StoryEvents.nuke(sim: any, boss: number, me: number, kind_name: string, tile: number?): (boolean, number, string)
	if boss == me or not alive(sim, boss) or not alive(sim, me) then
		return false, -1, "nobody"
	end
	if sim:allied(boss, me) then
		return false, -1, "allied"
	end
	local kind = Defs.nuke_kind_from_name(kind_name)
	if kind ~= Defs.N_ATOM and kind ~= Defs.N_HYDROGEN then
		kind, kind_name = Defs.N_ATOM, "atom"
	end
	local t = tile or -1
	if t < 0 or t >= sim.N or owner_at(sim, t) ~= me then
		t = StoryEvents.nuke_target(sim, boss, me, kind)
	end
	if t < 0 and kind == Defs.N_HYDROGEN then
		-- (no room for the big one: the small one)
		kind, kind_name = Defs.N_ATOM, "atom"
		t = StoryEvents.nuke_target(sim, boss, me, kind)
	end
	if t < 0 then
		return false, -1, "no room"
	end
	-- the boss pays; short of gold, it is given the gold first (the story happens whatever its purse)
	local cost = math.max(0, Rules.nuke_cost(kind_name, sim.mirvs_launched))
	sim.o_gold[boss] = math.max(sim.o_gold[boss], cost)
	-- a loaded silo of its own: the Sim's own launch (its every rule)
	if sim:struct_count(boss, Defs.S_SILO) > 0 and sim:launch_nuke(boss, kind_name, t) then
		return true, t, "silo"
	end
	-- none: from its capital, the steps of Sim.launch_nuke without the silo
	local from = StoryEvents.capital(sim, boss)
	sim.o_gold[boss] -= cost
	local R = sim.R
	local arc = R.munition_arc(sim.W, sim.H, from, t, kind)
	local n = sim:_spawn_nuke(kind, boss, from, t, R.nuke_arc_ticks(arc, kind), arc)
	n.target_owner = me
	sim.nukes_launched += 1
	sim:add_grudge(me, boss, Rules.NUKE_GRUDGE_TICKS)
	sim.o_attacked_tick[me] = sim.tick
	local title = Defs.NUKE_TITLES[kind]
	sim:msg(me, Defs.MSG_ALERT, string.format("%s launched %s at you!", sim.o_name[boss], sim.a_an(title)))
	sim:_break_nuked_alliances(boss, t, kind)
	sim:_on_nuke_launched(boss, me, kind)
	return true, t, "capital"
end

--- The boss sends `share` of its troops at the player: over the shared border, else by boat to the
--- player's coast. -> sent, how ("land" | "boat" | why not: "nobody" | "allied" | "shielded" | "no way")
function StoryEvents.attack(sim: any, boss: number, me: number, share: number): (boolean, string)
	if boss == me or not alive(sim, boss) or not alive(sim, me) then
		return false, "nobody"
	end
	if sim:allied(boss, me) then
		return false, "allied"
	end
	if sim:shielded(me) then
		return false, "shielded"
	end
	local r = math.clamp(num(share) or 0.3, StoryEvents.SHARE_MIN, StoryEvents.SHARE_MAX)
	if sim:borders(boss, me) then
		local t = StoryEvents.border_tile(sim, me, boss)
		if t >= 0 and sim:intent_attack(boss, t, r) then
			return true, "land"
		end
	end
	local coast = sim:own_coast_tile(me)
	if coast >= 0 and sim:launch_boat(boss, coast, r) then
		return true, "boat"
	end
	return false, "no way"
end

--- `name` (the giver) sends the player `gold` and `troops` (as the player sees them: TROOP_UNIT times
--- that in the Sim). -> given, the message the player gets
function StoryEvents.gift(sim: any, me: number, name: string, gold: number?, troops: number?): (boolean, string)
	if not alive(sim, me) then
		return false, ""
	end
	local g = math.max(0, math.floor(num(gold) or 0))
	local want = math.max(0, math.floor(num(troops) or 0)) * StoryEvents.TROOP_UNIT
	local got = 0
	if want > 0 then
		-- (troops over the cap snap back to it on the next tick: a full army takes none)
		local cap = num(sim.o_cap[me]) or 0
		local room = if cap > 0 then math.max(0, cap - sim.o_troops[me]) else want
		got = math.floor(math.min(want, room))
		sim.o_troops[me] += got
	end
	if g > 0 then
		sim:add_bonus_gold(me, g, StoryEvents.capital(sim, me))
	end
	local parts = {}
	if g > 0 then
		table.insert(parts, NumberFormat.render_number(g) .. " gold")
	end
	if got >= 1 then
		table.insert(parts, NumberFormat.render_troops(got) .. " troops")
	end
	local who = if type(name) == "string" and name ~= "" then name else "A friend"
	local text = if #parts > 0
		then string.format("%s sent you %s", who, table.concat(parts, " and "))
		else string.format("%s sent help, but your army is full", who)
	sim:msg(me, Defs.MSG_GOOD, text)
	return true, text
end

return StoryEvents
