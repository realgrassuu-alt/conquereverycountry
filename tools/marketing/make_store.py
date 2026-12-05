"""Conquer Every Country store art, v1 (2026-12-05): 3 icons, 5 thumbnails and the contact sheet.

    PYTHONUTF8=1 ../plague-roworld/.venv/Scripts/python.exe tools/marketing/make_store.py           everything
    PYTHONUTF8=1 ../plague-roworld/.venv/Scripts/python.exe tools/marketing/make_store.py thumb_03  just those (the sheet is redone)
    ... make_store.py --out DIR                                                                     somewhere else
    ... make_store.py --mascot                                                                      the mascot sheet only

Output: C:/Users/PC/Desktop/ConquerEveryCountry_Artwork/store_v1/ (icon_01..03, thumb_01..05, _contact_sheet.png).

The same techniques as RoPlague's store_v3 (plague-roworld/tools/marketing/make_store.py, the set whose
thumb_01, thumb_05, thumb_06 and icon_01 fixed that game's click-through): a bright pixel world map from the
real country grid, a big hand-laid pixel mascot face, the white cursor with click rays, chunky Lilita
headlines, simple ideas (a no-words map, a then / now split, ONE COUNTRY LEFT, a white meme frame, a question
that is the game's name). The map wears our Sunny theme and territory is drawn the way the game draws it.

The mascot is the Commander (the game calls the player "Commander": Core/Sim's default player name, and the
Campaign's word for the player): an original face laid by hand on a 35 x 44 grid, half laid and mirrored,
then made uneven on purpose (v2, 2026-12-05: a sure grin or smirk, eyes under the visor's shadow; see
the Commander block). Olive peaked cap with a gold cord, like Major
Atlas's cap (Data/CastLooks), and a plain gold star: no real army's badge, no flag, no real person.

Rules held here: no URLs, no logos, no "RoWorld", no blood, no people hurt; a nuke only as the game's own
fireball and shockwave ring over a map; real countries are never shown as villains (a country is only ever
"land you have not taken yet"); headlines stay short (`MAX_WORDS`).
"""

import math
import os
import sys

import numpy as np
from PIL import Image, ImageDraw, ImageFont
from scipy import ndimage

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import art  # noqa: E402
import make_pixel as mp  # noqa: E402
from make_pixel import INK, IS, IW, RED, RIVALS, TH, TS, TW, WHITE, blit, blit_c, headline  # noqa: E402

OUT = mp.OUT
MAX_WORDS = {"thumb_05": 5}  # the game's own name is the question; every other image 4 at most

# ---------------------------------------------------------------------------------------------
# The Commander, v2 (2026-12-05, after the owner: "make the guy in the thumbnails look less stupid").
# v1 was a wide open grin, big square eyes with the pupils in the corners and flared ears: it read goofy.
# v2 is sure of himself: almond eyes under the visor's shadow with the lids slanting to the nose, thick
# brows set low, a narrow grin or a smirk that rises on one side, a squarer jaw, small ears, shirt and tie.
# The base is half laid and mirrored (column 17 is the middle); the face is drawn on top, uneven on purpose.
# ---------------------------------------------------------------------------------------------

PAL = {
    "X": INK,
    "o": (56, 90, 40), "O": (82, 128, 52), "P": (114, 162, 70), "Q": (158, 200, 98),  # the cap
    "g": (206, 132, 22), "G": (255, 200, 44), "Y": (255, 240, 150),  # gold
    "V": (34, 32, 44), "v": (84, 82, 104),  # the visor
    "S": (240, 190, 146), "s": (214, 152, 112), "L": (255, 218, 182), "j": (224, 168, 128),  # skin, jaw
    "W": WHITE, "w": (206, 214, 228), "K": INK, "B": (64, 40, 28), "H": (88, 56, 36),
    "e": (40, 30, 44), "i": (70, 96, 150),  # the eyes: dark top, steel blue iris
    "M": (96, 20, 40), "T": (238, 92, 104),  # mouth, tongue
    "C": (190, 160, 100), "c": (150, 122, 70), "D": (226, 200, 140),  # the khaki tunic
    "Z": (236, 236, 242),  # the shirt
    "A": RED, "a": (176, 34, 48), "t": (176, 34, 48),  # the cap's band and the tie: the player's colour
    "q": (60, 52, 70), "u": (110, 130, 170),  # sunglass lenses
}

HEAD = [
    "........XXXXXXXXXX",  # 0 the cap's crown
    ".....XXXQQQQQQQQQQ",  # 1
    "...XXQQPPPPPPPPPPP",  # 2
    "..XPPPPPPPPPPPPPPP",  # 3
    ".XPPOOOOOOOOOOOOOO",  # 4
    "XPOOOOOOOOOOOOOOOO",  # 5
    "XOOOOOOOOOOOOOOOOO",  # 6
    "XoOOOOOOOOOOOOOOOO",  # 7
    ".XooooOOOOOOOOOOOO",  # 8
    "..XXXaaaaaaaaaaaaa",  # 9  the band, in your colour
    "....XAAAAAAAAAAAAA",  # 10
    "....XGGgGGgGGgGGgG",  # 11 the gold cord
    "...XVVVVVVVVVVVVVV",  # 12 the visor
    "..XVvvvvvVVVVVVVVV",  # 13
    "..XXVVVVVVVVVVVVVV",  # 14
    "...XXXXXXXXXXXXXXX",  # 15
    "...XHsssssssssssss",  # 16 shade under the visor
    "...XHssSSSSSSSSSSS",  # 17
    "...XHSSSSSSSSSSSSS",  # 18 brows (drawn in code)
    "...XHSSSSSSSSSSSSS",  # 19
    "...XSSSSSSSSSSSSSS",  # 20
    "...XSSSSSSSSSSSSSS",  # 21 eyes (drawn in code)
    "..XXSSSSSSSSSSSSSS",  # 22 a small ear
    ".XsXSSSSSSSSSSSSSS",  # 23
    ".XsXSSSSSSSSSSSSSS",  # 24
    ".XsXSSSSSSSSSSSSSS",  # 25
    "..XXSSSSSSSSSSSSSS",  # 26
    "...XSSSSSSSSSSSSSS",  # 27 nose (drawn in code)
    "...XSSSSSSSSSSSSSS",  # 28
]
JAW = [
    "...XSSSSSSSSSSSSSS",  # 29 mouth (drawn in code)
    "....XSSSSSSSSSSSSS",  # 30
    "....XSSSSSSSSSSSSS",  # 31
    "....XjSSSSSSSSSSSS",  # 32 the jaw, shaded
    ".....XjSSSSSSSSSSS",  # 33
    ".....XjjSSSSSSSSSS",  # 34
    "......XjjjSSSSSSSS",  # 35
    ".......XXjjjjjjjjj",  # 36
    ".........XXXXXXXXX",  # 37
]
COLLAR = [
    "..XXXXXX..........",  # 36
    "XXCCCCCCXX........",  # 37
    "XCCCCCCCCCXXXsssss",  # 38 the neck
    "XCCGGGCCCCCXZZXsss",  # 39 shirt collar
    "XCCGYGCCCCCXZZZXXt",  # 40 the tie's knot
    "XCCGGGCCCCCCXZZZXA",  # 41
    "XcCCCCCCCCCCCXZZXA",  # 42
    "XXXXXXXXXXXXXXXXXX",  # 43
]
STAR = [
    "....X....",
    "...XYX...",
    "XXXXYGXXX",
    "XYYYYGGGX",
    ".XGYGGGX.",
    "..XGGGX..",
    ".XGGXGGX.",
    "XGGX.XGGX",
    "XXX...XXX",
]
EYE = [  # the left eye; the right one is its mirror
    "XXXX....",
    "XWWWXXXX",
    "XWWWWWWX",
    "XWWWWWWX",
    ".XWWWWX.",
    "..XXXX..",
]
LENS = [  # sunglasses, one lens
    "XXXXXXXXX",
    "XqqqqqqqX",
    "XquuqqqqX",
    "XqquuqqqX",
    ".XqqqqqX.",
    "..XXXXX..",
]
BROW_L = [(4, 18), (5, 18), (6, 18), (4, 19), (5, 19), (6, 19), (7, 19), (8, 19), (9, 19),
          (7, 20), (8, 20), (9, 20), (10, 20), (11, 20), (12, 20)]
BROWS_R = {
    "set": [(34 - x, y) for x, y in BROW_L],  # both set low toward the nose: determined
    "smug": [(22, 19), (23, 19), (24, 18), (25, 18), (26, 18), (27, 18), (28, 18), (29, 18), (30, 19),
             (23, 20), (24, 19), (25, 19), (26, 19), (27, 19), (28, 19), (29, 19)],  # one raised: sly
}
BROWS_UP_L = [(5, 19), (6, 18), (7, 18), (8, 18), (9, 18), (10, 18), (11, 19),
              (6, 19), (7, 19), (8, 19), (9, 19), (10, 19)]  # both raised and arched: surprised


def _mirror(rows):
    return [r + r[-2::-1] for r in rows]


def commander(look=1, brows="set", mouth="grin", k=1, sticker=0, collar=True, flip=False, shades=False):
    """The mascot. look: 1 right, -1 left, 0 ahead (the irises move). brows: "set" (determined), "smug" (the
    right one raised), "up" (surprised). mouth: "grin" (narrow, higher on the right), "smirk" (closed),
    "wow". shades: aviator sunglasses instead of eyes. flip: mirror the whole face (the uneven parts move)."""
    spr = np.zeros((44 if collar else 38, 35, 4), np.uint8)
    if collar:
        blit(spr, mp.from_grid(_mirror(COLLAR), PAL), 0, 36)
    blit(spr, mp.from_grid(_mirror(HEAD + JAW), PAL), 0, 0)

    def put(x, y, ch):
        spr[y, x] = (*PAL[ch], 255)

    # the nose: a shadow down its right side and under it, a lit tip
    for x, y in ((18, 25), (18, 26), (19, 26), (16, 27), (17, 27), (18, 27), (19, 27)):
        put(x, y, "s")
    put(16, 26, "L")

    if brows == "up":
        pts = BROWS_UP_L + [(34 - x, y) for x, y in BROWS_UP_L]
    else:
        pts = BROW_L + BROWS_R[brows]
    for x, y in pts:
        put(x, y, "B")

    lk = -look if flip else look
    if shades:
        g = mp.from_grid(LENS, PAL)
        blit(spr, g, 5, 20)
        blit(spr, g[:, ::-1], 21, 20)
        for x in range(14, 21):
            put(x, 20, "X")
        put(16, 21, "X")
        put(18, 21, "X")
    else:
        for side, ox in ((0, 5), (1, 22)):
            grid = EYE if side == 0 else [r[::-1] for r in EYE]
            for yy, r in enumerate(grid):
                for xx, ch in enumerate(r):
                    if ch != ".":
                        put(ox + xx, 21 + yy, ch)
            # the iris, 2 wide, dark on top (the lid's shadow), both eyes the same way
            if side == 0:
                ix = ox + (4 if lk > 0 else (1 if lk < 0 else 2))
            else:
                ix = ox + (4 if lk > 0 else (1 if lk < 0 else 2))
            for xx in (ix, ix + 1):
                put(xx, 23, "e")
                put(xx, 24, "i")
                if tuple(spr[25, xx, :3]) == WHITE:
                    put(xx, 25, "i")
            put(ix + 1, 24, "e")

    if mouth == "smirk":
        for x in range(12, 22):
            put(x, 31, "X")
        for x, y in ((22, 30), (23, 30), (24, 29)):
            put(x, y, "X")
        put(11, 30, "s")
        for x in range(14, 21):
            put(x, 33, "s")  # under the lower lip
    elif mouth == "grin":
        for x in range(11, 24):
            put(x, 30, "X")
        put(24, 29, "X")
        put(11, 31, "X")
        for x in range(12, 23):
            put(x, 31, "W")
        put(23, 31, "X")
        put(16, 31, "w")
        put(20, 31, "w")
        put(12, 32, "X")
        for x in range(13, 22):
            put(x, 32, "M")
        put(22, 32, "X")
        for x in range(15, 20):
            put(x, 32, "T")
        for x in range(13, 22):
            put(x, 33, "X")
    elif mouth == "wow":
        for x in range(15, 20):
            put(x, 29, "X")
            put(x, 33, "X")
        for y in range(30, 33):
            put(14, y, "X")
            put(20, y, "X")
            for x in range(15, 20):
                put(x, y, "M")
        for x in range(16, 19):
            put(x, 32, "T")
    # the right side of the face a step darker (light from the top left)
    for y in range(16, 37):
        for x in range(29, 33):
            if tuple(spr[y, x, :3]) == PAL["S"]:
                spr[y, x, :3] = PAL["s"]
    blit(spr, mp.from_grid(STAR, PAL), 17 - 4, 1)
    spr = mp.trim(mp.add_outline(spr, 1))
    if flip:
        spr = spr[:, ::-1].copy()
    spr = mp.scale(spr, k)
    if sticker:
        spr = mp.add_outline(spr, sticker, WHITE)
    return spr


# ---------------------------------------------------------------------------------------------
# Props: the conquest flag, the game's nuke, a warship, confetti
# ---------------------------------------------------------------------------------------------

FLAG = [
    "XX..............",
    "XYXXXXXXXX......",
    "XYXRRRRRRRXXX...",
    "XYXrRRRRRRRRRXX.",
    "XYXrRRRRRRRRRRRX",
    "XYXrRRRRRRRRRRRX",
    "XYXrrRRRRRRRRRRX",
    "XYXdrrrRRRRRRRX.",
    "XYXXddrrrRRRRX..",
    "XYX.XXddrrrrX...",
    "XYX...XXXXXX....",
    "XYX.............",
    "XYX.............",
    "XYX.............",
    "XYX.............",
    "XYX.............",
    "XYX.............",
    "XYX.............",
    "XYX.............",
    "XYX.............",
    "XXX.............",
]


def flag(col=RED, k=1, sticker=0):
    """The conquest flag (the game plants one where a country falls): a wooden pole, a banner in the
    conqueror's colour, plain (no emblem: no real flag looks like it)."""
    pal = {"X": INK, "Y": (176, 118, 60), "R": col, "r": mp.darker(col, 0.18), "d": mp.darker(col, 0.36)}
    spr = mp.from_grid(FLAG, pal)
    # a light streak on the banner
    for y in range(3, 7):
        x = 5 + (y - 3) * 2
        if spr[y, x, 3]:
            spr[y, x, :3] = mp.lighter(col, 0.4)
            spr[y, x + 1, :3] = mp.lighter(col, 0.4)
    spr = mp.scale(spr, k)
    if sticker:
        spr = mp.add_outline(spr, sticker, WHITE)
    return spr


def nuke(img, cx, cy, r, ring=True, seed=4):
    """The game's own nuke as it looks on the map (Assets/MapFx + FxLayer): a pixel fireball, white core to
    dark red, and a dashed white shockwave ring round it. Seen from above, over land: no people."""
    H, W = img.shape[:2]
    yy, xx = np.mgrid[0:H, 0:W].astype(np.float32)
    ang = np.arctan2(yy - cy, xx - cx)
    # a lumpy edge (the sprite's flames)
    lump = 1.0 + 0.16 * np.sin(ang * 7 + 1.3) + 0.08 * np.sin(ang * 13 + 0.4)
    d = np.hypot(xx - cx, yy - cy) / (r * lump)
    if ring:
        rr = np.hypot(xx - cx, yy - cy)
        band = (np.abs(rr - r * 1.62) < 1.2)
        dash = (np.floor((ang + math.pi) / (2 * math.pi) * 28) % 2) == 0
        ink = ndimage.binary_dilation(band & dash, structure=ndimage.generate_binary_structure(2, 1)) & ~(band & dash)
        img[ink] = INK
        img[band & dash] = WHITE
    cols = [(255, 255, 255), (255, 246, 170), (255, 210, 60), (255, 150, 30), (232, 70, 30), (150, 30, 30)]
    cuts = [0.22, 0.42, 0.62, 0.8, 0.94, 1.0]
    b = mp.bayer(H, W)
    for i in range(len(cuts) - 1, -1, -1):
        c = cuts[i] + (b - 0.5) * 0.06
        img[d < c] = cols[i]
    edge = (d >= 1.0) & (d < 1.0 + 1.4 / r)
    img[edge] = INK
    mp.sparks(img, cx, cy, r * 1.05, r * 1.45, int(r * 1.6), seed=seed, cols=((255, 236, 90), WHITE, (255, 150, 30)))
    return img


SHIP = [
    "..........XX..........",
    ".........XGGX.........",
    ".........XGGX.........",
    "......XXXXwwXXXX......",
    "......XWWWWWWWWX......",
    "...XXXXWWbbWWbbXXXX...",
    "XXXWWWWWWWWWWWWWWWWXXX",
    "XRRRRRRRRRRRRRRRRRRRRX",
    ".XhhhhhhhhhhhhhhhhhhX.",
    "..XhhhhhhhhhhhhhhhhX..",
    "...XXXXXXXXXXXXXXXX...",
]


def warship(col=RED, k=1, flip=False):
    """A small grey warship with a stripe in its owner's colour (the game's warships and boats)."""
    pal = {"X": INK, "W": (214, 222, 232), "w": (160, 170, 186), "b": (60, 120, 210), "R": col,
           "h": (120, 130, 146), "G": col}
    spr = mp.scale(mp.from_grid(SHIP, pal), k)
    return spr[:, ::-1].copy() if flip else spr


def confetti(img, box, n, seed=3, cols=(RED, (255, 210, 63), (59, 206, 172), WHITE, (94, 96, 206))):
    rng = np.random.default_rng(seed)
    x0, y0, x1, y1 = box
    for _ in range(n):
        x, y = int(rng.integers(x0, x1)), int(rng.integers(y0, y1))
        c = cols[int(rng.integers(0, len(cols)))]
        w, h = (3, 2) if rng.random() < 0.5 else (2, 3)
        img[y - 1:y + h + 1, x - 1:x + w + 1] = INK
        img[y:y + h, x:x + w] = c
    return img


def speech(img, s, tip_x, tip_y, cx, cy, h=11, pad_x=5, pad_y=4):
    """A cream speech bubble with dark text, its tail pointing down at (tip_x, tip_y)."""
    cream = (255, 246, 214)
    cx, cy, tip_x, tip_y = int(cx), int(cy), int(tip_x), int(tip_y)
    m = mp.text_mask(s, h)
    half_w, half_h = m.shape[1] // 2 + pad_x, m.shape[0] // 2 + pad_y
    x0, x1, y0, y1 = cx - half_w, cx + half_w, cy - half_h, cy + half_h
    for grow, col in ((2, INK), (0, cream)):
        for y in range(y0 - grow, y1 + grow + 1):
            d = min(y - (y0 - grow), (y1 + grow) - y)
            cut = max(0, 2 - d)
            img[y, x0 - grow + cut:x1 + grow - cut + 1] = col
        top = y1 + grow if col == INK else y1
        bottom = tip_y if col == INK else tip_y - 3
        for y in range(top, bottom + 1):
            t = (y - top) / max(1, tip_y - top)
            mid = cx + (tip_x - cx) * t
            half = (1 - t) * (4 + grow)
            img[y, int(round(mid - half)):int(round(mid + half)) + 1] = col
    headline(img, s, cx, cy, h, top=INK, bottom=INK, thick=0, drop=0)


# ---------------------------------------------------------------------------------------------
# Places (iso codes of the country grid; each set is real land on the World map)
# ---------------------------------------------------------------------------------------------

NORTH_AM = ["us", "ca", "mx", "gt", "bz", "hn", "sv", "ni", "cr", "pa", "cu", "ht", "do", "jm", "bs", "pr"]
SOUTH_AM = ["br", "ar", "cl", "uy", "py", "bo", "pe", "ec", "co", "ve", "gy", "sr"]
AFRICA = ["ma", "dz", "tn", "ly", "eg", "eh", "mr", "ml", "ne", "td", "sd", "ss", "er", "et", "dj", "so", "sn", "gm", "gw",
          "gn", "sl", "lr", "ci", "bf", "gh", "tg", "bj", "ng", "cm", "cf", "gq", "ga", "cg", "cd", "ug", "ke", "rw", "bi",
          "tz", "ao", "zm", "mw", "mz", "zw", "bw", "na", "za", "ls", "sz", "mg"]
EUROPE = ["gb", "ie", "fr", "es", "pt", "de", "it", "be", "nl", "lu", "ch", "at", "pl", "cz", "sk", "hu", "si", "hr", "ba", "rs",
          "me", "mk", "al", "gr", "bg", "ro", "md", "ua", "by", "lt", "lv", "ee", "fi", "se", "no", "dk", "is", "xk"]
MIDEAST = ["tr", "sy", "iq", "jo", "il", "lb", "ps", "cy", "ge", "am", "az", "sa", "ye", "om", "ae", "kw", "qa", "ir", "bh"]
# thumb_02's MINUTE 20: 38.5% of the World map's land
RED_20 = EUROPE + AFRICA + MIDEAST + ["ru", "kz", "uz", "tm", "kg", "tj", "af", "mn", "cn"]
WIDE = dict(cx=960, cy=438, span=1800)
SOUTH_CUT = 826  # below this the tiles are Antarctica: the wide map leaves it out


def wide(W=TW, H=TH, **kw):
    v = dict(WIDE)
    v.update(kw)
    g = mp.rect_view(v["cx"], v["cy"], v["span"], W, H)
    south = g.ty > SOUTH_CUT
    g.land = g.land & ~south
    g.cid = np.where(south, 0, g.cid)
    return g


def take(g, isos, seed=1, reach=0):
    """Whole countries, plus (reach > 0) a ragged bite into the ones beside them: a front mid-push.
    (Natural Earth's France includes French Guiana: only its European part is taken here.)"""
    m = mp.country_mask(g, isos)
    if "fr" in isos:
        m &= ~(mp.country_mask(g, ["fr"]) & (np.mod(g.tx, 2000) < 860))
    if reach:
        d = ndimage.distance_transform_edt(~m).astype(np.float32)
        n = mp._noise(g.h, g.w, 7, seed)
        m = m | ((d < reach * (0.35 + n)) & g.land)
    return m


def fresh_toward(g, mask, x, y, radius, width=6.0):
    """The freshly taken tiles: those of `mask` on its LAND front (next to land it does not hold, never
    along a coast) within `radius` px of (x, y). The game lifts them toward white as they are taken."""
    yy, xx = np.mgrid[0:g.h, 0:g.w]
    near = np.hypot(xx - x, yy - y) < radius
    other = g.land & ~mask
    d = ndimage.distance_transform_edt(~other)
    return mask & near & (d <= width)


at = mp.at

# ---------------------------------------------------------------------------------------------
# Thumbnails, 320 x 180
# ---------------------------------------------------------------------------------------------


def thumb_01():
    """The whole game with no words: one nation's colour sweeping a continent, a click, the face."""
    g = wide(cx=640, cy=410, span=1150)
    red = take(g, ["us", "ca", "mx", "gt", "bz", "hn", "sv", "ni", "cr", "pa", "cu", "jm", "ht", "do", "bs"], seed=4)
    red |= take(g, ["co", "ve", "ec"], seed=5)
    red |= take(g, ["pe", "br"], seed=5) & mp.blob(g, ["co"], 22, seed=6)
    teal = take(g, ["br", "gy", "sr", "py"], seed=7) & ~red
    yel = take(g, ["ar", "uy", "cl", "bo"], seed=8) & ~red & ~teal
    ind = take(g, AFRICA + ["es", "pt", "fr"], seed=9) & ~red
    x, y = at(g, "br", -12, -14)
    fr = fresh_toward(g, red, x, y, 34)
    img = mp.paint_map(g, [(teal, RIVALS["teal"]), (yel, RIVALS["yellow"]), (ind, RIVALS["indigo"]), (red, RED, fr)], seed=6)
    sx, sy = 150, 62
    mp.wake(img, [(sx - 14 - i * 1.1, sy + 6 + ((-1) ** i) * (i * 0.15)) for i in range(18)], 4)
    blit_c(img, warship(k=2), sx, sy)
    mp.click(img, x, y, k=3, r=11)
    s = commander(look=-1, k=3, sticker=2)
    blit(img, s, TW - s.shape[1] + 6, TH - s.shape[0] + 26)
    return img


def thumb_02():
    """Then and now: MINUTE 1, one tiny nation; MINUTE 20, Europe, Africa, the Middle East, Russia,
    Central Asia, Mongolia and China in one colour = 38.5% of the World map's land (RED_20; measured
    with art.World), under the leader's median share at minute 20 on World with a bot in the player's
    seat (41%, tools/balance/pace.luau seeds 1-6, our tree, 2026-12-05). Rivals hold the rest of Asia."""
    g = wide()
    x, y = at(g, "br", -4, -6)
    yy, xx = np.mgrid[0:g.h, 0:g.w]
    tiny = (np.hypot(xx - x, yy - y) < 8.0) & g.land
    left = mp.paint_map(g, [(tiny, RED)], seed=5)
    big = take(g, RED_20, seed=3)
    teal = take(g, ["in", "pk", "bd", "np", "bt", "lk", "mm", "th", "la", "vn", "kh", "my", "id", "ph", "bn", "tl", "pg"], seed=11) & ~big
    yel = take(g, ["jp", "kr", "kp", "tw"], seed=12) & ~big
    ind = take(g, ["au", "nz"], seed=13)
    right = mp.paint_map(g, [(teal, RIVALS["teal"]), (yel, RIVALS["yellow"]), (ind, RIVALS["indigo"]), (big, RED)], seed=5)
    img = left.copy()
    img[:, 160:] = right[:, 160:]
    img[:, 156:164] = INK
    img[:, 158:162] = WHITE
    mp.sparks(img, x, y, 11, 16, 12, seed=2)
    mp.click(img, x + 8, y + 7, k=2, r=7)
    headline(img, "MINUTE 1", 79, 20, 24, top=WHITE, bottom=(214, 240, 255), fit=144)
    headline(img, "MINUTE 20", 241, 20, 24, top=(255, 236, 90), bottom=(255, 150, 40), fit=144)
    s = commander(look=1, brows="up", mouth="wow", k=1, sticker=1)
    blit(img, s, 6, TH - s.shape[0] - 4)
    s = commander(look=-1, k=3, sticker=2)
    blit(img, s, TW - s.shape[1] + 4, TH - s.shape[0] + 26)
    return img


def thumb_03():
    """ONLY ONE COUNTRY LEFT: the world one colour, the last country ringed, the cursor on it."""
    g = wide(cx=1235, cy=452, span=1320)
    last = mp.country_mask(g, ["au"])
    red = mp.everyone(g) & ~last
    img = mp.paint_map(g, [(red, RED), (last, RIVALS["teal"])], seed=17)
    st4 = ndimage.generate_binary_structure(2, 1)
    ring = ndimage.binary_dilation(last, st4, iterations=3) & ~ndimage.binary_dilation(last, st4, iterations=1)
    img[ring] = WHITE
    ys, xs = np.nonzero(last)
    x, y = xs.min() + (xs.max() - xs.min()) * 0.68, ys.min() + (ys.max() - ys.min()) * 0.62
    mp.sparks(img, (xs.min() + xs.max()) / 2, (ys.min() + ys.max()) / 2, 30, 40, 14, seed=4)
    mp.click(img, x, y, k=2, r=9)
    s = commander(look=1, brows="smug", mouth="smirk", k=2, sticker=2)
    blit(img, s, 4, TH - s.shape[0] + 14)
    headline(img, "ONLY ONE COUNTRY LEFT", 160, 21, 26, top=WHITE, bottom=(255, 226, 96), fit=308)
    return img


def thumb_04():
    """The white meme frame: I CONQUERED THE WORLD (the game's own line when a nation wins: "... has
    conquered the world"). The Commander, the globe in your colour, your flag planted on top."""
    BLACK = (10, 10, 12)
    img = np.full((TH, TW, 3), 255, np.uint8)
    D = 94
    gg = mp.globe_view(D, 14, 20)
    earth = mp.paint_sea(gg)
    mp.paint_land(gg, earth)
    mp.outlines(gg, earth)
    mp.paint_owner(gg, earth, gg.land.copy(), RED)
    a = np.zeros((D, D, 4), np.uint8)
    a[..., :3] = earth
    a[..., 3] = gg.disc * 255
    a = mp.add_outline(a, 2, BLACK)
    gx, gy = 140, 45
    f = flag(k=2)
    fx, fy = gx + 80, 18
    confetti(img, (262, 6, 316, 56), 9, seed=5)
    confetti(img, (262, 60, 300, 100), 3, seed=9)
    blit(img, a, gx, gy)
    blit(img, f, fx, fy)
    mp.click(img, gx + 86, gy + 62, k=2, r=9)
    s = commander(look=1, k=2, sticker=0)
    blit(img, s, 54, 46)
    headline(img, "I CONQUERED", 116, 25, 32, top=BLACK, bottom=BLACK, stroke=BLACK, thick=1, drop=0, fit=208)
    headline(img, "THE WORLD", 160, 160, 34, top=BLACK, bottom=BLACK, stroke=BLACK, thick=1, drop=0, fit=300)
    return img


def thumb_05():
    """CAN YOU CONQUER EVERY COUNTRY? The game's name is the question."""
    g = wide(cy=446, span=1640, cx=960)
    red = take(g, EUROPE + AFRICA + ["tr", "sy", "iq", "jo", "il", "lb", "ps", "cy", "ge", "am", "az"], seed=21, reach=7)
    ind = take(g, ["ru", "kz", "mn", "uz", "tm", "kg", "tj"], seed=22) & ~red
    teal = take(g, ["sa", "ye", "om", "ae", "kw", "qa", "ir", "af", "pk", "in", "np", "bd", "lk"], seed=23) & ~red
    x, y = at(g, "ir", -2, 2)
    fr = fresh_toward(g, red, x, y, 36)
    img = mp.paint_map(g, [(ind, RIVALS["indigo"]), (teal, RIVALS["teal"]), (red, RED, fr)], seed=20)
    mp.click(img, x, y, k=2, r=9)
    s = commander(look=1, brows="smug", mouth="smirk", k=2, sticker=1)
    blit(img, s, 8, 46)
    headline(img, "CAN YOU CONQUER", 160, 20, 26, top=WHITE, bottom=(255, 226, 96), fit=304)
    headline(img, "EVERY COUNTRY?", 160, 155, 36, top=(255, 240, 110), bottom=(255, 150, 40), fit=306, thick=3)
    return img


# ---------------------------------------------------------------------------------------------
# Icons, 128 x 128
# ---------------------------------------------------------------------------------------------

def icon_01():
    """Map, your colour, a click, the face: the whole game at 150 px, and one word."""
    g = mp.rect_view(470, 345, 430, IW, IW)
    red = take(g, ["us", "ca"], seed=3)
    x, y = at(g, "mx", 6, 0)
    fr = fresh_toward(g, red, x, y, 26)
    img = mp.paint_map(g, [(red, RED, fr)], seed=2)
    mp.click(img, x, y, k=2, r=7)
    speech(img, "CONQUER?", x - 2, y - 7, x + 4, y - 24)
    s = commander(look=-1, brows="smug", mouth="smirk", k=2)
    blit(img, s, IW - s.shape[1] + 4, IW - s.shape[0] + 10)
    return img


def icon_02():
    """The face alone, as big as it goes, on the bright sea."""
    img = np.zeros((IW, IW, 3), np.uint8)
    img[:] = mp.SEA[1]
    img[(np.indices((IW, IW)).sum(0) // 16) % 2 == 0] = mp.SEA[2]
    mp.sparks(img, 64, 64, 56, 72, 26, seed=7)
    s = commander(look=1, k=3, sticker=2)
    blit_c(img, s, 64, 68)
    return img


def icon_03():
    """A globe half in your colour, the flag on it, the Commander in front."""
    img = np.zeros((IW, IW, 3), np.uint8)
    yy, xx = np.mgrid[0:IW, 0:IW]
    img[:] = (255, 214, 60)
    ang = np.arctan2(yy - 52.0, xx - 74.0)
    img[(np.floor((ang + math.pi) / (2 * math.pi) * 16) % 2) == 0] = (255, 170, 40)
    D = 100
    gg = mp.globe_view(D, 18, 12)
    earth = mp.paint_sea(gg)
    mp.paint_land(gg, earth)
    mp.outlines(gg, earth)
    X = np.mgrid[0:D, 0:D][1]
    hit = gg.land & (X < D * 0.52 + 6 * mp._noise(D, D, 8, 5))
    mp.paint_owner(gg, earth, hit, RED)
    a = np.zeros((D, D, 4), np.uint8)
    a[..., :3] = earth
    a[..., 3] = gg.disc * 255
    a = mp.add_outline(a, 2)
    blit_c(img, a, 76, 56)
    f = flag(k=1, sticker=1)
    blit(img, f, 74, 2)
    s = commander(look=1, k=2)
    blit(img, s, -6, IW - s.shape[0] + 8)
    return img


THUMBS = [thumb_01, thumb_02, thumb_03, thumb_04, thumb_05]
ICONS = [icon_01, icon_02, icon_03]


def build(fn, out, k):
    del mp._words[:]
    img = fn()
    limit = MAX_WORDS.get(fn.__name__, 4)
    assert len(mp._words) <= limit, "%s has %d headline words: %s" % (fn.__name__, len(mp._words), mp._words)
    path = os.path.join(out, fn.__name__ + ".png")
    im = mp.up(img, k)
    assert im.size in ((1920, 1080), (512, 512)), fn.__name__
    im.save(path, optimize=True)
    print("%-9s %d words  %s" % (fn.__name__, len(mp._words), " ".join(mp._words)))
    return path


def contact(out):
    """Every image at feed size, a phone row, and RoPlague's best three at the same sizes as the reference."""
    BG = (25, 27, 29)
    F = ImageFont.truetype(mp.FONT, 20)
    F2 = ImageFont.truetype(mp.FONT, 13)
    pad = 14
    IC, TW_, TH_, PW, PH = 150, 320, 180, 156, 88
    cols = 5
    width = pad + (TW_ + pad) * cols
    height = pad + 30 + IC + 24 + 30 + (TH_ + 22) + 30 + (TH_ + 22) + 30 + (PH + 22) * 2 + 10
    sheet = Image.new("RGB", (width, height), BG)
    d = ImageDraw.Draw(sheet)

    def put(path, x, y, w, h, label, col=(190, 194, 200)):
        if not os.path.exists(path):
            d.rectangle((x, y, x + w, y + h), outline=(120, 60, 60))
        else:
            # (the phone's own scaler is smooth: judge the art through the same kind of filter)
            sheet.paste(Image.open(path).convert("RGB").resize((w, h), Image.LANCZOS), (x, y))
        d.text((x, y + h + 3), label, font=F2, fill=col)

    ref = art.ROPLAGUE_STORE
    refc = (255, 170, 150)
    y = pad
    d.text((pad, y), "ICONS at 150 px (then RoPlague's icon_01, reference)", font=F, fill=WHITE)
    y += 30
    x = pad
    for f in ICONS:
        put(os.path.join(out, f.__name__ + ".png"), x, y, IC, IC, f.__name__)
        x += IC + pad
    put(os.path.join(ref, "icon_01.png"), x + 40, y, IC, IC, "reference: RoPlague icon_01", refc)
    y += IC + 24
    d.text((pad, y), "THUMBNAILS at 320 x 180", font=F, fill=WHITE)
    y += 30
    for i, f in enumerate(THUMBS):
        put(os.path.join(out, f.__name__ + ".png"), pad + i * (TW_ + pad), y, TW_, TH_, f.__name__)
    y += TH_ + 22
    d.text((pad, y), "REFERENCE: RoPlague store_v3's best runs at the same size", font=F, fill=refc)
    y += 30
    for i, n in enumerate(("thumb_01", "thumb_05", "thumb_06")):
        put(os.path.join(ref, n + ".png"), pad + i * (TW_ + pad), y, TW_, TH_, "reference: RoPlague " + n, refc)
    y += TH_ + 22
    d.text((pad, y), "PHONE FEED, 156 x 88 (second row: reference)", font=F, fill=WHITE)
    y += 30
    gap = 10
    for i, f in enumerate(THUMBS):
        put(os.path.join(out, f.__name__ + ".png"), pad + i * (PW + gap), y, PW, PH, f.__name__[-2:])
    y += PH + 22
    for i, n in enumerate(("thumb_01", "thumb_05", "thumb_06")):
        put(os.path.join(ref, n + ".png"), pad + i * (PW + gap), y, PW, PH, "reference " + n[-2:], refc)
    path = os.path.join(out, "_contact_sheet.png")
    sheet.save(path, optimize=True)
    print("contact sheet", path, sheet.size)
    return path


def mascot_sheet(out):
    """The Commander's faces, big and at 150 px, to judge by eye."""
    faces = [commander(look=1), commander(look=-1, brows="smug", mouth="smirk"), commander(look=0),
             commander(look=1, brows="up", mouth="wow"), commander(look=1, mouth="smirk", shades=True)]
    k = 6
    W = sum(f.shape[1] * k + 16 for f in faces) + 16
    H = max(f.shape[0] for f in faces) * k + 32 + 170
    bg = np.zeros((H, W, 3), np.uint8)
    bg[:] = mp.SEA[1]
    x = 16
    for f in faces:
        blit(bg, mp.scale(f, k), x, 16)
        x += f.shape[1] * k + 16
    im = Image.fromarray(bg)
    for i, f in enumerate(faces):
        ic = np.zeros((IW, IW, 3), np.uint8)
        ic[:] = mp.SEA[1]
        blit_c(ic, mp.add_outline(mp.scale(f, 3), 2, WHITE), 64, 68)
        im.paste(mp.up(ic, 4).resize((150, 150), Image.LANCZOS), (16 + i * 160, H - 160))
    path = os.path.join(out, "_mascot.png")
    im.save(path)
    print(path)


def main():
    args = sys.argv[1:]
    out = OUT
    if "--out" in args:
        i = args.index("--out")
        out = args[i + 1]
        del args[i:i + 2]
    os.makedirs(out, exist_ok=True)
    if "--mascot" in args:
        mascot_sheet(out)
        return
    want = set(args)
    for fn in ICONS:
        if not want or fn.__name__ in want:
            build(fn, out, IS)
    for fn in THUMBS:
        if not want or fn.__name__ in want:
            build(fn, out, TS)
    contact(out)


if __name__ == "__main__":
    main()
