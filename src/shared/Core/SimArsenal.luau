--!native
-- The Arsenal (2026-10-04): units such as Artillery and special nukes, each earned with the
-- in-game currency or bought with Robux. A mixin of the flattened Sim class, after
-- SimNukes. What a player may use is a bit mask per owner (Sim.o_unlock, Defs.UNLOCK; the match's host
-- sets it from the player's saved unlocks with Sim.set_unlocks): without the bit the Sim refuses the
-- build, the launch or the call. The AI builds none of it.
--
--   Artillery (structure)  shells whatever isn't its owner's or an ally's within range, on its own
--   Airfield (structure)   flies an air strike at a tile within range, then rearms
--   Railgun (structure)    fires a slug at any tile on the map, then reloads
--   Mega Nuke (silo)       an atom bomb with twice the radii
--   Scattershot (silo)     an atom bomb's crater, and 4 to 6 warheads around it
--   Reinforcements (call)  gold for a fifth of the troop cap
--   Rapid Reload           every reload of its owner's takes half as long
--   (round 5, agent N)
--   Paratroopers (drop)    a quarter of the troops at home jump on land near the player's land (over
--                          sea too), take a small pocket and attack from it
--   EMP (silo)             enemy buildings in the blast stop working for a while
--   Orbital laser (sky)    burns a small disc of enemy land back to blank land, anywhere, unstoppable
--   Fortress (structure)   a super defense post (campaign reward)
--   Commandos (call)       the next attack on a player fights at double strength (campaign reward)
--   Eraser (silo)          wipes a big disc of enemy land back to blank land, clears fallout there
--                          (campaign reward)
--   Each of the round 5 calls and munitions has a cooldown per player (Rules.ARSENAL_COOLDOWN) on top
--   of its gold; the next use is announced with Ev.ARSENAL.
--
-- Shells, air strikes and slugs are munitions like the bombs (SimNukes: the same list, the same NUKE /
-- BOOM events, a straight flight path), but they land as a strike (_strike): they take no land and
-- leave no fallout. A strike kills a share of each army with land under it and damages the structures
-- there, never its owner's or an ally's. Structures have health only for this (Rules.STRUCT_HP): at 0
-- one loses a level and is whole again, or is destroyed at level 1.

local Defs = require("./Defs")
local Ev = require("./Ev")
local Rules = require("./Rules")
local SimState = require("./SimState")
local NumberFormat = require("./NumberFormat")
local Coop = require("../Net/Coop")

local readi32 = buffer.readi32
local readu8 = buffer.readu8
local writeu8 = buffer.writeu8

local filled = SimState.filled
local a_an = SimState.a_an
local MAXO = Defs.MAX_OWNERS
local STRUCT_KINDS = SimState.STRUCT_KINDS

local S_CITY = Defs.S_CITY
local S_PORT = Defs.S_PORT
local S_FACTORY = Defs.S_FACTORY
local S_DEFENSE = Defs.S_DEFENSE
local S_SAM = Defs.S_SAM
local S_SILO = Defs.S_SILO
local S_ARTILLERY = Defs.S_ARTILLERY
local S_FORTRESS = Defs.S_FORTRESS
local F_FALLOUT = Defs.F_FALLOUT
local F_HOT = Defs.F_HOT
local N_EMP = Defs.N_EMP
local N_ERASER = Defs.N_ERASER
local N_ORBITAL = Defs.N_ORBITAL
local N_PARA = Defs.N_PARA
local U_TRANSPORT = Defs.U_TRANSPORT
local N_WARHEAD = Defs.N_WARHEAD
local N_SCATTER = Defs.N_SCATTER
local N_SHELL = Defs.N_SHELL
local N_AIRSTRIKE = Defs.N_AIRSTRIKE
local N_SLUG = Defs.N_SLUG
local UNLOCK = Defs.UNLOCK

local SimArsenal = {}

--- What a locked build / launch / call tells the player (the client offers the unlock itself).
SimArsenal.LOCKED_TEXT = "Unlock %s in the Arsenal first"

--- The round 5 munitions by name (Defs.NUKE_NAMES): they have a cooldown (Rules.ARSENAL_COOLDOWN).
SimArsenal.NEW_MUNITIONS = {
	emp = N_EMP,
	eraser = N_ERASER,
	orbital = N_ORBITAL,
	paratroopers = N_PARA,
}
local NEW_MUNITIONS = SimArsenal.NEW_MUNITIONS
--- An orbital laser charges this long over its aim (ticks) before it fires.
SimArsenal.ORBITAL_CHARGE_TICKS = 20

local function remove_from(list: { any }, x: any)
	local i = table.find(list, x)
	if i then
		table.remove(list, i)
	end
end

function SimArsenal.install(C)
	function C:_init_arsenal()
		--- Defs.UNLOCK bits per owner.
		self.o_unlock = filled(MAXO, 0)
		--- Tick of each owner's last Reinforcements call.
		self.o_reinforce_tick = filled(MAXO, -100000)
		--- Finished batteries, in the order they finished.
		self.batteries = {} :: { any }
		--- (round 5) Fortresses at work (SimAttacks asks for a Fortress's cover only while there is one).
		self.fortress_count = 0
		--- Defs.UNLOCK bit * 1024 + owner -> the tick that call / munition is ready again.
		self.arsenal_ready = {} :: { [number]: number }
		--- Owner -> the tick its readied Commandos stop waiting for an attack (0: none waiting).
		self.o_elite_until = filled(MAXO, 0)
	end

	--- The Arsenal unlocks `id` plays with (a Defs.UNLOCK bit mask), from now on.
	function C:set_unlocks(id: number, mask: number)
		if id > 0 and id < MAXO and type(mask) == "number" and mask == mask then
			self.o_unlock[id] = bit32.band(math.max(0, math.floor(mask)), Defs.UNLOCK_ALL)
		end
	end

	function C:has_unlock(id: number, bit: number): boolean
		return bit == 0 or bit32.band(self.o_unlock[id] or 0, bit) ~= 0
	end

	--- Neither `a`'s own nor an ally's: what a strike may hurt.
	function C:_strike_enemy(a: number, b: number): boolean
		return b > 0 and b ~= a and not self:allied(a, b)
	end

	--- The tick to record for a shot `s` fires now (its `shots` queue: a shot reloads until that tick
	--- + Rules.RELOAD_TICKS). With Rapid Reload the shot is recorded as fired earlier, so everything
	--- that reads the queue (the Sim, the mirror's reload bar) needs only the kind's own reload time.
	function C:shot_stamp(s: any): number
		local tick = self.tick
		if bit32.band(self.o_unlock[s.owner] or 0, UNLOCK.reload2x) == 0 then
			return tick
		end
		local base = Rules.RELOAD_TICKS[s.kind] or 0
		return tick - (base - math.max(1, math.ceil(base * Rules.RAPID_RELOAD_MULT)))
	end

	-- =========================================================================================
	-- Structure health
	-- =========================================================================================

	--- `dmg` to structure `s` from owner `by`: at 0 health it loses a level (and is whole again) or,
	--- at level 1, is destroyed.
	function C:damage_struct(s: any, dmg: number, by: number)
		if s.dead or dmg <= 0 then
			return
		end
		local full = Rules.STRUCT_HP[s.kind] or 1000
		s.hp = (s.hp or full) - dmg
		if s.hp > 0 then
			return
		end
		local owner = s.owner
		local title = Defs.STRUCT_TITLES[s.kind]
		if s.level <= 1 then
			self:destroy_struct(s)
			self:msg(owner, Defs.MSG_BAD, string.format("%s destroyed your %s", self:name_of(by), title))
			return
		end
		s.level -= 1
		s.hp = full
		local b = owner * STRUCT_KINDS + s.kind
		self.o_slevel[b] -= 1
		if s.active then
			self.o_alevel[b] -= 1
		end
		self:ev({ Ev.STRUCT_LEVEL, s.sid, s.level, s.active_tick })
		-- a SAM or silo loses a missile slot: one still reloading goes first
		if (s.kind == S_SAM or s.kind == S_SILO) and #s.shots > s.level then
			while #s.shots > s.level do
				table.remove(s.shots)
			end
			self:ev({ Ev.STRUCT_SHOTS, s.sid, table.clone(s.shots) })
		end
		self:msg(
			owner,
			Defs.MSG_BAD,
			string.format("%s knocked your %s down to level %d", self:name_of(by), title, s.level)
		)
	end

	-- =========================================================================================
	-- Artillery
	-- =========================================================================================

	--- A finished battery starts its first gap (SimStructures._activate).
	function C:_battery_ready(s: any)
		s.next_fire = self.tick + self:_battery_gap(s)
		table.insert(self.batteries, s)
	end

	function C:_battery_gap(s: any): number
		local gap = self.rng:randi_range(Rules.ARTILLERY_GAP_MIN, Rules.ARTILLERY_GAP_MAX)
		if bit32.band(self.o_unlock[s.owner] or 0, UNLOCK.reload2x) ~= 0 then
			gap = math.max(1, math.ceil(gap * Rules.RAPID_RELOAD_MULT))
		end
		return gap
	end

	--- Where battery `s` aims: the nearest structure in range that isn't its owner's or an ally's,
	--- else enemy land found by a few random looks over its range. -1: nothing.
	function C:_battery_target(s: any): number
		local R = self.R
		local id = s.owner
		local range = R.artillery_range()
		local r2 = range * range
		local range_d2 = self.range_d2
		local best = -1
		local bd = 0.0
		for _, st in self:structs_in_box(s.tile, self.geo_span(s.tile, range), math.ceil(range)) do
			if st.dead or not self:_strike_enemy(id, st.owner) then
				continue
			end
			local d = range_d2(s.tile, st.tile)
			if d <= r2 and (best < 0 or d < bd or (d == bd and st.tile < best)) then
				best = st.tile
				bd = d
			end
		end
		if best >= 0 then
			return best
		end
		local W, H = self.W, self.H
		local cx, cy = s.tile % W, s.tile // W
		local owner = self.owner
		local land = self.land
		local rng = self.rng
		for _ = 1, Rules.ARTILLERY_SAMPLES do
			local ang = rng:randf() * 2.0 * math.pi
			local rad = range * math.sqrt(rng:randf())
			local x = math.floor(cx + math.cos(ang) * rad + 0.5)
			local y = math.floor(cy + math.sin(ang) * rad + 0.5)
			if x < 0 or y < 0 or x >= W or y >= H then
				continue
			end
			local t = y * W + x
			if readu8(land, t) == 1 and self:_strike_enemy(id, readi32(owner, t * 4)) then
				return t
			end
		end
		return -1
	end

	--- Batteries whose gap is over fire a shell (or look again in a moment).
	function C:arsenal_tick()
		local list = self.batteries
		local n = #list
		if n == 0 then
			return
		end
		local tick = self.tick
		local R = self.R
		local w = 0
		for i = 1, n do
			local s = list[i]
			if s.dead then
				continue
			end
			w += 1
			list[w] = s
			if tick < s.next_fire then
				continue
			end
			local t = self:_battery_target(s)
			if t < 0 then
				s.next_fire = tick + Rules.ARTILLERY_IDLE_TICKS
				continue
			end
			s.next_fire = tick + self:_battery_gap(s)
			local arc = R.munition_arc(self.W, self.H, s.tile, t, N_SHELL)
			self:_spawn_nuke(N_SHELL, s.owner, s.tile, t, R.nuke_arc_ticks(arc, N_SHELL), arc)
		end
		for i = n, w + 1, -1 do
			list[i] = nil
		end
	end

	-- =========================================================================================
	-- Strikes (a shell, an air strike or a slug lands)
	-- =========================================================================================

	function C:_strike(n: any)
		local kind = n.kind
		if kind == N_PARA then
			self:_para_land(n)
			return
		elseif kind == N_ORBITAL then
			local _, radius = self.R.nuke_radii(kind)
			self:_wipe(n, radius, false)
			return
		end
		local to = n.to_tile
		local shooter = n.owner
		local R = self.R
		local range_d2 = self.range_d2
		local _, radius = R.nuke_radii(kind)
		local r2 = radius * radius
		local owner = self.owner
		-- land under the blast, per army that isn't the shooter's or an ally's (a shell: the tile it hits)
		local hit: { [number]: number } = {}
		local order = {}
		if kind == N_SHELL then
			local o = readi32(owner, to * 4)
			if self:_strike_enemy(shooter, o) then
				hit[o] = 1
				table.insert(order, o)
			end
		else
			for _, t in self:disk_tiles(to, radius, true) do
				local o = readi32(owner, t * 4)
				if self:_strike_enemy(shooter, o) then
					if hit[o] == nil then
						hit[o] = 0
						table.insert(order, o)
					end
					hit[o] += 1
				end
			end
		end
		local o_troops = self.o_troops
		local dbg_flow = self.dbg_flow
		local tick = self.tick
		for _, o in order do
			local troops = o_troops[o]
			local kill = Rules.strike_kill(kind, troops, hit[o] * R.K_AREA)
			if kill <= 0 then
				continue
			end
			local keep = 1.0 - kill / math.max(troops, 1.0)
			dbg_flow[o * 5 + 3] += kill
			o_troops[o] = troops - kill
			if kind ~= N_SHELL then
				-- the same share of its armies in the field and at sea
				for _, a in self.attacks do
					if not a.dead and a.attacker == o then
						a.troops *= keep
					end
				end
				for _, u in self.unit_list do
					if not u.dead and u.owner == o and u.kind == U_TRANSPORT then
						u.troops *= keep
					end
				end
				self:add_grudge(o, shooter, Rules.HOSTILE_TICKS)
				self.o_attacked_tick[o] = tick
			end
		end
		local dmg = Rules.STRIKE_DAMAGE[kind] or 0
		if dmg > 0 then
			local r = math.max(1, math.ceil(radius))
			for _, s in self:structs_in_box(to, math.max(1, self.geo_span(to, radius)), r) do
				if not s.dead and self:_strike_enemy(shooter, s.owner) and range_d2(to, s.tile) <= r2 then
					self:damage_struct(s, dmg, shooter)
				end
			end
		end
		self:ev({ Ev.BOOM, n.uid, kind, to, math.max(1, math.ceil(radius)), shooter })
		local victim = readi32(owner, to * 4)
		if kind ~= N_SHELL and self:_strike_enemy(shooter, victim) then
			self:msg(
				victim,
				Defs.MSG_BAD,
				string.format(
					"%s from %s hit your land",
					SimState.cap_first(a_an(Defs.NUKE_TITLES[kind])),
					self.o_name[shooter]
				)
			)
		end
	end

	-- =========================================================================================
	-- Scattershot
	-- =========================================================================================

	--- The warheads that leave the silo with a scattershot aimed at `aim`: Rules.SCATTER_MIN..MAX of
	--- them, evenly around the aim point (a random turn, a little jitter), SCATTER_NEAR..FAR tiles out,
	--- never onto `id`'s or an ally's land. Each lands a moment after the last.
	function C:_scatter_warheads(id: number, from_tile: number, aim: number, flight: number)
		local R = self.R
		local rng = self.rng
		local W, H = self.W, self.H
		local ax, ay = aim % W, aim // W
		local owner = self.owner
		local count = rng:randi_range(Rules.SCATTER_MIN, Rules.SCATTER_MAX)
		local base = rng:randf() * 2.0 * math.pi
		local near, far = Rules.SCATTER_NEAR_FULL / R.K_LIN, Rules.SCATTER_FAR_FULL / R.K_LIN
		local fired = 0
		for i = 0, count - 1 do
			local t = -1
			for _ = 1, 6 do
				local ang = base + i * 2.0 * math.pi / count + rng:randf_range(-0.3, 0.3)
				local rad = rng:randf_range(near, far)
				local x = math.floor(ax + math.cos(ang) * rad + 0.5)
				local y = math.floor(ay + math.sin(ang) * rad + 0.5)
				if x < 0 or y < 0 or x >= W or y >= H then
					continue
				end
				local c = y * W + x
				local o = readi32(owner, c * 4)
				if o == id or (o ~= 0 and self:allied(id, o)) then
					continue
				end
				t = c
				break
			end
			if t < 0 then
				continue
			end
			fired += 1
			local arc = R.nuke_arc(W, H, from_tile, t)
			local wn = self:_spawn_nuke(
				N_WARHEAD,
				id,
				from_tile,
				t,
				math.max(flight, R.nuke_arc_ticks(arc, N_SCATTER)) + fired * 2,
				arc
			)
			wn.target_owner = readi32(owner, t * 4)
		end
	end

	-- =========================================================================================
	-- Reinforcements
	-- =========================================================================================

	--- Ticks until `id` may call Reinforcements again (0: now).
	function C:reinforce_wait(id: number): number
		return math.max(0, self.o_reinforce_tick[id] + Rules.REINFORCE_COOLDOWN_TICKS - self.tick)
	end

	--- Reinforcements intent: Rules.REINFORCE_COST gold for a fifth of the troop cap, never past it.
	--- (`key` "commandos": the Commandos call, the same intent with a kind.)
	function C:reinforce(id: number, key: string?): boolean
		if key == "commandos" then
			return self:commandos(id)
		end
		if not self:has_unlock(id, UNLOCK.reinforce) then
			self:msg(id, Defs.MSG_INFO, string.format(SimArsenal.LOCKED_TEXT, "Reinforcements"))
			return false
		end
		local wait = self:reinforce_wait(id)
		if wait > 0 then
			self:msg(
				id,
				Defs.MSG_INFO,
				string.format("Reinforcements are ready in %d s", math.ceil(wait / Rules.TICK_RATE))
			)
			return false
		end
		local troops = Rules.reinforce_troops(self.o_troops[id], self.o_cap[id])
		if troops <= 0 then
			self:msg(id, Defs.MSG_INFO, "Your army is already at its cap")
			return false
		end
		if self.o_gold[id] < Rules.REINFORCE_COST then
			self:msg(id, Defs.MSG_INFO, "Not enough gold for Reinforcements")
			return false
		end
		self.o_gold[id] -= Rules.REINFORCE_COST
		self.o_troops[id] += troops
		self.o_reinforce_tick[id] = self.tick
		self:ev({ Ev.REINFORCE, id, troops, self.tick + Rules.REINFORCE_COOLDOWN_TICKS })
		self._force_stats = true
		return true
	end

	-- =========================================================================================
	-- Round 5: cooldowns
	-- =========================================================================================

	--- Ticks until `id` may use the call / munition `key` (Data/Arsenal key) again (0: now).
	function C:arsenal_wait(id: number, key: string): number
		local bit = UNLOCK[key] or 0
		return math.max(0, (self.arsenal_ready[bit * 1024 + id] or 0) - self.tick)
	end

	--- `id` used `key`: its cooldown starts (Ev.ARSENAL tells the mirror).
	function C:_arsenal_used(id: number, key: string)
		local bit = UNLOCK[key]
		local ready = self.tick + (Rules.ARSENAL_COOLDOWN[key] or 0)
		self.arsenal_ready[bit * 1024 + id] = ready
		self:ev({ Ev.ARSENAL, id, bit, ready, self.o_elite_until[id] })
	end

	function C:_wait_text(title: string, wait: number): string
		return string.format("%s ready again in %d s", title, math.ceil(wait / Rules.TICK_RATE))
	end

	-- =========================================================================================
	-- Round 5: launching (EMP and Eraser leave a silo; an orbital laser and paratroopers don't)
	-- =========================================================================================

	local launch_nuke = C.launch_nuke
	function C:launch_nuke(id: number, kind_name: string, t: number): boolean
		local kind = NEW_MUNITIONS[kind_name]
		if kind == nil then
			return launch_nuke(self, id, kind_name, t)
		end
		local title = Defs.NUKE_TITLES[kind]
		if not self:has_unlock(id, Defs.NUKE_UNLOCK[kind]) then
			self:msg(id, Defs.MSG_INFO, string.format("Unlock the %s in the Arsenal first", title))
			return false
		end
		local wait = self:arsenal_wait(id, kind_name)
		if wait > 0 then
			self:msg(id, Defs.MSG_INFO, self:_wait_text(title, wait))
			return false
		end
		local ok
		if kind == N_ORBITAL or kind == N_PARA then
			ok = self:_sky_launch(id, kind, t)
		else
			ok = launch_nuke(self, id, kind_name, t)
		end
		if ok then
			self:_arsenal_used(id, kind_name)
		end
		return ok
	end

	--- Nearest tile of `id`'s land within paratrooper reach of `t` (-1: none): where they take off.
	function C:_para_base(id: number, t: number): number
		local owner = self.owner
		local range_d2 = self.range_d2
		local best, bd = -1, 0.0
		for _, c in self:disk_tiles(t, self.R.para_range(), true) do
			if readi32(owner, c * 4) == id then
				local d = range_d2(t, c)
				if best < 0 or d < bd then
					best, bd = c, d
				end
			end
		end
		return best
	end

	--- An orbital laser (from straight above the aim) or a paratrooper drop (from the nearest of the
	--- player's land): no launcher, no silo, no SAM can stop them.
	function C:_sky_launch(id: number, kind: number, t: number): boolean
		if t < 0 or t >= self.N then
			return false
		end
		local para = kind == N_PARA
		local title = Defs.NUKE_TITLES[kind]
		local tg = readi32(self.owner, t * 4)
		if tg == id then
			self:msg(
				id,
				Defs.MSG_INFO,
				if para then "Drop them on land that isn't yours" else "You can't strike your own land"
			)
			return false
		end
		if tg ~= 0 and self:allied(id, tg) then
			self:msg(
				id,
				Defs.MSG_INFO,
				if self:same_team(id, tg) then "You can't strike a teammate" else "You can't strike an ally"
			)
			return false
		end
		local from = t
		local troops = 0
		if para then
			if readu8(self.land, t) == 0 then
				self:msg(id, Defs.MSG_INFO, "Paratroopers need land to jump on")
				return false
			end
			if tg == 0 and bit32.band(readu8(self.flags, t), F_HOT) ~= 0 then
				-- (ours, 2026-12-05: a fresh blast's fallout burns for a while, SimFallout)
				self:msg(id, Defs.MSG_INFO, "That land is still burning. Wait for it to cool")
				return false
			end
			if tg ~= 0 and self:shielded(tg) then
				self:msg(id, Defs.MSG_INFO, self:shield_text(tg))
				return false
			end
			if tg ~= 0 and not self:_landing_allowed(id, tg) then
				self:msg(id, Defs.MSG_INFO, string.format("You can't attack %s yet", self.o_name[tg]))
				return false
			end
			from = self:_para_base(id, t)
			if from < 0 then
				self:msg(id, Defs.MSG_INFO, "That is too far from your land")
				return false
			end
			troops = math.floor(self.o_troops[id] * Rules.PARA_SHARE)
			if troops < 1 then
				self:msg(id, Defs.MSG_INFO, "You have no troops at home to drop")
				return false
			end
		else
			local W = self.W
			from = math.max(0, t // W - math.ceil(self.R.orbital_drop())) * W + t % W
		end
		local name = Defs.NUKE_NAMES[kind]
		local cost = Rules.NUKE_COST[kind]
		if self.cards_on then
			cost = self:card_price(id, name, cost) -- (the war cards' discounts, like any launch)
		end
		if self.o_gold[id] < cost then
			self:msg(id, Defs.MSG_INFO, string.format("Not enough gold for the %s", title))
			return false
		end
		self.o_gold[id] -= cost
		if self.cards_on then
			self:card_paid(id, name)
		end
		local R = self.R
		local arc = R.munition_arc(self.W, self.H, from, t, kind)
		local flight = if para then R.nuke_arc_ticks(arc, kind) else SimArsenal.ORBITAL_CHARGE_TICKS
		local n = self:_spawn_nuke(kind, id, from, t, flight, arc)
		n.target_owner = tg
		if para then
			self.o_troops[id] -= troops
			n.troops = troops
			self:msg(id, Defs.MSG_INFO, NumberFormat.render_troops(troops) .. " paratroopers on their way")
			if tg ~= 0 then
				self:msg(tg, Defs.MSG_ALERT, string.format("%s is dropping paratroopers on your land!", self.o_name[id]))
			end
		else
			self:msg(id, Defs.MSG_INFO, string.format("Orbital laser charging over %s", self:name_of(tg)))
			if tg ~= 0 then
				self:msg(tg, Defs.MSG_ALERT, string.format("%s aimed an orbital laser at you!", self.o_name[id]))
			end
		end
		self._force_stats = true
		return true
	end

	--- An EMP or an Eraser spares allies: no alliance breaks over them.
	local break_nuked_alliances = C._break_nuked_alliances
	function C:_break_nuked_alliances(id: number, t: number, kind: number)
		if kind == N_EMP or kind == N_ERASER then
			return
		end
		break_nuked_alliances(self, id, t, kind)
	end

	-- =========================================================================================
	-- Round 5: landing
	-- =========================================================================================

	local detonate = C._detonate
	function C:_detonate(n: any)
		local k = n.kind
		if k == N_EMP then
			self:_emp_burst(n)
		elseif k == N_ERASER then
			local _, radius = self.R.nuke_radii(k)
			self:_wipe(n, radius, true)
		else
			detonate(self, n)
		end
	end

	--- Every tile of `n`'s disc of `radius` that belongs to someone the shooter may hurt goes back to
	--- blank land (no owner; no fallout, and `clear_fallout` clears old fallout there). Its armies
	--- lose troops in step with the land they lost; buildings and units of theirs there are destroyed.
	function C:_wipe(n: any, radius: number, clear_fallout: boolean)
		local shooter = n.owner
		local to = n.to_tile
		local kind = n.kind
		local range_d2 = self.range_d2
		local r2 = radius * radius
		local o_name = self.o_name
		local title = Defs.NUKE_TITLES[kind]
		-- buildings first (with a message: a tile going blank would remove them quietly)
		for _, s in self:structs_in_box(to, self.geo_span(to, radius), math.ceil(radius)) do
			if not s.dead and self:_strike_enemy(shooter, s.owner) and range_d2(to, s.tile) <= r2 then
				local so = s.owner
				self:destroy_struct(s)
				self:msg(so, Defs.MSG_BAD, string.format("%s destroyed your %s", o_name[shooter], Defs.STRUCT_TITLES[s.kind]))
				Coop.check() -- (round 6 perf: a local match's step may stop here; a no-op elsewhere)
			end
		end
		for _, u in self.unit_list do
			if not u.dead and self:_strike_enemy(shooter, u.owner) then
				local ut = self:unit_tile(u)
				if ut >= 0 and range_d2(to, ut) <= r2 then
					self:remove_unit(u, Defs.DEL_DESTROYED)
				end
			end
		end
		local owner = self.owner
		local flags = self.flags
		local d_flags = self.d_flags
		local o_tiles = self.o_tiles
		local lost: { [number]: number } = {}
		local before: { [number]: number } = {}
		local order = {}
		for i, t in self:disk_tiles(to, radius, true) do
			-- (round 6 perf: every 1,024 tiles a local match's step may stop and go on next frame)
			if i % 1024 == 0 then
				Coop.check()
			end
			local o = readi32(owner, t * 4)
			if self:_strike_enemy(shooter, o) then
				if before[o] == nil then
					before[o] = o_tiles[o]
					lost[o] = 0
					table.insert(order, o)
				end
				lost[o] += 1
				self:set_owner(t, 0)
				o = 0
			end
			if clear_fallout and o == 0 then
				local f = readu8(flags, t)
				if bit32.band(f, F_FALLOUT) ~= 0 then
					-- (ours, 2026-12-05: hot, ash or healing, every fallout bit goes; SimFallout skips it)
					f = bit32.band(f, 255 - Defs.F_FALLOUT_ALL)
					writeu8(flags, t, f)
					table.insert(d_flags, t * 256 + f)
					self.fallout_count -= 1
				end
			end
		end
		local o_troops = self.o_troops
		local dbg_flow = self.dbg_flow
		local o_killer = self.o_killer
		local tick = self.tick
		for _, o in order do
			local b = math.max(before[o], 1)
			local keep = math.max(0.0, b - lost[o]) / b
			dbg_flow[o * 5 + 3] += o_troops[o] * (1.0 - keep)
			o_troops[o] *= keep
			for _, a in self.attacks do
				if not a.dead and a.attacker == o then
					a.troops *= keep
				end
			end
			if o_tiles[o] <= 0 then
				o_killer[o] = shooter
			end
			self:add_grudge(o, shooter, Rules.NUKE_GRUDGE_TICKS)
			self.o_attacked_tick[o] = tick
		end
		self:ev({ Ev.BOOM, n.uid, kind, to, math.max(1, math.ceil(radius)), shooter })
		local victim = n.target_owner
		if victim > 0 and self:_strike_enemy(shooter, victim) then
			self:msg(
				victim,
				Defs.MSG_BAD,
				string.format("%s from %s hit your land", SimState.cap_first(a_an(title)), o_name[shooter])
			)
		end
		if kind == N_ERASER then
			self:msg_others(victim, Defs.MSG_INFO, string.format("An Eraser wiped land off the map near %s", self:name_of(victim)))
		end
	end

	--- Structure `s` stops working until `until_tick` (an EMP): it is taken out of everything an active
	--- building is part of and waits in the construction list, so _activate starts it again.
	function C:_emp_disable(s: any, until_tick: number)
		s.active = false
		self.o_alevel[s.owner * STRUCT_KINDS + s.kind] -= s.level
		local k = s.kind
		if k == S_PORT then
			remove_from(self.port_list, s)
		elseif k == S_FACTORY then
			remove_from(self.factory_list, s)
		elseif k == S_DEFENSE then
			self:_cover(s.tile, -1)
		elseif k == S_FORTRESS then
			self:_fort_cover(s.tile, -1)
			self.fortress_count -= 1
		elseif k == S_ARTILLERY then
			remove_from(self.batteries, s)
		end
		s.active_tick = until_tick
		table.insert(self.building, s)
		self:ev({ Ev.STRUCT_LEVEL, s.sid, s.level, until_tick })
	end

	--- An EMP lands: the enemy buildings in its reach (not cities) go dark for Rules.EMP_TICKS.
	function C:_emp_burst(n: any)
		local shooter = n.owner
		local to = n.to_tile
		local range_d2 = self.range_d2
		local _, radius = self.R.nuke_radii(N_EMP)
		local r2 = radius * radius
		local tick = self.tick
		local until_tick = tick + Rules.EMP_TICKS
		local hit: { [number]: number } = {}
		local order = {}
		local total = 0
		for _, s in self:structs_in_box(to, self.geo_span(to, radius), math.ceil(radius)) do
			if s.dead or s.kind == S_CITY or not self:_strike_enemy(shooter, s.owner) or range_d2(to, s.tile) > r2 then
				continue
			end
			if s.active then
				self:_emp_disable(s, until_tick)
			elseif s.active_tick < until_tick then
				-- (still being built, or dark already: it stays dark at least as long)
				s.active_tick = until_tick
				self:ev({ Ev.STRUCT_LEVEL, s.sid, s.level, until_tick })
			else
				continue
			end
			local o = s.owner
			if hit[o] == nil then
				hit[o] = 0
				table.insert(order, o)
			end
			hit[o] += 1
			total += 1
		end
		local secs = math.ceil(Rules.EMP_TICKS / Rules.TICK_RATE)
		for _, o in order do
			self:msg(
				o,
				Defs.MSG_BAD,
				string.format("%s's EMP shut down %d of your buildings for %d s", self.o_name[shooter], hit[o], secs)
			)
			self:add_grudge(o, shooter, Rules.HOSTILE_TICKS)
			self.o_attacked_tick[o] = tick
		end
		self:msg(
			shooter,
			Defs.MSG_INFO,
			if total > 0
				then string.format("Your EMP shut down %d buildings for %d s", total, secs)
				else "Your EMP hit no buildings"
		)
		self:ev({ Ev.BOOM, n.uid, N_EMP, to, math.max(1, math.ceil(radius)), shooter })
	end

	--- Paratroopers land: they take the pocket of the land they jump on (the target's, or no one's) and
	--- attack from all of it, like a boat landing.
	function C:_para_land(n: any)
		local id = n.owner
		local t = n.to_tile
		local troops = n.troops or 0
		local _, pocket = self.R.nuke_radii(N_PARA)
		self:ev({ Ev.BOOM, n.uid, N_PARA, t, math.max(1, math.ceil(pocket)), id })
		if self.o_alive[id] == 0 or troops < 1 then
			return
		end
		local owner = self.owner
		local tg = readi32(owner, t * 4)
		if tg == id then
			self.o_troops[id] += troops
			self:msg(id, Defs.MSG_INFO, "Your paratroopers landed on your own land")
			return
		end
		if tg ~= 0 and (self:allied(id, tg) or not self:_landing_allowed(id, tg)) then
			self.o_troops[id] += troops
			self:msg(id, Defs.MSG_INFO, "Your paratroopers turned back")
			return
		end
		local taken = {}
		local flags = self.flags
		for _, c in self:disk_tiles(t, pocket, true) do
			-- (ours, 2026-12-05: never a hot fallout tile, SimFallout)
			if readi32(owner, c * 4) == tg and (tg ~= 0 or bit32.band(readu8(flags, c), F_HOT) == 0) then
				self:conquer(c, id, nil)
				table.insert(taken, c)
			end
		end
		if tg ~= 0 then
			self:msg(id, Defs.MSG_GOOD, string.format("Your paratroopers landed in %s", self.o_name[tg]))
			self:msg(tg, Defs.MSG_ALERT, string.format("%s dropped paratroopers on your land!", self.o_name[id]))
		else
			self:msg(id, Defs.MSG_GOOD, "Your paratroopers landed")
		end
		-- (the attack starts from the pocket's edge: the first of its tiles next to the land they
		-- attack, then every tile of the pocket)
		local W, N = self.W, self.N
		local land = self.land
		local bh = t
		for _, c in taken do
			local x = c % W
			local edge = false
			for k = 1, 4 do
				local nb = if k == 1 then c - W elseif k == 2 then c + W elseif k == 3 then (if x > 0 then c - 1 else -1) else (if x < W - 1 then c + 1 else -1)
				if nb >= 0 and nb < N and readi32(owner, nb * 4) == tg and readu8(land, nb) == 1 then
					edge = true
					break
				end
			end
			if edge then
				bh = c
				break
			end
		end
		local a = self:start_attack(id, tg, troops, bh)
		if a ~= nil and not a.dead then
			for _, c in taken do
				self:_add_neighbors(a, c)
			end
			self:_send_attack(a)
		end
	end

	-- =========================================================================================
	-- Round 5: Fortress (a super defense post)
	-- =========================================================================================

	--- Marks the tiles a Fortress at `t` covers in the defense cover map (SimAttacks reads it).
	function C:_fort_cover(t: number, delta: number)
		local def_cover = self.def_cover
		for _, c in self:disk_tiles(t, self.R.fortress_range(), false) do
			writeu8(def_cover, c, math.clamp(readu8(def_cover, c) + delta, 0, 255))
		end
	end

	--- True when a working Fortress of `id` stands within its range of `t`.
	function C:_fortress_covers(t: number, id: number): boolean
		local range_d2 = self.range_d2
		local rf = self.R.fortress_range()
		for _, s in self:structs_in_box(t, self.geo_span(t, rf), math.ceil(rf), S_FORTRESS) do
			if s.owner == id and s.active and range_d2(s.tile, t) <= rf * rf then
				return true
			end
		end
		return false
	end

	local post_covers = C._defense_post_covers
	function C:_defense_post_covers(t: number, id: number): boolean
		if post_covers(self, t, id) then
			return true
		end
		return self.fortress_count > 0 and self:_fortress_covers(t, id)
	end

	local activate = C._activate
	function C:_activate(s: any)
		activate(self, s)
		if s.kind == S_FORTRESS then
			self:_fort_cover(s.tile, 1)
			self.fortress_count += 1
		end
	end

	local destroy_struct = C.destroy_struct
	function C:destroy_struct(s: any)
		local fort = s.kind == S_FORTRESS and s.active and not s.dead
		destroy_struct(self, s)
		if fort then
			self:_fort_cover(s.tile, -1)
			self.fortress_count -= 1
		end
	end

	-- =========================================================================================
	-- Round 5: Commandos
	-- =========================================================================================

	--- Commandos intent: Rules.COMMANDO_COST gold; the next attack `id` starts on a player within
	--- Rules.COMMANDO_ARM_TICKS fights at Rules.COMMANDO_POWER for Rules.COMMANDO_ELITE_TICKS.
	function C:commandos(id: number): boolean
		if not self:has_unlock(id, UNLOCK.commandos) then
			self:msg(id, Defs.MSG_INFO, string.format(SimArsenal.LOCKED_TEXT, "Commandos"))
			return false
		end
		local tick = self.tick
		if self.o_elite_until[id] > tick then
			self:msg(id, Defs.MSG_INFO, "Your commandos are waiting: attack a country")
			return false
		end
		local wait = self:arsenal_wait(id, "commandos")
		if wait > 0 then
			self:msg(id, Defs.MSG_INFO, self:_wait_text("Commandos", wait))
			return false
		end
		if self.o_gold[id] < Rules.COMMANDO_COST then
			self:msg(id, Defs.MSG_INFO, "Not enough gold for Commandos")
			return false
		end
		self.o_gold[id] -= Rules.COMMANDO_COST
		self.o_elite_until[id] = tick + Rules.COMMANDO_ARM_TICKS
		self:_arsenal_used(id, "commandos")
		self:msg(
			id,
			Defs.MSG_GOOD,
			string.format(
				"Commandos ready: attack a country in the next %d s",
				math.ceil(Rules.COMMANDO_ARM_TICKS / Rules.TICK_RATE)
			)
		)
		self._force_stats = true
		return true
	end

	local start_attack = C.start_attack
	function C.start_attack(self: any, attacker: number, target: number, troops: number, beachhead: number?): any?
		local a = start_attack(self, attacker, target, troops, beachhead)
		if a ~= nil and target ~= 0 and self.o_elite_until[attacker] > self.tick then
			self.o_elite_until[attacker] = 0
			a.elite_until = self.tick + Rules.COMMANDO_ELITE_TICKS
			local bit = UNLOCK.commandos
			self:ev({ Ev.ARSENAL, attacker, bit, self.arsenal_ready[bit * 1024 + attacker] or 0, 0 })
			self:msg(attacker, Defs.MSG_GOOD, string.format("Your commandos lead the attack on %s", self.o_name[target]))
		end
		return a
	end
end

return SimArsenal
