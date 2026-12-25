-- 随身商店窗口、个人升级状态与跨页可购提示
--!strict
local Players = game:GetService("Players")
local GuiService = game:GetService("GuiService")
local ProximityPromptService = game:GetService("ProximityPromptService")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")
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
local ShopStarBar = require(script.Parent.ShopStarBar)
local FirstPersonInteractionController = require(script.Parent.Parent.FirstPersonInteractionController)
local ClientPreloadManager = require(script.Parent.Parent.ClientPreloadManager)

local Shop = {}
export type ShopEntry = {
	model: Model,
	anchor: BasePart,
}

local player = Players.LocalPlayer
local WindowId = "PersonalShop"
local PERSONAL_SHOP_NAME = "PersonalShop"
local BILLBOARD_ACCENT = Color3.fromRGB(255, 206, 86)
local BILLBOARD_TITLE_GRADIENT = ColorSequence.new(Color3.new(1, 1, 1), Color3.fromRGB(255, 224, 128))
local BILLBOARD_TOP_MARGIN = 1.2
local UPGRADE_GUIDE_CYCLE = 1.3 -- 单拍弹性脉冲+扫光+光环周期（秒）
local UPGRADE_GUIDE_SCALE_AMPLITUDE = 0.08 -- 单拍弹起最大缩放增幅
local UPGRADE_GUIDE_HALO_COLOR = Color3.fromRGB(255, 218, 72) -- 外扩光环亮金色
local UPGRADE_GUIDE_SWEEP_COLOR = Color3.fromRGB(255, 250, 224) -- 表面高光扫光暖白色
local AbilityCategories: {GameData.UpgradeCategory} = {"runeRange", "runeBatch", "sellBonus"}
local ToolCategories: {GameData.UpgradeCategory} = {"weapon", "carryTool"}
type BrushSpec = {
	skinId: string,
	itemId: number?,
	titleId: GameTexts.TextId,
	fallbackDescId: GameTexts.TextId,
	icon: string,
}
local BrushSpecs: {BrushSpec} = {
	{
		skinId = "Default",
		itemId = nil,
		titleId = "PermBrushName_Default",
		fallbackDescId = "ShopBrushDescDefault2",
		icon = "rbxassetid://118323335608246",
	},
	{
		skinId = "BloodMoon",
		itemId = Config.PermanentItemId.StarterGearBox,
		titleId = "PermBrushName_BloodMoon",
		fallbackDescId = "ShopBrushDescBloodMoon1",
		icon = "rbxassetid://87799771525900",
	},
	{
		skinId = "MasterAbyss",
		itemId = Config.PermanentItemId.MasterRuneBrush,
		titleId = "PermBrushName_MasterAbyss",
		fallbackDescId = "ShopBrushDescMasterAbyss1",
		icon = "rbxassetid://129481996027233",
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
	runeRange = "ShopRuneRange", runeBatch = "ShopRunes", sellBonus = "ShopSales",
}
local function ComputeWeaponDps(damage: number, fireInterval: number): number
	if fireInterval > 0 then
		return math.round(damage / fireInterval)
	end
	return math.round(damage)
end
local function Bind(text: Text.Controller, parent: Instance, name: string, id: GameTexts.TextId, ...: number): ()
	local label = parent:FindFirstChild(name) :: TextLabel
	local args: {string} = {}
	for i, value in {...} do args[i] = NumberExtension.FormatBigNumberAA(value) end
	text:Bind(label, {textId = id, args = args})
end

local function RefreshComparison(text: Text.Controller, card: ImageLabel, category: string, current: number, nextLevel: number?): ()
	local compare = card:FindFirstChild("CompareFrame") :: ImageLabel
	if category == "runeRange" then
		local now = math.round(Rules.GetRuneRangeBonus(current) * 100)
		if nextLevel then
			Bind(text, compare, "PrimaryText", "ShopRuneRangeCompare", now, math.round(Rules.GetRuneRangeBonus(nextLevel) * 100))
		else
			Bind(text, compare, "PrimaryText", "ShopRuneRangeValue", now)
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
		local currentStat = card:FindFirstChild("CurrentStatText") :: TextLabel
		local primary = compare:FindFirstChild("PrimaryText") :: TextLabel
		if category == "weapon" then
			local now = Rules.GetWeaponTier(current)
			icon.Image = now.icon
			text:BindSource(title, now.name_t)
			ShopStarBar.UpdateStarBar(card, now.star, now.maxStar, now.groupKey, "personal")
			text:Bind(currentStat, {
				textId = "ShopCurrentWeapon",
				args = { NumberExtension.FormatBigNumberAA(ComputeWeaponDps(now.damage, now.fireInterval)) },
			})
			if nextLevel then
				local next = Rules.GetWeaponTier(nextLevel)
				local nextDps = NumberExtension.FormatBigNumberAA(ComputeWeaponDps(next.damage, next.fireInterval))
				if Rules.IsSameWeaponGroup(current, nextLevel) then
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
			local now = Rules.GetCarryTier(current)
			icon.Image = now.icon
			text:BindSource(title, now.name_t)
			ShopStarBar.UpdateStarBar(card, now.star, now.maxStar, now.groupKey, "personal")
			text:Bind(currentStat, {
				textId = "ShopCurrentCarry",
				args = { NumberExtension.FormatBigNumberAA(now.capacity) },
			})
			if nextLevel then
				local next = Rules.GetCarryTier(nextLevel)
				local nextCap = NumberExtension.FormatBigNumberAA(next.capacity)
				if Rules.IsSameCarryGroup(current, nextLevel) then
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

type BuyButtonGuide = {
	SetActive: (active: boolean) -> (),
	Destroy: () -> (),
}

local function CreateBuyButtonGuide(buyButton: ImageButton, windowScope: Lifecycle.Lifecycle): BuyButtonGuide
	local visual = UIManager.GetButtonVisual(buyButton)
	-- 挂在按钮根节点下，避免干扰 VisualFrame 内 UIManager 悬停/按下 UIScale
	local pulseScale = Instance.new("UIScale")
	pulseScale.Name = "UpgradeGuidePulseScale"
	pulseScale.Scale = 1
	pulseScale.Parent = buyButton
	windowScope:Own(pulseScale)

	local halo = Instance.new("Frame")
	halo.Name = "UpgradeGuideHalo"
	halo.AnchorPoint = Vector2.new(0.5, 0.5)
	halo.Position = UDim2.fromScale(0.5, 0.5)
	halo.Size = UDim2.fromScale(1, 1)
	halo.BackgroundTransparency = 1
	halo.Interactable = false
	halo.Visible = false
	halo.ZIndex = math.max(1, visual.ZIndex - 1)
	halo.Parent = visual
	windowScope:Own(halo)

	local haloCorner = Instance.new("UICorner")
	haloCorner.CornerRadius = UDim.new(0.5, 0)
	haloCorner.Parent = halo

	local haloStroke = Instance.new("UIStroke")
	haloStroke.Color = UPGRADE_GUIDE_HALO_COLOR
	haloStroke.Thickness = 5
	haloStroke.Transparency = 1
	haloStroke.ApplyStrokeMode = Enum.ApplyStrokeMode.Border
	haloStroke.Parent = halo

	-- 胶囊圆角 Frame 配合 UIGradient 扫光，避免 ClipsDescendants 忽略圆角导致四角穿帮
	local sweepFrame = Instance.new("Frame")
	sweepFrame.Name = "UpgradeGuideSweep"
	sweepFrame.AnchorPoint = Vector2.new(0.5, 0.5)
	sweepFrame.Position = UDim2.fromScale(0.5, 0.5)
	sweepFrame.Size = UDim2.new(1, -6, 1, -10)
	sweepFrame.BackgroundColor3 = UPGRADE_GUIDE_SWEEP_COLOR
	sweepFrame.BackgroundTransparency = 0.25
	sweepFrame.BorderSizePixel = 0
	sweepFrame.Interactable = false
	sweepFrame.Visible = false
	sweepFrame.ZIndex = visual.ZIndex + 1
	sweepFrame.Parent = visual
	windowScope:Own(sweepFrame)

	local sweepCorner = Instance.new("UICorner")
	sweepCorner.CornerRadius = UDim.new(0.5, 0)
	sweepCorner.Parent = sweepFrame

	local sweepGradient = Instance.new("UIGradient")
	sweepGradient.Rotation = 25
	sweepGradient.Offset = Vector2.new(-1.05, 0)
	sweepGradient.Transparency = NumberSequence.new({
		NumberSequenceKeypoint.new(0, 1),
		NumberSequenceKeypoint.new(0.36, 1),
		NumberSequenceKeypoint.new(0.46, 0.15),
		NumberSequenceKeypoint.new(0.5, 0),
		NumberSequenceKeypoint.new(0.54, 0.15),
		NumberSequenceKeypoint.new(0.64, 1),
		NumberSequenceKeypoint.new(1, 1),
	})
	sweepGradient.Parent = sweepFrame

	local guideScope = Lifecycle.new()
	local active = false
	local destroyed = false
	local elapsed = 0
	local isHovered = false
	local isPressed = false
	local renderConnection: RBXScriptConnection? = nil
	local pressStateConnection: RBXScriptConnection? = nil

	local function SyncLayer(): ()
		halo.ZIndex = math.max(1, visual.ZIndex - 1)
		sweepFrame.ZIndex = visual.ZIndex + 1
	end

	local function DisconnectRender(): ()
		if renderConnection then
			renderConnection:Disconnect()
			renderConnection = nil
		end
	end

	local function ClearPressState(): ()
		if pressStateConnection then
			pressStateConnection:Disconnect()
			pressStateConnection = nil
		end
		isPressed = false
	end

	local function ResetVisuals(): ()
		pulseScale.Scale = 1
		halo.Size = UDim2.fromScale(1, 1)
		haloStroke.Transparency = 1
		halo.Visible = false
		sweepFrame.Visible = false
		sweepGradient.Offset = Vector2.new(-1.05, 0)
	end

	guideScope:Connect(visual:GetPropertyChangedSignal("ZIndex"):Connect(SyncLayer))
	guideScope:Connect(buyButton.MouseEnter:Connect(function(): ()
		isHovered = true
	end))
	guideScope:Connect(buyButton.MouseLeave:Connect(function(): ()
		isHovered = false
	end))
	guideScope:Connect(buyButton.InputBegan:Connect(function(input: InputObject): ()
		local inputType = input.UserInputType
		if inputType ~= Enum.UserInputType.MouseButton1 and inputType ~= Enum.UserInputType.Touch then
			return
		end
		if input.UserInputState ~= Enum.UserInputState.Begin then
			return
		end
		ClearPressState()
		isPressed = true
		pressStateConnection = input:GetPropertyChangedSignal("UserInputState"):Connect(function(): ()
			local state = input.UserInputState
			if state == Enum.UserInputState.End or state == Enum.UserInputState.Cancel then
				ClearPressState()
			end
		end)
	end))
	guideScope:Connect(buyButton.InputEnded:Connect(function(input: InputObject): ()
		local inputType = input.UserInputType
		if inputType == Enum.UserInputType.MouseButton1 or inputType == Enum.UserInputType.Touch then
			ClearPressState()
		end
	end))

	local function StepAnimation(dt: number): ()
		if not active or destroyed then
			return
		end
		elapsed = (elapsed + dt) % UPGRADE_GUIDE_CYCLE
		local phase = elapsed / UPGRADE_GUIDE_CYCLE

		if isHovered or isPressed then
			pulseScale.Scale = 1
		elseif phase < 0.14 then
			local t = phase / 0.14
			pulseScale.Scale = 1 + UPGRADE_GUIDE_SCALE_AMPLITUDE * math.sin(t * math.pi * 0.5)
		elseif phase < 0.30 then
			local t = (phase - 0.14) / 0.16
			local s = t * t * (3 - 2 * t)
			pulseScale.Scale = 1 + UPGRADE_GUIDE_SCALE_AMPLITUDE - (UPGRADE_GUIDE_SCALE_AMPLITUDE + 0.015) * s
		elseif phase < 0.44 then
			local t = (phase - 0.30) / 0.14
			local s = t * t * (3 - 2 * t)
			pulseScale.Scale = 1 - 0.015 * (1 - s)
		else
			pulseScale.Scale = 1
		end

		if phase < 0.62 then
			local t = phase / 0.62
			local eased = 1 - (1 - t) ^ 2.2
			halo.Size = UDim2.fromScale(1 + 0.15 * eased, 1 + 0.46 * eased)
			if t < 0.25 then
				haloStroke.Transparency = 0.08
			else
				local fade = (t - 0.25) / 0.75
				haloStroke.Transparency = 0.08 + 0.92 * (fade ^ 1.3)
			end
		else
			haloStroke.Transparency = 1
		end

		if phase < 0.48 then
			local t = phase / 0.48
			sweepFrame.Visible = true
			sweepGradient.Offset = Vector2.new(-1.05 + 2.1 * t, 0)
		else
			sweepFrame.Visible = false
		end
	end

	local function SetActive(nextActive: boolean): ()
		if destroyed then
			return
		end
		if nextActive then
			if active then
				return
			end
			active = true
			elapsed = 0
			SyncLayer()
			halo.Visible = true
			sweepFrame.Visible = true
			StepAnimation(0)
			DisconnectRender()
			renderConnection = RunService.RenderStepped:Connect(StepAnimation)
		else
			if not active then
				return
			end
			active = false
			DisconnectRender()
			ResetVisuals()
		end
	end

	local function Destroy(): ()
		if destroyed then
			return
		end
		destroyed = true
		active = false
		DisconnectRender()
		ClearPressState()
		guideScope:Destroy()
		ResetVisuals()
		pulseScale:Destroy()
		halo:Destroy()
		sweepFrame:Destroy()
	end

	return {
		SetActive = SetActive,
		Destroy = Destroy,
	}
end

local cachedDistrict: Instance? = nil
local cachedEntries: { [BasePart]: ShopEntry } = {}
local cacheConnections: { RBXScriptConnection } = {}

local function ClearShopCache(): ()
	for _, conn in cacheConnections do
		conn:Disconnect()
	end
	table.clear(cacheConnections)
	table.clear(cachedEntries)
	cachedDistrict = nil
end

local function IsPersonalShopModel(inst: Instance?): boolean
	return inst ~= nil
		and inst:IsA("Model")
		and (inst.Name == PERSONAL_SHOP_NAME or string.sub(inst.Name, 1, #PERSONAL_SHOP_NAME) == PERSONAL_SHOP_NAME)
end

local function RegisterShopAnchor(model: Model, anchor: BasePart): ()
	cachedEntries[anchor] = {
		model = model,
		anchor = anchor,
	}
end

local function EnsureShopCache(): ()
	local district = workspace:FindFirstChild("NeonContractDistrict")
	if district == cachedDistrict then
		return
	end
	ClearShopCache()
	cachedDistrict = district
	if not district then
		return
	end
	for _, inst in district:GetDescendants() do
		if IsPersonalShopModel(inst) then
			local anchor = inst:FindFirstChild("InteractionAnchor")
			if anchor and anchor:IsA("BasePart") then
				RegisterShopAnchor(inst :: Model, anchor)
			end
		end
	end
	table.insert(cacheConnections, district.DescendantAdded:Connect(function(inst: Instance): ()
		if IsPersonalShopModel(inst) then
			local anchor = inst:FindFirstChild("InteractionAnchor")
			if anchor and anchor:IsA("BasePart") then
				RegisterShopAnchor(inst :: Model, anchor)
			end
		elseif inst.Name == "InteractionAnchor" and inst:IsA("BasePart") then
			local parent = inst.Parent
			if IsPersonalShopModel(parent) then
				RegisterShopAnchor(parent :: Model, inst)
			end
		end
	end))
	table.insert(cacheConnections, district.DescendantRemoving:Connect(function(inst: Instance): ()
		if inst:IsA("BasePart") then
			cachedEntries[inst] = nil
		elseif IsPersonalShopModel(inst) then
			for anchor, entry in cachedEntries do
				if entry.model == inst then
					cachedEntries[anchor] = nil
				end
			end
		end
	end))
	table.insert(cacheConnections, district.AncestryChanged:Connect(function(_: Instance, parent: Instance?): ()
		if parent == nil and cachedDistrict == district then
			ClearShopCache()
		end
	end))
end

function Shop.FindShopEntries(): { ShopEntry }
	EnsureShopCache()
	local entries: { ShopEntry } = {}
	for anchor, entry in cachedEntries do
		if entry.anchor.Parent ~= nil and entry.model.Parent ~= nil then
			table.insert(entries, entry)
		else
			cachedEntries[anchor] = nil
		end
	end
	return entries
end

function Shop.CollectShopPositions(): { Vector3 }
	local positions: { Vector3 } = {}
	for _, entry in Shop.FindShopEntries() do
		table.insert(positions, entry.anchor.Position)
	end
	return positions
end

local guidedUpgradeCategory: string? = nil
local refreshActiveWindow: (() -> ())? = nil

function Shop.SetGuidedUpgradeCategory(category: string?): ()
	if guidedUpgradeCategory == category then
		return
	end
	guidedUpgradeCategory = category
	if refreshActiveWindow then
		refreshActiveWindow()
	end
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
	local activeCards: { [string]: ImageLabel }? = nil
	local activeWindowScope: Lifecycle.Lifecycle? = nil
	local pendingUpgrades: { [string]: { expectedLevel: number, expireAt: number } } = {}

	local function SetupBillboard(): ()
		type BillboardEntry = { billboard: BillboardGui, useSceneMounted: boolean }
		local playerGui = player:WaitForChild("PlayerGui") :: PlayerGui
		local setupAnchors: { [BasePart]: BillboardEntry } = {}

		local function SetupBillboardForShop(shopModel: Model, anchor: BasePart): ()
			local existing = setupAnchors[anchor]
			local mountedNode = anchor:FindFirstChild("ShopBillboardGui")
			local useSceneMounted = mountedNode ~= nil and mountedNode:IsA("BillboardGui")
			if existing then
				if existing.useSceneMounted or not useSceneMounted then
					return
				end
				-- 晚到的场景原装标牌到达时，销毁此前回退克隆并接管原装节点
				existing.billboard:Destroy()
				setupAnchors[anchor] = nil
			end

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

			setupAnchors[anchor] = {
				billboard = billboard,
				useSceneMounted = useSceneMounted,
			}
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

		for _, entry in Shop.FindShopEntries() do
			SetupBillboardForShop(entry.model, entry.anchor)
		end

		local district = workspace:FindFirstChild("NeonContractDistrict")
		if district then
			scope:Connect(district.DescendantAdded:Connect(function(inst: Instance): ()
				if IsPersonalShopModel(inst) then
					local anchor = inst:FindFirstChild("InteractionAnchor")
					if anchor and anchor:IsA("BasePart") then
						SetupBillboardForShop(inst :: Model, anchor)
					end
				elseif inst.Name == "InteractionAnchor" and inst:IsA("BasePart") then
					local parent = inst.Parent
					if IsPersonalShopModel(parent) then
						SetupBillboardForShop(parent :: Model, inst)
					end
				elseif inst.Name == "ShopBillboardGui" and inst:IsA("BillboardGui") then
					local anchor = inst.Parent
					local shopModel = if anchor then anchor.Parent else nil
					if anchor and anchor:IsA("BasePart") and anchor.Name == "InteractionAnchor" and IsPersonalShopModel(shopModel) then
						SetupBillboardForShop(shopModel :: Model, anchor)
					end
				end
			end))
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
		NetMsg.FireReportStoreUI(Config.StorePageId.PersonalShop)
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

		local currentTab = if guidedUpgradeCategory and table.find(AbilityCategories, guidedUpgradeCategory) ~= nil
			then abilityPage
			else toolPage
		local cards: {[string]: ImageLabel} = {}
		local buyGuides: {[string]: BuyButtonGuide} = {}
		local brushCards: {[string]: ImageLabel} = {}
		Bind(windowText, panel:FindFirstChild("HeaderFrame") :: ImageLabel, "TitleText", "ShopTitle")
		Bind(windowText, abilityVisual, "TitleText", "ShopAbilities")
		Bind(windowText, toolVisual, "TitleText", "ShopTools")
		Bind(windowText, brushVisual, "TitleText", "ShopBrushes")
		for _, category in GameData.GetPersonalUpgradeOrder() do
			local page = if category == "weapon" or category == "carryTool" then toolPage else abilityPage
			local card = (page:FindFirstChild(category) or (if category == "runeRange" then page:FindFirstChild("moveSpeed") else nil)) :: ImageLabel
			cards[category] = card
			local titleId = Titles[category]
			if titleId then Bind(windowText, card, "TitleText", titleId :: GameTexts.TextId) end
			local ribbon = card:FindFirstChild("EquippedFrame")
			if ribbon then Bind(windowText, ribbon, "TitleText", "ShopEquipped") end
			local buy = card:FindFirstChild("BuyButton") :: ImageButton
			buyGuides[category] = CreateBuyButtonGuide(buy, window.scope)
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
					pendingUpgrades[category] = { expectedLevel = nextLevel, expireAt = os.clock() + 3.0 }
					Net.RequestPersonalUpgrade(category, nextLevel)
				else
					UIManager.ShowFloatingToast({ textId = "ShopNotEnoughCash" })
					UIManager.PlayUpgradeFail({ button = UIManager.GetButtonVisual(buy), scope = window.scope })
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
			local secondary = compare:FindFirstChild("SecondaryText")
			if secondary and secondary:IsA("GuiObject") then
				secondary.Visible = false
			end
			local primaryLabel = compare:FindFirstChild("PrimaryText") :: TextLabel
			primaryLabel.Position = UDim2.new(0, 8, 0, 0)
			primaryLabel.Size = UDim2.new(1, -16, 1, 0)
			primaryLabel.TextYAlignment = Enum.TextYAlignment.Center
			local existingList = compare:FindFirstChild("SubtitleListFrame")
			if existingList then
				existingList:Destroy()
			end
			local standCfg = if spec.itemId ~= nil then Config.PermanentItems[spec.itemId] else nil
			local subtitleLines: { string } = if standCfg then standCfg.standSubtitleLines_t else {}
			if #subtitleLines >= 2 then
				primaryLabel.Visible = false
				local listFrame = Instance.new("Frame")
				listFrame.Name = "SubtitleListFrame"
				listFrame.Position = UDim2.new(0, 12, 0, 4)
				listFrame.Size = UDim2.new(1, -24, 1, -8)
				listFrame.BackgroundTransparency = 1
				listFrame.BorderSizePixel = 0
				listFrame.ZIndex = primaryLabel.ZIndex
				listFrame.Parent = compare
				window.scope:Own(listFrame)

				local layout = Instance.new("UIListLayout")
				layout.FillDirection = Enum.FillDirection.Vertical
				layout.HorizontalAlignment = Enum.HorizontalAlignment.Left
				layout.VerticalAlignment = Enum.VerticalAlignment.Center
				layout.SortOrder = Enum.SortOrder.LayoutOrder
				layout.Padding = UDim.new(0, 2)
				layout.Parent = listFrame

				local rowHeightScale = 1 / #subtitleLines
				local rowTextSize = math.min(primaryLabel.TextSize, 26)
				local strokeTemplate = primaryLabel:FindFirstChildWhichIsA("UIStroke")
				for index, line in subtitleLines do
					local rowFrame = Instance.new("Frame")
					rowFrame.Name = "SubtitleRow_" .. tostring(index)
					rowFrame.Size = UDim2.new(1, 0, rowHeightScale, -2)
					rowFrame.BackgroundTransparency = 1
					rowFrame.BorderSizePixel = 0
					rowFrame.ZIndex = primaryLabel.ZIndex
					rowFrame.LayoutOrder = index
					rowFrame.Parent = listFrame

					local bulletDot = Instance.new("TextLabel")
					bulletDot.Name = "BulletDot"
					bulletDot.AutoLocalize = false
					bulletDot.BackgroundTransparency = 1
					bulletDot.Size = UDim2.new(0, 16, 1, 0)
					bulletDot.Text = "•"
					bulletDot.FontFace = primaryLabel.FontFace
					bulletDot.TextColor3 = primaryLabel.TextColor3
					bulletDot.TextSize = rowTextSize
					bulletDot.TextStrokeColor3 = primaryLabel.TextStrokeColor3
					bulletDot.TextStrokeTransparency = primaryLabel.TextStrokeTransparency
					bulletDot.TextXAlignment = Enum.TextXAlignment.Center
					bulletDot.TextYAlignment = Enum.TextYAlignment.Center
					bulletDot.ZIndex = primaryLabel.ZIndex
					bulletDot.Parent = rowFrame
					if strokeTemplate then
						strokeTemplate:Clone().Parent = bulletDot
					end

					local itemLabel = Instance.new("TextLabel")
					itemLabel.Name = "ItemText"
					itemLabel.AutoLocalize = false
					itemLabel.BackgroundTransparency = 1
					itemLabel.Position = UDim2.new(0, 18, 0, 0)
					itemLabel.Size = UDim2.new(1, -18, 1, 0)
					itemLabel.FontFace = primaryLabel.FontFace
					itemLabel.TextColor3 = primaryLabel.TextColor3
					itemLabel.TextSize = rowTextSize
					itemLabel.TextScaled = false
					itemLabel.TextWrapped = false
					itemLabel.TextTruncate = Enum.TextTruncate.None
					itemLabel.TextStrokeColor3 = primaryLabel.TextStrokeColor3
					itemLabel.TextStrokeTransparency = primaryLabel.TextStrokeTransparency
					itemLabel.TextXAlignment = Enum.TextXAlignment.Left
					itemLabel.TextYAlignment = Enum.TextYAlignment.Center
					itemLabel.ZIndex = primaryLabel.ZIndex
					itemLabel.Parent = rowFrame
					if strokeTemplate then
						strokeTemplate:Clone().Parent = itemLabel
					end

					windowText:BindSource(itemLabel, line)
				end
			elseif #subtitleLines == 1 then
				primaryLabel.Visible = true
				windowText:BindSource(primaryLabel, subtitleLines[1])
			else
				primaryLabel.Visible = true
				windowText:Bind(primaryLabel, { textId = spec.fallbackDescId })
			end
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
			for category, guide in buyGuides do
				local isAbility = table.find(AbilityCategories, category) ~= nil
				local onCurrentTab = if isAbility then currentTab == abilityPage else currentTab == toolPage
				local shouldGuide = onCurrentTab
					and guidedUpgradeCategory == category
					and Rules.IsAffordable(levels, category, coins)
				guide.SetActive(shouldGuide)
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
			refreshActiveWindow = nil
			activeCards = nil
			activeWindowScope = nil
			table.clear(pendingUpgrades)
			UIManager.ClearUpgradeFeedback()
			for _, guide in buyGuides do
				guide.Destroy()
			end
			table.clear(buyGuides)
			windowText:Destroy()
		end
		activeCards = cards
		activeWindowScope = window.scope
		refreshWindow = RefreshWindow
		refreshActiveWindow = RefreshWindow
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
		if prompt.Name ~= "ShopPrompt" then
			return
		end
		local anchor = prompt.Parent
		if not anchor or not anchor:IsA("BasePart") or anchor.Name ~= "InteractionAnchor" then
			return
		end
		local shopModel = anchor.Parent
		local district = workspace:FindFirstChild("NeonContractDistrict")
		if district and shopModel and IsPersonalShopModel(shopModel) and shopModel:IsDescendantOf(district) then
			UIManager.OpenWindow(WindowId)
		end
	end
	local function DidIconChange(category: string, prevLevel: number, newLevel: number): boolean
		if category == "weapon" then
			return Rules.GetWeaponTier(prevLevel).icon ~= Rules.GetWeaponTier(newLevel).icon
		elseif category == "carryTool" then
			return Rules.GetCarryTier(prevLevel).icon ~= Rules.GetCarryTier(newLevel).icon
		end
		return false
	end
	local function OnNotice(notice: Types.Notice): ()
		if notice.kind == "PersonalUpgrades" and notice.personalLevels then
			local prevLevels = levels
			local confirmedFeedback: { { category: string, level: number, maxLevel: number, isMax: boolean, iconChanged: boolean } } = {}
			if ready then
				local now = os.clock()
				-- 重开新局重置时全项不会有等级上升，借此清空单局已读记录
				local hasUpgrade = false
				for category, newLevel in notice.personalLevels do
					local prevLevel = prevLevels[category] or 0
					if newLevel > prevLevel then
						hasUpgrade = true
						local pending = pendingUpgrades[category]
						if pending and now <= pending.expireAt and newLevel >= pending.expectedLevel then
							pendingUpgrades[category] = nil
							local maxLevel = GameData.GetMaxUpgradeLevel(category)
							local isMax = Rules.GetPurchaseCost(notice.personalLevels, category, newLevel + 1) == nil
							table.insert(confirmedFeedback, {
								category = category,
								level = newLevel,
								maxLevel = maxLevel,
								isMax = isMax,
								iconChanged = DidIconChange(category, prevLevel, newLevel),
							})
						end
					end
				end
				if not hasUpgrade then
					table.clear(seenAffordable)
					table.clear(pendingUpgrades)
				end
			end
			levels = notice.personalLevels
			ready = true
			Refresh()
			for _, item in confirmedFeedback do
				local card = if activeCards then activeCards[item.category] else nil
				local buyInst = if card then card:FindFirstChild("BuyButton") else nil
				local iconInst = if card then card:FindFirstChild("IconImage") else nil
				UIManager.PlayUpgradeSuccess({
					tier = if item.isMax then "Max" else "Normal",
					theme = "Coin",
					level = item.level,
					maxLevel = item.maxLevel,
					button = if buyInst and buyInst:IsA("GuiObject") then buyInst else nil,
					focus = if item.iconChanged and iconInst and iconInst:IsA("GuiObject") then iconInst else nil,
					card = card,
					scope = activeWindowScope,
				})
			end
		end
	end

	local registeredCleanups: { () -> () } = {}
	for idx, entry in Shop.FindShopEntries() do
		local promptNode = entry.anchor:FindFirstChild("ShopPrompt")
		local prompt = if promptNode and promptNode:IsA("ProximityPrompt") then promptNode else nil
		local maxDist = if prompt and prompt.MaxActivationDistance > 0 then prompt.MaxActivationDistance else (Config.Player.Interaction.SurfaceRange or 10)
		local cleanup = FirstPersonInteractionController.RegisterTarget({
			id = "PersonalShop_" .. tostring(idx) .. "_" .. entry.model:GetFullName(),
			kind = "Shop",
			targetInstance = entry.model,
			anchorPosition = function(): Vector3
				return entry.anchor.Position
			end,
			maxDistance = maxDist,
			getState = function()
				if not ready or player:GetAttribute("Painting") == true or GuiService.MenuIsOpen then
					return nil
				end
				if not entry.model.Parent or not entry.anchor.Parent then
					return nil
				end
				local action = if prompt and prompt.ActionText ~= "" then prompt.ActionText else "SHOP"
				local obj = if prompt then prompt.ObjectText else ""
				return {
					signature = "PersonalShop:" .. action .. ":" .. obj,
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
				UIManager.OpenWindow(WindowId)
			end,
		})
		table.insert(registeredCleanups, cleanup)
	end

	scope:Connect(ProximityPromptService.PromptTriggered:Connect(OnShopPrompt))
	scope:Connect(player:GetAttributeChangedSignal("Coins"):Connect(Refresh))
	scope:Connect(player:GetAttributeChangedSignal("Painting"):Connect(Refresh))
	scope:Connect(ClientMsg.ConnectLocalPermanentDataChanged(Refresh))
	scope:Connect(Net.ConnectNotify(OnNotice))
	Refresh()

	return function(): ()
		for _, cleanup in registeredCleanups do
			cleanup()
		end
		table.clear(registeredCleanups)
		UIManager.CloseWindow(WindowId)
		stopSprint()
		text:Destroy()
	end
end

return Shop
