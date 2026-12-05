-- Sums up tools/balance/pace.luau runs: reads every file given (or every *.txt in a folder) for its
-- PACE row and prints one line: matches, how many ended, match length (median, quartiles, mean; an open
-- match counts as its full length), the leader's share at 2 / 5 / 10 min (median), nations alive at
-- 5 / 10 min (median), and with a seat bot its share at 5 / 10 min and how often it won.
--   .bin/lune.exe run tools/balance/pace_sum.luau -- <tag> <file or folder> [...]
local fs = require("@lune/fs")
local process = require("@lune/process")

local args = table.clone(process.args)
if args[1] == "--" then
	table.remove(args, 1)
end
local tag = args[1] or "?"
local files = {}
for i = 2, #args do
	local p = args[i]
	if fs.isDir(p) then
		for _, n in fs.readDir(p) do
			if string.match(n, "%.txt$") then
				table.insert(files, p .. "/" .. n)
			end
		end
	elseif fs.isFile(p) then
		table.insert(files, p)
	end
end

local rows = {}
for _, f in files do
	for line in string.gmatch(fs.readFile(f), "[^\n]+") do
		if string.sub(line, 1, 5) == "PACE " then
			local w = {}
			for x in string.gmatch(line, "%S+") do
				table.insert(w, x)
			end
			table.insert(rows, w)
		end
	end
end

local function median(t: { number }): number?
	if #t == 0 then
		return nil
	end
	table.sort(t)
	local n = #t
	return if n % 2 == 1 then t[(n + 1) // 2] else (t[n // 2] + t[n // 2 + 1]) / 2
end
local function quart(t: { number }, q: number): number?
	if #t == 0 then
		return nil
	end
	table.sort(t)
	local pos = 1 + (#t - 1) * q
	local lo = math.floor(pos)
	local hi = math.min(lo + 1, #t)
	return t[lo] + (t[hi] - t[lo]) * (pos - lo)
end
local function fmt(v: number?): string
	return if v == nil then "-" else string.format("%.1f", v)
end

local len, over = {}, 0
local s = { {}, {}, {}, {}, {}, {} } -- 2 / 5 / 10 / 15 / 20 / 30 min (an ended match counts 80)
local a5, a10 = {}, {}
local b5, b10, bwins, bbest = {}, {}, 0, {}
local sum = 0
for _, w in rows do
	local m = tonumber(w[5]) or 0
	table.insert(len, m)
	sum += m
	if w[4] == "over" then
		over += 1
	end
	for k, col in { 6, 7, 8, 15, 16, 17 } do
		local v = w[col]
		if v == "end" then
			table.insert(s[k], 80)
		elseif tonumber(v) then
			table.insert(s[k], tonumber(v))
		end
	end
	if tonumber(w[9]) then
		table.insert(a5, tonumber(w[9]))
	end
	if tonumber(w[10]) then
		table.insert(a10, tonumber(w[10]))
	end
	if tonumber(w[11]) then
		table.insert(b5, tonumber(w[11]))
	end
	if tonumber(w[12]) then
		table.insert(b10, tonumber(w[12]))
	end
	if w[11] ~= "-" then
		table.insert(bbest, tonumber(w[13]) or 0)
	end
	if w[14] == "B" then
		bwins += 1
	end
end
local n = #rows
local out = string.format(
	"%-18s n %2d ended %2d | length med %s [%s-%s] mean %s min | leader 2/5/10/15/20/30 min %s / %s / %s / %s / %s / %s %% | alive 5/10 %s / %s",
	tag,
	n,
	over,
	fmt(median(table.clone(len))),
	fmt(quart(table.clone(len), 0.25)),
	fmt(quart(table.clone(len), 0.75)),
	fmt(if n > 0 then sum / n else nil),
	fmt(median(s[1])),
	fmt(median(s[2])),
	fmt(median(s[3])),
	fmt(median(s[4])),
	fmt(median(s[5])),
	fmt(median(s[6])),
	fmt(median(a5)),
	fmt(median(a10))
)
if #bbest > 0 then
	out ..= string.format(
		" | bot 5/10 %s / %s %%, best %s %%, won %d/%d",
		fmt(median(b5)),
		fmt(median(b10)),
		fmt(median(bbest)),
		bwins,
		#bbest
	)
end
print(out)
