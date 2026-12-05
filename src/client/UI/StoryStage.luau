--!nonstrict
-- The story stage's rules (this fork: story), with no Roblox instance in them, so tests/story_stage.luau
-- runs them in Lune. UI/StoryScene (the full-screen stage) and UI/StoryBoard (its map board) draw what
-- these work out; Data/Campaign writes the steps (the schema is in its header: `stage`, `dossier`,
-- `choice`, Campaign.ENDINGS, Campaign.VILLAINS).
--
--   StoryStage.steps(scene) -> { step }      a scene's steps as the stage plays them:
--        { kind = "say", who, text, mood } | { kind = "narrate", text } | { kind = "card", title, text }
--        | { kind = "choice", text (the prompt), options = { { text, ending } } }
--        each with `stages` (the step's `stage` tables, in order: a step that shows nothing gives its
--        stage to the next one that does) and `dossier` (a cast id or nil). Anything else is left out.
--   StoryStage.initial(map) -> state         { map, focus = { x, y, zoom }, marks, arrows, zones,
--                                              white (the map is wiped), charging (the Eraser hums) }
--   StoryStage.apply(state, stage) -> state, fx    one `stage` on top of `state` (a new table; `state`
--                                              is not changed). fx: the effect that plays now, or nil
--   StoryStage.state_at(steps, n, map) -> state, fx   what the board shows at step n of `steps`
--   StoryStage.view(aspect, w, h, focus, room?) -> { x, y, w, h }   where the map's picture lies on a
--        board of w x h (logical px), the focus in the middle of the free room (room = { l, t, r, b }:
--        what covers the board's edges), never leaving empty room once the picture is bigger than it
--   StoryStage.to_board(view, x, y) -> bx, by      a map point (0..1) on the board
--   StoryStage.lerp_focus(a, b, k) -> focus        pans (zoom in log space)
--   StoryStage.scene_info(Data, scene) -> info     what kind of scene, its mission, map, header lines
--   StoryStage.endings(Data) -> { ending }         Campaign.ENDINGS in order (good, bad, then others)
--   StoryStage.ending_scene(Data, id) -> scene?    the scene a choice's ending plays
--   StoryStage.seen(v) -> { [id] = true }          the [ui] setting `story_endings`, made safe
--   StoryStage.with_ending(v, id) -> table         that setting with ending `id` seen (a new table)
--   StoryStage.count_seen(Data, v) -> seen, total  "Endings 1/2"

local StoryStage = {}

--- The [ui] setting that keeps the endings a player has seen ({ good = true, bad = true }): one nested
--- level of scalars, as Net/Settings keeps them.
StoryStage.ENDINGS_KEY = "story_endings"
--- The kinds of mark the board draws, and its effects. Anything else in the data is left out.
StoryStage.KINDS = { capital = true, base = true, eraser = true, antenna = true, crate = true, target = true, star = true }
StoryStage.FX = { whiteout = true, eraser_charge = true, eraser_fire = true, redraw = true, scan = true }
StoryStage.ZOOM_MIN = 1.0
StoryStage.ZOOM_MAX = 3.0
--- A zone's radius, in map widths.
StoryStage.R_MIN = 0.02
StoryStage.R_MAX = 0.5
StoryStage.LABEL_MAX = 24
--- At most this many of each on the board (the oldest go first).
StoryStage.MAX_MARKS = 24
StoryStage.MAX_ARROWS = 12
StoryStage.MAX_ZONES = 8
--- The map a scene's board starts on when the scene belongs to no mission (prologue, epilogue, endings).
StoryStage.DEFAULT_MAP = "world"
--- Zoom 1 = the size at which the whole map fits this share of the free room (but the picture never
--- gets smaller than what covers the whole board: StoryStage.view).
StoryStage.MARGIN = 0.94
--- Hi-res board pictures (1024 px, tools/story/render_boards.py): [map id] = "rbxassetid://...". Until
--- one is uploaded the board shows the map's own thumbnail (Assets/MapThumbs).
--- (uploaded 2026-12-04 with the owner's OK: "yes upload whatver u want")
StoryStage.BOARD_ART = {
	world = "rbxassetid://82108822357378",
	oceania = "rbxassetid://106399046971001",
	southamerica = "rbxassetid://80417385378003",
	africa = "rbxassetid://101884431450918",
	middleeast = "rbxassetid://133471749151930",
	mediterranean = "rbxassetid://114663789197065",
	europe = "rbxassetid://132748157850307",
	unitedstates = "rbxassetid://73029868508315",
	northamerica = "rbxassetid://109352485387991",
	asia = "rbxassetid://116791551694720",
} :: { [string]: string }

-- ---------------------------------------------------------------------------------------------
-- Reading the data (whatever is there: a field that is missing or wrong is left out, never an error)
-- ---------------------------------------------------------------------------------------------

--- A finite number in [lo, hi], or nil.
local function num(v: any, lo: number, hi: number): number?
	if type(v) ~= "number" or v ~= v or v == math.huge or v == -math.huge then
		return nil
	end
	return math.clamp(v, lo, hi)
end
StoryStage.num = num

local function str(v: any, max: number?): string?
	if type(v) ~= "string" or v == "" then
		return nil
	end
	if max ~= nil and #v > max then
		return string.sub(v, 1, max)
	end
	return v
end

local function point(p: any): any
	if type(p) ~= "table" then
		return nil
	end
	local x, y = num(p.x, 0, 1), num(p.y, 0, 1)
	if x == nil or y == nil then
		return nil
	end
	return { x = x, y = y }
end

--- A mark of the data made safe: { x, y, kind, who?, label? }, or nil.
function StoryStage.mark(m: any): any
	local p = point(m)
	if p == nil or type(m.kind) ~= "string" or not StoryStage.KINDS[m.kind] then
		return nil
	end
	return { x = p.x, y = p.y, kind = m.kind, who = str(m.who, 32), label = str(m.label, StoryStage.LABEL_MAX) }
end

--- An arrow made safe: { from = { x, y }, to = { x, y }, who? }, or nil (also when it has no length).
function StoryStage.arrow(a: any): any
	if type(a) ~= "table" then
		return nil
	end
	local f, t = point(a.from), point(a.to)
	if f == nil or t == nil or (math.abs(f.x - t.x) < 1e-4 and math.abs(f.y - t.y) < 1e-4) then
		return nil
	end
	return { from = f, to = t, who = str(a.who, 32) }
end

--- A zone made safe: { x, y, r, who? }, or nil.
function StoryStage.zone(z: any): any
	local p = point(z)
	if p == nil then
		return nil
	end
	local r = num(z.r, StoryStage.R_MIN, StoryStage.R_MAX)
	if r == nil then
		return nil
	end
	return { x = p.x, y = p.y, r = r, who = str(z.who, 32) }
end

--- A choice's options made safe: { { text, ending } } (an option without a text or an ending is left
--- out), or nil when none is left.
function StoryStage.options(choice: any): any
	if type(choice) ~= "table" or type(choice.options) ~= "table" then
		return nil
	end
	local out = {}
	for _, o in ipairs(choice.options) do
		if type(o) == "table" then
			local text, ending = str(o.text, 40), str(o.ending, 32)
			if text ~= nil and ending ~= nil then
				table.insert(out, { text = text, ending = ending })
			end
		end
		if #out >= 3 then
			break
		end
	end
	return if #out > 0 then out else nil
end

--- A scene's steps as the stage plays them (see the header). `stages` holds the step's own `stage`
--- after any a skipped step had left for it.
function StoryStage.steps(scene: any): { any }
	local out = {}
	local raw = if type(scene) == "table" then scene.steps else nil
	if type(raw) ~= "table" then
		return out
	end
	local waiting = {}
	for _, s in ipairs(raw) do
		if type(s) == "table" then
			local step = nil
			if type(s.choice) == "table" then
				local options = StoryStage.options(s.choice)
				local prompt = str(s.choice.prompt, 80) or "What do you do?"
				if options ~= nil then
					step = { kind = "choice", text = prompt, options = options }
				end
			elseif type(s.card) == "table" and str(s.card.title) ~= nil then
				step = { kind = "card", title = s.card.title, text = if type(s.card.text) == "string" then s.card.text else "" }
			elseif str(s.narrate) ~= nil then
				step = { kind = "narrate", text = s.narrate }
			elseif str(s.text) ~= nil then
				step = {
					kind = "say",
					who = s.who,
					text = s.text,
					mood = if type(s.mood) == "string" then s.mood else nil,
				}
			end
			if type(s.stage) == "table" then
				table.insert(waiting, s.stage)
			end
			if step ~= nil then
				step.stages = waiting
				waiting = {}
				step.dossier = str(s.dossier, 32)
				table.insert(out, step)
			end
		end
	end
	return out
end

-- ---------------------------------------------------------------------------------------------
-- What the board shows
-- ---------------------------------------------------------------------------------------------

function StoryStage.initial(map: string?): any
	return {
		map = if type(map) == "string" and map ~= "" then map else StoryStage.DEFAULT_MAP,
		focus = { x = 0.5, y = 0.5, zoom = 1.0 },
		marks = {},
		arrows = {},
		zones = {},
		white = false,
		charging = false,
	}
end

local function copy_list(t: { any }): { any }
	return table.move(t, 1, #t, 1, {})
end

local function push(list: { any }, v: any, max: number)
	table.insert(list, v)
	while #list > max do
		table.remove(list, 1)
	end
end

--- `stage` on top of `state` (see the header). A new map starts clean: nothing drawn, the whole map,
--- colour back, the Eraser quiet (then this stage's own focus, marks and effect).
function StoryStage.apply(state: any, stage: any): (any, string?)
	local s = {
		map = state.map,
		focus = state.focus,
		marks = copy_list(state.marks),
		arrows = copy_list(state.arrows),
		zones = copy_list(state.zones),
		white = state.white,
		charging = state.charging,
	}
	if type(stage) ~= "table" then
		return s, nil
	end
	local map = str(stage.map, 64)
	if map ~= nil then
		map = string.match(map, "^(.-)@%d+$") or map
		if map ~= s.map then
			s.map = map
			s.focus = { x = 0.5, y = 0.5, zoom = 1.0 }
			s.marks, s.arrows, s.zones = {}, {}, {}
			s.white, s.charging = false, false
		end
	end
	if type(stage.focus) == "table" then
		local f = stage.focus
		s.focus = {
			x = num(f.x, 0, 1) or s.focus.x,
			y = num(f.y, 0, 1) or s.focus.y,
			zoom = num(f.zoom, StoryStage.ZOOM_MIN, StoryStage.ZOOM_MAX) or s.focus.zoom,
		}
	end
	if stage.clear == true then
		s.marks, s.arrows, s.zones = {}, {}, {}
		s.charging = false
	end
	if type(stage.marks) == "table" then
		for _, m in ipairs(stage.marks) do
			local v = StoryStage.mark(m)
			if v ~= nil then
				push(s.marks, v, StoryStage.MAX_MARKS)
			end
		end
	end
	if type(stage.arrows) == "table" then
		for _, a in ipairs(stage.arrows) do
			local v = StoryStage.arrow(a)
			if v ~= nil then
				push(s.arrows, v, StoryStage.MAX_ARROWS)
			end
		end
	end
	if type(stage.zones) == "table" then
		for _, z in ipairs(stage.zones) do
			local v = StoryStage.zone(z)
			if v ~= nil then
				push(s.zones, v, StoryStage.MAX_ZONES)
			end
		end
	end
	local fx = if type(stage.fx) == "string" and StoryStage.FX[stage.fx] then stage.fx else nil
	if fx == "whiteout" then
		s.white = true
	elseif fx == "redraw" then
		s.white = false
	elseif fx == "eraser_charge" then
		s.charging = true
	elseif fx == "eraser_fire" then
		s.charging = false
		s.white = true
	end
	return s, fx
end

--- The board at step `n` of `steps` (StoryStage.steps: each step's `stages`; a raw step's `stage` is
--- read too), starting from `map`. fx: the effect of step n itself (the last one of its stages).
function StoryStage.state_at(steps: { any }, n: number, map: string?): (any, string?)
	local s = StoryStage.initial(map)
	local fx = nil
	for i = 1, math.min(n, #steps) do
		local step = steps[i]
		local list = if type(step) == "table" then (step.stages or (if step.stage ~= nil then { step.stage } else nil)) else nil
		local step_fx = nil
		if type(list) == "table" then
			for _, stage in ipairs(list) do
				local f
				s, f = StoryStage.apply(s, stage)
				if f ~= nil then
					step_fx = f
				end
			end
		end
		if i == n then
			fx = step_fx
		end
	end
	return s, fx
end

-- (the shape, the free room's corner and size, the focus, each read safely)
local function room_of(aspect: number, w: number, h: number, room: any?): (number, number, number, number, number)
	local a = if type(aspect) == "number" and aspect > 0.05 and aspect < 20 then aspect else 2.0
	local l = if room ~= nil then room.l or 0 else 0
	local t = if room ~= nil then room.t or 0 else 0
	local rw = math.max(1, w - l - (if room ~= nil then room.r or 0 else 0))
	local rh = math.max(1, h - t - (if room ~= nil then room.b or 0 else 0))
	return a, l, t, rw, rh
end

local function focus_of(focus: any): (number, number, number, number)
	local f = if type(focus) == "table" then focus else {}
	local zoom = math.clamp(if type(f.zoom) == "number" and f.zoom == f.zoom then f.zoom else 1.0, StoryStage.ZOOM_MIN, StoryStage.ZOOM_MAX)
	local fx = math.clamp(if type(f.x) == "number" and f.x == f.x then f.x else 0.5, 0, 1)
	local fy = math.clamp(if type(f.y) == "number" and f.y == f.y then f.y else 0.5, 0, 1)
	local boost = math.clamp(if type(f.boost) == "number" and f.boost == f.boost then f.boost else 1.0, 1.0, StoryStage.KEY_BOOST_MAX)
	return zoom, fx, fy, boost
end

-- The picture's size: it always COVERS the whole board (no empty edge at any zoom or room), and it is
-- `zoom` x the size that fits the free room (StoryStage.MARGIN of it) when that is bigger. (Not
-- cover x zoom: on a phone the free room is a short band, and cover x zoom put two in three of a
-- step's marks outside it; see tests/story_stage.luau.)
local function size_of(a: number, w: number, h: number, rw: number, rh: number, zoom: number, boost: number?): (number, number)
	local cover = math.max(w, h * a)
	local fit = StoryStage.MARGIN * math.min(rw, rh * a)
	local pw = math.max(cover, fit * zoom) * (boost or 1.0)
	return pw, pw / a
end

-- (the picture's corner held so it never leaves an empty edge on the board)
local function hold(p: number, size: number, board: number): number
	return math.clamp(p, math.min(0, board - size), 0)
end

--- Where the map's picture lies on a board `w` x `h` (logical px) with focus { x, y, zoom } in the middle
--- of the free room (`room` = { l, t, r, b }: what covers the board's edges; nil: none). `aspect` = the
--- picture's width / height. The picture always covers the whole board (no empty edge, ever); zoomed in
--- it is `zoom` x the size that fits the free room when that is bigger; it is moved no further than its
--- edges allow. -> { x, y, w, h } (logical px, the board's top left = 0, 0).
function StoryStage.view(aspect: number, w: number, h: number, focus: any, room: any?): any
	local bw, bh = math.max(1, w), math.max(1, h)
	local a, l, t, rw, rh = room_of(aspect, bw, bh, room)
	local zoom, fx, fy, boost = focus_of(focus)
	local pw, ph = size_of(a, bw, bh, rw, rh, zoom, boost)
	local px = hold(l + rw * 0.5 - fx * pw, pw, bw)
	local py = hold(t + rh * 0.5 - fy * ph, ph, bh)
	return { x = px, y = py, w = pw, h = ph }
end

-- (one axis: where the picture's corner goes so the points' extent [lo, hi] (map units) lies in the
-- free room [rlo, rhi] with `g0` / `g1` px to spare, the picture still covering the board, as near
-- `want` (the corner the written focus gives) as that allows -> corner, whether they fit. When they do
-- not, their middle as near the free room's middle as the edges allow.)
local function place_axis(lo: number, hi: number, want: number, size: number, board: number, rlo: number, rhi: number, g0: number, g1: number): (number, boolean)
	local cmin, cmax = math.min(0, board - size), 0
	if lo > hi then
		return math.clamp(want, cmin, cmax), true
	end
	local a = math.max(cmin, rlo + g0 - lo * size)
	local b = math.min(cmax, rhi - g1 - hi * size)
	if a <= b then
		return math.clamp(want, a, b), true
	end
	return math.clamp((rlo + rhi) * 0.5 - (lo + hi) * 0.5 * size, cmin, cmax), false
end

StoryStage.FRAME_ZOOMS = 40
--- How much bigger than the step's zoom makes it the picture may be drawn (focus.boost), at most, and
--- only to bring a capital or a named mark out from under the file card, the header or the strip when
--- no zoom up to the written one can (a tall map on a phone: the picture is as wide as the board, so
--- it cannot slide sideways at all). 1 = never closer than the data's zoom.
StoryStage.KEY_BOOST_MAX = 1.35
StoryStage.KEY_BOOST_STEPS = 7

--- The focus the board should pan to for `focus` when `points` are on it (map points { x, y, rank }:
--- rank 1 a capital or a named mark, 2 another mark (the default), 3 an arrow's end or a zone's middle).
--- The closest zoom, never closer than the written one and never so far that the picture stops covering
--- the board, at which ALL the points lie in the free room with `pad` logical px to spare (a number, or
--- { l, t, r, b }), moved as little from the written focus as that needs. When no zoom fits them all, the
--- most that do fit, in order: the rank 1 marks first (in the data's order), then the other marks, then
--- the arrows' ends and the zones; a point that does not fit with those before it is left out. A rank 1
--- mark that fits at no zoom up to the written one may bring the board closer, by focus.boost up to
--- KEY_BOOST_MAX (the least that does). No point fits (each lies under the header or the strip however
--- it is framed): the written focus. The result { x, y, zoom, boost } is the focus the board really
--- shows (where the map's edges stop a pan, the x, y it stops at), so a pan from it never stands still.
--- Same arguments as StoryStage.view.
function StoryStage.frame(aspect: number, w: number, h: number, focus: any, room: any?, points: { any }?, pad: any?): any
	local bw, bh = math.max(1, w), math.max(1, h)
	local a, l, t, rw, rh = room_of(aspect, bw, bh, room)
	local zoom, fx, fy, own_boost = focus_of(focus)
	local gl, gt, gr, gb = 0, 0, 0, 0
	if type(pad) == "number" then
		local g = math.max(0, pad)
		gl, gt, gr, gb = g, g, g, g
	elseif type(pad) == "table" then
		gl, gt, gr, gb = math.max(0, pad.l or 0), math.max(0, pad.t or 0), math.max(0, pad.r or 0), math.max(0, pad.b or 0)
	end
	-- the points, the rank 1 marks first, then the others, then the arrows and the zones
	local order = {} :: { any }
	if type(points) == "table" then
		for rank = 1, 3 do
			for _, p in points do
				if type(p) == "table" and type(p.x) == "number" and type(p.y) == "number" and p.x == p.x and p.y == p.y then
					local r = if p.rank == 1 or p.rank == 3 then p.rank else 2
					if r == rank then
						table.insert(order, p)
					end
				end
			end
		end
	end
	local function result(z: number, px: number, py: number, pw: number, ph: number, b: number?): any
		return {
			x = math.clamp((l + rw * 0.5 - px) / pw, 0, 1),
			y = math.clamp((t + rh * 0.5 - py) / ph, 0, 1),
			zoom = z,
			boost = b or 1.0,
		}
	end
	-- the zooms tried: the written one, then out to 1 (evenly in log space; at 1 the picture just covers)
	local zs = {} :: { number }
	local n = StoryStage.FRAME_ZOOMS
	for k = 0, n do
		table.insert(zs, zoom * math.exp(-math.log(zoom) * k / n))
	end
	-- (the extent [x0, x1] x [y0, y1] placed at zoom z and boost b -> the corner, the size, whether it fits)
	local function try(z: number, b: number, x0: number, x1: number, y0: number, y1: number): (number, number, number, number, boolean)
		local pw, ph = size_of(a, bw, bh, rw, rh, z, b)
		local px, okx = place_axis(x0, x1, l + rw * 0.5 - fx * pw, pw, bw, l, l + rw, gl, gr)
		if not okx then
			return 0, 0, pw, ph, false
		end
		local py, oky = place_axis(y0, y1, t + rh * 0.5 - fy * ph, ph, bh, t, t + rh, gt, gb)
		return px, py, pw, ph, oky
	end
	-- (the closest zoom up to the written one at which the extent fits; else, up to `most`, the least
	-- boost at the written zoom -> the focus, the boost; nil: none)
	local function fit(x0: number, x1: number, y0: number, y1: number, most: number): (any, number)
		for _, z in zs do
			local px, py, pw, ph, ok = try(z, 1.0, x0, x1, y0, y1)
			if ok then
				return result(z, px, py, pw, ph), 1.0
			end
		end
		if most > 1.0 then
			local m = StoryStage.KEY_BOOST_STEPS
			for k = 1, m do
				local b = 1.0 + (most - 1.0) * k / m
				local px, py, pw, ph, ok = try(zoom, b, x0, x1, y0, y1)
				if ok then
					return result(zoom, px, py, pw, ph, b), b
				end
			end
		end
		return nil, 1.0
	end
	local x0, x1, y0, y1 = math.huge, -math.huge, math.huge, -math.huge
	local best, boost = nil, 1.0
	for _, p in order do
		local nx0, nx1 = math.min(x0, p.x), math.max(x1, p.x)
		local ny0, ny1 = math.min(y0, p.y), math.max(y1, p.y)
		-- (a capital or a named mark may make the board come closer, up to KEY_BOOST_MAX; the others
		-- only use what is already there)
		local f, b = fit(nx0, nx1, ny0, ny1, if p.rank == 1 then StoryStage.KEY_BOOST_MAX else boost)
		if f ~= nil then
			x0, x1, y0, y1 = nx0, nx1, ny0, ny1
			best, boost = f, b
		end
	end
	if best ~= nil then
		return best
	end
	-- (no points, or none fits: the focus as it is, its own boost kept)
	local pw, ph = size_of(a, bw, bh, rw, rh, zoom, own_boost)
	local px = place_axis(1, 0, l + rw * 0.5 - fx * pw, pw, bw, l, l + rw, 0, 0)
	local py = place_axis(1, 0, t + rh * 0.5 - fy * ph, ph, bh, t, t + rh, 0, 0)
	return result(zoom, px, py, pw, ph, own_boost)
end

--- Map point (x, y in 0..1 of the picture) -> board px under `view`.
function StoryStage.to_board(view: any, x: number, y: number): (number, number)
	return view.x + x * view.w, view.y + y * view.h
end

--- Board px -> map point (the inverse of to_board).
function StoryStage.from_board(view: any, bx: number, by: number): (number, number)
	return (bx - view.x) / math.max(1e-6, view.w), (by - view.y) / math.max(1e-6, view.h)
end

--- A pan from focus `a` to `b`, `k` in 0..1 (the zoom changes evenly in log space: no lurch).
function StoryStage.lerp_focus(a: any, b: any, k: number): any
	local t = math.clamp(k, 0, 1)
	local za, zb = math.max(0.01, a.zoom), math.max(0.01, b.zoom)
	local ba, bb = a.boost or 1.0, b.boost or 1.0
	return {
		x = a.x + (b.x - a.x) * t,
		y = a.y + (b.y - a.y) * t,
		zoom = math.exp(math.log(za) + (math.log(zb) - math.log(za)) * t),
		boost = ba + (bb - ba) * t,
	}
end

-- ---------------------------------------------------------------------------------------------
-- Scenes, endings
-- ---------------------------------------------------------------------------------------------

local function roman(n: number): string
	local R = { "I", "II", "III", "IV", "V", "VI", "VII", "VIII", "IX", "X" }
	return R[n] or tostring(n)
end

--- What a scene is, for its header and its board:
---   { kind = "intro" | "outro" | "fail" | "story" | "prologue" | "epilogue" | "ending" | "other",
---     level (Data/Campaign level or nil), ending (an ENDINGS id or nil), map (the board's first map),
---     kicker ("Act II  |  Mission 5"), title ("The Inner Sea"), place ("Mediterranean, July 2099") }
function StoryStage.scene_info(Data: any, scene: any): any
	local id = if type(scene) == "table" and type(scene.id) == "string" then scene.id else ""
	local info = {
		kind = "other",
		level = nil,
		ending = nil,
		map = StoryStage.DEFAULT_MAP,
		kicker = "",
		title = "",
		place = if type(scene) == "table" and type(scene.place) == "string" then scene.place else "",
	}
	local D = if type(Data) == "table" then Data else {}
	local title = if type(D.TITLE) == "string" then D.TITLE else ""
	local lid, part = string.match(id, "^(.-)%.(%a+)$")
	local level = if lid ~= nil and type(D.get) == "function" then D.get(lid) else nil
	if type(level) == "table" then
		info.level = level
		info.kind = if part == "intro" or part == "outro" or part == "fail" or part == "story" then part else "other"
		info.map = if type(level.map_id) == "string" then level.map_id
			elseif type(level.map) == "string" then (string.match(level.map, "^(.-)@%d+$") or level.map)
			else StoryStage.DEFAULT_MAP
		info.title = if type(level.title) == "string" then level.title else title
		if info.place == "" and type(level.place_line) == "string" then
			info.place = level.place_line
		end
		local n = tonumber(level.number) or 0
		if info.kind == "outro" then
			info.kicker = string.format("Mission %d  |  Won", n)
		elseif info.kind == "fail" then
			info.kicker = string.format("Mission %d  |  Lost", n)
		else
			local act = if type(D.act_of) == "function" then D.act_of(level.id) else nil
			info.kicker = if type(act) == "table"
				then string.format("Act %s  |  Mission %d", roman(tonumber(act.number) or 0), n)
				else string.format("Mission %d", n)
		end
		return info
	end
	if id == "prologue" then
		info.kind = "prologue"
		info.kicker = "Prologue"
		info.title = title
		return info
	end
	if id == "epilogue" then
		info.kind = "epilogue"
		info.kicker = "Epilogue"
		info.title = title
		return info
	end
	for _, e in StoryStage.endings(D) do
		if e.scene == id then
			info.kind = "ending"
			info.ending = e.id
			info.kicker = if e.id == "good" then "The good ending" elseif e.id == "bad" then "The bad ending" else "An ending"
			info.title = e.title
			return info
		end
	end
	info.title = title
	return info
end

--- Data/Campaign.ENDINGS as a list: good first, bad second, any other after them by id. An entry
--- without a scene id is left out. -> { { id, scene, title, line } }
function StoryStage.endings(Data: any): { any }
	local out = {}
	local all = if type(Data) == "table" and type(Data.ENDINGS) == "table" then Data.ENDINGS else nil
	if all == nil then
		return out
	end
	local ids = {}
	for id, e in all do
		if type(id) == "string" and type(e) == "table" and type(e.scene) == "string" and e.scene ~= "" then
			table.insert(ids, id)
		end
	end
	local RANK = { good = 1, bad = 2 }
	table.sort(ids, function(a, b)
		local ra, rb = RANK[a] or 9, RANK[b] or 9
		if ra ~= rb then
			return ra < rb
		end
		return a < b
	end)
	for _, id in ids do
		local e = all[id]
		table.insert(out, {
			id = id,
			scene = e.scene,
			title = if type(e.title) == "string" and e.title ~= "" then e.title else (if id == "good" then "The good ending" elseif id == "bad" then "The bad ending" else id),
			line = if type(e.line) == "string" then e.line else "",
		})
	end
	return out
end

--- The scene ending `id` plays (Campaign.SCENES[ENDINGS[id].scene]), or nil.
function StoryStage.ending_scene(Data: any, id: any): any
	if type(Data) ~= "table" or type(id) ~= "string" or type(Data.ENDINGS) ~= "table" then
		return nil
	end
	local e = Data.ENDINGS[id]
	if type(e) ~= "table" or type(e.scene) ~= "string" then
		return nil
	end
	local scene = nil
	if type(Data.scene) == "function" then
		local ok, s = pcall(Data.scene, e.scene)
		scene = if ok then s else nil
	end
	if scene == nil and type(Data.SCENES) == "table" then
		scene = Data.SCENES[e.scene]
	end
	return if type(scene) == "table" and type(scene.steps) == "table" then scene else nil
end

--- The `story_endings` setting made safe: { [id] = true } for every id kept as true.
function StoryStage.seen(v: any): { [string]: boolean }
	local out = {}
	if type(v) ~= "table" then
		return out
	end
	local n = 0
	for k, on in v do
		if type(k) == "string" and on == true and string.match(k, "^[%w_]+$") ~= nil and #k <= 32 then
			out[k] = true
			n += 1
			if n >= 16 then
				break
			end
		end
	end
	return out
end

--- The setting with ending `id` seen: a NEW table (the settings save takes a shallow copy, so the one
--- it holds is never changed in place). An id that is not a plain name changes nothing.
function StoryStage.with_ending(v: any, id: any): { [string]: boolean }
	local out = StoryStage.seen(v)
	if type(id) == "string" and string.match(id, "^[%w_]+$") ~= nil and #id <= 32 then
		out[id] = true
	end
	return out
end

--- How many of Data's endings `v` has seen, and how many there are.
function StoryStage.count_seen(Data: any, v: any): (number, number)
	local seen = StoryStage.seen(v)
	local list = StoryStage.endings(Data)
	local n = 0
	for _, e in list do
		if seen[e.id] then
			n += 1
		end
	end
	return n, #list
end

return StoryStage
