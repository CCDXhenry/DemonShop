-- 游戏 Edit 专属胜利画布、契约法阵与光门预制件。
--!strict
assert(game.PlaceId == 91202462830255 and not game:GetService("RunService"):IsRunning())
local rs = game.ReplicatedStorage
local V = Vector3.new
local gold = Color3.fromRGB(255, 191, 65)
local ivory = Color3.fromRGB(255, 250, 217)
local parent = rs.Models.Effects
assert(not parent:FindFirstChild("FinaleSanctum") and not rs.UI:FindFirstChild("FinaleScreenGui"))
local kit = Instance.new("Folder")
kit.Name = "FinaleSanctum"
local function piece(m: Instance, name: string, cf: CFrame, size: Vector3, color: Color3, alpha: number)
	local p = Instance.new("Part")
	p.Name = name
	p.Material = Enum.Material.Neon
	p.Color = color
	p.Size = size
	p.CFrame = cf
	p.Transparency = alpha
	p.Anchored = true
	p.CanCollide = false
	p.CanQuery = false
	p.CanTouch = false
	p.CastShadow = false
	p.Parent = m
	return p
end
local function ring(name: string, count: number, r: number, width: number)
	local m = Instance.new("Model")
	m.Name = name
	for i = 1, count do
		local a = math.pi * 2 * i / count
		local cf = CFrame.Angles(0, 0, a) * CFrame.new(0, r, 0)
		local line = 2 * r * math.tan(math.pi / count)
		if name == "Runes" then
			piece(m, "Stem", cf, V(0.082, 0.64, 0.075), ivory, 0.12)
			piece(
				m,
				"Mark",
				cf * CFrame.new(0.12, 0.08, 0) * CFrame.Angles(0, 0, if i % 2 == 0 then -0.82 else 0.82),
				V(0.09, 0.4, 0.09),
				gold,
				0
			)
			if i % 3 == 0 then
				piece(m, "Dot", cf * CFrame.new(0, 0.55, 0), V(0.18, 0.18, 0.18), ivory, 0)
			end
		else
			piece(m, "Band", cf, V(line * 1.02, width, width), if name == "Inner" then ivory else gold, 0.13)
			if i % 4 == 0 then
				piece(m, "Fin", cf * CFrame.Angles(0, 0, math.pi / 4), V(0.44, 0.44, 0.14), ivory, 0.16)
			end
		end
	end
	m.WorldPivot = CFrame.identity
	m.Parent = kit
end
ring("Outer", 48, 8.7, 0.12)
ring("Inner", 48, 7.35, 0.2)
ring("Runes", 24, 8, 0.08)
local gate = Instance.new("Model")
gate.Name = "Horizon"
for i = 1, 5 do
	local p = piece(
		gate,
		"Veil",
		CFrame.new(0, 0, -i * 0.72),
		V(14.8 - i * 0.64, 14.8 - i * 0.64, 0.42),
		ivory:Lerp(Color3.fromRGB(120, 207, 255), i / 6),
		if i == 5 then 0.15 else 0.79
	)
	p.Shape = Enum.PartType.Ball
end
for i = 1, 24 do
	local a = math.pi * 2 * i / 24
	piece(
		gate,
		"Ray",
		CFrame.Angles(0, 0, a) * CFrame.new(0, 9.4, -0.55),
		V(0.045, if i % 3 == 0 then 4 else 1.72, 0.045),
		gold,
		0.43
	)
end
gate.WorldPivot = CFrame.identity
gate.Parent = kit
local p = piece(kit, "Shard", CFrame.identity, V(0.18, 0.79, 0.11), gold, 0.1)
local node = piece(kit, "Node", CFrame.identity, V(0.12, 0.12, 0.12), ivory, 1)
Instance.new("Attachment", node)
local b = Instance.new("Beam")
b.Name = "Ribbon"
b.FaceCamera = true
b.LightEmission = 1
b.Width0 = 0.12
b.Width1 = 0.07
b.Segments = 12
b.Parent = node
local sky = rs.UI.OpeningScreenGui:Clone()
sky.Name = "FinaleScreenGui"
local f = sky.CenterFrame.OpeningFrame
local title = f.Title
title.Font = Enum.Font.GothamBlack
title.TextColor3 = Color3.new(1, 1, 1)
title.Position = UDim2.fromOffset(160, 142)
local grad = Instance.new("UIGradient", title)
grad.Color = ColorSequence.new({
	ColorSequenceKeypoint.new(0, Color3.fromRGB(255, 211, 83)),
	ColorSequenceKeypoint.new(0.43, ivory),
	ColorSequenceKeypoint.new(0.52, Color3.new(1, 1, 1)),
	ColorSequenceKeypoint.new(1, gold),
})
grad.Rotation = 69
local edge = title:FindFirstChildOfClass("UIStroke") or Instance.new("UIStroke", title)
edge.Color = Color3.fromRGB(80, 39, 12)
edge.StrokeSizingMode = Enum.StrokeSizingMode.ScaledSize
edge.Thickness = 0.047
local shadow = title:Clone()
shadow.Name = "Relief"
shadow.Position = UDim2.fromOffset(160, 151)
shadow.ZIndex = title.ZIndex - 1
shadow.TextColor3 = Color3.fromRGB(138, 66, 17)
shadow.Parent = f
for i, name in { "Restart", "Leave", "Hide" } do
	local button = f.Skip:Clone()
	button.Name = name
	button.Text = ({ "Replay", "Exit", "Hide" })[i]
	button.AutoLocalize = false
	button.Position = UDim2.fromOffset(580 + (i - 1) * 268, 937)
	button.BackgroundColor3 = Color3.fromRGB(28, 37, 63)
	button.BackgroundTransparency = 0.18
	if not button:FindFirstChildOfClass("UICorner") then
		Instance.new("UICorner", button).CornerRadius = UDim.new(0, 22)
	end
	button.Visible = false
	button.Parent = f
end
kit.Parent = parent
sky.Parent = rs.UI
return { #kit:GetDescendants(), title.ZIndex, f.Skip.ZIndex }
