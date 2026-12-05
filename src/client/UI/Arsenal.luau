--!nonstrict
-- The Arsenal (2026-10-04: units like Artillery and special nukes, unlocked by grinding Stars or
-- with Robux): a modal for the items of Data/Arsenal. It opens from the
-- title (ArsenalButton), from the command bar's SHOP button, and on its item when a locked unit is
-- pressed in a match.
--
-- One item at a time (2026-10-24: the old menu was so confusing that players opened it and bought
-- nothing; of 4.63M opens in a week,
-- 164K pressed a price). It was a grid of eight cards, each with an unlabeled Stars pill and an
-- unlabeled Robux pill under a small busy scene.
--   list     on the left, the items grouped NUKES / ARMY / BOOSTS: each a row with its render, its name
--            and what it takes: OWNED, its Stars when the player has enough, else its Robux price. A
--            press shows it on the right.
--   item     on the right: what it does in a match, playing big (UI/ArsenalDemo); its name, what kind
--            of thing it is and FOREVER; one plain sentence (Data/Arsenal `plain`) and two facts. Then
--            one big BUY NOW button with the Robux price, and under it the other way: OR UNLOCK WITH
--            ★ 20,000 when the player has the Stars (a press asks once more, the second spends them),
--            else how far along they are with a bar. An item the player has reads OWNED.
--   header   the title, one line of what this is, the Stars balance, close.
-- It opens on the item it was asked for, else the first one the player's Stars can unlock, else the
-- first one they don't have. An unlock (Session.unlocked, however it was bought) flashes its item.
-- It closes from its close button only (this fork: a press outside the window does nothing).
-- Signals: closed.
local UITheme = require("./UITheme")
local W = require("./Widgets")
local GlassPanel = require("./GlassPanel")
local UICtx = require("./UICtx")
local Signal = UITheme.core("Signal")

local IS_ROBLOX = typeof(game) == "Instance"
local function shared(name: string): any
	if IS_ROBLOX then
		return require((game :: any):GetService("ReplicatedStorage"):WaitForChild("Airfront").Data[name]) :: any
	end
	return (require :: any)("../../shared/Data/" .. name)
end
local Catalog = shared("Arsenal")
local Products = shared("Products")
local Prices = require("./Prices")
local ArsenalDemo = require("./ArsenalDemo")
local FrameClock = require("../Map/FrameClock")
local TweenService = if IS_ROBLOX then game:GetService("TweenService") else nil

local Art: any = (function()
	local ok, m = pcall(function()
		if IS_ROBLOX then
			return require((game :: any):GetService("ReplicatedStorage"):WaitForChild("Airfront").Assets.ArsenalArt)
		end
		return (require :: any)("../../shared/Assets/ArsenalArt")
	end)
	return if ok and type(m) == "table" then m else {}
end)()

local Arsenal = W.class(W.Control)

--- The list's groups, in order: a heading and the kinds in it.
Arsenal.GROUPS = {
	{ "Nukes", { nuke = true } },
	{ "Army", { call = true, structure = true, strike = true } },
	{ "Boosts", { boost = true } },
}
--- (this fork) the Buy button's top sheen (off: the console's buttons are flat)
Arsenal.BUY_SHEEN = false
Arsenal.KIND_TAGS = { structure = "Building", nuke = "Nuke", call = "Order", strike = "Strike", boost = "Boost" }
--- (round 5) a campaign reward's row label until it is earned, by its mission
Arsenal.CAMPAIGN_ROW = { m03 = "Act I", m07 = "Act II", m10 = "Act III" }
--- Under the title.
Arsenal.SUBTITLE = "Unlock once, keep it forever. Earn Stars by playing matches."
--- Logical px: the list's width, a row's height, the item's width and its preview's height (desktop);
--- phones put the preview beside the words.
Arsenal.LIST_W = 236
Arsenal.LIST_W_PHONE = 190
Arsenal.ROW_H = 46
Arsenal.ROW_H_PHONE = 38
Arsenal.DETAIL_W = 470
Arsenal.PREVIEW_H = 228
--- (round 7, the owner: "ARSENAL/SHOP is way too long just make stuff scrolling frames instead of it
--- being this long") The window is as tall as ONE item needs, never as tall as the list: the list
--- scrolls inside it. The item's words and buttons (title, chips, the sentence, BUY NOW, the Stars way,
--- a note) take this much under the preview (desktop) or beside it (phones), logical px.
Arsenal.WORDS_H = 244
Arsenal.WORDS_H_PHONE = 210
--- a phone's item pane at most (the preview beside the words is this tall)
Arsenal.PHONE_H = 260
--- a short screen: the preview gives up height down to this, then the item pane scrolls too
Arsenal.PREVIEW_MIN = 136
--- the body's least height, however short the screen (below it the list and the item both scroll)
Arsenal.BODY_MIN = 120
--- "PRESS AGAIN" stands this long before the Stars button goes back to its price.
Arsenal.CONFIRM_S = 3.0
--- A purchase whose answer never comes gives up after this long (it is still saved on the server).
Arsenal.WAIT_S = 30.0
--- A note under the buttons stays this long.
Arsenal.NOTE_S = 4.0

local FONT_H = UITheme.display(900)
local FONT_B = UITheme.display(700)
local FONT_M = UITheme.font(500)
local GOLD = Color3.fromRGB(255, 200, 61)
local GOLD_DARK = Color3.fromRGB(64, 40, 4)
-- BUY NOW: its face's gradient (top, bottom; brighter under the pointer), its edge, the ink of its
-- text and price. (this fork) The console's signal cyan, flat, like every primary button (was green).
-- (this fork, 2026-12-04) the console's own values; another style preset (UITheme.apply_style) takes
-- them from its tokens instead
local CONSOLE = UITheme.style_id == "console"
local function tok(console: Color3, other: any): Color3
	return if CONSOLE then console else UITheme.color3(other)
end
local GREEN_TOP = tok(Color3.fromRGB(40, 220, 236), UITheme.lerp(UITheme.AMBER, UITheme.AMBER_HI, 0.2))
local GREEN_BOTTOM = tok(Color3.fromRGB(22, 200, 218), UITheme.AMBER)
local GREEN_TOP_HI = tok(Color3.fromRGB(104, 236, 246), UITheme.AMBER_HI)
local GREEN_BOTTOM_HI = tok(Color3.fromRGB(44, 216, 232), UITheme.lerp(UITheme.AMBER, UITheme.AMBER_HI, 0.35))
local GREEN_LIP = tok(Color3.fromRGB(110, 234, 245), UITheme.AMBER_HI)
local GREEN_INK = tok(Color3.fromRGB(2, 22, 27), UITheme.INK)
local OWNED_GREEN = tok(Color3.fromRGB(110, 230, 155), UITheme.GREEN)
local WHITE = Color3.new(1, 1, 1)
--- text on the window (white on the console's dark)
local TXT = tok(WHITE, UITheme.TEXT)
local MUTED = tok(Color3.fromRGB(160, 178, 190), UITheme.TEXT_2)
-- (rows, chips and bars: upstream's navy 24 33 58 / 38 53 90 / 44 58 94 / 28 38 64; this fork's console slate)
local ROW = tok(Color3.fromRGB(22, 30, 38), UITheme.lerp(UITheme.RAISED, UITheme.color3(UITheme.GLASS_SOLID), 0.35))
local ROW_ON = tok(Color3.fromRGB(34, 47, 59), UITheme.RAISED_HI)
local CHIP = tok(Color3.fromRGB(32, 44, 56), UITheme.RAISED)
local BAR_OFF = tok(Color3.fromRGB(34, 46, 58), UITheme.RAISED_HI)
local BAR_LIP = tok(Color3.fromRGB(60, 80, 96), UITheme.lerp(UITheme.RAISED_HI, UITheme.TEXT_3, 0.4))
--- the dark a preview's ground fades into
local NIGHT = tok(Color3.fromRGB(6, 10, 14), UITheme.lerp(UITheme.color3(UITheme.GLASS_SOLID), UITheme.BLACK, 0.3))
local PLAIN = tok(Color3.fromRGB(214, 222, 240), UITheme.lerp(UITheme.TEXT, UITheme.TEXT_2, 0.3))
--- the price pill on BUY NOW (dark under white figures)
local PILL = tok(Color3.fromRGB(2, 22, 27), UITheme.lerp(UITheme.AMBER_LO, UITheme.BLACK, 0.55))
--- a preset with lipped buttons (UITheme.BUTTON.lip) paints the Buy bar's lip, darker than its face
local SHOW_LIP = (UITheme.BUTTON.lip or 0) > 0
local LIP_ON = UITheme.lerp(UITheme.AMBER, UITheme.BLACK, UITheme.BUTTON.lip_k or 0.45)
local LIP_OFF = UITheme.lerp(UITheme.RAISED_HI, UITheme.BLACK, UITheme.BUTTON.lip_k or 0.45)
local ROBUX = "rbxasset://textures/ui/common/robux@3x.png"

local function c3(hex: number): Color3
	return Color3.fromRGB((hex // 65536) % 256, (hex // 256) % 256, hex % 256)
end

local function new(class: string, props: { [string]: any }, parent: Instance?): any
	local i = Instance.new(class)
	UITheme.raw_props(props) -- (this fork) display-face sizes
	for k, v in props do
		(i :: any)[k] = v
	end
	if parent then
		i.Parent = parent
	end
	return i
end

local function tween(inst: Instance, t: number, props: { [string]: any }, style: Enum.EasingStyle?)
	if TweenService ~= nil then
		TweenService:Create(inst, TweenInfo.new(t, style or Enum.EasingStyle.Quad, Enum.EasingDirection.Out), props)
			:Play()
	end
end

--- 12345 -> "12,345".
function Arsenal.commas(n: number): string
	local s = tostring(math.floor(math.abs(n) + 0.5))
	local out = string.reverse((string.gsub(string.reverse(s), "(%d%d%d)", "%1,")))
	if string.sub(out, 1, 1) == "," then
		out = string.sub(out, 2)
	end
	return if n < 0 then "-" .. out else out
end

--- 20000 -> "20K", 1500 -> "1,500" (a list row's room).
function Arsenal.short(n: number): string
	if n >= 10000 and n % 1000 == 0 then
		return Arsenal.commas(n / 1000) .. "K"
	end
	return Arsenal.commas(n)
end

--- The item the window opens on: `focus`, else the first the player's Stars can unlock, else the first
--- they don't have, else the first.
function Arsenal.pick(inv: any, focus: string?): string
	if focus ~= nil and Catalog.item(focus) ~= nil then
		return focus
	end
	local unlocks = inv.unlocks or {}
	local stars = inv.stars or 0
	for _, it in Catalog.ITEMS do
		if not unlocks[it.key] and it.stars ~= nil and stars >= it.stars then
			return it.key
		end
	end
	for _, it in Catalog.ITEMS do
		if not unlocks[it.key] and it.campaign == nil then
			return it.key
		end
	end
	return Catalog.ITEMS[1].key
end

function Arsenal.new(c: any)
	local self = setmetatable({}, Arsenal.__mt)
	W.Control._init(self)
	self.ctx = c
	self.closed = Signal.new()
	self.is_open = false
	--- the list's rows: key -> parts
	self._rows = {} :: { [string]: any }
	--- the item shown on the right, and its parts
	self._sel = nil :: string?
	self._detail = nil :: any
	--- { key, how = "stars" | "robux", product?, since }: a purchase on its way
	self._pending = nil :: any
	--- key whose Stars button reads "PRESS AGAIN", and until when
	self._confirm = nil :: string?
	self._confirm_until = 0.0
	self._note = nil :: string?
	self._note_until = 0.0
	-- (Roblox's prices arrive a moment after the first look, and move with its price tests)
	self:_connect(Prices.changed:Connect(function()
		if self.is_open then
			self:_refresh()
		end
	end))
	self._focus = nil :: string?
	self._from = "title"
	--- items whose row was pressed this visit (each reported once)
	self._viewed = {} :: { [string]: boolean }
	self:set_anchors_and_offsets_preset(W.PRESET_FULL_RECT)
	self:set_mouse_filter(W.MOUSE_STOP)
	self:set_visible(false)
	self._dim = W.Shade.new(UITheme.rgba(0.01, 0.015, 0.05, 0.8))
	self._dim:set_anchors_and_offsets_preset(W.PRESET_FULL_RECT)
	-- (this fork) a press outside the window does nothing: a window closes by its close button only
	-- (the owner: "if you click outside the frame it closes and u can click stuff underneath"). The
	-- dim still takes the press, so nothing under the window gets it.
	self._dim.gui_input:Connect(function() end)
	self:add_child(self._dim)
	self._panel = GlassPanel.new(20.0, 16.0, 18, true, 34)
	self._panel:set_tint(UITheme.c(UITheme.WINDOW, 0.97))
	self:add_child(self._panel)
	local v = UITheme.vbox(12)
	self._v = v
	self._panel:add_child(v)
	-- head: the title, what this is, the Stars balance, close
	local head = UITheme.hbox(12)
	local icon = UITheme.icon_rect("arsenal", 26.0, UITheme.GOLD)
	icon.size_flags_vertical = W.SHRINK_CENTER
	head:add_child(icon)
	local tv = UITheme.vbox(0)
	tv.size_flags_horizontal = W.EXPAND_FILL
	tv.size_flags_vertical = W.SHRINK_CENTER
	local title = UITheme.label("Arsenal", 20, 800, UITheme.TEXT, 1)
	tv:add_child(title)
	self._sub = UITheme.label(Arsenal.SUBTITLE, 12, 500, UITheme.TEXT_2)
	tv:add_child(self._sub)
	head:add_child(tv)
	local bal = GlassPanel.new(12.0, 6.0, 999, false, 0)
	bal:set_tint(UITheme.rgba(1.0, 0.78, 0.24, 0.12))
	bal.size_flags_vertical = W.SHRINK_CENTER
	local bh = UITheme.hbox(6)
	local star = UITheme.icon_rect("star", 16.0, UITheme.GOLD)
	star.size_flags_vertical = W.SHRINK_CENTER
	bh:add_child(star)
	self._balance = UITheme.label("0", 16, 800, UITheme.GOLD)
	self._balance.size_flags_vertical = W.SHRINK_CENTER
	bh:add_child(self._balance)
	bal:add_child(bh)
	self._balance_pill = bal
	head:add_child(bal)
	-- (this fork) the console close control every window has
	local close = UITheme.close_button(34.0)
	close.size_flags_vertical = W.SHRINK_CENTER
	close.pressed:Connect(function()
		self:close()
	end)
	head:add_child(close)
	v:add_child(head)
	-- body: the list | the item
	local body = UITheme.hbox(14)
	v:add_child(body)
	local list_host = W.Control.new()
	list_host:set_mouse_filter(W.MOUSE_PASS)
	self._list_host = list_host
	body:add_child(list_host)
	self._list = new("ScrollingFrame", {
		Name = "ArsenalList",
		BackgroundTransparency = 1,
		BorderSizePixel = 0,
		Size = UDim2.fromScale(1, 1),
		ScrollBarThickness = 5,
		ScrollBarImageColor3 = WHITE,
		ScrollBarImageTransparency = 0.45,
		AutomaticCanvasSize = Enum.AutomaticSize.None,
		CanvasSize = UDim2.new(0, 0, 0, 0),
		ScrollingDirection = Enum.ScrollingDirection.Y,
		ZIndex = 40,
	}, list_host.gui)
	new("UIListLayout", { SortOrder = Enum.SortOrder.LayoutOrder, Padding = UDim.new(0, 4) }, self._list)
	new(
		"UIPadding",
		{ PaddingRight = UDim.new(0, 6), PaddingLeft = UDim.new(0, 2), PaddingTop = UDim.new(0, 2) },
		self._list
	)
	local detail_host = W.Control.new()
	detail_host:set_mouse_filter(W.MOUSE_PASS)
	self._detail_host = detail_host
	body:add_child(detail_host)
	if IS_ROBLOX then
		game:GetService("MarketplaceService").PromptProductPurchaseFinished:Connect(function(_u, product_id, purchased)
			self:_on_prompt_done(product_id, purchased)
		end)
	end
	return self
end

--- The session's inventory, unlock answers and unlocks (UIRoot.setup, when the session exists).
function Arsenal.bind(self, s: any)
	if s == nil or self._bound == s then
		return
	end
	self._bound = s
	s.inventory_changed:Connect(function()
		if self.is_open then
			self:_refresh()
		end
	end)
	s.unlock_result:Connect(function(key: string, ok: boolean, reason: string?)
		self:_on_unlock_result(key, ok, reason)
	end)
	s.unlocked:Connect(function(key: string)
		self:_on_unlocked(key)
	end)
end

function Arsenal._inv(self): any
	local s = self.ctx.session
	return if s ~= nil and s.inventory ~= nil then s.inventory else { stars = 0, unlocks = {}, loaded = false }
end

function Arsenal._report(self, kind: string, a: any?, b: any?)
	local s = self.ctx.session
	if s ~= nil and type(s.report) == "function" then
		s:report(kind, a, b)
	end
end

--- Does the player have item `key`? (bought, or a campaign reward earned: Session.has_unlock)
function Arsenal._owns(self, key: string): boolean
	local s = self.ctx.session
	if s ~= nil and type(s.has_unlock) == "function" then
		return s:has_unlock(key)
	end
	return self:_inv().unlocks[key] == true
end

--- The Robux price of `it` (Roblox's own once it answered), or nil while its product doesn't exist.
function Arsenal._robux(_self, it: any): number?
	local p = Products[it.product]
	if p == nil or p.id == 0 then
		return nil
	end
	return Prices.robux(it.product)
end

-- ---------------------------------------------------------------------------------------------
-- The list
-- ---------------------------------------------------------------------------------------------

function Arsenal._build_list(self)
	for _, ch in self._list:GetChildren() do
		if ch:IsA("GuiObject") then
			ch:Destroy()
		end
	end
	table.clear(self._rows)
	local u = UITheme.scale
	local compact = self.ctx.compact
	local rh = (if compact then Arsenal.ROW_H_PHONE else Arsenal.ROW_H) * u
	local order = 0
	-- (round 7) where each row starts in the list (px), to scroll the item shown into view
	self._row_y = {}
	local y = 2
	for _, g in Arsenal.GROUPS do
		order += 1
		y += math.floor(18 * u) + 4
		new("TextLabel", {
			Name = "Group",
			BackgroundTransparency = 1,
			Text = g[1],
			FontFace = FONT_B,
			TextSize = math.floor(10 * u),
			TextColor3 = MUTED,
			TextXAlignment = Enum.TextXAlignment.Left,
			LayoutOrder = order,
			Size = UDim2.new(1, 0, 0, math.floor(18 * u)),
			ZIndex = 41,
		}, self._list)
		for _, it in Catalog.ITEMS do
			if g[2][it.kind] then
				order += 1
				self._rows[it.key] = self:_row(it, order, rh, u)
				self._row_y[it.key] = y
				y += rh + 4
			end
		end
	end
	-- (its canvas set here, not by AutomaticCanvasSize: _scroll_to may run before Roblox lays it out)
	self._list.CanvasSize = UDim2.fromOffset(0, y + 2)
end

--- (round 7) Scrolls the list so item `key`'s row shows (the window opens on an item far down: a
--- locked unit pressed in a match, a booster from an offer).
function Arsenal._scroll_to(self, key: string?)
	local y = if key ~= nil and self._row_y ~= nil then self._row_y[key] else nil
	if y == nil then
		return
	end
	local u = UITheme.scale
	-- (the list is as tall as the body: apply_layout's height, not AbsoluteWindowSize, which lags a frame)
	local view = (self._detail_view or 400) * u
	local rh = (if self.ctx.compact then Arsenal.ROW_H_PHONE else Arsenal.ROW_H) * u
	local top = self._list.CanvasPosition.Y
	if y < top or y + rh > top + view then
		-- (the row a third of the way down, its group's heading in sight above it)
		self._list.CanvasPosition = Vector2.new(0, math.max(0, y - view / 3))
	end
end

function Arsenal._row(self, it: any, order: number, rh: number, u: number): any
	local compact = self.ctx.compact
	local b = new("TextButton", {
		Name = "Row_" .. it.key,
		Text = "",
		AutoButtonColor = false,
		BackgroundColor3 = ROW,
		BorderSizePixel = 0,
		LayoutOrder = order,
		Size = UDim2.new(1, 0, 0, rh),
		ZIndex = 41,
	}, self._list)
	new("UICorner", { CornerRadius = UDim.new(0, 4 * u) }, b)
	local stroke = new("UIStroke", {
		ApplyStrokeMode = Enum.ApplyStrokeMode.Border,
		Color = GOLD,
		Thickness = 1.5,
		Transparency = 1,
	}, b)
	-- the render, small, on its own colour
	local th = rh - 10 * u
	local tile = new("Frame", {
		Name = "Tile",
		BackgroundColor3 = c3(it.color[2]):Lerp(NIGHT, 0.35),
		BorderSizePixel = 0,
		AnchorPoint = Vector2.new(0, 0.5),
		Position = UDim2.new(0, 5 * u, 0.5, 0),
		Size = UDim2.fromOffset(th, th),
		ZIndex = 42,
	}, b)
	new("UICorner", { CornerRadius = UDim.new(0, 3 * u) }, tile)
	local shot = if type(Art.renders) == "table" then Art.renders[it.key] else nil
	new("ImageLabel", {
		Name = "Render",
		BackgroundTransparency = 1,
		Image = if shot ~= nil then shot.id else (UITheme.icon(it.icon) or ""),
		ScaleType = Enum.ScaleType.Fit,
		AnchorPoint = Vector2.new(0.5, 0.5),
		Position = UDim2.fromScale(0.5, 0.5),
		Size = UDim2.fromScale(0.86, 0.86),
		ZIndex = 43,
	}, tile)
	-- (a long name shrinks to fit rather than being cut: "Reinforcements" on a phone)
	local name_fs = math.floor((if compact then 12 else 14) * u)
	local price_w = (if compact then 52 else 60) * u
	local name = new("TextLabel", {
		Name = "Name",
		BackgroundTransparency = 1,
		Text = it.title,
		FontFace = FONT_B,
		TextScaled = true,
		TextColor3 = TXT,
		TextXAlignment = Enum.TextXAlignment.Left,
		AnchorPoint = Vector2.new(0, 0.5),
		Position = UDim2.new(0, th + 13 * u, 0.5, 0),
		Size = UDim2.new(1, -(th + 13 * u) - price_w - 10 * u, 0, UITheme.raw_ts(name_fs, FONT_B) + 2),
		ZIndex = 42,
	}, b)
	new("UITextSizeConstraint", { MaxTextSize = UITheme.raw_ts(name_fs, FONT_B), MinTextSize = math.floor(name_fs * 0.7) }, name)
	-- what it takes: OWNED, ★ 20K, or the Robux price (right)
	local right = new("Frame", {
		Name = "Price",
		BackgroundTransparency = 1,
		AnchorPoint = Vector2.new(1, 0.5),
		Position = UDim2.new(1, -8 * u, 0.5, 0),
		Size = UDim2.fromOffset(price_w, rh),
		ZIndex = 42,
	}, b)
	new("UIListLayout", {
		FillDirection = Enum.FillDirection.Horizontal,
		HorizontalAlignment = Enum.HorizontalAlignment.Right,
		VerticalAlignment = Enum.VerticalAlignment.Center,
		Padding = UDim.new(0, 3 * u),
		SortOrder = Enum.SortOrder.LayoutOrder,
	}, right)
	local pic = new("ImageLabel", {
		BackgroundTransparency = 1,
		Size = UDim2.fromOffset(13 * u, 13 * u),
		LayoutOrder = 1,
		ZIndex = 43,
	}, right)
	local tx = new("TextLabel", {
		BackgroundTransparency = 1,
		FontFace = FONT_H,
		TextSize = math.floor((if compact then 11 else 12) * u),
		AutomaticSize = Enum.AutomaticSize.X,
		Size = UDim2.fromOffset(0, rh),
		LayoutOrder = 2,
		ZIndex = 43,
	}, right)
	b.MouseEnter:Connect(function()
		if self._sel ~= it.key then
			b.BackgroundColor3 = ROW:Lerp(ROW_ON, 0.5)
		end
	end)
	b.MouseLeave:Connect(function()
		b.BackgroundColor3 = if self._sel == it.key then ROW_ON else ROW
	end)
	b.Activated:Connect(function()
		self:_select(it.key, true)
	end)
	return { button = b, stroke = stroke, name = name, icon = pic, text = tx }
end

function Arsenal._refresh_list(self)
	local inv = self:_inv()
	local stars = inv.stars or 0
	for key, r in self._rows do
		local it = Catalog.item(key)
		local on = self._sel == key
		r.button.BackgroundColor3 = if on then ROW_ON else ROW
		r.stroke.Transparency = if on then 0 else 1
		if self:_owns(key) then
			r.icon.Visible = false
			r.text.Text = "Owned"
			r.text.TextColor3 = OWNED_GREEN
		elseif it.campaign ~= nil then
			-- a campaign reward: locked until its act is won
			r.icon.Visible = true
			r.icon.Image = UITheme.icon("lock") or ""
			r.icon.ImageColor3 = MUTED
			r.text.Text = Arsenal.CAMPAIGN_ROW[it.campaign] or "Story"
			r.text.TextColor3 = MUTED
		elseif it.stars ~= nil and stars >= it.stars then
			r.icon.Visible = true
			r.icon.Image = UITheme.icon("star") or ""
			r.icon.ImageColor3 = GOLD
			r.text.Text = Arsenal.short(it.stars)
			r.text.TextColor3 = GOLD
		else
			local price = self:_robux(it)
			r.icon.Visible = price ~= nil
			r.icon.Image = ROBUX
			r.icon.ImageColor3 = TXT
			r.text.Text = if price ~= nil then Arsenal.commas(price) else "Soon"
			r.text.TextColor3 = TXT
		end
	end
end

-- ---------------------------------------------------------------------------------------------
-- The item
-- ---------------------------------------------------------------------------------------------

--- The item's area in logical px for this layout: its width, its content's height (more than the pane
--- shows when a short screen makes the pane scroll), whether the preview sits beside the words
--- (phones) and the preview's size. (round 7) A short screen takes the preview's height first
--- (down to PREVIEW_MIN), then the pane scrolls.
function Arsenal._detail_geometry(self): (number, number, boolean, Vector2)
	local size = self._detail_size or Vector2.new(Arsenal.DETAIL_W, Arsenal.PREVIEW_H + 12 + Arsenal.WORDS_H)
	if self.ctx.compact then
		local pv = Vector2.new(math.floor(math.min(size.X * 0.42, size.Y * 1.25)), size.Y)
		return size.X, math.max(size.Y, Arsenal.WORDS_H_PHONE), true, pv
	end
	local ph = math.clamp(size.Y - 12 - Arsenal.WORDS_H, Arsenal.PREVIEW_MIN, Arsenal.PREVIEW_H)
	return size.X, math.max(size.Y, ph + 12 + Arsenal.WORDS_H), false, Vector2.new(size.X, ph)
end

function Arsenal._build_detail(self)
	if self._detail ~= nil then
		if self._detail.demo ~= nil then
			self._detail.demo:destroy()
		end
		self._detail.holder:Destroy()
		self._detail = nil
	end
	local it = Catalog.item(self._sel or "")
	if it == nil then
		return
	end
	local u = UITheme.scale
	local compact = self.ctx.compact
	local dw, dh, side, pv = self:_detail_geometry()
	-- (round 7) taller than the pane (a short screen): the item scrolls in it, its bar just right of
	-- the pane, in the window's edge
	local view_h = if self._detail_size ~= nil then self._detail_size.Y else dh
	local scroll = nil
	if dh > view_h + 0.5 then
		scroll = new("ScrollingFrame", {
			Name = "ArsenalItemScroll",
			BackgroundTransparency = 1,
			BorderSizePixel = 0,
			Size = UDim2.fromOffset((dw + 10) * u, view_h * u),
			CanvasSize = UDim2.fromOffset(0, dh * u),
			ScrollBarThickness = 5,
			ScrollBarImageColor3 = WHITE,
			ScrollBarImageTransparency = 0.45,
			ScrollingDirection = Enum.ScrollingDirection.Y,
			ZIndex = 40,
		}, self._detail_host.gui)
	end
	local root = new("Frame", {
		Name = "ArsenalItem",
		BackgroundTransparency = 1,
		Size = UDim2.fromOffset(dw * u, dh * u),
		ZIndex = 40,
	}, scroll or self._detail_host.gui)
	-- the preview: what it does in a match (ArsenalDemo), its render a sticker in the corner
	local pw, ph = pv.X * u, pv.Y * u
	local ground = new("CanvasGroup", {
		Name = "Preview",
		BackgroundColor3 = WHITE,
		BorderSizePixel = 0,
		Size = UDim2.fromOffset(pw, ph),
		ZIndex = 41,
	}, root)
	new("UICorner", { CornerRadius = UDim.new(0, 4 * u) }, ground)
	local top, bottom = c3(it.color[1]), c3(it.color[2])
	local grad = new("UIGradient", {
		Color = ColorSequence.new(top:Lerp(NIGHT, 0.42), bottom:Lerp(NIGHT, 0.8)),
		Rotation = 90,
	}, ground)
	local demo = if ArsenalDemo["_build_" .. it.key] ~= nil
		then ArsenalDemo.new(ground, it, Vector2.new(pw, ph), u, 0, root, 12 * u)
		else nil
	if demo ~= nil then
		grad.Enabled = false -- (a gradient on a CanvasGroup tints everything in it)
		if demo:has_map() then
			-- (the map lies under the group: ArsenalDemo._map)
			ground.BackgroundTransparency = 1
		end
	end
	local shot = if type(Art.renders) == "table" then Art.renders[it.key] else nil
	local sticker
	if shot ~= nil then
		local sh = (if demo ~= nil then 0.36 else 0.8) * ph
		local sw = sh * shot.w / shot.h
		local max_w = pw * (if demo ~= nil then 0.28 else 0.8)
		if sw > max_w then
			sh *= max_w / sw
			sw = max_w
		end
		sticker = new("ImageLabel", {
			Name = "Render",
			BackgroundTransparency = 1,
			Image = shot.id,
			ScaleType = Enum.ScaleType.Stretch,
			AnchorPoint = if demo ~= nil then Vector2.new(0, 0) else Vector2.new(0.5, 0.5),
			-- (centred on the PREVIEW, not on the whole item)
			Position = if demo ~= nil then UDim2.fromOffset(8 * u, 6 * u) else UDim2.fromOffset(pw / 2, ph / 2),
			Size = UDim2.fromOffset(sw, sh),
			ZIndex = 45,
		}, root)
	else
		-- (round 7) No render yet (a new item before its picture is uploaded): its glyph on a round
		-- badge in its colours. It was the bare glyph centred on the whole item, so an item with no
		-- scene drew a big white crown over BUY NOW (the owner's screenshot of Lucky Cards).
		local bd = math.floor(math.min((if demo ~= nil then 0.34 else 0.56) * ph, pw * 0.3))
		sticker = new("Frame", {
			Name = "Render",
			BackgroundColor3 = bottom:Lerp(NIGHT, 0.5),
			BorderSizePixel = 0,
			AnchorPoint = if demo ~= nil then Vector2.new(0, 0) else Vector2.new(0.5, 0.5),
			Position = if demo ~= nil then UDim2.fromOffset(8 * u, 6 * u) else UDim2.fromOffset(pw / 2, ph / 2),
			Size = UDim2.fromOffset(bd, bd),
			ZIndex = 45,
		}, root)
		new("UICorner", { CornerRadius = UDim.new(0.5, 0) }, sticker)
		new("UIGradient", {
			Color = ColorSequence.new(Color3.new(1, 1, 1), Color3.fromRGB(150, 150, 160)),
			Rotation = 90,
		}, sticker)
		new("UIStroke", {
			Color = top:Lerp(WHITE, 0.25),
			Thickness = math.max(1.5, 2 * u),
			Transparency = 0.05,
			ApplyStrokeMode = Enum.ApplyStrokeMode.Border,
		}, sticker)
		new("ImageLabel", {
			Name = "Glyph",
			BackgroundTransparency = 1,
			Image = UITheme.icon(it.icon) or "",
			ImageColor3 = top:Lerp(WHITE, 0.7),
			ScaleType = Enum.ScaleType.Fit,
			AnchorPoint = Vector2.new(0.5, 0.5),
			Position = UDim2.fromScale(0.5, 0.5),
			Size = UDim2.fromScale(0.58, 0.58),
			ZIndex = 46,
		}, sticker)
	end
	local flash = new("Frame", {
		Name = "Flash",
		BackgroundColor3 = top,
		BackgroundTransparency = 1,
		BorderSizePixel = 0,
		Size = UDim2.fromOffset(pw, ph),
		ZIndex = 49,
	}, root)
	new("UICorner", { CornerRadius = UDim.new(0, 4 * u) }, flash)
	-- the words: beside the preview on phones, under it otherwise
	local x0 = if side then pv.X + 14 else 0
	local y0 = if side then 0 else pv.Y + 12
	local tw = if side then dw - x0 else dw
	local col = new("Frame", {
		Name = "Words",
		BackgroundTransparency = 1,
		Position = UDim2.fromOffset(x0 * u, y0 * u),
		Size = UDim2.fromOffset(tw * u, (dh - y0) * u),
		ZIndex = 41,
	}, root)
	local y = 0
	local name_fs = if compact then 18 else 24
	new("TextLabel", {
		Name = "Title",
		BackgroundTransparency = 1,
		Text = UITheme.sentence(it.title),
		FontFace = FONT_H,
		TextSize = math.floor(name_fs * u),
		TextColor3 = TXT,
		TextXAlignment = Enum.TextXAlignment.Left,
		TextTruncate = Enum.TextTruncate.AtEnd,
		Position = UDim2.fromOffset(0, y * u),
		Size = UDim2.new(1, 0, 0, (name_fs + 4) * u),
		ZIndex = 42,
	}, col)
	y += name_fs + 6
	-- what kind of thing it is, and that it's forever
	local chips = new("Frame", {
		Name = "Chips",
		BackgroundTransparency = 1,
		Position = UDim2.fromOffset(0, y * u),
		Size = UDim2.new(1, 0, 0, 20 * u),
		ZIndex = 42,
	}, col)
	new("UIListLayout", {
		FillDirection = Enum.FillDirection.Horizontal,
		Padding = UDim.new(0, 6 * u),
		SortOrder = Enum.SortOrder.LayoutOrder,
	}, chips)
	local function chip(text: string, color: Color3, order: number)
		local l = new("TextLabel", {
			BackgroundColor3 = CHIP,
			Text = text,
			FontFace = FONT_B,
			TextSize = math.floor(10 * u),
			TextColor3 = color,
			AutomaticSize = Enum.AutomaticSize.X,
			Size = UDim2.fromOffset(0, 20 * u),
			LayoutOrder = order,
			ZIndex = 43,
		}, chips)
		new("UICorner", { CornerRadius = UDim.new(0, 2 * u) }, l)
		new("UIPadding", { PaddingLeft = UDim.new(0, 8 * u), PaddingRight = UDim.new(0, 8 * u) }, l)
	end
	-- (phones: the facts only; the list's headings say what kind it is, the subtitle that it's forever)
	if not compact then
		chip(Arsenal.KIND_TAGS[it.kind] or "", TXT, 1)
		chip("Forever", OWNED_GREEN, 2)
	end
	for i, f in it.facts or {} do
		chip(UITheme.sentence(f), GOLD, 2 + i)
	end
	y += 28
	-- the one sentence
	local plain_fs = if compact then 12 else 14
	local plain_h = (plain_fs + 4) * 2
	new("TextLabel", {
		Name = "Plain",
		BackgroundTransparency = 1,
		Text = it.plain or it.tagline,
		FontFace = FONT_M,
		TextSize = math.floor(plain_fs * u),
		TextColor3 = PLAIN,
		TextXAlignment = Enum.TextXAlignment.Left,
		TextYAlignment = Enum.TextYAlignment.Top,
		TextWrapped = true,
		Position = UDim2.fromOffset(0, y * u),
		Size = UDim2.new(1, 0, 0, plain_h * u),
		ZIndex = 42,
	}, col)
	y += plain_h + (if compact then 6 else 12)
	-- how to get it (rebuilt on every refresh: _build_cta)
	local cta = new("Frame", {
		Name = "Get",
		BackgroundTransparency = 1,
		Position = UDim2.fromOffset(0, y * u),
		Size = UDim2.new(1, 0, 1, -y * u),
		ZIndex = 42,
	}, col)
	self._detail = {
		key = it.key,
		root = root,
		holder = scroll or root,
		demo = demo,
		sticker = sticker,
		flash = flash,
		cta = cta,
		width = tw,
	}
	self:_build_cta()
end

--- A full-width button at `y` (logical px), `h` tall; its row lays out the words and icons. Returns its parts.
local function button(
	parent: Instance,
	name: string,
	y: number,
	h: number,
	u: number,
	fill: Color3,
	stroke: Color3?
): any
	local b = new("TextButton", {
		Name = name,
		Text = "",
		AutoButtonColor = false,
		BackgroundColor3 = fill,
		-- (outlined: a faint wash of its colour, so it doesn't read as a hole)
		BackgroundTransparency = if stroke ~= nil then 0.9 else 0,
		BorderSizePixel = 0,
		-- (anchored at its centre: the hover and press scale grow from there)
		AnchorPoint = Vector2.new(0.5, 0),
		Position = UDim2.new(0.5, 0, 0, y * u),
		Size = UDim2.new(1, 0, 0, h * u),
		ZIndex = 43,
	}, parent)
	new("UICorner", { CornerRadius = UDim.new(0, 4 * u) }, b)
	if stroke ~= nil then
		new("UIStroke", { Color = stroke, Thickness = 1.5, ApplyStrokeMode = Enum.ApplyStrokeMode.Border }, b)
	end
	local row = new("Frame", { BackgroundTransparency = 1, Size = UDim2.fromScale(1, 1), ZIndex = 44 }, b)
	new("UIListLayout", {
		FillDirection = Enum.FillDirection.Horizontal,
		HorizontalAlignment = Enum.HorizontalAlignment.Center,
		VerticalAlignment = Enum.VerticalAlignment.Center,
		Padding = UDim.new(0, 6 * u),
		SortOrder = Enum.SortOrder.LayoutOrder,
	}, row)
	local s = new("UIScale", {}, b)
	b.MouseEnter:Connect(function()
		tween(s, 0.1, { Scale = 1.02 })
	end)
	b.MouseLeave:Connect(function()
		tween(s, 0.1, { Scale = 1 })
	end)
	b.MouseButton1Down:Connect(function()
		tween(s, 0.06, { Scale = 0.97 })
	end)
	b.MouseButton1Up:Connect(function()
		tween(s, 0.1, { Scale = 1 })
	end)
	return { button = b, row = row, scale = s }
end

--- BUY NOW (2026-10-24: the Robux buy buttons looked poor and needed a polish; it
--- was a flat green bar, BUY NOW, the Robux glyph and the price run together in the middle): a raised
--- face, a green gradient with a sheen, over a darker lip it sinks onto when pressed; BUY NOW on the
--- left and the price in a pill of its own on the right. `price` nil: SOON, grey; `busy`: "..." alone.
local function buy_button(
	parent: Instance,
	y: number,
	h: number,
	u: number,
	price: number?,
	busy: boolean,
	fs: number
): any
	local on = price ~= nil
	local lip = math.max(3, math.floor(4 * u + 0.5))
	local hh = math.floor(h * u + 0.5)
	local r = UDim.new(0, 3 * u)
	local b = new("TextButton", {
		Name = "Buy",
		Text = "",
		AutoButtonColor = false,
		BackgroundTransparency = 1,
		Position = UDim2.fromOffset(0, y * u),
		Size = UDim2.new(1, 0, 0, hh + lip),
		ZIndex = 43,
	}, parent)
	local under = new("Frame", {
		Name = "Lip",
		-- (this fork) no pressable lip on the console: the space stays, unpainted
		BackgroundTransparency = if SHOW_LIP then 0 else 1,
		BackgroundColor3 = if SHOW_LIP then (if on then LIP_ON else LIP_OFF) elseif on then GREEN_LIP else BAR_LIP,
		BorderSizePixel = 0,
		Position = UDim2.fromOffset(0, lip),
		Size = UDim2.new(1, 0, 0, hh),
		ZIndex = 43,
	}, b)
	new("UICorner", { CornerRadius = r }, under)
	local face = new("Frame", {
		Name = "Face",
		BackgroundColor3 = if on then WHITE else BAR_OFF,
		BorderSizePixel = 0,
		Size = UDim2.new(1, 0, 0, hh),
		ZIndex = 44,
	}, b)
	new("UICorner", { CornerRadius = r }, face)
	local grad = new("UIGradient", {
		Color = ColorSequence.new(GREEN_TOP, GREEN_BOTTOM),
		Rotation = 90,
		Enabled = on,
	}, face)
	new("UIStroke", {
		Color = if on then GREEN_LIP else BAR_LIP,
		Thickness = 1,
		Transparency = 0.3,
		ApplyStrokeMode = Enum.ApplyStrokeMode.Border,
	}, face)
	if on and Arsenal.BUY_SHEEN then
		-- a sheen over its top
		local sheen = new("Frame", {
			Name = "Sheen",
			BackgroundColor3 = WHITE,
			BackgroundTransparency = 0.85,
			BorderSizePixel = 0,
			Position = UDim2.fromOffset(4 * u, 3 * u),
			Size = UDim2.new(1, -8 * u, 0.4, 0),
			ZIndex = 45,
		}, face)
		new("UICorner", { CornerRadius = UDim.new(0, 9 * u) }, sheen)
	end
	local label = new("TextLabel", {
		Name = "Label",
		BackgroundTransparency = 1,
		Text = if busy then "..." elseif on then "Buy now" else "Soon",
		FontFace = FONT_H,
		TextSize = math.floor(fs * u),
		TextColor3 = if on then GREEN_INK else MUTED,
		TextXAlignment = if busy or not on then Enum.TextXAlignment.Center else Enum.TextXAlignment.Left,
		Position = UDim2.fromOffset(18 * u, 0),
		Size = UDim2.new(1, -36 * u, 1, 0),
		ZIndex = 46,
	}, face)
	if on and not busy then
		local pill = new("Frame", {
			Name = "Price",
			BackgroundColor3 = PILL,
			BackgroundTransparency = 0.3,
			BorderSizePixel = 0,
			AnchorPoint = Vector2.new(1, 0.5),
			Position = UDim2.new(1, -7 * u, 0.5, 0),
			Size = UDim2.fromOffset(0, hh - 14 * u),
			AutomaticSize = Enum.AutomaticSize.X,
			ZIndex = 46,
		}, face)
		new("UICorner", { CornerRadius = UDim.new(0, 2 * u) }, pill)
		new("UIPadding", { PaddingLeft = UDim.new(0, 10 * u), PaddingRight = UDim.new(0, 12 * u) }, pill)
		new("UIListLayout", {
			FillDirection = Enum.FillDirection.Horizontal,
			VerticalAlignment = Enum.VerticalAlignment.Center,
			Padding = UDim.new(0, 5 * u),
			SortOrder = Enum.SortOrder.LayoutOrder,
		}, pill)
		new("ImageLabel", {
			Name = "Robux",
			BackgroundTransparency = 1,
			Image = ROBUX,
			Size = UDim2.fromOffset(math.floor((fs + 1) * u), math.floor((fs + 1) * u)),
			LayoutOrder = 1,
			ZIndex = 47,
		}, pill)
		new("TextLabel", {
			Name = "Amount",
			BackgroundTransparency = 1,
			Text = Arsenal.commas(price :: number),
			FontFace = FONT_H,
			TextSize = math.floor(fs * u),
			TextColor3 = WHITE,
			AutomaticSize = Enum.AutomaticSize.X,
			Size = UDim2.fromOffset(0, hh - 14 * u),
			LayoutOrder = 2,
			ZIndex = 47,
		}, pill)
	end
	-- under the pointer it brightens; pressed, it sinks onto its lip
	local function lift(down: boolean)
		tween(face, if down then 0.05 else 0.1, { Position = UDim2.fromOffset(0, if down then lip - 1 else 0) })
	end
	b.MouseEnter:Connect(function()
		if on then
			grad.Color = ColorSequence.new(GREEN_TOP_HI, GREEN_BOTTOM_HI)
		end
	end)
	b.MouseLeave:Connect(function()
		grad.Color = ColorSequence.new(GREEN_TOP, GREEN_BOTTOM)
		lift(false)
	end)
	b.MouseButton1Down:Connect(function()
		if on then
			lift(true)
		end
	end)
	b.MouseButton1Up:Connect(function()
		lift(false)
	end)
	return { button = b, face = face, lip = lip }
end

local function words(row: Instance, text: string, size: number, color: Color3, u: number, order: number, h: number)
	return new("TextLabel", {
		BackgroundTransparency = 1,
		Text = text,
		FontFace = FONT_H,
		TextSize = math.floor(size * u),
		TextColor3 = color,
		AutomaticSize = Enum.AutomaticSize.X,
		Size = UDim2.fromOffset(0, h * u),
		LayoutOrder = order,
		ZIndex = 45,
	}, row)
end

local function pic(row: Instance, image: string, size: number, color: Color3, u: number, order: number)
	return new("ImageLabel", {
		BackgroundTransparency = 1,
		Image = image,
		ImageColor3 = color,
		Size = UDim2.fromOffset(size * u, size * u),
		LayoutOrder = order,
		ZIndex = 45,
	}, row)
end

--- How to get the item shown: OWNED, or BUY NOW with Robux and under it the Stars way.
function Arsenal._build_cta(self)
	local d = self._detail
	if d == nil then
		return
	end
	for _, ch in d.cta:GetChildren() do
		ch:Destroy()
	end
	local it = Catalog.item(d.key)
	local u = UITheme.scale
	local compact = self.ctx.compact
	local inv = self:_inv()
	local stars = inv.stars or 0
	local pending = self._pending
	local busy = pending ~= nil and pending.key == it.key
	local bh = if compact then 38 else 48
	local sh = if compact then 30 else 36
	local y = 0
	if self:_owns(it.key) then
		local own = button(d.cta, "Owned", y, bh, u, OWNED_GREEN, OWNED_GREEN)
		pic(own.row, UITheme.icon("check") or "", 18, OWNED_GREEN, u, 1)
		words(own.row, "Owned", if compact then 15 else 17, OWNED_GREEN, u, 2, bh)
		own.button.Active = false
		y += bh + 8
		self:_line(
			d.cta,
			y,
			if it.kind == "boost" then "It's always on, in every match." else "It's in your build bar in every match.",
			MUTED
		)
		return
	end
	if it.campaign ~= nil then
		-- (round 5) a campaign reward: never sold, won in the campaign
		local how = Catalog.CAMPAIGN_TEXT[it.campaign] or "Play the campaign"
		local lock = button(d.cta, "Campaign", y, bh, u, MUTED, MUTED)
		pic(lock.row, UITheme.icon("lock") or "", 18, TXT, u, 1)
		words(lock.row, how, if compact then 15 else 17, TXT, u, 2, bh)
		lock.button.Active = false
		y += bh + 8
		self:_line(d.cta, y, "A campaign reward. Win it in the campaign: it can't be bought.", MUTED)
		return
	end
	-- BUY NOW with Robux
	local price = self:_robux(it)
	local buy = buy_button(d.cta, y, bh, u, price, busy and pending.how == "robux", if compact then 15 else 18)
	buy.button.Activated:Connect(function()
		self:_robux_pressed(it)
	end)
	d.buy = buy
	y += bh + buy.lip / u + 8
	-- the other way: Stars
	if it.stars == nil then
		self:_line(d.cta, y, "Robux only.", MUTED)
		y += 18
	elseif stars >= it.stars then
		local confirm = self._confirm == it.key
		local alt = button(d.cta, "Stars", y, sh, u, GOLD, if confirm then nil else GOLD)
		local col = if confirm then GOLD_DARK else GOLD
		if busy and pending.how == "stars" then
			words(alt.row, "...", if compact then 12 else 14, col, u, 1, sh)
		elseif confirm then
			words(alt.row, "Press again to spend", if compact then 12 else 14, col, u, 1, sh)
			pic(alt.row, UITheme.icon("star") or "", 15, col, u, 2)
			words(alt.row, Arsenal.commas(it.stars), if compact then 12 else 14, col, u, 3, sh)
		else
			words(alt.row, "Or unlock with", if compact then 12 else 14, col, u, 1, sh)
			pic(alt.row, UITheme.icon("star") or "", 15, col, u, 2)
			words(alt.row, Arsenal.commas(it.stars), if compact then 12 else 14, col, u, 3, sh)
		end
		alt.button.Activated:Connect(function()
			self:_stars_pressed(it)
		end)
		y += sh + 8
	else
		-- how far along: "Or earn it by playing: ★ 12,400 of 20,000", and a bar
		local row = new("Frame", {
			Name = "Earn",
			BackgroundTransparency = 1,
			Position = UDim2.fromOffset(0, y * u),
			Size = UDim2.new(1, 0, 0, 16 * u),
			ZIndex = 43,
		}, d.cta)
		new("UIListLayout", {
			FillDirection = Enum.FillDirection.Horizontal,
			VerticalAlignment = Enum.VerticalAlignment.Center,
			Padding = UDim.new(0, 4 * u),
			SortOrder = Enum.SortOrder.LayoutOrder,
		}, row)
		local fs = if compact then 11 else 12
		new("TextLabel", {
			BackgroundTransparency = 1,
			Text = "Or earn it by playing:",
			FontFace = FONT_M,
			TextSize = math.floor(fs * u),
			TextColor3 = MUTED,
			AutomaticSize = Enum.AutomaticSize.X,
			Size = UDim2.fromOffset(0, 16 * u),
			LayoutOrder = 1,
			ZIndex = 44,
		}, row)
		pic(row, UITheme.icon("star") or "", 12, GOLD, u, 2)
		new("TextLabel", {
			BackgroundTransparency = 1,
			Text = string.format("%s of %s", Arsenal.commas(stars), Arsenal.commas(it.stars)),
			FontFace = FONT_B,
			TextSize = math.floor(fs * u),
			TextColor3 = GOLD,
			AutomaticSize = Enum.AutomaticSize.X,
			Size = UDim2.fromOffset(0, 16 * u),
			LayoutOrder = 3,
			ZIndex = 44,
		}, row)
		y += 20
		local bar = new("Frame", {
			Name = "Bar",
			BackgroundColor3 = BAR_OFF,
			BorderSizePixel = 0,
			Position = UDim2.fromOffset(0, y * u),
			Size = UDim2.new(1, 0, 0, 8 * u),
			ZIndex = 43,
		}, d.cta)
		new("UICorner", { CornerRadius = UDim.new(0, 1) }, bar)
		local fill = new("Frame", {
			BackgroundColor3 = GOLD,
			BorderSizePixel = 0,
			Size = UDim2.fromScale(math.clamp(stars / it.stars, 0.02, 1), 1),
			ZIndex = 44,
		}, bar)
		new("UICorner", { CornerRadius = UDim.new(0, 1) }, fill)
		y += 16
	end
	-- a note about the last press
	if self._note ~= nil and os.clock() < self._note_until then
		self:_line(d.cta, y, self._note, self._note_color or GOLD)
	end
end

--- A line of small text in the "how to get it" area, at `y` (logical px).
function Arsenal._line(self, parent: Instance, y: number, text: string, color: Color3)
	local u = UITheme.scale
	new("TextLabel", {
		Name = "Line",
		BackgroundTransparency = 1,
		Text = text,
		FontFace = FONT_M,
		TextSize = math.floor((if self.ctx.compact then 11 else 12) * u),
		TextColor3 = color,
		TextXAlignment = Enum.TextXAlignment.Left,
		TextWrapped = true,
		Position = UDim2.fromOffset(0, y * u),
		Size = UDim2.new(1, 0, 0, 30 * u),
		TextYAlignment = Enum.TextYAlignment.Top,
		ZIndex = 44,
	}, parent)
end

--- Show item `key` on the right. `by_player`: a press on its row (reported).
function Arsenal._select(self, key: string, by_player: boolean?)
	if Catalog.item(key) == nil then
		return
	end
	if key ~= self._sel then
		self._sel = key
		self._confirm = nil
		self._note = nil
		self:_build_detail()
		if by_player then
			self.ctx:sfx("tab", -4.0)
			if not self._viewed[key] then
				self._viewed[key] = true
				self:_report("arsenal_view", key)
			end
		end
	end
	self:_refresh_list()
end

--- The list's prices, the balance, and the item's buttons, from the inventory and what's pending.
function Arsenal._refresh(self)
	local inv = self:_inv()
	self._balance:set_text(Arsenal.commas(inv.stars or 0))
	self:_refresh_list()
	self:_build_cta()
end

--- A note under the item's buttons for a moment (the last press: not enough Stars, PRESS AGAIN...).
function Arsenal._say(self, text: string, color: any?)
	self._note = text
	self._note_color = if typeof(color) == "Color3"
		then color
		elseif color ~= nil then UITheme.color3(UITheme.to_rgba(color))
		else nil
	self._note_until = os.clock() + Arsenal.NOTE_S
	self:_build_cta()
end

function Arsenal._rebuild(self)
	self:_build_list()
	self:_build_detail()
	self:_refresh()
end

-- ---------------------------------------------------------------------------------------------
-- Buying
-- ---------------------------------------------------------------------------------------------

function Arsenal._stars_pressed(self, it: any)
	local inv = self:_inv()
	if self._pending ~= nil or inv.unlocks[it.key] or it.stars == nil or it.campaign ~= nil then
		return
	end
	if (inv.stars or 0) < it.stars then
		self.ctx:sfx("deny", -4.0)
		local short = Arsenal.commas(it.stars - (inv.stars or 0))
		self:_say(string.format("%s more Stars to go. Play matches to earn them.", short), GOLD)
		return
	end
	if self._confirm ~= it.key or os.clock() > self._confirm_until then
		-- the first press asks once more
		self._confirm = it.key
		self._confirm_until = os.clock() + Arsenal.CONFIRM_S
		self.ctx:sfx("tab")
		self:_build_cta()
		return
	end
	self._confirm = nil
	local s = self.ctx.session
	if s == nil or not s:buy_unlock(it.key) then
		self.ctx:sfx("deny")
		self:_say("Couldn't reach the server. Try again in a moment.", UITheme.RED)
		return
	end
	self:_report("arsenal_click", it.key, "stars")
	self.ctx:sfx("buy")
	self._pending = { key = it.key, how = "stars", since = os.clock() }
	self:_refresh()
end

function Arsenal._robux_pressed(self, it: any)
	local inv = self:_inv()
	local p = Products[it.product]
	if self._pending ~= nil or inv.unlocks[it.key] or it.campaign ~= nil then
		return
	end
	if p == nil or p.id == 0 or not IS_ROBLOX then
		self.ctx:sfx("deny", -4.0)
		self:_say(it.title .. " isn't on sale for Robux yet.", MUTED)
		return
	end
	self._confirm = nil
	self:_report("arsenal_click", it.key, "robux")
	self.ctx:sfx("confirm")
	self._pending = { key = it.key, how = "robux", product = p.id, phase = "prompt", since = os.clock() }
	self:_refresh()
	local ok = pcall(function()
		game:GetService("MarketplaceService"):PromptProductPurchase(game:GetService("Players").LocalPlayer, p.id)
	end)
	if not ok then
		self._pending = nil
		self:_say("Purchases aren't available right now.", UITheme.RED)
		self:_refresh()
	end
end

function Arsenal._on_prompt_done(self, product_id: number, purchased: boolean)
	local p = self._pending
	if p == nil or p.how ~= "robux" or p.phase ~= "prompt" or p.product ~= product_id then
		return
	end
	if not purchased then
		self._pending = nil
		if self.is_open then
			self:_refresh()
		end
		return
	end
	-- bought: the server's receipt unlocks it and the inventory says so (Session.unlocked)
	p.phase = "granting"
	p.since = os.clock()
	if self:_inv().unlocks[p.key] then
		self:_on_unlocked(p.key)
	end
end

function Arsenal._on_unlock_result(self, key: string, ok: boolean, reason: string?)
	local p = self._pending
	if p == nil or p.key ~= key or p.how ~= "stars" then
		return
	end
	if ok then
		return -- (the inventory follows: Session.unlocked flashes the item)
	end
	self._pending = nil
	self.ctx:sfx("deny")
	self:_say(
		if reason == "not enough"
			then "Not enough Stars."
			elseif reason == "owned" then "You already have it."
			else "Couldn't unlock it. Nothing was spent. Try again in a moment.",
		UITheme.RED
	)
	self:_refresh()
end

--- An item was unlocked (however it was bought): it shows, flashing.
function Arsenal._on_unlocked(self, key: string)
	local p = self._pending
	if p ~= nil and p.key == key then
		self._pending = nil
	end
	if not self.is_open then
		return
	end
	local it = Catalog.item(key)
	self.ctx:sfx("unlock")
	self:_select(key, false)
	self:_say(UITheme.sentence(it.title) .. " unlocked!", GOLD)
	self:_refresh()
	local d = self._detail
	if d ~= nil and d.key == key then
		d.flash.BackgroundTransparency = 0.15
		tween(d.flash, 0.7, { BackgroundTransparency = 1 })
		d.kick_t = os.clock()
	end
end

--- Every frame while open (UIRoot._process): the item's scene plays; a just-unlocked render rocks.
function Arsenal.frame(self, _delta: number?)
	local d = self._detail
	if d == nil then
		return
	end
	local now = FrameClock.now()
	if d.demo ~= nil then
		d.demo:step(now)
	end
	local rot = 0
	if d.kick_t ~= nil then
		local k = (os.clock() - d.kick_t) / 0.6
		if k >= 1 then
			d.kick_t = nil
		else
			rot = -14 * (1 - k) ^ 2 * math.cos(k * math.pi * 2.5)
		end
	end
	d.sticker.Rotation = rot
end

--- Once a second while open: "PRESS AGAIN" runs out, a purchase that never answers gives up, a note goes.
function Arsenal.tick(self)
	local now = os.clock()
	local again = false
	if self._confirm ~= nil and now > self._confirm_until then
		self._confirm = nil
		again = true
	end
	local p = self._pending
	if p ~= nil and p.phase ~= "prompt" and now - p.since > Arsenal.WAIT_S then
		self._pending = nil
		self:_say("That's taking a while. If you paid, it's saved and will show up shortly.", MUTED)
		again = true
	end
	if self._note ~= nil and now >= self._note_until then
		self._note = nil
		again = true
	end
	if again then
		self:_refresh()
	end
end

-- ---------------------------------------------------------------------------------------------
-- Open / close / layout
-- ---------------------------------------------------------------------------------------------

--- `focus`: an item key to show (a locked unit pressed in a match); `from`: where it was opened from
--- ("title" / "match" / "locked" / "over" / "offer": the result screen's own offers), for the analytics.
function Arsenal.open(self, focus: string?, from: string?)
	self._focus = if focus ~= nil and Catalog.item(focus) ~= nil then focus else nil
	self._from = from or "title"
	self._confirm = nil
	self._note = nil
	if not self.is_open then
		self.is_open = true
		table.clear(self._viewed)
		self:_report("arsenal_shop", self._from)
		self:set_visible(true)
		self._panel:set_modulate_a(1.0)
		self._dim:set_modulate_a(0.0)
		W.fade(self._dim, 1.0, 0.2)
		UICtx.pop_in(self._panel, 0.0, 0.94, 0.3)
		self.ctx:sfx("open")
	end
	Prices.fetch()
	ArsenalDemo.preload()
	self._sel = Arsenal.pick(self:_inv(), self._focus)
	self:apply_layout()
end

function Arsenal.close(self)
	if not self.is_open then
		return
	end
	self.is_open = false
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

function Arsenal.apply_layout(self)
	local ctx = self.ctx
	local area = ctx:clear_rect()
	local compact = ctx.compact
	-- (phones: slimmer edges, the preview beside the words)
	self._panel:set_padding(
		if compact then 14 else 20,
		if compact then 10 else 16,
		if compact then 14 else 20,
		if compact then 10 else 16
	)
	self._v:set_separation(if compact then 8 else 12)
	self._sub.base_fs = if compact then 10 else 12
	self._sub:set_font_size(math.max(self._sub.base_fs, UITheme.min_font_size))
	local list_w = if compact then Arsenal.LIST_W_PHONE else Arsenal.LIST_W
	local chrome_h = if compact then 34 + 8 + 20 else 40 + 12 + 32
	local body_h = math.floor(area.Height - chrome_h - 8)
	-- (round 7) the body is as tall as one item needs, never as tall as the list (16 items: it ran
	-- off the screen's foot, the owner's screenshot): the list scrolls in it, and a screen too short
	-- for the item shrinks its preview, then scrolls it too
	local dw, dh
	if compact then
		dw = math.clamp(area.Width - list_w - 14 - 40, 300, 560)
		dh = math.min(Arsenal.PHONE_H, body_h)
	else
		dw = Arsenal.DETAIL_W
		dh = math.min(Arsenal.PREVIEW_H + 12 + Arsenal.WORDS_H, body_h)
	end
	dh = math.max(Arsenal.BODY_MIN, math.floor(dh))
	local function size(h: number)
		self._detail_size = Vector2.new(dw, h)
		self._detail_view = h
		self._list_host:set_min_size(Vector2.new(list_w, h))
		self._detail_host:set_min_size(Vector2.new(dw, h))
	end
	size(dh)
	-- the window's real height (its head can come out taller than the guess above): never past the foot
	local over = self._panel:get_combined_minimum_size().Y - (area.Height - 8)
	if over > 0.5 then
		dh = math.max(Arsenal.BODY_MIN, dh - math.ceil(over))
		size(dh)
	end
	if self.is_open then
		if self._sel == nil then
			self._sel = Arsenal.pick(self:_inv(), self._focus)
		end
		self:_rebuild()
		self:_scroll_to(self._sel)
	end
	local sz = self._panel:get_combined_minimum_size()
	local p = area.Min + (Vector2.new(area.Width, area.Height) - sz) * 0.5
	local y = math.max(p.Y, area.Min.Y + 4.0)
	local rp = Vector2.new(math.floor(p.X + 0.5), math.floor(y + 0.5))
	self._panel:set_offsets(rp.X, rp.Y, rp.X, rp.Y)
	self._panel:reset_size()
end

return Arsenal
