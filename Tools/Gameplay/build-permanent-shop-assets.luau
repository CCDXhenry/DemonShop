--!strict
-- Studio Edit 幂等构建器：大字号可滚动卡片网格（对标升级商店）+ 纯实心按钮（无背后镂空阴影）重构 PermanentShopWindow，并同步放大 LobbyFrame 入口按钮
local HttpService = game:GetService("HttpService")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")

local function Build(manifestJson: string): { [string]: any }
	assert(game.PlaceId == 110812537538556, "Must run in Lobby Place (110812537538556)")
	assert(not RunService:IsRunning(), "Must run in Edit mode")

	local assets = HttpService:JSONDecode(manifestJson) :: { [string]: string }
	local checkerImage = assets.checker_tile or ""
	local perm01Image = assets["PERM-01"] or ""
	local perm03Image = assets["PERM-03"] or ""

	local uiFolder = ReplicatedStorage:WaitForChild("UI")
	local root = uiFolder:WaitForChild("PermanentShopWindow") :: Frame
	root.Size = UDim2.fromOffset(1920, 1080)
	root.AnchorPoint = Vector2.new(0.5, 0.5)
	root.Position = UDim2.fromScale(0.5, 0.5)
	root.BackgroundTransparency = 1
	root.AutoLocalize = true

	local animScale = root:FindFirstChild("AnimationScale")
	if not animScale then
		local sc = Instance.new("UIScale")
		sc.Name = "AnimationScale"
		sc.Scale = 1
		sc.Parent = root
	end

	local oldPanel = root:FindFirstChild("PanelFrame")
	if oldPanel then
		oldPanel:Destroy()
	end

	local FONT_HEAVY = Font.new("rbxasset://fonts/families/GothamSSm.json", Enum.FontWeight.Heavy, Enum.FontStyle.Normal)
	local FONT_BOLD = Font.new("rbxasset://fonts/families/GothamSSm.json", Enum.FontWeight.Bold, Enum.FontStyle.Normal)
	local FONT_SEMI = Font.new("rbxasset://fonts/families/GothamSSm.json", Enum.FontWeight.SemiBold, Enum.FontStyle.Normal)
	local INK = Color3.fromRGB(17, 17, 17)

	local function AddCorner(parent: GuiObject, px: number): UICorner
		local c = Instance.new("UICorner")
		c.CornerRadius = UDim.new(0, px)
		c.Parent = parent
		return c
	end

	local function AddStroke(parent: GuiObject, color: Color3, thickness: number, mode: Enum.ApplyStrokeMode?): UIStroke
		local s = Instance.new("UIStroke")
		s.Color = color
		s.Thickness = thickness
		s.StrokeSizingMode = Enum.StrokeSizingMode.ScaledSize
		s.ApplyStrokeMode = mode or Enum.ApplyStrokeMode.Border
		s.LineJoinMode = Enum.LineJoinMode.Round
		s.Parent = parent
		return s
	end

	local function AddCheckerLayer(parent: GuiObject, radiusPx: number, checkColor: Color3, checkTransparency: number, zIndex: number): Frame
		local clip = Instance.new("Frame")
		clip.Name = "CheckerClip"
		clip.Size = UDim2.fromScale(1, 1)
		clip.BackgroundTransparency = 1
		clip.ClipsDescendants = true
		clip.ZIndex = zIndex
		clip.Parent = parent
		AddCorner(clip, radiusPx)

		local tile = Instance.new("ImageLabel")
		tile.Name = "CheckerTile"
		tile.Size = UDim2.fromScale(1, 1)
		tile.BackgroundTransparency = 1
		tile.Image = checkerImage
		tile.ImageColor3 = checkColor
		tile.ImageTransparency = checkTransparency
		tile.ScaleType = Enum.ScaleType.Tile
		tile.TileSize = UDim2.fromOffset(26, 26)
		tile.ZIndex = zIndex
		tile.Parent = clip
		return clip
	end

	local function CreateText(props: {
		name: string,
		parent: GuiObject,
		text: string,
		font: Font,
		size: UDim2,
		pos: UDim2,
		anchor: Vector2?,
		color: Color3?,
		designSize: number,
		fitText: boolean,
		autoLocalize: boolean,
		xAlign: Enum.TextXAlignment?,
		yAlign: Enum.TextYAlignment?,
		wrapped: boolean?,
		strokeThickness: number?,
		zIndex: number?,
	}): TextLabel
		local lbl = Instance.new("TextLabel")
		lbl.Name = props.name
		lbl.Size = props.size
		lbl.Position = props.pos
		lbl.AnchorPoint = props.anchor or Vector2.zero
		lbl.BackgroundTransparency = 1
		lbl.FontFace = props.font
		lbl.Text = props.text
		lbl.TextColor3 = props.color or Color3.new(1, 1, 1)
		lbl.TextSize = props.designSize
		lbl.TextScaled = false
		lbl.TextWrapped = props.wrapped == true
		lbl.TextXAlignment = props.xAlign or Enum.TextXAlignment.Center
		lbl.TextYAlignment = props.yAlign or Enum.TextYAlignment.Center
		lbl.AutoLocalize = props.autoLocalize
		lbl.ZIndex = props.zIndex or (props.parent.ZIndex + 1)
		lbl:SetAttribute("DesignTextSize", props.designSize)
		if props.fitText then
			lbl:SetAttribute("FitText", true)
		end
		if props.strokeThickness and props.strokeThickness > 0 then
			AddStroke(lbl, INK, props.strokeThickness, Enum.ApplyStrokeMode.Contextual)
		end
		lbl.Parent = props.parent
		return lbl
	end

	-- 纯实心高对比圆角按钮：无背后静止 ShadowFrame、无棋盘格纹理，缩放时无露底/镂空感
	local function CreateCartoonButton(props: {
		name: string,
		parent: GuiObject,
		size: UDim2,
		pos: UDim2,
		anchor: Vector2?,
		bgColor: Color3,
		cornerPx: number,
		strokeThickness: number,
		text: string,
		designSize: number,
		autoLocalize: boolean,
		zIndex: number,
		hasTextStroke: boolean?,
	}): ImageButton
		local btn = Instance.new("ImageButton")
		btn.Name = props.name
		btn.Size = props.size
		btn.Position = props.pos
		btn.AnchorPoint = props.anchor or Vector2.zero
		btn.BackgroundTransparency = 1
		btn.Image = ""
		btn.AutoButtonColor = false
		btn.AutoLocalize = props.autoLocalize
		btn.ZIndex = props.zIndex
		btn:SetAttribute("HasInteractionEffect", true)
		btn.Parent = props.parent

		local visual = Instance.new("Frame")
		visual.Name = "VisualFrame"
		visual.Size = UDim2.fromScale(1, 1)
		visual.AnchorPoint = Vector2.new(0.5, 0.5)
		visual.Position = UDim2.fromScale(0.5, 0.5)
		visual.BackgroundColor3 = props.bgColor
		visual.BorderSizePixel = 0
		visual.Interactable = false
		visual.ZIndex = props.zIndex + 1
		visual.Parent = btn
		AddCorner(visual, props.cornerPx)
		AddStroke(visual, INK, props.strokeThickness, Enum.ApplyStrokeMode.Border)

		local scale = Instance.new("UIScale")
		scale.Scale = 1
		scale.Parent = visual

		CreateText({
			name = "ButtonText",
			parent = visual,
			text = props.text,
			font = FONT_HEAVY,
			size = UDim2.new(1, -18, 1, -8),
			pos = UDim2.fromScale(0.5, 0.5),
			anchor = Vector2.new(0.5, 0.5),
			color = Color3.new(1, 1, 1),
			designSize = props.designSize,
			fitText = true,
			autoLocalize = props.autoLocalize,
			strokeThickness = if props.hasTextStroke ~= false then 0.075 else 0,
			zIndex = props.zIndex + 2,
		})

		return btn
	end

	-- 1. PanelFrame（主白底棋盘格窗口：1560×940）
	local panel = Instance.new("Frame")
	panel.Name = "PanelFrame"
	panel.Size = UDim2.fromOffset(1560, 940)
	panel.AnchorPoint = Vector2.new(0.5, 0.5)
	panel.Position = UDim2.new(0.5, 0, 0.5, 24)
	panel.BackgroundColor3 = Color3.fromRGB(255, 255, 255)
	panel.BorderSizePixel = 0
	panel.ClipsDescendants = false
	panel.AutoLocalize = true
	panel.ZIndex = 2
	panel.Parent = root
	AddCorner(panel, 26)
	AddStroke(panel, INK, 0.006, Enum.ApplyStrokeMode.Border)

	local panelShadow = Instance.new("Frame")
	panelShadow.Name = "PanelShadow"
	panelShadow.Size = UDim2.fromScale(1, 1)
	panelShadow.Position = UDim2.fromOffset(0, 12)
	panelShadow.BackgroundColor3 = Color3.fromRGB(10, 8, 18)
	panelShadow.BackgroundTransparency = 0.45
	panelShadow.BorderSizePixel = 0
	panelShadow.ZIndex = 1
	panelShadow.Parent = panel
	AddCorner(panelShadow, 26)

	local surfaceBg = Instance.new("Frame")
	surfaceBg.Name = "SurfaceBg"
	surfaceBg.Size = UDim2.fromScale(1, 1)
	surfaceBg.BackgroundColor3 = Color3.fromRGB(255, 255, 255)
	surfaceBg.BorderSizePixel = 0
	surfaceBg.ZIndex = 2
	surfaceBg.Parent = panel
	AddCorner(surfaceBg, 26)
	AddCheckerLayer(surfaceBg, 26, Color3.fromRGB(232, 236, 244), 0.15, 2)

	-- 2. 顶部橙色悬浮横幅（620×92, 64 pt）
	local bannerShadow = Instance.new("Frame")
	bannerShadow.Name = "BannerShadow"
	bannerShadow.Size = UDim2.fromOffset(620, 92)
	bannerShadow.AnchorPoint = Vector2.new(0.5, 0.5)
	bannerShadow.Position = UDim2.new(0.5, 0, 0, 4)
	bannerShadow.BackgroundColor3 = INK
	bannerShadow.BorderSizePixel = 0
	bannerShadow.ZIndex = 14
	bannerShadow.Parent = panel
	AddCorner(bannerShadow, 20)

	local banner = Instance.new("Frame")
	banner.Name = "BannerFrame"
	banner.Size = UDim2.fromOffset(620, 92)
	banner.AnchorPoint = Vector2.new(0.5, 0.5)
	banner.Position = UDim2.new(0.5, 0, 0, -4)
	banner.BackgroundColor3 = Color3.fromRGB(255, 140, 36)
	banner.BorderSizePixel = 0
	banner.ZIndex = 15
	banner.Parent = panel
	AddCorner(banner, 20)
	AddStroke(banner, INK, 0.055, Enum.ApplyStrokeMode.Border)
	AddCheckerLayer(banner, 20, Color3.fromRGB(220, 98, 0), 0.72, 15)

	CreateText({
		name = "TitleText",
		parent = banner,
		text = "PERMANENT SHOP",
		font = FONT_HEAVY,
		size = UDim2.new(1, -40, 1, -12),
		pos = UDim2.fromScale(0.5, 0.5),
		anchor = Vector2.new(0.5, 0.5),
		color = Color3.new(1, 1, 1),
		designSize = 64,
		fitText = true,
		autoLocalize = true,
		strokeThickness = 0.075,
		zIndex = 17,
	})

	-- 3. 右上角关闭按钮（76×76, 44 pt 纯实心红按钮）
	CreateCartoonButton({
		name = "CloseButton",
		parent = panel,
		size = UDim2.fromOffset(76, 76),
		pos = UDim2.new(1, -20, 0, 18),
		anchor = Vector2.new(1, 0),
		bgColor = Color3.fromRGB(255, 71, 87),
		cornerPx = 16,
		strokeThickness = 0.06,
		text = "X",
		designSize = 44,
		autoLocalize = false,
		zIndex = 15,
	})

	-- 4. 页签栏 HeaderFrame（按钮高 74px, 38 pt）
	local header = Instance.new("Frame")
	header.Name = "HeaderFrame"
	header.Size = UDim2.new(1, -56, 0, 82)
	header.Position = UDim2.fromOffset(28, 56)
	header.BackgroundTransparency = 1
	header.ZIndex = 6
	header.Parent = panel

	CreateCartoonButton({
		name = "ShopTabButton",
		parent = header,
		size = UDim2.fromOffset(370, 74),
		pos = UDim2.fromOffset(0, 4),
		bgColor = Color3.fromRGB(140, 82, 255),
		cornerPx = 16,
		strokeThickness = 0.055,
		text = "PERMANENT ITEMS",
		designSize = 34,
		autoLocalize = true,
		zIndex = 7,
	})

	CreateCartoonButton({
		name = "LoadoutTabButton",
		parent = header,
		size = UDim2.fromOffset(470, 74),
		pos = UDim2.fromOffset(386, 4),
		bgColor = Color3.fromRGB(44, 212, 182),
		cornerPx = 16,
		strokeThickness = 0.055,
		text = "MY LOADOUT & BRUSHES",
		designSize = 34,
		autoLocalize = true,
		zIndex = 7,
	})

	CreateText({
		name = "TaglineText",
		parent = header,
		text = "ACCOUNT-BOUND  •  CROSS-MATCH  •  NO HANDS USED",
		font = FONT_HEAVY,
		size = UDim2.new(1, -990, 0, 56),
		pos = UDim2.new(1, -92, 0.5, 0),
		anchor = Vector2.new(1, 0.5),
		color = Color3.fromRGB(62, 52, 92),
		designSize = 18,
		fitText = true,
		autoLocalize = true,
		xAlign = Enum.TextXAlignment.Right,
		strokeThickness = 0,
		zIndex = 7,
	})

	-- 5. 商店主页面 ShopPage（可纵向滚动大卡网格）
	local shopPage = Instance.new("Frame")
	shopPage.Name = "ShopPage"
	shopPage.Size = UDim2.new(1, -48, 1, -172)
	shopPage.Position = UDim2.fromOffset(24, 148)
	shopPage.BackgroundTransparency = 1
	shopPage.ZIndex = 4
	shopPage.Parent = panel

	local itemGrid = Instance.new("ScrollingFrame")
	itemGrid.Name = "ItemGridFrame"
	itemGrid.Size = UDim2.fromScale(1, 1)
	itemGrid.Position = UDim2.fromOffset(0, 0)
	itemGrid.BackgroundTransparency = 1
	itemGrid.BorderSizePixel = 0
	itemGrid.ClipsDescendants = true
	itemGrid.ScrollBarThickness = 8
	itemGrid.ScrollBarImageColor3 = Color3.fromRGB(115, 92, 165)
	itemGrid.AutomaticCanvasSize = Enum.AutomaticSize.Y
	itemGrid.CanvasSize = UDim2.fromOffset(0, 0)
	itemGrid.ZIndex = 4
	itemGrid.Parent = shopPage

	local gridPad = Instance.new("UIPadding")
	gridPad.PaddingTop = UDim.new(0, 10)
	gridPad.PaddingBottom = UDim.new(0, 18)
	gridPad.PaddingLeft = UDim.new(0, 8)
	gridPad.PaddingRight = UDim.new(0, 8)
	gridPad.Parent = itemGrid

	local gridLayout = Instance.new("UIGridLayout")
	gridLayout.CellSize = UDim2.fromOffset(476, 520)
	gridLayout.CellPadding = UDim2.fromOffset(22, 24)
	gridLayout.FillDirection = Enum.FillDirection.Horizontal
	gridLayout.HorizontalAlignment = Enum.HorizontalAlignment.Center
	gridLayout.SortOrder = Enum.SortOrder.LayoutOrder
	gridLayout.Parent = itemGrid

	-- 5.1 道具大卡模板 ItemCardTemplate（476×520）
	local cardTpl = Instance.new("Frame")
	cardTpl.Name = "ItemCardTemplate"
	cardTpl.Size = UDim2.fromOffset(476, 520)
	cardTpl.BackgroundTransparency = 1
	cardTpl.Visible = false
	cardTpl.AutoLocalize = false
	cardTpl.ZIndex = 5
	cardTpl.Parent = shopPage

	local cardBody = Instance.new("Frame")
	cardBody.Name = "CardBody"
	cardBody.Size = UDim2.fromScale(1, 1)
	cardBody.BackgroundColor3 = Color3.fromRGB(255, 140, 36)
	cardBody.BorderSizePixel = 0
	cardBody.ZIndex = 6
	cardBody.Parent = cardTpl
	AddCorner(cardBody, 22)
	AddStroke(cardBody, INK, 0.012, Enum.ApplyStrokeMode.Border)
	AddCheckerLayer(cardBody, 22, Color3.new(0, 0, 0), 0.88, 6)

	local focusStroke = Instance.new("UIStroke")
	focusStroke.Name = "FocusStroke"
	focusStroke.Color = Color3.fromRGB(255, 232, 90)
	focusStroke.Thickness = 0.022
	focusStroke.StrokeSizingMode = Enum.StrokeSizingMode.ScaledSize
	focusStroke.ApplyStrokeMode = Enum.ApplyStrokeMode.Border
	focusStroke.LineJoinMode = Enum.LineJoinMode.Round
	focusStroke.Enabled = false
	focusStroke.Parent = cardBody

	local origBadge = Instance.new("Frame")
	origBadge.Name = "OrigPriceBadge"
	origBadge.Size = UDim2.fromOffset(156, 38)
	origBadge.Position = UDim2.fromOffset(14, 12)
	origBadge.BackgroundColor3 = Color3.fromRGB(255, 71, 87)
	origBadge.BorderSizePixel = 0
	origBadge.Visible = false
	origBadge.ZIndex = 9
	origBadge.Parent = cardBody
	AddCorner(origBadge, 10)
	AddStroke(origBadge, INK, 0.075, Enum.ApplyStrokeMode.Border)

	CreateText({
		name = "OrigPriceText",
		parent = origBadge,
		text = "WAS 249 R$",
		font = FONT_HEAVY,
		size = UDim2.new(1, -12, 1, -6),
		pos = UDim2.fromScale(0.5, 0.5),
		anchor = Vector2.new(0.5, 0.5),
		color = Color3.new(1, 1, 1),
		designSize = 22,
		fitText = true,
		autoLocalize = false,
		strokeThickness = 0.065,
		zIndex = 10,
	})

	local ownedRibbon = Instance.new("Frame")
	ownedRibbon.Name = "OwnedRibbon"
	ownedRibbon.Size = UDim2.fromOffset(136, 38)
	ownedRibbon.AnchorPoint = Vector2.new(1, 0)
	ownedRibbon.Position = UDim2.new(1, -14, 0, 12)
	ownedRibbon.Rotation = 4
	ownedRibbon.BackgroundColor3 = Color3.fromRGB(46, 213, 115)
	ownedRibbon.BorderSizePixel = 0
	ownedRibbon.Visible = false
	ownedRibbon.ZIndex = 9
	ownedRibbon.Parent = cardBody
	AddCorner(ownedRibbon, 10)
	AddStroke(ownedRibbon, INK, 0.075, Enum.ApplyStrokeMode.Border)

	CreateText({
		name = "OwnedText",
		parent = ownedRibbon,
		text = "OWNED",
		font = FONT_HEAVY,
		size = UDim2.new(1, -12, 1, -6),
		pos = UDim2.fromScale(0.5, 0.5),
		anchor = Vector2.new(0.5, 0.5),
		color = Color3.new(1, 1, 1),
		designSize = 22,
		fitText = true,
		autoLocalize = false,
		strokeThickness = 0.065,
		zIndex = 10,
	})

	local visualBox = Instance.new("Frame")
	visualBox.Name = "VisualBox"
	visualBox.Size = UDim2.fromOffset(136, 136)
	visualBox.AnchorPoint = Vector2.new(0.5, 0)
	visualBox.Position = UDim2.new(0.5, 0, 0, 14)
	visualBox.BackgroundColor3 = Color3.fromRGB(255, 255, 255)
	visualBox.BackgroundTransparency = 0.55
	visualBox.BorderSizePixel = 0
	visualBox.ZIndex = 7
	visualBox.Parent = cardBody
	AddCorner(visualBox, 20)
	AddStroke(visualBox, INK, 0.028, Enum.ApplyStrokeMode.Border)

	local itemIcon = Instance.new("ImageLabel")
	itemIcon.Name = "ItemIcon"
	itemIcon.Size = UDim2.fromScale(0.92, 0.92)
	itemIcon.AnchorPoint = Vector2.new(0.5, 0.5)
	itemIcon.Position = UDim2.fromScale(0.5, 0.5)
	itemIcon.BackgroundTransparency = 1
	itemIcon.ScaleType = Enum.ScaleType.Fit
	itemIcon.Image = ""
	itemIcon.ZIndex = 8
	itemIcon.Parent = visualBox

	CreateText({
		name = "NameText",
		parent = cardBody,
		text = "STARTER GEAR BOX",
		font = FONT_HEAVY,
		size = UDim2.new(1, -24, 0, 46),
		pos = UDim2.new(0.5, 0, 0, 156),
		anchor = Vector2.new(0.5, 0),
		color = Color3.new(1, 1, 1),
		designSize = 36,
		fitText = true,
		autoLocalize = false,
		strokeThickness = 0.075,
		zIndex = 8,
	})

	local slotPill = Instance.new("Frame")
	slotPill.Name = "SlotPill"
	slotPill.Size = UDim2.new(1, -32, 0, 34)
	slotPill.AnchorPoint = Vector2.new(0.5, 0)
	slotPill.Position = UDim2.new(0.5, 0, 0, 206)
	slotPill.BackgroundColor3 = Color3.fromRGB(255, 255, 255)
	slotPill.BackgroundTransparency = 0.08
	slotPill.BorderSizePixel = 0
	slotPill.ZIndex = 8
	slotPill.Parent = cardBody
	AddCorner(slotPill, 17)
	AddStroke(slotPill, INK, 0.075, Enum.ApplyStrokeMode.Border)

	CreateText({
		name = "SlotText",
		parent = slotPill,
		text = "BUNDLE: WALLET + BRUSH + 2 TALISMANS",
		font = FONT_HEAVY,
		size = UDim2.new(1, -20, 1, -6),
		pos = UDim2.fromScale(0.5, 0.5),
		anchor = Vector2.new(0.5, 0.5),
		color = INK,
		designSize = 20,
		fitText = true,
		autoLocalize = false,
		strokeThickness = 0,
		zIndex = 9,
	})

	local descBox = Instance.new("Frame")
	descBox.Name = "DescBox"
	descBox.Size = UDim2.new(1, -24, 0, 174)
	descBox.AnchorPoint = Vector2.new(0.5, 0)
	descBox.Position = UDim2.new(0.5, 0, 0, 248)
	descBox.BackgroundColor3 = INK
	descBox.BackgroundTransparency = 0.2
	descBox.BorderSizePixel = 0
	descBox.ZIndex = 8
	descBox.Parent = cardBody
	AddCorner(descBox, 14)
	AddStroke(descBox, INK, 0.018, Enum.ApplyStrokeMode.Border)

	local descPad = Instance.new("UIPadding")
	descPad.PaddingLeft = UDim.new(0, 12)
	descPad.PaddingRight = UDim.new(0, 12)
	descPad.PaddingTop = UDim.new(0, 10)
	descPad.PaddingBottom = UDim.new(0, 10)
	descPad.Parent = descBox

	CreateText({
		name = "DescText",
		parent = descBox,
		text = "Description",
		font = FONT_SEMI,
		size = UDim2.fromScale(1, 1),
		pos = UDim2.fromScale(0, 0),
		color = Color3.fromRGB(246, 244, 255),
		designSize = 24,
		fitText = false,
		autoLocalize = false,
		xAlign = Enum.TextXAlignment.Left,
		yAlign = Enum.TextYAlignment.Top,
		wrapped = true,
		strokeThickness = 0,
		zIndex = 9,
	})

	local actionRow = Instance.new("Frame")
	actionRow.Name = "ActionRow"
	actionRow.Size = UDim2.new(1, -24, 0, 72)
	actionRow.AnchorPoint = Vector2.new(0.5, 1)
	actionRow.Position = UDim2.new(0.5, 0, 1, -14)
	actionRow.BackgroundTransparency = 1
	actionRow.ZIndex = 8
	actionRow.Parent = cardBody

	CreateCartoonButton({
		name = "BuyButton",
		parent = actionRow,
		size = UDim2.new(1, -124, 1, 0),
		pos = UDim2.fromOffset(0, 0),
		bgColor = Color3.fromRGB(54, 214, 92),
		cornerPx = 14,
		strokeThickness = 0.055,
		text = "BUY 79 R$",
		designSize = 36,
		autoLocalize = false,
		zIndex = 9,
	})

	CreateCartoonButton({
		name = "GiftButton",
		parent = actionRow,
		size = UDim2.fromOffset(114, 72),
		pos = UDim2.fromScale(1, 0),
		anchor = Vector2.new(1, 0),
		bgColor = Color3.fromRGB(240, 92, 164),
		cornerPx = 14,
		strokeThickness = 0.055,
		text = "GIFT",
		designSize = 30,
		autoLocalize = true,
		zIndex = 9,
	})

	-- 6. 装备库页面 LoadoutPage（左右双暗色盒内各自可滚动，大字号）
	local loadoutPage = Instance.new("Frame")
	loadoutPage.Name = "LoadoutPage"
	loadoutPage.Size = UDim2.new(1, -56, 1, -172)
	loadoutPage.Position = UDim2.fromOffset(28, 148)
	loadoutPage.BackgroundTransparency = 1
	loadoutPage.Visible = false
	loadoutPage.ZIndex = 4
	loadoutPage.Parent = panel

	local toggleSection = Instance.new("Frame")
	toggleSection.Name = "CosmeticToggleSection"
	toggleSection.Size = UDim2.new(0.48, 0, 1, 0)
	toggleSection.Position = UDim2.fromOffset(0, 0)
	toggleSection.BackgroundColor3 = Color3.fromRGB(29, 22, 44)
	toggleSection.BorderSizePixel = 0
	toggleSection.ZIndex = 5
	toggleSection.Parent = loadoutPage
	AddCorner(toggleSection, 20)
	AddStroke(toggleSection, INK, 0.008, Enum.ApplyStrokeMode.Border)

	CreateText({
		name = "ToggleSectionTitle",
		parent = toggleSection,
		text = "3D ACCESSORY VISIBILITY",
		font = FONT_HEAVY,
		size = UDim2.new(1, -36, 0, 42),
		pos = UDim2.fromOffset(18, 14),
		color = Color3.fromRGB(255, 212, 59),
		designSize = 34,
		fitText = true,
		autoLocalize = true,
		xAlign = Enum.TextXAlignment.Left,
		strokeThickness = 0.065,
		zIndex = 6,
	})

	CreateText({
		name = "ToggleHintText",
		parent = toggleSection,
		text = "Hiding models keeps 100% of stat bonuses active.",
		font = FONT_SEMI,
		size = UDim2.new(1, -36, 0, 30),
		pos = UDim2.fromOffset(18, 58),
		color = Color3.fromRGB(194, 180, 224),
		designSize = 22,
		fitText = true,
		autoLocalize = true,
		xAlign = Enum.TextXAlignment.Left,
		strokeThickness = 0,
		zIndex = 6,
	})

	local toggleScroll = Instance.new("ScrollingFrame")
	toggleScroll.Name = "ToggleListScroll"
	toggleScroll.Size = UDim2.new(1, -28, 1, -110)
	toggleScroll.Position = UDim2.fromOffset(14, 96)
	toggleScroll.BackgroundTransparency = 1
	toggleScroll.BorderSizePixel = 0
	toggleScroll.ClipsDescendants = true
	toggleScroll.ScrollBarThickness = 6
	toggleScroll.ScrollBarImageColor3 = Color3.fromRGB(145, 118, 204)
	toggleScroll.AutomaticCanvasSize = Enum.AutomaticSize.Y
	toggleScroll.CanvasSize = UDim2.fromOffset(0, 0)
	toggleScroll.ZIndex = 6
	toggleScroll.Parent = toggleSection

	local togglePad = Instance.new("UIPadding")
	togglePad.PaddingTop = UDim.new(0, 4)
	togglePad.PaddingBottom = UDim.new(0, 12)
	togglePad.PaddingLeft = UDim.new(0, 4)
	togglePad.PaddingRight = UDim.new(0, 8)
	togglePad.Parent = toggleScroll

	local toggleLayout = Instance.new("UIListLayout")
	toggleLayout.FillDirection = Enum.FillDirection.Vertical
	toggleLayout.Padding = UDim.new(0, 12)
	toggleLayout.SortOrder = Enum.SortOrder.LayoutOrder
	toggleLayout.Parent = toggleScroll

	local toggleSpecs = {
		{ name = "ToggleRow_StarterWallet", order = 1 },
		{ name = "ToggleRow_GoldPouch", order = 2 },
		{ name = "ToggleRow_MagnetBelt", order = 3 },
		{ name = "ToggleRow_NightGoggles", order = 4 },
	}
	for _, spec in toggleSpecs do
		local row = Instance.new("Frame")
		row.Name = spec.name
		row.Size = UDim2.new(1, 0, 0, 104)
		row.LayoutOrder = spec.order
		row.BackgroundColor3 = Color3.fromRGB(43, 33, 66)
		row.BorderSizePixel = 0
		row.ZIndex = 6
		row.Parent = toggleScroll
		AddCorner(row, 16)
		AddStroke(row, Color3.fromRGB(72, 56, 108), 0.024, Enum.ApplyStrokeMode.Border)

		CreateText({
			name = "LabelText",
			parent = row,
			text = "ITEM NAME",
			font = FONT_HEAVY,
			size = UDim2.new(1, -196, 0, 38),
			pos = UDim2.fromOffset(16, 14),
			color = Color3.new(1, 1, 1),
			designSize = 28,
			fitText = true,
			autoLocalize = false,
			xAlign = Enum.TextXAlignment.Left,
			strokeThickness = 0.055,
			zIndex = 7,
		})

		CreateText({
			name = "StateText",
			parent = row,
			text = "LOCKED",
			font = FONT_BOLD,
			size = UDim2.new(1, -196, 0, 30),
			pos = UDim2.fromOffset(16, 58),
			color = Color3.fromRGB(190, 182, 220),
			designSize = 22,
			fitText = true,
			autoLocalize = false,
			xAlign = Enum.TextXAlignment.Left,
			strokeThickness = 0,
			zIndex = 7,
		})

		CreateCartoonButton({
			name = "ToggleButton",
			parent = row,
			size = UDim2.fromOffset(160, 64),
			pos = UDim2.new(1, -14, 0.5, 0),
			anchor = Vector2.new(1, 0.5),
			bgColor = Color3.fromRGB(72, 148, 98),
			cornerPx = 14,
			strokeThickness = 0.055,
			text = "VISIBLE",
			designSize = 28,
			autoLocalize = false,
			zIndex = 7,
		})
	end

	local talismanCard = Instance.new("Frame")
	talismanCard.Name = "TalismanCard"
	talismanCard.Size = UDim2.new(1, 0, 0, 148)
	talismanCard.LayoutOrder = 5
	talismanCard.BackgroundColor3 = Color3.fromRGB(38, 28, 60)
	talismanCard.BorderSizePixel = 0
	talismanCard.ZIndex = 6
	talismanCard.Parent = toggleScroll
	AddCorner(talismanCard, 16)
	AddStroke(talismanCard, Color3.fromRGB(255, 92, 108), 0.018, Enum.ApplyStrokeMode.Border)

	local talIcon = Instance.new("ImageLabel")
	talIcon.Name = "TalismanIcon"
	talIcon.Size = UDim2.fromOffset(102, 102)
	talIcon.AnchorPoint = Vector2.new(0, 0.5)
	talIcon.Position = UDim2.new(0, 16, 0.5, 0)
	talIcon.BackgroundTransparency = 1
	talIcon.ScaleType = Enum.ScaleType.Fit
	talIcon.Image = perm01Image
	talIcon.ZIndex = 7
	talIcon.Parent = talismanCard

	CreateText({
		name = "TalismanStockText",
		parent = talismanCard,
		text = "REVIVE TALISMAN STOCK: 0",
		font = FONT_HEAVY,
		size = UDim2.new(1, -146, 0, 42),
		pos = UDim2.fromOffset(132, 16),
		color = Color3.fromRGB(255, 212, 59),
		designSize = 30,
		fitText = true,
		autoLocalize = false,
		xAlign = Enum.TextXAlignment.Left,
		strokeThickness = 0.065,
		zIndex = 7,
	})

	CreateText({
		name = "TalismanHintText",
		parent = talismanCard,
		text = "Revive on spot with 5s invulnerability when knocked down at night.",
		font = FONT_SEMI,
		size = UDim2.new(1, -146, 0, 76),
		pos = UDim2.fromOffset(132, 62),
		color = Color3.fromRGB(218, 208, 240),
		designSize = 22,
		fitText = false,
		autoLocalize = true,
		xAlign = Enum.TextXAlignment.Left,
		yAlign = Enum.TextYAlignment.Top,
		wrapped = true,
		strokeThickness = 0,
		zIndex = 7,
	})

	local brushSection = Instance.new("Frame")
	brushSection.Name = "BrushSkinSection"
	brushSection.Size = UDim2.new(0.50, 0, 1, 0)
	brushSection.AnchorPoint = Vector2.new(1, 0)
	brushSection.Position = UDim2.fromScale(1, 0)
	brushSection.BackgroundColor3 = Color3.fromRGB(29, 22, 44)
	brushSection.BorderSizePixel = 0
	brushSection.ZIndex = 5
	brushSection.Parent = loadoutPage
	AddCorner(brushSection, 20)
	AddStroke(brushSection, INK, 0.008, Enum.ApplyStrokeMode.Border)

	CreateText({
		name = "BrushSectionTitle",
		parent = brushSection,
		text = "RUNE BRUSH SKINS",
		font = FONT_HEAVY,
		size = UDim2.new(1, -36, 0, 42),
		pos = UDim2.fromOffset(18, 14),
		color = Color3.fromRGB(255, 212, 59),
		designSize = 34,
		fitText = true,
		autoLocalize = true,
		xAlign = Enum.TextXAlignment.Left,
		strokeThickness = 0.065,
		zIndex = 6,
	})

	CreateText({
		name = "BrushHintText",
		parent = brushSection,
		text = "Master Rune Brush bonuses apply to all equipped skins.",
		font = FONT_SEMI,
		size = UDim2.new(1, -36, 0, 30),
		pos = UDim2.fromOffset(18, 58),
		color = Color3.fromRGB(194, 180, 224),
		designSize = 22,
		fitText = true,
		autoLocalize = true,
		xAlign = Enum.TextXAlignment.Left,
		strokeThickness = 0,
		zIndex = 6,
	})

	local brushHolder = Instance.new("ScrollingFrame")
	brushHolder.Name = "BrushGridHolder"
	brushHolder.Size = UDim2.new(1, -28, 1, -110)
	brushHolder.Position = UDim2.fromOffset(14, 96)
	brushHolder.BackgroundTransparency = 1
	brushHolder.BorderSizePixel = 0
	brushHolder.ClipsDescendants = true
	brushHolder.ScrollBarThickness = 6
	brushHolder.ScrollBarImageColor3 = Color3.fromRGB(145, 118, 204)
	brushHolder.AutomaticCanvasSize = Enum.AutomaticSize.Y
	brushHolder.CanvasSize = UDim2.fromOffset(0, 0)
	brushHolder.ZIndex = 6
	brushHolder.Parent = brushSection

	local brushPad = Instance.new("UIPadding")
	brushPad.PaddingTop = UDim.new(0, 4)
	brushPad.PaddingBottom = UDim.new(0, 12)
	brushPad.PaddingLeft = UDim.new(0, 4)
	brushPad.PaddingRight = UDim.new(0, 8)
	brushPad.Parent = brushHolder

	local brushListLayout = Instance.new("UIListLayout")
	brushListLayout.FillDirection = Enum.FillDirection.Vertical
	brushListLayout.Padding = UDim.new(0, 14)
	brushListLayout.SortOrder = Enum.SortOrder.LayoutOrder
	brushListLayout.Parent = brushHolder

	local brushSpecs = {
		{ name = "BrushCard_Default", icon = "", badgeText = "STD", accent = Color3.fromRGB(145, 132, 178), order = 1 },
		{ name = "BrushCard_BloodMoon", icon = perm01Image, badgeText = "", accent = Color3.fromRGB(255, 92, 108), order = 2 },
		{ name = "BrushCard_MasterAbyss", icon = perm03Image, badgeText = "", accent = Color3.fromRGB(255, 145, 65), order = 3 },
	}
	for _, spec in brushSpecs do
		local bCard = Instance.new("Frame")
		bCard.Name = spec.name
		bCard.Size = UDim2.new(1, 0, 0, 200)
		bCard.LayoutOrder = spec.order
		bCard.BackgroundColor3 = Color3.fromRGB(41, 30, 64)
		bCard.BorderSizePixel = 0
		bCard.ZIndex = 6
		bCard.Parent = brushHolder
		AddCorner(bCard, 18)

		local cardStroke = AddStroke(bCard, spec.accent, 0.016, Enum.ApplyStrokeMode.Border)
		cardStroke.Name = "CardStroke"

		local iconBox = Instance.new("Frame")
		iconBox.Name = "BrushIconBox"
		iconBox.Size = UDim2.fromOffset(132, 132)
		iconBox.AnchorPoint = Vector2.new(0, 0.5)
		iconBox.Position = UDim2.new(0, 18, 0.5, 0)
		iconBox.BackgroundColor3 = Color3.fromRGB(22, 16, 36)
		iconBox.BorderSizePixel = 0
		iconBox.ZIndex = 7
		iconBox.Parent = bCard
		AddCorner(iconBox, 16)
		AddStroke(iconBox, spec.accent, 0.025, Enum.ApplyStrokeMode.Border)

		local bIcon = Instance.new("ImageLabel")
		bIcon.Name = "BrushIcon"
		bIcon.Size = UDim2.fromScale(0.88, 0.88)
		bIcon.AnchorPoint = Vector2.new(0.5, 0.5)
		bIcon.Position = UDim2.fromScale(0.5, 0.5)
		bIcon.BackgroundTransparency = 1
		bIcon.ScaleType = Enum.ScaleType.Fit
		bIcon.Image = spec.icon
		bIcon.Visible = spec.icon ~= ""
		bIcon.ZIndex = 8
		bIcon.Parent = iconBox

		if spec.badgeText ~= "" then
			CreateText({
				name = "DefaultBadgeText",
				parent = iconBox,
				text = spec.badgeText,
				font = FONT_HEAVY,
				size = UDim2.new(1, -16, 0, 56),
				pos = UDim2.fromScale(0.5, 0.5),
				anchor = Vector2.new(0.5, 0.5),
				color = Color3.fromRGB(210, 200, 236),
				designSize = 36,
				fitText = true,
				autoLocalize = false,
				strokeThickness = 0.06,
				zIndex = 8,
			})
		end

		CreateText({
			name = "SkinNameText",
			parent = bCard,
			text = "BRUSH SKIN",
			font = FONT_HEAVY,
			size = UDim2.new(1, -186, 0, 44),
			pos = UDim2.fromOffset(168, 28),
			color = Color3.new(1, 1, 1),
			designSize = 32,
			fitText = true,
			autoLocalize = false,
			xAlign = Enum.TextXAlignment.Left,
			strokeThickness = 0.065,
			zIndex = 7,
		})

		CreateText({
			name = "SkinStatusText",
			parent = bCard,
			text = "LOCKED",
			font = FONT_BOLD,
			size = UDim2.new(1, -370, 0, 34),
			pos = UDim2.fromOffset(168, 88),
			color = Color3.fromRGB(214, 204, 240),
			designSize = 24,
			fitText = true,
			autoLocalize = false,
			xAlign = Enum.TextXAlignment.Left,
			strokeThickness = 0,
			zIndex = 7,
		})

		CreateCartoonButton({
			name = "SelectButton",
			parent = bCard,
			size = UDim2.fromOffset(180, 64),
			pos = UDim2.new(1, -20, 1, -22),
			anchor = Vector2.new(1, 1),
			bgColor = Color3.fromRGB(95, 62, 155),
			cornerPx = 14,
			strokeThickness = 0.055,
			text = "EQUIP",
			designSize = 28,
			autoLocalize = false,
			zIndex = 7,
		})
	end

	-- 7. 赠礼选择弹层 GiftModalOverlay（760×680）
	local giftOverlay = Instance.new("Frame")
	giftOverlay.Name = "GiftModalOverlay"
	giftOverlay.Size = UDim2.fromScale(1, 1)
	giftOverlay.BackgroundColor3 = Color3.fromRGB(10, 6, 20)
	giftOverlay.BackgroundTransparency = 0.32
	giftOverlay.BorderSizePixel = 0
	giftOverlay.Active = true
	giftOverlay.Visible = false
	giftOverlay.ZIndex = 30
	giftOverlay.Parent = panel
	AddCorner(giftOverlay, 26)

	local giftDialogShadow = Instance.new("Frame")
	giftDialogShadow.Name = "GiftDialogShadow"
	giftDialogShadow.Size = UDim2.fromOffset(760, 680)
	giftDialogShadow.AnchorPoint = Vector2.new(0.5, 0.5)
	giftDialogShadow.Position = UDim2.new(0.5, 0, 0.5, 10)
	giftDialogShadow.BackgroundColor3 = INK
	giftDialogShadow.BorderSizePixel = 0
	giftDialogShadow.ZIndex = 31
	giftDialogShadow.Parent = giftOverlay
	AddCorner(giftDialogShadow, 24)

	local giftDialog = Instance.new("Frame")
	giftDialog.Name = "GiftDialog"
	giftDialog.Size = UDim2.fromOffset(760, 680)
	giftDialog.AnchorPoint = Vector2.new(0.5, 0.5)
	giftDialog.Position = UDim2.fromScale(0.5, 0.5)
	giftDialog.BackgroundColor3 = Color3.fromRGB(255, 255, 255)
	giftDialog.BorderSizePixel = 0
	giftDialog.ClipsDescendants = false
	giftDialog.ZIndex = 32
	giftDialog.Parent = giftOverlay
	AddCorner(giftDialog, 24)
	AddStroke(giftDialog, INK, 0.008, Enum.ApplyStrokeMode.Border)
	AddCheckerLayer(giftDialog, 24, Color3.fromRGB(232, 236, 244), 0.15, 32)

	local giftBanner = Instance.new("Frame")
	giftBanner.Name = "GiftBanner"
	giftBanner.Size = UDim2.fromOffset(480, 70)
	giftBanner.AnchorPoint = Vector2.new(0.5, 0.5)
	giftBanner.Position = UDim2.new(0.5, 0, 0, -4)
	giftBanner.BackgroundColor3 = Color3.fromRGB(240, 92, 164)
	giftBanner.BorderSizePixel = 0
	giftBanner.ZIndex = 35
	giftBanner.Parent = giftDialog
	AddCorner(giftBanner, 16)
	AddStroke(giftBanner, INK, 0.065, Enum.ApplyStrokeMode.Border)
	AddCheckerLayer(giftBanner, 16, Color3.fromRGB(198, 48, 122), 0.72, 35)

	CreateText({
		name = "GiftBannerText",
		parent = giftBanner,
		text = "GIFT TO A TEAMMATE",
		font = FONT_HEAVY,
		size = UDim2.new(1, -28, 1, -10),
		pos = UDim2.fromScale(0.5, 0.5),
		anchor = Vector2.new(0.5, 0.5),
		color = Color3.new(1, 1, 1),
		designSize = 40,
		fitText = true,
		autoLocalize = true,
		strokeThickness = 0.075,
		zIndex = 37,
	})

	local giftSummary = Instance.new("Frame")
	giftSummary.Name = "GiftItemSummary"
	giftSummary.Size = UDim2.new(1, -48, 0, 104)
	giftSummary.Position = UDim2.fromOffset(24, 54)
	giftSummary.BackgroundColor3 = Color3.fromRGB(36, 26, 56)
	giftSummary.BorderSizePixel = 0
	giftSummary.ZIndex = 33
	giftSummary.Parent = giftDialog
	AddCorner(giftSummary, 16)
	AddStroke(giftSummary, INK, 0.032, Enum.ApplyStrokeMode.Border)

	local giftItemIcon = Instance.new("ImageLabel")
	giftItemIcon.Name = "GiftItemIcon"
	giftItemIcon.Size = UDim2.fromOffset(80, 80)
	giftItemIcon.AnchorPoint = Vector2.new(0, 0.5)
	giftItemIcon.Position = UDim2.new(0, 14, 0.5, 0)
	giftItemIcon.BackgroundTransparency = 1
	giftItemIcon.ScaleType = Enum.ScaleType.Fit
	giftItemIcon.Image = ""
	giftItemIcon.ZIndex = 34
	giftItemIcon.Parent = giftSummary

	CreateText({
		name = "GiftItemNameText",
		parent = giftSummary,
		text = "ITEM NAME",
		font = FONT_HEAVY,
		size = UDim2.new(1, -128, 0, 42),
		pos = UDim2.fromOffset(108, 14),
		color = Color3.new(1, 1, 1),
		designSize = 32,
		fitText = true,
		autoLocalize = false,
		xAlign = Enum.TextXAlignment.Left,
		strokeThickness = 0.065,
		zIndex = 34,
	})

	CreateText({
		name = "GiftItemPriceText",
		parent = giftSummary,
		text = "79 R$",
		font = FONT_HEAVY,
		size = UDim2.new(1, -128, 0, 36),
		pos = UDim2.fromOffset(108, 56),
		color = Color3.fromRGB(255, 212, 59),
		designSize = 28,
		fitText = true,
		autoLocalize = false,
		xAlign = Enum.TextXAlignment.Left,
		strokeThickness = 0.065,
		zIndex = 34,
	})

	local targetList = Instance.new("ScrollingFrame")
	targetList.Name = "TargetListFrame"
	targetList.Size = UDim2.new(1, -48, 0, 390)
	targetList.Position = UDim2.fromOffset(24, 174)
	targetList.BackgroundColor3 = Color3.fromRGB(240, 242, 248)
	targetList.BorderSizePixel = 0
	targetList.ScrollBarThickness = 8
	targetList.AutomaticCanvasSize = Enum.AutomaticSize.Y
	targetList.CanvasSize = UDim2.new(0, 0, 0, 0)
	targetList.ZIndex = 33
	targetList.Parent = giftDialog
	AddCorner(targetList, 16)
	AddStroke(targetList, INK, 0.01, Enum.ApplyStrokeMode.Border)

	local listPad = Instance.new("UIPadding")
	listPad.PaddingLeft = UDim.new(0, 14)
	listPad.PaddingRight = UDim.new(0, 14)
	listPad.PaddingTop = UDim.new(0, 14)
	listPad.PaddingBottom = UDim.new(0, 14)
	listPad.Parent = targetList

	local listLayout = Instance.new("UIListLayout")
	listLayout.FillDirection = Enum.FillDirection.Vertical
	listLayout.Padding = UDim.new(0, 12)
	listLayout.SortOrder = Enum.SortOrder.LayoutOrder
	listLayout.Parent = targetList

	local rowTpl = Instance.new("Frame")
	rowTpl.Name = "TargetRowTemplate"
	rowTpl.Size = UDim2.new(1, 0, 0, 82)
	rowTpl.BackgroundColor3 = Color3.fromRGB(255, 255, 255)
	rowTpl.BorderSizePixel = 0
	rowTpl.Visible = false
	rowTpl.ZIndex = 34
	rowTpl.Parent = targetList
	AddCorner(rowTpl, 14)
	AddStroke(rowTpl, INK, 0.04, Enum.ApplyStrokeMode.Border)

	CreateText({
		name = "PlayerNameText",
		parent = rowTpl,
		text = "PlayerName",
		font = FONT_HEAVY,
		size = UDim2.new(1, -246, 0, 44),
		pos = UDim2.new(0, 16, 0.5, 0),
		anchor = Vector2.new(0, 0.5),
		color = INK,
		designSize = 28,
		fitText = true,
		autoLocalize = false,
		xAlign = Enum.TextXAlignment.Left,
		strokeThickness = 0,
		zIndex = 35,
	})

	CreateCartoonButton({
		name = "SendGiftButton",
		parent = rowTpl,
		size = UDim2.fromOffset(210, 62),
		pos = UDim2.new(1, -12, 0.5, 0),
		anchor = Vector2.new(1, 0.5),
		bgColor = Color3.fromRGB(240, 92, 164),
		cornerPx = 12,
		strokeThickness = 0.055,
		text = "GIFT 79 R$",
		designSize = 28,
		autoLocalize = false,
		zIndex = 35,
	})

	CreateText({
		name = "EmptyTargetText",
		parent = giftDialog,
		text = "NO OTHER PLAYER IN SERVER",
		font = FONT_HEAVY,
		size = UDim2.new(1, -80, 0, 56),
		pos = UDim2.fromOffset(40, 340),
		color = Color3.fromRGB(110, 102, 134),
		designSize = 28,
		fitText = true,
		autoLocalize = false,
		strokeThickness = 0,
		zIndex = 36,
	})

	CreateCartoonButton({
		name = "CancelGiftButton",
		parent = giftDialog,
		size = UDim2.fromOffset(240, 68),
		pos = UDim2.new(0.5, 0, 1, -22),
		anchor = Vector2.new(0.5, 1),
		bgColor = Color3.fromRGB(118, 126, 148),
		cornerPx = 14,
		strokeThickness = 0.055,
		text = "CLOSE",
		designSize = 32,
		autoLocalize = true,
		zIndex = 34,
	})

	-- 8. 同步放大 LobbyFrame.PermanentShopButton（非包资源，大厅独占）
	local lobbyButtonUpdated = false
	local lobbyFrame = uiFolder:FindFirstChild("LobbyFrame")
	if lobbyFrame then
		local shopBtn = lobbyFrame:FindFirstChild("PermanentShopButton")
		if shopBtn and shopBtn:IsA("ImageButton") then
			shopBtn.Size = UDim2.fromOffset(250, 88)
			shopBtn.Position = UDim2.fromOffset(161, 277)
			local visual = shopBtn:FindFirstChild("VisualFrame")
			local btnText = if visual then visual:FindFirstChild("ButtonText") else nil
			if btnText and btnText:IsA("TextLabel") then
				btnText.TextSize = 34
				btnText:SetAttribute("DesignTextSize", 34)
				btnText:SetAttribute("FitText", true)
			end
			lobbyButtonUpdated = true
		end
	end

	return {
		status = "OK",
		totalDescendants = #root:GetDescendants(),
		hasPackageLink = root:FindFirstChild("PackageLink") ~= nil,
		lobbyButtonUpdated = lobbyButtonUpdated,
	}
end

return Build
