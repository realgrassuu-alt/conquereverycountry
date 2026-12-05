--!strict
-- War cards (this fork, round 5; the owner: "generally make game a lil more fun its very boring sometimes
-- where you do nothing, make it so every like 2 minutes you get to choose a card that gives you buffs like
-- back then in roplague"). Pure data and pure functions, no requires: the Sim (Core/SimCards), the
-- mirror (Core/GameState), the price the UI shows (Core/Rules.cost_of) and the cards' window
-- (UI/WarCards) all read this one module, so the Sim and the screen can never disagree.
--
-- THE RULES
--   * Every EVERY_TICKS of match time (the Sim's own clock: a paused solo match does not count) every
--     nation alive that a person or the AI commands (never a tribe) is dealt OFFER cards (OFFER_EXTRA
--     with the `card_extra` booster) and keeps ONE. Moment k comes at playing_since + k * EVERY_TICKS.
--   * An offer is a pure function of (match seed, owner id, moment, boosters, the once-cards the owner
--     already holds): `WarCards.offer`. The Sim keeps the offer it dealt and takes only a card from it
--     (intent { type = "card", uid = moment, kind = key }), so a client can never pick a card it was
--     not dealt.
--   * The AI (nations, bot players) picks at once: `WarCards.choose(keys, true)` (the first card dealt,
--     so an average one; never a risky card or a shield when there is another; nations every
--     AI_EVERY-th moment only). A person: solo / campaign has no clock in the Sim
--     (the match pauses while the window is open; the window itself takes the rarest after
--     SOLO_AUTO_S); a public match gives PICK_TICKS of match time, then the Sim takes the rarest.
--   * Rarity: common / rare / epic / legend, rarer later (ODDS by moment); `card_luck` deals from the
--     row LUCK_STEPS moments later and its first card is rare or better.
--   * One family per offer (a choice is always between different things), at most one risky card.
--   * A "once" card (a lasting bonus for the rest of the match) is never dealt again to its owner.
--
-- A CARD: key (<= 16 chars: it rides the intent's `kind`), name, line (one short sentence), icon
-- (UiIcons / MapSprites.ui / ArsenalArt.ui glyph), rarity, family, and what it does:
--   mods   while it lasts: growth (+share of troop growth), income (+share of gold income: passive and
--          trade / trains; negative = less), cap (+share of max troops), attack (+share of the troops
--          defenders lose per tile you take), defense (+share of the troops attackers lose on your
--          land), speed (+share of attack speed: land falls faster), boats (+share of transport speed),
--          build (-share of building and warship prices), nukes (-share of nuke prices), shield (1: no new
--          attack on you; attacking anyone drops it)
--   secs   how long `mods` last; nil = the rest of the match
--   now    once, at the pick: gold_s (that many seconds of the owner's gold income, at least gold_min),
--          troops (+share of max troops)
--   free   credits: { [build or nuke kind] = n }: the next n of that kind cost nothing
--   once   true: a lasting card, dealt to an owner once
--   risk   true: it has a downside (family "risk")
--
-- A CARD RECORD (per owner, the same shape in the Sim and in the mirror):
--   { active = { Entry }, offer = { moment, keys, deadline }?, picks = n, owned = { [key] = true } }
--   Entry = { key, ends (the tick it ends; 0 = lasts), moment, left = { [kind] = n }? (credits left) }
-- Entries exist for cards with mods or credits; an instant card leaves none.

local WarCards = {}

--- Match ticks between two moments (2 minutes at 10 ticks a second), and the first.
WarCards.EVERY_TICKS = 1200
--- Cards in an offer; with the `card_extra` booster.
WarCards.OFFER = 3
WarCards.OFFER_EXTRA = 4
--- Public matches: match ticks a person has to pick before the Sim takes the rarest for them (10 s:
--- the owner, 2026-12-04: "make the ui for card selection only 10s").
WarCards.PICK_TICKS = 100
--- Solo: real seconds the open window waits before it takes the rarest card itself (10 s, same).
WarCards.SOLO_AUTO_S = 10
--- Nations (the AI's countries) are dealt cards too (fair: the player's rivals grow with them).
WarCards.NATIONS = true
--- ... but only every AI_EVERY-th moment (1: every moment). Bot players in a person's seat count as
--- nations here. People are dealt every moment.
WarCards.AI_EVERY = 2
--- `card_luck`: the odds of this many moments later, and the first card at least rare.
WarCards.LUCK_STEPS = 2
--- Ticks a second.
WarCards.TICK_RATE = 10

--- Rarity -> rank (index into an ODDS row), name and colour ({r, g, b}: this module also loads on the
--- server, where Color3 is fine, but in Lune it is not). Names and colours are RoPlague's mutation
--- cards' (the owner: "make it look like the ui from old roplague").
WarCards.RARITY = {
	common = { rank = 1, name = "Common", color = { 150, 214, 170 } },
	rare = { rank = 2, name = "Rare", color = { 90, 180, 255 } },
	epic = { rank = 3, name = "Epic", color = { 190, 130, 255 } },
	legend = { rank = 4, name = "Legend", color = { 255, 196, 70 } },
}
WarCards.RANKS = { "common", "rare", "epic", "legend" }

--- Per moment (1-based, the last row repeats): the share of {common, rare, epic, legend}.
--- (2026-12-04 balance, the owner: "game is way too fast now": legends top out at 8 %, epics at 22 %;
--- they were 16 % / 28 %.)
WarCards.ODDS = {
	{ 72, 25, 3, 0 },
	{ 62, 30, 7, 1 },
	{ 52, 33, 12, 3 },
	{ 45, 34, 16, 5 },
	{ 40, 34, 19, 7 },
	{ 36, 34, 22, 8 },
}

--- How far stacked cards can go (sums over every active card). (2026-12-04 balance: about half of
--- what they were, so two cards in play never double an army or an income.)
WarCards.CLAMP = {
	growth = { 0.0, 0.8 },
	income = { -0.6, 0.8 },
	cap = { 0.0, 0.3 },
	attack = { 0.0, 0.4 },
	defense = { 0.0, 0.6 },
	speed = { 0.0, 0.6 },
	boats = { 0.0, 0.5 },
	build = { 0.0, 0.4 },
	nukes = { 0.0, 0.4 },
	shield = { 0.0, 1.0 },
}
WarCards.MOD_KEYS = { "growth", "income", "cap", "attack", "defense", "speed", "boats", "build", "nukes", "shield" }

--- Build kinds a `build` discount covers, and nuke kinds a `nukes` discount covers (UIRules / Sim names).
WarCards.BUILDS = {
	city = true,
	port = true,
	factory = true,
	defense = true,
	sam = true,
	silo = true,
	barracks = true,
	bank = true,
	warship = true,
	artillery = true,
	airfield = true,
	railgun = true,
	fortress = true,
}
WarCards.NUKES = { atom = true, hydrogen = true, mirv = true, mega = true, scatter = true, emp = true }

export type Card = {
	key: string,
	name: string,
	line: string,
	icon: string,
	rarity: string,
	family: string,
	mods: { [string]: number }?,
	secs: number?,
	now: { gold_s: number?, gold_min: number?, troops: number? }?,
	free: { [string]: number }?,
	once: boolean?,
	risk: boolean?,
	--- the longer words a card's chip shows on hover / tap (optional)
	more: string?,
}

-- The pool. Numbers: a card is felt, no single card wins a match, a legend is big. Everyone gets cards
-- (the AI too). 2026-12-04 balance (the owner: "game is way too fast now"): every number about half
-- of round 5's, and what snowballs (troop growth, gold, room for troops, attack, and Conscription) is
-- timed now; only two small lasting cards are left (Trenches slows wars down, Tailwind is boats only).
-- AI-only Pangaea, 27 seeds, measured with tools/balance/pace.luau.
WarCards.LIST = {
	-- common ---------------------------------------------------------------------------------------
	{ key = "drill", name = "Drill sergeant", line = "Troops grow 10% faster.", icon = "barracks",
		rarity = "common", family = "growth", mods = { growth = 0.1 }, secs = 180 },
	{ key = "taxes", name = "Tax collectors", line = "Earn 10% more gold.", icon = "bank",
		rarity = "common", family = "income", mods = { income = 0.1 }, secs = 180 },
	{ key = "bunks", name = "Bigger barracks", line = "Hold 8% more troops.", icon = "troops",
		rarity = "common", family = "cap", mods = { cap = 0.08 }, secs = 180 },
	{ key = "bayonets", name = "Sharp bayonets", line = "Your attacks hit 10% harder.", icon = "attack",
		rarity = "common", family = "attack", mods = { attack = 0.1 }, secs = 180,
		more = "Defenders lose 10% more troops to your attacks." },
	{ key = "trenches", name = "Trenches", line = "Attackers lose 10% more troops.", icon = "defense",
		rarity = "common", family = "defense", mods = { defense = 0.1 }, once = true,
		more = "Anyone attacking your land loses 10% more troops." },
	{ key = "supply", name = "Supply drop", line = "Get 30 seconds of gold now.", icon = "gold",
		rarity = "common", family = "gold", now = { gold_s = 30, gold_min = 50000 } },
	{ key = "recruits", name = "Fresh recruits", line = "Get 10% more troops now.", icon = "reinforce",
		rarity = "common", family = "troops", now = { troops = 0.1 }, mods = { cap = 0.1 }, secs = 90,
		more = "Room for them for 90 s: use them before it ends." },
	{ key = "tailwind", name = "Tailwind", line = "Boats sail 25% faster.", icon = "boat",
		rarity = "common", family = "boats", mods = { boats = 0.25 }, once = true },
	{ key = "free_post", name = "Free post", line = "Your next Defense Post is free.", icon = "defense",
		rarity = "common", family = "free", free = { defense = 1 } },
	-- rare -----------------------------------------------------------------------------------------
	{ key = "rally", name = "Rally", line = "Troops grow 30% faster.", icon = "barracks",
		rarity = "rare", family = "growth", mods = { growth = 0.3 }, secs = 120 },
	{ key = "builders", name = "Builders", line = "Buildings cost 20% less.", icon = "factory",
		rarity = "rare", family = "build", mods = { build = 0.2 }, secs = 120,
		more = "Every building, upgrade and warship." },
	{ key = "free_city", name = "Free city", line = "Your next City is free.", icon = "city",
		rarity = "rare", family = "free", free = { city = 1 } },
	{ key = "iron_wall", name = "Iron wall", line = "Attackers lose 30% more troops.", icon = "defense",
		rarity = "rare", family = "defense", mods = { defense = 0.3 }, secs = 120 },
	{ key = "march", name = "Forced march", line = "Your attacks move 20% faster.", icon = "target",
		rarity = "rare", family = "speed", mods = { speed = 0.2 }, secs = 60 },
	{ key = "war_chest", name = "War chest", line = "Lots of gold now, less later.", icon = "gold",
		rarity = "rare", family = "risk", risk = true, now = { gold_s = 90, gold_min = 150000 },
		mods = { income = -0.4 }, secs = 180, more = "90 s of gold now. Then 40% less gold for 3 min." },
	{ key = "bomb_sale", name = "Bomb sale", line = "Nukes cost 25% less.", icon = "atom",
		rarity = "rare", family = "nukes", mods = { nukes = 0.25 }, secs = 120 },
	-- epic -----------------------------------------------------------------------------------------
	{ key = "shield", name = "Peace shield", line = "Nobody can attack you.", icon = "sam",
		rarity = "epic", family = "shield", mods = { shield = 1 }, secs = 40,
		more = "No new attacks on you. Attacking anyone drops it." },
	{ key = "veterans", name = "Veterans", line = "Your attacks hit 20% harder.", icon = "attack",
		rarity = "epic", family = "attack", mods = { attack = 0.2 }, secs = 120,
		more = "Defenders lose 20% more troops to your attacks." },
	{ key = "conscript", name = "Conscription", line = "Hold 12% more troops. Get them now.", icon = "troops",
		rarity = "epic", family = "cap", mods = { cap = 0.12 }, now = { troops = 0.12 }, secs = 180 },
	{ key = "free_silo", name = "Free silo", line = "Your next Missile Silo is free.", icon = "silo",
		rarity = "epic", family = "free", free = { silo = 1 } },
	-- legend ---------------------------------------------------------------------------------------
	{ key = "doomsday", name = "Doomsday kit", line = "A free Silo and a free Atom bomb.", icon = "mega",
		rarity = "legend", family = "free", free = { silo = 1, atom = 1 },
		more = "Your next Missile Silo and your next Atom bomb cost nothing." },
	{ key = "golden_age", name = "Golden age", line = "Earn 60% more gold.", icon = "crown",
		rarity = "legend", family = "income", mods = { income = 0.6 }, secs = 90 },
	{ key = "blitz", name = "Blitz", line = "Attacks move 50% faster.", icon = "attack",
		rarity = "legend", family = "speed", mods = { speed = 0.5, attack = 0.15 }, secs = 45,
		more = "50% faster, and defenders lose 15% more." },
	{ key = "total_war", name = "Total war", line = "Troops grow 60% faster.", icon = "troops",
		rarity = "legend", family = "growth", mods = { growth = 0.6, cap = 0.15 }, secs = 90,
		more = "60% more growth and 15% more room for 90 s." },
} :: { Card }

local BY_KEY: { [string]: Card } = {}
for _, c in WarCards.LIST do
	assert(#c.key <= 16, "a war card's key rides the intent's kind (16 chars at most)")
	BY_KEY[c.key] = c
end
WarCards.by_key = BY_KEY

function WarCards.get(key: any): Card?
	return if type(key) == "string" then BY_KEY[key] else nil
end

function WarCards.rank(key: string): number
	local c = BY_KEY[key]
	return if c ~= nil then WarCards.RARITY[c.rarity].rank else 0
end

--- How long a card's effect lasts in ticks (0: the rest of the match, or no lasting part).
function WarCards.ticks(c: Card): number
	return if c.secs ~= nil then math.floor(c.secs * WarCards.TICK_RATE + 0.5) else 0
end

--- "2 min", "90 s", "Rest of match", "Right now", "Until used": what a card's tag says.
function WarCards.span_text(c: Card): string
	if c.free ~= nil then
		return "Until used"
	end
	if c.secs ~= nil then
		local s = c.secs
		if s >= 60 and s % 60 == 0 then
			return string.format("%d min", s // 60)
		end
		return string.format("%d s", s)
	end
	if c.mods ~= nil then
		return "Rest of match"
	end
	return "Right now"
end

-- =============================================================================================
-- Deterministic draws (no Core/Rng here: a counter hash of 32-bit integer steps, exact in doubles)
-- =============================================================================================

local band, bxor, rshift = bit32.band, bit32.bxor, bit32.rshift
local TWO32 = 4294967296

-- 32 x 32 -> low 32 bits (b split into 16-bit halves: every product stays under 2^53).
local function imul(a: number, b: number): number
	local lo = band(b, 0xFFFF)
	local hi = rshift(b, 16)
	return band(a * lo + band(a * hi, 0xFFFF) * 65536, 0xFFFFFFFF)
end

local function mix(h: number, v: number): number
	h = bxor(h, band(v % TWO32, 0xFFFFFFFF))
	h = imul(bxor(h, rshift(h, 16)), 0x85EBCA6B)
	h = imul(bxor(h, rshift(h, 13)), 0xC2B2AE35)
	return bxor(h, rshift(h, 16))
end

--- The offer's own hash: a pure function of the match seed, the owner and the moment.
function WarCards.hash(seed: number, owner: number, moment: number): number
	local s = math.floor(tonumber(seed) or 0)
	local lo = s % TWO32
	local hi = math.floor((s - lo) / TWO32) % TWO32
	local h = mix(0x9E3779B9, lo)
	h = mix(h, hi)
	h = mix(h, math.floor(owner) + 0x51)
	h = mix(h, math.floor(moment) + 0x2F1)
	return h
end

--- The k-th draw of hash `h`, in [0, 1).
local function draw(h: number, k: number): number
	return mix(h, k * 0x9E37 + 1) / TWO32
end

--- The odds row for moment `moment` (1-based, clamped; `luck`: LUCK_STEPS later).
function WarCards.odds(moment: number, luck: boolean?): { number }
	local m = math.max(1, math.floor(moment)) + (if luck then WarCards.LUCK_STEPS else 0)
	return WarCards.ODDS[math.clamp(m, 1, #WarCards.ODDS)]
end

--- An offer for `owner` at `moment`: card keys of different families, weighted by the moment's odds
--- (each rarity keeps its share however many of its cards are left), none of the once-cards in `owned`.
--- `perks`: { luck = bool, extra = bool } (the boosters). Each loosening only happens when the
--- stricter pool is empty. `odds_at`: deal with that moment's odds instead (a dev offer).
function WarCards.offer(
	seed: number,
	owner: number,
	moment: number,
	perks: any?,
	owned: { [string]: boolean }?,
	odds_at: number?
): { string }
	local luck = type(perks) == "table" and perks.luck == true
	local extra = type(perks) == "table" and perks.extra == true
	local n = if extra then WarCards.OFFER_EXTRA else WarCards.OFFER
	local odds = WarCards.odds(odds_at or moment, luck)
	local h = WarCards.hash(seed, owner, moment)
	local out: { string } = {}
	local fams: { [string]: boolean } = {}
	local k = 0
	for slot = 1, n do
		local min_rank = if luck and slot == 1 then 2 else 1
		local pool: { Card } = {}
		for pass = 1, 3 do
			pool = {}
			for _, c in WarCards.LIST do
				if table.find(out, c.key) ~= nil or (c.once and owned ~= nil and owned[c.key]) then
					continue
				end
				local r = WarCards.RARITY[c.rarity].rank
				if pass <= 2 and (r < min_rank or (odds[r] or 0) <= 0) then
					continue
				end
				if pass == 1 and fams[c.family] then
					continue
				end
				-- (at most one risky card, and never the first: the first is what `card_luck` lifts)
				if c.risk and (fams.risk or slot == 1) then
					continue
				end
				table.insert(pool, c)
			end
			if #pool > 0 then
				break
			end
		end
		if #pool == 0 then
			break
		end
		local per_rank = { 0, 0, 0, 0 }
		for _, c in pool do
			local r = WarCards.RARITY[c.rarity].rank
			per_rank[r] += 1
		end
		local total = 0.0
		for _, c in pool do
			local r = WarCards.RARITY[c.rarity].rank
			total += math.max(odds[r] or 0, 0.5) / per_rank[r]
		end
		k += 1
		local pick = draw(h, k) * total
		local chosen = pool[#pool]
		for _, c in pool do
			local r = WarCards.RARITY[c.rarity].rank
			pick -= math.max(odds[r] or 0, 0.5) / per_rank[r]
			if pick < 0 then
				chosen = c
				break
			end
		end
		table.insert(out, chosen.key)
		fams[chosen.family] = true
	end
	return out
end

--- The card taken from `keys` without a person's choice. A person who does not answer: the rarest
--- without a downside, the first of equals. `ai` (nations, bot players): the first card dealt that
--- is not risky or a shield (a nation behind a shield only confuses a player) — an average card, not
--- the best one: the AI used to take the rarest and every nation snowballed on legends (2026-12-04
--- balance, the owner: "game is way too fast now").
function WarCards.choose(keys: { string }, ai: boolean?): string?
	if ai then
		for _, key in keys do
			local c = BY_KEY[key]
			if c ~= nil and not c.risk and not (c.mods ~= nil and (c.mods.shield or 0) > 0) then
				return key
			end
		end
	end
	local best: string? = nil
	local br = -1
	for pass = 1, 2 do
		for _, key in keys do
			local c = BY_KEY[key]
			if c == nil then
				continue
			end
			if pass == 1 and (c.risk or (ai and c.mods ~= nil and (c.mods.shield or 0) > 0)) then
				continue
			end
			local r = WarCards.RARITY[c.rarity].rank
			if r > br then
				best, br = key, r
			end
		end
		if best ~= nil then
			return best
		end
	end
	return nil
end

-- =============================================================================================
-- Card records (the Sim's and the mirror's)
-- =============================================================================================

function WarCards.new_rec(): any
	return { active = {}, offer = nil, picks = 0, owned = {} }
end

--- Takes card `key` at `tick` (moment `moment`) into `rec`: its lasting part becomes an Entry (returned;
--- nil for an instant card). The offer goes.
function WarCards.add(rec: any, key: string, tick: number, moment: number): any
	local c = BY_KEY[key]
	rec.offer = nil
	rec.picks = (rec.picks or 0) + 1
	if c == nil then
		return nil
	end
	if c.once then
		rec.owned[key] = true
	end
	if c.mods == nil and c.free == nil then
		return nil
	end
	local d = WarCards.ticks(c)
	local e = {
		key = key,
		ends = if d > 0 then tick + d else 0,
		moment = moment,
		left = if c.free ~= nil then table.clone(c.free) else nil,
	}
	table.insert(rec.active, e)
	return e
end

local function live(e: any, tick: number): boolean
	local u = e.ends
	return u == 0 or u > tick
end

--- The summed (and clamped) mods of `rec`'s live entries at `tick`.
function WarCards.mods(rec: any, tick: number): { [string]: number }
	local out = {}
	for _, k in WarCards.MOD_KEYS do
		out[k] = 0.0
	end
	if rec == nil then
		return out
	end
	for _, e in rec.active do
		local c = BY_KEY[e.key]
		if c == nil or c.mods == nil or not live(e, tick) then
			continue
		end
		for k, v in c.mods do
			out[k] = (out[k] or 0.0) + v
		end
	end
	for k, lim in WarCards.CLAMP do
		out[k] = math.clamp(out[k] or 0.0, lim[1], lim[2])
	end
	return out
end

--- Removes the entries of timed cards that have ended at `tick`; returns their keys (in entry order).
function WarCards.expire(rec: any, tick: number): { string }
	local gone = {}
	if rec == nil then
		return gone
	end
	local keep = {}
	for _, e in rec.active do
		if live(e, tick) then
			table.insert(keep, e)
		else
			table.insert(gone, e.key)
		end
	end
	if #gone > 0 then
		rec.active = keep
	end
	return gone
end

--- Removes the first entry of `key` (a shield dropped early). True when there was one.
function WarCards.drop(rec: any, key: string): boolean
	for i, e in rec.active do
		if e.key == key then
			table.remove(rec.active, i)
			return true
		end
	end
	return false
end

--- The tick the next timed entry ends (math.huge: none).
function WarCards.next_end(rec: any): number
	local n = math.huge
	for _, e in rec.active do
		local u = e.ends
		if u > 0 and u < n then
			n = u
		end
	end
	return n
end

--- A live entry of a card with mod `mod` (the shield), or nil.
function WarCards.entry_with(rec: any, mod: string, tick: number): any
	if rec == nil then
		return nil
	end
	for _, e in rec.active do
		local c = BY_KEY[e.key]
		if c ~= nil and c.mods ~= nil and (c.mods[mod] or 0) > 0 and live(e, tick) then
			return e
		end
	end
	return nil
end

function WarCards.has_credit(rec: any, kind: string): boolean
	if rec == nil then
		return false
	end
	for _, e in rec.active do
		if e.left ~= nil and (e.left[kind] or 0) > 0 then
			return true
		end
	end
	return false
end

--- Spends one credit of `kind` (the first entry that has one); an entry with nothing left goes.
--- Returns whether a credit was spent and the key of the entry that went (nil: it stays).
function WarCards.use_credit(rec: any, kind: string): (boolean, string?)
	if rec == nil then
		return false, nil
	end
	for i, e in rec.active do
		local left = e.left
		if left ~= nil and (left[kind] or 0) > 0 then
			left[kind] -= 1
			for _, n in left do
				if n > 0 then
					return true, nil
				end
			end
			table.remove(rec.active, i)
			return true, e.key
		end
	end
	return false, nil
end

--- The gold `kind` (a build or a nuke kind) costs with `rec`'s cards at `tick`: nothing with a credit,
--- less under a discount, else `cost`. Whole gold.
function WarCards.price(rec: any, kind: string, cost: number, tick: number): number
	if rec == nil or cost <= 0 or #rec.active == 0 then
		return cost
	end
	if WarCards.has_credit(rec, kind) then
		return 0
	end
	local which = if WarCards.NUKES[kind] then "nukes" elseif WarCards.BUILDS[kind] then "build" else nil
	if which == nil then
		return cost
	end
	local d = WarCards.mods(rec, tick)[which]
	if d <= 0 then
		return cost
	end
	return math.floor(cost * (1.0 - d))
end

-- =============================================================================================
-- Snapshot rows and the mirror's events
-- =============================================================================================

--- A record as a snapshot row: { owner, offer moment (0: none), offer deadline, offer keys, entries,
--- picks, once keys }, an entry { key, ends, moment, credits (kind, n, kind, n ...) }.
function WarCards.to_row(owner: number, rec: any): { any }
	local entries = {}
	for _, e in rec.active do
		local credits = {}
		if e.left ~= nil then
			local kinds = {}
			for k in e.left do
				table.insert(kinds, k)
			end
			table.sort(kinds)
			for _, k in kinds do
				table.insert(credits, k)
				table.insert(credits, e.left[k])
			end
		end
		table.insert(entries, { e.key, e.ends, e.moment, credits })
	end
	local owned = {}
	for k in rec.owned do
		table.insert(owned, k)
	end
	table.sort(owned)
	local o = rec.offer
	return {
		owner,
		if o ~= nil then o.moment else 0,
		if o ~= nil then o.deadline else 0,
		if o ~= nil then table.clone(o.keys) else {},
		entries,
		rec.picks or 0,
		owned,
	}
end

--- Every owner's record from snapshot rows (nil / junk: none).
function WarCards.from_rows(rows: any): { [number]: any }
	local out = {}
	if type(rows) ~= "table" then
		return out
	end
	for _, row in rows do
		if type(row) ~= "table" or type(row[1]) ~= "number" then
			continue
		end
		local rec = WarCards.new_rec()
		local m = tonumber(row[2]) or 0
		if m > 0 and type(row[4]) == "table" then
			rec.offer = { moment = m, deadline = tonumber(row[3]) or 0, keys = table.clone(row[4]) }
		end
		for _, er in (if type(row[5]) == "table" then row[5] else {}) do
			if type(er) ~= "table" or type(er[1]) ~= "string" then
				continue
			end
			local left = nil
			local cr = er[4]
			if type(cr) == "table" and #cr >= 2 then
				left = {}
				for i = 1, #cr - 1, 2 do
					left[cr[i]] = tonumber(cr[i + 1]) or 0
				end
			end
			table.insert(rec.active, { key = er[1], ends = tonumber(er[2]) or 0, moment = tonumber(er[3]) or 0, left = left })
		end
		rec.picks = tonumber(row[6]) or 0
		for _, k in (if type(row[7]) == "table" then row[7] else {}) do
			rec.owned[k] = true
		end
		out[row[1]] = rec
	end
	return out
end

local function rec_of(cards: { [number]: any }, owner: number): any
	local r = cards[owner]
	if r == nil then
		r = WarCards.new_rec()
		cards[owner] = r
	end
	return r
end
WarCards.rec_of = rec_of

--- The mirror (GameState): an offer was dealt (Ev.CARD_OFFER: owner, moment, deadline, keys...).
function WarCards.on_offer(cards: { [number]: any }, e: { any })
	local keys = {}
	for i = 5, #e do
		if type(e[i]) == "string" then
			table.insert(keys, e[i])
		end
	end
	rec_of(cards, e[2]).offer = { moment = tonumber(e[3]) or 0, deadline = tonumber(e[4]) or 0, keys = keys }
end

--- The mirror: a card was taken (Ev.CARD: owner, key, tick, moment, auto).
function WarCards.on_pick(cards: { [number]: any }, e: { any })
	local rec = rec_of(cards, e[2])
	WarCards.add(rec, tostring(e[3]), tonumber(e[4]) or 0, tonumber(e[5]) or 0)
	rec.last = { key = e[3], tick = e[4], moment = e[5], auto = e[6] == 1 }
end

--- The mirror: timed cards ended at `tick` (Ev.CARD_END: owner, key, dropped). `dropped` = 1: that card
--- ended early (a shield its owner gave up by attacking).
function WarCards.on_end(cards: { [number]: any }, e: { any }, tick: number)
	local rec = rec_of(cards, e[2])
	if e[4] == 1 then
		WarCards.drop(rec, tostring(e[3]))
	else
		WarCards.expire(rec, tick)
	end
end

--- The mirror: a credit was spent (Ev.CARD_USE: owner, kind).
function WarCards.on_use(cards: { [number]: any }, e: { any })
	WarCards.use_credit(rec_of(cards, e[2]), tostring(e[3]))
end

--- The moment a match's next card comes (ticks), from when it began to be played.
function WarCards.next_moment_tick(playing_since: number, tick: number): number
	if playing_since < 0 then
		return -1
	end
	local el = math.max(0, tick - playing_since)
	return playing_since + (el // WarCards.EVERY_TICKS + 1) * WarCards.EVERY_TICKS
end

return WarCards
