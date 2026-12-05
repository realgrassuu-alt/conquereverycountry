--!nonstrict
-- The war cards in play (this fork, round 5): RoPlague's strip of owned cards (plague-roworld
-- UI/Plague/MutationCards' MutationRow: a small glass panel bottom right, just above the HUD, one icon a
-- card in its rarity's colour; hover or tap: the card's name and line). For war cards a slot also says
-- what is left of it ("1:24" for a timed card, "Free" for a credit; a lasting card shows its icon alone),
-- and the first slot is the clock to the next card. Records: Data/WarCards, GameState.cards. UI/WarCards
-- is the window that deals them.
--
--   WarCardsRow.new(ctx)
--   .bar_top: (() -> number)?      UIRoot: where the command bar starts (logical y)
--   .avoid: (() -> { Rect })?      UIRoot: rects the strip keeps clear of (the feed, the public cards)
--   :mark_dirty()                  the records changed (GameState.cards_changed)
--   :clear()
--   :chips() -> { string }         (dev) what the strip shows, e.g. { "next 1:12", "rally 1:40", "drill" }
local UITheme = require("./UITheme")
local W = require("./Widgets")
local GlassPanel = require("./GlassPanel")
local UICtx = require("./UICtx")
local Defs = UITheme.core("Defs")
local WarCards = UICtx.data("WarCards")

local WarCardsRow = W.class(W.Control)

--- How often the times and the place are redrawn (seconds); the strip's gap above the bar and from the
--- right edge (RoPlague's 8 and 12).
WarCardsRow.TICK_S = 0.25
WarCardsRow.BAR_GAP = 8.0
WarCardsRow.EDGE = 12.0

local T = UITheme
local IS_ROBLOX = UICtx.IS_ROBLOX

local function rarity_color(r: string): Color3
	local def = WarCards.RARITY[r] or WarCards.RARITY.common
	local c = def.color
	return Color3.fromRGB(c[1], c[2], c[3])
end

local function clock_text(s: number): string
	s = math.max(0, math.ceil(s))
	if s >= 60 then
		return string.format("%d:%02d", s // 60, s % 60)
	end
	return string.format("%d s", s)
end

--- RoPlague's touch sizes (42 px icons, 15 px tip): its phones drew logical px at about 0.68 of a
--- point, ours draw them 1:1 (UITheme.ui_scale), so a phone here takes the desktop sizes; a tablet
--- (touch, not compact) keeps the big ones.
local function big(ctx: any): boolean
	return ctx.touch == true and not ctx.compact
end

local function make_button(parent: any): any
	return UICtx.make("TextButton", {
		Name = "Press",
		Text = "",
		BackgroundTransparency = 1,
		BorderSizePixel = 0,
		AutoButtonColor = false,
		Size = UDim2.fromScale(1, 1),
		ZIndex = 30,
	}, parent)
end

local function on(node: any, b: any, signal: string, fn: () -> ())
	if IS_ROBLOX and b ~= nil then
		node:_connect(b[signal]:Connect(fn))
	end
end

function WarCardsRow.new(c: any)
	local self = setmetatable({}, WarCardsRow.__mt)
	W.Control._init(self)
	self.ctx = c
	self.name = "WarCardsRow"
	self.bar_top = nil :: (() -> number)?
	self.avoid = nil :: (() -> { any })?
	self._dirty = true
	self._t = 0.0
	--- the slots' keys in order ("next" first), for the rebuild check; the slots: { key, entry, caption }
	self._keys = ""
	self._slots = {} :: { any }
	self._sig = ""
	self._tip_left = 0.0
	self._tip_for = nil :: any
	self:set_mouse_filter(W.MOUSE_IGNORE)
	self:set_anchors_and_offsets_preset(W.PRESET_FULL_RECT)
	local panel = GlassPanel.new(8.0, 5.0, T.R_MD, true, 14)
	panel.name = "CardsInPlay"
	panel:set_visible(false)
	self.panel = panel
	self:add_child(panel)
	local v = T.vbox(3)
	panel:add_child(v)
	self._tip = T.label("", if big(c) then 15 else 12, 700, T.TEXT)
	-- (wraps in a set width: on one line a long card's text ran off the right of the screen)
	self._tip:set_autowrap(true)
	self._tip:set_min_size(Vector2.new(if big(c) then 280 else 220, 0))
	self._tip:set_visible(false)
	v:add_child(self._tip)
	self._icons = T.hbox(4)
	self._icons.size_flags_horizontal = W.SHRINK_END
	v:add_child(self._icons)
	self:set_process(true)
	return self
end

function WarCardsRow.mark_dirty(self)
	self._dirty = true
end

function WarCardsRow.clear(self)
	self._sig = ""
	self._keys = ""
	for _, n in table.clone(self._icons:get_children()) do
		n:queue_free()
	end
	table.clear(self._slots)
	self._tip:set_visible(false)
	self._tip_left = 0.0
	self.panel:set_visible(false)
	self._dirty = true
end

--- My record, the match's tick and when play began; nil when there are no cards to show.
function WarCardsRow._mine(self): (any, number, number)
	local ctx = self.ctx
	local st = ctx.state
	local me = ctx:me()
	if st == nil or me == 0 or not st.cards_on or not ctx:in_match() or not ctx:alive_player() then
		return nil, 0, -1
	end
	if st.phase ~= Defs.PHASE_PLAYING then
		return nil, 0, -1
	end
	return st.cards[me] or WarCards.new_rec(), st.tick, st.playing_since or -1
end

--- What slot `w` says on hover / tap.
function WarCardsRow._tip_text(self, w: any): string
	local _, tick, since = self:_mine()
	if w.key == nil then
		local nxt = if since >= 0 then WarCards.next_moment_tick(since, tick) else -1
		return "Next war card in " .. clock_text((nxt - tick) / WarCards.TICK_RATE) .. ". Keep one of three."
	end
	local card = WarCards.get(w.key)
	if card == nil then
		return w.key
	end
	local e = w.entry
	local tail
	if e ~= nil and e.ends > 0 then
		tail = clock_text((e.ends - tick) / WarCards.TICK_RATE) .. " left."
	elseif card.free ~= nil then
		tail = "Until used."
	else
		tail = "Rest of the match."
	end
	return ("%s: %s %s"):format(card.name, card.line, tail)
end

function WarCardsRow._say(self, w: any, seconds: number)
	self._tip:set_text(self:_tip_text(w))
	self._tip:set_visible(true)
	self._tip_left = seconds
	self._tip_for = w
	self:_place()
end

--- The slots the record asks for: { key?, entry?, text }. First the clock to the next card, then timed
--- cards (the soonest to end first), then the free ones, then the lasting ones.
function WarCardsRow._wanted(self, rec: any, tick: number, since: number): { any }
	local out = {}
	local nxt = if since >= 0 then WarCards.next_moment_tick(since, tick) else -1
	if nxt > 0 then
		table.insert(out, { key = nil, text = clock_text((nxt - tick) / WarCards.TICK_RATE) })
	end
	local timed, free, lasting = {}, {}, {}
	for _, e in rec.active do
		local card = WarCards.get(e.key)
		if card == nil then
			continue
		end
		if e.ends > 0 then
			if e.ends > tick then
				table.insert(timed, { key = e.key, entry = e, text = clock_text((e.ends - tick) / WarCards.TICK_RATE) })
			end
		elseif e.left ~= nil then
			table.insert(free, { key = e.key, entry = e, text = "Free" })
		else
			table.insert(lasting, { key = e.key, entry = e, text = "" })
		end
	end
	table.sort(timed, function(a, b)
		return a.entry.ends < b.entry.ends
	end)
	for _, list in { timed, free, lasting } do
		for _, w in list do
			table.insert(out, w)
		end
	end
	return out
end

function WarCardsRow._process(self, dt: number)
	if self._tip_left > 0.0 then
		self._tip_left -= dt
		if self._tip_left <= 0.0 then
			self._tip:set_visible(false)
			self._tip_for = nil
			self:_place()
		end
	end
	self._t -= dt
	if self._t > 0 and not self._dirty then
		return
	end
	self._t = WarCardsRow.TICK_S
	self._dirty = false
	self:_refresh()
end

--- One slot: the card's icon in its rarity's colour (the next-card clock: amber), and under it what is
--- left of it.
function WarCardsRow._make_slot(self, w: any): any
	local ctx = self.ctx
	local px = if big(ctx) then 42 else 32
	local col, icon = T.AMBER, "clock"
	if w.key ~= nil then
		local card = WarCards.get(w.key)
		col = rarity_color(card.rarity)
		icon = if T.icon(card.icon) ~= nil then card.icon else "star"
	end
	local slot = T.vbox(1)
	slot:set_mouse_filter(W.MOUSE_STOP)
	local box = W.Control.new()
	box:set_min_size(Vector2.new(px, px))
	box:set_mouse_filter(W.MOUSE_IGNORE)
	local ic = T.icon_rect(icon, px - 6, col)
	ic:set_anchors_and_offsets_preset(W.PRESET_FULL_RECT)
	box:add_child(ic)
	slot:add_child(box)
	local cap = T.label("", if big(ctx) then 13 else 11, 800, if w.key == nil then T.AMBER else T.TEXT)
	cap:set_alignment(W.ALIGN_CENTER)
	-- (lead, perf: a fixed width, so a ticking clock ("1:09" -> "1:08") never changes the panel's size and
	-- forces a whole-tree layout every second)
	cap:set_min_size(Vector2.new(px + 8, 0))
	cap:set_visible(false)
	slot:add_child(cap)
	local s = { key = w.key, entry = w.entry, text = "", caption = cap, node = slot }
	local b = make_button(slot.gui)
	on(slot, b, "MouseEnter", function()
		self:_say(s, 3.0)
	end)
	on(slot, b, "MouseLeave", function()
		self._tip_left = math.min(self._tip_left, 0.4)
	end)
	on(slot, b, "Activated", function()
		self:_say(s, 3.5)
	end)
	self._icons:add_child(slot)
	return s
end

function WarCardsRow._refresh(self)
	local rec, tick, since = self:_mine()
	if rec == nil then
		if self.panel.visible then
			self.panel:set_visible(false)
		end
		return
	end
	local wanted = self:_wanted(rec, tick, since)
	-- (rebuilt only when the cards changed; the times are set in place)
	local keys = {}
	for _, w in wanted do
		table.insert(keys, w.key or "next")
	end
	local ks = table.concat(keys, ",") .. (if big(self.ctx) then "/t" else "")
	local rebuilt = ks ~= self._keys
	if rebuilt then
		self._keys = ks
		for _, n in table.clone(self._icons:get_children()) do
			n:queue_free()
		end
		table.clear(self._slots)
		for _, w in wanted do
			table.insert(self._slots, self:_make_slot(w))
		end
		T.style_label(self._tip, if big(self.ctx) then 15 else 12, 700, T.TEXT)
		self._tip:set_min_size(Vector2.new(if big(self.ctx) then 280 else 220, 0))
		self._tip:set_visible(false)
		self._tip_left = 0.0
	end
	local sig = {}
	for i, s in self._slots do
		local w = wanted[i]
		s.entry = w.entry
		if s.text ~= w.text then
			s.text = w.text
			s.caption:set_text(w.text)
			s.caption:set_visible(w.text ~= "")
		end
		table.insert(sig, if w.text ~= "" then (w.key or "next") .. " " .. w.text else w.key)
	end
	self._sig = table.concat(sig, "|")
	local show = #wanted > 0
	local shown_changed = show ~= self.panel.visible
	self.panel:set_visible(show)
	-- (lead, perf: placing reads the panel's size, which can force a layout; 4 times a second was too many.
	-- Now: when the cards or visibility change, else once a second for the rects it keeps clear of)
	local now = os.clock()
	if rebuilt or shown_changed or now - (self._placed_at or 0) >= 1.0 then
		self._placed_at = now
		self:_place()
	end
end

--- Bottom right, just above the HUD (RoPlague's place), and clear of the rects in `avoid`.
function WarCardsRow._place(self)
	local ctx = self.ctx
	local panel = self.panel
	if not panel.visible then
		return
	end
	panel.anchor_left = 0.0
	panel.anchor_right = 0.0
	panel.anchor_top = 0.0
	panel.anchor_bottom = 0.0
	panel:reset_size()
	local sz = panel:get_combined_minimum_size()
	local vp = ctx.vp
	local ins = ctx.insets
	local bottom = if self.bar_top ~= nil then self.bar_top() else vp.Y - ins.w
	local x = vp.X - ins.z - WarCardsRow.EDGE - sz.X
	local y = bottom - WarCardsRow.BAR_GAP - sz.Y
	local rects = if self.avoid ~= nil then self.avoid() else {}
	for _ = 1, 3 do
		local moved = false
		for _, r in rects do
			if r ~= nil and r.Width > 0 and r.Height > 0 and x < r.Max.X + 8 and x + sz.X > r.Min.X - 8 and y < r.Max.Y + 6 and y + sz.Y > r.Min.Y - 6 then
				y = r.Min.Y - 6 - sz.Y
				moved = true
			end
		end
		if not moved then
			break
		end
	end
	UICtx.move_node(panel, Vector2.new(math.floor(x), math.floor(y)))
	panel:reset_size()
end

function WarCardsRow.chips(self): { string }
	return string.split(self._sig, "|")
end

return WarCardsRow
