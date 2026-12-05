--!nonstrict
-- The Country Passport's toast (this fork): "NEW COUNTRY", the flag, the country's name and the album's
-- count ("24 / 144"), for a moment at the top of a match when the player conquers a country they had
-- no stamp of. Several in a row wait their turn (each shown shorter while others wait). Nothing in it
-- takes a press or a tap: the map under it stays playable.
--
-- The server stamps the album when the match's result is paid (server/Progress); the toast does not
-- wait for that. It is told by the match itself: `on_eliminated(id, killer)` from GameState's
-- owner_eliminated works out the country as the server's Tracker does (Data/Stars): the fallen owner
-- must still be a nation (not a tribe, not a player, not a nation a player took over), and its name is
-- looked up in the map's own nation list for its flag, the flag for its country (Data/Passport).
--
-- API: StampToast.new(ctx) (a full-rect Control that ignores the pointer), show(code, count_after?),
-- apply_layout(y?), on_eliminated(id, killer), clear(); member card (the GlassPanel).

local UITheme = require("./UITheme")
local W = require("./Widgets")
local GlassPanel = require("./GlassPanel")
local UICtx = require("./UICtx")
local ProgressStore = require("./ProgressStore")
local Defs = UITheme.core("Defs")
local Album = UICtx.data("Passport")
local Cosmetics = UICtx.data("Cosmetics")

local StampToast = W.class(W.Control)

--- Seconds a toast stays, and when others wait behind it; the most that wait (a nuke that ends five
--- nations at once is five toasts, not twenty).
StampToast.HOLD = 2.6
StampToast.HOLD_BUSY = 1.3
StampToast.MAX_WAITING = 6
--- The flag's box (logical px).
StampToast.FLAG = Vector2.new(54, 36)

function StampToast.new(c: any)
	local self = setmetatable({}, StampToast.__mt)
	W.Control._init(self)
	self.ctx = c
	--- { { country, count } } waiting their turn
	self._waiting = {} :: { any }
	self._showing = false
	--- counts the toasts shown: a timer of an older one does nothing
	self._serial = 0
	--- the countries toasted in this match ({ [CODE] = true }), the match they were toasted in (its
	--- GameState) and its nations' countries ({ [name] = CODE })
	self._told = {} :: { [string]: boolean }
	self._told_in = nil :: any
	self._nation_codes = nil :: { [string]: string }?
	--- where the lead put it (nil: under the top edge)
	self._top = nil :: number?
	self:set_mouse_filter(W.MOUSE_IGNORE)
	self:set_anchors_and_offsets_preset(W.PRESET_FULL_RECT)
	local T = UITheme
	local card = GlassPanel.new(14.0, 9.0, T.R_MD, true, 22)
	card:set_mouse_filter(W.MOUSE_IGNORE)
	card:set_tint(T.c(T.WINDOW, 0.94))
	card:set_border(T.c(T.GOLD, 0.6))
	card:set_accent(T.GOLD)
	self.card = card
	local row = T.hbox(12)
	self._row = row
	card:add_child(row)
	-- the flag, on the album's dark plate
	local host = W.Control.new()
	host:set_mouse_filter(W.MOUSE_IGNORE)
	host:set_min_size(StampToast.FLAG)
	host.size_flags_vertical = W.SHRINK_CENTER
	self._flag_host = host
	row:add_child(host)
	local plate = Instance.new("Frame")
	plate.Name = "Plate"
	plate.BackgroundColor3 = Color3.new(0, 0, 0)
	plate.BorderSizePixel = 0
	plate.Size = UDim2.fromScale(1, 1)
	plate.ZIndex = 2
	plate.Parent = host.gui
	local pc = Instance.new("UICorner")
	pc.CornerRadius = UDim.new(0, 5)
	pc.Parent = plate
	local flag = Instance.new("ImageLabel")
	flag.Name = "Flag"
	flag.BackgroundTransparency = 1
	flag.ScaleType = Enum.ScaleType.Fit
	flag.Position = UDim2.fromOffset(3, 3)
	flag.Size = UDim2.new(1, -6, 1, -6)
	flag.ZIndex = 3
	flag.Parent = plate
	host:_part(plate, "BackgroundTransparency", 0.3)
	host:_part(flag, "ImageTransparency", 1.0)
	self._flag = flag
	local v = T.vbox(1)
	v.size_flags_vertical = W.SHRINK_CENTER
	v:add_child(T.caption("new country", 10, T.GOLD))
	self._country = T.label("", 16, 800, T.TEXT)
	v:add_child(self._country)
	row:add_child(v)
	local div = T.vdivider(26.0)
	div.size_flags_vertical = W.SHRINK_CENTER
	row:add_child(div)
	-- the album's count once this one is stamped
	local n = T.vbox(1)
	n.size_flags_vertical = W.SHRINK_CENTER
	self._count_cap = T.caption("passport", 10, T.TEXT_3)
	n:add_child(self._count_cap)
	self._count = T.label("", 16, 800, T.AMBER)
	n:add_child(self._count)
	row:add_child(n)
	self:add_child(card)
	card:set_visible(false)
	return self
end

--- Shows "NEW COUNTRY" for country `code` ("FR"; any case). `count_after`: the album's count with this
--- stamp in it (left out: what the client knows plus the toasts already waiting). A code the album
--- does not have shows nothing.
function StampToast.show(self, code: any, count_after: number?)
	if type(code) ~= "string" then
		return
	end
	local country = Album.get(string.upper(code))
	if country == nil or #self._waiting >= StampToast.MAX_WAITING then
		return
	end
	local n = count_after
	if type(n) ~= "number" then
		n = Album.count(ProgressStore.stamps()) + #self._waiting + (if self._showing then 1 else 0) + 1
	end
	table.insert(self._waiting, { country = country, count = math.clamp(math.floor(n), 1, Album.TOTAL) })
	if not self._showing then
		self:_show_next()
	end
end

--- The next toast that waits, or none: the card goes.
function StampToast._show_next(self)
	local card = self.card
	local item = table.remove(self._waiting, 1)
	self._serial += 1
	if item == nil then
		self._showing = false
		card:set_visible(false)
		return
	end
	self._showing = true
	local serial = self._serial
	local country = item.country
	self._country:set_text(country.name)
	self._count:set_text(string.format("%d / %d", item.count, Album.TOTAL))
	local it = Cosmetics.item("flag_" .. string.lower(country.code))
	if it ~= nil then
		self._flag.Image = Cosmetics.flag_image(it)
		self._flag.ImageRectOffset = Vector2.new(it.x, it.y)
		self._flag.ImageRectSize = Vector2.new(it.w, it.h)
	else
		self._flag.Image = ""
	end
	card:set_visible(true)
	card:set_modulate_a(1.0)
	self:apply_layout()
	-- (the toast is one card of the top centre column: UIRoot._stack_top puts it under the others)
	self.ctx:restack_top()
	UICtx.pop_in(card, 0.0, 0.94, 0.3, true)
	self.ctx:sfx("star_get", -4.0)
	W.timer(if #self._waiting > 0 then StampToast.HOLD_BUSY else StampToast.HOLD, function()
		if serial ~= self._serial then
			return
		end
		local t = card:create_tween()
		t:tween_property(card, "modulate:a", 0.0, 0.22)
		t:tween_callback(function()
			if serial == self._serial then
				self:_show_next()
			end
		end)
	end)
end

--- Nothing shown, nothing waiting (a match ended, the title is back).
function StampToast.clear(self)
	table.clear(self._waiting)
	self._serial += 1
	self._showing = false
	self.card:set_visible(false)
end

--- GameState.owner_eliminated(id, killer): a toast when the player's own nation conquered a country
--- they have no stamp of yet, once a country in a match (Texas, then Alaska: one toast).
function StampToast.on_eliminated(self, id: number, killer: number)
	local ctx = self.ctx
	local state = ctx.state
	if state == nil or killer == 0 or killer ~= ctx:me() then
		return
	end
	local o = state:get_owner(id)
	if o == nil or o.kind ~= Defs.KIND_NATION or type(o.name) ~= "string" then
		return
	end
	if self._told_in ~= state then
		-- (another match: its own nations, nothing told yet)
		self._told_in = state
		self._nation_codes = nil
		table.clear(self._told)
	end
	local codes = self._nation_codes
	if codes == nil then
		local map = state.map
		codes = Album.nation_codes(if type(map) == "table" then map.nations else nil)
		self._nation_codes = codes
	end
	local code = codes[o.name]
	if code == nil or self._told[code] or ProgressStore.has(code) then
		return
	end
	self._told[code] = true
	-- the album's count with every country of this match in it that the server has not stamped yet
	local n = Album.count(ProgressStore.stamps())
	for told in self._told do
		if not ProgressStore.has(told) then
			n += 1
		end
	end
	-- (round 4) the hype layer's "Conquered!" card carries the stamp when it takes it (one moment, not
	-- two cards): `sink(id, code, n)` -> true (UIRoot sets it to UI/Hype.take_stamp)
	local sink = self.sink
	if type(sink) == "function" and sink(id, code, n) == true then
		return
	end
	self:show(code, n)
end

--- Top centre, `y` logical px under the top edge (kept for later calls), clear of the top left
--- buttons. Without a `y`: under where a match's status pill, alert and first notice sit (UIRoot's
--- notices start 96 px down, 70 on a phone).
function StampToast.apply_layout(self, y: number?)
	if type(y) == "number" then
		self._top = y
	end
	local ctx = self.ctx
	local compact = ctx.compact == true
	local card = self.card
	self._country:set_font_size(if compact then 14 else 16)
	self._count:set_font_size(if compact then 14 else 16)
	self._row:set_separation(if compact then 9 else 12)
	self._flag_host:set_min_size(if compact then StampToast.FLAG * 0.86 else StampToast.FLAG)
	local ins = ctx.insets
	local top = self._top or ((if ins ~= nil then ins.y else 0) + (if compact then 114.0 else 150.0))
	card.anchor_left, card.anchor_right = 0.5, 0.5
	card.anchor_top, card.anchor_bottom = 0.0, 0.0
	card.grow_horizontal = W.GROW_BOTH
	card.grow_vertical = W.GROW_END
	local dx, yy = ctx:place_top(card:get_combined_minimum_size().X, top)
	card.offset_left = dx
	card.offset_right = dx
	card.offset_top = yy
	card.offset_bottom = yy
	card:reset_size()
end

return StampToast
