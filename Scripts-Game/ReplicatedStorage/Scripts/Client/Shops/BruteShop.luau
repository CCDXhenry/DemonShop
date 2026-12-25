-- 打手升级商店窗口、全服共享升级状态与双打手页签切换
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
local BruteRules = require(Shared.BruteUpgradeRules)
local UIManager = require(script.Parent.Parent.UIManager)
local ModalImageHitTest = require(script.Parent.Parent.UIManager.ModalImageHitTest)
local WindowBase = require(script.Parent.Parent.UIManager.WindowBase)
local UIActions = require(script.Parent.Parent.UIManager.UIActions)
local Text = require(script.Parent.Parent.ProcessingTextTool)
local ShopStarBar = require(script.Parent.ShopStarBar)
local FirstPersonInteractionController = require(script.Parent.Parent.FirstPersonInteractionController)
local ClientPreloadManager = require(script.Parent.Parent.ClientPreloadManager)

local BruteShop = {}
local player = Players.LocalPlayer
local WindowId = "BruteShop"
local BILLBOARD_ACCENT = Color3.fromRGB(255, 114, 72)
local BILLBOARD_TITLE_GRADIENT = ColorSequence.new(Color3.new(1, 1, 1), Color3.fromRGB(255, 156, 110))
local BILLBOARD_TOP_MARGIN = 1.2
local ToolCategories: { GameData.BruteUpgradeCategory } = GameData.GetBruteUpgradeOrder()
local function ComputeWeaponDps(damage: number, fireInterval: number): number
	if fireInterval > 0 then
		return math.round(damage / fireInterval)
	end
	return math.round(damage)
end

local function Bind(text: Text.Controller, parent: Instance, name: string, id: GameTexts.TextId, ...: number): ()
	local label = parent:FindFirstChild(name) :: TextLabel
	local args: { string } = {}
	for i, value in { ... } do
		args[i] = NumberExtension.FormatBigNumberAA(value)
	end
	text:Bind(label, { textId = id, args = args })
end

local function RefreshComparison(text: Text.Controller, card: ImageLabel, category: string, variant: number, current: number, nextLevel: number?): ()
	local compare = card:FindFirstChild("CompareFrame") :: ImageLabel
	local icon = card:FindFirstChild("IconImage") :: ImageLabel
	local title = card:FindFirstChild("TitleText") :: TextLabel
	local currentStat = card:FindFirstChild("CurrentStatText") :: TextLabel
	local primary = compare:FindFirstChild("PrimaryText") :: TextLabel
	if category == "weapon" then
		local now = BruteRules.GetWeaponTier(current)
		icon.Image = now.icon
		text:BindSource(title, now.name_t)
		ShopStarBar.UpdateStarBar(card, now.star, now.maxStar, now.groupKey, "brute:" .. tostring(variant))
		text:Bind(currentStat, {
			textId = "ShopCurrentWeapon",
			args = { NumberExtension.FormatBigNumberAA(ComputeWeaponDps(now.damage, now.fireInterval)) },
		})
		if nextLevel then
			local next = BruteRules.GetWeaponTier(nextLevel)
			local nextDps = NumberExtension.FormatBigNumberAA(ComputeWeaponDps(next.damage, next.fireInterval))
			if BruteRules.IsSameWeaponGroup(current, nextLevel) then
				text:Bind(primary, {
					textId = "ShopNextWeaponStat",
					args = { nextDps },
				})
			else
				text:Bind(primary, {
					textId = "ShopNextWeapon",
					args = { next.name_t, nextDps },
					argSources = { next.name_t },
				})
			end
		else
			text:Bind(primary, { textId = "ShopMax" })
		end
	else
		local now = BruteRules.GetCarryTier(current)
		icon.Image = now.icon
		text:BindSource(title, now.name_t)
		ShopStarBar.UpdateStarBar(card, now.star, now.maxStar, now.groupKey, "brute:" .. tostring(variant))
		text:Bind(currentStat, {
			textId = "ShopCurrentCarry",
			args = { NumberExtension.FormatBigNumberAA(now.capacity) },
		})
		if nextLevel then
			local next = BruteRules.GetCarryTier(nextLevel)
			local nextCap = NumberExtension.FormatBigNumberAA(next.capacity)
			if BruteRules.IsSameCarryGroup(current, nextLevel) then
				text:Bind(primary, {
					textId = "ShopNextCarryStat",
					args = { nextCap },
				})
			else
				text:Bind(primary, {
					textId = "ShopNextCarry",
					args = { next.name_t, nextCap },
					argSources = { next.name_t },
				})
			end
		else
			text:Bind(primary, { textId = "ShopMax" })
		end
	end
end

local function Coins(): number
	return player:GetAttribute("Coins") :: number? or 0
end

local function MarkVariantSeen(levels: BruteRules.BruteLevels, coins: number, seenLevels: { [string]: number }): ()
	for _, category in ToolCategories do
		if BruteRules.IsAffordable(levels, category, coins) then
			local nextLevel = (levels[category] or 1) + 1
			if (seenLevels[category] or 0) < nextLevel then
				seenLevels[category] = nextLevel
			end
		end
	end
end

local function HasUnseenAffordable(levels: BruteRules.BruteLevels, coins: number, seenLevels: { [string]: number }): boolean
	for _, category in ToolCategories do
		if BruteRules.IsAffordable(levels, category, coins) then
			local nextLevel = (levels[category] or 1) + 1
			if (seenLevels[category] or 0) < nextLevel then
				return true
			end
		end
	end
	return false
end

local function HasAnyLevelDrop(prevState: BruteRules.BruteUpgradeState, nextState: BruteRules.BruteUpgradeState): boolean
	for variant = 1, 2 do
		local prevLevels = prevState[variant]
		local nextLevels = nextState[variant]
		if prevLevels and nextLevels then
			for _, category in ToolCategories do
				if (nextLevels[category] or 1) < (prevLevels[category] or 1) then
					return true
				end
			end
		end
	end
	return false
end

function BruteShop.Init(gui: ScreenGui, scope: Lifecycle.Lifecycle, showNotice: ((textId: GameTexts.TextId) -> ())?): () -> ()
	local bruteUpgrades = BruteRules.New()
	local unlockedFacilities: { [number]: boolean } = {}
	local seenAffordable: { [number]: { [string]: number } } = { [1] = {}, [2] = {} }
	local ready = false
	local refreshWindow: (() -> ())? = nil
	local shopBillboard: BillboardGui? = nil
	local activeCards: { [string]: ImageLabel }? = nil
	local activeWindowScope: Lifecycle.Lifecycle? = nil
	local getSelectedVariant: (() -> number)? = nil
	local pendingUpgrades: { [string]: { variant: number, category: string, expectedLevel: number, expireAt: number } } = {}

	local function ClearSeenAffordable(): ()
		table.clear(seenAffordable[1])
		table.clear(seenAffordable[2])
	end

	local function IsVariantUnlocked(variant: number): boolean
		local facilityId = if variant == 1 then GameData.FacilityId.Brute1 else GameData.FacilityId.Brute2
		return unlockedFacilities[facilityId] == true
	end

	local function CanOpen(): boolean
		return ready and (IsVariantUnlocked(1) or IsVariantUnlocked(2)) and player:GetAttribute("Painting") ~= true
	end

	local function SetupBillboard(): ()
		local playerGui = player:WaitForChild("PlayerGui") :: PlayerGui
		local district = workspace:FindFirstChild("NeonContractDistrict")
		local autoLine = if district then district:FindFirstChild("AutomationLine") else nil
		local shopModel = if autoLine then autoLine:FindFirstChild("BruteShop") else nil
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
			billboard.Size = UDim2.fromScale(7.6, 2.5)
			local cf, size = shopModel:GetBoundingBox()
			billboard.StudsOffset = Vector3.zero
			billboard.StudsOffsetWorldSpace = Vector3.new(
				cf.Position.X - anchor.Position.X,
				(cf.Position.Y + size.Y * 0.5) - anchor.Position.Y + BILLBOARD_TOP_MARGIN,
				cf.Position.Z - anchor.Position.Z
			)
		end

		billboard.Name = "BruteShopBillboard"
		billboard.Adornee = anchor
		billboard.Enabled = false
		billboard.Parent = playerGui
		scope:Own(billboard)
		shopBillboard = billboard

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
					GameTexts.BruteShop.BruteShopTitle.source,
					GameTexts.BruteShop.BruteShopTitle.key
				)
			end
			local subtitleLabel = textContainer:FindFirstChild("SubtitleText")
			if subtitleLabel and subtitleLabel:IsA("TextLabel") then
				TranslationTool.CustomAutoLocalizeTextLabel(
					subtitleLabel,
					GameTexts.BruteShop.BruteShopBillboardSubtitle.source,
					GameTexts.BruteShop.BruteShopBillboardSubtitle.key
				)
			end
		end

	end

	local function RefreshBillboard(): ()
		local unlocked = ready and (IsVariantUnlocked(1) or IsVariantUnlocked(2))
		if shopBillboard then
			shopBillboard.Enabled = unlocked
		end
	end

	SetupBillboard()

	local function Refresh(): ()
		RefreshBillboard()
		if not CanOpen() then
			UIManager.CloseWindow(WindowId)
		elseif refreshWindow then
			refreshWindow()
		end
	end

	local function NewWindow(frame: Frame, id: string, actions: UIActions.UIActions): WindowBase.WindowBase
		ClientPreloadManager.Promote("Shop")
		NetMsg.FireReportStoreUI(Config.StorePageId.BruteShop)
		local window = WindowBase.new(frame, id, actions)
		local panel = frame:FindFirstChild("PanelFrame") :: ImageLabel
		local windowText = Text.new()
		local toolPage = panel:FindFirstChild("ToolsFrame") :: Frame
		local brute1Tab = panel:FindFirstChild("Brute1Button") :: ImageButton
		local brute2Tab = panel:FindFirstChild("Brute2Button") :: ImageButton
		local brute1Visual = UIManager.GetButtonVisual(brute1Tab)
		local brute1Alert = brute1Visual:FindFirstChild("AlertFrame") :: ImageLabel
		local brute2Visual = UIManager.GetButtonVisual(brute2Tab)
		local brute2Alert = brute2Visual:FindFirstChild("AlertFrame") :: ImageLabel
		local close = panel:FindFirstChild("CloseButton") :: ImageButton
		local activeImage = panel:GetAttribute("ActiveTabImage") :: string
		local inactiveImage = panel:GetAttribute("InactiveTabImage") :: string

		local selectedVariant = if IsVariantUnlocked(1) then 1 else 2
		local cards: { [string]: ImageLabel } = {}
		Bind(windowText, panel:FindFirstChild("HeaderFrame") :: ImageLabel, "TitleText", "BruteShopTitle")
		Bind(windowText, brute1Visual, "TitleText", "BruteShopTab1")
		Bind(windowText, brute2Visual, "TitleText", "BruteShopTab2")
		toolPage.Visible = true

		for _, category in ToolCategories do
			local card = toolPage:FindFirstChild(category) :: ImageLabel
			cards[category] = card
			local ribbon = card:FindFirstChild("EquippedFrame")
			if ribbon then
				Bind(windowText, ribbon, "TitleText", "ShopEquipped")
			end
			local buy = card:FindFirstChild("BuyButton") :: ImageButton
			window.scope:Connect(buy.Activated:Connect(function(): ()
				if player:GetAttribute("Painting") == true then
					return
				end
				if not IsVariantUnlocked(selectedVariant) then
					UIManager.ShowFloatingToast({ textId = "BruteShopUnlockFirst" })
					UIManager.PlayUpgradeFail({ button = UIManager.GetButtonVisual(buy), scope = window.scope })
					return
				end
				local levels = bruteUpgrades[selectedVariant]
				if not levels then
					return
				end
				local nextLevel = (levels[category] or 1) + 1
				local cost = BruteRules.GetPurchaseCost(levels, category, nextLevel)
				if not cost then
					return
				end
				if BruteRules.IsAffordable(levels, category, Coins()) then
					local pendingKey = tostring(selectedVariant) .. ":" .. category
					pendingUpgrades[pendingKey] = {
						variant = selectedVariant,
						category = category,
						expectedLevel = nextLevel,
						expireAt = os.clock() + 3.0,
					}
					Net.RequestBruteUpgrade(selectedVariant, category, nextLevel)
				else
					UIManager.ShowFloatingToast({ textId = "ShopNotEnoughCash" })
					UIManager.PlayUpgradeFail({ button = UIManager.GetButtonVisual(buy), scope = window.scope })
				end
			end))
		end

		local function RefreshWindow(): ()
			local coins = Coins()
			UIManager.SetButtonImage(brute1Tab, if selectedVariant == 1 then activeImage else inactiveImage)
			UIManager.SetButtonImage(brute2Tab, if selectedVariant == 2 then activeImage else inactiveImage)
			if IsVariantUnlocked(selectedVariant) and bruteUpgrades[selectedVariant] then
				MarkVariantSeen(bruteUpgrades[selectedVariant], coins, seenAffordable[selectedVariant])
			end
			brute1Alert.Visible = selectedVariant ~= 1 and IsVariantUnlocked(1) and HasUnseenAffordable(bruteUpgrades[1], coins, seenAffordable[1])
			brute2Alert.Visible = selectedVariant ~= 2 and IsVariantUnlocked(2) and HasUnseenAffordable(bruteUpgrades[2], coins, seenAffordable[2])

			local unlocked = IsVariantUnlocked(selectedVariant)
			local levels = bruteUpgrades[selectedVariant]
			for category, card in cards do
				local level = levels[category] or 1
				local cost = BruteRules.GetPurchaseCost(levels, category, level + 1)
				local affordable = unlocked and BruteRules.IsAffordable(levels, category, coins)
				local canClick = (not unlocked) or (cost ~= nil)
				local buy = card:FindFirstChild("BuyButton") :: ImageButton
				buy.Active = canClick
				buy.Interactable = canClick
				buy.Selectable = canClick
				local imageAttribute = if not unlocked then "LockedImage" elseif not cost then "MaxImage" elseif affordable then "AvailableImage" else "LockedImage"
				UIManager.SetButtonImage(buy, buy:GetAttribute(imageAttribute) :: string)
				local content = UIManager.GetButtonVisual(buy):FindFirstChild("ContentFrame") :: Frame
				local moneyIcon = content:FindFirstChild("MoneyIcon") :: ImageLabel
				moneyIcon.Visible = unlocked and cost ~= nil
				if not unlocked then
					Bind(windowText, content, "TitleText", "BruteShopLocked")
				elseif cost then
					Bind(windowText, content, "TitleText", "ShopPrice", cost)
				else
					Bind(windowText, content, "TitleText", "ShopMax")
				end
				RefreshComparison(windowText, card, category, selectedVariant, level, if cost then level + 1 else nil)
			end
		end

		window.scope:Connect(brute1Tab.Activated:Connect(function(): ()
			selectedVariant = 1
			RefreshWindow()
		end))
		window.scope:Connect(brute2Tab.Activated:Connect(function(): ()
			selectedVariant = 2
			RefreshWindow()
		end))
		window.scope:Connect(close.Activated:Connect(function(input: InputObject): ()
			local point = UIManager.GetModalPointerPosition(input)
			if not point or ModalImageHitTest.ContainsImage(close, point) or not ModalImageHitTest.ContainsShop(frame, gui, point) then
				window:Close()
			end
		end))
		window.onClosed = function(): ()
			refreshWindow = nil
			activeCards = nil
			activeWindowScope = nil
			getSelectedVariant = nil
			table.clear(pendingUpgrades)
			UIManager.ClearUpgradeFeedback()
			windowText:Destroy()
		end
		activeCards = cards
		activeWindowScope = window.scope
		getSelectedVariant = function(): number
			return selectedVariant
		end
		refreshWindow = RefreshWindow
		RefreshWindow()
		return window
	end

	UIManager.RegisterWindow(WindowId, {
		frameName = "BruteShopFrame",
		isModal = true,
		containsModalPoint = ModalImageHitTest.ContainsShop,
		newWindow = NewWindow,
	})

	local function OnShopPrompt(prompt: ProximityPrompt, triggeringPlayer: Player): ()
		if triggeringPlayer ~= player or GuiService.MenuIsOpen then
			return
		end
		local district = workspace:FindFirstChild("NeonContractDistrict")
		local autoLine = if district then district:FindFirstChild("AutomationLine") else nil
		local shop = if autoLine then autoLine:FindFirstChild("BruteShop") else nil
		local anchor = if shop then shop:FindFirstChild("InteractionAnchor") else nil
		if not anchor or prompt ~= anchor:FindFirstChild("ShopPrompt") then
			return
		end
		if not ready or player:GetAttribute("Painting") == true then
			return
		end
		if not (IsVariantUnlocked(1) or IsVariantUnlocked(2)) then
			if showNotice then
				showNotice("BruteShopUnlockFirst")
			end
			return
		end
		UIManager.OpenWindow(WindowId)
	end

	local function ConsumeConfirmedFeedback(
		prevState: BruteRules.BruteUpgradeState,
		nextState: BruteRules.BruteUpgradeState
	): { { variant: number, category: string, level: number, maxLevel: number, isMax: boolean } }
		local confirmed: { { variant: number, category: string, level: number, maxLevel: number, isMax: boolean } } = {}
		local now = os.clock()
		for pendingKey, pending in pendingUpgrades do
			if now > pending.expireAt then
				pendingUpgrades[pendingKey] = nil
			else
				local prevLevels = prevState[pending.variant]
				local nextLevels = nextState[pending.variant]
				local prevLevel = if prevLevels then (prevLevels[pending.category] or 1) else 1
				local newLevel = if nextLevels then (nextLevels[pending.category] or 1) else 1
				if nextLevels and newLevel >= pending.expectedLevel and newLevel > prevLevel then
					pendingUpgrades[pendingKey] = nil
					local maxLevel = GameData.GetBruteMaxUpgradeLevel(pending.category)
					local isMax = BruteRules.GetPurchaseCost(nextLevels, pending.category, newLevel + 1) == nil
					table.insert(confirmed, {
						variant = pending.variant,
						category = pending.category,
						level = newLevel,
						maxLevel = maxLevel,
						isMax = isMax,
					})
				end
			end
		end
		return confirmed
	end

	local function EmitConfirmedFeedback(
		confirmed: { { variant: number, category: string, level: number, maxLevel: number, isMax: boolean } }
	): ()
		local currentVariant = if getSelectedVariant then getSelectedVariant() else nil
		for _, item in confirmed do
			local sameTab = currentVariant == item.variant
			local card = if sameTab and activeCards then activeCards[item.category] else nil
			local buyInst = if card then card:FindFirstChild("BuyButton") else nil
			local iconInst = if card then card:FindFirstChild("IconImage") else nil
			UIManager.PlayUpgradeSuccess({
				tier = if item.isMax then "Max" else "Normal",
				theme = "Coin",
				level = item.level,
				maxLevel = item.maxLevel,
				button = if buyInst and buyInst:IsA("GuiObject") then buyInst else nil,
				focus = if iconInst and iconInst:IsA("GuiObject") then iconInst else nil,
				card = card,
				scope = activeWindowScope,
			})
		end
	end

	local function OnNotice(notice: Types.Notice): ()
		if (notice.kind == "State" or notice.kind == "Delta") and notice.snapshot then
			local shouldResetSeen = false
			local confirmed: { { variant: number, category: string, level: number, maxLevel: number, isMax: boolean } } = {}
			if ready then
				if notice.snapshot.unlockedFacilities then
					for _, facilityId in { GameData.FacilityId.Brute1, GameData.FacilityId.Brute2 } do
						if unlockedFacilities[facilityId] == true and notice.snapshot.unlockedFacilities[facilityId] ~= true then
							shouldResetSeen = true
							break
						end
					end
				end
				if not shouldResetSeen and notice.snapshot.bruteUpgrades and HasAnyLevelDrop(bruteUpgrades, notice.snapshot.bruteUpgrades) then
					shouldResetSeen = true
				end
				if not shouldResetSeen and notice.snapshot.bruteUpgrades then
					confirmed = ConsumeConfirmedFeedback(bruteUpgrades, notice.snapshot.bruteUpgrades)
				end
			end
			if shouldResetSeen then
				ClearSeenAffordable()
				table.clear(pendingUpgrades)
			end
			if notice.snapshot.unlockedFacilities then
				unlockedFacilities = notice.snapshot.unlockedFacilities
			end
			if notice.snapshot.bruteUpgrades then
				bruteUpgrades = BruteRules.CloneState(notice.snapshot.bruteUpgrades)
			end
			ready = true
			Refresh()
			EmitConfirmedFeedback(confirmed)
		elseif notice.kind == "BruteUpgrades" and notice.bruteUpgrades then
			local confirmed: { { variant: number, category: string, level: number, maxLevel: number, isMax: boolean } } = {}
			if ready then
				if HasAnyLevelDrop(bruteUpgrades, notice.bruteUpgrades) then
					ClearSeenAffordable()
					table.clear(pendingUpgrades)
				else
					confirmed = ConsumeConfirmedFeedback(bruteUpgrades, notice.bruteUpgrades)
				end
			end
			bruteUpgrades = BruteRules.CloneState(notice.bruteUpgrades)
			ready = true
			Refresh()
			EmitConfirmedFeedback(confirmed)
		end
	end

	local unregisterBruteShop: (() -> ())? = nil
	local function TryBindBruteShopTarget(): ()
		if unregisterBruteShop then
			return
		end
		local district = workspace:FindFirstChild("NeonContractDistrict")
		local autoLine = if district then district:FindFirstChild("AutomationLine") else nil
		local shop = if autoLine then autoLine:FindFirstChild("BruteShop") else nil
		local anchor = if shop then shop:FindFirstChild("InteractionAnchor") else nil
		if not shop or not anchor or not anchor:IsA("BasePart") then
			return
		end
		local promptNode = anchor:FindFirstChild("ShopPrompt")
		local prompt = if promptNode and promptNode:IsA("ProximityPrompt") then promptNode else nil
		local maxDist = if prompt and prompt.MaxActivationDistance > 0 then prompt.MaxActivationDistance else 10
		unregisterBruteShop = FirstPersonInteractionController.RegisterTarget({
			id = "BruteShop",
			kind = "Shop",
			targetInstance = shop,
			anchorPosition = function(): Vector3
				return anchor.Position
			end,
			maxDistance = maxDist,
			getState = function()
				if not ready or player:GetAttribute("Painting") == true or GuiService.MenuIsOpen then
					return nil
				end
				if not shop.Parent or not anchor.Parent then
					return nil
				end
				local action = if prompt and prompt.ActionText ~= "" then prompt.ActionText else "SHOP"
				local obj = if prompt then prompt.ObjectText else ""
				return {
					signature = "BruteShop:" .. action .. ":" .. obj,
					actionText = action,
					objectText = obj,
					holdDuration = 0,
					keyCode = if prompt then prompt.KeyboardKeyCode else Enum.KeyCode.E,
					gamepadKeyCode = if prompt then prompt.GamepadKeyCode else Enum.KeyCode.ButtonX,
				}
			end,
			onTrigger = function(): ()
				if not ready or player:GetAttribute("Painting") == true or GuiService.MenuIsOpen then
					return
				end
				if not (IsVariantUnlocked(1) or IsVariantUnlocked(2)) then
					if showNotice then
						showNotice("BruteShopUnlockFirst")
					end
					return
				end
				UIManager.OpenWindow(WindowId)
			end,
		})
	end
	TryBindBruteShopTarget()

	scope:Connect(ProximityPromptService.PromptTriggered:Connect(OnShopPrompt))
	scope:Connect(player:GetAttributeChangedSignal("Coins"):Connect(Refresh))
	scope:Connect(player:GetAttributeChangedSignal("Painting"):Connect(Refresh))
	scope:Connect(Net.ConnectNotify(OnNotice))
	Refresh()

	return function(): ()
		if unregisterBruteShop then
			unregisterBruteShop()
			unregisterBruteShop = nil
		end
		UIManager.CloseWindow(WindowId)
	end
end

return BruteShop
