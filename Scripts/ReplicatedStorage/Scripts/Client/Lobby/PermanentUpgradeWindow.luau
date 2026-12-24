-- 大厅永久升级弹窗控制器：展示三项钻石永久升级卡片、5 级进度圆点、余额不足提示及幂等防连点购买
--!strict
local HttpService = game:GetService("HttpService")
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local NumberExtension = require(ReplicatedStorage.Core.Scripts.Shared.NumberExtension)
local TranslationTool = require(ReplicatedStorage.Core.Scripts.Client.TranslationTool)
local Shared = ReplicatedStorage.Scripts.Shared
local Config = require(Shared.GameConfig)
local GameTexts = require(Shared.GameTexts)
local NetMsg = require(Shared.NetMsg)
local ProfileRules = require(Shared.PlayerProfileRules)

local Client = script.Parent.Parent
local ClientGameInfo = require(Client.ClientGameInfo)
local ClientMsg = require(Client.ClientMsg)
local UIManagerDir = Client.UIManager
local UIManager = require(UIManagerDir)
local TextFitting = require(UIManagerDir.TextFitting)
local UIActions = require(UIManagerDir.UIActions)
local WindowBase = require(UIManagerDir.WindowBase)

type WindowBase = WindowBase.WindowBase
type UIActions = UIActions.UIActions

type UpgradeCardRefs = {
	key: Config.PermanentUpgradeKey,
	frame: Frame,
	titleLabel: TextLabel,
	effectLabel: TextLabel,
	dots: { Frame },
	actionButton: ImageButton,
	actionVisual: Frame?,
	diamondIcon: ImageLabel?,
	priceLabel: TextLabel,
}

export type PermanentUpgradeWindow = WindowBase & {
	panelFrame: Frame,
	titleLabel: TextLabel,
	balanceLabel: TextLabel,
	footerHintLabel: TextLabel,
	feedbackLabel: TextLabel,
	closeButton: ImageButton?,
	cards: { [string]: UpgradeCardRefs },
	pendingRequestId: string?,
	pendingKey: Config.PermanentUpgradeKey?,
	pendingStartedAt: number,
	feedbackToken: number,
	destroyed: boolean,
}

local PermanentUpgradeWindow = {}
setmetatable(PermanentUpgradeWindow, WindowBase)
PermanentUpgradeWindow.__index = PermanentUpgradeWindow

local COLOR_BTN_BUY_BG = Color3.fromRGB(46, 204, 113)
local COLOR_BTN_BUY_STROKE = Color3.fromRGB(20, 108, 56)
local COLOR_BTN_POOR_BG = Color3.fromRGB(110, 114, 134)
local COLOR_BTN_POOR_STROKE = Color3.fromRGB(58, 60, 76)
local COLOR_BTN_MAX_BG = Color3.fromRGB(245, 185, 42)
local COLOR_BTN_MAX_STROKE = Color3.fromRGB(120, 62, 8)
local COLOR_BTN_WAIT_BG = Color3.fromRGB(76, 142, 206)
local COLOR_BTN_WAIT_STROKE = Color3.fromRGB(34, 72, 118)

local COLOR_DOT_FILLED = Color3.fromRGB(255, 214, 66)
local COLOR_DOT_EMPTY = Color3.fromRGB(56, 46, 86)

local COLOR_FEEDBACK_OK = Color3.fromRGB(115, 255, 170)
local COLOR_FEEDBACK_WARN = Color3.fromRGB(255, 198, 92)
local COLOR_FEEDBACK_ERR = Color3.fromRGB(255, 118, 128)

local REQUEST_TIMEOUT_SEC = 8.0

local function FormatText(entry: GameTexts.Entry, args: { string }?): string
	if args and #args > 0 then
		return TranslationTool.FormatByKey(entry.source, entry.key, args)
	end
	if entry.key ~= "" then
		return TranslationTool.FormatByKey(entry.source, entry.key, {})
	end
	return entry.source
end

local function SetFittedText(label: TextLabel, entry: GameTexts.Entry, args: { string }?): ()
	label.Text = FormatText(entry, args)
	TextFitting.FitTextLabel(label)
end

local function FormatEffectPercent(effectValue: number): string
	return tostring(math.round(effectValue * 100))
end

local function FormatEffectCompare(cfg: Config.PermanentUpgradeConfig, currentLevel: number): string
	local currentVal = ProfileRules.GetPermanentUpgradeEffect(cfg.key, currentLevel)
	local nextLevel = math.min(cfg.maxLevel, currentLevel + 1)
	local nextVal = ProfileRules.GetPermanentUpgradeEffect(cfg.key, nextLevel)
	local isMax = currentLevel >= cfg.maxLevel

	if cfg.valueMode == "FlatCoins" then
		if isMax then
			return FormatText(GameTexts.DiamondUpgrade.PermUpgradeEffectCoinsMax, { tostring(math.round(currentVal)) })
		end
		return FormatText(GameTexts.DiamondUpgrade.PermUpgradeEffectCoinsCompare, {
			tostring(math.round(currentVal)),
			tostring(math.round(nextVal)),
		})
	end

	if isMax then
		return FormatText(GameTexts.DiamondUpgrade.PermUpgradeEffectPercentMax, { FormatEffectPercent(currentVal) })
	end
	return FormatText(GameTexts.DiamondUpgrade.PermUpgradeEffectPercentCompare, {
		FormatEffectPercent(currentVal),
		FormatEffectPercent(nextVal),
	})
end

local function GetUpgradeNameEntry(key: Config.PermanentUpgradeKey): GameTexts.Entry
	local entry = GameTexts.GetEntry(("PermUpgradeName_" .. key) :: GameTexts.TextId)
	return entry or GameTexts.DiamondUpgrade.PermUpgradeTitle
end

local function ShowFeedback(self: PermanentUpgradeWindow, entry: GameTexts.Entry, args: { string }?, color: Color3): ()
	self.feedbackToken += 1
	local token = self.feedbackToken
	self.feedbackLabel.TextColor3 = color
	self.feedbackLabel.Visible = true
	SetFittedText(self.feedbackLabel, entry, args)
	self.scope:Delay(2.6, function(): ()
		if not self.destroyed and self.feedbackToken == token then
			self.feedbackLabel.Visible = false
		end
	end)
end

local function ApplyButtonStyle(card: UpgradeCardRefs, bgColor: Color3, strokeColor: Color3, textColor: Color3, showIcon: boolean): ()
	if card.actionVisual then
		card.actionVisual.BackgroundColor3 = bgColor
		local stroke = card.actionVisual:FindFirstChildOfClass("UIStroke")
		if stroke then
			stroke.Color = strokeColor
		end
	end
	if card.diamondIcon then
		card.diamondIcon.Visible = showIcon
	end
	card.priceLabel.TextColor3 = textColor
	local textStroke = card.priceLabel:FindFirstChildOfClass("UIStroke")
	if textStroke then
		textStroke.Color = strokeColor
	end
end

local function RefreshAll(self: PermanentUpgradeWindow): ()
	local data = ClientGameInfo.GetDiamondData()
	local localPlayer = Players.LocalPlayer
	local attrDiamonds = if localPlayer then localPlayer:GetAttribute("Diamonds") else nil
	local balance = if type(attrDiamonds) == "number" then attrDiamonds else data.diamonds

	self.balanceLabel.Text = NumberExtension.FormatBigNumberAA(balance)
	TextFitting.FitTextLabel(self.balanceLabel)

	local isBusy = self.pendingRequestId ~= nil
	for _, key in Config.PermanentUpgradeOrder do
		local cfg = Config.PermanentUpgrades[key]
		local card = self.cards[key]
		if cfg and card then
			local level = ProfileRules.GetPermanentUpgradeLevel(data, key)
			for idx, dot in card.dots do
				local filled = idx <= level
				dot.BackgroundColor3 = if filled then COLOR_DOT_FILLED else COLOR_DOT_EMPTY
			end

			card.effectLabel.Text = FormatEffectCompare(cfg, level)
			TextFitting.FitTextLabel(card.effectLabel)

			local nextCost = ProfileRules.GetPermanentUpgradeNextCost(key, level)
			if isBusy then
				ApplyButtonStyle(card, COLOR_BTN_WAIT_BG, COLOR_BTN_WAIT_STROKE, Color3.new(1, 1, 1), false)
				SetFittedText(card.priceLabel, GameTexts.DiamondUpgrade.PermUpgradeSyncing)
				card.actionButton.Active = false
				card.actionButton.Interactable = false
			elseif nextCost == nil then
				ApplyButtonStyle(card, COLOR_BTN_MAX_BG, COLOR_BTN_MAX_STROKE, Color3.new(1, 1, 1), false)
				SetFittedText(card.priceLabel, GameTexts.DiamondUpgrade.PermUpgradeMaxed)
				card.actionButton.Active = false
				card.actionButton.Interactable = false
			elseif balance < nextCost then
				ApplyButtonStyle(card, COLOR_BTN_POOR_BG, COLOR_BTN_POOR_STROKE, Color3.fromRGB(220, 224, 238), true)
				card.priceLabel.Text = tostring(nextCost)
				TextFitting.FitTextLabel(card.priceLabel)
				card.actionButton.Active = true
				card.actionButton.Interactable = true
			else
				ApplyButtonStyle(card, COLOR_BTN_BUY_BG, COLOR_BTN_BUY_STROKE, Color3.new(1, 1, 1), true)
				card.priceLabel.Text = tostring(nextCost)
				TextFitting.FitTextLabel(card.priceLabel)
				card.actionButton.Active = true
				card.actionButton.Interactable = true
			end
		end
	end
end

local function OnCardClicked(self: PermanentUpgradeWindow, key: Config.PermanentUpgradeKey): ()
	if self.pendingRequestId ~= nil then
		return
	end
	local data = ClientGameInfo.GetDiamondData()
	local level = ProfileRules.GetPermanentUpgradeLevel(data, key)
	local canBuy, errCode, shortage = ProfileRules.CanPurchasePermanentUpgrade(data, key, level)
	if not canBuy then
		if errCode == "InsufficientDiamonds" and shortage and shortage > 0 then
			ShowFeedback(self, GameTexts.DiamondUpgrade.PermUpgradeNeedMore, { tostring(shortage) }, COLOR_FEEDBACK_WARN)
			local card = self.cards[key]
			if card then
				UIManager.PlayUpgradeFail({
					button = card.actionVisual or card.actionButton,
					scope = self.scope,
				})
			end
		elseif errCode == "MaxLevel" then
			RefreshAll(self)
		end
		return
	end

	local requestId = HttpService:GenerateGUID(false)
	self.pendingRequestId = requestId
	self.pendingKey = key
	self.pendingStartedAt = os.clock()
	RefreshAll(self)

	NetMsg.FireRequestPurchasePermanentUpgrade(key, level, requestId)

	self.scope:Delay(REQUEST_TIMEOUT_SEC, function(): ()
		if not self.destroyed and self.pendingRequestId == requestId then
			local targetKey = self.pendingKey
			self.pendingRequestId = nil
			self.pendingKey = nil
			RefreshAll(self)
			ShowFeedback(self, GameTexts.DiamondUpgrade.PermUpgradeErrorGeneric, nil, COLOR_FEEDBACK_ERR)
			local card = if targetKey then self.cards[targetKey] else nil
			UIManager.PlayUpgradeFail({
				button = if card then (card.actionVisual or card.actionButton) else nil,
				scope = self.scope,
			})
		end
	end)
end

function PermanentUpgradeWindow.new(frame: Frame, windowId: string, uiActions: UIActions): PermanentUpgradeWindow
	local base = WindowBase.new(frame, windowId, uiActions, WindowBase.OpenAnimation.Scale)
	local self = setmetatable(base :: PermanentUpgradeWindow, PermanentUpgradeWindow)
	local panel = (frame:FindFirstChild("PanelFrame") or frame) :: Frame
	self.panelFrame = panel
	self.titleLabel = panel:FindFirstChild("TitleText", true) :: TextLabel
	self.balanceLabel = panel:FindFirstChild("BalanceText", true) :: TextLabel
	self.footerHintLabel = panel:FindFirstChild("FooterHintText", true) :: TextLabel
	self.feedbackLabel = panel:FindFirstChild("FeedbackText", true) :: TextLabel
	local closeBtn = panel:FindFirstChild("CloseButton", true)
	self.closeButton = if closeBtn and closeBtn:IsA("ImageButton") then closeBtn else nil
	self.cards = {} :: { [string]: UpgradeCardRefs }
	self.pendingRequestId = nil
	self.pendingKey = nil
	self.pendingStartedAt = 0
	self.feedbackToken = 0
	self.destroyed = false

	for _, key in Config.PermanentUpgradeOrder do
		local cardFrame = panel:FindFirstChild("Card_" .. key, true)
		if cardFrame and cardFrame:IsA("Frame") then
			local dots: { Frame } = {}
			for i = 1, 5 do
				local dot = cardFrame:FindFirstChild("Dot" .. tostring(i), true)
				if dot and dot:IsA("Frame") then
					table.insert(dots, dot)
				end
			end
			local actionBtn = cardFrame:FindFirstChild("ActionButton", true) :: ImageButton
			local visual = actionBtn:FindFirstChild("VisualFrame")
			local diamondIcon = actionBtn:FindFirstChild("DiamondIcon", true)
			local entry: UpgradeCardRefs = {
				key = key,
				frame = cardFrame,
				titleLabel = cardFrame:FindFirstChild("CardTitleText", true) :: TextLabel,
				effectLabel = cardFrame:FindFirstChild("EffectText", true) :: TextLabel,
				dots = dots,
				actionButton = actionBtn,
				actionVisual = if visual and visual:IsA("Frame") then visual else nil,
				diamondIcon = if diamondIcon and diamondIcon:IsA("ImageLabel") then diamondIcon else nil,
				priceLabel = actionBtn:FindFirstChild("PriceText", true) :: TextLabel,
			}
			self.cards[key] = entry
		end
	end

	return self
end

function PermanentUpgradeWindow.OnInit(self: PermanentUpgradeWindow): ()
	WindowBase.OnInit(self)
	SetFittedText(self.titleLabel, GameTexts.DiamondUpgrade.PermUpgradeTitle)
	SetFittedText(self.footerHintLabel, GameTexts.DiamondUpgrade.PermUpgradeFooterHint)
	self.feedbackLabel.Visible = false

	for _, key in Config.PermanentUpgradeOrder do
		local card = self.cards[key]
		if card then
			SetFittedText(card.titleLabel, GetUpgradeNameEntry(key))
			self.scope:Connect(card.actionButton.Activated:Connect(function(): ()
				OnCardClicked(self, key)
			end))
		end
	end

	if self.closeButton then
		self.scope:Connect(self.closeButton.Activated:Connect(function(): ()
			self:Close()
		end))
	end

	self.scope:Connect(ClientMsg.ConnectLocalDiamondDataChanged(function(): ()
		local res = ClientGameInfo.GetLastUpgradeResult()
		local targetKey: Config.PermanentUpgradeKey? = nil
		local matchedOk: boolean? = nil
		if res and self.pendingRequestId and res.requestId == self.pendingRequestId then
			targetKey = self.pendingKey
			self.pendingRequestId = nil
			self.pendingKey = nil
			matchedOk = res.ok
			if res.ok then
				ShowFeedback(self, GameTexts.DiamondUpgrade.PermUpgradeSuccess, nil, COLOR_FEEDBACK_OK)
			elseif res.errorCode == "InsufficientDiamonds" and res.shortage and res.shortage > 0 then
				ShowFeedback(self, GameTexts.DiamondUpgrade.PermUpgradeNeedMore, { tostring(res.shortage) }, COLOR_FEEDBACK_WARN)
			else
				ShowFeedback(self, GameTexts.DiamondUpgrade.PermUpgradeErrorGeneric, nil, COLOR_FEEDBACK_ERR)
			end
		end
		RefreshAll(self)
		if matchedOk == true and targetKey then
			local card = self.cards[targetKey]
			local cfg = Config.PermanentUpgrades[targetKey]
			local newLevel = ProfileRules.GetPermanentUpgradeLevel(ClientGameInfo.GetDiamondData(), targetKey)
			local maxLevel = if cfg then cfg.maxLevel else 5
			local isMax = newLevel >= maxLevel
			local focusDot = if card then card.dots[newLevel] else nil
			UIManager.PlayUpgradeSuccess({
				tier = if isMax then "Max" else "Normal",
				theme = "Diamond",
				level = newLevel,
				maxLevel = maxLevel,
				button = if card then card.actionButton else nil,
				focus = focusDot or (if card then card.frame else nil),
				card = if card then card.frame else nil,
				scope = self.scope,
			})
		elseif matchedOk == false then
			local card = if targetKey then self.cards[targetKey] else nil
			UIManager.PlayUpgradeFail({
				button = if card then (card.actionVisual or card.actionButton) else nil,
				scope = self.scope,
			})
		end
	end))

	local localPlayer = Players.LocalPlayer
	if localPlayer then
		self.scope:Connect(localPlayer:GetAttributeChangedSignal("Diamonds"):Connect(function(): ()
			RefreshAll(self)
		end))
	end

	RefreshAll(self)
	NetMsg.FireReportStoreUI(Config.StorePageId.PermanentUpgrade)
end

function PermanentUpgradeWindow.OnClose(self: PermanentUpgradeWindow): ()
	self.destroyed = true
	self.pendingRequestId = nil
	self.pendingKey = nil
	UIManager.ClearUpgradeFeedback()
	WindowBase.OnClose(self)
end

return PermanentUpgradeWindow
