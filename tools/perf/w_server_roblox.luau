--!nocheck
-- The public-match server bench (tools/perf/w_server_bench.luau) on Roblox's own Luau (round 8, agent
-- W): run it in a Studio playtest's SERVER (execute_luau, datamodel "Server"). It starts in the
-- background and leaves its report in workspace attribute "w_bench" (read it a few minutes later):
-- one MatchServer, a real World match, 1 fake human peer + 49 bot players (the lobby fill), one tick
-- a frame, per minute the step p50 / p99 / max, the Sim's share, encode, and the delta bytes per
-- client per second. Set workspace attribute "w_bench_minutes" first to change the length (default 6).
local RS = game:GetService("ReplicatedStorage")
local Air = RS:WaitForChild("Airfront")
local server_root = game:GetService("ServerScriptService"):WaitForChild("AirfrontServer")
local MatchServer = require(server_root:WaitForChild("MatchServer"))
local Protocol = require(Air.Net.Protocol)
local Sim = require(Air.Core.Sim)
local WorldMap = require(Air.Core.WorldMap)

local minutes = tonumber(workspace:GetAttribute("w_bench_minutes")) or 6
local fmt = string.format
workspace:SetAttribute("w_bench", "starting")

task.spawn(function()
	local now = 0
	local peer = { id = 1 }
	local bytes = { DELTA = 0, LOBBY = 0 }
	local srv = MatchServer.new({
		make_sim = function(config)
			return Sim.new(WorldMap.get(config.map_id), config)
		end,
		send = function(_, op, a)
			if op == Protocol.OP.DELTA then
				bytes.DELTA += buffer.len(a)
			elseif op == Protocol.OP.LOBBY then
				bytes.LOBBY += 1
			end
		end,
		peers = function()
			return { peer }
		end,
		now_ms = function()
			return now
		end,
		seed = function()
			return 5
		end,
		lobby = {
			countdown = function()
				return 0
			end,
			info = function()
				return { map_id = "world", max = 50, mode = "ffa" }
			end,
			on_start = function(h)
				return 50 - h
			end,
			bot_names = function(n)
				local out = {}
				for i = 1, n do
					out[i] = "Bot" .. i
				end
				return out
			end,
			on_over = function() end,
		},
	})
	srv:on_client(peer, { uid = "1", name = "Bench" }, Protocol.OP.JOIN)
	local guard = 0
	while srv:stage() ~= "spawn" and srv:stage() ~= "playing" do
		now += 16
		srv:process(0.016)
		guard += 1
		if guard % 4 == 0 then
			task.wait()
		end
		if guard > 20000 then
			workspace:SetAttribute("w_bench", "the match never started: " .. srv:stage())
			return
		end
	end
	local lines = { fmt("W roblox: world, 1 peer + 49 bot players, %d owners", srv:sim().owner_total) }
	local list, sims = {}, {}
	local function pct(t, p)
		local s = table.clone(t)
		table.sort(s)
		return s[math.max(1, math.floor(#s * p + 0.5))] or 0
	end
	for tick = 1, minutes * 600 do
		local st0 = srv.stats.step_ms_total
		local t = os.clock()
		now += 100
		srv:process(0.1)
		table.insert(list, (os.clock() - t) * 1000)
		table.insert(sims, srv.stats.step_ms_total - st0)
		if tick % 600 == 0 then
			local s = 0
			for _, x in sims do
				s += x
			end
			table.insert(
				lines,
				fmt(
					"W %d | step p50 %.2f p99 %.2f max %.2f ms | sim avg %.2f | delta %.0f B/s per client",
					tick // 600,
					pct(list, 0.5),
					pct(list, 0.99),
					pct(list, 1.0),
					s / #sims,
					bytes.DELTA / 60
				)
			)
			workspace:SetAttribute("w_bench", table.concat(lines, "\n"))
			table.clear(list)
			table.clear(sims)
			bytes.DELTA = 0
		end
		if srv:sim() == nil then
			break
		end
		task.wait()
	end
	table.insert(lines, "W done")
	workspace:SetAttribute("w_bench", table.concat(lines, "\n"))
end)
return "started"
