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
local ServerMsg = require(script.Parent.ServerMsg)
local QuickCommandService = require(script.Parent.QuickCommandService)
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
local RuneTotemConfig = require(Shared.RuneTotemConfig)
local AutoRunePattern = require(Shared.AutoRunePattern)
local AutomationAgents = require(script.Parent.AutomationAgents)
local PersonalRules = require(Shared.PersonalUpgradeRules)
local BruteRules = require(Shared.BruteUpgradeRules)
local ProfileRules = require(Shared.PlayerProfileRules)
local PersonalMovement = require(script.Parent.PersonalMovement)
local ModelTemplates = require(Shared.ModelTemplates)
local BodyPlacementMarkers = require(Shared.BodyPlacementMarkers)
local ServerGunCombat = require(script.Parent.ServerGunCombat)
local GameAnalyticsTracker = require(script.Parent.GameAnalyticsTracker)
local HorrorRules = require(Shared.HorrorRules)
local ReconnectRules = require(Shared.ReconnectRules)
local StreetRules = require(Shared.StreetRules)
local HorrorManager = require(script.Parent.Horror.HorrorManager)
local HorrorZoneService = require(script.Parent.Horror.HorrorZoneService)
local StorageCageController = require(script.Parent.Processing.StorageCageController)
local AutomationController = require(script.Parent.Processing.AutomationController)
local PaintSessionController = require(script.Parent.Processing.PaintSessionController)
local PotionEconomyController = require(script.Parent.Processing.PotionEconomyController)
local CarryThrowController = require(script.Parent.Processing.CarryThrowController)
local CustomerController = require(script.Parent.Processing.CustomerController)
type PlayerData = {
	IsActive: (Player) -> boolean,
	CanAddCoins: (Player, number) -> boolean,
	AddCoins: (Player, number) -> boolean,
	CanSpendCoins: ((Player, number) -> boolean)?,
	SpendCoins: ((Player, number) -> boolean)?,
	TrySpendCoins: ((Player, number) -> boolean)?,
	IsManualTutorialCompleted: ((Player) -> boolean)?,
	SetManualTutorialCompleted: ((Player, boolean) -> boolean)?,
}
type PaintSession = Painting.Session
type DepositBatch = CarryThrowController.DepositBatch
type StowedEggBody = { item: Types.Item, preStage: string }
type PlayerRecord = {
	scope: Lifecycle.Lifecycle,
	characterScope: Lifecycle.Lifecycle?,
	lastAttack: number,
	lastThrow: number,
	lastRequest: number,
	lastRequestPickedUpBody: boolean?,
	lastSync: number,
	lastUpgrade: number,
	carryOverflowQualities: { number },
	carryPaintedOverflowQualities: { number },
	depositQueue: DepositBatch?,
	levels: PersonalRules.Levels,
	movement: PersonalMovement.State,
	starterCoinsGranted: boolean?,
	upgradeStarterCoinsGranted: boolean?,
	pendingPotionsToGrant: { number }?,
	closing: boolean,
}
local PotionReserveName = "PotionReserve"
local FacilityId = GameData.FacilityId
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
		poolOverflowQualities: { number },
		poolStack: { CageStackRules.StackNode },
		shelfCounts: { [number]: number },
		shelfTakeSerial: number,
		unlockedFacilities: { [number]: boolean },
		unlockLocks: { [number]: boolean },
		hiddenFacilities: { [Model]: { () -> () } },
		dimmedFacilityLights: { [number]: { () -> () } },
		chuteVisible: { string },
		chuteOverflowQualities: { number },
		chuteStack: { CageStackRules.StackNode },
		pendingCageCollide: { [string]: boolean },
		nextPoseSeed: number,
		chuteTakeSerial: number,
		autoPaintedVisible: { string },
		autoPaintedOverflowQualities: { number },
		autoOutputTakeSerial: number,
		autoIntakeQueue: { string },
		autoIntakeSlides: { [string]: { kind: "Entry" | "Shift", slot: number, startedAt: number, origin: CFrame, duration: number } },
		autoRuneItemId: string?,
		autoRuneVirtualQuality: number?,
		autoRuneEnds: number,
		autoRuneIntake: { startedAt: number, origin: CFrame, fromQueue: boolean? }?,
		autoRuneSegments: { Types.VisualSegment }?,
		autoRuneCursor: number,
		autoRuneVisualQueue: { { id: string, segments: { Types.VisualSegment }, revision: number } },
		autoOutputSlides: { [string]: { kind: "Ramp" | "Shift", startedAt: number, origin: CFrame, duration: number } },
		autoOverflowSlides: { { id: string, model: Model, startedAt: number, origin: CFrame, target: CFrame, duration: number } },
		autoSmelterItemId: string?,
		autoSmelterVirtualQuality: number?,
		autoTransfer: { startedAt: number, origin: CFrame, fromOutput: boolean }?,
		autoSmelterEnds: number,
		autoShelfCounts: { [number]: number },
		autoShelfTakeSerial: number,
		agents: AutomationAgents.State?,
		bruteUpgrades: BruteRules.BruteUpgradeState,
		customer: CustomerController.State,
		gunCombat: ServerGunCombat.Controller?,
		horror: HorrorManager.Manager?,
		mutatingPreStages: { [string]: string },
		stowedEggBodies: { [string]: StowedEggBody },
		padRestores: { () -> () },
		coverRestores: { () -> () },
		tableId: string?,
		altarId: string?,
		altarEnds: number,
		altarHeld: boolean,
		altarOverflowQueue: { { id: string, quality: number, convertEnds: number } },
		paint: PaintSession?,
		stationVersions: { [string]: number },
		stationKeys: { [string]: string },
		revision: number,
		nextSpawn: number,
		nextUpdate: number,
		nextCrowdStep: number,
		nextMagnetScan: number,
		nextToolbarOrder: number,
		roundStartedAt: number,
		roundProducedSoulStones: number,
		cityPopulationMax: number,
		cityPopulation: number,
		returnToLobbyHandler: ((player: Player) -> ())?,
		onReconnectMilestone: (() -> ())?,
		onReconnectMatchSettled: (() -> ())?,
		onReconnectPersonalDefeat: ((player: Player) -> ())?,
		onReconnectRoundReset: (() -> ())?,
		disconnectedSnapshots: { [number]: Config.ReconnectSaveData },
		skipEarlyLeaveUsers: { [number]: boolean },
		pendingReconnectApply: { [number]: Config.ReconnectSaveData },
		analyticsTracker: GameAnalyticsTracker.Tracker,
		_cageCtx: StorageCageController.Context?,
		_automationCtx: AutomationController.Context?,
		_paintCtx: PaintSessionController.Context?,
		_economyCtx: PotionEconomyController.Context?,
		_carryCtx: CarryThrowController.Context?,
	},
	Manager
))
local CageCtx: (self: Manager) -> StorageCageController.Context
local AutomationCtx: (self: Manager) -> AutomationController.Context
local PaintCtx: (self: Manager) -> PaintSessionController.Context
local EconomyCtx: (self: Manager) -> PotionEconomyController.Context
local CarryCtx: (self: Manager) -> CarryThrowController.Context
local function PushOverflow(queue: { number }, quality: number): ()
	table.insert(queue, quality)
end
local function PushOverflowFront(queue: { number }, quality: number): ()
	table.insert(queue, 1, quality)
end
local function PopOverflow(queue: { number }): number
	return table.remove(queue, 1) or 1
end
local function ResolveCityPopulationMax(): number
	return math.max(1, math.floor(Config.Npc.Street.CityPopulationMax or 10000))
end
local function SyncCityPopulationAttributes(self: Manager): ()
	workspace:SetAttribute("CityPopulation", self.cityPopulation)
	workspace:SetAttribute("CityPopulationMax", self.cityPopulationMax)
end
function Manager.new(data: PlayerData?): Manager
	local playerData: PlayerData = data or {
		IsActive = Info.IsActive,
		CanAddCoins = Info.CanAddCoins,
		AddCoins = Info.AddCoins,
		CanSpendCoins = Info.CanSpendCoins,
		SpendCoins = Info.SpendCoins,
		TrySpendCoins = Info.TrySpendCoins,
		IsManualTutorialCompleted = Info.IsManualTutorialCompleted,
		SetManualTutorialCompleted = Info.SetManualTutorialCompleted,
	}
	local runtime = Instance.new("Folder")
	runtime.Name = "GameRuntime"
	local initialCityPopMax = ResolveCityPopulationMax()
	local instance = setmetatable({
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
		poolOverflowQualities = {},
		poolStack = {},
		shelfCounts = {},
		shelfTakeSerial = 0,
		unlockedFacilities = {},
		unlockLocks = {},
		hiddenFacilities = {},
		dimmedFacilityLights = {},
		chuteVisible = {},
		chuteOverflowQualities = {},
		chuteStack = {},
		pendingCageCollide = {},
		nextPoseSeed = 1,
		chuteTakeSerial = 0,
		autoPaintedVisible = {},
		autoPaintedOverflowQualities = {},
		autoOutputTakeSerial = 0,
		autoIntakeQueue = {},
		autoIntakeSlides = {},
		autoRuneItemId = nil,
		autoRuneVirtualQuality = nil,
		autoRuneEnds = 0,
		autoRuneIntake = nil,
		autoRuneSegments = nil,
		autoRuneCursor = 0,
		autoRuneVisualQueue = {},
		autoOutputSlides = {},
		autoOverflowSlides = {},
		autoSmelterItemId = nil,
		autoSmelterVirtualQuality = nil,
		autoTransfer = nil,
		autoSmelterEnds = 0,
		autoShelfCounts = {},
		autoShelfTakeSerial = 0,
		agents = nil,
		bruteUpgrades = BruteRules.New(),
		customer = CustomerController.New(workspace:GetServerTimeNow()),
		gunCombat = nil,
		horror = nil,
		mutatingPreStages = {},
		stowedEggBodies = {},
		padRestores = {},
		coverRestores = {},
		tableId = nil,
		altarId = nil,
		altarEnds = 0,
		altarHeld = false,
		altarOverflowQueue = {},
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
		nextMagnetScan = 0,
		nextToolbarOrder = 0,
		roundStartedAt = 0,
		roundProducedSoulStones = 0,
		cityPopulationMax = initialCityPopMax,
		cityPopulation = initialCityPopMax,
		returnToLobbyHandler = nil,
		onReconnectMilestone = nil,
		onReconnectMatchSettled = nil,
		onReconnectPersonalDefeat = nil,
		onReconnectRoundReset = nil,
		disconnectedSnapshots = {},
		skipEarlyLeaveUsers = {},
		pendingReconnectApply = {},
		analyticsTracker = GameAnalyticsTracker.new(),
		_cageCtx = nil :: StorageCageController.Context?,
		_automationCtx = nil :: AutomationController.Context?,
		_paintCtx = nil :: PaintSessionController.Context?,
		_economyCtx = nil :: PotionEconomyController.Context?,
		_carryCtx = nil :: CarryThrowController.Context?,
	}, Manager)
	instance._cageCtx = CageCtx(instance)
	instance._automationCtx = AutomationCtx(instance)
	instance._paintCtx = PaintCtx(instance)
	instance._economyCtx = EconomyCtx(instance)
	instance._carryCtx = CarryCtx(instance)
	return instance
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
	return #self.pool + #self.poolOverflowQualities
end
function Manager.ChuteCount(self: Manager): number
	return #self.chuteVisible + #self.chuteOverflowQualities
end
function Manager.AutoPaintedCount(self: Manager): number
	return #self.autoPaintedVisible + #self.autoPaintedOverflowQualities
end
function Manager.AutoShelfCount(self: Manager): number
	local count = 0
	for _, amount in self.autoShelfCounts do
		count += amount
	end
	return count
end
function Manager.AutoShelfKey(self: Manager): string
	local qualities: { number } = {}
	for quality, amount in self.autoShelfCounts do
		if amount > 0 then
			table.insert(qualities, quality)
		end
	end
	table.sort(qualities)
	local parts: { string } = {}
	for _, quality in qualities do
		local count = self.autoShelfCounts[quality] or 0
		table.insert(parts, tostring(quality) .. ":" .. tostring(count))
	end
	return table.concat(parts, ";")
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
function Manager.SpawnPoolBody(self: Manager, quality: number?): Types.Item?
	return StorageCageController.SpawnPoolBody(CageCtx(self), quality)
end
local function SpawnInitialPoolBodies(self: Manager): ()
	local storage = Config.Processing.Storage
	local count = math.max(0, math.floor(storage.InitialPoolBodyCount or 0))
	if count <= 0 then
		return
	end
	local quality = storage.InitialPoolBodyQuality or 1
	local maxVisible = if storage.KinematicCageEnabled then storage.PoolVisibleLimit else math.huge
	for _ = 1, count do
		if #self.pool < maxVisible then
			local item = self:SpawnPoolBody(quality)
			if item then
				table.insert(self.pool, item.id)
			else
				table.insert(self.poolOverflowQualities, quality)
			end
		else
			table.insert(self.poolOverflowQualities, quality)
		end
	end
end
function Manager.ReplenishPoolVisible(self: Manager): ()
	StorageCageController.ReplenishPoolVisible(CageCtx(self))
end
function Manager.ReleaseChuteBody(self: Manager, item: Types.Item, pose: CFrame, restoreTool: boolean?): ()
	StorageCageController.ReleaseChuteBody(CageCtx(self), item, pose, restoreTool)
end
function Manager.SpawnChuteBody(self: Manager): Types.Item?
	return StorageCageController.SpawnChuteBody(CageCtx(self))
end
function Manager.SpawnAutoPaintedBody(self: Manager, quality: number?): Types.Item?
	return StorageCageController.SpawnAutoPaintedBody(CageCtx(self), quality)
end
function Manager.ReplenishChuteVisible(self: Manager): ()
	StorageCageController.ReplenishChuteVisible(CageCtx(self))
end
function Manager.ReplenishAutoPaintedVisible(self: Manager, now: number?): ()
	StorageCageController.ReplenishAutoPaintedVisible(CageCtx(self), now)
end
function Manager.AltarSummary(self: Manager): (string?, number, string, number)
	return PotionEconomyController.AltarSummary(EconomyCtx(self))
end
function Manager.PeekChuteItem(self: Manager): Types.Item?
	return StorageCageController.PeekChuteItem(CageCtx(self))
end
function Manager.PushChuteItem(self: Manager, item: Types.Item, restoreTool: boolean?, landing: CFrame?): ()
	StorageCageController.PushChuteItem(CageCtx(self), item, restoreTool, landing)
end
function Manager.PeekAutoPaintedItem(self: Manager): Types.Item?
	return StorageCageController.PeekAutoPaintedItem(CageCtx(self))
end
function Manager.PushAutoPaintedItem(self: Manager, item: Types.Item, now: number?, animateFromBed: boolean?): ()
	StorageCageController.PushAutoPaintedItem(CageCtx(self), item, now, animateFromBed)
end
function Manager.IsFacilityUnlocked(self: Manager, facilityId: number): boolean
	return AutomationController.IsFacilityUnlocked(AutomationCtx(self), facilityId)
end
function Manager.GetStreetTargetPopulation(self: Manager): number
	local playerCaps: { StreetRules.ActorCapability } = {}
	for _, record in self.players do
		if record.closing then
			continue
		end
		table.insert(playerCaps, {
			weapon = record.levels.weapon,
			carryTool = record.levels.carryTool,
		})
	end
	local bruteCaps: { StreetRules.ActorCapability } = {}
	for variant, facilityId in { FacilityId.Brute1, FacilityId.Brute2 } do
		if self:IsFacilityUnlocked(facilityId) then
			local levels = self.bruteUpgrades[variant]
			table.insert(bruteCaps, {
				weapon = if levels then levels.weapon else 1,
				carryTool = if levels then levels.carryTool else 1,
			})
		end
	end
	return StreetRules.ComputeTargetPopulation(playerCaps, bruteCaps, Config.Npc.Street)
end
function Manager.IsNearPad(self: Manager, player: Player, facilityId: number): boolean
	return AutomationController.IsNearPad(AutomationCtx(self), player, facilityId)
end
function Manager.InitFacilityWorldState(self: Manager): ()
	AutomationController.InitFacilityWorldState(AutomationCtx(self))
end
function Manager.ApplyFacilityWorldState(self: Manager, facilityId: number): ()
	AutomationController.ApplyFacilityWorldState(AutomationCtx(self), facilityId)
end
function Manager.EnsureAgents(self: Manager): AutomationAgents.State
	return AutomationController.EnsureAgents(AutomationCtx(self))
end
function Manager.StepAutomationAgents(self: Manager, now: number): boolean
	return AutomationController.StepAutomationAgents(AutomationCtx(self), now)
end
function Manager.TakeReadyChuteItem(self: Manager, now: number): Types.Item?
	return AutomationController.TakeReadyChuteItem(AutomationCtx(self), now)
end
function Manager.StepAutomation(self: Manager, now: number): boolean
	return AutomationController.StepAutomation(AutomationCtx(self), now)
end
function Manager.TryUnlockFacility(self: Manager, player: Player, facilityId: number): boolean
	return AutomationController.TryUnlockFacility(AutomationCtx(self), player, facilityId)
end
function Manager.Snapshot(self: Manager): Types.Snapshot
	local shelfItems: Types.PotionShelfStock = {}
	for quality, count in self.shelfCounts do
		if count > 0 then
			shelfItems[tostring(quality)] = { count = count, pose = Scene.ShelfPose(quality) }
		end
	end
	local autoShelfItems: Types.PotionShelfStock = {}
	local autoShelfCount = self:AutoShelfCount()
	for quality, count in self.autoShelfCounts do
		if count > 0 then
			autoShelfItems[tostring(quality)] = { count = count, pose = Scene.AutoShelfPose(quality) }
		end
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
			quality = item.quality,
			hits = item.hits,
			hp = item.hp,
			maxHp = item.maxHp,
			fall = item.fall,
			progress = item.progress,
			holder = if item.holder then item.holder.UserId else nil,
			carryOrder = item.carryOrder,
			carrySlot = item.carrySlot,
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
	local altarId, altarEnds, _, altarCount = self:AltarSummary()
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
		altarCount = altarCount,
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
		autoShelfCount = autoShelfCount,
		autoShelfItems = autoShelfItems,
		autoRuneEnds = self.autoRuneEnds,
		autoSmelterEnds = self.autoSmelterEnds,
		bruteUpgrades = BruteRules.CloneState(self.bruteUpgrades),
		customer = CustomerController.Snapshot(self.customer),
	}
end
local function EncodeCarryBodyStack(self: Manager, player: Player, record: PlayerRecord): string
	local parts: { string } = {}
	local carried = self:Carried(player)
	for index = #carried, 1, -1 do
		local item = carried[index]
		local quality = if typeof(item.quality) == "number" and item.quality >= 1 then math.floor(item.quality) else 1
		local tag = if item.stage == "Painted" or (item.progress or 0) >= 1
			then "p"
			elseif item.stage == "Painting" or (item.progress or 0) > 0
			then "m"
			else "u"
		table.insert(parts, string.format("%d%s", quality, tag))
	end
	for _, quality in record.carryOverflowQualities do
		table.insert(parts, string.format("%du", quality))
	end
	for _, quality in record.carryPaintedOverflowQualities do
		table.insert(parts, string.format("%dp", quality))
	end
	return table.concat(parts, ",")
end

function Manager.Changed(self: Manager, altarOutput: Types.AltarOutput?): ()
	for player, record in self.players do
		player:SetAttribute("CarryBodyCount", self:CarryCount(player, record))
		player:SetAttribute("CarryUnpaintedOverflowCount", #record.carryOverflowQualities)
		player:SetAttribute("CarryPaintedOverflowCount", #record.carryPaintedOverflowQualities)
		local encodedStack = EncodeCarryBodyStack(self, player, record)
		if player:GetAttribute("CarryBodyStack") ~= encodedStack then
			player:SetAttribute("CarryBodyStack", encodedStack)
		end
	end
	local keys: { [string]: string } = {
		Pool = if self:PoolCount() > 0 then "ready" else "empty",
		Table = (self.tableId or "") .. (if self.paint then self.paint.token else ""),
		Altar = "ready",
		Shelf = (if self:ShelfCount() > 0 then "ready:" else "empty:") .. tostring(self.shelfTakeSerial),
		Chute = if self.unlockedFacilities[GameData.FacilityId.FastChute] then "1" else "0",
		ChutePickup = (if self:ChuteCount() > 0 then "ready:" else "empty:") .. tostring(self.chuteTakeSerial),
		AutoOutput = (if self:AutoPaintedCount() > 0 then "ready:" else "empty:") .. tostring(self.autoOutputTakeSerial),
		AutoShelf = (if self:AutoShelfCount() > 0 then "ready:" else "empty:") .. tostring(self.autoShelfTakeSerial),
	}
	for name, key in keys do
		if self.stationKeys[name] ~= key then
			self.stationKeys[name] = key
			self.stationVersions[name] += 1
		end
	end
	self.revision += 1
	self.replication:Broadcast(self:Snapshot(), altarOutput)
	AutomationController.FlushAutoRuneVisuals(AutomationCtx(self))
end
function Manager.Tell(_self: Manager, player: Player, textId: GameTexts.TextId, args: {string}?): ()
	Net.FireNotify(player, { kind = "Message", textId = textId, textArgs = args })
end
function Manager.Carried(self: Manager, player: Player): { Types.Item }
	return CarryThrowController.Carried(CarryCtx(self), player)
end
function Manager.CarryCount(self: Manager, player: Player, record: PlayerRecord?): number
	local overflow = if record then (#record.carryOverflowQualities + #record.carryPaintedOverflowQualities) else nil
	return CarryThrowController.CarryCount(CarryCtx(self), player, overflow)
end
function Manager.TakeBody(self: Manager, player: Player, item: Types.Item): boolean
	return CarryThrowController.TakeBody(CarryCtx(self), player, item)
end
local function ResolveDebugBodyQuality(rawArg: string?): (number?, string?)
	if rawArg == nil or rawArg == "" then
		return 1, nil
	end
	local parsed = tonumber(rawArg)
	if parsed ~= nil and parsed % 1 == 0 then
		for _, entry in GameData.GetAllWhiteBodies() do
			if entry.id == parsed then
				return entry.id, nil
			end
		end
		return nil, "未知白膜品级 ID：" .. rawArg
	end
	local lower = string.lower(rawArg)
	for _, entry in GameData.GetAllWhiteBodies() do
		if string.lower(entry.code) == lower then
			return entry.id, nil
		end
	end
	return nil, "未知白膜类型：" .. rawArg
end
local function ParseDebugCarryBodyArgs(args: { string }): (number?, boolean?, string?)
	if #args > 2 then
		return nil, nil, "用法：/carrybody [1|2|3|normal|gold|diamond] [painted]"
	end
	local quality: number? = nil
	local isPainted = false
	for _, rawArg in args do
		local lower = string.lower(rawArg)
		if lower == "painted" or lower == "rune" then
			if isPainted then
				return nil, nil, "用法：/carrybody [1|2|3|normal|gold|diamond] [painted]"
			end
			isPainted = true
		else
			if quality ~= nil then
				return nil, nil, "用法：/carrybody [1|2|3|normal|gold|diamond] [painted]"
			end
			local resolvedQuality, errMsg = ResolveDebugBodyQuality(rawArg)
			if not resolvedQuality then
				return nil, nil, errMsg or "参数无效"
			end
			quality = resolvedQuality
		end
	end
	return quality or 1, isPainted, nil
end
function Manager.GiveDebugBody(self: Manager, player: Player, quality: number?, isPainted: boolean?): (boolean, string)
	local painted = isPainted == true
	local stage = if painted then "Painted" else "Unpainted"
	local label = if painted then "符文白膜" else "白膜"
	local record = self.players[player]
	local root = self:Root(player)
	if self.closing or not record or record.closing or not root
		or (self.horror and (self.horror:IsPlayerDead(player) or self.horror:IsPlayerWallLocked(player)))
	then
		return false, string.format("当前角色无法携带%s", label)
	end
	if not CarryThrowController.HasCarrySpace(CarryCtx(self), player, self:CarryCount(player, record)) then
		return false, string.format("搬运已满，无法再携带%s", label)
	end
	local resolved = GameData.GetWhiteBodyById(quality)
	local item = CarryThrowController.CreateStationBody(self.runtime, self.items, "Ground", stage, root.CFrame, resolved.id)
	if not item then
		return false, "白膜模板不可用"
	end
	if painted then
		StorageCageController.MarkAutoPaintedAppearance(item)
	end
	if not self:TakeBody(player, item) then
		self.items[item.id] = nil
		item.model:Destroy()
		return false, string.format("当前角色无法携带%s", label)
	end
	self:Changed()
	return true, string.format("已携带 1 具%s (%s)", label, resolved.code)
end
function Manager.SpawnDebugStreetBody(self: Manager, player: Player, quality: number?): (boolean, string)
	if self.closing then
		return false, "对局正在关闭，无法生成白膜"
	end
	local root = self:Root(player)
	local resolved = GameData.GetWhiteBodyById(quality)
	local item = NPC.Spawn(self.runtime, self.items, {
		fromTunnel = false,
		quality = resolved.id,
		nearPosition = if root then root.Position else nil,
	})
	if not item then
		return false, "街道当前拥挤，未能找到合法生成点"
	end
	self.items[item.id] = item
	self:Changed()
	return true, string.format("已在街道生成白膜：%s (HP %d)", resolved.code, resolved.maxHp)
end
function Manager.Held(self: Manager, player: Player): Types.Item?
	return CarryThrowController.Held(CarryCtx(self), player)
end
function Manager.ShoulderOccupied(self: Manager, player: Player): boolean
	return CarryThrowController.ShoulderOccupied(CarryCtx(self), player)
end
function Manager.HasOtherBodies(self: Manager, player: Player, except: Types.Item): boolean
	return CarryThrowController.HasOtherBodies(CarryCtx(self), player, except)
end
function Manager.Restack(self: Manager, player: Player, replenish: boolean?): ()
	CarryThrowController.Restack(CarryCtx(self), player, replenish)
end
function Manager.CanReachItem(self: Manager, player: Player, item: Types.Item, range: number): boolean
	return CarryThrowController.CanReachItem(CarryCtx(self), player, item, range)
end
function Manager.PickUpItem(self: Manager, player: Player, id: string, version: number?): boolean
	return CarryThrowController.PickUpItem(CarryCtx(self), player, id, version)
end
function Manager.Near(self: Manager, player: Player, position: Vector3, range: number): boolean
	local root = self:Root(player)
	return root ~= nil and (root.Position - position).Magnitude <= range
end
function Manager.NearStation(self: Manager, player: Player, target: string): boolean
	local root = self:Root(player)
	if not root then
		return false
	end
	local buffer = Config.Player.Interaction.ServerStationSurfaceBuffer or 3.0
	local baseRange = math.max(
		Scene.StationRange(target),
		Config.Player.Interaction.SurfaceRange or Config.Player.Interaction.Range
	)
	local allowed = baseRange + buffer
	return Scene.StationDistance(target, root.Position) <= allowed
end
function Manager.ShelfCount(self: Manager): number
	return PotionEconomyController.ShelfCount(EconomyCtx(self))
end
function Manager.QualityCount(self: Manager, quality: number): number
	return PotionEconomyController.QualityCount(EconomyCtx(self), quality)
end
function Manager.ShelfKey(self: Manager): string
	return PotionEconomyController.ShelfKey(EconomyCtx(self))
end
function Manager.LaunchToAltar(self: Manager, item: Types.Item, started: number?): ()
	CarryThrowController.LaunchToAltar(CarryCtx(self), item, started)
end
function Manager.RecordAltarPotionProduced(self: Manager): ()
	self.roundProducedSoulStones += 1
	if self.horror then
		self.horror:OnAltarBodyConverted()
	end
end
function Manager.SpawnAltarPotion(self: Manager, item: Types.Item): ()
	PotionEconomyController.SpawnAltarPotion(EconomyCtx(self), item)
	self:RecordAltarPotionProduced()
end
function Manager.EndPaint(self: Manager, player: Player, allowContinuation: boolean?): ()
	PaintSessionController.EndPaint(PaintCtx(self), player, allowContinuation)
end
function Manager.BeginPaint(self: Manager, player: Player, item: Types.Item, arrivalStarts: number?, existingBatch: { Types.Item }?): boolean
	return PaintSessionController.BeginPaint(PaintCtx(self), player, item, arrivalStarts, existingBatch)
end
function Manager.Pool(self: Manager, player: Player): boolean
	return CarryThrowController.Pool(CarryCtx(self), player)
end
function Manager.Table(self: Manager, player: Player): boolean
	return PaintSessionController.Table(PaintCtx(self), player)
end
function Manager.Altar(self: Manager, player: Player): boolean
	return PotionEconomyController.Altar(EconomyCtx(self), player)
end
function Manager.OwnedPotion(self: Manager, player: Player, quality: number): Types.Item?
	return PotionEconomyController.OwnedPotion(EconomyCtx(self), player, quality)
end
function Manager.GrantStack(self: Manager, player: Player, quality: number, count: number): Tool?
	return PotionEconomyController.GrantStack(EconomyCtx(self), player, quality, count)
end
function Manager.EquippedPotion(self: Manager, player: Player): Types.Item?
	return PotionEconomyController.EquippedPotion(EconomyCtx(self), player)
end
function Manager.RescuePotions(_self: Manager, player: Player, character: Model): ()
	PotionEconomyController.RescuePotions(player, character)
end
function Manager.ReleasePotions(self: Manager, player: Player): ()
	PotionEconomyController.ReleasePotions(EconomyCtx(self), player)
end
function Manager.Shelf(self: Manager, player: Player): boolean
	return PotionEconomyController.Shelf(EconomyCtx(self), player)
end
function Manager.Chute(self: Manager, player: Player): boolean
	return CarryThrowController.Chute(CarryCtx(self), player)
end
function Manager.AutoOutput(self: Manager, player: Player): boolean
	return CarryThrowController.AutoOutput(CarryCtx(self), player)
end
function Manager.AutoShelf(self: Manager, player: Player): boolean
	return PotionEconomyController.AutoShelf(EconomyCtx(self), player)
end
function Manager.OwnedPotions(self: Manager, player: Player): ({ Types.Item }, number)
	return PotionEconomyController.OwnedPotions(EconomyCtx(self), player)
end
function Manager.PayPotionSale(self: Manager, baseValue: number, warnIfBlocked: boolean, sellType: ("Manual" | "Auto")?): boolean
	return PotionEconomyController.PayPotionSale(EconomyCtx(self), baseValue, warnIfBlocked, sellType)
end
function Manager.CanPayPotionSale(self: Manager, baseValue: number): boolean
	return PotionEconomyController.CanPayPotionSale(EconomyCtx(self), baseValue)
end
function Manager.IsCustomerReady(self: Manager): boolean
	return CustomerController.IsReady(self.customer)
end
function Manager.BeginCustomerTrade(self: Manager, submitterUserId: number?, fromPosition: Vector3, count: number, baseValue: number, warnIfBlocked: boolean, qualities: { number }?, qualityCounts: { [number]: number }?): boolean
	local now = workspace:GetServerTimeNow()
	local trade = CustomerController.BeginTrade(self.customer, now, submitterUserId, fromPosition, count, baseValue, warnIfBlocked, qualities)
	if not trade then
		return false
	end
	local potionCountStr = if qualityCounts
		then GameAnalyticsTracker.FormatPotionCountsMap(qualityCounts)
		else GameAnalyticsTracker.FormatPotionCount(qualities or {})
	local submitterPlayer = if submitterUserId then Players:GetPlayerByUserId(submitterUserId) else nil
	local activePlayers: { Player } = {}
	for p, rec in self.players do
		if not rec.closing and self.data.IsActive(p) then
			table.insert(activePlayers, p)
		end
	end
	local dayIndex = if self.horror then self.horror:GetCurrentDayIndex() else 1
	self.analyticsTracker:RecordSellPotion(submitterPlayer, dayIndex, potionCountStr, activePlayers)
	Net.Broadcast({ kind = "CustomerTrade", customerTrade = trade })
	self:Changed()
	return true
end
function Manager.Submit(self: Manager, player: Player): boolean
	return PotionEconomyController.Submit(EconomyCtx(self), player)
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
		getHorrorTarget = function(id: string): { position: Vector3, alive: boolean, radius: number?, halfHeight: number?, headY: number?, allowHeadshot: boolean? }?
			return if self.horror then self.horror:GetCombatTarget(id) else nil
		end,
		damageHorrorTarget = function(player: Player?, id: string, damage: number, hitPos: Vector3, weaponLevel: number, isHeadshot: boolean?, damageSource: string?): boolean
			return if self.horror then self.horror:DamageCombatTarget(player, id, damage, hitPos, weaponLevel, isHeadshot, damageSource) else false
		end,
		freezeHorrorTarget = function(id: string, duration: number, slowFactor: number): boolean
			return if self.horror and self.horror.ApplyFreezeToCombatTarget then self.horror:ApplyFreezeToCombatTarget(id, duration, slowFactor) else false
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
function Manager.BulletExplode(self: Manager, player: Player, request: Types.Request): ()
	EnsureGunCombat(self):OnBulletExplode(player, request)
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
	local rawDamageLevel = player:GetAttribute("Upgrade_BonusDamage")
	local bonusDamageLevel = if type(rawDamageLevel) == "number" then rawDamageLevel else 0
	local meleeDamage = ProfileRules.ApplyBonusAttackDamage(tier.damage, bonusDamageLevel)
	local headshotSet: { [string]: boolean } = {}
	if tier.headshotMultiplier > 1 and request.headshotTargets then
		for _, hsId in request.headshotTargets do
			headshotSet[hsId] = true
		end
	end
	local reportedHitPositions = request.hitPositions
	for index, id in targets do
		if index > Config.Combat.Melee.MaxTargets then break end
		if seen[id] then continue end
		seen[id] = true
		local requestedHitPos = if reportedHitPositions then reportedHitPositions[id] else nil
		if string.sub(id, 1, 7) == "Horror:" then
			local allowHeadshot = false
			if headshotSet[id] and self.horror then
				local hTarget = self.horror:GetCombatTarget(id)
				allowHeadshot = hTarget ~= nil and hTarget.allowHeadshot == true
			end
			local finalDamage = if allowHeadshot then math.max(1, math.round(meleeDamage * tier.headshotMultiplier)) else meleeDamage
			if self.horror and self.horror:ApplyMeleeHit(player, id, finalDamage, maxRange, origin, allowHeadshot, "Melee", requestedHitPos) then
				table.insert(acceptedTargets, id)
			end
			continue
		end
		local item = self.items[id]
		if not NPC.IsTargetable(item) then
			continue
		end
		local part = item.model.PrimaryPart
		if not part then continue end
		local position = part.Position
		local delta = position - origin
		if delta.Magnitude > maxRange then continue end
		local flatDelta = Vector3.new(delta.X, 0, delta.Z)
		local direction = if flatDelta.Magnitude > 0.001 then flatDelta.Unit else root.CFrame.LookVector
		local isHeadshot = headshotSet[id] == true
		local finalDamage = if isHeadshot then math.max(1, math.round(meleeDamage * tier.headshotMultiplier)) else meleeDamage
		local sourceKind = if level >= 4 or finalDamage >= 35 then "Heavy" else "Melee"
		local headInst = item.model:FindFirstChild("Head")
		local headPart = if headInst and headInst:IsA("BasePart") then headInst else nil
		local upperTorsoInst = item.model:FindFirstChild("UpperTorso")
		local upperTorso = if upperTorsoInst and upperTorsoInst:IsA("BasePart") then upperTorsoInst else nil
		local impactPos = if upperTorso then upperTorso.Position else position
		if isHeadshot and headPart then
			if requestedHitPos and (requestedHitPos - headPart.Position).Magnitude <= 2.5 then
				impactPos = requestedHitPos
			else
				impactPos = headPart.Position
			end
		elseif requestedHitPos and (requestedHitPos - position).Magnitude <= 6.0 then
			impactPos = Vector3.new(requestedHitPos.X, math.max(requestedHitPos.Y, impactPos.Y), requestedHitPos.Z)
		end
		NPC.Hit(item, direction, finalDamage, nil, origin, self.items, sourceKind, player.UserId)
		Net.Broadcast({
			kind = "Hit", actor = player.UserId, attackSequence = request.attackSequence,
			id = id, version = item.version, hits = item.hits, hp = item.hp, maxHp = item.maxHp,
			damage = finalDamage, isHeadshot = isHeadshot, damageSource = "Melee",
			started = now, direction = direction, position = impactPos,
		})
		table.insert(acceptedTargets, id)
	end
	local hit = #acceptedTargets > 0
	OnResult(if hit then acceptedTargets else nil)
	if hit then self:Changed() end
end
function Manager.Paint(self: Manager, player: Player, request: Types.Request): ()
	PaintSessionController.Paint(PaintCtx(self), player, request)
end
function Manager.PaintVisual(self: Manager, player: Player, request: Types.Request): ()
	PaintSessionController.PaintVisual(PaintCtx(self), player, request)
end
function Manager.SettleThrown(self: Manager, item: Types.Item): ()
	CarryThrowController.SettleThrown(CarryCtx(self), item)
end
function Manager.SweepThrow(origin: Vector3, velocity: Vector3, ignored: { Instance }, canEnterChute: boolean, model: Model, rotation: CFrame): (number, Vector3, Vector3?)
	return CarryThrowController.SweepThrow(origin, velocity, ignored, canEnterChute, model, rotation)
end
function Manager.Throw(self: Manager, player: Player, request: Types.Request): ()
	CarryThrowController.Throw(CarryCtx(self), player, request)
end
function Manager.SyncPersonal(self: Manager, player: Player, record: PlayerRecord): ()
	PotionEconomyController.SyncPersonal(EconomyCtx(self), player, record.levels)
end
function Manager.TryPersonalUpgrade(self: Manager, player: Player, record: PlayerRecord, request: Types.Request): ()
	PotionEconomyController.TryPersonalUpgrade(EconomyCtx(self), player, record.levels, request)
end
function Manager.TryBruteUpgrade(self: Manager, player: Player, _record: PlayerRecord, request: Types.Request): ()
	PotionEconomyController.TryBruteUpgrade(EconomyCtx(self), player, request)
end
function Manager.OnRequest(self: Manager, player: Player, request: Types.Request): ()
	if player:GetAttribute("OpeningActive") and request.action ~= "Sync" then return end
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
		PaintSessionController.HandlePaintBrush(PaintCtx(self), player, request, now)
		return
	end
	if request.action == "ResetView" then
		PaintSessionController.HandleResetView(PaintCtx(self), player, request, now)
		return
	end
	if request.action == "EndPaint" then
		PaintSessionController.HandleEndPaint(PaintCtx(self), player, request)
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
	if request.action == "BulletExplode" then
		self:BulletExplode(player, request)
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
			if not self:NearStation(player, "Table") then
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
			if not self:NearStation(player, target) then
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

local function CloneVisualState(state: Types.VisualState?): Types.VisualState?
	if not state then
		return nil
	end
	local segments: { [string]: Types.VisualSegment } = {}
	for key, segment in state.segments do
		segments[key] = table.clone(segment)
	end
	return {
		segments = segments,
		count = state.count,
		revision = state.revision,
	}
end

function Manager.ReserveMutatingBody(self: Manager, allowFallbackBody: boolean?): (Types.Item?, ("Pool" | "Chute")?)
	local now = workspace:GetServerTimeNow()
	if #self.pool == 0 and #self.poolOverflowQualities > 0 then
		self:ReplenishPoolVisible()
	end
	if #self.chuteVisible == 0 and #self.chuteOverflowQualities > 0 then
		self:ReplenishChuteVisible()
	end
	local paintSession = self.paint
	local batchIds: { string }? = nil
	if paintSession and paintSession.batch then
		local ids: { string } = {}
		for _, body in ipairs(paintSession.batch) do
			table.insert(ids, body.id)
		end
		batchIds = ids
	end
	local activePaintIds = HorrorRules.CollectActivePaintBodyIds(
		if paintSession then paintSession.id else nil,
		batchIds
	)
	local candidates: { Types.Item } = {}
	for _, item in self.items do
		if item.kind ~= "Body" or item.model.Parent == nil then continue end
		local position = (MutationFlightPose(item, now) or (if item.carrySlot then Carry.LogicalPivot(item) else ModelPivot(item.model))).Position
		local inBasement = HorrorZoneService.IsBasementLayer(HorrorZoneService.ClassifyPosition(position))
		-- 排除正在手动绘画中的主白膜与批量陪画白膜，以及献祭/已变异/非地下室白膜。
		if HorrorRules.IsBodyEligibleForMutation({
			id = item.id,
			kind = item.kind,
			location = item.location,
			stage = item.stage,
			mutatedOnce = item.mutatedOnce,
			hasParent = true,
			inBasementLayer = inBasement,
		}, activePaintIds) then
			table.insert(candidates, item)
		end
	end
	if #candidates == 0 then
		local item = if allowFallbackBody then CarryThrowController.CreateStationBody(self.runtime, self.items, "Mutating", "Mutating", Scene.PoolPose(1)) else nil
		if not item then return nil, nil end
		item.mutatedOnce = true
		self.mutatingPreStages[item.id] = "Unpainted"
		self:Changed()
		return item, "Pool"
	end

	local item = candidates[random:NextInteger(1, #candidates)]
	local id, location, carrier = item.id, item.location, item.holder
	local preStage = if item.stage ~= "" and item.stage ~= "Mutating" then item.stage else "Unpainted"
	self.mutatingPreStages[id] = preStage
	local flightPose = MutationFlightPose(item, now)
	local position = (flightPose or (if item.carrySlot then Carry.LogicalPivot(item) else ModelPivot(item.model))).Position
	local poolIndex, chuteIndex = table.find(self.pool, id), table.find(self.chuteVisible, id)
	local cage = item.cageState and item.cageState.cage
	local sourceCage: ("Pool" | "Chute")? = nil
	if poolIndex or cage == "Pool" or location == "Pool" then
		if poolIndex then table.remove(self.pool, poolIndex) end
		StorageCageController.RemoveFromCageAndCollapse(CageCtx(self), "Pool", id, now)
		if Scene.CageRetains("Pool", position) then sourceCage = "Pool" end
	elseif chuteIndex or cage == "Chute" or location == "Chute" then
		if chuteIndex then table.remove(self.chuteVisible, chuteIndex) end
		StorageCageController.RemoveFromCageAndCollapse(CageCtx(self), "Chute", id, now)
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
		item.visualState = CloneVisualState(item.visualState)
		PaintSessionController.RemoveMutatingBodyFromPaint(PaintCtx(self), item)
	end
	if carrier then
		local record = self.players[carrier]
		self:Restack(carrier, record == nil or record.depositQueue == nil)
	end
	if AutomationController.IsAutomationLocation(location) then
		AutomationController.RemoveMutatingBodyFromAutomation(AutomationCtx(self), id, now)
		if location == "BruteCarried" then
			AutomationController.ClearBruteCarryAttributes(item.model)
		end
	end
	if poolIndex then self:ReplenishPoolVisible() end
	if chuteIndex then self:ReplenishChuteVisible() end
	self:Changed()
	return item, sourceCage
end

function Manager.StowMutatingBody(self: Manager, itemId: string): ()
	local preStage = self.mutatingPreStages[itemId] or "Unpainted"
	self.mutatingPreStages[itemId] = nil
	local item = self.items[itemId]
	if not item then
		return
	end
	Carry.Detach(item, false)
	NPC.StopMotion(item)
	item.model.Parent = nil
	self.items[itemId] = nil
	self.stowedEggBodies[itemId] = {
		item = item,
		preStage = preStage,
	}
	self:Changed()
end

function Manager.RescueMutatingBody(self: Manager, itemId: string, dropPosition: Vector3): boolean
	local stowed = self.stowedEggBodies[itemId]
	if not stowed then
		return false
	end
	self.stowedEggBodies[itemId] = nil
	self.mutatingPreStages[itemId] = nil
	local item = stowed.item
	self.items[itemId] = item

	item.stage = stowed.preStage
	item.mutatedOnce = false
	item.holder = nil
	item.owner = nil
	item.streetSlot = false
	item.convertEnds = nil
	item.cageState = nil
	item.fall = nil
	item.poolToss = nil
	item.altarToss = nil
	item.carryTransition = nil
	item.paintArrival = nil
	item.paintSlot = nil
	item.poseBody = nil
	item.paintOrientation = nil
	item.paintFlipped = false
	BodyPlacementMarkers.RestoreModel(item.model)
	item.model:SetAttribute("Mutating", nil)

	for _, desc in item.model:GetDescendants() do
		if desc:IsA("BasePart") then
			desc.AssemblyLinearVelocity = Vector3.zero
			desc.AssemblyAngularVelocity = Vector3.zero
		end
	end

	local dropOrigin = Vector3.new(dropPosition.X, 2.6, dropPosition.Z)
	local yaw = random:NextNumber(0, math.pi * 2)
	item.model:PivotTo(CFrame.new(dropOrigin) * CFrame.Angles(0, yaw, 0))
	item.model.Parent = self.runtime
	Ragdoll.SetMode(item.model, "Loose", nil)
	Carry.FinishGround(item, false)

	local angle = random:NextNumber(0, math.pi * 2)
	local dir = Vector3.new(math.cos(angle), 0, math.sin(angle))
	local linVel = dir * random:NextNumber(2.5, 4.5) + Vector3.new(0, random:NextNumber(5.5, 7.5), 0)
	local angVel = Vector3.new(random:NextNumber(-2.5, 2.5), random:NextNumber(-2.5, 2.5), random:NextNumber(-2.5, 2.5))
	for _, desc in item.model:GetDescendants() do
		if desc:IsA("BasePart") then
			desc.AssemblyLinearVelocity = linVel
		end
	end
	local spinPart = item.model:FindFirstChild("UpperTorso") or item.model.PrimaryPart
	if spinPart and spinPart:IsA("BasePart") then
		spinPart.AssemblyAngularVelocity = angVel
	end

	self:Changed()

	local state = item.visualState
	if state and state.count > 0 then
		local segments: { Types.VisualSegment } = {}
		for _, segment in state.segments do
			table.insert(segments, segment)
		end
		local revision = state.revision
		self.scope:Spawn(function(): ()
			local packets = 0
			for first = 1, #segments, Config.Paint.Network.VisualBatchSize do
				if self.closing or self.items[itemId] ~= item or item.visualState ~= state then
					break
				end
				local chunk: { Types.VisualSegment } = {}
				for index = first, math.min(first + Config.Paint.Network.VisualBatchSize - 1, #segments) do
					table.insert(chunk, segments[index])
				end
				Net.Broadcast({ kind = "VisualSnapshot", id = item.id, segments = chunk, visualRevision = revision })
				packets += 1
				if packets % Config.Paint.Network.VisualPacketsPerTick == 0 then
					task.wait()
				end
			end
		end)
	end

	return true
end

function Manager.DestroyMutatingBody(self: Manager, itemId: string): ()
	self.mutatingPreStages[itemId] = nil
	local stowed = self.stowedEggBodies[itemId]
	if stowed then
		self.stowedEggBodies[itemId] = nil
		stowed.item.model:Destroy()
		return
	end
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
		table.clear(record.carryOverflowQualities)
		table.clear(record.carryPaintedOverflowQualities)
		record.depositQueue = nil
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
	for _, stowed in self.stowedEggBodies do
		stowed.item.model:Destroy()
	end
	table.clear(self.stowedEggBodies)
	table.clear(self.mutatingPreStages)
	table.clear(self.items)
	table.clear(self.pool)
	table.clear(self.poolStack)
	table.clear(self.chuteVisible)
	table.clear(self.chuteStack)
	table.clear(self.shelfCounts)
	table.clear(self.autoPaintedVisible)
	table.clear(self.autoOutputSlides)
	table.clear(self.autoOverflowSlides)
	table.clear(self.pendingCageCollide)
	table.clear(self.poolOverflowQualities)
	table.clear(self.chuteOverflowQualities)
	table.clear(self.autoPaintedOverflowQualities)
	table.clear(self.autoShelfCounts)
	self.autoRuneVirtualQuality = nil
	self.autoSmelterVirtualQuality = nil
	self.roundStartedAt = workspace:GetServerTimeNow()
	self.roundProducedSoulStones = 0
	self.cityPopulationMax = ResolveCityPopulationMax()
	self.cityPopulation = self.cityPopulationMax
	SyncCityPopulationAttributes(self)
	self.tableId = nil
	self.altarId = nil
	self.altarEnds = 0
	table.clear(self.altarOverflowQueue)
	self.altarHeld = false
	BruteRules.Reset(self.bruteUpgrades)
	AutomationController.ResetAutomation(AutomationCtx(self))
	CustomerController.Reset(self.customer, workspace:GetServerTimeNow())
	self.stationVersions.Sigil += 1

	if NPC and NPC.ResetCrowd then
		NPC.ResetCrowd()
	end
	local targetPopulation = self:GetStreetTargetPopulation()
	local initialCount = math.min(Config.Npc.Street.InitialStreetCount or targetPopulation, targetPopulation)
	for _ = 1, initialCount do
		local item = NPC.Spawn(self.runtime, self.items, { fromTunnel = false })
		if item then
			self.items[item.id] = item
		end
	end
	SpawnInitialPoolBodies(self)
	self.nextSpawn = workspace:GetServerTimeNow() + 0.5
	for player, record in self.players do
		self:SyncPersonal(player, record)
		self:SyncReviveTalismanTool(player)
	end
	self:Changed()
end

function Manager.ReleasePlayer(self: Manager, player: Player): ()
	CarryThrowController.ReleasePlayer(CarryCtx(self), player)
end
function Manager.SyncReviveTalismanTool(self: Manager, player: Player): ()
	local record = self.players[player]
	if not record or record.closing or not self.data.IsActive(player) then
		return
	end
	local stock = 0
	local info = Info.GetPlayerInfo(player)
	if info and info.permanentData and typeof(info.permanentData.reviveTalismanStock) == "number" then
		stock = math.max(0, math.floor(info.permanentData.reviveTalismanStock))
	else
		local rawAttr = player:GetAttribute("Perm_ReviveStock")
		if typeof(rawAttr) == "number" then
			stock = math.max(0, math.floor(rawAttr))
		end
	end
	local backpack = player:FindFirstChildOfClass("Backpack")
	local character = player.Character
	local existing: Tool? = nil
	local containers: { Instance } = {}
	if character then
		table.insert(containers, character)
	end
	if backpack then
		table.insert(containers, backpack)
	end
	for _, container in containers do
		for _, child in container:GetChildren() do
			if child:IsA("Tool") and child.Name == "ReviveTalisman" then
				if stock <= 0 or existing ~= nil then
					child:Destroy()
				else
					existing = child
				end
			end
		end
	end
	if stock <= 0 then
		return
	end
	if existing then
		existing:SetAttribute("StackCount", stock)
		existing:SetAttribute("OwnerUserId", player.UserId)
		return
	end
	if not backpack then
		return
	end
	local template = ModelTemplates.FindItem("ReviveTalisman")
	if not template then
		return
	end
	local clone = template:Clone()
	clone:SetAttribute("StackCount", stock)
	clone:SetAttribute("OwnerUserId", player.UserId)
	clone.Parent = backpack
end

function Manager.GiveWeapon(self: Manager, player: Player, level: number, autoEquip: boolean?): ()
	local character = player.Character
	local humanoid = character and character:FindFirstChildOfClass("Humanoid")
	local backpack = player:FindFirstChild("Backpack")
	local template = ModelTemplates.FindWeapon(PersonalRules.GetWeaponTier(level).model)
	if not character or not humanoid or humanoid.Health <= 0 or not backpack or not template then return end
	local existingSame: Tool? = nil
	local wasHoldingWeapon = false
	local containers: {Instance} = {character, backpack}
	for _, container in containers do
		for _, child in container:GetChildren() do
			if child:IsA("Tool") and PersonalRules.WeaponLevel(child.Name) then
				if not existingSame and child.Name == template.Name then
					existingSame = child
				else
					if child.Parent == character then
						wasHoldingWeapon = true
					end
					child:Destroy()
				end
			end
		end
	end
	local isBlocked = (self.paint ~= nil and self.paint.player == player)
		or (self.horror ~= nil and (self.horror:IsPlayerWallLocked(player) or self.horror:IsPlayerDead(player)))
		or character:GetAttribute("AvatarNormalizing") == true
	if existingSame then
		existingSame:SetAttribute("WeaponLevel", level)
		if autoEquip == true and not isBlocked and existingSame.Parent ~= character then
			humanoid:EquipTool(existingSame)
		end
		return
	end
	local weapon = template:Clone()
	weapon:SetAttribute("WeaponLevel", level)
	EnsureGunCombat(self):BindWeaponTool(weapon)
	weapon.Parent = backpack
	if (autoEquip == true and not isBlocked) or (wasHoldingWeapon and not self:Held(player) and not isBlocked) then
		humanoid:EquipTool(weapon)
	end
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
	humanoid.WalkSpeed = Config.Player.Sprint.walkSpeed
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
	self:SyncReviveTalismanTool(player)
	if record.pendingPotionsToGrant then
		local potionsToGrant = record.pendingPotionsToGrant
		record.pendingPotionsToGrant = nil
		for quality = 1, Config.Reconnect.QualityBucketCount do
			local count = potionsToGrant[quality] or 0
			if count > 0 then
				self:GrantStack(player, quality, count)
			end
		end
	end
	characterScope:Connect(humanoid.Died:Connect(function(): ()
		self:ReleasePlayer(player)
		if self.horror then
			self.horror:OnPlayerDied(player)
		end
	end))
end
function Manager.OnCharacterNormalized(self: Manager, player: Player, character: Model): ()
	local record = self.players[player]
	if not record or not record.scope.alive or record.closing or player.Character ~= character then
		return
	end
	self:SyncPersonal(player, record)
	self:GiveWeapon(player, record.levels.weapon)
	self:SyncReviveTalismanTool(player)
end
local function GrantStarterCoinsForPlayer(self: Manager, player: Player): ()
	local record = self.players[player]
	if not record or record.closing or not self.data.IsActive(player) then
		return
	end
	local bonus = 0
	if not record.starterCoinsGranted and player:GetAttribute("Perm_PERM01") == true then
		local cfg = Config.PermanentItems[Config.PermanentItemId.StarterGearBox]
		local itemBonus = if cfg and type(cfg.startBonusCoins) == "number" then cfg.startBonusCoins else 0
		if itemBonus > 0 then
			bonus += itemBonus
		end
		record.starterCoinsGranted = true
	end
	if not record.upgradeStarterCoinsGranted then
		local rawLevel = player:GetAttribute("Upgrade_StartingCoins")
		local lv = if type(rawLevel) == "number" then rawLevel else 0
		local upgBonus = ProfileRules.GetPermanentUpgradeEffect(Config.PermanentUpgradeKey.StartingCoins, lv)
		if upgBonus > 0 then
			bonus += math.round(upgBonus)
		end
		record.upgradeStarterCoinsGranted = true
	end
	if bonus > 0 and self.data.CanAddCoins(player, bonus) and self.data.AddCoins(player, bonus) then
		self:Tell(player, "CoinsAwarded", { NumberExtension.FormatBigNumberAA(bonus) })
	end
end

function Manager.AddPlayer(self: Manager, player: Player): ()
	if self.players[player] or self.closing then
		return
	end
	if not self.data.IsActive(player) then return end
	local pendingReconnect = self.pendingReconnectApply[player.UserId]
	self.pendingReconnectApply[player.UserId] = nil
	local restoredLevels = PersonalRules.New()
	if pendingReconnect then
		for key, value in pendingReconnect.levels do
			if type(value) == "number" and value == value and value >= 1 then
				(restoredLevels :: { [string]: number })[key] = math.floor(value)
			end
		end
		local info = Info.GetPlayerInfo(player)
		if info then
			local targetCoins = math.clamp(math.floor(pendingReconnect.coins), 0, Config.Player.Economy.MaximumCoins)
			if targetCoins > info.coins then
				Info.AddCoins(player, targetCoins - info.coins)
			elseif targetCoins < info.coins then
				Info.SpendCoins(player, info.coins - targetCoins)
			end
		end
	end
	local record: PlayerRecord = {
		scope = Lifecycle.new(), characterScope = nil, lastAttack = 0, lastThrow = 0,
		lastRequest = 0, lastSync = 0, lastUpgrade = -math.huge, closing = false,
		levels = restoredLevels, movement = PersonalMovement.New(),
		carryOverflowQualities = {}, carryPaintedOverflowQualities = {},
		starterCoinsGranted = if pendingReconnect then pendingReconnect.starterCoinsGranted == true else nil,
		upgradeStarterCoinsGranted = if pendingReconnect then pendingReconnect.upgradeStarterCoinsGranted == true else nil,
		pendingPotionsToGrant = if pendingReconnect then ReconnectRules.CopyQualityCounts(pendingReconnect.potions) else nil,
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
	record.scope:Connect(player:GetAttributeChangedSignal("Perm_ReviveStock"):Connect(function(): ()
		self:SyncReviveTalismanTool(player)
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
	GrantStarterCoinsForPlayer(self, player)
	Net.FireNotify(player, { kind = "State", snapshot = self:Snapshot() })
	if self.horror then
		self.horror:AddPlayer(player)
	end
	if self.analyticsTracker:IsGameStarted() then
		local activeCount = 0
		for _, rec in self.players do
			if not rec.closing then
				activeCount += 1
			end
		end
		local dayIndex = if self.horror then self.horror:GetCurrentDayIndex() else 1
		self.analyticsTracker:RecordGameEnter(player, dayIndex, activeCount)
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
	local remainingPlayers: { Player } = {}
	for other, otherRec in self.players do
		if other ~= player and not otherRec.closing and self.data.IsActive(other) then
			table.insert(remainingPlayers, other)
		end
	end
	local dayIndex = if self.horror then self.horror:GetCurrentDayIndex() else 1
	local gemCount = if self.horror then self.horror:GetPlayerSettlementGemCount(player) else 0
	self.analyticsTracker:RecordPlayerLeaveEarly(
		player,
		dayIndex,
		gemCount,
		remainingPlayers,
		math.max(0, dayIndex - 1),
		self.roundProducedSoulStones
	)
	local skipEarlyLeave = self.skipEarlyLeaveUsers[player.UserId] == true
	self.skipEarlyLeaveUsers[player.UserId] = nil
	if self.horror then
		self.horror:RemovePlayer(player, skipEarlyLeave)
	end
	self:ReleasePlayer(player)
	self:ReleasePotions(player)
	if self.gunCombat then
		self.gunCombat:OnPlayerRemoving(player)
	end
	if NPC and NPC.RemovePlayerMemory then
		NPC.RemovePlayerMemory(self.items, player.UserId)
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
			if record.depositQueue and now >= record.depositQueue.nextAt then
				if CarryThrowController.LaunchNextDeposit(CarryCtx(self), player, now) then
					changedMotion = true
				end
			end
		end
	end
	if CarryThrowController.StepMagnetPickup and now >= self.nextMagnetScan then
		self.nextMagnetScan = now + Config.PermanentTuning.MagnetScanInterval
		if CarryThrowController.StepMagnetPickup(CarryCtx(self), now) then
			changedMotion = true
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
				StorageCageController.TryEnableCageCollide(CageCtx(self), item, now)
				if item.location == "Chute" then
					StorageCageController.MarkChuteEntered(item, now)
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
	if CustomerController.Step(self.customer, now, function(baseValue: number, warnIfBlocked: boolean, sellType: "Manual" | "Auto"): boolean
		return self:PayPotionSale(baseValue, warnIfBlocked, sellType)
	end) then
		self.stationVersions.Sigil += 1
		changedMotion = true
	end
	if self.gunCombat and self.gunCombat.Step then
		self.gunCombat:Step(now)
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
		local despawnedIds = NPC.StepCrowd(self.items, obstacles, now, stepDt)
		if despawnedIds and #despawnedIds > 0 then
			for _, id in despawnedIds do
				local despawnItem = self.items[id]
				if despawnItem then
					NPC.StopMotion(despawnItem)
					despawnItem.model:Destroy()
					self.items[id] = nil
					changedMotion = true
				end
			end
		end
	end
	if now < self.nextUpdate then
		if changedMotion then
			self:Changed()
		elseif self._automationCtx then
			AutomationController.FlushAutoRuneVisuals(self._automationCtx)
		end
		return
	end
	self.nextUpdate = now + 0.1
	local changed = changedMotion
	if StorageCageController.StepKinematicCages(CageCtx(self), now) then
		changed = true
	end
	local carryOverflowExpired: { string } = {}
	for id, item in self.items do
		if item.location == "CarryOverflow" and now >= (item.carryOverflowRecycleAt or 0) then
			table.insert(carryOverflowExpired, id)
		end
	end
	for _, id in carryOverflowExpired do
		local item = self.items[id]
		if item then
			Carry.Detach(item, false)
			self.items[id] = nil
			if item.model.Parent ~= nil then
				item.model:Destroy()
			end
			changed = true
		end
	end
	if #self.poolOverflowQualities > 0 and #self.pool < Config.Processing.Storage.PoolVisibleLimit then
		if StorageCageController.ReplenishPoolVisible(CageCtx(self), 2) then
			changed = true
		end
	end
	if #self.chuteOverflowQualities > 0 and #self.chuteVisible < Config.Processing.Storage.ChuteVisibleLimit then
		if StorageCageController.ReplenishChuteVisible(CageCtx(self), 2) then
			changed = true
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
		if item.kind == "Body" and item.model.Parent ~= nil and item.location ~= "Pool" and item.location ~= "CarryOverflow" and not AutomationController.IsAutomationLocation(item.location) then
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
		local cageHandled, cageChanged = StorageCageController.StepCageBody(
			CageCtx(self),
			item,
			torso,
			bodyPos,
			self:IsFacilityUnlocked(GameData.FacilityId.FastChute),
			now
		)
		if cageHandled then
			if cageChanged then
				changed = true
			end
		elseif item.location ~= "Altar" and not AutomationController.IsAutomationLocation(item.location) and primary and (if item.carrySupport then item.carrySupport.Position else primary.Position).Y < -40 then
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
	local targetPopulation = self:GetStreetTargetPopulation()
	if count < targetPopulation and bodies < Config.Npc.Street.MaximumBodies and now >= self.nextSpawn then
		local item = NPC.Spawn(self.runtime, self.items)
		if item then
			self.items[item.id] = item
			changed = true
		end
		local jitter = Config.Npc.Street.SpawnIntervalJitter or 0
		local intervalScale = if jitter > 0 then 1 + (math.random() * 2 - 1) * jitter else 1
		self.nextSpawn = now + math.max(0.35, Config.Npc.Street.SpawnInterval * intervalScale)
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
		local quality = item.quality or GameData.DefaultWhiteBodyId
		local output: Types.AltarOutput = altarOutput or {
			bodyIds = {},
			shelfKey = tostring(quality),
			quality = quality,
		}
		table.insert(output.bodyIds, item.id)
		self:SpawnAltarPotion(item)
		altarOutput = output
		changed = true
	end
	if #self.altarOverflowQueue > 0 then
		local readyVirtual: { { id: string, quality: number, convertEnds: number } } = {}
		local remainingVirtual: { { id: string, quality: number, convertEnds: number } } = {}
		for _, entry in self.altarOverflowQueue do
			if now >= entry.convertEnds then
				table.insert(readyVirtual, entry)
			else
				table.insert(remainingVirtual, entry)
			end
		end
		if #readyVirtual > 0 then
			table.sort(readyVirtual, function(a, b): boolean
				return a.convertEnds < b.convertEnds
			end)
			self.altarOverflowQueue = remainingVirtual
			for _, entry in readyVirtual do
				local quality = entry.quality or GameData.DefaultWhiteBodyId
				local output: Types.AltarOutput = altarOutput or {
					bodyIds = {},
					shelfKey = tostring(quality),
					quality = quality,
				}
				table.insert(output.bodyIds, entry.id)
				self.shelfCounts[quality] = (self.shelfCounts[quality] or 0) + 1
				self:RecordAltarPotionProduced()
				altarOutput = output
				changed = true
			end
		end
	end
	if self.paint and not self:Root(self.paint.player) then
		local player = self.paint.player
		self:EndPaint(player)
		changed = true
	end
	if changed then
		self:Changed(altarOutput)
	elseif self._automationCtx then
		AutomationController.FlushAutoRuneVisuals(self._automationCtx)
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
	CustomerController.FlushPayouts(self.customer, function(baseValue: number, warnIfBlocked: boolean, sellType: "Manual" | "Auto"): boolean
		return self:PayPotionSale(baseValue, warnIfBlocked, sellType)
	end)
	self.closing = true
	for _, stowed in self.stowedEggBodies do
		stowed.item.model:Destroy()
	end
	table.clear(self.stowedEggBodies)
	table.clear(self.mutatingPreStages)
	for _, slide in self.autoOverflowSlides do
		self.items[slide.id] = nil
		if slide.model.Parent ~= nil then
			slide.model:Destroy()
		end
	end
	table.clear(self.autoOverflowSlides)
	table.clear(self.autoOutputSlides)
	AutomationController.CloseAutomation(AutomationCtx(self))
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
	SyncCityPopulationAttributes(self)
	NPC.SetOnStunned(function(_item: Types.Item, attackerUserId: number?): ()
		if self.closing then
			return
		end
		if attackerUserId and attackerUserId > 0 then
			local attacker = Players:GetPlayerByUserId(attackerUserId)
			if attacker then
				local dayIndex = if self.horror then self.horror:GetCurrentDayIndex() else 1
				self.analyticsTracker:RecordGuideStep(attacker, "RagDollKill", dayIndex)
			end
		end
		if self.cityPopulation > 0 then
			self.cityPopulation -= 1
			SyncCityPopulationAttributes(self)
		end
	end)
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
				if player:GetAttribute("OpeningActive") then continue end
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
		stowMutatingBody = function(itemId: string): ()
			self:StowMutatingBody(itemId)
		end,
		rescueMutatingBody = function(itemId: string, dropPosition: Vector3): boolean
			return self:RescueMutatingBody(itemId, dropPosition)
		end,
		onPlayerDisplaced = function(player: Player, position: Vector3): ()
			local record = self.players[player]
			if record then
				PersonalMovement.SyncPosition(record.movement, position)
			end
		end,
		getRoundMetrics = function(): (number, number)
			return self.roundStartedAt, self.roundProducedSoulStones
		end,
		returnPlayerToLobby = function(player: Player): ()
			if self.returnToLobbyHandler then
				self.returnToLobbyHandler(player)
			end
		end,
		resetSession = function(): ()
			self:ResetSession()
		end,
		resetSessionCoins = function(): ()
			Info.ResetSessionCoins()
			for activePlayer, rec in self.players do
				rec.starterCoinsGranted = false
				rec.upgradeStarterCoinsGranted = false
				GrantStarterCoinsForPlayer(self, activePlayer)
			end
		end,
		onMilestoneChanged = function(): ()
			if self.onReconnectMilestone then
				self.onReconnectMilestone()
			end
		end,
		onMatchSettled = function(): ()
			if self.onReconnectMatchSettled then
				self.onReconnectMatchSettled()
			end
		end,
		onPersonalDefeat = function(player: Player): ()
			if self.onReconnectPersonalDefeat then
				self.onReconnectPersonalDefeat(player)
			end
		end,
		onRoundReset = function(): ()
			if self.onReconnectRoundReset then
				self.onReconnectRoundReset()
			end
		end,
		analytics = {
			recordGameStart = function(roundKey: string, activePlayers: { Player }): ()
				local list: { Player } = {}
				for player, record in self.players do
					if not record.closing and self.data.IsActive(player) then
						table.insert(list, player)
					end
				end
				self.analyticsTracker:RecordGameStart(roundKey, if #list > 0 then list else activePlayers)
			end,
			recordWaveStartAll = function(dayIndex: number, activePlayers: { Player }): ()
				local list: { Player } = {}
				for player, record in self.players do
					if not record.closing and self.data.IsActive(player) then
						table.insert(list, player)
					end
				end
				self.analyticsTracker:RecordWaveStartForAll(dayIndex, if #list > 0 then list else activePlayers)
			end,
			recordNightStart = function(dayIndex: number, activePlayers: { Player }, producedCount: number): ()
				local list: { Player } = {}
				for player, record in self.players do
					if not record.closing and self.data.IsActive(player) then
						table.insert(list, player)
					end
				end
				self.analyticsTracker:RecordNightStart(dayIndex, if #list > 0 then list else activePlayers, producedCount)
			end,
			recordWaveEnd = function(dayIndex: number, activePlayers: { Player }, endType: number, producedCount: number): ()
				local list: { Player } = {}
				for player, record in self.players do
					if not record.closing and self.data.IsActive(player) then
						table.insert(list, player)
					end
				end
				self.analyticsTracker:RecordWaveEnd(dayIndex, if #list > 0 then list else activePlayers, endType, producedCount)
			end,
			recordCrisisStart = function(crisisKey: string, dayIndex: number, crisisType: string, activePlayers: { Player }): ()
				local list: { Player } = {}
				for player, record in self.players do
					if not record.closing and self.data.IsActive(player) then
						table.insert(list, player)
					end
				end
				self.analyticsTracker:RecordCrisisStart(crisisKey, dayIndex, crisisType, if #list > 0 then list else activePlayers)
			end,
			recordCrisisEnd = function(crisisKey: string, result: "Resolved" | "Failed", activePlayers: { Player }): ()
				local list: { Player } = {}
				for player, record in self.players do
					if not record.closing and self.data.IsActive(player) then
						table.insert(list, player)
					end
				end
				self.analyticsTracker:RecordCrisisEnd(crisisKey, result, if #list > 0 then list else activePlayers)
			end,
			recordMonsterDamage = function(player: Player, monsterKind: string): ()
				self.analyticsTracker:RecordMonsterDamage(player, monsterKind)
			end,
			recordPlayerDied = function(player: Player, dayIndex: number, phase: string): ()
				self.analyticsTracker:RecordPlayerDied(player, dayIndex, phase)
			end,
			recordPlayerRevived = function(player: Player, dayIndex: number, reviveType: string): ()
				self.analyticsTracker:RecordPlayerRevived(player, dayIndex, reviveType)
			end,
			recordSettlement = function(
				outcome: "Victory" | "Defeat",
				dayIndex: number,
				survivedNights: number,
				producedCount: number,
				memberPlayers: { Player },
				getGemCountForPlayer: (player: Player) -> number
			): ()
				self.analyticsTracker:RecordSettlement(outcome, dayIndex, survivedNights, producedCount, memberPlayers, getGemCountForPlayer)
			end,
		},
	})
	self.scope:Connect(Net.ConnectRequest(function(player: Player, request: Types.Request): ()
		self:OnRequest(player, request)
	end))
	self.scope:Connect(ServerMsg.ConnectPlayerPermanentDataChanged(function(player: Player, changedItemId: number?): ()
		if changedItemId == Config.PermanentItemId.StarterGearBox or changedItemId == nil then
			GrantStarterCoinsForPlayer(self, player)
		end
	end))
	self.scope:Connect(RunService.Heartbeat:Connect(function(dt: number): ()
		local now = workspace:GetServerTimeNow()
		for player, record in self.players do
			local character = player.Character
			if character and record.characterScope and not record.closing then
				local locked = (self.paint ~= nil and self.paint.player == player)
					or (self.horror ~= nil and (self.horror:IsPlayerWallLocked(player) or self.horror:IsPlayerDead(player)))
				PersonalMovement.Step(record.movement, character, locked, now, dt, player:GetAttribute("Perm_PERM04") == true)
			end
		end
		if self.horror then
			self.horror:Step(dt, now)
		end
		self:Update()
	end))
	for facilityId, pads in Scene.UnlockPadsByFacility do
		for _, pad in pads do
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
						if not player:GetAttribute("OpeningActive") then self:TryUnlockFacility(player, facilityId) end
					end
				end))
			end
		end
	end
	local targetPopulation = self:GetStreetTargetPopulation()
	local initialCount = math.min(Config.Npc.Street.InitialStreetCount or targetPopulation, targetPopulation)
	for _ = 1, initialCount do
		local item = NPC.Spawn(self.runtime, self.items, { fromTunnel = false })
		if item then
			self.items[item.id] = item
		end
	end
	SpawnInitialPoolBodies(self)
	self.nextSpawn = workspace:GetServerTimeNow() + 0.5
	self:Changed()
	QuickCommandService.RegisterHandler("carrybody", function(player: Player, args: { string }): (boolean, string)
		local quality, isPainted, errMsg = ParseDebugCarryBodyArgs(args)
		if not quality then
			return false, errMsg or "参数无效"
		end
		return self:GiveDebugBody(player, quality, isPainted)
	end)
	QuickCommandService.RegisterHandler("spawnbody", function(player: Player, args: { string }): (boolean, string)
		if #args > 1 then
			return false, "用法：/spawnbody [1|2|3|normal|gold|diamond]"
		end
		local quality, errMsg = ResolveDebugBodyQuality(args[1])
		if not quality then
			return false, errMsg or "参数无效"
		end
		return self:SpawnDebugStreetBody(player, quality)
	end)
	QuickCommandService.RegisterHandler("customer", function(_player: Player, args: { string }): (boolean, string)
		local total = #Config.Customer.TemplateNames
		local targetIndex: number? = nil
		if #args == 1 then
			local raw = string.lower(args[1])
			if raw ~= "next" then
				local parsed = tonumber(raw)
				if not parsed or parsed % 1 ~= 0 or parsed < 1 or parsed > total then
					return false, string.format("用法：/customer [next | 1~%d]", total)
				end
				targetIndex = parsed
			end
		elseif #args > 1 then
			return false, string.format("用法：/customer [next | 1~%d]", total)
		end
		CustomerController.FlushPayouts(self.customer, function(baseValue: number, warnIfBlocked: boolean): boolean
			return self:PayPotionSale(baseValue, warnIfBlocked)
		end)
		local name, idx, count = CustomerController.ForceSwitch(self.customer, workspace:GetServerTimeNow(), targetIndex)
		self.stationVersions.Sigil += 1
		self:Changed()
		return true, string.format("已切换客人：%s (%d/%d)", name, idx, count)
	end)
end
function Manager.StartMatchClock(self: Manager): ()
	self.roundStartedAt = workspace:GetServerTimeNow()
	self.roundProducedSoulStones = 0
	if self.horror then
		self.horror:StartClock()
	end
end

function Manager.SetReturnToLobbyHandler(self: Manager, handler: (player: Player) -> ()): ()
	self.returnToLobbyHandler = handler
end

function Manager.SetReconnectCallbacks(
	self: Manager,
	callbacks: {
		onMilestoneChanged: (() -> ())?,
		onMatchSettled: (() -> ())?,
		onPersonalDefeat: ((player: Player) -> ())?,
		onRoundReset: (() -> ())?,
	}
): ()
	self.onReconnectMilestone = callbacks.onMilestoneChanged
	self.onReconnectMatchSettled = callbacks.onMatchSettled
	self.onReconnectPersonalDefeat = callbacks.onPersonalDefeat
	self.onReconnectRoundReset = callbacks.onRoundReset
end

function Manager.SetRoundKey(self: Manager, roundKey: string): ()
	if self.horror then
		self.horror:SetRoundKey(roundKey)
	end
end

function Manager.IsMatchSettled(self: Manager): boolean
	return if self.horror then self.horror:IsSettled() else false
end

function Manager.IsPlayerPersonalDefeated(self: Manager, player: Player): boolean
	return if self.horror then self.horror:IsPersonalDefeated(player) else false
end

function Manager.HasPendingTalisman(self: Manager, player: Player): boolean
	return if self.horror then self.horror:HasPendingTalisman(player) else false
end

function Manager.ForcePersonalDefeat(self: Manager, player: Player): ()
	if self.horror then
		self.horror:ForcePersonalDefeat(player)
	end
end

function Manager.MarkSkipEarlyLeave(self: Manager, player: Player, skip: boolean): ()
	if skip then
		self.skipEarlyLeaveUsers[player.UserId] = true
	else
		self.skipEarlyLeaveUsers[player.UserId] = nil
	end
end

function Manager.CacheDisconnectedSnapshot(self: Manager, userId: number, data: Config.ReconnectSaveData): ()
	self.disconnectedSnapshots[userId] = ReconnectRules.CopyReconnectSaveData(data) :: Config.ReconnectSaveData
end

function Manager.TakeDisconnectedSnapshot(self: Manager, userId: number): Config.ReconnectSaveData?
	local snap = self.disconnectedSnapshots[userId]
	self.disconnectedSnapshots[userId] = nil
	return snap
end

function Manager.ClearAllDisconnectedSnapshots(self: Manager): ()
	table.clear(self.disconnectedSnapshots)
end

function Manager.SetPendingReconnectApply(self: Manager, userId: number, data: Config.ReconnectSaveData): ()
	self.pendingReconnectApply[userId] = ReconnectRules.CopyReconnectSaveData(data) :: Config.ReconnectSaveData
end

local function AddQualityBucket(buckets: { number }, quality: number?, amount: number?): ()
	local maxBuckets = Config.Reconnect.QualityBucketCount
	local q = math.clamp(math.floor(quality or 1), 1, maxBuckets)
	local delta = math.max(0, math.floor(amount or 1))
	buckets[q] = math.min(Config.Reconnect.MaxQualityCount, (buckets[q] or 0) + delta)
end

-- 掉线或关服瞬间在 Freeze 之前采集个人快照（含背包药水），并将玩家肩扛 NPC 直接按品质归集进手动存放池 Pool
function Manager.CollectAndStashPlayerForDisconnect(
	self: Manager,
	player: Player,
	matchId: string,
	roundId: string,
	accessCode: string,
	now: number
): Config.ReconnectSaveData?
	local record = self.players[player]
	local info = Info.GetPlayerInfo(player)
	if not record or not info then
		return nil
	end
	if self.paint and self.paint.player == player then
		self:EndPaint(player, false)
	end
	record.depositQueue = nil

	-- 采集背包/手持药水（按品质 1/2/3 计数）
	local potions = table.create(Config.Reconnect.QualityBucketCount, 0)
	local ownedPotions = self:OwnedPotions(player)
	for _, potionItem in ownedPotions do
		AddQualityBucket(potions, potionItem.quality, math.max(1, potionItem.stack or 1))
	end

	-- 将玩家肩扛中及溢出队列里的 NPC 直接归集入手动存放池 Pool，避免关服前 ReleasePlayer 丢地漏算
	local stashedIds: { string } = {}
	for id, item in self.items do
		if
			item.kind == "Body"
			and (
				item.holder == player
				or (item.location == "CarryOverflow" and item.carrySlot ~= nil and item.carrySlot.holderUserId == player.UserId)
			)
		then
			table.insert(stashedIds, id)
		end
	end
	for _, id in stashedIds do
		local item = self.items[id]
		if item then
			table.insert(self.poolOverflowQualities, math.clamp(math.floor(item.quality or 1), 1, Config.Reconnect.QualityBucketCount))
			Carry.Detach(item, false)
			self.items[id] = nil
			if item.model.Parent ~= nil then
				item.model:Destroy()
			end
		end
	end
	for _, q in record.carryOverflowQualities do
		table.insert(self.poolOverflowQualities, math.clamp(math.floor(q), 1, Config.Reconnect.QualityBucketCount))
	end
	table.clear(record.carryOverflowQualities)
	for _, q in record.carryPaintedOverflowQualities do
		table.insert(self.poolOverflowQualities, math.clamp(math.floor(q), 1, Config.Reconnect.QualityBucketCount))
	end
	table.clear(record.carryPaintedOverflowQualities)

	local levelsCopy: { [string]: number } = {}
	for key, val in record.levels :: { [string]: number } do
		if type(key) == "string" and type(val) == "number" and val == val and val >= 0 then
			levelsCopy[key] = math.min(Config.Reconnect.MaxLevelValue, math.floor(val))
		end
	end

	local dayIndex = if self.horror then math.max(1, math.floor(self.horror:GetCurrentDayIndex())) else 1
	self:Changed()
	return {
		matchId = matchId,
		roundId = roundId,
		accessCode = accessCode,
		expiresAt = now + Config.Reconnect.PersonalWindowSeconds,
		coins = math.clamp(math.floor(info.coins), 0, Config.Player.Economy.MaximumCoins),
		levels = levelsCopy,
		starterCoinsGranted = record.starterCoinsGranted == true,
		upgradeStarterCoinsGranted = record.upgradeStarterCoinsGranted == true,
		leftDayIndex = dayIndex,
		pendingTalismanOnLeave = self:HasPendingTalisman(player),
		potions = potions,
	}
end

-- 导出独立房间公共表紧凑快照（isClosing=true 时将公共表 TTL 收紧为 10 分钟；DawnBlocked 自动转为 Night 缓冲）
function Manager.ExportMatchRecord(self: Manager, now: number, isClosing: boolean): ReconnectRules.MatchReconnectRecord
	local bucketCount = Config.Reconnect.QualityBucketCount
	local dayIndex = 1
	local rawPhase = "Day"
	local rawRem = Config.Horror.Cycle.DayDuration
	if self.horror then
		dayIndex, rawPhase, rawRem = self.horror:GetClockSnapshot()
	end
	local resolvedPhase, resolvedRem = ReconnectRules.ResolveRebuildClock(rawPhase, rawRem)
	local typedPhase: "Day" | "Night" = if resolvedPhase == "Night" then "Night" else "Day"

	local facilities: { number } = {}
	for facilityId, unlocked in self.unlockedFacilities do
		if unlocked == true then
			table.insert(facilities, facilityId)
		end
	end
	table.sort(facilities)

	local bruteOrder = GameData.GetBruteUpgradeOrder()
	local bruteList: { { number } } = {}
	for variant = 1, 2 do
		local entry: { number } = {}
		local levels = self.bruteUpgrades[variant]
		for _, category in bruteOrder do
			local lv = if levels and type(levels[category]) == "number" then levels[category] else 1
			table.insert(entry, math.clamp(math.floor(lv), 0, Config.Reconnect.MaxLevelValue))
		end
		table.insert(bruteList, entry)
	end

	local mp = table.create(bucketCount, 0)
	for _, id in self.pool do
		local item = self.items[id]
		if item then
			AddQualityBucket(mp, item.quality, 1)
		end
	end
	for _, q in self.poolOverflowQualities do
		AddQualityBucket(mp, q, 1)
	end
	if self.tableId and self.items[self.tableId] then
		AddQualityBucket(mp, self.items[self.tableId].quality, 1)
	end
	if self.altarId and self.items[self.altarId] then
		AddQualityBucket(mp, self.items[self.altarId].quality, 1)
	end
	for _, entry in self.altarOverflowQueue do
		AddQualityBucket(mp, entry.quality, 1)
	end
	-- 在场玩家当前肩扛及溢出（里程碑快照期间一并统计，不丢在途进度）
	for player, rec in self.players do
		if not rec.closing then
			for _, item in self.items do
				if item.kind == "Body" and item.holder == player then
					AddQualityBucket(mp, item.quality, 1)
				end
			end
			for _, q in rec.carryOverflowQualities do
				AddQualityBucket(mp, q, 1)
			end
			for _, q in rec.carryPaintedOverflowQualities do
				AddQualityBucket(mp, q, 1)
			end
		end
	end

	local ac = table.create(bucketCount, 0)
	for _, id in self.chuteVisible do
		local item = self.items[id]
		if item then
			AddQualityBucket(ac, item.quality, 1)
		end
	end
	for _, q in self.chuteOverflowQualities do
		AddQualityBucket(ac, q, 1)
	end
	for _, id in self.autoIntakeQueue do
		local item = self.items[id]
		if item then
			AddQualityBucket(ac, item.quality, 1)
		end
	end
	if self.autoRuneItemId and self.items[self.autoRuneItemId] then
		AddQualityBucket(ac, self.items[self.autoRuneItemId].quality, 1)
	elseif self.autoRuneVirtualQuality then
		AddQualityBucket(ac, self.autoRuneVirtualQuality, 1)
	end
	if self.agents then
		for _, brute in self.agents.brutes do
			for _, id in brute.carryingIds do
				local item = self.items[id]
				if item then
					AddQualityBucket(ac, item.quality, 1)
				end
			end
		end
	end

	local ap = table.create(bucketCount, 0)
	for _, id in self.autoPaintedVisible do
		local item = self.items[id]
		if item then
			AddQualityBucket(ap, item.quality, 1)
		end
	end
	for _, q in self.autoPaintedOverflowQualities do
		AddQualityBucket(ap, q, 1)
	end
	if self.autoSmelterItemId and self.items[self.autoSmelterItemId] then
		AddQualityBucket(ap, self.items[self.autoSmelterItemId].quality, 1)
	elseif self.autoSmelterVirtualQuality then
		AddQualityBucket(ap, self.autoSmelterVirtualQuality, 1)
	end

	local ms = table.create(bucketCount, 0)
	for q = 1, bucketCount do
		AddQualityBucket(ms, q, self.shelfCounts[q] or 0)
	end

	local as = table.create(bucketCount, 0)
	for q = 1, bucketCount do
		AddQualityBucket(as, q, self.autoShelfCounts[q] or 0)
	end
	if self.agents and self.agents.clerk then
		for q = 1, bucketCount do
			AddQualityBucket(as, q, self.agents.clerk.carryingQualityCounts[q] or 0)
		end
	end

	local ttl = if isClosing then Config.Reconnect.ClosingRoomTtlSeconds else Config.Reconnect.ActiveRoomTtlSeconds
	return {
		d = math.max(1, math.floor(dayIndex)),
		ph = typedPhase,
		rem = resolvedRem,
		f = facilities,
		b = bruteList,
		p = math.clamp(math.floor(self.roundProducedSoulStones), 0, Config.Player.Economy.MaximumCoins),
		mp = mp,
		ac = ac,
		ap = ap,
		ms = ms,
		as = as,
		expiresAt = now + ttl,
	}
end

-- 私服销毁后重建：恢复设施、打手等级、三池 NPC、货架药水与昼夜剩余秒数
function Manager.RestoreMatchRecord(self: Manager, record: ReconnectRules.MatchReconnectRecord, roundId: string): ()
	-- 清理默认生成的初始 Pool 白膜，防止与快照计数叠加
	for _, id in table.clone(self.pool) do
		local item = self.items[id]
		if item then
			self.items[id] = nil
			if item.model.Parent ~= nil then
				item.model:Destroy()
			end
		end
	end
	table.clear(self.pool)
	table.clear(self.poolStack)
	table.clear(self.poolOverflowQualities)
	table.clear(self.chuteOverflowQualities)
	table.clear(self.autoPaintedOverflowQualities)
	table.clear(self.shelfCounts)
	table.clear(self.autoShelfCounts)

	self.roundProducedSoulStones = math.max(0, math.floor(record.p))
	self.roundStartedAt = workspace:GetServerTimeNow()

	local sortedFacilities = table.clone(record.f)
	table.sort(sortedFacilities)
	local autoCtx = AutomationCtx(self)
	for _, facilityId in sortedFacilities do
		if GameData.GetFacility(facilityId) then
			self.unlockedFacilities[facilityId] = true
			AutomationController.ApplyFacilityWorldState(autoCtx, facilityId)
		end
	end

	local bruteOrder = GameData.GetBruteUpgradeOrder()
	for variant = 1, 2 do
		local savedLevels = record.b[variant]
		if savedLevels then
			local target = self.bruteUpgrades[variant]
			if not target then
				target = {}
				self.bruteUpgrades[variant] = target
			end
			for idx, category in bruteOrder do
				local rawLv = savedLevels[idx]
				if type(rawLv) == "number" and rawLv == rawLv then
					target[category] = math.max(1, math.floor(rawLv))
				end
			end
			AutomationController.SyncBruteUpgrades(autoCtx, variant, target.weapon or 1, target.carryTool or 1)
		end
	end

	for q = 1, Config.Reconnect.QualityBucketCount do
		for _ = 1, record.mp[q] or 0 do
			table.insert(self.poolOverflowQualities, q)
		end
		for _ = 1, record.ac[q] or 0 do
			table.insert(self.chuteOverflowQualities, q)
		end
		for _ = 1, record.ap[q] or 0 do
			table.insert(self.autoPaintedOverflowQualities, q)
		end
		local manualCount = record.ms[q] or 0
		if manualCount > 0 then
			self.shelfCounts[q] = manualCount
		end
		local autoCount = record.as[q] or 0
		if autoCount > 0 then
			self.autoShelfCounts[q] = autoCount
		end
	end

	local cageCtx = CageCtx(self)
	local now = workspace:GetServerTimeNow()
	StorageCageController.ReplenishPoolVisible(cageCtx, Config.Processing.Storage.PoolVisibleLimit)
	StorageCageController.ReplenishChuteVisible(cageCtx, Config.Processing.Storage.ChuteVisibleLimit)
	StorageCageController.ReplenishAutoPaintedVisible(cageCtx, now)

	if self.horror then
		self.horror:SetRoundKey(roundId)
		local phase, rem = ReconnectRules.ResolveRebuildClock(record.ph, record.rem)
		local typedPhase: "Day" | "Night" = if phase == "Night" then "Night" else "Day"
		self.horror:RestoreClockState(record.d, typedPhase, rem)
	end
	self:Changed()
end

function Manager.PrepareReturnToLobby(self: Manager, player: Player): ()
	if self.horror then
		self.horror:PrepareReturnToLobby(player)
		local remainingPlayers: { Player } = {}
		for other, otherRec in self.players do
			if other ~= player and not otherRec.closing and self.data.IsActive(other) then
				table.insert(remainingPlayers, other)
			end
		end
		local dayIndex = self.horror:GetCurrentDayIndex()
		local gemCount = self.horror:GetPlayerSettlementGemCount(player)
		self.analyticsTracker:RecordPlayerLeaveEarly(
			player,
			dayIndex,
			gemCount,
			remainingPlayers,
			math.max(0, dayIndex - 1),
			self.roundProducedSoulStones
		)
	end
end

function Manager.GetCurrentRoundKey(self: Manager): string?
	if self.horror then
		return self.horror:GetCurrentRoundKey()
	end
	local key = self.analyticsTracker:GetRoundKey()
	return if key ~= "" then key else nil
end

function Manager.GetCurrentWaveId(self: Manager): number
	if self.horror then
		return GameAnalyticsTracker.ResolveWaveId(self.horror:GetCurrentDayIndex())
	end
	return self.analyticsTracker:GetCurrentWaveId()
end

function Manager.OnPlayerReturningToLobby(self: Manager, player: Player): ()
	if self.horror then
		self.horror:OnPlayerReturningToLobby(player)
	end
end

function Manager.TriggerVictory(self: Manager): boolean
	if self.horror then
		return self.horror:TriggerVictory()
	end
	return false
end

function Manager.Destroy(self: Manager): ()
	if not self.initialized then
		return
	end
	self.initialized = false
	NPC.SetOnStunned(nil)
	QuickCommandService.UnregisterHandler("carrybody")
	QuickCommandService.UnregisterHandler("spawnbody")
	QuickCommandService.UnregisterHandler("customer")
	self:Close()
	if self.horror then
		self.horror:Destroy()
		self.horror = nil
	end
	AutomationController.DestroyAgents(AutomationCtx(self))
	if NPC and NPC.ResetCrowd then
		NPC.ResetCrowd()
	end
	self.scope:Destroy()
end
CageCtx = function(self: Manager): StorageCageController.Context
	if self._cageCtx then
		return self._cageCtx
	end
	local ctx: StorageCageController.Context = {
		items = self.items,
		players = self.players,
		pool = self.pool,
		poolStack = self.poolStack,
		chuteVisible = self.chuteVisible,
		chuteStack = self.chuteStack,
		pendingCageCollide = self.pendingCageCollide,
		autoPaintedVisible = self.autoPaintedVisible,
		autoOutputSlides = self.autoOutputSlides,
		autoOverflowSlides = self.autoOverflowSlides,
		getRoot = function(player: Player): BasePart?
			return self:Root(player)
		end,
		getPoolOverflowCount = function(): number
			return #self.poolOverflowQualities
		end,
		pushPoolOverflow = function(quality: number): ()
			PushOverflow(self.poolOverflowQualities, quality)
		end,
		popPoolOverflow = function(): number
			return PopOverflow(self.poolOverflowQualities)
		end,
		pushPoolOverflowFront = function(quality: number): ()
			PushOverflowFront(self.poolOverflowQualities, quality)
		end,
		getChuteOverflowCount = function(): number
			return #self.chuteOverflowQualities
		end,
		pushChuteOverflow = function(quality: number): ()
			PushOverflow(self.chuteOverflowQualities, quality)
		end,
		popChuteOverflow = function(): number
			return PopOverflow(self.chuteOverflowQualities)
		end,
		pushChuteOverflowFront = function(quality: number): ()
			PushOverflowFront(self.chuteOverflowQualities, quality)
		end,
		getAutoPaintedOverflowCount = function(): number
			return #self.autoPaintedOverflowQualities
		end,
		pushAutoPaintedOverflow = function(quality: number): ()
			PushOverflow(self.autoPaintedOverflowQualities, quality)
		end,
		popAutoPaintedOverflow = function(): number
			return PopOverflow(self.autoPaintedOverflowQualities)
		end,
		nextPoseSeed = function(): number
			self.nextPoseSeed += 1
			return self.nextPoseSeed
		end,
		createStationBody = function(location: string, stage: string, pose: CFrame, quality: number?): Types.Item?
			return CarryThrowController.CreateStationBody(self.runtime, self.items, location, stage, pose, quality)
		end,
		queueAutoRuneSegments = function(item: Types.Item, segments: { Types.VisualSegment }): ()
			AutomationController.QueueAutoRuneSegments(AutomationCtx(self), item, segments)
		end,
	}
	self._cageCtx = ctx
	return ctx
end
AutomationCtx = function(self: Manager): AutomationController.Context
	if self._automationCtx then
		return self._automationCtx
	end
	local ctx: AutomationController.Context = {
		data = self.data,
		runtime = self.runtime,
		scope = self.scope,
		items = self.items,
		players = self.players,
		stationVersions = self.stationVersions,
		chuteVisible = self.chuteVisible,
		autoPaintedVisible = self.autoPaintedVisible,
		autoOutputSlides = self.autoOutputSlides,
		autoOverflowSlides = self.autoOverflowSlides,
		unlockedFacilities = self.unlockedFacilities,
		unlockLocks = self.unlockLocks,
		hiddenFacilities = self.hiddenFacilities,
		dimmedFacilityLights = self.dimmedFacilityLights,
		padRestores = self.padRestores,
		coverRestores = self.coverRestores,
		autoIntakeQueue = self.autoIntakeQueue,
		autoIntakeSlides = self.autoIntakeSlides,
		autoRuneVisualQueue = self.autoRuneVisualQueue,
		autoShelfCounts = self.autoShelfCounts,
		bruteUpgrades = self.bruteUpgrades,
		isClosing = function(): boolean
			return self.closing
		end,
		getRoot = function(player: Player): BasePart?
			return self:Root(player)
		end,
		getAgents = function(): AutomationAgents.State?
			return self.agents
		end,
		setAgents = function(state: AutomationAgents.State?): ()
			self.agents = state
		end,
		getChuteOverflowCount = function(): number
			return #self.chuteOverflowQualities
		end,
		pushChuteOverflow = function(quality: number): ()
			PushOverflow(self.chuteOverflowQualities, quality)
		end,
		popChuteOverflow = function(): number
			return PopOverflow(self.chuteOverflowQualities)
		end,
		getChuteCount = function(): number
			return self:ChuteCount()
		end,
		getAutoPaintedCount = function(): number
			return self:AutoPaintedCount()
		end,
		getAutoPaintedOverflowCount = function(): number
			return #self.autoPaintedOverflowQualities
		end,
		pushAutoPaintedOverflow = function(quality: number): ()
			PushOverflow(self.autoPaintedOverflowQualities, quality)
		end,
		popAutoPaintedOverflow = function(): number
			return PopOverflow(self.autoPaintedOverflowQualities)
		end,
		getAutoShelfCount = function(): number
			return self:AutoShelfCount()
		end,
		incrementAutoShelfTakeSerial = function(): ()
			self.autoShelfTakeSerial += 1
		end,
		onAutoPotionProduced = function(): ()
			self:RecordAltarPotionProduced()
		end,
		getAutoRuneItemId = function(): string?
			return self.autoRuneItemId
		end,
		setAutoRuneItemId = function(id: string?): ()
			self.autoRuneItemId = id
		end,
		getAutoRuneVirtualQuality = function(): number?
			return self.autoRuneVirtualQuality
		end,
		setAutoRuneVirtualQuality = function(quality: number?): ()
			self.autoRuneVirtualQuality = quality
		end,
		getAutoRuneEnds = function(): number
			return self.autoRuneEnds
		end,
		setAutoRuneEnds = function(ends: number): ()
			self.autoRuneEnds = ends
		end,
		getAutoRuneIntake = function(): { startedAt: number, origin: CFrame, fromQueue: boolean? }?
			return self.autoRuneIntake
		end,
		setAutoRuneIntake = function(intake: { startedAt: number, origin: CFrame, fromQueue: boolean? }?): ()
			self.autoRuneIntake = intake
		end,
		getAutoRuneSegments = function(): { Types.VisualSegment }?
			return self.autoRuneSegments
		end,
		setAutoRuneSegments = function(segments: { Types.VisualSegment }?): ()
			self.autoRuneSegments = segments
		end,
		getAutoRuneCursor = function(): number
			return self.autoRuneCursor
		end,
		setAutoRuneCursor = function(cursor: number): ()
			self.autoRuneCursor = cursor
		end,
		getAutoSmelterItemId = function(): string?
			return self.autoSmelterItemId
		end,
		setAutoSmelterItemId = function(id: string?): ()
			self.autoSmelterItemId = id
		end,
		getAutoSmelterVirtualQuality = function(): number?
			return self.autoSmelterVirtualQuality
		end,
		setAutoSmelterVirtualQuality = function(quality: number?): ()
			self.autoSmelterVirtualQuality = quality
		end,
		getAutoTransfer = function(): { startedAt: number, origin: CFrame, fromOutput: boolean }?
			return self.autoTransfer
		end,
		setAutoTransfer = function(transfer: { startedAt: number, origin: CFrame, fromOutput: boolean }?): ()
			self.autoTransfer = transfer
		end,
		getAutoSmelterEnds = function(): number
			return self.autoSmelterEnds
		end,
		setAutoSmelterEnds = function(ends: number): ()
			self.autoSmelterEnds = ends
		end,
		bodyPosition = function(item: Types.Item): Vector3?
			return StorageCageController.BodyPosition(item)
		end,
		removeFromChuteAndCollapse = function(id: string, removedPos: Vector3?, now: number): ()
			if Config.Processing.Storage.KinematicCageEnabled then
				StorageCageController.RemoveFromCageAndCollapse(CageCtx(self), "Chute", id, now)
			elseif removedPos then
				StorageCageController.WakeCageAbove(CageCtx(self), "Chute", removedPos, now)
			end
		end,
		replenishChuteVisible = function(): ()
			self:ReplenishChuteVisible()
		end,
		pushChuteItem = function(item: Types.Item, restoreTool: boolean?): ()
			self:PushChuteItem(item, restoreTool)
		end,
		spawnAutoPaintedBody = function(quality: number?): Types.Item?
			return self:SpawnAutoPaintedBody(quality)
		end,
		peekAutoPaintedItem = function(): Types.Item?
			return self:PeekAutoPaintedItem()
		end,
		pushAutoPaintedItem = function(item: Types.Item, now: number?, animateFromBed: boolean?): ()
			self:PushAutoPaintedItem(item, now, animateFromBed)
		end,
		replenishAutoPaintedVisible = function(now: number?): ()
			self:ReplenishAutoPaintedVisible(now)
		end,
		takeAutoPaintedOverflow = function(): number
			return StorageCageController.TakeAutoPaintedOverflow(CageCtx(self))
		end,
		markAutoPaintedAppearance = function(item: Types.Item): ()
			StorageCageController.MarkAutoPaintedAppearance(item)
		end,
		payPotionSale = function(baseValue: number, warnIfBlocked: boolean, sellType: ("Manual" | "Auto")?): boolean
			return self:PayPotionSale(baseValue, warnIfBlocked, sellType or "Auto")
		end,
		canPayPotionSale = function(baseValue: number): boolean
			return self:CanPayPotionSale(baseValue)
		end,
		isCustomerReady = function(): boolean
			return self:IsCustomerReady()
		end,
		beginCustomerTrade = function(submitterUserId: number?, fromPosition: Vector3, count: number, baseValue: number, warnIfBlocked: boolean, qualities: { number }?, qualityCounts: { [number]: number }?): boolean
			return self:BeginCustomerTrade(submitterUserId, fromPosition, count, baseValue, warnIfBlocked, qualities, qualityCounts)
		end,
		onFacilityUnlocked = function(player: Player, facilityId: number, cost: number): ()
			local dayIndex = if self.horror then self.horror:GetCurrentDayIndex() else 1
			self.analyticsTracker:RecordBuyUpgrade(player, dayIndex, "Facility", facilityId, 1, cost)
			if self.onReconnectMilestone then
				self.onReconnectMilestone()
			end
		end,
		applyBruteGunPassives = function(bruteActorId: number, tier: GameData.WeaponConfig, targetId: string, item: Types.Item?, hitPos: Vector3, stepNow: number): ()
			local combat = EnsureGunCombat(self)
			if combat.ApplyBruteHitPassives then
				combat:ApplyBruteHitPassives(bruteActorId, tier, targetId, item, hitPos, stepNow)
			end
		end,
		changed = function(): ()
			self:Changed()
		end,
	}
	self._automationCtx = ctx
	return ctx
end
PaintCtx = function(self: Manager): PaintSessionController.Context
	if self._paintCtx then
		return self._paintCtx
	end
	local ctx: PaintSessionController.Context = {
		items = self.items,
		pool = self.pool,
		getPaint = function(): PaintSession?
			return self.paint
		end,
		setPaint = function(session: PaintSession?): ()
			self.paint = session
		end,
		getTableId = function(): string?
			return self.tableId
		end,
		setTableId = function(id: string?): ()
			self.tableId = id
		end,
		getPoolOverflowCount = function(): number
			return #self.poolOverflowQualities
		end,
		popPoolOverflow = function(): number
			return PopOverflow(self.poolOverflowQualities)
		end,
		pushPoolOverflowFront = function(quality: number): ()
			PushOverflowFront(self.poolOverflowQualities, quality)
		end,
		getPlayerCarryOverflowCount = function(player: Player): number
			local record = self.players[player]
			return if record then #record.carryOverflowQualities else 0
		end,
		popPlayerCarryOverflow = function(player: Player): number
			local record = self.players[player]
			return if record then PopOverflow(record.carryOverflowQualities) else 1
		end,
		pushPlayerCarryOverflowFront = function(player: Player, quality: number): ()
			local record = self.players[player]
			if record then
				PushOverflowFront(record.carryOverflowQualities, quality)
			end
		end,
		getPlayerRuneBatchLimit = function(player: Player): number
			local record = self.players[player]
			return if record then PersonalRules.GetEffectiveRuneBatch(record.levels.runeBatch, player:GetAttribute("Perm_BrushSkin") :: any) else 1
		end,
		getPlayerMovement = function(player: Player): PersonalMovement.State?
			local record = self.players[player]
			return if record then record.movement else nil
		end,
		root = function(player: Player): BasePart?
			return self:Root(player)
		end,
		carried = function(player: Player): { Types.Item }
			return self:Carried(player)
		end,
		shoulderOccupied = function(player: Player): boolean
			return self:ShoulderOccupied(player)
		end,
		takeBody = function(player: Player, item: Types.Item): boolean
			return self:TakeBody(player, item)
		end,
		restack = function(player: Player): ()
			self:Restack(player)
		end,
		tell = function(player: Player, textId: GameTexts.TextId, args: { string }?): ()
			self:Tell(player, textId, args)
		end,
		changed = function(): ()
			self:Changed()
		end,
		beginPaint = function(player: Player, item: Types.Item, arrivalStarts: number?, existingBatch: { Types.Item }?): boolean
			return self:BeginPaint(player, item, arrivalStarts, existingBatch)
		end,
		endPaint = function(player: Player, allowContinuation: boolean?): ()
			self:EndPaint(player, allowContinuation)
		end,
		launchToAltar = function(item: Types.Item, started: number?): ()
			self:LaunchToAltar(item, started)
		end,
		onRunePainted = function(player: Player): ()
			local dayIndex = if self.horror then self.horror:GetCurrentDayIndex() else 1
			self.analyticsTracker:RecordGuideStep(player, "RuneGuide", dayIndex)
		end,
		replenishPoolVisible = function(): ()
			self:ReplenishPoolVisible()
		end,
		spawnPoolBody = function(quality: number?): Types.Item?
			return self:SpawnPoolBody(quality)
		end,
		createStationBody = function(location: string, stage: string, pose: CFrame, quality: number?): Types.Item?
			return CarryThrowController.CreateStationBody(self.runtime, self.items, location, stage, pose, quality)
		end,
		placeIntoCageKinematic = function(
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
			StorageCageController.PlaceIntoCageKinematic(CageCtx(self), item, cage, from, duration, ownerUserId, preferredWorldPos, segments, locationOverride, restoreTool)
		end,
		removeFromCageAndCollapse = function(cage: "Pool" | "Chute", itemId: string, now: number): ()
			StorageCageController.RemoveFromCageAndCollapse(CageCtx(self), cage, itemId, now)
		end,
		wakeCageAbove = function(cage: "Pool" | "Chute", removedPosition: Vector3, now: number): ()
			StorageCageController.WakeCageAbove(CageCtx(self), cage, removedPosition, now)
		end,
		bodyPosition = function(item: Types.Item): Vector3?
			return StorageCageController.BodyPosition(item)
		end,
	}
	self._paintCtx = ctx
	return ctx
end
EconomyCtx = function(self: Manager): PotionEconomyController.Context
	if self._economyCtx then
		return self._economyCtx
	end
	local ctx: PotionEconomyController.Context = {
		data = self.data,
		items = self.items,
		shelfCounts = self.shelfCounts,
		autoShelfCounts = self.autoShelfCounts,
		altarOverflowQueue = self.altarOverflowQueue,
		bruteUpgrades = self.bruteUpgrades,
		stationVersions = self.stationVersions,
		getPaintPlayer = function(): Player?
			return if self.paint then self.paint.player else nil
		end,
		getAutoShelfCount = function(): number
			return self:AutoShelfCount()
		end,
		incrementShelfTakeSerial = function(): ()
			self.shelfTakeSerial += 1
		end,
		incrementAutoShelfTakeSerial = function(): ()
			self.autoShelfTakeSerial += 1
		end,
		onAutoPotionProduced = function(): ()
			self:RecordAltarPotionProduced()
		end,
		nextToolbarOrder = function(): number
			self.nextToolbarOrder += 1
			return self.nextToolbarOrder
		end,
		getPlayerSellBonusLevel = function(player: Player): number
			local record = self.players[player]
			return if record then record.levels.sellBonus else 1
		end,
		root = function(player: Player): BasePart?
			return self:Root(player)
		end,
		getPlayerCarryPaintedOverflowCount = function(player: Player): number
			local record = self.players[player]
			return if record then #record.carryPaintedOverflowQualities else 0
		end,
		popPlayerCarryPaintedOverflow = function(player: Player): number
			local record = self.players[player]
			return if record then PopOverflow(record.carryPaintedOverflowQualities) else 1
		end,
		pushPlayerCarryPaintedOverflowFront = function(player: Player, quality: number): ()
			local record = self.players[player]
			if record then
				PushOverflowFront(record.carryPaintedOverflowQualities, quality)
			end
		end,
		spawnCarriedPaintedBody = function(pose: CFrame, quality: number?): Types.Item?
			local item = CarryThrowController.CreateStationBody(self.runtime, self.items, "Ground", "Painted", pose, quality)
			if item then
				item.totemId = item.totemId or RuneTotemConfig.GetDefaultId()
				StorageCageController.MarkAutoPaintedAppearance(item)
				AutomationController.QueueAutoRuneSegments(AutomationCtx(self), item, AutoRunePattern.Build(item.model, item.totemId))
			end
			return item
		end,
		enqueueAltarVirtualConversion = function(quality: number, convertEnds: number): ()
			table.insert(self.altarOverflowQueue, {
				id = HttpService:GenerateGUID(false),
				quality = quality,
				convertEnds = convertEnds,
			})
		end,
		carried = function(player: Player): { Types.Item }
			return self:Carried(player)
		end,
		carryCount = function(player: Player): number
			return self:CarryCount(player)
		end,
		restack = function(player: Player): ()
			self:Restack(player)
		end,
		tell = function(player: Player, textId: GameTexts.TextId, args: { string }?): ()
			self:Tell(player, textId, args)
		end,
		changed = function(): ()
			self:Changed()
		end,
		launchToAltar = function(item: Types.Item, started: number?): ()
			self:LaunchToAltar(item, started)
		end,
		shelfCount = function(): number
			return self:ShelfCount()
		end,
		grantStack = function(player: Player, quality: number, count: number): Tool?
			return self:GrantStack(player, quality, count)
		end,
		ownedPotion = function(player: Player, quality: number): Types.Item?
			return self:OwnedPotion(player, quality)
		end,
		ownedPotions = function(player: Player): ({ Types.Item }, number)
			return self:OwnedPotions(player)
		end,
		payPotionSale = function(baseValue: number, warnIfBlocked: boolean, sellType: ("Manual" | "Auto")?): boolean
			return self:PayPotionSale(baseValue, warnIfBlocked, sellType)
		end,
		canPayPotionSale = function(baseValue: number): boolean
			return self:CanPayPotionSale(baseValue)
		end,
		isCustomerReady = function(): boolean
			return self:IsCustomerReady()
		end,
		beginCustomerTrade = function(submitterUserId: number?, fromPosition: Vector3, count: number, baseValue: number, warnIfBlocked: boolean, qualities: { number }?, qualityCounts: { [number]: number }?): boolean
			return self:BeginCustomerTrade(submitterUserId, fromPosition, count, baseValue, warnIfBlocked, qualities, qualityCounts)
		end,
		onCoinsPaid = function(player: Player, sellType: "Manual" | "Auto", amount: number): ()
			self.analyticsTracker:AccumulateCoin(player, sellType, amount)
		end,
		onManualPotionSold = function(player: Player, qualityCounts: { [number]: number }): ()
			local dayIndex = if self.horror then self.horror:GetCurrentDayIndex() else 1
			local potionCountStr = GameAnalyticsTracker.FormatPotionCountsMap(qualityCounts)
			self.analyticsTracker:RecordGuideStep(player, "GetPotion", dayIndex, { PotionCount = potionCountStr })
		end,
		onPersonalUpgraded = function(player: Player, category: string, level: number, cost: number): ()
			local dayIndex = if self.horror then self.horror:GetCurrentDayIndex() else 1
			local upgradeType: GameAnalyticsTracker.UpgradeType = if category == "weapon"
				then "Weapon"
				elseif category == "carryTool" then "Carry"
				else "Personal"
			local buyId = GameAnalyticsTracker.ResolvePersonalBuyId(category, level)
			self.analyticsTracker:RecordBuyUpgrade(player, dayIndex, upgradeType, buyId, level, cost)
		end,
		onBruteUpgraded = function(player: Player, category: string, level: number, cost: number): ()
			local dayIndex = if self.horror then self.horror:GetCurrentDayIndex() else 1
			local upgradeType: GameAnalyticsTracker.UpgradeType = if category == "weapon" then "BruteWeapon" else "BruteCarry"
			local buyId = GameAnalyticsTracker.ResolveBruteBuyId(category, level)
			self.analyticsTracker:RecordBuyUpgrade(player, dayIndex, upgradeType, buyId, level, cost)
		end,
		giveWeapon = function(player: Player, level: number, autoEquip: boolean?): ()
			self:GiveWeapon(player, level, autoEquip)
		end,
		syncPersonal = function(player: Player): ()
			local record = self.players[player]
			if record then
				self:SyncPersonal(player, record)
			end
		end,
		isFacilityUnlocked = function(facilityId: number): boolean
			return self:IsFacilityUnlocked(facilityId)
		end,
		syncBruteUpgrades = function(variant: number, weaponLevel: number, carryToolLevel: number): ()
			AutomationController.SyncBruteUpgrades(AutomationCtx(self), variant, weaponLevel, carryToolLevel)
			if self.onReconnectMilestone then
				self.onReconnectMilestone()
			end
		end,
	}
	self._economyCtx = ctx
	return ctx
end
CarryCtx = function(self: Manager): CarryThrowController.Context
	if self._carryCtx then
		return self._carryCtx
	end
	local ctx: CarryThrowController.Context = {
		runtime = self.runtime,
		items = self.items,
		pool = self.pool,
		chuteVisible = self.chuteVisible,
		autoPaintedVisible = self.autoPaintedVisible,
		autoOutputSlides = self.autoOutputSlides,
		isClosing = function(): boolean
			return self.closing
		end,
		isPlayerActive = function(player: Player): boolean
			local record = self.players and self.players[player]
			return record ~= nil and not record.closing
		end,
		isPlayerLocked = function(player: Player): boolean
			return self.horror ~= nil and (self.horror:IsPlayerWallLocked(player) or self.horror:IsPlayerDead(player))
		end,
		getPaintPlayer = function(): Player?
			return if self.paint then self.paint.player else nil
		end,
		getTableId = function(): string?
			return self.tableId
		end,
		setTableId = function(id: string?): ()
			self.tableId = id
		end,
		getPoolOverflowCount = function(): number
			return #self.poolOverflowQualities
		end,
		pushPoolOverflow = function(quality: number): ()
			PushOverflow(self.poolOverflowQualities, quality)
		end,
		getChuteOverflowCount = function(): number
			return #self.chuteOverflowQualities
		end,
		pushChuteOverflow = function(quality: number): ()
			PushOverflow(self.chuteOverflowQualities, quality)
		end,
		incrementChuteTakeSerial = function(): ()
			self.chuteTakeSerial += 1
		end,
		incrementAutoOutputTakeSerial = function(): ()
			self.autoOutputTakeSerial += 1
		end,
		hasPlayerRecord = function(player: Player): boolean
			return (self.players and self.players[player]) ~= nil
		end,
		getPlayerCarryOverflowCount = function(player: Player): number
			local record = self.players and self.players[player]
			return if record then #record.carryOverflowQualities else 0
		end,
		pushPlayerCarryOverflow = function(player: Player, quality: number): ()
			local record = self.players and self.players[player]
			if record then
				PushOverflow(record.carryOverflowQualities, quality)
			end
		end,
		popPlayerCarryOverflow = function(player: Player): number
			local record = self.players and self.players[player]
			return if record then PopOverflow(record.carryOverflowQualities) else 1
		end,
		pushPlayerCarryOverflowFront = function(player: Player, quality: number): ()
			local record = self.players and self.players[player]
			if record then
				PushOverflowFront(record.carryOverflowQualities, quality)
			end
		end,
		clearPlayerCarryOverflow = function(player: Player): ()
			local record = self.players and self.players[player]
			if record then
				table.clear(record.carryOverflowQualities)
			end
		end,
		getPlayerCarryPaintedOverflowCount = function(player: Player): number
			local record = self.players and self.players[player]
			return if record then #record.carryPaintedOverflowQualities else 0
		end,
		pushPlayerCarryPaintedOverflow = function(player: Player, quality: number): ()
			local record = self.players and self.players[player]
			if record then
				PushOverflow(record.carryPaintedOverflowQualities, quality)
			end
		end,
		popPlayerCarryPaintedOverflow = function(player: Player): number
			local record = self.players and self.players[player]
			return if record then PopOverflow(record.carryPaintedOverflowQualities) else 1
		end,
		pushPlayerCarryPaintedOverflowFront = function(player: Player, quality: number): ()
			local record = self.players and self.players[player]
			if record then
				PushOverflowFront(record.carryPaintedOverflowQualities, quality)
			end
		end,
		clearPlayerCarryPaintedOverflow = function(player: Player): ()
			local record = self.players and self.players[player]
			if record then
				table.clear(record.carryPaintedOverflowQualities)
			end
		end,
		pushAutoPaintedOverflow = function(quality: number): ()
			PushOverflow(self.autoPaintedOverflowQualities, quality)
		end,
		spawnCarriedPaintedBody = function(pose: CFrame, quality: number?): Types.Item?
			local item = CarryThrowController.CreateStationBody(self.runtime, self.items, "Ground", "Painted", pose, quality)
			if item then
				item.totemId = item.totemId or RuneTotemConfig.GetDefaultId()
				StorageCageController.MarkAutoPaintedAppearance(item)
				AutomationController.QueueAutoRuneSegments(AutomationCtx(self), item, AutoRunePattern.Build(item.model, item.totemId))
			end
			return item
		end,
		getPlayerCarryToolLevel = function(player: Player): number
			local record = self.players and self.players[player]
			return if record and record.levels then record.levels.carryTool else 1
		end,
		getPlayerLastThrow = function(player: Player): number
			local record = self.players and self.players[player]
			return if record then (record.lastThrow or 0) else 0
		end,
		setPlayerLastThrow = function(player: Player, value: number): ()
			local record = self.players and self.players[player]
			if record then
				record.lastThrow = value
			end
		end,
		getPlayerDepositQueue = function(player: Player): DepositBatch?
			local record = self.players and self.players[player]
			return if record then record.depositQueue else nil
		end,
		setPlayerDepositQueue = function(player: Player, batch: DepositBatch?): ()
			local record = self.players and self.players[player]
			if record then
				record.depositQueue = batch
			end
		end,
		root = function(player: Player): BasePart?
			return self:Root(player)
		end,
		carried = function(player: Player): { Types.Item }
			return self:Carried(player)
		end,
		carryCount = function(player: Player): number
			return self:CarryCount(player)
		end,
		takeBody = function(player: Player, item: Types.Item): boolean
			return self:TakeBody(player, item)
		end,
		held = function(player: Player): Types.Item?
			return self:Held(player)
		end,
		shoulderOccupied = function(player: Player): boolean
			return self:ShoulderOccupied(player)
		end,
		hasOtherBodies = function(player: Player, except: Types.Item): boolean
			return self:HasOtherBodies(player, except)
		end,
		restack = function(player: Player, replenish: boolean?): ()
			self:Restack(player, replenish)
		end,
		canReachItem = function(player: Player, item: Types.Item, range: number): boolean
			return self:CanReachItem(player, item, range)
		end,
		tell = function(player: Player, textId: GameTexts.TextId, args: { string }?): ()
			self:Tell(player, textId, args)
		end,
		changed = function(): ()
			self:Changed()
		end,
		endPaint = function(player: Player): ()
			self:EndPaint(player)
		end,
		isFacilityUnlocked = function(facilityId: number): boolean
			return self:IsFacilityUnlocked(facilityId)
		end,
		isAutomationLocation = function(location: string): boolean
			return AutomationController.IsAutomationLocation(location)
		end,
		poolCount = function(): number
			return self:PoolCount()
		end,
		autoPaintedCount = function(): number
			return self:AutoPaintedCount()
		end,
		peekAutoPaintedItem = function(): Types.Item?
			return self:PeekAutoPaintedItem()
		end,
		replenishPoolVisible = function(): ()
			self:ReplenishPoolVisible()
		end,
		replenishChuteVisible = function(): ()
			self:ReplenishChuteVisible()
		end,
		replenishAutoPaintedVisible = function(now: number?): ()
			self:ReplenishAutoPaintedVisible(now)
		end,
		stepAutomation = function(now: number): boolean
			return self:StepAutomation(now)
		end,
		freezeLandedInCage = function(item: Types.Item, kind: "Pool" | "Chute", position: Vector3): ()
			StorageCageController.FreezeLandedInCage(CageCtx(self), item, kind, position)
		end,
		onBodyPickedUp = function(player: Player): ()
			local dayIndex = if self.horror then self.horror:GetCurrentDayIndex() else 1
			self.analyticsTracker:RecordGuideStep(player, "PickGoodsGuide", dayIndex)
		end,
		onBodyDeposited = function(player: Player): ()
			local dayIndex = if self.horror then self.horror:GetCurrentDayIndex() else 1
			self.analyticsTracker:RecordGuideStep(player, "CageGuide", dayIndex)
		end,
		placeIntoCageKinematic = function(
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
			StorageCageController.PlaceIntoCageKinematic(CageCtx(self), item, cage, from, duration, ownerUserId, preferredWorldPos, segments, locationOverride, restoreTool)
		end,
		removeFromCageAndCollapse = function(cage: "Pool" | "Chute", itemId: string, now: number): ()
			StorageCageController.RemoveFromCageAndCollapse(CageCtx(self), cage, itemId, now)
		end,
		wakeCageAbove = function(cage: "Pool" | "Chute", removedPosition: Vector3, now: number): ()
			StorageCageController.WakeCageAbove(CageCtx(self), cage, removedPosition, now)
		end,
		collectCageOccupied = function(cage: "Pool" | "Chute"): ({ Vector3 }, { Vector3 })
			return StorageCageController.CollectCageOccupied(CageCtx(self), cage)
		end,
		bodyPosition = function(item: Types.Item): Vector3?
			return StorageCageController.BodyPosition(item)
		end,
	}
	self._carryCtx = ctx
	return ctx
end
return Manager
