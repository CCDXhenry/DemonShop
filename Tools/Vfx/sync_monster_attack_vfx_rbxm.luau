-- 将升级后的怪物 AttackTelegraph 与 Effects.MonsterAttackVfx 同步写入 Assets/Models/GameModels.rbxm
--!strict
local fs = require("@lune/fs")
local roblox = require("@lune/roblox")

local Instance = roblox.Instance
local CFrame = roblox.CFrame
local Vector3 = roblox.Vector3
local Color3 = roblox.Color3
local ColorSequence = roblox.ColorSequence
local ColorSequenceKeypoint = roblox.ColorSequenceKeypoint
local NumberSequence = roblox.NumberSequence
local NumberSequenceKeypoint = roblox.NumberSequenceKeypoint
local NumberRange = roblox.NumberRange
local Vector2 = roblox.Vector2
local Enum = roblox.Enum

local TEXTURES = {
	claw_beam_energy = "rbxassetid://83975063955469",
	claw_trail_slash = "rbxassetid://104029805309175",
	dark_smoke_trail = "rbxassetid://132977555877780",
	vfx_flash_core = "rbxassetid://79325085498109",
	vfx_sparks_shard = "rbxassetid://123934621416416",
	vfx_flipbook_burst_4x4 = "rbxassetid://107487494551690",
	vfx_flipbook_darksmoke_4x4 = "rbxassetid://139738951664564",
}

local MESH_IDS = {
	VfxSlashCrescent = "rbxassetid://90746245333025",
	VfxClawTear = "rbxassetid://120439302530305",
	VfxShockRing = "rbxassetid://122202599784291",
	VfxVoidRift = "rbxassetid://104877350685535",
}

local THEMES = {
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

local function MakeBeam(arm: any, name: string, start: any, finish: any, width0: number, width1: number, texture: string, colorSeq: any, lightEmission: number, speed: number)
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

local function ClearTipVfx(tip: any)
	for _, child in tip:GetChildren() do
		if child.Name == "AttackChargeCore"
			or child.Name == "AttackInhaleSmoke"
			or child.Name == "AttackSwingBurst"
			or child.Name == "AttackEmber"
			or child.Name == "AttackLight"
		then
			child:Destroy()
		end
	end
end

local function InstallTipEmitters(tip: any, theme: any, scaleMul: number)
	ClearTipVfx(tip)

	local core = Instance.new("ParticleEmitter")
	core.Name = "AttackChargeCore"
	core.Texture = TEXTURES.vfx_flash_core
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
	inhale.Texture = TEXTURES.vfx_flipbook_darksmoke_4x4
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
	swingBurst.Texture = TEXTURES.vfx_sparks_shard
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
	ember.Texture = TEXTURES.vfx_sparks_shard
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

local function UpgradeExistingTelegraph(model: any, theme: any, scaleMul: number)
	local telegraph = model:FindFirstChild("AttackTelegraph")
	assert(telegraph, "Missing AttackTelegraph in " .. model.Name)
	for _, arm in telegraph:GetChildren() do
		local oldF = arm:FindFirstChild("ForearmLight")
		local oldC = arm:FindFirstChild("ClawLight")
		local oldT = arm:FindFirstChild("SwingTrail")
		assert(oldF and oldC and oldT, "Incomplete arm in " .. model.Name .. "." .. arm.Name)
		local elbow = oldF.Attachment0
		local wrist = oldF.Attachment1
		local tip = oldT.Attachment0
		local edge = oldT.Attachment1
		oldF:Destroy()
		oldC:Destroy()
		oldT:Destroy()
		local oldDark = arm:FindFirstChild("DarkTrail")
		if oldDark then
			oldDark:Destroy()
		end

		MakeBeam(arm, "ForearmLight", elbow, wrist, theme.beamWidth, theme.beamWidth * 0.62, TEXTURES.claw_beam_energy, ColorSequence.new(theme.secondaryColor, theme.primaryColor), 0.85, 2.8)
		MakeBeam(arm, "ClawLight", wrist, tip, theme.beamWidth * 0.72, theme.beamWidth * 0.42, TEXTURES.claw_beam_energy, ColorSequence.new(theme.primaryColor, theme.coreColor), 1.0, 4.2)

		local trail = Instance.new("Trail")
		trail.Name = "SwingTrail"
		trail.Attachment0 = tip
		trail.Attachment1 = edge
		trail.FaceCamera = true
		trail.Texture = TEXTURES.claw_trail_slash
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
		darkTrail.Texture = TEXTURES.dark_smoke_trail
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

		InstallTipEmitters(tip, theme, scaleMul)
	end
end

local function MakeEffectRoot(name: string): any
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

local function ConfigurePoolMesh(parent: any, meshKey: string, name: string, size: any, localCf: any, color: any, material: any, baseTrans: number, textureId: string)
	local mp = Instance.new("MeshPart")
	mp.Name = name
	mp.MeshId = MESH_IDS[meshKey]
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
end

local function BuildSlashTemplate(kindKey: string, theme: any): any
	local root = MakeEffectRoot("SlashArc_" .. kindKey)
	ConfigurePoolMesh(root, "VfxSlashCrescent", "MainSlash", theme.slashSize, CFrame.new(0, 0, -1.6), theme.primaryColor, Enum.Material.Neon, 0.14, TEXTURES.claw_beam_energy)
	ConfigurePoolMesh(root, "VfxSlashCrescent", "DarkTwinSlash", theme.slashSize * Vector3.new(1.12, 1.35, 1.12), CFrame.new(0, -0.05, -1.45), theme.darkColor, Enum.Material.SmoothPlastic, 0.36, "")
	if theme.crossClaw then
		ConfigurePoolMesh(root, "VfxClawTear", "ClawTearA", theme.clawSize, CFrame.new(0, 0, -1.7) * CFrame.Angles(0, 0, math.rad(22)), theme.coreColor, Enum.Material.Neon, 0.08, TEXTURES.claw_trail_slash)
		ConfigurePoolMesh(root, "VfxClawTear", "ClawTearB", theme.clawSize * 0.94, CFrame.new(0, 0.1, -1.8) * CFrame.Angles(0, 0, math.rad(-24)), theme.secondaryColor, Enum.Material.Neon, 0.12, TEXTURES.claw_trail_slash)
	else
		ConfigurePoolMesh(root, "VfxClawTear", "ClawTear", theme.clawSize, CFrame.new(0, 0, -1.7) * CFrame.Angles(0, 0, math.rad(12)), theme.coreColor, Enum.Material.Neon, 0.12, TEXTURES.claw_trail_slash)
	end
	if theme.hasVoidRift then
		ConfigurePoolMesh(root, "VfxVoidRift", "VoidRift", Vector3.new(6.8, 0.9, 6.8), CFrame.new(0, -0.1, -1.8), theme.secondaryColor, Enum.Material.Neon, 0.22, TEXTURES.claw_beam_energy)
	end

	local att = Instance.new("Attachment")
	att.Name = "SlashAttach"
	att.Position = Vector3.new(0, 0, -2.4)
	att.Parent = root

	local sparks = Instance.new("ParticleEmitter")
	sparks.Name = "SlashSparks"
	sparks.Texture = TEXTURES.vfx_sparks_shard
	sparks.Orientation = Enum.ParticleOrientation.VelocityParallel
	sparks.Color = ColorSequence.new(theme.coreColor, theme.primaryColor)
	sparks.Size = NumberSequence.new({ NumberSequenceKeypoint.new(0, 0.52), NumberSequenceKeypoint.new(0.4, 0.34), NumberSequenceKeypoint.new(1, 0) })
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
	darkSmoke.Texture = TEXTURES.vfx_flipbook_darksmoke_4x4
	darkSmoke.FlipbookLayout = Enum.ParticleFlipbookLayout.Grid4x4
	darkSmoke.FlipbookMode = Enum.ParticleFlipbookMode.OneShot
	darkSmoke.Color = ColorSequence.new(theme.darkColor)
	darkSmoke.Size = NumberSequence.new({ NumberSequenceKeypoint.new(0, 1.4), NumberSequenceKeypoint.new(0.5, 2.4), NumberSequenceKeypoint.new(1, 3.0) })
	darkSmoke.Transparency = NumberSequence.new({ NumberSequenceKeypoint.new(0, 0.55), NumberSequenceKeypoint.new(0.4, 0.35), NumberSequenceKeypoint.new(1, 1) })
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

local function BuildImpactTemplate(kindKey: string, theme: any): any
	local root = MakeEffectRoot("ImpactBurst_" .. kindKey)
	ConfigurePoolMesh(root, "VfxShockRing", "ShockRing", theme.ringSize, CFrame.new(0, 0, 0), theme.primaryColor, Enum.Material.Neon, 0.12, TEXTURES.claw_beam_energy)
	ConfigurePoolMesh(root, "VfxShockRing", "DarkRing", theme.ringSize * Vector3.new(1.14, 1.30, 1.14), CFrame.new(0, -0.05, 0), theme.darkColor, Enum.Material.SmoothPlastic, 0.32, "")
	if theme.hasVoidRift then
		ConfigurePoolMesh(root, "VfxVoidRift", "VoidRift", Vector3.new(5.8, 0.90, 5.8), CFrame.new(0, 0, 0), theme.secondaryColor, Enum.Material.Neon, 0.16, TEXTURES.claw_beam_energy)
	end

	local att = Instance.new("Attachment")
	att.Name = "ImpactAttach"
	att.Parent = root

	local flash = Instance.new("ParticleEmitter")
	flash.Name = "BrightCoreFlash"
	flash.Texture = TEXTURES.vfx_flash_core
	flash.Color = ColorSequence.new(Color3.new(1, 1, 1), theme.coreColor)
	flash.Size = NumberSequence.new({ NumberSequenceKeypoint.new(0, 1.2), NumberSequenceKeypoint.new(0.25, 4.4), NumberSequenceKeypoint.new(1, 0.2) })
	flash.Transparency = NumberSequence.new({ NumberSequenceKeypoint.new(0, 0), NumberSequenceKeypoint.new(0.5, 0.15), NumberSequenceKeypoint.new(1, 1) })
	flash.LightEmission = 1
	flash.LightInfluence = 0
	flash.Rate = 0
	flash.Lifetime = NumberRange.new(0.08, 0.12)
	flash.Speed = NumberRange.new(0, 0)
	flash.RotSpeed = NumberRange.new(-90, 90)
	flash.ZOffset = 1.2
	flash.Parent = att

	local body = Instance.new("ParticleEmitter")
	body.Name = "MainBodyFlipbook"
	body.Texture = TEXTURES.vfx_flipbook_burst_4x4
	body.FlipbookLayout = Enum.ParticleFlipbookLayout.Grid4x4
	body.FlipbookMode = Enum.ParticleFlipbookMode.OneShot
	body.Color = ColorSequence.new({ ColorSequenceKeypoint.new(0, theme.coreColor), ColorSequenceKeypoint.new(0.45, theme.primaryColor), ColorSequenceKeypoint.new(1, theme.secondaryColor) })
	body.Size = NumberSequence.new({ NumberSequenceKeypoint.new(0, 1.5), NumberSequenceKeypoint.new(0.45, 4.8), NumberSequenceKeypoint.new(1, 6.2) })
	body.Transparency = NumberSequence.new({ NumberSequenceKeypoint.new(0, 0.05), NumberSequenceKeypoint.new(0.65, 0.35), NumberSequenceKeypoint.new(1, 1) })
	body.LightEmission = 0.92
	body.LightInfluence = 0
	body.Rate = 0
	body.Lifetime = NumberRange.new(0.24, 0.34)
	body.Speed = NumberRange.new(0, 1.5)
	body.RotSpeed = NumberRange.new(-140, 140)
	body.ZOffset = 0.6
	body.Parent = att

	local sparks = Instance.new("ParticleEmitter")
	sparks.Name = "SparksDebris"
	sparks.Texture = TEXTURES.vfx_sparks_shard
	sparks.Orientation = Enum.ParticleOrientation.VelocityParallel
	sparks.Color = ColorSequence.new(theme.coreColor, theme.primaryColor)
	sparks.Size = NumberSequence.new({ NumberSequenceKeypoint.new(0, 0.62), NumberSequenceKeypoint.new(0.45, 0.40), NumberSequenceKeypoint.new(1, 0) })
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

	local darkSmoke = Instance.new("ParticleEmitter")
	darkSmoke.Name = "DarkTwinSmoke"
	darkSmoke.Texture = TEXTURES.vfx_flipbook_darksmoke_4x4
	darkSmoke.FlipbookLayout = Enum.ParticleFlipbookLayout.Grid4x4
	darkSmoke.FlipbookMode = Enum.ParticleFlipbookMode.OneShot
	darkSmoke.Color = ColorSequence.new(theme.darkColor, Color3.fromRGB(6, 6, 10))
	darkSmoke.Size = NumberSequence.new({ NumberSequenceKeypoint.new(0, 2.2), NumberSequenceKeypoint.new(0.45, 5.4), NumberSequenceKeypoint.new(1, 7.0) })
	darkSmoke.Transparency = NumberSequence.new({ NumberSequenceKeypoint.new(0, 0.50), NumberSequenceKeypoint.new(0.40, 0.25), NumberSequenceKeypoint.new(1, 1) })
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

local path = "Assets/Models/GameModels.rbxm"
local roots = roblox.deserializeModel(fs.readFile(path))
assert(#roots == 1 and roots[1].Name == "Models", "GameModels.rbxm must contain one Models root")
local models = roots[1]
local chars = models:FindFirstChild("Characters")
local eff = models:FindFirstChild("Effects")
assert(chars and eff, "Missing Characters or Effects folder in GameModels.rbxm")

UpgradeExistingTelegraph(chars:FindFirstChild("MonsterA_Fog"), THEMES.MonsterA, 1.0)
UpgradeExistingTelegraph(chars:FindFirstChild("MonsterB_Ritual"), THEMES.MonsterB, 1.2)
UpgradeExistingTelegraph(chars:FindFirstChild("MonsterC_Hatch"), THEMES.MonsterC, 1.35)

local priorPool = eff:FindFirstChild("MonsterAttackVfx")
if priorPool then
	priorPool:Destroy()
end
local poolFolder = Instance.new("Folder")
poolFolder.Name = "MonsterAttackVfx"
for _, kindKey in { "MonsterA", "MonsterB", "MonsterC" } do
	local theme = THEMES[kindKey]
	BuildSlashTemplate(kindKey, theme).Parent = poolFolder
	BuildImpactTemplate(kindKey, theme).Parent = poolFolder
end
poolFolder.Parent = eff

fs.writeFile(path, roblox.serializeModel(roots))
print("Synced upgraded AttackTelegraph & Effects.MonsterAttackVfx into " .. path)
