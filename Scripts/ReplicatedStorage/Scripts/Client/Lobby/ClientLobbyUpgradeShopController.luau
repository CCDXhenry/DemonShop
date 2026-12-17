-- 大厅局外成长商店控制器：挂载 Workspace.PersonalShop 3D 标牌、同步可升级状态徽章并响应按 E 打开永久升级弹窗
--!strict
local GuiService = game:GetService("GuiService")
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local TranslationTool = require(ReplicatedStorage.Core.Scripts.Client.TranslationTool)
local Shared = ReplicatedStorage.Scripts.Shared
local Config = require(Shared.GameConfig)
local GameTexts = require(Shared.GameTexts)
local Lifecycle = require(Shared.LifecycleTool)
local ProfileRules = require(Shared.PlayerProfileRules)

local Client = script.Parent.Parent
local ClientGameInfo = require(Client.ClientGameInfo)
local ClientMsg = require(Client.ClientMsg)
local UIManager = require(Client.UIManager)

local THEME_ACCENT = Color3.fromRGB(116, 224, 255)
local THEME_TITLE_GRADIENT = ColorSequence.new(Color3.new(1, 1, 1), Color3.fromRGB(156, 232, 255))
local TOP_MARGIN_STUDS = 1.2

local Controller = {}
Controller.__index = Controller

export type Controller = typeof(setmetatable({} :: {
	scope: Lifecycle.Lifecycle?,
	statusBadge: Frame?,
}, Controller))

local function RefreshUpgradeBadge(self: Controller): ()
	local badge = self.statusBadge
	if not badge then
		return
	end
	local diamondData = ClientGameInfo.GetDiamondData()
	local localPlayer = Players.LocalPlayer
	local attrDiamonds = if localPlayer then localPlayer:GetAttribute("Diamonds") else nil
	local effectiveData: Config.DiamondSaveData = if type(attrDiamonds) == "number"
		then {
			diamonds = attrDiamonds,
			firstSettlementClaimed = diamondData.firstSettlementClaimed,
			upgrades = diamondData.upgrades,
			settledRoundIds = diamondData.settledRoundIds,
			processedUpgradeRequestIds = diamondData.processedUpgradeRequestIds,
			pendingRewards = diamondData.pendingRewards,
		}
		else diamondData
	badge.Visible = ProfileRules.HasAffordableUpgrade(effectiveData)
end

function Controller.new(): Controller
	return setmetatable({
		scope = nil,
		statusBadge = nil,
	}, Controller)
end

function Controller.Init(self: Controller): ()
	if self.scope then
		return
	end
	local scope = Lifecycle.new()
	self.scope = scope

	local localPlayer = Players.LocalPlayer
	if not localPlayer then
		return
	end
	local playerGui = localPlayer:WaitForChild("PlayerGui") :: PlayerGui

	local shopModel = workspace:WaitForChild("PersonalShop", 10)
	if not shopModel or not shopModel:IsA("Model") then
		warn("[ClientLobbyUpgradeShopController] Workspace.PersonalShop not found")
		return
	end

	local anchorInst = shopModel:WaitForChild("InteractionAnchor", 10)
	if not anchorInst or not anchorInst:IsA("BasePart") then
		warn("[ClientLobbyUpgradeShopController] Workspace.PersonalShop.InteractionAnchor not found")
		return
	end
	local anchor: BasePart = anchorInst

	local uiFolder = ReplicatedStorage:WaitForChild("UI")
	local templateNode = uiFolder:WaitForChild("ShopBillboardGui")
	if not templateNode or not templateNode:IsA("BillboardGui") then
		warn("[ClientLobbyUpgradeShopController] ReplicatedStorage.UI.ShopBillboardGui not found")
		return
	end

	local billboard = templateNode:Clone()
	billboard.Name = "LobbyUpgradeShopBillboard"
	billboard.Adornee = anchor
	local cf, size = shopModel:GetBoundingBox()
	billboard.StudsOffset = Vector3.zero
	billboard.StudsOffsetWorldSpace = Vector3.new(
		cf.Position.X - anchor.Position.X,
		(cf.Position.Y + size.Y * 0.5) - anchor.Position.Y + TOP_MARGIN_STUDS,
		cf.Position.Z - anchor.Position.Z
	)
	billboard.Enabled = true
	billboard.Parent = playerGui
	scope:Own(billboard)

	local cardFrame = billboard:FindFirstChild("CardFrame")
	if cardFrame and cardFrame:IsA("Frame") then
		local cardStroke = cardFrame:FindFirstChild("CardStroke")
		if cardStroke and cardStroke:IsA("UIStroke") then
			cardStroke.Color = THEME_ACCENT
		end
		local accentBar = cardFrame:FindFirstChild("AccentBar")
		if accentBar and accentBar:IsA("Frame") then
			accentBar.BackgroundColor3 = THEME_ACCENT
		end

		local textContainer = cardFrame:FindFirstChild("TextContainer")
		if textContainer then
			local titleLabel = textContainer:FindFirstChild("TitleText")
			if titleLabel and titleLabel:IsA("TextLabel") then
				local titleGradient = titleLabel:FindFirstChild("TitleGradient")
				if titleGradient and titleGradient:IsA("UIGradient") then
					titleGradient.Color = THEME_TITLE_GRADIENT
				end
				TranslationTool.CustomAutoLocalizeTextLabel(
					titleLabel,
					GameTexts.DiamondUpgrade.PermUpgradeTitle.source,
					GameTexts.DiamondUpgrade.PermUpgradeTitle.key
				)
			end
			local subtitleLabel = textContainer:FindFirstChild("SubtitleText")
			if subtitleLabel and subtitleLabel:IsA("TextLabel") then
				TranslationTool.CustomAutoLocalizeTextLabel(
					subtitleLabel,
					GameTexts.DiamondUpgrade.PermUpgradeBillboardSubtitle.source,
					GameTexts.DiamondUpgrade.PermUpgradeBillboardSubtitle.key
				)
			end
		end

		local statusBadge = cardFrame:FindFirstChild("StatusBadge")
		if statusBadge and statusBadge:IsA("Frame") then
			self.statusBadge = statusBadge
			local badgeText = statusBadge:FindFirstChild("BadgeText")
			if badgeText and badgeText:IsA("TextLabel") then
				TranslationTool.CustomAutoLocalizeTextLabel(
					badgeText,
					GameTexts.PersonalShop.ShopBillboardUpgradeAvailable.source,
					GameTexts.PersonalShop.ShopBillboardUpgradeAvailable.key
				)
			end
		end
	end

	local promptInst = anchor:FindFirstChild("ShopPrompt")
	if promptInst and promptInst:IsA("ProximityPrompt") then
		promptInst.AutoLocalize = false
		TranslationTool.CustomAutoLocalizeProximityPrompt(
			promptInst,
			GameTexts.DiamondUpgrade.PermUpgradePromptAction.source,
			GameTexts.DiamondUpgrade.PermUpgradePromptAction.key,
			nil,
			GameTexts.DiamondUpgrade.PermUpgradeTitle.source,
			GameTexts.DiamondUpgrade.PermUpgradeTitle.key
		)
		scope:Connect(promptInst.Triggered:Connect(function(triggeringPlayer: Player): ()
			if triggeringPlayer ~= localPlayer or GuiService.MenuIsOpen then
				return
			end
			if not UIManager.IsWindowShowing(Config.WindowId.PermanentUpgrade) then
				UIManager.OpenWindow(Config.WindowId.PermanentUpgrade)
			end
		end))
	else
		warn("[ClientLobbyUpgradeShopController] ShopPrompt not found on InteractionAnchor")
	end

	scope:Connect(ClientMsg.ConnectLocalPlayerInfoInit(function(): ()
		RefreshUpgradeBadge(self)
	end))
	scope:Connect(ClientMsg.ConnectLocalDiamondDataChanged(function(): ()
		RefreshUpgradeBadge(self)
	end))
	scope:Connect(localPlayer:GetAttributeChangedSignal("Diamonds"):Connect(function(): ()
		RefreshUpgradeBadge(self)
	end))

	RefreshUpgradeBadge(self)
end

function Controller.Destroy(self: Controller): ()
	if self.scope then
		self.scope:Destroy()
		self.scope = nil
	end
	self.statusBadge = nil
end

return Controller
