--!nonstrict
-- A story mission's objectives in the goal pill (this fork, round 5; UI/ObjectiveRun keeps them):
-- under the pill's land bar, one row an objective, main first: its mark (a target for the main twist,
-- a star for each bonus), its line, and its progress on the right ("2/3", "0:42", "Wave 2 in 0:35").
-- A row done turns green with a tick, a row failed goes grey with a cross. It takes no press.
--
--   ObjectiveTracker.new() -> tracker      tracker.box: its vbox (UI/CampaignRun puts it in the pill)
--   :set_run(run)              the rows of a run (nil: none)
--   :refresh(compact)          the rows' marks, colours and progress, from the run
--   .lines                     how many rows show

local UITheme = require("./UITheme")
local W = require("./Widgets")

local ObjectiveTracker = {}
ObjectiveTracker.__index = ObjectiveTracker

--- Row text and progress sizes (desktop, phone); the progress column's width.
ObjectiveTracker.FONT = 12
ObjectiveTracker.FONT_COMPACT = 11
ObjectiveTracker.ICON = 11.0
ObjectiveTracker.PROGRESS_W = "Wave 4 in 8:88"

function ObjectiveTracker.new()
	local self = setmetatable({}, ObjectiveTracker)
	local box = UITheme.vbox(3)
	box.name = "Objectives"
	box:set_mouse_filter(W.MOUSE_IGNORE)
	self.box = box
	self._rows = {} :: { any }
	self._run = nil :: any
	self._compact = nil :: boolean?
	self.lines = 0
	return self
end

local function row_of(item: any): any
	local T = UITheme
	local h = T.hbox(6)
	h:set_mouse_filter(W.MOUSE_IGNORE)
	local icon = T.icon_rect(if item.slot == 0 then "target" else "star", ObjectiveTracker.ICON, T.AMBER)
	icon.size_flags_vertical = W.SHRINK_CENTER
	h:add_child(icon)
	local text = T.label(item.text or "", ObjectiveTracker.FONT, if item.slot == 0 then 700 else 600, T.TEXT)
	text.size_flags_vertical = W.SHRINK_CENTER
	text.size_flags_horizontal = W.EXPAND_FILL
	h:add_child(text)
	local prog = T.label("", ObjectiveTracker.FONT, 700, T.TEXT_2)
	prog.size_flags_vertical = W.SHRINK_CENTER
	h:add_child(prog)
	return { box = h, icon = icon, text = text, prog = prog, item = item, seen = "" }
end

function ObjectiveTracker.set_run(self, run: any)
	for _, r in self._rows do
		r.box:queue_free()
	end
	table.clear(self._rows)
	self._run = run
	self._compact = nil
	if run ~= nil then
		for _, item in run.items do
			local r = row_of(item)
			table.insert(self._rows, r)
			self.box:add_child(r.box)
		end
	end
	self.lines = #self._rows
	self.box:set_visible(#self._rows > 0)
end

--- The rows from the run's items (cheap when nothing changed).
function ObjectiveTracker.refresh(self, compact: boolean?)
	local T = UITheme
	local cmp = compact == true
	if self._compact ~= cmp then
		self._compact = cmp
		local size = if cmp then ObjectiveTracker.FONT_COMPACT else ObjectiveTracker.FONT
		for _, r in self._rows do
			r.text:set_font_size(size)
			r.prog:set_font_size(size)
			-- (as wide as the longest progress text at this size: a phone cut "Wave 1 in 1:10" short)
			T.fix_width(r.prog, T.text_width(ObjectiveTracker.PROGRESS_W, size, 700) + 4.0, W.ALIGN_RIGHT, false)
			r.seen = ""
		end
	end
	for _, r in self._rows do
		local item = r.item
		local key = item.state .. "|" .. (item.progress or "")
		if key == r.seen then
			continue
		end
		r.seen = key
		local main = item.slot == 0
		if item.state == "done" then
			r.icon:set_icon("check")
			r.icon:set_color(T.GREEN)
			r.text:set_color(T.c(T.GREEN, 0.9))
			r.prog:set_text("Done")
			r.prog:set_color(T.GREEN)
		elseif item.state == "failed" then
			r.icon:set_icon("close")
			r.icon:set_color(T.c(T.RED, 0.8))
			r.text:set_color(T.TEXT_3)
			r.prog:set_text(if main then "Failed" else "Missed")
			r.prog:set_color(T.c(T.RED, 0.8))
		else
			r.icon:set_icon(if main then "target" else "star")
			r.icon:set_color(if main then T.AMBER else T.GOLD)
			r.text:set_color(if main then T.TEXT else T.TEXT_2)
			r.prog:set_text(item.progress or "")
			r.prog:set_color(if main then T.AMBER else T.TEXT_2)
		end
	end
end

return ObjectiveTracker
