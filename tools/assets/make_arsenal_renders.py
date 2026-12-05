#!/usr/bin/env python3
"""Renders for the Arsenal's shop cards (2026-10-04): item renders, so the cards' images and backgrounds
are less plain.

Each item is a 3D model generated in Studio (Roblox's text-to-mesh, MODELS below: the published
model asset of each and the start of the prompt that made it). The first set was toy-style on
purpose ("a giant chubby cartoon rocket") and came out too childlike (2026-10-05). This set is
military hardware (dark steel, hazard stripes, a jet, an armoured soldier), photographed as metal
under a low sun with the sky reflected in it.
This script photographs them in a Studio window in Edit mode and cuts them out:

  1. the model alone at the origin, lit, in front of a big flat unlit backdrop; one capture with
     the backdrop white and one with it black (tools/studio.py shot);
  2. difference matting: alpha = 1 - (white - black) / (backdrop white - backdrop black), colour =
     the black capture / alpha -- an exact cut-out with soft edges, whatever the model's colours;
  3. cropped, scaled to fit RENDER_PX, saved as assets/arsenal/renders/<key>.png, and shown together
     on build/arsenal_renders_sheet.png.

The window's Lighting and camera are put back afterwards, exactly (the game needs its flat lighting).
The models must be in the window's Workspace, in the folder AR_models or at its top (names starting
with MODELS[key].name). They are photographed far above the map (STAGE), so nothing else of the
place is in frame and nothing of the place is moved. Upload with tools/assets/make_arsenal_art.py
--upload (this fork: only the lead uploads; --stage copies the PNGs and a manifest for them).

(this fork, round 7) The six round-5 units and the war cards' two boosters were added (models
generated in Studio with generate_mesh 2026-12-04).

Usage: STUDIO_MATCH=<place> python tools/assets/make_arsenal_renders.py [--only key,key] [--stage DIR]
"""
import argparse
import json
import os
import shutil
import subprocess
import sys

import numpy as np
from PIL import Image

ROOT = os.path.abspath(os.path.join(os.path.dirname(__file__), "..", ".."))
OUT = os.path.join(ROOT, "assets", "arsenal", "renders")
TMP = os.path.join(ROOT, "build", "arsenal_renders")
# (this fork: the interpreter running this script; upstream had a macOS venv path)
PY = sys.executable
STUDIO = os.path.join(ROOT, "tools", "studio.py")
RENDER_PX = 384

# key -> the generated model: the start of its name in the Workspace, its published model asset,
# and how it is turned for the photograph (yaw, pitch in degrees; zoom > 1 = closer)
# metal: False for cloth and skin (the rest is photographed as metal); squad: the model stands
# three times, in a wedge; gain: its colours are multiplied (a model too dark for a dark card)
MODELS = {
    "mega": {"name": "massive heavy doomsday missile", "asset": 140147347197976, "yaw": 20, "pitch": 0, "roll": -16},
    "scatter": {"name": "realistic MIRV cluster", "asset": 124553848020361, "yaw": 30, "pitch": 0, "roll": -14},
    "reinforce": {"name": "one elite commando", "asset": 108690433470316, "yaw": 196, "pitch": 0, "metal": False, "squad": 3},
    "artillery": {"name": "realistic self-propelled heavy artillery", "asset": 112552977969618, "yaw": 225, "pitch": 0},
    "airfield": {"name": "realistic stealth bomber", "asset": 128851381282933, "yaw": 140, "pitch": 0, "roll": 10, "gain": 1.5},
    "railgun": {"name": "futuristic military railgun", "asset": 106015106387234, "yaw": 30, "pitch": 0},
    "stars2x": {"name": "military general's rank insignia", "asset": 124545561339246, "yaw": 15, "pitch": 0},
    "reload2x": {"name": "open military ammunition crate", "asset": 86144658933946, "yaw": 225, "pitch": 0},
    # (this fork, round 7) generated in Studio 2026-12-04 with generate_mesh (text-to-mesh publishes the
    # model as an asset itself: those ids); the names are the Workspace models' names in AR_models (the
    # models were deleted from the place after the shoot: Studio MCP insert_asset brings one back).
    # Prompts: paratroopers "realistic military paratrooper soldier descending under a fully open round
    # olive green parachute canopy..."; emp "electromagnetic pulse warhead, dark gunmetal cylinder with
    # copper coils and a glowing cyan core, steel fins with gold trim"; orbital "space laser weapon
    # satellite with two wide blue solar panel wings..."; fortress "armored military fortress stronghold
    # with thick concrete walls, steel armor plates, corner towers and a heavy cannon turret on top, gold
    # trim"; commandos "elite commando soldier in black tactical armor, helmet with night vision goggles,
    # holding a rifle"; eraser "doomsday super weapon missile, sleek white ceramic and dark steel..."; card_luck
    # "military insignia badge, dark steel shield with a polished gold four-leaf clover in the centre,
    # golden laurel wreath around the shield, metallic"; card_extra "four tall card-shaped dark steel plates
    # fanned out like a hand of cards, each with a polished gold frame border and a round gem in its centre"
    "paratroopers": {"name": "AR_paratroopers", "asset": 76457703165256, "yaw": 20, "pitch": 0},
    "emp": {"name": "AR_emp", "asset": 84324007491940, "yaw": 30, "pitch": 0, "roll": -14, "pre": -90},
    "orbital": {"name": "AR_orbital", "asset": 129415027968829, "yaw": 35, "pitch": 0},
    "fortress": {"name": "AR_fortress", "asset": 100782744385247, "yaw": 35, "pitch": 0},
    "commandos": {"name": "AR_commandos", "asset": 104264870713963, "yaw": 200, "pitch": 0, "metal": False, "gain": 1.35},
    "eraser": {"name": "AR_eraser", "asset": 111776800377985, "yaw": 20, "pitch": 0, "roll": -16},
    "card_luck": {"name": "AR_card_luck", "asset": 124495020563859, "yaw": 180, "pitch": 0},
    "card_extra": {"name": "AR_card_extra", "asset": 120330262211820, "yaw": 0, "pitch": 0},
}

SETUP = r'''
local Lighting = game:GetService("Lighting")
local key, prefix, yaw, pitch, roll, shade, metal, squad, zoom, pre = "%s", "%s", %f, %f, %f, "%s", %s, %d, %f, %f
-- (this fork) the photo stage, far above the map: nothing of the place is in frame or moved
local STAGE = Vector3.new(0, 10000, 0)
local SAVE = { "Brightness", "ClockTime", "GeographicLatitude", "Ambient", "OutdoorAmbient",
	"EnvironmentDiffuseScale", "EnvironmentSpecularScale", "GlobalShadows", "ExposureCompensation" }
local cam = workspace.CurrentCamera
if Lighting:GetAttribute("AR_saved") == nil then
	-- what this changes, once, so RESTORE puts it back exactly
	for _, k in SAVE do
		Lighting:SetAttribute("AR_" .. k, (Lighting :: any)[k])
	end
	Lighting:SetAttribute("AR_cam", cam.CFrame)
	Lighting:SetAttribute("AR_focus", cam.Focus)
	Lighting:SetAttribute("AR_fov", cam.FieldOfView)
	Lighting:SetAttribute("AR_saved", true)
end
-- a low sun over a dim ambient, and the sky reflected in the metal
Lighting.Brightness = 3.2
Lighting.ClockTime = 15.6
Lighting.GeographicLatitude = 35
Lighting.Ambient = Color3.fromRGB(62, 66, 82)
Lighting.OutdoorAmbient = Color3.fromRGB(78, 84, 104)
Lighting.EnvironmentDiffuseScale = 0
Lighting.EnvironmentSpecularScale = 1
Lighting.GlobalShadows = false
Lighting.ExposureCompensation = 0
-- (bloom would spill the white backdrop over the model's edge)
for _, e in Lighting:GetChildren() do
	if e:IsA("PostEffect") and e.Enabled then
		e.Enabled = false
		e:SetAttribute("AR_off", true)
	end
end
-- (this fork: the place has an Atmosphere; its haze would tint model and backdrop differently)
for _, a in Lighting:GetChildren() do
	if a:IsA("Atmosphere") and a:GetAttribute("AR_density") == nil then
		a:SetAttribute("AR_density", a.Density)
		a:SetAttribute("AR_haze", a.Haze)
		a:SetAttribute("AR_glare", a.Glare)
		a.Density, a.Haze, a.Glare = 0, 0, 0
	end
end
game:GetService("Selection"):Set({})
local old = workspace:FindFirstChild("AR_subject")
if old then
	old:Destroy()
end
local folder = workspace:FindFirstChild("AR_models")
local pool = if folder then folder:GetChildren() else workspace:GetChildren()
local target = nil
for i, c in pool do
	if c:IsA("Model") then
		if target == nil and string.sub(c.Name, 1, #prefix) == prefix then
			target = c
		elseif folder ~= nil then
			-- (the other models of the folder wait well under the stage, out of frame)
			c:PivotTo(CFrame.new(STAGE + Vector3.new(i * 60, -3000, 0)))
		end
	end
end
if target == nil then
	return "missing " .. key
end
for _, d in target:GetDescendants() do
	if d:IsA("BasePart") then
		d.Anchored = true
		d.CastShadow = false
		if metal ~= nil then
			d.Material = if metal then Enum.Material.Metal else Enum.Material.Plastic
		end
	end
end
if squad > 1 then
	-- the one model three times: a leader and two behind its shoulders
	local _, s = target:GetBoundingBox()
	local spots = { Vector3.zero, Vector3.new(-s.X * 0.78, 0, s.Z * 1.1), Vector3.new(s.X * 0.78, 0, s.Z * 1.1) }
	local group = Instance.new("Model")
	group.Name = "AR_subject"
	target:PivotTo(CFrame.new())
	for i = 1, squad do
		local c = target:Clone()
		c:PivotTo(CFrame.new(spots[i]))
		c.Parent = group
	end
	group.Parent = workspace
	target:PivotTo(CFrame.new(STAGE + Vector3.new(0, -3000, 0)))
	target = group
end
target:PivotTo(CFrame.new())
local _, size0 = target:GetBoundingBox()
-- (`pre`: a turn about X first, to stand up a model generated lying down, so `roll` leans it)
target:PivotTo(CFrame.Angles(0, math.rad(yaw), 0) * CFrame.Angles(math.rad(pitch), 0, math.rad(roll))
	* CFrame.Angles(math.rad(pre), 0, 0))
local cf, size = target:GetBoundingBox()
target:PivotTo(target:GetPivot() - cf.Position + STAGE)
local radius = size0.Magnitude / 2
cam.FieldOfView = 20
local dir = Vector3.new(0.0, 0.32, 1).Unit
local dist = radius / math.sin(math.rad(10)) * 1.08 / zoom
cam.CFrame = CFrame.lookAt(STAGE + dir * dist, STAGE)
cam.Focus = CFrame.new(STAGE)
local back = workspace:FindFirstChild("AR_backdrop")
if back == nil then
	back = Instance.new("Part")
	back.Name = "AR_backdrop"
	back.Anchored = true
	back.CastShadow = false
	back.Material = Enum.Material.Neon
	back.Size = Vector3.new(600, 600, 1)
	back.Parent = workspace
end
back.CFrame = CFrame.lookAt(STAGE - dir * 80, STAGE)
back.Color = if shade == "white" then Color3.new(1, 1, 1) else Color3.new(0, 0, 0)
return "ok " .. key .. " " .. shade .. " r=" .. string.format("%%.1f", radius)
'''

RESTORE = r'''
local Lighting = game:GetService("Lighting")
if Lighting:GetAttribute("AR_saved") ~= nil then
	for _, k in { "Brightness", "ClockTime", "GeographicLatitude", "Ambient", "OutdoorAmbient",
		"EnvironmentDiffuseScale", "EnvironmentSpecularScale", "GlobalShadows", "ExposureCompensation" } do
		local v = Lighting:GetAttribute("AR_" .. k)
		if v ~= nil then
			(Lighting :: any)[k] = v
		end
		Lighting:SetAttribute("AR_" .. k, nil)
	end
	local cam = workspace.CurrentCamera
	cam.FieldOfView = Lighting:GetAttribute("AR_fov") or 70
	cam.CFrame = Lighting:GetAttribute("AR_cam") or cam.CFrame
	cam.Focus = Lighting:GetAttribute("AR_focus") or cam.Focus
	for _, k in { "AR_cam", "AR_focus", "AR_fov", "AR_saved" } do
		Lighting:SetAttribute(k, nil)
	end
end
for _, e in Lighting:GetChildren() do
	if e:GetAttribute("AR_off") then
		e.Enabled = true
		e:SetAttribute("AR_off", nil)
	end
	if e:IsA("Atmosphere") and e:GetAttribute("AR_density") ~= nil then
		e.Density = e:GetAttribute("AR_density")
		e.Haze = e:GetAttribute("AR_haze")
		e.Glare = e:GetAttribute("AR_glare")
		e:SetAttribute("AR_density", nil)
		e:SetAttribute("AR_haze", nil)
		e:SetAttribute("AR_glare", nil)
	end
end
for _, name in { "AR_backdrop", "AR_subject" } do
	local b = workspace:FindFirstChild(name)
	if b then
		b:Destroy()
	end
end
return "restored"
'''


def setup(key, shade):
    m = MODELS[key]
    metal = m.get("metal", True)
    metal = "nil" if metal is None else ("true" if metal else "false")
    return SETUP % (key, m["name"], m.get("yaw", 0), m.get("pitch", 0), m.get("roll", 0), shade, metal,
                    m.get("squad", 1), m.get("zoom", 1.0), m.get("pre", 0))


def luau(code):
    p = subprocess.run([PY, STUDIO, "luau", "Edit", "-"], input=code, capture_output=True, text=True)
    return (p.stdout + p.stderr).strip()


def shot(path):
    subprocess.run([PY, STUDIO, "shot", path], capture_output=True, text=True, check=True)


def matte(white_path, black_path, gain=1.0):
    w = np.asarray(Image.open(white_path).convert("RGB"), dtype=np.float64) / 255.0
    b = np.asarray(Image.open(black_path).convert("RGB"), dtype=np.float64) / 255.0
    # the backdrop's own colours, from the frame's corners
    h, wd = w.shape[:2]
    k = 24
    wb = np.median(np.concatenate([w[:k, :k].reshape(-1, 3), w[:k, -k:].reshape(-1, 3)]), axis=0)
    bb = np.median(np.concatenate([b[:k, :k].reshape(-1, 3), b[:k, -k:].reshape(-1, 3)]), axis=0)
    span = np.maximum(wb - bb, 1e-3)
    alpha = 1.0 - np.clip(((w - b) / span).mean(axis=2), 0.0, 1.0)
    alpha = np.clip((alpha - 0.04) / 0.92, 0.0, 1.0)  # (JPEG noise off the backdrop; solid insides)
    rgb = np.clip((b - bb * (1.0 - alpha[..., None])) / np.maximum(alpha[..., None], 1e-3), 0.0, 1.0)
    out = np.dstack([np.clip(rgb * gain, 0.0, 1.0), alpha])
    img = Image.fromarray((out * 255.0 + 0.5).astype(np.uint8), "RGBA")
    # the model's box: from a coarse copy, so a stray speck of the mesh (text-to-mesh leaves some)
    # neither widens the frame nor stays in it
    k = 8
    hc, wc = h // k, wd // k
    coarse = alpha[: hc * k, : wc * k].reshape(hc, k, wc, k).mean(axis=(1, 3)) > 0.35
    solid = coarse.copy()
    solid[1:-1, 1:-1] &= coarse[:-2, 1:-1] | coarse[2:, 1:-1] | coarse[1:-1, :-2] | coarse[1:-1, 2:]
    ys, xs = np.nonzero(solid)
    if len(xs) == 0:
        return None
    ys, xs = ys * k, xs * k
    pad = 6 + k
    box = (max(xs.min() - pad, 0), max(ys.min() - pad, 0), min(xs.max() + k + pad, wd), min(ys.max() + k + pad, h))
    img = img.crop(box)
    s = RENDER_PX / max(img.size)
    return img.resize((max(1, round(img.size[0] * s)), max(1, round(img.size[1] * s))), Image.LANCZOS)


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("--only", default="")
    ap.add_argument("--stage", default="", help="copy the renders of --only here, with manifest.json (for the lead's upload)")
    ap.add_argument("--no-shoot", action="store_true", help="only the sheet / --stage, from the PNGs already made")
    args = ap.parse_args()
    only = {s for s in args.only.split(",") if s}
    os.makedirs(OUT, exist_ok=True)
    os.makedirs(TMP, exist_ok=True)
    done = []
    try:
        for key, m in MODELS.items():
            if args.no_shoot or (only and key not in only):
                continue
            paths = {}
            for shade in ("white", "black"):
                r = luau(setup(key, shade))
                if not r.startswith("ok"):
                    print(key, "->", r)
                    paths = None
                    break
                paths[shade] = os.path.join(TMP, f"{key}_{shade}.png")
                shot(paths[shade])
            if not paths:
                continue
            img = matte(paths["white"], paths["black"], m.get("gain", 1.0))
            if img is None:
                print(key, "-> nothing in frame")
                continue
            img.save(os.path.join(OUT, key + ".png"), optimize=True)
            done.append(key)
            print(key, img.size)
    finally:
        if not args.no_shoot:
            print(luau(RESTORE))
    keys = [k for k in MODELS if os.path.exists(os.path.join(OUT, k + ".png"))]
    sheet = Image.new("RGBA", (4 * 400, ((len(keys) + 3) // 4) * 400), (24, 30, 52, 255))
    for i, k in enumerate(keys):
        im = Image.open(os.path.join(OUT, k + ".png"))
        sheet.alpha_composite(im, ((i % 4) * 400 + (400 - im.size[0]) // 2, (i // 4) * 400 + (400 - im.size[1]) // 2))
    sheet.save(os.path.join(ROOT, "build", "arsenal_renders_sheet.png"))
    print("rendered", ", ".join(done), "-> build/arsenal_renders_sheet.png")
    if args.stage:
        # (this fork) staged for the lead's upload: the PNGs and where each id goes
        os.makedirs(args.stage, exist_ok=True)
        man = []
        for k in keys:
            if only and k not in only:
                continue
            src = os.path.join(OUT, k + ".png")
            shutil.copyfile(src, os.path.join(args.stage, "render_" + k + ".png"))
            w, h = Image.open(src).size
            man.append({"file": "render_" + k + ".png", "what": "Arsenal shop render of " + k + " (cut-out 3D model, no text)",
                        "goes_to": "src/shared/Assets/ArsenalArt.luau renders." + k + " = { id = <id>, w = %d, h = %d }" % (w, h),
                        "key": k, "w": w, "h": h})
        with open(os.path.join(args.stage, "manifest.json"), "w", encoding="utf-8") as f:
            json.dump(man, f, indent=2)
        print("staged", len(man), "->", args.stage)


if __name__ == "__main__":
    main()
