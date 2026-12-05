"""Page kit thumbnails (agent K, 2026-12-04): stitched high-res map captures from Studio (film mode: time frozen between tiles).
usage: thumb_tiles.py <name> <u> <v> <scale_final> <n> [--no-film]
Captures an n x n grid at scale_final*n, stitches, resizes to 1920x1080 -> <OUT>/<name>.png.
Needs Studio in Play with AF_DIAG set (Studio only; remove it after) and env STUDIO_ID. OUT = env K_RAW or build/page_kit/raw.
Then tools/release/make_page_kit.py --raw <OUT> builds the page kit."""
import os, sys, time
sys.path.insert(0, r"C:\Users\PC\Desktop\roworld-fork\tools\trailer")
sys.path.insert(0, r"C:\Users\PC\Desktop\roworld-fork\tools")
from film import Film
from PIL import Image

HIDE = r'''
local pg = game:GetService("Players").LocalPlayer.PlayerGui
pg.AirfrontUI.Enabled = false
pg.AirfrontTopbar.Enabled = false
pg.RofrontMapLabels.Enabled = false
local n = 0
for _, g in { pg.RofrontMap, pg.RofrontMapUnits } do
	for _, d in g:GetDescendants() do
		if (d:IsA("TextLabel") or d:IsA("TextButton")) and d.Visible then d.Visible = false n += 1 end
	end
end
return tostring(n)
'''
OUT = os.environ.get("K_RAW") or os.path.join(os.path.dirname(os.path.dirname(os.path.dirname(os.path.abspath(__file__)))), "build", "page_kit", "raw")
os.makedirs(OUT, exist_ok=True)

def main():
    name, u, v, s, n = sys.argv[1], float(sys.argv[2]), float(sys.argv[3]), float(sys.argv[4]), int(sys.argv[5])
    film = "--no-film" not in sys.argv
    f = Film(os.environ["STUDIO_ID"])
    try:
        VW, VH = 1920.0, 1079.0
        S = s * n
        tw, th = VW / S, VH / S  # one tile's view in map tiles
        u0, v0 = u - tw * n / 2, v - th * n / 2
        if film:
            print(f.diag("film start 30"))
        tiles = []
        for j in range(n):
            for i in range(n):
                cu, cv = u0 + tw * (i + 0.5), v0 + th * (j + 0.5)
                f.diag("film look %.3f %.3f %.4f" % (cu, cv, S))
                if film:
                    f.step()
                else:
                    time.sleep(0.4)
                hid = f.luau(HIDE)
                p = os.path.join(OUT, "%s_t%d%d.jpg" % (name, j, i))
                f.shot(p)
                tiles.append((i, j, p))
                print("tile", i, j, "hid", hid, flush=True)
        if film:
            print(f.diag("film stop"))
        ims = [(i, j, Image.open(p).convert("RGB")) for i, j, p in tiles]
        w, h = ims[0][2].size
        big = Image.new("RGB", (w * n, h * n))
        for i, j, im in ims:
            big.paste(im.resize((w, h)), (i * w, j * h))
        big.save(os.path.join(OUT, name + "_stitched.png"))
        big.resize((1920, 1080), Image.LANCZOS).save(os.path.join(OUT, name + ".png"))
        print("ok", big.size)
    finally:
        f.close()

main()
