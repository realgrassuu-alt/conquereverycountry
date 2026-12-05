--!strict
-- Robux developer products (Creator Dashboard → Monetization → Developer Products). `id` is the
-- product's id; 0 = not created yet (its offer stays hidden). Each purchase is a saved credit of kind
-- `grants` (default: the key), `count` of them (default 1) (server/Purchases.luau): bought credits are
-- never lost if the moment passes. A `grants` of "unlock:<key>" is not a credit: it unlocks that
-- Arsenal item for good (Data/Arsenal).
--
-- Product ids belong to one experience. `staging` is the same product in Rofront Staging (2026-10-04:
-- a separate experience where a build is tested before it goes to prod); in that experience it
-- replaces `id`. Create or reprice them with
-- tools/assets/make_arsenal_products.py.
-- This fork: the ids are OUR universe's (10773823004). id = 0 = not created there yet: the client
-- shows no Robux price for it and it is unlocked with Stars only (Arsenal / FlagShop check id == 0).
local PRODUCTS: { [string]: any } = {
	--- Solo / public: take over the AI nation that eliminated you (2026-09-28).
	takeover = { id = 3724049008, robux = 25 },
	--- A cosmetic crate (Data/Cosmetics; 2026-09-29: 49 Robux, the first one 15).
	crate = { id = 3724048956, robux = 49 },
	--- The first crate a player buys (offered only before their first crate).
	crate_first = { id = 3724048969, robux = 15, grants = "crate", first_only = true },
	--- Three crates at once (2026-10-19: 100 Robux instead of 120,
	--- three crates being 3 x 40 at their price): `count` crate credits for one receipt.
	crate3 = { id = 3724048981, robux = 100, grants = "crate", count = 3 },
	--- Ten crates at once (2026-10-27: a buy to come back to above 100 Robux; a paying player spent 89
	--- Robux on average, top experiences about 600): 299, about 30 a crate.
	crate10 = { id = 3724049001, robux = 299, grants = "crate", count = 10 },
	--- The Arsenal (Data/Arsenal; 2026-10-04), at Pixel Conquest's prices.
	unlock_mega = { id = 3739083625, robux = 39, grants = "unlock:mega" },
	unlock_scatter = { id = 3739083637, robux = 67, grants = "unlock:scatter" },
	unlock_reinforce = { id = 3739083642, robux = 149, grants = "unlock:reinforce" },
	unlock_artillery = { id = 3739083650, robux = 99, grants = "unlock:artillery" },
	unlock_airfield = { id = 3739083658, robux = 349, grants = "unlock:airfield" },
	unlock_railgun = { id = 3739083667, robux = 999, grants = "unlock:railgun" },
	unlock_stars2x = { id = 3724048917, robux = 59, grants = "unlock:stars2x" },
	unlock_reload2x = { id = 3739083671, robux = 129, grants = "unlock:reload2x" },
	--- (round 5) the war cards' boosters (Data/WarCards): not created yet (the lead makes them)
	unlock_card_luck = { id = 3739723470, robux = 99, grants = "unlock:card_luck" },
	unlock_card_extra = { id = 3739723496, robux = 149, grants = "unlock:card_extra" },
	--- (round 5, agent N) the new Arsenal units: not created yet (the lead makes them)
	unlock_paratroopers = { id = 3739719381, robux = 149, grants = "unlock:paratroopers" },
	unlock_emp = { id = 3739719447, robux = 199, grants = "unlock:emp" },
	unlock_orbital = { id = 3739719477, robux = 449, grants = "unlock:orbital" },
	--- The starter pack (Data/Starter; 2026-10-15: 39 Robux, limited time): Mega Nuke, Scattershot
	--- and 2x Stars, once, for a player who never paid. Its receipt is refused outside its offer.
	starter_pack = { id = 3724048939, robux = 39, grants = "starter" },
}

--- The flag shop (Data/Shop; 2026-10-22): one product per flag, made by
--- tools/assets/make_shop_flags.py (the ids live in Assets/ShopFlags), each granting "shopflag:<key>".
--- `shop_flag` marks them: UI/Prices asks Roblox for these only when the shop shows them.
local Shop: any = if typeof(game) == "Instance"
	then require((script :: any).Parent.Shop)
	else (require :: any)("./Shop")
for _, f in Shop.flags() do
	PRODUCTS["shop_" .. f.key] = {
		id = f.product or 0,
		robux = Shop.price(f),
		grants = "shopflag:" .. f.key,
		staging = f.staging or 0,
		shop_flag = f.key,
	}
end

--- A set's bundle (Data/Shop.SETS `bundle`; 2026-10-24): all its flags in one product, granting
--- "shopset:<id>".
for sid, s in Shop.SETS do
	if s.bundle ~= nil then
		local prod, staging = Shop.bundle_ids(sid)
		PRODUCTS["shopset_" .. sid] = {
			id = prod,
			robux = s.bundle,
			grants = "shopset:" .. sid,
			staging = staging,
			shop_set = sid,
		}
	end
end

--- Rofront Staging (Data/Staging): there every product is its `staging` one.
local Staging: any = if typeof(game) == "Instance"
	then require((script :: any).Parent.Staging)
	else (require :: any)("./Staging")

if Staging.here() then
	for _, p in PRODUCTS do
		p.id = p.staging or 0
	end
end

return PRODUCTS
