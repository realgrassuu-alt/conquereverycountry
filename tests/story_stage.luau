--!nocheck
-- This fork: the story stage's rules (UI/StoryStage, what UI/StoryScene and UI/StoryBoard draw): a map
-- point on the board under pan and zoom (and back), the clamp at the map's edges, the free room the
-- dialogue / motive / file card leave, a scene's steps as the stage plays them (a stage on a step that
-- shows nothing is carried on), the board's state step by step (`clear`, a new map, the effects'
-- flags), the choice and the scene its ending plays, the `story_endings` setting's shape; and every
-- staged scene of Data/Campaign walked through it (nothing errors, every focus stays on the board).
-- Run: .bin/lune run tests/story_stage.luau
require("./prelude")
local StoryStage = require("../src/client/UI/StoryStage")
local Campaign = require("../src/shared/Data/Campaign")
local MapList = require("../src/shared/Data/MapList")
local Settings = require("../src/shared/Net/Settings")

local fails = 0
local function expect(c: any, w: string)
	if c then
		print("  ok   " .. w)
	else
		fails += 1
		print("FAIL " .. w)
	end
end
local function near(a: number, b: number, eps: number?): boolean
	return math.abs(a - b) <= (eps or 1e-6)
end

-- ---------------------------------------------------------------------------------------------
print("map point -> board")
-- ---------------------------------------------------------------------------------------------
do
	-- a 2:1 map on an 800 x 400 board at zoom 1: it covers the board, no empty edge
	local v = StoryStage.view(2.0, 800, 400, { x = 0.5, y = 0.5, zoom = 1 })
	expect(near(v.w, 800) and near(v.h, 400) and near(v.x, 0) and near(v.y, 0), "zoom 1: the map covers the board")
	local bx, by = StoryStage.to_board(v, 0.5, 0.5)
	expect(near(bx, 400) and near(by, 200), "the map's middle is the board's middle")
	bx, by = StoryStage.to_board(v, 0, 0)
	expect(near(bx, 0) and near(by, 0), "the map's corner is the picture's corner")
	local mx, my = StoryStage.from_board(v, 400, 200)
	expect(near(mx, 0.5) and near(my, 0.5), "from_board undoes to_board")
	-- the focus off centre at zoom 1 changes nothing (the whole map is the whole board)
	local v1 = StoryStage.view(2.0, 800, 400, { x = 0.1, y = 0.9, zoom = 1 })
	expect(near(v1.x, v.x) and near(v1.y, v.y), "zoom 1: the focus does not move the map")

	-- zoom 2 on the middle: the middle stays in the board's middle, the map twice the size that fits
	local v2 = StoryStage.view(2.0, 800, 400, { x = 0.5, y = 0.5, zoom = 2 })
	expect(near(v2.w, 1504) and near(v2.h, 752), "zoom 2: twice the fitting size (752)")
	bx, by = StoryStage.to_board(v2, 0.5, 0.5)
	expect(near(bx, 400) and near(by, 200), "zoom 2: the focus in the board's middle")
	-- zoom 2 near a corner: clamped, no empty board at the map's edge
	local v3 = StoryStage.view(2.0, 800, 400, { x = 0.05, y = 0.05, zoom = 2 })
	expect(near(v3.x, 0) and near(v3.y, 0), "a corner focus is clamped to the map's edge")
	bx, by = StoryStage.to_board(v3, 0.05, 0.05)
	expect(bx >= 0 and bx <= 400 and by >= 0 and by <= 200, "the clamped focus is still on the board")
	-- zoom 3 on the far corner: the map's corner sits in the board's corner
	local v4 = StoryStage.view(2.0, 800, 400, { x = 1, y = 1, zoom = 3 })
	bx, by = StoryStage.to_board(v4, 1, 1)
	expect(near(bx, 800) and near(by, 400), "zoom 3 on the far corner: the map's corner in the board's")
	-- zoom past the limits is held to 1..3
	local v5 = StoryStage.view(2.0, 800, 400, { x = 0.5, y = 0.5, zoom = 9 })
	expect(near(v5.w, 752 * 3), "zoom is never over 3")
	local v6 = StoryStage.view(2.0, 800, 400, { x = 0.5, y = 0.5, zoom = 0.2 })
	expect(near(v6.w, v.w), "zoom is never under 1")
	-- a bad aspect or a missing focus still gives a picture
	local v7 = StoryStage.view(0 / 0, 800, 400, nil)
	expect(v7.w > 0 and v7.h > 0, "a bad aspect and no focus: still a picture")

	-- the free room: what the dialogue, the motive and the file card cover is left out
	local room = { l = 100, t = 0, r = 0, b = 100 }
	local vr = StoryStage.view(2.0, 800, 400, { x = 0.5, y = 0.5, zoom = 1 }, room)
	expect(near(vr.w, 800) and near(vr.h, 400) and near(vr.x, 0) and near(vr.y, 0), "zoom 1 with a free room: still the whole board covered")
	local vr2 = StoryStage.view(2.0, 800, 400, { x = 0.5, y = 0.5, zoom = 2 }, room)
	expect(near(vr2.w, 564 * 2), "zoomed: twice the size that fits the free room (700 x 300)")
	bx, by = StoryStage.to_board(vr2, 0.5, 0.5)
	expect(near(bx, 450) and near(by, 150), "zoomed: the focus in the free room's middle")
	local vr3 = StoryStage.view(2.0, 800, 400, { x = 0, y = 0, zoom = 3 }, room)
	bx, by = StoryStage.to_board(vr3, 0, 0)
	expect(near(bx, 0) and near(by, 0), "zoomed on a corner: the map's corner at the board's (no empty edge)")
	-- a tall map (Europe-like) on a wide board: it covers the width, its middle in the middle
	local vt = StoryStage.view(1422 / 1254, 800, 400, { x = 0.5, y = 0.5, zoom = 1 })
	bx, by = StoryStage.to_board(vt, 0.5, 0.5)
	expect(near(vt.w, 800) and vt.h > 400 and near(bx, 400) and near(by, 200), "a tall map covers the width, centred")
	-- the phone (1006 x 463 under a header and a dialogue strip): a world map and a tall one cover it
	local phone_room = { l = 63, t = 48, r = 63, b = 115 }
	local covered = true
	for _, a in { 0.6, 1422 / 1254, 2.0, 3.5 } do
		for _, B in { { 800, 400, nil }, { 1006, 463, phone_room }, { 400, 800, nil }, { 1224, 727, { l = 0, t = 92, r = 404, b = 80 } } } do
			for z = 1, 3, 0.5 do
				for fx = 0, 1, 0.25 do
					for fy = 0, 1, 0.25 do
						local vv = StoryStage.view(a, B[1], B[2], { x = fx, y = fy, zoom = z }, B[3])
						if vv.x > 1e-6 or vv.y > 1e-6 or vv.x + vv.w < B[1] - 1e-6 or vv.y + vv.h < B[2] - 1e-6 then
							covered = false
						end
					end
				end
			end
		end
	end
	expect(covered, "every shape, board, room, zoom and focus: the map covers the whole board")

	-- framing: a step's marks are moved into the free room when they fit in it
	local pts = { { x = 0.15, y = 0.2 }, { x = 0.25, y = 0.3 } }
	local f = StoryStage.frame(2.0, 1006, 463, { x = 0.5, y = 0.5, zoom = 2 }, phone_room, pts, 30)
	local vf = StoryStage.view(2.0, 1006, 463, f, phone_room)
	local inside = true
	for _, p in pts do
		local x, y = StoryStage.to_board(vf, p.x, p.y)
		if x < phone_room.l + 29 or x > 1006 - phone_room.r - 29 or y < phone_room.t + 29 or y > 463 - phone_room.b - 29 then
			inside = false
		end
	end
	expect(inside, "framed: the marks lie in the free room, with room to spare")
	local function all_in(f2: any, list: { any }, room2: any, w: number, h: number, a: number, g: number, rank: number?): boolean
		local vv = StoryStage.view(a, w, h, f2, room2)
		for _, p in list do
			if rank == nil or p.rank == rank then
				local x, y = StoryStage.to_board(vv, p.x, p.y)
				if x < room2.l + g - 1e-6 or x > w - room2.r - g + 1e-6 or y < room2.t + g - 1e-6 or y > h - room2.b - g + 1e-6 then
					return false
				end
			end
		end
		return true
	end
	-- too far apart for the written zoom: zoomed out just enough for all of them
	local spread = { { x = 0.2, y = 0.3 }, { x = 0.6, y = 0.6 } }
	local fz = StoryStage.frame(2.0, 1006, 463, { x = 0.4, y = 0.45, zoom = 3 }, phone_room, spread, 24)
	local fz2 = StoryStage.frame(2.0, 1006, 463, { x = 0.4, y = 0.45, zoom = fz.zoom * 1.06 }, phone_room, spread, 24)
	expect(fz.zoom < 3 and fz.zoom > 1 and all_in(fz, spread, phone_room, 1006, 463, 2.0, 24), ("zoomed out to fit them all (3 -> %.2f)"):format(fz.zoom))
	expect(not all_in({ x = fz2.x, y = fz2.y, zoom = fz.zoom * 1.06 }, spread, phone_room, 1006, 463, 2.0, 24), "and no further out than that")
	-- close together: never closer than the written zoom
	local fn = StoryStage.frame(2.0, 1006, 463, { x = 0.5, y = 0.5, zoom = 1.5 }, phone_room, { { x = 0.5, y = 0.5 }, { x = 0.52, y = 0.5 } }, 24)
	expect(near(fn.zoom, 1.5), "marks close together: the written zoom, no closer")
	-- they cannot all fit even with the picture as small as it covers: the capital / named ones first
	local mixed = { { x = 0.3, y = 0.2, rank = 1 }, { x = 0.05, y = 0.95, rank = 2 }, { x = 0.95, y = 0.9, rank = 2 } }
	local fm = StoryStage.frame(2.0, 1006, 463, { x = 0.5, y = 0.5, zoom = 2 }, phone_room, mixed, 24)
	local vm = StoryStage.view(2.0, 1006, 463, fm, phone_room)
	expect(
		not all_in(fm, mixed, phone_room, 1006, 463, 2.0, 24) and all_in(fm, mixed, phone_room, 1006, 463, 2.0, 24, 1) and vm.x <= 1e-6 and vm.x + vm.w >= 1006 - 1e-6,
		"too spread out for the free room: the capital stays in it, the board stays covered"
	)
	-- a tall map on a phone with the file card in: the picture is as wide as the board, so it cannot
	-- slide; two named marks behind the card: the board comes a little closer (boost), never past the most
	local tall = 1165 / 1420
	local card_room = { l = 63, t = 48, r = 511, b = 107 }
	local named = { { x = 0.40, y = 0.10, rank = 1 }, { x = 0.55, y = 0.11, rank = 1 }, { x = 0.84, y = 0.30, rank = 2 } }
	local fb = StoryStage.frame(tall, 1006, 463, { x = 0.4, y = 0.23, zoom = 2.2 }, card_room, named, 24)
	local vb = StoryStage.view(tall, 1006, 463, fb, card_room)
	expect(
		fb.boost > 1 and fb.boost <= StoryStage.KEY_BOOST_MAX + 1e-9 and all_in(fb, named, card_room, 1006, 463, tall, 24, 1) and vb.x <= 1e-6 and vb.x + vb.w >= 1006 - 1e-6,
		("named marks behind the card: closer by %.2f, both in the free room, the board covered"):format(fb.boost)
	)
	local fb1 = StoryStage.frame(tall, 1006, 463, { x = 0.4, y = 0.23, zoom = 2.2 }, card_room, { { x = 0.84, y = 0.30, rank = 2 } }, 24)
	expect(near(fb1.boost, 1), "a plain mark never brings the board closer")
	local fl = StoryStage.lerp_focus({ x = 0, y = 0, zoom = 1 }, fb, 0.5)
	expect(near(fl.boost, 1 + (fb.boost - 1) * 0.5), "a pan eases the boost too")
	-- the pad may differ by side (a mark's name hangs under it)
	local fp = StoryStage.frame(2.0, 1006, 463, { x = 0.5, y = 0.5, zoom = 2 }, phone_room, pts, { l = 24, t = 24, r = 24, b = 46 })
	local vp_ = StoryStage.view(2.0, 1006, 463, fp, phone_room)
	local low = 0
	for _, p in pts do
		local _, y = StoryStage.to_board(vp_, p.x, p.y)
		low = math.max(low, y)
	end
	expect(all_in(fp, pts, phone_room, 1006, 463, 2.0, 24) and low <= 463 - phone_room.b - 46 + 1e-6, "a bigger pad below: room left for the names")
	local fc = StoryStage.frame(2.0, 800, 400, { x = 0, y = 0, zoom = 2 }, nil, nil)
	local vc, vc2 = StoryStage.view(2.0, 800, 400, fc), StoryStage.view(2.0, 800, 400, { x = 0, y = 0, zoom = 2 })
	expect(fc.x > 0 and fc.y > 0 and near(vc.x, vc2.x) and near(vc.y, vc2.y), "framed with no marks: the focus the board really shows")

	-- a pan: the ends are the ends, the zoom moves evenly in log space
	local a, b = { x = 0.2, y = 0.3, zoom = 1 }, { x = 0.6, y = 0.7, zoom = 3 }
	local f0, f1, fm = StoryStage.lerp_focus(a, b, 0), StoryStage.lerp_focus(a, b, 1), StoryStage.lerp_focus(a, b, 0.5)
	expect(near(f0.x, 0.2) and near(f0.zoom, 1) and near(f1.x, 0.6) and near(f1.zoom, 3), "a pan starts and ends where asked")
	expect(near(fm.x, 0.4) and near(fm.y, 0.5) and near(fm.zoom, math.sqrt(3), 1e-9), "half way: the middle point, the zoom's geometric mean")
end

-- ---------------------------------------------------------------------------------------------
print("reading the data")
-- ---------------------------------------------------------------------------------------------
do
	expect(StoryStage.mark({ x = 0.5, y = 0.5, kind = "capital", who = "player", label = "Your capital" }) ~= nil, "a good mark is kept")
	expect(StoryStage.mark({ x = 0.5, y = 0.5, kind = "castle" }) == nil, "an unknown kind is left out")
	expect(StoryStage.mark({ x = "a", y = 0.5, kind = "base" }) == nil, "a mark without a place is left out")
	local m = StoryStage.mark({ x = 1.5, y = -1, kind = "star", label = string.rep("x", 40) })
	expect(m ~= nil and m.x == 1 and m.y == 0 and #m.label == StoryStage.LABEL_MAX, "a mark off the map is held on it, a long label cut")
	expect(StoryStage.arrow({ from = { x = 0.1, y = 0.1 }, to = { x = 0.1, y = 0.1 } }) == nil, "an arrow with no length is left out")
	expect(StoryStage.arrow({ from = { x = 0.1, y = 0.1 }, to = { x = 0.3, y = 0.2 }, who = "rust" }).who == "rust", "an arrow keeps its owner")
	local z = StoryStage.zone({ x = 0.5, y = 0.5, r = 2 })
	expect(z ~= nil and z.r == StoryStage.R_MAX, "a zone's radius is held to its limits")
	expect(StoryStage.zone({ x = 0.5, y = 0.5 }) == nil, "a zone without a radius is left out")

	-- a step that shows nothing gives its stage to the next one that does
	local s1, s2 = { focus = { x = 0.2, y = 0.2, zoom = 2 } }, { marks = { { x = 0.2, y = 0.2, kind = "base" } } }
	local steps = StoryStage.steps({
		id = "t",
		steps = {
			{ stage = s1 }, -- (nothing to show)
			{ who = "atlas", text = "Hello.", stage = s2, dossier = "vex" },
			{ narrate = "", stage = { fx = "scan" } }, -- (an empty line: nothing to show)
			{ card = { title = "ACT I" } },
			{ choice = { options = { { text = "Smash it", ending = "good" }, { text = "No ending" }, { ending = "bad" } } } },
			{ choice = { prompt = "Pick", options = {} } }, -- (no option: nothing to show)
			"junk",
		},
	})
	expect(#steps == 3, "three steps to show (" .. #steps .. ")")
	expect(steps[1].kind == "say" and #steps[1].stages == 2 and steps[1].stages[1] == s1 and steps[1].stages[2] == s2, "a skipped step's stage is carried on, in order")
	expect(steps[1].dossier == "vex", "the dossier is kept")
	expect(steps[2].kind == "card" and #steps[2].stages == 1 and steps[2].stages[1].fx == "scan", "an empty line's stage goes to the card")
	expect(steps[3].kind == "choice" and #steps[3].options == 1 and steps[3].options[1].ending == "good", "a choice keeps the options that have a text and an ending")
	expect(steps[3].text == "What do you do?", "a choice without a prompt asks the plain question")
end

-- ---------------------------------------------------------------------------------------------
print("the board, step by step")
-- ---------------------------------------------------------------------------------------------
do
	local function mk(x: number): any
		return { x = x, y = 0.5, kind = "base" }
	end
	local steps = {
		{ stages = { { focus = { x = 0.3, y = 0.4, zoom = 2 }, marks = { mk(0.1) } } } },
		{ stages = { { marks = { mk(0.2) }, arrows = { { from = { x = 0.1, y = 0.5 }, to = { x = 0.2, y = 0.5 } } } } } },
		{ stages = { { focus = { zoom = 3 } } } },
		{ stages = { { clear = true, marks = { mk(0.3) }, zones = { { x = 0.3, y = 0.5, r = 0.1 } } } } },
		{ stages = { { fx = "whiteout" } } },
		{ stages = { { fx = "redraw" } } },
		{ stages = { { fx = "eraser_charge" } } },
		{ stages = { { fx = "eraser_fire" } } },
		{ stages = { { map = "europe@80", marks = { mk(0.4) } } } },
		{ stage = { fx = "nonsense", marks = { mk(0.5) } } }, -- (a raw step: its `stage` is read too)
	}
	local s, fx = StoryStage.state_at(steps, 0, "world")
	expect(s.map == "world" and #s.marks == 0 and s.focus.zoom == 1 and fx == nil, "step 0: the whole map, nothing drawn")
	s, fx = StoryStage.state_at(steps, 1, "world")
	expect(#s.marks == 1 and near(s.focus.x, 0.3) and s.focus.zoom == 2, "step 1: one mark, the focus")
	s = StoryStage.state_at(steps, 2, "world")
	expect(#s.marks == 2 and #s.arrows == 1, "step 2: marks add up, an arrow")
	s = StoryStage.state_at(steps, 3, "world")
	expect(near(s.focus.x, 0.3) and near(s.focus.y, 0.4) and s.focus.zoom == 3 and #s.marks == 2, "step 3: a focus without x, y keeps them")
	s = StoryStage.state_at(steps, 4, "world")
	expect(#s.marks == 1 and s.marks[1].x == 0.3 and #s.arrows == 0 and #s.zones == 1, "step 4: clear drops the old, adds the new")
	s, fx = StoryStage.state_at(steps, 5, "world")
	expect(s.white == true and fx == "whiteout", "step 5: the whiteout wipes the map")
	s, fx = StoryStage.state_at(steps, 6, "world")
	expect(s.white == false and fx == "redraw", "step 6: redraw brings the colour back")
	s, fx = StoryStage.state_at(steps, 7, "world")
	expect(s.charging == true and fx == "eraser_charge", "step 7: the Eraser charges")
	s, fx = StoryStage.state_at(steps, 8, "world")
	expect(s.charging == false and s.white == true and fx == "eraser_fire", "step 8: it fires: wiped, quiet")
	s, fx = StoryStage.state_at(steps, 9, "world")
	expect(s.map == "europe" and #s.marks == 1 and s.focus.zoom == 1 and not s.white and fx == nil, "step 9: a new map (size suffix dropped) starts clean")
	s, fx = StoryStage.state_at(steps, 10, "world")
	expect(#s.marks == 2 and fx == nil, "step 10: an unknown effect is left out, the rest kept")
	-- the state of step n is not changed by showing n + 1
	local a = StoryStage.state_at(steps, 1, "world")
	local b = StoryStage.apply(a, { clear = true })
	expect(#a.marks == 1 and #b.marks == 0, "apply returns a new state; the old one is kept")
	-- no more marks than the board keeps (the oldest go)
	local many = {}
	for i = 1, 40 do
		table.insert(many, mk(i / 41))
	end
	s = StoryStage.apply(StoryStage.initial("world"), { marks = many })
	expect(#s.marks == StoryStage.MAX_MARKS and s.marks[1].x == many[40 - StoryStage.MAX_MARKS + 1].x, "at most MAX_MARKS marks, the newest kept")
end

-- ---------------------------------------------------------------------------------------------
print("the choice, the endings, the setting")
-- ---------------------------------------------------------------------------------------------
do
	local list = StoryStage.endings(Campaign)
	expect(#list == 2 and list[1].id == "good" and list[2].id == "bad", "two endings, good first")
	local ep = StoryStage.steps(Campaign.EPILOGUE)
	local last = ep[#ep]
	expect(last ~= nil and last.kind == "choice" and #last.options == 2, "the epilogue ends on a choice of two")
	for _, o in last.options do
		local scene = StoryStage.ending_scene(Campaign, o.ending)
		expect(scene ~= nil and scene.id == Campaign.ENDINGS[o.ending].scene and #StoryStage.steps(scene) >= 8, ("%q plays %s"):format(o.text, tostring(scene and scene.id)))
	end
	expect(StoryStage.ending_scene(Campaign, "nope") == nil and StoryStage.ending_scene(Campaign, nil) == nil, "an unknown ending plays nothing")
	expect(StoryStage.ending_scene({ ENDINGS = { good = { scene = "x" } }, SCENES = { x = { id = "x", steps = {} } } }, "good").id == "x", "the scene comes from SCENES when there is no scene()")

	local v = StoryStage.with_ending(nil, "good")
	local keys = 0
	for _ in v do
		keys += 1
	end
	expect(v.good == true and keys == 1, "the first ending seen: { good = true }")
	local v2 = StoryStage.with_ending(v, "bad")
	expect(v2 ~= v and v.bad == nil and v2.good and v2.bad, "a new table each time (the save keeps a shallow copy)")
	expect(StoryStage.with_ending(v2, "no way").good and StoryStage.with_ending(v2, "no way")["no way"] == nil, "an id that is not a name is not kept")
	local n, total = StoryStage.count_seen(Campaign, v)
	expect(n == 1 and total == 2, "Endings 1/2")
	n = StoryStage.count_seen(Campaign, v2)
	expect(n == 2, "Endings 2/2")
	n = StoryStage.count_seen(Campaign, { good = "yes", [1] = true, bad = false })
	expect(n == 0, "only `true` under a name counts")
	-- the setting survives Net/Settings (one nested level of scalars)
	local ui = { tutorial = "done", [StoryStage.ENDINGS_KEY] = v2 }
	local clean = Settings.clean_section(ui)
	local kept = clean and clean[StoryStage.ENDINGS_KEY]
	expect(type(kept) == "table" and kept.good == true and kept.bad == true, "story_endings survives the settings' cleaning")
	expect(#StoryStage.ENDINGS_KEY <= Settings.MAX_NAME, "the key is a short name")
end

-- ---------------------------------------------------------------------------------------------
print("what a scene is")
-- ---------------------------------------------------------------------------------------------
do
	local m5 = Campaign.LEVELS[5]
	local i = StoryStage.scene_info(Campaign, m5.scenes.intro)
	local act = Campaign.act_of(m5.id)
	expect(i.kind == "intro" and i.level == m5 and i.map == m5.map_id, "an intro: its mission and map")
	expect(i.kicker == ("Act %s  |  Mission 5"):format(({ "I", "II", "III" })[act.number]), "an intro's kicker: " .. i.kicker)
	expect(i.title == m5.title and i.place ~= "", "an intro's title and place")
	expect(StoryStage.scene_info(Campaign, m5.scenes.outro).kicker == "Mission 5  |  Won", "an outro's kicker")
	expect(StoryStage.scene_info(Campaign, m5.scenes.fail).kicker == "Mission 5  |  Lost", "a fail scene's kicker")
	local p = StoryStage.scene_info(Campaign, Campaign.PROLOGUE)
	expect(p.kind == "prologue" and p.map == "world" and p.kicker == "Prologue", "the prologue: on the world map")
	local g = StoryStage.scene_info(Campaign, Campaign.scene("ending_good"))
	expect(g.kind == "ending" and g.ending == "good" and g.kicker == "The good ending" and g.title ~= "", "the good ending")
	local b = StoryStage.scene_info(Campaign, Campaign.scene("ending_bad"))
	expect(b.kind == "ending" and b.ending == "bad", "the bad ending")
	local w = StoryStage.scene_info(Campaign, { id = "m10.story", steps = {} })
	expect(w.kind == "story" and w.map == Campaign.LEVELS[10].map_id, "a mission's scenes watched again: its map")
	expect(StoryStage.scene_info(nil, nil).map == "world", "no data: the world map")
	for _, s in { p, g, i } do
		local ascii = true
		for _, t in { s.kicker, s.title, s.place } do
			if string.find(t, "[\128-\255]") then
				ascii = false
			end
		end
		expect(ascii, "plain ASCII header: " .. s.kicker)
	end
end

-- ---------------------------------------------------------------------------------------------
print("every staged scene of the campaign")
-- ---------------------------------------------------------------------------------------------
do
	local scenes = {}
	for _, s in Campaign.SCENES do
		table.insert(scenes, s)
	end
	table.sort(scenes, function(a, b)
		return a.id < b.id
	end)
	local n_steps, n_staged, n_marks, bad = 0, 0, 0, {}
	local maps = {}
	-- (a desktop board, a phone with its file card in, the phone the lead shoots on)
	local boards = {
		{ w = 1024, h = 500, room = { l = 0, t = 60, r = 0, b = 70 } },
		{ w = 852, h = 393, room = { l = 63, t = 100, r = 343, b = 110 } },
		{ w = 1006, h = 463, room = { l = 63, t = 80, r = 63, b = 115 } },
	}
	-- (per board: marks in the free room framed, marks, in it unframed, capitals / named that can be in it
	-- and are, capitals / named that can be in it)
	local in_room = { { 0, 0, 0, 0, 0 }, { 0, 0, 0, 0, 0 }, { 0, 0, 0, 0, 0 } }
	for _, scene in scenes do
		local info = StoryStage.scene_info(Campaign, scene)
		local steps = StoryStage.steps(scene)
		local raw = 0
		for _, st in scene.steps do
			if type(st) == "table" then
				raw += 1
			end
		end
		if #steps ~= raw then
			table.insert(bad, scene.id .. ": " .. raw - #steps .. " step(s) not shown")
		end
		local s = StoryStage.initial(info.map)
		for k, step in steps do
			n_steps += 1
			if #step.stages > 0 then
				n_staged += 1
			end
			local ok, err = pcall(function()
				for _, stage in step.stages do
					s = StoryStage.apply(s, stage)
				end
			end)
			if not ok then
				table.insert(bad, ("%s step %d: %s"):format(scene.id, k, tostring(err)))
			end
			maps[s.map] = true
			n_marks += #s.marks
			local entry = MapList.get(s.map)
			local aspect = if entry ~= nil then entry.width / entry.height else 2
			local pts = {}
			for _, m in s.marks do
				table.insert(pts, { x = m.x, y = m.y, rank = if m.kind == "capital" or m.label ~= nil then 1 else 2 })
			end
			for _, a in s.arrows do
				table.insert(pts, { x = a.from.x, y = a.from.y, rank = 3 })
				table.insert(pts, { x = a.to.x, y = a.to.y, rank = 3 })
			end
			for bi, B in boards do
				local v = StoryStage.view(aspect, B.w, B.h, s.focus, B.room)
				local bx, by = StoryStage.to_board(v, s.focus.x, s.focus.y)
				if bx < -0.5 or bx > B.w + 0.5 or by < -0.5 or by > B.h + 0.5 then
					table.insert(bad, ("%s step %d: focus off the %dx%d board"):format(scene.id, k, B.w, B.h))
				end
				local ff = StoryStage.frame(aspect, B.w, B.h, s.focus, B.room, pts, 24)
				if ff.zoom > math.clamp(s.focus.zoom, 1, 3) + 1e-9 then
					table.insert(bad, ("%s step %d: framed closer than written"):format(scene.id, k))
				end
				local vf = StoryStage.view(aspect, B.w, B.h, ff, B.room)
				if vf.x > 1e-6 or vf.y > 1e-6 or vf.x + vf.w < B.w - 1e-6 or vf.y + vf.h < B.h - 1e-6 then
					table.insert(bad, ("%s step %d: an empty edge on the %dx%d board"):format(scene.id, k, B.w, B.h))
				end
				local function in_free(vv: any, x: number, y: number): boolean
					local mx, my = StoryStage.to_board(vv, x, y)
					return mx >= B.room.l - 0.5 and mx <= B.w - B.room.r + 0.5 and my >= B.room.t - 0.5 and my <= B.h - B.room.b + 0.5
				end
				for _, m in s.marks do
					in_room[bi][2] += 1
					if in_free(vf, m.x, m.y) then
						in_room[bi][1] += 1
					end
					if in_free(v, m.x, m.y) then
						in_room[bi][3] += 1
					end
					-- (a capital / named mark that some allowed zoom brings into the free room on its own)
					if m.kind == "capital" or m.label ~= nil then
						local alone = StoryStage.view(aspect, B.w, B.h, StoryStage.frame(aspect, B.w, B.h, s.focus, B.room, { m }, 0), B.room)
						if in_free(alone, m.x, m.y) then
							in_room[bi][5] += 1
							if in_free(vf, m.x, m.y) then
								in_room[bi][4] += 1
							end
						end
					end
				end
			end
			if step.dossier ~= nil and Campaign.cast(step.dossier) == nil then
				table.insert(bad, ("%s step %d: dossier of nobody (%s)"):format(scene.id, k, step.dossier))
			end
		end
	end
	for _, b in bad do
		print("    " .. b)
	end
	expect(#bad == 0, ("%d scenes, %d steps walked, nothing wrong"):format(#scenes, n_steps))
	-- (the share of the marks in the free room, framed and not: framing never loses one; with no file
	-- card in, most of them; a phone's card covers the right of the board while it is in)
	for bi, B in boards do
		local share = in_room[bi][1] / math.max(1, in_room[bi][2])
		local plain = in_room[bi][3] / math.max(1, in_room[bi][2])
		local key = in_room[bi][4] / math.max(1, in_room[bi][5])
		local floor_share = if B.room.r > 100 then 0.3 else 0.6
		expect(
			share >= floor_share and share >= plain and key >= 0.85,
			("%dx%d board: %d%% of the marks in the free room framed (%d%% of the capitals / named that can be), %d%% not"):format(
				B.w,
				B.h,
				math.floor(share * 100 + 0.5),
				math.floor(key * 100 + 0.5),
				math.floor(plain * 100 + 0.5)
			)
		)
	end
	expect(n_staged > n_steps * 0.8, ("most steps carry a stage (%d of %d)"):format(n_staged, n_steps))
	local unknown = {}
	for id in maps do
		if MapList.get(id) == nil then
			table.insert(unknown, id)
		end
	end
	expect(#unknown == 0, "every board map is a real map " .. table.concat(unknown, ","))
	-- the villains and the cast the pages list
	local all = true
	for _, id in Campaign.VILLAINS do
		local c = Campaign.cast(id)
		if c == nil or type(c.wants) ~= "string" or c.wants == "" or type(c.why) ~= "string" or c.why == "" then
			all = false
		end
	end
	expect(all and #Campaign.VILLAINS >= 4, "every villain has a file: wants and why")
end

-- ---------------------------------------------------------------------------------------------
print("the story's analytics reports")
-- ---------------------------------------------------------------------------------------------
do
	-- every `_report("<action>"` the story UI sends is a key of the server's Analytics.CAMPAIGN (a
	-- misspelt one is dropped by the server without a word), and each of them is sent from somewhere
	local fs = require("@lune/fs")
	local server = fs.readFile("src/server/Analytics.luau")
	local block = string.match(server, "Analytics%.CAMPAIGN%s*=%s*(%b{})") or ""
	local known = {}
	for key in string.gmatch(block, "\n%s*([%w_]+)%s*=") do
		known[key] = true
	end
	local sent = {}
	local bad = {}
	for _, f in { "src/client/UI/StoryScene.luau", "src/client/UI/Campaign.luau", "src/client/UI/CampaignRun.luau" } do
		local src = fs.readFile(f)
		for action in string.gmatch(src, '_report%("([%w_]+)"') do
			sent[action] = true
			if not known[action] then
				table.insert(bad, f .. ": " .. action)
			end
		end
	end
	expect(next(known) ~= nil, "the server's Analytics.CAMPAIGN is read")
	expect(#bad == 0, "every action sent is one the server knows " .. table.concat(bad, ", "))
	local missing = {}
	for key in known do
		if not sent[key] then
			table.insert(missing, key)
		end
	end
	table.sort(missing)
	expect(#missing == 0, "every action the server knows is sent " .. table.concat(missing, ", "))
end

print(if fails == 0 then "story_stage: all ok" else ("story_stage: %d FAILED"):format(fails))
if fails > 0 then
	error(("%d failed"):format(fails))
end
