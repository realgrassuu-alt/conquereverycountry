#!/usr/bin/env python3
"""Game page kit for Conquer Every Country (agent K, 2026-12-04): the experience icon and the 4 thumbnails.

  PYTHONUTF8=1 ../plague-roworld/.venv/Scripts/python.exe tools/release/make_page_kit.py [--raw DIR] [--stage]

Writes build/page_kit/:
  icon_512.png          512 x 512, the title emblem's idea in colour: a globe (the game's own World map,
                        terrain painted by the game, territories from a real bot match) with a planted amber
                        flag. No text, letters, numbers or logos.
  thumb_1_world.png     1920 x 1080 captures from Studio (see docs/RELEASE.md "Thumbnails" for how they were
  thumb_2_battle.png    shot: UI, map names, troop and level numbers hidden; the map ones stitched from 2 x 2
  thumb_3_hub.png       zoomed captures with the game's time frozen, the hub and story ones upscaled from
  thumb_4_story.png     the Studio window's 1046 x 588 capture).
With --stage it also copies them to C:/Users/PC/Desktop/car-empire/_mcp_uploads/conquer/K/ with MANIFEST.md.
Nothing is uploaded.

The icon needs build/map_dump/sunny.rgba + owner.bin + owners.txt (tools/maps/surface_dump.luau match, then
paint sunny); the thumbnails need the raw captures (--raw, default build/page_kit/raw).
"""
import math
import os
import shutil
import sys

import numpy as np
from PIL import Image, ImageDraw, ImageFilter

ROOT = os.path.dirname(os.path.dirname(os.path.dirname(os.path.abspath(__file__))))
OUT = os.path.join(ROOT, "build", "page_kit")
DUMP = os.path.join(ROOT, "build", "map_dump")
STAGE = "C:/Users/PC/Desktop/car-empire/_mcp_uploads/conquer/K"
RAW_DEFAULT = os.path.join(OUT, "raw")  # the Studio captures (thumb_tiles.py and studio.py shot write here)

MW, MH = 2000, 1000
SS = 4  # supersampling
S = 512 * SS

NAVY_IN = np.array([34, 66, 124], dtype=np.float32)
NAVY_OUT = np.array([8, 14, 34], dtype=np.float32)
INK = (11, 16, 32, 255)
AMBER = (255, 178, 63, 255)
AMBER_DARK = (214, 128, 30, 255)
POLE = (232, 236, 244, 255)


def load_map():
    """The World map as the game paints it (Sunny) with a real match's territories over it, RGB uint8."""
    rgba = np.frombuffer(open(os.path.join(DUMP, "sunny.rgba"), "rb").read(), dtype=np.uint8).reshape(MH, MW, 4)
    img = rgba[:, :, :3].astype(np.float32)
    own = np.frombuffer(open(os.path.join(DUMP, "owner.bin"), "rb").read(), dtype="<i4").reshape(MH, MW)
    cols = {}
    for line in open(os.path.join(DUMP, "owners.txt"), encoding="utf-8"):
        i, r, g, b, _n = map(int, line.split())
        cols[i] = (r, g, b)
    lut = np.zeros((max(cols) + 2, 3), dtype=np.float32)
    for i, c in cols.items():
        lut[i] = c
    owned = own > 0
    fill = lut[np.clip(own, 0, len(lut) - 1)]
    a = 0.80  # the game's owner fill is near opaque
    img[owned] = img[owned] * (1 - a) + fill[owned] * a
    # an owner's outline: a tile whose neighbour has another owner, darker
    edge = np.zeros_like(owned)
    for dy, dx in ((0, 1), (1, 0), (0, -1), (-1, 0)):
        sh = np.roll(np.roll(own, dy, 0), dx, 1)
        edge |= owned & (sh != own)
    img[edge] = fill[edge] * 0.62
    return np.clip(img, 0, 255)


def globe(tex, size, lat0, lon0):
    """Orthographic globe of the equirectangular texture, (size x size) RGBA float, plus the normals."""
    yy, xx = np.mgrid[0:size, 0:size].astype(np.float32)
    nx = (xx + 0.5) / size * 2 - 1
    ny = 1 - (yy + 0.5) / size * 2
    rr = nx * nx + ny * ny
    inside = rr <= 1.0
    nz = np.sqrt(np.clip(1 - rr, 0, 1))
    p0, l0 = math.radians(lat0), math.radians(lon0)
    lat = np.arcsin(np.clip(ny * math.cos(p0) + nz * math.sin(p0), -1, 1))
    lon = l0 + np.arctan2(nx, nz * math.cos(p0) - ny * math.sin(p0))
    lon = (lon + math.pi) % (2 * math.pi) - math.pi
    u = ((lon + math.pi) / (2 * math.pi) * MW).astype(np.int32) % MW
    v = np.clip(((math.pi / 2 - lat) / math.pi * MH).astype(np.int32), 0, MH - 1)
    col = tex[v, u]
    # graticule every 30 degrees, faint, like the emblem's globe lines
    latd, lond = np.degrees(lat), np.degrees(lon)
    w = 0.55 * 180.0 / size * 3.2
    gl = (np.abs(((lond + 15) % 30) - 15) < w / np.maximum(np.cos(lat), 0.15)) | (np.abs(((latd + 15) % 30) - 15) < w)
    col = np.where(gl[..., None], col * 0.72 + 255 * 0.28, col)
    # light from the upper left, a soft highlight, a darker limb
    L = np.array([-0.45, 0.55, 0.70], dtype=np.float32)
    L /= np.linalg.norm(L)
    lam = np.clip(nx * L[0] + ny * L[1] + nz * L[2], 0, 1)
    shade = 0.50 + 0.58 * lam
    col = col * shade[..., None]
    spec = np.clip(lam, 0, 1) ** 24 * 70
    col = col + spec[..., None]
    rim = np.clip((np.sqrt(rr) - 0.86) / 0.14, 0, 1) ** 2
    col = col * (1 - 0.18 * rim[..., None]) + np.array([150, 210, 255]) * 0.18 * rim[..., None]
    out = np.zeros((size, size, 4), dtype=np.float32)
    out[..., :3] = np.clip(col, 0, 255)
    out[..., 3] = inside * 255
    return out


def make_icon(path):
    tex = load_map()
    bg = np.zeros((S, S, 3), dtype=np.float32)
    yy, xx = np.mgrid[0:S, 0:S].astype(np.float32)
    cx, cy, R = 0.45 * S, 0.565 * S, 0.355 * S
    d = np.sqrt((xx - cx) ** 2 + (yy - cy) ** 2) / (0.85 * S)
    t = np.clip(d, 0, 1)[..., None]
    bg = NAVY_IN * (1 - t) + NAVY_OUT * t
    # soft rays behind the globe (a hint of a sunrise over the map table)
    ang = np.arctan2(yy - cy, xx - cx)
    rays = (np.sin(ang * 12) > 0.55) * np.clip(1 - d * 1.3, 0, 1) * 0.07
    bg = bg + rays[..., None] * np.array([255, 200, 120])
    img = Image.fromarray(np.clip(bg, 0, 255).astype(np.uint8), "RGB").convert("RGBA")

    # glow
    glow = Image.new("RGBA", (S, S), (0, 0, 0, 0))
    gd = ImageDraw.Draw(glow)
    gr = R * 1.10
    gd.ellipse((cx - gr, cy - gr, cx + gr, cy + gr), fill=(120, 190, 255, 120))
    glow = glow.filter(ImageFilter.GaussianBlur(S * 0.03))
    img.alpha_composite(glow)

    # drop shadow
    sh = Image.new("RGBA", (S, S), (0, 0, 0, 0))
    sd = ImageDraw.Draw(sh)
    sd.ellipse((cx - R + S * 0.02, cy - R + S * 0.03, cx + R + S * 0.02, cy + R + S * 0.03), fill=(0, 0, 0, 150))
    sh = sh.filter(ImageFilter.GaussianBlur(S * 0.018))
    img.alpha_composite(sh)

    # the outline ring, then the globe (centred on Africa and Europe)
    od = ImageDraw.Draw(img)
    ow = R * 0.07
    od.ellipse((cx - R - ow, cy - R - ow, cx + R + ow, cy + R + ow), fill=INK)
    size = int(2 * R)
    g = globe(tex, size, 22.0, 18.0)
    gimg = Image.fromarray(g.astype(np.uint8), "RGBA")
    img.alpha_composite(gimg, (int(cx - R), int(cy - R)))

    # the planted flag: pole from the globe's top right, cloth waving to the right
    fl = Image.new("RGBA", (S, S), (0, 0, 0, 0))
    fd = ImageDraw.Draw(fl)
    a = math.radians(38)
    bx, by = cx + R * math.sin(a), cy - R * math.cos(a)
    tx, ty = bx + S * 0.03, S * 0.075
    pw = S * 0.022
    ink_w = S * 0.016

    def pole_poly(w):
        dx, dy = tx - bx, ty - by
        n = math.hypot(dx, dy)
        px, py = -dy / n * w / 2, dx / n * w / 2
        return [(bx + px, by + py + S * 0.02), (tx + px, ty + py), (tx - px, ty - py), (bx - px, by - py + S * 0.02)]

    fd.polygon(pole_poly(pw + 2 * ink_w), fill=INK)
    # cloth: a waving band from the pole's top
    fw, fh = S * 0.265, S * 0.175
    top = ty + S * 0.015
    pts_top, pts_bot = [], []
    steps = 40
    for i in range(steps + 1):
        f = i / steps
        x = tx + f * fw
        wav = math.sin(f * math.pi * 1.6 + 0.3) * S * 0.022 * f
        pts_top.append((x, top + wav + f * S * 0.012))
        pts_bot.append((x, top + fh + wav - f * S * 0.010))
    cloth = pts_top + pts_bot[::-1]
    # ink outline by drawing the cloth grown (an offset polygon via a blurred-threshold mask)
    mask = Image.new("L", (S, S), 0)
    ImageDraw.Draw(mask).polygon(cloth, fill=255)
    grown = mask.filter(ImageFilter.MaxFilter(int(ink_w * 2) | 1))
    ink = Image.new("RGBA", (S, S), INK)
    fl.paste(ink, (0, 0), grown)
    fd.polygon(pole_poly(pw), fill=POLE)
    # cloth with a darker lower fold
    cl = Image.new("RGBA", (S, S), AMBER)
    fold = Image.new("L", (S, S), 0)
    fdraw = ImageDraw.Draw(fold)
    for i in range(steps):
        f0, f1 = i / steps, (i + 1) / steps
        if math.sin(f0 * math.pi * 1.6 + 0.3 + math.pi / 2) < -0.35:
            x0, x1 = tx + f0 * fw, tx + f1 * fw + 1
            fdraw.rectangle((x0, 0, x1, S), fill=110)
    cl2 = Image.new("RGBA", (S, S), AMBER_DARK)
    fl.paste(cl, (0, 0), mask)
    fl.paste(cl2, (0, 0), Image.fromarray((np.array(mask, dtype=np.float32) * np.array(fold, dtype=np.float32) / 255).astype(np.uint8)))
    # the star on the cloth (white, ink edged)
    scx, scy = tx + fw * 0.46, top + fh * 0.52 + math.sin(0.46 * math.pi * 1.6 + 0.3) * S * 0.022 * 0.46
    def star(r):
        pts = []
        for k in range(10):
            rr = r if k % 2 == 0 else r * 0.45
            an = -math.pi / 2 + k * math.pi / 5
            pts.append((scx + rr * math.cos(an), scy + rr * math.sin(an)))
        return pts
    fd.polygon(star(S * 0.062), fill=INK)
    fd.polygon(star(S * 0.046), fill=(255, 255, 255, 255))
    # the finial
    kr = S * 0.026
    fd.ellipse((tx - kr - ink_w * 0.8, ty - kr - ink_w * 0.8, tx + kr + ink_w * 0.8, ty + kr + ink_w * 0.8), fill=INK)
    fd.ellipse((tx - kr, ty - kr, tx + kr, ty + kr), fill=AMBER)
    # the hole the pole stands in (a little dark mound on the globe)
    mr = S * 0.03
    fd.ellipse((bx - mr, by - mr * 0.55 + S * 0.012, bx + mr, by + mr * 0.55 + S * 0.012), fill=INK)
    img.alpha_composite(fl)

    out = img.convert("RGB").resize((512, 512), Image.LANCZOS)
    out.save(path, optimize=True)
    return out


def fill_holes(im, boxes):
    """Paint over small boxes (x0, y0, x1, y1) by smoothing in from their edges (no OpenCV needed): used to wipe
    the few building level digits the hub's map redraws faster than they can be hidden."""
    full = np.asarray(im.convert("RGB")).astype(np.float32).copy()
    for x0, y0, x1, y1 in boxes:
        pad = 4
        X0, Y0 = max(x0 - pad, 0), max(y0 - pad, 0)
        a = full[Y0:y1 + pad, X0:x1 + pad].copy()
        m = np.zeros(a.shape[:2], bool)
        m[y0 - Y0:y1 - Y0, x0 - X0:x1 - X0] = True
        a[m] = 0
        w = (~m).astype(np.float32)
        for _ in range(300):
            acc = np.zeros_like(a)
            cnt = np.zeros(a.shape[:2], np.float32)
            for dy, dx in ((0, 1), (1, 0), (0, -1), (-1, 0)):
                acc += np.roll(np.roll(a * w[..., None], dy, 0), dx, 1)
                cnt += np.roll(np.roll(w, dy, 0), dx, 1)
            upd = m & (cnt > 0)
            a[upd] = acc[upd] / cnt[upd][:, None]
            w = np.where(m, np.maximum(w, (cnt > 0).astype(np.float32)), w).astype(np.float32)
        full[Y0:y1 + pad, X0:x1 + pad] = a
    return Image.fromarray(np.clip(full, 0, 255).astype(np.uint8), "RGB")


def save_thumb(im, path, crop=None, holes=None):
    im = im.convert("RGB")
    if holes:
        im = fill_holes(im, holes)
    if crop:
        im = im.crop(crop)
    if im.size != (1920, 1080):
        im = im.resize((1920, 1080), Image.LANCZOS).filter(ImageFilter.UnsharpMask(radius=1.4, percent=55, threshold=2))
    im.save(path, optimize=True)
    if os.path.getsize(path) > 2_900_000:
        os.remove(path)
        path = path[:-4] + ".jpg"
        im.save(path, quality=93, optimize=True)
    return path


THUMBS = [
    ("thumb_1_world.png", "world.png", "The whole World map mid-match: ~15 nations in their own colours, cities, ports, trade ships, a nuke's fallout in West Africa"),
    ("thumb_2_battle.png", "battle2.png", "A battle close up: an Atom bomb's fireball and blast rings over a front, fires, smoke, fallout, structures with their building areas"),
    ("thumb_3_hub.png", "hub_3.jpg", "The Home hub: the living title world (nations, ports, ships) behind the PLAY block and the tile bar, all text hidden",
     (3, 0, 1043, 585), [(256, 171, 268, 183), (771, 180, 783, 192), (345, 385, 357, 397)]),
    ("thumb_4_story.png", "story_board.jpg", "The 2099 story's map board (mission 3, Africa): Captain Rust's truck roads drawn as arrows, his marker, the target",
     (3, 0, 1043, 585), None),
]
# (crop, holes) are in the raw capture's pixels: the Studio capture's last rows are a viewport border line, and
# hub_3 has three building level "2"s that were redrawn before the shot.


def main():
    raw = RAW_DEFAULT
    if "--raw" in sys.argv:
        raw = sys.argv[sys.argv.index("--raw") + 1]
    os.makedirs(OUT, exist_ok=True)
    made = []
    icon = os.path.join(OUT, "icon_512.png")
    make_icon(icon)
    made.append(("icon_512.png", "Experience icon, 512 x 512: globe (the game's World map with a match's territories) + planted amber flag with a white star", "Creator Dashboard > Conquer Every Country > Places/Experience > Basic Info > Icon (no code change)"))
    for name, src, what, *fix in THUMBS:
        p = os.path.join(raw, src)
        if not os.path.exists(p):
            print("missing raw capture", p)
            continue
        crop, holes = (fix + [None, None])[:2]
        path = save_thumb(Image.open(p), os.path.join(OUT, name), crop, holes)
        made.append((os.path.basename(path), what + " (1920 x 1080, no text)", "Creator Dashboard > Basic Info > Thumbnails (no code change)"))
    for f, _w, _x in made:
        print("wrote", os.path.join(OUT, f), Image.open(os.path.join(OUT, f)).size, os.path.getsize(os.path.join(OUT, f)) // 1024, "KB")
    if "--stage" in sys.argv:
        os.makedirs(STAGE, exist_ok=True)
        lines = [
            "# Conquer Every Country: game page kit waiting for upload (agent K, 2026-12-04)",
            "",
            "Not uploaded. Made by `tools/release/make_page_kit.py` (repo `Desktop/roworld-fork`), from real Studio",
            "captures of the game (thumbnails) and the game's own World map (icon). Pixels: no text, letters, numbers,",
            "URLs, logos or blood (UI text, map names, troop counts and building levels were hidden while capturing;",
            "three building-level digits that the hub redrew were painted out after). These go on the game page",
            "only: no code reads their ids. Upload order: icon_512.png first as the test upload, then the thumbnails.",
            "",
            "| File | What | Where its id goes |",
            "| --- | --- | --- |",
        ]
        for f, w, x in made:
            shutil.copy2(os.path.join(OUT, f), os.path.join(STAGE, f))
            lines.append(f"| {f} | {w} | {x} |")
        lines += ["", "Page text (name, description, credit line): `build/page_kit/page_text.md` in the repo.", ""]
        open(os.path.join(STAGE, "MANIFEST.md"), "w", encoding="utf-8").write("\n".join(lines))
        print("staged", len(made), "files in", STAGE)


if __name__ == "__main__":
    main()
