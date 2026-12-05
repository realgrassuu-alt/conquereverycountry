--!nonstrict
-- The daily challenge card (this fork, 2026-12-04; Data/Daily): "Challenge done", the challenge and its
-- Stars, for a moment at the top of a match, the moment one of today's three is complete. One of the top
-- centre column's cards (UIRoot._stack_top puts it under the others: goal pill, tutorial, radio, passport
-- toast). It takes no press: the map under it stays playable. The Stars are claimed at home (the hub's
-- Daily tile), so the card says where.
--
-- Two ways it learns: a solo match is watched live (its Stars.Tracker, the same counting the server will
-- do at the match's end: Data/Daily.fact / after), so the card shows as the third nation falls; anything
-- else (a public match, a story mission, a new Passport stamp) when the server's record says so
-- (DailyStore.completed). Each challenge of a day shows once.
--
-- API: DailyToast.new(ctx), show(slot, def), clear(), apply_layout(y?); member card (the GlassPanel).

local UITheme = require("./UITheme")
local W = require("./Widgets")
local GlassPanel = require("./GlassPanel")
local UICtx = require("./UICtx")
local DailyStore = require("./DailyStore")
local Daily = UICtx.data("Daily")

local DailyToast = W.class(W.Control)

--- Seconds a card stays, and while others wait; the most that wait.
DailyToast.HOLD = 3.2
DailyToast.HOLD_BUSY = 1.8
DailyToast.MAX_WAITING = 3
--- Seconds between two looks at a solo match's live result.
DailyToast.WATCH_S = 1.0

function DailyToast.new(c: any)
	local self = setmetatable({}, DailyToast.__mt)
	W.Control._init(self)
	self.ctx = c
	self._waiting = {} :: { any }
	self._showing = false
	self._serial = 0
	--- "<day>:<slot>" -> true: shown already (kept across matches: a day's challenge shows once)
	self._told = {} :: { [string]: boolean }
	self._top = nil :: number?
	self._watch_t = 0.0
	self:set_mouse_filter(W.MOUSE_IGNORE)
	self:set_anchors_and_offsets_preset(W.PRESET_FULL_RECT)
	local T = UITheme
	local card = GlassPanel.new(14.0, 9.0, T.R_MD, true, 22)
	card:set_mouse_filter(W.MOUSE_IGNORE)
	card:set_tint(T.c(T.WINDOW, 0.94))
	card:set_border(T.c(T.AMBER, 0.6))
	card:set_accent(T.AMBER)
	self.card = card
	local row = T.hbox(12)
	self._row = row
	card:add_child(row)
	-- the challenge's icon in a disc
	local disc = W.Panel.new()
	disc:set_mouse_filter(W.MOUSE_IGNORE)
	disc.size_flags_vertical = W.SHRINK_CENTER
	disc:add_theme_stylebox_override("panel", T.flat(T.c(T.AMBER, 0.16), 999, T.c(T.AMBER, 0.6), 1, 8.0, 8.0))
	self._disc = disc
	self._icon = T.icon_rect("check", 22.0, T.AMBER)
	disc:add_child(self._icon)
	row:add_child(disc)
	local v = T.vbox(1)
	v.size_flags_vertical = W.SHRINK_CENTER
	self._cap = T.caption("Challenge done", 10, T.AMBER)
	v:add_child(self._cap)
	self._text = T.label("", 16, 800, T.TEXT)
	v:add_child(self._text)
	self._where = T.label("Claim it at home", 11, 600, T.TEXT_2)
	v:add_child(self._where)
	row:add_child(v)
	local div = T.vdivider(30.0)
	div.size_flags_vertical = W.SHRINK_CENTER
	row:add_child(div)
	-- the Stars it pays
	local r = T.hbox(5)
	r.size_flags_vertical = W.SHRINK_CENTER
	self._star = T.icon_rect("star", 16.0, T.GOLD)
	self._star.size_flags_vertical = W.SHRINK_CENTER
	r:add_child(self._star)
	self._stars = T.label("", 17, 800, T.GOLD)
	self._stars.size_flags_vertical = W.SHRINK_CENTER
	r:add_child(self._stars)
	row:add_child(r)
	self:add_child(card)
	card:set_visible(false)
	-- the server's record says one is complete (a public match, a mission, a stamp, or a solo match's
	-- end when the live watch missed it)
	self:_connect(DailyStore.completed:Connect(function(slots: { number })
		local st = DailyStore.state()
		if st == nil then
			return
		end
		local defs = Daily.pick(st.day)
		for _, i in slots do
			self:_tell(st.day, i, defs[i])
		end
	end))
	self:set_process(true)
	return self
end

--- Shows challenge `slot` of `day` once a day (a second call for it does nothing).
function DailyToast._tell(self, day: number, slot: number, d: any)
	local key = tostring(day) .. ":" .. tostring(slot)
	if d == nil or self._told[key] then
		return
	end
	self._told[key] = true
	self:show(slot, d)
end

--- Shows the card for challenge `d` (a Data/Daily def). Several wait their turn.
function DailyToast.show(self, _slot: number, d: any)
	if type(d) ~= "table" or #self._waiting >= DailyToast.MAX_WAITING then
		return
	end
	table.insert(self._waiting, d)
	if not self._showing then
		self:_show_next()
	end
end

function DailyToast._show_next(self)
	local card = self.card
	local d = table.remove(self._waiting, 1)
	self._serial += 1
	if d == nil then
		self._showing = false
		card:set_visible(false)
		self.ctx:restack_top()
		return
	end
	self._showing = true
	local serial = self._serial
	self._text:set_text(d.text)
	self._icon:set_icon(d.icon or "check")
	self._stars:set_text("+" .. UICtx.commas(d.stars or 0))
	card:set_visible(true)
	card:set_modulate_a(1.0)
	self:apply_layout()
	-- (one card of the top centre column: UIRoot._stack_top puts it under the others)
	self.ctx:restack_top()
	UICtx.pop_in(card, 0.0, 0.94, 0.3, true)
	self.ctx:sfx("unlock", -6.0)
	W.timer(if #self._waiting > 0 then DailyToast.HOLD_BUSY else DailyToast.HOLD, function()
		if serial ~= self._serial then
			return
		end
		local t = card:create_tween()
		t:tween_property(card, "modulate:a", 0.0, 0.22)
		t:tween_callback(function()
			if serial == self._serial then
				self:_show_next()
			end
		end)
	end)
end

--- Nothing shown, nothing waiting (a match ended, the title is back). What was shown stays told.
function DailyToast.clear(self)
	table.clear(self._waiting)
	self._serial += 1
	self._showing = false
	self.card:set_visible(false)
end

--- A solo match, once a second: what its result so far would count (Data/Daily, as the server will at
--- its end); a challenge it completes shows now.
function DailyToast._process(self, dt: number)
	self._watch_t += dt
	if self._watch_t < DailyToast.WATCH_S then
		return
	end
	self._watch_t = 0.0
	local ctx = self.ctx
	local st = DailyStore.state()
	local s = ctx.session
	if st == nil or s == nil or ctx:mode() ~= UICtx.MODE_SOLO or not ctx:in_match() then
		return
	end
	local tr, gs = s._tracker, s.state
	if tr == nil or gs == nil or (gs.local_owner or 0) == 0 then
		return
	end
	local ok, r = pcall(tr.result, tr, gs.local_owner, false)
	if not ok or type(r) ~= "table" or not r.spawned then
		return
	end
	local mode = "solo" .. tostring(math.clamp(math.floor(tonumber(s.difficulty) or 1), 0, 2))
	local f = Daily.fact(r, mode, nil, nil)
	-- (a place in the top 3 can still be lost while the match goes on: only once the result is final)
	local okf, final = pcall(tr.final, tr, gs.local_owner)
	for i, d in Daily.pick(st.day) do
		local have = st.n[i] or 0
		if have < d.goal and (d.kind ~= "top3" or (okf and final)) and Daily.after(d, have, f) >= d.goal then
			self:_tell(st.day, i, d)
		end
	end
end

--- Top centre, `y` logical px under the top edge (kept for later calls): UIRoot._stack_top's place.
function DailyToast.apply_layout(self, y: number?)
	if type(y) == "number" then
		self._top = y
	end
	local ctx = self.ctx
	local compact = ctx.compact == true
	local card = self.card
	self._text:set_font_size(if compact then 14 else 16)
	self._stars:set_font_size(if compact then 15 else 17)
	self._where:set_font_size(if compact then 10 else 11)
	self._row:set_separation(if compact then 9 else 12)
	self._icon:set_min_size(if compact then Vector2.new(18, 18) else Vector2.new(22, 22))
	local ins = ctx.insets
	local top = self._top or ((if ins ~= nil then ins.y else 0) + (if compact then 114.0 else 150.0))
	card.anchor_left, card.anchor_right = 0.5, 0.5
	card.anchor_top, card.anchor_bottom = 0.0, 0.0
	card.grow_horizontal = W.GROW_BOTH
	card.grow_vertical = W.GROW_END
	local dx, yy = ctx:place_top(card:get_combined_minimum_size().X, top)
	card.offset_left = dx
	card.offset_right = dx
	card.offset_top = yy
	card.offset_bottom = yy
	card:reset_size()
end

return DailyToast
