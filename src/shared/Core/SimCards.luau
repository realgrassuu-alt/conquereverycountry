--!native
-- War cards in the Sim (this fork, round 5; the rules, the pool and the card record are Data/WarCards).
-- A mixin of the flattened Sim class, installed after SimArsenal. Off unless the match's config says
-- `cards = true` (or a table: { every = ticks, pick_ticks = n, nations = bool }): Session's solo /
-- campaign matches and MatchServer's public ones turn it on; the title, the tests and sim_bench do not,
-- and with it off nothing here runs and nothing the Sim does changes (every hook is `if self.cards_on`).
-- The offers use their own hash (WarCards.offer), never `self.rng`.
--
--   cards_tick()                 each PLAYING tick after the economy: timed cards that ended, a dropped
--                                shield, an offer out of time (public: the rarest is taken), a new moment
--   card_pick(id, moment, key)   the intent { type = "card", uid = moment, kind = key }: only a card of
--                                the offer standing for that moment is taken
--   set_card_perks(id, luck, extra)   the `card_luck` / `card_extra` boosters (Data/Arsenal, bit 0)
--   card_deal(id)                dev: an offer now (a moment of its own, numbered from DEV_MOMENT)
--   card_rows()                  the snapshot's `cards`
-- What the cards change, read by the hooks in the other parts (each a no-op at 1 / 0):
--   c_growth / c_cap / c_income  Sim._economy_tick (troop growth boost, max troops, passive gold) and
--                                add_bonus_gold here (trade, trains)
--   card_combat(at, tg)          SimAttacks._process_attack: defenders' loss, attackers' loss, speed
--   card_boat_tpt(id, tpt)       SimNaval.launch_boat
--   card_price / card_paid       SimStructures.try_build, SimWarships.build_warship, SimNukes.launch_nuke
--   the shield                   o_shield_until (SimState.shielded), its text here
-- Events (Core/Ev): CARD_OFFER (owner, moment, deadline, keys...), CARD (owner, key, tick, moment, auto),
-- CARD_END (owner, key, dropped), CARD_USE (owner, kind). All public: the mirror keeps every owner's
-- record (GameState.cards), the UI reads its own.
local Defs = require("./Defs")
local Ev = require("./Ev")
local Rules = require("./Rules")
local SimState = require("./SimState")
local WarCards = require("../Data/WarCards")
local Coop = require("../Net/Coop")

local filled = SimState.filled
local MAXO = Defs.MAX_OWNERS
local STRUCT_KINDS = SimState.STRUCT_KINDS
local KIND_HUMAN = Defs.KIND_HUMAN
local KIND_NATION = Defs.KIND_NATION

local SimCards = {}

--- A dev offer's moment numbers start here (never a real moment's).
SimCards.DEV_MOMENT = 100000

local function opt_num(t: any, key: string): number?
	local v = if type(t) == "table" then t[key] else nil
	return if type(v) == "number" and v == v then v else nil
end

function SimCards.install(C)
	function C:_init_cards(cfg: any)
		local want = if type(cfg) == "table" then cfg.cards else nil
		self.cards_on = want == true or type(want) == "table"
		if not self.cards_on then
			return
		end
		local seed = if type(cfg.seed) == "number" then Defs.trunc(cfg.seed) else 1
		self.card_seed = seed
		self.card_every = math.max(Defs.trunc(opt_num(want, "every") or WarCards.EVERY_TICKS), 10)
		local pt = opt_num(want, "pick_ticks")
		--- (a solo match pauses while its window is open: no clock in the Sim; a public one has PICK_TICKS)
		self.card_pick_ticks = if pt ~= nil then math.max(Defs.trunc(pt), 0)
			elseif self.solo then 0
			else WarCards.PICK_TICKS
		local nat = if type(want) == "table" then want.nations else nil
		self.card_nations = if type(nat) == "boolean" then nat else WarCards.NATIONS
		--- owner -> card record (Data/WarCards)
		self.card_recs = {} :: { [number]: any }
		--- owner -> { luck, extra }
		self.card_perks = {} :: { [number]: any }
		self.c_growth = filled(MAXO, 0.0)
		self.c_income = filled(MAXO, 0.0)
		self.c_cap = filled(MAXO, 0.0)
		self.c_attack = filled(MAXO, 1.0)
		self.c_defense = filled(MAXO, 1.0)
		self.c_speed = filled(MAXO, 1.0)
		self.c_boats = filled(MAXO, 1.0)
		self._card_next_end = math.huge
		--- owners holding a card shield (checked each tick: attacking someone drops it)
		self._card_shields = {} :: { number }
		self._card_dev_n = 0
	end

	function C:card_rec(id: number): any
		local r = self.card_recs[id]
		if r == nil then
			r = WarCards.new_rec()
			self.card_recs[id] = r
		end
		return r
	end

	function C:set_card_perks(id: number, luck: boolean?, extra: boolean?)
		if not self.cards_on or type(id) ~= "number" or id <= 0 or id >= MAXO then
			return
		end
		self.card_perks[id] = { luck = luck == true, extra = extra == true }
	end

	--- May `id` be dealt cards now: a nation or a player's nation, alive, on the map, not left behind.
	function C:_card_eligible(id: number): boolean
		if self.o_alive[id] == 0 or self.o_spawned[id] == 0 or self.o_tiles[id] <= 0 then
			return false
		end
		local k = self.o_kind[id]
		if k == KIND_HUMAN then
			return self.o_left[id] == 0
		end
		return k == KIND_NATION and self.card_nations
	end

	--- A person deals with an offer on screen; the AI (nations, bot players) takes its card at once.
	function C:_card_person(id: number): boolean
		return self.o_kind[id] == KIND_HUMAN and self.o_ai[id] == 0
	end

	-- =========================================================================================
	-- The clock
	-- =========================================================================================

	function C:cards_tick()
		local tick = self.tick
		if tick >= self._card_next_end then
			self:_card_expire_all()
		end
		if #self._card_shields > 0 then
			self:_card_check_shields()
		end
		if self.card_pick_ticks > 0 then
			for _, h in self.humans do
				local rec = self.card_recs[h]
				local o = if rec ~= nil then rec.offer else nil
				if o ~= nil and o.deadline > 0 and tick >= o.deadline then
					self:_card_auto(h)
				end
			end
		end
		local since = self.playing_since
		if since == nil or since < 0 then
			return
		end
		local el = tick - since
		if el > 0 and el % self.card_every == 0 then
			self:_card_moment(el // self.card_every)
		end
	end

	--- Moment `k`: every owner who may is dealt an offer (in id order); the AI (nations, bot players)
	--- only every WarCards.AI_EVERY-th moment, the first one included (2026-12-04 balance).
	function C:_card_moment(k: number)
		local ai_every = math.max(1, WarCards.AI_EVERY or 1)
		local ai_now = (k - 1) % ai_every == 0
		for id = 1, self.owner_total do
			if self:_card_eligible(id) and (ai_now or self:_card_person(id)) then
				self:_card_deal(id, k)
				-- (round 6 perf: a moment deals to every nation at once, 10-17 ms of one tick on a PC; a
				-- local match's step may stop between two deals and go on next frame. No-op elsewhere)
				Coop.check()
			end
		end
	end

	--- Owner `id`'s offer for moment `k` (`odds_at`: that moment's odds instead, a dev offer). The AI
	--- takes its card at once; a person's offer stands (Ev.CARD_OFFER). Returns the keys dealt.
	function C:_card_deal(id: number, k: number, odds_at: number?): { string }
		local rec = self:card_rec(id)
		if rec.offer ~= nil then
			-- (an offer still open from before: its card is taken first)
			self:_card_auto(id)
		end
		local keys = WarCards.offer(self.card_seed, id, k, self.card_perks[id], rec.owned, odds_at)
		if #keys == 0 then
			return keys
		end
		if not self:_card_person(id) then
			local key = WarCards.choose(keys, true)
			if key ~= nil then
				self:_card_take(id, key, k, true)
			end
			return keys
		end
		local deadline = if self.card_pick_ticks > 0 then self.tick + self.card_pick_ticks else 0
		rec.offer = { moment = k, keys = keys, deadline = deadline }
		local e = { Ev.CARD_OFFER, id, k, deadline }
		for _, key in keys do
			table.insert(e, key)
		end
		self:ev(e)
		return keys
	end

	--- Dev: an offer for `id` now, whatever the clock (a moment of its own, numbered from DEV_MOMENT;
	--- the odds of moment `odds_at`, else of the next real moment). Returns the keys, or nil.
	function C:card_deal(id: number, odds_at: number?): { string }?
		if not self.cards_on or id <= 0 or id > self.owner_total or not self:_card_eligible(id) then
			return nil
		end
		self._card_dev_n += 1
		local since = math.max(self.playing_since or 0, 0)
		local at = odds_at or math.max(1, (self.tick - since) // self.card_every + 1)
		return self:_card_deal(id, SimCards.DEV_MOMENT + self._card_dev_n, at)
	end

	--- Nobody chose: the rarest card without a downside is taken.
	function C:_card_auto(id: number)
		local rec = self.card_recs[id]
		local o = if rec ~= nil then rec.offer else nil
		if o == nil then
			return
		end
		local key = WarCards.choose(o.keys, false)
		if key == nil then
			rec.offer = nil
			return
		end
		self:_card_take(id, key, o.moment, true)
	end

	--- The intent: card `key` of the offer for `moment`. False (nothing happens) for anything else.
	function C:card_pick(id: number, moment: number, key: string): boolean
		if not self.cards_on or id <= 0 or id > self.owner_total then
			return false
		end
		local rec = self.card_recs[id]
		local o = if rec ~= nil then rec.offer else nil
		if o == nil or o.moment ~= moment or type(key) ~= "string" or table.find(o.keys, key) == nil then
			return false
		end
		self:_card_take(id, key, moment, false)
		return true
	end

	-- =========================================================================================
	-- Taking a card
	-- =========================================================================================

	function C:_card_take(id: number, key: string, moment: number, auto: boolean)
		local c = WarCards.get(key)
		local rec = self:card_rec(id)
		if c == nil then
			rec.offer = nil
			return
		end
		local tick = self.tick
		local entry = WarCards.add(rec, key, tick, moment)
		self:ev({ Ev.CARD, id, key, tick, moment, if auto then 1 else 0 })
		local old_cap = self.c_cap[id]
		self:_card_refresh(id)
		if entry ~= nil and entry.ends > 0 and entry.ends < self._card_next_end then
			self._card_next_end = entry.ends
		end
		local now = c.now
		if now ~= nil then
			if now.gold_s ~= nil then
				local per_s = math.max(0.0, self.o_income[id] + self.o_bonus_rate[id])
				local gold = math.max(now.gold_min or 0, per_s * now.gold_s)
				self.o_gold[id] += math.floor(gold)
			end
			if now.troops ~= nil then
				-- (a share of the max troops with this card's room in it: the cap follows next tick)
				local cap = self.o_cap[id] * (1.0 + self.c_cap[id]) / (1.0 + old_cap)
				self.o_troops[id] += math.floor(cap * now.troops)
			end
		end
		if c.mods ~= nil and (c.mods.shield or 0) > 0 and entry ~= nil then
			self.o_shield_until[id] = math.max(self.o_shield_until[id], entry.ends)
			if table.find(self._card_shields, id) == nil then
				table.insert(self._card_shields, id)
			end
		end
		self._force_stats = true
		if c.rarity == "legend" then
			self:_card_news(id, c)
		end
	end

	--- A rival drew a legend card: a line in the feed of every person it concerns (allied, bordering, or
	--- a top-5 nation).
	function C:_card_news(id: number, c: any)
		local top = self:top_owners()
		for _, h in self.humans do
			if h == id or self.o_alive[h] == 0 or self.o_left[h] == 1 or self.o_ai[h] == 1 then
				continue
			end
			if self:news_relevant(h, id, 0, top) then
				self:msg(h, Defs.MSG_INFO, string.format("%s drew a legend card: %s", self.o_name[id], c.name))
			end
		end
	end

	--- The owner's summed card mods into the per-owner numbers the hooks read; the passive gold at once.
	function C:_card_refresh(id: number)
		local rec = self.card_recs[id]
		local m = WarCards.mods(rec, self.tick)
		self.c_growth[id] = m.growth
		self.c_income[id] = m.income
		self.c_cap[id] = m.cap
		self.c_attack[id] = 1.0 + m.attack
		self.c_defense[id] = 1.0 + m.defense
		self.c_speed[id] = 1.0 + m.speed
		self.c_boats[id] = 1.0 + m.boats
		-- (Sim._economy_tick does this once a second: a card works from its own tick)
		if self.o_spawned[id] == 1 and self.o_alive[id] == 1 then
			local inc = Rules.passive_income(self.o_kind[id], self.o_tiles[id], self.o_alevel[id * STRUCT_KINDS + Defs.S_BANK])
			if m.income ~= 0 then
				inc *= math.max(0.0, 1.0 + m.income)
			end
			self.o_income[id] = inc
		end
	end

	function C:_card_expire_all()
		local tick = self.tick
		local nxt = math.huge
		for id = 1, self.owner_total do
			local rec = self.card_recs[id]
			if rec == nil or #rec.active == 0 then
				continue
			end
			local gone = WarCards.expire(rec, tick)
			if #gone > 0 then
				for _, key in gone do
					self:ev({ Ev.CARD_END, id, key, 0 })
				end
				self:_card_refresh(id)
			end
			local e = WarCards.next_end(rec)
			if e < nxt then
				nxt = e
			end
		end
		self._card_next_end = nxt
	end

	--- A shield whose owner attacked someone (SimAttacks dropped o_shield_until) or that ran out.
	function C:_card_check_shields()
		local tick = self.tick
		local keep = {}
		for _, id in self._card_shields do
			local rec = self.card_recs[id]
			local e = WarCards.entry_with(rec, "shield", tick)
			if e == nil then
				continue
			end
			if self.o_shield_until[id] < e.ends then
				WarCards.drop(rec, e.key)
				self:ev({ Ev.CARD_END, id, e.key, 1 })
				self:_card_refresh(id)
				if WarCards.entry_with(rec, "shield", tick) ~= nil then
					table.insert(keep, id)
				end
				continue
			end
			table.insert(keep, id)
		end
		self._card_shields = keep
	end

	-- =========================================================================================
	-- Hooks for the other parts
	-- =========================================================================================

	--- The attacker's attack (defenders' loss), the defender's defense (attackers' loss) and the
	--- attacker's speed multipliers (1: no card).
	function C:card_combat(at: number, tg: number): (number, number, number)
		return self.c_attack[at], if tg > 0 then self.c_defense[tg] else 1.0, self.c_speed[at]
	end

	--- A transport's ticks a tile x100 with its owner's cards.
	function C:card_boat_tpt(id: number, tpt: number): number
		local b = self.c_boats[id]
		if b == 1.0 then
			return tpt
		end
		return math.max(1, math.floor(tpt / b + 0.5))
	end

	--- What `kind` costs `id` with its cards (a credit: nothing; a discount: less).
	function C:card_price(id: number, kind: string, cost: number): number
		local rec = self.card_recs[id]
		if rec == nil then
			return cost
		end
		return WarCards.price(rec, kind, cost, self.tick)
	end

	--- `kind` was just paid for: a credit of it is spent (CARD_USE: the mirror spends the same one).
	function C:card_paid(id: number, kind: string)
		local rec = self.card_recs[id]
		if rec == nil or not WarCards.has_credit(rec, kind) then
			return
		end
		WarCards.use_credit(rec, kind)
		self:ev({ Ev.CARD_USE, id, kind })
	end

	--- The snapshot's rows (every owner with a record).
	function C:card_rows(): { any }
		local out = {}
		for id = 1, self.owner_total do
			local rec = self.card_recs[id]
			if rec ~= nil then
				table.insert(out, WarCards.to_row(id, rec))
			end
		end
		return out
	end

	-- A card shield says so (SimState's text is a spawn shield's).
	local prev_shield_text = C.shield_text
	function C:shield_text(id: number): string
		if self.cards_on and WarCards.entry_with(self.card_recs[id], "shield", self.tick) ~= nil then
			local s = math.max(1, math.ceil((self.o_shield_until[id] - self.tick) / Rules.TICK_RATE))
			return string.format("%s has a shield: you can attack them in %d s", self.o_name[id], s)
		end
		return prev_shield_text(self, id)
	end

	-- Trade and train gold follow the income cards too.
	local prev_bonus = C.add_bonus_gold
	function C:add_bonus_gold(id: number, amount: number, tile: number?)
		if self.cards_on and id > 0 and amount > 0 then
			local m = self.c_income[id]
			if m ~= nil and m ~= 0 then
				amount *= math.max(0.0, 1.0 + m)
			end
		end
		return prev_bonus(self, id, amount, tile)
	end
end

return SimCards
