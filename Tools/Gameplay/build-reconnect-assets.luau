-- 大厅断线重连 Edit 资源构建器：幂等增量补齐 4 个 RemoteEvents（共享包）与暗紫赛博霓虹 ReconnectWindow 模态模板（大厅独占）
assert(game.PlaceId == 110812537538556 and not game:GetService("RunService"):IsRunning(), "DemonShop Lobby Edit required")

local ReplicatedStorage = game:GetService("ReplicatedStorage")

local function Ensure(parent: Instance, name: string, className: string): Instance
	local existing = parent:FindFirstChild(name)
	if existing then
		assert(existing.ClassName == className, string.format("Instance class conflict on %s: expected %s got %s", name, className, existing.ClassName))
		return existing
	end
	local created = Instance.new(className)
	created.Name = name
	created.Parent = parent
	return created
end

-- 1. 共享包 RemoteEvents 增量补齐 4 个断线重连具名事件
local remotes = Ensure(ReplicatedStorage, "RemoteEvents", "Folder")
local reconnectRemotes = {
	"NotifyReconnectOffer",
	"RequestAcceptReconnect",
	"RequestAbandonReconnect",
	"NotifyReconnectResult",
}
for _, name in reconnectRemotes do
	Ensure(remotes, name, "RemoteEvent")
end

-- 2. 大厅独占 ReplicatedStorage.UI.ReconnectWindow 模板（暗紫赛博霓虹风格，固定 1920x1080 画布）
local uiFolder = Ensure(ReplicatedStorage, "UI", "Folder")
local existingWin = uiFolder:FindFirstChild("ReconnectWindow")
if existingWin then
	existingWin:Destroy()
end

local fontHeavy = Font.new("rbxasset://fonts/families/GothamSSm.json", Enum.FontWeight.Heavy)
local fontExtraBold = Font.new("rbxasset://fonts/families/GothamSSm.json", Enum.FontWeight.ExtraBold)
local fontBold = Font.new("rbxasset://fonts/families/GothamSSm.json", Enum.FontWeight.Bold)

local function AddCorner(parent: GuiObject, radius: number): UICorner
	local c = Instance.new("UICorner")
	c.CornerRadius = UDim.new(0, radius)
	c.Parent = parent
	return c
end

local function AddScaledStroke(parent: Instance, color: Color3, thickness: number, transparency: number?): UIStroke
	local s = Instance.new("UIStroke")
	s.Color = color
	s.StrokeSizingMode = Enum.StrokeSizingMode.ScaledSize
	s.Thickness = thickness
	s.Transparency = transparency or 0
	s.ApplyStrokeMode = if parent:IsA("TextLabel") then Enum.ApplyStrokeMode.Contextual else Enum.ApplyStrokeMode.Border
	s.Parent = parent
	return s
end

local function AddGradient(parent: GuiObject, topColor: Color3, bottomColor: Color3, rotation: number?): UIGradient
	local g = Instance.new("UIGradient")
	g.Color = ColorSequence.new(topColor, bottomColor)
	g.Rotation = rotation or 90
	g.Parent = parent
	return g
end

local root = Instance.new("Frame")
root.Name = "ReconnectWindow"
root.AnchorPoint = Vector2.new(0.5, 0.5)
root.Position = UDim2.fromScale(0.5, 0.5)
root.Size = UDim2.fromOffset(1920, 1080)
root.BackgroundTransparency = 1
root.BorderSizePixel = 0
root.Active = false
root.Parent = uiFolder

-- 主面板：深紫圆角赛博霓虹面板 + 粗描边
local panel = Instance.new("Frame")
panel.Name = "PanelFrame"
panel.AnchorPoint = Vector2.new(0.5, 0.5)
panel.Position = UDim2.fromScale(0.5, 0.5)
panel.Size = UDim2.fromOffset(760, 460)
panel.BackgroundColor3 = Color3.fromRGB(24, 15, 44)
panel.BorderSizePixel = 0
panel.Active = true
panel.ZIndex = 2
panel.Parent = root
AddCorner(panel, 26)
AddScaledStroke(panel, Color3.fromRGB(148, 96, 240), 0.012, 0)
AddGradient(panel, Color3.fromRGB(38, 22, 68), Color3.fromRGB(18, 11, 34), 90)

-- 顶部外发光饰条
local topGlow = Instance.new("Frame")
topGlow.Name = "TopGlowBar"
topGlow.AnchorPoint = Vector2.new(0.5, 0)
topGlow.Position = UDim2.new(0.5, 0, 0, 0)
topGlow.Size = UDim2.new(0.86, 0, 0, 4)
topGlow.BackgroundColor3 = Color3.fromRGB(184, 126, 255)
topGlow.BorderSizePixel = 0
topGlow.ZIndex = 3
topGlow.Parent = panel
AddCorner(topGlow, 2)

-- 顶部浮出圆角标题栏：Rejoin?（静态纯英文，AutoLocalize = true）
local titleBadge = Instance.new("Frame")
titleBadge.Name = "TitleBadge"
titleBadge.AnchorPoint = Vector2.new(0.5, 0.5)
titleBadge.Position = UDim2.new(0.5, 0, 0, 0)
titleBadge.Size = UDim2.fromOffset(320, 74)
titleBadge.BackgroundColor3 = Color3.fromRGB(82, 42, 160)
titleBadge.BorderSizePixel = 0
titleBadge.ZIndex = 6
titleBadge.Parent = panel
AddCorner(titleBadge, 20)
AddScaledStroke(titleBadge, Color3.fromRGB(204, 164, 255), 0.045, 0)
AddGradient(titleBadge, Color3.fromRGB(128, 72, 232), Color3.fromRGB(68, 34, 138), 90)

local titleText = Instance.new("TextLabel")
titleText.Name = "TitleText"
titleText.Size = UDim2.fromScale(1, 1)
titleText.BackgroundTransparency = 1
titleText.Text = "Rejoin?"
titleText.TextColor3 = Color3.fromRGB(255, 255, 255)
titleText.FontFace = fontHeavy
titleText.TextSize = 42
titleText.TextScaled = false
titleText.AutoLocalize = true
titleText.ZIndex = 7
titleText.Parent = titleBadge
AddScaledStroke(titleText, Color3.fromRGB(34, 16, 72), 0.07, 0)

-- 右上角浮出方形关闭键：X 图标（纯图标，AutoLocalize = false；行为等价 No, thanks）
local closeBtn = Instance.new("TextButton")
closeBtn.Name = "CloseButton"
closeBtn.AnchorPoint = Vector2.new(0.5, 0.5)
closeBtn.Position = UDim2.new(1, -18, 0, 18)
closeBtn.Size = UDim2.fromOffset(64, 64)
closeBtn.BackgroundColor3 = Color3.fromRGB(218, 56, 86)
closeBtn.BorderSizePixel = 0
closeBtn.Text = "X"
closeBtn.TextColor3 = Color3.fromRGB(255, 255, 255)
closeBtn.FontFace = fontHeavy
closeBtn.TextSize = 34
closeBtn.TextScaled = false
closeBtn.AutoButtonColor = false
closeBtn.AutoLocalize = false
closeBtn.ZIndex = 8
closeBtn.Parent = panel
AddCorner(closeBtn, 16)
AddScaledStroke(closeBtn, Color3.fromRGB(255, 178, 196), 0.055, 0)
AddGradient(closeBtn, Color3.fromRGB(246, 84, 112), Color3.fromRGB(178, 34, 64), 90)

-- 副标题：You left your game!（静态纯英文，AutoLocalize = true）
local subtitle = Instance.new("TextLabel")
subtitle.Name = "SubtitleLabel"
subtitle.AnchorPoint = Vector2.new(0.5, 0)
subtitle.Position = UDim2.new(0.5, 0, 0, 68)
subtitle.Size = UDim2.new(0.86, 0, 0, 42)
subtitle.BackgroundTransparency = 1
subtitle.Text = "You left your game!"
subtitle.TextColor3 = Color3.fromRGB(224, 210, 255)
subtitle.FontFace = fontBold
subtitle.TextSize = 28
subtitle.TextScaled = false
subtitle.AutoLocalize = true
subtitle.ZIndex = 4
subtitle.Parent = panel
AddScaledStroke(subtitle, Color3.fromRGB(18, 10, 38), 0.055, 0)

-- 三枚横向等高居中信息胶囊（动态文案，AutoLocalize = false）
local infoRow = Instance.new("Frame")
infoRow.Name = "InfoRow"
infoRow.AnchorPoint = Vector2.new(0.5, 0)
infoRow.Position = UDim2.new(0.5, 0, 0, 128)
infoRow.Size = UDim2.fromOffset(664, 72)
infoRow.BackgroundTransparency = 1
infoRow.ZIndex = 4
infoRow.Parent = panel

local rowLayout = Instance.new("UIListLayout")
rowLayout.FillDirection = Enum.FillDirection.Horizontal
rowLayout.HorizontalAlignment = Enum.HorizontalAlignment.Center
rowLayout.VerticalAlignment = Enum.VerticalAlignment.Center
rowLayout.Padding = UDim.new(0, 18)
rowLayout.SortOrder = Enum.SortOrder.LayoutOrder
rowLayout.Parent = infoRow

local function CreateInfoChip(
	name: string,
	valueName: string,
	layoutOrder: number,
	width: number,
	bgColor: Color3,
	strokeColor: Color3,
	textColor: Color3,
	sampleText: string
): Frame
	local chip = Instance.new("Frame")
	chip.Name = name
	chip.LayoutOrder = layoutOrder
	chip.Size = UDim2.fromOffset(width, 64)
	chip.BackgroundColor3 = bgColor
	chip.BorderSizePixel = 0
	chip.ZIndex = 4
	chip.Parent = infoRow
	AddCorner(chip, 16)
	AddScaledStroke(chip, strokeColor, 0.04, 0)

	local valueLabel = Instance.new("TextLabel")
	valueLabel.Name = valueName
	valueLabel.AnchorPoint = Vector2.new(0.5, 0.5)
	valueLabel.Position = UDim2.fromScale(0.5, 0.5)
	valueLabel.Size = UDim2.new(1, -20, 1, -12)
	valueLabel.BackgroundTransparency = 1
	valueLabel.Text = sampleText
	valueLabel.TextColor3 = textColor
	valueLabel.FontFace = fontExtraBold
	valueLabel.TextSize = 26
	valueLabel.TextScaled = false
	valueLabel.AutoLocalize = false
	valueLabel.ZIndex = 5
	valueLabel.Parent = chip
	AddScaledStroke(valueLabel, Color3.fromRGB(16, 10, 32), 0.06, 0)
	return chip
end

CreateInfoChip(
	"DayChip",
	"DayValueLabel",
	1,
	190,
	Color3.fromRGB(46, 28, 86),
	Color3.fromRGB(156, 114, 248),
	Color3.fromRGB(242, 232, 255),
	"Day 1"
)
CreateInfoChip(
	"CoinsChip",
	"CoinsValueLabel",
	2,
	210,
	Color3.fromRGB(22, 54, 48),
	Color3.fromRGB(72, 232, 168),
	Color3.fromRGB(118, 255, 186),
	"$0"
)
CreateInfoChip(
	"TimerChip",
	"TimerValueLabel",
	3,
	224,
	Color3.fromRGB(58, 34, 72),
	Color3.fromRGB(255, 186, 86),
	Color3.fromRGB(255, 222, 132),
	"10:00 left"
)

-- 动态状态与错误提示（AutoLocalize = false，默认隐藏）
local statusLabel = Instance.new("TextLabel")
statusLabel.Name = "StatusLabel"
statusLabel.AnchorPoint = Vector2.new(0.5, 0)
statusLabel.Position = UDim2.new(0.5, 0, 0, 214)
statusLabel.Size = UDim2.new(0.86, 0, 0, 32)
statusLabel.BackgroundTransparency = 1
statusLabel.Text = ""
statusLabel.TextColor3 = Color3.fromRGB(255, 168, 128)
statusLabel.FontFace = fontBold
statusLabel.TextSize = 20
statusLabel.TextScaled = false
statusLabel.Visible = false
statusLabel.AutoLocalize = false
statusLabel.ZIndex = 4
statusLabel.Parent = panel

-- 主操作按钮：Rejoin（大尺寸高对比确认态，静态纯英文 AutoLocalize = true）
local rejoinBtn = Instance.new("ImageButton")
rejoinBtn.Name = "RejoinButton"
rejoinBtn.AnchorPoint = Vector2.new(0.5, 0)
rejoinBtn.Position = UDim2.new(0.5, 0, 0, 260)
rejoinBtn.Size = UDim2.fromOffset(420, 88)
rejoinBtn.BackgroundColor3 = Color3.fromRGB(48, 212, 124)
rejoinBtn.BorderSizePixel = 0
rejoinBtn.Image = ""
rejoinBtn.AutoButtonColor = false
rejoinBtn.ZIndex = 5
rejoinBtn.Parent = panel
AddCorner(rejoinBtn, 20)
AddScaledStroke(rejoinBtn, Color3.fromRGB(168, 255, 212), 0.045, 0)
AddGradient(rejoinBtn, Color3.fromRGB(74, 240, 148), Color3.fromRGB(26, 168, 96), 90)

local rejoinLabel = Instance.new("TextLabel")
rejoinLabel.Name = "ButtonLabel"
rejoinLabel.Size = UDim2.fromScale(1, 1)
rejoinLabel.BackgroundTransparency = 1
rejoinLabel.Text = "Rejoin"
rejoinLabel.TextColor3 = Color3.fromRGB(255, 255, 255)
rejoinLabel.FontFace = fontHeavy
rejoinLabel.TextSize = 38
rejoinLabel.TextScaled = false
rejoinLabel.AutoLocalize = true
rejoinLabel.ZIndex = 6
rejoinLabel.Parent = rejoinBtn
AddScaledStroke(rejoinLabel, Color3.fromRGB(14, 72, 42), 0.075, 0)

-- 次操作按钮：No, thanks（底部小尺寸警示态，静态纯英文 AutoLocalize = true）
local abandonBtn = Instance.new("ImageButton")
abandonBtn.Name = "AbandonButton"
abandonBtn.AnchorPoint = Vector2.new(0.5, 0)
abandonBtn.Position = UDim2.new(0.5, 0, 0, 368)
abandonBtn.Size = UDim2.fromOffset(228, 56)
abandonBtn.BackgroundColor3 = Color3.fromRGB(186, 46, 72)
abandonBtn.BorderSizePixel = 0
abandonBtn.Image = ""
abandonBtn.AutoButtonColor = false
abandonBtn.ZIndex = 5
abandonBtn.Parent = panel
AddCorner(abandonBtn, 14)
AddScaledStroke(abandonBtn, Color3.fromRGB(255, 162, 180), 0.045, 0)
AddGradient(abandonBtn, Color3.fromRGB(220, 62, 90), Color3.fromRGB(148, 28, 52), 90)

local abandonLabel = Instance.new("TextLabel")
abandonLabel.Name = "ButtonLabel"
abandonLabel.Size = UDim2.fromScale(1, 1)
abandonLabel.BackgroundTransparency = 1
abandonLabel.Text = "No, thanks"
abandonLabel.TextColor3 = Color3.fromRGB(255, 240, 244)
abandonLabel.FontFace = fontExtraBold
abandonLabel.TextSize = 24
abandonLabel.TextScaled = false
abandonLabel.AutoLocalize = true
abandonLabel.ZIndex = 6
abandonLabel.Parent = abandonBtn
AddScaledStroke(abandonLabel, Color3.fromRGB(72, 12, 24), 0.065, 0)

return string.format(
	"OK: verified %d RemoteEvents and built ReconnectWindow (%d descendants)",
	#reconnectRemotes,
	#root:GetDescendants()
)
