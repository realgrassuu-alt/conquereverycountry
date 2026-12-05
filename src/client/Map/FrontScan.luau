--!native
-- (ours, perf 2026-12-04) The pure part of Map/FrontLayer's poll: which of the local player's border
-- tiles face each attacked owner, and the largest connected clusters of them. No Roblox types, so
-- tools/perf/border_bench.luau and tests/front_scan.luau run it in Lune.
local FrontScan = {}

--- Border tiles of the local player touching each owner in `wanted`, into `out`: owner -> { tile }
--- (its lists emptied first and kept; an owner with none has an empty list or none). `tracker` is the
--- UI's BorderTracker (its `border` set).
function FrontScan.by_owner(
	st: any,
	tracker: any,
	wanted: { [number]: boolean },
	out: { [number]: { number } }
)
	for _, list in out do
		table.clear(list)
	end
	local border = tracker.border
	local W = st.map.W
	local N = st.map.N or (W * st.map.H)
	local own = st.owner
	if typeof(own) == "buffer" then
		-- (perf, 2026-12-04) GameState.tile_owner inlined: every neighbour here is on the map (the
		-- edge tests below), where it is a plain read of the owner grid. A big nation's border is
		-- tens of thousands of tiles and this ran every 200 ms of an attack: 8 ms a time on a PC.
		for t in border do
			local x = t % W
			local hit = 0
			if x > 0 then
				local o = buffer.readi32(own, (t - 1) * 4)
				if wanted[o] then
					hit = o
				end
			end
			if hit == 0 and x < W - 1 then
				local o = buffer.readi32(own, (t + 1) * 4)
				if wanted[o] then
					hit = o
				end
			end
			if hit == 0 and t >= W then
				local o = buffer.readi32(own, (t - W) * 4)
				if wanted[o] then
					hit = o
				end
			end
			if hit == 0 and t + W < N then
				local o = buffer.readi32(own, (t + W) * 4)
				if wanted[o] then
					hit = o
				end
			end
			if hit ~= 0 then
				local list = out[hit]
				if list == nil then
					list = {}
					out[hit] = list
				end
				table.insert(list, t)
			end
		end
		return
	end
	for t in border do
		local x = t % W
		local hit = 0
		local o = 0
		if x > 0 then
			o = st:tile_owner(t - 1)
			if wanted[o] then
				hit = o
			end
		end
		if hit == 0 and x < W - 1 then
			o = st:tile_owner(t + 1)
			if wanted[o] then
				hit = o
			end
		end
		if hit == 0 and t >= W then
			o = st:tile_owner(t - W)
			if wanted[o] then
				hit = o
			end
		end
		if hit == 0 and t + W < N then
			o = st:tile_owner(t + W)
			if wanted[o] then
				hit = o
			end
		end
		if hit ~= 0 then
			local list = out[hit]
			if list == nil then
				list = {}
				out[hit] = list
			end
			table.insert(list, t)
		end
	end
end

return FrontScan
