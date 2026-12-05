--!nonstrict
-- This fork: what the player keeps between matches that upstream RoWorld does not have.
--   * Passport stamps: the countries this player has conquered (Data/Passport)
--   * Campaign stars: the best result of each story mission (Data/Campaign)
-- The server owns the record (server/Progress, its own DataStore) and sends it whole with OP.PROGRESS:
-- on join and after every change. This module is the client's copy; windows read it and listen to
-- `changed`. Nothing here is trusted by the server.
--
--   ProgressStore.set(payload)       OP.PROGRESS: { stamps = { "FR", ... }, campaign = { [id] = stars },
--                                    new_stamps = { "FR" }?, rewards = { { key, label, stars } }? }
--   ProgressStore.loaded()           the first payload has arrived
--   ProgressStore.stamps()           { [CODE] = true }   (upper-case ISO codes; do not write to it)
--   ProgressStore.count()            how many stamps
--   ProgressStore.has(code)
--   ProgressStore.campaign()         { [level_id] = stars 1..3 }   (do not write to it)
--   ProgressStore.fresh()            { CODE } stamps that arrived since mark_seen() (oldest first)
--   ProgressStore.mark_seen()        the Passport window showed them
--   ProgressStore.last_rewards()     { { key, label, stars } } of the last payload (or {})
--   ProgressStore.changed            Signal: fires () after every set()
--   ProgressStore.stamped            Signal: fires (codes: { CODE }, rewards) when a payload brings new stamps
local UITheme = require("./UITheme")
local Signal = UITheme.core("Signal")

local ProgressStore = {}

ProgressStore.changed = Signal.new()
ProgressStore.stamped = Signal.new()

local _loaded = false
local _stamps: { [string]: boolean } = {}
local _count = 0
local _campaign: { [string]: number } = {}
local _fresh: { string } = {}
local _rewards: { any } = {}

local function code_of(v: any): string?
	if type(v) ~= "string" or #v < 2 or #v > 3 then
		return nil
	end
	return string.upper(v)
end

function ProgressStore.set(payload: any)
	if type(payload) ~= "table" then
		return
	end
	local was_loaded = _loaded
	local stamps: { [string]: boolean } = {}
	local n = 0
	if type(payload.stamps) == "table" then
		for _, v in payload.stamps do
			local c = code_of(v)
			if c ~= nil and not stamps[c] then
				stamps[c] = true
				n += 1
			end
		end
	end
	local new: { string } = {}
	if was_loaded then
		-- (what this payload added: the server's own list when it sends one, else the difference)
		local listed = if type(payload.new_stamps) == "table" then payload.new_stamps else nil
		if listed ~= nil then
			for _, v in listed do
				local c = code_of(v)
				if c ~= nil and stamps[c] and not _stamps[c] then
					table.insert(new, c)
				end
			end
		else
			for c in stamps do
				if not _stamps[c] then
					table.insert(new, c)
				end
			end
			table.sort(new)
		end
	end
	_stamps, _count = stamps, n
	local camp: { [string]: number } = {}
	if type(payload.campaign) == "table" then
		for id, s in payload.campaign do
			if type(id) == "string" and type(s) == "number" then
				camp[id] = math.clamp(math.floor(s), 0, 3)
			end
		end
	end
	_campaign = camp
	_rewards = {}
	if type(payload.rewards) == "table" then
		for _, r in payload.rewards do
			if type(r) == "table" and type(r.stars) == "number" then
				table.insert(_rewards, {
					key = tostring(r.key or ""),
					label = tostring(r.label or ""),
					stars = math.max(0, math.floor(r.stars)),
				})
			end
		end
	end
	for _, c in new do
		table.insert(_fresh, c)
	end
	_loaded = true
	ProgressStore.changed:Fire()
	if #new > 0 then
		ProgressStore.stamped:Fire(new, _rewards)
	end
end

function ProgressStore.loaded(): boolean
	return _loaded
end

function ProgressStore.stamps(): { [string]: boolean }
	return _stamps
end

function ProgressStore.count(): number
	return _count
end

function ProgressStore.has(code: string): boolean
	return _stamps[string.upper(code)] == true
end

function ProgressStore.campaign(): { [string]: number }
	return _campaign
end

function ProgressStore.fresh(): { string }
	return table.clone(_fresh)
end

function ProgressStore.mark_seen()
	table.clear(_fresh)
end

function ProgressStore.last_rewards(): { any }
	return _rewards
end

--- Tests / Studio: forget everything.
function ProgressStore.reset()
	_loaded = false
	_stamps, _count, _campaign = {}, 0, {}
	table.clear(_fresh)
	_rewards = {}
end

return ProgressStore
