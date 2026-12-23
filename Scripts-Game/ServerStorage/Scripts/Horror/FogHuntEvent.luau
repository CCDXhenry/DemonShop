-- 浓雾追猎事件模块：入夜自动起雾并激活怪物 A，独立跟踪玩家一楼危险与地下室 10s 重置，支持击杀清雾
--!strict
local NightFilm = require(script.Parent.NightFilm)
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local Shared = ReplicatedStorage.Scripts.Shared
local Config = require(Shared.GameConfig)
local HorrorTypes = require(Shared.HorrorTypes)
local HorrorRules = require(Shared.HorrorRules)
local HorrorNet = require(Shared.HorrorNet)
local HorrorZoneService = require(script.Parent.HorrorZoneService)
local MonsterCore = require(script.Parent.MonsterCore)

local FogHuntEvent = {}
FogHuntEvent.__index = FogHuntEvent

export type Event = typeof(setmetatable({} :: {
	monsterCore: MonsterCore.Core,
	getActivePlayers: () -> { Player },
	isPlayerDead: (player: Player) -> boolean,
	fogActive: boolean,
	fogClearedByKill: boolean,
	monsterId: string?,
	playerStates: { [Player]: HorrorTypes.FogPlayerState },
	activeFogConfig: HorrorRules.FogConfig,
	nextSampleAt: number,
	aggroTarget: Player?,
	aggroUntil: number,
	visionTarget: Player?,
	lastSeenPos: Vector3?,
	searchUntil: number,
	spottedCooldown: { [Player]: number },
	enragedTriggered: boolean,
	emptyFloorSeconds: number,
	retreatingToFarZone: boolean,
}, FogHuntEvent))

function FogHuntEvent.new(
	monsterCore: MonsterCore.Core,
	getActivePlayers: () -> { Player },
	isPlayerDead: (player: Player) -> boolean
): Event
	return setmetatable({
		monsterCore = monsterCore,
		getActivePlayers = getActivePlayers,
		isPlayerDead = isPlayerDead,
		fogActive = false,
		fogClearedByKill = false,
		monsterId = nil,
		playerStates = {},
		activeFogConfig = {
			WarnSeconds = Config.Horror.FogHunt.WarnSeconds,
			ApproachSeconds = Config.Horror.FogHunt.ApproachSeconds,
			ChaseSeconds = Config.Horror.FogHunt.ChaseSeconds,
			BasementResetSeconds = Config.Horror.FogHunt.BasementResetSeconds,
		},
		nextSampleAt = 0,
		aggroTarget = nil,
		aggroUntil = 0,
		visionTarget = nil,
		lastSeenPos = nil,
		searchUntil = 0,
		spottedCooldown = {},
		enragedTriggered = false,
		emptyFloorSeconds = 0,
		retreatingToFarZone = false,
	}, FogHuntEvent)
end

function FogHuntEvent.GetPlayerState(self: Event, player: Player): HorrorTypes.FogPlayerState
	return self.playerStates[player] or { dangerSeconds = 0, safeHideSeconds = 0, stage = "Safe" }
end

function FogHuntEvent.GetAllPlayerStates(self: Event): { [number]: HorrorTypes.FogPlayerState }
	local out: { [number]: HorrorTypes.FogPlayerState } = {}
	for _, player in self.getActivePlayers() do
		local st = self:GetPlayerState(player)
		out[player.UserId] = {
			dangerSeconds = st.dangerSeconds,
			safeHideSeconds = st.safeHideSeconds,
			stage = st.stage,
		}
	end
	return out
end

local function FireFogStateToTargets(self: Event, targetPlayer: Player, state: HorrorTypes.FogPlayerState, visionAlert: boolean?): ()
	local payload: HorrorTypes.HorrorNotify = {
		kind = "FogDangerUpdate",
		fogUserId = targetPlayer.UserId,
		dangerSeconds = state.dangerSeconds,
		safeHideSeconds = state.safeHideSeconds,
		stage = state.stage,
		fogActive = self.fogActive,
		fogClearedByKill = self.fogClearedByKill,
		visionAlert = if visionAlert then true else nil,
	}
	HorrorNet.FireNotify(targetPlayer, payload)
	for _, viewer in self.getActivePlayers() do
		if viewer ~= targetPlayer and self.isPlayerDead(viewer) then
			HorrorNet.FireNotify(viewer, {
				kind = "FogDangerUpdate",
				fogUserId = targetPlayer.UserId,
				dangerSeconds = state.dangerSeconds,
				safeHideSeconds = state.safeHideSeconds,
				stage = state.stage,
				fogActive = self.fogActive,
				fogClearedByKill = self.fogClearedByKill,
			})
		end
	end
end

function FogHuntEvent.SyncStatesToViewer(self: Event, viewer: Player): ()
	for _, targetPlayer in self.getActivePlayers() do
		if targetPlayer ~= viewer then
			local st = self:GetPlayerState(targetPlayer)
			HorrorNet.FireNotify(viewer, {
				kind = "FogDangerUpdate",
				fogUserId = targetPlayer.UserId,
				dangerSeconds = st.dangerSeconds,
				safeHideSeconds = st.safeHideSeconds,
				stage = st.stage,
				fogActive = self.fogActive,
				fogClearedByKill = self.fogClearedByKill,
			})
		end
	end
end

function FogHuntEvent.RemovePlayer(self: Event, player: Player): ()
	self.playerStates[player] = nil
	self.spottedCooldown[player] = nil
	if self.aggroTarget == player then
		self.aggroTarget = nil
		self.aggroUntil = 0
	end
	if self.visionTarget == player then
		self.visionTarget = nil
	end
end

function FogHuntEvent.ClearAllDanger(self: Event): ()
	for player in self.playerStates do
		local clean: HorrorTypes.FogPlayerState = { dangerSeconds = 0, safeHideSeconds = 0, stage = "Safe" }
		self.playerStates[player] = clean
		FireFogStateToTargets(self, player, clean, nil)
	end
end

function FogHuntEvent.StartNight(self: Event, dayIndex: number, playerCount: number): ()
	self:StopNight(false)
	NightFilm.Begin("Fog")
	self.fogActive = true
	self.fogClearedByKill = false
	self.emptyFloorSeconds = 0
	self.retreatingToFarZone = false
	table.clear(self.playerStates)

	local pts = HorrorZoneService.GetPatrolPoints("Fog")
	local spawnPos = pts[#pts] or Vector3.new(25, 20.2, -64)
	local dayCfg = HorrorRules.ResolveHorrorDayConfig(dayIndex, Config.HorrorDayData, Config.Horror)
	self.activeFogConfig = {
		WarnSeconds = dayCfg.fogWarnSeconds,
		ApproachSeconds = dayCfg.fogApproachSeconds,
		ChaseSeconds = dayCfg.fogChaseSeconds,
		BasementResetSeconds = Config.Horror.FogHunt.BasementResetSeconds,
	}
	local scaledHp = HorrorRules.ComputeScaledHpWithDayMultiplier(
		Config.Horror.Monsters.MonsterA.BaseHp,
		playerCount,
		Config.Horror.Monsters.PlayerCountHpScale,
		dayCfg.hpDayMultiplier
	)
	local entity = self.monsterCore:Spawn({
		kind = "MonsterA",
		modelName = "MonsterA_Fog",
		allowedZones = { FirstFloor = true },
		patrolSpeed = Config.Horror.Monsters.MonsterA.PatrolSpeed,
		chaseSpeed = Config.Horror.Monsters.MonsterA.ChaseSpeed,
		maxHp = scaledHp,
		attackDamage = Config.Horror.Monsters.MonsterA.AttackDamage,
		lethal = false,
		attackCooldown = Config.Horror.Monsters.MonsterA.AttackCooldown,
		enablePatrolPause = true,
		spawnCFrame = CFrame.new(spawnPos + Vector3.new(0, 1.5, 0)),
		patrolPoints = pts,
		onDamaged = function(attacker: Player?, _damage: number, newHp: number, maxHp: number): ()
			local now = workspace:GetServerTimeNow()
			if attacker then
				local char = attacker.Character
				local aRoot = if char then char:FindFirstChild("HumanoidRootPart") else nil
				if not self.isPlayerDead(attacker) and aRoot and aRoot:IsA("BasePart") then
					local az = HorrorZoneService.ClassifyPosition(aRoot.Position)
					if az == "FirstFloor" then
						self.aggroTarget = attacker
						self.aggroUntil = now + Config.Horror.FogHunt.HitAggroDuration
						self.lastSeenPos = aRoot.Position
						self.searchUntil = now + Config.Horror.FogHunt.SearchDuration
					end
				end
			end
			if maxHp > 0 and (newHp / maxHp) <= Config.Horror.FogHunt.EnrageHpRatio and not self.enragedTriggered then
				self.enragedTriggered = true
				local current = if self.monsterId then self.monsterCore.monsters[self.monsterId] else nil
				if current and current.alive then
					current.enraged = true
					current.chaseSpeedMultiplier = Config.Horror.FogHunt.EnrageChaseSpeedMultiplier
					HorrorNet.Broadcast({
						kind = "MonsterState",
						monsterId = current.id,
						monsterKind = current.spec.kind,
						monsterState = current.state,
						hp = current.hp,
						maxHp = current.maxHp,
						cframe = CFrame.lookAlong(current.logicalPos, current.logicalFacing),
						targetUserId = if current.targetPlayer then current.targetPlayer.UserId else nil,
						enraged = true,
						attackSeq = if current.attackSeq > 0 then current.attackSeq else nil,
						attackPhase = current.attackPhase,
						attackAnimSpeed = if current.attackPhase ~= nil then current.attackAnimSpeed else nil,
					})
				end
			end
		end,
		onKilled = function(): ()
			self:OnMonsterAKilled()
		end,
	})
	self.monsterId = entity.id
	self:BroadcastAllDanger()
end

function FogHuntEvent.OnMonsterAKilled(self: Event): ()
	self.monsterId = nil
	self.aggroTarget = nil
	self.aggroUntil = 0
	self.visionTarget = nil
	self.lastSeenPos = nil
	self.searchUntil = 0
	self.enragedTriggered = false
	self.emptyFloorSeconds = 0
	self.retreatingToFarZone = false
	table.clear(self.spottedCooldown)
	if not self.fogActive then
		return
	end
	self.fogActive = false
	self.fogClearedByKill = true
	self:ClearAllDanger()
	HorrorNet.Broadcast({
		kind = "FogDangerUpdate",
		dangerSeconds = 0,
		safeHideSeconds = 0,
		stage = "Safe",
		fogActive = false,
		fogClearedByKill = true,
	})
end

function FogHuntEvent.StopNight(self: Event, broadcast: boolean?): ()
	self.fogActive = false
	self.fogClearedByKill = false
	self.aggroTarget = nil
	self.aggroUntil = 0
	self.visionTarget = nil
	self.lastSeenPos = nil
	self.searchUntil = 0
	self.enragedTriggered = false
	self.emptyFloorSeconds = 0
	self.retreatingToFarZone = false
	table.clear(self.spottedCooldown)
	if self.monsterId then
		local id = self.monsterId
		self.monsterId = nil
		self.monsterCore:Despawn(id, "Dawn", nil)
	end
	table.clear(self.playerStates)
	if broadcast ~= false then
		HorrorNet.Broadcast({
			kind = "FogDangerUpdate",
			dangerSeconds = 0,
			safeHideSeconds = 0,
			stage = "Safe",
			fogActive = false,
			fogClearedByKill = false,
		})
	end
end

function FogHuntEvent.AddDebugDanger(self: Event, delta: number): ()
	for _, player in self.getActivePlayers() do
		local st = self:GetPlayerState(player)
		local nextDanger = math.max(0, st.dangerSeconds + delta)
		local updated: HorrorTypes.FogPlayerState = {
			dangerSeconds = nextDanger,
			safeHideSeconds = 0,
			stage = HorrorRules.ResolveFogStage(nextDanger, self.activeFogConfig),
		}
		self.playerStates[player] = updated
		FireFogStateToTargets(self, player, updated, nil)
	end
end

function FogHuntEvent.BroadcastAllDanger(self: Event): ()
	for _, player in self.getActivePlayers() do
		local st = self:GetPlayerState(player)
		FireFogStateToTargets(self, player, st, nil)
	end
end

local function HasLineOfSight(
	self: Event,
	eyeHeightOffset: number,
	monsterPos: Vector3,
	monsterForward: Vector3,
	targetChar: Model,
	targetPos: Vector3
): boolean
	local fogCfg = Config.Horror.FogHunt
	if not HorrorRules.IsPointInVisionCone(
		monsterPos,
		monsterForward,
		targetPos,
		fogCfg.VisionRange,
		fogCfg.VisionHalfAngleDeg,
		fogCfg.ProximityDetectRange
	) then
		return false
	end
	local eyeOrigin = monsterPos + Vector3.new(0, eyeHeightOffset, 0)
	local targetEye = targetPos + Vector3.new(0, 1.5, 0)
	local delta = targetEye - eyeOrigin
	if delta.Magnitude <= 0.5 then
		return true
	end
	local params = RaycastParams.new()
	params.FilterType = Enum.RaycastFilterType.Exclude
	local excluded: { Instance } = { self.monsterCore.runtime, targetChar }
	local district = workspace:FindFirstChild("NeonContractDistrict")
	local house = if district then district:FindFirstChild("StairEntranceHouse") else nil
	local autoDoor = if house then house:FindFirstChild("AutoDoor") else nil
	if autoDoor then
		table.insert(excluded, autoDoor)
	end
	params.FilterDescendantsInstances = excluded
	local hit = workspace:Raycast(eyeOrigin, delta, params)
	return hit == nil
end

function FogHuntEvent.Step(self: Event, now: number): ()
	if not self.fogActive then
		return
	end
	if now < self.nextSampleAt then
		return
	end
	local dt = if self.nextSampleAt > 0 then math.min(now - self.nextSampleAt + Config.Horror.FogHunt.SampleInterval, 1.0) else Config.Horror.FogHunt.SampleInterval
	self.nextSampleAt = now + Config.Horror.FogHunt.SampleInterval

	local bestChasePlayer: Player? = nil
	local bestChaseDist = math.huge
	local bestVisionPlayer: Player? = nil
	local bestVisionDist = math.huge
	local bestVisionPos: Vector3? = nil
	local bestApproachPos: Vector3? = nil
	local bestApproachDist = math.huge
	local hasFirstFloorPlayer = false

	local entity: MonsterCore.MonsterEntity? = if self.monsterId then self.monsterCore.monsters[self.monsterId] else nil
	if entity and not entity.alive then
		entity = nil
	end
	local monsterPos: Vector3? = if entity then entity.logicalPos else nil
	local monsterForward: Vector3 = if entity then entity.logicalFacing else Vector3.zAxis
	local currentTarget: Player? = if entity then entity.targetPlayer else nil

	for _, player in self.getActivePlayers() do
		local char = player.Character
		local root = if char then char:FindFirstChild("HumanoidRootPart") else nil
		if self.isPlayerDead(player) or not char or not root or not root:IsA("BasePart") then
			local zero: HorrorTypes.FogPlayerState = { dangerSeconds = 0, safeHideSeconds = 0, stage = "Safe" }
			self.playerStates[player] = zero
			continue
		end
		local zone = HorrorZoneService.ClassifyPosition(root.Position)
		local inAllowedZone = (zone == "FirstFloor")
		local canSee = false
		if inAllowedZone and entity and monsterPos then
			canSee = HasLineOfSight(self, entity.eyeHeightOffset, monsterPos, monsterForward, char, root.Position)
		end

		local rateMult = if canSee or currentTarget == player then Config.Horror.FogHunt.VisionDangerRateMultiplier else 1
		local prev = self:GetPlayerState(player)
		local nextState = HorrorRules.StepFogPlayerWithRate(prev, zone, dt, self.activeFogConfig, rateMult)
		self.playerStates[player] = nextState

		local triggerVisionAlert = false
		if canSee and currentTarget ~= player and nextState.stage ~= "Chase" then
			local cd = self.spottedCooldown[player] or 0
			if now >= cd then
				self.spottedCooldown[player] = now + 6.0
				triggerVisionAlert = true
			end
		end

		local progressChanged = math.floor(nextState.dangerSeconds * 4) ~= math.floor(prev.dangerSeconds * 4)
			or math.floor(nextState.safeHideSeconds * 4) ~= math.floor(prev.safeHideSeconds * 4)
		local crossedSafetyBoundary = (nextState.safeHideSeconds > 0) ~= (prev.safeHideSeconds > 0)
		if nextState.stage ~= prev.stage or crossedSafetyBoundary or progressChanged or triggerVisionAlert then
			FireFogStateToTargets(self, player, nextState, triggerVisionAlert)
		end

		-- 只有位于怪物 A 允许攻击的区域（FirstFloor）才会被锁定追逐、视觉锁定或逼近
		if inAllowedZone then
			hasFirstFloorPlayer = true
			local dist = if monsterPos then (root.Position - monsterPos).Magnitude else 0
			if nextState.stage == "Chase" and dist < bestChaseDist then
				bestChaseDist = dist
				bestChasePlayer = player
			end
			if canSee and dist < bestVisionDist then
				bestVisionDist = dist
				bestVisionPlayer = player
				bestVisionPos = root.Position
			end
			if nextState.stage == "Approach" and dist < bestApproachDist then
				bestApproachDist = dist
				bestApproachPos = root.Position
			end
		end
	end

	local nextEmptySeconds, shouldRetreat = HorrorRules.StepEmptyFloorRetreatTimer(
		self.emptyFloorSeconds,
		hasFirstFloorPlayer,
		dt,
		Config.Horror.FogHunt.EmptyFloorRetreatDelaySeconds
	)
	self.emptyFloorSeconds = nextEmptySeconds

	if entity then
		if shouldRetreat then
			self.aggroTarget = nil
			self.aggroUntil = 0
			self.visionTarget = nil
			self.lastSeenPos = nil
			self.searchUntil = 0
			entity.targetPlayer = nil
			entity.searchPoint = nil
			entity.approachPoint = nil
			if not self.retreatingToFarZone then
				self.retreatingToFarZone = true
				self.monsterCore:SetPatrolSampler(entity.id, function(lastPos: Vector3?): Vector3?
					return HorrorZoneService.SampleFogRetreatPoint(lastPos, 8.0)
				end)
			end
		else
			if self.retreatingToFarZone then
				self.retreatingToFarZone = false
				self.monsterCore:SetPatrolSampler(entity.id, nil)
			end
			-- 校验受击仇恨有效性
			local validAggro: Player? = nil
			if self.aggroTarget and now < self.aggroUntil and not self.isPlayerDead(self.aggroTarget) then
				local aChar = self.aggroTarget.Character
				local aRoot = if aChar then aChar:FindFirstChild("HumanoidRootPart") else nil
				if aRoot and aRoot:IsA("BasePart") then
					local az = HorrorZoneService.ClassifyPosition(aRoot.Position)
					if az == "FirstFloor" then
						validAggro = self.aggroTarget
						self.lastSeenPos = aRoot.Position
					else
						self.aggroTarget = nil
						self.aggroUntil = 0
					end
				end
			else
				self.aggroTarget = nil
				self.aggroUntil = 0
			end

			if bestChasePlayer then
				entity.targetPlayer = bestChasePlayer
				entity.searchPoint = nil
				entity.approachPoint = nil
				self.visionTarget = bestChasePlayer
			elseif bestVisionPlayer then
				entity.targetPlayer = bestVisionPlayer
				entity.searchPoint = nil
				entity.approachPoint = nil
				self.visionTarget = bestVisionPlayer
				self.lastSeenPos = bestVisionPos
				self.searchUntil = now + Config.Horror.FogHunt.SearchDuration
			elseif validAggro then
				entity.targetPlayer = validAggro
				entity.searchPoint = nil
				entity.approachPoint = nil
			elseif self.lastSeenPos and now < self.searchUntil then
				local sz = HorrorZoneService.ClassifyPosition(self.lastSeenPos)
				if sz == "FirstFloor" then
					entity.targetPlayer = nil
					entity.searchPoint = self.lastSeenPos
					entity.approachPoint = nil
				else
					self.lastSeenPos = nil
					self.searchUntil = 0
					entity.targetPlayer = nil
					entity.searchPoint = nil
					entity.approachPoint = bestApproachPos
				end
			else
				self.visionTarget = nil
				self.lastSeenPos = nil
				entity.targetPlayer = nil
				entity.searchPoint = nil
				entity.approachPoint = bestApproachPos
			end
		end
	end
end

return FogHuntEvent
