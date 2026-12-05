--!nocheck
-- Map/StructureDecorPlan + Map/BorderWalls (ours, 2026-12-03, redrawn 2026-12-04): what the land round a
-- structure shows (counts by level, where things go, what they cost in GUI objects with the sprite atlas
-- and with its Frame stand-ins) and the walls a Defense Post puts on the borders it covers (wall or
-- bridge, merged pieces, towers on the joints, the dirty-cell grid), with timings; then the layer
-- itself with Lune's Roblox instances, in both drawing modes.
-- Run: .bin/lune run tests/structure_decor.luau
local Plan = require("../src/client/Map/StructureDecorPlan")
local Walls = require("../src/client/Map/BorderWalls")
local Sprites = require("../src/client/Map/StructureDecorSprites")
local Defs = require("../src/shared/Core/Defs")
local Rules = require("../src/shared/Core/Rules")
local fs = require("@lune/fs")

local fails, total = 0, 0
local function expect(cond: any, what: string)
	total += 1
	if cond then
		print("  ok   " .. what)
	else
		fails += 1
		print("FAIL " .. what)
	end
end

local function clock(): number
	return os.clock()
end

-- ---------------------------------------------------------------------------------------------
-- The sprite atlas (tools/art/make_decor_sprites.py) and the plan's sprite table agree
-- ---------------------------------------------------------------------------------------------
do
	local missing, wrong, extra = {}, {}, {}
	for name, s in Plan.SPRITES do
		local c = Sprites.cells[name]
		if c == nil then
			table.insert(missing, name)
		elseif c[3] ~= s[1] or c[4] ~= s[2] or c[5] ~= s[3] then
			table.insert(wrong, name)
		end
		if Plan.FALLBACK[name] == nil then
			table.insert(missing, name .. " (stand-in)")
		end
	end
	for name in Sprites.cells do
		if Plan.SPRITES[name] == nil then
			table.insert(extra, name)
		end
	end
	expect(#missing == 0 and #wrong == 0 and #extra == 0, ("sprites: the atlas and StructureDecorPlan.SPRITES agree (missing %s, wrong %s, extra %s)"):format(
		table.concat(missing, ","),
		table.concat(wrong, ","),
		table.concat(extra, ",")
	))
	local inside = true
	for _, c in Sprites.cells do
		if c[1] < 0 or c[2] < 0 or c[1] + c[3] > Sprites.w or c[2] + c[4] > Sprites.h then
			inside = false
		end
	end
	expect(inside and Sprites.w <= 1024 and Sprites.h <= 1024, ("sprites: every cell inside the %dx%d atlas"):format(Sprites.w, Sprites.h))
	expect(Sprites.px_per_tile == Plan.PX_PER_TILE, "sprites: drawn at the plan's pixels a tile")
	expect(type(Sprites.id) == "string", "sprites: an id line (\"\" until uploaded)")
	expect(fs.isFile("assets/decor_sprites/atlas.png"), "sprites: the atlas image is in assets/decor_sprites")
	for _, pose in Plan.MARCH_POSES do
		expect(Plan.SPRITES[pose] ~= nil and Plan.SPRITES[pose][1] == Plan.SPRITES.soldier_a[1], "sprites: march pose " .. pose .. " the soldier's size")
	end
end

-- ---------------------------------------------------------------------------------------------
-- Plans
-- ---------------------------------------------------------------------------------------------

-- the plates' shape scales (Assets/MapSprites; Barracks / Bank from `extra`)
local SCALE = { [0] = 1, 1, 1.12, 1.1, 1.15, 1.3, 1.2, 1.35, 1.25, 1.25, 1.15, 1.5 } -- (11: the Fortress, StructureLayer)
local function pr_of(kind: number): number
	return Plan.PLATE_R_PER_SCALE * (SCALE[kind] or 1.15)
end
local UPGRADABLE = { city = true, port = true, factory = true, sam = true, silo = true, barracks = true, bank = true }

local function bound(it): number
	return math.sqrt(it.w * it.w + it.h * it.h) / 2
end
--- the level number over a plate: |x| < 1.6, from 0.8 to 2.1 plate radii above the centre
local function on_number(x, y, b, pr)
	return math.abs(x) - b < 1.6 and y + b > -2.1 * pr - 1.0 and y - b < -0.8 * pr
end

local names = {}
for k = 0, Defs.STRUCT_KIND_COUNT - 1 do
	names[k] = Defs.STRUCT_NAMES[k]
end
expect(Defs.S_BARRACKS ~= nil and names[Defs.S_BARRACKS] == "barracks", "Defs has the Barracks (agent B)")

local worst_inst, worst_sprite = 0, 0
for k = 0, Defs.STRUCT_KIND_COUNT - 1 do
	local name = names[k]
	local pr = pr_of(k)
	expect(Plan.has(name), name .. ": has a plan")
	local prev_n = -1
	local bad_bounds, bad_plate, bad_tokens, bad_inst, bad_anim, bad_rot, nonmono = 0, 0, nil, 0, 0, 0, false
	local n_at = {}
	for level = 1, 7 do
		for seed = 1, 40 do
			local plan = Plan.build(name, level, seed * 7919, pr, { sea = (seed * 37) % 360 })
			if plan == nil then
				bad_tokens = "nil plan"
				break
			end
			local ok, tok = Plan.tokens_ok(plan)
			if not ok then
				bad_tokens = tok
			end
			for _, it in plan.items do
				if (it.rot or 0) ~= 0 then
					bad_rot += 1
				end
				-- inside the group's square
				if math.abs(it.x) + it.w / 2 > Plan.R_GROUP + 0.05 or math.abs(it.y) + it.h / 2 > Plan.R_GROUP + 0.05 then
					bad_bounds += 1
				end
				-- nothing centred on the plate (it would be under it, wasted)
				if math.sqrt(it.x * it.x + it.y * it.y) < 0.8 * pr then
					bad_plate += 1
				end
			end
			local inst = Plan.instances(plan, nil)
			local sinst = Plan.instances(plan, Sprites.cells)
			worst_inst = math.max(worst_inst, inst)
			worst_sprite = math.max(worst_sprite, sinst)
			if inst > Plan.MAX_INSTANCES or #plan.items > Plan.MAX_ITEMS or sinst > inst then
				bad_inst += 1
			end
			-- the animated parts are drawn above the plates: never over a plate or its level number
			local a = plan.anim
			local items, half = Plan.anim_items(a)
			for _, it in items do
				local b = bound(it)
				local offs = if a.kind == "march" then { -a.travel, 0, a.travel } else { 0 }
				local rises = if a.kind == "smoke" then { 0, a.rise } else { 0 }
				for _, dx in offs do
					for _, rise in rises do
						local x, y = a.x + it.x + dx, a.y + it.y - rise
						if math.sqrt(x * x + y * y) - b < pr then
							bad_anim += 1
						end
						if on_number(x, y, b, pr) then
							bad_anim += 1
						end
						if math.abs(x) + it.w / 2 > Plan.R_GROUP + 0.05 or math.abs(y) + it.h / 2 > Plan.R_GROUP + 0.05 then
							bad_bounds += 1
						end
					end
				end
				if math.abs(it.x) + it.w / 2 > half + 0.05 or math.abs(it.y) + it.h / 2 > half + 0.05 then
					bad_bounds += 1
				end
			end
			if seed == 1 then
				local n = #plan.items + #items
				n_at[level] = n
				if n < prev_n then
					nonmono = true
				end
				prev_n = n
			end
		end
	end
	expect(bad_tokens == nil, name .. ": every colour token and sprite known" .. (if bad_tokens then " (" .. tostring(bad_tokens) .. ")" else ""))
	expect(bad_rot == 0, name .. ": laid out on the map's axes, nothing turned (" .. bad_rot .. ")")
	expect(bad_bounds == 0, name .. ": everything inside its square (" .. bad_bounds .. " out)")
	expect(bad_plate == 0, name .. ": nothing centred under the plate (" .. bad_plate .. ")")
	expect(bad_inst == 0, name .. ": within " .. Plan.MAX_INSTANCES .. " GUI objects (fewer with the atlas)")
	expect(bad_anim == 0, name .. ": the moving parts keep off the plate and its level number (" .. bad_anim .. ")")
	expect(not nonmono, name .. ": never fewer things at a higher level")
	if UPGRADABLE[name] then
		expect(n_at[5] > n_at[1], ("%s: level 5 shows more than level 1 (%d > %d)"):format(name, n_at[5], n_at[1]))
		expect(n_at[7] == n_at[5], name .. ": levels past " .. Plan.LEVEL_CAP .. " look like " .. Plan.LEVEL_CAP)
	end
end
print(("    worst plan: %d GUI objects as frames, %d with the atlas"):format(worst_inst, worst_sprite))

local function sprites_of(p, name)
	local n = 0
	for _, it in p.items do
		if it.spr == name then
			n += 1
		end
	end
	return n
end

-- the counts the owner asked for
do
	local function soldiers(L)
		return Plan.count("barracks", "soldiers", L) + Plan.count("barracks", "sentries", L)
	end
	expect(soldiers(1) == 6 and soldiers(3) == 10 and soldiers(5) == 14, ("barracks: soldiers round it, 6 at level 1, 10 at 3, 14 at 5 (%d, %d, %d)"):format(soldiers(1), soldiers(3), soldiers(5)))
	local p1 = Plan.build("barracks", 1, 5, pr_of(Defs.S_BARRACKS))
	local p5 = Plan.build("barracks", 5, 5, pr_of(Defs.S_BARRACKS))
	local m1, m5 = Plan.anim_items(p1.anim), Plan.anim_items(p5.anim)
	expect(p1.anim.kind == "march" and #m1 == 4 and #m5 == 10, ("barracks: a squad marches, 4 at level 1, 10 at level 5 (%d, %d)"):format(#m1, #m5))
	expect(sprites_of(p1, "soldier_s") == 2 and sprites_of(p5, "soldier_s") == 4, "barracks: sentries either side, 2 then 4")
	expect(sprites_of(p1, "tent") == 1 and sprites_of(p5, "tent") == 4 and sprites_of(p1, "flag") == 1, "barracks: tents by level and the flag")
	local w = Plan.sprite_size("soldier_a")
	expect(w * 7.4 >= 8, ("barracks: a soldier is %.1f px wide at normal zoom (7.4 px a tile)"):format(w * 7.4))
end
do
	local f1 = Plan.build("factory", 1, 5, pr_of(Defs.S_FACTORY))
	local f4 = Plan.build("factory", 4, 5, pr_of(Defs.S_FACTORY))
	local f5 = Plan.build("factory", 5, 5, pr_of(Defs.S_FACTORY))
	expect(sprites_of(f1, "factory") == 2 and sprites_of(f4, "factory") == 4 and sprites_of(f5, "factory") == 5, ("factory: little factories by level (L1 %d, L4 %d, L5 %d)"):format(sprites_of(f1, "factory"), sprites_of(f4, "factory"), sprites_of(f5, "factory")))
	expect(f1.anim.kind == "smoke" and #f1.anim.sources == 2 and #f5.anim.sources >= 2, ("factory: smoking chimneys (%d, %d)"):format(#f1.anim.sources, #f5.anim.sources))
	local fw = Plan.sprite_size("factory")
	expect(fw * 7.4 >= 24, ("factory: a little factory is %.0f px wide at normal zoom"):format(fw * 7.4))
end
do
	local d = Plan.build("defense", 1, 5, pr_of(Defs.S_DEFENSE))
	local walls, merlons = 0, 0
	for _, it in d.items do
		if it.col == "D" and it.ol then
			walls += 1
		elseif it.tn ~= nil and it.col == "L" then
			merlons += 1
		end
	end
	expect(walls == 5 and merlons == 5 and sprites_of(d, "tower") == 6, ("defense post: a square of 5 crenellated walls, 6 towers, the gate open (%d, %d, %d)"):format(walls, merlons, sprites_of(d, "tower")))
end
do
	local s1 = Plan.build("silo", 1, 5, pr_of(Defs.S_SILO))
	local s3 = Plan.build("silo", 3, 5, pr_of(Defs.S_SILO))
	expect(sprites_of(s1, "hatch") == 1 and sprites_of(s3, "hatch") == 3, "silo: a hatch per missile (its level)")
	local c1 = Plan.build("city", 1, 5, 4.3)
	local c5 = Plan.build("city", 5, 5, 4.3)
	local function houses(p)
		return sprites_of(p, "house_r") + sprites_of(p, "house_b") + sprites_of(p, "house_o")
	end
	expect(houses(c1) == 3 and houses(c5) == 10, ("city: houses by level (%d, %d)"):format(houses(c1), houses(c5)))
	local b1 = Plan.build("bank", 1, 5, pr_of(Defs.S_BANK))
	local b5 = Plan.build("bank", 5, 5, pr_of(Defs.S_BANK))
	expect(sprites_of(b1, "coins") == 2 and sprites_of(b5, "coins") == 6 and sprites_of(b5, "vault") == 1, "bank: coin stacks by level, a vault")
end

-- the Frame stand-ins: inside their sprite's box, a dark outline on each sprite
do
	local bad, no_ol = 0, {}
	for name, s in Plan.SPRITES do
		local w, h = s[1] / Plan.PX_PER_TILE, s[2] / Plan.PX_PER_TILE
		local parts = Plan.lower({ { spr = name, x = 0, y = 0, w = w, h = h, z = 1, rot = 0, tint = "M" } }, nil)
		local outlined = false
		for _, p in parts do
			if math.abs(p.x) + p.w / 2 > w / 2 + 1e-6 or math.abs(p.y) + p.h / 2 > h / 2 + 1e-6 then
				bad += 1
			end
			if p.ol then
				outlined = true
			end
			if (p.sub or 0) > 3 then
				bad += 1
			end
		end
		if not outlined and name ~= "smoke" then
			table.insert(no_ol, name)
		end
		local img = Plan.lower({ { spr = name, x = 1, y = 2, w = w, h = h, z = 1, rot = 0 } }, Sprites.cells)
		if #img ~= 1 or img[1].img ~= name then
			bad += 1
		end
	end
	expect(bad == 0, "stand-ins: every part inside its sprite's box; with the atlas one image each")
	expect(#no_ol == 0, "stand-ins: every sprite but the smoke has an outlined part (" .. table.concat(no_ol, ",") .. ")")
end

-- unknown and odd input
expect(Plan.build("warship", 1, 1) == nil and not Plan.has("warship"), "a kind without a plan: nil")
expect(Plan.build(nil, 1, 1) == nil and not Plan.has(nil), "no kind: nil")
expect(Plan.build("city", nil, 3) ~= nil and Plan.build("city", nil, 3).level == 1, "no level: level 1")
expect(Plan.build("city", 0, 3).level == 1 and Plan.build("city", -4, 3).level == 1, "level 0 / below: level 1")
expect(Plan.build("city", 2.7, 3).level == 2, "a fractional level rounds down")

-- deterministic, varied by place
do
	local function sig(p)
		local s = {}
		for _, it in p.items do
			table.insert(s, (it.spr or it.col) .. string.format("%.2f,%.2f", it.x, it.y))
		end
		return table.concat(s, ";")
	end
	local a1 = sig(Plan.build("city", 5, 1234, 4.3))
	local a2 = sig(Plan.build("city", 5, 1234, 4.3))
	local other = false
	for seed = 1, 20 do
		if sig(Plan.build("city", 5, 98765 + seed, 4.3)) ~= a1 then
			other = true
		end
	end
	expect(a1 == a2, "the same tile: the same look")
	expect(other, "another tile: other roofs")
end

-- ports face the water
do
	local W, H = 60, 60
	local function water_east(t)
		return t % W >= 32
	end
	local tile = 30 * W + 29
	local a = Plan.sea_angle(water_east, tile, W, H, 10)
	expect(a ~= nil and (a < 1 or a > 359), "sea to the east: 0 degrees (" .. tostring(a) .. ")")
	local function water_south(t)
		return t // W >= 33
	end
	local b = Plan.sea_angle(water_south, tile, W, H, 10)
	expect(b ~= nil and math.abs(b - 90) < 1, "sea to the south: 90 degrees (" .. tostring(b) .. ")")
	expect(Plan.sea_angle(function()
		return false
	end, tile, W, H, 10) == nil, "no water: nil (the plan's default)")
	-- boats only on water (the layer's callback: full-size tiles round the port)
	local px, py = tile % W + 0.5, tile // W + 0.5
	local function water_at(x, y)
		return water_east(math.floor(py + y) * W + math.floor(px + x))
	end
	local p = Plan.build("port", 4, 77, 4.3, { sea = a, water = water_at })
	local boats, dry = 0, 0
	for _, it in p.items do
		if it.spr == "boat_h" or it.spr == "boat_v" then
			boats += 1
			if not water_at(it.x, it.y) then
				dry += 1
			end
		end
	end
	expect(boats == Plan.count("port", "boats", 4) and dry == 0, ("port: %d boats, all on the water (%d dry)"):format(boats, dry))
	expect(sprites_of(p, "boat_h") == boats, "port: sea to the east, boats lie east-west")
	local s = Plan.build("port", 4, 77, 4.3, { sea = 92 })
	expect(sprites_of(s, "boat_v") == Plan.count("port", "boats", 4), "port: sea to the south, boats lie north-south")
end

-- helpers
expect(Plan.toggle(false, 3.0, 3.25, 2.9) == false and Plan.toggle(true, 3.0, 3.25, 2.9) == true, "zoom toggle: hysteresis between 2.9 and 3.25")
expect(Plan.toggle(false, 3.3, 3.25, 2.9) and not Plan.toggle(true, 2.8, 3.25, 2.9), "zoom toggle: on above, off below")
do
	local ids = { 5, 3, 9, 1, 7 }
	local dist = { [5] = 50, [3] = 30, [9] = 90, [1] = 10, [7] = 70 }
	local n = Plan.select_nearest(ids, 5, 3, dist)
	expect(n == 3 and ids[1] == 1 and ids[2] == 3 and ids[3] == 5, "the nearest `groups` are kept")
	local ids2 = { 4, 2 }
	expect(Plan.select_nearest(ids2, 2, 3, { [4] = 1, [2] = 2 }) == 2, "under the cap: all kept")
end

-- the budget: GUI objects at most, phone and desktop (the worst case: no atlas)
for _, dev in { "phone", "desktop" } do
	local b = Plan.BUDGETS[dev]
	local decor = b.groups * worst_inst
	local walls = b.wall_runs * 4 + b.wall_towers * 4 -- a piece: Frame + UIStroke + Frame + UIGradient; a tower: 2 Frames + 2 UIStrokes
	print(("    %s: <= %d groups x %d = %d objects, <= %d wall pieces + %d towers = %d objects, %d animated, %d made a frame"):format(
		dev,
		b.groups,
		worst_inst,
		decor,
		b.wall_runs,
		b.wall_towers,
		walls,
		b.anims,
		b.builds
	))
	expect(decor + walls <= (if dev == "phone" then 1900 else 4000), dev .. ": the dressing's GUI objects stay under the cap")
end

-- ---------------------------------------------------------------------------------------------
-- Border walls
-- ---------------------------------------------------------------------------------------------

local function grid(W, H, fn)
	local b = buffer.create(W * H * 4)
	for y = 0, H - 1 do
		for x = 0, W - 1 do
			buffer.writei32(b, (y * W + x) * 4, fn(x, y))
		end
	end
	return b
end
local function never()
	return false
end
local function always()
	return true
end

do
	local W, H = 40, 30
	local N = W * H
	-- P (1) west of x = 20, Q (2) east of it
	local owners = grid(W, H, function(x)
		return if x < 20 then 1 else 2
	end)
	local post = 15 * W + 17
	local out = {}
	local n, visits = Walls.scan(owners, W, H, post, 5, 1, never, out)
	-- P's tiles at x = 19 within 5 of (17, 15): dy^2 <= 25 - 4 -> |dy| <= 4
	local ok = n == 9
	for i = 1, n do
		local P, t, d, style = Walls.decode(out[i], N)
		if P ~= 1 or t % W ~= 19 or d ~= 1 or style ~= Walls.WALL then
			ok = false
		end
	end
	expect(ok, "a post 2 tiles from an enemy border: a wall on the 9 border tiles in range (" .. n .. ")")
	expect(visits > 60 and visits < 100, "the scan looks at the disc only (" .. visits .. " tiles)")
	local n2 = Walls.scan(owners, W, H, post, 5, 1, always, out)
	local all_bridge = n2 == 9
	for i = 1, n2 do
		local _, _, _, style = Walls.decode(out[i], N)
		if style ~= Walls.BRIDGE then
			all_bridge = false
		end
	end
	expect(all_bridge, "the same border with an ally: bridges")
	local runs = Walls.runs(out, n, W, H, 4)
	local lens, sum = {}, 0
	for _, r in runs do
		table.insert(lens, r.len)
		sum += r.len
	end
	expect(#runs == 3 and sum == 9 and lens[1] == 4 and lens[2] == 4 and lens[3] == 1, "9 edges: pieces of 4, 4, 1")
	local r1 = runs[1]
	expect(not r1.horiz and r1.edge == 20 and r1.inward == -1 and r1.owner == 1 and r1.start == 11, "a piece: the column edge at u = 20, P's side west, from row 11")
	-- (the runs above came from the allied scan: bridges, no towers)
	expect(#Walls.towers(runs, 100) == 0, "bridges: no towers")
	local nw = Walls.scan(owners, W, H, post, 5, 1, never, out)
	local tw = Walls.towers(Walls.runs(out, nw, W, H, 4), 100)
	expect(#tw == 4 and tw[1].u == 20 and tw[1].v == 11 and tw[1].ox == -1 and tw[1].oy == 0, "a wall of 4, 4, 1 on a column: towers on its 2 ends and 2 joints, on P's side (" .. #tw .. ")")
	local tg = Walls.towers(Walls.runs(out, nw, W, H, 4), 100, 3)
	expect(#tg == 3, "towers 3 tiles apart at least: the joint 1 tile from the end goes (" .. #tg .. ")")
	-- far from the border: nothing
	expect(Walls.scan(owners, W, H, 15 * W + 5, 5, 1, never, out) == 0, "a post far from any border: no wall")
	-- unclaimed land next door: nothing
	local wild = grid(W, H, function(x)
		return if x < 20 then 1 else 0
	end)
	expect(Walls.scan(wild, W, H, post, 5, 1, never, out) == 0, "unclaimed land is no enemy: no wall")
	-- a cap on edges
	expect(Walls.scan(owners, W, H, post, 5, 1, never, out, 4) == 4, "max_edges stops the scan")
end

do
	-- an enemy pocket of 3 x 3 inside P's land, an ally's row under it
	local W, H = 30, 30
	local owners = grid(W, H, function(x, y)
		if x >= 10 and x <= 12 and y >= 10 and y <= 12 then
			return 2
		elseif y == 20 and x >= 8 and x <= 14 then
			return 3
		end
		return 1
	end)
	local out = {}
	local function ally(q)
		return q == 3
	end
	local n = Walls.scan(owners, W, H, 15 * W + 11, 9, 1, ally, out)
	local walls, bridges = 0, 0
	for i = 1, n do
		local _, _, _, style = Walls.decode(out[i], W * H)
		if style == Walls.WALL then
			walls += 1
		else
			bridges += 1
		end
	end
	expect(walls == 12, "an enemy pocket of 3 x 3: walled on its 12 sides (" .. walls .. ")")
	expect(bridges > 0, "an ally's land in range: bridges (" .. bridges .. ")")
	local runs = Walls.runs(out, n, W, H, 4)
	local mixed = false
	local wall_runs = 0
	for _, r in runs do
		if r.style == Walls.WALL then
			wall_runs += 1
			if r.len ~= 3 then
				mixed = true
			end
		end
	end
	expect(wall_runs == 4 and not mixed, "the pocket: 4 wall pieces of 3, one a side")
	expect(#Walls.towers(runs, 100, 3) == 4, "the pocket: a tower on each of its 4 corners, none on the bridges (" .. #Walls.towers(runs, 100, 3) .. ")")
	expect(#Walls.towers(runs, 2) == 2 and #Walls.towers(runs, 0) == 0, "towers: capped")
	-- two posts of the same owner covering the same border give the same codes (the layer keeps one)
	local out2 = {}
	local n2 = Walls.scan(owners, W, H, 15 * W + 12, 9, 1, ally, out2)
	local seen, common = {}, 0
	for i = 1, n do
		seen[out[i]] = true
	end
	for i = 1, n2 do
		if seen[out2[i]] then
			common += 1
		end
	end
	expect(common >= 12, "two posts of one owner on one border: the same edge codes (" .. common .. " shared)")
	-- duplicates in the input: one piece each
	local dup = table.clone(out)
	for i = 1, n do
		dup[n + i] = out[i]
	end
	local runs2 = Walls.runs(dup, 2 * n, W, H, 4)
	expect(#runs2 == #runs, "the same edges twice: the same pieces")
	-- an enemy facing P across the border with its own post: its wall on its own side
	local out3 = {}
	local n3 = Walls.scan(owners, W, H, 11 * W + 11, 9, 2, never, out3)
	local q_side = n3 == 12
	for i = 1, n3 do
		local P = Walls.decode(out3[i], W * H)
		if P ~= 2 then
			q_side = false
		end
	end
	expect(q_side, "the enemy's post: its 12 walls, on its side")
	-- signatures
	local s1 = Walls.signature(out, n)
	local rev = {}
	for i = 1, n do
		rev[i] = out[n + 1 - i]
	end
	expect(Walls.signature(rev, n) == s1, "the signature ignores order")
	expect(Walls.signature(out, n - 1) ~= s1, "the signature sees an edge go")
end

do
	-- the grid of cells: a tile within reach of a post is always in one of the post's cells
	local W, H = 997, 503
	local R = Rules.for_k(1).defense_range()
	local C = Walls.cell_size(R)
	local miss = 0
	local rnd = Plan.rng(42)
	for _ = 1, 300 do
		local post = math.floor(rnd() * W * H)
		local cells = {}
		for _, c in Walls.post_cells(post, W, H, C) do
			cells[c] = true
		end
		local px, py = post % W, post // W
		for _ = 1, 40 do
			local a = rnd() * math.pi * 2
			local r = (R + 1) * math.sqrt(rnd())
			local x, y = math.floor(px + r * math.cos(a)), math.floor(py + r * math.sin(a))
			if x >= 0 and y >= 0 and x < W and y < H and not cells[Walls.cell_of(y * W + x, W, C)] then
				miss += 1
			end
		end
	end
	expect(miss == 0, ("the dirty cells cover a post's reach (R %.1f, cells of %d; %d missed)"):format(R, C, miss))
	expect(Walls.blocks(1, Walls.WALL) == 3 and Walls.blocks(4, Walls.WALL) == 9 and Walls.blocks(9, Walls.WALL) == 9 and Walls.blocks(4, Walls.BRIDGE) == 7, "merlon blocks: 2 a tile + 1, 9 at most; a bridge 7 planks")
end

-- ---------------------------------------------------------------------------------------------
-- Timings (World-size map, the Sim's real defense range)
-- ---------------------------------------------------------------------------------------------
do
	local W, H = 2000, 1000
	local R = Rules.for_k(1).defense_range()
	-- a jagged border between two owners every 40 columns
	local owners = grid(W, H, function(x, y)
		local wob = math.floor(3 * math.sin(y * 0.37) + 2 * math.sin(y * 1.3))
		return if ((x + wob) // 40) % 2 == 0 then 1 else 2
	end)
	local out = {}
	local posts, edges_total, visits_total = 0, 0, 0
	local t0 = clock()
	for i = 0, 199 do
		local x = 20 + (i * 37) % (W - 40)
		local y = 20 + (i * 53) % (H - 40)
		local post = y * W + x
		local P = buffer.readi32(owners, post * 4)
		local n, v = Walls.scan(owners, W, H, post, R, P, never, out, 600)
		posts += 1
		edges_total += n
		visits_total += v
	end
	local scan_ms = (clock() - t0) * 1000 / posts
	print(("    scan: R %.0f tiles, %d tiles a post, %.3f ms a post (%d edges on average)"):format(R, visits_total // posts, scan_ms, edges_total // posts))
	expect(visits_total // posts <= math.ceil(math.pi * (R + 1) ^ 2), "a post's scan looks at about pi R^2 tiles")
	expect(scan_ms < 20, "a post's scan is cheap (" .. string.format("%.3f", scan_ms) .. " ms here, budgeted by tiles)")
	-- the most a rebuild sorts and merges: the phone's edge cap
	local codes = {}
	local n = 0
	for i = 0, 99 do
		local post = (500 + (i % 10) * 3) * W + 30 + (i // 10) * 41
		local k = Walls.scan(owners, W, H, post, R, buffer.readi32(owners, post * 4), never, out, 600)
		for j = 1, k do
			if n < 1600 then
				n += 1
				codes[n] = out[j]
			end
		end
	end
	t0 = clock()
	local runs = Walls.runs(codes, n, W, H, 4)
	local runs_ms = (clock() - t0) * 1000
	print(("    runs: %d edges -> %d pieces in %.2f ms"):format(n, #runs, runs_ms))
	expect(#runs > 0 and #runs <= n, "the pieces merge the edges")
	-- making plans (cached per structure by the layer: on a level up or a capture)
	t0 = clock()
	for i = 1, 500 do
		Plan.build(names[i % Defs.STRUCT_KIND_COUNT], 1 + i % 5, i * 31, 4.6, { sea = 90 })
	end
	local plan_ms = (clock() - t0) * 1000 / 500
	print(("    plan: %.3f ms a structure"):format(plan_ms))
	expect(plan_ms < 2, "a plan is cheap to make")
end

-- ---------------------------------------------------------------------------------------------
-- Wiring: MapView creates the layer between the rails and the plates
-- ---------------------------------------------------------------------------------------------
do
	local src = fs.readFile("src/client/Map/MapView.luau")
	local roads = string.find(src, '"RoadLayer"', 1, true)
	local decor = string.find(src, '"StructureDecor"', 1, true)
	local plates = string.find(src, '"StructureLayer"', 1, true)
	expect(roads ~= nil and decor ~= nil and plates ~= nil and roads < decor and decor < plates, "MapView: { \"decor\", \"StructureDecor\", overlay } between the rails and the plates")
	local layer = fs.readFile("src/client/Map/StructureDecor.luau")
	expect(string.find(layer, "moving_overlay", 1, true) ~= nil, "the moving parts live in the moving ScreenGui")
	expect(string.find(layer, "defense_range()", 1, true) ~= nil, "walls use the Sim's defense range")
end

-- ---------------------------------------------------------------------------------------------
-- The layer itself (Map/StructureDecor), driven with Lune's Roblox instances: services, the camera,
-- the clock and the game state are stand-ins; the frames, images, gradients, strokes are real.
-- Run twice: without the atlas (the Frame stand-ins, what the game draws until the upload) and with it.
-- ---------------------------------------------------------------------------------------------
local luau = require("@lune/luau")
local roblox = require("@lune/roblox")
local Signal = require("../src/shared/Core/Signal")
local FrameClock = require("../src/client/Map/FrameClock")

local function load_layer(sprites_mod)
	local MODS = {
		StructureDecorPlan = Plan,
		BorderWalls = Walls,
		FrameClock = FrameClock,
		Defs = Defs,
		Rules = Rules,
		StructureDecorSprites = sprites_mod,
	}
	local function marker(name)
		local m = { __mod = name }
		function m.WaitForChild(_, n)
			return marker(n)
		end
		function m.FindFirstChild(_, n)
			return if MODS[n] ~= nil then marker(n) else nil
		end
		function m.IsA()
			return true
		end
		return m
	end
	local env = setmetatable({
		game = {
			GetService = function(_, name)
				if name == "UserInputService" then
					return { TouchEnabled = true, KeyboardEnabled = false }
				end
				return marker(name)
			end,
		},
		script = { Parent = marker("Map") },
		require = function(m)
			return MODS[m.__mod]
		end,
		Instance = roblox.Instance,
		UDim2 = roblox.UDim2,
		UDim = roblox.UDim,
		Vector2 = roblox.Vector2,
		Color3 = roblox.Color3,
		ColorSequence = roblox.ColorSequence,
		ColorSequenceKeypoint = roblox.ColorSequenceKeypoint,
		NumberSequence = roblox.NumberSequence,
		NumberSequenceKeypoint = roblox.NumberSequenceKeypoint,
		Enum = roblox.Enum,
	}, { __index = getfenv(1) })
	local src = fs.readFile("src/client/Map/StructureDecor.luau")
	local Layer = luau.load(src, { debugName = "StructureDecor", environment = env })()
	-- (scans of a post may follow each other at once here)
	Layer.BUDGET = table.clone(Plan.BUDGETS.phone)
	Layer.BUDGET.wall_every = 0
	return Layer
end

local function count_class(root, class)
	local n = 0
	for _, d in root:GetDescendants() do
		if d.ClassName == class then
			n += 1
		end
	end
	return n
end

local function run_layer(mode)
	local with_atlas = mode == "atlas"
	local sprites_mod = table.clone(Sprites)
	sprites_mod.id = if with_atlas then "1234567" else ""
	local Layer = load_layer(sprites_mod)
	local tag = "layer (" .. mode .. "): "
	expect((Layer.CELLS ~= nil) == with_atlas, tag .. (if with_atlas then "an id: the sprites" else "no id: the Frame stand-ins"))
	FrameClock.film = { t = 100, dt = 1 / 60 }

	local W, H = 200, 120
	local function own(x, y)
		if x >= 180 then
			return 0 -- the sea
		end
		return if x < 100 then 1 else 2
	end
	local owners = grid(W, H, own)
	local colours = { [1] = roblox.Color3.fromRGB(70, 130, 220), [2] = roblox.Color3.fromRGB(220, 80, 60) }
	local allies = false
	local state = {
		map = {
			W = W,
			H = H,
			k_lin = 1,
			is_water = function(_, t)
				return t % W >= 180
			end,
		},
		rules = Rules.for_k(1),
		owner = owners,
		tick = 100,
		render_tick = 100,
		local_owner = 1,
		structures = {},
		snapshot_loaded = Signal.new(),
		tiles_changed = Signal.new(),
		alliance_changed = Signal.new(),
		owner_added = Signal.new(),
	}
	function state.owner_color(_, id)
		return colours[id] or roblox.Color3.new(0.6, 0.6, 0.6)
	end
	function state.are_allies(_, a, b)
		return allies and a ~= b and a ~= 0 and b ~= 0
	end
	local next_sid = 0
	local function add(kind, x, y, owner, level, active)
		next_sid += 1
		state.structures[next_sid] = {
			sid = next_sid,
			kind = kind,
			owner = owner,
			tile = y * W + x,
			level = level or 1,
			active_tick = active or 0,
		}
		return next_sid
	end
	local city = add(Defs.S_CITY, 60, 60, 1, 3)
	local factory = add(Defs.S_FACTORY, 80, 40, 1, 2)
	local post = add(Defs.S_DEFENSE, 95, 60, 1)
	local barracks = add(Defs.S_BARRACKS, 70, 85, 1, 4)
	add(Defs.S_PORT, 176, 60, 2, 3)
	add(Defs.S_BANK, 130, 30, 2, 2)
	add(Defs.S_SAM, 40, 30, 1, 2)
	add(Defs.S_SILO, 40, 95, 1, 3)
	add(Defs.S_ARTILLERY, 130, 90, 2)
	add(Defs.S_AIRFIELD, 155, 100, 2)
	add(Defs.S_RAILGUN, 20, 60, 1)
	local building = add(Defs.S_CITY, 120, 60, 2, 1, 500)
	local eligible = next_sid - 1

	-- (7.5 GUI px a tile: the normal play zoom)
	local cam = { scale = 7.5, cu = 100, cv = 60, _vp = roblox.Vector2.new(1600, 1000) }
	function cam.anchor(self)
		return self._vp.X / 2, self._vp.Y / 2
	end
	function cam.viewport_size(self)
		return self._vp
	end
	local overlay = roblox.Instance.new("Frame")
	local moving = roblox.Instance.new("Frame")
	local view = {
		rig = cam,
		moving_overlay = moving,
		view_rules = {
			defense_range = function()
				return state.rules.defense_range()
			end,
		},
	}
	local layer = Layer.new(overlay, view)
	layer:bind(state)
	local function frames(n, dt)
		for _ = 1, n do
			FrameClock.film.t += dt or 1 / 60
			layer:tick(1 / 60)
		end
	end
	local function runs_by_style()
		local w, b = 0, 0
		for _, piece in layer._wall_live do
			if piece.run.style == Walls.BRIDGE then
				b += 1
			else
				w += 1
			end
		end
		return w, b
	end
	frames(12)
	local st = layer:stats()
	expect(st.groups == eligible, tag .. ("every finished structure in view dressed (%d of %d)"):format(st.groups, eligible))
	expect(layer._groups[building] == nil, tag .. "a structure being built is not dressed yet")
	expect(layer._decor_root.Visible and layer._anim_root.Visible and layer._wall_root.Visible and layer._tower_root.Visible, tag .. "shown at the normal zoom, towers too")
	local objects = #overlay:GetDescendants() + #moving:GetDescendants()
	local images = count_class(overlay, "ImageLabel") + count_class(moving, "ImageLabel")
	local strokes = count_class(overlay, "UIStroke") + count_class(moving, "UIStroke")
	print(("    %s%d structures, %d shapes, %d GUI objects (%d images, %d outlines), %d wall pieces, %d towers"):format(tag, st.groups, st.shapes, objects, images, strokes, st.runs, st.towers))
	local b = Layer.BUDGET
	expect(objects <= b.groups * Plan.MAX_INSTANCES + b.wall_runs * 4 + b.wall_towers * 4 + 12, tag .. "GUI objects within the phone budget")
	if with_atlas then
		expect(images > 40 and st.sprites == 1, tag .. "the things are images from the atlas (" .. images .. ")")
		local tinted, plain, wrong_img = 0, 0, 0
		for _, d in overlay:GetDescendants() do
			if d.ClassName == "ImageLabel" then
				if d.Image ~= "rbxassetid://1234567" then
					wrong_img += 1
				end
				if d.ImageColor3 == roblox.Color3.new(1, 1, 1) then
					plain += 1
				else
					tinted += 1
				end
			end
		end
		expect(wrong_img == 0 and tinted > 0 and plain > 0, ("%sowner-tinted sprites (%d) and own-colour ones (%d), all from the atlas"):format(tag, tinted, plain))
	else
		expect(images == 0 and strokes > 40 and st.sprites == 0, tag .. "outlined Frames stand in (" .. strokes .. " outlines)")
	end
	local w0, b0 = runs_by_style()
	expect(w0 > 0 and b0 == 0, tag .. ("the post walls its enemy border (%d pieces)"):format(w0))
	expect(st.towers > 0 and st.towers <= w0 + 1, tag .. ("towers on the wall's joints (%d)"):format(st.towers))
	local edge_ok, thick_ok = true, true
	for _, piece in layer._wall_live do
		local r = piece.run
		if r.horiz or r.edge ~= 100 or r.owner ~= 1 then
			edge_ok = false
		end
		if piece.w < 6 or not piece.stroke.Enabled or not piece.top.Visible then
			thick_ok = false
		end
	end
	expect(edge_ok, tag .. "the walls stand on the border column, on the post owner's side")
	expect(thick_ok, tag .. "a wall is thick (0.9 tiles), outlined, with merlons at the normal zoom")
	-- (perf round 6) a pinch within ZOOM_STEP rescales the pan frames (no group, wall or tower written);
	-- the frame the zoom stops lays out at the zoom itself
	do
		local function snap()
			local out = {}
			for sid, g in layer._groups do
				out["g" .. sid] = { g.x, g.y, g.size }
			end
			for key, w in layer._wall_live do
				out["w" .. key] = { w.x, w.y, w.w, w.h }
			end
			for key, t in layer._tower_live do
				out["t" .. key] = { t.x, t.y, t.w, t.h }
			end
			return out
		end
		local function same(a, b)
			for key, v in a do
				local u = b[key]
				if u == nil or u[1] ~= v[1] or u[2] ~= v[2] or u[3] ~= v[3] or u[4] ~= v[4] then
					return false
				end
			end
			for key in b do
				if a[key] == nil then
					return false
				end
			end
			return true
		end
		local s0 = cam.scale
		local before = snap()
		cam.scale = s0 * 1.1
		frames(1)
		cam.scale = s0 * 1.12
		frames(1)
		expect(
			-- (UIScale.Scale is a float32)
			same(before, snap()) and math.abs(layer._scaler.Scale - 1.12) < 1e-6 and math.abs(layer._ascaler.Scale - 1.12) < 1e-6,
			tag .. "a pinch within a step writes no group, wall or tower: the pan frames' UIScale takes it"
		)
		frames(1)
		local s = cam.scale
		local rest_ok = layer._scaler.Scale == 1 and layer._ascaler.Scale == 1
		for sid, g in layer._groups do
			local t = state.structures[sid].tile
			-- (k_lin 1: px per full-size tile = the scale)
			if g.x ~= (t % W + 0.5) * s or g.y ~= (t // W + 0.5) * s or g.size ~= 2 * Plan.R_GROUP * s then
				rest_ok = false
			end
		end
		expect(rest_ok, tag .. "the zoom stopped: UIScale 1, every group laid out at the zoom itself")
		cam.scale = s0
		frames(2)
		expect(same(before, snap()) and layer._scaler.Scale == 1, tag .. "back at the first zoom: the same picture")
	end
	-- the squad marches, the smoke rises
	local g = layer._groups[barracks]
	local a = g.anim
	expect(a ~= nil and a.kind == "march" and #Plan.anim_items(a.plan) == 8, tag .. "the barracks' squad (8 at level 4)")
	local p0 = a.frame.Position
	local seen_x, seen_pose = {}, {}
	for _ = 1, 40 do
		frames(1, 0.1)
		seen_x[a.frame.Position.X.Offset] = true
		if with_atlas then
			seen_pose[a.shapes[1].f.ImageRectOffset.X] = true
		end
	end
	local xs = 0
	for _ in seen_x do
		xs += 1
	end
	expect(xs >= 8, tag .. ("the squad marches to and fro (%d places in 4 s)"):format(xs))
	if with_atlas then
		local poses = 0
		for _ in seen_pose do
			poses += 1
		end
		expect(poses == 2, tag .. "the soldiers step: two poses swap")
	end
	local sm = layer._groups[factory].anim
	expect(sm ~= nil and sm.kind == "smoke", tag .. "the factory smokes")
	expect(layer:stats().anims >= 2, tag .. "the barracks and the factory animate (" .. layer:stats().anims .. ")")
	-- built: dressed
	state.render_tick = 501
	frames(3)
	expect(layer._groups[building] ~= nil, tag .. "dressed once built (no event comes for it)")
	-- allies: bridges
	allies = true
	state.alliance_changed:Fire(1, 2, true)
	frames(2)
	local w1, b1 = runs_by_style()
	expect(w1 == 0 and b1 > 0 and layer:stats().towers == 0, tag .. ("allied, the walls open into bridges, no towers (%d)"):format(b1))
	local across = true
	for _, piece in layer._wall_live do
		-- (a column border: the deck lies across it, east-west)
		if piece.w <= piece.h then
			across = false
		end
	end
	expect(across, tag .. "a bridge's deck crosses the border")
	allies = false
	state.alliance_changed:Fire(1, 2, false)
	frames(2)
	local w2 = runs_by_style()
	expect(w2 == w0, tag .. "the alliance broken, the walls are back")
	-- a strip of the border changes hands: the walls follow it
	local changed = {}
	for y = 50, 70 do
		for x = 98, 99 do
			buffer.writei32(owners, (y * W + x) * 4, 2)
			table.insert(changed, (y * W + x) * 1024 + 2)
		end
	end
	state.tiles_changed:Fire(changed, {})
	frames(2)
	local moved = false
	for _, piece in layer._wall_live do
		if not piece.run.horiz and piece.run.edge == 98 then
			moved = true
		end
	end
	expect(moved, tag .. "land taken, the wall moves to the new border")
	-- a level up: more houses
	local before = layer._groups[city].used
	state.structures[city].level = 5
	layer:on_structure_leveled(city)
	frames(2)
	expect(layer._groups[city].used > before, tag .. ("a city levelled up shows more houses (%d -> %d)"):format(before, layer._groups[city].used))
	-- a missile shot (structure_leveled with nothing changed) lays nothing out again
	layer._dirty = false
	layer:on_structure_leveled(city)
	expect(layer._dirty == false, tag .. "a SAM shot's event changes nothing")
	-- captured: the new owner's colours
	local pal_before = layer._groups[city].pal
	state.structures[city].owner = 2
	layer:on_structure_changed(city, 1)
	frames(3)
	expect(layer._groups[city].pal ~= pal_before, tag .. "a captured city takes its new owner's colours")
	-- the post destroyed: its walls go
	layer:on_structure_removed(post)
	state.structures[post] = nil
	frames(2)
	expect(layer:stats().runs == 0 and next(layer._wall_live) == nil and next(layer._tower_live) == nil, tag .. "the post gone, its walls and towers go")
	-- a pan within the slack moves the pan frames only
	local lay_x = layer._lay_x
	cam.cu += 3 / cam.scale
	frames(1)
	expect(layer._lay_x == lay_x, tag .. "a small pan lays nothing out again")
	-- nearer: Pixelated sprites; farther: smooth (Pixelated shrinking would drop rows)
	if with_atlas then
		cam.scale = 16
		frames(2)
		local mode_near = layer._groups[barracks].resample
		cam.scale = 4
		frames(2)
		local gb = layer._groups[barracks]
		local smooth_all = true
		for _, sh in gb.shapes do
			if sh.is_img and sh.f.ResampleMode ~= roblox.Enum.ResamplerMode.Default then
				smooth_all = false
			end
		end
		expect(mode_near == roblox.Enum.ResamplerMode.Pixelated and smooth_all, tag .. "crisp pixels near, smooth when shrunk")
		cam.scale = 7.5
		frames(2)
	end
	-- zoomed out: the dressing goes (released), the walls stay a little longer
	cam.scale = 2
	frames(1)
	expect(not layer._decor_root.Visible and layer:stats().groups == 0 and layer._wall_root.Visible and not layer._tower_root.Visible, tag .. "zoomed out the dressing and the towers go, the walls stay")
	cam.scale = 1
	frames(1)
	expect(not layer._wall_root.Visible, tag .. "farther out the walls go too")
	cam.scale = 7.5
	frames(10)
	-- (the building one finished, the post gone)
	expect(layer:stats().groups == eligible, tag .. ("zoomed back in, dressed again from the pools (%d)"):format(layer:stats().groups))
	-- a new snapshot (another match on the map)
	state.snapshot_loaded:Fire()
	frames(10)
	expect(layer:stats().groups == eligible, tag .. "a snapshot reloads it")
	layer:unbind()
	expect(layer:stats().groups == 0, tag .. "unbound, nothing drawn")
	layer:destroy()
	expect(overlay:FindFirstChild("StructureDecor") == nil, tag .. "destroyed")
	FrameClock.film = nil
end

run_layer("frames")
run_layer("atlas")

print(("%d/%d passed"):format(total - fails, total))
if fails > 0 then
	print(("%d failed"):format(fails))
end
