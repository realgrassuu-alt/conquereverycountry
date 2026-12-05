--!nonstrict
-- The Country Passport (this fork): the album of every country this player has conquered, in any match
-- on any map. Data/Passport says which countries there are and what the album pays; server/Progress
-- keeps the stamps; UI/ProgressStore is this client's copy, and this window reads nothing else.
--   left    PASSPORT and a page for each continent, each with its own count and bar: All, Africa ...
--           Oceania, Rewards (a gold dot: a stamp on that page is new)
--   right   the album's count ("23 / 144") with its bar and the next reward, then the page:
--             a scrolling grid of stamps. Conquered: the flag in full colour under a round stamp seal.
--             Not yet: the same flag dimmed, and the map it is conquered on. A stamp that arrived since
--             the album was last looked at is NEW, in gold, first on its page, and its seal drops onto
--             the page when the window opens.
--             Rewards: Data/Passport.MILESTONES (Stars for the first stamp, every 10 countries, each
--             finished continent, every country), how far each is and which are done.
--           and a line under it: what the page is worth ("Conquer all of Europe to win 2,000 Stars.")
-- Nothing is uploaded for it: the flags are Assets/Flags' atlases (Data/Cosmetics draws them), the icons
-- UITheme.icon's, the rest frames, strokes and text. Built as the Locker is: raw instances in kit
-- Controls, so the panel's fade reaches them.
-- API: Passport.new(ctx), open(page?), close(), is_open, apply_layout(); Signal closed.

local UITheme = require("./UITheme")
local W = require("./Widgets")
local GlassPanel = require("./GlassPanel")
local FillBar = require("./FillBar")
local UICtx = require("./UICtx")
local ProgressStore = require("./ProgressStore")
local Signal = UITheme.core("Signal")
local Album = UICtx.data("Passport")
local Cosmetics = UICtx.data("Cosmetics")
local MapList = UICtx.data("MapList")

local IS_ROBLOX = typeof(game) == "Instance"

local Passport = W.class(W.Control)

--- Sizes in logical px. The page list's width (desktop, phone) and a row's height (most, least); a
--- stamp card's width (most, least) and the gap between two; the grid at its largest; the room its
--- scroll bar takes; a reward row's height (desktop, phone).
Passport.PAGES_W = 190
Passport.PAGES_W_COMPACT = 162
Passport.ROW_H = 48
Passport.ROW_H_MIN = 26
Passport.CARD_W = 108
Passport.CARD_W_MIN = 88
Passport.GAP = 8
Passport.GRID_SIZE = Vector2.new(580, 404)
Passport.GUTTER = 12
Passport.REWARD_H = 50
Passport.REWARD_H_COMPACT = 44
--- The two pages that are no continent.
Passport.PAGE_ALL = "all"
Passport.PAGE_REWARDS = "rewards"
--- Fresh stamps whose seals drop one after the other when the window opens (the rest are just there).
Passport.SLAMS = 8

local WHITE = Color3.new(1, 1, 1)
local BLACK = Color3.new(0, 0, 0)
local GREEN = UITheme.color3(UITheme.AMBER)
local GOLD = UITheme.color3(UITheme.GOLD)
local TEXT_2 = UITheme.color3(UITheme.TEXT_2)
local TEXT_3 = UITheme.color3(UITheme.TEXT_3)
--- A seal's ground: the ink's colour, nearly black.
local INK_GREEN = Color3.fromRGB(9, 44, 22)
local INK_GOLD = Color3.fromRGB(60, 42, 6)
local INK_NONE = Color3.fromRGB(10, 22, 40)
--- A flag not conquered yet: its colours held back.
local DIM_FLAG = Color3.fromRGB(150, 160, 186)

--- A raw instance with `props`, parented last.
local function make(class: string, props: { [string]: any }, parent: any?): any
	local inst = Instance.new(class) :: any
	for k, v in props do
		inst[k] = v
	end
	if parent ~= nil then
		inst.Parent = parent
	end
	return inst
end

--- Rounds `inst`'s corners by `px` (render px); a negative `px`: a pill / a disc.
local function corner(inst: any, px: number)
	local c = Instance.new("UICorner")
	c.CornerRadius = if px < 0 then UDim.new(1, 0) else UDim.new(0, math.floor(px))
	c.Parent = inst
end

local function px(n: number): number
	return math.floor(n * UITheme.scale + 0.5)
end

--- Width in logical px of `text` in the kit's type of `size` (a kit Label of that size is as wide).
local function width(text: string, size: number, weight: number): number
	return UITheme.measure_text(text, size, weight, 0)
end

--- The first of `sizes` at which `text` fits `room` logical px, or nil when none does. With a little
--- to spare: a TextSize is a whole number of render px and a label's width is rounded down, so a
--- text measured to fit exactly can end one px over, and a label that truncates then loses its end.
local function fit(text: string, weight: number, room: number, sizes: { number }): number?
	for _, size in sizes do
		if width(text, size, weight) * 1.04 + 3 <= room then
			return size
		end
	end
	return nil
end

--- Shows country `code`'s flag in `img` (its rect of the atlas it is packed in).
local function show_flag(img: any, code: string)
	local it = Cosmetics.item("flag_" .. string.lower(code))
	if it == nil then
		img.Image = ""
		return
	end
	img.Image = Cosmetics.flag_image(it)
	img.ImageRectOffset = Vector2.new(it.x, it.y)
	img.ImageRectSize = Vector2.new(it.w, it.h)
end
Passport.show_flag = show_flag

--- The pages in the list's order: { id, name }.
local function page_list(): { any }
	local out = { { id = Passport.PAGE_ALL, name = "All" } }
	for _, k in Album.CONTINENTS do
		table.insert(out, { id = k.id, name = k.name })
	end
	table.insert(out, { id = Passport.PAGE_REWARDS, name = "Rewards" })
	return out
end

--- Where a country that is not stamped yet is conquered: the World map when it is on it (the map most
--- matches play), else its own continent's map, else the first map that has it.
local function map_hint(country: any): string
	local own = (string.gsub(country.continent, "_", ""))
	local first, own_map, world = nil, nil, nil
	for _, id in country.maps or {} do
		first = first or id
		if id == "world" then
			world = id
		elseif id == own then
			own_map = id
		end
	end
	local id = world or own_map or first
	if id == nil then
		return ""
	end
	local row = MapList.get(id)
	return (if row ~= nil then row.name else id) .. " map"
end
Passport.map_hint = map_hint

function Passport.new(c: any)
	local self = setmetatable({}, Passport.__mt)
	W.Control._init(self)
	self.ctx = c
	self.closed = Signal.new()
	self.is_open = false
	--- the page shown: "all", a continent's id, "rewards"
	self._page = Passport.PAGE_ALL
	--- { [CODE] = true }: the stamps shown as NEW (those that arrived since the last look, kept while
	--- the window stays open)
	self._new = {} :: { [string]: boolean }
	--- the page's cards (stamps or reward rows) and the page list's rows by page id
	self._cards = {} :: { any }
	self._rows = {} :: { [string]: any }
	--- counts every change of the stamps (a part of what `_built` remembers)
	self._rev = 0
	--- what the grid and the page list were last built from: nil = build it
	self._built = nil :: string?
	self._rows_built = nil :: string?
	--- the fresh seals drop when the grid is next built (set by open)
	self._slam = false
	self._card_w = Passport.CARD_W
	self._grid_w = Passport.GRID_SIZE.X
	self:set_anchors_and_offsets_preset(W.PRESET_FULL_RECT)
	self:set_mouse_filter(W.MOUSE_STOP)
	self:set_visible(false)
	self._dim = W.Shade.new(UITheme.rgba(0.01, 0.015, 0.05, 0.7))
	self._dim:set_anchors_and_offsets_preset(W.PRESET_FULL_RECT)
	-- (this fork) a press outside the window does nothing: a window closes by its close button only
	-- (the owner: "if you click outside the frame it closes and u can click stuff underneath"). The
	-- dim still takes the press, so nothing under the window gets it.
	self._dim.gui_input:Connect(function() end)
	self:add_child(self._dim)
	self._panel = GlassPanel.new(22.0, 18.0, 18, true, 34)
	self._panel:set_tint(UITheme.c(UITheme.WINDOW, 0.96))
	self:add_child(self._panel)
	local cols = UITheme.hbox(16)
	self._cols = cols
	self._panel:add_child(cols)

	-- left: the title over the pages
	local left = UITheme.vbox(10)
	self._left = left
	cols:add_child(left)
	local name = UITheme.hbox(8)
	self._globe = UITheme.icon_rect("globe", 18.0, UITheme.AMBER)
	self._globe.size_flags_vertical = W.SHRINK_CENTER
	name:add_child(self._globe)
	self._title = UITheme.label("Passport", 20, 800, UITheme.TEXT, 1)
	self._title.size_flags_vertical = W.SHRINK_CENTER
	name:add_child(self._title)
	self._name = name
	left:add_child(name)
	local pages_host = W.Control.new()
	pages_host:set_mouse_filter(W.MOUSE_PASS)
	pages_host.size_flags_vertical = W.EXPAND_FILL
	self._pages_host = pages_host
	left:add_child(pages_host)
	local psf = make("ScrollingFrame", {
		Name = "PassportPages",
		BackgroundTransparency = 1,
		BorderSizePixel = 0,
		Size = UDim2.fromScale(1, 1),
		ScrollBarThickness = 3,
		ScrollBarImageColor3 = WHITE,
		AutomaticCanvasSize = Enum.AutomaticSize.Y,
		CanvasSize = UDim2.new(0, 0, 0, 0),
		ScrollingDirection = Enum.ScrollingDirection.Y,
		ZIndex = 40,
	}, pages_host.gui)
	pages_host:_part(psf, "ScrollBarImageTransparency", 0.3)
	self._psf = psf
	self._plist = make("UIListLayout", {
		SortOrder = Enum.SortOrder.LayoutOrder,
		FillDirection = Enum.FillDirection.Vertical,
	}, psf)

	-- right: the count, the page, what the page is worth
	local right = UITheme.vbox(10)
	self._right = right
	cols:add_child(right)
	local head = UITheme.hbox(14)
	self._head = head
	local count = UITheme.hbox(6)
	count.size_flags_vertical = W.SHRINK_CENTER
	self._num = UITheme.label("0", 34, 800, UITheme.AMBER)
	self._num.size_flags_vertical = W.SHRINK_END
	count:add_child(self._num)
	self._of = UITheme.label("/ " .. tostring(Album.TOTAL), 18, 700, UITheme.TEXT_2)
	self._of.size_flags_vertical = W.SHRINK_END
	count:add_child(self._of)
	head:add_child(count)
	local mid = UITheme.vbox(6)
	mid.size_flags_horizontal = W.EXPAND_FILL
	mid.size_flags_vertical = W.SHRINK_CENTER
	self._cap = UITheme.caption("countries conquered", 11, UITheme.TEXT_2)
	mid:add_child(self._cap)
	self._bar = FillBar.new(10.0, UITheme.AMBER)
	mid:add_child(self._bar)
	head:add_child(mid)
	-- the next reward: its name, and its Stars in gold
	local nxt = UITheme.vbox(2)
	nxt.size_flags_vertical = W.SHRINK_CENTER
	nxt:add_child(UITheme.caption("next reward", 10, UITheme.TEXT_3))
	-- (12: the label measures a few px narrower than it draws, and the star sat on its last letter at 5)
	local nrow = UITheme.hbox(12)
	self._next = UITheme.label("", 13, 700, UITheme.TEXT)
	self._next.size_flags_vertical = W.SHRINK_CENTER
	nrow:add_child(self._next)
	local star = UITheme.icon_rect("star", 13.0, UITheme.GOLD)
	star.size_flags_vertical = W.SHRINK_CENTER
	nrow:add_child(star)
	self._next_stars = UITheme.label("", 13, 800, UITheme.GOLD)
	self._next_stars.size_flags_vertical = W.SHRINK_CENTER
	nrow:add_child(self._next_stars)
	nxt:add_child(nrow)
	self._next_box = nxt
	head:add_child(nxt)
	-- (this fork) the console close control every window has
	local close = UITheme.close_button(34.0)
	close.size_flags_vertical = W.SHRINK_CENTER
	close.pressed:Connect(function()
		self:close()
	end)
	self._close = close
	head:add_child(close)
	right:add_child(head)
	local host = W.Control.new()
	host:set_min_size(Passport.GRID_SIZE)
	host:set_mouse_filter(W.MOUSE_PASS)
	self._host = host
	right:add_child(host)
	local sf = make("ScrollingFrame", {
		Name = "PassportPage",
		BackgroundTransparency = 1,
		BorderSizePixel = 0,
		Size = UDim2.fromScale(1, 1),
		ScrollBarThickness = 6,
		ScrollBarImageColor3 = WHITE,
		AutomaticCanvasSize = Enum.AutomaticSize.Y,
		CanvasSize = UDim2.new(0, 0, 0, 0),
		ScrollingDirection = Enum.ScrollingDirection.Y,
		ZIndex = 40,
	}, host.gui)
	host:_part(sf, "ScrollBarImageTransparency", 0.4)
	self._sf = sf
	self._grid = make("UIGridLayout", { SortOrder = Enum.SortOrder.LayoutOrder }, sf)
	-- (room for the cards' outlines and the seals that lean over a card's edge)
	make("UIPadding", {
		PaddingTop = UDim.new(0, 3),
		PaddingLeft = UDim.new(0, 3),
		PaddingBottom = UDim.new(0, 3),
	}, sf)
	self._foot = UITheme.label("", 12, 600, UITheme.TEXT_2)
	right:add_child(self._foot)

	-- the server's record changed (a match ended, a reward was paid): show it as it is now
	self:_connect(ProgressStore.changed:Connect(function()
		self._rev += 1
		if self.is_open then
			self:_take_fresh()
			self:_refresh()
			self:_rebuild()
			self:_center()
		end
	end))
	return self
end

-- ---------------------------------------------------------------------------------------------
-- What the player has
-- ---------------------------------------------------------------------------------------------

--- (have, total) of a page: its stamps, or for Rewards the rewards reached.
function Passport._progress(_self, page: string, set: any): (number, number)
	if page == Passport.PAGE_ALL then
		return Album.count(set), Album.TOTAL
	elseif page == Passport.PAGE_REWARDS then
		local n = 0
		for _ in Album.reached(set) do
			n += 1
		end
		return n, #Album.MILESTONES
	end
	return Album.continent_progress(set, page)
end

--- The stamps that arrived since the album was last looked at become NEW, and the store is told they
--- were seen. True when there were any.
function Passport._take_fresh(self): boolean
	local fresh = ProgressStore.fresh()
	if #fresh == 0 then
		return false
	end
	for _, code in fresh do
		if Album.valid(code) then
			self._new[code] = true
		end
	end
	ProgressStore.mark_seen()
	return true
end

--- A continent's reward (its row of Data/Passport.MILESTONES), or nil.
local function continent_reward(id: string): any
	for _, m in Album.MILESTONES do
		if m.kind == "continent" and m.continent == id then
			return m
		end
	end
	return nil
end

--- The line under the page: what it is worth, in one short sentence.
function Passport._foot_text(self, set: any): string
	if not ProgressStore.loaded() then
		return "Loading your passport..."
	end
	local page = self._page
	if page == Passport.PAGE_REWARDS then
		return "You get the Stars the moment you reach a reward."
	end
	if page == Passport.PAGE_ALL then
		local n = Album.count(set)
		if n == 0 then
			return "Conquer a country in any match to get its stamp."
		end
		local nx = Album.next_milestone(set)
		if nx == nil then
			return "Every country conquered. The world is yours!"
		end
		local have, need = Album.milestone_progress(set, nx)
		return string.format("Next reward: %s. %d to go.", nx.label, math.max(need - have, 0))
	end
	local k = Album.continent(page)
	local m = continent_reward(page)
	if k == nil or m == nil then
		return ""
	end
	local have, total = Album.continent_progress(set, page)
	if have >= total then
		return string.format("%s complete! You won %s Stars.", k.name, UICtx.commas(m.stars))
	end
	return string.format("Conquer all of %s to win %s Stars. %d to go.", k.name, UICtx.commas(m.stars), total - have)
end

-- ---------------------------------------------------------------------------------------------
-- The page list
-- ---------------------------------------------------------------------------------------------

--- One row of the page list: the page's name, its count, its bar and the dot of a new stamp.
function Passport._page_row(self, page: any, order: number, h: number, fs: number): any
	local s = UITheme.scale
	local host = self._pages_host
	local b = make("TextButton", {
		Name = page.id,
		Text = "",
		AutoButtonColor = false,
		BackgroundColor3 = WHITE,
		BorderSizePixel = 0,
		LayoutOrder = order,
		Size = UDim2.new(1, -math.floor(6 * s), 0, h),
		ZIndex = 41,
	})
	corner(b, 9 * s)
	local stroke = make("UIStroke", {
		ApplyStrokeMode = Enum.ApplyStrokeMode.Border,
		Color = WHITE,
		Thickness = 1,
	}, b)
	local side = math.floor(10 * s)
	local lift = math.floor(5 * s)
	-- (as wide as the longest count it can show: "144/144" on All, "45/45" on any other)
	local total = if page.id == Passport.PAGE_ALL then Album.TOTAL else 45
	local count_w = px(width(string.format("%d/%d", total, total), fs - 1.5, 600) + 4)
	local name = make("TextLabel", {
		Name = "PageName",
		BackgroundTransparency = 1,
		FontFace = UITheme.font(700),
		TextSize = UITheme.text_size(fs),
		TextColor3 = WHITE,
		TextXAlignment = Enum.TextXAlignment.Left,
		TextTruncate = Enum.TextTruncate.AtEnd,
		Text = page.name,
		Position = UDim2.fromOffset(side, 0),
		Size = UDim2.new(1, -side * 2 - count_w, 1, -lift),
		ZIndex = 42,
	}, b)
	local count = make("TextLabel", {
		Name = "Count",
		BackgroundTransparency = 1,
		FontFace = UITheme.font(600),
		TextSize = UITheme.text_size(fs - 1.5),
		TextColor3 = TEXT_2,
		TextXAlignment = Enum.TextXAlignment.Right,
		Text = "",
		AnchorPoint = Vector2.new(1, 0),
		Position = UDim2.new(1, -side, 0, 0),
		Size = UDim2.new(0, count_w, 1, -lift),
		ZIndex = 42,
	}, b)
	local track = make("Frame", {
		Name = "Track",
		BackgroundColor3 = WHITE,
		BorderSizePixel = 0,
		AnchorPoint = Vector2.new(0, 1),
		Position = UDim2.new(0, side, 1, -math.floor(5 * s)),
		Size = UDim2.new(1, -side * 2, 0, math.max(2, math.floor(3 * s))),
		ZIndex = 42,
	}, b)
	corner(track, -1)
	local fill = make("Frame", {
		Name = "Fill",
		BackgroundColor3 = if page.id == Passport.PAGE_REWARDS then GOLD else GREEN,
		BorderSizePixel = 0,
		Size = UDim2.fromScale(0, 1),
		ZIndex = 43,
	}, track)
	corner(fill, -1)
	local dot = make("Frame", {
		Name = "New",
		BackgroundColor3 = GOLD,
		BorderSizePixel = 0,
		AnchorPoint = Vector2.new(1, 0),
		Position = UDim2.new(1, -math.floor(4 * s), 0, math.floor(4 * s)),
		Size = UDim2.fromOffset(math.floor(7 * s), math.floor(7 * s)),
		Visible = false,
		ZIndex = 44,
	}, b)
	corner(dot, -1)
	host:_part(name, "TextTransparency", 1.0)
	host:_part(count, "TextTransparency", 1.0)
	host:_part(track, "BackgroundTransparency", 0.1)
	host:_part(fill, "BackgroundTransparency", 1.0)
	host:_part(dot, "BackgroundTransparency", 1.0)
	local row = { button = b, stroke = stroke, name = name, count = count, fill = fill, dot = dot, hover = false }
	b.MouseEnter:Connect(function()
		row.hover = true
		self:_style_row(page.id)
	end)
	b.MouseLeave:Connect(function()
		row.hover = false
		self:_style_row(page.id)
	end)
	b.Activated:Connect(function()
		self:_pick(page.id)
	end)
	b.Parent = self._psf
	return row
end

--- A row's ground and outline: the page shown, a row under the pointer, any other.
function Passport._style_row(self, id: string)
	local row = self._rows[id]
	if row == nil then
		return
	end
	local host = self._pages_host
	local sel = id == self._page
	row.button.BackgroundColor3 = if sel then GREEN else WHITE
	row.stroke.Color = if sel then GREEN else WHITE
	host:_part(row.button, "BackgroundTransparency", if sel then 0.2 elseif row.hover then 0.11 else 0.05)
	host:_part(row.stroke, "Transparency", if sel then 0.9 else 0.09)
end

function Passport._drop_rows(self)
	local host = self._pages_host
	for _, row in self._rows do
		host:_drop_part(row.button)
		for _, d in row.button:GetDescendants() do
			host:_drop_part(d)
		end
		row.button:Destroy()
	end
	table.clear(self._rows)
	self._rows_built = nil
end

--- Builds the page list with rows `h` logical px high, `gap` apart, in type of `fs`.
function Passport._build_rows(self, h: number, gap: number, fs: number)
	-- (a relayout that changes none of it keeps the rows it has)
	local key = table.concat({ tostring(h), tostring(gap), tostring(fs), tostring(UITheme.scale) }, "|")
	if key == self._rows_built then
		return
	end
	self:_drop_rows()
	self._rows_built = key
	self._plist.Padding = UDim.new(0, px(gap))
	for i, page in ipairs(page_list()) do
		self._rows[page.id] = self:_page_row(page, i, px(h), fs)
	end
end

--- Every row's count, bar and dot, and which is the page shown.
function Passport._refresh_rows(self, set: any)
	-- the pages a new stamp is on
	local dotted: { [string]: boolean } = {}
	for code in self._new do
		local country = Album.get(code)
		if country ~= nil then
			dotted[country.continent] = true
			dotted[Passport.PAGE_ALL] = true
		end
	end
	for id, row in self._rows do
		local have, total = self:_progress(id, set)
		row.count.Text = string.format("%d/%d", have, total)
		row.count.TextColor3 = if total > 0 and have >= total then GREEN else TEXT_2
		row.fill.Size = UDim2.fromScale(if total > 0 then math.clamp(have / total, 0, 1) else 0, 1)
		row.dot.Visible = dotted[id] == true and id ~= self._page
		self:_style_row(id)
	end
end

function Passport._pick(self, id: string)
	if id == self._page then
		return
	end
	self._page = id
	self.ctx:sfx("tab")
	self._sf.CanvasPosition = Vector2.zero
	self:_refresh()
	self:_rebuild()
	self:_center()
end

-- ---------------------------------------------------------------------------------------------
-- The page: stamps, or rewards
-- ---------------------------------------------------------------------------------------------

--- A fresh stamp landing: the seal waits `delay` seconds, then drops from big to its own size.
function Passport._drop_seal(self, seal: any, delay: number)
	if not IS_ROBLOX then
		return
	end
	local us = make("UIScale", { Scale = 2.6 }, seal)
	seal.Visible = false
	task.delay(delay, function()
		if seal.Parent == nil or not self.is_open then
			return
		end
		seal.Visible = true
		self.ctx:sfx("confirm", -6.0)
		local info = TweenInfo.new(0.28, Enum.EasingStyle.Back, Enum.EasingDirection.Out)
		game:GetService("TweenService"):Create(us, info, { Scale = 1 }):Play()
	end)
end

--- One stamp. `have`: conquered; `fresh`: and new since the last look; `drop`: its seal lands after
--- that many seconds (nil: it is just there).
function Passport._card(self, country: any, order: number, have: boolean, fresh: boolean, drop: number?): any
	local s = UITheme.scale
	local host = self._host
	local w = math.floor(self._card_w * s)
	local pad = math.floor(7 * s)
	local fw = w - pad * 2
	local fh = math.floor(fw * 0.56)
	local ink = if fresh then GOLD else GREEN
	local b = make("Frame", {
		Name = country.code,
		BackgroundColor3 = if have then ink else WHITE,
		BorderSizePixel = 0,
		LayoutOrder = order,
		ZIndex = 41,
	})
	corner(b, 10 * s)
	local stroke = make("UIStroke", {
		ApplyStrokeMode = Enum.ApplyStrokeMode.Border,
		Color = if have then ink else WHITE,
		Thickness = if have then math.max(1, math.floor(1.5 * s + 0.5)) else 1,
	}, b)
	-- the flag on a dark plate (flags are 3:2 or 2:1: the plate takes up what one leaves empty)
	local plate = make("Frame", {
		Name = "Plate",
		BackgroundColor3 = BLACK,
		BorderSizePixel = 0,
		Position = UDim2.fromOffset(pad, pad),
		Size = UDim2.fromOffset(fw, fh),
		ZIndex = 42,
	}, b)
	corner(plate, 6 * s)
	local inset = math.floor(4 * s)
	local flag = make("ImageLabel", {
		Name = "Flag",
		BackgroundTransparency = 1,
		ScaleType = Enum.ScaleType.Fit,
		ImageColor3 = if have then WHITE else DIM_FLAG,
		Position = UDim2.fromOffset(inset, inset),
		Size = UDim2.new(1, -inset * 2, 1, -inset * 2),
		ZIndex = 43,
	}, plate)
	show_flag(flag, country.code)
	-- the name on one line in the largest type it fits at; a name too long for that at any size
	-- ("Central African Republic") takes both lines and the card shows no state line (its seal, or
	-- its dimmed flag, says it)
	local line = pad + fh + math.floor(4 * s)
	local side = math.floor(3 * s)
	local room = self._card_w - 6
	local name_size = fit(country.name, 700, room, { 12, 11, 10 })
	local name = make("TextLabel", {
		Name = "CountryName",
		BackgroundTransparency = 1,
		FontFace = UITheme.font(700),
		TextSize = UITheme.text_size(name_size or 11),
		TextColor3 = WHITE,
		TextTruncate = Enum.TextTruncate.AtEnd,
		Text = country.name,
		Position = UDim2.fromOffset(side, line),
		Size = UDim2.new(1, -side * 2, 0, math.floor(16 * s)),
		ZIndex = 42,
	}, b)
	local sub = nil
	if name_size == nil then
		name.Size = UDim2.new(1, -side * 2, 0, math.floor(29 * s))
		name.TextWrapped = true
		name.TextScaled = true
		make("UITextSizeConstraint", {
			MaxTextSize = UITheme.text_size(11),
			MinTextSize = math.max(1, UITheme.text_size(8)),
		}, name)
	else
		local state = if fresh then "New stamp!" elseif have then "Conquered" else map_hint(country)
		local weight = if have then 700 else 500
		sub = make("TextLabel", {
			Name = "State",
			BackgroundTransparency = 1,
			FontFace = UITheme.font(weight),
			TextSize = UITheme.text_size(fit(state, weight, room, { 10, 9, 8 }) or 8),
			TextColor3 = if have then ink else TEXT_3,
			TextTruncate = Enum.TextTruncate.AtEnd,
			Text = state,
			Position = UDim2.fromOffset(side, line + math.floor(16 * s)),
			Size = UDim2.new(1, -side * 2, 0, math.floor(13 * s)),
			ZIndex = 42,
		}, b)
	end
	host:_part(b, "BackgroundTransparency", if have then 0.11 else 0.04)
	host:_part(stroke, "Transparency", if have then 0.85 else 0.09)
	host:_part(plate, "BackgroundTransparency", if have then 0.3 else 0.18)
	host:_part(flag, "ImageTransparency", if have then 1.0 else 0.42)
	host:_part(name, "TextTransparency", if have then 1.0 else 0.62)
	if sub ~= nil then
		host:_part(sub, "TextTransparency", if have then 1.0 else 0.9)
	end
	if have then
		-- the stamp: a round seal in the ink's colour, leaning, on the flag's lower right corner, with
		-- a second thin ring around it as a rubber stamp leaves one
		local d = math.floor(math.clamp(self._card_w * 0.25, 22, 28) * s)
		local seal = make("Frame", {
			Name = "Seal",
			BackgroundColor3 = if fresh then INK_GOLD else INK_GREEN,
			BorderSizePixel = 0,
			AnchorPoint = Vector2.new(0.5, 0.5),
			Position = UDim2.fromOffset(pad + fw - math.floor(6 * s), pad + fh - math.floor(12 * s)),
			Size = UDim2.fromOffset(d, d),
			Rotation = -14,
			ZIndex = 44,
		}, b)
		corner(seal, -1)
		local ring = make("UIStroke", {
			ApplyStrokeMode = Enum.ApplyStrokeMode.Border,
			Color = ink,
			Thickness = math.max(1, math.floor(2 * s)),
		}, seal)
		local check = make("ImageLabel", {
			Name = "Check",
			BackgroundTransparency = 1,
			Image = UITheme.icon("check") or "",
			ImageColor3 = ink,
			ScaleType = Enum.ScaleType.Fit,
			AnchorPoint = Vector2.new(0.5, 0.5),
			Position = UDim2.fromScale(0.5, 0.5),
			Size = UDim2.fromScale(0.56, 0.56),
			ZIndex = 45,
		}, seal)
		local outer = make("Frame", {
			Name = "Ring",
			BackgroundTransparency = 1,
			BorderSizePixel = 0,
			AnchorPoint = Vector2.new(0.5, 0.5),
			Position = UDim2.fromScale(0.5, 0.5),
			Size = UDim2.new(1, math.floor(8 * s), 1, math.floor(8 * s)),
			ZIndex = 44,
		}, seal)
		corner(outer, -1)
		local outer_ring = make("UIStroke", {
			ApplyStrokeMode = Enum.ApplyStrokeMode.Border,
			Color = ink,
			Thickness = 1,
		}, outer)
		host:_part(seal, "BackgroundTransparency", 0.94)
		host:_part(ring, "Transparency", 1.0)
		host:_part(check, "ImageTransparency", 1.0)
		host:_part(outer_ring, "Transparency", 0.55)
		if drop ~= nil then
			self:_drop_seal(seal, drop)
		end
	end
	if fresh then
		-- the NEW sticker, leaning over the flag's top left corner
		local tag = make("TextLabel", {
			Name = "NewTag",
			BackgroundColor3 = GOLD,
			BorderSizePixel = 0,
			FontFace = UITheme.font(800),
			TextSize = UITheme.text_size(9),
			TextColor3 = Color3.fromRGB(46, 30, 2),
			Text = "New",
			AnchorPoint = Vector2.new(0, 0),
			Position = UDim2.fromOffset(pad - math.floor(3 * s), pad - math.floor(3 * s)),
			Size = UDim2.fromOffset(math.floor(32 * s), math.floor(15 * s)),
			Rotation = -8,
			ZIndex = 46,
		}, b)
		corner(tag, 4 * s)
		host:_part(tag, "BackgroundTransparency", 1.0)
		host:_part(tag, "TextTransparency", 1.0)
	end
	b.Parent = self._sf
	return b
end

--- One reward (a row of Data/Passport.MILESTONES): a disc (a check when it is reached), its name, how
--- far it is with a bar, and its Stars.
function Passport._reward(self, m: any, order: number, set: any): any
	local s = UITheme.scale
	local host = self._host
	local have, need = Album.milestone_progress(set, m)
	local done = have >= need
	local tone = if done then GREEN else GOLD
	local b = make("Frame", {
		Name = m.key,
		BackgroundColor3 = if done then GREEN else WHITE,
		BorderSizePixel = 0,
		LayoutOrder = order,
		ZIndex = 41,
	})
	corner(b, 10 * s)
	local stroke = make("UIStroke", {
		ApplyStrokeMode = Enum.ApplyStrokeMode.Border,
		Color = if done then GREEN else WHITE,
		Thickness = 1,
	}, b)
	local d = math.floor(30 * s)
	local left = math.floor(10 * s)
	local disc = make("Frame", {
		Name = "Disc",
		BackgroundColor3 = if done then INK_GREEN else INK_NONE,
		BorderSizePixel = 0,
		AnchorPoint = Vector2.new(0, 0.5),
		Position = UDim2.new(0, left, 0.5, 0),
		Size = UDim2.fromOffset(d, d),
		ZIndex = 42,
	}, b)
	corner(disc, -1)
	local disc_ring = make("UIStroke", {
		ApplyStrokeMode = Enum.ApplyStrokeMode.Border,
		Color = tone,
		Thickness = math.max(1, math.floor(1.5 * s + 0.5)),
	}, disc)
	local icon = make("ImageLabel", {
		Name = "Icon",
		BackgroundTransparency = 1,
		Image = UITheme.icon(if done then "check" else "star") or "",
		ImageColor3 = tone,
		ScaleType = Enum.ScaleType.Fit,
		AnchorPoint = Vector2.new(0.5, 0.5),
		Position = UDim2.fromScale(0.5, 0.5),
		Size = UDim2.fromScale(0.52, 0.52),
		ZIndex = 43,
	}, disc)
	-- the name and the bar between the disc and the Stars
	local x0 = left + d + math.floor(10 * s)
	local stars_w = math.floor(100 * s)
	local far_w = math.floor(58 * s)
	local row_w = self._grid_w - Passport.GUTTER - 2
	local name_room = row_w - (x0 + stars_w + far_w) / s
	local name_size = fit(m.label, 700, name_room, { 13, 12, 11 })
	if name_size == nil then
		-- a narrow phone: "North America complete" takes the room of the "7 / 9" beside it (the bar
		-- under it says as much)
		far_w = 0
		name_size = fit(m.label, 700, row_w - (x0 + stars_w) / s, { 13, 12, 11 }) or 11
	end
	local name = make("TextLabel", {
		Name = "RewardName",
		BackgroundTransparency = 1,
		FontFace = UITheme.font(700),
		TextSize = UITheme.text_size(name_size),
		TextColor3 = WHITE,
		TextXAlignment = Enum.TextXAlignment.Left,
		TextTruncate = Enum.TextTruncate.AtEnd,
		Text = m.label,
		Position = UDim2.new(0, x0, 0.5, -math.floor(19 * s)),
		Size = UDim2.new(1, -x0 - stars_w - far_w, 0, math.floor(18 * s)),
		ZIndex = 42,
	}, b)
	if far_w > 0 then
		local far = make("TextLabel", {
			Name = "Progress",
			BackgroundTransparency = 1,
			FontFace = UITheme.font(600),
			TextSize = UITheme.text_size(11),
			TextColor3 = if done then GREEN else TEXT_2,
			TextXAlignment = Enum.TextXAlignment.Right,
			Text = if done then "Done" else string.format("%d / %d", have, need),
			AnchorPoint = Vector2.new(1, 0),
			Position = UDim2.new(1, -stars_w, 0.5, -math.floor(19 * s)),
			Size = UDim2.fromOffset(far_w, math.floor(18 * s)),
			ZIndex = 42,
		}, b)
		host:_part(far, "TextTransparency", 1.0)
	end
	local track = make("Frame", {
		Name = "Track",
		BackgroundColor3 = WHITE,
		BorderSizePixel = 0,
		Position = UDim2.new(0, x0, 0.5, math.floor(6 * s)),
		Size = UDim2.new(1, -x0 - stars_w, 0, math.max(2, math.floor(4 * s))),
		ZIndex = 42,
	}, b)
	corner(track, -1)
	local fill = make("Frame", {
		Name = "Fill",
		BackgroundColor3 = tone,
		BorderSizePixel = 0,
		Size = UDim2.fromScale(if need > 0 then math.clamp(have / need, 0, 1) else 0, 1),
		ZIndex = 43,
	}, track)
	corner(fill, -1)
	local right = math.floor(12 * s)
	local stars = make("TextLabel", {
		Name = "Stars",
		BackgroundTransparency = 1,
		FontFace = UITheme.font(800),
		TextSize = UITheme.text_size(14),
		TextColor3 = tone,
		TextXAlignment = Enum.TextXAlignment.Right,
		Text = UICtx.commas(m.stars),
		AnchorPoint = Vector2.new(1, 0.5),
		Position = UDim2.new(1, -right, 0.5, 0),
		Size = UDim2.fromOffset(math.floor(56 * s), math.floor(20 * s)),
		ZIndex = 42,
	}, b)
	local star = make("ImageLabel", {
		Name = "Star",
		BackgroundTransparency = 1,
		Image = UITheme.icon("star") or "",
		ImageColor3 = tone,
		ScaleType = Enum.ScaleType.Fit,
		AnchorPoint = Vector2.new(1, 0.5),
		Position = UDim2.new(1, -right - math.floor(60 * s), 0.5, 0),
		Size = UDim2.fromOffset(math.floor(14 * s), math.floor(14 * s)),
		ZIndex = 42,
	}, b)
	host:_part(b, "BackgroundTransparency", if done then 0.1 else 0.05)
	host:_part(stroke, "Transparency", if done then 0.6 else 0.09)
	host:_part(disc, "BackgroundTransparency", 0.94)
	host:_part(disc_ring, "Transparency", if done then 1.0 else 0.6)
	host:_part(icon, "ImageTransparency", if done then 1.0 else 0.85)
	host:_part(name, "TextTransparency", 1.0)
	host:_part(track, "BackgroundTransparency", 0.1)
	host:_part(fill, "BackgroundTransparency", 1.0)
	host:_part(stars, "TextTransparency", 1.0)
	host:_part(star, "ImageTransparency", 1.0)
	b.Parent = self._sf
	return b
end

function Passport._drop_cards(self)
	local host = self._host
	for _, b in self._cards do
		host:_drop_part(b)
		for _, d in b:GetDescendants() do
			host:_drop_part(d)
		end
		b:Destroy()
	end
	table.clear(self._cards)
	self._built = nil
end

--- The countries of the page shown, in the order their cards go: the new stamps, the other stamps,
--- then the countries still to conquer, each group in the album's order (continent, name).
function Passport._stamps_of(self, set: any): { any }
	local list = {}
	local page = self._page
	for i, country in ipairs(Album.COUNTRIES) do
		if page == Passport.PAGE_ALL or country.continent == page then
			local have = set[country.code] == true
			local fresh = have and self._new[country.code] == true
			table.insert(list, {
				country = country,
				have = have,
				fresh = fresh,
				rank = (if fresh then 0 elseif have then 1 else 2) * 1000 + i,
			})
		end
	end
	table.sort(list, function(a, b)
		return a.rank < b.rank
	end)
	return list
end

--- Builds the page's cards (nothing when the page, the stamps and the sizes are what they were built
--- from).
function Passport._rebuild(self)
	local s = UITheme.scale
	local compact = self.ctx.compact == true
	local key = table.concat({
		self._page,
		tostring(self._rev),
		tostring(s),
		tostring(self._card_w),
		tostring(self._grid_w),
		tostring(compact),
		tostring(ProgressStore.loaded()),
	}, "|")
	if key == self._built then
		return
	end
	self:_drop_cards()
	self._built = key
	local set = ProgressStore.stamps()
	local gap = math.floor(Passport.GAP * s)
	if self._page == Passport.PAGE_REWARDS then
		local h = if compact then Passport.REWARD_H_COMPACT else Passport.REWARD_H
		self._grid.CellSize = UDim2.fromOffset(math.floor((self._grid_w - Passport.GUTTER - 2) * s), math.floor(h * s))
		self._grid.CellPadding = UDim2.fromOffset(gap, math.floor(6 * s))
		for i, m in ipairs(Album.MILESTONES) do
			table.insert(self._cards, self:_reward(m, i, set))
		end
		return
	end
	local w = math.floor(self._card_w * s)
	local fh = math.floor((w - math.floor(7 * s) * 2) * 0.56)
	local h = math.floor(7 * s) + fh + math.floor(4 * s) + math.floor(16 * s) + math.floor(13 * s) + math.floor(5 * s)
	self._grid.CellSize = UDim2.fromOffset(w, h)
	self._grid.CellPadding = UDim2.fromOffset(gap, gap)
	local drops = 0
	for i, e in ipairs(self:_stamps_of(set)) do
		local drop: number? = nil
		if self._slam and e.fresh and drops < Passport.SLAMS then
			drop = 0.32 + drops * 0.16
			drops += 1
		end
		table.insert(self._cards, self:_card(e.country, i, e.have, e.fresh, drop))
	end
	self._slam = false
end

--- The count, the bars, the next reward, the page list and the line under the page.
function Passport._refresh(self)
	local set = ProgressStore.stamps()
	local n, total = Album.count(set), Album.TOTAL
	self._num:set_text(tostring(n))
	self._of:set_text("/ " .. tostring(total))
	self._bar:set_target(if total > 0 then n / total else 0)
	local nx = Album.next_milestone(set)
	if nx ~= nil then
		self._next:set_text(nx.label)
		self._next_stars:set_text(UICtx.commas(nx.stars))
	end
	local show_next = nx ~= nil and self.ctx.compact ~= true
	if self._next_box.visible ~= show_next then
		self._next_box:set_visible(show_next)
	end
	self:_refresh_rows(set)
	self._foot:set_text(self:_foot_text(set))
end

-- ---------------------------------------------------------------------------------------------
-- Window
-- ---------------------------------------------------------------------------------------------

local flags_preloaded = false
--- (this fork) Fetches every flag atlas (Assets/Flags) once a session, the first time the album opens,
--- in the background: a fresh upload not in the cache yet drew its flags blank on the first draw
--- (Chad and Eswatini, atlas 4, 2026-12-04). By image labels: PreloadAsync given the ids as strings
--- fails for images (Map/AtlasReady).
local function preload_flags()
	if flags_preloaded or not IS_ROBLOX then
		return
	end
	flags_preloaded = true
	task.spawn(function()
		local labels = {}
		pcall(function()
			local rs = (game :: any):GetService("ReplicatedStorage")
			local Flags: any = require((rs:WaitForChild("Airfront") :: any).Assets.Flags)
			for _, id in Flags.atlases or {} do
				if type(id) == "string" and id ~= "" then
					table.insert(labels, make("ImageLabel", { Image = id }))
				end
			end
			(game :: any):GetService("ContentProvider"):PreloadAsync(labels)
		end)
		for _, l in labels do
			l:Destroy()
		end
	end)
end

--- Opens the album: on the page it was left on, or on All when a stamp is new (new stamps come first
--- there), or on `page` ("all", a continent's id, "rewards") when one is asked for.
function Passport.open(self, page: string?)
	if self.is_open then
		return
	end
	self.is_open = true
	preload_flags()
	table.clear(self._new)
	local fresh = self:_take_fresh()
	if fresh then
		self._page = Passport.PAGE_ALL
	end
	if type(page) == "string" then
		for _, p in page_list() do
			if p.id == page then
				self._page = page
			end
		end
	end
	self._slam = fresh
	self._built = nil
	self._sf.CanvasPosition = Vector2.zero
	self:set_visible(true)
	self:apply_layout()
	self._panel:set_modulate_a(1.0)
	self._dim:set_modulate_a(0.0)
	W.fade(self._dim, 1.0, 0.2)
	UICtx.pop_in(self._panel, 0.0, 0.94, 0.3)
	self.ctx:sfx("open")
end

function Passport.close(self)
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
			-- (a full page is 144 cards: nothing is kept for a closed window)
			self:_drop_cards()
		end
	end)
	self.closed:Fire()
end

function Passport.apply_layout(self)
	if not self.is_open then
		return
	end
	local ctx = self.ctx
	local area = ctx:clear_rect()
	local compact = ctx.compact == true
	-- a phone (landscape: wide, short): slimmer edges, a smaller title, the count on one line with
	-- its bar (no caption, no next reward: the line under the page names it)
	local pad_h, pad_v = if compact then 14 else 22, if compact then 10 else 18
	self._panel:set_padding(pad_h, pad_v, pad_h, pad_v)
	self._cols:set_separation(if compact then 10 else 16)
	self._left:set_separation(if compact then 6 else 10)
	self._right:set_separation(if compact then 6 else 10)
	self._head:set_separation(if compact then 10 else 14)
	self._title:set_font_size(if compact then 15 else 20)
	self._globe:set_min_size(if compact then Vector2.new(14, 14) else Vector2.new(18, 18))
	self._num:set_font_size(if compact then 22 else 34)
	self._of:set_font_size(if compact then 14 else 18)
	self._foot:set_font_size(if compact then 11 else 12)
	if self._cap.visible ~= not compact then
		self._cap:set_visible(not compact)
	end
	local side = if compact then 30 else 34
	self._close:set_min_size(Vector2.new(side, side))
	local pages_w = if compact then Passport.PAGES_W_COMPACT else Passport.PAGES_W
	-- the grid takes the width and height the screen leaves, in whole columns of cards
	local gap = Passport.GAP
	local room = math.clamp(
		area.Width - pad_h * 2 - pages_w - self._cols.separation - 16,
		Passport.CARD_W_MIN * 3 + gap * 2 + Passport.GUTTER,
		Passport.GRID_SIZE.X
	)
	local inner = room - Passport.GUTTER
	-- as few columns as fill the width with cards of full size (five on a desktop); one less when
	-- that would make them narrower than a card may be (never fewer than three: the least width
	-- holds three of the narrowest)
	local n = math.max(3, math.ceil((inner + gap) / (Passport.CARD_W + gap)))
	local cw = math.min(math.floor((inner - gap * (n - 1)) / n), Passport.CARD_W)
	if n > 3 and cw < Passport.CARD_W_MIN then
		n -= 1
		cw = math.min(math.floor((inner - gap * (n - 1)) / n), Passport.CARD_W)
	end
	-- (the grid is as wide as its columns: nothing is left over beside the last one)
	local gw = n * cw + gap * (n - 1) + Passport.GUTTER
	self._card_w = cw
	self._grid_w = gw
	UITheme.fix_width(self._foot, gw, W.ALIGN_LEFT, false)
	local gh = math.clamp(area.Height - (if compact then 90 else 150), 110, Passport.GRID_SIZE.Y)
	self._host:set_min_size(Vector2.new(gw, gh))
	self._pages_host:set_min_size(Vector2.new(pages_w, 60))
	self:_refresh()
	-- still taller than the screen (a short phone): the grid gives up what it can
	local over = self._panel:get_combined_minimum_size().Y - (area.Height - 4)
	if over > 0 then
		gh = math.max(90, gh - over)
		self._host:set_min_size(Vector2.new(gw, gh))
	end
	-- the page list is as tall as the right side: its rows share that (and scroll when even the
	-- lowest row height does not fit)
	local rows = #Album.CONTINENTS + 2
	local row_gap = if compact then 3 else 5
	local tall = self._right:get_combined_minimum_size().Y
		- self._name:get_combined_minimum_size().Y
		- self._left.separation
	local row_h = math.clamp(math.floor((tall - row_gap * (rows - 1)) / rows), Passport.ROW_H_MIN, Passport.ROW_H)
	self:_build_rows(row_h, row_gap, if compact then 12 else 14)
	self:_refresh_rows(ProgressStore.stamps())
	self:_rebuild()
	self:_center()
end

function Passport._center(self)
	if not self.is_open then
		return
	end
	local area = self.ctx:clear_rect()
	local sz = self._panel:get_combined_minimum_size()
	local p = area.Min + (Vector2.new(area.Width, area.Height) - sz) * 0.5
	local y = math.max(p.Y, area.Min.Y + 4.0)
	local rp = Vector2.new(math.floor(p.X + 0.5), math.floor(y + 0.5))
	self._panel:set_offsets(rp.X, rp.Y, rp.X, rp.Y)
	self._panel:reset_size()
end

return Passport
