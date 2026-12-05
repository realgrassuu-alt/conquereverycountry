"""Game passes of our universe through Open Cloud (the owner's API key, read from a file, never printed).

  game_passes.py list
  game_passes.py create "<name>" "<description>" <price> <icon.png>     -> prints the new pass id
  game_passes.py sale <pass id> <on|off>

The key goes to apis.roblox.com only. Game passes cannot be deleted: create one only when the owner
asked for it.
"""
import json
import mimetypes
import os
import sys
import urllib.error
import urllib.request
import uuid

UNIVERSE = 10773823004
KEY_FILE = os.path.expanduser("~/.claude/secrets/roblox-opencloud-key.txt")
BASE = "https://apis.roblox.com/game-passes/v1/universes/%d/game-passes" % UNIVERSE


def key() -> str:
    with open(KEY_FILE, encoding="utf-8") as f:
        return f.read().strip()


def call(method: str, url: str, fields=None, files=None):
    headers = {"x-api-key": key()}
    data = None
    if fields is not None or files is not None:
        boundary = "----conquer" + uuid.uuid4().hex
        parts = []
        for name, value in (fields or {}).items():
            parts.append(
                ("--%s\r\nContent-Disposition: form-data; name=\"%s\"\r\n\r\n%s\r\n" % (boundary, name, value)).encode()
            )
        for name, path in (files or {}).items():
            ctype = mimetypes.guess_type(path)[0] or "application/octet-stream"
            with open(path, "rb") as f:
                blob = f.read()
            parts.append(
                (
                    "--%s\r\nContent-Disposition: form-data; name=\"%s\"; filename=\"%s\"\r\nContent-Type: %s\r\n\r\n"
                    % (boundary, name, os.path.basename(path), ctype)
                ).encode()
                + blob
                + b"\r\n"
            )
        parts.append(("--%s--\r\n" % boundary).encode())
        data = b"".join(parts)
        headers["Content-Type"] = "multipart/form-data; boundary=" + boundary
    req = urllib.request.Request(url, data=data, method=method, headers=headers)
    try:
        with urllib.request.urlopen(req, timeout=60) as r:
            body = r.read().decode("utf-8", "replace")
            return r.status, (json.loads(body) if body.strip() else None)
    except urllib.error.HTTPError as e:
        return e.code, e.read().decode("utf-8", "replace")[:600]


def main() -> int:
    cmd = sys.argv[1] if len(sys.argv) > 1 else "list"
    if cmd == "list":
        status, body = call("GET", BASE + "/creator?pageSize=50")
        if status != 200:
            print("list failed:", status, body)
            return 1
        for p in body.get("gamePasses", []):
            price = (p.get("priceInformation") or {}).get("defaultPriceInRobux")
            print(p["gamePassId"], "| sale" if p.get("isForSale") else "| off ", "|", price, "|", p["name"])
        return 0
    if cmd == "create":
        name, desc, price, icon = sys.argv[2], sys.argv[3], int(sys.argv[4]), sys.argv[5]
        status, body = call(
            "POST",
            BASE,
            fields={"name": name, "description": desc, "isForSale": "true", "price": str(price)},
            files={"imageFile": icon},
        )
        if status != 200:
            print("create failed:", status, body)
            return 1
        print("created", body["gamePassId"], "icon", body.get("iconAssetId"), "sale", body.get("isForSale"))
        return 0
    if cmd == "sale":
        status, body = call("PATCH", "%s/%d" % (BASE, int(sys.argv[2])), fields={"isForSale": "true" if sys.argv[3] == "on" else "false"})
        print("sale:", status, body or "")
        return 0 if status in (200, 204) else 1
    print(__doc__)
    return 2


if __name__ == "__main__":
    sys.exit(main())
