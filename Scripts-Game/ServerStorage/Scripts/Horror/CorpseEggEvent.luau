-- 尸体变异与怪物蛋事件模块：地下白膜变异路线、蛋耐久与孵化裁决及怪物 C 地下/楼梯区追杀
--!strict
local NightFilm = require(script.Parent.NightFilm)
local HttpService = game:GetService("HttpService")
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local Shared = ReplicatedStorage.Scripts.Shared
local Config = require(Shared.GameConfig)
local Types = require(Shared.GameTypes)
local Physics = require(Shared.PhysicsConfig)
local ModelTemplates = require(Shared.ModelTemplates)
local HorrorTypes = require(Shared.HorrorTypes)
local HorrorRules = require(Shared.HorrorRules)
local HorrorNet = require(Shared.HorrorNet)
local Ragdoll = require(script.Parent.Parent.Ragdoll)
local KinematicMover = require(script.Parent.Parent.KinematicMover)
local HorrorZoneService = require(script.Parent.HorrorZoneService)
local MonsterCore = require(script.Parent.MonsterCore)

local CorpseEggEvent = {}
export type SourceCage = "Pool" | "Chute"
CorpseEggEvent.__index = CorpseEggEvent

local ESCAPE_TURN_RATE = 10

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

type MutatingBodySession = {
	eggId: string,
	item: Types.Item,
	mover: KinematicMover.Mover?,
	phase: HorrorTypes.MutatingPhaseKind,
	phaseElapsed: number,
	logicalPos: Vector3,
	logicalFacing: Vector3,
	waypoints: { Vector3 },
	waypointIndex: number,
	targetEggPos: Vector3,
	hatchDuration: number,
	startedAt: number,
	deadlineAt: number,
	escapeAnnounced: boolean?,
	lastBroadcastAt: number,
}

type ActiveEggSession = {
	eggId: string,
	combatId: string,
	sourceItemId: string,
	model: Model,
	position: Vector3,
	shellRadius: number,
	shellHalfHeight: number,
	hp: number,
	maxHp: number,
	pendingDamage: number,
	hatchElapsed: number,
	hatchDuration: number,
	highDangerRemainingSeconds: number,
	warningSent: boolean,
	resolved: boolean,
	lastBroadcastAt: number,
}

export type Event = typeof(setmetatable({} :: {
	runtime: Folder,
	monsterCore: MonsterCore.Core,
	getActivePlayers: () -> { Player },
	isPlayerDead: (player: Player) -> boolean,
	reserveMutatingBody: (allowFallbackBody: boolean?) -> (Types.Item?, SourceCage?),
	destroyMutatingBody: (itemId: string) -> (),
	stowMutatingBody: (itemId: string) -> (),
	rescueMutatingBody: (itemId: string, dropPosition: Vector3) -> boolean,
	onPlayerDisplaced: ((player: Player, position: Vector3) -> ())?,
	onCrisisStarted: ((crisisKey: string, dayIndex: number, crisisType: string) -> ())?,
	onCrisisEnded: ((crisisKey: string, result: "Resolved" | "Failed") -> ())?,
	mutating: MutatingBodySession?,
	activeEgg: ActiveEggSession?,
	monsterCId: string?,
}, CorpseEggEvent))

function CorpseEggEvent.new(
	runtime: Folder,
	monsterCore: MonsterCore.Core,
	getActivePlayers: () -> { Player },
	isPlayerDead: (player: Player) -> boolean,
	reserveMutatingBody: (allowFallbackBody: boolean?) -> (Types.Item?, SourceCage?),
	destroyMutatingBody: (itemId: string) -> (),
	stowMutatingBody: (itemId: string) -> (),
	rescueMutatingBody: (itemId: string, dropPosition: Vector3) -> boolean,
	onPlayerDisplaced: ((player: Player, position: Vector3) -> ())?
): Event
	return setmetatable({
		runtime = runtime,
		monsterCore = monsterCore,
		getActivePlayers = getActivePlayers,
		isPlayerDead = isPlayerDead,
		reserveMutatingBody = reserveMutatingBody,
		destroyMutatingBody = destroyMutatingBody,
		stowMutatingBody = stowMutatingBody,
		rescueMutatingBody = rescueMutatingBody,
		onPlayerDisplaced = onPlayerDisplaced,
		mutating = nil,
		activeEgg = nil,
		monsterCId = nil,
	}, CorpseEggEvent)
end

function CorpseEggEvent.IsActiveOrMonsterAlive(self: Event): boolean
	if self.mutating ~= nil or self.activeEgg ~= nil then
		return true
	end
	if self.monsterCId and self.monsterCore.monsters[self.monsterCId] ~= nil then
		return true
	end
	return false
end

function CorpseEggEvent.GetBlockReasons(self: Event): { HorrorTypes.BlockReason }
	local reasons: { HorrorTypes.BlockReason } = {}
	if self.mutating ~= nil then
		table.insert(reasons, "MutatingCorpse")
	end
	if self.activeEgg ~= nil then
		table.insert(reasons, "MonsterEgg")
	end
	if self.monsterCId and self.monsterCore.monsters[self.monsterCId] ~= nil then
		table.insert(reasons, "MonsterC")
	end
	return reasons
end

function CorpseEggEvent.GetSnapshot(self: Event): HorrorTypes.CorpseEggSnapshot?
	if self.mutating then
		local mut = self.mutating
		local cfg = Config.Horror.CorpseEgg
		local progress = if mut.phase == "Awakening"
			then math.clamp(mut.phaseElapsed / math.max(0.05, cfg.AwakenRiseSeconds), 0, 1)
			elseif mut.phase == "Cocooning"
				then math.clamp(mut.phaseElapsed / math.max(0.05, cfg.CocoonDurationSeconds), 0, 1)
			else 1
		return {
			eggId = mut.eggId,
			state = "Mutating",
			sourceItemId = mut.item.id,
			position = if mut.phase == "Cocooning" then mut.targetEggPos else mut.logicalPos,
			hp = 0,
			maxHp = 0,
			hatchElapsed = 0,
			hatchDuration = mut.hatchDuration,
			warning = false,
			mutatingPhase = mut.phase,
			mutatingProgress = progress,
			cocoonDuration = cfg.CocoonDurationSeconds,
		}
	end
	if self.activeEgg then
		local egg = self.activeEgg
		return {
			eggId = egg.eggId,
			state = "EggActive",
			sourceItemId = egg.sourceItemId,
			position = egg.position,
			hp = egg.hp,
			maxHp = egg.maxHp,
			hatchElapsed = egg.hatchElapsed,
			hatchDuration = egg.hatchDuration,
			warning = egg.warningSent,
		}
	end
	return nil
end

local function PrepareEscapingBody(item: Types.Item): (Vector3, Vector3, KinematicMover.Mover?)
	local model = item.model
	local currentCf = model:GetPivot()
	local currentPos = if model.PrimaryPart then model.PrimaryPart.Position else currentCf.Position
	local facing = FlatUnit(currentCf.LookVector, -Vector3.zAxis)
	Ragdoll.SetMode(model, "Static", nil)
	model:SetAttribute("Mutating", true)
	local root = model.PrimaryPart or model:FindFirstChild("HumanoidRootPart") or model:FindFirstChildWhichIsA("BasePart")
	for _, desc in model:GetDescendants() do
		if desc:IsA("BasePart") then
			desc.Anchored = false
			desc.Massless = (desc ~= root)
			desc.CanCollide = false
			desc.CanTouch = false
			desc.CollisionGroup = Physics.HorrorEscapeGroup
		end
	end
	local uprightPos = Vector3.new(currentPos.X, math.max(3.1, currentPos.Y), currentPos.Z)
	local mover: KinematicMover.Mover? = nil
	if root and root:IsA("BasePart") then
		mover = KinematicMover.Attach(model, root, CFrame.lookAlong(uprightPos, facing))
	else
		model:PivotTo(CFrame.lookAlong(uprightPos, facing))
	end
	return uprightPos, facing, mover
end

function CorpseEggEvent.TryStart(self: Event, now: number, allowFallbackBody: boolean?, dayIndex: number?): boolean
	if self:IsActiveOrMonsterAlive() then
		return false
	end
	local item, sourceCage = self.reserveMutatingBody(allowFallbackBody)
	if not item then
		return false
	end
	local startPos, startFacing, mover = PrepareEscapingBody(item)
	local exitNode = if sourceCage then HorrorZoneService.GetCageExitNode(sourceCage) else nil
	local routeStart = exitNode or startPos
	local eggPoints = HorrorZoneService.GetEggSpawnPoints()
	local bestEgg = eggPoints[1]
	local bestDist = math.huge
	for _, pt in eggPoints do
		local d = (pt - routeStart).Magnitude
		if d < bestDist then
			bestDist = d
			bestEgg = pt
		end
	end

	local eggId = "EGG_" .. HttpService:GenerateGUID(false)
	local cfg = Config.Horror.CorpseEgg
	local dayCfg = HorrorRules.ResolveHorrorDayConfig(dayIndex or 1, Config.HorrorDayData, Config.Horror)
	self.mutating = {
		eggId = eggId,
		item = item,
		mover = mover,
		phase = "Awakening",
		phaseElapsed = 0,
		logicalPos = startPos,
		logicalFacing = startFacing,
		waypoints = if exitNode then { exitNode, bestEgg } else { bestEgg },
		waypointIndex = 1,
		targetEggPos = bestEgg,
		hatchDuration = dayCfg.eggHatchSeconds,
		startedAt = now,
		deadlineAt = now + cfg.AwakenRiseSeconds + cfg.EscapeDurationMax,
		lastBroadcastAt = now,
	}

	HorrorNet.Broadcast({
		kind = "CorpseEggState",
		eggId = eggId,
		eggState = "Mutating",
		sourceItemId = item.id,
		position = startPos,
		hp = 0,
		maxHp = 0,
		hatchElapsed = 0,
		hatchDuration = dayCfg.eggHatchSeconds,
		warning = false,
		mutatingPhase = "Awakening",
		mutatingProgress = 0,
		cocoonDuration = cfg.CocoonDurationSeconds,
	})
	if self.onCrisisStarted then
		self.onCrisisStarted(eggId, dayIndex or 1, "CorpseEgg")
	end
	return true
end

type EggMetrics = {
	shellSize: Vector3,
	shellRadius: number,
	shellHalfHeight: number,
	centerOffsetY: number,
	fullRepelRadius: number,
}

local REPEL_SEARCH_ANGLES_DEG = { 0, 25, -25, 50, -50, 80, -80, 115, -115, 150, -150, 180 }

local function ResolveEggMetrics(model: Model?): EggMetrics
	local cfg = Config.Horror.CorpseEgg
	local targetModel = model or ModelTemplates.FindEffect("MonsterEgg")
	local shellSize = Vector3.new(7.8, 10.1, 7.1)
	local centerOffsetY = 5.3
	if targetModel and targetModel:IsA("Model") then
		local shellInst = targetModel:FindFirstChild("ShellMesh") or targetModel.PrimaryPart
		if shellInst and shellInst:IsA("BasePart") then
			shellSize = shellInst.Size
			centerOffsetY = math.max(shellSize.Y * 0.5, shellInst.Position.Y - targetModel:GetPivot().Position.Y)
		end
	end
	local shellRadius = math.max(shellSize.X, shellSize.Z) * 0.5
	local shellHalfHeight = shellSize.Y * 0.5
	local fullRepelRadius = HorrorRules.ComputeEggRepelRadius(shellSize, cfg.RepelPlayerRadius, cfg.RepelSafetyMargin)
	return {
		shellSize = shellSize,
		shellRadius = shellRadius,
		shellHalfHeight = shellHalfHeight,
		centerOffsetY = centerOffsetY,
		fullRepelRadius = fullRepelRadius,
	}
end

local function BuildRepelRayParams(self: Event): RaycastParams
	local excluded: { Instance } = { self.runtime }
	local district = workspace:FindFirstChild("NeonContractDistrict")
	local markers = if district then district:FindFirstChild("HorrorMarkers") else nil
	if markers then
		table.insert(excluded, markers)
	end
	for _, player in Players:GetPlayers() do
		if player.Character then
			table.insert(excluded, player.Character)
		end
	end
	local params = RaycastParams.new()
	params.FilterType = Enum.RaycastFilterType.Exclude
	params.FilterDescendantsInstances = excluded
	params.RespectCanCollide = true
	params.IgnoreWater = true
	return params
end

local function FindSafeRepelPosition(
	self: Event,
	floorCenter: Vector3,
	playerPos: Vector3,
	repelRadius: number,
	fallbackFacing: Vector3?
): (Vector3, Vector3)
	local baseDir = HorrorRules.ResolveEggPushDirection(playerPos, floorCenter, fallbackFacing)
	local params = BuildRepelRayParams(self)
	local probeLen = repelRadius + 1.4
	local targetY = math.max(floorCenter.Y + 3.0, playerPos.Y)
	local y1 = math.max(floorCenter.Y + 1.4, playerPos.Y - 1.0)
	local y2 = math.max(floorCenter.Y + 3.2, playerPos.Y + 0.8)

	local bestDir = baseDir
	local bestClearDist = 0

	for _, deg in REPEL_SEARCH_ANGLES_DEG do
		local dir = CFrame.Angles(0, math.rad(deg), 0):VectorToWorldSpace(baseDir)
		local hit1 = workspace:Raycast(Vector3.new(floorCenter.X, y1, floorCenter.Z), dir * probeLen, params)
		local hit2 = workspace:Raycast(Vector3.new(floorCenter.X, y2, floorCenter.Z), dir * probeLen, params)
		if not hit1 and not hit2 then
			return Vector3.new(floorCenter.X + dir.X * repelRadius, targetY, floorCenter.Z + dir.Z * repelRadius), dir
		end
		local clearDist = probeLen
		if hit1 then
			clearDist = math.min(clearDist, hit1.Distance)
		end
		if hit2 then
			clearDist = math.min(clearDist, hit2.Distance)
		end
		if clearDist > bestClearDist then
			bestClearDist = clearDist
			bestDir = dir
		end
	end

	local clampedDist = math.clamp(bestClearDist - 1.5, 2.0, repelRadius)
	return Vector3.new(floorCenter.X + bestDir.X * clampedDist, targetY, floorCenter.Z + bestDir.Z * clampedDist), bestDir
end

local function RepelPlayersAroundEgg(
	self: Event,
	floorCenter: Vector3,
	triggerRadius: number,
	targetRepelRadius: number,
	shellHeight: number,
	isSpawnBurst: boolean
): ()
	local cfg = Config.Horror.CorpseEgg
	local minY = floorCenter.Y - 1.5
	local maxY = floorCenter.Y + shellHeight + 2.5
	for _, player in self.getActivePlayers() do
		if self.isPlayerDead(player) then
			continue
		end
		local char = player.Character
		if not char then
			continue
		end
		local hum = char:FindFirstChildOfClass("Humanoid")
		local root = char:FindFirstChild("HumanoidRootPart")
		if not hum or hum.Health <= 0 or not root or not root:IsA("BasePart") then
			continue
		end
		local pPos = root.Position
		if pPos.Y < minY or pPos.Y > maxY then
			continue
		end
		local dx = pPos.X - floorCenter.X
		local dz = pPos.Z - floorCenter.Z
		local horizDist = math.sqrt(dx * dx + dz * dz)
		if horizDist >= triggerRadius then
			continue
		end
		local targetPos, pushDir = FindSafeRepelPosition(self, floorCenter, pPos, targetRepelRadius, root.CFrame.LookVector)
		local rot = root.CFrame - pPos
		root.CFrame = CFrame.new(targetPos) * rot
		local vel = root.AssemblyLinearVelocity
		local flatVel = Vector3.new(vel.X, 0, vel.Z)
		local radialDot = flatVel:Dot(pushDir)
		local tangentVel = flatVel - pushDir * radialDot
		if isSpawnBurst then
			local outSpeed = math.max(cfg.SpawnPushbackSpeed, radialDot)
			root.AssemblyLinearVelocity = Vector3.new(
				pushDir.X * outSpeed + tangentVel.X,
				vel.Y,
				pushDir.Z * outSpeed + tangentVel.Z
			)
		elseif radialDot < 0 then
			root.AssemblyLinearVelocity = Vector3.new(tangentVel.X, vel.Y, tangentVel.Z)
		end
		if self.onPlayerDisplaced then
			self.onPlayerDisplaced(player, targetPos)
		end
		if isSpawnBurst then
			HorrorNet.FireNotify(player, {
				kind = "EggPushback",
				position = floorCenter,
				knockbackDir = pushDir,
				pushSpeed = cfg.SpawnPushbackSpeed,
			})
		end
	end
end

local function SpawnMonsterEgg(self: Event, mut: MutatingBodySession, dayIndex: number, playerCount: number): ()
	local sourceId = mut.item.id
	local eggId = mut.eggId
	local pos = mut.targetEggPos
	self.mutating = nil
	if mut.mover then
		mut.mover:Destroy()
		mut.mover = nil
	end
	self.stowMutatingBody(sourceId)

	local template = ModelTemplates.FindEffect("MonsterEgg")
	local model: Model
	if template then
		model = template:Clone()
	else
		model = Instance.new("Model")
		local p = Instance.new("Part")
		p.Name = "ShellMesh"
		p.Size = Vector3.new(4, 5, 4)
		p.Anchored = true
		p.Parent = model
		model.PrimaryPart = p
	end

	local combatId = "Horror:Egg:" .. eggId
	model.Name = "MonsterEgg_" .. eggId
	model:SetAttribute("ItemId", combatId)
	local floorPos = Vector3.new(pos.X, 0.4, pos.Z)
	if model:GetAttribute("GroundPivot") == true then
		model:PivotTo(CFrame.new(floorPos))
	else
		local primary = model.PrimaryPart
		local pivotOffset = if primary then model:GetPivot().Position.Y - (primary.Position.Y - primary.Size.Y * 0.5) else 2.7
		model:PivotTo(CFrame.new(floorPos + Vector3.new(0, math.max(0.5, pivotOffset), 0)))
	end
	for _, desc in model:GetDescendants() do
		if desc:IsA("BasePart") then
			desc.Anchored = true
			desc.CanQuery = desc.Name == "ShellMesh"
		end
	end
	local metrics = ResolveEggMetrics(model)
	RepelPlayersAroundEgg(
		self,
		floorPos,
		metrics.fullRepelRadius + 0.6,
		metrics.fullRepelRadius + 0.8,
		metrics.shellHalfHeight * 2,
		true
	)
	model.Parent = self.runtime

	local dayCfg = HorrorRules.ResolveHorrorDayConfig(dayIndex, Config.HorrorDayData, Config.Horror)
	local maxHp = HorrorRules.ComputeScaledHpWithDayMultiplier(
		dayCfg.eggBaseHp,
		playerCount,
		Config.Horror.Monsters.PlayerCountHpScale,
		dayCfg.hpDayMultiplier
	)
	local egg: ActiveEggSession = {
		eggId = eggId,
		combatId = combatId,
		sourceItemId = sourceId,
		model = model,
		position = floorPos + Vector3.new(0, metrics.centerOffsetY, 0),
		shellRadius = metrics.shellRadius,
		shellHalfHeight = metrics.shellHalfHeight,
		hp = maxHp,
		maxHp = maxHp,
		pendingDamage = 0,
		hatchElapsed = 0,
		hatchDuration = dayCfg.eggHatchSeconds,
		highDangerRemainingSeconds = dayCfg.eggHighDangerSeconds,
		warningSent = false,
		resolved = false,
		lastBroadcastAt = workspace:GetServerTimeNow(),
	}
	self.activeEgg = egg

	self.monsterCore:RegisterCombatTarget({
		id = combatId,
		kind = "MonsterEgg",
		model = model,
		getPosition = function(): Vector3?
			if egg.resolved or not egg.model.Parent then
				return nil
			end
			return egg.position
		end,
		getHitBounds = function(): (number, number)
			return egg.shellRadius, egg.shellHalfHeight + 1.0
		end,
		getHeadInfo = function(): (number?, boolean)
			return nil, false
		end,
		getHp = function(): (number, number)
			return egg.hp, egg.maxHp
		end,
		isAlive = function(): boolean
			return not egg.resolved and self.activeEgg == egg
		end,
		onDamaged = function(attacker: Player?, damage: number, hitPos: Vector3, _weaponLevel: number, _isHeadshot: boolean?, damageSource: string?): boolean
			if NightFilm.Active() or egg.resolved or self.activeEgg ~= egg then
				return false
			end
			egg.pendingDamage += math.max(0, damage)
			local previewHp = math.max(0, egg.hp - egg.pendingDamage)
			local attackerPos: Vector3? = nil
			local char = if attacker then attacker.Character else nil
			if char then
				local aRoot = char:FindFirstChild("HumanoidRootPart")
				if aRoot and aRoot:IsA("BasePart") then
					attackerPos = aRoot.Position
				else
					attackerPos = char:GetPivot().Position
				end
			end
			HorrorNet.Broadcast({
				kind = "HorrorHit",
				targetId = combatId,
				actorUserId = if attacker then attacker.UserId else 0,
				hp = previewHp,
				maxHp = egg.maxHp,
				damage = damage,
				isHeadshot = false,
				damageSource = damageSource or "Direct",
				hitPos = hitPos,
				attackerPos = attackerPos,
				killed = previewHp <= 0,
			})
			return true
		end,
	})

	HorrorNet.Broadcast({
		kind = "CorpseEggState",
		eggId = eggId,
		eggState = "EggActive",
		sourceItemId = sourceId,
		position = egg.position,
		hp = egg.hp,
		maxHp = egg.maxHp,
		hatchElapsed = 0,
		hatchDuration = egg.hatchDuration,
		warning = false,
	})
end

local function FindSafeMonsterCLanding(self: Event, floorCenter: Vector3, desiredDist: number): (Vector3, Vector3)
	local baseDir: Vector3? = nil
	local bestDist = math.huge
	for _, player in self.getActivePlayers() do
		if not self.isPlayerDead(player) and player.Character then
			local root = player.Character:FindFirstChild("HumanoidRootPart")
			if root and root:IsA("BasePart") then
				local zone = HorrorZoneService.ClassifyPosition(root.Position)
				if zone == "BasementSafe" or zone == "Stair" then
					local flat = Vector3.new(root.Position.X - floorCenter.X, 0, root.Position.Z - floorCenter.Z)
					local d = flat.Magnitude
					if d < bestDist then
						bestDist = d
						baseDir = if d > 0.05 then flat.Unit else -Vector3.zAxis
					end
				end
			end
		end
	end

	if not baseDir then
		local pts = HorrorZoneService.GetPatrolPoints("Basement")
		if #pts > 0 then
			local sum = Vector3.zero
			for _, pt in pts do
				sum += pt
			end
			local center = sum / #pts
			baseDir = FlatUnit(center - floorCenter, -Vector3.zAxis)
		else
			baseDir = -Vector3.zAxis
		end
	end

	local resolvedBaseDir = FlatUnit(baseDir :: Vector3, -Vector3.zAxis)
	local params = BuildRepelRayParams(self)
	local probeLen = desiredDist + 1.8
	local y1 = floorCenter.Y + 1.4
	local y2 = floorCenter.Y + 3.6
	local bestDir = resolvedBaseDir
	local bestClearDist = 0

	for _, deg in REPEL_SEARCH_ANGLES_DEG do
		local dir = CFrame.Angles(0, math.rad(deg), 0):VectorToWorldSpace(resolvedBaseDir)
		local hit1 = workspace:Raycast(Vector3.new(floorCenter.X, y1, floorCenter.Z), dir * probeLen, params)
		local hit2 = workspace:Raycast(Vector3.new(floorCenter.X, y2, floorCenter.Z), dir * probeLen, params)
		local candidate = Vector3.new(floorCenter.X + dir.X * desiredDist, floorCenter.Y, floorCenter.Z + dir.Z * desiredDist)
		local zone = HorrorZoneService.ClassifyPosition(candidate)
		local zoneOk = zone == "BasementSafe" or zone == "Stair"
		if not hit1 and not hit2 and zoneOk then
			return candidate, dir
		end
		local clearDist = probeLen
		if hit1 then
			clearDist = math.min(clearDist, hit1.Distance)
		end
		if hit2 then
			clearDist = math.min(clearDist, hit2.Distance)
		end
		if zoneOk and clearDist > bestClearDist then
			bestClearDist = clearDist
			bestDir = dir
		end
	end

	local clampedDist = if bestClearDist > 0 then math.clamp(bestClearDist - 1.6, 2.5, desiredDist) else 4.5
	local fallbackPos = Vector3.new(floorCenter.X + bestDir.X * clampedDist, floorCenter.Y, floorCenter.Z + bestDir.Z * clampedDist)
	return fallbackPos, bestDir
end

local function SpawnMonsterC(self: Event, spawnPos: Vector3, dayIndex: number, playerCount: number): ()
	local pts = HorrorZoneService.GetPatrolPoints("Basement")
	local dayCfg = HorrorRules.ResolveHorrorDayConfig(dayIndex, Config.HorrorDayData, Config.Horror)
	local scaledHp = HorrorRules.ComputeScaledHpWithDayMultiplier(
		Config.Horror.Monsters.MonsterC.BaseHp,
		playerCount,
		Config.Horror.Monsters.PlayerCountHpScale,
		dayCfg.hpDayMultiplier
	)
	local cfg = Config.Horror.CorpseEgg
	local floorCenter = Vector3.new(spawnPos.X, 0.4, spawnPos.Z)
	local leapDist = cfg.MonsterCEmergeLeapDistance or 6.2
	local landingPos, leapDir = FindSafeMonsterCLanding(self, floorCenter, leapDist)
	local entity = self.monsterCore:Spawn({
		kind = "MonsterC",
		modelName = "MonsterC_Hatch",
		allowedZones = HorrorRules.IndoorHuntZones,
		patrolSpeed = Config.Horror.Monsters.MonsterC.PatrolSpeed,
		chaseSpeed = Config.Horror.Monsters.MonsterC.ChaseSpeed,
		maxHp = scaledHp,
		attackDamage = Config.Horror.Monsters.MonsterC.AttackDamage,
		lethal = Config.Horror.Monsters.MonsterC.Lethal,
		attackCooldown = Config.Horror.Monsters.MonsterC.AttackCooldown,
		emergeStunSeconds = cfg.MonsterCEmergeStunSeconds,
		emergeLeapTargetPos = landingPos,
		emergeChargeSeconds = cfg.MonsterCEmergeChargeSeconds,
		emergeLeapSeconds = cfg.MonsterCEmergeLeapSeconds,
		emergePeakHeight = cfg.MonsterCEmergeLeapPeakHeight,
		spawnCFrame = CFrame.lookAlong(floorCenter + Vector3.new(0, 2.0, 0), leapDir),
		patrolPoints = pts,
		onKilled = function(): ()
			self.monsterCId = nil
		end,
		onDespawned = function(): ()
			self.monsterCId = nil
		end,
	})
	self.monsterCId = entity.id
end

function CorpseEggEvent.ResolveEgg(self: Event, outcome: "Broken" | "Hatched", dayIndex: number, playerCount: number): ()
	local egg = self.activeEgg
	if not egg or egg.resolved then
		return
	end
	egg.resolved = true
	self.activeEgg = nil
	self.monsterCore:UnregisterCombatTarget(egg.combatId)
	local pos = egg.position
	if egg.model.Parent then
		egg.model:Destroy()
	end
	HorrorNet.Broadcast({
		kind = "CorpseEggState",
		eggId = egg.eggId,
		eggState = outcome,
		sourceItemId = egg.sourceItemId,
		position = pos,
		hp = if outcome == "Broken" then 0 else egg.hp,
		maxHp = egg.maxHp,
		hatchElapsed = if outcome == "Hatched" then egg.hatchDuration else egg.hatchElapsed,
		hatchDuration = egg.hatchDuration,
		warning = false,
	})
	if outcome == "Broken" then
		self.rescueMutatingBody(egg.sourceItemId, pos)
		if self.onCrisisEnded then
			self.onCrisisEnded(egg.eggId, "Resolved")
		end
	elseif outcome == "Hatched" then
		self.destroyMutatingBody(egg.sourceItemId)
		if self.onCrisisEnded then
			self.onCrisisEnded(egg.eggId, "Failed")
		end
		SpawnMonsterC(self, pos, dayIndex, playerCount)
	end
end

function CorpseEggEvent.SetDebugEggRemaining(self: Event, seconds: number): boolean
	local egg = self.activeEgg
	if not egg or egg.resolved then
		return false
	end
	egg.hatchElapsed = math.clamp(egg.hatchDuration - math.max(0, seconds), 0, egg.hatchDuration)
	egg.warningSent = (egg.hatchDuration - egg.hatchElapsed) <= egg.highDangerRemainingSeconds
	HorrorNet.Broadcast({
		kind = "CorpseEggState",
		eggId = egg.eggId,
		eggState = "EggActive",
		sourceItemId = egg.sourceItemId,
		position = egg.position,
		hp = egg.hp,
		maxHp = egg.maxHp,
		hatchElapsed = egg.hatchElapsed,
		hatchDuration = egg.hatchDuration,
		warning = egg.warningSent,
	})
	return true
end

function CorpseEggEvent.SetDebugEggHp(self: Event, hp: number, dayIndex: number, playerCount: number): boolean
	local egg = self.activeEgg
	if not egg or egg.resolved then
		return false
	end
	egg.hp = math.clamp(hp, 0, egg.maxHp)
	egg.pendingDamage = 0
	if egg.hp <= 0 then
		self:ResolveEgg("Broken", dayIndex, playerCount)
	else
		HorrorNet.Broadcast({
			kind = "CorpseEggState",
			eggId = egg.eggId,
			eggState = "EggActive",
			sourceItemId = egg.sourceItemId,
			position = egg.position,
			hp = egg.hp,
			maxHp = egg.maxHp,
			hatchElapsed = egg.hatchElapsed,
			hatchDuration = egg.hatchDuration,
			warning = egg.warningSent,
		})
	end
	return true
end

function CorpseEggEvent.ClearAll(self: Event, silent: boolean?): ()
	if self.mutating then
		local mut = self.mutating
		self.mutating = nil
		if mut.mover then
			mut.mover:Destroy()
			mut.mover = nil
		end
		self.destroyMutatingBody(mut.item.id)
		HorrorNet.Broadcast({
			kind = "CorpseEggState",
			eggId = mut.eggId,
			eggState = "Broken",
			sourceItemId = mut.item.id,
			position = mut.targetEggPos,
			reason = if silent then "Reset" else nil,
		})
		if self.onCrisisEnded then
			self.onCrisisEnded(mut.eggId, "Failed")
		end
	end
	if self.activeEgg then
		local egg = self.activeEgg
		egg.resolved = true
		self.activeEgg = nil
		self.monsterCore:UnregisterCombatTarget(egg.combatId)
		if egg.model.Parent then
			egg.model:Destroy()
		end
		self.destroyMutatingBody(egg.sourceItemId)
		HorrorNet.Broadcast({
			kind = "CorpseEggState",
			eggId = egg.eggId,
			eggState = "Broken",
			sourceItemId = egg.sourceItemId,
			position = egg.position,
			reason = if silent then "Reset" else nil,
		})
		if self.onCrisisEnded then
			self.onCrisisEnded(egg.eggId, "Failed")
		end
	end
	if self.monsterCId then
		local id = self.monsterCId
		self.monsterCId = nil
		self.monsterCore:Despawn(id, "Reset", nil)
	end
end

function CorpseEggEvent.Step(self: Event, dt: number, now: number, dayIndex: number, playerCount: number): ()
	local mut = self.mutating
	if mut then
		local model = mut.item.model
		if not model.Parent then
			SpawnMonsterEgg(self, mut, dayIndex, playerCount)
			return
		end
		local cfg = Config.Horror.CorpseEgg
		local safeDt = math.min(dt, 0.1)

		local function BroadcastMutating(pos: Vector3, phase: HorrorTypes.MutatingPhaseKind, progress: number, escapeStarted: boolean?): ()
			mut.lastBroadcastAt = now
			HorrorNet.Broadcast({
				kind = "CorpseEggState",
				eggId = mut.eggId,
				eggState = "Mutating",
				sourceItemId = mut.item.id,
				position = pos,
				hatchDuration = mut.hatchDuration,
				mutatingPhase = phase,
				mutatingProgress = progress,
				cocoonDuration = cfg.CocoonDurationSeconds,
				escapeStarted = escapeStarted,
			})
		end

		if mut.phase == "Awakening" then
			mut.phaseElapsed += safeDt
			local awakenDur = math.max(0.1, cfg.AwakenRiseSeconds)
			local progress = math.clamp(mut.phaseElapsed / awakenDur, 0, 1)
			if mut.phaseElapsed >= awakenDur then
				mut.phase = "Escaping"
				mut.phaseElapsed = 0
				mut.escapeAnnounced = true
				BroadcastMutating(mut.logicalPos, "Escaping", 0, true)
			elseif now - mut.lastBroadcastAt >= 0.12 then
				BroadcastMutating(mut.logicalPos, "Awakening", progress, false)
			end
		elseif mut.phase == "Escaping" then
			local function EnterCocooning(): ()
				local targetPos = Vector3.new(mut.targetEggPos.X, 2.8, mut.targetEggPos.Z)
				mut.logicalPos = targetPos
				local cf = CFrame.lookAlong(targetPos, mut.logicalFacing)
				if mut.mover then
					mut.mover:SetTarget(cf)
				else
					model:PivotTo(cf)
				end
				NightFilm.Begin("Egg")
				mut.phase = "Cocooning"
				mut.phaseElapsed = 0
				BroadcastMutating(mut.targetEggPos, "Cocooning", 0, false)
			end

			if now >= mut.deadlineAt then
				EnterCocooning()
			else
				local pos = mut.logicalPos
				local wp = mut.waypoints[mut.waypointIndex]
				if not wp then
					EnterCocooning()
				else
					local targetPt = Vector3.new(wp.X, 3.1, wp.Z)
					local delta = targetPt - pos
					local flat = Vector3.new(delta.X, 0, delta.Z)
					if flat.Magnitude <= 1.2 then
						mut.waypointIndex += 1
						if mut.waypointIndex > #mut.waypoints then
							EnterCocooning()
						end
					else
						local dir = flat.Unit
						local stepDist = math.min(flat.Magnitude, cfg.EscapeMoveSpeed * safeDt)
						local nextPos = Vector3.new(pos.X + dir.X * stepDist, 3.1, pos.Z + dir.Z * stepDist)
						mut.logicalPos = nextPos
						mut.logicalFacing = SmoothFacing(mut.logicalFacing, dir, safeDt, ESCAPE_TURN_RATE)
						local targetCf = CFrame.lookAlong(nextPos, mut.logicalFacing)
						if mut.mover then
							mut.mover:SetTarget(targetCf)
						else
							model:PivotTo(targetCf)
						end
						if not mut.escapeAnnounced or now - mut.lastBroadcastAt >= 0.12 then
							local escapeStarted = not mut.escapeAnnounced
							mut.escapeAnnounced = true
							BroadcastMutating(nextPos, "Escaping", 0, escapeStarted)
						end
					end
				end
			end
		elseif mut.phase == "Cocooning" then
			mut.phaseElapsed += safeDt
			local cocoonDur = math.max(0.1, cfg.CocoonDurationSeconds)
			local progress = math.clamp(mut.phaseElapsed / cocoonDur, 0, 1)
			if mut.phaseElapsed >= cocoonDur then
				SpawnMonsterEgg(self, mut, dayIndex, playerCount)
				return
			elseif now - mut.lastBroadcastAt >= 0.12 then
				BroadcastMutating(mut.targetEggPos, "Cocooning", progress, false)
			end
		end
	end

	local egg = self.activeEgg
	if egg and not egg.resolved then
		local nextHp, nextElapsed, outcome = HorrorRules.StepEggFrame(
			egg.hp,
			egg.hatchElapsed,
			egg.hatchDuration,
			egg.pendingDamage,
			dt
		)
		egg.pendingDamage = 0
		local hpChanged = nextHp ~= egg.hp
		egg.hp = nextHp
		egg.hatchElapsed = nextElapsed

		if outcome == "Broken" or outcome == "Hatched" then
			self:ResolveEgg(outcome, dayIndex, playerCount)
			return
		end

		local rem = egg.hatchDuration - egg.hatchElapsed
		local isWarn = rem <= egg.highDangerRemainingSeconds
		local newlyWarned = isWarn and not egg.warningSent
		if isWarn then
			egg.warningSent = true
		end
		if hpChanged or newlyWarned or now - egg.lastBroadcastAt >= 0.45 then
			egg.lastBroadcastAt = now
			HorrorNet.Broadcast({
				kind = "CorpseEggState",
				eggId = egg.eggId,
				eggState = "EggActive",
				sourceItemId = egg.sourceItemId,
				position = egg.position,
				hp = egg.hp,
				maxHp = egg.maxHp,
				hatchElapsed = egg.hatchElapsed,
				hatchDuration = egg.hatchDuration,
				warning = egg.warningSent,
			})
		end
	end

	if self.monsterCId then
		local entity = self.monsterCore.monsters[self.monsterCId]
		if not entity or not entity.alive then
			self.monsterCId = nil
			return
		end
		local bestPlayer: Player? = nil
		local bestDist = math.huge
		for _, player in self.getActivePlayers() do
			if not self.isPlayerDead(player) and player.Character then
				local root = player.Character:FindFirstChild("HumanoidRootPart")
				if root and root:IsA("BasePart") then
					local zone = HorrorZoneService.ClassifyPosition(root.Position)
					if entity.spec.allowedZones[zone] then
						local d = (root.Position - entity.logicalPos).Magnitude
						if d < bestDist then
							bestDist = d
							bestPlayer = player
						end
					end
				end
			end
		end
		entity.targetPlayer = bestPlayer
	end
end

return CorpseEggEvent
