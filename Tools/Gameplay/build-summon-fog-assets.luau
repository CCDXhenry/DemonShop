-- 在游戏场景 Studio Edit 模式装配 ReplicatedStorage.Models.Effects 召唤雾效 3D 模板与雾幕模板，并修复一楼 FloorFog 贴图
--!strict
local ChangeHistoryService = game:GetService("ChangeHistoryService")
local InsertService = game:GetService("InsertService")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")

assert(not RunService:IsRunning(), "SummonFog 模板只能在 Edit 模式安装")
assert(game.PlaceId == 91202462830255, "请在游戏场景（PlaceId 91202462830255）执行本脚本")

local DECAL_IDS = {
	beamTex = 71929804024337,
	vortexTex = 70729591450555,
}

local MESH_SPECS = {
	{
		name = "SummonFogSkirt",
		modelId = 111166229971471,
		texKey = "beamTex",
		baseYOffset = 1.28,
	},
	{
		name = "SummonFogVortexOuter",
		modelId = 136279740231352,
		texKey = "vortexTex",
		baseYOffset = 3.84,
	},
	{
		name = "SummonFogVortexInner",
		modelId = 106242594461925,
		texKey = "vortexTex",
		baseYOffset = 4.68,
	},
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

local function ResolveDecalTexture(decalId: number, label: string): string
	local container = InsertService:LoadAsset(decalId)
	local decal = container:FindFirstChildWhichIsA("Decal", true)
	assert(decal and decal.Texture ~= "", "无法解析 Decal 贴图: " .. label .. " (" .. tostring(decalId) .. ")")
	local tex = decal.Texture
	container:Destroy()
	return tex
end

local function LoadMeshPart(modelId: number, name: string): MeshPart
	local container = InsertService:LoadAsset(modelId)
	local mp = container:FindFirstChildWhichIsA("MeshPart", true)
	assert(mp, "无法解析 MeshPart: " .. name .. " (" .. tostring(modelId) .. ")")
	local detached = mp:Clone()
	detached.Name = name
	detached.DoubleSided = true
	detached.Material = Enum.Material.SmoothPlastic
	detached.Color = Color3.new(1, 1, 1)
	detached.Transparency = 0
	detached.Size = detached.Size * FBX_TO_STUDS_SCALE
	detached.PivotOffset = CFrame.new(detached.PivotOffset.Position * FBX_TO_STUDS_SCALE)
	ConfigureVfxPart(detached)
	container:Destroy()
	return detached
end

local modelsRoot = ReplicatedStorage:WaitForChild("Models")
local effectsFolder = modelsRoot:WaitForChild("Effects")

local textures: { [string]: string } = {}
for key, decalId in DECAL_IDS do
	textures[key] = ResolveDecalTexture(decalId, key)
	print("TEX_" .. key .. "=" .. textures[key])
end

-- 1. 装配 SummonFogOriginRig
local oldRig = effectsFolder:FindFirstChild("SummonFogOriginRig")
if oldRig then
	oldRig:Destroy()
end

local rigModel = Instance.new("Model")
rigModel.Name = "SummonFogOriginRig"
rigModel:SetAttribute("VfxStyle", "SummonFogOriginRig")

local rootPart = Instance.new("Part")
rootPart.Name = "RootPart"
rootPart.Size = Vector3.new(1, 1, 1)
rootPart.Transparency = 1
rootPart.CFrame = CFrame.identity
ConfigureVfxPart(rootPart)
rootPart.Parent = rigModel
rigModel.PrimaryPart = rootPart

local saColorWritable = false
for _, spec in MESH_SPECS do
	local mp = LoadMeshPart(spec.modelId, spec.name)
	mp.CFrame = CFrame.new(0, spec.baseYOffset, 0)
	mp:SetAttribute("BaseSize", mp.Size)
	mp:SetAttribute("BaseYOffset", spec.baseYOffset)

	local sa = Instance.new("SurfaceAppearance")
	sa.Name = "FogSurface"
	sa.ColorMap = textures[spec.texKey]
	sa.AlphaMode = Enum.AlphaMode.Transparency
	local ok = pcall(function()
		sa.Color = Color3.fromRGB(168, 26, 36)
		sa.Color = Color3.new(1, 1, 1)
	end)
	saColorWritable = ok
	sa.Parent = mp

	mp.Parent = rigModel
	print(string.format("MESH_%s=%s size=(%.2f,%.2f,%.2f)", spec.name, mp.MeshId, mp.Size.X, mp.Size.Y, mp.Size.Z))
end
print("SA_COLOR_WRITABLE=" .. tostring(saColorWritable))

rigModel.Parent = effectsFolder

-- 2. 装配 SummonFogBeamTemplate
local oldBeamTpl = effectsFolder:FindFirstChild("SummonFogBeamTemplate")
if oldBeamTpl then
	oldBeamTpl:Destroy()
end

local beamHolder = Instance.new("Part")
beamHolder.Name = "SummonFogBeamTemplate"
beamHolder.Size = Vector3.new(1, 1, 1)
beamHolder.Transparency = 1
ConfigureVfxPart(beamHolder)

local beam = Instance.new("Beam")
beam.Name = "FogBeam"
beam.Texture = textures.beamTex
beam.TextureMode = Enum.TextureMode.Wrap
beam.TextureLength = 18
beam.TextureSpeed = 0.065
beam.FaceCamera = false
beam.LightEmission = 0.22
beam.LightInfluence = 0.25
beam.ZOffset = -1.5
beam.Segments = 4
beam.Enabled = false
beam.Parent = beamHolder

beamHolder.Parent = effectsFolder

-- 3. 顺带修复一楼 FogOverlayEmitter 默认粉尘贴图
local fogEmitter = effectsFolder:FindFirstChild("FogOverlayEmitter")
local floorFogFixed = false
if fogEmitter then
	local floorFog = fogEmitter:FindFirstChild("FloorFog")
	if floorFog and floorFog:IsA("ParticleEmitter") then
		floorFog.Texture = textures.beamTex
		floorFogFixed = true
	end
end
print("FLOOR_FOG_FIXED=" .. tostring(floorFogFixed))

ChangeHistoryService:SetWaypoint("BuildSummonFogAssets")
print("INSTALLED_RIG=" .. rigModel:GetFullName())
print("INSTALLED_BEAM=" .. beamHolder:GetFullName())
