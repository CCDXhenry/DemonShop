-- 特殊恐怖事件服务端总控：装配昼夜时钟、浓雾追猎、墙壁法阵、尸体变异/怪物蛋、共用怪物框架与调试入口
--!strict
local NightFilm = require(script.Parent.NightFilm)
local HttpService = game:GetService("HttpService")
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local Shared = ReplicatedStorage.Scripts.Shared
local Config = require(Shared.GameConfig)
local Types = require(Shared.GameTypes)
local Lifecycle = require(Shared.LifecycleTool)
local HorrorTypes = require(Shared.HorrorTypes)
local HorrorRules = require(Shared.HorrorRules)
local HorrorNet = require(Shared.HorrorNet)
local NetMsg = require(Shared.NetMsg)
local ProfileRules = require(Shared.PlayerProfileRules)
local SettlementRules = require(Shared.SettlementRules)
local CollisionGroups = require(script.Parent.Parent.CollisionGroups)
local ServerChat = require(script.Parent.Parent.ServerGameManager.ServerPlayerChatCommandManager)
local ServerGameInfo = require(script.Parent.Parent.ServerGameInfo)
local QuickCommandService = require(script.Parent.Parent.QuickCommandService)
local HorrorZoneService = require(script.Parent.HorrorZoneService)
local MonsterCore = require(script.Parent.MonsterCore)
local DayNightClock = require(script.Parent.DayNightClock)
local FogHuntEvent = require(script.Parent.FogHuntEvent)
local WallRitualEvent = require(script.Parent.WallRitualEvent)
local CorpseEggEvent = require(script.Parent.CorpseEggEvent)
local HorrorDebugService = require(script.Parent.HorrorDebugService)

local HorrorManager = {}
HorrorManager.__index = HorrorManager

export type Host = {
	runtime: Folder,
	getActivePlayers: () -> { Player },
	isPlayerPaintingTable: (player: Player) -> boolean,
	releasePlayer: (player: Player) -> (),
	reserveMutatingBody: (allowFallbackBody: boolean?) -> (Types.Item?, CorpseEggEvent.SourceCage?),
	destroyMutatingBody: (itemId: string) -> (),
	stowMutatingBody: (itemId: string) -> (),
	rescueMutatingBody: (itemId: string, dropPosition: Vector3) -> boolean,
	onPlayerDisplaced: ((player: Player, position: Vector3) -> ())?,
	getRoundMetrics: () -> (number, number),
	returnPlayerToLobby: ((player: Player) -> ())?,
	resetSession: () -> (),
	resetSessionCoins: () -> (),
	onMilestoneChanged: (() -> ())?,
	onMatchSettled: (() -> ())?,
	onPersonalDefeat: ((player: Player) -> ())?,
	onRoundReset: (() -> ())?,
	analytics: {
		recordGameStart: (roundKey: string, activePlayers: { Player }) -> (),
		recordWaveStartAll: (dayIndex: number, activePlayers: { Player }) -> (),
		recordNightStart: (dayIndex: number, activePlayers: { Player }, producedCount: number) -> (),
		recordWaveEnd: (dayIndex: number, activePlayers: { Player }, endType: number, producedCount: number) -> (),
		recordCrisisStart: (crisisKey: string, dayIndex: number, crisisType: string, activePlayers: { Player }) -> (),
		recordCrisisEnd: (crisisKey: string, result: "Resolved" | "Failed", activePlayers: { Player }) -> (),
		recordMonsterDamage: (player: Player, monsterKind: string) -> (),
		recordPlayerDied: (player: Player, dayIndex: number, phase: string) -> (),
		recordPlayerRevived: (player: Player, dayIndex: number, reviveType: string) -> (),
		recordSettlement: (
			outcome: "Victory" | "Defeat",
			dayIndex: number,
			survivedNights: number,
			producedCount: number,
			memberPlayers: { Player },
			getGemCountForPlayer: (player: Player) -> number
		) -> (),
	}?,
}

type PlayerDiamondState = {
	roundKey: string,
	amount: number,
	grantedAmount: number,
	consumeFirst: boolean,
	syncState: HorrorTypes.DiamondRewardSyncState,
	survivedNights: number,
	isNormal: boolean,
	grantedInMemory: boolean,
	settledRecordExists: boolean,
	persistInFlight: boolean?,
	lastRetryAt: number?,
}

type PlayerSettlementEntry = {
	state: SettlementRules.SettlementState,
	isPersonalDefeat: boolean,
}

export type Manager = typeof(setmetatable({} :: {
	host: Host,
	scope: Lifecycle.Lifecycle,
	monsterCore: MonsterCore.Core,
	clock: DayNightClock.Clock,
	fog: FogHuntEvent.Event,
	ritual: WallRitualEvent.Event,
	egg: CorpseEggEvent.Event,
	nightCrisisCount: number,
	nextScheduleCheckAt: number,
	cooldownUntil: number,
	wasActiveCrisis: boolean,
	lastDebugBroadcastAt: number,
	hitboxDebugPlayers: { [Player]: boolean },
	debugHost: HorrorDebugService.Host,
	settlement: SettlementRules.SettlementState?,
	playerSettlements: { [number]: PlayerSettlementEntry },
	settlementRoundSeq: number,
	settlementResetInFlight: boolean,
	currentRoundKey: string,
	playerDiamondStates: { [number]: PlayerDiamondState },
	soulSearchMissCount: number,
	destroyed: boolean,
}, HorrorManager))

local function BuildBlockedReasons(self: Manager): { HorrorTypes.BlockReason }
	local reasons: { HorrorTypes.BlockReason } = {}
	for _, r in self.ritual:GetBlockReasons() do
		table.insert(reasons, r)
	end
	for _, r in self.egg:GetBlockReasons() do
		table.insert(reasons, r)
	end
	return reasons
end

local function BuildDebugPlayers(self: Manager): { HorrorTypes.DebugMonitorEntry }
	local list: { HorrorTypes.DebugMonitorEntry } = {}
	for _, player in self.host.getActivePlayers() do
		local root = if player.Character then player.Character:FindFirstChild("HumanoidRootPart") else nil
		local pos = if root and root:IsA("BasePart") then root.Position else Vector3.zero
		local st = self.fog:GetPlayerState(player)
		table.insert(list, {
			userId = player.UserId,
			name = player.Name,
			zone = HorrorZoneService.ClassifyPosition(pos),
			danger = math.round(st.dangerSeconds * 10) / 10,
			safeHide = math.round(st.safeHideSeconds * 10) / 10,
			dead = self.clock:IsPlayerDead(player),
		})
	end
	return list
end

local function StopActiveThreats(self: Manager): ()
	NightFilm.Stop(true)
	self.fog:StopNight(true)
	self.ritual:ClearAll(true)
	self.egg:ClearAll(true)
	self.monsterCore:ClearAll()
	self.nightCrisisCount = 0
	self.nextScheduleCheckAt = 0
	self.cooldownUntil = 0
	self.wasActiveCrisis = false
end

local function BuildSettlementSnapshot(
	state: SettlementRules.SettlementState,
	now: number,
	rewardState: PlayerDiamondState?,
	isPersonalDefeat: boolean?
): HorrorTypes.SettlementSnapshot
	return {
		roundId = state.roundId,
		outcome = state.outcome,
		stage = state.stage,
		survivedDays = state.survivedDays,
		durationSeconds = state.durationSeconds,
		producedCount = state.producedCount,
		memberUserIds = table.clone(state.memberUserIds),
		agreedUserIds = SettlementRules.GetAgreedUserIds(state),
		countdownEndsAt = state.countdownEndsAt,
		serverNow = now,
		settlementRoundKey = if rewardState then rewardState.roundKey else nil,
		diamondReward = if rewardState and rewardState.syncState == "Confirmed" then rewardState.amount else nil,
		rewardSyncState = if rewardState then rewardState.syncState else nil,
		isPersonalDefeat = isPersonalDefeat == true,
	}
end

local function SendSettlementStateToPlayer(self: Manager, player: Player, now: number): ()
	if not player.Parent then
		return
	end
	local uid = player.UserId
	local personal = self.playerSettlements[uid]
	if personal then
		HorrorNet.FireNotify(player, {
			kind = "SettlementState",
			settlement = BuildSettlementSnapshot(personal.state, now, self.playerDiamondStates[uid], personal.isPersonalDefeat),
		})
		return
	end
	local state = self.settlement
	if not state then
		return
	end
	HorrorNet.FireNotify(player, {
		kind = "SettlementState",
		settlement = BuildSettlementSnapshot(state, now, self.playerDiamondStates[uid], false),
	})
end

local function BroadcastSettlementState(self: Manager, now: number): ()
	local state = self.settlement
	if not state then
		return
	end
	for _, player in Players:GetPlayers() do
		if self.playerSettlements[player.UserId] == nil then
			SendSettlementStateToPlayer(self, player, now)
		end
	end
end

local function ResetSettlementToPlayable(self: Manager, now: number): ()
	self.settlement = nil
	self.settlementResetInFlight = false
	if self.clock.phase == "Settling" then
		local ok, err = pcall(function(): boolean
			self.clock:ExecuteSettlementReset(now)
			return true
		end)
		if not ok then
			warn("[HorrorManager] Failed to exit Settling phase:", err)
		end
	end
end

local function PersistPlayerSettlementDiamonds(self: Manager, player: Player, entry: PlayerDiamondState): ()
	if entry.persistInFlight or not player.Parent or self.destroyed then
		return
	end
	entry.persistInFlight = true
	local ok, err = pcall(function(): boolean
		if not entry.grantedInMemory then
			if entry.settledRecordExists then
				local delta = math.max(0, entry.amount - entry.grantedAmount)
				local deltaApplied = ServerGameInfo.GrantSettlementDiamondDelta(
					player,
					entry.roundKey,
					delta,
					entry.consumeFirst
				)
				if deltaApplied or ServerGameInfo.IsActive(player) then
					entry.grantedAmount = entry.amount
					entry.grantedInMemory = true
				end
			else
				local applied, amount, consumeFirst = ServerGameInfo.GrantSettlementDiamonds(
					player,
					entry.roundKey,
					entry.survivedNights,
					entry.isNormal
				)
				if applied then
					entry.amount = amount
					entry.grantedAmount = amount
					entry.consumeFirst = consumeFirst
					entry.settledRecordExists = true
					entry.grantedInMemory = true
				elseif ServerGameInfo.IsActive(player) then
					-- roundId 已记录时视为已入账（防重），继续尝试存盘确认
					entry.settledRecordExists = true
					entry.grantedInMemory = true
				end
			end
		end
		local savedOk = false
		if ServerGameInfo.IsActive(player) then
			savedOk = ServerGameInfo.Save(player)
		end
		if self.destroyed or not player.Parent then
			return false
		end
		if self.currentRoundKey ~= entry.roundKey then
			return false
		end
		if savedOk then
			entry.syncState = "Confirmed"
		else
			entry.syncState = "Failed"
		end
		SendSettlementStateToPlayer(self, player, workspace:GetServerTimeNow())
		return true
	end)
	entry.persistInFlight = false
	if not ok then
		warn("[HorrorManager] PersistPlayerSettlementDiamonds failed:", err)
	end
end

local function SettleEarlyLeaveForPlayer(self: Manager, player: Player): ()
	if self.settlement ~= nil then
		return
	end
	local uid = player.UserId
	if self.playerDiamondStates[uid] ~= nil then
		return
	end
	if not ServerGameInfo.IsActive(player) then
		return
	end
	local survivedNights = SettlementRules.ComputeSurvivedDays(self.clock.dayIndex)
	local roundKey = self.currentRoundKey
	local dData = ServerGameInfo.GetDiamondData(player)
	local firstClaimed = if dData then dData.firstSettlementClaimed == true else false
	local previewAmount, previewConsumeFirst = ProfileRules.ComputeSettlementDiamondReward(survivedNights, false, firstClaimed)
	if previewAmount <= 0 and not previewConsumeFirst then
		-- 0 钻提前离场不写入 settledRoundIds，避免后续同局正常结算补差被查重吞掉
		self.playerDiamondStates[uid] = {
			roundKey = roundKey,
			amount = 0,
			grantedAmount = 0,
			consumeFirst = false,
			syncState = "Confirmed",
			survivedNights = survivedNights,
			isNormal = false,
			grantedInMemory = false,
			settledRecordExists = false,
			persistInFlight = false,
			lastRetryAt = nil,
		}
		return
	end
	local applied, amount, consumeFirst = ServerGameInfo.GrantSettlementDiamonds(player, roundKey, survivedNights, false)
	self.playerDiamondStates[uid] = {
		roundKey = roundKey,
		amount = amount,
		grantedAmount = if applied then amount else 0,
		consumeFirst = consumeFirst,
		syncState = if applied then "Confirmed" else "Failed",
		survivedNights = survivedNights,
		isNormal = false,
		grantedInMemory = applied,
		settledRecordExists = applied,
		persistInFlight = false,
		lastRetryAt = nil,
	}
end

local function BeginSettlementReset(self: Manager, now: number): ()
	local state = self.settlement
	if not state or self.settlementResetInFlight then
		return
	end
	state.stage = "Resetting"
	state.countdownEndsAt = nil
	self.settlementResetInFlight = true
	local expectedRoundId = state.roundId
	BroadcastSettlementState(self, now)

	task.delay(0.25, function(): ()
		if self.destroyed or not self.settlement or self.settlement.roundId ~= expectedRoundId then
			self.settlementResetInFlight = false
			return
		end
		local ok, err = pcall(function(): boolean
			self.clock:ExecuteSettlementReset(workspace:GetServerTimeNow())
			return true
		end)
		if ok then
			self.settlement = nil
			self.settlementResetInFlight = false
			HorrorNet.Broadcast({ kind = "SettlementResetReady" })
		else
			warn("[HorrorManager] Settlement reset failed:", err)
			if self.settlement and self.settlement.roundId == expectedRoundId then
				self.settlement.stage = "Waiting"
				self.settlementResetInFlight = false
				HorrorNet.Broadcast({
					kind = "SettlementResetFailed",
					settlement = BuildSettlementSnapshot(self.settlement, workspace:GetServerTimeNow(), nil),
				})
			else
				self.settlementResetInFlight = false
			end
		end
	end)
end

local function EnsurePlayerDiamondStateForSettlement(
	self: Manager,
	player: Player,
	roundKey: string,
	survivedDays: number
): PlayerDiamondState?
	local uid = player.UserId
	local existing = self.playerDiamondStates[uid]
	if not existing then
		local dData = ServerGameInfo.GetDiamondData(player)
		local firstClaimed = if dData then dData.firstSettlementClaimed == true else false
		local previewAmount, consumeFirst = ProfileRules.ComputeSettlementDiamondReward(survivedDays, true, firstClaimed)
		local entry: PlayerDiamondState = {
			roundKey = roundKey,
			amount = previewAmount,
			grantedAmount = 0,
			consumeFirst = consumeFirst,
			syncState = "Syncing",
			survivedNights = survivedDays,
			isNormal = true,
			grantedInMemory = false,
			settledRecordExists = false,
			persistInFlight = false,
			lastRetryAt = nil,
		}
		self.playerDiamondStates[uid] = entry
		return entry
	elseif existing.roundKey == roundKey and not existing.isNormal then
		local dData = ServerGameInfo.GetDiamondData(player)
		local firstClaimed = if dData then dData.firstSettlementClaimed == true else false
		local targetAmount, targetConsumeFirst = ProfileRules.ComputeSettlementDiamondReward(survivedDays, true, firstClaimed)
		if targetAmount > existing.grantedAmount or targetConsumeFirst then
			existing.isNormal = true
			existing.survivedNights = survivedDays
			existing.amount = math.max(existing.grantedAmount, targetAmount)
			existing.consumeFirst = existing.consumeFirst or targetConsumeFirst
			existing.syncState = "Syncing"
			existing.grantedInMemory = false
			return existing
		end
	end
	return nil
end

local function TriggerPersonalDefeat(self: Manager, player: Player, now: number): ()
	if self.settlement ~= nil or not player.Parent then
		return
	end
	local uid = player.UserId
	if self.playerSettlements[uid] ~= nil then
		return
	end

	local startedAt, producedCount = self.host.getRoundMetrics()
	local durationSeconds = if startedAt > 0 then math.max(0, now - startedAt) else 0
	local survivedDays = SettlementRules.ComputeOutcomeSurvivedDays(self.clock.dayIndex, "Defeat", HorrorRules.SurvivalDays)

	local memberUserIds: { number } = {}
	local hasSelf = false
	for _, p in self.host.getActivePlayers() do
		table.insert(memberUserIds, p.UserId)
		if p.UserId == uid then
			hasSelf = true
		end
	end
	if not hasSelf then
		table.insert(memberUserIds, uid)
	end

	self.settlementRoundSeq += 1
	local roundKey = self.currentRoundKey
	local state = SettlementRules.CreateState(
		self.settlementRoundSeq,
		"Defeat",
		survivedDays,
		durationSeconds,
		producedCount,
		memberUserIds
	)
	self.playerSettlements[uid] = {
		state = state,
		isPersonalDefeat = true,
	}

	local diamondEntry = EnsurePlayerDiamondStateForSettlement(self, player, roundKey, survivedDays)
	SendSettlementStateToPlayer(self, player, now)
	if diamondEntry then
		self.scope:Spawn(function(): ()
			PersistPlayerSettlementDiamonds(self, player, diamondEntry)
		end)
	end
	if self.host.onPersonalDefeat then
		self.host.onPersonalDefeat(player)
	end
end

local function TriggerSettlement(self: Manager, outcome: SettlementRules.SettlementOutcome, now: number): boolean
	if self.settlement ~= nil then
		return false
	end
	if not self.clock:EnterSettling(now) then
		return false
	end
	StopActiveThreats(self)

	local startedAt, producedCount = self.host.getRoundMetrics()
	local durationSeconds = if startedAt > 0 then math.max(0, now - startedAt) else 0
	local survivedDays = SettlementRules.ComputeOutcomeSurvivedDays(self.clock.dayIndex, outcome, HorrorRules.SurvivalDays)

	local memberUserIds: { number } = {}
	for _, p in self.host.getActivePlayers() do
		table.insert(memberUserIds, p.UserId)
	end
	if #memberUserIds == 0 then
		for _, p in Players:GetPlayers() do
			if p.Parent then
				table.insert(memberUserIds, p.UserId)
			end
		end
	end

	self.settlementRoundSeq += 1
	local roundKey = self.currentRoundKey
	local pendingPersists: { { player: Player, entry: PlayerDiamondState } } = {}
	for _, uid in memberUserIds do
		if self.playerSettlements[uid] ~= nil then
			continue
		end
		local player = Players:GetPlayerByUserId(uid)
		if not player then
			continue
		end
		local entry = EnsurePlayerDiamondStateForSettlement(self, player, roundKey, survivedDays)
		if entry then
			table.insert(pendingPersists, { player = player, entry = entry })
		end
	end
	self.settlement = SettlementRules.CreateState(
		self.settlementRoundSeq,
		outcome,
		survivedDays,
		durationSeconds,
		producedCount,
		memberUserIds
	)
	self.settlementResetInFlight = false
	if self.host.analytics then
		local memberPlayers: { Player } = {}
		for _, uid in memberUserIds do
			local p = Players:GetPlayerByUserId(uid)
			if p then
				table.insert(memberPlayers, p)
			end
		end
		local waveId = if outcome == "Victory" then HorrorRules.SurvivalDays else math.clamp(self.clock.dayIndex, 1, HorrorRules.SurvivalDays)
		self.host.analytics.recordSettlement(outcome, waveId, survivedDays, producedCount, memberPlayers, function(p: Player): number
			local dState = self.playerDiamondStates[p.UserId]
			return if dState then dState.amount else 0
		end)
	end
	BroadcastSettlementState(self, now)
	for _, item in pendingPersists do
		self.scope:Spawn(function(): ()
			PersistPlayerSettlementDiamonds(self, item.player, item.entry)
		end)
	end
	if self.host.onMatchSettled then
		self.host.onMatchSettled()
	end
	return true
end

function HorrorManager.new(host: Host): Manager
	CollisionGroups.InitHorror()
	local scope = Lifecycle.new()
	local self = setmetatable({
		host = host,
		scope = scope,
		monsterCore = nil :: any,
		clock = nil :: any,
		fog = nil :: any,
		ritual = nil :: any,
		egg = nil :: any,
		nightCrisisCount = 0,
		nextScheduleCheckAt = 0,
		cooldownUntil = 0,
		wasActiveCrisis = false,
		lastDebugBroadcastAt = 0,
		hitboxDebugPlayers = {},
		debugHost = nil :: any,
		settlement = nil,
		playerSettlements = {},
		settlementRoundSeq = 0,
		settlementResetInFlight = false,
		currentRoundKey = HttpService:GenerateGUID(false),
		playerDiamondStates = {},
		soulSearchMissCount = 0,
		destroyed = false,
	}, HorrorManager)

	local function IsPlayerDead(player: Player): boolean
		return self.clock:IsPlayerDead(player)
	end
	local function IsPlayerAlive(player: Player): boolean
		if player:GetAttribute("OpeningActive") then return false end
		return not self.clock:IsPlayerDead(player)
	end

	self.monsterCore = MonsterCore.new(
		host.runtime,
		IsPlayerAlive,
		function(player: Player, _damage: number, kind: HorrorTypes.MonsterKind): ()
			if host.analytics then
				host.analytics.recordMonsterDamage(player, kind)
			end
			self.ritual:ExitPainterLocked(player, "Damaged")
		end,
		function(player: Player, kind: HorrorTypes.MonsterKind): ()
			if host.analytics then
				host.analytics.recordMonsterDamage(player, kind)
			end
			self.clock:OnPlayerDied(player)
		end
	)
	self.fog = FogHuntEvent.new(self.monsterCore, host.getActivePlayers, IsPlayerDead)
	self.ritual = WallRitualEvent.new(self.monsterCore, host.getActivePlayers, IsPlayerDead, host.isPlayerPaintingTable)
	self.ritual.onCrisisStarted = function(crisisKey: string, dayIndex: number, crisisType: string): ()
		if host.analytics then
			host.analytics.recordCrisisStart(crisisKey, dayIndex, crisisType, host.getActivePlayers())
		end
	end
	self.ritual.onCrisisEnded = function(crisisKey: string, result: "Resolved" | "Failed"): ()
		if host.analytics then
			host.analytics.recordCrisisEnd(crisisKey, result, host.getActivePlayers())
		end
	end
	self.egg = CorpseEggEvent.new(
		host.runtime,
		self.monsterCore,
		host.getActivePlayers,
		IsPlayerDead,
		host.reserveMutatingBody,
		host.destroyMutatingBody,
		host.stowMutatingBody,
		host.rescueMutatingBody,
		host.onPlayerDisplaced
	)
	self.egg.onCrisisStarted = function(crisisKey: string, dayIndex: number, crisisType: string): ()
		if host.analytics then
			host.analytics.recordCrisisStart(crisisKey, dayIndex, crisisType, host.getActivePlayers())
		end
	end
	self.egg.onCrisisEnded = function(crisisKey: string, result: "Resolved" | "Failed"): ()
		if host.analytics then
			host.analytics.recordCrisisEnd(crisisKey, result, host.getActivePlayers())
		end
	end

	self.clock = DayNightClock.new({
		getActivePlayers = host.getActivePlayers,
		getBlockedReasons = function(): { HorrorTypes.BlockReason }
			return BuildBlockedReasons(self)
		end,
		onEnterNight = function(dayIndex: number, now: number): ()
			local dayCfg = HorrorRules.ResolveHorrorDayConfig(dayIndex, Config.HorrorDayData, Config.Horror)
			self.nightCrisisCount = 0
			self.wasActiveCrisis = false
			self.cooldownUntil = now + dayCfg.initialNightDelay
			self.nextScheduleCheckAt = self.cooldownUntil
			self.fog:StartNight(dayIndex, #host.getActivePlayers())
			if host.analytics then
				local _, producedCount = host.getRoundMetrics()
				host.analytics.recordNightStart(dayIndex, host.getActivePlayers(), producedCount)
			end
			if host.onMilestoneChanged then
				host.onMilestoneChanged()
			end
		end,
		onEnterDay = function(dayIndex: number, now: number): ()
			NightFilm.Stop(false)
			self.fog:StopNight(true)
			self.ritual:ClearAll(true)
			self.egg:ClearAll(true)
			self.wasActiveCrisis = false
			if dayIndex > HorrorRules.SurvivalDays and self.settlement == nil then
				TriggerSettlement(self, "Victory", now)
			else
				if host.analytics and dayIndex > 1 and dayIndex <= HorrorRules.SurvivalDays then
					local active = host.getActivePlayers()
					local _, producedCount = host.getRoundMetrics()
					host.analytics.recordWaveEnd(dayIndex - 1, active, 2, producedCount)
					host.analytics.recordWaveStartAll(dayIndex, active)
				end
				if host.onMilestoneChanged then
					host.onMilestoneChanged()
				end
			end
		end,
		onEnterDawnBlocked = function(_dayIndex: number, _reasons: { HorrorTypes.BlockReason }, _now: number): ()
			-- 黑夜归零进入阻塞态：停止新预约，保留现有浓雾与危机直至解除
			self.cooldownUntil = math.huge
		end,
		onPlayerDied = function(player: Player, dayIndex: number?, phase: string?): ()
			if host.analytics then
				host.analytics.recordPlayerDied(player, dayIndex or self.clock.dayIndex, phase or self.clock.phase)
			end
			self.ritual:ExitPainterLocked(player, "Died")
			host.releasePlayer(player)
			self.fog:SyncStatesToViewer(player)
		end,
		onPlayerRevived = function(player: Player, dayIndex: number, reviveType: string): ()
			if host.analytics then
				host.analytics.recordPlayerRevived(player, dayIndex, reviveType)
			end
		end,
		onPlayerNormalDeath = function(player: Player, now: number): ()
			TriggerPersonalDefeat(self, player, now)
		end,
		hasReviveTalisman = function(player: Player): (boolean, number)
			local info = ServerGameInfo.GetPlayerInfo(player)
			local stock = if info and info.permanentData then info.permanentData.reviveTalismanStock else 0
			return stock > 0, stock
		end,
		consumeReviveTalisman = function(player: Player): boolean
			return ServerGameInfo.TryConsumeReviveTalisman(player)
		end,
		onExecuteRoundReset = function(): ()
			StopActiveThreats(self)
			self.soulSearchMissCount = 0
			self.currentRoundKey = HttpService:GenerateGUID(false)
			table.clear(self.playerDiamondStates)
			table.clear(self.playerSettlements)
			host.resetSession()
			host.resetSessionCoins()
			if host.onRoundReset then
				host.onRoundReset()
			end
			if host.analytics then
				local active = host.getActivePlayers()
				if #active > 0 then
					host.analytics.recordGameStart(self.currentRoundKey, active)
				end
			end
		end,
		onWipeTriggered = function(wipeNow: number): ()
			TriggerSettlement(self, "Defeat", wipeNow)
		end,
	})

	self.debugHost = {
		nextDay = function(days: number?): string
			local ok, newDay = self.clock:AdvanceDay(days or 1, workspace:GetServerTimeNow())
			if not ok then
				return "当前处于结算或重置阶段，无法推进天数"
			end
			return string.format("已推进至第 %d 天（白天）", newDay)
		end,
		setDay = function(): string
			self.clock:ForceSetPhase("Day", workspace:GetServerTimeNow())
			return "已切换为白天"
		end,
		setNight = function(): string
			self.clock:ForceSetPhase("Night", workspace:GetServerTimeNow())
			return "已切换为黑夜"
		end,
		setRemainingSeconds = function(sec: number): string
			self.clock:SetRemainingSeconds(sec, workspace:GetServerTimeNow())
			return string.format("本阶段剩余时间已设为 %.1f 秒", sec)
		end,
		spawnRitual = function(wallId: string?): string
			self.egg:ClearAll()
			local ok = self.ritual:Start(wallId, self.clock.dayIndex)
			return if ok then "已召唤墙面法阵" else "召唤墙面法阵失败"
		end,
		spawnEgg = function(): string
			self.ritual:ClearAll()
			local ok = self.egg:TryStart(workspace:GetServerTimeNow(), true, self.clock.dayIndex)
			return if ok then "已生成尸蛋（进入变异）" else "无法启动尸蛋事件（已有事件或白膜生成失败）"
		end,
		setProgress = function(pct01: number): string
			local ok = self.ritual:SetDebugProgress(pct01, self.clock.dayIndex, #host.getActivePlayers())
			return if ok then string.format("墙面法阵进度已设为 %d%%", math.round(pct01 * 100)) else "当前没有激活的墙面法阵"
		end,
		setEggRemaining = function(seconds: number): string
			local ok = self.egg:SetDebugEggRemaining(seconds)
			return if ok then string.format("尸蛋孵化剩余已设为 %.1f 秒", seconds) else "当前没有激活的尸蛋"
		end,
		setHp = function(target: string, hp: number): string
			local count = #host.getActivePlayers()
			if target == "egg" then
				return if self.egg:SetDebugEggHp(hp, self.clock.dayIndex, count) then ("尸蛋血量已设为 " .. tostring(hp)) else "当前没有激活的尸蛋"
			elseif target == "a" then
				return if self.monsterCore:SetHp("MonsterA", hp) then ("怪物 A 血量已设为 " .. tostring(hp)) else "当前场上无怪物 A"
			elseif target == "b" then
				return if self.monsterCore:SetHp("MonsterB", hp) then ("怪物 B 血量已设为 " .. tostring(hp)) else "当前场上无怪物 B"
			elseif target == "c" then
				return if self.monsterCore:SetHp("MonsterC", hp) then ("怪物 C 血量已设为 " .. tostring(hp)) else "当前场上无怪物 C"
			end
			return "未知血量目标：" .. target
		end,
		killTarget = function(target: string): string
			local count = #host.getActivePlayers()
			if target == "a" then
				local n = self.monsterCore:KillByKind("MonsterA")
				return "已击杀怪物 A：" .. tostring(n) .. " 只"
			elseif target == "b" then
				local n = self.monsterCore:KillByKind("MonsterB")
				return "已击杀怪物 B：" .. tostring(n) .. " 只"
			elseif target == "c" then
				local n = self.monsterCore:KillByKind("MonsterC")
				return "已击杀怪物 C：" .. tostring(n) .. " 只"
			elseif target == "egg" then
				local ok = self.egg:SetDebugEggHp(0, self.clock.dayIndex, count)
				return if ok then "已击破尸蛋" else "当前没有激活的尸蛋"
			elseif target == "all" then
				self.ritual:ClearAll()
				self.egg:ClearAll()
				self.monsterCore:KillByKind(nil)
				return "已清空全部怪物、法阵与尸蛋"
			end
			return "未知击杀目标：" .. target
		end,
		addDanger = function(seconds: number): string
			self.fog:AddDebugDanger(seconds)
			return string.format("黑雾危险度已增加 %.1f 秒", seconds)
		end,
		toggleSoloNoWipe = function(arg: string?): string
			if arg == "on" then
				self.clock.soloNoWipe = true
			elseif arg == "off" then
				self.clock.soloNoWipe = false
			else
				self.clock.soloNoWipe = not self.clock.soloNoWipe
			end
			HorrorNet.Broadcast({ kind = "DebugState", soloNoWipe = self.clock.soloNoWipe })
			return "单人免团灭：" .. (if self.clock.soloNoWipe then "开" else "关")
		end,
		toggleHitbox = function(player: Player, arg: string?): string
			local nextState: boolean
			if arg == "on" then
				nextState = true
			elseif arg == "off" then
				nextState = false
			else
				nextState = not (self.hitboxDebugPlayers[player] == true)
			end
			if nextState then
				self.hitboxDebugPlayers[player] = true
			else
				self.hitboxDebugPlayers[player] = nil
			end
			HorrorNet.FireNotify(player, { kind = "DebugState", showHitbox = nextState })
			return "怪物碰撞盒：" .. (if nextState then "开" else "关")
		end,
		forceWipe = function(): string
			self.clock:TriggerWipe(workspace:GetServerTimeNow())
			return "已触发全员阵亡失败结算"
		end,
		triggerVictory = function(): string
			local ok = self:TriggerVictory()
			return if ok then "已触发通关胜利结算" else "当前已处于结算或重置状态"
		end,
		getStatusSummary = function(): string
			local now = workspace:GetServerTimeNow()
			local rem = self.clock:GetRemainingSeconds(now)
			local worldClock = HorrorRules.ComputeWorldClockTime(
				self.clock.phase,
				rem,
				Config.Horror.Cycle.DayDuration,
				Config.Horror.Cycle.NightDuration,
				Config.Horror.Cycle
			)
			local blocked = table.concat(BuildBlockedReasons(self), ",")
			return string.format(
				"第%d天 | %s(%.1fs) | 时钟=%s | 阻塞=[%s] | 黑雾=%s | 怪物=%d | 免团灭=%s",
				self.clock.dayIndex,
				self.clock.phase,
				rem,
				HorrorRules.FormatClockTime(worldClock),
				if blocked ~= "" then blocked else "无",
				if self.fog.fogActive then "开" else "关",
				#self.monsterCore:GetMonsterViews(),
				if self.clock.soloNoWipe then "开" else "关"
			)
		end,
	}

	local reqConn = HorrorNet.ConnectRequest(function(player: Player, req: HorrorTypes.HorrorRequest): ()
		local now = workspace:GetServerTimeNow()
		if req.action == "DebugCommand" and req.cmd then
			HorrorDebugService.Execute(self.debugHost, player, req.cmd, req.args or {})
			return
		end
		if req.action == "RequestSnapshot" then
			HorrorNet.FireNotify(player, {
				kind = "HorrorSnapshot",
				snapshot = self:BuildSnapshotFor(player),
			})
			return
		end
		if req.action == "ConfirmReviveTalisman" then
			self.clock:HandleTalismanDecision(player, true, now)
			return
		elseif req.action == "DeclineReviveTalisman" then
			self.clock:HandleTalismanDecision(player, false, now)
			return
		elseif req.action == "SettlementVote" and typeof(req.agree) == "boolean" then
			self:HandleSettlementVote(player, req.agree :: boolean)
			return
		end
		if self.clock:IsPlayerDead(player) then
			return
		end
		self.ritual:HandleRequest(player, req, now)
	end)
	if reqConn then
		scope:Connect(reqConn)
	end

	scope:Connect(NetMsg.ConnectRequestRetrySettlementReward(function(player: Player, roundId: string): ()
		if self.destroyed or (not self.settlement and not self.playerSettlements[player.UserId]) or roundId ~= self.currentRoundKey then
			return
		end
		local entry = self.playerDiamondStates[player.UserId]
		if not entry or entry.roundKey ~= roundId or entry.syncState == "Confirmed" then
			return
		end
		if entry.persistInFlight then
			return
		end
		local nowClock = os.clock()
		if entry.lastRetryAt and (nowClock - entry.lastRetryAt) < 2.0 then
			return
		end
		entry.lastRetryAt = nowClock
		entry.syncState = "Syncing"
		SendSettlementStateToPlayer(self, player, workspace:GetServerTimeNow())
		self.scope:Spawn(function(): ()
			PersistPlayerSettlementDiamonds(self, player, entry)
		end)
	end))

	ServerChat.SetHorrorDebugHandler(function(player: Player, unfilteredText: string): ()
		HorrorDebugService.ParseChatAndExecute(self.debugHost, player, unfilteredText)
	end)
	QuickCommandService.RegisterHandler("horror", function(player: Player, args: { string }): (boolean, string)
		return HorrorDebugService.ExecuteForQuickCommand(self.debugHost, player, args)
	end)

	return self
end

function HorrorManager.BuildSnapshotFor(self: Manager, player: Player): HorrorTypes.HorrorSnapshot
	local now = workspace:GetServerTimeNow()
	local canDebug = HorrorDebugService.IsAllowed(player.UserId)
	local personal = self.playerSettlements[player.UserId]
	local settlementSnap: HorrorTypes.SettlementSnapshot? = nil
	if personal then
		settlementSnap = BuildSettlementSnapshot(personal.state, now, self.playerDiamondStates[player.UserId], personal.isPersonalDefeat)
	elseif self.settlement then
		settlementSnap = BuildSettlementSnapshot(self.settlement, now, self.playerDiamondStates[player.UserId], false)
	end
	return {
		dayIndex = self.clock.dayIndex,
		phase = self.clock.phase,
		phaseEndsAt = self.clock.phaseEndsAt,
		serverNow = now,
		blockedReasons = BuildBlockedReasons(self),
		fogActive = self.fog.fogActive,
		fogClearedByKill = self.fog.fogClearedByKill,
		myFogState = self.fog:GetPlayerState(player),
		activeRitual = self.ritual:GetSnapshot(),
		activeEgg = self.egg:GetSnapshot(),
		monsters = self.monsterCore:GetMonsterViews(),
		respawnEndsAt = self.clock:GetRespawnEndsAt(player),
		deadUserIds = self.clock:GetDeadUserIds(),
		playerFogStates = self.fog:GetAllPlayerStates(),
		soloNoWipe = self.clock.soloNoWipe,
		canUseDebug = canDebug,
		debugPlayers = if canDebug then BuildDebugPlayers(self) else nil,
		settlement = settlementSnap,
	}
end

function HorrorManager.TriggerVictory(self: Manager): boolean
	return TriggerSettlement(self, "Victory", workspace:GetServerTimeNow())
end

function HorrorManager.OnAltarBodyConverted(self: Manager): boolean
	if self.destroyed or self.settlement ~= nil or self.clock.phase == "Settling" or self.clock.phase == "WipeResetting" then
		return false
	end
	if not HorrorRules.IsSoulSearchActive(self.clock.dayIndex) then
		return false
	end
	local found, nextMissCount = HorrorRules.RollSoulSearch(
		self.clock.dayIndex,
		self.soulSearchMissCount,
		math.random(),
		Config.Horror.SoulSearch
	)
	self.soulSearchMissCount = nextMissCount
	if found then
		return self:TriggerVictory()
	end
	return false
end

function HorrorManager.HandleSettlementVote(_self: Manager, _player: Player, _agree: boolean): ()
	return
end

function HorrorManager.PrepareReturnToLobby(self: Manager, player: Player): ()
	if self.settlement == nil and self.playerSettlements[player.UserId] == nil then
		SettleEarlyLeaveForPlayer(self, player)
	end
end

function HorrorManager.OnPlayerReturningToLobby(self: Manager, player: Player): ()
	local uid = player.UserId
	if self.playerSettlements[uid] ~= nil then
		self.playerSettlements[uid] = nil
		HorrorNet.FireNotify(player, { kind = "SettlementResetReady" })
		return
	end
	if self.settlement == nil then
		SettleEarlyLeaveForPlayer(self, player)
		return
	end
	if self.settlement then
		local res = SettlementRules.RemoveMember(self.settlement, uid)
		HorrorNet.FireNotify(player, { kind = "SettlementResetReady" })
		if res.allLeft then
			ResetSettlementToPlayable(self, workspace:GetServerTimeNow())
		elseif res.startReset and not self.settlementResetInFlight then
			BeginSettlementReset(self, workspace:GetServerTimeNow())
		elseif res.removed then
			BroadcastSettlementState(self, workspace:GetServerTimeNow())
		end
	end
end

function HorrorManager.AddPlayer(self: Manager, player: Player): ()
	self.clock:AddPlayer(player)
	HorrorNet.FireNotify(player, {
		kind = "HorrorSnapshot",
		snapshot = self:BuildSnapshotFor(player),
	})
end

function HorrorManager.RemovePlayer(self: Manager, player: Player, skipEarlyLeaveSettlement: boolean?): ()
	local uid = player.UserId
	if skipEarlyLeaveSettlement ~= true and self.settlement == nil and self.playerSettlements[uid] == nil then
		SettleEarlyLeaveForPlayer(self, player)
	end
	self.playerSettlements[uid] = nil
	self.hitboxDebugPlayers[player] = nil
	self.ritual:ExitPainterLocked(player, "PlayerRemoving")
	self.fog:RemovePlayer(player)
	self.clock:RemovePlayer(player)
	if self.settlement then
		local res = SettlementRules.RemoveMember(self.settlement, uid)
		if res.allLeft then
			ResetSettlementToPlayable(self, workspace:GetServerTimeNow())
		elseif res.startReset and not self.settlementResetInFlight then
			BeginSettlementReset(self, workspace:GetServerTimeNow())
		elseif res.removed then
			BroadcastSettlementState(self, workspace:GetServerTimeNow())
		end
	end
end

function HorrorManager.OnCharacterAdded(self: Manager, player: Player): ()
	self.clock:OnCharacterAdded(player)
end

function HorrorManager.OnPlayerDied(self: Manager, player: Player): ()
	self.clock:OnPlayerDied(player)
end

function HorrorManager.GetSpawnCFrame(self: Manager, player: Player, defaultSpawn: CFrame): CFrame
	return self.clock:GetSpawnCFrame(player, defaultSpawn)
end

function HorrorManager.IsPlayerDead(self: Manager, player: Player): boolean
	return self.clock:IsPlayerDead(player)
end

function HorrorManager.IsPlayerWallLocked(self: Manager, player: Player): boolean
	return self.ritual:IsPlayerLocked(player)
end

function HorrorManager.GetCombatTarget(self: Manager, id: string): { position: Vector3, alive: boolean, radius: number?, halfHeight: number?, headY: number?, allowHeadshot: boolean? }?
	return self.monsterCore:GetCombatTarget(id)
end

function HorrorManager.DamageCombatTarget(self: Manager, player: Player?, id: string, damage: number, hitPos: Vector3, weaponLevel: number, isHeadshot: boolean?, damageSource: string?): boolean
	return self.monsterCore:DamageCombatTarget(player, id, damage, hitPos, weaponLevel, isHeadshot, damageSource)
end

function HorrorManager.ApplyFreezeToCombatTarget(self: Manager, id: string, duration: number, slowFactor: number): boolean
	return self.monsterCore:ApplyFreeze(id, duration, slowFactor)
end

function HorrorManager.GetCombatTargetsInRadius(self: Manager, center: Vector3, radius: number, heightTol: number): { { id: string, position: Vector3 } }
	return self.monsterCore:GetCombatTargetsInRadius(center, radius, heightTol)
end

function HorrorManager.ApplyMeleeHit(self: Manager, player: Player, id: string, damage: number, maxRange: number, origin: Vector3, isHeadshot: boolean?, damageSource: string?, requestedHitPos: Vector3?): boolean
	return self.monsterCore:ApplyMeleeHit(player, id, damage, maxRange, origin, isHeadshot, damageSource, requestedHitPos)
end

function HorrorManager.StartClock(self: Manager): ()
	if self.host.analytics then
		self.host.analytics.recordGameStart(self.currentRoundKey, self.host.getActivePlayers())
	end
	self.clock:Start(workspace:GetServerTimeNow())
end

function HorrorManager.GetCurrentRoundKey(self: Manager): string
	return self.currentRoundKey
end

function HorrorManager.SetRoundKey(self: Manager, roundKey: string): ()
	if type(roundKey) == "string" and #roundKey > 0 then
		self.currentRoundKey = roundKey
	end
end

function HorrorManager.RestoreClockState(
	self: Manager,
	dayIndex: number,
	phase: "Day" | "Night",
	remainingSeconds: number
): ()
	if self.host.analytics then
		self.host.analytics.recordGameStart(self.currentRoundKey, self.host.getActivePlayers())
	end
	self.clock:RestoreState(dayIndex, phase, remainingSeconds, workspace:GetServerTimeNow())
end

function HorrorManager.GetClockSnapshot(self: Manager): (number, string, number)
	return self.clock.dayIndex, self.clock.phase, self.clock:GetRemainingSeconds(workspace:GetServerTimeNow())
end

function HorrorManager.HasPendingTalisman(self: Manager, player: Player): boolean
	return self.clock:HasPendingTalisman(player)
end

function HorrorManager.IsSettled(self: Manager): boolean
	return self.settlement ~= nil
end

function HorrorManager.IsPersonalDefeated(self: Manager, player: Player): boolean
	return self.playerSettlements[player.UserId] ~= nil
end

function HorrorManager.ForcePersonalDefeat(self: Manager, player: Player): ()
	TriggerPersonalDefeat(self, player, workspace:GetServerTimeNow())
end

function HorrorManager.GetCurrentDayIndex(self: Manager): number
	return self.clock.dayIndex
end

function HorrorManager.GetPlayerSettlementGemCount(self: Manager, player: Player): number
	local dState = self.playerDiamondStates[player.UserId]
	return if dState then dState.amount else 0
end

function HorrorManager.Step(self: Manager, dt: number, now: number): ()
	self.clock:Step(now)
	if self.clock.phase == "Settling" then
		local state = self.settlement
		if state and state.stage == "Waiting" and not self.settlementResetInFlight then
			local stepRes = SettlementRules.StepCountdown(state, now)
			if stepRes.timedOut then
				for _, uid in stepRes.unagreedUserIds do
					local target = Players:GetPlayerByUserId(uid)
					if target then
						HorrorNet.FireNotify(target, { kind = "SettlementResetReady" })
						if self.host.returnPlayerToLobby then
							self.host.returnPlayerToLobby(target)
						end
					end
				end
				if #stepRes.agreedUserIds > 0 then
					BeginSettlementReset(self, now)
				else
					ResetSettlementToPlayable(self, now)
				end
			end
		end
		return
	end
	if not self.clock.started then
		return
	end
	if self.clock.phase == "WipeResetting" then
		return
	end

	local activePlayers = self.host.getActivePlayers()
	local playerCount = #activePlayers
	-- 保留昼夜与生产时钟，演出时暂停危险采样和攻击，允许菌丝结茧完成。
	if NightFilm.Step(self.fog.fogActive, self.ritual.activeRitual ~= nil, self.egg.mutating ~= nil or self.egg.activeEgg ~= nil) then
		self.fog.nextSampleAt = 0
		if self.egg.mutating then
			-- 仅首遇结茧放慢到 2.7 秒，后续孵化和正常事件仍使用原有时长。
			local scale = if self.egg.mutating.phase == "Cocooning" then Config.Horror.CorpseEgg.CocoonDurationSeconds / 2.7 else 1
			self.egg:Step(dt * scale, now, self.clock.dayIndex, playerCount)
		end
		return
	end
	self.fog:Step(now)
	self.ritual:Step(dt, now, self.clock.dayIndex, playerCount)
	self.egg:Step(dt, now, self.clock.dayIndex, playerCount)
	if NightFilm.Active() then return end
	self.monsterCore:Step(dt, now)

	-- 夜间互斥调度检查
	local dayCfg = HorrorRules.ResolveHorrorDayConfig(self.clock.dayIndex, Config.HorrorDayData, Config.Horror)
	local hasCrisis = self.ritual:IsActiveOrMonsterAlive() or self.egg:IsActiveOrMonsterAlive()
	if self.wasActiveCrisis and not hasCrisis then
		self.cooldownUntil = now + dayCfg.cooldownAfterCrisis
	end
	self.wasActiveCrisis = hasCrisis

	if self.clock.phase == "Night" and now >= self.nextScheduleCheckAt then
		self.nextScheduleCheckAt = now + Config.Horror.Schedule.CheckInterval
		local scheduleCfg: HorrorRules.ScheduleConfig = {
			FirstCrisisNight = Config.Horror.Schedule.FirstCrisisNight,
			MaxCrisesPerNight = dayCfg.maxCrisesPerNight,
			MinRemainingSecondsToTrigger = Config.Horror.Schedule.MinRemainingSecondsToTrigger,
			WallRitualWeight = dayCfg.wallRitualWeight,
			CorpseEggWeight = dayCfg.corpseEggWeight,
		}
		local canTrigger = HorrorRules.CanScheduleCrisis({
			phase = self.clock.phase,
			dayIndex = self.clock.dayIndex,
			remainingSeconds = self.clock:GetRemainingSeconds(now),
			nightCrisisCount = self.nightCrisisCount,
			hasActiveCrisis = hasCrisis,
			now = now,
			nextAllowedAt = self.cooldownUntil,
		}, scheduleCfg)
		if canTrigger and math.random() <= dayCfg.triggerChancePerCheck then
			local picked = HorrorRules.PickCrisisKind(
				math.random(),
				dayCfg.wallRitualWeight,
				dayCfg.corpseEggWeight,
				true
			)
			local started = false
			if picked == "CorpseEgg" then
				started = self.egg:TryStart(now, nil, self.clock.dayIndex)
				if not started then
					started = self.ritual:Start(nil, self.clock.dayIndex)
				end
			else
				started = self.ritual:Start(nil, self.clock.dayIndex)
			end
			if started then
				self.nightCrisisCount += 1
				self.wasActiveCrisis = true
			end
		end
	end

	if now - self.lastDebugBroadcastAt >= 0.5 then
		self.lastDebugBroadcastAt = now
		local hasAnyDebugUser = false
		for _, p in Players:GetPlayers() do
			if HorrorDebugService.IsAllowed(p.UserId) then
				hasAnyDebugUser = true
				break
			end
		end
		if hasAnyDebugUser then
			local playersData = BuildDebugPlayers(self)
			for _, p in Players:GetPlayers() do
				if HorrorDebugService.IsAllowed(p.UserId) then
					HorrorNet.FireNotify(p, {
						kind = "DebugMonitor",
						debugPlayers = playersData,
						soloNoWipe = self.clock.soloNoWipe,
					})
				end
			end
		end
	end
end

function HorrorManager.Destroy(self: Manager): ()
	self.destroyed = true
	QuickCommandService.UnregisterHandler("horror")
	ServerChat.SetHorrorDebugHandler(nil)
	self.ritual:ClearAll()
	self.egg:ClearAll()
	self.fog:StopNight(false)
	self.monsterCore:Destroy()
	self.scope:Destroy()
end

return HorrorManager
