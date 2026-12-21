-- 大厅局外成长商店控制器：挂载 Workspace.PersonalShop 3D 标牌并响应按 E 打开永久升级弹窗
--!strict
local GuiService = game:GetService("GuiService")
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local TranslationTool = require(ReplicatedStorage.Core.Scripts.Client.TranslationTool)
local Shared = ReplicatedStorage.Scripts.Shared
local Config = require(Shared.GameConfig)
local GameTexts = require(Shared.GameTexts)
local Lifecycle = require(Shared.LifecycleTool)

local Client = script.Parent.Parent
local UIManager = require(Client.UIManager)

local THEME_ACCENT = Color3.fromRGB(116, 224, 255)
local THEME_TITLE_GRADIENT = ColorSequence.new(Color3.new(1, 1, 1), Color3.fromRGB(156, 232, 255))
local TOP_MARGIN_STUDS = 1.2

local Controller = {}
Controller.__index = Controller

export type Controller = typeof(setmetatable({} :: {
	scope: Lifecycle.Lifecycle?,
}, Controller))

function Controller.new(): Controller
	return setmetatable({
		scope = nil,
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
	scope:Spawn(function(): ()
		local playerGuiInst = localPlayer:WaitForChild("PlayerGui", 10)
		if self.scope ~= scope then
			return
		end
		if not playerGuiInst or not playerGuiInst:IsA("PlayerGui") then
			warn("[ClientLobbyUpgradeShopController] PlayerGui not found after 10s timeout")
			return
		end
		local playerGui: PlayerGui = playerGuiInst

		local shopModel = workspace:WaitForChild("PersonalShop", 10)
		if self.scope ~= scope then
			return
		end
		if not shopModel or not shopModel:IsA("Model") then
			warn("[ClientLobbyUpgradeShopController] Workspace.PersonalShop not found")
			return
		end

		local anchorInst = shopModel:WaitForChild("InteractionAnchor", 10)
		if self.scope ~= scope then
			return
		end
		if not anchorInst or not anchorInst:IsA("BasePart") then
			warn("[ClientLobbyUpgradeShopController] Workspace.PersonalShop.InteractionAnchor not found")
			return
		end
		local anchor: BasePart = anchorInst

		local mountedNode = anchor:FindFirstChild("ShopBillboardGui")
		local billboard: BillboardGui
		local useSceneMounted = mountedNode ~= nil and mountedNode:IsA("BillboardGui")
		if mountedNode and mountedNode:IsA("BillboardGui") then
			-- 优先接管场景已挂载标牌，保留 Edit 调整的几何与视觉样式，仅移入 PlayerGui 实现客户端隔离
			billboard = mountedNode
		else
			local uiFolder = ReplicatedStorage:WaitForChild("UI", 10)
			if self.scope ~= scope then
				return
			end
			if not uiFolder then
				warn("[ClientLobbyUpgradeShopController] ReplicatedStorage.UI not found after 10s timeout")
				return
			end
			local templateNode = uiFolder:WaitForChild("ShopBillboardGui", 10)
			if self.scope ~= scope then
				return
			end
			if not templateNode or not templateNode:IsA("BillboardGui") then
				warn("[ClientLobbyUpgradeShopController] ReplicatedStorage.UI.ShopBillboardGui not found")
				return
			end
			billboard = templateNode:Clone()
			local cf, size = shopModel:GetBoundingBox()
			billboard.StudsOffset = Vector3.zero
			billboard.StudsOffsetWorldSpace = Vector3.new(
				cf.Position.X - anchor.Position.X,
				(cf.Position.Y + size.Y * 0.5) - anchor.Position.Y + TOP_MARGIN_STUDS,
				cf.Position.Z - anchor.Position.Z
			)
		end

		billboard.Name = "LobbyUpgradeShopBillboard"
		billboard.Adornee = anchor
		billboard.Enabled = true
		billboard.Parent = playerGui
		scope:Own(billboard)

		local cardFrame = billboard:FindFirstChild("CardFrame")
		if cardFrame and cardFrame:IsA("Frame") then
			if not useSceneMounted then
				local cardStroke = cardFrame:FindFirstChild("CardStroke")
				if cardStroke and cardStroke:IsA("UIStroke") then
					cardStroke.Color = THEME_ACCENT
				end
				local accentBar = cardFrame:FindFirstChild("AccentBar")
				if accentBar and accentBar:IsA("Frame") then
					accentBar.BackgroundColor3 = THEME_ACCENT
				end
			end

			local textContainer = cardFrame:FindFirstChild("TextContainer")
			if textContainer then
				local titleLabel = textContainer:FindFirstChild("TitleText")
				if titleLabel and titleLabel:IsA("TextLabel") then
					if not useSceneMounted then
						local titleGradient = titleLabel:FindFirstChild("TitleGradient")
						if titleGradient and titleGradient:IsA("UIGradient") then
							titleGradient.Color = THEME_TITLE_GRADIENT
						end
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
	end)
end

function Controller.Destroy(self: Controller): ()
	if self.scope then
		self.scope:Destroy()
		self.scope = nil
	end
end

return Controller
