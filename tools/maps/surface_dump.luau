--!nocheck
-- The map looks as the game paints them, for tools/maps/style_preview.py (its pictures use a real
-- match's borders, and --check compares its painter with the game's).
--
--   .bin/lune.exe run tools/maps/surface_dump.luau match [ticks] [seed]
--       a bot match on the World map (40 bots, `ticks` ticks, 1500 = about 2.5 minutes):
--       build/map_dump/owner.bin (i32 owner per tile), owners.txt ("id r g b tiles" lines)
--   .bin/lune.exe run tools/maps/surface_dump.luau paint <theme> [...]
--       that match painted by Map/MapSurface in each theme (Data/MapThemes):
--       build/map_dump/<theme>.rgba (RGBA8 per tile, W x H, the image the game uploads)
local roblox = require("../../tests/prelude");
(getfenv() :: any).Instance = (roblox :: any).Instance;
(getfenv() :: any).Enum = (roblox :: any).Enum;
(getfenv() :: any).task = require("@lune/task");
(getfenv() :: any).warn = function() end -- (no EditableImage here)
local fs = require("@lune/fs")
local process = require("@lune/process")
local WorldMap = require("../../src/shared/Core/WorldMap")

local OUT = "build/map_dump"
local map = WorldMap.get("world")
local args = process.args
if not fs.isDir(OUT) then
	fs.writeDir(OUT)
end

if args[1] == "match" then
	local Sim = require("../../src/shared/Core/Sim")
	local GameState = require("../../src/shared/Core/GameState")
	local ticks = tonumber(args[2]) or 1500
	local sim = Sim.new(map, { seed = tonumber(args[3]) or 5, difficulty = 1, max_humans = 64, time_limit_s = 0, spawn_ticks = 100 })
	sim:add_bot_players(40)
	local state = GameState.new()
	state:load_snapshot(sim:snapshot())
	for _ = 1, ticks do
		state:apply_delta(sim:step())
	end
	fs.writeFile(OUT .. "/owner.bin", buffer.tostring(state.owner))
	local lines = {}
	for id, o in state.owners do
		if id > 0 and typeof(o.color) == "Color3" then
			local c = o.color
			table.insert(lines, string.format("%d %d %d %d %d", id, math.floor(c.R * 255 + 0.5), math.floor(c.G * 255 + 0.5), math.floor(c.B * 255 + 0.5), tonumber(o.tiles) or 0))
		end
	end
	fs.writeFile(OUT .. "/owners.txt", table.concat(lines, "\n"))
	print(("match: %d owners after %d ticks -> %s"):format(#lines, ticks, OUT))
elseif args[1] == "paint" then
	local MapStyle = require("../../src/client/Map/MapStyle")
	local MapSurface = require("../../src/client/Map/MapSurface")
	local own = buffer.fromstring(fs.readFile(OUT .. "/owner.bin"))
	local owners = {}
	for line in string.gmatch(fs.readFile(OUT .. "/owners.txt"), "[^\n]+") do
		local id, r, g, b, n = string.match(line, "(%d+) (%d+) (%d+) (%d+) (%d+)")
		owners[tonumber(id)] = { color = Color3.fromRGB(tonumber(r), tonumber(g), tonumber(b)), tiles = tonumber(n) }
	end
	local state = {
		owner = own,
		flags = buffer.create(map.N),
		owners = owners,
		alliances = {},
		cosmetics = {},
		fallout_count = 0,
		are_allies = function()
			return false
		end,
	}
	for k = 2, #args do
		MapStyle.set_active(args[k])
		local s = MapSurface.new(nil)
		s:set_map(map)
		s:bind(state)
		while s._rebuild_active do
			s:step()
		end
		fs.writeFile(OUT .. "/" .. args[k] .. ".rgba", buffer.tostring(s.comp))
		print("painted", args[k])
	end
else
	print("usage: surface_dump.luau match [ticks] [seed] | paint <theme> [...]")
end
