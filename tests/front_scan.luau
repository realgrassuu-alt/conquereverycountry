--!nocheck
-- (ours, perf 2026-12-04) The client's border walks after they were inlined: Map/FrontScan.by_owner (the
-- front labels' poll) and UI/BorderTracker._refresh (neighbours, neutral land, coasts) must give what
-- the plain walks gave (GameState.tile_owner / _neighbours4 / _note), on random owner grids with
-- water, fallout and the map's edges; BorderTracker's incremental border must match a fresh bind.
-- Run: .bin/lune.exe run tests/front_scan.luau
local FrontScan = require("../src/client/Map/FrontScan")
local BorderTracker = require("../src/client/UI/BorderTracker")

local fails, total = 0, 0
local function expect(cond: any, what: string)
	total += 1
	if cond then
		print("  ok   " .. what)
	else
		fails += 1
		print("FAIL " .. what)
	end
end

-- a small seeded generator (Lune has no Random)
local function rand(seed: number)
	local x = seed * 7919 + 17
	local r = {}
	function r.NextNumber(_): number
		x = (x * 1103515245 + 12345) % 2147483648
		return x / 2147483648
	end
	function r.NextInteger(self, a: number, b: number): number
		return a + math.floor(self:NextNumber() * (b - a + 1))
	end
	return r
end

-- a GameState-like mock: owner grid (i32 buffer), flags (u8), map with coastal / bodies / contestable
local function make_state(W: number, H: number, seed: number, me: number)
	local rng = rand(seed)
	local N = W * H
	local own = buffer.create(N * 4)
	local flags = buffer.create(N)
	local coastal = buffer.create(N)
	local water = {}
	-- blobs of owners 1..6 on land, some water
	for i = 0, N - 1 do
		local x, y = i % W, i // W
		local o = ((x // 7) + (y // 5) * 3 + rng:NextInteger(0, 1)) % 7
		if rng:NextNumber() < 0.08 then
			o = 0
		end
		if (x * 7 + y * 3) % 23 == 0 then
			water[i] = true
			o = 0
		end
		buffer.writei32(own, i * 4, o)
		if o == 0 and not water[i] and rng:NextNumber() < 0.3 then
			buffer.writeu8(flags, i, 1) -- fallout
		end
	end
	for i = 0, N - 1 do
		if not water[i] then
			local x = i % W
			for _, n in { if x > 0 then i - 1 else -1, if x < W - 1 then i + 1 else -1, i - W, i + W } do
				if n >= 0 and n < N and water[n] then
					buffer.writeu8(coastal, i, 1)
				end
			end
		end
	end
	local map = {
		W = W,
		H = H,
		N = N,
		coastal = coastal,
		is_contestable = function(_, t)
			return not water[t]
		end,
		coast_body_of = function(_, t)
			return 1 + (t % W) // 10
		end,
	}
	local st = {
		map = map,
		owner = own,
		flags = flags,
		N = N,
		local_owner = me,
	}
	function st.tile_owner(self, i)
		if i >= 0 and i < N then
			return buffer.readi32(self.owner, i * 4)
		end
		return 0
	end
	function st.get_owner(_, id)
		return { id = id, tiles = 1 }
	end
	return st
end

-- the walks as they were before the inlining
local function ref_fronts(st, border, wanted)
	local out = {}
	local W, N = st.map.W, st.map.N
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
			out[hit] = out[hit] or {}
			table.insert(out[hit], t)
		end
	end
	return out
end

local function ref_refresh(bt)
	local nbs, bodies, neutral = {}, {}, false
	local st = bt.state
	for i in bt.border do
		bt:_neighbours4(i)
		for k = 1, bt._nn do
			local t = bt._nb[k]
			local o = st:tile_owner(t)
			if o ~= bt.me then
				if o == 0 then
					if not neutral and st.map:is_contestable(t) and bit32.band(buffer.readu8(st.flags, t), 1) == 0 then
						neutral = true
					end
				else
					nbs[o] = true
				end
			end
		end
		if buffer.readu8(st.map.coastal, i) == 1 then
			bodies[st.map:coast_body_of(i)] = true
		end
	end
	return nbs, bodies, neutral
end

local function same_set(a, b): boolean
	for k in a do
		if not b[k] then
			return false
		end
	end
	for k in b do
		if not a[k] then
			return false
		end
	end
	return true
end

for _, case in { { 40, 30, 1, 2 }, { 97, 61, 7, 3 }, { 64, 64, 11, 5 } } do
	local W, H, seed, me = case[1], case[2], case[3], case[4]
	local tag = ("%dx%d seed %d: "):format(W, H, seed)
	local st = make_state(W, H, seed, me)
	local bt = BorderTracker.new()
	bt:bind(st, me)
	local nb = 0
	for _ in bt.border do
		nb += 1
	end
	expect(nb > 0, tag .. "a border (" .. nb .. " tiles)")
	-- fronts, for one, two and every other owner
	for _, wanted in { { [1] = true }, { [1] = true, [4] = true }, { [1] = true, [3] = true, [4] = true, [5] = true, [6] = true, [0] = nil } } do
		local out = {}
		FrontScan.by_owner(st, bt, wanted, out)
		local ref = ref_fronts(st, bt.border, wanted)
		local ok = true
		for o, list in ref do
			local got = out[o] or {}
			if #got ~= #list then
				ok = false
			else
				for i = 1, #list do
					if got[i] ~= list[i] then
						ok = false -- (the same walk: the same order too)
					end
				end
			end
		end
		for o, list in out do
			if #list > 0 and ref[o] == nil then
				ok = false
			end
		end
		expect(ok, tag .. "front tiles a wanted owner, in the same order")
	end
	-- the tracker's refresh
	bt._dirty = true
	bt._computed_msec = -1e9
	bt:_refresh()
	local nbs, bodies, neutral = ref_refresh(bt)
	expect(same_set(bt._neighbours, nbs), tag .. "neighbours as the plain walk")
	expect(same_set(bt._bodies, bodies), tag .. "coast bodies as the plain walk")
	expect(bt._touches_neutral == neutral, tag .. "touches neutral as the plain walk (" .. tostring(neutral) .. ")")
	-- tiles change hands: the incremental border stays the bind's
	local rng = rand(seed + 100)
	for _ = 1, 400 do
		local t = rng:NextInteger(0, W * H - 1)
		local o = if rng:NextNumber() < 0.5 then me else rng:NextInteger(0, 6)
		buffer.writei32(st.owner, t * 4, o)
		bt:on_tiles_changed({ t * 1024 + o })
	end
	local fresh = BorderTracker.new()
	fresh:bind(st, me)
	expect(same_set(bt.border, fresh.border), tag .. "after 400 changes the border is a fresh bind's")
	bt._dirty = true
	bt._computed_msec = -1e9
	bt:_refresh()
	nbs, bodies, neutral = ref_refresh(bt)
	expect(
		same_set(bt._neighbours, nbs) and same_set(bt._bodies, bodies) and bt._touches_neutral == neutral,
		tag .. "and its refresh is the plain walk's"
	)
end

print(("%d/%d passed"):format(total - fails, total))
if fails > 0 then
	print(("%d failed"):format(fails))
end
