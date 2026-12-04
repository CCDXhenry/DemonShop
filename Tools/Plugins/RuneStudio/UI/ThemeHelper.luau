-- Studio 插件主题色与常用表单控件工厂（按钮、滑条/数值框、颜色行、弹窗）
--!strict

local ThemeHelper = {}

export type Palette = {
	bg: Color3,
	panel: Color3,
	card: Color3,
	input: Color3,
	border: Color3,
	text: Color3,
	dimText: Color3,
	accent: Color3,
	accentText: Color3,
	warn: Color3,
	danger: Color3,
	ok: Color3,
}

function ThemeHelper.GetPalette(): Palette
	local isDark = true
	local ok, theme = pcall(function()
		return settings().Studio.Theme
	end)
	if ok and theme then
		local bg = theme:GetColor(Enum.StudioStyleGuideColor.MainBackground)
		isDark = (bg.R + bg.G + bg.B) / 3 < 0.5
	end
	if isDark then
		return {
			bg = Color3.fromRGB(30, 32, 38),
			panel = Color3.fromRGB(38, 41, 49),
			card = Color3.fromRGB(46, 50, 60),
			input = Color3.fromRGB(24, 26, 31),
			border = Color3.fromRGB(64, 68, 80),
			text = Color3.fromRGB(236, 239, 244),
			dimText = Color3.fromRGB(160, 168, 184),
			accent = Color3.fromRGB(122, 86, 235),
			accentText = Color3.fromRGB(255, 255, 255),
			warn = Color3.fromRGB(240, 178, 56),
			danger = Color3.fromRGB(228, 76, 86),
			ok = Color3.fromRGB(72, 206, 134),
		}
	else
		return {
			bg = Color3.fromRGB(240, 242, 246),
			panel = Color3.fromRGB(250, 251, 253),
			card = Color3.fromRGB(255, 255, 255),
			input = Color3.fromRGB(235, 238, 244),
			border = Color3.fromRGB(205, 210, 222),
			text = Color3.fromRGB(32, 36, 44),
			dimText = Color3.fromRGB(100, 108, 124),
			accent = Color3.fromRGB(105, 72, 215),
			accentText = Color3.fromRGB(255, 255, 255),
			warn = Color3.fromRGB(204, 136, 16),
			danger = Color3.fromRGB(204, 54, 64),
			ok = Color3.fromRGB(36, 158, 96),
		}
	end
end

function ThemeHelper.Corner(parent: GuiObject, radius: number?): UICorner
	local c = Instance.new("UICorner")
	c.CornerRadius = UDim.new(0, radius or 6)
	c.Parent = parent
	return c
end

function ThemeHelper.Stroke(parent: GuiObject, color: Color3, thickness: number?): UIStroke
	local s = Instance.new("UIStroke")
	s.Color = color
	s.Thickness = thickness or 1
	s.ApplyStrokeMode = Enum.ApplyStrokeMode.Border
	s.Parent = parent
	return s
end

function ThemeHelper.MakeButton(parent: GuiObject, text: string, bg: Color3, fg: Color3, height: number?): TextButton
	local btn = Instance.new("TextButton")
	btn.Size = UDim2.new(1, 0, 0, height or 28)
	btn.BackgroundColor3 = bg
	btn.BorderSizePixel = 0
	btn.Font = Enum.Font.GothamMedium
	btn.TextSize = 12
	btn.TextColor3 = fg
	btn.Text = text
	btn.AutoButtonColor = true
	btn.Parent = parent
	ThemeHelper.Corner(btn, 5)
	return btn
end

function ThemeHelper.MakeSectionLabel(parent: GuiObject, text: string, pal: Palette): TextLabel
	local lbl = Instance.new("TextLabel")
	lbl.Size = UDim2.new(1, 0, 0, 22)
	lbl.BackgroundTransparency = 1
	lbl.Font = Enum.Font.GothamBold
	lbl.TextSize = 12
	lbl.TextXAlignment = Enum.TextXAlignment.Left
	lbl.TextColor3 = pal.text
	lbl.Text = text
	lbl.Parent = parent
	return lbl
end

function ThemeHelper.MakeNumberRow(
	parent: GuiObject,
	label: string,
	initial: number,
	minVal: number,
	maxVal: number,
	decimals: number,
	pal: Palette,
	onChanged: (number) -> ()
): ((number) -> ())
	local row = Instance.new("Frame")
	row.Size = UDim2.new(1, 0, 0, 26)
	row.BackgroundTransparency = 1
	row.Parent = parent

	local lbl = Instance.new("TextLabel")
	lbl.Size = UDim2.new(0.56, -4, 1, 0)
	lbl.BackgroundTransparency = 1
	lbl.Font = Enum.Font.Gotham
	lbl.TextSize = 12
	lbl.TextXAlignment = Enum.TextXAlignment.Left
	lbl.TextTruncate = Enum.TextTruncate.AtEnd
	lbl.TextColor3 = pal.dimText
	lbl.Text = label
	lbl.Parent = row

	local box = Instance.new("TextBox")
	box.Size = UDim2.new(0.44, 0, 1, -2)
	box.Position = UDim2.new(0.56, 0, 0, 1)
	box.BackgroundColor3 = pal.input
	box.BorderSizePixel = 0
	box.Font = Enum.Font.Code
	box.TextSize = 12
	box.TextColor3 = pal.text
	box.ClearTextOnFocus = false
	box.Parent = row
	ThemeHelper.Corner(box, 4)
	ThemeHelper.Stroke(box, pal.border, 1)

	local fmt = "%." .. tostring(decimals) .. "f"
	local current = math.clamp(initial, minVal, maxVal)
	box.Text = string.format(fmt, current)

	box.FocusLost:Connect(function()
		local parsed = tonumber(box.Text)
		if parsed and parsed == parsed then
			current = math.clamp(parsed, minVal, maxVal)
			onChanged(current)
		end
		box.Text = string.format(fmt, current)
	end)

	return function(nextVal: number)
		current = math.clamp(nextVal, minVal, maxVal)
		box.Text = string.format(fmt, current)
	end
end

function ThemeHelper.MakeToggleRow(
	parent: GuiObject,
	label: string,
	initial: boolean,
	pal: Palette,
	onChanged: (boolean) -> ()
): ((boolean) -> ())
	local row = Instance.new("Frame")
	row.Size = UDim2.new(1, 0, 0, 26)
	row.BackgroundTransparency = 1
	row.Parent = parent

	local lbl = Instance.new("TextLabel")
	lbl.Size = UDim2.new(0.68, -4, 1, 0)
	lbl.BackgroundTransparency = 1
	lbl.Font = Enum.Font.Gotham
	lbl.TextSize = 12
	lbl.TextXAlignment = Enum.TextXAlignment.Left
	lbl.TextColor3 = pal.dimText
	lbl.Text = label
	lbl.Parent = row

	local btn = Instance.new("TextButton")
	btn.Size = UDim2.new(0.32, 0, 1, -2)
	btn.Position = UDim2.new(0.68, 0, 0, 1)
	btn.BorderSizePixel = 0
	btn.Font = Enum.Font.GothamBold
	btn.TextSize = 11
	btn.Parent = row
	ThemeHelper.Corner(btn, 4)

	local state = initial
	local function Render()
		btn.BackgroundColor3 = if state then pal.accent else pal.input
		btn.TextColor3 = if state then pal.accentText else pal.dimText
		btn.Text = if state then "开启" else "关闭"
	end
	Render()

	btn.MouseButton1Click:Connect(function()
		state = not state
		Render()
		onChanged(state)
	end)

	return function(nextState: boolean)
		state = nextState
		Render()
	end
end

function ThemeHelper.MakeColorRow(
	parent: GuiObject,
	label: string,
	initial: Color3,
	pal: Palette,
	onChanged: (Color3) -> ()
): ((Color3) -> ())
	local row = Instance.new("Frame")
	row.Size = UDim2.new(1, 0, 0, 26)
	row.BackgroundTransparency = 1
	row.Parent = parent

	local lbl = Instance.new("TextLabel")
	lbl.Size = UDim2.new(0.42, -4, 1, 0)
	lbl.BackgroundTransparency = 1
	lbl.Font = Enum.Font.Gotham
	lbl.TextSize = 12
	lbl.TextXAlignment = Enum.TextXAlignment.Left
	lbl.TextColor3 = pal.dimText
	lbl.Text = label
	lbl.Parent = row

	local swatch = Instance.new("Frame")
	swatch.Size = UDim2.new(0, 22, 0, 22)
	swatch.Position = UDim2.new(0.42, 0, 0, 2)
	swatch.BorderSizePixel = 0
	swatch.Parent = row
	ThemeHelper.Corner(swatch, 4)
	ThemeHelper.Stroke(swatch, pal.border, 1)

	local box = Instance.new("TextBox")
	box.Size = UDim2.new(0.58, -28, 1, -2)
	box.Position = UDim2.new(0.42, 28, 0, 1)
	box.BackgroundColor3 = pal.input
	box.BorderSizePixel = 0
	box.Font = Enum.Font.Code
	box.TextSize = 11
	box.TextColor3 = pal.text
	box.ClearTextOnFocus = false
	box.PlaceholderText = "R,G,B"
	box.Parent = row
	ThemeHelper.Corner(box, 4)
	ThemeHelper.Stroke(box, pal.border, 1)

	local current = initial
	local function Render()
		swatch.BackgroundColor3 = current
		box.Text = string.format(
			"%d, %d, %d",
			math.round(current.R * 255),
			math.round(current.G * 255),
			math.round(current.B * 255)
		)
	end
	Render()

	box.FocusLost:Connect(function()
		local rStr, gStr, bStr = string.match(box.Text, "^%s*(%d+)%s*,%s*(%d+)%s*,%s*(%d+)%s*$")
		if rStr and gStr and bStr then
			local r = math.clamp(tonumber(rStr) or 255, 0, 255)
			local g = math.clamp(tonumber(gStr) or 255, 0, 255)
			local b = math.clamp(tonumber(bStr) or 255, 0, 255)
			current = Color3.fromRGB(r, g, b)
			onChanged(current)
		end
		Render()
	end)

	return function(nextColor: Color3)
		current = nextColor
		Render()
	end
end

function ThemeHelper.ShowExportModal(root: GuiObject, title: string, content: string, pal: Palette): ()
	local existing = root:FindFirstChild("__ExportModal")
	if existing then
		existing:Destroy()
	end
	local overlay = Instance.new("Frame")
	overlay.Name = "__ExportModal"
	overlay.Size = UDim2.fromScale(1, 1)
	overlay.BackgroundColor3 = Color3.new(0, 0, 0)
	overlay.BackgroundTransparency = 0.45
	overlay.ZIndex = 50
	overlay.Parent = root

	local card = Instance.new("Frame")
	card.Size = UDim2.new(0.86, 0, 0.78, 0)
	card.Position = UDim2.fromScale(0.07, 0.11)
	card.BackgroundColor3 = pal.panel
	card.ZIndex = 51
	card.Parent = overlay
	ThemeHelper.Corner(card, 8)
	ThemeHelper.Stroke(card, pal.border, 1)

	local head = Instance.new("TextLabel")
	head.Size = UDim2.new(1, -90, 0, 34)
	head.Position = UDim2.fromOffset(12, 6)
	head.BackgroundTransparency = 1
	head.Font = Enum.Font.GothamBold
	head.TextSize = 13
	head.TextXAlignment = Enum.TextXAlignment.Left
	head.TextColor3 = pal.text
	head.Text = title .. "（Ctrl+A 全选复制）"
	head.ZIndex = 52
	head.Parent = card

	local closeBtn = ThemeHelper.MakeButton(card, "关闭", pal.danger, pal.accentText, 26)
	closeBtn.Size = UDim2.fromOffset(68, 26)
	closeBtn.Position = UDim2.new(1, -78, 0, 10)
	closeBtn.ZIndex = 52
	closeBtn.MouseButton1Click:Connect(function()
		overlay:Destroy()
	end)

	local scroll = Instance.new("ScrollingFrame")
	scroll.Size = UDim2.new(1, -24, 1, -52)
	scroll.Position = UDim2.fromOffset(12, 42)
	scroll.BackgroundColor3 = pal.input
	scroll.BorderSizePixel = 0
	scroll.AutomaticCanvasSize = Enum.AutomaticSize.Y
	scroll.ScrollBarThickness = 6
	scroll.ZIndex = 52
	scroll.Parent = card
	ThemeHelper.Corner(scroll, 6)

	local box = Instance.new("TextBox")
	box.Size = UDim2.new(1, -12, 0, 0)
	box.Position = UDim2.fromOffset(6, 6)
	box.AutomaticSize = Enum.AutomaticSize.Y
	box.BackgroundTransparency = 1
	box.Font = Enum.Font.Code
	box.TextSize = 11
	box.TextColor3 = pal.text
	box.TextXAlignment = Enum.TextXAlignment.Left
	box.TextYAlignment = Enum.TextYAlignment.Top
	box.MultiLine = true
	box.TextWrapped = true
	box.ClearTextOnFocus = false
	box.TextEditable = false
	box.Text = content
	box.ZIndex = 53
	box.Parent = scroll
end

return ThemeHelper
