--!native
--!strict
-- (ours, 2026-12-03) Walls on the borders a Defense Post covers: the pure half of Map/StructureDecor.
-- The owner: "defense port puts little walls and if its put near a border it puts wall borders between
-- u and enemy etc. when allied becomes a bridge".
--
-- A post of owner P covers the tiles within the Sim's defense range (Rules.defense_range(), our
-- tiles, the plain dx^2 + dy^2 <= R^2 of map.range_d2). Every tile of P in that disc with a
-- 4-neighbour owned by ANOTHER owner Q (not unclaimed land, not water) gives an EDGE: a WALL when P
-- and Q are hostile, a BRIDGE (an open gate) when they are allies or teammates. An edge is coded as one
-- number: ((P * N + tile) * 4 + dir) * 2 + style, dir 0 west / 1 east / 2 north / 3 south of the tile,
-- style 0 wall / 1 bridge. Two posts of P covering the same edge give the same code (the layer keeps
-- one); a post of Q across the border gives Q's own edge on Q's side, so two hostile posts face each
-- other with two walls.
-- `runs` merges the edges along a tile row / column into straight pieces of at most `run_max` tiles
-- (one wall frame each) in the owner's colour; `towers` puts a tower on their joints.
--
-- How the layer keeps it cheap (64% of the players are on phones): a post's edges are worked out
-- again only when it is dirty (a tile changed hands within its reach: the CELL grid below; an
-- alliance of its owner changed; it was built, captured or removed), no more often than every half
-- second, and only while it is near the view, within a budget of tiles a frame.
-- No Roblox types here: tests/structure_decor.luau runs it in Lune.
local BorderWalls = {}

BorderWalls.WALL = 0
BorderWalls.BRIDGE = 1

local readi32 = buffer.readi32

--- Scans the disc of radius `R` (our tiles) round tile `centre` on a W x H map whose owners are
--- `owners` (i32 a tile, GameState.owner) for the border edges of owner `P` (see the header), writing
--- their codes into out[1..n]. `allied(Q)` says whether P and Q are friends. Stops at `max_edges`.
--- Returns n and the number of tiles looked at.
function BorderWalls.scan(
	owners: buffer,
	W: number,
	H: number,
	centre: number,
	R: number,
	P: number,
	allied: (number) -> boolean,
	out: { number },
	max_edges: number?
): (number, number)
	local N = W * H
	local cx, cy = centre % W, centre // W
	local r = math.floor(R)
	local R2 = R * R
	local cap = max_edges or math.huge
	local n, visits = 0, 0
	local friend: { [number]: boolean } = {}
	local base = P * N
	for y = math.max(0, cy - r), math.min(H - 1, cy + r) do
		local dy = y - cy
		local rem = R2 - dy * dy
		if rem < 0 then
			continue
		end
		local dx_max = math.floor(math.sqrt(rem))
		local x0, x1 = math.max(0, cx - dx_max), math.min(W - 1, cx + dx_max)
		local row = y * W
		for x = x0, x1 do
			visits += 1
			local t = row + x
			if readi32(owners, t * 4) ~= P then
				continue
			end
			for d = 0, 3 do
				local nt
				if d == 0 then
					if x == 0 then
						continue
					end
					nt = t - 1
				elseif d == 1 then
					if x == W - 1 then
						continue
					end
					nt = t + 1
				elseif d == 2 then
					if y == 0 then
						continue
					end
					nt = t - W
				else
					if y == H - 1 then
						continue
					end
					nt = t + W
				end
				local q = readi32(owners, nt * 4)
				if q == 0 or q == P then
					continue
				end
				local f = friend[q]
				if f == nil then
					f = allied(q) == true
					friend[q] = f
				end
				n += 1
				out[n] = ((base + t) * 4 + d) * 2 + (if f then 1 else 0)
				if n >= cap then
					return n, visits
				end
			end
		end
	end
	return n, visits
end

--- (P, tile, dir, style) of an edge code on a map of N tiles.
function BorderWalls.decode(code: number, N: number): (number, number, number, number)
	local style = code % 2
	local c2 = code // 2
	local d = c2 % 4
	local c3 = c2 // 4
	return c3 // N, c3 % N, d, style
end

function BorderWalls.encode(P: number, tile: number, d: number, style: number, N: number): number
	return ((P * N + tile) * 4 + d) * 2 + style
end

--- An order-free checksum of codes[1..n] (did a post's edges change?).
function BorderWalls.signature(codes: { number }, n: number): number
	local a, b = 0, 0
	for i = 1, n do
		local c = codes[i]
		a = (a + c) % 4294967291
		b = (b + (c % 65521) * (c % 65519 + 1)) % 4294967291
	end
	return a * 7 + b + n * 131
end

export type Run = {
	--- true: along a row (a north / south edge), false: along a column
	horiz: boolean,
	--- the edge line: v of a row's edge, u of a column's (map units: tile edges are whole numbers)
	edge: number,
	--- the first tile along the line (u for a row, v for a column) and how many tiles
	start: number,
	len: number,
	--- +1 / -1: the side of the edge P's tile is on (+v for a north edge, +u for a west edge)
	inward: number,
	owner: number,
	style: number,
	--- unique for the piece (line, start, owner, style, len): the layer keeps a frame by it
	key: number,
}

--- The edges codes[1..n] (deduplicated or not) as straight pieces of at most `run_max` tiles, sorted
--- by line and position. A piece holds one owner and one style.
function BorderWalls.runs(codes: { number }, n: number, W: number, H: number, run_max: number): { Run }
	local N = W * H
	local MAXP = math.max(W, H) + 1
	local keys = table.create(n)
	for i = 1, n do
		local P, t, d, style = BorderWalls.decode(codes[i], N)
		local x, y = t % W, t // W
		local line, pos
		if d >= 2 then
			line = y * 2 + (d - 2)
			pos = x
		else
			line = 2 * H + x * 2 + d
			pos = y
		end
		keys[i] = ((line * MAXP + pos) * 1024 + P) * 2 + style
	end
	table.sort(keys)
	local runs: { Run } = {}
	local i = 1
	local rmax = math.max(1, run_max)
	while i <= n do
		local k = keys[i]
		local style = k % 2
		local k2 = k // 2
		local P = k2 % 1024
		local k3 = k2 // 1024
		local pos = k3 % MAXP
		local line = k3 // MAXP
		local len = 1
		local j = i + 1
		while j <= n do
			local kj = keys[j]
			if kj == keys[j - 1] then
				-- (the same edge twice)
				j += 1
				continue
			end
			if len >= rmax or kj ~= ((line * MAXP + pos + len) * 1024 + P) * 2 + style then
				break
			end
			len += 1
			j += 1
		end
		local run: Run
		if line < 2 * H then
			local y, side = line // 2, line % 2
			run = {
				horiz = true,
				edge = y + side,
				start = pos,
				len = len,
				inward = if side == 0 then 1 else -1,
				owner = P,
				style = style,
				key = k * 16 + len,
			}
		else
			local l2 = line - 2 * H
			local x, side = l2 // 2, l2 % 2
			run = {
				horiz = false,
				edge = x + side,
				start = pos,
				len = len,
				inward = if side == 0 then 1 else -1,
				owner = P,
				style = style,
				key = k * 16 + len,
			}
		end
		table.insert(runs, run)
		i = j
	end
	return runs
end

--- The coarse grid that tells which posts a changed tile may concern: cells of `C` tiles (C >= the
--- defense range + 1, so a tile within reach of a post lies in the post's cell or one next to it).
function BorderWalls.cell_size(R: number): number
	return math.max(2, math.ceil(R) + 1)
end

function BorderWalls.cell_of(t: number, W: number, C: number): number
	local cw = (W + C - 1) // C
	return ((t // W) // C) * cw + (t % W) // C
end

--- The cells (ids) a post at `tile` is to hear from: its own and the 8 round it, inside the map.
function BorderWalls.post_cells(tile: number, W: number, H: number, C: number): { number }
	local cw = (W + C - 1) // C
	local ch = (H + C - 1) // C
	local cx, cy = (tile % W) // C, (tile // W) // C
	local out = {}
	for y = math.max(0, cy - 1), math.min(ch - 1, cy + 1) do
		for x = math.max(0, cx - 1), math.min(cw - 1, cx + 1) do
			table.insert(out, y * cw + x)
		end
	end
	return out
end

--- How many blocks (merlons and gaps, a merlon at both ends) a wall piece of `len` tiles shows: 2 a
--- tile + 1, 9 at most (a UIGradient holds 20 keypoints; a crisp block takes 2). A bridge's: its planks.
function BorderWalls.blocks(len: number, style: number): number
	if style == BorderWalls.BRIDGE then
		return 7
	end
	return math.min(9, 2 * len + 1)
end

export type Tower = {
	--- the joint (a tile corner, map units) and the side its wall stands on (one of ox / oy is +-1)
	u: number,
	v: number,
	ox: number,
	oy: number,
	owner: number,
	key: number,
}

--- A tower on the ends of the wall pieces (the joints between pieces and the ends of a wall), one per
--- joint and owner, none closer than `min_gap` tiles to another of the same owner (they would bunch up
--- on a ragged border), at most `cap`, in the pieces' order. Bridges have none.
function BorderWalls.towers(runs: { Run }, cap: number, min_gap: number?): { Tower }
	local out: { Tower } = {}
	if cap <= 0 then
		return out
	end
	local seen: { [number]: boolean } = {}
	local g2 = (min_gap or 0) ^ 2
	for _, r in runs do
		if r.style ~= BorderWalls.WALL then
			continue
		end
		for e = 0, 1 do
			local along = r.start + e * r.len
			local u, v, ox, oy
			if r.horiz then
				u, v, ox, oy = along, r.edge, 0, r.inward
			else
				u, v, ox, oy = r.edge, along, r.inward, 0
			end
			local key = (v * 65536 + u) * 1024 + r.owner
			if not seen[key] then
				seen[key] = true
				local near = false
				if g2 > 0 then
					for _, t in out do
						if t.owner == r.owner and (t.u - u) ^ 2 + (t.v - v) ^ 2 < g2 then
							near = true
							break
						end
					end
				end
				if near then
					continue
				end
				table.insert(out, { u = u, v = v, ox = ox, oy = oy, owner = r.owner, key = key })
				if #out >= cap then
					return out
				end
			end
		end
	end
	return out
end

return BorderWalls
