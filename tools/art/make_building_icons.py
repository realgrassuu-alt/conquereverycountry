#!/usr/bin/env python3
"""Map and interface art for the structure kinds (2026-12-03, ours). Re-runnable; draws everything
from code, in the style of tools/assets/make_map_sprites.py (its constants and helpers are imported).

The owner (2026-12-03): "make it so each building has its own shape like barracks hexagon etc." and
the new plates must be the size of the others with the same dark rim. So every one of the 11 kinds
(Defs.S_*) gets a plate of its own shape:

  City squircle, Port disc, Factory cog, Defense Post shield, SAM dome, Silo bullet, Artillery
  diamond, Airfield runway (the old shapes, drawn by make_map_sprites.plate_mask), Railgun a slanted
  slab (was the hexagon), Barracks the hexagon, Bank a house front with a 45 degree roof.

  assets/map_sprites/extra.png   ONE image for the map: COLS columns x 3 rows of PLATE px. Kind k's
                                 plate at column k % COLS, row k // COLS, in ONE image (fill white to
                                 grey, rim grey RIM_GREY: one tint gives both, like plates_one.png);
                                 row 2 the white glyphs with their soft shadow (like glyphs.png) of the
                                 kinds the old glyph atlas lacks (GLYPH_KINDS: Barracks, Bank).
                                 Map/StructureLayer reads it through Assets/MapSprites.extra.
  assets/map_sprites/ui/<key>.png  white UI_PX masks of the new glyphs for the build bar and the menus
                                 (Assets/MapSprites.ui.<key>, UITheme.icon names "barracks", "bank").
  build/extra_sprites_sheet.png  contact sheet: every plate with its glyph, tinted in team colours at
                                 the sizes the map draws them, and the UI masks.

Glyphs (redrawn 2026-12-04 to read at the build bar's 24 px, parts as thick as the old set's): Barracks
an army tent with a star on its front and a pennant on its pole, Bank a temple front of three columns
with a coin in its roof. No text, letters, numbers or "$" in any pixel (upload rule).

  --stage   also copy the PNGs to the upload staging folder and write its manifest
            (C:/Users/PC/Desktop/car-empire/_mcp_uploads/conquer/agentB/, manifest.json + MANIFEST.md).
            Nothing is uploaded here: the lead uploads (the owner OKed it). Once uploaded, each id goes in ONE line of
            src/shared/Assets/MapSprites.luau (extra.id, ui.barracks, ui.bank).

Usage: PYTHONUTF8=1 ../plague-roworld/.venv/Scripts/python.exe tools/art/make_building_icons.py [--stage]
"""
import argparse
import json
import math
import os
import shutil
import sys

import numpy as np
from PIL import Image, ImageDraw, ImageFilter
from scipy import ndimage

ROOT = os.path.dirname(os.path.dirname(os.path.dirname(os.path.abspath(__file__))))
sys.path.insert(0, os.path.join(ROOT, "tools", "assets"))
import make_map_sprites as M  # noqa: E402  (the existing sprites' style: sizes, rim, shading, shadow)

OUT = M.OUT
STAGE = "C:/Users/PC/Desktop/car-empire/_mcp_uploads/conquer/agentB"

#: the structure kinds, Defs.S_* order (0-based), and the plate atlas' columns
KINDS = ["city", "port", "factory", "defense", "sam", "silo", "artillery", "airfield", "railgun", "barracks", "bank"]
COLS = 6
#: the kinds whose glyph is in this atlas (row 2, in this order): the old glyph atlas has the rest
GLYPH_KINDS = ["barracks", "bank"]
TITLES = {"barracks": "Barracks", "bank": "Bank"}
#: plate size (x StructureLayer.ICON_SIZE) and the share of it the glyph spans, per kind (Defs order),
#: as Assets/MapSprites reads them: the old kinds keep theirs (Railgun's slab is drawn for 1.25 like
#: its hexagon was), Barracks the hexagon's, Bank close to the shield's
SHAPE_SCALE = list(M.SHAPE_SCALE) + [1.25, 1.15]
ICON_FILL = list(M.ICON_FILL) + [0.82, 0.8]
#: the new glyphs' box in their cell and their nudge down (share of the cell): the house's roof
#: takes room at the top
GLYPH_BOX = {"barracks": 0.84, "bank": 0.84}
GLYPH_DY = {"barracks": 0.0, "bank": 0.06}


# ---------------------------------------------------------------------------------------------------
# Plates
# ---------------------------------------------------------------------------------------------------

def plate_mask(k, size):
    """Kind k's plate shape on a size x size grid (bool), centred, reaching REACH of the cell."""
    c = size / 2
    R = M.REACH * size

    def P(pts):
        return [(c + x * R, c + y * R) for x, y in pts]

    key = KINDS[k]
    if key == "railgun":  # a slanted slab, leaning like its barrel
        pts = [(-0.7, -0.8), (1.0, -0.8), (0.7, 0.8), (-1.0, 0.8)]
        return M._round(M._poly_mask(size, P(pts)), 0.12 * R)
    if key == "barracks":  # the hexagon (the old Railgun plate)
        return M.plate_mask(8, size)
    if key == "bank":  # a house front: a square body under a 45 degree roof
        w = 0.89
        pts = [(-w, 0.93), (w, 0.93), (w, -1.0 + w), (0.0, -1.0), (-w, -1.0 + w)]
        return M._round(M._poly_mask(size, P(pts)), 0.08 * R)
    return M.plate_mask(k, size)


def plate_one(k):
    """Kind k's plate as ONE image (make_map_sprites.make_plates' plates_one cell): RGBA, PLATE px."""
    size = M.PLATE * M.SS
    whole = plate_mask(k, size)
    border = M.RIM / SHAPE_SCALE[k] * size
    inset = ndimage.distance_transform_edt(whole) > border

    def down(m):
        im = Image.fromarray((m * 255).astype(np.uint8), "L").resize((M.PLATE, M.PLATE), Image.BOX)
        return np.asarray(im).astype(np.float64) / 255.0

    rim, fill = down(whole), down(inset)
    ys = np.nonzero(inset.any(axis=1))[0]
    top, bot = ys.min() / M.SS, ys.max() / M.SS
    y = (np.arange(M.PLATE) + 0.5)[:, None] * np.ones((1, M.PLATE))
    t = np.clip((y - top) / max(1.0, bot - top), 0, 1)
    shade = 1.0 - (1.0 - M.FILL_BOTTOM) * t ** 1.4
    a = fill + rim * (1 - fill)
    level = np.where(a > 0, (shade * fill + M.RIM_GREY * rim * (1 - fill)) / np.maximum(a, 1e-6), 0)
    return M.rgba(level, a)


# ---------------------------------------------------------------------------------------------------
# Glyphs: white silhouettes drawn in a -1..1 box, supersampled
# ---------------------------------------------------------------------------------------------------

class Pen:
    """Draws on a big L canvas in -1..1 units; `cut` draws in black (holes)."""

    def __init__(self, size):
        self.size = size
        self.im = Image.new("L", (size, size), 0)
        self.d = ImageDraw.Draw(self.im)

    def p(self, x, y):
        return ((x + 1) / 2 * self.size, (y + 1) / 2 * self.size)

    def poly(self, pts, cut=False):
        self.d.polygon([self.p(x, y) for x, y in pts], fill=0 if cut else 255)

    def rect(self, x0, y0, x1, y1, cut=False, r=0.0):
        a, b = self.p(x0, y0), self.p(x1, y1)
        if r > 0:
            self.d.rounded_rectangle([a, b], radius=r / 2 * self.size, fill=0 if cut else 255)
        else:
            self.d.rectangle([a, b], fill=0 if cut else 255)

    def ellipse(self, cx, cy, rx, ry, cut=False):
        a, b = self.p(cx - rx, cy - ry), self.p(cx + rx, cy + ry)
        self.d.ellipse([a, b], fill=0 if cut else 255)

    def star(self, cx, cy, r, cut=False, inner=0.42):
        pts = []
        for i in range(10):
            a = -math.pi / 2 + i * math.pi / 5
            rr = r if i % 2 == 0 else r * inner
            pts.append((cx + math.cos(a) * rr, cy + math.sin(a) * rr))
        self.poly(pts, cut)

    def mask(self):
        return np.asarray(self.im).astype(np.float64) / 255.0


#: the glyphs' parts in -1..1 units (2 units = the icon's height, about 110 px of the 128 px UI mask):
#: the old set's parts are 12-24 px thick with gaps of 8-10 px, so no part here is thinner than about
#: 0.13 (7 px, the flagpole) and most are over 0.3; the cut-outs are big and few (they must still read
#: at the build bar's 24 px)


def draw_barracks(pen):
    """An army tent with a star on its front, its door open, on a strip of ground, and a pennant on a
    pole from its peak. (2026-12-04 redraw for "make barracks and bank icons better": the first, a
    Quonset hut with a door, portholes and a flag, was too fine to read at 24 px; a helmet over
    crossed rifles was tried and read as a bug at that size.)"""
    pen.poly([(0.0, -0.6), (0.9, 0.8), (-0.9, 0.8)])
    pen.rect(-0.94, 0.76, 0.94, 0.99, r=0.05)
    pen.poly([(0.0, 0.22), (0.3, 0.8), (-0.3, 0.8)], cut=True)
    pen.star(0.0, -0.1, 0.22, cut=True, inner=0.45)
    pen.rect(-0.065, -1.0, 0.065, -0.5)
    pen.poly([(0.065, -1.0), (0.7, -0.86), (0.065, -0.66)])


def draw_bank(pen):
    """A bank: a temple front, its roof with a round coin in it, three thick columns, a stepped base
    (the shapes of the classic bank sign, as thick as the old set's; the first had four thin columns
    with caps and a ring-and-dot coin, mush at 24 px)."""
    # the roof (pediment) and the beam, one piece; the coin in it
    pen.poly([(0.0, -1.0), (0.94, -0.54), (0.94, -0.34), (-0.94, -0.34), (-0.94, -0.54)])
    pen.ellipse(0.0, -0.58, 0.13, 0.13, cut=True)
    # three columns
    for cx in (-0.62, 0.0, 0.62):
        pen.rect(cx - 0.16, -0.34 + 0.16, cx + 0.16, 0.5)
    # the base: two steps
    pen.rect(-0.86, 0.64, 0.86, 0.82)
    pen.rect(-0.98, 0.8, 0.98, 1.0, r=0.04)


DRAW = {"barracks": draw_barracks, "bank": draw_bank}


def glyph_alpha(key, px):
    """The glyph's alpha (0..1) at `px` x `px`: drawn at 8x, cropped to what it covers, fitted to the
    cell's GLYPH_BOX share and nudged by GLYPH_DY (like make_map_sprites.fit)."""
    big = px * 8
    pen = Pen(big)
    DRAW[key](pen)
    a = pen.mask()
    ys, xs = np.nonzero(a > 0.02)
    a = a[ys.min():ys.max() + 1, xs.min():xs.max() + 1]
    rgb = np.ones(a.shape + (3,)) * 255
    return M.fit(rgb, a, GLYPH_BOX[key] * big, big, GLYPH_DY[key]).resize((px, px), Image.LANCZOS)


def glyph_cell(key, px):
    """White glyph over its soft shadow (make_map_sprites.make_glyphs), RGBA px x px."""
    g = glyph_alpha(key, px)
    a = np.asarray(g.getchannel("A")).astype(np.float64) / 255
    blur = M.SHADOW_BLUR * px / M.GLYPH
    sh = Image.fromarray((a * 255).astype(np.uint8), "L").filter(ImageFilter.GaussianBlur(blur))
    sh = np.asarray(sh).astype(np.float64) / 255 * M.SHADOW_A
    dy = round(M.SHADOW_DY * px)
    sh = np.vstack([np.zeros((dy, px)), sh[:px - dy]])
    out_a = a + sh * (1 - a)
    level = np.where(out_a > 0, a / np.maximum(out_a, 1e-6), 0)
    return M.rgba(level, out_a)


def ui_mask(key):
    """The interface mask: the glyph alone, white, UI_BOX of UI_PX (no shadow: it is tinted)."""
    big = M.UI_PX * 8
    pen = Pen(big)
    DRAW[key](pen)
    a = pen.mask()
    ys, xs = np.nonzero(a > 0.02)
    a = a[ys.min():ys.max() + 1, xs.min():xs.max() + 1]
    rgb = np.ones(a.shape + (3,)) * 255
    return M.fit(rgb, a, M.UI_BOX * big, big).resize((M.UI_PX, M.UI_PX), Image.LANCZOS)


# ---------------------------------------------------------------------------------------------------
# Out
# ---------------------------------------------------------------------------------------------------

def make_extra():
    P = M.PLATE
    rows = (len(KINDS) + COLS - 1) // COLS
    atlas = Image.new("RGBA", (P * COLS, P * (rows + 1)), (255, 255, 255, 0))
    for k in range(len(KINDS)):
        atlas.paste(plate_one(k), ((k % COLS) * P, (k // COLS) * P))
    for i, key in enumerate(GLYPH_KINDS):
        atlas.paste(glyph_cell(key, P), (i * P, rows * P))
    path = os.path.join(OUT, "extra.png")
    atlas.save(path)
    ui = {}
    os.makedirs(os.path.join(OUT, "ui"), exist_ok=True)
    for key in GLYPH_KINDS:
        p = os.path.join(OUT, "ui", key + ".png")
        ui_mask(key).save(p)
        ui[key] = p
    return path, ui


def make_sheet(extra_path):
    """Every kind's plate with its glyph, tinted like the map does, and the UI masks on the bar's glass."""
    old_glyphs = Image.open(os.path.join(OUT, "glyphs.png")).convert("RGBA")
    extra = Image.open(extra_path).convert("RGBA")
    P, G = M.PLATE, M.GLYPH
    rows = (len(KINDS) + COLS - 1) // COLS
    entries = []
    for k, key in enumerate(KINDS):
        x, y = (k % COLS) * P, (k // COLS) * P
        plate = extra.crop((x, y, x + P, y + P))
        if key in GLYPH_KINDS:
            i = GLYPH_KINDS.index(key)
            glyph = extra.crop((i * P, rows * P, (i + 1) * P, (rows + 1) * P))
        else:
            glyph = old_glyphs.crop((k * G, 0, (k + 1) * G, G))
        entries.append((plate, glyph, SHAPE_SCALE[k], ICON_FILL[k]))
    sizes = [22, 34, 60, 96]
    W = 40 + len(entries) * 110
    H = 40 + len(sizes) * 120 + 170
    sheet = Image.new("RGBA", (W, H), M.LAND + (255,))
    d = ImageDraw.Draw(sheet)
    y = 20
    for si, base in enumerate(sizes):
        team = M.TEAMS[si % len(M.TEAMS)]
        d.rectangle([0, y - 10, W, y + 110], fill=M.hsv_scale(team, 0.9) if si % 2 else M.LAND)
        for k, (plate, glyph, scale, fill) in enumerate(entries):
            col = M.TEAMS[(k + si) % len(M.TEAMS)]
            px = round(base * scale)
            p = M.tint(plate.resize((px, px), Image.LANCZOS), M.hsv_scale(col, M.FILL_V))
            cx, cy = 40 + k * 110 + 40, y + 50
            sheet.alpha_composite(p, (cx - px // 2, cy - px // 2))
            g = max(1, round(fill / scale * px))
            gi = glyph.resize((g, g), Image.LANCZOS)
            sheet.alpha_composite(gi, (cx - g // 2, cy - g // 2))
        y += 120
    # the interface masks on the command bar's glass (UITheme GLASS-like blue)
    d.rectangle([0, y, W, H], fill=(14, 40, 66))
    keys = M.UI_KINDS + GLYPH_KINDS
    for i, key in enumerate(keys):
        m = Image.open(os.path.join(OUT, "ui", key + ".png")).convert("RGBA")
        for j, s_ in enumerate((96, 40)):
            c = m.resize((s_, s_), Image.LANCZOS)
            x = 20 + i * (W - 40) // len(keys)
            sheet.alpha_composite(c, (x, y + 10 + j * 104))
    os.makedirs(os.path.join(ROOT, "build"), exist_ok=True)
    p = os.path.join(ROOT, "build", "extra_sprites_sheet.png")
    sheet.save(p)
    return p


def stage(extra_path, ui):
    """Copies the PNGs to the upload staging folder with a manifest (nothing is uploaded here)."""
    os.makedirs(STAGE, exist_ok=True)
    old = os.path.join(STAGE, "map_extra_atlas.png")  # (the first, Barracks + Bank only, atlas)
    if os.path.exists(old):
        os.remove(old)
    w, h = Image.open(extra_path).size
    items = [{
        "file": "map_plates_atlas.png",
        "source": os.path.relpath(extra_path, ROOT).replace("\\", "/"),
        "what": f"Map atlas, {w} x {h} px: the plate of each of the 11 structure kinds in its own shape "
                f"({COLS} columns x 2 rows of 112 px, Defs order; grey, tinted with the owner's colour in game) "
                "and in row 3 the white glyphs of the Barracks and the Bank",
        "id_goes_in": "src/shared/Assets/MapSprites.luau: extra.id (one line)",
    }]
    for key in GLYPH_KINDS:
        items.append({
            "file": f"ui_{key}.png",
            "source": os.path.relpath(ui[key], ROOT).replace("\\", "/"),
            "what": f"Build bar / menu icon for the {TITLES[key]}: white 128 px mask, tinted in game",
            "id_goes_in": f"src/shared/Assets/MapSprites.luau: ui.{key} (one line; replaces the stand-in id)",
        })
    for it in items:
        shutil.copyfile(os.path.join(ROOT, it["source"]), os.path.join(STAGE, it["file"]))
    with open(os.path.join(STAGE, "manifest.json"), "w", encoding="utf-8") as f:
        json.dump({"made_by": "tools/art/make_building_icons.py", "uploaded": False, "items": items}, f, indent=2)
    lines = ["# Conquer Every Country: building art waiting for upload (agent B, 2026-12-03; icons redrawn 2026-12-04)", "",
             "Not uploaded. Made by `tools/art/make_building_icons.py` (re-run it to rebuild). Glyphs: Barracks = an army",
             "tent with a star and a pennant, Bank = a temple front, three columns, a round coin in the roof.",
             "Pixels: white silhouettes and grey plates only; no text, letters, numbers, URLs, logos or blood.",
             "Until extra.id is filled the map draws the old plates (Railgun the hexagon), the Barracks on the",
             "old hexagon, the Bank as a house of Roblox frames, both with the troops / gold icon as glyph;",
             "the build bar shows the troops / gold icons until ui.barracks / ui.bank are filled.", "",
             "| File | What | Where its id goes |", "| --- | --- | --- |"]
    for it in items:
        lines.append(f"| {it['file']} | {it['what']} | {it['id_goes_in']} |")
    with open(os.path.join(STAGE, "MANIFEST.md"), "w", encoding="utf-8") as f:
        f.write("\n".join(lines) + "\n")
    return STAGE


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("--stage", action="store_true")
    args = ap.parse_args()
    extra_path, ui = make_extra()
    print("wrote", os.path.relpath(extra_path, ROOT), *(os.path.relpath(p, ROOT) for p in ui.values()))
    print(make_sheet(extra_path))
    if args.stage:
        print("staged in", stage(extra_path, ui))


if __name__ == "__main__":
    main()
