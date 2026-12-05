--!nonstrict
-- The story stage (this fork: story): every scene of Data/Campaign plays here, over the whole screen and
-- above every window: the prologue, a mission's intro / outro / fail lines, the epilogue and the two
-- endings. What is on it:
--   * the header: what the scene is ("Act II  |  Mission 5", the title, the place), one dot a step
--     (the step on screen is the long gold one) and Skip;
--   * the map board (UI/StoryBoard; UI/StoryStage works out what it shows): the scene's map on a war
--     table, panned and zoomed to every step's `stage`, its marks, arrows, zones and effects. On a
--     desktop it fills the middle of the screen (about two thirds of it); on a phone it lies behind
--     everything, edge to edge;
--   * on a mission's intro, the motive strip at the board's top: "Why we fight" (Level.why) and
--     "Your goal" (Level.goal_line);
--   * a step with `dossier`: that character's file card (UI/StoryDossier) slides in over the board's
--     right side (the map moves left to make room) and stays while they keep talking;
--   * the dialogue strip at the bottom: the speaker's name in their colour, their role, the line
--     typed out, then a breathing "tap to continue". Nothing on the stage says whose side anybody is
--     on (the owner, 2026-12-04: no "bad guy" labels, the player works it out). On a desktop the
--     speakers stand at the strip's ends as busts, placed like a conversation, not by side (the
--     player on the left; somebody already on screen keeps their end; a newcomer takes the end the
--     last speaker is not at; the last one at the other end stays, dimmed); on a phone their head
--     sits in the strip. A narrator's line has nobody: the words centred, in italics, on a quieter
--     strip;
--   * a title card: a dark veil over the board, the title in gold, its line;
--   * a choice (the epilogue's last step): the prompt in the strip, two big buttons over the board.
--     Picking one records the ending in the [ui] setting `story_endings` (UI/StoryStage) and plays
--     the ending's scene; the scene's `on_done` runs after that one.
-- A press anywhere (or Space / Enter / gamepad A) first shows the whole line, then moves on; a choice
-- moves on only by its buttons (or keys 1 / 2, gamepad X / Y). Skip ends the scene at once. Nothing
-- else closes it and nothing under it gets a press: its scrim is a W.Shade. A press cannot do two jobs
-- (PRESS_GAP_S), and the press that opened the scene does not advance it (QUIET_S).
-- Portraits come from UI/StoryCast (the real busts, or its plates while there are none).
--
--   StoryScene.new(ctx)
--   :play(scene, on_done?) -> played   scene = Data/Campaign Scene. `on_done` runs exactly once: at the
--                                      end, on Skip, or at once when the scene has no step to show (then
--                                      `played` is false); after a choice, at the end of the ending's
--                                      scene. A scene started from inside `on_done` follows without the
--                                      screen fading in between. Started while another plays: that one
--                                      ends first (its on_done runs).
--   :play_ending(id, on_done?) -> played   ending `id`'s scene (the Campaign window's replay)
--   :advance()                         what one press does (no guards: the dev command uses it)
--   :skip(forced?)                     ends the scene now (forced: by the game, not the player's Skip:
--                                      no "scene_skip" report)
--   :close_now()                       the stage off the screen at once, whatever it shows (dev)
--   :jump(n)                           straight to step n, the board drawn at once (dev)
--   :choose(k) -> ok                   option k of the choice on screen (its button, a key, the dev)
--   :status() -> string                "epilogue 13/13 choice whole | world z2.8 marks=1 ..." (dev)
--   .is_open, .scene_id
--   :apply_layout()
--   .opened, .closed (Signals)         the screen got the scene / is free again (not fired between two
--                                      scenes that follow each other, nor between a choice and its ending)
--   .ending_seen (Signal(id))          a choice recorded ending `id`
--   analytics ("campaign" report, server/Analytics.CAMPAIGN, once each): scene_done (played to its end
--   or its choice made, scene id), scene_skip (the player's Skip), ending ("ending_good" / "ending_bad")
--   StoryScene.usable_steps(scene)     = StoryStage.steps

local UITheme = require("./UITheme")
local W = require("./Widgets")
local GlassPanel = require("./GlassPanel")
local UICtx = require("./UICtx")
local StoryCast = require("./StoryCast")
local StoryStage = require("./StoryStage")
local StoryBoard = require("./StoryBoard")
local StoryDossier = require("./StoryDossier")
local Signal = UITheme.core("Signal")
local Data = UICtx.data("Campaign")

local IS_ROBLOX = typeof(game) == "Instance"

local StoryScene = W.class(W.Control)

--- Characters a second of a typed line.
StoryScene.CHARS_PER_S = 50.0
--- A new speaker's slide in from their edge, the file card's slide, a title card's fade (seconds).
StoryScene.SLIDE_S = 0.32
StoryScene.DOSSIER_S = 0.38
StoryScene.CARD_FADE_S = 0.9
--- The stage fading in from nothing (seconds).
StoryScene.ENTER_S = 0.25
--- No press counts this long after the scene opened, nor this soon after the last one that counted.
StoryScene.QUIET_S = 0.25
StoryScene.PRESS_GAP_S = 0.12
--- The scrim's darkness over the live game (desktop: the board is the light thing on screen).
StoryScene.SCRIM_A = 0.97
--- The stage at its widest (board and strip, logical px), the header's height, the board's frame.
StoryScene.STAGE_W = 1240.0
StoryScene.HEAD_H = 52.0
StoryScene.HEAD_H_COMPACT = 40.0
StoryScene.BEZEL = 8.0
--- The line's type (desktop, phone; never under the floors) and the strip's rows of room.
StoryScene.FONT = 18
StoryScene.FONT_COMPACT = 14
StoryScene.FONT_MIN = 14
StoryScene.FONT_MIN_COMPACT = 12
StoryScene.LINES = 3
StoryScene.LINES_COMPACT = 2
StoryScene.LEADING = 1.12
--- A bust (desktop): its share of the screen's height, the least and most that gives.
StoryScene.BUST_SHARE = 0.3
StoryScene.BUST_MIN = 170
StoryScene.BUST_MAX = 250
--- The head in a phone's strip, and the most of the screen's height a phone's strip takes.
StoryScene.FACE_COMPACT = 40
StoryScene.STRIP_SHARE_COMPACT = 0.25
--- A desktop strip's side padding: a bust stands BUST_INSET inside the strip's edge and covers this
--- share of its size from there, and the words start BUST_GAP past it; with no bust on that side,
--- PAD_SIDE. (2026-12-05, the owner: "the viewport of the character is phasing through that little
--- line": a bust used to stand 0.1 of itself OUTSIDE the strip, so the strip's edge ran down through
--- its faded lower half. Now the whole bust is inside the strip and no edge crosses it.)
StoryScene.BUST_INSET = 8.0
StoryScene.BUST_COVER = 0.94
StoryScene.BUST_GAP = 14.0
StoryScene.PAD_SIDE = 26.0
--- The file card's width (desktop; a phone's: a wide card, who on the left and the facts on the right,
--- so that it fits between the header and the strip, in the screen's right half (its left edge no
--- further left than DOSSIER_SHARE_COMPACT of the screen: the map's left half stays in view), between
--- its least and its widest), its portrait on a phone, the motive strip's widest.
StoryScene.DOSSIER_W = 380.0
StoryScene.DOSSIER_W_COMPACT = 440.0
StoryScene.DOSSIER_W_MIN_COMPACT = 340.0
StoryScene.DOSSIER_SHARE_COMPACT = 0.5
StoryScene.DOSSIER_FACE_COMPACT = 40
StoryScene.MOTIVE_W = 760.0

StoryScene.usable_steps = StoryStage.steps

local function lerp(a: number, b: number, k: number): number
	return a + (b - a) * k
end

function StoryScene.new(c: any)
	local self = setmetatable({}, StoryScene.__mt)
	W.Control._init(self)
	local T = UITheme
	self.ctx = c
	self.name = "StoryScene"
	self.is_open = false
	self.scene_id = nil :: string?
	self.opened = Signal.new()
	self.closed = Signal.new()
	self.ending_seen = Signal.new()
	--- the scene's steps, the one on screen (0: none yet), its kind, what runs at the end, what the
	--- scene is (StoryStage.scene_info) and the board's state after the step on screen
	self._steps = {} :: { any }
	self._at = 0
	self._kind = ""
	self._after = nil :: (() -> ())?
	self._info = StoryStage.scene_info(Data, nil)
	self._state = StoryStage.initial(nil)
	--- the line on screen: its length, how much of it shows, whether all of it does (a title card:
	--- whether its fade is done)
	self._total = 0
	self._typed = 0.0
	self._whole = true
	self._card_t = 0.0
	self._pulse_t = 0.0
	--- seconds since the scene opened, and since the last press that counted
	self._open_t = 0.0
	self._press_t = 1.0
	--- counts the scenes played (a fade-out of an older one does nothing), the fade-out, whether it runs
	self._serial = 0
	self._fade = nil :: any
	self._closing = false
	--- the file card: whose, its node, how far in it is (0..1), whether it is wanted
	self._dos_id = nil :: string?
	self._dos_node = nil :: any
	self._dos_k = 0.0
	self._dos_on = false
	--- the motive strip has words (a mission's intro); a phone hides it while the file card is in
	self._motive_has = false
	--- layout (apply_layout): the rects every moving piece needs
	self._L = {
		compact = false,
		box = { 0.0, 0.0, 0.0, 0.0 },
		bust = 0,
		stage_w = 800.0,
		pad_v = 14.0,
		dos_x = 0.0,
		dos_y = 0.0,
		dos_w = StoryScene.DOSSIER_W,
		dos_compact = false,
		dos_wide = false,
		room = { l = 0.0, t = 0.0, r = 0.0, b = 0.0 },
		t_bare = 0.0, -- (a phone: the board's top room without the motive strip)
		dos_room = 0.0,
		head_row = 22.0,
		rows_h = 60.0,
	}
	self._text_w = 600.0
	self:set_anchors_and_offsets_preset(W.PRESET_FULL_RECT)
	self:set_mouse_filter(W.MOUSE_STOP)
	self:set_visible(false)

	-- the scrim: the live game, dark. It takes every press, so nothing under the scene gets one
	-- (W.Shade: a button. A Frame, Active or not, lets a press through to a button drawn under it.)
	local scrim = (W.Shade or W.ColorRect).new(T.rgba(0.039, 0.059, 0.078, StoryScene.SCRIM_A))
	scrim:set_anchors_and_offsets_preset(W.PRESET_FULL_RECT)
	scrim:set_mouse_filter(W.MOUSE_STOP)
	self._scrim = scrim
	self:add_child(scrim)
	-- (a press reaches the scrim and this node both: the gap between presses makes it count once)
	local function on_press(e: any)
		if not self.is_open or not e.pressed or e.button ~= 1 then
			return
		end
		if self:_on_own_button(e.global_position) then
			return -- (Skip's or a choice's own press)
		end
		self:_on_press()
	end
	scrim.gui_input:Connect(on_press)
	self.gui_input:Connect(on_press)

	-- the map board
	local board = StoryBoard.new(c)
	self._board = board
	self:add_child(board)

	-- the header's bar: a console panel (a phone's lies on the board, a full-width band)
	local head_bg = GlassPanel.new(0.0, 0.0, T.R_LG, true, 0)
	head_bg.name = "StoryHeader"
	head_bg:set_mouse_filter(W.MOUSE_IGNORE)
	head_bg:set_tint(T.c(T.WINDOW, 0.96))
	head_bg:set_visible(false)
	self._head_bg = head_bg
	self:add_child(head_bg)

	-- the motive strip (a mission's intro)
	local motive = GlassPanel.new(14.0, 10.0, T.R_MD, true, 18)
	motive.name = "StoryMotive"
	motive:set_mouse_filter(W.MOUSE_IGNORE)
	motive:set_tint(T.c(T.WINDOW, 0.96))
	local mh = T.hbox(14)
	motive:add_child(mh)
	local why_col = T.vbox(2)
	self._why_cap = T.caption("Why we fight", 11, T.AMBER)
	why_col:add_child(self._why_cap)
	self._why = T.label("", 15, 700, T.TEXT)
	self._why:set_autowrap(true)
	why_col:add_child(self._why)
	mh:add_child(why_col)
	self._why_col = why_col
	self._motive_rule = T.vdivider(36)
	self._motive_rule.size_flags_vertical = W.EXPAND_FILL
	mh:add_child(self._motive_rule)
	local goal_col = T.vbox(2)
	self._goal_cap = T.caption("Your goal", 11, T.GREEN)
	goal_col:add_child(self._goal_cap)
	self._goal = T.label("", 14, 700, T.TEXT)
	self._goal:set_autowrap(true)
	goal_col:add_child(self._goal)
	mh:add_child(goal_col)
	self._goal_col = goal_col
	motive:set_visible(false)
	self._motive = motive
	self:add_child(motive)

	-- the file cards slide in here
	local dos_host = W.Control.new()
	dos_host:set_mouse_filter(W.MOUSE_IGNORE)
	dos_host:set_anchors_and_offsets_preset(W.PRESET_FULL_RECT)
	self._dos_host = dos_host
	self:add_child(dos_host)

	-- the dialogue strip
	local box = GlassPanel.new(22.0, 14.0, T.R_LG, true, 26)
	box.name = "StoryBox"
	box:set_mouse_filter(W.MOUSE_IGNORE)
	box:set_tint(T.c(T.WINDOW, 0.97))
	self._box = box
	local bh = T.hbox(10)
	self._box_h = bh
	box:add_child(bh)
	-- (a phone: the speaker's head, in a holder that keeps its room when nobody speaks)
	local holder = W.Control.new()
	holder:set_mouse_filter(W.MOUSE_IGNORE)
	holder.size_flags_vertical = W.SHRINK_CENTER
	self._face_holder = holder
	local face = StoryCast.portrait(StoryScene.FACE_COMPACT)
	face:set_mouse_filter(W.MOUSE_IGNORE)
	holder:add_child(face)
	self._face = face
	bh:add_child(holder)
	local v = T.vbox(6)
	v.size_flags_horizontal = W.EXPAND_FILL
	self._box_v = v
	bh:add_child(v)
	local head = T.hbox(8)
	self._head = head
	self._name = T.label("", 18, 800, T.TEXT, 1)
	self._name.size_flags_vertical = W.SHRINK_CENTER
	head:add_child(self._name)
	self._role = T.caption("", 11, T.TEXT_2)
	self._role.size_flags_vertical = W.SHRINK_CENTER
	head:add_child(self._role)
	v:add_child(head)
	-- (the line is a plain TextLabel: MaxVisibleGraphemes types it out without a word ever moving)
	local host = W.Control.new()
	host:set_mouse_filter(W.MOUSE_IGNORE)
	self._line_host = host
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
	host:_part(line, "TextTransparency", 1.0)
	self._line = line
	self._font_say = T.font(500)
	self._font_narr = T.font(500)
	self._font_choice = T.display(700)
	if IS_ROBLOX then
		-- (a narrator speaks in italics: the body face's own, Roboto Medium)
		local ok, f = pcall(Font.new, T.BODY_FAMILY, Enum.FontWeight.Medium, Enum.FontStyle.Italic)
		if ok and f ~= nil then
			self._font_narr = f
		end
	end
	local foot = T.hbox(8)
	self._foot = foot
	local gap = W.Control.new()
	gap:set_mouse_filter(W.MOUSE_IGNORE)
	gap.size_flags_horizontal = W.EXPAND_FILL
	foot:add_child(gap)
	self._hint = T.label("Tap to continue", 11, 700, T.TEXT_2)
	self._hint.size_flags_vertical = W.SHRINK_CENTER
	foot:add_child(self._hint)
	v:add_child(foot)
	self:add_child(box)
	box:set_visible(false)

	-- the two who talk (desktop): a bust at each end of the strip, in front of it
	self._slots = {} :: { [string]: any }
	for _, side in { "left", "right" } do
		local p = StoryCast.portrait(StoryScene.BUST_MAX)
		p:set_mouse_filter(W.MOUSE_IGNORE)
		StoryCast.call(p, "set_flip", side == "right")
		p:set_visible(false)
		self:add_child(p)
		--- who: the cast id it shows; k: how far it has slid in (0..1); shown: on screen
		self._slots[side] = { node = p, side = side, who = nil, k = 0.0, shown = false }
	end

	-- a choice's buttons
	local choice = T.hbox(18)
	choice.name = "StoryChoice"
	choice:set_visible(false)
	self._choice = choice
	self._choice_btns = {} :: { any }
	self:add_child(choice)

	-- a title card: over everything but the header and Skip
	local card = W.Control.new()
	card.name = "StoryCard"
	card:set_anchors_and_offsets_preset(W.PRESET_FULL_RECT)
	card:set_mouse_filter(W.MOUSE_IGNORE)
	self._card = card
	local shade = W.ColorRect.new(T.rgba(0.039, 0.059, 0.078, 0.84))
	shade:set_anchors_and_offsets_preset(W.PRESET_FULL_RECT)
	shade:set_mouse_filter(W.MOUSE_IGNORE)
	card:add_child(shade)
	local cv = T.vbox(12)
	cv:set_anchors_and_offsets_preset(W.PRESET_CENTER)
	self._card_v = cv
	card:add_child(cv)
	self._card_title = T.label("", 46, 700, T.TEXT, 1)
	self._card_title:set_face("display")
	self._card_title:set_alignment(W.ALIGN_CENTER)
	self._card_title.size_flags_horizontal = W.SHRINK_CENTER
	cv:add_child(self._card_title)
	local rule = W.ColorRect.new(T.c(T.AMBER, 0.9))
	rule:set_mouse_filter(W.MOUSE_IGNORE)
	rule:set_min_size(Vector2.new(120, 2))
	rule.size_flags_horizontal = W.SHRINK_CENTER
	self._card_rule = rule
	cv:add_child(rule)
	self._card_text = T.label("", 22, 700, T.TEXT)
	self._card_text:set_alignment(W.ALIGN_CENTER)
	self._card_text:set_autowrap(true)
	self._card_text:set_min_size(Vector2.new(520, 0))
	cv:add_child(self._card_text)
	self._card_hint = T.label("Tap to continue", 11, 700, T.TEXT_3)
	self._card_hint:set_alignment(W.ALIGN_CENTER)
	self._card_hint.size_flags_horizontal = W.SHRINK_CENTER
	cv:add_child(self._card_hint)
	self:add_child(card)
	card:set_visible(false)

	-- the header: what the scene is, the steps' dots
	local hv = T.vbox(1)
	self._head_block = hv
	self._kicker = T.caption("", 12, T.AMBER)
	hv:add_child(self._kicker)
	local hrow = T.hbox(10)
	self._title_row = hrow
	self._title = T.label("", 20, 800, T.TEXT)
	self._title.size_flags_vertical = W.SHRINK_END
	hrow:add_child(self._title)
	self._place = T.label("", 13, 600, T.TEXT_2)
	self._place.size_flags_vertical = W.SHRINK_END
	hrow:add_child(self._place)
	hv:add_child(hrow)
	self:add_child(hv)
	local dots = W.Control.new()
	dots:set_mouse_filter(W.MOUSE_IGNORE)
	self._dots = dots
	self._dot_frames = {} :: { any }
	self:add_child(dots)

	-- Skip: always there, top right
	local skip = T.button("Skip", "GlassButton", "", 36.0)
	skip.name = "StorySkip"
	skip:set_font_size(13)
	skip:set_min_size(Vector2.new(78, 36))
	skip.anchor_left, skip.anchor_right = 1.0, 1.0
	skip.grow_horizontal = W.GROW_BEGIN
	skip.pressed:Connect(function()
		self:skip()
	end)
	self._skip_btn = skip
	self:add_child(skip)

	-- Space / Enter / gamepad A do what a press does; 1 / 2 / 3 (gamepad X / Y) pick a choice
	if IS_ROBLOX then
		local UIS = game:GetService("UserInputService")
		local PICK = {
			[Enum.KeyCode.One] = 1,
			[Enum.KeyCode.KeypadOne] = 1,
			[Enum.KeyCode.ButtonX] = 1,
			[Enum.KeyCode.Two] = 2,
			[Enum.KeyCode.KeypadTwo] = 2,
			[Enum.KeyCode.ButtonY] = 2,
			[Enum.KeyCode.Three] = 3,
			[Enum.KeyCode.KeypadThree] = 3,
		}
		self:_connect(UIS.InputBegan:Connect(function(io: InputObject, _gp: boolean)
			if not self.is_open then
				return
			end
			local k = io.KeyCode
			local pick = PICK[k]
			local go = k == Enum.KeyCode.Space or k == Enum.KeyCode.Return or k == Enum.KeyCode.KeypadEnter or k == Enum.KeyCode.ButtonA
			if pick == nil and not go then
				return
			end
			-- (not while the player types in the chat, nor under Roblox's own menu)
			if UIS:GetFocusedTextBox() ~= nil or self.ctx:pause_menu_open() then
				return
			end
			if go then
				self:_on_press()
			elseif self._kind == "choice" and self._whole and self._open_t >= StoryScene.QUIET_S then
				self:choose(pick)
			end
		end))
	end
	self:set_process(true)
	return self
end

-- ---------------------------------------------------------------------------------------------
-- Playing a scene
-- ---------------------------------------------------------------------------------------------

--- Plays `scene` (see the header).
function StoryScene.play(self, scene: any, on_done: (() -> ())?): boolean
	local steps = StoryStage.steps(scene)
	if #steps == 0 then
		if on_done ~= nil then
			W.guard("StoryScene on_done", on_done)
		end
		return false
	end
	-- a scene is on screen: it ends first (and so does one that its end starts, a few deep at most)
	local guard = 0
	while self.is_open and guard < 4 do
		guard += 1
		self:_finish()
	end
	self.is_open = true
	self._serial += 1
	if self._fade ~= nil then
		self._fade:kill()
		self._fade = nil
	end
	-- (a scene that follows another keeps the screen as it is: no second entrance)
	local entering = not self.visible or self._closing
	local from_hidden = not self.visible
	self._closing = false
	self.scene_id = if type(scene.id) == "string" then scene.id else nil
	self._steps = steps
	self._at = 0
	self._kind = ""
	self._after = on_done
	self._whole = true
	self._open_t = 0.0
	self._press_t = 1.0
	-- what the scene is: the header, the motive, the board's first map
	local info = StoryStage.scene_info(Data, scene)
	self._info = info
	self._state = StoryStage.initial(info.map)
	self._kicker:set_text(info.kicker)
	self._kicker:set_visible(info.kicker ~= "")
	self._title:set_text(info.title)
	self._place:set_text(info.place)
	self:_set_motive(info)
	self:_build_dots(#steps)
	for _, slot in self._slots do
		slot.who = nil
		slot.shown = false
		slot.k = 0.0
		StoryCast.call(slot.node, "set_talking", false)
		slot.node:set_visible(false)
	end
	self._talk_side = nil
	self:_drop_dossier()
	self:_clear_choice()
	self._box:set_visible(false)
	self._card:set_visible(false)
	self:set_visible(true)
	if from_hidden then
		self:set_modulate_a(0.0)
		W.fade(self, 1.0, StoryScene.ENTER_S)
	else
		self:set_modulate_a(1.0)
	end
	self:apply_layout()
	self._board:reset(info.map)
	self.ctx:sfx("open", -4.0)
	self:_show_step(1, true)
	if entering then
		self.opened:Fire()
	end
	return true
end

--- Ending `id`'s scene (Data/Campaign ENDINGS), or false (and `on_done` at once) when there is none.
function StoryScene.play_ending(self, id: string, on_done: (() -> ())?): boolean
	local scene = StoryStage.ending_scene(Data, id)
	if scene == nil then
		if on_done ~= nil then
			W.guard("StoryScene on_done", on_done)
		end
		return false
	end
	return self:play(scene, on_done)
end

--- Ends the scene now (the Skip button). `forced`: the game ends it (its match is gone), not the player.
--- (No scene open but the stage still on screen, a fade that did not finish: it goes at once.)
function StoryScene.skip(self, forced: boolean?)
	if not self.is_open then
		if self.visible then
			self:close_now()
		end
		return
	end
	self.ctx:sfx("close", -4.0)
	if not forced then
		self:_report("scene_skip", self.scene_id)
	end
	self:_finish()
end

--- What one press does: the line being typed shows whole; a whole line gives way to the next step,
--- and after the last one the scene ends. A choice waits for its buttons.
function StoryScene.advance(self)
	if not self.is_open then
		return
	end
	if not self._whole then
		self:_complete()
		return
	end
	if self._kind == "choice" then
		return
	end
	if self._at >= #self._steps then
		self:_report("scene_done", self.scene_id)
		self:_finish()
	else
		self:_show_step(self._at + 1)
	end
end

--- Straight to step `n` (1..), the board drawn at once as the steps before it leave it (dev).
function StoryScene.jump(self, n: number)
	if not self.is_open or #self._steps == 0 then
		return
	end
	local i = math.clamp(math.floor(tonumber(n) or 1), 1, #self._steps)
	self._state = StoryStage.state_at(self._steps, i - 1, self._info.map)
	self:_drop_dossier()
	self:_show_step(i, true, true)
end

--- Option `k` of the choice on screen: the ending is recorded, its scene plays, then the scene's
--- on_done. -> false when there is no such option on screen.
function StoryScene.choose(self, k: number): boolean
	if not self.is_open or self._kind ~= "choice" then
		return false
	end
	local step = self._steps[self._at]
	local opt = if step ~= nil and step.options ~= nil then step.options[math.floor(tonumber(k) or 0)] else nil
	if opt == nil then
		return false
	end
	local ctx = self.ctx
	local key = StoryStage.ENDINGS_KEY
	W.guard("StoryScene ending", function()
		ctx:set_setting(key, StoryStage.with_ending(ctx:setting(key, nil), opt.ending))
	end)
	self.ending_seen:Fire(opt.ending)
	self:_report("scene_done", self.scene_id)
	self:_report("ending", "ending_" .. tostring(opt.ending))
	ctx:sfx("confirm", -4.0)
	local scene = StoryStage.ending_scene(Data, opt.ending)
	if scene ~= nil then
		-- (the ending plays from inside this scene's end: the screen stays, on_done waits for it)
		local after = self._after
		self._after = function()
			self:play(scene, after)
		end
	end
	self:_finish()
	return true
end

--- A press, a tap or a key: counted once, and not in the scene's first moment.
function StoryScene._on_press(self)
	if not self.is_open then
		return
	end
	if self._open_t < StoryScene.QUIET_S or self._press_t < StoryScene.PRESS_GAP_S then
		return
	end
	self._press_t = 0.0
	self:advance()
end

--- Whether `p` (a press) is on Skip or a choice's button: those do their own job.
function StoryScene._on_own_button(self, p: Vector2?): boolean
	if p == nil then
		return false
	end
	if self._skip_btn:has_global_point(p) then
		return true
	end
	if self._choice.visible then
		for _, b in self._choice_btns do
			if b:has_global_point(p) then
				return true
			end
		end
	end
	return false
end

--- One "campaign" analytics event (server/Analytics.CAMPAIGN: scene_done, scene_skip, ending), sent once
--- when it happens: `id` is the scene id or "ending_good" / "ending_bad".
function StoryScene._report(self, action: string, id: string?)
	local ctx = self.ctx
	W.guard("StoryScene report", function()
		ctx:session_call("report", { "campaign", action, id })
	end)
end

--- "m03.intro 2/8 say whole dossier=rust | mediterranean z1.6 marks=3 ..." (the dev command's answer).
function StoryScene.status(self): string
	if not self.is_open then
		return "no scene"
	end
	return string.format(
		"%s %d/%d %s %s%s%s | %s",
		tostring(self.scene_id or "scene"),
		self._at,
		#self._steps,
		self._kind,
		if self._whole then "whole" else "typing",
		if self._dos_on and self._dos_id ~= nil then " dossier=" .. self._dos_id else "",
		if self._motive.visible then " motive" else "",
		self._board:status()
	)
end

--- The stage goes at once, whatever it shows: the scene on screen ends (its on_done runs; when that
--- starts another scene, that one stays), and whatever is left of it (a fade, a card, a choice) is
--- taken off without a fade. The dev command `scene skip`.
function StoryScene.close_now(self)
	if self.is_open then
		self:_finish()
		if self.is_open then
			return
		end
	end
	self._serial += 1
	if self._fade ~= nil then
		self._fade:kill()
		self._fade = nil
	end
	self._closing = false
	for _, slot in self._slots do
		slot.shown = false
		slot.who = nil
		StoryCast.call(slot.node, "set_talking", false)
		slot.node:set_visible(false)
	end
	self._face:set_visible(false)
	self:_drop_dossier()
	self:_clear_choice()
	self._card:set_visible(false)
	self._box:set_visible(false)
	self:set_visible(false)
	self:set_modulate_a(1.0)
end

--- The scene is over: what was to run at its end runs, then the screen is given back (unless that
--- started the next scene).
function StoryScene._finish(self)
	if not self.is_open then
		return
	end
	self.is_open = false
	self.scene_id = nil
	local after = self._after
	self._after = nil
	for _, slot in self._slots do
		StoryCast.call(slot.node, "set_talking", false)
	end
	StoryCast.call(self._face, "set_talking", false)
	self:_clear_choice()
	if after ~= nil then
		W.guard("StoryScene on_done", after)
	end
	if self.is_open then
		return -- (the next scene is on: no fade between the two)
	end
	-- (a portrait may not fade with the rest: it goes at once)
	for _, slot in self._slots do
		slot.shown = false
		slot.who = nil
		slot.node:set_visible(false)
	end
	self._face:set_visible(false)
	self:_drop_dossier()
	self._closing = true
	local serial = self._serial
	local t = self:create_tween()
	t:tween_property(self, "modulate:a", 0.0, 0.2)
	t:tween_callback(function()
		if serial == self._serial and not self.is_open then
			self._closing = false
			self._fade = nil
			self:set_visible(false)
			self:set_modulate_a(1.0)
		end
	end)
	self._fade = t
	self.closed:Fire()
end

-- ---------------------------------------------------------------------------------------------
-- A step
-- ---------------------------------------------------------------------------------------------

--- Step `i` comes on screen. `quiet`: without its blip (the scene's first step: the opening sound is
--- playing). `instant`: the board, the file card and the line at once (a jump).
function StoryScene._show_step(self, i: number, quiet: boolean?, instant: boolean?)
	local step = self._steps[i]
	if step == nil then
		self:_report("scene_done", self.scene_id)
		self:_finish()
		return
	end
	local T = UITheme
	local ctx = self.ctx
	local compact = self._L.compact
	local was = self._kind
	local function blip(id: string, db: number)
		if not quiet then
			ctx:sfx(id, db)
		end
	end
	self._at = i
	self._kind = step.kind
	self._pulse_t = 0.0
	self._hint:set_modulate_a(0.0)
	self:_paint_dots()
	-- the board: the step's stages on top of what it showed
	local st, fx = self._state, nil
	for _, stage in step.stages or {} do
		local f
		st, f = StoryStage.apply(st, stage)
		if f ~= nil then
			fx = f
		end
	end
	self._state = st
	self._board:show(st, fx, instant == true)
	-- the file card: a new one on its step; it stays while its character keeps talking
	if step.dossier ~= nil then
		self:_open_dossier(step.dossier, instant == true)
	elseif self._dos_on and not (step.kind == "say" and step.who == self._dos_id) then
		self:_close_dossier()
	end
	self:_clear_choice()
	local function nobody()
		self._talk_side = nil
		for _, slot in self._slots do
			slot.shown = false
			slot.who = nil
			StoryCast.call(slot.node, "set_talking", false)
			slot.node:set_visible(false)
		end
		StoryCast.call(self._face, "set_talking", false)
		self._face:set_visible(false)
	end
	if step.kind == "card" then
		-- the board under a dark veil, the card's words over it
		nobody()
		self._box:set_visible(false)
		self._card_title:set_text(T.sentence(step.title))
		self._card_text:set_text(step.text)
		self._card_text:set_visible(step.text ~= "")
		self._card_rule:set_visible(step.text ~= "")
		self._card_hint:set_modulate_a(0.0)
		self._card:set_modulate_a(if instant then 1.0 else 0.0)
		self._card:set_visible(true)
		self._card_t = 0.0
		self._whole = false
		blip("toast", -6.0)
		if instant then
			self:_complete()
		end
		return
	end
	self._card:set_visible(false)
	local box = self._box
	local line = self._line
	if step.kind == "say" then
		local who = StoryCast.info(step.who)
		local cid = if who.player then "player" else who.id
		-- (which end: a conversation, never a side. The player on the left; somebody already on screen
		-- keeps their end; a newcomer takes the end the last speaker is not at)
		local side
		local slots = self._slots
		if who.player then
			side = "left"
		elseif slots.left.shown and slots.left.who == who.id then
			side = "left"
		elseif slots.right.shown and slots.right.who == who.id then
			side = "right"
		else
			side = if self._talk_side == "left" then "right" else "left"
		end
		self._talk_side = side
		if compact then
			nobody()
			self._face:set_visible(true)
			StoryCast.call(self._face, "set_character", cid)
			StoryCast.call(self._face, "set_mood", step.mood)
			StoryCast.call(self._face, "set_talking", true)
		else
			self._face:set_visible(false)
			for name, slot in self._slots do
				if name == side then
					if slot.who ~= who.id or not slot.shown then
						-- somebody new on this side: in from their own edge
						slot.who = who.id
						slot.k = if instant then 1.0 else 0.0
						StoryCast.call(slot.node, "set_character", cid)
					end
					slot.shown = true
					slot.node:set_visible(true)
					StoryCast.call(slot.node, "set_flip", side == "right")
					StoryCast.call(slot.node, "set_dim", false)
					StoryCast.call(slot.node, "set_mood", step.mood)
					StoryCast.call(slot.node, "set_talking", true)
				elseif slot.shown then
					-- the last one who spoke on the other side stays, dimmed
					StoryCast.call(slot.node, "set_dim", true)
					StoryCast.call(slot.node, "set_talking", false)
				end
			end
		end
		box:set_tint(T.c(T.WINDOW, 0.97))
		box:set_sheen(true)
		box:set_accent(who.color, 3.0)
		box:set_border(T.EDGE)
		self._name:set_text(who.name)
		self._name:set_color(who.text)
		self._role:set_text(who.role)
		self._role:set_visible(who.role ~= "")
		-- (on a desktop the name plate is at the speaker's end of the strip)
		local right = side == "right" and not compact
		self._head:move_child(self._name, if right then 1 else 0)
		self._head:set_alignment(if right then W.ALIGN_END else W.ALIGN_BEGIN)
		self._head:set_visible(true)
		line.TextXAlignment = Enum.TextXAlignment.Left
		line.TextYAlignment = Enum.TextYAlignment.Top
		line.TextColor3 = T.color3(T.TEXT)
		blip("tab", -8.0)
	else
		-- the narrator or a choice's prompt: nobody on screen, the words in the middle
		nobody()
		local choice = step.kind == "choice"
		box:set_tint(T.c(T.WINDOW, 0.97))
		box:set_sheen(true)
		box:set_accent(if choice then T.AMBER else T.CLEAR, 3.0)
		box:set_border(if choice then T.c(T.AMBER, 0.6) else T.EDGE)
		self._head:set_visible(false)
		line.TextXAlignment = Enum.TextXAlignment.Center
		line.TextYAlignment = Enum.TextYAlignment.Center
		line.TextColor3 = if choice then T.color3(T.TEXT) else T.color3(T.TEXT_2):Lerp(T.color3(T.TEXT), 0.5)
		blip(if choice then "toast" else "tab", if choice then -6.0 else -11.0)
	end
	-- the line, typed from its first letter
	line.Text = step.text
	line.MaxVisibleGraphemes = 0
	self._total = utf8.len(step.text) or #step.text
	self._typed = 0.0
	self._whole = false
	local fresh = not box.visible or was == "card" or was == ""
	box:set_visible(true)
	self:_pad_strip()
	self:_fit_line()
	self:_place_box()
	self:_place_moving()
	if fresh and not instant then
		UICtx.pop_in(box, 0.0, 0.94, 0.25, true)
	end
	if instant then
		self:_complete()
	end
end

--- The line (or the card) shows whole: the hint may pulse, nobody is talking any more; a choice's
--- buttons come up.
function StoryScene._complete(self)
	self._whole = true
	self._pulse_t = 0.0
	if self._kind == "card" then
		self._card:set_modulate_a(1.0)
		return
	end
	self._line.MaxVisibleGraphemes = -1
	for _, slot in self._slots do
		StoryCast.call(slot.node, "set_talking", false)
	end
	StoryCast.call(self._face, "set_talking", false)
	if self._kind == "choice" then
		self:_show_choice(self._steps[self._at])
	end
end

-- ---------------------------------------------------------------------------------------------
-- The choice
-- ---------------------------------------------------------------------------------------------

function StoryScene._clear_choice(self)
	for _, b in self._choice_btns do
		self._choice:remove_child(b)
		b:queue_free()
	end
	table.clear(self._choice_btns)
	self._choice:set_visible(false)
end

--- The choice's buttons: one an option, big, over the board.
function StoryScene._show_choice(self, step: any)
	self:_clear_choice()
	if step == nil or step.options == nil then
		return
	end
	local T = UITheme
	local compact = self._L.compact
	local h = if compact then 48.0 else 60.0
	for k, opt in step.options do
		-- (every option looks pickable: the bad ending's a solid red, the others the accent's solid)
		local variant = if opt.ending == "bad" then "SurrenderButton" elseif k == 1 or #step.options <= 2 then "PrimaryButton" else "GlassButton"
		local b = T.button(opt.text, variant, "", h)
		b.name = "StoryOption" .. k
		b:set_font_size(math.max(if compact then 16 else 20, T.min_font_size or 0))
		b:set_min_size(Vector2.new(if compact then 190 else 260, h))
		b.pressed:Connect(function()
			if self._open_t >= StoryScene.QUIET_S then
				self:choose(k)
			end
		end)
		self._choice:add_child(b)
		table.insert(self._choice_btns, b)
	end
	self._choice:set_separation(if compact then 12 else 22)
	self._choice:set_visible(true)
	self:_place_choice()
	UICtx.pop_in(self._choice, 0.05, 0.92, 0.3, true)
	self.ctx:sfx("card_whoosh", -10.0)
end

function StoryScene._place_choice(self)
	if not self._choice.visible then
		return
	end
	local r = self._L.box
	local sz = self._choice:get_combined_minimum_size()
	local x = math.floor(r[1] + (r[3] - sz.X) * 0.5 + 0.5)
	local y = math.floor(r[2] - (if self._L.compact then 10.0 else 18.0) - sz.Y + 0.5)
	self._choice:set_offsets(x, y, x, y)
	self._choice:reset_size()
end

-- ---------------------------------------------------------------------------------------------
-- The file card
-- ---------------------------------------------------------------------------------------------

--- `id`'s file card slides in (at once: `instant`). The same card stays.
function StoryScene._open_dossier(self, id: string, instant: boolean)
	if self._dos_node ~= nil and self._dos_id == id then
		self._dos_on = true
		if instant then
			self._dos_k = 1.0
		end
		self:_update_room(instant)
		return
	end
	self:_drop_dossier()
	local L = self._L
	local compact = L.dos_compact
	local card = StoryDossier.card(id, {
		width = L.dos_w,
		compact = compact,
		quote = not compact,
		wide = L.dos_wide,
		tab = not L.dos_wide,
		face = if L.dos_wide then StoryScene.DOSSIER_FACE_COMPACT else nil,
	})
	self._dos_host:add_child(card)
	self._dos_node = card
	self._dos_id = id
	self._dos_on = true
	self._dos_k = if instant then 1.0 else 0.0
	self:_update_room(instant)
	self:_place_moving()
	if not instant then
		self.ctx:sfx("card_flip", -8.0)
	end
end

--- The card slides out (the node goes when it is out).
function StoryScene._close_dossier(self)
	if not self._dos_on then
		return
	end
	self._dos_on = false
	self:_update_room(false)
end

--- The card's node goes (the board's room is left as it is).
function StoryScene._free_dossier(self)
	if self._dos_node ~= nil then
		self._dos_node:queue_free()
	end
	self._dos_node = nil
	self._dos_id = nil
	self._dos_on = false
	self._dos_k = 0.0
end

--- The card goes at once, and the board has its room back at once.
function StoryScene._drop_dossier(self)
	self:_free_dossier()
	self:_update_room(true)
end

-- ---------------------------------------------------------------------------------------------
-- The header's dots, the motive
-- ---------------------------------------------------------------------------------------------

--- One dot a step (raw frames: round, their opacity follows the stage's fade).
function StoryScene._build_dots(self, n: number)
	local host = self._dots
	for _, f in self._dot_frames do
		host:_drop_part(f)
		f:Destroy()
	end
	table.clear(self._dot_frames)
	for i = 1, n do
		local f = UICtx.make("Frame", {
			Name = "Dot" .. i,
			BorderSizePixel = 0,
			BackgroundColor3 = UITheme.color3(UITheme.TEXT),
			BackgroundTransparency = 1,
			AnchorPoint = Vector2.new(0, 0.5),
			ZIndex = 2,
		}, host.gui)
		UICtx.make("UICorner", { CornerRadius = UDim.new(0, math.max(1, W.px(1))) }, f)
		table.insert(self._dot_frames, f)
	end
end

--- The dots' size and look for the step on screen: done ones light, the current one long and gold.
function StoryScene._paint_dots(self)
	local T = UITheme
	local compact = self._L.compact
	local d = if compact then 6 else 8
	local gap = if compact then 4 else 5
	local long = d * 2.4
	local x = 0.0
	local host = self._dots
	for i, f in self._dot_frames do
		local w = if i == self._at then long else d
		f.Position = UDim2.new(0, W.px(x), 0.5, 0)
		f.Size = UDim2.fromOffset(W.px(w), W.px(d))
		if i == self._at then
			f.BackgroundColor3 = T.color3(T.AMBER)
			host:_part(f, "BackgroundTransparency", 1.0)
		else
			f.BackgroundColor3 = T.color3(T.TEXT)
			host:_part(f, "BackgroundTransparency", if i < self._at then 0.7 else 0.22)
		end
		x += w + gap
	end
	host:set_min_size(Vector2.new(math.max(0, x - gap), d))
end

--- A mission's intro shows why the map matters and what to do on it.
function StoryScene._set_motive(self, info: any)
	local level = info.level
	local why = if info.kind == "intro" and type(level) == "table" and type(level.why) == "string" then level.why else ""
	local goal = if info.kind == "intro" and type(level) == "table" and type(level.goal_line) == "string" then level.goal_line else ""
	self._why:set_text(why)
	self._goal:set_text(goal)
	self._why_col:set_visible(why ~= "")
	self._goal_col:set_visible(goal ~= "")
	self._motive_rule:set_visible(why ~= "" and goal ~= "")
	self._motive_has = why ~= "" or goal ~= ""
	self._motive:set_visible(self._motive_has)
end

-- ---------------------------------------------------------------------------------------------
-- Layout
-- ---------------------------------------------------------------------------------------------

--- The strip's side padding (see BUST_COVER) and so the words' width: a desktop leaves the room of
--- the busts on screen (the speaker's and the other side's dimmed one), a phone a plain margin.
function StoryScene._pad_strip(self)
	local L = self._L
	local pl, pr = 12.0, 12.0
	if not L.compact then
		local busy =
			math.floor(StoryScene.BUST_INSET + L.bust * StoryScene.BUST_COVER + StoryScene.BUST_GAP + 0.5)
		pl = if self._slots.left.shown then busy else StoryScene.PAD_SIDE
		pr = if self._slots.right.shown then busy else StoryScene.PAD_SIDE
	end
	self._box:set_padding(pl, L.pad_v, pr, L.pad_v)
	-- (a phone: the head left of the words, "Tap to continue" right of them)
	local beside = if L.compact then StoryScene.FACE_COMPACT + (L.hint_w or 0.0) + 2.0 * self._box_h.separation else 0.0
	self._text_w = math.max(160.0, L.stage_w - pl - pr - beside)
end

--- The line's type and room: the size at which the step's words fit the strip's rows (smaller for a
--- long line, down to the floor), and the TextLabel dressed for it. The strip keeps one height.
function StoryScene._fit_line(self)
	local T = UITheme
	local compact = self._L.compact
	local min_fs = T.min_font_size or 0
	local step = self._steps[self._at]
	local kind = self._kind
	local text = if step ~= nil and kind ~= "card" then step.text or "" else ""
	local choice = kind == "choice"
	local weight = if choice then 800 else 500
	local face = if choice then "display" else nil
	local base = (if compact then StoryScene.FONT_COMPACT else StoryScene.FONT) + (if choice then 4 else 0)
	local fs = math.max(base, min_fs)
	local floor_fs = math.max(if compact then StoryScene.FONT_MIN_COMPACT else StoryScene.FONT_MIN, min_fs)
	local w = self._text_w
	-- (measured a little narrower than it is drawn: a word must never wrap that was counted to fit)
	local lines = T.wrapped_lines(text, fs, weight, w - 6.0, face)
	local most = if compact then StoryScene.LINES_COMPACT else StoryScene.LINES
	while lines > most and fs > floor_fs do
		fs -= 1
		lines = T.wrapped_lines(text, fs, weight, w - 6.0, face)
	end
	-- (a little air between the lines: a line of dialogue is read slowly)
	local lh = math.ceil(T.line_height(fs) * StoryScene.LEADING)
	local ts = T.text_size(fs, face)
	local line = self._line
	line.FontFace = if choice then self._font_choice elseif kind == "narrate" then self._font_narr else self._font_say
	line.TextSize = ts
	line.LineHeight = math.clamp(lh * T.scale / ts, 1.0, 3.0)
	-- a speaker's line has the rows; a narrator's and a prompt have the name row's room too, centred
	local room = self._L.rows_h
	if kind ~= "say" then
		room += self._L.head_row
		line.Size = UDim2.fromScale(1, 1)
	else
		-- (one line of slack under it, as the kit's own wrapped labels have: Roblox draws a line only
		-- when its whole box fits)
		line.Size = UDim2.new(1, 0, 1, ts)
	end
	self._line_host:set_min_size(Vector2.new(w, room))
end

--- Screen, safe area or touch mode changed (and every time a scene opens): every size, then every place.
function StoryScene.apply_layout(self)
	if not self.visible then
		return
	end
	local T = UITheme
	local ctx = self.ctx
	local vp, ins = ctx.vp, ctx.insets
	local compact = ctx.compact == true
	local min_fs = T.min_font_size or 0
	local L = self._L
	L.compact = compact
	local safe_l, safe_t = ins.x, ins.y
	local safe_w = vp.X - ins.x - ins.z
	local safe_b = vp.Y - ins.w
	local m = if compact then 8.0 else 16.0
	local function fsz(a: number, b: number): number
		return math.max(if compact then b else a, min_fs)
	end

	-- the header's type
	local head_h = if compact then StoryScene.HEAD_H_COMPACT else StoryScene.HEAD_H
	local head_top = safe_t + (if compact then 2.0 else 6.0)
	self._kicker:set_font_size(fsz(12, 10))
	self._title:set_font_size(fsz(20, 15))
	self._place:set_font_size(fsz(13, 11))
	self._head_block:set_separation(if compact then 0 else 1)

	-- the stage's width; the busts (desktop)
	local stage_w = if compact then safe_w - 2.0 * m else math.min(StoryScene.STAGE_W, safe_w - 2.0 * m)
	local stage_x = math.floor(safe_l + (safe_w - stage_w) * 0.5 + 0.5)
	local bust = if compact
		then 0
		else math.clamp(math.floor(vp.Y * StoryScene.BUST_SHARE), StoryScene.BUST_MIN, StoryScene.BUST_MAX)
	if not compact and bust ~= L.bust then
		for _, slot in self._slots do
			StoryCast.call(slot.node, "set_size", bust)
		end
	end
	L.bust = bust

	-- the strip: its type, its padding (a desktop's leaves the busts on screen their room), its text's
	-- width
	L.stage_w = stage_w
	L.pad_v = if compact then 6.0 else 14.0
	local face_px = StoryScene.FACE_COMPACT
	self._face_holder:set_visible(compact)
	self._face_holder:set_min_size(Vector2.new(face_px, face_px))
	self._face:set_offsets(0, 0, face_px, face_px)
	self._box_v:set_separation(if compact then 2 else 6)
	self._box_h:set_separation(if compact then 8 else 10)
	-- "Tap to continue": a desktop's under the words, a phone's right of them (no row of its own)
	local hint = if ctx.touch then "Tap to continue" else "Click to continue"
	local hint_fs = fsz(11, 10)
	self._hint:set_font_size(hint_fs)
	self._hint:set_text(hint)
	self._card_hint:set_text(hint)
	local hint_home = if compact then self._box_h else self._foot
	if self._hint:get_parent() ~= hint_home then
		local was = self._hint:get_parent()
		if was ~= nil then
			was:remove_child(self._hint)
		end
		hint_home:add_child(self._hint)
	end
	self._hint.size_flags_vertical = if compact then W.SHRINK_END else W.SHRINK_CENTER
	self._foot:set_visible(not compact)
	L.hint_w = if compact then math.ceil(T.measure_text(hint, hint_fs, 700)) + 2.0 else 0.0
	self:_pad_strip()
	local name_fs = fsz(18, 14)
	self._name:set_font_size(name_fs)
	self._role:set_font_size(fsz(11, 10))
	L.head_row = T.line_height(name_fs) + self._box_v.separation
	local base_fs = math.max(if compact then StoryScene.FONT_COMPACT else StoryScene.FONT, min_fs)
	L.rows_h = math.ceil(T.line_height(base_fs) * StoryScene.LEADING) * (if compact then StoryScene.LINES_COMPACT else StoryScene.LINES)
	self:_fit_line()
	local bsz = self._box:get_combined_minimum_size()
	local box_h = bsz.Y
	local box_y = math.floor(safe_b - (if compact then 6.0 else 12.0) - box_h + 0.5)
	L.box = { stage_x, box_y, stage_w, box_h }

	-- the title card
	self._card_title:set_font_size(if compact then 30 else 46)
	self._card_text:set_font_size(fsz(22, 15))
	self._card_text:set_min_size(Vector2.new(math.max(200.0, math.min(600.0, safe_w - 60.0)), 0))
	self._card_v:set_separation(if compact then 8 else 12)
	self._card_hint:set_font_size(fsz(11, 10))

	-- Skip and the dots: top right (a desktop's at the right end of the header's bar, over the board's
	-- right edge)
	local skip = self._skip_btn
	local sk_h = if compact then 32.0 else 36.0
	skip:set_font_size(fsz(13, 12))
	skip:set_min_size(Vector2.new(if compact then 66 else 78, sk_h))
	local right_gap = if compact then ins.z + m else vp.X - (stage_x + stage_w) + 8.0
	local sx = -right_gap
	local sy = math.floor(head_top + (head_h - sk_h) * 0.5 + 0.5)
	skip:set_offsets(sx, sy, sx, sy)
	skip:reset_size()
	self:_paint_dots()
	local dsz = self._dots:get_combined_minimum_size()
	local skip_x = vp.X - right_gap - skip:get_combined_minimum_size().X
	local dots_x = math.floor(skip_x - (if compact then 10.0 else 16.0) - dsz.X)
	local dots_y = math.floor(head_top + (head_h - dsz.Y) * 0.5 + 0.5)
	self._dots:set_offsets(dots_x, dots_y, dots_x + dsz.X, dots_y + dsz.Y)

	-- the header's words: right of Roblox's own buttons (and the game's), left of the dots
	local hx = stage_x
	local row = ctx.airship_bar
	if row ~= nil and row.Max.Y > head_top + 2.0 then
		hx = math.max(hx, row.Max.X + 12.0)
	end
	local room_w = dots_x - 14.0 - hx
	self._place:set_visible(self._place.text ~= "")
	-- (its natural width first: a narrower screen before may have fixed it)
	self._title.clip_text = false
	self._title.text_overrun_behavior = W.OVERRUN_NONE
	self._title:set_min_size(Vector2.new(0, 0))
	self._title:update_minimum_size()
	local tw = self._title_row:get_combined_minimum_size().X
	if tw > room_w and self._place.visible then
		self._place:set_visible(false)
		tw = self._title_row:get_combined_minimum_size().X
	end
	if tw > room_w then
		T.fix_width(self._title, math.max(40.0, room_w), W.ALIGN_LEFT, false)
	end
	local hsz = self._head_block:get_combined_minimum_size()
	local hy = math.floor(head_top + (head_h - hsz.Y) * 0.5 + 0.5)
	self._head_block:set_offsets(hx, hy, hx, hy)
	self._head_block:reset_size()
	local head_bottom = head_top + head_h
	-- the header's bar: a phone's the whole width, a desktop's from the words to the stage's right edge
	self._head_bg:set_visible(true)
	if compact then
		self._head_bg:set_offsets(0, 0, vp.X, head_bottom + 2.0)
	else
		self._head_bg:set_offsets(hx - 14.0, head_top - 2.0, stage_x + stage_w, head_bottom)
	end

	-- the board: the middle of a desktop, the whole of a phone
	local board_x, board_y, board_w, board_h, bezel
	if compact then
		board_x, board_y, board_w, board_h, bezel = 0.0, 0.0, vp.X, vp.Y, 0.0
	else
		bezel = StoryScene.BEZEL
		board_x, board_w = stage_x, stage_w
		board_y = head_bottom + 4.0
		board_h = math.max(120.0, box_y - 8.0 - board_y)
	end
	self._board:set_compact(compact)
	self._board:place(board_x, board_y, board_w, board_h, bezel)
	-- the map area's covered edges (from the map area's own edges)
	local room = { l = 0.0, t = 0.0, r = 0.0, b = 0.0 }
	if compact then
		room.l = ins.x + 4.0
		room.r = ins.z + 4.0
		room.t = head_bottom + 4.0
		room.b = vp.Y - box_y + 6.0
	else
		-- (the busts stand up out of the strip over the board's bottom corners)
		local poke = bust - box_h
		room.b = math.max(0.0, poke - 8.0 - bezel + 6.0)
	end

	-- the motive strip: at the board's top
	L.t_bare = room.t
	self._motive:set_visible(self._motive_has)
	if self._motive_has then
		-- (a phone: ONE line across the screen under the header, the why first (cut short with "..."
		-- when it must be), the goal whole after it with its caption beside it; a desktop: two
		-- columns, the captions over the words)
		local mw = if compact then safe_w - 2.0 * m else math.min(StoryScene.MOTIVE_W, board_w - 2.0 * bezel - 24.0)
		local pad_h, pad_vv = if compact then 10.0 else 14.0, if compact then 4.0 else 10.0
		self._motive:set_padding(pad_h, pad_vv, pad_h, pad_vv)
		local inner = mw - 2.0 * pad_h
		local both = self._why_col.visible and self._goal_col.visible
		local sep = if compact then 10.0 else 14.0
		self._why_cap:set_font_size(fsz(11, 10))
		self._goal_cap:set_font_size(fsz(11, 10))
		self._why:set_font_size(fsz(15, 11))
		self._goal:set_font_size(fsz(14, 11))
		self._why_cap:set_visible(not compact)
		self._motive_rule:set_min_size(Vector2.new(1.0, if compact then 12.0 else 36.0))
		self._goal_col.vertical = not compact
		self._goal_col:set_separation(if compact then 6 else 2)
		self._goal_cap.size_flags_vertical = if compact then W.SHRINK_CENTER else W.FILL
		local goal_w, why_w
		if compact then
			-- (the goal's and its caption's own widths, as they draw)
			local g = self._goal
			g:set_autowrap(false)
			g.clip_text = false
			g.text_overrun_behavior = W.OVERRUN_NONE
			g:set_min_size(Vector2.new(0, 0))
			g:update_minimum_size()
			local goal_text = g:get_combined_minimum_size().X
			local cap_w = self._goal_cap:get_combined_minimum_size().X + 6.0
			goal_w = if both then math.min(math.ceil(goal_text) + 2.0, math.floor(inner * 0.45) - cap_w) else inner - cap_w
			why_w = if both then inner - goal_w - cap_w - 2.0 * sep - 1.0 else inner
		else
			goal_w = if both then math.clamp(math.floor(inner * 0.32), 130, 240) else inner
			why_w = if both then inner - goal_w - 2.0 * sep - 1.0 else inner
		end
		for _, pair in { { self._why, why_w }, { self._goal, goal_w } } do
			local l, lw = pair[1], pair[2]
			if compact then
				l:set_autowrap(false)
				T.fix_width(l, lw, W.ALIGN_LEFT, false)
			else
				l.clip_text = false
				l.text_overrun_behavior = W.OVERRUN_NONE
				l:set_autowrap(true)
				l:set_min_size(Vector2.new(lw, 0))
				l.size_flags_horizontal = W.FILL
			end
		end
		local msz = self._motive:get_combined_minimum_size()
		local mx = math.floor(board_x + (board_w - msz.X) * 0.5 + 0.5)
		local my = if compact then head_bottom + 4.0 else board_y + bezel + 10.0
		self._motive:set_offsets(mx, my, mx, my)
		self._motive:reset_size()
		if compact then
			room.t = my + msz.Y + 4.0
		else
			room.t = msz.Y + 18.0
		end
	end
	L.room = room

	-- the file card: the board's right side, under the motive (a short desktop: the small card; a phone:
	-- the wide card, in the motive's place)
	local dos_w = if compact
		then math.floor(math.clamp(vp.X * (1.0 - StoryScene.DOSSIER_SHARE_COMPACT) - ins.z - 8.0, StoryScene.DOSSIER_W_MIN_COMPACT, StoryScene.DOSSIER_W_COMPACT))
		else StoryScene.DOSSIER_W
	local dos_compact = compact or board_h - room.t < 400.0
	L.dos_wide = compact
	if self._dos_node ~= nil and (dos_w ~= L.dos_w or dos_compact ~= L.dos_compact) then
		-- (another size: built again)
		local id = self._dos_id
		local on = self._dos_on
		self:_drop_dossier()
		L.dos_w, L.dos_compact = dos_w, dos_compact
		if id ~= nil and on then
			self:_open_dossier(id, true)
		end
	end
	L.dos_w, L.dos_compact = dos_w, dos_compact
	if compact then
		L.dos_x = vp.X - ins.z - 8.0 - dos_w
		L.dos_y = L.t_bare
		L.dos_room = vp.X - L.dos_x + 8.0
	else
		L.dos_x = board_x + board_w - bezel - 12.0 - dos_w
		L.dos_y = board_y + bezel + room.t + 2.0
		L.dos_room = dos_w + 24.0
	end
	self:_update_room(true)
	self:_place_box()
	self:_place_choice()
	self:_place_moving()
end

--- The board's free room: the layout's, and the file card's while it is wanted. (A phone: the card
--- takes the motive strip's place, the strip is back when the card goes.)
function StoryScene._update_room(self, instant: boolean?)
	local L = self._L
	local r = L.room
	local right = r.r
	local top = r.t
	if self._dos_on then
		right = math.max(right, L.dos_room)
	end
	if L.compact and self._motive_has and self._dos_on then
		top = L.t_bare
	end
	self:_show_motive()
	self._board:set_room(r.l, top, right, r.b, instant)
end

--- The motive strip shows when the scene has one; on a phone, not while a file card is in or sliding.
function StoryScene._show_motive(self)
	local on = self._motive_has
	if on and self._L.compact and (self._dos_on or (self._dos_node ~= nil and self._dos_k > 0.0)) then
		on = false
	end
	if self._motive.visible ~= on then
		self._motive:set_visible(on)
	end
end

--- The strip at the bottom of the stage.
function StoryScene._place_box(self)
	local r = self._L.box
	local box = self._box
	box:set_offsets(r[1], r[2], r[1], r[2])
	if box.visible then
		box:reset_size()
	end
end

--- What moves by itself: a bust sliding in, the file card sliding in or out.
function StoryScene._place_moving(self)
	local L = self._L
	local vp = self.ctx.vp
	local r = L.box
	local size = L.bust
	if size > 0 then
		local y = math.floor(r[2] + r[4] - size + 0.5)
		-- (inside the strip: its edge never runs through a bust; see BUST_INSET)
		local left_in = r[1] + StoryScene.BUST_INSET
		local right_in = r[1] + r[3] - size - StoryScene.BUST_INSET
		for name, slot in self._slots do
			if slot.shown then
				local e = W.ease(W.TRANS_CUBIC, W.EASE_OUT, slot.k)
				local x
				if name == "left" then
					x = lerp(-size - 8.0, left_in, e)
				else
					x = lerp(vp.X + 8.0, right_in, e)
				end
				x = math.floor(x + 0.5)
				slot.node:set_offsets(x, y, x + size, y + size)
			end
		end
	end
	local card = self._dos_node
	if card ~= nil then
		local e = W.ease(W.TRANS_CUBIC, W.EASE_OUT, self._dos_k)
		local x = math.floor(lerp(vp.X + 12.0, L.dos_x, e) + 0.5)
		local y = math.floor(L.dos_y + 0.5)
		card:set_offsets(x, y, x, y)
		card:reset_size()
	end
	self:_show_motive()
end

-- ---------------------------------------------------------------------------------------------
-- Per frame
-- ---------------------------------------------------------------------------------------------

function StoryScene._process(self, delta: number)
	if not self.visible then
		return
	end
	local moved = false
	for _, slot in self._slots do
		if slot.shown and slot.k < 1.0 then
			slot.k = math.min(1.0, slot.k + delta / StoryScene.SLIDE_S)
			moved = true
		end
	end
	if self._dos_node ~= nil then
		local want = if self._dos_on then 1.0 else 0.0
		if self._dos_k ~= want then
			local step = delta / StoryScene.DOSSIER_S
			self._dos_k = if want > self._dos_k then math.min(want, self._dos_k + step) else math.max(want, self._dos_k - step)
			moved = true
			if self._dos_k <= 0.0 and not self._dos_on then
				self:_free_dossier()
			end
		end
	end
	if moved then
		self:_place_moving()
	end
	if not self.is_open then
		return
	end
	self._open_t += delta
	self._press_t += delta
	if not self._whole then
		if self._kind == "card" then
			self._card_t += delta
			local k = math.min(self._card_t / StoryScene.CARD_FADE_S, 1.0)
			self._card:set_modulate_a(W.ease(W.TRANS_SINE, W.EASE_IN_OUT, k))
			if k >= 1.0 then
				self:_complete()
			end
		else
			self._typed += delta * StoryScene.CHARS_PER_S
			if self._typed >= self._total then
				self:_complete()
			else
				self._line.MaxVisibleGraphemes = math.floor(self._typed)
			end
		end
		return
	end
	-- the line is whole: "tap to continue" breathes (a choice waits for its buttons: no hint)
	self._pulse_t += delta
	local a = 0.6 + 0.4 * math.sin(self._pulse_t * 4.2 - 1.2)
	if self._kind == "card" then
		self._card_hint:set_modulate_a(a)
	elseif self._kind ~= "choice" then
		self._hint:set_modulate_a(a)
	end
end

return StoryScene
