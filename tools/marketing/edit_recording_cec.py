"""Edits a recording of the in-game trailer (src/client/Trailer/Director.luau, F6) into the finished
Conquer Every Country trailer (v4, 2026-12-05, agent Y: the call to action back as edit-drawn pills, a
short bomb shot, the story window opening over the burn).

    python tools/marketing/edit_recording_cec.py "<recording>" [out.mp4]
        --frame "x y w h"         the Director's 16:9 frame in the recording's pixels (it writes it to the
                                  workspace attribute cec_trailer_frame; a full-screen 1080p take: omit)
        [--marks "x y pitch bits"]   a Studio FILM take (cec_trailer_marks): one capture per film time
        [--fps <n>]               a real-time take's capture rate (default 60)
        [--music <wav> --music-at <s>]   the clean track, <s> s into it at the trailer's first frame
        [--corner]                patch Roblox's own corner buttons (a live, full-screen take)
        [--flash]                 a 2-frame white flash where the burn starts to dim (the story transition)
        [--no-pills]              no call-to-action pills
        [--sheet <png>]           the pill sheet: every pill at its middle + 6 frames across the transition
        [--stills <dir>]          full-size stills of the hook, the time-lapse and the end card
        -> C:/Users/PC/Desktop/ConquerEveryCountry_Artwork/trailer/CEC_Trailer.mp4 (60 fps, 1080p)

The take holds three segments, each after a black cover that lifts when it starts (the edit finds the
three lifts in order): MAIN (on the music's clock from its lift), STORY, LATE (the hook, the time-lapse,
the end card). The cut, on the music's bars (B = 2.47 s, a beat B/4), music only:
    0       - B        the hook: LATE from its lift (our MIRV splits over a rival, the burn). No pill.
    B       - 5B       MAIN bars 0-3, a bar each: claim, invade (the Director's close cut inside), naval,
                       war cards
    5B      - 6.5B     MAIN: paratroopers, the orbital laser (3 beats each)
    6.5B    - 7B       the bomb, 2 beats: MAIN from the Director's own close cut at the impact (NUKE_AT), the
                       flash, the fireball, the smoke discs landing on the burn; its last TR s are the
                       transition: the burn dims to the story scrim's colour while the story stage scales
                       0.96 -> 1.0 and fades in (cubic out), landing on 7B
    7B      - 9B       STORY from its lift + STORY_LEAD (the boss's line types)
    9B      - 9B + TLF the TIME-LAPSE: LATE from TL_AT, TL_WALL s sampled every TL_N-th frame (no blend)
    9B+TLF  - DUR      the END CARD, real time (its own Play now; no pill)
Every cut is a hard cut on a beat. The footage: crop to the frame, lanczos to 1080p, a light grade and
sharpen. Then the pills (PILLS), drawn with PIL at 1080p in the game's clean look and laid on after the
grade, so they stay crisp: navy glass, hairline edge, soft shadow, amber stripe, amber icon chip, amber
kicker, white title, Builder Sans from the Roblox install. Each slides + fades in over PILL_IN frames from
its shot's start and out over PILL_OUT frames before its shot ends.
"""
import bisect
import glob
import os
import subprocess
import sys
import tempfile

import numpy as np
from PIL import Image, ImageDraw, ImageFilter, ImageFont

HERE = os.path.dirname(os.path.abspath(__file__))
REPO = os.path.abspath(os.path.join(HERE, "..", ".."))
sys.path.insert(0, os.path.join(REPO, "build", "trailer_rec"))
FF = r"C:\Users\PC\Desktop\plague-roworld\.venv\Lib\site-packages\imageio_ffmpeg\binaries\ffmpeg-win-x86_64-v7.1.exe"
OUT_DIR = r"C:\Users\PC\Desktop\ConquerEveryCountry_Artwork\trailer"
ICONS = os.path.join(REPO, "assets", "ui_icons")

W, H = 1920, 1080
FPS = 60
B = 2.47
# the Director's numbers (Trailer/Director.luau)
STORY_LEAD = 0.6
TL_AT = 3.2
TL_WALL = 54.0
TL_N = 12
TLF = TL_WALL / TL_N  # the time-lapse in the cut: 4.5 s
CARD = 2.8
DUR = 9 * B + TLF + CARD  # 29.53 s
# take8: the Director's close cut at the bomb's impact, from MAIN's lift (the flash's first frame)
NUKE_AT = 867 / 60.0
# take8: the Director's own camera cuts in MAIN land a few frames off its beats (in the cut: invade +5,
# naval +2, para 0, orbital -1, the bomb's launch exactly at the orbital shot's end). MAIN is one run with
# no gaps, and from the invade cut to the launch the take has 5 frames fewer than the cut's slots, so a
# shift would either show the launch shot's first frames before the bomb cut or need repeated frames.
# It stays at 0 (as v1); the pills of the late shots wait for their cut instead (PILL_LAG).
MAIN_SHIFT = 0.0


def _main(t):
    """MAIN's offset for the shot that starts at t in the cut: frame-exact from the claim shot's first frame,
    so the run's shots join with no repeated or skipped capture (B is not a whole number of frames)."""
    return (int(round(t * 60)) - int(round(B * 60))) / 60.0 + MAIN_SHIFT
# the burn -> story transition: its length (the bomb shot's last TR s), the story scrim (StoryScene)
TR = 0.3
SCRIM = np.array([0.039, 0.059, 0.078], np.float32) * 255.0
SCRIM_A = 0.97
# the dim runs over the first DIM_END of the transition, the stage over STAGE_FROM..1 (both cubic out):
# the burn is near the scrim before the stage shows, so the two never read as a double exposure
DIM_END = 0.4
STAGE_FROM = 0.25
# (name, start in the cut, length, segment, offset into the segment from its lift, rate)
SHOTS = [
    ("hook", 0.0, B, "late", 0.0, 1.0),
    ("claim", B, B, "main", _main(B), 1.0),
    ("invade", 2 * B, B, "main", _main(2 * B), 1.0),
    ("naval", 3 * B, B, "main", _main(3 * B), 1.0),
    ("cards", 4 * B, B, "main", _main(4 * B), 1.0),
    ("para", 5 * B, 0.75 * B, "main", _main(5 * B), 1.0),
    ("orbital", 5.75 * B, 0.75 * B, "main", _main(5.75 * B), 1.0),
    ("nuke", 6.5 * B, 0.5 * B, "main", NUKE_AT, 1.0),
    ("story", 7 * B, 2 * B, "story", STORY_LEAD, 1.0),
    ("timelapse", 9 * B, TLF, "late", TL_AT, TL_N),
    ("card", 9 * B + TLF, CARD, "late", TL_AT + TL_WALL, 1.0),
]
# the story's frame under the transition (not a shot of their own): its landing frame, held (the frames
# before it still show the scene's previous line, which would pop at the landing)
PRE = ("story_pre", 7 * B - TR, TR, "story", STORY_LEAD, 0.0)

# the call to action: per shot (kicker, title, kit icon, where). Where: (corner, dx, dy) from the safe
# margins ("bl" bottom-left, "tl" top-left, "br", "tr"), or ("at", x, y) the pill's top-left in 1080p
# pixels. Each spot is checked against the shot's frames (see TRAILER_NOTES.md).
PILLS = {
    "claim": ("Expand", "Claim your land", "city", ("bl", 330, 0)),  # open sea (Spain's name bottom-left)
    "invade": ("Attack", "Invade your neighbors", "attack", ("bl", 0, 0)),
    "naval": ("Naval", "Sail across the seas", "boat", ("tl", 0, 0)),  # Morocco's name bottom-left
    "cards": ("War cards", "Pick a war card", "crown", ("tl", 0, 0)),  # the card window, Morocco
    "para": ("Arsenal", "Drop paratroopers", "troops", ("bl", 0, 14)),  # Algeria right, Spain top-left
    "orbital": ("Arsenal", "Fire the orbital laser", "target", ("bl", 0, 0)),
    "nuke": ("Nukes", "Nuke your rivals", "hydrogen", ("bl", 0, 0)),
    "story": ("Campaign", "Play the story", "play", ("at", 336, 724)),  # the board's Gulf of Guinea
    "timelapse": ("World", "Take the whole world", "globe", ("br", 0, 0)),  # Indian Ocean; S. America left
}
# a pill waits this many frames into its shot when the Director's own cut comes that late (take8)
PILL_LAG = {"invade": 5, "naval": 2}
SAFE_X, SAFE_Y = 72, 60
PILL_IN, PILL_OUT = 8, 8
SLIDE = 26
# the clean preset's tokens (src/client/UI/UITheme.luau, "clean")
AMBER = (255, 181, 71)
INK = (26, 17, 5)
TEXT = (240, 244, 255)
GLASS = (13, 19, 38)
GLASS_A = 0.93
SHADOW = (0, 3, 10)
SHADOW_A = 0.45
PH, RAD, CHIP, CHIP_R, ICON_PX = 100, 14, 68, 12, 42
KICK_PX, TITLE_PX = 22, 44
PAD_L, GAP, PAD_R, STRIPE = 24, 20, 34, 5
MARGIN = 44  # room for the shadow around the panel

# Roblox's own corner buttons on a live 1080p screen (its logo and menu; no game can hide them)
CORNER = (0, 0, 132, 66)
LOGO = (37.5, 33.5, 22.0)
MENU = (68.0, 12.0, 119.0, 55.0)
BTN_PAD = 4.0
_fill = {}


def nframes(start, length):
    """A shot's frames: its ends rounded to the cut's frame grid (so every cut stays on its beat)."""
    return int(round((start + length) * FPS)) - int(round(start * FPS))


def opt(name):
    if name in sys.argv:
        i = sys.argv.index(name)
        if i + 1 < len(sys.argv):
            return sys.argv[i + 1]
    return None


def probe(video):
    p = subprocess.run([FF, "-hide_banner", "-i", video], capture_output=True, text=True)
    import re

    m = re.search(r"Video:.*?(\d{3,5})x(\d{3,5})", p.stderr)
    f = re.search(r"(\d+(?:\.\d+)?) fps", p.stderr)
    return int(m.group(1)), int(m.group(2)), float(f.group(1)) if f else 60.0


def luminance(video, frame):
    """Every capture's mean brightness inside the frame (quarter size, grey)."""
    x, y, w, h = frame
    qw, qh = max(16, w // 4), max(9, h // 4)
    p = subprocess.Popen([FF, "-hide_banner", "-loglevel", "error", "-i", video, "-vf",
                          f"crop={w}:{h}:{x}:{y},scale={qw}:{qh}:flags=area", "-fps_mode", "passthrough",
                          "-f", "rawvideo", "-pix_fmt", "gray", "-"], stdout=subprocess.PIPE)
    out = []
    size = qw * qh
    while True:
        b = p.stdout.read(size)
        if len(b) < size:
            break
        out.append(np.frombuffer(b, np.uint8).mean())
    p.wait()
    return np.array(out)


def lifts(times, lum):
    """The cover's lifts: the first bright picture after at least a second of black."""
    out = []
    dark_from = None
    for t, m in zip(times, lum):
        if m < 4:
            if dark_from is None:
                dark_from = t
        else:
            if m > 20 and dark_from is not None and t - dark_from >= 1.0:
                out.append(t)
            dark_from = None
    return out


def _corner_solver():
    if "solve" in _fill:
        return _fill
    from scipy.sparse import lil_matrix
    from scipy.sparse.linalg import splu

    x0, y0, x1, y1 = CORNER
    h, w = y1 - y0, x1 - x0
    yy, xx = np.mgrid[y0:y1, x0:x1].astype(np.float32)
    lx, ly, lr = LOGO
    mx0, my0, mx1, my1 = MENU
    mr = (my1 - my0) / 2
    cy = (my0 + my1) / 2
    sx = np.clip(xx, mx0 + mr, mx1 - mr)
    mask = (np.hypot(xx - lx, yy - ly) <= lr + BTN_PAD) | (np.hypot(xx - sx, yy - cy) <= mr + BTN_PAD)
    mask[0, :] = mask[-1, :] = False
    mask[:, 0] = mask[:, -1] = False
    idx = -np.ones((h, w), np.int64)
    pts = np.argwhere(mask)
    idx[mask] = np.arange(len(pts))
    a = lil_matrix((len(pts), len(pts)))
    nbrs = []
    for k, (r, c) in enumerate(pts):
        a[k, k] = 4.0
        known = []
        for dr, dc in ((-1, 0), (1, 0), (0, -1), (0, 1)):
            rr, cc = r + dr, c + dc
            if mask[rr, cc]:
                a[k, idx[rr, cc]] = -1.0
            else:
                known.append((rr, cc))
        nbrs.append(known)
    s = lil_matrix((len(pts), h * w))
    for k, known in enumerate(nbrs):
        for rr, cc in known:
            s[k, rr * w + cc] += 1.0
    _fill.update(solve=splu(a.tocsc()), s=s.tocsr(), pts=pts, h=h, w=w)
    return _fill


def patch_corner(src):
    """Roblox's corner buttons out: their pixels filled smoothly from the map around them."""
    f = _corner_solver()
    x0, y0, x1, y1 = CORNER
    box = src[y0:y1, x0:x1].astype(np.float64).reshape(-1, 3)
    vals = f["solve"].solve(f["s"] @ box)
    out = src.copy()
    sub = out[y0:y1, x0:x1]
    pts = f["pts"]
    sub[pts[:, 0], pts[:, 1]] = np.clip(vals, 0, 255).astype(np.uint8)
    return out


# ---------------------------------------------------------------------------------------------------
# the pills


def font_path(weight):
    """Builder Sans (the game's face) from the newest Roblox install; Montserrat / Inter as fallbacks."""
    roots = [os.path.expandvars(r"%LOCALAPPDATA%\Roblox\Versions"), r"C:\Program Files (x86)\Roblox\Versions",
             r"C:\Program Files\Roblox\Versions"]
    hits = []
    for r in roots:
        hits += glob.glob(os.path.join(r, "*", "content", "fonts", f"BuilderSans-{weight}.otf"))
    if hits:
        return max(hits, key=os.path.getmtime)
    for f in (f"Montserrat-{weight}.ttf", "Montserrat-SemiBold.ttf", "Inter-SemiBold.ttf"):
        for d in (r"C:\Windows\Fonts", os.path.expandvars(r"%LOCALAPPDATA%\Microsoft\Windows\Fonts")):
            if os.path.exists(os.path.join(d, f)):
                return os.path.join(d, f)
    raise SystemExit("no Builder Sans (Roblox install) and no Montserrat / Inter fallback")


def _rrect_mask(size, box, r, ss=4):
    """An anti-aliased rounded-rectangle mask (drawn ss times bigger, box-filtered down)."""
    w, h = size
    m = Image.new("L", (w * ss, h * ss), 0)
    x0, y0, x1, y1 = box
    ImageDraw.Draw(m).rounded_rectangle([x0 * ss, y0 * ss, x1 * ss - 1, y1 * ss - 1], r * ss, fill=255)
    return m.resize((w, h), Image.BOX)


def _layer(size, color, mask, alpha=1.0):
    lay = Image.new("RGBA", size, color + (0,))
    if alpha != 1.0:
        mask = mask.point(lambda v: int(round(v * alpha)))
    lay.putalpha(mask)
    return lay


def make_pill(kicker, title, icon):
    """-> RGBA (straight alpha) of the whole pill with its shadow, MARGIN px of room on every side."""
    fk = ImageFont.truetype(font_path("Bold"), KICK_PX)
    ft = ImageFont.truetype(font_path("ExtraBold"), TITLE_PX)
    tx = PAD_L + CHIP + GAP
    tw = max(fk.getbbox(kicker)[2], ft.getbbox(title)[2])
    pw = tx + tw + PAD_R
    size = (pw + 2 * MARGIN, PH + 2 * MARGIN)
    box = (MARGIN, MARGIN, MARGIN + pw, MARGIN + PH)
    shape = _rrect_mask(size, box, RAD)
    img = Image.new("RGBA", size, (0, 0, 0, 0))
    # soft shadow, down a little
    sh = Image.new("L", size, 0)
    sh.paste(shape, (0, 8))
    sh = sh.filter(ImageFilter.GaussianBlur(16))
    img = Image.alpha_composite(img, _layer(size, SHADOW, sh, SHADOW_A))
    # the navy glass, a faint sheen on its top half
    img = Image.alpha_composite(img, _layer(size, GLASS, shape, GLASS_A))
    sheen = Image.new("L", size, 0)
    sd = ImageDraw.Draw(sheen)
    for y in range(PH // 2):
        sd.line([(box[0], box[1] + y), (box[2], box[1] + y)], fill=int(14 * (1 - y / (PH / 2))))
    sheen = Image.fromarray(np.minimum(np.asarray(sheen), np.asarray(shape)).astype(np.uint8))
    img = Image.alpha_composite(img, _layer(size, (255, 255, 255), sheen))
    # the amber stripe on the left edge (clipped to the panel's corners)
    st = Image.new("L", size, 0)
    ImageDraw.Draw(st).rectangle([box[0], box[1], box[0] + STRIPE - 1, box[3]], fill=255)
    st = Image.fromarray(np.minimum(np.asarray(st), np.asarray(shape)).astype(np.uint8))
    img = Image.alpha_composite(img, _layer(size, AMBER, st))
    # the hairline edge
    inner = _rrect_mask(size, (box[0] + 1.5, box[1] + 1.5, box[2] - 1.5, box[3] - 1.5), RAD - 1.5)
    edge = Image.fromarray(np.clip(np.asarray(shape, np.int16) - np.asarray(inner, np.int16), 0, 255)
                           .astype(np.uint8))
    img = Image.alpha_composite(img, _layer(size, (255, 255, 255), edge, 0.14))
    # the amber icon chip with the kit icon in dark ink
    cx0 = box[0] + PAD_L
    cy0 = box[1] + (PH - CHIP) // 2
    chip = _rrect_mask(size, (cx0, cy0, cx0 + CHIP, cy0 + CHIP), CHIP_R)
    img = Image.alpha_composite(img, _layer(size, AMBER, chip))
    ic = Image.open(os.path.join(ICONS, f"{icon}.png")).convert("RGBA").resize((ICON_PX, ICON_PX), Image.LANCZOS)
    im = Image.new("L", size, 0)
    im.paste(ic.getchannel("A"), (cx0 + (CHIP - ICON_PX) // 2, cy0 + (CHIP - ICON_PX) // 2))
    img = Image.alpha_composite(img, _layer(size, INK, im))
    # the words: the kicker (amber) over the title (white), the pair centred on the panel by cap heights
    kb, tb = fk.getbbox("H"), ft.getbbox("H")
    cap_k, cap_t = kb[3] - kb[1], tb[3] - tb[1]
    gap = 11
    top = box[1] + (PH - (cap_k + gap + cap_t)) / 2 - 3
    base_k = top + cap_k
    base_t = base_k + gap + cap_t
    for text, f, base, col in ((kicker, fk, base_k, AMBER), (title, ft, base_t, TEXT)):
        m = Image.new("L", size, 0)
        ImageDraw.Draw(m).text((box[0] + tx, round(base)), text, font=f, fill=255, anchor="ls")
        img = Image.alpha_composite(img, _layer(size, col, m))
    return img


def pill_place(img, where):
    """-> the pill image's top-left (with its MARGIN) in the frame."""
    pw, ph = img.size[0] - 2 * MARGIN, img.size[1] - 2 * MARGIN
    kind, a, b = where
    if kind == "at":
        x, y = a, b
    else:
        x = SAFE_X + a if kind[1] == "l" else W - SAFE_X - pw + a
        y = SAFE_Y + b if kind[0] == "t" else H - SAFE_Y - ph + b
    return int(x) - MARGIN, int(y) - MARGIN


class Pill:
    def __init__(self, kicker, title, icon, where, n_frames, out_end, lag=0):
        img = make_pill(kicker, title, icon)
        a = np.asarray(img).astype(np.float32)
        self.rgb = a[..., :3]
        self.alpha = a[..., 3:4] / 255.0
        self.x, self.y = pill_place(img, where)
        self.w, self.h = img.size
        self.n = n_frames
        self.out_end = out_end  # the frame (in the shot) the pill is gone by
        self.lag = lag  # the frame (in the shot) it starts to come in
        self.img = img

    def state(self, j):
        """-> (opacity, y offset) at frame j of the shot."""
        j -= self.lag
        if j < 0:
            return 0.0, 0
        if j < PILL_IN:
            u = (j + 1) / PILL_IN
            e = 1 - (1 - u) ** 3
            return e, round(SLIDE * (1 - e))
        k = self.out_end - (j + self.lag)  # frames left before it is gone
        if k <= 0:
            return 0.0, 0
        if k <= PILL_OUT:
            u = (k - 1) / PILL_OUT
            e = 1 - (1 - u) ** 3
            return e, round(SLIDE * (1 - e))
        return 1.0, 0

    def draw(self, frame, j):
        a, dy = self.state(j)
        if a <= 0.001:
            return frame
        out = frame if frame.flags.writeable else frame.copy()
        x0, y0 = self.x, self.y + dy
        fx0, fy0 = max(0, x0), max(0, y0)
        fx1, fy1 = min(W, x0 + self.w), min(H, y0 + self.h)
        sub = out[fy0:fy1, fx0:fx1].astype(np.float32)
        px0, py0 = fx0 - x0, fy0 - y0
        al = self.alpha[py0:py0 + (fy1 - fy0), px0:px0 + (fx1 - fx0)] * a
        rgb = self.rgb[py0:py0 + (fy1 - fy0), px0:px0 + (fx1 - fx0)]
        out[fy0:fy1, fx0:fx1] = np.clip(sub * (1 - al) + rgb * al + 0.5, 0, 255).astype(np.uint8)
        return out


def make_pills():
    pills = {}
    for k, (name, start, length, *_r) in enumerate(SHOTS):
        if name not in PILLS:
            continue
        n = nframes(start, length)
        # (the bomb's pill leaves as the scrim comes in: its slide out runs on the dimming burn)
        out_end = n - (int(round(TR * FPS)) - PILL_OUT if name == "nuke" else 0)
        kicker, title, icon, where = PILLS[name]
        pills[k] = Pill(kicker, title, icon, where, n, out_end, PILL_LAG.get(name, 0))
    return pills


# ---------------------------------------------------------------------------------------------------
# the burn -> story transition


def _cubic_out(u):
    u = min(1.0, max(0.0, u))
    return 1 - (1 - u) ** 3


def transition(burn, story, f, n, flash):
    """Frame f of n: the burn (with its pill) dims to the story scrim's colour; the story stage scales
    0.96 -> 1.0 and fades in over it (cubic out), landing (scale 1, opaque) on the frame after the last."""
    u = f / n
    dim = SCRIM_A * _cubic_out(u / DIM_END)
    base = burn.astype(np.float32) * (1 - dim) + SCRIM * dim
    if flash and f < 2:
        wv = (0.85, 0.4)[f]
        base = base * (1 - wv) + 255.0 * wv
    e = _cubic_out((u - STAGE_FROM) / (1 - STAGE_FROM))
    if e > 0:
        s = 0.96 + 0.04 * e
        sw, sh = int(round(W * s)), int(round(H * s))
        st = np.asarray(Image.fromarray(story).resize((sw, sh), Image.LANCZOS)).astype(np.float32)
        x0, y0 = (W - sw) // 2, (H - sh) // 2
        sub = base[y0:y0 + sh, x0:x0 + sw]
        base[y0:y0 + sh, x0:x0 + sw] = sub * (1 - e) + st * e
    return np.clip(base + 0.5, 0, 255).astype(np.uint8)


# ---------------------------------------------------------------------------------------------------
# the plan and the render


def _marks_cached(video, marks, frame):
    """film.read_marks + luminance, cached beside the take (keyed by its size and time)."""
    st = os.stat(video)
    key = f"{st.st_size}:{int(st.st_mtime)}:{marks}:{frame}"
    cache = video + ".plan.npz"
    if os.path.exists(cache):
        z = np.load(cache, allow_pickle=False)
        if str(z["key"]) == key:
            return z["vals"], z["lum"]
    import film

    vals = film.read_marks(video, marks) if marks else np.zeros(0, np.int64)
    lum = luminance(video, frame)
    np.savez(cache, key=np.array(key), vals=vals, lum=lum)
    return vals, lum


def plan(video, frame, marks, fps):
    """-> (per shot, then the story's frames under the transition: the capture index of every frame),
    the lifts, a pacing report."""
    vals, lum = _marks_cached(video, marks, frame)
    if marks:
        import film

        keep = film.unique(vals)
        times = [v / 60.0 for v, _ in keep]
        caps = [i for _, i in keep]
        lum = np.array([lum[i] if i < len(lum) else 0 for i in caps])
    else:
        n = len(lum)
        times = [i / fps for i in range(n)]
        caps = list(range(n))
    ls = lifts(times, lum)
    print("lifts (s):", [round(t, 3) for t in ls])
    if len(ls) < 3:
        raise SystemExit("need three lifts (main, story, late)")
    seg = {"main": ls[0], "story": ls[1], "late": ls[2]}
    picks = []
    report = []
    for name, start, length, sname, off, rate in SHOTS + [PRE]:
        nfr = nframes(start, length)
        lst = []
        miss = 0
        for k in range(nfr):
            target = seg[sname] + off + k / FPS * rate
            j = bisect.bisect_left(times, target)
            if j >= len(times):
                j = len(times) - 1
            elif j > 0 and abs(times[j - 1] - target) <= abs(times[j] - target):
                j -= 1
            if abs(times[j] - target) > 0.5 / FPS * rate + 1e-6:
                miss += 1
            lst.append(caps[j])
        reps = sum(1 for a, b in zip(lst, lst[1:]) if a == b)
        if picks and name != PRE[0] and picks[-1] and lst and picks[-1][-1] == lst[0]:
            reps += 1  # the same capture on both sides of the join with the shot before
        picks.append(lst)
        report.append(f"{name:10} {start:6.2f}-{start + length:6.2f} s  {nfr:4d} frames  "
                      f"{reps} repeated ({100.0 * reps / max(1, nfr - 1):.1f}%), {miss} off their time")
    return picks, ls, report


def render(video, frame, picks, out, music, music_at, corner, flash, pills):
    """One decode pass over the take (only the captures the cut uses; graded there), each shot into its
    own intermediate with its pill and the transition, then the cut: the shots in order and the music."""
    x, y, w, h = frame
    need = sorted(set(i for lst in picks for i in lst))
    tmp = tempfile.mkdtemp(prefix="cec_cut_")
    expr = "+".join(f"eq(n\\,{i})" for i in need)
    fscript = os.path.join(tmp, "filter.txt")
    with open(fscript, "w", newline="") as f:
        f.write(f"select={expr},crop={w}:{h}:{x}:{y},scale={W}:{H}:flags=lanczos,format=yuv444p,"
                f"eq=saturation=1.10:contrast=1.04,unsharp=5:5:0.4")
    reader = subprocess.Popen([FF, "-hide_banner", "-loglevel", "error", "-i", video, "-/vf", fscript,
                               "-fps_mode", "passthrough", "-f", "rawvideo", "-pix_fmt", "rgb24", "-"],
                              stdout=subprocess.PIPE)
    n_shots = len(SHOTS)
    nuke = [s[0] for s in SHOTS].index("nuke")
    pre = n_shots  # the story's frames under the transition
    nt = int(round(TR * FPS))
    parts = []
    writers = []
    for k in range(n_shots):
        path = os.path.join(tmp, f"shot{k}.mkv")
        parts.append(path)
        writers.append(subprocess.Popen([FF, "-hide_banner", "-loglevel", "error", "-y", "-f", "rawvideo",
                                         "-pix_fmt", "rgb24", "-s", f"{W}x{H}", "-r", str(FPS), "-i", "-",
                                         "-c:v", "libx264", "-preset", "veryfast", "-crf", "8",
                                         "-pix_fmt", "yuv444p", path], stdin=subprocess.PIPE))

    def finish(k, j, arr):
        p = pills.get(k)
        return p.draw(arr, j) if p is not None else arr

    tail, story_pre = {}, {}
    pos = [0] * len(picks)
    size = W * H * 3
    for i in need:
        b = reader.stdout.read(size)
        if len(b) < size:
            raise SystemExit(f"the take ran out before capture {i}")
        src = None
        for k, lst in enumerate(picks):
            while pos[k] < len(lst) and lst[pos[k]] == i:
                if src is None:
                    src = np.frombuffer(b, np.uint8).reshape(H, W, 3)
                    if corner:
                        src = patch_corner(src)
                j = pos[k]
                if k == pre:
                    story_pre[j] = src
                elif k == nuke and j >= len(lst) - nt:
                    tail[j] = finish(k, j, src)
                else:
                    writers[k].stdin.write(finish(k, j, src).tobytes())
                pos[k] += 1
    reader.wait()
    n_nuke = len(picks[nuke])
    for j in sorted(tail):
        f = j - (n_nuke - nt)
        writers[nuke].stdin.write(transition(tail[j], story_pre[f], f, nt, flash).tobytes())
    for wr in writers:
        wr.stdin.close()
        wr.wait()
    lst_path = os.path.join(tmp, "parts.txt")
    with open(lst_path, "w", newline="") as f:
        for p in parts:
            f.write(f"file '{p}'\n")
    audio_in = ["-ss", f"{music_at:.4f}", "-t", f"{DUR:.3f}", "-i", music] if music else \
        ["-f", "lavfi", "-t", f"{DUR:.3f}", "-i", "anullsrc=r=48000:cl=stereo"]
    subprocess.run([FF, "-hide_banner", "-loglevel", "error", "-y", "-f", "concat", "-safe", "0", "-i", lst_path,
                    *audio_in, "-map", "0:v", "-map", "1:a",
                    "-af", f"afade=t=in:d=0.03,afade=t=out:st={DUR - 1.2:.2f}:d=1.2",
                    "-c:v", "libx264", "-preset", "slow", "-crf", "16", "-pix_fmt", "yuv420p", "-r", str(FPS),
                    "-c:a", "aac", "-b:a", "256k", "-t", f"{DUR:.3f}", "-movflags", "+faststart", out],
                   check=True)
    for p in parts + [lst_path, fscript]:
        os.remove(p)
    os.rmdir(tmp)


# ---------------------------------------------------------------------------------------------------
# the sheet and stills


def grab(video, frames):
    """-> {frame index: rgb array} of the cut (one decode)."""
    expr = "+".join(f"eq(n\\,{i})" for i in sorted(frames))
    p = subprocess.run([FF, "-hide_banner", "-loglevel", "error", "-i", video, "-vf", f"select={expr}",
                        "-fps_mode", "passthrough", "-f", "rawvideo", "-pix_fmt", "rgb24", "-"], capture_output=True)
    a = np.frombuffer(p.stdout, np.uint8).reshape(-1, H, W, 3)
    return dict(zip(sorted(frames), a))


def sheet_frames():
    """-> [(cut frame, label)]: every pill at its middle, then 6 frames across the transition."""
    out = []
    pills = {name: k for k, (name, *_r) in enumerate(SHOTS) if name in PILLS}
    for name, k in pills.items():
        start, length = SHOTS[k][1], SHOTS[k][2]
        n = nframes(start, length) - (int(round(TR * FPS)) - PILL_OUT if name == "nuke" else 0)
        fr = int(round(start * FPS)) + n // 2
        out.append((fr, f"{fr / FPS:5.2f} s  {PILLS[name][1]}"))
    land = int(round(7 * B * FPS))
    nt = int(round(TR * FPS))
    for i in range(6):
        fr = land - nt + round(i * nt / 5)
        out.append((fr, f"{fr / FPS:5.2f} s  transition {fr - land:+d} f"))
    return out


def stills(out, sheet, still_dir):
    if sheet:
        items = sheet_frames()
        got = grab(out, [f for f, _ in items])
        tw, th, lab = 576, 324, 26
        cols = 5
        rows = (len(items) + cols - 1) // cols
        img = Image.new("RGB", (cols * (tw + 8) + 8, rows * (th + lab + 8) + 8), (12, 14, 18))
        d = ImageDraw.Draw(img)
        fnt = ImageFont.truetype(font_path("Bold"), 18)
        for k, (fr, label) in enumerate(items):
            x, y = 8 + (k % cols) * (tw + 8), 8 + (k // cols) * (th + lab + 8)
            img.paste(Image.fromarray(got[fr]).resize((tw, th), Image.LANCZOS), (x, y))
            d.text((x + 4, y + th + 3), label, font=fnt, fill=(230, 232, 240))
        img.save(sheet)
        print("sheet", sheet)
    if still_dir:
        os.makedirs(still_dir, exist_ok=True)
        for name, t in (("hook", 1.4), ("timelapse_mid", 9 * B + TLF / 2), ("end_card", DUR - 0.5)):
            path = os.path.join(still_dir, f"{name}.png")
            subprocess.run([FF, "-hide_banner", "-loglevel", "error", "-y", "-ss", f"{t:.3f}", "-i", out,
                            "-frames:v", "1", path], check=True)
            print("still", path)


def main():
    frame_s = opt("--frame")
    marks_s = opt("--marks")
    music = opt("--music")
    music_at = float(opt("--music-at") or 0.0)
    fps = float(opt("--fps") or 0)
    sheet, still_dir = opt("--sheet"), opt("--stills")
    vals = {frame_s, marks_s, music, opt("--music-at"), opt("--fps"), sheet, still_dir}
    args = [a for a in sys.argv[1:] if not a.startswith("--") and a not in vals]
    video = args[0]
    out = args[1] if len(args) > 1 else os.path.join(OUT_DIR, "CEC_Trailer.mp4")
    os.makedirs(os.path.dirname(os.path.abspath(out)), exist_ok=True)
    vw, vh, vfps = probe(video)
    frame = tuple(int(v) for v in frame_s.replace(",", " ").split()) if frame_s else (0, 0, vw, vh)
    marks = tuple(int(v) for v in marks_s.split()) if marks_s else None
    flash = "--flash" in sys.argv
    print(f"take {vw}x{vh} at {vfps:g} fps, frame {frame}, {'film marks' if marks else 'real time'}, "
          f"font {font_path('ExtraBold')}, flash {flash}")
    picks, ls, report = plan(video, frame, marks, fps or vfps)
    print("\n".join(report))
    with open(out + ".pace.txt", "w", newline="") as f:
        f.write(f"take {video}\nframe {frame}\nlifts {ls}\nflash {flash}\n" + "\n".join(report) + "\n")
    pills = {} if "--no-pills" in sys.argv else make_pills()
    render(video, frame, picks, out, music, music_at, "--corner" in sys.argv, flash, pills)
    print("wrote", out, f"({DUR:.2f} s)")
    stills(out, sheet, still_dir)


if __name__ == "__main__":
    main()
