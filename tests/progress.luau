--!nocheck
-- server/Progress (this fork): passport stamps and story mission stars in a store of their own, every
-- write a merge, every milestone paid once. Run: .bin/lune run tests/progress.luau
require("./prelude")
local Progress = require("../src/server/Progress")
local Passport = require("../src/shared/Data/Passport")
local Campaign = require("../src/shared/Data/Campaign")

local fails = 0
local function expect(cond: any, what: string)
	if cond then
		print("  ok   " .. what)
	else
		fails += 1
		print("FAIL " .. what)
	end
end

-- a DataStore that is a table; `fail` makes the next N calls error
local function fake_store()
	local s = { data = {}, reads = 0, writes = 0, calls = 0, fail = 0 }
	-- lihfolk-ignore: datastore-no-pcall (the fake store's own method, not a call to a DataStore)
	function s:GetAsync(key)
		self.reads += 1
		if self.fail > 0 then
			self.fail -= 1
			error("store down")
		end
		return self.data[key]
	end
	-- lihfolk-ignore: datastore-no-pcall (the fake store's own method, not a call to a DataStore)
	function s:UpdateAsync(key, fn)
		self.calls += 1
		if self.fail > 0 then
			self.fail -= 1
			error("store down")
		end
		local v = fn(self.data[key])
		if v ~= nil then
			self.writes += 1
			-- (a store keeps a copy, not the caller's table)
			local copy = { stamps = table.clone(v.stamps), campaign = table.clone(v.campaign), paid = table.clone(v.paid) }
			if v.daily ~= nil then
				copy.daily = { day = v.daily.day, n = table.clone(v.daily.n) }
			end
			self.data[key] = copy
		end
		return v
	end
	return s
end

local codes = {}
for _, c in Passport.COUNTRIES do
	table.insert(codes, c.code)
end
local function first_n(n: number, from: number?): { string }
	return table.move(codes, from or 1, (from or 1) + n - 1, 1, {})
end

local store, sent, paid
local function setup()
	Progress.reset()
	store = fake_store()
	sent, paid = {}, {}
	Progress.configure({
		datastore = store,
		send = function(player, payload)
			table.insert(sent, { player = player, payload = payload })
		end,
		add_stars = function(player, n)
			table.insert(paid, { player = player, n = n })
			return true, n
		end,
		log = function() end,
		warn = function() end,
	})
end
local function total_paid(): number
	local n = 0
	for _, p in paid do
		n += p.n
	end
	return n
end
local function milestone(key: string): any
	for _, m in Passport.MILESTONES do
		if m.key == key then
			return m
		end
	end
	return nil
end

-- ---------------------------------------------------------------------------------------------
print("load and stamp")
setup()
local alice = { UserId = 11, Name = "alice" }
Progress.load(alice)
expect(#sent == 1 and #sent[1].payload.stamps == 0, "a new player's record is sent empty")
local new = Progress.stamp(alice, { string.lower(codes[1]), codes[2], "ZZ", 5, codes[2] })
expect(#new == 2 and new[1] == codes[1] and new[2] == codes[2], "valid codes are stamped once, in any case; junk is dropped")
local last = sent[#sent].payload
expect(#last.stamps == 2 and last.new_stamps ~= nil and #last.new_stamps == 2, "the payload names the new stamps")
local first = milestone("first")
expect(first ~= nil and total_paid() == first.stars, "the first country's Stars are paid")
expect(last.rewards ~= nil and last.rewards[1].key == "passport:first", "and the payload says which milestone")
expect(store.data.u11.paid["passport:first"] == true, "the paid key is in the stored record")

local calls = store.calls
expect(#Progress.stamp(alice, { codes[1], codes[2] }) == 0 and store.calls == calls, "stamps the record has cost no request")

-- ---------------------------------------------------------------------------------------------
print("merge: another server's write is kept")
store.data.u11.stamps[codes[40]] = true -- (a match server stamped it meanwhile)
new = Progress.stamp(alice, { codes[3] })
expect(#new == 1 and store.data.u11.stamps[codes[40]] == true and store.data.u11.stamps[codes[1]] == true, "a write adds to what the store holds")
expect(#sent[#sent].payload.stamps == 4, "and this server's copy has the other server's stamp now")
-- (daily challenges: today's progress rides in the record; a stamp's write keeps it)
store.data.u11.daily = { day = 20000, n = { 2, 0, 1 } }
Progress.stamp(alice, { codes[4] })
local dl = store.data.u11.daily
expect(dl ~= nil and dl.day == 20000 and dl.n[1] == 2 and dl.n[3] == 1, "a stamp's write keeps the daily progress")
expect(type(sent[#sent].payload.daily) == "table", "the payload carries the daily state")

-- ---------------------------------------------------------------------------------------------
print("milestones pay once")
setup()
Progress.load(alice)
Progress.stamp(alice, first_n(10))
local ten = milestone("count_10")
local after_ten = total_paid()
expect(ten ~= nil and after_ten >= first.stars + ten.stars, "ten countries pay the first and the ten")
-- the server forgets the player (they left), then they come back and conquer the same ten
Progress.release(alice)
Progress.load(alice)
Progress.stamp(alice, first_n(10))
expect(total_paid() == after_ten, "the same ten again pay nothing")
-- a stamp from a server that never read the record (no local copy): the store's paid keys decide
Progress.release(alice)
local bob_copy = { UserId = 11, Name = "alice again" }
Progress.stamp(bob_copy, first_n(10))
expect(total_paid() == after_ten, "a server without the record pays nothing either")
Progress.stamp(bob_copy, first_n(1, 11))
expect(total_paid() == after_ten, "the eleventh country reaches no milestone")

-- ---------------------------------------------------------------------------------------------
print("a solo report's stamps are capped by real time")
setup()
local carl = { UserId = 12, Name = "carl" }
Progress.load(carl)
Progress.result(carl, { codes = first_n(30) }, 0.5, {})
local limit = Progress.STAMPS_FLOOR + math.floor(0.5 * Progress.STAMPS_PER_MIN)
expect(Passport.count(store.data.u12.stamps) == limit, "30 claimed in half a minute: " .. limit .. " taken")
Progress.result(carl, { codes = first_n(30) }, nil, nil)
expect(Passport.count(store.data.u12.stamps) == 30, "a public match's codes (no real minutes) are taken whole")
Progress.result(carl, { codes = {} }, 5, {})
Progress.result(carl, nil, 5, {})
expect(Passport.count(store.data.u12.stamps) == 30, "an empty or missing result changes nothing")

-- ---------------------------------------------------------------------------------------------
print("missions")
setup()
local dana = { UserId = 13, Name = "dana" }
Progress.load(dana)
local l1, l2 = Campaign.LEVELS[1], Campaign.LEVELS[2]
expect(Progress.mission(dana, { level = l2.id, won = true, stars = 3, minutes = 1 }, 10) == 0, "the second mission is locked before the first")
expect(Progress.mission(dana, { level = l1.id, won = true, stars = 3, minutes = 1 }, 0.2) == 0, "a win faster than the real-time floor is refused")
expect(Progress.mission(dana, { level = l1.id, won = false, stars = 3, minutes = 1 }, 10) == 0, "a lost mission gives nothing")
expect(Progress.mission(dana, { level = "nope", won = true, stars = 3, minutes = 1 }, 10) == 0, "an unknown mission gives nothing")
expect(total_paid() == 0 and store.data.u13 == nil, "none of those wrote or paid")
-- a slow win: one star
local slow = l1.par_minutes.two + 5
expect(Progress.mission(dana, { level = l1.id, won = true, stars = 3, minutes = slow }, 10) == 1, "a slow win keeps one star, whatever the claim says")
local pay1 = Campaign.reward(l1.id, 0, 1)
expect(total_paid() == pay1 and pay1 > 0, "the first clear pays")
expect(sent[#sent].payload.campaign[l1.id] == 1 and sent[#sent].payload.rewards[1].key == "mission:" .. l1.id, "the payload has the star and the reward")
-- the same again: nothing
calls = store.calls
expect(Progress.mission(dana, { level = l1.id, won = true, stars = 1, minutes = slow }, 10) == 1 and store.calls == calls, "the same result again costs no request")
-- a fast win: three stars, the difference is paid
expect(Progress.mission(dana, { level = l1.id, won = true, stars = 3, minutes = 0.5 }, 10) == 3, "a fast win takes it to three")
expect(total_paid() == pay1 + Campaign.reward(l1.id, 1, 3), "and pays the two stars more")
expect(Progress.mission(dana, { level = l1.id, won = true, stars = 2, minutes = 0.5 }, 10) == 3 and store.data.u13.campaign[l1.id] == 3, "a worse result never lowers the record")
expect(Progress.mission(dana, { level = l2.id, won = true, stars = 1, minutes = 60 }, 10) == 1, "the second mission is open now")
-- through a solo report
local l3 = Campaign.LEVELS[3]
Progress.result(dana, { codes = {} }, 12, { campaign = { level = l3.id, won = true, stars = 1, minutes = 60 } })
expect(store.data.u13.campaign[l3.id] == 1, "a solo report's campaign claim is taken")

-- ---------------------------------------------------------------------------------------------
print("the store failing")
setup()
local erin = { UserId = 14, Name = "erin" }
store.fail = 1
Progress.load(erin)
expect(#sent == 1, "a read that fails once is tried again")
store.fail = 99
expect(#Progress.stamp(erin, { codes[1] }) == 0 and total_paid() == 0, "a write that keeps failing stamps nothing and pays nothing")
store.fail = 0
expect(#Progress.stamp(erin, { codes[1] }) == 1 and total_paid() == first.stars, "the next try works")
Progress.release(erin)
local n_sent = #sent
Progress.stamp(erin, { codes[2] })
expect(#sent == n_sent and store.data.u14.stamps[codes[2]] == true, "after the player left: written, not sent")

print(if fails == 0 then "progress: all ok" else ("progress: " .. fails .. " FAILED"))
if fails > 0 then
	error("progress tests failed")
end
