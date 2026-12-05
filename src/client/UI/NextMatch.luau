--!nonstrict
-- NEXT MATCH (2026-11-13): after a new player's first match, two big ways into the next one: another
-- solo match against the computer, or a public match with real players. Of the new players who
-- reached ten minutes in their first match, 28% never started a second one in that session (the
-- dashboard's Onboarding funnel, Nov 6-13); the results screen offered PLAY AGAIN beside two other
-- buttons, and nothing about public matches.
-- It opens over the results screen a moment after it (DELAY_S: the outcome and the Stars land first);
-- "See results" closes it. Game admins and Rofront Staging can open it from the title's menu to try it
-- (PauseMenu, "Next-match screen").
--
-- (this fork: campaign, 2026-12-05) It first asks about the story Campaign (`ask_story`): "Play campaign"
-- (signal `story`) or "Not now" (signal `later`, then the Solo / Online cards). The owner: "after they
-- finish the first tutorial level it asks them whether they wanna play campaign and if they lose it asks
-- them too". The first match ends either way (won or beaten), and the question comes both times.
--
-- API: NextMatch.new(ctx); open(map_name, over_results, ask_story); close(); apply_layout(); signals
-- solo, public, story, later, closed.

local UITheme = require("./UITheme")
local W = require("./Widgets")
local GlassPanel = require("./GlassPanel")
local UICtx = require("./UICtx")
local Signal = UITheme.core("Signal")

local NextMatch = W.class(W.Control)

--- Seconds after the results screen opens.
NextMatch.DELAY_S = 2.5
--- The question's words (sentence case, short: a new player reads it on a phone).
NextMatch.ASK_TITLE = "Play the campaign?"
NextMatch.ASK_TEXT = "It's 2099 and every map on Earth went blank. Join Major Atlas and win the world back in 10 story missions."

function NextMatch.new(c: any)
	local self = setmetatable({}, NextMatch.__mt)
	W.Control._init(self)
	self.ctx = c
	self.solo = Signal.new()
	self.public = Signal.new()
	self.story = Signal.new()
	self.later = Signal.new()
	self.closed = Signal.new()
	self.is_open = false
	self._asking = false
	local T = UITheme
	self:set_anchors_and_offsets_preset(W.PRESET_FULL_RECT)
	self:set_mouse_filter(W.MOUSE_STOP)
	self:set_visible(false)
	self._dim = W.Shade.new(T.rgba(0.01, 0.015, 0.05, 0.62))
	self._dim:set_anchors_and_offsets_preset(W.PRESET_FULL_RECT)
	self:add_child(self._dim)
	self._panel = GlassPanel.new(24.0, 22.0, 18, true, 34)
	self._panel:set_tint(T.rgba(0.045, 0.065, 0.13, 0.95))
	self:add_child(self._panel)
	local v = T.vbox(16)
	self._panel:add_child(v)
	local head = T.vbox(4)
	self._title = T.label("Next match", 26, 800, T.TEXT, 1)
	self._title.horizontal_alignment = W.ALIGN_CENTER
	head:add_child(self._title)
	self._sub = T.label("Pick your next war", 14, 500, T.TEXT_2)
	self._sub.horizontal_alignment = W.ALIGN_CENTER
	head:add_child(self._sub)
	v:add_child(head)
	self._head = head
	local row = T.hbox(14)
	row:set_alignment(W.ALIGN_CENTER)
	v:add_child(row)
	self._row = row
	self._cards = {}
	local function card(icon: string, heading: string, text: string, button: string, fire: any): any
		local p = GlassPanel.new(18.0, 16.0, T.R_MD, true, 20)
		p:set_border(T.c(T.CYAN, 0.35))
		local cv = T.vbox(10)
		p:add_child(cv)
		local top = T.hbox(10)
		local disc = W.Panel.new()
		disc:set_mouse_filter(W.MOUSE_IGNORE)
		disc:set_min_size(Vector2.new(38, 38))
		disc.size_flags_vertical = W.SHRINK_CENTER
		disc:add_theme_stylebox_override("panel", T.flat(T.c(T.CYAN, 0.16), 19, T.c(T.CYAN, 0.5), 1))
		local ic = T.icon_rect(icon, 20.0, T.CYAN)
		ic.size_flags_horizontal = W.SHRINK_CENTER
		ic.size_flags_vertical = W.SHRINK_CENTER
		disc:add_child(ic)
		top:add_child(disc)
		local h = T.label(heading, 20, 800, T.TEXT, 2)
		h.size_flags_vertical = W.SHRINK_CENTER
		top:add_child(h)
		cv:add_child(top)
		local l = T.label(text, 13, 500, T.TEXT_2)
		l:set_autowrap(true)
		l.size_flags_vertical = W.EXPAND_FILL
		cv:add_child(l)
		local b = T.button(button, "PrimaryButton", "play", 56.0)
		b.pressed:Connect(function()
			if self.is_open then
				fire:Fire()
			end
		end)
		cv:add_child(b)
		row:add_child(p)
		table.insert(self._cards, { panel = p, text = l, button = b })
		return l
	end
	self._solo_text = card("troops", "Solo", "", "Play solo", self.solo)
	card("users", "Online", "Real players from around the world, up to 50 in a match.", "Play online", self.public)
	self._back = T.button("See results", "GhostButton", "", 40.0)
	self._back.size_flags_horizontal = W.SHRINK_CENTER
	self._back:set_font_size(13)
	self._back.pressed:Connect(function()
		self:close()
	end)
	v:add_child(self._back)

	-- (this fork: campaign) the question that comes first: the Campaign's target in amber (as on the
	-- home hub's Campaign button), the question, one line of story, "Play campaign" / "Not now"
	local ask = T.vbox(14)
	self._ask = ask
	local ah = T.hbox(12)
	ah:set_alignment(W.ALIGN_CENTER)
	local disc = W.Panel.new()
	disc:set_mouse_filter(W.MOUSE_IGNORE)
	disc:set_min_size(Vector2.new(46, 46))
	disc.size_flags_vertical = W.SHRINK_CENTER
	disc:add_theme_stylebox_override("panel", T.flat(T.c(T.AMBER, 0.16), 23, T.c(T.AMBER, 0.55), 1))
	local ic = T.icon_rect("target", 24.0, T.AMBER)
	ic.size_flags_horizontal = W.SHRINK_CENTER
	ic.size_flags_vertical = W.SHRINK_CENTER
	disc:add_child(ic)
	ah:add_child(disc)
	self._ask_title = T.label(NextMatch.ASK_TITLE, 26, 800, T.TEXT, 1)
	self._ask_title.size_flags_vertical = W.SHRINK_CENTER
	ah:add_child(self._ask_title)
	ask:add_child(ah)
	self._ask_text = T.label(NextMatch.ASK_TEXT, 14, 500, T.TEXT_2)
	self._ask_text:set_autowrap(true)
	self._ask_text.horizontal_alignment = W.ALIGN_CENTER
	ask:add_child(self._ask_text)
	self._ask_yes = T.button("Play campaign", "PrimaryButton", "play", 56.0)
	self._ask_yes.size_flags_horizontal = W.SHRINK_CENTER
	self._ask_yes.pressed:Connect(function()
		if self.is_open and self._asking then
			self.story:Fire()
		end
	end)
	ask:add_child(self._ask_yes)
	self._ask_no = T.button("Not now", "GhostButton", "", 40.0)
	self._ask_no.size_flags_horizontal = W.SHRINK_CENTER
	self._ask_no:set_font_size(13)
	self._ask_no.pressed:Connect(function()
		if self.is_open and self._asking then
			self:_show_ask(false)
			self.later:Fire()
		end
	end)
	ask:add_child(self._ask_no)
	ask:set_visible(false)
	v:add_child(ask)
	return self
end

--- The question (on) or the Solo / Online cards (off).
function NextMatch._show_ask(self, on: boolean)
	self._asking = on
	self._ask:set_visible(on)
	self._head:set_visible(not on)
	self._row:set_visible(not on)
	self._back:set_visible(not on)
	if self.is_open then
		self:apply_layout()
		UICtx.pop_in(self._panel, 0.0, 0.96, 0.25)
	end
end

--- `map_name`: the map a solo match would be on; `over_results`: it stands over a results screen
--- (its foot button goes back to it).
function NextMatch.open(self, map_name: string?, over_results: boolean?, ask_story: boolean?)
	local ctx = self.ctx
	self.is_open = false -- (the question is set up before the screen shows: no pop of its own)
	self:_show_ask(ask_story == true)
	self._back:set_text(if over_results == false then "Close" else "See results")
	self._solo_text:set_text(
		string.format(
			"Another war against the computer, on %s.",
			if map_name ~= nil and map_name ~= "" then map_name else "the same map"
		)
	)
	self.is_open = true
	self:set_visible(true)
	self:apply_layout()
	self._dim:set_modulate_a(0.0)
	W.fade(self._dim, 1.0, 0.25)
	UICtx.pop_in(self._panel, 0.0, 0.92, 0.35)
	ctx:sfx("open")
end

function NextMatch.close(self)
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
			self._panel:set_modulate_a(1.0)
		end
	end)
	self.closed:Fire()
end

function NextMatch.apply_layout(self)
	local ctx = self.ctx
	local c = ctx.compact
	local w = if c then 220.0 else 270.0
	for _, cd in self._cards do
		cd.panel:set_min_size(Vector2.new(w, 0))
		cd.text:set_min_size(Vector2.new(w - 36.0, if c then 34.0 else 40.0))
		cd.text:set_font_size(if c then 12 else 13)
		cd.button:set_min_size(Vector2.new(0, if c then 48.0 else 56.0))
	end
	self._title:set_font_size(if c then 22 else 26)
	self._ask_title:set_font_size(if c then 22 else 26)
	self._ask_text:set_font_size(if c then 13 else 14)
	self._ask_text:set_min_size(Vector2.new(if c then 300.0 else 420.0, if c then 54.0 else 40.0))
	self._ask_yes:set_min_size(Vector2.new(if c then 240.0 else 280.0, if c then 48.0 else 56.0))
	self._panel:reset_size()
	local sz = self._panel:get_combined_minimum_size()
	local area = ctx:clear_rect()
	local p = area.Min + (Vector2.new(area.Width, area.Height) - sz) * 0.5
	local rp = Vector2.new(math.floor(p.X + 0.5), math.floor(math.max(p.Y, area.Min.Y + 4.0) + 0.5))
	self._panel:set_offsets(rp.X, rp.Y, rp.X, rp.Y)
	self._panel:reset_size()
end

return NextMatch
