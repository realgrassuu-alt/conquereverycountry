--!native
-- (ours, round 8, 2026-12-05) The land growth effect. The owner: "make the effect for growing your land".
-- What it shows:
--   * Fresh land flashes. The block of BLOCK x BLOCK tiles a new tile of the local player's falls in is lit
--     in the owner's colour lifted toward white (LIFT) and eases back to nothing over LIFE_S (`curve`). A
--     block that keeps getting tiles is lit again from where it is (its value now + new tiles x GAIN / the
--     block's area, at most 1), so a pushing front carries a bright rim that trails off behind it. Other
--     nations get a much weaker, shorter flash (ALPHA_OTHER, LIFE_OTHER_S): desktops only, in view only.
--   * A big grab gets one extra soft pulse (`bump`) over its area, rippling out from the area's middle
--     over PULSE_SPREAD_S:
--       - a nation the local player conquered (GameState.conquest): every block it took from them, at any
--         time (Field.from remembers who each block's land was taken from);
--       - a land grab into nobody's land that ended (attack_ended, target 0) after REGION_MIN_FULL
--         full-size tiles: the blocks taken from nobody since the last such pulse;
--       - a tick that brought far more land than usual: BIG_MIN_FULL full-size tiles (more than one attack
--         takes in a tick, Rules.MAX_TILES_PER_TICK) and BIG_RATIO x the running average.
--     Spikes and grabs wait PULSE_COOLDOWN_S between pulses; conquests never wait.
-- How it is drawn: EditableImages of the map's blocks (straight alpha, one pixel a block; IMAGES_MAX of at
-- most IMAGE_MAX a side, split on piece edges) stretched over the map, one ImageLabel each, in the overlay
-- under the rails and plates (Z 1, beside Map/FalloutGlow's). Crisp like the map (ResampleMode Pixelated:
-- the owner wants no blur): a desktop block is ONE tile, so the flash has the land's own shape; phones 2 x 2.
-- (SMOOTH: linearly filtered instead; a block that goes dark keeps its colour at alpha 0 and a newly lit
-- block colours its dark neighbours too, so the filter fades to the colour, not to black. Tried in round 8:
-- at a fast front it read as a pale mist.) Only lit blocks are worked out: each holds a slot (LIT_MAX at
-- most; other nations OTHER_MAX of them). The images are written in CHUNK x CHUNK-block pieces, only those
-- that changed and lie near the view, UPLOADS_MAX a draw. Drawn UPDATE_S apart (phones UPDATE_S_MOBILE,
-- coarser blocks, no other nations), a draw that took long waits DUTY times as long, and not on a frame the
-- map surface wrote one of its images (MapSurface.uploaded: Roblox shows one EditableImage update a frame;
-- SKIP_MAX frames at most).
-- No new flashes zoomed out past MIN_SCALE px a tile (MIN_SCALE_OTHER for others): a block is then a pixel
-- or two. Nothing in the title's attract mode.
-- Cost (round 8, measured in Studio): see CLAUDE.md "Land growth". Profiler labels: "CEC map growth" (the
-- draw, MapView) and "CEC growth ingest" (the tiles_changed listener, inside "CEC gs tiles").
-- The pure part (Field: blocks, slots, pulses, pixels) runs in Lune: tests/growth_fx.luau.
-- Dev (AF_DIAG only): the local player's attribute `af_growth` = on | off | stats | pulse; the answer in
-- `af_growth_result`.
local IS_ROBLOX = (game :: any) ~= nil
local AssetService: any = if IS_ROBLOX then game:GetService("AssetService") else nil
local UserInputService: any = if IS_ROBLOX then game:GetService("UserInputService") else nil
local FrameClock: any = if IS_ROBLOX
	then require((script :: any).Parent:WaitForChild("FrameClock"))
	else (require :: any)("./FrameClock")
local profilebegin: (string) -> () = (debug :: any).profilebegin or function(_: string) end
local profileend: () -> () = (debug :: any).profileend or function() end

local GrowthFx = {}
GrowthFx.__index = GrowthFx

-- the look ----------------------------------------------------------------------------------------------
--- The local player's fresh land: from bright back to normal (s)
GrowthFx.LIFE_S = 0.85
GrowthFx.LIFE_OTHER_S = 0.55
--- The owner's colour lifted this far toward white
GrowthFx.LIFT = 0.6
GrowthFx.LIFT_OTHER = 0.35
--- Overlay alpha of a fully lit block
GrowthFx.ALPHA = 0.8
GrowthFx.ALPHA_OTHER = 0.24
--- A block's brightness from one tick's tiles: tiles x GAIN / the block's area (at most 1). A slow front
--- takes a tile or two of a block a tick: one fresh tile lights a 2 x 2 block fully
GrowthFx.GAIN = 4.0
GrowthFx.GAIN_OTHER = 2.0
--- The big-grab pulse: its height (x ALPHA), length, the share of it spent rising, and how long its ripple
--- takes from the area's middle to its far edge
GrowthFx.PULSE_AMP = 0.55
GrowthFx.PULSE_LIFE_S = 0.9
GrowthFx.PULSE_RISE = 0.3
GrowthFx.PULSE_SPREAD_S = 0.35
-- big grabs ---------------------------------------------------------------------------------------------
--- A spike: at least this many full-size tiles in one tick (one attack takes 572 at most: four at full
--- tilt on their first tick are not a spike) ...
GrowthFx.BIG_MIN_FULL = 2400
--- ... and this many times the running average of the local player's tiles a tick
GrowthFx.BIG_RATIO = 3.0
GrowthFx.BIG_EMA_K = 0.2
--- A land grab into nobody's land that ends after this many full-size tiles pulses its area
GrowthFx.REGION_MIN_FULL = 1500
GrowthFx.PULSE_COOLDOWN_S = 1.5
-- zoom --------------------------------------------------------------------------------------------------
--- px per tile below which no new flash starts (pulses still do: they cover whole areas)
GrowthFx.MIN_SCALE = 1.1
GrowthFx.MIN_SCALE_OTHER = 2.2
-- budgets -----------------------------------------------------------------------------------------------
--- Tiles a side of a block (more when the map needs more than IMAGES_MAX images of IMAGE_MAX a side)
GrowthFx.BLOCK = 1
GrowthFx.BLOCK_MOBILE = 2
GrowthFx.IMAGE_MAX = 1024
GrowthFx.IMAGES_MAX = 2
--- Soft (linearly filtered) instead of crisp
GrowthFx.SMOOTH = false
--- Blocks lit at once; other nations' share
GrowthFx.LIT_MAX = 14000
GrowthFx.LIT_MAX_MOBILE = 3500
GrowthFx.OTHER_MAX = 3000
--- Blocks one pulse lights at most
GrowthFx.PULSE_MAX = 8000
GrowthFx.PULSE_MAX_MOBILE = 2500
--- Tiles one tick may light (the rest of a huge tick only counts toward the big-grab checks)
GrowthFx.TILES_MAX = 6000
--- Blocks a side of an image piece, and pieces written a draw
GrowthFx.CHUNK = 32
GrowthFx.UPLOADS_MAX = 48
GrowthFx.UPLOADS_MAX_MOBILE = 12
-- pacing ------------------------------------------------------------------------------------------------
GrowthFx.UPDATE_S = 1 / 30
GrowthFx.UPDATE_S_MOBILE = 1 / 15
GrowthFx.DUTY = 6
GrowthFx.SKIP_MAX = 2
--- The window: the view's blocks and a quarter of the view (at least WIN_MIN blocks) more each way
GrowthFx.WIN_MIN = 4
GrowthFx.Z = 1
--- Other nations' flash on desktops (phones: never)
GrowthFx.OTHERS = true

--- Field.from's mark for land taken from nobody
local NEUTRAL = 0xFFFF
GrowthFx.NEUTRAL = NEUTRAL

local floor = math.floor
local sqrt = math.sqrt
local readu8, writeu8 = buffer.readu8, buffer.writeu8
local readu16, writeu16 = buffer.readu16, buffer.writeu16
local writeu32 = buffer.writeu32
local readi32 = buffer.readi32

-- -------------------------------------------------------------------------------------------------------
-- Curves
-- -------------------------------------------------------------------------------------------------------

--- The flash: 1 at u = 0, easing to 0 at u = 1 with a flat start and a flat end (1 - smoothstep).
function GrowthFx.curve(u: number): number
	if u <= 0 then
		return 1
	elseif u >= 1 then
		return 0
	end
	local v = 1 - u
	return v * v * (1 + 2 * u)
end
local curve = GrowthFx.curve

--- The pulse: 0 at u = 0, up to 1 at PULSE_RISE (smoothstep), back to 0 at u = 1.
function GrowthFx.bump(u: number): number
	if u <= 0 or u >= 1 then
		return 0
	end
	local r = GrowthFx.PULSE_RISE
	if u < r then
		local t = u / r
		return t * t * (3 - 2 * t)
	end
	local t = (u - r) / (1 - r)
	return 1 - t * t * (3 - 2 * t)
end
local bump = GrowthFx.bump

-- -------------------------------------------------------------------------------------------------------
-- Field: the blocks, their slots and pixels (pure: no Roblox types)
-- -------------------------------------------------------------------------------------------------------

local Field = {}
Field.__index = Field
GrowthFx.Field = Field

--- Tiles a side of a block on a W x H map: `want`, or more until the blocks fit IMAGES_MAX images.
function Field.block_for(W: number, H: number, want: number): number
	local IM, N = GrowthFx.IMAGE_MAX, GrowthFx.IMAGES_MAX
	local s = math.max(1, want)
	while math.ceil(math.ceil(W / s) / IM) * math.ceil(math.ceil(H / s) / IM) > N do
		s += 1
	end
	return s
end

--- A field over a W x H tile map. opts: block, lit_max, other_max, pulse_max, tiles_max, chunk,
--- others (bool), fringe (bool: dark neighbours take a lit block's colour; for a filtered image),
--- k_area (full-size tiles in one of ours), color_of(owner) -> r, g, b (0..1).
function Field.new(W: number, H: number, opts: any?): any
	local o = opts or {}
	local S = Field.block_for(W, H, o.block or GrowthFx.BLOCK)
	local bw, bh = math.ceil(W / S), math.ceil(H / S)
	local L = o.lit_max or GrowthFx.LIT_MAX
	local CH = o.chunk or GrowthFx.CHUNK
	local cw, chh = math.ceil(bw / CH), math.ceil(bh / CH)
	local self = setmetatable({}, Field) :: any
	self.W, self.H, self.S = W, H, S
	self.bw, self.bh = bw, bh
	--- the images: an even split of the blocks, each side a whole number of pieces (a piece is never cut)
	-- and at most IMAGE_MAX
	local IM = GrowthFx.IMAGE_MAX
	local step = math.max(CH, (IM // CH) * CH)
	local icols, irows = math.ceil(bw / IM), math.ceil(bh / IM)
	local tw = math.min(step, math.ceil(math.ceil(bw / icols) / CH) * CH)
	local th = math.min(step, math.ceil(math.ceil(bh / irows) / CH) * CH)
	self.tw, self.th = tw, th
	self.icols, self.irows = math.ceil(bw / tw), math.ceil(bh / th)
	self.fringe = o.fringe == true
	self.lit_max = L
	self.other_max = math.min(L, o.other_max or GrowthFx.OTHER_MAX)
	self.pulse_max = o.pulse_max or GrowthFx.PULSE_MAX
	self.tiles_max = o.tiles_max or GrowthFx.TILES_MAX
	self.others = o.others ~= false
	self.k_area = o.k_area or 1
	self.color_of = o.color_of
	--- per block: its slot (0: dark), and who the local player's land there was taken from (0: nobody
	--- recorded, NEUTRAL: nobody's land, else that owner)
	self.slot_of = buffer.create(bw * bh * 2)
	self.from = buffer.create(bw * bh * 2)
	--- per slot: block, flash amplitude and start, pulse amplitude and start (may be ahead: the ripple),
	--- this tick's tiles, owner, the local player's or not, a fresh slot (its dark neighbours get its
	--- colour), the alpha and colour last written
	self.s_blk = table.create(L, 0)
	self.s_amp = table.create(L, 0)
	self.s_t0 = table.create(L, 0)
	self.s_pamp = table.create(L, 0)
	self.s_pt0 = table.create(L, 0)
	self.s_acc = table.create(L, 0)
	self.s_own = table.create(L, 0)
	self.s_mine = table.create(L, false)
	self.s_new = table.create(L, false)
	self.s_alpha = table.create(L, 0)
	self.s_rgb = table.create(L, -1)
	self.s_pos = table.create(L, 0)
	--- free slots (a stack), the slots in use (dense; s_pos: where each is), others' count
	local free = table.create(L, 0)
	for s = 1, L do
		free[s] = L + 1 - s
	end
	self.free, self.free_n = free, L
	self.used, self.used_n = table.create(L, 0), 0
	self.n_other = 0
	--- slots given tiles this tick
	self.touched, self.touched_n = {}, 0
	--- image pieces: CH x CH blocks each (smaller at the right / bottom edge), their pixels (made when first
	--- written), and the ones changed since written to the image
	self.CH, self.cw, self.chh = CH, cw, chh
	self.cwid, self.chei = table.create(cw * chh, 0), table.create(cw * chh, 0)
	for cj = 0, chh - 1 do
		for ci = 0, cw - 1 do
			local c = cj * cw + ci + 1
			self.cwid[c] = math.min(CH, bw - ci * CH)
			self.chei[c] = math.min(CH, bh - cj * CH)
		end
	end
	self.cbuf = {} :: { [number]: buffer }
	self.cdirty = buffer.create(cw * chh)
	self.dlist, self.dlist_n = {} :: { number }, 0
	--- the blocks near the view (flashes start and pieces are written only here)
	self.wi0, self.wj0, self.wi1, self.wj1 = 0, 0, bw - 1, bh - 1
	--- owner -> packed colour (the local player's lift, others' lift)
	self.col_mine, self.col_other = {} :: { [number]: number }, {} :: { [number]: number }
	--- big grabs: per owner taken from (0: nobody's land) the box of blocks marked in `from`; the running
	--- average of the local player's full-size tiles a tick; full-size tiles taken from nobody since the
	--- last grab pulse; when the last spike / grab pulse was
	self.vbox = {} :: { [number]: { number } }
	self.ema = 0.0
	self.region_full = 0.0
	self.last_pulse = -math.huge
	self.stats = { peak = 0, dropped = 0, conquest = 0, region = 0, spike = 0, pulsed = 0 }
	return self
end

--- The images, row by row: { x0, y0, w, h } in blocks.
function Field.images(self: any): { { number } }
	local out = {}
	for r = 0, self.irows - 1 do
		for c = 0, self.icols - 1 do
			local x0, y0 = c * self.tw, r * self.th
			table.insert(out, { x0, y0, math.min(self.tw, self.bw - x0), math.min(self.th, self.bh - y0) })
		end
	end
	return out
end

--- Colours are worked out again (owners added, colours changed).
function Field.palette_changed(self: any)
	table.clear(self.col_mine)
	table.clear(self.col_other)
end

function Field._color(self: any, o: number, mine: boolean): number
	local cache = if mine then self.col_mine else self.col_other
	local c = cache[o]
	if c == nil then
		local r, g, b = 0.6, 0.6, 0.6
		local fn = self.color_of
		if fn ~= nil then
			r, g, b = fn(o)
		end
		local k = if mine then GrowthFx.LIFT else GrowthFx.LIFT_OTHER
		r, g, b = r + (1 - r) * k, g + (1 - g) * k, b + (1 - b) * k
		c = floor(math.clamp(r, 0, 1) * 255 + 0.5)
			+ floor(math.clamp(g, 0, 1) * 255 + 0.5) * 256
			+ floor(math.clamp(b, 0, 1) * 255 + 0.5) * 65536
		cache[o] = c
	end
	return c
end

--- The window in blocks (clamped to the image).
function Field.set_window(self: any, i0: number, j0: number, i1: number, j1: number)
	self.wi0 = math.max(0, i0)
	self.wj0 = math.max(0, j0)
	self.wi1 = math.min(self.bw - 1, i1)
	self.wj1 = math.min(self.bh - 1, j1)
end

--- Block b's slot for owner `o`: its own, a new one (0 when none is free or others have their share), or
--- the local player's taking over another's (others never take one of the local player's).
local function slot_for(self: any, b: number, o: number, mine: boolean): number
	local s = readu16(self.slot_of, b * 2)
	if s == 0 then
		if self.free_n == 0 or (not mine and self.n_other >= self.other_max) then
			self.stats.dropped += 1
			return 0
		end
		s = self.free[self.free_n]
		self.free[self.free_n] = nil
		self.free_n -= 1
		writeu16(self.slot_of, b * 2, s)
		self.s_blk[s] = b
		self.s_amp[s] = 0
		self.s_t0[s] = -1e9
		self.s_pamp[s] = 0
		self.s_pt0[s] = -1e9
		self.s_acc[s] = 0
		self.s_own[s] = o
		self.s_mine[s] = mine
		self.s_new[s] = true
		self.s_alpha[s] = 0
		self.s_rgb[s] = -1
		local n = self.used_n + 1
		self.used_n = n
		self.used[n] = s
		self.s_pos[s] = n
		if not mine then
			self.n_other += 1
		end
		if n > self.stats.peak then
			self.stats.peak = n
		end
		return s
	end
	if self.s_mine[s] ~= mine then
		if not mine then
			return 0
		end
		self.s_mine[s] = true
		self.s_own[s] = o
		self.n_other -= 1
	elseif self.s_own[s] ~= o then
		self.s_own[s] = o
	end
	return s
end
Field._slot_for = slot_for

local function grow_box(self: any, key: number, i: number, j: number)
	local bx = self.vbox[key]
	if bx == nil then
		self.vbox[key] = { i, j, i, j }
		return
	end
	if i < bx[1] then
		bx[1] = i
	elseif i > bx[3] then
		bx[3] = i
	end
	if j < bx[2] then
		bx[2] = j
	elseif j > bx[4] then
		bx[4] = j
	end
end

--- GameState.tiles_changed: { tile * 1024 + owner } and the owners they had (nil: unknown). `me`: the
--- local player; `flash_local` / `flash_other`: new flashes may start (the zoom). Returns the local
--- player's new tiles and whether the tick was a spike (it pulses).
function Field.ingest(
	self: any,
	changed: { number },
	olds: { number }?,
	me: number,
	now: number,
	flash_local: boolean,
	flash_other: boolean
): (number, boolean)
	local W, S, bw = self.W, self.S, self.bw
	local from = self.from
	local wi0, wj0, wi1, wj1 = self.wi0, self.wj0, self.wi1, self.wj1
	local budget = self.tiles_max
	local others = flash_other and self.others
	local s_acc = self.s_acc
	local touched = self.touched
	local tn = self.touched_n
	local n_local, n_neutral = 0, 0
	for k = 1, #changed do
		local packed = changed[k]
		local o = packed % 1024
		if o == 0 then
			continue
		end
		local mine = o == me
		if not mine and not others then
			continue
		end
		local t = packed // 1024
		local x = t % W
		local y = t // W
		local i = x // S
		local j = y // S
		local b = j * bw + i
		if mine then
			local old = if olds ~= nil then olds[k] else -1
			if old == me then
				continue
			end
			n_local += 1
			if old >= 0 then
				local mark = if old == 0 then NEUTRAL else old
				if old == 0 then
					n_neutral += 1
				end
				if readu16(from, b * 2) ~= mark then
					writeu16(from, b * 2, mark)
					grow_box(self, old, i, j)
				end
			end
			if not flash_local then
				continue
			end
		end
		if budget <= 0 or i < wi0 or i > wi1 or j < wj0 or j > wj1 then
			continue
		end
		budget -= 1
		local s = slot_for(self, b, o, mine)
		if s == 0 then
			continue
		end
		if s_acc[s] == 0 then
			tn += 1
			touched[tn] = s
		end
		s_acc[s] += 1
	end
	-- a spike (decided before the average takes this tick in)
	local n_full = n_local * self.k_area
	local spike = flash_local
		and n_full >= GrowthFx.BIG_MIN_FULL
		and n_full >= GrowthFx.BIG_RATIO * self.ema
		and now - self.last_pulse >= GrowthFx.PULSE_COOLDOWN_S
	self.ema += (n_full - self.ema) * GrowthFx.BIG_EMA_K
	self.region_full += n_neutral * self.k_area
	-- the touched blocks are lit again from where they are now
	local s_amp, s_t0, s_mine = self.s_amp, self.s_t0, self.s_mine
	local area = S * S
	local g_mine, g_other = GrowthFx.GAIN / area, GrowthFx.GAIN_OTHER / area
	local life_mine, life_other = GrowthFx.LIFE_S, GrowthFx.LIFE_OTHER_S
	local ci0, cj0, ci1, cj1 = math.huge, math.huge, -1, -1
	for q = 1, tn do
		local s = touched[q]
		local mine = s_mine[s]
		local v = s_amp[s] * curve((now - s_t0[s]) / (if mine then life_mine else life_other))
		v += s_acc[s] * (if mine then g_mine else g_other)
		s_amp[s] = if v > 1 then 1 else v
		s_t0[s] = now
		s_acc[s] = 0
		if spike and mine then
			local b = self.s_blk[s]
			local i, j = b % bw, b // bw
			ci0, cj0 = math.min(ci0, i), math.min(cj0, j)
			ci1, cj1 = math.max(ci1, i), math.max(cj1, j)
		end
	end
	if spike and ci1 >= 0 then
		-- the tick's own blocks pulse, rippling from their middle
		self.last_pulse = now
		self.stats.spike += 1
		local mx, my = (ci0 + ci1) * 0.5, (cj0 + cj1) * 0.5
		local dmax = math.max(1, sqrt(((ci1 - ci0) * 0.5) ^ 2 + ((cj1 - cj0) * 0.5) ^ 2))
		local spread, amp = GrowthFx.PULSE_SPREAD_S, GrowthFx.PULSE_AMP
		local n = 0
		for q = 1, tn do
			local s = touched[q]
			if s_mine[s] and n < self.pulse_max then
				local b = self.s_blk[s]
				local i, j = b % bw, b // bw
				self.s_pamp[s] = amp
				self.s_pt0[s] = now + spread * sqrt((i - mx) ^ 2 + (j - my) ^ 2) / dmax
				n += 1
			end
		end
		self.stats.pulsed += n
	end
	for q = 1, tn do
		touched[q] = nil
	end
	self.touched_n = 0
	return n_local, spike
end

--- One pulse over the blocks of box (i0, j0, i1, j1) that hold the local player's land: those marked
--- `mark` in `from` (the marks are used up), or all of them (mark nil). Only blocks in the window light
--- (PULSE_MAX at most, rows from the middle out); `own` is the tile owner grid (i32), `me` the local
--- player. Returns the blocks lit.
function Field.pulse_area(
	self: any,
	i0: number,
	j0: number,
	i1: number,
	j1: number,
	mark: number?,
	me: number,
	now: number,
	own: buffer
): number
	i0, j0 = math.max(0, i0), math.max(0, j0)
	i1, j1 = math.min(self.bw - 1, i1), math.min(self.bh - 1, j1)
	if i1 < i0 or j1 < j0 or me <= 0 then
		return 0
	end
	local W, H, S, bw = self.W, self.H, self.S, self.bw
	local from = self.from
	local wi0, wj0, wi1, wj1 = self.wi0, self.wj0, self.wi1, self.wj1
	local mx, my = (i0 + i1) * 0.5, (j0 + j1) * 0.5
	local dmax = math.max(1, sqrt(((i1 - i0) * 0.5) ^ 2 + ((j1 - j0) * 0.5) ^ 2))
	local spread, amp = GrowthFx.PULSE_SPREAD_S, GrowthFx.PULSE_AMP
	local cap = self.pulse_max
	-- the samples: 4 tiles of a block (its inner 2 x 2, the corners of a 3 x 3)
	local a = S // 4
	local c = S - 1 - S // 4
	local n = 0
	local full = false
	local jc = floor(my)
	for d = 0, math.max(jc - j0, j1 - jc) do
		for side = 0, 1 do
			if side == 1 and d == 0 then
				continue
			end
			local j = if side == 0 then jc + d else jc - d
			if j < j0 or j > j1 then
				continue
			end
			local row = j * bw
			local ty0 = math.min(H - 1, j * S + a)
			local ty1 = math.min(H - 1, j * S + c)
			local inrow = j >= wj0 and j <= wj1
			for i = i0, i1 do
				local b = row + i
				if mark ~= nil then
					if readu16(from, b * 2) ~= mark then
						continue
					end
					writeu16(from, b * 2, 0)
				end
				if full or not inrow or i < wi0 or i > wi1 then
					continue
				end
				local tx0 = math.min(W - 1, i * S + a)
				local tx1 = math.min(W - 1, i * S + c)
				local q = (if readi32(own, (ty0 * W + tx0) * 4) == me then 1 else 0)
					+ (if readi32(own, (ty0 * W + tx1) * 4) == me then 1 else 0)
					+ (if readi32(own, (ty1 * W + tx0) * 4) == me then 1 else 0)
					+ (if readi32(own, (ty1 * W + tx1) * 4) == me then 1 else 0)
				if q == 0 then
					continue
				end
				local s = slot_for(self, b, me, true)
				if s == 0 then
					full = true
					continue
				end
				local pa = amp * q / 4
				if pa > self.s_pamp[s] or now - self.s_pt0[s] >= GrowthFx.PULSE_LIFE_S then
					self.s_pamp[s] = pa
				end
				self.s_pt0[s] = now + spread * sqrt((i - mx) ^ 2 + (j - my) ^ 2) / dmax
				n += 1
				if n >= cap then
					full = true
				end
			end
		end
	end
	self.stats.pulsed += n
	return n
end

--- GameState.conquest: `by` took `victim`. The local player's conquest pulses every block it took from the
--- victim; anybody's forgets the victim's box.
function Field.on_conquest(self: any, by: number, victim: number, me: number, now: number, own: buffer?): number
	local bx = self.vbox[victim]
	if bx == nil or victim <= 0 then
		return 0
	end
	self.vbox[victim] = nil
	if by ~= me or me <= 0 or own == nil then
		return 0
	end
	self.stats.conquest += 1
	return self:pulse_area(bx[1], bx[2], bx[3], bx[4], victim, me, now, own)
end

--- One of the local player's grabs of nobody's land ended: past REGION_MIN_FULL full-size tiles since the
--- last such pulse (and the cooldown), the blocks taken from nobody pulse. The count starts again
--- either way.
function Field.on_grab_ended(self: any, me: number, now: number, own: buffer?): number
	local full = self.region_full
	self.region_full = 0
	local bx = self.vbox[0]
	if bx == nil then
		return 0
	end
	if full < GrowthFx.REGION_MIN_FULL or now - self.last_pulse < GrowthFx.PULSE_COOLDOWN_S or own == nil then
		return 0
	end
	self.vbox[0] = nil
	self.last_pulse = now
	self.stats.region += 1
	return self:pulse_area(bx[1], bx[2], bx[3], bx[4], NEUTRAL, me, now, own)
end

--- Block b's pixel (packed RGBA8, little-endian: r + g * 256 + b * 65536 + a * 16777216) into its piece.
local function put(self: any, b: number, px: number)
	local bw, CH = self.bw, self.CH
	local i = b % bw
	local j = b // bw
	local ci = i // CH
	local cj = j // CH
	local c = cj * self.cw + ci
	local wid = self.cwid[c + 1]
	local buf = self.cbuf[c + 1]
	if buf == nil then
		buf = buffer.create(wid * self.chei[c + 1] * 4)
		self.cbuf[c + 1] = buf
	end
	writeu32(buf, ((j - cj * CH) * wid + (i - ci * CH)) * 4, px)
	if readu8(self.cdirty, c) == 0 then
		writeu8(self.cdirty, c, 1)
		local n = self.dlist_n + 1
		self.dlist_n = n
		self.dlist[n] = c
	end
end
Field._put = put

--- The pixel of block b as last written (tests): packed RGBA8, or 0 when its piece was never written.
function Field.pixel(self: any, b: number): number
	local bw, CH = self.bw, self.CH
	local i, j = b % bw, b // bw
	local ci, cj = i // CH, j // CH
	local c = cj * self.cw + ci
	local buf = self.cbuf[c + 1]
	if buf == nil then
		return 0
	end
	return buffer.readu32(buf, ((j - cj * CH) * self.cwid[c + 1] + (i - ci * CH)) * 4)
end

--- Works out every lit block at `now` into the pieces (only changed pixels are written); blocks gone dark
--- give their slots back.
function Field.render(self: any, now: number)
	local used = self.used
	local slot_of = self.slot_of
	local s_blk, s_amp, s_t0, s_pamp, s_pt0 = self.s_blk, self.s_amp, self.s_t0, self.s_pamp, self.s_pt0
	local s_mine, s_own, s_new, s_alpha, s_rgb, s_pos = self.s_mine, self.s_own, self.s_new, self.s_alpha, self.s_rgb, self.s_pos
	local life_mine, life_other = GrowthFx.LIFE_S, GrowthFx.LIFE_OTHER_S
	local a_mine, a_other = GrowthFx.ALPHA * 255, GrowthFx.ALPHA_OTHER * 255
	local plife = GrowthFx.PULSE_LIFE_S
	local bw, bh = self.bw, self.bh
	local col_mine, col_other = self.col_mine, self.col_other
	-- (the pieces: put() inlined for the lit blocks, the hot path)
	local CH, cw = self.CH, self.cw
	local cbuf, cwid, chei, cdirty, dlist = self.cbuf, self.cwid, self.chei, self.cdirty, self.dlist
	local fringe = self.fringe
	local used_n = self.used_n
	local q = 1
	while q <= used_n do
		local s = used[q]
		local mine = s_mine[s]
		local life = if mine then life_mine else life_other
		local age = now - s_t0[s]
		local v = 0
		if age < life then
			-- (curve, inlined)
			local u = age / life
			if u <= 0 then
				v = s_amp[s]
			else
				local w = 1 - u
				v = s_amp[s] * w * w * (1 + 2 * u)
			end
		end
		local pdone = true
		local pa = s_pamp[s]
		if pa > 0 then
			local pg = now - s_pt0[s]
			if pg < plife then
				pdone = false
				if pg > 0 then
					v += pa * bump(pg / plife)
				end
			else
				s_pamp[s] = 0
			end
		end
		if v > 1 then
			v = 1
		end
		local a = floor(v * (if mine then a_mine else a_other) + 0.5)
		local own = s_own[s]
		local rgb = (if mine then col_mine else col_other)[own] or self:_color(own, mine)
		local b = s_blk[s]
		if a ~= s_alpha[s] or rgb ~= s_rgb[s] then
			s_alpha[s] = a
			s_rgb[s] = rgb
			local i = b % bw
			local j = b // bw
			local ci = i // CH
			local cj = j // CH
			local c = cj * cw + ci
			local wid = cwid[c + 1]
			local buf = cbuf[c + 1]
			if buf == nil then
				buf = buffer.create(wid * chei[c + 1] * 4)
				cbuf[c + 1] = buf
			end
			writeu32(buf, ((j - cj * CH) * wid + (i - ci * CH)) * 4, rgb + a * 16777216)
			if readu8(cdirty, c) == 0 then
				writeu8(cdirty, c, 1)
				local dn = self.dlist_n + 1
				self.dlist_n = dn
				dlist[dn] = c
			end
			if s_new[s] and not fringe then
				s_new[s] = false
			elseif s_new[s] then
				-- (SMOOTH) its dark neighbours take its colour (alpha 0): the filter fades to it, not to black
				s_new[s] = false
				for dj = -1, 1 do
					local jj = j + dj
					if jj < 0 or jj >= bh then
						continue
					end
					for di = -1, 1 do
						local ii = i + di
						if (di ~= 0 or dj ~= 0) and ii >= 0 and ii < bw then
							local nb = jj * bw + ii
							if readu16(slot_of, nb * 2) == 0 then
								put(self, nb, rgb)
							end
						end
					end
				end
			end
		end
		if age >= life and pdone then
			-- dark (its pixel's alpha was written 0 above): the slot goes back
			local moved = used[used_n]
			used[q] = moved
			s_pos[moved] = q
			used[used_n] = nil
			used_n -= 1
			writeu16(slot_of, b * 2, 0)
			local fn = self.free_n + 1
			self.free_n = fn
			self.free[fn] = s
			if not mine then
				self.n_other -= 1
			end
			continue
		end
		q += 1
	end
	self.used_n = used_n
end

--- Writes the changed pieces in the window (all of them: `everywhere`) through
--- write(x, y, w, h, pixels), `cap` at most. Returns how many.
function Field.flush(self: any, write: (number, number, number, number, buffer) -> (), cap: number, everywhere: boolean?): number
	local n = self.dlist_n
	if n == 0 then
		return 0
	end
	local CH, cw = self.CH, self.cw
	local ci0, cj0 = self.wi0 // CH, self.wj0 // CH
	local ci1, cj1 = self.wi1 // CH, self.wj1 // CH
	local dl, cd = self.dlist, self.cdirty
	local keep, wrote = 0, 0
	for q = 1, n do
		local c = dl[q]
		local ci, cj = c % cw, c // cw
		if wrote < cap and (everywhere or (ci >= ci0 and ci <= ci1 and cj >= cj0 and cj <= cj1)) then
			writeu8(cd, c, 0)
			write(ci * CH, cj * CH, self.cwid[c + 1], self.chei[c + 1], self.cbuf[c + 1])
			wrote += 1
		else
			keep += 1
			dl[keep] = c
		end
	end
	for q = keep + 1, n do
		dl[q] = nil
	end
	self.dlist_n = keep
	return wrote
end

--- Changed pieces waiting in the window.
function Field.pending_in_window(self: any): number
	local CH, cw = self.CH, self.cw
	local ci0, cj0 = self.wi0 // CH, self.wj0 // CH
	local ci1, cj1 = self.wi1 // CH, self.wj1 // CH
	local k = 0
	for q = 1, self.dlist_n do
		local c = self.dlist[q]
		local ci, cj = c % cw, c // cw
		if ci >= ci0 and ci <= ci1 and cj >= cj0 and cj <= cj1 then
			k += 1
		end
	end
	return k
end

--- Everything dark again (a new state or snapshot): the slots go back, the marks and the boxes are
--- forgotten, every piece ever written is zeros and waits to be written (flush everywhere).
function Field.clear(self: any)
	for q = 1, self.used_n do
		local s = self.used[q]
		writeu16(self.slot_of, self.s_blk[s] * 2, 0)
		self.s_acc[s] = 0
		self.used[q] = nil
	end
	self.used_n = 0
	self.n_other = 0
	local L = self.lit_max
	table.clear(self.free)
	for s = 1, L do
		self.free[s] = L + 1 - s
	end
	self.free_n = L
	buffer.fill(self.from, 0, 0)
	table.clear(self.vbox)
	self.ema = 0.0
	self.region_full = 0.0
	self.last_pulse = -math.huge
	for c, buf in self.cbuf do
		buffer.fill(buf, 0, 0)
		if readu8(self.cdirty, c - 1) == 0 then
			writeu8(self.cdirty, c - 1, 1)
			self.dlist_n += 1
			self.dlist[self.dlist_n] = c - 1
		end
	end
	self:palette_changed()
end

-- -------------------------------------------------------------------------------------------------------
-- The layer (MapView: { "growth", "GrowthFx", overlay })
-- -------------------------------------------------------------------------------------------------------

local function is_phone(): boolean
	return UserInputService.TouchEnabled and not UserInputService.KeyboardEnabled
end

function GrowthFx.new(parent: Instance, view: any)
	local self = setmetatable({}, GrowthFx) :: any
	-- (a box over the whole map view holding one ImageLabel an image)
	local root = Instance.new("Frame")
	root.Name = "GrowthFx"
	root.BackgroundTransparency = 1
	root.BorderSizePixel = 0
	root.Size = UDim2.fromScale(1, 1)
	root.Active = false
	root.Visible = false
	root.ZIndex = GrowthFx.Z
	root.Parent = parent
	self.root = root
	self.view = view
	self.phone = is_phone()
	--- (dev A / B: `af_growth off`)
	self.enabled = true
	self._conns = {} :: { any }
	self._state = nil :: any
	self._field = nil :: any
	--- the images: { x0, y0, w, h (blocks), img, label, sx0, sy0, sx1, sy1 (last laid out) }
	self._tiles = {} :: { any }
	--- every image was made (an EditableImage can be refused: the memory budget)
	self._ok = false
	self._vis = false
	self._next = 0.0
	self._skipped = 0
	self._write = function(x: number, y: number, w: number, h: number, px: buffer)
		local f = self._field
		local t = if f ~= nil then self._tiles[(y // f.th) * f.icols + (x // f.tw) + 1] else nil
		if t ~= nil and t.img ~= nil then
			t.img:WritePixelsBuffer(Vector2.new(x - t.x0, y - t.y0), Vector2.new(w, h), px)
		end
	end
	--- (dev: costs, EMA ms; `af_growth stats`)
	self.perf = {
		draws = 0,
		draw_ms = 0.0,
		draw_max = 0.0,
		writes = 0,
		ingests = 0,
		ingest_ms = 0.0,
		ingest_max = 0.0,
	}
	if workspace:GetAttribute("AF_DIAG") == true then
		self:_diag()
	end
	return self
end

function GrowthFx._show(self: any, on: boolean)
	if self._vis ~= on then
		self._vis = on
		self.root.Visible = on
	end
end

function GrowthFx._drop_images(self: any)
	for _, t in self._tiles do
		if t.img ~= nil then
			t.img:Destroy()
		end
		t.label:Destroy()
	end
	table.clear(self._tiles)
	self._ok = false
end

--- One EditableImage + ImageLabel an image of field f.
function GrowthFx._make_images(self: any, f: any)
	self:_drop_images()
	local ok_all = true
	for k, r in f:images() do
		local okk, img = pcall(function()
			return AssetService:CreateEditableImage({ Size = Vector2.new(r[3], r[4]) })
		end)
		local im = if okk then img else nil
		ok_all = ok_all and im ~= nil
		local l = Instance.new("ImageLabel")
		l.Name = "Growth_" .. k
		l.BackgroundTransparency = 1
		l.BorderSizePixel = 0
		l.ScaleType = Enum.ScaleType.Stretch
		l.ResampleMode = if GrowthFx.SMOOTH then Enum.ResamplerMode.Default else Enum.ResamplerMode.Pixelated
		l.Active = false
		l.Visible = false
		l.ZIndex = 1
		if im ~= nil then
			l.ImageContent = Content.fromObject(im)
		end
		l.Parent = self.root
		table.insert(self._tiles, {
			x0 = r[1],
			y0 = r[2],
			w = r[3],
			h = r[4],
			img = im,
			label = l,
			sx0 = math.huge,
			sy0 = math.huge,
			sx1 = -math.huge,
			sy1 = -math.huge,
		})
	end
	self._ok = ok_all
	if not ok_all then
		-- (the map is drawn without the effect; its pieces of the images still made are not written)
		warn("[CEC] growth fx: EditableImage unavailable (memory budget): no land growth effect")
	end
end

--- The images over the map for the camera: edges snapped to whole px (as MapSurface.layout), each
--- shown only when on screen.
function GrowthFx._layout(self: any)
	local f = self._field
	local cam = self.view.rig
	local S = f.S
	local vp = cam._vp
	local vx, vy = if vp ~= nil then vp.X else math.huge, if vp ~= nil then vp.Y else math.huge
	for _, t in self._tiles do
		local sx0, sy0 = cam:map_to_screen(t.x0 * S, t.y0 * S)
		local sx1, sy1 = cam:map_to_screen((t.x0 + t.w) * S, (t.y0 + t.h) * S)
		sx0, sy0, sx1, sy1 = math.round(sx0), math.round(sy0), math.round(sx1), math.round(sy1)
		local l = t.label
		local vis = sx1 > 0 and sy1 > 0 and sx0 < vx and sy0 < vy
		if l.Visible ~= vis then
			l.Visible = vis
		end
		if vis and (sx0 ~= t.sx0 or sy0 ~= t.sy0 or sx1 ~= t.sx1 or sy1 ~= t.sy1) then
			t.sx0, t.sy0, t.sx1, t.sy1 = sx0, sy0, sx1, sy1
			l.Position = UDim2.fromOffset(sx0, sy0)
			l.Size = UDim2.fromOffset(sx1 - sx0, sy1 - sy0)
		end
	end
end

function GrowthFx.bind(self: any, state: any)
	self:unbind()
	self._state = state
	local function connect(sig: any, fn: (...any) -> ())
		if sig ~= nil and sig.Connect ~= nil then
			table.insert(self._conns, sig:Connect(fn))
		end
	end
	connect(state.snapshot_loaded, function()
		self:_reset()
	end)
	connect(state.tiles_changed, function(changed: { number }, olds: { number }?)
		self:_on_tiles(changed, olds)
	end)
	connect(state.conquest, function(by: number, victim: number)
		self:_on_conquest(by, victim)
	end)
	connect(state.attack_ended, function(aid: number)
		self:_on_attack_ended(aid)
	end)
	connect(state.owner_added, function()
		if self._field ~= nil then
			self._field:palette_changed()
		end
	end)
	self:_reset()
end

function GrowthFx.unbind(self: any)
	for _, c in self._conns do
		c:Disconnect()
	end
	table.clear(self._conns)
	if self._field ~= nil and self._ok then
		self._field:clear()
		self._field:flush(self._write, math.huge, true)
	end
	self._state = nil
	self:_show(false)
end

function GrowthFx.destroy(self: any)
	self:unbind()
	self:_drop_images()
	self.root:Destroy()
end

--- A state (re)loaded: everything dark; a field (and image) for the map's size.
function GrowthFx._reset(self: any)
	local st = self._state
	self:_show(false)
	if st == nil or st.map == nil then
		return
	end
	local map = st.map
	local W, H = map.W or st.W, map.H or st.H
	if W == nil or H == nil then
		return
	end
	local k = tonumber(map.k_lin) or 1
	local f = self._field
	if f == nil or f.W ~= W or f.H ~= H then
		local phone = self.phone
		f = Field.new(W, H, {
			block = if phone then GrowthFx.BLOCK_MOBILE else GrowthFx.BLOCK,
			lit_max = if phone then GrowthFx.LIT_MAX_MOBILE else GrowthFx.LIT_MAX,
			pulse_max = if phone then GrowthFx.PULSE_MAX_MOBILE else GrowthFx.PULSE_MAX,
			others = GrowthFx.OTHERS and not phone,
			fringe = GrowthFx.SMOOTH,
			k_area = k * k,
		})
		self._field = f
		self:_make_images(f)
	else
		f:clear()
		f.k_area = k * k
		if self._ok then
			f:flush(self._write, math.huge, true)
		end
	end
	f.color_of = function(o: number): (number, number, number)
		local s = self._state
		local c = if s ~= nil then s:owner_color(o) else nil
		if typeof(c) == "Color3" then
			return c.R, c.G, c.B
		end
		return 0.6, 0.6, 0.6
	end
	self._next = 0
end

--- The window (blocks near the view) from the camera.
function GrowthFx._window(self: any)
	local f = self._field
	local cam = self.view.rig
	local S = f.S
	local u0, v0, u1, v1 = cam:visible_rect()
	local i0, j0, i1, j1 = floor(u0 / S), floor(v0 / S), floor(u1 / S), floor(v1 / S)
	local mi = math.max(GrowthFx.WIN_MIN, (i1 - i0) // 4)
	local mj = math.max(GrowthFx.WIN_MIN, (j1 - j0) // 4)
	f:set_window(i0 - mi, j0 - mj, i1 + mi, j1 + mj)
end

function GrowthFx._active(self: any): boolean
	return self.enabled and self._field ~= nil and self._ok and self._state ~= nil and not self.view._attract
end

function GrowthFx._on_tiles(self: any, changed: { number }, olds: { number }?)
	if not self:_active() then
		return
	end
	local st = self._state
	local f = self._field
	local me = st.local_owner or 0
	local scale = self.view.rig.scale
	local t0 = os.clock()
	profilebegin("CEC growth ingest")
	self:_window()
	f:ingest(
		changed,
		olds,
		me,
		FrameClock.now(),
		me > 0 and scale >= GrowthFx.MIN_SCALE,
		(not self.phone) and scale >= GrowthFx.MIN_SCALE_OTHER
	)
	profileend()
	local p = self.perf
	local ms = (os.clock() - t0) * 1000
	p.ingests += 1
	p.ingest_ms += (ms - p.ingest_ms) * 0.05
	if ms > p.ingest_max then
		p.ingest_max = ms
	end
end

function GrowthFx._on_conquest(self: any, by: number, victim: number)
	if not self:_active() then
		return
	end
	local st = self._state
	self:_window()
	self._field:on_conquest(by, victim, st.local_owner or 0, FrameClock.now(), st.owner)
end

function GrowthFx._on_attack_ended(self: any, aid: number)
	if not self:_active() then
		return
	end
	local st = self._state
	local me = st.local_owner or 0
	local a = st.attacks and st.attacks[aid]
	if a == nil or me <= 0 or a.attacker ~= me or a.target ~= 0 then
		return
	end
	self:_window()
	self._field:on_grab_ended(me, FrameClock.now(), st.owner)
end

function GrowthFx.tick(self: any, _dt: number)
	local f = self._field
	if f == nil or not self._ok or self._state == nil then
		return
	end
	if f.used_n == 0 and f.dlist_n == 0 then
		if self._vis then
			self:_show(false)
		end
		return
	end
	-- laid over the map (the blocks may reach a little past its right / bottom edge), moved when the
	-- camera did
	self:_layout()
	self:_window()
	if f.used_n == 0 and f:pending_in_window() == 0 then
		-- (dark; pieces away from the view are written when it gets there)
		self:_show(false)
		return
	end
	local now = FrameClock.now()
	if now < self._next then
		return
	end
	local surface = self.view.surface
	if surface ~= nil and surface.uploaded and self._skipped < GrowthFx.SKIP_MAX then
		self._skipped += 1
		return
	end
	self._skipped = 0
	local t0 = os.clock()
	f:render(now)
	local wrote = f:flush(self._write, if self.phone then GrowthFx.UPLOADS_MAX_MOBILE else GrowthFx.UPLOADS_MAX)
	self:_show(f.used_n > 0)
	local took = os.clock() - t0
	local wait = if self.phone then GrowthFx.UPDATE_S_MOBILE else GrowthFx.UPDATE_S
	-- (not while a Studio film steps the clock: its frames take real time the film does not)
	if FrameClock.film == nil then
		wait = math.max(wait, took * GrowthFx.DUTY)
	end
	self._next = now + wait
	local p = self.perf
	local ms = took * 1000
	p.draws += 1
	p.writes += wrote
	p.draw_ms += (ms - p.draw_ms) * 0.05
	if ms > p.draw_max then
		p.draw_max = ms
	end
end

-- -------------------------------------------------------------------------------------------------------
-- Dev (AF_DIAG only)
-- -------------------------------------------------------------------------------------------------------

function GrowthFx._diag(self: any)
	local player = game:GetService("Players").LocalPlayer
	if player == nil then
		return
	end
	player:GetAttributeChangedSignal("af_growth"):Connect(function()
		local cmd = player:GetAttribute("af_growth")
		if type(cmd) ~= "string" or cmd == "" then
			return
		end
		player:SetAttribute("af_growth", "")
		local ok, res = pcall(self._diag_run, self, cmd)
		player:SetAttribute("af_growth_result", if ok then res else "error: " .. tostring(res))
	end)
end

function GrowthFx._diag_run(self: any, cmd: string): string
	local f = self._field
	if cmd == "off" then
		self.enabled = false
		if f ~= nil and self._ok then
			f:clear()
			f:flush(self._write, math.huge, true)
		end
		self:_show(false)
		return "growth fx off"
	elseif cmd == "on" then
		self.enabled = true
		return "growth fx on"
	elseif cmd == "reset" then
		local p = self.perf
		p.draws, p.draw_ms, p.draw_max, p.writes, p.ingests, p.ingest_ms, p.ingest_max = 0, 0, 0, 0, 0, 0, 0
		if f ~= nil then
			f.stats.peak, f.stats.dropped, f.stats.pulsed = f.used_n, 0, 0
		end
		return "reset"
	elseif string.sub(cmd, 1, 4) == "set " then
		-- set <NUMBER KEY> <value>: tune a look / budget number live (BLOCK / *_MAX: a new field)
		local words = string.split(cmd, " ")
		local key, val = words[2], tonumber(words[3])
		if type(key) ~= "string" or type(GrowthFx[key]) ~= "number" or val == nil then
			return "set <KEY> <number>"
		end
		GrowthFx[key] = val
		if string.find(key, "BLOCK", 1, true) or string.find(key, "_MAX", 1, true) then
			if f ~= nil and self._ok then
				f:clear()
				f:flush(self._write, math.huge, true)
			end
			self._field = nil
			self:_reset()
		elseif f ~= nil then
			f:palette_changed()
		end
		return key .. " = " .. tostring(val)
	elseif cmd == "pulse" then
		-- a pulse over the local player's land in view (screenshots of the pulse)
		local st = self._state
		if f == nil or st == nil or (st.local_owner or 0) <= 0 then
			return "no field"
		end
		self:_window()
		local n = f:pulse_area(f.wi0, f.wj0, f.wi1, f.wj1, nil, st.local_owner, FrameClock.now(), st.owner)
		return "pulsed " .. n
	end
	if f == nil then
		return "no field"
	end
	local p = self.perf
	local s = f.stats
	return string.format(
		"on=%s phone=%s block=%d img=%dx%d in %d (ok=%s) lit=%d peak=%d other=%d dropped=%d pieces=%d | draws=%d draw_ms=%.3f max=%.2f writes/draw=%.1f | ingests=%d ingest_ms=%.3f max=%.2f | pulses conquest=%d region=%d spike=%d blocks=%d | win=%d,%d..%d,%d",
		tostring(self.enabled),
		tostring(self.phone),
		f.S,
		f.bw,
		f.bh,
		#self._tiles,
		tostring(self._ok),
		f.used_n,
		s.peak,
		f.n_other,
		s.dropped,
		f.dlist_n,
		p.draws,
		p.draw_ms,
		p.draw_max,
		if p.draws > 0 then p.writes / p.draws else 0,
		p.ingests,
		p.ingest_ms,
		p.ingest_max,
		s.conquest,
		s.region,
		s.spike,
		s.pulsed,
		f.wi0,
		f.wj0,
		f.wi1,
		f.wj1
	)
end

return GrowthFx
