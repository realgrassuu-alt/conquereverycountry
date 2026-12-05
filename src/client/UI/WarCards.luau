--!nonstrict
-- War cards' window (this fork, round 5; the owner: "every like 2 minutes you get to choose a card that
-- gives you buffs like back then in roplague", then "make the ui for card selection only 10s and make it
-- look like the ui from old roplague like js copy roplague ui"). A port of RoPlague's mutation card window
-- (plague-roworld UI/Plague/MutationCards: same layout, sizes, timings, colours and rarity names); only
-- the data and the texts are the war cards'. The rules, the pool and the records are Data/WarCards; the
-- Sim deals (Core/SimCards) and the mirror keeps every owner's record (GameState.cards). This window
-- shows the local player's standing offer and sends the pick (intent { type = "card", uid = moment,
-- kind = key }); the Sim takes only a card it dealt.
--   * The window: full-screen dim, title, three (four with Extra Card) big cards popping in one by one,
--     a shrinking time bar; a pick flies up and the window goes.
--   * Solo / campaign: the dim takes every press and the match waits while it is up (`modal`: UIRoot
--     pauses the match and the map's input). After SOLO_AUTO_S (10 s) it takes the rarest card itself.
--   * Public match: the same cards, but the map stays live and playable: no press-taking dim (a light
--     veil you can play through), the cards sit low, above the command bar. The Sim's clock (PICK_TICKS,
--     10 s) takes the rarest when time runs out; that card flies up the same way.
-- Keys 1-4 pick on a keyboard. UI/WarCardsRow is the strip of cards in play above the HUD.
--
--   WarCardsUI.new(ctx)
--   .is_open / .modal               the window is up / it is the solo one (the match waits)
--   .changed (Signal)               is_open or modal changed (UIRoot: pause and input gate)
--   .blocked: (() -> boolean)?      UIRoot: something else holds the screen (a window, a story card,
--                                   the tutorial): the offer waits until it is gone
--   .bar_top: (() -> number)?       UIRoot: where the command bar starts (logical y)
--   .notice: ((string) -> ())?      UIRoot: a line in the notices ("Picked for you: Rally")
--   :pick(i) -> bool                take card i of the offer (dev, keys, presses)
--   :panel_rect() -> Rect?          the public cards' rect (WarCardsRow stays clear of it)
--   :clear()                        a match ended or a new one began
--   :status() -> string             (dev)
--   :apply_layout()
local UITheme = require("./UITheme")
local W = require("./Widgets")
local GlassPanel = require("./GlassPanel")
local UICtx = require("./UICtx")
local FillBar = require("./FillBar")
local Signal = UITheme.core("Signal")
local Defs = UITheme.core("Defs")
local WarCards = UICtx.data("WarCards")

local WarCardsUI = W.class(W.Control)

--- A card's width (logical px), and its icon (RoPlague's MutationCards numbers).
WarCardsUI.CARD_W = 230
WarCardsUI.CARD_W_TOUCH = 280
WarCardsUI.ICON = 76
WarCardsUI.ICON_TOUCH = 96
--- Seconds between two cards popping in; a pick's flight.
WarCardsUI.STAGGER = 0.13
WarCardsUI.FLY_S = 0.42
--- The card's corner radius (RoPlague's R_LG).
WarCardsUI.RADIUS = 14
--- The solo dim, and the public veil (it takes no press: the map stays playable through it).
WarCardsUI.DIM = { 0.01, 0.015, 0.05, 0.72 }
WarCardsUI.VEIL_A = 0.3
--- Public: the cards' gap above the command bar, and the share of the screen above the bar they may
--- take (more on a phone: its screen is small).
WarCardsUI.BAR_GAP = 10.0
WarCardsUI.PUBLIC_H = 0.62
WarCardsUI.PUBLIC_H_TOUCH = 0.8
--- No press counts this soon after the window opened (seconds, touch only): a tap meant for the map
--- does not pick.
WarCardsUI.QUIET_S = 0.45

local T = UITheme
local IS_ROBLOX = UICtx.IS_ROBLOX

local function rarity_color(r: string): Color3
	local def = WarCards.RARITY[r] or WarCards.RARITY.common
	local c = def.color
	return Color3.fromRGB(c[1], c[2], c[3])
end
WarCardsUI.rarity_color = rarity_color

--- A raw full-size button over a kit node (RoPlague's: hover, press and click on a card panel).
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

--- Connects a raw button's signal to its kit node (the node's teardown drops it). Roblox only.
local function on(node: any, b: any, signal: string, fn: () -> ())
	if IS_ROBLOX and b ~= nil then
		node:_connect(b[signal]:Connect(fn))
	end
end

--- Fits a kit node into `w` x `h` logical px: drawn smaller (its scale, about its centre) when its
--- laid-out size is bigger (RoPlague's PUI.fit). Returns the scale.
local function fit(node: any, w: number, h: number): number
	local sz = node:get_combined_minimum_size()
	local s = math.min(1, math.max(w, 1) / math.max(sz.X, 1), math.max(h, 1) / math.max(sz.Y, 1))
	s = math.max(0.4, s)
	if s > 0.995 then
		s = 1
	end
	node:set_scale(s)
	return s
end

function WarCardsUI.new(c: any)
	local self = setmetatable({}, WarCardsUI.__mt)
	W.Control._init(self)
	self.ctx = c
	self.name = "WarCards"
	self.is_open = false
	self.modal = false
	self.changed = Signal.new()
	self.blocked = nil :: (() -> boolean)?
	self.bar_top = nil :: (() -> number)?
	self.notice = nil :: ((string) -> ())?
	-- (lead, 2026-12-04: load every card's icon now; in Studio a card's icon drew blank on its first offer
	-- while the image was still loading)
	task.spawn(pcall, function()
		if typeof(game) ~= "Instance" then
			return -- (Lune tests)
		end
		local seen, decals = {}, {}
		for _, def in WarCards.LIST do
			local id = T.icon(def.icon)
			if id ~= nil and not seen[id] then
				seen[id] = true
				local d = Instance.new("Decal")
				d.Texture = id
				table.insert(decals, d)
			end
		end
		game:GetService("ContentProvider"):PreloadAsync(decals)
	end)
	--- the offer on screen: { moment, keys, deadline }
	self._offer = nil :: any
	--- the moment a pick was sent for (its offer is done here, whatever the mirror still says)
	self._sent = -1
	--- the last pick the mirror reported for me (a notice when it was taken for me)
	self._last_seen = nil :: any
	self._cards = {} :: { any }
	self._left = 0.0
	self._picking = false
	self._open_t = 0.0
	self._tick_seen = -1
	self._tick_t = 0.0
	self._rect = nil :: any
	self:set_anchors_and_offsets_preset(W.PRESET_FULL_RECT)
	self:set_mouse_filter(W.MOUSE_IGNORE)
	self:set_visible(false)
	local d = WarCardsUI.DIM
	-- solo: the dim takes every press (a W.Shade: a Frame lets a press through to a button under it)
	self._dim = W.Shade.new(T.rgba(d[1], d[2], d[3], d[4]))
	self._dim.name = "CardsDim"
	self._dim:set_anchors_and_offsets_preset(W.PRESET_FULL_RECT)
	self._dim:set_mouse_filter(W.MOUSE_STOP)
	self._dim.gui_input:Connect(function() end)
	self:add_child(self._dim)
	-- public: a veil only (no press)
	self._veil = W.ColorRect.new(T.rgba(d[1], d[2], d[3], WarCardsUI.VEIL_A))
	self._veil.name = "CardsVeil"
	self._veil:set_anchors_and_offsets_preset(W.PRESET_FULL_RECT)
	self._veil:set_mouse_filter(W.MOUSE_IGNORE)
	self:add_child(self._veil)
	local box = T.vbox(10)
	box.name = "CardsBox"
	box:set_mouse_filter(W.MOUSE_IGNORE)
	self._box = box
	self:add_child(box)
	self._title = T.label("WAR CARD!", if c.touch then 38 else 30, 800, T.AMBER, 3)
	self._title:set_alignment(W.ALIGN_CENTER)
	box:add_child(self._title)
	self._sub = T.label("Pick one card", if c.touch then 19 else 15, 600, T.TEXT_2)
	self._sub:set_alignment(W.ALIGN_CENTER)
	box:add_child(self._sub)
	self._hand = T.hbox(14)
	self._hand:set_mouse_filter(W.MOUSE_IGNORE)
	box:add_child(self._hand)
	self._timer = FillBar.new(6.0, T.AMBER)
	self._timer:set_min_size(Vector2.new(120, 6))
	box:add_child(self._timer)

	-- keys 1-4 pick
	if IS_ROBLOX then
		local UIS = game:GetService("UserInputService")
		self:_connect(UIS.InputBegan:Connect(function(io: InputObject, _gp: boolean)
			if not self.is_open or self._picking or self._offer == nil then
				return
			end
			local k = io.KeyCode
			local n = if k == Enum.KeyCode.One or k == Enum.KeyCode.KeypadOne then 1
				elseif k == Enum.KeyCode.Two or k == Enum.KeyCode.KeypadTwo then 2
				elseif k == Enum.KeyCode.Three or k == Enum.KeyCode.KeypadThree then 3
				elseif k == Enum.KeyCode.Four or k == Enum.KeyCode.KeypadFour then 4
				else 0
			if n == 0 or UIS:GetFocusedTextBox() ~= nil or self.ctx:pause_menu_open() then
				return
			end
			self:pick(n)
		end))
	end
	self:set_process(true)
	return self
end

-- ---------------------------------------------------------------------------------------------
-- A card (RoPlague's: a glass panel tinted by its rarity, the rarity's name, a big icon, the name, the
-- line, RISKY under a risky one; here also how long it lasts)
-- ---------------------------------------------------------------------------------------------

function WarCardsUI._card(self, key: string, i: number): any
	local ctx = self.ctx
	local touch = ctx.touch == true
	local def = WarCards.get(key)
	local col = rarity_color(def.rarity)
	local w = if touch then WarCardsUI.CARD_W_TOUCH else WarCardsUI.CARD_W
	local panel = GlassPanel.new(16.0, 16.0, WarCardsUI.RADIUS, true, 24)
	panel.name = "Card" .. i
	panel:set_tint(T.rgba(0.045 + col.R * 0.1, 0.065 + col.G * 0.1, 0.13 + col.B * 0.1, 0.97))
	panel:set_border(col)
	panel:set_min_size(Vector2.new(w, 0))
	local v = T.vbox(6)
	panel:add_child(v)
	local rarity = T.label(string.upper(WarCards.RARITY[def.rarity].name), if touch then 14 else 11, 800, col, 1.5)
	rarity:set_alignment(W.ALIGN_CENTER)
	v:add_child(rarity)
	local icon_name = if T.icon(def.icon) ~= nil then def.icon else "star"
	local icon = T.icon_rect(icon_name, if touch then WarCardsUI.ICON_TOUCH else WarCardsUI.ICON, col)
	icon.size_flags_horizontal = W.SHRINK_CENTER
	v:add_child(icon)
	local name = T.label(def.name, if touch then 26 else 21, 800, T.TEXT)
	name:set_alignment(W.ALIGN_CENTER)
	name:set_autowrap(true)
	name:set_min_size(Vector2.new(w - 32, 0))
	v:add_child(name)
	local line = T.label(def.line, if touch then 18 else 14, 600, if def.risk then T.AMBER_HI else T.TEXT_2)
	line:set_autowrap(true)
	line:set_alignment(W.ALIGN_CENTER)
	line:set_min_size(Vector2.new(w - 32, 0))
	v:add_child(line)
	local span = T.label(string.upper(WarCards.span_text(def)), if touch then 13 else 10, 800, T.TEXT_3, 1.5)
	span:set_alignment(W.ALIGN_CENTER)
	v:add_child(span)
	if def.risk then
		local tag = T.label("RISKY", if touch then 14 else 11, 800, T.RED, 1.5)
		tag:set_alignment(W.ALIGN_CENTER)
		v:add_child(tag)
	end
	local b = make_button(panel.gui)
	local function to(scale: number, dur: number)
		if self._picking then
			return
		end
		if panel._hover_tw ~= nil then
			panel._hover_tw:kill()
		end
		local t = panel:create_tween()
		t:tween_property(panel, "scale", scale, dur):set_trans(W.TRANS_BACK):set_ease(W.EASE_OUT)
		panel._hover_tw = t
	end
	on(panel, b, "MouseEnter", function()
		to(1.06, 0.14)
		ctx:sfx("hover")
	end)
	on(panel, b, "MouseLeave", function()
		to(1.0, 0.14)
	end)
	on(panel, b, "MouseButton1Down", function()
		to(0.95, 0.06)
	end)
	on(panel, b, "Activated", function()
		self:pick(i)
	end)
	return panel
end

-- ---------------------------------------------------------------------------------------------
-- The offer
-- ---------------------------------------------------------------------------------------------

function WarCardsUI._solo(self): boolean
	return self.ctx:mode() == UICtx.MODE_SOLO
end

--- My card record in the mirror, or nil.
function WarCardsUI._rec(self): any
	local ctx = self.ctx
	local st = ctx.state
	local me = ctx:me()
	if st == nil or me == 0 or type(st.cards) ~= "table" then
		return nil
	end
	return st.cards[me]
end

--- My standing offer in the mirror, unless a pick was already sent for it.
function WarCardsUI._standing(self): any
	local ctx = self.ctx
	local st = ctx.state
	if st == nil or not ctx:in_match() or st.phase ~= Defs.PHASE_PLAYING or not ctx:alive_player() then
		return nil
	end
	local rec = self:_rec()
	local o = if rec ~= nil then rec.offer else nil
	if o == nil or o.moment == self._sent or #o.keys == 0 then
		return nil
	end
	return o
end

--- Opens on `o` ({ moment, keys, deadline }, my record's offer).
function WarCardsUI._open(self, o: any)
	local ctx = self.ctx
	local solo = self:_solo()
	self._offer = o
	self.is_open = true
	self.modal = solo
	self._picking = false
	self._left = WarCards.SOLO_AUTO_S
	self._open_t = os.clock()
	self._tick_seen = -1
	self._tick_t = 0.0
	-- (the device is known by now, not when the HUD was built)
	local touch = ctx.touch == true
	T.style_label(self._title, if touch then 38 else 30, 800, T.AMBER, 3)
	T.style_label(self._sub, if touch then 19 else 15, 600, T.TEXT_2)
	self._sub:set_text(if solo then "Pick one card" else "Pick one card. The war goes on.")
	self:set_mouse_filter(if solo then W.MOUSE_STOP else W.MOUSE_IGNORE)
	self:set_visible(true)
	self._box:set_modulate_a(1.0)
	self._dim:set_visible(solo)
	self._veil:set_visible(not solo)
	local back = if solo then self._dim else self._veil
	back:set_modulate_a(0.0)
	W.fade(back, 1.0, 0.2)
	for _, n in table.clone(self._hand:get_children()) do
		n:queue_free()
	end
	self._cards = {}
	for i, key in o.keys do
		if WarCards.get(key) ~= nil then
			local panel = self:_card(key, i)
			self._hand:add_child(panel)
			self._cards[i] = panel
		end
	end
	self._timer:set_instant(1.0)
	self:apply_layout()
	ctx:sfx("open")
	-- the cards pop in one by one
	UICtx.pop_in(self._title, 0.0, 0.9, 0.25, true)
	for i, panel in self._cards do
		local d = 0.08 + (i - 1) * WarCardsUI.STAGGER
		panel:set_scale(0.55)
		panel:set_modulate_a(0.0)
		local t = panel:create_tween():set_parallel(true)
		t:tween_property(panel, "scale", 1.0, 0.34):set_delay(d):set_trans(W.TRANS_BACK):set_ease(W.EASE_OUT)
		t:tween_property(panel, "modulate:a", 1.0, 0.14):set_delay(d)
		W.timer(d, function()
			if self.is_open and not self._picking and self._offer == o then
				ctx:sfx("tab", -4.0, 0.08)
			end
		end)
	end
	self.changed:Fire()
end

--- Takes card `i` of the offer on screen. False when there is none to take.
function WarCardsUI.pick(self, i: number): boolean
	local o = self._offer
	if not self.is_open or self._picking or o == nil or o.moment == self._sent or o.keys[i] == nil then
		return false
	end
	if self.ctx.touch and os.clock() - self._open_t < WarCardsUI.QUIET_S then
		return false
	end
	self:_pick(i, false, false)
	return true
end

--- Card `i` goes to the Sim at once (unless `sim_took`: the Sim already took it, time ran out in a
--- public match), then it flies up and the window goes.
function WarCardsUI._pick(self, i: number, auto: boolean, sim_took: boolean)
	local o = self._offer
	local key = if o ~= nil then o.keys[i] else nil
	if not self.is_open or self._picking or key == nil then
		return
	end
	self._picking = true
	local ctx = self.ctx
	local card = WarCards.get(key)
	if not sim_took then
		self._sent = o.moment
		ctx:send({ type = "card", uid = o.moment, kind = key })
		if auto and card ~= nil and self.notice ~= nil then
			self.notice("Time ran out. Picked for you: " .. card.name)
		end
	end
	local r = if card ~= nil then WarCards.RARITY[card.rarity].rank else 1
	ctx:sfx(if r >= 4 then "reveal_legendary" elseif r >= 3 then "reveal_epic" else "unlock", -1.0)
	for k, panel in self._cards do
		if panel._hover_tw ~= nil then
			panel._hover_tw:kill()
		end
		local t = panel:create_tween():set_parallel(true)
		if k == i then
			panel.gui.ZIndex = 5
			t:tween_property(panel, "scale", 1.14, 0.16):set_trans(W.TRANS_BACK):set_ease(W.EASE_OUT)
			t:tween_property(panel, "position:y", panel.position.Y - ctx.vp.Y, WarCardsUI.FLY_S)
				:set_delay(0.12)
				:set_trans(W.TRANS_CUBIC)
			t:tween_property(panel, "modulate:a", 0.0, WarCardsUI.FLY_S * 0.5):set_delay(0.12 + WarCardsUI.FLY_S * 0.5)
		else
			t:tween_property(panel, "scale", 0.8, 0.18):set_trans(W.TRANS_CUBIC):set_ease(W.EASE_OUT)
			t:tween_property(panel, "modulate:a", 0.0, 0.18)
		end
	end
	W.fade(self._title, 0.0, 0.2)
	W.fade(self._sub, 0.0, 0.2)
	W.fade(self._timer, 0.0, 0.2)
	W.timer(0.12 + WarCardsUI.FLY_S, function()
		if self._offer == o then
			self:_finish()
		end
	end)
end

--- The window goes (after a pick's flight, or at once: the offer went, a blocker came, the match ended).
function WarCardsUI._finish(self)
	if not self.is_open then
		return
	end
	self.is_open = false
	self.modal = false
	self._picking = false
	self._offer = nil
	self._rect = nil
	self._title:set_modulate_a(1.0)
	self._sub:set_modulate_a(1.0)
	self._timer:set_modulate_a(1.0)
	self:set_mouse_filter(W.MOUSE_IGNORE)
	self:set_visible(false)
	self.changed:Fire()
end

--- A pick the Sim made for me (public: time ran out): say which.
function WarCardsUI._watch_auto(self)
	local rec = self:_rec()
	local last = if rec ~= nil then rec.last else nil
	if last == nil or last == self._last_seen then
		return
	end
	self._last_seen = last
	if last.auto and last.moment ~= self._sent and self.notice ~= nil then
		local card = WarCards.get(last.key)
		if card ~= nil then
			self.notice("Time ran out. Picked for you: " .. card.name)
		end
	end
end

function WarCardsUI._process(self, dt: number)
	local ctx = self.ctx
	self:_watch_auto()
	if self.is_open then
		if self._picking then
			return
		end
		local o = self:_standing()
		local blocked = self.blocked ~= nil and self.blocked()
		if o ~= nil and o.moment == self._offer.moment and not (blocked and self.modal) then
			self:_tick_clock(dt)
			return
		end
		-- (the offer went: when the Sim took a card of it for me, that card flies up; else the window
		-- just goes. A blocker over the solo window, e.g. the game menu: the offer stands and the
		-- window opens again once the blocker is gone)
		local rec = self:_rec()
		local last = if rec ~= nil then rec.last else nil
		if o == nil and last ~= nil and last.moment == self._offer.moment then
			for i, key in self._offer.keys do
				if key == last.key then
					self._sent = last.moment
					self:_pick(i, true, true)
					return
				end
			end
		end
		self:_finish()
		return
	end
	local o = self:_standing()
	if o == nil or (self.blocked ~= nil and self.blocked()) then
		return
	end
	-- (the window opens on a running match only: the solo pause comes with it)
	if ctx.state ~= nil and ctx.state.phase == Defs.PHASE_PLAYING then
		self:_open(o)
	end
end

--- The time bar: solo, the window's own SOLO_AUTO_S (then it takes the rarest); public, the Sim's clock.
function WarCardsUI._tick_clock(self, dt: number)
	local o = self._offer
	local share
	if self.modal then
		self._left -= dt
		share = self._left / math.max(WarCards.SOLO_AUTO_S, 0.1)
		if self._left <= 0.0 then
			local key = WarCards.choose(o.keys, false)
			for i, k in o.keys do
				if k == key then
					self:_pick(i, true, false)
					return
				end
			end
			self:_pick(1, true, false)
			return
		end
	else
		local st = self.ctx.state
		local tick = if st ~= nil then st.tick else 0
		if tick ~= self._tick_seen then
			self._tick_seen = tick
			self._tick_t = 0.0
		else
			self._tick_t += dt
		end
		local total = WarCards.PICK_TICKS / WarCards.TICK_RATE
		local left = if o.deadline > 0
			then (o.deadline - tick) / WarCards.TICK_RATE - math.min(self._tick_t, 1.0 / WarCards.TICK_RATE)
			else total
		share = left / math.max(total, 0.1)
	end
	self._timer:set_instant(math.clamp(share, 0, 1))
end

-- ---------------------------------------------------------------------------------------------
-- Layout
-- ---------------------------------------------------------------------------------------------

function WarCardsUI.apply_layout(self)
	if not self.is_open then
		return
	end
	local ctx = self.ctx
	local area = ctx:clear_rect()
	local box = self._box
	box:reset_size()
	local sz = box:get_combined_minimum_size()
	local p
	local s
	if self.modal then
		-- (wider or taller than the screen: drawn smaller, about its centre)
		s = fit(box, area.Width - 16.0, area.Height - 8.0)
		p = area.Min + (Vector2.new(area.Width, area.Height) - sz) * 0.5
	else
		-- public: low on the screen, just above the command bar, the map above it free
		local bar = if self.bar_top ~= nil then self.bar_top() else area.Max.Y
		bar = math.min(bar, area.Max.Y)
		local frac = if ctx.touch then WarCardsUI.PUBLIC_H_TOUCH else WarCardsUI.PUBLIC_H
		local room = math.max(80.0, (bar - area.Min.Y - WarCardsUI.BAR_GAP) * frac)
		s = fit(box, area.Width - 16.0, room)
		local cy = bar - WarCardsUI.BAR_GAP - sz.Y * s * 0.5
		p = Vector2.new(area.Min.X + (area.Width - sz.X) * 0.5, cy - sz.Y * 0.5)
	end
	local rp = Vector2.new(math.floor(p.X + 0.5), math.floor(p.Y + 0.5))
	box:set_offsets(rp.X, rp.Y, rp.X, rp.Y)
	box:reset_size()
	-- (the drawn rect: the box scales about its centre)
	local cx, cy = rp.X + sz.X * 0.5, rp.Y + sz.Y * 0.5
	self._rect = Rect.new(cx - sz.X * s * 0.5, cy - sz.Y * s * 0.5, cx + sz.X * s * 0.5, cy + sz.Y * s * 0.5)
end

--- The public cards' rect on screen, or nil: the cards row stays clear of it.
function WarCardsUI.panel_rect(self): any
	if not self.is_open or self.modal then
		return nil
	end
	return self._rect
end

function WarCardsUI.clear(self)
	self._sent = -1
	self._last_seen = nil
	if self.is_open then
		self:_finish()
	end
end

function WarCardsUI.status(self): string
	local o = self._offer
	return string.format(
		"open=%s modal=%s picking=%s offer=%s sent=%d left=%.1f",
		tostring(self.is_open),
		tostring(self.modal),
		tostring(self._picking),
		if o ~= nil then string.format("m%d[%s] dl%d", o.moment, table.concat(o.keys, ","), o.deadline) else "-",
		self._sent,
		self._left
	)
end

return WarCardsUI
