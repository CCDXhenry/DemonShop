-- 随身商店窗口、个人升级状态与跨页可购提示
--!strict
local Players = game:GetService("Players")
local GuiService = game:GetService("GuiService")
local ProximityPromptService = game:GetService("ProximityPromptService")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local NumberExtension = require(ReplicatedStorage.Core.Scripts.Shared.NumberExtension)
local TranslationTool = require(ReplicatedStorage.Core.Scripts.Client.TranslationTool)
local Shared = ReplicatedStorage.Scripts.Shared
local Config = require(Shared.GameConfig)
local GameData = require(Shared.GameData)
local GameTexts = require(Shared.GameTexts)
local Types = require(Shared.GameTypes)
local Net = require(Shared.ProcessingNet)
local NetMsg = require(Shared.NetMsg)
local Lifecycle = require(Shared.LifecycleTool)
local Rules = require(Shared.PersonalUpgradeRules)
local ClientGameInfo = require(script.Parent.Parent.ClientGameInfo)
local ClientMsg = require(script.Parent.Parent.ClientMsg)
local UIManager = require(script.Parent.Parent.UIManager)
local ModalImageHitTest = require(script.Parent.Parent.UIManager.ModalImageHitTest)
local WindowBase = require(script.Parent.Parent.UIManager.WindowBase)
local UIActions = require(script.Parent.Parent.UIManager.UIActions)
local Text = require(script.Parent.Parent.ProcessingTextTool)
local Sprint = require(script.Parent.SprintController)
local ClientPreloadManager = require(script.Parent.Parent.ClientPreloadManager)

local Shop = {}
local player = Players.LocalPlayer
local WindowId = "PersonalShop"
local BILLBOARD_ACCENT = Color3.fromRGB(255, 206, 86)
local BILLBOARD_TITLE_GRADIENT = ColorSequence.new(Color3.new(1, 1, 1), Color3.fromRGB(255, 224, 128))
local BILLBOARD_TOP_MARGIN = 1.2
local AbilityCategories: {GameData.UpgradeCategory} = {"moveSpeed", "runeBatch", "sellBonus"}
local ToolCategories: {GameData.UpgradeCategory} = {"weapon", "carryTool"}
type BrushSpec = {
	skinId: string,
	itemId: number?,
	titleId: GameTexts.TextId,
	primaryDescId: GameTexts.TextId,
	secondaryDescId: GameTexts.TextId,
	icon: string,
}
local BrushSpecs: {BrushSpec} = {
	{
		skinId = "Default",
		itemId = nil,
		titleId = "PermBrushName_Default",
		primaryDescId = "ShopBrushDescDefault1",
		secondaryDescId = "ShopBrushDescDefault2",
		icon = "rbxassetid://130230249760145",
	},
	{
		skinId = "BloodMoon",
		itemId = Config.PermanentItemId.StarterGearBox,
		titleId = "PermBrushName_BloodMoon",
		primaryDescId = "ShopBrushDescBloodMoon1",
		secondaryDescId = "ShopBrushDescBloodMoon2",
		icon = "rbxassetid://88813927619308",
	},
	{
		skinId = "MasterAbyss",
		itemId = Config.PermanentItemId.MasterRuneBrush,
		titleId = "PermBrushName_MasterAbyss",
		primaryDescId = "ShopBrushDescMasterAbyss1",
		secondaryDescId = "ShopBrushDescMasterAbyss2",
		icon = "rbxassetid://123970560332014",
	},
}
local function ResolveBrushState(spec: BrushSpec): (boolean, boolean)
	local perm = ClientGameInfo.GetPermanentData()
	local unlocked = spec.skinId == "Default"
		or table.find(perm.unlockedBrushSkins, spec.skinId) ~= nil
		or (spec.itemId ~= nil and ClientGameInfo.HasPermanentItem(spec.itemId))
	local equipped = perm.loadoutSettings.equippedBrushSkin == spec.skinId
	return unlocked, equipped
end
local Titles: {[string]: GameTexts.TextId} = {
	moveSpeed = "ShopMove", runeBatch = "ShopRunes", sellBonus = "ShopSales",
}
local WeaponTypeTexts: {[string]: GameTexts.TextId} = {
	Melee = "ShopWeaponMelee",
	Pistol = "ShopWeaponPistol",
	Shotgun = "ShopWeaponShotgun",
	Rifle = "ShopWeaponRifle",
	MachineGun = "ShopWeaponMachineGun",
	GrenadeLauncher = "ShopWeaponGrenadeLauncher",
	Gatling = "ShopWeaponGatling",
}
local function FormatFireRate(fireInterval: number): string
	local rate = if fireInterval > 0 then 1 / fireInterval else 0
	if rate >= 10 then
		return tostring(math.round(rate))
	end
	return string.format("%.1f", rate)
end
local function Bind(text: Text.Controller, parent: Instance, name: string, id: GameTexts.TextId, ...: number): ()
	local label = parent:FindFirstChild(name) :: TextLabel
	local args: {string} = {}
	for i, value in {...} do args[i] = NumberExtension.FormatBigNumberAA(value) end
	text:Bind(label, {textId = id, args = args})
end

local function RefreshComparison(text: Text.Controller, card: ImageLabel, category: string, current: number, nextLevel: number?): ()
	local compare = card:FindFirstChild("CompareFrame") :: ImageLabel
	if category == "moveSpeed" then
		local now = Rules.GetMoveTier(current)
		if nextLevel then
			local next = Rules.GetMoveTier(nextLevel)
			Bind(text, compare, "PrimaryText", if next.unlimited then "ShopMoveUnlimitedCompare" else "ShopMoveCompare", now.walk, next.walk)
		else
			Bind(text, compare, "PrimaryText", "ShopMoveUnlimitedValue", now.walk)
		end
	elseif category == "runeBatch" then
		local now = Rules.GetRuneBatch(current)
		if nextLevel then
			Bind(text, compare, "PrimaryText", "ShopRuneCompare", now, Rules.GetRuneBatch(nextLevel))
		else
			Bind(text, compare, "PrimaryText", "ShopRuneValue", now)
		end
	elseif category == "sellBonus" then
		local now = math.round(Rules.GetSellBonus(current) * 100)
		if nextLevel then
			Bind(text, compare, "PrimaryText", "ShopSellCompare", now, math.round(Rules.GetSellBonus(nextLevel) * 100))
		else
			Bind(text, compare, "PrimaryText", "ShopSellValue", now)
		end
	else
		local icon = card:FindFirstChild("IconImage") :: ImageLabel
		local title = card:FindFirstChild("TitleText") :: TextLabel
		local primary = compare:FindFirstChild("PrimaryText") :: TextLabel
		local secondary = compare:FindFirstChild("SecondaryText") :: TextLabel
		secondary.Visible = nextLevel ~= nil
		primary.Position = UDim2.new(0, 8, if nextLevel then 0 else 0.25, 0)
		if category == "weapon" then
			local now = Rules.GetWeaponTier(current)
			icon.Image = now.icon
			text:BindSource(title, now.name_t)
			local nowTypeId: GameTexts.TextId = WeaponTypeTexts[now.weaponType] or ("ShopWeaponPistol" :: GameTexts.TextId)
			text:Bind(primary, {
				textId = "ShopCurrentWeapon",
				args = { "", NumberExtension.FormatBigNumberAA(now.damage), FormatFireRate(now.fireInterval) },
				argTextIds = { nowTypeId },
			})
			if nextLevel then
				local next = Rules.GetWeaponTier(nextLevel)
				local nextTypeId: GameTexts.TextId = WeaponTypeTexts[next.weaponType] or ("ShopWeaponPistol" :: GameTexts.TextId)
				text:Bind(secondary, {
					textId = "ShopNextWeapon",
					args = { next.name_t, "", NumberExtension.FormatBigNumberAA(next.damage), FormatFireRate(next.fireInterval) },
					argSources = { next.name_t },
					argTextIds = { [2] = nextTypeId },
				})
			end
		else
			local now = Rules.GetCarryTier(current)
			icon.Image = now.icon
			text:BindSource(title, now.name_t)
			Bind(text, compare, "PrimaryText", "ShopCurrentCarry", now.capacity)
			if nextLevel then
				local next = Rules.GetCarryTier(nextLevel)
				text:Bind(secondary, {
					textId = "ShopNextCarry",
					args = { next.name_t, NumberExtension.FormatBigNumberAA(next.capacity) },
					argSources = { next.name_t },
				})
			end
		end
	end
end

local function Coins(): number
	return player:GetAttribute("Coins") :: number? or 0
end

local function MarkTabSeen(
	levels: Rules.Levels,
	categories: {GameData.UpgradeCategory},
	coins: number,
	seenLevels: {[string]: number}
): ()
	for _, category in categories do
		if Rules.IsAffordable(levels, category, coins) then
			local nextLevel = (levels[category] or 0) + 1
			if (seenLevels[category] or 0) < nextLevel then
				seenLevels[category] = nextLevel
			end
		end
	end
end

local function HasUnseenAffordable(
	levels: Rules.Levels,
	categories: {GameData.UpgradeCategory},
	coins: number,
	seenLevels: {[string]: number}
): boolean
	for _, category in categories do
		if Rules.IsAffordable(levels, category, coins) then
			local nextLevel = (levels[category] or 0) + 1
			if (seenLevels[category] or 0) < nextLevel then
				return true
			end
		end
	end
	return false
end

function Shop.Init(gui: ScreenGui, sprintButton: ImageButton, scope: Lifecycle.Lifecycle): () -> ()
	local hud = UIManager.CreateFrame("PersonalHudFrame", gui:FindFirstChild("CenterFrame") :: Frame)
	scope:Own(hud)
	local text = Text.new()
	local modal = gui:FindFirstChild("ModalButton") :: GuiButton?
	local sprintLabel = UIManager.GetButtonVisual(sprintButton):FindFirstChild("ActionText")
	if sprintLabel and sprintLabel:IsA("TextLabel") then
		text:Bind(sprintLabel, { textId = "ShopSprint" })
	end
	Bind(text, hud:FindFirstChild("StaminaFrame") :: Frame, "TitleText", "ShopStamina")
	local stopSprint = Sprint.Init(hud, sprintButton, modal, scope)
	local levels = Rules.New()
	local seenAffordable: {[string]: number} = {}
	local ready = false
	local refreshWindow: (() -> ())? = nil

	local function SetupBillboard(): ()
		local playerGui = player:WaitForChild("PlayerGui") :: PlayerGui
		local district = workspace:FindFirstChild("NeonContractDistrict")
		local shopModel = if district then district:FindFirstChild("PersonalShop") else nil
		local anchor = if shopModel then shopModel:FindFirstChild("InteractionAnchor") else nil
		if not shopModel or not shopModel:IsA("Model") or not anchor or not anchor:IsA("BasePart") then
			return
		end

		local mountedNode = anchor:FindFirstChild("ShopBillboardGui")
		local useSceneMounted = mountedNode ~= nil and mountedNode:IsA("BillboardGui")
		local billboard: BillboardGui
		if mountedNode and mountedNode:IsA("BillboardGui") then
			-- 优先接管场景已挂载标牌，保留 Edit 调整的几何与视觉样式，仅移入 PlayerGui 实现客户端隔离
			billboard = mountedNode
		else
			local uiFolder = ReplicatedStorage:FindFirstChild("UI")
			local templateNode = if uiFolder then uiFolder:FindFirstChild("ShopBillboardGui") else nil
			if not templateNode or not templateNode:IsA("BillboardGui") then
				return
			end
			billboard = templateNode:Clone()
			local cf, size = shopModel:GetBoundingBox()
			billboard.StudsOffset = Vector3.zero
			billboard.StudsOffsetWorldSpace = Vector3.new(
				cf.Position.X - anchor.Position.X,
				(cf.Position.Y + size.Y * 0.5) - anchor.Position.Y + BILLBOARD_TOP_MARGIN,
				cf.Position.Z - anchor.Position.Z
			)
		end

		billboard.Name = "PersonalShopBillboard"
		billboard.Adornee = anchor
		billboard.Enabled = true
		billboard.Parent = playerGui
		scope:Own(billboard)

		local cardFrame = billboard:FindFirstChild("CardFrame")
		if not cardFrame or not cardFrame:IsA("Frame") then
			return
		end
		if not useSceneMounted then
			local cardStroke = cardFrame:FindFirstChild("CardStroke")
			if cardStroke and cardStroke:IsA("UIStroke") then
				cardStroke.Color = BILLBOARD_ACCENT
			end
			local accentBar = cardFrame:FindFirstChild("AccentBar")
			if accentBar and accentBar:IsA("Frame") then
				accentBar.BackgroundColor3 = BILLBOARD_ACCENT
			end
		end

		local textContainer = cardFrame:FindFirstChild("TextContainer")
		if textContainer then
			local titleLabel = textContainer:FindFirstChild("TitleText")
			if titleLabel and titleLabel:IsA("TextLabel") then
				if not useSceneMounted then
					local titleGradient = titleLabel:FindFirstChild("TitleGradient")
					if titleGradient and titleGradient:IsA("UIGradient") then
						titleGradient.Color = BILLBOARD_TITLE_GRADIENT
					end
				end
				TranslationTool.CustomAutoLocalizeTextLabel(
					titleLabel,
					GameTexts.PersonalShop.PersonalShopBillboardTitle.source,
					GameTexts.PersonalShop.PersonalShopBillboardTitle.key
				)
			end
			local subtitleLabel = textContainer:FindFirstChild("SubtitleText")
			if subtitleLabel and subtitleLabel:IsA("TextLabel") then
				TranslationTool.CustomAutoLocalizeTextLabel(
					subtitleLabel,
					GameTexts.PersonalShop.PersonalShopBillboardSubtitle.source,
					GameTexts.PersonalShop.PersonalShopBillboardSubtitle.key
				)
			end
		end

	end

	SetupBillboard()

	local function Refresh(): ()
		local allowed = ready and player:GetAttribute("Painting") ~= true
		if not allowed then UIManager.CloseWindow(WindowId) end
		if refreshWindow then refreshWindow() end
	end

	local function NewWindow(frame: Frame, id: string, actions: UIActions.UIActions): WindowBase.WindowBase
		ClientPreloadManager.Promote("Shop")
		local window = WindowBase.new(frame, id, actions)
		local panel = frame:FindFirstChild("PanelFrame") :: ImageLabel
		local windowText = Text.new()
		local abilityPage = panel:FindFirstChild("AbilitiesFrame") :: Frame
		local toolPage = panel:FindFirstChild("ToolsFrame") :: Frame
		local brushPage = panel:FindFirstChild("BrushesFrame") :: Frame
		local abilityTab = panel:FindFirstChild("AbilitiesButton") :: ImageButton
		local toolTab = panel:FindFirstChild("ToolsButton") :: ImageButton
		local brushTab = panel:FindFirstChild("BrushesButton") :: ImageButton
		local abilityVisual = UIManager.GetButtonVisual(abilityTab)
		local abilityAlert = abilityVisual:FindFirstChild("AlertFrame") :: ImageLabel
		local toolVisual = UIManager.GetButtonVisual(toolTab)
		local toolAlert = toolVisual:FindFirstChild("AlertFrame") :: ImageLabel
		local brushVisual = UIManager.GetButtonVisual(brushTab)
		local brushAlert = brushVisual:FindFirstChild("AlertFrame") :: ImageLabel?
		local close = panel:FindFirstChild("CloseButton") :: ImageButton
		local activeImage = panel:GetAttribute("ActiveTabImage") :: string
		local inactiveImage = panel:GetAttribute("InactiveTabImage") :: string

		local currentTab = toolPage
		local cards: {[string]: ImageLabel} = {}
		local brushCards: {[string]: ImageLabel} = {}
		Bind(windowText, panel:FindFirstChild("HeaderFrame") :: ImageLabel, "TitleText", "ShopTitle")
		Bind(windowText, abilityVisual, "TitleText", "ShopAbilities")
		Bind(windowText, toolVisual, "TitleText", "ShopTools")
		Bind(windowText, brushVisual, "TitleText", "ShopBrushes")
		for _, category in GameData.GetPersonalUpgradeOrder() do
			local page = if category == "weapon" or category == "carryTool" then toolPage else abilityPage
			local card = page:FindFirstChild(category) :: ImageLabel
			cards[category] = card
			local titleId = Titles[category]
			if titleId then Bind(windowText, card, "TitleText", titleId :: GameTexts.TextId) end
			local ribbon = card:FindFirstChild("EquippedFrame")
			if ribbon then Bind(windowText, ribbon, "TitleText", "ShopEquipped") end
			local buy = card:FindFirstChild("BuyButton") :: ImageButton
			window.scope:Connect(buy.Activated:Connect(function(): ()
				if player:GetAttribute("Painting") == true then
					return
				end
				local nextLevel = (levels[category] or 0) + 1
				local cost = Rules.GetPurchaseCost(levels, category, nextLevel)
				if not cost then
					return
				end
				if Rules.IsAffordable(levels, category, Coins()) then
					Net.RequestPersonalUpgrade(category, nextLevel)
				else
					UIManager.ShowFloatingToast({ textId = "ShopNotEnoughCash" })
				end
			end))
		end
		for _, spec in BrushSpecs do
			local card = brushPage:FindFirstChild(spec.skinId) :: ImageLabel
			brushCards[spec.skinId] = card
			Bind(windowText, card, "TitleText", spec.titleId)
			local icon = card:FindFirstChild("IconImage") :: ImageLabel
			icon.Image = spec.icon
			local ribbon = card:FindFirstChild("EquippedFrame")
			if ribbon then Bind(windowText, ribbon, "TitleText", "ShopEquipped") end
			local compare = card:FindFirstChild("CompareFrame") :: ImageLabel
			Bind(windowText, compare, "PrimaryText", spec.primaryDescId)
			Bind(windowText, compare, "SecondaryText", spec.secondaryDescId)
			local buy = card:FindFirstChild("BuyButton") :: ImageButton
			window.scope:Connect(buy.Activated:Connect(function(): ()
				if player:GetAttribute("Painting") == true then
					return
				end
				local unlocked, equipped = ResolveBrushState(spec)
				if equipped then
					return
				end
				if unlocked then
					NetMsg.FireRequestUpdatePermanentLoadout("equippedBrushSkin", spec.skinId)
				elseif spec.itemId ~= nil then
					local cfg = Config.PermanentItems[spec.itemId]
					if cfg and cfg.productId > 0 then
						NetMsg.FireRequestPrepareGiftPurchase(player.UserId, cfg.id)
					end
				end
			end))
		end

		local function RefreshWindow(): ()
			local coins = Coins()
			abilityPage.Visible = currentTab == abilityPage
			toolPage.Visible = currentTab == toolPage
			brushPage.Visible = currentTab == brushPage
			UIManager.SetButtonImage(abilityTab, if abilityPage.Visible then activeImage else inactiveImage)
			UIManager.SetButtonImage(toolTab, if toolPage.Visible then activeImage else inactiveImage)
			UIManager.SetButtonImage(brushTab, if brushPage.Visible then activeImage else inactiveImage)
			if currentTab == abilityPage then
				MarkTabSeen(levels, AbilityCategories, coins, seenAffordable)
			elseif currentTab == toolPage then
				MarkTabSeen(levels, ToolCategories, coins, seenAffordable)
			end
			abilityAlert.Visible = not abilityPage.Visible and HasUnseenAffordable(levels, AbilityCategories, coins, seenAffordable)
			toolAlert.Visible = not toolPage.Visible and HasUnseenAffordable(levels, ToolCategories, coins, seenAffordable)
			if brushAlert then brushAlert.Visible = false end
			for category, card in cards do
				local level = levels[category]
				local cost = Rules.GetPurchaseCost(levels, category, level + 1)
				local affordable = Rules.IsAffordable(levels, category, coins)
				local canClick = cost ~= nil
				local buy = card:FindFirstChild("BuyButton") :: ImageButton
				buy.Active = canClick
				buy.Interactable = canClick
				buy.Selectable = canClick
				local imageAttribute = if not cost then "MaxImage" elseif affordable then "AvailableImage" else "LockedImage"
				UIManager.SetButtonImage(buy, buy:GetAttribute(imageAttribute) :: string)
				local content = UIManager.GetButtonVisual(buy):FindFirstChild("ContentFrame") :: Frame
				local moneyIcon = content:FindFirstChild("MoneyIcon") :: ImageLabel
				moneyIcon.Visible = cost ~= nil
				if cost then
					Bind(windowText, content, "TitleText", "ShopPrice", cost)
				else
					Bind(windowText, content, "TitleText", "ShopMax")
				end
				RefreshComparison(windowText, card, category, level, if cost then level + 1 else nil)
			end
			for _, spec in BrushSpecs do
				local card = brushCards[spec.skinId]
				local unlocked, equipped = ResolveBrushState(spec)
				local ribbon = card:FindFirstChild("EquippedFrame") :: ImageLabel?
				if ribbon then ribbon.Visible = equipped end
				local buy = card:FindFirstChild("BuyButton") :: ImageButton
				local content = UIManager.GetButtonVisual(buy):FindFirstChild("ContentFrame") :: Frame
				local moneyIcon = content:FindFirstChild("MoneyIcon") :: ImageLabel
				moneyIcon.Visible = false
				local priceLabel = content:FindFirstChild("TitleText") :: TextLabel
				if equipped then
					buy.Active = false
					buy.Interactable = false
					buy.Selectable = false
					UIManager.SetButtonImage(buy, buy:GetAttribute("MaxImage") :: string)
					windowText:Bind(priceLabel, { textId = "ShopEquipped" })
				elseif unlocked then
					buy.Active = true
					buy.Interactable = true
					buy.Selectable = true
					UIManager.SetButtonImage(buy, buy:GetAttribute("AvailableImage") :: string)
					windowText:Bind(priceLabel, { textId = "PermShopEquipAction" })
				else
					local cfg = if spec.itemId then Config.PermanentItems[spec.itemId] else nil
					local canBuy = cfg ~= nil and cfg.productId > 0
					buy.Active = canBuy
					buy.Interactable = canBuy
					buy.Selectable = canBuy
					UIManager.SetButtonImage(buy, buy:GetAttribute(if canBuy then "AvailableImage" else "LockedImage") :: string)
					windowText:Bind(priceLabel, {
						textId = "PermShopPriceTag",
						args = { tostring(if cfg then cfg.priceRobux else 0) },
					})
				end
			end
		end

		window.scope:Connect(abilityTab.Activated:Connect(function(): () currentTab = abilityPage; RefreshWindow() end))
		window.scope:Connect(toolTab.Activated:Connect(function(): () currentTab = toolPage; RefreshWindow() end))
		window.scope:Connect(brushTab.Activated:Connect(function(): () currentTab = brushPage; RefreshWindow() end))
		window.scope:Connect(close.Activated:Connect(function(input: InputObject): ()
			local point = UIManager.GetModalPointerPosition(input)
			if not point or ModalImageHitTest.ContainsImage(close, point) or not ModalImageHitTest.ContainsShop(frame, gui, point) then
				window:Close()
			end
		end))
		window.onClosed = function(): ()
			refreshWindow = nil
			windowText:Destroy()
		end
		refreshWindow = RefreshWindow
		RefreshWindow()
		return window
	end

	UIManager.RegisterWindow(WindowId, {
		frameName = "PersonalShopFrame",
		isModal = true,
		containsModalPoint = ModalImageHitTest.ContainsShop,
		newWindow = NewWindow,
	})
	local function OnShopPrompt(prompt: ProximityPrompt, triggeringPlayer: Player): ()
		if triggeringPlayer ~= player or not ready or player:GetAttribute("Painting") == true or GuiService.MenuIsOpen then
			return
		end
		local district = workspace:FindFirstChild("NeonContractDistrict")
		local shop = if district then district:FindFirstChild("PersonalShop") else nil
		local anchor = if shop then shop:FindFirstChild("InteractionAnchor") else nil
		if anchor and prompt == anchor:FindFirstChild("ShopPrompt") then
			UIManager.OpenWindow(WindowId)
		end
	end
	local function OnNotice(notice: Types.Notice): ()
		if notice.kind == "PersonalUpgrades" and notice.personalLevels then
			if ready then
				-- 重开新局重置时全项不会有等级上升，借此清空单局已读记录
				local hasUpgrade = false
				for category, newLevel in notice.personalLevels do
					if newLevel > (levels[category] or 0) then
						hasUpgrade = true
						break
					end
				end
				if not hasUpgrade then
					table.clear(seenAffordable)
				end
			end
			levels = notice.personalLevels
			ready = true
			Refresh()
		end
	end

	scope:Connect(ProximityPromptService.PromptTriggered:Connect(OnShopPrompt))
	scope:Connect(player:GetAttributeChangedSignal("Coins"):Connect(Refresh))
	scope:Connect(player:GetAttributeChangedSignal("Painting"):Connect(Refresh))
	scope:Connect(ClientMsg.ConnectLocalPermanentDataChanged(Refresh))
	scope:Connect(Net.ConnectNotify(OnNotice))
	Refresh()

	return function(): ()
		UIManager.CloseWindow(WindowId)
		stopSprint()
		text:Destroy()
	end
end

return Shop
