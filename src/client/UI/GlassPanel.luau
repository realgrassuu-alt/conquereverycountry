--!nonstrict
-- Port of scripts/ui/glass_panel.gd (UIGlass), redrawn as this fork's PANEL.
-- Upstream: a frosted-glass panel (translucent violet navy, 1 px light border, a top sheen, a soft
-- shadow, round corners). This fork: the style preset's panel (UITheme.PANEL; the console, 2026-12-03:
-- a near-opaque dark slate panel with small sharp corners, a 1 px hairline edge, a thin signal-cyan
-- highlight along its top edge and two corner ticks in the accent, and upstream's soft shadow; other
-- presets add a bottom lip, a gloss, a pattern, a gold inner trim, bolts, a gradient edge). The API is
-- upstream's (set_tint / set_border / set_accent / set_sheen), so every component that builds a
-- GlassPanel gets the preset's panel. Lays out its children like a PanelContainer (inside the padding).
--
-- Parts: soft shadow (9-slice) < face (UICorner + inner UIStroke edge; its children: gloss, pattern,
-- trim, bolts) < highlight line / corner ticks / accent stripe < content.

local UITheme = require("./UITheme")
local W = require("./Widgets")

local GlassPanel = W.class(W.Panel)

--- A tint at least this opaque is drawn at PANEL.alpha or more (panels are near-opaque in this fork);
--- fainter ones keep their alpha (a few panels are meant as a light wash).
GlassPanel.SOLID_FROM = 0.5
GlassPanel.PANEL_ALPHA = UITheme.PANEL.alpha
--- Corner ticks: arm length and thickness (logical px); only on panels at least TICK_MIN big.
GlassPanel.TICK_LEN = UITheme.PANEL.tick_len
GlassPanel.TICK_W = UITheme.PANEL.tick_w
GlassPanel.TICK_MIN = Vector2.new(72, 40)
--- The top highlight: this share of the width, at most HILITE_MAX px, from the top-left corner.
GlassPanel.HILITE_SHARE = 0.32
GlassPanel.HILITE_MAX = 120.0
--- Bolts (a preset's `rivets`): their size and inset (logical px); only on panels at least BOLT_MIN big.
GlassPanel.BOLT = 4.0
GlassPanel.BOLT_INSET = 6.0
GlassPanel.BOLT_MIN = Vector2.new(96, 56)

local function frame(name: string, z: number, parent: Instance): Frame
	local f = Instance.new("Frame")
	f.Name = name
	f.BorderSizePixel = 0
	f.AnchorPoint = Vector2.zero
	f.ZIndex = z
	f.Active = false
	f.Parent = parent
	return f
end

--- UIGlass.new(pad_h = 16, pad_v = 12, r = R_LG, frost = true, shadow_size = 18). (`frost` is kept for
--- the API; `shadow_size` 0 = no shadow.)
function GlassPanel.new(pad_h: number?, pad_v: number?, r: number?, frost: boolean?, shadow_size: number?)
	local self = setmetatable({}, GlassPanel.__mt)
	W.Control._init(self)
	W.Panel._init_panel(self)
	local P = UITheme.PANEL
	self.radius = r or UITheme.R_LG
	self.tint = UITheme.GLASS
	self.border_color = UITheme.EDGE
	--- Optional accent stripe on the left edge (alliance cards, alerts...). Alpha 0 = none.
	self.accent = UITheme.CLEAR
	self.accent_width = 3.0
	--- the top highlight line and the corner ticks
	self.sheen = true
	self._frost = if frost == nil then true else frost
	self._shadow_size = if shadow_size == nil then 18 else shadow_size
	local ph, pv = pad_h or 16.0, pad_v or 12.0
	self._pad4 = { ph, pv, ph, pv }
	self:set_mouse_filter(W.MOUSE_STOP)
	self._shadow = W.StyleView.new(self, 1)
	self:_set_shadow()
	local g = self.gui
	local bg = frame("Glass", 2, g)
	self._bg = bg
	self._bg_corner = Instance.new("UICorner")
	self._bg_corner.Parent = bg
	local stroke = Instance.new("UIStroke")
	stroke.ApplyStrokeMode = Enum.ApplyStrokeMode.Border
	pcall(function()
		(stroke :: any).BorderStrokePosition = Enum.BorderStrokePosition.Inner
	end)
	stroke.LineJoinMode = Enum.LineJoinMode.Miter
	stroke.Parent = bg
	self._stroke = stroke
	if P.stroke_grad ~= nil then
		-- a gradient edge (holo: cyan into magenta)
		local sg = Instance.new("UIGradient")
		sg.Color = ColorSequence.new(P.stroke_grad[1], P.stroke_grad[2])
		sg.Rotation = 20
		sg.Parent = stroke
	end
	if (P.lip or 0) > 0 then
		-- the bottom lip: the face's own fill steps to the lip colour near the bottom (rounded corners kept)
		local lg = Instance.new("UIGradient")
		lg.Rotation = 90
		lg.Parent = bg
		self._lip_grad = lg
	end
	if (P.gloss or 0) > 0 then
		local gl = frame("Gloss", 2, bg)
		gl.BackgroundColor3 = Color3.new(1, 1, 1)
		local gg = Instance.new("UIGradient")
		gg.Rotation = 90
		gg.Transparency = NumberSequence.new({
			NumberSequenceKeypoint.new(0.0, 0.0),
			NumberSequenceKeypoint.new(0.4, 0.6),
			NumberSequenceKeypoint.new(1.0, 1.0),
		})
		gg.Parent = gl
		self._gloss_corner = Instance.new("UICorner")
		self._gloss_corner.Parent = gl
		self._gloss = gl
	end
	if P.texture ~= nil and (P.tex_alpha or 0) > 0 then
		local im = Instance.new("ImageLabel")
		im.Name = "Pattern"
		im.BorderSizePixel = 0
		im.BackgroundTransparency = 1
		im.Active = false
		im.ZIndex = 2
		self._tex_corner = Instance.new("UICorner")
		self._tex_corner.Parent = im
		im.Parent = bg
		if not UITheme.paint_pattern(im, P.texture) then
			im.Visible = false
			self._tex_off = true
		end
		self._tex = im
	end
	if P.trim ~= nil then
		-- an inner hairline (royal's gold trim)
		local tr = frame("Trim", 2, bg)
		tr.BackgroundTransparency = 1
		self._trim_corner = Instance.new("UICorner")
		self._trim_corner.Parent = tr
		local ts = Instance.new("UIStroke")
		ts.ApplyStrokeMode = Enum.ApplyStrokeMode.Border
		ts.Thickness = 1
		ts.Parent = tr
		self._trim_stroke = ts
		self._trim = tr
	end
	if P.rivets ~= nil then
		self._bolts = {}
		for i = 1, 4 do
			local b = frame("Bolt" .. i, 3, bg)
			local bc = Instance.new("UICorner")
			bc.CornerRadius = UDim.new(0.5, 0)
			bc.Parent = b
			self._bolts[i] = b
		end
	end
	-- the thin accent highlight along the top edge, fading out to the right ("left"), out to both ends
	-- ("center") or even ("full")
	local line = frame("Hilite", 4, g)
	line.BackgroundColor3 = UITheme.AMBER
	local lg = Instance.new("UIGradient")
	if P.hilite == "center" then
		lg.Transparency = NumberSequence.new({
			NumberSequenceKeypoint.new(0.0, 1.0),
			NumberSequenceKeypoint.new(0.5, 0.0),
			NumberSequenceKeypoint.new(1.0, 1.0),
		})
	elseif P.hilite == "full" then
		lg.Transparency = NumberSequence.new({
			NumberSequenceKeypoint.new(0.0, 0.5),
			NumberSequenceKeypoint.new(0.15, 0.0),
			NumberSequenceKeypoint.new(0.85, 0.0),
			NumberSequenceKeypoint.new(1.0, 0.5),
		})
	else
		lg.Transparency = NumberSequence.new({
			NumberSequenceKeypoint.new(0.0, 0.0),
			NumberSequenceKeypoint.new(0.6, 0.35),
			NumberSequenceKeypoint.new(1.0, 1.0),
		})
	end
	lg.Parent = line
	self._line = line
	-- corner ticks: top-left (h, v), bottom-right (h, v), then (4-tick presets) top-right, bottom-left
	self._ticks = {}
	for i = 1, 8 do
		local t = frame("Tick" .. i, 4, g)
		t.BackgroundColor3 = UITheme.AMBER
		self._ticks[i] = t
	end
	local acc = frame("Accent", 4, g)
	acc.Visible = false
	self._accent = acc
	self:restyle()
	return self
end

function GlassPanel._set_shadow(self)
	if self._shadow_size > 0 then
		-- a softer, tighter shadow than upstream's (the panels are opaque: it only lifts them off the map)
		local P = UITheme.PANEL
		local st = UITheme.shadow_box(self.radius, math.min(self._shadow_size, P.shadow_size), P.shadow_alpha, P.shadow_dy)
		if P.shadow_color ~= nil and st.shadow ~= nil then
			(st.shadow :: any).color = P.shadow_color
		end
		self._shadow:set(st)
	else
		self._shadow:set(nil)
	end
end

function GlassPanel._pad(self): (number, number, number, number)
	local p = self._pad4
	return p[1], p[2], p[3], p[4]
end

function GlassPanel.set_padding(self, left: number, top: number, right: number, bottom: number)
	self._pad4 = { left, top, right, bottom }
	self:update_minimum_size()
end

function GlassPanel.set_tint(self, c)
	self.tint = c
	self:restyle()
end

--- The edge colour. Upstream's faint light borders (alpha under 0.5) become the preset's edge; a strong
--- colour (an alert's red, an ally's green) is kept.
function GlassPanel.set_border(self, c)
	self.border_color = c
	local b = UITheme.to_rgba(c)
	local own = b.alpha >= 0.5
	if not own then
		b = UITheme.to_rgba(UITheme.EDGE)
	end
	self._stroke.Color = if UITheme.PANEL.stroke_grad ~= nil and not own then Color3.new(1, 1, 1) else b.color
	local sg = self._stroke:FindFirstChildOfClass("UIGradient")
	if sg ~= nil then
		sg.Enabled = not own
	end
	self:_part(self._stroke, "Transparency", b.alpha)
end

function GlassPanel.set_accent(self, c, width: number?)
	self.accent = c
	if width then
		self.accent_width = width
	end
	self:restyle()
end

function GlassPanel.set_sheen(self, on: boolean)
	self.sheen = on
	self:restyle()
end

--- The panel's content margins changed / tint changed: redraw every part.
function GlassPanel.restyle(self)
	local P = UITheme.PANEL
	local t = UITheme.to_rgba(self.tint)
	local a = t.alpha
	if a >= GlassPanel.SOLID_FROM then
		a = if P.fixed then P.alpha else math.max(a, P.alpha)
	end
	self._fill = t.color
	if self._lip_grad ~= nil then
		-- the colour comes from the lip gradient (_render)
		self._bg.BackgroundColor3 = Color3.new(1, 1, 1)
	else
		self._bg.BackgroundColor3 = t.color
	end
	self:_part(self._bg, "BackgroundTransparency", a)
	self:set_border(self.border_color)
	local tick = UITheme.to_rgba(UITheme.TICK)
	local hc = if P.hilite_color ~= nil then UITheme.color3(P.hilite_color) else tick.color
	self._line.BackgroundColor3 = hc
	self:_part(self._line, "BackgroundTransparency", P.hilite_alpha)
	for _, f in self._ticks do
		f.BackgroundColor3 = tick.color
		self:_part(f, "BackgroundTransparency", tick.alpha)
	end
	if self._gloss ~= nil then
		-- (only on solid panels: a light wash stays plain)
		self:_part(self._gloss, "BackgroundTransparency", if t.alpha >= GlassPanel.SOLID_FROM then P.gloss else 0)
	end
	if self._tex ~= nil then
		self:_part(self._tex, "ImageTransparency", if t.alpha >= GlassPanel.SOLID_FROM then P.tex_alpha else 0)
	end
	if self._trim ~= nil then
		local tr = UITheme.to_rgba(P.trim)
		self._trim_stroke.Color = tr.color
		self:_part(self._trim_stroke, "Transparency", tr.alpha)
	end
	if self._bolts ~= nil then
		local bc = UITheme.to_rgba(P.rivets)
		for _, b in self._bolts do
			b.BackgroundColor3 = bc.color
			self:_part(b, "BackgroundTransparency", bc.alpha)
		end
	end
	local acc = UITheme.to_rgba(self.accent)
	self._accent.Visible = acc.alpha > 0
	self._accent.BackgroundColor3 = acc.color
	self:_part(self._accent, "BackgroundTransparency", acc.alpha)
	self:_render()
end

function GlassPanel._on_geometry(self)
	self:_render()
end

function GlassPanel._restyle(self)
	self:_set_shadow()
	self:_render()
end

function GlassPanel._theme_changed(self)
	self:update_minimum_size()
end

function GlassPanel._render(self)
	local w, h = self:px_size()
	if w <= 0 or h <= 0 then
		return
	end
	local P = UITheme.PANEL
	local s = UITheme.scale
	local radius = math.min(self.radius, UITheme.MAX_R)
	local rpx = math.min(math.floor(radius * s + 0.5), math.floor(math.min(w, h) / 2))
	local one = math.max(1, math.floor(s + 0.5))
	self._bg.Size = UDim2.fromOffset(w, h)
	self._bg.Position = UDim2.fromOffset(0, 0)
	self._bg_corner.CornerRadius = UDim.new(0, rpx)
	self._stroke.Thickness = math.max(1, math.floor((P.stroke_w or 1) * s + 0.5))
	if self._lip_grad ~= nil then
		-- the face's colour down to the lip, then the lip's
		local lip_px = math.max(1, math.floor(P.lip * s + 0.5))
		local k = math.clamp(1 - lip_px / h, 0.01, 0.98)
		local face = self._fill or UITheme.color3(self.tint)
		local lc = if P.lip_color ~= nil then UITheme.color3(P.lip_color) else UITheme.lerp(face, UITheme.BLACK, 0.5)
		self._lip_grad.Color = ColorSequence.new({
			ColorSequenceKeypoint.new(0.0, face),
			ColorSequenceKeypoint.new(k - 0.001, face),
			ColorSequenceKeypoint.new(k, lc),
			ColorSequenceKeypoint.new(1.0, lc),
		})
	end
	if self._gloss ~= nil then
		self._gloss.Size = UDim2.fromOffset(w, math.floor(math.min(h * 0.5, 60 * s)))
		self._gloss.Position = UDim2.fromOffset(0, 0)
		self._gloss_corner.CornerRadius = UDim.new(0, rpx)
	end
	if self._tex ~= nil and not self._tex_off then
		self._tex.Size = UDim2.fromOffset(w, h)
		self._tex.Position = UDim2.fromOffset(0, 0)
		self._tex_corner.CornerRadius = UDim.new(0, rpx)
	end
	if self._trim ~= nil then
		local ins = math.floor(P.trim_inset * s + 0.5)
		local big = w > ins * 6 and h > ins * 6
		self._trim.Visible = big
		self._trim.Size = UDim2.fromOffset(w - 2 * ins, h - 2 * ins)
		self._trim.Position = UDim2.fromOffset(ins, ins)
		self._trim_corner.CornerRadius = UDim.new(0, math.max(0, rpx - ins))
	end
	if self._bolts ~= nil then
		local show = w >= GlassPanel.BOLT_MIN.X * s and h >= GlassPanel.BOLT_MIN.Y * s
		local d = math.max(2, math.floor(GlassPanel.BOLT * s + 0.5))
		local ins = math.floor(GlassPanel.BOLT_INSET * s + 0.5)
		local pos = { { ins, ins }, { w - ins - d, ins }, { ins, h - ins - d }, { w - ins - d, h - ins - d } }
		for i, b in self._bolts do
			b.Visible = show
			b.Size = UDim2.fromOffset(d, d)
			b.Position = UDim2.fromOffset(pos[i][1], pos[i][2])
		end
	end
	-- the highlight: just inside the top edge, from the corner's end ("left"), centred ("center") or
	-- along the whole top ("full")
	local lw
	local lx = rpx + one
	if P.hilite == "full" then
		lw = w - 2 * (rpx + one)
	elseif P.hilite == "center" then
		lw = math.min(GlassPanel.HILITE_MAX * 1.6 * s, w * 0.5)
		lx = math.floor((w - lw) / 2)
	else
		lw = math.min(GlassPanel.HILITE_MAX * s, w * GlassPanel.HILITE_SHARE)
	end
	local lh = math.max(1, math.floor((P.hilite_w or 1) * s + 0.5))
	self._line.Visible = self.sheen and P.hilite ~= "none" and lw > 8
	self._line.Position = UDim2.fromOffset(lx, one)
	self._line.Size = UDim2.fromOffset(math.floor(lw), lh)
	-- corner ticks (only on panels big enough to carry them)
	local n = P.ticks or 0
	local show_ticks = n > 0 and self.sheen and w >= GlassPanel.TICK_MIN.X * s and h >= GlassPanel.TICK_MIN.Y * s
	local tl = math.floor((P.tick_len or GlassPanel.TICK_LEN) * s + 0.5)
	local tw = math.max(1, math.floor((P.tick_w or GlassPanel.TICK_W) * s + 0.5))
	local ti = math.floor((P.tick_inset or 0) * s + 0.5)
	local tk = self._ticks
	for i, f in tk do
		f.Visible = show_ticks and (i <= 4 or n >= 4)
	end
	if show_ticks then
		-- top left: along the top and down the left side
		tk[1].Position = UDim2.fromOffset(ti, ti)
		tk[1].Size = UDim2.fromOffset(tl, tw)
		tk[2].Position = UDim2.fromOffset(ti, ti)
		tk[2].Size = UDim2.fromOffset(tw, tl)
		-- bottom right
		tk[3].Position = UDim2.fromOffset(w - ti - tl, h - ti - tw)
		tk[3].Size = UDim2.fromOffset(tl, tw)
		tk[4].Position = UDim2.fromOffset(w - ti - tw, h - ti - tl)
		tk[4].Size = UDim2.fromOffset(tw, tl)
		if n >= 4 then
			-- top right
			tk[5].Position = UDim2.fromOffset(w - ti - tl, ti)
			tk[5].Size = UDim2.fromOffset(tl, tw)
			tk[6].Position = UDim2.fromOffset(w - ti - tw, ti)
			tk[6].Size = UDim2.fromOffset(tw, tl)
			-- bottom left
			tk[7].Position = UDim2.fromOffset(ti, h - ti - tw)
			tk[7].Size = UDim2.fromOffset(tl, tw)
			tk[8].Position = UDim2.fromOffset(ti, h - ti - tl)
			tk[8].Size = UDim2.fromOffset(tw, tl)
		end
	end
	local acc = UITheme.to_rgba(self.accent)
	if acc.alpha > 0 then
		local inset = math.min(radius, h / s / 2) * 0.55
		local ah = math.max(h / s - inset * 2, 2)
		self._accent.Position = UDim2.fromOffset(math.floor(s + 0.5), math.floor(inset * s + 0.5))
		self._accent.Size = UDim2.fromOffset(math.floor(self.accent_width * s + 0.5), math.floor(ah * s + 0.5))
	end
	self._shadow:render()
end

return GlassPanel
