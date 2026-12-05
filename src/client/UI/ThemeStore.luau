--!nonstrict
-- This fork's map themes (Data/MapThemes), the money side: which of them this player owns, Roblox's
-- price of each, and the purchase prompt.
--
-- A paid theme is a game pass: bought once, kept for good. Roblox is the record: the game saves
-- nothing about it, and nothing here touches the server (a theme changes one player's own screen;
-- a client that lies about owning one only repaints its own map). What IS saved is the player's
-- choice (the [ui] setting MapThemes.SETTING), and UIRoot shows it only once owns() says yes.
--
--   ThemeStore.owns(id)        free, or Roblox said this player has the pass (or just bought it)
--   ThemeStore.known(id)       Roblox has answered for it (a free theme: always)
--   ThemeStore.for_sale(id)    its pass exists (MapThemes `pass` ~= 0)
--   ThemeStore.robux(id)       Roblox's price for this player, or the set one until it answers
--   ThemeStore.refresh()       ask Roblox about every paid theme not yet answered
--   ThemeStore.when_known(id, fn)   fn(owned) once Roblox has answered (at once when it has)
--   ThemeStore.buy(id)         Roblox's purchase prompt
--   ThemeStore.changed         Signal(): an answer or a price arrived
--   ThemeStore.bought          Signal(id): the prompt ended in a purchase
--
-- Studio only: the local player's attribute "MapThemesOwned" (true: owns every theme, false: owns
-- none but the free one) stands in for Roblox's answer, to see each state of the window.
local UITheme = require("./UITheme")
local Signal = UITheme.core("Signal")

local IS_ROBLOX = typeof(game) == "Instance"
local MapThemes: any = if IS_ROBLOX
	then require((game :: any):GetService("ReplicatedStorage"):WaitForChild("Airfront").Data.MapThemes)
	else (require :: any)("../../shared/Data/MapThemes")

local ThemeStore = {}

ThemeStore.changed = Signal.new()
ThemeStore.bought = Signal.new()
--- Roblox is asked again this long after a request that failed, ASK_TRIES times in all.
ThemeStore.RETRY_S = 6
ThemeStore.ASK_TRIES = 4
ThemeStore.DEV_ATTRIBUTE = "MapThemesOwned"

--- theme id -> Roblox's answer (nil: not answered)
local owned: { [string]: boolean } = {}
local asking: { [string]: boolean } = {}
local price: { [string]: number } = {}
local hooked = false

local function local_player(): any
	return if IS_ROBLOX then (game :: any):GetService("Players").LocalPlayer else nil
end

--- Studio's stand-in for Roblox's answer (nil: none).
local function dev_answer(): boolean?
	if not IS_ROBLOX or not (game :: any):GetService("RunService"):IsStudio() then
		return nil
	end
	local lp = local_player()
	local v = if lp ~= nil then lp:GetAttribute(ThemeStore.DEV_ATTRIBUTE) else nil
	return if type(v) == "boolean" then v else nil
end

function ThemeStore.for_sale(id: any): boolean
	local t = MapThemes.THEMES[id]
	return t ~= nil and t.robux > 0 and (tonumber(t.pass) or 0) ~= 0
end

function ThemeStore.known(id: any): boolean
	local t = MapThemes.THEMES[id]
	if t == nil then
		return false
	end
	return t.robux <= 0 or dev_answer() ~= nil or owned[id] ~= nil or not ThemeStore.for_sale(id)
end

function ThemeStore.owns(id: any): boolean
	local t = MapThemes.THEMES[id]
	if t == nil then
		return false
	end
	if t.robux <= 0 then
		return true
	end
	local dev = dev_answer()
	if dev ~= nil then
		return dev
	end
	return owned[id] == true
end

function ThemeStore.robux(id: any): number
	local t = MapThemes.THEMES[id]
	return price[id] or (if t ~= nil then t.robux else 0)
end

--- Roblox's answer for theme `id` is `has` (the purchase prompt; tests).
function ThemeStore.set_owned(id: string, has: boolean)
	if owned[id] ~= has then
		owned[id] = has
		ThemeStore.changed:Fire()
	end
end

local function hook()
	if hooked or not IS_ROBLOX then
		return
	end
	hooked = true
	local mps = (game :: any):GetService("MarketplaceService")
	mps.PromptGamePassPurchaseFinished:Connect(function(player: any, pass_id: number, purchased: boolean)
		if player ~= local_player() or not purchased then
			return
		end
		-- (UserOwnsGamePassAsync keeps answering "no" for the rest of the session: this is the record)
		for _, id in MapThemes.ORDER do
			if MapThemes.THEMES[id].pass == pass_id then
				ThemeStore.set_owned(id, true)
				ThemeStore.bought:Fire(id)
			end
		end
	end)
	local lp = local_player()
	if lp ~= nil and (game :: any):GetService("RunService"):IsStudio() then
		lp:GetAttributeChangedSignal(ThemeStore.DEV_ATTRIBUTE):Connect(function()
			ThemeStore.changed:Fire()
		end)
	end
end

local function ask(id: string)
	local t = MapThemes.THEMES[id]
	local lp = local_player()
	if lp == nil or asking[id] then
		return
	end
	asking[id] = true
	task.spawn(function()
		local mps = (game :: any):GetService("MarketplaceService")
		for try = 1, ThemeStore.ASK_TRIES do
			local ok, has = pcall(function()
				return mps:UserOwnsGamePassAsync(lp.UserId, t.pass)
			end)
			if ok then
				if owned[id] ~= true then -- (a purchase made meanwhile stands)
					owned[id] = has == true
				end
				break
			end
			if try < ThemeStore.ASK_TRIES then
				task.wait(ThemeStore.RETRY_S)
			end
		end
		local ok2, info = pcall(function()
			return mps:GetProductInfo(t.pass, Enum.InfoType.GamePass)
		end)
		if ok2 and type(info) == "table" and type(info.PriceInRobux) == "number" then
			price[id] = info.PriceInRobux
		end
		asking[id] = false
		ThemeStore.changed:Fire()
	end)
end

function ThemeStore.refresh()
	if not IS_ROBLOX then
		return
	end
	hook()
	for _, id in MapThemes.ORDER do
		if ThemeStore.for_sale(id) and owned[id] == nil then
			ask(id)
		end
	end
end

function ThemeStore.when_known(id: any, fn: (boolean) -> ())
	if ThemeStore.known(id) then
		fn(ThemeStore.owns(id))
		return
	end
	local conn: any
	conn = ThemeStore.changed:Connect(function()
		if ThemeStore.known(id) then
			conn:Disconnect()
			fn(ThemeStore.owns(id))
		end
	end)
	ThemeStore.refresh()
end

--- Opens Roblox's purchase prompt for theme `id` (false: it has no pass to sell).
function ThemeStore.buy(id: any): boolean
	if not IS_ROBLOX or not ThemeStore.for_sale(id) then
		return false
	end
	hook()
	local lp = local_player()
	if lp == nil then
		return false
	end
	local ok = pcall(function()
		(game :: any):GetService("MarketplaceService"):PromptGamePassPurchase(lp, MapThemes.THEMES[id].pass)
	end)
	return ok
end

return ThemeStore
