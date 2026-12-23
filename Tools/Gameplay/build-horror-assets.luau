-- Edit 资源构建器：幂等生成 HorrorMarkers、白盒怪物与蛋特效模板、独立 UI 模板、Horror 远程事件与 /horror 命令
assert(not game:GetService("RunService"):IsRunning(), "Edit mode required")
assert(game.PlaceId == 110812537538556, "DemonShop Edit required")

local RS = game:GetService("ReplicatedStorage")
local TCS = game:GetService("TextChatService")
local district = workspace:WaitForChild("NeonContractDistrict")

local function EnsureFolder(parent: Instance, name: string): Folder
	local existing = parent:FindFirstChild(name)
	if existing then
		assert(existing:IsA("Folder"), name .. " must be a Folder")
		return existing
	end
	local folder = Instance.new("Folder")
	folder.Name = name
	folder.Parent = parent
	return folder
end

local function ReplaceChild(parent: Instance, name: string, creator: () -> Instance): Instance
	local existing = parent:FindFirstChild(name)
	if existing then
		existing:Destroy()
	end
	local created = creator()
	created.Name = name
	created.Parent = parent
	return created
end

-- 1. RemoteEvents & TextChatCommand
local remotesFolder = EnsureFolder(RS, "RemoteEvents")
for _, eventName in { "HorrorRequest", "HorrorNotify" } do
	if not remotesFolder:FindFirstChild(eventName) then
		local ev = Instance.new("RemoteEvent")
		ev.Name = eventName
		ev.Parent = remotesFolder
	end
end

local cmdFolder = TCS:FindFirstChild("CustomTextChatCommands")
if not cmdFolder then
	cmdFolder = Instance.new("Folder")
	cmdFolder.Name = "CustomTextChatCommands"
	cmdFolder.Parent = TCS
end
local existingCmd = cmdFolder:FindFirstChild("HorrorDebugCommand")
if existingCmd then
	existingCmd:Destroy()
end
local debugCmd = Instance.new("TextChatCommand")
debugCmd.Name = "HorrorDebugCommand"
debugCmd.PrimaryAlias = "/horror"
debugCmd.Enabled = true
debugCmd.Parent = cmdFolder

-- 2. Workspace.NeonContractDistrict.HorrorMarkers
local function MakeZonePart(name: string, pos: Vector3, size: Vector3): Part
	local p = Instance.new("Part")
	p.Name = name
	p.Anchored = true
	p.CanCollide = false
	p.CanQuery = false
	p.CanTouch = false
	p.CastShadow = false
	p.Transparency = 1
	p.Size = size
	p.CFrame = CFrame.new(pos)
	return p
end

local function MakeAnchorPart(name: string, cf: CFrame, color: Color3, size: Vector3?): Part
	local p = Instance.new("Part")
	p.Name = name
	p.Anchored = true
	p.CanCollide = false
	p.CanQuery = false
	p.CanTouch = false
	p.CastShadow = false
	p.Transparency = 1
	p.Color = color
	p.Size = size or Vector3.new(2, 0.5, 2)
	p.CFrame = cf
	return p
end

local markers = ReplaceChild(district, "HorrorMarkers", function(): Instance
	local root = Instance.new("Folder")

	local zones = Instance.new("Folder")
	zones.Name = "Zones"
	zones.Parent = root

	local stairZone = Instance.new("Folder")
	stairZone.Name = "StairZone"
	stairZone.Parent = zones
	local stairBox = MakeZonePart("StairFlightBox", Vector3.new(-74.0, 11.4, -9.0), Vector3.new(7.4, 8.5, 44.5))
	local stairBottomSurface = Vector3.new(-74.0, 0.23, 11.5)
	local stairTopSurface = Vector3.new(-74.0, 20.0, -28.0)
	local stairSlopeCF = CFrame.lookAt((stairBottomSurface + stairTopSurface) * 0.5, stairTopSurface)
	stairBox.CFrame = stairSlopeCF * CFrame.new(0, 3.75, 0)
	stairBox.Parent = stairZone

	local doorZone = Instance.new("Folder")
	doorZone.Name = "FirstFloorDoorZone"
	doorZone.Parent = zones
	-- 以门槛为外缘，覆盖整个一楼楼梯房，并与下方楼梯区重叠。
	MakeZonePart("DoorHouseLandingBox", Vector3.new(-76.0, 25.2, -21.5), Vector3.new(13.4, 11.6, 34.3)).Parent = doorZone

	local basementZone = Instance.new("Folder")
	basementZone.Name = "BasementSafeZone"
	basementZone.Parent = zones
	MakeZonePart("BasementMainBox", Vector3.new(0.0, 8.2, 6.2), Vector3.new(166.0, 18.4, 91.5)).Parent = basementZone

	local nav = Instance.new("Folder")
	nav.Name = "Navigation"
	nav.Parent = root
	MakeAnchorPart("StairBridgeTop", CFrame.new(-74.3, 20.3, -31.5), Color3.fromRGB(80, 200, 255)).Parent = nav
	MakeAnchorPart("StairBridgeBottom", CFrame.new(-74.0, 0.4, 11.5), Color3.fromRGB(80, 200, 255)).Parent = nav
	MakeAnchorPart("StairBridgeOutside", CFrame.new(-74.3, 20.3, -45.5), Color3.fromRGB(80, 200, 255)).Parent = nav

	local fogPts = Instance.new("Folder")
	fogPts.Name = "FogPatrolPoints"
	fogPts.Parent = nav
	for idx, pos in {
		Vector3.new(-64, 20.2, -64),
		Vector3.new(-36, 20.2, -64),
		Vector3.new(-8, 20.2, -64),
		Vector3.new(22, 20.2, -64),
		Vector3.new(52, 20.2, -64),
		Vector3.new(-74, 20.3, -46),
		Vector3.new(0, 20.2, -56),
	} do
		MakeAnchorPart("FogPoint_" .. idx, CFrame.new(pos), Color3.fromRGB(90, 150, 255)).Parent = fogPts
	end

	local fogRetreatZones = Instance.new("Folder")
	fogRetreatZones.Name = "FogRetreatZones"
	fogRetreatZones.Parent = nav
	local retreatZone = MakeZonePart("FogRetreatZone_1", Vector3.new(37, 20.7, -64), Vector3.new(36, 1.0, 14))
	retreatZone.Color = Color3.fromRGB(160, 120, 255)
	retreatZone.Parent = fogRetreatZones

	local basePts = Instance.new("Folder")
	basePts.Name = "BasementPatrolPoints"
	basePts.Parent = nav
	for idx, pos in {
		Vector3.new(-60, 0.4, 8),
		Vector3.new(-35, 0.4, 8),
		Vector3.new(-8, 0.4, 8),
		Vector3.new(22, 0.4, 8),
		Vector3.new(48, 0.4, 8),
		Vector3.new(22, 0.4, -10),
		Vector3.new(-20, 0.4, -10),
	} do
		MakeAnchorPart("BasementPoint_" .. idx, CFrame.new(pos), Color3.fromRGB(255, 80, 90)).Parent = basePts
	end

	local respawnPts = Instance.new("Folder")
	respawnPts.Name = "BasementRespawnPoints"
	respawnPts.Parent = nav
	for idx, pos in {
		Vector3.new(-60, 0.4, 8),
		Vector3.new(-52, 0.4, 6),
		Vector3.new(-44, 0.4, 8),
		Vector3.new(-36, 0.4, 6),
	} do
		MakeAnchorPart("RespawnPoint_" .. idx, CFrame.new(pos), Color3.fromRGB(90, 255, 140)).Parent = respawnPts
	end

	local events = Instance.new("Folder")
	events.Name = "Events"
	events.Parent = root

	local wallsFolder = Instance.new("Folder")
	wallsFolder.Name = "RitualWalls"
	wallsFolder.Parent = events

	local wallSpecs = {
		{ name = "Wall_NorthEast", pos = Vector3.new(60.0, 5.2, -39.4), normal = Vector3.new(0, 0, 1) },
		{ name = "Wall_WestSouth", pos = Vector3.new(-83.4, 5.2, 32.0), normal = Vector3.new(1, 0, 0) },
		{ name = "Wall_WestMid", pos = Vector3.new(-83.4, 5.2, 16.0), normal = Vector3.new(1, 0, 0) },
	}
	for _, spec in wallSpecs do
		local wallModel = Instance.new("Model")
		wallModel.Name = spec.name

		local surface = Instance.new("Part")
		surface.Name = "WallSurface"
		surface.Anchored = true
		surface.CanCollide = false
		surface.CanTouch = false
		surface.CanQuery = true
		surface.CastShadow = false
		surface.Transparency = 1
		surface.Size = Vector3.new(9.0, 7.5, 0.3)
		surface.CFrame = CFrame.lookAlong(spec.pos, spec.normal)
		surface.Parent = wallModel

		local camPose = Instance.new("Part")
		camPose.Name = "CameraMarker"
		camPose.Anchored = true
		camPose.CanCollide = false
		camPose.CanTouch = false
		camPose.CanQuery = false
		camPose.CastShadow = false
		camPose.Transparency = 1
		camPose.Size = Vector3.new(1, 1, 1)
		local camPos = spec.pos + spec.normal * 10.5
		camPose.CFrame = CFrame.lookAt(camPos, spec.pos)
		camPose:SetAttribute("CameraMarker", true)
		camPose:SetAttribute("FOV", 54)
		camPose.Parent = wallModel

		wallModel.PrimaryPart = surface
		wallModel.Parent = wallsFolder
	end

	local spawnZones = Instance.new("Folder")
	spawnZones.Name = "RitualSpawnZones"
	spawnZones.Parent = events
	local groundZone = Instance.new("Part")
	groundZone.Name = "BasementGroundZone_1"
	groundZone.Anchored = true
	groundZone.CanCollide = false
	groundZone.CanTouch = false
	groundZone.CanQuery = false
	groundZone.CastShadow = false
	groundZone.Transparency = 1
	groundZone.Color = Color3.fromRGB(255, 85, 85)
	groundZone.Size = Vector3.new(120.4, 1.0, 31.2)
	groundZone.CFrame = CFrame.new(-9.8, 0.594896, 2.4)
	groundZone.Parent = spawnZones

	local groundTpl = Instance.new("Part")
	groundTpl.Name = "GroundRitualTemplate"
	groundTpl.Anchored = true
	groundTpl.CanCollide = false
	groundTpl.CanTouch = false
	groundTpl.CanQuery = true
	groundTpl.CastShadow = false
	groundTpl.Material = Enum.Material.SmoothPlastic
	groundTpl.Color = Color3.fromRGB(115, 18, 24)
	groundTpl.Transparency = 0.88
	groundTpl.Size = Vector3.new(15.0, 15.0, 0.3)
	groundTpl.CFrame = CFrame.lookAlong(Vector3.new(-9.8, -0.02, 2.4), Vector3.yAxis, Vector3.new(0, 0, -1))
	groundTpl.Parent = events

	local previewSg = Instance.new("SurfaceGui")
	previewSg.Name = "TemplatePreviewGui"
	previewSg.Face = Enum.NormalId.Front
	previewSg.SizingMode = Enum.SurfaceGuiSizingMode.PixelsPerStud
	previewSg.PixelsPerStud = 32
	previewSg.LightInfluence = 0
	previewSg.Brightness = 1.4
	previewSg.AlwaysOnTop = false
	previewSg.ResetOnSpawn = false
	previewSg.ZIndexBehavior = Enum.ZIndexBehavior.Sibling
	previewSg.Parent = groundTpl

	local tplRoot = Instance.new("Frame")
	tplRoot.Name = "RootFrame"
	tplRoot.Size = UDim2.fromScale(1, 1)
	tplRoot.BackgroundTransparency = 1
	tplRoot.Parent = previewSg

	local tplStroke = Instance.new("UIStroke")
	tplStroke.Color = Color3.fromRGB(255, 70, 70)
	tplStroke.Thickness = 6
	tplStroke.Transparency = 0.2
	tplStroke.Parent = tplRoot

	local tplImg = Instance.new("ImageLabel")
	tplImg.Name = "SigilImage"
	tplImg.AnchorPoint = Vector2.new(0.5, 0.5)
	tplImg.Position = UDim2.fromScale(0.5, 0.5)
	tplImg.Size = UDim2.fromScale(1, 1)
	tplImg.BackgroundTransparency = 1
	tplImg.Image = "rbxassetid://123294940176001"
	tplImg.ScaleType = Enum.ScaleType.Stretch
	tplImg.Parent = tplRoot

	local tplAspect = Instance.new("UIAspectRatioConstraint")
	tplAspect.AspectRatio = 1
	tplAspect.AspectType = Enum.AspectType.FitWithinMaxSize
	tplAspect.DominantAxis = Enum.DominantAxis.Height
	tplAspect.Parent = tplImg

	local exitNodes = Instance.new("Folder")
	exitNodes.Name = "CageExitNodes"
	exitNodes.Parent = events
	MakeAnchorPart("PoolExit", CFrame.new(-53.1, 0.5, 14.5), Color3.fromRGB(200, 100, 255)).Parent = exitNodes
	MakeAnchorPart("ChuteExit", CFrame.new(-58.3, 0.5, -13.5), Color3.fromRGB(200, 100, 255)).Parent = exitNodes

	local eggPoints = Instance.new("Folder")
	eggPoints.Name = "EggSpawnPoints"
	eggPoints.Parent = events
	for name, pos in {
		EggSpawn_PoolFront = Vector3.new(-45.0, 0.5, 9.5),
		EggSpawn_Center = Vector3.new(-20.0, 0.5, 6.0),
		EggSpawn_ChuteFront = Vector3.new(-46.0, 0.5, -8.0),
	} do
		MakeAnchorPart(name, CFrame.new(pos), Color3.fromRGB(180, 70, 255)).Parent = eggPoints
	end

	return root
end)

-- 3. ReplicatedStorage.Models 白盒怪物与特效模板
local modelsRoot = EnsureFolder(RS, "Models")
local charsFolder = EnsureFolder(modelsRoot, "Characters")
local effectsFolder = EnsureFolder(modelsRoot, "Effects")
local whiteTemplate = charsFolder:WaitForChild("WhiteR15-People") :: Model

local function EnsureCharacterSubfolders(model: Model, animOverrides: { [string]: string }?): ()
	if not model:FindFirstChildOfClass("AnimationController") then
		local hum = model:FindFirstChildOfClass("Humanoid")
		if not hum then
			hum = Instance.new("Humanoid")
			hum.Parent = model
		end
		if not hum:FindFirstChildOfClass("Animator") then
			local animator = Instance.new("Animator")
			animator.Parent = hum
		end
	else
		local ac = model:FindFirstChildOfClass("AnimationController") :: AnimationController
		if not ac:FindFirstChildOfClass("Animator") then
			local animator = Instance.new("Animator")
			animator.Parent = ac
		end
	end
	local defaultAnims: { [string]: string } = {
		Idle = "rbxassetid://507766666",
		Walk = "rbxassetid://507777826",
		Chase = "rbxassetid://507767714",
		Attack = "rbxassetid://18297503195",
		Despawn = "",
		Hatch = "",
	}
	if animOverrides then
		for k, v in pairs(animOverrides) do
			defaultAnims[k] = v
		end
	end
	local anims = EnsureFolder(model, "Animations")
	for _, animName in { "Idle", "Walk", "Chase", "Attack", "Despawn", "Hatch", "Emerge" } do
		local existing = anims:FindFirstChild(animName)
		if existing and existing:IsA("Animation") then
			if animOverrides and animOverrides[animName] ~= nil then
				existing.AnimationId = defaultAnims[animName]
			end
		elseif animName ~= "Emerge" or (animOverrides and animOverrides.Emerge ~= nil) then
			local a = Instance.new("Animation")
			a.Name = animName
			a.AnimationId = defaultAnims[animName] or ""
			a.Parent = anims
		end
	end
	local sounds = EnsureFolder(model, "Sounds")
	for _, sndName in { "Footstep", "Breathing", "Alert", "Attack", "Despawn", "Roar" } do
		if not sounds:FindFirstChild(sndName) then
			local s = Instance.new("Sound")
			s.Name = sndName
			s.SoundId = ""
			s.Parent = sounds
		end
	end
end

local ATTACK_ATTR_KEYS = {
	"AttackOriginHeight",
	"AttackTriggerRange",
	"AttackHitRange",
	"AttackHalfAngleDeg",
	"AttackCloseRadius",
	"AttackVerticalTolerance",
	"AttackWindupSeconds",
	"AttackActiveSeconds",
	"AttackRecoverySeconds",
	"AttackAnimSpeed",
	"EnragedAttackSpeedMultiplier",
	"AttackWindupMoveFactor",
}

local function ClearMonsterAttackAttributes(model: Model): ()
	for _, key in ATTACK_ATTR_KEYS do
		model:SetAttribute(key, nil)
	end
end

local function EnsureCustomMonsterC(model: Model): ()
	-- 仰面反弓蜘蛛爬 5 套关键帧动画（由 A1_Demogorgon 骨架程序化生成并发布）
	EnsureCharacterSubfolders(model, {
		Idle = "rbxassetid://96163780661551",
		Walk = "rbxassetid://78541086376670",
		Chase = "rbxassetid://92358223484936",
		Attack = "rbxassetid://71284067314752",
		Emerge = "rbxassetid://123091265664064",
		Despawn = "",
		Hatch = "",
	})
	model:SetAttribute("CustomRigSource", "A1_Demogorgon")
	model:SetAttribute("CombatCenterPart", "UpperTorso")
	model:SetAttribute("CombatCenterOffsetY", -4.1)
	model:SetAttribute("BillboardOffsetY", -1.6)
	model:SetAttribute("GlowHostPart", "UpperTorso")
	model:SetAttribute("CombatHitRadius", 3.2)
	ClearMonsterAttackAttributes(model)
end

local function EnsureCustomMonsterB(model: Model): ()
	EnsureCharacterSubfolders(model, {
		Idle = "rbxassetid://93776965955314",
		Walk = "rbxassetid://70561212711758",
		Chase = "rbxassetid://70561212711758",
		Attack = "rbxassetid://87955909093060",
		Emerge = "rbxassetid://90738006184228",
		Despawn = "",
		Hatch = "",
	})
	model:SetAttribute("CustomRigSource", "S5_EntityLv0")
	model:SetAttribute("CombatCenterPart", "Torso")
	model:SetAttribute("GlowHostPart", "Torso")
	model:SetAttribute("CombatHitRadius", 2.8)
	ClearMonsterAttackAttributes(model)
end

local function EnsureCustomMonsterA(model: Model): ()
	local source = model:GetAttribute("CustomRigSource")
	local isHakiran = (source == "N1_Hakiran")
	local glowColor = Color3.fromRGB(115, 205, 255)
	local hostName = if isHakiran then "Torso" else "GhostJason3"
	local hostPart = model:FindFirstChild(hostName) or model:FindFirstChild("UpperTorso") or model.PrimaryPart
	if hostPart and hostPart:IsA("BasePart") then
		local light = hostPart:FindFirstChild("MonsterGlow")
		if not (light and light:IsA("PointLight")) then
			local pl = Instance.new("PointLight")
			pl.Name = "MonsterGlow"
			pl.Color = glowColor
			pl.Range = if isHakiran then 14 else 12.5
			pl.Brightness = 1.4
			pl.Parent = hostPart
		end
		local aura = hostPart:FindFirstChild("FogAura")
		if not (aura and aura:IsA("ParticleEmitter")) then
			local mist = Instance.new("ParticleEmitter")
			mist.Name = "FogAura"
			mist.Color = ColorSequence.new(glowColor)
			mist.Rate = 14
			mist.Lifetime = NumberRange.new(0.9, 1.5)
			mist.Speed = NumberRange.new(0.5, 1.6)
			mist.Size = NumberSequence.new({ NumberSequenceKeypoint.new(0, 1.4), NumberSequenceKeypoint.new(1, 2.8) })
			mist.Transparency = NumberSequence.new({ NumberSequenceKeypoint.new(0, 0.45), NumberSequenceKeypoint.new(1, 1) })
			mist.Parent = hostPart
		end
	end
	if isHakiran then
		-- 保留模板中已写入的自定义动画 ID，空槽位补齐已发布自有 ID
		local hakiranDefaults: { [string]: string } = {
			Walk = "rbxassetid://123004299366197",
			Chase = "rbxassetid://113303748671038",
			Attack = "rbxassetid://132076127305117",
		}
		local animFolder = EnsureFolder(model, "Animations")
		for _, animName in { "Idle", "Walk", "Chase", "Attack", "Despawn", "Hatch" } do
			local existing = animFolder:FindFirstChild(animName)
			local defaultId = hakiranDefaults[animName] or ""
			if existing and existing:IsA("Animation") then
				if existing.AnimationId == "" and defaultId ~= "" then
					existing.AnimationId = defaultId
				end
			else
				local a = Instance.new("Animation")
				a.Name = animName
				a.AnimationId = defaultId
				a.Parent = animFolder
			end
		end
		local soundFolder = EnsureFolder(model, "Sounds")
		for _, sndName in { "Footstep", "Breathing", "Alert", "Attack", "Despawn", "Roar" } do
			if not soundFolder:FindFirstChild(sndName) then
				local s = Instance.new("Sound")
				s.Name = sndName
				s.SoundId = ""
				s.Parent = soundFolder
			end
		end
		model:SetAttribute("CustomRigSource", "N1_Hakiran")
		model:SetAttribute("CombatCenterPart", "Torso")
		model:SetAttribute("GlowHostPart", "Torso")
		model:SetAttribute("CombatHitRadius", 2.8)
		model:SetAttribute("ChaseAnimSpeed", 1.2)
		model:SetAttribute("EnragedChaseAnimSpeed", 1.5)
	else
		EnsureCharacterSubfolders(model, {
			Idle = "rbxassetid://139521882106727",
			Walk = "rbxassetid://104688611110168",
			Chase = "rbxassetid://104688611110168",
			Attack = "rbxassetid://132572769571034",
			Despawn = "",
			Hatch = "",
		})
		model:SetAttribute("CustomRigSource", "Enemy_Ghost")
		model:SetAttribute("RootHeightOffset", 0)
		model:SetAttribute("CombatCenterPart", "GhostJason3")
		model:SetAttribute("CombatHitRadius", 2.7)
		model:SetAttribute("EyeHeightOffset", 6.2)
		model:SetAttribute("BillboardOffsetY", 8.9)
		model:SetAttribute("GlowHostPart", "GhostJason3")
		model:SetAttribute("ChaseAnimSpeed", 1.35)
		model:SetAttribute("EnragedChaseAnimSpeed", 1.65)
	end
	ClearMonsterAttackAttributes(model)
end

local function BuildWhiteboxMonster(name: string, scale: number, bodyColor: Color3, glowColor: Color3, variant: string): ()
	ReplaceChild(charsFolder, name, function(): Instance
		local clone = whiteTemplate:Clone()
		clone.Name = name
		clone:ScaleTo(scale)
		for _, desc in clone:GetDescendants() do
			if desc:IsA("BasePart") then
				desc.Anchored = (desc.Name == "HumanoidRootPart")
				desc.Massless = (desc.Name ~= "HumanoidRootPart")
				desc.CanCollide = false
				desc.CanTouch = false
				desc.CanQuery = true
				desc.Color = bodyColor
				desc.Material = Enum.Material.SmoothPlastic
				if desc.Name == "HumanoidRootPart" then
					desc.Transparency = 1
					desc.CanQuery = false
				end
			elseif desc:IsA("Decal") or desc:IsA("Texture") then
				desc:Destroy()
			end
		end
		local head = clone:FindFirstChild("Head")
		local torso = clone:FindFirstChild("UpperTorso")
		if head and head:IsA("BasePart") then
			for _, side in { -0.26 * scale, 0.26 * scale } do
				local eye = Instance.new("Part")
				eye.Name = "HorrorEye"
				eye.Shape = Enum.PartType.Ball
				eye.Material = Enum.Material.Neon
				eye.Color = glowColor
				eye.Size = Vector3.new(0.24, 0.24, 0.24) * scale
				eye.Anchored = false
				eye.Massless = true
				eye.CanCollide = false
				eye.CanQuery = false
				eye.CFrame = head.CFrame * CFrame.new(side, 0.14 * scale, -0.52 * scale)
				eye.Parent = clone
				local weld = Instance.new("WeldConstraint")
				weld.Part0 = head
				weld.Part1 = eye
				weld.Parent = eye
			end
			if variant == "B" or variant == "C" then
				for _, side in { -0.42 * scale, 0.42 * scale } do
					local horn = Instance.new("Part")
					horn.Name = "HorrorHorn"
					horn.Material = Enum.Material.Neon
					horn.Color = glowColor
					horn.Size = Vector3.new(0.18, 0.85, 0.18) * scale
					horn.Anchored = false
					horn.Massless = true
					horn.CanCollide = false
					horn.CanQuery = false
					horn.CFrame = head.CFrame * CFrame.new(side, 0.58 * scale, 0) * CFrame.Angles(0, 0, if side < 0 then 0.35 else -0.35)
					horn.Parent = clone
					local weld = Instance.new("WeldConstraint")
					weld.Part0 = head
					weld.Part1 = horn
					weld.Parent = horn
				end
			end
		end
		if torso and torso:IsA("BasePart") then
			local light = Instance.new("PointLight")
			light.Name = "MonsterGlow"
			light.Color = glowColor
			light.Range = 10 * scale
			light.Brightness = 1.4
			light.Parent = torso
			if variant == "A" then
				local mist = Instance.new("ParticleEmitter")
				mist.Name = "FogAura"
				mist.Color = ColorSequence.new(glowColor)
				mist.Rate = 14
				mist.Lifetime = NumberRange.new(0.9, 1.5)
				mist.Speed = NumberRange.new(0.5, 1.6)
				mist.Size = NumberSequence.new({ NumberSequenceKeypoint.new(0, 1.4), NumberSequenceKeypoint.new(1, 2.8) })
				mist.Transparency = NumberSequence.new({ NumberSequenceKeypoint.new(0, 0.45), NumberSequenceKeypoint.new(1, 1) })
				mist.Parent = torso
			elseif variant == "C" then
				local core = Instance.new("Part")
				core.Name = "HatchCore"
				core.Shape = Enum.PartType.Ball
				core.Material = Enum.Material.Neon
				core.Color = glowColor
				core.Size = Vector3.new(0.85, 0.85, 0.85) * scale
				core.Anchored = false
				core.Massless = true
				core.CanCollide = false
				core.CanQuery = false
				core.CFrame = torso.CFrame
				core.Parent = clone
				local weld = Instance.new("WeldConstraint")
				weld.Part0 = torso
				weld.Part1 = core
				weld.Parent = core
			end
		end
		EnsureCharacterSubfolders(clone)
		if variant == "B" or variant == "C" then
			ClearMonsterAttackAttributes(clone)
		end
		return clone
	end)
end

local existingMonsterA = charsFolder:FindFirstChild("MonsterA_Fog")
local sourceA = if existingMonsterA then existingMonsterA:GetAttribute("CustomRigSource") else nil
if existingMonsterA and existingMonsterA:IsA("Model") and (existingMonsterA:FindFirstChildOfClass("AnimationController") ~= nil or sourceA == "Enemy_Ghost" or sourceA == "N1_Hakiran") then
	EnsureCustomMonsterA(existingMonsterA)
else
	BuildWhiteboxMonster("MonsterA_Fog", 1.22, Color3.fromRGB(28, 36, 48), Color3.fromRGB(135, 220, 255), "A")
end

local existingMonsterB = charsFolder:FindFirstChild("MonsterB_Ritual")
if existingMonsterB and existingMonsterB:IsA("Model") and existingMonsterB:GetAttribute("CustomRigSource") == "S5_EntityLv0" then
	EnsureCustomMonsterB(existingMonsterB)
else
	BuildWhiteboxMonster("MonsterB_Ritual", 0.95, Color3.fromRGB(36, 16, 22), Color3.fromRGB(255, 55, 85), "B")
end

local existingMonsterC = charsFolder:FindFirstChild("MonsterC_Hatch")
if existingMonsterC and existingMonsterC:IsA("Model") and existingMonsterC:GetAttribute("CustomRigSource") == "A1_Demogorgon" then
	EnsureCustomMonsterC(existingMonsterC)
else
	BuildWhiteboxMonster("MonsterC_Hatch", 1.45, Color3.fromRGB(32, 16, 44), Color3.fromRGB(215, 70, 255), "C")
end

-- MonsterEgg 模板（Blender 精细 Mesh 已上传 Open Cloud：MonsterEgg=129270069105694，EggDebris_Broken=85654935349640，EggDebris_Hatched=95456827020412；此处保留兜底装配）
ReplaceChild(effectsFolder, "MonsterEgg", function(): Instance
	local m = Instance.new("Model")

	local shell = Instance.new("Part")
	shell.Name = "ShellMesh"
	shell.Shape = Enum.PartType.Ball
	shell.Size = Vector3.new(8.4, 10.8, 8.4)
	shell.Material = Enum.Material.Glass
	shell.Color = Color3.fromRGB(88, 36, 126)
	shell.Transparency = 0.24
	shell.Anchored = true
	shell.CanCollide = true
	shell.CanQuery = true
	shell.Position = Vector3.new(0, 5.4, 0)
	shell.Parent = m

	local inner = Instance.new("Part")
	inner.Name = "InnerEmbryo"
	inner.Shape = Enum.PartType.Ball
	inner.Size = Vector3.new(4.0, 5.6, 4.0)
	inner.Material = Enum.Material.Neon
	inner.Color = Color3.fromRGB(78, 16, 108)
	inner.Transparency = 0.14
	inner.Anchored = true
	inner.CanCollide = false
	inner.CanQuery = false
	inner.Position = Vector3.new(0, 5.0, 0)
	inner.Parent = m

	for stage = 1, 4 do
		local crack = Instance.new("Part")
		crack.Name = "CrackStage" .. stage
		crack.Size = Vector3.new(0.56, 2.8 + stage * 0.9, 8.7)
		crack.Material = Enum.Material.Neon
		crack.Color = Color3.fromRGB(255, 182, 68)
		crack.Transparency = 1
		crack.Anchored = true
		crack.CanCollide = false
		crack.CanQuery = false
		crack.CFrame = CFrame.new(0, 5.4, 0) * CFrame.Angles(0, (stage - 1) * math.pi * 0.25, (stage - 2.5) * 0.32)
		crack.Parent = m
	end

	local light = Instance.new("PointLight")
	light.Name = "PulseLight"
	light.Color = Color3.fromRGB(210, 65, 255)
	light.Range = 20
	light.Brightness = 1.6
	light.Parent = shell

	local sparkAtt = Instance.new("Attachment")
	sparkAtt.Name = "HitSparkAttachment"
	sparkAtt.Parent = shell

	local spark = Instance.new("ParticleEmitter")
	spark.Name = "HitSparks"
	spark.Color = ColorSequence.new(Color3.fromRGB(255, 215, 110), Color3.fromRGB(255, 110, 45))
	spark.Enabled = false
	spark.Lifetime = NumberRange.new(0.2, 0.45)
	spark.Speed = NumberRange.new(10, 18)
	spark.Size = NumberSequence.new(0.35, 0)
	spark.Parent = sparkAtt

	local slime = Instance.new("ParticleEmitter")
	slime.Name = "SlimeSplash"
	slime.Color = ColorSequence.new(Color3.fromRGB(175, 55, 255), Color3.fromRGB(70, 18, 110))
	slime.Enabled = false
	slime.Lifetime = NumberRange.new(0.28, 0.55)
	slime.Speed = NumberRange.new(6, 13)
	slime.Acceleration = Vector3.new(0, -28, 0)
	slime.Size = NumberSequence.new(0.42, 0.08)
	slime.Parent = sparkAtt

	local shockRing = Instance.new("ParticleEmitter")
	shockRing.Name = "ShockRing"
	shockRing.Color = ColorSequence.new(Color3.fromRGB(235, 130, 255))
	shockRing.Enabled = false
	shockRing.Lifetime = NumberRange.new(0.2, 0.3)
	shockRing.Speed = NumberRange.new(0, 0)
	shockRing.Size = NumberSequence.new(1.4, 5.2)
	shockRing.Parent = sparkAtt

	local cocoonAura = Instance.new("ParticleEmitter")
	cocoonAura.Name = "CocoonAura"
	cocoonAura.Color = ColorSequence.new(Color3.fromRGB(155, 45, 225), Color3.fromRGB(50, 12, 75))
	cocoonAura.Rate = 12
	cocoonAura.Lifetime = NumberRange.new(0.7, 1.3)
	cocoonAura.Speed = NumberRange.new(1.0, 2.5)
	cocoonAura.Size = NumberSequence.new(0.55, 1.35)
	cocoonAura.Parent = shell

	local ringPart = Instance.new("Part")
	ringPart.Name = "GroundDangerRing"
	ringPart.Size = Vector3.new(11.2, 0.05, 11.2)
	ringPart.Position = Vector3.new(0, 0.04, 0)
	ringPart.Transparency = 1
	ringPart.Anchored = true
	ringPart.CanCollide = false
	ringPart.CanQuery = false
	ringPart.Parent = m

	local heart = Instance.new("Sound")
	heart.Name = "HeartSound"
	heart.SoundId = ""
	heart.Looped = true
	heart.Parent = shell

	m:SetAttribute("GroundPivot", true)
	m:SetAttribute("BillboardOffsetY", 6.5)
	m.PrimaryPart = shell
	return m
end)

ReplaceChild(effectsFolder, "EggDebris_Broken", function(): Instance
	local m = Instance.new("Model")
	local root = Instance.new("Part")
	root.Name = "Center"
	root.Size = Vector3.new(1, 0.2, 1)
	root.Transparency = 1
	root.Anchored = true
	root.CanCollide = false
	root.CanQuery = false
	root.Parent = m
	for i = 1, 6 do
		local shard = Instance.new("Part")
		shard.Name = "BrokenShard_" .. i
		shard.Size = Vector3.new(2.8, 0.9, 2.2)
		shard.Color = Color3.fromRGB(110, 60, 145)
		shard.Material = Enum.Material.Slate
		shard.Anchored = true
		shard.CanCollide = false
		shard.CanQuery = false
		local angle = (i / 6) * math.pi * 2
		shard.CFrame = CFrame.new(math.cos(angle) * 4.2, 0.5, math.sin(angle) * 4.2) * CFrame.Angles(0.2, angle, 0.35)
		shard.Parent = m
	end
	m.PrimaryPart = root
	return m
end)

ReplaceChild(effectsFolder, "EggDebris_Hatched", function(): Instance
	local m = Instance.new("Model")
	local cup = Instance.new("Part")
	cup.Name = "HatchedShellBase"
	cup.Shape = Enum.PartType.Cylinder
	cup.Size = Vector3.new(3.6, 8.0, 8.0)
	cup.Color = Color3.fromRGB(70, 22, 95)
	cup.Material = Enum.Material.Neon
	cup.Transparency = 0.25
	cup.Anchored = true
	cup.CanCollide = false
	cup.CanQuery = false
	cup.CFrame = CFrame.new(0, 1.8, 0) * CFrame.Angles(0, 0, math.pi * 0.5)
	cup.Parent = m
	m.PrimaryPart = cup
	return m
end)

ReplaceChild(effectsFolder, "MutatingAura", function(): Instance
	local holder = Instance.new("Part")
	holder.Anchored = true
	holder.CanCollide = false
	holder.CanQuery = false
	holder.Transparency = 1
	holder.Size = Vector3.new(1, 1, 1)
	local p = Instance.new("ParticleEmitter")
	p.Name = "PurpleMist"
	p.Color = ColorSequence.new(Color3.fromRGB(185, 55, 255), Color3.fromRGB(65, 15, 95))
	p.Rate = 24
	p.Lifetime = NumberRange.new(0.6, 1.2)
	p.Speed = NumberRange.new(1.2, 3.0)
	p.Size = NumberSequence.new(0.7, 1.6)
	p.Transparency = NumberSequence.new(0.2, 1)
	p.Parent = holder
	local l = Instance.new("PointLight")
	l.Color = Color3.fromRGB(190, 60, 255)
	l.Range = 10
	l.Brightness = 1.6
	l.Parent = holder
	return holder
end)

ReplaceChild(effectsFolder, "WallRitualVfx", function(): Instance
	local holder = Instance.new("Part")
	holder.Anchored = true
	holder.CanCollide = false
	holder.CanQuery = false
	holder.Transparency = 1
	holder.Size = Vector3.new(7.5, 6.5, 0.2)

	local glowLight = Instance.new("PointLight")
	glowLight.Name = "WallGlowLight"
	glowLight.Color = Color3.fromRGB(165, 16, 22)
	glowLight.Brightness = 0.8
	glowLight.Range = 9
	glowLight.Shadows = false
	glowLight.Parent = holder

	local mist = Instance.new("ParticleEmitter")
	mist.Name = "AmbientMist"
	mist.Enabled = true
	mist.Rate = 10
	mist.Lifetime = NumberRange.new(2.0, 3.4)
	mist.Speed = NumberRange.new(0.35, 1.0)
	mist.SpreadAngle = Vector2.new(55, 55)
	mist.Color = ColorSequence.new(Color3.fromRGB(18, 6, 10), Color3.fromRGB(68, 8, 14))
	mist.Size = NumberSequence.new({
		NumberSequenceKeypoint.new(0, 1.6),
		NumberSequenceKeypoint.new(0.5, 3.0),
		NumberSequenceKeypoint.new(1, 4.2),
	})
	mist.Transparency = NumberSequence.new({
		NumberSequenceKeypoint.new(0, 1),
		NumberSequenceKeypoint.new(0.25, 0.42),
		NumberSequenceKeypoint.new(0.75, 0.55),
		NumberSequenceKeypoint.new(1, 1),
	})
	mist.LightEmission = 0.05
	mist.ZOffset = -0.3
	mist.Parent = holder

	local ember = Instance.new("ParticleEmitter")
	ember.Name = "EmberRise"
	ember.Enabled = true
	ember.Rate = 8
	ember.Lifetime = NumberRange.new(0.9, 1.7)
	ember.Speed = NumberRange.new(1.6, 3.8)
	ember.SpreadAngle = Vector2.new(35, 35)
	ember.Acceleration = Vector3.new(0, 2.4, 0)
	ember.Drag = 1.5
	ember.Color = ColorSequence.new(Color3.fromRGB(255, 95, 70), Color3.fromRGB(195, 12, 18))
	ember.Size = NumberSequence.new({
		NumberSequenceKeypoint.new(0, 0.16),
		NumberSequenceKeypoint.new(0.6, 0.10),
		NumberSequenceKeypoint.new(1, 0),
	})
	ember.Transparency = NumberSequence.new({
		NumberSequenceKeypoint.new(0, 0.1),
		NumberSequenceKeypoint.new(1, 1),
	})
	ember.LightEmission = 0.95
	ember.Parent = holder

	local pulse = Instance.new("ParticleEmitter")
	pulse.Name = "DangerPulse"
	pulse.Enabled = false
	pulse.Rate = 0
	pulse.Orientation = Enum.ParticleOrientation.VelocityPerpendicular
	pulse.Lifetime = NumberRange.new(0.55, 0.75)
	pulse.Speed = NumberRange.new(0.15, 0.25)
	pulse.EmissionDirection = Enum.NormalId.Front
	pulse.Color = ColorSequence.new(Color3.fromRGB(255, 75, 75), Color3.fromRGB(175, 14, 22))
	pulse.Size = NumberSequence.new({
		NumberSequenceKeypoint.new(0, 1.8),
		NumberSequenceKeypoint.new(0.45, 5.2),
		NumberSequenceKeypoint.new(1, 7.6),
	})
	pulse.Transparency = NumberSequence.new({
		NumberSequenceKeypoint.new(0, 0.24),
		NumberSequenceKeypoint.new(0.6, 0.52),
		NumberSequenceKeypoint.new(1, 1),
	})
	pulse.LightEmission = 0.9
	pulse.Parent = holder

	local sparks = Instance.new("ParticleEmitter")
	sparks.Name = "BanishSparks"
	sparks.Enabled = false
	sparks.Color = ColorSequence.new(Color3.fromRGB(225, 251, 255), Color3.fromRGB(70, 175, 255))
	sparks.Lifetime = NumberRange.new(0.25, 0.55)
	sparks.Speed = NumberRange.new(6, 14)
	sparks.Size = NumberSequence.new(0.28, 0)
	sparks.LightEmission = 0.9
	sparks.Parent = holder

	local burst = Instance.new("ParticleEmitter")
	burst.Name = "SummonBurst"
	burst.Enabled = false
	burst.Color = ColorSequence.new(Color3.fromRGB(255, 165, 120), Color3.fromRGB(255, 35, 55))
	burst.Lifetime = NumberRange.new(0.5, 1.1)
	burst.Speed = NumberRange.new(10, 24)
	burst.Size = NumberSequence.new(1.3, 0.15)
	burst.LightEmission = 0.9
	burst.Parent = holder
	return holder
end)

ReplaceChild(effectsFolder, "FogOverlayEmitter", function(): Instance
	local holder = Instance.new("Part")
	holder.Anchored = true
	holder.CanCollide = false
	holder.CanQuery = false
	holder.Transparency = 1
	holder.Size = Vector3.new(120, 2, 70)
	local fog = Instance.new("ParticleEmitter")
	fog.Name = "FloorFog"
	fog.Texture = "rbxassetid://129551074014559"
	fog.Enabled = false
	fog.Rate = 18
	fog.Lifetime = NumberRange.new(3.5, 6.0)
	fog.Speed = NumberRange.new(0.6, 1.5)
	fog.Color = ColorSequence.new(Color3.fromRGB(125, 145, 175))
	fog.Size = NumberSequence.new(12, 18)
	fog.Transparency = NumberSequence.new({
		NumberSequenceKeypoint.new(0, 1),
		NumberSequenceKeypoint.new(0.35, 0.72),
		NumberSequenceKeypoint.new(0.75, 0.72),
		NumberSequenceKeypoint.new(1, 1),
	})
	fog.Parent = holder
	return holder
end)

-- 4. ReplicatedStorage.UI 模板构建（严格遵循 roblox-ui-system，复用恶魔商店美术风格）
local uiRoot = EnsureFolder(RS, "UI")
local screenGui = uiRoot:WaitForChild("GameScreenGui") :: ScreenGui
local centerFrame = screenGui:WaitForChild("CenterFrame") :: Frame

local UI_ASSETS = {
	frame_money = "rbxassetid://80584155701420",
	frame_evilshop_1 = "rbxassetid://136102281278893",
	frame_evilshop_3 = "rbxassetid://100717016313122",
	fog_vignette = "rbxassetid://92847431139242",
	icon_day_sun = "rbxassetid://96548204001949",
	icon_night_moon = "rbxassetid://100968094380358",
	icon_anomaly_warn = "rbxassetid://83186524130584",
	icon_skull_emblem = "rbxassetid://100390769278736",
	icon_respawn_cartoon_skull = "rbxassetid://90721211337320",
	icon_wipe_cartoon_skull = "rbxassetid://101867494399926",
	icon_event_monster_a = "rbxassetid://125823120305631",
	icon_event_wall_ritual = "rbxassetid://101868192295474",
	icon_event_monster_b = "rbxassetid://110243012577481",
	icon_event_mutating_corpse = "rbxassetid://95303758206925",
	icon_event_monster_egg = "rbxassetid://100224465851967",
	icon_event_monster_c = "rbxassetid://80333521810363",
	icon_dawn_sunrise = "rbxassetid://110617602527739",
	icon_diamond_filled = "rbxassetid://80525792931371",
	icon_diamond_active = "rbxassetid://91788390936292",
	icon_diamond_empty = "rbxassetid://127952685784861",
	icon_revive_talisman = "rbxassetid://79775456444361",
	icon_city_population = "rbxassetid://87866334493590",
	backdrop_city_pop_glow = "rbxassetid://87512447181662",
}

local function AddTextStroke(label: TextLabel, thickness: number?, color: Color3?): UIStroke
	local stroke = Instance.new("UIStroke")
	stroke.StrokeSizingMode = Enum.StrokeSizingMode.ScaledSize
	stroke.Thickness = thickness or 0.055
	stroke.Color = color or Color3.fromRGB(16, 12, 24)
	stroke.Parent = label
	return stroke
end

local function AddContainerStroke(obj: GuiObject, thickness: number?, color: Color3?): UIStroke
	local stroke = Instance.new("UIStroke")
	stroke.StrokeSizingMode = Enum.StrokeSizingMode.ScaledSize
	stroke.Thickness = thickness or 0.015
	stroke.Color = color or Color3.fromRGB(255, 255, 255)
	stroke.Transparency = 0.65
	stroke.Parent = obj
	return stroke
end

local function MakeSingleLineLabel(name: string, designSize: number, size: UDim2, pos: UDim2, color: Color3?, font: Enum.Font?): TextLabel
	local lbl = Instance.new("TextLabel")
	lbl.Name = name
	lbl.BackgroundTransparency = 1
	lbl.Size = size
	lbl.Position = pos
	lbl.Font = font or Enum.Font.BuilderSansExtraBold
	lbl.TextSize = designSize
	lbl:SetAttribute("DesignTextSize", designSize)
	lbl.TextScaled = false
	lbl.TextWrapped = false
	lbl.TextColor3 = color or Color3.new(1, 1, 1)
	lbl.Text = ""
	AddTextStroke(lbl, 0.055)
	return lbl
end

-- 清理旧版挂在 CenterFrame 下的全屏节点，避免残留遮挡
for _, legacyName in { "FogVignetteFrame", "RespawnOverlayFrame", "WipeResetOverlayFrame" } do
	local legacy = centerFrame:FindFirstChild(legacyName)
	if legacy then
		legacy:Destroy()
	end
end

-- 4.1 GameScreenGui 全视口铺满背景层（挂在根部，随真实视口尺寸 100% 铺满）
ReplaceChild(screenGui, "FogVignetteBackdrop", function(): Instance
	local img = Instance.new("ImageLabel")
	img.Position = UDim2.fromScale(0, 0)
	img.Size = UDim2.fromScale(1, 1)
	img.BackgroundTransparency = 1
	img.BorderSizePixel = 0
	img.Image = UI_ASSETS.fog_vignette
	img.ImageColor3 = Color3.fromRGB(22, 28, 46)
	img.ImageTransparency = 0.45
	img.ScaleType = Enum.ScaleType.Stretch
	img.ZIndex = 1
	img.Active = false
	img.Visible = false
	return img
end)

ReplaceChild(screenGui, "RespawnBackdrop", function(): Instance
	local f = Instance.new("Frame")
	f.Position = UDim2.fromScale(0, 0)
	f.Size = UDim2.fromScale(1, 1)
	f.BackgroundColor3 = Color3.fromRGB(10, 6, 16)
	f.BackgroundTransparency = 0.18
	f.BorderSizePixel = 0
	f.ZIndex = 950
	f.Active = true
	f.Visible = false
	local grad = Instance.new("UIGradient")
	grad.Color = ColorSequence.new(Color3.fromRGB(18, 6, 16), Color3.fromRGB(6, 4, 10))
	grad.Rotation = 90
	grad.Parent = f
	return f
end)

ReplaceChild(screenGui, "TalismanBackdrop", function(): Instance
	local f = Instance.new("Frame")
	f.Position = UDim2.fromScale(0, 0)
	f.Size = UDim2.fromScale(1, 1)
	f.BackgroundColor3 = Color3.fromRGB(12, 6, 18)
	f.BackgroundTransparency = 0.35
	f.BorderSizePixel = 0
	f.ZIndex = 955
	f.Active = true
	f.Visible = false
	local grad = Instance.new("UIGradient")
	grad.Color = ColorSequence.new(Color3.fromRGB(26, 10, 32), Color3.fromRGB(8, 4, 14))
	grad.Rotation = 90
	grad.Parent = f
	return f
end)

ReplaceChild(screenGui, "WipeResetBackdrop", function(): Instance
	local f = Instance.new("Frame")
	f.Position = UDim2.fromScale(0, 0)
	f.Size = UDim2.fromScale(1, 1)
	f.BackgroundColor3 = Color3.fromRGB(18, 4, 10)
	f.BackgroundTransparency = 0.08
	f.BorderSizePixel = 0
	f.ZIndex = 970
	f.Active = true
	f.Visible = false
	local grad = Instance.new("UIGradient")
	grad.Color = ColorSequence.new(Color3.fromRGB(40, 6, 14), Color3.fromRGB(8, 3, 6))
	grad.Rotation = 90
	grad.Parent = f
	return f
end)

-- 4.2 恐怖覆盖层 1920x1080 居中画布（高于 OverlayCanvas Z=900，确保盖住金币栏）
ReplaceChild(screenGui, "HorrorOverlayCanvas", function(): Instance
	local canvas = Instance.new("Frame")
	canvas.Size = UDim2.fromOffset(1920, 1080)
	canvas.AnchorPoint = Vector2.new(0.5, 0.5)
	canvas.Position = UDim2.fromScale(0.5, 0.5)
	canvas.BackgroundTransparency = 1
	canvas.ZIndex = 980
	local uiScale = Instance.new("UIScale")
	uiScale.Scale = 1
	uiScale.Parent = canvas

	local respawn = Instance.new("Frame")
	respawn.Name = "RespawnOverlayFrame"
	respawn.Size = UDim2.fromScale(1, 1)
	respawn.BackgroundTransparency = 1
	respawn.ZIndex = 981
	respawn.Visible = false
	respawn.Parent = canvas

	local rCard = Instance.new("ImageLabel")
	rCard.Name = "CardPanel"
	rCard.AnchorPoint = Vector2.new(0.5, 0.5)
	rCard.Position = UDim2.fromOffset(960, 560)
	rCard.Size = UDim2.fromOffset(740, 390)
	rCard.BackgroundTransparency = 1
	rCard.Image = UI_ASSETS.frame_evilshop_1
	rCard.ScaleType = Enum.ScaleType.Stretch
	rCard.ZIndex = 982
	rCard.Parent = respawn

	local rSkull = Instance.new("ImageLabel")
	rSkull.Name = "SkullEmblem"
	rSkull.AnchorPoint = Vector2.new(0.5, 0.5)
	rSkull.Position = UDim2.fromOffset(370, 16)
	rSkull.Size = UDim2.fromOffset(220, 220)
	rSkull.BackgroundTransparency = 1
	rSkull.Image = UI_ASSETS.icon_respawn_cartoon_skull
	rSkull.ScaleType = Enum.ScaleType.Fit
	rSkull.ZIndex = 984
	rSkull.Parent = rCard

	local rTitle = MakeSingleLineLabel("RespawnTitleText", 50, UDim2.fromOffset(660, 68), UDim2.fromOffset(40, 138), Color3.fromRGB(255, 110, 128))
	rTitle.AutoLocalize = false
	rTitle.Text = "FALLEN IN THE DARK"
	rTitle.ZIndex = 985
	rTitle.Parent = rCard

	local rBox = Instance.new("ImageLabel")
	rBox.Name = "TimerBox"
	rBox.Position = UDim2.fromOffset(60, 228)
	rBox.Size = UDim2.fromOffset(620, 92)
	rBox.BackgroundTransparency = 1
	rBox.Image = UI_ASSETS.frame_evilshop_3
	rBox.ScaleType = Enum.ScaleType.Slice
	rBox.SliceCenter = Rect.new(24, 24, 64, 64)
	rBox.ZIndex = 983
	rBox.Parent = rCard

	local rTimer = MakeSingleLineLabel("RespawnTimerText", 38, UDim2.fromOffset(588, 72), UDim2.fromOffset(16, 10), Color3.fromRGB(245, 244, 255))
	rTimer.AutoLocalize = false
	rTimer.Text = "RESPAWNING IN BASEMENT: 10s"
	rTimer.ZIndex = 985
	rTimer.Parent = rBox

	local wipe = Instance.new("Frame")
	wipe.Name = "WipeResetOverlayFrame"
	wipe.Size = UDim2.fromScale(1, 1)
	wipe.BackgroundTransparency = 1
	wipe.ZIndex = 990
	wipe.Visible = false
	wipe.Parent = canvas

	local wCard = Instance.new("ImageLabel")
	wCard.Name = "CardPanel"
	wCard.AnchorPoint = Vector2.new(0.5, 0.5)
	wCard.Position = UDim2.fromOffset(960, 560)
	wCard.Size = UDim2.fromOffset(840, 420)
	wCard.BackgroundTransparency = 1
	wCard.Image = UI_ASSETS.frame_evilshop_1
	wCard.ImageColor3 = Color3.fromRGB(255, 195, 208)
	wCard.ScaleType = Enum.ScaleType.Stretch
	wCard.ZIndex = 991
	wCard.Parent = wipe

	local wSkull = Instance.new("ImageLabel")
	wSkull.Name = "SkullEmblem"
	wSkull.AnchorPoint = Vector2.new(0.5, 0.5)
	wSkull.Position = UDim2.fromOffset(420, 14)
	wSkull.Size = UDim2.fromOffset(250, 250)
	wSkull.BackgroundTransparency = 1
	wSkull.Image = UI_ASSETS.icon_wipe_cartoon_skull
	wSkull.ScaleType = Enum.ScaleType.Fit
	wSkull.ZIndex = 994
	wSkull.Parent = wCard

	local wTitle = MakeSingleLineLabel("WipeTitleText", 58, UDim2.fromOffset(760, 82), UDim2.fromOffset(40, 152), Color3.fromRGB(255, 74, 96))
	wTitle.AutoLocalize = false
	wTitle.Text = "ALL SURVIVORS FALLEN"
	wTitle.ZIndex = 995
	wTitle.Parent = wCard

	local wBox = Instance.new("ImageLabel")
	wBox.Name = "SubBox"
	wBox.Position = UDim2.fromOffset(70, 256)
	wBox.Size = UDim2.fromOffset(700, 88)
	wBox.BackgroundTransparency = 1
	wBox.Image = UI_ASSETS.frame_evilshop_3
	wBox.ImageColor3 = Color3.fromRGB(255, 200, 210)
	wBox.ScaleType = Enum.ScaleType.Slice
	wBox.SliceCenter = Rect.new(24, 24, 64, 64)
	wBox.ZIndex = 992
	wBox.Parent = wCard

	local wSub = MakeSingleLineLabel("WipeSubText", 36, UDim2.fromOffset(668, 68), UDim2.fromOffset(16, 10), Color3.fromRGB(255, 234, 238))
	wSub.AutoLocalize = false
	wSub.Text = "RESETTING SHIFT TO DAY 1..."
	wSub.ZIndex = 995
	wSub.Parent = wBox

	local specBar = Instance.new("ImageLabel")
	specBar.Name = "SpectatorControls"
	specBar.AnchorPoint = Vector2.new(0.5, 1)
	specBar.Position = UDim2.fromOffset(960, 1044)
	specBar.Size = UDim2.fromOffset(660, 108)
	specBar.BackgroundTransparency = 1
	specBar.Image = UI_ASSETS.frame_evilshop_3
	specBar.ScaleType = Enum.ScaleType.Slice
	specBar.SliceCenter = Rect.new(24, 24, 64, 64)
	specBar.ZIndex = 986
	specBar.Visible = false
	specBar.Parent = canvas

	local function MakeSpectatorNavButton(btnName: string, posX: number, labelText: string): TextButton
		local btn = Instance.new("TextButton")
		btn.Name = btnName
		btn.AnchorPoint = Vector2.new(0, 0.5)
		btn.Position = UDim2.fromOffset(posX, 54)
		btn.Size = UDim2.fromOffset(88, 76)
		btn.BackgroundColor3 = Color3.fromRGB(48, 26, 68)
		btn.BorderSizePixel = 0
		btn.AutoButtonColor = true
		btn.Font = Enum.Font.BuilderSansExtraBold
		btn.TextSize = 36
		btn.TextColor3 = Color3.fromRGB(255, 240, 248)
		btn.Text = labelText
		btn.AutoLocalize = false
		btn.ZIndex = 987
		btn:SetAttribute("HasInteractionEffect", true)
		local btnCorner = Instance.new("UICorner")
		btnCorner.CornerRadius = UDim.new(0, 12)
		btnCorner.Parent = btn
		local btnScale = Instance.new("UIScale")
		btnScale.Scale = 1
		btnScale.Parent = btn
		AddContainerStroke(btn, 0.035, Color3.fromRGB(255, 130, 175))
		return btn
	end

	MakeSpectatorNavButton("PreviousSpectatorButton", 18, "<").Parent = specBar
	MakeSpectatorNavButton("NextSpectatorButton", 554, ">").Parent = specBar

	local specStatus = MakeSingleLineLabel("SpectatorStatusText", 30, UDim2.fromOffset(424, 42), UDim2.fromOffset(118, 14), Color3.fromRGB(255, 244, 250))
	specStatus.TextXAlignment = Enum.TextXAlignment.Center
	specStatus.AutoLocalize = false
	specStatus.Text = "SPECTATING: PLAYER"
	specStatus.ZIndex = 987
	specStatus.Parent = specBar

	local specRespawn = MakeSingleLineLabel("SpectatorRespawnText", 24, UDim2.fromOffset(424, 34), UDim2.fromOffset(118, 58), Color3.fromRGB(255, 168, 186))
	specRespawn.TextXAlignment = Enum.TextXAlignment.Center
	specRespawn.AutoLocalize = false
	specRespawn.Text = "RESPAWN: 10s"
	specRespawn.ZIndex = 987
	specRespawn.Parent = specBar

	local talismanModal = Instance.new("Frame")
	talismanModal.Name = "ReviveTalismanModal"
	talismanModal.Position = UDim2.fromScale(0, 0)
	talismanModal.Size = UDim2.fromScale(1, 1)
	talismanModal.BackgroundTransparency = 1
	talismanModal.ZIndex = 988
	talismanModal.Visible = false
	talismanModal.Parent = canvas

	local tCard = Instance.new("ImageLabel")
	tCard.Name = "ModalCard"
	tCard.AnchorPoint = Vector2.new(0.5, 0.5)
	tCard.Position = UDim2.fromOffset(960, 560)
	tCard.Size = UDim2.fromOffset(760, 480)
	tCard.BackgroundTransparency = 1
	tCard.Image = UI_ASSETS.frame_evilshop_1
	tCard.ScaleType = Enum.ScaleType.Stretch
	tCard.ZIndex = 989
	tCard.Parent = talismanModal

	local tCardScale = Instance.new("UIScale")
	tCardScale.Name = "CardScale"
	tCardScale.Scale = 1
	tCardScale.Parent = tCard

	local tGlow = Instance.new("Frame")
	tGlow.Name = "EmblemGlow"
	tGlow.AnchorPoint = Vector2.new(0.5, 0.5)
	tGlow.Position = UDim2.fromOffset(380, 8)
	tGlow.Size = UDim2.fromOffset(196, 196)
	tGlow.BackgroundColor3 = Color3.fromRGB(255, 190, 72)
	tGlow.BackgroundTransparency = 0.84
	tGlow.BorderSizePixel = 0
	tGlow.ZIndex = 990
	tGlow.Parent = tCard
	local tGlowCorner = Instance.new("UICorner")
	tGlowCorner.CornerRadius = UDim.new(1, 0)
	tGlowCorner.Parent = tGlow
	AddContainerStroke(tGlow, 0.022, Color3.fromRGB(255, 218, 120)).Transparency = 0.58

	local tEmblem = Instance.new("ImageLabel")
	tEmblem.Name = "TalismanEmblem"
	tEmblem.AnchorPoint = Vector2.new(0.5, 0.5)
	tEmblem.Position = UDim2.fromOffset(380, 8)
	tEmblem.Size = UDim2.fromOffset(210, 210)
	tEmblem.BackgroundTransparency = 1
	tEmblem.Image = UI_ASSETS.icon_revive_talisman
	tEmblem.ScaleType = Enum.ScaleType.Fit
	tEmblem.ZIndex = 992
	tEmblem.Parent = tCard

	local tTitle = MakeSingleLineLabel("TitleText", 48, UDim2.fromOffset(660, 58), UDim2.fromOffset(380, 114), Color3.fromRGB(255, 226, 120))
	tTitle.AnchorPoint = Vector2.new(0.5, 0)
	tTitle.AutoLocalize = true
	tTitle.Text = "REVIVE TALISMAN"
	tTitle.ZIndex = 992
	tTitle.Parent = tCard

	local tStockBadge = Instance.new("ImageLabel")
	tStockBadge.Name = "StockBadge"
	tStockBadge.AnchorPoint = Vector2.new(0.5, 0)
	tStockBadge.Position = UDim2.fromOffset(380, 178)
	tStockBadge.Size = UDim2.fromOffset(440, 48)
	tStockBadge.BackgroundTransparency = 1
	tStockBadge.Image = UI_ASSETS.frame_evilshop_3
	tStockBadge.ScaleType = Enum.ScaleType.Slice
	tStockBadge.SliceCenter = Rect.new(24, 24, 64, 64)
	tStockBadge.ZIndex = 990
	tStockBadge.Parent = tCard

	local tStockText = MakeSingleLineLabel("StockText", 26, UDim2.new(1, -28, 1, -8), UDim2.fromScale(0.5, 0.5), Color3.fromRGB(255, 212, 112))
	tStockText.AnchorPoint = Vector2.new(0.5, 0.5)
	tStockText.AutoLocalize = false
	tStockText.Text = "REVIVE TALISMAN STOCK: 2"
	tStockText.ZIndex = 992
	tStockText.Parent = tStockBadge

	local tDescText = MakeSingleLineLabel("DescText", 24, UDim2.fromOffset(660, 42), UDim2.fromOffset(380, 236), Color3.fromRGB(246, 236, 255), Enum.Font.BuilderSansBold)
	tDescText.AnchorPoint = Vector2.new(0.5, 0)
	tDescText.AutoLocalize = false
	tDescText.Text = "Revive on the spot with 5s invulnerability"
	tDescText.ZIndex = 992
	tDescText.Parent = tCard

	local tCdGroup = Instance.new("Frame")
	tCdGroup.Name = "CountdownGroup"
	tCdGroup.AnchorPoint = Vector2.new(0.5, 0)
	tCdGroup.Position = UDim2.fromOffset(380, 278)
	tCdGroup.Size = UDim2.fromOffset(620, 62)
	tCdGroup.BackgroundTransparency = 1
	tCdGroup.ZIndex = 991
	tCdGroup.Parent = tCard

	local tBarBg = Instance.new("Frame")
	tBarBg.Name = "CountdownBarBg"
	tBarBg.AnchorPoint = Vector2.new(0, 0.5)
	tBarBg.Position = UDim2.fromOffset(0, 31)
	tBarBg.Size = UDim2.fromOffset(512, 26)
	tBarBg.BackgroundColor3 = Color3.fromRGB(18, 12, 28)
	tBarBg.BorderSizePixel = 0
	tBarBg.ClipsDescendants = true
	tBarBg.ZIndex = 991
	tBarBg.Parent = tCdGroup
	local tBarBgCorner = Instance.new("UICorner")
	tBarBgCorner.CornerRadius = UDim.new(1, 0)
	tBarBgCorner.Parent = tBarBg
	AddContainerStroke(tBarBg, 0.025, Color3.fromRGB(165, 130, 195)).Transparency = 0.35

	local tBarFill = Instance.new("Frame")
	tBarFill.Name = "CountdownBarFill"
	tBarFill.Size = UDim2.fromScale(1, 1)
	tBarFill.BackgroundColor3 = Color3.fromRGB(255, 198, 72)
	tBarFill.BorderSizePixel = 0
	tBarFill.ZIndex = 992
	tBarFill.Parent = tBarBg
	local tBarFillCorner = Instance.new("UICorner")
	tBarFillCorner.CornerRadius = UDim.new(1, 0)
	tBarFillCorner.Parent = tBarFill
	local tBarFillGrad = Instance.new("UIGradient")
	tBarFillGrad.Color = ColorSequence.new(Color3.fromRGB(255, 240, 190), Color3.fromRGB(255, 200, 120))
	tBarFillGrad.Rotation = 90
	tBarFillGrad.Parent = tBarFill

	local tCdText = MakeSingleLineLabel("CountdownText", 36, UDim2.fromOffset(108, 52), UDim2.fromOffset(620, 31), Color3.fromRGB(255, 214, 92))
	tCdText.AnchorPoint = Vector2.new(1, 0.5)
	tCdText.TextXAlignment = Enum.TextXAlignment.Center
	tCdText.AutoLocalize = false
	tCdText.Text = "6s"
	tCdText.ZIndex = 992
	tCdText.Parent = tCdGroup
	local tCdScale = Instance.new("UIScale")
	tCdScale.Name = "CountdownScale"
	tCdScale.Scale = 1
	tCdScale.Parent = tCdText

	local tConfirmBtn = Instance.new("ImageButton")
	tConfirmBtn.Name = "ConfirmButton"
	tConfirmBtn.AnchorPoint = Vector2.new(0, 1)
	tConfirmBtn.Position = UDim2.fromOffset(72, 422)
	tConfirmBtn.Size = UDim2.fromOffset(356, 82)
	tConfirmBtn.BackgroundTransparency = 1
	tConfirmBtn.Image = ""
	tConfirmBtn.AutoButtonColor = false
	tConfirmBtn.ZIndex = 991
	tConfirmBtn:SetAttribute("HasInteractionEffect", true)
	tConfirmBtn.Parent = tCard

	local tConfirmVisual = Instance.new("Frame")
	tConfirmVisual.Name = "VisualFrame"
	tConfirmVisual.AnchorPoint = Vector2.new(0.5, 0.5)
	tConfirmVisual.Position = UDim2.fromScale(0.5, 0.5)
	tConfirmVisual.Size = UDim2.fromScale(1, 1)
	tConfirmVisual.BackgroundColor3 = Color3.fromRGB(255, 186, 60)
	tConfirmVisual.BorderSizePixel = 0
	tConfirmVisual.ZIndex = 991
	tConfirmVisual.Parent = tConfirmBtn
	local tcScale = Instance.new("UIScale")
	tcScale.Scale = 1
	tcScale.Parent = tConfirmVisual
	local tcCorner = Instance.new("UICorner")
	tcCorner.CornerRadius = UDim.new(0, 16)
	tcCorner.Parent = tConfirmVisual
	AddContainerStroke(tConfirmVisual, 0.025, Color3.fromRGB(255, 236, 160)).Transparency = 0.05
	local tcGrad = Instance.new("UIGradient")
	tcGrad.Color = ColorSequence.new(Color3.fromRGB(255, 214, 92), Color3.fromRGB(235, 126, 36))
	tcGrad.Rotation = 90
	tcGrad.Parent = tConfirmVisual

	local tConfirmIcon = Instance.new("ImageLabel")
	tConfirmIcon.Name = "ConfirmIcon"
	tConfirmIcon.AnchorPoint = Vector2.new(0, 0.5)
	tConfirmIcon.Position = UDim2.fromOffset(24, 41)
	tConfirmIcon.Size = UDim2.fromOffset(48, 48)
	tConfirmIcon.BackgroundTransparency = 1
	tConfirmIcon.Image = UI_ASSETS.icon_revive_talisman
	tConfirmIcon.ScaleType = Enum.ScaleType.Fit
	tConfirmIcon.ZIndex = 992
	tConfirmIcon.Parent = tConfirmVisual

	local tConfirmLabel = MakeSingleLineLabel("ConfirmLabel", 32, UDim2.fromOffset(252, 52), UDim2.fromOffset(80, 41), Color3.fromRGB(255, 250, 235))
	tConfirmLabel.AnchorPoint = Vector2.new(0, 0.5)
	tConfirmLabel.AutoLocalize = false
	tConfirmLabel.Text = "REVIVE NOW"
	tConfirmLabel.ZIndex = 992
	tConfirmLabel.Parent = tConfirmVisual

	local tDeclineBtn = Instance.new("ImageButton")
	tDeclineBtn.Name = "DeclineButton"
	tDeclineBtn.AnchorPoint = Vector2.new(1, 1)
	tDeclineBtn.Position = UDim2.fromOffset(688, 422)
	tDeclineBtn.Size = UDim2.fromOffset(226, 82)
	tDeclineBtn.BackgroundTransparency = 1
	tDeclineBtn.Image = ""
	tDeclineBtn.AutoButtonColor = false
	tDeclineBtn.ZIndex = 991
	tDeclineBtn:SetAttribute("HasInteractionEffect", true)
	tDeclineBtn.Parent = tCard

	local tDeclineVisual = Instance.new("Frame")
	tDeclineVisual.Name = "VisualFrame"
	tDeclineVisual.AnchorPoint = Vector2.new(0.5, 0.5)
	tDeclineVisual.Position = UDim2.fromScale(0.5, 0.5)
	tDeclineVisual.Size = UDim2.fromScale(1, 1)
	tDeclineVisual.BackgroundColor3 = Color3.fromRGB(58, 44, 78)
	tDeclineVisual.BorderSizePixel = 0
	tDeclineVisual.ZIndex = 991
	tDeclineVisual.Parent = tDeclineBtn
	local tdScale = Instance.new("UIScale")
	tdScale.Scale = 1
	tdScale.Parent = tDeclineVisual
	local tdCorner = Instance.new("UICorner")
	tdCorner.CornerRadius = UDim.new(0, 16)
	tdCorner.Parent = tDeclineVisual
	AddContainerStroke(tDeclineVisual, 0.025, Color3.fromRGB(132, 110, 162)).Transparency = 0.35

	local tDeclineLabel = MakeSingleLineLabel("DeclineLabel", 28, UDim2.new(1, -24, 0, 48), UDim2.fromScale(0.5, 0.5), Color3.fromRGB(218, 208, 232))
	tDeclineLabel.AnchorPoint = Vector2.new(0.5, 0.5)
	tDeclineLabel.AutoLocalize = false
	tDeclineLabel.Text = "GIVE UP"
	tDeclineLabel.ZIndex = 992
	tDeclineLabel.Parent = tDeclineVisual

	return canvas
end)

-- 4.3 GameScreenGui.CenterFrame 增量节点（右上紧凑昼夜胶囊 + 顶部居中告警横幅）
ReplaceChild(centerFrame, "DayNightTopFrame", function(): Instance
	local f = Instance.new("ImageLabel")
	f.AnchorPoint = Vector2.new(1, 0)
	f.Position = UDim2.fromOffset(1612, 28)
	f.Size = UDim2.fromOffset(330, 65)
	f.BackgroundTransparency = 1
	f.Image = UI_ASSETS.frame_money
	f.ScaleType = Enum.ScaleType.Slice
	f.SliceCenter = Rect.new(32, 16, 178, 49)
	f.ZIndex = 20
	f:SetAttribute("DayIcon", UI_ASSETS.icon_day_sun)
	f:SetAttribute("NightIcon", UI_ASSETS.icon_night_moon)
	f:SetAttribute("BlockedIcon", UI_ASSETS.icon_anomaly_warn)

	local icon = Instance.new("ImageLabel")
	icon.Name = "PhaseIcon"
	icon.AnchorPoint = Vector2.new(0, 0.5)
	icon.Position = UDim2.fromOffset(-22, 32)
	icon.Size = UDim2.fromOffset(74, 74)
	icon.BackgroundTransparency = 1
	icon.Image = UI_ASSETS.icon_day_sun
	icon.ScaleType = Enum.ScaleType.Fit
	icon.ZIndex = 22
	icon.Parent = f

	local phaseLabel = MakeSingleLineLabel("DayPhaseText", 28, UDim2.fromOffset(256, 48), UDim2.fromOffset(58, 8), Color3.fromRGB(255, 250, 240))
	phaseLabel.TextXAlignment = Enum.TextXAlignment.Center
	phaseLabel.AutoLocalize = false
	phaseLabel.ZIndex = 22
	phaseLabel.Text = "DAY 1  •  02:00"
	phaseLabel.Parent = f

	local blockedBox = Instance.new("ImageLabel")
	blockedBox.Name = "BlockedBannerFrame"
	blockedBox.AnchorPoint = Vector2.new(1, 0)
	blockedBox.Position = UDim2.fromOffset(330, 74)
	blockedBox.Size = UDim2.fromOffset(330, 42)
	blockedBox.BackgroundTransparency = 1
	blockedBox.Image = UI_ASSETS.frame_evilshop_3
	blockedBox.ImageColor3 = Color3.fromRGB(255, 110, 128)
	blockedBox.ScaleType = Enum.ScaleType.Slice
	blockedBox.SliceCenter = Rect.new(24, 24, 64, 64)
	blockedBox.ZIndex = 21
	blockedBox.Visible = false
	blockedBox.Parent = f

	local blockedLabel = MakeSingleLineLabel("BlockedBannerText", 22, UDim2.fromOffset(306, 36), UDim2.fromOffset(12, 3), Color3.fromRGB(255, 210, 218))
	blockedLabel.TextXAlignment = Enum.TextXAlignment.Center
	blockedLabel.AutoLocalize = false
	blockedLabel.ZIndex = 22
	blockedLabel.Visible = true
	blockedLabel.Text = "BLOCKED: WALL RITUAL"
	blockedLabel.Parent = blockedBox

	local function MakeCircleBadge(parentBox: Frame, iconName: string, defaultImg: string, strokeColor: Color3)
		local badge = Instance.new("Frame")
		badge.Name = "IconBadge"
		badge.AnchorPoint = Vector2.new(0, 0.5)
		badge.Position = UDim2.fromOffset(-8, 21)
		badge.Size = UDim2.fromOffset(48, 48)
		badge.BackgroundColor3 = Color3.fromRGB(8, 5, 13)
		badge.BackgroundTransparency = 0
		badge.BorderSizePixel = 0
		badge.ZIndex = 25
		badge.Parent = parentBox

		local badgeCorner = Instance.new("UICorner")
		badgeCorner.CornerRadius = UDim.new(1, 0)
		badgeCorner.Parent = badge

		local badgeStroke = Instance.new("UIStroke")
		badgeStroke.Name = "BadgeStroke"
		badgeStroke.StrokeSizingMode = Enum.StrokeSizingMode.ScaledSize
		badgeStroke.Thickness = 0.055
		badgeStroke.Color = strokeColor
		badgeStroke.Transparency = 0.08
		badgeStroke.LineJoinMode = Enum.LineJoinMode.Round
		badgeStroke.Parent = badge

		local img = Instance.new("ImageLabel")
		img.Name = iconName
		img.AnchorPoint = Vector2.new(0.5, 0.5)
		img.Position = UDim2.fromScale(0.5, 0.5)
		img.Size = UDim2.fromOffset(40, 40)
		img.BackgroundTransparency = 1
		img.Image = defaultImg
		img.ScaleType = Enum.ScaleType.Fit
		img.AutoLocalize = false
		img.ZIndex = 26
		img.Parent = badge
	end

	local dangerBox = Instance.new("Frame")
	dangerBox.Name = "FogDangerFrame"
	dangerBox.AnchorPoint = Vector2.new(1, 0)
	dangerBox.Position = UDim2.fromOffset(330, 74)
	dangerBox.Size = UDim2.fromOffset(330, 42)
	dangerBox.BackgroundColor3 = Color3.fromRGB(20, 14, 30)
	dangerBox.BackgroundTransparency = 0.25
	dangerBox.BorderSizePixel = 0
	dangerBox.ZIndex = 21
	dangerBox.Visible = false
	dangerBox.Parent = f

	local dangerCorner = Instance.new("UICorner")
	dangerCorner.CornerRadius = UDim.new(0, 10)
	dangerCorner.Parent = dangerBox
	AddContainerStroke(dangerBox, 0.04, Color3.fromRGB(165, 200, 255))

	MakeCircleBadge(dangerBox, "FogMonsterIcon", UI_ASSETS.icon_event_monster_a, Color3.fromRGB(255, 115, 72))

	local dangerBg = Instance.new("Frame")
	dangerBg.Name = "DangerBarBg"
	dangerBg.Position = UDim2.fromOffset(46, 7)
	dangerBg.Size = UDim2.fromOffset(276, 28)
	dangerBg.BackgroundColor3 = Color3.fromRGB(14, 10, 22)
	dangerBg.BackgroundTransparency = 0.2
	dangerBg.BorderSizePixel = 0
	dangerBg.ClipsDescendants = true
	dangerBg.ZIndex = 22
	dangerBg.Parent = dangerBox

	local dangerBgCorner = Instance.new("UICorner")
	dangerBgCorner.CornerRadius = UDim.new(0, 7)
	dangerBgCorner.Parent = dangerBg

	local dangerFill = Instance.new("Frame")
	dangerFill.Name = "DangerBarFill"
	dangerFill.Size = UDim2.fromScale(0, 1)
	dangerFill.BackgroundColor3 = Color3.fromRGB(80, 165, 255)
	dangerFill.BorderSizePixel = 0
	dangerFill.ZIndex = 23
	dangerFill.Parent = dangerBg

	local dangerFillCorner = Instance.new("UICorner")
	dangerFillCorner.CornerRadius = UDim.new(0, 7)
	dangerFillCorner.Parent = dangerFill

	local dangerLabel = MakeSingleLineLabel("DangerStatusText", 18, UDim2.fromOffset(268, 26), UDim2.fromOffset(4, 1), Color3.fromRGB(245, 248, 255))
	dangerLabel.TextXAlignment = Enum.TextXAlignment.Center
	dangerLabel.AutoLocalize = false
	dangerLabel.ZIndex = 24
	dangerLabel.Text = "FOG DANGER  0%"
	dangerLabel.Parent = dangerBg

	return f
end)

ReplaceChild(centerFrame, "CityPopulationFrame", function(): Instance
	local f = Instance.new("Frame")
	f.AnchorPoint = Vector2.new(0.5, 0)
	f.Position = UDim2.fromOffset(960, 18)
	f.Size = UDim2.fromOffset(620, 148)
	f.BackgroundTransparency = 1
	f.BorderSizePixel = 0
	f.ZIndex = 20
	f.Visible = false
	f:SetAttribute("NormalValueColor", Color3.fromRGB(255, 214, 92))
	f:SetAttribute("MaxValueColor", Color3.fromRGB(246, 248, 252))
	f:SetAttribute("DecreaseFlashColor", Color3.fromRGB(255, 118, 128))
	f:SetAttribute("FilledIcon", UI_ASSETS.icon_diamond_filled)
	f:SetAttribute("EmptyIcon", UI_ASSETS.icon_diamond_empty)

	local popScale = Instance.new("UIScale")
	popScale.Name = "PopScale"
	popScale.Scale = 1
	popScale.Parent = f

	local backdrop = Instance.new("ImageLabel")
	backdrop.Name = "BackdropImage"
	backdrop.AnchorPoint = Vector2.new(0.5, 0.5)
	backdrop.Position = UDim2.fromOffset(310, 74)
	backdrop.Size = UDim2.fromOffset(660, 176)
	backdrop.BackgroundTransparency = 1
	backdrop.Image = UI_ASSETS.backdrop_city_pop_glow
	backdrop.ImageTransparency = 0.12
	backdrop.ScaleType = Enum.ScaleType.Stretch
	backdrop.AutoLocalize = false
	backdrop.ZIndex = 20
	backdrop.Parent = f

	local function MakePopDecorLine(name: string, anchorX: number, posX: number, posY: number, width: number, fadeLeft: boolean)
		local line = Instance.new("Frame")
		line.Name = name
		line.AnchorPoint = Vector2.new(anchorX, 0.5)
		line.Position = UDim2.fromOffset(posX, posY)
		line.Size = UDim2.fromOffset(width, 2)
		line.BackgroundColor3 = Color3.fromRGB(232, 194, 104)
		line.BackgroundTransparency = 0.15
		line.BorderSizePixel = 0
		line.ZIndex = 22
		line.Parent = f

		local grad = Instance.new("UIGradient")
		if fadeLeft then
			grad.Transparency = NumberSequence.new({
				NumberSequenceKeypoint.new(0, 1),
				NumberSequenceKeypoint.new(0.65, 0.1),
				NumberSequenceKeypoint.new(1, 0),
			})
		else
			grad.Transparency = NumberSequence.new({
				NumberSequenceKeypoint.new(0, 0),
				NumberSequenceKeypoint.new(0.35, 0.1),
				NumberSequenceKeypoint.new(1, 1),
			})
		end
		grad.Parent = line
	end

	local function MakePopDecorDot(name: string, posX: number, posY: number, sizePx: number)
		local dot = Instance.new("Frame")
		dot.Name = name
		dot.AnchorPoint = Vector2.new(0.5, 0.5)
		dot.Position = UDim2.fromOffset(posX, posY)
		dot.Size = UDim2.fromOffset(sizePx, sizePx)
		dot.Rotation = 45
		dot.BackgroundTransparency = 1
		dot.BorderSizePixel = 0
		dot.ZIndex = 22
		dot.Parent = f

		local stroke = Instance.new("UIStroke")
		stroke.StrokeSizingMode = Enum.StrokeSizingMode.ScaledSize
		stroke.Thickness = 0.18
		stroke.Color = Color3.fromRGB(246, 217, 139)
		stroke.Transparency = 0.1
		stroke.Parent = dot
	end

	local peopleIcon = Instance.new("ImageLabel")
	peopleIcon.Name = "PeopleIcon"
	peopleIcon.AnchorPoint = Vector2.new(0.5, 0.5)
	peopleIcon.Position = UDim2.fromOffset(310, 26)
	peopleIcon.Size = UDim2.fromOffset(68, 44)
	peopleIcon.BackgroundTransparency = 1
	peopleIcon.Image = UI_ASSETS.icon_city_population
	peopleIcon.ScaleType = Enum.ScaleType.Fit
	peopleIcon.AutoLocalize = false
	peopleIcon.ZIndex = 22
	peopleIcon.Parent = f

	MakePopDecorLine("TopLeftLine", 1, 242, 26, 148, true)
	MakePopDecorDot("TopLeftDot", 252, 26, 8)
	MakePopDecorDot("TopRightDot", 368, 26, 8)
	MakePopDecorLine("TopRightLine", 0, 378, 26, 148, false)

	local popLabel = MakeSingleLineLabel("PopulationText", 52, UDim2.fromOffset(520, 62), UDim2.fromOffset(310, 74), Color3.fromRGB(246, 248, 252))
	popLabel.AnchorPoint = Vector2.new(0.5, 0.5)
	popLabel.TextXAlignment = Enum.TextXAlignment.Center
	popLabel.RichText = true
	popLabel.AutoLocalize = false
	popLabel.ZIndex = 22
	popLabel.Text = '<font color="#FFD65C">10,000</font> / 10,000'
	local stroke = popLabel:FindFirstChildOfClass("UIStroke")
	if stroke then
		stroke.Thickness = 0.055
		stroke.Transparency = 0.08
		stroke.Color = Color3.fromRGB(16, 12, 24)
	end
	popLabel.Parent = f

	MakePopDecorLine("BottomLeftLine", 1, 206, 122, 140, true)
	MakePopDecorLine("BottomRightLine", 0, 414, 122, 140, false)

	local diamondsRow = Instance.new("Frame")
	diamondsRow.Name = "DiamondsRow"
	diamondsRow.AnchorPoint = Vector2.new(0.5, 0.5)
	diamondsRow.Position = UDim2.fromOffset(310, 122)
	diamondsRow.Size = UDim2.fromOffset(176, 30)
	diamondsRow.BackgroundTransparency = 1
	diamondsRow.BorderSizePixel = 0
	diamondsRow.ZIndex = 22
	diamondsRow.Parent = f

	for i = 1, 5 do
		local d = Instance.new("ImageLabel")
		d.Name = "Diamond" .. tostring(i)
		d.AnchorPoint = Vector2.new(0.5, 0.5)
		d.Position = UDim2.fromOffset(88 + (i - 3) * 32, 15)
		d.Size = UDim2.fromOffset(24, 24)
		d.BackgroundTransparency = 1
		d.Image = UI_ASSETS.icon_diamond_filled
		d.ScaleType = Enum.ScaleType.Fit
		d.AutoLocalize = false
		d.ZIndex = 22
		d.Parent = diamondsRow

		local pScale = Instance.new("UIScale")
		pScale.Name = "PulseScale"
		pScale.Scale = 1
		pScale.Parent = d
	end

	return f
end)

ReplaceChild(centerFrame, "HorrorAlertBanner", function(): Instance
	local f = Instance.new("ImageLabel")
	f.AnchorPoint = Vector2.new(0.5, 0)
	f.Position = UDim2.fromOffset(960, 28)
	f.Size = UDim2.fromOffset(560, 64)
	f.BackgroundTransparency = 1
	f.Image = UI_ASSETS.frame_evilshop_3
	f.ImageColor3 = Color3.fromRGB(235, 195, 245)
	f.ScaleType = Enum.ScaleType.Slice
	f.SliceCenter = Rect.new(24, 24, 64, 64)
	f.ZIndex = 25
	f.Visible = false
	f:SetAttribute("DefaultY", 28)
	f:SetAttribute("PaintAvoidY", 118)

	local icon = Instance.new("ImageLabel")
	icon.Name = "AlertIcon"
	icon.AnchorPoint = Vector2.new(0, 0.5)
	icon.Position = UDim2.fromOffset(14, 32)
	icon.Size = UDim2.fromOffset(42, 42)
	icon.BackgroundTransparency = 1
	icon.Image = UI_ASSETS.icon_anomaly_warn
	icon.ScaleType = Enum.ScaleType.Fit
	icon.ZIndex = 26
	icon.Parent = f

	local txt = MakeSingleLineLabel("AlertText", 30, UDim2.fromOffset(476, 48), UDim2.fromOffset(66, 8), Color3.fromRGB(255, 236, 242))
	txt.TextXAlignment = Enum.TextXAlignment.Center
	txt.AutoLocalize = false
	txt.ZIndex = 26
	txt.Parent = f
	return f
end)

ReplaceChild(centerFrame, "WallRitualPercentText", function(): Instance
	local pct = Instance.new("TextLabel")
	pct.AnchorPoint = Vector2.new(0.5, 0)
	pct.Position = UDim2.fromOffset(960, 24)
	pct.Size = UDim2.fromOffset(260, 76)
	pct.BackgroundTransparency = 1
	pct.Font = Enum.Font.BuilderSansExtraBold
	pct.TextScaled = false
	pct.TextSize = 64
	pct.TextColor3 = Color3.fromRGB(220, 42, 46)
	pct.TextTransparency = 0.06
	pct.Text = "5%"
	pct.TextXAlignment = Enum.TextXAlignment.Center
	pct.TextYAlignment = Enum.TextYAlignment.Center
	pct.AutoLocalize = false
	pct.ZIndex = 25
	pct.Visible = false
	AddTextStroke(pct, 0.06)
	return pct
end)

ReplaceChild(centerFrame, "HorrorPersistentAlerts", function(): Instance
	local container = Instance.new("Frame")
	container.AnchorPoint = Vector2.new(0.5, 0)
	container.Position = UDim2.fromOffset(960, 124)
	container.Size = UDim2.fromOffset(720, 146)
	container.BackgroundTransparency = 1
	container.BorderSizePixel = 0
	container.ZIndex = 24
	container.Active = false
	container.Visible = false
	container:SetAttribute("WallRitualIcon", UI_ASSETS.icon_event_wall_ritual)
	container:SetAttribute("MonsterBIcon", UI_ASSETS.icon_event_monster_b)
	container:SetAttribute("MutatingCorpseIcon", UI_ASSETS.icon_event_mutating_corpse)
	container:SetAttribute("MonsterEggIcon", UI_ASSETS.icon_event_monster_egg)
	container:SetAttribute("MonsterCIcon", UI_ASSETS.icon_event_monster_c)
	container:SetAttribute("MonsterAIcon", UI_ASSETS.icon_event_monster_a)

	local layout = Instance.new("UIListLayout")
	layout.FillDirection = Enum.FillDirection.Vertical
	layout.HorizontalAlignment = Enum.HorizontalAlignment.Center
	layout.VerticalAlignment = Enum.VerticalAlignment.Top
	layout.SortOrder = Enum.SortOrder.LayoutOrder
	layout.Padding = UDim.new(0, 10)
	layout.Parent = container

	local function MakeEventRow(rowName: string, layoutOrder: number, defaultIcon: string, strokeColor: Color3, previewText: string, previewValue: string): Frame
		local row = Instance.new("Frame")
		row.Name = rowName
		row.LayoutOrder = layoutOrder
		row.Size = UDim2.fromOffset(680, 68)
		row.BackgroundTransparency = 1
		row.BorderSizePixel = 0
		row.ClipsDescendants = false
		row.ZIndex = 24
		row.Active = false
		row.Visible = false

		local card = Instance.new("Frame")
		card.Name = "CardFrame"
		card.AnchorPoint = Vector2.new(0.5, 0.5)
		card.Position = UDim2.fromScale(0.5, 0.5)
		card.Size = UDim2.fromOffset(680, 68)
		card.BackgroundColor3 = Color3.fromRGB(26, 8, 16)
		card.BackgroundTransparency = 0.08
		card.BorderSizePixel = 0
		card.ZIndex = 24
		card.Active = false
		card.Parent = row

		local cardScale = Instance.new("UIScale")
		cardScale.Name = "CardScale"
		cardScale.Scale = 1
		cardScale.Parent = card

		local corner = Instance.new("UICorner")
		corner.CornerRadius = UDim.new(0, 14)
		corner.Parent = card

		local stroke = AddContainerStroke(card, 0.055, strokeColor)
		stroke.Name = "RowStroke"
		stroke.Transparency = 0.06

		local track = Instance.new("Frame")
		track.Name = "BarTrack"
		track.Size = UDim2.fromScale(1, 1)
		track.BackgroundTransparency = 1
		track.BorderSizePixel = 0
		track.ClipsDescendants = true
		track.ZIndex = 24
		track.Parent = card

		local trackCorner = Instance.new("UICorner")
		trackCorner.CornerRadius = UDim.new(0, 14)
		trackCorner.Parent = track

		local fill = Instance.new("Frame")
		fill.Name = "EventBarFill"
		fill.Size = UDim2.fromScale(0, 1)
		fill.BackgroundColor3 = strokeColor
		fill.BackgroundTransparency = 0.32
		fill.BorderSizePixel = 0
		fill.ZIndex = 25
		fill.Parent = track

		local fillCorner = Instance.new("UICorner")
		fillCorner.CornerRadius = UDim.new(0, 14)
		fillCorner.Parent = fill

		local flash = Instance.new("Frame")
		flash.Name = "DangerFlashOverlay"
		flash.Size = UDim2.fromScale(1, 1)
		flash.BackgroundColor3 = Color3.fromRGB(255, 36, 68)
		flash.BackgroundTransparency = 0.9
		flash.BorderSizePixel = 0
		flash.ZIndex = 26
		flash.Parent = track

		local flashCorner = Instance.new("UICorner")
		flashCorner.CornerRadius = UDim.new(0, 14)
		flashCorner.Parent = flash

		local sweep = Instance.new("Frame")
		sweep.Name = "SweepOverlay"
		sweep.AnchorPoint = Vector2.new(0.5, 0.5)
		sweep.Position = UDim2.fromScale(-0.25, 0.5)
		sweep.Size = UDim2.new(0, 140, 1.4, 0)
		sweep.Rotation = 16
		sweep.BackgroundColor3 = Color3.fromRGB(255, 220, 232)
		sweep.BackgroundTransparency = 0
		sweep.BorderSizePixel = 0
		sweep.ZIndex = 26
		sweep.Visible = false
		sweep.Parent = track

		local sweepGrad = Instance.new("UIGradient")
		sweepGrad.Transparency = NumberSequence.new({
			NumberSequenceKeypoint.new(0, 1),
			NumberSequenceKeypoint.new(0.5, 0.52),
			NumberSequenceKeypoint.new(1, 1),
		})
		sweepGrad.Parent = sweep

		local icon = Instance.new("ImageLabel")
		icon.Name = "EventIcon"
		icon.AnchorPoint = Vector2.new(0.5, 0.5)
		icon.Position = UDim2.fromOffset(38, 34)
		icon.Size = UDim2.fromOffset(46, 46)
		icon.BackgroundTransparency = 1
		icon.Image = defaultIcon
		icon.ScaleType = Enum.ScaleType.Fit
		icon.AutoLocalize = false
		icon.ZIndex = 27
		icon.Parent = card

		local label = MakeSingleLineLabel("AlertText", 36, UDim2.fromOffset(486, 54), UDim2.fromOffset(72, 7), Color3.fromRGB(255, 244, 246))
		label.TextXAlignment = Enum.TextXAlignment.Center
		label.AutoLocalize = false
		label.ZIndex = 27
		label.Text = previewText
		local labelStroke = label:FindFirstChildOfClass("UIStroke")
		if labelStroke then
			labelStroke.Thickness = 0.075
		end
		label.Parent = card

		local valueLabel = MakeSingleLineLabel("ValueText", 32, UDim2.fromOffset(104, 54), UDim2.fromOffset(562, 7), Color3.fromRGB(255, 232, 168))
		valueLabel.TextXAlignment = Enum.TextXAlignment.Right
		valueLabel.AutoLocalize = false
		valueLabel.ZIndex = 27
		valueLabel.Text = previewValue
		local valueStroke = valueLabel:FindFirstChildOfClass("UIStroke")
		if valueStroke then
			valueStroke.Thickness = 0.075
		end
		valueLabel.Parent = card

		return row
	end

	MakeEventRow("EventRow1", 1, UI_ASSETS.icon_event_wall_ritual, Color3.fromRGB(255, 85, 120), "Clear the Sigil Now!", "0%").Parent = container
	MakeEventRow("EventRow2", 2, UI_ASSETS.icon_event_monster_egg, Color3.fromRGB(255, 95, 195), "Destroy the Monster Egg!", "0s").Parent = container

	return container
end)

ReplaceChild(centerFrame, "SurvivalDawnBanner", function(): Instance
	local banner = Instance.new("Frame")
	banner.AnchorPoint = Vector2.new(0.5, 0)
	banner.Position = UDim2.fromOffset(960, 108)
	banner.Size = UDim2.fromOffset(864, 210)
	banner.BackgroundTransparency = 1
	banner.BorderSizePixel = 0
	banner.ZIndex = 24
	banner.Active = false
	banner.Visible = false
	banner:SetAttribute("FilledIcon", UI_ASSETS.icon_diamond_filled)
	banner:SetAttribute("ActiveIcon", UI_ASSETS.icon_diamond_active)
	banner:SetAttribute("EmptyIcon", UI_ASSETS.icon_diamond_empty)

	local backdrop = Instance.new("Frame")
	backdrop.Name = "BackdropFrame"
	backdrop.Position = UDim2.fromOffset(0, 38)
	backdrop.Size = UDim2.fromOffset(864, 168)
	backdrop.BackgroundColor3 = Color3.fromRGB(16, 13, 22)
	backdrop.BackgroundTransparency = 0.22
	backdrop.BorderSizePixel = 0
	backdrop.ZIndex = 24
	backdrop.Parent = banner

	local backdropGrad = Instance.new("UIGradient")
	backdropGrad.Transparency = NumberSequence.new({
		NumberSequenceKeypoint.new(0, 1),
		NumberSequenceKeypoint.new(0.16, 0),
		NumberSequenceKeypoint.new(0.84, 0),
		NumberSequenceKeypoint.new(1, 1),
	})
	backdropGrad.Parent = backdrop

	local sunrise = Instance.new("ImageLabel")
	sunrise.Name = "SunriseIcon"
	sunrise.AnchorPoint = Vector2.new(0.5, 0.5)
	sunrise.Position = UDim2.fromOffset(432, 24)
	sunrise.Size = UDim2.fromOffset(128, 64)
	sunrise.BackgroundTransparency = 1
	sunrise.Image = UI_ASSETS.icon_dawn_sunrise
	sunrise.ScaleType = Enum.ScaleType.Fit
	sunrise.AutoLocalize = false
	sunrise.ZIndex = 27
	sunrise.Parent = banner

	local function MakeDecorLine(name: string, anchorX: number, posX: number, posY: number, width: number, fadeLeft: boolean)
		local line = Instance.new("Frame")
		line.Name = name
		line.AnchorPoint = Vector2.new(anchorX, 0.5)
		line.Position = UDim2.fromOffset(posX, posY)
		line.Size = UDim2.fromOffset(width, 2)
		line.BackgroundColor3 = Color3.fromRGB(232, 194, 104)
		line.BackgroundTransparency = 0.15
		line.BorderSizePixel = 0
		line.ZIndex = 26
		line.Parent = banner

		local grad = Instance.new("UIGradient")
		if fadeLeft then
			grad.Transparency = NumberSequence.new({
				NumberSequenceKeypoint.new(0, 1),
				NumberSequenceKeypoint.new(0.65, 0.1),
				NumberSequenceKeypoint.new(1, 0),
			})
		else
			grad.Transparency = NumberSequence.new({
				NumberSequenceKeypoint.new(0, 0),
				NumberSequenceKeypoint.new(0.35, 0.1),
				NumberSequenceKeypoint.new(1, 1),
			})
		end
		grad.Parent = line
	end

	local function MakeDecorDot(name: string, posX: number, posY: number, sizePx: number)
		local dot = Instance.new("Frame")
		dot.Name = name
		dot.AnchorPoint = Vector2.new(0.5, 0.5)
		dot.Position = UDim2.fromOffset(posX, posY)
		dot.Size = UDim2.fromOffset(sizePx, sizePx)
		dot.Rotation = 45
		dot.BackgroundTransparency = 1
		dot.BorderSizePixel = 0
		dot.ZIndex = 26
		dot.Parent = banner

		local stroke = Instance.new("UIStroke")
		stroke.StrokeSizingMode = Enum.StrokeSizingMode.ScaledSize
		stroke.Thickness = 0.18
		stroke.Color = Color3.fromRGB(246, 217, 139)
		stroke.Transparency = 0.1
		stroke.Parent = dot
	end

	MakeDecorLine("TopLeftLine", 1, 282, 60, 210, true)
	MakeDecorDot("TopLeftDot", 292, 60, 9)
	MakeDecorDot("TopRightDot", 572, 60, 9)
	MakeDecorLine("TopRightLine", 0, 582, 60, 210, false)

	MakeDecorLine("BottomLeftLine", 1, 234, 178, 170, true)
	MakeDecorDot("BottomLeftDot", 244, 178, 8)
	MakeDecorDot("BottomRightDot", 620, 178, 8)
	MakeDecorLine("BottomRightLine", 0, 630, 178, 170, false)

	local goalLabel = MakeSingleLineLabel("GoalText", 26, UDim2.fromOffset(260, 36), UDim2.fromOffset(432, 60), Color3.fromRGB(246, 217, 139))
	goalLabel.AnchorPoint = Vector2.new(0.5, 0.5)
	goalLabel.TextXAlignment = Enum.TextXAlignment.Center
	goalLabel.AutoLocalize = false
	goalLabel.ZIndex = 26
	goalLabel.Text = "SURVIVE 7 DAYS"
	local goalStroke = goalLabel:FindFirstChildOfClass("UIStroke")
	if goalStroke then
		goalStroke.Thickness = 0.05
	end
	goalLabel.Parent = banner

	local dayLabel = MakeSingleLineLabel("DayMainText", 56, UDim2.fromOffset(740, 86), UDim2.fromOffset(432, 118), Color3.fromRGB(255, 247, 230))
	dayLabel.AnchorPoint = Vector2.new(0.5, 0.5)
	dayLabel.RichText = true
	dayLabel.TextXAlignment = Enum.TextXAlignment.Center
	dayLabel.AutoLocalize = false
	dayLabel.ZIndex = 26
	dayLabel.Text = "DAY 3 / 7"
	local dayStroke = dayLabel:FindFirstChildOfClass("UIStroke")
	if dayStroke then
		dayStroke.Thickness = 0.05
	end
	dayLabel.Parent = banner

	local diamondsRow = Instance.new("Frame")
	diamondsRow.Name = "DiamondsRow"
	diamondsRow.AnchorPoint = Vector2.new(0.5, 0.5)
	diamondsRow.Position = UDim2.fromOffset(432, 178)
	diamondsRow.Size = UDim2.fromOffset(364, 42)
	diamondsRow.BackgroundTransparency = 1
	diamondsRow.BorderSizePixel = 0
	diamondsRow.ZIndex = 26
	diamondsRow.Parent = banner

	for i = 1, 7 do
		local d = Instance.new("ImageLabel")
		d.Name = "Diamond" .. tostring(i)
		d.AnchorPoint = Vector2.new(0.5, 0.5)
		d.Position = UDim2.fromOffset(182 + (i - 4) * 48, 21)
		d.Size = UDim2.fromOffset(34, 34)
		d.BackgroundTransparency = 1
		d.Image = if i < 3 then UI_ASSETS.icon_diamond_filled elseif i == 3 then UI_ASSETS.icon_diamond_active else UI_ASSETS.icon_diamond_empty
		d.ScaleType = Enum.ScaleType.Fit
		d.AutoLocalize = false
		d.ZIndex = 27
		d.Parent = diamondsRow

		local pScale = Instance.new("UIScale")
		pScale.Name = "PulseScale"
		pScale.Scale = 1
		pScale.Parent = d
	end

	return banner
end)

-- 4.4 独立模板：WallRitualSurfaceGui
ReplaceChild(uiRoot, "WallRitualSurfaceGui", function(): Instance
	local sg = Instance.new("SurfaceGui")
	sg.Face = Enum.NormalId.Front
	sg.SizingMode = Enum.SurfaceGuiSizingMode.PixelsPerStud
	sg.PixelsPerStud = 64
	sg.LightInfluence = 0
	sg.Brightness = 1.65
	sg.AlwaysOnTop = false
	sg.ResetOnSpawn = false
	sg.ZIndexBehavior = Enum.ZIndexBehavior.Sibling

	local root = Instance.new("Frame")
	root.Name = "RootFrame"
	root.Size = UDim2.fromScale(1, 1)
	root.BackgroundTransparency = 1
	root.Parent = sg

	local backdrop = Instance.new("Frame")
	backdrop.Name = "BackdropLayer"
	backdrop.Size = UDim2.fromScale(1, 1)
	backdrop.BackgroundColor3 = Color3.fromRGB(22, 8, 24)
	backdrop.BackgroundTransparency = 0.72
	backdrop.Visible = false
	backdrop.ZIndex = 1
	backdrop.Parent = root

	local sigil = Instance.new("ImageLabel")
	sigil.Name = "SigilImage"
	sigil.AnchorPoint = Vector2.new(0.5, 0.5)
	sigil.Position = UDim2.fromScale(0.5, 0.5)
	sigil.Size = UDim2.fromScale(1, 1)
	sigil.BackgroundTransparency = 1
	sigil.ScaleType = Enum.ScaleType.Stretch
	sigil.ResampleMode = Enum.ResamplerMode.Default
	sigil.ZIndex = 2
	sigil.Parent = root

	local aspect = Instance.new("UIAspectRatioConstraint")
	aspect.AspectRatio = 1
	aspect.AspectType = Enum.AspectType.FitWithinMaxSize
	aspect.DominantAxis = Enum.DominantAxis.Height
	aspect.Parent = sigil

	local cells = Instance.new("Frame")
	cells.Name = "GlowCellsLayer"
	cells.Size = UDim2.fromScale(1, 1)
	cells.BackgroundTransparency = 1
	cells.Visible = false
	cells.ZIndex = 2
	cells.Parent = root

	local pct = Instance.new("TextLabel")
	pct.Name = "PercentText"
	pct.AnchorPoint = Vector2.new(0.5, 0)
	pct.Position = UDim2.fromScale(0.5, 0.025)
	pct.Size = UDim2.fromScale(0.30, 0.075)
	pct.BackgroundTransparency = 1
	pct.Font = Enum.Font.BuilderSansExtraBold
	pct.TextScaled = true
	pct.TextColor3 = Color3.fromRGB(220, 42, 46)
	pct.TextTransparency = 0.06
	pct.Text = "5%"
	pct.AutoLocalize = false
	pct.ZIndex = 5
	AddTextStroke(pct, 0.06)
	pct.Parent = root

	return sg
end)

-- 4.5 独立模板：MonsterHealthBillboard（恶魔商店暗紫边框风格）
ReplaceChild(uiRoot, "MonsterHealthBillboard", function(): Instance
	local bb = Instance.new("BillboardGui")
	bb.Size = UDim2.fromScale(4.4, 1.25)
	bb.StudsOffsetWorldSpace = Vector3.new(0, 4.4, 0)
	bb.AlwaysOnTop = true
	bb.LightInfluence = 0
	bb.MaxDistance = 95
	bb.ResetOnSpawn = false

	local panel = Instance.new("ImageLabel")
	panel.Name = "PanelFrame"
	panel.Size = UDim2.fromScale(1, 1)
	panel.BackgroundTransparency = 1
	panel.Image = UI_ASSETS.frame_evilshop_3
	panel.ScaleType = Enum.ScaleType.Slice
	panel.SliceCenter = Rect.new(24, 24, 64, 64)
	panel.Parent = bb

	local nameLbl = Instance.new("TextLabel")
	nameLbl.Name = "NameText"
	nameLbl.Position = UDim2.fromScale(0.06, 0.06)
	nameLbl.Size = UDim2.fromScale(0.88, 0.38)
	nameLbl.BackgroundTransparency = 1
	nameLbl.Font = Enum.Font.BuilderSansExtraBold
	nameLbl.TextScaled = true
	nameLbl.TextColor3 = Color3.fromRGB(255, 226, 232)
	nameLbl.Text = "MONSTER"
	nameLbl.AutoLocalize = false
	AddTextStroke(nameLbl, 0.055)
	nameLbl.Parent = panel

	local barBg = Instance.new("Frame")
	barBg.Name = "BarBg"
	barBg.Position = UDim2.fromScale(0.07, 0.52)
	barBg.Size = UDim2.fromScale(0.86, 0.36)
	barBg.BackgroundColor3 = Color3.fromRGB(36, 16, 26)
	barBg.BorderSizePixel = 0
	barBg.Parent = panel
	local bgCorner = Instance.new("UICorner")
	bgCorner.CornerRadius = UDim.new(0.35, 0)
	bgCorner.Parent = barBg
	AddContainerStroke(barBg, 0.04, Color3.fromRGB(255, 110, 130))

	local fill = Instance.new("Frame")
	fill.Name = "BarFill"
	fill.Size = UDim2.fromScale(1, 1)
	fill.BackgroundColor3 = Color3.fromRGB(235, 55, 85)
	fill.BorderSizePixel = 0
	fill.Parent = barBg
	local fillCorner = Instance.new("UICorner")
	fillCorner.CornerRadius = UDim.new(0.35, 0)
	fillCorner.Parent = fill

	local hpLbl = Instance.new("TextLabel")
	hpLbl.Name = "HpText"
	hpLbl.Size = UDim2.fromScale(1, 1)
	hpLbl.BackgroundTransparency = 1
	hpLbl.Font = Enum.Font.BuilderSansExtraBold
	hpLbl.TextScaled = true
	hpLbl.TextColor3 = Color3.new(1, 1, 1)
	hpLbl.Text = "600 / 600"
	hpLbl.AutoLocalize = false
	hpLbl.ZIndex = 3
	AddTextStroke(hpLbl, 0.055)
	hpLbl.Parent = barBg

	local hatchBg = Instance.new("Frame")
	hatchBg.Name = "HatchBarBg"
	hatchBg.Visible = false
	hatchBg.Position = UDim2.fromScale(0.07, 0.66)
	hatchBg.Size = UDim2.fromScale(0.86, 0.25)
	hatchBg.BackgroundColor3 = Color3.fromRGB(26, 14, 38)
	hatchBg.BorderSizePixel = 0
	hatchBg.Parent = panel
	local hCorner = Instance.new("UICorner")
	hCorner.CornerRadius = UDim.new(0.35, 0)
	hCorner.Parent = hatchBg
	AddContainerStroke(hatchBg, 0.04, Color3.fromRGB(235, 120, 255))

	local hatchFill = Instance.new("Frame")
	hatchFill.Name = "HatchBarFill"
	hatchFill.Size = UDim2.fromScale(0, 1)
	hatchFill.BackgroundColor3 = Color3.fromRGB(245, 155, 55)
	hatchFill.BorderSizePixel = 0
	hatchFill.Parent = hatchBg
	local hfCorner = Instance.new("UICorner")
	hfCorner.CornerRadius = UDim.new(0.35, 0)
	hfCorner.Parent = hatchFill

	local hatchLbl = Instance.new("TextLabel")
	hatchLbl.Name = "HatchText"
	hatchLbl.Size = UDim2.fromScale(1, 1)
	hatchLbl.BackgroundTransparency = 1
	hatchLbl.Font = Enum.Font.BuilderSansExtraBold
	hatchLbl.TextScaled = true
	hatchLbl.TextColor3 = Color3.fromRGB(255, 245, 235)
	hatchLbl.Text = "52s"
	hatchLbl.AutoLocalize = false
	hatchLbl.ZIndex = 3
	AddTextStroke(hatchLbl, 0.055)
	hatchLbl.Parent = hatchBg

	return bb
end)

-- 4.6 独立模板：GamePlayerHeadGui（复用参考场景 120163982834874 血条视觉，支持掉血缓冲条与低血量脉冲）
ReplaceChild(uiRoot, "GamePlayerHeadGui", function(): Instance
	local bb = Instance.new("BillboardGui")
	bb.Size = UDim2.fromScale(5.5, 1)
	bb.StudsOffsetWorldSpace = Vector3.new(0, 4.2, 0)
	bb.AlwaysOnTop = true
	bb.LightInfluence = 0
	bb.MaxDistance = 100
	bb.ResetOnSpawn = false
	bb.Enabled = false
	bb.ZIndexBehavior = Enum.ZIndexBehavior.Sibling

	local headFrame = Instance.new("Frame")
	headFrame.Name = "HeadFrame"
	headFrame.Size = UDim2.fromOffset(165, 30)
	headFrame.AnchorPoint = Vector2.new(0.5, 1)
	headFrame.Position = UDim2.new(0.5, 0, 1, 0)
	headFrame.BackgroundTransparency = 1
	headFrame.BorderSizePixel = 0
	headFrame.Parent = bb

	local uiScale = Instance.new("UIScale")
	uiScale.Name = "UIScale"
	uiScale.Scale = 1
	uiScale.Parent = headFrame

	local listLayout = Instance.new("UIListLayout")
	listLayout.Name = "UIListLayout"
	listLayout.HorizontalAlignment = Enum.HorizontalAlignment.Center
	listLayout.VerticalAlignment = Enum.VerticalAlignment.Bottom
	listLayout.SortOrder = Enum.SortOrder.LayoutOrder
	listLayout.Parent = headFrame

	local hpBarFrame = Instance.new("Frame")
	hpBarFrame.Name = "HpBarFrame"
	hpBarFrame.LayoutOrder = 2
	hpBarFrame.Size = UDim2.fromOffset(165, 23)
	hpBarFrame.AnchorPoint = Vector2.new(0.5, 1)
	hpBarFrame.Position = UDim2.new(0.5, 0, 1, 0)
	hpBarFrame.BackgroundTransparency = 1
	hpBarFrame.BorderSizePixel = 0
	hpBarFrame.Parent = headFrame

	local barBgImage = Instance.new("ImageLabel")
	barBgImage.Name = "BarBgImage"
	barBgImage.ZIndex = 1
	barBgImage.Size = UDim2.fromOffset(165, 23)
	barBgImage.AnchorPoint = Vector2.new(0, 0.5)
	barBgImage.Position = UDim2.new(0, 0, 0.5, 0)
	barBgImage.BackgroundTransparency = 1
	barBgImage.BorderSizePixel = 0
	barBgImage.Image = "rbxassetid://133021459778498"
	barBgImage.ScaleType = Enum.ScaleType.Stretch
	barBgImage.Parent = hpBarFrame

	local trailMaskFrame = Instance.new("Frame")
	trailMaskFrame.Name = "TrailMaskFrame"
	trailMaskFrame.ZIndex = 2
	trailMaskFrame.ClipsDescendants = true
	trailMaskFrame.BackgroundTransparency = 1
	trailMaskFrame.BorderSizePixel = 0
	trailMaskFrame.AnchorPoint = Vector2.new(0, 0.5)
	trailMaskFrame.Position = UDim2.new(0, 4, 0.5, 0)
	trailMaskFrame.Size = UDim2.new(0, 157, 1, 0)
	trailMaskFrame.Parent = hpBarFrame

	local trailImage = Instance.new("ImageLabel")
	trailImage.Name = "TrailImage"
	trailImage.ZIndex = 2
	trailImage.Size = UDim2.fromOffset(157, 15)
	trailImage.AnchorPoint = Vector2.new(0, 0.5)
	trailImage.Position = UDim2.new(0, 0, 0.5, 0)
	trailImage.BackgroundTransparency = 1
	trailImage.BorderSizePixel = 0
	trailImage.Image = "rbxassetid://126599533484751"
	trailImage.ImageColor3 = Color3.fromRGB(255, 236, 226)
	trailImage.ImageTransparency = 0.15
	trailImage.ScaleType = Enum.ScaleType.Stretch
	trailImage.Parent = trailMaskFrame

	local barImageMaskFrame = Instance.new("Frame")
	barImageMaskFrame.Name = "BarImageMaskFrame"
	barImageMaskFrame.ZIndex = 3
	barImageMaskFrame.ClipsDescendants = true
	barImageMaskFrame.BackgroundTransparency = 1
	barImageMaskFrame.BorderSizePixel = 0
	barImageMaskFrame.AnchorPoint = Vector2.new(0, 0.5)
	barImageMaskFrame.Position = UDim2.new(0, 4, 0.5, 0)
	barImageMaskFrame.Size = UDim2.new(0, 157, 1, 0)
	barImageMaskFrame.Parent = hpBarFrame

	local barImage = Instance.new("ImageLabel")
	barImage.Name = "BarImage"
	barImage.ZIndex = 3
	barImage.Size = UDim2.fromOffset(157, 15)
	barImage.AnchorPoint = Vector2.new(0, 0.5)
	barImage.Position = UDim2.new(0, 0, 0.5, 0)
	barImage.BackgroundTransparency = 1
	barImage.BorderSizePixel = 0
	barImage.Image = "rbxassetid://126599533484751"
	barImage.ScaleType = Enum.ScaleType.Stretch
	barImage.Parent = barImageMaskFrame

	local valueText = Instance.new("TextLabel")
	valueText.Name = "ValueText"
	valueText.ZIndex = 4
	valueText.AnchorPoint = Vector2.new(0.5, 0.5)
	valueText.Position = UDim2.new(0.5, 0, 0.5, 0)
	valueText.Size = UDim2.fromOffset(140, 17)
	valueText.BackgroundTransparency = 1
	valueText.BorderSizePixel = 0
	valueText.FontFace = Font.fromEnum(Enum.Font.FredokaOne)
	valueText.TextScaled = true
	valueText.TextColor3 = Color3.new(1, 1, 1)
	valueText.Text = "100"
	valueText.AutoLocalize = false
	valueText.Parent = hpBarFrame

	local stroke = AddTextStroke(valueText, 0.06, Color3.new(0, 0, 0))
	stroke.LineJoinMode = Enum.LineJoinMode.Round
	stroke.Transparency = 0

	return bb
end)

-- 4.7 HorrorDebugFrame 已迁移至 Tools/Gameplay/build-quick-command-assets.luau（构建公共快捷命令 QuickCommandFrame）

return "OK: Built HorrorMarkers(" .. #markers:GetDescendants() .. "), Horror Models, UI Templates, Remotes, /horror"
