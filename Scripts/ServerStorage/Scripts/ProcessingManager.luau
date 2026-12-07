-- 加工业务管理器：共享工位、搬运、权威画符和奖励；玩家生命周期由基础入口装配
--!strict
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local NumberExtension = require(ReplicatedStorage.Core.Scripts.Shared.NumberExtension)
local RunService = game:GetService("RunService")
local HttpService = game:GetService("HttpService")
local Players = game:GetService("Players")
local Shared = ReplicatedStorage.Scripts.Shared
local Config = require(Shared.GameConfig)
local GameData = require(Shared.GameData)
local GameTexts = require(Shared.GameTexts)
local Types = require(Shared.GameTypes)
local Net = require(Shared.ProcessingNet)
local Lifecycle = require(Shared.LifecycleTool)
local Info = require(script.Parent.ServerGameInfo)
local Scene = require(script.Parent.Scene)
local NPC = require(script.Parent.NPC)
local Carry = require(script.Parent.Carry)
local Ragdoll = require(script.Parent.Ragdoll)
local Ground = require(script.Parent.GroundAuthority)
local CollisionGroups = require(script.Parent.CollisionGroups)
local Physics = require(Shared.PhysicsConfig)
local Door = require(script.Parent.Door)
local Painting = require(script.Parent.Painting)
local Replication = require(script.Parent.Replication)
local VisualRules = require(Shared.VisualRules)
local Surface = require(Shared.PaintSurface)
local BodyPose = require(Shared.PaintBodyPose)
local PaintRotation = require(Shared.PaintRotation)
local CurvedSurface = require(Shared.CurvedSurface)
local ThrowArc = require(Shared.ThrowArc)
local CageGeometry = require(Shared.CageGeometry)
local CageStackRules = require(Shared.CageStackRules)
local AutomationRules = require(Shared.AutomationRules)
local AutoRunePattern = require(Shared.AutoRunePattern)
local RuneTotemConfig = require(Shared.RuneTotemConfig)
local AutomationAgents = require(script.Parent.AutomationAgents)
local PersonalRules = require(Shared.PersonalUpgradeRules)
local BruteRules = require(Shared.BruteUpgradeRules)
local PersonalMovement = require(script.Parent.PersonalMovement)
local ModelTemplates = require(Shared.ModelTemplates)
local BodyPlacementMarkers = require(Shared.BodyPlacementMarkers)
local ServerGunCombat = require(script.Parent.ServerGunCombat)
local HorrorManager = require(script.Parent.Horror.HorrorManager)
local HorrorZoneService = require(script.Parent.Horror.HorrorZoneService)
type PlayerData = {
	IsActive: (Player) -> boolean,
	CanAddCoins: (Player, number) -> boolean,
	AddCoins: (Player, number) -> boolean,
	CanSpendCoins: ((Player, number) -> boolean)?,
	SpendCoins: ((Player, number) -> boolean)?,
	TrySpendCoins: ((Player, number) -> boolean)?,
}
type PaintSession = Painting.Session
type DepositBatch = {
	kind: "Pool" | "Chute",
	itemIds: { string },
	overflowRemaining: number,
	nextAt: number,
	interval: number,
}
type PlayerRecord = {
	scope: Lifecycle.Lifecycle,
	characterScope: Lifecycle.Lifecycle?,
	lastAttack: number,
	lastThrow: number,
	lastRequest: number,
	lastRequestPickedUpBody: boolean?,
	lastSync: number,
	lastUpgrade: number,
	carryOverflowCount: number,
	depositQueue: DepositBatch?,
	levels: PersonalRules.Levels,
	movement: PersonalMovement.State,
	closing: boolean,
}
local PotionReserveName = "PotionReserve"
local FacilityId = GameData.FacilityId
local FacilityModels: { [number]: Model? } = {
	[FacilityId.FastChute] = Scene.FastChuteLanding,
	[FacilityId.Brute1] = Scene.BrutePost,
	[FacilityId.AutoRune] = Scene.AutoRuneMachine,
	[FacilityId.AutoSmelter] = Scene.AutoSmelterMachine,
	[FacilityId.AutoClerk] = Scene.AutoClerkStation,
}
local Manager = {}
local random = Random.new()
Manager.__index = Manager
export type Manager = typeof(setmetatable(
	{} :: {
		initialized: boolean,
		data: PlayerData,
		replication: Replication.Replication,
		closing: boolean,
		scope: Lifecycle.Lifecycle,
		runtime: Folder,
		items: { [string]: Types.Item },
		players: { [Player]: PlayerRecord },
		removing: { [Player]: boolean },
		pool: { string },
		poolOverflowCount: number,
		poolStack: { CageStackRules.StackNode },
		shelfCounts: { [number]: number },
		shelfVisible: { [number]: { string } },
		unlockedFacilities: { [number]: boolean },
		unlockLocks: { [number]: boolean },
		hiddenFacilities: { [Model]: { () -> () } },
		dimmedFacilityLights: { [number]: { () -> () } },
		chuteVisible: { string },
		chuteOverflowCount: number,
		chuteStack: { CageStackRules.StackNode },
		pendingCageCollide: { [string]: boolean },
		nextPoseSeed: number,
		chuteTakeSerial: number,
		autoPaintedVisible: { string },
		autoPaintedOverflowCount: number,
		autoOutputTakeSerial: number,
		autoIntakeQueue: { string },
		autoIntakeSlides: { [string]: { kind: "Entry" | "Shift", slot: number, startedAt: number, origin: CFrame, duration: number } },
		autoRuneItemId: string?,
		autoRuneEnds: number,
		autoRuneIntake: { startedAt: number, origin: CFrame, fromQueue: boolean? }?,
		autoRuneSegments: { Types.VisualSegment }?,
		autoRuneCursor: number,
		autoRuneVisualQueue: { { id: string, segments: { Types.VisualSegment }, revision: number } },
		autoOutputSlides: { [string]: { kind: "Ramp" | "Shift", startedAt: number, origin: CFrame, duration: number } },
		autoOverflowSlides: { { id: string, model: Model, startedAt: number, origin: CFrame, target: CFrame, duration: number } },
		autoSmelterItemId: string?,
		autoTransfer: { startedAt: number, origin: CFrame, fromOutput: boolean }?,
		autoSmelterEnds: number,
		autoShelfCount: number,
		autoShelfVisible: { string },
		autoShelfTakeSerial: number,
		agents: AutomationAgents.State?,
		bruteUpgrades: BruteRules.BruteUpgradeState,
		gunCombat: ServerGunCombat.Controller?,
		horror: HorrorManager.Manager?,
		padRestores: { () -> () },
		coverRestores: { () -> () },
		tableId: string?,
		altarId: string?,
		altarEnds: number,
		altarHeld: boolean,
		paint: PaintSession?,
		stationVersions: { [string]: number },
		stationKeys: { [string]: string },
		revision: number,
		nextSpawn: number,
		nextUpdate: number,
		nextCrowdStep: number,
		nextToolbarOrder: number,
	},
	Manager
))
function Manager.new(data: PlayerData?): Manager
	local playerData: PlayerData = data or {
		IsActive = Info.IsActive,
		CanAddCoins = Info.CanAddCoins,
		AddCoins = Info.AddCoins,
		CanSpendCoins = Info.CanSpendCoins,
		SpendCoins = Info.SpendCoins,
		TrySpendCoins = Info.TrySpendCoins,
	}
	local runtime = Instance.new("Folder")
	runtime.Name = "GameRuntime"
	return setmetatable({
		initialized = false,
		data = playerData,
		replication = Replication.new(),
		closing = false,
		scope = Lifecycle.new(),
		runtime = runtime,
		items = {},
		players = {},
		removing = {},
		pool = {},
		poolOverflowCount = 0,
		poolStack = {},
		shelfCounts = {},
		shelfVisible = {},
		unlockedFacilities = {},
		unlockLocks = {},
		hiddenFacilities = {},
		dimmedFacilityLights = {},
		chuteVisible = {},
		chuteOverflowCount = 0,
		chuteStack = {},
		pendingCageCollide = {},
		nextPoseSeed = 1,
		chuteTakeSerial = 0,
		autoPaintedVisible = {},
		autoPaintedOverflowCount = 0,
		autoOutputTakeSerial = 0,
		autoIntakeQueue = {},
		autoIntakeSlides = {},
		autoRuneItemId = nil,
		autoRuneEnds = 0,
		autoRuneIntake = nil,
		autoRuneSegments = nil,
		autoRuneCursor = 0,
		autoRuneVisualQueue = {},
		autoOutputSlides = {},
		autoOverflowSlides = {},
		autoSmelterItemId = nil,
		autoTransfer = nil,
		autoSmelterEnds = 0,
		autoShelfCount = 0,
		autoShelfVisible = {},
		autoShelfTakeSerial = 0,
		agents = nil,
		bruteUpgrades = BruteRules.New(),
		gunCombat = nil,
		horror = nil,
		padRestores = {},
		coverRestores = {},
		tableId = nil,
		altarId = nil,
		altarEnds = 0,
		altarHeld = false,
		paint = nil,
		stationVersions = {
			Pool = 1,
			Table = 1,
			Altar = 1,
			Shelf = 1,
			Sigil = 1,
			Chute = 1,
			ChutePickup = 1,
			AutoOutput = 1,
			AutoShelf = 1,
		},
		stationKeys = {},
		revision = 0,
		nextSpawn = 0,
		nextUpdate = 0,
		nextCrowdStep = 0,
		nextToolbarOrder = 0,
	}, Manager)
end
function Manager.Root(_self: Manager, player: Player): BasePart?
	local character = player.Character
	local h = character and character:FindFirstChildOfClass("Humanoid")
	local root = character and character:FindFirstChild("HumanoidRootPart")
	if h and h.Health > 0 and root and root:IsA("BasePart") then
		return root
	end
	return nil
end
function Manager.PoolCount(self: Manager): number
	return #self.pool + self.poolOverflowCount
end
function Manager.ChuteCount(self: Manager): number
	return #self.chuteVisible + self.chuteOverflowCount
end
function Manager.AutoPaintedCount(self: Manager): number
	return #self.autoPaintedVisible + self.autoPaintedOverflowCount
end
function Manager.AutoShelfCount(self: Manager): number
	return self.autoShelfCount
end
local function IsAutomationLocation(location: string): boolean
	return location == "Chute" or location == "AutoIntake" or location == "AutoOutput" or location == "AutoOverflow" or location == "AutoRune" or location == "AutoSmelter" or location == "BruteCarried"
end
local function ModelPivot(model: Model): CFrame
	local ok, pivot = pcall(function(): CFrame
		return model:GetPivot()
	end)
	if ok and typeof(pivot) == "CFrame" then
		return pivot
	end
	local primary = model.PrimaryPart
	return if primary then primary.CFrame else CFrame.identity
end
local function MarkAutoPaintedAppearance(item: Types.Item): ()
	item.model:SetAttribute("AutoPainted", true)
end
local function QueueAutoRuneSegments(self: Manager, item: Types.Item, segments: { Types.VisualSegment }): ()
	if #segments == 0 then
		return
	end
	local state = item.visualState or VisualRules.New()
	item.visualState = state
	local batch: { Types.VisualSegment } = {}
	local function FlushBatch(): ()
		if #batch == 0 then
			return
		end
		state.revision += 1
		local packet = batch
		batch = {}
		table.insert(self.autoRuneVisualQueue, { id = item.id, segments = packet, revision = state.revision })
	end
	for _, segment in segments do
		if state.segments[segment.key] == nil then
			local stored = table.clone(segment)
			state.segments[stored.key] = stored
			state.count += 1
			table.insert(batch, stored)
			if #batch >= Config.Paint.Network.VisualBatchSize then
				FlushBatch()
			end
		end
	end
	FlushBatch()
end
local function AdvanceAutoRuneVisual(self: Manager, now: number): ()
	local id = self.autoRuneItemId
	local item = if id then self.items[id] else nil
	local pattern = self.autoRuneSegments
	if not item or not pattern then
		return
	end
	local duration = math.max(Config.Automation.Line.RuneSeconds, 1e-3)
	local startedAt = self.autoRuneEnds - duration
	local intakeDelay = math.min(Config.Automation.Line.RuneIntakeSeconds or 0, duration * 0.5)
	local paintWindow = math.max(duration - intakeDelay, 1e-3)
	local alpha = 1
	if now < self.autoRuneEnds then
		local paintStart = startedAt + intakeDelay
		if now < paintStart then
			return
		end
		alpha = math.clamp((now - paintStart) / paintWindow, 0, 1)
	end
	local target = if alpha >= 1 then #pattern else math.floor(alpha * #pattern + 1e-6)
	if #pattern == 1 and now < self.autoRuneEnds then
		return
	end
	if target <= self.autoRuneCursor then
		return
	end
	local slice: { Types.VisualSegment } = {}
	for index = self.autoRuneCursor + 1, target do
		table.insert(slice, pattern[index])
	end
	self.autoRuneCursor = target
	QueueAutoRuneSegments(self, item, slice)
end
local function FlushAutoRuneVisuals(self: Manager): ()
	local queue = self.autoRuneVisualQueue
	if #queue == 0 then
		return
	end
	self.autoRuneVisualQueue = {}
	for _, packet in queue do
		if self.items[packet.id] then
			Net.Broadcast({
				kind = "VisualDelta",
				id = packet.id,
				segments = packet.segments,
				visualRevision = packet.revision,
			})
		end
	end
end
local function BodyPosition(item: Types.Item): Vector3?
	local model = item.model
	if model.Parent == nil then
		return nil
	end
	local torso = model:FindFirstChild("UpperTorso")
	if torso and torso:IsA("BasePart") then
		return torso.Position
	end
	local primary = model.PrimaryPart
	return if primary then primary.Position else nil
end
local function PartSpeed(part: BasePart): number
	local ok, velocity = pcall(function(): Vector3
		return part.AssemblyLinearVelocity
	end)
	return if ok and typeof(velocity) == "Vector3" then velocity.Magnitude else 0
end
local function PartAngularSpeed(part: BasePart): number
	local ok, angular = pcall(function(): Vector3
		return part.AssemblyAngularVelocity
	end)
	return if ok and typeof(angular) == "Vector3" then angular.Magnitude else 0
end
local function CollectCageOccupied(self: Manager, cage: string): ({ Vector3 }, { Vector3 })
	local occupied: { Vector3 } = {}
	for _, item in self.items do
		if item.kind == "Body" and item.model.Parent ~= nil then
			if item.poolToss and (item.poolToss.kind == cage or item.location == cage) then
				table.insert(occupied, item.poolToss.target.Position)
			elseif item.location == cage then
				local pos = BodyPosition(item)
				if pos then
					table.insert(occupied, pos)
				end
			end
		end
	end
	local avoidPlayers: { Vector3 } = {}
	for player in self.players do
		local root = self:Root(player)
		if root then
			local inside = if cage == "Pool" then Scene.PoolContains(root.Position) else Scene.ChutePileContains(root.Position)
			if inside or Scene.CageRetains(cage, root.Position) then
				table.insert(avoidPlayers, root.Position)
			end
		end
	end
	return occupied, avoidPlayers
end
local function CageSpace(cage: "Pool" | "Chute"): CageStackRules.StackSpace?
	local floor = Scene.CageFloor(cage)
	if not floor then
		return nil
	end
	return {
		floorFrame = floor.CFrame,
		floorSize = floor.Size,
		inset = Scene.CageInset(cage),
		maxStackHeight = if cage == "Pool" then Physics.PoolStackHeight else Physics.ChuteStackHeight,
	}
end
local function CageStack(self: Manager, cage: "Pool" | "Chute"): { CageStackRules.StackNode }
	return if cage == "Pool" then self.poolStack else self.chuteStack
end
local function PruneCageStack(self: Manager, cage: "Pool" | "Chute"): ()
	local stack = CageStack(self, cage)
	for index = #stack, 1, -1 do
		local node = stack[index]
		local item = self.items[node.id]
		if not item or item.model.Parent == nil or (item.location ~= cage and item.location ~= "Thrown") then
			table.remove(stack, index)
		end
	end
end
local function NextPoseSeed(self: Manager): number
	self.nextPoseSeed += 1
	return self.nextPoseSeed
end
local function CollectCagePlayerPositions(self: Manager, cage: "Pool" | "Chute"): { Vector3 }
	local avoidPlayers: { Vector3 } = {}
	if not self.players then
		return avoidPlayers
	end
	for player in self.players do
		local root = self:Root(player)
		if root then
			local inside = if cage == "Pool" then Scene.PoolContains(root.Position) else Scene.ChutePileContains(root.Position)
			if inside or Scene.CageRetains(cage, root.Position) then
				table.insert(avoidPlayers, root.Position)
			end
		end
	end
	return avoidPlayers
end
local function IsPlayerOverlappingTorso(self: Manager, torso: BasePart): boolean
	if not self.players then
		return false
	end
	local radiusXZ = Physics.CageStack.PlayerOverlapRadiusXZ
	local halfY = Physics.CageStack.PlayerOverlapHalfY
	local torsoFrame = torso.CFrame
	for player in self.players do
		local root = self:Root(player)
		if root then
			local localPos = torsoFrame:PointToObjectSpace(root.Position)
			if math.abs(localPos.X) <= radiusXZ and math.abs(localPos.Z) <= radiusXZ and math.abs(localPos.Y) <= halfY then
				return true
			end
		end
	end
	return false
end
local function TryEnableCageCollide(self: Manager, item: Types.Item, now: number): ()
	local cageState = item.cageState
	if not cageState or cageState.overflowRecycle then
		item.pendingCageCollide = nil
		self.pendingCageCollide[item.id] = nil
		return
	end
	if now < cageState.arriveAt then
		item.pendingCageCollide = true
		self.pendingCageCollide[item.id] = true
		return
	end
	local torso = item.model:FindFirstChild("UpperTorso")
	if not torso or not torso:IsA("BasePart") then
		item.pendingCageCollide = nil
		self.pendingCageCollide[item.id] = nil
		return
	end
	if IsPlayerOverlappingTorso(self, torso) then
		Ragdoll.SetCageTorsoCollide(item.model, false)
		item.pendingCageCollide = true
		self.pendingCageCollide[item.id] = true
		return
	end
	Ragdoll.SetCageTorsoCollide(item.model, true)
	item.pendingCageCollide = nil
	self.pendingCageCollide[item.id] = nil
end
local function PlaceIntoCageKinematic(
	self: Manager,
	item: Types.Item,
	cage: "Pool" | "Chute",
	from: CFrame,
	duration: number,
	ownerUserId: number,
	preferredWorldPos: Vector3?,
	segments: { Types.TossSegment }?,
	locationOverride: string?,
	restoreTool: boolean?
): ()
	local space = CageSpace(cage)
	if not space then
		return
	end
	PruneCageStack(self, cage)
	local queue = if cage == "Pool" then self.pool else self.chuteVisible
	local limit = if cage == "Pool" then Config.Processing.Storage.PoolVisibleLimit else Config.Processing.Storage.ChuteVisibleLimit
	local alreadyQueued = table.find(queue, item.id) ~= nil
	local overflowRecycle = (not alreadyQueued) and (#queue >= limit)
	local stack = CageStack(self, cage)
	local poseSeed = NextPoseSeed(self)
	local avoidPlayers = CollectCagePlayerPositions(self, cage)
	local targetSlot: CFrame
	if overflowRecycle then
		local _, tempSlot = CageStackRules.PlaceNode(space, stack, item.id, poseSeed, preferredWorldPos, avoidPlayers)
		targetSlot = tempSlot
	else
		local node, placedSlot = CageStackRules.PlaceNode(space, stack, item.id, poseSeed, preferredWorldPos, avoidPlayers)
		table.insert(stack, node)
		targetSlot = placedSlot
		if locationOverride ~= "Thrown" and not alreadyQueued then
			table.insert(queue, item.id)
		end
	end
	local chuteDropFrom: Vector3? = nil
	local effectiveDuration = duration
	if cage == "Chute" and duration > 0 and segments == nil and Scene.FastChuteOpening then
		local opening = Scene.FastChuteOpening
		chuteDropFrom = CageStackRules.ComputeChuteOpeningWaypoint(
			opening.CFrame,
			opening.Size,
			from.Position,
			targetSlot.Position,
			Physics.Cage.BodyEdgeMargin + 0.4
		)
		if chuteDropFrom then
			effectiveDuration = Physics.PoolTossSeconds + CageStackRules.ComputeChuteDropSeconds(
				chuteDropFrom,
				targetSlot.Position,
				Physics.PoolDropSpeed,
				196.2
			)
		end
	end
	Carry.BeginKinematicCageToss(
		item,
		cage,
		from,
		targetSlot,
		effectiveDuration,
		ownerUserId,
		poseSeed,
		overflowRecycle,
		segments,
		locationOverride,
		restoreTool,
		space.floorFrame.Position.Y + space.floorSize.Y * 0.5,
		chuteDropFrom
	)
	if effectiveDuration <= 0 then
		TryEnableCageCollide(self, item, workspace:GetServerTimeNow())
	else
		self.pendingCageCollide[item.id] = not overflowRecycle
	end
end
local function RemoveFromCageAndCollapse(self: Manager, cage: "Pool" | "Chute", removedId: string, now: number): ()
	local space = CageSpace(cage)
	if not space then
		return
	end
	self.pendingCageCollide[removedId] = nil
	local stack = CageStack(self, cage)
	local updates = CageStackRules.RemoveAndCollapse(space, stack, removedId, now)
	PruneCageStack(self, cage)
	for _, upd in updates do
		local affected = self.items[upd.id]
		if affected and affected.model.Parent ~= nil and affected.location == cage then
			local model = affected.model
			model:PivotTo(upd.to)
			if affected.poolToss ~= nil then
				affected.poolToss.target = upd.to
				if affected.cageState then
					affected.cageState.slotCFrame = upd.to
				end
				affected.version += 1
				continue
			end
			Ragdoll.SetCageStatic(affected.model, cage, false, false)
			local state = affected.cageState
			local poseSeed = if state then state.poseSeed else NextPoseSeed(self)
			local arriveAt = upd.started + upd.duration
			affected.cageState = {
				cage = cage,
				slotCFrame = upd.to,
				poseSeed = poseSeed,
				arriveAt = arriveAt,
				floorTopY = space.floorFrame.Position.Y + space.floorSize.Y * 0.5,
				preservePose = false,
				overflowRecycle = false,
				drop = {
					from = upd.from,
					to = upd.to,
					started = upd.started,
					duration = upd.duration,
					seed = upd.seed,
				},
			}
			affected.pendingCageCollide = true
			self.pendingCageCollide[affected.id] = true
			affected.cageEnteredAt = arriveAt
			if cage == "Chute" then
				affected.chuteEnteredAt = arriveAt
				affected.chuteSettledSince = nil
				affected.chuteRecoverAt = arriveAt + Config.Automation.Line.ChuteDwellSeconds
			end
			affected.version += 1
		end
	end
end
local function WakeCageAbove(self: Manager, cage: string, removedPos: Vector3, now: number): ()
	local radiusSq = Physics.Cage.WakeRadius * Physics.Cage.WakeRadius
	local vertTol = Physics.Cage.WakeVerticalTolerance
	for _, item in self.items do
		if item.kind == "Body" and item.location == cage and item.poolToss == nil
			and item.model.Parent ~= nil and item.model:GetAttribute("PhysicsMode") == "CageSleep"
		then
			local pos = BodyPosition(item)
			if pos then
				local dx, dz = pos.X - removedPos.X, pos.Z - removedPos.Z
				if dx * dx + dz * dz <= radiusSq and pos.Y >= removedPos.Y - vertTol then
					Carry.WakeInCage(item, cage, now)
				end
			end
		end
	end
end
local function StepCageSleep(self: Manager, item: Types.Item, cage: string, now: number): boolean
	if item.kind ~= "Body" or item.location ~= cage or item.poolToss ~= nil or item.model.Parent == nil then
		return false
	end
	if item.model:GetAttribute("PhysicsMode") ~= "Loose" then
		return false
	end
	local torso = item.model:FindFirstChild("UpperTorso") or item.model.PrimaryPart
	if not torso or not torso:IsA("BasePart") then
		return false
	end
	local pos = torso.Position
	local inCage = if cage == "Pool" then Scene.PoolContains(pos) else Scene.ChutePileContains(pos)
	if not inCage then
		item.cageStableSince = nil
		return false
	end
	item.cageEnteredAt = item.cageEnteredAt or now
	local activeAge = now - (item.cageEnteredAt :: number)
	local cfg = Physics.Cage
	if activeAge < cfg.SleepMinActiveSeconds then
		return false
	end
	local lin = PartSpeed(torso)
	local ang = PartAngularSpeed(torso)
	if lin <= cfg.SleepLinearSpeed and ang <= cfg.SleepAngularSpeed then
		item.cageStableSince = item.cageStableSince or now
		if now - (item.cageStableSince :: number) >= cfg.SleepStableSeconds then
			Carry.SleepInCage(item, cage)
			return true
		end
	else
		item.cageStableSince = nil
	end
	if activeAge >= cfg.SleepMaxActiveSeconds then
		Carry.SleepInCage(item, cage)
		return true
	end
	return false
end
local function CreateStationBody(self: Manager, location: string, stage: string, pose: CFrame): Types.Item?
	local template = ModelTemplates.FindCharacter("WhiteR15-People")
	if not template then
		return nil
	end
	local model = template:Clone()
	local id = HttpService:GenerateGUID(false)
	model.Name = "WhiteNPC"
	model:SetAttribute("ItemId", id)
	model:SetAttribute("GroundPresentation", Physics.GroundRootEnabled)
	model:PivotTo(pose)
	model.Parent = self.runtime
	Ragdoll.Setup(model)
	local item: Types.Item = {
		id = id,
		kind = "Body",
		stage = stage,
		location = location,
		version = 1,
		model = model,
		holder = nil,
		hits = Config.Npc.Street.StunHits,
		covered = {},
		strokes = {},
		strokePoints = 0,
		area = 0,
		frontArea = 0,
		backArea = 0,
		totalArea = Surface.Total(model),
		progress = if stage == "Painted" then 1 else 0,
		paintSeconds = 0,
		streetSlot = false,
		nextWalk = 0,
		carryWeld = nil,
		walkTrack = nil,
	}
	self.items[id] = item
	return item
end
function Manager.SpawnPoolBody(self: Manager): Types.Item?
	if Config.Processing.Storage.KinematicCageEnabled then
		local space = CageSpace("Pool")
		local item = CreateStationBody(self, "Pool", "Unpainted", Scene.PoolPose(#self.pool + 1))
		if item and space then
			local seed = NextPoseSeed(self)
			local node, slot = CageStackRules.PlaceNode(space, self.poolStack, item.id, seed, nil, CollectCagePlayerPositions(self, "Pool"))
			table.insert(self.poolStack, node)
			local floorTopY = space.floorFrame.Position.Y + space.floorSize.Y * 0.5
			Carry.BeginKinematicCageToss(item, "Pool", slot, slot, 0, 0, seed, false, nil, "Pool", false, floorTopY)
			TryEnableCageCollide(self, item, workspace:GetServerTimeNow())
		elseif item then
			Carry.RecoverPool(item)
		end
		return item
	end
	local item = CreateStationBody(self, "Pool", "Unpainted", Scene.PoolPose(#self.pool + 1))
	if item then
		Carry.RecoverPool(item)
	end
	return item
end
function Manager.ReplenishPoolVisible(self: Manager): ()
	local maxVisible = if Config.Processing.Storage.KinematicCageEnabled then Config.Processing.Storage.PoolVisibleLimit else math.huge
	while self.poolOverflowCount > 0 and #self.pool < maxVisible do
		local item = self:SpawnPoolBody()
		if not item then
			break
		end
		self.poolOverflowCount -= 1
		table.insert(self.pool, item.id)
	end
end
local function MarkChuteEntered(item: Types.Item, enterNow: number): ()
	item.chuteEnteredAt = enterNow
	item.chuteSettledSince = nil
	item.chuteRecoverAt = enterNow + Config.Automation.Line.ChuteDwellSeconds
end
function Manager.ReleaseChuteBody(self: Manager, item: Types.Item, pose: CFrame, restoreTool: boolean?): ()
	if Config.Processing.Storage.KinematicCageEnabled then
		local from = ModelPivot(item.model)
		PlaceIntoCageKinematic(self, item, "Chute", from, Physics.PoolTossSeconds, 0, nil, nil, "Chute", restoreTool)
		return
	end
	local pile = {}
	for _, id in self.chuteVisible do
		local other = self.items[id]
		if other and other ~= item and other.model.Parent and other.model.PrimaryPart
			and Scene.ChutePileContains(other.model.PrimaryPart.Position)
		then
			table.insert(pile, other.model)
		end
	end
	Carry.ReleaseIntoChute(item, pose, pile, restoreTool)
	MarkChuteEntered(item, workspace:GetServerTimeNow())
end
function Manager.SpawnChuteBody(self: Manager): Types.Item?
	local pose = Scene.ChuteDropPose(random)
	local item = CreateStationBody(self, "Chute", "Unpainted", pose)
	if item then
		if Config.Processing.Storage.KinematicCageEnabled then
			local space = CageSpace("Chute")
			if space then
				local seed = NextPoseSeed(self)
				local node, slot = CageStackRules.PlaceNode(space, self.chuteStack, item.id, seed, nil, CollectCagePlayerPositions(self, "Chute"))
				table.insert(self.chuteStack, node)
				local floorTopY = space.floorFrame.Position.Y + space.floorSize.Y * 0.5
				Carry.BeginKinematicCageToss(item, "Chute", slot, slot, 0, 0, seed, false, nil, "Chute", false, floorTopY)
				TryEnableCageCollide(self, item, workspace:GetServerTimeNow())
				return item
			end
		end
		self:ReleaseChuteBody(item, pose, false)
	end
	return item
end
function Manager.SpawnAutoPaintedBody(self: Manager): Types.Item?
	local pose = Scene.AutoOutputPose(#self.autoPaintedVisible + 1)
	local item = CreateStationBody(self, "AutoOutput", "Painted", pose)
	if item then
		item.totemId = item.totemId or RuneTotemConfig.GetDefaultId()
		MarkAutoPaintedAppearance(item)
		Carry.Static(item, pose, false)
		QueueAutoRuneSegments(self, item, AutoRunePattern.Build(item.model, item.totemId))
	end
	return item
end
function Manager.ReplenishChuteVisible(self: Manager): ()
	for index = #self.chuteVisible, 1, -1 do
		if self.items[self.chuteVisible[index]] == nil then
			table.remove(self.chuteVisible, index)
		end
	end
	local maxVisible = if Config.Processing.Storage.KinematicCageEnabled then Config.Processing.Storage.ChuteVisibleLimit else math.huge
	while self.chuteOverflowCount > 0 and #self.chuteVisible < maxVisible do
		local item = self:SpawnChuteBody()
		if not item then
			break
		end
		self.chuteOverflowCount -= 1
		table.insert(self.chuteVisible, item.id)
	end
end
local function TakeAutoPaintedOverflow(self: Manager): ()
	-- 溢出滑行动画对应最新入队的份额。份额提前被取用时同步移除它的展示实体。
	if self.autoPaintedOverflowCount <= #self.autoOverflowSlides then
		local slide = table.remove(self.autoOverflowSlides, 1)
		if slide then
			self.items[slide.id] = nil
			slide.model:Destroy()
		end
	end
	self.autoPaintedOverflowCount -= 1
end

function Manager.ReplenishAutoPaintedVisible(self: Manager, now: number?): ()
	for index = #self.autoPaintedVisible, 1, -1 do
		if self.items[self.autoPaintedVisible[index]] == nil then
			table.remove(self.autoPaintedVisible, index)
		end
	end
	while #self.autoPaintedVisible < Config.Automation.Line.QueueVisibleLimit and self.autoPaintedOverflowCount > 0 do
		local item = self:SpawnAutoPaintedBody()
		if not item then
			break
		end
		TakeAutoPaintedOverflow(self)
		table.insert(self.autoPaintedVisible, item.id)
	end
	for index, id in self.autoPaintedVisible do
		local item = self.items[id]
		if item then
			local target = Scene.AutoOutputPose(index)
			local slide = self.autoOutputSlides[id]
			if slide and slide.kind == "Ramp" then
				continue
			end
			local model = item.model
			local currentPivot = ModelPivot(model)
			if (currentPivot.Position - target.Position).Magnitude > 0.05 then
				if now ~= nil then
					self.autoOutputSlides[id] = {
						kind = "Shift",
						startedAt = now,
						origin = currentPivot,
						duration = Config.Automation.Line.OutputShiftSeconds,
					}
				else
					Carry.Static(item, target, false)
					item.version += 1
				end
			else
				self.autoOutputSlides[id] = nil
			end
		end
	end
end
function Manager.SyncAutoShelfVisible(self: Manager): ()
	local target = math.min(self.autoShelfCount, Config.Automation.Line.QueueVisibleLimit)
	while #self.autoShelfVisible < target do
		table.insert(self.autoShelfVisible, HttpService:GenerateGUID(false))
	end
	while #self.autoShelfVisible > target do
		table.remove(self.autoShelfVisible)
	end
end
function Manager.AltarSummary(self: Manager): (string?, number, string)
	local now = workspace:GetServerTimeNow()
	local soonestId: string? = nil
	local soonest = math.huge
	local waitingId: string? = nil
	local parts: { string } = {}
	for _, item in self.items do
		if item.kind == "Body" and item.location == "Altar" and item.convertEnds then
			table.insert(parts, item.id .. "@" .. tostring(item.convertEnds))
			if item.convertEnds > now and item.convertEnds < soonest then
				soonestId = item.id
				soonest = item.convertEnds
			elseif now >= item.convertEnds then
				waitingId = waitingId or item.id
			end
		end
	end
	table.sort(parts)
	return soonestId or waitingId, (if soonestId then soonest else 0), table.concat(parts, ",")
end
function Manager.PeekChuteItem(self: Manager): Types.Item?
	while #self.chuteVisible > 0 and self.items[self.chuteVisible[1]] == nil do
		table.remove(self.chuteVisible, 1)
	end
	if #self.chuteVisible == 0 and self.chuteOverflowCount > 0 then
		self:ReplenishChuteVisible()
	end
	local id = self.chuteVisible[1]
	return if id then self.items[id] else nil
end
function Manager.PushChuteItem(self: Manager, item: Types.Item, restoreTool: boolean?, landing: CFrame?): ()
	if Config.Processing.Storage.KinematicCageEnabled then
		local from = if landing then landing else ModelPivot(item.model)
		local preferred = if landing then landing.Position else nil
		PlaceIntoCageKinematic(self, item, "Chute", from, Physics.PoolTossSeconds + 0.15, 0, preferred, nil, "Chute", restoreTool)
		return
	end
	self:ReleaseChuteBody(item, Scene.ChuteDropPose(random, landing), restoreTool)
	item.location = "Chute"
	item.stage = "Unpainted"
	item.streetSlot = false
	item.version += 1
	table.insert(self.chuteVisible, item.id)
end
function Manager.PeekAutoPaintedItem(self: Manager): Types.Item?
	while #self.autoPaintedVisible > 0 and self.items[self.autoPaintedVisible[1]] == nil do
		table.remove(self.autoPaintedVisible, 1)
	end
	if #self.autoPaintedVisible == 0 and self.autoPaintedOverflowCount > 0 then
		self:ReplenishAutoPaintedVisible()
	end
	local id = self.autoPaintedVisible[1]
	return if id then self.items[id] else nil
end
function Manager.PushAutoPaintedItem(self: Manager, item: Types.Item, now: number?, animateFromBed: boolean?): ()
	if #self.autoPaintedVisible < Config.Automation.Line.QueueVisibleLimit then
		local slotIndex = #self.autoPaintedVisible + 1
		local targetPose = Scene.AutoOutputPose(slotIndex)
		item.location = "AutoOutput"
		item.stage = "Painted"
		item.progress = 1
		item.streetSlot = false
		item.version += 1
		MarkAutoPaintedAppearance(item)
		if animateFromBed then
			local origin = ModelPivot(item.model)
			Carry.Static(item, origin, false)
			self.autoOutputSlides[item.id] = {
				kind = "Ramp",
				startedAt = now or workspace:GetServerTimeNow(),
				origin = origin,
				duration = Config.Automation.Line.RampToOutputSeconds,
			}
		else
			self.autoOutputSlides[item.id] = nil
			Carry.Static(item, targetPose, false)
		end
		table.insert(self.autoPaintedVisible, item.id)
	else
		local origin = if animateFromBed and item.model.Parent ~= nil then ModelPivot(item.model) else nil
		self.autoOutputSlides[item.id] = nil
		self.autoPaintedOverflowCount += 1
		if animateFromBed and origin and item.model.Parent ~= nil then
			item.location = "AutoOverflow"
			item.stage = "Painted"
			item.progress = 1
			item.streetSlot = false
			item.version += 1
			MarkAutoPaintedAppearance(item)
			Carry.Static(item, origin, false)
			table.insert(self.autoOverflowSlides, {
				id = item.id,
				model = item.model,
				startedAt = now or workspace:GetServerTimeNow(),
				origin = origin,
				target = Scene.AutoOutputPose(Config.Automation.Line.QueueVisibleLimit),
				duration = Config.Automation.Line.RampToOutputSeconds,
			})
		else
			Carry.Detach(item, false)
			NPC.StopMotion(item)
			self.items[item.id] = nil
			item.model:Destroy()
		end
	end
end
function Manager.IsFacilityUnlocked(self: Manager, facilityId: number): boolean
	return self.unlockedFacilities[facilityId] == true
end
function Manager.IsNearPad(self: Manager, player: Player, facilityId: number): boolean
	local root = self:Root(player)
	local pad = Scene.UnlockPads[facilityId]
	if not root or not pad then
		return false
	end
	local trigger = pad:FindFirstChild("TriggerZone")
	local center = if trigger and trigger:IsA("BasePart") then trigger.Position else pad:GetPivot().Position
	local dx = root.Position.X - center.X
	local dz = root.Position.Z - center.Z
	local dy = math.abs(root.Position.Y - center.Y)
	return (dx * dx + dz * dz) <= Config.Automation.UnlockPad.TriggerRadius * Config.Automation.UnlockPad.TriggerRadius
		and dy <= Config.Automation.UnlockPad.HeightTolerance
end
local function DisableEffectDescendant(descendant: Instance, includeLayerCollector: boolean): (() -> ())?
	if (includeLayerCollector and descendant:IsA("LayerCollector"))
		or descendant:IsA("Light")
		or descendant:IsA("ParticleEmitter")
		or descendant:IsA("Beam")
		or descendant:IsA("Trail")
		or descendant:IsA("Smoke")
		or descendant:IsA("Fire")
		or descendant:IsA("Sparkles")
		or descendant:IsA("Highlight")
	then
		-- 这些实例都具有可写的 Enabled 属性，统一记录和恢复。
		local effect = (descendant :: unknown) :: { Enabled: boolean }
		local enabled = effect.Enabled
		effect.Enabled = false
		return function()
			effect.Enabled = enabled
		end
	end
	return nil
end
local function HideFacilityDescendant(descendant: Instance): (() -> ())?
	if descendant:IsA("BasePart") then
		if descendant.CollisionGroup == Physics.CageWallGroup then return nil end
		local transparency = descendant.Transparency
		local canCollide = descendant.CanCollide
		local canQuery = descendant.CanQuery
		local canTouch = descendant.CanTouch
		descendant.Transparency = 1
		descendant.CanCollide = false
		descendant.CanQuery = false
		descendant.CanTouch = false
		return function()
			descendant.Transparency = transparency
			descendant.CanQuery = canQuery
			descendant.CanCollide = canCollide
			descendant.CanTouch = canTouch
		end
	elseif descendant:IsA("Decal") then
		local transparency = descendant.Transparency
		descendant.Transparency = 1
		return function()
			descendant.Transparency = transparency
		end
	end
	return DisableEffectDescendant(descendant, true)
end
local function DimFacilityLightDescendant(descendant: Instance): (() -> ())?
	if descendant:IsA("BasePart") and descendant.Material == Enum.Material.Neon then
		local material = descendant.Material
		local color = descendant.Color
		descendant.Material = Enum.Material.SmoothPlastic
		descendant.Color = Color3.fromRGB(48, 48, 54)
		return function()
			descendant.Material = material
			descendant.Color = color
		end
	end
	return DisableEffectDescendant(descendant, false)
end
function Manager.InitFacilityWorldState(self: Manager): ()
	if #self.padRestores == 0 then
		for _, pad in Scene.UnlockPads do
			local unlockedAttr = pad:GetAttribute("Unlocked")
			local padStateAttr = pad:GetAttribute("PadState")
			table.insert(self.padRestores, function(): ()
				pad:SetAttribute("Unlocked", unlockedAttr)
				pad:SetAttribute("PadState", padStateAttr)
			end)
			for _, descendant in pad:GetDescendants() do
				if descendant:IsA("BasePart") then
					local trans = descendant.Transparency
					local touch = descendant.CanTouch
					table.insert(self.padRestores, function(): ()
						descendant.Transparency = trans
						descendant.CanTouch = touch
					end)
				elseif descendant:IsA("PointLight") or descendant:IsA("BillboardGui") then
					local enabled = (descendant :: any).Enabled
					table.insert(self.padRestores, function(): ()
						(descendant :: any).Enabled = enabled
					end)
				end
			end
		end
	end
	if #self.coverRestores == 0 and Scene.FastChuteCover then
		local cover = Scene.FastChuteCover
		local unlockedAttr = cover:GetAttribute("Unlocked")
		table.insert(self.coverRestores, function(): ()
			cover:SetAttribute("Unlocked", unlockedAttr)
		end)
		for _, descendant in cover:GetDescendants() do
			if descendant:IsA("BasePart") then
				local trans = descendant.Transparency
				local col = descendant.CanCollide
				local qry = descendant.CanQuery
				local tch = descendant.CanTouch
				table.insert(self.coverRestores, function(): ()
					descendant.Transparency = trans
					descendant.CanCollide = col
					descendant.CanQuery = qry
					descendant.CanTouch = tch
				end)
			elseif descendant:IsA("BillboardGui") or descendant:IsA("SurfaceGui") then
				local enabled = (descendant :: any).Enabled
				table.insert(self.coverRestores, function(): ()
					(descendant :: any).Enabled = enabled
				end)
			end
		end
	end
	Scene.SetChuteBarriersEnabled(self:IsFacilityUnlocked(FacilityId.FastChute))
	for facilityId, model in FacilityModels do
		if model and not self:IsFacilityUnlocked(facilityId) then
			local restoreDescendants = {}
			for _, descendant in model:GetDescendants() do
				local restore = HideFacilityDescendant(descendant)
				if restore then
					table.insert(restoreDescendants, restore)
				end
			end
			self.hiddenFacilities[model] = restoreDescendants
			model:SetAttribute("Unlocked", false)
		end
	end
	for facilityId, folder in Scene.FacilityLights do
		if self:IsFacilityUnlocked(facilityId) then
			folder:SetAttribute("Unlocked", true)
		else
			local restoreDescendants = {}
			for _, descendant in folder:GetDescendants() do
				local restore = DimFacilityLightDescendant(descendant)
				if restore then
					table.insert(restoreDescendants, restore)
				end
			end
			self.dimmedFacilityLights[facilityId] = restoreDescendants
			folder:SetAttribute("Unlocked", false)
		end
	end
end
function Manager.ApplyFacilityWorldState(self: Manager, facilityId: number): ()
	local pad = Scene.UnlockPads[facilityId]
	if pad then
		pad:SetAttribute("Unlocked", true)
		pad:SetAttribute("PadState", "Unlocked")
		for _, descendant in pad:GetDescendants() do
			if descendant:IsA("BasePart") then
				descendant.CanTouch = false
				if descendant.Name == "OuterRim" or descendant.Name == "GlowRing" or descendant.Name == "InnerDisc" or descendant.Name == "CenterGlyph" then
					descendant.Transparency = 1
				end
			elseif descendant:IsA("PointLight") then
				descendant.Enabled = false
			elseif descendant:IsA("BillboardGui") then
				descendant.Enabled = false
			end
		end
	end
	local model = FacilityModels[if facilityId == FacilityId.Brute2 then FacilityId.Brute1 else facilityId]
	if model then
		local restoreDescendants = self.hiddenFacilities[model]
		if restoreDescendants then
			self.hiddenFacilities[model] = nil
			for _, restore in restoreDescendants do
				restore()
			end
		end
		model:SetAttribute("Unlocked", true)
	end
	local lightFolder = Scene.FacilityLights[facilityId]
	if lightFolder then
		local restoreLights = self.dimmedFacilityLights[facilityId]
		if restoreLights then
			self.dimmedFacilityLights[facilityId] = nil
			for _, restore in restoreLights do
				restore()
			end
		end
		lightFolder:SetAttribute("Unlocked", true)
	end
	if facilityId == FacilityId.FastChute then
		Scene.SetChuteBarriersEnabled(true)
		local cover = Scene.FastChuteCover
		if cover then
			cover:SetAttribute("Unlocked", true)
			for _, descendant in cover:GetDescendants() do
				if descendant:IsA("BasePart") then
					descendant.CanCollide = false
					descendant.CanQuery = false
					descendant.CanTouch = false
					descendant.Transparency = 1
				elseif descendant:IsA("BillboardGui") then
					descendant.Enabled = false
				elseif descendant:IsA("SurfaceGui") then
					descendant.Enabled = false
				end
			end
		end
	elseif facilityId == FacilityId.Brute1 or facilityId == FacilityId.Brute2 or facilityId == FacilityId.AutoClerk then
		local state = self:EnsureAgents()
		AutomationAgents.SyncUnlocked(state, workspace:GetServerTimeNow())
	end
end
function Manager.EnsureAgents(self: Manager): AutomationAgents.State
	local state = self.agents
	if state and not state.destroyed then
		return state
	end
	local created = AutomationAgents.New({
		runtime = self.runtime,
		scope = self.scope,
		items = self.items,
		stationVersions = self.stationVersions,
		isUnlocked = function(facilityId: number): boolean
			return self:IsFacilityUnlocked(facilityId)
		end,
		getBruteLevels = function(variant: number): { [string]: number }?
			return self.bruteUpgrades[variant]
		end,
		getAutoShelfCount = function(): number
			return self.autoShelfCount
		end,
		takeAutoShelf = function(): number
			local count = self.autoShelfCount
			if count <= 0 then
				return 0
			end
			self.autoShelfCount = 0
			self.autoShelfTakeSerial += 1
			self:SyncAutoShelfVisible()
			return count
		end,
		payPotionSale = function(count: number, warnIfBlocked: boolean): boolean
			return self:PayPotionSale(count, warnIfBlocked)
		end,
		pushChuteItem = function(item: Types.Item): ()
			self:PushChuteItem(item, false)
		end,
		stepAutomation = function(now: number): boolean
			return self:StepAutomation(now)
		end,
		changed = function(): ()
			self:Changed()
		end,
	})
	self.agents = created
	return created
end
function Manager.StepAutomationAgents(self: Manager, now: number): boolean
	if self.agents == nil and not (self:IsFacilityUnlocked(FacilityId.Brute1) or self:IsFacilityUnlocked(FacilityId.Brute2) or self:IsFacilityUnlocked(FacilityId.AutoClerk)) then
		return false
	end
	local state = self:EnsureAgents()
	return AutomationAgents.Step(state, now)
end
local function ChutePartSpeed(part: BasePart): number
	local ok, velocity = pcall(function(): Vector3
		return part.AssemblyLinearVelocity
	end)
	return if ok and typeof(velocity) == "Vector3" then velocity.Magnitude else 0
end
local function IsChuteItemReadyForAutoRune(item: Types.Item, now: number): boolean
	if item.model.Parent == nil then
		return false
	end
	local physicsMode = item.model:GetAttribute("PhysicsMode")
	if physicsMode == "CageStatic" then
		if item.poolToss ~= nil then
			return false
		end
		local arriveAt = math.max(item.chuteEnteredAt or 0, if item.cageState then item.cageState.arriveAt else 0)
		return now >= arriveAt + Config.Automation.Line.ChuteDwellSeconds
	end
	local enteredAt = item.chuteEnteredAt or 0
	if now - enteredAt >= Config.Automation.Line.ChuteMaxSettleWaitSeconds then
		return true
	end
	local asleep = physicsMode == "CageSleep"
	local torso = item.model:FindFirstChild("UpperTorso") or item.model.PrimaryPart
	if not torso or not torso:IsA("BasePart") then
		item.chuteSettledSince = item.chuteSettledSince or now
		return now - (item.chuteSettledSince :: number) >= Config.Automation.Line.ChuteDwellSeconds
	end
	local speed = if asleep then 0 else ChutePartSpeed(torso)
	local nearFloor = asleep or torso.Position.Y <= Scene.ChuteFloorTopY() + 4.5
	if speed <= Config.Automation.Line.ChuteSettleSpeed and nearFloor then
		item.chuteSettledSince = item.chuteSettledSince or now
	else
		item.chuteSettledSince = nil
	end
	return item.chuteSettledSince ~= nil and (now - (item.chuteSettledSince :: number)) >= Config.Automation.Line.ChuteDwellSeconds
end
function Manager.TakeReadyChuteItem(self: Manager, now: number): Types.Item?
	for index = #self.chuteVisible, 1, -1 do
		if self.items[self.chuteVisible[index]] == nil then
			table.remove(self.chuteVisible, index)
		end
	end
	if #self.chuteVisible == 0 and self.chuteOverflowCount > 0 then
		self:ReplenishChuteVisible()
	end
	for index, id in self.chuteVisible do
		local item = self.items[id]
		if item and IsChuteItemReadyForAutoRune(item, now) then
			local removedPos = BodyPosition(item)
			table.remove(self.chuteVisible, index)
			if Config.Processing.Storage.KinematicCageEnabled then
				RemoveFromCageAndCollapse(self, "Chute", id, now)
			elseif removedPos then
				WakeCageAbove(self, "Chute", removedPos, now)
			end
			self:ReplenishChuteVisible()
			return item
		end
	end
	return nil
end
local function BeginAutoTransfer(self: Manager, item: Types.Item?, now: number): ()
	self.autoSmelterItemId = if item then item.id else HttpService:GenerateGUID(false)
	local fromOutput = item == nil or item.location == "AutoOutput"
	local origin = Scene.AutoOutputPose(1)
	if item then
		self.autoOutputSlides[item.id] = nil
		origin = ModelPivot(item.model)
		item.location = "AutoSmelter"
		item.stage = "Painted"
		item.progress = 1
		item.streetSlot = false
		item.version += 1
		MarkAutoPaintedAppearance(item)
	end
	self.autoTransfer = { startedAt = now, origin = origin, fromOutput = fromOutput }
end
local function SyncAutoIntakeSlots(self: Manager, now: number): boolean
	local changed = false
	for index = #self.autoIntakeQueue, 1, -1 do
		local id = self.autoIntakeQueue[index]
		local item = self.items[id]
		if not item or item.model.Parent == nil or item.location ~= "AutoIntake" then
			table.remove(self.autoIntakeQueue, index)
			self.autoIntakeSlides[id] = nil
			changed = true
		end
	end
	for index, id in self.autoIntakeQueue do
		local item = self.items[id]
		if not item then
			continue
		end
		local slide = self.autoIntakeSlides[id]
		if slide then
			if slide.kind == "Entry" then
				slide.slot = index
				continue
			elseif slide.kind == "Shift" and slide.slot == index then
				continue
			end
		end
		local target = Scene.AutoIntakeSlotPose(index)
		local currentPivot = ModelPivot(item.model)
		if (currentPivot.Position - target.Position).Magnitude > 0.05 then
			self.autoIntakeSlides[id] = {
				kind = "Shift",
				slot = index,
				startedAt = now,
				origin = currentPivot,
				duration = Config.Automation.Line.IntakeShiftSeconds,
			}
		else
			self.autoIntakeSlides[id] = nil
		end
	end
	return changed
end
local function FillAutoIntakeQueue(self: Manager, now: number): boolean
	if not self:IsFacilityUnlocked(GameData.FacilityId.AutoRune) then
		return false
	end
	local changed = SyncAutoIntakeSlots(self, now)
	while #self.autoIntakeQueue < Config.Automation.Line.IntakeQueueLimit and self:ChuteCount() > 0 do
		local nextItem = self:TakeReadyChuteItem(now)
		if not nextItem then
			break
		end
		local model = nextItem.model
		local origin = ModelPivot(model)
		nextItem.location = "AutoIntake"
		nextItem.stage = "Unpainted"
		nextItem.chuteEnteredAt = nil
		nextItem.chuteSettledSince = nil
		nextItem.version += 1
		Carry.Static(nextItem, origin, false)
		table.insert(self.autoIntakeQueue, nextItem.id)
		self.autoIntakeSlides[nextItem.id] = {
			kind = "Entry",
			slot = #self.autoIntakeQueue,
			startedAt = now,
			origin = origin,
			duration = Config.Automation.Line.IntakeEntrySeconds,
		}
		changed = true
	end
	return changed
end
local function AdvanceAutoIntakeSlides(self: Manager, now: number): ()
	for index, id in self.autoIntakeQueue do
		local slide = self.autoIntakeSlides[id]
		if not slide then
			continue
		end
		local item = self.items[id]
		if not item or item.model.Parent == nil then
			self.autoIntakeSlides[id] = nil
			continue
		end
		local target = Scene.AutoIntakeSlotPose(index)
		local duration = math.max(slide.duration, 1e-3)
		local alpha = math.clamp((now - slide.startedAt) / duration, 0, 1)
		local pose: CFrame
		if alpha >= 1 then
			pose = target
			self.autoIntakeSlides[id] = nil
		elseif slide.kind == "Entry" then
			pose = Scene.AutoIntakeEntryPose(alpha, slide.origin, target)
		else
			local eased = alpha * alpha * (3 - 2 * alpha)
			pose = slide.origin:Lerp(target, eased)
		end
		local model = item.model
		model:PivotTo(pose)
	end
end
local function AdvanceAutoRuneIntake(self: Manager, now: number): ()
	local intake = self.autoRuneIntake
	local id = self.autoRuneItemId
	local item = if intake and id then self.items[id] else nil
	if not intake or not item or item.model.Parent == nil then
		self.autoRuneIntake = nil
		return
	end
	local duration = math.max(Config.Automation.Line.RuneIntakeSeconds, 1e-3)
	local alpha = math.clamp((now - intake.startedAt) / duration, 0, 1)
	local bed = Scene.AutoRunePose()
	local pose: CFrame
	if alpha >= 1 then
		pose = bed
		self.autoRuneIntake = nil
	else
		pose = Scene.AutoIntakePose(alpha, intake.origin, bed, intake.fromQueue)
	end
	local model = item.model
	model:PivotTo(pose)
end
local function AdvanceAutoOutputSlides(self: Manager, now: number): boolean
	local changed = false
	for index, id in self.autoPaintedVisible do
		local slide = self.autoOutputSlides[id]
		if not slide then
			continue
		end
		local item = self.items[id]
		if not item or item.model.Parent == nil then
			self.autoOutputSlides[id] = nil
			continue
		end
		local target = Scene.AutoOutputPose(index)
		local duration = math.max(slide.duration, 1e-3)
		local alpha = math.clamp((now - slide.startedAt) / duration, 0, 1)
		local pose: CFrame
		if alpha >= 1 then
			pose = target
			self.autoOutputSlides[id] = nil
		elseif slide.kind == "Ramp" then
			pose = Scene.AutoRampPose(alpha, slide.origin, target)
		else
			local eased = alpha * alpha * (3 - 2 * alpha)
			pose = slide.origin:Lerp(target, eased)
		end
		local model = item.model
		model:PivotTo(pose)
	end
	for index = #self.autoOverflowSlides, 1, -1 do
		local slide = self.autoOverflowSlides[index]
		local duration = math.max(slide.duration, 1e-3)
		local alpha = math.clamp((now - slide.startedAt) / duration, 0, 1)
		if alpha >= 1 or slide.model.Parent == nil then
			local item = self.items[slide.id]
			if item then
				Carry.Detach(item, false)
				NPC.StopMotion(item)
				self.items[slide.id] = nil
			end
			if slide.model.Parent ~= nil then
				slide.model:Destroy()
			end
			table.remove(self.autoOverflowSlides, index)
			changed = true
		else
			local model = slide.model
			model:PivotTo(Scene.AutoRampPose(alpha, slide.origin, slide.target))
		end
	end
	return changed
end
local function AdvanceAutoTransfer(self: Manager, now: number): boolean
	local transfer = self.autoTransfer
	if not transfer then return false end
	local elapsed = math.max(0, now - transfer.startedAt)
	local toPass = if transfer.fromOutput then Config.Automation.Line.TransferAlignSeconds else Config.Automation.Line.TransferToPassSeconds
	local lightEnd = toPass + Config.Automation.Line.TransferLightSeconds
	local arrival = lightEnd + Config.Automation.Line.TransferToFurnaceSeconds
	local _, _, pass, inlet = Scene.AutoTransferPoses()
	local furnace = Scene.AutoSmelterPose()
	local pose = furnace
	if elapsed < toPass then
		local alpha = elapsed / toPass
		if transfer.fromOutput then
			pose = transfer.origin:Lerp(pass, alpha)
		else
			pose = Scene.AutoRampPose(alpha, transfer.origin, pass)
		end
	elseif elapsed < lightEnd then
		pose = pass
	elseif elapsed < arrival then
		local alpha = (elapsed - lightEnd) / Config.Automation.Line.TransferToFurnaceSeconds
		pose = if alpha < 0.8 then pass:Lerp(inlet, alpha / 0.8) else inlet:Lerp(furnace, (alpha - 0.8) / 0.2)
	end
	Scene.SetAutoTransferLight(elapsed >= toPass and elapsed < lightEnd)
	local id = self.autoSmelterItemId
	local item = if id then self.items[id] else nil
	if item then
		local model = item.model
		model:PivotTo(pose)
	end
	if elapsed < arrival then return false end
	self.autoTransfer = nil
	self.autoSmelterEnds = transfer.startedAt + arrival + Config.Automation.Line.SmelterSeconds
	if item then
		item.stage = "Converting"
		item.version += 1
	end
	return true
end
function Manager.StepAutomation(self: Manager, now: number): boolean
	local changed = false
	AdvanceAutoIntakeSlides(self, now)
	AdvanceAutoRuneIntake(self, now)
	changed = AdvanceAutoOutputSlides(self, now) or changed
	if self:IsFacilityUnlocked(GameData.FacilityId.AutoRune) then
		changed = FillAutoIntakeQueue(self, now) or changed
		if self.autoRuneItemId ~= nil and now >= self.autoRuneEnds then
			AdvanceAutoRuneVisual(self, now)
			local doneId = self.autoRuneItemId
			self.autoRuneItemId = nil
			self.autoRuneIntake = nil
			self.autoRuneEnds = 0
			self.autoRuneSegments = nil
			self.autoRuneCursor = 0
			local doneItem = self.items[doneId]
			if doneItem and self:IsFacilityUnlocked(FacilityId.AutoSmelter)
				and self.autoSmelterItemId == nil and self:AutoPaintedCount() == 0
			then
				local bedPose = Scene.AutoRunePose()
				local model = doneItem.model
				model:PivotTo(bedPose)
				BeginAutoTransfer(self, doneItem, now)
			elseif doneItem then
				local bedPose = Scene.AutoRunePose()
				local model = doneItem.model
				model:PivotTo(bedPose)
				self:PushAutoPaintedItem(doneItem, now, true)
			elseif #self.autoPaintedVisible < Config.Automation.Line.QueueVisibleLimit then
				local created = self:SpawnAutoPaintedBody()
				if created then
					table.insert(self.autoPaintedVisible, created.id)
				else
					self.autoPaintedOverflowCount += 1
				end
			else
				self.autoPaintedOverflowCount += 1
			end
			changed = true
		elseif self.autoRuneItemId ~= nil then
			AdvanceAutoRuneVisual(self, now)
		end
		if self.autoRuneItemId == nil then
			local frontId = self.autoIntakeQueue[1]
			local frontSlide = if frontId then self.autoIntakeSlides[frontId] else nil
			local nextItem = if frontId and (not frontSlide or frontSlide.kind ~= "Entry") then self.items[frontId] else nil
			if nextItem and nextItem.model.Parent ~= nil then
				table.remove(self.autoIntakeQueue, 1)
				self.autoIntakeSlides[nextItem.id] = nil
				SyncAutoIntakeSlots(self, now)
				FillAutoIntakeQueue(self, now)
				local model = nextItem.model
				local origin = ModelPivot(model)
				local bedPose = Scene.AutoRunePose()
				self.autoRuneItemId = nextItem.id
				self.autoRuneEnds = now + Config.Automation.Line.RuneSeconds
				nextItem.location = "AutoRune"
				nextItem.stage = "Painting"
				nextItem.chuteEnteredAt = nil
				nextItem.chuteSettledSince = nil
				nextItem.version += 1
				nextItem.totemId = nextItem.totemId or RuneTotemConfig.GetDefaultId()
				-- 先以绘画床平躺姿态生成符文落印点位，再恢复起点做滑入过渡。
				Carry.Static(nextItem, bedPose, false)
				self.autoRuneSegments = AutoRunePattern.Build(model, nextItem.totemId)
				model:PivotTo(origin)
				self.autoRuneIntake = { startedAt = now, origin = origin, fromQueue = true }
				self.autoRuneCursor = 0
				AdvanceAutoRuneVisual(self, now)
				changed = true
			elseif #self.autoIntakeQueue == 0 and #self.chuteVisible == 0 and self.chuteOverflowCount > 0 then
				self.chuteOverflowCount -= 1
				self.autoRuneItemId = HttpService:GenerateGUID(false)
				self.autoRuneIntake = nil
				self.autoRuneEnds = now + Config.Automation.Line.RuneSeconds
				self.autoRuneSegments = nil
				self.autoRuneCursor = 0
				changed = true
			end
		end
	end
	if self:IsFacilityUnlocked(GameData.FacilityId.AutoSmelter) then
		changed = AdvanceAutoTransfer(self, now) or changed
		if self.autoSmelterItemId ~= nil and self.autoTransfer == nil and now >= self.autoSmelterEnds then
			local doneId = self.autoSmelterItemId
			self.autoSmelterItemId = nil
			self.autoSmelterEnds = 0
			local doneItem = self.items[doneId]
			if doneItem then
				self.items[doneId] = nil
				doneItem.model:Destroy()
			end
			self.autoShelfCount += 1
			self:SyncAutoShelfVisible()
			changed = true
		end
		if self.autoSmelterItemId == nil and self:AutoPaintedCount() > 0 then
			local nextItem = self:PeekAutoPaintedItem()
			if nextItem then
				table.remove(self.autoPaintedVisible, 1)
				self:ReplenishAutoPaintedVisible(now)
				BeginAutoTransfer(self, nextItem, now)
				changed = true
			elseif self.autoPaintedOverflowCount > 0 then
				TakeAutoPaintedOverflow(self)
				BeginAutoTransfer(self, nil, now)
				changed = true
			end
		end
	end
	return changed
end
function Manager.TryUnlockFacility(self: Manager, player: Player, facilityId: number): boolean
	if self.closing or self.unlockedFacilities[facilityId] or self.unlockLocks[facilityId] then
		return false
	end
	local def = GameData.GetFacility(facilityId)
	if not def then
		return false
	end
	local record = self.players[player]
	if not record or record.closing or not self.data.IsActive(player) then
		return false
	end
	if not AutomationRules.ArePrerequisitesMet(facilityId, self.unlockedFacilities) then
		return false
	end
	if not self:IsNearPad(player, facilityId) then
		return false
	end
	self.unlockLocks[facilityId] = true
	if self.unlockedFacilities[facilityId] then
		self.unlockLocks[facilityId] = nil
		return false
	end
	local canSpend = self.data.CanSpendCoins
	local hasCoins = if canSpend then canSpend(player, def.cost) else Info.CanSpendCoins(player, def.cost)
	if not hasCoins then
		self.unlockLocks[facilityId] = nil
		return false
	end
	local paid = if self.data.TrySpendCoins
		then self.data.TrySpendCoins(player, def.cost)
		elseif self.data.SpendCoins then self.data.SpendCoins(player, def.cost)
		else Info.TrySpendCoins(player, def.cost)
	if not paid then
		self.unlockLocks[facilityId] = nil
		return false
	end
	self.unlockedFacilities[facilityId] = true
	self:ApplyFacilityWorldState(facilityId)
	self.unlockLocks[facilityId] = nil
	local okName, displayName = pcall(function(): string
		return player.DisplayName
	end)
	local actorName = if okName and typeof(displayName) == "string" and displayName ~= "" then displayName else player.Name
	Net.Broadcast({
		kind = "Message",
		textId = "FacilityUnlocked",
		textArgs = { actorName, def.name_t },
	})
	self:StepAutomation(workspace:GetServerTimeNow())
	self:Changed()
	return true
end
function Manager.Snapshot(self: Manager): Types.Snapshot
	local shelfItems: { [string]: CFrame } = {}
	for quality, ids in self.shelfVisible do
		for slot, id in ids do
			shelfItems[id] = Scene.ShelfPose(quality, slot)
		end
	end
	local autoShelfItems: { [string]: CFrame } = {}
	for slot, id in self.autoShelfVisible do
		autoShelfItems[id] = Scene.AutoShelfPose(slot)
	end
	local list: { Types.ItemView } = {}
	for _, item in self.items do
		if item.location == "Shelf" or item.location == "Toolbar" then continue end
		table.insert(list, {
			id = item.id,
			kind = item.kind,
			stage = item.stage,
			location = item.location,
			version = item.version,
			model = item.model,
			hits = item.hits,
			hp = item.hp,
			maxHp = item.maxHp,
			fall = item.fall,
			progress = item.progress,
			holder = if item.holder then item.holder.UserId else nil,
			carryOrder = item.carryOrder,
			paintSlot = item.paintSlot,
			paintArrival = item.paintArrival,
			visualCount = if item.visualState then item.visualState.count else 0,
			paintFlipped = item.paintFlipped == true,
			totemId = item.totemId,
			flyEnds = item.flyEnds,
			convertEnds = item.convertEnds,
			toss = if item.poolToss then {
				from = item.poolToss.from,
				target = item.poolToss.target,
				started = item.poolToss.started,
				owner = item.poolToss.owner,
				kind = item.poolToss.kind,
				velocity = item.poolToss.velocity,
				duration = item.poolToss.duration,
				chuteDropFrom = item.poolToss.chuteDropFrom,
				releaseRotation = item.poolToss.releaseRotation,
				segments = item.poolToss.segments,
				arriveAt = item.poolToss.arriveAt,
				destKind = item.poolToss.destKind,
				kinematic = item.poolToss.kinematic,
				poseSeed = item.poolToss.poseSeed,
				overflowRecycle = item.poolToss.overflowRecycle,
				spin = item.poolToss.spin,
			} else nil,
			cageState = if item.cageState then {
				cage = item.cageState.cage,
				slotCFrame = item.cageState.slotCFrame,
				poseSeed = item.cageState.poseSeed,
				arriveAt = item.cageState.arriveAt,
				floorTopY = item.cageState.floorTopY,
				preservePose = item.cageState.preservePose,
				overflowRecycle = item.cageState.overflowRecycle,
				drop = item.cageState.drop,
			} else nil,
			altarToss = if item.altarToss then {
				from = item.altarToss.from,
				mouth = item.altarToss.mouth,
				rest = item.altarToss.rest,
				started = item.altarToss.started,
				flightStarts = item.altarToss.flightStarts,
				landEnds = item.altarToss.landEnds,
			} else nil,
			altarTossStarted = if item.altarToss then item.altarToss.started else nil,
		})
	end
	local body = if self.tableId then self.items[self.tableId] else nil
	local altarId, altarEnds = self:AltarSummary()
	self.altarId, self.altarEnds = altarId, altarEnds
	return {
		revision = self.revision,
		paintOrientation = if body then body.paintOrientation else nil,
		paintFlipped = if body then body.paintFlipped == true else false,
		bodyPose = if body then body.poseBody else nil,
		stationVersions = table.clone(self.stationVersions),
		items = list,
		pool = self:PoolCount(),
		shelf = self:ShelfCount(),
		shelfItems = shelfItems,
		tableId = self.tableId,
		altarId = self.altarId,
		altarEnds = self.altarEnds,
		painter = if self.paint then self.paint.player.UserId else nil,
		session = if self.paint then self.paint.token else nil,
		unlockedFacilities = (function(): { [number]: boolean }
			local copy: { [number]: boolean } = {}
			for _, facility in GameData.GetAllFacilities() do
				copy[facility.id] = self.unlockedFacilities[facility.id] == true
			end
			return copy
		end)(),
		chuteQueue = self:ChuteCount(),
		autoPaintedQueue = self:AutoPaintedCount(),
		autoShelfCount = self:AutoShelfCount(),
		autoShelfItems = autoShelfItems,
		autoRuneEnds = self.autoRuneEnds,
		autoSmelterEnds = self.autoSmelterEnds,
		bruteUpgrades = BruteRules.CloneState(self.bruteUpgrades),
	}
end
function Manager.Changed(self: Manager, altarOutput: Types.AltarOutput?): ()
	for player, record in self.players do
		player:SetAttribute("CarryBodyCount", self:CarryCount(player, record))
	end
	local _, _, altarKey = self:AltarSummary()
	local keys: { [string]: string } = {
		Pool = table.concat(self.pool, ",") .. "#" .. tostring(self.poolOverflowCount),
		Table = (self.tableId or "") .. (if self.paint then self.paint.token else ""),
		Altar = altarKey,
		Shelf = self:ShelfKey(),
		Chute = if self.unlockedFacilities[GameData.FacilityId.FastChute] then "1" else "0",
		ChutePickup = (if self:ChuteCount() > 0 then "ready:" else "empty:") .. tostring(self.chuteTakeSerial),
		AutoOutput = (if self:AutoPaintedCount() > 0 then "ready:" else "empty:") .. tostring(self.autoOutputTakeSerial),
		AutoShelf = (if self.autoShelfCount > 0 then "ready:" else "empty:") .. tostring(self.autoShelfTakeSerial),
	}
	for name, key in keys do
		if self.stationKeys[name] ~= key then
			self.stationKeys[name] = key
			self.stationVersions[name] += 1
		end
	end
	self.revision += 1
	self.replication:Broadcast(self:Snapshot(), altarOutput)
	FlushAutoRuneVisuals(self)
end
function Manager.Tell(_self: Manager, player: Player, textId: GameTexts.TextId, args: {string}?): ()
	Net.FireNotify(player, { kind = "Message", textId = textId, textArgs = args })
end
function Manager.Carried(self: Manager, player: Player): { Types.Item }
	local list: { Types.Item } = {}
	for _, item in self.items do
		if item.holder == player and item.kind == "Body" then
			table.insert(list, item)
		end
	end
	table.sort(list, function(a: Types.Item, b: Types.Item): boolean
		local left, right = a.carryOrder or 0, b.carryOrder or 0
		if left ~= right then
			return left > right
		end
		return a.id < b.id
	end)
	return list
end
function Manager.CarryCount(self: Manager, player: Player, record: PlayerRecord?): number
	local owner = record or self.players[player]
	local count = if owner then owner.carryOverflowCount else 0
	for _, item in self.items do
		if item.holder == player and item.kind == "Body" then count += 1 end
	end
	return count
end
function Manager.TakeBody(self: Manager, player: Player, item: Types.Item): boolean
	local record = self.players[player]
	local stack = self:Carried(player)
	local count = #stack + (if record then record.carryOverflowCount else 0)
	local carryLevel = if record then record.levels.carryTool else 1
	local capacity = PersonalRules.GetCarryTier(carryLevel).capacity
	if count >= capacity or self:ShoulderOccupied(player) then
		self:Tell(player, "HandsFull")
		return false
	end
	if #stack < Config.Player.Interaction.CarryVisibleLimit then
		if not Carry.Take(item, player, #stack, carryLevel) then return false end
		self:Restack(player)
		return true
	end
	-- The virtual count represents fresh white bodies. Keep bodies with rune data as entities.
	if not record or item.stage == "Painted" or item.progress > 0 or item.visualState or not self:Root(player) then
		self:Tell(player, "HandsFull")
		return false
	end
	Carry.Detach(item, false)
	NPC.StopMotion(item)
	self.items[item.id] = nil
	item.model:Destroy()
	record.carryOverflowCount += 1
	return true
end
function Manager.Held(self: Manager, player: Player): Types.Item?
	local carried = self:Carried(player)
	if carried[1] then
		return carried[1]
	end
	for _, item in self.items do
		if item.holder == player then
			return item
		end
	end
	return nil
end
function Manager.ShoulderOccupied(self: Manager, player: Player): boolean
	for _, item in self.items do
		if item.holder == player and item.kind ~= "Body" then
			return true
		end
	end
	return false
end
function Manager.HasOtherBodies(self: Manager, player: Player, except: Types.Item): boolean
	local record = self.players[player]
	if record and record.carryOverflowCount > 0 then return true end
	for _, item in self.items do
		if item ~= except and item.holder == player and item.kind == "Body" then
			return true
		end
	end
	return false
end
function Manager.Restack(self: Manager, player: Player, replenish: boolean?): ()
	local stack = self:Carried(player)
	local record = self.players[player]
	local carryLevel = if record then record.levels.carryTool else 1
	local root = self:Root(player)
	if record and root and replenish ~= false then
		while #stack < Config.Player.Interaction.CarryVisibleLimit and record.carryOverflowCount > 0 do
			local item = CreateStationBody(self, "Ground", "Unpainted", root.CFrame)
			if not item then break end
			if not Carry.Take(item, player, #stack, carryLevel) then
				self.items[item.id] = nil
				item.model:Destroy()
				break
			end
			record.carryOverflowCount -= 1
			table.insert(stack, 1, item)
		end
	end
	if #stack == 0 then return end
	local bottomUp: { Types.Item } = {}
	for index = #stack, 1, -1 do
		table.insert(bottomUp, stack[index])
	end
	Carry.Restack(bottomUp, carryLevel)
end
function Manager.CanReachItem(self: Manager, player: Player, item: Types.Item, range: number): boolean
	local playerRoot = self:Root(player)
	local itemRoot = item.model.PrimaryPart
	if not playerRoot or not itemRoot then
		return false
	end
	local distance = (playerRoot.Position - itemRoot.Position).Magnitude
	local torso = item.model:FindFirstChild("UpperTorso")
	if torso and torso:IsA("BasePart") then
		distance = math.min(distance, (playerRoot.Position - torso.Position).Magnitude)
	end
	return distance <= range
end
function Manager.PickUpItem(self: Manager, player: Player, id: string, version: number?): boolean
	local item = self.items[id]
	if not item or item.version ~= version then
		self:Tell(player, "ItemChanged")
		return false
	end
	local isBody = item.kind == "Body"
	if item.holder then
		self:Tell(player, "ItemUnavailable")
		return false
	end
	if (isBody and self:ShoulderOccupied(player)) or (not isBody and (self:CarryCount(player) > 0 or self:Held(player))) then
		self:Tell(player, "HandsFull")
		return false
	end

	local location = item.location
	local queue: { string }? = nil
	if isBody and location == "Pool" then
		queue = self.pool
	elseif isBody and location == "Chute" then
		queue = self.chuteVisible
	end
	local queueIndex = if queue and not item.poolToss then table.find(queue, id) else nil
	local reachable = queueIndex ~= nil or location == "Ground" or (location == "Street" and item.hits >= Config.Npc.Street.StunHits)
	local pickupRange = Config.Player.Interaction.Range + (Config.Player.Interaction.PickupServerRangeBuffer or 0)
	if not reachable or not self:CanReachItem(player, item, pickupRange) then
		self:Tell(player, "ItemUnavailable")
		return false
	end
	if not isBody then return Carry.Take(item, player) end
	local removedPos = if queue and queueIndex then BodyPosition(item) else nil
	if not self:TakeBody(player, item) then return false end
	if queue and queueIndex then
		table.remove(queue, queueIndex)
		if Config.Processing.Storage.KinematicCageEnabled and (location == "Pool" or location == "Chute") then
			RemoveFromCageAndCollapse(self, location :: ("Pool" | "Chute"), id, workspace:GetServerTimeNow())
		elseif removedPos then
			WakeCageAbove(self, location, removedPos, workspace:GetServerTimeNow())
		end
		if location == "Pool" then
			self:ReplenishPoolVisible()
		else
			self.chuteTakeSerial += 1
			self:ReplenishChuteVisible()
		end
	end
	return true
end
function Manager.Near(self: Manager, player: Player, position: Vector3, range: number, target: Model?, ignored: Instance?): boolean
	local root = self:Root(player)
	local char = player.Character
	return root ~= nil and char ~= nil and (root.Position - position).Magnitude <= range and Scene.Visible(char, position, target, ignored)
end
function Manager.ShelfCount(self: Manager): number
	local count = 0
	for _, amount in self.shelfCounts do
		count += amount
	end
	return count
end
function Manager.QualityCount(self: Manager, quality: number): number
	return self.shelfCounts[quality] or 0
end
function Manager.ShelfKey(self: Manager): string
	local qualities: { number } = {}
	for quality, amount in self.shelfCounts do
		if amount > 0 then
			table.insert(qualities, quality)
		end
	end
	table.sort(qualities)
	local parts: { string } = {}
	for _, quality in qualities do
		local count = self.shelfCounts[quality] or 0
		local visible = self.shelfVisible[quality]
		table.insert(parts, tostring(quality) .. ":" .. tostring(count) .. ":" .. (if visible then table.concat(visible, ",") else ""))
	end
	return table.concat(parts, ";")
end
function Manager.LaunchToAltar(self: Manager, item: Types.Item, started: number?): ()
	local now = started or workspace:GetServerTimeNow()
	local fromTable = item.location == "Table"
	item.stage = "Converting"
	item.location = "Altar"
	item.flyEnds = nil
	item.convertEnds = nil
	item.altarHeld = false
	item.version += 1
	if self.tableId == item.id then self.tableId = nil end
	if item.kind == "Body" then
		BodyPlacementMarkers.RestoreModel(item.model)
	end
	local holder = item.holder
	local keep = holder ~= nil and self:HasOtherBodies(holder, item)
	Carry.BeginAltarToss(item, fromTable, now, not keep)
	if holder and keep then
		self:Restack(holder)
	end
end
function Manager.SpawnAltarPotion(self: Manager, item: Types.Item): string?
	local quality = Config.Player.Economy.DefaultPotionQuality
	item.model:Destroy()
	self.items[item.id] = nil
	self.shelfCounts[quality] = (self.shelfCounts[quality] or 0) + 1
	local visible = self.shelfVisible[quality]
	if not visible then
		visible = {}
		self.shelfVisible[quality] = visible
	end
	if #visible < Config.Processing.Storage.ShelfVisibleLimit then
		local id = HttpService:GenerateGUID(false)
		table.insert(visible, id)
		return id
	end
	return nil
end
local function BatchIds(session: PaintSession): { string }
	local ids = {}
	for _, body in ipairs(session.batch or {}) do
		table.insert(ids, body.id)
	end
	return ids
end

local function SyncBatchPose(session: PaintSession, item: Types.Item): ()
	local frames = item.poseBody
	if not frames then return end
	for index, body in ipairs(session.batch or {}) do
		if body.model.Parent then
			local slot = index + 1
			local spec = Scene.TableSlot(slot)
			if spec.bodyPose then
				local _, resolvedPose = BodyPlacementMarkers.ResolveForModel(body.model, spec)
				local slotGeo = PaintRotation.Create(body.model, resolvedPose or spec.bodyPose)
				BodyPlacementMarkers.ApplyToModel(body.model, spec, session.orientation, slotGeo)
			else
				local slotPivot = PaintRotation.Pose(spec.pose, session.geometry, session.orientation)
				BodyPose.Apply(body.model, slotPivot, frames)
			end
		end
	end
end

local function ReturnBatchBody(self: Manager, body: Types.Item): ()
	BodyPlacementMarkers.RestoreModel(body.model)
	body.paintSlot = nil
	body.visualState = nil
	body.location, body.stage = "Pool", "Unpainted"
	body.version += 1
	if Config.Processing.Storage.KinematicCageEnabled then
		PlaceIntoCageKinematic(self, body, "Pool", ModelPivot(body.model), 0.25, 0, nil, nil, "Pool", false)
		return
	end
	table.insert(self.pool, body.id)
	Carry.RecoverPool(body)
end

local function TakePoolBody(self: Manager, freshOnly: boolean, settledOnly: boolean?, assignedOnly: boolean?): Types.Item?
	if not assignedOnly then self:ReplenishPoolVisible() end
	local index = 1
	while index <= #self.pool do
		local item = self.items[self.pool[index]]
		if not item then
			table.remove(self.pool, index)
			if not assignedOnly then self:ReplenishPoolVisible() end
		elseif (not assignedOnly or item.totemId ~= nil)
			and (not settledOnly or item.poolToss == nil)
			and (not freshOnly or (item.progress == 0 and item.visualState == nil and item.stage ~= "Painted")) then
			local removedPos = BodyPosition(item)
			table.remove(self.pool, index)
			if Config.Processing.Storage.KinematicCageEnabled then
				RemoveFromCageAndCollapse(self, "Pool", item.id, workspace:GetServerTimeNow())
			elseif removedPos then
				WakeCageAbove(self, "Pool", removedPos, workspace:GetServerTimeNow())
			end
			if not assignedOnly then self:ReplenishPoolVisible() end
			return item
		else
			index += 1
		end
	end
	if not assignedOnly and self.poolOverflowCount > 0 then
		local item = self:SpawnPoolBody()
		if item then self.poolOverflowCount -= 1 end
		return item
	end
	return nil
end

local function SetPaintArrival(body: Types.Item, from: CFrame, started: number): ()
	body.paintArrival = {
		from = from,
		target = body.model:GetPivot(),
		started = started,
		ends = started + Physics.PaintArrival.Seconds,
	}
end

local function FillPaintBatch(self: Manager, session: PaintSession, center: Types.Item, limit: number, arrivalStarts: number?, existingBatch: { Types.Item }?): ()
	local batch = session.batch or {}
	session.batch = batch
	if limit <= 1 and not existingBatch then return end
	local origins: { [Types.Item]: CFrame } = {}
	local function Place(body: Types.Item): ()
		if arrivalStarts then origins[body] = body.model:GetPivot() end
		table.insert(batch, body)
		local slot = #batch + 1
		body.paintSlot = slot
		body.visualState = center.visualState
		body.location, body.stage = "Table", "Painting"
		body.streetSlot = false
		body.version += 1
		Carry.Static(body, Scene.TablePose(slot), false)
		BodyPlacementMarkers.ApplyToModel(body.model, Scene.TableSlot(slot))
	end
	if existingBatch then
		for _, body in existingBatch do Place(body) end
	elseif not arrivalStarts then
		for _, body in self:Carried(session.player) do
			if #batch >= limit - 1 then break end
			if body.progress == 0 and body.visualState == nil and body.stage ~= "Painted" then
				Place(body)
			end
		end
		local record = self.players[session.player]
		if record and record.carryOverflowCount > 0 then
			local originPose = if self:Root(session.player)
				then (self:Root(session.player) :: BasePart).CFrame
				else Scene.TablePose(#batch + 2)
			while #batch < limit - 1 and record.carryOverflowCount > 0 do
				local body = CreateStationBody(self, "Table", "Painting", originPose)
				if not body then break end
				record.carryOverflowCount -= 1
				Place(body)
			end
		end
	end
	while not existingBatch and #batch < limit - 1 do
		local body = TakePoolBody(self, true, arrivalStarts ~= nil)
		if not body then break end
		Place(body)
	end
	SyncBatchPose(session, center)
	if arrivalStarts then
		for body, from in origins do SetPaintArrival(body, from, arrivalStarts) end
	end
end

function Manager.EndPaint(self: Manager, player: Player, allowContinuation: boolean?): ()
	local session = self.paint
	if not session or session.player ~= player then
		return
	end
	session.lastBrushVisible = false
	Net.Broadcast({
		kind = "PaintBrush",
		id = session.id,
		session = session.token,
		actor = session.player.UserId,
		brushVisible = false,
	})
	local item: Types.Item? = self.items[session.id]
	if item and item.location == "Mutating" then item = nil end
	local altarToss: Types.AltarTossView? = nil
	local altarTossStarted: number? = nil
	if session.releaseAt then
		-- 完成批次已经发射。这里只释放玩家，避免重复发射或结算。
	elseif item and item.progress >= 1 then
		SyncBatchPose(session, item)
		item.stage = "Painted"
		local started = workspace:GetServerTimeNow()
		self:LaunchToAltar(item, started)
		local tableClearAt = if item.altarToss then item.altarToss.flightStarts else started
		local batchEnds = if item.altarToss then item.altarToss.landEnds else started
		for index, body in ipairs(session.batch or {}) do
			body.paintSlot = nil
			body.stage, body.progress = "Painted", 1
			body.paintFlipped, body.paintOrientation = item.paintFlipped, item.paintOrientation
			body.totemId, body.totemCovered, body.totemCoveredCount = item.totemId, item.totemCovered, item.totemCoveredCount
			body.visualState = item.visualState
			self:LaunchToAltar(body, started + index * Physics.AltarToss.BatchStaggerSeconds)
			if body.altarToss then
				tableClearAt = math.max(tableClearAt, body.altarToss.flightStarts)
				batchEnds = math.max(batchEnds, body.altarToss.landEnds)
			end
		end
		if item.altarToss then
			altarTossStarted = item.altarToss.started
			altarToss = {
				from = item.altarToss.from,
				mouth = item.altarToss.mouth,
				rest = item.altarToss.rest,
				started = item.altarToss.started,
				flightStarts = item.altarToss.flightStarts,
				landEnds = item.altarToss.landEnds,
			}
		end
		if allowContinuation then
			local assignedOnly = RuneTotemConfig.IsRandomEnabled() and not RuneTotemConfig.HasEnabled()
			local nextBody = TakePoolBody(self, false, true, assignedOnly)
			if nextBody then
				if self:BeginPaint(player, nextBody, tableClearAt) then return end
				table.insert(self.pool, 1, nextBody.id)
			elseif altarToss and self:Root(player) then
				session.releaseAt = batchEnds
				Net.FireNotify(player, {
					kind = "PaintDepart", session = session.token, id = item.id,
					started = altarTossStarted, altarToss = altarToss, altarBatchEnds = batchEnds,
				})
				return
			end
		end
	elseif item then
		item.paintArrival = nil
		local restOrientation = CFrame.identity
		Painting.SetPose(session, item, Scene.TablePose(), restOrientation)
		item.stage = "Painting"
		item.version += 1
	end
	if not item and self.tableId == session.id then self.tableId = nil end
	if not session.releaseAt and (not item or item.progress < 1) then
		for _, body in ipairs(session.batch or {}) do
			ReturnBatchBody(self, body)
		end
	end
	local character = player.Character
	local hum = character and character:FindFirstChildOfClass("Humanoid")
	local root = character and character:FindFirstChild("HumanoidRootPart")
	if hum then
		local record = self.players[player]
		if record then
			hum.WalkSpeed = PersonalRules.GetMoveTier(record.levels.moveSpeed).walk
			if character then PersonalMovement.Publish(record.movement, character, hum.WalkSpeed, false) end
		end
		hum.JumpPower = session.jumpPower
		hum.JumpHeight = session.jumpHeight
	end
	if root and root:IsA("BasePart") then
		root.Anchored = false
	end
	if hum and hum.Health > 0 and #self:Carried(player) == 0 then
		local backpack = player:FindFirstChild("Backpack")
		local weapon = PersonalRules.FindWeapon(backpack)
		if weapon then
			hum:EquipTool(weapon)
		end
	end
	player:SetAttribute("Painting", false)
	self.paint = nil
	Net.FireNotify(player, { kind = "EndPaint", session = session.token, id = session.id, started = altarTossStarted, altarToss = altarToss })
end
function Manager.BeginPaint(self: Manager, player: Player, item: Types.Item, arrivalStarts: number?, existingBatch: { Types.Item }?): boolean
	local previous = self.paint
	if previous and ((not arrivalStarts and not existingBatch) or previous.player ~= player) then
		self:Tell(player, "TableInUse")
		return false
	end
	local character = player.Character
	local root = self:Root(player)
	local hum = character and character:FindFirstChildOfClass("Humanoid")
	if not character or not root or not hum or hum.Health <= 0 then
		return false
	end
	local previousCenter = if existingBatch and previous then self.items[previous.id] else nil
	if previousCenter then
		item.totemId = previousCenter.totemId
		item.paintSlot = nil
		item.covered, item.strokes, item.strokePoints = previousCenter.covered, previousCenter.strokes, previousCenter.strokePoints
		item.totemCovered, item.totemCoveredCount = previousCenter.totemCovered, previousCenter.totemCoveredCount
		item.area, item.progress, item.paintSeconds = previousCenter.area, previousCenter.progress, previousCenter.paintSeconds
		item.frontArea, item.backArea = previousCenter.frontArea, previousCenter.backArea
		item.totalArea, item.frontTotalArea, item.backTotalArea = previousCenter.totalArea, previousCenter.frontTotalArea, previousCenter.backTotalArea
		item.exteriorMeasured = previousCenter.exteriorMeasured
		item.visualState = previousCenter.visualState
	end
	if not item.totemId then
		if RuneTotemConfig.IsRandomEnabled() then
			local totem = RuneTotemConfig.PickRandom(random)
			if not totem then
				self:Tell(player, "NoEnabledRuneTotem")
				return false
			end
			item.totemId = totem.id
		else
			item.totemId = RuneTotemConfig.GetDefaultId()
		end
	end
	local initialFlipped = false
	local initialOrientation = CFrame.identity
	item.paintFlipped = false
	item.totemCovered = item.totemCovered or {}
	item.totemCoveredCount = item.totemCoveredCount or 0
	local session: PaintSession = {
		player = player,
		batch = {},
		id = item.id,
		token = HttpService:GenerateGUID(false),
		last = workspace:GetServerTimeNow(),
		sequence = 0,
		orientation = initialOrientation,
		jumpPower = if previous then previous.jumpPower else hum.JumpPower,
		jumpHeight = if previous then previous.jumpHeight else hum.JumpHeight,
		readyAt = if arrivalStarts then arrivalStarts + Physics.PaintArrival.Seconds else nil,
	}
	self.paint = session
	item.paintOrientation = initialOrientation
	item.poseBody=nil
	item.stage, item.location = "Painting", "Table"
	item.streetSlot = false
	item.version += 1
	self.tableId = item.id
	local record = self.players[player]
	if not previous then
		hum:UnequipTools()
		hum.WalkSpeed = 0
		if record then
			record.movement.wanted = false
			record.movement.lastPosition = nil
			PersonalMovement.Publish(record.movement, character, 0, false)
		end
		hum.JumpPower = 0
		hum.JumpHeight = 0
		root.Anchored = true
		player:SetAttribute("Painting", true)
	end
	local arrivalFrom = if arrivalStarts then item.model:GetPivot() else nil
	Carry.Static(item, Scene.TablePose(), false)
	BodyPlacementMarkers.ApplyToModel(item.model, Scene.TableSlot(1))
	local frames = BodyPose.Capture(item.model)
	item.poseBody = frames
	if item.area == 0 then
		item.totalArea = Surface.Total(item.model)
		item.exteriorMeasured = false
	end
	if not item.exteriorMeasured then
		item.totalArea -= CurvedSurface.ExcludeInterior(item.model,item.covered)
		local frontTotal, backTotal = Surface.FlatSideTotals(item.model, item.covered)
		if frontTotal > 0 and backTotal > 0 then
			item.frontTotalArea = frontTotal
			item.backTotalArea = backTotal
		end
		item.exteriorMeasured = true
	end
	session.geometry = PaintRotation.Create(item.model, frames)
	if initialFlipped then
		Painting.SetPose(session, item, Scene.TablePose(), initialOrientation, true)
	end
	FillPaintBatch(self, session, item, if record then PersonalRules.GetRuneBatch(record.levels.runeBatch) else 1, arrivalStarts, existingBatch)
	if arrivalStarts and arrivalFrom then
		SetPaintArrival(item, arrivalFrom, arrivalStarts)
	else
		self:Restack(player)
	end
	Painting.UpdateAssist(session, item, Scene.CameraPose(1 + #(session.batch or {})).Position)
	Net.FireNotify(player, { kind = "BeginPaint", id = item.id, session = session.token, paintBatch = BatchIds(session), bodyPose = frames, orientation = initialOrientation, flipped = initialFlipped, totemId = item.totemId, readyAt = session.readyAt,
		paintAssist = { samples = session.assistSamples, sweep = session.assistSweep == true, coveredCount = item.totemCoveredCount or 0 } })
	if previousCenter and item.progress >= 1 then
		session.finishing = true
		Net.FireNotify(player, { kind = "FinishPaint", session = session.token, id = item.id })
	end
	return true
end
local function HasValidBatchItem(self: Manager, player: Player, batch: DepositBatch): boolean
	for _, id in batch.itemIds do
		local item = self.items[id]
		if item and item.kind == "Body" and item.holder == player and item.location == "Carried" and item.stage ~= "Painted" then
			return true
		end
	end
	return false
end

local function ResolveCarryLaunchFrom(self: Manager, player: Player, chosen: Types.Item): CFrame
	local from = ModelPivot(chosen.model)
	local root = self:Root(player)
	if root and (from.Position - root.Position).Magnitude > 12 then
		return root.CFrame * CFrame.new(0, 1.5, 0)
	end
	return from
end

local function LaunchNextDeposit(self: Manager, player: Player, record: PlayerRecord, now: number): boolean
	local batch = record.depositQueue
	if not batch then
		return false
	end
	if self.players[player] ~= record or record.closing or self.closing then
		record.depositQueue = nil
		return false
	end
	local chosen: Types.Item? = nil
	while #batch.itemIds > 0 do
		local id = table.remove(batch.itemIds, 1) :: string
		local candidate = self.items[id]
		if candidate and candidate.kind == "Body" and candidate.holder == player
			and candidate.location == "Carried" and candidate.stage ~= "Painted"
		then
			chosen = candidate
			break
		end
	end
	if not chosen and batch.overflowRemaining > 0 and record.carryOverflowCount > 0 then
		local root = self:Root(player)
		local originPose = if root then root.CFrame
			elseif batch.kind == "Chute" and Scene.ChutePrompt then Scene.ChutePrompt.CFrame
			else Scene.PoolPickup.CFrame
		local spawned = CreateStationBody(self, "Ground", "Unpainted", originPose)
		record.carryOverflowCount -= 1
		batch.overflowRemaining -= 1
		if spawned then
			chosen = spawned
		elseif batch.kind == "Chute" then
			self.chuteOverflowCount += 1
		else
			self.poolOverflowCount += 1
		end
	end
	local launched = false
	if chosen then
		launched = true
		local willReplenish = batch.overflowRemaining > 0 and record.carryOverflowCount > 0
		local hasMore = willReplenish or HasValidBatchItem(self, player, batch) or self:HasOtherBodies(player, chosen)
		local restore = not hasMore
		if Config.Processing.Storage.KinematicCageEnabled then
			local from = ResolveCarryLaunchFrom(self, player, chosen)
			local tossKind: "Pool" | "Chute" = if batch.kind == "Pool" then "Pool" else "Chute"
			local duration = if tossKind == "Chute" then Physics.PoolTossSeconds + 0.2 else Physics.PoolTossSeconds
			PlaceIntoCageKinematic(self, chosen, tossKind, from, duration, player.UserId, nil, nil, tossKind, restore)
		else
			local occupied, avoidPlayers = CollectCageOccupied(self, batch.kind)
			if batch.kind == "Pool" then
				local target = Scene.PoolDropTarget(random, occupied, avoidPlayers)
				chosen.location = "Pool"
				chosen.stage = "Unpainted"
				chosen.version += 1
				table.insert(self.pool, chosen.id)
				Carry.TossIntoPool(chosen, restore, target)
				chosen.cageEnteredAt = now
			else
				local target = Scene.ChuteDropTarget(random, occupied, avoidPlayers, true)
				chosen.location = "Chute"
				chosen.stage = "Unpainted"
				chosen.streetSlot = false
				chosen.version += 1
				table.insert(self.chuteVisible, chosen.id)
				Carry.TossIntoChute(chosen, restore, target)
				chosen.cageEnteredAt = now
			end
		end
		if willReplenish then
			local root = self:Root(player)
			local stack = self:Carried(player)
			if root and #stack < Config.Player.Interaction.CarryVisibleLimit then
				local spawned = CreateStationBody(self, "Ground", "Unpainted", root.CFrame)
				if spawned and Carry.Take(spawned, player, #stack, record.levels.carryTool) then
					record.carryOverflowCount -= 1
					batch.overflowRemaining -= 1
					table.insert(batch.itemIds, spawned.id)
				elseif spawned then
					self.items[spawned.id] = nil
					spawned.model:Destroy()
				end
			end
		end
		self:Restack(player)
		if batch.kind == "Chute" then
			self:StepAutomation(now)
		end
	end
	if not HasValidBatchItem(self, player, batch) and (batch.overflowRemaining <= 0 or record.carryOverflowCount <= 0) then
		record.depositQueue = nil
	else
		batch.nextAt += batch.interval
	end
	return launched
end

local function EnqueueDeposit(self: Manager, player: Player, kind: "Pool" | "Chute"): boolean
	local stack = self:Carried(player)
	local record = self.players[player]
	local existing = if record then record.depositQueue else nil
	local queuedSet: { [string]: boolean } = {}
	if existing then
		for _, id in existing.itemIds do
			queuedSet[id] = true
		end
	end
	local depositIds: { string } = {}
	for _, item in stack do
		if item.stage ~= "Painted" and not queuedSet[item.id] then
			table.insert(depositIds, item.id)
		end
	end
	local queuedOverflow = if existing then existing.overflowRemaining else 0
	local overflow = if record then math.max(0, record.carryOverflowCount - queuedOverflow) else 0
	if #depositIds == 0 and overflow == 0 then
		if #stack > 0 or self:ShoulderOccupied(player) then
			self:Tell(player, if kind == "Chute" then "ChuteUnfinishedOnly" else "StoreUnfinished")
		else
			self:Tell(player, if kind == "Chute" then "ChuteNeedsBody" else "PoolIsEmpty")
		end
		return false
	end
	local now = workspace:GetServerTimeNow()
	if not record then
		for index, id in depositIds do
			local item = self.items[id]
			if item then
				local restore = index == #depositIds and #depositIds == #stack
				if Config.Processing.Storage.KinematicCageEnabled then
					local from = ResolveCarryLaunchFrom(self, player, item)
					local duration = if kind == "Chute" then Physics.PoolTossSeconds + 0.2 else Physics.PoolTossSeconds
					PlaceIntoCageKinematic(self, item, kind, from, duration, player.UserId, nil, nil, kind, restore)
				else
					local occupied, avoidPlayers = CollectCageOccupied(self, kind)
					if kind == "Pool" then
						item.location = "Pool"
						item.version += 1
						table.insert(self.pool, item.id)
						Carry.TossIntoPool(item, restore, Scene.PoolDropTarget(random, occupied, avoidPlayers))
						item.cageEnteredAt = now
					else
						item.location = "Chute"
						item.stage = "Unpainted"
						item.streetSlot = false
						item.version += 1
						table.insert(self.chuteVisible, item.id)
						Carry.TossIntoChute(item, restore, Scene.ChuteDropTarget(random, occupied, avoidPlayers, true))
						item.cageEnteredAt = now
					end
				end
			end
		end
		return true
	end
	if existing then
		existing.kind = kind
		for _, id in depositIds do
			table.insert(existing.itemIds, id)
		end
		existing.overflowRemaining += overflow
		local total = #existing.itemIds + existing.overflowRemaining
		existing.interval = math.clamp(Physics.BatchDepositMaxSeconds / math.max(1, total - 1), 0.05, Physics.BatchDepositInterval)
		return true
	end
	local total = #depositIds + overflow
	local interval = math.clamp(Physics.BatchDepositMaxSeconds / math.max(1, total - 1), 0.05, Physics.BatchDepositInterval)
	record.depositQueue = {
		kind = kind,
		itemIds = depositIds,
		overflowRemaining = overflow,
		nextAt = now,
		interval = interval,
	}
	return LaunchNextDeposit(self, player, record, now)
end

function Manager.Pool(self: Manager, player: Player): boolean
	return EnqueueDeposit(self, player, "Pool")
end
function Manager.Table(self: Manager, player: Player): boolean
	if self.paint then
		self:Tell(player, "TableInUse")
		return false
	end
	local stack = self:Carried(player)
	local occupied = #stack > 0 or self:ShoulderOccupied(player)
	if self.tableId then
		local item = self.items[self.tableId]
		if not item then
			return false
		end
		if item.stage == "Painted" then
			if occupied then
				self:Tell(player, "TableIsOccupied")
				return false
			end
			if self:TakeBody(player, item) then
				self.tableId = nil
				return true
			end
			return false
		else
			return self:BeginPaint(player, item)
		end
	end
	local assignedOnly = RuneTotemConfig.IsRandomEnabled() and not RuneTotemConfig.HasEnabled()
	local chosen: Types.Item? = nil
	for _, item in stack do
		if item.stage ~= "Painted" and (not assignedOnly or item.totemId ~= nil) then
			chosen = item
			break
		end
	end
	if not chosen and occupied then
		self:Tell(player, if assignedOnly then "NoEnabledRuneTotem" else "BringUnfinished")
		return false
	end
	local character = player.Character
	local hum = character and character:FindFirstChildOfClass("Humanoid")
	if not hum or hum.Health <= 0 or not self:Root(player) then return false end
	local item = chosen or TakePoolBody(self, false, nil, assignedOnly)
	if not item then
		self:Tell(player, if assignedOnly then "NoEnabledRuneTotem" else "BringStunned")
		return false
	end
	return self:BeginPaint(player, item)
end
function Manager.Altar(self: Manager, player: Player): boolean
	local started = workspace:GetServerTimeNow()
	local count = 0
	for _, item in self:Carried(player) do
		if item.stage == "Painted" then
			self:LaunchToAltar(item, started + count * Physics.AltarToss.BatchStaggerSeconds)
			count += 1
		end
	end
	if count == 0 then
		self:Tell(player, "AltarNeedsCompleted")
		return false
	end
	return true
end
function Manager.OwnedPotion(self: Manager, player: Player, quality: number): Types.Item?
	local valid: Types.Item? = nil
	local stale: { string } = {}
	for id, item in self.items do
		if item.kind == "Potion" and item.owner == player and item.quality == quality and item.location == "Toolbar" then
			if item.model.Parent == nil then
				table.insert(stale, id)
			elseif not valid then
				valid = item
			end
		end
	end
	for _, id in stale do
		self.items[id] = nil
	end
	return valid
end
function Manager.GrantStack(self: Manager, player: Player, quality: number, count: number): Tool?
	local backpack = player:FindFirstChildOfClass("Backpack")
	local character = player.Character
	local existing = self:OwnedPotion(player, quality)
	if existing and existing.model:IsA("Tool") then
		if backpack and existing.model.Parent ~= backpack and existing.model.Parent ~= character then
			local ok = pcall(function(): ()
				existing.model.Parent = backpack
			end)
			if not ok or (existing.model.Parent ~= backpack and existing.model.Parent ~= character) then
				return nil
			end
		end
		local nextCount = (existing.stack or 1) + count
		existing.stack = nextCount
		existing.model:SetAttribute("StackCount", nextCount)
		existing.version += 1
		return existing.model
	end
	local template = ModelTemplates.FindItem("Potion")
	if not template then
		return nil
	end
	local tool = template:Clone()
	local id = HttpService:GenerateGUID(false)
	for _, descendant in tool:GetDescendants() do
		if descendant:IsA("BasePart") then
			descendant.Anchored = false
			descendant.CanCollide = false
			descendant.CanTouch = false
			descendant.Massless = true
		end
	end
	self.nextToolbarOrder += 1
	tool:SetAttribute("ItemId", id)
	tool:SetAttribute("ToolbarOrder", self.nextToolbarOrder)
	tool:SetAttribute("OwnerUserId", player.UserId)
	tool:SetAttribute("StackCount", count)
	tool:SetAttribute("Quality", quality)
	if backpack then
		local ok = pcall(function(): ()
			tool.Parent = backpack
		end)
		if not ok or tool.Parent ~= backpack then
			tool:Destroy()
			return nil
		end
	end
	local potion: Types.Item = {
		id = id,
		kind = "Potion",
		stage = "Ready",
		location = "Toolbar",
		version = 1,
		model = tool,
		holder = nil,
		owner = player,
		quality = quality,
		stack = count,
		hits = 0,
		covered = {},
		strokes = {},
		strokePoints = 0,
		area = 0,
		totalArea = 0,
		progress = 0,
		paintSeconds = 0,
		streetSlot = false,
		nextWalk = 0,
		carryWeld = nil,
		walkTrack = nil,
	}
	self.items[id] = potion
	return tool
end
function Manager.EquippedPotion(self: Manager, player: Player): Types.Item?
	local character = player.Character
	if not character then
		return nil
	end
	for _, child in character:GetChildren() do
		if child:IsA("Tool") and child.Name == "Potion" then
			local id = child:GetAttribute("ItemId")
			local item = if typeof(id) == "string" then self.items[id] else nil
			if item and item.kind == "Potion" and item.owner == player and item.model == child then
				return item
			end
		end
	end
	return nil
end
function Manager.RescuePotions(_self: Manager, player: Player, character: Model): ()
	local reserve = player:FindFirstChild(PotionReserveName)
	if not reserve then
		local folder = Instance.new("Folder")
		folder.Name = PotionReserveName
		folder.Parent = player
		reserve = folder
	end
	local function MovePotions(container: Instance?): ()
		if not container then
			return
		end
		for _, child in container:GetChildren() do
			if child:IsA("Tool") and child.Name == "Potion" then
				child.Parent = reserve
			end
		end
	end
	MovePotions(character)
	MovePotions(player:FindFirstChildOfClass("Backpack"))
end
function Manager.ReleasePotions(self: Manager, player: Player): ()
	local owned: { Types.Item } = {}
	for _, item in self.items do
		if item.kind == "Potion" and item.owner == player then
			table.insert(owned, item)
		end
	end
	for _, item in owned do
		self.items[item.id] = nil
		item.stage = "Consumed"
		item.model:Destroy()
	end
	local reserve = player:FindFirstChild(PotionReserveName)
	if reserve then
		reserve:Destroy()
	end
end
function Manager.Shelf(self: Manager, player: Player): boolean
	if #self:Carried(player) > 0 then
		self:Tell(player, "HandsFull")
		return false
	end
	if self:ShelfCount() == 0 then
		self:Tell(player, "PotionsNotReady")
		return false
	end
	local character = player.Character
	local humanoid = character and character:FindFirstChildOfClass("Humanoid")
	local backpack = player:FindFirstChildOfClass("Backpack")
	if (self.paint and self.paint.player == player) or not character or not humanoid or humanoid.Health <= 0 or not backpack then
		return false
	end
	local qualities: { number } = {}
	for quality, count in self.shelfCounts do
		if count > 0 then
			table.insert(qualities, quality)
		end
	end
	table.sort(qualities)
	local equip: Tool? = nil
	local granted: { number } = {}
	for _, quality in qualities do
		local count = self.shelfCounts[quality] or 0
		local tool = if count > 0 then self:GrantStack(player, quality, count) else nil
		if tool then
			if tool.Parent ~= backpack and tool.Parent ~= character then
				pcall(function(): ()
					tool.Parent = backpack
				end)
			end
			if tool.Parent == backpack or tool.Parent == character then
				table.insert(granted, quality)
				equip = tool
			end
		end
	end
	if #granted == 0 then
		return false
	end
	for _, quality in granted do
		self.shelfCounts[quality] = nil
		self.shelfVisible[quality] = nil
	end
	if equip then
		humanoid:EquipTool(equip)
	end
	return true
end
function Manager.Chute(self: Manager, player: Player): boolean
	if not self:IsFacilityUnlocked(GameData.FacilityId.FastChute) then
		self:Tell(player, "ChuteLocked")
		return false
	end
	return EnqueueDeposit(self, player, "Chute")
end
function Manager.AutoOutput(self: Manager, player: Player): boolean
	if self:ShoulderOccupied(player) then
		self:Tell(player, "HandsFull")
		return false
	end
	local item = self:PeekAutoPaintedItem()
	if not item then
		self:Tell(player, "AutoOutputEmpty")
		return false
	end
	local record = self.players[player]
	local carryLevel = if record then record.levels.carryTool else 1
	local remaining = PersonalRules.GetCarryTier(carryLevel).capacity - self:CarryCount(player, record)
	if remaining <= 0 then
		self:Tell(player, "HandsFull")
		return false
	end
	local taken = 0
	local limit = math.min(remaining, self:AutoPaintedCount())
	while item and taken < limit do
		if not self:TakeBody(player, item) then
			break
		end
		self.autoOutputSlides[item.id] = nil
		table.remove(self.autoPaintedVisible, 1)
		taken += 1
		if taken < limit then
			item = self:PeekAutoPaintedItem()
		end
	end
	if taken > 0 then
		self.autoOutputTakeSerial += 1
		self:ReplenishAutoPaintedVisible(workspace:GetServerTimeNow())
		return true
	end
	return false
end
function Manager.AutoShelf(self: Manager, player: Player): boolean
	if #self:Carried(player) > 0 then
		self:Tell(player, "HandsFull")
		return false
	end
	if self.autoShelfCount <= 0 then
		self:Tell(player, "NoAutoPotion")
		return false
	end
	local character = player.Character
	local humanoid = character and character:FindFirstChildOfClass("Humanoid")
	local backpack = player:FindFirstChildOfClass("Backpack")
	if (self.paint and self.paint.player == player) or not character or not humanoid or humanoid.Health <= 0 or not backpack then
		return false
	end
	local tool = self:GrantStack(player, Config.Player.Economy.DefaultPotionQuality, self.autoShelfCount)
	if not tool then
		return false
	end
	if tool.Parent ~= backpack and tool.Parent ~= character then
		pcall(function(): ()
			tool.Parent = backpack
		end)
	end
	if tool.Parent ~= backpack and tool.Parent ~= character then
		return false
	end
	self.autoShelfCount = 0
	self.autoShelfTakeSerial += 1
	self:SyncAutoShelfVisible()
	humanoid:EquipTool(tool)
	return true
end
function Manager.OwnedPotions(self: Manager, player: Player): ({ Types.Item }, number)
	local list: { Types.Item } = {}
	local seen: { [string]: boolean } = {}
	local totalCount = 0
	local function Scan(container: Instance?): ()
		if not container then
			return
		end
		for _, child in container:GetChildren() do
			if child:IsA("Tool") and child.Name == "Potion" then
				local id = child:GetAttribute("ItemId")
				local item = if typeof(id) == "string" then self.items[id] else nil
				if item and not seen[item.id] and item.kind == "Potion" and item.owner == player and item.model == child then
					seen[item.id] = true
					table.insert(list, item)
					totalCount += math.max(1, item.stack or 1)
				end
			end
		end
	end
	Scan(player.Character)
	Scan(player:FindFirstChildOfClass("Backpack"))
	return list, totalCount
end
function Manager.PayPotionSale(self: Manager, count: number, warnIfBlocked: boolean): boolean
	local paid = false
	local blocked: { Player } = {}
	for _, other in Players:GetPlayers() do
		if self.data.IsActive(other) then
			local record = self.players[other]
			local amount = PersonalRules.ComputePlayerPayout(count * Config.Player.Economy.PotionReward, if record then record.levels.sellBonus else 1)
			if self.data.CanAddCoins(other, amount) and self.data.AddCoins(other, amount) then
				self:Tell(other, "CoinsAwarded", { NumberExtension.FormatBigNumberAA(amount) })
				paid = true
			else
				table.insert(blocked, other)
			end
		end
	end
	if paid or warnIfBlocked then
		for _, other in blocked do
			self:Tell(other, "CoinLimit")
		end
	end
	return paid
end
function Manager.Submit(self: Manager, player: Player): boolean
	local record = self.players[player]
	if not record or not self.data.IsActive(player) then
		return false
	end
	local potions, totalCount = self:OwnedPotions(player)
	if totalCount == 0 then
		self:Tell(player, "BringPotionSigil")
		return false
	end
	if not self:PayPotionSale(totalCount, false) then
		self:Tell(player, "CoinLimit")
		return false
	end
	for _, potion in potions do
		self.items[potion.id] = nil
		potion.stage = "Consumed"
		potion.model:Destroy()
	end
	self.stationVersions.Sigil += 1
	return true
end
local function EnsureGunCombat(self: Manager): ServerGunCombat.Controller
	local existing = self.gunCombat
	if existing then
		return existing
	end
	local created = ServerGunCombat.new({
		runtime = self.runtime,
		items = self.items,
		isClosing = function(): boolean
			return self.closing
		end,
		isPlayerActive = function(player: Player): boolean
			local record = self.players[player]
			return record ~= nil and not record.closing and self.data.IsActive(player)
		end,
		isPainting = function(player: Player): boolean
			return (self.paint ~= nil and self.paint.player == player)
				or (self.horror ~= nil and (self.horror:IsPlayerWallLocked(player) or self.horror:IsPlayerDead(player)))
		end,
		isShoulderOccupied = function(player: Player): boolean
			return self:ShoulderOccupied(player)
		end,
		getWeaponLevel = function(player: Player): number?
			local record = self.players[player]
			return if record then record.levels.weapon else nil
		end,
		getRoot = function(player: Player): BasePart?
			return self:Root(player)
		end,
		tell = function(player: Player, textId: any, args: { string }?): ()
			self:Tell(player, textId, args)
		end,
		changed = function(): ()
			self:Changed()
		end,
		getHorrorTarget = function(id: string): { position: Vector3, alive: boolean }?
			return if self.horror then self.horror:GetCombatTarget(id) else nil
		end,
		damageHorrorTarget = function(player: Player, id: string, damage: number, hitPos: Vector3, weaponLevel: number): boolean
			return if self.horror then self.horror:DamageCombatTarget(player, id, damage, hitPos, weaponLevel) else false
		end,
		getHorrorTargetsInRadius = function(center: Vector3, radius: number, heightTol: number): { ServerGunCombat.HorrorTargetRef }
			return if self.horror then self.horror:GetCombatTargetsInRadius(center, radius, heightTol) else {}
		end,
	})
	self.gunCombat = created
	return created
end
function Manager.FireBullets(self: Manager, player: Player, request: Types.Request): ()
	EnsureGunCombat(self):OnFireBullets(player, request)
end
function Manager.BulletHit(self: Manager, player: Player, request: Types.Request): ()
	EnsureGunCombat(self):OnBulletHit(player, request)
end
function Manager.SetShootingState(self: Manager, player: Player, request: Types.Request): ()
	EnsureGunCombat(self):SetShootingState(player, request)
end
function Manager.Attack(self: Manager, player: Player, request: Types.Request): ()
	local function OnResult(acceptedTargets: { string }?): ()
		Net.FireNotify(player, {
			kind = "AttackResult",
			attackSequence = request.attackSequence,
			hit = acceptedTargets ~= nil,
			acceptedTargets = acceptedTargets,
		})
	end

	local record = self.players[player]
	local root = self:Root(player)
	local character = player.Character
	local humanoid = character and character:FindFirstChildOfClass("Humanoid")
	if not record or record.closing or self.closing or not self.data.IsActive(player)
		or not root or not character or not humanoid or humanoid.Health <= 0
		or self:ShoulderOccupied(player) or (self.paint and self.paint.player == player)
		or (self.horror ~= nil and (self.horror:IsPlayerDead(player) or self.horror:IsPlayerWallLocked(player)))
	then
		OnResult(nil)
		return
	end
	local level = record.levels.weapon
	local tier = PersonalRules.GetWeaponTier(level)
	local tool = character:FindFirstChild(tier.model)
	if not PersonalRules.IsMeleeWeapon(level) or not tool or not tool:IsA("Tool") then
		OnResult(nil)
		return
	end
	local now = workspace:GetServerTimeNow()
	if now - record.lastAttack < math.max(0, tier.fireInterval - Config.Combat.Melee.CooldownTolerance) then
		OnResult(nil)
		return
	end
	record.lastAttack = now
	Net.Broadcast({ kind = "Swing", actor = player.UserId, weaponLevel = level, started = now })

	local reported = request.targets
	local targets: { string } = if reported and #reported > 0 then reported
		elseif request.target then { request.target } else {}
	local acceptedTargets: { string } = {}
	local seen: { [string]: boolean } = {}
	local origin = root.Position
	local maxRange = tier.range + Config.Combat.Melee.ServerRangeBuffer
	for index, id in targets do
		if index > Config.Combat.Melee.MaxTargets then break end
		if seen[id] then continue end
		seen[id] = true
		if string.sub(id, 1, 7) == "Horror:" then
			if self.horror and self.horror:ApplyMeleeHit(player, id, tier.damage, maxRange, origin) then
				table.insert(acceptedTargets, id)
			end
			continue
		end
		local item = self.items[id]
		if not item or item.kind ~= "Body" or item.location ~= "Street" or item.hits >= Config.Npc.Street.StunHits then
			continue
		end
		local part = item.model.PrimaryPart
		if not part then continue end
		local position = part.Position
		local delta = position - origin
		if delta.Magnitude > maxRange then continue end
		local flatDelta = Vector3.new(delta.X, 0, delta.Z)
		local direction = if flatDelta.Magnitude > 0.001 then flatDelta.Unit else root.CFrame.LookVector
		NPC.Hit(item, direction, tier.damage, nil, origin, self.items)
		Net.Broadcast({
			kind = "Hit", actor = player.UserId, attackSequence = request.attackSequence,
			id = id, version = item.version, hits = item.hits, hp = item.hp, maxHp = item.maxHp,
			started = now, direction = direction, position = position,
		})
		if #acceptedTargets == 0 then
			if item.hits >= Config.Npc.Street.StunHits then
				self:Tell(player, "StunnedCarry")
			else
				self:Tell(player, "HitCount", {
					NumberExtension.FormatBigNumberAA(item.hits),
					NumberExtension.FormatBigNumberAA(Config.Npc.Street.StunHits),
				})
			end
		end
		table.insert(acceptedTargets, id)
	end
	local hit = #acceptedTargets > 0
	OnResult(if hit then acceptedTargets else nil)
	if hit then self:Changed() end
end
function Manager.Paint(self: Manager, player: Player, request: Types.Request): ()
	local session = self.paint
	if not session or session.player ~= player or request.session ~= session.token then
		return
	end
	local now = workspace:GetServerTimeNow()
	if session.readyAt and now < session.readyAt then return end
	local item = self.items[session.id]
	if not item or item.stage ~= "Painting" or session.finishing then
		return
	end
	local orientation, frames = session.orientation, item.poseBody
	local result = Painting.Apply(session, item, request, Scene.TablePose(), Scene.CameraPose(1 + #(session.batch or {})).Position, now)
	-- 重复或过快的请求已被规则层拒绝，不再向全服放大广播。
	if not result then
		return
	end
	if session.orientation ~= orientation or item.poseBody ~= frames then SyncBatchPose(session, item) end
	Net.Broadcast({ kind = "PaintPose", id = item.id, session = session.token, sequence = request.sequence, orientation = session.orientation, flipped = item.paintFlipped == true, bodyPose = item.poseBody, progress = item.progress, totemId = item.totemId, started=workspace:GetServerTimeNow(),
		paintAssist = if item.totemId then { samples = session.assistSamples, sweep = session.assistSweep == true, coveredCount = item.totemCoveredCount or 0 } else nil })
	if result.complete then
		session.finishing=true
		Net.FireNotify(player,{kind="FinishPaint",session=session.token,id=item.id})
	end
end
function Manager.PaintVisual(self: Manager,player: Player,request: Types.Request): ()
	local session=self.paint
	if not session or session.player~=player or request.session~=session.token then return end
	local now = workspace:GetServerTimeNow()
	if session.releaseAt or (session.readyAt and now < session.readyAt) then return end
	local item=self.items[session.id]
	local sequence=request.sequence
	if not item or not sequence or not request.segments then return end
	local previous=session.visualSequence or 0
	if sequence<=previous then
		Net.FireNotify(player,{kind="VisualDelta",id=item.id,session=session.token,sequence=previous,segments={}})
		return
	end
	local reason: GameTexts.TextId?=nil
	if now-(session.visualWindow or 0)>=1 then session.visualWindow=now;session.visualPackets=0 end
	if sequence~=previous+1 then reason="PaintOutOfSequence"
	elseif (session.visualPackets or 0)>=Config.Paint.Network.VisualPacketsPerSecond then reason="PaintRateExceeded" end
	for _,segment in request.segments do
		local part=item.model:FindFirstChild(segment.part)
		if not part or not part:IsA("BasePart") or not part:GetAttribute("Paintable") then reason="InvalidPaintPart";break end
		if part:GetAttribute("SurfaceVersion")~=segment.surfaceVersion then reason="PaintVersionMismatch";break end
	end
	local state=item.visualState or VisualRules.New()
	local accepted: {Types.VisualSegment}?=nil
	if not reason then accepted,reason=VisualRules.Apply(state,request.segments,session.token) end
	if reason or not accepted then
		Net.FireNotify(player,{kind="VisualRejected",id=item.id,session=session.token,sequence=previous,textId=reason or "PaintRejected"})
		return
	end
	item.visualState=state
	for _, body in ipairs(session.batch or {}) do
		body.visualState = state
	end
	session.visualSequence=sequence
	session.visualPackets=(session.visualPackets or 0)+1
	if Config.Paint.Flip.PhysicsEnabled and request.bodyPose and BodyPose.Validate(item.model, request.bodyPose) then
		item.poseBody = table.clone(request.bodyPose)
		Painting.SetPose(session, item, Scene.TablePose(), session.orientation, true)
		SyncBatchPose(session, item)
	end
	-- 操作者本地已即时渲染，只回传轻量序号确认；完整符文增量仅同步给其他旁观者。
	Net.FireNotify(player, { kind = "VisualDelta", id = item.id, session = session.token, sequence = sequence, segments = {}, visualRevision = state.revision })
	local observerNotice: Types.Notice = { kind = "VisualDelta", id = item.id, session = session.token, paintBatch = BatchIds(session), sequence = sequence, segments = accepted, visualRevision = state.revision, bodyPose = item.poseBody }
	for _, other in Players:GetPlayers() do
		if other ~= player then
			Net.FireNotify(other, observerNotice)
		end
	end
end
function Manager.SettleThrown(self: Manager, item: Types.Item): ()
	if item.location ~= "Thrown" then
		return
	end
	local torso = item.model:FindFirstChild("UpperTorso")
	local position = if torso and torso:IsA("BasePart") then torso.Position else ModelPivot(item.model).Position
	local inChute = Scene.ChuteLandingContains(position)
	local inPool = Scene.PoolBasinContains(position)
	local kind = ThrowArc.CanStoreThrow(
		self:IsFacilityUnlocked(GameData.FacilityId.FastChute),
		inPool,
		inChute,
		item.stage == "Painted",
		self:PoolCount(),
		nil
	)
	if kind == "Pool" or kind == "Chute" then
		if Config.Processing.Storage.KinematicCageEnabled then
			local cage: "Pool" | "Chute" = if kind == "Pool" then "Pool" else "Chute"
			local space = CageSpace(cage)
			if space then
				PruneCageStack(self, cage)
				local queue = if cage == "Pool" then self.pool else self.chuteVisible
				local limit = if cage == "Pool" then Config.Processing.Storage.PoolVisibleLimit else Config.Processing.Storage.ChuteVisibleLimit
				local alreadyQueued = table.find(queue, item.id) ~= nil
				local overflowRecycle = (not alreadyQueued) and (#queue >= limit)
				local poseSeed = NextPoseSeed(self)
				local floorTopY = space.floorFrame.Position.Y + space.floorSize.Y * 0.5
				if not overflowRecycle then
					local stack = CageStack(self, cage)
					CageStackRules.RegisterLandedNode(space, stack, item.id, poseSeed, position, ModelPivot(item.model))
					if not alreadyQueued then
						table.insert(queue, item.id)
					end
				end
				Carry.FreezeManualCageBody(item, cage, poseSeed, floorTopY, overflowRecycle)
				local now = workspace:GetServerTimeNow()
				if not overflowRecycle then
					TryEnableCageCollide(self, item, now)
				end
				if cage == "Chute" then
					MarkChuteEntered(item, now)
					self:StepAutomation(now)
				end
				return
			end
		end
		if kind == "Pool" then
			table.insert(self.pool, item.id)
			Carry.FinishPool(item)
		else
			table.insert(self.chuteVisible, item.id)
			Carry.FinishChute(item)
			MarkChuteEntered(item, workspace:GetServerTimeNow())
			self:StepAutomation(workspace:GetServerTimeNow())
		end
		return
	end
	local cage = item.model:GetAttribute("CageContained") :: string?
	Carry.FinishGround(item, cage ~= nil and Scene.CageRetains(cage, position))
end
function Manager.SweepThrow(origin: Vector3, velocity: Vector3, ignored: { Instance }, canEnterChute: boolean, model: Model, rotation: CFrame): (number, Vector3, Vector3?)
	local params = RaycastParams.new()
	params.FilterType = Enum.RaycastFilterType.Exclude
	params.FilterDescendantsInstances = ignored
	params.RespectCanCollide = true
	if canEnterChute then params.CollisionGroup = Physics.BodyGroup end
	local throwConfig = Physics.ManualThrow
	local offset, bounds = Ground.ThrowBounds(model)
	local box = rotation * CFrame.new(offset)
	local function CastBody(frame: CFrame, size: Vector3, delta: Vector3): RaycastResult?
		return workspace:Blockcast(frame * box, size, delta, params)
	end
	local duration, landing = ThrowArc.Sweep(origin, velocity, workspace.Gravity,
		throwConfig.PreviewStepSeconds, throwConfig.PreviewDurationSeconds, bounds, CastBody)
	return duration, landing, nil
end
function Manager.Throw(self: Manager, player: Player, request: Types.Request): ()
	local record = self.players[player]
	if not record or record.closing then
		return
	end
	local now = workspace:GetServerTimeNow()
	if now - record.lastThrow < Physics.ManualThrow.CooldownSeconds then
		return
	end
	if self.paint and self.paint.player == player then
		return
	end
	local root = self:Root(player)
	local character = player.Character
	if not root or not character or PersonalRules.FindWeapon(character) then
		return
	end
	local stack = self:Carried(player)
	local top = stack[1]
	if not top or top.id ~= request.target or top.version ~= request.version then
		self:Tell(player, "ItemChanged")
		return
	end
	local requested = request.direction
	if not requested or not ThrowArc.IsFiniteVector(requested) then
		return
	end
	local flat = Vector3.new(requested.X, 0, requested.Z)
	if flat.Magnitude < 0.001 then
		return
	end
	local direction = flat.Unit
	local origin = ThrowArc.Origin(root.CFrame, direction)
	local velocity = ThrowArc.LaunchVelocity(direction, workspace.Gravity)
	if velocity.Magnitude < 0.001 then
		return
	end
	local canEnterChute = top.stage ~= "Painted" and self:IsFacilityUnlocked(GameData.FacilityId.FastChute)
	local rotation = Ground.ThrowRotation(direction)
	local duration = Physics.ManualThrow.PreviewDurationSeconds
	local target = CFrame.new(origin) * rotation
	record.lastThrow = now
	Carry.BeginManualToss(top, target, velocity, duration, target, player, false, nil, nil, canEnterChute)
	self:Restack(player)
	self:Changed()
end
local function SyncCarryRig(character: Model, templateName: string, player: Player?, carryLevel: number?): ()
	local function BindRigOwner(rig: Model, owner: Player?): ()
		if not owner or not rig:IsDescendantOf(workspace) then
			return
		end
		for _, part in rig:GetDescendants() do
			if part:IsA("BasePart") and not part.Anchored then
				pcall(function(): ()
					part:SetNetworkOwner(owner)
				end)
			end
		end
	end
	local mounted = character:FindFirstChild("CarryBackRig")
	if mounted and mounted:IsA("Model") and mounted:GetAttribute("TemplateName") == templateName then
		mounted:SetAttribute("CarryToolLevel", carryLevel or 1)
		if mounted:GetAttribute("CarryMode") == "Trail" then
			BindRigOwner(mounted, player)
		end
		return
	end
	if mounted then mounted:Destroy() end
	local hrp = character:FindFirstChild("HumanoidRootPart")
	if hrp and hrp:IsA("BasePart") then
		local oldFollow = hrp:FindFirstChild("CartFollowTarget")
		if oldFollow then oldFollow:Destroy() end
	end
	if templateName == "" then return end

	local template = ModelTemplates.FindCarryRig(templateName)
	if not template or not template.PrimaryPart then return end

	local mode = template:GetAttribute("CarryMode")
	if mode == "Trail" then
		if not hrp or not hrp:IsA("BasePart") then return end
		local humanoid = character:FindFirstChildOfClass("Humanoid")
		local hipHeight = if humanoid then humanoid.HipHeight else 2.0
		local groundDrop = hipHeight + hrp.Size.Y * 0.5
		local trailDist = (template:GetAttribute("TrailDistance") :: number?) or 4.5
		local groundOffset = (template:GetAttribute("GroundOffset") :: number?) or 0

		local rig = template:Clone()
		local root = rig.PrimaryPart :: BasePart
		rig.Name = "CarryBackRig"
		rig:SetAttribute("TemplateName", templateName)
		rig:SetAttribute("CarryMode", "Trail")
		rig:SetAttribute("CarryToolLevel", carryLevel or 1)
		rig:PivotTo(hrp.CFrame * CFrame.new(0, -groundDrop + groundOffset, trailDist))
		for _, part in rig:GetDescendants() do
			if part:IsA("BasePart") then
				part.Anchored = false
				part.CanCollide = false
				part.CanTouch = false
				part.CanQuery = false
				part.Massless = part ~= root
			end
		end

		local followTarget = Instance.new("Attachment")
		followTarget.Name = "CartFollowTarget"
		followTarget.Position = Vector3.new(0, -groundDrop + groundOffset, trailDist)
		followTarget.Parent = hrp

		local cartAnchor = Instance.new("Attachment")
		cartAnchor.Name = "CartRootAnchor"
		cartAnchor.Parent = root

		local alignPos = Instance.new("AlignPosition")
		alignPos.Name = "CartAlignPosition"
		alignPos.Attachment0 = cartAnchor
		alignPos.Attachment1 = followTarget
		alignPos.ApplyAtCenterOfMass = true
		alignPos.ReactionForceEnabled = false
		alignPos.RigidityEnabled = false
		alignPos.MaxForce = 50000
		alignPos.MaxVelocity = 120
		alignPos.Responsiveness = 22
		alignPos.Parent = root

		local alignOri = Instance.new("AlignOrientation")
		alignOri.Name = "CartAlignOrientation"
		alignOri.Attachment0 = cartAnchor
		alignOri.Attachment1 = followTarget
		alignOri.ReactionTorqueEnabled = false
		alignOri.RigidityEnabled = false
		alignOri.MaxTorque = 50000
		alignOri.MaxAngularVelocity = 24
		alignOri.Responsiveness = 18
		alignOri.Parent = root

		rig.Parent = character
		BindRigOwner(rig, player)
		return
	end

	local torso = character:FindFirstChild("UpperTorso")
	if not torso or not torso:IsA("BasePart") then return end
	local offset = template:GetAttribute("MountOffset")
	if typeof(offset) ~= "CFrame" then return end

	local rig = template:Clone()
	local root = rig.PrimaryPart :: BasePart
	rig.Name = "CarryBackRig"
	rig:SetAttribute("TemplateName", templateName)
	rig:SetAttribute("CarryMode", "Back")
	rig:SetAttribute("CarryToolLevel", carryLevel or 1)
	rig:PivotTo(torso.CFrame * offset)
	for _, part in rig:GetDescendants() do
		if part:IsA("BasePart") then
			part.Anchored = false
			part.CanCollide = false
			part.CanTouch = false
			part.CanQuery = false
			part.Massless = true
		end
	end
	local weld = Instance.new("WeldConstraint")
	weld.Name, weld.Part0, weld.Part1 = "TorsoMount", torso, root
	weld.Parent = root
	rig.Parent = character
end
function Manager.SyncPersonal(self: Manager, player: Player, record: PlayerRecord): ()
	local character = player.Character
	local tier = PersonalRules.GetCarryTier(record.levels.carryTool)
	if character then
		SyncCarryRig(character, tier.model, player, record.levels.carryTool)
		for category, level in record.levels do
			character:SetAttribute("Upgrade_" .. category, level)
		end
	end
	self:Restack(player)
	player:SetAttribute("CarryCapacity", tier.capacity)
	player:SetAttribute("CarryBodyCount", self:CarryCount(player, record))
	Net.FireNotify(player, { kind = "PersonalUpgrades", personalLevels = table.clone(record.levels) })
end
function Manager.TryPersonalUpgrade(self: Manager, player: Player, record: PlayerRecord, request: Types.Request): ()
	local category, level = request.category, request.expectedNextLevel
	local cost = PersonalRules.GetPurchaseCost(record.levels, category, level)
	local spend = self.data.TrySpendCoins
	if category == "weapon" and level and cost then
		local template = ModelTemplates.FindWeapon(PersonalRules.GetWeaponTier(level).model)
		if not template then
			self:SyncPersonal(player, record)
			return
		end
	end
	if category and level and cost and spend and spend(player, cost) then
		record.levels[category] = level
		if category == "weapon" then self:GiveWeapon(player, level) end
	end
	self:SyncPersonal(player, record)
end
function Manager.TryBruteUpgrade(self: Manager, player: Player, _record: PlayerRecord, request: Types.Request): ()
	local variant = request.bruteVariant
	if typeof(variant) ~= "number" or (variant ~= 1 and variant ~= 2) then
		return
	end
	local facilityId = if variant == 1 then FacilityId.Brute1 else FacilityId.Brute2
	if not self:IsFacilityUnlocked(facilityId) then
		Net.FireNotify(player, { kind = "BruteUpgrades", bruteUpgrades = BruteRules.CloneState(self.bruteUpgrades) })
		return
	end
	local levels = self.bruteUpgrades[variant]
	local category, level = request.category, request.expectedNextLevel
	local cost = BruteRules.GetPurchaseCost(levels, category, level)
	local spend = self.data.TrySpendCoins
	if category == "weapon" and level and cost then
		local template = ModelTemplates.FindWeapon(BruteRules.GetWeaponTier(level).model)
		if not template then
			Net.FireNotify(player, { kind = "BruteUpgrades", bruteUpgrades = BruteRules.CloneState(self.bruteUpgrades) })
			return
		end
	end
	if category and level and cost and spend and spend(player, cost) then
		levels[category] = level
		if self.agents then
			AutomationAgents.SyncBruteUpgrades(self.agents, variant, levels.weapon or 1, levels.carryTool or 1)
		end
		Net.Broadcast({ kind = "BruteUpgrades", bruteUpgrades = BruteRules.CloneState(self.bruteUpgrades) })
		self:Changed()
	else
		Net.FireNotify(player, { kind = "BruteUpgrades", bruteUpgrades = BruteRules.CloneState(self.bruteUpgrades) })
	end
end
function Manager.OnRequest(self: Manager, player: Player, request: Types.Request): ()
	local record = self.players[player]
	if not record or record.closing or self.closing or not self.data.IsActive(player) then
		return
	end
	local now = workspace:GetServerTimeNow()
	if request.action == "Sync" then
		if now - record.lastSync < 1 then
			return
		end
		record.lastSync = now
		self:SyncPersonal(player, record)
		Net.FireNotify(player, { kind = "State", snapshot = self:Snapshot() })
		local histories: {{id: string,item: Types.Item,revision: number,state: Types.VisualState,segments: {Types.VisualSegment}}}={}
		for _,item in self.items do
			local state=item.visualState
			if state then
				local segments: {Types.VisualSegment}={}
				for _,segment in state.segments do table.insert(segments,segment) end
				table.insert(histories,{id=item.id,item=item,revision=state.revision,state=state,segments=segments})
			end
		end
		self.scope:Spawn(function(): ()
			local packets=0
			for _,history in histories do
				for first=1,#history.segments,Config.Paint.Network.VisualBatchSize do
					if self.items[history.id]~=history.item or history.item.visualState~=history.state or self.players[player]~=record or record.closing then break end
					local chunk: {Types.VisualSegment}={}
					for index=first,math.min(first+Config.Paint.Network.VisualBatchSize-1,#history.segments) do table.insert(chunk,history.segments[index]) end
					Net.FireNotify(player,{kind="VisualSnapshot",id=history.id,segments=chunk,visualRevision=history.revision})
					packets+=1
					if packets%Config.Paint.Network.VisualPacketsPerTick==0 then task.wait() end
				end
			end
			if self.players[player]==record and not record.closing then Net.FireNotify(player,{kind="SyncComplete"}) end
		end)
		return
	end
	if not self:Root(player) then
		return
	end
	if self.horror and (self.horror:IsPlayerDead(player) or self.horror:IsPlayerWallLocked(player)) then
		return
	end
	local painting = self.paint ~= nil and self.paint.player == player
	if request.action == "Sprint" then
		record.movement.wanted = request.sprint == true and not painting
		return
	end
	if request.action == "PersonalUpgrade" then
		if not painting and now - record.lastUpgrade >= 0.15 then
			record.lastUpgrade = now
			self:TryPersonalUpgrade(player, record, request)
		end
		return
	end
	if request.action == "BruteUpgrade" then
		if not painting and now - record.lastUpgrade >= 0.15 then
			record.lastUpgrade = now
			self:TryBruteUpgrade(player, record, request)
		end
		return
	end
	if request.action == "Paint" then
		self:Paint(player, request)
		return
	end
	if request.action=="PaintVisual" then self:PaintVisual(player,request);return end
	if request.action == "PaintBrush" then
		local session = self.paint
		if not session or session.player ~= player or request.session ~= session.token or session.releaseAt then
			return
		end
		local visible = request.brushVisible == true
		local glow = request.brushGlow == true
		local wasVisible = session.lastBrushVisible == true
		if not visible then
			if not wasVisible then
				return
			end
		else
			local last = session.lastBrushBroadcast or 0
			if wasVisible and now - last < 0.045 then
				return
			end
		end
		session.lastBrushBroadcast = now
		session.lastBrushVisible = visible
		local item = self.items[session.id]
		Net.Broadcast({
			kind = "PaintBrush",
			id = session.id,
			totemId = if visible and item then item.totemId else nil,
			session = session.token,
			actor = player.UserId,
			brushTip = if visible then request.brushTip else nil,
			brushNormal = if visible then request.brushNormal else nil,
			brushPressed = if visible then request.brushPressed == true else nil,
			brushVisible = visible,
			brushGlow = if visible and glow then true else nil,
		})
		return
	end
	if request.action == "ResetView" then
		local session = self.paint
		local item = session and self.items[session.id]
		if Config.Paint.Flip.RotationEnabled and session and item and session.player == player and request.session == session.token and not session.finishing
			and (not session.readyAt or now >= session.readyAt)
			and session.orientation ~= CFrame.identity then
			Painting.SetPose(session, item, Scene.TablePose(), CFrame.identity)
			SyncBatchPose(session, item)
			Net.Broadcast({ kind = "PaintPose", id = item.id, session = session.token, orientation = CFrame.identity, progress = item.progress, started = now })
		end
		return
	end
	if request.action=="EndPaint" then
		local session=self.paint
		if session and not session.releaseAt and session.player==player and session.token==request.session and (request.sequence or 0)==(session.visualSequence or 0) then
			local complete=session.finishing
			self:EndPaint(player, complete == true and request.continuePaint == true)
			if complete then self:Tell(player,"RuneComplete") end
			self:Changed()
		end
		return
	end
	-- 战斗链路有独立冷却与命中校验，不参与通用 0.12s 请求节流。
	if request.action == "FireBullets" then
		self:FireBullets(player, request)
		return
	end
	if request.action == "BulletHit" then
		self:BulletHit(player, request)
		return
	end
	if request.action == "Attack" then
		self:Attack(player, request)
		return
	end
	if request.action == "ShootingState" then
		self:SetShootingState(player, request)
		return
	end
	if request.action == "Throw" then
		self:Throw(player, request)
		return
	end
	local target = request.target
	local pickupItem = if request.action == "Interact" and target then self.items[target] else nil
	local bodyPickup = pickupItem ~= nil and pickupItem.kind == "Body" and pickupItem.holder == nil
		and pickupItem.version == request.version
	-- 仅成功拾取后允许同一节流窗口内继续点按其他白膜；无效请求仍走通用节流。
	if now - record.lastRequest < 0.12 and not (record.lastRequestPickedUpBody and bodyPickup) then
		return
	end
	record.lastRequest = now
	record.lastRequestPickedUpBody = nil
	if self.paint and self.paint.player == player then
		if request.session ~= self.paint.token then
			return
		end
		return
	end
	local changed = false
	if request.action == "UnlockFacility" then
		local facilityId = request.facilityId or (if target then tonumber(target) else nil)
		if facilityId and facilityId >= 1 and facilityId % 1 == 0 then
			self:TryUnlockFacility(player, facilityId)
		end
		return
	end
	if request.action == "TakeTable" then
		if not self:Held(player) and not self.paint and self.tableId then
			if not self:Near(player, Scene.TableInteract.Position, Scene.StationRange("Table"), nil) then
				self:Tell(player, "StationTooFar")
				return
			end
			local item = self.items[self.tableId]
			if item and self:TakeBody(player, item) then
				self.tableId = nil
				changed = true
			end
		end
	elseif request.action == "Interact" and target then
		local positions: { [string]: Vector3 } = {
			Pool = Scene.PoolPickup.Position,
			Table = Scene.TableInteract.Position,
			Altar = Scene.Altar.Position,
			Shelf = Scene.Shelf.Position,
			Sigil = Scene.SigilPosition,
		}
		if Scene.ChutePrompt then
			positions.Chute = Scene.ChutePrompt.Position
		end
		if Scene.AutoRuneOutputPrompt then
			positions.AutoOutput = Scene.AutoRuneOutputPrompt.Position
		end
		if Scene.AutoShelfPickup then
			positions.AutoShelf = Scene.AutoShelfPickup.Position
		end
		local position = positions[target]
		if position then
			if request.version ~= self.stationVersions[target] then
				self:Tell(player, "StationChanged")
				return
			end
			if not self:Near(player, position, Scene.StationRange(target), nil) then
				self:Tell(player, "StationTooFar")
				return
			end
			if target == "Pool" then
				changed = self:Pool(player)
			elseif target == "Table" then
				changed = self:Table(player)
			elseif target == "Altar" then
				changed = self:Altar(player)
			elseif target == "Shelf" then
				changed = self:Shelf(player)
			elseif target == "Chute" then
				changed = self:Chute(player)
			elseif target == "AutoOutput" then
				changed = self:AutoOutput(player)
			elseif target == "AutoShelf" then
				changed = self:AutoShelf(player)
			else
				changed = self:Submit(player)
			end
		else
			changed = self:PickUpItem(player, target, request.version)
			if changed and bodyPickup then
				record.lastRequestPickedUpBody = true
			end
		end
	end
	if changed then
		self:Changed()
	end
end
local function RemoveMutatingBodyFromPaint(self: Manager, item: Types.Item): ()
	local session = self.paint
	if self.tableId == item.id then self.tableId = nil end
	if not session then return end
	local batch = session.batch or {}
	if session.id == item.id then
		local replacement = batch[1]
		if replacement then
			local followers = table.clone(batch)
			table.remove(followers, 1)
			if self:BeginPaint(session.player, replacement, nil, followers) then
				return
			end
		end
		self:EndPaint(session.player, false)
		return
	end
	local index = table.find(batch, item)
	if not index then return end
	table.remove(batch, index)
	for followerIndex = index, #batch do
		local body = batch[followerIndex]
		body.paintSlot = followerIndex + 1
		body.paintArrival = nil
		body.version += 1
	end
	local center = self.items[session.id]
	if center then SyncBatchPose(session, center) end
end

local function RemoveMutatingBodyFromAutomation(self: Manager, id: string, now: number): ()
	if self.autoIntakeSlides[id] or table.find(self.autoIntakeQueue, id) then
		SyncAutoIntakeSlots(self, now)
	end
	if self.autoRuneItemId == id then
		self.autoRuneItemId = nil
		self.autoRuneEnds = 0
		self.autoRuneIntake, self.autoRuneSegments, self.autoRuneCursor = nil, nil, 0
		for index = #self.autoRuneVisualQueue, 1, -1 do
			if self.autoRuneVisualQueue[index].id == id then table.remove(self.autoRuneVisualQueue, index) end
		end
	end
	local outputIndex = table.find(self.autoPaintedVisible, id)
	if outputIndex then
		table.remove(self.autoPaintedVisible, outputIndex)
		self.autoOutputSlides[id] = nil
		self:ReplenishAutoPaintedVisible(now)
	end
	for index, slide in self.autoOverflowSlides do
		if slide.id == id then
			table.remove(self.autoOverflowSlides, index)
			self.autoPaintedOverflowCount = math.max(0, self.autoPaintedOverflowCount - 1)
			break
		end
	end
	if self.autoSmelterItemId == id then
		self.autoSmelterItemId = nil
		self.autoSmelterEnds = 0
		self.autoTransfer = nil
		Scene.SetAutoTransferLight(false)
	end
end

local function MutationFlightPose(item: Types.Item, now: number): CFrame?
	local toss = item.poolToss
	if not toss or not toss.kinematic then return nil end
	local elapsed = math.max(0, now - toss.started)
	local duration = math.max(0.01, if toss.arriveAt then toss.arriveAt - toss.started else toss.duration or 0)
	if elapsed >= duration then return nil end
	local alpha = elapsed / duration
	local position: Vector3
	if toss.segments and #toss.segments > 0 then
		position = ThrowArc.SampleSegments(toss.segments, elapsed, workspace.Gravity)
	elseif toss.chuteDropFrom then
		position = CageStackRules.SampleChuteTwoStagePosition(toss.from.Position, toss.chuteDropFrom, toss.target.Position,
			elapsed, Physics.PoolTossSeconds, duration, Physics.PoolTossArcHeight, Physics.PoolDropSpeed, workspace.Gravity)
	else
		position = CageStackRules.SampleTossArc(toss.from.Position, toss.target.Position, Physics.PoolTossArcHeight, alpha)
	end
	return CFrame.new(position) * toss.from.Rotation:Lerp(toss.target.Rotation, alpha)
end

function Manager.ReserveMutatingBody(self: Manager, allowFallbackBody: boolean?): (Types.Item?, ("Pool" | "Chute")?)
	local now = workspace:GetServerTimeNow()
	if #self.pool == 0 and self.poolOverflowCount > 0 then
		self:ReplenishPoolVisible()
	end
	if #self.chuteVisible == 0 and self.chuteOverflowCount > 0 then
		self:ReplenishChuteVisible()
	end
	local candidates: { Types.Item } = {}
	for _, item in self.items do
		if item.kind ~= "Body" or item.mutatedOnce or item.stage == "Mutating" or item.model.Parent == nil then continue end
		local position = (MutationFlightPose(item, now) or ModelPivot(item.model)).Position
		if HorrorZoneService.IsBasementLayer(HorrorZoneService.ClassifyPosition(position)) then
			table.insert(candidates, item)
		end
	end
	if #candidates == 0 then
		local item = if allowFallbackBody then CreateStationBody(self, "Mutating", "Mutating", Scene.PoolPose(1)) else nil
		if not item then return nil, nil end
		item.mutatedOnce = true
		self:Changed()
		return item, "Pool"
	end

	local item = candidates[random:NextInteger(1, #candidates)]
	local id, location, carrier = item.id, item.location, item.holder
	local flightPose = MutationFlightPose(item, now)
	local position = (flightPose or ModelPivot(item.model)).Position
	local poolIndex, chuteIndex = table.find(self.pool, id), table.find(self.chuteVisible, id)
	local cage = item.cageState and item.cageState.cage
	local sourceCage: ("Pool" | "Chute")? = nil
	if poolIndex or cage == "Pool" or location == "Pool" then
		if poolIndex then table.remove(self.pool, poolIndex) end
		RemoveFromCageAndCollapse(self, "Pool", id, now)
		if Scene.CageRetains("Pool", position) then sourceCage = "Pool" end
	elseif chuteIndex or cage == "Chute" or location == "Chute" then
		if chuteIndex then table.remove(self.chuteVisible, chuteIndex) end
		RemoveFromCageAndCollapse(self, "Chute", id, now)
		if Scene.CageRetains("Chute", position) then sourceCage = "Chute" end
	end
	Carry.Detach(item, false)
	if flightPose then
		local model = item.model
		model:PivotTo(flightPose)
	end
	NPC.StopMotion(item)
	item.stage, item.location = "Mutating", "Mutating"
	item.mutatedOnce, item.streetSlot = true, false
	item.convertEnds = nil
	item.version += 1
	self.pendingCageCollide[id] = nil
	if location == "Table" then
		BodyPlacementMarkers.RestoreModel(item.model)
		item.paintSlot = nil
		RemoveMutatingBodyFromPaint(self, item)
		item.visualState = nil
	end
	if carrier then
		local record = self.players[carrier]
		self:Restack(carrier, record == nil or record.depositQueue == nil)
	end
	if IsAutomationLocation(location) then
		RemoveMutatingBodyFromAutomation(self, id, now)
		if location == "BruteCarried" then
			AutomationAgents.ClearBruteCarryAttributes(item.model)
		end
	end
	if poolIndex then self:ReplenishPoolVisible() end
	if chuteIndex then self:ReplenishChuteVisible() end
	self:Changed()
	return item, sourceCage
end

function Manager.DestroyMutatingBody(self: Manager, itemId: string): ()
	local item = self.items[itemId]
	if not item then
		return
	end
	Carry.Detach(item, false)
	NPC.StopMotion(item)
	self.items[itemId] = nil
	if item.model.Parent then
		item.model:Destroy()
	end
	self:Changed()
end

function Manager.ResetSession(self: Manager): ()
	if self.paint then
		self:EndPaint(self.paint.player, false)
	end
	Door.Reset()
	for player, record in self.players do
		self:ReleasePlayer(player)
		self:ReleasePotions(player)
		if self.gunCombat then
			self.gunCombat:SetShootingState(player, { shooting = false } :: Types.Request)
			self.gunCombat:OnPlayerRemoving(player)
		end
		local backpack = player:FindFirstChild("Backpack")
		if backpack then
			for _, child in backpack:GetChildren() do
				if child:IsA("Tool") then
					child:Destroy()
				end
			end
		end
		if player.Character then
			for _, child in player.Character:GetChildren() do
				if child:IsA("Tool") then
					child:Destroy()
				end
			end
		end
		record.levels = PersonalRules.New()
		record.movement = PersonalMovement.New()
		record.carryOverflowCount = 0
		record.depositQueue = nil
	end
	if self.agents then
		AutomationAgents.Destroy(self.agents)
		self.agents = nil
	end
	for _, slide in self.autoOverflowSlides do
		if slide.model.Parent ~= nil then
			slide.model:Destroy()
		end
	end
	for _, item in self.items do
		Carry.Detach(item, false)
		NPC.StopMotion(item)
		if item.model.Parent then
			item.model:Destroy()
		end
	end
	table.clear(self.items)
	table.clear(self.pool)
	table.clear(self.poolStack)
	table.clear(self.chuteVisible)
	table.clear(self.chuteStack)
	table.clear(self.shelfCounts)
	table.clear(self.shelfVisible)
	table.clear(self.autoPaintedVisible)
	table.clear(self.autoIntakeQueue)
	table.clear(self.autoIntakeSlides)
	table.clear(self.autoOutputSlides)
	table.clear(self.autoOverflowSlides)
	table.clear(self.autoRuneVisualQueue)
	table.clear(self.autoShelfVisible)
	table.clear(self.pendingCageCollide)
	self.poolOverflowCount = 0
	self.chuteOverflowCount = 0
	self.autoPaintedOverflowCount = 0
	self.autoShelfCount = 0
	self.tableId = nil
	self.altarId = nil
	self.altarEnds = 0
	self.altarHeld = false
	self.autoRuneItemId = nil
	self.autoRuneEnds = 0
	self.autoRuneIntake = nil
	self.autoRuneSegments = nil
	self.autoRuneCursor = 0
	self.autoSmelterItemId = nil
	self.autoTransfer = nil
	self.autoSmelterEnds = 0
	Scene.SetAutoTransferLight(false)

	table.clear(self.unlockedFacilities)
	table.clear(self.unlockLocks)
	self.bruteUpgrades = BruteRules.New()

	for model, restores in self.hiddenFacilities do
		for _, restore in restores do
			restore()
		end
		model:SetAttribute("Unlocked", nil)
	end
	table.clear(self.hiddenFacilities)
	for _, restores in self.dimmedFacilityLights do
		for _, restore in restores do
			restore()
		end
	end
	table.clear(self.dimmedFacilityLights)
	for _, restore in self.padRestores do
		restore()
	end
	for _, restore in self.coverRestores do
		restore()
	end
	self:InitFacilityWorldState()

	if NPC and NPC.ResetCrowd then
		NPC.ResetCrowd()
	end
	for _ = 1, Config.Npc.Street.Population do
		local item = NPC.Spawn(self.runtime, self.items)
		if item then
			self.items[item.id] = item
		end
	end
	for player, record in self.players do
		self:SyncPersonal(player, record)
	end
	self:Changed()
end

function Manager.ReleasePlayer(self: Manager, player: Player): ()
	local record = self.players[player]
	if record then
		record.depositQueue = nil
	end
	self:EndPaint(player)
	local stack = self:Carried(player)
	local character = player.Character
	local root = character and character:FindFirstChild("HumanoidRootPart")
	local origin = if root and root:IsA("BasePart") then root.Position else Scene.PoolPickup.Position
	local right = if root and root:IsA("BasePart") then root.CFrame.RightVector else Vector3.xAxis
	if #stack == 0 then
		local held = self:Held(player)
		if held then
			local primary = held.model.PrimaryPart
			Carry.Drop(held, if primary then primary.Position else origin)
		end
	else
		for index, item in stack do
			local primary = item.model.PrimaryPart
			local base = if primary then primary.Position else origin
			Carry.Drop(item, base + right * (index - 1) * Physics.CarryReleaseSpacing, index == #stack)
		end
	end
	if record then
		local activeBodies = 0
		for _, item in self.items do
			if item.kind == "Body" and item.model.Parent ~= nil and item.location ~= "Pool" and not IsAutomationLocation(item.location) then
				activeBodies += 1
			end
		end
		local remaining = math.max(0, Config.Npc.Street.MaximumBodies - activeBodies)
		local spawnCount = math.min(record.carryOverflowCount, remaining)
		local overflowToPool = record.carryOverflowCount - spawnCount
		for index = 1, spawnCount do
			local offset = Vector3.new((index - 1) % 5 - 2, 0, math.floor((index - 1) / 5) + 1)
			local position = origin + offset * Physics.CarryReleaseSpacing
			local body = CreateStationBody(self, "Ground", "Unpainted", CFrame.new(position))
			if body then
				Carry.Drop(body, position, false)
			end
		end
		if overflowToPool > 0 then
			self.poolOverflowCount += overflowToPool
		end
		record.carryOverflowCount = 0
	end
	self:Changed()
end
function Manager.GiveWeapon(self: Manager, player: Player, level: number): ()
	local character = player.Character
	local humanoid = character and character:FindFirstChildOfClass("Humanoid")
	local backpack = player:FindFirstChild("Backpack")
	local template = ModelTemplates.FindWeapon(PersonalRules.GetWeaponTier(level).model)
	if not character or not humanoid or humanoid.Health <= 0 or not backpack or not template then return end
	local weapon = template:Clone()
	EnsureGunCombat(self):BindWeaponTool(weapon)
	local containers: {Instance} = {character, backpack}
	for _, container in containers do
		for _, child in container:GetChildren() do
			if child:IsA("Tool") and PersonalRules.WeaponLevel(child.Name) then child:Destroy() end
		end
	end
	weapon.Parent = backpack
	if not self:Held(player) and not (self.paint and self.paint.player == player) then humanoid:EquipTool(weapon) end
end
function Manager.OnCharacter(self: Manager, player: Player, character: Model): ()
	local record = self.players[player]
	if not record or not record.scope.alive or record.closing then
		return
	end
	if record.characterScope then
		record.characterScope:Destroy()
		record.characterScope = nil
	end
	self:ReleasePlayer(player)
	local humanoidInst = character:WaitForChild("Humanoid", 10)
	if not record.scope.alive or record.closing or player.Character ~= character then
		return
	end
	if not humanoidInst or not humanoidInst:IsA("Humanoid") then
		return
	end
	local humanoid: Humanoid = humanoidInst
	local rootInst = character:WaitForChild("HumanoidRootPart", 10)
	if not record.scope.alive or record.closing or player.Character ~= character then
		return
	end
	if not rootInst or not rootInst:IsA("BasePart") then
		return
	end
	local root: BasePart = rootInst
	if PersonalRules.GetCarryTier(record.levels.carryTool).model ~= "" then
		character:WaitForChild("UpperTorso", 5)
		if not record.scope.alive or record.closing or player.Character ~= character then return end
	end
	local defaultSpawn = Scene.Spawn.CFrame * CFrame.new(0, 4, 0)
	root.CFrame = if self.horror then self.horror:GetSpawnCFrame(player, defaultSpawn) else defaultSpawn
	if self.horror then
		self.horror:OnCharacterAdded(player)
	end
	record.movement = PersonalMovement.New()
	humanoid.WalkSpeed = PersonalRules.GetMoveTier(record.levels.moveSpeed).walk
	PersonalMovement.Publish(record.movement, character, humanoid.WalkSpeed, false)
	self:SyncPersonal(player, record)
	local backpack = player:WaitForChild("Backpack", 10)
	if not record.scope.alive or record.closing or player.Character ~= character or not backpack then
		return
	end
	if record.characterScope then
		record.characterScope:Destroy()
	end
	local characterScope = Lifecycle.new()
	record.characterScope = characterScope
	for _, child in backpack:GetChildren() do
		if child:IsA("Tool") and child.Name ~= "Potion" then
			child:Destroy()
		end
	end
	local reserve = player:FindFirstChild(PotionReserveName)
	if reserve then
		for _, child in reserve:GetChildren() do
			if child:IsA("Tool") then
				child.Parent = backpack
			end
		end
	end
	if not humanoid:FindFirstChildOfClass("Animator") then
		local animator = Instance.new("Animator")
		animator.Parent = humanoid
	end
	self:GiveWeapon(player, record.levels.weapon)
	characterScope:Connect(humanoid.Died:Connect(function(): ()
		self:ReleasePlayer(player)
		if self.horror then
			self.horror:OnPlayerDied(player)
		end
	end))
end
function Manager.AddPlayer(self: Manager, player: Player): ()
	if self.players[player] or self.closing then
		return
	end
	if not self.data.IsActive(player) then return end
	local record: PlayerRecord = {
		scope = Lifecycle.new(), characterScope = nil, lastAttack = 0, lastThrow = 0,
		lastRequest = 0, lastSync = 0, lastUpgrade = -math.huge, closing = false,
		levels = PersonalRules.New(), movement = PersonalMovement.New(), carryOverflowCount = 0,
	}
	self.players[player] = record
	record.scope:Connect(player.CharacterRemoving:Connect(function(character: Model): ()
		record.movement = PersonalMovement.New()
		if record.characterScope then
			record.characterScope:Destroy()
			record.characterScope = nil
		end
		if self:CarryCount(player, record) > 0 then self:ReleasePlayer(player) end
		self:RescuePotions(player, character)
	end))
	record.scope:Connect(player.CharacterAdded:Connect(function(character: Model): ()
		self:OnCharacter(player, character)
	end))
	if player.Character then
		record.scope:Spawn(function(): ()
			local character = player.Character
			if character then
				self:OnCharacter(player, character)
			end
		end)
	end
	self:SyncPersonal(player, record)
	Net.FireNotify(player, { kind = "State", snapshot = self:Snapshot() })
	if self.horror then
		self.horror:AddPlayer(player)
	end
end
function Manager.RemovePlayer(self: Manager, player: Player): ()
	if self.removing[player] then
		return
	end
	local record = self.players[player]
	if not record then
		return
	end
	self.removing[player] = true
	record.closing = true
	if self.horror then
		self.horror:RemovePlayer(player)
	end
	self:ReleasePlayer(player)
	self:ReleasePotions(player)
	if self.gunCombat then
		self.gunCombat:OnPlayerRemoving(player)
	end
	if record.characterScope then
		record.characterScope:Destroy()
		record.characterScope = nil
	end
	record.scope:Destroy()
	self.players[player] = nil
	self.removing[player] = nil
end
function Manager.Update(self: Manager): ()
	if self.closing then
		return
	end
	local now = workspace:GetServerTimeNow()
	local changedMotion = false
	if self.players then
		for player, record in self.players do
			while record.depositQueue and now >= record.depositQueue.nextAt do
				if LaunchNextDeposit(self, player, record, now) then
					changedMotion = true
				end
			end
		end
	end
	for _, item in self.items do
		local carrier = item.holder
		if carrier and item.kind == "Body" and item.model.Parent == nil then
			Carry.Detach(item, not self:HasOtherBodies(carrier, item))
			self.items[item.id] = nil
			self:Restack(carrier)
			changedMotion = true
			continue
		end
		if item.carryTransition then Carry.AdvanceTransition(item, now) end
		local altarToss = item.altarToss
		if altarToss then
			if not item.model:IsDescendantOf(workspace) then
				self.items[item.id] = nil
				changedMotion = true
			elseif Carry.AdvanceAltarToss(item, now) then
				item.convertEnds = altarToss.landEnds + Config.Processing.Altar.ConversionSeconds
				changedMotion = true
			end
		elseif item.poolToss and item.poolToss.kind == "Manual" then
			local function OnSettled(settled: Types.Item): ()
				self:SettleThrown(settled)
			end
			if Carry.AdvanceManualToss(item, now, OnSettled, self:IsFacilityUnlocked(FacilityId.FastChute)) then
				changedMotion = true
			end
		elseif item.poolToss and Carry.AdvancePoolToss(item, now) then
			if Config.Processing.Storage.KinematicCageEnabled and item.cageState and not item.cageState.overflowRecycle then
				TryEnableCageCollide(self, item, now)
				if item.location == "Chute" then
					MarkChuteEntered(item, now)
				end
			end
			changedMotion = true
		elseif item.kind == "Body" and item.model.Parent and item.poolToss == nil
			and not item.fall and item.model:GetAttribute("PhysicsMode") == "Loose"
			and (item.location == "Ground" or item.location == "Pool" or item.location == "Chute")
		then
			local torso = item.model:FindFirstChild("UpperTorso")
			if torso and torso:IsA("BasePart") then
				local cage = item.model:GetAttribute("CageContained") :: string?
				if item.location == "Ground" then
					if cage and not Scene.CageRetains(cage, torso.Position) then
						Ragdoll.SetCageContained(item.model, nil)
						cage = nil
					elseif not cage then
						local entered = Scene.CageAt(torso.Position, self:IsFacilityUnlocked(FacilityId.FastChute))
						if entered then
							Carry.Contain(item, entered)
							cage = entered
						end
					end
				end
				if cage and Scene.IsSoftCageEnabled(cage) then
					local ownerId = item.model:GetAttribute("PhysicsOwnerUserId")
					if typeof(ownerId) ~= "number" or Players:GetPlayerByUserId(ownerId) == nil then
						local floor = Scene.CageFloor(cage)
						if floor then
							CageGeometry.ApplySoftBounceToModel(item.model, floor.CFrame, floor.Size, Scene.CageInset(cage))
						end
					end
				end
			end
		end
	end
	local painting = self.paint
	if painting and painting.releaseAt and now >= painting.releaseAt then
		self:EndPaint(painting.player)
		changedMotion = true
	end
	if Manager.StepAutomation and self:StepAutomation(now) then
		changedMotion = true
	end
	if Manager.StepAutomationAgents and self:StepAutomationAgents(now) then
		changedMotion = true
	end
	if NPC and NPC.StepCrowd and now >= self.nextCrowdStep then
		local interval = Config.Npc.Rvo.CrowdStepInterval or 0.05
		local prevStep = self.nextCrowdStep
		local stepDt = if prevStep > 0 then math.clamp(now - prevStep + interval, interval, 0.2) else interval
		self.nextCrowdStep = now + interval
		local obstacles: { { id: string, position: Vector3, velocity: Vector3, radius: number, locked: boolean } } = {}
		local obsRadius = Config.Npc.Rvo.DynamicObstacleRadius or 2.0
		if self.players then
			for player in self.players do
				local character = player.Character
				local root = if character then character:FindFirstChild("HumanoidRootPart") else nil
				if root and root:IsA("BasePart") then
					local okVel, rawVel = pcall(function(): Vector3
						return root.AssemblyLinearVelocity
					end)
					local vel = if okVel and typeof(rawVel) == "Vector3" then rawVel else Vector3.zero
					table.insert(obstacles, {
						id = "p:" .. tostring(player.UserId),
						position = root.Position,
						velocity = Vector3.new(vel.X, 0, vel.Z),
						radius = obsRadius,
						locked = false,
					})
				end
			end
		end
		if self.agents and self.agents.brutes then
			for id, brute in self.agents.brutes do
				if brute.root and brute.root.Parent then
					local moving = brute.motionState == "Walk" or brute.motionState == "Carry"
					local vel = if moving then brute.facing * Config.Automation.Brute.WalkSpeed else Vector3.zero
					table.insert(obstacles, {
						id = "b:" .. id,
						position = brute.root.Position,
						velocity = vel,
						radius = obsRadius,
						locked = not moving,
					})
				end
			end
		end
		NPC.StepCrowd(self.items, obstacles, now, stepDt)
	end
	if now < self.nextUpdate then
		if changedMotion then
			self:Changed()
		else
			FlushAutoRuneVisuals(self)
		end
		return
	end
	self.nextUpdate = now + 0.1
	local changed = changedMotion
	if Config.Processing.Storage.KinematicCageEnabled then
		local recycleIds: { string } = {}
		for id, item in self.items do
			local cageState = item.cageState
			if cageState and cageState.overflowRecycle and cageState.recycleAt and now >= cageState.recycleAt then
				table.insert(recycleIds, id)
			end
		end
		for _, id in recycleIds do
			local item = self.items[id]
			if item and item.cageState then
				local cage = item.cageState.cage
				self.pendingCageCollide[id] = nil
				self.items[id] = nil
				if item.model.Parent then
					item.model:Destroy()
				end
				if cage == "Pool" then
					self.poolOverflowCount += 1
				else
					self.chuteOverflowCount += 1
				end
				changed = true
			end
		end
		local pendingIds: { string } = {}
		for id in self.pendingCageCollide do
			table.insert(pendingIds, id)
		end
		for _, id in pendingIds do
			local item = self.items[id]
			if not item or item.model.Parent == nil or not item.cageState then
				self.pendingCageCollide[id] = nil
			else
				TryEnableCageCollide(self, item, now)
			end
		end
	end
	local count, bodies = 0, 0
	for _, item in self.items do
		local carrier = item.holder
		if Carry.Update(item, now) then
			if carrier then
				self:Restack(carrier)
			end
			changed = true
		end
		if item.streetSlot then
			count += 1
		end
		if item.kind == "Body" and item.model.Parent ~= nil and item.location ~= "Pool" and not IsAutomationLocation(item.location) then
			bodies += 1
		end
		if item.kind == "Body" then
			if NPC and not NPC.StepCrowd then
				NPC.Update(item, now)
			end
			if (item.location == "Pool" or item.location == "Chute") and item.poolToss == nil and item.model:GetAttribute("PhysicsMode") == "Loose" then
				Ragdoll.LimitVelocity(item.model)
			elseif item.hits >= Config.Npc.Street.StunHits and not item.fall and item.model:GetAttribute("PhysicsMode") == "Loose" then
				Ragdoll.LimitVelocity(item.model)
			end
		end
		local primary = if item.location == "Toolbar" or item.model.Parent == nil then nil else item.model.PrimaryPart
		local torso = if primary then (item.model:FindFirstChild("UpperTorso") :: BasePart?) or primary else nil
		local bodyPos = if torso and torso:IsA("BasePart") then torso.Position elseif primary then primary.Position else nil
		if item.kind == "Body" and item.location == "Pool" and item.poolToss == nil and bodyPos then
			if item.model:GetAttribute("PhysicsMode") == "CageStatic" then
				-- 运动学静态池内白膜不再执行物理越界回拉与睡眠检测
			elseif not Scene.PoolContains(bodyPos) then
				local occupied, avoidPlayers = CollectCageOccupied(self, "Pool")
				Carry.RecoverInCage(item, "Pool", Scene.PoolDropTarget(random, occupied, avoidPlayers), now)
				changed = true
			elseif item.model:GetAttribute("PhysicsMode") == "Loose" then
				StepCageSleep(self, item, "Pool", now)
			end
		elseif item.kind == "Body" and item.location == "Chute" and item.poolToss == nil and bodyPos then
			if item.model:GetAttribute("PhysicsMode") == "CageStatic" then
				-- 运动学静态落料区白膜不再执行物理越界回拉与睡眠检测
			elseif not Scene.ChutePileContains(bodyPos) then
				local occupied, avoidPlayers = CollectCageOccupied(self, "Chute")
				Carry.RecoverInCage(item, "Chute", Scene.ChuteDropTarget(random, occupied, avoidPlayers, false), now)
				changed = true
			elseif item.model:GetAttribute("PhysicsMode") == "Loose" then
				StepCageSleep(self, item, "Chute", now)
			end
		elseif item.kind == "Body" and item.location == "Ground" and item.stage ~= "Painted"
			and item.holder == nil and item.poolToss == nil
			and (item.fall == nil or now >= item.fall.started + Physics.Presentation.Fall.PhysicsSeconds)
			and torso and torso:IsA("BasePart") and bodyPos
		then
			if PartSpeed(torso) <= Physics.ManualThrow.PoolSettleSpeed then
				if Scene.PoolBasinContains(bodyPos) then
					if Config.Processing.Storage.KinematicCageEnabled then
						PlaceIntoCageKinematic(self, item, "Pool", ModelPivot(item.model), 0, 0, bodyPos, nil, "Pool", false)
					else
						if not table.find(self.pool, item.id) then
							table.insert(self.pool, item.id)
						end
						Carry.FinishPool(item)
					end
					changed = true
				elseif self:IsFacilityUnlocked(GameData.FacilityId.FastChute) and Scene.ChuteLandingContains(bodyPos) then
					if Config.Processing.Storage.KinematicCageEnabled then
						PlaceIntoCageKinematic(self, item, "Chute", ModelPivot(item.model), 0, 0, bodyPos, nil, "Chute", false)
					else
						if not table.find(self.chuteVisible, item.id) then
							table.insert(self.chuteVisible, item.id)
						end
						Carry.FinishChute(item)
						MarkChuteEntered(item, now)
					end
					changed = true
				end
			end
		elseif item.location ~= "Altar" and not IsAutomationLocation(item.location) and primary and primary.Position.Y < -40 then
			carrier = item.holder
			if carrier then
				self:EndPaint(carrier)
			end
			local keep = carrier ~= nil and self:HasOtherBodies(carrier, item)
			Carry.Drop(item, Vector3.new(0, -100, 0), not keep)
			if carrier and keep then
				self:Restack(carrier)
			end
			item.streetSlot = false
			changed = true
		end
	end
	if count < Config.Npc.Street.Population and bodies < Config.Npc.Street.MaximumBodies and now >= self.nextSpawn then
		local item = NPC.Spawn(self.runtime, self.items)
		if item then
			self.items[item.id] = item
			changed = true
		end
		self.nextSpawn = now + Config.Npc.Street.SpawnInterval
	end
	local ready: { Types.Item } = {}
	for _, item in self.items do
		if item.kind == "Body" and item.location == "Altar" and item.convertEnds and now >= item.convertEnds then
			table.insert(ready, item)
		end
	end
	table.sort(ready, function(a: Types.Item, b: Types.Item): boolean
		return (a.convertEnds or 0) < (b.convertEnds or 0)
	end)
	local altarOutput: Types.AltarOutput? = nil
	for _, item in ready do
		if self.items[item.id] ~= item then continue end
		local output: Types.AltarOutput = altarOutput or { bodyIds = {}, shelfIds = {} }
		table.insert(output.bodyIds, item.id)
		local shelfId = self:SpawnAltarPotion(item)
		if shelfId then table.insert(output.shelfIds, shelfId) end
		altarOutput = output
		changed = true
	end
	if self.paint and not self:Root(self.paint.player) then
		local player = self.paint.player
		self:EndPaint(player)
		changed = true
	end
	if changed then
		self:Changed(altarOutput)
	else
		FlushAutoRuneVisuals(self)
	end
	if self.players then
		for player in self.players do
			for _, facilityId in GameData.GetFacilityOrder() do
				if not self.unlockedFacilities[facilityId] and self:IsNearPad(player, facilityId) then
					if self:TryUnlockFacility(player, facilityId) then
						break
					end
				end
			end
		end
	end
end
function Manager.Close(self: Manager): ()
	self.closing = true
	Scene.SetAutoTransferLight(false)
	for _, slide in self.autoOverflowSlides do
		self.items[slide.id] = nil
		if slide.model.Parent ~= nil then
			slide.model:Destroy()
		end
	end
	table.clear(self.autoOverflowSlides)
	table.clear(self.autoOutputSlides)
	table.clear(self.autoIntakeSlides)
	table.clear(self.autoIntakeQueue)
	self.autoRuneIntake = nil
	for player in self.players do self:RemovePlayer(player) end
end
function Manager.BindThrowBarriers(self: Manager): ()
	local function Bind(folder: Instance?, kind: string?): ()
		if not folder then return end
		local isBaffle = kind == nil
		if not isBaffle then
			folder:SetAttribute("SoftCageEnabled", kind == "Pool")
		end
		for _, wall in folder:GetChildren() do
			if not wall:IsA("BasePart") then continue end
			wall.CollisionGroup = if isBaffle then Physics.ChuteBaffleGroup else Physics.CageWallGroup
			wall.CanCollide = false
			wall.CanQuery = false
			wall.CanTouch = false
			if isBaffle then
				wall.CustomPhysicalProperties = PhysicalProperties.new(1, 0.12, 0.05, 4, 4)
			end
		end
	end
	Bind(Scene.PoolAirWalls, "Pool")
	Bind(Scene.ChuteAirWalls, "Chute")
	Bind(Scene.ChuteBaffles, nil)
end

function Manager.Init(self: Manager): ()
	if self.initialized then
		return
	end
	self.initialized = true
	CollisionGroups.Init()
	self:BindThrowBarriers()
	self:InitFacilityWorldState()
	self.runtime.Parent = workspace
	self.scope:Own(self.runtime)
	if Physics.GroundRootEnabled then Ground.Init() end
	Door.Init(self.scope)
	Players.CharacterAutoLoads = false
	self.horror = HorrorManager.new({
		runtime = self.runtime,
		getActivePlayers = function(): { Player }
			local list: { Player } = {}
			for player, record in self.players do
				if not record.closing and self.data.IsActive(player) then
					table.insert(list, player)
				end
			end
			return list
		end,
		isPlayerPaintingTable = function(player: Player): boolean
			return self.paint ~= nil and self.paint.player == player
		end,
		releasePlayer = function(player: Player): ()
			self:ReleasePlayer(player)
		end,
		reserveMutatingBody = function(allowFallbackBody: boolean?): (Types.Item?, ("Pool" | "Chute")?)
			return self:ReserveMutatingBody(allowFallbackBody)
		end,
		destroyMutatingBody = function(itemId: string): ()
			self:DestroyMutatingBody(itemId)
		end,
		resetSession = function(): ()
			self:ResetSession()
		end,
		resetSessionCoins = function(): ()
			Info.ResetSessionCoins()
		end,
	})
	self.scope:Connect(Net.ConnectRequest(function(player: Player, request: Types.Request): ()
		self:OnRequest(player, request)
	end))
	self.scope:Connect(RunService.Heartbeat:Connect(function(dt: number): ()
		local now = workspace:GetServerTimeNow()
		for player, record in self.players do
			local character = player.Character
			if character and record.characterScope and not record.closing then
				local locked = (self.paint ~= nil and self.paint.player == player)
					or (self.horror ~= nil and (self.horror:IsPlayerWallLocked(player) or self.horror:IsPlayerDead(player)))
				PersonalMovement.Step(record.movement, character, record.levels.moveSpeed, locked, now, dt)
			end
		end
		if self.horror then
			self.horror:Step(dt, now)
		end
		self:Update()
	end))
	for facilityId, pad in Scene.UnlockPads do
		local trigger = pad:FindFirstChild("TriggerZone")
		if trigger and trigger:IsA("BasePart") then
			self.scope:Connect(trigger.Touched:Connect(function(hit: BasePart): ()
				if self.closing or self.unlockedFacilities[facilityId] then
					return
				end
				local ancestor: Instance? = hit.Parent
				while ancestor and not ancestor:IsA("Model") do
					ancestor = ancestor.Parent
				end
				local player = if ancestor and ancestor:IsA("Model") then Players:GetPlayerFromCharacter(ancestor) else nil
				if player then
					self:TryUnlockFacility(player, facilityId)
				end
			end))
		end
	end
	for _ = 1, Config.Npc.Street.Population do
		local item = NPC.Spawn(self.runtime, self.items)
		if item then
			self.items[item.id] = item
		end
	end
	self:Changed()
end
function Manager.Destroy(self: Manager): ()
	if not self.initialized then
		return
	end
	self.initialized = false
	self:Close()
	if self.horror then
		self.horror:Destroy()
		self.horror = nil
	end
	if self.agents then
		AutomationAgents.Destroy(self.agents)
		self.agents = nil
	end
	if NPC and NPC.ResetCrowd then
		NPC.ResetCrowd()
	end
	self.scope:Destroy()
end
return Manager
