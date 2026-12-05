#!/usr/bin/env python3
"""Pixel-art sprites for the land round a structure (Map/StructureDecor), ours, 2026-12-04.

The coordinator's Studio look at the first (frames only) pass: "everything is too small to read at normal
zoom ... houses / little factories ... read as debris ... no soldiers are visible". So the decor is drawn
with small crisp sprites in the map's pixel style (the map is crisp pixels again: the owner, 2026-12-04,
"why is stuff blrured now unblur it"): a dark 1 px outline round everything so it reads on any territory
colour, no rotation, drawn at PX_PER_TILE pixels a full-size tile (normal play zoom is about 7.4 GUI px a
tile, so they show near 1:1; nearer, ResampleMode Pixelated keeps the pixels square).

Two kinds of sprite:
  tint   drawn in white and greys with a black outline: the layer tints it with the owner's colour
         (ImageColor3; white = the colour, grey = darker, black stays black): soldiers, the flag, the tower.
  colour drawn in its own colours (ImageColor3 white): houses, factories, tents, boats, coins, ...

Outputs:
  assets/decor_sprites/atlas.png          the atlas (one image, packed, 2 px apart)
  src/client/Map/StructureDecorSprites.luau  GENERATED: the cells (x, y, w, h, tint) and the `id` line, which
                                          is kept when this runs again (fill it after the upload)
  build/decor_sprites_sheet.png           a contact sheet: every sprite at 6x, the tint ones in 3 colours
  --stage  copies the atlas to C:/Users/PC/Desktop/car-empire/_mcp_uploads/conquer/F/ with manifest.json +
           MANIFEST.md. Nothing is uploaded here: the owner OKs uploads (COMMON.md). Until the id is filled
           the layer draws each sprite as a few outlined Frames (StructureDecorPlan.FALLBACK).

No text, letters, numbers, logos or blood in any pixel (upload rule).
The sizes must match StructureDecorPlan.SPRITES (tests/structure_decor.luau checks both).

Usage: PYTHONUTF8=1 ../plague-roworld/.venv/Scripts/python.exe tools/art/make_decor_sprites.py [--stage]
"""
import argparse
import json
import os
import re
import shutil

from PIL import Image, ImageDraw

ROOT = os.path.dirname(os.path.dirname(os.path.dirname(os.path.abspath(__file__))))
ATLAS = os.path.join(ROOT, "assets", "decor_sprites", "atlas.png")
MODULE = os.path.join(ROOT, "src", "client", "Map", "StructureDecorSprites.luau")
SHEET = os.path.join(ROOT, "build", "decor_sprites_sheet.png")
STAGE = "C:/Users/PC/Desktop/car-empire/_mcp_uploads/conquer/F"
PX_PER_TILE = 7
ATLAS_W = 128
PAD = 2

K = (24, 22, 28, 255)  # the outline
CLEAR = (0, 0, 0, 0)


def g(v, a=255):
    return (v, v, v, a)


# greys of the tint sprites (white = the owner's colour once tinted)
G1, G2, G3, G4, G5 = g(255), g(215), g(165), g(115), g(75)

C = {
    # houses
    "roof_r": (200, 74, 54, 255), "roof_r2": (150, 52, 40, 255),
    "roof_b": (82, 112, 152, 255), "roof_b2": (58, 80, 114, 255),
    "roof_o": (190, 120, 62, 255), "roof_o2": (142, 86, 44, 255),
    "wall": (242, 230, 204, 255), "wall2": (206, 190, 160, 255),
    "door": (112, 72, 42, 255), "glass": (150, 204, 232, 255), "glass2": (96, 148, 190, 255),
    # factory
    "brick": (172, 82, 60, 255), "brick2": (132, 60, 46, 255),
    "steel": (172, 178, 188, 255), "steel2": (122, 128, 138, 255), "steel3": (222, 228, 234, 255),
    "dark": (44, 44, 48, 255),
    # nature, army
    "leaf": (70, 142, 70, 255), "leaf2": (42, 102, 52, 255), "leaf3": (124, 184, 92, 255), "trunk": (110, 76, 46, 255),
    "olive": (122, 132, 82, 255), "olive2": (88, 96, 58, 255), "olive3": (158, 168, 108, 255),
    # wood, sea, gold
    "plank": (198, 148, 94, 255), "plank2": (142, 98, 60, 255),
    "hull": (246, 246, 246, 255), "hull2": (200, 206, 214, 255), "red": (210, 62, 52, 255),
    "gold": (255, 204, 64, 255), "gold2": (200, 140, 30, 255), "gold3": (255, 238, 150, 255),
    # military
    "conc": (178, 180, 182, 255), "conc2": (140, 142, 146, 255),
    "haz": (242, 202, 42, 255), "missile": (242, 242, 242, 255),
    "sand": (214, 194, 142, 255), "sand2": (172, 152, 106, 255),
    "crane": (242, 192, 42, 255), "crane2": (182, 132, 22, 255),
    "cyan": (120, 232, 255, 255), "cyan2": (220, 250, 255, 255),
    # smoke (soft, no black outline)
    "smoke": (236, 236, 236, 230), "smoke2": (206, 206, 210, 220), "smoke3": (255, 255, 255, 240),
}


def canvas(w, h):
    return Image.new("RGBA", (w, h), CLEAR)


def outline(img, col=K):
    """A 1 px outline (4-neighbour) round every opaque pixel, on the clear pixels next to it."""
    w, h = img.size
    px = img.load()
    solid = [[px[x, y][3] > 0 for x in range(w)] for y in range(h)]
    for y in range(h):
        for x in range(w):
            if solid[y][x]:
                continue
            for dx, dy in ((1, 0), (-1, 0), (0, 1), (0, -1)):
                nx, ny = x + dx, y + dy
                if 0 <= nx < w and 0 <= ny < h and solid[ny][nx]:
                    px[x, y] = col
                    break
    return img


def rect(d, x0, y0, x1, y1, col):
    d.rectangle([x0, y0, x1, y1], fill=col)


def ascii_art(rows, pal):
    h, w = len(rows), len(rows[0])
    img = canvas(w, h)
    px = img.load()
    for y, row in enumerate(rows):
        assert len(row) == w, (row, w)
        for x, ch in enumerate(row):
            if ch != ".":
                px[x, y] = pal[ch]
    return img


# ---------------------------------------------------------------------------------------------------
# The sprites
# ---------------------------------------------------------------------------------------------------

SOLDIER_TOP = [
    "..KKKK..",
    ".K4444K.",
    "K444444K",
    ".K2222K.",
    "KK1111KK",
    "K111111K",
    "K111111K",
    "KK5555KK",
    ".K3333K.",
]
SOLDIER_LEGS = {
    "s": [".K3KK3K.", ".K3KK3K.", ".KK..KK."],
    "a": [".K3KK3K.", ".K3K.KK.", ".KK....."],
    "b": [".K3KK3K.", ".KK.K3K.", ".....KK."],
}
SOLDIER_PAL = {"K": K, "1": G1, "2": G2, "3": G3, "4": G4, "5": G5}


def soldier(pose):
    return ascii_art(SOLDIER_TOP + SOLDIER_LEGS[pose], SOLDIER_PAL)


def tent():
    img = canvas(16, 12)
    d = ImageDraw.Draw(img)
    d.polygon([(1, 10), (7, 1), (7, 10)], fill=C["olive3"])
    d.polygon([(8, 1), (14, 10), (8, 10)], fill=C["olive"])
    d.polygon([(6, 10), (7, 5), (8, 5), (9, 10)], fill=C["olive2"])
    return outline(img)


def flag():
    img = canvas(9, 14)
    d = ImageDraw.Draw(img)
    rect(d, 1, 1, 2, 12, G4)
    rect(d, 3, 1, 7, 5, G1)
    rect(d, 3, 4, 7, 5, G2)
    return outline(img)


def house(roof):
    img = canvas(16, 14)
    d = ImageDraw.Draw(img)
    d.polygon([(1, 6), (4, 1), (11, 1), (14, 6)], fill=C[roof])
    rect(d, 1, 6, 14, 6, C[roof + "2"])
    rect(d, 4, 1, 11, 1, C[roof + "2"])
    rect(d, 2, 7, 13, 12, C["wall"])
    rect(d, 13, 7, 13, 12, C["wall2"])
    rect(d, 7, 9, 8, 12, C["door"])
    rect(d, 3, 8, 4, 9, C["glass"])
    rect(d, 10, 8, 11, 9, C["glass"])
    return outline(img)


def tree():
    img = canvas(10, 11)
    d = ImageDraw.Draw(img)
    d.ellipse([1, 1, 8, 7], fill=C["leaf"])
    d.ellipse([4, 4, 8, 7], fill=C["leaf2"])
    d.ellipse([1, 1, 6, 6], fill=C["leaf"])
    d.ellipse([2, 2, 4, 4], fill=C["leaf3"])
    rect(d, 4, 8, 5, 9, C["trunk"])
    return outline(img)


def factory():
    img = canvas(24, 18)
    d = ImageDraw.Draw(img)
    rect(d, 1, 7, 17, 16, C["brick"])
    for y in (9, 12, 15):
        rect(d, 1, y, 17, y, C["brick2"])
    for i in range(3):
        x0 = 1 + i * 6
        d.polygon([(x0, 7), (x0, 3), (x0 + 5, 7)], fill=C["steel"])
        rect(d, x0, 3, x0, 6, C["glass"])
        rect(d, x0 + 1, 4, x0 + 1, 6, C["glass2"])
    rect(d, 7, 12, 10, 16, C["door"])
    rect(d, 3, 10, 4, 11, C["glass"])
    rect(d, 13, 10, 14, 11, C["glass"])
    # the chimney (its top is where the smoke comes out: StructureDecorPlan.CHIMNEY)
    rect(d, 19, 1, 21, 16, C["brick"])
    rect(d, 19, 1, 21, 2, C["dark"])
    rect(d, 19, 6, 21, 6, C["hull"])
    rect(d, 18, 16, 22, 16, C["brick2"])
    return outline(img)


def smoke():
    img = canvas(8, 8)
    d = ImageDraw.Draw(img)
    d.ellipse([0, 1, 7, 7], fill=C["smoke2"])
    d.ellipse([0, 0, 6, 6], fill=C["smoke"])
    d.ellipse([1, 1, 3, 3], fill=C["smoke3"])
    return img


def coins():
    img = canvas(8, 10)
    d = ImageDraw.Draw(img)
    rect(d, 1, 2, 6, 8, C["gold"])
    for y in (4, 6, 8):
        rect(d, 1, y, 6, y, C["gold2"])
    rect(d, 1, 1, 6, 2, C["gold3"])
    rect(d, 6, 3, 6, 8, C["gold2"])
    return outline(img)


def bar():
    img = canvas(12, 7)
    d = ImageDraw.Draw(img)
    d.polygon([(1, 5), (3, 1), (8, 1), (10, 5)], fill=C["gold"])
    rect(d, 3, 1, 8, 2, C["gold3"])
    rect(d, 1, 5, 10, 5, C["gold2"])
    return outline(img)


def vault():
    img = canvas(16, 16)
    d = ImageDraw.Draw(img)
    rect(d, 1, 1, 14, 14, C["steel2"])
    d.ellipse([2, 2, 13, 13], fill=C["steel"])
    d.ellipse([4, 4, 11, 11], fill=C["steel3"])
    d.ellipse([5, 5, 10, 10], fill=C["steel"])
    rect(d, 4, 7, 11, 8, C["dark"])
    rect(d, 7, 4, 8, 11, C["dark"])
    rect(d, 6, 6, 9, 9, C["steel2"])
    for x, y in ((2, 2), (13, 2), (2, 13), (13, 13)):
        rect(d, x, y, x, y, C["steel3"])
    return outline(img)


def tower():
    img = canvas(10, 12)
    d = ImageDraw.Draw(img)
    rect(d, 1, 3, 8, 10, G3)
    for x in (1, 4, 7):
        rect(d, x, 1, x + 1, 2, G1)
    rect(d, 1, 3, 8, 3, G2)
    rect(d, 1, 10, 8, 10, G4)
    rect(d, 4, 6, 5, 8, G5)
    rect(d, 8, 4, 8, 9, G4)
    return outline(img)


def boat_h():
    img = canvas(16, 8)
    d = ImageDraw.Draw(img)
    d.polygon([(1, 1), (11, 1), (14, 3), (14, 4), (11, 6), (1, 6)], fill=C["hull"])
    rect(d, 1, 5, 11, 6, C["hull2"])
    rect(d, 1, 1, 1, 6, C["red"])
    rect(d, 3, 2, 6, 4, C["roof_b"])
    rect(d, 4, 2, 5, 2, C["glass"])
    return outline(img)


def boat_v():
    return boat_h().transpose(Image.Transpose.TRANSPOSE)


def crane():
    img = canvas(14, 16)
    d = ImageDraw.Draw(img)
    rect(d, 2, 3, 4, 13, C["crane"])
    for y in range(4, 13, 2):
        rect(d, 3, y, 3, y, C["crane2"])
    rect(d, 1, 1, 12, 2, C["crane"])
    rect(d, 1, 1, 12, 1, C["crane2"])
    rect(d, 11, 3, 11, 7, C["dark"])
    rect(d, 10, 8, 12, 8, C["dark"])
    rect(d, 1, 13, 5, 14, C["steel2"])
    return outline(img)


def shed():
    img = canvas(18, 12)
    d = ImageDraw.Draw(img)
    rect(d, 1, 1, 16, 6, C["steel"])
    for x in range(2, 16, 2):
        rect(d, x, 1, x, 6, C["steel2"])
    rect(d, 1, 7, 16, 10, C["conc"])
    rect(d, 6, 7, 11, 10, C["conc2"])
    rect(d, 6, 8, 11, 8, C["dark"])
    return outline(img)


def radar():
    img = canvas(12, 12)
    d = ImageDraw.Draw(img)
    rect(d, 4, 8, 7, 10, C["steel2"])
    d.ellipse([1, 1, 9, 8], fill=C["steel3"])
    d.ellipse([3, 3, 7, 6], fill=C["steel"])
    rect(d, 5, 4, 5, 4, C["red"])
    rect(d, 6, 2, 9, 2, C["dark"])
    return outline(img)


def pad():
    img = canvas(14, 14)
    d = ImageDraw.Draw(img)
    rect(d, 1, 1, 12, 12, C["conc"])
    rect(d, 1, 12, 12, 12, C["conc2"])
    rect(d, 12, 1, 12, 12, C["conc2"])
    for x in (3, 8):
        rect(d, x - 1, 9, x + 2, 10, C["steel2"])
        rect(d, x, 2, x + 1, 10, C["missile"])
        rect(d, x, 2, x + 1, 3, C["red"])
    return outline(img)


def hatch():
    img = canvas(14, 14)
    d = ImageDraw.Draw(img)
    rect(d, 1, 1, 12, 12, C["conc"])
    rect(d, 1, 12, 12, 12, C["conc2"])
    rect(d, 12, 1, 12, 12, C["conc2"])
    d.ellipse([3, 3, 10, 10], fill=C["haz"])
    px = img.load()
    for y in range(3, 11):
        for x in range(3, 11):
            if px[x, y] == C["haz"] and ((x + y) // 2) % 2 == 0:
                px[x, y] = C["dark"]
    d.ellipse([5, 5, 8, 8], fill=C["steel2"])
    return outline(img)


def gun():
    img = canvas(16, 14)
    d = ImageDraw.Draw(img)
    d.ellipse([1, 4, 14, 12], fill=C["sand"])
    for x in range(2, 14, 3):
        rect(d, x, 5, x, 11, C["sand2"])
    d.ellipse([4, 6, 11, 10], fill=C["olive2"])
    rect(d, 6, 6, 9, 9, C["olive"])
    d.line([(9, 6), (13, 2)], fill=C["dark"], width=2)
    return outline(img)


def crate():
    img = canvas(7, 7)
    d = ImageDraw.Draw(img)
    rect(d, 1, 1, 5, 5, C["plank"])
    d.line([(1, 1), (5, 5)], fill=C["plank2"])
    rect(d, 1, 5, 5, 5, C["plank2"])
    return outline(img)


def plane():
    img = canvas(16, 16)
    d = ImageDraw.Draw(img)
    d.polygon([(2, 9), (7, 5), (8, 5), (13, 9), (13, 10), (2, 10)], fill=C["steel"])
    d.polygon([(5, 14), (7, 12), (8, 12), (10, 14)], fill=C["steel2"])
    rect(d, 7, 1, 8, 14, C["steel3"])
    rect(d, 7, 3, 8, 4, C["glass2"])
    return outline(img)


def hangar():
    img = canvas(22, 16)
    d = ImageDraw.Draw(img)
    d.ellipse([1, 1, 20, 9], fill=C["steel"])
    rect(d, 1, 5, 20, 14, C["steel"])
    for x in range(3, 20, 3):
        rect(d, x, 2, x, 9, C["steel2"])
    rect(d, 6, 9, 15, 14, C["dark"])
    rect(d, 6, 9, 15, 9, C["steel2"])
    rect(d, 1, 14, 20, 14, C["steel2"])
    return outline(img)


def cell():
    img = canvas(10, 12)
    d = ImageDraw.Draw(img)
    rect(d, 1, 2, 8, 10, C["steel2"])
    rect(d, 2, 1, 7, 1, C["steel3"])
    rect(d, 3, 3, 6, 8, C["cyan"])
    rect(d, 4, 4, 4, 6, C["cyan2"])
    rect(d, 1, 10, 8, 10, C["dark"])
    return outline(img)


#: name -> (draw, tint)
SPRITES = {
    "soldier_a": (lambda: soldier("a"), True),
    "soldier_b": (lambda: soldier("b"), True),
    "soldier_s": (lambda: soldier("s"), True),
    "flag": (flag, True),
    "tower": (tower, True),
    "tent": (tent, False),
    "house_r": (lambda: house("roof_r"), False),
    "house_b": (lambda: house("roof_b"), False),
    "house_o": (lambda: house("roof_o"), False),
    "tree": (tree, False),
    "factory": (factory, False),
    "smoke": (smoke, False),
    "coins": (coins, False),
    "bar": (bar, False),
    "vault": (vault, False),
    "boat_h": (boat_h, False),
    "boat_v": (boat_v, False),
    "crane": (crane, False),
    "shed": (shed, False),
    "radar": (radar, False),
    "pad": (pad, False),
    "hatch": (hatch, False),
    "gun": (gun, False),
    "crate": (crate, False),
    "plane": (plane, False),
    "hangar": (hangar, False),
    "cell": (cell, False),
}


def pack(images):
    """Shelf packing, tallest first, into ATLAS_W columns; PAD clear pixels round every cell."""
    order = sorted(images, key=lambda n: (-images[n].size[1], -images[n].size[0], n))
    x, y, shelf = PAD, PAD, 0
    cells = {}
    for n in order:
        w, h = images[n].size
        if x + w + PAD > ATLAS_W:
            x, y, shelf = PAD, y + shelf + PAD, 0
        cells[n] = (x, y, w, h)
        x += w + PAD
        shelf = max(shelf, h)
    height = y + shelf + PAD
    atlas = Image.new("RGBA", (ATLAS_W, height), CLEAR)
    for n, (cx, cy, _, _) in cells.items():
        atlas.paste(images[n], (cx, cy))
    return atlas, cells


def old_id():
    if not os.path.exists(MODULE):
        return ""
    m = re.search(r'^\s*id = "([^"]*)"', open(MODULE, encoding="utf-8").read(), re.M)
    return m.group(1) if m else ""


def write_module(cells, size):
    lines = [
        "--!strict",
        "-- GENERATED by tools/art/make_decor_sprites.py (ours, 2026-12-04): do not edit by hand, except the id",
        "-- line. The pixel-art atlas of Map/StructureDecor (assets/decor_sprites/atlas.png). Until `id` holds",
        "-- the uploaded image (rbxassetid://...), the layer draws every sprite as a few outlined Frames",
        "-- (StructureDecorPlan.FALLBACK). The atlas is staged for upload in",
        "-- car-empire/_mcp_uploads/conquer/F/ (the owner OKs uploads).",
        "return {",
        '\tid = "%s",' % old_id(),
        "\tw = %d," % size[0],
        "\th = %d," % size[1],
        "\tpx_per_tile = %d," % PX_PER_TILE,
        "\t--- name = { x, y, w, h, tint } (px; tint: white / grey art the layer tints with the owner's colour)",
        "\tcells = {",
    ]
    for n in sorted(cells):
        x, y, w, h = cells[n]
        lines.append("\t\t%s = { %d, %d, %d, %d, %s }," % (n, x, y, w, h, "true" if SPRITES[n][1] else "false"))
    lines += ["\t},", "}", ""]
    with open(MODULE, "w", encoding="utf-8", newline="\n") as f:
        f.write("\n".join(lines))


def tinted(img, col):
    out = img.copy()
    px = out.load()
    w, h = out.size
    for y in range(h):
        for x in range(w):
            r, g_, b, a = px[x, y]
            px[x, y] = (r * col[0] // 255, g_ * col[1] // 255, b * col[2] // 255, a)
    return out


def make_sheet(images):
    S = 6
    team = [(70, 130, 220), (220, 80, 60), (90, 180, 90)]
    names = sorted(images)
    cols = 6
    cw, ch = 26 * S, 22 * S
    rows = (len(names) + cols - 1) // cols
    sheet = Image.new("RGBA", (cols * cw, rows * ch), (120, 165, 235, 255))
    for i, n in enumerate(names):
        img = images[n]
        x0, y0 = (i % cols) * cw, (i // cols) * ch
        if SPRITES[n][1]:
            for j, t in enumerate(team):
                im = tinted(img, t).resize((img.size[0] * S // 2, img.size[1] * S // 2), Image.NEAREST)
                sheet.alpha_composite(im, (x0 + 4 + j * (img.size[0] * S // 2 + 4), y0 + 4))
        else:
            im = img.resize((img.size[0] * S, img.size[1] * S), Image.NEAREST)
            sheet.alpha_composite(im, (x0 + 4, y0 + 4))
    os.makedirs(os.path.dirname(SHEET), exist_ok=True)
    sheet.save(SHEET)


def stage():
    os.makedirs(STAGE, exist_ok=True)
    shutil.copy(ATLAS, os.path.join(STAGE, "decor_atlas.png"))
    item = {
        "file": "decor_atlas.png",
        "source": "assets/decor_sprites/atlas.png",
        "what": "Map decor atlas (pixel art, %s): soldiers, houses, factories, tents, boats, coins, towers ... "
        "the land round each structure; white / grey ones are tinted with the owner's colour in game" % (
            "x".join(str(v) for v in Image.open(ATLAS).size)),
        "id_goes_in": "src/client/Map/StructureDecorSprites.luau: id (one line)",
    }
    with open(os.path.join(STAGE, "manifest.json"), "w", encoding="utf-8") as f:
        json.dump({"made_by": "tools/art/make_decor_sprites.py", "uploaded": False, "items": [item]}, f, indent=2)
    md = [
        "# Conquer Every Country: map decor sprites waiting for upload (agent F, 2026-12-04)",
        "",
        "Not uploaded. Made by `tools/art/make_decor_sprites.py` (re-run it to rebuild).",
        "Pixels: pixel-art props only; no text, letters, numbers, URLs, logos or blood.",
        "Until the id is filled the map draws each sprite as a few outlined frames (same places, plainer look).",
        "",
        "| File | What | Where its id goes |",
        "| --- | --- | --- |",
        "| %s | %s | %s |" % (item["file"], item["what"], item["id_goes_in"]),
        "",
    ]
    with open(os.path.join(STAGE, "MANIFEST.md"), "w", encoding="utf-8") as f:
        f.write("\n".join(md))


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("--stage", action="store_true")
    args = ap.parse_args()
    images = {n: fn() for n, (fn, _) in SPRITES.items()}
    atlas, cells = pack(images)
    os.makedirs(os.path.dirname(ATLAS), exist_ok=True)
    atlas.save(ATLAS)
    write_module(cells, atlas.size)
    make_sheet(images)
    if args.stage:
        stage()
    print("atlas %dx%d, %d sprites -> %s" % (atlas.size[0], atlas.size[1], len(cells), ATLAS))
    for n in sorted(cells):
        print("  %-10s %2dx%-2d %s" % (n, cells[n][2], cells[n][3], "tint" if SPRITES[n][1] else ""))


if __name__ == "__main__":
    main()
