-- 在 Studio Edit 为现用怪物模板升级贴身蓄力/残光特效，并在 ReplicatedStorage.Models.Effects.MonsterAttackVfx 安装 3D 斩波与五层命中爆点模板
--!strict
local ChangeHistoryService = game:GetService("ChangeHistoryService")
local InsertService = game:GetService("InsertService")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")

assert(not RunService:IsRunning(), "怪物前摇特效只能在 Edit 模式安装")
assert(game.PlaceId == 110812537538556, "请选择 DemonShop 的 Studio Place")

local DECAL_IDS = {
	claw_beam_energy = 115441450325832,
	claw_trail_slash = 133434054756650,
	dark_smoke_trail = 107761106159056,
	vfx_flash_core = 138667091712119,
	vfx_sparks_shard = 72514685801739,
	vfx_flipbook_burst_4x4 = 103128963460416,
	vfx_flipbook_darksmoke_4x4 = 114525812460970,
}

local MODEL_IDS = {
	VfxSlashCrescent = 116787384387947,
	VfxClawTear = 106785701977025,
	VfxShockRing = 136574033957663,
	VfxVoidRift = 103725212157580,
}

type ThemeSpec = {
	coreColor: Color3,
	primaryColor: Color3,
	secondaryColor: Color3,
	darkColor: Color3,
	lightRange: number,
	beamWidth: number,
	trailLifetime: number,
	darkTrailLifetime: number,
	slashSize: Vector3,
	clawSize: Vector3,
	ringSize: Vector3,
	hasVoidRift: boolean,
	crossClaw: boolean,
}

local THEMES: { [string]: ThemeSpec } = {
	MonsterA = {
		coreColor = Color3.fromRGB(230, 250, 255),
		primaryColor = Color3.fromRGB(92, 225, 255),
		secondaryColor = Color3.fromRGB(30, 107, 255),
		darkColor = Color3.fromRGB(18, 26, 36),
		lightRange = 12,
		beamWidth = 0.24,
		trailLifetime = 0.14,
		darkTrailLifetime = 0.24,
		slashSize = Vector3.new(5.2, 0.55, 3.5),
		clawSize = Vector3.new(5.6, 1.35, 2.5),
		ringSize = Vector3.new(4.4, 0.36, 4.4),
		hasVoidRift = false,
		crossClaw = false,
	},
	MonsterB = {
		coreColor = Color3.fromRGB(255, 243, 214),
		primaryColor = Color3.fromRGB(255, 66, 56),
		secondaryColor = Color3.fromRGB(255, 158, 44),
		darkColor = Color3.fromRGB(28, 13, 11),
		lightRange = 14,
		beamWidth = 0.44,
		trailLifetime = 0.12,
		darkTrailLifetime = 0.22,
		slashSize = Vector3.new(6.2, 0.65, 4.2),
		clawSize = Vector3.new(6.0, 1.40, 2.8),
		ringSize = Vector3.new(5.0, 0.42, 5.0),
		hasVoidRift = false,
		crossClaw = false,
	},
	MonsterC = {
		coreColor = Color3.fromRGB(255, 255, 255),
		primaryColor = Color3.fromRGB(255, 30, 66),
		secondaryColor = Color3.fromRGB(123, 31, 162),
		darkColor = Color3.fromRGB(9, 5, 13),
		lightRange = 18,
		beamWidth = 0.34,
		trailLifetime = 0.18,
		darkTrailLifetime = 0.28,
		slashSize = Vector3.new(7.4, 0.85, 5.0),
		clawSize = Vector3.new(7.2, 1.75, 3.2),
		ringSize = Vector3.new(6.0, 0.52, 6.0),
		hasVoidRift = true,
		crossClaw = true,
	},
}

local function LoadTextureMap(): { [string]: string }
	local out: { [string]: string } = {}
	for key, decalId in DECAL_IDS do
		local container = InsertService:LoadAsset(decalId)
		local decal = container:FindFirstChildWhichIsA("Decal", true)
		assert(decal and decal.Texture ~= "", "无法解析 Decal 贴图：" .. key .. " (" .. tostring(decalId) .. ")")
		out[key] = decal.Texture
		container:Destroy()
	end
	return out
end

local function LoadMeshTemplates(): { [string]: MeshPart }
	local out: { [string]: MeshPart } = {}
	for key, modelId in MODEL_IDS do
		local container = InsertService:LoadAsset(modelId)
		local meshPart = container:FindFirstChildWhichIsA("MeshPart", true)
		assert(meshPart, "无法解析 MeshPart 模型：" .. key .. " (" .. tostring(modelId) .. ")")
		local detached = meshPart:Clone()
		detached.Name = key
		detached.Anchored = true
		detached.CanCollide = false
		detached.CanTouch = false
		detached.CanQuery = false
		detached.CastShadow = false
		detached.Massless = true
		detached.DoubleSided = true
		container:Destroy()
		out[key] = detached
	end
	return out
end

local modelsRoot = ReplicatedStorage:WaitForChild("Models")
local characters = modelsRoot:WaitForChild("Characters")
local effectsFolder = modelsRoot:WaitForChild("Effects")

local function GetModel(name: string, source: string): Model
	local model = characters:FindFirstChild(name)
	assert(model and model:IsA("Model") and model:GetAttribute("CustomRigSource") == source, "怪物模板已变更：" .. name)
	return model
end

local function GetPart(model: Model, name: string): BasePart
	local part = model:FindFirstChild(name)
	assert(part and part:IsA("BasePart"), "缺少攻击肢体：" .. model.Name .. "." .. name)
	return part
end

local function GetBone(mesh: BasePart, name: string): Bone
	local bone = mesh:FindFirstChild(name, true)
	assert(bone and bone:IsA("Bone"), "缺少攻击骨骼：" .. name)
	return bone
end

local function MakeAnchor(host: BasePart, name: string, position: Vector3): Attachment
	local anchor = Instance.new("Attachment")
	anchor.Name = "AttackTelegraph_" .. name
	anchor.Position = position
	anchor.Parent = host
	return anchor
end

local function MakeBoneAnchor(mesh: BasePart, bone: Bone, name: string, offset: Vector3): Attachment
	local boneOffset = CFrame.new(offset)
	local localFrame = mesh.CFrame:ToObjectSpace(bone.WorldCFrame * boneOffset)
	local anchor = MakeAnchor(mesh, name, localFrame.Position)
	anchor.CFrame = localFrame
	anchor:SetAttribute("BoneOffset", boneOffset)
	local follow = Instance.new("ObjectValue")
	follow.Name = "FollowBone"
	follow.Value = bone
	follow.Parent = anchor
	return anchor
end

local function LimbSurface(model: Model, part: BasePart, heightRatio: number): Vector3
	local facing = part.CFrame:VectorToObjectSpace(model:GetPivot().LookVector)
	local radial = Vector3.new(facing.X, 0, facing.Z)
	if radial.Magnitude < 0.10 then
		radial = Vector3.zAxis
	end
	radial = radial.Unit
	return Vector3.new(radial.X * part.Size.X * 0.50, heightRatio * part.Size.Y, radial.Z * part.Size.Z * 0.50)
end

local function MakeBeam(
	arm: Folder,
	name: string,
	start: Attachment,
	finish: Attachment,
	width0: number,
	width1: number,
	texture: string,
	colorSeq: ColorSequence,
	lightEmission: number,
	speed: number
): ()
	local beam = Instance.new("Beam")
	beam.Name = name
	beam.Attachment0 = start
	beam.Attachment1 = finish
	beam.FaceCamera = true
	beam.Width0 = width0
	beam.Width1 = width1
	beam.Texture = texture
	beam.TextureMode = Enum.TextureMode.Stretch
	beam.TextureLength = 1.0
	beam.TextureSpeed = speed
	beam.LightEmission = lightEmission
	beam.LightInfluence = 0
	beam.Color = colorSeq
	beam.Transparency = NumberSequence.new(0.20, 0.08)
	beam.Segments = 18
	beam.Enabled = false
	beam.Parent = arm
end

local function InstallTipEmitters(tip: Attachment, theme: ThemeSpec, textures: { [string]: string }, scaleMul: number): ()
	local core = Instance.new("ParticleEmitter")
	core.Name = "AttackChargeCore"
	core.Texture = textures.vfx_flash_core
	core.Color = ColorSequence.new({
		ColorSequenceKeypoint.new(0, Color3.new(1, 1, 1)),
		ColorSequenceKeypoint.new(0.5, theme.coreColor),
		ColorSequenceKeypoint.new(1, theme.primaryColor),
	})
	core.Size = NumberSequence.new({
		NumberSequenceKeypoint.new(0, 0.25 * scaleMul),
		NumberSequenceKeypoint.new(0.45, 1.35 * scaleMul),
		NumberSequenceKeypoint.new(1, 0.05),
	})
	core.Transparency = NumberSequence.new({
		NumberSequenceKeypoint.new(0, 0.15),
		NumberSequenceKeypoint.new(0.6, 0.25),
		NumberSequenceKeypoint.new(1, 1),
	})
	core.LightEmission = 1
	core.LightInfluence = 0
	core.LockedToPart = true
	core.Rate = 0
	core.Lifetime = NumberRange.new(0.11, 0.16)
	core.Speed = NumberRange.new(0, 0)
	core.RotSpeed = NumberRange.new(-180, 180)
	core.ZOffset = 0.4
	core.Parent = tip

	local inhale = Instance.new("ParticleEmitter")
	inhale.Name = "AttackInhaleSmoke"
	inhale.Texture = textures.vfx_flipbook_darksmoke_4x4
	inhale.FlipbookLayout = Enum.ParticleFlipbookLayout.Grid4x4
	inhale.FlipbookMode = Enum.ParticleFlipbookMode.OneShot
	inhale.Color = ColorSequence.new(theme.darkColor, theme.secondaryColor)
	inhale.Size = NumberSequence.new({
		NumberSequenceKeypoint.new(0, 1.55 * scaleMul),
		NumberSequenceKeypoint.new(0.65, 0.70 * scaleMul),
		NumberSequenceKeypoint.new(1, 0.08),
	})
	inhale.Transparency = NumberSequence.new({
		NumberSequenceKeypoint.new(0, 0.85),
		NumberSequenceKeypoint.new(0.35, 0.35),
		NumberSequenceKeypoint.new(1, 1),
	})
	inhale.LightEmission = 0
	inhale.LightInfluence = 0.25
	inhale.LockedToPart = true
	inhale.Rate = 0
	inhale.Lifetime = NumberRange.new(0.18, 0.26)
	inhale.Speed = NumberRange.new(0.6, 1.8)
	inhale.SpreadAngle = Vector2.new(180, 180)
	inhale.RotSpeed = NumberRange.new(-120, 120)
	inhale.ZOffset = -0.2
	inhale.Parent = tip

	local swingBurst = Instance.new("ParticleEmitter")
	swingBurst.Name = "AttackSwingBurst"
	swingBurst.Texture = textures.vfx_sparks_shard
	swingBurst.Orientation = Enum.ParticleOrientation.VelocityParallel
	swingBurst.Color = ColorSequence.new(theme.coreColor, theme.primaryColor)
	swingBurst.Size = NumberSequence.new({
		NumberSequenceKeypoint.new(0, 0.45 * scaleMul),
		NumberSequenceKeypoint.new(0.35, 0.32 * scaleMul),
		NumberSequenceKeypoint.new(1, 0),
	})
	swingBurst.Squash = NumberSequence.new(0.95, 0.35)
	swingBurst.Transparency = NumberSequence.new({
		NumberSequenceKeypoint.new(0, 0),
		NumberSequenceKeypoint.new(0.7, 0.2),
		NumberSequenceKeypoint.new(1, 1),
	})
	swingBurst.LightEmission = 1
	swingBurst.LightInfluence = 0
	swingBurst.Rate = 0
	swingBurst.Lifetime = NumberRange.new(0.18, 0.34)
	swingBurst.Speed = NumberRange.new(12, 24)
	swingBurst.Drag = 6
	swingBurst.SpreadAngle = Vector2.new(65, 65)
	swingBurst.Parent = tip

	local ember = Instance.new("ParticleEmitter")
	ember.Name = "AttackEmber"
	ember.Texture = textures.vfx_sparks_shard
	ember.Color = ColorSequence.new(theme.primaryColor, theme.secondaryColor)
	ember.Size = NumberSequence.new({
		NumberSequenceKeypoint.new(0, 0.24 * scaleMul),
		NumberSequenceKeypoint.new(0.5, 0.16 * scaleMul),
		NumberSequenceKeypoint.new(1, 0),
	})
	ember.Transparency = NumberSequence.new({
		NumberSequenceKeypoint.new(0, 0.2),
		NumberSequenceKeypoint.new(0.6, 0.45),
		NumberSequenceKeypoint.new(1, 1),
	})
	ember.LightEmission = 0.9
	ember.LightInfluence = 0
	ember.Rate = 0
	ember.Lifetime = NumberRange.new(0.45, 0.78)
	ember.Speed = NumberRange.new(1.5, 4.2)
	ember.Acceleration = Vector3.new(0, 4.0, 0)
	ember.Drag = 3.5
	ember.SpreadAngle = Vector2.new(180, 180)
	ember.Parent = tip

	local light = Instance.new("PointLight")
	light.Name = "AttackLight"
	light.Color = theme.primaryColor
	light.Range = theme.lightRange
	light.Brightness = 0
	light.Shadows = false
	light.Enabled = false
	light.Parent = tip
end

local function InstallArm(
	folder: Folder,
	side: string,
	elbow: Attachment,
	wrist: Attachment,
	tip: Attachment,
	edge: Attachment,
	theme: ThemeSpec,
	textures: { [string]: string },
	scaleMul: number
): ()
	local arm = Instance.new("Folder")
	arm.Name = side
	MakeBeam(
		arm,
		"ForearmLight",
		elbow,
		wrist,
		theme.beamWidth,
		theme.beamWidth * 0.62,
		textures.claw_beam_energy,
		ColorSequence.new(theme.secondaryColor, theme.primaryColor),
		0.85,
		2.8
	)
	MakeBeam(
		arm,
		"ClawLight",
		wrist,
		tip,
		theme.beamWidth * 0.72,
		theme.beamWidth * 0.42,
		textures.claw_beam_energy,
		ColorSequence.new(theme.primaryColor, theme.coreColor),
		1.0,
		4.2
	)

	local trail = Instance.new("Trail")
	trail.Name = "SwingTrail"
	trail.Attachment0 = tip
	trail.Attachment1 = edge
	trail.FaceCamera = true
	trail.Texture = textures.claw_trail_slash
	trail.TextureMode = Enum.TextureMode.Stretch
	trail.TextureLength = 1.0
	trail.Color = ColorSequence.new({
		ColorSequenceKeypoint.new(0, theme.coreColor),
		ColorSequenceKeypoint.new(0.35, theme.primaryColor),
		ColorSequenceKeypoint.new(1, theme.secondaryColor),
	})
	trail.Transparency = NumberSequence.new({
		NumberSequenceKeypoint.new(0, 0.12),
		NumberSequenceKeypoint.new(0.55, 0.42),
		NumberSequenceKeypoint.new(1, 1),
	})
	trail.WidthScale = NumberSequence.new({
		NumberSequenceKeypoint.new(0, 1.15),
		NumberSequenceKeypoint.new(0.45, 0.75),
		NumberSequenceKeypoint.new(1, 0.08),
	})
	trail.LightInfluence = 0
	trail.LightEmission = 0.90
	trail.Lifetime = theme.trailLifetime
	trail.MaxLength = 7
	trail.MinLength = 0.05
	trail.Enabled = false
	trail.Parent = arm

	local darkTrail = Instance.new("Trail")
	darkTrail.Name = "DarkTrail"
	darkTrail.Attachment0 = tip
	darkTrail.Attachment1 = edge
	darkTrail.FaceCamera = true
	darkTrail.Texture = textures.dark_smoke_trail
	darkTrail.TextureMode = Enum.TextureMode.Stretch
	darkTrail.TextureLength = 1.0
	darkTrail.Color = ColorSequence.new(theme.darkColor, Color3.fromRGB(8, 8, 12))
	darkTrail.Transparency = NumberSequence.new({
		NumberSequenceKeypoint.new(0, 0.45),
		NumberSequenceKeypoint.new(0.30, 0.16),
		NumberSequenceKeypoint.new(1, 1),
	})
	darkTrail.WidthScale = NumberSequence.new({
		NumberSequenceKeypoint.new(0, 1.55),
		NumberSequenceKeypoint.new(0.55, 1.15),
		NumberSequenceKeypoint.new(1, 0.45),
	})
	darkTrail.LightInfluence = 0.25
	darkTrail.LightEmission = 0
	darkTrail.Lifetime = theme.darkTrailLifetime
	darkTrail.MaxLength = 8
	darkTrail.MinLength = 0.05
	darkTrail.Enabled = false
	darkTrail.Parent = arm

	InstallTipEmitters(tip, theme, textures, scaleMul)
	arm.Parent = folder
end

local function InstallPartArm(
	model: Model,
	folder: Folder,
	side: string,
	forearm: BasePart,
	hand: BasePart,
	theme: ThemeSpec,
	textures: { [string]: string },
	scaleMul: number
): ()
	local elbowToWrist = forearm.CFrame:PointToObjectSpace(hand.Position).Y
	local armDirection = if elbowToWrist < 0 then -1 else 1
	local handDirection = if hand.CFrame:PointToObjectSpace(forearm.Position).Y > 0 then -1 else 1
	local clawTip = LimbSurface(model, hand, 0.43 * handDirection)
	local elbow = MakeAnchor(forearm, side .. "_Elbow", LimbSurface(model, forearm, -0.10 * armDirection))
	local wrist = MakeAnchor(hand, side .. "_Wrist", LimbSurface(model, hand, -0.34 * handDirection))
	local tip = MakeAnchor(hand, side .. "_Tip", clawTip)
	local edge = MakeAnchor(hand, side .. "_Edge", clawTip - Vector3.yAxis * handDirection * hand.Size.Y * 0.19)
	InstallArm(folder, side, elbow, wrist, tip, edge, theme, textures, scaleMul)
end

local function ResetRig(model: Model): Folder
	local prior = model:FindFirstChild("AttackTelegraph")
	if prior then
		prior:Destroy()
	end
	for _, descendant in model:GetDescendants() do
		if descendant:IsA("Attachment") and descendant.Name:sub(1, 16) == "AttackTelegraph_" then
			descendant:Destroy()
		end
	end
	local folder = Instance.new("Folder")
	folder.Name = "AttackTelegraph"
	folder.Parent = model
	return folder
end

local function MakeEffectRoot(name: string): Part
	local root = Instance.new("Part")
	root.Name = name
	root.Size = Vector3.new(1, 1, 1)
	root.Transparency = 1
	root.Anchored = true
	root.CanCollide = false
	root.CanTouch = false
	root.CanQuery = false
	root.Massless = true
	root.CastShadow = false
	return root
end

local function ConfigurePoolMesh(
	parent: Instance,
	meshTemplate: MeshPart,
	name: string,
	size: Vector3,
	localCf: CFrame,
	color: Color3,
	material: Enum.Material,
	baseTrans: number,
	textureId: string
): MeshPart
	local mp = meshTemplate:Clone()
	mp.Name = name
	mp.Size = size
	mp.CFrame = localCf
	mp.Color = color
	mp.Material = material
	mp.Transparency = baseTrans
	mp.TextureID = textureId
	mp.Anchored = true
	mp.CanCollide = false
	mp.CanTouch = false
	mp.CanQuery = false
	mp.Massless = true
	mp.CastShadow = false
	mp.DoubleSided = true
	mp:SetAttribute("BaseSize", size)
	mp:SetAttribute("BaseTrans", baseTrans)
	mp:SetAttribute("LocalCFrame", localCf)
	mp.Parent = parent
	return mp
end

local function BuildSlashTemplate(kindKey: string, theme: ThemeSpec, meshes: { [string]: MeshPart }, textures: { [string]: string }): Part
	local root = MakeEffectRoot("SlashArc_" .. kindKey)
	ConfigurePoolMesh(
		root,
		meshes.VfxSlashCrescent,
		"MainSlash",
		theme.slashSize,
		CFrame.new(0, 0, -1.6),
		theme.primaryColor,
		Enum.Material.Neon,
		0.14,
		textures.claw_beam_energy
	)
	ConfigurePoolMesh(
		root,
		meshes.VfxSlashCrescent,
		"DarkTwinSlash",
		theme.slashSize * Vector3.new(1.12, 1.35, 1.12),
		CFrame.new(0, -0.05, -1.45),
		theme.darkColor,
		Enum.Material.SmoothPlastic,
		0.36,
		""
	)
	if theme.crossClaw then
		ConfigurePoolMesh(
			root,
			meshes.VfxClawTear,
			"ClawTearA",
			theme.clawSize,
			CFrame.new(0, 0, -1.7) * CFrame.Angles(0, 0, math.rad(22)),
			theme.coreColor,
			Enum.Material.Neon,
			0.08,
			textures.claw_trail_slash
		)
		ConfigurePoolMesh(
			root,
			meshes.VfxClawTear,
			"ClawTearB",
			theme.clawSize * 0.94,
			CFrame.new(0, 0.1, -1.8) * CFrame.Angles(0, 0, math.rad(-24)),
			theme.secondaryColor,
			Enum.Material.Neon,
			0.12,
			textures.claw_trail_slash
		)
	else
		ConfigurePoolMesh(
			root,
			meshes.VfxClawTear,
			"ClawTear",
			theme.clawSize,
			CFrame.new(0, 0, -1.7) * CFrame.Angles(0, 0, math.rad(12)),
			theme.coreColor,
			Enum.Material.Neon,
			0.12,
			textures.claw_trail_slash
		)
	end
	if theme.hasVoidRift then
		ConfigurePoolMesh(
			root,
			meshes.VfxVoidRift,
			"VoidRift",
			Vector3.new(6.8, 0.9, 6.8),
			CFrame.new(0, -0.1, -1.8),
			theme.secondaryColor,
			Enum.Material.Neon,
			0.22,
			textures.claw_beam_energy
		)
	end

	local att = Instance.new("Attachment")
	att.Name = "SlashAttach"
	att.Position = Vector3.new(0, 0, -2.4)
	att.Parent = root

	local sparks = Instance.new("ParticleEmitter")
	sparks.Name = "SlashSparks"
	sparks.Texture = textures.vfx_sparks_shard
	sparks.Orientation = Enum.ParticleOrientation.VelocityParallel
	sparks.Color = ColorSequence.new(theme.coreColor, theme.primaryColor)
	sparks.Size = NumberSequence.new({
		NumberSequenceKeypoint.new(0, 0.52),
		NumberSequenceKeypoint.new(0.4, 0.34),
		NumberSequenceKeypoint.new(1, 0),
	})
	sparks.Squash = NumberSequence.new(1.0, 0.3)
	sparks.Transparency = NumberSequence.new(0, 1)
	sparks.LightEmission = 1
	sparks.LightInfluence = 0
	sparks.Rate = 0
	sparks.Lifetime = NumberRange.new(0.20, 0.36)
	sparks.Speed = NumberRange.new(16, 30)
	sparks.Drag = 6.5
	sparks.SpreadAngle = Vector2.new(75, 55)
	sparks.Parent = att

	local darkSmoke = Instance.new("ParticleEmitter")
	darkSmoke.Name = "SlashDarkSmoke"
	darkSmoke.Texture = textures.vfx_flipbook_darksmoke_4x4
	darkSmoke.FlipbookLayout = Enum.ParticleFlipbookLayout.Grid4x4
	darkSmoke.FlipbookMode = Enum.ParticleFlipbookMode.OneShot
	darkSmoke.Color = ColorSequence.new(theme.darkColor)
	darkSmoke.Size = NumberSequence.new({
		NumberSequenceKeypoint.new(0, 1.4),
		NumberSequenceKeypoint.new(0.5, 2.4),
		NumberSequenceKeypoint.new(1, 3.0),
	})
	darkSmoke.Transparency = NumberSequence.new({
		NumberSequenceKeypoint.new(0, 0.55),
		NumberSequenceKeypoint.new(0.4, 0.35),
		NumberSequenceKeypoint.new(1, 1),
	})
	darkSmoke.LightEmission = 0
	darkSmoke.LightInfluence = 0.25
	darkSmoke.Rate = 0
	darkSmoke.Lifetime = NumberRange.new(0.28, 0.45)
	darkSmoke.Speed = NumberRange.new(4, 10)
	darkSmoke.Drag = 4
	darkSmoke.SpreadAngle = Vector2.new(70, 50)
	darkSmoke.Parent = att

	local light = Instance.new("PointLight")
	light.Name = "SlashLight"
	light.Color = theme.primaryColor
	light.Range = theme.lightRange + 2
	light.Brightness = 0
	light.Shadows = false
	light.Enabled = false
	light.Parent = root

	return root
end

local function BuildImpactTemplate(kindKey: string, theme: ThemeSpec, meshes: { [string]: MeshPart }, textures: { [string]: string }): Part
	local root = MakeEffectRoot("ImpactBurst_" .. kindKey)
	ConfigurePoolMesh(
		root,
		meshes.VfxShockRing,
		"ShockRing",
		theme.ringSize,
		CFrame.new(0, 0, 0),
		theme.primaryColor,
		Enum.Material.Neon,
		0.12,
		textures.claw_beam_energy
	)
	ConfigurePoolMesh(
		root,
		meshes.VfxShockRing,
		"DarkRing",
		theme.ringSize * Vector3.new(1.14, 1.30, 1.14),
		CFrame.new(0, -0.05, 0),
		theme.darkColor,
		Enum.Material.SmoothPlastic,
		0.32,
		""
	)
	if theme.hasVoidRift then
		ConfigurePoolMesh(
			root,
			meshes.VfxVoidRift,
			"VoidRift",
			Vector3.new(5.8, 0.90, 5.8),
			CFrame.new(0, 0, 0),
			theme.secondaryColor,
			Enum.Material.Neon,
			0.16,
			textures.claw_beam_energy
		)
	end

	local att = Instance.new("Attachment")
	att.Name = "ImpactAttach"
	att.Parent = root

	-- 1. 亮核层 (Bright Core Flash)
	local flash = Instance.new("ParticleEmitter")
	flash.Name = "BrightCoreFlash"
	flash.Texture = textures.vfx_flash_core
	flash.Color = ColorSequence.new(Color3.new(1, 1, 1), theme.coreColor)
	flash.Size = NumberSequence.new({
		NumberSequenceKeypoint.new(0, 1.2),
		NumberSequenceKeypoint.new(0.25, 4.4),
		NumberSequenceKeypoint.new(1, 0.2),
	})
	flash.Transparency = NumberSequence.new({
		NumberSequenceKeypoint.new(0, 0),
		NumberSequenceKeypoint.new(0.5, 0.15),
		NumberSequenceKeypoint.new(1, 1),
	})
	flash.LightEmission = 1
	flash.LightInfluence = 0
	flash.Rate = 0
	flash.Lifetime = NumberRange.new(0.08, 0.12)
	flash.Speed = NumberRange.new(0, 0)
	flash.RotSpeed = NumberRange.new(-90, 90)
	flash.ZOffset = 1.2
	flash.Parent = att

	-- 2. 扩散主体层 (4x4 Flipbook Burst)
	local body = Instance.new("ParticleEmitter")
	body.Name = "MainBodyFlipbook"
	body.Texture = textures.vfx_flipbook_burst_4x4
	body.FlipbookLayout = Enum.ParticleFlipbookLayout.Grid4x4
	body.FlipbookMode = Enum.ParticleFlipbookMode.OneShot
	body.Color = ColorSequence.new({
		ColorSequenceKeypoint.new(0, theme.coreColor),
		ColorSequenceKeypoint.new(0.45, theme.primaryColor),
		ColorSequenceKeypoint.new(1, theme.secondaryColor),
	})
	body.Size = NumberSequence.new({
		NumberSequenceKeypoint.new(0, 1.5),
		NumberSequenceKeypoint.new(0.45, 4.8),
		NumberSequenceKeypoint.new(1, 6.2),
	})
	body.Transparency = NumberSequence.new({
		NumberSequenceKeypoint.new(0, 0.05),
		NumberSequenceKeypoint.new(0.65, 0.35),
		NumberSequenceKeypoint.new(1, 1),
	})
	body.LightEmission = 0.92
	body.LightInfluence = 0
	body.Rate = 0
	body.Lifetime = NumberRange.new(0.24, 0.34)
	body.Speed = NumberRange.new(0, 1.5)
	body.RotSpeed = NumberRange.new(-140, 140)
	body.ZOffset = 0.6
	body.Parent = att

	-- 4. 粒子飞溅层 (Sparks & Shards)
	local sparks = Instance.new("ParticleEmitter")
	sparks.Name = "SparksDebris"
	sparks.Texture = textures.vfx_sparks_shard
	sparks.Orientation = Enum.ParticleOrientation.VelocityParallel
	sparks.Color = ColorSequence.new(theme.coreColor, theme.primaryColor)
	sparks.Size = NumberSequence.new({
		NumberSequenceKeypoint.new(0, 0.62),
		NumberSequenceKeypoint.new(0.45, 0.40),
		NumberSequenceKeypoint.new(1, 0),
	})
	sparks.Squash = NumberSequence.new(1.1, 0.3)
	sparks.Transparency = NumberSequence.new(0, 1)
	sparks.LightEmission = 1
	sparks.LightInfluence = 0
	sparks.Rate = 0
	sparks.Lifetime = NumberRange.new(0.26, 0.44)
	sparks.Speed = NumberRange.new(16, 34)
	sparks.Acceleration = Vector3.new(0, -24, 0)
	sparks.Drag = 4.5
	sparks.SpreadAngle = Vector2.new(180, 180)
	sparks.Parent = att

	-- 5. 暗部双生层 (Dark Twin 4x4 Flipbook Smoke)
	local darkSmoke = Instance.new("ParticleEmitter")
	darkSmoke.Name = "DarkTwinSmoke"
	darkSmoke.Texture = textures.vfx_flipbook_darksmoke_4x4
	darkSmoke.FlipbookLayout = Enum.ParticleFlipbookLayout.Grid4x4
	darkSmoke.FlipbookMode = Enum.ParticleFlipbookMode.OneShot
	darkSmoke.Color = ColorSequence.new(theme.darkColor, Color3.fromRGB(6, 6, 10))
	darkSmoke.Size = NumberSequence.new({
		NumberSequenceKeypoint.new(0, 2.2),
		NumberSequenceKeypoint.new(0.45, 5.4),
		NumberSequenceKeypoint.new(1, 7.0),
	})
	darkSmoke.Transparency = NumberSequence.new({
		NumberSequenceKeypoint.new(0, 0.50),
		NumberSequenceKeypoint.new(0.40, 0.25),
		NumberSequenceKeypoint.new(1, 1),
	})
	darkSmoke.LightEmission = 0
	darkSmoke.LightInfluence = 0.25
	darkSmoke.Rate = 0
	darkSmoke.Lifetime = NumberRange.new(0.36, 0.54)
	darkSmoke.Speed = NumberRange.new(1.5, 5.5)
	darkSmoke.Drag = 4.0
	darkSmoke.SpreadAngle = Vector2.new(180, 180)
	darkSmoke.RotSpeed = NumberRange.new(-90, 90)
	darkSmoke.ZOffset = -0.5
	darkSmoke.Parent = att

	local light = Instance.new("PointLight")
	light.Name = "ImpactLight"
	light.Color = theme.primaryColor
	light.Range = theme.lightRange + 4
	light.Brightness = 0
	light.Shadows = false
	light.Enabled = false
	light.Parent = root

	return root
end

local textures = LoadTextureMap()
local meshes = LoadMeshTemplates()

local monsterA = GetModel("MonsterA_Fog", "N1_Hakiran")
local monsterB = GetModel("MonsterB_Ritual", "S5_EntityLv0")
local monsterC = GetModel("MonsterC_Hatch", "A1_Demogorgon")
local armALeft, handALeft = GetPart(monsterA, "LeftArm"), GetPart(monsterA, "Left Hand")
local armARight, handARight = GetPart(monsterA, "RightArm"), GetPart(monsterA, "Right Hand")
local armCLeft, handCLeft = GetPart(monsterC, "LeftLowerArm"), GetPart(monsterC, "LeftHand")
local armCRight, handCRight = GetPart(monsterC, "RightLowerArm"), GetPart(monsterC, "RightHand")
local meshB = GetPart(monsterB, "BackroomsFoundFootageMonster")
local elbowB, wristB = GetBone(meshB, "forearm_r"), GetBone(meshB, "hand_r")
local tipB, edgeB = GetBone(meshB, "Bone.030"), GetBone(meshB, "Bone.028")

local recording = ChangeHistoryService:TryBeginRecording("DemonShopMonsterAttackVfxUpgrade", "升级三只怪物攻击特效与 3D VFX 模板")
local success, problem = pcall(function()
	local effectsA = ResetRig(monsterA)
	InstallPartArm(monsterA, effectsA, "Left", armALeft, handALeft, THEMES.MonsterA, textures, 1.0)
	InstallPartArm(monsterA, effectsA, "Right", armARight, handARight, THEMES.MonsterA, textures, 1.0)

	local effectsB = ResetRig(monsterB)
	local bend = MakeBoneAnchor(meshB, elbowB, "Right_Elbow", Vector3.new(0, 0.35, 0.50))
	local hand = MakeBoneAnchor(meshB, wristB, "Right_Wrist", Vector3.new(0, 0.40, 0.52))
	local tip = MakeBoneAnchor(meshB, tipB, "Right_Tip", Vector3.new(0, 0.22, 0.19))
	local edge = MakeBoneAnchor(meshB, edgeB, "Right_Edge", Vector3.new(0, 0.22, 0.19))
	InstallArm(effectsB, "Right", bend, hand, tip, edge, THEMES.MonsterB, textures, 1.2)

	local effectsC = ResetRig(monsterC)
	InstallPartArm(monsterC, effectsC, "Left", armCLeft, handCLeft, THEMES.MonsterC, textures, 1.35)
	InstallPartArm(monsterC, effectsC, "Right", armCRight, handCRight, THEMES.MonsterC, textures, 1.35)

	local priorPoolFolder = effectsFolder:FindFirstChild("MonsterAttackVfx")
	if priorPoolFolder then
		priorPoolFolder:Destroy()
	end
	local poolFolder = Instance.new("Folder")
	poolFolder.Name = "MonsterAttackVfx"
	for _, kindKey in { "MonsterA", "MonsterB", "MonsterC" } do
		local theme = THEMES[kindKey]
		BuildSlashTemplate(kindKey, theme, meshes, textures).Parent = poolFolder
		BuildImpactTemplate(kindKey, theme, meshes, textures).Parent = poolFolder
	end
	poolFolder.Parent = effectsFolder
end)
if recording then
	ChangeHistoryService:FinishRecording(recording, if success then Enum.FinishRecordingOperation.Commit else Enum.FinishRecordingOperation.Cancel)
elseif success then
	ChangeHistoryService:SetWaypoint("DemonShopMonsterAttackVfxUpgrade")
end
for _, mp in meshes do
	mp:Destroy()
end
assert(success, tostring(problem))
return "已升级 3 个怪物 AttackTelegraph（5 条手臂+骨骼+双生拖尾+聚能粒子+光源），并在 Models.Effects.MonsterAttackVfx 安装 6 个 3D 模板"
