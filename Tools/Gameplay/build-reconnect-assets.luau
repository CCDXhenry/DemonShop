-- 大厅断线重连 Edit 资源构建器：幂等增量补齐 4 个 RemoteEvents（共享包）与恶魔暗紫霓虹立体卡片 ReconnectWindow 模态模板（大厅独占）
assert(game.PlaceId == 110812537538556 and not game:GetService("RunService"):IsRunning(), "DemonShop Lobby Edit required")

local ReplicatedStorage = game:GetService("ReplicatedStorage")

local ICONS = {
	emblem = "rbxassetid://94711377875780",
	day = "rbxassetid://129924519988774",
	coins = "rbxassetid://76062704260198",
	timer = "rbxassetid://98770780523151",
}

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

-- 2. 大厅独占 ReplicatedStorage.UI.ReconnectWindow 模板（恶魔暗紫霓虹 + 立体卡片 + 发光钻石横幅，固定 1920x1080 画布）
local uiFolder = Ensure(ReplicatedStorage, "UI", "Folder")
local existingWin = uiFolder:FindFirstChild("ReconnectWindow")
if existingWin then
	existingWin:Destroy()
end

local FONT_FAMILY = "rbxasset://fonts/families/GothamSSm.json"
local FONT_HEAVY = Font.new(FONT_FAMILY, Enum.FontWeight.Heavy)
local FONT_EXTRABOLD = Font.new(FONT_FAMILY, Enum.FontWeight.ExtraBold)
local FONT_BOLD = Font.new(FONT_FAMILY, Enum.FontWeight.Bold)

local function AddCorner(parent: GuiObject, radius: number): UICorner
	local c = Instance.new("UICorner")
	c.CornerRadius = UDim.new(0, radius)
	c.Parent = parent
	return c
end

local function AddScaledStroke(parent: GuiObject, color: Color3, thickness: number, transparency: number?, mode: Enum.ApplyStrokeMode?): UIStroke
	local s = Instance.new("UIStroke")
	s.Color = color
	s.StrokeSizingMode = Enum.StrokeSizingMode.ScaledSize
	s.Thickness = thickness
	s.Transparency = transparency or 0
	s.LineJoinMode = Enum.LineJoinMode.Round
	s.ApplyStrokeMode = mode or (if parent:IsA("TextLabel") then Enum.ApplyStrokeMode.Contextual else Enum.ApplyStrokeMode.Border)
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

local function AddShimmerOverlay(parent: GuiObject, gradientName: string, cornerRadius: number, zIndex: number, peakTransparency: number): UIGradient
	local clip = Instance.new("Frame")
	clip.Name = gradientName .. "Clip"
	clip.Size = UDim2.fromScale(1, 1)
	clip.BackgroundTransparency = 1
	clip.BorderSizePixel = 0
	clip.ClipsDescendants = true
	clip.ZIndex = zIndex
	clip.Parent = parent
	AddCorner(clip, cornerRadius)

	local band = Instance.new("Frame")
	band.Name = "ShimmerBand"
	band.Size = UDim2.fromScale(1, 1)
	band.BackgroundColor3 = Color3.fromRGB(255, 255, 255)
	band.BackgroundTransparency = 0
	band.BorderSizePixel = 0
	band.ZIndex = zIndex
	band.Parent = clip

	local grad = Instance.new("UIGradient")
	grad.Name = gradientName
	grad.Rotation = 18
	grad.Offset = Vector2.new(-1.2, 0)
	grad.Transparency = NumberSequence.new({
		NumberSequenceKeypoint.new(0, 1),
		NumberSequenceKeypoint.new(0.38, 1),
		NumberSequenceKeypoint.new(0.5, peakTransparency),
		NumberSequenceKeypoint.new(0.62, 1),
		NumberSequenceKeypoint.new(1, 1),
	})
	grad.Parent = band
	return grad
end

local function CreateLabel(props: {
	name: string,
	parent: Instance,
	size: UDim2,
	pos: UDim2,
	anchor: Vector2?,
	text: string,
	color: Color3,
	font: Font,
	designSize: number,
	autoLocalize: boolean,
	fitText: boolean?,
	xAlign: Enum.TextXAlignment?,
	strokeColor: Color3?,
	strokeThickness: number?,
	zIndex: number,
	visible: boolean?,
}): TextLabel
	local lbl = Instance.new("TextLabel")
	lbl.Name = props.name
	lbl.Size = props.size
	lbl.Position = props.pos
	lbl.AnchorPoint = props.anchor or Vector2.new(0.5, 0.5)
	lbl.BackgroundTransparency = 1
	lbl.Text = props.text
	lbl.TextColor3 = props.color
	lbl.FontFace = props.font
	lbl.TextSize = props.designSize
	lbl.TextScaled = false
	lbl.TextWrapped = false
	lbl.TextXAlignment = props.xAlign or Enum.TextXAlignment.Center
	lbl.TextYAlignment = Enum.TextYAlignment.Center
	lbl.AutoLocalize = props.autoLocalize
	lbl.Visible = if props.visible ~= nil then props.visible else true
	lbl.ZIndex = props.zIndex
	lbl:SetAttribute("DesignTextSize", props.designSize)
	if props.fitText then
		lbl:SetAttribute("FitText", true)
	end
	if props.strokeThickness and props.strokeThickness > 0 then
		AddScaledStroke(lbl, props.strokeColor or Color3.fromRGB(20, 10, 38), props.strokeThickness, 0, Enum.ApplyStrokeMode.Contextual)
	end
	lbl.Parent = props.parent
	return lbl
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

local animScale = Instance.new("UIScale")
animScale.Name = "AnimationScale"
animScale.Scale = 1
animScale.Parent = root

-- 柔和底层投影，让主卡片浮出大厅背景
local panelShadow = Instance.new("Frame")
panelShadow.Name = "PanelShadow"
panelShadow.AnchorPoint = Vector2.new(0.5, 0.5)
panelShadow.Position = UDim2.new(0.5, 0, 0.5, 34)
panelShadow.Size = UDim2.fromOffset(836, 482)
panelShadow.BackgroundColor3 = Color3.fromRGB(10, 4, 20)
panelShadow.BackgroundTransparency = 0.45
panelShadow.BorderSizePixel = 0
panelShadow.ZIndex = 1
panelShadow.Parent = root
AddCorner(panelShadow, 36)

-- 主面板：深紫双层渐变立体卡片 + 霓虹紫粗描边
local panel = Instance.new("Frame")
panel.Name = "PanelFrame"
panel.AnchorPoint = Vector2.new(0.5, 0.5)
panel.Position = UDim2.new(0.5, 0, 0.5, 20)
panel.Size = UDim2.fromOffset(820, 470)
panel.BackgroundColor3 = Color3.fromRGB(255, 255, 255)
panel.BorderSizePixel = 0
panel.Active = true
panel.ClipsDescendants = false
panel.ZIndex = 2
panel.Parent = root
AddCorner(panel, 32)
AddScaledStroke(panel, Color3.fromRGB(168, 108, 255), 0.009, 0)
AddGradient(panel, Color3.fromRGB(48, 24, 86), Color3.fromRGB(20, 10, 38), 90)

-- 内层细霓虹线框，强化立体层级
local innerFrame = Instance.new("Frame")
innerFrame.Name = "InnerFrame"
innerFrame.AnchorPoint = Vector2.new(0.5, 0.5)
innerFrame.Position = UDim2.fromScale(0.5, 0.5)
innerFrame.Size = UDim2.new(1, -22, 1, -22)
innerFrame.BackgroundTransparency = 1
innerFrame.BorderSizePixel = 0
innerFrame.ZIndex = 3
innerFrame.Parent = panel
AddCorner(innerFrame, 24)
AddScaledStroke(innerFrame, Color3.fromRGB(132, 82, 224), 0.003, 0.35)

-- 顶部发光饰条
local topGlow = Instance.new("Frame")
topGlow.Name = "TopGlowBar"
topGlow.AnchorPoint = Vector2.new(0.5, 0)
topGlow.Position = UDim2.new(0.5, 0, 0, 0)
topGlow.Size = UDim2.new(0.76, 0, 0, 5)
topGlow.BackgroundColor3 = Color3.fromRGB(255, 255, 255)
topGlow.BorderSizePixel = 0
topGlow.ZIndex = 4
topGlow.Parent = panel
AddCorner(topGlow, 3)
local topGlowGrad = Instance.new("UIGradient")
topGlowGrad.Color = ColorSequence.new({
	ColorSequenceKeypoint.new(0, Color3.fromRGB(92, 210, 255)),
	ColorSequenceKeypoint.new(0.5, Color3.fromRGB(214, 152, 255)),
	ColorSequenceKeypoint.new(1, Color3.fromRGB(92, 210, 255)),
})
topGlowGrad.Transparency = NumberSequence.new({
	NumberSequenceKeypoint.new(0, 0.85),
	NumberSequenceKeypoint.new(0.5, 0),
	NumberSequenceKeypoint.new(1, 0.85),
})
topGlowGrad.Parent = topGlow

-- 顶部探出式卡通恶魔头（纯大号贴纸，对齐游戏 SettlementWindow 风格，无圆底光环）
local emblemIcon = Instance.new("ImageLabel")
emblemIcon.Name = "EmblemIcon"
emblemIcon.AnchorPoint = Vector2.new(0.5, 0.5)
emblemIcon.Position = UDim2.new(0.5, 0, 0, -22)
emblemIcon.Size = UDim2.fromOffset(168, 168)
emblemIcon.BackgroundTransparency = 1
emblemIcon.ScaleType = Enum.ScaleType.Fit
emblemIcon.Image = ICONS.emblem
emblemIcon.ZIndex = 12
emblemIcon.Parent = panel

-- 右上角浮出方形关闭键（纯图标 X，AutoLocalize = false；等价 No, thanks）
local closeBtn = Instance.new("TextButton")
closeBtn.Name = "CloseButton"
closeBtn.AnchorPoint = Vector2.new(0.5, 0.5)
closeBtn.Position = UDim2.new(1, -18, 0, 18)
closeBtn.Size = UDim2.fromOffset(64, 64)
closeBtn.BackgroundTransparency = 1
closeBtn.BorderSizePixel = 0
closeBtn.Text = ""
closeBtn.AutoButtonColor = false
closeBtn.AutoLocalize = false
closeBtn.ZIndex = 12
closeBtn:SetAttribute("HasInteractionEffect", true)
closeBtn.Parent = panel

local closeVisual = Instance.new("Frame")
closeVisual.Name = "VisualFrame"
closeVisual.AnchorPoint = Vector2.new(0.5, 0.5)
closeVisual.Position = UDim2.fromScale(0.5, 0.5)
closeVisual.Size = UDim2.fromScale(1, 1)
closeVisual.BackgroundColor3 = Color3.fromRGB(255, 255, 255)
closeVisual.BorderSizePixel = 0
closeVisual.ZIndex = 12
closeVisual.Parent = closeBtn
AddCorner(closeVisual, 16)
AddScaledStroke(closeVisual, Color3.fromRGB(255, 186, 202), 0.055, 0)
AddGradient(closeVisual, Color3.fromRGB(250, 88, 118), Color3.fromRGB(178, 32, 62), 90)

local closeScale = Instance.new("UIScale")
closeScale.Name = "UIScale"
closeScale.Scale = 1
closeScale.Parent = closeVisual

CreateLabel({
	name = "CloseIconLabel",
	parent = closeVisual,
	size = UDim2.fromScale(1, 1),
	pos = UDim2.fromScale(0.5, 0.5),
	text = "X",
	color = Color3.fromRGB(255, 255, 255),
	font = FONT_HEAVY,
	designSize = 36,
	autoLocalize = false,
	fitText = false,
	strokeColor = Color3.fromRGB(82, 12, 28),
	strokeThickness = 0.08,
	zIndex = 13,
})

-- 主标题 & 副标题（静态纯英文，AutoLocalize = true）
CreateLabel({
	name = "TitleText",
	parent = panel,
	size = UDim2.fromOffset(520, 56),
	pos = UDim2.new(0.5, 0, 0, 92),
	text = "Rejoin?",
	color = Color3.fromRGB(255, 255, 255),
	font = FONT_HEAVY,
	designSize = 48,
	autoLocalize = true,
	fitText = true,
	strokeColor = Color3.fromRGB(28, 12, 62),
	strokeThickness = 0.075,
	zIndex = 6,
})

CreateLabel({
	name = "SubtitleLabel",
	parent = panel,
	size = UDim2.fromOffset(620, 32),
	pos = UDim2.new(0.5, 0, 0, 136),
	text = "You left your game!",
	color = Color3.fromRGB(216, 198, 252),
	font = FONT_BOLD,
	designSize = 24,
	autoLocalize = true,
	fitText = true,
	strokeColor = Color3.fromRGB(18, 8, 38),
	strokeThickness = 0.055,
	zIndex = 6,
})

-- 1. 三枚横向等高立体数据卡（Icon + 静态英文小标题 + 动态大号数值）
local infoRow = Instance.new("Frame")
infoRow.Name = "InfoRow"
infoRow.AnchorPoint = Vector2.new(0.5, 0)
infoRow.Position = UDim2.new(0.5, 0, 0, 168)
infoRow.Size = UDim2.fromOffset(720, 90)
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

local function CreateStatCard(props: {
	name: string,
	layoutOrder: number,
	iconUri: string,
	titleName: string,
	titleText: string,
	valueName: string,
	valueText: string,
	bgTop: Color3,
	bgBottom: Color3,
	strokeColor: Color3,
	titleColor: Color3,
	valueColor: Color3,
}): Frame
	local card = Instance.new("Frame")
	card.Name = props.name
	card.LayoutOrder = props.layoutOrder
	card.Size = UDim2.fromOffset(228, 90)
	card.BackgroundColor3 = Color3.fromRGB(255, 255, 255)
	card.BorderSizePixel = 0
	card.ZIndex = 4
	card.Parent = infoRow
	AddCorner(card, 18)
	AddScaledStroke(card, props.strokeColor, 0.032, 0)
	AddGradient(card, props.bgTop, props.bgBottom, 90)

	local icon = Instance.new("ImageLabel")
	icon.Name = "CardIcon"
	icon.AnchorPoint = Vector2.new(0, 0.5)
	icon.Position = UDim2.new(0, 14, 0.5, 0)
	icon.Size = UDim2.fromOffset(52, 52)
	icon.BackgroundTransparency = 1
	icon.ScaleType = Enum.ScaleType.Fit
	icon.Image = props.iconUri
	icon.ZIndex = 6
	icon.Parent = card

	CreateLabel({
		name = props.titleName,
		parent = card,
		size = UDim2.fromOffset(140, 22),
		pos = UDim2.new(0, 74, 0, 26),
		anchor = Vector2.new(0, 0.5),
		text = props.titleText,
		color = props.titleColor,
		font = FONT_BOLD,
		designSize = 15,
		autoLocalize = true,
		fitText = true,
		xAlign = Enum.TextXAlignment.Left,
		strokeColor = Color3.fromRGB(16, 8, 30),
		strokeThickness = 0.05,
		zIndex = 6,
	})

	CreateLabel({
		name = props.valueName,
		parent = card,
		size = UDim2.fromOffset(142, 36),
		pos = UDim2.new(0, 74, 0, 56),
		anchor = Vector2.new(0, 0.5),
		text = props.valueText,
		color = props.valueColor,
		font = FONT_HEAVY,
		designSize = 27,
		autoLocalize = false,
		fitText = true,
		xAlign = Enum.TextXAlignment.Left,
		strokeColor = Color3.fromRGB(14, 6, 28),
		strokeThickness = 0.065,
		zIndex = 6,
	})

	return card
end

CreateStatCard({
	name = "DayChip",
	layoutOrder = 1,
	iconUri = ICONS.day,
	titleName = "DayTitleLabel",
	titleText = "PROGRESS",
	valueName = "DayValueLabel",
	valueText = "Day 3",
	bgTop = Color3.fromRGB(64, 36, 118),
	bgBottom = Color3.fromRGB(36, 20, 72),
	strokeColor = Color3.fromRGB(166, 118, 255),
	titleColor = Color3.fromRGB(204, 178, 255),
	valueColor = Color3.fromRGB(255, 255, 255),
})

CreateStatCard({
	name = "CoinsChip",
	layoutOrder = 2,
	iconUri = ICONS.coins,
	titleName = "CoinsTitleLabel",
	titleText = "MATCH CASH",
	valueName = "CoinsValueLabel",
	valueText = "$1.25K",
	bgTop = Color3.fromRGB(78, 56, 24),
	bgBottom = Color3.fromRGB(44, 30, 14),
	strokeColor = Color3.fromRGB(255, 204, 82),
	titleColor = Color3.fromRGB(255, 224, 146),
	valueColor = Color3.fromRGB(255, 236, 142),
})

CreateStatCard({
	name = "TimerChip",
	layoutOrder = 3,
	iconUri = ICONS.timer,
	titleName = "TimerTitleLabel",
	titleText = "TIME LEFT",
	valueName = "TimerValueLabel",
	valueText = "9:59 left",
	bgTop = Color3.fromRGB(68, 36, 86),
	bgBottom = Color3.fromRGB(42, 22, 58),
	strokeColor = Color3.fromRGB(255, 184, 78),
	titleColor = Color3.fromRGB(255, 206, 134),
	valueColor = Color3.fromRGB(255, 232, 168),
})

-- 动态状态与错误提示（AutoLocalize = false，默认隐藏）
CreateLabel({
	name = "StatusLabel",
	parent = panel,
	size = UDim2.fromOffset(700, 26),
	pos = UDim2.new(0.5, 0, 0, 278),
	text = "",
	color = Color3.fromRGB(255, 174, 136),
	font = FONT_BOLD,
	designSize = 19,
	autoLocalize = false,
	fitText = true,
	strokeColor = Color3.fromRGB(22, 10, 32),
	strokeThickness = 0.05,
	zIndex = 6,
	visible = false,
})

-- 2. 底部操作按钮区（外层透明按钮固定点击热区，内层 VisualFrame + UIScale 承载 UIManager 统一悬停/按压缩放）
local rejoinBtn = Instance.new("ImageButton")
rejoinBtn.Name = "RejoinButton"
rejoinBtn.AnchorPoint = Vector2.new(0.5, 0)
rejoinBtn.Position = UDim2.new(0.5, 0, 0, 298)
rejoinBtn.Size = UDim2.fromOffset(440, 84)
rejoinBtn.BackgroundTransparency = 1
rejoinBtn.BorderSizePixel = 0
rejoinBtn.Image = ""
rejoinBtn.AutoButtonColor = false
rejoinBtn.ZIndex = 6
rejoinBtn:SetAttribute("HasInteractionEffect", true)
rejoinBtn.Parent = panel

local rejoinVisual = Instance.new("Frame")
rejoinVisual.Name = "VisualFrame"
rejoinVisual.AnchorPoint = Vector2.new(0.5, 0.5)
rejoinVisual.Position = UDim2.fromScale(0.5, 0.5)
rejoinVisual.Size = UDim2.fromScale(1, 1)
rejoinVisual.BackgroundColor3 = Color3.fromRGB(255, 255, 255)
rejoinVisual.BorderSizePixel = 0
rejoinVisual.ZIndex = 6
rejoinVisual.Parent = rejoinBtn
AddCorner(rejoinVisual, 22)
AddScaledStroke(rejoinVisual, Color3.fromRGB(178, 255, 220), 0.04, 0)
AddGradient(rejoinVisual, Color3.fromRGB(68, 242, 146), Color3.fromRGB(20, 162, 92), 90)

local rejoinScale = Instance.new("UIScale")
rejoinScale.Name = "UIScale"
rejoinScale.Scale = 1
rejoinScale.Parent = rejoinVisual

-- 主按钮顶部柔和镜面高光带
local rejoinGloss = Instance.new("Frame")
rejoinGloss.Name = "GlossHighlight"
rejoinGloss.AnchorPoint = Vector2.new(0.5, 0)
rejoinGloss.Position = UDim2.new(0.5, 0, 0, 5)
rejoinGloss.Size = UDim2.new(0.92, 0, 0, 22)
rejoinGloss.BackgroundColor3 = Color3.fromRGB(255, 255, 255)
rejoinGloss.BackgroundTransparency = 0.82
rejoinGloss.BorderSizePixel = 0
rejoinGloss.ZIndex = 7
rejoinGloss.Parent = rejoinVisual
AddCorner(rejoinGloss, 12)

-- 主按钮错峰扫光层
AddShimmerOverlay(rejoinVisual, "RejoinShimmerGradient", 22, 7, 0.72)

CreateLabel({
	name = "ButtonLabel",
	parent = rejoinVisual,
	size = UDim2.fromScale(0.9, 0.9),
	pos = UDim2.fromScale(0.5, 0.5),
	text = "Rejoin",
	color = Color3.fromRGB(255, 255, 255),
	font = FONT_HEAVY,
	designSize = 38,
	autoLocalize = true,
	fitText = true,
	strokeColor = Color3.fromRGB(12, 68, 40),
	strokeThickness = 0.08,
	zIndex = 8,
})

local abandonBtn = Instance.new("ImageButton")
abandonBtn.Name = "AbandonButton"
abandonBtn.AnchorPoint = Vector2.new(0.5, 0)
abandonBtn.Position = UDim2.new(0.5, 0, 0, 396)
abandonBtn.Size = UDim2.fromOffset(240, 50)
abandonBtn.BackgroundTransparency = 1
abandonBtn.BorderSizePixel = 0
abandonBtn.Image = ""
abandonBtn.AutoButtonColor = false
abandonBtn.ZIndex = 6
abandonBtn:SetAttribute("HasInteractionEffect", true)
abandonBtn.Parent = panel

local abandonVisual = Instance.new("Frame")
abandonVisual.Name = "VisualFrame"
abandonVisual.AnchorPoint = Vector2.new(0.5, 0.5)
abandonVisual.Position = UDim2.fromScale(0.5, 0.5)
abandonVisual.Size = UDim2.fromScale(1, 1)
abandonVisual.BackgroundColor3 = Color3.fromRGB(255, 255, 255)
abandonVisual.BorderSizePixel = 0
abandonVisual.ZIndex = 6
abandonVisual.Parent = abandonBtn
AddCorner(abandonVisual, 14)
AddScaledStroke(abandonVisual, Color3.fromRGB(255, 168, 186), 0.045, 0.15)
AddGradient(abandonVisual, Color3.fromRGB(204, 58, 86), Color3.fromRGB(134, 24, 48), 90)

local abandonScale = Instance.new("UIScale")
abandonScale.Name = "UIScale"
abandonScale.Scale = 1
abandonScale.Parent = abandonVisual

CreateLabel({
	name = "ButtonLabel",
	parent = abandonVisual,
	size = UDim2.fromScale(0.88, 0.88),
	pos = UDim2.fromScale(0.5, 0.5),
	text = "No, thanks",
	color = Color3.fromRGB(255, 240, 244),
	font = FONT_EXTRABOLD,
	designSize = 23,
	autoLocalize = true,
	fitText = true,
	strokeColor = Color3.fromRGB(68, 12, 24),
	strokeThickness = 0.065,
	zIndex = 8,
})

return string.format(
	"OK: verified %d RemoteEvents and built ReconnectWindow (%d descendants)",
	#reconnectRemotes,
	#root:GetDescendants()
)
