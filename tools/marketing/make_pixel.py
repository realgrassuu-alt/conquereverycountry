"""Conquer Every Country store art: the pixel map painter and the helpers (2026-12-05).

Adapted from RoPlague's tools/marketing/make_pixel.py (plague-roworld, store_v3, the set that fixed the
plague game's click-through). What is the same: everything is drawn on a small canvas (320 x 180 thumbs,
128 x 128 icons) with a small palette, then blown up with nearest neighbour, so at feed size one art pixel
is one screen pixel and stays crisp; the map comes from the real World map; the white cursor with click
rays; chunky Lilita headlines (white to yellow, dark stroke, solid drop), four words at most.

What changed for this game: the map wears our Sunny theme (Data/MapThemes `sunny`: three pale land tones
under a light hill-shade, a lighter shallow band, one flat blue sea, a shadow under south coasts), and
territory is drawn the way MapSurface draws an owner (a near-opaque fill with a darker outline all the
way round, coasts included) with the freshly taken tiles lifted toward white (the growth flash). No
plague fire, no scatter.

This file has no images of its own: make_store.py builds the icons and thumbnails.
"""

import math
import os
import sys

import numpy as np
from PIL import Image, ImageDraw, ImageFont
from scipy import ndimage

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import art  # noqa: E402

OUT = os.path.join(art.ART, "store_v1")
FONT = os.path.join(art.FONTS, "LilitaOne-Regular.ttf")

TW, TH, TS = 320, 180, 6  # thumbs: the canvas and the blow-up (1920 x 1080)
IW, IS = 128, 4  # icons (512 x 512)

INK = (22, 18, 34)  # the outline colour, everywhere
WHITE = (255, 255, 255)

# The Sunny sea (Data/MapThemes sunny: ocean #3B8ED0, shallows #4CA0DC, shadow #1B4F80), a step brighter
# and given two more depth bands so it reads as water at feed size: deep -> shore
SEA = [(30, 112, 206), (44, 132, 222), (70, 160, 236), (122, 200, 250)]
SEA_SHADOW = (24, 84, 160)
COAST = (24, 48, 92)
# The Sunny land: plains #D2E4AC, highland #E4DAB0, mountain #ECE7D8 (each: shade, base, lit)
LAND = [
    ((196, 216, 156), (210, 228, 172), (224, 238, 190)),
    ((214, 202, 160), (228, 218, 176), (240, 232, 196)),
    ((222, 216, 200), (236, 231, 216), (248, 246, 238)),
]
BORDER = (150, 156, 122)

# Owner colours: the game's human palette (Core/Sim HUMAN_HEX)
RED = (230, 57, 70)  # #e63946: "you" in every image
RIVALS = {
    "teal": (59, 206, 172),  # #3bceac
    "yellow": (255, 210, 63),  # #ffd23f
    "indigo": (94, 96, 206),  # #5e60ce
    "orange": (247, 127, 0),  # #f77f00
    "pink": (255, 153, 200),  # #ff99c8
    "green": (128, 237, 153),  # #80ed99
}

BAYER4 = np.array([[0, 8, 2, 10], [12, 4, 14, 6], [3, 11, 1, 9], [15, 7, 13, 5]], np.float32) / 16.0


def bayer(h, w):
    return np.tile(BAYER4, (h // 4 + 1, w // 4 + 1))[:h, :w]


def mix(a, b, t):
    return tuple(int(round(a[k] * (1 - t) + b[k] * t)) for k in range(3))


def darker(c, t):
    return tuple(int(round(v * (1 - t))) for v in c)


def lighter(c, t):
    return mix(c, WHITE, t)


# ---------------------------------------------------------------------------------------------
# The world, sampled at canvas resolution
# ---------------------------------------------------------------------------------------------

_world = None


def world():
    global _world
    if _world is None:
        _world = art.World()
    return _world


class Geo:
    """Per canvas pixel: country id (0 none), land, magnitude, and the tile it came from."""

    def __init__(self, w, tx, ty, valid=None):
        h, wd = tx.shape
        off = np.array([-0.375, -0.125, 0.125, 0.375], np.float32)
        sx = np.abs(np.gradient(tx, axis=1)) + np.abs(np.gradient(tx, axis=0))
        sy = np.abs(np.gradient(ty, axis=0)) + np.abs(np.gradient(ty, axis=1))
        lands, cids, mags = [], [], []
        for ox in off:
            for oy in off:
                xi = np.mod(np.floor(tx + ox * sx).astype(np.int64), art.MW)
                yi = np.floor(ty + oy * sy).astype(np.int64)
                out = (yi < 0) | (yi >= art.MH)
                yi = np.clip(yi, 0, art.MH - 1)
                lands.append(np.where(out, 0, w.land[yi, xi]))
                cids.append(np.where(out, 0, w.grid[yi, xi]))
                mags.append(np.where(out, 0, w.mag[yi, xi]))
        frac = np.mean(lands, 0)
        self.land = frac >= 0.44
        cids = np.stack(cids)
        cid = cids[5]
        for k in range(cids.shape[0]):
            cid = np.where(cid == 0, cids[k], cid)
        self.cid = np.where(self.land, cid, 0).astype(np.int32)
        lm = np.stack(lands) > 0
        msum = np.sum(np.where(lm, np.stack(mags), 0), 0)
        self.mag = np.where(lm.sum(0) > 0, msum / np.maximum(lm.sum(0), 1), 0).astype(np.float32)
        self.tx, self.ty = tx, ty
        self.h, self.w = h, wd
        if valid is not None:
            self.land &= valid
            self.cid = np.where(valid, self.cid, 0)
        if self.land.any():
            none = self.land & (self.cid == 0)
            has = self.cid > 0
            if none.any() and has.any():
                d, (iy, ix) = ndimage.distance_transform_edt(~has, return_indices=True)
                near = none & (d <= 2.5)
                self.cid[near] = self.cid[iy[near], ix[near]]


def rect_view(cx, cy, span, W, H):
    ppt = span / W
    xs = cx - span / 2 + (np.arange(W, dtype=np.float32) + 0.5) * ppt
    ys = cy - (H * ppt) / 2 + (np.arange(H, dtype=np.float32) + 0.5) * ppt
    tx, ty = np.meshgrid(xs, ys)
    return Geo(world(), tx, ty)


def globe_view(D, lon0, lat0):
    """An orthographic globe, D pixels across. lon0 / lat0 in degrees face the viewer."""
    c = (D - 1) / 2
    yy, xx = np.mgrid[0:D, 0:D].astype(np.float32)
    x = (xx - c) / (D / 2)
    y = (yy - c) / (D / 2)
    r2 = x * x + y * y
    disc = r2 <= 1
    z = np.sqrt(np.clip(1 - r2, 0, 1))
    la0, lo0 = math.radians(lat0), math.radians(lon0)
    lat = np.arcsin(np.clip(z * math.sin(la0) - y * math.cos(la0), -1, 1))
    lon = lo0 + np.arctan2(x, z * math.cos(la0) + y * math.sin(la0))
    tx = np.mod((np.degrees(lon) + 180) / 360 * art.MW, art.MW)
    ty = (90 - np.degrees(lat)) / 180 * art.MH
    g = Geo(world(), tx, ty, valid=disc)
    g.disc = disc
    return g


def country_mask(g, isos):
    w = world()
    ids = [w.cid(c) for c in isos if c in w.iso]
    return np.isin(g.cid, ids)


def everyone(g):
    return g.land.copy()


def _noise(h, w, scale, seed):
    rng = np.random.default_rng(seed)
    small = rng.random((h // scale + 3, w // scale + 3)).astype(np.float32)
    zoom = ndimage.zoom(small, (h / (small.shape[0] - 2), w / (small.shape[1] - 2)), order=3)
    return np.clip(zoom[:h, :w], 0, 1)


def blob(g, seeds, radius, rough=0.35, seed=1):
    """Land within `radius` canvas pixels of a seed country's label, with a wandering edge."""
    w = world()
    ppt = max(float(np.median(np.abs(np.gradient(g.tx, axis=1)))), 1e-3)
    d = np.full((g.h, g.w), 1e9, np.float32)
    for iso in seeds:
        lx, ly = w.label(iso)
        d = np.minimum(d, np.hypot(g.tx - lx, g.ty - ly) / ppt)
    n = _noise(g.h, g.w, 14, seed) * 0.65 + _noise(g.h, g.w, 5, seed + 1) * 0.35
    return (d < radius * (1 - rough + 2 * rough * n)) & g.land


def at(g, iso, dx=0, dy=0):
    """The canvas pixel of a country's label."""
    w = world()
    lx, ly = w.label(iso)
    ppt = float(np.median(np.abs(np.gradient(g.tx, axis=1))))
    return (lx - g.tx[0, 0]) / ppt + dx, (ly - g.ty[0, 0]) / ppt + dy


# ---------------------------------------------------------------------------------------------
# Painting the map (Sunny)
# ---------------------------------------------------------------------------------------------

def paint_sea(g, seed=3):
    h, w = g.h, g.w
    img = np.zeros((h, w, 3), np.uint8)
    d = ndimage.distance_transform_edt(~g.land).astype(np.float32)
    n = _noise(h, w, 9, seed) * 3.0
    b = bayer(h, w)
    level = np.zeros((h, w), np.int32)
    v = d - n
    level[v < 13] = 1
    level[v < 4.0] = 2
    level[d < 2.0] = 3
    level = np.where((v > 3.2) & (v < 4.8) & (b > 0.55), 1, level)
    level = np.where((v > 12) & (v < 14) & (b > 0.6), 0, level)
    for k, c in enumerate(SEA):
        img[level == k] = c
    # a few wave dashes on open water
    rng = np.random.default_rng(seed + 31)
    for _ in range(int(h * w / 520)):
        y0, x0 = int(rng.integers(0, h)), int(rng.integers(0, max(1, w - 6)))
        n_ = int(rng.integers(3, 6))
        if (d[y0, x0:x0 + n_] > 14).all():
            img[y0, x0:x0 + n_] = SEA[1]
    return img


def paint_land(g, img):
    """Three Sunny tones by magnitude (0-9 plains, 10-19 highland, 20+ mountain), lit from the north west."""
    land = g.land
    m = ndimage.median_filter(g.mag, size=3)
    tone = np.where(m >= 19.5, 2, np.where(m >= 9.5, 1, 0))
    tone = np.where(land, tone, 0)
    # hill-shade: higher than the pixel to the north west = a slope that faces the light
    sm = ndimage.gaussian_filter(g.mag, 1.0)
    nw = np.roll(np.roll(sm, 1, 0), 1, 1)
    slope = sm - nw
    lit = np.where(slope > 1.4, 2, np.where(slope < -1.4, 0, 1))
    for t in range(3):
        for k in range(3):
            img[land & (tone == t) & (lit == k)] = LAND[t][k]
    return img


def outlines(g, img, borders=True):
    """A dark navy coast just outside the land, the Sunny shadow under south coasts, and thin
    country lines (one pixel, one side)."""
    land, cid = g.land, g.cid
    st4 = ndimage.generate_binary_structure(2, 1)
    grown = ndimage.binary_dilation(land, structure=st4)
    coast = grown & ~land
    # the shadow: the water pixel under the coast ink of a south-facing shore (land lifted)
    shadow = np.zeros_like(land)
    shadow[2:, :] = land[:-2, :] & coast[1:-1, :]
    img[shadow & ~land & ~coast] = SEA_SHADOW
    img[coast] = COAST
    if borders:
        right = np.zeros_like(land)
        down = np.zeros_like(land)
        right[:, :-1] = (cid[:, :-1] != cid[:, 1:]) & land[:, :-1] & land[:, 1:] & (cid[:, :-1] > 0) & (cid[:, 1:] > 0)
        down[:-1, :] = (cid[:-1, :] != cid[1:, :]) & land[:-1, :] & land[1:, :] & (cid[:-1, :] > 0) & (cid[1:, :] > 0)
        img[right | down] = BORDER
    return img


def paint_owner(g, img, mask, col, fresh=None, outline=True, seed=1, coast_ink=True):
    """A nation's land the way MapSurface draws an owner: a near-opaque fill over the land tone (the
    relief shows through a little), a darker outline all the way round, coasts included. `fresh`: tiles
    just taken, lifted toward white (the growth flash), dithered into the fill at their inner edge."""
    if not mask.any():
        return img
    base = np.asarray(col, np.float32)
    # vivid (a step louder than the game's 77 % fill: the feed is small), with the land's own tones
    # showing through as three close shades and the hill-shade
    lum = img.astype(np.float32).mean(-1, keepdims=True)
    k = np.clip(1.0 + (lum - 212.0) / 212.0 * 0.55, 0.88, 1.08)
    fill = np.where(k > 1.0, base + (255.0 - base) * (k - 1.0) * 1.2, base * k)
    img[mask] = np.clip(fill, 0, 255)[mask].astype(np.uint8)
    if fresh is not None:
        fr = fresh & mask
        if fr.any():
            # brightest on the front itself, easing back into the fill over a few tiles (dithered)
            b = bayer(g.h, g.w)
            inner = ndimage.distance_transform_edt(mask).astype(np.float32)
            img[fr & (inner <= 5.5) & (b > 0.5)] = lighter(col, 0.30)
            img[fr & (inner <= 4.0)] = lighter(col, 0.36)
            img[fr & (inner <= 2.5)] = lighter(col, 0.56)
    if outline:
        st4 = ndimage.generate_binary_structure(2, 1)
        edge = mask & ~ndimage.binary_erosion(mask, structure=st4, border_value=1)
        img[edge] = darker(col, 0.42)
        if coast_ink:
            # the coast ink stays dark next to an owner too
            ring = ndimage.binary_dilation(mask, structure=st4) & ~g.land
            img[ring] = COAST
    return img


def paint_map(g, owners=(), seed=5, borders=True, sea=True):
    """owners: list of (mask, colour[, fresh]) drawn in order (later on top)."""
    img = paint_sea(g, seed=seed) if sea else np.zeros((g.h, g.w, 3), np.uint8)
    paint_land(g, img)
    outlines(g, img, borders=borders)
    for o in owners:
        mask, col = o[0], o[1]
        fresh = o[2] if len(o) > 2 else None
        paint_owner(g, img, mask, col, fresh=fresh, seed=seed)
    return img


# ---------------------------------------------------------------------------------------------
# Sprites: RGBA numpy arrays, blitted without blending
# ---------------------------------------------------------------------------------------------

def blit(img, spr, x, y):
    x, y = int(round(x)), int(round(y))
    h, w = spr.shape[:2]
    H, W = img.shape[:2]
    x0, y0 = max(x, 0), max(y, 0)
    x1, y1 = min(x + w, W), min(y + h, H)
    if x0 >= x1 or y0 >= y1:
        return img
    src = spr[y0 - y:y1 - y, x0 - x:x1 - x]
    a = src[..., 3] > 127
    img[y0:y1, x0:x1][a] = src[..., :img.shape[2]][a]
    return img


def blit_c(img, spr, cx, cy):
    return blit(img, spr, cx - spr.shape[1] / 2, cy - spr.shape[0] / 2)


def add_outline(rgba, thick=1, color=INK, pad=None, diag=False):
    pad = thick + 1 if pad is None else pad
    h, w = rgba.shape[:2]
    out = np.zeros((h + pad * 2, w + pad * 2, 4), np.uint8)
    out[pad:pad + h, pad:pad + w] = rgba
    a = out[..., 3] > 127
    st = ndimage.generate_binary_structure(2, 2 if diag else 1)
    grown = ndimage.binary_dilation(a, structure=st, iterations=thick)
    edge = grown & ~a
    out[edge] = (*color, 255)
    return out


def trim(rgba):
    a = rgba[..., 3] > 127
    ys, xs = np.nonzero(a)
    return rgba[ys.min():ys.max() + 1, xs.min():xs.max() + 1]


def scale(rgba, k):
    return np.repeat(np.repeat(rgba, k, 0), k, 1) if k > 1 else rgba


def from_grid(rows, colors):
    h, w = len(rows), max(len(r) for r in rows)
    a = np.zeros((h, w, 4), np.uint8)
    for y, r in enumerate(rows):
        for x, ch in enumerate(r):
            if ch in colors:
                a[y, x] = (*colors[ch], 255)
    return a


def up(img, k):
    return Image.fromarray(np.asarray(img, np.uint8)).resize((img.shape[1] * k, img.shape[0] * k), Image.NEAREST)


CURSOR = [
    "X..........",
    "XX.........",
    "XWX........",
    "XWWX.......",
    "XWWWX......",
    "XWWWWX.....",
    "XWWWWWX....",
    "XWWWWWWX...",
    "XWWWWWWWX..",
    "XWWWWWWWWX.",
    "XWWWWWWXXXX",
    "XWWWXWWX...",
    "XWWX.XWWX..",
    "XXX..XWWX..",
    "......XWWX.",
    "......XWWX.",
    ".......XX..",
]


def cursor(k=1):
    return scale(from_grid(CURSOR, {"X": INK, "W": WHITE}), k)


def click_rays(img, x, y, r=8, col=WHITE):
    """Fat rays in the five directions the cursor's own body does not cover."""
    H, W = img.shape[:2]
    m = np.zeros((H, W), bool)
    for deg in (-90, -135, 180, -45, 135):
        ang = math.radians(deg)
        for t in np.arange(r * 0.5, r * 1.25, 0.5):
            px, py = int(x + math.cos(ang) * t), int(y + math.sin(ang) * t)
            if 0 <= py < H - 2 and 0 <= px < W - 2:
                m[py:py + 3, px:px + 3] = True
    ring = ndimage.binary_dilation(m, structure=ndimage.generate_binary_structure(2, 1))
    img[ring & ~m] = INK
    img[m] = col
    return img


def click(img, x, y, k=2, r=8):
    """The white cursor, its tip at x, y, with click rays round it and a white rim to lift it off the map."""
    x, y = int(x), int(y)
    click_rays(img, x, y, r)
    c = add_outline(cursor(k), 1, WHITE, pad=2)
    blit(img, c, x - 2, y - 2)


def sparks(img, cx, cy, r0, r1, n, seed=1, cols=((255, 236, 90), WHITE)):
    rng = np.random.default_rng(seed)
    H, W = img.shape[:2]
    for _ in range(n):
        a = rng.uniform(0, 2 * math.pi)
        r = rng.uniform(r0, r1)
        x, y = int(cx + math.cos(a) * r), int(cy + math.sin(a) * r)
        c = cols[rng.integers(0, len(cols))]
        if rng.random() < 0.35 and 1 <= x < W - 1 and 1 <= y < H - 1:
            img[y, x - 1:x + 2] = c
            img[y - 1:y + 2, x] = c
        elif 0 <= x < W - 1 and 0 <= y < H - 1:
            img[y:y + 2, x:x + 2] = c
    return img


# ---------------------------------------------------------------------------------------------
# Text: thresholded at canvas resolution, so it is made of the same pixels as everything else
# ---------------------------------------------------------------------------------------------

_words = []


def text_mask(s, h, squeeze=1.0):
    """A boolean mask of `s` whose capitals are about h pixels tall."""
    k = 4
    f = ImageFont.truetype(FONT, int(h * 1.42 * k))
    bb = f.getbbox(s)
    w_, h_ = bb[2] - bb[0] + 8 * k, bb[3] - bb[1] + 8 * k
    im = Image.new("L", (w_, h_), 0)
    ImageDraw.Draw(im).text((4 * k - bb[0], 4 * k - bb[1]), s, font=f, fill=255)
    tw = max(1, int(round(w_ / k * squeeze)))
    th = max(1, int(round(h_ / k)))
    a = np.asarray(im.resize((tw, th), Image.BOX), np.float32) > 118
    ys, xs = np.nonzero(a)
    return a[ys.min():ys.max() + 1, xs.min():xs.max() + 1]


def disk(r):
    y, x = np.mgrid[-r:r + 1, -r:r + 1]
    return x * x + y * y <= r * r + 0.5


def headline(img, s, cx, cy, h, top=WHITE, bottom=(255, 226, 96), stroke=INK, thick=3, drop=2, fit=None,
             count=True, squeeze=1.0, split=0.56):
    """Chunky outlined text, two hard colour bands, a solid drop. Centred at cx, cy. Counts words."""
    if count:
        _words.extend(s.replace("\n", " ").split())
    m = text_mask(s, h, squeeze)
    if fit and m.shape[1] > fit:
        m = text_mask(s, h, squeeze * fit / m.shape[1])
    H_, W_ = m.shape
    pad = thick + drop + 1
    lay = np.zeros((H_ + pad * 2, W_ + pad * 2), bool)
    lay[pad:pad + H_, pad:pad + W_] = m
    ring = ndimage.binary_dilation(lay, structure=disk(thick)) if thick else lay.copy()
    if drop:
        dr = np.zeros_like(ring)
        dr[drop:, :] = ring[:-drop, :]
        ring = ring | dr
    x0, y0 = int(round(cx - W_ / 2 - pad)), int(round(cy - H_ / 2 - pad))
    rows, cols = lay.shape
    ys, xs = np.nonzero(ring)
    X, Y = xs + x0, ys + y0
    ok = (X >= 0) & (X < img.shape[1]) & (Y >= 0) & (Y < img.shape[0])
    img[Y[ok], X[ok]] = stroke
    mid = pad + H_ * split
    ys, xs = np.nonzero(lay)
    X, Y = xs + x0, ys + y0
    ok = (X >= 0) & (X < img.shape[1]) & (Y >= 0) & (Y < img.shape[0])
    t = ys < mid
    img[Y[ok & t], X[ok & t]] = top
    img[Y[ok & ~t], X[ok & ~t]] = bottom
    return x0 + pad, y0 + pad, W_, H_


def wake(img, pts, seed=3):
    """White wake pixels trailing along `pts`, thicker near the ship."""
    rng = np.random.default_rng(seed)
    for x, y in pts:
        if rng.random() < 0.72:
            s = 2 if rng.random() < 0.5 else 1
            c = WHITE if rng.random() < 0.7 else SEA[3]
            xi, yi = int(x), int(y)
            if 0 <= xi < img.shape[1] - 2 and 0 <= yi < img.shape[0] - 2:
                img[yi:yi + s, xi:xi + s] = c
    return img
