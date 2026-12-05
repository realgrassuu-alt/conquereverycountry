--!nonstrict
-- Port of scripts/ui/title_screen.gd (UITitleScreen)
-- Title screen over the live attract-mode globe: AIRFRONT wordmark, Play Solo with difficulty
-- chips, Multiplayer with live server status, How to Play, credits. Also shows the "joining
-- multiplayer" queue card while a match is being prepared.
--
-- This fork (2026-12-03): the title is a home hub (_build_hub): a list of public matches on the left,
-- PLAY and CAMPAIGN in the middle, a bottom bar of tiles, Stars and passport chips top right, the party
-- on the right. Upstream's art buttons are kept hidden (_old_art).
--
-- Also defines GradientText (the wordmark / game-over headline): per-glyph Rubik Heavy with letter
-- spacing, the WORD_SHADER vertical gradient, the diagonal shine sweep and the fat drop shadow.
-- Roblox caps TextSize at 100, so glyphs render at a smaller TextSize under a UIScale.

local UITheme = require("./UITheme")
local W = require("./Widgets")
local GlassPanel = require("./GlassPanel")
local UIMaps = require("./UIMaps")
local UICtx = require("./UICtx")
local CrateButton = require("./CrateButton")
local ArsenalButton = require("./ArsenalButton")
local StarterButton = require("./StarterButton")
local GeneralButton = require("./GeneralButton")
local ShopButton = require("./ShopButton")
local PartyPanel = require("./PartyPanel")
local ProgressStore = require("./ProgressStore")
local DailyStore = require("./DailyStore") -- (round 4) the Daily tile's count
local Signal = UITheme.core("Signal")

local IS_ROBLOX = typeof(game) == "Instance"
local _data: { [string]: any } = {}
--- A shared Data module by name, or nil when this build has none (the hub reads the Passport's and the
--- Campaign's numbers when they are there).
local function data_opt(name: string): any
	local got = _data[name]
	if got == nil then
		local ok, m = pcall(function()
			if IS_ROBLOX then
				local d = (game :: any):GetService("ReplicatedStorage"):WaitForChild("Airfront").Data
				local mod = d:FindFirstChild(name)
				return if mod ~= nil then (require :: any)(mod) else nil
			end
			return (require :: any)("../../shared/Data/" .. name)
		end)
		got = if ok and type(m) == "table" then m else false
		_data[name] = got
	end
	return if got == false then nil else got
end

local function commas(n: number): string
	local t = tostring(math.floor(math.abs(n) + 0.5))
	local out = string.reverse((string.gsub(string.reverse(t), "(%d%d%d)", "%1,")))
	return if string.sub(out, 1, 1) == "," then string.sub(out, 2) else out
end

local TitleScreen = W.class(W.Control)

-- =============================================================================================
-- GradientText
-- =============================================================================================

local GradientText = W.class(W.Control)
TitleScreen.GradientText = GradientText
--- The original's desktop top-left reserve for the wordmark (Airship chat panel; ui_layout_probe.gd).
TitleScreen.DESKTOP_WORD_RESERVE = 440.0
--- The wordmark is at most this share of the screen's width: the width the old name had ("ROWORLD",
--- since 2026-10-25, is wider than "ROFRONT" and reached under the Arsenal and crate buttons, top right).
TitleScreen.WORD_MAX_W = 0.35
--- The credits line under the dock (desktop, phones). It points at the help window by its top-bar name
--- (2026-10-25: "See Help & Credits" instead of "see How to play"; 2026-10-26: no map credit, the World
--- map is RoWorld's own, made from public-domain data).
TitleScreen.CREDITS = "© OpenFront and Contributors  ·  Music by Rodrigo Flores  ·  "
	.. "GNU AGPL v3, no warranty: See Help & Credits"
TitleScreen.CREDITS_SHORT = "© OpenFront and Contributors  ·  Music: Rodrigo Flores  ·  GNU AGPL v3"

local SHINE_HALF = 70.0 -- smoothstep(0, 70, |x - sweep - (y - y0) * 0.35|)

function GradientText.new(text: string, px: number, weight: number?)
	local self = setmetatable({}, GradientText.__mt)
	W.Control._init(self)
	self:set_mouse_filter(W.MOUSE_IGNORE)
	self.text = text
	self.px = px
	self.weight = weight or 900
	--- (this fork) the face the word is drawn in: the display face (Titillium Web), technical and crisp
	self.face = "display"
	self.spacing = 0
	self.top_color = Color3.new(1, 1, 1)
	self.bottom_color = Color3.new(1.0, 0.8, 0.52)
	self.y0 = 0.0 -- gradient start (logical px from the top of the line)
	self.span = 100.0
	self.sweep = -10000.0 -- shine centre x (logical px), off by default
	self.shine = 0.4
	self.shadow = { color = Color3.new(0.0, 0.02, 0.08), alpha = 0.55, offset_y = 6, outline = 14 }
	local canvas = UICtx.canvas(self.gui, "Word")
	canvas.ZIndex = 1
	self._canvas = canvas
	local inner = UICtx.frame(canvas)
	inner.Name = "Inner"
	self._inner = inner
	self._inner_scale = UICtx.make("UIScale", { Scale = 1 }, inner)
	self._glyphs = {}
	self._ts = 1
	self:_rebuild()
	return self
end

--- Roblox TextSize used for the glyphs and the extra scale to reach the Godot font size.
function GradientText._sizes(self): (number, number)
	local F = UITheme.FACES[self.face] or UITheme.FACES.body
	local want = self.px * F.ts_em
	local ts = math.clamp(math.floor(want + 0.5), 1, 100)
	return ts, want / ts
end

--- (this fork) How far down (logical px) a glyph box sits so the face's baseline lands where the
--- line's layout puts it (ASCENT_EM of the font size from the line's top).
function GradientText._dy(self): number
	local F = UITheme.FACES[self.face] or UITheme.FACES.body
	return self.px * UITheme.ASCENT_EM - F.baseline * self.px * F.ts_em
end

function GradientText._rebuild(self)
	for _, g in ipairs(self._glyphs) do
		for _, inst in ipairs({ g.shadow, g.text, g.shine, g.shadow_stroke }) do
			self:_drop_part(inst)
		end
		g.shadow:Destroy()
		g.text:Destroy()
		g.shine:Destroy()
	end
	table.clear(self._glyphs)
	local ts = self:_sizes()
	self._ts = ts
	for _, cp in utf8.codes(self.text) do
		local ch = utf8.char(cp)
		local function lab(z: number): TextLabel
			return UICtx.make("TextLabel", {
				BackgroundTransparency = 1,
				Text = ch,
				FontFace = UITheme.face_font(self.weight, self.face),
				TextSize = ts,
				TextColor3 = Color3.new(1, 1, 1),
				TextXAlignment = Enum.TextXAlignment.Left,
				TextYAlignment = Enum.TextYAlignment.Top,
				ZIndex = z,
			}, self._inner)
		end
		local g = { ch = ch, shadow = lab(1), text = lab(2), shine = lab(3) }
		local sst = UICtx.make("UIStroke", { Thickness = 1, LineJoinMode = Enum.LineJoinMode.Round }, g.shadow)
		g.shadow_stroke = sst
		-- Register as parts so the node's modulate (fades) reaches them.
		self:_part(g.text, "TextTransparency", 1.0)
		self:_part(g.shine, "TextTransparency", 1.0)
		self:_part(g.shadow, "TextTransparency", self.shadow.alpha)
		self:_part(sst, "Transparency", self.shadow.alpha)
		g.grad = UICtx.make("UIGradient", { Rotation = 90 }, g.text)
		g.shine_grad = UICtx.make("UIGradient", {}, g.shine)
		table.insert(self._glyphs, g)
	end
	self:update_minimum_size()
	self:_redraw()
end

function GradientText.set_text(self, t: string)
	if t == self.text then
		return
	end
	self.text = t
	self:_rebuild()
end

function GradientText.set_px(self, px: number)
	if px == self.px then
		return
	end
	self.px = px
	local ts = self:_sizes()
	if ts ~= self._ts then
		self:_rebuild()
	else
		self:update_minimum_size()
		self:_redraw()
	end
end

function GradientText.set_colors(self, top: Color3, bottom: Color3)
	self.top_color = top
	self.bottom_color = bottom
	self:_redraw()
end

--- Glyph pen positions in logical px (kerning of the whole string, + spacing after each glyph).
function GradientText._pens(self): ({ number }, number)
	local ts, k = self:_sizes()
	local xs = {}
	local prefix = ""
	local n = 0
	for _, cp in utf8.codes(self.text) do
		n += 1
		table.insert(xs, UITheme.measure_px(prefix, ts, self.weight, self.face) * k + (n - 1) * self.spacing)
		prefix ..= utf8.char(cp)
	end
	local total = UITheme.measure_px(self.text, ts, self.weight, self.face) * k + n * self.spacing
	return xs, total
end

function GradientText._get_minimum_size(self): Vector2
	local _, total = self:_pens()
	return Vector2.new(math.ceil(total), self.px * UITheme.LINE_EM)
end

function GradientText._on_geometry(self)
	self:_redraw()
end

function GradientText._restyle(self)
	self:_redraw()
end

local function clamp01(x: number): number
	return math.clamp(x, 0, 1)
end

function GradientText._redraw(self)
	local canvas = self._canvas
	canvas.Size = UDim2.fromOffset(self.size.X, self.size.Y);
	(canvas:FindFirstChild("Scale") :: UIScale).Scale = UITheme.scale
	local ts, k = self:_sizes()
	self._inner_scale.Scale = k
	local line_h = self.px * UITheme.LINE_EM
	local xs, total = self:_pens()
	-- Centre the word horizontally in the node (Label HORIZONTAL_ALIGNMENT_CENTER).
	local x0 = math.floor((self.size.X - total) * 0.5 + 0.5)
	-- Vertical gradient from y0 to y0 + span (WORD_SHADER): keypoints in the glyph's own [0, 1].
	local a = clamp01(self.y0 / line_h)
	local b = clamp01((self.y0 + self.span) / line_h)
	if b <= a then
		b = math.min(1, a + 0.001)
	end
	local cseq = ColorSequence.new({
		ColorSequenceKeypoint.new(0, self.top_color),
		ColorSequenceKeypoint.new(a, self.top_color),
		ColorSequenceKeypoint.new(b, self.bottom_color),
		ColorSequenceKeypoint.new(1, self.bottom_color),
	})
	local sh = self.shadow
	for i, g in ipairs(self._glyphs) do
		local gx = x0 + xs[i]
		local next_x = if i < #self._glyphs then x0 + xs[i + 1] - self.spacing else x0 + total - self.spacing
		local gw = math.max(1, next_x - gx)
		-- Inner units: logical / k.
		local ix, iw, ih = gx / k, gw / k + ts * 0.3, ts
		local iy = self:_dy() / k
		for _, lab in ipairs({ g.text, g.shadow, g.shine }) do
			lab.Position = UDim2.fromOffset(ix, iy)
			lab.Size = UDim2.fromOffset(iw, ih)
		end
		g.grad.Color = cseq
		-- Shadow: offset down, expanded by an outline (Godot shadow_outline_size).
		g.shadow.Position = UDim2.fromOffset(ix, iy + sh.offset_y / k)
		g.shadow.TextColor3 = sh.color
		self:_part(g.shadow, "TextTransparency", sh.alpha)
		g.shadow_stroke.Color = sh.color
		g.shadow_stroke.Thickness = math.max(0, sh.outline * 0.5 / k)
		self:_part(g.shadow_stroke, "Transparency", sh.alpha)
		-- Shine band: + shine * (1 - smoothstep(0, 70, |x - sweep - (y - y0) * 0.35|)), drawn as a
		-- white copy whose transparency gradient is that band in this glyph's box (rotated by the
		-- 0.35 shear converted to the box's aspect).
		local rel = self.sweep - gx -- band centre at the glyph's y0 row, in glyph logical px
		if rel < -SHINE_HALF - gw - line_h or rel > gw + SHINE_HALF + line_h then
			g.shine.Visible = false
		else
			g.shine.Visible = true
			local W_px, H_px = iw * k, ih * k
			-- isolines x - 0.35 y = c  ->  gradient axis along (1, -0.35) in px; in UV space the
			-- direction becomes (1 / W, -0.35 / H) scaled by the box: angle = atan2(-0.35 H, W)...
			local ang = math.deg(math.atan2(-0.35 * H_px, W_px))
			g.shine_grad.Rotation = ang
			-- Distance along the gradient axis per unit t: project the box onto the axis.
			local c, s = math.cos(math.rad(ang)), math.sin(math.rad(ang))
			local L = math.abs(W_px * c) + math.abs(H_px * s) -- px spanned by t = 0..1
			local half_t = SHINE_HALF / math.max(L, 1) * math.sqrt(1 + 0.35 * 0.35)
			-- centre of the band: pixel (rel + y0*0.35 ... ) -> t of the band line through (rel, y0)
			local px_c = rel + 0.35 * self.y0
			local tc = 0.5 + ((px_c - W_px * 0.5) * c + (0 - H_px * 0.5) * s) / L
			local pts = {}
			local function kp(t: number, v: number)
				if t > 0.0005 and t < 0.9995 then
					table.insert(pts, NumberSequenceKeypoint.new(t, v))
				end
			end
			table.insert(pts, NumberSequenceKeypoint.new(0, 1))
			for j = -4, 4 do
				local d = j / 4 -- -1..1 of the half width
				local sm = 1
					- (function(x)
						local u = clamp01(x)
						return u * u * (3 - 2 * u)
					end)(math.abs(d))
				kp(tc + d * half_t, 1 - self.shine * sm)
			end
			table.insert(pts, NumberSequenceKeypoint.new(1, 1))
			table.sort(pts, function(p, q)
				return p.Time < q.Time
			end)
			-- NumberSequence needs strictly increasing times.
			local clean = {}
			local last = -1
			for _, p in ipairs(pts) do
				if p.Time > last + 1e-4 then
					table.insert(clean, p)
					last = p.Time
				end
			end
			if clean[#clean].Time < 1 then
				table.insert(clean, NumberSequenceKeypoint.new(1, 1))
			end
			g.shine_grad.Transparency = NumberSequence.new(clean)
		end
	end
end

-- =============================================================================================
-- Title screen
-- =============================================================================================

--- A lobby card goes when its countdown here reaches this (the server closes joins at
--- LobbyRules.JOIN_CLOSE_S = 6 s; the card's whole seconds round up).
TitleScreen.JOIN_CLOSE_S = 5
TitleScreen.DIFFS = { [0] = "Relaxed", "Standard", "Brutal" }
TitleScreen.DIFF_BLURB = {
	[0] = "Gentle AI: slower growth and a long early peace.",
	"A fair fight: nations respect a short early peace.",
	"Aggressive AI that grows fast and hunts you early.",
}

-- (upstream: a near-black navy, 0.01 0.015 0.05. This fork's title is a shade of the sea and lets more
-- of the bright map through: see _build_backdrop.)
local INK = Color3.new(0.01, 0.045, 0.1)

--- Full-rect image node (radial gradient textures), alpha follows modulate.
local function image_node(image: string, color: Color3?, alpha: number?)
	local g = Instance.new("ImageLabel")
	g.BackgroundTransparency = 1
	g.BorderSizePixel = 0
	g.ScaleType = Enum.ScaleType.Stretch
	g.Image = image or ""
	g.ImageColor3 = color or Color3.new(1, 1, 1)
	local n = W.wrap(g)
	n:set_mouse_filter(W.MOUSE_IGNORE)
	n:_part(g, "ImageTransparency", alpha or 1.0)
	return n
end

--- Full-rect vertical gradient node: colour c, alpha keypoints {t, a}.
local function vgrad_node(c: Color3, keys: { { number } })
	local g = Instance.new("Frame")
	g.BorderSizePixel = 0
	g.BackgroundColor3 = c
	local seq = {}
	for _, kpt in ipairs(keys) do
		table.insert(seq, NumberSequenceKeypoint.new(kpt[1], 1 - kpt[2]))
	end
	UICtx.make("UIGradient", { Rotation = 90, Transparency = NumberSequence.new(seq) }, g)
	local n = W.wrap(g)
	n:set_mouse_filter(W.MOUSE_IGNORE)
	n:_part(g, "BackgroundTransparency", 1.0)
	return n
end

--- Horizontal amber hairline fading to one side (tag lines).
local function tag_line(flip: boolean)
	local g = Instance.new("Frame")
	g.BorderSizePixel = 0
	g.BackgroundColor3 = UITheme.AMBER
	local seq = if flip
		then NumberSequence.new({ NumberSequenceKeypoint.new(0, 1 - 0.85), NumberSequenceKeypoint.new(1, 1) })
		else NumberSequence.new({ NumberSequenceKeypoint.new(0, 1), NumberSequenceKeypoint.new(1, 1 - 0.85) })
	UICtx.make("UIGradient", { Transparency = seq }, g)
	local n = W.wrap(g)
	n:set_mouse_filter(W.MOUSE_IGNORE)
	n:_part(g, "BackgroundTransparency", 1.0)
	n:set_min_size(Vector2.new(72, 2))
	n.size_flags_vertical = W.SHRINK_CENTER
	return n
end

function TitleScreen.new(c: any)
	local self = setmetatable({}, TitleScreen.__mt)
	W.Control._init(self)
	self.ctx = c
	self.play_solo = Signal.new()
	--- the map button: UIRoot opens the map picker
	self.pick_map = Signal.new()
	self.play_multi = Signal.new()
	self.show_help = Signal.new()
	self.leave_queue = Signal.new()
	--- the waiting room's vote-to-start toggle
	self.vote_start = Signal.new()
	--- (lobby_id) a public lobby card was clicked
	self.join_lobby = Signal.new()
	--- (mode) Quick Play: a seat in the soonest public match of that kind ("ffa" | "team")
	self.join_public = Signal.new()
	--- Quick Play: leave the line
	self.leave_line = Signal.new()
	--- the crate button (top right): UIRoot opens the Locker
	self.open_locker = Signal.new()
	self.open_arsenal = Signal.new()
	--- the starter pack's button (under the pair, while its offer runs): UIRoot opens the offer
	self.open_starter = Signal.new()
	self.open_shop = Signal.new()
	--- RoWorld General's button (Data/Subscription): UIRoot opens its window
	self.open_general = Signal.new()
	--- (action, user_id?) the party panel (Session.party_action)
	self.party_action = Signal.new()
	--- (this fork's home hub) the bottom bar's Passport and Themes tiles, and the Campaign button:
	--- UIRoot opens the windows
	self.open_passport = Signal.new()
	self.open_themes = Signal.new()
	self.open_campaign = Signal.new()
	--- (round 4) the bottom bar's Daily tile: UIRoot opens the Daily window
	self.open_daily = Signal.new()
	self.difficulty =
		math.clamp(tonumber(c:setting("difficulty", UICtx.DEFAULT_DIFFICULTY)) or UICtx.DEFAULT_DIFFICULTY, 0, 2)
	self._dock_compact = -1
	self._sweep_t = -1.0
	self._lobby = {}
	self._lobby_msec = 0
	self._lobbies = nil :: { any }?
	self._lobbies_msec = 0
	self._joining = nil :: string?
	self._joining_msec = 0
	--- the kinds of public match the hub offers (nil: not said yet)
	self._kinds = nil :: { string }?
	--- Quick Play (Session.public): asking / in line / on the way, and since when (UICtx.msec)
	self._public = { state = "idle" } :: { [string]: any }
	self._public_msec = 0
	self._public_since = 0
	self._accum = 0.0
	self._dot_t = 0.0
	self._tick_sec = -1
	self._hide_tween = nil
	self._chips = {}
	self:set_mouse_filter(W.MOUSE_IGNORE)
	self:set_anchors_and_offsets_preset(W.PRESET_FULL_RECT)
	self:_build_backdrop()
	self:_build_head()
	self:_build_dock()
	self:_build_queue()
	self:_build_solo_menu()
	self:_build_hub()
	-- credits: the copyright notice the code's licence asks to keep visible, Rodrigo Flores'
	-- soundtrack (Orchestral Ambients) and the licence (2026-10-25: the full
	-- notices are in How to play, HelpOverlay.LEGAL); phones get the short line (apply_layout)
	self._credits = UITheme.label(
		TitleScreen.CREDITS,
		11,
		500,
		UITheme.c(UITheme.TEXT_3, 0.85),
		1
	)
	self._credits:set_alignment(W.ALIGN_CENTER)
	self:add_child(self._credits)
	-- Upstream's three art buttons, top right: the crate chest, the Arsenal shield with the Stars badge,
	-- the flag shop. This fork's home hub does their jobs with the bottom bar's tiles and the Stars chip
	-- (_build_hub), so the buttons are not shown. They live on in a hidden holder because UIRoot binds the
	-- session to them and the hub reads what they work out (a crate waiting, today's flags, the NEW
	-- sticker): _refresh_hub.
	self._old_art = W.Control.new()
	self._old_art:set_mouse_filter(W.MOUSE_IGNORE)
	self._old_art:set_visible(false)
	self:add_child(self._old_art)
	self._crate_btn = CrateButton.new(c)
	self._crate_btn.pressed:Connect(function()
		self.open_locker:Fire()
	end)
	self._old_art:add_child(self._crate_btn)
	self._arsenal_btn = ArsenalButton.new(c)
	self._arsenal_btn.pressed:Connect(function()
		self.open_arsenal:Fire()
	end)
	self._old_art:add_child(self._arsenal_btn)
	self._shop_btn = ShopButton.new(c)
	self._shop_btn.host = self -- (this fork, perf: it idles while the title is hidden)
	self._shop_btn.pressed:Connect(function()
		self.open_shop:Fire()
	end)
	self._old_art:add_child(self._shop_btn)
	-- top right under the chips, while the starter pack's offer runs (Data/Starter)
	self._starter_btn = StarterButton.new(c)
	self._starter_btn.pressed:Connect(function()
		self.open_starter:Fire()
	end)
	self:add_child(self._starter_btn)
	-- and RoWorld General's (Data/Subscription; 2026-10-27), once the subscription exists
	self._general_btn = GeneralButton.new(c)
	self._general_btn.pressed:Connect(function()
		self.open_general:Fire()
	end)
	self:add_child(self._general_btn)
	-- the party (team games on: staging only for now; hidden until the server sends one)
	self._party = PartyPanel.new(c)
	self._party.on_action = function(action: string, uid: number?)
		self.party_action:Fire(action, uid)
	end
	self:add_child(self._party)
	--- in a party, and whether this player leads it (only the leader picks a public match)
	self._in_party = false
	self._party_leader = true
	self:set_process(true)
	return self
end

--- The player's party (server/Party.state), or nil (parties are off).
function TitleScreen.set_party(self, st: any)
	self._party:set_state(st)
	local n = if type(st) == "table" and type(st.members) == "table" then #st.members else 0
	self._in_party = n >= 2
	self._party_leader = not self._in_party or st.leader == true
	self:_refresh_mp()
end

function TitleScreen._build_backdrop(self)
	local S = UICtx.shapes()
	-- (upstream's backdrop: vignette 1.0, bottom shade to 0.8, top shade 0.92 / 0.6 in near-black navy.
	-- Lighter here, so the title shows the sunny map it is played on instead of a night scene.)
	self._vignette = image_node(S.title_vignette, INK, 0.7)
	self._vignette:set_anchors_and_offsets_preset(W.PRESET_FULL_RECT)
	self:add_child(self._vignette)
	self._bottom_shade = vgrad_node(INK, { { 0, 0.0 }, { 1, 0.62 } })
	self._bottom_shade:set_anchors(0, 0.5, 1, 1)
	self:add_child(self._bottom_shade)
	self._top_shade = vgrad_node(INK, { { 0, 0.8 }, { 0.55, 0.42 }, { 1, 0.0 } })
	self._top_shade:set_anchors(0, 0, 1, 0.5)
	self:add_child(self._top_shade)
	self._fade = W.ColorRect.new(UITheme.rgba(0.005, 0.008, 0.03, 0.72))
	self._fade:set_mouse_filter(W.MOUSE_IGNORE)
	self._fade:set_anchors_and_offsets_preset(W.PRESET_FULL_RECT)
	self._fade:set_modulate_a(0.0)
	self:add_child(self._fade)
end

function TitleScreen._build_head(self)
	local S = UICtx.shapes()
	self._head = UITheme.vbox(0)
	self._head:set_alignment(W.ALIGN_CENTER)
	self:add_child(self._head)
	self._emblem = UITheme.icon_rect("app_icon", 64.0, Color3.new(1, 1, 1))
	self._emblem.size_flags_horizontal = W.SHRINK_CENTER
	self._head:add_child(self._emblem)
	-- Warm glow behind the wordmark (placed after the shades, before the fade).
	self._glow = image_node(S.title_glow, Color3.new(1, 1, 1), 1.0)
	self:add_child(self._glow)
	self:move_child(self._glow, 3)

	-- This fork's name, CONQUER EVERY COUNTRY, as a two-line wordmark: the first line has upstream's
	-- seven letters, so every fit rule in apply_layout still measures the same thing; the second
	-- line follows it at WORD2_K of its size (_size_word).
	local word = GradientText.new("CONQUER", 120, 900)
	word.spacing = 14
	word.shadow = { color = Color3.new(0.0, 0.03, 0.05), alpha = 0.5, offset_y = 3, outline = 4 }
	-- (upstream: white to peach on a warm glow. Here: white to pale sky over the green second line.)
	word:set_colors(UITheme.TITLE_TOP, UITheme.TITLE_BOTTOM)
	word.size_flags_horizontal = W.SHRINK_CENTER
	self._word = word
	self._head:add_child(word)
	local word2 = GradientText.new("EVERY COUNTRY", 56, 900)
	word2.spacing = 8
	word2.shadow = { color = Color3.new(0.0, 0.03, 0.05), alpha = 0.5, offset_y = 2, outline = 3 }
	word2:set_colors(UITheme.TITLE2_TOP, UITheme.TITLE2_BOTTOM)
	word2.size_flags_horizontal = W.SHRINK_CENTER
	self._word2 = word2
	self._head:add_child(word2)

	self._tag_row = UITheme.hbox(16)
	self._tag_row:set_alignment(W.ALIGN_CENTER)
	self._tag_l = tag_line(false)
	self._tag_r = tag_line(true)
	self._tag = UITheme.label("On the real world map", 16, 700, Color3.new(0.86, 0.89, 0.97), 1)
	self._tag_row:add_child(self._tag_l)
	self._tag_row:add_child(self._tag)
	self._tag_row:add_child(self._tag_r)
	self._head:add_child(self._tag_row)
end

function TitleScreen._build_dock(self)
	local ctx = self.ctx
	self._dock = GlassPanel.new(20.0, 18.0, 18, true, 28)
	self:add_child(self._dock)
	local v = UITheme.vbox(12)
	self._dock_v = v
	self._dock:add_child(v)
	self._greet = UITheme.label("", 13, 500, UITheme.TEXT_2)
	self._greet:set_alignment(W.ALIGN_CENTER)

	-- One big PLAY, with what it starts written under the word (upstream: "PLAY SOLO"). It opens the solo
	-- menu (map, difficulty, START).
	self._solo = W.Button.new("", "PrimaryButton")
	self._solo:set_min_size(Vector2.new(0, 74))
	self._solo.pressed:Connect(function()
		self:open_solo_menu()
	end)
	do
		local mm = W.Margin.new()
		mm:set_mouse_filter(W.MOUSE_IGNORE)
		mm:set_anchors_and_offsets_preset(W.PRESET_FULL_RECT)
		self._solo:add_child(mm)
		local row = UITheme.hbox(12)
		row:set_alignment(W.ALIGN_CENTER)
		mm:add_child(row)
		local ic = UITheme.icon_rect("play", 22.0, UITheme.INK)
		ic.size_flags_vertical = W.SHRINK_CENTER
		self._play_icon = ic
		row:add_child(ic)
		local col = UITheme.vbox(0)
		col.size_flags_vertical = W.SHRINK_CENTER
		self._play_l = UITheme.label("Play", 28, 900, UITheme.INK, 1)
		col:add_child(self._play_l)
		self._play_sub = UITheme.label("Solo  ·  World", 12, 700, UITheme.c(UITheme.INK, 0.78))
		col:add_child(self._play_sub)
		row:add_child(col)
	end

	-- the solo map (from the map list; UIRoot.set_map_name keeps the label current)
	local mb = UITheme.button("", "GlassButton", "globe", 42.0)
	mb.alignment = W.ALIGN_LEFT
	mb:set_font_size(14)
	mb.pressed:Connect(function()
		self.pick_map:Fire()
	end)
	self._map_btn = mb
	self:set_map_name("World")

	local dr = UITheme.hbox(8)
	self._diff_row = dr
	self._diff_caption = UITheme.caption("Difficulty")
	self._diff_caption.size_flags_vertical = W.SHRINK_CENTER
	self._diff_caption:set_min_size(Vector2.new(84, 0))
	dr:add_child(self._diff_caption)
	for i = 0, 2 do
		local chip = UITheme.button(TitleScreen.DIFFS[i], "ChipButton", "", 34.0)
		chip.toggle_mode = true
		chip.size_flags_horizontal = W.EXPAND_FILL
		chip:set_pressed_no_signal(i == self.difficulty)
		chip.pressed:Connect(function()
			-- ButtonGroup: exactly one chip stays pressed.
			self.difficulty = i
			for j, ch in ipairs(self._chips) do
				ch:set_pressed_no_signal(j - 1 == i)
			end
			ctx:set_setting("difficulty", i)
			self:_refresh_diff()
		end)
		table.insert(self._chips, chip)
		dr:add_child(chip)
	end
	self._diff_desc = UITheme.label("", 12, 500, UITheme.TEXT_2)
	self._diff_desc:set_alignment(W.ALIGN_CENTER)
	self._diff_desc:set_autowrap(true)
	self._diff_desc:set_min_size(Vector2.new(360, 0))
	self:_refresh_diff()
	-- public-match cards (Quick Play): one per kind; before the list arrives the first card shows the
	-- server status.
	-- (three cards, one per kind of public match, 2026-10-19: the world map is always open; and the
	-- title screen's spectating was no longer needed, so the live match card, its eye button and
	-- WATCH LIVE went)
	local c1 = self:_lobby_card(1)
	self._cards = { c1, self:_lobby_card(2), self:_lobby_card(3) }
	local mp = c1.btn
	self._mp = mp
	self._mp_title = c1.title
	self._mp_dot = c1.dot
	self._mp_status = c1.status
	self._mp_join = c1.pill
	self._mp_join_l = c1.pill_l
	self._mp_content = c1.content
	self._mp2 = self._cards[2].btn
	self._mp3 = self._cards[3].btn
	self._mp3:set_visible(false)

	self._help = UITheme.button("", "GlassButton", "help", 58.0)
	self._help.icon_alignment = W.ALIGN_CENTER
	self._help.pressed:Connect(function()
		self.show_help:Fire()
	end)
	-- (where these go: _reflow_dock; the list of what it moves is made in _build_hub)
end

-- ---------------------------------------------------------------------------------------------
-- The home hub (this fork)
-- ---------------------------------------------------------------------------------------------

--- This fork's title is a home hub, not upstream's one stacked card (the owner, 2026-12-03: "make the UI
--- actually a little different", and picked the "Home hub" layout from three):
---   left        PUBLIC MATCHES: the Quick Play cards as a list
---   centre      PLAY (the solo menu) over CAMPAIGN, standing on the bottom bar
---   bottom      a bar of tiles: Arsenal, Crates, Flags, Passport, Themes
---   top right   chips: the Stars balance and the passport's stamp count
---   right       the party (PartyPanel.place)
--- Phones: one panel at the bottom, the three cards in a row over [3 tiles | PLAY | 3 tiles].
--- (Upstream: a dock card in the middle holding everything, the party on the left, and big art buttons
--- top right for the Arsenal, the crates and the flag shop.)
function TitleScreen._build_hub(self)
	local T = UITheme
	-- left: the public matches
	self._pub = GlassPanel.new(14.0, 12.0, 16, true, 24)
	self:add_child(self._pub)
	self._pub_list = T.vbox(8)
	self._pub:add_child(self._pub_list)
	local ph = T.hbox(8)
	local pic = T.icon_rect("users", 16.0, T.CYAN)
	pic.size_flags_vertical = W.SHRINK_CENTER
	ph:add_child(pic)
	local pl = T.label("Public matches", 14, 800, T.TEXT, 0)
	pl.size_flags_horizontal = W.EXPAND_FILL
	pl.size_flags_vertical = W.SHRINK_CENTER
	ph:add_child(pl)
	self._pub_head = ph

	-- centre, under PLAY: the story campaign (Data/Campaign; its window is UI/Campaign)
	local cb = W.Button.new("", "GlassButton")
	cb:set_min_size(Vector2.new(0, 58))
	cb.size_flags_horizontal = W.EXPAND_FILL
	cb.pressed:Connect(function()
		self.open_campaign:Fire()
	end)
	local cm = W.Margin.new()
	cm:set_mouse_filter(W.MOUSE_IGNORE)
	cm:set_anchors_and_offsets_preset(W.PRESET_FULL_RECT)
	cm:add_theme_constant_override("margin_left", 14)
	cm:add_theme_constant_override("margin_right", 12)
	cb:add_child(cm)
	local chb = T.hbox(12)
	cm:add_child(chb)
	local ci = T.icon_rect("target", 24.0, T.AMBER)
	ci.size_flags_vertical = W.SHRINK_CENTER
	chb:add_child(ci)
	local cv = T.vbox(1)
	cv.size_flags_vertical = W.SHRINK_CENTER
	cv.size_flags_horizontal = W.EXPAND_FILL
	self._camp_title = T.label("Campaign", 16, 800, T.TEXT, 0)
	cv:add_child(self._camp_title)
	self._camp_status = T.label("Story missions", 12, 500, T.TEXT_2)
	self._camp_status.text_overrun_behavior = W.OVERRUN_ELLIPSIS
	self._camp_status.clip_text = true
	self._camp_status.size_flags_horizontal = W.EXPAND_FILL
	self._camp_status:set_min_size(Vector2.new(60, 0))
	cv:add_child(self._camp_status)
	chb:add_child(cv)
	local cp = W.Panel.new()
	cp:set_mouse_filter(W.MOUSE_IGNORE)
	cp.size_flags_vertical = W.SHRINK_CENTER
	cp:add_theme_stylebox_override("panel", T.flat(T.c(T.GOLD, 0.14), 999, T.c(T.GOLD, 0.5), 1, 10.0, 3.0))
	local cph = T.hbox(4)
	local cps = T.icon_rect("star", 12.0, T.GOLD)
	cps.size_flags_vertical = W.SHRINK_CENTER
	cph:add_child(cps)
	self._camp_pill_l = T.label("0", 11, 800, T.GOLD, 1)
	cph:add_child(self._camp_pill_l)
	cp:add_child(cph)
	self._camp_pill = cp
	chb:add_child(cp)
	self._camp = cb

	-- bottom: the bar
	self._nav = GlassPanel.new(8.0, 6.0, 16, true, 20)
	self:add_child(self._nav)
	self._nav_row = T.hbox(4)
	self._nav:add_child(self._nav_row)
	self._tiles = {}
	self._tile_list = {}
	-- (round 4) the daily challenges and the login streak (UI/DailyWindow): first, its red count says
	-- something waits to be claimed
	self:_nav_tile("daily", "clock", T.AMBER, "Daily", function()
		self.open_daily:Fire()
	end)
	self:_nav_tile("arsenal", "arsenal", T.GOLD, "Arsenal", function()
		self.open_arsenal:Fire()
	end)
	self:_nav_tile("crates", "crate", T.ORANGE, "Crates", function()
		self.open_locker:Fire()
	end)
	self:_nav_tile("flags", "crown", T.ORANGE, "Flags", function()
		self.open_shop:Fire()
	end)
	-- (phones only: there the campaign is a tile beside PLAY)
	self:_nav_tile("campaign", "target", T.AMBER, "Story", function()
		self.open_campaign:Fire()
	end)
	self:_nav_tile("passport", "globe", T.CYAN, "Passport", function()
		self.open_passport:Fire()
	end)
	self:_nav_tile("themes", "layers", T.VIOLET, "Themes", function()
		self.open_themes:Fire()
	end)

	-- top right: what the player has
	self._chips_row = T.hbox(8)
	self:add_child(self._chips_row)
	self._stars_chip = self:_hub_chip("star", T.GOLD, function()
		self.open_arsenal:Fire()
	end)
	self._stamps_chip = self:_hub_chip("globe", T.CYAN, function()
		self.open_passport:Fire()
	end)
	self._chips_row:add_child(self._stars_chip.btn)
	self._chips_row:add_child(self._stamps_chip.btn)
	self:_chip_text(self._stars_chip, "0")
	self:_chip_text(self._stamps_chip, "0")

	-- what _reflow_dock moves between the list, the play block and the bar
	self._dock_nodes = {
		self._greet,
		self._solo,
		self._mp,
		self._mp2,
		self._mp3,
		self._help,
		self._camp,
		self._pub_head,
	}
	for _, t in self._tile_list do
		table.insert(self._dock_nodes, t.btn)
	end
	--- the hub's side panels as screen rects (apply_layout): the wordmark keeps clear of them
	self._hub_rects = {}
	self._hub_t = 0.0
end

--- One tile of the bottom bar: an icon over a word, and a small badge top right (a count, NEW).
function TitleScreen._nav_tile(self, key: string, icon: string, color: any, text: string, fire: () -> ())
	local T = UITheme
	local btn = W.Button.new("", "GhostButton")
	btn:set_min_size(Vector2.new(104, 60))
	btn.pressed:Connect(fire)
	-- (a style preset with BUTTON.tiles: raised tiles, each with a lip in its own colour)
	local tile_st = T.tile_styles(color)
	if tile_st ~= nil then
		for state, st in tile_st do
			btn:add_theme_stylebox_override(state, st)
		end
	end
	local mm = W.Margin.new()
	mm:set_mouse_filter(W.MOUSE_IGNORE)
	mm:set_anchors_and_offsets_preset(W.PRESET_FULL_RECT)
	btn:add_child(mm)
	local v = T.vbox(3)
	v:set_alignment(W.ALIGN_CENTER)
	mm:add_child(v)
	local ic = T.icon_rect(icon, 26.0, color)
	ic.size_flags_horizontal = W.SHRINK_CENTER
	v:add_child(ic)
	local l = T.label(text, 11, 800, T.TEXT, 1)
	l:set_alignment(W.ALIGN_CENTER)
	v:add_child(l)
	local badge = W.Panel.new()
	badge:set_mouse_filter(W.MOUSE_IGNORE)
	local bl = T.label("", 10, 800, Color3.new(1, 1, 1))
	badge:add_child(bl)
	badge:set_visible(false)
	btn:add_child(badge)
	local t = { key = key, btn = btn, icon = ic, label = l, badge = badge, badge_l = bl, badge_text = "", badge_kind = "" }
	self._tiles[key] = t
	table.insert(self._tile_list, t)
	return t
end

--- A tile's badge: `text` nil or "" hides it. kind "count" = red (something waits), "new" = the primary
--- colour.
function TitleScreen._tile_badge(self, t: any, text: string?, kind: string?)
	local txt = text or ""
	local k = kind or "count"
	if txt == t.badge_text and k == t.badge_kind then
		return
	end
	t.badge_text, t.badge_kind = txt, k
	t.badge:set_visible(txt ~= "")
	if txt == "" then
		return
	end
	local T = UITheme
	t.badge_l:set_text(txt)
	t.badge_l:set_color(if k == "new" then T.INK else Color3.new(1, 1, 1))
	t.badge:add_theme_stylebox_override("panel", T.flat(if k == "new" then T.AMBER else T.RED, 999, nil, 0, 6.0, 1.0))
	self:_place_badge(t)
end

--- A tile's badge in the tile's top right corner. Phones' tiles are small: there it hangs over the
--- corner instead of covering the icon.
function TitleScreen._place_badge(self, t: any)
	local b = t.badge
	if not b.visible then
		return
	end
	local over = self.ctx.compact == true
	b.anchor_left, b.anchor_right, b.anchor_top, b.anchor_bottom = 1.0, 1.0, 0.0, 0.0
	b.grow_horizontal = W.GROW_BEGIN
	b.grow_vertical = W.GROW_END
	b.offset_left, b.offset_right = if over then 4.0 else -4.0, if over then 4.0 else -4.0
	b.offset_top, b.offset_bottom = if over then -7.0 else 3.0, if over then -7.0 else 3.0
	b:reset_size()
end

--- A chip of the top right row: an icon and a number; a press opens what the number is about.
function TitleScreen._hub_chip(_self, icon: string, color: any, fire: () -> ())
	local T = UITheme
	local b = W.Button.new("", "GlassButton")
	b.pressed:Connect(fire)
	local mm = W.Margin.new()
	mm:set_mouse_filter(W.MOUSE_IGNORE)
	mm:set_anchors_and_offsets_preset(W.PRESET_FULL_RECT)
	b:add_child(mm)
	local h = T.hbox(6)
	h:set_alignment(W.ALIGN_CENTER)
	mm:add_child(h)
	local ic = T.icon_rect(icon, 18.0, color)
	ic.size_flags_vertical = W.SHRINK_CENTER
	h:add_child(ic)
	local l = T.label("", 15, 800, T.TEXT)
	l.size_flags_vertical = W.SHRINK_CENTER
	h:add_child(l)
	return { btn = b, icon = ic, label = l, row = h, text = nil, h = 38.0 }
end

--- A chip's text; true when it changed (the row then needs placing again: _place_chips).
function TitleScreen._chip_text(_self, chip: any, text: string, force: boolean?): boolean
	if chip.text == text and not force then
		return false
	end
	chip.text = text
	chip.label:set_text(text)
	chip.btn:set_min_size(Vector2.new(chip.row:get_combined_minimum_size().X + 26.0, chip.h))
	return true
end

--- How many countries the passport has (Data/Passport), or 0 when this build has none.
local function passport_total(): number
	local P = data_opt("Passport")
	if P == nil then
		return 0
	end
	for _, k in { "TOTAL", "COUNT" } do
		if type(P[k]) == "number" then
			return P[k]
		end
	end
	for _, k in { "all", "list", "codes" } do
		if type(P[k]) == "function" then
			local ok, l = pcall(P[k])
			if ok and type(l) == "table" then
				return #l
			end
		end
	end
	return 0
end

--- The hub's numbers: Stars, stamps, the tiles' badges, the campaign's next mission. Four times a
--- second while the title shows (_process) and on show.
function TitleScreen._refresh_hub(self)
	local ctx = self.ctx
	local s = ctx.session
	local inv = if s ~= nil then s.inventory else nil
	local moved = false
	-- Stars (the balance upstream's Arsenal button carried as a badge)
	local stars = if inv ~= nil then math.floor(tonumber(inv.stars) or 0) else 0
	moved = self:_chip_text(self._stars_chip, commas(stars)) or moved
	-- the passport: stamps out of all countries
	local total = passport_total()
	local n = ProgressStore.count()
	self._stamps_chip.btn:set_visible(total > 0)
	moved = self:_chip_text(self._stamps_chip, if total > 0 then string.format("%d / %d", n, total) else tostring(n))
		or moved
	if moved then
		self:_place_chips(ctx.compact)
	end
	local tl = self._tiles
	-- a crate waiting to be opened (the hidden crate button works it out)
	local cb = self._crate_btn
	self:_tile_badge(tl.crates, if cb._state == "waiting" then tostring(cb._badge_value or "") else nil, "count")
	-- the flag shop: the tile is there while it sells, with one of today's flags on it
	self._hub_t = (self._hub_t or 0.0) + 0.25
	if self._hub_t >= 2.0 then
		self._hub_t = 0.0
		pcall(function()
			self._shop_btn:refresh()
		end)
	end
	local sb = self._shop_btn
	local selling = sb.visible == true
	if tl.flags.btn.visible ~= selling then
		tl.flags.btn:set_visible(selling)
		self:apply_layout()
	end
	if selling then
		local src = sb._flag
		local g = tl.flags.icon.gui
		if src ~= nil and g ~= nil and src.Image ~= "" then
			if g.Image ~= src.Image or g.ImageRectOffset ~= src.ImageRectOffset then
				g.Image = src.Image
				g.ImageRectOffset = src.ImageRectOffset
				g.ImageRectSize = src.ImageRectSize
				g.ImageColor3 = Color3.new(1, 1, 1)
			end
		end
		self:_tile_badge(tl.flags, if sb._sticker ~= nil and sb._sticker.Visible then "New" else nil, "new")
	end
	-- (round 4) the daily challenges: presses waiting (complete and unclaimed, today's streak)
	DailyStore.tick(s)
	local waiting = DailyStore.claimable()
	self:_tile_badge(tl.daily, if waiting > 0 then tostring(waiting) else nil, "count")
	-- stamps the Passport window has not shown yet
	local fresh = #ProgressStore.fresh()
	local fresh_text = if fresh > 0 then "+" .. fresh else nil
	self:_tile_badge(tl.passport, fresh_text, "new")
	-- the campaign: its year, the next mission, the stars won
	local C = data_opt("Campaign")
	local have = C ~= nil and type(C.LEVELS) == "table" and #C.LEVELS > 0
	self._camp:set_visible(have)
	tl.campaign.btn:set_visible(have)
	if have then
		local prog = ProgressStore.campaign()
		local got, next_i = 0, nil
		for i, lv in ipairs(C.LEVELS) do
			local st = tonumber(prog[lv.id]) or 0
			got += st
			if st <= 0 and next_i == nil then
				next_i = i
			end
		end
		local max = tonumber(C.MAX_STARS) or (#C.LEVELS * 3)
		local key = string.format("%d/%s", got, tostring(next_i))
		if key ~= self._camp_key then
			self._camp_key = key
			self._camp_title:set_text(if C.YEAR ~= nil then "Campaign " .. tostring(C.YEAR) else "Campaign")
			local lv = if next_i ~= nil then C.LEVELS[next_i] else nil
			self._camp_status:set_text(
				if lv == nil
					then "Every mission won"
					else string.format("Mission %d  ·  %s", next_i, tostring(lv.title or lv.name or ""))
			)
			self._camp_pill_l:set_text(string.format("%d / %d", got, max))
		end
		-- (a new player: the story is where to start)
		self:_tile_badge(tl.campaign, if got <= 0 then "New" else nil, "new")
	end
end

--- The solo map's name on the map button.
function TitleScreen.set_map_name(self, name: string)
	self._map_btn:set_text("Map:  " .. name)
	if self._play_sub ~= nil then
		self._play_sub:set_text("Solo  ·  " .. name)
	end
end

--- One public-match card: map thumbnail, title, status line with a dot, and a JOIN pill.
function TitleScreen._lobby_card(self, index: number): { [string]: any }
	local btn = W.Button.new("", if index == 1 then "PublicButton" else "GlassButton")
	btn:set_min_size(Vector2.new(0, 62))
	btn.size_flags_horizontal = W.EXPAND_FILL
	local card: { [string]: any } = { btn = btn, lobby = nil }
	btn.pressed:Connect(function()
		if card.mode ~= nil then
			-- Quick Play: the kind of match, not a lobby (the hub seats us in the soonest with room)
			local pub = self._public
			if pub.state == "line" and pub.mode == card.mode then
				self.leave_line:Fire()
			elseif pub.state == "idle" and self._joining == nil then
				self:set_public({ state = "joining", mode = card.mode })
				self.join_public:Fire(card.mode)
			end
		elseif index == 1 then
			self.play_multi:Fire()
		end
	end)
	local mm = W.Margin.new()
	mm:set_mouse_filter(W.MOUSE_IGNORE)
	mm:set_anchors_and_offsets_preset(W.PRESET_FULL_RECT)
	mm:add_theme_constant_override("margin_left", 10)
	mm:add_theme_constant_override("margin_right", 12)
	btn:add_child(mm)
	local mh = UITheme.hbox(12)
	mm:add_child(mh)
	-- map thumbnail (a raw ImageLabel in a sized kit node; the users icon until a map is known)
	local th = W.Control.new()
	th:set_min_size(Vector2.new(58, 40))
	th:set_mouse_filter(W.MOUSE_IGNORE)
	th.size_flags_vertical = W.SHRINK_CENTER
	local img = Instance.new("ImageLabel")
	img.Name = "Thumb"
	img.BackgroundTransparency = 1
	img.ScaleType = Enum.ScaleType.Fit
	img.Size = UDim2.fromScale(1, 1)
	img.ZIndex = 20
	img.Parent = th.gui
	-- a registered part follows the title's fades (a raw image showed before its card did)
	th:_part(img, "ImageTransparency", 1.0)
	card.thumb = img
	th:set_visible(false)
	mh:add_child(th)
	local uic = UITheme.icon_rect("users", 22.0, UITheme.CYAN)
	uic.size_flags_vertical = W.SHRINK_CENTER
	card.icon = uic
	card.thumb_node = th
	mh:add_child(uic)
	local mv = UITheme.vbox(1)
	mv.size_flags_vertical = W.SHRINK_CENTER
	mv.size_flags_horizontal = W.EXPAND_FILL
	card.title = UITheme.label("Public match", 15, 800, UITheme.TEXT, 0.5)
	card.title.text_overrun_behavior = W.OVERRUN_ELLIPSIS
	card.title.clip_text = true
	mv:add_child(card.title)
	local sr = UITheme.hbox(6)
	card.dot = W.Panel.new()
	card.dot:set_min_size(Vector2.new(7, 7))
	card.dot.size_flags_vertical = W.SHRINK_CENTER
	card.dot:set_mouse_filter(W.MOUSE_IGNORE)
	card.dot:add_theme_stylebox_override("panel", UITheme.flat(UITheme.TEXT_3, 4))
	sr:add_child(card.dot)
	card.status = UITheme.label("Connecting…", 12, 500, UITheme.TEXT_2)
	card.status.text_overrun_behavior = W.OVERRUN_ELLIPSIS
	card.status.clip_text = true
	card.status.size_flags_horizontal = W.EXPAND_FILL
	card.status:set_min_size(Vector2.new(60, 0))
	sr:add_child(card.status)
	mv:add_child(sr)
	mh:add_child(mv)
	card.pill = W.Panel.new()
	card.pill:set_mouse_filter(W.MOUSE_IGNORE)
	card.pill.size_flags_vertical = W.SHRINK_CENTER
	card.pill:add_theme_stylebox_override(
		"panel",
		UITheme.flat(UITheme.c(UITheme.CYAN, 0.16), 999, UITheme.c(UITheme.CYAN, 0.55), 1, 10.0, 3.0)
	)
	card.pill_l = UITheme.label("Join", 11, 800, UITheme.CYAN, 1)
	card.pill:add_child(card.pill_l)
	mh:add_child(card.pill)
	card.content = mh
	return card
end

--- The game-wide public lobbies ({id, map, map_name, max, players, starts_in, joinable}, soonest
--- first) from the hub server, and the kinds of public match it offers (Quick Play).
function TitleScreen.set_lobbies(self, list: { any }?, kinds: { string }?)
	self._lobbies = list
	self._lobbies_msec = UICtx.msec()
	if kinds ~= nil then
		self._kinds = kinds
	end
	if self._joining ~= nil and UICtx.msec() - (self._joining_msec or 0) > 20000 then
		self._joining = nil -- the teleport never happened (a notice explains why)
	end
	-- asking, or seated and on the way, with no word for 20 s: the teleport never happened
	local st = self._public.state
	if (st == "joining" or st == "going") and UICtx.msec() - self._public_msec > 20000 then
		self._public = { state = "idle" }
	end
	self:_refresh_mp()
end

--- Quick Play's state from the hub (Session.public): { state = "joining" | "line" | "going" |
--- "idle", mode, info = { map, map_name }? }.
function TitleScreen.set_public(self, st: { [string]: any })
	local prev = self._public.state
	self._public = table.clone(st)
	if st.state ~= prev then
		self._public_msec = UICtx.msec()
		if prev == "idle" then
			self._public_since = UICtx.msec()
		end
	end
	self:_refresh_mp()
end

--- True while asking for, waiting for, or on the way to a public match.
function TitleScreen.public_busy(self): boolean
	return self._public.state ~= "idle"
end

--- A join attempt ended without a teleport (the server said why).
function TitleScreen.join_failed(self)
	self._joining = nil
	if self._public.state == "joining" then
		self._public = { state = "idle" }
	end
	self:_refresh_mp()
end

function TitleScreen._build_queue(self)
	self._queue = GlassPanel.new(26.0, 22.0, 18, true, 28)
	self:add_child(self._queue)
	local v = UITheme.vbox(10)
	self._queue:add_child(v)
	local h = UITheme.hbox(12)
	local uic = UITheme.icon_rect("users", 26.0, UITheme.CYAN)
	uic.size_flags_vertical = W.SHRINK_CENTER
	h:add_child(uic)
	self._q_title = UITheme.label("Joining multiplayer", 18, 800, UITheme.TEXT, 0.5)
	self._q_title.size_flags_vertical = W.SHRINK_CENTER
	h:add_child(self._q_title)
	v:add_child(h)
	self._q_status = UITheme.label("Contacting the server…", 14, 600, UITheme.AMBER)
	v:add_child(self._q_status)
	self._q_players = UITheme.label("", 12, 500, UITheme.TEXT_2)
	self._q_players:set_autowrap(true)
	self._q_players:set_min_size(Vector2.new(340, 0))
	v:add_child(self._q_players)
	local vote = UITheme.button("Vote to start", "PrimaryButton", "play", 44.0)
	self._q_vote = vote
	vote.pressed:Connect(function()
		self.vote_start:Fire()
	end)
	vote:set_visible(false)
	v:add_child(vote)
	local leave = UITheme.button("Leave queue", "GlassButton", "exit", 44.0)
	self._q_leave = leave
	leave.pressed:Connect(function()
		self.leave_queue:Fire()
	end)
	v:add_child(leave)
	self._queue:set_visible(false)
end

-- ---------------------------------------------------------------------------------------------
-- Layout & state
-- ---------------------------------------------------------------------------------------------

function TitleScreen.apply_layout(self)
	local ctx = self.ctx
	local vp = ctx.vp
	local compact = ctx.compact
	local word_px = math.clamp(math.min(vp.X * 0.078, vp.Y * 0.15), 44.0, 132.0)
	self:_size_word(word_px)
	local w_cap = vp.X * TitleScreen.WORD_MAX_W
	local w_now = self._word:get_combined_minimum_size().X
	if w_now > w_cap then
		word_px = math.max(44.0, word_px * w_cap / w_now)
		self:_size_word(word_px)
	end
	-- (Upstream fitted the desktop word to the original's 440 px chat reserve here and, in a window too
	-- narrow for that, moved the whole title into the free column on the right. This fork keeps the title
	-- on the centre line at every size: _fit_head, at the end.)
	-- (This fork has no emblem yet: upstream's is its own app icon. EMBLEM = false keeps the node hidden.)
	local emblem_px = if compact or not TitleScreen.EMBLEM then 0.0 else math.clamp(word_px * 0.56, 44.0, 76.0)
	self._emblem:set_visible(emblem_px > 0.0)
	self._emblem:set_min_size(Vector2.new(emblem_px, emblem_px))
	local head_top = (if compact then 56.0 else math.max(vp.Y * 0.07, 40.0)) + ctx.insets.y
	-- Keep the wordmark centred, below the top bar row when they would touch. (Upstream: phones only,
	-- against the whole top-left reserve. Desktop windows too here, against the bar row alone: in a
	-- small window the word would otherwise be shrunk to squeeze in beside the top bar's buttons.)
	local row = if compact then ctx.reserved_top_left else (ctx.airship_bar or ctx.reserved_top_left)
	local ww = self._word:get_combined_minimum_size().X
	if (vp.X - ww) * 0.5 < row.Max.X + 8.0 then
		head_top = math.max(head_top, row.Max.Y + 2.0)
	end

	self:_reflow_dock(compact)
	local ins = ctx.insets
	self._diff_caption:set_visible(not compact)
	-- the play block: narrower in a narrow window, so the list and the party fit beside it
	local dock_w = if compact
		then math.min(760.0, vp.X - ins.x - ins.z - 16.0)
		elseif vp.X < 980.0 then 360.0
		elseif vp.X < 1180.0 then 400.0
		else 440.0
	self._dock:set_min_size(Vector2.new(dock_w, 0))
	if compact then
		self._dock:set_padding(8.0, 8.0, 8.0, 8.0)
	else
		self._dock:set_padding(18.0, 14.0, 18.0, 16.0)
	end
	self._dock_v:set_separation(if compact then 6 else 10)
	self._solo:set_min_size(Vector2.new(if compact then 128 else 0, if compact then 48 else 74))
	self._play_l:set_font_size(if compact then 18 else 26)
	self._play_sub:set_font_size(if compact then 10 else 12)
	self._play_icon:set_min_size(if compact then Vector2.new(15, 15) else Vector2.new(22, 22))
	self._solo_panel:set_min_size(Vector2.new(if compact then dock_w else math.max(dock_w, 440.0), 0))
	if compact then
		self._solo_panel:set_padding(12.0, 10.0, 12.0, 10.0)
		self._solo_v:set_separation(8)
	else
		self._solo_panel:set_padding(20.0, 18.0, 20.0, 18.0)
		self._solo_v:set_separation(12)
	end
	self._start:set_min_size(Vector2.new(0, if compact then 48 else 58))
	self._start:set_font_size(if compact then 16 else 19)
	local card_h = if compact then 46 else 56
	self._mp:set_min_size(Vector2.new(0, card_h))
	self._mp2:set_min_size(Vector2.new(0, card_h))
	self._mp3:set_min_size(Vector2.new(0, card_h))
	for _, t in self._tile_list do
		-- (phones: the words are at the smallest font size touch screens get, so the tile is as wide as
		-- "PASSPORT" set tight)
		t.btn:set_min_size(if compact then Vector2.new(68, 48) else Vector2.new(104, 60))
		-- (the flag tile's icon is a flag: wider than tall)
		local ih = if compact then 18.0 else 26.0
		t.icon:set_min_size(Vector2.new(if t.key == "flags" then ih * 1.4 else ih, ih))
		t.label:set_font(800, 0)
		t.label:set_font_size(if compact then 10 else 13)
		self:_place_badge(t)
	end
	for _, ch in ipairs(self._chips) do
		ch:set_min_size(Vector2.new(if compact then 64 else 0, if ctx.touch then 44 else 34))
		ch:set_font_size(if compact then 12 else 13)
	end
	self._diff_desc:set_font_size(if compact then 11 else 12)
	self._diff_desc:set_min_size(Vector2.new(if compact then 0 else 360, 0))
	self._diff_desc:set_autowrap(not compact)
	-- the bottom bar (desktop) stands on the credits line; the play block stands on the bar
	local base = (if not compact then 40.0 else 20.0) + ins.w
	local bottom = base
	self._nav:set_visible(not compact)
	if not compact then
		local nv = self._nav
		nv.anchor_left, nv.anchor_right, nv.anchor_top, nv.anchor_bottom = 0.5, 0.5, 1.0, 1.0
		nv.grow_horizontal = W.GROW_BOTH
		nv.grow_vertical = W.GROW_BEGIN
		nv.offset_left, nv.offset_right = 0.0, 0.0
		nv.offset_top, nv.offset_bottom = -base, -base
		nv:reset_size()
		bottom = base + nv:get_combined_minimum_size().Y + 12.0
	end
	for _, cn in ipairs({ self._dock, self._queue, self._solo_panel }) do
		cn.anchor_left, cn.anchor_right, cn.anchor_top, cn.anchor_bottom = 0.5, 0.5, 1.0, 1.0
		cn.grow_horizontal = W.GROW_BOTH
		cn.grow_vertical = W.GROW_BEGIN
		cn.offset_left, cn.offset_right = 0.0, 0.0
		cn.offset_top, cn.offset_bottom = -bottom, -bottom
		cn:reset_size()
	end
	-- the list of public matches on the left edge and the party on the right edge, level with the play
	-- block's bottom
	table.clear(self._hub_rects)
	if not compact then
		local x = 16.0 + ins.x
		local side_w = math.clamp((vp.X - dock_w) * 0.5 - x - 16.0, 240.0, 340.0)
		local pb = self._pub
		pb:set_min_size(Vector2.new(side_w, 0))
		pb.anchor_left, pb.anchor_right, pb.anchor_top, pb.anchor_bottom = 0.0, 0.0, 1.0, 1.0
		pb.grow_horizontal = W.GROW_END
		pb.grow_vertical = W.GROW_BEGIN
		pb.offset_left, pb.offset_right = x, x
		pb.offset_top, pb.offset_bottom = -bottom, -bottom
		pb:reset_size()
		if pb.visible then
			local ph = pb:get_combined_minimum_size().Y
			table.insert(self._hub_rects, Rect.new(x, vp.Y - bottom - ph, x + side_w, vp.Y - bottom))
		end
		self._party.place = { right = 16.0 + ins.z, bottom = bottom }
	else
		self._party.place = nil
	end
	self._party:apply_layout()
	if not compact and self._party.visible and self._party.state ~= nil then
		local ps = self._party._panel:get_combined_minimum_size()
		local x1 = vp.X - 16.0 - ins.z
		table.insert(self._hub_rects, Rect.new(x1 - ps.X, vp.Y - bottom - ps.Y, x1, vp.Y - bottom))
	end
	-- phones too: a line under the dock
	self._credits:set_visible(true)
	self._credits:set_text(if compact then TitleScreen.CREDITS_SHORT else TitleScreen.CREDITS)
	self._credits:set_font_size(if compact then 10 else 11)
	local cb = if compact then 2.0 else 14.0
	self._credits:set_anchors(0, 1, 1, 1)
	self._credits:set_offsets(0, -(cb + ctx.insets.w + 14.0), 0, -(cb + ctx.insets.w))
	-- the chips first: the wordmark is fitted to what is left beside them
	self:_place_chips(compact)
	local dock_top = vp.Y - bottom - self._dock:get_combined_minimum_size().Y
	word_px, head_top = self:_fit_head(word_px, head_top, dock_top)
	local head = self._head
	head.anchor_left, head.anchor_right, head.anchor_top, head.anchor_bottom = 0.5, 0.5, 0.0, 0.0
	head.grow_horizontal = W.GROW_BOTH
	head.grow_vertical = W.GROW_END
	head.offset_left, head.offset_right = 0.0, 0.0
	head.offset_top, head.offset_bottom = head_top, head_top
	head:reset_size()
	local wsize = self._word:get_combined_minimum_size()
	self._word.y0 = wsize.Y * 0.18
	self._word.span = wsize.Y * 0.66
	self._word:_redraw()
	local w2size = self._word2:get_combined_minimum_size()
	self._word2.y0 = w2size.Y * 0.18
	self._word2.span = w2size.Y * 0.66
	self._word2:_redraw()
	-- Warm glow behind the wordmark.
	local gw = wsize.X * 1.5
	local gh = wsize.Y * 2.4
	local gy = head_top + emblem_px + wsize.Y * 0.5 - gh * 0.5
	local cx = vp.X * 0.5
	self._glow:set_offsets(cx - gw * 0.5, gy, cx + gw * 0.5, gy + gh)
end

--- The smallest wordmark (its first line, px) _fit_head shrinks to before it moves the head down.
TitleScreen.WORD_MIN_PX = 44.0

--- The wordmark stays on the screen's centre line at every window size. Upstream moved the whole title
--- into the free column on the right when the top-left reserve (Roblox's open chat window, about 510 px)
--- reached under it, so in a small window the menu leaned right and the word ran under the Arsenal
--- button (the owner, 2026-12-03: "why is the title screen stuff on the right leaning make it centered").
--- Here the two lines are shrunk until they clear what stands beside them at their own height: the top
--- bar row on the left and the button column on the right (placed before this runs). Below WORD_MIN_PX
--- the head goes under the Arsenal / crate pair at its full size instead, when the dock leaves the room.
--- The chat window is not counted: it is Roblox's, drawn over this screen, and it does not reach a
--- centred word in a window of ordinary shape. The tag line is then set inside the word's width (its
--- rules give way first). Returns the word's px and the head's top.
function TitleScreen._fit_head(self, word_px: number, head_top: number, dock_top: number): (number, number)
	local ctx = self.ctx
	local vp = ctx.vp
	local compact = ctx.compact
	local cx = vp.X * 0.5
	local column = { self._chips_row, self._starter_btn, self._general_btn }
	--- half the width that is free around the centre line in the band top .. top + h
	local function free_half(top: number, h: number): number
		local left = ctx.insets.x + 12.0
		local bar = ctx.airship_bar
		if bar ~= nil and top < bar.Max.Y then
			left = math.max(left, bar.Max.X + 8.0)
		end
		local right = vp.X - ctx.insets.z - 12.0
		for _, b in column do
			if b.visible and top < b.offset_bottom and top + h > b.offset_top then
				right = math.min(right, b.offset_left - 12.0)
			end
		end
		-- (the hub's side panels: the list of public matches on the left, the party on the right)
		for _, r in self._hub_rects do
			if top + h > r.Min.Y and top < r.Max.Y then
				if r.Max.X <= cx then
					left = math.max(left, r.Max.X + 12.0)
				elseif r.Min.X >= cx then
					right = math.min(right, r.Min.X - 12.0)
				end
			end
		end
		return math.min(cx - left, right - cx)
	end
	local function tag(px: number)
		self._tag:set_font_size(if compact then 11 else math.clamp(math.floor(px * 0.19), 11, 15))
	end
	--- the px (at most `px`) at which both lines fit the band the head takes at `top`
	local function fit(px: number, top: number): number
		for _ = 1, 5 do
			self:_size_word(px)
			tag(px)
			local need = math.max(
				self._word:get_combined_minimum_size().X,
				self._word2:get_combined_minimum_size().X
			) * 0.5
			local head_h = self._head:get_combined_minimum_size().Y
			local half = free_half(top, head_h)
			-- (and the head ends above the play block: a short window)
			local room = dock_top - top - 6.0
			local k = 1.0
			if need > half + 0.5 then
				k = math.min(k, math.max(half, 1.0) / need)
			end
			if head_h > room + 0.5 then
				k = math.min(k, math.max(room, 1.0) / head_h)
			end
			if k >= 1.0 or px <= 20.0 then
				break
			end
			px = math.max(20.0, px * k * 0.995)
		end
		return px
	end
	-- (the rules are sized last: measure the head without them)
	self._tag_l:set_visible(false)
	self._tag_r:set_visible(false)
	local px = fit(word_px, head_top)
	if px < TitleScreen.WORD_MIN_PX then
		local below = self._chips_row.offset_bottom + 8.0
		local px_below = fit(word_px, below)
		if px_below > px and below + self._head:get_combined_minimum_size().Y + 12.0 <= dock_top then
			px, head_top = px_below, below
		else
			px = fit(px, head_top)
		end
	end
	-- the tag line: never wider than the word's first line
	local word_w = self._word:get_combined_minimum_size().X
	local label_w = self._tag:get_combined_minimum_size().X
	-- (a window so small that the letters alone are wider than the word: no tag line)
	self._tag_row:set_visible(label_w <= word_w + 8.0)
	local rule = math.min(if compact then 40.0 else 72.0, (word_w - label_w - 32.0) * 0.5)
	local rules = rule >= 14.0
	self._tag_l:set_visible(rules)
	self._tag_r:set_visible(rules)
	if rules then
		self._tag_l:set_min_size(Vector2.new(math.floor(rule), 2))
		self._tag_r:set_min_size(self._tag_l.custom_minimum_size)
	end
	return px, head_top
end

--- The chips, top right: in the top bar's row on desktop; on phones up in the screen's top right
--- corner, under Roblox's top bar row only when that row has controls of its own on the right. The
--- starter pack's button (while its offer runs) goes under them. (Upstream: the crate chest and the
--- Arsenal shield stood here, level with the wordmark.)
function TitleScreen._place_chips(self, compact: boolean)
	local ctx = self.ctx
	local vp = ctx.vp
	local ins = ctx.insets
	local h = if compact then 32.0 else 38.0
	for _, ch in { self._stars_chip, self._stamps_chip } do
		ch.h = h
		ch.label:set_font_size(if compact then 13 else 15)
		ch.icon:set_min_size(if compact then Vector2.new(15, 15) else Vector2.new(18, 18))
		self:_chip_text(ch, ch.text or "0", true)
	end
	-- (phones: halfway into the safe-area band beside the notch, which sits at mid height and leaves
	-- the corner free; the rest of the band keeps the row off the screen's round corner)
	local right = if compact then vp.X - math.max(14.0, ins.z * 0.45) else vp.X - ins.z - 16.0
	local top = if compact then math.max(6.0, ins.y * 0.5) else ins.y + 10.0
	local ok, inset = pcall(function()
		return game:GetService("GuiService").TopbarInset
	end)
	if ok and inset.Height > 0 then
		-- TopbarInset is the row's free part, in px from the safe area's corner.
		local free = ctx:to_logical(Vector2.new(inset.Max.X, inset.Max.Y))
		if (vp.X - ins.z) - free.X > 24.0 and right > free.X and top < free.Y then
			top = free.Y + 6.0
		end
	end
	local row = self._chips_row
	local sz = row:get_combined_minimum_size()
	row:set_anchors(0, 0, 0, 0)
	row:set_offsets(right - sz.X, top, right, top + sz.Y)
	-- the starter pack's button under the chips
	local sb = self._starter_btn
	sb:set_scale(if compact then StarterButton.PHONE_K else 1.0)
	local ssz = sb:size_px()
	local stop = top + sz.Y + (if compact then 8.0 else 14.0)
	sb:set_anchors(0, 0, 0, 0)
	sb:set_offsets(right - ssz.X, stop, right, stop + ssz.Y)
	-- RoWorld General's under it
	local gb = self._general_btn
	gb:set_scale(if compact then GeneralButton.PHONE_K else 1.0)
	local gsz = gb:size_px()
	local gtop = (if sb.visible then stop + ssz.Y else top + sz.Y) + (if compact then 8.0 else 14.0)
	gb:set_anchors(0, 0, 0, 0)
	gb:set_offsets(right - gsz.X, gtop, right, gtop + gsz.Y)
end

--- RoWorld General's button says whether the player is one (Session.general).
function TitleScreen.refresh_general(self)
	self._general_btn:refresh()
	self:_refresh_greeting()
end

function TitleScreen._refresh_greeting(self)
	local n = self.ctx:username()
	-- (a RoWorld General is greeted as one: Data/Subscription)
	local s0 = self.ctx.session
	local rank = if s0 ~= nil and s0.general == true then "General" else "Commander"
	local text = if n ~= "Commander" and n ~= "" then ("Welcome, " .. rank .. " " .. n) else ("Welcome, " .. rank)
	-- game admins (the server told this client which players are bots): say so, so it's easy to check
	local s = self.ctx.session
	if s ~= nil and s.admin_bots ~= nil then
		text ..= "  ·  Admin"
	end
	self._greet:set_text(text)
end

--- World's own kind of public match (LobbyRules.MODE_WORLD, on LobbyRules.WORLD_ID): its card always
--- shows it.
TitleScreen.WORLD_MAP = "world"

--- Puts the hub's movable pieces where this screen has them (_build_hub).
--- Desktop: the cards in the list on the left; PLAY over [CAMPAIGN | ?] in the play block; five tiles in
--- the bottom bar. Phones: one panel, [match | match | match] over
--- [Arsenal Crates Flags | PLAY | Story Passport Themes], so most of the globe stays visible.
--- The solo map and difficulty live in the PLAY menu (_build_solo_menu).
--- (Upstream had four phone variants, PHONE_DOCK "grid2" / "grid" / "row" / "stack"; the hub has one.)
function TitleScreen._reflow_dock(self, compact: boolean)
	local want = if compact then "c" else "d"
	if want == self._dock_compact then
		return
	end
	self._dock_compact = want
	for _, n in ipairs(self._dock_nodes) do
		if n:get_parent() ~= nil then
			n:get_parent():remove_child(n)
		end
	end
	for _, holder in { self._dock_v, self._pub_list, self._nav_row } do
		for _, ch in ipairs(holder:get_children()) do
			holder:remove_child(ch)
			ch:queue_free()
		end
	end
	local v = self._dock_v
	local tl = self._tiles
	--- "hub_row" (phones: three narrow cards side by side) or "hub_list" (the list on the left): both
	--- are narrow, so the cards' lines are the short ones
	self._dock_variant = if compact then "hub_row" else "hub_list"
	for _, b in { self._mp, self._mp2, self._mp3 } do
		b.size_flags_horizontal = W.EXPAND_FILL
	end
	if compact then
		local top = UITheme.hbox(6)
		top:add_child(self._mp)
		top:add_child(self._mp2)
		top:add_child(self._mp3)
		v:add_child(top)
		local bar = UITheme.hbox(4)
		for _, k in { "daily", "arsenal", "crates", "flags" } do
			bar:add_child(tl[k].btn)
		end
		self._solo.size_flags_horizontal = W.EXPAND_FILL
		self._solo.size_flags_vertical = W.FILL
		bar:add_child(self._solo)
		for _, k in { "campaign", "passport", "themes" } do
			bar:add_child(tl[k].btn)
		end
		v:add_child(bar)
	else
		self._pub_list:add_child(self._pub_head)
		self._pub_list:add_child(self._mp)
		self._pub_list:add_child(self._mp2)
		self._pub_list:add_child(self._mp3)
		v:add_child(self._greet)
		self._solo.size_flags_horizontal = W.FILL
		self._solo.size_flags_vertical = W.FILL
		v:add_child(self._solo)
		local row = UITheme.hbox(8)
		row:add_child(self._camp)
		row:add_child(self._help)
		v:add_child(row)
		for _, k in { "daily", "arsenal", "crates", "flags", "passport", "themes" } do
			self._nav_row:add_child(tl[k].btn)
		end
	end
end

--- The PLAY SOLO menu: map, difficulty and START (it takes the dock's place while open).
function TitleScreen._build_solo_menu(self)
	local T = UITheme
	local p = GlassPanel.new(20.0, 18.0, 18, true, 28)
	self._solo_panel = p
	self._solo_open = false
	self:add_child(p)
	local v = T.vbox(12)
	self._solo_v = v
	p:add_child(v)
	local head = T.hbox(10)
	local ic = T.icon_rect("play", 18.0, T.AMBER)
	ic.size_flags_vertical = W.SHRINK_CENTER
	head:add_child(ic)
	local title = T.label("Play solo", 17, 800, T.TEXT, 0.5)
	title.size_flags_horizontal = W.EXPAND_FILL
	title.size_flags_vertical = W.SHRINK_CENTER
	head:add_child(title)
	local close = T.button("", "GhostButton", "close", 44.0)
	close.expand_icon = true
	close.icon_alignment = W.ALIGN_CENTER
	close:add_theme_constant_override("icon_max_width", 16)
	close:set_min_size(Vector2.new(44, 44))
	close.pressed:Connect(function()
		self:close_solo_menu()
	end)
	head:add_child(close)
	v:add_child(head)
	self._map_btn.size_flags_horizontal = W.FILL
	v:add_child(self._map_btn)
	self._diff_row.size_flags_horizontal = W.FILL
	v:add_child(self._diff_row)
	v:add_child(self._diff_desc)
	local start = T.button("Start", "PrimaryButton", "play", 58.0)
	start:add_theme_constant_override("icon_max_width", 18)
	start:set_font_size(19)
	start.pressed:Connect(function()
		self.play_solo:Fire(self.difficulty)
	end)
	self._start = start
	v:add_child(start)
	p:set_visible(false)
end

function TitleScreen.open_solo_menu(self)
	if self._solo_open then
		return
	end
	self._solo_open = true
	self._dock:set_visible(false)
	self._solo_panel:set_visible(true)
	UICtx.pop_in(self._solo_panel, 0.0, 0.96, 0.25)
	self.ctx:sfx("open", -6.0)
end

--- Back to the dock (`quiet`: no sound, e.g. when the title hides).
function TitleScreen.close_solo_menu(self, quiet: boolean?)
	if not self._solo_open then
		return
	end
	self._solo_open = false
	self._solo_panel:set_visible(false)
	self._dock:set_visible(not self.ctx:mp_waiting())
	if not quiet then
		self.ctx:sfx("close", -6.0)
	end
end

function TitleScreen._refresh_diff(self)
	local txt = TitleScreen.DIFF_BLURB[self.difficulty]
	local grace = self.ctx:rules_call("human_grace_ticks", { self.difficulty })
	if type(grace) == "number" then
		local secs = grace / 10.0
		if secs > 0.0 then
			txt ..= "  Nations leave you alone for " .. UITheme.fmt_time(secs) .. "."
		end
	end
	self._diff_desc:set_text(txt)
end

--- The wordmark's second line, as a share of the first line's size.
TitleScreen.WORD2_K = 0.47
--- The title emblem above the wordmark (false: this fork has none of its own yet).
TitleScreen.EMBLEM = false

function TitleScreen._size_word(self, px: number)
	self._word:set_px(px)
	self._word.spacing = math.floor(px * 0.12)
	self._word_target_spacing = self._word.spacing
	self._word.shadow.outline = math.max(2, math.floor(px * 0.035))
	self._word:update_minimum_size()
	self._word:_redraw()
	local px2 = math.max(20.0, math.floor(px * TitleScreen.WORD2_K))
	self._word2:set_px(px2)
	self._word2.spacing = math.floor(px2 * 0.13)
	self._word2.shadow.outline = math.max(2, math.floor(px2 * 0.05))
	self._word2.shadow.offset_y = math.max(1, math.floor(px2 * 0.03))
	self._word2:update_minimum_size()
	self._word2:_redraw()
end

function TitleScreen.on_show(self)
	self:_refresh_greeting()
	if self._hide_tween ~= nil then
		self._hide_tween:kill()
		self._hide_tween = nil
	end
	self:_refresh_queue_mode()
	self:_refresh_mp()
	self:_refresh_hub()
	self:set_modulate_a(1.0)
	self:_refresh_diff()
	-- Entrance, timed against the attract sim's ~4 s time-lapse bloom: the shades lift as the world
	-- fills in, the wordmark lands mid-bloom, the menu rises, and a shine crosses the logo as the
	-- bloom settles.
	local word = self._word
	local target_sp = self._word_target_spacing or word.spacing
	word.spacing = target_sp + 30
	word:update_minimum_size()
	word:set_modulate_a(0.0)
	word:set_scale(1.18)
	local t = self:create_tween():set_parallel(true)
	self._fade:set_modulate_a(1.0)
	t:tween_property(self._fade, "modulate:a", 0.0, 1.8):set_trans(W.TRANS_SINE):set_ease(W.EASE_OUT)
	self._emblem:set_modulate_a(0.0)
	t:tween_property(self._emblem, "modulate:a", 1.0, 0.7):set_delay(0.5)
	t:tween_property(word, "modulate:a", 1.0, 0.8):set_delay(1.0):set_trans(W.TRANS_CUBIC):set_ease(W.EASE_OUT)
	t:tween_property(word, "scale", 1.0, 1.2):set_delay(1.0):set_trans(W.TRANS_EXPO):set_ease(W.EASE_OUT)
	t:tween_method(function(v: number)
		word.spacing = v
		word:update_minimum_size()
		word:_redraw()
	end, target_sp + 30, target_sp, 1.5)
		:set_delay(1.0)
		:set_trans(W.TRANS_EXPO)
		:set_ease(W.EASE_OUT)
	self._word2:set_modulate_a(0.0)
	t:tween_property(self._word2, "modulate:a", 1.0, 0.7):set_delay(1.5):set_trans(W.TRANS_CUBIC):set_ease(W.EASE_OUT)
	self._glow:set_modulate_a(0.0)
	t:tween_property(self._glow, "modulate:a", 1.0, 1.6):set_delay(1.4)
	self._tag_row:set_modulate_a(0.0)
	t:tween_property(self._tag_row, "modulate:a", 1.0, 0.7):set_delay(2.1)
	W.slide_in(self._dock, Vector2.new(0, 40), 1.7, 0.7)
	-- (the hub: the list comes in from its edge, the bar rises last, the chips fade in with it)
	W.slide_in(self._pub, Vector2.new(-40, 0), 1.9, 0.7)
	W.slide_in(self._nav, Vector2.new(0, 30), 2.1, 0.6)
	self._chips_row:set_modulate_a(0.0)
	t:tween_property(self._chips_row, "modulate:a", 1.0, 0.6):set_delay(2.1)
	W.slide_in(self._queue, Vector2.new(0, 36), 0.3, 0.5)
	self._credits:set_modulate_a(0.0)
	t:tween_property(self._credits, "modulate:a", 1.0, 0.8):set_delay(2.6)
	self._sweep_t = 0.0
end

--- Play Solo was pressed: the new world is being built in the background.
function TitleScreen.set_building(self, on: boolean)
	self._solo:set_disabled(on)
	self._start:set_disabled(on)
	self._start:set_text(if on then "Deploying..." else "Start")
	for _, ch in ipairs(self._chips) do
		ch:set_disabled(on)
	end
end

function TitleScreen.hide_animated(self)
	if not self.visible or (self._hide_tween ~= nil and self._hide_tween:is_running()) then
		return
	end
	self._hide_tween = self:create_tween()
	self._hide_tween:tween_property(self, "modulate:a", 0.0, 0.3):set_trans(W.TRANS_CUBIC):set_ease(W.EASE_IN)
	self._hide_tween:tween_callback(function()
		self:set_visible(false)
		self:set_modulate_a(1.0)
		-- next time the title shows, it opens on the dock again
		self:close_solo_menu(true)
	end)
end

function TitleScreen.set_lobby(self, info: any)
	self._lobby = info or {}
	self._lobby_msec = UICtx.msec()
	-- (this fork, perf) the public-match cards are redrawn only on the title: in a match the title is
	-- hidden, and _process redraws them within a quarter second of it showing again
	if self.visible then
		self:_refresh_mp()
	end
end

function TitleScreen._refresh_queue_mode(self)
	local waiting = self.ctx:mp_waiting()
	if waiting and not self._was_waiting then
		self.ctx:sfx("queue_start") -- (Airship BedWars' queue sound: the waiting room opens)
	end
	self._was_waiting = waiting
	if waiting then
		self:close_solo_menu(true)
	end
	self._queue:set_visible(waiting)
	self._dock:set_visible(not waiting and not self._solo_open)
	-- (the hub's list has nothing to offer while waiting for a match; phones have no list)
	local list_on = not waiting and not self.ctx.compact
	if self._pub.visible ~= list_on then
		self._pub:set_visible(list_on)
	end
end

function TitleScreen._countdown(self): number
	local cd = tonumber(self._lobby.countdown_s) or 0.0
	return math.max(0.0, cd - (UICtx.msec() - self._lobby_msec) / 1000.0)
end

--- Public-match cards from the lobby list (hub servers).
function TitleScreen._refresh_lobby_cards(self)
	local ctx = self.ctx
	local elapsed = (UICtx.msec() - self._lobbies_msec) / 1000.0
	-- the open lobbies with room (running matches aren't shown: the title screen's spectating went,
	-- 2026-10-19)
	local open = {}
	for _, lb in self._lobbies or {} do
		if lb.live then
			continue
		elseif
			((tonumber(lb.max) or 0) <= 0 or (tonumber(lb.players) or 0) < (tonumber(lb.max) or 0))
			and lb.joinable ~= false
			and math.ceil((tonumber(lb.starts_in) or 0) - elapsed) > TitleScreen.JOIN_CLOSE_S
		then
			-- (a lobby that filled up, or whose joins closed while the list counted down here, is
			-- hidden: the next one is the one to join)
			table.insert(open, lb)
		end
	end
	-- Quick Play: a card per kind of public match on offer (the free-for-all, World's,
	-- the team game), showing the soonest of the lobbies its JOIN may seat in; JOIN asks the hub for a
	-- seat in that kind, and with every match of it full the player waits in line (CANCEL).
	local soonest: { [string]: any } = {}
	local has_team = false
	for _, lb in open do
		local k = if lb.mode == "team" or lb.mode == "world" then lb.mode else "ffa"
		soonest[k] = soonest[k] or lb
		has_team = has_team or k == "team"
	end
	-- PUBLIC MATCH takes World's seats too (the server's LobbyRules.takes_from; 2026-10-19: the World
	-- and PUBLIC MATCH buttons can still put players into the same match):
	-- its next match is World's when that starts sooner (a tie: the free-for-all, as the server picks)
	local cards_of: { [string]: any } = table.clone(soonest)
	local w, f = soonest.world, soonest.ffa
	if w ~= nil and (f == nil or (tonumber(w.starts_in) or 0) < (tonumber(f.starts_in) or 0)) then
		cards_of.ffa = w
	end
	local kinds = self._kinds or (if has_team then { "ffa", "team" } else { "ffa" })
	-- phones with three kinds side by side: each card is only its title and status line (the whole
	-- card is the button), or the titles and lines were cut to "GIANT W", "World ·…" (2026-10-19)
	self._tight = ctx.compact and #kinds >= 3
	for i, card in self._cards do
		local kind = kinds[i]
		card.mode = kind
		if i >= 2 then
			card.btn:set_visible(kind ~= nil)
		end
		if kind == nil then
			card.lobby = nil
			continue
		end
		card.lobby = cards_of[kind]
		self:_refresh_kind_card(card, kind, cards_of[kind], elapsed)
	end
end

--- One Quick Play card: the kind's soonest lobby with room (`l`, nil: none listed — JOIN still puts
--- the player in line), or what the player's ask is doing.
function TitleScreen._refresh_kind_card(self, card: { [string]: any }, kind: string, l: any?, elapsed: number)
	local ctx = self.ctx
	-- (the short lines: phones, and this fork's list on the left, which is no wider than a phone's card)
	local short = ctx.compact or self._dock_variant == "hub_list"
	local pub = self._public
	local mine = pub.state ~= "idle" and pub.mode == kind
	local busy_other = pub.state ~= "idle" and not mine
	local follower = self._in_party and not self._party_leader
	-- the map: the one we are going to once seated, else the soonest with room (none while in line:
	-- every match of the kind is full)
	local going = mine and pub.state == "going" and type(pub.info) == "table"
	local map = if going
		then pub.info.map
		elseif kind == "world" then TitleScreen.WORLD_MAP
		elseif mine and pub.state == "line" then nil
		else (if l then l.map else nil)
	local map_name = if going
		then pub.info.map_name
		elseif kind == "world" then "World"
		else (if l then (l.map_name or l.map) else nil)
	-- a free-for-all is any map: its card isn't titled with the next one, which a seat may not be in
	-- (a player, 2026-10-19, kept joining maps they didn't want to play); the status line names it
	local next_map = nil
	if kind == "ffa" and not going then
		next_map = map_name
		map, map_name = nil, nil
	end
	local tight = self._tight == true
	if tight then
		card.icon:set_visible(false)
		card.thumb_node:set_visible(false)
		card.title:set_text(
			if going then tostring(map_name or map)
				elseif kind == "team" then "Team game"
				elseif kind == "world" then "World"
				else "Public match"
		)
	elseif map ~= nil then
		card.icon:set_visible(false)
		card.thumb_node:set_visible(true)
		local e = UIMaps.get(map)
		card.thumb.Image = if e and e.thumb then e.thumb else ""
		card.title:set_text(tostring(map_name or map))
	else
		card.icon:set_visible(true)
		card.thumb_node:set_visible(false)
		card.title:set_text(if kind == "team" then "Team game" elseif kind == "world" then "World" else "Public match")
	end
	-- a team game: its teams first ("4 Teams", "Duos", "Humans Vs Nations")
	local teams = if l ~= nil and l.mode == "team" and l.teams ~= nil
		then (
			if type(l.teams) == "number"
				then string.format("%d Teams", l.teams)
				elseif l.teams == "Humans Vs Nations" and short then "H vs N"
				else tostring(l.teams)
		)
		else nil
	local text
	if mine and pub.state == "line" then
		local w = UITheme.fmt_time(math.max(0, math.floor((UICtx.msec() - self._public_since) / 1000)))
		text = if short then ("In line  ·  " .. w) else ("Waiting for a free seat  ·  " .. w)
	elseif mine then
		text = if pub.state == "going" then "Joining…" else "Finding a seat…"
	elseif l ~= nil then
		local left = math.max(0, math.ceil((tonumber(l.starts_in) or 0) - elapsed))
		local players = string.format("%d / %d players", tonumber(l.players) or 0, tonumber(l.max) or 0)
		if teams ~= nil then
			text = if short
				then string.format("%s · %d/%d · %s", teams, tonumber(l.players) or 0, tonumber(l.max) or 0, UITheme.fmt_time(left))
				else string.format("%s  ·  %s  ·  %s", teams, players, UITheme.fmt_time(left))
		else
			text = if short
				then string.format("%d/%d  ·  %s", tonumber(l.players) or 0, tonumber(l.max) or 0, UITheme.fmt_time(left))
				else string.format("%s  ·  starts in %s", players, UITheme.fmt_time(left))
			if next_map ~= nil and self._dock_variant == "hub_list" then
				-- (the list's line is short: seats and time first, the map is what the cut takes)
				text = text .. "  ·  " .. tostring(next_map)
			elseif next_map ~= nil then
				text = (if short then "" else "Next: ") .. tostring(next_map) .. "  ·  " .. text
			end
		end
	else
		text = if short then "Next match soon" else "Next match opening soon"
	end
	if tight and mine and pub.state == "line" then
		-- (no CANCEL pill here: a press on the card leaves the line, and the line says so)
		text = "In line  ·  " .. UITheme.fmt_time(math.max(0, math.floor((UICtx.msec() - self._public_since) / 1000))) .. "  ·  tap to cancel"
	end
	card.status:set_text(text)
	UITheme.set_swatch_color(card.dot, if l ~= nil or mine then UITheme.GREEN else UITheme.AMBER)
	card.pill:set_visible(not tight)
	card.pill_l:set_text(
		if follower
			then "Leader"
			elseif mine and pub.state == "line" then "Cancel"
			elseif mine then "..."
			elseif teams ~= nil and not short then "Join teams"
			else "Join"
	)
	local ready = not follower and not busy_other and (pub.state == "idle" or (mine and pub.state == "line"))
	card.btn:set_disabled(not ready or self._joining ~= nil)
end

function TitleScreen._refresh_mp(self)
	local ctx = self.ctx
	local short = ctx.compact or self._dock_variant == "hub_list"
	if self._lobbies ~= nil and not ctx:mp_waiting() then
		self:_refresh_lobby_cards()
		return
	end
	-- no lobby list (yet): the first card shows the server status
	self._mp2:set_visible(false)
	self._mp3:set_visible(false)
	self._cards[1].thumb_node:set_visible(false)
	self._cards[1].icon:set_visible(true)
	self._cards[1].lobby = nil
	self._cards[1].mode = nil
	local mpa = ctx:session_call("multiplayer_available")
	local st = ctx:session_call("multiplayer_status")
	local status = if type(st) == "string" then st else (if mpa == true then "connected" else "offline")
	local avail = status == "connected"
	local stage = tostring(self._lobby.stage or "idle")
	local players = self._lobby.players or {}
	local n = #players
	local dot = UITheme.TEXT_3
	local text = ""
	local join = "Join"
	local clickable = avail
	if status == "connecting" then
		dot = UITheme.AMBER
		text = if short then "Connecting…" else "Connecting to server…"
		join = ""
		clickable = false
	elseif not avail then
		text = if short then "Offline" else "Offline  ·  play solo for now"
		join = "Retry"
		clickable = true
	else
		if stage == "lobby" then
			dot = UITheme.AMBER
			local cd = UITheme.fmt_time(math.ceil(self:_countdown()))
			text = if short then ("Next in " .. cd) else string.format("Next match in %s  ·  %d queued", cd, n)
			join = "Queue"
		elseif stage == "spawn" or stage == "playing" then
			dot = UITheme.GREEN
			local el = (tonumber(self._lobby.elapsed_s) or 0.0) + (UICtx.msec() - self._lobby_msec) / 1000.0
			text = if short
				then string.format("%d online  ·  %s", n, UITheme.fmt_time(el))
				else string.format(
					"%d commander%s  ·  in progress %s",
					n,
					if n == 1 then "" else "s",
					UITheme.fmt_time(el)
				)
		elseif stage == "over" then
			dot = UITheme.AMBER
			text = if short then "Match ending" else "Match ending  ·  next one soon"
			join = "Queue"
		else
			dot = UITheme.GREEN
			text = if short then "Server online" else "Server online  ·  start a new match"
			join = "Start"
		end
	end
	self._mp_join:set_visible(join ~= "")
	self._mp_join_l:set_text(join)
	local jc = if avail then UITheme.CYAN else UITheme.TEXT_2
	self._mp_join_l:set_color(jc)
	if self._mp_join_c ~= jc then
		self._mp_join_c = jc
		self._mp_join:add_theme_stylebox_override(
			"panel",
			UITheme.flat(UITheme.c(jc, 0.14), 999, UITheme.c(jc, 0.5), 1, 10.0, 3.0)
		)
	end
	self._mp_status:set_text(text)
	UITheme.set_swatch_color(self._mp_dot, dot)
	self._mp:set_disabled(not clickable)
	self._mp_title:set_color(if avail then UITheme.TEXT else UITheme.TEXT_2)
	-- Queue card
	if ctx:mp_waiting() and self._lobby.kind == "match" then
		-- a public lobby's own server: the waiting room until the match starts
		local e = UIMaps.get(self._lobby.map_id)
		-- a team game says so: "TEAM GAME · 4 TEAMS · FOUR ISLANDS"
		local tm = self._lobby.teams
		local kind = if tm == nil
			then "Public match"
			elseif type(tm) == "number" then string.format("Team game  -  %d teams", tm)
			else "Team game  -  " .. tostring(tm)
		self._q_title:set_text(kind .. "  -  " .. (if e then e.name else "World"))
		local maxp = tonumber(self._lobby.max) or 0
		local votes = tonumber(self._lobby.votes) or 0
		local need = math.max(tonumber(self._lobby.votes_needed) or 1, 1)
		local started = self._lobby.vote_started == true
		if stage == "lobby" then
			self._q_status:set_text(
				(if started then "Voted to start  ·  starting in " else "Match starts in ")
					.. UITheme.fmt_time(math.ceil(self:_countdown()))
			)
		elseif stage == "spawn" or stage == "playing" then
			self._q_status:set_text("Joining the match…")
		else
			self._q_status:set_text("Getting the match ready…")
		end
		local names = {}
		for _, p in ipairs(players) do
			table.insert(names, tostring(p))
		end
		local head = if maxp > 0 then string.format("%d / %d players", n, maxp) else string.format("%d players", n)
		self._q_players:set_text(if n > 0 then (head .. ":  " .. table.concat(names, ", ")) else head)
		self._q_leave:set_text("Leave match")
		-- vote to start: two thirds of the players here start the match in 10 s (MatchServer.VOTE_SHARE)
		local can_vote = stage == "lobby" and self._lobby.spectating ~= true
		self._q_vote:set_visible(can_vote)
		if can_vote then
			local tally = string.format("%d / %d", math.min(votes, need), need)
			local min_players = tonumber(self._lobby.vote_min_players) or 2
			local lonely = (tonumber(self._lobby.vote_players) or n) < min_players
			-- alone: a lone vote may start the match after a short wait (MatchServer.VOTE_SOLO_AFTER_S)
			local solo_in = tonumber(self._lobby.vote_solo_in)
			if solo_in ~= nil then
				solo_in = math.max(0, math.ceil(solo_in - (UICtx.msec() - self._lobby_msec) / 1000.0))
			end
			self._q_vote:set_text(
				if started
					then "Starting…"
					elseif lonely and solo_in ~= nil then "Vote to start in " .. UITheme.fmt_time(solo_in)
					elseif lonely then string.format("Vote to start needs %d players", min_players)
					elseif self._lobby.voted == true then "Voted  ·  " .. tally .. "  (tap to undo)"
					else "Vote to start  ·  " .. tally
			)
			self._q_vote:set_disabled(started or (lonely and self._lobby.voted ~= true))
		end
	elseif ctx:mp_waiting() then
		self._q_vote:set_visible(false)
		self._q_title:set_text("Joining multiplayer")
		self._q_leave:set_text("Leave queue")
		if stage == "lobby" then
			self._q_status:set_text("Match starts in " .. UITheme.fmt_time(math.ceil(self:_countdown())))
		elseif stage == "spawn" or stage == "playing" then
			self._q_status:set_text("Joining the match in progress…")
		elseif stage == "over" then
			self._q_status:set_text("Previous match wrapping up…")
		else
			self._q_status:set_text("Contacting the server…")
		end
		local names = {}
		for _, p in ipairs(players) do
			table.insert(names, tostring(p))
		end
		self._q_players:set_text(
			if n > 0 then ("Commanders: " .. table.concat(names, ", ")) else "You are the first commander here."
		)
	end
end

function TitleScreen._process(self, delta: number)
	if not self.visible then
		return
	end
	if self._sweep_t >= 0.0 then
		self._sweep_t += delta
		local w = self._word.size.X
		local x = -240.0 + (w + 480.0) * math.clamp((self._sweep_t - 3.6) / 1.2, 0.0, 1.0)
		self._word.sweep = x
		self._word:_redraw()
		if self._sweep_t > 4.9 then
			self._sweep_t = -1.0
			self._word.sweep = -10000.0
			self._word:_redraw()
		end
	end
	self._accum += delta
	self._dot_t += delta
	if self._accum >= 0.25 then
		self._accum = 0.0
		self:_refresh_queue_mode()
		self:_refresh_mp()
		self:_refresh_greeting()
		self:_refresh_hub()
		-- the party: on the title itself, not over the waiting room
		local party_on = self._party.state ~= nil and not self.ctx:mp_waiting()
		if self._party.visible ~= party_on then
			self._party:set_visible(party_on)
		end
	end
	self._mp_dot:set_modulate_a(0.55 + 0.45 * (0.5 + 0.5 * math.sin(self._dot_t * 4.0)))
	self:_countdown_ticks()
end

TitleScreen.TICK_FROM_S = 10

--- Public-match waiting room: BedWars' countdown — its tick each second over the last TICK_FROM_S
--- before the match starts, its numbered ticks over the last five, its start sound at zero.
function TitleScreen._countdown_ticks(self)
	local ctx = self.ctx
	if not ctx:mp_waiting() or tostring(self._lobby.stage) ~= "lobby" then
		self._tick_sec = -1
		return
	end
	local sec = math.ceil(self:_countdown())
	local prev = self._tick_sec or -1
	if sec == prev then
		return
	end
	self._tick_sec = sec
	-- (the first reading only arms it; a countdown that jumps back up doesn't tick)
	if prev < 0 or sec >= prev or sec > TitleScreen.TICK_FROM_S then
		return
	end
	if sec <= 0 then
		ctx:sfx("countdown_gamestart", -2.0, 0.0)
	elseif sec <= 5 then
		ctx:sfx("countdown_tick_" .. sec, -2.0, 0.0)
	else
		ctx:sfx("tick", -6.0, 0.0)
	end
end

return TitleScreen
