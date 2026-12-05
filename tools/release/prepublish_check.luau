-- Pre-publish check for Conquer Every Country. Paste into Studio's Command Bar (Edit mode, the place
-- open, AFTER the last tools/sync.py) and press Enter. It prints what would hurt a live server.
-- With FIX = true it also removes the dev attributes and the Dev folders (they are inert without the
-- attributes, but nobody needs them live). Nothing else is changed. Then File > Publish.
local FIX = false

local problems, notes = {}, {}
local function bad(s)
	table.insert(problems, s)
end
local function note(s)
	table.insert(notes, s)
end

-- 1. dev switches on the workspace (AF_DIAG opens the dev commands; AF_DEV replaces the game with a harness)
for name, value in workspace:GetAttributes() do
	if string.sub(name, 1, 3) == "AF_" or string.sub(name, 1, 3) == "af_" then
		bad("workspace attribute " .. name .. " = " .. tostring(value))
		if FIX then
			workspace:SetAttribute(name, nil)
		end
	end
end

-- 2. the Dev folders (tools/sync.py copies them; release.project.json leaves them out)
local SSS = game:GetService("ServerScriptService")
local SPS = game:GetService("StarterPlayer"):FindFirstChild("StarterPlayerScripts")
local server = SSS:FindFirstChild("AirfrontServer")
local client = SPS and SPS:FindFirstChild("AirfrontClient")
for _, root in { server, client } do
	local dev = root and root:FindFirstChild("Dev")
	if dev then
		note("Dev folder in " .. root:GetFullName() .. " (" .. #dev:GetChildren() .. " modules)")
		if FIX then
			dev:Destroy()
		end
	end
end
if server == nil or client == nil then
	bad("AirfrontServer / AirfrontClient missing: sync first")
end

-- 3. ids and switches that must stay off in this fork
local RS = game:GetService("ReplicatedStorage")
local ok, err = pcall(function()
	local Data = RS.Airfront.Data
	local Staging = require(Data.Staging)
	if Staging.UNIVERSE ~= 0 then
		bad("Data/Staging.UNIVERSE is " .. tostring(Staging.UNIVERSE) .. " (upstream's?)")
	end
	local Sub = require(Data.Subscription)
	if Sub.ID ~= "" then
		note("Data/Subscription.ID = " .. Sub.ID .. ": make sure it is OUR subscription")
	end
	local Products = require(Data.Products)
	local zero = 0
	for key, p in Products do
		if p.id == 0 and not p.shop_flag and not p.shop_set then
			bad("product " .. key .. " has id 0 (its offer hides)")
		elseif p.id == 0 then
			zero += 1
		end
	end
	note(zero .. " shop products with id 0 (the Halloween set: hidden)")
	local MapThemes = require(Data.MapThemes)
	for id, t in MapThemes.THEMES or {} do
		if t.pass == 0 and id ~= "sunny" then
			bad("map theme " .. id .. " has pass 0")
		end
	end
	if server then
		local LobbyHttp = require(server.Lobbies.LobbyHttp)
		if LobbyHttp.ENABLED or LobbyHttp.BASE_URL ~= "" then
			bad("LobbyHttp is on / has a URL: that is upstream's server")
		end
		-- (upstream's gitignored src/server/Lobbies/Secret.luau: the lobby service's key; ServerMain:34)
		if server.Lobbies:FindFirstChild("Secret") then
			bad("Lobbies.Secret exists: a lobby-service key must not ship in this fork")
		end
	end
end)
if not ok then
	bad("could not read the data modules: " .. tostring(err))
end

-- 4. the place itself
if game.GameId ~= 10773823004 then
	note("GameId is " .. tostring(game.GameId) .. " (expected 10773823004: is this the right place?)")
end
if game:GetService("Players").CharacterAutoLoads then
	bad("Players.CharacterAutoLoads is true (the game has no characters)")
end
if RS:FindFirstChild("StoryCast") then
	note("ReplicatedStorage.StoryCast is saved in the place: CastRigs reuses saved models and skips building them, so a CastLooks change would not show; delete it")
end

print(string.rep("-", 60))
for _, s in notes do
	print("note: " .. s)
end
if #problems == 0 then
	print("PRE-PUBLISH: nothing blocking" .. (if FIX then " (fixes applied)" else ""))
else
	for _, s in problems do
		warn("PROBLEM: " .. s)
	end
	print(string.format("PRE-PUBLISH: %d problem(s)%s", #problems, if FIX then " (attributes / Dev removed where listed)" else ""))
end
