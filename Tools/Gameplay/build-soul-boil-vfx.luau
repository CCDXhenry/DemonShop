-- 在游戏场景 Studio Edit 下构建 ReplicatedStorage.Models.Effects.SoulBoilVfx 高品质灵魂蒸煮特效模板
--!strict
local ChangeHistoryService = game:GetService("ChangeHistoryService")
local InsertService = game:GetService("InsertService")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")

assert(not RunService:IsRunning(), "SoulBoilVfx 模板只能在 Edit 模式安装")
assert(game.PlaceId == 91202462830255, "请选择游戏场景 Studio (placeId: 91202462830255)")

local MODEL_IDS = {
	SoulPhantomMesh = 137634931734593,
	SoulVortexColumnMesh = 92737428753949,
	SoulRuneShockRingMesh = 137398640992779,
}

local TEXTURES = {
	claw_beam_energy = "rbxassetid://83975063955469",
	vfx_flash_core = "rbxassetid://79325085498109",
	vfx_sparks_shard = "rbxassetid://123934621416416",
	vfx_flipbook_burst_4x4 = "rbxassetid://107487494551690",
	vfx_flipbook_darksmoke_4x4 = "rbxassetid://139738951664564",
	panic_face = "rbxassetid://1102142750",
}

local function ConfigureMesh(mesh: MeshPart, name: string, size: Vector3, color: Color3): MeshPart
	mesh.Name = name
	mesh.Size = size
	mesh.Color = color
	mesh.Material = Enum.Material.Neon
	mesh.Anchored = true
	mesh.CanCollide = false
	mesh.CanTouch = false
	mesh.CanQuery = false
	mesh.CastShadow = false
	mesh.Massless = true
	mesh.DoubleSided = true
	mesh.Transparency = 1
	return mesh
end

local function LoadMesh(key: string, name: string, size: Vector3, color: Color3): MeshPart
	local modelId = MODEL_IDS[key]
	local container = InsertService:LoadAsset(modelId)
	local meshPart = container:FindFirstChildWhichIsA("MeshPart", true)
	assert(meshPart, "无法解析 MeshPart 模型：" .. key .. " (" .. tostring(modelId) .. ")")
	local detached = meshPart:Clone()
	container:Destroy()
	return ConfigureMesh(detached, name, size, color)
end

local function BuildBurstCore(): Part
	local core = Instance.new("Part")
	core.Name = "BurstCore"
	core.Shape = Enum.PartType.Ball
	core.Size = Vector3.one * 0.4
	core.Material = Enum.Material.Neon
	core.Color = Color3.fromRGB(108, 241, 255)
	core.Transparency = 1
	core.Anchored = true
	core.CanCollide = false
	core.CanTouch = false
	core.CanQuery = false
	core.CastShadow = false
	core.Massless = true

	local att = Instance.new("Attachment")
	att.Name = "BurstAttach"
	att.Parent = core

	-- 1. 亮核层
	local flash = Instance.new("ParticleEmitter")
	flash.Name = "BurstFlash"
	flash.Texture = TEXTURES.vfx_flash_core
	flash.Color = ColorSequence.new(Color3.new(1, 1, 1), Color3.fromRGB(108, 241, 255))
	flash.Size = NumberSequence.new({
		NumberSequenceKeypoint.new(0, 0.8),
		NumberSequenceKeypoint.new(0.28, 7.6),
		NumberSequenceKeypoint.new(1, 0.1),
	})
	flash.Transparency = NumberSequence.new({
		NumberSequenceKeypoint.new(0, 0.05),
		NumberSequenceKeypoint.new(0.55, 0.3),
		NumberSequenceKeypoint.new(1, 1),
	})
	flash.LightEmission = 1
	flash.LightInfluence = 0
	flash.Rate = 0
	flash.Lifetime = NumberRange.new(0.14, 0.22)
	flash.Speed = NumberRange.new(0, 0)
	flash.RotSpeed = NumberRange.new(-160, 160)
	flash.Rotation = NumberRange.new(0, 360)
	flash.ZOffset = 0.8
	flash.Parent = att

	-- 2. 扩散主体 Flipbook 层
	local flipbook = Instance.new("ParticleEmitter")
	flipbook.Name = "BurstFlipbook"
	flipbook.Texture = TEXTURES.vfx_flipbook_burst_4x4
	flipbook.FlipbookLayout = Enum.ParticleFlipbookLayout.Grid4x4
	flipbook.FlipbookMode = Enum.ParticleFlipbookMode.OneShot
	flipbook.Color = ColorSequence.new({
		ColorSequenceKeypoint.new(0, Color3.fromRGB(235, 252, 255)),
		ColorSequenceKeypoint.new(0.45, Color3.fromRGB(108, 241, 255)),
		ColorSequenceKeypoint.new(1, Color3.fromRGB(187, 93, 255)),
	})
	flipbook.Size = NumberSequence.new({
		NumberSequenceKeypoint.new(0, 2.0),
		NumberSequenceKeypoint.new(0.55, 6.2),
		NumberSequenceKeypoint.new(1, 7.4),
	})
	flipbook.Transparency = NumberSequence.new({
		NumberSequenceKeypoint.new(0, 0.12),
		NumberSequenceKeypoint.new(0.7, 0.48),
		NumberSequenceKeypoint.new(1, 1),
	})
	flipbook.LightEmission = 0.9
	flipbook.LightInfluence = 0
	flipbook.Rate = 0
	flipbook.Lifetime = NumberRange.new(0.32, 0.46)
	flipbook.Speed = NumberRange.new(0.6, 2.0)
	flipbook.SpreadAngle = Vector2.new(180, 180)
	flipbook.Rotation = NumberRange.new(0, 360)
	flipbook.ZOffset = 0.5
	flipbook.Parent = att

	-- 3. 火星飞溅层
	local sparks = Instance.new("ParticleEmitter")
	sparks.Name = "BurstSparks"
	sparks.Texture = TEXTURES.vfx_sparks_shard
	sparks.Orientation = Enum.ParticleOrientation.VelocityParallel
	sparks.Color = ColorSequence.new(Color3.new(1, 1, 1), Color3.fromRGB(187, 93, 255))
	sparks.Size = NumberSequence.new({
		NumberSequenceKeypoint.new(0, 0.38),
		NumberSequenceKeypoint.new(0.4, 0.24),
		NumberSequenceKeypoint.new(1, 0.02),
	})
	sparks.Transparency = NumberSequence.new({
		NumberSequenceKeypoint.new(0, 0.05),
		NumberSequenceKeypoint.new(0.75, 0.35),
		NumberSequenceKeypoint.new(1, 1),
	})
	sparks.LightEmission = 1
	sparks.LightInfluence = 0
	sparks.Rate = 0
	sparks.Lifetime = NumberRange.new(0.35, 0.65)
	sparks.Speed = NumberRange.new(12, 26)
	sparks.Drag = 3.2
	sparks.Acceleration = Vector3.new(0, -14, 0)
	sparks.SpreadAngle = Vector2.new(180, 180)
	sparks.ZOffset = 0.3
	sparks.Parent = att

	-- 4. 暗部双生层（防止全局 Bloom 过曝糊屏）
	local darkSmoke = Instance.new("ParticleEmitter")
	darkSmoke.Name = "BurstDarkSmoke"
	darkSmoke.Texture = TEXTURES.vfx_flipbook_darksmoke_4x4
	darkSmoke.FlipbookLayout = Enum.ParticleFlipbookLayout.Grid4x4
	darkSmoke.FlipbookMode = Enum.ParticleFlipbookMode.OneShot
	darkSmoke.Color = ColorSequence.new(Color3.fromRGB(22, 12, 34), Color3.fromRGB(12, 8, 22))
	darkSmoke.Size = NumberSequence.new({
		NumberSequenceKeypoint.new(0, 2.2),
		NumberSequenceKeypoint.new(0.55, 5.2),
		NumberSequenceKeypoint.new(1, 6.8),
	})
	darkSmoke.Transparency = NumberSequence.new({
		NumberSequenceKeypoint.new(0, 0.55),
		NumberSequenceKeypoint.new(0.45, 0.32),
		NumberSequenceKeypoint.new(1, 1),
	})
	darkSmoke.LightEmission = 0
	darkSmoke.LightInfluence = 0.2
	darkSmoke.Rate = 0
	darkSmoke.Lifetime = NumberRange.new(0.42, 0.62)
	darkSmoke.Speed = NumberRange.new(2.2, 5.6)
	darkSmoke.Drag = 2.6
	darkSmoke.SpreadAngle = Vector2.new(180, 180)
	darkSmoke.Rotation = NumberRange.new(0, 360)
	darkSmoke.ZOffset = -0.3
	darkSmoke.Parent = att

	return core
end

local modelsRoot = ReplicatedStorage:WaitForChild("Models")
local effectsFolder = modelsRoot:WaitForChild("Effects")

local recording = ChangeHistoryService:TryBeginRecording("InstallSoulBoilVfx")

local existing = effectsFolder:FindFirstChild("SoulBoilVfx")
if existing then
	existing:Destroy()
end

local root = Instance.new("Folder")
root.Name = "SoulBoilVfx"
root:SetAttribute("BeamTexture", TEXTURES.claw_beam_energy)
root.Parent = effectsFolder

local phantomBody = LoadMesh("SoulPhantomMesh", "Body", Vector3.new(1.70, 2.80, 0.80), Color3.fromRGB(108, 241, 255))
phantomBody.Transparency = 0.35

local phantomModel = Instance.new("Model")
phantomModel.Name = "SoulPhantom"
phantomBody.Parent = phantomModel
phantomModel.PrimaryPart = phantomBody

-- 惊恐表情 Decal（正面挂接；运行时也允许按面朝玩家动态保持清晰）
local faceDecal = Instance.new("Decal")
faceDecal.Name = "FaceDecal"
faceDecal.Face = Enum.NormalId.Front
faceDecal.Texture = TEXTURES.panic_face
faceDecal.Transparency = 0.1
faceDecal.Parent = phantomBody

local faceDecalBack = Instance.new("Decal")
faceDecalBack.Name = "FaceDecalBack"
faceDecalBack.Face = Enum.NormalId.Back
faceDecalBack.Texture = TEXTURES.panic_face
faceDecalBack.Transparency = 0.1
faceDecalBack.Parent = phantomBody

local topAttach = Instance.new("Attachment")
topAttach.Name = "TopAttach"
topAttach.Position = Vector3.new(0, 1.0, 0)
topAttach.Parent = phantomBody

local botAttach = Instance.new("Attachment")
botAttach.Name = "BotAttach"
botAttach.Position = Vector3.new(0, -1.25, 0)
botAttach.Parent = phantomBody

local coreAttach = Instance.new("Attachment")
coreAttach.Name = "CoreAttach"
coreAttach.Position = Vector3.new(0, 0.1, 0)
coreAttach.Parent = phantomBody

local trail = Instance.new("Trail")
trail.Name = "SoulTrail"
trail.Attachment0 = topAttach
trail.Attachment1 = botAttach
trail.Lifetime = 0.36
trail.MinLength = 0.08
trail.LightEmission = 1
trail.LightInfluence = 0
trail.FaceCamera = true
trail.WidthScale = NumberSequence.new(1, 0.05)
trail.Color = ColorSequence.new(Color3.fromRGB(108, 241, 255), Color3.fromRGB(187, 93, 255))
trail.Transparency = NumberSequence.new({
	NumberSequenceKeypoint.new(0, 0.25),
	NumberSequenceKeypoint.new(0.6, 0.65),
	NumberSequenceKeypoint.new(1, 1),
})
trail.Enabled = false
trail.Parent = phantomBody

local spark = Instance.new("ParticleEmitter")
spark.Name = "SoulSpark"
spark.Texture = TEXTURES.vfx_sparks_shard
spark.Color = ColorSequence.new(Color3.new(1, 1, 1), Color3.fromRGB(108, 241, 255))
spark.Size = NumberSequence.new({
	NumberSequenceKeypoint.new(0, 0.22),
	NumberSequenceKeypoint.new(1, 0.02),
})
spark.Transparency = NumberSequence.new({
	NumberSequenceKeypoint.new(0, 0.15),
	NumberSequenceKeypoint.new(1, 1),
})
spark.LightEmission = 1
spark.LightInfluence = 0
spark.Rate = 0
spark.Lifetime = NumberRange.new(0.28, 0.5)
spark.Speed = NumberRange.new(1.5, 4.5)
spark.SpreadAngle = Vector2.new(180, 180)
spark.Parent = coreAttach

local light = Instance.new("PointLight")
light.Name = "SoulLight"
light.Color = Color3.fromRGB(108, 241, 255)
light.Range = 9
light.Brightness = 0
light.Shadows = false
light.Enabled = false
light.Parent = phantomBody

phantomModel.Parent = root

local vortexColumn = LoadMesh("SoulVortexColumnMesh", "SoulVortexColumn", Vector3.new(5.6, 11.0, 5.6), Color3.fromRGB(187, 93, 255))
vortexColumn.Parent = root

local shockRing = LoadMesh("SoulRuneShockRingMesh", "SoulRuneShockRing", Vector3.new(4.8, 0.45, 4.8), Color3.fromRGB(108, 241, 255))
shockRing.Parent = root

local burstCore = BuildBurstCore()
burstCore.Parent = root

if recording then
	ChangeHistoryService:FinishRecording(recording, Enum.FinishRecordingOperation.Commit)
end

print("SoulBoilVfx installed!")
print("SoulPhantomMesh MeshId = " .. phantomBody.MeshId)
print("SoulVortexColumnMesh MeshId = " .. vortexColumn.MeshId)
print("SoulRuneShockRingMesh MeshId = " .. shockRing.MeshId)
