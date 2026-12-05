#!/usr/bin/env python3
"""The story stage's board pictures (this fork: story): each campaign map at 1024 px.

UI/StoryBoard lays a scene's map on its war table and zooms in up to 3x; the map-picker thumbnail it
uses until then (Assets/MapThumbs, 512 px) goes soft at that zoom. These are the same pictures at
twice the size: the same terrain palette and the same transparent impassable land
(tools/assets/make_map_thumbs.py's render, MAX_PX 1024), the same aspect, so every stage position
(x, y in 0..1 of the picture) lands on the same spot. No text, no letters, no numbers in the pixels.

Outputs:
  build/story_boards/<id>.png                                  one per campaign map
  C:/Users/PC/Desktop/car-empire/_mcp_uploads/conquer/c2/      the same files staged for upload, with
                                                               MANIFEST.md and manifest.json
Nothing is uploaded. Once the owner has uploaded one, its id goes in ONE line of
src/client/UI/StoryStage.luau, StoryStage.BOARD_ART: `[map id] = "rbxassetid://<id>"`; a map without
a line keeps the thumbnail.

Usage:
  PYTHONUTF8=1 ../plague-roworld/.venv/Scripts/python.exe tools/story/render_boards.py [--only world,europe]
      [--no-stage]
"""
import argparse
import json
import os
import shutil
import sys

ROOT = os.path.dirname(os.path.dirname(os.path.dirname(os.path.abspath(__file__))))
sys.path.insert(0, os.path.join(ROOT, "tools", "assets"))
import make_map_thumbs as thumbs  # noqa: E402

#: the maps the campaign's scenes are played on (Data/Campaign: the levels' maps and "world")
MAPS = [
    "world",
    "oceania",
    "southamerica",
    "africa",
    "middleeast",
    "mediterranean",
    "europe",
    "unitedstates",
    "northamerica",
    "asia",
]
BOARD_PX = 1024
OUT = os.path.join(ROOT, "build", "story_boards")
STAGE = "C:/Users/PC/Desktop/car-empire/_mcp_uploads/conquer/c2"


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("--only", help="comma-separated map ids")
    ap.add_argument("--no-stage", action="store_true", help="render only, do not copy to the staging folder")
    args = ap.parse_args()
    want = args.only.split(",") if args.only else MAPS
    rows = {r["id"]: r for r in thumbs.read_registry()}
    thumbs.MAX_PX = BOARD_PX
    os.makedirs(OUT, exist_ok=True)
    made = []
    for mid in want:
        r = rows.get(mid)
        if r is None:
            raise SystemExit("not a map in MapList: " + mid)
        w, h, tiles = thumbs.read_terrain(r["module"])
        im = thumbs.render(tiles)
        p = os.path.join(OUT, "board_%s.png" % mid)
        im.save(p, optimize=True)
        made.append({"id": mid, "file": os.path.basename(p), "path": p, "w": im.width, "h": im.height, "map": (w, h)})
        print("%-16s %5d x %-5d -> %4d x %-4d" % (mid, w, h, im.width, im.height))
    if args.no_stage:
        return
    os.makedirs(STAGE, exist_ok=True)
    items = []
    for m in made:
        shutil.copyfile(m["path"], os.path.join(STAGE, m["file"]))
        items.append({
            "file": m["file"],
            "what": "Story stage board picture of the %s map, %d x %d, terrain only (no text)" % (m["id"], m["w"], m["h"]),
            "id_goes_in": 'src/client/UI/StoryStage.luau: StoryStage.BOARD_ART["%s"] = "rbxassetid://<id>" (one line)' % m["id"],
        })
    with open(os.path.join(STAGE, "manifest.json"), "w", encoding="utf-8") as f:
        json.dump({"made_by": "tools/story/render_boards.py", "uploaded": False, "items": items}, f, indent=2)
        f.write("\n")
    lines = [
        "# Conquer Every Country: story stage board pictures waiting for upload (agent C2, 2026-12-03)",
        "",
        "Not uploaded. Made by `tools/story/render_boards.py` (re-run it to rebuild).",
        "Pixels: the map's terrain in the game's palette, impassable land transparent; no text, letters,",
        "numbers, URLs, logos or blood. Optional: until an id is filled the story board shows the map",
        "picker's 512 px thumbnail (Assets/MapThumbs), which is the same picture at half the size.",
        "",
        "| File | What | Where its id goes |",
        "| --- | --- | --- |",
    ]
    for it in items:
        lines.append("| %s | %s | %s |" % (it["file"], it["what"], it["id_goes_in"]))
    lines.append("")
    with open(os.path.join(STAGE, "MANIFEST.md"), "w", encoding="utf-8") as f:
        f.write("\n".join(lines))
    print("staged %d pictures in %s" % (len(items), STAGE))


if __name__ == "__main__":
    main()
