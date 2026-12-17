-- 服务端原生资料：公开普通 PlayerInfo，私有记录负责租约、串行快照和修订保护
--!strict
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local Shared = ReplicatedStorage.Scripts.Shared
local SaveRules = require(Shared.SaveRules)
local ProfileRules = require(Shared.PlayerProfileRules)
local Config = require(Shared.GameConfig)
local Net = require(Shared.NetMsg)
local Store = require(script.Parent.ServerPlayerSaveStore)
local ServerMsg = require(script.Parent.ServerMsg)
export type PlayerInfo = Config.PlayerInfo
type Session = { revision: number, closing: boolean, saving: boolean, releasing: boolean }
local records: { [Player]: PlayerInfo } = {}
local sessions: { [Player]: Session } = {}
local store: Store.ServerPlayerSaveStore? = nil
local startPlayerCount = Config.MatchStart.StudioDefaultPlayerCount
local Info = {}
local function NewSession(): Session
	return { revision = 0, closing = false, saving = false, releasing = false }
end
local function GetSessionStartingCoins(): number
	local raw = Config.Player.Economy.StartingCoins
	if type(raw) ~= "number" or raw ~= raw or raw <= 0 then
		return 0
	end
	return math.clamp(math.floor(raw), 0, Config.Player.Economy.MaximumCoins)
end
local function SyncPermanentAttributes(player: Player, perm: Config.PermanentSaveData): ()
	for _, itemId in Config.PermanentItemOrder do
		local cfg = Config.PermanentItems[itemId]
		if cfg then
			player:SetAttribute(cfg.attributeName, ProfileRules.HasPermanentItem(perm, itemId))
		end
	end
	player:SetAttribute("Perm_ReviveStock", perm.reviveTalismanStock)
	player:SetAttribute("Perm_BrushSkin", perm.loadoutSettings.equippedBrushSkin)
end

local function SyncDiamondAttributes(player: Player, diamondData: Config.DiamondSaveData): ()
	player:SetAttribute("Diamonds", diamondData.diamonds)
	player:SetAttribute("FirstSettlementClaimed", diamondData.firstSettlementClaimed == true)
	player:SetAttribute("Upgrade_StartingCoins", ProfileRules.GetPermanentUpgradeLevel(diamondData, Config.PermanentUpgradeKey.StartingCoins))
	player:SetAttribute("Upgrade_BrushSpeed", ProfileRules.GetPermanentUpgradeLevel(diamondData, Config.PermanentUpgradeKey.BrushSpeed))
	player:SetAttribute("Upgrade_BonusDamage", ProfileRules.GetPermanentUpgradeLevel(diamondData, Config.PermanentUpgradeKey.BonusDamage))
end

local function Date(timestamp: number): Config.DateTimeTable
	local date = os.date("!*t", timestamp)
	return { Year = date.year, Month = date.month, Day = date.day, Hour = 0, Minute = 0, Second = 0, Millisecond = 0 }
end
function Info.Init(value: Store.ServerPlayerSaveStore): ()
	assert(store == nil or store == value, "Player store already initialized")
	store = value
end
function Info.GetPlayerInfo(player: Player): PlayerInfo?
	return records[player]
end
function Info.IsActive(player: Player): boolean
	local session = sessions[player]
	return records[player] ~= nil and session ~= nil and not session.closing and not session.releasing and store ~= nil and store:IsActive(player.UserId)
end
function Info.MarkPlayerInfoChanged(player: Player): ()
	local info, session = records[player], sessions[player]
	if info and session then
		session.revision += 1
		info.playerInfoChanged = true
	end
end
function Info.SendPlayerInfo(player: Player): ()
	local info, session = records[player], sessions[player]
	if not info or not session or session.closing or session.releasing then
		return
	end
	local others: { [string]: Config.ClientOtherPlayerSyncInfo } = {}
	for other in records do
		local otherSession = sessions[other]
		if other ~= player and otherSession and not otherSession.closing then
			others[tostring(other.UserId)] = {}
		end
	end
	Net.FireNotifyPlayerInfoInit(
		player,
		{
			coins = info.coins,
			settingInfo = table.clone(info.settingInfo),
			ownedGamePassList = table.clone(info.ownedGamePassList),
			permanentData = SaveRules.CopyPermanentData(info.permanentData),
			diamondData = SaveRules.CopyDiamondData(info.diamondData),
			manualTutorialCompleted = info.manualTutorialCompleted == true,
		},
		others,
		table.clone(info.playerConfigInfo)
	)
end
function Info.AcquirePlayerSaveInfo(player: Player): (Config.PlayerSaveInfo?, string?)
	if sessions[player] then
		return nil, "alreadyLoading"
	end
	local currentStore = store
	assert(currentStore, "Player store not initialized")
	local session = NewSession()
	sessions[player] = session
	local ok, value, reason = currentStore:Acquire(player.UserId)
	if session.releasing then
		-- 退出流程已拥有释放操作；等待它完成，避免对同一租约并发 Release。
		while sessions[player] == session do
			task.wait()
		end
		return nil, reason or "playerLeft"
	end
	if not ok or not player.Parent then
		currentStore:Release(player.UserId)
		if sessions[player] == session then
			sessions[player] = nil
		end
		return nil, reason or "playerLeft"
	end
	return SaveRules.Copy(value :: SaveRules.Profile), nil
end
function Info.InitPlayerInfo(player: Player, playerSaveInfo: Config.PlayerSaveInfo, countryRegion: string, playerConfigInfo: Config.PlayerConfigInfo): ()
	assert(records[player] == nil, "Player info already initialized")
	local valid, reason = SaveRules.Validate(playerSaveInfo)
	assert(valid, reason)
	local session = sessions[player] or NewSession()
	assert(not session.closing and not session.releasing, "Player session is closing")
	sessions[player] = session
	local oldDays, oldDate = playerSaveInfo.loginDays, playerSaveInfo.lastOnlineDateUTC
	local info: PlayerInfo = {
		dataVersion = playerSaveInfo.dataVersion,
		coins = if Config.Player.Economy.SessionOnly then GetSessionStartingCoins() else playerSaveInfo.coins,
		firstEnterTime = playerSaveInfo.firstEnterTime,
		firstEnterVersion = playerSaveInfo.firstEnterVersion,
		gameTime = playerSaveInfo.gameTime,
		loginDays = oldDays,
		lastOnlineDateUTC = oldDate,
		settingInfo = table.clone(playerSaveInfo.settingInfo),
		ownedGamePassList = table.clone(playerSaveInfo.ownedGamePassList),
		permanentData = SaveRules.CopyPermanentData(playerSaveInfo.permanentData),
		diamondData = SaveRules.CopyDiamondData(playerSaveInfo.diamondData),
		manualTutorialCompleted = playerSaveInfo.manualTutorialCompleted == true,
		playerInfoChanged = false,
		timeOfThisLogin = os.time(),
		countryRegion = countryRegion,
		lastOnlineDate = Date(oldDate),
		ownedGamePassMap = {},
		playerConfigInfo = table.clone(playerConfigInfo),
	}
	ProfileRules.Login(info, os.time())
	info.lastOnlineDate = Date(info.lastOnlineDateUTC)
	info.playerInfoChanged = info.loginDays ~= oldDays or info.lastOnlineDateUTC ~= oldDate
	session.revision = 1
	local perm = info.permanentData or Config.CreateDefaultPermanentData()
	info.permanentData = perm
	local diamondData = info.diamondData or Config.CreateDefaultDiamondData()
	info.diamondData = diamondData
	for _, id in info.ownedGamePassList do
		info.ownedGamePassMap[id] = true
	end
	records[player] = info
	player:SetAttribute("Coins", info.coins)
	player:SetAttribute("ManualTutorialCompleted", info.manualTutorialCompleted == true)
	if info.permanentData then
		SyncPermanentAttributes(player, info.permanentData)
	end
	SyncDiamondAttributes(player, diamondData)
	ServerMsg.FirePlayerInfoInit(player)
	Info.SendPlayerInfo(player)
	Net.FireNotifyPlayersOtherPlayerInfoInit(player.UserId, {})
end
function Info.CreatePlayerSaveInfoByPlayerInfo(info: Config.PlayerInfo): Config.PlayerSaveInfo
	return {
		dataVersion = info.dataVersion,
		coins = if Config.Player.Economy.SessionOnly then 0 else info.coins,
		firstEnterTime = info.firstEnterTime,
		firstEnterVersion = info.firstEnterVersion,
		gameTime = info.gameTime,
		loginDays = info.loginDays,
		lastOnlineDateUTC = info.lastOnlineDateUTC,
		settingInfo = table.clone(info.settingInfo),
		ownedGamePassList = table.clone(info.ownedGamePassList),
		permanentData = SaveRules.CopyPermanentData(info.permanentData),
		diamondData = SaveRules.CopyDiamondData(info.diamondData),
		manualTutorialCompleted = info.manualTutorialCompleted == true,
	}
end
function Info.ChangePlayerLoginDays(player: Player, loginDays: number, date: Config.DateTimeTable): ()
	local info = records[player]
	if not Info.IsActive(player) or not info or loginDays ~= loginDays or loginDays % 1 ~= 0 or loginDays < info.loginDays then
		return
	end
	local ok, timestamp = pcall(function(): number
		return DateTime.fromUniversalTime(date.Year, date.Month, date.Day).UnixTimestamp
	end)
	if not ok or timestamp < info.lastOnlineDateUTC then
		return
	end
	info.loginDays = loginDays
	info.lastOnlineDateUTC = timestamp
	info.lastOnlineDate = Date(timestamp)
	Info.MarkPlayerInfoChanged(player)
end
function Info.CanAddCoins(player: Player, coins: number): boolean
	local info = records[player]
	return Info.IsActive(player) and info ~= nil and coins == coins and coins >= 0 and coins % 1 == 0 and info.coins <= Config.Player.Economy.MaximumCoins - coins
end
function Info.AddCoins(player: Player, coins: number): boolean
	if not Info.CanAddCoins(player, coins) then
		return false
	end
	local info = records[player]
	info.coins += coins
	Info.MarkPlayerInfoChanged(player)
	player:SetAttribute("Coins", info.coins)
	Info.SendPlayerInfo(player)
	return true
end
function Info.CanSpendCoins(player: Player, coins: number): boolean
	local info = records[player]
	return Info.IsActive(player)
		and info ~= nil
		and coins == coins
		and math.abs(coins) < math.huge
		and coins >= 0
		and coins % 1 == 0
		and info.coins >= coins
end
function Info.SpendCoins(player: Player, coins: number): boolean
	if not Info.CanSpendCoins(player, coins) then
		return false
	end
	local info = records[player]
	info.coins -= coins
	Info.MarkPlayerInfoChanged(player)
	player:SetAttribute("Coins", info.coins)
	Info.SendPlayerInfo(player)
	return true
end
function Info.TrySpendCoins(player: Player, coins: number): boolean
	return Info.SpendCoins(player, coins)
end
function Info.UpdateSetting(player: Player, key: string, value: unknown): boolean
	local info = records[player]
	if not Info.IsActive(player) or not info or not ProfileRules.Setting(info, key, value) then
		return false
	end
	Info.MarkPlayerInfoChanged(player)
	Info.SendPlayerInfo(player)
	return true
end
function Info.IsManualTutorialCompleted(player: Player): boolean
	local info = records[player]
	return info ~= nil and info.manualTutorialCompleted == true
end
function Info.SetManualTutorialCompleted(player: Player, completed: boolean): boolean
	local info = records[player]
	if not Info.IsActive(player) or not info then
		return false
	end
	local normalized = completed == true
	if info.manualTutorialCompleted == normalized and player:GetAttribute("ManualTutorialCompleted") == normalized then
		return true
	end
	info.manualTutorialCompleted = normalized
	Info.MarkPlayerInfoChanged(player)
	player:SetAttribute("ManualTutorialCompleted", normalized)
	Info.SendPlayerInfo(player)
	return true
end
function Info.SetPlayerGamePassAcquired(player: Player, id: number): boolean
	local info = records[player]
	if not Info.IsActive(player) or not info or not ProfileRules.GrantPass(info, id) then
		return false
	end
	info.ownedGamePassMap[id] = true
	Info.MarkPlayerInfoChanged(player)
	Net.FireNotifyPlayerAcquiredGamePass(player, id)
	return true
end

local function EnsurePermanentData(info: PlayerInfo): Config.PermanentSaveData
	local perm = info.permanentData
	if not perm then
		perm = Config.CreateDefaultPermanentData()
		info.permanentData = perm
	end
	return perm :: Config.PermanentSaveData
end

local function NotifyPermanentChange(player: Player, perm: Config.PermanentSaveData, changedItemId: number?, noticeTextId: string?, noticeArgs: { string }?): ()
	SyncPermanentAttributes(player, perm)
	Info.MarkPlayerInfoChanged(player)
	Net.FireNotifyPermanentDataUpdated(player, SaveRules.CopyPermanentData(perm), noticeTextId, noticeArgs)
	ServerMsg.FirePlayerPermanentDataChanged(player, changedItemId)
end

function Info.SnapshotPermanentData(player: Player): Config.PermanentSaveData?
	local info = records[player]
	if not info or not info.permanentData then
		return nil
	end
	return SaveRules.CopyPermanentData(info.permanentData)
end

function Info.RestorePermanentData(player: Player, snapshot: Config.PermanentSaveData): ()
	local info = records[player]
	if not info then
		return
	end
	info.permanentData = SaveRules.CopyPermanentData(snapshot)
end

function Info.GrantPermanentItemSilent(player: Player, itemId: number, source: "Purchase" | "Gift" | "Debug"): boolean
	local info = records[player]
	if not Info.IsActive(player) or not info then
		return false
	end
	local perm = EnsurePermanentData(info)
	if not ProfileRules.GrantPermanentItem(perm, itemId, source) then
		return false
	end
	Info.MarkPlayerInfoChanged(player)
	return true
end

local function EnsureDiamondData(info: PlayerInfo): Config.DiamondSaveData
	local diamondData = info.diamondData
	if not diamondData then
		diamondData = Config.CreateDefaultDiamondData()
		info.diamondData = diamondData
	end
	return diamondData :: Config.DiamondSaveData
end

local function NotifyDiamondChange(player: Player, diamondData: Config.DiamondSaveData, resultPayload: Config.DiamondUpgradeResult?): ()
	SyncDiamondAttributes(player, diamondData)
	Info.MarkPlayerInfoChanged(player)
	Net.FireNotifyDiamondDataUpdated(player, SaveRules.CopyDiamondData(diamondData), resultPayload)
	ServerMsg.FirePlayerDiamondDataChanged(player)
end

function Info.GetDiamondData(player: Player): Config.DiamondSaveData?
	local info = records[player]
	if not info then
		return nil
	end
	return SaveRules.CopyDiamondData(info.diamondData)
end

function Info.FlushPendingDiamondRewards(player: Player): number
	local info = records[player]
	if not Info.IsActive(player) or not info then
		return 0
	end
	local diamondData = EnsureDiamondData(info)
	local granted = ProfileRules.FlushPendingDiamondRewards(diamondData)
	if granted > 0 then
		NotifyDiamondChange(player, diamondData, nil)
	end
	return granted
end

function Info.GrantSettlementDiamonds(
	player: Player,
	roundId: string,
	survivedNights: number,
	isNormalSettlement: boolean
): (boolean, number, boolean)
	local info = records[player]
	if not Info.IsActive(player) or not info then
		return false, 0, false
	end
	local diamondData = EnsureDiamondData(info)
	local amount, consumeFirst = ProfileRules.ComputeSettlementDiamondReward(
		survivedNights,
		isNormalSettlement,
		diamondData.firstSettlementClaimed == true
	)
	local applied = ProfileRules.ApplySettlementDiamondReward(diamondData, roundId, amount, consumeFirst)
	if not applied then
		return false, 0, false
	end
	NotifyDiamondChange(player, diamondData, nil)
	return true, amount, consumeFirst
end

function Info.QueuePendingSettlementDiamonds(
	player: Player,
	roundId: string,
	amount: number,
	consumeFirstClaim: boolean
): boolean
	local info = records[player]
	if not Info.IsActive(player) or not info then
		return false
	end
	local diamondData = EnsureDiamondData(info)
	if not ProfileRules.QueuePendingDiamondReward(diamondData, roundId, amount, consumeFirstClaim) then
		return false
	end
	Info.MarkPlayerInfoChanged(player)
	return true
end

function Info.PurchasePermanentUpgrade(
	player: Player,
	upgradeKey: Config.PermanentUpgradeKey,
	expectedLevel: number,
	requestId: string
): (boolean, string?, number?)
	local info = records[player]
	if not Info.IsActive(player) or not info then
		return false, "InactiveSession", nil
	end
	local diamondData = EnsureDiamondData(info)
	local ok, errCode, shortage = ProfileRules.ApplyPermanentUpgradePurchase(diamondData, upgradeKey, expectedLevel, requestId)
	local resultPayload: Config.DiamondUpgradeResult = {
		ok = ok,
		requestId = requestId,
		errorCode = errCode,
		shortage = shortage,
	}
	if ok then
		if errCode == "DuplicateRequest" then
			Net.FireNotifyDiamondDataUpdated(player, SaveRules.CopyDiamondData(diamondData), resultPayload)
		else
			NotifyDiamondChange(player, diamondData, resultPayload)
		end
	else
		Net.FireNotifyDiamondDataUpdated(player, SaveRules.CopyDiamondData(diamondData), resultPayload)
	end
	return ok, errCode, shortage
end

function Info.DebugAddDiamonds(player: Player, amount: number): boolean
	local info = records[player]
	if not Info.IsActive(player) or not info then
		return false
	end
	if type(amount) ~= "number" or amount ~= amount or amount < 1 or amount % 1 ~= 0 then
		return false
	end
	local diamondData = EnsureDiamondData(info)
	diamondData.diamonds = math.min(Config.DiamondTuning.MaxDiamonds, diamondData.diamonds + amount)
	NotifyDiamondChange(player, diamondData, nil)
	return true
end

function Info.NotifyPermanentDataCommitted(
	player: Player,
	changedItemId: number?,
	noticeTextId: string?,
	noticeArgs: { string }?
): ()
	local info = records[player]
	if not info or not info.permanentData then
		return
	end
	local perm = info.permanentData
	SyncPermanentAttributes(player, perm)
	Net.FireNotifyPermanentDataUpdated(player, SaveRules.CopyPermanentData(perm), noticeTextId, noticeArgs)
	ServerMsg.FirePlayerPermanentDataChanged(player, changedItemId)
end

function Info.HasPermanentItem(player: Player, itemId: number): boolean
	local info = records[player]
	return info ~= nil and ProfileRules.HasPermanentItem(info.permanentData, itemId)
end

function Info.GrantPermanentItem(
	player: Player,
	itemId: number,
	source: "Purchase" | "Gift" | "Debug",
	noticeTextId: string?,
	noticeArgs: { string }?
): boolean
	local info = records[player]
	if not Info.IsActive(player) or not info then
		return false
	end
	local perm = EnsurePermanentData(info)
	if not ProfileRules.GrantPermanentItem(perm, itemId, source) then
		return false
	end
	NotifyPermanentChange(player, perm, itemId, noticeTextId, noticeArgs)
	return true
end

function Info.RevokePermanentItem(player: Player, itemId: number): boolean
	local info = records[player]
	if not Info.IsActive(player) or not info then
		return false
	end
	local perm = EnsurePermanentData(info)
	if not ProfileRules.RevokePermanentItem(perm, itemId) then
		return false
	end
	NotifyPermanentChange(player, perm, itemId)
	return true
end

function Info.SetReviveTalismanStock(player: Player, stock: number): boolean
	local info = records[player]
	if not Info.IsActive(player) or not info or stock < 0 or stock % 1 ~= 0 then
		return false
	end
	local perm = EnsurePermanentData(info)
	perm.reviveTalismanStock = stock
	NotifyPermanentChange(player, perm, Config.PermanentItemId.StarterGearBox)
	return true
end

function Info.TryConsumeReviveTalisman(player: Player): boolean
	local info = records[player]
	if not Info.IsActive(player) or not info then
		return false
	end
	local perm = EnsurePermanentData(info)
	if not ProfileRules.ConsumeReviveTalisman(perm) then
		return false
	end
	NotifyPermanentChange(player, perm, Config.PermanentItemId.StarterGearBox)
	return true
end

function Info.UpdatePermanentLoadout(player: Player, key: string, value: unknown): boolean
	local info = records[player]
	if not Info.IsActive(player) or not info then
		return false
	end
	local perm = EnsurePermanentData(info)
	if not ProfileRules.UpdatePermanentLoadout(perm, key, value) then
		return false
	end
	NotifyPermanentChange(player, perm, nil)
	return true
end

function Info.HasProcessedReceipt(player: Player, receiptId: string): boolean
	local info = records[player]
	return info ~= nil and ProfileRules.HasProcessedReceipt(info.permanentData, receiptId)
end

function Info.RecordProcessedReceipt(player: Player, receiptId: string): boolean
	local info = records[player]
	if not Info.IsActive(player) or not info then
		return false
	end
	local perm = EnsurePermanentData(info)
	if not ProfileRules.RecordProcessedReceipt(perm, receiptId) then
		return false
	end
	Info.MarkPlayerInfoChanged(player)
	return true
end

local function EnsureDiamondData(info: PlayerInfo): Config.DiamondSaveData
	local diamondData = info.diamondData
	if not diamondData then
		diamondData = Config.CreateDefaultDiamondData()
		info.diamondData = diamondData
	end
	return diamondData :: Config.DiamondSaveData
end

local function NotifyDiamondChange(player: Player, diamondData: Config.DiamondSaveData, resultPayload: Config.DiamondUpgradeResult?): ()
	SyncDiamondAttributes(player, diamondData)
	Info.MarkPlayerInfoChanged(player)
	Net.FireNotifyDiamondDataUpdated(player, SaveRules.CopyDiamondData(diamondData), resultPayload)
	ServerMsg.FirePlayerDiamondDataChanged(player)
end

function Info.GetDiamondData(player: Player): Config.DiamondSaveData?
	local info = records[player]
	if not info then
		return nil
	end
	return SaveRules.CopyDiamondData(info.diamondData)
end

function Info.FlushPendingDiamondRewards(player: Player): number
	local info = records[player]
	if not Info.IsActive(player) or not info then
		return 0
	end
	local diamondData = EnsureDiamondData(info)
	local granted = ProfileRules.FlushPendingDiamondRewards(diamondData)
	if granted > 0 then
		NotifyDiamondChange(player, diamondData, nil)
	end
	return granted
end

function Info.GrantSettlementDiamonds(
	player: Player,
	roundId: string,
	survivedNights: number,
	isNormalSettlement: boolean
): (boolean, number, boolean)
	local info = records[player]
	if not Info.IsActive(player) or not info then
		return false, 0, false
	end
	local diamondData = EnsureDiamondData(info)
	local amount, consumeFirst = ProfileRules.ComputeSettlementDiamondReward(
		survivedNights,
		isNormalSettlement,
		diamondData.firstSettlementClaimed == true
	)
	local applied = ProfileRules.ApplySettlementDiamondReward(diamondData, roundId, amount, consumeFirst)
	if not applied then
		return false, 0, false
	end
	NotifyDiamondChange(player, diamondData, nil)
	return true, amount, consumeFirst
end

function Info.QueuePendingSettlementDiamonds(
	player: Player,
	roundId: string,
	amount: number,
	consumeFirstClaim: boolean
): boolean
	local info = records[player]
	if not Info.IsActive(player) or not info then
		return false
	end
	local diamondData = EnsureDiamondData(info)
	if not ProfileRules.QueuePendingDiamondReward(diamondData, roundId, amount, consumeFirstClaim) then
		return false
	end
	Info.MarkPlayerInfoChanged(player)
	return true
end

function Info.PurchasePermanentUpgrade(
	player: Player,
	upgradeKey: Config.PermanentUpgradeKey,
	expectedLevel: number,
	requestId: string
): (boolean, string?, number?)
	local info = records[player]
	if not Info.IsActive(player) or not info then
		return false, "InactiveSession", nil
	end
	local diamondData = EnsureDiamondData(info)
	local ok, errCode, shortage = ProfileRules.ApplyPermanentUpgradePurchase(diamondData, upgradeKey, expectedLevel, requestId)
	local resultPayload: Config.DiamondUpgradeResult = {
		ok = ok,
		requestId = requestId,
		errorCode = errCode,
		shortage = shortage,
	}
	if ok then
		if errCode == "DuplicateRequest" then
			Net.FireNotifyDiamondDataUpdated(player, SaveRules.CopyDiamondData(diamondData), resultPayload)
		else
			NotifyDiamondChange(player, diamondData, resultPayload)
		end
	else
		Net.FireNotifyDiamondDataUpdated(player, SaveRules.CopyDiamondData(diamondData), resultPayload)
	end
	return ok, errCode, shortage
end

function Info.DebugAddDiamonds(player: Player, amount: number): boolean
	local info = records[player]
	if not Info.IsActive(player) or not info then
		return false
	end
	if type(amount) ~= "number" or amount ~= amount or amount < 1 or amount % 1 ~= 0 then
		return false
	end
	local diamondData = EnsureDiamondData(info)
	diamondData.diamonds = math.min(Config.DiamondTuning.MaxDiamonds, diamondData.diamonds + amount)
	NotifyDiamondChange(player, diamondData, nil)
	return true
end
function Info.Tick(player: Player, seconds: number): ()
	local info = records[player]
	if Info.IsActive(player) and info and ProfileRules.AddTime(info, seconds) then
		ProfileRules.Login(info, os.time())
		info.lastOnlineDate = Date(info.lastOnlineDateUTC)
		Info.MarkPlayerInfoChanged(player)
	end
end
Info.AddPlayerGameTime = Info.Tick
function Info.Freeze(player: Player): ()
	local session = sessions[player]
	if session then
		session.closing = true
	end
	player:SetAttribute("GameReady", false)
end
function Info.Save(player: Player): (boolean, string?)
	local info, session, currentStore = records[player], sessions[player], store
	if not info or not session or not currentStore then
		return false, "missingPlayer"
	end
	-- 在等待前不抓快照，兼容基础模块直接修改普通 PlayerInfo 的调用方式。
	while session.saving and not session.releasing do
		task.wait()
	end
	if sessions[player] ~= session or session.releasing then
		return false, "missingPlayer"
	end
	session.saving = true
	local revision = session.revision
	local snapshot = Info.CreatePlayerSaveInfoByPlayerInfo(info)
	local ok, reason = currentStore:Save(player.UserId, snapshot, revision)
	if ok then
		local current = Info.CreatePlayerSaveInfoByPlayerInfo(info)
		info.playerInfoChanged = session.revision ~= revision or not SaveRules.Equal(snapshot, current)
	end
	session.saving = false
	return ok, reason
end
function Info.RemovePlayerInfo(player: Player): ()
	local session = sessions[player]
	if session then
		if session.releasing then
			return
		end
		session.releasing = true
		while session.saving do
			task.wait()
		end
	end
	local currentStore = store
	if currentStore then
		currentStore:Release(player.UserId)
	end
	local existed = records[player] ~= nil
	records[player] = nil
	sessions[player] = nil
	if existed then
		Net.FireNotifyPlayerLeft(player.UserId)
	end
end
function Info.ResetSessionCoins(): ()
	if not Config.Player.Economy.SessionOnly then
		return
	end
	local startingCoins = GetSessionStartingCoins()
	for player, info in records do
		local session = sessions[player]
		if session and not session.closing and not session.releasing then
			info.coins = startingCoins
			player:SetAttribute("Coins", startingCoins)
			Info.SendPlayerInfo(player)
		end
	end
end
function Info.SetStartPlayerCount(count: number): ()
	if type(count) ~= "number" or count ~= count or count % 1 ~= 0 then
		return
	end
	startPlayerCount = math.clamp(count, 1, Config.LobbyTeam.PlayerCountLimit)
end
function Info.GetStartPlayerCount(): number
	return startPlayerCount
end
function Info.Reset(): ()
	assert(next(records) == nil and next(sessions) == nil, "Player data must be released before reset")
	store = nil
	startPlayerCount = Config.MatchStart.StudioDefaultPlayerCount
end
return Info
