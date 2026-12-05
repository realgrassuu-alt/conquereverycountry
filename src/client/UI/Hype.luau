--!nonstrict
-- (this fork, round 4: the owner, "overal make more fun") The match's hype moments: the big moments of a
-- match no longer pass as one line in the feed. The rules (when, what it says, streaks, milestones, the
-- queue) are UI/HypeRules (pure, tests/hype.luau); this draws them, plays their sound and nudges the
-- camera. Client only: the simulation is never touched.
--
--   * One card at a time, a card of the top centre column (UIRoot._stack_top puts it under the goal
--     pill, the tutorial's card and the radio, over the passport toast and the notices). Nothing in it
--     takes a press: the map under it stays playable. It stays 1.5 to 2.8 s.
--   * Its badge SLAMS in (the conquered nation's flag, or a disc: "25%", a crown, the troops), and on
--     impact the card flashes, a ring bursts from the badge and a shine runs across.
--   * Conquered!: the player's nation ended a nation or a player (tribes do not count): its flag,
--     "Conquered! / Brazil", the "Success Stinger" sting, a small camera shake and a short glide of the
--     camera toward where it was (never while the player drags, aims or the spot is in the middle).
--     2 within 45 s: "Double conquest!", 3+: "Blitz!" with a "x3" chip, the sting a little higher each
--     step. A conquest while a conquest card is up slams into the same card. A new passport stamp
--     rides on the card ("New passport stamp 24 / 144"): UI/StampToast hands it over through its
--     `sink`, so one conquest is one moment, not two cards (when the card cannot show, the toast does).
--   * Land milestones (10 / 25 / 50%, not in a campaign mission), #1 on the leaderboard, Comeback!
--   * Danger: a nuke aimed at the player pulses the screen's edges red once (upstream's red alert banner
--     and its alarm stay as they are; this is the part a 7-year-old feels without reading).
--   * Waits while a window, a story card or a mission's result is open; everything goes when the match
--     ends, the player falls or the title comes back.
-- No per-frame work: tweens, timers, a one-second tick from UIRoot and the match's own signals.
--
-- API: Hype.new(ctx, ui); on_eliminated(id, killer) (GameState.owner_eliminated, before StampToast's);
-- take_stamp(id, code, count) -> boolean (StampToast's sink); on_nuke() (after UIAdvisor's nuke
-- handlers); tick() (once a second); apply_layout(y?); clear(); dev(words) -> string; status(); member
-- card (the GlassPanel of the column).

local UITheme = require("./UITheme")
local W = require("./Widgets")
local GlassPanel = require("./GlassPanel")
local UICtx = require("./UICtx")
local HypeRules = require("./HypeRules")
local Defs = UITheme.core("Defs")
local Rules = UITheme.core("Rules")
local Album = UICtx.data("Passport")
local Cosmetics = UICtx.data("Cosmetics")

local IS_ROBLOX = typeof(game) == "Instance"

local Hype = W.class(W.Control)

--- The badge's box (logical px; a phone's is SMALL of it), the slam (start scale, tilt, seconds).
Hype.BADGE = Vector2.new(66, 44)
Hype.SMALL = 0.78
Hype.SLAM_FROM = 2.4
Hype.SLAM_TILT = -0.2
Hype.SLAM_S = 0.18
--- The big line's size (desktop, phone).
Hype.LINE_FS = 24
Hype.LINE_FS_COMPACT = 18
--- The camera: a shake on a conquest; a glide of SHARE of the way toward the conquered spot, at most
--- MAX of the view's height, over S seconds, only when the spot is between NEAR and FAR view heights
--- away from the middle.
Hype.SHAKE = 0.3
Hype.NUDGE_SHARE = 0.25
Hype.NUDGE_MAX = 0.1
Hype.NUDGE_S = 0.55
Hype.NUDGE_NEAR = 0.15
Hype.NUDGE_FAR = 3.0
--- Seconds between two glides (a streak glides once, then only shakes: the view never wanders off).
Hype.NUDGE_AGAIN_S = 8.0
--- The danger glow: its depth (share of the height / width) and its beat.
Hype.EDGE_H = 0.13
Hype.EDGE_W = 0.08
--- The sounds (Assets/Audio names; all already in the game): a conquest (pitch up a streak's step),
--- a land milestone, #1, a comeback; their levels (dB).
Hype.SOUND = { conquer = "conquer", land = "unlock", rank = "reveal_epic", comeback = "reveal_rare" }
Hype.SOUND_DB = { conquer = -1.0, land = -3.0, rank = -5.0, comeback = -5.0 }
Hype.STREAK_PITCH = 0.06
--- Blitz! has its own hot colour.
Hype.BLITZ = Color3.fromRGB(255, 146, 66)

local make = UICtx.make

--- The accent of a moment.
function Hype.color_of(m: any): Color3
	local T = UITheme
	if m.kind == "conquer" then
		return if (m.streak or 1) >= HypeRules.BLITZ then Hype.BLITZ else T.GOLD
	elseif m.kind == "land" then
		return T.AMBER
	elseif m.kind == "comeback" then
		return T.GREEN
	end
	return T.GOLD
end

function Hype.new(c: any, ui: any)
	local self = setmetatable({}, Hype.__mt)
	W.Control._init(self)
	self.ctx = c
	self.ui = ui
	self.rules = HypeRules.new()
	--- the victims of this frame (one card for everyone who fell in the same frame), flushed next frame
	self._batch = nil :: { any }?
	--- the moment on screen, whether it is fading out, when it goes
	self._showing = nil :: any
	self._leaving = false
	self._out_at = 0.0
	--- counts the cards shown: a timer of an older one does nothing
	self._serial = 0
	--- the nation the rules were last based on (a takeover: a new one)
	self._me = nil :: number?
	--- where the column put it (nil: under the top edge)
	self._top = nil :: number?
	--- (per match state) nation name -> its flag id
	self._flags_of = nil :: any
	self._flags = {} :: { [string]: string }
	--- the card's running tweens (a new card or a slam into this one stops them first)
	self._tweens = {} :: { any }
	self:set_mouse_filter(W.MOUSE_IGNORE)
	self:set_anchors_and_offsets_preset(W.PRESET_FULL_RECT)
	self:_build()
	return self
end

function Hype._build(self)
	local T = UITheme
	-- the danger glow (under the card; built on its first pulse)
	local edges = W.Control.new()
	edges:set_mouse_filter(W.MOUSE_IGNORE)
	edges:set_anchors_and_offsets_preset(W.PRESET_FULL_RECT)
	edges:set_visible(false)
	self._edges = edges
	self:add_child(edges)
	local card = GlassPanel.new(16.0, 10.0, T.R_MD, true, 24)
	card:set_mouse_filter(W.MOUSE_IGNORE)
	card:set_tint(T.c(T.WINDOW, 0.95))
	card:set_border(T.c(T.GOLD, 0.7))
	card:set_accent(T.GOLD)
	self.card = card
	local row = T.hbox(14)
	self._row = row
	card:add_child(row)
	-- the badge: a flag on a dark plate, or a disc with a number or an icon (raw parts, so it scales and
	-- tilts as one when it slams in)
	local badge = W.Control.new()
	badge:set_mouse_filter(W.MOUSE_IGNORE)
	badge:set_min_size(Hype.BADGE)
	badge.size_flags_vertical = W.SHRINK_CENTER
	self._badge = badge
	row:add_child(badge)
	local g = badge.gui
	local ring = make("Frame", {
		Name = "Ring",
		AnchorPoint = Vector2.new(0.5, 0.5),
		Position = UDim2.fromScale(0.5, 0.5),
		Size = UDim2.fromScale(1, 1),
		SizeConstraint = Enum.SizeConstraint.RelativeYY,
		BackgroundTransparency = 1,
		ZIndex = 1,
	}, g)
	make("UICorner", { CornerRadius = UDim.new(0.5, 0) }, ring)
	self._ring_stroke = make("UIStroke", { Thickness = 3, Color = T.GOLD, Transparency = 1 }, ring)
	self._ring = ring
	local plate = make("Frame", {
		Name = "Plate",
		BackgroundColor3 = Color3.new(0, 0, 0),
		BorderSizePixel = 0,
		Size = UDim2.fromScale(1, 1),
		ZIndex = 2,
	}, g)
	self._plate_corner = make("UICorner", { CornerRadius = UDim.new(0, 6) }, plate)
	self._plate_stroke = make("UIStroke", { Thickness = 2, Color = T.GOLD, Transparency = 1 }, plate)
	self._plate = plate
	local flag = make("ImageLabel", {
		Name = "Flag",
		BackgroundTransparency = 1,
		ScaleType = Enum.ScaleType.Fit,
		Position = UDim2.fromOffset(3, 3),
		Size = UDim2.new(1, -6, 1, -6),
		ZIndex = 3,
	}, plate)
	self._flag = flag
	local icon = make("ImageLabel", {
		Name = "Icon",
		BackgroundTransparency = 1,
		ScaleType = Enum.ScaleType.Fit,
		AnchorPoint = Vector2.new(0.5, 0.5),
		Position = UDim2.fromScale(0.5, 0.5),
		Size = UDim2.fromScale(0.62, 0.62),
		ZIndex = 3,
	}, plate)
	self._icon = icon
	local pct = make("TextLabel", {
		Name = "Pct",
		BackgroundTransparency = 1,
		AnchorPoint = Vector2.new(0.5, 0.5),
		Position = UDim2.fromScale(0.5, 0.52),
		Size = UDim2.fromScale(0.78, 0.5),
		TextScaled = true,
		Text = "",
		TextColor3 = T.WHITE,
		ZIndex = 4,
		AutoLocalize = false,
	}, plate)
	if IS_ROBLOX then
		pct.FontFace = T.display(900)
	end
	self._pct = pct
	-- (the badge's parts follow its alpha: the slam fades them in)
	badge:_part(plate, "BackgroundTransparency", 1.0)
	badge:_part(flag, "ImageTransparency", 1.0)
	badge:_part(icon, "ImageTransparency", 1.0)
	badge:_part(pct, "TextTransparency", 1.0)
	-- the words
	local words = T.vbox(0)
	words.size_flags_vertical = W.SHRINK_CENTER
	self._words = words
	self._head = T.caption("", 12, T.GOLD)
	words:add_child(self._head)
	self._line = T.display_label("", Hype.LINE_FS, T.TEXT)
	self._line:set_font(900, 0)
	words:add_child(self._line)
	self._sub = T.label("", 12, 600, T.AMBER)
	words:add_child(self._sub)
	row:add_child(words)
	-- the streak's chip ("x3")
	local chip = W.Panel.new()
	chip:set_mouse_filter(W.MOUSE_IGNORE)
	chip:add_theme_stylebox_override("panel", T.flat(T.GOLD, 999, nil, 0, 10, 2))
	chip.size_flags_vertical = W.SHRINK_CENTER
	self._chip_text = T.display_label("x2", 18, T.INK)
	self._chip_text:set_font(900, 0)
	chip:add_child(self._chip_text)
	chip:set_visible(false)
	self._chip = chip
	row:add_child(chip)
	-- the impact's flash and the shine that runs across (over everything in the card)
	local cg = card.gui
	local flash = make("Frame", {
		Name = "HypeFlash",
		BackgroundColor3 = T.WHITE,
		BorderSizePixel = 0,
		Size = UDim2.fromScale(1, 1),
		ZIndex = 60,
	}, cg)
	make("UICorner", { CornerRadius = UDim.new(0, 8) }, flash)
	card:_part(flash, "BackgroundTransparency", 0.0)
	self._flash = flash
	local shine = make("Frame", {
		Name = "HypeShine",
		BackgroundColor3 = T.WHITE,
		BorderSizePixel = 0,
		Size = UDim2.fromScale(1, 1),
		ZIndex = 61,
	}, cg)
	make("UICorner", { CornerRadius = UDim.new(0, 8) }, shine)
	self._shine_grad = make("UIGradient", {
		Rotation = 20,
		Transparency = NumberSequence.new({
			NumberSequenceKeypoint.new(0.0, 1.0),
			NumberSequenceKeypoint.new(0.42, 1.0),
			NumberSequenceKeypoint.new(0.5, 0.7),
			NumberSequenceKeypoint.new(0.58, 1.0),
			NumberSequenceKeypoint.new(1.0, 1.0),
		}),
		Offset = Vector2.new(-1, 0),
	}, shine)
	card:_part(shine, "BackgroundTransparency", 0.0)
	self._shine = shine
	self:add_child(card)
	card:set_visible(false)
end

-- ---------------------------------------------------------------------------------------------
-- What the match tells it
-- ---------------------------------------------------------------------------------------------

--- In a match, alive, playing, no result screen: moments may come.
function Hype._in_play(self): boolean
	local ctx = self.ctx
	local ui = self.ui
	if not ctx:in_match() or not ctx:alive_player() or ctx:me() == 0 then
		return false
	end
	if ui._screen ~= "play" or (ui.over ~= nil and ui.over.is_open) then
		return false
	end
	return true
end

--- A window, a story card or a mission's result over the match: moments wait.
function Hype._blocked(self): boolean
	local ui = self.ui
	if type(ui.window_open) == "function" and ui:window_open() then
		return true
	end
	local run = ui.campaign_run
	return run ~= nil and (run.moment_open == true or run.result_open == true)
end

--- GameState.owner_eliminated: the player's nation ended `id` (a nation or a player; tribes fall all
--- the time early on and make no card). Everyone who falls in the same frame is one card.
function Hype.on_eliminated(self, id: number, killer: number)
	local ctx = self.ctx
	local s = ctx.state
	local me = ctx:me()
	if s == nil or me == 0 or killer ~= me or id == me or not self:_in_play() then
		return
	end
	local o = s:get_owner(id)
	if o == nil or o.kind == Defs.KIND_TRIBE then
		return
	end
	local batch = self._batch
	if batch == nil then
		batch = {}
		self._batch = batch
		W.defer(function()
			self:_flush()
		end)
	end
	table.insert(batch, {
		id = id,
		name = if type(o.name) == "string" and o.name ~= "" then o.name else "A nation",
		flag = self:_flag_of(id, o),
		color = o.color,
		loc = self:_loc_of(id, o),
	})
end

--- UI/StampToast's sink: a new passport country among this frame's conquests rides on its card
--- (true); anything else is the toast's own (false).
function Hype.take_stamp(self, id: number, code: string, count: number): boolean
	local batch = self._batch
	if batch == nil or type(code) ~= "string" then
		return false
	end
	for _, v in batch do
		if v.id == id then
			v.stamp = { code = code, count = tonumber(count) or 0, total = Album.TOTAL }
			return true
		end
	end
	return false
end

function Hype._flush(self)
	local batch = self._batch
	self._batch = nil
	if batch == nil or #batch == 0 then
		return
	end
	if not self:_in_play() then
		self:_hand_back({ { victims = batch } })
		return
	end
	local m = HypeRules.conquest(self.rules, W.time, batch)
	if m ~= nil then
		self:_offer(m)
	end
end

--- After UIAdvisor's nuke handlers (the alert banner has counted the nuke): the edges pulse when the
--- first one aimed at the player comes up.
function Hype.on_nuke(self)
	local alert = self.ui.alert
	if alert == nil then
		return
	end
	local incoming = self:_in_play() and alert.visible and next(alert._incoming) ~= nil
	if HypeRules.danger(self.rules, W.time, incoming) then
		self:_pulse_edges()
	end
end

--- Once a second (UIRoot): land, rank, comeback; a moment that waited behind a window now shows.
function Hype.tick(self)
	if not self:_in_play() then
		if self._showing ~= nil or #self.rules.queue > 0 or self._me ~= nil then
			self:clear()
		end
		return
	end
	local ctx = self.ctx
	local s = ctx.state
	local me = ctx:me()
	local share = s:land_share(me)
	if self._me ~= me then
		-- a new nation (the first look in a match, a takeover, a match joined under way): what it
		-- already holds is not told
		self._me = me
		HypeRules.rebase(self.rules, share)
	end
	local rank, rivals = self:_rank(me)
	local run = self.ui.campaign_run
	local facts = {
		share = share,
		rank = rank,
		rivals = rivals,
		play_s = ctx:match_seconds(),
		mission = run ~= nil and run.active == true,
		win = Rules.WIN_SHARE,
	}
	for _, m in HypeRules.sample(self.rules, W.time, facts) do
		self:_offer(m)
	end
	if self._showing == nil and #self.rules.queue > 0 then
		self:_pump()
	end
end

--- The player's place (GameState.ranking's order: most land, then the lower id) and how many others
--- hold land, from one pass.
function Hype._rank(self, me: number): (number, number)
	local s = self.ctx.state
	local mine = s:get_owner(me)
	if mine == nil or not mine.alive or mine.tiles <= 0 then
		return 0, 0
	end
	local r, rivals = 1, 0
	for _, o in s.owners do
		if o ~= mine and o.alive and o.tiles > 0 then
			rivals += 1
			if o.tiles > mine.tiles or (o.tiles == mine.tiles and o.id < mine.id) then
				r += 1
			end
		end
	end
	return r, rivals
end

-- ---------------------------------------------------------------------------------------------
-- The card
-- ---------------------------------------------------------------------------------------------

--- A new moment: a conquest slams into a conquest card on screen; anything else waits its turn (a
--- conquest cuts a land / rank card short).
function Hype._offer(self, m: any)
	local showing = self._showing
	if m.kind == "conquer" and showing ~= nil and not self._leaving then
		if showing.kind == "conquer" then
			self:_show(m, true)
			return
		end
		self:_cut_short()
	end
	self:_hand_back(HypeRules.push(self.rules, W.time, m))
	self:_pump()
end

function Hype._pump(self)
	if self._showing ~= nil then
		return
	end
	if not self:_in_play() then
		self:clear()
		return
	end
	if self:_blocked() then
		return -- (the tick shows it once the window is closed)
	end
	local m, dropped = HypeRules.next(self.rules, W.time)
	self:_hand_back(dropped)
	if m ~= nil then
		self:_show(m, false)
	end
end

--- Moments that will never show: their passport stamps go to the toast instead.
function Hype._hand_back(self, list: { any })
	local toast = self.ui.stamp_toast
	if toast == nil then
		return
	end
	for _, m in list do
		for _, v in m.victims or {} do
			local st = v.stamp
			if st ~= nil then
				toast:show(st.code, st.count)
			end
		end
	end
end

--- A tween of `node` that a new card stops (Hype._stop).
function Hype._tween(self, node: any): any
	local t = node:create_tween()
	table.insert(self._tweens, t)
	return t
end

--- Every running tween of the card stopped, the impact's flash / shine / ring gone.
function Hype._stop(self)
	for _, t in self._tweens do
		t:kill()
	end
	table.clear(self._tweens)
	local card = self.card
	card:_part(self._flash, "BackgroundTransparency", 0.0)
	card:_part(self._shine, "BackgroundTransparency", 0.0)
	self._ring_stroke.Transparency = 1
	self._badge:set_scale(1.0)
	self._badge:set_rotation(0.0)
	self._chip:set_scale(1.0)
end

function Hype._show(self, m: any, in_place: boolean)
	self._serial += 1
	local serial = self._serial
	self._showing = m
	self._leaving = false
	self:_stop()
	self:_fill(m)
	local card = self.card
	card:set_visible(true)
	self:apply_layout()
	-- (one card of the top centre column: UIRoot._stack_top puts it in its place)
	self.ctx:restack_top()
	self:_animate(m, in_place, serial)
	-- (dev `hype hold <s>`: a card stays that long, for screenshots)
	local hold = self._hold_dev or HypeRules.hold(m, #self.rules.queue)
	self._out_at = W.time + hold
	W.timer(hold, function()
		if serial == self._serial then
			self:_leave(serial)
		end
	end)
end

--- The card on screen goes within half a second (a conquest wants the slot).
function Hype._cut_short(self)
	if self._showing == nil or self._leaving or self._out_at <= W.time + 0.5 then
		return
	end
	self._serial += 1
	local serial = self._serial
	self._out_at = W.time + 0.5
	W.timer(0.5, function()
		if serial == self._serial then
			self:_leave(serial)
		end
	end)
end

function Hype._leave(self, serial: number)
	self._leaving = true
	local card = self.card
	local t = self:_tween(card)
	t:tween_property(card, "modulate:a", 0.0, 0.25):set_trans(W.TRANS_CUBIC):set_ease(W.EASE_IN)
	t:tween_callback(function()
		if serial ~= self._serial then
			return
		end
		self._showing = nil
		self._leaving = false
		card:set_visible(false)
		self.ctx:restack_top()
		W.timer(HypeRules.GAP_S, function()
			if serial == self._serial then
				self:_pump()
			end
		end)
	end)
end

--- Nothing on screen, nothing waiting, the rules start over (a match ended, the player fell).
function Hype.clear(self)
	self._serial += 1
	self._batch = nil
	self._showing = nil
	self._leaving = false
	self._me = nil
	self.rules = HypeRules.new()
	self:_stop()
	self.card:set_visible(false)
	self._edges:set_visible(false)
	self._flags_of = nil
	table.clear(self._flags)
end

--- The card's words, colours and badge for `m`.
function Hype._fill(self, m: any)
	local T = UITheme
	local col = Hype.color_of(m)
	local compact = self.ctx.compact == true
	self._head:set_text(m.head or "")
	self._head:set_color(col)
	self._line:set_text(m.line or "")
	self._sub:set_text(m.sub or "")
	self._sub:set_visible(m.sub ~= nil and m.sub ~= "")
	local card = self.card
	card:set_border(T.c(col, 0.75))
	card:set_accent(col)
	local n = tonumber(m.streak) or 0
	local chip = m.kind == "conquer" and n >= HypeRules.DOUBLE
	self._chip:set_visible(chip)
	if chip then
		self._chip:add_theme_stylebox_override("panel", T.flat(col, 999, nil, 0, if compact then 8 else 10, 2))
		self._chip_text:set_text("x" .. tostring(n))
	end
	self._ring_stroke.Color = col
	-- the badge
	local plate, flag, icon, pct = self._plate, self._flag, self._icon, self._pct
	flag.Visible, icon.Visible, pct.Visible = false, false, false
	local disc = true
	if m.kind == "conquer" then
		local v = (m.victims or {})[1]
		local it = if v ~= nil then v.flag else nil
		disc = false
		if it ~= nil then
			flag.Image = Cosmetics.flag_image(it)
			flag.ImageRectOffset = Vector2.new(it.x, it.y)
			flag.ImageRectSize = Vector2.new(it.w, it.h)
			flag.Visible = true
			self._badge:_part(plate, "BackgroundTransparency", 0.35)
			plate.BackgroundColor3 = Color3.new(0, 0, 0)
		else
			-- no flag (a player without one, a nation of a made-up place): its colour and the attack mark
			local c = if v ~= nil and typeof(v.color) == "Color3" then T.owner_ui_color(v.color) else col
			plate.BackgroundColor3 = c
			self._badge:_part(plate, "BackgroundTransparency", 1.0)
			icon.Image = T.icon("attack") or ""
			icon.ImageColor3 = T.WHITE
			icon.Visible = true
		end
		self._plate_corner.CornerRadius = UDim.new(0, 6)
		self._plate_stroke.Color = col
	elseif m.kind == "land" then
		pct.Text = string.format("%d%%", tonumber(m.pct) or 0)
		pct.TextColor3 = T.WHITE
		pct.Visible = true
	elseif m.kind == "rank" then
		icon.Image = T.icon("crown") or ""
		icon.ImageColor3 = T.WHITE
		icon.Visible = true
	else
		icon.Image = T.icon("troops") or ""
		icon.ImageColor3 = T.WHITE
		icon.Visible = true
	end
	if disc then
		plate.BackgroundColor3 = col:Lerp(Color3.new(0, 0, 0), 0.35)
		self._badge:_part(plate, "BackgroundTransparency", 1.0)
		self._plate_corner.CornerRadius = UDim.new(0.5, 0)
		self._plate_stroke.Color = col
	end
	self._plate_stroke.Transparency = 0.15
	-- a disc is round: the plate square in the badge's middle
	if disc then
		plate.SizeConstraint = Enum.SizeConstraint.RelativeYY
		plate.AnchorPoint = Vector2.new(0.5, 0.5)
		plate.Position = UDim2.fromScale(0.5, 0.5)
	else
		plate.SizeConstraint = Enum.SizeConstraint.RelativeXY
		plate.AnchorPoint = Vector2.zero
		plate.Position = UDim2.fromScale(0, 0)
	end
end

--- The entrance: the card fades in (a card already up stays), the badge slams, the words come in under
--- it; the impact at the end of the slam.
function Hype._animate(self, m: any, in_place: boolean, serial: number)
	local card = self.card
	if not in_place then
		card:set_modulate_a(0.0)
		local tc = self:_tween(card)
		tc:tween_property(card, "modulate:a", 1.0, 0.12):set_trans(W.TRANS_CUBIC):set_ease(W.EASE_OUT)
	else
		card:set_modulate_a(1.0)
	end
	local badge = self._badge
	badge:set_scale(Hype.SLAM_FROM)
	badge:set_rotation(Hype.SLAM_TILT)
	badge:set_modulate_a(0.0)
	local tb = self:_tween(badge):set_parallel(true)
	tb:tween_property(badge, "scale", 1.0, Hype.SLAM_S):set_trans(W.TRANS_QUAD):set_ease(W.EASE_IN)
	tb:tween_property(badge, "rotation", 0.0, Hype.SLAM_S):set_trans(W.TRANS_QUAD):set_ease(W.EASE_IN)
	tb:tween_property(badge, "modulate:a", 1.0, Hype.SLAM_S * 0.6)
	tb:chain():tween_callback(function()
		if serial == self._serial then
			self:_impact(m, serial)
		end
	end)
	local words = self._words
	words:set_modulate_a(0.0)
	local tw = self:_tween(words)
	tw:tween_interval(0.05)
	tw:tween_property(words, "modulate:a", 1.0, 0.2):set_trans(W.TRANS_CUBIC):set_ease(W.EASE_OUT)
	self._chip:set_modulate_a(0.0)
end

--- The slam lands: flash, ring, shine, the chip, the sound, the camera.
function Hype._impact(self, m: any, serial: number)
	local card = self.card
	-- flash
	local flash = self._flash
	local tf = self:_tween(card)
	tf:tween_method(function(a: number)
		card:_part(flash, "BackgroundTransparency", a)
	end, 0.55, 0.0, 0.3):set_trans(W.TRANS_CUBIC):set_ease(W.EASE_OUT)
	-- the ring bursts from the badge
	local ring, stroke = self._ring, self._ring_stroke
	local tr = self:_tween(card)
	tr:tween_method(function(k: number)
		ring.Size = UDim2.fromScale(1.0 + 1.6 * k, 1.0 + 1.6 * k)
		stroke.Transparency = 0.1 + 0.9 * k
		stroke.Thickness = 4.0 * (1.0 - k) + 1.0
	end, 0.0, 1.0, 0.45):set_trans(W.TRANS_CUBIC):set_ease(W.EASE_OUT)
	-- the shine runs across
	local grad, shine = self._shine_grad, self._shine
	card:_part(shine, "BackgroundTransparency", 1.0)
	local ts = self:_tween(card)
	ts:tween_interval(0.08)
	ts:tween_method(function(x: number)
		grad.Offset = Vector2.new(x, 0)
	end, -1.0, 1.0, 0.55):set_trans(W.TRANS_SINE):set_ease(W.EASE_IN_OUT)
	ts:tween_callback(function()
		if serial == self._serial then
			card:_part(shine, "BackgroundTransparency", 0.0)
		end
	end)
	-- the streak's chip pops
	local chip = self._chip
	if chip.visible then
		chip:set_modulate_a(1.0)
		chip:set_scale(0.4)
		local tch = self:_tween(chip)
		tch:tween_property(chip, "scale", 1.0, 0.3):set_trans(W.TRANS_BACK):set_ease(W.EASE_OUT)
	end
	-- the sound
	local ctx = self.ctx
	local name = Hype.SOUND[m.kind]
	if name ~= nil then
		local pitch = nil
		if m.kind == "conquer" then
			pitch = 1.0 + Hype.STREAK_PITCH * (math.clamp(tonumber(m.streak) or 1, 1, 4) - 1)
		end
		ctx:sfx(name, Hype.SOUND_DB[m.kind] or 0.0, 0.0, pitch)
	end
	-- the camera
	if m.kind == "conquer" then
		local v = (m.victims or {})[1]
		self:_nudge(if v ~= nil then v.loc else nil)
	end
end

--- A small shake, and a short glide toward map point `loc` ({u, v}) when it is off the middle and not
--- across the world. Never while the player drags the map or aims something.
function Hype._nudge(self, loc: any)
	local w = self.ctx.world
	local rig = if w ~= nil then w.rig else nil
	if rig == nil or rig.dragging or rig._focus_active then
		return
	end
	local interact = self.ui.interact
	if interact ~= nil and interact.aim_kind ~= nil and interact.aim_kind ~= "" then
		return
	end
	rig:add_shake(Hype.SHAKE)
	if type(loc) ~= "table" or type(loc[1]) ~= "number" or type(loc[2]) ~= "number" then
		return
	end
	local last = self._nudged_at
	if type(last) == "number" and W.time - last < Hype.NUDGE_AGAIN_S then
		return
	end
	local du, dv = loc[1] - rig.cu, loc[2] - rig.cv
	local px = math.sqrt(du * du + dv * dv) * rig.scale
	local vh = rig:viewport_height()
	if px < vh * Hype.NUDGE_NEAR or px > vh * Hype.NUDGE_FAR then
		return
	end
	local k = math.min(px * Hype.NUDGE_SHARE, vh * Hype.NUDGE_MAX) / px
	self._nudged_at = W.time
	rig:focus(rig.cu + du * k, rig.cv + dv * k, -1, Hype.NUDGE_S)
end

--- The screen's edges pulse red twice (a nuke is aimed at the player).
function Hype._pulse_edges(self)
	local edges = self._edges
	if self._edge_frames == nil then
		local T = UITheme
		local function edge(name: string, size: UDim2, pos: UDim2, anchor: Vector2, rot: number)
			local f = make("Frame", {
				Name = name,
				BackgroundColor3 = T.RED,
				BorderSizePixel = 0,
				Size = size,
				Position = pos,
				AnchorPoint = anchor,
				ZIndex = 1,
			}, edges.gui)
			make("UIGradient", {
				Rotation = rot,
				Transparency = NumberSequence.new({
					NumberSequenceKeypoint.new(0.0, 0.3),
					NumberSequenceKeypoint.new(0.45, 0.8),
					NumberSequenceKeypoint.new(1.0, 1.0),
				}),
			}, f)
			edges:_part(f, "BackgroundTransparency", 1.0)
			return f
		end
		self._edge_frames = {
			edge("Top", UDim2.fromScale(1, Hype.EDGE_H), UDim2.fromScale(0, 0), Vector2.zero, 90),
			edge("Bottom", UDim2.fromScale(1, Hype.EDGE_H), UDim2.fromScale(0, 1), Vector2.new(0, 1), -90),
			edge("Left", UDim2.fromScale(Hype.EDGE_W, 1), UDim2.fromScale(0, 0), Vector2.zero, 0),
			edge("Right", UDim2.fromScale(Hype.EDGE_W, 1), UDim2.fromScale(1, 0), Vector2.new(1, 0), 180),
		}
	end
	edges:set_visible(true)
	edges:set_modulate_a(0.0)
	if self._edge_tween ~= nil then
		self._edge_tween:kill()
	end
	local t = edges:create_tween()
	self._edge_tween = t
	t:tween_property(edges, "modulate:a", 1.0, 0.16):set_trans(W.TRANS_CUBIC):set_ease(W.EASE_OUT)
	t:tween_property(edges, "modulate:a", 0.2, 0.34):set_trans(W.TRANS_SINE):set_ease(W.EASE_IN_OUT)
	t:tween_property(edges, "modulate:a", 0.85, 0.26):set_trans(W.TRANS_SINE):set_ease(W.EASE_IN_OUT)
	t:tween_property(edges, "modulate:a", 0.0, 0.7):set_trans(W.TRANS_CUBIC):set_ease(W.EASE_IN)
	t:tween_callback(function()
		edges:set_visible(false)
	end)
end

-- ---------------------------------------------------------------------------------------------
-- Where things are
-- ---------------------------------------------------------------------------------------------

--- An owner's flag item (Data/Cosmetics): the one it wears, else its map row's (a nation is named after
--- its row; the row's flag, or its country's). Nil: none.
function Hype._flag_of(self, id: number, o: any): any
	local s = self.ctx.state
	local cz = if s.cosmetics ~= nil then s.cosmetics[id] else nil
	local it = if cz ~= nil and type(cz.flag) == "string" then Cosmetics.item(cz.flag) else nil
	if it ~= nil and it.kind == "flag" then
		return it
	end
	if self._flags_of ~= s then
		self._flags_of = s
		table.clear(self._flags)
		local map = s.map
		for _, nd in (if type(map) == "table" and type(map.nations) == "table" then map.nations else {}) do
			if type(nd) == "table" and type(nd.name) == "string" and type(nd.flag) == "string" and nd.flag ~= "" then
				self._flags[nd.name] = nd.flag
			end
		end
	end
	local f = self._flags[o.name]
	if f == nil then
		return nil
	end
	local lf = string.lower(f)
	it = Cosmetics.item("flag_" .. lf)
	if it == nil then
		local code = Album.code_of_flag(f)
		if code ~= nil then
			it = Cosmetics.item("flag_" .. string.lower(code))
		end
	end
	return if it ~= nil and it.kind == "flag" then it else nil
end

--- Where an owner's name was on the map ({u, v} in map tiles), else its first tile; nil: unknown.
function Hype._loc_of(self, id: number, o: any): any
	local w = self.ctx.world
	local labels = if w ~= nil and type(w.layers) == "table" then w.layers.labels else nil
	if labels ~= nil and type(labels.name_location) == "function" then
		local ok, loc = pcall(labels.name_location, labels, id)
		if ok and type(loc) == "table" then
			return loc
		end
	end
	local s = self.ctx.state
	local t = tonumber(o.spawn_tile) or -1
	if t < 0 then
		return nil
	end
	local W_ = (s.map and s.map.W) or s.W or Defs.W
	return { t % W_ + 0.5, t // W_ + 0.5 }
end

--- Top centre, `y` logical px under the top edge (kept for later calls). Without a `y`: under where the
--- status pill and the notices sit.
function Hype.apply_layout(self, y: number?)
	if type(y) == "number" then
		self._top = y
	end
	local ctx = self.ctx
	local compact = ctx.compact == true
	self._line:set_font_size(if compact then Hype.LINE_FS_COMPACT else Hype.LINE_FS)
	self._head:set_font_size(if compact then 11 else 12)
	self._sub:set_font_size(if compact then 11 else 12)
	self._chip_text:set_font_size(if compact then 15 else 18)
	self._row:set_separation(if compact then 10 else 14)
	self._badge:set_min_size(if compact then Hype.BADGE * Hype.SMALL else Hype.BADGE)
	local card = self.card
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

-- ---------------------------------------------------------------------------------------------
-- Dev (Dev/SessionDiag `hype ...`)
-- ---------------------------------------------------------------------------------------------

function Hype.status(self): string
	local st = self.rules
	local told = {}
	for i, th in HypeRules.LAND do
		if st.land_told[i] then
			table.insert(told, tostring(math.floor(th * 100 + 0.5)))
		end
	end
	local m = self._showing
	local streak = 0
	for _, t in st.conquests do
		if W.time - t <= HypeRules.STREAK_S then
			streak += 1
		end
	end
	return string.format(
		"showing %s | queue %d | streak %d | land told %s | peak %.3f%s | top %s | danger %s | live %s blocked %s",
		if m ~= nil then string.format("%s '%s' '%s'", m.kind, m.head or "", m.line or "") else "none",
		#st.queue,
		streak,
		if #told > 0 then table.concat(told, ",") else "none",
		st.peak,
		if st.dipped then " (dipped)" else "",
		if st.top_told then "told" elseif st.top_since ~= nil then "holding" else "no",
		if st.danger_on then "on" else "off",
		tostring(self:_in_play()),
		tostring(self:_blocked())
	)
end

--- `hype` status | `hype land <10|25|50>` | `hype rank [again]` | `hype comeback` | `hype danger` |
--- `hype conquer [n] [stamp]` (the n biggest nations' names and flags as if they fell now, nothing in
--- the match changes; `stamp`: the first carries a passport stamp) | `hype clear`.
function Hype.dev(self, words: { string }): string
	local w = words[2]
	local now = W.time
	if w == nil or w == "status" then
		return self:status()
	elseif w == "hold" then
		local s = tonumber(words[3]) or 0
		self._hold_dev = if s > 0 then s else nil
		return "hold " .. tostring(self._hold_dev)
	elseif w == "clear" then
		self:clear()
		return "cleared"
	elseif w == "danger" then
		self:_pulse_edges()
		if self._hold_dev ~= nil then
			-- (for a screenshot: the glow held at its peak until `hype clear`)
			W.timer(0.2, function()
				if self._edge_tween ~= nil then
					self._edge_tween:kill()
				end
				self._edges:set_modulate_a(1.0)
			end)
		end
		return "pulse"
	elseif w == "land" then
		local pct = math.clamp(tonumber(words[3]) or 25, 1, 99)
		local out = HypeRules.sample(HypeRules.new(), now, { share = pct / 100, rank = 9, rivals = 9, play_s = 0, win = Rules.WIN_SHARE })
		if out[1] == nil then
			return "no milestone at " .. pct
		end
		self:_offer(out[1])
	elseif w == "rank" then
		local st = HypeRules.new()
		if words[3] == "again" then
			st.rank_told_at = now - HypeRules.RANK_AGAIN_S - 1
		end
		local f = { share = 0.1, rank = 1, rivals = 9, play_s = HypeRules.RANK_MIN_PLAY_S }
		HypeRules.sample(st, now - HypeRules.RANK_HOLD_S, f)
		local out = HypeRules.sample(st, now, f)
		if out[1] == nil then
			return "no rank moment"
		end
		self:_offer(out[1])
	elseif w == "comeback" then
		local st = HypeRules.new()
		HypeRules.sample(st, now, { share = 0.2, rank = 3, rivals = 9, play_s = 0 })
		HypeRules.sample(st, now, { share = 0.05, rank = 3, rivals = 9, play_s = 0 })
		local out = HypeRules.sample(st, now, { share = 0.2, rank = 3, rivals = 9, play_s = 0 })
		if out[1] == nil then
			return "no comeback"
		end
		self:_offer(out[1])
	elseif w == "conquer" then
		local s = self.ctx.state
		if s == nil then
			return "no match"
		end
		local want = math.clamp(math.floor(tonumber(words[3]) or 1), 1, 8)
		local list = {}
		for _, o in s:ranking() do
			if #list >= want then
				break
			end
			if o.id ~= self.ctx:me() and o.kind ~= Defs.KIND_TRIBE then
				local v = { id = o.id, name = o.name, flag = self:_flag_of(o.id, o), color = o.color, loc = self:_loc_of(o.id, o) }
				if #list == 0 and words[4] == "stamp" then
					v.stamp = { code = "FR", count = 24, total = Album.TOTAL }
				end
				table.insert(list, v)
			end
		end
		local m = HypeRules.conquest(self.rules, now, list)
		if m == nil then
			return "nobody to show"
		end
		self:_offer(m)
	else
		return "hype: status | land <pct> | rank [again] | comeback | danger | conquer [n] [stamp] | hold <s> | clear"
	end
	return self:status()
end

return Hype
