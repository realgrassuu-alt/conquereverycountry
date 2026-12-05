--!strict
-- The Rofront Staging experience (2026-10-04: a separate game to test changes in before they go to
-- prod): its universe id, for what differs there (Data/Products' ids, the game menu's
-- "Replay as new player").
local Staging = {}

--- Rofront Staging's universe id.
Staging.UNIVERSE = 0 -- (this fork has no staging universe; upstream's was removed)

--- True in the Rofront Staging experience.
function Staging.here(): boolean
	-- (UNIVERSE 0 = none: an unpublished Studio place also reports GameId 0 and must not count as staging)
	return Staging.UNIVERSE ~= 0 and typeof(game) == "Instance" and (game :: any).GameId == Staging.UNIVERSE
end

return Staging
