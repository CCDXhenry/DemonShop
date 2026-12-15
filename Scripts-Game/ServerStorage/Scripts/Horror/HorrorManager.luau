-- 特殊恐怖事件服务端总控：装配昼夜时钟、浓雾追猎、墙壁法阵、尸体变异/怪物蛋、共用怪物框架与调试入口
--!strict
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local Shared = ReplicatedStorage.Scripts.Shared
local Config = require(Shared.GameConfig)
local Types = require(Shared.GameTypes)
local Lifecycle = require(Shared.LifecycleTool)
local HorrorTypes = require(Shared.HorrorTypes)
local HorrorRules = require(Shared.HorrorRules)
local HorrorNet = require(Shared.HorrorNet)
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
	resetSession: () -> (),
	resetSessionCoins: () -> (),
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
		function(player: Player, _damage: number, _kind: HorrorTypes.MonsterKind): ()
			self.ritual:ExitPainterLocked(player, "Damaged")
		end,
		function(player: Player, _kind: HorrorTypes.MonsterKind): ()
			self.clock:OnPlayerDied(player)
		end
	)
	self.fog = FogHuntEvent.new(self.monsterCore, host.getActivePlayers, IsPlayerDead)
	self.ritual = WallRitualEvent.new(self.monsterCore, host.getActivePlayers, IsPlayerDead, host.isPlayerPaintingTable)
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

	self.clock = DayNightClock.new({
		getActivePlayers = host.getActivePlayers,
		getBlockedReasons = function(): { HorrorTypes.BlockReason }
			return BuildBlockedReasons(self)
		end,
		onEnterNight = function(dayIndex: number, now: number): ()
			self.nightCrisisCount = 0
			self.wasActiveCrisis = false
			self.cooldownUntil = now + Config.Horror.Schedule.InitialNightDelay
			self.nextScheduleCheckAt = self.cooldownUntil
			self.fog:StartNight(dayIndex, #host.getActivePlayers())
		end,
		onEnterDay = function(_dayIndex: number, _now: number): ()
			self.fog:StopNight(true)
			self.ritual:ClearAll(true)
			self.egg:ClearAll(true)
			self.wasActiveCrisis = false
		end,
		onEnterDawnBlocked = function(_dayIndex: number, _reasons: { HorrorTypes.BlockReason }, _now: number): ()
			-- 黑夜归零进入阻塞态：停止新预约，保留现有浓雾与危机直至解除
			self.cooldownUntil = math.huge
		end,
		onPlayerDied = function(player: Player): ()
			self.ritual:ExitPainterLocked(player, "Died")
			host.releasePlayer(player)
			self.fog:SyncStatesToViewer(player)
		end,
		hasReviveTalisman = function(player: Player): (boolean, number)
			if not ServerGameInfo.HasPermanentItem(player, Config.PermanentItemId.StarterGearBox) then
				return false, 0
			end
			local info = ServerGameInfo.GetPlayerInfo(player)
			local stock = if info and info.permanentData then info.permanentData.reviveTalismanStock else 0
			return stock > 0, stock
		end,
		consumeReviveTalisman = function(player: Player): boolean
			return ServerGameInfo.TryConsumeReviveTalisman(player)
		end,
		onExecuteRoundReset = function(): ()
			self.fog:StopNight(true)
			self.ritual:ClearAll(true)
			self.egg:ClearAll(true)
			self.monsterCore:ClearAll()
			self.nightCrisisCount = 0
			self.nextScheduleCheckAt = 0
			self.cooldownUntil = 0
			self.wasActiveCrisis = false
			host.resetSession()
			host.resetSessionCoins()
		end,
	})

	self.debugHost = {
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
			local ok = self.ritual:Start(wallId)
			return if ok then "已召唤墙面法阵" else "召唤墙面法阵失败"
		end,
		spawnEgg = function(): string
			self.ritual:ClearAll()
			local ok = self.egg:TryStart(workspace:GetServerTimeNow(), true)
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
			return "已触发强制团灭重置"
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
		if req.action == "ConfirmReviveTalisman" then
			self.clock:HandleTalismanDecision(player, true, now)
			return
		elseif req.action == "DeclineReviveTalisman" then
			self.clock:HandleTalismanDecision(player, false, now)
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
	}
end

function HorrorManager.AddPlayer(self: Manager, player: Player): ()
	self.clock:AddPlayer(player)
	HorrorNet.FireNotify(player, {
		kind = "HorrorSnapshot",
		snapshot = self:BuildSnapshotFor(player),
	})
end

function HorrorManager.RemovePlayer(self: Manager, player: Player): ()
	self.hitboxDebugPlayers[player] = nil
	self.ritual:ExitPainterLocked(player, "PlayerRemoving")
	self.fog:RemovePlayer(player)
	self.clock:RemovePlayer(player)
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

function HorrorManager.GetCombatTarget(self: Manager, id: string): { position: Vector3, alive: boolean, radius: number?, halfHeight: number? }?
	return self.monsterCore:GetCombatTarget(id)
end

function HorrorManager.DamageCombatTarget(self: Manager, player: Player?, id: string, damage: number, hitPos: Vector3, weaponLevel: number): boolean
	return self.monsterCore:DamageCombatTarget(player, id, damage, hitPos, weaponLevel)
end

function HorrorManager.ApplyFreezeToCombatTarget(self: Manager, id: string, duration: number, slowFactor: number): boolean
	return self.monsterCore:ApplyFreeze(id, duration, slowFactor)
end

function HorrorManager.GetCombatTargetsInRadius(self: Manager, center: Vector3, radius: number, heightTol: number): { { id: string, position: Vector3 } }
	return self.monsterCore:GetCombatTargetsInRadius(center, radius, heightTol)
end

function HorrorManager.ApplyMeleeHit(self: Manager, player: Player, id: string, damage: number, maxRange: number, origin: Vector3): boolean
	return self.monsterCore:ApplyMeleeHit(player, id, damage, maxRange, origin)
end

function HorrorManager.StartClock(self: Manager): ()
	self.clock:Start(workspace:GetServerTimeNow())
end

function HorrorManager.Step(self: Manager, dt: number, now: number): ()
	self.clock:Step(now)
	if not self.clock.started then
		return
	end
	if self.clock.phase == "WipeResetting" then
		return
	end

	local activePlayers = self.host.getActivePlayers()
	local playerCount = #activePlayers
	self.fog:Step(now)
	self.ritual:Step(dt, now, self.clock.dayIndex, playerCount)
	self.egg:Step(dt, now, self.clock.dayIndex, playerCount)
	self.monsterCore:Step(dt, now)

	-- 夜间互斥调度检查
	local hasCrisis = self.ritual:IsActiveOrMonsterAlive() or self.egg:IsActiveOrMonsterAlive()
	if self.wasActiveCrisis and not hasCrisis then
		self.cooldownUntil = now + Config.Horror.Schedule.CooldownAfterCrisis
	end
	self.wasActiveCrisis = hasCrisis

	if self.clock.phase == "Night" and now >= self.nextScheduleCheckAt then
		self.nextScheduleCheckAt = now + Config.Horror.Schedule.CheckInterval
		local canTrigger = HorrorRules.CanScheduleCrisis({
			phase = self.clock.phase,
			dayIndex = self.clock.dayIndex,
			remainingSeconds = self.clock:GetRemainingSeconds(now),
			nightCrisisCount = self.nightCrisisCount,
			hasActiveCrisis = hasCrisis,
			now = now,
			nextAllowedAt = self.cooldownUntil,
		}, Config.Horror.Schedule)
		if canTrigger and math.random() <= Config.Horror.Schedule.TriggerChancePerCheck then
			local picked = HorrorRules.PickCrisisKind(
				math.random(),
				Config.Horror.Schedule.WallRitualWeight,
				Config.Horror.Schedule.CorpseEggWeight,
				true
			)
			local started = false
			if picked == "CorpseEgg" then
				started = self.egg:TryStart(now)
				if not started then
					started = self.ritual:Start(nil)
				end
			else
				started = self.ritual:Start(nil)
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
	QuickCommandService.UnregisterHandler("horror")
	ServerChat.SetHorrorDebugHandler(nil)
	self.ritual:ClearAll()
	self.egg:ClearAll()
	self.fog:StopNight(false)
	self.monsterCore:Destroy()
	self.scope:Destroy()
end

return HorrorManager
