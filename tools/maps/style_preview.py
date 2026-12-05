#!/usr/bin/env python3
"""Offline previews of this fork's map looks (src/client/Map/MapStyle.luau + MapSurface), on the real World map.

Decodes src/shared/Data/Maps/World.luau (terrain = base64(zstd(W*H bytes)); tile byte: bit7 land,
bit6 shoreline, bit5 ocean, bits0-4 magnitude) and paints it the way MapStyle.fill does: a colour
ramp per terrain class, relief (a light from the north-west on the magnitude field), a small per-tile
grain, polar ice, ripple rings, the shadow south of land and the soft coast (an alpha on coast tiles);
the concepts' extra patterns (and the sea grid, gone from the game) are offline only. Then territory is put on top the way MapSurface does (owner colour at the style's alpha,
a darker border; no border along the coast where the style says so; the soft coast's alpha kept),
and the picture is shown the way the game shows it: upscaled bilinear (a `smooth` style) or
pixel-crisp, over the backdrop (the style's background).

Territory: a real bot match when build/map_dump/owner.bin exists (tools/maps/surface_dump.luau
match), else a few made-up round nations.

  .venv/Scripts/python.exe tools/maps/style_preview.py [out_dir]
      -> <style>.png (the whole map, 2000 x 1000, one pixel a tile), <style>_terrain.png,
         <style>_play.png (Europe at a gameplay zoom, 6 px a tile, as the game draws it), sheet.png
  .venv/Scripts/python.exe tools/maps/style_preview.py --concepts
      -> concepts/concept_<n>_play.png, _close.png, _world.png and concepts_sheet.png: the candidate
         looks for the free theme (CONCEPTS), pixel-crisp
  .venv/Scripts/python.exe tools/maps/style_preview.py --check
      compares this painter with the game's (build/map_dump/<style>.rgba from
      surface_dump.luau paint <style>): the same numbers must give the same picture

The numbers in STYLES are the same as Data/MapThemes.luau's: change both together.
"""
import base64
import colorsys
import math
import os
import re
import sys

import numpy as np
import zstandard
from PIL import Image, ImageDraw, ImageFont

ROOT = os.path.dirname(os.path.dirname(os.path.dirname(os.path.abspath(__file__))))
DUMP = os.path.join(ROOT, "build", "map_dump")


def hexrgb(h):
    h = h.lstrip("#")
    return (int(h[0:2], 16), int(h[2:4], 16), int(h[4:6], 16))


# ramp = [(position, "#rrggbb"), ...]; land by magnitude 0..30, ocean by magnitude 0..ocean_span
# (fields a style leaves out are upstream's: pixel-crisp, a border along the coast, no rings, grid,
# shadow or soft coast)
STYLES = {
    "classic": None,  # upstream RoWorld's (MapSurface.terrain_pixel)
    "sunny": {
        "label": "SUNNY: Crisp, three land tones, hill-shade, shallows, outlines (free)",
        "ocean": [(0, "#4CA0DC"), (1, "#4CA0DC"), (2, "#3B8ED0"), (10, "#3B8ED0")],
        "ocean_span": 10,
        "snow": "#FFFFFF",
        "ice": 0,
        "shore_water": "#4CA0DC",
        "lake": "#4A9FDC",
        "sand": "#D2E4AC",
        "land": [(0, "#D2E4AC"), (9, "#C8DC9F"), (10, "#E4DAB0"), (19, "#DDD1A4"), (20, "#ECE7D8"), (30, "#F4F1E8")],
        "background": "#3B8ED0",
        "relief": 1.6,
        "grain": 0,
        "alpha": 196,
        "saturation": 0.9,
        "border_darken": 0.16,
        "smooth": False,
        "coast_border": True,
        "rings": [],
        "shadow": "#1B4F80",
        "shadow_near": 0.45,
        "shadow_far": 0,
        "soft_coast": 0,
        "soft_min": 0.3,
    },
    "atlas": {
        "label": "ATLAS: old paper map",
        "ocean": [(0, "#C9DDD3"), (2, "#BCD5CE"), (5, "#AFCCCA"), (10, "#A6C5C6")],
        "ocean_span": 10,
        "snow": "#F6F0DF",
        "shore_water": "#7C9FA3",
        "lake": "#BBD6D0",
        "sand": "#F0E4C3",
        "land": [(0, "#ECE0B8"), (9, "#DFCF9E"), (10, "#D9BF88"), (19, "#C6A06A"), (20, "#AF8659"), (30, "#8C6748")],
        "background": "#A6C5C6",
        "relief": 3.6,
        "grain": 4,
        "alpha": 138,
        "saturation": 0.72,
        "border_darken": 0.2,
        "smooth": False,
    },
    "night": {
        "label": "NIGHT: war-room screen",
        "ocean": [(0, "#17354F"), (2, "#122C45"), (5, "#0E2238"), (10, "#0B1B2E")],
        "ocean_span": 10,
        "snow": "#A9B4BD",
        "shore_water": "#2E86A8",
        "lake": "#1C4666",
        "sand": "#47566A",
        "land": [(0, "#33465A"), (9, "#2D3E50"), (10, "#3E4F60"), (19, "#4D5D6B"), (20, "#5E6C79"), (30, "#9AA6B0")],
        "background": "#0B1B2E",
        "relief": 2.4,
        "grain": 2,
        "alpha": 178,
        "saturation": 1.0,
        "border_darken": -0.16,
        "smooth": False,
    },
    "earth": {
        "label": "EARTH: satellite photo",
        "ocean": [(0, "#3A7DB4"), (2, "#2C68A2"), (5, "#1F528C"), (10, "#18447C")],
        "ocean_span": 10,
        "snow": "#FFFFFF",
        "shore_water": "#6FB3D2",
        "lake": "#3F86B8",
        "sand": "#DCD3A6",
        "land": [(0, "#6BA956"), (9, "#427F3D"), (10, "#CDB981"), (19, "#B48D5C"), (20, "#917D6C"), (25, "#C2BAB2"), (30, "#FFFFFF")],
        "background": "#18447C",
        "relief": 4.2,
        "grain": 4,
        "alpha": 150,
        "saturation": 0.9,
        "border_darken": 0.16,
        "smooth": False,
    },
}

# Candidate looks for the free theme (2026-12-04: the owner rejected a realistic many-colour look, RoWorld's
# own flat look and the smooth one: "why is stuff blrured now unblur it, and make just, just make a good map
# artstyle"). All pixel-crisp; `--concepts` renders them into build/map_styles/concepts/. Extra keys over
# STYLES (offline only until one is picked): sea_pattern, shore_dither, land_pattern, border_white.
CONCEPTS = {
    1: {  # (Sunny as it was when the owner picked it; the game's Sunny is this with their changes)
        "label": "1  Crisp: lifted land, ripple ring, sea grid",
        "ocean": [(0, "#3D93D4"), (10, "#3D93D4")], "ocean_span": 10, "lake": "#4A9FDC",
        "shore_water": "#3D93D4", "sand": "#CFE3A6", "snow": "#FFFFFF", "ice": 0,
        "land": [(0, "#CFE3A6"), (9, "#C9DE9F"), (10, "#E6DDB4"), (19, "#EAE1BA"), (20, "#EEE8D2"), (30, "#F2EEE0")],
        "background": "#3D93D4", "relief": 0, "grain": 0,
        "alpha": 196, "saturation": 0.9, "border_darken": 0.16, "smooth": False, "coast_border": False,
        "rings": [(2, "#52A0DB")], "grid": {"every": 80, "from": 3, "color": "#FFFFFF", "k": 0.1},
        "shadow": "#1B4F80", "shadow_near": 0.5, "shadow_far": 0.22, "soft_coast": 0, "soft_min": 0.3,
    },
    2: {
        "label": "2  Clean vector: white coastline, deep sea, dark borders",
        "ocean": [(0, "#1E4F86"), (10, "#1E4F86")], "ocean_span": 10, "lake": "#2A5E96",
        "shore_water": "#F2F6FA", "sand": "#EDEFE6", "snow": "#FFFFFF", "ice": 0,
        "land": [(0, "#EDEFE6"), (9, "#E9ECE1"), (10, "#E6E4D8"), (19, "#E3E0D2"), (20, "#E0DDD0"), (30, "#DCD8CA")],
        "background": "#1E4F86", "relief": 0, "grain": 0,
        "alpha": 232, "saturation": 0.95, "border_darken": 0.34, "coast_border": False,
    },
    3: {
        "label": "3  War-room parchment: paper land, ink coast, hatched teal sea",
        "ocean": [(0, "#7DB3AC"), (10, "#6AA29C")], "ocean_span": 10, "lake": "#86BAB2",
        "shore_water": "#3A2E25", "sand": "#EADCBF", "snow": "#FFFFFF", "ice": 0,
        "land": [(0, "#EADCBF"), (9, "#E6D6B6"), (10, "#DDC9A2"), (19, "#D6C097"), (20, "#CDB58C"), (30, "#C4AA80")],
        "land_pattern": {"kind": "grain", "k": 6},
        "rings": [(2, "#5C918B")],
        "sea_pattern": {"kind": "hatch", "every": 6, "color": "#5A8F89", "k": 0.45, "from": 3},
        "background": "#6AA29C", "relief": 0, "grain": 0,
        "alpha": 118, "saturation": 0.8, "border_darken": 0.3, "coast_border": False,
    },
    4: {
        "label": "4  Holo 2099: navy sea, cyan grid, slate land, glowing borders",
        "ocean": [(0, "#0A1626"), (10, "#0A1626")], "ocean_span": 10, "lake": "#0E1E33",
        "shore_water": "#22A6BF", "sand": "#223040", "snow": "#FFFFFF", "ice": 0,
        "land": [(0, "#223040"), (9, "#26354A"), (10, "#2A3A4E"), (19, "#2E3F54"), (20, "#324458"), (30, "#3A4D62")],
        "land_pattern": {"kind": "scan", "every": 3, "color": "#34465C", "k": 0.55},
        "grid": {"every": 20, "from": 3, "color": "#2FD0E6", "k": 0.22},
        "background": "#0A1626", "relief": 0, "grain": 0,
        "alpha": 140, "saturation": 1.15, "border_darken": -0.3, "coast_border": True,
    },
    5: {
        "label": "5  Retro pixel: checker sea, dithered shallows, bold outlines",
        "ocean": [(0, "#2659B8"), (10, "#2659B8")], "ocean_span": 10, "lake": "#2F66C4",
        "shore_water": "#7FB2EE", "sand": "#E6D08A", "snow": "#FFFFFF", "ice": 0,
        "land": [(0, "#6DBA4B"), (9, "#6DBA4B"), (10, "#B9A25A"), (19, "#B9A25A"), (20, "#D9D9D0"), (30, "#D9D9D0")],
        "sea_pattern": {"kind": "checker", "every": 2, "color": "#2B61C0", "k": 1.0, "from": 3},
        "shore_dither": {"mag": 2, "color": "#4F8DE0"},
        "background": "#2659B8", "relief": 0, "grain": 0,
        "alpha": 220, "saturation": 1.0, "border_darken": 0.42, "coast_border": True,
    },
    6: {
        "label": "6  Board game: solid colours, white borders, dotted sea",
        "ocean": [(0, "#3385C6"), (10, "#3385C6")], "ocean_span": 10, "lake": "#4A97D2",
        "shore_water": "#7CBCE8", "sand": "#F7F2E6", "snow": "#FFFFFF", "ice": 0,
        "land": [(0, "#F2ECDD"), (9, "#F2ECDD"), (10, "#EDE5D2"), (19, "#EDE5D2"), (20, "#E7DECA"), (30, "#E7DECA")],
        "land_pattern": {"kind": "tiles", "every": 4, "color": "#E3D8C0", "k": 0.6},
        "sea_pattern": {"kind": "dots", "every": 6, "color": "#5FA3DA", "k": 0.9, "from": 2},
        "shadow": "#1A4F7E", "shadow_near": 0.4, "shadow_far": 0,
        "background": "#3385C6", "relief": 0, "grain": 0,
        "alpha": 240, "saturation": 1.15, "border_darken": 0.0, "border_white": 0.9, "coast_border": True,
    },
}
CONCEPT_CLOSE = (1000, 225, 100, 60, 10)  # the Adriatic and the Balkans, 10 px a tile
CONCEPT_SHEET = (985, 225, 120, 80, 6)  # each concept on the sheet, at the gameplay zoom


def concepts(tb, own, cols, out_dir):
    out_dir = os.path.join(out_dir, "concepts")
    os.makedirs(out_dir, exist_ok=True)
    tiles = []
    for n, st in CONCEPTS.items():
        _, full = render(tb, own, cols, "concept_%d" % n, st)
        bg = st["background"]
        shown(full, bg, PLAY, False).save(os.path.join(out_dir, "concept_%d_play.png" % n))
        shown(full, bg, CONCEPT_CLOSE, False).save(os.path.join(out_dir, "concept_%d_close.png" % n))
        shown(full, bg, None, False).save(os.path.join(out_dir, "concept_%d_world.png" % n))
        tiles.append((st["label"], shown(full, bg, CONCEPT_SHEET, False)))
    pad, head = 14, 40
    tw, th = tiles[0][1].size
    sheet = Image.new("RGB", (pad + 3 * (tw + pad), pad + 2 * (head + th + pad)), "#12161D")
    dr = ImageDraw.Draw(sheet)
    for k, (label, im) in enumerate(tiles):
        x = pad + (k % 3) * (tw + pad)
        y = pad + (k // 3) * (head + th + pad)
        dr.text((x, y + 6), label, fill="#FFFFFF", font=font(22))
        sheet.paste(im, (x, y + head))
    sheet.save(os.path.join(out_dir, "concepts_sheet.png"))
    print("wrote", out_dir, "sheet", sheet.size)


# MapStyle.luau's constants (GRID_FROM_MIN: the sea grid's, gone from the game, kept for the concepts)
SHADOW_MAG = 2
GRID_FROM_MIN = 3

# views: the whole map, and a gameplay crop (x0, y0, w, h in tiles; px a tile) like a player's screen
PLAY = (880, 185, 240, 135, 6)  # western Europe and the Mediterranean
SHEET_CLOSE = (930, 220, 160, 100, 5)


def load_world():
    src = open(os.path.join(ROOT, "src", "shared", "Data", "Maps", "World.luau"), encoding="utf-8").read()
    w = int(re.search(r"width = (\d+)", src).group(1))
    h = int(re.search(r"height = (\d+)", src).group(1))
    b64 = re.search(r'terrain = "([^"]+)"', src).group(1)
    raw = zstandard.ZstdDecompressor().decompress(base64.b64decode(b64), max_output_size=w * h)
    return np.frombuffer(raw, dtype=np.uint8).reshape(h, w)


def ramp_lut(ramp, n):
    """n+1 colours for positions 0..n, linear between the ramp's stops."""
    out = np.zeros((n + 1, 3), dtype=np.float64)
    stops = [(p, np.array(hexrgb(c), dtype=np.float64)) for p, c in ramp]
    for i in range(n + 1):
        if i <= stops[0][0]:
            out[i] = stops[0][1]
            continue
        if i >= stops[-1][0]:
            out[i] = stops[-1][1]
            continue
        for (p0, c0), (p1, c1) in zip(stops, stops[1:]):
            if p0 <= i <= p1:
                t = 0 if p1 == p0 else (i - p0) / (p1 - p0)
                out[i] = c0 + (c1 - c0) * t
                break
    return out


def classic(tb):
    land = tb >= 128
    shore = (tb & 64) != 0
    mag = (tb & 31).astype(np.float64)
    h, w = tb.shape
    img = np.zeros((h, w, 3), dtype=np.float64)
    ocean = np.array([0x47, 0x85, 0xB5], dtype=np.float64)
    m = np.minimum(mag, 10)
    img[:] = ocean - m[..., None]
    img[~land & shore] = 0.7 * ocean + 76.5
    pl = land & ~shore & (mag < 10)
    img[pl] = np.stack([np.full(pl.sum(), 0xBE), 0xDC - 2 * mag[pl], np.full(pl.sum(), 0x8A)], axis=1)
    hi = land & ~shore & (mag >= 10) & (mag < 20)
    img[hi] = np.array([0xDC, 0xCB, 0x9E]) + 2 * (mag[hi] - 10)[:, None]
    mo = land & ~shore & (mag >= 20)
    img[mo] = np.array([0xE6, 0xE6, 0xE6]) + (mag[mo] // 2)[:, None]
    img[land & shore] = np.array([0xCC, 0xCB, 0x9E])
    img[land & (mag == 31)] = np.array([0x3C, 0x3C, 0x3C])
    return np.clip(img, 0, 255)


def grain_field(h, w):
    """MapStyle.luau's per-tile hash: ((x * 73856093) xor (y * 19349663)) mod 7, centred (-3..3) / 3."""
    x = np.arange(w, dtype=np.uint64)[None, :]
    y = np.arange(h, dtype=np.uint64)[:, None]
    v = ((x * np.uint64(73856093)) & np.uint64(0xFFFFFFFF)) ^ ((y * np.uint64(19349663)) & np.uint64(0xFFFFFFFF))
    return ((v % np.uint64(7)).astype(np.float64) - 3.0) / 3.0


def shifted(a, dx, dy, fill):
    """b[y, x] = a[y - dy, x - dx] (`fill` where that is off the map)."""
    h, w = a.shape
    b = np.full_like(a, fill)
    b[max(dy, 0):h + min(dy, 0), max(dx, 0):w + min(dx, 0)] = a[max(-dy, 0):h - max(dy, 0), max(-dx, 0):w - max(dx, 0)]
    return b


def mix(img, m, colour, k):
    img[m] = img[m] + (np.array(hexrgb(colour), dtype=np.float64) - img[m]) * k


def paint(tb, st):
    """(rgb float h x w x 3, alpha h x w): MapStyle.fill."""
    h, w = tb.shape
    if st is None:
        return classic(tb), np.full((h, w), 255.0)
    land = tb >= 128
    water = ~land
    shore = (tb & 64) != 0
    ocean = (tb & 32) != 0
    mag = (tb & 31).astype(np.int64)
    land_lut = ramp_lut(st["land"], 30)
    sea_lut = ramp_lut(st["ocean"], 31)
    for m, c in st.get("rings", []):
        sea_lut[m] = hexrgb(c)
    img = np.zeros((h, w, 3), dtype=np.float64)
    img[water] = sea_lut[np.minimum(mag[water], 31)]
    lake = water & ~ocean
    img[lake] = np.array(hexrgb(st["lake"]), dtype=np.float64)
    img[water & shore] = np.array(hexrgb(st["shore_water"]), dtype=np.float64)
    lm = land & (mag <= 30)
    img[lm] = land_lut[mag[lm]]
    img[land & shore & (mag <= 30)] = np.array(hexrgb(st["sand"]), dtype=np.float64)
    # polar ice (the World map is equirectangular): past POLAR_FROM degrees the ground turns to snow,
    # all of it on high ground, a part of it on the plains (tundra)
    lat = np.abs(90.0 - (np.arange(h, dtype=np.float64) + 0.5) / h * 180.0)[:, None]
    t = np.clip((lat - 58.0) / 9.0, 0, 1) * np.where(mag >= 10, 1.0, 0.45)
    t = np.where(land & (mag <= 30), t, 0.0) * st.get("ice", 1.0)
    snow = np.array(hexrgb(st["snow"]), dtype=np.float64)
    img = img + (snow - img) * t[..., None]
    # relief: the light is in the north-west; a tile higher than its west and north neighbours is lit
    e = np.where(land, np.minimum(mag, 30), 0).astype(np.float64)
    ew = np.roll(e, 1, axis=1)
    ew[:, 0] = e[:, 0]
    en = np.roll(e, 1, axis=0)
    en[0, :] = e[0, :]
    d = np.clip(2 * e - ew - en, -6, 6)
    d[~land] = 0
    img += (d * st["relief"])[..., None]
    img += (grain_field(h, w) * st["grain"])[..., None]
    img[land & (mag == 31)] = np.array(hexrgb(st["background"]), dtype=np.float64)
    img = np.clip(img, 0, 255)
    # tile patterns (concepts; each a pure function of x, y and the tile byte, so the game's painter
    # can draw it once at load like the rings and the grid)
    yy, xx = np.mgrid[0:h, 0:w]
    sp_ = st.get("sea_pattern")
    if sp_:
        e = sp_.get("every", 2)
        if sp_["kind"] == "checker":
            on = ((xx // e) + (yy // e)) % 2 == 1
        elif sp_["kind"] == "dots":  # a staggered dot every `every` tiles
            half = e // 2
            on = ((xx % e == 0) & (yy % e == 0)) | (((xx + half) % e == 0) & ((yy + half) % e == 0))
        elif sp_["kind"] == "hatch":  # diagonal lines, one tile wide
            on = (xx + yy) % e == 0
        else:  # "waves": short dashes in rows
            on = (yy % e == 0) & (((xx + (yy // e) * 3) % (2 * e)) < e)
        mix(img, on & water & ocean & (mag >= sp_.get("from", 0)), sp_["color"], sp_.get("k", 1.0))
    sd = st.get("shore_dither")
    if sd:  # near-shore water: every other tile in the band colour (a dithered shallow band)
        band_ = water & ocean & ~shore & (mag >= 1) & (mag <= sd["mag"])
        mix(img, band_ & ((xx + yy) % 2 == 0), sd["color"], sd.get("k", 1.0))
    lp = st.get("land_pattern")
    if lp:
        lm2 = land & (mag <= 30) & ~shore
        e = lp.get("every", 3)
        if lp["kind"] == "grain":
            img[lm2] += (grain_field(h, w)[lm2] * lp["k"])[:, None]
        else:
            if lp["kind"] == "scan":
                on = yy % e == 0
            elif lp["kind"] == "tiles":  # board squares
                on = ((xx // e) + (yy // e)) % 2 == 1
            else:  # "dots"
                on = (xx % e == 0) & (yy % e == 0)
            mix(img, on & lm2, lp["color"], lp["k"])
        img = np.clip(img, 0, 255)
    # the shadow: water with land one tile north of it, else two
    if st.get("shadow_near", 0) > 0 or st.get("shadow_far", 0) > 0:
        cand = water & (mag <= SHADOW_MAG)
        l1 = shifted(land, 0, 1, False)
        l2 = shifted(land, 0, 2, False)
        mix(img, cand & l1, st["shadow"], st["shadow_near"])
        mix(img, cand & ~l1 & l2, st["shadow"], st["shadow_far"])
    # the soft coast: a coast tile's alpha by its land neighbours (of 8; off the map counts as land)
    alpha = np.full((h, w), 255.0)
    if st.get("soft_coast", 0) > 0:
        n8 = sum(shifted(land, dx, dy, True).astype(np.int64) for dx in (-1, 0, 1) for dy in (-1, 0, 1) if dx or dy)
        cov = np.clip(0.5 + ((n8 + 1) / 9.0 - 0.5) * st["soft_coast"], st.get("soft_min", 0.5), 1.0)
        a = np.floor(cov * 255 + 0.5)
        alpha = np.where(land & shore & (mag <= 30), a, 255.0)
    # the grid on the open sea
    g = st.get("grid")
    if g:
        nx = max(1, int(math.floor(w / g["every"] + 0.5)))
        ny = max(1, int(math.floor(h / g["every"] + 0.5)))
        gx = np.zeros(w, bool)
        gy = np.zeros(h, bool)
        for k in range(1, nx):
            gx[(k * w) // nx] = True
        for k in range(1, ny):
            gy[(k * h) // ny] = True
        on = (gx[None, :] | gy[:, None]) & water & ocean & (mag >= max(g["from"], GRID_FROM_MIN))
        mix(img, on, g["color"], g["k"])
    return img, alpha


NATIONS = [  # (x, y, radius, colour): made-up, when there is no match dump
    (1010, 330, 62, "#E5484D"), (1090, 470, 70, "#3E63DD"), (960, 520, 48, "#F5A524"),
    (1230, 300, 80, "#8E4EC6"), (1420, 360, 66, "#30A46C"), (560, 330, 74, "#E93D82"),
    (640, 620, 60, "#12A594"), (1560, 250, 58, "#FFC53D"), (1080, 230, 44, "#0091FF"),
]


def owners(tb):
    """(owner id per tile, {id: (r, g, b)}): the match dump, or the made-up nations."""
    h, w = tb.shape
    path = os.path.join(DUMP, "owner.bin")
    if os.path.exists(path) and os.path.getsize(path) == h * w * 4:
        own = np.frombuffer(open(path, "rb").read(), dtype="<i4").reshape(h, w)
        cols = {}
        for line in open(os.path.join(DUMP, "owners.txt"), encoding="utf-8"):
            i, r, g, b, _n = map(int, line.split())
            cols[i] = (r, g, b)
        return own, cols
    land = (tb >= 128) & ((tb & 31) != 31)
    yy, xx = np.mgrid[0:h, 0:w]
    own = np.zeros((h, w), dtype=np.int32)
    cols = {}
    for k, (cx, cy, r, c) in enumerate(NATIONS, start=1):
        ang = np.arctan2(yy - cy, xx - cx)
        wob = 1 + 0.18 * np.sin(ang * 5 + k) + 0.1 * np.sin(ang * 11 + 2 * k)
        m = ((xx - cx) ** 2 + (yy - cy) ** 2) < (r * wob) ** 2
        own[m & land & (own == 0)] = k
        cols[k] = hexrgb(c)
    return own, cols


def hsl_darken(rgb, amount):
    r, g, b = [c / 255 for c in rgb]
    hh, l, s = colorsys.rgb_to_hls(r, g, b)
    r, g, b = colorsys.hls_to_rgb(hh, max(0.0, min(1.0, l - amount)), s)
    return np.array([r * 255, g * 255, b * 255])


def add_territory(img, alpha, tb, st, own, cols):
    """MapSurface: the owner's colour at the style's alpha over the terrain, an opaque darker border
    (a 4-neighbour of another owner or off the map; without coast_border, water is no other owner);
    a blend keeps the terrain's alpha."""
    a = (st["alpha"] if st else 150) / 255.0
    sat = st["saturation"] if st else 0.85
    bd = st["border_darken"] if st else 0.125
    coast_border = True if st is None else st.get("coast_border", True)
    land = tb >= 128
    pad = np.pad(own, 1, constant_values=-1)
    lpad = np.pad(land, 1, constant_values=True)
    border = np.zeros(own.shape, bool)
    for sy, sx in ((slice(1, -1), slice(0, -2)), (slice(1, -1), slice(2, None)), (slice(0, -2), slice(1, -1)), (slice(2, None), slice(1, -1))):
        nb = pad[sy, sx]
        d = nb != own
        if not coast_border:
            d &= ~((nb == 0) & ~lpad[sy, sx])
        border |= d
    fill = np.zeros((max(cols) + 1 if cols else 1, 3))
    bcol = np.zeros_like(fill)
    for i, c in cols.items():
        c = np.array(c, dtype=np.float64)
        luma = c @ np.array([0.299, 0.587, 0.114])
        fill[i] = luma + (c - luma) * sat
        bcol[i] = hsl_darken(np.clip(c, 0, 255), bd)
        if st and st.get("border_white"):  # a light border: the owner's colour mixed toward white
            bcol[i] = bcol[i] + (255.0 - bcol[i]) * st["border_white"]
    out = img.copy()
    out_a = alpha.copy()
    m = (own > 0) & (own < len(fill))
    out[m] = img[m] * (1 - a) + fill[own[m]] * a
    mb = m & border
    out[mb] = bcol[own[mb]]
    out_a[mb] = 255
    return np.clip(out, 0, 255), out_a


def rgba8(img, alpha):
    """The image the game uploads (RGBA8, rounded as MapStyle / MapSurface round)."""
    return np.dstack([np.floor(img + 0.5), alpha]).clip(0, 255).astype(np.uint8)


def shown(rgba, bg, view, smooth):
    """A view (x0, y0, w, h, px a tile; None: the whole map, a pixel a tile) as the screen shows it:
    upscaled bilinear (smooth) or nearest, the alpha over the backdrop colour."""
    if view is None:
        crop, s = rgba, 1
    else:
        x0, y0, w, h, s = view
        crop = rgba[y0:y0 + h, x0:x0 + w]
    im = Image.fromarray(crop, "RGBA")
    if s != 1:
        im = im.resize((crop.shape[1] * s, crop.shape[0] * s), Image.BILINEAR if smooth else Image.NEAREST)
    arr = np.asarray(im).astype(np.float64)
    k = arr[..., 3:4] / 255.0
    out = arr[..., :3] * k + np.array(hexrgb(bg), dtype=np.float64) * (1 - k)
    return Image.fromarray(np.floor(out + 0.5).clip(0, 255).astype(np.uint8))


def font(size):
    for f in ("C:/Windows/Fonts/segoeuib.ttf", "C:/Windows/Fonts/arialbd.ttf"):
        if os.path.exists(f):
            return ImageFont.truetype(f, size)
    return ImageFont.load_default()


def render(tb, own, cols, name, st):
    base, alpha = paint(tb, st)
    img, a = add_territory(base, alpha, tb, st, own, cols)
    return rgba8(base, alpha), rgba8(img, a)


def check(tb, own, cols):
    """This painter against the game's (surface_dump.luau paint <style>)."""
    bad = 0
    for name, st in STYLES.items():
        path = os.path.join(DUMP, name + ".rgba")
        if st is None or not os.path.exists(path):
            continue
        _, ours = render(tb, own, cols, name, st)
        game = np.frombuffer(open(path, "rb").read(), dtype=np.uint8).reshape(ours.shape)
        diff = np.abs(ours.astype(np.int64) - game.astype(np.int64)).max(axis=2)
        far = (diff > 2).mean()
        print("%-6s max channel diff %3d, tiles off by more than 2: %.4f%%" % (name, diff.max(), far * 100))
        bad += far > 0.0001
    return bad


def main():
    tb = load_world()
    own, cols = owners(tb)
    if "--check" in sys.argv:
        sys.exit(1 if check(tb, own, cols) else 0)
    args = [a for a in sys.argv[1:] if not a.startswith("--")]
    out_dir = args[0] if args else os.path.join(ROOT, "build", "map_styles")
    if "--concepts" in sys.argv:
        concepts(tb, own, cols, out_dir)
        return
    os.makedirs(out_dir, exist_ok=True)
    rows = []
    for name, st in STYLES.items():
        terrain, full = render(tb, own, cols, name, st)
        bg = st["background"] if st else "#3C3C3C"
        smooth = bool(st and st.get("smooth"))
        shown(terrain, bg, None, False).save(os.path.join(out_dir, name + "_terrain.png"))
        shown(full, bg, None, False).save(os.path.join(out_dir, name + ".png"))
        shown(full, bg, PLAY, smooth).save(os.path.join(out_dir, name + "_play.png"))
        world = shown(full, bg, None, False).resize((1000, 500), Image.LANCZOS)
        close = shown(full, bg, SHEET_CLOSE, smooth)
        rows.append((name, st["label"] if st else "CLASSIC: RoWorld's own look", world, close))
    pad, head = 16, 44
    w = pad + 1000 + pad + rows[0][3].width + pad
    hrow = head + 510
    sheet = Image.new("RGB", (w, pad + hrow * len(rows)), "#12161D")
    dr = ImageDraw.Draw(sheet)
    for i, (name, label, world, close) in enumerate(rows):
        y = pad + i * hrow
        dr.text((pad, y + 4), "%d  %s" % (i, label), fill="#FFFFFF", font=font(28))
        sheet.paste(world, (pad, y + head))
        sheet.paste(close, (pad + 1000 + pad, y + head))
    sheet.save(os.path.join(out_dir, "sheet.png"))
    print("wrote", out_dir, "sheet", sheet.size, "territory:", "match dump" if os.path.exists(os.path.join(DUMP, "owner.bin")) else "made-up nations")


if __name__ == "__main__":
    main()
