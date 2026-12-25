-- 本地演员、原创动画轨与贴地路径，所有时间取自同一可回放的演出时钟。
--!strict
local Players = game:GetService("Players")
local RS = game:GetService("ReplicatedStorage")
local Models = require(RS.Scripts.Shared.ModelTemplates)
local Config = require(RS.Scripts.Shared.GameConfig)
local Poses = require(script.Parent.OpeningPoses)
local Animations: Instance? = RS:WaitForChild("OpeningAnimations", 5)
if not Animations then
	warn("[OpeningActors] OpeningAnimations folder missing after 5s timeout")
end
local V = Vector3.new
local up = Vector3.yAxis
local X = Vector3.xAxis
local function ease(t: number, a: number, b: number): number
	local u = math.clamp((t - a) / (b - a), 0, 1)
	return u * u * (3 - 2 * u)
end
local OLD_OPENING_CUTS = {
	0,
	2.1,
	3.5,
	4.22,
	5.32,
	7.02,
	7.9,
	8.55,
	9.35,
	11.5,
	12.18,
	12.86,
	13.48,
	14.5,
	15.52,
	16.57,
	17.5,
	30.29,
}
local NEW_OPENING_CUTS = {
	0,
	2.6,
	4.6,
	6.1,
	7.8,
	10.1,
	11.6,
	13.0,
	14.5,
	17.3,
	18.6,
	19.9,
	21.2,
	23.0,
	25.0,
	27.0,
	29.0,
	36.0,
}
local OLD_FINALE_CUTS = {
	0,
	1.1,
	2,
	3.2,
	4.5,
	5.3,
	6.5,
	7.4,
	8.5,
	9.5,
	10.5,
	11.5,
	13,
	14.5,
	15.5,
	16.5,
	17.5,
	19.5,
	22,
}
local NEW_FINALE_CUTS = {
	0,
	1.6,
	3.0,
	4.6,
	6.3,
	7.7,
	9.3,
	10.7,
	12.2,
	13.7,
	15.1,
	16.6,
	18.6,
	20.6,
	22.1,
	23.6,
	25.1,
	27.4,
	30.0,
}
local function remap(t: number, fromPoints: { number }, toPoints: { number }): number
	local count = math.min(#fromPoints, #toPoints)
	if count == 0 then
		return t
	end
	if t <= fromPoints[1] then
		return toPoints[1]
	end
	for i = 1, count - 1 do
		local a, b = fromPoints[i], fromPoints[i + 1]
		if t <= b then
			local span = b - a
			local u = if span > 0 then (t - a) / span else 0
			return toPoints[i] + u * (toPoints[i + 1] - toPoints[i])
		end
	end
	return toPoints[count] + (t - fromPoints[count])
end
local function openingLegacyTime(t: number): number
	return remap(t, NEW_OPENING_CUTS, OLD_OPENING_CUTS)
end
local function finaleLegacyTime(t: number): number
	return remap(t, NEW_FINALE_CUTS, OLD_FINALE_CUTS)
end
local Z_CENTER = 11.24
local X_BASE = 44.8
local LANE_SPACING = 4.0
local LANE_SLOTS = {
	{ 0 },
	{ -0.5, 0.5 },
	{ 0, -1, 1 },
	{ -0.5, 0.5, -1.5, 1.5 },
}
local function teamPosition(index: number, count: number): Vector3
	local n = math.clamp(count, 1, #LANE_SLOTS)
	local slot = LANE_SLOTS[n][index] or 0
	local xOffset = if math.abs(slot) > 0.75 then -0.8 else 0
	return V(X_BASE + xOffset, 0.1, Z_CENTER + slot * LANE_SPACING)
end
local function rig(parent: Folder, m: Model, kind: string): any
	local h = m:FindFirstChildOfClass("Humanoid") :: Humanoid
	local root = m:FindFirstChild("HumanoidRootPart") :: BasePart
	m.PrimaryPart = root
	h.DisplayDistanceType = Enum.HumanoidDisplayDistanceType.None
	h.EvaluateStateMachine = false
	local motors: { [string]: Motor6D } = {}
	local parts: { BasePart } = {}
	for _, v in m:GetDescendants() do
		if v:IsA("BasePart") then
			v.Anchored = v == root
			v.CanCollide = false
			v.CanTouch = false
			v.CanQuery = false
			if v ~= root then
				table.insert(parts, v)
			end
		elseif v:IsA("LuaSourceContainer") or v:IsA("Tool") then
			v:Destroy()
		elseif v:IsA("Motor6D") and v.Part1 then
			motors[v.Part1.Name] = v
		end
	end
	root.CFrame = CFrame.new(0, -100, 0)
	m.Parent = parent
	local animator = h:FindFirstChildOfClass("Animator") or Instance.new("Animator", h)
	local tracks: { [string]: AnimationTrack } = {}
	local names: { string } = if kind == "Player"
		then { "SoulLoss", "Wake" }
		elseif kind == "Doll" then { "Vessel", "Run" }
		else { "Run" }
	for _, name in names do
		local anim: Animation? = if Animations then Animations:FindFirstChild(name) :: Animation? else nil
		if name == "Run" then
			local run = Instance.new("Animation", m)
			run.AnimationId = Config.Assets.Animations.R15.Run
			anim = run
		end
		if anim then
			local ok, track = pcall(function()
				return animator:LoadAnimation(anim :: Animation)
			end)
			if ok then
				tracks[name] = track
			end
		end
	end
	return {
		model = m,
		face = if kind == "Runner" then m:FindFirstChildWhichIsA("FaceControls", true) else nil,
		root = root,
		torso = m:FindFirstChild("UpperTorso") or root,
		parts = parts,
		floorY = nil :: number?,
		height = math.max(2, h.HipHeight + root.Size.Y * 0.5),
		tracks = tracks,
		motors = motors,
	}
end
local function groundClamp(actor: any, floorY: number)
	local minBottom = math.huge
	local isWarrior = actor.model:GetAttribute("ChristmasWarriorAvatarApplied") == true
	for _, part: BasePart in actor.parts do
		if part.Parent then
			-- 剑士替身的基础 R15 骨架为透明但比例与靴底一致，直接基于基础骨架贴地避免焊接延迟引发弹飞
			local skip = if isWarrior
				then part:GetAttribute("BoneName") ~= nil
				else part.Transparency >= 0.99
			if not skip then
				local cf = part.CFrame
				local s = part.Size
				local halfY = (
					math.abs(cf.RightVector.Y) * s.X
					+ math.abs(cf.UpVector.Y) * s.Y
					+ math.abs(cf.LookVector.Y) * s.Z
				) * 0.5
				local bottom = cf.Position.Y - halfY
				if bottom < minBottom then
					minBottom = bottom
				end
			end
		end
	end
	if minBottom == math.huge then
		return
	end
	local targetY = floorY + 0.02
	if minBottom < targetY then
		actor.root.CFrame += up * (targetY - minBottom)
	end
end
local function animate(actor: any, name: string, time: number)
	local track = actor.tracks[name]
	if actor.track ~= track then
		if actor.track then
			actor.track:Stop(0)
		end
		actor.track = track
	end
	if track and track.Length > 0 then
		if not track.IsPlaying then
			track:Play(0, 1, 0)
		end
		track.TimePosition = if name == "Run" then time % track.Length else math.clamp(time, 0, track.Length - 0.002)
		return
	end
	local keys = (Poses.clips :: any)[name]
	if not keys then
		return
	end
	local i = 2
	while i < #keys and time > keys[i][1] do
		i += 1
	end
	local a, b = keys[i - 1], keys[i]
	local first, last = Poses.pose(a), Poses.pose(b)
	for n, j in actor.motors do
		if first[n] then
			j.Transform = first[n]:Lerp(last[n], ease(time, a[1], b[1]))
		end
	end
end
local function place(a: any, pos: Vector3, dir: Vector3, angle: number, lift: number, low: number)
	local height = a.height * (1 - low) + 0.66 * low
	local p = pos + up * (height + lift)
	a.root.CFrame = CFrame.lookAt(p, p + dir) * CFrame.Angles(math.rad(angle), 0, 0)
end
local function roster(current: boolean?): { number }
	local me = Players.LocalPlayer
	local ids = { me.UserId }
	local function add(id: number)
		if #ids < 4 and not table.find(ids, id) then
			table.insert(ids, id)
		end
	end
	pcall(function()
		if current then
			return
		end
		local data: any = game:GetService("TeleportService"):GetLocalPlayerTeleportData()
		if data and type(data.teamMemberUserIds) == "table" then
			for _, id in data.teamMemberUserIds do
				if type(id) == "number" then
					add(id)
				end
			end
		end
	end)
	if #ids == 1 then
		for _, p in Players:GetPlayers() do
			add(p.UserId)
		end
	end
	return ids
end
local avatarCache: { [number]: Model } = {}
local avatarInFlight: { [number]: boolean } = {}
local AVATAR_RETRY_DELAYS = { 0.3, 0.6 }

local CHECKED_ATTR = "AvatarComplianceChecked"
local WARRIOR_APPLIED_ATTR = "ChristmasWarriorAvatarApplied"
local VISUAL_FOLDER_NAME = "ChristmasWarriorAvatarVisual"

local R15_BODY_PARTS = {
	"Head", "UpperTorso", "LowerTorso",
	"LeftUpperArm", "LeftLowerArm", "LeftHand",
	"RightUpperArm", "RightLowerArm", "RightHand",
	"LeftUpperLeg", "LeftLowerLeg", "LeftFoot",
	"RightUpperLeg", "RightLowerLeg", "RightFoot",
}

local function getWarriorState(id: number): (boolean, boolean)
	local p = Players:GetPlayerByUserId(id)
	if not p then
		return false, false
	end
	local char = p.Character
	local checked = (if char then char:GetAttribute(CHECKED_ATTR) == true else false)
		or p:GetAttribute(CHECKED_ATTR) == true
	local isWarrior = false
	if char and char:GetAttribute(WARRIOR_APPLIED_ATTR) ~= nil then
		isWarrior = char:GetAttribute(WARRIOR_APPLIED_ATTR) == true
	elseif p:GetAttribute(WARRIOR_APPLIED_ATTR) ~= nil then
		isWarrior = p:GetAttribute(WARRIOR_APPLIED_ATTR) == true
	end
	return checked, isWarrior
end

local function buildWarriorStandInModel(): Model?
	local template = Models.FindCharacter("ChristmasWarriorAvatar")
	if not template then
		warn("[OpeningActors] Missing ReplicatedStorage.Models.Characters.ChristmasWarriorAvatar template")
		return nil
	end
	local desc = Instance.new("HumanoidDescription")
	desc.Head = 0
	desc.Torso = 0
	desc.LeftArm = 0
	desc.RightArm = 0
	desc.LeftLeg = 0
	desc.RightLeg = 0
	desc.HeightScale = 1
	desc.WidthScale = 1
	desc.DepthScale = 1
	desc.HeadScale = 1
	desc.BodyTypeScale = 0
	desc.ProportionScale = 0
	desc:SetAccessories({}, true)
	desc.Shirt = 0
	desc.Pants = 0
	desc.GraphicTShirt = 0

	local ok, result = pcall(function()
		return Players:CreateHumanoidModelFromDescriptionAsync(desc, Enum.HumanoidRigType.R15)
	end)
	desc:Destroy()
	if not ok or not result then
		warn("[OpeningActors] Failed to create blocky R15 rig for ChristmasWarriorAvatar:", result)
		return nil
	end
	local model = result :: Model
	for _, partName in R15_BODY_PARTS do
		local part = model:FindFirstChild(partName)
		if part and part:IsA("BasePart") then
			part.Transparency = 1
			for _, child in part:GetChildren() do
				if child:IsA("Decal") then
					child.Transparency = 1
				end
			end
		end
	end
	for _, child in model:GetChildren() do
		if child:IsA("Accessory") then
			child:Destroy()
		end
	end

	local folder = Instance.new("Folder")
	folder.Name = VISUAL_FOLDER_NAME
	folder.Archivable = true

	local weldedCount = 0
	for _, srcPart in template:GetChildren() do
		if not srcPart:IsA("BasePart") then
			continue
		end
		local boneName = srcPart:GetAttribute("BoneName")
		local mountOffset = srcPart:GetAttribute("MountOffset")
		if typeof(boneName) ~= "string" or typeof(mountOffset) ~= "CFrame" then
			continue
		end
		local bone = model:FindFirstChild(boneName)
		if not bone or not bone:IsA("BasePart") then
			continue
		end
		local clone = srcPart:Clone()
		clone.Anchored = false
		clone.CanCollide = false
		clone.CanTouch = false
		clone.CanQuery = false
		clone.Massless = true
		clone:SetAttribute("BoneName", boneName)

		clone.CFrame = bone.CFrame * mountOffset
		-- 使用显式 Weld（C0 = mountOffset），避免在 rig() 移动 root.CFrame 或入场前被 WeldConstraint 锁定错误偏移
		local weld = Instance.new("Weld")
		weld.Name = "WarriorBoneWeld"
		weld.Part0 = bone
		weld.Part1 = clone
		weld.C0 = mountOffset
		weld.C1 = CFrame.identity
		weld.Parent = clone
		clone.Parent = folder
		weldedCount += 1
	end

	if weldedCount == 0 then
		folder:Destroy()
		model:Destroy()
		return nil
	end
	folder.Parent = model
	model:SetAttribute(WARRIOR_APPLIED_ATTR, true)
	return model
end

local function normalizeBlockyDescription(desc: HumanoidDescription): ()
	desc.Head = 0
	desc.Torso = 0
	desc.LeftArm = 0
	desc.RightArm = 0
	desc.LeftLeg = 0
	desc.RightLeg = 0
	desc.HeightScale = 1
	desc.WidthScale = 1
	desc.DepthScale = 1
	desc.HeadScale = 1
	desc.BodyTypeScale = 0
	desc.ProportionScale = 0
end

local function buildDescriptionModel(id: number): Model?
	local _, isWarrior = getWarriorState(id)
	if isWarrior then
		-- 严禁将剑士玩家的裸白 Blocky R15 写进 avatarCache
		return nil
	end
	local cached = avatarCache[id]
	if cached then
		return cached:Clone()
	end
	for attempt = 1, #AVATAR_RETRY_DELAYS + 1 do
		local ok, model = pcall(function()
			local p = Players:GetPlayerByUserId(id)
			local char = if p then p.Character else nil
			if char and char:GetAttribute(WARRIOR_APPLIED_ATTR) == true then
				return nil
			end
			if p and p:GetAttribute(WARRIOR_APPLIED_ATTR) == true then
				return nil
			end
			local h = char and char:FindFirstChildOfClass("Humanoid")
			local desc = if h then h:GetAppliedDescription() else Players:GetHumanoidDescriptionFromUserIdAsync(id)
			normalizeBlockyDescription(desc)
			local createdOk, created = pcall(function()
				return Players:CreateHumanoidModelFromDescriptionAsync(desc, Enum.HumanoidRigType.R15)
			end)
			desc:Destroy()
			if not createdOk then
				error(created)
			end
			return created
		end)
		if ok then
			if model then
				local _, nowWarrior = getWarriorState(id)
				if nowWarrior then
					model:Destroy()
					return nil
				end
				model.Archivable = true
				if not avatarCache[id] then
					avatarCache[id] = model:Clone()
				end
				return model
			end
			return nil
		end
		local delaySeconds = AVATAR_RETRY_DELAYS[attempt]
		if delaySeconds then
			task.wait(delaySeconds)
		end
	end
	return nil
end

local function cloneSanitizedCharacter(id: number): Model?
	local p = Players:GetPlayerByUserId(id)
	local char = if p then p.Character else nil
	if not char then
		return nil
	end
	local hum = char:FindFirstChildOfClass("Humanoid")
	local root = char:FindFirstChild("HumanoidRootPart")
	if not hum or hum.RigType ~= Enum.HumanoidRigType.R15 or not root or not root:IsA("BasePart") then
		return nil
	end
	local prevArchivable = char.Archivable
	char.Archivable = true
	local clone = char:Clone()
	char.Archivable = prevArchivable
	if not clone then
		return nil
	end
	for _, v in clone:GetDescendants() do
		if not v.Parent then
			continue
		end
		if
			v:IsA("LuaSourceContainer")
			or v:IsA("Tool")
			or v:IsA("BillboardGui")
			or v:IsA("SurfaceGui")
			or v:IsA("Highlight")
			or v:IsA("ForceField")
			or (v:IsA("Model") and v.Parent == clone)
		then
			v:Destroy()
		end
	end
	for _, v in clone:GetDescendants() do
		if v:IsA("BasePart") then
			v.LocalTransparencyModifier = 0
		elseif v:IsA("Decal") or v:IsA("Texture") then
			(v :: any).LocalTransparencyModifier = 0
		end
	end
	return clone
end

local function prewarm(id: number)
	local _, isWarrior = getWarriorState(id)
	if isWarrior then
		avatarCache[id] = nil
		return
	end
	if avatarCache[id] or avatarInFlight[id] then
		return
	end
	avatarInFlight[id] = true
	task.spawn(function()
		local model = buildDescriptionModel(id)
		if model then
			model:Destroy()
		end
		avatarInFlight[id] = nil
	end)
end

local function new(parent: Folder, simulate: number, finale: boolean?): any
	local template = assert(Models.FindCharacter("WhiteR15-People"), "Opening requires WhiteR15-People")
	local ids = roster(finale)
	local role = if finale then "Runner" else "Player"
	local team: { any } = {}
	local slotWarriorApplied: { [number]: boolean } = {}
	local slotSwapping: { [number]: boolean } = {}
	local attrConns: { RBXScriptConnection } = {}
	local pending = 0
	local function isReady(): boolean
		return pending <= 0
	end
	local function replaceActor(slot: number, model: Model, isWarriorModel: boolean)
		if not parent.Parent then
			model:Destroy()
			return
		end
		local old = team[slot]
		local replacement = rig(parent, model, role)
		if old and old.root and old.root.Parent then
			replacement.root.CFrame = old.root.CFrame
		end
		team[slot] = replacement
		slotWarriorApplied[slot] = isWarriorModel
		if old and old.model then
			old.model:Destroy()
		end
	end
	local function trySwapToWarrior(slot: number, id: number)
		if slotWarriorApplied[slot] or slotSwapping[slot] or not parent.Parent then
			return
		end
		slotSwapping[slot] = true
		avatarCache[id] = nil
		task.spawn(function()
			local model = buildWarriorStandInModel()
			slotSwapping[slot] = nil
			if not model then
				return
			end
			if not parent.Parent or slotWarriorApplied[slot] then
				model:Destroy()
				return
			end
			replaceActor(slot, model, true)
		end)
	end
	local teamCount = if simulate > 0 then simulate else #ids
	for i = 1, teamCount do
		local id = ids[i] or ids[1]
		local checked, isWarrior = getWarriorState(id)
		local playerObj = Players:GetPlayerByUserId(id)
		if isWarrior then
			team[i] = rig(parent, template:Clone(), role)
			pending += 1
			slotSwapping[i] = true
			avatarCache[id] = nil
			task.spawn(function()
				local model = buildWarriorStandInModel()
				slotSwapping[i] = nil
				pending = math.max(0, pending - 1)
				if model then
					replaceActor(i, model, true)
				end
			end)
		else
			local cached = avatarCache[id]
			if cached then
				team[i] = rig(parent, cached:Clone(), role)
			else
				team[i] = rig(parent, template:Clone(), role)
				pending += 1
				task.spawn(function()
					local _, nowWarrior = getWarriorState(id)
					if nowWarrior then
						pending = math.max(0, pending - 1)
						trySwapToWarrior(i, id)
						return
					end
					local model = buildDescriptionModel(id) or cloneSanitizedCharacter(id)
					pending = math.max(0, pending - 1)
					if not model then
						local _, lateWarrior = getWarriorState(id)
						if lateWarrior then
							trySwapToWarrior(i, id)
						end
						return
					end
					local _, afterWarrior = getWarriorState(id)
					if afterWarrior then
						model:Destroy()
						trySwapToWarrior(i, id)
						return
					end
					if slotWarriorApplied[i] or not parent.Parent then
						model:Destroy()
						return
					end
					replaceActor(i, model, false)
				end)
			end
			if playerObj and not checked then
				local function onAttrChanged()
					local _, nowWarrior = getWarriorState(id)
					if nowWarrior then
						trySwapToWarrior(i, id)
					end
				end
				table.insert(attrConns, playerObj:GetAttributeChangedSignal(CHECKED_ATTR):Connect(onAttrChanged))
				table.insert(attrConns, playerObj:GetAttributeChangedSignal(WARRIOR_APPLIED_ATTR):Connect(onAttrChanged))
			end
		end
	end
	if #attrConns > 0 then
		parent.Destroying:Once(function()
			for _, conn in attrConns do
				conn:Disconnect()
			end
			table.clear(attrConns)
		end)
	end
	local doll = rig(parent, template:Clone(), "Doll")
	if finale then
		return { team = team, doll = doll, isReady = isReady }
	end
	local extras: { any } = {}
	local crowdSize = if game:GetService("UserInputService").TouchEnabled then 8 else 12
	for i = 1, crowdSize do
		extras[i] = rig(parent, template:Clone(), "Extra")
	end
	local currentTime = 0
	local adjust = game:GetService("RunService").PreSimulation:Connect(function()
		for i, a in team do
			local q = currentTime - (i - 1) * 0.085
			local wake = q - 14.5
			local w = ease(wake, 0.45, 1.16) * (1 - ease(wake, 1.9, 2.61))
			local function bend(n: string, x: number, y: number, z: number)
				local j = a.motors[n]
				if j then
					j.Transform = CFrame.Angles(math.rad(x * w), math.rad(y * w), math.rad(z * w))
				end
			end
			if w > 0 then
				if i == 2 then
					bend("RightUpperArm", 55, 22, 20)
					bend("RightLowerArm", 128, 0, 0)
				elseif i == 3 then
					bend("LeftUpperArm", 30, -14, 0)
					bend("RightUpperArm", 32, 14, 0)
					bend("RightLowerArm", 60, 0, 0)
					bend("LeftLowerArm", 60, 0, 0)
				elseif i == 4 then
					bend("Head", 4, -46, 9)
					bend("RightUpperArm", 0, 0, 14)
				end
			end
		end
	end)
	parent.Destroying:Once(function()
		adjust:Disconnect()
	end)
	local function sample(t: number)
		local lt = openingLegacyTime(t)
		currentTime = lt
		for i, a in team do
			local q = lt - (i - 1) * 0.085
			local wake = q - 14.5
			local pos = teamPosition(i, #team)
			if wake < 0 then
				place(a, pos, X, 0, 0, 0)
				animate(a, "SoulLoss", q)
			else
				local riseLow = 0.52 * ease(wake, 0.12, 1.08) + 0.48 * ease(wake, 2.02, 2.82)
				local low = math.max(0, 1 - riseLow)
				local turn = math.pi * (ease(wake, 1.88, 2.38) - ease(wake, 2.44, 3.1))
				place(a, pos, V(math.cos(turn), 0, math.sin(turn)), 89 * (1 - ease(wake, 0.12, 1.08)), 0, low)
				animate(a, "Wake", wake)
			end
			groundClamp(a, 0.095)
		end
		local w = lt - 8.5
		local pos = V(56, 0.1, 11.24)
		if lt < 11.5 then
			local dollLow = 1 - 0.52 * ease(w, 0.32, 1.06) - 0.48 * ease(w, 2.24, 2.95)
			place(doll, pos, -X, 90 * (1 - ease(w, 0.32, 1.06)), 0, dollLow)
			animate(doll, "Vessel", w)
			groundClamp(doll, 0.095)
		elseif lt < 14.55 then
			local dir = -X
			if lt < 12.18 then
				local s = math.clamp((lt - 11.5) / 0.68, 0, 1)
				local p0 = V(56, 0.1, 11.24)
				local p1 = V(51.5, 0.1, 2.2)
				local p2 = V(40.5, 0.1, 3.6)
				local omt = 1 - s
				pos = p0 * (omt * omt) + p1 * (2 * omt * s) + p2 * (s * s)
				local tangent = (p1 - p0) * (2 * omt) + (p2 - p1) * (2 * s)
				if tangent.Magnitude > 0.001 then
					dir = tangent.Unit
				end
			elseif lt < 12.86 then
				local u = (lt - 12.18) * 8
				pos = V(-74, 13.7 + u * 0.5, -16 - u)
				dir = -Vector3.zAxis
			elseif lt < 13.48 then
				pos = V(-74, 20.2, -36 - (lt - 12.86) * 17)
				dir = -Vector3.zAxis
			else
				pos = V(-74 + (lt - 13.48) * 12, 20.1, -67)
				dir = X
			end
			place(doll, pos, dir, 0, 0, 0)
			animate(doll, "Run", t)
			groundClamp(doll, if lt < 12.18 then 0.095 else pos.Y)
		else
			doll.root.CFrame = CFrame.new(-64, 23, -68)
		end
		if lt < 12.9 or lt > 14.55 then
			return
		end
		for i, a in extras do
			local dt = lt - 13.48
			local dir = if i % 2 == 0 then X else -X
			local p = V(-66 + (i % 4) * 5, 20.1, -72 + math.floor(i / 4) * 4) + dir * (dt * 4)
			if i == 1 then
				p = V(-68, 20.1, -75 + dt * 13)
				dir = Vector3.zAxis
			end
			place(a, p, dir, 0, 0, 0)
			animate(a, "Run", t * 0.68 + i * 0.13)
		end
	end
	return { team = team, doll = doll, sample = sample, isReady = isReady }
end
return {
	new = new,
	ease = ease,
	remap = remap,
	openingLegacyTime = openingLegacyTime,
	finaleLegacyTime = finaleLegacyTime,
	animate = animate,
	prewarm = prewarm,
	teamPosition = teamPosition,
}
