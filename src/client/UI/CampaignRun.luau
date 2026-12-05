--!nonstrict
-- A story mission in play (this fork; Data/Campaign has the missions, UI/Campaign the window that
-- starts one). From PLAY to the result:
--   * start(level_id): the mission's solo match, with its map, difficulty and settings
--     (Session.start_solo; its rival commanders come as bot players). Mission 1 is the game's own
--     tutorial (UI/Tutorial: the same steps, the same report to the server that pays its Stars once)
--     with Major Atlas named on its card; the mission's goal follows when the steps are done. Once
--     it is won, playing it again for its stars is the match alone.
--   * In the match, at the top of the screen: the goal pill (the player's land towards the goal, Vex's
--     as a red mark in a race, the stars still to be had and the time left for them), and the radio: a
--     small card with the speaker's name and one short line, for a few seconds or until it is tapped.
--     It never takes the map's input except on itself. The lines are the mission's beats (Data/Campaign
--     .BEATS), each played once when its moment comes.
--   * Won: the player holds the mission's goal (a share of the map's land, below the 80% that ends a
--     match; the match is reported there and then with Session.report_solo, so its Stars and the
--     mission's result reach the server together). Lost: the player was conquered, the match ended in
--     somebody else's hands, or, in a race, Vex held the goal first.
--   * The result: the mission's own panel in place of the game's result screen (GameOver.gate): the
--     stars, the time, Atlas' word (and Vex's after a win), the Stars the match paid and the mission's
--     reward once the server has answered, and Next mission / Retry / Home.
--   * (this fork: story) Who speaks is Data/Campaign's cast (UI/StoryCast: name, colour, and a portrait
--     on the radio card and in the result panel); the race's rival is the mission's boss, under his
--     own name. A FIRST win plays the mission's outro (UI/StoryScene, reached as `ctx.story`) before
--     the panel opens, and the last mission's the epilogue after it; a loss puts the lines of the
--     mission's fail scene in the panel. The result and its report are as before: only the panel waits.
--   * (this fork: story) The story while the player plays: the mission's events (Data/Campaign
--     level.events; UI/StoryEvents reads them and says when each is due): a radio line, a short story
--     card over the live map (UI/StoryMoment; the solo match waits while it is up: `moment_open`), a
--     camera glide with a ping, a screen effect, and real moves in the match: the boss (rival 1)
--     launches a bomb at the player's border or attacks, an ally sends gold or troops. Each once a
--     run, in the data's order, never during the tutorial's steps or once the mission is decided; a
--     move waits for its card to be read. Dev: `event list` / `event fire <id|n>` (Dev/SessionDiag).
--   * (this fork, round 5: missions) The mission's objectives (Data/CampaignOps; UI/ObjectiveRun runs
--     them): one main twist that must be done for the win (or, protect, must not fail: then the
--     mission is lost) and two bonus objectives, each one more star at the win. Their rows are in the
--     goal pill (UI/ObjectiveTracker), their spots on the map with edge arrows (UI/ObjectiveMarkers).
--     The match is started with the mission's allies and the unit it lends (ObjectiveRun.opts). The
--     result panel lists them, and a first win that unlocks a unit says so with its icon.
-- While a mission runs Session.solo_extra is this module's claim ({ level, won, stars, minutes, bonus });
-- it is taken off again when the mission's match is gone.
--
--   CampaignRun.new(ctx, ui)
--   .hud                       the pill, the radio and (story) the events' card (UIRoot puts it in its
--                              HUD layer)
--   :start(level_id) -> ok     :retry()
--   .active                    a mission's match is being built or is on screen
--   .level                     that mission (Data/Campaign level), or nil
--   .result_open               the result panel is up (the match waits behind it)
--   .moment_open               (this fork: story) an event's story card is up (the match waits)
--   :finished_here()           the mission is over and its match is still the one on screen
--   :apply_layout()
--   .changed (Signal)          result_open or moment_open changed
--   :event_list() -> { string }  :event_fire(key) -> string  :event_next()  :event_status() -> string
--   .missions (Signal: level_id)   "Next mission" / "Missions": show the mission window on this one

local UITheme = require("./UITheme")
local W = require("./Widgets")
local GlassPanel = require("./GlassPanel")
local FillBar = require("./FillBar")
local UICtx = require("./UICtx")
local ProgressStore = require("./ProgressStore")
local Signal = UITheme.core("Signal")
local Defs = UICtx.core("Defs")
local Data = UICtx.data("Campaign")
local TutorialData = UICtx.data("Tutorial")
-- (this fork: story) the cast: who a line's `who` is, their colour and their portrait
local StoryCast = require("./StoryCast")
-- (this fork: story) the mission's events while the match runs, and their card, ping and effects
local StoryEvents = require("./StoryEvents")
local StoryMoment = require("./StoryMoment")
-- (this fork, round 5) the mission's objectives, their rows in the pill and their spots on the map
local Ops = UICtx.data("CampaignOps")
local Arsenal = UICtx.data("Arsenal")
local ObjectiveRun = require("./ObjectiveRun")
local ObjectiveTracker = require("./ObjectiveTracker")
local ObjectiveMarkers = require("./ObjectiveMarkers")

local CampaignRun = W.class(W.Control)

--- A radio line stays this long, plus this long a character (seconds); the pause before the next.
CampaignRun.LINE_S = 3.2
CampaignRun.CHAR_S = 0.05
CampaignRun.GAP_S = 0.5
--- No more than this many lines wait behind the one on screen (older ones are dropped).
CampaignRun.QUEUE = 2
--- The result comes this long after the player's last land fell (the map shows it first).
CampaignRun.FALL_S = 1.6
--- A win is not called before the match has run this long on the wall clock: the server takes a
--- mission's result only from a match of server/Progress.MISSION_MIN_MINUTES (a minute) or more.
CampaignRun.MIN_WALL_S = 64.0
--- The match never showed up this long after start(): the run is given up.
CampaignRun.START_WAIT_S = 4.0
--- "Vex holds more land than you": once he has this much more, this long into the match (seconds).
CampaignRun.BEHIND_RATIO = 1.15
CampaignRun.BEHIND_AFTER_S = 75.0
--- (this fork: story) The boss's taunt and the building tip: this long after the capital is placed
--- (seconds). Each waits for a silent radio, and is dropped when none came within LATE_S.
CampaignRun.TAUNT_AFTER_S = 25.0
CampaignRun.TIP_AFTER_S = 150.0
CampaignRun.LATE_S = 40.0
--- (this fork: story) A speaker's portrait: on the radio card (desktop, phone) and in the result panel.
CampaignRun.RADIO_FACE = 46
CampaignRun.RADIO_FACE_COMPACT = 38
CampaignRun.RESULT_FACE = 40
CampaignRun.RESULT_FACE_COMPACT = 34
--- (this fork: story) After an event's story card goes, the next event waits this long (seconds); the
--- camera's glide to an event's ping (seconds).
CampaignRun.EVENT_GAP_S = 1.5
CampaignRun.PING_GLIDE_S = 0.9

local SPEAKER = {
	atlas = { name = Data.MENTOR, color = UITheme.CYAN },
	vex = { name = Data.RIVAL, color = UITheme.TEXT_2 }, -- (round 5: no side colours)
}

--- (this fork: story) The beats Data/Campaign knows (a newer beat is played only when the data has it).
local HAS_BEAT: { [string]: boolean } = {}
for _, key in (if type(Data.BEATS) == "table" then Data.BEATS else {}) do
	HAS_BEAT[key] = true
end

--- (this fork: story) Who says `line`: the cast's character (Data/Campaign CAST: name, colour, face);
--- with data that has no cast, or a `who` it does not know, one of the two names above (`default`).
--- -> { name (as written: sentence case), color (the accent), text (the name's colour), face (what a
--- portrait shows) }
local function speaker_of(line: any, level: any, default: any): any
	local who = if type(line) == "table" then line.who else nil
	local i = StoryCast.info(who, level)
	if i.known then
		return {
			name = i.name,
			color = i.color,
			text = i.text,
			face = if i.player then StoryCast.PLAYER else i.id,
		}
	end
	local old = SPEAKER[who] or default or SPEAKER.atlas
	return { name = old.name, color = old.color, text = old.color, face = if old == SPEAKER.vex then "vex" else "atlas" }
end

--- (this fork: story) The lines of a mission's fail scene that somebody says (the result panel after a
--- loss shows up to three), or none when the data has no such scene.
local function fail_lines(level: any): { any }
	local out = {}
	local scenes = if type(level) == "table" then level.scenes else nil
	local scene = if type(scenes) == "table" then scenes.fail else nil
	local steps = if type(scene) == "table" then scene.steps else nil
	if type(steps) ~= "table" then
		return out
	end
	for _, step in ipairs(steps) do
		if type(step) == "table" and type(step.who) == "string" and type(step.text) == "string" and step.text ~= "" then
			table.insert(out, step)
			if #out >= 3 then
				break
			end
		end
	end
	return out
end

function CampaignRun.new(c: any, ui: any)
	local self = setmetatable({}, CampaignRun.__mt)
	W.Control._init(self)
	self.ctx = c
	self.ui = ui
	self.active = false
	self.level = nil :: any
	self.result_open = false
	self.changed = Signal.new()
	self.missions = Signal.new()
	--- the match being waited for after start(), the mission's match, the one it replaces
	self._waiting = false
	self._wait_t = 0.0
	self._state = nil :: any
	self._old_state = nil :: any
	--- "won" | "lost" once the mission is decided, why it was lost, its stars and match minutes
	self._outcome = nil :: string?
	self._why = ""
	self._stars = 0
	self._minutes = 0.0
	self._shown = false
	self._fired = {} :: { [string]: boolean }
	self._queue = {} :: { any }
	self._radio_t = 0.0
	self._gap_t = 0.0
	self._wall = 0.0
	self._play_t = 0.0
	self._dead_t = 0.0
	self._poll_t = 0.0
	self._pill_t = 0.0
	self._base_tiles = nil :: number?
	self._kills = 0
	self._was_training = false
	self._vex = 0
	--- (this fork: story) the mission had a star when it was started (no outro again), the missions
	--- whose outro played this session, whether the cutscene on screen is this run's, and the race
	--- rival's name on the pill (the mission's boss) and in the result's reason
	self._won_before = false
	self._outros = {} :: { [string]: boolean }
	self._in_scene = false
	self._rival_tag = "Vex"
	self._rival_name = Data.RIVAL
	--- (this fork: story) the mission's events this run, the gap after a card, the event whose card is
	--- up (its moves wait for it), what the last one did (dev)
	self.moment_open = false
	self._ev_run = StoryEvents.new_run({})
	self._ev_gap = 0.0
	self._ev_plan = nil :: any
	self._ev_last = ""
	--- (round 5) the mission's objectives this run (ObjectiveRun), the bonus flags of the result, the
	--- one-off radio lines (the lend, "goal reached, one job left")
	self._obj = nil :: any
	self._bonus = {} :: { [number]: boolean }
	self._obj_said = {} :: { [string]: boolean }
	self:set_anchors_and_offsets_preset(W.PRESET_FULL_RECT)
	self:set_mouse_filter(W.MOUSE_IGNORE)
	-- the pill and the radio live in the HUD layer, under every window
	local hud = W.Control.new()
	hud.name = "CampaignHud"
	hud:set_anchors_and_offsets_preset(W.PRESET_FULL_RECT)
	hud:set_mouse_filter(W.MOUSE_IGNORE)
	self.hud = hud
	-- (round 5) the objectives' spots on the map: first, under the pill and the radio
	self._marks = ObjectiveMarkers.new(c)
	-- (the arrows stay under the goal pill and off the bottom bar; the cards that come and go under
	-- the pill, the radio and the toasts, do not move them)
	self._marks.safe = function(): any
		local area = c:clear_rect()
		local top = area.Min.Y
		local pill = self._pill
		if pill ~= nil and pill.visible then
			top = math.max(top, pill:get_global_rect().Max.Y)
		end
		local bottom = area.Max.Y
		local bar = ui.bar
		if bar ~= nil and bar.visible and type(bar.top_edge) == "function" then
			local edge = tonumber(bar:top_edge())
			if edge ~= nil and edge > top + 80 then
				bottom = math.min(bottom, edge)
			end
		end
		local m = ObjectiveMarkers.MARGIN
		return UICtx.rect(area.Min.X + m, top + m, math.max(40, area.Width - 2 * m), math.max(40, bottom - top - 2 * m))
	end
	hud:add_child(self._marks)
	self:_build_pill()
	self:_build_radio()
	self:_build_result()
	-- (this fork: story) the events' card, ping and effects: the HUD layer's top (over the HUD's own
	-- cards, under every window: the game menu opened over a card is usable)
	self._moment = StoryMoment.new(c)
	self._moment.bar_top = function(): number?
		local bar = ui.bar
		if bar ~= nil and bar.visible and type(bar.top_edge) == "function" then
			return bar:top_edge()
		end
		return nil
	end
	hud:add_child(self._moment)
	--- the claim that rides on the solo report (Session.solo_extra)
	self._extra = function(left: boolean): any
		return self:_claim(left)
	end
	ProgressStore.changed:Connect(function()
		if self.result_open then
			self:_show_rewards()
		end
	end)
	self:set_process(true)
	return self
end

-- ---------------------------------------------------------------------------------------------
-- The goal pill
-- ---------------------------------------------------------------------------------------------

function CampaignRun._build_pill(self)
	local T = UITheme
	local pill = GlassPanel.new(12.0, 6.0, T.R_MD, true, 14)
	pill.name = "MissionGoal"
	pill:set_mouse_filter(W.MOUSE_IGNORE)
	pill:set_border(T.EDGE)
	self._pill = pill
	-- (round 5) the land bar on top, the objectives' rows under it
	local col = T.vbox(5)
	col:set_mouse_filter(W.MOUSE_IGNORE)
	pill:add_child(col)
	local h = T.hbox(6)
	col:add_child(h)
	self._p_you = T.label("0%", 13, 800, T.AMBER)
	self._p_you.size_flags_vertical = W.SHRINK_CENTER
	T.fix_width(self._p_you, T.text_width("100%", 13, 800) + 2.0, W.ALIGN_RIGHT, false)
	h:add_child(self._p_you)
	self._p_bar = FillBar.new(6.0, T.AMBER)
	self._p_bar:set_min_size(Vector2.new(110, 10))
	self._p_bar.size_flags_vertical = W.SHRINK_CENTER
	h:add_child(self._p_bar)
	local target = T.icon_rect("target", 12.0, T.AMBER)
	target.size_flags_vertical = W.SHRINK_CENTER
	h:add_child(target)
	self._p_goal = T.label("25%", 13, 800, T.AMBER)
	self._p_goal.size_flags_vertical = W.SHRINK_CENTER
	h:add_child(self._p_goal)
	-- (round 5: the opponent's name and share, no side colour)
	self._p_vex = T.label("Vex 0%", 12, 700, T.TEXT_2)
	self._p_vex.size_flags_vertical = W.SHRINK_CENTER
	T.fix_width(self._p_vex, T.text_width("Vex 100%", 12, 700) + 2.0, W.ALIGN_LEFT, false)
	h:add_child(self._p_vex)
	h:add_child(T.vdivider(18.0))
	local stars = T.hbox(1)
	stars.size_flags_vertical = W.SHRINK_CENTER
	self._p_stars = {}
	for k = 1, 3 do
		local s = T.icon_rect("star", 12.0, T.GOLD)
		s.size_flags_vertical = W.SHRINK_CENTER
		stars:add_child(s)
		self._p_stars[k] = s
	end
	h:add_child(stars)
	self._p_time = T.label("0:00", 13, 700, T.TEXT)
	self._p_time.size_flags_vertical = W.SHRINK_CENTER
	T.fix_width(self._p_time, T.text_width("88:88", 13, 700) + 2.0, W.ALIGN_LEFT, false)
	h:add_child(self._p_time)
	self._p_line = T.hdivider()
	col:add_child(self._p_line)
	self._tracker = ObjectiveTracker.new()
	col:add_child(self._tracker.box)
	self._p_line:set_visible(false)
	self._tracker.box:set_visible(false)
	self.hud:add_child(pill)
	pill:set_visible(false)
end

--- The pill's numbers: the player's share towards the goal, Vex's mark, the stars still to be had and
--- the time left for the next one down.
function CampaignRun._refresh_pill(self, share: number, vex_share: number, vex_alive: boolean)
	local T = UITheme
	local level = self.level
	local goal = level.goal
	self._p_you:set_text(string.format("%d%%", math.floor(share * 100 + 0.5)))
	self._p_bar:set_target(math.clamp(share / goal, 0.0, 1.0))
	table.clear(self._p_bar.markers)
	local show_vex = self._vex ~= 0 and vex_alive
	if show_vex then
		table.insert(self._p_bar.markers, { v = math.clamp(vex_share / goal, 0.0, 1.0), color = T.TEXT_2 })
		-- (this fork: story) the rival is the mission's boss: his name, not always Vex's
		self._p_vex:set_text(string.format("%s %d%%", self._rival_tag, math.floor(vex_share * 100 + 0.5)))
	end
	self._p_bar:queue_redraw()
	if self._p_vex.visible ~= show_vex then
		self._p_vex:set_visible(show_vex)
		self:_place_hud()
	end
	-- the stars a win would bring now, and how long that stays true
	local minutes = self.ctx:match_seconds() / 60.0
	local stars = Data.stars(level, { won = true, minutes = minutes })
	local par = level.par_minutes
	local deadline = if stars >= 3 then par.three elseif stars == 2 then par.two else nil
	-- (round 5) with objectives: 1 + the bonus objectives that count now; the time left of a par bonus
	if self._obj ~= nil and #self._obj.items > 0 then
		stars = ObjectiveRun.stars_now(self._obj, minutes * 60.0)
		deadline = nil
		for _, item in self._obj.items do
			if item.kind == "par" and minutes <= (tonumber(item.obj.minutes) or 0) then
				deadline = tonumber(item.obj.minutes)
			end
		end
		self._tracker:refresh(self.ctx.compact == true)
		local rows = self._tracker.lines > 0
		if self._tracker.box.visible ~= rows then
			self._tracker.box:set_visible(rows)
			self._p_line:set_visible(rows)
		end
		-- (a row's text or state changed: the pill's size may have)
		local key = self:_obj_key()
		if key ~= self._obj_seen then
			self._obj_seen = key
			self:_place_hud()
		end
	end
	for k = 1, 3 do
		self._p_stars[k]:set_color(if k <= stars then T.GOLD else T.c(T.TEXT, 0.22))
	end
	if deadline ~= nil then
		local left = math.max(0.0, deadline * 60.0 - minutes * 60.0)
		self._p_time:set_text(T.fmt_time(left))
		self._p_time:set_color(if left < 30.0 then T.ORANGE else T.TEXT)
	else
		self._p_time:set_text(T.fmt_time(minutes * 60.0))
		self._p_time:set_color(T.TEXT_3)
	end
end

--- (round 5) What decides the pill's size in the objectives' rows: shown or not, how many, phone or not.
function CampaignRun._obj_key(self): string
	local tr = self._tracker
	return string.format("%s|%d|%s", tostring(tr.box.visible), tr.lines, tostring(self.ctx.compact == true))
end

--- (this fork: story) The race rival's name on the pill: the mission's boss under his short name (on a
--- phone its last word: "Rust" for "Cpt Rust"), and the label's width for it. Data without a cast: "Vex".
function CampaignRun._fit_rival(self)
	local T = UITheme
	local boss = StoryCast.boss(self.level)
	local tag = "Vex"
	if boss ~= nil then
		tag = boss.short
		if self.ctx.compact == true then
			tag = string.match(tag, "(%S+)%s*$") or tag
		end
	end
	if tag == self._rival_fit then
		return
	end
	self._rival_fit = tag
	self._rival_tag = tag
	T.fix_width(self._p_vex, T.text_width(tag .. " 100%", 12, 700) + 2.0, W.ALIGN_LEFT, false)
end

-- ---------------------------------------------------------------------------------------------
-- The radio
-- ---------------------------------------------------------------------------------------------

function CampaignRun._build_radio(self)
	local T = UITheme
	local card = GlassPanel.new(12.0, 8.0, T.R_MD, true, 18)
	card.name = "Radio"
	card:set_accent(T.CYAN)
	card:set_border(T.c(T.CYAN, 0.45))
	self._radio = card
	-- (this fork: story) the speaker's face, left of their name and line
	local row = T.hbox(8)
	card:add_child(row)
	self._r_face = StoryCast.portrait(CampaignRun.RADIO_FACE)
	self._r_face:set_mouse_filter(W.MOUSE_IGNORE)
	self._r_face.size_flags_vertical = W.SHRINK_CENTER
	row:add_child(self._r_face)
	local v = T.vbox(2)
	v.size_flags_vertical = W.SHRINK_CENTER
	row:add_child(v)
	local head = T.hbox(6)
	self._r_light = T.swatch(T.CYAN, 8.0, 4)
	self._r_light.size_flags_vertical = W.SHRINK_CENTER
	head:add_child(self._r_light)
	self._r_name = T.caption(SPEAKER.atlas.name, 11, T.CYAN)
	self._r_name.size_flags_vertical = W.SHRINK_CENTER
	head:add_child(self._r_name)
	v:add_child(head)
	self._r_text = T.label("", 14, 600, T.TEXT)
	self._r_text:set_autowrap(true)
	self._r_text:set_min_size(Vector2.new(250, 0))
	v:add_child(self._r_text)
	-- a tap puts it away (the next line, if one waits, follows)
	card.gui_input:Connect(function(e)
		if e.pressed and self._radio_t > 0.0 then
			self._radio_t = 0.0
			self:_hide_radio()
		end
	end)
	self.hud:add_child(card)
	card:set_visible(false)
end

--- Queues a radio line ({ who, text }).
function CampaignRun._say(self, line: any)
	if type(line) ~= "table" or type(line.text) ~= "string" or line.text == "" then
		return
	end
	table.insert(self._queue, line)
	while #self._queue > CampaignRun.QUEUE do
		table.remove(self._queue, 1)
	end
end

function CampaignRun._show_radio(self, line: any)
	local T = UITheme
	-- (this fork: story) the speaker is the cast's: their name, colour, face and the line's mood
	local who = speaker_of(line, self.level, SPEAKER.atlas)
	self._r_name:set_text(who.name)
	self._r_name:set_color(who.text)
	T.set_swatch_color(self._r_light, who.color)
	self._radio:set_accent(who.color)
	self._radio:set_border(T.c(who.color, 0.45))
	StoryCast.call(self._r_face, "set_character", who.face)
	StoryCast.call(self._r_face, "set_mood", line.mood)
	StoryCast.call(self._r_face, "set_talking", true)
	self._r_text:set_text(line.text)
	self._radio_t = CampaignRun.LINE_S + CampaignRun.CHAR_S * #line.text
	self._radio:set_visible(true)
	self:_place_hud()
	UICtx.pop_in(self._radio, 0.0, 0.94, 0.3, true)
	self.ctx:sfx("toast", -6.0)
end

function CampaignRun._hide_radio(self)
	self._gap_t = CampaignRun.GAP_S
	StoryCast.call(self._r_face, "set_talking", false) -- (this fork: story)
	if self._radio.visible then
		self._radio:set_visible(false)
	end
end

--- The radio's clock: the line on screen runs out, the next one comes after a short pause.
function CampaignRun._step_radio(self, delta: number, quiet: boolean)
	if self._radio_t > 0.0 then
		self._radio_t -= delta
		if self._radio_t <= 0.0 or quiet then
			self._radio_t = 0.0
			self:_hide_radio()
		end
		return
	end
	if self._gap_t > 0.0 then
		self._gap_t -= delta
		return
	end
	if not quiet and #self._queue > 0 then
		self:_show_radio(table.remove(self._queue, 1))
	end
end

-- ---------------------------------------------------------------------------------------------
-- The result panel
-- ---------------------------------------------------------------------------------------------

function CampaignRun._build_result(self)
	local T = UITheme
	-- (a Shade: a plain ColorRect lets a press through to the buttons under it)
	local dim = W.Shade.new(T.rgba(0.01, 0.015, 0.05, 0.62))
	dim:set_anchors_and_offsets_preset(W.PRESET_FULL_RECT)
	dim:set_mouse_filter(W.MOUSE_STOP)
	self._res_dim = dim
	self:add_child(dim)
	dim:set_visible(false)
	local panel = GlassPanel.new(26.0, 18.0, 18, true, 34)
	panel.name = "MissionResult"
	panel:set_tint(T.c(T.WINDOW, 0.96))
	self._res = panel
	self:add_child(panel)
	panel:set_visible(false)
	local v = T.vbox(8)
	self._res_v = v
	panel:add_child(v)
	self._res_kicker = T.caption("Mission complete", 12, T.AMBER)
	self._res_kicker:set_alignment(W.ALIGN_CENTER)
	v:add_child(self._res_kicker)
	self._res_title = T.label("", 26, 800, T.TEXT)
	self._res_title:set_alignment(W.ALIGN_CENTER)
	v:add_child(self._res_title)
	local stars = T.hbox(8)
	stars.size_flags_horizontal = W.SHRINK_CENTER
	self._res_stars_row = stars
	self._res_stars = {}
	for k = 1, 3 do
		local s = T.icon_rect("star", 40.0, T.GOLD)
		stars:add_child(s)
		self._res_stars[k] = s
	end
	v:add_child(stars)
	self._res_time = T.label("", 13, 600, T.TEXT_2)
	self._res_time:set_alignment(W.ALIGN_CENTER)
	v:add_child(self._res_time)
	-- (round 5) a first win's unit (its icon and name), then how the objectives ended
	local unit = GlassPanel.new(14.0, 8.0, T.R_SM + 2, false, 0)
	unit:set_mouse_filter(W.MOUSE_IGNORE)
	unit:set_tint(T.c(T.AMBER, 0.12))
	unit:set_border(T.c(T.AMBER, 0.45))
	unit:set_sheen(false)
	unit.size_flags_horizontal = W.SHRINK_CENTER
	local uh = T.hbox(10)
	uh:set_mouse_filter(W.MOUSE_IGNORE)
	unit:add_child(uh)
	self._res_unit_icon = T.icon_rect("star", 30.0, T.AMBER)
	self._res_unit_icon.size_flags_vertical = W.SHRINK_CENTER
	uh:add_child(self._res_unit_icon)
	local uv = T.vbox(1)
	uv.size_flags_vertical = W.SHRINK_CENTER
	uh:add_child(uv)
	self._res_unit_name = T.label("", 16, 800, T.TEXT)
	uv:add_child(self._res_unit_name)
	self._res_unit_note = T.label("Yours in every match from now on", 12, 600, T.TEXT_2)
	uv:add_child(self._res_unit_note)
	self._res_unit = unit
	v:add_child(unit)
	unit:set_visible(false)
	local ob = GlassPanel.new(12.0, 7.0, T.R_SM + 2, false, 0)
	ob:set_mouse_filter(W.MOUSE_IGNORE)
	ob:set_tint(T.FILL)
	ob:set_border(T.CLEAR)
	ob:set_sheen(false)
	self._res_obj_box = ob
	self._res_obj = ObjectiveTracker.new()
	ob:add_child(self._res_obj.box)
	v:add_child(ob)
	ob:set_visible(false)
	-- Atlas' word, and Vex's after a win
	-- (this fork: story) each with the speaker's small portrait; after a loss the boxes hold the
	-- mission's fail scene (up to three lines: the third box is for that)
	local function word(color: any): (any, any, any, any)
		local box = GlassPanel.new(12.0, 7.0, T.R_SM + 2, false, 0)
		box:set_mouse_filter(W.MOUSE_IGNORE)
		box:set_tint(T.FILL)
		box:set_border(T.CLEAR)
		box:set_accent(color)
		box:set_sheen(false)
		local row = T.hbox(8)
		box:add_child(row)
		local face = StoryCast.portrait(CampaignRun.RESULT_FACE)
		face:set_mouse_filter(W.MOUSE_IGNORE)
		face.size_flags_vertical = W.SHRINK_CENTER
		row:add_child(face)
		local bv = T.vbox(1)
		bv.size_flags_vertical = W.SHRINK_CENTER
		row:add_child(bv)
		local name = T.caption("", 10, color)
		bv:add_child(name)
		local text = T.label("", 14, 600, T.TEXT)
		text:set_autowrap(true)
		bv:add_child(text)
		return box, name, text, face
	end
	self._res_word, self._res_word_name, self._res_word_text, self._res_word_face = word(T.CYAN)
	v:add_child(self._res_word)
	self._res_sting, self._res_sting_name, self._res_sting_text, self._res_sting_face = word(T.TEXT_2)
	v:add_child(self._res_sting)
	self._res_third, self._res_third_name, self._res_third_text, self._res_third_face = word(T.CYAN)
	v:add_child(self._res_third)
	self._res_third:set_visible(false)
	-- the Stars: what the match paid, and the mission's reward
	local pay = T.hbox(14)
	pay.size_flags_horizontal = W.SHRINK_CENTER
	self._res_pay = pay
	local function chip(caption: string): (any, any)
		local box = T.hbox(5)
		local icon = T.icon_rect("star", 14.0, T.GOLD)
		icon.size_flags_vertical = W.SHRINK_CENTER
		box:add_child(icon)
		local l = T.label(caption, 14, 700, T.GOLD)
		l.size_flags_vertical = W.SHRINK_CENTER
		box:add_child(l)
		return box, l
	end
	self._res_match, self._res_match_l = chip("")
	pay:add_child(self._res_match)
	self._res_bonus, self._res_bonus_l = chip("")
	pay:add_child(self._res_bonus)
	v:add_child(pay)
	-- the buttons: the way on first
	local buttons = T.hbox(8)
	buttons.size_flags_horizontal = W.SHRINK_CENTER
	self._res_buttons = buttons
	self._res_main = T.button("Next mission", "PrimaryButton", "", 48.0)
	self._res_main:set_min_size(Vector2.new(190, 48))
	self._res_main.pressed:Connect(function()
		self:_on_main()
	end)
	buttons:add_child(self._res_main)
	self._res_second = T.button("Retry", "GlassButton", "", 48.0)
	self._res_second:set_min_size(Vector2.new(104, 48))
	self._res_second.pressed:Connect(function()
		self:_on_second()
	end)
	buttons:add_child(self._res_second)
	self._res_home = T.button("Home", "GhostButton", "", 48.0)
	self._res_home:set_min_size(Vector2.new(80, 48))
	self._res_home.pressed:Connect(function()
		self.ctx:sfx("click")
		self:_close_result()
		self.ctx:session_call("leave_match")
	end)
	buttons:add_child(self._res_home)
	v:add_child(buttons)
end

--- The main button: the next mission after a win (the missions after the last one), again after a loss.
function CampaignRun._on_main(self)
	local level = self.level
	if level == nil then
		return
	end
	self.ctx:sfx("confirm")
	if self._outcome == "won" then
		self:_close_result()
		self.missions:Fire(Data.next(level.id) or level.id)
	else
		self:_again()
	end
end

--- The second button: again after a win, the missions after a loss.
function CampaignRun._on_second(self)
	local level = self.level
	if level == nil then
		return
	end
	self.ctx:sfx("click")
	if self._outcome == "won" then
		self:_again()
	else
		self:_close_result()
		self.missions:Fire(level.id)
	end
end

--- Retry: through UIRoot's restart (its hook starts this mission again), so the match on screen stays
--- frozen under the "new world" chip while the next one is built.
function CampaignRun._again(self)
	local ui = self.ui
	if type(ui._restart_solo) == "function" then
		ui:_restart_solo(self.level.difficulty)
	else
		self:retry()
	end
end

function CampaignRun._open_result(self)
	local T = UITheme
	local ctx = self.ctx
	local level = self.level
	local won = self._outcome == "won"
	local compact = ctx.compact == true
	self._shown = true
	self._radio_t = 0.0
	table.clear(self._queue)
	self._radio:set_visible(false)
	self._pill:set_visible(false)
	self._res_kicker:set_text(string.format("Mission %d %s", level.number, if won then "complete" else "failed"))
	self._res_kicker:set_color(if won then T.AMBER else T.RED)
	self._res_title:set_text(level.title)
	self._res_title:set_font_size(if compact then 22 else 26)
	local size = if compact then 30.0 else 42.0
	for k = 1, 3 do
		local s = self._res_stars[k]
		s:set_min_size(Vector2.new(size, size))
		s:set_color(if won and k <= self._stars then T.GOLD else T.c(T.TEXT, 0.16))
	end
	self._res_stars_row:set_visible(won)
	local secs = self._minutes * 60.0
	local run = self._obj
	local has_obj = run ~= nil and #run.items > 0
	if won and has_obj then
		-- (round 5) the stars come from the bonus objectives
		local n, of = 0, 0
		for _, item in run.items do
			if item.slot >= 1 then
				of += 1
				if self._bonus[item.slot] == true then
					n += 1
				end
			end
		end
		self._res_time:set_text(string.format("Your time %s  |  Bonus objectives %d / %d", T.fmt_time(secs), n, of))
	elseif self._why == "objective" and has_obj then
		local m = ObjectiveRun.main_item(run)
		self._res_time:set_text("Objective failed: " .. (if m ~= nil then m.text else ""))
	elseif won then
		local par = level.par_minutes
		local more = if self._stars >= 3
			then "the best time!"
			elseif self._stars == 2 then string.format("3 stars: win in %s min", tostring(par.three))
			else string.format("2 stars: win in %s min", tostring(par.two))
		self._res_time:set_text(string.format("Your time %s  |  %s", T.fmt_time(secs), more))
	elseif self._why == "race" then
		-- (this fork: story) the race's rival is the mission's boss
		self._res_time:set_text(string.format("%s held %d%% of the map first", self._rival_name, math.floor(level.goal * 100 + 0.5)))
	elseif self._why == "conquered" then
		self._res_time:set_text("Your capital fell")
	else
		self._res_time:set_text("The map went to somebody else")
	end
	local text_w = if compact then 400 else 430
	local text_size = if compact then 13 else 14
	-- (round 5) a first win's unit, and the objectives' rows as they ended
	local unit = if won and not self._won_before then Ops.unit_of(level.id) else nil
	self._res_unit:set_visible(unit ~= nil)
	if unit ~= nil then
		self._res_unit_icon:set_icon(if UITheme.icon(unit.icon) ~= nil then unit.icon else "star")
		self._res_unit_name:set_text("New unit unlocked: " .. tostring(unit.title))
		self._res_unit_name:set_font_size(if compact then 14 else 16)
		self._res_unit_note:set_font_size(if compact then 11 else 12)
	end
	self._res_obj:set_run(if has_obj then run else nil)
	self._res_obj:refresh(compact)
	self._res_obj.box:set_min_size(Vector2.new(text_w, 0))
	self._res_obj_box:set_visible(self._res_obj.lines > 0)
	self._res_word_text:set_font_size(text_size)
	self._res_sting_text:set_font_size(text_size)
	self._res_third_text:set_font_size(text_size)
	self._res_time:set_visible(true)
	local line = level.beats[if won then "victory" else "defeat"]
	local sting = if won then level.beats.sting else nil
	local third = nil
	-- (this fork: story) after a loss: what the mission's fail scene says, in place of the one fixed
	-- line (old data without such a scene keeps that line)
	if not won then
		local said = fail_lines(level)
		if #said > 0 then
			line, sting, third = said[1], said[2], said[3]
		end
	end
	-- (this fork: story) a box: the speaker's name and colour from the cast, their face, the line
	local face_px = if compact then CampaignRun.RESULT_FACE_COMPACT else CampaignRun.RESULT_FACE
	local function put(box: any, name: any, text: any, face: any, l: any, default: any)
		box:set_visible(l ~= nil)
		if l == nil then
			return
		end
		local who = speaker_of(l, level, default)
		name:set_text(who.name)
		name:set_color(who.text)
		box:set_accent(who.color)
		text:set_text(l.text)
		text:set_min_size(Vector2.new(text_w, 0))
		StoryCast.call(face, "set_size", face_px)
		StoryCast.call(face, "set_character", who.face)
		StoryCast.call(face, "set_mood", l.mood)
	end
	put(self._res_word, self._res_word_name, self._res_word_text, self._res_word_face, line, SPEAKER.atlas)
	put(self._res_sting, self._res_sting_name, self._res_sting_text, self._res_sting_face, sting, SPEAKER.vex)
	put(self._res_third, self._res_third_name, self._res_third_text, self._res_third_face, third, SPEAKER.atlas)
	-- the buttons
	local next_id = Data.next(level.id)
	if won then
		self._res_main:set_text(if next_id ~= nil then "Next mission" else "Missions")
		self._res_second:set_text("Retry")
	else
		self._res_main:set_text("Retry")
		self._res_second:set_text("Missions")
	end
	local bh = if compact then 44.0 else 48.0
	self._res_main:set_min_size(Vector2.new(if compact then 170 else 190, bh))
	self._res_second:set_min_size(Vector2.new(if compact then 96 else 104, bh))
	self._res_home:set_min_size(Vector2.new(if compact then 72 else 80, bh))
	self._res_v:set_separation(if compact then 5 else 8)
	self._res:set_padding(if compact then 18.0 else 26.0, if compact then 12.0 else 18.0, if compact then 18.0 else 26.0, if compact then 12.0 else 18.0)
	self._award_seen = nil
	self._bonus_seen = nil
	-- (the reward that counts is the server's answer to THIS result: a list that arrives from now on)
	-- (this fork: story) "now" is when the report went out (_present): after an outro the answer has
	-- long arrived when the panel opens, and must still count as new
	local mark = self._rewards_mark
	self._rewards_mark = nil
	self._rewards_before = if mark ~= nil then mark.list else ProgressStore.last_rewards()
	self:_show_rewards()
	self._res_dim:set_visible(true)
	self._res:set_visible(true)
	self.result_open = true
	self:_place_result()
	self._res_dim:set_modulate_a(0.0)
	W.fade(self._res_dim, 1.0, 0.35)
	UICtx.pop_in(self._res, 0.0, 0.94, 0.35)
	if unit ~= nil then
		UICtx.pop_in(self._res_unit, 0.35 + 0.28 * self._stars, 0.8, 0.4, true)
	end
	if won then
		ctx:sfx("unlock", -3.0)
		-- the stars land one after the other
		for k = 1, self._stars do
			local s = self._res_stars[k]
			UICtx.pop_in(s, 0.35 + 0.28 * (k - 1), 0.6, 0.4, true)
			W.timer(0.35 + 0.28 * (k - 1), function()
				if self.result_open then
					ctx:sfx("star_get", -4.0)
				end
			end)
		end
	elseif self._why == "race" then
		ctx:sfx("defeat")
	end
	self.changed:Fire()
end

--- The Stars under the result: what the match paid (Session's last payout) and the mission's reward
--- (the server's answer in UI/ProgressStore). Each shows when it has arrived.
function CampaignRun._show_rewards(self)
	local level = self.level
	if level == nil then
		return
	end
	local sess = self.ctx.session
	local award = if sess ~= nil then sess.last_award else nil
	local total = if type(award) == "table" then math.floor(tonumber(award.total) or 0) else 0
	local bonus = 0
	local rewards = ProgressStore.last_rewards()
	if self._outcome == "won" and rewards ~= self._rewards_before then
		for _, r in rewards do
			if r.key == "mission:" .. level.id then
				bonus += r.stars
			end
		end
	end
	local changed = false
	if (total > 0) ~= self._res_match.visible then
		self._res_match:set_visible(total > 0)
		changed = true
	end
	if total > 0 and self._award_seen ~= total then
		self._award_seen = total
		self._res_match_l:set_text(string.format("Match +%s", UICtx.commas(total)))
		changed = true
	end
	if (bonus > 0) ~= self._res_bonus.visible then
		self._res_bonus:set_visible(bonus > 0)
		changed = true
	end
	if bonus > 0 and self._bonus_seen ~= bonus then
		self._bonus_seen = bonus
		self._res_bonus_l:set_text(string.format("Mission +%s", UICtx.commas(bonus)))
		if self.result_open then
			self.ctx:sfx("star_get", -6.0)
		end
		changed = true
	end
	local any = total > 0 or bonus > 0
	if self._res_pay.visible ~= any then
		self._res_pay:set_visible(any)
		changed = true
	end
	if changed and self.result_open then
		self:_place_result()
	end
end

function CampaignRun._close_result(self)
	if not self.result_open then
		return
	end
	self.result_open = false
	self._res_dim:set_visible(false)
	self._res:set_visible(false)
	self.changed:Fire()
end

function CampaignRun._place_result(self)
	local area = self.ctx:clear_rect()
	self._res:reset_size()
	local sz = self._res:get_combined_minimum_size()
	-- a short screen: Vex's word goes first, then the line under the stars (the stars, Atlas' word,
	-- the Stars and the buttons always show)
	-- (this fork: story) a fail scene's third line goes before all of them
	for _, part in { self._res_third, self._res_sting, self._res_obj_box, self._res_time } do
		if sz.Y > area.Height - 4.0 and part.visible then
			part:set_visible(false)
			self._res:reset_size()
			sz = self._res:get_combined_minimum_size()
		end
	end
	local p = area.Min + (Vector2.new(area.Width, area.Height) - sz) * 0.5
	local x = math.floor(p.X + 0.5)
	local y = math.floor(math.max(p.Y, area.Min.Y + 2.0) + 0.5)
	self._res:set_offsets(x, y, x, y)
	self._res:reset_size()
end

-- ---------------------------------------------------------------------------------------------
-- Layout
-- ---------------------------------------------------------------------------------------------

--- The pill sits top centre: beside the top bar's buttons on a phone when there is room (its status
--- pill is in the right corner there), else under the top row; under the status pill on a desktop.
--- The radio goes under it (where the tutorial's card goes: clear of the map's middle and the bar).
--- The pill's and the radio card's SIZES for this screen. Their places are not set here: see _place_hud.
function CampaignRun._size_hud(self)
	local compact = self.ctx.compact == true
	if self._pill.visible then
		self._p_bar:set_min_size(Vector2.new(if compact then 74 else 120, 10))
		self:_fit_rival() -- (this fork: story) the rival's label: as wide as the boss's name
		self._tracker:refresh(compact) -- (round 5) the objectives' rows: their font for this screen
		self._pill:reset_size()
	end
	if self._radio.visible then
		-- (this fork: story) the speaker's portrait
		StoryCast.call(self._r_face, "set_size", if compact then CampaignRun.RADIO_FACE_COMPACT else CampaignRun.RADIO_FACE)
		self._r_text:set_font_size(if compact then 13 else 14)
		self._r_text:set_min_size(Vector2.new(if compact then 230 else 290, 0))
		self._radio:reset_size()
	end
end

--- The pill and the radio card are two cards of the top centre column: UIRoot._stack_top places them
--- with the tutorial's card, the passport's toast and the notices, each under the one before and clear
--- of the status pill and the button row (the owner's screenshot of 2026-12-03 had them on each other).
--- Call this whenever one of the two is shown, hidden or gets new text.
function CampaignRun._place_hud(self)
	self:_size_hud()
	local ctx = self.ctx
	if ctx:restack_top() then
		return
	end
	-- (no UI root, as in a test: the two under each other at the top centre)
	local vp, ins = ctx.vp, ctx.insets
	local y = ins.y + 74.0
	for _, node in { self._pill, self._radio } do
		if node.visible then
			local sz = node:get_combined_minimum_size()
			local x = math.clamp((vp.X - sz.X) * 0.5, ins.x + 8.0, math.max(ins.x + 8.0, vp.X - ins.z - sz.X - 8.0))
			UICtx.move_node(node, Vector2.new(math.floor(x), math.floor(y)))
			y += sz.Y + 6.0
		end
	end
end

function CampaignRun.apply_layout(self)
	if not self.active then
		return
	end
	self:_place_hud()
	self._moment:apply_layout() -- (this fork: story)
	if self.result_open then
		self:_place_result()
	end
end

-- ---------------------------------------------------------------------------------------------
-- Starting a mission
-- ---------------------------------------------------------------------------------------------

--- (this fork: story) One "campaign" analytics event (server/Analytics.CAMPAIGN: mission_lost,
--- mission_quit), sent once when it happens; `id` is the mission id.
function CampaignRun._report(self, action: string, id: string?)
	local ctx = self.ctx
	W.guard("CampaignRun report", function()
		ctx:session_call("report", { "campaign", action, id })
	end)
end

--- (this fork: story) The mission's match is on screen and not decided: leaving it now is a quit.
function CampaignRun._undecided(self): boolean
	return self.active and self.level ~= nil and not self._waiting and self._state ~= nil and self._outcome == nil
end

--- Starts mission `level_id`'s match (from the title, or in place of the match on screen). False when
--- it is not open to the player or a world is being built already.
function CampaignRun.start(self, level_id: string): boolean
	local ctx = self.ctx
	local ui = self.ui
	local level = Data.get(level_id)
	if level == nil or not Data.unlocked(ProgressStore.campaign(), level.id) then
		return false
	end
	if ctx.session == nil or ctx:session_call("is_building") == true then
		return false
	end
	-- (this fork: story) a mission on screen, not decided, that this one replaces was quit
	if self:_undecided() then
		self:_report("mission_quit", self.level.id)
	end
	self:_close_result()
	self:_quiet()
	self:_events_stop() -- (this fork: story) the old match's card goes with it
	local tut = ui.tutorial
	if tut ~= nil and tut.active then
		tut:stop("left")
	end
	-- waiting in line for a public match (Quick Play): out of it first (as UIRoot._on_play_solo does)
	if ui.title ~= nil and type(ui.title.public_busy) == "function" and ui.title:public_busy() then
		ctx:session_call("leave_line")
	end
	self._old_state = ctx.state
	ui._solo_msec = UICtx.msec()
	-- (a mission won before is played again for its stars: its steps are known, the match alone)
	local again = (tonumber(ProgressStore.campaign()[level.id]) or 0) > 0
	-- (2026-12-05) not for a player who finished the tutorial already (a new player's first match is
	-- the tutorial, and its NEXT MATCH screen offers the Campaign right after): the mission alone
	local trained = ctx:setting("tutorial", "") == "done"
	if level.tutorial and tut ~= nil and not again and not trained then
		-- the game's own tutorial on this mission's map (as UIRoot.start_tutorial starts it), with
		-- Major Atlas named on its card; the first time, its Stars are on the last card
		local first = ctx:setting("tutorial", "") ~= "done"
		tut.dress = {
			speaker = Data.MENTOR,
			done = if first
				then string.format("Training complete! +%s Stars\nNow win the mission, Commander", UICtx.commas(TutorialData.STARS))
				else "Training complete!\nNow win the mission, Commander",
		}
		ctx:set_setting("tutorial", "started")
		ui.coach.muted = true
		ui.coach:clear()
		tut:begin()
	elseif tut ~= nil then
		tut.dress = nil
	end
	-- (round 5) the level's opts with the allies its objectives bring and the units it lends
	ctx:session_call("start_solo", { level.difficulty, level.map, ObjectiveRun.opts(level) })
	-- (set after the call: the report of a match this one replaces is that match's own)
	self.level = level
	self.active = true
	self._waiting = true
	self._wait_t = 0.0
	self._state = nil
	self._outcome = nil
	self._shown = false
	self._won_before = again -- (this fork: story) a mission won before has no outro again
	ctx.session.solo_extra = self._extra
	return true
end

--- The same mission again.
function CampaignRun.retry(self): boolean
	local level = self.level
	if level == nil then
		return false
	end
	return self:start(level.id)
end

--- The mission is over and its match is still the one on screen (behind the result, or behind the
--- mission window: closing that leaves for the title).
function CampaignRun.finished_here(self): boolean
	return self.active and self._outcome ~= nil and self._state ~= nil and self._state == self.ctx.state
end

function CampaignRun._quiet(self)
	table.clear(self._queue)
	self._radio_t = 0.0
	self._gap_t = 0.0
	StoryCast.call(self._r_face, "set_talking", false) -- (this fork: story)
	if self._radio.visible then
		self._radio:set_visible(false)
	end
	if self._pill.visible then
		self._pill:set_visible(false)
	end
	self._marks:clear() -- (round 5)
	self._marks_key = nil
end

--- The mission's match is on screen: the run's clocks start, the game's result screen and the status
--- bar's goal are the mission's.
function CampaignRun._bind(self, s: any)
	local ui = self.ui
	local sess = self.ctx.session
	self._waiting = false
	self._state = s
	self._old_state = nil
	self._outcome = nil
	self._why = ""
	self._stars = 0
	self._minutes = 0.0
	self._shown = false
	table.clear(self._fired)
	self:_quiet()
	self._wall = 0.0
	self._play_t = 0.0
	self._dead_t = 0.0
	self._poll_t = 0.0
	self._pill_t = 0.0
	self._base_tiles = nil
	self._kills = 0
	self._was_training = false
	local rivals = if sess ~= nil and type(sess.rivals) == "table" then sess.rivals else {}
	self._vex = tonumber(rivals[1]) or 0
	-- (this fork: story) rival 1 is this mission's boss: his name on the pill and in the result
	local boss = StoryCast.boss(self.level)
	self._rival_name = if boss ~= nil then boss.name else Data.RIVAL
	self:_fit_rival()
	self._in_scene = false
	self:_events_reset() -- (this fork: story) a new run of the mission's events
	-- (round 5) a new run of the mission's objectives
	self._obj = ObjectiveRun.new(self.level.id)
	self._obj_view = nil
	self._obj_seen = nil
	self._bonus = {}
	table.clear(self._obj_said)
	self._tracker:set_run(self._obj)
	self._p_line:set_visible(self._tracker.lines > 0)
	self._p_goal:set_text(string.format("%d%%", math.floor(self.level.goal * 100 + 0.5)))
	if ui.top ~= nil and type(ui.top.set_goal) == "function" then
		ui.top:set_goal(self.level.goal)
	end
	if ui.over ~= nil then
		ui.over.gate = function(kind: string): boolean
			return self:_gate(kind)
		end
	end
end

--- The mission's match is gone (left, replaced, the title is back): nothing of the run stays.
function CampaignRun._end(self)
	local ui = self.ui
	local sess = self.ctx.session
	-- (this fork: story) gone before it was decided: the player quit it
	if self:_undecided() then
		self:_report("mission_quit", self.level.id)
	end
	self.active = false
	self.level = nil
	self._waiting = false
	self._state = nil
	self._old_state = nil
	self._outcome = nil
	self._shown = false
	self:_quiet()
	self:_events_stop() -- (this fork: story)
	self:_close_result()
	self._obj = nil -- (round 5)
	self._obj_view = nil
	self._tracker:set_run(nil)
	if sess ~= nil and sess.solo_extra == self._extra then
		sess.solo_extra = nil
	end
	if ui.top ~= nil and type(ui.top.set_goal) == "function" then
		ui.top:set_goal(nil)
	end
	if ui.over ~= nil then
		ui.over.gate = nil
	end
	if ui.tutorial ~= nil then
		ui.tutorial.dress = nil
	end
	-- (this fork: story) this run's outro is still on screen over a match that is gone: it ends too
	if self._in_scene then
		self._in_scene = false
		local story = self.ctx.story
		if story ~= nil and story.is_open then
			story:skip(true) -- (not the player's Skip: no "scene_skip" report)
		end
	end
end

-- ---------------------------------------------------------------------------------------------
-- Won or lost
-- ---------------------------------------------------------------------------------------------

--- The tutorial's steps (mission 1) are still running, or its last card is still up.
function CampaignRun._training(self): boolean
	local tut = self.ui.tutorial
	return self.level ~= nil
		and self.level.tutorial == true
		and tut ~= nil
		and (tut.active == true or (tonumber(tut._ending) or 0.0) > 0.0)
end

--- Is the mission decided? "won" / "lost" and why, or nil while it goes on. `now`: no waiting (the
--- solo report is going out this instant).
function CampaignRun._judge(self, now: boolean): (string?, string?)
	local ctx = self.ctx
	local s = self._state
	local level = self.level
	if s == nil or level == nil or s ~= ctx.state then
		return nil, nil
	end
	local me = ctx:me()
	local o = ctx:my()
	if me == 0 or o == nil or not o.spawned then
		return nil, nil
	end
	if not o.alive then
		if now or self._dead_t >= CampaignRun.FALL_S then
			return "lost", "conquered"
		end
		return nil, nil
	end
	if s.phase == Defs.PHASE_OVER then
		if s.winner == me then
			return "won", nil
		end
		return "lost", "over"
	end
	if s.phase ~= Defs.PHASE_PLAYING then
		return nil, nil
	end
	-- (round 5) the main objective failed (the ally fell, the countdown ran out...): lost
	if self._obj ~= nil and ObjectiveRun.main_failed(self._obj) then
		return "lost", "objective"
	end
	-- (round 5) the land goal AND the main objective (done, or an ally still standing)
	if ctx:win_share(me) >= level.goal - 1e-4 and (self._obj == nil or ObjectiveRun.main_ok(self._obj)) then
		if now or (not self:_training() and self._wall >= CampaignRun.MIN_WALL_S) then
			return "won", nil
		end
		return nil, nil
	end
	if level.race and self._vex ~= 0 then
		local v = s:get_owner(self._vex)
		if v ~= nil and v.alive and ctx:win_share(self._vex) >= level.goal then
			return "lost", "race"
		end
	end
	return nil, nil
end

--- The mission is decided: its stars and time are fixed here, once.
function CampaignRun._settle(self, outcome: string, why: string?)
	if self._outcome ~= nil or self.level == nil then
		return
	end
	self._outcome = outcome
	self._why = why or ""
	self._minutes = self.ctx:match_seconds() / 60.0
	self._stars = if outcome == "won" then Data.stars(self.level, { won = true, minutes = self._minutes }) else 0
	-- (round 5) with objectives: 1 + the bonus objectives that count at the win; the rows say how it ended
	self._bonus = {}
	local run = self._obj
	if run ~= nil and #run.items > 0 then
		local t = self._minutes * 60.0
		if outcome == "won" then
			self._bonus = ObjectiveRun.bonus_done(run, t)
			self._stars = ObjectiveRun.stars_now(run, t)
			for _, item in run.items do
				if item.state ~= "done" and item.state ~= "failed" then
					local ok = if item.slot == 0 then true else self._bonus[item.slot] == true
					item.state = if ok then "done" else "failed"
				end
			end
		end
	end
end

--- Session.solo_extra: the mission's result for the solo report going out now.
function CampaignRun._claim(self, left: boolean): any
	local level = self.level
	if level == nil or self._waiting or self._state == nil then
		return nil
	end
	if self._outcome == nil and not left then
		local outcome, why = self:_judge(true)
		if outcome ~= nil then
			self:_settle(outcome, why)
		end
	end
	local won = self._outcome == "won"
	return {
		level = level.id,
		won = won,
		stars = if won then self._stars else 0,
		minutes = if self._outcome ~= nil then self._minutes else self.ctx:match_seconds() / 60.0,
		-- (round 5) the bonus objectives done at the win: the server caps the stars by them
		bonus = { won and self._bonus[1] == true, won and self._bonus[2] == true },
	}
end

--- GameOver.gate: the game's own result screen is about to open. A mission shows its own.
function CampaignRun._gate(self, kind: string): boolean
	if not self.active or self._waiting or self._state == nil or self._state ~= self.ctx.state then
		return false
	end
	if self._outcome == nil then
		local outcome, why = self:_judge(true)
		if outcome == nil then
			outcome, why = if kind == "victory" then "won" else "lost", if kind == "eliminated" then "conquered" else "over"
		end
		self:_settle(outcome :: string, why)
	end
	return true
end

-- ---------------------------------------------------------------------------------------------
-- Per frame
-- ---------------------------------------------------------------------------------------------

function CampaignRun._beat(self, key: string, silent: boolean?)
	if self._fired[key] then
		return
	end
	self._fired[key] = true
	if not silent then
		self:_say(self.level.beats[key])
	end
end

--- (this fork: story) A beat that comes by the clock (`after_s` seconds after the capital was placed)
--- and may wait: it is said once the radio is silent with nothing queued, never over or behind another
--- line, and is let go when no silence came within LATE_S. A beat the data does not know, or that this
--- mission has no line for, is never said.
function CampaignRun._timed_beat(self, key: string, after_s: number)
	if self._fired[key] or self._play_t < after_s then
		return
	end
	if not HAS_BEAT[key] or self.level.beats[key] == nil or self._play_t > after_s + CampaignRun.LATE_S then
		self._fired[key] = true
		return
	end
	if self._radio_t <= 0.0 and self._gap_t <= 0.0 and #self._queue == 0 then
		self:_beat(key)
	end
end

--- (this fork: story) The mission is decided and its report has gone out: a FIRST win's outro plays
--- (Data/Campaign level.scenes.outro; after the last mission's, the epilogue too), then the result
--- panel opens. A loss, a win of a mission won before, data without scenes or no cutscene player: the
--- panel at once, as it always did. Nothing here touches the result or the claim.
function CampaignRun._present(self)
	local level = self.level
	local story = self.ctx.story
	self._shown = true
	if self._outcome == "lost" then
		self:_report("mission_lost", level.id) -- (this fork: story; once: _shown is set above)
	end
	-- (the rewards list as it is while the report goes out: what the panel compares the answer with)
	self._rewards_mark = { list = ProgressStore.last_rewards() }
	local scene = nil
	if self._outcome == "won" and not self._won_before and not self._outros[level.id] and story ~= nil then
		scene = if type(level.scenes) == "table" then level.scenes.outro else nil
	end
	if type(scene) ~= "table" then
		self:_open_result()
		return
	end
	self._outros[level.id] = true
	-- the scene has the screen: the pill and the radio go
	self:_quiet()
	self:_place_hud()
	local state = self._state
	--- still this mission's match, still won, the panel not up yet
	local function still(): boolean
		return self.active
			and self.level == level
			and self._state == state
			and self._outcome == "won"
			and not self.result_open
	end
	local function panel()
		self._in_scene = false
		if still() then
			self:_open_result()
		end
	end
	self._in_scene = true
	story:play(scene, function()
		-- the story's last scene follows the last mission's outro without a break
		local epilogue = if Data.next(level.id) == nil then Data.EPILOGUE else nil
		if still() and type(epilogue) == "table" then
			story:play(epilogue, panel)
		else
			panel()
		end
	end)
end

-- ---------------------------------------------------------------------------------------------
-- (this fork: story) The mission's events: the story while the player plays
-- ---------------------------------------------------------------------------------------------

--- A new run of the mission's events (a new match: a start or a retry starts them all over).
function CampaignRun._events_reset(self)
	self:_events_stop()
	self._ev_run = StoryEvents.new_run(StoryEvents.read(self.level))
	self._ev_gap = 0.0
	self._ev_last = ""
end

--- No card, no ping, no effect and no move waiting for its card: the match is decided, or gone.
function CampaignRun._events_stop(self)
	self._ev_plan = nil
	self._moment:clear()
	if self.moment_open then
		self.moment_open = false
		self.changed:Fire()
	end
end

--- The event whose moment has come fires (StoryEvents.due: one a frame, in the data's order). The
--- events wait while a card is up or has just gone, while the match is paused (a window, a cutscene,
--- the menu) and while the HUD is away.
function CampaignRun._step_events(self, share: number, boss_share: number?, hud_on: boolean)
	local run = self._ev_run
	if #run.events == 0 or self._outcome ~= nil then
		return
	end
	local ctx = self.ctx
	local sess = ctx.session
	local held = not hud_on or (sess ~= nil and sess.paused == true)
	local ev = StoryEvents.due(run, {
		t = ctx:match_seconds(),
		land = share,
		boss_land = boss_share,
		busy = self.moment_open or self._ev_gap > 0.0 or held,
		radio_full = #self._queue >= CampaignRun.QUEUE,
	})
	if ev ~= nil then
		self:_fire(ev)
	end
end

--- The ping's colour: red for a threat, green for help, the boss's own at his land, else the player's.
function CampaignRun._ping_color(self, ev: any): any
	local T = UITheme
	if ev.nuke ~= nil or ev.attack ~= nil or ev.fx == "alarm" then
		return T.RED
	elseif ev.fx == "eraser_charge" then
		return T.rgba(0.87, 0.81, 1.0, 1.0)
	elseif ev.gift ~= nil then
		return T.GREEN
	elseif ev.ping == "boss_capital" or ev.ping == "boss_border" then
		local b = StoryCast.boss(self.level)
		return if b ~= nil then b.color else T.AMBER
	end
	return T.AMBER
end

--- Event `ev` fires now: its line, its card, its ping (the camera glides there) and its effect at
--- once; its moves (bomb, attack, gift) now, or once its card has been read.
function CampaignRun._fire(self, ev: any)
	local ctx = self.ctx
	StoryEvents.mark(self._ev_run, ev, ctx:match_seconds())
	local me, boss = ctx:me(), self._vex
	-- (the local Sim, the tick in progress finished first: Session.local_sim)
	local sim = ctx:session_call("local_sim")
	local plan = { ev = ev, nuke_tile = -1, state = self._state }
	W.guard("story event", function()
		if sim == nil or me == 0 then
			return
		end
		if ev.nuke ~= nil then
			-- (worked out now, so the ping shows where it will land)
			local kind = Defs.nuke_kind_from_name(ev.nuke.kind)
			plan.nuke_tile = StoryEvents.nuke_target(sim, boss, me, kind)
			if plan.nuke_tile < 0 and kind ~= Defs.N_ATOM then
				plan.nuke_tile = StoryEvents.nuke_target(sim, boss, me, Defs.N_ATOM)
			end
		end
		if ev.ping ~= nil then
			local tile = StoryEvents.ping_tile(sim, ev.ping, me, boss, plan.nuke_tile)
			if tile >= 0 then
				ctx:world_call("focus_tile", { tile, -1.0, CampaignRun.PING_GLIDE_S })
				self._moment:ping(tile, self:_ping_color(ev), if ev.scene ~= nil then nil else StoryMoment.PING_S)
			end
		end
	end)
	if ev.fx ~= nil then
		self._moment:fx(ev.fx)
	end
	if ev.say ~= nil then
		self:_say(ev.say) -- (with a card: said once the card has gone)
	end
	self._ev_last = StoryEvents.describe(ev, self._ev_run)
	if ev.scene ~= nil then
		self._ev_plan = plan
		self.moment_open = true
		if self._moment:open(ev.scene, self.level, function()
			self:_moment_done(plan)
		end) then
			self.changed:Fire() -- (UIRoot: the match waits, the map takes no input)
		end
		return
	end
	self:_act(plan)
end

--- An event's card has been read: the match goes on, and the moves the card told of happen.
function CampaignRun._moment_done(self, plan: any)
	local was = self.moment_open
	self.moment_open = false
	self._ev_gap = CampaignRun.EVENT_GAP_S
	if self._ev_plan == plan then
		self._ev_plan = nil
	end
	if was then
		self.changed:Fire()
	end
	if self.active and self._outcome == nil and self._state == plan.state and self._state == self.ctx.state then
		self:_act(plan)
	end
end

--- The event's moves in the solo match (UI/StoryEvents: the boss is rival 1).
function CampaignRun._act(self, plan: any)
	local ev = plan.ev
	if ev.nuke == nil and ev.attack == nil and ev.gift == nil then
		return
	end
	local ctx = self.ctx
	local me, boss = ctx:me(), self._vex
	local sim = ctx:session_call("local_sim")
	if sim == nil or me == 0 then
		self._ev_last = StoryEvents.describe(ev, self._ev_run) .. " | no local match"
		return
	end
	W.guard("story event move", function()
		local out = {}
		if ev.nuke ~= nil then
			local ok, t, how = StoryEvents.nuke(sim, boss, me, ev.nuke.kind, plan.nuke_tile)
			table.insert(out, string.format("nuke %s (%s) at %d", if ok then "launched" else "none", how, t))
		end
		if ev.attack ~= nil then
			local ok, how = StoryEvents.attack(sim, boss, me, ev.attack.share)
			table.insert(out, string.format("attack %s (%s)", if ok then "sent" else "none", how))
		end
		if ev.gift ~= nil then
			local giver = StoryCast.info(ev.gift.from, self.level)
			local _, text = StoryEvents.gift(sim, me, giver.short or giver.name, ev.gift.gold, ev.gift.troops)
			table.insert(out, "gift: " .. text)
		end
		self._ev_last = StoryEvents.describe(ev, self._ev_run) .. " | " .. table.concat(out, ", ")
	end)
end

--- (dev) Every event of this run, one line each (StoryEvents.describe).
function CampaignRun.event_list(self): { string }
	local out = {}
	for _, ev in self._ev_run.events do
		table.insert(out, StoryEvents.describe(ev, self._ev_run))
	end
	return out
end

--- (dev) Event `key` (its number or id) fires now, whenever its moment, fired before or not.
function CampaignRun.event_fire(self, key: string?): string
	if not self.active or self._waiting or self._state == nil or self._state ~= self.ctx.state then
		return "no mission match"
	end
	if self._outcome ~= nil then
		return "the mission is decided"
	end
	if self.moment_open then
		return "a story card is up: event next"
	end
	local ev = StoryEvents.find(self._ev_run, key or "")
	if ev == nil then
		return "no event " .. tostring(key)
	end
	self:_fire(ev)
	return "fired " .. self:event_status()
end

--- (dev) What one press on the story card does.
function CampaignRun.event_next(self): string
	self._moment:advance()
	return self:event_status()
end

--- (dev) "events 2/6 fired, t=75s | card 1/3 typing | ping 1234 held | last: ..."
function CampaignRun.event_status(self): string
	local run = self._ev_run
	return string.format(
		"events %d/%d fired, t=%.0fs | %s | last: %s",
		run.count,
		#run.events,
		self.ctx:match_seconds(),
		self._moment:status(),
		if self._ev_last ~= "" then self._ev_last else "-"
	)
end

--- (round 5) One look at the mission's objectives (ObjectiveRun.step: every half second of match
--- time): their lines go to the radio, their pings and effects to the story layer, their spots to the
--- map. Not while the tutorial's steps run (nothing starts), the spots not while the HUD is away.
--- (round 5, dev `obj`) The objectives of this run, one line each (ObjectiveRun.describe).
function CampaignRun.obj_status(self): string
	if self._obj == nil then
		return "no mission objectives"
	end
	return table.concat(ObjectiveRun.describe(self._obj, self.ctx:match_seconds()), "\n")
end

--- (round 5, dev `obj done|fail|active <slot>`) An objective's state set now.
function CampaignRun.obj_force(self, slot: number, state: string): string
	if self._obj == nil then
		return "no mission objectives"
	end
	if not ObjectiveRun.force(self._obj, slot, state) then
		return "no objective in slot " .. tostring(slot)
	end
	self._marks_key = nil
	return self:obj_status()
end

local NO_OUTS = table.freeze({})

local function obj_step(self: any, run: any, view: any, sim_fn: () -> any, t: number, training: boolean)
	self._obj_outs = ObjectiveRun.step(run, view, sim_fn, t, training)
end

function CampaignRun._step_objectives(self, s: any, training: boolean, hud_on: boolean)
	local run = self._obj
	if run == nil or #run.items == 0 or self._outcome ~= nil or s.phase == Defs.PHASE_OVER then
		return
	end
	local ctx = self.ctx
	local me = ctx:me()
	if me == 0 then
		return
	end
	local view = self._obj_view
	if view == nil or view.me ~= me then
		local sess = ctx.session
		view = ObjectiveRun.view_of_state(s, me, if sess ~= nil and type(sess.rivals) == "table" then sess.rivals else {})
		self._obj_view = view
	end
	view.playing = s.phase == Defs.PHASE_PLAYING
	local t = ctx:match_seconds()
	-- (round 6 perf, agent R: the callbacks are made once, not two closures and a table every frame)
	local sim_fn = self._obj_sim_fn
	if sim_fn == nil then
		sim_fn = function(): any
			return ctx:session_call("local_sim")
		end
		self._obj_sim_fn = sim_fn
	end
	self._obj_outs = nil
	W.guard("objectives", obj_step, self, run, view, sim_fn, t, training)
	local outs = self._obj_outs
	self._obj_outs = nil
	if outs == nil then
		outs = NO_OUTS
	end
	local T = UITheme
	for _, e in outs do
		if e.say ~= nil then
			self:_say(e.say)
		elseif e.fx ~= nil then
			self._moment:fx(e.fx)
		elseif e.ping ~= nil then
			local col = if e.color == "red" then T.RED elseif e.color == "green" then T.GREEN else T.AMBER
			self._moment:ping(e.ping, col, StoryMoment.PING_S)
		end
	end
	-- the spots: in the spawn phase (where to land) and while the HUD shows, not under the tutorial
	local show = not training and (hud_on or s.phase == Defs.PHASE_SPAWN)
	-- (round 6 perf: compared as values, no "last_t|show" string a frame; _marks_key = nil still
	-- makes the next frame set them again)
	if self._marks_key == nil or self._marks_t ~= run.last_t or self._marks_show ~= show then
		self._marks_key = true
		self._marks_t = run.last_t
		self._marks_show = show
		if show then
			self._marks:set_marks(ObjectiveRun.marks(run))
		else
			self._marks:clear()
		end
	end
end

function CampaignRun._process(self, delta: number)
	if not self.active then
		return
	end
	local ctx = self.ctx
	local s = ctx.state
	local solo = ctx:mode() == UICtx.MODE_SOLO and ctx.state_mode == UICtx.MODE_SOLO
	if self._waiting then
		-- the mission's match: the first solo state that is not the one start() saw
		if solo and s ~= nil and s ~= self._old_state then
			self:_bind(s)
		else
			self._wait_t += delta
			if self._wait_t > CampaignRun.START_WAIT_S and ctx:session_call("is_building") ~= true then
				self:_end() -- (it never came: the map did not load, or the player went elsewhere)
			end
		end
		return
	end
	if not solo or s ~= self._state then
		self:_end()
		return
	end
	local level = self.level
	self._wall += delta
	-- decided: the result goes up once (the report first: the Stars are on their way while it opens)
	if self._outcome == nil then
		local o = ctx:my()
		if o ~= nil and o.spawned and not o.alive then
			self._dead_t += delta
		end
		local outcome, why = self:_judge(false)
		if outcome ~= nil then
			self:_settle(outcome, why)
		end
	end
	if self._outcome ~= nil then
		if not self._ev_run.stopped then
			-- (this fork: story) decided: no story card, ping, effect or move after it
			self._ev_run.stopped = true
			self:_events_stop()
			self._marks:clear() -- (round 5) nor the objectives' spots
			self._marks_key = nil
		end
		if not self._shown then
			ctx:session_call("report_solo")
			-- (this fork: story) the panel, after a first win's outro: only the PANEL waits for the
			-- scene, the result was settled above and its report has just gone out
			self:_present()
		elseif self.result_open then
			self:_show_rewards()
		end
		return
	end
	local playing = s.phase == Defs.PHASE_PLAYING and ctx:alive_player()
	local training = self:_training()
	local ui = self.ui
	local hud_on = playing and (ui.hud == nil or ui.hud.visible)
	-- the pill: not during the tutorial's steps (its card is the one thing to read then)
	local want_pill = hud_on and not training
	if self._pill.visible ~= want_pill then
		self._pill:set_visible(want_pill)
		if want_pill then
			self._pill_t = 0.0
			self:_place_hud()
			UICtx.pop_in(self._pill, 0.0, 0.94, 0.3, true)
		end
	end
	-- (this fork: story) the radio waits under an event's story card
	self:_step_radio(delta, not hud_on or training or self.moment_open)
	-- (round 5) the mission's objectives, from the spawn phase on (a site shows where to land)
	self:_step_objectives(s, training, hud_on)
	if not playing then
		return
	end
	self._play_t += delta
	local me = ctx:me()
	local o = ctx:my()
	local share = ctx:win_share(me)
	local vex = if self._vex ~= 0 then s:get_owner(self._vex) else nil
	local vex_alive = vex ~= nil and vex.alive and vex.spawned
	local vex_share = if vex_alive then ctx:win_share(self._vex) else 0.0
	self._pill_t -= delta
	if want_pill and self._pill_t <= 0.0 then
		self._pill_t = 0.25
		self:_refresh_pill(share, vex_share, vex_alive)
	end
	-- the beats
	if self._base_tiles == nil then
		self._base_tiles = o.tiles or 0
	end
	local progress = share / level.goal
	if training then
		-- (the tutorial's card does the talking: these moments pass unsaid)
		self._was_training = true
		self:_beat("spawn", true)
		self:_beat("first_land", true)
		return
	end
	if self._was_training then
		self._was_training = false
		self:_beat("trained")
	end
	-- (round 5) the unit the mission lends, said once early; the land goal reached with the main
	-- objective still to do, said once
	if not self._obj_said.lend and self._play_t > 2.0 then
		self._obj_said.lend = true
		local ops = Ops.get(level.id)
		if ops ~= nil and type(ops.lines) == "table" and #Ops.lend(level.id) > 0 then
			self:_say(ops.lines.lend)
		end
	end
	if not self._obj_said.left and self._obj ~= nil and progress >= 1.0 - 1e-4 and not ObjectiveRun.main_ok(self._obj) then
		self._obj_said.left = true
		local m = ObjectiveRun.main_item(self._obj)
		if m ~= nil and m.text ~= "" then
			self:_say({ who = "atlas", text = "Land goal reached. One job left: " .. m.text .. "." })
		end
	end
	-- (this fork: story) the mission's events
	self._ev_gap = math.max(0.0, self._ev_gap - delta)
	self:_step_events(share, if vex_alive then vex_share else nil, hud_on)
	if self._play_t > 0.6 then
		self:_beat("spawn")
	end
	-- (this fork: story) the boss's taunt early on (not from a boss who is out already), and a
	-- building tip a while in
	if not (vex ~= nil and vex.spawned and not vex.alive) then
		self:_timed_beat("boss_taunt", CampaignRun.TAUNT_AFTER_S)
	end
	self:_timed_beat("tip", CampaignRun.TIP_AFTER_S)
	if self._play_t > 6.0 and (o.tiles or 0) >= self._base_tiles * 1.6 + 20 then
		self:_beat("first_land")
	end
	-- (the furthest mark reached speaks; the ones it passed stay unsaid)
	if progress >= 0.9 then
		self:_beat("quarter", true)
		self:_beat("half", true)
		self:_beat("close")
	elseif progress >= 0.5 then
		self:_beat("quarter", true)
		self:_beat("half")
	elseif progress >= 0.25 then
		self:_beat("quarter")
	end
	if self._vex ~= 0 and vex ~= nil then
		if vex.spawned and not vex.alive and self._play_t > 1.0 then
			self:_beat("vex_out")
		elseif vex_alive then
			if level.race and vex_share >= 0.75 * level.goal then
				self:_beat("vex_close")
			end
			if self._play_t > CampaignRun.BEHIND_AFTER_S and (vex.tiles or 0) > (o.tiles or 0) * CampaignRun.BEHIND_RATIO then
				self:_beat("behind")
			end
		end
	end
	-- a country or a commander conquered (not a tribe): looked for once a second
	self._poll_t -= delta
	if self._poll_t <= 0.0 and not self._fired.first_conquest then
		self._poll_t = 1.0
		for _, other in s.owners do
			if other.kind ~= Defs.KIND_TRIBE and other.spawned and not other.alive and other.killer == me then
				self:_beat("first_conquest")
				break
			end
		end
	end
end

return CampaignRun
