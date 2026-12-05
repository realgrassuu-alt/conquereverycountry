--!strict
-- This fork: what the story's cast LOOKS like (Data/Campaign says who they are). Every character is a
-- classic R6 avatar dressed from the avatar marketplace: classic Shirt + Pants and rigid accessories
-- (hats, hair, glasses...) by any creator, chosen 2026-12-04 for the owner's "give the characters
-- proper clothes" (the first cast wore only items made by the Roblox account: dated 2008-2015 classics).
-- Nothing here is an upload of ours. Rules for a new id: looked at up close first; no real army or
-- police insignia, no national flag, no brand logo, no text / URL / group ad on the clothes, nothing
-- edgy or scary (kid-safe). A third-party item can be taken off sale or deleted: a look whose item fails
-- to load is still built (Roblox skips the missing item), and a model that fails to build shows its
-- plate. Every id of Data/Campaign.CAST has a look here and every look a character there
-- (tests/campaign.luau).
-- The allies wear warm, light colours; the Iron Compass a shared dark base (black / navy / steel) with
-- one accent colour each (its Campaign colour), so a kid tells the two sides apart at a glance.
-- An accessory loads by id whatever slot names it (Roblox seats it by its own attachment), so a few sit
-- in another slot than their catalogue type (Pixel's headset and Rust's goggles under `hat`): keep an id
-- where it was seen to load.
--
-- server/CastRigs builds one model a character from these on a server's start and keeps them in
-- ReplicatedStorage[FOLDER]; client/UI/CastPortrait shows a bust of one in a ViewportFrame.
--
--   skin     { r, g, b }                 the six body colours
--   hat, hair, face_acc, back           catalogue accessory ids, comma separated ("" = none)
--   neck?, shoulder?, front?, waist?    more accessory slots (same format, may be missing)
--   shirt, pants, face                  classic clothing and the face the avatar is built with
--   moods    { [mood] = texture id }    the face DECAL's image for each of Campaign.MOODS: these
--                                       are the classic faces' own images (a face asset's texture
--                                       id is not its asset id), swapped on the head while they
--                                       talk. "calm" is the image of `face`.
local CastLooks = {}

--- ReplicatedStorage's folder of built characters (a Model each, named by the cast id).
CastLooks.FOLDER = "StoryCast"

export type Look = {
	skin: { number },
	hat: string,
	hair: string,
	face_acc: string,
	back: string,
	neck: string?,
	shoulder: string?,
	front: string?,
	waist: string?,
	shirt: number,
	pants: number,
	face: number,
	moods: { [string]: number },
}

CastLooks.LOOKS = {
	-- ===== Allies: warm, light colours =====
	-- Major Atlas: the old map officer. Khaki field tunic with a leather cross belt (no badges), olive
	-- peaked cap with a gold cord, a big white beard.
	atlas = {
		skin = { 234, 184, 146 },
		hat = "15300464479",
		hair = "",
		face_acc = "90134859186215",
		back = "",
		shirt = 11157984733,
		pants = 12736260168,
		face = 7074764,
		moods = { calm = 7074749, happy = 7074712, angry = 7131857, shock = 7317691, smug = 7074780, sad = 7699115 },
	},
	-- Councillor Plume: the head of the World Council. Lilac three-piece suit, a lilac feathered hat,
	-- blonde hair in a low bun, a pearl necklace.
	plume = {
		skin = { 160, 108, 78 },
		hat = "105929729523086",
		hair = "6084948304",
		face_acc = "",
		back = "",
		neck = "124071861312257",
		shirt = 11703852139,
		pants = 116041933588281,
		face = 15637848,
		moods = { calm = 15637705, happy = 7074712, angry = 7131857, shock = 7317691, smug = 21635489, sad = 7075459 },
	},
	-- Pixel: thirteen, the signals kid. Cyan zip hoodie, royal-blue side ponytail, white headset with a
	-- mic, ripped jeans.
	pixel = {
		skin = { 255, 204, 153 },
		hat = "10154340203",
		hair = "13845066626",
		face_acc = "",
		back = "",
		shirt = 463392802,
		pants = 6540913552,
		face = 25321961,
		-- (happy is ":D": "Hilarious" read as a moustache on her)
		moods = { calm = 25321744, happy = 16132434, angry = 7131857, shock = 15013091, smug = 22920500, sad = 8560912 },
	},
	-- Sgt. Boulder: the builder. Olive work shirt under a hi-vis vest, orange hard hat, a full black
	-- beard, olive cargo pants.
	boulder = {
		skin = { 124, 92, 70 },
		hat = "17189954947",
		hair = "",
		face_acc = "119779693942379",
		back = "",
		shirt = 16288437463,
		pants = 4876988425,
		face = 18151826,
		moods = { calm = 18151722, happy = 25321744, angry = 7076053, shock = 14812835, smug = 7074780, sad = 7699115 },
	},
	-- Skipper Gull: the harbour master. Yellow fisherman's raincoat, a white captain's hat (anchor
	-- badge), red braids, and Biscuit the seagull on her shoulder.
	gull = {
		skin = { 226, 172, 128 },
		hat = "15295647016",
		hair = "112463102767910",
		face_acc = "",
		back = "",
		shoulder = "127074074395188",
		shirt = 3155832685,
		pants = 4611130384,
		face = 25321961,
		moods = { calm = 25321744, happy = 27861351, angry = 7076053, shock = 14812835, smug = 22920500, sad = 7699115 },
	},
	-- Granny Vex: Vex's granny. Dusty-rose knit cardigan, a grey messy bun, round gold glasses, pearls,
	-- a long skirt; Vex's skin.
	granny = {
		skin = { 245, 212, 186 },
		hat = "",
		hair = "93650855450887",
		face_acc = "16191352909",
		back = "",
		neck = "135089676872143",
		shirt = 79046618188405,
		pants = 10404289382,
		face = 7074764,
		moods = { calm = 7074749, happy = 23931977, angry = 26343132, shock = 7074932, smug = 7074780, sad = 7699115 },
	},
	-- ===== The Iron Compass: black / navy / steel, one accent each =====
	-- Commander Vex: the leader (red). Black greatcoat with red piping and cuffs, black peaked cap, a
	-- black-and-red fur cape.
	vex = {
		skin = { 245, 212, 186 },
		hat = "127664007117901",
		hair = "",
		face_acc = "",
		back = "136851724631075",
		shirt = 138176543407496,
		pants = 4128128295,
		face = 21635565,
		moods = { calm = 21635489, happy = 20722053, angry = 26343132, shock = 15013091, smug = 7317591, sad = 66329524 },
	},
	-- Captain Rust: the road raider (rust orange). Rust-and-black utility jacket over a hoodie, a dark
	-- bandana with driving goggles on top.
	rust = {
		skin = { 204, 142, 105 },
		hat = "96873293174093,124589796846735",
		hair = "",
		face_acc = "",
		back = "",
		shirt = 14864527319,
		pants = 4128128295,
		face = 20722130,
		moods = { calm = 20722053, happy = 27861351, angry = 209714802, shock = 15013091, smug = 7317591, sad = 141728515 },
	},
	-- Lt Rook: the lost scout (khaki). Pocketed khaki scout vest over black, a dark campaign hat,
	-- binoculars round his neck.
	rook = {
		skin = { 141, 85, 36 },
		hat = "13625389628",
		hair = "",
		face_acc = "",
		back = "",
		neck = "97931614413499",
		shirt = 124173882480702,
		pants = 4128128295,
		face = 23219981,
		moods = { calm = 23219775, happy = 16132434, angry = 209714802, shock = 15013091, smug = 22920500, sad = 141728515 },
	},
	-- Admiral Tide: the seas (blue). Navy tailcoat with gold braid and epaulettes, a blue-and-gold
	-- feathered bicorne, a curled moustache.
	tide = {
		skin = { 234, 184, 146 },
		hat = "14629399090",
		hair = "",
		face_acc = "71069794255684",
		back = "",
		shirt = 99000871830873,
		pants = 4128128295,
		face = 7076076,
		moods = { calm = 7076053, happy = 7074780, angry = 7131857, shock = 14812835, smug = 21635489, sad = 66329524 },
	},
	-- Lt Flint: Tide's seasick first mate (steel blue). Navy-and-white striped sailor shirt, a striped
	-- sailor cap, messy ginger hair.
	flint = {
		skin = { 241, 196, 160 },
		hat = "116345044522556",
		hair = "75312822868361",
		face_acc = "",
		back = "",
		shirt = 104585681565130,
		pants = 4611130384,
		face = 18151826,
		moods = { calm = 18151722, happy = 15365479, angry = 7131857, shock = 15013091, smug = 7317591, sad = 8560912 },
	},
	-- Madame Smudge: the fake-map seller (purple). Black painter's shirt splashed with paint and a
	-- lilac bow tie, a paint-splat beret, long black hair.
	smudge = {
		skin = { 196, 140, 100 },
		hat = "100594150272079",
		hair = "10154310530",
		face_acc = "",
		back = "",
		shirt = 5705796978,
		pants = 4128128295,
		face = 20722130,
		moods = { calm = 20722053, happy = 7074712, angry = 26343132, shock = 7317591, smug = 7317591, sad = 66329524 },
	},
	-- Baroness Frost: the north (ice blue). Royal-blue and silver gown with a white fur collar, a silver
	-- tiara, long white hair; frosty skin. Never impressed.
	frost = {
		skin = { 223, 238, 245 },
		hat = "15170410900",
		hair = "17844696676",
		face_acc = "",
		back = "",
		shirt = 90041729442541,
		pants = 4128128295,
		face = 15637848,
		moods = { calm = 15637705, happy = 15365479, angry = 7076053, shock = 7074932, smug = 21635489, sad = 7075459 },
	},
	-- Dr. Static: the inventor (violet). White lab coat over a grey shirt and purple tie, pens in the
	-- pocket, wild white hair with brass goggles.
	static = {
		skin = { 255, 220, 190 },
		hat = "",
		hair = "98283829201435",
		face_acc = "",
		back = "",
		shirt = 171322222,
		pants = 4128128295,
		face = 23219981,
		moods = { calm = 23219775, happy = 23931977, angry = 15471076, shock = 14812835, smug = 7074780, sad = 8560912 },
	},
} :: { [string]: Look }

--- The build order (the first ones are the first a new player meets: the prologue's, then mission 1's,
--- and so on).
CastLooks.ORDER = {
	"atlas",
	"plume",
	"vex",
	"pixel",
	"rust",
	"boulder",
	"rook",
	"tide",
	"flint",
	"gull",
	"smudge",
	"granny",
	"frost",
	"static",
}

--- Character `id`'s face image for `mood` ("rbxassetid://..."), or nil when the character has no
--- look. A mood the character has no face for is its calm one.
function CastLooks.face(id: string, mood: string?): string?
	local look = CastLooks.LOOKS[id]
	if look == nil then
		return nil
	end
	local tex = look.moods[mood or "calm"] or look.moods.calm
	if tex == nil then
		return nil
	end
	return "rbxassetid://" .. tostring(tex)
end

return CastLooks
