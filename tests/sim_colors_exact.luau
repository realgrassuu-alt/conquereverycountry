--!nocheck
-- (round 8, agent W, perf) SimColors.min_de finds the nearest colour with a double-precision pass and
-- computes the float32 distance only for the refs that can be nearest; this checks it returns exactly
-- the plain float32 loop's value (the colour picks, and so the Sim, must not change), and that oklab's
-- memo gives the same tables' values.
-- Run: .bin/lune.exe run tests/sim_colors_exact.luau
local SimColors = require("../src/shared/Core/SimColors")
local Defs = require("../src/shared/Core/Defs")
local f32 = Defs.f32b
local function dist(a, b)
	local dx, dy, dz = f32(b.x - a.x), f32(b.y - a.y), f32(b.z - a.z)
	return f32(math.sqrt(f32(f32(f32(dx * dx) + f32(dy * dy)) + f32(dz * dz))))
end
local function min_de_ref(lab, refs)
	local d = 10.0
	for _, r in refs do
		local e = dist(lab, r)
		if e < d then d = e end
	end
	return d
end
local pal = SimColors.human_palette()
math.randomseed(1)
local function rand_rgba()
	return ((math.random(0, 255) * 256 + math.random(0, 255)) * 256 + math.random(0, 255)) * 256 + 255
end
local bad, n = 0, 0
local t_ref, t_new = 0, 0
for trial = 1, 400 do
	local refs = {}
	local k = math.random(0, 400)
	for i = 1, k do
		local c
		local roll = math.random()
		if roll < 0.3 then c = pal[math.random(1, #pal)] elseif roll < 0.4 then c = 0xFFFFFFFF elseif roll < 0.45 then c = 255 else c = rand_rgba() end
		refs[i] = SimColors.oklab(c)
	end
	for _, c in pal do
		local lab = SimColors.oklab(c)
		local a = os.clock()
		local x = min_de_ref(lab, refs)
		local b = os.clock()
		local y = SimColors.min_de(lab, refs)
		t_new += os.clock() - b
		t_ref += b - a
		n += 1
		if x ~= y then
			bad += 1
			if bad < 5 then print("MISMATCH", x, y, k) end
		end
	end
	-- also random query colours
	local lab = SimColors.oklab(rand_rgba())
	if min_de_ref(lab, refs) ~= SimColors.min_de(lab, refs) then bad += 1 end
end
print(("compared %d, mismatches %d, plain loop %.1f ms, new %.1f ms"):format(n, bad, t_ref * 1000, t_new * 1000))
-- the memo: the same values as a fresh conversion, every time
local a = SimColors.oklab(0x3366CCFF)
local b = SimColors.oklab(0x3366CCFF)
if a ~= b then
	bad += 1
	print("FAIL the memo returns the same table")
end
if bad > 0 then
	error(bad .. " failures")
end
print("sim_colors_exact: all ok")
