#!/usr/bin/env python3
"""Builds src/shared/Data/Passport.luau: the Country Passport (this fork), the album of every country a
player has conquered ("23 / 144 countries", Stars for milestones). Run it again after tools/maps/make_maps.py
changed a map's nations. Only the standard library is needed.

A country is in the album when a nation of some map flies its flag (the `flag` of a row in a map's
`nations` list: Data/Maps/World.luau and server/MapData/*.luau, the maps of Data/MapList.luau). France is
there because Europe has a nation "France"; Kazakhstan because Asia has its provinces, each under its
flag. So conquering Texas, Alaska or the United States itself all stamp the United States.

Each country gets the name the maps use and its continent from COUNTRIES below (a country the table does
not know stops the build: add it there, or to NOT_COUNTRIES). Every country must have a flag in
Assets/Flags.luau (the album draws it from those atlases): one without stops the build too.

Milestones and their Stars are sized against Data/Stars.luau, where an average match pays about 1,000:
the first stamp, every 10 countries, each continent finished (more for a continent with more countries),
and every country. Their keys never change once players have been paid for them (server/Progress stores
"passport:<key>" so nothing pays twice).

Usage (from the repo root): python tools/data/make_passport.py [--check]
    --check  build nothing: fail when src/shared/Data/Passport.luau is not what this tool would write
"""
import argparse
import os
import re
import sys
import unicodedata

REPO = os.path.dirname(os.path.dirname(os.path.dirname(os.path.abspath(__file__))))
OUT = os.path.join(REPO, "src", "shared", "Data", "Passport.luau")

# The album's pages, in order.
CONTINENTS = [
    ("africa", "Africa"),
    ("asia", "Asia"),
    ("europe", "Europe"),
    ("north_america", "North America"),
    ("south_america", "South America"),
    ("oceania", "Oceania"),
]

# ISO 3166-1 alpha-2 code -> (the name players read, continent id). Names are the maps' own (make_maps.py
# NAMES: "Türkiye", "DR Congo", "Czechia", "Ivory Coast"); continents are Natural Earth's (Russia in Europe,
# Türkiye and the Caucasus in Asia, Greenland in North America), the map tool's source too.
# Left out on purpose, as the map tool leaves them off the maps (its EXCLUDED_NATIONS: a name Roblox's text
# filter may flag, the sides of a live dispute): ne, eh, il, ps, xk. A map that starts using one of them
# stops this build until somebody decides.
COUNTRIES = {
    # Africa
    "dz": ("Algeria", "africa"), "ao": ("Angola", "africa"), "bj": ("Benin", "africa"),
    "bw": ("Botswana", "africa"), "bf": ("Burkina Faso", "africa"), "bi": ("Burundi", "africa"),
    "cv": ("Cabo Verde", "africa"), "cm": ("Cameroon", "africa"),
    "cf": ("Central African Republic", "africa"), "td": ("Chad", "africa"), "km": ("Comoros", "africa"),
    "cg": ("Congo", "africa"), "cd": ("DR Congo", "africa"), "ci": ("Ivory Coast", "africa"),
    "dj": ("Djibouti", "africa"), "eg": ("Egypt", "africa"), "gq": ("Equatorial Guinea", "africa"),
    "er": ("Eritrea", "africa"), "sz": ("Eswatini", "africa"), "et": ("Ethiopia", "africa"),
    "ga": ("Gabon", "africa"), "gm": ("Gambia", "africa"), "gh": ("Ghana", "africa"),
    "gn": ("Guinea", "africa"), "gw": ("Guinea-Bissau", "africa"), "ke": ("Kenya", "africa"),
    "ls": ("Lesotho", "africa"), "lr": ("Liberia", "africa"), "ly": ("Libya", "africa"),
    "mg": ("Madagascar", "africa"), "mw": ("Malawi", "africa"), "ml": ("Mali", "africa"),
    "mr": ("Mauritania", "africa"), "mu": ("Mauritius", "africa"), "ma": ("Morocco", "africa"),
    "mz": ("Mozambique", "africa"), "na": ("Namibia", "africa"), "ng": ("Nigeria", "africa"),
    "rw": ("Rwanda", "africa"), "st": ("Sao Tome and Principe", "africa"), "sn": ("Senegal", "africa"),
    "sc": ("Seychelles", "africa"), "sl": ("Sierra Leone", "africa"), "so": ("Somalia", "africa"),
    "za": ("South Africa", "africa"), "ss": ("South Sudan", "africa"), "sd": ("Sudan", "africa"),
    "tz": ("Tanzania", "africa"), "tg": ("Togo", "africa"), "tn": ("Tunisia", "africa"),
    "ug": ("Uganda", "africa"), "zm": ("Zambia", "africa"), "zw": ("Zimbabwe", "africa"),
    # Asia
    "af": ("Afghanistan", "asia"), "am": ("Armenia", "asia"), "az": ("Azerbaijan", "asia"),
    "bh": ("Bahrain", "asia"), "bd": ("Bangladesh", "asia"), "bt": ("Bhutan", "asia"),
    "bn": ("Brunei", "asia"), "kh": ("Cambodia", "asia"), "cn": ("China", "asia"),
    "cy": ("Cyprus", "asia"), "ge": ("Georgia", "asia"), "in": ("India", "asia"),
    "id": ("Indonesia", "asia"), "ir": ("Iran", "asia"), "iq": ("Iraq", "asia"),
    "jp": ("Japan", "asia"), "jo": ("Jordan", "asia"), "kz": ("Kazakhstan", "asia"),
    "kw": ("Kuwait", "asia"), "kg": ("Kyrgyzstan", "asia"), "la": ("Laos", "asia"),
    "lb": ("Lebanon", "asia"), "my": ("Malaysia", "asia"), "mv": ("Maldives", "asia"),
    "mn": ("Mongolia", "asia"), "mm": ("Myanmar", "asia"), "np": ("Nepal", "asia"),
    "kp": ("North Korea", "asia"), "om": ("Oman", "asia"), "pk": ("Pakistan", "asia"),
    "ph": ("Philippines", "asia"), "qa": ("Qatar", "asia"), "sa": ("Saudi Arabia", "asia"),
    "sg": ("Singapore", "asia"), "kr": ("South Korea", "asia"), "lk": ("Sri Lanka", "asia"),
    "sy": ("Syria", "asia"), "tw": ("Taiwan", "asia"), "tj": ("Tajikistan", "asia"),
    "th": ("Thailand", "asia"), "tl": ("Timor-Leste", "asia"), "tr": ("Türkiye", "asia"),
    "tm": ("Turkmenistan", "asia"), "ae": ("United Arab Emirates", "asia"), "uz": ("Uzbekistan", "asia"),
    "vn": ("Vietnam", "asia"), "ye": ("Yemen", "asia"),
    # Europe
    "al": ("Albania", "europe"), "ad": ("Andorra", "europe"), "at": ("Austria", "europe"),
    "by": ("Belarus", "europe"), "be": ("Belgium", "europe"),
    "ba": ("Bosnia and Herzegovina", "europe"), "bg": ("Bulgaria", "europe"), "hr": ("Croatia", "europe"),
    "cz": ("Czechia", "europe"), "dk": ("Denmark", "europe"), "ee": ("Estonia", "europe"),
    "fi": ("Finland", "europe"), "fr": ("France", "europe"), "de": ("Germany", "europe"),
    "gr": ("Greece", "europe"), "hu": ("Hungary", "europe"), "is": ("Iceland", "europe"),
    "ie": ("Ireland", "europe"), "it": ("Italy", "europe"), "lv": ("Latvia", "europe"),
    "li": ("Liechtenstein", "europe"), "lt": ("Lithuania", "europe"), "lu": ("Luxembourg", "europe"),
    "mt": ("Malta", "europe"), "md": ("Moldova", "europe"), "mc": ("Monaco", "europe"),
    "me": ("Montenegro", "europe"), "nl": ("Netherlands", "europe"), "mk": ("North Macedonia", "europe"),
    "no": ("Norway", "europe"), "pl": ("Poland", "europe"), "pt": ("Portugal", "europe"),
    "ro": ("Romania", "europe"), "ru": ("Russia", "europe"), "sm": ("San Marino", "europe"),
    "rs": ("Serbia", "europe"), "sk": ("Slovakia", "europe"), "si": ("Slovenia", "europe"),
    "es": ("Spain", "europe"), "se": ("Sweden", "europe"), "ch": ("Switzerland", "europe"),
    "ua": ("Ukraine", "europe"), "gb": ("United Kingdom", "europe"),
    # North America
    "ag": ("Antigua and Barbuda", "north_america"), "bs": ("Bahamas", "north_america"),
    "bb": ("Barbados", "north_america"), "bz": ("Belize", "north_america"),
    "ca": ("Canada", "north_america"), "cr": ("Costa Rica", "north_america"),
    "cu": ("Cuba", "north_america"), "dm": ("Dominica", "north_america"),
    "do": ("Dominican Republic", "north_america"), "sv": ("El Salvador", "north_america"),
    "gl": ("Greenland", "north_america"), "gd": ("Grenada", "north_america"),
    "gt": ("Guatemala", "north_america"), "ht": ("Haiti", "north_america"),
    "hn": ("Honduras", "north_america"), "jm": ("Jamaica", "north_america"),
    "mx": ("Mexico", "north_america"), "ni": ("Nicaragua", "north_america"),
    "pa": ("Panama", "north_america"), "kn": ("Saint Kitts and Nevis", "north_america"),
    "lc": ("Saint Lucia", "north_america"), "vc": ("Saint Vincent", "north_america"),
    "tt": ("Trinidad and Tobago", "north_america"), "us": ("United States", "north_america"),
    # South America
    "ar": ("Argentina", "south_america"), "bo": ("Bolivia", "south_america"),
    "br": ("Brazil", "south_america"), "cl": ("Chile", "south_america"),
    "co": ("Colombia", "south_america"), "ec": ("Ecuador", "south_america"),
    "gy": ("Guyana", "south_america"), "py": ("Paraguay", "south_america"),
    "pe": ("Peru", "south_america"), "sr": ("Suriname", "south_america"),
    "uy": ("Uruguay", "south_america"), "ve": ("Venezuela", "south_america"),
    # Oceania
    "au": ("Australia", "oceania"), "fj": ("Fiji", "oceania"), "ki": ("Kiribati", "oceania"),
    "mh": ("Marshall Islands", "oceania"), "fm": ("Micronesia", "oceania"), "nr": ("Nauru", "oceania"),
    "nz": ("New Zealand", "oceania"), "pw": ("Palau", "oceania"), "pg": ("Papua New Guinea", "oceania"),
    "ws": ("Samoa", "oceania"), "sb": ("Solomon Islands", "oceania"), "to": ("Tonga", "oceania"),
    "tv": ("Tuvalu", "oceania"), "vu": ("Vanuatu", "oceania"),
}
# A map flag that is not a country's code -> the country whose stamp its nations give.
ALIAS = {
    "california": "us",  # the World, North America and United States maps fly the state's own flag
}
# Map flags whose nations give no stamp, and why (the build's report names them).
NOT_COUNTRIES = {
    "aq": "Antarctica is a continent with no country",
    "": "the test maps' nations have no flag",
}

# The Stars a milestone pays (Data/Stars.luau: an average match pays about 1,000).
STARS_FIRST = 100
TEN = 10
STARS_PER_TEN = 500
# a finished continent: this much a country, to the nearest STARS_CONTINENT_STEP, never under the floor
STARS_CONTINENT_EACH = 60
STARS_CONTINENT_STEP = 250
STARS_CONTINENT_FLOOR = 500
STARS_ALL = 10000

ROW = re.compile(r'\{ name = "((?:[^"\\]|\\.)*)", flag = "([^"]*)", x = -?\d+, y = -?\d+ \}')
MAP_ROW = re.compile(r'\{ id = "([^"]+)", name = "([^"]+)", module = "([^"]+)",([^\n]*)\}')
FLAG_ROW = re.compile(r'\{ code = "([^"]+)", name = "((?:[^"\\]|\\.)*)", atlas = \d+')


def read(path):
    with open(os.path.join(REPO, path), encoding="utf-8") as f:
        return f.read()


def maps():
    """[(id, name, path)] of Data/MapList.luau, in its order."""
    out = []
    for mid, name, module, rest in MAP_ROW.findall(read("src/shared/Data/MapList.luau")):
        folder = "src/shared/Data/Maps" if "replicated = true" in rest else "src/server/MapData"
        out.append((mid, name, "%s/%s.luau" % (folder, module)))
    if not out:
        sys.exit("make_passport: no maps found in src/shared/Data/MapList.luau")
    return out


def nations(path):
    """[(name, flag)] of a map module's `nations` list."""
    src = read(path)
    a = src.index("\tnations = {")
    block = src[a:src.index("\n\t},", a)]
    rows = ROW.findall(block)
    if len(rows) != block.count("\n\t\t{"):
        sys.exit("make_passport: %s: a nation row this tool cannot read" % path)
    return rows


def fold(name):
    """A name's sort key: its letters without accents ("Türkiye" sorts as "turkiye")."""
    return "".join(c for c in unicodedata.normalize("NFKD", name) if not unicodedata.combining(c)).lower()


def lua_str(s):
    return '"' + s.replace("\\", "\\\\").replace('"', '\\"') + '"'


def collect():
    """The album: ({code: {name, continent, maps: [id], names: set}}, report lines, errors)."""
    flags = {code for code, _ in FLAG_ROW.findall(read("src/shared/Assets/Flags.luau"))}
    album, report, errors, skipped = {}, [], [], {}
    for mid, mname, path in maps():
        rows = nations(path)
        report.append("%-14s %3d nations" % (mname, len(rows)))
        for name, flag in rows:
            code = ALIAS.get(flag, flag)
            if flag in NOT_COUNTRIES:
                skipped.setdefault(flag, []).append("%s (%s)" % (name, mname))
                continue
            if code not in COUNTRIES:
                errors.append("%s: nation %s flies \"%s\", which is no country of COUNTRIES (add it there, to "
                              "ALIAS or to NOT_COUNTRIES)" % (mname, name, flag))
                continue
            c = album.setdefault(code, {"name": COUNTRIES[code][0], "continent": COUNTRIES[code][1],
                                        "maps": [], "names": set()})
            if mid not in c["maps"]:
                c["maps"].append(mid)
            c["names"].add(name)
    for code in sorted(album):
        if code not in flags:
            errors.append("%s (%s) has no flag in src/shared/Assets/Flags.luau" % (album[code]["name"], code))
    for flag, target in ALIAS.items():
        if flag not in flags:
            report.append("note: the map flag \"%s\" is not in Assets/Flags.luau (it stamps %s all the same)"
                          % (flag, target.upper()))
    for flag, where in sorted(skipped.items()):
        report.append("no stamp for \"%s\" (%s): %s" % (flag, NOT_COUNTRIES[flag], ", ".join(where)))
    only_provinces = sorted(c["name"] for c in album.values() if c["name"] not in c["names"])
    if only_provinces:
        report.append("on the maps as provinces only (no nation of that name): " + ", ".join(only_provinces))
    return album, report, errors


def milestones(album, by_continent):
    """[(key, label, stars, kind, need, continent or None)] in the order the album shows them."""
    total = len(album)
    out = [("first", "First country", STARS_FIRST, "first", 1, None)]
    for n in range(TEN, total + 1, TEN):
        out.append(("count_%d" % n, "%d countries" % n, STARS_PER_TEN, "count", n, None))
    for cid, cname in CONTINENTS:
        n = len(by_continent.get(cid, []))
        if n == 0:
            continue
        stars = max(STARS_CONTINENT_FLOOR,
                    int(STARS_CONTINENT_EACH * n / STARS_CONTINENT_STEP + 0.5) * STARS_CONTINENT_STEP)
        out.append(("continent_" + cid, cname + " complete", stars, "continent", n, cid))
    out.append(("all", "Every country", STARS_ALL, "all", total, None))
    return out


HEADER = """--!strict
-- GENERATED by tools/data/make_passport.py from the maps' nation lists (Data/MapList, Data/Maps/World,
-- server/MapData/*) and Assets/Flags. Do not edit: change the tool and run it again.
--
-- The Country Passport (this fork): every country a player has conquered, in any match on any map, is
-- stamped in an album they keep (server/Progress stores it, UI/Passport shows it). A country is in the
-- album when a nation of some map flies its flag: France itself on Europe, or the provinces of a big
-- country on its continent's map (Texas, Alaska and the United States all stamp the United States).
--
--   Passport.COUNTRIES    { { code = "FR", name = "France", continent = "europe", maps = { "europe", ... } } }
--                         by continent, then by name; `maps`: the maps (Data/MapList ids) it is conquered on
--   Passport.TOTAL        how many
--   Passport.CONTINENTS   { { id, name, codes = { CODE } } } in the album's order
--   Passport.MILESTONES   { { key, label, stars, kind, need, continent? } } in the order they are shown:
--                         "first", "count_<n>" (every 10 countries), "continent_<id>", "all"
--   Passport.get(code), Passport.valid(code)   an upper-case ISO code ("FR")
--   Passport.code_of_flag(flag)                a map nation's flag ("fr", "california") -> its code, or nil
--   Passport.nation_codes(nations)             a map's nations ({ { name, flag } }) -> { [name] = CODE }
--   Passport.count(set)                        set = { [CODE] = true }: how many of the album's it holds
--   Passport.continent_progress(set, id)       -> have, total
--   Passport.reached(set)                      -> { [milestone key] = true }
--   Passport.milestone_progress(set, m)        -> have, need (m: a row of MILESTONES)
--   Passport.next_milestone(set)               -> the first row of MILESTONES not reached, or nil
--   Passport.rewards(before, after)            -> { { key, label, stars } }: what `after` reaches that
--                                                 `before` did not (the server pays each key once)
-- Nothing here needs Roblox: it loads in Lune (tests/passport.luau) and on both sides of the game.
local Passport = {}

export type Country = { code: string, name: string, continent: string, maps: { string } }
export type Continent = { id: string, name: string, codes: { string } }
export type Milestone = { key: string, label: string, stars: number, kind: string, need: number, continent: string? }
export type Reward = { key: string, label: string, stars: number }
"""

LOGIC = """
Passport.TOTAL = #Passport.COUNTRIES

local by_code: { [string]: Country } = {}
for _, c in Passport.COUNTRIES do
	by_code[c.code] = c
end
local continent_by_id: { [string]: Continent } = {}
for _, c in Passport.CONTINENTS do
	continent_by_id[c.id] = c
end

--- The country of an upper-case ISO code, or nil.
function Passport.get(code: any): Country?
	return if type(code) == "string" then by_code[code] else nil
end

--- True for the upper-case ISO code of a country of the album.
function Passport.valid(code: any): boolean
	return type(code) == "string" and by_code[code] ~= nil
end

--- The album's row of continent `id`, or nil.
function Passport.continent(id: any): Continent?
	return if type(id) == "string" then continent_by_id[id] else nil
end

--- The country a map nation's flag stamps ("fr" -> "FR", "california" -> "US"), or nil: no flag, or
--- one that is no country's (Antarctica's).
function Passport.code_of_flag(flag: any): string?
	if type(flag) ~= "string" or flag == "" then
		return nil
	end
	local f = string.lower(flag)
	local code = Passport.ALIAS[f] or string.upper(f)
	return if by_code[code] ~= nil then code else nil
end

--- A map's nations (WorldMap.nations, a map module's `nations`: { { name, flag } }) as
--- { [nation name] = CODE }, the nations whose flag is a country's. A Sim keeps no flag per owner, but
--- a nation is named after its row (Sim._create_nations) and no map has a name twice: this is how an
--- owner id becomes a country (Stars.Tracker, UI/StampToast).
function Passport.nation_codes(nations: any): { [string]: string }
	local out: { [string]: string } = {}
	if type(nations) == "table" then
		for _, nd in nations do
			if type(nd) == "table" and type(nd.name) == "string" then
				local code = Passport.code_of_flag(nd.flag)
				if code ~= nil then
					out[nd.name] = code
				end
			end
		end
	end
	return out
end

--- How many countries of the album `set` ({ [CODE] = true }) holds (anything else in it is not counted).
function Passport.count(set: any): number
	local n = 0
	if type(set) == "table" then
		for code, on in set do
			if on and by_code[code] ~= nil then
				n += 1
			end
		end
	end
	return n
end

--- How far `set` is through a continent: (countries it holds, the continent's countries).
function Passport.continent_progress(set: any, continent_id: any): (number, number)
	local c = continent_by_id[continent_id]
	if c == nil then
		return 0, 0
	end
	local have = 0
	if type(set) == "table" then
		for _, code in c.codes do
			if set[code] then
				have += 1
			end
		end
	end
	return have, #c.codes
end

--- How far `set` is toward milestone `m`: (have, need), have never above need.
function Passport.milestone_progress(set: any, m: Milestone): (number, number)
	local have = if m.kind == "continent" then (Passport.continent_progress(set, m.continent)) else Passport.count(set)
	return math.min(have, m.need), m.need
end

--- The milestones `set` has reached: { [key] = true }.
function Passport.reached(set: any): { [string]: boolean }
	local n = Passport.count(set)
	local out: { [string]: boolean } = {}
	for _, m in Passport.MILESTONES do
		local have = if m.kind == "continent" then (Passport.continent_progress(set, m.continent)) else n
		if have >= m.need then
			out[m.key] = true
		end
	end
	return out
end

--- The first milestone (in MILESTONES' order) `set` has not reached, or nil when it has them all.
function Passport.next_milestone(set: any): Milestone?
	local got = Passport.reached(set)
	for _, m in Passport.MILESTONES do
		if not got[m.key] then
			return m
		end
	end
	return nil
end

--- The milestones reached between two stamp sets: those `after` has and `before` had not, in
--- MILESTONES' order. The same pair always gives the same list; the server stores the keys it paid
--- (server/Progress), so a milestone pays once even when two servers stamp the same player.
function Passport.rewards(before: any, after: any): { Reward }
	local was = Passport.reached(before)
	local now = Passport.reached(after)
	local out: { Reward } = {}
	for _, m in Passport.MILESTONES do
		if now[m.key] and not was[m.key] then
			table.insert(out, { key = m.key, label = m.label, stars = m.stars })
		end
	end
	return out
end

return Passport
"""


def build():
    album, report, errors = collect()
    if errors:
        for e in errors:
            print("ERROR " + e)
        sys.exit("make_passport: %d problem(s), nothing written" % len(errors))
    map_order = [mid for mid, _, _ in maps()]
    by_continent = {}
    for code, c in album.items():
        by_continent.setdefault(c["continent"], []).append(code)
    for codes in by_continent.values():
        codes.sort(key=lambda code: fold(album[code]["name"]))
    lines = [HEADER]
    lines.append("--- A map flag that is not a country's code -> the country its nations stamp.")
    lines.append("Passport.ALIAS = {")
    for flag in sorted(ALIAS):
        lines.append("\t%s = %s," % (flag, lua_str(ALIAS[flag].upper())))
    lines.append("} :: { [string]: string }")
    lines.append("")
    lines.append("Passport.CONTINENTS = {")
    for cid, cname in CONTINENTS:
        codes = by_continent.get(cid, [])
        if codes:
            lines.append("\t{ id = %s, name = %s, codes = { %s } }," % (
                lua_str(cid), lua_str(cname), ", ".join(lua_str(c.upper()) for c in codes)))
    lines.append("} :: { Continent }")
    lines.append("")
    lines.append("Passport.COUNTRIES = {")
    for cid, _ in CONTINENTS:
        for code in by_continent.get(cid, []):
            c = album[code]
            on = sorted(c["maps"], key=map_order.index)
            lines.append("\t{ code = %s, name = %s, continent = %s, maps = { %s } }," % (
                lua_str(code.upper()), lua_str(c["name"]), lua_str(cid), ", ".join(lua_str(m) for m in on)))
    lines.append("} :: { Country }")
    lines.append("")
    lines.append("Passport.MILESTONES = {")
    ms = milestones(album, by_continent)
    for key, label, stars, kind, need, cid in ms:
        extra = ", continent = %s" % lua_str(cid) if cid else ""
        lines.append("\t{ key = %s, label = %s, stars = %d, kind = %s, need = %d%s }," % (
            lua_str(key), lua_str(label), stars, lua_str(kind), need, extra))
    lines.append("} :: { Milestone }")
    text = "\n".join(lines) + "\n" + LOGIC
    report.append("")
    report.append("%d countries" % len(album))
    for cid, cname in CONTINENTS:
        report.append("  %-14s %3d" % (cname, len(by_continent.get(cid, []))))
    report.append("%d milestones, %s Stars in all" % (len(ms), format(sum(m[2] for m in ms), ",")))
    for key, label, stars, _, need, _ in ms:
        if not key.startswith("count_"):
            report.append("  %-24s %6s  (%d)" % (label, format(stars, ","), need))
    return text, report


def main():
    ap = argparse.ArgumentParser(description=__doc__.split("\n")[0])
    ap.add_argument("--check", action="store_true", help="fail when Passport.luau is out of date; write nothing")
    args = ap.parse_args()
    text, report = build()
    for line in report:
        print(line)
    if args.check:
        with open(OUT, encoding="utf-8", newline="") as f:
            if f.read() != text:
                sys.exit("make_passport: src/shared/Data/Passport.luau is out of date: run the tool")
        print("src/shared/Data/Passport.luau is up to date")
        return
    with open(OUT, "w", encoding="utf-8", newline="\n") as f:
        f.write(text)
    print("wrote src/shared/Data/Passport.luau (%d bytes)" % len(text.encode("utf-8")))


if __name__ == "__main__":
    main()
