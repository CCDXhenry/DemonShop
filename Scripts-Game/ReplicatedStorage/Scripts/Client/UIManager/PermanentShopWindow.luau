-- 跨场景永久道具商城与装备库弹窗控制器：卡通卡片网格、2D 概念图展示、单卡直购、同服赠礼弹窗及外观/刷子皮肤切换
--!strict
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local TranslationTool = require(ReplicatedStorage.Core.Scripts.Client.TranslationTool)
local Shared = ReplicatedStorage.Scripts.Shared
local Config = require(Shared.GameConfig)
local GameTexts = require(Shared.GameTexts)
local NetMsg = require(Shared.NetMsg)

local Client = script.Parent.Parent
local ClientGameInfo = require(Client.ClientGameInfo)
local ClientMsg = require(Client.ClientMsg)
local TextFitting = require(script.Parent.TextFitting)
local UIActions = require(script.Parent.UIActions)
local WindowBase = require(script.Parent.WindowBase)

type WindowBase = WindowBase.WindowBase
type UIActions = UIActions.UIActions

local PermanentShopWindow = {}
setmetatable(PermanentShopWindow, WindowBase)
PermanentShopWindow.__index = PermanentShopWindow

type CardEntry = {
	itemId: number,
	frame: Frame,
	cardBody: Frame,
	focusStroke: UIStroke?,
	origPriceBadge: Frame,
	origPriceLabel: TextLabel,
	ownedRibbon: Frame,
	ownedLabel: TextLabel,
	itemIcon: ImageLabel,
	nameLabel: TextLabel,
	slotLabel: TextLabel,
	descLabel: TextLabel,
	buyButton: ImageButton,
	buyVisual: Frame?,
	buyLabel: TextLabel,
	giftButton: ImageButton,
}

type ToggleRow = {
	itemId: number,
	settingKey: string,
	frame: Frame,
	labelText: TextLabel,
	stateLabel: TextLabel,
	button: ImageButton,
	buttonVisual: Frame?,
	buttonLabel: TextLabel,
}

type SkinCard = {
	skinId: string,
	statusLabel: TextLabel,
	button: ImageButton,
	buttonVisual: Frame?,
	buttonLabel: TextLabel,
}

export type PermanentShopWindow = WindowBase & {
	activeTab: "Shop" | "Loadout",
	focusedItemId: number?,
	giftItemId: number?,
	cards: { [number]: CardEntry },
	toggleRows: { ToggleRow },
	skinCards: { SkinCard },
	giftRowConnections: { RBXScriptConnection },
	giftDynamicRows: { Frame },
	shopTabButton: ImageButton,
	shopTabVisual: Frame?,
	loadoutTabButton: ImageButton,
	loadoutTabVisual: Frame?,
	closeButton: ImageButton,
	shopPage: Frame,
	loadoutPage: Frame,
	itemGridFrame: ScrollingFrame,
	cardTemplate: Frame,
	talismanStockLabel: TextLabel,
	giftOverlay: Frame,
	giftItemIcon: ImageLabel,
	giftItemNameLabel: TextLabel,
	giftItemPriceLabel: TextLabel,
	targetListFrame: ScrollingFrame,
	targetRowTemplate: Frame,
	emptyTargetLabel: TextLabel,
	cancelGiftButton: ImageButton,
}

local ITEM_ICON_MAP: { [number]: string } = {
	[1] = "rbxassetid://88813927619308",
	[2] = "rbxassetid://138072742205915",
	[3] = "rbxassetid://123970560332014",
	[4] = "rbxassetid://84143860639238",
	[5] = "rbxassetid://114993430318504",
}

local ITEM_THEME_COLORS: { [number]: Color3 } = {
	[1] = Color3.fromRGB(255, 140, 36), -- 橙色棋盘格
	[2] = Color3.fromRGB(246, 198, 38), -- 金黄棋盘格
	[3] = Color3.fromRGB(140, 82, 255), -- 紫色棋盘格
	[4] = Color3.fromRGB(46, 168, 255), -- 蓝色棋盘格
	[5] = Color3.fromRGB(255, 71, 87), -- 红色棋盘格
}

local SKIN_TEXT_KEYS: { [string]: GameTexts.Entry } = {
	Default = GameTexts.PermanentShop.PermBrushName_Default,
	BloodMoon = GameTexts.PermanentShop.PermBrushName_BloodMoon,
	MasterAbyss = GameTexts.PermanentShop.PermBrushName_MasterAbyss,
}

local TOGGLE_SPEC_LIST: { { rowName: string, itemId: number, settingKey: string } } = {
	{ rowName = "ToggleRow_StarterWallet", itemId = Config.PermanentItemId.StarterGearBox, settingKey = "showStarterWalletModel" },
	{ rowName = "ToggleRow_GoldPouch", itemId = Config.PermanentItemId.GoldenGreedPouch, settingKey = "showGoldPouchModel" },
	{ rowName = "ToggleRow_MagnetBelt", itemId = Config.PermanentItemId.HyperMagnetBelt, settingKey = "showMagnetBeltModel" },
	{ rowName = "ToggleRow_NightGoggles", itemId = Config.PermanentItemId.DemonNightGoggles, settingKey = "showNightGogglesModel" },
}

local SKIN_SPEC_LIST: { { cardName: string, skinId: string } } = {
	{ cardName = "BrushCard_Default", skinId = "Default" },
	{ cardName = "BrushCard_BloodMoon", skinId = "BloodMoon" },
	{ cardName = "BrushCard_MasterAbyss", skinId = "MasterAbyss" },
}

local function SetSourceText(label: TextLabel, sourceText: string): ()
	TranslationTool.CustomAutoLocalizeTextLabel(label, sourceText)
	if label:GetAttribute("FitText") == true then
		TextFitting.FitTextLabel(label)
	end
end

local function SetEntryText(label: TextLabel, entry: GameTexts.Entry, args: { string }?): ()
	if args then
		TranslationTool.CustomAutoLocalizeTextLabel(label, entry.source, entry.key, args)
	else
		TranslationTool.CustomAutoLocalizeTextLabel(label, entry.source)
	end
	if label:GetAttribute("FitText") == true then
		TextFitting.FitTextLabel(label)
	end
end

local function ClearGiftRows(self: PermanentShopWindow): ()
	for _, conn in self.giftRowConnections do
		conn:Disconnect()
	end
	table.clear(self.giftRowConnections)
	for _, row in self.giftDynamicRows do
		row:Destroy()
	end
	table.clear(self.giftDynamicRows)
end

local function RefreshGiftModal(self: PermanentShopWindow): ()
	ClearGiftRows(self)
	local itemId = self.giftItemId
	if not itemId then
		self.giftOverlay.Visible = false
		return
	end
	local cfg = Config.PermanentItems[itemId]
	if not cfg then
		self.giftOverlay.Visible = false
		return
	end

	self.giftItemIcon.Image = ITEM_ICON_MAP[itemId] or ""
	SetSourceText(self.giftItemNameLabel, cfg.name_t)
	SetEntryText(self.giftItemPriceLabel, GameTexts.PermanentShop.PermShopPriceTag, { tostring(cfg.priceRobux) })

	local localPlayer = Players.LocalPlayer
	local others: { Player } = {}
	for _, other in Players:GetPlayers() do
		if other ~= localPlayer then
			table.insert(others, other)
		end
	end
	table.sort(others, function(a: Player, b: Player): boolean
		return a.DisplayName < b.DisplayName
	end)

	if #others == 0 then
		self.emptyTargetLabel.Visible = true
		SetEntryText(self.emptyTargetLabel, GameTexts.PermanentShop.PermShopNoOtherPlayers)
		return
	end

	self.emptyTargetLabel.Visible = false
	for index, other in others do
		local row = self.targetRowTemplate:Clone()
		row.Name = "GiftTarget_" .. tostring(other.UserId)
		row.LayoutOrder = index
		row.Visible = true
		row.Parent = self.targetListFrame
		table.insert(self.giftDynamicRows, row)

		local nameLbl = row:WaitForChild("PlayerNameText") :: TextLabel
		nameLbl.Text = other.DisplayName
		TextFitting.FitTextLabel(nameLbl)

		local sendBtn = row:WaitForChild("SendGiftButton") :: ImageButton
		local sendVisual = sendBtn:FindFirstChild("VisualFrame") :: Frame?
		local sendLabel = sendBtn:FindFirstChild("ButtonText", true) :: TextLabel
		local targetOwned = other:GetAttribute(cfg.attributeName) == true

		if targetOwned then
			sendBtn.Interactable = false
			SetEntryText(sendLabel, GameTexts.PermanentShop.PermShopOwnedTag)
			if sendVisual then
				sendVisual.BackgroundColor3 = Color3.fromRGB(242, 186, 36)
			end
		else
			sendBtn.Interactable = true
			SetEntryText(sendLabel, GameTexts.PermanentShop.PermShopGiftAction, { tostring(cfg.priceRobux) })
			if sendVisual then
				sendVisual.BackgroundColor3 = Color3.fromRGB(240, 92, 164)
			end
			local conn = sendBtn.Activated:Connect(function(): ()
				if cfg.productId > 0 then
					NetMsg.FireRequestPrepareGiftPurchase(other.UserId, cfg.id)
					self.giftItemId = nil
					self.giftOverlay.Visible = false
				else
					warn("[PermanentShopWindow] ProductId not configured yet for gift item", cfg.id)
				end
			end)
			table.insert(self.giftRowConnections, conn)
		end
	end
end

local function OpenGiftModalForItem(self: PermanentShopWindow, itemId: number): ()
	self.giftItemId = itemId
	self.giftOverlay.Visible = true
	RefreshGiftModal(self)
end

local function RefreshAll(self: PermanentShopWindow): ()
	local perm = ClientGameInfo.GetPermanentData()
	local isShop = self.activeTab == "Shop"
	self.shopPage.Visible = isShop
	self.loadoutPage.Visible = not isShop

	if self.shopTabVisual then
		self.shopTabVisual.BackgroundColor3 = if isShop then Color3.fromRGB(140, 82, 255) else Color3.fromRGB(82, 62, 128)
	end
	if self.loadoutTabVisual then
		self.loadoutTabVisual.BackgroundColor3 = if not isShop then Color3.fromRGB(44, 212, 182) else Color3.fromRGB(48, 118, 108)
	end

	for _, itemId in Config.PermanentItemOrder do
		local card = self.cards[itemId]
		local cfg = Config.PermanentItems[itemId]
		if card and cfg then
			local owned = ClientGameInfo.HasPermanentItem(itemId)
			card.ownedRibbon.Visible = owned
			if card.focusStroke then
				card.focusStroke.Enabled = (self.focusedItemId == itemId)
			end

			if cfg.originalPriceRobux and cfg.originalPriceRobux > 0 and not owned then
				card.origPriceBadge.Visible = true
				SetEntryText(card.origPriceLabel, GameTexts.PermanentShop.PermShopOrigPriceTag, { tostring(cfg.originalPriceRobux) })
			else
				card.origPriceBadge.Visible = false
			end

			if owned then
				SetEntryText(card.buyLabel, GameTexts.PermanentShop.PermShopOwnedTag)
				card.buyButton.Interactable = false
				if card.buyVisual then
					card.buyVisual.BackgroundColor3 = Color3.fromRGB(242, 186, 36)
				end
			else
				SetEntryText(card.buyLabel, GameTexts.PermanentShop.PermShopBuyAction, { tostring(cfg.priceRobux) })
				card.buyButton.Interactable = true
				if card.buyVisual then
					card.buyVisual.BackgroundColor3 = Color3.fromRGB(54, 214, 92)
				end
			end
		end
	end

	local loadoutMap = (perm.loadoutSettings :: unknown) :: { [string]: unknown }
	for _, row in self.toggleRows do
		local cfg = Config.PermanentItems[row.itemId]
		local owned = ClientGameInfo.HasPermanentItem(row.itemId)
		row.frame.Visible = (cfg ~= nil and cfg.showInShop) or owned
		local isShown = loadoutMap[row.settingKey] ~= false
		row.button.Interactable = owned
		if not owned then
			SetEntryText(row.stateLabel, GameTexts.PermanentShop.PermShopLockedState)
			SetEntryText(row.buttonLabel, GameTexts.PermanentShop.PermShopLockedState)
			if row.buttonVisual then
				row.buttonVisual.BackgroundColor3 = Color3.fromRGB(74, 66, 94)
			end
		elseif isShown then
			SetEntryText(row.stateLabel, GameTexts.PermanentShop.PermShopVisibleState)
			SetEntryText(row.buttonLabel, GameTexts.PermanentShop.PermShopHideAction)
			if row.buttonVisual then
				row.buttonVisual.BackgroundColor3 = Color3.fromRGB(72, 148, 98)
			end
		else
			SetEntryText(row.stateLabel, GameTexts.PermanentShop.PermShopHiddenState)
			SetEntryText(row.buttonLabel, GameTexts.PermanentShop.PermShopShowAction)
			if row.buttonVisual then
				row.buttonVisual.BackgroundColor3 = Color3.fromRGB(108, 76, 155)
			end
		end
	end

	for _, skinCard in self.skinCards do
		local unlocked = table.find(perm.unlockedBrushSkins, skinCard.skinId) ~= nil
		local equipped = perm.loadoutSettings.equippedBrushSkin == skinCard.skinId
		skinCard.button.Interactable = unlocked and not equipped
		if not unlocked then
			SetEntryText(skinCard.statusLabel, GameTexts.PermanentShop.PermShopLockedState)
			SetEntryText(skinCard.buttonLabel, GameTexts.PermanentShop.PermShopLockedState)
			if skinCard.buttonVisual then
				skinCard.buttonVisual.BackgroundColor3 = Color3.fromRGB(74, 66, 94)
			end
		elseif equipped then
			SetEntryText(skinCard.statusLabel, GameTexts.PermanentShop.PermShopEquippedState)
			SetEntryText(skinCard.buttonLabel, GameTexts.PermanentShop.PermShopEquippedState)
			if skinCard.buttonVisual then
				skinCard.buttonVisual.BackgroundColor3 = Color3.fromRGB(68, 142, 95)
			end
		else
			SetEntryText(skinCard.statusLabel, GameTexts.PermanentShop.PermShopOwnedTag)
			SetEntryText(skinCard.buttonLabel, GameTexts.PermanentShop.PermShopEquipAction)
			if skinCard.buttonVisual then
				skinCard.buttonVisual.BackgroundColor3 = Color3.fromRGB(95, 62, 155)
			end
		end
	end

	SetEntryText(self.talismanStockLabel, GameTexts.PermanentShop.PermShopTalismanStock, { tostring(perm.reviveTalismanStock) })
	if self.giftOverlay.Visible then
		RefreshGiftModal(self)
	end
end

function PermanentShopWindow.new(frame: Frame, windowId: string, uiActions: UIActions, launchParams: { focusItemId: number?, initialTab: ("Shop" | "Loadout")? }?): PermanentShopWindow
	local base = WindowBase.new(frame, windowId, uiActions, WindowBase.OpenAnimation.Scale)
	local self = setmetatable(base :: PermanentShopWindow, PermanentShopWindow)
	local focusId = if launchParams
		and launchParams.focusItemId
		and Config.PermanentItems[launchParams.focusItemId]
		and Config.PermanentItems[launchParams.focusItemId].showInShop
		then launchParams.focusItemId
		else nil
	self.activeTab = if launchParams and launchParams.initialTab == "Loadout" then "Loadout" else "Shop"
	self.focusedItemId = focusId
	self.giftItemId = nil
	self.cards = {}
	self.toggleRows = {}
	self.skinCards = {}
	self.giftRowConnections = {}
	self.giftDynamicRows = {}

	local panel = frame:FindFirstChild("PanelFrame") or frame
	local header = panel:WaitForChild("HeaderFrame") :: Frame
	self.shopTabButton = header:WaitForChild("ShopTabButton") :: ImageButton
	self.shopTabVisual = self.shopTabButton:FindFirstChild("VisualFrame") :: Frame?
	self.loadoutTabButton = header:WaitForChild("LoadoutTabButton") :: ImageButton
	self.loadoutTabVisual = self.loadoutTabButton:FindFirstChild("VisualFrame") :: Frame?
	self.closeButton = panel:WaitForChild("CloseButton") :: ImageButton

	self.shopPage = panel:WaitForChild("ShopPage") :: Frame
	self.loadoutPage = panel:WaitForChild("LoadoutPage") :: Frame
	self.itemGridFrame = self.shopPage:WaitForChild("ItemGridFrame") :: ScrollingFrame
	self.cardTemplate = self.shopPage:WaitForChild("ItemCardTemplate") :: Frame

	local toggleSection = self.loadoutPage:WaitForChild("CosmeticToggleSection") :: Frame
	local toggleScroll = toggleSection:WaitForChild("ToggleListScroll") :: ScrollingFrame
	local talismanCard = toggleScroll:WaitForChild("TalismanCard") :: Frame
	self.talismanStockLabel = talismanCard:WaitForChild("TalismanStockText") :: TextLabel

	self.giftOverlay = panel:WaitForChild("GiftModalOverlay") :: Frame
	local giftDialog = self.giftOverlay:WaitForChild("GiftDialog") :: Frame
	local giftSummary = giftDialog:WaitForChild("GiftItemSummary") :: Frame
	self.giftItemIcon = giftSummary:WaitForChild("GiftItemIcon") :: ImageLabel
	self.giftItemNameLabel = giftSummary:WaitForChild("GiftItemNameText") :: TextLabel
	self.giftItemPriceLabel = giftSummary:WaitForChild("GiftItemPriceText") :: TextLabel
	self.targetListFrame = giftDialog:WaitForChild("TargetListFrame") :: ScrollingFrame
	self.targetRowTemplate = self.targetListFrame:WaitForChild("TargetRowTemplate") :: Frame
	self.emptyTargetLabel = giftDialog:WaitForChild("EmptyTargetText") :: TextLabel
	self.cancelGiftButton = giftDialog:WaitForChild("CancelGiftButton") :: ImageButton

	return self
end

function PermanentShopWindow.OnInit(self: PermanentShopWindow): ()
	WindowBase.OnInit(self)
	self.cardTemplate.Visible = false
	self.targetRowTemplate.Visible = false
	self.giftOverlay.Visible = false

	for _, itemId in Config.PermanentItemOrder do
		local cfg = Config.PermanentItems[itemId]
		if cfg and cfg.showInShop then
			local cardFrame = self.cardTemplate:Clone()
			cardFrame.Name = "Card_" .. tostring(itemId)
			cardFrame.LayoutOrder = cfg.sortOrder
			cardFrame.Visible = true
			cardFrame.Parent = self.itemGridFrame

			local cardBody = cardFrame:WaitForChild("CardBody") :: Frame
			cardBody.BackgroundColor3 = ITEM_THEME_COLORS[itemId] or cfg.accentColor
			local focusStrokeNode = cardBody:FindFirstChild("FocusStroke")
			local focusStroke = if focusStrokeNode and focusStrokeNode:IsA("UIStroke") then focusStrokeNode else nil

			local origBadge = cardBody:WaitForChild("OrigPriceBadge") :: Frame
			local origLabel = origBadge:WaitForChild("OrigPriceText") :: TextLabel
			local ownedRibbon = cardBody:WaitForChild("OwnedRibbon") :: Frame
			local ownedLabel = ownedRibbon:WaitForChild("OwnedText") :: TextLabel
			local visualBox = cardBody:WaitForChild("VisualBox") :: Frame
			local itemIcon = visualBox:WaitForChild("ItemIcon") :: ImageLabel
			local nameLabel = cardBody:WaitForChild("NameText") :: TextLabel
			local slotPill = cardBody:WaitForChild("SlotPill") :: Frame
			local slotLabel = slotPill:WaitForChild("SlotText") :: TextLabel
			local descBox = cardBody:WaitForChild("DescBox") :: Frame
			local descLabel = descBox:WaitForChild("DescText") :: TextLabel
			local actionRow = cardBody:WaitForChild("ActionRow") :: Frame
			local buyButton = actionRow:WaitForChild("BuyButton") :: ImageButton
			local buyVisual = buyButton:FindFirstChild("VisualFrame") :: Frame?
			local buyLabel = buyButton:FindFirstChild("ButtonText", true) :: TextLabel
			local giftButton = actionRow:WaitForChild("GiftButton") :: ImageButton

			itemIcon.Image = ITEM_ICON_MAP[itemId] or ""
			SetSourceText(nameLabel, cfg.name_t)
			SetSourceText(slotLabel, cfg.slot_t)
			TranslationTool.CustomAutoLocalizeTextLabel(descLabel, cfg.desc_t)
			SetEntryText(ownedLabel, GameTexts.PermanentShop.PermShopOwnedTag)

			self.cards[itemId] = {
				itemId = itemId,
				frame = cardFrame,
				cardBody = cardBody,
				focusStroke = focusStroke,
				origPriceBadge = origBadge,
				origPriceLabel = origLabel,
				ownedRibbon = ownedRibbon,
				ownedLabel = ownedLabel,
				itemIcon = itemIcon,
				nameLabel = nameLabel,
				slotLabel = slotLabel,
				descLabel = descLabel,
				buyButton = buyButton,
				buyVisual = buyVisual,
				buyLabel = buyLabel,
				giftButton = giftButton,
			}

			self.scope:Connect(buyButton.Activated:Connect(function(): ()
				if ClientGameInfo.HasPermanentItem(cfg.id) then
					return
				end
				self.focusedItemId = nil
				local localPlayer = Players.LocalPlayer
				if cfg.productId > 0 and localPlayer then
					NetMsg.FireRequestPrepareGiftPurchase(localPlayer.UserId, cfg.id)
				else
					warn("[PermanentShopWindow] ProductId not configured yet for item", cfg.id)
				end
			end))

			self.scope:Connect(giftButton.Activated:Connect(function(): ()
				self.focusedItemId = nil
				OpenGiftModalForItem(self, cfg.id)
			end))
		end
	end

	local toggleSection = self.loadoutPage:WaitForChild("CosmeticToggleSection") :: Frame
	local toggleScroll = toggleSection:WaitForChild("ToggleListScroll") :: ScrollingFrame
	for _, spec in TOGGLE_SPEC_LIST do
		local row = toggleScroll:WaitForChild(spec.rowName) :: Frame
		local labelText = row:WaitForChild("LabelText") :: TextLabel
		local stateLabel = row:WaitForChild("StateText") :: TextLabel
		local btn = row:WaitForChild("ToggleButton") :: ImageButton
		local cfg = Config.PermanentItems[spec.itemId]
		if cfg then
			SetSourceText(labelText, cfg.name_t)
		end
		local entry: ToggleRow = {
			itemId = spec.itemId,
			settingKey = spec.settingKey,
			frame = row,
			labelText = labelText,
			stateLabel = stateLabel,
			button = btn,
			buttonVisual = btn:FindFirstChild("VisualFrame") :: Frame?,
			buttonLabel = btn:FindFirstChild("ButtonText", true) :: TextLabel,
		}
		table.insert(self.toggleRows, entry)
		self.scope:Connect(btn.Activated:Connect(function(): ()
			if not ClientGameInfo.HasPermanentItem(spec.itemId) then
				return
			end
			local perm = ClientGameInfo.GetPermanentData()
			local current = ((perm.loadoutSettings :: unknown) :: { [string]: unknown })[spec.settingKey] ~= false
			NetMsg.FireRequestUpdatePermanentLoadout(spec.settingKey, not current)
		end))
	end

	local skinSection = self.loadoutPage:WaitForChild("BrushSkinSection") :: Frame
	local skinHolder = skinSection:WaitForChild("BrushGridHolder") :: ScrollingFrame
	for _, spec in SKIN_SPEC_LIST do
		local card = skinHolder:WaitForChild(spec.cardName) :: Frame
		local nameLabel = card:WaitForChild("SkinNameText") :: TextLabel
		SetEntryText(nameLabel, SKIN_TEXT_KEYS[spec.skinId])
		local statusLabel = card:WaitForChild("SkinStatusText") :: TextLabel
		local btn = card:WaitForChild("SelectButton") :: ImageButton
		local entry: SkinCard = {
			skinId = spec.skinId,
			statusLabel = statusLabel,
			button = btn,
			buttonVisual = btn:FindFirstChild("VisualFrame") :: Frame?,
			buttonLabel = btn:FindFirstChild("ButtonText", true) :: TextLabel,
		}
		table.insert(self.skinCards, entry)
		self.scope:Connect(btn.Activated:Connect(function(): ()
			NetMsg.FireRequestUpdatePermanentLoadout("equippedBrushSkin", spec.skinId)
		end))
	end

	self.scope:Connect(self.closeButton.Activated:Connect(function(): ()
		self:Close()
	end))
	self.scope:Connect(self.shopTabButton.Activated:Connect(function(): ()
		self.activeTab = "Shop"
		RefreshAll(self)
	end))
	self.scope:Connect(self.loadoutTabButton.Activated:Connect(function(): ()
		self.activeTab = "Loadout"
		RefreshAll(self)
	end))
	self.scope:Connect(self.cancelGiftButton.Activated:Connect(function(): ()
		self.giftItemId = nil
		self.giftOverlay.Visible = false
		ClearGiftRows(self)
	end))

	self.scope:Connect(ClientMsg.ConnectLocalPermanentDataChanged(function(): ()
		RefreshAll(self)
	end))
	self.scope:Connect(Players.PlayerAdded:Connect(function(): ()
		if self.giftOverlay.Visible then
			RefreshGiftModal(self)
		end
	end))
	self.scope:Connect(Players.PlayerRemoving:Connect(function(): ()
		if self.giftOverlay.Visible then
			RefreshGiftModal(self)
		end
	end))

	TextFitting.FitMarkedRoot(self.frame)
	RefreshAll(self)
	NetMsg.FireReportStoreUI(Config.StorePageId.PermanentShop)
end

function PermanentShopWindow.OnClose(self: PermanentShopWindow): ()
	ClearGiftRows(self)
	WindowBase.OnClose(self)
end

return PermanentShopWindow
