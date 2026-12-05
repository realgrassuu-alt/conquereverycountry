--!native
-- Fallout in three stages (ours, 2026-12-05, agent U; the owner: "change how fallout zones look and play
-- so its a lil different from roworld"). A mixin of the flattened Sim class, installed by SimNukes
-- (SimNukes.install calls SimFallout.install; _init_nukes calls _init_fallout).
--
-- Upstream's fallout stayed on the land until someone conquered it again. Ours lives through three
-- stages, per blast (a zone):
--   HOT   Rules.FALLOUT_HOT_TICKS from the blast: Defs.F_HOT on every tile of it. Nothing takes a hot
--         tile: no attack, expansion, boat landing or paratrooper drop (SimAttacks, SimNaval,
--         SimArsenal, Sim.intent_attack_troops); attacks already running skip it.
--   ASH   then: plain fallout, taken at Rules.fallout_modifier's cost like upstream's; every ash tile
--         taken pays its taker Rules.FALLOUT_SALVAGE gold (SimState.set_owner), told to a person at
--         most every FALLOUT_SALVAGE_MSG_TICKS ("Salvaged 12K gold from the ash").
--   HEAL  from Rules.FALLOUT_HEAL_TICKS after the blast the ash heals from the blast's rim inward, one
--         ring (a full-size tile) every FALLOUT_HEAL_RING_TICKS, back to blank free land (counted
--         toward the win share again). FALLOUT_FRINGE_TICKS before a tile heals it carries Defs.F_HEAL:
--         the pale regrowth fringe the map draws.
-- Every change goes out as a flags delta (d_flags): mirrors, late joiners (Sim.snapshot copies the flags)
-- and the map see the stages with no new message. Zones exist only in the Sim that runs the match.
--
-- A zone keeps its tiles in a buffer sorted by ring, outermost first (a counting sort, the blast's order
-- within a ring), and the first index of every ring. A tile belongs to the newest zone over it
-- (`fo_zone`: u16 per tile, made at the match's first blast), so a second blast re-heats it and
-- restarts its clock; an older zone skips tiles that are no longer its own, and tiles taken or wiped
-- (no F_FALLOUT) are skipped by every stage. Cooling, marking and healing share
-- Rules.FALLOUT_TILES_PER_TICK tile steps a tick over all zones, oldest first (what does not fit waits
-- for the next tick), with Coop.check between pieces: a MIRV's 350 zones or a Hydrogen bomb's 26K tiles
-- never make one big tick. Deterministic: no RNG, no table iteration order.
local Defs = require("./Defs")
local Rules = require("./Rules")
local NumberFormat = require("./NumberFormat")
local Coop = require("../Net/Coop")

local readu8 = buffer.readu8
local writeu8 = buffer.writeu8
local readu16 = buffer.readu16
local writeu16 = buffer.writeu16
local readi32 = buffer.readi32
local writei32 = buffer.writei32
local band = bit32.band

local F_FALLOUT = Defs.F_FALLOUT
local F_HOT = Defs.F_HOT
local F_HEAL = Defs.F_HEAL
--- keeps every bit but the fallout ones
local KEEP = 255 - Defs.F_FALLOUT_ALL
local NO_HOT = 255 - Defs.F_HOT

local SimFallout = {}

--- Tiles of zone `z` (from the start of its list) whose heal time is at or before `T`: the ring k
--- (1-based from the rim) heals over [heal_at + (k-1) * rt, heal_at + k * rt), evenly through it.
function SimFallout.due(z: any, T: number, rt: number): number
	local dt = T - z.heal_at
	if dt < 0 then
		return 0
	end
	local k = dt // rt
	if k >= z.nr then
		return z.n
	end
	local b = z.bounds
	local s = b[k + 1]
	return s + ((b[k + 2] - s) * (dt - k * rt)) // rt
end
local due = SimFallout.due

function SimFallout.install(C: any)
	function C._init_fallout(self: any)
		--- live zones, oldest first (see the header)
		self.fo_zones = {} :: { any }
		--- the last zone id given (1..65535, wrapping); a tile's zone in `fo_zone` (0 = none)
		self.fo_serial = 0
		self.fo_zone = nil :: buffer?
		--- salvage gold per owner not yet told (a person's message), and in all (diagnostics, tests)
		self.fo_salv = SimFallout._filled(Defs.MAX_OWNERS, 0.0)
		self.salvage_paid = 0.0
	end

	--- True when tile `t` is hot fallout (nothing may enter it).
	function C.is_hot(self: any, t: number): boolean
		return band(readu8(self.flags, t), F_HOT) ~= 0
	end

	--- A blast's zone: `tiles[1..n]` (made or kept fallout by it: hot now) and `rings[1..n]` their
	--- ring (whole tiles from the blast's centre), `rmax` the largest ring. The blast has already
	--- written the flags.
	function C._fallout_zone(self: any, tiles: { number }, rings: { number }, n: number, rmax: number)
		if n <= 0 then
			return
		end
		local zb = self.fo_zone
		if zb == nil then
			zb = buffer.create(self.N * 2)
			self.fo_zone = zb
		end
		local id = self.fo_serial % 65535 + 1
		self.fo_serial = id
		local nr = rmax + 1
		-- tiles per ring, then the first index of each ring from the rim in (`bounds`, 0-based, 1-based
		-- by ring from the rim, bounds[nr + 1] = n) and of each ring by its number (`pos`, ring + 1)
		local count = table.create(nr, 0)
		for i = 1, n do
			local r = rings[i] + 1
			count[r] += 1
		end
		local bounds = table.create(nr + 1, 0)
		local pos = table.create(nr, 0)
		local acc = 0
		for k = 1, nr do
			bounds[k] = acc
			pos[nr + 1 - k] = acc
			acc += count[nr + 1 - k]
		end
		bounds[nr + 1] = acc
		local list = buffer.create(n * 4)
		for i = 1, n do
			if i % 4096 == 0 then
				Coop.check()
			end
			local t = tiles[i]
			local r = rings[i] + 1
			local p = pos[r]
			writei32(list, p * 4, t)
			pos[r] = p + 1
			writeu16(zb, t * 2, id)
		end
		local tick = self.tick
		local zones = self.fo_zones
		zones[#zones + 1] = {
			id = id,
			born = tick,
			cool_at = tick + Rules.FALLOUT_HOT_TICKS,
			heal_at = tick + Rules.FALLOUT_HEAL_TICKS,
			list = list,
			n = n,
			nr = nr,
			bounds = bounds,
			--- tiles of the list done by each stage (cooled >= marked is not needed: a stage skips tiles
			--- not in its state)
			cooled = 0,
			marked = 0,
			healed = 0,
		}
	end

	--- One tick of every zone (SimNukes.nukes_tick, after the blasts): cool, mark the fringe, heal;
	--- then the salvage messages.
	function C.fallout_tick(self: any)
		local zones = self.fo_zones
		local nz = #zones
		local tick = self.tick
		if nz > 0 then
			local zb = self.fo_zone :: buffer
			local flags = self.flags
			local d_flags = self.d_flags
			local rt = math.max(1, math.floor(self.R.FALLOUT_HEAL_RING_TICKS + 0.5))
			local ahead = tick + Rules.FALLOUT_FRINGE_TICKS
			local budget = Rules.FALLOUT_TILES_PER_TICK
			local spent = 0
			local finished = false
			for zi = 1, nz do
				if budget <= 0 then
					break
				end
				local z = zones[zi]
				local id, list, n = z.id, z.list, z.n
				-- HOT -> ASH
				local i = z.cooled
				if i < n and tick >= z.cool_at then
					local stop = math.min(n, i + budget)
					budget -= stop - i
					while i < stop do
						local t = readi32(list, i * 4)
						i += 1
						if readu16(zb, t * 2) == id then
							local f = readu8(flags, t)
							if band(f, F_HOT) ~= 0 then
								f = band(f, NO_HOT)
								writeu8(flags, t, f)
								d_flags[#d_flags + 1] = t * 256 + f
							end
						end
						spent += 1
						if spent % 1024 == 0 then
							Coop.check()
						end
					end
					z.cooled = i
				end
				if ahead < z.heal_at or budget <= 0 then
					continue
				end
				-- the fringe: ash about to heal
				i = z.marked
				local m = math.min(due(z, ahead, rt), z.cooled)
				if i < m then
					local stop = math.min(m, i + budget)
					budget -= stop - i
					while i < stop do
						local t = readi32(list, i * 4)
						i += 1
						if readu16(zb, t * 2) == id then
							local f = readu8(flags, t)
							if band(f, F_FALLOUT) ~= 0 and band(f, F_HOT + F_HEAL) == 0 then
								f += F_HEAL
								writeu8(flags, t, f)
								d_flags[#d_flags + 1] = t * 256 + f
							end
						end
						spent += 1
						if spent % 1024 == 0 then
							Coop.check()
						end
					end
					z.marked = i
				end
				-- HEAL: back to blank land
				i = z.healed
				local h = due(z, tick, rt)
				if i < h and budget > 0 then
					local stop = math.min(h, i + budget)
					budget -= stop - i
					local fc = self.fallout_count
					while i < stop do
						local t = readi32(list, i * 4)
						i += 1
						if readu16(zb, t * 2) == id then
							local f = readu8(flags, t)
							if band(f, F_FALLOUT) ~= 0 then
								f = band(f, KEEP)
								writeu8(flags, t, f)
								d_flags[#d_flags + 1] = t * 256 + f
								fc -= 1
							end
						end
						spent += 1
						if spent % 1024 == 0 then
							self.fallout_count = fc
							Coop.check()
						end
					end
					self.fallout_count = fc
					z.healed = i
					if i >= n then
						z.done = true
						finished = true
					end
				end
			end
			if finished then
				local w = 0
				for zi = 1, nz do
					local z = zones[zi]
					if not z.done then
						w += 1
						zones[w] = z
					end
				end
				for zi = nz, w + 1, -1 do
					zones[zi] = nil
				end
			end
		end
		local humans = self.humans
		if humans ~= nil and tick % Rules.FALLOUT_SALVAGE_MSG_TICKS == 0 then
			local fs = self.fo_salv
			for _, h in humans do
				local g = fs[h]
				if g >= 1 then
					fs[h] = 0.0
					self:msg(
						h,
						Defs.MSG_GOOD,
						string.format("Salvaged %s gold from the ash", NumberFormat.render_number(g))
					)
				end
			end
		end
	end

	--- Zones still live and their stages (tests, dev): { {id, n, cooled, marked, healed, born} }.
	function C.fallout_zone_rows(self: any): { { number } }
		local out = {}
		for _, z in self.fo_zones do
			table.insert(out, { z.id, z.n, z.cooled, z.marked, z.healed, z.born })
		end
		return out
	end
end

function SimFallout._filled(n: number, v: any): { [number]: any }
	local t = table.create(n, v)
	t[0] = v
	return t
end

return SimFallout
