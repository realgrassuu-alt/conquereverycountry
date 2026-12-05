-- A scripted human for the perf tools (round 6, agent R): expands, attacks the weakest neighbour,
-- builds every kind in turn, calls commandos, fires paratroopers / EMP / orbital / eraser / atom now
-- and then, keeps the last card of each war-card offer. Deterministic (reads only the Sim).
--   local think = require("./r_human")(sim, hid); for each tick: think(); sim:step()
local Defs = require("../../src/shared/Core/Defs")

local KINDS = { "city", "factory", "defense", "bank", "barracks", "port", "fortress", "silo", "sam", "city", "city" }
local STRIKES = { "paratroopers", "emp", "orbital", "eraser", "atom" }

return function(sim: any, hid: number): () -> ()
	local next_think = 0
	local order = 0
	local function enemy_tile(): number
		local best, best_s = -1, 0.0
		for _, p in sim.sc_list do
			local s = sim.o_troops[hid] / (sim.o_troops[p] + 1.0)
			if s > best_s then
				best_s, best = s, p
			end
		end
		if best > 0 then
			return sim.sc_tile[best]
		end
		return -1
	end
	return function()
		if sim.phase ~= Defs.PHASE_PLAYING or sim.o_alive[hid] == 0 or sim.tick < next_think then
			return
		end
		next_think = sim.tick + 10
		order += 1
		sim:scan_border(hid, 600)
		local troops = sim.o_troops[hid]
		local fill = troops / math.max(sim.o_cap[hid], 1.0)
		if sim.sc_neutral > 0 and sim.sc_neutral_tile >= 0 and fill > 0.15 then
			sim:submit(hid, { type = "attack", tile = sim.sc_neutral_tile, ratio = 0.4 })
		elseif fill > 0.4 then
			local t = enemy_tile()
			if t >= 0 then
				if order % 7 == 0 then
					sim:submit(hid, { type = "reinforce", kind = "commandos" })
				end
				sim:submit(hid, { type = "attack", tile = t, ratio = 0.35 })
			end
		end
		local k = KINDS[order % #KINDS + 1]
		local kind = Defs.struct_kind_from_name(k)
		if kind >= 0 then
			local anchor = if k == "port" then sim:own_coast_tile(hid) else sim:centre_tile(hid)
			if anchor >= 0 then
				local spread = math.clamp(Defs.trunc(math.sqrt(sim.o_tiles[hid]) * 0.6), 8, 60)
				local site = sim:find_site(hid, kind, anchor, spread, 30)
				if site >= 0 then
					sim:submit(hid, { type = "build", kind = k, tile = site })
				end
			end
		end
		if order % 9 == 4 then
			local t = enemy_tile()
			if t >= 0 then
				sim:submit(hid, { type = "nuke", kind = STRIKES[(order // 9) % #STRIKES + 1], tile = t })
			end
		end
		if sim.cards_on then
			local r = sim.card_recs and sim.card_recs[hid]
			if r ~= nil and r.offer ~= nil then
				sim:submit(hid, { type = "card", uid = r.offer.moment, kind = r.offer.keys[#r.offer.keys] })
			end
		end
	end
end
