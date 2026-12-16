-- 将 ReplicatedStorage.Models.Effects.CustomerCash 同步写入 Assets/Models/GameModels.rbxm 并移除 CustomerCoin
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

local CASH_MESH_ID = "rbxassetid://89679131998025"
local CASH_TEXTURE_ID = "rbxassetid://99714872844978"
local CASH_SIZE = Vector3.new(1.2781357765197754, 0.3800000846385956, 0.7560000419616699)

local function BuildCustomerCashModel(): any
	local cashModel = Instance.new("Model")
	cashModel.Name = "CustomerCash"

	local core = Instance.new("Part")
	core.Name = "CashCore"
	core.Size = Vector3.new(0.2, 0.2, 0.2)
	core.Transparency = 1
	core.Anchored = true
	core.CanCollide = false
	core.CanTouch = false
	core.CanQuery = false
	core.CastShadow = false
	core.Massless = true
	core.CFrame = CFrame.new(0, 0, 0)
	core.Parent = cashModel
	cashModel.PrimaryPart = core

	local meshPart = Instance.new("MeshPart")
	meshPart.Name = "CashBundleMesh"
	meshPart.MeshId = CASH_MESH_ID
	meshPart.TextureID = CASH_TEXTURE_ID
	meshPart.Size = CASH_SIZE
	meshPart.Material = Enum.Material.SmoothPlastic
	meshPart.Color = Color3.fromRGB(255, 255, 255)
	meshPart.Anchored = false
	meshPart.CanCollide = false
	meshPart.CanTouch = false
	meshPart.CanQuery = false
	meshPart.CastShadow = false
	meshPart.Massless = true
	meshPart.Transparency = 0
	meshPart.CFrame = CFrame.new(0, 0, 0)
	meshPart.Parent = cashModel

	local weld = Instance.new("WeldConstraint")
	weld.Name = "WeldConstraint"
	weld.Part0 = core
	weld.Part1 = meshPart
	weld.Parent = meshPart

	local light = Instance.new("PointLight")
	light.Name = "PointLight"
	light.Color = Color3.fromRGB(142, 238, 108)
	light.Range = 5.5
	light.Brightness = 1.25
	light.Parent = core

	local attTop = Instance.new("Attachment")
	attTop.Name = "TrailTop"
	attTop.Position = Vector3.new(0, 0, 0.30)
	attTop.Parent = core

	local attBot = Instance.new("Attachment")
	attBot.Name = "TrailBottom"
	attBot.Position = Vector3.new(0, 0, -0.30)
	attBot.Parent = core

	local trail = Instance.new("Trail")
	trail.Name = "Trail"
	trail.Attachment0 = attTop
	trail.Attachment1 = attBot
	trail.Lifetime = 0.28
	trail.MinLength = 0.08
	trail.LightEmission = 0.45
	trail.Color = ColorSequence.new(Color3.fromRGB(156, 238, 102), Color3.fromRGB(255, 224, 102))
	trail.Transparency = NumberSequence.new({
		NumberSequenceKeypoint.new(0, 0.15),
		NumberSequenceKeypoint.new(1, 1),
	})
	trail.WidthScale = NumberSequence.new({
		NumberSequenceKeypoint.new(0, 0.95),
		NumberSequenceKeypoint.new(1, 0.15),
	})
	trail.Enabled = false
	trail.Parent = core

	local emitter = Instance.new("ParticleEmitter")
	emitter.Name = "BurstEmitter"
	emitter.Texture = "rbxasset://textures/particles/sparkles_main.dds"
	emitter.Color = ColorSequence.new(Color3.fromRGB(148, 240, 104), Color3.fromRGB(255, 222, 92))
	emitter.Size = NumberSequence.new({
		NumberSequenceKeypoint.new(0, 0.38),
		NumberSequenceKeypoint.new(1, 0),
	})
	emitter.Lifetime = NumberRange.new(0.28, 0.48)
	emitter.Speed = NumberRange.new(4, 10)
	emitter.SpreadAngle = Vector2.new(180, 180)
	emitter.LightEmission = 0.6
	emitter.Enabled = false
	emitter:SetAttribute("EmitCount", 14)
	emitter.Parent = core

	return cashModel
end

local path = "Assets/Models/GameModels.rbxm"
local roots = roblox.deserializeModel(fs.readFile(path))
assert(#roots == 1 and roots[1].Name == "Models", "GameModels.rbxm must contain one Models root")
local eff = roots[1]:FindFirstChild("Effects")
assert(eff, "Missing Effects folder in GameModels.rbxm")

local oldCoin = eff:FindFirstChild("CustomerCoin")
if oldCoin then
	oldCoin:Destroy()
end
local oldCash = eff:FindFirstChild("CustomerCash")
if oldCash then
	oldCash:Destroy()
end

BuildCustomerCashModel().Parent = eff

fs.writeFile(path, roblox.serializeModel(roots))
print("Synced Effects.CustomerCash and removed Effects.CustomerCoin in " .. path)
