-- Data/Places: the two-place setup (OURS, 2026-12-04). Public matches are made in the play place, players
-- go back to the hub place; any other place keeps upstream's one-place setup.
local Places = require("../src/shared/Data/Places")

local failures = 0
local function expect(cond: boolean, name: string)
	if cond then
		print("  ok   " .. name)
	else
		failures += 1
		print("FAIL " .. name)
	end
end

local HUB, PLAY, OTHER = 107897816258319, 97800069016389, 123
expect(Places.HUB == HUB and Places.PLAY == PLAY, "the owner's ids")
expect(Places.match_place(HUB) == PLAY, "hub: matches go to the play place")
expect(Places.match_place(PLAY) == PLAY, "play: a match made there stays there")
expect(Places.hub_place(PLAY) == HUB, "play: back to the hub place")
expect(Places.hub_place(HUB) == HUB, "hub: hops stay in the hub place")
expect(Places.match_place(OTHER) == OTHER and Places.hub_place(OTHER) == OTHER, "another place: one place, as upstream")
expect(Places.is_hub_place(HUB) and not Places.is_hub_place(PLAY) and Places.is_hub_place(OTHER), "only the play place is never a hub")

if failures > 0 then
	error(failures .. " failures")
end
print("places: all passed")
