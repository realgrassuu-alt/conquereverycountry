--!strict
-- Which place is which (OURS, 2026-12-04). The owner publishes the SAME build to two places of universe
-- 10773823004: the start place, HUB (the title, solo matches, the campaign, the public lobby list), and the
-- play place, PLAY (every public lobby's reserved match server is made there). The owner: "heres the game id
-- for the play place, 97800069016389 ... so ppl can play gamemodes like world/public match".
-- In any other place (a copy, a test place) both answers are the current place: upstream's one-place setup,
-- where a match is a reserved server of the same place.

local Places = {}

Places.HUB = 107897816258319
Places.PLAY = 97800069016389

--- True when `place_id` is one of the two (the two-place setup applies).
function Places.split(place_id: number): boolean
	return place_id == Places.HUB or place_id == Places.PLAY
end

--- Where a public match's reserved server is made.
function Places.match_place(place_id: number): number
	return if Places.split(place_id) then Places.PLAY else place_id
end

--- Where players go back to after a match (and where a hub hop lands).
function Places.hub_place(place_id: number): number
	return if Places.split(place_id) then Places.HUB else place_id
end

--- True when a server of `place_id` may be a public hub (the play place only hosts matches).
function Places.is_hub_place(place_id: number): boolean
	return Places.hub_place(place_id) == place_id
end

return Places
