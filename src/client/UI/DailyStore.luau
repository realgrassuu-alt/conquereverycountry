--!nonstrict
-- The daily challenges and the login streak (this fork, 2026-12-04; Data/Daily): this client's copy of
-- what the server's record says, and the presses that ask the server to pay. server/Progress sends the
-- state inside every OP.PROGRESS payload (`daily`, Data/Daily.state); a press goes out as OP.DAILY and
-- the answer is the next payload. The server decides everything: nothing here is trusted.
--
--   DailyStore.set(payload)            an OP.PROGRESS payload (UIRoot, with ProgressStore.set)
--   DailyStore.loaded()                a state has arrived
--   DailyStore.state()                 { day, n, claimed, streak = { day, claimed } } (do not write to it)
--   DailyStore.rows()                  { { slot, def, n, done, claimed } } today's three
--   DailyStore.claimable()             presses that wait (complete and unclaimed, + today's streak)
--   DailyStore.left()                  seconds to the next day (UTC midnight)
--   DailyStore.tick(session?)          the day ran out: the next day's state now, and ask the server
--   DailyStore.claim(session, slot)    ask for challenge `slot`'s Stars (false: could not ask)
--   DailyStore.claim_streak(session)   ask for today's streak Stars
--   DailyStore.pending(key)            a press waits for its answer (key: 1..3 or "streak")
--   DailyStore.changed                 Signal () after every change
--   DailyStore.completed               Signal ({ slot }) challenges the server now counts complete
--   DailyStore.paid                    Signal ({ { slot?, streak?, stars } }) what a claim just paid
local UITheme = require("./UITheme")
local UICtx = require("./UICtx")
local Signal = UITheme.core("Signal")
local Daily = UICtx.data("Daily")

local IS_ROBLOX = typeof(game) == "Instance"

--- OP.DAILY (shared/Net/Protocol), looked up now: some live sessions refuse requires later on (UICtx.prime)
local OP_DAILY: number? = nil
do
	local ok, P = pcall(function(): any
		if IS_ROBLOX then
			return require((game:GetService("ReplicatedStorage"):WaitForChild("Airfront") :: any).Net.Protocol) :: any
		end
		return (require :: any)("../../shared/Net/Protocol")
	end)
	if ok and type(P) == "table" and type(P.OP) == "table" then
		OP_DAILY = P.OP.DAILY
	end
end

local DailyStore = {}

--- Seconds a press waits for its answer before the button works again.
DailyStore.PENDING_S = 5.0
--- Seconds between two "sync" asks when the day runs out.
DailyStore.SYNC_GAP_S = 20.0

DailyStore.changed = Signal.new()
DailyStore.completed = Signal.new()
DailyStore.paid = Signal.new()

local _state: any = nil
--- os.clock() when the day runs out
local _reset_at = 0.0
local _pending: { [any]: number } = {}
local _sync_at = -math.huge

local function bools(v: any): { boolean }
	local out = {}
	for i = 1, Daily.SLOTS do
		out[i] = type(v) == "table" and v[i] == true
	end
	return out
end

local function nums(v: any): { number }
	local out = {}
	for i = 1, Daily.SLOTS do
		local x = if type(v) == "table" then v[i] else nil
		out[i] = if type(x) == "number" and x == x then math.max(0, math.floor(x)) else 0
	end
	return out
end

--- A state from the wire, made safe to read (nil when it is not one).
local function parse(v: any): any
	if type(v) ~= "table" or type(v.day) ~= "number" or v.day ~= v.day then
		return nil
	end
	local st = if type(v.streak) == "table" then v.streak else {}
	return {
		day = math.floor(v.day),
		left = math.clamp(tonumber(v.left) or Daily.DAY_S, 0, Daily.DAY_S),
		n = nums(v.n),
		claimed = bools(v.claimed),
		streak = {
			day = math.clamp(math.floor(tonumber(st.day) or 1), 1, Daily.STREAK_DAYS),
			claimed = st.claimed == true,
		},
	}
end

--- Takes state `s` and tells what changed against the one before.
local function take(s: any, from_server: boolean)
	local was = _state
	_state = s
	_reset_at = os.clock() + s.left
	local done, paid = {}, {}
	if from_server and was ~= nil and was.day == s.day then
		local defs = Daily.pick(s.day)
		for i, d in defs do
			if was.n[i] < d.goal and s.n[i] >= d.goal then
				table.insert(done, i)
			end
			if not was.claimed[i] and s.claimed[i] then
				table.insert(paid, { slot = i, stars = d.stars })
			end
		end
		if not was.streak.claimed and s.streak.claimed then
			table.insert(paid, { streak = s.streak.day, stars = Daily.STREAK[s.streak.day] or 0 })
		end
	end
	-- an answer has come: the presses it settled work again
	for i = 1, Daily.SLOTS do
		if s.claimed[i] then
			_pending[i] = nil
		end
	end
	if s.streak.claimed then
		_pending.streak = nil
	end
	DailyStore.changed:Fire()
	if #done > 0 then
		DailyStore.completed:Fire(done)
	end
	if #paid > 0 then
		DailyStore.paid:Fire(paid)
	end
end

function DailyStore.set(payload: any)
	if type(payload) ~= "table" then
		return
	end
	local s = parse(payload.daily)
	if s == nil then
		return
	end
	-- (a refused press also brings a payload: its button works again)
	table.clear(_pending)
	take(s, true)
end

function DailyStore.loaded(): boolean
	return _state ~= nil
end

function DailyStore.state(): any
	return _state
end

function DailyStore.left(): number
	if _state == nil then
		return 0
	end
	return math.max(0, _reset_at - os.clock())
end

--- Today's three: { slot, def, n, done, claimed }.
function DailyStore.rows(): { any }
	local out = {}
	if _state == nil then
		return out
	end
	for i, d in Daily.pick(_state.day) do
		local n = math.min(_state.n[i], d.goal)
		table.insert(out, { slot = i, def = d, n = n, done = n >= d.goal, claimed = _state.claimed[i] })
	end
	return out
end

function DailyStore.claimable(): number
	return Daily.claimable(_state)
end

function DailyStore.pending(key: any): boolean
	local t = _pending[key]
	if t == nil then
		return false
	end
	if os.clock() - t > DailyStore.PENDING_S then
		_pending[key] = nil
		return false
	end
	return true
end

local function send(session: any, ...: any): boolean
	local net = if session ~= nil and session.env ~= nil then session.env.net else nil
	if OP_DAILY == nil or net == nil or not net.connected or type(net.send) ~= "function" then
		return false
	end
	net.send(OP_DAILY, ...)
	return true
end

--- The day ran out (UTC midnight): the next day's state now (new challenges, the streak's next day) and
--- the server is asked for the real one. Call it now and then (the hub and the window do).
function DailyStore.tick(session: any?)
	if _state == nil or os.clock() < _reset_at then
		return
	end
	take(parse(Daily.roll(_state)), false)
	local t = os.clock()
	if session ~= nil and t - _sync_at >= DailyStore.SYNC_GAP_S then
		_sync_at = t
		send(session, "sync")
	end
end

function DailyStore.claim(session: any, slot: number): boolean
	if DailyStore.pending(slot) or not send(session, "claim", slot) then
		return false
	end
	_pending[slot] = os.clock()
	DailyStore.changed:Fire()
	return true
end

function DailyStore.claim_streak(session: any): boolean
	if DailyStore.pending("streak") or not send(session, "streak") then
		return false
	end
	_pending.streak = os.clock()
	DailyStore.changed:Fire()
	return true
end

--- Tests / Studio: forget everything.
function DailyStore.reset()
	_state = nil
	_reset_at = 0.0
	table.clear(_pending)
	_sync_at = -math.huge
end

return DailyStore
