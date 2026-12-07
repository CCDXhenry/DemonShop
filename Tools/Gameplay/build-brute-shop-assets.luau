-- 在 Studio Edit 构建打手商店（BruteShopFrame）模板
--!strict
local RunService = game:GetService("RunService")
local storage = game:GetService("ReplicatedStorage")
local ui = storage:WaitForChild("UI")
local shopAssetJson, _, hitMaskJson = ...
local hitMasks = game:GetService("HttpService"):JSONDecode(assert(hitMaskJson, "Pass evil_shop_hit_masks.json to the builder"))
local assets: { [string]: string } = game:GetService("HttpService"):JSONDecode(assert(shopAssetJson, "Pass evil_shop_assets.json to the builder"))
assert(not RunService:IsRunning(), "Build brute shop in Edit mode")

local function BuildTemplate(parent: Instance): ()
	local rgb = Color3.fromRGB
	local ink = rgb(21, 17, 30)
	local white = rgb(255, 255, 255)
	local gold = rgb(253, 215, 5)

	local function place(gui: GuiObject, name: string, x: number, y: number, w: number, h: number, layer: number?): ()
		gui.Name = name
		gui.Position = UDim2.fromOffset(x, y)
		gui.Size = UDim2.fromOffset(w, h)
		gui.BorderSizePixel = 0
		gui.BackgroundTransparency = 1
		gui.ZIndex = layer or 2
	end

	local function frame(root: Instance?, name: string, x: number, y: number, w: number, h: number, layer: number?): Frame
		local obj = Instance.new("Frame")
		place(obj, name, x, y, w, h, layer)
		obj.Parent = root
		return obj
	end

	local function label(root: Instance, name: string, x: number, y: number, w: number, h: number, size: number, value: string, color: Color3?, layer: number?): TextLabel
		local obj = Instance.new("TextLabel")
		place(obj, name, x, y, w, h, layer or 6)
		obj.AutoLocalize = false
		obj.Font = Enum.Font.BuilderSansExtraBold
		obj.Text = value
		obj.TextScaled = false
		obj.TextWrapped = false
		obj.TextSize = size
		obj.TextColor3 = color or white
		obj:SetAttribute("DesignTextSize", size)
		if not color then
			local stroke = Instance.new("UIStroke")
			stroke.StrokeSizingMode = Enum.StrokeSizingMode.ScaledSize
			stroke.Thickness = 0.065
			stroke.Color = ink
			stroke.Parent = obj
		end
		obj.Parent = root
		return obj
	end

	local function canvas(name: string): Frame
		local root = frame(nil, name, 0, 0, 1920, 1080, 1)
		root.AnchorPoint = Vector2.new(0.5, 0.5)
		root.Position = UDim2.fromScale(0.5, 0.5)
		return root
	end

	local function mount(obj: Instance): ()
		local old = parent:FindFirstChild(obj.Name)
		if old then
			old:Destroy()
		end
		obj.Parent = parent
	end

	local function asset(key: string): string
		return assert(assets[key], "Missing shop image: " .. key)
	end

	local function image(root: Instance, name: string, x: number, y: number, w: number, h: number, key: string, layer: number, mode: Enum.ScaleType?, slice: Rect?): ImageLabel
		local obj = Instance.new("ImageLabel")
		place(obj, name, x, y, w, h, layer)
		obj.Image = asset(key)
		obj.ScaleType = mode or Enum.ScaleType.Stretch
		if slice then
			obj.SliceCenter = slice
		end
		obj.Parent = root
		return obj
	end

	local function imageButton(root: Instance, name: string, x: number, y: number, w: number, h: number, key: string, layer: number): (ImageButton, Frame)
		local obj = Instance.new("ImageButton")
		place(obj, name, x + w / 2, y + h / 2, w, h, layer)
		obj.AnchorPoint = Vector2.new(0.5, 0.5)
		obj.AutoButtonColor = false
		obj:SetAttribute("HasClickSound", true)
		obj:SetAttribute("HasInteractionEffect", true)

		local visual = frame(obj, "VisualFrame", 0, 0, w, h, layer)
		visual.AnchorPoint = Vector2.new(0.5, 0.5)
		visual.Position = UDim2.fromScale(0.5, 0.5)
		visual.Size = UDim2.fromScale(1, 1)
		visual.Interactable = false
		Instance.new("UIScale", visual)
		local art = image(visual, "ButtonImage", 0, 0, w, h, key, layer)
		art.Size = UDim2.fromScale(1, 1)
		art.Interactable = false

		obj.Parent = root
		return obj, visual
	end

	local function AddShadow(main: TextLabel, shadowParent: Instance): ()
		local shadow = main:Clone()
		shadow:ClearAllChildren()
		shadow.Name = "ShadowText"
		shadow:SetAttribute("DesignTextSize", nil)
		shadow.ZIndex = main.ZIndex - 1
		shadow.TextColor3 = Color3.new(0, 0, 0)
		if shadowParent == main then
			shadow.AutomaticSize = Enum.AutomaticSize.None
			shadow.Position = UDim2.fromOffset(0, 3)
			shadow.Size = UDim2.fromScale(1, 1)
		else
			shadow.Position += UDim2.fromOffset(0, 4)
		end
		shadow.Parent = shadowParent
	end

	local function SetHitMask(region: GuiObject, key: string): ()
		local mask = assert(hitMasks[key], "Missing hit mask: " .. key)
		region:SetAttribute("ModalAlphaWidth", mask.width)
		region:SetAttribute("ModalAlphaRows", mask.rows)
	end

	local shop = canvas("BruteShopFrame")
	local panel = image(shop, "PanelFrame", 266, 80, 1388, 986, "frame_shop_1", 2)
	local header = image(panel, "HeaderFrame", 332, -62, 724, 242, "frame_shop_title", 3)
	SetHitMask(panel, "frame_shop_1")
	SetHitMask(header, "frame_shop_title")

	local title = label(header, "TitleText", 138, 57, 448, 120, 88, "BRUTE SHOP", nil, 6)
	AddShadow(title, header)

	local close = imageButton(panel, "CloseButton", 1261, 14, 94, 94, "btn_close", 8)
	SetHitMask(close, "btn_close")

	local _, brute1Visual = imageButton(panel, "Brute1Button", 351, 152, 336, 98, "btn_green_1_336", 7)
	local _, brute2Visual = imageButton(panel, "Brute2Button", 701, 152, 336, 98, "btn_graypurple_1_336", 7)
	label(brute1Visual, "TitleText", 7, 0, 322, 98, 56, "BRUTE #1", nil, 8)
	label(brute2Visual, "TitleText", 7, 0, 322, 98, 56, "BRUTE #2", nil, 8)
	for _, tab in { brute1Visual, brute2Visual } do
		image(tab, "AlertFrame", 279, -7, 41, 44, "btn_tip", 9, Enum.ScaleType.Fit).Visible = false
	end
	panel:SetAttribute("ActiveTabImage", asset("btn_green_1_336"))
	panel:SetAttribute("InactiveTabImage", asset("btn_graypurple_1_336"))

	local toolsFrame = frame(panel, "ToolsFrame", 134, 266, 1120, 506, 3)
	local compareSlice = Rect.new(28, 28, 72, 72)

	local function card(key: string, x: number, name: string, iconKey: string): ()
		local width = 546
		local tile = image(toolsFrame, key, x, 0, width, 506, "frame_shop_2", 4)
		label(tile, "TitleText", 12, 16, width - 24, 78, 56, name)
		image(tile, "IconImage", 158, 86, 230, 190, iconKey, 5, Enum.ScaleType.Fit)

		local equipped = image(tile, "EquippedFrame", 404, 74, 136, 55, "icon_frame_evilshop", 7)
		label(equipped, "TitleText", 6, 0, 125, 55, 28, "EQUIPPED", Color3.new(0, 0, 0), 8)

		local compareWidth = 490
		local compare = image(tile, "CompareFrame", 28, 278, compareWidth, 96, "frame_shop_3", 5, Enum.ScaleType.Slice, compareSlice)
		label(compare, "PrimaryText", 8, 0, compareWidth - 16, 48, 32, "")
		local nextText = label(compare, "SecondaryText", 8, 42, compareWidth - 16, 48, 36, "")
		nextText.TextColor3 = gold

		local buyWidth = 310
		local buy, buyVisual = imageButton(tile, "BuyButton", 118, 396, buyWidth, 80, "btn_graypurple_2_310", 7)
		buy:SetAttribute("AvailableImage", asset("btn_bule_2_310"))
		buy:SetAttribute("LockedImage", asset("btn_graypurple_2_310"))
		buy:SetAttribute("MaxImage", asset("btn_graypurple_2_310"))
		local content = frame(buyVisual, "ContentFrame", 0, 0, buyWidth, 80, 8)
		local layout = Instance.new("UIListLayout")
		layout.FillDirection = Enum.FillDirection.Horizontal
		layout.HorizontalAlignment = Enum.HorizontalAlignment.Center
		layout.VerticalAlignment = Enum.VerticalAlignment.Center
		layout.SortOrder = Enum.SortOrder.LayoutOrder
		layout.Padding = UDim.new(0, 10)
		layout.Parent = content
		local money = image(content, "MoneyIcon", 0, 0, 54, 45, "icon_money_s", 9, Enum.ScaleType.Fit)
		money.LayoutOrder = 1
		local price = label(content, "TitleText", 0, 0, 0, 72, 56, "", nil, 10)
		price.LayoutOrder = 2
		price.AutomaticSize = Enum.AutomaticSize.X
		local limit = Instance.new("UISizeConstraint")
		limit.MaxSize = Vector2.new(buyWidth - 84, 72)
		limit.Parent = price
		AddShadow(price, price)
	end

	card("weapon", 0, "RUSTY PAN", "icon_pan")
	card("carryTool", 574, "BARE SHOULDER", "icon_power")

	mount(shop)
end

BuildTemplate(ui)
