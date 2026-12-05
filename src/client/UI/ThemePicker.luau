--!nonstrict
-- Map Themes (this fork): the window where a player picks how their own map looks (Data/MapThemes).
-- Four cards in a row, each a small live picture of the World map in that theme (Map/MapStyle.thumb
-- into an EditableImage: nothing uploaded), with what it is to this player on a badge:
--   IN USE   the theme on the map now
--   OWNED    theirs (free, or its game pass bought): a tap uses it, and that choice is saved
--   R$ 99    not theirs: a tap shows it on the map behind this window (a preview: closing the window
--            puts their own back), and the foot offers BUY, Roblox's own prompt (UI/ThemeStore)
-- Built as MapPicker is: raw instances in a kit Control, so the panel's fade reaches the cards.
-- Signals: picked(id) an owned theme was chosen (use it and save it), previewed(id) show this one for
-- now (a locked one looked at, or the player's own again when the window closes), closed.

local UITheme = require("./UITheme")
local W = require("./Widgets")
local GlassPanel = require("./GlassPanel")
local UICtx = require("./UICtx")
local ThemeStore = require("./ThemeStore")
local Signal = UITheme.core("Signal")
local MapThemes = UICtx.data("MapThemes")

local ThemePicker = W.class(W.Control)

--- A card at full size (logical px), its least width (a phone), and the gap between two.
ThemePicker.CARD_W = 178
ThemePicker.CARD_W_MIN = 112
ThemePicker.GAP = 10
--- The pictures' size (px: every theme gets one EditableImage of it, made on the first opening).
ThemePicker.THUMB = Vector2.new(256, 128)
ThemePicker.ROBUX = "rbxasset://textures/ui/common/robux@3x.png"

local function hex(n: number): Color3
	return Color3.fromRGB(MapThemes.rgb(n))
end

function ThemePicker.new(c: any)
	local self = setmetatable({}, ThemePicker.__mt)
	W.Control._init(self)
	self.ctx = c
	self.picked = Signal.new()
	self.previewed = Signal.new()
	self.closed = Signal.new()
	self.is_open = false
	--- the theme on the map when no preview is (the player's own), and the card looked at
	self.in_use = MapThemes.DEFAULT
	self.viewing = MapThemes.DEFAULT
	self:set_anchors_and_offsets_preset(W.PRESET_FULL_RECT)
	self:set_mouse_filter(W.MOUSE_STOP)
	self:set_visible(false)
	-- (a light dim: the map behind is what the window is about)
	self._dim = W.Shade.new(UITheme.rgba(0.01, 0.015, 0.05, 0.3))
	self._dim:set_anchors_and_offsets_preset(W.PRESET_FULL_RECT)
	-- (this fork) a press outside the window does nothing: a window closes by its close button only
	-- (the owner: "if you click outside the frame it closes and u can click stuff underneath"). The
	-- dim still takes the press, so nothing under the window gets it.
	self._dim.gui_input:Connect(function() end)
	self:add_child(self._dim)
	self._panel = GlassPanel.new(22.0, 18.0, 18, true, 34)
	self._panel:set_tint(UITheme.c(UITheme.WINDOW, 0.95))
	self:add_child(self._panel)
	local v = UITheme.vbox(10)
	self._v = v
	self._panel:add_child(v)
	-- head: title + close
	local head = UITheme.hbox(10)
	local title = UITheme.label("Map themes", 20, 800, UITheme.TEXT, 1)
	title.size_flags_horizontal = W.EXPAND_FILL
	title.size_flags_vertical = W.SHRINK_CENTER
	head:add_child(title)
	-- (this fork) the console close control every window has
	local close = UITheme.close_button(34.0)
	close.size_flags_vertical = W.SHRINK_CENTER
	close.pressed:Connect(function()
		self:close()
	end)
	head:add_child(close)
	v:add_child(head)
	self._sub = UITheme.label("Change how your map looks. Only you see it.", 13, 500, UITheme.TEXT_2)
	v:add_child(self._sub)
	-- the cards
	local host = W.Control.new()
	host:set_mouse_filter(W.MOUSE_PASS)
	self._host = host
	v:add_child(host)
	local row = Instance.new("Frame")
	row.Name = "Themes"
	row.BackgroundTransparency = 1
	row.BorderSizePixel = 0
	row.Size = UDim2.fromScale(1, 1)
	row.ZIndex = 40
	row.Parent = host.gui
	self._row = row
	local grid = Instance.new("UIGridLayout")
	grid.SortOrder = Enum.SortOrder.LayoutOrder
	grid.FillDirection = Enum.FillDirection.Horizontal
	grid.Parent = row
	self._grid = grid
	-- foot: what the looked-at theme is to the player, and BUY when it is not theirs
	local foot = UITheme.hbox(12)
	self._status = UITheme.label("", 13, 500, UITheme.TEXT_2)
	self._status.size_flags_horizontal = W.EXPAND_FILL
	self._status.size_flags_vertical = W.SHRINK_CENTER
	foot:add_child(self._status)
	self._buy = UITheme.button("Buy", "PrimaryButton", "robux", 44.0)
	self._buy:set_min_size(Vector2.new(150, 44))
	self._buy.size_flags_vertical = W.SHRINK_CENTER
	self._buy.pressed:Connect(function()
		self:_on_buy()
	end)
	foot:add_child(self._buy)
	self._foot = foot
	v:add_child(foot)
	self._cards = {} :: { [string]: any }
	self._thumbs = {} :: { [string]: any }
	self._card_w = ThemePicker.CARD_W
	ThemeStore.changed:Connect(function()
		if self.is_open then
			self:_refresh()
		end
	end)
	ThemeStore.bought:Connect(function(id: string)
		-- (bought: it is theirs and on the map at once, the window open or not)
		self.in_use = id
		self.viewing = id
		self.ctx:sfx("confirm")
		self.picked:Fire(id)
		if self.is_open then
			self:_refresh()
		end
	end)
	return self
end

-- ---------------------------------------------------------------------------------------------
-- Pictures
-- ---------------------------------------------------------------------------------------------

--- Makes the themes' pictures (once; a frame apart: each is 32,768 tiles' worth of painting).
function ThemePicker._make_thumbs(self)
	if self._thumbs_made or typeof(game) ~= "Instance" then
		return
	end
	self._thumbs_made = true
	task.spawn(function()
		local ok, err = pcall(function()
			local MapStyle = require((script :: any).Parent.Parent:WaitForChild("Map"):WaitForChild("MapStyle")) :: any
			local map = UITheme.core("WorldMap").shared()
			local Wm, Hm = map.W or map.width, map.H or map.height
			local size = ThemePicker.THUMB
			local AssetService = game:GetService("AssetService")
			for _, id in MapThemes.ORDER do
				local px = MapStyle.thumb(map.tile_bytes, Wm, Hm, size.X, size.Y, MapThemes.get(id), true)
				local img = AssetService:CreateEditableImage({ Size = size })
				if img ~= nil then
					img:WritePixelsBuffer(Vector2.zero, size, px)
					self._thumbs[id] = img
					local card = self._cards[id]
					if card ~= nil then
						card.thumb.ImageContent = Content.fromObject(img)
						card.swatch.Visible = false
					end
				end
				task.wait()
			end
		end)
		if not ok then
			-- (no picture: a card shows its theme's sea and land colours instead)
			warn("[CEC] map theme pictures: " .. tostring(err))
		end
	end)
end

-- ---------------------------------------------------------------------------------------------
-- Cards
-- ---------------------------------------------------------------------------------------------

function ThemePicker._card(self, theme: any, order: number): any
	local s = UITheme.scale
	local host = self._host
	local b = Instance.new("TextButton")
	b.Name = theme.id
	b.Text = ""
	b.AutoButtonColor = false
	b.BackgroundColor3 = Color3.new(1, 1, 1)
	b.LayoutOrder = order
	b.ZIndex = 41
	local corner = Instance.new("UICorner")
	corner.CornerRadius = UDim.new(0, math.floor(12 * s))
	corner.Parent = b
	local stroke = Instance.new("UIStroke")
	stroke.ApplyStrokeMode = Enum.ApplyStrokeMode.Border
	stroke.Color = Color3.new(1, 1, 1)
	stroke.Thickness = 1
	stroke.Parent = b
	local pad = math.floor(8 * s)
	local tw = math.floor(self._card_w * s) - pad * 2
	local th = math.floor(tw / 2)
	-- the picture (without one: the theme's open sea, and a band of its land)
	local thumb = Instance.new("ImageLabel")
	thumb.Name = "Thumb"
	thumb.BackgroundColor3 = hex(theme.ocean[#theme.ocean][2])
	thumb.BorderSizePixel = 0
	thumb.ScaleType = Enum.ScaleType.Stretch
	thumb.Position = UDim2.fromOffset(pad, pad)
	thumb.Size = UDim2.fromOffset(tw, th)
	thumb.ZIndex = 42
	local tc = Instance.new("UICorner")
	tc.CornerRadius = UDim.new(0, math.floor(7 * s))
	tc.Parent = thumb
	local img = self._thumbs[theme.id]
	if img ~= nil then
		thumb.ImageContent = Content.fromObject(img)
	end
	thumb.Parent = b
	local swatch = Instance.new("Frame")
	swatch.Name = "Land"
	swatch.BackgroundColor3 = hex(theme.land[1][2])
	swatch.BorderSizePixel = 0
	swatch.AnchorPoint = Vector2.new(0.5, 0.5)
	swatch.Position = UDim2.fromScale(0.5, 0.5)
	swatch.Size = UDim2.fromScale(0.5, 0.36)
	swatch.ZIndex = 42
	swatch.Visible = img == nil
	local sc = Instance.new("UICorner")
	sc.CornerRadius = UDim.new(1, 0)
	sc.Parent = swatch
	swatch.Parent = thumb
	-- the badge, on the picture's top right corner
	local badge = Instance.new("Frame")
	badge.Name = "Badge"
	badge.AnchorPoint = Vector2.new(1, 0)
	badge.Position = UDim2.new(1, -math.floor(5 * s), 0, math.floor(5 * s))
	badge.AutomaticSize = Enum.AutomaticSize.X
	badge.Size = UDim2.fromOffset(0, math.floor(20 * s))
	badge.BorderSizePixel = 0
	badge.ZIndex = 44
	local bc = Instance.new("UICorner")
	bc.CornerRadius = UDim.new(1, 0)
	bc.Parent = badge
	local bp = Instance.new("UIPadding")
	bp.PaddingLeft = UDim.new(0, math.floor(7 * s))
	bp.PaddingRight = UDim.new(0, math.floor(8 * s))
	bp.Parent = badge
	local bl = Instance.new("UIListLayout")
	bl.FillDirection = Enum.FillDirection.Horizontal
	bl.VerticalAlignment = Enum.VerticalAlignment.Center
	bl.Padding = UDim.new(0, math.floor(3 * s))
	bl.SortOrder = Enum.SortOrder.LayoutOrder
	bl.Parent = badge
	local coin = Instance.new("ImageLabel")
	coin.Name = "Robux"
	coin.BackgroundTransparency = 1
	coin.Image = ThemePicker.ROBUX
	coin.Size = UDim2.fromOffset(math.floor(12 * s), math.floor(12 * s))
	coin.LayoutOrder = 1
	coin.ZIndex = 45
	coin.Parent = badge
	local btext = Instance.new("TextLabel")
	btext.Name = "Text"
	btext.BackgroundTransparency = 1
	btext.FontFace = UITheme.display(700)
	btext.TextSize = UITheme.raw_ts(math.floor(11 * s), btext.FontFace)
	btext.AutomaticSize = Enum.AutomaticSize.X
	btext.Size = UDim2.new(0, 0, 1, 0)
	btext.LayoutOrder = 2
	btext.ZIndex = 45
	btext.Parent = badge
	badge.Parent = thumb
	local name = Instance.new("TextLabel")
	name.Name = "ThemeName"
	name.BackgroundTransparency = 1
	name.FontFace = UITheme.display(700)
	name.TextSize = UITheme.raw_ts(math.floor(15 * s), name.FontFace)
	name.TextColor3 = Color3.new(1, 1, 1)
	name.TextTruncate = Enum.TextTruncate.AtEnd
	name.Text = theme.name
	name.Position = UDim2.fromOffset(pad, pad + th + math.floor(7 * s))
	name.Size = UDim2.new(1, -pad * 2, 0, math.floor(18 * s))
	name.TextXAlignment = Enum.TextXAlignment.Left
	name.ZIndex = 42
	name.Parent = b
	local sub = Instance.new("TextLabel")
	sub.Name = "Tagline"
	sub.BackgroundTransparency = 1
	sub.FontFace = UITheme.font(500)
	sub.TextSize = UITheme.raw_ts(math.floor(11 * s), sub.FontFace)
	sub.TextColor3 = Color3.fromRGB(170, 180, 205)
	sub.TextTruncate = Enum.TextTruncate.AtEnd
	sub.Text = theme.tagline
	sub.Position = UDim2.fromOffset(pad, pad + th + math.floor(26 * s))
	sub.Size = UDim2.new(1, -pad * 2, 0, math.floor(14 * s))
	sub.TextXAlignment = Enum.TextXAlignment.Left
	sub.ZIndex = 42
	sub.Parent = b
	host:_part(b, "BackgroundTransparency", 0.06)
	host:_part(stroke, "Transparency", 0.12)
	host:_part(thumb, "BackgroundTransparency", 1.0)
	host:_part(thumb, "ImageTransparency", 1.0)
	host:_part(swatch, "BackgroundTransparency", 1.0)
	host:_part(badge, "BackgroundTransparency", 0.92)
	host:_part(coin, "ImageTransparency", 1.0)
	host:_part(btext, "TextTransparency", 1.0)
	host:_part(name, "TextTransparency", 1.0)
	host:_part(sub, "TextTransparency", 1.0)
	local card = { button = b, stroke = stroke, thumb = thumb, swatch = swatch, badge = badge, coin = coin, text = btext }
	b.MouseEnter:Connect(function()
		host:_part(b, "BackgroundTransparency", 0.12)
	end)
	b.MouseLeave:Connect(function()
		host:_part(b, "BackgroundTransparency", 0.06)
	end)
	b.Activated:Connect(function()
		self:_on_card(theme.id)
	end)
	b.Parent = self._row
	return card
end

function ThemePicker._drop_cards(self)
	for _, card in self._cards do
		self._host:_drop_part(card.button)
		for _, d in card.button:GetDescendants() do
			self._host:_drop_part(d)
		end
		card.button:Destroy()
	end
	table.clear(self._cards)
end

function ThemePicker._rebuild(self)
	self:_drop_cards()
	local s = UITheme.scale
	local cw = math.floor(self._card_w * s)
	local pad = math.floor(8 * s)
	local ch = pad + math.floor((cw - pad * 2) / 2) + math.floor(48 * s)
	self._grid.CellSize = UDim2.fromOffset(cw, ch)
	self._grid.CellPadding = UDim2.fromOffset(math.floor(ThemePicker.GAP * s), 0)
	for i, id in ipairs(MapThemes.ORDER) do
		self._cards[id] = self:_card(MapThemes.get(id), i)
	end
	self:_refresh()
end

--- The card height in logical px for card width `w` (as _rebuild lays it out).
local function card_h(w: number): number
	return 8 + math.floor((w - 16) / 2) + 48
end

--- Badges, outlines and the foot, from what the player owns and looks at.
function ThemePicker._refresh(self)
	local amber = UITheme.color3(UITheme.to_rgba(UITheme.AMBER))
	local green = UITheme.color3(UITheme.to_rgba(UITheme.GREEN))
	for id, card in self._cards do
		local theme = MapThemes.get(id)
		local owned = ThemeStore.owns(id)
		local text, col, coin = "", Color3.new(1, 1, 1), false
		if id == self.in_use then
			text, col = "In use", amber
		elseif owned then
			text, col = if theme.robux <= 0 then "Free" else "Owned", green
		elseif not ThemeStore.for_sale(id) then
			text = "Soon"
		elseif not ThemeStore.known(id) then
			text = "..."
		else
			text, coin = tostring(ThemeStore.robux(id)), true
		end
		card.text.Text = text
		card.text.TextColor3 = col
		card.coin.Visible = coin
		card.badge.BackgroundColor3 = Color3.fromRGB(8, 12, 26)
		local sel = id == self.viewing
		card.stroke.Color = if sel then amber else Color3.new(1, 1, 1)
		card.stroke.Thickness = if sel then 2 else 1
		self._host:_part(card.stroke, "Transparency", if sel then 1.0 else 0.12)
	end
	local id = self.viewing
	local theme = MapThemes.get(id)
	local buy = false
	if id == self.in_use then
		self._status:set_text("Your map is in " .. theme.name .. ".")
	elseif ThemeStore.owns(id) then
		self._status:set_text(theme.name .. " is yours.")
	elseif not ThemeStore.for_sale(id) then
		self._status:set_text(theme.name .. " is coming soon.")
	elseif not ThemeStore.known(id) then
		self._status:set_text("Checking with Roblox...")
	else
		self._status:set_text("Trying " .. theme.name .. ". Buy it once, keep it forever.")
		self._buy:set_text("Buy  " .. tostring(ThemeStore.robux(id)))
		buy = true
	end
	if self._buy.visible ~= buy then
		self._buy:set_visible(buy)
	end
end

function ThemePicker._on_card(self, id: string)
	if id == self.viewing and (id == self.in_use or not ThemeStore.owns(id)) then
		return
	end
	self.viewing = id
	if ThemeStore.owns(id) then
		self.in_use = id
		self.ctx:sfx("confirm")
		self.picked:Fire(id)
	else
		self.ctx:sfx("click")
		self.previewed:Fire(id)
	end
	self:_refresh()
end

function ThemePicker._on_buy(self)
	local id = self.viewing
	if ThemeStore.owns(id) then
		return
	end
	self.ctx:sfx("click")
	ThemeStore.buy(id)
end

-- ---------------------------------------------------------------------------------------------
-- Window
-- ---------------------------------------------------------------------------------------------

--- Opens the window; `in_use` is the theme on the map (the player's own).
function ThemePicker.open(self, in_use: string?)
	if self.is_open then
		return
	end
	self.is_open = true
	self.in_use = MapThemes.valid(in_use or self.in_use)
	self.viewing = self.in_use
	ThemeStore.refresh()
	self:_make_thumbs()
	self:set_visible(true)
	self:apply_layout()
	self._panel:set_modulate_a(1.0)
	self._dim:set_modulate_a(0.0)
	W.fade(self._dim, 1.0, 0.2)
	UICtx.pop_in(self._panel, 0.0, 0.94, 0.3)
	self.ctx:sfx("open")
end

function ThemePicker.close(self)
	if not self.is_open then
		return
	end
	self.is_open = false
	if self.viewing ~= self.in_use then
		-- (a theme that was only tried: the player's own comes back)
		self.viewing = self.in_use
		self.previewed:Fire(self.in_use)
	end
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

function ThemePicker.apply_layout(self)
	if not self.is_open then
		return
	end
	local ctx = self.ctx
	local area = ctx:clear_rect()
	local n = #MapThemes.ORDER
	local gap = ThemePicker.GAP
	-- the cards take the width the screen allows (a phone: narrower cards, and no second line of head)
	local room = area.Width - 44 - 24
	local cw = math.clamp(math.floor((room - gap * (n - 1)) / n), ThemePicker.CARD_W_MIN, ThemePicker.CARD_W)
	local compact = ctx.compact == true
	if self._sub.visible ~= not compact then
		self._sub:set_visible(not compact)
	end
	self._v.separation = if compact then 8 else 10
	self._card_w = cw
	self._host:set_min_size(Vector2.new(cw * n + gap * (n - 1), card_h(cw)))
	self:_rebuild()
	self:_center()
end

function ThemePicker._center(self)
	local ctx = self.ctx
	local sz = self._panel:get_combined_minimum_size()
	local area = ctx:clear_rect()
	local p = area.Min + (Vector2.new(area.Width, area.Height) - sz) * 0.5
	local y = math.max(p.Y, area.Min.Y + 4.0)
	local rp = Vector2.new(math.floor(p.X + 0.5), math.floor(y + 0.5))
	self._panel:set_offsets(rp.X, rp.Y, rp.X, rp.Y)
	self._panel:reset_size()
end

return ThemePicker
