-- 大厅 3D 永久道具展台控制器：陈列预览模型、旋转悬浮动画、本地化 3D 信息卡与靠近按 E 直通购买（已购显示 OWNED）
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

local PRICE_GRADIENT_GOLD = ColorSequence.new(Color3.fromRGB(255, 226, 98), Color3.fromRGB(244, 174, 34))
local PRICE_GRADIENT_OWNED = ColorSequence.new(Color3.fromRGB(92, 236, 146), Color3.fromRGB(46, 186, 102))
local PILL_STROKE_GOLD = Color3.fromRGB(255, 240, 170)
local PILL_STROKE_OWNED = Color3.fromRGB(178, 255, 206)

type StandView = {
	itemId: number,
	model: Model,
	anchorCF: CFrame,
	spinSpeed: number,
	bobAmplitude: number,
	showcaseModel: Model?,
	billboard: BillboardGui?,
	origPriceBadge: Frame?,
	origPriceLabel: TextLabel?,
	applyOrigStrike: (() -> ())?,
	pricePill: Frame?,
	pillGradient: UIGradient?,
	pillStroke: UIStroke?,
	priceLabel: TextLabel?,
	prompt: ProximityPrompt?,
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

		if stand.pillGradient then
			stand.pillGradient.Color = if owned then PRICE_GRADIENT_OWNED else PRICE_GRADIENT_GOLD
		end
		if stand.pillStroke then
			stand.pillStroke.Color = if owned then PILL_STROKE_OWNED else PILL_STROKE_GOLD
		end

		if stand.priceLabel then
			if owned then
				TranslationTool.CustomAutoLocalizeTextLabel(stand.priceLabel, GameTexts.PermanentShop.PermShopOwnedTag.source)
			else
				TranslationTool.CustomAutoLocalizeTextLabel(
					stand.priceLabel,
					GameTexts.PermanentShop.PermShopPriceTag.source,
					GameTexts.PermanentShop.PermShopPriceTag.key,
					{ tostring(cfg.priceRobux) }
				)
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
	template: BillboardGui,
	playerGui: PlayerGui,
	anchor: BasePart,
	cfg: Config.PermanentItemConfig,
	scope: Lifecycle.Lifecycle
): (BillboardGui, Frame?, TextLabel?, (() -> ())?, Frame?, UIGradient?, UIStroke?, TextLabel?)
	local billboard = template:Clone()
	billboard.Name = "StandInfo_" .. tostring(cfg.id)
	billboard.Adornee = anchor
	billboard.Enabled = true
	billboard.Parent = playerGui
	scope:Own(billboard)

	local cardFrame = billboard:FindFirstChild("CardFrame")
	if not cardFrame or not cardFrame:IsA("Frame") then
		return billboard, nil, nil, nil, nil, nil, nil, nil
	end

	local cardStroke = cardFrame:FindFirstChild("CardStroke")
	if cardStroke and cardStroke:IsA("UIStroke") then
		cardStroke.Color = cfg.accentColor
	end

	local headerRow = cardFrame:FindFirstChild("HeaderRow")
	local titleLabel = if headerRow then headerRow:FindFirstChild("TitleText") else nil
	if titleLabel and titleLabel:IsA("TextLabel") then
		titleLabel.TextColor3 = cfg.accentColor
		TranslationTool.CustomAutoLocalizeTextLabel(titleLabel, cfg.name_t)
	end

	local pricePillNode = if headerRow then headerRow:FindFirstChild("PricePill") else nil
	local pricePill = if pricePillNode and pricePillNode:IsA("Frame") then pricePillNode else nil
	local pillGradientNode = if pricePill then pricePill:FindFirstChild("PillGradient") else nil
	local pillGradient = if pillGradientNode and pillGradientNode:IsA("UIGradient") then pillGradientNode else nil
	local pillStrokeNode = if pricePill then pricePill:FindFirstChild("PillStroke") else nil
	local pillStroke = if pillStrokeNode and pillStrokeNode:IsA("UIStroke") then pillStrokeNode else nil
	local priceTextNode = if pricePill then pricePill:FindFirstChild("PriceText") else nil
	local priceLabel = if priceTextNode and priceTextNode:IsA("TextLabel") then priceTextNode else nil

	local origBadgeNode = if pricePill then pricePill:FindFirstChild("OrigPriceBadge") else nil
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

	local subtitleNode = cardFrame:FindFirstChild("SubtitleText")
	if subtitleNode and subtitleNode:IsA("TextLabel") then
		if cfg.standSubtitle_t ~= "" then
			subtitleNode.Visible = true
			TranslationTool.CustomAutoLocalizeTextLabel(subtitleNode, cfg.standSubtitle_t)
		else
			subtitleNode.Visible = false
		end
	end

	local bulletList = cardFrame:FindFirstChild("BulletList")
	local bulletTemplate = if bulletList then bulletList:FindFirstChild("BulletRowTemplate") else nil
	local bulletLayout = if bulletList then bulletList:FindFirstChildWhichIsA("UIListLayout") else nil
	if bulletList and bulletTemplate and bulletTemplate:IsA("Frame") then
		bulletTemplate.Visible = false
		local bulletCount = #cfg.standBullets_t
		local rowHeight = if bulletCount > 3 then math.max(0.14, (1 - (bulletCount - 1) * 0.05) / bulletCount) else 0.29
		if bulletLayout and bulletCount > 3 then
			bulletLayout.Padding = UDim.new(0.05, 0)
		end
		local accentHex = Color3ToHex(cfg.accentColor)
		for index, bulletSource in cfg.standBullets_t do
			local row = bulletTemplate:Clone()
			row.Name = "BulletRow_" .. tostring(index)
			row.LayoutOrder = index
			row.Size = UDim2.fromScale(1, rowHeight)
			row.Visible = true
			row.Parent = bulletList

			local dotWrap = row:FindFirstChild("DotWrap")
			local dotDiamond = if dotWrap then dotWrap:FindFirstChild("DotDiamond") else nil
			if dotDiamond and dotDiamond:IsA("Frame") then
				dotDiamond.BackgroundColor3 = cfg.accentColor
			else
				local dotLabel = row:FindFirstChild("DotLabel")
				if dotLabel and dotLabel:IsA("TextLabel") then
					dotLabel.TextColor3 = cfg.accentColor
				end
			end

			local bulletText = row:FindFirstChild("BulletText")
			if bulletText and bulletText:IsA("TextLabel") then
				local lastFormattedBullet = ""
				local function FormatBullet(): ()
					local current = bulletText.Text
					if current == lastFormattedBullet then
						return
					end
					local formatted = FormatBulletRichText(current, accentHex)
					lastFormattedBullet = formatted
					if current ~= formatted then
						bulletText.Text = formatted
					end
				end
				TranslationTool.CustomAutoLocalizeTextLabel(bulletText, bulletSource)
				FormatBullet()
				scope:Connect(bulletText:GetPropertyChangedSignal("Text"):Connect(FormatBullet))
			end
		end
	end

	return billboard, origBadge, origLabel, applyOrigStrike, pricePill, pillGradient, pillStroke, priceLabel
end

function Controller.new(): Controller
	return setmetatable({
		scope = nil,
		stands = {},
		elapsed = 0,
	}, Controller)
end

function Controller.Init(self: Controller): ()
	if self.scope then
		return
	end
	local scope = Lifecycle.new()
	self.scope = scope
	self.elapsed = 0

	local localPlayer = Players.LocalPlayer
	local playerGui = if localPlayer then localPlayer:WaitForChild("PlayerGui") :: PlayerGui else nil
	local uiFolder = ReplicatedStorage:WaitForChild("UI")
	local billboardTemplateNode = uiFolder:WaitForChild("LobbyDisplayStandBillboard")
	local billboardTemplate = if billboardTemplateNode:IsA("BillboardGui") then billboardTemplateNode else nil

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
						local tpl = FindPreviewTemplate(cfg.previewModel)
						local showcase: Model? = nil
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
							clone:ScaleTo(clone:GetScale() * 1.25)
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
							clone:PivotTo(anchor.CFrame)
							clone.Parent = child
							scope:Own(clone)
							showcase = clone
						end

						local billboard: BillboardGui? = nil
						local origBadge: Frame? = nil
						local origLabel: TextLabel? = nil
						local applyOrigStrike: (() -> ())? = nil
						local pricePill: Frame? = nil
						local pillGradient: UIGradient? = nil
						local pillStroke: UIStroke? = nil
						local priceLabel: TextLabel? = nil
						if billboardTemplate and playerGui then
							billboard, origBadge, origLabel, applyOrigStrike, pricePill, pillGradient, pillStroke, priceLabel =
								CreateStandBillboard(billboardTemplate, playerGui, anchor, cfg, scope)
						end

						local promptAnchor = child:FindFirstChild("PromptAnchor")
						local prompt = if promptAnchor then promptAnchor:FindFirstChildWhichIsA("ProximityPrompt") else nil
						if prompt then
							prompt.AutoLocalize = false
						end

						local rawSpin = child:GetAttribute("SpinSpeed")
						local rawBob = child:GetAttribute("BobAmplitude")

						local standView: StandView = {
							itemId = itemId,
							model = child,
							anchorCF = anchor.CFrame,
							spinSpeed = if type(rawSpin) == "number" then rawSpin else 42,
							bobAmplitude = if type(rawBob) == "number" then rawBob else 0.22,
							showcaseModel = showcase,
							billboard = billboard,
							origPriceBadge = origBadge,
							origPriceLabel = origLabel,
							applyOrigStrike = applyOrigStrike,
							pricePill = pricePill,
							pillGradient = pillGradient,
							pillStroke = pillStroke,
							priceLabel = priceLabel,
							prompt = prompt,
							lastPromptAt = 0,
							phaseOffset = idx * 1.1,
						}
						table.insert(self.stands, standView)

						if prompt then
							scope:Connect(prompt.Triggered:Connect(function(): ()
								if ClientGameInfo.HasPermanentItem(itemId) then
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
									warn("[ClientLobbyDisplayStandController] ProductId not configured for item", cfg.id)
								end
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
				local yaw = math.rad(self.elapsed * stand.spinSpeed)
				stand.showcaseModel:PivotTo(stand.anchorCF * CFrame.new(0, bob, 0) * CFrame.Angles(0, yaw, 0))
			end
		end
	end))

	RefreshStandStates(self)
end

function Controller.Destroy(self: Controller): ()
	if self.scope then
		self.scope:Destroy()
		self.scope = nil
	end
	table.clear(self.stands)
end

return Controller
