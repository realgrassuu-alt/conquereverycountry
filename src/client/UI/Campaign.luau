--!nonstrict
-- The Campaign's mission window (this fork; Data/Campaign has the story and the ten missions).
-- (2026-12-04, the owner: "make this campaign UI better too, remove these useless sections like 'bad
-- guys'") Three tabs in the head and nothing else to learn:
--   * Missions: the list down the left, grouped by act (a number badge, the title, where and when, the
--     stars; a locked one is dim and says which mission opens it), and the chosen mission's card on the
--     right: its map as a banner (mission number, act, title, place, stars), tags (how hard, the goal,
--     the race), WHY WE FIGHT (`level.why`, the line the mission's intro scene also shows) and the goal,
--     the opponent (portrait, name, role; the guide in a mission without rivals), the times for two and
--     three stars, and a big PLAY.
--   * Characters ("Cast" on a phone): a card each in the order the player meets them, no side tag and
--     no grouping (the owner, 2026-12-04: the player works out who is who), a dark "?" for somebody
--     not met yet (Data/Campaign.met).
--   * Story: the prologue again, the two endings (Data/Campaign.ENDINGS: one seen can be watched again,
--     one not seen says how to reach it) and, once mission 10 is won, the epilogue again.
--   Gone since 2026-12-04: the "Bad guys" page (the Characters page has the Iron Compass), the radio
--   briefing box (the mission's intro scene speaks it), the path line, the head's separate "Story"
--   button (the Story tab).
-- Made for a phone held sideways first (about 750 x 380): PLAY is always on screen.
-- The stars come from UI/ProgressStore (the server's record) and the window follows its `changed`.
-- Nothing is uploaded: frames, strokes, text, the kit's icons and the maps' own thumbnails.
-- Built as ThemePicker and MapPicker are: raw instances in a kit Control, so the panel's fade reaches
-- them and a list can scroll under a thumb.
-- The story's cutscenes start here (UI/StoryScene, reached as `ctx.story`):
--   * the first time the window is asked for (no star yet, prologue not seen): Data/Campaign.PROLOGUE
--     plays, then the window shows. Without a scene player the old story pages (Data/Campaign.INTRO, a
--     big word, a line, NEXT) stand in;
--   * PLAY on a mission not won yet: its intro plays, the match starts after it (or on Skip). A mission
--     won before starts at once, and has a small "Story" button next to PLAY: intro, outro (and after
--     the last mission the epilogue) again, as one scene.
--
--   Campaign.new(ctx)
--   :open(focus_id?)     (focus_id: the mission to show; else the next one to play)
--   :close()
--   .is_open
--   :apply_layout()
--   :show_page(name)     "missions" | "cast" | "story" ("endings" = "story", "villains" = "cast")
--   :show_cast(on?)      the cast's page in the body's place, or the missions again
--   .closed (Signal: for_play)   the window closed (for_play: because PLAY was pressed; `play` follows)
--   .play (Signal: level_id)     PLAY was pressed on an open mission (the window has closed itself; it
--                                fires after the mission's intro when that plays)

local UITheme = require("./UITheme")
local W = require("./Widgets")
local GlassPanel = require("./GlassPanel")
local UICtx = require("./UICtx")
local ProgressStore = require("./ProgressStore")
local UIMaps = require("./UIMaps")
local Signal = UITheme.core("Signal")
local Data = UICtx.data("Campaign")
-- (round 5) the missions' objectives and first-win rewards (nil while it does not load)
local Ops = (function(): any
	local ok, m = pcall(UICtx.data, "CampaignOps")
	return if ok then m else nil
end)()
-- the cast (who a character is, their portrait), the endings, the kit's scrolling box
local StoryCast = require("./StoryCast")
local StoryStage = require("./StoryStage")
local Scroll = (require("./HelpOverlay") :: any).Scroll

local Campaign = W.class(W.Control)

--- The [ui] setting that says the story's first pages were shown.
Campaign.SEEN_KEY = "campaign_intro"
--- The [ui] setting that says the prologue (the cutscene) was shown.
Campaign.PROLOGUE_KEY = "campaign_prologue"
--- The boss's portrait on a mission's card (desktop, phone), a character's on the cast's page, and the
--- least body width that has two cards a row there (and on the Story page).
Campaign.BOSS_FACE = 88
Campaign.BOSS_FACE_COMPACT = 56
Campaign.CAST_FACE = 72
Campaign.CAST_FACE_COMPACT = 56
Campaign.CAST_TWO_W = 560
Campaign.STORY_TWO_W = 600
--- The pages the head's tabs show in the body's place (besides the missions), and the old names that
--- still reach one (dev commands: `win campaign villains|endings`).
Campaign.PAGES = { cast = true, story = true }
Campaign.PAGE_ALIAS = { endings = "story", villains = "cast", characters = "cast" }
--- The tabs, in order.
Campaign.TABS = { "missions", "cast", "story" }
--- What the game calls its three difficulties (TitleScreen.DIFFS).
Campaign.DIFFS = { [0] = "Relaxed", "Standard", "Brutal" }

local function px(n: number): number
	return math.floor(n * UITheme.scale + 0.5)
end

local function c3(token: any): Color3
	return UITheme.color3(UITheme.to_rgba(token))
end

--- The window's raw text in the theme's faces, as the kit's own labels pick them. Its sizes were
--- written for Rubik's TextSize (its whole line), so a size is turned into the same em before the
--- face's own TextSize is worked out.
local KIT_WEIGHT = {} :: { [any]: number }
if typeof(game) == "Instance" then
	KIT_WEIGHT = {
		[Enum.FontWeight.Thin] = 100,
		[Enum.FontWeight.ExtraLight] = 200,
		[Enum.FontWeight.Light] = 300,
		[Enum.FontWeight.Regular] = 400,
		[Enum.FontWeight.Medium] = 500,
		[Enum.FontWeight.SemiBold] = 600,
		[Enum.FontWeight.Bold] = 700,
		[Enum.FontWeight.ExtraBold] = 800,
		[Enum.FontWeight.Heavy] = 900,
	}
end

local function kit_weight(weight: Enum.FontWeight): number
	return KIT_WEIGHT[weight] or 600
end

local function font(weight: Enum.FontWeight): Font
	local w = kit_weight(weight)
	return UITheme.face_font(w, UITheme.face_of(w))
end

--- A raw label's TextSize for a size written for this window (see `font`).
local function tsz(size: number, weight: Enum.FontWeight): number
	local w = kit_weight(weight)
	return UITheme.text_size(size / UITheme.LINE_EM, UITheme.face_of(w))
end

--- A raw wrapped label's lines and one line's height (logical px) at this window's `size`, `width`
--- logical px wide (Roblox draws a wrapped line TextSize tall).
local function raw_wrap(text: string, size: number, weight: Enum.FontWeight, width: number): (number, number)
	local w = kit_weight(weight)
	local em = size / UITheme.LINE_EM
	local rows = UITheme.wrapped_lines(text, em, w, math.max(width, 20))
	return rows, UITheme.text_size(em, UITheme.face_of(w)) / math.max(UITheme.scale, 0.01)
end

function Campaign.new(c: any)
	local self = setmetatable({}, Campaign.__mt)
	W.Control._init(self)
	self.ctx = c
	self.closed = Signal.new()
	self.play = Signal.new()
	self.is_open = false
	--- the mission on the card, and the old story page on screen (0: none)
	self.selected = Data.LEVELS[1].id
	self._page = 0
	self._for_play = false
	self._rows = {} :: { [string]: any }
	--- the page in the body's place ("missions", or a Campaign.PAGES key), the missions whose intro
	--- played this session (PLAY does not play it twice), and whether the window waits behind a scene
	self._show = "missions"
	self._intros = {} :: { [string]: boolean }
	self._behind = false
	self:set_anchors_and_offsets_preset(W.PRESET_FULL_RECT)
	self:set_mouse_filter(W.MOUSE_STOP)
	self:set_visible(false)
	self._dim = W.Shade.new(UITheme.rgba(0.01, 0.015, 0.05, 0.55))
	self._dim:set_anchors_and_offsets_preset(W.PRESET_FULL_RECT)
	-- (this fork) a press outside the window does nothing: a window closes by its close button only
	-- (the owner: "if you click outside the frame it closes and u can click stuff underneath"). The
	-- dim still takes the press, so nothing under the window gets it.
	self._dim.gui_input:Connect(function() end)
	self:add_child(self._dim)
	self._panel = GlassPanel.new(22.0, 18.0, 18, true, 34)
	self._panel:set_tint(UITheme.c(UITheme.WINDOW, 0.97))
	self:add_child(self._panel)
	local v = UITheme.vbox(12)
	self._v = v
	self._panel:add_child(v)
	-- head: the campaign's name, the tabs, the stars so far, close
	local head = UITheme.hbox(12)
	self._head = head
	local names = UITheme.vbox(0)
	names.size_flags_horizontal = W.EXPAND_FILL
	names.size_flags_vertical = W.SHRINK_CENTER
	self._kicker = UITheme.caption(Data.SUBTITLE, 11, UITheme.AMBER)
	names:add_child(self._kicker)
	self._title = UITheme.label(UITheme.sentence(Data.TITLE), 20, 700, UITheme.TEXT, 1)
	names:add_child(self._title)
	head:add_child(names)
	local tabs = UITheme.hbox(4)
	tabs.size_flags_vertical = W.SHRINK_CENTER
	self._tab_row = tabs
	self._tabs = {} :: { [string]: any }
	for _, page in Campaign.TABS do
		local b = UITheme.button("", "ChipButton", "", 32.0)
		b.toggle_mode = true
		b:set_font_size(13)
		b:set_min_size(Vector2.new(0, 32))
		b.size_flags_vertical = W.SHRINK_CENTER
		b.pressed:Connect(function()
			if self._show ~= page then
				self.ctx:sfx("tab")
				self:show_page(page)
			else
				-- (a press on the page on screen keeps it chosen)
				self:_page_labels()
			end
		end)
		tabs:add_child(b)
		self._tabs[page] = b
	end
	head:add_child(tabs)
	local stars = UITheme.hbox(5)
	stars.size_flags_vertical = W.SHRINK_CENTER
	local star = UITheme.icon_rect("star", 16, UITheme.GOLD)
	star.size_flags_vertical = W.SHRINK_CENTER
	stars:add_child(star)
	self._stars = UITheme.label("0 / " .. tostring(Data.MAX_STARS), 15, 800, UITheme.GOLD)
	self._stars.size_flags_vertical = W.SHRINK_CENTER
	stars:add_child(self._stars)
	head:add_child(stars)
	local close = UITheme.close_button(34.0)
	close.pressed:Connect(function()
		self:close()
	end)
	head:add_child(close)
	v:add_child(head)
	-- the body: raw instances (the list and the chosen mission's card, or an old story page)
	local host = W.Control.new()
	host:set_mouse_filter(W.MOUSE_PASS)
	self._host = host
	v:add_child(host)
	self._body = UICtx.make("Frame", {
		Name = "Campaign",
		BackgroundTransparency = 1,
		BorderSizePixel = 0,
		Size = UDim2.fromScale(1, 1),
		ZIndex = 40,
	}, host.gui)
	--- the body's size (logical px), set by apply_layout
	self._bw, self._bh = 600, 300
	-- kit nodes over the raw body: the boss's portrait on the mission's card (and the dark "?" plate
	-- of a boss not met yet). Above the body's instances, takes no press.
	local over = W.Control.new()
	over.name = "CampaignOver"
	over:set_anchors_and_offsets_preset(W.PRESET_FULL_RECT)
	over:set_mouse_filter(W.MOUSE_IGNORE)
	host:add_child(over)
	over.gui.ZIndex = 60
	self._over = over
	self._boss_face = StoryCast.portrait(Campaign.BOSS_FACE)
	self._boss_plate = StoryCast.plate(Campaign.BOSS_FACE)
	for _, p in { self._boss_face, self._boss_plate } do
		p:set_mouse_filter(W.MOUSE_IGNORE)
		p:set_visible(false)
		over:add_child(p)
	end
	StoryCast.call(self._boss_plate, "set_character", nil)
	-- the Characters and Story pages: kit cards in a scrolling box, in the body's place while one is on
	local cast = Scroll.new()
	cast.name = "Cast"
	cast:set_visible(false)
	self._cast_box = cast
	v:add_child(cast)
	self._cast_list = nil :: any
	ProgressStore.changed:Connect(function()
		if self.is_open then
			self:_refresh()
		end
	end)
	return self
end

-- ---------------------------------------------------------------------------------------------
-- Raw instances
-- ---------------------------------------------------------------------------------------------

--- A raw instance of the body. `fade` = { property = opacity }: those follow the window's fade
--- (Control._part), so the panel's fade in and out reaches them.
function Campaign._make(self, class: string, props: { [string]: any }, parent: Instance, fade: { [string]: number }?): any
	local inst = UICtx.make(class, props, parent)
	if fade ~= nil then
		for prop, a in fade do
			self._host:_part(inst, prop, a)
		end
	end
	return inst
end

function Campaign._text(
	self,
	parent: Instance,
	text: string,
	size: number,
	weight: Enum.FontWeight,
	color: Color3,
	pos: UDim2,
	dim: UDim2,
	opacity: number?
): TextLabel
	return self:_make("TextLabel", {
		BackgroundTransparency = 1,
		BorderSizePixel = 0,
		FontFace = font(weight),
		TextSize = tsz(size, weight),
		TextColor3 = color,
		Text = text,
		TextXAlignment = Enum.TextXAlignment.Left,
		TextYAlignment = Enum.TextYAlignment.Center,
		TextTruncate = Enum.TextTruncate.AtEnd,
		Position = pos,
		Size = dim,
		ZIndex = 43,
	}, parent, { TextTransparency = opacity or 1.0 })
end

--- A wrapped raw label `rows` lines tall at (x, y) logical px, `w` wide; the last line ends in "..."
--- when the text needs more. Returns its height (logical px).
function Campaign._para(
	self,
	parent: Instance,
	text: string,
	size: number,
	weight: Enum.FontWeight,
	color: Color3,
	x: number,
	y: number,
	w: number,
	max_rows: number
): number
	local rows, lh = raw_wrap(text, size, weight, w)
	rows = math.clamp(rows, 1, math.max(1, max_rows))
	local h = math.ceil(rows * lh + 2)
	local l = self:_text(parent, text, size, weight, color, UDim2.fromOffset(px(x), px(y)), UDim2.fromOffset(px(w), px(h)))
	l.TextWrapped = true
	l.TextYAlignment = Enum.TextYAlignment.Top
	l.LineHeight = 1.0
	return h
end

--- A small heading over a block ("Why we fight"): the accent, bold, tracking.
function Campaign._caption(self, parent: Instance, text: string, color: Color3, x: number, y: number, w: number): number
	local size = if self.ctx.compact then 11 else 12
	self:_text(parent, text, size, Enum.FontWeight.Bold, color, UDim2.fromOffset(px(x), px(y)), UDim2.fromOffset(px(w), px(size + 3)))
	return size + 3
end

--- Destroys everything under `frame` (and forgets its faded properties).
function Campaign._clear(self, frame: Instance?)
	if frame == nil then
		return
	end
	for _, d in frame:GetDescendants() do
		self._host:_drop_part(d)
	end
	self._host:_drop_part(frame)
	frame:Destroy()
end

--- Three stars in a row at `pos` (anchored right and centre), `n` of them gold.
function Campaign._star_row(self, parent: Instance, n: number, size: number, pos: UDim2): Frame
	local row = self:_make("Frame", {
		Name = "Stars",
		BackgroundTransparency = 1,
		AnchorPoint = Vector2.new(1, 0.5),
		Position = pos,
		Size = UDim2.fromOffset(px(size * 3 + 4), px(size)),
		ZIndex = 43,
	}, parent)
	local icon = UITheme.icon("star") or ""
	local gold = c3(UITheme.GOLD)
	for k = 1, 3 do
		self:_make("ImageLabel", {
			BackgroundTransparency = 1,
			Image = icon,
			ImageColor3 = if k <= n then gold else Color3.new(1, 1, 1),
			Position = UDim2.fromOffset(px((k - 1) * (size + 2)), 0),
			Size = UDim2.fromOffset(px(size), px(size)),
			ZIndex = 44,
		}, row, { ImageTransparency = if k <= n then 1.0 else 0.2 })
	end
	return row
end

--- A corner, in this window's radii.
local function corner(inst: Instance, r: number)
	UICtx.make("UICorner", { CornerRadius = UDim.new(0, px(r)) }, inst)
end

-- ---------------------------------------------------------------------------------------------
-- The old story pages (only without a scene player)
-- ---------------------------------------------------------------------------------------------

function Campaign._show_page(self, page: number)
	self._page = page
	self:_rebuild()
end

function Campaign._next_page(self)
	if self._page >= #Data.INTRO then
		self.ctx:set_setting(Campaign.SEEN_KEY, true)
		self.ctx:sfx("confirm")
		self:_show_page(0)
	else
		self.ctx:sfx("click")
		self:_show_page(self._page + 1)
	end
end

function Campaign._build_intro(self)
	local bw, bh = self._bw, self._bh
	local compact = self.ctx.compact == true
	local page = Data.INTRO[self._page]
	-- (the whole page is a button: a tap anywhere turns it)
	local f = self:_make("TextButton", {
		Name = "Story",
		Text = "",
		AutoButtonColor = false,
		BackgroundColor3 = Color3.new(0, 0, 0),
		BorderSizePixel = 0,
		Size = UDim2.fromScale(1, 1),
		ZIndex = 41,
	}, self._body, { BackgroundTransparency = 0.18 })
	corner(f, UITheme.R_LG)
	self._view = f
	local tw = math.min(bw - 40, 540)
	local title_size = if compact then 34 else 46
	local text_size = if compact then 16 else 19
	local rows, lh = raw_wrap(page.text, text_size, Enum.FontWeight.SemiBold, tw)
	local text_h = rows * lh + 6
	local button_h = if compact then 44 else 50
	local block = title_size + 10 + text_h
	local top = math.max(6, (bh - button_h - 30 - block) * 0.5)
	self:_make("TextLabel", {
		BackgroundTransparency = 1,
		FontFace = font(Enum.FontWeight.Bold),
		TextSize = tsz(title_size, Enum.FontWeight.Bold),
		TextColor3 = c3(UITheme.TEXT),
		Text = page.title,
		Position = UDim2.fromOffset(0, px(top)),
		Size = UDim2.new(1, 0, 0, px(title_size + 4)),
		ZIndex = 43,
	}, f, { TextTransparency = 1.0 })
	self:_make("TextLabel", {
		BackgroundTransparency = 1,
		FontFace = font(Enum.FontWeight.SemiBold),
		TextSize = tsz(text_size, Enum.FontWeight.SemiBold),
		TextColor3 = c3(UITheme.TEXT),
		Text = page.text,
		TextWrapped = true,
		TextYAlignment = Enum.TextYAlignment.Top,
		AnchorPoint = Vector2.new(0.5, 0),
		Position = UDim2.new(0.5, 0, 0, px(top + title_size + 10)),
		Size = UDim2.fromOffset(px(tw), px(text_h)),
		ZIndex = 43,
	}, f, { TextTransparency = 1.0 })
	-- the dots: which page of how many
	local n = #Data.INTRO
	local dots = self:_make("Frame", {
		BackgroundTransparency = 1,
		AnchorPoint = Vector2.new(0.5, 1),
		Position = UDim2.new(0.5, 0, 1, -px(button_h + 18)),
		Size = UDim2.fromOffset(px(n * 14), px(8)),
		ZIndex = 43,
	}, f)
	for k = 1, n do
		local dot = self:_make("Frame", {
			BackgroundColor3 = if k == self._page then c3(UITheme.AMBER) else Color3.new(1, 1, 1),
			BorderSizePixel = 0,
			Position = UDim2.fromOffset(px((k - 1) * 14 + 3), px(2)),
			Size = UDim2.fromOffset(px(8), px(4)),
			ZIndex = 44,
		}, dots, { BackgroundTransparency = if k == self._page then 1.0 else 0.25 })
		corner(dot, 1)
	end
	-- NEXT (the last page: START), and Skip
	local last = self._page >= n
	local next_b = self:_big_button(f, if last then "Start" else "Next", true, button_h)
	next_b.AnchorPoint = Vector2.new(0.5, 1)
	next_b.Position = UDim2.new(0.5, 0, 1, -px(8))
	next_b.Size = UDim2.fromOffset(px(if compact then 180 else 220), px(button_h))
	next_b.Activated:Connect(function()
		self:_next_page()
	end)
	f.Activated:Connect(function()
		self:_next_page()
	end)
	if not last then
		local skip = self:_make("TextButton", {
			Name = "Skip",
			Text = "Skip",
			AutoButtonColor = false,
			BackgroundColor3 = Color3.new(1, 1, 1),
			FontFace = font(Enum.FontWeight.Bold),
			TextSize = tsz(13, Enum.FontWeight.Bold),
			TextColor3 = c3(UITheme.TEXT_2),
			AnchorPoint = Vector2.new(1, 1),
			Position = UDim2.new(1, -px(10), 1, -px(8)),
			Size = UDim2.fromOffset(px(70), px(button_h)),
			ZIndex = 45,
		}, f, { BackgroundTransparency = 0.06, TextTransparency = 1.0 })
		corner(skip, UITheme.R_MD)
		skip.Activated:Connect(function()
			self.ctx:set_setting(Campaign.SEEN_KEY, true)
			self.ctx:sfx("click")
			self:_show_page(0)
		end)
	end
end

--- A big button: the accent's solid (`primary`, ink on the accent) or a quiet raised one with a
--- hairline edge.
function Campaign._big_button(self, parent: Instance, text: string, primary: boolean, _h: number): TextButton
	local b = self:_make("TextButton", {
		Name = text,
		Text = text,
		AutoButtonColor = false,
		BackgroundColor3 = if primary then c3(UITheme.AMBER) else Color3.new(1, 1, 1),
		BorderSizePixel = 0,
		FontFace = font(Enum.FontWeight.Bold),
		TextSize = tsz(18, Enum.FontWeight.Bold),
		TextColor3 = if primary then c3(UITheme.INK) else c3(UITheme.TEXT),
		ZIndex = 45,
	}, parent, { BackgroundTransparency = if primary then 1.0 else 0.07, TextTransparency = 1.0 })
	corner(b, UITheme.R_MD)
	local edge = self:_make("UIStroke", {
		ApplyStrokeMode = Enum.ApplyStrokeMode.Border,
		Color = if primary then c3(UITheme.AMBER_HI or UITheme.AMBER) else Color3.new(1, 1, 1),
		Thickness = math.max(1, px(1)),
	}, b, { Transparency = if primary then 0.0 else 0.16 })
	local rest = if primary then 0.0 else 0.16
	b.MouseEnter:Connect(function()
		self._host:_part(edge, "Transparency", if primary then 0.9 else 0.4)
	end)
	b.MouseLeave:Connect(function()
		self._host:_part(edge, "Transparency", rest)
	end)
	return b
end

-- ---------------------------------------------------------------------------------------------
-- Missions: the list (left) and the chosen mission's card (right)
-- ---------------------------------------------------------------------------------------------

function Campaign._widths(self): (number, number)
	local lw = math.clamp(math.floor(self._bw * 0.38), 210, 290)
	return lw, self._bw - lw - 14
end

function Campaign._build_main(self)
	local lw, dw = self:_widths()
	local f = self:_make("Frame", {
		Name = "Missions",
		BackgroundTransparency = 1,
		BorderSizePixel = 0,
		Size = UDim2.fromScale(1, 1),
		ZIndex = 40,
	}, self._body)
	self._view = f
	local sf = self:_make("ScrollingFrame", {
		Name = "List",
		BackgroundTransparency = 1,
		BorderSizePixel = 0,
		Size = UDim2.new(0, px(lw), 1, 0),
		ScrollBarThickness = px(4),
		ScrollBarImageColor3 = Color3.new(1, 1, 1),
		AutomaticCanvasSize = Enum.AutomaticSize.None,
		ScrollingDirection = Enum.ScrollingDirection.Y,
		ZIndex = 40,
	}, f, { ScrollBarImageTransparency = 0.35 })
	self._sf = sf
	self._detail = self:_make("Frame", {
		Name = "Mission",
		BackgroundTransparency = 1,
		BorderSizePixel = 0,
		Position = UDim2.fromOffset(px(lw + 14), 0),
		Size = UDim2.fromOffset(px(dw), px(self._bh)),
		ZIndex = 40,
	}, f)
	self:_build_rows()
	self:_build_detail()
end

function Campaign._build_rows(self)
	local sf = self._sf
	local compact = self.ctx.compact == true
	local progress = ProgressStore.campaign()
	local rh = if compact then 48 else 60
	local badge = if compact then 26 else 32
	local amber, white = c3(UITheme.AMBER), Color3.new(1, 1, 1)
	local text, text_2, text_3 = c3(UITheme.TEXT), c3(UITheme.TEXT_2), c3(UITheme.TEXT_3)
	table.clear(self._rows)
	local lw = self:_widths()
	-- the list in acts: a header before each act's first mission ("Act I  |  Blank page"), so every
	-- row has its own place: ys[i], render px
	local ys = {} :: { number }
	local total = 0
	local last_act = nil
	for i, level in Data.LEVELS do
		local act = if type(Data.act_of) == "function" then Data.act_of(level.id) else nil
		if type(act) == "table" and act ~= last_act then
			last_act = act
			if total > 0 then
				total += px(8)
			end
			total += self:_act_header(sf, act, total, lw)
		end
		ys[i] = total
		total += px(rh)
	end
	sf.CanvasSize = UDim2.fromOffset(0, total)
	for i, level in Data.LEVELS do
		local open = Data.unlocked(progress, level.id)
		local stars = math.clamp(math.floor(tonumber(progress[level.id]) or 0), 0, 3)
		local done = stars >= 1
		local h = rh - 6
		local b = self:_make("TextButton", {
			Name = level.id,
			Text = "",
			AutoButtonColor = false,
			BackgroundColor3 = white,
			BorderSizePixel = 0,
			Position = UDim2.fromOffset(0, ys[i]),
			Size = UDim2.new(1, -px(8), 0, px(h)),
			ZIndex = 41,
		}, sf, { BackgroundTransparency = 0.04 })
		corner(b, UITheme.R_MD)
		local stroke = self:_make("UIStroke", {
			ApplyStrokeMode = Enum.ApplyStrokeMode.Border,
			Color = white,
			Thickness = 1,
		}, b, { Transparency = 0.06 })
		-- the chosen one's accent bar down its left edge
		local bar = self:_make("Frame", {
			Name = "Bar",
			BackgroundColor3 = amber,
			BorderSizePixel = 0,
			AnchorPoint = Vector2.new(0, 0.5),
			Position = UDim2.new(0, 0, 0.5, 0),
			Size = UDim2.new(0, math.max(2, px(3)), 1, -px(16)),
			ZIndex = 42,
		}, b, { BackgroundTransparency = 0.0 })
		corner(bar, 2)
		-- the badge: the mission's number (filled once won, ringed while it is the one to play) or a lock
		local dot = self:_make("Frame", {
			Name = "Badge",
			BackgroundColor3 = if done then amber else white,
			BorderSizePixel = 0,
			AnchorPoint = Vector2.new(0, 0.5),
			Position = UDim2.new(0, px(12), 0.5, 0),
			Size = UDim2.fromOffset(px(badge), px(badge)),
			ZIndex = 42,
		}, b, { BackgroundTransparency = if done then 1.0 elseif open then 0.08 else 0.05 })
		corner(dot, UITheme.R_SM)
		if open and not done then
			self:_make("UIStroke", {
				ApplyStrokeMode = Enum.ApplyStrokeMode.Border,
				Color = amber,
				Thickness = math.max(1, px(1.5)),
			}, dot, { Transparency = 1.0 })
		end
		if open then
			self:_make("TextLabel", {
				BackgroundTransparency = 1,
				FontFace = font(Enum.FontWeight.Bold),
				TextSize = tsz(if compact then 14 else 15, Enum.FontWeight.Bold),
				TextColor3 = if done then c3(UITheme.INK) else text,
				Text = tostring(i),
				Size = UDim2.fromScale(1, 1),
				ZIndex = 43,
			}, dot, { TextTransparency = 1.0 })
		else
			self:_make("ImageLabel", {
				BackgroundTransparency = 1,
				Image = UITheme.icon("lock") or "",
				ImageColor3 = text_3,
				AnchorPoint = Vector2.new(0.5, 0.5),
				Position = UDim2.fromScale(0.5, 0.5),
				Size = UDim2.fromOffset(px(badge * 0.5), px(badge * 0.5)),
				ZIndex = 43,
			}, dot, { ImageTransparency = 0.9 })
		end
		-- title, and where and when (a closed one: what opens it)
		local tx = 12 + badge + 10
		local right = if open then 3 * 13 + 4 + 12 else 10
		self:_text(
			b,
			level.title,
			if compact then 14 else 16,
			Enum.FontWeight.Bold,
			if open then text else text_3,
			UDim2.new(0, px(tx), 0.5, -px(if compact then 17 else 19)),
			UDim2.new(1, -px(tx + right), 0, px(if compact then 18 else 19))
		)
		self:_text(
			b,
			if open then level.place_line else string.format("Win mission %d to unlock", i - 1),
			if compact then 11 else 13,
			Enum.FontWeight.Medium,
			if open then text_2 else text_3,
			UDim2.new(0, px(tx), 0.5, px(1)),
			UDim2.new(1, -px(tx + right), 0, px(if compact then 15 else 16))
		)
		if open then
			self:_star_row(b, stars, 13, UDim2.new(1, -px(10), 0.5, 0))
		end
		b.MouseEnter:Connect(function()
			if self.selected ~= level.id then
				self._host:_part(b, "BackgroundTransparency", 0.08)
			end
		end)
		b.MouseLeave:Connect(function()
			if self.selected ~= level.id then
				self._host:_part(b, "BackgroundTransparency", 0.04)
			end
		end)
		b.Activated:Connect(function()
			self:_select(level.id, true)
		end)
		self._rows[level.id] = { button = b, stroke = stroke, bar = bar }
	end
	self:_mark_rows()
	-- the chosen mission in view (the window opens on the next one to play)
	local i = Data.index(self.selected)
	local view_h = px(self._bh)
	local y = (ys[i] or 0) - (view_h - px(rh)) * 0.5
	sf.CanvasPosition = Vector2.new(0, math.clamp(y, 0, math.max(0, total - view_h)))
end

--- An act's header in the list, at `y_px` (render px): "Act I  |  Blank page" over a hairline.
--- Returns the header's height, render px.
function Campaign._act_header(self, sf: Instance, act: any, y_px: number, lw: number): number
	local title = string.format("Act %s  |  %s", StoryCast.roman(act.number), UITheme.sentence(tostring(act.title or "")))
	local compact = self.ctx.compact == true
	self:_text(
		sf,
		title,
		if compact then 11 else 12,
		Enum.FontWeight.Bold,
		c3(UITheme.AMBER),
		UDim2.fromOffset(px(2), y_px + px(2)),
		UDim2.fromOffset(px(lw - 12), px(16))
	)
	return px(if compact then 24 else 26)
end

--- The chosen row's highlight: brighter, an accent edge and its bar.
function Campaign._mark_rows(self)
	local amber, white = c3(UITheme.AMBER), Color3.new(1, 1, 1)
	for id, row in self._rows do
		local sel = id == self.selected
		row.stroke.Color = if sel then amber else white
		self._host:_part(row.button, "BackgroundTransparency", if sel then 0.11 else 0.04)
		self._host:_part(row.stroke, "Transparency", if sel then 0.75 else 0.06)
		self._host:_part(row.bar, "BackgroundTransparency", if sel then 1.0 else 0.0)
	end
end

function Campaign._select(self, id: string, by_hand: boolean?)
	if Data.get(id) == nil then
		return
	end
	if by_hand then
		self.ctx:sfx("click")
	end
	self.selected = id
	self:_mark_rows()
	self:_clear_detail()
	self:_build_detail()
end

function Campaign._clear_detail(self)
	local d = self._detail
	if d == nil then
		return
	end
	for _, ch in d:GetChildren() do
		self:_clear(ch)
	end
end

--- A small tag ("Standard", "Goal 30%") in the row `row` (a horizontal list): its colour's tint, its
--- colour's text.
function Campaign._chip(self, row: Instance, text: string, color: Color3, order: number)
	local chip = self:_make("TextLabel", {
		BackgroundColor3 = color,
		BorderSizePixel = 0,
		FontFace = font(Enum.FontWeight.Bold),
		TextSize = tsz(if self.ctx.compact then 11 else 12, Enum.FontWeight.Bold),
		TextColor3 = color,
		Text = text,
		AutomaticSize = Enum.AutomaticSize.X,
		Size = UDim2.new(0, 0, 1, 0),
		LayoutOrder = order,
		ZIndex = 43,
	}, row, { BackgroundTransparency = 0.15, TextTransparency = 1.0 })
	corner(chip, UITheme.R_SM)
	UICtx.make("UIPadding", { PaddingLeft = UDim.new(0, px(9)), PaddingRight = UDim.new(0, px(9)) }, chip)
end

local function minutes_text(m: number): string
	return if m == math.floor(m) then string.format("%d min", m) else string.format("%.1f min", m)
end

--- The chosen mission's card: the map banner, the tags, why and the goal, the boss, the foot.
function Campaign._build_detail(self)
	local d = self._detail
	local level = Data.get(self.selected)
	if d == nil or level == nil then
		return
	end
	local compact = self.ctx.compact == true
	local _, dw = self:_widths()
	local bh = self._bh
	local progress = ProgressStore.campaign()
	local open = Data.unlocked(progress, level.id)
	local stars = math.clamp(math.floor(tonumber(progress[level.id]) or 0), 0, 3)
	local white = Color3.new(1, 1, 1)
	local amber = c3(UITheme.AMBER)
	local P = if compact then 8 else 12
	local card = self:_make("Frame", {
		Name = "Card",
		BackgroundColor3 = white,
		BorderSizePixel = 0,
		Size = UDim2.fromScale(1, 1),
		ZIndex = 41,
	}, d, { BackgroundTransparency = 0.035 })
	corner(card, UITheme.R_LG)
	self:_make("UIStroke", {
		ApplyStrokeMode = Enum.ApplyStrokeMode.Border,
		Color = white,
		Thickness = 1,
	}, card, { Transparency = 0.08 })
	-- the banner: the map's picture, darker towards its foot, the mission's name on it
	local bn_h = if compact then math.clamp(math.floor(bh * 0.32), 66, 88) else math.clamp(math.floor(bh * 0.34), 100, 140)
	local bn_w = dw - P * 2
	local entry = UIMaps.get(level.map_id)
	local banner = self:_make("ImageLabel", {
		Name = "Map",
		BackgroundColor3 = c3(UITheme.RAISED),
		BorderSizePixel = 0,
		Image = if entry ~= nil and type(entry.thumb) == "string" then entry.thumb else "",
		ScaleType = Enum.ScaleType.Crop,
		Position = UDim2.fromOffset(px(P), px(P)),
		Size = UDim2.fromOffset(px(bn_w), px(bn_h)),
		ZIndex = 42,
	}, card, { BackgroundTransparency = 1.0, ImageTransparency = if open then 1.0 else 0.4 })
	corner(banner, UITheme.R_MD)
	local shade = self:_make("Frame", {
		Name = "Shade",
		BackgroundColor3 = Color3.new(0, 0.01, 0.03),
		BorderSizePixel = 0,
		Size = UDim2.fromScale(1, 1),
		ZIndex = 43,
	}, banner, { BackgroundTransparency = 1.0 })
	corner(shade, UITheme.R_MD)
	pcall(function()
		UICtx.make("UIGradient", {
			Rotation = 90,
			Transparency = NumberSequence.new({
				NumberSequenceKeypoint.new(0, 0.95),
				NumberSequenceKeypoint.new(0.35, 0.75),
				NumberSequenceKeypoint.new(1, 0.08),
			}),
		}, shade)
	end)
	local pad = if compact then 8 else 12
	local title_size = if compact then 18 else 28
	local place_size = if compact then 11 else 14
	local y_place = bn_h - pad - (place_size + 3)
	local y_title = y_place - (title_size + 3)
	local y_kick = y_title - 15
	local act = if type(Data.act_of) == "function" then Data.act_of(level.id) else nil
	if y_kick >= pad - 4 then
		local kicker = string.format("Mission %d", level.number)
		if type(act) == "table" then
			kicker ..= "  |  Act " .. StoryCast.roman(act.number)
		end
		local k = self:_text(
			banner,
			kicker,
			11,
			Enum.FontWeight.Bold,
			c3(UITheme.AMBER_HI or UITheme.AMBER),
			UDim2.fromOffset(px(pad), px(y_kick)),
			UDim2.new(1, -px(pad * 2 + 80), 0, px(14))
		)
		k.ZIndex = 44
	end
	local t = self:_text(
		banner,
		level.title,
		title_size,
		Enum.FontWeight.Bold,
		white,
		UDim2.fromOffset(px(pad), px(y_title)),
		UDim2.new(1, -px(pad * 2), 0, px(title_size + 3))
	)
	t.ZIndex = 44
	local pl = self:_text(
		banner,
		level.place_line,
		place_size,
		Enum.FontWeight.SemiBold,
		Color3.fromRGB(214, 222, 240),
		UDim2.fromOffset(px(pad), px(y_place)),
		UDim2.new(1, -px(pad * 2), 0, px(place_size + 3))
	)
	pl.ZIndex = 44
	-- top right of the banner: the stars won, or the lock
	local chip_w = if open then 3 * 14 + 4 + 16 else 78
	local chip = self:_make("Frame", {
		Name = "Badge",
		BackgroundColor3 = Color3.new(0, 0.01, 0.03),
		BorderSizePixel = 0,
		AnchorPoint = Vector2.new(1, 0),
		Position = UDim2.new(1, -px(8), 0, px(8)),
		Size = UDim2.fromOffset(px(chip_w), px(24)),
		ZIndex = 44,
	}, banner, { BackgroundTransparency = 0.6 })
	corner(chip, UITheme.R_SM)
	if open then
		self:_star_row(chip, stars, 14, UDim2.new(1, -px(8), 0.5, 0)).ZIndex = 45
	else
		self:_make("ImageLabel", {
			BackgroundTransparency = 1,
			Image = UITheme.icon("lock") or "",
			ImageColor3 = white,
			AnchorPoint = Vector2.new(0, 0.5),
			Position = UDim2.new(0, px(8), 0.5, 0),
			Size = UDim2.fromOffset(px(13), px(13)),
			ZIndex = 45,
		}, chip, { ImageTransparency = 0.9 })
		local lk = self:_text(
			chip,
			"Locked",
			11,
			Enum.FontWeight.Bold,
			white,
			UDim2.fromOffset(px(26), 0),
			UDim2.new(1, -px(30), 1, 0)
		)
		lk.ZIndex = 45
	end
	-- the foot: the times for stars, the scenes again, PLAY
	local button_h = if compact then 42 else 50
	local foot_y = bh - P - button_h
	local button_w = math.min(if compact then 150 else 196, math.floor(dw * 0.42))
	local play = self:_big_button(card, if open then "Play" else "Locked", open, button_h)
	play.AnchorPoint = Vector2.new(1, 0)
	play.Position = UDim2.new(1, -px(P), 0, px(foot_y))
	play.Size = UDim2.fromOffset(px(button_w), px(button_h))
	if open then
		play.TextSize = tsz(if compact then 20 else 22, Enum.FontWeight.Bold)
		play.Activated:Connect(function()
			self:_on_play()
		end)
	else
		play.TextColor3 = c3(UITheme.TEXT_3)
	end
	local story_w = 0
	if open and self:_can_watch(level, stars >= 1) then
		local sw = if compact then 64 else 78
		local sb = self:_big_button(card, "Story", false, button_h)
		sb.AnchorPoint = Vector2.new(1, 0)
		sb.Position = UDim2.new(1, -px(P + button_w + 8), 0, px(foot_y))
		sb.Size = UDim2.fromOffset(px(sw), px(button_h))
		sb.TextSize = tsz(14, Enum.FontWeight.Bold)
		sb.Activated:Connect(function()
			self.ctx:sfx("click")
			self:_watch_mission(level)
		end)
		story_w = sw + 8
	end
	if open then
		local par = level.par_minutes
		local fw = UDim2.fromOffset(px(math.max(40, dw - P * 2 - button_w - story_w - 10)), px(16))
		-- (round 5) the first win's reward (a unit or Stars: Data/CampaignOps), and how stars come
		local reward = if Ops ~= nil then Ops.reward(level.id) else nil
		local unit = if Ops ~= nil then Ops.unit_of(level.id) else nil
		local line1 = "3 stars: win in " .. minutes_text(par.three)
		local line2 = "2 stars: win in " .. minutes_text(par.two)
		if reward ~= nil then
			local what = if unit ~= nil then tostring(unit.title) .. " unit" else string.format("+%d Stars", reward.stars)
			line1 = if stars >= 1 then "Reward earned: " .. what else "First win: " .. what
			line2 = "Stars: 1 a win, +1 a bonus objective"
		end
		self:_text(
			card,
			line1,
			if compact then 12 else 13,
			Enum.FontWeight.SemiBold,
			c3(UITheme.GOLD),
			UDim2.fromOffset(px(P + 2), px(foot_y + button_h * 0.5 - 18)),
			fw
		)
		self:_text(
			card,
			line2,
			if compact then 12 else 13,
			Enum.FontWeight.Medium,
			c3(UITheme.TEXT_2),
			UDim2.fromOffset(px(P + 2), px(foot_y + button_h * 0.5 + 1)),
			fw
		)
	end
	-- between the banner and the foot: the boss on the right, the tags, why and the goal on the left
	local top = P + bn_h + 10
	local mid_h = foot_y - 10 - top
	local boss_w = self:_build_boss(card, level, open, P, top, dw, mid_h)
	local tag_h = if compact then 20 else 24
	local lx = P + 2
	local lw = dw - P * 2 - 4 - (if boss_w > 0 then boss_w + 12 else 0)
	local tags = self:_make("Frame", {
		Name = "Tags",
		BackgroundTransparency = 1,
		Position = UDim2.fromOffset(px(lx), px(top)),
		Size = UDim2.fromOffset(px(lw), px(tag_h)),
		ZIndex = 42,
	}, card)
	UICtx.make("UIListLayout", {
		FillDirection = Enum.FillDirection.Horizontal,
		SortOrder = Enum.SortOrder.LayoutOrder,
		Padding = UDim.new(0, px(6)),
	}, tags)
	local diff_col = if level.difficulty >= 2
		then c3(UITheme.RED)
		elseif level.difficulty == 1 then c3(UITheme.ORANGE)
		else c3(UITheme.GREEN)
	self:_chip(tags, Campaign.DIFFS[level.difficulty] or "Standard", diff_col, 1)
	self:_chip(tags, string.format("Goal %d%%", math.floor(level.goal * 100 + 0.5)), amber, 2)
	if level.race then
		-- the race is against this mission's boss
		local rival = StoryCast.boss(level)
		self:_chip(tags, "Race vs " .. (if rival ~= nil then rival.short else "Vex"), c3(UITheme.RED), 3)
	elseif level.tutorial then
		self:_chip(tags, "Training", c3(UITheme.CYAN), 3)
	end
	local y = top + tag_h + (if compact then 10 else 14)
	local bottom = foot_y - 10
	local why_size = if compact then 13 else 16
	local cap_h = if compact then 14 else 15
	local line_rows = function(size: number): number
		local _, lh = raw_wrap("Ag", size, Enum.FontWeight.Medium, 100)
		return math.floor((bottom - y - cap_h - 3) / math.max(lh, 1))
	end
	if not open then
		local before = Data.LEVELS[level.number - 1]
		y += self:_caption(card, "Top secret", c3(UITheme.TEXT_3), lx, y, lw) + 3
		self:_para(
			card,
			string.format("Win mission %d, %s, to unlock it.", level.number - 1, if before then before.title else ""),
			why_size,
			Enum.FontWeight.Medium,
			c3(UITheme.TEXT_2),
			lx,
			y,
			lw,
			line_rows(why_size)
		)
		return
	end
	local why = if type(level.why) == "string" and level.why ~= "" then level.why else tostring(level.goal_line or "")
	local rows = line_rows(why_size)
	if rows >= 1 then
		y += self:_caption(card, "Why we fight", amber, lx, y, lw) + 3
		y += self:_para(card, why, why_size, Enum.FontWeight.Medium, c3(UITheme.TEXT), lx, y, lw, rows) + (if compact then 8 else 12)
	end
	-- the goal, where there is room for its heading and a line
	local goal = tostring(level.goal_line or "")
	local goal_size = if compact then 12 else 15
	local g_rows = line_rows(goal_size)
	if goal ~= "" and g_rows >= 1 then
		y += self:_caption(card, "Your goal", c3(UITheme.CYAN), lx, y, lw) + 3
		y += self:_para(card, goal, goal_size, Enum.FontWeight.SemiBold, c3(UITheme.TEXT_2), lx, y, lw, g_rows)
			+ (if compact then 8 else 12)
	end
	-- (round 5) the mission's objectives (Data/CampaignOps): the main one, then the bonus ones (a star
	-- each), as many lines as there is room for
	local obj_list = if Ops ~= nil then Ops.list(level.id) else {}
	if #obj_list > 0 and line_rows(goal_size) >= 2 then
		y += self:_caption(card, "Objectives", amber, lx, y, lw) + 3
		for _, e in obj_list do
			if line_rows(goal_size) < 1 then
				break
			end
			local text = Ops.text(e.obj)
			local main = e.slot == 0
			y += self:_para(
				card,
				if main then text else "Bonus star: " .. text,
				goal_size,
				if main then Enum.FontWeight.SemiBold else Enum.FontWeight.Medium,
				c3(if main then UITheme.TEXT else UITheme.TEXT_2),
				lx,
				y,
				lw,
				1
			) + 2
		end
		y += if compact then 6 else 10
	end
	-- the guide's tip from the briefing (its last line: what to do), where a whole one fits
	local brief = if type(level.briefing) == "table" and type(level.briefing.lines) == "table" then level.briefing.lines else {}
	local tip = brief[#brief]
	if not compact and type(tip) == "string" and tip ~= "" then
		local t_size = 14
		local t_rows = raw_wrap(tip, t_size, Enum.FontWeight.Medium, lw)
		if line_rows(t_size) >= t_rows then
			y += self:_caption(card, Data.MENTOR .. " on the radio", c3(UITheme.TEXT_3), lx, y, lw) + 3
			local q = self:_text(
				card,
				tip,
				t_size,
				Enum.FontWeight.Medium,
				c3(UITheme.TEXT_3),
				UDim2.fromOffset(px(lx), px(y)),
				UDim2.fromOffset(px(lw), px(self:_para_h(tip, t_size, lw)))
			)
			q.TextWrapped = true
			q.TextYAlignment = Enum.TextYAlignment.Top
			q.FontFace = Font.new(q.FontFace.Family, q.FontFace.Weight, Enum.FontStyle.Italic)
		end
	end
end

--- The height (logical px) of a wrapped raw label of this window's `size`, `w` wide.
function Campaign._para_h(_self, text: string, size: number, w: number): number
	local rows, lh = raw_wrap(text, size, Enum.FontWeight.Medium, w)
	return math.ceil(rows * lh + 2)
end

--- (this fork: story) One "campaign" analytics event (server/Analytics.CAMPAIGN: opened, mission_start),
--- sent once when it happens; `id` is the mission id.
function Campaign._report(self, action: string, id: string?)
	local ctx = self.ctx
	W.guard("Campaign report", function()
		ctx:session_call("report", { "campaign", action, id })
	end)
end

function Campaign._on_play(self)
	local level = Data.get(self.selected)
	if level == nil or not Data.unlocked(ProgressStore.campaign(), level.id) then
		self.ctx:sfx("deny")
		return
	end
	self.ctx:sfx("confirm")
	self:_report("mission_start", level.id)
	-- (closed first, and told why: whoever listens must not take this for "the player backed out")
	self._for_play = true
	self:close()
	self._for_play = false
	-- a mission not won yet: its intro plays first (once a session), and the match starts when it
	-- ends or is skipped. `play` fires either way, exactly once.
	local story = self.ctx.story
	local intro = if type(level.scenes) == "table" then level.scenes.intro else nil
	local won = (tonumber(ProgressStore.campaign()[level.id]) or 0) > 0
	if story ~= nil and type(intro) == "table" and not won and not self._intros[level.id] then
		self._intros[level.id] = true
		story:play(intro, function()
			self.play:Fire(level.id)
		end)
		return
	end
	self.play:Fire(level.id)
end

-- ---------------------------------------------------------------------------------------------
-- Scenes from the window, the boss, the Characters and Story pages
-- ---------------------------------------------------------------------------------------------

--- Plays `scene` over the window: the window steps aside while it plays and is back when it ends.
--- False when there is nothing to play it with (no scene player, no scene).
function Campaign._watch(self, scene: any): boolean
	local story = self.ctx.story
	if story == nil or type(scene) ~= "table" or type(scene.steps) ~= "table" or #scene.steps == 0 then
		return false
	end
	return self:_aside(function(back)
		return story:play(scene, back)
	end)
end

--- The window steps aside while `start(back)` plays something on the story stage (`back` runs when
--- it ends: the window comes back, its endings counted again). False when nothing played (the window
--- stays).
function Campaign._aside(self, start: (back: () -> ()) -> boolean): boolean
	local function back()
		if not self._behind then
			return
		end
		self._behind = false
		if self.is_open then
			self:set_visible(true)
			self._panel:set_modulate_a(1.0)
			if self._show == "story" then
				self:_rebuild()
			else
				self:_page_labels()
			end
			UICtx.pop_in(self._panel, 0.0, 0.94, 0.3)
		end
	end
	self._behind = true
	self:set_visible(false)
	-- (nothing played: `back` has already put the window back)
	return start(back) == true
end

--- Ending `id` again on the story stage (a seen one, from the Story page).
function Campaign._watch_ending(self, id: string): boolean
	local story = self.ctx.story
	if story == nil or type(story.play_ending) ~= "function" then
		return false
	end
	return self:_aside(function(back)
		return story:play_ending(id, back)
	end)
end

--- Has mission `level` scenes to show again? One that is won (intro and outro), or one whose intro
--- played this session.
function Campaign._can_watch(self, level: any, won: boolean): boolean
	if self.ctx.story == nil or type(level.scenes) ~= "table" or type(level.scenes.intro) ~= "table" then
		return false
	end
	return won or self._intros[level.id] == true
end

--- The chosen mission's scenes again, as one scene (one Skip ends it): the intro; for a mission that
--- is won a card and the outro, and after the last mission the epilogue.
function Campaign._watch_mission(self, level: any)
	local scenes = level.scenes
	if type(scenes) ~= "table" then
		return
	end
	local steps = {}
	local function add(scene: any): boolean
		if type(scene) ~= "table" or type(scene.steps) ~= "table" then
			return false
		end
		for _, step in ipairs(scene.steps) do
			table.insert(steps, step)
		end
		return true
	end
	add(scenes.intro)
	local won = (tonumber(ProgressStore.campaign()[level.id]) or 0) > 0
	if won and type(scenes.outro) == "table" then
		table.insert(steps, { card = { title = "Mission won", text = level.title } })
		add(scenes.outro)
		if Data.next(level.id) == nil then
			add(Data.EPILOGUE)
		end
	end
	local place = if type(scenes.intro) == "table" then scenes.intro.place else nil
	self:_watch({ id = level.id .. ".story", place = place or level.place_line, steps = steps })
end

--- The chosen mission's boss on the card's right (from `y`, `h` tall, logical px; the card is `dw`
--- wide, `P` its padding): "Opponent", the portrait, the name and the role, on the character's colour. A
--- mission without rivals shows the guide instead; a locked mission's boss the player has not met yet
--- is a dark "?". The portrait is a kit node over the body (`_over`); the rest are the card's own
--- instances. Returns the width it takes (0: no room for it, or data without a cast).
function Campaign._build_boss(self, card: Instance, level: any, open: boolean, P: number, y: number, dw: number, h: number): number
	local face, plate = self._boss_face, self._boss_plate
	face:set_visible(false)
	plate:set_visible(false)
	local compact = self.ctx.compact == true
	local rivals = if type(level.opts) == "table" then level.opts.rivals else nil
	local has_rivals = type(rivals) == "table" and #rivals > 0
	local who = if has_rivals then StoryCast.boss(level) else nil
	-- ("Opponent": who the player races in this match, a fact of the mission, never "Boss" / "Bad guy")
	local caption = "Opponent"
	if who == nil and not has_rivals and StoryCast.boss({ boss = "atlas" }) ~= nil then
		who = StoryCast.info("atlas")
		caption = "Guide"
	end
	if who == nil or h < 80 then
		return 0
	end
	local met = caption == "Guide" or open
	if not met and type(Data.met) == "function" then
		met = Data.met(ProgressStore.campaign())[who.id] == true
	end
	local size = math.clamp(math.floor(h - 46), 36, if compact then Campaign.BOSS_FACE_COMPACT else Campaign.BOSS_FACE)
	local w = math.max(size + 24, if compact then 96 else 132)
	local x = dw - P - w
	local col = if met then who.color else UITheme.rgba(0.38, 0.43, 0.55, 1.0)
	local box = self:_make("Frame", {
		Name = "Boss",
		BackgroundColor3 = c3(col),
		BorderSizePixel = 0,
		Position = UDim2.fromOffset(px(x), px(y)),
		Size = UDim2.fromOffset(px(w), px(h)),
		ZIndex = 42,
	}, card, { BackgroundTransparency = 0.13 })
	corner(box, UITheme.R_MD)
	self:_make("UIStroke", {
		ApplyStrokeMode = Enum.ApplyStrokeMode.Border,
		Color = c3(col),
		Thickness = 1,
	}, box, { Transparency = 0.45 })
	-- caption, portrait, name and (where there is room) the role: one block, in the box's middle
	local show_role = met and who.role ~= "" and h >= size + 46 + 30
	local block = 14 + 4 + size + 6 + 16 + (if show_role then 30 else 0)
	local top = math.max(6, math.floor((h - block) * 0.5))
	local cap = self:_text(
		box,
		caption,
		11,
		Enum.FontWeight.ExtraBold,
		if met then c3(who.text) else c3(UITheme.TEXT_3),
		UDim2.fromOffset(0, px(top)),
		UDim2.new(1, 0, 0, px(14))
	)
	cap.TextXAlignment = Enum.TextXAlignment.Center
	local name = self:_text(
		box,
		if not met then "???" elseif compact then who.short else who.name,
		if compact then 12 else 14,
		Enum.FontWeight.Bold,
		Color3.new(1, 1, 1),
		UDim2.fromOffset(px(4), px(top + 18 + size + 6)),
		UDim2.new(1, -px(8), 0, px(16))
	)
	name.TextXAlignment = Enum.TextXAlignment.Center
	if show_role then
		local role = self:_text(
			box,
			who.role,
			if compact then 11 else 12,
			Enum.FontWeight.Medium,
			c3(UITheme.TEXT_2),
			UDim2.fromOffset(px(6), px(top + 18 + size + 24)),
			UDim2.new(1, -px(12), 0, px(28))
		)
		role.TextXAlignment = Enum.TextXAlignment.Center
		role.TextYAlignment = Enum.TextYAlignment.Top
		role.TextWrapped = true
	end
	-- the portrait: a kit node at the box's place (the card starts `lw + 14` into the body)
	local p = if met then face else plate
	StoryCast.call(p, "set_size", size)
	if met then
		StoryCast.call(p, "set_character", who.id)
		StoryCast.call(p, "set_mood", nil)
	end
	local lw = self:_widths()
	local fx = lw + 14 + x + math.floor((w - size) * 0.5)
	local fy = y + top + 18
	p:set_offsets(fx, fy, fx + size, fy + size)
	p:set_visible(true)
	return w
end

--- The cast's page in the body's place (`on`), or the missions again. (The dev command
--- `win campaign cast`.)
function Campaign.show_cast(self, on: boolean?)
	self:show_page(if on ~= false then "cast" else "missions")
end

--- A page in the body's place: "cast", "story", or "missions" (anything else; the old names
--- "endings" and "villains" reach Story and Characters). (The head's tabs; the dev commands
--- `win campaign cast|endings`.)
function Campaign.show_page(self, name: string?)
	if not self.is_open then
		return
	end
	local page = if type(name) == "string" then (Campaign.PAGE_ALIAS[name] or name) else "missions"
	if not Campaign.PAGES[page] or not self:_has_page(page) then
		page = "missions"
	end
	self._show = page
	if page ~= "missions" then
		self._page = 0
	end
	self:_rebuild()
end

--- Whether the data has what page `page` lists.
function Campaign._has_page(_self, page: string): boolean
	if page == "cast" then
		return type(Data.CAST_ORDER) == "table" and #Data.CAST_ORDER > 0
	elseif page == "story" then
		return type(Data.PROLOGUE) == "table" or #StoryStage.endings(Data) > 0
	end
	return true
end

--- The tabs: their words (a phone's head is narrow: "Cast" for "Characters"), the page on screen
--- chosen, hidden while an old story page shows.
function Campaign._page_labels(self)
	local compact = self.ctx.compact == true
	local words = { missions = "Missions", cast = if compact then "Cast" else "Characters", story = "Story" }
	local on = self._page == 0
	if self._tab_row.visible ~= on then
		self._tab_row:set_visible(on)
	end
	local current = if Campaign.PAGES[self._show] then self._show else "missions"
	for page, b in self._tabs do
		b:set_text(words[page])
		local want = page == "missions" or self:_has_page(page)
		if b.visible ~= want then
			b:set_visible(want)
		end
		b:set_pressed_no_signal(page == current)
	end
	self:_fit_head()
end

--- A page of kit cards in the scrolling box: its heading, a line under it, `lead` (nodes across the
--- whole width) when there are some, then `cards` (nodes), two a row when `cols` is 2, then `footer`
--- (across the whole width) when there is one.
function Campaign._list_page(self, heading: string, line: string, cards: { any }, cols: number, card_w: number, footer: any?, lead: { any }?)
	local T = UITheme
	local box = self._cast_box
	if self._cast_list ~= nil then
		self._cast_list:queue_free()
		self._cast_list = nil
	end
	local gap = 8
	local gutter_w = 10
	local inner = T.hbox(0)
	-- (a hair of room on the left: the scroll box clips a heading's first glyph at x 0)
	local lead_in = W.Control.new()
	lead_in:set_mouse_filter(W.MOUSE_IGNORE)
	lead_in:set_min_size(Vector2.new(2, 0))
	inner:add_child(lead_in)
	local list = T.vbox(gap)
	list.size_flags_horizontal = W.EXPAND_FILL
	inner:add_child(list)
	-- (room for the scroll bar on the right)
	local gutter = W.Control.new()
	gutter:set_mouse_filter(W.MOUSE_IGNORE)
	gutter:set_min_size(Vector2.new(gutter_w, 0))
	inner:add_child(gutter)
	local head = T.vbox(2)
	head:add_child(T.caption(heading, 13, T.AMBER))
	if line ~= "" then
		local l = T.label(line, 13, 600, T.TEXT_2)
		l:set_font_size(math.max(13, T.min_font_size or 0))
		l:set_autowrap(true)
		l:set_min_size(Vector2.new(self._bw - gutter_w, 0))
		head:add_child(l)
	end
	list:add_child(head)
	for _, n in lead or {} do
		list:add_child(n)
	end
	local row = nil
	for k, card in ipairs(cards) do
		if row == nil then
			row = T.hbox(gap)
			list:add_child(row)
		end
		card.size_flags_horizontal = W.EXPAND_FILL
		card.size_flags_vertical = W.FILL
		row:add_child(card)
		if k % cols == 0 then
			row = nil
		end
	end
	if row ~= nil and cols > 1 then
		-- (an odd one out keeps its own half of the row)
		local pad = W.Control.new()
		pad:set_mouse_filter(W.MOUSE_IGNORE)
		pad.size_flags_horizontal = W.EXPAND_FILL
		pad:set_min_size(Vector2.new(card_w, 0))
		row:add_child(pad)
	end
	if footer ~= nil then
		list:add_child(footer)
	end
	box:add_child(inner)
	self._cast_list = inner;
	(box.gui :: ScrollingFrame).CanvasPosition = Vector2.zero
end

--- A card of the Story page with a button on its right: a caption, a title, a line, and `button`
--- (words, variation, on press) when there is one. `col` is its accent (nil: none).
function Campaign._story_card(self, w: number, caption: string, title: string, line: string, col: any, button: any?): any
	local T = UITheme
	local compact = self.ctx.compact == true
	local card = GlassPanel.new(14.0, 10.0, T.R_MD, true, 0)
	card:set_mouse_filter(W.MOUSE_PASS)
	card:set_tint(T.c(T.WINDOW, 0.98))
	card:set_border(if col ~= nil then T.c(col, 0.55) else T.c(T.TEXT, 0.1))
	card:set_accent(if col ~= nil then col else T.CLEAR, 5.0)
	local h = T.hbox(12)
	card:add_child(h)
	local v = T.vbox(3)
	v.size_flags_horizontal = W.EXPAND_FILL
	v.size_flags_vertical = W.SHRINK_CENTER
	h:add_child(v)
	local bw = if button ~= nil then 118 else 0
	local tw = math.max(120.0, w - 28.0 - (if bw > 0 then bw + 12 else 0))
	v:add_child(T.caption(caption, 11, if col ~= nil then col else T.TEXT_3))
	local t = T.label(title, if compact then 17 else 19, 800, if col ~= nil then T.TEXT else T.TEXT_3)
	T.fix_width(t, tw, W.ALIGN_LEFT, false)
	v:add_child(t)
	local l = T.label(line, 13, 600, if col ~= nil then T.TEXT_2 else T.TEXT_3)
	l:set_font_size(math.max(13, T.min_font_size or 0))
	l:set_autowrap(true)
	l:set_min_size(Vector2.new(tw, 0))
	v:add_child(l)
	if button ~= nil then
		local b = T.button(button.text, button.style or "GlassButton", "play", 38.0)
		b:set_font_size(13)
		b:set_min_size(Vector2.new(bw, 38))
		b.size_flags_vertical = W.SHRINK_CENTER
		b.pressed:Connect(function()
			self.ctx:sfx("click")
			button.fn()
		end)
		h:add_child(b)
	end
	return card
end

--- One act's row on the Story page: "Act II", its title and line, how many of its missions are won.
--- An act not reached yet is dim and says which mission opens it.
function Campaign._act_card(self, act: any, w: number): any
	local T = UITheme
	local progress = ProgressStore.campaign()
	local ids = if type(act.levels) == "table" then act.levels else {}
	local won = 0
	for _, id in ids do
		if (tonumber(progress[id]) or 0) > 0 then
			won += 1
		end
	end
	local first = ids[1]
	local reached = first ~= nil and Data.unlocked(progress, first)
	local line = tostring(act.line or "")
	local status = if not reached
		then string.format("Opens after mission %d.", math.max(1, Data.index(first) - 1))
		elseif won >= #ids then "Every mission won."
		else string.format("%d of %d missions won.", won, #ids)
	return self:_story_card(
		w,
		"Act " .. StoryCast.roman(act.number),
		T.sentence(tostring(act.title or "")),
		if line ~= "" then line .. " " .. status else status,
		if reached then T.CYAN else nil,
		nil
	)
end

--- "Story": the prologue again, the three acts, the endings (Watch once seen; how to reach one not
--- seen), and the epilogue again once mission 10 is won.
function Campaign._build_story(self)
	local T = UITheme
	local list = StoryStage.endings(Data)
	local seen = StoryStage.seen(self.ctx:setting(StoryStage.ENDINGS_KEY, nil))
	local last = Data.LEVELS[#Data.LEVELS]
	local reached = last ~= nil and (tonumber(ProgressStore.campaign()[last.id]) or 0) > 0
	local n = 0
	for _, e in list do
		if seen[e.id] then
			n += 1
		end
	end
	local full_w = self._bw - 10
	local cols = if self._bw >= Campaign.STORY_TWO_W then 2 else 1
	local gap = 8
	local card_w = math.floor((full_w - gap * (cols - 1)) / cols)
	-- the beginning: the prologue (or, without a scene player, the old pages)
	local lead = self:_story_card(
		full_w,
		"How it began",
		T.sentence(Data.TITLE),
		"2099. A white flash wipes every map on Earth. Whoever redraws the world, leads it.",
		T.AMBER,
		{
			text = "Watch",
			fn = function()
				if not self:_watch(Data.PROLOGUE) then
					self:_show_page(1)
				end
			end,
		}
	)
	local leads = { lead }
	for _, act in (if type(Data.ACTS) == "table" then Data.ACTS else {}) do
		table.insert(leads, self:_act_card(act, full_w))
	end
	local cards = {}
	for _, e in list do
		local ok = seen[e.id] == true
		local col = if e.id == "good" then T.GREEN elseif e.id == "bad" then T.RED else T.VIOLET
		local caption = if e.id == "good" then "The good ending" elseif e.id == "bad" then "The bad ending" else "An ending"
		local line = if ok
			then e.line
			elseif reached or n > 0 then "Play the epilogue again and choose the other way."
			else "Win all ten missions. At the very end, you choose."
		table.insert(
			cards,
			self:_story_card(card_w, caption, if ok then e.title else "Not seen yet", line, if ok then col else nil, if ok
				then {
					text = "Watch",
					fn = function()
						self:_watch_ending(e.id)
					end,
				}
				else nil)
		)
	end
	-- the epilogue again: it ends on the choice
	local again = nil
	if (reached or n > 0) and type(Data.EPILOGUE) == "table" and self.ctx.story ~= nil then
		again = self:_story_card(full_w, "The big choice", "Epilogue", "Back to the end of the story: play the epilogue again.", T.CYAN, {
			text = "Epilogue",
			style = "PrimaryButton",
			fn = function()
				self:_watch(Data.EPILOGUE)
			end,
		})
	end
	self:_list_page(
		string.format("The story  |  Endings seen: %d of %d", n, #list),
		"",
		cards,
		cols,
		card_w,
		again,
		leads
	)
end

--- One character's card: the portrait, the name in their colour, the role, a word about them and a
--- line that sounds like them. Somebody not met yet: a dark "?" and the mission that brings them.
function Campaign._cast_card(self, id: string, known: boolean, card_w: number): any
	local T = UITheme
	local compact = self.ctx.compact == true
	local who = StoryCast.info(id)
	local face_px = if compact then Campaign.CAST_FACE_COMPACT else Campaign.CAST_FACE
	local min_fs = T.min_font_size or 0
	local card = GlassPanel.new(10.0, 8.0, T.R_MD, false, 0)
	card:set_mouse_filter(W.MOUSE_IGNORE)
	card:set_tint(T.FILL)
	card:set_sheen(false)
	card:set_border(if known then T.c(who.color, 0.4) else T.c(T.TEXT, 0.08))
	card:set_accent(if known then who.color else T.CLEAR)
	card.size_flags_horizontal = W.EXPAND_FILL
	local row = T.hbox(10)
	card:add_child(row)
	local face = if known then StoryCast.portrait(face_px) else StoryCast.plate(face_px)
	face:set_mouse_filter(W.MOUSE_IGNORE)
	face.size_flags_vertical = W.SHRINK_CENTER
	StoryCast.call(face, "set_character", if known then id else nil)
	row:add_child(face)
	local tv = T.vbox(2)
	tv.size_flags_horizontal = W.EXPAND_FILL
	tv.size_flags_vertical = W.SHRINK_CENTER
	row:add_child(tv)
	local tw = math.max(110.0, card_w - 20.0 - face_px - 10.0)
	local function wrapped(text: string, size: number, weight: number, color: any)
		local l = T.label(text, size, weight, color)
		l:set_font_size(math.max(size, min_fs))
		l:set_autowrap(true)
		l:set_min_size(Vector2.new(tw, 0))
		tv:add_child(l)
	end
	if not known then
		tv:add_child(T.label("???", 15, 800, T.TEXT_3))
		local n = Data.index(who.first_level)
		wrapped(if n > 0 then string.format("Meet them in mission %d", n) else "Not met yet", 12, 500, T.TEXT_3)
		return card
	end
	-- (no side tag: no "Ally" / "Iron Compass" on the card, the player works that out; a role names
	-- the Iron Compass only where that character's first line has named it)
	local name = T.label(who.name, 15, 800, who.text)
	T.fix_width(name, tw, W.ALIGN_LEFT, false)
	tv:add_child(name)
	local role_text = who.role
	if role_text ~= "" then
		local role = T.caption(role_text, 10, T.TEXT_2)
		T.fix_width(role, tw, W.ALIGN_LEFT, false)
		tv:add_child(role)
	end
	if who.bio ~= "" then
		wrapped(who.bio, 12, 500, T.TEXT)
	end
	if who.quote ~= "" then
		wrapped(string.format('"%s"', who.quote), 12, 600, T.TEXT_3)
	end
	return card
end

--- Builds the cast's page: everybody in Data/Campaign.CAST_ORDER (the order the player meets them, no
--- grouping by side), two cards a row where the body is wide enough, those the player has met
--- (Data/Campaign.met) in full.
function Campaign._build_cast(self)
	local order = if type(Data.CAST_ORDER) == "table" then Data.CAST_ORDER else {}
	local met = if type(Data.met) == "function" then Data.met(ProgressStore.campaign()) else {}
	local cols = if self._bw >= Campaign.CAST_TWO_W then 2 else 1
	local gap = 8
	local card_w = math.floor((self._bw - 10 - gap * (cols - 1)) / cols)
	local n_met = 0
	local cards = {}
	for _, id in ipairs(order) do
		if met[id] then
			n_met += 1
		end
		table.insert(cards, self:_cast_card(id, met[id] == true, card_w))
	end
	self:_list_page(string.format("Characters: %d of %d met", n_met, #order), "", cards, cols, card_w)
end

-- ---------------------------------------------------------------------------------------------
-- Window
-- ---------------------------------------------------------------------------------------------

--- The mission the window opens on: the first open one without a star; when all are won, the first
--- with fewer than three.
function Campaign._next_to_play(_self): string
	local progress = ProgressStore.campaign()
	local short: string? = nil
	for _, level in Data.LEVELS do
		local stars = tonumber(progress[level.id]) or 0
		if stars < 1 then
			return if Data.unlocked(progress, level.id) then level.id else (short or Data.LEVELS[1].id)
		end
		if stars < 3 and short == nil then
			short = level.id
		end
	end
	return short or Data.LEVELS[#Data.LEVELS].id
end

--- Builds the body again: an old story page, the missions, or a page of cards.
function Campaign._rebuild(self)
	self:_clear(self._view)
	self._view = nil
	self._detail = nil
	self._sf = nil
	table.clear(self._rows)
	-- the boss's portrait belongs to a mission's card (built below, or not); a page of cards (the
	-- cast, the story) takes the body's place while it is on
	self._boss_face:set_visible(false)
	self._boss_plate:set_visible(false)
	local intro = self._page > 0 and Data.INTRO[self._page] ~= nil
	local page = if intro or not Campaign.PAGES[self._show] then nil else self._show
	local cards = page ~= nil
	if self._host.visible == cards then
		self._host:set_visible(not cards)
	end
	if self._cast_box.visible ~= cards then
		self._cast_box:set_visible(cards)
	end
	if not cards and self._cast_list ~= nil then
		self._cast_list:queue_free()
		self._cast_list = nil
	end
	if page == "cast" then
		self._page = 0
		self:_build_cast()
	elseif page == "story" then
		self._page = 0
		self:_build_story()
	elseif intro then
		self:_build_intro()
	else
		self._page = 0
		self:_build_main()
	end
	self:_page_labels()
end

--- The record changed (or the window opened): the stars in the head, the list, the chosen mission.
function Campaign._refresh(self)
	self._stars:set_text(string.format("%d / %d", Data.total_stars(ProgressStore.campaign()), Data.MAX_STARS))
	if self._page == 0 then
		-- (the list keeps its place under the thumb)
		local at = if self._sf ~= nil then self._sf.CanvasPosition else nil
		self:_rebuild()
		if at ~= nil and self._sf ~= nil then
			self._sf.CanvasPosition = at
		end
	end
end

function Campaign.open(self, focus_id: string?)
	if self.is_open then
		return
	end
	self.is_open = true
	self:_report("opened", nil)
	self.selected = if focus_id ~= nil and Data.get(focus_id) ~= nil then focus_id else self:_next_to_play()
	self._show = "missions" -- the window opens on the missions
	-- an ending picked on the story stage counts on the Story page
	local stage = self.ctx.story
	if stage ~= nil and not self._hooked and type(stage.ending_seen) == "table" then
		self._hooked = true
		stage.ending_seen:Connect(function()
			if self.is_open and self._show == "story" and not self._behind then
				self:_rebuild()
			end
		end)
	end
	-- the story's pages, the first time (never in front of a mission somebody asked for)
	self._page = if focus_id == nil and self.ctx:setting(Campaign.SEEN_KEY, false) ~= true then 1 else 0
	-- the very first time (no star yet, prologue not seen) the prologue plays, a cutscene, and the
	-- window shows after it: then the pages above are not needed
	local ctx = self.ctx
	local story = ctx.story
	local prologue = Data.PROLOGUE
	if
		focus_id == nil
		and story ~= nil
		and type(prologue) == "table"
		and ctx:setting(Campaign.PROLOGUE_KEY, false) ~= true
		and Data.total_stars(ProgressStore.campaign()) == 0
	then
		self._page = 0
		self._behind = true
		self:set_visible(false)
		story:play(prologue, function()
			self._behind = false
			ctx:set_setting(Campaign.PROLOGUE_KEY, true)
			ctx:set_setting(Campaign.SEEN_KEY, true)
			if self.is_open then
				self:_appear()
			end
		end)
		return
	end
	self:_appear()
end

--- The open window comes on screen (at once, or when the prologue in front of it has ended).
function Campaign._appear(self)
	self:set_visible(true)
	self._stars:set_text(string.format("%d / %d", Data.total_stars(ProgressStore.campaign()), Data.MAX_STARS))
	self:apply_layout()
	self._panel:set_modulate_a(1.0)
	self._dim:set_modulate_a(0.0)
	W.fade(self._dim, 1.0, 0.2)
	UICtx.pop_in(self._panel, 0.0, 0.94, 0.3)
	self.ctx:sfx("open")
end

function Campaign.close(self)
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
			-- the card pages and their portraits are not kept behind a closed window
			if self._cast_list ~= nil then
				self._cast_list:queue_free()
				self._cast_list = nil
			end
		end
	end)
	self.closed:Fire(self._for_play == true)
end

function Campaign.apply_layout(self)
	if not self.is_open then
		return
	end
	local ctx = self.ctx
	local area = ctx:clear_rect()
	local compact = ctx.compact == true
	local pad_h = if compact then 14.0 else 22.0
	local pad_v = if compact then 10.0 else 18.0
	local head_h = if compact then 34.0 else 40.0
	local sep = if compact then 8 else 12
	self._panel:set_padding(pad_h, pad_v, pad_h, pad_v)
	self._v:set_separation(sep)
	if self._kicker.visible ~= not compact then
		self._kicker:set_visible(not compact)
	end
	self._title:set_font_size(if compact then 17 else 20)
	-- the body takes what the screen allows
	self._bw = math.floor(math.clamp(area.Width - 16.0 - pad_h * 2.0, 380.0, 860.0))
	self._bh = math.floor(math.clamp(area.Height - 12.0 - pad_v * 2.0 - head_h - sep, 190.0, 480.0))
	self._host:set_min_size(Vector2.new(self._bw, self._bh))
	self._cast_box:set_min_size(Vector2.new(self._bw, self._bh))
	self:_rebuild()
	self:_fit_head()
	self:_center()
end

--- The head's tabs and the campaign's name in the body's width: when the name has no room left
--- beside the tabs (a phone), it goes (the tabs say where the player is).
function Campaign._fit_head(self)
	local head = self._head
	if head == nil then
		return
	end
	self._title:set_visible(true)
	if not self.ctx.compact and not self._kicker.visible then
		self._kicker:set_visible(true)
	end
	local w = head:get_combined_minimum_size().X
	local want = w <= self._bw + 0.5
	if self._title.visible ~= want then
		self._title:set_visible(want)
	end
	if not want and self._kicker.visible then
		self._kicker:set_visible(false)
	end
end

function Campaign._center(self)
	local ctx = self.ctx
	local sz = self._panel:get_combined_minimum_size()
	local area = ctx:clear_rect()
	local p = area.Min + (Vector2.new(area.Width, area.Height) - sz) * 0.5
	local y = math.max(p.Y, area.Min.Y + 4.0)
	local rp = Vector2.new(math.floor(p.X + 0.5), math.floor(y + 0.5))
	self._panel:set_offsets(rp.X, rp.Y, rp.X, rp.Y)
	self._panel:reset_size()
end

return Campaign
