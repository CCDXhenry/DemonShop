-- 怪物核心框架与统一战斗目标注册表：驱动怪物 A/B/C 混合寻路、区域硬约束、防卡死与武器受击结算
--!strict
local NightFilm = require(script.Parent.NightFilm)
local PathfindingService = game:GetService("PathfindingService")
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local Shared = ReplicatedStorage.Scripts.Shared
local Config = require(Shared.GameConfig)
local ModelTemplates = require(Shared.ModelTemplates)
local HorrorTypes = require(Shared.HorrorTypes)
local HorrorRules = require(Shared.HorrorRules)
local HorrorNet = require(Shared.HorrorNet)
local BulletPassiveRules = require(Shared.BulletPassiveRules)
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
	getHitBounds: (() -> (number, number))?,
	getHeadInfo: (() -> (number?, boolean))?,
	getHp: () -> (number, number),
	isAlive: () -> boolean,
	onDamaged: (attacker: Player?, damage: number, hitPos: Vector3, weaponLevel: number, isHeadshot: boolean?, damageSource: string?) -> boolean,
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
	attackRange: number?,
	attackCooldown: number,
	durationSeconds: number?,
	enablePatrolPause: boolean?,
	emergeStunSeconds: number?,
	summonRitual: HorrorTypes.MonsterRitualSummon?,
	emergeLeapTargetPos: Vector3?,
	emergeChargeSeconds: number?,
	emergeLeapSeconds: number?,
	emergePeakHeight: number?,
	spawnCFrame: CFrame,
	patrolPoints: { Vector3 },
	onDamaged: ((attacker: Player?, damage: number, newHp: number, maxHp: number) -> ())?,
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
	freezeUntil: number?,
	freezeFactor: number?,
	state: string, -- "Patrol" | "PatrolPause" | "Approach" | "Search" | "Chase" | "Attack"
	targetPlayer: Player?,
	approachPoint: Vector3?,
	searchPoint: Vector3?,
	patrolPointSampler: ((lastPos: Vector3?) -> Vector3?)?,
	patrolSampledGoal: Vector3?,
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
	pathBlocked: boolean,
	pathToken: number,
	lastZone: string?,
	lastMoveCheckAt: number,
	lastMoveCheckPos: Vector3,
	stuckStage: number,
	lastAttackAt: number,
	nextAttackAllowedAt: number,
	attackCfg: HorrorRules.MonsterAttackConfig,
	attackTriggerVolume: HorrorRules.AttackVolume?,
	attackHitVolume: HorrorRules.AttackVolume?,
	closeStopDistance: number,
	attackSeq: number,
	attackPhase: HorrorTypes.AttackPhase?,
	attackStartedAt: number,
	attackWindup: number,
	attackActive: number,
	attackRecovery: number,
	attackAnimSpeed: number,
	attackHitPlayers: { [Player]: boolean },
	emergeUntil: number?,
	emergeStartedAt: number?,
	emergeStartPos: Vector3?,
	emergeEndPos: Vector3?,
	emergeChargeSeconds: number,
	emergeLeapSeconds: number,
	emergePeakHeight: number,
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

local function GetFootCheckPos(pos: Vector3, rootHeight: number): Vector3
	return Vector3.new(pos.X, pos.Y - rootHeight + 2.0, pos.Z)
end

local function ComputeFloorYFromFoot(self: Core, footPos: Vector3): number?
	local params = GetEnvironmentRaycastParams(self)
	-- 先检测头顶是否有低矮楼梯底板或天花板，避免向下探地射线穿透到上层楼梯踏步面
	local maxStartY = footPos.Y + 1.5
	local ceilHit = workspace:Raycast(Vector3.new(footPos.X, footPos.Y + 0.5, footPos.Z), Vector3.new(0, 1.5, 0), params)
	if ceilHit then
		maxStartY = math.min(maxStartY, ceilHit.Position.Y - 0.1)
	end
	local rayOrigin = Vector3.new(footPos.X, maxStartY, footPos.Z)
	local downDist = math.max(2.0, maxStartY - footPos.Y + 4.5)
	local hit = workspace:Raycast(rayOrigin, Vector3.new(0, -downDist, 0), params)
	if hit and hit.Normal.Y > 0.35 and (hit.Position.Y - footPos.Y) <= 1.8 then
		return hit.Position.Y
	end
	return nil
end

local function ComputeFloorY(self: Core, pos: Vector3, rootHeight: number?): number?
	if rootHeight and rootHeight > 0 then
		return ComputeFloorYFromFoot(self, Vector3.new(pos.X, pos.Y - rootHeight, pos.Z))
	end
	return ComputeFloorYFromFoot(self, pos)
end

local function ResolveModelScaleRatio(model: Model?): number
	if not model then
		return 1.0
	end
	local baseScale = model:GetAttribute("BaseScale")
	if type(baseScale) == "number" and baseScale > 0 then
		return math.clamp(model:GetScale() / baseScale, 0.25, 5.0)
	end
	return 1.0
end

local function ComputeRootHeight(model: Model, root: BasePart): number
	if root.Name == "RootPart" then
		return root.Size.Y * 0.5
	end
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

local function ResolveAttackVolume(template: Model?, root: BasePart?, partName: string): HorrorRules.AttackVolume?
	if not template or not root then
		return nil
	end
	local inst = template:FindFirstChild(partName)
	if not inst or not inst:IsA("BasePart") then
		warn(string.format("[MonsterCore] 怪物模板 %s 缺少 %s 实例，将禁止发起攻击", template.Name, partName))
		return nil
	end
	local shape = if inst:IsA("Part") then inst.Shape.Name else "Block"
	return {
		localCFrame = root.CFrame:ToObjectSpace(inst.CFrame),
		size = inst.Size,
		shape = shape,
	}
end

local function ComputeCloseStopDistance(triggerVol: HorrorRules.AttackVolume?): number
	if not triggerVol then
		return 1.8
	end
	local horizSpan = if triggerVol.shape == "Cylinder"
		then math.min(triggerVol.size.Y, triggerVol.size.Z)
		else math.min(triggerVol.size.X, triggerVol.size.Z)
	return math.clamp(horizSpan * 0.25, 1.4, 3.8)
end

local function ResolveTemplateMetadata(template: Model?): (number, Vector3, number, number, number)
	if not template then
		return 3.01, Vector3.zero, 2.2, 2.2, 3.0
	end
	local root = template.PrimaryPart or template:FindFirstChild("HumanoidRootPart") or template:FindFirstChildWhichIsA("BasePart")
	local rootHeight = if root and root:IsA("BasePart") then ComputeRootHeight(template, root) else 3.01
	local centerOffset = Vector3.zero
	local eyeHeight = 2.2
	local combatHitRadius = 2.2
	local combatHalfHeight = math.max(3.5, math.min(rootHeight * 0.55, 6.5))

	local vfx = template:FindFirstChild("VfxInstance")
	if vfx and vfx:IsA("BasePart") and root and root:IsA("BasePart") then
		if template:GetAttribute("UseLiveGrounding") == true then
			centerOffset = Vector3.new(0, math.clamp(vfx.Size.Y * 0.25, 2.0, 5.0), 0)
		else
			centerOffset = root.CFrame:PointToObjectSpace(vfx.Position)
		end
		eyeHeight = vfx.Size.Y * 0.78
		combatHitRadius = math.clamp(math.max(vfx.Size.X, vfx.Size.Z) * 0.65, 2.2, 8.0)
		combatHalfHeight = math.clamp(vfx.Size.Y * 0.5, 3.0, 7.0)
		return rootHeight, centerOffset, eyeHeight, combatHitRadius, combatHalfHeight
	end

	local offsetYAttr = template:GetAttribute("CombatCenterOffsetY")
	if type(offsetYAttr) == "number" then
		centerOffset = Vector3.new(0, offsetYAttr, 0)
	elseif root and root:IsA("BasePart") then
		local centerName = template:GetAttribute("CombatCenterPart")
		local centerInst = if type(centerName) == "string" and centerName ~= ""
			then template:FindFirstChild(centerName)
			else template:FindFirstChild("UpperTorso")
		if centerInst and centerInst:IsA("BasePart") then
			centerOffset = root.CFrame:PointToObjectSpace(centerInst.Position)
		end
	end
	local eyeAttr = template:GetAttribute("EyeHeightOffset")
	if type(eyeAttr) == "number" then
		eyeHeight = eyeAttr
	end
	local hitRadiusAttr = template:GetAttribute("CombatHitRadius")
	if type(hitRadiusAttr) == "number" then
		combatHitRadius = hitRadiusAttr
	end
	return rootHeight, centerOffset, eyeHeight, combatHitRadius, combatHalfHeight
end

local function HasDirectWalkLineOfSight(self: Core, fromPos: Vector3, toPos: Vector3): boolean
	if math.abs(toPos.Y - fromPos.Y) > 4.5 then
		return false
	end
	local flatDelta = Vector3.new(toPos.X - fromPos.X, 0, toPos.Z - fromPos.Z)
	if flatDelta.Magnitude <= 0.5 then
		return true
	end
	local params = GetEnvironmentRaycastParams(self)
	local ankleOrigin = Vector3.new(fromPos.X, fromPos.Y + 0.5, fromPos.Z)
	if workspace:Raycast(ankleOrigin, flatDelta, params) then
		return false
	end
	local torsoOrigin = Vector3.new(fromPos.X, fromPos.Y + 2.5, fromPos.Z)
	if workspace:Raycast(torsoOrigin, flatDelta, params) then
		return false
	end
	return true
end

local function BuildHybridWaypoints(
	self: Core,
	fromPos: Vector3,
	toPos: Vector3,
	allowedZones: { [string]: boolean }
): { Vector3 }?
	local fromZone: HorrorTypes.ZoneKind = HorrorZoneService.ClassifyPosition(fromPos) :: any
	local toZone: HorrorTypes.ZoneKind = HorrorZoneService.ClassifyPosition(toPos) :: any
	local bridge = HorrorZoneService.GetStairBridge()
	local bridgeWaypoints = HorrorRules.BuildStairBridgeWaypoints(fromZone, toZone, toPos, bridge, allowedZones)
	if bridgeWaypoints then
		return bridgeWaypoints
	end

	local flatDist = Vector3.new(toPos.X - fromPos.X, 0, toPos.Z - fromPos.Z).Magnitude
	if flatDist <= Config.Horror.Monsters.DirectChaseDistance and HasDirectWalkLineOfSight(self, fromPos, toPos) then
		return { toPos }
	end

	return nil
end

local function ResetEntityPath(entity: MonsterEntity): ()
	entity.pathToken += 1
	entity.pathComputing = false
	entity.pathBlocked = false
	entity.waypoints = {}
	entity.waypointIndex = 1
end

local function RequestWaypoints(self: Core, entity: MonsterEntity, fromPos: Vector3, toPos: Vector3): ()
	local syncWaypoints = BuildHybridWaypoints(self, fromPos, toPos, entity.spec.allowedZones)
	if syncWaypoints then
		entity.pathToken += 1
		entity.pathComputing = false
		entity.pathBlocked = false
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
			AgentHeight = 4.8,
			AgentCanJump = false,
			WaypointSpacing = 3.5,
		})
		local ok = pcall(function(): ()
			path:ComputeAsync(fromPos, toPos)
		end)

		local current = self.monsters[monsterId]
		if current ~= entity or not entity.alive or entity.pathToken ~= token then
			return
		end

		entity.pathComputing = false
		if ok and (path.Status == Enum.PathStatus.Success or path.Status == Enum.PathStatus.ClosestNoPath) then
			local raw = path:GetWaypoints()
			if #raw >= 2 then
				local out: { Vector3 } = {}
				for i = 2, #raw do
					table.insert(out, raw[i].Position)
				end
				entity.pathBlocked = false
				entity.waypoints = out
				entity.waypointIndex = 1
				return
			elseif #raw == 1 and path.Status == Enum.PathStatus.ClosestNoPath then
				-- 已处于 NavMesh 最近可达边缘，原地保持压迫而非直线穿模
				entity.pathBlocked = true
				entity.waypoints = {}
				entity.waypointIndex = 1
				return
			end
		end
		entity.pathBlocked = true
		entity.waypoints = {}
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

function MonsterCore.GetCombatTarget(self: Core, id: string): { position: Vector3, alive: boolean, radius: number?, halfHeight: number?, headY: number?, allowHeadshot: boolean? }?
	local target = self.combatTargets[id]
	if not target or not target.isAlive() then
		return nil
	end
	local pos = target.getPosition()
	if not pos then
		return nil
	end
	local radius: number? = nil
	local halfHeight: number? = nil
	if target.getHitBounds then
		radius, halfHeight = target.getHitBounds()
	end
	local headY: number? = nil
	local allowHeadshot = false
	if target.getHeadInfo then
		headY, allowHeadshot = target.getHeadInfo()
	end
	return {
		position = pos,
		alive = true,
		radius = radius,
		halfHeight = halfHeight,
		headY = headY,
		allowHeadshot = allowHeadshot,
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
				if target.getHitBounds then
					local tRadius, tHalfHeight = target.getHitBounds()
					local surfaceHoriz, surfaceVert = HorrorRules.ComputeEggSurfaceDistance(center, pos, tRadius, tHalfHeight)
					if surfaceHoriz <= radius and surfaceVert <= heightTol then
						table.insert(out, { id = id, position = pos })
					end
				else
					local dx = pos.X - center.X
					local dz = pos.Z - center.Z
					if dx * dx + dz * dz <= rSq and math.abs(pos.Y - center.Y) <= heightTol then
						table.insert(out, { id = id, position = pos })
					end
				end
			end
		end
	end
	return out
end

function MonsterCore.DamageCombatTarget(
	self: Core,
	attacker: Player?,
	id: string,
	damage: number,
	hitPos: Vector3,
	weaponLevel: number,
	isHeadshot: boolean?,
	damageSource: string?
): boolean
	local target = self.combatTargets[id]
	if not target or not target.isAlive() then
		return false
	end
	return target.onDamaged(attacker, damage, hitPos, weaponLevel, isHeadshot, damageSource)
end

function MonsterCore.ApplyFreeze(self: Core, id: string, duration: number, slowFactor: number): boolean
	local entity = self.monsters[id]
	if not entity or not entity.alive then
		return false
	end
	local now = workspace:GetServerTimeNow()
	entity.freezeUntil = math.max(entity.freezeUntil or 0, now + math.max(0, duration))
	entity.freezeFactor = math.clamp(slowFactor, 0.05, 1)
	return true
end

function MonsterCore.ApplyMeleeHit(
	self: Core,
	attacker: Player,
	id: string,
	damage: number,
	maxRange: number,
	origin: Vector3,
	isHeadshot: boolean?,
	damageSource: string?,
	requestedHitPos: Vector3?
): boolean
	local target = self.combatTargets[id]
	if not target or not target.isAlive() then
		return false
	end
	local pos = target.getPosition()
	if not pos then
		return false
	end
	if target.getHitBounds then
		local tRadius, tHalfHeight = target.getHitBounds()
		local surfaceHoriz, surfaceVert = HorrorRules.ComputeEggSurfaceDistance(origin, pos, tRadius, tHalfHeight)
		if surfaceHoriz > maxRange or surfaceVert > Config.Combat.Melee.HitboxHeight then
			return false
		end
		local dir = FlatUnit(origin - pos, Vector3.zAxis)
		local surfaceHitPos = Vector3.new(
			pos.X + dir.X * tRadius,
			math.clamp(origin.Y + 1.0, pos.Y - tHalfHeight, pos.Y + tHalfHeight),
			pos.Z + dir.Z * tRadius
		)
		local tolerance = math.max(6.0, tRadius + tHalfHeight + 2.5)
		local finalHitPos = if requestedHitPos and (requestedHitPos - pos).Magnitude <= tolerance
			then requestedHitPos
			else surfaceHitPos
		return target.onDamaged(attacker, damage, finalHitPos, 1, isHeadshot, damageSource or "Melee")
	end
	local delta = pos - origin
	if delta.Magnitude > maxRange or math.abs(delta.Y) > Config.Combat.Melee.HitboxHeight then
		return false
	end
	local finalHitPos = if requestedHitPos and (requestedHitPos - pos).Magnitude <= 6.0
		then requestedHitPos
		else pos
	return target.onDamaged(attacker, damage, finalHitPos, 1, isHeadshot, damageSource or "Melee")
end

local function BroadcastMonsterState(entity: MonsterEntity): ()
	HorrorNet.Broadcast({
		kind = "MonsterState",
		monsterId = entity.id,
		monsterKind = entity.spec.kind,
		modelName = entity.modelName,
		monsterState = entity.state,
		summonRitual = if entity.state == "Emerging" then entity.spec.summonRitual else nil,
		hp = entity.hp,
		maxHp = entity.maxHp,
		cframe = GetEntityCFrame(entity),
		targetUserId = if entity.targetPlayer then entity.targetPlayer.UserId else nil,
		enraged = entity.enraged,
		attackSeq = if entity.attackSeq > 0 then entity.attackSeq else nil,
		attackPhase = entity.attackPhase,
		attackAnimSpeed = if entity.attackPhase ~= nil then entity.attackAnimSpeed else nil,
		attackStartedAt = if entity.attackPhase then entity.attackStartedAt else nil,
		attackWindupEndsAt = if entity.attackPhase then entity.attackStartedAt + entity.attackWindup else nil,
	})
end

function MonsterCore.Spawn(self: Core, spec: MonsterSpec): MonsterEntity
	self.nextSerial += 1
	local id = string.format("Horror:%s:%d", spec.kind, self.nextSerial)
	local template = ModelTemplates.FindCharacter(spec.modelName)
	local rootHeight, combatCenterOffset, eyeHeightOffset, combatHitRadius, combatHalfHeight = ResolveTemplateMetadata(template)
	local templateRoot = if template
		then (template.PrimaryPart or template:FindFirstChild("HumanoidRootPart") or template:FindFirstChildWhichIsA("BasePart"))
		else nil
	local rootPart = if templateRoot and templateRoot:IsA("BasePart") then templateRoot else nil
	local attackTriggerVolume = ResolveAttackVolume(template, rootPart, "AttackTriggerRange")
	local attackHitVolume = ResolveAttackVolume(template, rootPart, "AttackHitRange")
	local closeStopDistance = ComputeCloseStopDistance(attackTriggerVolume)
	local spawnPos = spec.spawnCFrame.Position
	local floorY = ComputeFloorYFromFoot(self, spawnPos)
	local logicalPos = if floorY then Vector3.new(spawnPos.X, floorY + rootHeight, spawnPos.Z) else spawnPos
	local logicalFacing = FlatUnit(spec.spawnCFrame.LookVector, -Vector3.zAxis)
	local baseMonsterCfg: { [string]: any } = (Config.Horror.Monsters :: any)[spec.kind] or {}
	local attackCfg = HorrorRules.ResolveMonsterAttackConfig(baseMonsterCfg, nil)
	local now = workspace:GetServerTimeNow()
	local emergeDur = spec.emergeStunSeconds or 0
	local emergeStartPos: Vector3? = nil
	local emergeEndPos: Vector3? = nil
	if emergeDur > 0 and spec.emergeLeapTargetPos then
		local targetPos = spec.emergeLeapTargetPos
		local landFloorY = ComputeFloorYFromFoot(self, targetPos)
		local endY = if landFloorY then landFloorY + rootHeight else targetPos.Y + rootHeight
		emergeStartPos = logicalPos
		emergeEndPos = Vector3.new(targetPos.X, endY, targetPos.Z)
	end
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
		freezeUntil = nil,
		freezeFactor = nil,
		state = if emergeDur > 0 then "Emerging" else "Patrol",
		targetPlayer = nil,
		approachPoint = nil,
		searchPoint = nil,
		patrolPointSampler = nil,
		patrolSampledGoal = nil,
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
		pathBlocked = false,
		pathToken = 0,
		lastZone = nil,
		lastMoveCheckAt = now,
		lastMoveCheckPos = logicalPos,
		stuckStage = 0,
		lastAttackAt = 0,
		nextAttackAllowedAt = 0,
		attackCfg = attackCfg,
		attackTriggerVolume = attackTriggerVolume,
		attackHitVolume = attackHitVolume,
		closeStopDistance = closeStopDistance,
		attackSeq = 0,
		attackPhase = nil,
		attackStartedAt = 0,
		attackWindup = attackCfg.windupSeconds,
		attackActive = attackCfg.activeSeconds,
		attackRecovery = attackCfg.recoverySeconds,
		attackAnimSpeed = attackCfg.animSpeed,
		attackHitPlayers = {},
		emergeUntil = if emergeDur > 0 then now + emergeDur else nil,
		emergeStartedAt = if emergeDur > 0 then now else nil,
		emergeStartPos = emergeStartPos,
		emergeEndPos = emergeEndPos,
		emergeChargeSeconds = spec.emergeChargeSeconds or 0,
		emergeLeapSeconds = spec.emergeLeapSeconds or 0,
		emergePeakHeight = spec.emergePeakHeight or 0,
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
		getHitBounds = function(): (number, number)
			return combatHitRadius, combatHalfHeight
		end,
		getHeadInfo = function(): (number?, boolean)
			return entity.logicalPos.Y - entity.rootHeight + entity.eyeHeightOffset, true
		end,
		getHp = function(): (number, number)
			return entity.hp, entity.maxHp
		end,
		isAlive = function(): boolean
			return entity.alive
		end,
		onDamaged = function(attacker: Player?, damage: number, hitPos: Vector3, _weaponLevel: number, isHeadshot: boolean?, damageSource: string?): boolean
			if not entity.alive then
				return false
			end
			entity.hp = math.max(0, entity.hp - math.max(0, damage))
			local killed = entity.hp <= 0
			HorrorNet.Broadcast({
				kind = "HorrorHit",
				targetId = id,
				actorUserId = if attacker then attacker.UserId else 0,
				hp = entity.hp,
				maxHp = entity.maxHp,
				damage = damage,
				isHeadshot = isHeadshot == true,
				damageSource = damageSource or "Direct",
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
				summonRitual = if entity.state == "Emerging" then entity.spec.summonRitual else nil,
				hp = entity.hp,
				maxHp = entity.maxHp,
				cframe = GetEntityCFrame(entity),
				targetUserId = if entity.targetPlayer then entity.targetPlayer.UserId else nil,
				enraged = entity.enraged,
				attackSeq = if entity.attackSeq > 0 then entity.attackSeq else nil,
				attackPhase = entity.attackPhase,
				attackAnimSpeed = if entity.attackPhase ~= nil then entity.attackAnimSpeed else nil,
				attackStartedAt = if entity.attackPhase then entity.attackStartedAt else nil,
				attackWindupEndsAt = if entity.attackPhase then entity.attackStartedAt + entity.attackWindup else nil,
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

function MonsterCore.SetPatrolSampler(self: Core, monsterId: string, sampler: ((lastPos: Vector3?) -> Vector3?)?): ()
	local entity = self.monsters[monsterId]
	if not entity or not entity.alive then
		return
	end
	if sampler ~= nil then
		entity.patrolPointSampler = sampler
		entity.patrolSampledGoal = sampler(entity.logicalPos)
		entity.patrolPauseUntil = 0
		entity.nextPathAt = 0
		ResetEntityPath(entity)
	elseif entity.patrolPointSampler ~= nil then
		entity.patrolPointSampler = nil
		entity.patrolSampledGoal = nil
		local basePts = entity.spec.patrolPoints
		local bestIdx = 1
		local bestDistSq = math.huge
		for i, pt in basePts do
			local dx = pt.X - entity.logicalPos.X
			local dz = pt.Z - entity.logicalPos.Z
			local distSq = dx * dx + dz * dz
			if distSq < bestDistSq then
				bestDistSq = distSq
				bestIdx = i
			end
		end
		entity.patrolIndex = bestIdx
		entity.patrolPauseUntil = 0
		entity.nextPathAt = 0
		ResetEntityPath(entity)
	end
end

local function HasAttackLineOfSight(self: Core, entity: MonsterEntity, anchorPos: Vector3, targetPos: Vector3): boolean
	local losY = if entity.attackHitVolume then math.clamp(entity.attackHitVolume.localCFrame.Position.Y, 1.5, 4.5) else 2.5
	local origin = anchorPos + Vector3.new(0, losY, 0)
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
	if NightFilm.Protected() then return end
	local hitVol = entity.attackHitVolume
	if not hitVol then
		return
	end
	local anchorCFrame = GetEntityCFrame(entity)
	local anchorPos = anchorCFrame.Position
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
		if not HorrorRules.IsTargetInPredictedAttackVolumeHit(
			anchorCFrame,
			hitVol,
			tRoot.Position,
			tRoot.AssemblyLinearVelocity,
			SafeGetPlayerPing(player),
			leadCfg,
			hitLeadScale
		) then
			continue
		end
		if not HasAttackLineOfSight(self, entity, anchorPos, tRoot.Position) then
			continue
		end
		local invulnUntil = player:GetAttribute("InvulnerableUntil")
		if typeof(invulnUntil) == "number" and workspace:GetServerTimeNow() < invulnUntil then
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

local function GetMonsterFreezeMultiplier(entity: MonsterEntity, now: number): number
	local freezeUntil = entity.freezeUntil
	if freezeUntil == nil then
		return 1
	end
	if now >= freezeUntil then
		entity.freezeUntil = nil
		entity.freezeFactor = nil
		return 1
	end
	local defaultSlow = BulletPassiveRules.GetDefaultFreezeSlowFactor()
	return math.clamp(entity.freezeFactor or defaultSlow, 0.05, 1)
end

local function StepWindupLunge(self: Core, entity: MonsterEntity, tRoot: BasePart, safeDt: number, now: number): ()
	if entity.attackCfg.windupMoveFactor <= 0 then
		return
	end
	local lungeSpeed = entity.spec.chaseSpeed * entity.chaseSpeedMultiplier * entity.attackCfg.windupMoveFactor * GetMonsterFreezeMultiplier(entity, now)
	local stopDist = entity.closeStopDistance
	local flatDistToTarget = Vector3.new(tRoot.Position.X - entity.logicalPos.X, 0, tRoot.Position.Z - entity.logicalPos.Z).Magnitude
	if flatDistToTarget <= stopDist then
		return
	end
	local stepDist = math.min(lungeSpeed * safeDt, flatDistToTarget - stopDist)
	if stepDist <= 0.005 then
		return
	end
	local rayOrigin = GetFootCheckPos(entity.logicalPos, entity.rootHeight) + Vector3.new(0, 1.0, 0)
	local wallHit = workspace:Raycast(rayOrigin, entity.logicalFacing * (stepDist + 1.0), GetEnvironmentRaycastParams(self))
	if wallHit then
		return
	end
	local candidateFlat = Vector3.new(entity.logicalPos.X, 0, entity.logicalPos.Z) + entity.logicalFacing * stepDist
	local floorY = ComputeFloorY(self, Vector3.new(candidateFlat.X, entity.logicalPos.Y, candidateFlat.Z), entity.rootHeight)
	local targetY = if floorY then floorY + entity.rootHeight else entity.logicalPos.Y
	local nextY = SmoothFloorY(entity.logicalPos.Y, targetY, safeDt)
	local nextPos = Vector3.new(candidateFlat.X, nextY, candidateFlat.Z)
	local nextZone = HorrorZoneService.ClassifyPosition(GetFootCheckPos(nextPos, entity.rootHeight))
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
				local targetZone = HorrorZoneService.ClassifyPosition(tRoot.Position)
				if entity.spec.allowedZones[targetZone] then
					local desired = FlatUnit(tRoot.Position - entity.logicalPos, entity.logicalFacing)
					entity.logicalFacing = SmoothFacing(entity.logicalFacing, desired, safeDt, Config.Horror.Monsters.AttackWindupTurnRate)
					StepWindupLunge(self, entity, tRoot, safeDt, now)
				end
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
				local startPos = entity.emergeStartPos
				local endPos = entity.emergeEndPos
				local startedAt = entity.emergeStartedAt
				if startPos and endPos and startedAt then
					local elapsed = math.max(0, now - startedAt)
					local chargeSec = entity.emergeChargeSeconds
					local leapSec = entity.emergeLeapSeconds
					if elapsed <= chargeSec then
						entity.logicalPos = startPos
					elseif elapsed < chargeSec + leapSec then
						local u = math.clamp((elapsed - chargeSec) / math.max(0.05, leapSec), 0, 1)
						local horizT = u * u * (3 - 2 * u)
						local arcY = 4 * u * (1 - u) * entity.emergePeakHeight
						entity.logicalPos = Vector3.new(
							startPos.X + (endPos.X - startPos.X) * horizT,
							startPos.Y + (endPos.Y - startPos.Y) * horizT + arcY,
							startPos.Z + (endPos.Z - startPos.Z) * horizT
						)
					else
						entity.logicalPos = endPos
					end
				end
				entity.lastMoveCheckAt = now
				entity.lastMoveCheckPos = entity.logicalPos
				if now - entity.lastBroadcastAt >= MONSTER_STATE_KEEPALIVE_INTERVAL then
					entity.lastBroadcastAt = now
					BroadcastMonsterState(entity)
				end
				continue
			end
			if entity.emergeEndPos then
				entity.logicalPos = entity.emergeEndPos
			end
			entity.emergeUntil = nil
			entity.emergeStartedAt = nil
			entity.emergeStartPos = nil
			entity.emergeEndPos = nil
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
					local anchorCFrame = GetEntityCFrame(entity)
					local anchorPos = anchorCFrame.Position
					if now >= entity.nextAttackAllowedAt
						and entity.attackTriggerVolume ~= nil
						and entity.attackHitVolume ~= nil
						and HorrorRules.IsTargetInPredictedAttackVolumeTrigger(
							anchorCFrame,
							entity.attackTriggerVolume,
							tRoot.Position,
							tVel,
							ping,
							leadCfg
						)
					then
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
					if rawFlatDist <= entity.closeStopDistance
						and predFlatDist <= entity.closeStopDistance
						and math.abs(tRoot.Position.Y - anchorPos.Y) <= 8.0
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
				if flatSearch.Magnitude < 3.0 and math.abs(entity.searchPoint.Y - entity.logicalPos.Y) < math.max(6.0, entity.rootHeight + 2.0) then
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
			local sampler = entity.patrolPointSampler
			if sampler ~= nil then
				if entity.patrolPauseUntil > 0 then
					if now < entity.patrolPauseUntil then
						entity.state = "PatrolPause"
						isPausing = true
						ApplyLookSweep(entity, now, entity.patrolPauseStartedAt, entity.patrolPauseBaseDir, Config.Horror.FogHunt.PatrolLookSweepDeg)
					else
						entity.patrolPauseUntil = 0
						entity.patrolSampledGoal = sampler(entity.logicalPos)
						entity.nextPathAt = 0
						ResetEntityPath(entity)
					end
				end

				if not isPausing then
					entity.state = "Patrol"
					if entity.patrolSampledGoal == nil then
						entity.patrolSampledGoal = sampler(entity.logicalPos)
					end
					local sampledGoal = entity.patrolSampledGoal
					if sampledGoal then
						local flatPatrol = Vector3.new(sampledGoal.X - entity.logicalPos.X, 0, sampledGoal.Z - entity.logicalPos.Z)
						if flatPatrol.Magnitude < 3.5 and math.abs(sampledGoal.Y - entity.logicalPos.Y) < math.max(6.0, entity.rootHeight + 2.0) then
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
								entity.patrolSampledGoal = sampler(entity.logicalPos)
								targetGoal = entity.patrolSampledGoal
								entity.nextPathAt = 0
							end
						else
							targetGoal = sampledGoal
						end
					end
				end
			else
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
							if flatPatrol.Magnitude < 3.5 and math.abs(patrolGoal.Y - entity.logicalPos.Y) < math.max(6.0, entity.rootHeight + 2.0) then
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
		end

		if targetGoal and not isPausing then
			local footPos = GetFootCheckPos(entity.logicalPos, entity.rootHeight)
			local curZone: string = HorrorZoneService.ClassifyPosition(footPos)
			if entity.lastZone ~= curZone then
				entity.lastZone = curZone
				entity.nextPathAt = 0
			end
			if now >= entity.nextPathAt or (#entity.waypoints == 0 and not entity.pathBlocked) then
				entity.nextPathAt = now + Config.Horror.Monsters.PathRecomputeSeconds
				RequestWaypoints(self, entity, footPos, targetGoal)
			end
			while entity.waypointIndex <= #entity.waypoints do
				local wp = entity.waypoints[entity.waypointIndex]
				local flat = Vector3.new(wp.X - entity.logicalPos.X, 0, wp.Z - entity.logicalPos.Z)
				if flat.Magnitude < 1.8 and math.abs(wp.Y - entity.logicalPos.Y) < math.max(4.5, entity.rootHeight + 2.0) then
					entity.waypointIndex += 1
				else
					break
				end
			end
			local moveTarget: Vector3? = entity.waypoints[entity.waypointIndex]
			if not moveTarget then
				if entity.pathBlocked then
					local desired = FlatUnit(targetGoal - entity.logicalPos, entity.logicalFacing)
					local turnRate = if entity.state == "Chase" then MONSTER_CHASE_TURN_RATE else MONSTER_WALK_TURN_RATE
					entity.logicalFacing = SmoothFacing(entity.logicalFacing, desired, safeDt, turnRate)
					entity.lastMoveCheckAt = now
					entity.lastMoveCheckPos = entity.logicalPos
				elseif #entity.waypoints > 0 and entity.waypointIndex > #entity.waypoints then
					-- 刚走完跨层或最近可达航点，立即触发下一轮路径计算并面向目标
					entity.nextPathAt = 0
					local desired = FlatUnit(targetGoal - entity.logicalPos, entity.logicalFacing)
					local turnRate = if entity.state == "Chase" then MONSTER_CHASE_TURN_RATE else MONSTER_WALK_TURN_RATE
					entity.logicalFacing = SmoothFacing(entity.logicalFacing, desired, safeDt, turnRate)
				elseif not entity.pathComputing then
					moveTarget = targetGoal
				end
			end
			if moveTarget then
				local flatDelta = Vector3.new(moveTarget.X - entity.logicalPos.X, 0, moveTarget.Z - entity.logicalPos.Z)
				if flatDelta.Magnitude > 0.05 then
					local effectiveSpeed = speed * GetMonsterFreezeMultiplier(entity, now)
					local stepDist = math.min(flatDelta.Magnitude, effectiveSpeed * safeDt)
					local dir = flatDelta.Unit
					local candidatePos = entity.logicalPos + dir * stepDist
					local floorY = ComputeFloorY(self, candidatePos, entity.rootHeight)
					local targetY = if floorY then floorY + entity.rootHeight else moveTarget.Y + entity.rootHeight * 0.5
					local nextY = SmoothFloorY(entity.logicalPos.Y, targetY, safeDt)
					local nextPos = Vector3.new(candidatePos.X, nextY, candidatePos.Z)
					local nextZone = HorrorZoneService.ClassifyPosition(GetFootCheckPos(nextPos, entity.rootHeight))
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
						if entity.patrolPointSampler ~= nil then
							entity.patrolSampledGoal = entity.patrolPointSampler(entity.logicalPos)
						elseif #entity.spec.patrolPoints > 0 then
							entity.patrolIndex = (entity.patrolIndex % #entity.spec.patrolPoints) + 1
						end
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
					if entity.patrolPointSampler ~= nil then
						local recoverPt = entity.patrolSampledGoal or entity.patrolPointSampler(entity.logicalPos)
						if recoverPt then
							entity.logicalPos = recoverPt + Vector3.new(0, entity.rootHeight, 0)
							entity.patrolSampledGoal = entity.patrolPointSampler(entity.logicalPos)
							ResetEntityPath(entity)
						end
					else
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
