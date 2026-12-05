--!nonstrict
-- A story mission's objectives in play (this fork, round 5; Data/CampaignOps has the data and the
-- rules). Pure logic, no instances: UI/CampaignRun owns a run and steps it, UI/ObjectiveTracker shows
-- its lines in the goal pill, UI/ObjectiveMarkers its spots on the map, tests/campaign_ops.luau runs it
-- on a real Sim.
--
-- Reads go through a VIEW (the client's GameState mirror in a match: view_of_state; the Sim itself in
-- a test: view_of_sim), so a check every half second costs no settled Sim step. The few moves an
-- objective makes in the match go through the local Sim (`sim_fn()` gives it, the tick in progress
-- finished first: Session.local_sim), the way UI/StoryEvents' moves do:
--   * destroy: the boss's structures are built for him (Sim.add_struct on valid sites of his land)
--   * protect: the ally joins your side (Sim.form_alliance; renewed in its last window), and the
--     boss attacks it at its waves (StoryEvents.attack)
--   * survive: the boss and the other rivals attack you at the waves
--   * charge: when the Eraser's charge runs out, a disk of your land goes blank (Sim.set_owner 0:
--     no fallout), never near your capital
--
--   ObjectiveRun.new(level_id) -> run            run.items = { Item } (main first, then the bonus slots)
--   ObjectiveRun.opts(level, lend?) -> opts      the solo match's opts: the level's, with the allies
--                                                 the mission brings appended to `rivals`, and `lend`
--   ObjectiveRun.step(run, view, sim_fn, t, hold?) -> { Out }   t = match seconds; hold: the tutorial
--                                                 runs (nothing starts). Out = { say = line } |
--                                                 { fx = name } | { ping = tile, color = "red"|"green"|
--                                                 "amber" } | { log = text }
--   ObjectiveRun.main_ok(run) -> boolean         the main objective is done (or, protect, standing)
--   ObjectiveRun.main_failed(run) -> boolean     ... has failed: the mission is lost
--   ObjectiveRun.bonus_done(run, t) -> { [slot] = boolean }   at the win (par: within its minutes)
--   ObjectiveRun.stars_now(run, t) -> 1..3       what a win now would bring
--   ObjectiveRun.marks(run) -> { Mark }          { tile, label, mark, state, r? (tiles: a zone), slot }
--   ObjectiveRun.describe(run, t) -> { string }  one line an item (dev `obj`)
--   ObjectiveRun.force(run, slot, state)         dev: an item done / failed now
--   ObjectiveRun.view_of_state(gs, me, rivals), ObjectiveRun.view_of_sim(sim, me, rivals)
--
-- Item = { obj, slot (0 main, 1..2 bonus), kind, state ("wait" | "active" | "done" | "failed"), text,
--   progress (a short string: "2/3", "0:42", "Wave 2/4"), spots? { { tile, taken } }, need?, held?,
--   zone? { tile, r, tiles }, sids?, ally?, waves_fired?, fire_at?, ... }

local UICtx = require("./UICtx")
local Defs = UICtx.core("Defs")
local Ops = UICtx.data("CampaignOps")
local StoryEvents = require("./StoryEvents")

local ObjectiveRun = {}

--- How often (match seconds) the objectives are looked at.
ObjectiveRun.CHECK_S = 0.5
--- The boss's land before his structures are built (tiles), and how long that may be waited for
--- before the objective asks only for what stands (match seconds after the start).
ObjectiveRun.DESTROY_MIN_TILES = 1500
ObjectiveRun.DESTROY_GIVE_UP_S = 240
--- A built structure the view has never shown counts as gone only after this long (match seconds).
ObjectiveRun.DESTROY_SEEN_S = 10
--- A fixed spot is snapped to land (or a coast) within this many tiles.
ObjectiveRun.SNAP_R = 60
--- Spots around a capital are at least this share of `dist`'s max apart.
ObjectiveRun.SPREAD = 0.6
--- The Eraser's pulse never comes closer to your capital than its radius plus this (tiles).
ObjectiveRun.CAPITAL_GAP = 4
--- The ally's alliance is renewed when it has this many ticks left.
ObjectiveRun.RENEW_TICKS = 250
--- A wave on an ally the boss cannot reach: this many others (biggest first) are asked.
ObjectiveRun.WAVE_TRIES = 8

local KIND_TRIBE = Defs.KIND_TRIBE
local readi32 = buffer.readi32

local function fmt(s: number): string
	s = math.max(0, math.floor(s + 0.5))
	return string.format("%d:%02d", s // 60, s % 60)
end
ObjectiveRun.fmt = fmt

-- =============================================================================================
-- Views
-- =============================================================================================

--- A view on the client's GameState (the match on screen).
function ObjectiveRun.view_of_state(gs: any, me: number, rivals: { number }?): any
	local v = { me = me, rivals = rivals or {}, map = gs.map, W = gs.W or gs.map.W, H = gs.H or gs.map.H }
	v.N = v.W * v.H
	v.playing = gs.phase == Defs.PHASE_PLAYING
	function v.owner_at(t: number): number
		return gs:tile_owner(t)
	end
	function v.owner(id: number): any
		if id == nil or id <= 0 then
			return nil
		end
		local o = gs.owners[id]
		if o == nil then
			return nil
		end
		return { id = id, alive = o.alive and o.spawned, spawned = o.spawned, spawn_tile = o.spawn_tile, tiles = o.tiles, killer = o.killer, kind = o.kind, name = o.name }
	end
	function v.each_owner(f: (any) -> ())
		for id in gs.owners do
			local o = v.owner(id)
			if o ~= nil then
				f(o)
			end
		end
	end
	function v.struct_owner(sid: number): number
		local s = gs.structures[sid]
		return if s ~= nil then s.owner else -1
	end
	function v.built(id: number, kind: number): number
		return gs:built_count(id, kind)
	end
	function v.allied(a: number, b: number): boolean
		return gs:are_allies(a, b)
	end
	return v
end

--- A view on a Sim (tests; the Sim's own arrays).
function ObjectiveRun.view_of_sim(sim: any, me: number, rivals: { number }?): any
	local v = { me = me, rivals = rivals or {}, map = sim.map, W = sim.W, H = sim.H, N = sim.N }
	v.playing = sim.phase == Defs.PHASE_PLAYING
	function v.owner_at(t: number): number
		if t < 0 or t >= sim.N then
			return 0
		end
		return readi32(sim.owner, t * 4)
	end
	function v.owner(id: number): any
		if id == nil or id <= 0 or id > sim.owner_total then
			return nil
		end
		local spawned = sim.o_spawned[id] == 1
		return {
			id = id,
			alive = spawned and sim.o_alive[id] == 1 and (sim.o_tiles[id] or 0) > 0,
			spawned = spawned,
			spawn_tile = sim.o_spawn_tile[id] or -1,
			tiles = sim.o_tiles[id] or 0,
			killer = sim.o_killer[id] or 0,
			kind = sim.o_kind[id],
			name = sim.o_name[id],
		}
	end
	function v.each_owner(f: (any) -> ())
		for id = 1, sim.owner_total do
			f(v.owner(id))
		end
	end
	function v.struct_owner(sid: number): number
		local s = sim.structs[sid]
		return if s ~= nil and not s.dead then s.owner else -1
	end
	function v.built(id: number, kind: number): number
		return sim.o_built[id * sim.STRUCT_KINDS + kind] or 0
	end
	function v.allied(a: number, b: number): boolean
		return sim:allied(a, b)
	end
	return v
end

-- =============================================================================================
-- Places
-- =============================================================================================

local function contestable(map: any, t: number): boolean
	return t >= 0 and t < map.W * map.H and map:is_contestable(t)
end

--- The tile at (x, y) of the map picture (0..1), snapped to the nearest contestable land (a coastal
--- tile with `coast`) within SNAP_R tiles; -1 when there is none that close.
function ObjectiveRun.snap(map: any, x: number, y: number, coast: boolean?): number
	local W, H = map.W, map.H
	local cx = math.clamp(math.floor(x * W), 0, W - 1)
	local cy = math.clamp(math.floor(y * H), 0, H - 1)
	local function ok(t: number): boolean
		if not contestable(map, t) then
			return false
		end
		return not coast or map:is_coastal(t)
	end
	local c = cy * W + cx
	if ok(c) then
		return c
	end
	for r = 1, ObjectiveRun.SNAP_R do
		local best, bd = -1, math.huge
		for dy = -r, r do
			local yy = cy + dy
			if yy < 0 or yy >= H then
				continue
			end
			for _, dx in (if math.abs(dy) == r then nil else { -r, r }) or {} do
				local xx = cx + dx
				if xx >= 0 and xx < W then
					local t = yy * W + xx
					local d = dx * dx + dy * dy
					if d < bd and ok(t) then
						best, bd = t, d
					end
				end
			end
			if math.abs(dy) == r then
				for dx = -r, r do
					local xx = cx + dx
					if xx >= 0 and xx < W then
						local t = yy * W + xx
						local d = dx * dx + dy * dy
						if d < bd and ok(t) then
							best, bd = t, d
						end
					end
				end
			end
		end
		if best >= 0 then
			return best
		end
	end
	return -1
end

--- The contestable tiles of a disk of `r` tiles around `center`.
local function disk(map: any, center: number, r: number): { number }
	local W, H = map.W, map.H
	local cx, cy = center % W, center // W
	local out = {}
	local ri = math.ceil(r)
	local r2 = r * r
	for dy = -ri, ri do
		local y = cy + dy
		if y < 0 or y >= H then
			continue
		end
		for dx = -ri, ri do
			local x = cx + dx
			if x >= 0 and x < W and dx * dx + dy * dy <= r2 then
				local t = y * W + x
				if map:is_contestable(t) then
					table.insert(out, t)
				end
			end
		end
	end
	return out
end
ObjectiveRun.disk = disk

local function d2(W: number, a: number, b: number): number
	local dx = a % W - b % W
	local dy = a // W - b // W
	return dx * dx + dy * dy
end

--- `count` spots on contestable land around `anchor`, `dmin`..`dmax` tiles away, spread round it
--- (none within SPREAD x dmax of another). `bad(t)`: a tile that must not be picked.
function ObjectiveRun.ring(map: any, anchor: number, count: number, dmin: number, dmax: number, bad: ((number) -> boolean)?): { number }
	local W = map.W
	local out = {}
	if anchor < 0 then
		return out
	end
	local ax, ay = anchor % W, anchor // W
	local phase = (anchor % 360) * math.pi / 180
	local apart2 = (ObjectiveRun.SPREAD * dmax) ^ 2
	local steps = 24
	for k = 0, steps - 1 do
		if #out >= count then
			break
		end
		-- (the first `count` directions evenly round, then the ones between)
		local a = phase + 2 * math.pi * ((k % count) / count + (k // count) / (count * (steps // count)))
		for s = 0, 6 do
			local d = dmax - (dmax - dmin) * s / 6
			local x = math.floor(ax + math.cos(a) * d + 0.5)
			local y = math.floor(ay + math.sin(a) * d + 0.5)
			if x < 0 or y < 0 or x >= W or y >= map.H then
				continue
			end
			local t = y * W + x
			if not contestable(map, t) or (bad ~= nil and bad(t)) then
				continue
			end
			local far = true
			for _, o in out do
				if d2(W, o, t) < apart2 then
					far = false
					break
				end
			end
			if far then
				table.insert(out, t)
				break
			end
		end
	end
	return out
end

-- =============================================================================================
-- The run
-- =============================================================================================

function ObjectiveRun.new(level_id: string?): any
	local run = { level = level_id, items = {}, next_t = 0.0, last_t = nil :: number?, logs = {} }
	for _, e in Ops.list(level_id) do
		local obj = e.obj
		table.insert(run.items, {
			obj = obj,
			slot = e.slot,
			kind = obj.kind,
			state = "wait",
			text = Ops.text(obj),
			progress = "",
			said = {},
		})
	end
	return run
end

--- The solo match's opts for `level`: a shallow copy, the mission's allies added to `rivals` (after
--- the boss and the others: rival 1 stays the boss), and the Arsenal keys it lends as `lend`.
function ObjectiveRun.opts(level: any): any
	local base = if type(level) == "table" and type(level.opts) == "table" then level.opts else {}
	local out = table.clone(base)
	local rivals = if type(base.rivals) == "table" then table.clone(base.rivals) else nil
	for _, e in Ops.list(if type(level) == "table" then level.id else nil) do
		local ally = e.obj.ally
		if e.obj.kind == "protect" and type(ally) == "table" and type(ally.name) == "string" then
			rivals = rivals or {}
			table.insert(rivals, { name = ally.name, smart = ally.smart == true })
		end
	end
	out.rivals = rivals
	local lend = Ops.lend(if type(level) == "table" then level.id else nil)
	out.lend = if #lend > 0 then lend else nil
	return out
end

--- Says item's line `key` (the mission's `lines`: start, done, fail, wave, lost, fire) once.
local function say(out: { any }, item: any, key: string)
	if item.said[key] then
		return
	end
	item.said[key] = true
	local run_lines = item.lines
	local l = if type(run_lines) == "table" then run_lines[key] else nil
	if type(l) == "table" then
		table.insert(out, { say = l })
	end
end

local function boss_of(view: any): number
	return tonumber(view.rivals[1]) or 0
end

--- The owner whose name is `name` (an ally the mission brought), or 0.
local function owner_named(view: any, name: string): number
	local id = 0
	view.each_owner(function(o: any)
		if id == 0 and o ~= nil and o.name == name and o.kind ~= KIND_TRIBE then
			id = o.id
		end
	end)
	return id
end

--- Sets an item's state (and says so once).
local function set_state(item: any, state: string, out: { any })
	if item.state == state then
		return
	end
	item.state = state
	if state == "active" then
		say(out, item, "start")
	elseif state == "done" then
		say(out, item, "done")
	elseif state == "failed" then
		say(out, item, "fail")
	end
end

-- (one per kind: called every CHECK_S while the item is not settled; `dt` = match seconds since the last)

local function step_capture(item: any, view: any, t: number, hold: boolean, out: { any })
	local obj = item.obj
	local map = view.map
	if item.spots == nil then
		if type(obj.targets) == "table" then
			local spots = {}
			for _, p in obj.targets do
				local tile = ObjectiveRun.snap(map, p.x, p.y, p.coast == true)
				if tile >= 0 then
					table.insert(spots, { tile = tile, taken = false })
				end
			end
			item.spots = spots
		else
			-- spots round a capital: once it stands and the match runs (the tutorial's steps are over)
			if hold or not view.playing then
				return
			end
			local anchor_id = if obj.near == "boss" then boss_of(view) else view.me
			local o = view.owner(anchor_id)
			if o == nil or not o.spawned or o.spawn_tile < 0 then
				-- (no boss in this match: the spots go round the player)
				if obj.near == "boss" and anchor_id == 0 then
					o = view.owner(view.me)
				end
				if o == nil or not o.spawned or o.spawn_tile < 0 then
					return
				end
			end
			local W = view.W
			local dist = if type(obj.dist) == "table" then obj.dist else { 0.03, 0.05 }
			local me = view.me
			local tiles = ObjectiveRun.ring(map, o.spawn_tile, math.max(1, obj.count or 1), dist[1] * W, dist[2] * W, function(tt: number): boolean
				return view.owner_at(tt) == me
			end)
			local spots = {}
			for _, tile in tiles do
				table.insert(spots, { tile = tile, taken = false })
			end
			item.spots = spots
			table.insert(out, { log = string.format("capture: %d spots round %d", #spots, o.spawn_tile) })
		end
		local n = #item.spots
		item.need = math.clamp(math.floor(tonumber(obj.need) or n), 0, n)
		if n > 0 then
			table.insert(out, { ping = item.spots[1].tile, color = "amber" })
		end
	end
	if item.state == "wait" then
		set_state(item, "active", out)
	end
	local got = 0
	for _, s in item.spots do
		if not s.taken and view.owner_at(s.tile) == view.me then
			s.taken = true
		end
		if s.taken then
			got += 1
		end
	end
	item.progress = string.format("%d/%d", got, item.need)
	if got >= item.need then
		set_state(item, "done", out)
	end
end

--- The zone of a hold / charge item (built once).
local function zone_of(item: any, view: any): any
	if item.zone == nil then
		local obj = item.obj
		local center = ObjectiveRun.snap(view.map, obj.x or 0.5, obj.y or 0.5, false)
		local r = math.max(3, (tonumber(obj.r) or 0.03) * view.W)
		item.zone = { tile = center, r = r, tiles = if center >= 0 then disk(view.map, center, r) else {} }
	end
	return item.zone
end

--- The share of a zone's land the player holds.
local function zone_share(view: any, z: any): number
	local n = #z.tiles
	if n == 0 then
		return 0
	end
	local mine = 0
	local me = view.me
	for _, t in z.tiles do
		if view.owner_at(t) == me then
			mine += 1
		end
	end
	return mine / n
end

local function step_hold(item: any, view: any, t: number, dt: number, out: { any })
	local obj = item.obj
	local z = zone_of(item, view)
	if item.state == "wait" then
		set_state(item, "active", out)
		item.held = 0.0
		if z.tile >= 0 then
			table.insert(out, { ping = z.tile, color = "amber" })
		end
	end
	if #z.tiles == 0 then
		set_state(item, "done", out) -- (a zone with no land: nothing to hold)
		return
	end
	local need = tonumber(obj.seconds) or 60
	local share = zone_share(view, z)
	local on = view.playing and share >= (tonumber(obj.share) or 0.5) - 1e-9
	if on then
		item.held += dt
		item.lost_said = false
	elseif item.held > 0 and item.was_on and not item.lost_said then
		item.lost_said = true
		item.said.lost = nil
		say(out, item, "lost")
	end
	item.was_on = on
	item.share = share
	item.progress = string.format("%s/%s", fmt(math.min(item.held, need)), fmt(need))
	if item.held >= need then
		set_state(item, "done", out)
	end
end

local function step_charge(item: any, view: any, t: number, dt: number, sim_fn: () -> any, out: { any })
	local obj = item.obj
	local z = zone_of(item, view)
	if item.state == "wait" then
		-- (active from the spawn phase on: the site shows where to land; the clock is match time, 0 then)
		set_state(item, "active", out)
		item.held = 0.0
		item.fire_at = t + (tonumber(obj.seconds) or 600)
		item.pulses = 0
		if z.tile >= 0 then
			table.insert(out, { ping = z.tile, color = "red" })
		end
		table.insert(out, { fx = "eraser_charge" })
	end
	local need = tonumber(obj.hold) or 30
	local share = zone_share(view, z)
	local on = view.playing and share >= (tonumber(obj.share) or 0.5) - 1e-9
	if on then
		item.held += dt
	end
	item.share = share
	if item.held >= need or #z.tiles == 0 then
		item.progress = "Off"
		set_state(item, "done", out)
		return
	end
	if t >= item.fire_at then
		item.pulses += 1
		item.fire_at = t + (tonumber(obj.again) or 240)
		local wiped, center = ObjectiveRun.pulse(sim_fn(), view, z.tile, math.max(3, (tonumber(obj.wipe) or 0.02) * view.W))
		item.said.fire = nil
		say(out, item, "fire")
		table.insert(out, { fx = "whiteout_pulse" })
		if center >= 0 then
			table.insert(out, { ping = center, color = "red" })
		end
		table.insert(out, { log = string.format("charge: pulse %d wiped %d tiles at %d", item.pulses, wiped, center) })
	end
	if on then
		item.progress = string.format("%s/%s", fmt(item.held), fmt(need))
	else
		item.progress = fmt(item.fire_at - t)
	end
end

--- The Eraser pulses: a disk of `me`'s land of radius `r` round the border tile nearest `site` (never
--- within r + CAPITAL_GAP of the capital) goes blank. -> tiles wiped, the centre (-1: none).
function ObjectiveRun.pulse(sim: any, view: any, site: number, r: number): (number, number)
	if sim == nil then
		return 0, -1
	end
	local me = view.me
	if not StoryEvents.alive(sim, me) then
		return 0, -1
	end
	local cap = StoryEvents.capital(sim, me)
	local need2 = (r + ObjectiveRun.CAPITAL_GAP) ^ 2
	local range_d2 = sim.range_d2
	-- the player's border tiles, nearest the site first
	local cands = {}
	local t = sim.bhead[me]
	local guard = (sim.bcount[me] or 0) + 1
	while t ~= nil and t ~= -1 and guard > 0 do
		table.insert(cands, t)
		t = readi32(sim.bnext, t * 4)
		guard -= 1
	end
	local at = if site >= 0 then site else cap
	table.sort(cands, function(a, b)
		local da, db = range_d2(a, at), range_d2(b, at)
		return da < db or (da == db and a < b)
	end)
	local center = -1
	for _, c in cands do
		if cap < 0 or range_d2(c, cap) >= need2 then
			center = c
			break
		end
	end
	if center < 0 then
		return 0, -1
	end
	local n = 0
	for _, tt in sim:disk_tiles(center, r, true) do
		if readi32(sim.owner, tt * 4) == me and (cap < 0 or range_d2(tt, cap) >= need2) then
			sim:set_owner(tt, 0)
			n += 1
		end
	end
	if n > 0 then
		sim:msg(me, Defs.MSG_BAD, "The Eraser pulsed. Part of your land went blank")
	end
	return n, center
end

local function step_destroy(item: any, view: any, t: number, sim_fn: () -> any, out: { any })
	local obj = item.obj
	local boss = boss_of(view)
	local bo = view.owner(boss)
	if item.sids == nil then
		item.sids = {}
		item.tiles = {}
	end
	local want = math.max(1, math.floor(tonumber(obj.count) or 1))
	if #item.sids < want and not item.gave_up and view.playing then
		if bo ~= nil and bo.alive and bo.spawn_tile >= 0 and bo.tiles >= ObjectiveRun.DESTROY_MIN_TILES then
			local sim = sim_fn()
			if sim ~= nil then
				local before = #item.sids
				ObjectiveRun.build_for(sim, view, item, boss, bo.spawn_tile, want)
				if #item.sids > before then
					item.built_t = t
				end
			end
		end
		if #item.sids < want and (t >= ObjectiveRun.DESTROY_GIVE_UP_S or (bo ~= nil and bo.spawned and not bo.alive) or boss == 0) then
			item.gave_up = true
			table.insert(out, { log = string.format("destroy: gave up with %d of %d built", #item.sids, want) })
		end
	end
	if #item.sids == 0 then
		if item.gave_up then
			item.progress = "-"
			set_state(item, "done", out) -- (nothing could be built: nothing to take)
		end
		return
	end
	if item.state == "wait" and (#item.sids >= want or item.gave_up) then
		set_state(item, "active", out)
		table.insert(out, { ping = item.tiles[1], color = "red" })
	end
	if item.state == "wait" then
		return
	end
	-- (a structure the view has not shown yet is not gone: the client's mirror gets a new one a tick
	-- or two after the Sim builds it. Gone = seen once and missing now, or still missing after
	-- DESTROY_SEEN_S)
	item.seen = item.seen or {}
	local got = 0
	for i, sid in item.sids do
		local own = view.struct_owner(sid)
		if own >= 0 then
			item.seen[sid] = true
		end
		local gone = own < 0 and (item.seen[sid] == true or t - (item.built_t or t) > ObjectiveRun.DESTROY_SEEN_S)
		if gone or own == view.me then
			got += 1
			item.tiles[i] = -1
		end
	end
	item.progress = string.format("%d/%d", got, #item.sids)
	if got >= #item.sids then
		set_state(item, "done", out)
	end
end

--- Builds the boss's structures of a destroy item on valid sites of his land round his capital: the
--- valid sites within his land's reach, picked far apart (the first the farthest from the capital
--- within `dist`'s max, each next the farthest from those already picked).
function ObjectiveRun.build_for(sim: any, view: any, item: any, boss: number, anchor: number, want: number)
	local obj = item.obj
	local kind = Ops.STRUCTS[obj.struct] or Defs.S_FACTORY
	local W = view.W
	local dist = if type(obj.dist) == "table" then obj.dist else { 0.012, 0.03 }
	local reach = math.max(dist[2] * W, math.sqrt((sim.o_tiles[boss] or 0) / math.pi))
	local dmin2 = (dist[1] * W) ^ 2
	local sites = {}
	for _, t in disk(view.map, anchor, reach) do
		if readi32(sim.owner, t * 4) == boss and d2(W, t, anchor) >= dmin2 and sim:valid_site(boss, kind, t) then
			table.insert(sites, t)
		end
	end
	local picked = {}
	for _, t in item.tiles do
		if t >= 0 then
			table.insert(picked, t)
		end
	end
	local far2 = (dist[2] * W) ^ 2
	while #item.sids < want and #sites > 0 do
		local best, bd = -1, -1
		for _, t in sites do
			local score
			if #picked == 0 then
				-- (the first: as far out as `dist` allows, not past it)
				local d = d2(W, t, anchor)
				score = if d <= far2 then d else far2 - (d - far2)
			else
				score = math.huge
				for _, p in picked do
					score = math.min(score, d2(W, t, p))
				end
			end
			if score > bd or (score == bd and t < best) then
				best, bd = t, score
			end
		end
		if best < 0 then
			break
		end
		if sim:valid_site(boss, kind, best) then
			local s = sim:add_struct(kind, boss, best)
			table.insert(item.sids, s.sid)
			table.insert(item.tiles, best)
			table.insert(picked, best)
		end
		-- (the sites too close to it are no longer valid: the next pass skips them)
		local keep = {}
		for _, t in sites do
			if t ~= best and sim:valid_site(boss, kind, t) then
				table.insert(keep, t)
			end
		end
		sites = keep
	end
end

--- A wave on `target`: the boss attacks it; when he cannot reach it (no border, no coast), the biggest
--- commander or nation that can (never the player, the target or one allied with it). -> sent, how, who
function ObjectiveRun.wave_on(sim: any, view: any, target: number, share: number): (boolean, string, number)
	local boss = boss_of(view)
	local ok, how = StoryEvents.attack(sim, boss, target, share)
	if ok then
		return true, how, boss
	end
	local cands = {}
	view.each_owner(function(o: any)
		if o ~= nil and o.alive and o.kind ~= KIND_TRIBE and o.id ~= view.me and o.id ~= target and o.id ~= boss and not view.allied(o.id, target) then
			table.insert(cands, o)
		end
	end)
	table.sort(cands, function(a: any, b: any): boolean
		return (a.tiles or 0) > (b.tiles or 0)
	end)
	for i = 1, math.min(#cands, ObjectiveRun.WAVE_TRIES) do
		local ok2, how2 = StoryEvents.attack(sim, cands[i].id, target, share)
		if ok2 then
			return true, how2, cands[i].id
		end
	end
	return false, how, 0
end

local function step_protect(item: any, view: any, t: number, sim_fn: () -> any, out: { any })
	local obj = item.obj
	local ally_name = if type(obj.ally) == "table" then obj.ally.name else nil
	if item.ally == nil then
		item.ally = if type(ally_name) == "string" then owner_named(view, ally_name) else 0
		item.waves_fired = 0
	end
	local ally = item.ally
	if ally == 0 then
		if not view.playing then
			item.ally = nil -- (looked for again: the match may not show every commander yet)
			return
		end
		item.progress = "-"
		set_state(item, "done", out) -- (the ally never joined: nothing to protect)
		return
	end
	local o = view.owner(ally)
	if o == nil or not o.spawned or not view.playing then
		return
	end
	local me = view.me
	if item.state == "wait" then
		set_state(item, "active", out)
		table.insert(out, { ping = o.spawn_tile, color = "amber" })
	end
	if not o.alive then
		item.progress = "Fallen"
		set_state(item, "failed", out)
		return
	end
	item.tile = if view.owner_at(o.spawn_tile) == ally then o.spawn_tile else item.tile or o.spawn_tile
	item.progress = "Standing"
	-- the alliance: formed once both stand, renewed in its last window
	local waves = if type(obj.waves) == "table" then obj.waves else {}
	local at = if type(waves.at) == "table" then waves.at else {}
	local next_wave = at[item.waves_fired + 1]
	local need_sim = not view.allied(me, ally) or (next_wave ~= nil and t >= next_wave) or (item.renew_t or 0) <= t
	if not need_sim then
		return
	end
	local sim = sim_fn()
	if sim == nil then
		return
	end
	if not sim:has_alliance(me, ally) then
		sim:form_alliance(me, ally)
	else
		local key = sim.pair_key(me, ally)
		local left = (sim.ally_expires[key] or 0) - sim.tick
		if left <= ObjectiveRun.RENEW_TICKS then
			sim:extend_alliance(ally, me)
			sim:extend_alliance(me, ally)
		end
	end
	item.renew_t = t + 5
	if next_wave ~= nil and t >= next_wave then
		item.waves_fired += 1
		local ok, how, who = ObjectiveRun.wave_on(sim, view, ally, tonumber(waves.share) or 0.3)
		item.said.wave = nil
		say(out, item, "wave")
		table.insert(out, { ping = o.spawn_tile, color = "red" })
		table.insert(out, { log = string.format("protect: wave %d %s by %d (%s)", item.waves_fired, if ok then "sent" else "none", who, how) })
	end
end

local function step_survive(item: any, view: any, t: number, sim_fn: () -> any, out: { any })
	local obj = item.obj
	if not view.playing then
		return
	end
	local me = view.me
	local mo = view.owner(me)
	if mo == nil or not mo.spawned then
		return
	end
	if item.state == "wait" then
		item.waves_fired = 0
		set_state(item, "active", out)
		table.insert(out, { ping = mo.spawn_tile, color = "amber" })
	end
	local waves = if type(obj.waves) == "table" then obj.waves else {}
	local n = #waves
	local next_wave = waves[item.waves_fired + 1]
	if next_wave ~= nil and t >= next_wave then
		item.waves_fired += 1
		local sim = sim_fn()
		local sent = {}
		if sim ~= nil then
			local boss = boss_of(view)
			local ok, how = StoryEvents.attack(sim, boss, me, tonumber(obj.share) or 0.3)
			table.insert(sent, string.format("boss %s (%s)", if ok then "sent" else "none", how))
			local others = tonumber(obj.others) or 0
			if others > 0 then
				for i = 2, #view.rivals do
					local rid = view.rivals[i]
					local ro = view.owner(rid)
					if ro ~= nil and ro.alive and not view.allied(me, rid) then
						local ok2 = StoryEvents.attack(sim, rid, me, others)
						table.insert(sent, string.format("%d %s", rid, if ok2 then "sent" else "none"))
					end
				end
			end
		end
		item.said.wave = nil
		say(out, item, "wave")
		table.insert(out, { fx = "alarm" })
		table.insert(out, { ping = mo.spawn_tile, color = "red" })
		table.insert(out, { log = string.format("survive: wave %d/%d %s", item.waves_fired, n, table.concat(sent, ", ")) })
	end
	local held = view.owner_at(mo.spawn_tile) == me
	if not held and not item.lost_said then
		item.lost_said = true
		item.said.lost = nil
		say(out, item, "lost")
	elseif held then
		item.lost_said = false
	end
	local last = waves[n] or 0
	local settle = tonumber(obj.settle) or 30
	if item.waves_fired >= n and t >= last + settle then
		if held then
			item.progress = string.format("%d/%d", n, n)
			set_state(item, "done", out)
		else
			item.progress = "Retake it"
		end
	elseif not held then
		item.progress = "Retake it"
	elseif next_wave ~= nil then
		item.progress = string.format("Wave %d in %s", item.waves_fired + 1, fmt(next_wave - t))
	else
		item.progress = string.format("%d/%d", item.waves_fired, n)
	end
end

local function step_boss_capital(item: any, view: any, out: { any })
	local boss = boss_of(view)
	local bo = view.owner(boss)
	if boss == 0 or bo == nil then
		item.progress = "-"
		set_state(item, "done", out) -- (no boss in this match)
		return
	end
	if not bo.spawned or bo.spawn_tile < 0 or not view.playing then
		return
	end
	if item.state == "wait" then
		set_state(item, "active", out)
		item.tile = bo.spawn_tile
	end
	if view.owner_at(bo.spawn_tile) == view.me then
		item.progress = "Taken"
		set_state(item, "done", out)
	elseif not bo.alive then
		-- out of the match: by the player's hand it counts; a main objective counts either way (else
		-- the mission could never be won)
		if bo.killer == view.me or item.slot == 0 then
			item.progress = "Taken"
			set_state(item, "done", out)
		else
			item.progress = "Lost"
			set_state(item, "failed", out)
		end
	else
		item.progress = ""
	end
end

local function step_bonus(item: any, view: any, t: number, out: { any })
	local obj = item.obj
	local kind = item.kind
	local me = view.me
	if kind == "par" then
		local limit = (tonumber(obj.minutes) or 0) * 60
		if item.state == "wait" then
			item.state = "active"
		end
		if t > limit then
			item.progress = fmt(0)
			item.state = "failed"
		else
			item.progress = fmt(limit - t)
		end
		return
	end
	local mo = view.owner(me)
	if mo == nil or not mo.spawned then
		return
	end
	if item.state == "wait" then
		item.state = "active"
	end
	if kind == "build" then
		local k = Ops.STRUCTS[obj.struct] or Defs.S_CITY
		local n = math.max(1, math.floor(tonumber(obj.n) or 1))
		local got = view.built(me, k)
		item.progress = string.format("%d/%d", math.min(got, n), n)
		if got >= n then
			set_state(item, "done", out)
		end
	elseif kind == "no_build" then
		local k = Ops.STRUCTS[obj.struct] or Defs.S_SILO
		if view.built(me, k) > 0 then
			item.progress = "Built"
			set_state(item, "failed", out)
		else
			item.progress = ""
		end
	elseif kind == "ally_with" then
		local rid = tonumber(view.rivals[math.floor(tonumber(obj.rival) or 2)]) or 0
		local ro = view.owner(rid)
		if rid == 0 or ro == nil then
			item.progress = "-"
			set_state(item, "failed", out)
		elseif view.allied(me, rid) then
			item.progress = "Allied"
			set_state(item, "done", out)
		elseif ro.spawned and not ro.alive then
			item.progress = "Gone"
			set_state(item, "failed", out)
		else
			item.progress = ""
		end
	elseif kind == "conquer" then
		local n = math.max(1, math.floor(tonumber(obj.n) or 1))
		local got = 0
		view.each_owner(function(o: any)
			if o ~= nil and o.kind ~= KIND_TRIBE and o.spawned and not o.alive and o.killer == me and o.id ~= me then
				got += 1
			end
		end)
		item.progress = string.format("%d/%d", math.min(got, n), n)
		if got >= n then
			set_state(item, "done", out)
		end
	end
end

--- One look at the objectives (every CHECK_S of match time; `t` = match seconds; `hold`: the
--- tutorial's steps run, nothing starts). Returns what the run wants said / shown / logged.
function ObjectiveRun.step(run: any, view: any, sim_fn: () -> any, t: number, hold: boolean?): { any }
	local out = {}
	if run == nil or view == nil then
		return out
	end
	if run.next_t > t and run.last_t ~= nil then
		return out
	end
	local dt = if run.last_t ~= nil then math.max(0, t - run.last_t) else 0
	run.last_t = t
	run.next_t = t + ObjectiveRun.CHECK_S
	local lines = nil
	local ops = Ops.get(run.level)
	if ops ~= nil then
		lines = ops.lines
	end
	for _, item in run.items do
		if item.state == "done" or item.state == "failed" then
			continue
		end
		-- (the main objective's lines are the mission's; a bonus says nothing)
		item.lines = if item.slot == 0 then lines else nil
		local k = item.kind
		if hold and item.state == "wait" then
			continue
		end
		if k == "capture" then
			step_capture(item, view, t, hold == true, out)
		elseif k == "hold" then
			step_hold(item, view, t, dt, out)
		elseif k == "charge" then
			step_charge(item, view, t, dt, sim_fn, out)
		elseif k == "destroy" then
			step_destroy(item, view, t, sim_fn, out)
		elseif k == "protect" then
			-- (a bonus ally's lines: its wave and its fall, from the mission's lines)
			if item.slot ~= 0 then
				item.lines = if lines ~= nil then { wave = lines.wave, fail = lines.fail } else nil
			end
			step_protect(item, view, t, sim_fn, out)
		elseif k == "survive" then
			step_survive(item, view, t, sim_fn, out)
		elseif k == "boss_capital" then
			step_boss_capital(item, view, out)
		else
			step_bonus(item, view, t, out)
		end
	end
	for _, e in out do
		if e.log ~= nil then
			table.insert(run.logs, e.log)
			while #run.logs > 8 do
				table.remove(run.logs, 1)
			end
		end
	end
	return out
end

local function main_item(run: any): any
	for _, item in run.items do
		if item.slot == 0 then
			return item
		end
	end
	return nil
end
ObjectiveRun.main_item = main_item

--- The main objective lets the mission be won: done, or (protect) still standing. A mission with no
--- objectives: true.
function ObjectiveRun.main_ok(run: any): boolean
	local m = if run ~= nil then main_item(run) else nil
	if m == nil then
		return true
	end
	if m.kind == "protect" then
		return m.state ~= "failed"
	end
	return m.state == "done"
end

--- The main objective has failed: the mission is lost.
function ObjectiveRun.main_failed(run: any): boolean
	local m = if run ~= nil then main_item(run) else nil
	return m ~= nil and m.state == "failed"
end

--- Which bonus slots count at a win now (match second `t`): done, or (no_build, protect, par) not
--- failed (par: `t` within its minutes).
function ObjectiveRun.bonus_done(run: any, t: number): { [number]: boolean }
	local out = {}
	if run == nil then
		return out
	end
	for _, item in run.items do
		if item.slot >= 1 then
			local ok = item.state == "done"
			if item.kind == "par" then
				ok = t <= (tonumber(item.obj.minutes) or 0) * 60 + 1e-6
			elseif item.kind == "no_build" or item.kind == "protect" then
				ok = item.state ~= "failed"
			end
			out[item.slot] = ok
		end
	end
	return out
end

--- The stars a win now would bring.
function ObjectiveRun.stars_now(run: any, t: number): number
	return Ops.stars(run.level, true, ObjectiveRun.bonus_done(run, t))
end

--- Where the map shows the objectives now: { tile, label, mark, state, r? (a zone, tiles), slot }.
function ObjectiveRun.marks(run: any): { any }
	local out = {}
	if run == nil then
		return out
	end
	for _, item in run.items do
		if item.state ~= "active" then
			continue
		end
		local obj = item.obj
		local label = obj.label or ""
		local mark = obj.mark or "target"
		if item.spots ~= nil then
			for _, s in item.spots do
				if not s.taken then
					table.insert(out, { tile = s.tile, label = label, mark = mark, state = "active", slot = item.slot })
				end
			end
		elseif item.zone ~= nil and item.zone.tile >= 0 then
			table.insert(out, { tile = item.zone.tile, label = label, mark = mark, state = "active", r = item.zone.r, slot = item.slot, share = item.share })
		elseif item.sids ~= nil then
			for _, tt in item.tiles do
				if tt >= 0 then
					table.insert(out, { tile = tt, label = label, mark = mark, state = "active", slot = item.slot })
				end
			end
		elseif (item.kind == "boss_capital" or item.kind == "protect") and item.tile ~= nil and item.tile >= 0 then
			table.insert(out, { tile = item.tile, label = label, mark = mark, state = "active", slot = item.slot, friend = item.kind == "protect" })
		end
	end
	return out
end

--- Dev: one line an item.
function ObjectiveRun.describe(run: any, t: number): { string }
	local out = {}
	if run == nil then
		return out
	end
	for _, item in run.items do
		table.insert(
			out,
			string.format(
				"%s %s [%s] %s %s",
				if item.slot == 0 then "main" else "bonus" .. item.slot,
				item.kind,
				item.state,
				item.text,
				item.progress or ""
			)
		)
	end
	table.insert(out, string.format("stars now %d, main ok %s", ObjectiveRun.stars_now(run, t), tostring(ObjectiveRun.main_ok(run))))
	for _, l in run.logs do
		table.insert(out, "  " .. l)
	end
	return out
end

--- Dev: item `slot` (0 main, 1, 2) set to `state` ("done" | "failed" | "active").
function ObjectiveRun.force(run: any, slot: number, state: string): boolean
	for _, item in (if run ~= nil then run.items else {}) do
		if item.slot == slot then
			item.state = state
			item.progress = if state == "done" then "Done" elseif state == "failed" then "Failed" else item.progress
			return true
		end
	end
	return false
end

return ObjectiveRun
