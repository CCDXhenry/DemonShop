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
local ReconnectRules = require(Shared.ReconnectRules)
local ServerReconnectStore = require(script.Parent.ServerReconnectStore)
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
		matchId: string?,
		roundId: string?,
		accessCode: string?,
		rebuilding: boolean,
		returningToLobbyUsers: { [number]: boolean },
		personalDefeatedUsers: { [number]: boolean },
		reconnectingJoinUsers: { [number]: boolean },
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
		matchId = nil,
		roundId = nil,
		accessCode = nil,
		rebuilding = false,
		returningToLobbyUsers = {},
		personalDefeatedUsers = {},
		reconnectingJoinUsers = {},
	}, Manager)
end

local function ReadTeleportData(player: Player): { [string]: unknown }?
	if RunService:IsStudio() then
		return nil
	end
	local ok, joinData = pcall(function(): any
		return player:GetJoinData()
	end)
	if not ok or type(joinData) ~= "table" then
		return nil
	end
	local teleportData = (joinData :: { TeleportData: unknown }).TeleportData
	return if type(teleportData) == "table" then teleportData :: { [string]: unknown } else nil
end

local function ResolveJoinStartPlayerCount(self: Manager, player: Player): ()
	if self.startPlayerCountResolved then
		return
	end
	self.startPlayerCountResolved = true
	local resolvedCount = Config.MatchStart.StudioDefaultPlayerCount
	local teleportData = ReadTeleportData(player)
	if teleportData then
		local rawCount = teleportData.startPlayerCount
		if type(rawCount) == "number" and rawCount == rawCount and rawCount % 1 == 0 and rawCount >= 1 then
			resolvedCount = math.clamp(rawCount, 1, Config.LobbyTeam.PlayerCountLimit)
		end
	end
	Info.SetStartPlayerCount(resolvedCount)
	workspace:SetAttribute("ExpectedStartPlayerCount", Info.GetStartPlayerCount())
end

local function TriggerMilestoneSync(self: Manager): ()
	local activeMatchId = self.matchId
	if not activeMatchId or self.processing:IsMatchSettled() or self.host.IsClosing() then
		return
	end
	local record = self.processing:ExportMatchRecord(os.time(), false)
	self.scope:Spawn(function(): ()
		ServerReconnectStore.UpsertMatch(activeMatchId, record, false)
	end)
end

function Manager.Init(self: Manager): ()
	self.quickCommand:Init()
	local finishConn = OpeningNet.ConnectFinishOpening(OpeningGuard.Finish)
	if finishConn then
		self.scope:Connect(finishConn)
	end
	self.processing:Init()
	self.processing:SetReconnectCallbacks({
		onMilestoneChanged = function(): ()
			TriggerMilestoneSync(self)
		end,
		onMatchSettled = function(): ()
			local settledMatchId = self.matchId
			self.matchId = nil
			self.roundId = nil
			self.accessCode = nil
			self.processing:ClearAllDisconnectedSnapshots()
			for _, onlinePlayer in Players:GetPlayers() do
				if Info.IsActive(onlinePlayer) then
					Info.ClearReconnectData(onlinePlayer)
				end
			end
			if settledMatchId then
				self.scope:Spawn(function(): ()
					ServerReconnectStore.RemoveMatch(settledMatchId)
				end)
			end
		end,
		onPersonalDefeat = function(player: Player): ()
			self.personalDefeatedUsers[player.UserId] = true
			if Info.IsActive(player) then
				Info.ClearReconnectData(player)
				self.scope:Spawn(function(): ()
					self.host.SavePlayer(player)
				end)
			end
		end,
		onRoundReset = function(): ()
			-- 同服结算重开不建重连记录，避免与已删除的旧 matchId 冲突
			self.matchId = nil
			self.roundId = nil
			self.accessCode = nil
			self.processing:ClearAllDisconnectedSnapshots()
			table.clear(self.personalDefeatedUsers)
		end,
	})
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
	self.matchId = nil
	self.roundId = nil
	self.accessCode = nil
	self.rebuilding = false
	table.clear(self.returningToLobbyUsers)
	table.clear(self.personalDefeatedUsers)
	table.clear(self.reconnectingJoinUsers)
	workspace:SetAttribute(Config.GameAttribute.GamePlayState, Config.GamePlayState.WaitingForPlayers)
	workspace:SetAttribute("ExpectedStartPlayerCount", Info.GetStartPlayerCount())
	self.scope:Connect(NetMsg.ConnectRequestReturnToLobby(function(player: Player): ()
		self:ReturnPlayerToLobby(player)
	end))
end

function Manager.OnCharacterNormalized(self: Manager, player: Player, character: Model): ()
	self.processing:OnCharacterNormalized(player, character)
end

function Manager.ReturnPlayerToLobby(self: Manager, player: Player): ()
	if self.host.IsClosing() or not Info.IsActive(player) or self.host.IsPlayerRemoving(player) then
		return
	end
	if TeleportTool.IsPlayerTeleporting(player.UserId) then
		return
	end
	self.scope:Spawn(function(): ()
		self.returningToLobbyUsers[player.UserId] = true
		Info.ClearReconnectData(player)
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
	local teleportData = ReadTeleportData(player)
	if teleportData then
		local rawMatchId = teleportData.matchId
		local rawRoundId = teleportData.roundId
		local rawAccessCode = teleportData.accessCode
		if
			self.matchId == nil
			and type(rawMatchId) == "string"
			and #rawMatchId > 0
			and type(rawRoundId) == "string"
			and #rawRoundId > 0
			and type(rawAccessCode) == "string"
			and #rawAccessCode > 0
		then
			self.matchId = rawMatchId
			self.roundId = rawRoundId
			self.accessCode = rawAccessCode
			self.processing:SetRoundKey(rawRoundId)
		end
		if teleportData.isReconnect == true then
			self.reconnectingJoinUsers[player.UserId] = true
			player:SetAttribute("OpeningActive", false)
		end
	end
end

function Manager.AddPlayer(self: Manager, player: Player): ()
	local uid = player.UserId
	local savedReconnect = Info.GetReconnectData(player)
	local isReconnect = self.reconnectingJoinUsers[uid] == true
		or (self.matchStarted and self.matchId ~= nil and savedReconnect ~= nil and savedReconnect.matchId == self.matchId)

	if isReconnect then
		self.reconnectingJoinUsers[uid] = nil
		player:SetAttribute("OpeningActive", false)
		local snap = self.processing:TakeDisconnectedSnapshot(uid) or savedReconnect

		-- 并发毫秒级会师：等待首位重连者完成重建
		while self.rebuilding do
			task.wait(0.05)
		end

		if not self.matchStarted and snap ~= nil then
			self.rebuilding = true
			self.matchId = snap.matchId
			self.roundId = snap.roundId
			self.accessCode = snap.accessCode
			self.processing:SetRoundKey(snap.roundId)
			local lookupOk, record = ServerReconnectStore.GetMatch(snap.matchId)
			if lookupOk and record ~= nil then
				self.processing:RestoreMatchRecord(record, snap.roundId)
			else
				warn("[ServerGameSceneManager] Rebuild fallback to fresh clock; matchId =", snap.matchId, "ok =", lookupOk)
				self.processing:StartMatchClock()
			end
			self.matchStarted = true
			self.rebuilding = false
			workspace:SetAttribute(Config.GameAttribute.GamePlayState, Config.GamePlayState.Playing)
		end

		if snap then
			self.processing:SetPendingReconnectApply(uid, snap)
		end
		self.processing:AddPlayer(player)
		self.quickCommand:AddPlayer(player)
		if ReconnectRules.ShouldForcePersonalDefeatOnReconnect(snap) then
			self.processing:ForcePersonalDefeat(player)
		end
		return
	end

	if OpeningNet.IsAvailable() then
		OpeningGuard.Begin(player)
	end
	self.processing:AddPlayer(player)
	self.quickCommand:AddPlayer(player)
end

function Manager.PrepareRemovePlayer(self: Manager, player: Player): ()
	local uid = player.UserId
	local isVoluntary = self.returningToLobbyUsers[uid] == true
	local isDefeated = self.personalDefeatedUsers[uid] == true or self.processing:IsPlayerPersonalDefeated(player)
	local isSettled = self.processing:IsMatchSettled()
	if isVoluntary or isDefeated or isSettled then
		Info.ClearReconnectData(player)
		if not isSettled and isVoluntary and self.processing and (self.processing :: any).PrepareReturnToLobby then
			self.processing:PrepareReturnToLobby(player)
		end
		return
	end

	local activeMatchId, activeRoundId, activeAccessCode = self.matchId, self.roundId, self.accessCode
	if activeMatchId and activeRoundId and activeAccessCode then
		-- 必须在 Info.Freeze(player) 之前采集个人快照（含药水）并将肩扛 NPC 归入 Pool，暂缓提前离场钻结算
		self.processing:MarkSkipEarlyLeave(player, true)
		local snap = self.processing:CollectAndStashPlayerForDisconnect(
			player,
			activeMatchId,
			activeRoundId,
			activeAccessCode,
			os.time()
		)
		if snap then
			Info.SetReconnectData(player, snap)
			self.processing:CacheDisconnectedSnapshot(uid, snap)
		end
	elseif self.processing and (self.processing :: any).PrepareReturnToLobby then
		self.processing:PrepareReturnToLobby(player)
	end
end

function Manager.OnServerClosing(self: Manager, deadline: number): ()
	local activeMatchId = self.matchId
	if not activeMatchId or self.processing:IsMatchSettled() or os.clock() >= deadline - 0.5 then
		return
	end
	local record = self.processing:ExportMatchRecord(os.time(), true)
	local ok, err = ServerReconnectStore.UpsertMatch(activeMatchId, record, true)
	if not ok then
		warn("[ServerGameSceneManager] OnServerClosing UpsertMatch failed:", activeMatchId, err)
	end
end

function Manager.RemovePlayer(self: Manager, player: Player): ()
	local uid = player.UserId
	self.returningToLobbyUsers[uid] = nil
	self.personalDefeatedUsers[uid] = nil
	self.reconnectingJoinUsers[uid] = nil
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
