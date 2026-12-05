--!nonstrict
-- This fork: the story's cast as real avatars. On a server's start every character of
-- shared/Data/CastLooks is built once as a classic R6 model (Roblox's own
-- Players:CreateHumanoidModelFromDescription: real head, real face, real catalogue clothes and
-- accessories, nothing drawn from parts) and kept in ReplicatedStorage[CastLooks.FOLDER], where the
-- client's portraits (client/UI/CastPortrait) clone them into a ViewportFrame.
--
-- A model here is a STATUE, made to be looked at and nothing else:
--   * every part is anchored at its rest pose (worked out from the rig's own joints), accessories are
--     seated by their attachments, then every joint and weld is removed: nothing depends on a
--     physics step, which a model in ReplicatedStorage or in a ViewportFrame never gets;
--   * scripts and sounds are stripped; the Humanoid stays (classic clothes only draw beside one);
--   * an accessory's Handle carries the attribute `on` = the body part it sits on ("Head": it nods
--     with the head);
--   * the model's attribute `n` = how many descendants it has: a client that sees fewer has not
--     received all of it yet and waits.
-- Roblox answers these builds from the web: one that fails is tried again (TRIES times, RETRY_S
-- apart), and a character that never builds simply has no model: the client draws its plate instead.
--
--   CastRigs.start()        build what is missing, in the background (safe to call again)
--   CastRigs.build(id)  ->  Model? (yields)
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local CastLooks = require(ReplicatedStorage:WaitForChild("Airfront").Data.CastLooks) :: any

local CastRigs = {}

CastRigs.TRIES = 4
CastRigs.RETRY_S = 8.0
--- Between two characters (the builds are web requests: not all in one frame).
CastRigs.GAP_S = 0.25

local function color(t: { number }): Color3
	return Color3.fromRGB(t[1], t[2], t[3])
end

local function describe(look: any): HumanoidDescription
	local d = Instance.new("HumanoidDescription")
	local skin = color(look.skin)
	d.HeadColor = skin
	d.TorsoColor = skin
	d.LeftArmColor = skin
	d.RightArmColor = skin
	d.LeftLegColor = skin
	d.RightLegColor = skin
	d.HatAccessory = look.hat or ""
	d.HairAccessory = look.hair or ""
	d.FaceAccessory = look.face_acc or ""
	d.BackAccessory = look.back or ""
	d.NeckAccessory = look.neck or ""
	d.ShouldersAccessory = look.shoulder or ""
	d.FrontAccessory = look.front or ""
	d.WaistAccessory = look.waist or ""
	d.Shirt = look.shirt or 0
	d.Pants = look.pants or 0
	d.Face = look.face or 0
	return d
end

--- Every part at its rest pose, the root at the origin facing -Z: each joint places its other end.
local function rest_pose(model: Model)
	-- lihfolk-ignore: findfirstchild-chain (a type cast, not an index: nil is checked on the next line)
	local root = model:FindFirstChild("HumanoidRootPart") :: BasePart?
	if root == nil then
		return
	end
	root.CFrame = CFrame.new()
	local joints: { Motor6D } = {}
	for _, d in model:GetDescendants() do
		if d:IsA("Motor6D") then
			table.insert(joints, d)
		end
	end
	local placed: { [Instance]: boolean } = { [root] = true }
	local moved = true
	while moved do
		moved = false
		for _, j in joints do
			local a, b = j.Part0, j.Part1
			if a ~= nil and b ~= nil then
				if placed[a] and not placed[b] then
					b.CFrame = a.CFrame * j.C0 * j.C1:Inverse()
					placed[b] = true
					moved = true
				elseif placed[b] and not placed[a] then
					a.CFrame = b.CFrame * j.C1 * j.C0:Inverse()
					placed[a] = true
					moved = true
				end
			end
		end
	end
end

--- Each accessory on the body attachment its own attachment names; its Handle says which part.
local function seat(model: Model)
	local on_body: { [string]: Attachment } = {}
	for _, d in model:GetDescendants() do
		if d:IsA("Attachment") and d.Parent ~= nil and d.Parent:IsA("BasePart") and d.Parent.Parent == model then
			on_body[d.Name] = d
		end
	end
	for _, acc in model:GetChildren() do
		if acc:IsA("Accessory") then
			-- lihfolk-ignore: findfirstchild-chain (a type cast; every use below checks handle ~= nil)
			local handle = acc:FindFirstChild("Handle") :: BasePart?
			local own = if handle ~= nil then handle:FindFirstChildWhichIsA("Attachment") else nil
			local at = if own ~= nil then on_body[own.Name] else nil
			if handle ~= nil and own ~= nil and at ~= nil then
				local part = at.Parent :: BasePart
				handle.CFrame = part.CFrame * at.CFrame * own.CFrame:Inverse()
				handle:SetAttribute("on", part.Name)
			elseif handle ~= nil then
				-- (nothing to sit on: on the head, where a hat without attachments belongs)
				-- lihfolk-ignore: findfirstchild-chain (a type cast; nil is checked on the next line)
				local head = model:FindFirstChild("Head") :: BasePart?
				if head ~= nil then
					handle.CFrame = head.CFrame
					handle:SetAttribute("on", "Head")
				end
			end
		end
	end
end

--- What a statue does not need. Cameras also never replicate (an accessory's ThumbnailCamera), so a
--- client would never see the count `n` complete: they must go before it is taken.
local function needless(d: Instance): boolean
	return d:IsA("LuaSourceContainer")
		or d:IsA("Sound")
		or d:IsA("JointInstance")
		or d:IsA("WeldConstraint")
		or d:IsA("Camera")
		or d:IsA("HumanoidDescription")
		or d:IsA("Animator")
		or d:IsA("ValueBase")
		or d.ClassName == "Status"
end

--- A statue: no scripts, no sounds, no joints, every part anchored and out of every query.
local function freeze(model: Model)
	for _, d in model:GetDescendants() do
		if d.Parent ~= nil and needless(d) then
			d:Destroy()
		end
	end
	for _, d in model:GetDescendants() do
		if d:IsA("BasePart") then
			d.Anchored = true
			d.CanCollide = false
			d.CanQuery = false
			d.CanTouch = false
			d.CastShadow = false
			d.Massless = true
		end
	end
	local hum = model:FindFirstChildOfClass("Humanoid")
	if hum ~= nil then
		hum.DisplayDistanceType = Enum.HumanoidDisplayDistanceType.None
		hum.HealthDisplayType = Enum.HumanoidHealthDisplayType.AlwaysOff
		hum.RequiresNeck = false
		hum.BreakJointsOnDeath = false
		pcall(function()
			(hum :: any).EvaluateStateMachine = false
		end)
	end
	local root = model:FindFirstChild("HumanoidRootPart")
	if root ~= nil and root:IsA("BasePart") then
		root.Transparency = 1
	end
end

--- Character `id` as a statue (not parented), or nil with the reason. Yields.
function CastRigs.build(id: string): (Model?, string?)
	local look = CastLooks.LOOKS[id]
	if look == nil then
		return nil, "no look"
	end
	local ok, res = pcall(function()
		return Players:CreateHumanoidModelFromDescription(describe(look), Enum.HumanoidRigType.R6)
	end)
	if not ok or typeof(res) ~= "Instance" then
		return nil, tostring(res)
	end
	local model = res :: Model
	if model:FindFirstChild("Head") == nil or model:FindFirstChild("Torso") == nil then
		model:Destroy()
		return nil, "not an R6 body"
	end
	model.Name = id
	rest_pose(model)
	seat(model)
	freeze(model)
	model:SetAttribute("n", #model:GetDescendants())
	return model, nil
end

local _started = false

--- Builds every character that has no model yet, in the background.
function CastRigs.start()
	if _started then
		return
	end
	_started = true
	task.spawn(function()
		local folder = ReplicatedStorage:FindFirstChild(CastLooks.FOLDER)
		if folder == nil then
			folder = Instance.new("Folder")
			folder.Name = CastLooks.FOLDER
			folder.Parent = ReplicatedStorage
		end
		local left: { string } = {}
		for _, id in CastLooks.ORDER do
			if folder:FindFirstChild(id) == nil then
				table.insert(left, id)
			end
		end
		for try = 1, CastRigs.TRIES do
			local again: { string } = {}
			for _, id in left do
				local model, why = CastRigs.build(id)
				if model ~= nil then
					model.Parent = folder
				else
					table.insert(again, id)
					if try == CastRigs.TRIES then
						warn(string.format("[CastRigs] %s has no model (%s): its plate shows instead", id, tostring(why)))
					end
				end
				task.wait(CastRigs.GAP_S)
			end
			left = again
			if #left == 0 then
				break
			end
			task.wait(CastRigs.RETRY_S)
		end
	end)
end

return CastRigs
