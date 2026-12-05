"""Conquer Every Country marketing art: paths and the real World map (2026-12-05).

Adapted from RoPlague's tools/marketing/art.py (plague-roworld). Only the parts the pixel store art
uses are kept: where things live, and the World map as arrays.

- terrain: src/shared/Data/Maps/World.luau (this game's own World map, 2000 x 1000; tile byte:
  bit7 land, bits0-4 magnitude), the map every match on World plays on.
- country grid: tools/marketing/data/WorldCountries.luau, a copy of RoPlague's generated Natural Earth
  country layer for the SAME World map (World.luau is byte-identical in both repos), so the store art
  can draw real country borders. The game itself does not use it.
"""

import base64
import os
import re

import numpy as np
import zstandard

HERE = os.path.dirname(os.path.abspath(__file__))
REPO = os.path.abspath(os.path.join(HERE, "..", ".."))
ART = r"C:\Users\PC\Desktop\ConquerEveryCountry_Artwork"
FONTS = os.path.join(ART, "_fonts")
if not os.path.exists(os.path.join(FONTS, "LilitaOne-Regular.ttf")):
    FONTS = r"C:\Users\PC\Desktop\RoPlague_Artwork\_fonts"
# RoPlague's proven set, shown beside ours on the contact sheet as the reference
ROPLAGUE_STORE = r"C:\Users\PC\Desktop\RoPlague_Artwork\store_v3"
MW, MH = 2000, 1000


def _decode(path, key):
    s = open(path, encoding="utf-8").read()
    m = re.search(key + r' = "([A-Za-z0-9+/=]+)"', s)
    raw = zstandard.ZstdDecompressor().decompress(base64.b64decode(m.group(1)), max_output_size=MW * MH * 2)
    return np.frombuffer(raw, dtype=np.uint8).reshape(MH, MW)


class World:
    def __init__(self):
        self.terrain = _decode(os.path.join(REPO, "src", "shared", "Data", "Maps", "World.luau"), "terrain")
        cpath = os.path.join(HERE, "data", "WorldCountries.luau")
        self.grid = _decode(cpath, "grid")
        s = open(cpath, encoding="utf-8").read()
        self.iso = {}
        for i, m in enumerate(re.finditer(r'iso = "([a-z0-9-]+)".*?label = (\d+)', s), start=1):
            if m.group(1) not in self.iso:
                self.iso[m.group(1)] = (i, int(m.group(2)))
        self.land = (self.terrain >= 128).astype(np.float32)
        # magnitude 0..31 on land (the Sunny theme's plains / highland / mountain split is 0-9 / 10-19 / 20+)
        self.mag = np.where(self.terrain >= 128, self.terrain & 31, 0).astype(np.float32)
        self.relief = self.mag / 31.0

    def cid(self, iso):
        return self.iso[iso][0]

    def label(self, iso):
        t = self.iso[iso][1]
        return t % MW, t // MW
