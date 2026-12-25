-- 墙壁召唤法阵事件模块：地下室墙面生长、最多 4 人按 E 锁定并发去重擦除、五路安全解除与怪物 B 追杀
--!strict
local NightFilm = require(script.Parent.NightFilm)
local HttpService = game:GetService("HttpService")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local Shared = ReplicatedStorage.Scripts.Shared
local Config = require(Shared.GameConfig)
local HorrorTypes = require(Shared.HorrorTypes)
local HorrorRules = require(Shared.HorrorRules)
local HorrorNet = require(Shared.HorrorNet)
local ProfileRules = require(Shared.PlayerProfileRules)
local PersonalRules = require(Shared.PersonalUpgradeRules)
local WallRitualPatternData = require(Shared.WallRitualPatternData)
local WallRitualSigilData = require(Shared.WallRitualSigilData)
local HorrorZoneService = require(script.Parent.HorrorZoneService)
local MonsterCore = require(script.Parent.MonsterCore)

local WallRitualEvent = {}
WallRitualEvent.__index = WallRitualEvent

local DELTA_BROADCAST_INTERVAL = 0.08
local ERASE_BROADCAST_INTERVAL = 0.06
local HEARTBEAT_BROADCAST_INTERVAL = 0.45

type PainterSession = {
	player: Player,
	lastSequence: number,
	lastEraseAt: number,
	lastBrushAt: number,
	lastHealth: number,
	savedJumpPower: number?,
	savedJumpHeight: number?,
	healthConn: RBXScriptConnection?,
}

export type ActiveRitual = {
	ritualId: string,
	startedAt: number,
	wall: HorrorZoneService.WallMarker,
	template: WallRitualPatternData.Template,
	sigil: WallRitualPatternData.SigilTopology,
	state: "Active" | "Cleared" | "Summoned",
	totalCells: number,
	litCells: { [number]: boolean },
	neighbors: { [number]: { number } }?,
	growthBudget: number,
	growthPauseRemaining: number,
	fullGrowSeconds: number,
	monsterDurationSeconds: number,
	pendingDots: { HorrorTypes.WallRitualEraseDot },
	painters: { [Player]: PainterSession },
	resolved: boolean,
	lastBroadcastAt: number,
	queuedAddedCells: { number },
	queuedEraseDots: { HorrorTypes.WallRitualEraseDot },
}

export type Event = typeof(setmetatable({} :: {
	monsterCore: MonsterCore.Core,
	getActivePlayers: () -> { Player },
	isPlayerDead: (player: Player) -> boolean,
	isPlayerPaintingTable: (player: Player) -> boolean,
	onCrisisStarted: ((crisisKey: string, dayIndex: number, crisisType: string) -> ())?,
	onCrisisEnded: ((crisisKey: string, result: "Resolved" | "Failed") -> ())?,
	activeRitual: ActiveRitual?,
	monsterId: string?,
	lastWallId: string?,
	lastGroundPos: Vector3?,
}, WallRitualEvent))

function WallRitualEvent.new(
	monsterCore: MonsterCore.Core,
	getActivePlayers: () -> { Player },
	isPlayerDead: (player: Player) -> boolean,
	isPlayerPaintingTable: (player: Player) -> boolean
): Event
	HorrorZoneService.HideGroundRitualTemplate()
	return setmetatable({
		monsterCore = monsterCore,
		getActivePlayers = getActivePlayers,
		isPlayerDead = isPlayerDead,
		isPlayerPaintingTable = isPlayerPaintingTable,
		activeRitual = nil,
		monsterId = nil,
		lastWallId = nil,
		lastGroundPos = nil,
	}, WallRitualEvent)
end

local function GetEffectiveInteractRange(wall: HorrorZoneService.WallMarker): number
	local base = Config.Horror.WallRitual.InteractRange
	if wall.size then
		return math.max(base, math.max(wall.size.X, wall.size.Y) * 0.5 + 8)
	end
	return base
end

local function CollectPainterIds(painters: { [Player]: PainterSession }): { number }
	local ids: { number } = {}
	for player in painters do
		table.insert(ids, player.UserId)
	end
	table.sort(ids)
	return ids
end

local function CountPainters(painters: { [Player]: PainterSession }): number
	local count = 0
	for _ in painters do
		count += 1
	end
	return count
end

function WallRitualEvent.IsPlayerLocked(self: Event, player: Player): boolean
	local ritual = self.activeRitual
	return ritual ~= nil and ritual.painters[player] ~= nil
end

function WallRitualEvent.IsActiveOrMonsterAlive(self: Event): boolean
	if self.activeRitual and self.activeRitual.state == "Active" then
		return true
	end
	if self.monsterId and self.monsterCore.monsters[self.monsterId] ~= nil then
		return true
	end
	return false
end

function WallRitualEvent.GetBlockReasons(self: Event): { HorrorTypes.BlockReason }
	local reasons: { HorrorTypes.BlockReason } = {}
	if self.activeRitual and self.activeRitual.state == "Active" then
		table.insert(reasons, "WallRitual")
	end
	if self.monsterId and self.monsterCore.monsters[self.monsterId] ~= nil then
		table.insert(reasons, "MonsterB")
	end
	return reasons
end

function WallRitualEvent.GetSnapshot(self: Event): HorrorTypes.WallRitualSnapshot?
	local ritual = self.activeRitual
	if not ritual then
		return nil
	end
	local litCount = HorrorRules.CountLitCells(ritual.litCells, ritual.totalCells)
	return {
		ritualId = ritual.ritualId,
		ritualStartedAt = ritual.startedAt,
		wallId = ritual.wall.id,
		templateId = ritual.template.id,
		ritualCFrame = ritual.wall.cframe,
		ritualSize = ritual.wall.size,
		state = ritual.state,
		totalCells = ritual.totalCells,
		litCount = litCount,
		litIndices = {},
		litBits = HorrorRules.PackLitBits(ritual.litCells, ritual.totalCells),
		progress = litCount / math.max(1, ritual.totalCells),
		activePainterIds = CollectPainterIds(ritual.painters),
	}
end

function WallRitualEvent.ExitPainterLocked(self: Event, player: Player, reason: string?): ()
	local ritual = self.activeRitual
	if not ritual then
		return
	end
	local session = ritual.painters[player]
	if not session then
		return
	end
	ritual.painters[player] = nil
	if session.healthConn then
		session.healthConn:Disconnect()
		session.healthConn = nil
	end
	local character = player.Character
	local humanoid = if character then character:FindFirstChildOfClass("Humanoid") else nil
	if humanoid then
		if session.savedJumpPower then
			humanoid.JumpPower = session.savedJumpPower
		end
		if session.savedJumpHeight then
			humanoid.JumpHeight = session.savedJumpHeight
		end
	end
	HorrorNet.FireNotify(player, {
		kind = "WallRitualLock",
		ritualId = ritual.ritualId,
		locked = false,
		wallId = ritual.wall.id,
		reason = reason,
	})
end

function WallRitualEvent.ReleaseAllPainters(self: Event, reason: string): ()
	local ritual = self.activeRitual
	if not ritual then
		return
	end
	local list: { Player } = {}
	for player in ritual.painters do
		table.insert(list, player)
	end
	for _, player in list do
		self:ExitPainterLocked(player, reason)
	end
end

function WallRitualEvent.Start(self: Event, wallIdOverride: string?, dayIndex: number?): boolean
	if self:IsActiveOrMonsterAlive() then
		return false
	end
	local chosen: HorrorZoneService.WallMarker? = nil
	if not wallIdOverride or wallIdOverride == "" then
		local groundSize = HorrorZoneService.ResolveGroundRitualSize(Config.Horror.WallRitual.GroundSize)
		chosen = HorrorZoneService.SampleGroundRitual(
			groundSize,
			Config.Horror.WallRitual.GroundSurfaceOffset,
			self.lastGroundPos
		)
		if chosen then
			self.lastGroundPos = chosen.position
		end
	end
	if not chosen then
		local walls = HorrorZoneService.GetRitualWalls()
		if #walls == 0 then
			return false
		end
		if wallIdOverride and wallIdOverride ~= "" then
			for _, w in walls do
				if w.id == wallIdOverride then
					chosen = w
					break
				end
			end
		end
		if not chosen then
			local pool: { HorrorZoneService.WallMarker } = {}
			for _, w in walls do
				if #walls == 1 or w.id ~= self.lastWallId then
					table.insert(pool, w)
				end
			end
			chosen = pool[math.random(1, #pool)]
		end
		if not chosen then
			return false
		end
		self.lastWallId = chosen.id
	end
	if not chosen then
		return false
	end
	local wallMarker: HorrorZoneService.WallMarker = chosen

	local attrTemplate = wallMarker.model:GetAttribute(WallRitualPatternData.AttributeName)
	local template = if typeof(attrTemplate) == "string" and attrTemplate ~= ""
		then WallRitualPatternData.GetTemplate(attrTemplate)
		else WallRitualPatternData.PickRandom()
	local dayCfg = HorrorRules.ResolveHorrorDayConfig(dayIndex or 1, Config.HorrorDayData, Config.Horror)
	local sigil: WallRitualPatternData.SigilTopology = template.sigil or WallRitualSigilData
	local total = sigil.MicroTotal
	local initialLitRatio = dayCfg.ritualInitialLitRatio
	local initialLit = math.clamp(math.round(total * initialLitRatio), 4, total - 1)
	local litCells: { [number]: boolean } = {}
	for i = 1, total do
		litCells[i] = i <= initialLit
	end

	local tuning = template.tuning
	local fullGrowSeconds = if dayCfg.fromTable and dayCfg.ritualFormSeconds > 0
		then HorrorRules.ComputeRitualFullGrowSeconds(dayCfg.ritualFormSeconds, initialLitRatio)
		else (tuning and tuning.fullGrowSeconds) or HorrorRules.ComputeRitualFullGrowSeconds(dayCfg.ritualFormSeconds, initialLitRatio)

	local ritualId = "WR_" .. HttpService:GenerateGUID(false)
	NightFilm.Begin("Seal")
	local startedAt = workspace:GetServerTimeNow()
	self.activeRitual = {
		ritualId = ritualId,
		startedAt = startedAt,
		wall = wallMarker,
		template = template,
		sigil = sigil,
		state = "Active",
		totalCells = total,
		litCells = litCells,
		neighbors = template.neighbors,
		growthBudget = 0,
		growthPauseRemaining = 0,
		fullGrowSeconds = fullGrowSeconds,
		monsterDurationSeconds = dayCfg.monsterBDurationSeconds,
		pendingDots = {},
		painters = {},
		resolved = false,
		lastBroadcastAt = startedAt,
		queuedAddedCells = {},
		queuedEraseDots = {},
	}

	HorrorNet.Broadcast({
		kind = "WallRitualState",
		ritualId = ritualId,
		ritualStartedAt = startedAt,
		wallId = wallMarker.id,
		templateId = template.id,
		ritualCFrame = wallMarker.cframe,
		ritualSize = wallMarker.size,
		ritualState = "Active",
		litIndices = {},
		litBits = HorrorRules.PackLitBits(litCells, total),
		progress = initialLit / total,
		activePainterIds = {},
	})
	if self.onCrisisStarted then
		self.onCrisisStarted(ritualId, dayIndex or 1, "WallRitual")
	end
	return true
end

function WallRitualEvent.HandleRequest(self: Event, player: Player, req: HorrorTypes.HorrorRequest, now: number): ()
	if NightFilm.Active() then return end
	local ritual = self.activeRitual
	if not ritual or ritual.state ~= "Active" or req.ritualId ~= ritual.ritualId then
		return
	end

	if req.action == "EnterWallRitual" then
		if ritual.painters[player] then
			return
		end
		if CountPainters(ritual.painters) >= Config.Horror.WallRitual.MaxPainters then
			return
		end
		if self.isPlayerDead(player) or self.isPlayerPaintingTable(player) then
			return
		end
		local character = player.Character
		local humanoid = if character then character:FindFirstChildOfClass("Humanoid") else nil
		local root = if character then character:FindFirstChild("HumanoidRootPart") else nil
		if not character or not humanoid or humanoid.Health <= 0 or not root or not root:IsA("BasePart") then
			return
		end
		if (root.Position - ritual.wall.position).Magnitude > GetEffectiveInteractRange(ritual.wall) + 3.5 then
			return
		end

		humanoid:UnequipTools()
		local session: PainterSession = {
			player = player,
			lastSequence = 0,
			lastEraseAt = 0,
			lastBrushAt = 0,
			lastHealth = humanoid.Health,
			savedJumpPower = humanoid.JumpPower,
			savedJumpHeight = humanoid.JumpHeight,
			healthConn = nil,
		}
		humanoid.WalkSpeed = 0
		humanoid.JumpPower = 0
		humanoid.JumpHeight = 0
		session.healthConn = humanoid.HealthChanged:Connect(function(newHp: number): ()
			if newHp < session.lastHealth - 0.1 then
				self:ExitPainterLocked(player, "Damaged")
			end
			session.lastHealth = newHp
		end)
		ritual.painters[player] = session

		local litCount = HorrorRules.CountLitCells(ritual.litCells, ritual.totalCells)
		local litBits = HorrorRules.PackLitBits(ritual.litCells, ritual.totalCells)
		HorrorNet.FireNotify(player, {
			kind = "WallRitualLock",
			ritualId = ritual.ritualId,
			locked = true,
			wallId = ritual.wall.id,
			templateId = ritual.template.id,
			ritualCFrame = ritual.wall.cframe,
			ritualSize = ritual.wall.size,
			litIndices = {},
			litBits = litBits,
			progress = litCount / ritual.totalCells,
		})
		HorrorNet.Broadcast({
			kind = "WallRitualState",
			ritualId = ritual.ritualId,
			ritualStartedAt = ritual.startedAt,
			wallId = ritual.wall.id,
			templateId = ritual.template.id,
			ritualCFrame = ritual.wall.cframe,
			ritualSize = ritual.wall.size,
			ritualState = ritual.state,
			litIndices = {},
			litBits = litBits,
			progress = litCount / ritual.totalCells,
			activePainterIds = CollectPainterIds(ritual.painters),
		})
	elseif req.action == "ExitWallRitual" then
		self:ExitPainterLocked(player, "ManualExit")
	elseif req.action == "WallRitualErase" then
		local session = ritual.painters[player]
		if not session then
			return
		end
		local seq = req.sequence or 0
		if seq <= session.lastSequence then
			return
		end
		if now - session.lastEraseAt < 0.035 then
			return
		end
		session.lastSequence = seq
		session.lastEraseAt = now
		if req.eraseDots then
			local skinId = player:GetAttribute("Perm_BrushSkin")
			local brushCfg = ProfileRules.GetBrushSkinConfig(skinId)
			local rawBrushLv = player:GetAttribute("Upgrade_BrushSpeed")
			local brushSpeedLevel = if type(rawBrushLv) == "number" then rawBrushLv else 0
			local speedMult = ProfileRules.ComputeWallRitualSpeedMultiplier(skinId, brushSpeedLevel)
			local baseMaxDots = if brushCfg.ritualSpeedScale > 1 then Config.PermanentTuning.MasterBrushRitualMaxDotsPerPacket else 24
			local maxDots = math.clamp(math.max(baseMaxDots, math.ceil(24 * speedMult)), 24, 48)
			local rawRangeLevel = player:GetAttribute("Upgrade_runeRange")
			if typeof(rawRangeLevel) ~= "number" and player.Character then
				rawRangeLevel = player.Character:GetAttribute("Upgrade_runeRange")
			end
			local rangeLevel = if typeof(rawRangeLevel) == "number" then rawRangeLevel else 1
			local rangeMult = PersonalRules.GetRuneRangeMultiplier(rangeLevel)
			local ritualRadiusScale = ProfileRules.ComputeWallRitualRadiusScale(skinId, rangeMult)
			local radiusScale: number? = if math.abs(ritualRadiusScale - 1) > 1e-4 then ritualRadiusScale else nil
			local accepted = 0
			for _, dot in req.eraseDots do
				if typeof(dot.u) == "number" and typeof(dot.v) == "number"
					and dot.u == dot.u and dot.v == dot.v
				then
					table.insert(ritual.pendingDots, {
						u = math.clamp(dot.u, 0, 1),
						v = math.clamp(dot.v, 0, 1),
						radiusScale = radiusScale,
					})
					accepted += 1
					if accepted >= maxDots then
						break
					end
				end
			end
		end
	elseif req.action == "WallRitualBrush" then
		local session = ritual.painters[player]
		if not session then
			return
		end
		if now - session.lastBrushAt < 0.06 then
			return
		end
		session.lastBrushAt = now
		HorrorNet.BroadcastExcept(player, {
			kind = "WallRitualBrush",
			ritualId = ritual.ritualId,
			actorUserId = player.UserId,
			u = req.u,
			v = req.v,
			pressed = req.pressed,
		})
	end
end

local function SpawnMonsterB(
	self: Event,
	wall: HorrorZoneService.WallMarker,
	dayIndex: number,
	playerCount: number,
	durationSeconds: number
): ()
	local pts = HorrorZoneService.GetPatrolPoints("Basement")
	local surfaceCFrame = wall.cframe
	local surfaceSize = wall.size
	local spawnPos = if wall.isGround
		then Vector3.new(wall.position.X, wall.position.Y + 3.0, wall.position.Z)
		else Vector3.new(wall.position.X + wall.normal.X * 4.5, 3.5, wall.position.Z + wall.normal.Z * 4.5)
	local dayCfg = HorrorRules.ResolveHorrorDayConfig(dayIndex, Config.HorrorDayData, Config.Horror)
	local scaledHp = HorrorRules.ComputeScaledHpWithDayMultiplier(
		Config.Horror.Monsters.MonsterB.BaseHp,
		playerCount,
		Config.Horror.Monsters.PlayerCountHpScale,
		dayCfg.hpDayMultiplier
	)
	local entity = self.monsterCore:Spawn({
		kind = "MonsterB",
		modelName = "MonsterB_Ritual",
		allowedZones = HorrorRules.IndoorHuntZones,
		patrolSpeed = Config.Horror.Monsters.MonsterB.PatrolSpeed,
		chaseSpeed = Config.Horror.Monsters.MonsterB.ChaseSpeed,
		maxHp = scaledHp,
		attackDamage = Config.Horror.Monsters.MonsterB.AttackDamage,
		lethal = false,
		attackCooldown = Config.Horror.Monsters.MonsterB.AttackCooldown,
		emergeStunSeconds = Config.Horror.WallRitual.MonsterBEmergeStunSeconds,
		summonRitual = if wall.isGround and surfaceCFrame and surfaceSize
			then { surfaceCFrame = surfaceCFrame, surfaceSize = surfaceSize, startedAt = workspace:GetServerTimeNow() }
			else nil,
		durationSeconds = durationSeconds,
		spawnCFrame = CFrame.new(spawnPos),
		patrolPoints = pts,
		onKilled = function(): ()
			self.monsterId = nil
		end,
		onDespawned = function(): ()
			self.monsterId = nil
		end,
	})
	self.monsterId = entity.id
end

function WallRitualEvent.SetDebugProgress(self: Event, pct01: number, dayIndex: number, playerCount: number): boolean
	local ritual = self.activeRitual
	if not ritual or ritual.state ~= "Active" then
		return false
	end
	local targetCount = math.clamp(math.round(pct01 * ritual.totalCells), 0, ritual.totalCells)
	for i = 1, ritual.totalCells do
		ritual.litCells[i] = i <= targetCount
	end
	if targetCount <= 0 then
		self:ResolveRitual("Cleared", dayIndex, playerCount)
	elseif targetCount >= ritual.totalCells then
		self:ResolveRitual("Summoned", dayIndex, playerCount)
	else
		HorrorNet.Broadcast({
			kind = "WallRitualState",
			ritualId = ritual.ritualId,
			ritualStartedAt = ritual.startedAt,
			wallId = ritual.wall.id,
			ritualCFrame = ritual.wall.cframe,
			ritualSize = ritual.wall.size,
			ritualState = "Active",
			litIndices = {},
			litBits = HorrorRules.PackLitBits(ritual.litCells, ritual.totalCells),
			progress = targetCount / ritual.totalCells,
			activePainterIds = CollectPainterIds(ritual.painters),
		})
	end
	return true
end

function WallRitualEvent.ResolveRitual(self: Event, outcome: "Cleared" | "Summoned", dayIndex: number, playerCount: number): ()
	local ritual = self.activeRitual
	if not ritual or ritual.resolved then
		return
	end
	ritual.resolved = true
	ritual.state = outcome
	self:ReleaseAllPainters(outcome)

	HorrorNet.Broadcast({
		kind = "WallRitualState",
		ritualId = ritual.ritualId,
		wallId = ritual.wall.id,
		ritualCFrame = ritual.wall.cframe,
		ritualSize = ritual.wall.size,
		ritualState = outcome,
		litIndices = {},
		litBits = if outcome == "Cleared"
			then HorrorRules.PackLitBits({}, ritual.totalCells)
			else HorrorRules.PackLitBits(ritual.litCells, ritual.totalCells),
		progress = if outcome == "Cleared" then 0 else 1,
		activePainterIds = {},
	})

	local wall = ritual.wall
	local monsterDurationSeconds = ritual.monsterDurationSeconds
	local ritualId = ritual.ritualId
	self.activeRitual = nil
	if self.onCrisisEnded then
		self.onCrisisEnded(ritualId, if outcome == "Cleared" then "Resolved" else "Failed")
	end
	if outcome == "Summoned" then
		SpawnMonsterB(self, wall, dayIndex, playerCount, monsterDurationSeconds)
	end
end

function WallRitualEvent.ClearAll(self: Event, silent: boolean?): ()
	if self.activeRitual then
		local ritual = self.activeRitual
		local ritualId = ritual.ritualId
		self:ReleaseAllPainters("Reset")
		HorrorNet.Broadcast({
			kind = "WallRitualState",
			ritualId = ritual.ritualId,
			wallId = ritual.wall.id,
			ritualState = "Cleared",
			litIndices = {},
			litBits = HorrorRules.PackLitBits({}, ritual.totalCells),
			progress = 0,
			activePainterIds = {},
			reason = if silent then "Reset" else nil,
		})
		self.activeRitual = nil
		if self.onCrisisEnded then
			self.onCrisisEnded(ritualId, "Failed")
		end
	end
	if self.monsterId then
		local id = self.monsterId
		self.monsterId = nil
		self.monsterCore:Despawn(id, "Reset", nil)
	end
end

function WallRitualEvent.Step(self: Event, dt: number, now: number, dayIndex: number, playerCount: number): ()
	local ritual = self.activeRitual
	if ritual and ritual.state == "Active" then
		-- 检查非法锁定者兜底解除（断线、死亡或距离拉远）
		local toKick: { Player } = {}
		for player in ritual.painters do
			local root = if player.Character then player.Character:FindFirstChild("HumanoidRootPart") else nil
			if not player.Parent or self.isPlayerDead(player) or not root or not root:IsA("BasePart")
				or (root.Position - ritual.wall.position).Magnitude > GetEffectiveInteractRange(ritual.wall) + 5
			then
				table.insert(toKick, player)
			end
		end
		for _, p in toKick do
			self:ExitPainterLocked(p, "InvalidState")
		end

		local frameDots: { HorrorTypes.WallRitualEraseDot } = {}
		if #ritual.pendingDots > 0 then
			table.move(ritual.pendingDots, 1, #ritual.pendingDots, 1, frameDots)
			table.clear(ritual.pendingDots)
		end

		local tuning = ritual.template.tuning
		local config = Config.Horror.WallRitual
		local fullGrowSeconds = ritual.fullGrowSeconds
		local brushRadiusUV = (tuning and tuning.brushRadiusUV) or config.BrushRadiusUV
		local clearToleranceRatio = (tuning and tuning.clearToleranceRatio) or config.ClearToleranceRatio
		local sigil = ritual.sigil
		local budget, added, erased, outcome, pauseRemaining = HorrorRules.StepWallRitualMicroFrame(
			ritual.litCells,
			ritual.totalCells,
			ritual.growthBudget,
			dt,
			fullGrowSeconds,
			frameDots,
			brushRadiusUV,
			sigil.MicroGridSize,
			sigil.MicroMap,
			sigil.MicroCoords,
			clearToleranceRatio,
			ritual.growthPauseRemaining,
			config.EraseGrowthPauseBelowRatio,
			config.EraseGrowthPauseSeconds
		)
		ritual.growthBudget = budget
		ritual.growthPauseRemaining = pauseRemaining

		if outcome == "Cleared" or outcome == "Summoned" then
			self:ResolveRitual(outcome, dayIndex, playerCount)
			return
		end

		if #added > 0 then
			table.move(added, 1, #added, #ritual.queuedAddedCells + 1, ritual.queuedAddedCells)
		end
		if #erased > 0 and #frameDots > 0 then
			table.move(frameDots, 1, #frameDots, #ritual.queuedEraseDots + 1, ritual.queuedEraseDots)
		end

		local hasQueuedErase = #ritual.queuedEraseDots > 0
		local hasQueuedAdded = #ritual.queuedAddedCells > 0
		local elapsedSinceBroadcast = now - ritual.lastBroadcastAt
		local shouldBroadcast = if hasQueuedErase
			then elapsedSinceBroadcast >= ERASE_BROADCAST_INTERVAL
			elseif hasQueuedAdded then elapsedSinceBroadcast >= DELTA_BROADCAST_INTERVAL
			else elapsedSinceBroadcast >= HEARTBEAT_BROADCAST_INTERVAL

		if shouldBroadcast then
			ritual.lastBroadcastAt = now
			local litCount = HorrorRules.CountLitCells(ritual.litCells, ritual.totalCells)
			local addedPayload: { number } = {}
			if hasQueuedAdded then
				table.move(ritual.queuedAddedCells, 1, #ritual.queuedAddedCells, 1, addedPayload)
				table.clear(ritual.queuedAddedCells)
			end
			local erasePayload: { HorrorTypes.WallRitualEraseDot }? = nil
			if hasQueuedErase then
				local copied: { HorrorTypes.WallRitualEraseDot } = {}
				table.move(ritual.queuedEraseDots, 1, #ritual.queuedEraseDots, 1, copied)
				table.clear(ritual.queuedEraseDots)
				erasePayload = copied
			end
			HorrorNet.Broadcast({
				kind = "WallRitualDelta",
				ritualId = ritual.ritualId,
				addedCells = addedPayload,
				eraseDots = erasePayload,
				progress = litCount / ritual.totalCells,
			})
		end
	end

	if self.monsterId then
		local entity = self.monsterCore.monsters[self.monsterId]
		if not entity or not entity.alive then
			self.monsterId = nil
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

return WallRitualEvent
