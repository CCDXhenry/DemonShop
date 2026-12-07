-- 怪物核心框架与统一战斗目标注册表：驱动怪物 A/B/C 混合寻路、区域硬约束、防卡死与武器受击结算
--!strict
local PathfindingService = game:GetService("PathfindingService")
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local Shared = ReplicatedStorage.Scripts.Shared
local Config = require(Shared.GameConfig)
local ModelTemplates = require(Shared.ModelTemplates)
local HorrorTypes = require(Shared.HorrorTypes)
local HorrorRules = require(Shared.HorrorRules)
local HorrorNet = require(Shared.HorrorNet)
local Door = require(script.Parent.Parent.Door)
local QuickCommandService = require(script.Parent.Parent.QuickCommandService)
local HorrorZoneService = require(script.Parent.HorrorZoneService)

local MonsterCore = {}
MonsterCore.__index = MonsterCore

local MONSTER_WALK_TURN_RATE = 10
local MONSTER_CHASE_TURN_RATE = 14
local MONSTER_FLOOR_Y_RATE = 12
local MONSTER_FLOOR_Y_SNAP_DELTA = 6.0
local MONSTER_POSE_BROADCAST_INTERVAL = 0.05
local MONSTER_STATE_KEEPALIVE_INTERVAL = 0.25
local LOCKED_HEALTH_MINIMUM = 1

local function GetTargetLeadConfig(): HorrorRules.TargetLeadConfig
	local monstersCfg = Config.Horror.Monsters
	return {
		pingScale = monstersCfg.TargetLeadPingScale or 0.5,
		baseSeconds = monstersCfg.TargetLeadBaseSeconds or 0.06,
		minSeconds = monstersCfg.TargetLeadMinSeconds or 0.06,
		maxSeconds = monstersCfg.TargetLeadMaxSeconds or 0.22,
		maxSpeed = monstersCfg.TargetLeadMaxSpeed or 50.0,
	}
end

local function SafeGetPlayerPing(player: Player): number
	local ok, ping = pcall(function(): number
		return player:GetNetworkPing()
	end)
	if ok and type(ping) == "number" and ping == ping and math.abs(ping) ~= math.huge and ping > 0 then
		return ping
	end
	return 0
end

local function GetEnvironmentRaycastParams(self: Core): RaycastParams
	local excluded = self.envExcluded
	table.clear(excluded)
	table.insert(excluded, self.runtime)
	local autoDoor = self.cachedAutoDoor
	if not autoDoor or not autoDoor.Parent then
		local district = workspace:FindFirstChild("NeonContractDistrict")
		local house = if district then district:FindFirstChild("StairEntranceHouse") else nil
		autoDoor = if house then house:FindFirstChild("AutoDoor") else nil
		self.cachedAutoDoor = autoDoor
	end
	if autoDoor then
		table.insert(excluded, autoDoor)
	end
	for _, p in Players:GetPlayers() do
		if p.Character then
			table.insert(excluded, p.Character)
		end
	end
	self.envRayParams.FilterDescendantsInstances = excluded
	return self.envRayParams
end

local function ResolvePredictedTargetPosition(
	self: Core,
	rawPos: Vector3,
	targetVel: Vector3,
	pingSeconds: number,
	allowedZones: { [string]: boolean },
	scaleFactor: number?
): Vector3
	local dx, dz = HorrorRules.ComputeTargetLeadOffset(targetVel, pingSeconds, GetTargetLeadConfig(), scaleFactor)
	if dx * dx + dz * dz <= 1e-6 then
		return rawPos
	end
	local delta = Vector3.new(dx, 0, dz)
	local candidate = rawPos + delta
	local dist = delta.Magnitude
	local dir = delta / dist
	local hit = workspace:Raycast(rawPos, delta, GetEnvironmentRaycastParams(self))
	if hit then
		local hitDist = (hit.Position - rawPos).Magnitude
		if hitDist <= 0.5 then
			return rawPos
		end
		candidate = rawPos + dir * (hitDist - 0.5)
	end
	local zone = HorrorZoneService.ClassifyPosition(candidate)
	if not allowedZones[zone] then
		return rawPos
	end
	return candidate
end

local function FlatUnit(delta: Vector3, fallback: Vector3): Vector3
	local flat = Vector3.new(delta.X, 0, delta.Z)
	if flat.Magnitude > 0.001 then
		return flat.Unit
	end
	local fb = Vector3.new(fallback.X, 0, fallback.Z)
	return if fb.Magnitude > 0.001 then fb.Unit else -Vector3.zAxis
end

local function SmoothFacing(current: Vector3, desired: Vector3, dt: number, turnRate: number): Vector3
	local cur = FlatUnit(current, -Vector3.zAxis)
	local tgt = FlatUnit(desired, cur)
	if dt <= 0 or turnRate <= 0 then
		return cur
	end
	local curYaw = math.atan2(-cur.X, -cur.Z)
	local tgtYaw = math.atan2(-tgt.X, -tgt.Z)
	local delta = (tgtYaw - curYaw + math.pi) % (math.pi * 2) - math.pi
	local maxStep = turnRate * dt
	if math.abs(delta) <= maxStep then
		return tgt
	end
	local nextYaw = curYaw + (if delta >= 0 then maxStep else -maxStep)
	return Vector3.new(-math.sin(nextYaw), 0, -math.cos(nextYaw)).Unit
end

local function SmoothFloorY(currentY: number, targetY: number, dt: number): number
	if dt <= 0 or math.abs(targetY - currentY) > MONSTER_FLOOR_Y_SNAP_DELTA then
		return targetY
	end
	if math.abs(targetY - currentY) <= 0.01 then
		return targetY
	end
	local alpha = 1 - math.exp(-MONSTER_FLOOR_Y_RATE * dt)
	return currentY + (targetY - currentY) * alpha
end

export type CombatTarget = {
	id: string,
	kind: string,
	model: Model?,
	getPosition: () -> Vector3?,
	getHp: () -> (number, number),
	isAlive: () -> boolean,
	onDamaged: (attacker: Player, damage: number, hitPos: Vector3, weaponLevel: number) -> boolean,
}

export type MonsterSpec = {
	kind: HorrorTypes.MonsterKind,
	modelName: string,
	allowedZones: { [string]: boolean },
	patrolSpeed: number,
	chaseSpeed: number,
	maxHp: number,
	attackDamage: number,
	lethal: boolean?,
	attackRange: number,
	attackCooldown: number,
	durationSeconds: number?,
	enablePatrolPause: boolean?,
	emergeStunSeconds: number?,
	spawnCFrame: CFrame,
	patrolPoints: { Vector3 },
	onDamaged: ((attacker: Player, damage: number, newHp: number, maxHp: number) -> ())?,
	onKilled: ((attacker: Player?, monsterId: string) -> ())?,
	onDespawned: ((reason: string, monsterId: string) -> ())?,
}

export type MonsterEntity = {
	id: string,
	spec: MonsterSpec,
	modelName: string,
	logicalPos: Vector3,
	logicalFacing: Vector3,
	rootHeight: number,
	combatCenterOffset: Vector3,
	eyeHeightOffset: number,
	hp: number,
	maxHp: number,
	alive: boolean,
	enraged: boolean,
	chaseSpeedMultiplier: number,
	state: string, -- "Patrol" | "PatrolPause" | "Approach" | "Search" | "Chase" | "Attack"
	targetPlayer: Player?,
	approachPoint: Vector3?,
	searchPoint: Vector3?,
	patrolIndex: number,
	patrolPauseUntil: number,
	patrolPauseStartedAt: number,
	patrolPauseBaseDir: Vector3,
	searchPauseStartedAt: number,
	searchPauseBaseDir: Vector3,
	waypoints: { Vector3 },
	waypointIndex: number,
	nextPathAt: number,
	pathComputing: boolean,
	pathToken: number,
	lastMoveCheckAt: number,
	lastMoveCheckPos: Vector3,
	stuckStage: number,
	lastAttackAt: number,
	nextAttackAllowedAt: number,
	attackCfg: HorrorRules.MonsterAttackConfig,
	attackSeq: number,
	attackPhase: HorrorTypes.AttackPhase?,
	attackStartedAt: number,
	attackWindup: number,
	attackActive: number,
	attackRecovery: number,
	attackAnimSpeed: number,
	attackHitPlayers: { [Player]: boolean },
	emergeUntil: number?,
	expiresAt: number?,
	lastBroadcastAt: number,
}

export type Core = typeof(setmetatable({} :: {
	runtime: Folder,
	monsters: { [string]: MonsterEntity },
	combatTargets: { [string]: CombatTarget },
	nextSerial: number,
	lastPoseBroadcastAt: number,
	envRayParams: RaycastParams,
	envExcluded: { Instance },
	cachedAutoDoor: Instance?,
	unregisterDoor: (() -> ())?,
	isPlayerAlive: (player: Player) -> boolean,
	onPlayerKilled: ((player: Player, killerKind: HorrorTypes.MonsterKind) -> ())?,
	onPlayerDamaged: ((player: Player, damage: number, killerKind: HorrorTypes.MonsterKind) -> ())?,
}, MonsterCore))

local function GetEntityCFrame(entity: MonsterEntity): CFrame
	return CFrame.lookAlong(entity.logicalPos, entity.logicalFacing)
end

local function ComputeFloorY(self: Core, pos: Vector3): number?
	local params = GetEnvironmentRaycastParams(self)
	local hit = workspace:Raycast(pos + Vector3.new(0, 1.8, 0), Vector3.new(0, -10, 0), params)
	if hit and hit.Normal.Y > 0.35 then
		return hit.Position.Y
	end
	return nil
end

local function ComputeRootHeight(model: Model, root: BasePart): number
	local offsetAttr = model:GetAttribute("RootHeightOffset")
	if type(offsetAttr) == "number" then
		return offsetAttr
	end
	local hum = model:FindFirstChildOfClass("Humanoid")
	if hum and hum.HipHeight > 0 then
		return hum.HipHeight + root.Size.Y * 0.5
	end
	return 3.01
end

local function ResolveTemplateMetadata(template: Model?): (number, Vector3, number)
	if not template then
		return 3.01, Vector3.zero, 2.2
	end
	local root = template.PrimaryPart or template:FindFirstChild("HumanoidRootPart") or template:FindFirstChildWhichIsA("BasePart")
	local rootHeight = if root and root:IsA("BasePart") then ComputeRootHeight(template, root) else 3.01
	local centerOffset = Vector3.zero
	if root and root:IsA("BasePart") then
		local centerName = template:GetAttribute("CombatCenterPart")
		local centerInst = if type(centerName) == "string" and centerName ~= ""
			then template:FindFirstChild(centerName)
			else template:FindFirstChild("UpperTorso")
		if centerInst and centerInst:IsA("BasePart") then
			centerOffset = root.CFrame:PointToObjectSpace(centerInst.Position)
		end
	end
	local eyeAttr = template:GetAttribute("EyeHeightOffset")
	local eyeHeight = if type(eyeAttr) == "number" then eyeAttr else 2.2
	return rootHeight, centerOffset, eyeHeight
end

local function BuildHybridWaypoints(fromPos: Vector3, toPos: Vector3, allowedZones: { [string]: boolean }): { Vector3 }?
	local fromZone: string = HorrorZoneService.ClassifyPosition(fromPos)
	local toZone: string = HorrorZoneService.ClassifyPosition(toPos)
	local bridge = HorrorZoneService.GetStairBridge()
	local fromBasement = HorrorZoneService.IsBasementLayer(fromZone :: HorrorTypes.ZoneKind)
	local toBasement = HorrorZoneService.IsBasementLayer(toZone :: HorrorTypes.ZoneKind)

	-- 跨楼层或进入楼梯时强制拼接确定性楼梯桥接点
	local isToFirstFloor = toZone == "FirstFloor"
	if fromBasement ~= toBasement or fromZone == "Stair" or toZone == "Stair" then
		local seq: { Vector3 } = {}
		if fromBasement and (toZone == "Stair" or not toBasement) then
			table.insert(seq, bridge.bottom)
			if not toBasement then
				table.insert(seq, Vector3.new(-74.1, 10.5, -9.0))
				table.insert(seq, bridge.top)
				if isToFirstFloor and allowedZones.FirstFloor then
					table.insert(seq, bridge.outside)
				end
			end
		elseif not fromBasement and (toZone == "Stair" or toBasement) then
			if fromZone == "FirstFloor" then
				table.insert(seq, bridge.outside)
			end
			table.insert(seq, bridge.top)
			if toBasement then
				table.insert(seq, Vector3.new(-74.1, 10.5, -9.0))
				table.insert(seq, bridge.bottom)
			end
		elseif fromZone == "Stair" then
			if toBasement then
				table.insert(seq, bridge.bottom)
			else
				table.insert(seq, bridge.top)
				if isToFirstFloor and allowedZones.FirstFloor then
					table.insert(seq, bridge.outside)
				end
			end
		end
		table.insert(seq, toPos)
		return seq
	end

	local flatDist = Vector3.new(toPos.X - fromPos.X, 0, toPos.Z - fromPos.Z).Magnitude
	if flatDist <= Config.Horror.Monsters.DirectChaseDistance then
		return { toPos }
	end

	return nil
end

local function ResetEntityPath(entity: MonsterEntity): ()
	entity.pathToken += 1
	entity.pathComputing = false
	entity.waypoints = {}
	entity.waypointIndex = 1
end

local function RequestWaypoints(self: Core, entity: MonsterEntity, fromPos: Vector3, toPos: Vector3): ()
	local syncWaypoints = BuildHybridWaypoints(fromPos, toPos, entity.spec.allowedZones)
	if syncWaypoints then
		entity.pathToken += 1
		entity.pathComputing = false
		entity.waypoints = syncWaypoints
		entity.waypointIndex = 1
		return
	end

	if entity.pathComputing then
		return
	end

	entity.pathComputing = true
	entity.pathToken += 1
	local token = entity.pathToken
	local monsterId = entity.id

	task.spawn(function(): ()
		local path = PathfindingService:CreatePath({
			AgentRadius = 2.0,
			AgentHeight = 5.5,
			AgentCanJump = false,
			WaypointSpacing = 4.0,
		})
		local ok = pcall(function(): ()
			path:ComputeAsync(fromPos, toPos)
		end)

		local current = self.monsters[monsterId]
		if current ~= entity or not entity.alive or entity.pathToken ~= token then
			return
		end

		entity.pathComputing = false
		if ok and path.Status == Enum.PathStatus.Success then
			local raw = path:GetWaypoints()
			if #raw >= 2 then
				local out: { Vector3 } = {}
				for i = 2, #raw do
					table.insert(out, raw[i].Position)
				end
				entity.waypoints = out
				entity.waypointIndex = 1
				return
			end
		end
		entity.waypoints = { toPos }
		entity.waypointIndex = 1
	end)
end

function MonsterCore.new(
	runtime: Folder,
	isPlayerAlive: (player: Player) -> boolean,
	onPlayerDamaged: ((player: Player, damage: number, killerKind: HorrorTypes.MonsterKind) -> ())?,
	onPlayerKilled: ((player: Player, killerKind: HorrorTypes.MonsterKind) -> ())?
): Core
	local envRayParams = RaycastParams.new()
	envRayParams.FilterType = Enum.RaycastFilterType.Exclude
	local self: Core = setmetatable({
		runtime = runtime,
		monsters = {},
		combatTargets = {},
		nextSerial = 0,
		lastPoseBroadcastAt = 0,
		envRayParams = envRayParams,
		envExcluded = {},
		cachedAutoDoor = nil,
		unregisterDoor = nil,
		isPlayerAlive = isPlayerAlive,
		onPlayerDamaged = onPlayerDamaged,
		onPlayerKilled = onPlayerKilled,
	}, MonsterCore)

	self.unregisterDoor = Door.RegisterActorProvider(function(): { Vector3 }
		local list: { Vector3 } = {}
		for _, m: MonsterEntity in self.monsters do
			if m.alive then
				table.insert(list, m.logicalPos)
			end
		end
		return list
	end)

	return self
end

function MonsterCore.RegisterCombatTarget(self: Core, target: CombatTarget): ()
	self.combatTargets[target.id] = target
end

function MonsterCore.UnregisterCombatTarget(self: Core, id: string): ()
	self.combatTargets[id] = nil
end

function MonsterCore.GetCombatTarget(self: Core, id: string): { position: Vector3, alive: boolean }?
	local target = self.combatTargets[id]
	if not target or not target.isAlive() then
		return nil
	end
	local pos = target.getPosition()
	if not pos then
		return nil
	end
	return {
		position = pos,
		alive = true,
	}
end

function MonsterCore.GetCombatTargetsInRadius(
	self: Core,
	center: Vector3,
	radius: number,
	heightTol: number
): { { id: string, position: Vector3 } }
	local out: { { id: string, position: Vector3 } } = {}
	local rSq = radius * radius
	for id, target in self.combatTargets do
		if target.isAlive() then
			local pos = target.getPosition()
			if pos then
				local dx = pos.X - center.X
				local dz = pos.Z - center.Z
				if dx * dx + dz * dz <= rSq and math.abs(pos.Y - center.Y) <= heightTol then
					table.insert(out, { id = id, position = pos })
				end
			end
		end
	end
	return out
end

function MonsterCore.DamageCombatTarget(
	self: Core,
	attacker: Player,
	id: string,
	damage: number,
	hitPos: Vector3,
	weaponLevel: number
): boolean
	local target = self.combatTargets[id]
	if not target or not target.isAlive() then
		return false
	end
	return target.onDamaged(attacker, damage, hitPos, weaponLevel)
end

function MonsterCore.ApplyMeleeHit(
	self: Core,
	attacker: Player,
	id: string,
	damage: number,
	maxRange: number,
	origin: Vector3
): boolean
	local target = self.combatTargets[id]
	if not target or not target.isAlive() then
		return false
	end
	local pos = target.getPosition()
	if not pos then
		return false
	end
	local delta = pos - origin
	if delta.Magnitude > maxRange or math.abs(delta.Y) > Config.Combat.Melee.HitboxHeight then
		return false
	end
	return target.onDamaged(attacker, damage, pos, 1)
end

local function BroadcastMonsterState(entity: MonsterEntity): ()
	HorrorNet.Broadcast({
		kind = "MonsterState",
		monsterId = entity.id,
		monsterKind = entity.spec.kind,
		modelName = entity.modelName,
		monsterState = entity.state,
		hp = entity.hp,
		maxHp = entity.maxHp,
		cframe = GetEntityCFrame(entity),
		targetUserId = if entity.targetPlayer then entity.targetPlayer.UserId else nil,
		enraged = entity.enraged,
		attackSeq = if entity.attackSeq > 0 then entity.attackSeq else nil,
		attackPhase = entity.attackPhase,
		attackAnimSpeed = if entity.attackPhase ~= nil then entity.attackAnimSpeed else nil,
	})
end

function MonsterCore.Spawn(self: Core, spec: MonsterSpec): MonsterEntity
	self.nextSerial += 1
	local id = string.format("Horror:%s:%d", spec.kind, self.nextSerial)
	local template = ModelTemplates.FindCharacter(spec.modelName)
	local rootHeight, combatCenterOffset, eyeHeightOffset = ResolveTemplateMetadata(template)
	local spawnPos = spec.spawnCFrame.Position
	local floorY = ComputeFloorY(self, spawnPos)
	local logicalPos = if floorY then Vector3.new(spawnPos.X, floorY + rootHeight, spawnPos.Z) else spawnPos
	local logicalFacing = FlatUnit(spec.spawnCFrame.LookVector, -Vector3.zAxis)
	local baseMonsterCfg: { [string]: any } = (Config.Horror.Monsters :: any)[spec.kind] or { AttackRange = spec.attackRange }
	local attackCfg = HorrorRules.ResolveMonsterAttackConfig(baseMonsterCfg, nil)
	local now = workspace:GetServerTimeNow()
	local emergeDur = spec.emergeStunSeconds or 0
	local entity: MonsterEntity = {
		id = id,
		spec = spec,
		modelName = spec.modelName,
		logicalPos = logicalPos,
		logicalFacing = logicalFacing,
		rootHeight = rootHeight,
		combatCenterOffset = combatCenterOffset,
		eyeHeightOffset = eyeHeightOffset,
		hp = spec.maxHp,
		maxHp = spec.maxHp,
		alive = true,
		enraged = false,
		chaseSpeedMultiplier = 1,
		state = if emergeDur > 0 then "Emerging" else "Patrol",
		targetPlayer = nil,
		approachPoint = nil,
		searchPoint = nil,
		patrolIndex = 1,
		patrolPauseUntil = 0,
		patrolPauseStartedAt = 0,
		patrolPauseBaseDir = logicalFacing,
		searchPauseStartedAt = 0,
		searchPauseBaseDir = logicalFacing,
		waypoints = {},
		waypointIndex = 1,
		nextPathAt = 0,
		pathComputing = false,
		pathToken = 0,
		lastMoveCheckAt = now,
		lastMoveCheckPos = logicalPos,
		stuckStage = 0,
		lastAttackAt = 0,
		nextAttackAllowedAt = 0,
		attackCfg = attackCfg,
		attackSeq = 0,
		attackPhase = nil,
		attackStartedAt = 0,
		attackWindup = attackCfg.windupSeconds,
		attackActive = attackCfg.activeSeconds,
		attackRecovery = attackCfg.recoverySeconds,
		attackAnimSpeed = attackCfg.animSpeed,
		attackHitPlayers = {},
		emergeUntil = if emergeDur > 0 then now + emergeDur else nil,
		expiresAt = if spec.durationSeconds then now + spec.durationSeconds else nil,
		lastBroadcastAt = 0,
	}
	self.monsters[id] = entity
	if emergeDur > 0 then
		entity.lastBroadcastAt = now
		BroadcastMonsterState(entity)
	end

	self:RegisterCombatTarget({
		id = id,
		kind = spec.kind,
		model = nil,
		getPosition = function(): Vector3?
			if not entity.alive then
				return nil
			end
			return GetEntityCFrame(entity):PointToWorldSpace(entity.combatCenterOffset)
		end,
		getHp = function(): (number, number)
			return entity.hp, entity.maxHp
		end,
		isAlive = function(): boolean
			return entity.alive
		end,
		onDamaged = function(attacker: Player, damage: number, hitPos: Vector3, _weaponLevel: number): boolean
			if not entity.alive then
				return false
			end
			entity.hp = math.max(0, entity.hp - math.max(0, damage))
			local killed = entity.hp <= 0
			HorrorNet.Broadcast({
				kind = "HorrorHit",
				targetId = id,
				actorUserId = attacker.UserId,
				hp = entity.hp,
				maxHp = entity.maxHp,
				hitPos = hitPos,
				killed = killed,
			})
			if killed then
				self:Despawn(id, "Killed", attacker)
			elseif entity.spec.onDamaged then
				entity.spec.onDamaged(attacker, damage, entity.hp, entity.maxHp)
			end
			return true
		end,
	})

	BroadcastMonsterState(entity)
	return entity
end

function MonsterCore.Despawn(self: Core, monsterId: string, reason: string, killer: Player?): ()
	local entity = self.monsters[monsterId]
	if not entity or not entity.alive then
		return
	end
	entity.alive = false
	entity.pathToken += 1
	entity.pathComputing = false
	self.monsters[monsterId] = nil
	self:UnregisterCombatTarget(monsterId)
	HorrorNet.Broadcast({
		kind = "MonsterState",
		monsterId = monsterId,
		monsterKind = entity.spec.kind,
		modelName = entity.modelName,
		monsterState = "Despawned",
		hp = 0,
		maxHp = entity.maxHp,
		cframe = GetEntityCFrame(entity),
		reason = reason,
	})
	if reason == "Killed" and entity.spec.onKilled then
		entity.spec.onKilled(killer, monsterId)
	elseif entity.spec.onDespawned then
		entity.spec.onDespawned(reason, monsterId)
	end
end

function MonsterCore.SetHp(self: Core, kind: HorrorTypes.MonsterKind, hp: number): boolean
	for id, entity in self.monsters do
		if entity.alive and entity.spec.kind == kind then
			entity.hp = math.clamp(hp, 0, entity.maxHp)
			HorrorNet.Broadcast({
				kind = "HorrorHit",
				targetId = id,
				hp = entity.hp,
				maxHp = entity.maxHp,
				hitPos = entity.logicalPos,
				killed = entity.hp <= 0,
			})
			if entity.hp <= 0 then
				self:Despawn(id, "Killed", nil)
			end
			return true
		end
	end
	return false
end

function MonsterCore.KillByKind(self: Core, kind: HorrorTypes.MonsterKind?): number
	local ids: { string } = {}
	for id, entity in self.monsters do
		if entity.alive and (kind == nil or entity.spec.kind == kind) then
			table.insert(ids, id)
		end
	end
	for _, id in ids do
		self:Despawn(id, "Killed", nil)
	end
	return #ids
end

function MonsterCore.ClearAll(self: Core): ()
	local ids: { string } = {}
	for id in self.monsters do
		table.insert(ids, id)
	end
	for _, id in ids do
		self:Despawn(id, "Reset", nil)
	end
end

function MonsterCore.GetMonsterViews(self: Core): { HorrorTypes.MonsterView }
	local list: { HorrorTypes.MonsterView } = {}
	for id, entity in self.monsters do
		if entity.alive then
			table.insert(list, {
				monsterId = id,
				kind = entity.spec.kind,
				modelName = entity.modelName,
				state = entity.state,
				hp = entity.hp,
				maxHp = entity.maxHp,
				cframe = GetEntityCFrame(entity),
				targetUserId = if entity.targetPlayer then entity.targetPlayer.UserId else nil,
				enraged = entity.enraged,
				attackSeq = if entity.attackSeq > 0 then entity.attackSeq else nil,
				attackPhase = entity.attackPhase,
				attackAnimSpeed = if entity.attackPhase ~= nil then entity.attackAnimSpeed else nil,
			})
		end
	end
	return list
end

function MonsterCore.HasKind(self: Core, kind: HorrorTypes.MonsterKind): boolean
	for _, entity in self.monsters do
		if entity.alive and entity.spec.kind == kind then
			return true
		end
	end
	return false
end

local function HasAttackLineOfSight(self: Core, entity: MonsterEntity, anchorPos: Vector3, targetPos: Vector3): boolean
	local origin = anchorPos + Vector3.new(0, entity.attackCfg.originHeight, 0)
	local delta = targetPos - origin
	if delta.Magnitude <= 0.35 then
		return true
	end
	local hit = workspace:Raycast(origin, delta, GetEnvironmentRaycastParams(self))
	return hit == nil
end

local function ApplyProtectedPlayerHit(humanoid: Humanoid, lethal: boolean, attackDamage: number): number
	local healthBefore = humanoid.Health
	local maximumDamage = math.max(healthBefore - LOCKED_HEALTH_MINIMUM, 0)
	if maximumDamage <= 0 then
		return 0
	end
	if lethal then
		humanoid.Health = LOCKED_HEALTH_MINIMUM
	else
		humanoid:TakeDamage(math.min(attackDamage, maximumDamage))
	end
	return healthBefore - humanoid.Health
end

local function ResolveActiveAttackHits(self: Core, entity: MonsterEntity): ()
	local cfg = entity.attackCfg
	local anchorPos = entity.logicalPos
	local leadCfg = GetTargetLeadConfig()
	local hitLeadScale = Config.Horror.Monsters.AttackHitLeadScale
	for _, player in Players:GetPlayers() do
		if entity.attackHitPlayers[player] or not self.isPlayerAlive(player) then
			continue
		end
		local char = player.Character
		local hum = if char then char:FindFirstChildOfClass("Humanoid") else nil
		local tRoot = if char then char:FindFirstChild("HumanoidRootPart") else nil
		if not hum or hum.Health <= 0 or not tRoot or not tRoot:IsA("BasePart") then
			continue
		end
		local targetZone = HorrorZoneService.ClassifyPosition(tRoot.Position)
		if not entity.spec.allowedZones[targetZone] then
			continue
		end
		if not HorrorRules.IsTargetInPredictedAttackHit(
			anchorPos,
			entity.logicalFacing,
			tRoot.Position,
			tRoot.AssemblyLinearVelocity,
			SafeGetPlayerPing(player),
			cfg.originHeight,
			cfg.hitRange,
			cfg.halfAngleDeg,
			cfg.closeRadius,
			cfg.verticalTolerance,
			leadCfg,
			hitLeadScale
		) then
			continue
		end
		if not HasAttackLineOfSight(self, entity, anchorPos, tRoot.Position) then
			continue
		end
		entity.attackHitPlayers[player] = true
		local lethal = entity.spec.lethal == true
		local damage = entity.spec.attackDamage
		if QuickCommandService.IsHealthLocked(player) then
			damage = ApplyProtectedPlayerHit(hum, lethal, damage)
			lethal = false
			if damage > 0 and self.onPlayerDamaged then
				self.onPlayerDamaged(player, damage, entity.spec.kind)
			end
		elseif lethal then
			hum.Health = 0
			if self.onPlayerKilled then
				self.onPlayerKilled(player, entity.spec.kind)
			end
		else
			hum:TakeDamage(entity.spec.attackDamage)
			if self.onPlayerDamaged then
				self.onPlayerDamaged(player, entity.spec.attackDamage, entity.spec.kind)
			end
			if hum.Health <= 0 and self.onPlayerKilled then
				self.onPlayerKilled(player, entity.spec.kind)
			end
		end
		HorrorNet.Broadcast({
			kind = "MonsterPlayerHit",
			monsterId = entity.id,
			monsterKind = entity.spec.kind,
			targetUserId = player.UserId,
			damage = damage,
			hitPos = tRoot.Position,
			knockbackDir = FlatUnit(tRoot.Position - anchorPos, entity.logicalFacing),
			lethal = lethal,
		})
	end
end

local function BeginMonsterAttack(entity: MonsterEntity, target: Player, now: number, aimTargetPos: Vector3?): ()
	local windup, active, recovery, animSpeed = HorrorRules.ComputeAttackTimings(entity.attackCfg, entity.enraged)
	entity.attackSeq += 1
	entity.attackPhase = "Windup"
	entity.attackStartedAt = now
	entity.attackWindup = windup
	entity.attackActive = active
	entity.attackRecovery = recovery
	entity.attackAnimSpeed = animSpeed
	table.clear(entity.attackHitPlayers)
	entity.lastAttackAt = now
	local speedMult = if entity.enraged then math.max(0.5, entity.attackCfg.enragedSpeedMultiplier) else 1.0
	local totalDur = windup + active + recovery
	entity.nextAttackAllowedAt = now + math.max(totalDur, entity.spec.attackCooldown / speedMult)
	entity.state = "Attack"
	local anchorPos = entity.logicalPos
	if aimTargetPos then
		entity.logicalFacing = FlatUnit(aimTargetPos - anchorPos, entity.logicalFacing)
	else
		local char = target.Character
		local tRoot = if char then char:FindFirstChild("HumanoidRootPart") else nil
		if tRoot and tRoot:IsA("BasePart") then
			entity.logicalFacing = FlatUnit(tRoot.Position - anchorPos, entity.logicalFacing)
		end
	end
	entity.lastMoveCheckAt = now
	entity.lastMoveCheckPos = anchorPos
	entity.lastBroadcastAt = now
	BroadcastMonsterState(entity)
end

local function StepWindupLunge(self: Core, entity: MonsterEntity, tRoot: BasePart, safeDt: number): ()
	if entity.attackCfg.windupMoveFactor <= 0 then
		return
	end
	local lungeSpeed = entity.spec.chaseSpeed * entity.chaseSpeedMultiplier * entity.attackCfg.windupMoveFactor
	local stopDist = entity.attackCfg.closeRadius * 0.75
	local flatDistToTarget = Vector3.new(tRoot.Position.X - entity.logicalPos.X, 0, tRoot.Position.Z - entity.logicalPos.Z).Magnitude
	if flatDistToTarget <= stopDist then
		return
	end
	local stepDist = math.min(lungeSpeed * safeDt, flatDistToTarget - stopDist)
	if stepDist <= 0.005 then
		return
	end
	local rayOrigin = entity.logicalPos + Vector3.new(0, 1.2, 0)
	local wallHit = workspace:Raycast(rayOrigin, entity.logicalFacing * (stepDist + 1.0), GetEnvironmentRaycastParams(self))
	if wallHit then
		return
	end
	local candidateFlat = Vector3.new(entity.logicalPos.X, 0, entity.logicalPos.Z) + entity.logicalFacing * stepDist
	local floorY = ComputeFloorY(self, Vector3.new(candidateFlat.X, entity.logicalPos.Y, candidateFlat.Z))
	local targetY = if floorY then floorY + entity.rootHeight else entity.logicalPos.Y
	local nextY = SmoothFloorY(entity.logicalPos.Y, targetY, safeDt)
	local nextPos = Vector3.new(candidateFlat.X, nextY, candidateFlat.Z)
	local nextZone = HorrorZoneService.ClassifyPosition(nextPos)
	if entity.spec.allowedZones[nextZone] then
		entity.logicalPos = nextPos
		entity.lastMoveCheckPos = nextPos
	end
end

local function StepActiveAttack(self: Core, entity: MonsterEntity, safeDt: number, now: number): boolean
	if entity.attackPhase == nil then
		return false
	end
	local elapsed = now - entity.attackStartedAt
	local nextPhase = HorrorRules.ResolveAttackPhase(elapsed, entity.attackWindup, entity.attackActive, entity.attackRecovery)
	entity.lastMoveCheckAt = now
	entity.lastMoveCheckPos = entity.logicalPos

	if nextPhase == nil then
		entity.attackPhase = nil
		table.clear(entity.attackHitPlayers)
		entity.state = if entity.targetPlayer and self.isPlayerAlive(entity.targetPlayer) then "Chase" else "Patrol"
		entity.lastBroadcastAt = now
		BroadcastMonsterState(entity)
		return false
	end

	local prevPhase = entity.attackPhase
	entity.attackPhase = nextPhase :: HorrorTypes.AttackPhase
	entity.state = "Attack"

	if nextPhase == "Windup" then
		local target = entity.targetPlayer
		if target and self.isPlayerAlive(target) then
			local char = target.Character
			local tRoot = if char then char:FindFirstChild("HumanoidRootPart") else nil
			if tRoot and tRoot:IsA("BasePart") then
				local desired = FlatUnit(tRoot.Position - entity.logicalPos, entity.logicalFacing)
				entity.logicalFacing = SmoothFacing(entity.logicalFacing, desired, safeDt, Config.Horror.Monsters.AttackWindupTurnRate)
				StepWindupLunge(self, entity, tRoot, safeDt)
			end
		end
	elseif nextPhase == "Active" then
		ResolveActiveAttackHits(self, entity)
	end

	if nextPhase ~= prevPhase or now - entity.lastBroadcastAt >= MONSTER_STATE_KEEPALIVE_INTERVAL then
		entity.lastBroadcastAt = now
		BroadcastMonsterState(entity)
	end
	return true
end

local function ApplyLookSweep(entity: MonsterEntity, now: number, startedAt: number, baseDir: Vector3, sweepDeg: number): ()
	local dir = FlatUnit(baseDir, entity.logicalFacing)
	local yaw = math.sin((now - startedAt) * 2.2) * math.rad(sweepDeg)
	local rotated = CFrame.Angles(0, yaw, 0):VectorToWorldSpace(dir)
	entity.logicalFacing = rotated
	entity.lastMoveCheckAt = now
	entity.lastMoveCheckPos = entity.logicalPos
end

function MonsterCore.Step(self: Core, dt: number, now: number): ()
	local safeDt = math.min(dt, 0.1)
	local toExpire: { string } = {}
	for id, entity in self.monsters do
		if entity.alive and entity.expiresAt and now >= entity.expiresAt then
			table.insert(toExpire, id)
		end
	end
	for _, id in toExpire do
		self:Despawn(id, "Timeout", nil)
	end

	for id, entity in self.monsters do
		if not entity.alive then
			continue
		end

		if entity.emergeUntil then
			if now < entity.emergeUntil then
				entity.state = "Emerging"
				entity.lastMoveCheckAt = now
				entity.lastMoveCheckPos = entity.logicalPos
				if now - entity.lastBroadcastAt >= MONSTER_STATE_KEEPALIVE_INTERVAL then
					entity.lastBroadcastAt = now
					BroadcastMonsterState(entity)
				end
				continue
			end
			entity.emergeUntil = nil
			entity.state = "Patrol"
			entity.lastMoveCheckAt = now
			entity.lastMoveCheckPos = entity.logicalPos
			entity.lastBroadcastAt = now
			BroadcastMonsterState(entity)
		end

		if StepActiveAttack(self, entity, safeDt, now) then
			continue
		end

		local targetGoal: Vector3? = nil
		local speed = entity.spec.patrolSpeed
		local isPausing = false
		if entity.targetPlayer and self.isPlayerAlive(entity.targetPlayer) then
			local char = entity.targetPlayer.Character
			local hum = if char then char:FindFirstChildOfClass("Humanoid") else nil
			local tRoot = if char then char:FindFirstChild("HumanoidRootPart") else nil
			if hum and hum.Health > 0 and tRoot and tRoot:IsA("BasePart") then
				local tz = HorrorZoneService.ClassifyPosition(tRoot.Position)
				if entity.spec.allowedZones[tz] then
					entity.patrolPauseUntil = 0
					local ping = SafeGetPlayerPing(entity.targetPlayer)
					local tVel = tRoot.AssemblyLinearVelocity
					local leadCfg = GetTargetLeadConfig()
					local chaseGoal = ResolvePredictedTargetPosition(
						self,
						tRoot.Position,
						tVel,
						ping,
						entity.spec.allowedZones,
						Config.Horror.Monsters.ChaseLeadFactor
					)
					targetGoal = chaseGoal
					entity.state = "Chase"
					speed = entity.spec.chaseSpeed * entity.chaseSpeedMultiplier
					local cfg = entity.attackCfg
					local anchorPos = entity.logicalPos
					local windupLungeSpeed = speed * cfg.windupMoveFactor
					if now >= entity.nextAttackAllowedAt and HorrorRules.IsTargetInPredictedAttackTrigger(
						anchorPos,
						tRoot.Position,
						tVel,
						ping,
						cfg.originHeight,
						cfg.triggerRange,
						cfg.verticalTolerance,
						leadCfg,
						windupLungeSpeed
					) then
						local attackAimPos = ResolvePredictedTargetPosition(
							self,
							tRoot.Position,
							tVel,
							ping,
							entity.spec.allowedZones,
							1.0
						)
						BeginMonsterAttack(entity, entity.targetPlayer, now, attackAimPos)
						continue
					end
					local rawFlatDist = Vector3.new(tRoot.Position.X - anchorPos.X, 0, tRoot.Position.Z - anchorPos.Z).Magnitude
					local predFlatDist = Vector3.new(chaseGoal.X - anchorPos.X, 0, chaseGoal.Z - anchorPos.Z).Magnitude
					if rawFlatDist <= cfg.closeRadius * 0.75
						and predFlatDist <= cfg.closeRadius * 0.75
						and math.abs(tRoot.Position.Y - (anchorPos.Y + cfg.originHeight)) <= cfg.verticalTolerance
					then
						local desired = FlatUnit(chaseGoal - anchorPos, entity.logicalFacing)
						entity.logicalFacing = SmoothFacing(entity.logicalFacing, desired, safeDt, MONSTER_CHASE_TURN_RATE)
						entity.lastMoveCheckAt = now
						entity.lastMoveCheckPos = anchorPos
						if now - entity.lastBroadcastAt >= MONSTER_STATE_KEEPALIVE_INTERVAL then
							entity.lastBroadcastAt = now
							BroadcastMonsterState(entity)
						end
						continue
					end
				else
					entity.targetPlayer = nil
				end
			end
		end

		if not targetGoal and entity.searchPoint then
			local sz = HorrorZoneService.ClassifyPosition(entity.searchPoint)
			if entity.spec.allowedZones[sz] then
				entity.patrolPauseUntil = 0
				entity.state = "Search"
				local flatSearch = Vector3.new(entity.searchPoint.X - entity.logicalPos.X, 0, entity.searchPoint.Z - entity.logicalPos.Z)
				if flatSearch.Magnitude < 3.0 and math.abs(entity.searchPoint.Y - entity.logicalPos.Y) < 6.0 then
					isPausing = true
					if entity.searchPauseStartedAt <= 0 then
						entity.searchPauseStartedAt = now
						entity.searchPauseBaseDir = entity.logicalFacing
					end
					ApplyLookSweep(entity, now, entity.searchPauseStartedAt, entity.searchPauseBaseDir, Config.Horror.FogHunt.PatrolLookSweepDeg)
				else
					entity.searchPauseStartedAt = 0
					targetGoal = entity.searchPoint
					speed = entity.spec.patrolSpeed * 1.25
				end
			else
				entity.searchPauseStartedAt = 0
				entity.searchPoint = nil
			end
		else
			entity.searchPauseStartedAt = 0
		end

		if not targetGoal and not isPausing and entity.approachPoint then
			local az = HorrorZoneService.ClassifyPosition(entity.approachPoint)
			if entity.spec.allowedZones[az] then
				entity.patrolPauseUntil = 0
				targetGoal = entity.approachPoint
				entity.state = "Approach"
				speed = entity.spec.patrolSpeed * 1.15
			else
				entity.approachPoint = nil
			end
		end

		if not targetGoal and not isPausing then
			local pts = entity.spec.patrolPoints
			if entity.patrolPauseUntil > 0 then
				if now < entity.patrolPauseUntil then
					entity.state = "PatrolPause"
					isPausing = true
					ApplyLookSweep(entity, now, entity.patrolPauseStartedAt, entity.patrolPauseBaseDir, Config.Horror.FogHunt.PatrolLookSweepDeg)
				else
					entity.patrolPauseUntil = 0
					if #pts > 0 then
						entity.patrolIndex = (entity.patrolIndex % #pts) + 1
						entity.nextPathAt = 0
						ResetEntityPath(entity)
					end
				end
			end

			if not isPausing then
				entity.state = "Patrol"
				if #pts > 0 then
					if entity.patrolIndex > #pts then
						entity.patrolIndex = 1
					end
					local patrolGoal: Vector3? = pts[entity.patrolIndex]
					if patrolGoal then
						local flatPatrol = Vector3.new(patrolGoal.X - entity.logicalPos.X, 0, patrolGoal.Z - entity.logicalPos.Z)
						if flatPatrol.Magnitude < 3.5 and math.abs(patrolGoal.Y - entity.logicalPos.Y) < 6.0 then
							if entity.spec.enablePatrolPause then
								local minPause = Config.Horror.FogHunt.PatrolPauseMin
								local maxPause = Config.Horror.FogHunt.PatrolPauseMax
								entity.patrolPauseStartedAt = now
								entity.patrolPauseUntil = now + minPause + (maxPause - minPause) * math.random()
								entity.patrolPauseBaseDir = entity.logicalFacing
								entity.state = "PatrolPause"
								isPausing = true
								entity.lastMoveCheckAt = now
								entity.lastMoveCheckPos = entity.logicalPos
							else
								entity.patrolIndex = (entity.patrolIndex % #pts) + 1
								targetGoal = pts[entity.patrolIndex]
								entity.nextPathAt = 0
							end
						else
							targetGoal = patrolGoal
						end
					end
				end
			end
		end

		if targetGoal and not isPausing then
			if now >= entity.nextPathAt or #entity.waypoints == 0 then
				entity.nextPathAt = now + Config.Horror.Monsters.PathRecomputeSeconds
				RequestWaypoints(self, entity, entity.logicalPos, targetGoal)
			end
			while entity.waypointIndex <= #entity.waypoints do
				local wp = entity.waypoints[entity.waypointIndex]
				local flat = Vector3.new(wp.X - entity.logicalPos.X, 0, wp.Z - entity.logicalPos.Z)
				if flat.Magnitude < 1.8 and math.abs(wp.Y - entity.logicalPos.Y) < 4.5 then
					entity.waypointIndex += 1
				else
					break
				end
			end
			local moveTarget = entity.waypoints[entity.waypointIndex] or targetGoal
			local flatDelta = Vector3.new(moveTarget.X - entity.logicalPos.X, 0, moveTarget.Z - entity.logicalPos.Z)
			if flatDelta.Magnitude > 0.05 then
				local stepDist = math.min(flatDelta.Magnitude, speed * safeDt)
				local dir = flatDelta.Unit
				local candidatePos = entity.logicalPos + dir * stepDist
				local floorY = ComputeFloorY(self, candidatePos)
				local targetY = if floorY then floorY + entity.rootHeight else moveTarget.Y + entity.rootHeight * 0.5
				local nextY = SmoothFloorY(entity.logicalPos.Y, targetY, safeDt)
				local nextPos = Vector3.new(candidatePos.X, nextY, candidatePos.Z)
				local nextZone = HorrorZoneService.ClassifyPosition(nextPos)
				if entity.spec.allowedZones[nextZone] then
					local turnRate = if entity.state == "Chase" then MONSTER_CHASE_TURN_RATE else MONSTER_WALK_TURN_RATE
					entity.logicalFacing = SmoothFacing(entity.logicalFacing, dir, safeDt, turnRate)
					entity.logicalPos = nextPos
				else
					-- 严禁跨出允许区域：清空路径并切换巡逻点
					ResetEntityPath(entity)
					entity.targetPlayer = nil
					entity.searchPoint = nil
					entity.approachPoint = nil
					if #entity.spec.patrolPoints > 0 then
						entity.patrolIndex = (entity.patrolIndex % #entity.spec.patrolPoints) + 1
					end
				end
			end
		end

		-- 1.2s 卡死自愈机制
		if now - entity.lastMoveCheckAt >= Config.Horror.Monsters.StuckCheckSeconds then
			local moved = (entity.logicalPos - entity.lastMoveCheckPos).Magnitude
			entity.lastMoveCheckAt = now
			entity.lastMoveCheckPos = entity.logicalPos
			if moved < Config.Horror.Monsters.StuckMinDistance then
				entity.stuckStage += 1
				if entity.stuckStage == 1 then
					entity.nextPathAt = 0
				elseif entity.stuckStage == 2 then
					entity.waypointIndex += 1
				else
					entity.stuckStage = 0
					local pts = entity.spec.patrolPoints
					if #pts > 0 then
						local bestPt = pts[1]
						local bestDist = math.huge
						for _, pt in pts do
							local d = (pt - entity.logicalPos).Magnitude
							if d < bestDist then
								bestDist = d
								bestPt = pt
							end
						end
						entity.logicalPos = bestPt + Vector3.new(0, entity.rootHeight, 0)
						ResetEntityPath(entity)
					end
				end
			else
				entity.stuckStage = 0
			end
		end

		if now - entity.lastBroadcastAt >= MONSTER_STATE_KEEPALIVE_INTERVAL then
			entity.lastBroadcastAt = now
			BroadcastMonsterState(entity)
		end
	end

	if now - self.lastPoseBroadcastAt >= MONSTER_POSE_BROADCAST_INTERVAL then
		self.lastPoseBroadcastAt = now
		local poses: { HorrorTypes.MonsterPosePacket } = {}
		for id, entity in self.monsters do
			if entity.alive then
				table.insert(poses, {
					id = id,
					cframe = GetEntityCFrame(entity),
				})
			end
		end
		if #poses > 0 then
			HorrorNet.BroadcastMonsterPoses(poses)
		end
	end
end

function MonsterCore.Destroy(self: Core): ()
	self:ClearAll()
	if self.unregisterDoor then
		self.unregisterDoor()
		self.unregisterDoor = nil
	end
end

return MonsterCore
