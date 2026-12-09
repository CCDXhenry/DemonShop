-- 将 ReplicatedStorage.Models.Effects.MonsterB_AbyssalRift 深渊召唤模板同步写入 Assets/Models/GameModels.rbxm
--!strict
local fs = require("@lune/fs")
local roblox = require("@lune/roblox")

local Instance = roblox.Instance
local CFrame = roblox.CFrame
local Vector3 = roblox.Vector3
local Color3 = roblox.Color3
local ColorSequence = roblox.ColorSequence
local NumberSequence = roblox.NumberSequence
local NumberSequenceKeypoint = roblox.NumberSequenceKeypoint
local NumberRange = roblox.NumberRange
local Vector2 = roblox.Vector2
local Enum = roblox.Enum

local MESH_IDS = {
	AbyssRiftCore = "rbxassetid://132371362190127",
	AbyssRiftRim = "rbxassetid://84796709570583",
	AbyssTentacle = "rbxassetid://132263170251916",
	AbyssChainArc = "rbxassetid://114707571583761",
	AbyssShockwaveRing = "rbxassetid://94574526988702",
}

local MESH_SIZES = {
	AbyssRiftCore = Vector3.new(8.131608, 0.269978, 7.007991),
	AbyssRiftRim = Vector3.new(9.69, 0.31, 8.73),
	AbyssTentacle = Vector3.new(1.247622, 4.732711, 1.792641),
	AbyssChainArc = Vector3.new(0.89, 2.75, 4.53),
	AbyssShockwaveRing = Vector3.new(8.68, 1.10, 8.54),
}

local TEXTURES = {
	abyss_mist_flipbook_4x4 = "rbxassetid://118196817080686",
	abyss_rift_crack = "rbxassetid://102758284634843",
	abyss_crimson_vein = "rbxassetid://84798362550985",
	abyss_collapse_ring = "rbxassetid://117558591600214",
}

local function ConfigureVfxPart(part: any)
	part.Anchored = true
	part.CanCollide = false
	part.CanTouch = false
	part.CanQuery = false
	part.CastShadow = false
	part.Massless = true
end

local function MakeMesh(meshKey: string, name: string, material: any, color: any, transparency: number, textureId: string, localCf: any): any
	local mp = Instance.new("MeshPart")
	mp.Name = name
	mp.MeshId = MESH_IDS[meshKey]
	mp.Size = MESH_SIZES[meshKey]
	mp.Material = material
	mp.Color = color
	mp.Transparency = transparency
	mp.TextureID = textureId
	mp.DoubleSided = true
	mp.CFrame = localCf
	ConfigureVfxPart(mp)
	mp:SetAttribute("BaseSize", mp.Size)
	mp:SetAttribute("LocalCFrame", localCf)
	return mp
end

local function BuildAbyssalRiftModel(): any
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

	local riftCore = MakeMesh(
		"AbyssRiftCore",
		"RiftCore",
		Enum.Material.SmoothPlastic,
		Color3.fromRGB(6, 4, 8),
		0,
		"",
		CFrame.new(0, MESH_SIZES.AbyssRiftCore.Y * 0.5, 0)
	)
	riftCore.Reflectance = 0
	riftCore.Parent = rootModel

	local riftRim = MakeMesh(
		"AbyssRiftRim",
		"RiftRim",
		Enum.Material.Neon,
		Color3.fromRGB(92, 5, 12),
		0.28,
		"",
		CFrame.new(0, MESH_SIZES.AbyssRiftRim.Y * 0.5 + 0.04, 0)
	)
	riftRim.Parent = rootModel

	local tentaclesFolder = Instance.new("Folder")
	tentaclesFolder.Name = "Tentacles"
	tentaclesFolder.Parent = rootModel
	for i = 1, 4 do
		local angle = math.rad((i - 1) * 90 + 22)
		local radius = 3.65
		local pos = Vector3.new(math.cos(angle) * radius, 0, math.sin(angle) * radius)
		local lookOut = CFrame.lookAt(pos, pos + Vector3.new(math.cos(angle), 0, math.sin(angle)))
		local baseCf = lookOut * CFrame.Angles(math.rad(-14), 0, 0) * CFrame.new(0, MESH_SIZES.AbyssTentacle.Y * 0.48, 0)
		local tPart = MakeMesh(
			"AbyssTentacle",
			"Tentacle_" .. tostring(i),
			Enum.Material.SmoothPlastic,
			Color3.fromRGB(14, 10, 16),
			0.05,
			"",
			baseCf
		)
		tPart:SetAttribute("BaseAngleRad", angle)
		tPart:SetAttribute("BaseRadius", radius)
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
		local baseCf = lookIn * CFrame.new(0, MESH_SIZES.AbyssChainArc.Y * 0.45, -MESH_SIZES.AbyssChainArc.Z * 0.4)
		local cPart = MakeMesh(
			"AbyssChainArc",
			"Chain_" .. tostring(i),
			Enum.Material.Metal,
			Color3.fromRGB(18, 14, 20),
			0.1,
			"",
			baseCf
		)
		cPart:SetAttribute("BaseAngleRad", angle)
		cPart:SetAttribute("BaseRadius", radius)
		cPart.Parent = chainsFolder
	end

	local shockwaveRing = MakeMesh(
		"AbyssShockwaveRing",
		"ShockwaveRing",
		Enum.Material.Neon,
		Color3.fromRGB(120, 8, 16),
		1,
		"",
		CFrame.new(0, MESH_SIZES.AbyssShockwaveRing.Y * 0.5, 0)
	)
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
	viscousMist.Texture = TEXTURES.abyss_mist_flipbook_4x4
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
	collapseVortex.Texture = TEXTURES.abyss_collapse_ring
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
	riftBurstWave.Texture = TEXTURES.abyss_rift_crack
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
	abyssDebris.Texture = TEXTURES.abyss_crimson_vein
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

	return rootModel
end

local path = "Assets/Models/GameModels.rbxm"
local roots = roblox.deserializeModel(fs.readFile(path))
assert(#roots == 1 and roots[1].Name == "Models", "GameModels.rbxm must contain one Models root")
local eff = roots[1]:FindFirstChild("Effects")
assert(eff, "Missing Effects folder in GameModels.rbxm")

local prior = eff:FindFirstChild("MonsterB_AbyssalRift")
if prior then
	prior:Destroy()
end
BuildAbyssalRiftModel().Parent = eff

local chars = roots[1]:FindFirstChild("Characters")
local monsterB = if chars then chars:FindFirstChild("MonsterB_Ritual") else nil
if monsterB then
	local mSounds = monsterB:FindFirstChild("Sounds")
	if not mSounds then
		mSounds = Instance.new("Folder")
		mSounds.Name = "Sounds"
		mSounds.Parent = monsterB
	end
	local roar = mSounds:FindFirstChild("SummonRoar")
	if not roar then
		roar = Instance.new("Sound")
		roar.Name = "SummonRoar"
		roar.Looped = false
		roar.Volume = 0.65
		roar.RollOffMinDistance = 6
		roar.RollOffMaxDistance = 75
		roar.Parent = mSounds
	end
	roar.SoundId = "rbxassetid://94198862616096"

	local ritualCues = {
		{ name = "RitualGrowl", assetId = "106476983817071" },
		{ name = "RitualStruggle", assetId = "135102207996784" },
		{ name = "RitualHiss", assetId = "136940313511367" },
	}
	for _, item in ritualCues do
		local cueSound = mSounds:FindFirstChild(item.name)
		if not cueSound then
			cueSound = Instance.new("Sound")
			cueSound.Name = item.name
			cueSound.Looped = false
			cueSound.Volume = 0.62
			cueSound.RollOffMinDistance = 6
			cueSound.RollOffMaxDistance = 68
			cueSound.Parent = mSounds
		end
		cueSound.SoundId = "rbxassetid://" .. item.assetId
	end
end

fs.writeFile(path, roblox.serializeModel(roots))
print("Synced Effects.MonsterB_AbyssalRift & MonsterB_Ritual.Sounds.SummonRoar into " .. path)
