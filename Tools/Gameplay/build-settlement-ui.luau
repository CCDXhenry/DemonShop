-- Studio Edit 幂等构建脚本：在游戏场景 ReplicatedStorage.UI 下构建 SettlementWindow 模板并补充 QuickCommandFrame 测试胜利按钮
--!strict
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local uiFolder = ReplicatedStorage:FindFirstChild("UI")
assert(uiFolder and uiFolder:IsA("Folder"), "Missing ReplicatedStorage.UI folder")

local FONT_FAMILY = "rbxasset://fonts/families/GothamSSm.json"
local FONT_HEAVY = Font.new(FONT_FAMILY, Enum.FontWeight.Heavy, Enum.FontStyle.Normal)
local FONT_BOLD = Font.new(FONT_FAMILY, Enum.FontWeight.Bold, Enum.FontStyle.Normal)

local function AddCorner(parent: GuiObject, radiusPx: number): UICorner
	local c = Instance.new("UICorner")
	c.CornerRadius = UDim.new(0, radiusPx)
	c.Parent = parent
	return c
end

local function AddScaledStroke(parent: GuiObject, color: Color3, thickness: number): UIStroke
	local s = Instance.new("UIStroke")
	s.Color = color
	s.StrokeSizingMode = Enum.StrokeSizingMode.ScaledSize
	s.Thickness = thickness
	s.ApplyStrokeMode = Enum.ApplyStrokeMode.Contextual
	s.Parent = parent
	return s
end

local function MakeLabel(
	name: string,
	parent: Instance,
	size: UDim2,
	pos: UDim2,
	anchor: Vector2,
	designSize: number,
	font: Font,
	color: Color3,
	text: string,
	strokeThickness: number?,
	strokeColor: Color3?
): TextLabel
	local lbl = Instance.new("TextLabel")
	lbl.Name = name
	lbl.Size = size
	lbl.Position = pos
	lbl.AnchorPoint = anchor
	lbl.BackgroundTransparency = 1
	lbl.FontFace = font
	lbl.TextSize = designSize
	lbl.TextScaled = false
	lbl.TextWrapped = false
	lbl.TextColor3 = color
	lbl.Text = text
	lbl.AutoLocalize = false
	lbl.TextXAlignment = Enum.TextXAlignment.Center
	lbl.TextYAlignment = Enum.TextYAlignment.Center
	lbl:SetAttribute("DesignTextSize", designSize)
	AddScaledStroke(lbl, strokeColor or Color3.fromRGB(36, 10, 28), strokeThickness or 0.055)
	lbl.Parent = parent
	return lbl
end

local oldWin = uiFolder:FindFirstChild("SettlementWindow")
if oldWin then
	oldWin:Destroy()
end

local root = Instance.new("Frame")
root.Name = "SettlementWindow"
root.Size = UDim2.fromOffset(1920, 1080)
root.Position = UDim2.fromScale(0.5, 0.5)
root.AnchorPoint = Vector2.new(0.5, 0.5)
root.BackgroundTransparency = 1
root.Visible = true
root.ZIndex = 10

local animScale = Instance.new("UIScale")
animScale.Name = "AnimationScale"
animScale.Scale = 1
animScale.Parent = root

local panel = Instance.new("Frame")
panel.Name = "PanelFrame"
panel.Size = UDim2.fromOffset(840, 756)
panel.Position = UDim2.new(0.5, 0, 0.5, 42)
panel.AnchorPoint = Vector2.new(0.5, 0.5)
panel.BackgroundColor3 = Color3.fromRGB(255, 255, 255)
panel.ClipsDescendants = false
panel.ZIndex = 2
panel.Parent = root
AddCorner(panel, 44)
AddScaledStroke(panel, Color3.fromRGB(168, 36, 108), 0.014)

local panelGrad = Instance.new("UIGradient")
panelGrad.Rotation = 90
panelGrad.Color = ColorSequence.new({
	ColorSequenceKeypoint.new(0, Color3.fromRGB(100, 24, 72)),
	ColorSequenceKeypoint.new(1, Color3.fromRGB(64, 14, 48)),
})
panelGrad.Parent = panel

local inner = Instance.new("Frame")
inner.Name = "InnerFrame"
inner.Size = UDim2.new(1, -24, 1, -24)
inner.Position = UDim2.fromScale(0.5, 0.5)
inner.AnchorPoint = Vector2.new(0.5, 0.5)
inner.BackgroundTransparency = 1
inner.ZIndex = 3
inner.Parent = panel
AddCorner(inner, 34)
AddScaledStroke(inner, Color3.fromRGB(135, 32, 92), 0.004)

-- 顶部探出式恶魔骷髅头
local skullIcon = Instance.new("ImageLabel")
skullIcon.Name = "SkullIcon"
skullIcon.Size = UDim2.fromOffset(252, 252)
skullIcon.Position = UDim2.new(0.5, 0, 0, -24)
skullIcon.AnchorPoint = Vector2.new(0.5, 0.5)
skullIcon.BackgroundTransparency = 1
skullIcon.ScaleType = Enum.ScaleType.Fit
skullIcon.Image = "rbxassetid://74497663048178"
skullIcon.ZIndex = 12
skullIcon.Parent = panel

-- 主标题
MakeLabel(
	"TitleText",
	panel,
	UDim2.fromOffset(680, 86),
	UDim2.new(0.5, 0, 0, 122),
	Vector2.new(0.5, 0.5),
	68,
	FONT_HEAVY,
	Color3.fromRGB(255, 214, 66),
	"VICTORY",
	0.06,
	Color3.fromRGB(46, 10, 28)
).ZIndex = 5

-- 团队统计卡片
local statsCard = Instance.new("Frame")
statsCard.Name = "StatsCard"
statsCard.Size = UDim2.fromOffset(740, 134)
statsCard.Position = UDim2.new(0.5, 0, 0, 244)
statsCard.AnchorPoint = Vector2.new(0.5, 0.5)
statsCard.BackgroundColor3 = Color3.fromRGB(98, 42, 128)
statsCard.ZIndex = 4
statsCard.Parent = panel
AddCorner(statsCard, 24)
AddScaledStroke(statsCard, Color3.fromRGB(142, 74, 178), 0.012)

local function MakeStatColumn(name: string, xScale: number, labelDefault: string, valueDefault: string): ()
	local col = Instance.new("Frame")
	col.Name = name
	col.Size = UDim2.new(0.333, 0, 1, 0)
	col.Position = UDim2.fromScale(xScale, 0)
	col.BackgroundTransparency = 1
	col.ZIndex = 5
	col.Parent = statsCard
	MakeLabel(
		"LabelText",
		col,
		UDim2.new(1, -20, 0, 36),
		UDim2.new(0.5, 0, 0, 18),
		Vector2.new(0.5, 0),
		24,
		FONT_BOLD,
		Color3.fromRGB(242, 224, 248),
		labelDefault,
		0.055
	).ZIndex = 6
	MakeLabel(
		"ValueText",
		col,
		UDim2.new(1, -20, 0, 56),
		UDim2.new(0.5, 0, 0, 58),
		Vector2.new(0.5, 0),
		44,
		FONT_HEAVY,
		Color3.fromRGB(255, 222, 92),
		valueDefault,
		0.06
	).ZIndex = 6
end

MakeStatColumn("DaysCol", 0, "DAYS SURVIVED", "7 DAYS")
MakeStatColumn("TimeCol", 0.333, "PLAY TIME", "32:16")
MakeStatColumn("ProducedCol", 0.666, "SOUL STONES", "1280")

for idx, xScale in { 0.333, 0.666 } do
	local div = Instance.new("Frame")
	div.Name = "Divider" .. tostring(idx)
	div.Size = UDim2.new(0, 2, 0.68, 0)
	div.Position = UDim2.fromScale(xScale, 0.5)
	div.AnchorPoint = Vector2.new(0.5, 0.5)
	div.BackgroundColor3 = Color3.fromRGB(145, 92, 178)
	div.BorderSizePixel = 0
	div.ZIndex = 5
	div.Parent = statsCard
end

-- 本局队友容器
local teammatesCard = Instance.new("Frame")
teammatesCard.Name = "TeammatesCard"
teammatesCard.Size = UDim2.fromOffset(740, 296)
teammatesCard.Position = UDim2.new(0.5, 0, 0, 474)
teammatesCard.AnchorPoint = Vector2.new(0.5, 0.5)
teammatesCard.BackgroundColor3 = Color3.fromRGB(94, 40, 122)
teammatesCard.ZIndex = 4
teammatesCard.Parent = panel
AddCorner(teammatesCard, 24)
AddScaledStroke(teammatesCard, Color3.fromRGB(142, 74, 178), 0.008)

local headerFrame = Instance.new("Frame")
headerFrame.Name = "TeammatesHeader"
headerFrame.Size = UDim2.new(1, -48, 0, 42)
headerFrame.Position = UDim2.new(0.5, 0, 0, 10)
headerFrame.AnchorPoint = Vector2.new(0.5, 0)
headerFrame.BackgroundTransparency = 1
headerFrame.ZIndex = 5
headerFrame.Parent = teammatesCard

for idx, xScale in { 0, 1 } do
	local line = Instance.new("Frame")
	line.Name = "Line" .. tostring(idx)
	line.Size = UDim2.new(0.28, 0, 0, 2)
	line.Position = UDim2.fromScale(xScale, 0.5)
	line.AnchorPoint = Vector2.new(xScale, 0.5)
	line.BackgroundColor3 = Color3.fromRGB(152, 96, 186)
	line.BorderSizePixel = 0
	line.ZIndex = 5
	line.Parent = headerFrame
end

MakeLabel(
	"TeammatesTitleText",
	headerFrame,
	UDim2.fromOffset(260, 40),
	UDim2.fromScale(0.5, 0.5),
	Vector2.new(0.5, 0.5),
	28,
	FONT_HEAVY,
	Color3.fromRGB(255, 255, 255),
	"TEAMMATES",
	0.055
).ZIndex = 6

local row = Instance.new("Frame")
row.Name = "TeammatesRow"
row.Size = UDim2.new(1, -32, 0, 228)
row.Position = UDim2.new(0.5, 0, 0, 56)
row.AnchorPoint = Vector2.new(0.5, 0)
row.BackgroundTransparency = 1
row.ZIndex = 5
row.Parent = teammatesCard

local rowLayout = Instance.new("UIListLayout")
rowLayout.FillDirection = Enum.FillDirection.Horizontal
rowLayout.HorizontalAlignment = Enum.HorizontalAlignment.Center
rowLayout.VerticalAlignment = Enum.VerticalAlignment.Center
rowLayout.Padding = UDim.new(0, 26)
rowLayout.SortOrder = Enum.SortOrder.LayoutOrder
rowLayout.Parent = row

-- 队友卡片模板
local cardTpl = Instance.new("Frame")
cardTpl.Name = "TeammateCardTemplate"
cardTpl.Size = UDim2.fromOffset(196, 226)
cardTpl.BackgroundTransparency = 1
cardTpl.Visible = false
cardTpl.ZIndex = 5
cardTpl.Parent = teammatesCard

local avatarBox = Instance.new("Frame")
avatarBox.Name = "AvatarBox"
avatarBox.Size = UDim2.fromOffset(124, 124)
avatarBox.Position = UDim2.new(0.5, 0, 0, 4)
avatarBox.AnchorPoint = Vector2.new(0.5, 0)
avatarBox.BackgroundColor3 = Color3.fromRGB(58, 24, 78)
avatarBox.ZIndex = 6
avatarBox.Parent = cardTpl
AddCorner(avatarBox, 22)
AddScaledStroke(avatarBox, Color3.fromRGB(224, 184, 248), 0.025)

local avatarImg = Instance.new("ImageLabel")
avatarImg.Name = "AvatarImage"
avatarImg.Size = UDim2.fromScale(1, 1)
avatarImg.BackgroundTransparency = 1
avatarImg.ScaleType = Enum.ScaleType.Crop
avatarImg.ZIndex = 6
avatarImg.Parent = avatarBox
AddCorner(avatarImg, 22)

local agreedBadge = Instance.new("Frame")
agreedBadge.Name = "AgreedBadge"
agreedBadge.Size = UDim2.fromOffset(38, 38)
agreedBadge.Position = UDim2.new(1, 8, 0, -8)
agreedBadge.AnchorPoint = Vector2.new(1, 0)
agreedBadge.BackgroundColor3 = Color3.fromRGB(46, 204, 113)
agreedBadge.Visible = false
agreedBadge.ZIndex = 8
agreedBadge.Parent = avatarBox
local badgeCorner = Instance.new("UICorner")
badgeCorner.CornerRadius = UDim.new(1, 0)
badgeCorner.Parent = agreedBadge
AddScaledStroke(agreedBadge, Color3.fromRGB(255, 255, 255), 0.075)
MakeLabel(
	"CheckText",
	agreedBadge,
	UDim2.fromScale(1, 1),
	UDim2.fromScale(0.5, 0.5),
	Vector2.new(0.5, 0.5),
	24,
	FONT_HEAVY,
	Color3.fromRGB(255, 255, 255),
	"✓",
	0.06,
	Color3.fromRGB(22, 108, 56)
).ZIndex = 9

MakeLabel(
	"NameText",
	cardTpl,
	UDim2.fromOffset(188, 34),
	UDim2.new(0.5, 0, 0, 134),
	Vector2.new(0.5, 0),
	26,
	FONT_HEAVY,
	Color3.fromRGB(255, 255, 255),
	"Player",
	0.055
).ZIndex = 6

local friendBtn = Instance.new("ImageButton")
friendBtn.Name = "FriendButton"
friendBtn.Size = UDim2.fromOffset(168, 42)
friendBtn.Position = UDim2.new(0.5, 0, 0, 174)
friendBtn.AnchorPoint = Vector2.new(0.5, 0)
friendBtn.AutoButtonColor = false
friendBtn.BackgroundTransparency = 1
friendBtn.ZIndex = 6
friendBtn:SetAttribute("HasInteractionEffect", true)
friendBtn.Parent = cardTpl
local fbVis = Instance.new("Frame")
fbVis.Name = "VisualFrame"
fbVis.Size = UDim2.fromScale(1, 1)
fbVis.Position = UDim2.fromScale(0.5, 0.5)
fbVis.AnchorPoint = Vector2.new(0.5, 0.5)
fbVis.BackgroundColor3 = Color3.fromRGB(72, 194, 58)
fbVis.ZIndex = 6
fbVis.Parent = friendBtn
local fbScale = Instance.new("UIScale")
fbScale.Parent = fbVis
AddCorner(fbVis, 18)
AddScaledStroke(fbVis, Color3.fromRGB(36, 98, 28), 0.045)
MakeLabel(
	"ButtonLabel",
	fbVis,
	UDim2.new(1, -16, 1, -8),
	UDim2.fromScale(0.5, 0.5),
	Vector2.new(0.5, 0.5),
	22,
	FONT_HEAVY,
	Color3.fromRGB(255, 255, 255),
	"ADD FRIEND",
	0.055
).ZIndex = 7

-- 底部双按钮区
local buttonsRow = Instance.new("Frame")
buttonsRow.Name = "ButtonsRow"
buttonsRow.Size = UDim2.fromOffset(740, 92)
buttonsRow.Position = UDim2.new(0.5, 0, 1, -76)
buttonsRow.AnchorPoint = Vector2.new(0.5, 0.5)
buttonsRow.BackgroundTransparency = 1
buttonsRow.ZIndex = 5
buttonsRow.Parent = panel

local lobbyBtn = Instance.new("ImageButton")
lobbyBtn.Name = "LobbyButton"
lobbyBtn.Size = UDim2.fromOffset(232, 86)
lobbyBtn.Position = UDim2.new(0, 0, 0.5, 0)
lobbyBtn.AnchorPoint = Vector2.new(0, 0.5)
lobbyBtn.AutoButtonColor = false
lobbyBtn.BackgroundTransparency = 1
lobbyBtn.ZIndex = 5
lobbyBtn:SetAttribute("HasInteractionEffect", true)
lobbyBtn.Parent = buttonsRow
local lbVis = Instance.new("Frame")
lbVis.Name = "VisualFrame"
lbVis.Size = UDim2.fromScale(1, 1)
lbVis.Position = UDim2.fromScale(0.5, 0.5)
lbVis.AnchorPoint = Vector2.new(0.5, 0.5)
lbVis.BackgroundColor3 = Color3.fromRGB(118, 66, 168)
lbVis.ZIndex = 5
lbVis.Parent = lobbyBtn
local lbScale = Instance.new("UIScale")
lbScale.Parent = lbVis
AddCorner(lbVis, 24)
AddScaledStroke(lbVis, Color3.fromRGB(68, 28, 98), 0.028)
MakeLabel(
	"ButtonLabel",
	lbVis,
	UDim2.new(1, -24, 1, -12),
	UDim2.fromScale(0.5, 0.5),
	Vector2.new(0.5, 0.5),
	28,
	FONT_HEAVY,
	Color3.fromRGB(255, 255, 255),
	"RETURN TO LOBBY",
	0.055
).ZIndex = 6

local rematchBtn = Instance.new("ImageButton")
rematchBtn.Name = "RematchButton"
rematchBtn.Size = UDim2.fromOffset(484, 86)
rematchBtn.Position = UDim2.new(1, 0, 0.5, 0)
rematchBtn.AnchorPoint = Vector2.new(1, 0.5)
rematchBtn.AutoButtonColor = false
rematchBtn.BackgroundTransparency = 1
rematchBtn.ZIndex = 5
rematchBtn:SetAttribute("HasInteractionEffect", true)
rematchBtn.Parent = buttonsRow
local rbVis = Instance.new("Frame")
rbVis.Name = "VisualFrame"
rbVis.Size = UDim2.fromScale(1, 1)
rbVis.Position = UDim2.fromScale(0.5, 0.5)
rbVis.AnchorPoint = Vector2.new(0.5, 0.5)
rbVis.BackgroundColor3 = Color3.fromRGB(255, 190, 40)
rbVis.ZIndex = 5
rbVis.Parent = rematchBtn
local rbScale = Instance.new("UIScale")
rbScale.Parent = rbVis
AddCorner(rbVis, 24)
AddScaledStroke(rbVis, Color3.fromRGB(110, 48, 16), 0.025)
MakeLabel(
	"MainText",
	rbVis,
	UDim2.new(1, -28, 0, 40),
	UDim2.new(0.5, 0, 0, 8),
	Vector2.new(0.5, 0),
	32,
	FONT_HEAVY,
	Color3.fromRGB(255, 255, 255),
	"PLAY AGAIN WITH TEAM",
	0.055
).ZIndex = 6
MakeLabel(
	"SubText",
	rbVis,
	UDim2.new(1, -28, 0, 28),
	UDim2.new(0.5, 0, 1, -8),
	Vector2.new(0.5, 1),
	22,
	FONT_BOLD,
	Color3.fromRGB(255, 244, 210),
	"AGREED 0/0",
	0.055
).ZIndex = 6

local resettingBar = Instance.new("Frame")
resettingBar.Name = "ResettingBar"
resettingBar.Size = UDim2.fromOffset(740, 86)
resettingBar.Position = UDim2.new(0.5, 0, 1, -76)
resettingBar.AnchorPoint = Vector2.new(0.5, 0.5)
resettingBar.BackgroundColor3 = Color3.fromRGB(118, 66, 168)
resettingBar.Visible = false
resettingBar.ZIndex = 5
resettingBar.Parent = panel
AddCorner(resettingBar, 24)
AddScaledStroke(resettingBar, Color3.fromRGB(178, 120, 224), 0.022)
MakeLabel(
	"ResettingText",
	resettingBar,
	UDim2.new(1, -32, 1, -12),
	UDim2.fromScale(0.5, 0.5),
	Vector2.new(0.5, 0.5),
	28,
	FONT_HEAVY,
	Color3.fromRGB(255, 255, 255),
	"RESETTING SHIFT TO DAY 1...",
	0.055
).ZIndex = 6

MakeLabel(
	"ErrorText",
	panel,
	UDim2.fromOffset(740, 30),
	UDim2.new(0.5, 0, 1, -18),
	Vector2.new(0.5, 0.5),
	20,
	FONT_BOLD,
	Color3.fromRGB(255, 130, 145),
	"",
	0.05
).ZIndex = 6
panel:FindFirstChild("ErrorText").Visible = false

root.Parent = uiFolder

-- 同步补充 QuickCommandFrame 的「测试胜利」按钮
local qc = uiFolder:FindFirstChild("QuickCommandFrame")
local pageGen = if qc then qc:FindFirstChild("Page_General", true) else nil
if pageGen then
	local oldVic = pageGen:FindFirstChild("Btn_victory")
	if oldVic then
		oldVic:Destroy()
	end
	local wipeBtn = pageGen:FindFirstChild("Btn_wipe")
	if wipeBtn and wipeBtn:IsA("TextButton") then
		local vicBtn = wipeBtn:Clone()
		vicBtn.Name = "Btn_victory"
		vicBtn:SetAttribute("CommandName", "horror")
		vicBtn:SetAttribute("CommandArgs", "victory")
		vicBtn.BackgroundColor3 = Color3.fromRGB(130, 96, 28)
		local stroke = vicBtn:FindFirstChildOfClass("UIStroke")
		if stroke then
			stroke.Color = Color3.fromRGB(255, 210, 92)
		end
		local lbl = vicBtn:FindFirstChild("Label")
		if lbl and lbl:IsA("TextLabel") then
			lbl.Text = "测试胜利"
		end
		vicBtn.Parent = pageGen
	end
end

return "BUILT SettlementWindow + QuickCommand Victory Button"
