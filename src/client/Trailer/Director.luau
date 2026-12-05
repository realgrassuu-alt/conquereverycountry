--!nonstrict
-- Conquer Every Country: the in-game trailer (2026-12-05, agent Y; a port of RoPlague's Trailer/Director).
-- Press F6 and it records the raw shots of a ~29 s trailer, each behind a black cover that lifts when the
-- shot starts; tools/marketing/edit_recording_cec.py finds the lifts in a recording and cuts the shots
-- together on the music's bars (framing, the time-lapse's frame sampling, the clean music). The owner
-- records the screen (OBS, full screen 1080p60) in the LIVE game for full quality; a Studio take is
-- smaller (the viewport is a window).
--
-- Roblox's rules for experience videos (create.roblox.com/docs/production/promotion/thumbnails, read
-- 2026-12-05): camera work, curated sequences, minor post-processing, IN-GAME UI text and music are fine;
-- "external content or overlays", voice-over and lyrics are not. v3 (the owner, on v2: "the little like
-- call to action collides with some UI's ... make it music only"): no captions at all; the only text is
-- the end card, the title screen's own wordmark (TitleScreen.GradientText) with a "Play now" in the title's
-- own amber PrimaryButton and the music's credit, over the map. The game's sounds are muted while it runs
-- (the music is the only sound), and the conquest / income pop-ups and the nuke debris fires stay off so
-- the shots read clean (the map's own look stays: names, structures, fallout).
--
-- Who can run it: Studio, the owner (OWNER_IDS) and the group's top ranks. Nobody else gets the key.
-- F6 starts it; F6 again stops it. It never earns anything: the match's Stars tracker is dropped, so
-- nothing is reported (no Stars, no passport stamps, no daily counts), and the result screen never opens.
--
-- One run records THREE segments, each behind its own black cover (the edit finds the three lifts):
--   1. MAIN (on the music's clock, bar 0 to bar 7; the edit uses bars 1-7): a solo match on the World map
--      (fixed seed, our nation "Commander"): the opening rush, an invasion (the land-growth rim), a boat
--      across the sea, the war card picker, paratroopers, the orbital laser, a Hydrogen bomb. Everything
--      goes through the intents a click sends (UICtx.send), so the fronts, ships, blasts and fallout are
--      the real ones. Staged: the speed per shot (Session.local_speed), our army before the invasion, the
--      war card hand (a legend in it), the gold the Arsenal costs.
--   2. STORY: the Campaign's full-screen story stage, widened to fill the frame (StoryScene.STAGE_W for
--      this run), one boss line typing over a map with arrows (STORY_SCENE / STORY_STEP); the step starts
--      STORY_LEAD s after the lift.
--   3. LATE: a second match played to a late game for real behind the cover (our seat is the game's own
--      smart bot, Sim o_ai / o_bot; the match runs as fast as the PC allows until we hold WORLD_SHARE), then
--      a. the HOOK (the trailer's first shot): our MIRV over a rival's land; the cover lifts as it splits;
--      b. the TIME-LAPSE, TL_AT s after the lift for TL_WALL s: the bot plays on at TL_SPEED while the camera
--         eases from a close front out to the whole world (the edit samples it about 12x: crisp, no blend);
--      c. the END CARD, at normal speed, CARD_HOLD s.
-- Our nation is a strong colour (COLOR) so it reads on the pale land.
--
-- Studio test: in Play, set the CLIENT workspace attribute CEC_TRAILER = true (the key's twin);
-- CEC_TRAILER_PART = "story" / "late" records that segment only; CEC_TRAILER_FULLVIEW = true lays the
-- frame on the whole viewport (set it only with Roblox's own top bar hidden for the take). Every run
-- writes its 16:9 frame to cec_trailer_frame ("x y w h", viewport px) and, in Studio, its frame log to
-- cec_trailer_perf.
local ContentProvider = game:GetService("ContentProvider")
local ContextActionService = game:GetService("ContextActionService")
local GuiService = game:GetService("GuiService")
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")
local SoundService = game:GetService("SoundService")
local StarterGui = game:GetService("StarterGui")
local TweenService = game:GetService("TweenService")
local UserInputService = game:GetService("UserInputService")

local Director = {}

Director.HOTKEY = Enum.KeyCode.F6
--- shown on the prep screen, so a recording of an old build is caught before it is made
Director.VERSION = "cec-v3"
--- Who may run it besides Studio: the owner, and ranks from GROUP_RANK up in the game's group.
Director.OWNER_IDS = { [3007483] = true }
Director.GROUP_ID = 439068166
Director.GROUP_RANK = 254
--- Studio only: this workspace attribute set to true starts (or stops) it, as the key would.
Director.STUDIO_ATTR = "CEC_TRAILER"

--- The music: Soundtrack key, where it starts (s into the track, on a bar line) and one bar (s). The
--- same stretch of Rodrigo Flores' "March of War" as RoPlague's trailer (CC BY 4.0: the end card credits
--- it): it drives for 8 bars, falls away by bar 9, comes back on bar 9 with its last hit and dies away.
--- The main segment plays on its clock (bar 0 to MAIN_END); the edit lays the clean track under the cut.
Director.MUSIC_KEY = "march_of_war"
Director.MUSIC_FROM = 97.37
Director.MUSIC_VOLUME = 0.9
Director.BAR = 2.47
local B = Director.BAR
Director.MAIN_END = B * 7

--- The main segment's shots (s on the music's clock); `name` keys the frame log.
Director.BEATS = {
	{ at = 0.0, name = "claim" },
	{ at = B * 1, name = "invade" },
	{ at = B * 2, name = "naval" },
	{ at = B * 3, name = "cards" },
	{ at = B * 4, name = "para" },
	{ at = B * 4.75, name = "orbital" },
	{ at = B * 5.5, name = "nuke" },
}
--- The end card: the button's words (the title's own PLAY button) and the credit line under them.
Director.PLAY_TEXT = "Play now"
Director.CREDIT = "Music: March of War by Rodrigo Flores (CC BY 4.0)"

--- The main match: World, Standard, a fixed seed (the AI plays the same opening every run).
Director.MAP = "world"
Director.DIFFICULTY = 1
Director.SEED = 20261205
--- Our nation's name on the map (the player's own name stays off a public video), and its colour: a
--- strong red that reads on the pale land and the blue sea (the Sim's pick was a pale lavender).
Director.NAME = "Commander"
Director.COLOR = Color3.fromRGB(214, 36, 52)
--- Where we start (map tiles: Provence, between France, Italy and the sea), the coast the ship sails
--- for (across the sea to the south), and how close the first shot starts (tiles across the frame).
Director.HOME = Vector2.new(964, 249)
Director.SEA = Vector2.new(960, 300)
Director.OPEN_TILES = 60
--- Sim speed per shot (Session.local_speed; 1 = real time, 10 ticks a second).
Director.SPEED = {
	open = 5.0,
	invade = 2.2,
	cards = 0.0,
	arsenal = 2.5,
	nuke_flight = 1.5,
	burn = 6.0,
}
--- The invasion: our army at this many times its cap, this share of it sent (the story of a war card).
Director.INVADE_ARMY = 3.0
Director.INVADE_RATIO = 0.6
--- The Arsenal and the nukes need gold and their units: lent for this match only (as a mission lends).
Director.GOLD = 80e6
Director.LEND = { "paratroopers", "orbital", "emp" }
--- The war card hand: the first dev moment whose hand has a legend in it (the odds of moment ODDS_AT).
Director.CARD_ODDS_AT = 8
--- The story segment: this scene, settled on the step before STORY_STEP behind the cover; STORY_LEAD s
--- after the lift STORY_STEP starts (its line types), held STORY_HOLD s. m03's step 4: Captain Rust, the
--- act's boss, over Africa with his three road arrows ("Vex promised me every road in the world...").
--- The stage is widened to the frame (StoryScene.STAGE_W, this run only).
Director.STORY_SCENE = "m03.intro"
Director.STORY_STEP = 4
Director.STORY_LEAD = 0.6
Director.STORY_HOLD = 5.8
--- The late segment's match: World, Easy, its own seed; our seat played by the smart bot from the spawn
--- on, run at up to WORLD_FF_SPEED until we hold WORLD_SHARE of the land (a dry run in Lune, 2026-12-05:
--- 27% at 8 match minutes, 40% at 9), WORLD_FF_LIMIT s at most.
Director.WORLD_SEED = 20261205
Director.WORLD_DIFFICULTY = 0
Director.WORLD_SHARE = 0.14
Director.WORLD_FF_SPEED = 400.0
Director.WORLD_FF_LIMIT = 420.0
--- The hook: our MIRV on the biggest green or teal nation we border (else another colour that reads apart
--- from our red); the cover lifts HOOK_LIFT_TICKS before its first warhead lands. The camera is close on
--- that nation (its extent over HOOK_FILL across the frame, HOOK_TILES at most) and pushes in to
--- HOOK_PUSH of that over TL_AT.
Director.HOOK_KIND = "mirv"
Director.HOOK_FILL = 1.3
Director.HOOK_TILES = { 130, 340 }
Director.HOOK_PUSH = 0.84
Director.HOOK_LIFT_TICKS = 3
--- The time-lapse: TL_AT s after the lift, TL_WALL s long, the match at TL_SPEED (frame budgets TL_BUDGET:
--- the frames may be slow here, the edit samples them); the camera starts TL_OPEN tiles across on the
--- front we share most with a nation and eases out to the whole world over TL_EASE s.
Director.TL_AT = 3.2
Director.TL_WALL = 54.0
Director.TL_SPEED = 13.0
Director.TL_BUDGET = { 0.020, 0.030 }
Director.TL_OPEN = 300
Director.TL_EASE = 46.0
--- Map layers hidden in the time-lapse and under the end card (the wide shots read as our red spreading:
--- ships, structure plates and their dressing, rails and range rings off; fronts, names, the growth rim
--- and the land stay).
Director.TL_HIDE = { "units", "structures", "decor", "roads", "ranges" }
--- The end card: right after the time-lapse, the match at CARD_SPEED, held CARD_HOLD s, then black.
Director.CARD_SPEED = 2.0
Director.CARD_HOLD = 4.5
--- Studio FILM (a full-view take only: the frame leaves a strip at each side of the viewport). Studio
--- draws a late-game World at 13-20 fps, too slow to record in real time, so while a segment shows,
--- time moves by exactly 1/FILM_FPS s of film time per drawn frame (Map/FrameClock, as Dev/Film does:
--- the sim, the map's animations, the kit's tweens and the camera all follow it), each frame is held at
--- least FILM_MIN_FRAME s and drawn FILM_HOLD times (the second time with time standing still: Studio
--- sometimes shows a frame right after a slow one for a few ms only, too short for a capture to see it;
--- held, every film frame was seen in a 120 fps capture), and the strip on the left carries the
--- film time in 1/FILM_FPS s units (FILM_BITS cells, binary, top = bit 0). The edit keeps one capture per
--- film time: the take plays back smooth whatever the PC drew. The sim gets FILM_BUDGET a frame (it keeps
--- exact film time) and at most FILM_MAX_STEPS ticks. In the time-lapse a drawn frame is TL_N frames of
--- film time (the edit's sampling: one drawn frame per frame of the cut).
Director.FILM_FPS = 60
Director.FILM_MIN_FRAME = 0.020
Director.FILM_HOLD = 2
Director.FILM_BUDGET = 0.25
Director.FILM_MAX_STEPS = 32
Director.FILM_BITS = 18
Director.TL_N = 12

local player = Players.LocalPlayer
local FrameClock = require(script.Parent.Parent:WaitForChild("Map"):WaitForChild("FrameClock")) :: any

-- =============================================================================================
-- Small helpers
-- =============================================================================================

local function make(class: string, props: { [string]: any }, parent: Instance?): any
	local o = Instance.new(class)
	for k, v in props do
		(o :: any)[k] = v
	end
	if parent ~= nil then
		o.Parent = parent
	end
	return o
end

local function tween(o: Instance, t: number, props: { [string]: any }, style: Enum.EasingStyle?, dir: Enum.EasingDirection?)
	local tw = TweenService:Create(o, TweenInfo.new(t, style or Enum.EasingStyle.Quad, dir or Enum.EasingDirection.Out), props)
	tw:Play()
	return tw
end

local function viewport(): Vector2
	local cam = workspace.CurrentCamera
	return if cam ~= nil then cam.ViewportSize else Vector2.new(1920, 1080)
end

--- The height of Roblox's own top bar (its buttons live there).
local function top_inset(): number
	local h = 0
	pcall(function()
		h = GuiService:GetGuiInset().Y
	end)
	pcall(function()
		h = math.max(h, GuiService.TopbarInset.Height)
	end)
	return h
end

--- Where Roblox's own buttons (top left, still drawn with the top bar off) end, viewport px.
local function buttons_right(): number
	local x = 0
	pcall(function()
		x = GuiService.TopbarInset.Min.X
	end)
	return math.max(x, 136)
end

--- The 16:9 frame the trailer lays its UI in (viewport px: x, y, w, h). In Studio (a window, not a
--- screen) it is the largest 16:9 rect that keeps clear of Roblox's buttons, so a crop to it drops them:
--- centred under the top bar (the story stage centres on the viewport, so it centres in this frame too),
--- or the full height to their right when that is more than 5% wider (a short, wide Studio viewport). In
--- the live game it is the whole screen (the edit patches the buttons out of the corner).
local function frame_rect(): (number, number, number, number)
	local vp = viewport()
	if not RunService:IsStudio() then
		return 0, 0, vp.X, vp.Y
	end
	local function fit(aw: number, ah: number): (number, number)
		local w, h = aw, aw * 9 / 16
		if h > ah then
			h = ah
			w = ah * 16 / 9
		end
		return math.floor(w / 2) * 2, math.floor(h / 2) * 2
	end
	-- (a Studio take with Roblox's top bar hidden for it: the whole viewport)
	if workspace:GetAttribute("CEC_TRAILER_FULLVIEW") == true then
		local fw, fh = fit(vp.X, vp.Y)
		return math.floor((vp.X - fw) / 2), math.floor((vp.Y - fh) / 2), fw, fh
	end
	-- under the top bar, centred
	local w, h = fit(vp.X, vp.Y - top_inset())
	local x, y = math.floor((vp.X - w) / 2), math.floor(vp.Y - h)
	-- the full height, right of the buttons
	local w2, h2 = fit(vp.X - buttons_right(), vp.Y)
	if w2 > w * 1.05 then
		w, h = w2, h2
		x, y = math.floor(vp.X - w), math.floor(vp.Y - h)
	end
	return x, y, w, h
end

-- =============================================================================================
-- The overlay: the black cover (its own ScreenGui over everything) and the trailer's cards, built from
-- the game's own UI kit on the game's own UI root, so they are drawn the way the HUD draws its cards
-- =============================================================================================

local function ui_mod(name: string): any
	return require(script.Parent.Parent:WaitForChild("UI"):WaitForChild(name)) :: any
end

local Overlay = {}
Overlay.__index = Overlay

function Overlay.new(ui: any): any
	local self = setmetatable({}, Overlay)
	local T = ui_mod("UITheme")
	local W = ui_mod("Widgets")
	local TitleScreen = ui_mod("TitleScreen")
	self.T, self.W = T, W

	-- the black cover (while a match is made, the countdown, between the segments, the very end)
	local pg = player:WaitForChild("PlayerGui")
	local gui = make("ScreenGui", {
		Name = "CecTrailerCover",
		DisplayOrder = 5000,
		IgnoreGuiInset = true,
		ResetOnSpawn = false,
		ZIndexBehavior = Enum.ZIndexBehavior.Sibling,
	}, pg)
	pcall(function()
		gui.ScreenInsets = Enum.ScreenInsets.None
	end)
	self.gui = gui
	self.cover = make("Frame", {
		Name = "Cover",
		Size = UDim2.fromScale(1, 1),
		BackgroundColor3 = Color3.new(0, 0, 0),
		BackgroundTransparency = 0,
		BorderSizePixel = 0,
		ZIndex = 100,
	}, gui)
	self.note = make("TextLabel", {
		Name = "Note",
		AnchorPoint = Vector2.new(0.5, 0.5),
		Position = UDim2.fromScale(0.5, 0.5),
		Size = UDim2.fromScale(0.8, 0.04),
		BackgroundTransparency = 1,
		FontFace = T.font(600),
		Text = "",
		TextScaled = true,
		TextColor3 = T.TEXT_3,
		ZIndex = 101,
	}, self.cover)

	-- the end card's layer: over every other part of the game's UI, under the cover
	local layer = W.Control.new()
	layer.name = "CecTrailer"
	layer.gui.Name = "CecTrailer"
	layer:set_anchors_and_offsets_preset(W.PRESET_FULL_RECT)
	layer:set_mouse_filter(W.MOUSE_IGNORE)
	ui.root:add_child(layer)
	self.layer = layer
	-- the end card's dim: the game's window colour over the map
	self.dim = make("Frame", {
		Name = "Dim",
		Size = UDim2.fromScale(1, 1),
		BackgroundColor3 = T.color3(T.WINDOW),
		BackgroundTransparency = 1,
		BorderSizePixel = 0,
		ZIndex = 1,
	}, layer.gui)

	-- the end card: the title screen's own wordmark (TitleScreen._build_head / _size_word), the title's
	-- own PLAY button (PrimaryButton: amber, the play icon and the word in dark ink), the credit line
	local GT = TitleScreen.GradientText
	local headbox = T.vbox(0)
	headbox:set_alignment(W.ALIGN_CENTER)
	headbox:set_mouse_filter(W.MOUSE_IGNORE)
	local word = GT.new("CONQUER", 120, 900)
	word.spacing = 14
	word.shadow = { color = Color3.new(0.0, 0.03, 0.05), alpha = 0.5, offset_y = 3, outline = 4 }
	word:set_colors(T.TITLE_TOP, T.TITLE_BOTTOM)
	word.size_flags_horizontal = W.SHRINK_CENTER
	headbox:add_child(word)
	local word2 = GT.new("EVERY COUNTRY", 56, 900)
	word2.spacing = 8
	word2.shadow = { color = Color3.new(0.0, 0.03, 0.05), alpha = 0.5, offset_y = 2, outline = 3 }
	word2:set_colors(T.TITLE2_TOP, T.TITLE2_BOTTOM)
	word2.size_flags_horizontal = W.SHRINK_CENTER
	headbox:add_child(word2)
	self.word, self.word2, self.headbox = word, word2, headbox
	self.word2_k = TitleScreen.WORD2_K or 0.47
	layer:add_child(headbox)
	headbox:set_visible(false)

	local play = W.Button.new("", "PrimaryButton")
	play:set_mouse_filter(W.MOUSE_IGNORE)
	local mm = W.Margin.new()
	mm:set_mouse_filter(W.MOUSE_IGNORE)
	mm:set_anchors_and_offsets_preset(W.PRESET_FULL_RECT)
	play:add_child(mm)
	local prow = T.hbox(10)
	prow:set_alignment(W.ALIGN_CENTER)
	mm:add_child(prow)
	local pic = T.icon_rect("play", 20.0, T.INK)
	pic.size_flags_vertical = W.SHRINK_CENTER
	prow:add_child(pic)
	local pl = T.label(Director.PLAY_TEXT, 22, 900, T.INK, 1)
	pl.size_flags_vertical = W.SHRINK_CENTER
	prow:add_child(pl)
	self.play, self.play_icon, self.play_label = play, pic, pl
	layer:add_child(play)
	play:set_visible(false)

	self.credit = T.label(Director.CREDIT, 14, 600, T.TEXT_2)
	layer:add_child(self.credit)
	self.credit:set_visible(false)

	self:layout()
	self._conn = workspace.CurrentCamera:GetPropertyChangedSignal("ViewportSize"):Connect(function()
		task.defer(function()
			if self.gui.Parent ~= nil then
				self:layout()
			end
		end)
	end)
	return self
end

--- The trailer's frame in the kit's logical px, and every size from its height (the title screen's
--- proportions for the wordmark).
function Overlay.layout(self)
	local T = self.T
	local x, y, w, h = frame_rect()
	local s = math.max(tonumber(T.scale) or 1, 0.01)
	self.fx, self.fy, self.fw, self.fh = x / s, y / s, w / s, h / s
	local fh = self.fh
	local px = math.floor(fh * 0.15 + 0.5)
	local word, word2 = self.word, self.word2
	word:set_px(px)
	word.spacing = math.floor(px * 0.12)
	word.shadow.outline = math.max(2, math.floor(px * 0.035))
	word:update_minimum_size()
	local px2 = math.max(20.0, math.floor(px * self.word2_k))
	word2:set_px(px2)
	word2.spacing = math.floor(px2 * 0.13)
	word2.shadow.outline = math.max(2, math.floor(px2 * 0.05))
	word2.shadow.offset_y = math.max(1, math.floor(px2 * 0.03))
	word2:update_minimum_size()
	for _, wd in { word, word2 } do
		local ws = wd:get_combined_minimum_size()
		wd.y0 = ws.Y * 0.18
		wd.span = ws.Y * 0.66
		wd:_redraw()
	end
	-- the button: small (a 1080 p frame: about 300 x 64), the title's type in it
	local bh = math.floor(fh * 0.06 + 0.5)
	self.play:set_min_size(Vector2.new(math.floor(fh * 0.28 + 0.5), bh))
	self.play_label:set_font_size(math.floor(fh * 0.026 + 0.5))
	local ip = math.floor(fh * 0.022 + 0.5)
	self.play_icon:set_min_size(Vector2.new(ip, ip))
	self.credit:set_font_size(math.max(11, math.floor(fh * 0.016 + 0.5)))
	self:_place_end()
	pcall(function()
		workspace:SetAttribute("cec_trailer_frame", string.format("%d %d %d %d", x, y, w, h))
	end)
end

--- Puts node `n` with its middle at (share of the frame's width, share of its height).
function Overlay._place(self, n: any, kx: number, ky: number)
	local W = self.W
	local sz = n:get_combined_minimum_size()
	n.anchor_left, n.anchor_right, n.anchor_top, n.anchor_bottom = 0, 0, 0, 0
	n.grow_horizontal = W.GROW_END
	n.grow_vertical = W.GROW_END
	local x = math.floor(self.fx + self.fw * kx - sz.X * 0.5)
	local y = math.floor(self.fy + self.fh * ky - sz.Y * 0.5)
	n:set_offsets(x, y, x, y)
	n:reset_size()
end

function Overlay._place_end(self)
	self:_place(self.headbox, 0.5, 0.42)
	self:_place(self.play, 0.5, 0.66)
	self:_place(self.credit, 0.5, 0.94)
end

--- The end card: the map dims to the game's window colour, the wordmark comes up (the kit's slide_in),
--- then the button and the credit fade in.
function Overlay.end_card(self)
	local W = self.W
	-- (the dim on the run's frame clock, as the kit's tweens: film time in a Studio film)
	self.dim_t0 = FrameClock.now()
	local hb = self.headbox
	hb:set_visible(true)
	self:_place_end()
	W.slide_in(hb, Vector2.new(0, math.floor(self.fh * 0.035)), 0.1, 0.8)
	for i, n in { self.play, self.credit } do
		n:set_visible(true)
		n:set_modulate_a(0.0)
		local t = n:create_tween()
		t:tween_interval(0.55 + 0.15 * i)
		t:tween_property(n, "modulate:a", 1.0, 0.45):set_trans(W.TRANS_CUBIC):set_ease(W.EASE_OUT)
	end
end

--- Per frame: the end card's dim (0.7 s, sine) to 0.3.
function Overlay.tick(self)
	local t0 = self.dim_t0
	if t0 == nil then
		return
	end
	local k = math.clamp((FrameClock.now() - t0) / 0.7, 0, 1)
	self.dim.BackgroundTransparency = 1 - 0.7 * math.sin(k * math.pi / 2)
	if k >= 1 then
		self.dim_t0 = nil
	end
end

function Overlay.clear_card(self)
	self.headbox:set_visible(false)
	self.play:set_visible(false)
	self.credit:set_visible(false)
	self.dim_t0 = nil
	self.dim.BackgroundTransparency = 1
end

function Overlay.cover_to(self, alpha: number, t: number)
	if t <= 0 then
		self.cover.BackgroundTransparency = alpha
		self.note.TextTransparency = alpha
		return
	end
	tween(self.cover, t, { BackgroundTransparency = alpha }, Enum.EasingStyle.Sine)
	tween(self.note, t, { TextTransparency = alpha }, Enum.EasingStyle.Sine)
end

function Overlay.destroy(self)
	if self._conn ~= nil then
		self._conn:Disconnect()
	end
	pcall(function()
		self.layer:queue_free()
	end)
	self.gui:Destroy()
end
-- =============================================================================================
-- The run
-- =============================================================================================

local Main = nil
local run = nil -- the trailer playing, or nil

local function core(name: string): any
	return require(ReplicatedStorage:WaitForChild("Airfront"):WaitForChild("Core"):WaitForChild(name)) :: any
end

local function data(name: string): any
	return require(ReplicatedStorage:WaitForChild("Airfront"):WaitForChild("Data"):WaitForChild(name)) :: any
end

local function stopped(r: any): boolean
	return run ~= r or r.dead
end

--- Waits until `t` s of the music have played. False when the run was stopped meanwhile.
local function at(r: any, t: number): boolean
	while not stopped(r) and r.clock() < t do
		RunService.RenderStepped:Wait()
	end
	return not stopped(r)
end

local function set_speed(r: any, x: number)
	r.speed = x
	r.session.local_speed = x
end

local function owner_of(r: any, t: number): number
	return buffer.readi32(r.sim.owner, t * 4)
end

--- The first tile, ring by ring outwards from map point (u, v), that passes `pred` (-1: none within `max_r`).
local function nearest(r: any, u: number, v: number, pred: (number) -> boolean, max_r: number?): number
	local W, H = r.W, r.H
	u, v = math.floor(u), math.floor(v)
	for rad = 0, max_r or 160 do
		for dv = -rad, rad do
			local y = v + dv
			if y < 0 or y >= H then
				continue
			end
			local edge = math.abs(dv) == rad
			local step = if edge then 1 else rad * 2
			local du = -rad
			while du <= rad do
				local x = u + du
				if x >= 0 and x < W then
					local t = y * W + x
					if pred(t) then
						return t
					end
				end
				du += math.max(step, 1)
			end
		end
	end
	return -1
end

--- Our border tiles (the Sim's linked list of them), every `stride`-th one.
local function my_border(r: any, stride: number?): { number }
	local sim, me = r.sim, r.me
	local out = {}
	local t = sim.bhead[me] or -1
	local k = 0
	local s = stride or 1
	local guard = 0
	while t ~= nil and t >= 0 and guard < 400000 do
		if k % s == 0 then
			out[#out + 1] = t
		end
		k += 1
		guard += 1
		t = buffer.readi32(sim.bnext, t * 4)
	end
	return out
end

local function my_centre(r: any): (number, number)
	local sim, me = r.sim, r.me
	local n = math.max(sim.o_tiles[me], 1)
	return sim.o_cx[me] / n, sim.o_cy[me] / n
end

--- Owners touching our land (land tiles across our border), with the number of such tiles each, and
--- the sum of where they touch (for the middle of a shared border).
local function border_owners(r: any): { [number]: { n: number, u: number, v: number } }
	local me, map, W = r.me, r.map, r.W
	local out = {}
	local list = my_border(r)
	local function look(c: number)
		for _, nb in map:neighbors4(c) do
			local o = owner_of(r, nb)
			if o ~= me and map:is_land(nb) then
				local e = out[o]
				if e == nil then
					e = { n = 0, u = 0, v = 0 }
					out[o] = e
				end
				e.n += 1
				e.u += nb % W
				e.v += nb // W
			end
		end
	end
	for _, c in list do
		look(c)
	end
	return out
end

--- Our border tile next to owner `o` nearest map point (u, v) (-1: none): a point on the real front.
local function front_tile(r: any, o: number, u: number, v: number): number
	local W = r.W
	local best_t, best_d = -1, math.huge
	for _, t in my_border(r, 2) do
		local near = false
		for _, nb in r.map:neighbors4(t) do
			if owner_of(r, nb) == o then
				near = true
				break
			end
		end
		if near then
			local d = (t % W - u) ^ 2 + (t // W - v) ^ 2
			if d < best_d then
				best_t, best_d = t, d
			end
		end
	end
	return best_t
end

--- Intents through the UI's own send (sounds, telemetry, every hook a click has).
local function send(r: any, intent: { [string]: any })
	local ctx = r.ui and r.ui.ctx
	if ctx ~= nil and type(ctx.send) == "function" then
		ctx:send(intent)
	else
		r.session:send_intent(intent)
	end
end

--- Runs fn(sim) between ticks and shows its tile changes at once (a delta of the same tick).
local function apply_now(r: any, fn: (any) -> ())
	local session = r.session
	session:_settle_step()
	local sim = session._sim
	local st = session.state
	if sim ~= r.sim or st == nil then
		return
	end
	fn(sim)
	if #sim.d_tiles > 0 or #sim.d_flags > 0 then
		local d = { t = sim.tick, tiles = sim.d_tiles, flags = sim.d_flags, ev = {} }
		sim.d_tiles = {}
		sim.d_flags = {}
		session:_apply(st, d)
	end
end

-- ---------------------------------------------------------------------------------------------
-- The camera
-- ---------------------------------------------------------------------------------------------

--- Puts map point (u, v) at the middle of the 16:9 frame, `tiles` tiles across it, gliding over `secs`
--- (0: a cut).
local function look(r: any, u: number, v: number, tiles: number, secs: number)
	local rig = r.rig
	local fx, fy, fw, fh = frame_rect()
	local s = rig:clamp_scale(fw / math.max(tiles, 1))
	local ax, ay = rig:anchor()
	local cu = u - (fx + fw / 2 - ax) / s
	local cv = v - (fy + fh / 2 - ay) / s
	rig.attract = false
	r.follow = nil
	if secs <= 0 then
		rig._focus_active = false
		rig._vel = Vector2.zero
		rig:set_scale_immediate(s)
		rig:look_at(cu, cv)
	else
		rig:focus(cu, cv, s, secs)
	end
end

-- =============================================================================================
-- Start / stop
-- =============================================================================================

local function hide_chrome(r: any)
	r.saved = {
		mouse = UserInputService.MouseIconEnabled,
		music = Main.audio ~= nil and Main.audio._music_on,
		core = {},
		chat = {},
	}
	-- (each CoreGui as it was, so it can be put back exactly)
	for _, t in Enum.CoreGuiType:GetEnumItems() do
		if t ~= Enum.CoreGuiType.All then
			local ok, on = pcall(function()
				return StarterGui:GetCoreGuiEnabled(t)
			end)
			if ok then
				r.saved.core[t] = on
			end
		end
	end
	UserInputService.MouseIconEnabled = false
	pcall(function()
		StarterGui:SetCoreGuiEnabled(Enum.CoreGuiType.All, false)
	end)
	pcall(function()
		local tcs = game:GetService("TextChatService")
		for _, cls in { "ChatWindowConfiguration", "ChatInputBarConfiguration", "ChannelTabsConfiguration" } do
			local cfg = tcs:FindFirstChildOfClass(cls)
			if cfg ~= nil then
				r.saved.chat[cfg] = cfg.Enabled
				cfg.Enabled = false
			end
		end
	end)
	pcall(function()
		StarterGui:SetCore("TopbarEnabled", false)
	end)
	if Main.audio ~= nil and type(Main.audio._set_music) == "function" then
		pcall(Main.audio._set_music, Main.audio, false, false)
	end
end

local function restore_chrome(r: any)
	local s = r.saved or {}
	UserInputService.MouseIconEnabled = if s.mouse == nil then true else s.mouse
	for t, on in s.core or {} do
		pcall(function()
			StarterGui:SetCoreGuiEnabled(t, on)
		end)
	end
	for cfg, on in s.chat or {} do
		pcall(function()
			cfg.Enabled = on
		end)
	end
	pcall(function()
		StarterGui:SetCore("TopbarEnabled", true)
	end)
	if Main.audio ~= nil and type(Main.audio._set_music) == "function" and s.music then
		pcall(Main.audio._set_music, Main.audio, true, false)
	end
end

--- Studio only: the frame log of a run, per phase (r.phase: the main segment's shots, "story", "hook",
--- "timelapse", "card"): frames, the mean and the longest frame, frames over 20 ms (a 60 Hz refresh missed)
--- and over 34 ms (two missed), the Sim's ms a frame, the ticks the phase got against the ticks its speed
--- asked for, and the map's and the UI's own costs. Written to the workspace attribute cec_trailer_perf
--- when the run ends.
local function perf_frame(r: any, dt: number)
	local key = r.phase
	local p = r.perf[key]
	local session = r.session
	local tick = if session.state ~= nil then session.state.tick else 0
	if p == nil then
		p = { n = 0, sum = 0, max = 0, over20 = 0, over34 = 0, sim0 = session.perf.step_s, tick0 = tick, want = 0 }
		r.perf[key] = p
		table.insert(r.perf_order, key)
	end
	p.n += 1
	p.sum += dt
	p.max = math.max(p.max, dt)
	if dt > 0.020 then
		p.over20 += 1
	end
	if dt > 0.034 then
		p.over34 += 1
	end
	p.want += dt * 10 * (r.speed or 1)
	p.sim1 = session.perf.step_s
	p.tick1 = tick
	-- the map's and the UI's own costs (their running averages, ms), summed to a mean per phase
	for src, obj in { map = Main.world, ui = r.ui } do
		if obj ~= nil and type(obj.perf_stats) == "function" then
			local ok, stats = pcall(obj.perf_stats, obj)
			if ok and type(stats) == "table" then
				p[src] = p[src] or {}
				for k, v in stats do
					if type(v) == "number" then
						p[src][k] = (p[src][k] or 0) + v
					end
				end
			end
		end
	end
end

local function perf_report(r: any)
	local lines = {}
	for _, key in r.perf_order do
		local p = r.perf[key]
		if p ~= nil and p.n > 0 then
			table.insert(
				lines,
				string.format(
					"%s: %d frames, mean %.1f ms, max %.1f, >20ms %d, >34ms %d, sim %.1f ms/frame, ticks %d of %d",
					key,
					p.n,
					1000 * p.sum / p.n,
					1000 * p.max,
					p.over20,
					p.over34,
					1000 * ((p.sim1 or p.sim0) - p.sim0) / p.n,
					(p.tick1 or p.tick0) - p.tick0,
					math.floor(p.want + 0.5)
				)
			)
			for _, src in { "map", "ui" } do
				local sums = p[src]
				if sums ~= nil then
					local keys = {}
					for k in sums do
						if k ~= "total" and k ~= "frames" then
							table.insert(keys, k)
						end
					end
					table.sort(keys, function(x, y)
						return sums[x] > sums[y]
					end)
					local parts = {}
					for i = 1, math.min(6, #keys) do
						table.insert(parts, string.format("%s %.2f", keys[i], sums[keys[i]] / p.n))
					end
					local total = if sums.total ~= nil then string.format(" (total %.2f)", sums.total / p.n) else ""
					table.insert(lines, "    " .. src .. total .. ": " .. table.concat(parts, ", "))
				end
			end
		end
	end
	workspace:SetAttribute("cec_trailer_perf", table.concat(lines, "\n"))
end

-- ---------------------------------------------------------------------------------------------
-- Studio film (Director.FILM_*)
-- ---------------------------------------------------------------------------------------------

--- The film's marks and its per-frame step (bound before the session's own step, so every part of
--- the frame reads the same film time). Only for a Studio full-view take.
local function film_setup(r: any)
	r.film = RunService:IsStudio() and workspace:GetAttribute("CEC_TRAILER_FULLVIEW") == true
	if not r.film then
		return
	end
	local SessionMod = require(script.Parent.Parent:WaitForChild("Session")) :: any
	r.session_mod = SessionMod
	r.max_steps = SessionMod.MAX_STEPS_PER_TASK
	table.insert(r.patched, { SessionMod, "MAX_STEPS_PER_TASK", r.max_steps })
	r.film_f = { t = os.clock(), dt = 0.0 }
	r.film_step = 1 / Director.FILM_FPS
	r.film_t0 = os.clock()
	r.film_last = os.clock()
	-- the marks: FILM_BITS squares down the middle of the strip left of the frame
	local fx = frame_rect()
	local vp = viewport()
	local bits = Director.FILM_BITS
	local cell = math.clamp(fx - 14, 6, 20)
	local pitch = math.floor((vp.Y - 24) / bits)
	local x0 = math.floor((fx - cell) / 2)
	local g = make("ScreenGui", {
		Name = "CecTrailerMarks",
		DisplayOrder = 6000,
		IgnoreGuiInset = true,
		ResetOnSpawn = false,
	}, player:WaitForChild("PlayerGui"))
	pcall(function()
		g.ScreenInsets = Enum.ScreenInsets.None
	end)
	r.marks_gui = g
	r.marks = {}
	r.mark_bits = {}
	for i = 1, bits do
		r.marks[i] = make("Frame", {
			Name = "Bit" .. tostring(i - 1),
			Position = UDim2.fromOffset(x0, 12 + (i - 1) * pitch),
			Size = UDim2.fromOffset(cell, cell),
			BackgroundColor3 = Color3.new(0, 0, 0),
			BorderSizePixel = 0,
		}, g)
		r.mark_bits[i] = 0
	end
	-- (the edit reads the cells' middles: x, y of bit 0, pitch, count)
	workspace:SetAttribute(
		"cec_trailer_marks",
		string.format("%d %d %d %d", x0 + cell // 2, 12 + cell // 2, pitch, bits)
	)
	RunService:BindToRenderStep("CecTrailerFilm", Enum.RenderPriority.First.Value - 2, function()
		if r.film_live then
			-- (each frame on screen FILM_MIN_FRAME s at least, each film frame drawn FILM_HOLD times)
			local now = os.clock()
			while now - r.film_last < Director.FILM_MIN_FRAME do
				now = os.clock()
			end
			r.film_last = now
			local f = r.film_f
			r.film_sub = ((r.film_sub or 0) + 1) % Director.FILM_HOLD
			if r.film_sub == 1 or Director.FILM_HOLD <= 1 then
				f.dt = r.film_step
				f.t += f.dt
			else
				f.dt = 0.0
			end
		end
		local v = math.floor((FrameClock.now() - r.film_t0) * Director.FILM_FPS + 0.5)
		for i = 1, bits do
			local b = bit32.extract(v % 2 ^ bits, i - 1)
			if b ~= r.mark_bits[i] then
				r.mark_bits[i] = b
				r.marks[i].BackgroundColor3 = if b == 1 then Color3.new(1, 1, 1) else Color3.new(0, 0, 0)
			end
		end
	end)
end

--- Film time on (a segment about to show): picks up from the wall clock, so nothing jumps.
local function film_on(r: any)
	if not r.film or r.film_live then
		return
	end
	local session = r.session
	local f = r.film_f
	f.t, f.dt = os.clock(), 0.0
	r.film_sub = 0
	r.film_step = 1 / Director.FILM_FPS
	r.film_last = os.clock()
	FrameClock.film = f
	r.env_now = session.env.now
	session.env.now = FrameClock.now
	session.step_budget_s, session.step_budget_behind_s = Director.FILM_BUDGET, Director.FILM_BUDGET
	r.session_mod.MAX_STEPS_PER_TASK = Director.FILM_MAX_STEPS
	r.film_live = true
end

--- Film time off (behind the cover: the prep runs as fast as the PC allows).
local function film_off(r: any)
	if not r.film_live then
		return
	end
	r.film_live = false
	FrameClock.film = nil
	local session = r.session
	if r.env_now ~= nil then
		session.env.now = r.env_now
	end
	session.step_budget_s, session.step_budget_behind_s = r.budget_play[1], r.budget_play[2]
	r.session_mod.MAX_STEPS_PER_TASK = r.max_steps
end

--- The run's clock from now (film time while filming).
local function clock_from(t0: number?): () -> number
	local base = FrameClock.now() - (t0 or 0)
	return function(): number
		return FrameClock.now() - base
	end
end

local function finish(r: any, back_to_title: boolean)
	if r.finished then
		return
	end
	r.finished = true
	if r.perf ~= nil then
		pcall(perf_report, r)
	end
	r.dead = true
	if run == r then
		run = nil
	end
	film_off(r)
	if r.film then
		pcall(function()
			RunService:UnbindFromRenderStep("CecTrailerFilm")
		end)
		if r.marks_gui ~= nil then
			r.marks_gui:Destroy()
		end
	end
	if r.music ~= nil then
		r.music:Stop()
		r.music:Destroy()
	end
	for _, c in r.conns or {} do
		c:Disconnect()
	end
	for i = #(r.patched or {}), 1, -1 do
		local e = r.patched[i]
		e[1][e[2]] = e[3]
	end
	for g, v in r.groups or {} do
		pcall(function()
			g.Volume = v
		end)
	end
	local session = r.session
	if r.budget ~= nil then
		session.step_budget_s, session.step_budget_behind_s = r.budget[1], r.budget[2]
	end
	session.local_speed = 1
	pcall(function()
		local ui = r.ui
		if ui.hud ~= nil then
			ui.hud.gui.Visible = true
		end
		if r.topbar ~= nil then
			r.topbar.Enabled = true
		end
		if ui.story ~= nil and ui.story.visible then
			ui.story:close_now()
		end
		Main.world:set_input_enabled(true)
		if type(ui._update_input_gate) == "function" then
			ui:_update_input_gate()
		end
	end)
	local ov = r.overlay
	if ov ~= nil and not back_to_title then
		ov:destroy()
	end
	restore_chrome(r)
	if back_to_title then
		-- (black until the title world is up, so the recording never shows the match coming apart)
		if ov ~= nil then
			ov:cover_to(0, 0.12)
		end
		local seen = false
		local conn = session.state_ready:Connect(function()
			seen = true
		end)
		pcall(function()
			session:start_title()
		end)
		task.spawn(function()
			local t0 = os.clock()
			while not seen and os.clock() - t0 < 5 do
				task.wait(0.05)
			end
			conn:Disconnect()
			task.wait(0.9)
			if ov ~= nil then
				ov:clear_card()
				ov.note.Text = ""
				ov:cover_to(1, 0.5)
				task.wait(0.6)
				ov:destroy()
			end
		end)
	end
end

-- ---------------------------------------------------------------------------------------------
-- The shots
-- ---------------------------------------------------------------------------------------------

--- Our newest transport ship on the mirror, or nil.
local function newest_ship(r: any): any?
	local st = r.session.state
	if st == nil or st.units == nil then
		return nil
	end
	local pick = nil
	for _, u in st.units do
		if u.kind == r.Defs.U_TRANSPORT and u.owner == r.me and type(u.path) == "table" and #u.path > 1 then
			if pick == nil or u.uid > pick.uid then
				pick = u
			end
		end
	end
	return pick
end

--- A tile of ours deep inside (all four neighbours ours, no structure within `gap` tiles), nearest
--- (u, v); `coast` = on our coast instead.
local function build_spot(r: any, u: number, v: number, coast: boolean?, gap: number?): number
	local sim, me, map, W = r.sim, r.me, r.map, r.W
	local g = gap or 7
	return nearest(r, u, v, function(t)
		if owner_of(r, t) ~= me then
			return false
		end
		if coast then
			if not map:is_coastal(t) then
				return false
			end
		else
			for _, nb in map:neighbors4(t) do
				if owner_of(r, nb) ~= me then
					return false
				end
			end
		end
		for _, s in sim.struct_list do
			if not s.dead and math.abs(s.tile % W - t % W) + math.abs(s.tile // W - t // W) < g then
				return false
			end
		end
		return true
	end, 90)
end

--- An expansion into the free land next to ours, as a click would send it.
local function expand(r: any, ratio: number)
	local map = r.map
	local list = my_border(r)
	local pick = -1
	local cu, cv = my_centre(r)
	local best = -1
	local function try(c: number)
		for _, nb in map:neighbors4(c) do
			if owner_of(r, nb) == 0 and map:is_contestable(nb) then
				-- (the free tile farthest out: the push goes where there is room)
				local d = (nb % r.W - cu) ^ 2 + (nb // r.W - cv) ^ 2
				if d > best then
					best, pick = d, nb
				end
				return
			end
		end
	end
	for i = 1, #list, math.max(1, #list // 64) do
		try(list[i])
	end
	if pick < 0 then
		pick = nearest(r, cu, cv, function(t)
			return owner_of(r, t) == 0 and map:is_contestable(t)
		end, 120)
	end
	if pick >= 0 then
		send(r, { type = "attack", tile = pick, ratio = ratio })
	end
end

--- The war card hand with a legend in it, dealt to us now (the odds of moment CARD_ODDS_AT).
local function deal_cards(r: any)
	local WarCards = data("WarCards")
	local SimCards = core("SimCards")
	apply_now(r, function(sim)
		local me = r.me
		local rec = sim:card_rec(me)
		local base = (SimCards.DEV_MOMENT or 100000) + 500
		local pick_k = base + 1
		for k = base + 1, base + 80 do
			local keys = WarCards.offer(sim.card_seed, me, k, sim.card_perks[me], rec.owned, Director.CARD_ODDS_AT)
			local legend, epic = false, false
			for _, key in keys do
				local c = WarCards.get(key)
				if c ~= nil and c.rarity == "legend" then
					legend = true
				elseif c ~= nil and c.rarity == "epic" then
					epic = true
				end
			end
			if legend and epic then
				pick_k = k
				break
			elseif legend and pick_k == base + 1 then
				pick_k = k
			end
		end
		sim:_card_deal(me, pick_k, Director.CARD_ODDS_AT)
		sim._force_stats = true
	end)
end

--- The rarest card of the hand on screen (its index), for the pick.
local function rarest_card(r: any): number
	local WarCards = data("WarCards")
	local st = r.session.state
	local rec = st and st.cards and st.cards[r.me]
	local o = rec and rec.offer
	if o == nil then
		return 1
	end
	local best, bi = -1, 1
	for i, key in o.keys do
		local c = WarCards.get(key)
		local rank = if c ~= nil and WarCards.RARITY[c.rarity] ~= nil then WarCards.RARITY[c.rarity].rank else 0
		if rank > best then
			best, bi = rank, i
		end
	end
	return bi
end

local function play_main(r: any): boolean
	local ov = r.overlay
	local sim, me, map, W = r.sim, r.me, r.map, r.W
	local Defs = r.Defs
	local beat = Director.BEATS

	-- 1. CLAIM YOUR LAND: close on our start; the capital lands, then the opening rush (a time-lapse:
	-- every nation grows at once, ours with a push every few ticks) while the camera pulls back
	r.phase = beat[1].name
	local hu, hv = r.home % W, r.home // W
	look(r, hu, hv, Director.OPEN_TILES * 1.3, B * 1.0)
	set_speed(r, 2)
	if not at(r, 0.25) then
		return false
	end
	send(r, { type = "spawn", tile = r.home })
	if not at(r, 0.55) then
		return false
	end
	set_speed(r, Director.SPEED.open)
	local pushes = 0
	while r.clock() < B - 0.1 do
		if pushes == 0 or sim.phase == Defs.PHASE_PLAYING then
			expand(r, 0.55)
			pushes += 1
		end
		if not at(r, r.clock() + 0.28) then
			return false
		end
	end
	-- (the buildings that make our land look lived in, and the silo for the nuke shot: built now, at
	-- the speed of this shot, so they are up and dressed by the time the camera comes back)
	do
		local cu, cv = my_centre(r)
		for _, kname in { "silo", "city", "factory", "barracks" } do
			local t = build_spot(r, cu, cv, false, 8)
			if t >= 0 then
				send(r, { type = "build", kind = kname, tile = t })
			end
		end
		local port = build_spot(r, Director.SEA.X, Director.SEA.Y, true, 5)
		if port >= 0 then
			send(r, { type = "build", kind = "port", tile = port })
		end
	end

	-- 2. INVADE YOUR NEIGHBORS: the nation with the longest border with us; our army (staged: 3x its
	-- cap, a war card's worth) goes over it, and the front rolls across their land
	if not at(r, beat[2].at) then
		return false
	end
	r.phase = beat[2].name
	set_speed(r, Director.SPEED.invade)
	local target, tinfo = 0, nil
	do
		local bo = border_owners(r)
		local bn = 0
		for o, e in bo do
			if o ~= 0 and sim.o_kind[o] ~= Defs.KIND_TRIBE and e.n > bn then
				target, tinfo, bn = o, e, e.n
			end
		end
		if target == 0 then
			for o, e in bo do
				if o ~= 0 and e.n > bn then
					target, tinfo, bn = o, e, e.n
				end
			end
		end
	end
	if target ~= 0 and tinfo ~= nil then
		local mu, mv = tinfo.u / tinfo.n, tinfo.v / tinfo.n
		local tu, tv = sim.o_cx[target] / math.max(sim.o_tiles[target], 1), sim.o_cy[target] / math.max(sim.o_tiles[target], 1)
		-- (the front's middle, leaning into their land: the camera sees the push go in)
		local cu, cv = mu + (tu - mu) * 0.35, mv + (tv - mv) * 0.35
		look(r, cu, cv, 150, 0)
		look(r, cu + (tu - mu) * 0.15, cv + (tv - mv) * 0.15, 165, B)
		apply_now(r, function(s)
			s.o_troops[me] = math.max(s.o_troops[me], s.o_cap[me] * Director.INVADE_ARMY)
			s._force_stats = true
		end)
		local tile = nearest(r, mu, mv, function(t)
			return owner_of(r, t) == target
		end, 40)
		if tile >= 0 then
			send(r, { type = "attack", tile = tile, ratio = Director.INVADE_RATIO })
		end
		-- (a beat on: a hard cut in close on their land as our red rolls over it and the nation falls,
		-- the conquest pulse; the wide shot and this one read as two shots)
		if not at(r, B * 1.25) then
			return false
		end
		if sim.o_alive[target] == 1 and sim.o_tiles[target] > 0 then
			local n = math.max(sim.o_tiles[target], 1)
			local nu, nv = sim.o_cx[target] / n, sim.o_cy[target] / n
			local fu, fv = nu + (mu - nu) * 0.25, nv + (mv - nv) * 0.25
			look(r, fu, fv, 104, 0)
			look(r, fu + (nu - fu) * 0.3, fv + (nv - fv) * 0.3, 90, B * 0.75)
		end
	else
		local cu, cv = my_centre(r)
		look(r, cu, cv, 160, 0)
		expand(r, 0.8)
	end
	r.invaded = target

	-- 3. SAIL ACROSS THE SEAS: one transport to the coast across the sea; the camera rides it, its
	-- speed worked out so it lands just before the cut
	if not at(r, beat[3].at) then
		return false
	end
	r.phase = beat[3].name
	set_speed(r, 2)
	local coast = nearest(r, Director.SEA.X, Director.SEA.Y, function(t)
		return map:is_land(t) and map:is_coastal(t) and owner_of(r, t) ~= me
	end, 60)
	if coast >= 0 then
		send(r, { type = "boat", tile = coast, ratio = 0.5 })
	end
	local ship = nil
	local t_wait = FrameClock.now()
	while ship == nil and not stopped(r) and FrameClock.now() - t_wait < 0.8 do
		ship = newest_ship(r)
		if ship == nil then
			RunService.RenderStepped:Wait()
		end
	end
	if stopped(r) then
		return false
	end
	if ship ~= nil then
		local land_at = beat[4].at - 0.5
		local secs = math.max(1.2, land_at - r.clock())
		local ticks = #ship.path * math.max(ship.ticks_per_tile_x100 or 100, 1) / 100
		set_speed(r, math.clamp(ticks / secs / 10, 0.6, 8))
		local units = Main.world.units or (Main.world.layers and Main.world.layers.units)
		r.units_mod = units
		local st = r.session.state
		local su, sv = units.unit_uv(st, ship, st.render_tick or st.tick)
		look(r, su, sv, 95, 0)
		r.follow = { unit = ship, u = su, v = sv, tiles = 95 }
	elseif coast >= 0 then
		look(r, coast % W, coast // W, 110, 0)
	end

	-- 4. PICK A WAR CARD: the real picker over the map; a hand with a legend in it, and that one is taken
	if not at(r, beat[4].at) then
		return false
	end
	r.follow = nil
	r.phase = beat[4].name
	do
		local cu, cv = my_centre(r)
		look(r, cu, cv, 260, B * 0.9)
	end
	set_speed(r, 1.0)
	deal_cards(r)
	if not at(r, beat[4].at + B * 0.5) then
		return false
	end
	pcall(function()
		local wc = r.ui.war_cards
		if wc ~= nil and wc.is_open then
			wc:pick(rarest_card(r))
		end
	end)

	-- 5. DROP PARATROOPERS: a quarter of our army jumps on a rival's land across the water / border
	if not at(r, beat[5].at) then
		return false
	end
	r.phase = beat[5].name
	set_speed(r, Director.SPEED.arsenal)
	local para_tile = -1
	do
		local cu, cv = my_centre(r)
		-- (a nation's land 45-80 tiles from our middle: the plane has a way to fly)
		local best, bd = -1, math.huge
		for k = 0, map.land_count - 1, 7 do
			local t = map:land_tile(k)
			local o = owner_of(r, t)
			if o ~= me and o ~= 0 and sim.o_kind[o] ~= Defs.KIND_TRIBE and o ~= r.invaded then
				local d = math.sqrt((t % W - cu) ^ 2 + (t // W - cv) ^ 2)
				if d > 45 and d < 80 then
					local score = math.abs(d - 62)
					if score < bd then
						best, bd = t, score
					end
				end
			end
		end
		para_tile = best
	end
	if para_tile >= 0 then
		local cu, cv = my_centre(r)
		local pu, pv = para_tile % W, para_tile // W
		look(r, cu + (pu - cu) * 0.6, cv + (pv - cv) * 0.6, 150, 0)
		look(r, cu + (pu - cu) * 0.85, cv + (pv - cv) * 0.85, 120, B * 0.75)
		send(r, { type = "nuke", kind = "paratroopers", tile = para_tile })
		r.para_tile = para_tile
	end

	-- 5b. FIRE THE ORBITAL LASER: a disc of a rival's land burned back to blank
	if not at(r, beat[6].at) then
		return false
	end
	r.phase = beat[6].name
	local orb_tile = -1
	do
		local cu, cv = my_centre(r)
		local best, bd = -1, math.huge
		for k = 0, map.land_count - 1, 5 do
			local t = map:land_tile(k)
			local o = owner_of(r, t)
			if o ~= me and o ~= 0 and sim.o_kind[o] ~= Defs.KIND_TRIBE then
				local d = math.sqrt((t % W - cu) ^ 2 + (t // W - cv) ^ 2)
				local ok = true
				for _, nb in map:neighbors4(t) do
					if owner_of(r, nb) ~= o then
						ok = false
						break
					end
				end
				if ok and d > 30 and d < 70 then
					local score = math.abs(d - 45)
					if score < bd then
						best, bd = t, score
					end
				end
			end
		end
		orb_tile = best
	end
	if orb_tile >= 0 then
		look(r, orb_tile % W, orb_tile // W, 90, 0)
		look(r, orb_tile % W, orb_tile // W, 80, B * 0.75)
		send(r, { type = "nuke", kind = "orbital", tile = orb_tile })
	end
	-- (the laser charges 20 ticks: at this speed it fires about a second in)
	set_speed(r, 2.2)

	-- 6. NUKE YOUR RIVALS: a Hydrogen bomb from our silo on a big rival; it lands on the music's swell,
	-- the zone burns HOT (nobody may enter), then the time-lapse runs it down to ASH
	if not at(r, beat[7].at) then
		return false
	end
	r.phase = beat[7].name
	local nuke_tile = -1
	local cu0, cv0 = my_centre(r)
	do
		-- (the biggest nation within 50-120 tiles: its land around the aim, not ours or our ally's)
		local best, bs = -1, -1
		for k = 0, map.land_count - 1, 11 do
			local t = map:land_tile(k)
			local o = owner_of(r, t)
			if o ~= me and o ~= 0 and sim.o_kind[o] ~= Defs.KIND_TRIBE then
				local d = math.sqrt((t % W - cu0) ^ 2 + (t // W - cv0) ^ 2)
				if d > 50 and d < 120 then
					local score = sim.o_tiles[o] - math.abs(d - 80) * 40
					if score > bs then
						best, bs = t, score
					end
				end
			end
		end
		nuke_tile = best
	end
	apply_now(r, function(s)
		s.o_gold[me] = math.max(s.o_gold[me], Director.GOLD)
	end)
	if nuke_tile >= 0 then
		local nu, nv = nuke_tile % W, nuke_tile // W
		-- the launch: wide enough to see the missile cross from our silo to the target
		look(r, (cu0 + nu) / 2, (cv0 + nv) / 2, 260, 0)
		look(r, nu, nv, 150, B * 0.55)
		set_speed(r, Director.SPEED.nuke_flight)
		send(r, { type = "nuke", kind = "hydrogen", tile = nuke_tile })
		r.nuke_tile = nuke_tile
	end
	-- the swell: the blast; then the hot zone, held a moment, and the time-lapse to ash
	if not at(r, B * 6.1) then
		return false
	end
	if nuke_tile >= 0 then
		look(r, nuke_tile % W, nuke_tile // W, 120, B * 0.5)
	end
	if not at(r, B * 6.35) then
		return false
	end
	set_speed(r, Director.SPEED.burn)
	if not at(r, B * 7 - 0.3) then
		return false
	end
	set_speed(r, 1.5)

	-- the main segment ends on bar 7 with a hard cut to black (the edit cuts to the story there)
	if not at(r, Director.MAIN_END) then
		return false
	end
	ov:cover_to(0, 0)
	r.phase = nil
	set_speed(r, 0)
	return true
end

--- Once a run, behind the black cover: the chrome off, the music loaded, the patches that keep the screen
--- clean and the camera ours, and the per-frame guards (they read r.sim / r.me, which each part sets).
local function setup(r: any)
	local ov = r.overlay
	local session = r.session
	ov.note.Text = "Preparing the trailer  (" .. Director.VERSION .. ")"
	hide_chrome(r)

	-- the music, loaded before anything moves
	local Soundtrack = require(ReplicatedStorage:WaitForChild("Airfront"):WaitForChild("Assets"):WaitForChild("Soundtrack")) :: any
	local track = Soundtrack.tracks[Director.MUSIC_KEY]
	local music = make("Sound", {
		Name = "CecTrailerMusic",
		SoundId = track.id,
		Volume = Director.MUSIC_VOLUME,
		Looped = false,
	}, SoundService)
	r.music = music
	task.spawn(function()
		pcall(function()
			ContentProvider:PreloadAsync({ music })
		end)
	end)

	-- A clean screen: the map and the action only. The HUD layer, the top buttons, the banners and the
	-- camera glides other parts of the game would make all stay off (put back by finish).
	local ui = r.ui
	r.topbar = player.PlayerGui:FindFirstChild("AirfrontTopbar")
	r.patched = {}
	local function patch(obj: any, key: string, fn: any)
		if obj ~= nil then
			table.insert(r.patched, { obj, key, rawget(obj, key) })
			obj[key] = fn
		end
	end
	-- (UIAdvisor's "The war begins", built hidden: the card says it)
	local Banner = require(script.Parent.Parent:WaitForChild("UI"):WaitForChild("Banner")) :: any
	local banner_make = Banner.make
	table.insert(r.patched, { Banner, "make", banner_make })
	Banner.make = function(...)
		local b = banner_make(...)
		pcall(function()
			b:set_visible(false)
		end)
		return b
	end
	-- (no part of the game moves the camera but this script: focus_owner at the start, the Hype card's glide)
	local ctx = ui.ctx
	local world_call = ctx.world_call
	patch(ctx, "world_call", function(self2, method: string, args: any)
		if method == "focus_tile" or method == "focus_owner" or method == "focus" then
			return nil
		end
		return world_call(self2, method, args)
	end)
	if ui.hype ~= nil then
		patch(ui.hype, "_nudge", function() end)
	end
	-- (clean shots: no conquest or income pop-ups, no debris fires on a nuke's land; the map's own look,
	-- names, structures and fallout, stays)
	local fx = Main.world ~= nil and Main.world.layers ~= nil and Main.world.layers.fx or nil
	if fx ~= nil then
		patch(fx, "conquest", function() end)
		patch(fx, "bonus", function() end)
	end
	pcall(function()
		local FxLayer = require(script.Parent.Parent:WaitForChild("Map"):WaitForChild("FxLayer")) :: any
		table.insert(r.patched, { FxLayer, "DEBRIS_MAX", FxLayer.DEBRIS_MAX })
		FxLayer.DEBRIS_MAX = 0
	end)
	-- (the music is the only sound: every sound group of the game is silent while it runs)
	r.groups = {}
	for _, g in SoundService:GetDescendants() do
		if g:IsA("SoundGroup") then
			r.groups[g] = g.Volume
			g.Volume = 0
		end
	end
	-- (the game's own frame budgets while a shot plays: a bigger one kept the time-lapses on time but
	-- pushed frames past 16.7 ms, and a frame that misses the screen's refresh shows as a hitch)
	r.budget = { session.step_budget_s, session.step_budget_behind_s }
	r.budget_play = { session.step_budget_s, session.step_budget_behind_s }
	if RunService:IsStudio() then
		r.perf, r.perf_order = {}, {}
	end
	film_setup(r)
	r.conns = {}
	table.insert(
		r.conns,
		RunService.Heartbeat:Connect(function()
			if stopped(r) then
				return
			end
			if ui.hud ~= nil and ui.hud.gui.Visible then
				ui.hud.gui.Visible = false
			end
			if r.topbar ~= nil and r.topbar:IsA("ScreenGui") and r.topbar.Enabled then
				r.topbar.Enabled = false
			end
			if Main.world.input_enabled then
				Main.world:set_input_enabled(false)
			end
			-- (the war card picker and the story stage would hold the world still: the trailer keeps it
			-- going at its own speed)
			if session.paused and (r.unpause or (ui.war_cards ~= nil and ui.war_cards.is_open)) then
				session.paused = false
			end
			if session.local_speed ~= r.speed then
				session.local_speed = r.speed
			end
		end)
	)
	-- the camera's per-frame drives: the ship (shot 3) and the world part's pull-back
	table.insert(
		r.conns,
		RunService.RenderStepped:Connect(function(dt)
			if stopped(r) then
				return
			end
			if r.perf ~= nil and r.phase ~= nil then
				perf_frame(r, dt)
			end
			r.overlay:tick()
			if r.cam_drive ~= nil then
				r.cam_drive()
				return
			end
			local f = r.follow
			if f == nil then
				return
			end
			local st2 = session.state
			if st2 == nil or st2.units == nil or st2.units[f.unit.uid] == nil then
				return -- (landed: the camera stays where it is)
			end
			local units = r.units_mod
			local su, sv = units.unit_uv(st2, f.unit, st2.render_tick or st2.tick)
			local path = f.unit.path
			local last = path[#path]
			local eu, ev = last % r.W + 0.5, last // r.W + 0.5
			local au, av = su + (eu - su) * 0.2, sv + (ev - sv) * 0.2
			local k = 1 - math.exp(-FrameClock.dt(dt) * 5)
			f.u += (au - f.u) * k
			f.v += (av - f.v) * k
			local rig = r.rig
			local fx, fy, fw, fh = frame_rect()
			local s = rig.scale
			local ax, ay = rig:anchor()
			rig.attract = false
			rig._focus_active = false
			rig._vel = Vector2.zero
			rig:look_at(f.u - (fx + fw / 2 - ax) / s, f.v - (fy + fh / 2 - ay) / s)
		end)
	)
end

--- Makes a solo match on the World (behind the black cover) and waits until it is ours. `cfg`: seed,
--- difficulty. Our nation: Director.NAME in Director.COLOR; no Stars, no report, no game over.
local function make_match(r: any, cfg: { [string]: any }): boolean
	local session = r.session
	local ready, joined = false, false
	local c1 = session.state_ready:Connect(function()
		ready = true
	end)
	local c2 = session.joined_owner:Connect(function()
		joined = true
	end)
	local lend = {}
	for _, k in Director.LEND do
		lend[k] = true
	end
	r.follow = nil
	r.cam_drive = nil
	r.unpause = false
	set_speed(r, 1)
	session:_leave_multiplayer_if_needed()
	session.difficulty = cfg.difficulty
	session.map_id = Director.MAP
	session.solo_lend = lend
	session:_start_local(1, {
		seed = cfg.seed,
		difficulty = cfg.difficulty,
		tribes = nil,
		solo_countdown_ticks = 2,
		max_humans = 1,
		time_limit_s = 0,
		map_id = Director.MAP,
		cards = true,
	}, Director.NAME)
	local t0 = os.clock()
	while not (ready and joined) and not stopped(r) and os.clock() - t0 < 45 do
		task.wait(0.05)
	end
	c1:Disconnect()
	c2:Disconnect()
	if stopped(r) then
		return false
	end
	if not (ready and joined) then
		warn("[Trailer] the match did not start")
		return false
	end
	set_speed(r, 0)
	local st = session.state
	local sim = session:local_sim()
	r.sim = sim
	r.st = st
	r.me = st.local_owner
	r.map = st.map
	r.W = st.map.W
	r.H = st.map.H
	r.rig = Main.world.rig
	r.Defs = core("Defs")
	-- nothing earned, nothing reported: the Stars tracker goes (Session._solo_report needs it)
	session._tracker = nil
	session._solo_reported = true
	-- the trailer's matches never end (a result screen would cover the shots)
	sim._check_victory = function() end
	-- our colour: the Sim's pick for us (at the spawn) is replaced by ours, sent to the mirror as the
	-- Sim sends any colour (OWNER_ADD)
	local c = Director.COLOR
	local rgba = math.floor(c.R * 255 + 0.5) * 16777216 + math.floor(c.G * 255 + 0.5) * 65536 + math.floor(c.B * 255 + 0.5) * 256 + 255
	local me = r.me
	local recolor = sim._recolor_human
	sim._recolor_human = function(self2: any, id: number, t: number)
		if id == me then
			self2:set_owner_color(id, rgba)
		else
			recolor(self2, id, t)
		end
	end
	-- the lent units, and gold for the build, the Arsenal and the nuke
	pcall(function()
		session:_apply_own_unlocks()
	end)
	sim.o_gold[me] = Director.GOLD
	-- no head shot of the account beside our nation's name (a public video)
	pcall(function()
		local eq = session.inventory.equipped or {}
		st:set_cosmetics({ [me] = { skin = eq.skin, flag = eq.flag } }, true)
	end)
	-- where we start
	local hu, hv = Director.HOME.X, Director.HOME.Y
	r.home = nearest(r, hu, hv, function(t)
		return r.map:is_land(t) and r.map:is_contestable(t) and owner_of(r, t) == 0 and not r.map:is_coastal(t)
	end, 40)
	return true
end

--- 3, 2, 1 on the black (the music is loaded by then).
local function countdown(r: any): boolean
	local ov = r.overlay
	local music = r.music
	local t1 = os.clock()
	while not music.IsLoaded and not stopped(r) and os.clock() - t1 < 20 do
		task.wait(0.05)
	end
	for i = 3, 1, -1 do
		ov.note.Text = tostring(i)
		task.wait(1)
		if stopped(r) then
			return false
		end
	end
	ov.note.Text = ""
	return true
end

--- The music from trailer time `from_t` (s), and the run's clock: the music's own position once it plays
--- (no drift over the part).
local function start_music(r: any, from_t: number)
	local music = r.music
	if r.film_live then
		-- (a Studio film: the clock is film time; the edit lays the music under the cut)
		r.clock = clock_from(from_t)
		return
	end
	music.TimePosition = Director.MUSIC_FROM + from_t
	music:Play()
	local wall0 = os.clock() - from_t
	r.clock = function(): number
		local t = os.clock() - wall0
		if music.IsPlaying then
			local mt = music.TimePosition - Director.MUSIC_FROM
			if math.abs(mt - t) > 0.12 then
				wall0 = os.clock() - mt
				t = mt
			end
		end
		return t
	end
end

--- The main part's match: close on our start, the map painted.
local function prepare_main(r: any): boolean
	if not make_match(r, { seed = Director.SEED, difficulty = Director.DIFFICULTY }) then
		return false
	end
	-- (no war card moment of its own: the card shot deals its hand itself)
	r.sim.card_every = 1e9
	look(r, Director.HOME.X, Director.HOME.Y, Director.OPEN_TILES, 0)
	task.wait(1.0)
	return countdown(r)
end

--- A finished silo of ours with a missile loaded (what a MIRV launches from).
local function silo_ready(r: any): boolean
	local sim, Defs = r.sim, r.Defs
	local Rules = core("Rules")
	local kind = Defs.nuke_kind_from_name(Director.HOOK_KIND)
	local reload = Rules.RELOAD_TICKS[Rules.NUKE_LAUNCHER[kind]]
	for _, st in sim:structs_of(r.me, Defs.S_SILO) do
		if st.active and sim:ready_missiles(st, reload) > 0 then
			return true
		end
	end
	return false
end

--- Whether owner `o`'s colour reads apart from ours (Director.COLOR) at a glance: not a red, pink or
--- salmon (a hue within 30 degrees of ours, unless washed out).
local function contrasts(r: any, o: number, green: boolean?): boolean
	local c = r.sim.o_color[o] or 0
	local col = Color3.fromRGB(c // 16777216 % 256, c // 65536 % 256, c // 256 % 256)
	local h, s = col:ToHSV()
	if green then
		-- (green to teal, saturated: the strongest contrast with our red)
		return h >= 75 / 360 and h <= 200 / 360 and s >= 0.25
	end
	local h0 = Director.COLOR:ToHSV()
	local d = math.abs(h - h0)
	d = math.min(d, 1 - d)
	return d >= 30 / 360 or s < 0.2
end

--- The nation (not a tribe) we share the longest border with, one whose colour reads apart from ours
--- first: its id, the front's middle (u, v) and its own middle (u, v); nil when nobody borders us.
local function front_target(r: any): (number?, number, number, number, number)
	local sim, Defs = r.sim, r.Defs
	local target, tinfo, bn = 0, nil, 0
	for pass = 1, 2 do
		for o, e in border_owners(r) do
			if o ~= 0 and sim.o_kind[o] ~= Defs.KIND_TRIBE and e.n > bn and (pass == 2 or contrasts(r, o)) then
				target, tinfo, bn = o, e, e.n
			end
		end
		if target ~= 0 then
			break
		end
	end
	if target == 0 or tinfo == nil then
		return nil, 0, 0, 0, 0
	end
	local n = math.max(sim.o_tiles[target], 1)
	return target, tinfo.u / tinfo.n, tinfo.v / tinfo.n, sim.o_cx[target] / n, sim.o_cy[target] / n
end

--- The camera straight to map point (u, v) at `scale` px a tile, the frame's middle on it (the run's
--- per-frame drives: the hook's push, the time-lapse's pull-back).
local function place(r: any, u: number, v: number, scale: number)
	local rig = r.rig
	local fx, fy, fw, fh = frame_rect()
	local ax, ay = rig:anchor()
	rig.attract = false
	rig._focus_active = false
	rig._vel = Vector2.zero
	rig:set_scale_immediate(scale)
	rig:look_at(u - (fx + fw / 2 - ax) / scale, v - (fy + fh / 2 - ay) / scale)
end

--- 2. THE STORY: the Campaign's full-screen stage over the paused main match, widened to the frame
--- (StoryScene.STAGE_W, this segment only); settled behind the cover on the step before STORY_STEP, the
--- cover lifts, STORY_LEAD s later STORY_STEP starts (the boss's line types over his arrows), held
--- STORY_HOLD s, then black.
local function play_story(r: any): boolean
	local ov = r.overlay
	local story = r.ui.story
	if story == nil then
		return true
	end
	local StoryScene = ui_mod("StoryScene")
	local _, _, fw = frame_rect()
	local sc = math.max(tonumber(ov.T.scale) or 1, 0.01)
	local old_w = StoryScene.STAGE_W
	table.insert(r.patched, { StoryScene, "STAGE_W", old_w })
	StoryScene.STAGE_W = math.floor(fw / sc - 24)
	ov:cover_to(0, 0)
	ov.note.Text = ""
	local ok = false
	pcall(function()
		local scene = data("Campaign").scene(Director.STORY_SCENE)
		if scene ~= nil and story:play(scene) then
			ok = true
			if Director.STORY_STEP > 2 then
				story:jump(Director.STORY_STEP - 1)
			end
		end
	end)
	if not ok then
		StoryScene.STAGE_W = old_w
		warn("[Trailer] the story scene did not open")
		return true
	end
	r.unpause = true
	task.wait(1.8)
	if stopped(r) then
		return false
	end
	film_on(r)
	r.clock = clock_from(0)
	ov:cover_to(1, 0)
	r.phase = "story"
	if not at(r, Director.STORY_LEAD) then
		return false
	end
	pcall(function()
		-- (a line still typing shows whole on the first press: then the next one)
		if not story._whole then
			story:advance()
		end
		story:advance()
	end)
	if not at(r, Director.STORY_LEAD + Director.STORY_HOLD) then
		return false
	end
	ov:cover_to(0, 0)
	r.phase = nil
	film_off(r)
	pcall(function()
		story:close_now()
	end)
	StoryScene.STAGE_W = old_w
	return true
end

--- The world part's match: we spawn at home, then our seat is the game's own smart bot (Sim o_ai /
--- o_bot / o_skill, as a bot player is) and the match runs as fast as the PC allows until we hold
--- WORLD_SHARE of the land. Everything in it is the real game: nothing is painted.
local function prepare_late(r: any): boolean
	local ov = r.overlay
	local session = r.session
	ov:clear_card()
	ov:cover_to(0, 0)
	ov.note.Text = "Playing the late game..."
	if not make_match(r, { seed = Director.WORLD_SEED, difficulty = Director.WORLD_DIFFICULTY }) then
		return false
	end
	local sim, me, Defs = r.sim, r.me, r.Defs
	-- (no war card moments: the picker and its "Time ran out" notice would show over the shots)
	sim.card_every = 1e9
	send(r, { type = "spawn", tile = r.home })
	set_speed(r, 4)
	local t0 = os.clock()
	while sim.phase ~= Defs.PHASE_PLAYING and not stopped(r) and os.clock() - t0 < 30 do
		task.wait(0.1)
	end
	if stopped(r) then
		return false
	end
	local Sim = core("Sim")
	sim.o_ai[me] = 1
	sim.o_bot[me] = 1
	sim.o_skill[me] = Sim.SMART_SKILL
	session.step_budget_s, session.step_budget_behind_s = 0.05, 0.05
	set_speed(r, Director.WORLD_FF_SPEED)
	local land = math.max(r.map.contestable_count or r.map.land_count, 1)
	local share = 0
	t0 = os.clock()
	while not stopped(r) and os.clock() - t0 < Director.WORLD_FF_LIMIT do
		share = sim.o_tiles[me] / land
		ov.note.Text = string.format("Playing the late game: %d%% of %d%%  (%d s)", math.floor(share * 100), math.floor(Director.WORLD_SHARE * 100), os.clock() - t0)
		if share >= Director.WORLD_SHARE then
			break
		end
		task.wait(0.25)
	end
	if stopped(r) then
		return false
	end
	-- the hook's launcher: a finished silo with a missile loaded (the bot may have none: one is built,
	-- the match fast until it stands)
	if not silo_ready(r) then
		ov.note.Text = "Building a silo for the hook..."
		local cu, cv = my_centre(r)
		local t = build_spot(r, cu, cv, false, 6)
		if t >= 0 then
			send(r, { type = "build", kind = "silo", tile = t })
		end
		set_speed(r, 40)
		t0 = os.clock()
		while not stopped(r) and not silo_ready(r) and os.clock() - t0 < 25 do
			task.wait(0.1)
		end
	end
	if stopped(r) then
		return false
	end
	ov.note.Text = ""
	set_speed(r, 1)
	session.step_budget_s, session.step_budget_behind_s = r.budget_play[1], r.budget_play[2]
	return true
end

--- 3. THE LATE SEGMENT, after prepare_late: (a) the HOOK: our MIRV on the biggest nation we border,
--- framed whole; it flies fast behind the cover and the cover lifts 0.3 s before it splits; the camera
--- pushes in slowly; (b) TL_AT s after the lift the TIME-LAPSE: the bot plays on at TL_SPEED for TL_WALL
--- s while the camera eases from a close front out to the whole world (log-scale zoom, smootherstep);
--- (c) the END CARD over the whole world at CARD_SPEED for CARD_HOLD s; then black and back to the title.
local function play_late(r: any)
	local ov = r.overlay
	local session = r.session
	local sim, me, Defs, W = r.sim, r.me, r.Defs, r.W
	local rig = r.rig
	local _, _, fw = frame_rect()
	local N_MIRV = Defs.nuke_kind_from_name(Director.HOOK_KIND)

	-- (a) the hook's target: the biggest nation we border whose colour reads apart from ours (else the
	-- biggest we border, else the biggest anywhere), framed whole
	local best, bt = 0, 0
	local borders = border_owners(r)
	for pass = 1, 3 do
		for o in borders do
			if
				o ~= 0
				and sim.o_kind[o] ~= Defs.KIND_TRIBE
				and sim.o_tiles[o] > bt
				and not sim:allied(me, o)
				and (pass == 3 or contrasts(r, o, pass == 1))
			then
				best, bt = o, sim.o_tiles[o]
			end
		end
		if best ~= 0 then
			break
		end
	end
	if best == 0 then
		for o = 1, sim.owner_total do
			if o ~= me and sim.o_alive[o] == 1 and sim.o_kind[o] ~= Defs.KIND_TRIBE and sim.o_tiles[o] > bt then
				best, bt = o, sim.o_tiles[o]
			end
		end
	end
	local us, vs = {}, {}
	for k = 0, r.map.land_count - 1, 5 do
		local t = r.map:land_tile(k)
		if owner_of(r, t) == best then
			table.insert(us, t % W)
			table.insert(vs, t // W)
		end
	end
	local cu, cv = my_centre(r)
	local tiles = 400
	if #us > 0 then
		table.sort(us)
		table.sort(vs)
		local function pct(list: { number }, q: number): number
			return list[math.clamp(math.floor(#list * q) + 1, 1, #list)]
		end
		local u0, u1, v0, v1 = pct(us, 0.04), pct(us, 0.96), pct(vs, 0.04), pct(vs, 0.96)
		cu, cv = (u0 + u1) / 2, (v0 + v1) / 2
		tiles = math.clamp(math.max(u1 - u0, (v1 - v0) * 16 / 9) / Director.HOOK_FILL, Director.HOOK_TILES[1], Director.HOOK_TILES[2])
	end
	local aim = nearest(r, cu, cv, function(t)
		return owner_of(r, t) == best
	end, 200)
	local s0 = rig:clamp_scale(fw / tiles)
	local s1 = rig:clamp_scale(fw / (tiles * Director.HOOK_PUSH))
	place(r, cu, cv, s0)
	-- the launch, behind the cover: fast while it flies, real time for its last two seconds
	apply_now(r, function(s)
		s.o_gold[me] = math.max(s.o_gold[me], 400e6)
	end)
	local mirv = nil
	if aim >= 0 then
		set_speed(r, 1)
		send(r, { type = "nuke", kind = Director.HOOK_KIND, tile = aim })
		local t0 = os.clock()
		while mirv == nil and not stopped(r) and os.clock() - t0 < 3 do
			for _, n in sim.nukes do
				if n.kind == N_MIRV and n.owner == me and not n.dead then
					mirv = n
				end
			end
			if mirv == nil then
				RunService.RenderStepped:Wait()
			end
		end
	end
	if mirv == nil then
		warn("[Trailer] the hook's MIRV did not launch")
	else
		-- (fast while it flies, real time from 2 s before it splits; the cover lifts just before its first
		-- warhead lands: the fan of warheads in the air, then the blasts)
		set_speed(r, 5)
		local t0 = os.clock()
		while not stopped(r) and os.clock() - t0 < 60 do
			local left = mirv.launch_tick + mirv.flight - sim.tick
			if left <= 22 then
				set_speed(r, 1)
			end
			if left <= 0 then
				local first = math.huge
				for _, n in sim.nukes do
					if n.kind == Defs.N_WARHEAD and n.owner == me and not n.dead then
						first = math.min(first, n.launch_tick + n.flight - sim.tick)
					end
				end
				if first <= Director.HOOK_LIFT_TICKS or left < -40 then
					break
				end
			end
			RunService.RenderStepped:Wait()
		end
	end
	if stopped(r) then
		return
	end
	set_speed(r, 1)
	film_on(r)
	r.clock = clock_from(0)
	r.cam_drive = function()
		local k = math.clamp(r.clock() / Director.TL_AT, 0, 1)
		local e = k * k * (3 - 2 * k)
		place(r, cu, cv, math.exp(math.log(s0) + (math.log(s1) - math.log(s0)) * e))
	end
	ov:cover_to(1, 0)
	r.phase = "hook"
	if not at(r, Director.TL_AT) then
		return
	end

	-- (b) the time-lapse
	r.phase = "timelapse"
	-- (the wide shots: ships, plates, rails and rings off; put back by finish)
	local layers = Main.world ~= nil and Main.world.layers or nil
	for _, name in Director.TL_HIDE do
		local layer = layers ~= nil and layers[name] or nil
		local root = layer ~= nil and rawget(layer, "root") or nil
		if root ~= nil and typeof(root) == "Instance" and root:IsA("GuiObject") then
			table.insert(r.patched, { root, "Visible", root.Visible })
			root.Visible = false
		end
	end
	if r.film_live then
		-- (a Studio film: a drawn frame is TL_N frames of film time, the edit takes each once)
		r.film_step = Director.TL_N / Director.FILM_FPS
	else
		session.step_budget_s, session.step_budget_behind_s = Director.TL_BUDGET[1], Director.TL_BUDGET[2]
	end
	set_speed(r, Director.TL_SPEED)
	local tgt, _, _, tu, tv = front_target(r)
	local fu, fv = my_centre(r)
	if tgt ~= nil then
		-- (our border tile next to that rival nearest its middle: both colours in the first frame)
		local best_t = front_tile(r, tgt, tu, tv)
		if best_t >= 0 then
			local bu, bv = best_t % W, best_t // W
			fu, fv = bu + (tu - bu) * 0.2, bv + (tv - bv) * 0.2
		end
	end
	local a0 = rig:clamp_scale(fw / Director.TL_OPEN)
	local a1 = rig:clamp_scale(fw / W)
	local wu, wv = W * 0.5, r.H * 0.47
	local t_tl = r.clock()
	r.cam_drive = function()
		local k = math.clamp((r.clock() - t_tl) / Director.TL_EASE, 0, 1)
		local e = k * k * k * (k * (k * 6 - 15) + 10)
		place(r, fu + (wu - fu) * e, fv + (wv - fv) * e, math.exp(math.log(a0) + (math.log(a1) - math.log(a0)) * e))
	end
	if not at(r, Director.TL_AT + Director.TL_WALL - 0.001) then
		return
	end

	-- (c) the end card
	r.phase = "card"
	set_speed(r, Director.CARD_SPEED)
	if r.film_live then
		r.film_step = 1 / Director.FILM_FPS
	else
		session.step_budget_s, session.step_budget_behind_s = r.budget_play[1], r.budget_play[2]
	end
	ov:end_card()
	if not at(r, Director.TL_AT + Director.TL_WALL + Director.CARD_HOLD) then
		return
	end
	r.phase = nil
	r.cam_drive = nil
	ov:cover_to(0, 0.5)
	task.wait(0.7)
	finish(r, true)
end

local function start()
	if run ~= nil then
		return
	end
	local ui = Main.ui
	if ui == nil or ui.ctx == nil or ui.root == nil or Main.session == nil or Main.world == nil or Main.world.rig == nil then
		warn("[Trailer] the game is not ready yet")
		return
	end
	local r = {
		session = Main.session,
		ui = ui,
		dead = false,
		speed = 1,
	}
	run = r
	r.overlay = Overlay.new(ui)
	task.spawn(function()
		local ok, err = pcall(function()
			setup(r)
			-- (Studio: the CLIENT workspace attribute CEC_TRAILER_PART = "main" / "story" / "late" records
			-- that segment only)
			local part = if RunService:IsStudio() then workspace:GetAttribute("CEC_TRAILER_PART") else nil
			if part == "world" then
				part = "late"
			end
			-- 1. the main segment, on the music's clock
			if part == nil or part == "main" then
				if not prepare_main(r) then
					finish(r, true)
					return
				end
				film_on(r)
				start_music(r, 0)
				r.overlay:cover_to(1, 0)
				if not play_main(r) then
					return
				end
				film_off(r)
				r.music:Stop()
			end
			-- 2. the story
			if part == nil or part == "story" then
				if not play_story(r) then
					return
				end
			end
			-- 3. the late game: the hook, the time-lapse, the end card
			if part == nil or part == "late" then
				if not prepare_late(r) then
					finish(r, true)
					return
				end
				play_late(r)
			else
				finish(r, true)
			end
		end)
		if not ok then
			warn("[Trailer] " .. tostring(err))
			finish(r, true)
		end
	end)
end

function Director.stop()
	local r = run
	if r ~= nil then
		finish(r, true)
	end
end

function Director.toggle()
	if run ~= nil then
		Director.stop()
	else
		start()
	end
end

function Director.running(): boolean
	return run ~= nil
end

local function allowed(): boolean
	if RunService:IsStudio() then
		return true
	end
	if Director.OWNER_IDS[player.UserId] then
		return true
	end
	local ok, rank = pcall(function()
		return player:GetRankInGroup(Director.GROUP_ID)
	end)
	return ok and type(rank) == "number" and rank >= Director.GROUP_RANK
end

--- Main calls this once the UI is up. The key is bound only for those allowed.
function Director.bind(main: any)
	Main = main
	task.spawn(function()
		if not allowed() then
			return
		end
		ContextActionService:BindAction("CecTrailer", function(_name, state, _input)
			if state ~= Enum.UserInputState.Begin or GuiService.MenuIsOpen then
				return Enum.ContextActionResult.Pass
			end
			if UserInputService:GetFocusedTextBox() ~= nil then
				return Enum.ContextActionResult.Pass
			end
			Director.toggle()
			return Enum.ContextActionResult.Sink
		end, false, Director.HOTKEY)
		-- (Studio tests: the workspace attribute starts it, as the key would)
		if RunService:IsStudio() then
			workspace:GetAttributeChangedSignal(Director.STUDIO_ATTR):Connect(function()
				if workspace:GetAttribute(Director.STUDIO_ATTR) == true then
					workspace:SetAttribute(Director.STUDIO_ATTR, nil)
					Director.toggle()
				end
			end)
		end
	end)
end

return Director
