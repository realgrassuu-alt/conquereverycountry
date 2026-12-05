--!nonstrict
-- The Daily window (this fork, 2026-12-04; Data/Daily): the reason to come back tomorrow. Opened by the
-- home hub's Daily tile (its red count = presses waiting). Closes only by its X (W.Shade scrim; the
-- owner: "the only way to close out is the exit button").
--   head        Daily, when the next challenges come ("New in 5h 12m"), X
--   streak      the 7 days of the login strip (Stars each, day 7 the big one): days claimed ticked, today's
--               lit, then Claim (one press a day; a missed day starts again at day 1)
--   challenges  today's three (one easy, one medium, one hard): icon, text, a bar "1 / 3", the Stars,
--               Claim once complete, a tick once paid
-- The server decides and pays (server/Progress via DailyStore); a press waits for its answer.
-- Built from kit widgets only (labels, boxes, FillBar, buttons): nothing uploaded.
-- API: DailyWindow.new(ctx), open(), close(), is_open, apply_layout(); Signal closed.

local UITheme = require("./UITheme")
local W = require("./Widgets")
local GlassPanel = require("./GlassPanel")
local FillBar = require("./FillBar")
local UICtx = require("./UICtx")
local DailyStore = require("./DailyStore")
local Signal = UITheme.core("Signal")
local Daily = UICtx.data("Daily")

local DailyWindow = W.class(W.Control)

--- The challenge rows' colour by tier (easy, medium, hard).
DailyWindow.TIER_COLOR = { UITheme.GREEN, UITheme.AMBER, UITheme.ORANGE }

--- "5h 12m" / "12m" / "40s".
local function span(s: number): string
	local t = math.max(0, math.floor(s))
	local h = math.floor(t / 3600)
	local m = math.floor((t % 3600) / 60)
	if h > 0 then
		return string.format("%dh %dm", h, m)
	elseif m > 0 then
		return string.format("%dm", m)
	end
	return string.format("%ds", t % 60)
end
DailyWindow.span = span

--- A panel styled flat: `bg`, a `border` of `bw` px, radius `r`, inner margins (`mh`, `mv`).
local function box(bg: any, border: any, bw: number, r: number, mh: number, mv: number): any
	local p = W.Panel.new()
	p:set_mouse_filter(W.MOUSE_IGNORE)
	p:add_theme_stylebox_override("panel", UITheme.flat(bg, r, border, bw, mh, mv))
	return p
end

local function restyle(p: any, bg: any, border: any, bw: number, r: number, mh: number, mv: number)
	p:add_theme_stylebox_override("panel", UITheme.flat(bg, r, border, bw, mh, mv))
end

function DailyWindow.new(c: any)
	local self = setmetatable({}, DailyWindow.__mt)
	W.Control._init(self)
	self.ctx = c
	self.closed = Signal.new()
	self.is_open = false
	self._tick = 0.0
	self._compact = nil :: boolean?
	--- what the strip was last styled for (nil: style it); each row keeps its own (`key`)
	self._strip_key = nil :: string?
	local T = UITheme
	self:set_anchors_and_offsets_preset(W.PRESET_FULL_RECT)
	self:set_mouse_filter(W.MOUSE_STOP)
	self:set_visible(false)
	-- (a press outside the window does nothing: it closes by its X only; a Shade takes the press)
	self._dim = W.Shade.new(UITheme.rgba(0.01, 0.015, 0.05, 0.7))
	self._dim:set_anchors_and_offsets_preset(W.PRESET_FULL_RECT)
	self._dim.gui_input:Connect(function() end)
	self:add_child(self._dim)
	self._panel = GlassPanel.new(22.0, 18.0, 18, true, 34)
	self._panel:set_tint(T.c(T.WINDOW, 0.96))
	self:add_child(self._panel)
	local v = T.vbox(12)
	self._v = v
	self._panel:add_child(v)

	-- head: Daily, the next day's time, X
	local head = T.hbox(10)
	self._head = head
	self._head_icon = T.icon_rect("clock", 20.0, T.AMBER)
	self._head_icon.size_flags_vertical = W.SHRINK_CENTER
	head:add_child(self._head_icon)
	self._title = T.label("Daily", 20, 800, T.TEXT, 1)
	self._title.size_flags_vertical = W.SHRINK_CENTER
	self._title.size_flags_horizontal = W.EXPAND_FILL
	head:add_child(self._title)
	local when = T.vbox(0)
	when.size_flags_vertical = W.SHRINK_CENTER
	self._when_cap = T.caption("New challenges in", 10, T.TEXT_3)
	self._when_cap:set_alignment(W.ALIGN_RIGHT)
	when:add_child(self._when_cap)
	self._when = T.label("", 14, 800, T.TEXT)
	self._when:set_alignment(W.ALIGN_RIGHT)
	self._when.size_flags_horizontal = W.SHRINK_END
	when:add_child(self._when)
	head:add_child(when)
	local close = T.close_button(34.0)
	close.size_flags_vertical = W.SHRINK_CENTER
	close.pressed:Connect(function()
		self:close()
	end)
	self._close = close
	head:add_child(close)
	v:add_child(head)

	-- the login streak: a caption line, the 7 days, Claim
	local sh = T.hbox(8)
	self._streak_cap = T.caption("Login streak", 12, T.TEXT_2)
	self._streak_cap.size_flags_horizontal = W.EXPAND_FILL
	sh:add_child(self._streak_cap)
	self._streak_sub = T.label("", 12, 600, T.TEXT_3)
	sh:add_child(self._streak_sub)
	v:add_child(sh)
	local srow = T.hbox(10)
	self._srow = srow
	local strip = T.hbox(6)
	strip.size_flags_horizontal = W.EXPAND_FILL
	strip.size_flags_vertical = W.SHRINK_CENTER
	self._strip = strip
	self._cells = {}
	for k = 1, Daily.STREAK_DAYS do
		local cell = box(T.c(T.TEXT, 0.04), T.c(T.TEXT, 0.08), 1, 8, 6.0, 6.0)
		cell.size_flags_vertical = W.SHRINK_CENTER
		local cv = T.vbox(2)
		cv:set_alignment(W.ALIGN_CENTER)
		local day = T.label("Day " .. k, 10, 700, T.TEXT_2)
		day:set_alignment(W.ALIGN_CENTER)
		day.size_flags_horizontal = W.SHRINK_CENTER
		cv:add_child(day)
		local ah = T.hbox(3)
		ah.size_flags_horizontal = W.SHRINK_CENTER
		local ic = T.icon_rect(if k == Daily.STREAK_DAYS then "crown" else "star", 12.0, T.GOLD)
		ic.size_flags_vertical = W.SHRINK_CENTER
		ah:add_child(ic)
		local amt = T.label(UICtx.commas(Daily.STREAK[k]), 12, 800, T.GOLD)
		amt.size_flags_vertical = W.SHRINK_CENTER
		ah:add_child(amt)
		cv:add_child(ah)
		cell:add_child(cv)
		strip:add_child(cell)
		table.insert(self._cells, { panel = cell, day = day, icon = ic, amount = amt, big = k == Daily.STREAK_DAYS })
	end
	srow:add_child(strip)
	local sc = T.button("Claim", "PrimaryButton", nil, 48.0)
	sc.size_flags_vertical = W.SHRINK_CENTER
	sc:set_min_size(Vector2.new(112, 48))
	sc.pressed:Connect(function()
		if DailyStore.claim_streak(self.ctx.session) then
			self.ctx:sfx("confirm")
			self:_refresh()
		end
	end)
	self._streak_btn = sc
	srow:add_child(sc)
	v:add_child(srow)
	v:add_child(T.hdivider())

	-- today's challenges
	self._chal_cap = T.caption("Today's challenges", 12, T.TEXT_2)
	v:add_child(self._chal_cap)
	local rows = T.vbox(8)
	self._rows_box = rows
	self._rows = {}
	for slot = 1, Daily.SLOTS do
		table.insert(self._rows, self:_make_row(slot))
		rows:add_child(self._rows[slot].panel)
	end
	v:add_child(rows)
	self._foot = T.label("Every match counts: solo, public and story.", 11, 500, T.TEXT_3)
	v:add_child(self._foot)

	-- the server's answer (a claim paid, a match counted, a new day)
	self:_connect(DailyStore.changed:Connect(function()
		if self.is_open then
			self:_refresh()
		end
	end))
	self:_connect(DailyStore.paid:Connect(function(list)
		if not self.is_open then
			return
		end
		self.ctx:sfx("star_get", -2.0)
		for _, p in list do
			local node = if p.slot ~= nil and self._rows[p.slot] ~= nil
				then self._rows[p.slot].reward
				else self._streak_btn
			UICtx.pop_in(node, 0.0, 0.8, 0.3, true)
		end
	end))
	return self
end

--- One challenge row: icon disc, text over its bar, the count, the Stars, Claim / a tick.
function DailyWindow._make_row(self, slot: number): any
	local T = UITheme
	local p = box(T.c(T.TEXT, 0.04), T.c(T.TEXT, 0.08), 1, 10, 12.0, 8.0)
	p.size_flags_horizontal = W.EXPAND_FILL
	local h = T.hbox(12)
	p:add_child(h)
	local disc = box(T.c(T.AMBER, 0.16), T.c(T.AMBER, 0.5), 1, 999, 8.0, 8.0)
	disc.size_flags_vertical = W.SHRINK_CENTER
	local icon = T.icon_rect("check", 20.0, T.AMBER)
	disc:add_child(icon)
	h:add_child(disc)
	local mid = T.vbox(5)
	mid.size_flags_horizontal = W.EXPAND_FILL
	mid.size_flags_vertical = W.SHRINK_CENTER
	local top = T.hbox(8)
	local text = T.label("", 14, 700, T.TEXT)
	text.size_flags_horizontal = W.EXPAND_FILL
	text.text_overrun_behavior = W.OVERRUN_ELLIPSIS
	text.clip_text = true
	text:set_min_size(Vector2.new(80, 0))
	top:add_child(text)
	local count = T.label("", 12, 700, T.TEXT_2)
	count.size_flags_vertical = W.SHRINK_CENTER
	top:add_child(count)
	mid:add_child(top)
	local bar = FillBar.new(6.0, T.AMBER)
	bar.size_flags_horizontal = W.EXPAND_FILL
	mid:add_child(bar)
	h:add_child(mid)
	local reward = T.hbox(4)
	reward.size_flags_vertical = W.SHRINK_CENTER
	local star = T.icon_rect("star", 14.0, T.GOLD)
	star.size_flags_vertical = W.SHRINK_CENTER
	reward:add_child(star)
	local stars = T.label("", 14, 800, T.GOLD)
	stars.size_flags_vertical = W.SHRINK_CENTER
	reward:add_child(stars)
	h:add_child(reward)
	-- Claim, or a tick once paid (one or the other shows)
	local btn = T.button("Claim", "PrimaryButton", nil, 38.0)
	btn.size_flags_vertical = W.SHRINK_CENTER
	btn:set_min_size(Vector2.new(96, 38))
	btn.pressed:Connect(function()
		if DailyStore.claim(self.ctx.session, slot) then
			self.ctx:sfx("confirm")
			self:_refresh()
		end
	end)
	h:add_child(btn)
	local done = T.hbox(5)
	done.size_flags_vertical = W.SHRINK_CENTER
	done:set_min_size(Vector2.new(96, 38)) -- (the button's size: the row keeps its height once paid)
	done:set_alignment(W.ALIGN_CENTER)
	local tick = T.icon_rect("check", 16.0, T.GREEN)
	tick.size_flags_vertical = W.SHRINK_CENTER
	done:add_child(tick)
	local dl = T.label("Claimed", 13, 800, T.GREEN)
	dl.size_flags_vertical = W.SHRINK_CENTER
	done:add_child(dl)
	done:set_visible(false)
	h:add_child(done)
	return {
		slot = slot,
		panel = p,
		box = h,
		disc = disc,
		icon = icon,
		text = text,
		count = count,
		bar = bar,
		reward = reward,
		star = star,
		stars = stars,
		btn = btn,
		done = done,
		done_l = dl,
	}
end

-- ---------------------------------------------------------------------------------------------
-- What it shows
-- ---------------------------------------------------------------------------------------------

--- "1 / 3", "12% / 20%", "4 / 10 min".
local function count_text(d: any, n: number): string
	if d.unit == "%" then
		return string.format("%d%% / %d%%", n, d.goal)
	elseif d.unit ~= nil then
		return string.format("%d / %d %s", n, d.goal, d.unit)
	end
	return string.format("%d / %d", n, d.goal)
end
DailyWindow.count_text = count_text

function DailyWindow._refresh(self)
	local T = UITheme
	DailyStore.tick(self.ctx.session)
	local st = DailyStore.state()
	self._when:set_text(span(DailyStore.left()))
	if st == nil then
		-- (the record has not arrived: the rows wait)
		self._streak_sub:set_text("Loading...")
		self._streak_btn:set_disabled(true)
		for _, r in self._rows do
			r.panel:set_visible(false)
		end
		return
	end
	-- the streak
	local pos, claimed = st.streak.day, st.streak.claimed
	local pend_s = DailyStore.pending("streak")
	self._streak_sub:set_text(
		if claimed
			then string.format("Day %d done. Come back tomorrow!", pos)
			else string.format("Day %d of %d", pos, Daily.STREAK_DAYS)
	)
	self._streak_btn:set_text(if claimed then "Done" elseif pend_s then "..." else "Claim")
	self._streak_btn:set_disabled(claimed or pend_s)
	-- (styles are rebuilt only when what they show changed: a style is a new object each time)
	local skey = string.format("%d/%s", pos, tostring(claimed))
	if skey ~= self._strip_key then
		self._strip_key = skey
		for k, c in self._cells do
			local got = k < pos or (k == pos and claimed)
			local now = k == pos and not claimed
			if got then
				restyle(c.panel, T.c(T.GREEN, 0.14), T.c(T.GREEN, 0.55), 1, 8, 6.0, 6.0)
				c.day:set_color(T.GREEN)
				c.icon:set_icon("check")
				c.icon:set_color(T.GREEN)
				c.amount:set_color(T.TEXT_2)
			elseif now then
				restyle(c.panel, T.c(T.AMBER, 0.2), T.AMBER, 2, 8, 6.0, 6.0)
				c.day:set_color(T.TEXT)
				c.icon:set_icon(if c.big then "crown" else "star")
				c.icon:set_color(T.GOLD)
				c.amount:set_color(T.GOLD)
			else
				local edge = if c.big then T.c(T.GOLD, 0.45) else T.c(T.TEXT, 0.08)
				restyle(c.panel, T.c(T.TEXT, 0.04), edge, 1, 8, 6.0, 6.0)
				c.day:set_color(T.TEXT_3)
				c.icon:set_icon(if c.big then "crown" else "star")
				c.icon:set_color(T.c(T.GOLD, if c.big then 0.9 else 0.55))
				c.amount:set_color(T.c(T.GOLD, if c.big then 0.9 else 0.55))
			end
		end
	end
	-- the three challenges
	local mh, mv = self._row_mh or 12.0, self._row_mv or 8.0
	for _, row in DailyStore.rows() do
		local r = self._rows[row.slot]
		if r ~= nil then
			local d = row.def
			local pend = DailyStore.pending(row.slot)
			local key = string.format("%s/%d/%s/%s/%s/%d", d.id, row.n, tostring(row.claimed), tostring(pend), tostring(row.done), mh)
			r.panel:set_visible(true)
			if key ~= r.key then
				r.key = key
				local col = DailyWindow.TIER_COLOR[d.tier] or T.AMBER
				r.text:set_text(d.text)
				r.count:set_text(count_text(d, row.n))
				r.count:set_color(if row.done then T.GREEN else T.TEXT_2)
				r.icon:set_icon(d.icon)
				r.icon:set_color(if row.claimed then T.TEXT_3 else col)
				restyle(r.disc, T.c(col, if row.claimed then 0.06 else 0.16), T.c(col, if row.claimed then 0.2 else 0.5), 1, 999, 8.0, 8.0)
				r.bar.fill_color = if row.done then T.GREEN else col
				r.bar:set_target(if d.goal > 0 then row.n / d.goal else 0, not self._animate)
				r.stars:set_text(UICtx.commas(d.stars))
				r.stars:set_color(if row.claimed then T.TEXT_3 else T.GOLD)
				r.star:set_color(if row.claimed then T.TEXT_3 else T.GOLD)
				r.text:set_color(if row.claimed then T.TEXT_2 else T.TEXT)
				r.btn:set_visible(not row.claimed)
				r.done:set_visible(row.claimed)
				r.btn:set_text(if pend then "..." else "Claim")
				r.btn:set_disabled(not row.done or pend)
				if row.done and not row.claimed then
					restyle(r.panel, T.c(T.AMBER, 0.08), T.c(T.AMBER, 0.7), 1, 10, mh, mv)
				else
					restyle(r.panel, T.c(T.TEXT, if row.claimed then 0.02 else 0.04), T.c(T.TEXT, 0.08), 1, 10, mh, mv)
				end
			end
		end
	end
	self._animate = true
end

-- ---------------------------------------------------------------------------------------------
-- Open, close, layout
-- ---------------------------------------------------------------------------------------------

function DailyWindow.open(self)
	if self.is_open then
		return
	end
	self.is_open = true
	self._animate = false
	self:set_visible(true)
	self:apply_layout()
	self._panel:set_modulate_a(1.0)
	self._dim:set_modulate_a(0.0)
	W.fade(self._dim, 1.0, 0.2)
	UICtx.pop_in(self._panel, 0.0, 0.94, 0.3)
	self.ctx:sfx("open")
	self:set_process(true)
end

function DailyWindow.close(self)
	if not self.is_open then
		return
	end
	self.is_open = false
	self:set_process(false)
	self.ctx:sfx("close")
	local t = self:create_tween():set_parallel(true)
	t:tween_property(self._dim, "modulate:a", 0.0, 0.15)
	t:tween_property(self._panel, "modulate:a", 0.0, 0.15)
	t:chain():tween_callback(function()
		if not self.is_open then
			self:set_visible(false)
		end
	end)
	self.closed:Fire()
end

--- While open: the countdown, and a press's wait running out.
function DailyWindow._process(self, dt: number)
	if not self.is_open then
		return
	end
	self._tick += dt
	if self._tick >= 1.0 then
		self._tick = 0.0
		self:_refresh()
	end
end

function DailyWindow.apply_layout(self)
	if not self.is_open then
		return
	end
	local ctx = self.ctx
	local area = ctx:clear_rect()
	local compact = ctx.compact == true
	local pad_h, pad_v = if compact then 14 else 22, if compact then 10 else 18
	self._panel:set_padding(pad_h, pad_v, pad_h, pad_v)
	self._v:set_separation(if compact then 6 else 12)
	self._title:set_font_size(if compact then 16 else 20)
	self._head_icon:set_min_size(if compact then Vector2.new(16, 16) else Vector2.new(20, 20))
	self._when:set_font_size(if compact then 12 else 14)
	local side = if compact then 30 else 34
	self._close:set_min_size(Vector2.new(side, side))
	-- the streak's days: smaller on a phone, day 7 wider
	local cw, ch = if compact then 48 else 64, if compact then 40 else 54
	for _, c in self._cells do
		c.panel:set_min_size(Vector2.new(if c.big then cw + (if compact then 12 else 16) else cw, ch))
		c.day:set_font_size(if compact then 10 else 11)
		c.amount:set_font_size(if compact then 11 else 12)
		c.icon:set_min_size(if compact then Vector2.new(11, 11) else Vector2.new(12, 12))
	end
	self._strip:set_separation(if compact then 4 else 6)
	self._srow:set_separation(if compact then 8 else 12)
	self._streak_btn:set_min_size(Vector2.new(if compact then 88 else 112, ch))
	self._streak_btn:set_font_size(if compact then 14 else 16)
	self._rows_box:set_separation(if compact then 5 else 8)
	self._row_mh, self._row_mv = if compact then 10.0 else 12.0, if compact then 5.0 else 8.0
	for _, r in self._rows do
		r.text:set_font_size(if compact then 13 else 14)
		r.count:set_font_size(if compact then 11 else 12)
		r.stars:set_font_size(if compact then 13 else 14)
		r.icon:set_min_size(if compact then Vector2.new(16, 16) else Vector2.new(20, 20))
		r.box:set_separation(if compact then 8 else 12)
		r.btn:set_min_size(Vector2.new(if compact then 84 else 96, if compact then 34 else 38))
		r.btn:set_font_size(if compact then 13 else 15)
		r.done:set_min_size(Vector2.new(if compact then 84 else 96, if compact then 34 else 38))
	end
	-- (a phone: the foot line and the rows' caption give their room to the rows, so the window clears the
	-- screen's bottom edge on a short landscape phone)
	self._foot:set_visible(not compact)
	self._chal_cap:set_visible(not compact)
	-- as wide as the strip and its button need, at least WIDTH, never wider than the screen leaves
	local want = if compact then 470 else 600
	local w = math.min(want, area.Width - pad_h * 2 - 16)
	self._v:set_min_size(Vector2.new(w, 0))
	-- (everything is styled again for this size)
	self._strip_key = nil
	for _, r in self._rows do
		r.key = nil
	end
	self:_refresh()
	self:_center()
end

function DailyWindow._center(self)
	if not self.is_open then
		return
	end
	local area = self.ctx:clear_rect()
	local sz = self._panel:get_combined_minimum_size()
	local p = area.Min + (Vector2.new(area.Width, area.Height) - sz) * 0.5
	local y = math.max(p.Y, area.Min.Y + 4.0)
	local rp = Vector2.new(math.floor(p.X + 0.5), math.floor(y + 0.5))
	self._panel:set_offsets(rp.X, rp.Y, rp.X, rp.Y)
	self._panel:reset_size()
end

return DailyWindow
