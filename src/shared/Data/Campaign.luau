--!strict
-- This fork: the story Campaign (solo), "The Whiteout". Ten missions in three acts, one on each map, the
-- last on the World map; a cast of fourteen; a cutscene before and after every mission, each step of it
-- with a `stage` (what the map board behind the dialogue shows), and two endings.
--
-- The story, played STRAIGHT since 2026-12-04 (the owner: "campaign make it more serious and stop
-- saying ppl labelling them as 'bad guy', let the player figure that out for themself"): short, plain
-- lines with stakes and motives; no puns, no gags. Still kid-safe: no real war, no real politics, the
-- countries on the map are rivals in a race and never the villains, nobody is hurt or dies on screen (a
-- map is "drawn" or "put on paper", a beaten captain "loses the capital", a nuke takes border land, never
-- a capital). No screen sorts people into good and bad: no "Bad guy" / "Ally" tag, no side stamp, every
-- character gets the same file card when first met; Vex's side is for the player to work out from what
-- he does. In 2099 a white flash, "the Whiteout", wipes every satellite and every digital map. The World
-- Council (Councillor Plume) makes one rule: whoever can redraw the map, leads. The player is a new
-- Commander (never named, hardly ever speaks) with one capital, chosen by Major Atlas.
--
-- THE IRON COMPASS (Campaign.VILLAINS, data only) is made up: Commander Vex and the captains he has each
-- promised a piece of the new map. WHY Vex does it: at the Map Fair of 2079 the young Vex (Atlas' best
-- student) showed the World Council a perfect world map, drawn upside down, and the hall laughed (Plume
-- first). He decided nobody would judge his work again: one map, drawn by one hand, and no more arguing
-- over lines. So he had Dr. Static build the Eraser (Static was told it only corrected errors). His
-- grandmother (Granny Vex) calls him Victor and kept that map on her wall.
--   Captain Rust   every road on the new map runs through him (his convoys carry the Eraser's parts)
--   Lt Rook        Rust's scout, a badge and a truck, never told what he carries; walks away in Act II
--   Admiral Tide   command of every sea (his ships carry the parts across the sea); Gull taught him
--   Lt Flint       Tide's first officer, loyal, wants a ship of his own, starts to doubt
--   Madame Smudge  sells maps that lead people past her shops: with no real maps, everyone buys hers
--   Baroness Frost wants the north unmapped, so nobody comes
--   Dr. Static     built the Eraser, guilt-ridden, slows it, hands over the off-code in Act III
--
--   ACT I   "Blank Page" (m01-m03): Atlas teaches; Pixel (13, radios, a drone called Dot) and Sgt.
--           Boulder join. Rust listens in, Lt Rook plants Iron Compass flags, Rust races for the middle
--           of Africa. Dot films a humming machine on Rust's last truck.
--   ACT II  "Crossed Lines" (m04-m07): the crate says ERASER Mk II; Rook quits and draws the parts'
--           route; Skipper Gull's boats close Tide's docks; the flash came from the ground, far north; in
--           Atlas' old school, Smudge's shop-to-be, Vex's notebook: the upside-down map and the laugh.
--           Beaten in person, Vex boasts: the big Eraser is charging, and this time it wipes PAPER too.
--           His Granny calls him on the work radio.
--   ACT III "The Last Map" (m08-m10): past Baroness Frost to the antenna, over the sea to the control
--           room of Dr. Static (who hands over the off-code), and the World map against Vex and every
--           captain: if Vex holds half the world first, the Eraser fires. Won, the Eraser sleeps with
--           its key in it, and the EPILOGUE ends on a choice: destroy it (the good ending: colour comes
--           back, the maps belong to everyone, the Council says sorry and Vex redraws his map with Atlas)
--           or keep it (the bad ending: you become the one map, the Iron Compass salutes, your friends
--           walk away; a hint says the other ending exists).
--
-- A mission is a solo match with its own settings (`map`, `difficulty`, `opts`: what Session.start_solo
-- gets) and its own goal: hold `goal` of the map's land (the match's own end stays 80%: the last
-- mission's goal). It is lost when the player is conquered, or, in a mission with `race`, when its boss
-- (rival 1) holds the goal first. Stars: 1 for the win, 2 and 3 for a win within `par_minutes` (match
-- minutes: the clock on the screen, which stops while the game is paused).
--
-- This module is data and rules only: it needs no other module, and loads in Roblox and in Lune. The
-- client (UI/Campaign: the mission window, UI/CampaignRun: the mission in play, UI/StoryScene: the
-- story stage) and the server (server/Progress.mission: the record and the Stars) read the same numbers.
--
--   Campaign.YEAR, Campaign.TITLE, Campaign.SUBTITLE
--   Campaign.MENTOR, Campaign.RIVAL, Campaign.RIVAL_NAME, Campaign.OFFICERS
--   Campaign.CAST, Campaign.CAST_ORDER  the characters by id (see `Character`), and their ids in the
--                                       order the player meets them (no grouping by side)
--   Campaign.VILLAINS                   the Iron Compass (CAST ids): its leader, then the others in
--                                       order of appearance. Data only: never a label on screen
--   Campaign.PLAYER                     the `who` of a line the player speaks ("Commander"; not in CAST)
--   Campaign.MOODS                      the six moods a line may carry (none = "calm")
--   Campaign.STAGE_KINDS, STAGE_FX      what a stage's mark `kind` and `fx` may be (see `Stage`)
--   Campaign.EVENT_PINGS, EVENT_FX, NUKE_KINDS, NUKE_TARGETS   what a mid-match event's `ping`, `fx` and
--                                       `nuke` may be (see `Event`)
--   Campaign.ACTS                       the three acts: { id, number, title, line, levels }
--   Campaign.INTRO                      the story's first pages, the short version ({ title, text })
--   Campaign.PROLOGUE, Campaign.EPILOGUE   the scenes before mission 1 and after mission 10's first win
--                                       (the epilogue's last step is the `choice` between the endings)
--   Campaign.ENDINGS                    { good = Ending, bad = Ending }: the scene each choice plays
--   Campaign.SCENES                     every scene by id: "prologue", "epilogue", "ending_good",
--                                       "ending_bad", "<level id>.intro", "<level id>.outro" (after a
--                                       win), "<level id>.fail" (after a loss)
--   Campaign.BEATS                      the radio's moments in a match (below)
--   Campaign.LEVELS                     the ten missions, in order (see `Level`)
--   Campaign.get(id) -> level?          Campaign.index(id) -> 1.. (0: unknown)
--   Campaign.next(id) -> id?            the mission after `id`
--   Campaign.scene(id) -> scene?        Campaign.cast(id) -> character?
--   Campaign.ending(id) -> ending?      "good" / "bad"
--   Campaign.act_of(level_id) -> act?   the act a mission belongs to
--   Campaign.unlocked(progress, id)     progress = { [level_id] = stars }: the first is always open, the
--                                       others once the one before has a star
--   Campaign.met(progress)              { [cast id] = true }: the prologue's speakers and those of every
--                                       unlocked mission's scenes
--   Campaign.stars(level, result)       result = { won, minutes } -> 0..3
--   Campaign.sanitize(claim)            a client's claim, made safe: { level, won, stars, minutes } or nil
--   Campaign.reward(id, old_stars, new_stars) -> Stars (0 when nothing improved)
--   Campaign.total_stars(progress), Campaign.MAX_STARS
--
-- Sizes the screens are built for (tests/campaign.luau holds every text to them): a spoken or narrated
-- step 110 characters, a card's title 16 and its text 40, a radio line 80, a briefing line 100, a
-- character's `wants` 70 and `why` 110, a mission's `why` 110, a stage mark's label 24, a choice's
-- prompt 60 and an option 28; an intro 6-10 steps, an outro 4-8, a fail scene 2-3, the prologue 8-12,
-- the epilogue 10-14, an ending 8-14. Strings are plain ASCII, one line each.
--
-- THE STAGE (UI/StoryScene draws it; tests/campaign.luau checks it). Any step may carry `stage`: what the
-- map board shows from that step on (it persists until a later step changes it). A scene's board starts
-- on its level's `map_id` (the prologue, the epilogue and the endings on "world").
--   map     a bare map id: the board switches map (always with `clear`: old marks are for the old map)
--   focus   { x, y, zoom }: x, y in 0..1 of the map picture (0,0 top left), zoom 1 (whole map) to 3
--   clear   drop the marks / arrows / zones drawn so far before adding this step's
--   marks   { x, y, kind, who?, label? }: kind one of STAGE_KINDS; who a CAST id, "player" or nil
--           (neutral grey); label <= 24 characters
--   arrows  { from = { x, y }, to = { x, y }, who? }
--   zones   { x, y, r, who? }: r in map-width units, 0.02 to 0.5
--   fx      one of STAGE_FX, played on this step: "whiteout" (a white wipe over the map),
--           "eraser_charge", "eraser_fire", "redraw" (colour comes back), "scan" (a radar sweep)
-- `dossier = "<cast id>"` opens that character's file card (wants / why) on the step: EVERY character's
-- on the step where they first speak (the same card for all, so it says nothing about sides). A `choice`
-- step (only the epilogue's last) offers the two endings.
-- Positions were read off the map pictures (tools/assets/make_map_thumbs.py --no-upload ->
-- build/map_thumbs/<id>.png): a capital or base sits on land, a fleet on the sea.
--
-- MID-MATCH EVENTS (`level.events`; UI/CampaignRun's event runner plays them, tests/campaign.luau checks
-- them): the story told WHILE the player plays. 4 to 7 a mission, each fires at most once a mission run.
--   WHEN, exactly one of:
--     at = s              match seconds (the on-screen clock: paused time does not count)
--     land = share        the player holds this share of the map's land (below the mission's goal)
--     boss_land = share   the boss (rival 1) holds this share (a mission with rivals; below the goal)
--     after = id          `delay` seconds (0..300) after the event with that `id` fired (an earlier one)
--   WHAT, any mix, at least one:
--     say = Line          a radio line (<= 80 characters)
--     scene = { Step }    2 to 4 steps, each a Line or { narrate } (<= 100 characters): a short story
--                         moment on a compact card over the live map (a solo match pauses while it shows)
--     ping                one of EVENT_PINGS: the camera glides there, with a ping
--     nuke = { kind, target }   the boss REALLY launches (the sim): kind one of NUKE_KINDS, target one of
--                         NUKE_TARGETS ("player_border": a tile of the player's land near the boss, never
--                         the capital)
--     attack = { share }  the boss sends this share (0.1..0.5) of its troops at the player
--     gift = { from, gold?, troops? }   an ally (or somebody who has changed sides) helps (the sim):
--                         `troops` as the player sees them (50000 reads "50.0K"; the Sim counts 10x),
--                         never over the player's troop cap (a full army gets the gold alone)
--     fx                  one of EVENT_FX, a screen effect over the live map
--   `id` (optional) names an event for `after`. Mission 1 (the tutorial) has radio lines only, late
--   enough to come after the tutorial's own steps; from mission 3 on every mission has a real action
--   (nuke / attack / gift), more of them act by act. A speaker is somebody the player has met by then.
local Campaign = {}

export type Mood = "calm" | "happy" | "angry" | "shock" | "smug" | "sad"
export type Character = {
	--- its key in CAST: "atlas"
	id: string,
	--- "Major Atlas"
	name: string,
	--- at most 10 characters: the name on the map, the leaderboard and the goal pill ("Cpt Rust")
	short: string,
	--- "Chief Map-Maker"
	role: string,
	--- "ally" | "enemy" | "neutral" (somebody who changes sides). Data only: never shown as a label
	--- (no "Bad guy" / "Ally" tag anywhere; the player works it out from what people do)
	side: string,
	--- 0xRRGGBB
	color: number,
	--- one or two short sentences for the Characters page
	bio: string,
	--- one line that sounds like them
	quote: string,
	--- what they are after (<= 70 characters; the dossier's "WANTS")
	wants: string,
	--- the reason, the motive (<= 110 characters; the dossier's "WHY")
	why: string,
	--- the mission in whose scenes they first speak (nil: the prologue)
	first_level: string?,
}
--- A point of a map picture, 0..1 each, (0,0) top left.
export type Point = { x: number, y: number }
export type Mark = { x: number, y: number, kind: string, who: string?, label: string? }
export type Arrow = { from: Point, to: Point, who: string? }
export type Zone = { x: number, y: number, r: number, who: string? }
export type Focus = { x: number, y: number, zoom: number }
--- What the map board shows from a step on (see the header).
export type Stage = {
	map: string?,
	focus: Focus?,
	clear: boolean?,
	marks: { Mark }?,
	arrows: { Arrow }?,
	zones: { Zone }?,
	fx: string?,
}
--- The epilogue's last step: the player picks an ending.
export type Choice = { prompt: string, options: { { text: string, ending: string } } }
--- A line somebody says: `who` is a CAST id or Campaign.PLAYER; no mood = calm.
export type Line = { who: string, text: string, mood: Mood? }
--- One step of a scene: a character speaks, the narrator speaks (nobody on screen), a title card, or
--- (the epilogue's last) a choice; any of them may carry a `stage` and a `dossier`.
export type Step =
	{ who: string, text: string, mood: Mood?, stage: Stage?, dossier: string? }
	| { narrate: string, stage: Stage?, dossier: string? }
	| { card: { title: string, text: string? }, stage: Stage?, dossier: string? }
	| { choice: Choice, stage: Stage?, dossier: string? }
export type Scene = {
	--- "prologue", "epilogue", "ending_good", "ending_bad", "<level id>.intro" / ".outro" / ".fail"
	id: string,
	--- where and when, shown as the scene opens (an intro: the mission's `place_line`)
	place: string?,
	steps: { Step },
}
export type Ending = {
	--- "good" | "bad"
	id: string,
	--- its scene's id in SCENES
	scene: string,
	title: string,
	--- one line about it, for the Campaign window
	line: string,
}
--- A mid-match story event (see the header): exactly one WHEN, then any mix of WHAT.
export type Event = {
	id: string?,
	at: number?,
	land: number?,
	boss_land: number?,
	after: string?,
	delay: number?,
	say: Line?,
	scene: { Step }?,
	ping: string?,
	nuke: { kind: string, target: string }?,
	attack: { share: number }?,
	gift: { from: string, gold: number?, troops: number? }?,
	fx: string?,
}
export type Act = {
	id: string,
	--- 1..3, the same as its place in ACTS
	number: number,
	title: string,
	--- one line about it that gives nothing away
	line: string,
	--- its missions' ids, in order
	levels: { string },
}
export type Level = {
	id: string,
	--- 1..10, the same as its place in LEVELS
	number: number,
	title: string,
	--- where and when: "Oceania, March 2099"
	place_line: string,
	--- the act it belongs to (an ACTS id)
	act: string,
	--- the enemy captain of this mission (a CAST id): rival 1 where the mission has rivals
	boss: string,
	--- the map's id with its size ("oceania@60": Core/WorldMap.split_id; the bare id is in `map_id`)
	map: string,
	map_id: string,
	--- 0 Easy, 1 Standard, 2 Hard (the AI countries)
	difficulty: number,
	--- what Session.start_solo gets: { tribes, countdown_ticks?, nation_limit?, rivals? = { { name, smart } } }
	--- (rival 1 is the boss, under his `short` name)
	opts: { [string]: any },
	--- the share of the map's land that wins the mission (0..0.8)
	goal: number,
	--- one short line: what to do
	goal_line: string,
	--- why this map matters to the story (<= 110 characters: the briefing board's motive line)
	why: string,
	--- the boss (rival 1) wins the mission when he holds the goal first
	race: boolean,
	--- mission 1: the game's own tutorial runs its steps (Data/Tutorial), with Major Atlas as the voice
	tutorial: boolean?,
	--- Major Atlas on the mission's card, before the match
	briefing: { lines: { string } },
	--- the cutscenes: before the match, after a win, after a loss
	scenes: { intro: Scene, outro: Scene, fail: Scene },
	--- the radio in the match: one line a beat (see BEATS)
	beats: { [string]: Line },
	--- the story while the match runs: lines, short scenes, the boss's nukes and attacks, gifts (see
	--- the header's MID-MATCH EVENTS)
	events: { Event },
	--- 2 stars within `two` match minutes, 3 within `three`
	par_minutes: { two: number, three: number },
}

Campaign.YEAR = 2099
Campaign.TITLE = "The Whiteout"
Campaign.SUBTITLE = "Campaign 2099"

-- ---------------------------------------------------------------------------------------------
-- The cast
-- ---------------------------------------------------------------------------------------------

--- A `who` that means the player: "Commander", never named, a handful of short lines in the whole story.
Campaign.PLAYER = "player"

Campaign.MOODS = { "calm", "happy", "angry", "shock", "smug", "sad" }

--- What a stage mark may show (see the header).
Campaign.STAGE_KINDS = { "capital", "base", "eraser", "antenna", "crate", "target", "star" }
--- What a stage may play.
Campaign.STAGE_FX = { "whiteout", "eraser_charge", "eraser_fire", "redraw", "scan" }
--- A mid-match event's `ping` (where the camera glides), `fx` (a screen effect over the live map), and
--- its boss's `nuke` (kind, target).
Campaign.EVENT_PINGS = { "player_capital", "boss_capital", "player_border", "boss_border" }
Campaign.EVENT_FX = { "eraser_charge", "whiteout_pulse", "alarm" }
Campaign.NUKE_KINDS = { "atom", "hydrogen" }
Campaign.NUKE_TARGETS = { "player_border" }

local CAST: { [string]: Character } = {
	atlas = {
		id = "atlas",
		name = "Major Atlas",
		short = "Atlas",
		role = "Chief Map-Maker",
		side = "ally",
		color = 0xE8B84A,
		bio = "The last great map-maker, and your teacher. Forty years of maps. He also taught Vex, and has not forgotten it.",
		quote = "A map is a promise that people can find each other.",
		wants = "Every map restored, and open to everyone",
		why = "Maps let people find each other. He trained Vex himself, and still believes he can reach him.",
		first_level = nil,
	},
	plume = {
		id = "plume",
		name = "Councillor Plume",
		short = "Plume",
		role = "Head of the World Council",
		side = "ally",
		color = 0xD9A6E0,
		bio = "Leads the World Council. She judges the race to redraw the world by the rules, to the letter.",
		quote = "The rule stands. Whoever redraws the map, leads.",
		wants = "A fair race to redraw the world, decided by the rules",
		why = "After the Whiteout, the Council was all that held. If the rules break, nothing else will.",
		first_level = nil,
	},
	pixel = {
		id = "pixel",
		name = "Pixel",
		short = "Pixel",
		role = "Signals Specialist",
		side = "ally",
		color = 0x4FD1E8,
		bio = "Thirteen, and the best radio operator left. Her scout drone, Dot, sees what nobody else can.",
		quote = "Every signal comes from somewhere. I find where.",
		wants = "To find out who switched the world's maps off",
		why = "Everyone says the flash was an accident. Her readings say otherwise, and she wants proof.",
		first_level = "m01",
	},
	boulder = {
		id = "boulder",
		name = "Sgt. Boulder",
		short = "Boulder",
		role = "Chief Engineer",
		side = "ally",
		color = 0xF08A3C,
		bio = "Big, quiet and steady. Builds cities and ports faster than anyone. Says little, means all of it.",
		quote = "Build first. Then push.",
		wants = "Cities and ports on every coast",
		why = "A map with no cities is just lines. He builds the places people actually live.",
		first_level = "m02",
	},
	gull = {
		id = "gull",
		name = "Skipper Gull",
		short = "Gull",
		role = "Harbour Master",
		side = "ally",
		color = 0x6CC6A0,
		bio = "Runs every harbour on the Inner Sea. She knows every current and every captain, Tide included.",
		quote = "The sea belongs to whoever respects it. Nobody owns it.",
		wants = "Open seas, open harbours, every boat home safe",
		why = "She taught Tide to sail. Now he wants every sea under his flag, and she means to stop him.",
		first_level = "m05",
	},
	granny = {
		id = "granny",
		name = "Granny Vex",
		short = "Granny",
		role = "Vex's grandmother",
		side = "ally",
		color = 0xF2A7B8,
		bio = "Commander Vex's grandmother. She raised him, and she still believes in the boy he was.",
		quote = "He was not always like this. I remember.",
		wants = "Her grandson home, and the maps back",
		why = "She kept his upside-down map on her wall for twenty years. She is the only one who never laughed.",
		first_level = "m07",
	},
	vex = {
		id = "vex",
		name = "Commander Vex",
		short = "Cmdr Vex",
		role = "Leader of the Iron Compass",
		side = "enemy",
		color = 0xE5484D,
		bio = "Commands the Iron Compass. Brilliant, patient, and certain the world needs one map, drawn by one hand.",
		quote = "One map. One hand. No more arguments over lines.",
		wants = "One map of the whole world, drawn by him alone",
		why = "In 2079 the Council laughed his map out of the hall. He decided nobody would judge his work again.",
		first_level = nil,
	},
	rust = {
		id = "rust",
		name = "Captain Rust",
		short = "Cpt Rust",
		role = "Convoy Captain",
		side = "enemy",
		color = 0xB5651D,
		bio = "Runs the desert convoys. Loud, fast, and proud of every road he has ever held.",
		quote = "Roads decide who moves. I decide the roads.",
		wants = "Control of every road on the new map",
		why = "Vex promised him every road in the world. Whoever holds the roads holds the trade, and Rust wants it.",
		first_level = "m01",
	},
	rook = {
		id = "rook",
		name = "Lt Rook",
		short = "Lt Rook",
		role = "Convoy Scout",
		side = "neutral",
		color = 0xC9A227,
		bio = "Rust's scout. Young, eager and often lost. He plants the flags, drives the trucks and asks no questions.",
		quote = "I just follow orders. That is what scouts do.",
		wants = "A place where he belongs, and a map of his own",
		why = "He failed scout school nine times. Vex gave him a badge and a truck. Nobody ever gave him a map.",
		first_level = "m02",
	},
	tide = {
		id = "tide",
		name = "Admiral Tide",
		short = "Adm Tide",
		role = "Fleet Admiral",
		side = "enemy",
		color = 0x2F7FD1,
		bio = "Commands the fleet from a gilded flagship. Proud, precise, and patient as the sea.",
		quote = "You are out of your depth, Commander. I am not.",
		wants = "Command of every sea on the new map",
		why = "The Council passed him over for every command. Vex offered him all the seas at once.",
		first_level = "m05",
	},
	flint = {
		id = "flint",
		name = "Lt Flint",
		short = "Lt Flint",
		role = "First Officer",
		side = "enemy",
		color = 0x5B8DB8,
		bio = "Tide's first officer. Loyal to a fault, and starting to wonder what his loyalty is for.",
		quote = "Orders are orders. Are they not?",
		wants = "A ship of his own one day",
		why = "Tide promised him a command if the Eraser works. He wants the ship. He is less sure about the Eraser.",
		first_level = "m05",
	},
	smudge = {
		id = "smudge",
		name = "Madame Smudge",
		short = "Smudge",
		role = "Map Dealer",
		side = "enemy",
		color = 0x9C4DCC,
		bio = "Sells maps that look beautiful and lead you wrong. Every road on them passes one of her shops.",
		quote = "Lost? I have a map for that. For a price.",
		wants = "Every traveller in the world buying her maps",
		why = "With no real maps left, people must buy hers. Vex promised her the only map trade in the world.",
		first_level = "m06",
	},
	frost = {
		id = "frost",
		name = "Baroness Frost",
		short = "Lady Frost",
		role = "Warden of the North",
		side = "enemy",
		color = 0x9AD8F0,
		bio = "Guards the frozen road north. Cold, perfectly polite, and very hard to beat.",
		quote = "The north was quiet before your maps. It will be again.",
		wants = "A north that no map can ever reach",
		why = "Every map of the north brought roads and crowds into the ice. With no maps, the north is hers alone.",
		first_level = "m08",
	},
	static = {
		id = "static",
		name = "Dr. Static",
		short = "Dr Static",
		role = "Inventor",
		side = "neutral",
		color = 0xB57BEE,
		bio = "Built the Eraser. Brilliant, nervous, and carrying more guilt than he can say.",
		quote = "It was meant to correct mistakes. Not erase everything.",
		wants = "To undo what his machine did",
		why = "Vex told him the Eraser would only remove errors from the maps. It removed every map instead.",
		first_level = "m09",
	},
}
Campaign.CAST = CAST
--- Everyone in the order the player meets them (their first line in the story), never grouped by side:
--- the Characters page lists them so, and the player works out who is who (the owner, 2026-12-04).
Campaign.CAST_ORDER = {
	"plume",
	"vex",
	"atlas",
	"pixel",
	"rust",
	"rook",
	"boulder",
	"tide",
	"flint",
	"gull",
	"smudge",
	"granny",
	"frost",
	"static",
}
--- The Iron Compass: its leader, then the others in order of appearance (Rook and Static change sides).
--- DATA ONLY (tests, dev): no screen shows it, nor a character's `side`, as a label.
Campaign.VILLAINS = { "vex", "rust", "rook", "tide", "flint", "smudge", "frost", "static" }

Campaign.MENTOR = CAST.atlas.name
Campaign.RIVAL = CAST.vex.name
--- Vex's name on the map and the leaderboard (his `short`: it is a player's name there)
Campaign.RIVAL_NAME = CAST.vex.short
--- the Iron Compass' lieutenants who are only names on the map (not in the cast): the extra rivals of
--- the later missions (Ember freezes with Frost, Moss digs in up north)
Campaign.OFFICERS = { "Lt Ember", "Lt Moss" }

--- The three acts. An act's first mission opens with its card ("ACT I" / "Blank Page").
local ACTS: { Act } = {
	{
		id = "act1",
		number = 1,
		title = "Blank Page",
		line = "Every map is gone. Someone has to start again.",
		levels = { "m01", "m02", "m03" },
	},
	{
		id = "act2",
		number = 2,
		title = "Crossed Lines",
		line = "Somebody knows more about the Whiteout.",
		levels = { "m04", "m05", "m06", "m07" },
	},
	{
		id = "act3",
		number = 3,
		title = "The Last Map",
		line = "One race left. The winner draws the world.",
		levels = { "m08", "m09", "m10" },
	},
}
Campaign.ACTS = ACTS

--- The story before the first mission, the short version (the long one is PROLOGUE): a page is a big
--- word and one or two short lines.
Campaign.INTRO = {
	{ title = "2099", text = "One night a white flash fills the sky. People call it the Whiteout." },
	{ title = "NO MORE MAPS", text = "Every satellite goes dark. Every map on every screen is gone." },
	{ title = "ONE RULE", text = "The World Council decides: whoever can redraw the map, leads." },
	{
		title = "YOUR TURN",
		text = "You are a new Commander with one capital. Major Atlas, the last great map-maker, chose you.",
	},
	{
		title = "COMMANDER VEX",
		text = "Commander Vex wants one map of the world, drawn by him alone. He has already started.",
	},
	{
		title = "WHAT IS AT STAKE",
		text = "Whoever holds the map decides where every road, port and border goes. For everyone.",
	},
}

--- The beats a mission may have a line for, and when UI/CampaignRun plays each (once a match). The
--- "boss" is the mission's rival 1 (`level.boss`); the keys with "vex" in them keep their first names.
---   spawn           the match begins (the capital is placed)
---   trained         mission 1: the tutorial's steps are done
---   boss_taunt      the boss, early in the match (a mission with rivals)
---   first_land      the player's land has grown for the first time
---   tip             a building tip a while in (missions 2 to 6: Sgt. Boulder or Skipper Gull)
---   first_conquest  the player conquered a country or a commander
---   quarter, half   a quarter / half of the way to the goal
---   close           nine tenths of the way
---   behind          the boss holds more land than the player (Pixel's news, or the boss himself)
---   vex_close       a race: the boss is three quarters of the way to the goal
---   vex_out         the boss was conquered
---   victory, defeat the result (the result panel shows it)
---   sting           the boss's word after a win (the result panel)
Campaign.BEATS = {
	"spawn",
	"trained",
	"boss_taunt",
	"first_land",
	"tip",
	"first_conquest",
	"quarter",
	"half",
	"close",
	"behind",
	"vex_close",
	"vex_out",
	"victory",
	"defeat",
	"sting",
}

-- ---------------------------------------------------------------------------------------------
-- The script
-- ---------------------------------------------------------------------------------------------

local SCENES: { [string]: Scene } = {}

--- A character's voice: voice("atlas")("Do you read me?", "happy") is one line of his.
local function voice(who: string): (text: string, mood: Mood?) -> Line
	return function(text: string, mood: Mood?): Line
		return { who = who, text = text, mood = mood }
	end
end

local atlas, pixel, boulder = voice("atlas"), voice("pixel"), voice("boulder")
local plume, gull, granny = voice("plume"), voice("gull"), voice("granny")
local vex, rust, tide, frost, static = voice("vex"), voice("rust"), voice("tide"), voice("frost"), voice("static")
local rook, flint, smudge = voice("rook"), voice("flint"), voice("smudge")
local you = voice(Campaign.PLAYER)

local function narrate(text: string): Step
	return { narrate = text }
end

local function card(title: string, text: string?): Step
	return { card = { title = title, text = text } }
end

local function scene(id: string, place: string?, steps: { any }): Scene
	assert(SCENES[id] == nil, "Campaign: scene id used twice: " .. id)
	local s: Scene = { id = id, place = place, steps = steps :: { Step } }
	SCENES[id] = s
	return s
end

-- The stage helpers. A point is written { x, y } (0..1 of the map picture, (0,0) top left).
type Pt = { number }

--- The board looks at `p`, zoom 1 (the whole map) to 3. The view is kept inside the map: near an edge
--- it slides in (so `p` stays in view, just not in the middle).
local function at(p: Pt, zoom: number?): Focus
	local z = zoom or 1
	local half = 0.5 / z
	return { x = math.clamp(p[1], half, 1 - half), y = math.clamp(p[2], half, 1 - half), zoom = z }
end

local function mark(kind: string, who: string?, p: Pt, label: string?): Mark
	return { x = p[1], y = p[2], kind = kind, who = who, label = label }
end

local function arrow(who: string?, a: Pt, b: Pt): Arrow
	return { from = { x = a[1], y = a[2] }, to = { x = b[1], y = b[2] }, who = who }
end

local function zone(who: string?, p: Pt, r: number): Zone
	return { x = p[1], y = p[2], r = r, who = who }
end

--- `step` with a stage (and the dossier of `dossier`, a CAST id, opened on it).
local function on(stage: Stage, step: any, dossier: string?): Step
	step.stage = stage
	step.dossier = dossier
	return step :: Step
end

local MID = { 0.5, 0.5 }

-- Places on the World map (2:1).
local WORLD = {
	council = { 0.505, 0.215 },
	-- (no mark above y 0.15: a phone's header covers the map's top edge at every framing; Greenland's
	-- southern tip, the last land that far down at this x)
	north = { 0.34, 0.15 },
	oceania = { 0.84, 0.62 },
	samerica = { 0.30, 0.56 },
	africa = { 0.53, 0.47 },
	mideast = { 0.60, 0.34 },
	med = { 0.535, 0.285 },
	med_w = { 0.515, 0.285 },
	levant = { 0.567, 0.307 },
	levant_sea = { 0.555, 0.30 },
	europe = { 0.52, 0.19 },
	usa = { 0.21, 0.27 },
	namerica = { 0.20, 0.15 },
	asia = { 0.73, 0.23 },
	control = { 0.70, 0.22 },
	atlantic = { 0.40, 0.45 },
	pacific = { 0.12, 0.52 },
	indian = { 0.68, 0.64 },
	pacific_w = { 0.93, 0.33 },
	lunch = { 0.56, 0.42 },
}

--- Every map drawn by the end, as stars on the World map.
local function drawn_world(): { Mark }
	local out: { Mark } = {}
	for _, p in { WORLD.oceania, WORLD.samerica, WORLD.africa, WORLD.mideast, WORLD.europe, WORLD.usa, WORLD.namerica, WORLD.asia } do
		table.insert(out, mark("star", "player", p))
	end
	return out
end

-- Prologue: the night of the Whiteout, the Council's rule, Vex shows himself, Atlas picks the rookie.
local PROLOGUE = scene("prologue", "The World Council, January 2099", {
	on({ focus = at(MID) }, card("2099", "The night of the Whiteout")),
	on({ fx = "whiteout" }, narrate("At midnight, a white flash lit the whole sky. No sound. Only light.")),
	on({ fx = "scan" }, narrate("By morning every satellite was dark, and every map on every screen was blank. Experts blamed the sun.")),
	on(
		{ focus = at(WORLD.lunch, 2), marks = { mark("target", nil, WORLD.lunch, "No signal") } },
		narrate("Ships drifted. Trucks stopped at crossroads. Nobody knew where anything was any more.")
	),
	on(
		{ clear = true, focus = at(WORLD.council, 2), marks = { mark("star", "plume", WORLD.council, "World Council") } },
		plume("I am Councillor Plume, Head of the World Council. We have agreed on one rule.", "calm"),
		"plume"
	),
	on({ focus = at(MID) }, card("ONE RULE", "Whoever redraws the map, leads.")),
	on(
		{ focus = at(WORLD.north, 2), marks = { mark("base", "vex", WORLD.north, "Iron Compass") } },
		vex("People of the blank world. I am Commander Vex, leader of the Iron Compass.", "calm"),
		"vex"
	),
	on({
		focus = at(MID),
		zones = {
			zone("vex", WORLD.usa, 0.07),
			zone("vex", WORLD.samerica, 0.06),
			zone("vex", WORLD.europe, 0.05),
			zone("vex", WORLD.africa, 0.07),
			zone("vex", WORLD.asia, 0.09),
		},
	}, vex("Your maps failed you in one night. I will draw one that never fails. One map, under one hand.", "calm")),
	on(
		{ clear = true, focus = at(WORLD.oceania, 1.6) },
		atlas("Not if we draw first. I am Major Atlas, and I have drawn maps for forty years."),
		"atlas"
	),
	on(
		{ marks = { mark("capital", "player", WORLD.oceania, "Your capital") } },
		atlas("The Council allowed me one last student. I chose you, Commander.")
	),
	on({ focus = at(WORLD.oceania, 2.2) }, you("Why me? I have never drawn a map.")),
	on(
		{ zones = { zone("player", WORLD.oceania, 0.04) } },
		atlas("Then you have nothing to unlearn. One capital to start. We build from there.")
	),
})

-- ACT I, "Blank Page" ---------------------------------------------------------------------------

-- m01 First Light (Oceania): Atlas teaches; somebody is listening in. After the win Pixel breaks into
-- the channel and joins, and the listener has a name: Rust.
local OC = {
	you = { 0.64, 0.64 },
	pixel = { 0.68, 0.57 },
	listener = { 0.55, 0.18 },
	west = { 0.30, 0.62 },
	north = { 0.44, 0.40 },
	nz = { 0.955, 0.83 },
	inland = { 0.48, 0.55 },
	top = { 0.58, 0.44 },
}
local M01_INTRO = scene("m01.intro", "Oceania, March 2099", {
	on({ focus = at(MID) }, card("ACT I", "Blank Page")),
	on({ focus = at({ 0.5, 0.55 }, 1.2), fx = "scan" }, atlas("Commander, Major Atlas. Do you read me?")),
	on({ focus = at(MID) }, atlas("Good. Below you is Oceania. Islands, coast, open sea, and not one line left on paper.")),
	on(
		{
			focus = at(OC.you, 1.8),
			marks = { mark("capital", "player", OC.you, "Your capital") },
			zones = { zone("player", OC.you, 0.05) },
		},
		atlas("First, choose where your capital stands. Then grow your land outward, one border at a time.")
	),
	on(
		{ focus = at(OC.you, 1.4), arrows = { arrow("player", OC.you, OC.inland), arrow("player", OC.you, OC.top) } },
		atlas("The Council needs one finished map to believe the world can be redrawn. This will be it.")
	),
	on({
		focus = at(MID),
		marks = { mark("base", nil, OC.west, "Other countries"), mark("base", nil, OC.north), mark("base", nil, OC.nz) },
	}, atlas("The countries here are redrawing too. Stay ahead of them and the map is yours to finish.")),
	on(
		{ focus = at(OC.listener, 2), fx = "scan", marks = { mark("target", nil, OC.listener, "???") } },
		atlas("One more thing. There is noise on our channel. Someone may be listening.")
	),
	on(
		{ focus = at(OC.you, 1.5) },
		atlas("We begin at first light. Keep your orders short and your borders tight, Commander.")
	),
})
local M01_OUTRO = scene("m01.outro", nil, {
	on(
		{ clear = true, focus = at(OC.inland, 1.2), fx = "redraw", marks = { mark("capital", "player", OC.you) }, zones = { zone("player", OC.inland, 0.2) } },
		atlas("The first new map since the Whiteout, and it is yours. The Council will have to listen now.", "happy")
	),
	on(
		{ focus = at(OC.pixel, 2), marks = { mark("star", "pixel", OC.pixel, "Pixel and Dot") } },
		pixel("This is Pixel, on your map channel. I have been tracking a signal on it for weeks."),
		"pixel"
	),
	on(
		{ focus = at(OC.inland, 1.3), arrows = { arrow("pixel", OC.pixel, OC.north), arrow("pixel", OC.north, OC.west) } },
		pixel("I am thirteen. I fix radios. My drone, Dot, recorded every border you drew from above.")
	),
	on(
		{ focus = at(OC.listener, 2), fx = "scan", marks = { mark("target", nil, OC.listener, "???") } },
		pixel("Someone else is on this channel. They have heard every order you gave.", "shock")
	),
	on(
		{ marks = { mark("base", "rust", OC.listener, "Cpt Rust") } },
		rust("Captain Rust, Iron Compass. Good map, Commander. Enjoy it while it is yours.", "smug"),
		"rust"
	),
	on({ focus = at(OC.inland, 1.2) }, atlas("So the noise has a name. Pixel, we need ears like yours. You are with us now.")),
	on(
		{ map = "world", clear = true, focus = at(WORLD.samerica, 1.6), marks = { mark("target", "player", WORLD.samerica, "Next stop") } },
		pixel("Understood. Dot is charged. Next stop: South America.")
	),
})
local M01_FAIL = scene("m01.fail", nil, {
	on({ clear = true, focus = at(MID) }, atlas("The capital has fallen. It happens to every map-maker. It happened to me.")),
	atlas("A blank page is not a lost page. Regroup, Commander. We go again."),
})

-- m02 The Long Coast (South America): Lt Rook's scouts plant Iron Compass flags; Boulder joins and
-- teaches Cities. After the win Vex is heard on every radio and sends Rust to Africa.
local SA = {
	you = { 0.62, 0.55 },
	city = { 0.55, 0.62 },
	rook = { 0.40, 0.15 },
	flag1 = { 0.55, 0.15 },
	flag2 = { 0.84, 0.30 },
	flag3 = { 0.77, 0.47 },
	coast = { 0.75, 0.30 },
}
local M02_INTRO = scene("m02.intro", "South America, April 2099", {
	on({ focus = at(MID) }, atlas("South America. Mountains on one side, jungle on the other, and coast all the way down.")),
	on({
		focus = at(SA.coast, 1.6),
		fx = "scan",
		marks = { mark("base", "rook", SA.flag1, "Iron Compass flag"), mark("base", "rook", SA.flag2), mark("base", "rook", SA.flag3) },
		arrows = { arrow("rook", SA.rook, SA.flag1), arrow("rook", SA.flag1, SA.flag2), arrow("rook", SA.flag2, SA.flag3) },
	}, pixel("Dot is up. Trucks along the coast, and flags with an iron compass on them.", "shock")),
	on(
		{ focus = at(SA.rook, 2.2), marks = { mark("capital", "rook", SA.rook, "Lt Rook") } },
		rook("Lt Rook, scout of the Iron Compass. This coast is claimed. Every flag here is an order.", "smug"),
		"rook"
	),
	on(
		{ focus = at(SA.coast, 1.4), zones = { zone("vex", SA.coast, 0.16) } },
		atlas("Each flag he plants writes Vex's name on this coast. Our borders need to get there first.")
	),
	on({ focus = at(SA.you, 1.6) }, atlas("This needs more than speed. So I called someone who builds.")),
	on(
		{ marks = { mark("capital", "player", SA.you, "Your capital"), mark("base", "player", SA.city, "Your first City") } },
		boulder("Sgt. Boulder. Engineer. I build cities and ports. Fast."),
		"boulder"
	),
	on(
		{ arrows = { arrow("player", SA.you, SA.flag3), arrow("player", SA.you, { 0.50, 0.40 }) } },
		boulder("Rule one. Build first. Then push.")
	),
	on({ focus = at(SA.you, 2.4) }, pixel("A City adds people, and people add troops. Dot will mark the best ground.")),
	on({ focus = at(SA.you, 2.6) }, boulder("Mark it. I build there.")),
	on(
		{ focus = at(SA.you, 1.3), zones = { zone("player", SA.you, 0.14) } },
		atlas("Hold 20% of the map, Commander, and the Council recognises your borders. Not his flags.")
	),
})
local M02_OUTRO = scene("m02.outro", nil, {
	on(
		{ clear = true, focus = at(MID), fx = "redraw", zones = { zone("player", SA.you, 0.3) }, marks = { mark("capital", "player", SA.you) } },
		atlas("South America is back on paper. Every bend of that long coast.", "happy")
	),
	on(
		{ focus = at(SA.rook, 2), marks = { mark("base", "rook", SA.rook, "Lt Rook") } },
		rook("I lost the coast. Rust will ask how. I do not know what to tell him.", "sad")
	),
	on(
		{ focus = at(SA.city, 2), marks = { mark("base", "player", SA.city), mark("base", "player", SA.flag3), mark("base", "player", SA.flag2) } },
		boulder("Good cities. They will hold.")
	),
	on({ map = "world", clear = true, focus = at(MID), fx = "scan" }, pixel("Every radio on my board just switched on at once. Someone is broadcasting to the whole world.", "shock")),
	on({
		focus = at({ 0.42, 0.25 }, 1.4),
		marks = { mark("base", "vex", WORLD.north, "Iron Compass"), mark("target", "rust", WORLD.africa, "Africa") },
		arrows = { arrow("rust", WORLD.north, WORLD.africa) },
	}, vex("So Atlas found a new student. Rust, take the convoys to Africa. Get there first.", "calm")),
	on(
		{ focus = at(WORLD.samerica, 1.8), marks = { mark("star", "plume", WORLD.samerica, "Recognised") } },
		plume("The Council has reviewed it. South America is recognised. Well done, Commander.")
	),
	on({ focus = at(WORLD.africa, 1.8) }, atlas("I know that voice. I taught it to read a map. Pack up, Commander. Africa is next.", "sad")),
})
local M02_FAIL = scene("m02.fail", nil, {
	on({ clear = true, focus = at(SA.coast, 1.3), zones = { zone("rook", SA.coast, 0.18) } }, rook("The coast is ours. Rust will be pleased. That is all I wanted.", "happy")),
	boulder("Capital lost. We build again. Stronger."),
	atlas("No map is finished in one try. Back to the coast, Commander."),
})

-- m03 Sand Lines (Africa): the first race, against Rust in person, for the open middle his truck roads
-- need. After the win Dot films a strange machine on his last truck: "what if somebody took the maps?"
local AF = {
	rust = { 0.62, 0.20 },
	convoy = { 0.68, 0.15 },
	truck = { 0.55, 0.28 },
	middle = { 0.50, 0.42 },
	west = { 0.30, 0.28 },
	south = { 0.55, 0.55 },
	you = { 0.20, 0.30 },
	city = { 0.26, 0.36 },
	exit = { 0.72, 0.17 },
}
local M03_INTRO = scene("m03.intro", "Africa, May 2099", {
	on({ focus = at(MID) }, atlas("Africa. Vast and wide open. Here, whoever moves fastest holds the middle.")),
	on({
		focus = at(AF.truck, 1.8),
		fx = "scan",
		marks = { mark("target", "rust", AF.truck, "Lead truck") },
		arrows = { arrow("rust", AF.convoy, AF.truck) },
	}, pixel("Dust on the horizon. Fifty trucks, and one lead truck far bigger than the rest.", "shock")),
	on(
		{ focus = at(AF.rust, 2), marks = { mark("capital", "rust", AF.rust, "Cpt Rust") } },
		rust("That is my convoy, Commander. Nothing in this desert moves faster.", "smug")
	),
	on({
		focus = at(AF.middle, 1.3),
		arrows = { arrow("rust", AF.rust, AF.west), arrow("rust", AF.rust, AF.middle), arrow("rust", AF.middle, AF.south) },
	}, rust("Vex promised me every road in the world. On the new map, every road runs through me.", "smug")),
	on(
		{ zones = { zone(nil, AF.middle, 0.15) } },
		atlas("If his roads cross the middle, his convoys reach anywhere. First to 25% of the map holds it.")
	),
	on({ focus = at(AF.rust, 1.6) }, rust("Then we race. First to 25% takes all of it. I do not lose races.", "smug")),
	on(
		{
			focus = at(AF.you, 1.8),
			marks = { mark("capital", "player", AF.you, "Your capital"), mark("base", "player", AF.city, "City") },
		},
		boulder("Lots of room. Build a City early. More people. More troops.")
	),
	on(
		{ focus = at(AF.middle, 1.2), arrows = { arrow("player", AF.you, AF.middle) } },
		pixel("Watch the bar at the top. It shows your share against his. Keep yours higher.")
	),
	on({ focus = at(MID) }, atlas("Empty land first, countries later. Move, Commander.")),
})
local M03_OUTRO = scene("m03.outro", nil, {
	on(
		{ clear = true, focus = at(MID), fx = "redraw", zones = { zone("player", AF.middle, 0.25) }, marks = { mark("capital", "player", AF.you) } },
		rust("My capital. I had the lead. How did I lose the lead?", "shock")
	),
	on({ focus = at(AF.middle, 1.3) }, atlas("Africa is on paper, Commander, and the lines are yours. A race well run.", "happy")),
	on(
		{ focus = at(AF.exit, 2), arrows = { arrow("rust", AF.rust, AF.exit) }, marks = { mark("target", "rust", AF.exit, "The last truck") } },
		pixel("Wait. Dot followed Rust's convoy as it pulled out. Look at the last truck.")
	),
	on(
		{ focus = at(AF.exit, 3), marks = { mark("crate", "rust", AF.exit, "Unknown machine") } },
		pixel("There is a machine on it. A dish, a dial, and a low hum. That is not an engine.", "shock")
	),
	on({ focus = at(AF.exit, 2.6) }, boulder("I never built that. Never saw that.")),
	on({ focus = at(AF.exit, 2.2) }, atlas("Neither have I. And I have seen every machine that ever touched a map.", "shock")),
	on(
		{ map = "world", clear = true, focus = at(WORLD.mideast, 1.8), arrows = { arrow("rust", WORLD.africa, WORLD.mideast) }, fx = "scan" },
		pixel("Major... what if the maps did not just vanish? What if somebody took them?")
	),
})
local M03_FAIL = scene("m03.fail", nil, {
	on({ clear = true, focus = at(AF.middle, 1.2), zones = { zone("rust", AF.middle, 0.2) } }, rust("First to the middle. Tell Vex the roads are mine.", "smug")),
	pixel("He won by seconds. Dot timed it. We can close that gap."),
	atlas("Faster off the line next time, Commander. Again."),
})

-- ACT II, "Crossed Lines" -----------------------------------------------------------------------

-- m04 Crossroads (Middle East): Rust's last stand with Rook, guarding the humming truck. After the
-- win: a crate stamped ERASER Mk II, and Rook quits and draws the route the parts took: to the sea.
local ME = {
	cross = { 0.45, 0.38 },
	rust = { 0.52, 0.28 },
	rook = { 0.38, 0.24 },
	you = { 0.62, 0.72 },
	road_nw = { 0.15, 0.15 },
	road_ne = { 0.82, 0.30 },
	road_s = { 0.50, 0.75 },
	road_w = { 0.22, 0.45 },
	friend1 = { 0.78, 0.22 },
	friend2 = { 0.20, 0.15 },
}
local M04_INTRO = scene("m04.intro", "Middle East, June 2099", {
	on({ focus = at(MID) }, card("ACT II", "Crossed Lines")),
	on({
		focus = at(ME.cross, 1.2),
		arrows = {
			arrow(nil, ME.road_nw, ME.cross),
			arrow(nil, ME.road_ne, ME.cross),
			arrow(nil, ME.road_s, ME.cross),
			arrow(nil, ME.road_w, ME.cross),
		},
	}, atlas("The old crossroads of the world. Every road on every map met here once.")),
	on(
		{ focus = at(ME.cross, 2.2), marks = { mark("crate", "rust", ME.cross, "The machine") } },
		pixel("Dot tracked the truck with the machine all night. It stopped here, and Rust is guarding it.")
	),
	on(
		{ focus = at(ME.rust, 2), marks = { mark("capital", "rust", ME.rust, "Cpt Rust") } },
		rust("Vex says one more loss and I lose my command. So I will not lose.", "angry")
	),
	on(
		{ focus = at(ME.rook, 2), marks = { mark("base", "rook", ME.rook, "Lt Rook") } },
		rook("Lt Rook, reporting. Nobody has told me what is in the crate. Nobody tells me anything.", "sad")
	),
	on(
		{ focus = at(MID), marks = { mark("base", nil, ME.friend1, "Neighbours"), mark("base", nil, ME.friend2) } },
		boulder("Strong neighbours here. Make one of them an ally.")
	),
	on(
		{ marks = { mark("capital", "player", ME.you, "Your capital") }, arrows = { arrow("player", ME.you, ME.friend1) } },
		atlas("An alliance at your back is worth an army at your front.")
	),
	on(
		{ focus = at(ME.cross, 1.4), zones = { zone("player", ME.cross, 0.12) }, arrows = { arrow("player", ME.you, ME.cross) } },
		atlas("Hold the crossroads and that truck cannot leave. First to 30% of the map, Commander.")
	),
	on({ focus = at(ME.cross, 2.4) }, pixel("Beat Rust and we can open that crate. I need to know what is inside.")),
})
local M04_OUTRO = scene("m04.outro", nil, {
	on(
		{ clear = true, focus = at(ME.cross, 1.2), fx = "redraw", zones = { zone("player", ME.cross, 0.25) }, marks = { mark("capital", "player", ME.you) } },
		rust("My capital. My convoy. Vex will hear about this before I can explain it.", "sad")
	),
	on(
		{ focus = at(ME.cross, 2.4), marks = { mark("crate", "boulder", ME.cross, "The crate") } },
		boulder("He left the crate behind. Heavy. I have it.")
	),
	on(
		{ focus = at(ME.cross, 3) },
		pixel("The label says ERASER Mk II. Property of the Iron Compass.", "shock")
	),
	on({ focus = at(ME.cross, 2.6) }, atlas("An eraser, for maps. Mark Two. Then what did Mark One do?", "shock")),
	on(
		{ focus = at(ME.rook, 2), marks = { mark("star", "rook", ME.rook, "Rook walks away") } },
		rook("I drove those parts across two continents. Nobody said they erase maps. I am done.", "shock")
	),
	on({
		map = "world",
		clear = true,
		focus = at({ 0.56, 0.30 }, 2),
		marks = { mark("target", "tide", WORLD.med, "Tide's ships") },
		arrows = { arrow("rust", WORLD.mideast, WORLD.levant), arrow("tide", WORLD.levant_sea, WORLD.med_w) },
	}, rook("The other parts went by sea. Admiral Tide's ships carry them west. I know the route.")),
	on({ focus = at(WORLD.med, 2.4) }, atlas("Then we follow the parts to the sea. Ride with us, Lieutenant.")),
})
local M04_FAIL = scene("m04.fail", nil, {
	on({ clear = true, focus = at(ME.cross, 1.4), zones = { zone("rust", ME.cross, 0.15) } }, rust("The crossroads stay mine. Load the crate. We move tonight.", "smug")),
	boulder("Lost it. Next time, an alliance first. Then push."),
	atlas("Crossroads are hard to hold. We try another road, Commander."),
})

-- m05 The Inner Sea (Mediterranean): Tide's fleet carries the Eraser's parts; Flint is his seasick
-- first mate; Skipper Gull lends her boats. After the win Pixel proves the Whiteout came from the
-- ground, somewhere far north.
local MD = {
	fleet = { 0.55, 0.62 },
	east = { 0.83, 0.68 },
	west = { 0.27, 0.38 },
	tide = { 0.36, 0.62 },
	dock_e = { 0.86, 0.82 },
	you = { 0.12, 0.30 },
	shore = { 0.20, 0.42 },
	gull = { 0.62, 0.42 },
	aegean = { 0.68, 0.52 },
	black = { 0.83, 0.17 },
	ionian = { 0.55, 0.45 },
}
local M05_INTRO = scene("m05.intro", "Mediterranean, July 2099", {
	on({ focus = at(MID) }, atlas("The Inner Sea. Land all around, water in the middle. The first sea maps were drawn here.")),
	on(
		{ focus = at(MID, 1.2), arrows = { arrow("tide", MD.east, MD.fleet), arrow("tide", MD.fleet, MD.west) } },
		rook("This is where the parts go. Tide's ships carry them from coast to coast.")
	),
	on(
		{ focus = at(MD.fleet, 2), fx = "scan", marks = { mark("target", "tide", MD.fleet, "Tide's fleet") }, zones = { zone("tide", MD.fleet, 0.06) } },
		pixel("A whole fleet under Iron Compass flags. The flagship is in the middle.", "shock")
	),
	on(
		{ focus = at(MD.fleet, 2.6) },
		tide("I am Admiral Tide. This sea is under my command, and so is every ship on it.", "calm"),
		"tide"
	),
	on({
		focus = at(MID),
		zones = { zone("tide", MD.west, 0.09), zone("tide", MD.aegean, 0.05), zone("tide", MD.east, 0.06), zone("tide", MD.black, 0.06) },
	}, tide("Vex promised me every sea on the new map. For once, the seas will answer to me.", "smug")),
	on(
		{ focus = at(MD.fleet, 2.8) },
		flint("Lt Flint, first officer. The fleet is ready, Admiral. The cargo is secured below.", "calm"),
		"flint"
	),
	on(
		{ focus = at(MD.gull, 2), marks = { mark("base", "gull", MD.gull, "Gull's harbour") } },
		gull("Skipper Gull, harbour master. I taught you to sail, Tide. Not to take the sea.", "angry"),
		"gull"
	),
	on(
		{ focus = at(MD.you, 1.8), marks = { mark("capital", "player", MD.you, "Your capital") }, arrows = { arrow("player", MD.shore, MD.tide) } },
		boulder("Tap land across the water to send a boat. A Port makes gold from trade.")
	),
	on(
		{ focus = at(MID), marks = { mark("target", "tide", MD.tide, "Tide's docks"), mark("target", "tide", MD.dock_e) } },
		atlas("Take the coasts and his ships have nowhere to dock. First to 30% of the map.")
	),
	on(
		{ arrows = { arrow("gull", MD.gull, MD.ionian) } },
		gull("My boats are yours, Commander. My captains know every current here.")
	),
})
local M05_OUTRO = scene("m05.outro", nil, {
	on(
		{ clear = true, focus = at(MID), fx = "redraw", zones = { zone("player", MD.tide, 0.12), zone("player", MD.you, 0.1) }, marks = { mark("capital", "player", MD.you) } },
		tide("My capital, taken from the sea side. I underestimated you, Commander.", "angry")
	),
	on(
		{ focus = at(MD.tide, 2.2), marks = { mark("crate", "tide", MD.tide, "Parts held at dock") } },
		flint("Admiral, the parts are stuck at the docks. We cannot move them now.", "sad")
	),
	on(
		{ focus = at(MD.fleet, 1.8), arrows = { arrow("gull", MD.gull, MD.fleet) } },
		gull("The docks are closed to you, Tide. Go home.")
	),
	on({ focus = at(MID, 1.1) }, pixel("While you sailed, I ran tests on the crate. You need to hear this.")),
	on(
		{ map = "world", clear = true, focus = at(WORLD.north, 1.6), fx = "scan", marks = { mark("target", nil, WORLD.north, "Flash came from here") } },
		pixel("The sun was calm that night. The flash went up, from the ground. Somewhere far north.", "shock")
	),
	on({ focus = at(WORLD.north, 2.2) }, boulder("Someone built it.", "shock")),
	on({ focus = at(MID) }, atlas("Eraser Mark One. Someone wiped the world's maps on purpose. And I fear I know whose hand.", "sad")),
})
local M05_FAIL = scene("m05.fail", nil, {
	on({ clear = true, focus = at(MD.fleet, 1.4), zones = { zone("tide", MD.fleet, 0.12) } }, tide("The sea favours the patient, Commander. Today it favoured me.", "smug")),
	gull("We need more Ports and more boats. Then we sail again."),
	atlas("The sea took this one, Commander. We try again."),
})

-- m06 Old Borders (Europe): Atlas' old map school keeps the last paper map of the world; Madame Smudge
-- wants it for her fake-map shop, with Tide's fleet as her guard. After the win, Vex's school notebook:
-- the upside-down map at the Map Fair, the Council's laugh, and his plan.
local EU = {
	school = { 0.50, 0.57 },
	smudge = { 0.42, 0.63 },
	fleet = { 0.40, 0.43 },
	you = { 0.72, 0.52 },
	sea_w = { 0.22, 0.62 },
	sea_n = { 0.30, 0.28 },
	alps = { 0.52, 0.66 },
}
local M06_INTRO = scene("m06.intro", "Europe, August 2099", {
	on({ focus = at(MID) }, atlas("Europe. Small countries, packed tight. More borders here than anywhere on Earth.")),
	on(
		{ focus = at(EU.school, 2.2), marks = { mark("star", "atlas", EU.school, "Atlas' old school") } },
		atlas("My old map school stands on that hill. In its cellar: the last paper map of the world.")
	),
	on(
		{ focus = at(EU.smudge, 2), marks = { mark("capital", "smudge", EU.smudge, "Smudge's map shop") } },
		smudge("Madame Smudge. I sell maps. Lovely ones. The roads on them lead where I choose.", "smug"),
		"smudge"
	),
	on({
		focus = at(EU.smudge, 1.4),
		arrows = { arrow("smudge", EU.smudge, EU.sea_w), arrow("smudge", EU.smudge, EU.sea_n), arrow("smudge", EU.smudge, EU.school) },
	}, smudge("With no real maps left, everyone buys mine. That school's map is the last thing in my way.", "smug")),
	on(
		{ focus = at(EU.fleet, 2), marks = { mark("target", "tide", EU.fleet, "Tide's fleet") }, zones = { zone("tide", EU.fleet, 0.05) } },
		tide("My fleet guards her coast. The parts must keep moving, Commander.", "calm")
	),
	on({ focus = at(EU.fleet, 2.6) }, flint("Admiral, are we guarding a shop or the parts? I would like to know which.", "sad")),
	on({ focus = at(EU.school, 1.8) }, pixel("Major? You went quiet. You never go quiet.")),
	on(
		{ focus = at(EU.school, 2.4), zones = { zone("atlas", EU.school, 0.04) } },
		atlas("Later, Pixel. First, the school. If Smudge sells that map, it is gone for good.", "sad")
	),
	on(
		{ focus = at({ 0.6, 0.55 }, 1.5), marks = { mark("capital", "player", EU.you, "Your capital") }, arrows = { arrow("player", EU.you, EU.school) } },
		boulder("Too many to fight at once. Alliances on one side. Push on the other.")
	),
	on({ focus = at(MID) }, atlas("The countries fight harder here. First to 35% of the map, Commander. Mind the borders.")),
})
local M06_OUTRO = scene("m06.outro", nil, {
	on(
		{ clear = true, focus = at(EU.school, 1.4), fx = "redraw", zones = { zone("player", EU.school, 0.2) }, marks = { mark("star", "atlas", EU.school, "School saved") } },
		smudge("Keep your school, then. People will still need directions, and I will still be selling.", "angry")
	),
	on(
		{ focus = at(EU.school, 2.6), marks = { mark("crate", "boulder", EU.school, "Old notebook") } },
		boulder("School is safe. I found this in a desk. Old notebook.")
	),
	on({ focus = at(EU.school, 3) }, pixel("The name on the cover is V. Vex. Class of 2079. Major?", "shock")),
	on(
		{ focus = at(EU.school, 2.2), marks = { mark("star", "vex", EU.alps, "Map Fair, 2079") } },
		atlas("He was my best student. At the Map Fair he showed the Council a perfect world map. Upside down.", "sad")
	),
	on({ focus = at(EU.alps, 2.4) }, plume("I was there. Everyone laughed at it. I laughed first. I have never said that aloud.", "sad")),
	on(
		{ map = "world", clear = true, focus = at(MID), fx = "whiteout", zones = { zone("vex", MID, 0.5) } },
		pixel("The last page says: No more maps. Then nobody can laugh at mine.", "shock")
	),
	on({ clear = true, focus = at(MID) }, you("It is not your fault, Major.")),
	on({ focus = at(WORLD.usa, 1.6) }, atlas("I taught him to draw, Commander. I never taught him what a map is for.")),
})
local M06_FAIL = scene("m06.fail", nil, {
	on({ clear = true, focus = at(EU.school, 1.8), marks = { mark("capital", "smudge", EU.school, "Smudge's new shop") } }, smudge("The school is mine. Its last map goes on sale in the morning.", "smug")),
	pixel("Dot found a quieter corner to start from. Ready when you are."),
	atlas("Too many borders at once. We try another way in, Commander."),
})

-- m07 Fifty Lines (United States): Vex in person, cocky, with Smudge, Flint and Ember. Beaten, he
-- boasts: the big Eraser is up north, charging, and this time it wipes paper maps too. His Granny
-- calls him on the work radio.
local US = {
	vex = { 0.45, 0.45 },
	you = { 0.82, 0.42 },
	post = { 0.70, 0.45 },
	v1 = { 0.15, 0.40 },
	v2 = { 0.32, 0.28 },
	v3 = { 0.60, 0.30 },
	v4 = { 0.55, 0.68 },
	v5 = { 0.30, 0.68 },
	smudge = { 0.25, 0.20 },
	flint = { 0.65, 0.74 },
	ember = { 0.15, 0.62 },
}
local M07_INTRO = scene("m07.intro", "United States, September 2099", {
	on({ focus = at(MID) }, atlas("Fifty states, fifty sets of lines. And one old student, waiting for us.")),
	on(
		{ focus = at(US.vex, 2), marks = { mark("capital", "vex", US.vex, "Cmdr Vex") } },
		vex("Major Atlas. My old teacher. You still have the ruler I made you. I noticed.", "calm")
	),
	on({ focus = at(US.vex, 2.6) }, vex("And your new student. I studied every map you drew, Commander. Good. Not good enough.", "smug")),
	on({ focus = at(US.vex, 2.2) }, atlas("Vex. Give the maps back to the world. It is not too late.")),
	on({
		focus = at(MID),
		zones = { zone("vex", US.v1, 0.05), zone("vex", US.v2, 0.05), zone("vex", US.v3, 0.05), zone("vex", US.v4, 0.05), zone("vex", US.v5, 0.05) },
	}, vex("Fifty states, fifty arguments over lines. On my map there will be no arguments.", "calm")),
	on({
		marks = { mark("base", "smudge", US.smudge, "Smudge"), mark("base", "flint", US.flint, "Lt Flint"), mark("base", nil, US.ember, "Lt Ember") },
	}, pixel("He brought Smudge, Flint and Ember. Four commanders against one.", "shock")),
	on(
		{ focus = at(US.vex, 1.4), marks = { mark("target", "vex", US.vex, "Where is the Eraser?") } },
		atlas("Take his capital here and he will have to tell us where the Eraser is.")
	),
	on(
		{ focus = at(US.you, 2), marks = { mark("capital", "player", US.you, "Your capital"), mark("base", "player", US.post, "Defense Post") } },
		boulder("Defense Post on their border. Much harder to take.")
	),
	on({ focus = at(US.vex, 1.6) }, vex("First to 40% decides this country. I suggest you hurry, Commander.", "smug")),
	on({ focus = at(MID), arrows = { arrow("player", US.you, US.vex) } }, atlas("Show him what a map is for, Commander.")),
})
local M07_OUTRO = scene("m07.outro", nil, {
	on(
		{ clear = true, focus = at(MID), fx = "redraw", zones = { zone("player", { 0.6, 0.45 }, 0.25) }, marks = { mark("capital", "player", US.you) } },
		vex("My capital. Twenty years of planning, and a new Commander takes it from me.", "shock")
	),
	on({ focus = at(US.vex, 2) }, atlas("It is over, Vex. Put down the pen.")),
	on({
		map = "world",
		clear = true,
		focus = at(WORLD.north, 2),
		fx = "eraser_charge",
		marks = { mark("antenna", "vex", WORLD.north, "The Eraser") },
	}, vex("Over? The real Eraser is up north, charging. This time it erases paper maps too.", "smug")),
	on(
		{ focus = at(MID), marks = drawn_world() },
		pixel("Paper? That is every map we drew. Oceania, Africa, all of it.", "shock")
	),
	on({ focus = at(WORLD.usa, 1.8) }, granny("Victor. It is your grandmother. I heard all of it on the radio. What have you done?", "sad"), "granny"),
	on(
		{ focus = at({ 0.27, 0.16 }, 1.6), arrows = { arrow("vex", WORLD.usa, WORLD.north) } },
		vex("Not now, Gran. Not on this channel. Flint, Smudge: we go north.", "shock")
	),
	on({ focus = at(WORLD.usa, 2) }, granny("He drew me a map once, when he was nine. It still hangs in my kitchen.", "sad")),
	on({ focus = at(WORLD.north, 1.4) }, atlas("Then we go north too. Pack for the cold, Commander. We are going off the edge of the map.")),
})
local M07_FAIL = scene("m07.fail", nil, {
	on({ clear = true, focus = at(MID), zones = { zone("vex", US.vex, 0.25) } }, vex("Forty percent, and the country is mine. Go home, Commander. The north is not for you.", "smug")),
	pixel("He is ahead, not finished. Dot is still tracking him."),
	atlas("Outnumbered, not beaten. Once more, Commander."),
})

-- ACT III, "The Last Map" -----------------------------------------------------------------------

-- m08 The Frozen Edge (North America): Baroness Frost's castle sits across the one road to the
-- Eraser's antenna. After the win the road is open, the charge is at 80%, and the switch is in Asia:
-- Gull's boats take everyone across.
local NA = {
	antenna = { 0.55, 0.15 },
	castle = { 0.50, 0.28 },
	road = { 0.63, 0.52 },
	you = { 0.72, 0.50 },
	gulf = { 0.63, 0.68 },
	west = { 0.30, 0.50 },
	icefield = { 0.45, 0.22 },
}
local M08_INTRO = scene("m08.intro", "North America, October 2099", {
	on({ focus = at(MID) }, card("ACT III", "The Last Map")),
	on(
		{ focus = at(MID), arrows = { arrow(nil, NA.gulf, NA.castle) } },
		atlas("From the warm sea in the south to the ice up north. A whole continent to draw.")
	),
	on(
		{ focus = at(NA.antenna, 2.4), fx = "eraser_charge", marks = { mark("antenna", "vex", NA.antenna, "Eraser antenna") } },
		pixel("Dot found it. A giant antenna at the top of the ice. The Eraser fires from there.", "shock")
	),
	on(
		{ focus = at({ 0.56, 0.3 }, 1.4), arrows = { arrow(nil, NA.road, NA.castle), arrow(nil, NA.castle, NA.antenna) } },
		rook("Only one road goes there. I drove it once, with the parts. There is a castle on it.")
	),
	on(
		{ focus = at(NA.castle, 2.2), marks = { mark("capital", "frost", NA.castle, "Frost's castle") }, zones = { zone("frost", NA.icefield, 0.12) } },
		frost("Good evening. I am Baroness Frost. This road is mine, and it is closed.", "calm"),
		"frost"
	),
	on({ focus = at(NA.castle, 2.6) }, frost("No maps means no roads north. No roads means nobody comes. I prefer it that way.", "calm")),
	on({ focus = at(NA.castle, 2) }, boulder("She is very polite. I do not like it.", "shock")),
	on(
		{ focus = at({ 0.6, 0.35 }, 1.3), marks = { mark("capital", "player", NA.you, "Your capital") }, arrows = { arrow("player", NA.you, NA.castle) } },
		atlas("Take her road and the way north is open. First to 40% of the map.")
	),
})
local M08_OUTRO = scene("m08.outro", nil, {
	on(
		{ clear = true, focus = at(NA.castle, 1.4), fx = "redraw", zones = { zone("player", NA.icefield, 0.2) }, marks = { mark("capital", "player", NA.you) } },
		frost("My capital. How unexpected. Well drawn, Commander. I mean that.", "calm")
	),
	on({ focus = at(NA.castle, 2.4) }, frost("The road is yours. I will not stand in it again. Go north, Commander.", "sad")),
	on(
		{ focus = at({ 0.55, 0.2 }, 1.6), arrows = { arrow("player", NA.castle, NA.antenna) } },
		boulder("Road is open. Snow is cleared. We move.")
	),
	on(
		{ focus = at(NA.antenna, 2.6), fx = "eraser_charge", marks = { mark("antenna", "vex", NA.antenna, "80% charged") } },
		pixel("The antenna is glowing. The charge is at 80%. We have days, not weeks.", "shock")
	),
	on({
		map = "world",
		clear = true,
		focus = at({ 0.52, 0.16 }, 1.3),
		marks = { mark("antenna", "vex", WORLD.north, "Antenna"), mark("eraser", "static", WORLD.control, "Control room") },
		arrows = { arrow("static", WORLD.control, WORLD.north) },
	}, atlas("We can't switch it off from here. The control room is across the sea, in Asia.")),
	on(
		{ focus = at(WORLD.pacific_w, 1.8), marks = { mark("target", "gull", WORLD.pacific_w, "Gull's boats") } },
		gull("Then we sail. My boats are ready, and the crossing is calm this time of year.")
	),
	on({ focus = at(WORLD.asia, 1.6) }, atlas("One giant map stands between us and that switch. No time to waste, Commander.")),
})
local M08_FAIL = scene("m08.fail", nil, {
	on({ clear = true, focus = at(NA.castle, 1.6), zones = { zone("frost", NA.icefield, 0.2) } }, frost("The road stays closed, Commander. Turn back before the snow does it for you.", "calm")),
	boulder("Cold. Hard. We dig in deeper next time."),
	atlas("I lost my first map of the north too. Again, Commander."),
})

-- m09 The Giant (Asia): Dr. Static in the Eraser's control room, watched by Flint and Ember. After the
-- win he changes sides and hands over the off-code; but Vex has the master key.
local AS = {
	control = { 0.55, 0.35 },
	you = { 0.79, 0.40 },
	sea = { 0.97, 0.48 },
	landing = { 0.84, 0.47 },
	flint = { 0.47, 0.50 },
	ember = { 0.62, 0.26 },
	india = { 0.42, 0.62 },
}
local M09_INTRO = scene("m09.intro", "Asia, November 2099", {
	on({ focus = at(MID) }, atlas("Asia. The biggest land on Earth, and the hardest map I ever drew.")),
	on(
		{ focus = at(AS.landing, 2), arrows = { arrow("gull", AS.sea, AS.landing) }, marks = { mark("capital", "player", AS.you, "Your capital") } },
		gull("Landing now. Everyone ashore. The boats wait for no one.")
	),
	on(
		{ focus = at(AS.control, 1.8), fx = "eraser_charge", marks = { mark("eraser", "static", AS.control, "Control room") } },
		pixel("The Eraser's control room is right in the middle. Charge is at 90%.")
	),
	on(
		{ focus = at(AS.control, 2.6) },
		static("Visitors. I am Dr. Static. Please do not touch anything. Everything here is live.", "shock"),
		"static"
	),
	on({ focus = at(AS.control, 2.8) }, static("I built the Eraser to correct errors in the maps. That is what Vex told me it was for.", "sad")),
	on({
		focus = at(AS.control, 1.6),
		marks = { mark("base", "flint", AS.flint, "Lt Flint"), mark("base", nil, AS.ember, "Lt Ember") },
	}, vex("Static. You are not here to explain. Stop them. Flint and Ember are watching you.", "angry")),
	on({ focus = at(AS.control, 2.4) }, boulder("He is scared. Not mean.")),
	on(
		{ focus = at({ 0.66, 0.38 }, 1.4), arrows = { arrow("player", AS.you, AS.control) }, zones = { zone("player", AS.you, 0.06) } },
		atlas("Win here and the off-code is ours. Use everything: alliances, Cities, Ports, boats.")
	),
	on({ focus = at(MID) }, atlas("First to 45% of the map. It is a long way across. Begin.")),
})
local M09_OUTRO = scene("m09.outro", nil, {
	on(
		{ clear = true, focus = at(AS.control, 1.4), fx = "redraw", zones = { zone("player", { 0.65, 0.38 }, 0.25) }, marks = { mark("eraser", "static", AS.control) } },
		static("You won. Good. I mean that. I have not slept since the Whiteout.", "sad")
	),
	on({ focus = at(AS.control, 2.4) }, pixel("Doctor. Is there an off switch?")),
	on(
		{ focus = at(AS.control, 3), marks = { mark("crate", "static", AS.control, "The off-code") } },
		static("There is an off-code. Seven numbers. I kept it hidden from Vex. Here.")
	),
	on({ focus = at(AS.flint, 2.2), marks = { mark("base", "flint", AS.flint, "Lt Flint") } }, flint("Ember. If the Doctor can walk away from this, so can we. Think about it.", "shock")),
	on({
		map = "world",
		clear = true,
		focus = at(WORLD.north, 2),
		marks = { mark("target", "vex", WORLD.north, "Master key") },
	}, vex("Nobody walks away. The code needs the master key, and the key is with me.", "angry")),
	on(
		{ focus = at(MID), fx = "eraser_charge", zones = { zone("vex", { 0.3, 0.3 }, 0.26) } },
		vex("One last map, Commander. The whole world. If I hold half of it first, the Eraser fires.", "calm")
	),
	on({ clear = true, focus = at(WORLD.control, 2) }, atlas("Then we draw faster. Dr. Static, you are with us now.")),
	on({ focus = at(WORLD.control, 2.4) }, static("Thank you. I will make this right.")),
})
local M09_FAIL = scene("m09.fail", nil, {
	on({ clear = true, focus = at(AS.control, 1.4), zones = { zone("static", AS.control, 0.2) } }, static("I held the map. I did not want to. The charge keeps rising.", "sad")),
	pixel("He did not want that win. Charge is still at 90%. We go again."),
	atlas("The giant held today. Up again, Commander."),
})

-- m10 The Last Map (World): Vex and every captain. If Vex holds half first, the Eraser fires (a loss:
-- it "has to warm up", so there is always one more try). Won, the key is ours and the Eraser sleeps.
local M10_INTRO = scene("m10.intro", "The World, December 2099", {
	on({ focus = at(MID) }, atlas("This is it, Commander. The World map. The last blank page.")),
	on(
		{ focus = at(WORLD.north, 2), fx = "eraser_charge", marks = { mark("antenna", "vex", WORLD.north, "Eraser: 99%") } },
		pixel("Eraser charge: 99%. It fires the moment Vex holds half the world. We cannot let him.", "shock")
	),
	on({
		focus = at(MID),
		marks = {
			mark("capital", "vex", WORLD.usa, "Cmdr Vex"),
			mark("base", "rust", WORLD.africa, "Cpt Rust"),
			mark("target", "tide", WORLD.atlantic, "Adm Tide"),
			mark("base", "frost", WORLD.namerica, "Lady Frost"),
		},
	}, vex("Every captain I have is here, Commander. Every promise I made comes due today.", "calm")),
	on({ focus = at(WORLD.africa, 2) }, rust("My convoys are on every road from here to the coast, Commander.", "smug")),
	on({ focus = at(WORLD.atlantic, 2) }, tide("My fleet holds the Atlantic. You will not cross it easily.", "smug")),
	on({ focus = at(WORLD.namerica, 2) }, frost("Good evening again, Commander. The north stands with Vex. For now.", "calm")),
	on({ focus = at(WORLD.usa, 2.2) }, granny("Commander, this is his grandmother. Stop him. Please. But bring him home.", "sad")),
	on(
		{ focus = at(WORLD.control, 2), marks = { mark("eraser", "static", WORLD.control, "Off-code ready") } },
		static("The off-code works. I tested it nine times. I only need that key, Commander.")
	),
	on({
		focus = at(MID),
		marks = { mark("capital", "player", WORLD.oceania, "You started here") },
		zones = { zone("player", WORLD.oceania, 0.05) },
	}, atlas("If he holds half first, even the paper maps are gone. So hold it first. Finish the map.")),
	on({ focus = at(MID, 1.1) }, you("Then we finish it.")),
})
local M10_OUTRO = scene("m10.outro", nil, {
	on(
		{ clear = true, focus = at(MID), fx = "redraw", zones = { zone("player", { 0.55, 0.4 }, 0.4) } },
		vex("My capital. My key. I had the whole world drawn, Commander. In my head it was finished.", "shock")
	),
	on(
		{ focus = at(WORLD.north, 2.2), marks = { mark("antenna", "vex", WORLD.north, "Stopped at 99%") } },
		pixel("The charge stopped at 99%. It is holding. It is not firing.", "happy")
	),
	on(
		{ focus = at(WORLD.control, 2), marks = { mark("eraser", "static", WORLD.control, "Powered down") } },
		static("Key in, code in: the Eraser is asleep. What happens to it now is up to you, Commander.")
	),
	on({ focus = at(MID), marks = drawn_world() }, boulder("It holds. Every line holds.", "happy")),
	on({ focus = at(MID, 1.1) }, atlas("Every map you drew is safe, Commander. Every single line. You did it.", "happy")),
	on({ focus = at(WORLD.usa, 2) }, vex("It is a good map. Better than mine. I did not want to see that.", "sad")),
})
local M10_FAIL = scene("m10.fail", nil, {
	on(
		{ clear = true, focus = at(MID), fx = "eraser_charge", zones = { zone("vex", { 0.35, 0.35 }, 0.3) } },
		vex("Half the world. Static, fire the Eraser. Static? Why is it not firing?", "angry")
	),
	static("I slowed the warm-up. It buys you one more try, Commander. Go."),
	atlas("The page is still there, Commander. Once more."),
})

-- Epilogue (after mission 10 is first won): the first satellite is back, the Council makes the player
-- Chief Map-Maker, and the sleeping Eraser is theirs. Vex tempts, Static and Atlas speak up, and the
-- last step is the choice: smash it (ending_good) or keep it (ending_bad).
local EPILOGUE = scene("epilogue", "The World Council, New Year's Eve 2099", {
	on({ focus = at(MID), marks = drawn_world() }, card("EPILOGUE", "New Year's Eve, 2099")),
	on(
		{ clear = true, focus = at(WORLD.council, 2.2), marks = { mark("eraser", nil, WORLD.council, "The Eraser") } },
		narrate("The Eraser stood in the great map hall, powered down, the master key still in it.")
	),
	on({ focus = at(MID), fx = "scan" }, pixel("Look up. A light just blinked. That is a satellite. The first one is back.", "happy")),
	on(
		{ clear = true, focus = at(WORLD.council, 2), marks = { mark("star", "player", WORLD.council, "Chief Map-Maker") } },
		plume("The Council has voted, without one objection. Commander, you are the new Chief Map-Maker.", "happy")
	),
	on({ focus = at(WORLD.council, 2.4) }, atlas("Chief Map-Maker. That was my post for thirty years. It is in better hands now.", "happy")),
	on(
		{ focus = at(MID), fx = "eraser_charge", zones = { zone("player", MID, 0.5) } },
		vex("Congratulations, Commander. The Eraser is yours. One command, and your map is the only one.", "calm")
	),
	on({ focus = at(MID, 1.2) }, vex("Nobody could ever laugh at it. Nobody could ever change a line. You know I am right.", "calm")),
	on(
		{ clear = true, focus = at(WORLD.council, 2), marks = { mark("eraser", nil, WORLD.council, "The Eraser") } },
		static("Or we destroy it, and nobody uses it ever again. It is your map, Commander.")
	),
	on({ focus = at(WORLD.council, 2.2) }, gull("The seas are open again, Commander. I would like them to stay that way.")),
	on(
		{ focus = at(WORLD.council, 2.4) },
		atlas("A map is for finding each other, Commander. The choice is yours. It always was.")
	),
	on({ focus = at(WORLD.council, 2.8) }, {
		choice = {
			prompt = "What do you do with the Eraser?",
			options = {
				{ text = "Destroy it", ending = "good" },
				{ text = "Keep it for yourself", ending = "bad" },
			},
		},
	}),
})

-- The good ending: the Eraser is smashed, colour comes back, the maps belong to everyone, the Council
-- says sorry, and Vex redraws his map with Atlas (the right way up).
local ENDING_GOOD = scene("ending_good", "The great map hall, midnight", {
	on(
		{ clear = true, focus = at(WORLD.council, 2.4), marks = { mark("eraser", nil, WORLD.council, "The Eraser") } },
		narrate("The Commander took the hammer Sgt. Boulder held out, and stepped up to the machine.")
	),
	on({ focus = at(WORLD.council, 2.8) }, boulder("Do it. Then I build something better from the pieces.")),
	on(
		{ clear = true, focus = at(WORLD.council, 2.2), marks = { mark("crate", nil, WORLD.council, "Pieces") } },
		narrate("One blow. The Eraser split apart, and the hum it had made since the Whiteout finally stopped.")
	),
	on({ clear = true, focus = at(MID), fx = "redraw" }, narrate("Colour rolled back over the world. Every coast, every river, every line.")),
	on({
		focus = at(MID),
		marks = {
			mark("star", nil, WORLD.oceania),
			mark("star", nil, WORLD.samerica),
			mark("star", nil, WORLD.africa),
			mark("star", nil, WORLD.europe),
			mark("star", nil, WORLD.usa),
			mark("star", nil, WORLD.asia),
		},
	}, plume("The maps belong to everyone. Every country draws its own lines. So the Council rules.", "happy")),
	on({ clear = true, focus = at(WORLD.council, 2) }, plume("Vex. We laughed at your map once. We were wrong. I am sorry.", "sad")),
	on({ focus = at(WORLD.council, 2.4) }, vex("Sorry. Twenty years, and nobody once said that word to me.", "shock")),
	on(
		{ focus = at(MID), fx = "redraw" },
		atlas("Here is a pen, Vex. Draw with us. Any way up you like.", "happy")
	),
	on(
		{ zones = { zone("vex", WORLD.atlantic, 0.07), zone("vex", WORLD.pacific, 0.08), zone("vex", WORLD.indian, 0.07) } },
		vex("Together, then. I will start with the oceans. I always drew them best.", "calm")
	),
	on({ focus = at(WORLD.usa, 1.8) }, granny("That map goes on my wall, Victor. Right next to the first one.", "happy")),
	on({ clear = true, focus = at(MID), fx = "scan" }, pixel("Dot just received the first satellite picture. The whole world, in colour.", "happy")),
	on(
		{ focus = at(WORLD.council, 2), marks = { mark("star", "player", WORLD.council, "Chief Map-Maker") } },
		atlas("This pen drew my very first map. It is yours now, Chief Map-Maker.")
	),
	on({ clear = true, focus = at(MID), marks = drawn_world() }, atlas("The world is back on the map, Commander. And this time it belongs to everyone.", "happy")),
	on({ focus = at(MID) }, card("GOOD ENDING", "The map belongs to everyone")),
})

-- The bad ending: the Commander keeps the Eraser. The Iron Compass salutes, the Eraser fires, the world
-- turns white but for one map, and the friends walk away. Quiet and a little spooky, never violent;
-- Dr. Static's last word is the hint that the other ending exists.
local ENDING_BAD = scene("ending_bad", "The great map hall, midnight", {
	on(
		{ clear = true, focus = at(WORLD.council, 2.4), fx = "eraser_charge", marks = { mark("eraser", "player", WORLD.council, "Your Eraser") } },
		narrate("The Commander put the key in their pocket. The Eraser began to hum.")
	),
	on({
		focus = at(WORLD.council, 1.6),
		marks = {
			mark("base", "vex", WORLD.north, "Cmdr Vex"),
			mark("base", "rust", WORLD.africa, "Cpt Rust"),
			mark("target", "tide", WORLD.atlantic, "Adm Tide"),
		},
	}, vex("So you understand after all. Iron Compass: you answer to the Commander now.", "smug")),
	on({ focus = at(WORLD.africa, 2) }, rust("Understood, Commander. Which roads carry your name first?", "calm")),
	on({ focus = at(WORLD.atlantic, 2) }, flint("Yes, Commander. Is there still a ship for me in all this?", "sad")),
	on(
		{ clear = true, focus = at(MID), fx = "eraser_fire", marks = { mark("eraser", "player", WORLD.council) } },
		narrate("The Eraser fired. A soft white wave rolled over every map in the world.")
	),
	on(
		{ clear = true, focus = at(MID), fx = "whiteout", zones = { zone("player", MID, 0.5) } },
		narrate("Every map but one: yours. Every country and every sea now has the same name.")
	),
	on(
		{ focus = at({ 0.7, 0.45 }, 1.4), arrows = { arrow("pixel", WORLD.council, WORLD.oceania) } },
		pixel("I cannot find my own street any more. I am going home, if I can find it.", "sad")
	),
	on(
		{ focus = at({ 0.4, 0.4 }, 1.4), arrows = { arrow("boulder", WORLD.council, WORLD.samerica) } },
		boulder("I built for everyone. Not for one.", "sad")
	),
	on(
		{ focus = at(WORLD.council, 1.8), arrows = { arrow("atlas", WORLD.council, WORLD.mideast) } },
		atlas("I taught two students. Both chose one map with one name. Where did I go wrong?", "sad")
	),
	on({ focus = at(WORLD.namerica, 1.8) }, frost("A perfectly quiet world. No visitors. Not even your friends.", "calm")),
	on(
		{ focus = at(WORLD.council, 2.6), marks = { mark("eraser", "player", WORLD.council) } },
		narrate("The great map hall went silent. One map hung on the wall, and nobody came to read it.")
	),
	on({ focus = at(MID) }, card("BAD ENDING", "One map. One name. Nobody left.")),
	on({ focus = at(WORLD.council, 2) }, static("Commander. The Eraser can still be undone. If you ever choose again, I will be here.")),
})

Campaign.PROLOGUE = PROLOGUE
Campaign.EPILOGUE = EPILOGUE
Campaign.SCENES = SCENES

--- The two endings: the epilogue's choice plays one; the Campaign window counts them ("Endings n/2").
local ENDINGS: { [string]: Ending } = {
	good = {
		id = "good",
		scene = ENDING_GOOD.id,
		title = "The Map for Everyone",
		line = "You destroyed the Eraser. The maps came back, and Vex drew again.",
	},
	bad = {
		id = "bad",
		scene = ENDING_BAD.id,
		title = "The Only Map",
		line = "You kept the Eraser. One map, one name, and nobody left to read it.",
	},
}
Campaign.ENDINGS = ENDINGS

-- ---------------------------------------------------------------------------------------------
-- The missions
-- ---------------------------------------------------------------------------------------------

local EMBER, MOSS = Campaign.OFFICERS[1], Campaign.OFFICERS[2]

--- A mission's rivals: its boss first, under his `short` name (`smart` = the Standard AI with a
--- player's troops, else a beginner), then the others, all beginners: a CAST id (its `short` name) or
--- an officer's name as it is.
local function rivals(boss: string, smart: boolean, others: { string }?): { any }
	local out: { any } = { { name = CAST[boss].short, smart = smart } }
	for _, who in others or {} do
		local c = CAST[who]
		table.insert(out, { name = if c ~= nil then c.short else who, smart = false })
	end
	return out
end

-- ---------------------------------------------------------------------------------------------
-- Mid-match events (see the header): the story while the player plays
-- ---------------------------------------------------------------------------------------------

local EVENTS: { [string]: { any } } = {
	-- Act I. Mission 1 is the tutorial: radio lines only, late enough to follow its steps.
	m01 = {
		{ id = "m01_council", land = 0.05, say = plume("Council here. We can see your borders from the hall. Keep going, Commander.") },
		{ land = 0.075, say = atlas("Whoever redraws the map, leads. That is the rule. Keep drawing, Commander.") },
		{ id = "m01_crackle", at = 300, say = atlas("That noise on the channel again. Someone is still listening.", "shock") },
		{ after = "m01_crackle", delay = 30, say = atlas("One thing troubles me. The flash came at midnight, with the sun on the far side.") },
		{ at = 420, say = plume("The Council is ready to recognise your map the moment you reach 10%.") },
	},
	-- Rook's flags: every flag a Vex name, every Vex name a Rust Road. And Rook is just lost.
	m02 = {
		{ id = "m02_camp", at = 60, ping = "boss_capital", say = pixel("Dot found Rook's camp. He plants a flag every ten steps.") },
		{ after = "m02_camp", delay = 25, say = rook("Flag forty. This hill belongs to the Iron Compass now.", "smug") },
		{
			id = "m02_plan",
			boss_land = 0.06,
			ping = "boss_border",
			scene = {
				rook("Lt Rook to Captain Rust. All the flags are up. Is that enough for my badge?"),
				rust("Badge later. Every flag puts Vex on the map, and every road on it runs through me.", "smug"),
				pixel("So that is the plan. Flags become borders, and borders become his roads. Not here.", "angry"),
			},
		},
		{ land = 0.08, say = boulder("Good land. Build a City here. People need homes, not flags.") },
		{ land = 0.14, say = rook("Commander? Your map is better than mine. Do not tell Rust I said so.", "sad") },
		{ at = 330, say = atlas("Rook follows orders he does not understand. Nobody ever gave that boy a map.", "sad") },
	},
	-- Rust's race: his trucks charge, Boulder pays for a City, and the last truck hums.
	m03 = {
		{ at = 45, ping = "boss_capital", say = rust("Two roads open already, Commander. Both of them lead to me.", "smug") },
		{
			id = "m03_charge",
			boss_land = 0.08,
			attack = { share = 0.25 },
			ping = "player_border",
			fx = "alarm",
			scene = {
				rust("Convoy, line up. Full push at the Commander's border. Now.", "angry"),
				pixel("Here they come. Rust's whole column is heading for our border.", "shock"),
			},
		},
		{
			after = "m03_charge",
			delay = 15,
			gift = { from = "boulder", gold = 125000 },
			say = boulder("Gold for a City. Build it behind that border. Then hold."),
		},
		{ land = 0.12, say = pixel("Dot is tailing Rust's last truck. It hums. Trucks do not hum.", "shock") },
		{ land = 0.18, say = rust("Vex promised me every road. The middle is mine. Stay out of it.", "angry") },
		{ at = 420, say = atlas("Someone promised Rust every road in the world. Who makes a promise like that?") },
	},
	-- Act II. The humming truck at the crossroads: Vex's Atom, a warm crate, Rust's last stand.
	m04 = {
		{ at = 40, ping = "boss_capital", say = pixel("The machine truck is parked in Rust's capital. Dot can hear it from here.", "shock") },
		{
			id = "m04_atom",
			boss_land = 0.10,
			nuke = { kind = "atom", target = "player_border" },
			ping = "player_border",
			fx = "alarm",
			scene = {
				rust("Vex sent me an Atom. Target the Commander's border, not the capital. Launch.", "smug"),
				pixel("Launch detected. It is heading for our border, not the capital. Brace.", "shock"),
				boulder("Lost a corner. Land comes back. We redraw it."),
			},
		},
		{ after = "m04_atom", delay = 20, say = atlas("We lost ground, not the capital. Retake it, then build a Defense Post there.") },
		{ id = "m04_crate", land = 0.15, say = rook("Captain? The crate is warm, and it is humming louder. What is in it?", "shock") },
		{ after = "m04_crate", delay = 8, say = rust("Do not touch Vex's crate, Rook. You drive. You do not ask.", "angry") },
		{ boss_land = 0.20, attack = { share = 0.3 }, ping = "player_border", say = rust("Every truck I have left. Everything at their border. Go.", "angry") },
	},
	-- Tide's sea: the parts go by ship; Gull pays for a Port; the fleet charges the coast.
	m05 = {
		{ at = 45, ping = "boss_capital", say = tide("Every ship on this sea flies my flag, Commander. Soon every sea will.", "smug") },
		{ at = 120, say = flint("Admiral, the crates in the hold are humming louder. The crew has questions.", "sad") },
		{
			land = 0.08,
			gift = { from = "gull", gold = 125000 },
			scene = {
				gull("Harbour fees waived. Here is gold for a Port. Build it on this coast."),
				pixel("A Port on our coast is one less dock for Tide's ships."),
			},
		},
		{
			boss_land = 0.12,
			attack = { share = 0.3 },
			ping = "player_border",
			fx = "alarm",
			scene = {
				tide("All ships, full speed at that coast. Land every troop we carry.", "angry"),
				gull("He always did go straight at a problem. Hold the shore, Commander."),
			},
		},
		{ land = 0.18, say = rook("The parts go west from here. I marked the route. It is right this time.") },
		{ at = 480, say = atlas("Parts by truck, parts by ship. Someone is building something very large.") },
	},
	-- Smudge's shop: she wants the school to sell the ONLY map; Atlas goes quiet; the Council helps.
	m06 = {
		{ at = 45, ping = "boss_capital", say = smudge("Maps for sale. Every road on them passes one of my shops. Convenient, is it not?", "smug") },
		{
			boss_land = 0.08,
			attack = { share = 0.25 },
			ping = "player_border",
			scene = {
				smudge("No real maps means everyone buys mine. With that school, I own the last true one.", "smug"),
				atlas("The last paper map of the world is in that cellar. She would sell it by the inch.", "angry"),
			},
		},
		{ id = "m06_quiet", at = 200, say = atlas("I taught in that school for twenty years. One student most of all. Never mind.", "sad") },
		{ after = "m06_quiet", delay = 30, say = pixel("That is the second time you have said never mind, Major.", "shock") },
		{
			boss_land = 0.16,
			nuke = { kind = "atom", target = "player_border" },
			ping = "player_border",
			fx = "alarm",
			scene = {
				smudge("Tide lent me an Atom. Their border, if you please. Not the capital.", "smug"),
				pixel("Launch detected. It is coming down on our border, not the capital. Brace.", "shock"),
			},
		},
		{ land = 0.22, gift = { from = "plume", gold = 250000 }, say = plume("The Council has voted to help. Gold for the defence of the school. Use it well.") },
	},
	-- Vex in person: why he does it, his Atom, Boulder's builders, "up north".
	m07 = {
		{ at = 40, ping = "boss_capital", say = vex("Every state you take, I take back. I have planned this for twenty years.", "calm") },
		{
			boss_land = 0.08,
			attack = { share = 0.3 },
			ping = "player_border",
			scene = {
				vex("Twenty years ago they laughed at my map. Soon it will be the only one left.", "angry"),
				atlas("Nobody laughs at a map that helps people find each other, Vex. Draw that kind.", "sad"),
				vex("No more lessons, Major. Ember, Flint: push on their border.", "angry"),
			},
		},
		{
			id = "m07_atom",
			at = 240,
			nuke = { kind = "atom", target = "player_border" },
			ping = "player_border",
			fx = "alarm",
			say = vex("An Atom for your border, Commander. Not your capital. I am not careless.", "calm"),
		},
		{ after = "m07_atom", delay = 15, gift = { from = "boulder", troops = 50000 }, say = boulder("My builders came. They build. They also hold a line.") },
		{ land = 0.20, say = pixel("Dot is listening to Vex's radio. He keeps saying up north. Up north where?", "shock") },
		{ boss_land = 0.28, attack = { share = 0.35 }, ping = "player_border", say = vex("Everyone, all in. Draw over their lines.", "angry") },
	},
	-- Act III. Frost's road to the antenna: a polite push, Granny's jam money, a gift-wrapped Atom.
	m08 = {
		{ at = 40, ping = "boss_capital", fx = "eraser_charge", say = pixel("The antenna up north is glowing. The Eraser's charge is at 70%.", "shock") },
		{ at = 150, say = frost("Before the maps, nobody came north. After them, everyone did. You see my point.", "calm") },
		{
			boss_land = 0.10,
			attack = { share = 0.35 },
			ping = "player_border",
			scene = {
				frost("Ember, Moss: push them off my road. All at once, please.", "calm"),
				boulder("Here they come. Dig in. Defense Posts on that border."),
			},
		},
		{
			land = 0.15,
			gift = { from = "granny", gold = 300000 },
			scene = {
				granny("Commander, this is Victor's grandmother. I sold what I could. Use it for Cities."),
				granny("And if you reach my grandson, tell him I still have his first map.", "sad"),
			},
		},
		{
			id = "m08_atom",
			boss_land = 0.20,
			nuke = { kind = "atom", target = "player_border" },
			ping = "player_border",
			fx = "alarm",
			scene = {
				frost("An Atom for their border. Mind the snow it throws up, Commander.", "calm"),
				pixel("It hit the border. We lost ground, the capital is untouched. Keep moving.", "shock"),
			},
		},
		{ after = "m08_atom", delay = 20, say = rook("I know this road. Keep going. It bends left at the ridge.") },
	},
	-- Static's control room: sorry at every step, Vex's orders, an Atom on the emptiest bit, Gull's boats.
	m09 = {
		{ at = 40, ping = "boss_capital", fx = "eraser_charge", say = pixel("Control room in sight. Eraser charge: 90% and rising.", "shock") },
		{ at = 140, say = static("I only wanted to correct the maps. It erased all of them. I am sorry.", "sad") },
		{
			boss_land = 0.10,
			attack = { share = 0.35 },
			ping = "player_border",
			scene = {
				vex("Static. I can see you hesitating. Attack them. Now.", "angry"),
				static("Attacking. Ember, take the left flank. Slowly.", "sad"),
			},
		},
		{
			boss_land = 0.18,
			nuke = { kind = "atom", target = "player_border" },
			ping = "player_border",
			fx = "alarm",
			say = static("Vex ordered an Atom. I aimed it at the emptiest land I could find.", "sad"),
		},
		{
			land = 0.20,
			gift = { from = "gull", gold = 400000, troops = 30000 },
			say = gull("Boats in. Gold and fresh troops, straight off the dock."),
		},
		{ land = 0.32, say = flint("Ember. The Doctor is losing on purpose. I think we should too.", "shock") },
	},
	-- The last map: every captain at once, everyone's gifts, Vex's Hydrogen, the Eraser's warm-up, Granny.
	m10 = {
		{ at = 30, ping = "boss_capital", say = pixel("Dot sees Vex's capital. The master key is there. Take the capital, take the key.", "shock") },
		{
			boss_land = 0.15,
			attack = { share = 0.4 },
			ping = "player_border",
			fx = "alarm",
			scene = {
				vex("Captains. Rust by road, Tide by sea, Frost by snow. Everyone at the Commander.", "angry"),
				rust("Nothing personal, Commander. Roads are roads.", "smug"),
				atlas("Hold the line, Commander. Then push back twice as hard."),
			},
		},
		{
			land = 0.25,
			gift = { from = "boulder", gold = 500000, troops = 50000 },
			scene = {
				boulder("Everyone we met sent something. Gold. Troops. Builders."),
				gull("Every harbour on the Inner Sea sent its boats. They are yours."),
			},
		},
		{
			boss_land = 0.25,
			nuke = { kind = "hydrogen", target = "player_border" },
			ping = "player_border",
			fx = "alarm",
			scene = {
				vex("Launch the Hydrogen. Their border, never the capital. I still need a map to rule.", "calm"),
				pixel("Hydrogen launch. It will take a large piece of border, but the capital is safe.", "shock"),
			},
		},
		{
			boss_land = 0.35,
			fx = "whiteout_pulse",
			scene = {
				narrate("Far away, the Eraser hummed. A soft white ripple ran over the edge of every map."),
				static("That was a warm-up pulse. At half the world it fires for real. Faster, Commander.", "shock"),
			},
		},
		{
			land = 0.40,
			scene = {
				granny("Victor, it is Gran. If you fire that machine, there is no coming back from it.", "sad"),
				vex("Gran, get off this channel. Please. Not now.", "shock"),
			},
		},
	},
}

local LEVELS: { any } = {
	{
		id = "m01",
		title = "First Light",
		place_line = "Oceania, March 2099",
		act = "act1",
		boss = "rust",
		map = "oceania@60",
		difficulty = 0,
		opts = { tribes = 30, countdown_ticks = 10, nation_limit = 8 },
		goal = 0.10,
		goal_line = "Learn the ropes, then draw 10% of the map",
		why = "The Council needs one new map to believe the world can be redrawn. Draw the very first one here.",
		race = false,
		tutorial = true,
		briefing = {
			lines = {
				"Commander, Major Atlas. Do you read me?",
				"The Whiteout wiped every map. We start again right here, with one capital.",
				"I will talk you through it. We draw the first lines together.",
			},
		},
		scenes = { intro = M01_INTRO, outro = M01_OUTRO, fail = M01_FAIL },
		beats = {
			spawn = atlas("Capital placed. The bright land is yours."),
			trained = atlas("Training complete. Now hold 10% of the map."),
			half = atlas("Half way there. Good work."),
			close = atlas("Almost 10%. Keep pushing, Commander."),
			first_conquest = atlas("Your first country. It goes on the map."),
			victory = atlas("The first new map since the Whiteout. And it is yours.", "happy"),
			defeat = atlas("The capital has fallen. Regroup. We go again."),
			sting = rust("Tell Vex. The new Commander can draw.", "smug"),
		},
		par_minutes = { two = 9, three = 6 },
	},
	{
		id = "m02",
		title = "The Long Coast",
		place_line = "South America, April 2099",
		act = "act1",
		boss = "rook",
		map = "southamerica@60",
		difficulty = 0,
		opts = { tribes = 50, nation_limit = 10, rivals = rivals("rook", false) },
		goal = 0.20,
		goal_line = "Draw 20% of the map",
		why = "Lt Rook's scouts plant Iron Compass flags on this coast. Every flag puts Vex's name on the map.",
		race = false,
		briefing = {
			lines = {
				"South America. Mountains on one side, jungle on the other.",
				"Lt Rook's scouts plant Iron Compass flags on the coast. Each one puts Vex's name on the map.",
				"Sgt. Boulder joins us. Build a City, then hold 20% of the map.",
			},
		},
		scenes = { intro = M02_INTRO, outro = M02_OUTRO, fail = M02_FAIL },
		beats = {
			spawn = atlas("Take the empty land first. It costs the least."),
			boss_taunt = rook("Flags going up. This coast belongs to the Iron Compass.", "smug"),
			first_land = boulder("Good. Let the troops refill. Then push."),
			tip = boulder("Got gold? Build a City. More people. More troops."),
			first_conquest = atlas("One more country on your map. Well done."),
			quarter = atlas("A quarter of the way. Keep moving."),
			half = pixel("Half way. Rook's scouts are pulling back from the coast."),
			close = atlas("Close now. One more push, Commander."),
			behind = pixel("Dot says Rook holds more land than we do. Move faster.", "shock"),
			vex_out = pixel("Rook has lost his capital. His scouts are falling back."),
			victory = atlas("South America is on paper again. Thanks to you.", "happy"),
			defeat = atlas("We lost the capital. No map is finished in one try."),
			sting = rook("Rust will be angry. I do not even know the way back to him.", "sad"),
		},
		par_minutes = { two = 9, three = 6 },
	},
	{
		id = "m03",
		title = "Sand Lines",
		place_line = "Africa, May 2099",
		act = "act1",
		boss = "rust",
		map = "africa@60",
		difficulty = 0,
		opts = { tribes = 70, nation_limit = 16, rivals = rivals("rust", false) },
		goal = 0.25,
		goal_line = "Draw 25% of the map before Rust does",
		why = "Rust wants the open middle of Africa for his truck roads. Win the race and his trucks can't cross.",
		race = true,
		briefing = {
			lines = {
				"Africa. Vast and wide open. Whoever moves fastest holds it.",
				"Captain Rust came in person. It is a race: first to 25% of the map.",
				"Build a City when you have the gold. More people means more troops.",
			},
		},
		scenes = { intro = M03_INTRO, outro = M03_OUTRO, fail = M03_FAIL },
		beats = {
			spawn = atlas("The race is on. Empty land first, countries later."),
			boss_taunt = rust("My convoys are already moving, Commander. Keep up.", "smug"),
			first_land = boulder("Good ground. Watch the bar up top. You against Rust."),
			tip = boulder("Gold in the bank? City. Now."),
			first_conquest = atlas("A whole country joins your map."),
			quarter = pixel("A quarter of the way. Rust has noticed."),
			half = atlas("Half way. Do not send all your troops at once."),
			close = atlas("Nearly there. Finish it."),
			behind = rust("Look at the bar, Commander. I am ahead.", "smug"),
			vex_close = pixel("Rust is close to 25%. Take his land to slow him down.", "shock"),
			vex_out = pixel("Rust has lost his capital. His convoy is turning back."),
			victory = atlas("You beat him to it. Africa's map is yours.", "happy"),
			defeat = atlas("He got there first. We'll be faster next time."),
			sting = rust("The desert was luck. The crossroads will not be.", "angry"),
		},
		par_minutes = { two = 12, three = 8 },
	},
	{
		id = "m04",
		title = "Crossroads",
		place_line = "Middle East, June 2099",
		act = "act2",
		boss = "rust",
		map = "middleeast@70",
		difficulty = 0,
		opts = { tribes = 90, nation_limit = 30, rivals = rivals("rust", false, { "rook" }) },
		goal = 0.30,
		goal_line = "Draw 30% of the map before Rust does",
		why = "Every road meets at this crossroads, and Rust's strange machine is parked here. Hold it and look inside.",
		race = true,
		briefing = {
			lines = {
				"The old crossroads of the world. Every road on every map met here once.",
				"Rust makes his last stand with Lt Rook. They guard a strange machine.",
				"Strong neighbours? Ask for an alliance. First to 30% of the map wins.",
			},
		},
		scenes = { intro = M04_INTRO, outro = M04_OUTRO, fail = M04_FAIL },
		beats = {
			spawn = atlas("Tight spot. Grow first, pick your fights later."),
			boss_taunt = rust("Rook, full speed. I am not losing this one.", "angry"),
			first_land = boulder("Good start. Watch the neighbours."),
			tip = boulder("Border with Rust? Defense Post. Holds like a wall."),
			first_conquest = atlas("One road less for Rust. Well done."),
			quarter = pixel("A quarter of the way. The machine has not moved."),
			half = atlas("Half way. Alliances at your back, borders out front."),
			close = atlas("Almost 30%. Do not stop now."),
			behind = pixel("Dot counted twice. Rust holds more land than we do.", "shock"),
			vex_close = pixel("Rust is nearly at 30%. Hit his border, now.", "shock"),
			vex_out = pixel("Rust is out. His convoy has stopped moving."),
			victory = atlas("Every road leads to your capital now.", "happy"),
			defeat = atlas("Lost this one. Crossroads are hard to hold. Again."),
			sting = rust("Vex will not forgive this. Neither will I.", "sad"),
		},
		par_minutes = { two = 12, three = 8 },
	},
	{
		id = "m05",
		title = "The Inner Sea",
		place_line = "Mediterranean, July 2099",
		act = "act2",
		boss = "tide",
		map = "mediterranean@70",
		difficulty = 0,
		opts = { tribes = 90, nation_limit = 36, rivals = rivals("tide", false, { "flint" }) },
		goal = 0.30,
		goal_line = "Draw 30% of the map before Tide does",
		why = "Tide's ships carry the Eraser's parts across this sea. Take the coasts and his ships can't dock.",
		race = true,
		briefing = {
			lines = {
				"The Inner Sea. Land all around, water in the middle. You'll need boats.",
				"Admiral Tide's fleet is here. Tap land across the water to send a boat.",
				"A Port makes gold from trade. Hold 30% of the map before Tide does.",
			},
		},
		scenes = { intro = M05_INTRO, outro = M05_OUTRO, fail = M05_FAIL },
		beats = {
			spawn = atlas("Take your coast first. Then look across the water."),
			boss_taunt = tide("You are out of your depth, Commander. I am not.", "smug"),
			first_land = boulder("Good. Now boats. Tap land across the water."),
			tip = gull("Build a Port. Trade ships bring gold, and gold builds fleets."),
			first_conquest = atlas("Another shore on your map."),
			quarter = atlas("A quarter done. A Port would pay for the rest."),
			half = pixel("Half the goal. Dot is watching the sea for his ships."),
			close = atlas("Nearly 30%. Bring it home."),
			behind = tide("My ships are faster than your borders, Commander.", "smug"),
			vex_close = pixel("Tide is close to 30%. Land on his coast and take it.", "shock"),
			vex_out = pixel("Tide has lost his capital. His fleet is pulling back."),
			victory = atlas("Both shores, one map. Beautiful work, Commander.", "happy"),
			defeat = atlas("The sea took this one. We sail again."),
			sting = tide("Keep this sea, then. Europe is next, and I will be waiting.", "angry"),
		},
		par_minutes = { two = 13, three = 9 },
	},
	{
		id = "m06",
		title = "Old Borders",
		place_line = "Europe, August 2099",
		act = "act2",
		boss = "smudge",
		map = "europe@80",
		difficulty = 1,
		opts = { tribes = 110, nation_limit = 28, rivals = rivals("smudge", false, { "tide", "flint" }) },
		goal = 0.35,
		goal_line = "Draw 35% of the map before Smudge does",
		why = "Atlas' old school keeps the last paper map of the world. Smudge wants the school for her fake-map shop.",
		race = true,
		briefing = {
			lines = {
				"Europe. Small countries packed together, and my old map school.",
				"Madame Smudge wants the school for her fake-map shop. Admiral Tide guards her.",
				"The countries fight harder here. Hold 35% of the map before Smudge does.",
			},
		},
		scenes = { intro = M06_INTRO, outro = M06_OUTRO, fail = M06_FAIL },
		beats = {
			spawn = atlas("Crowded here. Take what's free, fast."),
			boss_taunt = smudge("Lost already, Commander? I have a map for that. For a price.", "smug"),
			first_land = boulder("Good. One fight at a time."),
			tip = boulder("Cities inland. Ports on the coast. Gold from both."),
			first_conquest = atlas("One border fewer to draw."),
			quarter = atlas("A quarter of the way. Keep your alliances close."),
			half = atlas("Half way. My old school is within reach."),
			close = pixel("Almost there. All of Europe is watching."),
			behind = pixel("Smudge is ahead. Dot says she holds more land. Push.", "shock"),
			vex_close = pixel("Smudge is nearly at 35%. Everything at her border.", "shock"),
			vex_out = pixel("Smudge has lost her capital. Her shops are closing."),
			victory = atlas("Old borders, new map. The school is safe.", "happy"),
			defeat = atlas("Too many borders this time. Let's try another way."),
			sting = smudge("Keep your school. People will still get lost, and I will still be selling.", "sad"),
		},
		par_minutes = { two = 15, three = 10 },
	},
	{
		id = "m07",
		title = "Fifty Lines",
		place_line = "United States, September 2099",
		act = "act2",
		boss = "vex",
		map = "unitedstates@80",
		difficulty = 1,
		opts = { tribes = 120, nation_limit = 36, rivals = rivals("vex", false, { "smudge", "flint", EMBER }) },
		goal = 0.40,
		goal_line = "Draw 40% of the map before Vex does",
		why = "Vex is here in person, claiming every state. Take his capital and he must say where the Eraser is.",
		race = true,
		briefing = {
			lines = {
				"Fifty states, fifty sets of lines. And Commander Vex is here himself.",
				"He brought Smudge, Flint and Ember. First to 40% of the map wins.",
				"Put a Defense Post on the border you share with them. It is much harder to take.",
			},
		},
		scenes = { intro = M07_INTRO, outro = M07_OUTRO, fail = M07_FAIL },
		beats = {
			spawn = atlas("Wide open country. Move fast."),
			boss_taunt = vex("Take your time, Commander. I have waited twenty years. I can wait an hour.", "calm"),
			first_land = boulder("Good pace. Grow between fights."),
			first_conquest = atlas("A state for your map. Keep going."),
			quarter = atlas("A quarter done. Check on Vex up top."),
			half = boulder("Half way. Spend the gold. Cities grow the army."),
			close = atlas("Nearly 40%. Finish it, Commander."),
			behind = vex("Four commanders against one. The numbers are not with you, Commander.", "smug"),
			vex_close = pixel("Vex is close to 40%. Cut into his land.", "shock"),
			vex_out = pixel("Vex has lost his capital. His officers have no orders."),
			victory = atlas("Coast to coast, and every line is yours.", "happy"),
			defeat = atlas("Outnumbered this time. We'll outsmart them next."),
			sting = vex("Flint, Smudge, pack up. We go north. This is not over.", "angry"),
		},
		par_minutes = { two = 17, three = 12 },
	},
	{
		id = "m08",
		title = "The Frozen Edge",
		place_line = "North America, October 2099",
		act = "act3",
		boss = "frost",
		map = "northamerica@80",
		difficulty = 1,
		opts = { tribes = 120, nation_limit = 32, rivals = rivals("frost", false, { EMBER, MOSS, "flint" }) },
		goal = 0.40,
		goal_line = "Draw 40% of the map before Frost does",
		why = "The only road to the Eraser's antenna runs through Frost's land. Take it and the way north is open.",
		race = true,
		briefing = {
			lines = {
				"North America. The Eraser's antenna stands at the top of the ice.",
				"Baroness Frost guards the only road. Very polite. Very hard to beat.",
				"Guard your borders. Hold 40% of the map and the road north is ours.",
			},
		},
		scenes = { intro = M08_INTRO, outro = M08_OUTRO, fail = M08_FAIL },
		beats = {
			spawn = atlas("Deep breath. Grow fast, then dig in."),
			boss_taunt = frost("Take your time, Commander. The ice is in no hurry.", "calm"),
			first_land = boulder("Good. Leave the big countries alone for now."),
			first_conquest = atlas("That one was hard. Well fought."),
			quarter = atlas("A quarter of the way. Keep the pressure on."),
			half = boulder("Half way. Warships keep her boats off your coast."),
			close = atlas("Almost 40%. The road north is nearly ours."),
			behind = frost("I am ahead, Commander. The north rewards patience.", "calm"),
			vex_close = pixel("Frost is nearly at 40%. All in on her border.", "shock"),
			vex_out = pixel("Frost has lost her capital. The road is opening."),
			victory = atlas("The road north is ours, Commander.", "happy"),
			defeat = atlas("A hard one. Even I lost my first map of the north."),
			sting = frost("Well played. The north will remember you, Commander.", "calm"),
		},
		par_minutes = { two = 18, three = 12 },
	},
	{
		id = "m09",
		title = "The Giant",
		place_line = "Asia, November 2099",
		act = "act3",
		boss = "static",
		map = "asia@80",
		difficulty = 1,
		opts = { tribes = 130, nation_limit = 48, rivals = rivals("static", true, { "flint", EMBER }) },
		goal = 0.45,
		goal_line = "Draw 45% of the map before Static does",
		why = "The Eraser's control room is in the middle of Asia, run by Dr. Static. Win, and the off-code is ours.",
		race = true,
		briefing = {
			lines = {
				"Asia. The biggest land on Earth. The Eraser's control room is here.",
				"Dr. Static built the machine. He is clever, and he plays like a real commander.",
				"Use everything: friends, Cities, Ports, boats. Hold 45% of the map first.",
			},
		},
		scenes = { intro = M09_INTRO, outro = M09_OUTRO, fail = M09_FAIL },
		beats = {
			spawn = atlas("It is a long way across. Begin."),
			boss_taunt = static("I am ordered to stop you, Commander. I am sorry. I am good at this.", "sad"),
			first_land = boulder("Steady. This map is a marathon."),
			first_conquest = atlas("One more country across the giant."),
			quarter = boulder("Quarter done. Keep the gold working."),
			half = atlas("Half way across the giant."),
			close = pixel("Nearly 45%. Dot can see the control room from here."),
			behind = pixel("Static is ahead of us. He does not look pleased about it.", "shock"),
			vex_close = pixel("Static is close to 45%. Everything at his border.", "shock"),
			vex_out = pixel("Static has lost his capital. He looks relieved."),
			victory = atlas("You drew the giant. One map is left: all of it.", "happy"),
			defeat = atlas("The giant won today. Rest, then we climb again."),
			sting = static("Thank you. I could not stop him alone.", "happy"),
		},
		par_minutes = { two = 19, three = 13 },
	},
	{
		id = "m10",
		title = "The Last Map",
		place_line = "The World, December 2099",
		act = "act3",
		boss = "vex",
		map = "world@80",
		difficulty = 1,
		opts = { tribes = 160, nation_limit = 30, rivals = rivals("vex", true, { "rust", "tide", "frost" }) },
		goal = 0.50,
		goal_line = "Draw 50% of the world before Vex does",
		why = "If Vex holds half the world first, the Eraser fires and wipes even the paper maps. Hold it first.",
		race = true,
		briefing = {
			lines = {
				"This is it, Commander. The World map. The last blank page.",
				"Vex brought every captain. If he holds 50% first, the Eraser fires.",
				"You started with one capital in Oceania. Go finish the map of the world.",
			},
		},
		scenes = { intro = M10_INTRO, outro = M10_OUTRO, fail = M10_FAIL },
		beats = {
			spawn = atlas("One capital. One world. Begin."),
			boss_taunt = vex("Hello again, Commander. Shall we finish what we started?", "calm"),
			first_land = boulder("Just like the first day. Build. Then push."),
			first_conquest = atlas("One down. A world to go."),
			quarter = pixel("A quarter of the way. The whole Council is listening."),
			half = atlas("Half way. The whole world is watching."),
			close = atlas("Almost there. Finish the map, Commander."),
			behind = vex("Look at the bar, Commander. The world is turning my way.", "smug"),
			vex_close = pixel("Vex is close to 50%. The Eraser is warming up. Stop him.", "shock"),
			vex_out = pixel("Vex has lost his capital. The Iron Compass has no orders.", "happy"),
			victory = atlas("You did it. The world has a map again, and a leader.", "happy"),
			defeat = atlas("Not the end, Commander. The page is still blank. Again."),
			sting = vex("It is a good map, Commander. I wish I had drawn it.", "sad"),
		},
		par_minutes = { two = 26, three = 18 },
	},
}

local BY_ID: { [string]: any } = {}
for i, level in LEVELS do
	level.number = i
	level.map_id = string.match(level.map, "^(.-)@%d+$") or level.map
	level.events = assert(EVENTS[level.id], "Campaign: no events for " .. level.id)
	BY_ID[level.id] = level
end

local ACT_OF: { [string]: Act } = {}
for _, act in ACTS do
	for _, level_id in act.levels do
		ACT_OF[level_id] = act
	end
end

--- The cast ids that speak in `s`, added to `into` (the player is not a character).
local function speakers(s: Scene, into: { [string]: boolean })
	for _, step in s.steps do
		local who = (step :: any).who
		if type(who) == "string" and CAST[who] ~= nil then
			into[who] = true
		end
	end
end

--- Who speaks in the prologue, and in each mission's three scenes.
local PROLOGUE_CAST: { [string]: boolean } = {}
speakers(PROLOGUE, PROLOGUE_CAST)
local LEVEL_CAST: { [string]: { [string]: boolean } } = {}
for _, level in LEVELS do
	local seen: { [string]: boolean } = {}
	speakers(level.scenes.intro, seen)
	speakers(level.scenes.outro, seen)
	speakers(level.scenes.fail, seen)
	LEVEL_CAST[level.id] = seen
end

Campaign.LEVELS = LEVELS :: { Level }
Campaign.MAX_STARS = 3 * #LEVELS

--- First clear of mission n pays FIRST_BASE + FIRST_STEP x n Stars; each star after the first, STAR.
--- (An average match pays about 1,000: the first mission's clear is half a match, the last one's two,
--- all thirty stars together about fifteen matches' worth, once.)
Campaign.FIRST_BASE = 300
Campaign.FIRST_STEP = 150
Campaign.STAR = 200
--- No claim of a longer match than this is read (minutes).
Campaign.MAX_MINUTES = 24 * 60

--- The mission `id` (nil: unknown).
function Campaign.get(id: any): Level?
	if type(id) ~= "string" then
		return nil
	end
	return BY_ID[id]
end

--- Its place in LEVELS, 1.. (0: unknown).
function Campaign.index(id: any): number
	local level = Campaign.get(id)
	return if level ~= nil then level.number else 0
end

--- The mission after `id` (nil: the last one, or unknown).
function Campaign.next(id: any): string?
	local i = Campaign.index(id)
	local level = if i > 0 then LEVELS[i + 1] else nil
	return if level ~= nil then level.id else nil
end

--- The scene `id` ("prologue", "epilogue", "ending_good", "m03.intro", "m03.outro", "m03.fail"; nil:
--- unknown).
function Campaign.scene(id: any): Scene?
	if type(id) ~= "string" then
		return nil
	end
	return SCENES[id]
end

--- The ending `id` ("good" / "bad"; nil: unknown).
function Campaign.ending(id: any): Ending?
	if type(id) ~= "string" then
		return nil
	end
	return ENDINGS[id]
end

--- The character `id` (nil: unknown, and for Campaign.PLAYER: the player is not in the cast).
function Campaign.cast(id: any): Character?
	if type(id) ~= "string" then
		return nil
	end
	return CAST[id]
end

--- The act the mission `level_id` belongs to (nil: unknown).
function Campaign.act_of(level_id: any): Act?
	if type(level_id) ~= "string" then
		return nil
	end
	return ACT_OF[level_id]
end

local function stars_of(progress: any, id: string): number
	local s = if type(progress) == "table" then progress[id] else nil
	if type(s) ~= "number" or s ~= s then
		return 0
	end
	return math.clamp(math.floor(s), 0, 3)
end

--- May a player with `progress` ({ [level_id] = stars }) play mission `id`? The first always; the
--- others once the mission before has a star.
function Campaign.unlocked(progress: any, id: any): boolean
	local i = Campaign.index(id)
	if i <= 0 then
		return false
	end
	if i == 1 then
		return true
	end
	return stars_of(progress, LEVELS[i - 1].id) >= 1
end

--- The characters a player with `progress` has met, { [cast id] = true }: everyone who speaks in the
--- prologue, and everyone who speaks in a scene (intro, outro, fail) of a mission that is unlocked.
--- A new table every call.
function Campaign.met(progress: any): { [string]: boolean }
	local out: { [string]: boolean } = {}
	for id in PROLOGUE_CAST do
		out[id] = true
	end
	for _, level in LEVELS do
		if Campaign.unlocked(progress, level.id) then
			for id in LEVEL_CAST[level.id] do
				out[id] = true
			end
		end
	end
	return out
end

--- The stars of a result: 0 not won; 1 won; 2 / 3 won within the mission's times.
--- `result` = { won = boolean, minutes = number } (match minutes).
function Campaign.stars(level: any, result: any): number
	if type(level) ~= "table" or type(result) ~= "table" or result.won ~= true then
		return 0
	end
	local par = level.par_minutes
	local m = result.minutes
	if type(par) ~= "table" or type(m) ~= "number" or m ~= m or m < 0 then
		return 1
	end
	if m <= par.three then
		return 3
	elseif m <= par.two then
		return 2
	end
	return 1
end

--- A client's claim, made safe: { level = id, won, stars, minutes } with the stars never above what
--- `won` and `minutes` allow, or nil when it is not a claim (unknown mission, wrong types).
function Campaign.sanitize(c: any): { level: string, won: boolean, stars: number, minutes: number }?
	if type(c) ~= "table" then
		return nil
	end
	local level = Campaign.get(c.level)
	if level == nil then
		return nil
	end
	local won, stars, minutes = c.won, c.stars, c.minutes
	if type(won) ~= "boolean" or type(stars) ~= "number" or type(minutes) ~= "number" then
		return nil
	end
	-- (NaN and the infinities are not numbers of anything)
	if stars ~= stars or minutes ~= minutes or math.abs(stars) == math.huge or math.abs(minutes) == math.huge then
		return nil
	end
	if minutes < 0 or minutes > Campaign.MAX_MINUTES then
		return nil
	end
	local most = Campaign.stars(level, { won = won, minutes = minutes })
	return {
		level = level.id,
		won = won,
		stars = math.clamp(math.floor(stars), 0, most),
		minutes = minutes,
	}
end

--- The Stars a mission pays when its record goes from `old_stars` to `new_stars` (0 when it did not
--- get better): the first clear FIRST_BASE + FIRST_STEP x the mission's number, each star after the
--- first STAR.
function Campaign.reward(id: any, old_stars: any, new_stars: any): number
	local i = Campaign.index(id)
	if i <= 0 or type(old_stars) ~= "number" or type(new_stars) ~= "number" then
		return 0
	end
	if old_stars ~= old_stars or new_stars ~= new_stars then
		return 0
	end
	local old = math.clamp(math.floor(old_stars), 0, 3)
	local new = math.clamp(math.floor(new_stars), 0, 3)
	if new <= old then
		return 0
	end
	local pay = 0
	if old < 1 then
		pay += Campaign.FIRST_BASE + Campaign.FIRST_STEP * i
		old = 1
	end
	pay += (new - old) * Campaign.STAR
	return pay
end

--- All the stars of `progress` (unknown missions are not counted).
function Campaign.total_stars(progress: any): number
	local n = 0
	for _, level in LEVELS do
		n += stars_of(progress, level.id)
	end
	return n
end

return Campaign
