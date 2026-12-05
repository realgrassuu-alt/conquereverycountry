#!/usr/bin/env python3
"""Glyphs for the round-5 Arsenal units (agent N): paratroopers, emp, orbital, fortress, commandos, eraser.

Drawn the way tools/assets/make_arsenal_art.py draws the Arsenal's (its Canvas: a 64-unit square,
supersampled, white coverage -> alpha), so they sit with the others in the build bar, the radial and the
shop. Original shapes, no text, letters, numbers, logos or URLs.

  assets/arsenal/ui/<key>.png        white 128 px masks (tinted in game with ImageColor3)
  build/arsenal_units_sheet.png      a contact sheet on a dark ground, to look at
  --stage                            also copies, for the lead to upload, into
                                     C:/Users/PC/Desktop/car-empire/_mcp_uploads/conquer/N/:
                                       ui_<key>.png    the masks (-> Assets/ArsenalArt.ui.<key>)
                                       <key>.png       512 px product icons (the glyph on the item's
                                                       colours) for the three sold units
                                       manifest.json   what each file is for

Nothing is uploaded here. Until the ids exist, Assets/ArsenalArt.ui carries a borrowed glyph per key.

Usage: PYTHONUTF8=1 ../plague-roworld/.venv/Scripts/python.exe tools/art/make_arsenal_units.py [--stage]
"""
import argparse
import importlib.util
import json
import math
import os
import shutil

from PIL import Image, ImageDraw, ImageFilter

ROOT = os.path.abspath(os.path.join(os.path.dirname(__file__), "..", ".."))
OUT = os.path.join(ROOT, "assets", "arsenal", "ui")
SHEET = os.path.join(ROOT, "build", "arsenal_units_sheet.png")
STAGE = "C:/Users/PC/Desktop/car-empire/_mcp_uploads/conquer/N"
UI_PX = 128
ICON_PX = 512

_spec = importlib.util.spec_from_file_location(
    "make_arsenal_art", os.path.join(ROOT, "tools", "assets", "make_arsenal_art.py"))
_art = importlib.util.module_from_spec(_spec)
_spec.loader.exec_module(_art)
Canvas, rot = _art.Canvas, _art.rot


# ---------------------------------------------------------------------------------------------------
# Glyphs (64-unit canvas, the drawing spans about 5..59)
# ---------------------------------------------------------------------------------------------------

def g_paratroopers(c):
    # a canopy with its scalloped hem, the lines, and a jumper under it
    k = c.k
    c.d.pieslice([6 * k, 4 * k, 58 * k, 44 * k], 180, 360, fill=255)
    for x in (12.5, 25.5, 38.5, 51.5):                      # the hem's scallops
        c.circle(x, 24, 6.5, 0)
    for x0 in (8, 20, 44, 56):                               # the lines down to the harness
        c.line((x0, 24), (32, 44), 1.8, cap=False)
    c.line((32, 24), (32, 44), 1.8, cap=False)
    c.circle(32, 44, 4.2)                                    # head
    c.rect(28, 47, 36, 57, 2.5)                              # body
    c.line((29, 56), (25, 61), 3)                            # legs
    c.line((35, 56), (39, 61), 3)


def g_emp(c):
    # a bolt with pulse arcs going out on both sides
    c.poly([(36, 6), (20, 33), (30, 33), (26, 58), (44, 27), (34, 27), (40, 6)])
    for r in (14, 22):
        c.arc(32, 32, r + 4, 3.6, 140, 220)
        c.arc(32, 32, r + 4, 3.6, -40, 40)


def g_orbital(c):
    # a satellite up top, its beam straight down onto a ring on the ground
    c.rect(26, 4, 38, 14, 2)                                 # body
    c.rect(8, 6, 23, 12, 1)                                  # panels
    c.rect(41, 6, 56, 12, 1)
    for x in (13, 18, 46, 51):                               # panel cells (cut)
        c.rect(x - 0.6, 6, x + 0.6, 12, 0, 0)
    c.poly([(29, 14), (35, 14), (34, 17), (30, 17)])         # lens
    c.poly([(30.5, 18), (33.5, 18), (36, 50), (28, 50)])     # the beam, widening
    c.d.ellipse([10 * c.k, 46 * c.k, 54 * c.k, 60 * c.k], fill=255)   # the ring on the ground
    c.d.ellipse([16 * c.k, 49.5 * c.k, 48 * c.k, 56.5 * c.k], fill=0)
    c.circle(32, 53, 3.8)                                    # the hit


def g_fortress(c):
    # a stronghold: a wall with battlements between two taller towers, a gate
    c.rect(16, 28, 48, 58, 0)                                # wall
    for x in (18, 26, 34, 42):                               # merlons
        c.rect(x, 22, x + 5, 29, 0)
    for x0 in (5, 45):                                       # towers
        c.rect(x0, 16, x0 + 14, 58, 1)
        for i in range(3):
            c.rect(x0 + i * 5, 10, x0 + i * 5 + 4, 17, 0)
        c.rect(x0 + 5, 26, x0 + 9, 33, 1.5, 0)               # tower slit
    c.rect(26, 40, 38, 58, 0, 0)                             # gate (cut)
    c.circle(32, 40, 6, 0)
    c.rect(29, 44, 35, 58, 0)                                # gate's door, a shade in
    c.rect(29.5, 44, 30.5, 58, 0, 0)
    c.rect(33.5, 44, 34.5, 58, 0, 0)


def g_commandos(c):
    # a helmet with a star cut out, over a double chevron: elite troops
    k = c.k
    c.d.chord([9 * k, 6 * k, 55 * k, 50 * k], 180, 360, fill=255)   # the dome
    c.rect(6, 26, 58, 32, 3)                                 # the brim
    pts = []
    for i in range(10):
        r = 8.5 if i % 2 == 0 else 3.6
        a = math.radians(-90 + i * 36)
        pts.append((32 + r * math.cos(a), 18 + r * math.sin(a)))
    c.poly(pts, 0)
    for y in (37, 47):
        c.poly([(32, y), (52, y + 8), (52, y + 13), (32, y + 5), (12, y + 13), (12, y + 8)])


def g_eraser(c):
    # an eraser block, tilted, rubbing a clean streak, crumbs flying off
    c.poly(rot([(14, 16), (44, 16), (44, 36), (14, 36)], -32, 30, 28))
    c.poly(rot([(14, 16), (24, 16), (24, 36), (14, 36)], -32, 30, 28), 0)   # the sleeve's band
    c.poly(rot([(15.6, 17.6), (22.4, 17.6), (22.4, 34.4), (15.6, 34.4)], -32, 30, 28))
    c.poly(rot([(24, 18.4), (25.6, 18.4), (25.6, 33.6), (24, 33.6)], -32, 30, 28), 0)
    c.line((8, 56), (38, 56), 4.2)                           # the clean streak
    c.line((14, 49), (30, 49), 3)
    for x, y, r in ((46, 52, 2.4), (52, 46, 2), (54, 55, 1.8)):
        c.circle(x, y, r)


UNITS = {
    "paratroopers": g_paratroopers,
    "emp": g_emp,
    "orbital": g_orbital,
    "fortress": g_fortress,
    "commandos": g_commandos,
    "eraser": g_eraser,
}
#: the item's colours (Data/Arsenal `color`: top, bottom)
COLORS = {
    "paratroopers": (0x7DBE3C, 0x2F5A12),
    "emp": (0x3FD6E8, 0x0F4F7A),
    "orbital": (0xFF5A3C, 0x6A1030),
    "fortress": (0x9AA4B5, 0x3A4252),
    "commandos": (0x6FA052, 0x22401C),
    "eraser": (0xE9E4D4, 0x55535E),
}
#: the ones sold for Robux (products: Data/Products unlock_<key>)
PRODUCTS = ("paratroopers", "emp", "orbital")


def glyph(name, px):
    c = Canvas(px)
    UNITS[name](c)
    return c.mask()


def rgb(h):
    return ((h >> 16) & 255, (h >> 8) & 255, h & 255)


def product_icon(name):
    """512 px: a rounded tile in the item's colours (top to bottom), a soft glow, the glyph in white
    with a dark drop under it. No text."""
    top, bottom = rgb(COLORS[name][0]), rgb(COLORS[name][1])
    n = ICON_PX
    grad = Image.new("RGBA", (n, n))
    px = grad.load()
    for y in range(n):
        t = y / (n - 1)
        col = tuple(int(top[i] + (bottom[i] - top[i]) * t) for i in range(3)) + (255,)
        for x in range(n):
            px[x, y] = col
    # a light from the top left
    glow = Image.new("L", (n, n), 0)
    ImageDraw.Draw(glow).ellipse([-n * 0.3, -n * 0.4, n * 0.9, n * 0.6], fill=70)
    glow = glow.filter(ImageFilter.GaussianBlur(n * 0.08))
    grad = Image.composite(Image.new("RGBA", (n, n), (255, 255, 255, 255)), grad, glow)
    mask = Image.new("L", (n, n), 0)
    ImageDraw.Draw(mask).rounded_rectangle([0, 0, n - 1, n - 1], radius=int(n * 0.18), fill=255)
    tile = Image.new("RGBA", (n, n), (0, 0, 0, 0))
    tile.paste(grad, (0, 0), mask)
    g = glyph(name, int(n * 0.66))
    off = (n - g.width) // 2
    shadow = Image.new("RGBA", g.size, (0, 0, 0, 0))
    shadow.putalpha(g.getchannel("A").point(lambda a: int(a * 0.45)))
    shadow = shadow.filter(ImageFilter.GaussianBlur(6))
    tile.alpha_composite(shadow, (off, off + 10))
    tile.alpha_composite(g, (off, off))
    return tile


def make():
    os.makedirs(OUT, exist_ok=True)
    for name in UNITS:
        glyph(name, UI_PX).save(os.path.join(OUT, name + ".png"))
    names = list(UNITS)
    os.makedirs(os.path.dirname(SHEET), exist_ok=True)
    big = 192
    sheet = Image.new("RGBA", (big * len(names), big + UI_PX + 48), (22, 26, 34, 255))
    for i, name in enumerate(names):
        g = glyph(name, big)
        sheet.alpha_composite(g, (i * big, 0))
        small = Image.open(os.path.join(OUT, name + ".png"))
        sheet.alpha_composite(small, (i * big + (big - UI_PX) // 2, big + 8))
        # the size the build bar draws (24 px)
        tiny = small.resize((24, 24), Image.LANCZOS)
        sheet.alpha_composite(tiny, (i * big + (big - 24) // 2, big + UI_PX + 16))
    sheet.save(SHEET)
    return names


def stage(names):
    os.makedirs(STAGE, exist_ok=True)
    files = {}
    for name in names:
        dst = os.path.join(STAGE, "ui_" + name + ".png")
        shutil.copyfile(os.path.join(OUT, name + ".png"), dst)
        files["ui_" + name + ".png"] = {
            "what": "interface glyph, white 128 px mask",
            "goes_to": "src/shared/Assets/ArsenalArt.luau ui." + name + " (replaces the borrowed glyph)",
        }
    for name in PRODUCTS:
        product_icon(name).save(os.path.join(STAGE, name + ".png"))
        files[name + ".png"] = {
            "what": "developer product icon, 512 px",
            "goes_to": "the product unlock_" + name + " (assets/products/manifest.json pending_products)",
        }
    manifest = {
        "_note": "Agent N, round 5. NOT uploaded. No text, letters, numbers, logos, URLs or blood in any "
                 "image. Made by tools/art/make_arsenal_units.py --stage in the roworld-fork repo.",
        "files": files,
    }
    with open(os.path.join(STAGE, "manifest.json"), "w", encoding="utf-8") as f:
        json.dump(manifest, f, indent=2)
        f.write("\n")
    return files


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("--stage", action="store_true")
    a = ap.parse_args()
    names = make()
    print("glyphs:", ", ".join(names), "->", OUT)
    print("sheet:", SHEET)
    if a.stage:
        files = stage(names)
        print("staged", len(files), "files in", STAGE)


if __name__ == "__main__":
    main()
