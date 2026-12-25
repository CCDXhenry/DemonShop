-- 大厅场景客户端独占总控：注册建队弹窗、初始化组队区指示与 LobbyFrame 并订阅组队通知事件
--!strict
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local Shared = ReplicatedStorage.Scripts.Shared
local Net = require(Shared.NetMsg)
local Config = require(Shared.GameConfig)
local GameTexts = require(Shared.GameTexts)
local Lifecycle = require(Shared.LifecycleTool)
local ProfileRules = require(Shared.PlayerProfileRules)
local ClientRoot = script.Parent.Parent
local Info = require(ClientRoot.ClientGameInfo)
local ClientMsg = require(ClientRoot.ClientMsg)
local UIManager = require(ClientRoot.UIManager)
local LobbyFolder = script.Parent
local ClientLobbyTeamAreaManager = require(LobbyFolder.ClientLobbyTeamAreaManager)
local ClientLobbyUpgradeShopController = require(LobbyFolder.ClientLobbyUpgradeShopController)
local ClientLobbyCyberpunkEffects = require(LobbyFolder.ClientLobbyCyberpunkEffects)
local CreateTeamWindow = require(LobbyFolder.CreateTeamWindow)
local ReconnectWindow = require(LobbyFolder.ReconnectWindow)
local LobbyFrameController = require(LobbyFolder.LobbyFrameController)
local PermanentUpgradeWindow = require(LobbyFolder.PermanentUpgradeWindow)
local PermanentDisplayStandController = require(ClientRoot.UIManager.PermanentDisplayStandController)
local PermanentShopWindow = require(ClientRoot.UIManager.PermanentShopWindow)

local Manager = {}
Manager.__index = Manager

export type Manager = typeof(setmetatable(
	{} :: {
		scope: Lifecycle.Lifecycle,
		teamAreaManager: ClientLobbyTeamAreaManager.Manager?,
		displayStandController: PermanentDisplayStandController.Controller?,
		upgradeShopController: ClientLobbyUpgradeShopController.Controller?,
		cyberpunkEffects: ClientLobbyCyberpunkEffects.Controller?,
		lobbyFrame: LobbyFrameController.Controller?,
		lastReconnectDiamondOrigin: Vector2?,
	},
	Manager
))

function Manager.new(): Manager
	return setmetatable({
		scope = Lifecycle.new(),
		teamAreaManager = nil,
		displayStandController = nil,
		upgradeShopController = nil,
		cyberpunkEffects = nil,
		lobbyFrame = nil,
		lastReconnectDiamondOrigin = nil,
	}, Manager)
end

local function RegisterLobbyWindows(): ()
	UIManager.RegisterWindow(Config.WindowId.CreateTeam, {
		frameName = "CreateTeamWindow",
		isModal = true,
		modalContentRegions = { "PanelFrame", "LeaveButton" },
		openAnimation = "Scale",
		newWindow = function(frame: Frame, windowId: string, uiActions)
			return CreateTeamWindow.new(frame, windowId, uiActions)
		end,
	})
	UIManager.RegisterWindow(Config.WindowId.PermanentShop, {
		frameName = "PermanentShopWindow",
		isModal = true,
		modalContentRegions = { "PanelFrame" },
		openAnimation = "Scale",
		newWindow = function(frame: Frame, windowId: string, uiActions, launchParams: any)
			return PermanentShopWindow.new(frame, windowId, uiActions, launchParams)
		end,
	})
	UIManager.RegisterWindow(Config.WindowId.PermanentUpgrade, {
		frameName = "PermanentUpgradeWindow",
		isModal = true,
		modalContentRegions = { "PanelFrame" },
		openAnimation = "Scale",
		newWindow = function(frame: Frame, windowId: string, uiActions)
			return PermanentUpgradeWindow.new(frame, windowId, uiActions)
		end,
	})
	UIManager.RegisterWindow(Config.WindowId.Reconnect, {
		frameName = "ReconnectWindow",
		isModal = true,
		containsModalPoint = function(): boolean
			return true
		end,
		openAnimation = "Scale",
		newWindow = function(frame: Frame, windowId: string, uiActions, initialOffer: any)
			return ReconnectWindow.new(frame, windowId, uiActions, initialOffer)
		end,
	})
end

function Manager.Init(_self: Manager): ()
end

function Manager.Start(self: Manager, gui: ScreenGui): ()
	RegisterLobbyWindows()

	local teamAreaManager = ClientLobbyTeamAreaManager.new()
	self.teamAreaManager = teamAreaManager
	teamAreaManager:Init()

	local lobbyFrame = LobbyFrameController.new()
	self.lobbyFrame = lobbyFrame
	lobbyFrame:Init(gui)

	local displayStands = PermanentDisplayStandController.new()
	self.displayStandController = displayStands
	displayStands:Init()

	local upgradeShop = ClientLobbyUpgradeShopController.new()
	self.upgradeShopController = upgradeShop
	upgradeShop:Init()

	local cyberpunkEffects = ClientLobbyCyberpunkEffects.new()
	self.cyberpunkEffects = cyberpunkEffects
	cyberpunkEffects:Init()

	self.scope:Connect(Net.ConnectNotifyPlayerAllowTeamCreation(function(teamAreaIndex: number): ()
		Info.SetCreatingTeamIndex(teamAreaIndex)
		if self.teamAreaManager then
			self.teamAreaManager:SetLockedArea(teamAreaIndex)
			self.teamAreaManager:RefreshAll()
		end
		UIManager.OpenWindow(Config.WindowId.CreateTeam)
	end))

	self.scope:Connect(Net.ConnectNotifyPlayerCancelTeamCreation(function(): ()
		Info.SetCreatingTeamIndex(nil)
		UIManager.CloseWindow(Config.WindowId.CreateTeam)
		if self.teamAreaManager then
			self.teamAreaManager:SetLockedArea(nil)
			self.teamAreaManager:RefreshAll()
		end
	end))

	self.scope:Connect(Net.ConnectNotifyPlayerJoinedTeam(function(teamAreaIndex: number): ()
		Info.SetCreatingTeamIndex(nil)
		Info.SetJoinedTeamIndex(teamAreaIndex)
		UIManager.CloseWindow(Config.WindowId.CreateTeam)
		UIManager.CloseWindow(Config.WindowId.PermanentUpgrade)
		UIManager.CloseWindow(Config.WindowId.PermanentShop)
		if self.teamAreaManager then
			self.teamAreaManager:SetLockedArea(teamAreaIndex)
			self.teamAreaManager:RefreshAll()
		end
		if self.lobbyFrame then
			self.lobbyFrame:SetJoinedTeam(teamAreaIndex)
		end
	end))

	self.scope:Connect(Net.ConnectNotifyPlayerLeavedTeam(function(isTeleporting: boolean): ()
		Info.SetJoinedTeamIndex(nil)
		if self.teamAreaManager then
			self.teamAreaManager:SetLockedArea(nil)
		end
		if self.lobbyFrame then
			self.lobbyFrame:SetJoinedTeam(nil, isTeleporting)
			if isTeleporting then
				self.lobbyFrame:ShowNotice(GameTexts.Lobby.LobbyTeleporting, 5)
			end
		end
	end))

	self.scope:Connect(Net.ConnectNotifyPlayerTeamJoinFailed(function(reason: number): ()
		if not self.lobbyFrame then
			return
		end
		if reason == Config.TeamJoinFailedReason.TeamFull then
			self.lobbyFrame:ShowNotice(GameTexts.Lobby.LobbyTeamFull)
		elseif reason == Config.TeamJoinFailedReason.NotFriend then
			self.lobbyFrame:ShowNotice(GameTexts.Lobby.LobbyNotFriend)
		end
	end))

	self.scope:Connect(Net.ConnectNotifyReconnectOffer(function(offer: Config.ReconnectOfferPayload): ()
		if UIManager.IsWindowShowing(Config.WindowId.Reconnect) then
			return
		end
		UIManager.CloseWindow(Config.WindowId.CreateTeam)
		UIManager.CloseWindow(Config.WindowId.PermanentUpgrade)
		UIManager.CloseWindow(Config.WindowId.PermanentShop)
		UIManager.OpenWindow(Config.WindowId.Reconnect, offer)
	end))

	ReconnectWindow.SetAbandonSubmittingHandler(function(originAbsolutePos: Vector2?): ()
		self.lastReconnectDiamondOrigin = originAbsolutePos
		if self.lobbyFrame then
			self.lobbyFrame:HoldDiamondDisplay(2.5)
		end
	end)

	self.scope:Connect(Net.ConnectNotifyReconnectResult(function(result: Config.ReconnectResultPayload): ()
		if not self.lobbyFrame then
			return
		end
		if result.action == "Abandon" and result.ok then
			local awarded = if type(result.diamondsAwarded) == "number" then math.floor(result.diamondsAwarded) else 0
			local origin = self.lastReconnectDiamondOrigin
			self.lastReconnectDiamondOrigin = nil
			if awarded > 0 then
				self.lobbyFrame:ShowNotice(GameTexts.Lobby.ReconnectAbandonedClaimedNotice, 4, { tostring(awarded) })
				self.lobbyFrame:PlayDiamondFlyIn(awarded, origin)
			else
				self.lobbyFrame:ShowNotice(GameTexts.Lobby.ReconnectAbandonedNotice)
				self.lobbyFrame:ReleaseDiamondDisplay()
			end
		elseif result.action == "Expire" and result.ok then
			local awarded = if type(result.diamondsAwarded) == "number" then math.floor(result.diamondsAwarded) else 0
			local origin = self.lastReconnectDiamondOrigin
			self.lastReconnectDiamondOrigin = nil
			if awarded > 0 then
				self.lobbyFrame:ShowNotice(GameTexts.Lobby.ReconnectExpiredClaimedNotice, 4, { tostring(awarded) })
				self.lobbyFrame:PlayDiamondFlyIn(awarded, origin)
			else
				self.lobbyFrame:ShowNotice(GameTexts.Lobby.ReconnectExpiredNotice)
				self.lobbyFrame:ReleaseDiamondDisplay()
			end
		elseif result.action == "Accept" and result.ok then
			self.lobbyFrame:ShowNotice(GameTexts.Lobby.ReconnectJoining, 5)
		end
	end))

	local localPlayer = Players.LocalPlayer
	if localPlayer then
		local function TryAutoOpenPermanentUpgrade(): ()
			if localPlayer:GetAttribute(Config.Reconnect.PendingCheckAttributeName) == true then
				return
			end
			if UIManager.IsWindowShowing(Config.WindowId.Reconnect) then
				return
			end
			if localPlayer:GetAttribute(Config.DiamondTuning.AutoOpenAttributeName) ~= true then
				return
			end
			local diamondData = Info.GetDiamondData()
			local eligible = ProfileRules.HasAffordableUpgrade(diamondData)
				or (diamondData.diamonds > 0 and not ProfileRules.HasAnyPermanentUpgrade(diamondData))
			if eligible then
				localPlayer:SetAttribute(Config.DiamondTuning.AutoOpenAttributeName, false)
				task.defer(function(): ()
					if not UIManager.IsWindowShowing(Config.WindowId.PermanentUpgrade) then
						UIManager.OpenWindow(Config.WindowId.PermanentUpgrade)
					end
				end)
			end
		end
		TryAutoOpenPermanentUpgrade()
		self.scope:Connect(localPlayer:GetAttributeChangedSignal(Config.DiamondTuning.AutoOpenAttributeName):Connect(TryAutoOpenPermanentUpgrade))
		self.scope:Connect(ClientMsg.ConnectLocalDiamondDataChanged(TryAutoOpenPermanentUpgrade))
	end
end

function Manager.Destroy(self: Manager): ()
	ReconnectWindow.SetAbandonSubmittingHandler(nil)
	self.lastReconnectDiamondOrigin = nil
	self.scope:Destroy()
	if self.lobbyFrame then
		self.lobbyFrame:Destroy()
		self.lobbyFrame = nil
	end
	if self.cyberpunkEffects then
		self.cyberpunkEffects:Destroy()
		self.cyberpunkEffects = nil
	end
	if self.upgradeShopController then
		self.upgradeShopController:Destroy()
		self.upgradeShopController = nil
	end
	if self.displayStandController then
		self.displayStandController:Destroy()
		self.displayStandController = nil
	end
	if self.teamAreaManager then
		self.teamAreaManager:Destroy()
		self.teamAreaManager = nil
	end
end

return Manager
