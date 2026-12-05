--!strict
-- The Arsenal: units and boosters a player unlocks for good (2026-10-04: units like Artillery and
-- special nukes, unlocked either by grinding Stars in game or by buying them with Robux — the same model
-- as Pixel Conquest's extra-buildings passes, with its prices).
--
--   stars    the price in Stars, the currency earned by playing (Data/Stars); nil: Robux only
--   product  the developer product that unlocks it for Robux (Data/Products; its `robux` is the
--            price shown until Roblox answers with the real one)
--   bonus    Stars paid once with the unlock, however it was bought
--   bit      the Defs.UNLOCK bit the Sim checks (0: the Sim doesn't care — 2x Stars)
--   campaign (round 5) a campaign reward: the mission whose first win gives it (`stars` nil, no
--            product). Earned from the progress record ({ [mission id] = stars }, campaign_bits)
--
-- An unlock is saved on the player's record (server/Purchases: `unlocks`), by ProcessReceipt for a
-- Robux purchase or by Purchases.buy_unlock for Stars. The rules and numbers of each unit are the
-- Sim's (Core/Rules "The Arsenal", Core/SimArsenal); the copy here only describes them.
local IS_ROBLOX = typeof(game) == "Instance"
local Defs: any = if IS_ROBLOX
	then require((game :: any):GetService("ReplicatedStorage"):WaitForChild("Airfront").Core.Defs)
	else require("../Core/Defs")

local Arsenal = {}

export type Item = {
	key: string,
	title: string,
	--- "structure" (built on your land), "nuke" (launched from a silo), "strike" (fired from its
	--- structure, or from the sky), "call" (an order), "boost" (always on)
	kind: string,
	icon: string,
	tagline: string,
	blurb: string,
	perks: { string },
	--- the shop's one sentence: what it does, in plain words (2026-10-24: the Arsenal UI was too
	--- confusing and had to be simpler)
	plain: string,
	--- the shop's two short facts
	facts: { string },
	stars: number?,
	product: string,
	bonus: number?,
	bit: number,
	--- the build / launch kinds it opens in a match (UIRules kinds)
	opens: { string },
	--- card colours (top, bottom), 0xRRGGBB
	color: { number },
	--- a campaign reward's mission (m03 / m07 / m10), nil for the rest
	campaign: string?,
}

--- In shop order: cheapest in Stars first, the Robux-only boosters last.
Arsenal.ITEMS = {
	{
		key = "mega",
		title = "Mega Nuke",
		kind = "nuke",
		icon = "mega",
		tagline = "4x the blast of an Atom Bomb",
		blurb = "A warhead with twice an Atom Bomb's radius: four times the ground, gone. Launches from your Missile Silos.",
		perks = { "4X BLAST AREA", "2.5M GOLD A LAUNCH" },
		plain = "A nuke that blows up 4 times the area of an Atom Bomb. Launch it from your Missile Silos.",
		facts = { "4x blast", "Launch from silos" },
		stars = 20000,
		product = "unlock_mega",
		bit = Defs.UNLOCK.mega,
		opens = { "mega" },
		color = { 0xE2483A, 0x7A1420 },
	},
	-- (round 5, agent N: paratroopers, EMP and the orbital laser in the shop)
	{
		key = "paratroopers",
		title = "Paratroopers",
		kind = "call",
		icon = "paratroopers",
		tagline = "Drop troops behind enemy lines",
		blurb = "A quarter of your troops at home jump onto land up to 100 tiles from yours, even across the sea. They take a pocket of land and attack from it. 250K gold a drop, ready again in 45 seconds.",
		perks = { "CROSSES THE SEA", "25% OF YOUR TROOPS" },
		plain = "Drop a quarter of your troops onto land up to 100 tiles away, even across the sea.",
		facts = { "100-tile drop", "Crosses the sea" },
		stars = 30000,
		product = "unlock_paratroopers",
		bit = Defs.UNLOCK.paratroopers,
		opens = { "paratroopers" },
		color = { 0x7DBE3C, 0x2F5A12 },
	},
	{
		key = "scatter",
		title = "Scattershot",
		kind = "nuke",
		icon = "scatter",
		tagline = "A nuke that brings 4 to 6 warheads",
		blurb = "An Atom Bomb with 4 to 6 extra warheads that come down all around it. One SAM can't stop them all.",
		perks = { "4-6 EXTRA WARHEADS", "BEATS A LONE SAM" },
		plain = "One nuke that splits into 4 to 6 warheads. A single SAM can't stop them all.",
		facts = { "4-6 warheads", "Beats SAMs" },
		stars = 40000,
		product = "unlock_scatter",
		bit = Defs.UNLOCK.scatter,
		opens = { "scatter" },
		color = { 0xF08A24, 0x8A3A0C },
	},
	{
		key = "reinforce",
		title = "Reinforcements",
		kind = "call",
		icon = "reinforce",
		tagline = "Troops for gold, on call",
		blurb = "Call in a fifth of your troop cap at once for 100K gold. Ready again every 30 seconds.",
		perks = { "+20% ARMY AT ONCE", "EVERY 30 SECONDS" },
		plain = "Pay gold to get 20% more troops at once. Ready again every 30 seconds.",
		facts = { "+20% troops", "Every 30 s" },
		stars = 40000,
		product = "unlock_reinforce",
		bit = Defs.UNLOCK.reinforce,
		opens = { "reinforce" },
		color = { 0x35B86B, 0x0E5A34 },
	},
	{
		key = "emp",
		title = "EMP",
		kind = "nuke",
		icon = "emp",
		tagline = "Shuts down enemy buildings for 45 s",
		blurb = "A pulse launched from your Missile Silos. Enemy buildings in a 50-tile circle stop working for 45 seconds: no gold, no defense, no SAMs, no launches. Cities are not hit. 1.5M gold a launch.",
		perks = { "50-TILE BLACKOUT", "45 SECONDS DARK" },
		plain = "Turn off enemy buildings in a big circle for 45 seconds: no gold, no defense, no SAMs.",
		facts = { "45 s blackout", "Launch from silos" },
		stars = 45000,
		product = "unlock_emp",
		bit = Defs.UNLOCK.emp,
		opens = { "emp" },
		color = { 0x3FD6E8, 0x0F4F7A },
	},
	{
		key = "artillery",
		title = "Artillery",
		kind = "structure",
		icon = "artillery",
		tagline = "Shells every enemy in range",
		blurb = "A battery that fires on its own at every enemy within 45 tiles: their troops, and the structures it can reach.",
		perks = { "FIRES ON ITS OWN", "+5,000 STARS" },
		plain = "Build cannons that fire by themselves at every enemy within 45 tiles.",
		facts = { "Fires by itself", "+5,000 free Stars" },
		stars = 50000,
		product = "unlock_artillery",
		bonus = 5000,
		bit = Defs.UNLOCK.artillery,
		opens = { "artillery" },
		color = { 0x4C8DF0, 0x1A3A8A },
	},
	{
		key = "orbital",
		title = "Orbital Laser",
		kind = "strike",
		icon = "orbital",
		tagline = "A laser from space burns enemy land",
		blurb = "Aim anywhere on the map. After a 2-second charge a laser from orbit burns a 14-tile circle of enemy land back to empty land and wrecks every building in it. No SAM can stop it. 1.5M gold, ready again in 90 seconds.",
		perks = { "ANYWHERE ON THE MAP", "NO SAM CAN STOP IT" },
		plain = "Burn a circle of enemy land anywhere on the map back to empty land. Nothing can stop it.",
		facts = { "Hits anywhere", "Unstoppable" },
		stars = 60000,
		product = "unlock_orbital",
		bit = Defs.UNLOCK.orbital,
		opens = { "orbital" },
		color = { 0xFF5A3C, 0x6A1030 },
	},
	{
		key = "airfield",
		title = "Air Strike",
		kind = "structure",
		icon = "airfield",
		-- (2026-10-12: the tagline says this unlock is what lets you build Airfields)
		tagline = "Build Airfields that bomb 156 tiles away",
		blurb = "Build Airfields and call air strikes: a 15-tile carpet that kills troops and wrecks structures. No SAM can stop one. Rearms in 30 seconds.",
		perks = { "BUILD AIRFIELDS", "+5,000 STARS" },
		plain = "Build airfields and bomb anything up to 156 tiles away. SAMs can't stop it.",
		facts = { "156-tile range", "+5,000 free Stars" },
		stars = 200000,
		product = "unlock_airfield",
		bonus = 5000,
		bit = Defs.UNLOCK.airfield,
		opens = { "airfield", "airstrike" },
		color = { 0x2FB7C9, 0x0D5670 },
	},
	{
		key = "railgun",
		title = "Railgun",
		kind = "structure",
		icon = "railgun",
		tagline = "Snipe anything, anywhere on the map",
		blurb = "No range limit. One slug takes a level off every structure it hits and razes the small ones. Nothing intercepts it. Reloads in 25 seconds.",
		perks = { "NO RANGE LIMIT", "CAN'T BE INTERCEPTED" },
		plain = "Hit any building anywhere on the map. Nothing can stop the shot.",
		facts = { "No range limit", "Unstoppable" },
		stars = 500000,
		product = "unlock_railgun",
		bit = Defs.UNLOCK.railgun,
		opens = { "railgun", "slug" },
		color = { 0xA35BFF, 0x3D1A8A },
	},
	-- (round 5, agent N) campaign rewards: never sold; the first win of their mission gives them
	{
		key = "fortress",
		title = "Fortress",
		kind = "structure",
		icon = "fortress",
		tagline = "A super defense post",
		blurb = "Guards 50 tiles around it (a Defense Post guards 30). Attackers there lose twice what a Defense Post makes them lose, and move slower. Earned by finishing Act I of the campaign.",
		perks = { "50-TILE GUARD", "2X A DEFENSE POST" },
		plain = "A giant defense post: it guards a bigger area and attackers lose twice as many troops.",
		facts = { "50-tile guard", "Campaign reward" },
		product = "",
		bit = Defs.UNLOCK.fortress,
		opens = { "fortress" },
		campaign = "m03",
		color = { 0x9AA4B5, 0x3A4252 },
	},
	{
		key = "commandos",
		title = "Commandos",
		kind = "call",
		icon = "commandos",
		tagline = "Your next attack hits twice as hard",
		blurb = "Call them for 300K gold, then attack a country within 60 seconds: for 30 seconds that attack fights as if it had twice the troops. Ready again in 90 seconds. Earned by finishing Act II of the campaign.",
		perks = { "2X ATTACK POWER", "HALF THE LOSSES" },
		plain = "Your next attack on a country fights as if it had twice the troops.",
		facts = { "2x attack", "Campaign reward" },
		product = "",
		bit = Defs.UNLOCK.commandos,
		opens = { "commandos" },
		campaign = "m07",
		color = { 0x6FA052, 0x22401C },
	},
	{
		key = "eraser",
		title = "Eraser",
		kind = "nuke",
		icon = "eraser",
		tagline = "Wipes a whole area off the map",
		blurb = "Launched from your Missile Silos. All enemy land in a 60-tile circle goes back to empty land, with no fallout left behind. Your land and your allies' are spared. 5M gold, ready again in 3 minutes. Earned by finishing the campaign.",
		perks = { "60-TILE WIPE", "NO FALLOUT" },
		plain = "Wipe a huge circle of enemy land back to empty land. Your land and allies are safe.",
		facts = { "60-tile wipe", "Campaign reward" },
		product = "",
		bit = Defs.UNLOCK.eraser,
		opens = { "eraser" },
		campaign = "m10",
		color = { 0xE9E4D4, 0x55535E },
	},
	{
		key = "stars2x",
		title = "2x Stars",
		kind = "boost",
		icon = "star",
		tagline = "Every match pays double, forever",
		blurb = "Doubles the Stars every match pays you, for good.",
		perks = { "DOUBLE STARS", "EVERY MATCH" },
		plain = "Every match pays you double Stars, forever.",
		facts = { "2x Stars", "Every match" },
		product = "unlock_stars2x",
		bit = 0,
		opens = {},
		color = { 0xFFC83D, 0x9A6200 },
	},
	{
		key = "reload2x",
		title = "Rapid Reload",
		kind = "boost",
		icon = "reload",
		tagline = "Everything you own reloads twice as fast",
		blurb = "Your Missile Silos, SAMs, Artillery, Airfields and Railguns all reload in half the time.",
		perks = { "2X RELOAD SPEED", "ALL STRUCTURES" },
		plain = "Your silos, SAMs, cannons, airfields and railguns reload twice as fast.",
		facts = { "2x reload", "Everything you build" },
		product = "unlock_reload2x",
		bit = Defs.UNLOCK.reload2x,
		opens = {},
		color = { 0xE85BB0, 0x7A1A5A },
	},
	-- (agent M, round 5) the war cards' boosters (Data/WarCards, Core/SimCards): the server reads them
	-- like stars2x (Purchases.has_unlock), solo from the inventory (Session._apply_own_unlocks)
	{
		key = "card_luck",
		title = "Lucky Cards",
		kind = "boost",
		icon = "crown",
		tagline = "Rarer war cards, every time",
		blurb = "Your war cards come with better odds of Rare, Epic and Legend cards, and the first card of every offer is Rare or better.",
		perks = { "BETTER CARD ODDS", "RARE OR BETTER FIRST" },
		plain = "Your war cards are rarer: the first one of every offer is Rare or better.",
		facts = { "Rarer cards", "Every match" },
		product = "unlock_card_luck",
		bit = 0,
		opens = {},
		color = { 0x4AAAFF, 0x173F8A },
	},
	{
		key = "card_extra",
		title = "Extra Card",
		kind = "boost",
		icon = "layers",
		tagline = "Choose from 4 war cards instead of 3",
		blurb = "Every war card offer shows you 4 cards to choose from instead of 3.",
		perks = { "4 CARDS TO CHOOSE", "EVERY OFFER" },
		plain = "Every war card offer gives you 4 cards to choose from instead of 3.",
		facts = { "4 cards", "Every offer" },
		product = "unlock_card_extra",
		bit = 0,
		opens = {},
		color = { 0xBA78FF, 0x4A1F8A },
	},
} :: { Item }

local BY_KEY: { [string]: Item } = {}
--- build / launch kind -> the item that opens it
local BY_KIND: { [string]: Item } = {}
for _, it in Arsenal.ITEMS do
	BY_KEY[it.key] = it
	for _, k in it.opens do
		BY_KIND[k] = it
	end
end

function Arsenal.item(key: any): Item?
	return if type(key) == "string" then BY_KEY[key] else nil
end

--- The item a build / launch kind ("artillery", "mega", "airstrike", "reinforce"...) belongs to, or nil
--- for the kinds everyone has.
function Arsenal.item_for(kind: string): Item?
	return BY_KIND[kind]
end

--- The Defs.UNLOCK mask of a set of unlock keys ({ [key] = true } or a list of keys).
function Arsenal.mask(unlocks: any): number
	local m = 0
	if type(unlocks) ~= "table" then
		return m
	end
	for k, v in unlocks do
		local it = BY_KEY[if type(k) == "string" then k else v]
		if it ~= nil and (v == true or type(k) == "number") then
			m = bit32.bor(m, it.bit)
		end
	end
	return m
end

--- (round 5) What the shop says of a campaign reward not earned yet, by its `campaign` mission.
Arsenal.CAMPAIGN_TEXT = {
	m03 = "Finish Act I",
	m07 = "Finish Act II",
	m10 = "Finish the campaign",
}

--- Has the progress record `campaign` ({ [mission id] = stars }) earned campaign reward `it`? (its
--- mission won once: a star or more)
function Arsenal.campaign_earned(it: Item?, campaign: any): boolean
	if it == nil or it.campaign == nil or type(campaign) ~= "table" then
		return false
	end
	local s = campaign[it.campaign]
	return type(s) == "number" and s == s and s >= 1
end

--- The Defs.UNLOCK bits the campaign rewards of a progress record `campaign` ({ [mission id] =
--- stars }) give: OR them into a player's unlock mask (server/Progress, Session for solo).
function Arsenal.campaign_bits(campaign: any): number
	local m = 0
	for _, it in Arsenal.ITEMS do
		if it.campaign ~= nil and Arsenal.campaign_earned(it, campaign) then
			m = bit32.bor(m, it.bit)
		end
	end
	return m
end

--- Does the progress record `campaign` give Arsenal item `key`? (false for items that aren't rewards)
function Arsenal.campaign_has(key: any, campaign: any): boolean
	return type(key) == "string" and Arsenal.campaign_earned(BY_KEY[key], campaign)
end

--- The cheapest item (in Stars) the player doesn't own yet: what the Stars they earn go towards.
function Arsenal.next_goal(owned: { [string]: boolean }): Item?
	for _, it in Arsenal.ITEMS do
		if it.stars ~= nil and not owned[it.key] then
			return it
		end
	end
	return nil
end

return Arsenal
