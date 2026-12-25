-- 3D 永久道具展台控制器：陈列预览模型、旋转悬浮动画、本地化 3D 信息卡与标牌直点/靠近按 E 购买（已购显示 OWNED）
--!strict
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")

local TranslationTool = require(ReplicatedStorage.Core.Scripts.Client.TranslationTool)
local Shared = ReplicatedStorage.Scripts.Shared
local Config = require(Shared.GameConfig)
local GameTexts = require(Shared.GameTexts)
local Lifecycle = require(Shared.LifecycleTool)
local NetMsg = require(Shared.NetMsg)

local Client = script.Parent.Parent
local ClientGameInfo = require(Client.ClientGameInfo)
local ClientMsg = require(Client.ClientMsg)

local Controller = {}
Controller.__index = Controller

local PROMPT_THROTTLE_SECONDS = 1.0
local BILLBOARD_SHOWCASE_CLEARANCE = 1.15 -- 标牌下边缘相对展品最高点的额外净空（studs，兼顾远距离像素偏移与底部尖角）

export type ExternalStandPromptRegistration = {
	standId: string,
	model: Model,
	promptAnchor: BasePart,
	prompt: ProximityPrompt?,
	getActionAndObject: () -> (string, string),
	onTrigger: () -> (),
}

export type ExternalPromptRegistrar = (ExternalStandPromptRegistration) -> () -> ()

local externalPromptRegistrar: ExternalPromptRegistrar? = nil
local activeController: Controller? = nil

local BUY_GRADIENT_AVAILABLE = ColorSequence.new(Color3.fromRGB(86, 224, 40), Color3.fromRGB(31, 150, 24))
local BUY_GRADIENT_OWNED = ColorSequence.new(Color3.fromRGB(255, 226, 98), Color3.fromRGB(244, 174, 34))
local BUY_STROKE_AVAILABLE = Color3.fromRGB(14, 40, 10)
local BUY_STROKE_OWNED = Color3.fromRGB(122, 82, 14)

type StandView = {
	itemId: number,
	model: Model,
	anchorCF: CFrame,
	spinSpeed: number,
	bobAmplitude: number,
	displayYawOffset: number,
	swingAmplitude: number,
	swingSpeed: number,
	showcaseModel: Model?,
	billboard: BillboardGui?,
	origPriceBadge: Frame?,
	origPriceLabel: TextLabel?,
	applyOrigStrike: (() -> ())?,
	buyButton: TextButton?,
	buttonGradient: UIGradient?,
	buttonStroke: UIStroke?,
	robuxIcon: ImageLabel?,
	priceLabel: TextLabel?,
	prompt: ProximityPrompt?,
	cfg: Config.PermanentItemConfig,
	unregisterExternal: (() -> ())?,
	lastPromptAt: number,
	phaseOffset: number,
}

export type Controller = typeof(setmetatable({} :: {
	scope: Lifecycle.Lifecycle?,
	stands: { StandView },
	elapsed: number,
}, Controller))

local function Color3ToHex(color: Color3): string
	return string.format(
		"#%02X%02X%02X",
		math.clamp(math.round(color.R * 255), 0, 255),
		math.clamp(math.round(color.G * 255), 0, 255),
		math.clamp(math.round(color.B * 255), 0, 255)
	)
end

local function EscapeRichText(text: string): string
	local out = string.gsub(text, "&", "&amp;")
	out = string.gsub(out, "<", "&lt;")
	out = string.gsub(out, ">", "&gt;")
	out = string.gsub(out, '"', "&quot;")
	out = string.gsub(out, "'", "&apos;")
	return out
end

local function FindNextNumericToken(text: string, startIndex: number): (number?, number?)
	local s1, e1 = string.find(text, "[xX]%d+", startIndex)
	local s2, e2 = string.find(text, "[%+%-]?%d+%.%d+%%?", startIndex)
	local s3, e3 = string.find(text, "[%+%-]?%d+%%?", startIndex)
	local bestS: number? = nil
	local bestE: number? = nil

	local function Consider(s: number?, e: number?): ()
		if s and e then
			if not bestS or s < bestS or (s == bestS and bestE and e > bestE) then
				bestS = s
				bestE = e
			end
		end
	end

	Consider(s1, e1)
	Consider(s2, e2)
	Consider(s3, e3)
	return bestS, bestE
end

local function FormatBulletRichText(rawText: string, accentHex: string): string
	local escaped = EscapeRichText(rawText)
	local parts: { string } = {}
	local cursor = 1
	local len = #escaped
	while cursor <= len do
		local tokenStart, tokenEnd = FindNextNumericToken(escaped, cursor)
		if not tokenStart or not tokenEnd then
			table.insert(parts, string.sub(escaped, cursor))
			break
		end
		if tokenStart > cursor then
			table.insert(parts, string.sub(escaped, cursor, tokenStart - 1))
		end
		local token = string.sub(escaped, tokenStart, tokenEnd)
		table.insert(parts, string.format('<font color="%s"><b>%s</b></font>', accentHex, token))
		cursor = tokenEnd + 1
	end
	return table.concat(parts)
end

local function FindPreviewTemplate(modelName: string): Model?
	local models = ReplicatedStorage:FindFirstChild("Models")
	if not models then
		return nil
	end
	for _, folderName in { "Previews", "Effects" } do
		local folder = models:FindFirstChild(folderName)
		local node = if folder then folder:FindFirstChild(modelName) else nil
		if node and node:IsA("Model") then
			return node
		end
	end
	return nil
end

local function TriggerStandPurchase(standView: StandView, cfg: Config.PermanentItemConfig): ()
	if ClientGameInfo.HasPermanentItem(standView.itemId) then
		return
	end
	local now = os.clock()
	if now - standView.lastPromptAt < PROMPT_THROTTLE_SECONDS then
		return
	end
	standView.lastPromptAt = now

	local buyer = Players.LocalPlayer
	if cfg.productId > 0 and buyer then
		NetMsg.FireRequestPrepareGiftPurchase(buyer.UserId, cfg.id)
	else
		warn("[PermanentDisplayStandController] ProductId not configured for item", cfg.id)
	end
end

local function RefreshStandStates(self: Controller): ()
	for _, stand in self.stands do
		local cfg = Config.PermanentItems[stand.itemId]
		if not cfg then
			continue
		end
		local owned = ClientGameInfo.HasPermanentItem(stand.itemId)

		if stand.origPriceBadge then
			local showOrig = not owned and cfg.originalPriceRobux ~= nil and cfg.originalPriceRobux > 0
			stand.origPriceBadge.Visible = showOrig
			if showOrig and stand.origPriceLabel and cfg.originalPriceRobux then
				TranslationTool.CustomAutoLocalizeTextLabel(
					stand.origPriceLabel,
					GameTexts.PermanentShop.PermShopPriceTag.source,
					GameTexts.PermanentShop.PermShopPriceTag.key,
					{ tostring(cfg.originalPriceRobux) }
				)
				if stand.applyOrigStrike then
					stand.applyOrigStrike()
				end
			end
		end

		if stand.buyButton then
			stand.buyButton.Interactable = not owned
		end
		if stand.buttonGradient then
			stand.buttonGradient.Color = if owned then BUY_GRADIENT_OWNED else BUY_GRADIENT_AVAILABLE
		end
		if stand.buttonStroke then
			stand.buttonStroke.Color = if owned then BUY_STROKE_OWNED else BUY_STROKE_AVAILABLE
		end

		if stand.priceLabel then
			if owned then
				if stand.robuxIcon then
					stand.robuxIcon.Visible = false
				end
				stand.priceLabel.Size = UDim2.fromScale(0.92, 0.92)
				TranslationTool.CustomAutoLocalizeTextLabel(stand.priceLabel, GameTexts.PermanentShop.PermShopOwnedTag.source)
			else
				if stand.robuxIcon then
					stand.robuxIcon.Visible = true
				end
				stand.priceLabel.Size = UDim2.fromScale(0.54, 0.96)
				stand.priceLabel.AutoLocalize = false
				stand.priceLabel.Text = tostring(cfg.priceRobux)
			end
		end

		if stand.prompt then
			if owned then
				TranslationTool.CustomAutoLocalizeProximityPrompt(
					stand.prompt,
					GameTexts.PermanentShop.PermShopOwnedTag.source,
					nil,
					nil,
					cfg.name_t
				)
			else
				TranslationTool.CustomAutoLocalizeProximityPrompt(
					stand.prompt,
					GameTexts.PermanentShop.PermShopStandBuyAction.source,
					nil,
					nil,
					cfg.name_t
				)
			end
		end
	end
end

local function CreateStandBillboard(
	mountedBillboard: BillboardGui?,
	fallbackTemplate: BillboardGui?,
	playerGui: PlayerGui,
	anchor: BasePart,
	cfg: Config.PermanentItemConfig,
	scope: Lifecycle.Lifecycle
): (BillboardGui?, Frame?, TextLabel?, (() -> ())?, TextButton?, UIGradient?, UIStroke?, ImageLabel?, TextLabel?)
	local useSceneMounted = mountedBillboard ~= nil
	local billboard: BillboardGui
	if mountedBillboard then
		-- 优先接管场景已挂载标牌，保留 Edit 调整的几何与视觉样式，仅移入 PlayerGui 实现可点击与客户端隔离
		billboard = mountedBillboard
	elseif fallbackTemplate then
		billboard = fallbackTemplate:Clone()
	else
		return nil, nil, nil, nil, nil, nil, nil, nil, nil
	end

	billboard.Name = "StandInfo_" .. tostring(cfg.id)
	billboard.Adornee = anchor
	billboard.Enabled = true
	billboard.Parent = playerGui
	scope:Own(billboard)

	local rootContainer = billboard:FindFirstChild("RootContainer")
	local container: Instance = if rootContainer then rootContainer else billboard

	local cardFrame = container:FindFirstChild("CardFrame")
	if cardFrame and cardFrame:IsA("Frame") then
		if not useSceneMounted then
			local cardStroke = cardFrame:FindFirstChild("CardStroke")
			if cardStroke and cardStroke:IsA("UIStroke") then
				cardStroke.Color = cfg.accentColor
			end
		end

		local titleLabel = cardFrame:FindFirstChild("TitleText")
		if titleLabel and titleLabel:IsA("TextLabel") then
			if not useSceneMounted then
				titleLabel.TextColor3 = cfg.accentColor
			end
			TranslationTool.CustomAutoLocalizeTextLabel(titleLabel, cfg.name_t)
		end

		local subtitleNode = cardFrame:FindFirstChild("SubtitleText")
		if subtitleNode and subtitleNode:IsA("TextLabel") then
			local existingList = cardFrame:FindFirstChild("SubtitleListFrame")
			if existingList then
				existingList:Destroy()
			end
			local subtitleLines = cfg.standSubtitleLines_t
			local accentHex = Color3ToHex(cfg.accentColor)
			local function BindFormattedSubtitle(label: TextLabel, sourceText: string): ()
				local lastFormatted = ""
				local function FormatLabel(): ()
					local current = label.Text
					if current == lastFormatted then
						return
					end
					local formatted = FormatBulletRichText(current, accentHex)
					lastFormatted = formatted
					if current ~= formatted then
						label.Text = formatted
					end
				end
				TranslationTool.CustomAutoLocalizeTextLabel(label, sourceText)
				FormatLabel()
				scope:Connect(label:GetPropertyChangedSignal("Text"):Connect(FormatLabel))
			end
			local function CopyChildConstraint(sourceLabel: TextLabel, targetLabel: TextLabel, className: string): ()
				local child = sourceLabel:FindFirstChildWhichIsA(className)
				if child then
					child:Clone().Parent = targetLabel
				end
			end

			if #subtitleLines == 0 then
				subtitleNode.Visible = false
			elseif #subtitleLines == 1 then
				subtitleNode.Visible = true
				BindFormattedSubtitle(subtitleNode, subtitleLines[1])
			else
				-- 多行列表：保持原 BillboardGui 尺寸，重分配 CardFrame 内部垂直空间并确保 TextScaled 正常生效
				if titleLabel and titleLabel:IsA("TextLabel") then
					titleLabel.Position = UDim2.new(titleLabel.Position.X.Scale, titleLabel.Position.X.Offset, 0.05, 0)
					titleLabel.Size = UDim2.new(titleLabel.Size.X.Scale, titleLabel.Size.X.Offset, 0.30, 0)
				end

				subtitleNode.Visible = false
				local listFrame = Instance.new("Frame")
				listFrame.Name = "SubtitleListFrame"
				listFrame.AnchorPoint = subtitleNode.AnchorPoint
				listFrame.Position = UDim2.new(subtitleNode.Position.X.Scale, subtitleNode.Position.X.Offset, 0.37, 0)
				listFrame.Size = UDim2.new(subtitleNode.Size.X.Scale, subtitleNode.Size.X.Offset, 0.40, 0)
				listFrame.BackgroundTransparency = 1
				listFrame.BorderSizePixel = 0
				listFrame.ZIndex = subtitleNode.ZIndex
				listFrame.LayoutOrder = subtitleNode.LayoutOrder
				listFrame.Parent = cardFrame
				scope:Own(listFrame)

				local padding = Instance.new("UIPadding")
				padding.PaddingLeft = UDim.new(0.04, 0)
				padding.PaddingRight = UDim.new(0.04, 0)
				padding.Parent = listFrame

				local rowGapScale = 0.08
				local layout = Instance.new("UIListLayout")
				layout.FillDirection = Enum.FillDirection.Vertical
				layout.HorizontalAlignment = Enum.HorizontalAlignment.Left
				layout.VerticalAlignment = Enum.VerticalAlignment.Center
				layout.SortOrder = Enum.SortOrder.LayoutOrder
				layout.Padding = UDim.new(rowGapScale, 0)
				layout.Parent = listFrame

				local rowHeightScale = math.max(0.1, (1 - rowGapScale * (#subtitleLines - 1)) / #subtitleLines)
				for index, line in subtitleLines do
					local rowFrame = Instance.new("Frame")
					rowFrame.Name = "SubtitleRow_" .. tostring(index)
					rowFrame.Size = UDim2.fromScale(1, rowHeightScale)
					rowFrame.BackgroundTransparency = 1
					rowFrame.BorderSizePixel = 0
					rowFrame.ZIndex = subtitleNode.ZIndex
					rowFrame.LayoutOrder = index
					rowFrame.Parent = listFrame

					local bulletDot = Instance.new("TextLabel")
					bulletDot.Name = "BulletDot"
					bulletDot.AutoLocalize = false
					bulletDot.BackgroundTransparency = 1
					bulletDot.AnchorPoint = Vector2.new(0, 0.5)
					bulletDot.Position = UDim2.fromScale(0, 0.5)
					bulletDot.Size = UDim2.fromScale(0.06, 1)
					bulletDot.Text = "•"
					bulletDot.TextColor3 = cfg.accentColor
					bulletDot.FontFace = subtitleNode.FontFace
					bulletDot.TextWrapped = true
					bulletDot.TextScaled = true
					bulletDot.TextStrokeColor3 = subtitleNode.TextStrokeColor3
					bulletDot.TextStrokeTransparency = subtitleNode.TextStrokeTransparency
					bulletDot.TextXAlignment = Enum.TextXAlignment.Center
					bulletDot.TextYAlignment = Enum.TextYAlignment.Center
					bulletDot.ZIndex = subtitleNode.ZIndex
					bulletDot.Parent = rowFrame
					CopyChildConstraint(subtitleNode, bulletDot, "UIStroke")
					local bulletStroke = bulletDot:FindFirstChildWhichIsA("UIStroke")
					if bulletStroke then
						bulletStroke.Thickness *= 0.72
					end

					local itemLabel = Instance.new("TextLabel")
					itemLabel.Name = "ItemText"
					itemLabel.AutoLocalize = false
					itemLabel.BackgroundTransparency = 1
					itemLabel.Position = UDim2.fromScale(0.07, 0)
					itemLabel.Size = UDim2.fromScale(0.93, 1)
					itemLabel.FontFace = subtitleNode.FontFace
					itemLabel.TextColor3 = subtitleNode.TextColor3
					itemLabel.TextTransparency = subtitleNode.TextTransparency
					itemLabel.TextStrokeColor3 = subtitleNode.TextStrokeColor3
					itemLabel.TextStrokeTransparency = subtitleNode.TextStrokeTransparency
					itemLabel.TextSize = subtitleNode.TextSize
					itemLabel.TextWrapped = true
					itemLabel.TextScaled = true
					itemLabel.RichText = true
					itemLabel.TextXAlignment = Enum.TextXAlignment.Left
					itemLabel.TextYAlignment = Enum.TextYAlignment.Center
					itemLabel.ZIndex = subtitleNode.ZIndex
					itemLabel.Parent = rowFrame
					CopyChildConstraint(subtitleNode, itemLabel, "UIStroke")
					local itemStroke = itemLabel:FindFirstChildWhichIsA("UIStroke")
					if itemStroke then
						itemStroke.Thickness *= 0.72
					end
					CopyChildConstraint(subtitleNode, itemLabel, "UITextSizeConstraint")

					BindFormattedSubtitle(itemLabel, line)
				end
			end
		end
	end

	local pointerWrap = container:FindFirstChild("PointerWrap")
	local pointerDiamond = if pointerWrap then pointerWrap:FindFirstChild("PointerDiamond") else nil
	if not useSceneMounted and pointerDiamond and pointerDiamond:IsA("Frame") then
		pointerDiamond.BackgroundColor3 = cfg.accentColor
	end

	local buyButtonNode = container:FindFirstChild("BuyButton")
	local buyButton = if buyButtonNode and buyButtonNode:IsA("TextButton") then buyButtonNode else nil
	local buttonGradientNode = if buyButton then buyButton:FindFirstChild("ButtonGradient") else nil
	local buttonGradient = if buttonGradientNode and buttonGradientNode:IsA("UIGradient") then buttonGradientNode else nil
	local buttonStrokeNode = if buyButton then buyButton:FindFirstChild("ButtonStroke") else nil
	local buttonStroke = if buttonStrokeNode and buttonStrokeNode:IsA("UIStroke") then buttonStrokeNode else nil
	local robuxIconNode = if buyButton then buyButton:FindFirstChild("RobuxIcon", true) else nil
	local robuxIcon = if robuxIconNode and robuxIconNode:IsA("ImageLabel") then robuxIconNode else nil
	local priceTextNode = if buyButton then buyButton:FindFirstChild("PriceText", true) else nil
	local priceLabel = if priceTextNode and priceTextNode:IsA("TextLabel") then priceTextNode else nil

	local origBadgeNode = if cardFrame then cardFrame:FindFirstChild("OrigPriceBadge") else nil
	if not origBadgeNode and buyButton then
		origBadgeNode = buyButton:FindFirstChild("OrigPriceBadge")
	end
	local origBadge = if origBadgeNode and origBadgeNode:IsA("Frame") then origBadgeNode else nil
	local origTextNode = if origBadge then origBadge:FindFirstChild("OrigPriceText") else nil
	local origLabel = if origTextNode and origTextNode:IsA("TextLabel") then origTextNode else nil
	local applyOrigStrike: (() -> ())? = nil
	if origLabel then
		local lastFormattedOrig = ""
		local function FormatOrig(): ()
			local current = origLabel.Text
			if current == lastFormattedOrig then
				return
			end
			local formatted = "<s>" .. EscapeRichText(current) .. "</s>"
			lastFormattedOrig = formatted
			if current ~= formatted then
				origLabel.Text = formatted
			end
		end
		applyOrigStrike = FormatOrig
		scope:Connect(origLabel:GetPropertyChangedSignal("Text"):Connect(FormatOrig))
	end

	return billboard, origBadge, origLabel, applyOrigStrike, buyButton, buttonGradient, buttonStroke, robuxIcon, priceLabel
end

function Controller.new(): Controller
	return setmetatable({
		scope = nil,
		stands = {},
		elapsed = 0,
	}, Controller)
end

local function UnregisterStandExternal(stand: StandView): ()
	if stand.unregisterExternal then
		local cleanup = stand.unregisterExternal
		stand.unregisterExternal = nil
		cleanup()
	end
end

local function SyncStandExternalRegistration(stand: StandView): ()
	UnregisterStandExternal(stand)
	local registrar = externalPromptRegistrar
	local localPlayer = Players.LocalPlayer
	if not registrar or not localPlayer or localPlayer.CameraMode ~= Enum.CameraMode.LockFirstPerson then
		return
	end
	local promptAnchor = stand.model:FindFirstChild("PromptAnchor")
	if not promptAnchor or not promptAnchor:IsA("BasePart") then
		return
	end
	local cfg = stand.cfg
	stand.unregisterExternal = registrar({
		standId = "PermanentStand_" .. tostring(cfg.id) .. "_" .. stand.model.Name,
		model = stand.model,
		promptAnchor = promptAnchor,
		prompt = stand.prompt,
		getActionAndObject = function(): (string, string)
			local prompt = stand.prompt
			if prompt and prompt.ActionText ~= "" then
				local obj = if prompt.ObjectText ~= "" then prompt.ObjectText else cfg.name_t
				return prompt.ActionText, obj
			end
			local owned = ClientGameInfo.HasPermanentItem(cfg.id)
			local action = if owned
				then GameTexts.PermanentShop.PermShopOwnedTag.source
				else GameTexts.PermanentShop.PermShopStandBuyAction.source
			return action, cfg.name_t
		end,
		onTrigger = function(): ()
			TriggerStandPurchase(stand, cfg)
		end,
	})
end

function Controller.SetExternalPromptRegistrar(registrar: ExternalPromptRegistrar?): ()
	externalPromptRegistrar = registrar
	local active = activeController
	if active then
		for _, stand in active.stands do
			SyncStandExternalRegistration(stand)
		end
	end
end

function Controller.Init(self: Controller): ()
	if self.scope then
		return
	end
	activeController = self
	local scope = Lifecycle.new()
	self.scope = scope
	self.elapsed = 0

	local localPlayer = Players.LocalPlayer
	local playerGui = if localPlayer then localPlayer:WaitForChild("PlayerGui") :: PlayerGui else nil
	local uiFolder = ReplicatedStorage:FindFirstChild("UI")
	local billboardTemplateNode = if uiFolder then uiFolder:FindFirstChild("LobbyDisplayStandBillboard") else nil
	local billboardTemplate = if billboardTemplateNode and billboardTemplateNode:IsA("BillboardGui") then billboardTemplateNode else nil

	local folder = workspace:FindFirstChild("PermanentDisplayStands")
	if folder then
		for idx, child in folder:GetChildren() do
			if child:IsA("Model") then
				local itemId = child:GetAttribute("PermanentItemId")
				local anchor = child:FindFirstChild("ShowcaseAnchor")
				if type(itemId) == "number" and itemId >= 1 and math.floor(itemId) == itemId and Config.PermanentItems[itemId] and anchor and anchor:IsA("BasePart") then
					local cfg = Config.PermanentItems[itemId]
					local oldBb = child:FindFirstChild("InfoBillboard")
					if oldBb and oldBb:IsA("BillboardGui") then
						oldBb.Enabled = false
					end

					if not cfg.showInShop then
						-- 已下架商品隐藏展台实体、标牌与交互提示
						for _, desc in child:GetDescendants() do
							if desc:IsA("BasePart") then
								desc.Transparency = 1
								desc.CanCollide = false
								desc.CanQuery = false
							elseif desc:IsA("ProximityPrompt") then
								desc.Enabled = false
							elseif desc:IsA("BillboardGui") then
								desc.Enabled = false
							elseif desc:IsA("ParticleEmitter") then
								desc.Enabled = false
							elseif desc:IsA("Light") then
								desc.Enabled = false
							end
						end
					else
						local rawBob = child:GetAttribute("BobAmplitude")
						local bobAmplitude = if type(rawBob) == "number" then rawBob else 0.22
						local tpl = FindPreviewTemplate(cfg.previewModel)
						local showcase: Model? = nil
						local showcaseTopOffsetY = 0
						if tpl then
							local clone = tpl:Clone()
							clone.Name = "ShowcasePreview_" .. tostring(itemId)
							clone.Archivable = false
							for _, desc in clone:GetDescendants() do
								if desc:IsA("BasePart") then
									desc.Anchored = true
									desc.CanCollide = false
									desc.CanTouch = false
									desc.CanQuery = false
								elseif desc:IsA("ParticleEmitter") then
									if desc.Name == "GoldSparkle" then
										desc.Enabled = true
									elseif desc.Name == "SaleBurstEmitter" or desc.Name == "TurboFlameEmitter" then
										desc.Enabled = false
									end
								end
							end
							local rawStandScale = child:GetAttribute("DisplayScale")
							local rawModelScale = tpl:GetAttribute("DisplayScale")
							local displayScale = if type(rawStandScale) == "number" and rawStandScale > 0
								then rawStandScale
								elseif type(rawModelScale) == "number" and rawModelScale > 0 then rawModelScale
								else 1
							clone:ScaleTo(clone:GetScale() * 1.25 * displayScale)
							local bounds = clone:GetBoundingBox()
							local pivot = clone:GetPivot()
							local centered = CFrame.new(bounds.Position) * pivot.Rotation
							local primary = clone.PrimaryPart
							if primary then
								primary.PivotOffset = primary.CFrame:ToObjectSpace(centered)
							else
								clone.WorldPivot = centered
							end
							local outline = Instance.new("Highlight")
							outline.DepthMode = Enum.HighlightDepthMode.Occluded
							outline.FillTransparency = 0.94
							outline.OutlineColor = Color3.fromRGB(255, 228, 169)
							outline.OutlineTransparency = 0.32
							outline.Adornee = clone
							outline.Parent = clone
							local rawDisplayYaw = child:GetAttribute("DisplayYawOffset")
							local rawTplYaw = tpl:GetAttribute("DisplayYawOffset")
							local displayYawOffset = if type(rawDisplayYaw) == "number"
								then rawDisplayYaw
								elseif type(rawTplYaw) == "number" then rawTplYaw
								else 0
							clone:PivotTo(anchor.CFrame * CFrame.Angles(0, math.rad(displayYawOffset), 0))
							local placedCF, placedSize = clone:GetBoundingBox()
							showcaseTopOffsetY = math.max(0, (placedCF.Position.Y + placedSize.Y * 0.5) - anchor.Position.Y)
							clone.Parent = child
							scope:Own(clone)
							showcase = clone
						end

						local billboard: BillboardGui? = nil
						local origBadge: Frame? = nil
						local origLabel: TextLabel? = nil
						local applyOrigStrike: (() -> ())? = nil
						local buyButton: TextButton? = nil
						local buttonGradient: UIGradient? = nil
						local buttonStroke: UIStroke? = nil
						local robuxIcon: ImageLabel? = nil
						local priceLabel: TextLabel? = nil
						local mountedNode = anchor:FindFirstChild("StandBillboardGui") or child:FindFirstChild("StandBillboardGui")
						local mountedBillboard = if mountedNode and mountedNode:IsA("BillboardGui") then mountedNode else nil
						if (mountedBillboard or billboardTemplate) and playerGui then
							billboard, origBadge, origLabel, applyOrigStrike, buyButton, buttonGradient, buttonStroke, robuxIcon, priceLabel =
								CreateStandBillboard(mountedBillboard, billboardTemplate, playerGui, anchor, cfg, scope)
							if billboard then
								local baseOffsetY = if billboard.StudsOffsetWorldSpace.Y > 0
									then billboard.StudsOffsetWorldSpace.Y
									else billboard.StudsOffset.Y
								local billboardHalfHeightStuds = billboard.Size.Y.Scale * 0.5
								local requiredCenterY = showcaseTopOffsetY + bobAmplitude + billboardHalfHeightStuds + BILLBOARD_SHOWCASE_CLEARANCE
								local targetOffsetY = math.max(baseOffsetY, requiredCenterY)
								billboard.AlwaysOnTop = false
								billboard.StudsOffset = Vector3.new(billboard.StudsOffset.X, 0, billboard.StudsOffset.Z)
								billboard.StudsOffsetWorldSpace = Vector3.new(billboard.StudsOffsetWorldSpace.X, targetOffsetY, billboard.StudsOffsetWorldSpace.Z)
							end
						end

						local promptAnchor = child:FindFirstChild("PromptAnchor")
						local prompt = if promptAnchor then promptAnchor:FindFirstChildWhichIsA("ProximityPrompt") else nil
						if prompt then
							prompt.AutoLocalize = false
						end

						local rawSpin = child:GetAttribute("SpinSpeed")
						local rawStandYaw = child:GetAttribute("DisplayYawOffset")
						local rawTplYaw = if tpl then tpl:GetAttribute("DisplayYawOffset") else nil
						local displayYawOffset = if type(rawStandYaw) == "number"
							then rawStandYaw
							elseif type(rawTplYaw) == "number" then rawTplYaw
							else 0
						local rawStandSwingAmp = child:GetAttribute("SwingAmplitude")
						local rawTplSwingAmp = if tpl then tpl:GetAttribute("SwingAmplitude") else nil
						local swingAmplitude = if type(rawStandSwingAmp) == "number"
							then rawStandSwingAmp
							elseif type(rawTplSwingAmp) == "number" then rawTplSwingAmp
							else 0
						local rawStandSwingSpd = child:GetAttribute("SwingSpeed")
						local rawTplSwingSpd = if tpl then tpl:GetAttribute("SwingSpeed") else nil
						local swingSpeed = if type(rawStandSwingSpd) == "number" and rawStandSwingSpd > 0
							then rawStandSwingSpd
							elseif type(rawTplSwingSpd) == "number" and rawTplSwingSpd > 0 then rawTplSwingSpd
							else 1.4

						local standView: StandView = {
							itemId = itemId,
							model = child,
							anchorCF = anchor.CFrame,
							spinSpeed = if type(rawSpin) == "number" then rawSpin else 42,
							bobAmplitude = bobAmplitude,
							displayYawOffset = displayYawOffset,
							swingAmplitude = swingAmplitude,
							swingSpeed = swingSpeed,
							showcaseModel = showcase,
							billboard = billboard,
							origPriceBadge = origBadge,
							origPriceLabel = origLabel,
							applyOrigStrike = applyOrigStrike,
							buyButton = buyButton,
							buttonGradient = buttonGradient,
							buttonStroke = buttonStroke,
							robuxIcon = robuxIcon,
							priceLabel = priceLabel,
							prompt = prompt,
							cfg = cfg,
							unregisterExternal = nil,
							lastPromptAt = 0,
							phaseOffset = idx * 1.1,
						}
						table.insert(self.stands, standView)
						SyncStandExternalRegistration(standView)

						if buyButton then
							scope:Connect(buyButton.Activated:Connect(function(): ()
								TriggerStandPurchase(standView, cfg)
							end))
						end

						if prompt then
							scope:Connect(prompt.Triggered:Connect(function(): ()
								TriggerStandPurchase(standView, cfg)
							end))
						end
					end
				end
			end
		end
	end

	scope:Connect(ClientMsg.ConnectLocalPermanentDataChanged(function(): ()
		RefreshStandStates(self)
	end))
	scope:Connect(RunService.RenderStepped:Connect(function(dt: number): ()
		self.elapsed += dt
		for _, stand in self.stands do
			if stand.showcaseModel then
				local bob = math.sin(self.elapsed * 2.2 + stand.phaseOffset) * stand.bobAmplitude
				local baseYaw = math.rad(stand.displayYawOffset)
				local dynamicYaw = if stand.swingAmplitude > 0
					then math.rad(math.sin(self.elapsed * stand.swingSpeed + stand.phaseOffset) * stand.swingAmplitude)
					else math.rad(self.elapsed * stand.spinSpeed)
				stand.showcaseModel:PivotTo(stand.anchorCF * CFrame.new(0, bob, 0) * CFrame.Angles(0, baseYaw + dynamicYaw, 0))
			end
		end
	end))

	RefreshStandStates(self)
end

function Controller.Destroy(self: Controller): ()
	for _, stand in self.stands do
		UnregisterStandExternal(stand)
	end
	if activeController == self then
		activeController = nil
	end
	if self.scope then
		self.scope:Destroy()
		self.scope = nil
	end
	table.clear(self.stands)
end

return Controller
