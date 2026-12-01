-- 在 Studio Edit 中将普通按钮的图面与固定点击区域分离。
--!strict
local heldButtons = { AttackButton = true, JumpButton = true, StickButton = true }

local function KeepPaintButtonTextAboveArt(button: ImageButton, visual: Instance): ()
	if button.Name ~= "ExitPaintButton" and button.Name ~= "ResetViewButton" then
		return
	end
	local label = visual:FindFirstChild("LabelText")
	local art = visual:FindFirstChild("ButtonImage")
	if label and label:IsA("TextLabel") and art and art:IsA("ImageLabel") and label.ZIndex <= art.ZIndex then
		label.ZIndex = art.ZIndex + 1
	end
end

local function MigrateButtonVisuals(root: Instance): {string}
	local migrated = {}
	for _, node in root:GetDescendants() do
		if not node:IsA("ImageButton") or not node:GetAttribute("HasInteractionEffect")
			or heldButtons[node.Name] then
			continue
		end
		local button = node
		local existingVisual = button:FindFirstChild("VisualFrame")
		if existingVisual then
			KeepPaintButtonTextAboveArt(button, existingVisual)
			continue
		end
		local scale = button:FindFirstChildOfClass("UIScale") or Instance.new("UIScale")

		local visual = Instance.new("Frame")
		visual.Name = "VisualFrame"
		visual.AnchorPoint = Vector2.new(0.5, 0.5)
		visual.Position = UDim2.fromScale(0.5, 0.5)
		visual.Size = UDim2.fromScale(1, 1)
		visual.ZIndex = button.ZIndex
		visual.BackgroundTransparency = 1
		visual.ClipsDescendants = button.ClipsDescendants
		visual.Interactable = false

		local art = Instance.new("ImageLabel")
		art.Name = "ButtonImage"
		art.Size = UDim2.fromScale(1, 1)
		art.ZIndex = button.ZIndex
		art.Interactable = false
		art.AutoLocalize = button.AutoLocalize
		art.BackgroundColor3 = button.BackgroundColor3
		art.BackgroundTransparency = button.BackgroundTransparency
		art.BorderColor3 = button.BorderColor3
		art.BorderSizePixel = button.BorderSizePixel
		art.BorderMode = button.BorderMode
		art.ImageContent = button.ImageContent
		art.ImageColor3 = button.ImageColor3
		art.ImageTransparency = button.ImageTransparency
		art.ImageRectOffset = button.ImageRectOffset
		art.ImageRectSize = button.ImageRectSize
		art.ResampleMode = button.ResampleMode
		art.ScaleType = button.ScaleType
		art.SliceCenter = button.SliceCenter
		art.SliceScale = button.SliceScale
		art.TileSize = button.TileSize
		art.Parent = visual

		for _, child in button:GetChildren() do
			if child:IsA("UICorner") or child:IsA("UIStroke") or child:IsA("UIGradient") then
				child.Parent = art
			elseif child:IsA("GuiObject") or child:IsA("UILayout") or child:IsA("UIPadding") then
				child.Parent = visual
			end
		end
		scale.Parent = visual
		button.BackgroundTransparency = 1
		button.BorderSizePixel = 0
		button.Image = ""
		button.AutoButtonColor = false
		button.ClipsDescendants = false
		button:SetAttribute("ScaleWhilePressed", nil)
		button:SetAttribute("PressTweenSeconds", nil)
		visual.Parent = button
		KeepPaintButtonTextAboveArt(button, visual)
		table.insert(migrated, button:GetFullName())
	end
	return migrated
end

return MigrateButtonVisuals
