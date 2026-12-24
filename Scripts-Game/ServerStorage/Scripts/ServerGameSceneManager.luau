-- 游戏场景服务端独占总控：装配局内加工玩法、快捷调试、等待队友开局门禁与返回大厅传送
--!strict
local Players = game:GetService("Players")
local RunService = game:GetService("RunService")
local ServerStorage = game:GetService("ServerStorage")
local Shared = game:GetService("ReplicatedStorage").Scripts.Shared
local Lifecycle = require(Shared.LifecycleTool)
local Config = require(Shared.GameConfig)
local NetMsg = require(Shared.NetMsg)
local OpeningNet = require(Shared.OpeningNet)
local LobbyTeamRules = require(Shared.LobbyTeamRules)
local TeleportTool = require(ServerStorage.Core.Scripts.TeleportTool)
local Info = require(script.Parent.ServerGameInfo)
local Analytics = require(script.Parent.AnalyticsTool)
local Processing = require(script.Parent.ProcessingManager)
local QuickCommand = require(script.Parent.QuickCommandService)
local OpeningGuard = require(script.Parent.OpeningGuard)

export type ServerSceneHost = {
	IsClosing: () -> boolean,
	IsPlayerRemoving: (player: Player) -> boolean,
	CountReadyPlayers: () -> number,
	SavePlayer: (player: Player) -> (),
}

local Manager = {}
Manager.__index = Manager

export type Manager = typeof(setmetatable(
	{} :: {
		host: ServerSceneHost,
		scope: Lifecycle.Lifecycle,
		processing: Processing.Manager,
		quickCommand: QuickCommand.Service,
		matchStarted: boolean,
		matchStartWaitElapsed: number,
		hasAnyPlayerJoined: boolean,
		startPlayerCountResolved: boolean,
	},
	Manager
))

function Manager.new(host: ServerSceneHost): Manager
	return setmetatable({
		host = host,
		scope = Lifecycle.new(),
		processing = Processing.new(),
		quickCommand = QuickCommand.new(),
		matchStarted = false,
		matchStartWaitElapsed = 0,
		hasAnyPlayerJoined = false,
		startPlayerCountResolved = false,
	}, Manager)
end

local function ResolveJoinStartPlayerCount(self: Manager, player: Player): ()
	if self.startPlayerCountResolved then
		return
	end
	self.startPlayerCountResolved = true
	local resolvedCount = Config.MatchStart.StudioDefaultPlayerCount
	if not RunService:IsStudio() then
		local joinData = player:GetJoinData()
		local teleportData = if type(joinData) == "table" then (joinData :: { TeleportData: unknown }).TeleportData else nil
		if type(teleportData) == "table" then
			local rawCount = (teleportData :: { startPlayerCount: unknown }).startPlayerCount
			if type(rawCount) == "number" and rawCount == rawCount and rawCount % 1 == 0 and rawCount >= 1 then
				resolvedCount = math.clamp(rawCount, 1, Config.LobbyTeam.PlayerCountLimit)
			end
		end
	end
	Info.SetStartPlayerCount(resolvedCount)
	workspace:SetAttribute("ExpectedStartPlayerCount", Info.GetStartPlayerCount())
end

function Manager.Init(self: Manager): ()
	self.quickCommand:Init()
	local finishConn = OpeningNet.ConnectFinishOpening(OpeningGuard.Finish)
	if finishConn then
		self.scope:Connect(finishConn)
	end
	self.processing:Init()
	Analytics.SetGameContextProvider(function(): (string?, number?)
		return self.processing:GetCurrentRoundKey(), self.processing:GetCurrentWaveId()
	end)
	self.processing:SetReturnToLobbyHandler(function(targetPlayer: Player): ()
		self:ReturnPlayerToLobby(targetPlayer)
	end)
	self.matchStarted = false
	self.matchStartWaitElapsed = 0
	self.hasAnyPlayerJoined = false
	self.startPlayerCountResolved = false
	workspace:SetAttribute(Config.GameAttribute.GamePlayState, Config.GamePlayState.WaitingForPlayers)
	workspace:SetAttribute("ExpectedStartPlayerCount", Info.GetStartPlayerCount())
	self.scope:Connect(NetMsg.ConnectRequestReturnToLobby(function(player: Player): ()
		self:ReturnPlayerToLobby(player)
	end))
end

function Manager.ReturnPlayerToLobby(self: Manager, player: Player): ()
	if self.host.IsClosing() or not Info.IsActive(player) or self.host.IsPlayerRemoving(player) then
		return
	end
	if TeleportTool.IsPlayerTeleporting(player.UserId) then
		return
	end
	self.scope:Spawn(function(): ()
		self.processing:PrepareReturnToLobby(player)
		self.host.SavePlayer(player)
		if not player.Parent or self.host.IsClosing() then
			return
		end
		if RunService:IsStudio() then
			warn("[ServerGameSceneManager] Studio mode skipped return-to-lobby teleport; targetLobbyPlaceId =", Config.LobbyPlaceId)
			self.processing:OnPlayerReturningToLobby(player)
			return
		end
		if Config.LobbyPlaceId <= 0 then
			warn("[ServerGameSceneManager] LobbyPlaceId is not configured")
			return
		end
		local options = Instance.new("TeleportOptions")
		options:SetTeleportData({
			[Config.DiamondTuning.TeleportAutoOpenKey] = true,
		})
		local ok, err = pcall(function(): (boolean, any)
			return TeleportTool.SafeTeleport(Config.LobbyPlaceId, { player }, options)
		end)
		options:Destroy()
		if not ok then
			warn("[ServerGameSceneManager] Return to lobby teleport failed:", err)
		end
	end)
end

function Manager.OnPlayerJoinStart(self: Manager, player: Player): ()
	self.hasAnyPlayerJoined = true
	ResolveJoinStartPlayerCount(self, player)
end

function Manager.AddPlayer(self: Manager, player: Player): ()
	if OpeningNet.IsAvailable() then
		OpeningGuard.Begin(player)
	end
	self.processing:AddPlayer(player)
	self.quickCommand:AddPlayer(player)
end

function Manager.PrepareRemovePlayer(self: Manager, player: Player): ()
	if self.processing and (self.processing :: any).PrepareReturnToLobby then
		self.processing:PrepareReturnToLobby(player)
	end
end

function Manager.RemovePlayer(self: Manager, player: Player): ()
	OpeningGuard.Finish(player)
	self.processing:RemovePlayer(player)
end

function Manager.OnSessionExpired(self: Manager, player: Player): ()
	OpeningGuard.Finish(player)
	self.processing:RemovePlayer(player)
end

function Manager.Update(self: Manager, seconds: number): ()
	if not self.matchStarted and self.hasAnyPlayerJoined then
		self.matchStartWaitElapsed += seconds
		local onlineCount = #Players:GetPlayers()
		local readyCount = self.host.CountReadyPlayers()
		if LobbyTeamRules.ShouldStartMatch(onlineCount, readyCount, Info.GetStartPlayerCount(), self.matchStartWaitElapsed, Config.MatchStart.WaitTimeout) then
			self.matchStarted = true
			workspace:SetAttribute(Config.GameAttribute.GamePlayState, Config.GamePlayState.Playing)
			self.processing:StartMatchClock()
		end
	end
end

function Manager.Destroy(self: Manager): ()
	Analytics.SetGameContextProvider(nil)
	self.processing:Destroy()
	self.quickCommand:Destroy()
	self.scope:Destroy()
end

return Manager
