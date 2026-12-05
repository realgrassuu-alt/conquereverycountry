#!/usr/bin/env python3
"""Release audit: who owns every image / mesh id the game loads, and stage the ones to move.

Reads every `rbxassetid://<n>` in src/**/*.luau, asks Roblox's public asset-details endpoint who
uploaded it (economy.roblox.com/v2/assets/<id>/details, read-only, no key), and writes
docs/asset_moves.csv: module, key, id, creator, asset type, the source picture in the repo that
re-creates it, and what to do. Audio ids are listed too (their own column says so) but are not
staged: the sounds are Creator Store picks.

With --stage, copies of the source pictures of every image that is NOT on our account go to
STAGE_DIR/batch_NN/ (about 10 a batch) with a manifest.csv per batch and one MANIFEST.csv for all,
plus a contact sheet per batch in build/release/sheets/ (each picture on dark and on light, for the
text / logo audit; NOT in the upload folder: it has file names written on it). Nothing is uploaded.

  PYTHONUTF8=1 ../plague-roworld/.venv/Scripts/python.exe tools/release/asset_owners.py [--stage]

Answers are cached in build/release/asset_owner_cache.json (an id's creator does not change).
"""
import csv
import json
import os
import re
import shutil
import sys
import time
import types
import urllib.request

ROOT = os.path.dirname(os.path.dirname(os.path.dirname(os.path.abspath(__file__))))
SRC = os.path.join(ROOT, "src")
CACHE = os.path.join(ROOT, "build", "release", "asset_owner_cache.json")
OUT_CSV = os.path.join(ROOT, "docs", "asset_moves.csv")
STAGE_DIR = "C:/Users/PC/Desktop/car-empire/_mcp_uploads/conquer/D"
BATCH = 10

#: Roblox user / group ids that are ours (the owner's Studio account and the game's group).
OURS = {3007483: "realest_grass (owner)", 439068166: "TQ Industries (game group)"}
#: Accounts of the original developer.
HIS = {22641473: "SnickTrix (upstream developer)"}
#: Roblox's own account (catalogue items, built-in faces): fine to use.
ROBLOX = {1: "Roblox"}

ID_RE = re.compile(r"rbxassetid://(\d+)")
KEY_RE = re.compile(r"^\s*(\[?[\"']?[\w]+[\"']?\]?)\s*=")


def luau_files():
    for d, _, files in os.walk(SRC):
        for f in sorted(files):
            if f.endswith(".luau"):
                yield os.path.join(d, f)


def module_of(path):
    rel = os.path.relpath(path, SRC).replace("\\", "/")
    return rel[:-5] if rel.endswith(".luau") else rel


def key_path(lines, i):
    """The table keys leading to line i (e.g. 'renders.airfield', 'ui.city', 'shadows[3]')."""
    line = lines[i]
    m = KEY_RE.match(line)
    own = m.group(1).strip("[]\"'") if m else None
    # walk up to the enclosing `name = {` lines (by indentation)
    indent = len(line) - len(line.lstrip("\t"))
    parents = []
    for j in range(i - 1, -1, -1):
        s = lines[j]
        if not s.strip() or s.strip().startswith("--"):
            continue
        ind = len(s) - len(s.lstrip("\t"))
        if ind < indent:
            pm = re.match(r"^\s*(\[?[\"']?[\w]+[\"']?\]?)\s*=\s*\{\s*(--.*)?$", s)
            if pm:
                parents.append(pm.group(1).strip("[]\"'"))
            indent = ind
            if ind == 0:
                break
    parents.reverse()
    if own is None:
        # a list entry (UIKit.shadows): its index among the parent's entries
        if parents:
            n = 0
            for j in range(i, -1, -1):
                s = lines[j]
                if re.match(r"^\s*(\[?[\"']?[\w]+[\"']?\]?)\s*=\s*\{\s*$", s):
                    break
                if ID_RE.search(s):
                    n += 1
            own = f"[{n}]"
        else:
            own = "?"
    return ".".join(parents + [own]) if parents else own


def source_of(module, key):
    """The repo picture that re-creates an id (relative to the repo), or a note."""
    k = key.split(".")
    a = "assets/"
    if module == "shared/Assets/UiIcons":
        return a + f"ui_icons/{k[-1]}.png"
    if module == "shared/Assets/Branding":
        return "NONE: upstream's own emblem (assets/branding is his): make a new icon"
    if module == "shared/Assets/UiShapes":
        if k[0].startswith("radial") or k[-1].isdigit() or k[-1] in ("0", "1", "2", "3", "4"):
            return a + f"ui_shapes/radial_page_{k[-1]}.png"
        return a + f"ui_shapes/{k[-1]}.png"
    if module == "shared/Assets/RailArt":
        return a + f"rails/{k[-1]}.png"
    if module == "shared/Assets/ArsenalFx":
        return a + f"arsenal/fx/{k[0]}.png"
    if module == "shared/Assets/ArsenalArt":
        if k[0] == "ui":
            return a + f"arsenal/ui/{k[-1]}.png"
        if k[0] == "renders":
            return a + f"arsenal/renders/{k[1]}.png"
    if module == "shared/Assets/MapSprites":
        if k[0] == "ui":
            return a + f"map_sprites/ui/{k[-1]}.png"
        names = {
            "icons": "glyphs.png",
            "shapes": "plates.png",
            "shapes_one": "plates_one.png",
            "units": "units.png",
            "units_one": "units_one.png",
            "status": "status.png",
        }
        if k[0] in names:
            return a + "map_sprites/" + names[k[0]]
    if module == "shared/Assets/MapThumbs":
        return f"build/map_thumbs/{k[-1]}.png (tools/assets/make_map_thumbs.py --no-upload)"
    if module == "shared/Assets/UIKit":
        if k[0] == "shadows":
            return "generated: tools/uikit/make_textures.py shadow() (staged by this script)"
        return "generated: tools/uikit/make_textures.py spinner() (staged by this script)"
    if module == "shared/Assets/CrateModel":
        return "NONE: BedWars chest mesh/texture (bryan3838), not AGPL art: replace the model"
    return ""


def fetch(asset_id, cache):
    if asset_id in cache:
        return cache[asset_id]
    url = f"https://economy.roblox.com/v2/assets/{asset_id}/details"
    for attempt in range(6):
        try:
            req = urllib.request.Request(url, headers={"User-Agent": "release-audit-script"})
            with urllib.request.urlopen(req, timeout=20) as r:
                d = json.loads(r.read().decode("utf-8"))
            c = d.get("Creator") or {}
            row = {
                "creator_id": c.get("CreatorTargetId") or c.get("Id"),
                "creator": c.get("Name"),
                "creator_type": c.get("CreatorType"),
                "type": d.get("AssetTypeId"),
                "name": d.get("Name"),
                "created": d.get("Created"),
            }
            cache[asset_id] = row
            return row
        except urllib.error.HTTPError as e:
            if e.code == 429:
                time.sleep(5 * (attempt + 1))
                continue
            if e.code in (400, 404):
                cache[asset_id] = {"creator_id": None, "creator": f"unknown (HTTP {e.code})", "type": None}
                return cache[asset_id]
            time.sleep(2)
        except Exception:
            time.sleep(2)
    return {"creator_id": None, "creator": "unknown (no answer)", "type": None}


TYPE_NAMES = {1: "Image", 3: "Audio", 4: "Mesh", 13: "Decal", 40: "MeshPart"}


def verdict(row):
    cid = row.get("creator_id")
    if cid in OURS:
        return "ok (ours)"
    if cid in ROBLOX:
        return "ok (Roblox)"
    if cid in HIS:
        return "MOVE: re-upload to our account"
    if row.get("type") == 3:
        return "ok (Creator Store audio)" if cid else "check"
    return "CHECK: third-party upload"


def main():
    stage = "--stage" in sys.argv
    os.makedirs(os.path.dirname(CACHE), exist_ok=True)
    cache = json.load(open(CACHE, encoding="utf-8")) if os.path.exists(CACHE) else {}
    rows = []
    for path in luau_files():
        mod = module_of(path)
        lines = open(path, encoding="utf-8").read().split("\n")
        for i, line in enumerate(lines):
            if line.strip().startswith("--"):
                continue
            for m in ID_RE.finditer(line):
                rows.append({"module": mod, "line": i + 1, "key": key_path(lines, i), "id": m.group(1)})
    ids = sorted({r["id"] for r in rows})
    print(f"{len(rows)} uses of {len(ids)} ids", file=sys.stderr)
    for n, aid in enumerate(ids):
        if aid not in cache:
            fetch(aid, cache)
            time.sleep(0.35)
            if n % 25 == 0:
                json.dump(cache, open(CACHE, "w", encoding="utf-8"), indent=1)
    json.dump(cache, open(CACHE, "w", encoding="utf-8"), indent=1)
    out = []
    for r in rows:
        info = cache.get(r["id"], {})
        out.append(
            {
                "module": r["module"],
                "line": r["line"],
                "key": r["key"],
                "id": r["id"],
                "type": TYPE_NAMES.get(info.get("type"), str(info.get("type"))),
                "creator": info.get("creator"),
                "creator_id": info.get("creator_id"),
                "action": verdict(info),
                "source": source_of(r["module"], r["key"]),
            }
        )
    out.sort(key=lambda r: (not r["action"].startswith("MOVE"), r["module"], r["line"]))
    os.makedirs(os.path.dirname(OUT_CSV), exist_ok=True)
    with open(OUT_CSV, "w", newline="", encoding="utf-8") as f:
        w = csv.DictWriter(f, fieldnames=list(out[0].keys()))
        w.writeheader()
        w.writerows(out)
    counts = {}
    for r in out:
        counts[r["action"]] = counts.get(r["action"], 0) + 1
    print(json.dumps(counts, indent=1), file=sys.stderr)
    print("wrote", OUT_CSV, file=sys.stderr)
    if stage:
        stage_moves(out)


def uikit_pictures(tmp):
    """Re-make the ui-kit textures (no upload): {key: path}."""
    sys.modules.setdefault("fcntl", types.ModuleType("fcntl"))
    fake = types.ModuleType("upload")
    fake.upload_images = lambda paths: {}
    sys.modules["upload"] = fake
    sys.path.insert(0, os.path.join(ROOT, "tools", "uikit"))
    sys.path.insert(0, os.path.join(ROOT, "tools"))
    import make_textures as mt  # noqa: E402

    mt.OUT = tmp
    os.makedirs(tmp, exist_ok=True)
    got = {}
    for i, q in enumerate(mt.RATIOS):
        got[f"shadows.[{i + 1}]"] = mt.shadow(q)[0]
    got["spinner_arc"] = mt.spinner(True)
    got["spinner_ring"] = mt.spinner(False)
    return got


def stage_moves(rows):
    from PIL import Image, ImageDraw

    moves = []
    seen = set()
    for r in rows:
        if not r["action"].startswith("MOVE") or r["id"] in seen:
            continue
        seen.add(r["id"])
        moves.append(r)
    uikit = uikit_pictures(os.path.join(ROOT, "build", "release", "uikit"))
    # the picture audit (tools/release/picture_audit.json): a staged file not listed there passed
    audit_path = os.path.join(os.path.dirname(os.path.abspath(__file__)), "picture_audit.json")
    audit = json.load(open(audit_path, encoding="utf-8")) if os.path.exists(audit_path) else None
    if os.path.isdir(STAGE_DIR):
        for d in os.listdir(STAGE_DIR):
            if d.startswith("batch_"):
                shutil.rmtree(os.path.join(STAGE_DIR, d))
    os.makedirs(STAGE_DIR, exist_ok=True)
    allrows = []
    missing = []
    staged = []
    for r in moves:
        src = r["source"]
        path = None
        if r["module"] == "shared/Assets/UIKit":
            path = uikit.get(r["key"])
        elif src and not src.startswith("NONE") and not src.startswith("generated"):
            path = os.path.join(ROOT, src.split(" ")[0])
        if path is None or not os.path.exists(path):
            missing.append(r)
            continue
        staged.append((r, path))
    for b in range(0, len(staged), BATCH):
        bdir = os.path.join(STAGE_DIR, f"batch_{b // BATCH + 1:02d}")
        os.makedirs(bdir, exist_ok=True)
        rows_b = []
        thumbs = []
        for r, path in staged[b : b + BATCH]:
            name = (r["module"].split("/")[-1] + "__" + r["key"].replace(".", "_").replace("[", "").replace("]", "")) + ".png"
            dst = os.path.join(bdir, name)
            shutil.copyfile(path, dst)
            line = {
                "file": os.path.relpath(dst, STAGE_DIR).replace("\\", "/"),
                "what": f"{r['module']}.{r['key']} (now {r['id']}, on {r['creator']})",
                "id_goes_to": f"src/{r['module']}.luau:{r['line']} key {r['key']}",
                "old_id": r["id"],
                "source": r["source"],
                "audit": (audit.get(name, "pass") if audit is not None else "not audited"),
            }
            rows_b.append(line)
            allrows.append(dict(line, batch=os.path.basename(bdir)))
            thumbs.append((name, dst))
        with open(os.path.join(bdir, "manifest.csv"), "w", newline="", encoding="utf-8") as f:
            w = csv.DictWriter(f, fieldnames=list(rows_b[0].keys()))
            w.writeheader()
            w.writerows(rows_b)
        # contact sheet: each picture on dark and on light, 200 px cells
        cell = 200
        sheet = Image.new("RGB", (cell * 2 * 5, (cell + 18) * ((len(thumbs) + 4) // 5)), (60, 60, 60))
        dr = ImageDraw.Draw(sheet)
        for n, (name, p) in enumerate(thumbs):
            im = Image.open(p).convert("RGBA")
            im.thumbnail((cell - 8, cell - 8))
            x0 = (n % 5) * cell * 2
            y0 = (n // 5) * (cell + 18)
            for half, bg in ((0, (20, 24, 40)), (1, (225, 225, 225))):
                tile = Image.new("RGBA", (cell, cell), bg + (255,))
                tile.alpha_composite(im, ((cell - im.width) // 2, (cell - im.height) // 2))
                sheet.paste(tile.convert("RGB"), (x0 + half * cell, y0))
            dr.text((x0 + 4, y0 + cell + 2), f"{n + 1}. {name[:44]}", fill=(255, 255, 255))
        # (the sheet has file names written on it: it stays OUT of the upload folder)
        sheets = os.path.join(ROOT, "build", "release", "sheets")
        os.makedirs(sheets, exist_ok=True)
        sheet.save(os.path.join(sheets, os.path.basename(bdir) + ".png"))
    if allrows:
        with open(os.path.join(STAGE_DIR, "MANIFEST.csv"), "w", newline="", encoding="utf-8") as f:
            w = csv.DictWriter(f, fieldnames=list(allrows[0].keys()))
            w.writeheader()
            w.writerows(allrows)
    print(f"staged {len(staged)} pictures in {len(range(0, len(staged), BATCH))} batches; "
          f"{len(missing)} without a source picture:", file=sys.stderr)
    for r in missing:
        print(f"  {r['module']}.{r['key']} {r['id']}: {r['source']}", file=sys.stderr)


if __name__ == "__main__":
    main()
