--!nocheck
-- (ours, round 8, 2026-12-05) Map/GrowthFx's pure part (Field): the flash's decay curve and the pulse's
-- bump, how a block is lit and lit again, the caps (slots, other nations' share, tiles a tick, pulse
-- size, pieces written a draw), the zoom gate, the window, the pixels (lifted colour, alpha, the dark
-- neighbours' colour), and the big-grab detection (a spike tick, a conquered nation, an ended grab of
-- nobody's land, the cooldown).
-- Run: .bin/lune.exe run tests/growth_fx.luau
local GrowthFx = require("../src/client/Map/GrowthFx")
local Field = GrowthFx.Field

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
local function near(a: number, b: number, eps: number?): boolean
	return math.abs(a - b) <= (eps or 1e-6)
end

-- a W x H map with an owner grid like GameState's (i32 a tile)
local W, H = 120, 60
local ME, BOT, BOT2 = 1, 7, 8
local function make(opts: any?)
	local o = opts or {}
	o.block = o.block or 3
	if o.fringe == nil then
		o.fringe = true -- (the soft look's dark-neighbour colours are checked; the crisp one: below)
	end
	o.color_of = o.color_of or function(id: number)
		if id == ME then
			return 1.0, 0.0, 0.0
		end
		return 0.0, 0.0, 1.0
	end
	local f = Field.new(W, H, o)
	local own = buffer.create(W * H * 4)
	return f, own
end
--- `tiles` (tile indices) become `to`'s this tick; returns ingest's results
local function take(f, own, tiles: { number }, to: number, now: number, flash: boolean?, others: boolean?)
	local changed, olds = {}, {}
	for k, t in tiles do
		changed[k] = t * 1024 + to
		olds[k] = buffer.readi32(own, t * 4)
		buffer.writei32(own, t * 4, to)
	end
	return f:ingest(changed, olds, ME, now, flash ~= false, others ~= false)
end
--- every tile of block (i, j)
local function block_tiles(f, i: number, j: number, n: number?): { number }
	local out = {}
	for y = j * f.S, j * f.S + f.S - 1 do
		for x = i * f.S, i * f.S + f.S - 1 do
			if n == nil or #out < n then
				table.insert(out, y * W + x)
			end
		end
	end
	return out
end
local function alpha_of(px: number): number
	return px // 16777216
end
local function slot_of(f, b: number): number
	return buffer.readu16(f.slot_of, b * 2)
end

-- ---------------------------------------------------------------------------------------------------------
print("curves")
local curve, bump = GrowthFx.curve, GrowthFx.bump
expect(curve(0) == 1 and curve(-1) == 1, "curve: 1 at the start")
expect(curve(1) == 0 and curve(2) == 0, "curve: 0 at the end and after")
expect(near(curve(0.5), 0.5), "curve: half way at the middle (1 - smoothstep)")
local mono = true
for k = 1, 100 do
	if curve(k / 100) > curve((k - 1) / 100) + 1e-12 then
		mono = false
	end
end
expect(mono, "curve: never rises")
expect(1 - curve(0.05) < 0.01 and curve(0.95) < 0.01, "curve: flat start and end (no visible pop or cut)")
local r = GrowthFx.PULSE_RISE
expect(bump(0) == 0 and bump(1) == 0 and bump(-0.2) == 0 and bump(1.3) == 0, "bump: 0 at both ends and outside")
expect(near(bump(r), 1), "bump: 1 at the top of its rise")
local up, down = true, true
for k = 1, 100 do
	local u0, u1 = (k - 1) / 100, k / 100
	if u1 <= r and bump(u1) < bump(u0) - 1e-12 then
		up = false
	end
	if u0 >= r and bump(u1) > bump(u0) + 1e-12 then
		down = false
	end
end
expect(up and down, "bump: rises, then falls")
expect(GrowthFx.LIFE_S >= 0.6 and GrowthFx.LIFE_S <= 0.9, "the local flash eases back in 0.6-0.9 s")
expect(GrowthFx.ALPHA_OTHER <= GrowthFx.ALPHA * 0.5 and GrowthFx.LIFE_OTHER_S <= GrowthFx.LIFE_S, "others' flash is much weaker")

-- ---------------------------------------------------------------------------------------------------------
print("a block lit, decaying, lit again")
do
	local f, own = make()
	expect(f.S == 3 and f.bw == 40 and f.bh == 20, "blocks of 3 tiles: 40 x 20")
	local b = 2 * f.bw + 2
	local n = take(f, own, block_tiles(f, 2, 2, 4), ME, 10.0)
	expect(n == 4, "4 new tiles of mine")
	local amp = math.min(1, 4 * GrowthFx.GAIN / 9)
	local s = slot_of(f, b)
	expect(s > 0 and near(f.s_amp[s], amp, 1e-5), "the block's amplitude is tiles x GAIN / area")
	f:render(10.0)
	local px = f:pixel(b)
	local a0 = math.floor(amp * GrowthFx.ALPHA * 255 + 0.5)
	expect(alpha_of(px) == a0, "alpha at the start: amplitude x ALPHA")
	local lift = math.floor(GrowthFx.LIFT * 255 + 0.5)
	expect(px % 256 == 255 and (px // 256) % 256 == lift and (px // 65536) % 256 == lift, "colour: the owner's lifted toward white")
	f:render(10.0 + GrowthFx.LIFE_S / 2)
	expect(alpha_of(f:pixel(b)) == math.floor(amp * 0.5 * GrowthFx.ALPHA * 255 + 0.5), "alpha half way: the curve")
	-- fed again at half way: from where it is
	take(f, own, block_tiles(f, 2, 2, 6), ME, 10.0 + GrowthFx.LIFE_S / 2) -- (4 are mine already: 2 new)
	local again = math.min(1, amp * 0.5 + 2 * GrowthFx.GAIN / 9)
	expect(near(f.s_amp[s], again, 1e-5), "lit again from its value now plus the new tiles")
	-- the dark neighbour took the colour (alpha 0)
	local nb = 2 * f.bw + 3
	local npx = f:pixel(nb)
	expect(alpha_of(npx) == 0 and npx % 256 == 255, "a dark neighbour has the colour at alpha 0 (no dark fringe)")
	-- after its life: dark, the slot goes back
	f:render(10.0 + GrowthFx.LIFE_S / 2 + GrowthFx.LIFE_S + 0.01)
	expect(alpha_of(f:pixel(b)) == 0 and (f:pixel(b) % 256) == 255, "dark at the end, keeping its colour")
	expect(f.used_n == 0 and f.free_n == f.lit_max and slot_of(f, b) == 0, "the slot went back")
	-- many tiles: capped at 1
	take(f, own, block_tiles(f, 5, 5), ME, 20.0)
	local s5 = slot_of(f, 5 * f.bw + 5)
	take(f, own, block_tiles(f, 5, 5), ME, 20.05) -- (all mine already: nothing)
	expect(f.s_amp[s5] <= 1 and near(f.s_amp[s5], 1), "amplitude at most 1")
	-- a tile that was already mine is not growth
	local before = f.s_t0[s5]
	local n2 = take(f, own, block_tiles(f, 5, 5, 2), ME, 20.3)
	expect(n2 == 0 and f.s_t0[s5] == before, "a tile that stays mine starts nothing")
end

-- ---------------------------------------------------------------------------------------------------------
print("caps, zoom, window, others")
do
	local f, own = make({ lit_max = 5, other_max = 2 })
	local tiles = {}
	for k = 0, 7 do
		table.insert(tiles, block_tiles(f, k * 2, 1, 1)[1])
	end
	take(f, own, tiles, ME, 1.0)
	expect(f.used_n == 5 and f.stats.dropped == 3, "LIT_MAX: 5 blocks lit, 3 dropped")
	local g, gown = make({ lit_max = 10, other_max = 2 })
	local bt = {}
	for k = 0, 4 do
		table.insert(bt, block_tiles(g, k * 2, 6, 1)[1])
	end
	take(g, gown, bt, BOT, 1.0)
	expect(g.used_n == 2 and g.n_other == 2, "OTHER_MAX: others hold 2 slots at most")
	-- the local player takes over another's block; another never takes the local player's
	local ob = 6 * g.bw + 0
	local os_ = slot_of(g, ob)
	take(g, gown, { block_tiles(g, 0, 6)[2] }, ME, 1.1)
	expect(slot_of(g, ob) == os_ and g.s_mine[os_] == true and g.n_other == 1, "mine takes over another's block")
	take(g, gown, { block_tiles(g, 0, 6)[3] }, BOT, 1.2)
	expect(g.s_mine[os_] == true and g.s_own[os_] == ME, "another never takes my block")
	-- others off (phones), or zoomed out past MIN_SCALE_OTHER
	local h, hown = make({ others = false })
	take(h, hown, { block_tiles(h, 3, 3, 1)[1] }, BOT, 1.0)
	expect(h.used_n == 0, "others off: no flash for other nations")
	take(h, hown, { block_tiles(h, 4, 3, 1)[1] }, BOT, 1.0, true, false)
	expect(h.used_n == 0, "others gated by the zoom")
	-- the local flash gated by the zoom: nothing lit, but the tiles count and the marks are kept
	local n = take(h, hown, block_tiles(h, 6, 6, 3), ME, 2.0, false)
	expect(n == 3 and h.used_n == 0, "zoomed out: no flash, the tiles still count")
	expect(buffer.readu16(h.from, (6 * h.bw + 6) * 2) == GrowthFx.NEUTRAL, "zoomed out: where the land came from is still kept")
	-- tiles a tick
	local t, town = make({ tiles_max = 3 })
	local many = {}
	for k = 0, 9 do
		table.insert(many, block_tiles(t, k, 9, 1)[1])
	end
	local nn = take(t, town, many, ME, 1.0)
	expect(nn == 10 and t.used_n == 3, "TILES_MAX: 3 tiles light a tick, all 10 count")
	-- the window
	local w, wown = make()
	w:set_window(0, 0, 9, 9)
	take(w, wown, { block_tiles(w, 20, 3, 1)[1], block_tiles(w, 3, 3, 1)[1] }, ME, 1.0)
	expect(w.used_n == 1 and slot_of(w, 3 * w.bw + 3) > 0, "only blocks in the window light")
	expect(w.wi1 == 9 and w.wj1 == 9, "window kept")
	w:set_window(-5, -5, 99, 99)
	expect(w.wi0 == 0 and w.wj0 == 0 and w.wi1 == w.bw - 1 and w.wj1 == w.bh - 1, "window clamped to the image")
end

-- ---------------------------------------------------------------------------------------------------------
print("pieces written")
do
	local f, own = make({ chunk = 8 })
	expect(f.cw == 5 and f.chh == 3 and f.cwid[1] == 8 and f.chei[f.cw * f.chh] == 4, "pieces of 8 x 8 blocks, the last row 4 high")
	take(f, own, { block_tiles(f, 1, 1, 1)[1], block_tiles(f, 30, 1, 1)[1], block_tiles(f, 1, 17, 1)[1] }, ME, 1.0)
	f:render(1.0)
	expect(f.dlist_n == 3, "three pieces changed")
	f:set_window(0, 0, 15, 15)
	local writes = {}
	local wrote = f:flush(function(x, y, w, h, px)
		table.insert(writes, { x, y, w, h, buffer.len(px) })
	end, 10)
	expect(wrote == 1 and writes[1][1] == 0 and writes[1][2] == 0 and writes[1][5] == 8 * 8 * 4, "only the piece in the window is written")
	expect(f.dlist_n == 2 and f:pending_in_window() == 0, "the others wait for the view")
	f:set_window(0, 0, 39, 19)
	expect(f:flush(function() end, 1) == 1 and f.dlist_n == 1, "UPLOADS cap: one a draw")
	expect(f:flush(function() end, 10, true) == 1 and f.dlist_n == 0, "everywhere: the rest")
	f:clear()
	expect(f.used_n == 0 and f.dlist_n == 3 and f.free_n == f.lit_max, "clear: slots back, every piece written waits (zeros)")
	local zero = true
	for _, buf in f.cbuf do
		for k = 0, buffer.len(buf) - 1 do
			if buffer.readu8(buf, k) ~= 0 then
				zero = false
			end
		end
	end
	expect(zero, "clear: the pieces are zeros")
end

-- ---------------------------------------------------------------------------------------------------------
print("big grabs: a spike tick")
do
	local f, own = make()
	f.k_area = 1
	local function n_tiles(n: number, row0: number): { number }
		local out = {}
		for k = 0, n - 1 do
			table.insert(out, (row0 + k // W) * W + k % W)
		end
		return out
	end
	-- steady growth: never a spike
	local any = false
	local tiles_now = 0
	for tick = 1, 10 do
		local list = {}
		for k = 0, 199 do
			table.insert(list, tiles_now + k)
		end
		tiles_now += 200
		local _, spike = take(f, own, list, ME, tick * 0.1)
		any = any or spike
	end
	expect(not any, "steady growth (200 a tick, as fronts do) never pulses")
	-- one attack at full tilt on a fresh start (572 full-size, the most one attack takes) is no spike
	local g, gown = make()
	local _, s1 = take(g, gown, n_tiles(572, 0), ME, 1.0)
	expect(not s1, "one attack's most in a tick is no spike")
	-- a scaled map (k_lin 2): 700 of ours = 2,800 full-size: a spike
	local k, kown = make({ k_area = 4 })
	local _, s2 = take(k, kown, n_tiles(700, 0), ME, 1.0)
	expect(s2, "full-size tiles count (K_AREA)")
	-- a big jump over the average: a spike, its blocks pulse with a ripple of at most PULSE_SPREAD_S
	local _, s3 = take(f, own, n_tiles(2400, 20), ME, 2.0)
	expect(s3 and f.stats.spike == 1, "a tick far over the usual (2,400 vs 200) pulses")
	local pulsed, maxd = 0, 0
	for q = 1, f.used_n do
		local s = f.used[q]
		if f.s_pamp[s] > 0 then
			pulsed += 1
			maxd = math.max(maxd, f.s_pt0[s] - 2.0)
		end
	end
	expect(pulsed > 0 and maxd <= GrowthFx.PULSE_SPREAD_S + 1e-6 and maxd > 0, "the spike's blocks pulse, rippling out")
	-- the cooldown
	local _, s4 = take(f, own, n_tiles(1200, 0), ME, 2.5) -- (all mine: 0 new) then a new burst
	local more = {}
	for k = 0, 2399 do
		table.insert(more, 40 * W + k)
	end
	local _, s5 = take(f, own, more, ME, 2.6)
	expect(not s4 and not s5, "no second spike inside PULSE_COOLDOWN_S")
	-- the pulse over a block: up, then gone with the slot after flash and pulse
	local s = f.used[1]
	local b = f.s_blk[s]
	f:render(2.0 + 5.0)
	expect(slot_of(f, b) == 0 and f.used_n == 0, "everything dark after the flash and the pulse")
end

-- ---------------------------------------------------------------------------------------------------------
print("big grabs: a conquered nation, an ended grab")
do
	local f, own = make()
	-- BOT holds a 30 x 15 area; BOT2 a strip; I take most of BOT's over a few ticks, and a strip of BOT2's
	for y = 30, 44 do
		for x = 30, 59 do
			buffer.writei32(own, (y * W + x) * 4, BOT)
		end
	end
	for y = 30, 44 do
		for x = 60, 65 do
			buffer.writei32(own, (y * W + x) * 4, BOT2)
		end
	end
	local t = 10.0
	for y = 30, 44 do
		local row = {}
		for x = 30, 59 do
			table.insert(row, y * W + x)
		end
		take(f, own, row, ME, t)
		t += 0.1
	end
	local strip = {}
	for y = 30, 44 do
		table.insert(strip, y * W + 60)
	end
	take(f, own, strip, ME, t)
	expect(f.vbox[BOT] ~= nil and f.vbox[BOT2] ~= nil, "a box per nation land was taken from")
	local bx = f.vbox[BOT]
	expect(bx[1] == 10 and bx[2] == 10 and bx[3] == 19 and bx[4] == 14, "the box: blocks 10..19 x 10..14")
	-- someone else takes a corner of what I took from BOT back: it must not pulse
	for y = 42, 44 do
		for x = 30, 35 do
			buffer.writei32(own, (y * W + x) * 4, 9)
		end
	end
	f:render(t + 5) -- (all dark)
	local n = f:on_conquest(ME, BOT, ME, t + 5, own)
	expect(n == 10 * 5 - 2, "the conquest pulses every block taken from the nation and still mine (48 of 50)")
	expect(f.stats.conquest == 1 and f.vbox[BOT] == nil, "the nation's box is used up")
	local still = 0
	for j = 10, 14 do
		for i = 10, 19 do
			if buffer.readu16(f.from, (j * f.bw + i) * 2) == BOT then
				still += 1
			end
		end
	end
	expect(still == 0, "its marks are used up")
	local okd = true
	for q = 1, f.used_n do
		local s = f.used[q]
		local d = f.s_pt0[s] - (t + 5)
		if d < 0 or d > GrowthFx.PULSE_SPREAD_S + 1e-6 then
			okd = false
		end
	end
	expect(okd, "the ripple: from the middle out, PULSE_SPREAD_S at most")
	-- the pulse reaches its height then ends
	f:render(t + 5 + GrowthFx.PULSE_SPREAD_S + GrowthFx.PULSE_LIFE_S * GrowthFx.PULSE_RISE)
	local peak = 0
	for q = 1, f.used_n do
		peak = math.max(peak, alpha_of(f:pixel(f.s_blk[f.used[q]])))
	end
	expect(peak > 0 and peak <= math.floor(GrowthFx.PULSE_AMP * GrowthFx.ALPHA * 255 + 0.5), "the pulse: soft (PULSE_AMP x ALPHA at most)")
	f:render(t + 5 + GrowthFx.PULSE_SPREAD_S + GrowthFx.PULSE_LIFE_S + 0.01)
	expect(f.used_n == 0, "the pulse is over")
	-- somebody else's conquest: nothing pulses, the box goes
	expect(f:on_conquest(9, BOT2, ME, t + 6, own) == 0 and f.vbox[BOT2] == nil, "another's conquest: no pulse, the box forgotten")
	-- the pulse's cap
	local g, gown = make({ pulse_max = 7 })
	for y = 0, 29 do
		local row = {}
		for x = 0, 59 do
			table.insert(row, y * W + x)
		end
		for _, tt in row do
			buffer.writei32(gown, tt * 4, BOT)
		end
		take(g, gown, row, ME, 1.0, false)
	end
	expect(g:on_conquest(ME, BOT, ME, 2.0, gown) == 7 and g.used_n == 7, "PULSE_MAX: 7 blocks at most")
	-- an ended grab of nobody's land
	local h, hown = make()
	local small = {}
	for x = 0, 99 do
		table.insert(small, x)
	end
	take(h, hown, small, ME, 1.0)
	expect(h:on_grab_ended(ME, 1.5, hown) == 0 and h.region_full == 0, "a small grab: no pulse, the count starts again")
	local big = {}
	for y = 10, 39 do
		for x = 0, 59 do
			table.insert(big, y * W + x)
		end
	end
	take(h, hown, big, ME, 2.0)
	h:render(5.0)
	local pn = h:on_grab_ended(ME, 5.0, hown)
	expect(pn > 0 and h.stats.region == 1, "a grab past REGION_MIN_FULL pulses its land")
	expect(h:on_grab_ended(ME, 5.2, hown) == 0, "nothing left to pulse")
	local big2 = {}
	for y = 40, 59 do
		for x = 0, 99 do
			table.insert(big2, y * W + x)
		end
	end
	take(h, hown, big2, ME, 5.5)
	expect(h:on_grab_ended(ME, 5.6, hown) == 0, "the cooldown holds a second grab pulse back")
end

-- ---------------------------------------------------------------------------------------------------------
print("images: the split, blocks grow to fit")
do
	-- every piece inside exactly one image, images at most IMAGE_MAX a side, IMAGES_MAX of them
	local function check(f, what: string)
		local imgs = f:images()
		local ok = #imgs <= GrowthFx.IMAGES_MAX
		for _, r in imgs do
			ok = ok and r[3] <= GrowthFx.IMAGE_MAX and r[4] <= GrowthFx.IMAGE_MAX and r[3] > 0 and r[4] > 0
		end
		for cj = 0, f.chh - 1 do
			for ci = 0, f.cw - 1 do
				local c = cj * f.cw + ci + 1
				local x, y, w, h = ci * f.CH, cj * f.CH, f.cwid[c], f.chei[c]
				local r = imgs[(y // f.th) * f.icols + (x // f.tw) + 1]
				ok = ok and r ~= nil and x >= r[1] and y >= r[2] and x + w <= r[1] + r[3] and y + h <= r[2] + r[4]
			end
		end
		expect(ok, what)
	end
	local w = Field.new(2000, 1000, { block = 1 })
	expect(w.S == 1 and w.bw == 2000 and w.bh == 1000, "the World map on a desktop: one tile a block")
	local imgs = w:images()
	expect(#imgs == 2 and imgs[1][3] == 1024 and imgs[2][1] == 1024 and imgs[2][3] == 976 and imgs[1][4] == 1000, "two images split at 1,024 (a piece edge)")
	check(w, "World: every piece inside one image")
	local p = Field.new(2000, 1000, { block = 2 })
	expect(p.S == 2 and #p:images() == 1 and p.bw == 1000, "the World map on a phone: blocks of 2, one image")
	check(p, "World on a phone: every piece inside one image")
	local f = Field.new(4000, 1500, { block = 3 })
	expect(f.S == 3 and f.bw == 1334 and f.bh == 500 and #f:images() == 2, "4,000 x 1,500 at 3: two images")
	check(f, "4,000 x 1,500: every piece inside one image")
	local g = Field.new(3000, 2500, { block = 1 })
	expect(g.S == 3 and #g:images() == 1, "3,000 x 2,500: blocks grow to 3 to fit two images")
	check(g, "3,000 x 2,500: every piece inside one image")
	local odd = Field.new(2000, 1000, { block = 1, chunk = 24 })
	check(odd, "a piece size that is not a power of two: every piece inside one image")
end

print("crisp: no colour on dark neighbours")
do
	local f, own = make({ fringe = false })
	local b = 2 * f.bw + 2
	take(f, own, block_tiles(f, 2, 2, 4), ME, 10.0)
	f:render(10.0)
	expect(alpha_of(f:pixel(b)) > 0, "the block is lit")
	expect(f:pixel(2 * f.bw + 3) == 0 and f:pixel(3 * f.bw + 3) == 0, "its dark neighbours stay empty")
end

print(("%d/%d passed"):format(total - fails, total))
if fails > 0 then
	print(("%d failures"):format(fails))
	error("growth_fx failed")
end
