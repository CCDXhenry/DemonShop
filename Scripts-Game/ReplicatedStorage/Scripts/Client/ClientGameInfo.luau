-- 客户端基础资料视图：本地与其他玩家缓存、通行证查询映射、组队状态及离场清理
--!strict
local Config = require(script.Parent.Parent.Shared.GameConfig)
local SaveRules = require(script.Parent.Parent.Shared.SaveRules)
local ProfileRules = require(script.Parent.Parent.Shared.PlayerProfileRules)
local ClientMsg = require(script.Parent.ClientMsg)
local profile: Config.ClientLocalPlayerInfo? = nil
local permanentData: Config.PermanentSaveData = Config.CreateDefaultPermanentData()
local diamondData: Config.DiamondSaveData = Config.CreateDefaultDiamondData()
local lastUpgradeResult: Config.DiamondUpgradeResult? = nil
local others: { [number]: Config.ClientOtherPlayerInfo } = {}
local creatingTeamIndex: number? = nil
local joinedTeamIndex: number? = nil
local Info = {}
function Info.InitPlayerInfo(
	value: Config.ClientLocalPlayerSaveInfo,
	otherPlayers: { [string]: Config.ClientOtherPlayerSyncInfo }?,
	config: Config.PlayerConfigInfo?
): ()
	local owned: { [number]: boolean } = {}
	for _, id in value.ownedGamePassList do
		owned[id] = true
	end
	permanentData = SaveRules.CopyPermanentData(value.permanentData)
	diamondData = SaveRules.CopyDiamondData(value.diamondData)
	lastUpgradeResult = nil
	profile = {
		coins = value.coins,
		settingInfo = table.clone(value.settingInfo),
		ownedGamePassList = table.clone(value.ownedGamePassList),
		ownedGamePassMap = owned,
		playerConfigInfo = table.clone(config or {}),
		permanentData = permanentData,
		diamondData = diamondData,
	}
	table.clear(others)
	local received: { [string]: Config.ClientOtherPlayerSyncInfo } = otherPlayers or {}
	for key, info in received do
		local id = tonumber(key)
		if id then
			others[id] = table.clone(info)
		end
	end
	ClientMsg.FireLocalPlayerInfoInit()
	ClientMsg.FireLocalPermanentDataChanged()
	ClientMsg.FireLocalDiamondDataChanged()
end
function Info.InitOtherPlayerInfo(id: number, value: Config.ClientOtherPlayerSyncInfo): ()
	others[id] = table.clone(value)
	ClientMsg.FireOtherPlayerInfoInit(id)
end
function Info.GetOtherPlayerInfo(id: number): Config.ClientOtherPlayerInfo?
	return others[id]
end
function Info.RemoveOtherPlayerInfo(id: number): ()
	others[id] = nil
end
function Info.GetLocalPlayerInfo(): Config.ClientLocalPlayerInfo?
	return profile
end
function Info.SetLocalPlayerGamePassAcquired(id: number): ()
	local current = profile
	if not current or current.ownedGamePassMap[id] then
		return
	end
	table.insert(current.ownedGamePassList, id)
	current.ownedGamePassMap[id] = true
	ClientMsg.FireLocalPlayerAcquiredGamePass(id)
end

function Info.GetPermanentData(): Config.PermanentSaveData
	return permanentData
end

function Info.UpdatePermanentData(nextData: Config.PermanentSaveData): ()
	permanentData = SaveRules.CopyPermanentData(nextData)
	if profile then
		profile.permanentData = permanentData
	end
	ClientMsg.FireLocalPermanentDataChanged()
end

function Info.HasPermanentItem(itemId: number): boolean
	return ProfileRules.HasPermanentItem(permanentData, itemId)
end

function Info.GetDiamondData(): Config.DiamondSaveData
	return diamondData
end

function Info.GetLastUpgradeResult(): Config.DiamondUpgradeResult?
	return lastUpgradeResult
end

function Info.UpdateDiamondData(nextData: Config.DiamondSaveData, resultPayload: Config.DiamondUpgradeResult?): ()
	diamondData = SaveRules.CopyDiamondData(nextData)
	lastUpgradeResult = resultPayload
	if profile then
		profile.diamondData = diamondData
	end
	ClientMsg.FireLocalDiamondDataChanged()
end
function Info.SetCreatingTeamIndex(teamAreaIndex: number?): ()
	creatingTeamIndex = teamAreaIndex
end

function Info.GetCreatingTeamIndex(): number?
	return creatingTeamIndex
end

function Info.SetJoinedTeamIndex(teamAreaIndex: number?): ()
	joinedTeamIndex = teamAreaIndex
end

function Info.GetJoinedTeamIndex(): number?
	return joinedTeamIndex
end

function Info.Destroy(): ()
	profile = nil
	permanentData = Config.CreateDefaultPermanentData()
	diamondData = Config.CreateDefaultDiamondData()
	lastUpgradeResult = nil
	creatingTeamIndex = nil
	joinedTeamIndex = nil
	table.clear(others)
end
return Info
