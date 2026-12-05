--!nonstrict
-- A story moment over the live map (this fork: story): what a mission's mid-match events
-- (UI/StoryEvents) show while the player plays. UI/CampaignRun owns one (at the top of the HUD layer:
-- over the HUD, under every window) and decides when.
--   * the story card: a compact card at the bottom of the screen, never the whole screen: the
--     speaker's face, name and role (no side label: round 5, the player works out who is who), their
--     line typed out,
--     a dot a step and a breathing "Tap to continue". A narrator's step has nobody: the words alone,
--     in italics. The map stays in view under a light dim that takes every press (W.Shade): a press
--     (or Space / Enter / gamepad A) first shows the whole line, then moves on; after the last step
--     the card goes and `on_done` runs. The solo match waits meanwhile (CampaignRun.moment_open:
--     UIRoot pauses the match and the map's input while it is set).
--   * the ping: a marker that pulses on a tile of the live map (it follows the camera), for a few
--     seconds or while the card is up;
--   * the effects (Data/Campaign EVENT_FX), over the live map: "alarm" (the screen's edges pulse
--     red), "whiteout_pulse" (a white flash, then a white glow at the edges: the Eraser's ripple),
--     "eraser_charge" (the edges pulse the Eraser's violet, with its hum).
-- Every clock here is the wall clock: the card, the ping and the effects run while the match waits.
--
--   StoryMoment.new(ctx)
--   :open(steps, level, on_done) -> shown   steps: StoryEvents scene steps ({ who, text, mood } |
--                                           { narrate }); level: whose cast names the speakers
--   :advance()                              what one press does
--   :close()                                the card goes now; `on_done` does NOT run (the match ended)
--   .is_open
--   :ping(tile, color, seconds?)            seconds nil: while the card is up, then PING_S
--   :clear()                                card, ping and effects all gone (on_done does not run)
--   :fx(name)
--   :status() -> string                     "card 2/3 typing | ping 123 2.1s | fx alarm 0.8s" (dev)
--   :apply_layout()
--   .bar_top: (() -> number)?              where the HUD's bottom bar starts (logical y): the card sits
--                                          above it when it can and still leave the map's middle free

local UITheme = require("./UITheme")
local W = require("./Widgets")
local GlassPanel = require("./GlassPanel")
local UICtx = require("./UICtx")
local StoryCast = require("./StoryCast")

local IS_ROBLOX = typeof(game) == "Instance"

local StoryMoment = W.class(W.Control)

--- Characters a second of a typed line; no press counts this soon after the card opened, nor this
--- soon after the last one that counted (seconds).
StoryMoment.CHARS_PER_S = 45.0
StoryMoment.QUIET_S = 0.35
StoryMoment.PRESS_GAP_S = 0.12
--- The dim over the map while the card is up.
StoryMoment.DIM_A = 0.28
--- The card at its widest (desktop, phone; logical px), the face, the line's type and its rows.
StoryMoment.CARD_W = 600.0
StoryMoment.CARD_W_COMPACT = 500.0
StoryMoment.FACE = 64
StoryMoment.FACE_COMPACT = 44
StoryMoment.FONT = 16
StoryMoment.FONT_COMPACT = 14
StoryMoment.FONT_MIN = 12
StoryMoment.LINES = 3
StoryMoment.LEADING = 1.12
--- The card's gap above the bottom of the safe area (or above the HUD's bottom bar), and how high its
--- top may go to sit above that bar (share of the screen's height; higher: it lies over the bar).
StoryMoment.BOTTOM = 24.0
StoryMoment.BOTTOM_COMPACT = 8.0
StoryMoment.BAR_GAP = 10.0
StoryMoment.TOP_SHARE = 0.58
--- A ping without a card lasts this long (seconds); its rings' beat; its dot and widest ring (px).
StoryMoment.PING_S = 5.0
StoryMoment.PING_BEAT_S = 1.1
StoryMoment.PING_DOT = 14.0
StoryMoment.PING_RING = 84.0
--- The effects: how long each runs (seconds) and the edge glow's depth (share of the shorter side).
StoryMoment.FX_S = { alarm = 2.4, whiteout_pulse = 2.6, eraser_charge = 3.2 }
StoryMoment.EDGE_SHARE = 0.16

--- The Eraser's glow (as UI/StoryBoard draws it), the alarm's red, the white.
local ERASER = Color3.fromRGB(222, 206, 255)
local WHITE = Color3.new(1, 1, 1)

local make = UICtx.make

local function px(v: number): number
	return math.floor(v * UITheme.scale + 0.5)
end

function StoryMoment.new(c: any)
	local self = setmetatable({}, StoryMoment.__mt)
	W.Control._init(self)
	local T = UITheme
	self.ctx = c
	self.name = "StoryMoment"
	self.is_open = false
	self._steps = {} :: { any }
	self._at = 0
	self._level = nil :: any
	self._done = nil :: (() -> ())?
	self._total = 0
	self._typed = 0.0
	self._whole = true
	self._open_t = 0.0
	self._press_t = 1.0
	self._pulse_t = 0.0
	--- the ping: its tile, colour, seconds left (nil: while the card is up), its clock
	self._ping = nil :: any
	--- the effect running: { name, t, d }
	self._fx = nil :: any
	self.bar_top = nil :: (() -> number)?
	self:set_anchors_and_offsets_preset(W.PRESET_FULL_RECT)
	self:set_mouse_filter(W.MOUSE_IGNORE)

	-- the dim: the live map shows through; it takes every press while the card is up
	local shade = (W.Shade or W.ColorRect).new(T.rgba(0.02, 0.03, 0.05, StoryMoment.DIM_A))
	shade.name = "MomentShade"
	shade:set_anchors_and_offsets_preset(W.PRESET_FULL_RECT)
	shade:set_mouse_filter(W.MOUSE_STOP)
	shade:set_visible(false)
	shade.gui_input:Connect(function(e: any)
		if self.is_open and e.pressed and (e.button == nil or e.button == 1) then
			self:_on_press()
		end
	end)
	self._shade = shade
	self:add_child(shade)

	-- the effects' layer, then the ping's (raw frames over the map, under the card)
	local fx_l = W.Control.new()
	fx_l.name = "MomentFx"
	fx_l:set_anchors_and_offsets_preset(W.PRESET_FULL_RECT)
	fx_l:set_mouse_filter(W.MOUSE_IGNORE)
	self._fx_l = fx_l
	self:add_child(fx_l)
	self:_build_fx()
	local ping_l = W.Control.new()
	ping_l.name = "MomentPing"
	ping_l:set_anchors_and_offsets_preset(W.PRESET_FULL_RECT)
	ping_l:set_mouse_filter(W.MOUSE_IGNORE)
	self._ping_l = ping_l
	self:add_child(ping_l)
	self:_build_ping()

	-- the card
	local card = GlassPanel.new(16.0, 12.0, T.R_LG, true, 22)
	card.name = "MomentCard"
	card:set_mouse_filter(W.MOUSE_IGNORE) -- (a press on it reaches the dim under it)
	card:set_tint(T.c(T.WINDOW, 0.97))
	card:set_accent(T.CYAN)
	card:set_border(T.c(T.CYAN, 0.45))
	self._card = card
	local row = T.hbox(12)
	card:add_child(row)
	local face = StoryCast.portrait(StoryMoment.FACE)
	face:set_mouse_filter(W.MOUSE_IGNORE)
	face.size_flags_vertical = W.SHRINK_CENTER
	self._face = face
	row:add_child(face)
	local v = T.vbox(4)
	v.size_flags_horizontal = W.EXPAND_FILL
	v.size_flags_vertical = W.SHRINK_CENTER
	row:add_child(v)
	local head = T.hbox(8)
	self._head = head
	self._light = T.swatch(T.CYAN, 8.0, 4)
	self._light.size_flags_vertical = W.SHRINK_CENTER
	head:add_child(self._light)
	self._name = T.label("", 16, 800, T.TEXT, 1)
	self._name.size_flags_vertical = W.SHRINK_CENTER
	head:add_child(self._name)
	self._role = T.caption("", 11, T.TEXT_2)
	self._role.size_flags_vertical = W.SHRINK_CENTER
	head:add_child(self._role)
	v:add_child(head)
	-- (the line is a plain TextLabel: MaxVisibleGraphemes types it out without a word ever moving)
	local host = W.Control.new()
	host:set_mouse_filter(W.MOUSE_IGNORE)
	self._host = host
	v:add_child(host)
	local line = Instance.new("TextLabel")
	line.Name = "Line"
	line.BackgroundTransparency = 1
	line.BorderSizePixel = 0
	line.Active = false
	line.RichText = false
	line.TextWrapped = true
	line.TextXAlignment = Enum.TextXAlignment.Left
	line.TextYAlignment = Enum.TextYAlignment.Top
	line.TextColor3 = T.color3(T.TEXT)
	line.FontFace = T.font(500)
	line.Text = ""
	line.Size = UDim2.fromScale(1, 1)
	line.ZIndex = 2
	line.Parent = host.gui
	host:_part(line, "TextTransparency", 1.0) -- (an opacity: the kit writes 1 - it)
	self._line = line
	self._font_say = T.font(500)
	self._font_narr = T.font(500)
	if IS_ROBLOX then
		-- (a narrator speaks in italics: the body face's own, Roboto Medium)
		local ok, f = pcall(Font.new, T.BODY_FAMILY, Enum.FontWeight.Medium, Enum.FontStyle.Italic)
		if ok and f ~= nil then
			self._font_narr = f
		end
	end
	local foot = T.hbox(5)
	self._dots_row = T.hbox(5)
	self._dots_row.size_flags_vertical = W.SHRINK_CENTER
	foot:add_child(self._dots_row)
	self._dots = {} :: { any }
	local gap = W.Control.new()
	gap:set_mouse_filter(W.MOUSE_IGNORE)
	gap.size_flags_horizontal = W.EXPAND_FILL
	foot:add_child(gap)
	self._hint = T.caption("Tap to continue", 11, T.TEXT_2)
	self._hint.size_flags_vertical = W.SHRINK_CENTER
	foot:add_child(self._hint)
	v:add_child(foot)
	card:set_visible(false)
	self:add_child(card)

	-- Space / Enter / gamepad A do what a press does
	if IS_ROBLOX then
		local UIS = game:GetService("UserInputService")
		self:_connect(UIS.InputBegan:Connect(function(io: InputObject, _gp: boolean)
			if not self.is_open then
				return
			end
			local k = io.KeyCode
			if not (k == Enum.KeyCode.Space or k == Enum.KeyCode.Return or k == Enum.KeyCode.KeypadEnter or k == Enum.KeyCode.ButtonA) then
				return
			end
			-- (not while the player types in the chat, nor under Roblox's own menu)
			if UIS:GetFocusedTextBox() ~= nil or self.ctx:pause_menu_open() then
				return
			end
			self:_on_press()
		end))
	end
	self:set_process(true)
	return self
end

-- ---------------------------------------------------------------------------------------------
-- The card
-- ---------------------------------------------------------------------------------------------

--- Shows `steps` (see the header). False (and `on_done` runs at once) when none of them can be shown.
function StoryMoment.open(self, steps: { any }?, level: any, on_done: (() -> ())?): boolean
	local usable = {}
	for _, s in (if type(steps) == "table" then steps else {}) do
		if type(s) == "table" and (type(s.text) == "string" or type(s.narrate) == "string") then
			table.insert(usable, s)
		end
	end
	if #usable == 0 then
		if on_done ~= nil then
			on_done()
		end
		return false
	end
	self._steps = usable
	self._level = level
	self._done = on_done
	self.is_open = true
	self._open_t = 0.0
	self._press_t = 1.0
	self:_build_dots(#usable)
	self._shade:set_visible(true)
	self._card:set_visible(true)
	self:_show(1)
	UICtx.pop_in(self._card, 0.0, 0.94, 0.3, true)
	self.ctx:sfx("toast", -4.0)
	return true
end

--- The card goes now; `on_done` does not run.
function StoryMoment.close(self)
	if self.is_open and self._ping ~= nil and self._ping.left == nil then
		self._ping.left = StoryMoment.PING_S -- (a ping held by the card: its last seconds now)
	end
	self.is_open = false
	self._done = nil
	self._steps = {}
	self._at = 0
	StoryCast.call(self._face, "set_talking", false)
	self._shade:set_visible(false)
	self._card:set_visible(false)
end

--- Card, ping and effects: all gone.
function StoryMoment.clear(self)
	self:close()
	self:_set_ping(nil)
	self:_stop_fx()
end

--- What one press does: the whole line first, then the next step; after the last, the card goes and
--- `on_done` runs.
function StoryMoment.advance(self)
	if not self.is_open then
		return
	end
	if not self._whole then
		self:_complete()
		return
	end
	if self._at < #self._steps then
		self.ctx:sfx("click", -10.0)
		self:_show(self._at + 1)
		return
	end
	local done = self._done
	self:close()
	if done ~= nil then
		done()
	end
end

function StoryMoment._on_press(self)
	if self._open_t < StoryMoment.QUIET_S or self._press_t < StoryMoment.PRESS_GAP_S then
		return
	end
	self._press_t = 0.0
	self:advance()
end

function StoryMoment._show(self, i: number)
	local T = UITheme
	local step = self._steps[i]
	self._at = i
	local narr = type(step.narrate) == "string"
	local text = if narr then step.narrate else step.text
	self._narr = narr
	if narr then
		self._face:set_visible(false)
		self._head:set_visible(false)
		StoryCast.call(self._face, "set_talking", false)
		self._card:set_accent(T.TEXT_2)
		self._card:set_border(T.c(T.TEXT_2, 0.35))
		self._line.FontFace = self._font_narr
		self._line.TextColor3 = T.color3(T.TEXT_2)
	else
		local info = StoryCast.info(step.who, self._level)
		self._face:set_visible(true)
		self._head:set_visible(true)
		StoryCast.call(self._face, "set_character", if info.player then StoryCast.PLAYER else info.id)
		StoryCast.call(self._face, "set_mood", step.mood)
		StoryCast.call(self._face, "set_talking", true)
		self._name:set_text(info.name)
		self._name:set_color(info.text)
		T.set_swatch_color(self._light, info.color)
		self._role:set_text(info.role or "")
		self._role:set_visible((info.role or "") ~= "")
		self._card:set_accent(info.color)
		self._card:set_border(T.c(info.color, 0.45))
		self._line.FontFace = self._font_say
		self._line.TextColor3 = T.color3(T.TEXT)
	end
	self._line.Text = text
	self._total = utf8.len(text) or #text
	self._typed = 0.0
	self._whole = false
	self._line.MaxVisibleGraphemes = 0
	self._hint:set_modulate_a(0.0)
	self:_paint_dots()
	self:apply_layout()
end

function StoryMoment._complete(self)
	self._whole = true
	self._line.MaxVisibleGraphemes = -1
	self._pulse_t = 0.0
	StoryCast.call(self._face, "set_talking", false)
end

function StoryMoment._build_dots(self, n: number)
	local T = UITheme
	for _, d in self._dots do
		self._dots_row:remove_child(d)
		d:queue_free()
	end
	self._dots = {}
	if n <= 1 then
		self._dots_row:set_visible(false)
		return
	end
	self._dots_row:set_visible(true)
	for _ = 1, n do
		local d = T.swatch(T.TEXT_2, 6.0, 3)
		d.size_flags_vertical = W.SHRINK_CENTER
		self._dots_row:add_child(d)
		table.insert(self._dots, d)
	end
end

function StoryMoment._paint_dots(self)
	local T = UITheme
	for i, d in self._dots do
		T.set_swatch_color(d, if i == self._at then T.AMBER elseif i < self._at then T.TEXT_2 else T.c(T.TEXT_2, 0.35))
	end
end

--- Sizes the card for the step on screen and puts it at the bottom centre of the safe area.
function StoryMoment.apply_layout(self)
	if not self._card.visible then
		return
	end
	local T = UITheme
	local ctx = self.ctx
	local compact = ctx.compact == true
	local vp, ins = ctx.vp, ctx.insets
	local room = vp.X - ins.x - ins.z - (if compact then 16.0 else 32.0)
	local cw = math.floor(math.min(if compact then StoryMoment.CARD_W_COMPACT else StoryMoment.CARD_W, room))
	local face = if compact then StoryMoment.FACE_COMPACT else StoryMoment.FACE
	StoryCast.call(self._face, "set_size", face)
	self._name:set_font_size(if compact then 14 else 16)
	-- the words' width: the card's less its padding, and the face's room when somebody speaks
	local text_w = cw - 32.0 - (if self._narr then 0.0 else face + 12.0)
	local text = self._line.Text
	local min_fs = math.max(StoryMoment.FONT_MIN, T.min_font_size or 0)
	local fs = math.max(if compact then StoryMoment.FONT_COMPACT else StoryMoment.FONT, min_fs)
	local lines = T.wrapped_lines(text, fs, 500, text_w - 6.0)
	while lines > StoryMoment.LINES and fs > min_fs do
		fs -= 1
		lines = T.wrapped_lines(text, fs, 500, text_w - 6.0)
	end
	local lh = math.ceil(T.line_height(fs) * StoryMoment.LEADING)
	local ts = T.text_size(fs)
	self._line.TextSize = ts
	self._line.LineHeight = math.clamp(lh * T.scale / ts, 1.0, 3.0)
	-- (one line of slack under it: Roblox draws a line only when its whole box fits)
	self._line.Size = UDim2.new(1, 0, 1, ts)
	self._host:set_min_size(Vector2.new(text_w, math.max(1, lines) * lh))
	self._card:set_min_size(Vector2.new(cw, 0))
	self._card:reset_size()
	local sz = self._card:get_combined_minimum_size()
	local x = math.floor(ins.x + (vp.X - ins.x - ins.z - sz.X) * 0.5)
	local y = math.floor(vp.Y - ins.w - sz.Y - (if compact then StoryMoment.BOTTOM_COMPACT else StoryMoment.BOTTOM))
	-- above the HUD's bottom bar when that leaves the map's middle free (a phone's bar is too tall: the
	-- card lies over it, the match waits anyway)
	local bar = if self.bar_top ~= nil then tonumber(self.bar_top()) else nil
	if bar ~= nil and bar < vp.Y - ins.w then
		local above = math.floor(bar - StoryMoment.BAR_GAP - sz.Y)
		if above >= vp.Y * StoryMoment.TOP_SHARE then
			y = math.min(y, above)
		end
	end
	UICtx.move_node(self._card, Vector2.new(x, math.max(ins.y + 8.0, y)))
end

-- ---------------------------------------------------------------------------------------------
-- The ping
-- ---------------------------------------------------------------------------------------------

function StoryMoment._build_ping(self)
	local root = make("Frame", {
		Name = "Ping",
		BackgroundTransparency = 1,
		BorderSizePixel = 0,
		AnchorPoint = Vector2.new(0.5, 0.5),
		Size = UDim2.fromOffset(0, 0),
		Visible = false,
	}, self._ping_l.gui)
	local rings = {}
	for i = 1, 3 do
		local f = make("Frame", {
			Name = "Ring",
			BackgroundTransparency = 1,
			BorderSizePixel = 0,
			AnchorPoint = Vector2.new(0.5, 0.5),
			Position = UDim2.fromScale(0.5, 0.5),
		}, root)
		make("UICorner", { CornerRadius = UDim.new(0.5, 0) }, f)
		local s = make("UIStroke", { Thickness = math.max(2, px(3)), Color = WHITE }, f)
		self._ping_l:_part(s, "Transparency", 0.0)
		table.insert(rings, { f = f, s = s, off = (i - 1) / 3 })
	end
	-- the dot: the colour on a near-black edge (it reads on any map colour)
	local dot = make("Frame", {
		Name = "Dot",
		BorderSizePixel = 0,
		AnchorPoint = Vector2.new(0.5, 0.5),
		Position = UDim2.fromScale(0.5, 0.5),
		BackgroundColor3 = WHITE,
		ZIndex = 3,
	}, root)
	make("UICorner", { CornerRadius = UDim.new(0.5, 0) }, dot)
	make("UIStroke", { Thickness = math.max(2, px(2)), Color = Color3.fromRGB(4, 8, 12) }, dot)
	self._ping_l:_part(dot, "BackgroundTransparency", 0.0)
	self._ping_f = { root = root, rings = rings, dot = dot }
end

--- A ping on `tile` in `color`; `seconds` nil: while the card is up, then PING_S.
function StoryMoment.ping(self, tile: number, color: any, seconds: number?)
	if type(tile) ~= "number" or tile < 0 then
		return
	end
	self:_set_ping({ tile = tile, color = UITheme.color3(color or UITheme.AMBER), left = seconds, t = 0.0 })
end

function StoryMoment._set_ping(self, p: any)
	self._ping = p
	local f = self._ping_f
	if p == nil then
		f.root.Visible = false
		return
	end
	for _, r in f.rings do
		r.s.Color = p.color
	end
	f.dot.BackgroundColor3 = p.color
end

function StoryMoment._step_ping(self, delta: number)
	local p = self._ping
	if p == nil then
		return
	end
	p.t += delta
	if p.left == nil and not self.is_open then
		p.left = StoryMoment.PING_S
	end
	if p.left ~= nil then
		p.left -= delta
		if p.left <= 0.0 then
			self:_set_ping(nil)
			return
		end
	end
	local f = self._ping_f
	local at = self.ctx:tile_screen_pos(p.tile)
	local vp = self.ctx.vp
	if at.X < 0 or at.Y < 0 or vp.X <= 0 or vp.Y <= 0 then
		f.root.Visible = false
		return
	end
	f.root.Visible = true
	f.root.Position = UDim2.fromScale(at.X / vp.X, at.Y / vp.Y)
	-- (the last second: it fades)
	local fade = if p.left ~= nil then math.clamp(p.left, 0, 1) else 1.0
	local dot = px(StoryMoment.PING_DOT * (1.0 + 0.12 * math.sin(p.t * 6.0)))
	f.dot.Size = UDim2.fromOffset(dot, dot)
	self._ping_l:_part(f.dot, "BackgroundTransparency", fade)
	for _, r in f.rings do
		local k = (p.t / StoryMoment.PING_BEAT_S + r.off) % 1.0
		local d = px(StoryMoment.PING_DOT + (StoryMoment.PING_RING - StoryMoment.PING_DOT) * k)
		r.f.Size = UDim2.fromOffset(d, d)
		self._ping_l:_part(r.s, "Transparency", (1.0 - k) * 0.95 * fade)
	end
end

-- ---------------------------------------------------------------------------------------------
-- The effects
-- ---------------------------------------------------------------------------------------------

function StoryMoment._build_fx(self)
	local gui = self._fx_l.gui
	local flash = make("Frame", {
		Name = "Flash",
		BorderSizePixel = 0,
		BackgroundColor3 = WHITE,
		Size = UDim2.fromScale(1, 1),
		Visible = false,
	}, gui)
	self._fx_l:_part(flash, "BackgroundTransparency", 0.0)
	-- the four edges: a colour that fades towards the middle
	local edges = {}
	local specs = {
		{ "Top", Vector2.new(0, 0), 90 },
		{ "Bottom", Vector2.new(0, 1), -90 },
		{ "Left", Vector2.new(0, 0), 0 },
		{ "Right", Vector2.new(1, 0), 180 },
	}
	for _, spec in specs do
		local f = make("Frame", {
			Name = "Edge" .. spec[1],
			BorderSizePixel = 0,
			BackgroundColor3 = WHITE,
			AnchorPoint = spec[2],
			Position = UDim2.fromScale(spec[2].X, spec[2].Y),
			Visible = false,
		}, gui)
		make("UIGradient", {
			Rotation = spec[3],
			Transparency = NumberSequence.new({
				NumberSequenceKeypoint.new(0, 0),
				NumberSequenceKeypoint.new(0.35, 0.55),
				NumberSequenceKeypoint.new(1, 1),
			}),
		}, f)
		self._fx_l:_part(f, "BackgroundTransparency", 0.0)
		table.insert(edges, { f = f, side = spec[1] })
	end
	self._fx_f = { flash = flash, edges = edges }
end

--- Plays effect `name` (Data/Campaign EVENT_FX) over the live map.
function StoryMoment.fx(self, name: string)
	local d = StoryMoment.FX_S[name]
	if d == nil then
		return
	end
	local col = if name == "alarm" then UITheme.color3(UITheme.RED) elseif name == "eraser_charge" then ERASER else WHITE
	for _, e in self._fx_f.edges do
		e.f.BackgroundColor3 = col
	end
	self._fx = { name = name, t = 0.0, d = d }
	if name == "alarm" then
		self.ctx:sfx("alarm", -8.0)
	elseif name == "eraser_charge" then
		self.ctx:sfx("alarm", -14.0)
	else
		self.ctx:sfx("crate_shimmer", -6.0)
	end
	self:_place_edges()
end

function StoryMoment._stop_fx(self)
	self._fx = nil
	self._fx_f.flash.Visible = false
	for _, e in self._fx_f.edges do
		e.f.Visible = false
	end
end

function StoryMoment._place_edges(self)
	local vp = self.ctx.vp
	local depth = px(math.min(vp.X, vp.Y) * StoryMoment.EDGE_SHARE)
	for _, e in self._fx_f.edges do
		local side = e.side
		e.f.Size = if side == "Top" or side == "Bottom" then UDim2.new(1, 0, 0, depth) else UDim2.new(0, depth, 1, 0)
	end
end

function StoryMoment._step_fx(self, delta: number)
	local fx = self._fx
	if fx == nil then
		return
	end
	fx.t += delta
	local t, d = fx.t, fx.d
	if t >= d then
		self:_stop_fx()
		return
	end
	local edge_a = 0.0
	local flash_a = 0.0
	if fx.name == "alarm" then
		-- three red pulses
		edge_a = 0.6 * math.abs(math.sin(math.pi * t / (d / 3)))
	elseif fx.name == "eraser_charge" then
		-- two slow violet swells, the hum
		edge_a = 0.55 * math.sin(math.pi * t / (d / 2)) ^ 2
	else
		-- a white flash, then the ripple's glow at the edges
		flash_a = if t < 0.2 then 0.55 * t / 0.2 else 0.55 * math.max(0, 1 - (t - 0.2) / 1.0)
		edge_a = 0.7 * math.sin(math.pi * math.clamp(t / d, 0, 1))
	end
	local f = self._fx_f
	f.flash.Visible = flash_a > 0.0
	self._fx_l:_part(f.flash, "BackgroundTransparency", flash_a)
	for _, e in f.edges do
		e.f.Visible = edge_a > 0.0
		self._fx_l:_part(e.f, "BackgroundTransparency", edge_a)
	end
end

-- ---------------------------------------------------------------------------------------------
-- Per frame
-- ---------------------------------------------------------------------------------------------

function StoryMoment._process(self, delta: number)
	if self.is_open then
		self._open_t += delta
		self._press_t += delta
		if not self._whole then
			self._typed += delta * StoryMoment.CHARS_PER_S
			if self._typed >= self._total then
				self:_complete()
			else
				self._line.MaxVisibleGraphemes = math.floor(self._typed)
			end
		else
			-- the line is whole: "Tap to continue" breathes
			self._pulse_t += delta
			self._hint:set_modulate_a(0.6 + 0.4 * math.sin(self._pulse_t * 4.2 - 1.2))
		end
	end
	self:_step_ping(delta)
	self:_step_fx(delta)
end

--- "card 2/3 typing | ping 123 2.1s | fx alarm 0.8s" (the dev command `event`)
function StoryMoment.status(self): string
	local parts = {}
	if self.is_open then
		table.insert(parts, string.format("card %d/%d %s", self._at, #self._steps, if self._whole then "whole" else "typing"))
	end
	local p = self._ping
	if p ~= nil then
		table.insert(parts, string.format("ping %d %s", p.tile, if p.left ~= nil then string.format("%.1fs", p.left) else "held"))
	end
	if self._fx ~= nil then
		table.insert(parts, string.format("fx %s %.1fs", self._fx.name, self._fx.t))
	end
	return if #parts > 0 then table.concat(parts, " | ") else "idle"
end

return StoryMoment
