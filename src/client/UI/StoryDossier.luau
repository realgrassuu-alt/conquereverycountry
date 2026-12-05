--!nonstrict
-- A character's file card (this fork: story): who somebody in the story is, in words a 7-year-old
-- reads in one go. The story stage slides one over its map board on a step with `dossier = <cast id>`
-- (UI/StoryScene: every character's first line).
-- The card NEVER says which side somebody is on (the owner, 2026-12-04: "stop ... labelling them as
-- 'bad guy', let the player figure that out for themself"): everyone gets the same card in their own
-- colour, a calm face, and the player judges them by what they want and do.
--   * a tab line: "File  Met in mission 3" (or "Met in the prologue"), in the character's colour;
--   * the portrait (UI/StoryCast: the real bust, or the plate), the name in the character's colour,
--     the role;
--   * WANTS: what they are after (Data/Campaign Character.wants), WHY: the motive (Character.why);
--   * the line that sounds like them;
--   * a stamp in the top corner: ON FILE (stamp art: the one place the story keeps capitals), in a slot
--     of its own in the layout: no words ever run under it.
-- Somebody the player has not met is a dark "?" plate, "???", the mission that brings them and a grey
-- TOP SECRET stamp. Every field may be missing in the data: what is not there is left out.
--
--   StoryDossier.card(id, opts) -> node   opts = { width (logical px), compact, known (default true),
--                                         face (portrait px), quote (default true), tab (default true),
--                                         wide (the portrait and name left, the facts right: a short
--                                         card for a phone held sideways) }: a GlassPanel.
--                                         node.portrait is its portrait (StoryCast.call it)
--   StoryDossier.facts(id) -> { wants, why }   ("" when the data has none)
--   StoryDossier.side_of(info) -> { tab, stamp, color }   (the same words for everyone: never a side)

local UITheme = require("./UITheme")
local W = require("./Widgets")
local GlassPanel = require("./GlassPanel")
local UICtx = require("./UICtx")
local StoryCast = require("./StoryCast")
local Data = UICtx.data("Campaign")

local StoryDossier = {}

StoryDossier.FACE = 112
StoryDossier.FACE_COMPACT = 60

local function text_of(v: any): string
	return if type(v) == "string" then v else ""
end

--- What Data/Campaign says somebody wants and why ("" for each field it does not have).
function StoryDossier.facts(id: any): any
	local c = nil
	if type(id) == "string" then
		if type(Data.cast) == "function" then
			local ok, v = pcall(Data.cast, id)
			c = if ok then v else nil
		end
		if type(c) ~= "table" and type(Data.CAST) == "table" then
			c = Data.CAST[id]
		end
	end
	if type(c) ~= "table" then
		return { wants = "", why = "" }
	end
	return { wants = text_of(c.wants), why = text_of(c.why) }
end

--- The card's words and colour: the tab (where the player met them), the stamp and the colour. The
--- same for everyone but the player: the character's own colour, never a side's ("side" in the data
--- is not read here on purpose).
function StoryDossier.side_of(info: any): any
	local T = UITheme
	if info.player then
		return { tab = "You", stamp = "YOU", color = T.AMBER }
	end
	local n = if type(Data.index) == "function" and info.first_level ~= nil then Data.index(info.first_level) else 0
	return {
		tab = if n > 0 then string.format("Met in mission %d", n) else "Met in the prologue",
		stamp = "ON FILE",
		color = info.text or info.color or T.TEXT_2,
	}
end

StoryDossier.STAMP_TURN = -9

-- (the stamp's type size and face)
local function stamp_font(compact: boolean): (number, any)
	local T = UITheme
	local fs = math.max(if compact then 12 else 16, T.min_font_size or 0)
	local d = rawget(T :: any, "display")
	if type(d) == "function" then
		local ok, f = pcall(d, 700)
		if ok then
			return fs, f
		end
	end
	return fs, nil
end

--- The rubber stamp: `text` in a box of `color`, turned. It lies in a slot of its own in the card's
--- layout (the corner of the row it heads: a tab line, a name row, a facts column), sized to the turned
--- box, so no words ever run under it. -> the slot (a Control; the stamp is a raw TextLabel in it, its
--- opacity follows the card's fade).
local function stamp(text: string, color: Color3, compact: boolean): any
	local T = UITheme
	local fs, face = stamp_font(compact)
	local tw = T.measure_text(text, fs, 700, nil, false, if face ~= nil then "display" else nil) + 16.0
	local th = fs + 12.0
	local a = math.rad(math.abs(StoryDossier.STAMP_TURN))
	local slot = W.Control.new()
	slot.name = "StampSlot"
	slot:set_mouse_filter(W.MOUSE_IGNORE)
	slot:set_min_size(Vector2.new(math.ceil(tw * math.cos(a) + th * math.sin(a)) + 2, math.ceil(tw * math.sin(a) + th * math.cos(a)) + 2))
	slot.size_flags_horizontal = W.SHRINK_END
	slot.size_flags_vertical = W.SHRINK_BEGIN
	local s = UICtx.make("TextLabel", {
		Name = "Stamp",
		BackgroundTransparency = 1,
		BorderSizePixel = 0,
		AnchorPoint = Vector2.new(0.5, 0.5),
		Position = UDim2.fromScale(0.5, 0.5),
		AutomaticSize = Enum.AutomaticSize.X,
		Size = UDim2.fromOffset(0, W.px(th)),
		FontFace = face or T.font(900),
		TextSize = T.text_size(fs, if face ~= nil then "display" else nil),
		TextColor3 = color,
		Text = text,
		Rotation = StoryDossier.STAMP_TURN,
		ZIndex = 80,
	}, slot.gui)
	UICtx.make("UIPadding", { PaddingLeft = UDim.new(0, W.px(8)), PaddingRight = UDim.new(0, W.px(8)) }, s)
	UICtx.make("UICorner", { CornerRadius = UDim.new(0, W.px(T.R_SM)) }, s)
	local edge = UICtx.make("UIStroke", {
		ApplyStrokeMode = Enum.ApplyStrokeMode.Border,
		Color = color,
		Thickness = math.max(2, W.px(2.5)),
	}, s)
	slot:_part(s, "TextTransparency", 0.88)
	slot:_part(edge, "Transparency", 0.8)
	slot.stamp = s
	return slot
end

-- (a row: `first` at its start, the stamp's slot at its end)
local function stamp_row(first: any?, slot: any, sep: number): any
	local T = UITheme
	local row = T.hbox(sep)
	if first ~= nil then
		first.size_flags_horizontal = W.EXPAND_FILL
		first.size_flags_vertical = W.SHRINK_END
		row:add_child(first)
	else
		local gap = W.Control.new()
		gap:set_mouse_filter(W.MOUSE_IGNORE)
		gap.size_flags_horizontal = W.EXPAND_FILL
		row:add_child(gap)
	end
	row:add_child(slot)
	return row
end

--- A character's file card (see the header).
function StoryDossier.card(id: string, opts: any?): any
	local T = UITheme
	local o = opts or {}
	local compact = o.compact == true
	local known = o.known ~= false
	local width = tonumber(o.width) or (if compact then 300 else 420)
	local face_px = tonumber(o.face) or (if compact then StoryDossier.FACE_COMPACT else StoryDossier.FACE)
	local min_fs = T.min_font_size or 0
	local who = StoryCast.info(id)
	local side = StoryDossier.side_of(who)
	local pad_h = if compact then 12.0 else 18.0
	local pad_v = if compact then 10.0 else 14.0
	local card = GlassPanel.new(pad_h, pad_v, T.R_LG, true, 22)
	card.name = "Dossier"
	card:set_mouse_filter(W.MOUSE_IGNORE)
	card:set_tint(T.c(T.WINDOW, 0.98))
	card:set_border(T.EDGE)
	card:set_accent(if known then side.color else T.CLEAR, 3.0)
	local full = width - pad_h * 2.0
	-- (wide: two columns, who on the left and the facts on the right, with a rule between)
	local wide = o.wide == true and known
	local sep = if compact then 10.0 else 14.0
	-- (the left column: the portrait and a name of 100 px at least)
	local left_least = face_px + (if compact then 8 else 12) + 100
	local left_w = if wide then math.clamp(math.floor(full * 0.38), left_least, math.max(left_least, 220)) else full
	local right_w = if wide then full - left_w - 2.0 * sep - 1.0 else full
	local inner = left_w
	local root = card
	if wide then
		root = T.hbox(sep)
		card:add_child(root)
	end
	local v = T.vbox(if compact then 5 else 8)
	v:set_min_size(Vector2.new(inner, 0))
	root:add_child(v)
	local function wrapped(text: string, size: number, weight: number, color: any, w: number?): any
		local l = T.label(text, size, weight, color)
		l:set_font_size(math.max(size, min_fs))
		l:set_autowrap(true)
		l:set_min_size(Vector2.new(w or inner, 0))
		return l
	end
	-- the stamp: at the end of the tab line, or of the name row with no tab line (a wide card's heads
	-- its facts column instead)
	local slot = stamp(if known then side.stamp else "TOP SECRET", T.color3(if known then side.color else T.TEXT_3), compact)
	local slot_w = slot.custom_minimum_size.X
	local slot_where = if wide then "facts" elseif o.tab ~= false then "tab" else "name"
	-- the tab line
	if o.tab ~= false then
		local tab = T.hbox(6)
		tab:add_child(T.caption("File", if compact then 10 else 11, T.TEXT_3))
		tab:add_child(T.caption(if known then side.tab else "Top secret", if compact then 10 else 11, if known then side.color else T.TEXT_3))
		if slot_where == "tab" then
			tab.size_flags_vertical = W.SHRINK_END
			v:add_child(stamp_row(tab, slot, 6))
		else
			v:add_child(tab)
		end
	end
	-- the portrait, the name, the role
	local top = T.hbox(if compact then 8 else 12)
	local face = if known then StoryCast.portrait(face_px) else StoryCast.plate(face_px)
	face:set_mouse_filter(W.MOUSE_IGNORE)
	face.size_flags_vertical = W.SHRINK_CENTER
	StoryCast.call(face, "set_character", if known then (if who.player then "player" else id) else nil)
	-- (a calm face for everyone: a smug one would say "bad guy" without a word)
	StoryCast.call(face, "set_mood", nil)
	top:add_child(face)
	card.portrait = face
	local tv = T.vbox(2)
	tv.size_flags_horizontal = W.EXPAND_FILL
	tv.size_flags_vertical = W.SHRINK_CENTER
	local name_w = math.max(100.0, inner - face_px - (if compact then 8 else 12) - (if slot_where == "name" then slot_w + 8.0 else 0.0))
	local name = T.label(if known then who.name else "???", if compact then 17 else 24, 700, if known then who.text else T.TEXT_3)
	name:set_font_size(math.max(if compact then 17 else 24, min_fs))
	T.fix_width(name, name_w, W.ALIGN_LEFT, false)
	tv:add_child(name)
	local role_text = if known then who.role else "Not met yet"
	if role_text ~= "" then
		tv:add_child(wrapped(T.sentence(role_text), if compact then 11 else 12, 500, T.TEXT_2, name_w))
	end
	top:add_child(tv)
	if slot_where == "name" then
		top:add_child(slot)
	end
	v:add_child(top)
	if not known then
		local n = if type(Data.index) == "function" then Data.index(who.first_level) else 0
		v:add_child(wrapped(if n > 0 then string.format("You meet them in mission %d.", n) else "You have not met them yet.", if compact then 12 else 14, 600, T.TEXT_3))
		return card
	end
	-- wants, why (wide: in the right column)
	local fv = v
	if wide then
		local rule = T.vdivider(36)
		rule.size_flags_vertical = W.EXPAND_FILL
		root:add_child(rule)
		fv = T.vbox(if compact then 4 else 8)
		fv.size_flags_vertical = W.SHRINK_CENTER
		fv:set_min_size(Vector2.new(right_w, 0))
		root:add_child(fv)
		inner = right_w
	end
	local facts = StoryDossier.facts(id)
	local slot_placed = slot_where ~= "facts"
	local function fact(caption: string, text: string, size: number, weight: number)
		if text == "" then
			return
		end
		local row = T.vbox(1)
		local cap = T.caption(caption, if compact then 10 else 11, T.AMBER)
		if not slot_placed then
			-- (the facts column's first caption shares its row with the stamp)
			slot_placed = true
			row:add_child(stamp_row(cap, slot, 6))
		else
			row:add_child(cap)
		end
		row:add_child(wrapped(text, size, weight, T.TEXT))
		fv:add_child(row)
	end
	fact("Wants", facts.wants, if compact then 13 else 15, 700)
	fact("Why", facts.why, if compact then 12 else 14, 600)
	-- (no wants and no why in the data yet: the bio says who they are)
	if facts.wants == "" and facts.why == "" and who.bio ~= "" then
		fv:add_child(wrapped(who.bio, if compact then 12 else 14, 600, T.TEXT))
	end
	if o.quote ~= false and who.quote ~= "" then
		fv:add_child(wrapped(string.format('"%s"', who.quote), if compact then 12 else 13, 600, T.TEXT_3))
	end
	if not slot_placed then
		-- (no facts in the data: the stamp heads the column on its own)
		fv:add_child(stamp_row(nil, slot, 6))
		fv:move_child(slot:get_parent(), 0)
	end
	return card
end

return StoryDossier
