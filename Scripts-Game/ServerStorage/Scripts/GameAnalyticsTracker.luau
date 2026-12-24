-- 游戏场景单局埋点追踪器：集中管理局内事件状态、去重、波次金币汇总与单局前 5 次引导计数
--!strict
local HttpService = game:GetService("HttpService")
local Shared = game:GetService("ReplicatedStorage").Scripts.Shared
local GameData = require(Shared.GameData)
local PersonalAbilityData = require(Shared.GameConfig.PersonalAbilityData) :: { [number]: { id: number, category: string, level: number } }
local Analytics = require(script.Parent.AnalyticsTool)
local Info = require(script.Parent.ServerGameInfo)

export type SellType = "Manual" | "Auto"
export type UpgradeType = "Personal" | "Carry" | "Weapon" | "Facility" | "BruteWeapon" | "BruteCarry"

type WaveCoinBucket = {
	Manual: number,
	Auto: number,
}

type DamageSourceRecord = {
	killerType: string,
	at: number,
}

type ActiveCrisisRecord = {
	waveId: number,
	crisisType: string,
}

local DAMAGE_SOURCE_TTL_SECONDS = 10
local GUIDE_STEP_MAX_COUNT = 5
local MAX_WAVE_ID = 7

local MONSTER_KILLER_TYPE_MAP: { [string]: string } = {
	MonsterA = "2",
	MonsterB = "3",
	MonsterC = "4",
}

local Tracker = {}
Tracker.__index = Tracker

export type Tracker = typeof(setmetatable(
	{} :: {
		roundKey: string,
		gameStarted: boolean,
		gameEnded: boolean,
		currentWaveId: number,
		enteredUsers: { [number]: boolean },
		leftUsers: { [number]: boolean },
		waveStartedUsers: { [string]: boolean },
		nightStartedWaves: { [number]: boolean },
		waveEndedWaves: { [number]: boolean },
		waveStartTimes: { [number]: number },
		deathCounts: { [number]: number },
		reviveCounts: { [number]: number },
		guideCounts: { [number]: { [string]: number } },
		waveCoins: { [number]: WaveCoinBucket },
		lastDamageSource: { [number]: DamageSourceRecord },
		activeCrises: { [string]: ActiveCrisisRecord },
		endedCrises: { [string]: boolean },
	},
	Tracker
))

function Tracker.new(): Tracker
	return setmetatable({
		roundKey = "",
		gameStarted = false,
		gameEnded = false,
		currentWaveId = 1,
		enteredUsers = {},
		leftUsers = {},
		waveStartedUsers = {},
		nightStartedWaves = {},
		waveEndedWaves = {},
		waveStartTimes = {},
		deathCounts = {},
		reviveCounts = {},
		guideCounts = {},
		waveCoins = {},
		lastDamageSource = {},
		activeCrises = {},
		endedCrises = {},
	}, Tracker)
end

function Tracker.ResolveWaveId(dayIndex: number): number
	return math.clamp(math.floor(dayIndex), 1, MAX_WAVE_ID)
end

function Tracker.FormatPotionCount(qualities: { number }): string
	local lowCount = 0
	local midCount = 0
	local highCount = 0
	for _, quality in qualities do
		if quality == 1 then
			lowCount += 1
		elseif quality == 2 then
			midCount += 1
		elseif quality == 3 then
			highCount += 1
		elseif quality > 3 then
			highCount += 1
		else
			lowCount += 1
		end
	end
	return string.format("%d:%d:%d", lowCount, midCount, highCount)
end

function Tracker.FormatPotionCountsMap(counts: { [number]: number }): string
	local lowCount = counts[1] or 0
	local midCount = counts[2] or 0
	local highCount = counts[3] or 0
	for quality, qty in counts do
		if quality > 3 then
			highCount += qty
		elseif quality < 1 then
			lowCount += qty
		end
	end
	return string.format("%d:%d:%d", lowCount, midCount, highCount)
end

function Tracker.GetRoundKey(self: Tracker): string
	return self.roundKey
end

function Tracker.GetCurrentWaveId(self: Tracker): number
	return self.currentWaveId
end

function Tracker.IsGameStarted(self: Tracker): boolean
	return self.gameStarted
end

function Tracker.SetCurrentWaveId(self: Tracker, dayIndex: number): number
	self.currentWaveId = Tracker.ResolveWaveId(dayIndex)
	return self.currentWaveId
end

function Tracker.ResetForRound(self: Tracker, roundKey: string): ()
	self.roundKey = roundKey
	self.gameStarted = false
	self.gameEnded = false
	self.currentWaveId = 1
	table.clear(self.enteredUsers)
	table.clear(self.leftUsers)
	table.clear(self.waveStartedUsers)
	table.clear(self.nightStartedWaves)
	table.clear(self.waveEndedWaves)
	table.clear(self.waveStartTimes)
	table.clear(self.deathCounts)
	table.clear(self.reviveCounts)
	table.clear(self.guideCounts)
	table.clear(self.waveCoins)
	table.clear(self.lastDamageSource)
	table.clear(self.activeCrises)
	table.clear(self.endedCrises)
end

local function PickRepresentativePlayer(players: { Player }, fallbackPlayer: Player?): Player?
	for _, player in players do
		if player.Parent and Info.IsActive(player) then
			return player
		end
	end
	if fallbackPlayer and Info.GetPlayerInfo(fallbackPlayer) ~= nil then
		return fallbackPlayer
	end
	for _, player in players do
		if Info.GetPlayerInfo(player) ~= nil then
			return player
		end
	end
	return fallbackPlayer
end

local function GetPlayerCoins(player: Player): number
	local info = Info.GetPlayerInfo(player)
	if info then
		return math.floor(info.coins)
	end
	return 0
end

local function ResolvePhaseString(phase: string): string
	return if phase == "Day" then "Day" else "Night"
end

function Tracker.ResolvePersonalBuyId(category: string, level: number): number
	if category == "weapon" then
		for _, row in GameData.GetAllWeapons() do
			if row.level == level then
				return row.id
			end
		end
		return level
	elseif category == "carryTool" then
		for _, row in GameData.GetAllCarryTools() do
			if row.level == level then
				return row.id
			end
		end
		return level
	else
		for _, row in PersonalAbilityData do
			if row.category == category and row.level == level then
				return row.id
			end
		end
		return level
	end
end

function Tracker.ResolveBruteBuyId(category: string, level: number): number
	if category == "weapon" then
		for _, row in GameData.GetAllBruteWeapons() do
			if row.level == level then
				return row.id
			end
		end
		return level
	else
		for _, row in GameData.GetAllBruteCarryTools() do
			if row.level == level then
				return row.id
			end
		end
		return level
	end
end

function Tracker.FlushWaveCoinsForPlayer(self: Tracker, player: Player, waveId: number): ()
	if not self.gameStarted or self.roundKey == "" then
		return
	end
	local uid = player.UserId
	local bucket = self.waveCoins[uid]
	if not bucket then
		return
	end
	local moneyCount = GetPlayerCoins(player)
	local resolvedWave = Tracker.ResolveWaveId(waveId)
	if bucket.Manual > 0 then
		Analytics.AddEvent(player, "GetCoin", {
			GameId = self.roundKey,
			WaveId = tostring(resolvedWave),
			SellType = "Manual",
			SellMoney = tostring(math.floor(bucket.Manual)),
			MoneyCount = tostring(moneyCount),
		})
	end
	if bucket.Auto > 0 then
		Analytics.AddEvent(player, "GetCoin", {
			GameId = self.roundKey,
			WaveId = tostring(resolvedWave),
			SellType = "Auto",
			SellMoney = tostring(math.floor(bucket.Auto)),
			MoneyCount = tostring(moneyCount),
		})
	end
	self.waveCoins[uid] = nil
end

function Tracker.FlushWaveCoinsAll(self: Tracker, players: { Player }, waveId: number): ()
	for _, player in players do
		self:FlushWaveCoinsForPlayer(player, waveId)
	end
end

function Tracker.RecordGameStart(self: Tracker, roundKey: string, activePlayers: { Player }): ()
	if #activePlayers == 0 then
		return
	end
	if self.roundKey ~= roundKey then
		self:ResetForRound(roundKey)
	end
	if self.gameStarted then
		return
	end
	local rep = PickRepresentativePlayer(activePlayers, nil)
	if not rep then
		return
	end
	self.gameStarted = true
	self.currentWaveId = 1
	Analytics.AddEvent(rep, "GameStart", {
		GameId = self.roundKey,
		StartPlayerNum = tostring(#activePlayers),
	})
	for _, player in activePlayers do
		self:RecordGameEnter(player, 1, #activePlayers)
	end
end

function Tracker.RecordGameEnter(self: Tracker, player: Player, dayIndex: number, currentPlayerCount: number?): ()
	if not self.gameStarted or self.roundKey == "" then
		return
	end
	local uid = player.UserId
	if self.enteredUsers[uid] then
		return
	end
	if Info.GetPlayerInfo(player) == nil then
		return
	end
	self.enteredUsers[uid] = true
	local waveId = Tracker.ResolveWaveId(dayIndex)
	self.currentWaveId = waveId
	Analytics.AddEvent(player, "GameEnter", {
		GameId = self.roundKey,
		WaveId = tostring(waveId),
		GameMoney = tostring(GetPlayerCoins(player)),
	})
	local playerNum = currentPlayerCount or 1
	self:RecordWaveStartForPlayer(player, waveId, playerNum)
end

function Tracker.RecordWaveStartForPlayer(self: Tracker, player: Player, dayIndex: number, playerNum: number): ()
	if not self.gameStarted or self.roundKey == "" then
		return
	end
	local waveId = Tracker.ResolveWaveId(dayIndex)
	local key = string.format("%d:%d", waveId, player.UserId)
	if self.waveStartedUsers[key] then
		return
	end
	if Info.GetPlayerInfo(player) == nil then
		return
	end
	if self.waveStartTimes[waveId] == nil then
		self.waveStartTimes[waveId] = os.clock()
	end
	self.waveStartedUsers[key] = true
	self.currentWaveId = waveId
	Analytics.AddEvent(player, "WaveStart", {
		GameId = self.roundKey,
		WaveId = tostring(waveId),
		PlayerNum = tostring(playerNum),
		GameMoney = tostring(GetPlayerCoins(player)),
	})
end

function Tracker.RecordWaveStartForAll(self: Tracker, dayIndex: number, activePlayers: { Player }): ()
	if not self.gameStarted or self.roundKey == "" then
		return
	end
	local waveId = Tracker.ResolveWaveId(dayIndex)
	self.currentWaveId = waveId
	if self.waveStartTimes[waveId] == nil then
		self.waveStartTimes[waveId] = os.clock()
	end
	local playerNum = #activePlayers
	for _, player in activePlayers do
		self:RecordWaveStartForPlayer(player, waveId, playerNum)
	end
end

function Tracker.RecordNightStart(self: Tracker, dayIndex: number, activePlayers: { Player }, producedCount: number): ()
	if not self.gameStarted or self.roundKey == "" then
		return
	end
	local waveId = Tracker.ResolveWaveId(dayIndex)
	self.currentWaveId = waveId
	if self.nightStartedWaves[waveId] then
		return
	end
	local rep = PickRepresentativePlayer(activePlayers, nil)
	if not rep then
		return
	end
	self.nightStartedWaves[waveId] = true
	Analytics.AddEvent(rep, "NightStart", {
		GameId = self.roundKey,
		WaveId = tostring(waveId),
		PlayerNum = tostring(#activePlayers),
		ProducedCount = tostring(math.floor(producedCount)),
	})
end

function Tracker.RecordWaveEnd(
	self: Tracker,
	dayIndex: number,
	activePlayers: { Player },
	endType: number,
	producedCount: number,
	fallbackPlayer: Player?,
	overridePlayerNum: number?
): ()
	if not self.gameStarted or self.roundKey == "" then
		return
	end
	local waveId = Tracker.ResolveWaveId(dayIndex)
	if self.waveEndedWaves[waveId] then
		return
	end
	self:FlushWaveCoinsAll(activePlayers, waveId)
	local rep = PickRepresentativePlayer(activePlayers, fallbackPlayer)
	if not rep then
		return
	end
	self.waveEndedWaves[waveId] = true
	local startAt = self.waveStartTimes[waveId]
	local waveTime = if startAt then math.floor(math.max(0, os.clock() - startAt)) else 0
	local playerNum = if overridePlayerNum ~= nil then overridePlayerNum else #activePlayers
	Analytics.AddEvent(rep, "WaveEnd", {
		GameId = self.roundKey,
		WaveId = tostring(waveId),
		PlayerNum = tostring(playerNum),
		WaveTime = tostring(waveTime),
		EndType = tostring(endType),
		ProducedCount = tostring(math.floor(producedCount)),
	})
end

function Tracker.RecordCrisisStart(self: Tracker, crisisKey: string, dayIndex: number, crisisType: string, activePlayers: { Player }): ()
	if not self.gameStarted or self.roundKey == "" then
		return
	end
	if self.activeCrises[crisisKey] then
		return
	end
	local rep = PickRepresentativePlayer(activePlayers, nil)
	if not rep then
		return
	end
	local waveId = Tracker.ResolveWaveId(dayIndex)
	self.activeCrises[crisisKey] = {
		waveId = waveId,
		crisisType = crisisType,
	}
	self.endedCrises[crisisKey] = nil
	Analytics.AddEvent(rep, "CrisisStart", {
		GameId = self.roundKey,
		WaveId = tostring(waveId),
		CrisisType = crisisType,
	})
end

function Tracker.RecordCrisisEnd(self: Tracker, crisisKey: string, result: "Resolved" | "Failed", activePlayers: { Player }): ()
	if not self.gameStarted or self.roundKey == "" then
		return
	end
	local record = self.activeCrises[crisisKey]
	if not record or self.endedCrises[crisisKey] then
		return
	end
	local rep = PickRepresentativePlayer(activePlayers, nil)
	self.endedCrises[crisisKey] = true
	self.activeCrises[crisisKey] = nil
	if not rep then
		return
	end
	local params: { [string]: string } = {
		GameId = self.roundKey,
		WaveId = tostring(record.waveId),
		CrisisType = record.crisisType,
		Result = result,
	}
	Analytics.AddEvent(rep, "CrisisEnd", params)
end

function Tracker.FlushActiveCrisesAsFailed(self: Tracker, activePlayers: { Player }): ()
	local keys: { string } = {}
	for key in self.activeCrises do
		table.insert(keys, key)
	end
	for _, key in keys do
		self:RecordCrisisEnd(key, "Failed", activePlayers)
	end
end

function Tracker.RecordMonsterDamage(self: Tracker, player: Player, monsterKind: string): ()
	local mapped = MONSTER_KILLER_TYPE_MAP[monsterKind] or "unknown"
	self.lastDamageSource[player.UserId] = {
		killerType = mapped,
		at = os.clock(),
	}
end

function Tracker.RecordPlayerDied(self: Tracker, player: Player, dayIndex: number, phase: string): ()
	if not self.gameStarted or self.roundKey == "" then
		return
	end
	local uid = player.UserId
	local nextCount = (self.deathCounts[uid] or 0) + 1
	self.deathCounts[uid] = nextCount
	local record = self.lastDamageSource[uid]
	local killerType = "0"
	if record and (os.clock() - record.at) <= DAMAGE_SOURCE_TTL_SECONDS then
		killerType = record.killerType
	end
	self.lastDamageSource[uid] = nil
	local waveId = Tracker.ResolveWaveId(dayIndex)
	Analytics.AddEvent(player, "Die", {
		GameId = self.roundKey,
		WaveId = tostring(waveId),
		Count = tostring(nextCount),
		KillerType = killerType,
		Phase = ResolvePhaseString(phase),
	})
end

function Tracker.RecordPlayerRevived(self: Tracker, player: Player, dayIndex: number, reviveType: string): ()
	if not self.gameStarted or self.roundKey == "" then
		return
	end
	local uid = player.UserId
	local nextCount = (self.reviveCounts[uid] or 0) + 1
	self.reviveCounts[uid] = nextCount
	local waveId = Tracker.ResolveWaveId(dayIndex)
	Analytics.AddEvent(player, "Revive", {
		GameId = self.roundKey,
		WaveId = tostring(waveId),
		Count = tostring(nextCount),
		ReviveType = reviveType,
	})
end

function Tracker.RecordGuideStep(
	self: Tracker,
	player: Player,
	eventName: string,
	dayIndex: number,
	extraParams: { [string]: string }?
): ()
	if not self.gameStarted or self.roundKey == "" then
		return
	end
	local uid = player.UserId
	local perUser = self.guideCounts[uid]
	if not perUser then
		perUser = {}
		self.guideCounts[uid] = perUser
	end
	local nextCount = (perUser[eventName] or 0) + 1
	if nextCount > GUIDE_STEP_MAX_COUNT then
		return
	end
	perUser[eventName] = nextCount
	local waveId = Tracker.ResolveWaveId(dayIndex)
	local params: { [string]: string } = {
		Count = tostring(nextCount),
		GameId = self.roundKey,
		WaveId = tostring(waveId),
	}
	if extraParams then
		for k, v in extraParams do
			params[k] = v
		end
	end
	Analytics.AddEvent(player, eventName, params)
end

function Tracker.RecordSellPotion(
	self: Tracker,
	representativePlayer: Player?,
	dayIndex: number,
	potionCountStr: string,
	activePlayers: { Player }
): string
	local saleId = HttpService:GenerateGUID(false)
	if not self.gameStarted or self.roundKey == "" then
		return saleId
	end
	local rep = if representativePlayer and Info.GetPlayerInfo(representativePlayer) ~= nil
		then representativePlayer
		else PickRepresentativePlayer(activePlayers, nil)
	if not rep then
		return saleId
	end
	local waveId = Tracker.ResolveWaveId(dayIndex)
	Analytics.AddEvent(rep, "SellPotion", {
		GameId = self.roundKey,
		WaveId = tostring(waveId),
		SaleId = saleId,
		PotionCount = potionCountStr,
	})
	return saleId
end

function Tracker.AccumulateCoin(self: Tracker, player: Player, sellType: SellType, amount: number): ()
	if not self.gameStarted or self.roundKey == "" or amount <= 0 then
		return
	end
	local uid = player.UserId
	local bucket = self.waveCoins[uid]
	if not bucket then
		bucket = { Manual = 0, Auto = 0 }
		self.waveCoins[uid] = bucket
	end
	if sellType == "Auto" then
		bucket.Auto += amount
	else
		bucket.Manual += amount
	end
end

function Tracker.RecordBuyUpgrade(
	self: Tracker,
	player: Player,
	dayIndex: number,
	upgradeType: UpgradeType,
	buyId: number,
	lv: number,
	coinCost: number
): ()
	if not self.gameStarted or self.roundKey == "" then
		return
	end
	local waveId = Tracker.ResolveWaveId(dayIndex)
	local params: { [string]: string } = {
		GameId = self.roundKey,
		WaveId = tostring(waveId),
		Type = upgradeType,
		BuyId = tostring(buyId),
		Lv = tostring(lv),
		CoinCost = tostring(math.floor(coinCost)),
	}
	Analytics.AddEvent(player, "BuyUpgrade", params)
end

function Tracker.RecordPlayerLeaveEarly(
	self: Tracker,
	player: Player,
	dayIndex: number,
	gemCount: number,
	remainingActivePlayers: { Player },
	survivedNights: number,
	producedCount: number
): ()
	if not self.gameStarted or self.roundKey == "" then
		return
	end
	local uid = player.UserId
	local waveId = Tracker.ResolveWaveId(dayIndex)
	if self.enteredUsers[uid] and not self.leftUsers[uid] then
		self:FlushWaveCoinsForPlayer(player, waveId)
		self.leftUsers[uid] = true
		Analytics.AddEvent(player, "GameLeave", {
			GameId = self.roundKey,
			WaveId = tostring(waveId),
			EndType = "1",
			GemCount = tostring(math.floor(gemCount)),
		})
	end
	if #remainingActivePlayers == 0 and not self.gameEnded then
		self:FlushActiveCrisesAsFailed({ player })
		self:RecordWaveEnd(waveId, { player }, 1, producedCount, player, 0)
		self.gameEnded = true
		Analytics.AddEvent(player, "GameEnd", {
			GameId = self.roundKey,
			PlayerNum = "0",
			WaveId = tostring(waveId),
			EndType = "1",
			SurvivedNights = tostring(math.floor(survivedNights)),
			ProducedCount = tostring(math.floor(producedCount)),
		})
	end
end

function Tracker.RecordSettlement(
	self: Tracker,
	outcome: "Victory" | "Defeat",
	dayIndex: number,
	survivedNights: number,
	producedCount: number,
	memberPlayers: { Player },
	getGemCountForPlayer: (player: Player) -> number
): ()
	if not self.gameStarted or self.roundKey == "" or self.gameEnded then
		return
	end
	local waveId = Tracker.ResolveWaveId(dayIndex)
	local endType = if outcome == "Victory" then 2 else 3
	local endTypeStr = tostring(endType)
	self:FlushActiveCrisesAsFailed(memberPlayers)
	self:RecordWaveEnd(waveId, memberPlayers, endType, producedCount, memberPlayers[1], #memberPlayers)
	for _, player in memberPlayers do
		local uid = player.UserId
		if self.enteredUsers[uid] and not self.leftUsers[uid] then
			self.leftUsers[uid] = true
			Analytics.AddEvent(player, "GameLeave", {
				GameId = self.roundKey,
				WaveId = tostring(waveId),
				EndType = endTypeStr,
				GemCount = tostring(math.floor(getGemCountForPlayer(player))),
			})
		end
	end
	local rep = PickRepresentativePlayer(memberPlayers, memberPlayers[1])
	if rep then
		self.gameEnded = true
		Analytics.AddEvent(rep, "GameEnd", {
			GameId = self.roundKey,
			PlayerNum = tostring(#memberPlayers),
			WaveId = tostring(waveId),
			EndType = endTypeStr,
			SurvivedNights = tostring(math.floor(survivedNights)),
			ProducedCount = tostring(math.floor(producedCount)),
		})
	end
end

return Tracker
