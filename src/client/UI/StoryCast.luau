--!nonstrict
-- The story's cast as the interface sees it (this fork: story; Data/Campaign has the characters): who
-- the `who` of a scene's step, of a radio line or of a mission's boss is (name, role, side, colour),
-- and their portrait. The portraits are UI/CastPortrait's (a 3D bust). While that module is not in the
-- place, or fails to build one, a round plate in the character's colour with their initial stands in:
-- it has the same methods, so every caller is written once and never asks which of the two it holds.
-- Everything here reads Data/Campaign's new fields as "may be missing": with the old data (no CAST)
-- the two names the campaign always had (Major Atlas, Commander Vex) still come out right.
--
--   StoryCast.info(who, level?)  -> { id, name, short, role, side ("ally" | "enemy" | "neutral": data for
--                                     the code, never shown as a label: the player works sides out),
--                                     color (Color3), text (Color3: readable on dark glass), bio, quote,
--                                     first_level, known, player }
--                                   `level`: the mission the line belongs to (an old line by "vex" is
--                                   then said by that mission's boss)
--   StoryCast.boss(level)        -> info of the mission's boss, or nil when it has none
--   StoryCast.portrait(size)     -> a W.Control with a square minimum size: the real bust, or the plate
--   StoryCast.plate(size)        -> the plate itself (set_character(nil): a dark "?" for somebody the
--                                   player has not met)
--   StoryCast.call(p, method, ...)   a portrait's method, kept from breaking its caller
--   StoryCast.roman(n)           -> 3 -> "III"
--   StoryCast.PLAYER             the `who` that means the player
-- A portrait's methods (both kinds): set_character(id | "player" | nil), set_mood(mood?),
-- set_talking(on), set_dim(on), set_flip(on), set_size(px).

local UITheme = require("./UITheme")
local W = require("./Widgets")
local UICtx = require("./UICtx")
local Data = UICtx.data("Campaign")

local IS_ROBLOX = typeof(game) == "Instance"

local StoryCast = {}

StoryCast.PLAYER = if type(Data.PLAYER) == "string" then Data.PLAYER else "player"
--- What the player is called in a scene, and under their name.
StoryCast.PLAYER_NAME = "Commander"
StoryCast.PLAYER_ROLE = "You"

local WHITE = Color3.new(1, 1, 1)
--- The plate of somebody not met yet, and of a `who` nobody knows.
local UNKNOWN = Color3.fromRGB(96, 110, 140)
local MYSTERY = Color3.fromRGB(14, 28, 48)

--- The two the campaign had before it had a cast (and what an unknown id falls back to).
local OLD = {
	-- (roles that never say whose side anybody is on: `side` is data, no screen shows it as a label)
	atlas = { name = Data.MENTOR or "Major Atlas", short = "Atlas", role = "Map-maker", side = "ally", color = UITheme.CYAN },
	vex = { name = Data.RIVAL or "Commander Vex", short = "Vex", role = "Commander", side = "enemy", color = UITheme.RED },
}

--- A cast colour (0xRRGGBB, or a Color3) as a Color3.
local function color_of(v: any, default: Color3): Color3
	if typeof(v) == "Color3" then
		return v
	end
	if type(v) == "number" and v == v then
		local n = math.clamp(math.floor(v), 0, 0xFFFFFF)
		return Color3.fromRGB(bit32.band(bit32.rshift(n, 16), 255), bit32.band(bit32.rshift(n, 8), 255), bit32.band(n, 255))
	end
	return default
end
StoryCast.color_of = color_of

--- `c` light enough to read as text on the dark glass (a dark cast colour is lifted towards white).
local function readable(c: Color3): Color3
	local lum = 0.2126 * c.R + 0.7152 * c.G + 0.0722 * c.B
	if lum >= 0.5 then
		return c
	end
	return c:Lerp(WHITE, math.clamp((0.5 - lum) * 1.4, 0.0, 0.7))
end

--- Data/Campaign's character `id`, or nil (no cast in the data, or no such id).
local function cast_of(id: any): any
	if type(id) ~= "string" or id == "" then
		return nil
	end
	if type(Data.cast) == "function" then
		local ok, c = pcall(Data.cast, id)
		if ok and type(c) == "table" then
			return c
		end
	end
	local all = Data.CAST
	local c = if type(all) == "table" then all[id] else nil
	return if type(c) == "table" then c else nil
end

local function text_of(v: any, default: string): string
	return if type(v) == "string" and v ~= "" then v else default
end

--- Who `who` is. Never nil: an id nobody knows comes out as a quiet neutral with the id as its name.
function StoryCast.info(who: any, level: any?): any
	local id = if type(who) == "string" then who else ""
	if id == StoryCast.PLAYER or id == "player" then
		return {
			id = id,
			name = StoryCast.PLAYER_NAME,
			short = StoryCast.PLAYER_NAME,
			role = StoryCast.PLAYER_ROLE,
			side = "ally",
			color = UITheme.AMBER,
			text = UITheme.AMBER,
			bio = "",
			quote = "",
			known = true,
			player = true,
		}
	end
	local c = cast_of(id)
	if c == nil and id == "vex" and type(level) == "table" then
		-- (a line written for "vex" before the missions had bosses: this mission's boss says it)
		local b = cast_of(level.boss)
		if b ~= nil then
			c = b
			id = level.boss
		end
	end
	if c ~= nil then
		local side = if c.side == "enemy" or c.side == "neutral" then c.side else "ally"
		local col = color_of(c.color, if side == "enemy" then UITheme.RED elseif side == "ally" then UITheme.CYAN else UNKNOWN)
		local name = text_of(c.name, id)
		return {
			id = id,
			name = name,
			short = text_of(c.short, name),
			role = text_of(c.role, ""),
			side = side,
			color = col,
			text = readable(col),
			bio = text_of(c.bio, ""),
			quote = text_of(c.quote, ""),
			first_level = if type(c.first_level) == "string" then c.first_level else nil,
			known = true,
		}
	end
	local old = OLD[id] or (if id == "" then OLD.atlas else nil)
	if old ~= nil then
		return {
			id = if id == "" then "atlas" else id,
			name = old.name,
			short = old.short,
			role = old.role,
			side = old.side,
			color = old.color,
			text = old.color,
			bio = "",
			quote = "",
			known = true,
		}
	end
	local name = string.upper(string.sub(id, 1, 1)) .. string.sub(id, 2)
	return {
		id = id,
		name = name,
		short = name,
		role = "",
		side = "neutral",
		color = UNKNOWN,
		text = readable(UNKNOWN),
		bio = "",
		quote = "",
		known = false,
	}
end

--- The mission's boss (Data/Campaign level.boss), or nil when the data names none.
function StoryCast.boss(level: any): any
	if type(level) ~= "table" or cast_of(level.boss) == nil then
		return nil
	end
	return StoryCast.info(level.boss)
end

local ROMAN = { "I", "II", "III", "IV", "V", "VI", "VII", "VIII", "IX", "X", "XI", "XII" }
function StoryCast.roman(n: any): string
	local k = math.floor(tonumber(n) or 0)
	return ROMAN[k] or tostring(k)
end

-- ---------------------------------------------------------------------------------------------
-- The plate: what stands in for a portrait
-- ---------------------------------------------------------------------------------------------

local Plate = W.class(W.Control)
StoryCast.Plate = Plate

local function make(class: string, props: { [string]: any }, parent: Instance?): any
	local inst = Instance.new(class) :: any
	for k, v in props do
		inst[k] = v
	end
	if parent ~= nil then
		inst.Parent = parent
	end
	return inst
end

function Plate.new(size: number?)
	local self = setmetatable({}, Plate.__mt)
	W.Control._init(self)
	self:set_mouse_filter(W.MOUSE_IGNORE)
	self.size_flags_horizontal = W.SHRINK_CENTER
	self.size_flags_vertical = W.SHRINK_CENTER
	self._who = nil :: string?
	self._mood = nil :: string?
	self._dimmed = false
	self._flipped = false
	self._talks = false
	-- (every part is sized as a share of the node: a new size needs nothing redrawn)
	local disc = make("Frame", {
		Name = "Plate",
		BackgroundColor3 = MYSTERY,
		BorderSizePixel = 0,
		AnchorPoint = Vector2.new(0.5, 0.5),
		Position = UDim2.fromScale(0.5, 0.5),
		Size = UDim2.fromScale(0.88, 0.88),
		ZIndex = 2,
	}, self.gui)
	make("UICorner", { CornerRadius = UDim.new(0.5, 0) }, disc)
	-- lit from above: the colour at the top, a darker one at the foot
	make("UIGradient", {
		Rotation = 90,
		Color = ColorSequence.new(WHITE, Color3.new(0.5, 0.5, 0.56)),
	}, disc)
	local ring = make("UIStroke", {
		ApplyStrokeMode = Enum.ApplyStrokeMode.Border,
		Color = WHITE,
		Thickness = 2,
	}, disc)
	local letter = make("TextLabel", {
		Name = "Initial",
		BackgroundTransparency = 1,
		FontFace = UITheme.display(700),
		TextScaled = true,
		TextColor3 = WHITE,
		Text = "?",
		AnchorPoint = Vector2.new(0.5, 0.5),
		Position = UDim2.fromScale(0.5, 0.5),
		Size = UDim2.fromScale(0.5, 0.5),
		ZIndex = 3,
	}, disc)
	-- the one who is not speaking: a shade over the plate
	local shade = make("Frame", {
		Name = "Shade",
		BackgroundColor3 = Color3.new(0, 0, 0),
		BorderSizePixel = 0,
		Size = UDim2.fromScale(1, 1),
		ZIndex = 4,
	}, disc)
	make("UICorner", { CornerRadius = UDim.new(0.5, 0) }, shade)
	self._disc = disc
	self._ring = ring
	self._letter = letter
	self._shade = shade
	self:_part(disc, "BackgroundTransparency", 1.0)
	self:_part(ring, "Transparency", 0.3)
	self:_part(letter, "TextTransparency", 0.75)
	self:_part(shade, "BackgroundTransparency", 0.0)
	self:set_size(size or 96)
	return self
end

--- The character shown: a cast id, the player, or nil (a dark plate with a "?").
function Plate.set_character(self, who: any)
	self._who = if type(who) == "string" then who else nil
	if self._who == nil then
		self._disc.BackgroundColor3 = MYSTERY
		self._letter.Text = "?"
		self:_part(self._letter, "TextTransparency", 0.75)
		self:_part(self._ring, "Transparency", 0.3)
		return
	end
	local i = StoryCast.info(self._who)
	self._disc.BackgroundColor3 = i.color
	local first = string.match(i.short, "%a") or string.match(i.name, "%a") or "?"
	self._letter.Text = string.upper(first)
	self:_part(self._letter, "TextTransparency", 1.0)
	self:_part(self._ring, "Transparency", if self._talks then 0.95 else 0.55)
end

--- (a plate has no face: the mood is kept, nothing shows it)
function Plate.set_mood(self, mood: any)
	self._mood = if type(mood) == "string" then mood else nil
end

--- Speaking now: the ring lights up.
function Plate.set_talking(self, on: any)
	self._talks = on == true
	if self._who ~= nil then
		self:_part(self._ring, "Transparency", if self._talks then 0.95 else 0.55)
	end
end

--- Not the one speaking: darker and a bit smaller.
function Plate.set_dim(self, on: any)
	self._dimmed = on == true
	self:_part(self._shade, "BackgroundTransparency", if self._dimmed then 0.5 else 0.0)
	self:set_scale(if self._dimmed then 0.9 else 1.0)
end

--- (a plate looks the same both ways)
function Plate.set_flip(self, on: any)
	self._flipped = on == true
end

function Plate.set_size(self, size: number)
	local s = math.max(8, math.floor(tonumber(size) or 96))
	self:set_min_size(Vector2.new(s, s))
end

--- The plate, whatever UI/CastPortrait does (a "?" for somebody not met yet is always this).
function StoryCast.plate(size: number?): any
	return Plate.new(size)
end

-- ---------------------------------------------------------------------------------------------
-- The real portrait, when it is there
-- ---------------------------------------------------------------------------------------------

--- UI/CastPortrait once it has been looked for: the module, or false (not in the place, or it failed
--- to load). Looked for on the first portrait asked for, not when this module loads.
local _real: any = nil

local function real(): any
	if _real == nil then
		_real = false
		if IS_ROBLOX then
			local inst = (script :: any).Parent:FindFirstChild("CastPortrait")
			if inst ~= nil then
				local ok, m = pcall(require, inst)
				if ok and type(m) == "table" and type(m.new) == "function" then
					_real = m
				elseif not ok then
					W.report_error("CastPortrait (the plate stands in)", m)
				end
			end
		end
	end
	return _real
end

--- A portrait of `size` logical px: UI/CastPortrait's bust, or the plate while there is none.
function StoryCast.portrait(size: number?): any
	local px = math.max(8, math.floor(tonumber(size) or 96))
	local M = real()
	if M then
		local ok, p = pcall(M.new, px)
		if ok and type(p) == "table" and p.gui ~= nil then
			return p
		end
		if not ok then
			W.report_error("CastPortrait.new (the plate stands in)", p)
		end
	end
	return Plate.new(px)
end

--- Calls portrait `p`'s `method`. A portrait that fails there is reported once and the caller goes on:
--- a cutscene must never stop half way because a face could not be drawn.
function StoryCast.call(p: any, method: string, ...: any)
	local f = if p ~= nil then p[method] else nil
	if type(f) ~= "function" then
		return
	end
	local ok, err = pcall(f, p, ...)
	if not ok then
		W.report_error("portrait " .. method, err)
	end
end

return StoryCast
