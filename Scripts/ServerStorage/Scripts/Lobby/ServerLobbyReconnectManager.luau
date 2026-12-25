-- 大厅断线重连服务端管理器：进场异步查表、pendingReconnectCheck 竞态锁、兜底重试态、原码回连传送与放弃/过期补发提前离场钻
--!strict
local RunService = game:GetService("RunService")
local ServerStorage = game:GetService("ServerStorage")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Shared = ReplicatedStorage.Scripts.Shared
local Config = require(Shared.GameConfig)
local NetMsg = require(Shared.NetMsg)
local LifecycleTool = require(Shared.LifecycleTool)
local ReconnectRules = require(Shared.ReconnectRules)
local PlayerProfileRules = require(Shared.PlayerProfileRules)
local TeleportTool = require(ServerStorage.Core.Scripts.TeleportTool)
local Info = require(script.Parent.Parent.ServerGameInfo)
local ServerReconnectStore = require(script.Parent.Parent.ServerReconnectStore)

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
		scope: LifecycleTool.Lifecycle?,
		pendingCheckUserIds: { [number]: boolean },
		activeOffers: { [number]: Config.ReconnectOfferPayload },
		inFlightActions: { [number]: boolean },
		mockPlayers: { [number]: Config.ReconnectSaveData },
	},
	Manager
))

local function SetPendingCheckAttribute(player: Player, locked: boolean): ()
	if player.Parent then
		player:SetAttribute(Config.Reconnect.PendingCheckAttributeName, locked)
	end
end

local function ClearPlayerMemoryState(self: Manager, player: Player): ()
	local uid = player.UserId
	self.pendingCheckUserIds[uid] = nil
	self.activeOffers[uid] = nil
	self.inFlightActions[uid] = nil
	self.mockPlayers[uid] = nil
	SetPendingCheckAttribute(player, false)
end

local function SettleEarlyLeaveAndClear(self: Manager, player: Player, data: Config.ReconnectSaveData): number
	local awarded = 0
	if Info.IsActive(player) then
		local survivedNights = ReconnectRules.ComputeSurvivedNightsForEarlyLeave(data.leftDayIndex)
		local applied, amount = Info.GrantSettlementDiamonds(player, data.roundId, survivedNights, false)
		if applied then
			awarded = amount
		end
		Info.ClearReconnectData(player)
	end
	ClearPlayerMemoryState(self, player)
	if self.scope and player.Parent and not self.host.IsClosing() then
		self.scope:Spawn(function(): ()
			self.host.SavePlayer(player)
		end)
	end
	return awarded
end

local function GetMaxPotentialDiamonds(): number
	local maxDiamonds = 0
	for _, tier in Config.SettlementDiamondRewards do
		local tierMax = math.max(tier.normalDiamonds, tier.firstSettlementFloor)
		if tierMax > maxDiamonds then
			maxDiamonds = tierMax
		end
	end
	return maxDiamonds
end

local function BuildOfferPayload(
	player: Player,
	data: Config.ReconnectSaveData,
	dayIndex: number,
	lookupFailed: boolean
): Config.ReconnectOfferPayload
	local diamondData = Info.GetDiamondData(player)
	local firstClaimed = diamondData ~= nil and diamondData.firstSettlementClaimed == true
	local survivedNights = ReconnectRules.ComputeSurvivedNightsForEarlyLeave(data.leftDayIndex)
	local abandonDiamonds, firstFloorActive = PlayerProfileRules.ComputeSettlementDiamondReward(survivedNights, false, firstClaimed)
	return {
		matchId = data.matchId,
		dayIndex = dayIndex,
		coins = data.coins,
		expiresAt = data.expiresAt,
		lookupFailed = lookupFailed,
		abandonDiamonds = abandonDiamonds,
		maxPotentialDiamonds = GetMaxPotentialDiamonds(),
		firstFloorActive = firstFloorActive,
	}
end

local function GetEffectiveReconnectData(self: Manager, player: Player): Config.ReconnectSaveData?
	local saved = Info.GetReconnectData(player)
	if saved then
		return saved
	end
	return self.mockPlayers[player.UserId]
end

local function HandleAbandonOrExpire(self: Manager, player: Player, matchId: string, isExpired: boolean): ()
	local uid = player.UserId
	if self.inFlightActions[uid] or self.host.IsClosing() or not player.Parent then
		return
	end
	local data = GetEffectiveReconnectData(self, player)
	if not data or data.matchId ~= matchId then
		ClearPlayerMemoryState(self, player)
		NetMsg.FireNotifyReconnectResult(player, {
			action = if isExpired then "Expire" else "Abandon",
			ok = true,
			closeWindow = true,
			diamondsAwarded = 0,
		})
		return
	end
	self.inFlightActions[uid] = true
	local isMock = self.mockPlayers[uid] ~= nil and Info.GetReconnectData(player) == nil
	local awarded = 0
	if isMock then
		ClearPlayerMemoryState(self, player)
	else
		awarded = SettleEarlyLeaveAndClear(self, player, data)
	end
	if player.Parent then
		NetMsg.FireNotifyReconnectResult(player, {
			action = if isExpired then "Expire" else "Abandon",
			ok = true,
			closeWindow = true,
			diamondsAwarded = awarded,
		})
	end
end

local function HandleAccept(self: Manager, player: Player, matchId: string): ()
	local uid = player.UserId
	if self.inFlightActions[uid] or self.host.IsClosing() or not player.Parent then
		return
	end
	local data = GetEffectiveReconnectData(self, player)
	if not data or data.matchId ~= matchId then
		ClearPlayerMemoryState(self, player)
		NetMsg.FireNotifyReconnectResult(player, {
			action = "Expire",
			ok = true,
			closeWindow = true,
			errorCode = "Expired",
			diamondsAwarded = 0,
		})
		return
	end

	local now = os.time()
	if ReconnectRules.IsExpired(data.expiresAt, now) then
		local isMock = self.mockPlayers[uid] ~= nil and Info.GetReconnectData(player) == nil
		local awarded = 0
		if isMock then
			ClearPlayerMemoryState(self, player)
		else
			awarded = SettleEarlyLeaveAndClear(self, player, data)
		end
		if player.Parent then
			NetMsg.FireNotifyReconnectResult(player, {
				action = "Expire",
				ok = true,
				closeWindow = true,
				errorCode = "Expired",
				diamondsAwarded = awarded,
			})
		end
		return
	end

	self.inFlightActions[uid] = true
	local currentOffer = self.activeOffers[uid]
	local wasLookupFailed = currentOffer ~= nil and currentOffer.lookupFailed == true
	if wasLookupFailed then
		local lookupOk, record = ServerReconnectStore.GetMatch(data.matchId)
		if self.host.IsClosing() or not player.Parent then
			self.inFlightActions[uid] = nil
			return
		end
		if not lookupOk then
			self.inFlightActions[uid] = nil
			NetMsg.FireNotifyReconnectResult(player, {
				action = "Retry",
				ok = false,
				closeWindow = false,
				errorCode = "LookupFailed",
			})
			return
		end
		if record == nil or ReconnectRules.IsExpired(record.expiresAt, os.time()) then
			local awarded = SettleEarlyLeaveAndClear(self, player, data)
			if player.Parent then
				NetMsg.FireNotifyReconnectResult(player, {
					action = "Expire",
					ok = true,
					closeWindow = true,
					errorCode = "Expired",
					diamondsAwarded = awarded,
				})
			end
			return
		end
		local refreshedOffer = BuildOfferPayload(player, data, record.d, false)
		self.activeOffers[uid] = refreshedOffer
		NetMsg.FireNotifyReconnectOffer(player, refreshedOffer)
	end

	if RunService:IsStudio() then
		warn("[ServerLobbyReconnectManager] Studio mode skipped reconnect teleport; matchId =", data.matchId)
		self.inFlightActions[uid] = nil
		if self.mockPlayers[uid] ~= nil and Info.GetReconnectData(player) == nil then
			ClearPlayerMemoryState(self, player)
			NetMsg.FireNotifyReconnectResult(player, {
				action = "Accept",
				ok = true,
				closeWindow = true,
			})
		else
			NetMsg.FireNotifyReconnectResult(player, {
				action = "Accept",
				ok = false,
				closeWindow = false,
				errorCode = "StudioSkipped",
			})
		end
		return
	end

	if Config.GamePlaceId <= 0 then
		warn("[ServerLobbyReconnectManager] GamePlaceId is not configured")
		self.inFlightActions[uid] = nil
		NetMsg.FireNotifyReconnectResult(player, {
			action = "Accept",
			ok = false,
			closeWindow = false,
			errorCode = "TeleportFailed",
		})
		return
	end

	self.host.SavePlayer(player)
	if self.host.IsClosing() or not player.Parent then
		self.inFlightActions[uid] = nil
		return
	end

	local teleportData: Config.GameTeleportData = {
		startPlayerCount = 1,
		matchId = data.matchId,
		roundId = data.roundId,
		accessCode = data.accessCode,
		isReconnect = true,
	}
	local options = Instance.new("TeleportOptions")
	options:SetTeleportData(teleportData)
	options.ReservedServerAccessCode = data.accessCode
	local pcallOk, teleportOk, teleportErr = pcall(function(): (boolean, any)
		return TeleportTool.SafeTeleport(Config.GamePlaceId, { player }, options)
	end)
	options:Destroy()

	if not pcallOk or teleportOk == false then
		warn("[ServerLobbyReconnectManager] Reconnect SafeTeleport failed:", teleportErr or teleportOk)
		self.inFlightActions[uid] = nil
		if player.Parent then
			NetMsg.FireNotifyReconnectResult(player, {
				action = "Accept",
				ok = false,
				closeWindow = false,
				errorCode = "TeleportFailed",
			})
		end
		return
	end

	if player.Parent then
		NetMsg.FireNotifyReconnectResult(player, {
			action = "Accept",
			ok = true,
			closeWindow = false,
		})
	end
end

function Manager.new(host: ServerSceneHost): Manager
	return setmetatable({
		host = host,
		scope = nil,
		pendingCheckUserIds = {},
		activeOffers = {},
		inFlightActions = {},
		mockPlayers = {},
	}, Manager)
end

function Manager.Init(self: Manager): ()
	if self.scope then
		return
	end
	local scope = LifecycleTool.new()
	self.scope = scope
	scope:Connect(NetMsg.ConnectRequestAcceptReconnect(function(player: Player, matchId: string): ()
		if scope.alive then
			scope:Spawn(function(): ()
				HandleAccept(self, player, matchId)
			end)
		end
	end))
	scope:Connect(NetMsg.ConnectRequestAbandonReconnect(function(player: Player, matchId: string, isExpired: boolean): ()
		if scope.alive then
			scope:Spawn(function(): ()
				HandleAbandonOrExpire(self, player, matchId, isExpired)
			end)
		end
	end))
end

function Manager.IsPlayerLocked(self: Manager, player: Player): boolean
	local uid = player.UserId
	if self.pendingCheckUserIds[uid] == true or self.activeOffers[uid] ~= nil or self.mockPlayers[uid] ~= nil then
		return true
	end
	return Info.GetReconnectData(player) ~= nil
end

-- 同步返回是否需要压制钻石升级自动弹窗；未过期重连记录立即同步锁住组队区并异步查表
function Manager.OnPlayerAdded(self: Manager, player: Player): boolean
	local uid = player.UserId
	local data = Info.GetReconnectData(player)
	if data == nil then
		if RunService:IsStudio() and Config.Reconnect.StudioMockEnabled then
			local now = os.time()
			local mockData: Config.ReconnectSaveData = {
				matchId = "studio-mock-match",
				roundId = "studio-mock-round",
				accessCode = "studio-mock-access-code",
				expiresAt = now + Config.Reconnect.PersonalWindowSeconds,
				coins = 1250,
				levels = {},
				starterCoinsGranted = true,
				upgradeStarterCoinsGranted = true,
				leftDayIndex = 3,
				pendingTalismanOnLeave = false,
				potions = { 0, 0, 0 },
			}
			self.mockPlayers[uid] = mockData
			local mockOffer = BuildOfferPayload(player, mockData, mockData.leftDayIndex, false)
			self.activeOffers[uid] = mockOffer
			SetPendingCheckAttribute(player, true)
			NetMsg.FireNotifyReconnectOffer(player, mockOffer)
			return true
		end
		return false
	end

	if ReconnectRules.IsExpired(data.expiresAt, os.time()) then
		SettleEarlyLeaveAndClear(self, player, data)
		return false
	end

	-- 同步置位锁态并压制自动弹窗，消除 0.5~2s DataStore 查表竞态窗口
	self.pendingCheckUserIds[uid] = true
	SetPendingCheckAttribute(player, true)

	local scope = self.scope
	local function CheckStore(): ()
		local lookupOk, record = ServerReconnectStore.GetMatch(data.matchId)
		if self.host.IsClosing() or self.host.IsPlayerRemoving(player) or not player.Parent then
			self.pendingCheckUserIds[uid] = nil
			return
		end
		if not lookupOk then
			-- 查表瞬时失败：不清空 reconnectData、维持锁态，直接下发兜底 offer（主按钮切换为 Retry）防死锁
			self.pendingCheckUserIds[uid] = nil
			local fallbackOffer = BuildOfferPayload(player, data, data.leftDayIndex, true)
			self.activeOffers[uid] = fallbackOffer
			NetMsg.FireNotifyReconnectOffer(player, fallbackOffer)
			return
		end
		if record == nil or ReconnectRules.IsExpired(record.expiresAt, os.time()) then
			SettleEarlyLeaveAndClear(self, player, data)
			return
		end
		self.pendingCheckUserIds[uid] = nil
		local offer = BuildOfferPayload(player, data, record.d, false)
		self.activeOffers[uid] = offer
		NetMsg.FireNotifyReconnectOffer(player, offer)
	end

	if scope then
		scope:Spawn(CheckStore)
	else
		task.spawn(CheckStore)
	end
	return true
end

function Manager.RemovePlayer(self: Manager, player: Player): ()
	ClearPlayerMemoryState(self, player)
end

function Manager.Destroy(self: Manager): ()
	if self.scope then
		self.scope:Destroy()
		self.scope = nil
	end
	table.clear(self.pendingCheckUserIds)
	table.clear(self.activeOffers)
	table.clear(self.inFlightActions)
	table.clear(self.mockPlayers)
end

return Manager
