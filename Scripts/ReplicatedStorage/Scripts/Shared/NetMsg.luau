-- 基础网络契约：承载基础资料、设置、大厅组队及游戏返回大厅具名事件
--!strict
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local Config = require(script.Parent.GameConfig)
local LobbyRules = require(script.Parent.LobbyTeamRules)
local folder = ReplicatedStorage:WaitForChild("RemoteEvents")
local Net = {}

local RequestSetBGMVolume = folder:WaitForChild("RequestSetBGMVolume") :: RemoteEvent
function Net.FireRequestSetBGMVolume(volume: number): ()
	RequestSetBGMVolume:FireServer(volume)
end
function Net.ConnectRequestSetBGMVolume(callback: (Player, number) -> ()): RBXScriptConnection
	return RequestSetBGMVolume.OnServerEvent:Connect(function(player: Player, volume: number): ()
		if type(volume) == "number" and volume == volume and volume >= 0 and volume <= 1 then
			callback(player, volume)
		end
	end)
end

local RequestSetSoundEffectVolume = folder:WaitForChild("RequestSetSoundEffectVolume") :: RemoteEvent
function Net.FireRequestSetSoundEffectVolume(volume: number): ()
	RequestSetSoundEffectVolume:FireServer(volume)
end
function Net.ConnectRequestSetSoundEffectVolume(callback: (Player, number) -> ()): RBXScriptConnection
	return RequestSetSoundEffectVolume.OnServerEvent:Connect(function(player: Player, volume: number): ()
		if type(volume) == "number" and volume == volume and volume >= 0 and volume <= 1 then
			callback(player, volume)
		end
	end)
end

local RequestSetVibrationsOnOffState = folder:WaitForChild("RequestSetVibrationsOnOffState") :: RemoteEvent
function Net.FireRequestSetVibrationsOnOffState(vibrationsOn: boolean): ()
	RequestSetVibrationsOnOffState:FireServer(vibrationsOn)
end
function Net.ConnectRequestSetVibrationsOnOffState(callback: (Player, boolean) -> ()): RBXScriptConnection
	return RequestSetVibrationsOnOffState.OnServerEvent:Connect(function(player: Player, vibrationsOn: boolean): ()
		if type(vibrationsOn) == "boolean" then
			callback(player, vibrationsOn)
		end
	end)
end

local NotifyPlayerInfoInit = folder:WaitForChild("NotifyPlayerInfoInit") :: RemoteEvent
function Net.FireNotifyPlayerInfoInit(
	player: Player,
	localPlayerSaveInfo: Config.ClientLocalPlayerSaveInfo,
	otherPlayerSaveInfoMap: { [string]: Config.ClientOtherPlayerSyncInfo },
	playerConfigInfo: Config.PlayerConfigInfo
): ()
	NotifyPlayerInfoInit:FireClient(player, localPlayerSaveInfo, otherPlayerSaveInfoMap, playerConfigInfo)
end
function Net.ConnectNotifyPlayerInfoInit(
	callback: (Config.ClientLocalPlayerSaveInfo, { [string]: Config.ClientOtherPlayerSyncInfo }, Config.PlayerConfigInfo) -> ()
): RBXScriptConnection
	return NotifyPlayerInfoInit.OnClientEvent:Connect(callback)
end

local NotifyPlayersOtherPlayerInfoInit = folder:WaitForChild("NotifyPlayersOtherPlayerInfoInit") :: RemoteEvent
function Net.FireNotifyPlayersOtherPlayerInfoInit(playerId: number, otherPlayerSaveInfo: Config.ClientOtherPlayerSyncInfo): ()
	NotifyPlayersOtherPlayerInfoInit:FireAllClients(playerId, otherPlayerSaveInfo)
end
function Net.ConnectNotifyPlayersOtherPlayerInfoInit(callback: (number, Config.ClientOtherPlayerSyncInfo) -> ()): RBXScriptConnection
	return NotifyPlayersOtherPlayerInfoInit.OnClientEvent:Connect(callback)
end

local NotifyPlayerAcquiredGamePass = folder:WaitForChild("NotifyPlayerAcquiredGamePass") :: RemoteEvent
function Net.FireNotifyPlayerAcquiredGamePass(player: Player, gamePassId: number): ()
	NotifyPlayerAcquiredGamePass:FireClient(player, gamePassId)
end
function Net.ConnectNotifyPlayerAcquiredGamePass(callback: (number) -> ()): RBXScriptConnection
	return NotifyPlayerAcquiredGamePass.OnClientEvent:Connect(callback)
end

local NotifyPlayerLeft = folder:WaitForChild("NotifyPlayerLeft") :: RemoteEvent
function Net.FireNotifyPlayerLeft(playerId: number): ()
	NotifyPlayerLeft:FireAllClients(playerId)
end
function Net.ConnectNotifyPlayerLeft(callback: (number) -> ()): RBXScriptConnection
	return NotifyPlayerLeft.OnClientEvent:Connect(callback)
end

local handshake = folder:WaitForChild("FoundationRequest") :: RemoteEvent
function Net.FireRequestPlayerInfoInit(): ()
	handshake:FireServer({ action = "RequestPlayerInfoInit" })
end
function Net.ConnectRequestPlayerInfoInit(callback: (Player) -> ()): RBXScriptConnection
	return handshake.OnServerEvent:Connect(function(player: Player, value: unknown): ()
		if type(value) ~= "table" then
			return
		end
		local request = value :: { [string]: unknown }
		if request.action == "RequestPlayerInfoInit" and request.value == nil then
			callback(player)
		end
	end)
end

-- 大厅组队与跨服传送事件（两侧 RemoteEvents 共享包同步）
local RequestCreateTeam = folder:WaitForChild("RequestCreateTeam") :: RemoteEvent
function Net.FireRequestCreateTeam(teamAreaIndex: number, playerCountLimit: number, isFriendsOnly: boolean): ()
	RequestCreateTeam:FireServer(teamAreaIndex, playerCountLimit, isFriendsOnly)
end
function Net.ConnectRequestCreateTeam(callback: (Player, number, number, boolean) -> ()): RBXScriptConnection
	return RequestCreateTeam.OnServerEvent:Connect(
		function(player: Player, teamAreaIndex: unknown, playerCountLimit: unknown, isFriendsOnly: unknown): ()
			if not LobbyRules.IsValidTeamAreaIndex(teamAreaIndex) then
				return
			end
			local clampedLimit = LobbyRules.ClampPlayerCountLimit(playerCountLimit)
			if clampedLimit == nil or type(isFriendsOnly) ~= "boolean" then
				return
			end
			callback(player, teamAreaIndex :: number, clampedLimit, isFriendsOnly)
		end
	)
end

local RequestCancelTeamCreation = folder:WaitForChild("RequestCancelTeamCreation") :: RemoteEvent
function Net.FireRequestCancelTeamCreation(teamAreaIndex: number): ()
	RequestCancelTeamCreation:FireServer(teamAreaIndex)
end
function Net.ConnectRequestCancelTeamCreation(callback: (Player, number) -> ()): RBXScriptConnection
	return RequestCancelTeamCreation.OnServerEvent:Connect(function(player: Player, teamAreaIndex: unknown): ()
		if LobbyRules.IsValidTeamAreaIndex(teamAreaIndex) then
			callback(player, teamAreaIndex :: number)
		end
	end)
end

local RequestLeaveTeam = folder:WaitForChild("RequestLeaveTeam") :: RemoteEvent
function Net.FireRequestLeaveTeam(): ()
	RequestLeaveTeam:FireServer()
end
function Net.ConnectRequestLeaveTeam(callback: (Player) -> ()): RBXScriptConnection
	return RequestLeaveTeam.OnServerEvent:Connect(function(player: Player): ()
		callback(player)
	end)
end

local NotifyPlayerAllowTeamCreation = folder:WaitForChild("NotifyPlayerAllowTeamCreation") :: RemoteEvent
function Net.FireNotifyPlayerAllowTeamCreation(player: Player, teamAreaIndex: number): ()
	NotifyPlayerAllowTeamCreation:FireClient(player, teamAreaIndex)
end
function Net.ConnectNotifyPlayerAllowTeamCreation(callback: (number) -> ()): RBXScriptConnection
	return NotifyPlayerAllowTeamCreation.OnClientEvent:Connect(callback)
end

local NotifyPlayerCancelTeamCreation = folder:WaitForChild("NotifyPlayerCancelTeamCreation") :: RemoteEvent
function Net.FireNotifyPlayerCancelTeamCreation(player: Player): ()
	NotifyPlayerCancelTeamCreation:FireClient(player)
end
function Net.ConnectNotifyPlayerCancelTeamCreation(callback: () -> ()): RBXScriptConnection
	return NotifyPlayerCancelTeamCreation.OnClientEvent:Connect(callback)
end

local NotifyPlayerJoinedTeam = folder:WaitForChild("NotifyPlayerJoinedTeam") :: RemoteEvent
function Net.FireNotifyPlayerJoinedTeam(player: Player, teamAreaIndex: number): ()
	NotifyPlayerJoinedTeam:FireClient(player, teamAreaIndex)
end
function Net.ConnectNotifyPlayerJoinedTeam(callback: (number) -> ()): RBXScriptConnection
	return NotifyPlayerJoinedTeam.OnClientEvent:Connect(callback)
end

local NotifyPlayerLeavedTeam = folder:WaitForChild("NotifyPlayerLeavedTeam") :: RemoteEvent
function Net.FireNotifyPlayerLeavedTeam(player: Player, isTeleporting: boolean): ()
	NotifyPlayerLeavedTeam:FireClient(player, isTeleporting)
end
function Net.ConnectNotifyPlayerLeavedTeam(callback: (boolean) -> ()): RBXScriptConnection
	return NotifyPlayerLeavedTeam.OnClientEvent:Connect(callback)
end

local NotifyPlayerTeamJoinFailed = folder:WaitForChild("NotifyPlayerTeamJoinFailed") :: RemoteEvent
function Net.FireNotifyPlayerTeamJoinFailed(player: Player, reason: number): ()
	NotifyPlayerTeamJoinFailed:FireClient(player, reason)
end
function Net.ConnectNotifyPlayerTeamJoinFailed(callback: (number) -> ()): RBXScriptConnection
	return NotifyPlayerTeamJoinFailed.OnClientEvent:Connect(callback)
end

local RequestReturnToLobby = folder:WaitForChild("RequestReturnToLobby") :: RemoteEvent
function Net.FireRequestReturnToLobby(): ()
	RequestReturnToLobby:FireServer()
end
function Net.ConnectRequestReturnToLobby(callback: (Player) -> ()): RBXScriptConnection
	return RequestReturnToLobby.OnServerEvent:Connect(function(player: Player): ()
		callback(player)
	end)
end

-- 场外永久道具与同服赠礼网络事件（两侧 RemoteEvents 共享包同步）
local RequestUpdatePermanentLoadout = folder:WaitForChild("RequestUpdatePermanentLoadout") :: RemoteEvent
function Net.FireRequestUpdatePermanentLoadout(key: string, value: string | boolean): ()
	RequestUpdatePermanentLoadout:FireServer(key, value)
end
function Net.ConnectRequestUpdatePermanentLoadout(callback: (Player, string, string | boolean) -> ()): RBXScriptConnection
	return RequestUpdatePermanentLoadout.OnServerEvent:Connect(function(player: Player, key: unknown, value: unknown): ()
		if type(key) ~= "string" or #key == 0 or #key > 32 then
			return
		end
		if type(value) ~= "boolean" and (type(value) ~= "string" or #value > 32) then
			return
		end
		callback(player, key, value :: (string | boolean))
	end)
end

local RequestPrepareGiftPurchase = folder:WaitForChild("RequestPrepareGiftPurchase") :: RemoteEvent
function Net.FireRequestPrepareGiftPurchase(targetUserId: number, itemId: number): ()
	RequestPrepareGiftPurchase:FireServer(targetUserId, itemId)
end
function Net.ConnectRequestPrepareGiftPurchase(callback: (Player, number, number) -> ()): RBXScriptConnection
	return RequestPrepareGiftPurchase.OnServerEvent:Connect(function(player: Player, targetUserId: unknown, itemId: unknown): ()
		if type(targetUserId) ~= "number" or targetUserId ~= targetUserId or targetUserId % 1 ~= 0 or targetUserId == 0 then
			return
		end
		if type(itemId) ~= "number" or itemId ~= itemId or itemId % 1 ~= 0 or not Config.PermanentItems[itemId] then
			return
		end
		callback(player, targetUserId, itemId)
	end)
end

local NotifyGiftPurchaseReady = folder:WaitForChild("NotifyGiftPurchaseReady") :: RemoteEvent
function Net.FireNotifyGiftPurchaseReady(player: Player, productId: number, targetUserId: number, itemId: number): ()
	NotifyGiftPurchaseReady:FireClient(player, productId, targetUserId, itemId)
end
function Net.ConnectNotifyGiftPurchaseReady(callback: (number, number, number) -> ()): RBXScriptConnection
	return NotifyGiftPurchaseReady.OnClientEvent:Connect(callback)
end

local NotifyPermanentDataUpdated = folder:WaitForChild("NotifyPermanentDataUpdated") :: RemoteEvent
function Net.FireNotifyPermanentDataUpdated(
	player: Player,
	permanentData: Config.PermanentSaveData,
	noticeTextId: string?,
	noticeArgs: { string }?
): ()
	NotifyPermanentDataUpdated:FireClient(player, permanentData, noticeTextId, noticeArgs)
end
function Net.ConnectNotifyPermanentDataUpdated(
	callback: (Config.PermanentSaveData, string?, { string }?) -> ()
): RBXScriptConnection
	return NotifyPermanentDataUpdated.OnClientEvent:Connect(callback)
end

-- 钻石货币与局外永久升级网络事件（两侧 RemoteEvents 共享包同步）
local RequestPurchasePermanentUpgrade = folder:WaitForChild("RequestPurchasePermanentUpgrade") :: RemoteEvent
function Net.FireRequestPurchasePermanentUpgrade(upgradeKey: string, expectedLevel: number, requestId: string): ()
	RequestPurchasePermanentUpgrade:FireServer({
		upgradeKey = upgradeKey,
		expectedLevel = expectedLevel,
		requestId = requestId,
	})
end
function Net.ConnectRequestPurchasePermanentUpgrade(
	callback: (Player, Config.PermanentUpgradeKey, number, string) -> ()
): RBXScriptConnection
	return RequestPurchasePermanentUpgrade.OnServerEvent:Connect(function(player: Player, payload: unknown): ()
		if type(payload) ~= "table" then
			return
		end
		local data = payload :: { [string]: unknown }
		local upgradeKey = data.upgradeKey
		local expectedLevel = data.expectedLevel
		local requestId = data.requestId
		if type(upgradeKey) ~= "string" or not Config.PermanentUpgrades[upgradeKey :: Config.PermanentUpgradeKey] then
			return
		end
		if type(expectedLevel) ~= "number" or expectedLevel ~= expectedLevel or expectedLevel < 0 or expectedLevel % 1 ~= 0 or expectedLevel > 20 then
			return
		end
		if type(requestId) ~= "string" or #requestId == 0 or #requestId > 64 then
			return
		end
		callback(player, upgradeKey :: Config.PermanentUpgradeKey, expectedLevel, requestId)
	end)
end

local NotifyDiamondDataUpdated = folder:WaitForChild("NotifyDiamondDataUpdated") :: RemoteEvent
function Net.FireNotifyDiamondDataUpdated(
	player: Player,
	diamondData: Config.DiamondSaveData,
	resultPayload: Config.DiamondUpgradeResult?
): ()
	NotifyDiamondDataUpdated:FireClient(player, diamondData, resultPayload)
end
function Net.ConnectNotifyDiamondDataUpdated(
	callback: (Config.DiamondSaveData, Config.DiamondUpgradeResult?) -> ()
): RBXScriptConnection
	return NotifyDiamondDataUpdated.OnClientEvent:Connect(callback)
end

local RequestRetrySettlementReward = folder:WaitForChild("RequestRetrySettlementReward") :: RemoteEvent
function Net.FireRequestRetrySettlementReward(roundId: string): ()
	RequestRetrySettlementReward:FireServer({ roundId = roundId })
end
function Net.ConnectRequestRetrySettlementReward(callback: (Player, string) -> ()): RBXScriptConnection
	return RequestRetrySettlementReward.OnServerEvent:Connect(function(player: Player, payload: unknown): ()
		if type(payload) ~= "table" then
			return
		end
		local roundId = (payload :: { [string]: unknown }).roundId
		if type(roundId) ~= "string" or #roundId == 0 or #roundId > 64 then
			return
		end
		callback(player, roundId)
	end)
end

local RequestDebugAddDiamonds = folder:WaitForChild("RequestDebugAddDiamonds") :: RemoteEvent
function Net.FireRequestDebugAddDiamonds(amount: number): ()
	RequestDebugAddDiamonds:FireServer(amount)
end
function Net.ConnectRequestDebugAddDiamonds(callback: (Player, number) -> ()): RBXScriptConnection
	return RequestDebugAddDiamonds.OnServerEvent:Connect(function(player: Player, amount: unknown): ()
		if type(amount) ~= "number" or amount ~= amount or amount < 1 or amount > 100000 or amount % 1 ~= 0 then
			return
		end
		callback(player, amount)
	end)
end

-- 商店页面打开埋点上报事件（两侧 RemoteEvents 共享包同步）
local ReportStoreUI = folder:WaitForChild("ReportStoreUI") :: RemoteEvent
function Net.FireReportStoreUI(pageId: number): ()
	if Config.IsValidStorePageId(pageId) then
		ReportStoreUI:FireServer(pageId)
	end
end
function Net.ConnectReportStoreUI(callback: (Player, number) -> ()): RBXScriptConnection
	return ReportStoreUI.OnServerEvent:Connect(function(player: Player, pageId: unknown): ()
		if not Config.IsValidStorePageId(pageId) then
			return
		end
		callback(player, pageId :: number)
	end)
end

-- 断线重连大厅交互网络事件（两侧 RemoteEvents 共享包同步）
local NotifyReconnectOffer = folder:WaitForChild("NotifyReconnectOffer") :: RemoteEvent
function Net.FireNotifyReconnectOffer(player: Player, offer: Config.ReconnectOfferPayload): ()
	NotifyReconnectOffer:FireClient(player, offer)
end
function Net.ConnectNotifyReconnectOffer(callback: (Config.ReconnectOfferPayload) -> ()): RBXScriptConnection
	return NotifyReconnectOffer.OnClientEvent:Connect(callback)
end

local RequestAcceptReconnect = folder:WaitForChild("RequestAcceptReconnect") :: RemoteEvent
function Net.FireRequestAcceptReconnect(matchId: string): ()
	RequestAcceptReconnect:FireServer(matchId)
end
function Net.ConnectRequestAcceptReconnect(callback: (Player, string) -> ()): RBXScriptConnection
	return RequestAcceptReconnect.OnServerEvent:Connect(function(player: Player, matchId: unknown): ()
		if type(matchId) ~= "string" or #matchId == 0 or #matchId > Config.Reconnect.MaxIdLength then
			return
		end
		callback(player, matchId)
	end)
end

local RequestAbandonReconnect = folder:WaitForChild("RequestAbandonReconnect") :: RemoteEvent
function Net.FireRequestAbandonReconnect(matchId: string, isExpired: boolean?): ()
	RequestAbandonReconnect:FireServer(matchId, isExpired == true)
end
function Net.ConnectRequestAbandonReconnect(callback: (Player, string, boolean) -> ()): RBXScriptConnection
	return RequestAbandonReconnect.OnServerEvent:Connect(function(player: Player, matchId: unknown, isExpired: unknown): ()
		if type(matchId) ~= "string" or #matchId == 0 or #matchId > Config.Reconnect.MaxIdLength then
			return
		end
		callback(player, matchId, isExpired == true)
	end)
end

local NotifyReconnectResult = folder:WaitForChild("NotifyReconnectResult") :: RemoteEvent
function Net.FireNotifyReconnectResult(player: Player, result: Config.ReconnectResultPayload): ()
	NotifyReconnectResult:FireClient(player, result)
end
function Net.ConnectNotifyReconnectResult(callback: (Config.ReconnectResultPayload) -> ()): RBXScriptConnection
	return NotifyReconnectResult.OnClientEvent:Connect(callback)
end

return Net
