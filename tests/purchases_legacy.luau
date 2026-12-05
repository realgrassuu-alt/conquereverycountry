--!nocheck
-- (this fork) A record an older game on the same store wrote (RoPlague: Robux perks this Arsenal does
-- not have, Contagion points, germs, levels) keeps all of it under `legacy` when this game writes the
-- record, and every later write keeps `legacy` as it is; the handoff to another server leaves it out.
require("./prelude")
local Products = require("../src/shared/Data/Products")
local Purchases = require("../src/server/Purchases")

local fails = 0
local function expect(c: any, w: string)
	if c then
		print("  ok   " .. w)
	else
		fails += 1
		print("FAIL " .. w)
	end
end

local rows = {}
local store = {}
-- lihfolk-ignore: datastore-no-pcall (the test's fake store defines these methods; nothing calls Roblox)
function store:UpdateAsync(k, fn)
	local new = fn(rows[k])
	if new ~= nil then
		rows[k] = new
	end
	return new
end
-- lihfolk-ignore: datastore-no-pcall (the test's fake store, as above)
function store:GetAsync(k)
	return rows[k]
end

local P = { UserId = 7, Name = "Veteran" }
Purchases.reset()
Purchases.configure({
	datastore = store,
	players = {
		GetPlayerByUserId = function(_, id)
			return if id == 7 then P else nil
		end,
	},
	notify = function() end,
})

-- what RoPlague left in the store
rows.u7 = {
	stars = 1200,
	stars_earned = 5000,
	receipts = { "old-receipt" },
	unlocks = { stars2x = true, head_start = true, gene_bank = true },
	owned = { plague_only_item = true },
	cz_points = 10,
	level = 4,
	germs = { spiky = true },
	codes = { LAUNCH = true },
}

Products.takeover.id = 555
Purchases.load(P)
expect(Purchases.stars(P) == 1200, "the old Stars are read")
expect(Purchases.has_unlock(P, "stars2x"), "an unlock this Arsenal has carries over")
expect(
	Purchases.process_receipt({ PlayerId = 7, ProductId = 555, PurchaseId = "new-1" }) == "granted",
	"a purchase here writes the record"
)
local r = rows.u7
expect(r.credits.takeover == 1, "the new credit is stored")
expect(type(r.legacy) == "table", "the old game's data moved under legacy")
expect(r.legacy ~= nil and r.legacy.cz_points == 10 and r.legacy.level == 4, "its points and level are kept")
expect(r.legacy ~= nil and r.legacy.germs and r.legacy.germs.spiky == true, "its germs are kept")
expect(r.legacy ~= nil and r.legacy.codes and r.legacy.codes.LAUNCH == true, "its codes are kept")
expect(
	r.legacy ~= nil and r.legacy.unlocks and r.legacy.unlocks.head_start == true and r.legacy.unlocks.gene_bank == true,
	"its Robux perks (unknown unlocks) are kept"
)
expect(r.legacy ~= nil and r.legacy.owned and r.legacy.owned.plague_only_item == true, "its unknown cosmetics are kept")
expect(r.unlocks.head_start == nil and r.unlocks.stars2x == true, "the live unlocks hold only this game's items")
expect(r.cz_points == nil and r.level == nil, "the top level holds only this game's fields")

-- a later write keeps legacy untouched
local before = r.legacy
expect(
	Purchases.process_receipt({ PlayerId = 7, ProductId = 555, PurchaseId = "new-2" }) == "granted",
	"a second purchase"
)
expect(rows.u7.legacy ~= nil and rows.u7.legacy.cz_points == 10 and rows.u7.legacy.unlocks.head_start == true, "legacy stays as it was")
expect(rows.u7.credits.takeover == 2, "and the credits add up")
local _ = before

-- the handoff to the next server leaves legacy out (the store keeps it)
local handed = Purchases.settle(P, 0)
expect(handed ~= nil and handed.legacy == nil and handed.stars == 1200, "the handed-on record has no legacy")
expect(rows.u7.legacy ~= nil, "the store still has it")

-- a record of this game alone gets no legacy
rows.u8 = { stars = 10, unlocks = { mega = true } }
local Q = { UserId = 8, Name = "New" }
Purchases.load(Q)
Purchases.add_stars(Q, 5)
expect(rows.u8.legacy == nil, "a record without old fields has no legacy")

if fails > 0 then
	error(string.format("purchases_legacy: %d FAILED", fails))
end
print("purchases_legacy: all passed")
