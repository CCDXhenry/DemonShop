-- 在 Studio Edit 模式组装并安装 ReplicatedStorage.Models.Effects.MonsterB_AbyssalRift 深渊召唤特效模板
--!strict
local ChangeHistoryService = game:GetService("ChangeHistoryService")
local InsertService = game:GetService("InsertService")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")

assert(not RunService:IsRunning(), "怪物 B 深渊召唤模板只能在 Edit 模式安装")
assert(game.PlaceId == 110812537538556, "请选择 DemonShop 的 Studio Place")

local MODEL_IDS = {
	AbyssRiftCore = 109267135183885,
	AbyssRiftRim = 92097619640346,
	AbyssTentacle = 129080068092772,
	AbyssChainArc = 124936671309821,
	AbyssShockwaveRing = 129485404194442,
}

local DECAL_IDS = {
	abyss_mist_flipbook_4x4 = 103262058377550,
	abyss_rift_crack = 92588658652010,
	abyss_crimson_vein = 77135556122958,
	abyss_collapse_ring = 105440402680355,
}

local FBX_TO_STUDS_SCALE = 0.01

local function ConfigureVfxPart(part: BasePart): ()
	part.Anchored = true
	part.CanCollide = false
	part.CanTouch = false
	part.CanQuery = false
	part.CastShadow = false
	part.Massless = true
end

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
		detached.DoubleSided = true
		-- Blender FBX 默认以厘米导出，按 0.01 还原为真实 studs 比例
		detached.Size = detached.Size * FBX_TO_STUDS_SCALE
		detached.PivotOffset = CFrame.new(detached.PivotOffset.Position * FBX_TO_STUDS_SCALE)
		ConfigureVfxPart(detached)
		container:Destroy()
		out[key] = detached
	end
	return out
end

local modelsRoot = ReplicatedStorage:WaitForChild("Models")
local effectsFolder = modelsRoot:WaitForChild("Effects")

local textures = LoadTextureMap()
local meshes = LoadMeshTemplates()

local existing = effectsFolder:FindFirstChild("MonsterB_AbyssalRift")
if existing then
	existing:Destroy()
end

local rootModel = Instance.new("Model")
rootModel.Name = "MonsterB_AbyssalRift"
rootModel:SetAttribute("VfxStyle", "AbyssalRift")
rootModel:SetAttribute("BaseSpan", 15.0)

local rootPart = Instance.new("Part")
rootPart.Name = "RootPart"
rootPart.Size = Vector3.new(0.2, 0.2, 0.2)
rootPart.CFrame = CFrame.new(0, 0, 0)
rootPart.Transparency = 1
ConfigureVfxPart(rootPart)
rootPart.Parent = rootModel
rootModel.PrimaryPart = rootPart

local riftCore = meshes.AbyssRiftCore:Clone()
riftCore.Name = "RiftCore"
riftCore.Material = Enum.Material.SmoothPlastic
riftCore.Color = Color3.fromRGB(6, 4, 8)
riftCore.Reflectance = 0
riftCore.Transparency = 0
riftCore.CFrame = CFrame.new(0, riftCore.Size.Y * 0.5, 0)
riftCore:SetAttribute("BaseSize", riftCore.Size)
riftCore:SetAttribute("LocalCFrame", riftCore.CFrame)
riftCore.Parent = rootModel

local riftRim = meshes.AbyssRiftRim:Clone()
riftRim.Name = "RiftRim"
riftRim.Material = Enum.Material.Neon
riftRim.Color = Color3.fromRGB(92, 5, 12)
riftRim.TextureID = ""
riftRim.Transparency = 0.28
riftRim.CFrame = CFrame.new(0, riftRim.Size.Y * 0.5 + 0.04, 0)
riftRim:SetAttribute("BaseSize", riftRim.Size)
riftRim:SetAttribute("LocalCFrame", riftRim.CFrame)
riftRim.Parent = rootModel

local tentaclesFolder = Instance.new("Folder")
tentaclesFolder.Name = "Tentacles"
tentaclesFolder.Parent = rootModel

for i = 1, 4 do
	local angle = math.rad((i - 1) * 90 + 22)
	local radius = 3.65
	local pos = Vector3.new(math.cos(angle) * radius, 0, math.sin(angle) * radius)
	local lookOut = CFrame.lookAt(pos, pos + Vector3.new(math.cos(angle), 0, math.sin(angle)))
	local tPart = meshes.AbyssTentacle:Clone()
	tPart.Name = "Tentacle_" .. tostring(i)
	tPart.Material = Enum.Material.SmoothPlastic
	tPart.Color = Color3.fromRGB(14, 10, 16)
	tPart.Transparency = 0.05
	tPart:SetAttribute("BaseAngleRad", angle)
	tPart:SetAttribute("BaseRadius", radius)
	local baseCf = lookOut * CFrame.Angles(math.rad(-14), 0, 0) * CFrame.new(0, tPart.Size.Y * 0.48, 0)
	tPart.CFrame = baseCf
	tPart:SetAttribute("BaseSize", tPart.Size)
	tPart:SetAttribute("LocalCFrame", baseCf)
	tPart.Parent = tentaclesFolder
end

local chainsFolder = Instance.new("Folder")
chainsFolder.Name = "Chains"
chainsFolder.Parent = rootModel

for i = 1, 4 do
	local angle = math.rad((i - 1) * 90 + 67)
	local radius = 4.35
	local pos = Vector3.new(math.cos(angle) * radius, 0, math.sin(angle) * radius)
	local lookIn = CFrame.lookAt(pos, Vector3.new(0, pos.Y, 0))
	local cPart = meshes.AbyssChainArc:Clone()
	cPart.Name = "Chain_" .. tostring(i)
	cPart.Material = Enum.Material.Metal
	cPart.Color = Color3.fromRGB(18, 14, 20)
	cPart.Transparency = 0.1
	cPart:SetAttribute("BaseAngleRad", angle)
	cPart:SetAttribute("BaseRadius", radius)
	local baseCf = lookIn * CFrame.new(0, cPart.Size.Y * 0.45, -cPart.Size.Z * 0.4)
	cPart.CFrame = baseCf
	cPart:SetAttribute("BaseSize", cPart.Size)
	cPart:SetAttribute("LocalCFrame", baseCf)
	cPart.Parent = chainsFolder
end

local shockwaveRing = meshes.AbyssShockwaveRing:Clone()
shockwaveRing.Name = "ShockwaveRing"
shockwaveRing.Material = Enum.Material.Neon
shockwaveRing.Color = Color3.fromRGB(120, 8, 16)
shockwaveRing.TextureID = ""
shockwaveRing.Transparency = 1
shockwaveRing.CFrame = CFrame.new(0, shockwaveRing.Size.Y * 0.5, 0)
shockwaveRing:SetAttribute("BaseSize", shockwaveRing.Size)
shockwaveRing:SetAttribute("LocalCFrame", shockwaveRing.CFrame)
shockwaveRing.Parent = rootModel

local emitterPart = Instance.new("Part")
emitterPart.Name = "VfxEmitterPart"
emitterPart.Size = Vector3.new(6.8, 0.3, 6.8)
emitterPart.CFrame = CFrame.new(0, 0.25, 0)
emitterPart.Transparency = 1
ConfigureVfxPart(emitterPart)
emitterPart.Parent = rootModel

local viscousMist = Instance.new("ParticleEmitter")
viscousMist.Name = "ViscousMist"
viscousMist.Texture = textures.abyss_mist_flipbook_4x4
viscousMist.FlipbookLayout = Enum.ParticleFlipbookLayout.Grid4x4
viscousMist.FlipbookMode = Enum.ParticleFlipbookMode.OneShot
viscousMist.Color = ColorSequence.new(Color3.fromRGB(10, 6, 12), Color3.fromRGB(36, 8, 14))
viscousMist.Size = NumberSequence.new({
	NumberSequenceKeypoint.new(0, 2.2),
	NumberSequenceKeypoint.new(0.45, 4.2),
	NumberSequenceKeypoint.new(1, 5.8),
})
viscousMist.Transparency = NumberSequence.new({
	NumberSequenceKeypoint.new(0, 0.85),
	NumberSequenceKeypoint.new(0.25, 0.28),
	NumberSequenceKeypoint.new(0.75, 0.48),
	NumberSequenceKeypoint.new(1, 1),
})
viscousMist.LightEmission = 0
viscousMist.LightInfluence = 0.15
viscousMist.Rate = 0
viscousMist.Lifetime = NumberRange.new(1.1, 1.8)
viscousMist.Speed = NumberRange.new(0.8, 2.6)
viscousMist.SpreadAngle = Vector2.new(85, 85)
viscousMist.RotSpeed = NumberRange.new(-35, 35)
viscousMist.Drag = 2.2
viscousMist.ZOffset = 0.2
viscousMist.Parent = emitterPart

local collapseVortex = Instance.new("ParticleEmitter")
collapseVortex.Name = "CollapseVortex"
collapseVortex.Texture = textures.abyss_collapse_ring
collapseVortex.Color = ColorSequence.new(Color3.fromRGB(220, 22, 34), Color3.fromRGB(16, 4, 10))
collapseVortex.Size = NumberSequence.new({
	NumberSequenceKeypoint.new(0, 9.5),
	NumberSequenceKeypoint.new(0.65, 3.2),
	NumberSequenceKeypoint.new(1, 0.2),
})
collapseVortex.Transparency = NumberSequence.new({
	NumberSequenceKeypoint.new(0, 0.75),
	NumberSequenceKeypoint.new(0.35, 0.15),
	NumberSequenceKeypoint.new(1, 1),
})
collapseVortex.Orientation = Enum.ParticleOrientation.FacingCamera
collapseVortex.LightEmission = 0.85
collapseVortex.LightInfluence = 0
collapseVortex.Rate = 0
collapseVortex.Lifetime = NumberRange.new(0.22, 0.30)
collapseVortex.Speed = NumberRange.new(0, 0.4)
collapseVortex.RotSpeed = NumberRange.new(260, 420)
collapseVortex.ZOffset = 0.8
collapseVortex.Parent = emitterPart

local riftBurstWave = Instance.new("ParticleEmitter")
riftBurstWave.Name = "RiftBurstWave"
riftBurstWave.Texture = textures.abyss_rift_crack
riftBurstWave.Color = ColorSequence.new(Color3.fromRGB(235, 28, 38), Color3.fromRGB(12, 4, 8))
riftBurstWave.Size = NumberSequence.new({
	NumberSequenceKeypoint.new(0, 2.5),
	NumberSequenceKeypoint.new(0.4, 8.8),
	NumberSequenceKeypoint.new(1, 13.5),
})
riftBurstWave.Transparency = NumberSequence.new({
	NumberSequenceKeypoint.new(0, 0.08),
	NumberSequenceKeypoint.new(0.55, 0.35),
	NumberSequenceKeypoint.new(1, 1),
})
riftBurstWave.LightEmission = 0.75
riftBurstWave.LightInfluence = 0
riftBurstWave.Rate = 0
riftBurstWave.Lifetime = NumberRange.new(0.35, 0.55)
riftBurstWave.Speed = NumberRange.new(0.5, 2.0)
riftBurstWave.RotSpeed = NumberRange.new(-90, 90)
riftBurstWave.ZOffset = 0.6
riftBurstWave.Parent = emitterPart

local abyssDebris = Instance.new("ParticleEmitter")
abyssDebris.Name = "AbyssDebris"
abyssDebris.Texture = textures.abyss_crimson_vein
abyssDebris.Orientation = Enum.ParticleOrientation.VelocityParallel
abyssDebris.Color = ColorSequence.new(Color3.fromRGB(220, 24, 34), Color3.fromRGB(14, 6, 12))
abyssDebris.Size = NumberSequence.new({
	NumberSequenceKeypoint.new(0, 0.85),
	NumberSequenceKeypoint.new(0.5, 0.55),
	NumberSequenceKeypoint.new(1, 0),
})
abyssDebris.Transparency = NumberSequence.new({
	NumberSequenceKeypoint.new(0, 0.05),
	NumberSequenceKeypoint.new(0.7, 0.35),
	NumberSequenceKeypoint.new(1, 1),
})
abyssDebris.LightEmission = 0.8
abyssDebris.LightInfluence = 0
abyssDebris.Rate = 0
abyssDebris.Lifetime = NumberRange.new(0.42, 0.78)
abyssDebris.Speed = NumberRange.new(14, 28)
abyssDebris.Acceleration = Vector3.new(0, -24, 0)
abyssDebris.Drag = 2.5
abyssDebris.SpreadAngle = Vector2.new(62, 62)
abyssDebris.Parent = emitterPart

local abyssLight = Instance.new("PointLight")
abyssLight.Name = "AbyssLight"
abyssLight.Color = Color3.fromRGB(185, 16, 26)
abyssLight.Range = 18
abyssLight.Brightness = 0
abyssLight.Shadows = false
abyssLight.Parent = emitterPart

rootModel:PivotTo(CFrame.new(0, 0, 0))
rootModel.Parent = effectsFolder
ChangeHistoryService:SetWaypoint("BuildMonsterBAbyssalRift")

print("=== RESOLVED MESH IDS ===")
for k, m in meshes do
	print(string.format("%s=%s size=(%.2f,%.2f,%.2f)", k, m.MeshId, m.Size.X, m.Size.Y, m.Size.Z))
end
print("=== RESOLVED TEXTURES ===")
for k, tex in textures do
	print(k .. "=" .. tex)
end
print("INSTALLED=" .. rootModel:GetFullName())
