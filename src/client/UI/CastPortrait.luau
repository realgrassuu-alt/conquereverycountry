--!nonstrict
-- This fork: a character's portrait, alive. A bust of the character's real avatar (the R6 model
-- server/CastRigs built from Roblox's catalogue, see shared/Data/CastLooks) in a ViewportFrame:
--   * the mood of a line is the classic face it swaps to, plus how the head is held (angry: chin
--     down, smug: tilted, shock: back with a start);
--   * while they talk the head nods; a big portrait also breathes;
--   * the one who is not speaking is darker and a little smaller;
--   * the player is their own avatar's bust (Roblox's thumbnail of the account).
-- A small portrait (the radio card, a result line) is a head in a disc of the character's colour;
-- a big one (a cutscene, the mission's boss) is head and shoulders on nothing.
-- While the server has not built the character yet (the first seconds of a server), or could not,
-- UI/StoryCast's plate shows in its place and the bust takes over when the model arrives.
--
-- UI/StoryCast.portrait() makes these and UI/StoryCast.call() calls them: nobody else requires
-- this module, and it has exactly the plate's methods.
--   CastPortrait.new(size_px)          a W.Control with a square minimum size
--   :set_character(id | "player" | nil)   nil: nothing shown
--   :set_mood(mood?)                   one of Campaign.MOODS (nil = "calm")
--   :set_talking(on)   :set_dim(on)   :set_flip(on)   :set_size(px)
-- Not flipped, the character looks to the screen's right (it stands on the left); flipped, left.
local UITheme = require("./UITheme")
local W = require("./Widgets")
local UICtx = require("./UICtx")
local StoryCast = require("./StoryCast")
local Looks = UICtx.data("CastLooks")

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local ContentProvider = game:GetService("ContentProvider")

local CastPortrait = W.class(W.Control)

--- Up to this size (logical px) a portrait is a head in a disc; above it, a free bust.
CastPortrait.SMALL_PX = 110
--- From this size a portrait breathes while nobody talks (a small one only moves when it talks).
CastPortrait.LIVE_PX = 120
--- (round 6 perf) Breathing alone is posed this often (s), not every frame.
CastPortrait.IDLE_STEP_S = 1 / 20
--- The camera (studs; the model stands at the origin, its torso's middle at y = 0, facing -Z).
CastPortrait.FOV = 20
--- (seen in Studio 2026-12-03: the bust shows the hat to the waist with both shoulders inside the
--- frame, the head frame fills its disc)
CastPortrait.FRAME_BUST = { dist = 12.0, look_y = 0.85, cam_y = 1.3 }
--- A big portrait fades out towards its foot (no hard cut across the waist): opaque down to FADE_FROM
--- of its height, gone at FADE_TO.
CastPortrait.FADE_FROM = 0.6
CastPortrait.FADE_TO = 0.92
CastPortrait.FRAME_HEAD = { dist = 6.2, look_y = 1.62, cam_y = 1.78 }
--- How far the character is turned from the camera.
CastPortrait.YAW = math.rad(20)
--- The one who is not speaking.
CastPortrait.DIM_COLOR = Color3.fromRGB(96, 106, 128)
CastPortrait.DIM_SCALE = 0.92
CastPortrait.DIM_S = 0.18
--- A waiting portrait looks for its model this often (seconds).
CastPortrait.RETRY_S = 0.5
--- The player's own bust (Roblox's thumbnail; its side in px).
CastPortrait.PHOTO_PX = 420

local WHITE = Color3.new(1, 1, 1)
local DEG = math.pi / 180

--- How the head is held in each mood: pitch (+ = chin up), yaw, roll (radians), and what happens
--- the moment the mood starts: `punch` (the camera jumps in, 0..1) and `shake` (the head shakes).
local POSE = {
	calm = { pitch = 0.0, yaw = 0.0, roll = 0.0, punch = 0.0, shake = 0.0 },
	happy = { pitch = 4 * DEG, yaw = 0.0, roll = 6 * DEG, punch = 0.5, shake = 0.0 },
	angry = { pitch = -7 * DEG, yaw = 0.0, roll = 0.0, punch = 0.8, shake = 1.0 },
	shock = { pitch = 7 * DEG, yaw = 0.0, roll = 0.0, punch = 1.0, shake = 0.3 },
	smug = { pitch = 5 * DEG, yaw = 7 * DEG, roll = -8 * DEG, punch = 0.3, shake = 0.0 },
	sad = { pitch = -10 * DEG, yaw = -4 * DEG, roll = 5 * DEG, punch = 0.0, shake = 0.0 },
}

local function make(class: string, props: { [string]: any }, parent: Instance?): any
	local inst = Instance.new(class) :: any
	for k, v in props do
		inst[k] = v
	end
	if parent ~= nil then
		inst.Parent = parent
	end
	return inst
end

--- A model whose count never completes is taken anyway this long after it was first seen (something
--- of it that does not replicate must not keep the plate up for good).
CastPortrait.COUNT_GRACE_S = 3.0
local _first_seen: { [Instance]: number } = {}

--- The server's model of character `id` once ALL of it is here, or nil.
local function source(id: string): Model?
	local folder = ReplicatedStorage:FindFirstChild(Looks.FOLDER)
	local m = if folder ~= nil then folder:FindFirstChild(id) else nil
	if m == nil or not m:IsA("Model") then
		return nil
	end
	local n = m:GetAttribute("n")
	if type(n) == "number" and #m:GetDescendants() >= n then
		return m
	end
	local seen = _first_seen[m]
	if seen == nil then
		_first_seen[m] = os.clock()
		return nil
	end
	if os.clock() - seen >= CastPortrait.COUNT_GRACE_S and m:FindFirstChild("Head") ~= nil then
		return m
	end
	return nil
end

--- A character's faces, asked for once so a mood does not show an empty head while its face loads.
local _preloaded: { [string]: boolean } = {}
local function preload(id: string)
	if _preloaded[id] then
		return
	end
	_preloaded[id] = true
	local look = Looks.LOOKS[id]
	if look == nil then
		return
	end
	local list = {}
	for _, tex in look.moods do
		table.insert(list, "rbxassetid://" .. tostring(tex))
	end
	task.spawn(function()
		pcall(function()
			ContentProvider:PreloadAsync(list)
		end)
	end)
end

function CastPortrait.new(size: number?)
	local self = setmetatable({}, CastPortrait.__mt)
	W.Control._init(self)
	self:set_mouse_filter(W.MOUSE_IGNORE)
	self.size_flags_horizontal = W.SHRINK_CENTER
	self.size_flags_vertical = W.SHRINK_CENTER
	self._who = nil :: string?
	self._mood = "calm"
	self._talks = false
	self._dimmed = false
	self._flipped = false
	self._px = 96
	--- what is on show: "none" | "rig" | "photo" | "plate"
	self._kind = "none"
	self._rig = nil :: any
	self._waiting = false
	self._wait_t = 0.0
	self._t = math.random() * 10.0
	self._talk_k = 0.0
	self._dim_k = 0.0
	self._kick = 0.0
	self._pitch, self._yaw, self._roll = 0.0, 0.0, 0.0
	self._dirty = true

	-- the disc behind a small portrait (the character's colour)
	local disc = make("Frame", {
		Name = "Disc",
		BorderSizePixel = 0,
		BackgroundColor3 = UITheme.color3(UITheme.GLASS),
		AnchorPoint = Vector2.new(0.5, 0.5),
		Position = UDim2.fromScale(0.5, 0.5),
		Size = UDim2.fromScale(0.94, 0.94),
		Visible = false,
		ZIndex = 1,
	}, self.gui)
	make("UICorner", { CornerRadius = UDim.new(0.5, 0) }, disc)
	make("UIGradient", {
		Rotation = 90,
		Color = ColorSequence.new(WHITE, Color3.new(0.42, 0.42, 0.5)),
	}, disc)
	local ring = make("UIStroke", {
		ApplyStrokeMode = Enum.ApplyStrokeMode.Border,
		Color = WHITE,
		Thickness = 1.5,
	}, disc)
	-- the bust
	local vpf = make("ViewportFrame", {
		Name = "Bust",
		BackgroundTransparency = 1,
		BorderSizePixel = 0,
		AnchorPoint = Vector2.new(0.5, 0.5),
		Position = UDim2.fromScale(0.5, 0.5),
		Size = UDim2.fromScale(1, 1),
		Ambient = Color3.fromRGB(176, 178, 190),
		LightColor = Color3.fromRGB(255, 246, 232),
		Visible = false,
		ZIndex = 2,
	}, self.gui)
	local corner = make("UICorner", { CornerRadius = UDim.new(0, 0) }, vpf)
	local cam = make("Camera", { FieldOfView = CastPortrait.FOV }, vpf)
	vpf.CurrentCamera = cam
	-- the player: their own avatar
	local photo = make("ImageLabel", {
		Name = "Photo",
		BackgroundTransparency = 1,
		BorderSizePixel = 0,
		AnchorPoint = Vector2.new(0.5, 0.5),
		Position = UDim2.fromScale(0.5, 0.5),
		Size = UDim2.fromScale(1, 1),
		ScaleType = Enum.ScaleType.Fit,
		Visible = false,
		ZIndex = 2,
	}, self.gui)
	local photo_corner = make("UICorner", { CornerRadius = UDim.new(0, 0) }, photo)
	-- a big one's foot fades out
	local fade = NumberSequence.new({
		NumberSequenceKeypoint.new(0, 0),
		NumberSequenceKeypoint.new(CastPortrait.FADE_FROM, 0),
		NumberSequenceKeypoint.new(CastPortrait.FADE_TO, 1),
		NumberSequenceKeypoint.new(1, 1),
	})
	self._fades = {
		make("UIGradient", { Name = "Fade", Rotation = 90, Transparency = fade }, vpf),
		make("UIGradient", { Name = "Fade", Rotation = 90, Transparency = fade }, photo),
	}
	self._disc = disc
	self._ring = ring
	self._vpf = vpf
	self._corner = corner
	self._cam = cam
	self._photo = photo
	self._photo_corner = photo_corner
	self:_part(disc, "BackgroundTransparency", 0.0)
	self:_part(ring, "Transparency", 0.0)
	self:_part(vpf, "ImageTransparency", 1.0)
	self:_part(photo, "ImageTransparency", 1.0)
	self:set_size(size or 96)
	self:set_process(true)
	return self
end

-- ---------------------------------------------------------------------------------------------
-- What is on show
-- ---------------------------------------------------------------------------------------------

function CastPortrait._small(self): boolean
	return self._px <= CastPortrait.SMALL_PX
end

--- The disc, the corners and the frame for this size and this character.
function CastPortrait._dress(self)
	local small = self:_small()
	local shown = small and (self._kind == "rig" or self._kind == "photo")
	self._disc.Visible = shown
	if shown and self._who ~= nil then
		local i = StoryCast.info(self._who)
		self._disc.BackgroundColor3 = i.color
		self:_part(self._disc, "BackgroundTransparency", 0.62)
		self:_part(self._ring, "Transparency", if self._talks then 0.95 else 0.5)
		self._ring.Color = i.color:Lerp(WHITE, 0.35)
	end
	-- a small one is cut to its disc
	local r = UDim.new(if small then 0.5 else 0, 0)
	self._corner.CornerRadius = r
	self._photo_corner.CornerRadius = r
	local s = if small then 0.94 else 1.0
	self._vpf.Size = UDim2.fromScale(s, s)
	self._photo.Size = UDim2.fromScale(s, s)
	for _, g in self._fades do
		g.Enabled = not small
	end
	self._dirty = true
end

function CastPortrait._drop_rig(self)
	local rig = self._rig
	if rig ~= nil then
		self._rig = nil
		rig.model:Destroy()
	end
end

function CastPortrait._plate_node(self): any
	local p = self._plate
	if p == nil then
		p = StoryCast.plate(self._px)
		self._plate = p
		self:add_child(p)
		p:set_anchors_and_offsets_preset(W.PRESET_FULL_RECT)
	end
	return p
end

function CastPortrait._show(self, kind: string)
	self._kind = kind
	self._vpf.Visible = kind == "rig"
	self._photo.Visible = kind == "photo"
	local p = self._plate
	if kind == "plate" then
		p = self:_plate_node()
		p:set_size(self._px)
		p:set_character(self._who)
		p:set_talking(self._talks)
		p:set_visible(true)
	elseif p ~= nil then
		p:set_visible(false)
	end
	self:_apply_dim()
	self:_dress()
end

--- The server's model of the character, cloned into the viewport. False while it is not here.
function CastPortrait._try_rig(self): boolean
	local id = self._who
	if id == nil then
		return false
	end
	local src = source(id)
	if src == nil then
		return false
	end
	local model = src:Clone()
	local head = model:FindFirstChild("Head")
	if head == nil or not head:IsA("BasePart") then
		model:Destroy()
		return false
	end
	-- what nods: the head and what sits on it
	local nods = { { part = head, cf = head.CFrame } }
	for _, acc in model:GetChildren() do
		if acc:IsA("Accessory") then
			local handle = acc:FindFirstChild("Handle")
			if handle ~= nil and handle:IsA("BasePart") and handle:GetAttribute("on") == "Head" then
				table.insert(nods, { part = handle, cf = handle.CFrame })
			end
		end
	end
	local face = head:FindFirstChild("face") or head:FindFirstChildWhichIsA("Decal")
	local neck = CFrame.new(head.Position - Vector3.new(0, head.Size.Y * 0.5, 0))
	self:_drop_rig()
	model.Parent = self._vpf
	self._rig = { model = model, nods = nods, face = face, neck = neck, neck_inv = neck:Inverse() }
	self._waiting = false
	preload(id)
	self:_apply_face()
	-- the head starts where its mood holds it: nobody is seen swinging into place
	local pose = POSE[self._mood] or POSE.calm
	self._pitch, self._yaw, self._roll = pose.pitch, pose.yaw, pose.roll
	self._kick = 0.0
	self:_show("rig")
	self:_pose(0.0)
	return true
end

function CastPortrait._apply_face(self)
	local rig = self._rig
	if rig == nil or rig.face == nil or self._who == nil then
		return
	end
	local tex = Looks.face(self._who, self._mood)
	if tex ~= nil then
		rig.face.Texture = tex
	end
end

--- The player's own avatar. False when this is not an account Roblox has a picture of (a Studio
--- test player).
function CastPortrait._try_photo(self): boolean
	local me = Players.LocalPlayer
	local uid = if me ~= nil then me.UserId else 0
	if uid <= 0 then
		return false
	end
	local px = CastPortrait.PHOTO_PX
	self._photo.Image = string.format("rbxthumb://type=AvatarBust&id=%d&w=%d&h=%d", uid, px, px)
	self:_show("photo")
	self:_face_photo()
	return true
end

--- Roblox's bust looks to the picture's left: mirrored, unless the portrait is flipped.
function CastPortrait._face_photo(self)
	local px = CastPortrait.PHOTO_PX
	if self._flipped then
		self._photo.ImageRectOffset = Vector2.zero
		self._photo.ImageRectSize = Vector2.zero
	else
		self._photo.ImageRectOffset = Vector2.new(px, 0)
		self._photo.ImageRectSize = Vector2.new(-px, px)
	end
end

-- ---------------------------------------------------------------------------------------------
-- The plate's methods
-- ---------------------------------------------------------------------------------------------

function CastPortrait.set_character(self, who: any)
	local id = if type(who) == "string" and who ~= "" then who else nil
	if id == self._who then
		return
	end
	self._who = id
	self._waiting = false
	self:_drop_rig()
	if id == nil then
		self:_show("none")
		return
	end
	if id == "player" or id == StoryCast.PLAYER then
		if not self:_try_photo() then
			self:_show("plate")
		end
		return
	end
	if Looks.LOOKS[id] == nil then
		self:_show("plate")
		return
	end
	if not self:_try_rig() then
		-- not built yet: the plate now, the bust when the model is here
		self._waiting = true
		self._wait_t = 0.0
		self:_show("plate")
	end
end

function CastPortrait.set_mood(self, mood: any)
	local m = if type(mood) == "string" and POSE[mood] ~= nil then mood else "calm"
	if m == self._mood then
		return
	end
	self._mood = m
	self._kick = 1.0
	self._dirty = true
	self:_apply_face()
	if self._plate ~= nil then
		self._plate:set_mood(m)
	end
end

function CastPortrait.set_talking(self, on: any)
	self._talks = on == true
	if self._kind == "plate" and self._plate ~= nil then
		self._plate:set_talking(self._talks)
	elseif self._disc.Visible then
		self:_part(self._ring, "Transparency", if self._talks then 0.95 else 0.5)
	end
end

--- Darker and smaller: the bust shrinks itself, a plate standing in does its own (not both).
function CastPortrait._apply_dim(self)
	local plate = self._kind == "plate"
	self:set_scale(if self._dimmed and not plate then CastPortrait.DIM_SCALE else 1.0)
	if self._plate ~= nil then
		self._plate:set_dim(self._dimmed and plate)
	end
end

function CastPortrait.set_dim(self, on: any)
	self._dimmed = on == true
	self:_apply_dim()
end

function CastPortrait.set_flip(self, on: any)
	local f = on == true
	if f == self._flipped then
		return
	end
	self._flipped = f
	self._dirty = true
	if self._kind == "photo" then
		self:_face_photo()
	end
end

function CastPortrait.set_size(self, size: number)
	local s = math.max(8, math.floor(tonumber(size) or 96))
	self._px = s
	self:set_min_size(Vector2.new(s, s))
	if self._plate ~= nil then
		self._plate:set_size(s)
	end
	self:_dress()
end

-- ---------------------------------------------------------------------------------------------
-- Per frame
-- ---------------------------------------------------------------------------------------------

--- The head (and what sits on it) and the camera, at time t.
function CastPortrait._pose(self, t: number)
	local rig = self._rig
	if rig == nil then
		return
	end
	local k = self._talk_k
	local kick = self._kick
	local pose = POSE[self._mood] or POSE.calm
	-- the head: where the mood holds it, a nod while talking, a shake when the mood starts
	local pitch = self._pitch + math.sin(t * 10.5) * 2.4 * DEG * k
	local roll = self._roll + math.sin(t * 6.1) * 1.3 * DEG * k
	local yaw = self._yaw + math.sin(t * 38.0) * 3.0 * DEG * kick * pose.shake
	local turn = rig.neck * CFrame.Angles(pitch, yaw, roll) * rig.neck_inv
	for _, rec in rig.nods do
		rec.part.CFrame = turn * rec.cf
	end
	-- the camera: turned to one side of the character, in a little when a mood starts
	local f = if self:_small() then CastPortrait.FRAME_HEAD else CastPortrait.FRAME_BUST
	local live = self._px >= CastPortrait.LIVE_PX
	local bob = math.abs(math.sin(t * 5.25)) * 0.025 * k
	local sway = 0.0
	if live then
		bob += math.sin(t * 1.7) * 0.022
		sway = math.sin(t * 0.63) * 1.2 * DEG
	end
	local side = if self._flipped then 1.0 else -1.0
	local dist = f.dist * (1.0 - 0.045 * kick * pose.punch)
	local target = Vector3.new(0, f.look_y - bob, 0)
	local at = target + CFrame.Angles(0, side * CastPortrait.YAW + sway, 0) * Vector3.new(0, f.cam_y - f.look_y, -dist)
	local cf = CFrame.lookAt(at, target)
	self._cam.CFrame = cf
	-- lit from above, from the side the character looks to
	self._vpf.LightDirection = cf:VectorToWorldSpace(Vector3.new(0.4, -0.72, -0.7))
end

function CastPortrait._process(self, dt: number)
	if self._kind == "none" or not self:is_visible_in_tree() then
		return
	end
	-- the model may have arrived
	if self._waiting then
		self._wait_t += dt
		if self._wait_t >= CastPortrait.RETRY_S then
			self._wait_t = 0.0
			self:_try_rig()
		end
	end
	-- the one who is not speaking goes darker
	local dim_to = if self._dimmed then 1.0 else 0.0
	if self._dim_k ~= dim_to then
		local step = dt / CastPortrait.DIM_S
		self._dim_k = if dim_to > self._dim_k then math.min(1.0, self._dim_k + step) else math.max(0.0, self._dim_k - step)
		local c = WHITE:Lerp(CastPortrait.DIM_COLOR, self._dim_k)
		self._vpf.ImageColor3 = c
		self._photo.ImageColor3 = c
	end
	if self._rig == nil then
		return
	end
	local moving = self._dirty
	self._dirty = false
	-- talking in and out
	local talk_to = if self._talks then 1.0 else 0.0
	if self._talk_k ~= talk_to then
		local step = dt / 0.2
		self._talk_k = if talk_to > self._talk_k then math.min(1.0, self._talk_k + step) else math.max(0.0, self._talk_k - step)
		moving = true
	end
	-- the head to where its mood holds it
	local pose = POSE[self._mood] or POSE.calm
	local a = 1.0 - math.exp(-dt * 12.0)
	if math.abs(self._pitch - pose.pitch) + math.abs(self._yaw - pose.yaw) + math.abs(self._roll - pose.roll) > 1e-4 then
		self._pitch += (pose.pitch - self._pitch) * a
		self._yaw += (pose.yaw - self._yaw) * a
		self._roll += (pose.roll - self._roll) * a
		moving = true
	end
	if self._kick > 0.0 then
		self._kick = math.max(0.0, self._kick - dt / 0.32)
		moving = true
	end
	-- (round 6 perf, agent R) only breathing (a big portrait while nobody talks): posed IDLE_STEP_S apart
	-- instead of every frame (a 3D view drawn again each frame; the sway is a degree a second)
	local idle_only = false
	if self._talk_k > 0.0 then
		moving = true
	elseif self._px >= CastPortrait.LIVE_PX then
		idle_only = not moving
		moving = true
	end
	if not moving then
		return
	end
	self._t += dt
	if idle_only then
		self._idle_acc = (self._idle_acc or 0.0) + dt
		if self._idle_acc < CastPortrait.IDLE_STEP_S then
			return
		end
	end
	self._idle_acc = 0.0
	self:_pose(self._t)
end

return CastPortrait
