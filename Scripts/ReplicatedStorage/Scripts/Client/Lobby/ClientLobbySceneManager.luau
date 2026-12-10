-- 大厅场景客户端独占总控：注册建队弹窗、初始化组队区指示与 LobbyFrame 并订阅组队通知事件
--!strict
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local Shared = ReplicatedStorage.Scripts.Shared
local Net = require(Shared.NetMsg)
local Config = require(Shared.GameConfig)
local GameTexts = require(Shared.GameTexts)
local Lifecycle = require(Shared.LifecycleTool)
local ClientRoot = script.Parent.Parent
local Info = require(ClientRoot.ClientGameInfo)
local UIManager = require(ClientRoot.UIManager)
local LobbyFolder = script.Parent
local ClientLobbyTeamAreaManager = require(LobbyFolder.ClientLobbyTeamAreaManager)
local ClientLobbyDisplayStandController = require(LobbyFolder.ClientLobbyDisplayStandController)
local CreateTeamWindow = require(LobbyFolder.CreateTeamWindow)
local LobbyFrameController = require(LobbyFolder.LobbyFrameController)
local PermanentShopWindow = require(ClientRoot.UIManager.PermanentShopWindow)

local Manager = {}
Manager.__index = Manager

export type Manager = typeof(setmetatable(
	{} :: {
		scope: Lifecycle.Lifecycle,
		teamAreaManager: ClientLobbyTeamAreaManager.Manager?,
		displayStandController: ClientLobbyDisplayStandController.Controller?,
		lobbyFrame: LobbyFrameController.Controller?,
	},
	Manager
))

function Manager.new(): Manager
	return setmetatable({
		scope = Lifecycle.new(),
		teamAreaManager = nil,
		displayStandController = nil,
		lobbyFrame = nil,
	}, Manager)
end

local function RegisterLobbyWindows(): ()
	UIManager.RegisterWindow(Config.WindowId.CreateTeam, {
		frameName = "CreateTeamWindow",
		isModal = true,
		modalContentRegions = { "PanelFrame" },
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

	local displayStands = ClientLobbyDisplayStandController.new()
	self.displayStandController = displayStands
	displayStands:Init()

	self.scope:Connect(Net.ConnectNotifyPlayerAllowTeamCreation(function(teamAreaIndex: number): ()
		Info.SetCreatingTeamIndex(teamAreaIndex)
		if self.teamAreaManager then
			self.teamAreaManager:RefreshAll()
		end
		UIManager.OpenWindow(Config.WindowId.CreateTeam)
	end))

	self.scope:Connect(Net.ConnectNotifyPlayerCancelTeamCreation(function(): ()
		Info.SetCreatingTeamIndex(nil)
		UIManager.CloseWindow(Config.WindowId.CreateTeam)
		if self.teamAreaManager then
			self.teamAreaManager:RefreshAll()
		end
	end))

	self.scope:Connect(Net.ConnectNotifyPlayerJoinedTeam(function(teamAreaIndex: number): ()
		Info.SetCreatingTeamIndex(nil)
		Info.SetJoinedTeamIndex(teamAreaIndex)
		UIManager.CloseWindow(Config.WindowId.CreateTeam)
		if self.teamAreaManager then
			self.teamAreaManager:RefreshAll()
		end
		if self.lobbyFrame then
			self.lobbyFrame:SetJoinedTeam(teamAreaIndex)
		end
	end))

	self.scope:Connect(Net.ConnectNotifyPlayerLeavedTeam(function(isTeleporting: boolean): ()
		Info.SetJoinedTeamIndex(nil)
		if self.lobbyFrame then
			self.lobbyFrame:SetJoinedTeam(nil)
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
end

function Manager.Destroy(self: Manager): ()
	self.scope:Destroy()
	if self.lobbyFrame then
		self.lobbyFrame:Destroy()
		self.lobbyFrame = nil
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
