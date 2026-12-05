--!nocheck
-- This fork: the story Campaign (Data/Campaign): the ten missions' data, the story (the cast, the
-- acts, every scene's steps and sizes, the radio's voices, who a player has met), the story stage
-- (every step's `stage` on the map board, the dossiers, the villains, the epilogue's choice and the two
-- endings), the cast's looks (Data/CastLooks), what is unlocked, the stars of a result, a client's
-- claim made safe, the Stars a mission pays; and the Session's side of a mission (rival commanders in
-- a solo match, the result reported at the goal).
-- Run: .bin/lune run tests/campaign.luau
require("./prelude")
require("./fixtures/fixture_maps") -- the test-only maps (Pangaea, Onion)
local Campaign = require("../src/shared/Data/Campaign")
local CastLooks = require("../src/shared/Data/CastLooks")
local MapList = require("../src/shared/Data/MapList")
local Tutorial = require("../src/shared/Data/Tutorial")
local WorldMap = require("../src/shared/Core/WorldMap")
local Rules = require("../src/shared/Core/Rules")
local Session = require("../src/client/Session")

local fails = 0
local function expect(c: any, w: string)
	if c then
		print("  ok   " .. w)
	else
		fails += 1
		print("FAIL " .. w)
	end
end

-- ---------------------------------------------------------------------------------------------
-- the data
-- ---------------------------------------------------------------------------------------------
print("data")
local L = Campaign.LEVELS
expect(Campaign.YEAR == 2099 and type(Campaign.TITLE) == "string" and #Campaign.TITLE > 0, "a year and a title")
expect(#L == 10, "ten missions")
expect(Campaign.MAX_STARS == 30, "thirty stars in all")
expect(type(Campaign.INTRO) == "table" and #Campaign.INTRO >= 3, "the story has a few pages")
for i, p in Campaign.INTRO do
	expect(
		type(p.title) == "string" and #p.title > 0 and #p.title <= 16 and type(p.text) == "string" and #p.text <= 130,
		("intro page %d: a big word and a short text"):format(i)
	)
end

-- the sizes the screens are built for (characters)
local SAY_MAX = 110 -- a spoken step of a scene
local NARRATE_MAX = 110 -- a narrated step
local CARD_TITLE_MAX = 16 -- a title card's big word
local CARD_TEXT_MAX = 40 -- and its line
local BEAT_MAX = 80 -- a radio line in the match
local SHORT_MAX = 10 -- a character's name on the map, the leaderboard and the goal pill
local PLAYER_MAX = 60 -- a line of the player's
local PLAYER_LINES_MAX = 6 -- and how many the whole story may have
local WANTS_MAX = 70 -- a character's `wants` (the dossier)
local WHY_MAX = 110 -- a character's `why`, and a mission's `why` (the briefing board)
local LABEL_MAX = 24 -- a stage mark's label
local PROMPT_MAX = 60 -- the epilogue choice's question
local OPTION_MAX = 28 -- and each answer

local BEAT = {}
for _, b in Campaign.BEATS do
	BEAT[b] = true
end
local MOOD = {}
for _, m in { "calm", "happy", "angry", "shock", "smug", "sad" } do
	MOOD[m] = true
end
local maps_seen, ids_seen = {}, {}
local all_text = { Campaign.TITLE, Campaign.SUBTITLE, Campaign.MENTOR, Campaign.RIVAL, Campaign.RIVAL_NAME }
for _, p in Campaign.INTRO do
	table.insert(all_text, p.title)
	table.insert(all_text, p.text)
end
local prev_difficulty, prev_goal = 0, 0
for i, level in L do
	local id = level.id
	local ok = id == string.format("m%02d", i) and not ids_seen[id] and level.number == i
	ids_seen[id] = true
	ok = ok and Campaign.get(id) == level and Campaign.index(id) == i
	expect(ok, id .. ": its id, in order, once")
	local row = MapList.get(level.map)
	local base, scale = WorldMap.split_id(level.map)
	expect(
		row ~= nil and row.id == level.map_id and base == level.map_id and not maps_seen[level.map_id],
		id .. ": a map of the map list, used by no other mission (" .. tostring(level.map) .. ")"
	)
	maps_seen[level.map_id] = true
	expect(type(scale) == "number" and scale > 0.2 and scale <= 1.0, id .. ": a map size the game can build")
	expect(
		level.difficulty == math.floor(level.difficulty) and level.difficulty >= prev_difficulty and level.difficulty <= 2,
		id .. ": difficulty 0..2, never easier than the mission before"
	)
	prev_difficulty = level.difficulty
	expect(
		type(level.goal) == "number" and level.goal > 0 and level.goal <= Rules.WIN_SHARE and level.goal >= prev_goal,
		id .. ": a goal the match can reach, never smaller than the one before"
	)
	prev_goal = level.goal
	expect(
		type(level.title) == "string" and #level.title > 0 and #level.title <= 20,
		id .. ": a short title (" .. tostring(level.title) .. ")"
	)
	expect(
		type(level.place_line) == "string" and string.find(level.place_line, tostring(Campaign.YEAR), 1, true) ~= nil,
		id .. ": a place and a date of the story's year"
	)
	expect(type(level.goal_line) == "string" and #level.goal_line <= 48, id .. ": a goal line a phone shows whole")
	expect(
		type(level.why) == "string" and #level.why >= 20 and #level.why <= 110,
		id .. ": a motive line: why this map matters (" .. #tostring(level.why) .. " characters)"
	)
	table.insert(all_text, level.why or "")
	expect(
		string.find(level.goal_line, string.format("%d%%", math.floor(level.goal * 100 + 0.5)), 1, true) ~= nil,
		id .. ": the goal line names the goal"
	)
	-- the briefing
	local lines = level.briefing and level.briefing.lines
	local b_ok = type(lines) == "table" and #lines >= 2 and #lines <= 4
	if b_ok then
		for _, line in lines do
			b_ok = b_ok and type(line) == "string" and #line > 0 and #line <= 100
			table.insert(all_text, line)
		end
	end
	expect(b_ok, id .. ": a briefing of two to four short lines")
	-- the times
	local par = level.par_minutes
	expect(
		type(par) == "table" and type(par.two) == "number" and type(par.three) == "number" and par.three >= 3 and par.two > par.three,
		id .. ": two stars' time is longer than three stars'"
	)
	-- the radio (any of the cast may speak, a line may carry a mood)
	local beats_ok = type(level.beats) == "table"
	if beats_ok then
		for key, line in level.beats do
			beats_ok = beats_ok
				and BEAT[key] == true
				and type(line) == "table"
				and type(Campaign.CAST) == "table"
				and Campaign.CAST[line.who] ~= nil
				and type(line.text) == "string"
				and #line.text > 0
				and #line.text <= BEAT_MAX
				and (line.mood == nil or MOOD[line.mood] == true)
			table.insert(all_text, line.text)
		end
		for _, key in { "spawn", "victory", "defeat" } do
			beats_ok = beats_ok and level.beats[key] ~= nil
		end
	end
	expect(beats_ok, id .. ": radio lines for known beats only, each short, with a start, a win and a loss")
	-- the match's settings
	local opts = level.opts
	local o_ok = type(opts) == "table" and type(opts.tribes) == "number" and opts.tribes >= 0 and opts.tribes <= 700
	if o_ok and opts.nation_limit ~= nil then
		o_ok = type(opts.nation_limit) == "number" and opts.nation_limit >= 2 and opts.nation_limit <= row.nations
	end
	-- (rival 1 is the mission's boss under his short name: the race is judged against him)
	local boss = type(Campaign.CAST) == "table" and Campaign.CAST[level.boss] or nil
	local boss_first = true
	if o_ok and opts.rivals ~= nil then
		o_ok = type(opts.rivals) == "table" and #opts.rivals >= 1 and #opts.rivals <= 4
		local names = {}
		for k, r in opts.rivals or {} do
			o_ok = o_ok and type(r.name) == "string" and #r.name >= 3 and #r.name <= 12 and type(r.smart) == "boolean"
			o_ok = o_ok and not names[r.name]
			names[r.name] = true
			if k == 1 then
				boss_first = boss ~= nil and r.name == boss.short
			end
		end
	end
	expect(o_ok, id .. ": settings start_solo can take")
	expect(boss_first, id .. ": its boss is the first rival, under his short name")
	expect(not level.race or (opts.rivals ~= nil and #opts.rivals >= 1), id .. ": a race has its boss in it")
	expect((level.tutorial == true) == (i == 1), id .. ": only the first mission is the tutorial")
	table.insert(all_text, level.title)
	table.insert(all_text, level.place_line)
	table.insert(all_text, level.goal_line)
end
expect(L[#L].map_id == "world" and L[#L].map_id == MapList.DEFAULT, "the last mission is on the World map")
expect(L[1].opts.countdown_ticks == Tutorial.COUNTDOWN_TICKS, "the first mission starts as fast as the tutorial")

-- ---------------------------------------------------------------------------------------------
-- the story: the cast, the acts, the scenes, the radio's voices, who a player has met
-- ---------------------------------------------------------------------------------------------
print("story")
local CAST = Campaign.CAST
local PLAYER = Campaign.PLAYER

--- a text a screen can show: one line of plain ASCII with no stray spaces
local function clean(t: any): boolean
	return type(t) == "string"
		and #t > 0
		and string.find(t, "[^ -~]") == nil
		and string.find(t, "  ", 1, true) == nil
		and string.sub(t, 1, 1) ~= " "
		and string.sub(t, -1) ~= " "
end
local function count(t: any): number
	local n = 0
	for _ in t do
		n += 1
	end
	return n
end
local function same_set(a: any, b: any): boolean
	for k in a do
		if b[k] ~= true then
			return false
		end
	end
	for k in b do
		if a[k] ~= true then
			return false
		end
	end
	return true
end
local function keys(t: any): string
	local out = {}
	for k in t do
		table.insert(out, tostring(k))
	end
	table.sort(out)
	return table.concat(out, " ")
end

-- the cast
expect(PLAYER == "player" and CAST[PLAYER] == nil and Campaign.cast(PLAYER) == nil, "the player is a `who`, not one of the cast")
expect(type(Campaign.MOODS) == "table" and #Campaign.MOODS == 6, "six moods")
for _, m in Campaign.MOODS or {} do
	expect(MOOD[m] == true, "mood " .. tostring(m) .. " is one of the six")
end
local SIDE = { ally = true, enemy = true, neutral = true }
local WANT_SIDE = {
	atlas = "ally",
	pixel = "ally",
	boulder = "ally",
	vex = "enemy",
	rust = "enemy",
	tide = "enemy",
	frost = "enemy",
	static = "neutral",
	-- the second cast (2026-12-03)
	plume = "ally",
	gull = "ally",
	granny = "ally",
	rook = "neutral",
	flint = "enemy",
	smudge = "enemy",
}
--- the second cast: each has a real part, so at least this many lines across the scenes
local NEW_CAST = { "plume", "gull", "granny", "rook", "flint", "smudge" }
local NEW_LINES_MIN = 4
local shorts = {}
for id, c in CAST do
	local ok = c.id == id
		and Campaign.cast(id) == c
		and clean(c.name)
		and #c.name <= 20
		and clean(c.short)
		and #c.short >= 3
		and #c.short <= SHORT_MAX
		and clean(c.role)
		and #c.role <= 28
		and SIDE[c.side] == true
		and c.side == WANT_SIDE[id]
		and type(c.color) == "number"
		and c.color == math.floor(c.color)
		and c.color >= 0
		and c.color <= 0xFFFFFF
		and clean(c.bio)
		and #c.bio <= 120
		and clean(c.quote)
		and #c.quote <= 80
		and (c.first_level == nil or Campaign.get(c.first_level) ~= nil)
	expect(ok, ("cast %s: a name, a short name of at most %d, a role, a side, a colour, a bio, a quote"):format(id, SHORT_MAX))
	-- (the dossier: what they want and why; every character has both, an enemy above all)
	expect(
		clean(c.wants) and #c.wants <= WANTS_MAX and clean(c.why) and #c.why <= WHY_MAX,
		("cast %s: wants (%d of %d) and why (%d of %d)"):format(id, #tostring(c.wants), WANTS_MAX, #tostring(c.why), WHY_MAX)
	)
	expect(shorts[c.short] == nil, "cast " .. id .. ": a short name nobody else has (" .. tostring(c.short) .. ")")
	shorts[c.short] = id
	for _, t in { c.name, c.short, c.role, c.bio, c.quote, c.wants or "", c.why or "" } do
		table.insert(all_text, t)
	end
end
expect(count(CAST) == count(WANT_SIDE), "a cast of fourteen (" .. count(CAST) .. ")")

-- the villains: the Iron Compass, its leader first, every enemy in it
local VILLAIN = {}
local villains_ok = type(Campaign.VILLAINS) == "table" and Campaign.VILLAINS[1] == "vex"
for _, id in Campaign.VILLAINS or {} do
	local c = CAST[id]
	villains_ok = villains_ok and c ~= nil and (c.side == "enemy" or c.side == "neutral") and not VILLAIN[id]
	VILLAIN[id] = true
end
for id, c in CAST do
	if c.side == "enemy" then
		villains_ok = villains_ok and VILLAIN[id] == true
	end
end
expect(villains_ok, "VILLAINS: Vex first, then the Iron Compass, every enemy once, nobody from our side")

-- the looks: one avatar for every character, and no look for nobody
local LOOKS = CastLooks.LOOKS
local looks_ok = type(LOOKS) == "table"
local MOOD_KEYS = { calm = true, happy = true, angry = true, shock = true, smug = true, sad = true }
local function ids_ok(s: any): boolean
	return type(s) == "string" and (s == "" or string.find(s, "^%d+[%d,]*$") ~= nil)
end
for id, look in LOOKS do
	local ok = CAST[id] ~= nil
	ok = ok and type(look.skin) == "table" and #look.skin == 3
	for _, v in look.skin or {} do
		ok = ok and type(v) == "number" and v >= 0 and v <= 255
	end
	ok = ok and ids_ok(look.hat) and ids_ok(look.hair) and ids_ok(look.face_acc) and ids_ok(look.back)
	ok = ok and type(look.shirt) == "number" and look.shirt > 0 and type(look.pants) == "number" and look.pants > 0
	ok = ok and type(look.face) == "number" and look.face > 0 and type(look.moods) == "table" and type(look.moods.calm) == "number"
	for k, v in look.moods or {} do
		ok = ok and MOOD_KEYS[k] == true and type(v) == "number" and v > 0
	end
	expect(ok, "look " .. tostring(id) .. ": a character's, with skin, catalogue ids, a face and its moods")
end
for id in CAST do
	looks_ok = looks_ok and LOOKS[id] ~= nil
end
local in_build = {}
for _, id in CastLooks.ORDER do
	looks_ok = looks_ok and LOOKS[id] ~= nil and not in_build[id]
	in_build[id] = true
end
expect(looks_ok and count(in_build) == count(LOOKS), "CastLooks: a look for every character, built once each (ORDER)")
expect(CastLooks.face("pixel", "happy") ~= nil and CastLooks.face("nobody") == nil, "CastLooks.face: a face for the cast, nil for nobody")
expect(Campaign.cast("nobody") == nil and Campaign.cast(nil) == nil and Campaign.cast({}) == nil, "cast: nil for who is not in it")
expect(
	Campaign.MENTOR == CAST.atlas.name and Campaign.RIVAL == CAST.vex.name and Campaign.RIVAL_NAME == CAST.vex.short,
	"the mentor is Atlas, the rival Vex, and the rival's map name his short name"
)
local officer = {}
for _, name in Campaign.OFFICERS do
	expect(clean(name) and #name >= 3 and #name <= 12 and shorts[name] == nil and not officer[name], "officer " .. name .. ": a name of his own")
	officer[name] = true
end

-- a scene: its steps, each one thing only, every text within its size
local scenes_seen = {}
local player_lines = 0
local first_seen = {} -- cast id -> 0 the prologue, n the first mission in whose scenes they speak
local function who_in(scene: any, into: any)
	for _, step in scene.steps do
		if type(step) == "table" and step.who ~= nil and step.who ~= PLAYER then
			into[step.who] = true
		end
	end
end
-- the stage: what the map board shows (Data/Campaign's header)
local KIND, FX = {}, {}
for _, k in Campaign.STAGE_KINDS or {} do
	KIND[k] = true
end
for _, f in Campaign.STAGE_FX or {} do
	FX[f] = true
end
local STAGE_FIELDS = { map = true, focus = true, clear = true, marks = true, arrows = true, zones = true, fx = true }
local STEP_FIELDS = { who = true, text = true, mood = true, narrate = true, card = true, choice = true, stage = true, dossier = true }
local stage_count = { steps = 0, staged = 0, marks = 0, arrows = 0, zones = 0, fx = 0, dossiers = 0 }
local function unit(v: any): boolean
	return type(v) == "number" and v == v and v >= 0 and v <= 1
end
local function who_ok(w: any): boolean
	return w == nil or w == PLAYER or (type(w) == "string" and CAST[w] ~= nil)
end
--- What is wrong with `stage` (nil: nothing) on a board showing map `board`; and the board's map after it.
local function check_stage(stage: any, board: string): (string?, string)
	if type(stage) ~= "table" then
		return "a stage that is no table", board
	end
	for k in stage do
		if not STAGE_FIELDS[k] then
			return "a stage field nobody draws: " .. tostring(k), board
		end
	end
	if stage.map ~= nil then
		if type(stage.map) ~= "string" or MapList.get(stage.map) == nil or string.find(stage.map, "@", 1, true) then
			return "a board map that is no bare map id: " .. tostring(stage.map), board
		end
		if stage.map ~= board and stage.clear ~= true then
			return "a new map without `clear` (the marks of " .. board .. " would stay)", board
		end
		board = stage.map
	end
	if stage.clear ~= nil and type(stage.clear) ~= "boolean" then
		return "a clear that is no boolean", board
	end
	local f = stage.focus
	if f ~= nil then
		if type(f) ~= "table" or not unit(f.x) or not unit(f.y) or type(f.zoom) ~= "number" or f.zoom < 1 or f.zoom > 3 then
			return "a focus off the map, or a zoom out of 1..3", board
		end
		local half = 0.5 / f.zoom - 1e-9
		if f.x < half or f.x > 1 - half or f.y < half or f.y > 1 - half then
			return ("a view that hangs off the map (%.2f, %.2f at %.1f)"):format(f.x, f.y, f.zoom), board
		end
	end
	for _, m in stage.marks or {} do
		if type(m) ~= "table" or not unit(m.x) or not unit(m.y) or KIND[m.kind] ~= true or not who_ok(m.who) then
			return "a mark off the map, of an unknown kind, or of nobody known (" .. tostring(m and m.kind) .. ")", board
		end
		if m.label ~= nil and not (clean(m.label) and #m.label <= LABEL_MAX) then
			return "a mark's label that is no short line: " .. tostring(m.label), board
		end
		table.insert(all_text, m.label or "")
		stage_count.marks += 1
	end
	for _, a in stage.arrows or {} do
		if type(a) ~= "table" or type(a.from) ~= "table" or type(a.to) ~= "table" or not who_ok(a.who) then
			return "an arrow without both ends, or of nobody known", board
		end
		if not (unit(a.from.x) and unit(a.from.y) and unit(a.to.x) and unit(a.to.y)) then
			return "an arrow off the map", board
		end
		if a.from.x == a.to.x and a.from.y == a.to.y then
			return "an arrow of no length", board
		end
		stage_count.arrows += 1
	end
	for _, z in stage.zones or {} do
		if type(z) ~= "table" or not unit(z.x) or not unit(z.y) or type(z.r) ~= "number" or z.r < 0.02 or z.r > 0.5 or not who_ok(z.who) then
			return "a zone off the map, of a size out of 0.02..0.5, or of nobody known", board
		end
		stage_count.zones += 1
	end
	if stage.fx ~= nil then
		if FX[stage.fx] ~= true then
			return "an fx nobody plays: " .. tostring(stage.fx), board
		end
		stage_count.fx += 1
	end
	return nil, board
end

--- `need`: "all" (every step has a stage), "first" (the first step does), nil (any may);
--- `choice_last`: the scene's last step is the choice (the epilogue), and no other step is one.
local function check_scene(scene: any, id: string, lo: number, hi: number, need: string?, choice_last: boolean?): { string }
	local why = {}
	if type(scene) ~= "table" or type(scene.steps) ~= "table" then
		return { "no scene" }
	end
	local level = Campaign.get(string.match(id, "^(m%d+)%.") or "")
	local board = if level ~= nil then level.map_id else MapList.DEFAULT
	if scene.id ~= id then
		table.insert(why, "its id is " .. tostring(scene.id))
	end
	if Campaign.SCENES[id] ~= scene or Campaign.scene(id) ~= scene then
		table.insert(why, "not the scene SCENES and scene() have under that id")
	end
	if scenes_seen[scene] then
		table.insert(why, "the same table as another scene")
	end
	scenes_seen[scene] = true
	if scene.place ~= nil and not (clean(scene.place) and #scene.place <= 48) then
		table.insert(why, "a place that is no short line")
	end
	if #scene.steps < lo or #scene.steps > hi then
		table.insert(why, ("%d steps, not %d to %d"):format(#scene.steps, lo, hi))
	end
	for k, step in scene.steps do
		local at = "step " .. k
		if type(step) ~= "table" then
			table.insert(why, at .. " is no step")
			continue
		end
		local kinds = (if step.who ~= nil then 1 else 0)
			+ (if step.narrate ~= nil then 1 else 0)
			+ (if step.card ~= nil then 1 else 0)
			+ (if step.choice ~= nil then 1 else 0)
		for key in step do
			if not STEP_FIELDS[key] then
				table.insert(why, at .. ": a field nobody reads: " .. tostring(key))
			end
		end
		-- the stage and the dossier
		stage_count.steps += 1
		if step.stage ~= nil then
			stage_count.staged += 1
			local bad
			bad, board = check_stage(step.stage, board)
			if bad ~= nil then
				table.insert(why, at .. ": " .. bad)
			end
		elseif need == "all" or (need == "first" and k == 1) then
			table.insert(why, at .. " has no stage (the map board shows nothing new)")
		end
		if step.dossier ~= nil then
			stage_count.dossiers += 1
			if type(step.dossier) ~= "string" or CAST[step.dossier] == nil then
				table.insert(why, at .. ": a dossier of nobody: " .. tostring(step.dossier))
			end
		end
		if step.choice ~= nil and not (choice_last and k == #scene.steps) then
			table.insert(why, at .. ": a choice, and it is not the epilogue's last step")
		end
		if kinds ~= 1 then
			table.insert(why, at .. " is not one of: a line, a narration, a card, a choice")
		elseif step.choice ~= nil then
			local c = step.choice
			local endings = {}
			local ok = type(c) == "table" and clean(c.prompt) and #c.prompt <= PROMPT_MAX and type(c.options) == "table" and #c.options == 2
			for _, o in (if type(c) == "table" and type(c.options) == "table" then c.options else {}) do
				ok = ok and type(o) == "table" and clean(o.text) and #o.text <= OPTION_MAX and type(o.ending) == "string"
				ok = ok and Campaign.ENDINGS ~= nil and Campaign.ENDINGS[o.ending] ~= nil and not endings[o.ending]
				endings[o.ending] = true
				table.insert(all_text, if type(o) == "table" then o.text else "")
			end
			ok = ok and endings.good == true and endings.bad == true
			if not ok then
				table.insert(why, at .. ": a choice needs a short question and two short answers, one good and one bad")
			end
			table.insert(all_text, if type(c) == "table" then c.prompt else "")
		elseif step.who ~= nil then
			local c = CAST[step.who]
			if step.who ~= PLAYER and c == nil then
				table.insert(why, at .. ": nobody is called " .. tostring(step.who))
			end
			if not clean(step.text) or #step.text > SAY_MAX then
				table.insert(why, ("%s: a line of %d characters (most: %d), or not plain"):format(at, #tostring(step.text), SAY_MAX))
			end
			if step.mood ~= nil and MOOD[step.mood] ~= true then
				table.insert(why, at .. ": no mood is called " .. tostring(step.mood))
			end
			if c ~= nil and c.side == "enemy" and step.mood == nil then
				table.insert(why, at .. ": an enemy's line without a mood")
			end
			if step.who == PLAYER then
				player_lines += 1
				if #tostring(step.text) > PLAYER_MAX then
					table.insert(why, at .. ": the player says too much")
				end
			end
			table.insert(all_text, step.text)
		elseif step.narrate ~= nil then
			if not clean(step.narrate) or #step.narrate > NARRATE_MAX then
				table.insert(why, ("%s: a narration of %d characters (most: %d), or not plain"):format(at, #tostring(step.narrate), NARRATE_MAX))
			end
			if step.text ~= nil or step.mood ~= nil then
				table.insert(why, at .. ": a narration has no text or mood of its own")
			end
			table.insert(all_text, step.narrate)
		else
			local card = step.card
			if type(card) ~= "table" or not clean(card.title) or #card.title > CARD_TITLE_MAX then
				table.insert(why, at .. ": a card needs a short title")
			elseif card.text ~= nil and not (clean(card.text) and #card.text <= CARD_TEXT_MAX) then
				table.insert(why, at .. ": a card's text is one short line")
			end
			if type(card) == "table" then
				table.insert(all_text, card.title)
				table.insert(all_text, card.text or "")
			end
		end
	end
	return why
end
local function expect_scene(scene: any, id: string, lo: number, hi: number, what: string, need: string?, choice_last: boolean?)
	local why = check_scene(scene, id, lo, hi, need, choice_last)
	expect(#why == 0, ("%s: %s%s"):format(id, what, if #why > 0 then " (" .. table.concat(why, "; ") .. ")" else ""))
end

-- the prologue and the epilogue
local pro, epi = Campaign.PROLOGUE, Campaign.EPILOGUE
expect_scene(pro, "prologue", 8, 12, "the story before mission 1, in 8 to 12 steps, each on the board", "all")
expect_scene(epi, "epilogue", 10, 14, "the story after mission 10, in 10 to 14 steps, each on the board, the choice last", "all", true)
expect(clean(pro.place) and clean(epi.place), "both say where and when")
local pro_cast, pro_kinds = {}, {}
who_in(pro, pro_cast)
for _, step in pro.steps do
	pro_kinds[if step.who ~= nil then "say" elseif step.narrate ~= nil then "narrate" else "card"] = true
end
expect(
	same_set(pro_cast, { atlas = true, plume = true, vex = true }),
	"prologue: Atlas, the Council's Plume and Vex (the rival from the start) speak (" .. keys(pro_cast) .. ")"
)
expect(pro_kinds.say and pro_kinds.narrate and pro_kinds.card, "prologue: narration, cards and lines")
local last = epi.steps[#epi.steps]
expect(type(last) == "table" and last.choice ~= nil, "epilogue: the last step is the choice between the endings")
for id in pro_cast do
	first_seen[id] = 0
end

-- the two endings
local ENDINGS = Campaign.ENDINGS
local endings_ok = type(ENDINGS) == "table" and count(ENDINGS) == 2
for key, e in ENDINGS or {} do
	endings_ok = endings_ok
		and (key == "good" or key == "bad")
		and e.id == key
		and Campaign.ending(key) == e
		and e.scene == "ending_" .. key
		and clean(e.title)
		and #e.title <= 28
		and clean(e.line)
		and #e.line <= 80
	table.insert(all_text, e.title or "")
	table.insert(all_text, e.line or "")
end
expect(endings_ok and Campaign.ending("ugly") == nil and Campaign.ending(nil) == nil, "ENDINGS: good and bad, each a scene, a title and a line")
local good, bad = Campaign.SCENES.ending_good, Campaign.SCENES.ending_bad
expect_scene(good, "ending_good", 8, 14, "the good ending, in 8 to 14 steps, each on the board", "all")
expect_scene(bad, "ending_bad", 8, 14, "the bad ending, in 8 to 14 steps, each on the board", "all")
local function plays(scene: any, fx: string): boolean
	for _, step in (if type(scene) == "table" then scene.steps else {}) do
		if type(step.stage) == "table" and step.stage.fx == fx then
			return true
		end
	end
	return false
end
expect(plays(good, "redraw") and plays(bad, "whiteout"), "the good ending brings the colour back, the bad one wipes the world white")
local leaves, hint = 0, false
for _, step in (if type(bad) == "table" then bad.steps else {}) do
	local c = CAST[step.who]
	if c ~= nil and c.side == "ally" and step.mood == "sad" then
		leaves += 1
	end
end
local last_bad = if type(bad) == "table" then bad.steps[#bad.steps] else nil
hint = type(last_bad) == "table" and type(last_bad.text) == "string" and string.find(string.lower(last_bad.text), "again", 1, true) ~= nil
expect(leaves >= 2 and hint, "the bad ending: friends walk away, and the last word hints at the other ending")
expect(type(good) == "table" and good.place ~= nil and type(bad) == "table" and bad.place ~= nil, "both endings say where and when")

-- the acts: every mission once, in order; an act's first mission opens with its card
local ROMAN = { "I", "II", "III", "IV", "V" }
local act_ids, act_at = {}, 0
local act_card = {} -- level id -> the act whose card its intro opens with
expect(type(Campaign.ACTS) == "table" and #Campaign.ACTS >= 2 and #Campaign.ACTS <= #ROMAN, "a few acts")
for n, act in Campaign.ACTS do
	local ok = type(act.id) == "string"
		and not act_ids[act.id]
		and act.number == n
		and clean(act.title)
		and #act.title <= 20
		and clean(act.line)
		and #act.line <= 60
		and type(act.levels) == "table"
		and #act.levels >= 1
	act_ids[act.id] = true
	for _, level_id in act.levels or {} do
		act_at += 1
		local level = L[act_at]
		ok = ok and level ~= nil and level.id == level_id and level.act == act.id and Campaign.act_of(level_id) == act
	end
	expect(ok, ("act %d: an id, a title, a line, and the next missions in order"):format(n))
	act_card[act.levels[1]] = act
	table.insert(all_text, act.title)
	table.insert(all_text, act.line)
end
expect(act_at == #L, "the acts cover every mission once")
expect(Campaign.act_of("m99") == nil and Campaign.act_of(nil) == nil and Campaign.act_of(3) == nil, "act_of: nil for what is no mission")

-- every mission: its act, its boss, its three scenes, its radio's voices
local RIVALS_WERE = { -- (balance is not the story's to change: how many rivals, and which are smart)
	m01 = "",
	m02 = "0",
	m03 = "0",
	m04 = "00",
	m05 = "00",
	m06 = "000",
	m07 = "0000",
	m08 = "0000",
	m09 = "100",
	m10 = "1000",
}
local OLD_BEATS = { "spawn", "trained", "first_land", "first_conquest", "quarter", "half", "close", "behind", "vex_close", "vex_out", "victory", "defeat", "sting" }
local beat_once = {}
local beats_ok = true
for _, b in Campaign.BEATS do
	beats_ok = beats_ok and not beat_once[b]
	beat_once[b] = true
end
for _, b in OLD_BEATS do
	beats_ok = beats_ok and BEAT[b] == true
end
expect(beats_ok and BEAT.boss_taunt and BEAT.tip, "BEATS: every old beat, the boss's taunt and the tip, each once")

local met_want = {}
who_in(pro, met_want)
local progress = {}
local met_before = 0
for i, level in L do
	local id = level.id
	local boss = CAST[level.boss]
	expect(Campaign.act_of(id) ~= nil and level.act == Campaign.act_of(id).id, id .. ": its act")
	expect(boss ~= nil and (boss.side == "enemy" or boss.side == "neutral"), id .. ": a boss from the other side (" .. tostring(level.boss) .. ")")
	local sc = level.scenes or {}
	expect_scene(sc.intro, id .. ".intro", 6, 10, "the scene before the match, in 6 to 10 steps, each on the board", "all")
	expect_scene(sc.outro, id .. ".outro", 4, 8, "the scene after a win, in 4 to 8 steps, each on the board", "all")
	expect_scene(sc.fail, id .. ".fail", 2, 3, "the scene after a loss, in 2 or 3 steps, the first on the board", "first")
	if sc.intro == nil or sc.outro == nil or sc.fail == nil then
		continue
	end
	expect(sc.intro.place == level.place_line, id .. ": the intro opens on the mission's place and date")
	-- an act's card opens its first mission, and no other
	local first = sc.intro.steps[1]
	local act = act_card[id]
	if act ~= nil then
		expect(
			type(first) == "table" and first.card ~= nil and first.card.title == "ACT " .. ROMAN[act.number] and first.card.text == act.title,
			id .. ": opens with its act's card"
		)
	else
		local none = true
		for _, step in sc.intro.steps do
			none = none and not (step.card ~= nil and string.find(tostring(step.card.title), "^ACT") ~= nil)
		end
		expect(none, id .. ": no act card in the middle of an act")
	end
	-- who is in it
	local here = {}
	for _, scene in { sc.intro, sc.outro, sc.fail } do
		who_in(scene, here)
		who_in(scene, met_want)
	end
	for who in here do
		if first_seen[who] == nil then
			first_seen[who] = i
		end
	end
	expect(here[level.boss] == true, id .. ": its boss speaks in its scenes")
	local gloats = 0
	for _, step in sc.fail.steps do
		local c = CAST[step.who]
		if c ~= nil and c.side == "enemy" then
			gloats += 1
		end
	end
	expect(gloats <= 1, id .. ": the enemy gloats once at most after a loss")
	-- the radio: a line for every beat the mission has, the right voices
	local want = { "spawn", "half", "close", "first_conquest", "victory", "defeat", "sting" }
	if i == 1 then
		table.insert(want, "trained")
	else
		for _, key in { "first_land", "quarter", "behind", "vex_out" } do
			table.insert(want, key)
		end
	end
	if level.race then
		table.insert(want, "vex_close")
	end
	local has_rivals = level.opts.rivals ~= nil
	if has_rivals then
		table.insert(want, "boss_taunt")
	end
	if i >= 2 and i <= 6 then
		table.insert(want, "tip")
	end
	local missing = {}
	for _, key in want do
		if level.beats[key] == nil then
			table.insert(missing, key)
		end
	end
	expect(#missing == 0, id .. ": a radio line for every beat it has (missing: " .. table.concat(missing, " ") .. ")")
	local voices_ok = true
	for key, line in level.beats do
		local c = CAST[line.who]
		-- (somebody the player has met by this mission; an enemy never speaks without a mood)
		voices_ok = voices_ok and c ~= nil and first_seen[line.who] ~= nil and clean(line.text)
		voices_ok = voices_ok and not (c ~= nil and c.side == "enemy" and line.mood == nil)
		if key == "boss_taunt" or key == "sting" then
			voices_ok = voices_ok and line.who == level.boss
		elseif key == "tip" or key == "spawn" or key == "victory" or key == "defeat" then
			voices_ok = voices_ok and c ~= nil and c.side == "ally"
		end
	end
	expect(voices_ok, id .. ": the radio's voices: people met by now, the boss taunts and stings, an ally tips")
	expect(has_rivals or level.beats.boss_taunt == nil, id .. ": nobody taunts where there is no rival")
	-- the rivals: as many and as smart as before, the boss first, then his people
	local flags, crew_ok = "", true
	for k, r in level.opts.rivals or {} do
		flags ..= if r.smart then "1" else "0"
		if k > 1 then
			local who = shorts[r.name]
			crew_ok = crew_ok and (officer[r.name] == true or (who ~= nil and who ~= level.boss and CAST[who].side ~= "ally"))
		end
	end
	expect(flags == RIVALS_WERE[id], id .. ": as many rivals as before, the same ones smart (" .. flags .. ")")
	expect(crew_ok, id .. ": the other rivals are officers or enemy captains")
	-- who the player has met once this mission is open (the ones before it each have a star)
	local met = Campaign.met(progress)
	expect(same_set(met, met_want), ("%s: met = the prologue's cast and every open mission's (%s)"):format(id, keys(met)))
	expect(met[PLAYER] == nil and count(met) >= met_before, id .. ": nobody is forgotten, the player is not counted")
	met_before = count(met)
	progress[id] = 1
end
expect(
	count(scenes_seen) == 4 + 3 * #L and count(Campaign.SCENES) == 4 + 3 * #L,
	"SCENES: the prologue, the epilogue, the two endings and three a mission"
)
for id, scene in Campaign.SCENES do
	expect(scene.id == id and scenes_seen[scene] == true, "scene " .. tostring(id) .. ": under its own id, and one of the story's")
end
expect(
	Campaign.scene("m01.intro") == L[1].scenes.intro and Campaign.scene("prologue") == pro and Campaign.scene("epilogue") == epi,
	"scene: by id"
)
expect(
	Campaign.scene("m99.intro") == nil and Campaign.scene("m01") == nil and Campaign.scene(nil) == nil and Campaign.scene(7) == nil,
	"scene: nil for what is no scene"
)
expect(player_lines >= 1 and player_lines <= PLAYER_LINES_MAX, ("the player says a few lines only (%d)"):format(player_lines))

-- met: the start, junk, a fresh table every call, everyone by the end
local met0 = Campaign.met({})
local start_want = {}
for _, scene in { pro, L[1].scenes.intro, L[1].scenes.outro, L[1].scenes.fail } do
	who_in(scene, start_want)
end
expect(same_set(met0, start_want), "met: at first the prologue's cast and mission 1's (" .. keys(met0) .. ")")
expect(same_set(Campaign.met(nil), met0) and same_set(Campaign.met("junk"), met0) and same_set(Campaign.met({ m01 = "3" }), met0), "met: junk progress is no progress")
met0.vex_twin = true
expect(Campaign.met({}).vex_twin == nil, "met: a new table every call")
local everyone = {}
for id in CAST do
	everyone[id] = true
end
expect(same_set(Campaign.met(progress), everyone), "met: the whole cast once every mission is open")
expect(count(Campaign.met({})) < count(everyone), "met: it grows as missions unlock")
local far = Campaign.met({ m07 = 1 })
expect(far.frost == true and far.tide == nil, "met: an open mission's cast only (mission 8 without 5 and 6)")

-- first_level and CAST_ORDER follow the scenes
for id, c in CAST do
	local n = first_seen[id]
	expect(n ~= nil, "cast " .. id .. ": speaks somewhere in the story")
	local want = if n == nil or n == 0 then nil else L[n].id
	expect(c.first_level == want, ("cast %s: first_level is where they first speak (%s)"):format(id, tostring(want)))
end
-- (the order the player meets them, never grouped by side: the owner, 2026-12-04, "let the player figure
-- that out for themself")
local order_ok = type(Campaign.CAST_ORDER) == "table" and #Campaign.CAST_ORDER == count(CAST)
local in_order, prev_seen = {}, -1
for _, id in Campaign.CAST_ORDER or {} do
	local c = CAST[id]
	order_ok = order_ok and c ~= nil and not in_order[id]
	in_order[id] = true
	if c ~= nil then
		local seen = first_seen[id] or 99
		order_ok = order_ok and seen >= prev_seen
		prev_seen = seen
	end
end
expect(order_ok, "CAST_ORDER: everyone once, in the order the player meets them (no sides)")

-- the villains in order of appearance (after their leader), and each one's file card on their first line
local v_prev, v_order_ok = -1, true
for k, id in Campaign.VILLAINS or {} do
	local n = first_seen[id] or 99
	if k > 1 then
		v_order_ok = v_order_ok and n >= v_prev
		v_prev = n
	end
end
expect(v_order_ok, "VILLAINS: after Vex, in order of appearance")
local story_order = { pro }
for _, level in L do
	for _, part in { "intro", "outro", "fail" } do
		table.insert(story_order, level.scenes[part])
	end
end
local dossiers = {} -- cast id -> how many steps open their file
for _, scene in Campaign.SCENES do
	for _, step in scene.steps do
		if step.dossier ~= nil then
			dossiers[step.dossier] = (dossiers[step.dossier] or 0) + 1
		end
	end
end
-- (everyone gets the same file card when first met: a card only for the Iron Compass would sort people
-- into sides on its own)
for id in CAST do
	local first_step = nil
	for _, scene in story_order do
		for _, step in scene.steps do
			if first_step == nil and step.who == id then
				first_step = step
			end
		end
	end
	expect(
		first_step ~= nil and first_step.dossier == id and dossiers[id] == 1,
		"cast " .. id .. ": their file card opens once, on the first line they say"
	)
end

-- the second cast: a real part each (a handful of lines)
local lines_of = {}
for _, scene in Campaign.SCENES do
	for _, step in scene.steps do
		if step.who ~= nil then
			lines_of[step.who] = (lines_of[step.who] or 0) + 1
		end
	end
end
for _, id in NEW_CAST do
	expect(CAST[id] ~= nil and (lines_of[id] or 0) >= NEW_LINES_MIN, ("cast %s: at least %d lines in the scenes (%d)"):format(id, NEW_LINES_MIN, lines_of[id] or 0))
end

-- ---------------------------------------------------------------------------------------------
-- the mid-match events: the story while the player plays (Data/Campaign's header)
-- ---------------------------------------------------------------------------------------------
print("events")
local EVENT_SAY_MAX = 80 -- a radio line
local EVENT_STEP_MAX = 100 -- a step of an event's short scene (a compact card over the live map)
local WHEN_KEYS = { "at", "land", "boss_land", "after" }
local EVENT_FIELDS = {
	id = true,
	at = true,
	land = true,
	boss_land = true,
	after = true,
	delay = true,
	say = true,
	scene = true,
	ping = true,
	nuke = true,
	attack = true,
	gift = true,
	fx = true,
}
local function set_of(list: any): any
	local out = {}
	for _, v in (if type(list) == "table" then list else {}) do
		out[v] = true
	end
	return out
end
local PING, EFX = set_of(Campaign.EVENT_PINGS), set_of(Campaign.EVENT_FX)
local NUKE_KIND, NUKE_TARGET = set_of(Campaign.NUKE_KINDS), set_of(Campaign.NUKE_TARGETS)
expect(
	count(PING) == 4 and count(EFX) == 3 and NUKE_KIND.atom and NUKE_KIND.hydrogen and count(NUKE_TARGET) == 1 and NUKE_TARGET.player_border,
	"EVENT_PINGS, EVENT_FX, NUKE_KINDS, NUKE_TARGETS (a nuke never aims at a capital)"
)
--- somebody who changes sides helps from the mission after they have (Rook quits in m04's outro,
--- Static in m09's)
local HELPS_FROM = { rook = 5, static = 10 }
local ev_stats = { events = 0, says = 0, scenes = 0, pings = 0, fx = 0, nukes = 0, attacks = 0, gifts = 0 }
local hydrogen_in = nil
local known = {} -- who the player has met by a mission's match: the prologue, every scene before, its intro
who_in(pro, known)
local act_actions = {} -- act id -> { actions, missions }
local function event_line_ok(line: any, max: number): boolean
	if type(line) ~= "table" or CAST[line.who] == nil or not known[line.who] then
		return false
	end
	for key in line do
		if key ~= "who" and key ~= "text" and key ~= "mood" then
			return false
		end
	end
	table.insert(all_text, line.text)
	return clean(line.text) and #line.text <= max and (line.mood == nil or MOOD[line.mood] == true)
end
for i, level in L do
	local id = level.id
	who_in(level.scenes.intro, known)
	local evs = level.events
	local n = if type(evs) == "table" then #evs else 0
	expect(n >= 4 and n <= 7, ("%s: 4 to 7 mid-match events (%d)"):format(id, n))
	local has_rivals = level.opts.rivals ~= nil
	local ids, actions = {}, 0
	for k, ev in (if type(evs) == "table" then evs else {}) do
		local problems = {}
		local function bad(p: string)
			table.insert(problems, p)
		end
		if type(ev) ~= "table" then
			expect(false, ("%s event %d: a table"):format(id, k))
			continue
		end
		ev_stats.events += 1
		for key in ev do
			if not EVENT_FIELDS[key] then
				bad("unknown field " .. tostring(key))
			end
		end
		if ev.id ~= nil and (type(ev.id) ~= "string" or string.find(ev.id, "^[%w_]+$") == nil or ids[ev.id]) then
			bad("id")
		end
		-- WHEN: exactly one
		local whens = 0
		for _, w in WHEN_KEYS do
			if ev[w] ~= nil then
				whens += 1
			end
		end
		if whens ~= 1 then
			bad("WHEN x" .. whens)
		end
		if ev.at ~= nil and not (type(ev.at) == "number" and ev.at >= 15 and ev.at <= level.par_minutes.two * 60) then
			bad("at")
		end
		if ev.land ~= nil and not (type(ev.land) == "number" and ev.land > 0 and ev.land < level.goal) then
			bad("land (below the goal)")
		end
		if ev.boss_land ~= nil and not (has_rivals and type(ev.boss_land) == "number" and ev.boss_land > 0 and ev.boss_land < level.goal) then
			bad("boss_land (a boss, below the goal)")
		end
		if ev.after ~= nil then
			if not (type(ev.after) == "string" and ids[ev.after] == true) then
				bad("after (an earlier event's id)")
			end
			if not (type(ev.delay) == "number" and ev.delay >= 0 and ev.delay <= 300) then
				bad("delay")
			end
		elseif ev.delay ~= nil then
			bad("delay without after")
		end
		-- WHAT: at least one
		local whats, acts = 0, 0
		if ev.say ~= nil then
			whats += 1
			ev_stats.says += 1
			if not event_line_ok(ev.say, EVENT_SAY_MAX) then
				bad("say")
			end
		end
		if ev.scene ~= nil then
			whats += 1
			ev_stats.scenes += 1
			local steps = ev.scene
			if type(steps) ~= "table" or #steps < 2 or #steps > 4 then
				bad("scene of 2 to 4 steps")
			end
			for _, step in (if type(steps) == "table" then steps else {}) do
				if type(step) == "table" and step.narrate ~= nil then
					table.insert(all_text, step.narrate)
					if not (clean(step.narrate) and #step.narrate <= EVENT_STEP_MAX and count(step) == 1) then
						bad("scene narration")
					end
				elseif not event_line_ok(step, EVENT_STEP_MAX) then
					bad("scene line")
				end
			end
		end
		if ev.ping ~= nil then
			whats += 1
			ev_stats.pings += 1
			if not PING[ev.ping] then
				bad("ping")
			end
		end
		if ev.fx ~= nil then
			whats += 1
			ev_stats.fx += 1
			if not EFX[ev.fx] then
				bad("fx")
			end
		end
		if ev.nuke ~= nil then
			acts += 1
			ev_stats.nukes += 1
			local nk = ev.nuke
			if not (has_rivals and type(nk) == "table" and NUKE_KIND[nk.kind] and NUKE_TARGET[nk.target] and count(nk) == 2) then
				bad("nuke (the boss's, a kind, the player's border)")
			elseif nk.kind == "hydrogen" then
				hydrogen_in = hydrogen_in or level.act
			end
		end
		if ev.attack ~= nil then
			acts += 1
			ev_stats.attacks += 1
			local a = ev.attack
			if not (has_rivals and type(a) == "table" and type(a.share) == "number" and a.share >= 0.1 and a.share <= 0.5 and count(a) == 1) then
				bad("attack (the boss's, a share of 0.1 to 0.5)")
			end
		end
		if ev.gift ~= nil then
			acts += 1
			ev_stats.gifts += 1
			local g = ev.gift
			local giver = type(g) == "table" and CAST[g.from] or nil
			local helps = giver ~= nil
				and known[g.from] == true
				and (giver.side == "ally" or (HELPS_FROM[g.from] ~= nil and i >= HELPS_FROM[g.from]))
			local gold = if type(g) == "table" then g.gold or 0 else 0
			local troops = if type(g) == "table" then g.troops or 0 else 0
			local sizes = type(gold) == "number"
				and type(troops) == "number"
				and gold >= 0
				and gold <= 1000000
				and troops >= 0
				and troops <= 200000
				and gold == math.floor(gold)
				and troops == math.floor(troops)
				and gold + troops > 0
			if not (helps and sizes) then
				bad("gift (from our side, met by now; gold up to 1M, troops up to 200K)")
			end
		end
		whats += acts
		actions += acts
		if whats == 0 then
			bad("nothing happens")
		end
		-- mission 1 is the tutorial: radio lines only, late enough to follow its steps
		if i == 1 then
			if ev.say == nil or whats ~= 1 then
				bad("mission 1: one radio line, nothing else")
			end
			if (ev.at ~= nil and ev.at < 240) or (ev.land ~= nil and ev.land < level.goal / 2) then
				bad("mission 1: after the tutorial (at >= 240 s, or half the goal)")
			end
		end
		if type(ev.id) == "string" then
			ids[ev.id] = true
		end
		expect(#problems == 0, ("%s event %d: one WHEN, a WHAT, voices met by now, sizes (%s)"):format(id, k, table.concat(problems, ", ")))
	end
	if i >= 3 then
		expect(actions >= 1, ("%s: a real action, a nuke, an attack or a gift (%d)"):format(id, actions))
	end
	local per = act_actions[level.act] or { 0, 0 }
	act_actions[level.act] = { per[1] + actions, per[2] + 1 }
	who_in(level.scenes.outro, known)
	who_in(level.scenes.fail, known)
end
local grows, prev_rate = true, -1
for _, act in Campaign.ACTS do
	local per = act_actions[act.id] or { 0, 1 }
	local rate = per[1] / per[2]
	grows = grows and rate >= prev_rate
	prev_rate = rate
end
expect(grows, "the events' actions grow act by act")
expect(hydrogen_in == "act3", "the biggest nuke, a Hydrogen, waits for Act III (" .. tostring(hydrogen_in) .. ")")
print(
	("  events: %d; %d radio lines, %d scenes, %d pings, %d fx, %d nukes, %d attacks, %d gifts"):format(
		ev_stats.events,
		ev_stats.says,
		ev_stats.scenes,
		ev_stats.pings,
		ev_stats.fx,
		ev_stats.nukes,
		ev_stats.attacks,
		ev_stats.gifts
	)
)

-- the stage, in numbers (every intro, outro, prologue, epilogue and ending step has one: checked above)
print(
	("  stage: %d of %d steps staged; %d marks, %d arrows, %d zones, %d fx, %d dossiers"):format(
		stage_count.staged,
		stage_count.steps,
		stage_count.marks,
		stage_count.arrows,
		stage_count.zones,
		stage_count.fx,
		stage_count.dossiers
	)
)
expect(stage_count.dossiers == count(CAST), "a file card for each character, once")

-- the tone: no other game's name, no word of a real fight
local brand = false
local BANNED = { "kill", "kills", "killed", "dead", "die", "dies", "died", "death", "blood", "war", "wars", "gun", "guns", "bomb", "bombs", "shoot", "shot" }
local harsh = {}
for _, t in all_text do
	local low = string.lower(tostring(t))
	if string.find(low, "roworld", 1, true) then
		brand = true
	end
	for _, word in BANNED do
		if string.find(low, "%f[%a]" .. word .. "%f[%A]") then
			table.insert(harsh, word)
		end
	end
end
expect(not brand, "no line names another game")
expect(#harsh == 0, "no line has a word of a real fight (" .. table.concat(harsh, " ") .. ")")
-- the tone since 2026-12-04 (the owner: "make it more serious and stop ... labelling them as 'bad guy'"):
-- nobody is called a bad guy or a villain, and the old gags are gone
local LABELS = { "bad guy", "bad guys", "good guy", "good guys", "villain", "villains", "vroom", "rubber stamp", "says hi", "biscuit" }
local labelled = {}
for _, t in all_text do
	local low = string.lower(tostring(t))
	for _, word in LABELS do
		if string.find(low, "%f[%a]" .. word .. "%f[%A]") then
			table.insert(labelled, word)
		end
	end
end
expect(#labelled == 0, "no line labels anybody's side or plays for a gag (" .. table.concat(labelled, " ") .. ")")
-- (a patch once left a raw newline inside a string: every text of the story is one plain line)
local unclean = {}
for _, t in all_text do
	if t ~= "" and not clean(t) then
		table.insert(unclean, string.sub(tostring(t), 1, 24))
	end
end
expect(#unclean == 0, "every text is one line of plain ASCII (" .. table.concat(unclean, " | ") .. ")")

-- ---------------------------------------------------------------------------------------------
-- the rules
-- ---------------------------------------------------------------------------------------------
print("rules")
expect(Campaign.get("m99") == nil and Campaign.get(nil) == nil and Campaign.get(7) == nil, "get: nil for what is no mission")
expect(Campaign.index("m03") == 3 and Campaign.index("x") == 0 and Campaign.index({}) == 0, "index: 0 for what is no mission")
expect(Campaign.next("m01") == "m02" and Campaign.next("m10") == nil and Campaign.next("x") == nil, "next")

expect(Campaign.unlocked({}, "m01") and Campaign.unlocked(nil, "m01"), "the first mission is always open")
expect(not Campaign.unlocked({}, "m02"), "the second is closed at first")
expect(Campaign.unlocked({ m01 = 1 }, "m02"), "one star opens the next")
expect(not Campaign.unlocked({ m01 = 0 }, "m02"), "no star does not")
expect(not Campaign.unlocked({ m01 = 3 }, "m03"), "and never the one after next")
expect(not Campaign.unlocked({ m02 = 3 }, "m02"), "a mission's own stars do not open it")
expect(Campaign.unlocked({ m01 = 3, m02 = 1, m03 = 2 }, "m04"), "a chain of wins")
expect(not Campaign.unlocked({ m01 = 3 }, "nope") and not Campaign.unlocked({ m01 = 3 }, nil), "an unknown mission is closed")
expect(not Campaign.unlocked({ m01 = "3" }, "m02") and not Campaign.unlocked({ m01 = 0 / 0 }, "m02"), "junk stars open nothing")
expect(not Campaign.unlocked("m01", "m02"), "junk progress opens nothing")

local m2 = Campaign.get("m02")
local par = m2.par_minutes
expect(Campaign.stars(m2, { won = false, minutes = 1 }) == 0, "stars: none for a loss")
expect(Campaign.stars(m2, { won = true, minutes = par.two + 5 }) == 1, "stars: one for a slow win")
expect(Campaign.stars(m2, { won = true, minutes = par.two }) == 2, "stars: two within the first time")
expect(Campaign.stars(m2, { won = true, minutes = par.three + 0.01 }) == 2, "stars: still two just over the second")
expect(Campaign.stars(m2, { won = true, minutes = par.three }) == 3, "stars: three within the second time")
expect(Campaign.stars(m2, { won = true }) == 1, "stars: a win without a time is one")
expect(Campaign.stars(m2, { won = true, minutes = 0 / 0 }) == 1, "stars: a win with a junk time is one")
expect(Campaign.stars(m2, { won = 1, minutes = 1 }) == 0, "stars: `won` must be true itself")
expect(Campaign.stars(nil, { won = true, minutes = 1 }) == 0 and Campaign.stars(m2, nil) == 0, "stars: junk is none")

-- a claim, made safe
local good = Campaign.sanitize({ level = "m02", won = true, stars = 3, minutes = par.three - 1 })
expect(
	good ~= nil and good.level == "m02" and good.won == true and good.stars == 3 and good.minutes == par.three - 1,
	"sanitize: an honest three-star win passes whole"
)
local slow = Campaign.sanitize({ level = "m02", won = true, stars = 3, minutes = par.two + 10 })
expect(slow ~= nil and slow.stars == 1, "sanitize: three stars claimed for a slow win are one")
local mid = Campaign.sanitize({ level = "m02", won = true, stars = 3, minutes = par.two })
expect(mid ~= nil and mid.stars == 2, "sanitize: three stars claimed within the first time only are two")
local lost = Campaign.sanitize({ level = "m02", won = false, stars = 3, minutes = 1 })
expect(lost ~= nil and lost.won == false and lost.stars == 0, "sanitize: a loss has no stars, whatever it claims")
local huge = Campaign.sanitize({ level = "m02", won = true, stars = 99, minutes = 1 })
expect(huge ~= nil and huge.stars == 3, "sanitize: never more than three")
local neg = Campaign.sanitize({ level = "m02", won = true, stars = -4, minutes = 1 })
expect(neg ~= nil and neg.stars == 0, "sanitize: never fewer than none")
local frac = Campaign.sanitize({ level = "m02", won = true, stars = 2.9, minutes = 1 })
expect(frac ~= nil and frac.stars == 2, "sanitize: whole stars")
local extra = Campaign.sanitize({ level = "m02", won = true, stars = 1, minutes = 1, admin = true, level2 = "m10" })
local keys = 0
for _ in extra or {} do
	keys += 1
end
expect(extra ~= nil and keys == 4 and extra.admin == nil, "sanitize: only the four fields come out")
for name, claim in
	{
		["not a table"] = "m02",
		["a number"] = 5,
		["an unknown mission"] = { level = "m77", won = true, stars = 1, minutes = 5 },
		["no mission"] = { won = true, stars = 1, minutes = 5 },
		["a mission that is a table"] = { level = { "m02" }, won = true, stars = 1, minutes = 5 },
		["won as a number"] = { level = "m02", won = 1, stars = 1, minutes = 5 },
		["won as a string"] = { level = "m02", won = "true", stars = 1, minutes = 5 },
		["stars as a string"] = { level = "m02", won = true, stars = "3", minutes = 5 },
		["minutes as a string"] = { level = "m02", won = true, stars = 3, minutes = "5" },
		["no minutes"] = { level = "m02", won = true, stars = 3 },
		["NaN minutes"] = { level = "m02", won = true, stars = 3, minutes = 0 / 0 },
		["NaN stars"] = { level = "m02", won = true, stars = 0 / 0, minutes = 5 },
		["infinite minutes"] = { level = "m02", won = true, stars = 3, minutes = math.huge },
		["infinite stars"] = { level = "m02", won = true, stars = math.huge, minutes = 5 },
		["negative minutes"] = { level = "m02", won = true, stars = 3, minutes = -1 },
		["a match of years"] = { level = "m02", won = true, stars = 1, minutes = 1e9 },
	}
do
	local ok, out = pcall(Campaign.sanitize, claim)
	expect(ok and out == nil, "sanitize: nil for " .. name)
end
expect(select("#", pcall(Campaign.sanitize)) == 2 and Campaign.sanitize(nil) == nil, "sanitize: nil for nothing")

-- the Stars a mission pays
local first = Campaign.FIRST_BASE + Campaign.FIRST_STEP * 2
expect(Campaign.reward("m02", 0, 1) == first, "reward: the first clear")
expect(Campaign.reward("m02", 0, 3) == first + 2 * Campaign.STAR, "reward: a first clear with three stars")
expect(Campaign.reward("m02", 1, 3) == 2 * Campaign.STAR, "reward: two more stars later")
expect(Campaign.reward("m02", 2, 3) == Campaign.STAR, "reward: the last star")
expect(
	Campaign.reward("m02", 0, 1) + Campaign.reward("m02", 1, 2) + Campaign.reward("m02", 2, 3) == Campaign.reward("m02", 0, 3),
	"reward: star by star pays the same as all at once"
)
expect(Campaign.reward("m02", 3, 3) == 0 and Campaign.reward("m02", 1, 1) == 0, "reward: nothing for the same result")
expect(Campaign.reward("m02", 3, 1) == 0 and Campaign.reward("m02", 2, 0) == 0, "reward: nothing for a worse one")
expect(Campaign.reward("m02", 0, 0) == 0, "reward: nothing for no star")
expect(Campaign.reward("m02", 3, 99) == 0 and Campaign.reward("m02", 0, 99) == first + 2 * Campaign.STAR, "reward: three stars at most")
expect(Campaign.reward("nope", 0, 3) == 0 and Campaign.reward(nil, 0, 3) == 0, "reward: nothing for an unknown mission")
expect(Campaign.reward("m02", "0", 3) == 0 and Campaign.reward("m02", 0, 0 / 0) == 0, "reward: nothing for junk")
expect(Campaign.reward("m10", 0, 1) > Campaign.reward("m01", 0, 1), "reward: a later mission pays more")
local all = 0
for _, level in L do
	all += Campaign.reward(level.id, 0, 3)
end
expect(all >= 8000 and all <= 20000, ("reward: the whole campaign pays about fifteen matches' Stars (%d)"):format(all))

expect(Campaign.total_stars({}) == 0 and Campaign.total_stars(nil) == 0, "total: none at first")
expect(Campaign.total_stars({ m01 = 3, m02 = 1, zz = 3, m03 = "2" }) == 4, "total: known missions' stars only")
local full = {}
for _, level in L do
	full[level.id] = 9
end
expect(Campaign.total_stars(full) == Campaign.MAX_STARS, "total: never past the most")

-- ---------------------------------------------------------------------------------------------
-- the Session's side: a mission's rivals, and the result reported at the goal
-- ---------------------------------------------------------------------------------------------
print("session")
local CORE = {}
for _, n in { "Defs", "Ev", "Rng", "Rules", "WorldMap", "SimNav", "GameState", "Sim" } do
	CORE[n] = require("../src/shared/Core/" .. n)
end
local Defs = CORE.Defs
local deferred = {}
local s = Session.new({
	now = os.clock,
	mobile = false,
	display_name = function()
		return "Tester"
	end,
	require_core = function(n)
		return CORE[n]
	end,
	defer = function(fn)
		table.insert(deferred, fn)
	end,
	warn = print,
	net = nil,
})
local function frame()
	s:process(1 / 60)
	local d = deferred
	deferred = {}
	for _, fn in d do
		fn()
	end
end
local function build()
	local n = 0
	while s:is_building() and n < 200000 do
		frame()
		n += 1
	end
end
local function free_tile(st)
	local map = st.map
	for k = 0, map.land_count - 1 do
		local t = map:land_tile(k)
		if map:is_contestable(t) and st:tile_owner(t) == 0 and not map:is_coastal(t) then
			return t
		end
	end
	return -1
end

s:start_solo(0, "onion", {
	tribes = 6,
	countdown_ticks = 10,
	nation_limit = 2,
	rivals = { { name = "Cmdr Vex", smart = false }, { name = "Lt Rook", smart = true }, { name = "" }, "junk" },
})
build()
local st = s.state
local me = st.local_owner
expect(s.mode == Session.MODE_SOLO and me > 0, "a mission's match is a solo match")
expect(#s.rivals == 2, "two rivals joined (junk rows are skipped)")
local vex, rook = s.rivals[1], s.rivals[2]
expect(vex ~= me and rook ~= me and vex ~= rook, "each its own owner")
expect(st:owner_name(vex) == "Cmdr Vex" and st:owner_name(rook) == "Lt Rook", "under their names, in the order asked")
local sim = s:local_sim()
expect(sim.o_bot[vex] == 1 and sim.o_bot[rook] == 1 and sim.o_bot[me] ~= 1, "rivals are bot players, the player is not")
expect(sim:is_novice_bot(vex) and not sim:is_novice_bot(rook), "Vex a beginner here, Rook not")
expect(sim.nation_count == 2, "the mission's number of countries")
expect(st.phase == Defs.PHASE_SPAWN, "the match waits for the player's capital")

-- the mission's result rides on the solo report, once, as a match played and not one walked away from
local calls, last_left = 0, nil
s.solo_extra = function(left)
	calls += 1
	last_left = left
	return { level = "m02", won = true, stars = 3, minutes = 4 }
end
expect(s:report_solo() == false and calls == 0, "nothing to report before the player has a capital")
s:send_intent({ type = "spawn", tile = free_tile(st) })
local n = 0
while st.phase ~= Defs.PHASE_PLAYING and n < 2000 do
	frame()
	n += 1
end
expect(st.phase == Defs.PHASE_PLAYING, "the match starts after the countdown")
expect(st:get_owner(me).tiles > 0, "the player has land")
expect(st:get_owner(vex).tiles > 0 and st:get_owner(rook).tiles > 0, "and so have Vex and Rook")
expect(s:report_solo() == true and calls == 1 and last_left == false, "the goal's report: sent once, not as leaving")
expect(s:report_solo() == true and calls == 1, "a second call sends nothing more")
for _ = 1, 120 do
	frame()
end
expect(st.phase == Defs.PHASE_PLAYING and st.tick > 0, "the match goes on after the report")

-- every other solo match is as before
s.solo_extra = nil
s:start_solo(1, "onion")
build()
expect(#s.rivals == 0, "a plain solo match has no rivals")
expect(calls == 1, "leaving the reported mission reported nothing again")
expect(s:local_sim().nation_limit == nil, "and all of its map's countries")

if fails > 0 then
	error(fails .. " failures")
end
print("campaign: all ok")
