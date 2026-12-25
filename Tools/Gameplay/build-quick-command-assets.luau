-- Edit 资源构建器：幂等创建公共快捷命令网络事件与 QuickCommandFrame 中文 UI 模板，并清理旧 HorrorDebugFrame
assert(not game:GetService("RunService"):IsRunning(), "Edit mode required")
assert(game.PlaceId == 91202462830255, "DemonShop Game Edit required")

local RS = game:GetService("ReplicatedStorage")

local function EnsureFolder(parent: Instance, name: string): Folder
	local existing = parent:FindFirstChild(name)
	if existing then
		assert(existing:IsA("Folder"), name .. " must be a Folder")
		return existing
	end
	local folder = Instance.new("Folder")
	folder.Name = name
	folder.Parent = parent
	return folder
end

local function ReplaceChild(parent: Instance, name: string, creator: () -> Instance): Instance
	local existing = parent:FindFirstChild(name)
	if existing then
		existing:Destroy()
	end
	local created = creator()
	created.Name = name
	created.Parent = parent
	return created
end

local function AddTextStroke(label: TextLabel, thickness: number?, color: Color3?): UIStroke
	local stroke = Instance.new("UIStroke")
	stroke.StrokeSizingMode = Enum.StrokeSizingMode.ScaledSize
	stroke.Thickness = thickness or 0.055
	stroke.Color = color or Color3.fromRGB(16, 12, 24)
	stroke.Parent = label
	return stroke
end

local function AddContainerStroke(obj: GuiObject, thickness: number?, color: Color3?, transparency: number?): UIStroke
	local stroke = Instance.new("UIStroke")
	stroke.StrokeSizingMode = Enum.StrokeSizingMode.ScaledSize
	stroke.Thickness = thickness or 0.015
	stroke.Color = color or Color3.fromRGB(255, 255, 255)
	stroke.Transparency = transparency or 0.4
	stroke.Parent = obj
	return stroke
end

local function MakeSingleLineLabel(name: string, designSize: number, size: UDim2, pos: UDim2, color: Color3?, font: Enum.Font?): TextLabel
	local lbl = Instance.new("TextLabel")
	lbl.Name = name
	lbl.BackgroundTransparency = 1
	lbl.Size = size
	lbl.Position = pos
	lbl.Font = font or Enum.Font.BuilderSansExtraBold
	lbl.TextSize = designSize
	lbl:SetAttribute("DesignTextSize", designSize)
	lbl.TextScaled = false
	lbl.TextWrapped = false
	lbl.TextColor3 = color or Color3.new(1, 1, 1)
	lbl.Text = ""
	lbl.AutoLocalize = false
	AddTextStroke(lbl, 0.05)
	return lbl
end

-- 1. RemoteEvents
local remotesFolder = EnsureFolder(RS, "RemoteEvents")
for _, eventName in { "QuickCommandRequest", "QuickCommandNotify" } do
	if not remotesFolder:FindFirstChild(eventName) then
		local ev = Instance.new("RemoteEvent")
		ev.Name = eventName
		ev.Parent = remotesFolder
	end
end

-- 2. ReplicatedStorage.UI 模板构建（清理旧 HorrorDebugFrame，重建 QuickCommandFrame）
local uiRoot = EnsureFolder(RS, "UI")
local legacyFrame = uiRoot:FindFirstChild("HorrorDebugFrame")
if legacyFrame then
	legacyFrame:Destroy()
end

type ActionSpec = {
	id: string,
	text: string,
	cmd: string,
	args: string,
	toggleKey: string?,
	dangerStyle: boolean?,
	localAction: string?,
	accentStyle: string?,
}

local function MakeStyledButton(
	name: string,
	size: UDim2,
	pos: UDim2,
	bgColor: Color3,
	strokeColor: Color3,
	text: string,
	designSize: number,
	zIndex: number
): TextButton
	local btn = Instance.new("TextButton")
	btn.Name = name
	btn.Size = size
	btn.Position = pos
	btn.BackgroundColor3 = bgColor
	btn.BorderSizePixel = 0
	btn.Text = ""
	btn.AutoButtonColor = true
	btn.AutoLocalize = false
	btn.ZIndex = zIndex
	local corner = Instance.new("UICorner")
	corner.CornerRadius = UDim.new(0, 10)
	corner.Parent = btn
	AddContainerStroke(btn, 0.025, strokeColor, 0.3)

	local label = MakeSingleLineLabel("Label", designSize, UDim2.fromScale(1, 1), UDim2.fromScale(0, 0), Color3.fromRGB(245, 244, 255))
	label.Text = text
	label.ZIndex = zIndex + 1
	label.Parent = btn
	return btn
end

ReplaceChild(uiRoot, "QuickCommandFrame", function(): Instance
	local root = Instance.new("Frame")
	root.AnchorPoint = Vector2.new(1, 0)
	root.Position = UDim2.fromOffset(1896, 110)
	root.Size = UDim2.fromOffset(540, 48)
	root.BackgroundTransparency = 1
	root.ZIndex = 160

	local toggle = MakeStyledButton(
		"ToggleButton",
		UDim2.fromOffset(156, 44),
		UDim2.fromScale(1, 0),
		Color3.fromRGB(48, 26, 72),
		Color3.fromRGB(210, 130, 255),
		"快捷命令",
		22,
		161
	)
	toggle.AnchorPoint = Vector2.new(1, 0)
	toggle.Parent = root

	local panel = Instance.new("Frame")
	panel.Name = "PanelFrame"
	panel.AnchorPoint = Vector2.new(1, 0)
	panel.Position = UDim2.fromOffset(540, 52)
	panel.Size = UDim2.fromOffset(540, 736)
	panel.BackgroundColor3 = Color3.fromRGB(18, 16, 28)
	panel.BackgroundTransparency = 0.08
	panel.BorderSizePixel = 0
	panel.Visible = false
	panel.Active = true
	panel.ZIndex = 161
	local pCorner = Instance.new("UICorner")
	pCorner.CornerRadius = UDim.new(0, 14)
	pCorner.Parent = panel
	AddContainerStroke(panel, 0.012, Color3.fromRGB(190, 120, 255), 0.25)
	panel.Parent = root

	-- 顶栏标题与收起按钮
	local header = Instance.new("Frame")
	header.Name = "HeaderBar"
	header.Position = UDim2.fromOffset(12, 12)
	header.Size = UDim2.fromOffset(516, 44)
	header.BackgroundTransparency = 1
	header.ZIndex = 162
	header.Parent = panel

	local title = MakeSingleLineLabel("TitleText", 24, UDim2.fromOffset(224, 40), UDim2.fromOffset(4, 2), Color3.fromRGB(245, 232, 255))
	title.TextXAlignment = Enum.TextXAlignment.Left
	title.Text = "公共快捷命令"
	title.ZIndex = 163
	title.Parent = header

	local closeBtn = MakeStyledButton(
		"CloseButton",
		UDim2.fromOffset(88, 36),
		UDim2.fromOffset(428, 4),
		Color3.fromRGB(64, 42, 82),
		Color3.fromRGB(205, 145, 255),
		"收起",
		20,
		163
	)
	closeBtn.Parent = header

	-- 分类 Tab 栏
	local tabsBar = Instance.new("Frame")
	tabsBar.Name = "TabsBar"
	tabsBar.Position = UDim2.fromOffset(12, 64)
	tabsBar.Size = UDim2.fromOffset(516, 42)
	tabsBar.BackgroundTransparency = 1
	tabsBar.ZIndex = 162
	tabsBar.Parent = panel

	local tabSpecs = {
		{ name = "Tab_General", key = "General", text = "通用", x = 0 },
		{ name = "Tab_Horror", key = "Horror", text = "昼夜事件", x = 132 },
		{ name = "Tab_Combat", key = "Combat", text = "怪物战斗", x = 264 },
		{ name = "Tab_WhiteBody", key = "WhiteBody", text = "白膜", x = 396 },
	}
	for idx, spec in tabSpecs do
		local isFirst = idx == 1
		local tabBtn = MakeStyledButton(
			spec.name,
			UDim2.fromOffset(120, 40),
			UDim2.fromOffset(spec.x, 1),
			if isFirst then Color3.fromRGB(115, 62, 175) else Color3.fromRGB(36, 30, 52),
			if isFirst then Color3.fromRGB(225, 170, 255) else Color3.fromRGB(130, 110, 165),
			spec.text,
			20,
			163
		)
		tabBtn:SetAttribute("TabKey", spec.key)
		tabBtn.Parent = tabsBar
	end

	-- 分页按钮容器
	local pagesContainer = Instance.new("Frame")
	pagesContainer.Name = "PagesContainer"
	pagesContainer.Position = UDim2.fromOffset(12, 116)
	pagesContainer.Size = UDim2.fromOffset(516, 334)
	pagesContainer.BackgroundTransparency = 1
	pagesContainer.ZIndex = 162
	pagesContainer.Parent = panel

	local pageActions: { [string]: { ActionSpec } } = {
		General = {
			{ id = "coins10000", text = "金币 +1万", cmd = "addcoins", args = "10000" },
			{ id = "carrybody", text = "携带白膜 +1", cmd = "carrybody", args = "" },
			{ id = "carryPainted", text = "携带符文白膜 +1", cmd = "carrybody", args = "painted" },
			{ id = "nextcustomer", text = "切换下一位客人", cmd = "customer", args = "next" },
			{ id = "solonowipe", text = "单人免团灭：关", cmd = "horror", args = "solonowipe", toggleKey = "SoloNoWipe" },
			{ id = "hitbox", text = "怪物碰撞盒：关", cmd = "horror", args = "hitbox", toggleKey = "Hitbox" },
			{ id = "lockhp", text = "锁血：关", cmd = "lockhp", args = "", toggleKey = "HealthLock" },
			{ id = "resettutorial", text = "重置引导", cmd = "tutorial", args = "reset" },
			{ id = "previewOpening", text = "预览开局动画", cmd = "", args = "", localAction = "PreviewOpening" },
			{ id = "previewFinale", text = "预览通关动画", cmd = "", args = "", localAction = "PreviewFinale" },
			{ id = "victory", text = "测试胜利", cmd = "horror", args = "victory", accentStyle = "gold" },
			{ id = "wipe", text = "强制团灭重置", cmd = "horror", args = "wipe", dangerStyle = true },
		},
		Horror = {
			{ id = "nextday", text = "下一天", cmd = "horror", args = "nextday" },
			{ id = "day", text = "切换白天", cmd = "horror", args = "day" },
			{ id = "night", text = "切换黑夜", cmd = "horror", args = "night" },
			{ id = "time5", text = "本阶段剩 5 秒", cmd = "horror", args = "time 5" },
			{ id = "danger20", text = "黑雾危险 +20 秒", cmd = "horror", args = "danger 20" },
			{ id = "ritual", text = "召唤墙面法阵", cmd = "horror", args = "ritual" },
			{ id = "progress90", text = "法阵进度 90%", cmd = "horror", args = "progress 90" },
			{ id = "progress0", text = "清除墙面法阵", cmd = "horror", args = "progress 0" },
			{ id = "egg", text = "生成尸蛋", cmd = "horror", args = "egg" },
			{ id = "egg10", text = "尸蛋孵化剩 10 秒", cmd = "horror", args = "egg 10" },
		},
		Combat = {
			{ id = "killegg", text = "击破尸蛋", cmd = "horror", args = "kill egg" },
			{ id = "killA", text = "击杀怪物 A", cmd = "horror", args = "kill a" },
			{ id = "killB", text = "击杀怪物 B", cmd = "horror", args = "kill b" },
			{ id = "killC", text = "击杀怪物 C", cmd = "horror", args = "kill c" },
			{ id = "killAll", text = "清空全部怪物与蛋", cmd = "horror", args = "kill all", dangerStyle = true },
			{ id = "hpA1", text = "怪物 A 残血(1)", cmd = "horror", args = "hp a 1" },
			{ id = "hpB1", text = "怪物 B 残血(1)", cmd = "horror", args = "hp b 1" },
			{ id = "hpC1", text = "怪物 C 残血(1)", cmd = "horror", args = "hp c 1" },
			{ id = "hpEgg1", text = "尸蛋残血(1)", cmd = "horror", args = "hp egg 1" },
		},
		WhiteBody = {
			{ id = "spawnNormal", text = "生成普通白膜", cmd = "spawnbody", args = "1" },
			{ id = "spawnGold", text = "生成黄金白膜", cmd = "spawnbody", args = "2" },
			{ id = "spawnDiamond", text = "生成钻石白膜", cmd = "spawnbody", args = "3" },
			{ id = "carryNormal", text = "携带普通白膜", cmd = "carrybody", args = "1" },
			{ id = "carryGold", text = "携带黄金白膜", cmd = "carrybody", args = "2" },
			{ id = "carryDiamond", text = "携带钻石白膜", cmd = "carrybody", args = "3" },
			{ id = "carryPaintedNormal", text = "携带普通符文白膜", cmd = "carrybody", args = "1 painted" },
			{ id = "carryPaintedGold", text = "携带黄金符文白膜", cmd = "carrybody", args = "2 painted" },
			{ id = "carryPaintedDiamond", text = "携带钻石符文白膜", cmd = "carrybody", args = "3 painted" },
		},
	}

	for _, key in { "General", "Horror", "Combat", "WhiteBody" } do
		local page = Instance.new("Frame")
		page.Name = "Page_" .. key
		page.Size = UDim2.fromScale(1, 1)
		page.BackgroundTransparency = 1
		page.Visible = key == "General"
		page:SetAttribute("PageKey", key)
		page.ZIndex = 162
		page.Parent = pagesContainer

		local grid = Instance.new("UIGridLayout")
		grid.CellSize = UDim2.fromOffset(252, 46)
		grid.CellPadding = UDim2.fromOffset(12, 10)
		grid.SortOrder = Enum.SortOrder.LayoutOrder
		grid.Parent = page

		for idx, spec in pageActions[key] do
			local bg = if spec.dangerStyle
				then Color3.fromRGB(108, 36, 54)
				elseif spec.accentStyle == "gold" then Color3.fromRGB(130, 96, 28)
				else Color3.fromRGB(48, 38, 72)
			local stroke = if spec.dangerStyle
				then Color3.fromRGB(255, 115, 135)
				elseif spec.accentStyle == "gold" then Color3.fromRGB(255, 215, 110)
				else Color3.fromRGB(165, 125, 235)
			local btn = MakeStyledButton("Btn_" .. spec.id, UDim2.fromOffset(252, 46), UDim2.new(), bg, stroke, spec.text, 20, 163)
			btn.LayoutOrder = idx
			if spec.cmd ~= "" then
				btn:SetAttribute("CommandName", spec.cmd)
				btn:SetAttribute("CommandArgs", spec.args)
			end
			if spec.localAction then
				btn:SetAttribute("LocalAction", spec.localAction)
			end
			if spec.toggleKey then
				btn:SetAttribute("ToggleKey", spec.toggleKey)
			end
			if spec.dangerStyle then
				btn:SetAttribute("DangerStyle", true)
			end
			btn.Parent = page
		end
	end

	-- 快捷命令输入栏
	local inputBar = Instance.new("Frame")
	inputBar.Name = "CommandInputBar"
	inputBar.Position = UDim2.fromOffset(12, 458)
	inputBar.Size = UDim2.fromOffset(516, 42)
	inputBar.BackgroundTransparency = 1
	inputBar.ZIndex = 162
	inputBar.Parent = panel

	local textBox = Instance.new("TextBox")
	textBox.Name = "CommandTextBox"
	textBox.Position = UDim2.fromOffset(0, 0)
	textBox.Size = UDim2.fromOffset(416, 42)
	textBox.BackgroundColor3 = Color3.fromRGB(12, 11, 20)
	textBox.BorderSizePixel = 0
	textBox.Font = Enum.Font.BuilderSansBold
	textBox.TextSize = 18
	textBox.TextScaled = false
	textBox.TextWrapped = false
	textBox.TextColor3 = Color3.fromRGB(240, 240, 255)
	textBox.PlaceholderColor3 = Color3.fromRGB(145, 140, 170)
	textBox.PlaceholderText = "输入命令，如 /AddCoins 5000 或 hp a 50"
	textBox.Text = ""
	textBox.ClearTextOnFocus = false
	textBox.TextXAlignment = Enum.TextXAlignment.Left
	textBox.AutoLocalize = false
	textBox.ZIndex = 163
	local boxCorner = Instance.new("UICorner")
	boxCorner.CornerRadius = UDim.new(0, 9)
	boxCorner.Parent = textBox
	AddContainerStroke(textBox, 0.025, Color3.fromRGB(140, 115, 195), 0.35)
	local boxPad = Instance.new("UIPadding")
	boxPad.PaddingLeft = UDim.new(0, 10)
	boxPad.PaddingRight = UDim.new(0, 10)
	boxPad.Parent = textBox
	textBox.Parent = inputBar

	local execBtn = MakeStyledButton(
		"ExecuteButton",
		UDim2.fromOffset(90, 42),
		UDim2.fromOffset(426, 0),
		Color3.fromRGB(84, 128, 72),
		Color3.fromRGB(155, 245, 140),
		"执行",
		20,
		163
	)
	execBtn.Parent = inputBar

	-- 最近一次执行结果反馈条
	local feedbackBar = Instance.new("Frame")
	feedbackBar.Name = "FeedbackBar"
	feedbackBar.Position = UDim2.fromOffset(12, 508)
	feedbackBar.Size = UDim2.fromOffset(516, 34)
	feedbackBar.BackgroundColor3 = Color3.fromRGB(26, 24, 38)
	feedbackBar.BorderSizePixel = 0
	feedbackBar.ZIndex = 162
	local fbCorner = Instance.new("UICorner")
	fbCorner.CornerRadius = UDim.new(0, 8)
	fbCorner.Parent = feedbackBar
	AddContainerStroke(feedbackBar, 0.02, Color3.fromRGB(120, 110, 160), 0.45)
	feedbackBar.Parent = panel

	local feedbackLabel = MakeSingleLineLabel("FeedbackText", 18, UDim2.fromOffset(516, 34), UDim2.fromOffset(0, 0), Color3.fromRGB(185, 230, 255), Enum.Font.BuilderSansBold)
	feedbackLabel.TextXAlignment = Enum.TextXAlignment.Left
	feedbackLabel.Text = "就绪：点击按钮或输入快捷命令"
	feedbackLabel.ZIndex = 163
	local fbPad = Instance.new("UIPadding")
	fbPad.PaddingLeft = UDim.new(0, 10)
	fbPad.PaddingRight = UDim.new(0, 10)
	fbPad.Parent = feedbackLabel
	feedbackLabel.Parent = feedbackBar

	-- 中文状态监控区
	local statusBox = Instance.new("Frame")
	statusBox.Name = "StatusBox"
	statusBox.Position = UDim2.fromOffset(12, 550)
	statusBox.Size = UDim2.fromOffset(516, 174)
	statusBox.BackgroundColor3 = Color3.fromRGB(12, 12, 20)
	statusBox.BackgroundTransparency = 0.15
	statusBox.BorderSizePixel = 0
	statusBox.ZIndex = 162
	local stCorner = Instance.new("UICorner")
	stCorner.CornerRadius = UDim.new(0, 10)
	stCorner.Parent = statusBox
	AddContainerStroke(statusBox, 0.015, Color3.fromRGB(110, 150, 140), 0.45)
	statusBox.Parent = panel

	local status = Instance.new("TextLabel")
	status.Name = "StatusText"
	status.Size = UDim2.fromScale(1, 1)
	status.BackgroundTransparency = 1
	status.Font = Enum.Font.BuilderSansBold
	status.TextSize = 18
	status.TextScaled = false
	status.TextWrapped = true
	status.TextXAlignment = Enum.TextXAlignment.Left
	status.TextYAlignment = Enum.TextYAlignment.Top
	status.TextColor3 = Color3.fromRGB(205, 245, 215)
	status.Text = "状态加载中..."
	status.AutoLocalize = false
	status.ZIndex = 163
	local pad = Instance.new("UIPadding")
	pad.PaddingLeft = UDim.new(0, 10)
	pad.PaddingRight = UDim.new(0, 10)
	pad.PaddingTop = UDim.new(0, 8)
	pad.PaddingBottom = UDim.new(0, 8)
	pad.Parent = status
	status.Parent = statusBox

	return root
end)

return "OK: Built QuickCommandRequest/QuickCommandNotify and ReplicatedStorage.UI.QuickCommandFrame"
