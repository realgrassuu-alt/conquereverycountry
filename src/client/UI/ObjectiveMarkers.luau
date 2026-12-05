--!nonstrict
-- A story mission's objective spots on the live map (this fork, round 5; UI/ObjectiveRun says where):
-- a marker on each spot that is still to be taken (a glyph on a dark disc in the objective's colour,
-- its label under it, a slow pulse), a ring round a zone to hold, and, for a spot off the screen, an
-- arrow at the screen's edge pointing at it with its label. They follow the camera every frame, take
-- no press, and sit under the HUD's cards (UI/CampaignRun puts them first in its HUD layer).
--
--   ObjectiveMarkers.new(ctx)
--   :set_marks(list)      ObjectiveRun.marks(): { tile, label, mark, r? (tiles), friend?, slot }
--   :clear()
--   .shown                markers on the map, arrows at the edges (dev)
--   .safe: (() -> Rect)?  the part of the screen arrows stay inside (logical px; nil: the screen less
--                         an edge margin)

local UITheme = require("./UITheme")
local W = require("./Widgets")
local UICtx = require("./UICtx")

local ObjectiveMarkers = W.class(W.Control)

--- The marker's disc and glyph, the arrow's chevron (logical px); the edge margin; the pulse's beat.
ObjectiveMarkers.DISC = 26.0
ObjectiveMarkers.GLYPH = 15.0
ObjectiveMarkers.ARROW = 22.0
ObjectiveMarkers.MARGIN = 28.0
ObjectiveMarkers.BEAT_S = 1.4
--- The most markers / arrows drawn at once.
ObjectiveMarkers.MAX = 6
--- (round 6 perf) the safe rect is asked again at least this often (s), besides after every layout
ObjectiveMarkers.SAFE_MAX_S = 0.5
--- Off-screen spots with the same label less than this far apart in direction (radians) share an arrow.
ObjectiveMarkers.GROUP_RAD = 0.35

--- A mark's glyph (UiIcons / MapSprites names; a missing one shows the target).
ObjectiveMarkers.GLYPHS = {
	flare = "target",
	flag = "target",
	crossroads = "target",
	depot = "factory",
	dock = "port",
	school = "alliance",
	capital = "crown",
	antenna = "sam",
	relay = "sam",
	key = "crown",
}

local make = UICtx.make
local ERASER = Color3.fromRGB(222, 206, 255)

local function px(v: number): number
	return math.floor(v * UITheme.scale + 0.5)
end

--- A mark's colour: the objective amber (no side colours: an ally's spot and the opponent's look
--- alike), the Eraser's site its violet.
local function color_of(m: any): Color3
	if m.mark == "antenna" then
		return ERASER
	end
	return UITheme.color3(UITheme.AMBER)
end

function ObjectiveMarkers.new(c: any)
	local self = setmetatable({}, ObjectiveMarkers.__mt)
	W.Control._init(self)
	self.ctx = c
	self.name = "ObjectiveMarkers"
	self:set_anchors_and_offsets_preset(W.PRESET_FULL_RECT)
	self:set_mouse_filter(W.MOUSE_IGNORE)
	self._marks = {} :: { any }
	self._pins = {} :: { any }
	self._arrows = {} :: { any }
	self._t = 0.0
	self.shown = { 0, 0 }
	self.safe = nil :: (() -> any)?
	self:set_process(true)
	return self
end

function ObjectiveMarkers._pin(self, i: number): any
	local p = self._pins[i]
	if p ~= nil then
		return p
	end
	local g = self.gui
	local root = make("Frame", {
		Name = "Pin" .. i,
		BackgroundTransparency = 1,
		BorderSizePixel = 0,
		AnchorPoint = Vector2.new(0.5, 0.5),
		Size = UDim2.fromOffset(0, 0),
		Visible = false,
	}, g)
	-- the zone ring (only for a zone)
	local ring = make("Frame", {
		Name = "Zone",
		BackgroundColor3 = Color3.new(1, 1, 1),
		BorderSizePixel = 0,
		AnchorPoint = Vector2.new(0.5, 0.5),
		Position = UDim2.fromScale(0.5, 0.5),
		Visible = false,
	}, root)
	make("UICorner", { CornerRadius = UDim.new(0.5, 0) }, ring)
	local rs = make("UIStroke", { Thickness = math.max(2, px(2.5)), Color = Color3.new(1, 1, 1) }, ring)
	self:_part(ring, "BackgroundTransparency", 0.12)
	self:_part(rs, "Transparency", 0.9)
	-- the pulse round the disc
	local halo = make("Frame", {
		Name = "Halo",
		BackgroundTransparency = 1,
		BorderSizePixel = 0,
		AnchorPoint = Vector2.new(0.5, 0.5),
		Position = UDim2.fromScale(0.5, 0.5),
	}, root)
	make("UICorner", { CornerRadius = UDim.new(0.5, 0) }, halo)
	local hs = make("UIStroke", { Thickness = math.max(2, px(2)), Color = Color3.new(1, 1, 1) }, halo)
	self:_part(hs, "Transparency", 0.0)
	local disc = make("Frame", {
		Name = "Disc",
		BackgroundColor3 = Color3.fromRGB(10, 14, 20),
		BorderSizePixel = 0,
		AnchorPoint = Vector2.new(0.5, 0.5),
		Position = UDim2.fromScale(0.5, 0.5),
		Size = UDim2.fromOffset(px(ObjectiveMarkers.DISC), px(ObjectiveMarkers.DISC)),
		ZIndex = 2,
	}, root)
	make("UICorner", { CornerRadius = UDim.new(0.5, 0) }, disc)
	local ds = make("UIStroke", { Thickness = math.max(2, px(2)), Color = Color3.new(1, 1, 1) }, disc)
	self:_part(disc, "BackgroundTransparency", 0.92)
	local glyph = make("ImageLabel", {
		Name = "Glyph",
		BackgroundTransparency = 1,
		AnchorPoint = Vector2.new(0.5, 0.5),
		Position = UDim2.fromScale(0.5, 0.5),
		Size = UDim2.fromOffset(px(ObjectiveMarkers.GLYPH), px(ObjectiveMarkers.GLYPH)),
		ZIndex = 3,
	}, disc)
	self:_part(glyph, "ImageTransparency", 1.0)
	local label = make("TextLabel", {
		Name = "Label",
		BackgroundTransparency = 1,
		AnchorPoint = Vector2.new(0.5, 0),
		Position = UDim2.new(0.5, 0, 0.5, px(ObjectiveMarkers.DISC * 0.5 + 3)),
		Size = UDim2.fromOffset(px(120), px(16)),
		FontFace = UITheme.font(700),
		TextSize = px(12),
		TextColor3 = Color3.new(1, 1, 1),
		TextStrokeColor3 = Color3.fromRGB(4, 8, 12),
		TextStrokeTransparency = 0.25,
		ZIndex = 3,
	}, root)
	self:_part(label, "TextTransparency", 1.0)
	p = { root = root, ring = ring, rs = rs, halo = halo, hs = hs, disc = disc, ds = ds, glyph = glyph, label = label, key = "" }
	self._pins[i] = p
	return p
end

function ObjectiveMarkers._arrow(self, i: number): any
	local a = self._arrows[i]
	if a ~= nil then
		return a
	end
	local root = make("Frame", {
		Name = "Edge" .. i,
		BackgroundColor3 = Color3.fromRGB(10, 14, 20),
		BorderSizePixel = 0,
		AnchorPoint = Vector2.new(0.5, 0.5),
		Size = UDim2.fromOffset(px(ObjectiveMarkers.ARROW + 8), px(ObjectiveMarkers.ARROW + 8)),
		Visible = false,
	}, self.gui)
	make("UICorner", { CornerRadius = UDim.new(0.5, 0) }, root)
	local st = make("UIStroke", { Thickness = math.max(2, px(2)), Color = Color3.new(1, 1, 1) }, root)
	self:_part(root, "BackgroundTransparency", 0.85)
	local chev = make("ImageLabel", {
		Name = "Chevron",
		BackgroundTransparency = 1,
		AnchorPoint = Vector2.new(0.5, 0.5),
		Position = UDim2.fromScale(0.5, 0.5),
		Size = UDim2.fromOffset(px(ObjectiveMarkers.ARROW * 0.7), px(ObjectiveMarkers.ARROW * 0.7)),
		Image = UITheme.icon("chevron") or "",
		ZIndex = 2,
	}, root)
	self:_part(chev, "ImageTransparency", 1.0)
	local label = make("TextLabel", {
		Name = "Label",
		BackgroundTransparency = 1,
		AnchorPoint = Vector2.new(0.5, 0.5),
		Size = UDim2.fromOffset(px(110), px(14)),
		FontFace = UITheme.font(700),
		TextSize = px(11),
		TextColor3 = Color3.new(1, 1, 1),
		TextStrokeColor3 = Color3.fromRGB(4, 8, 12),
		TextStrokeTransparency = 0.25,
		ZIndex = 2,
	}, self.gui)
	self:_part(label, "TextTransparency", 1.0)
	a = { root = root, st = st, chev = chev, label = label }
	self._arrows[i] = a
	return a
end

function ObjectiveMarkers.set_marks(self, list: { any }?)
	self._marks = list or {}
end

function ObjectiveMarkers.clear(self)
	self._marks = {}
	for _, p in self._pins do
		p.root.Visible = false
	end
	for _, a in self._arrows do
		a.root.Visible = false
		a.label.Visible = false
	end
	self.shown = { 0, 0 }
end

-- (round 6 perf, agent R: one argument list for every call, not a new table per mark per frame)
local screen_args = { 0 }

--- Where a tile is on the screen (logical px, even off it), or nil without a map.
function ObjectiveMarkers._screen(self, tile: number): Vector2?
	local ctx = self.ctx
	screen_args[1] = tile
	local v = ctx:world_call("screen_pos_of_tile", screen_args)
	if typeof(v) ~= "Vector2" then
		return nil
	end
	return ctx:to_logical(v)
end

function ObjectiveMarkers._process(self, delta: number)
	self._t += delta
	local marks = self._marks
	if #marks == 0 then
		if self.shown[1] + self.shown[2] > 0 then
			self:clear()
		end
		return
	end
	local ctx = self.ctx
	local vp = ctx.vp
	if vp == nil or vp.X <= 0 or vp.Y <= 0 then
		return
	end
	local ins = ctx.insets or { x = 0, y = 0, z = 0, w = 0 }
	local M = ObjectiveMarkers.MARGIN
	-- (round 6 perf, agent R) the safe rect asks panels where they are (get_global_rect / top_edge),
	-- which laid the whole UI tree out in the middle of the frame whenever anything had changed: now
	-- asked again only after a layout, a new viewport or SAFE_MAX_S, else last frame's rect
	local safe = nil
	if self.safe ~= nil then
		local gen = W.stats.full_layouts
		if self._safe_gen ~= gen or self._safe_vp ~= vp or self._t - (self._safe_t or -1e9) >= ObjectiveMarkers.SAFE_MAX_S then
			self._safe_rect = self.safe()
			self._safe_gen = W.stats.full_layouts
			self._safe_vp = vp
			self._safe_t = self._t
		end
		safe = self._safe_rect
	end
	local x0 = if safe ~= nil then safe.Min.X else ins.x + M
	local y0 = if safe ~= nil then safe.Min.Y else ins.y + M + 40
	local x1 = if safe ~= nil then safe.Max.X else vp.X - ins.z - M
	local y1 = if safe ~= nil then safe.Max.Y else vp.Y - ins.w - M - 60
	local cx, cy = (x0 + x1) * 0.5, (y0 + y1) * 0.5
	local np, na = 0, 0
	-- (spots off the screen in about the same direction with the same label share one arrow: "Depot x3")
	-- (round 6 perf, agent R: the groups' tables are kept from frame to frame; an arrow's text is
	-- written once at the end, and only when it changed: it was written up to three times a frame,
	-- "Depot", "Depot x2", "Depot x3", each a new text for the engine to shape)
	local groups = self._groups
	if groups == nil then
		groups = {}
		self._groups = groups
	end
	local ng = 0
	local k = (self._t / ObjectiveMarkers.BEAT_S) % 1.0
	for i, m in marks do
		if i > ObjectiveMarkers.MAX then
			break
		end
		local at = self:_screen(m.tile)
		if at == nil then
			continue
		end
		local col = color_of(m)
		local inside = at.X >= x0 and at.X <= x1 and at.Y >= y0 and at.Y <= y1
		if inside then
			np += 1
			local p = self:_pin(np)
			-- (round 6 perf: compared field by field, no "mark|label" string per pin per frame)
			if p.key_mark ~= (m.mark or "") or p.key_label ~= (m.label or "") then
				p.key_mark = m.mark or ""
				p.key_label = m.label or ""
				p.glyph.Image = UITheme.icon(ObjectiveMarkers.GLYPHS[m.mark] or "target") or UITheme.icon("target") or ""
				p.label.Text = m.label or ""
			end
			p.ds.Color = col
			p.hs.Color = col
			p.glyph.ImageColor3 = col
			p.root.Position = UDim2.fromScale(at.X / vp.X, at.Y / vp.Y)
			p.root.Visible = true
			-- the pulse
			local d = px(ObjectiveMarkers.DISC * (1.0 + 1.3 * k))
			p.halo.Size = UDim2.fromOffset(d, d)
			self:_part(p.hs, "Transparency", (1.0 - k) * 0.8)
			-- a zone: its ring, as wide as its radius on the map now
			if m.r ~= nil and m.r > 0 then
				local W = if ctx.state ~= nil then ctx.state.W else nil
				local edge = if W ~= nil then self:_screen(m.tile + math.floor(m.r)) else nil
				local rpx = if edge ~= nil then math.abs(edge.X - at.X) else 0
				if rpx >= 10 then
					p.ring.Visible = true
					p.ring.Size = UDim2.fromOffset(px(rpx * 2), px(rpx * 2))
					p.ring.BackgroundColor3 = col
					p.rs.Color = col
				else
					p.ring.Visible = false
				end
			else
				p.ring.Visible = false
			end
		else
			local dx, dy = at.X - cx, at.Y - cy
			local ang = math.atan2(dy, dx)
			local label = m.label or ""
			local joined = false
			for gi = 1, ng do
				local g = groups[gi]
				local d = math.abs(ang - g.ang)
				if d > math.pi then
					d = 2 * math.pi - d
				end
				if g.label == label and d < ObjectiveMarkers.GROUP_RAD then
					g.n += 1
					joined = true
					break
				end
			end
			if joined then
				continue
			end
			na += 1
			local a = self:_arrow(na)
			ng += 1
			local g = groups[ng]
			if g == nil then
				g = {}
				groups[ng] = g
			end
			g.ang, g.label, g.n, g.arrow = ang, label, 1, a
			-- on the edge of the safe rect, on the line from its middle to the spot
			local hw, hh = (x1 - x0) * 0.5, (y1 - y0) * 0.5
			local s = math.min(if dx ~= 0 then hw / math.abs(dx) else math.huge, if dy ~= 0 then hh / math.abs(dy) else math.huge)
			local ex, ey = cx + dx * s, cy + dy * s
			a.root.Position = UDim2.fromScale(ex / vp.X, ey / vp.Y)
			a.root.Visible = true
			a.st.Color = col
			a.chev.ImageColor3 = col
			a.chev.Rotation = math.deg(math.atan2(dy, dx)) - 90
			-- (the label on the inside of the arrow)
			local len = math.max(1e-3, math.sqrt(dx * dx + dy * dy))
			local lx, ly = ex - dx / len * 30, ey - dy / len * 24
			a.label.Position = UDim2.fromScale(lx / vp.X, ly / vp.Y)
			a.label.TextColor3 = col
			a.label.Visible = (m.label or "") ~= ""
		end
	end
	for gi = 1, ng do
		local g = groups[gi]
		local t = if g.n > 1 then string.format("%s x%d", g.label, g.n) else g.label
		local a = g.arrow
		if a.shown_text ~= t then
			a.shown_text = t
			a.label.Text = t
		end
		g.arrow = nil
	end
	for j = np + 1, #self._pins do
		self._pins[j].root.Visible = false
	end
	for j = na + 1, #self._arrows do
		self._arrows[j].root.Visible = false
		self._arrows[j].label.Visible = false
	end
	local shown = self.shown
	shown[1], shown[2] = np, na
end

return ObjectiveMarkers
