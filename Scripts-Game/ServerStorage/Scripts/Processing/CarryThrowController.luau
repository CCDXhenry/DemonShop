-- 服务端搬运与投掷控制器：管理玩家背负叠放/溢出配额、拾取与投掷判定、批量丢入水池/滑道及角色死亡释放
--!strict
local HttpService = game:GetService("HttpService")
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local Shared = ReplicatedStorage.Scripts.Shared
local Config = require(Shared.GameConfig)
local GameData = require(Shared.GameData)
local GameTexts = require(Shared.GameTexts)
local Types = require(Shared.GameTypes)
local Net = require(Shared.ProcessingNet)
local Physics = require(Shared.PhysicsConfig)
local Surface = require(Shared.PaintSurface)
local ThrowArc = require(Shared.ThrowArc)
local PersonalRules = require(Shared.PersonalUpgradeRules)
local ModelTemplates = require(Shared.ModelTemplates)
local BodyPlacementMarkers = require(Shared.BodyPlacementMarkers)
local Scene = require(script.Parent.Parent.Scene)
local Carry = require(script.Parent.Parent.Carry)
local NPC = require(script.Parent.Parent.NPC)
local Ragdoll = require(script.Parent.Parent.Ragdoll)
local Ground = require(script.Parent.Parent.GroundAuthority)

export type DepositBatch = {
	kind: "Pool" | "Chute",
	itemIds: { string },
	overflowRemaining: number,
	nextAt: number,
	interval: number,
}

export type Context = {
	runtime: Folder,
	items: { [string]: Types.Item },
	pool: { string },
	chuteVisible: { string },
	autoPaintedVisible: { string },
	autoOutputSlides: { [string]: { kind: "Ramp" | "Shift", startedAt: number, origin: CFrame, duration: number } },
	isClosing: () -> boolean,
	isPlayerActive: (player: Player) -> boolean,
	isPlayerLocked: ((player: Player) -> boolean)?,
	getPaintPlayer: () -> Player?,
	getTableId: () -> string?,
	setTableId: (id: string?) -> (),
	getPoolOverflowCount: () -> number,
	pushPoolOverflow: (quality: number) -> (),
	getChuteOverflowCount: () -> number,
	pushChuteOverflow: (quality: number) -> (),
	incrementChuteTakeSerial: () -> (),
	incrementAutoOutputTakeSerial: () -> (),
	hasPlayerRecord: (player: Player) -> boolean,
	getPlayerCarryOverflowCount: (player: Player) -> number,
	pushPlayerCarryOverflow: (player: Player, quality: number) -> (),
	popPlayerCarryOverflow: (player: Player) -> number,
	pushPlayerCarryOverflowFront: (player: Player, quality: number) -> (),
	clearPlayerCarryOverflow: (player: Player) -> (),
	getPlayerCarryPaintedOverflowCount: (player: Player) -> number,
	pushPlayerCarryPaintedOverflow: (player: Player, quality: number) -> (),
	popPlayerCarryPaintedOverflow: (player: Player) -> number,
	pushPlayerCarryPaintedOverflowFront: (player: Player, quality: number) -> (),
	clearPlayerCarryPaintedOverflow: (player: Player) -> (),
	pushAutoPaintedOverflow: (quality: number) -> (),
	spawnCarriedPaintedBody: (pose: CFrame, quality: number?) -> Types.Item?,
	getPlayerCarryToolLevel: (player: Player) -> number,
	getPlayerLastThrow: (player: Player) -> number,
	setPlayerLastThrow: (player: Player, value: number) -> (),
	getPlayerDepositQueue: (player: Player) -> DepositBatch?,
	setPlayerDepositQueue: (player: Player, batch: DepositBatch?) -> (),
	root: (player: Player) -> BasePart?,
	carried: (player: Player) -> { Types.Item },
	carryCount: (player: Player) -> number,
	takeBody: (player: Player, item: Types.Item) -> boolean,
	held: (player: Player) -> Types.Item?,
	shoulderOccupied: (player: Player) -> boolean,
	hasOtherBodies: (player: Player, except: Types.Item) -> boolean,
	restack: (player: Player, replenish: boolean?) -> (),
	canReachItem: (player: Player, item: Types.Item, range: number) -> boolean,
	tell: (player: Player, textId: GameTexts.TextId, args: { string }?) -> (),
	changed: () -> (),
	endPaint: (player: Player) -> (),
	isFacilityUnlocked: (facilityId: number) -> boolean,
	isAutomationLocation: (location: string) -> boolean,
	poolCount: () -> number,
	autoPaintedCount: () -> number,
	peekAutoPaintedItem: () -> Types.Item?,
	replenishPoolVisible: () -> (),
	replenishChuteVisible: () -> (),
	replenishAutoPaintedVisible: (now: number?) -> (),
	stepAutomation: (now: number) -> boolean,
	freezeLandedInCage: (item: Types.Item, kind: "Pool" | "Chute", position: Vector3) -> (),
	onBodyPickedUp: ((player: Player) -> ())?,
	onBodyDeposited: ((player: Player) -> ())?,
	placeIntoCageKinematic: (
		item: Types.Item,
		cage: "Pool" | "Chute",
		from: CFrame,
		duration: number,
		ownerUserId: number,
		preferredWorldPos: Vector3?,
		segments: { Types.TossSegment }?,
		locationOverride: string?,
		restoreTool: boolean?
	) -> (),
	removeFromCageAndCollapse: (cage: "Pool" | "Chute", itemId: string, now: number) -> (),
	wakeCageAbove: (cage: "Pool" | "Chute", removedPosition: Vector3, now: number) -> (),
	collectCageOccupied: (cage: "Pool" | "Chute") -> ({ Vector3 }, { Vector3 }),
	bodyPosition: (item: Types.Item) -> Vector3?,
}

local CarryThrowController = {}
local random = Random.new()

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

function CarryThrowController.CreateStationBody(
	runtime: Folder,
	items: { [string]: Types.Item },
	location: string,
	stage: string,
	pose: CFrame,
	quality: number?
): Types.Item?
	local bodyConfig = GameData.GetWhiteBodyById(quality)
	local template = ModelTemplates.FindCharacter(bodyConfig.model) or ModelTemplates.FindCharacter("WhiteR15-People")
	if not template then
		return nil
	end
	local model = template:Clone()
	local id = HttpService:GenerateGUID(false)
	model.Name = "WhiteNPC"
	model:SetAttribute("ItemId", id)
	model:SetAttribute("Quality", bodyConfig.id)
	model:SetAttribute("GroundPresentation", Physics.GroundRootEnabled)
	model:PivotTo(pose)
	model.Parent = runtime
	Ragdoll.Setup(model)
	local item: Types.Item = {
		id = id,
		kind = "Body",
		stage = stage,
		location = location,
		version = 1,
		model = model,
		holder = nil,
		quality = bodyConfig.id,
		hits = Config.Npc.Street.StunHits,
		hp = 0,
		maxHp = bodyConfig.maxHp,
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
	items[id] = item
	return item
end

function CarryThrowController.Carried(ctx: Context, player: Player): { Types.Item }
	local list: { Types.Item } = {}
	for _, item in ctx.items do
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

function CarryThrowController.CarryCount(ctx: Context, player: Player, overflowOverride: number?): number
	local count = if overflowOverride ~= nil then overflowOverride else (ctx.getPlayerCarryOverflowCount(player) + ctx.getPlayerCarryPaintedOverflowCount(player))
	for _, item in ctx.items do
		if item.holder == player and item.kind == "Body" then count += 1 end
	end
	return count
end

local function CarryFullNotice(carryLevel: number): GameTexts.TextId
	if carryLevel < GameData.GetMaxUpgradeLevel("carryTool") then
		return "CarryLimitUpgrade"
	end
	return "HandsFull"
end

function CarryThrowController.HasCarrySpace(ctx: Context, player: Player, count: number): boolean
	local capacity = PersonalRules.GetCarryTier(ctx.getPlayerCarryToolLevel(player)).capacity
	return count < capacity and not ctx.shoulderOccupied(player)
end

function CarryThrowController.TakeBody(ctx: Context, player: Player, item: Types.Item): boolean
	local hasRecord = ctx.hasPlayerRecord(player)
	local carryOverflowCount = ctx.getPlayerCarryOverflowCount(player) + ctx.getPlayerCarryPaintedOverflowCount(player)
	local stack = ctx.carried(player)
	local count = #stack + carryOverflowCount
	local carryLevel = ctx.getPlayerCarryToolLevel(player)
	if not CarryThrowController.HasCarrySpace(ctx, player, count) then
		ctx.tell(player, if ctx.shoulderOccupied(player) then "HandsFull" else CarryFullNotice(carryLevel))
		return false
	end
	if #stack < Config.Player.Interaction.CarryVisibleLimit then
		if not Carry.Take(item, player, #stack, carryLevel) then return false end
		ctx.restack(player)
		if ctx.onBodyPickedUp then
			ctx.onBodyPickedUp(player)
		end
		return true
	end
	-- 可见实体已达上限时，新拾取白膜直接进入对应溢出队列，不替换或重建背上已有实体。
	if not hasRecord or not ctx.root(player) then
		ctx.tell(player, "HandsFull")
		return false
	end
	local bodyQuality = item.quality or 1
	if item.stage == "Painted" then
		ctx.pushPlayerCarryPaintedOverflow(player, bodyQuality)
	else
		ctx.pushPlayerCarryOverflow(player, bodyQuality)
	end
	if not Carry.BeginPlayerOverflowPickup(item, player, carryLevel, #stack, workspace:GetServerTimeNow()) then
		Carry.Detach(item, false)
		NPC.StopMotion(item)
		ctx.items[item.id] = nil
		item.model:Destroy()
	end
	if ctx.onBodyPickedUp then
		ctx.onBodyPickedUp(player)
	end
	return true
end

function CarryThrowController.Held(ctx: Context, player: Player): Types.Item?
	local carried = ctx.carried(player)
	if carried[1] then
		return carried[1]
	end
	for _, item in ctx.items do
		if item.holder == player then
			return item
		end
	end
	return nil
end

function CarryThrowController.ShoulderOccupied(ctx: Context, player: Player): boolean
	for _, item in ctx.items do
		if item.holder == player and item.kind ~= "Body" then
			return true
		end
	end
	return false
end

function CarryThrowController.HasOtherBodies(ctx: Context, player: Player, except: Types.Item): boolean
	if ctx.getPlayerCarryOverflowCount(player) > 0 or ctx.getPlayerCarryPaintedOverflowCount(player) > 0 then return true end
	for _, item in ctx.items do
		if item ~= except and item.holder == player and item.kind == "Body" then
			return true
		end
	end
	return false
end

function CarryThrowController.Restack(ctx: Context, player: Player, replenish: boolean?): ()
	local stack = ctx.carried(player)
	local hasRecord = ctx.hasPlayerRecord(player)
	local unpaintedOverflowCount = ctx.getPlayerCarryOverflowCount(player)
	local paintedOverflowCount = ctx.getPlayerCarryPaintedOverflowCount(player)
	local carryLevel = ctx.getPlayerCarryToolLevel(player)
	local root = ctx.root(player)
	if hasRecord and root and replenish ~= false then
		while #stack < Config.Player.Interaction.CarryVisibleLimit and paintedOverflowCount > 0 do
			local quality = ctx.popPlayerCarryPaintedOverflow(player)
			local item = ctx.spawnCarriedPaintedBody(root.CFrame, quality)
			if not item then
				ctx.pushPlayerCarryPaintedOverflowFront(player, quality)
				break
			end
			if not Carry.Take(item, player, #stack, carryLevel) then
				ctx.items[item.id] = nil
				item.model:Destroy()
				ctx.pushPlayerCarryPaintedOverflowFront(player, quality)
				break
			end
			paintedOverflowCount -= 1
			table.insert(stack, 1, item)
		end
		while #stack < Config.Player.Interaction.CarryVisibleLimit and unpaintedOverflowCount > 0 do
			local quality = ctx.popPlayerCarryOverflow(player)
			local item = CarryThrowController.CreateStationBody(ctx.runtime, ctx.items, "Ground", "Unpainted", root.CFrame, quality)
			if not item then
				ctx.pushPlayerCarryOverflowFront(player, quality)
				break
			end
			if not Carry.Take(item, player, #stack, carryLevel) then
				ctx.items[item.id] = nil
				item.model:Destroy()
				ctx.pushPlayerCarryOverflowFront(player, quality)
				break
			end
			unpaintedOverflowCount -= 1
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

function CarryThrowController.CanReachItem(ctx: Context, player: Player, item: Types.Item, range: number): boolean
	local playerRoot = ctx.root(player)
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

local function HasHeldOther(ctx: Context, player: Player): boolean
	for _, item in ctx.items do
		if item.holder == player and item.kind ~= "Body" then
			return true
		end
	end
	return false
end

function CarryThrowController.PickUpItem(ctx: Context, player: Player, id: string, version: number?): boolean
	local item = ctx.items[id]
	if not item or item.version ~= version then
		return false
	end
	local isBody = item.kind == "Body"
	if item.holder then
		ctx.tell(player, "ItemUnavailable")
		return false
	end
	if (isBody and ctx.shoulderOccupied(player)) or (not isBody and HasHeldOther(ctx, player)) then
		ctx.tell(player, "HandsFull")
		return false
	end

	local location = item.location
	local queue: { string }? = nil
	if isBody and location == "Pool" then
		queue = ctx.pool
	elseif isBody and location == "Chute" then
		queue = ctx.chuteVisible
	end
	local queueIndex = if queue and not item.poolToss then table.find(queue, id) else nil
	local reachable = queueIndex ~= nil or location == "Ground" or (location == "Street" and item.hits >= Config.Npc.Street.StunHits)
	local pickupRange = Config.Player.Interaction.Range + (Config.Player.Interaction.PickupServerRangeBuffer or 0)
	if not reachable or not ctx.canReachItem(player, item, pickupRange) then
		ctx.tell(player, "ItemUnavailable")
		return false
	end
	if not isBody then return Carry.Take(item, player) end
	local removedPos = if queue and queueIndex then ctx.bodyPosition(item) else nil
	if not ctx.takeBody(player, item) then return false end
	if queue and queueIndex then
		table.remove(queue, queueIndex)
		if Config.Processing.Storage.KinematicCageEnabled and (location == "Pool" or location == "Chute") then
			ctx.removeFromCageAndCollapse(location :: ("Pool" | "Chute"), id, workspace:GetServerTimeNow())
		elseif removedPos then
			ctx.wakeCageAbove(location :: ("Pool" | "Chute"), removedPos, workspace:GetServerTimeNow())
		end
		if location == "Pool" then
			ctx.replenishPoolVisible()
		else
			ctx.incrementChuteTakeSerial()
			ctx.replenishChuteVisible()
		end
	end
	return true
end

function CarryThrowController.LaunchToAltar(ctx: Context, item: Types.Item, started: number?): ()
	local now = started or workspace:GetServerTimeNow()
	local fromTable = item.location == "Table"
	item.stage = "Converting"
	item.location = "Altar"
	item.flyEnds = nil
	item.convertEnds = nil
	item.altarHeld = false
	item.version += 1
	if ctx.getTableId() == item.id then ctx.setTableId(nil) end
	if item.kind == "Body" then
		BodyPlacementMarkers.RestoreModel(item.model)
	end
	local holder = item.holder
	local keep = holder ~= nil and ctx.hasOtherBodies(holder, item)
	Carry.BeginAltarToss(item, fromTable, now, not keep)
	if holder and keep then
		ctx.restack(holder)
	end
end

local function HasValidBatchItem(ctx: Context, player: Player, batch: DepositBatch): boolean
	for _, id in batch.itemIds do
		local item = ctx.items[id]
		if item and item.kind == "Body" and item.holder == player and item.location == "Carried" and item.stage ~= "Painted" then
			return true
		end
	end
	return false
end

local function ResolveCarryLaunchFrom(ctx: Context, player: Player, chosen: Types.Item): CFrame
	local from = if chosen.carrySlot then Carry.LogicalPivot(chosen) else ModelPivot(chosen.model)
	local root = ctx.root(player)
	if root and (from.Position - root.Position).Magnitude > 12 then
		return root.CFrame * CFrame.new(0, 1.5, 0)
	end
	return from
end

function CarryThrowController.LaunchNextDeposit(ctx: Context, player: Player, now: number): boolean
	local batch = ctx.getPlayerDepositQueue(player)
	if not batch then
		return false
	end
	if not ctx.isPlayerActive(player) or ctx.isClosing() then
		ctx.setPlayerDepositQueue(player, nil)
		return false
	end
	local chosen: Types.Item? = nil
	while #batch.itemIds > 0 do
		local id = table.remove(batch.itemIds, 1) :: string
		local candidate = ctx.items[id]
		if candidate and candidate.kind == "Body" and candidate.holder == player
			and candidate.location == "Carried" and candidate.stage ~= "Painted"
		then
			chosen = candidate
			break
		end
	end
	local launched = false
	if chosen then
		launched = true
		local hasMore = HasValidBatchItem(ctx, player, batch) or ctx.hasOtherBodies(player, chosen)
		local restore = not hasMore
		if Config.Processing.Storage.KinematicCageEnabled then
			local from = ResolveCarryLaunchFrom(ctx, player, chosen)
			local tossKind: "Pool" | "Chute" = if batch.kind == "Pool" then "Pool" else "Chute"
			local duration = if tossKind == "Chute" then Physics.PoolTossSeconds + 0.2 else Physics.PoolTossSeconds
			ctx.placeIntoCageKinematic(chosen, tossKind, from, duration, player.UserId, nil, nil, tossKind, restore)
		else
			local occupied, avoidPlayers = ctx.collectCageOccupied(batch.kind)
			if batch.kind == "Pool" then
				local target = Scene.PoolDropTarget(random, occupied, avoidPlayers)
				chosen.location = "Pool"
				chosen.stage = "Unpainted"
				chosen.version += 1
				table.insert(ctx.pool, chosen.id)
				Carry.TossIntoPool(chosen, restore, target)
				chosen.cageEnteredAt = now
			else
				local target = Scene.ChuteDropTarget(random, occupied, avoidPlayers, true)
				chosen.location = "Chute"
				chosen.stage = "Unpainted"
				chosen.streetSlot = false
				chosen.version += 1
				table.insert(ctx.chuteVisible, chosen.id)
				Carry.TossIntoChute(chosen, restore, target)
				chosen.cageEnteredAt = now
			end
		end
		if batch.kind == "Chute" then
			ctx.stepAutomation(now)
		end
		if ctx.onBodyDeposited then
			ctx.onBodyDeposited(player)
		end
	end
	if not HasValidBatchItem(ctx, player, batch) then
		ctx.setPlayerDepositQueue(player, nil)
		ctx.restack(player)
	else
		batch.nextAt = now + batch.interval
	end
	return launched
end

local function EnqueueDeposit(ctx: Context, player: Player, kind: "Pool" | "Chute"): boolean
	local stack = ctx.carried(player)
	local hasRecord = ctx.hasPlayerRecord(player)
	local existing = ctx.getPlayerDepositQueue(player)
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
	local overflow = if hasRecord then math.max(0, ctx.getPlayerCarryOverflowCount(player) - queuedOverflow) else 0
	if #depositIds == 0 and overflow == 0 then
		if #stack > 0 or ctx.getPlayerCarryPaintedOverflowCount(player) > 0 or ctx.shoulderOccupied(player) then
			ctx.tell(player, if kind == "Chute" then "ChuteUnfinishedOnly" else "StoreUnfinished")
		else
			ctx.tell(player, if kind == "Chute" then "ChuteNeedsBody" else "PoolIsEmpty")
		end
		return false
	end
	local now = workspace:GetServerTimeNow()
	if not hasRecord then
		for index, id in depositIds do
			local item = ctx.items[id]
			if item then
				local restore = index == #depositIds and #depositIds == #stack
				if Config.Processing.Storage.KinematicCageEnabled then
					local from = ResolveCarryLaunchFrom(ctx, player, item)
					local duration = if kind == "Chute" then Physics.PoolTossSeconds + 0.2 else Physics.PoolTossSeconds
					ctx.placeIntoCageKinematic(item, kind, from, duration, player.UserId, nil, nil, kind, restore)
				else
					local occupied, avoidPlayers = ctx.collectCageOccupied(kind)
					if kind == "Pool" then
						item.location = "Pool"
						item.version += 1
						table.insert(ctx.pool, item.id)
						Carry.TossIntoPool(item, restore, Scene.PoolDropTarget(random, occupied, avoidPlayers))
						item.cageEnteredAt = now
					else
						item.location = "Chute"
						item.stage = "Unpainted"
						item.streetSlot = false
						item.version += 1
						table.insert(ctx.chuteVisible, item.id)
						Carry.TossIntoChute(item, restore, Scene.ChuteDropTarget(random, occupied, avoidPlayers, true))
						item.cageEnteredAt = now
					end
				end
			end
		end
		return true
	end
	-- 批丢时溢出份额直接批量转入目标溢出队列，避免额外克隆补位进拖车造成卡顿。
	local transferredOverflow = false
	while ctx.getPlayerCarryOverflowCount(player) > 0 do
		local quality = ctx.popPlayerCarryOverflow(player)
		if kind == "Chute" then
			ctx.pushChuteOverflow(quality)
		else
			ctx.pushPoolOverflow(quality)
		end
		transferredOverflow = true
	end
	if transferredOverflow and kind == "Chute" then
		ctx.stepAutomation(now)
	end
	if transferredOverflow and ctx.onBodyDeposited then
		ctx.onBodyDeposited(player)
	end
	if #depositIds == 0 then
		if existing then
			existing.kind = kind
			existing.overflowRemaining = 0
		end
		return transferredOverflow
	end
	local intervalScale = if player:GetAttribute("Perm_PERM04") == true then Config.PermanentTuning.MagnetDepositIntervalScale else 1
	if existing then
		existing.kind = kind
		for _, id in depositIds do
			table.insert(existing.itemIds, id)
		end
		existing.overflowRemaining = 0
		local total = #existing.itemIds
		local baseInterval = math.clamp(Physics.BatchDepositMaxSeconds / math.max(1, total - 1), 0.08, Physics.BatchDepositInterval)
		existing.interval = math.clamp(baseInterval * intervalScale, 0.05, Physics.BatchDepositInterval)
		return true
	end
	local total = #depositIds
	local baseInterval = math.clamp(Physics.BatchDepositMaxSeconds / math.max(1, total - 1), 0.08, Physics.BatchDepositInterval)
	local interval = math.clamp(baseInterval * intervalScale, 0.05, Physics.BatchDepositInterval)
	ctx.setPlayerDepositQueue(player, {
		kind = kind,
		itemIds = depositIds,
		overflowRemaining = 0,
		nextAt = now,
		interval = interval,
	})
	return CarryThrowController.LaunchNextDeposit(ctx, player, now)
end

function CarryThrowController.Pool(ctx: Context, player: Player): boolean
	return EnqueueDeposit(ctx, player, "Pool")
end

function CarryThrowController.Chute(ctx: Context, player: Player): boolean
	if not ctx.isFacilityUnlocked(GameData.FacilityId.FastChute) then
		ctx.tell(player, "ChuteLocked")
		return false
	end
	return EnqueueDeposit(ctx, player, "Chute")
end

function CarryThrowController.AutoOutput(ctx: Context, player: Player): boolean
	if ctx.shoulderOccupied(player) then
		ctx.tell(player, "HandsFull")
		return false
	end
	local item = ctx.peekAutoPaintedItem()
	if not item then
		ctx.tell(player, "AutoOutputEmpty")
		return false
	end
	local carryLevel = ctx.getPlayerCarryToolLevel(player)
	local remaining = PersonalRules.GetCarryTier(carryLevel).capacity - ctx.carryCount(player)
	if remaining <= 0 then
		ctx.tell(player, CarryFullNotice(carryLevel))
		return false
	end
	local taken = 0
	local limit = math.min(remaining, ctx.autoPaintedCount())
	while item and taken < limit do
		if not ctx.takeBody(player, item) then
			break
		end
		ctx.autoOutputSlides[item.id] = nil
		table.remove(ctx.autoPaintedVisible, 1)
		taken += 1
		if taken < limit then
			item = ctx.peekAutoPaintedItem()
		end
	end
	if taken > 0 then
		ctx.incrementAutoOutputTakeSerial()
		ctx.replenishAutoPaintedVisible(workspace:GetServerTimeNow())
		return true
	end
	return false
end

function CarryThrowController.SettleThrown(ctx: Context, item: Types.Item): ()
	if item.location ~= "Thrown" then
		return
	end
	local torso = item.model:FindFirstChild("UpperTorso")
	local position = if torso and torso:IsA("BasePart") then torso.Position else ModelPivot(item.model).Position
	local inChute = Scene.ChuteLandingContains(position)
	local inPool = Scene.PoolBasinContains(position)
	local kind = ThrowArc.CanStoreThrow(
		ctx.isFacilityUnlocked(GameData.FacilityId.FastChute),
		inPool,
		inChute,
		item.stage == "Painted",
		ctx.poolCount(),
		nil
	)
	if kind == "Pool" or kind == "Chute" then
		ctx.freezeLandedInCage(item, kind :: ("Pool" | "Chute"), position)
		if kind == "Chute" then
			ctx.stepAutomation(workspace:GetServerTimeNow())
		end
		return
	end
	local cage = item.model:GetAttribute("CageContained") :: string?
	Carry.FinishGround(item, cage ~= nil and Scene.CageRetains(cage, position))
	item.magnetIgnoreUntil = workspace:GetServerTimeNow() + Config.PermanentTuning.MagnetThrowIgnoreSeconds
end

function CarryThrowController.SweepThrow(
	origin: Vector3,
	velocity: Vector3,
	ignored: { Instance },
	canEnterChute: boolean,
	model: Model,
	rotation: CFrame
): (number, Vector3, Vector3?)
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
	local duration, landing = ThrowArc.Sweep(
		origin,
		velocity,
		workspace.Gravity,
		throwConfig.PreviewStepSeconds,
		throwConfig.PreviewDurationSeconds,
		bounds,
		CastBody
	)
	return duration, landing, nil
end

function CarryThrowController.Throw(ctx: Context, player: Player, request: Types.Request): ()
	if not ctx.isPlayerActive(player) then
		return
	end
	local now = workspace:GetServerTimeNow()
	if now - ctx.getPlayerLastThrow(player) < Physics.ManualThrow.CooldownSeconds then
		return
	end
	if ctx.getPaintPlayer() == player then
		return
	end
	local root = ctx.root(player)
	local character = player.Character
	if not root or not character or character:FindFirstChildOfClass("Tool") ~= nil then
		return
	end
	local stack = ctx.carried(player)
	local top = stack[1]
	if not top or top.id ~= request.target or top.version ~= request.version then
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
	local canEnterChute = top.stage ~= "Painted" and ctx.isFacilityUnlocked(GameData.FacilityId.FastChute)
	local rotation = Ground.ThrowRotation(direction)
	local duration = Physics.ManualThrow.PreviewDurationSeconds
	local target = CFrame.new(origin) * rotation
	ctx.setPlayerLastThrow(player, now)
	Carry.BeginManualToss(top, target, velocity, duration, target, player, false, nil, nil, canEnterChute)
	ctx.restack(player)
	ctx.changed()
end

function CarryThrowController.ReleasePlayer(ctx: Context, player: Player): ()
	if ctx.hasPlayerRecord(player) then
		ctx.setPlayerDepositQueue(player, nil)
	end
	ctx.endPaint(player)
	local stack = ctx.carried(player)
	local character = player.Character
	local root = character and character:FindFirstChild("HumanoidRootPart")
	local origin = if root and root:IsA("BasePart") then root.Position else Scene.PoolPickup.Position
	local right = if root and root:IsA("BasePart") then root.CFrame.RightVector else Vector3.xAxis
	if #stack == 0 then
		local held = ctx.held(player)
		if held then
			local primary = held.model.PrimaryPart
			Carry.Drop(held, if primary then primary.Position else origin)
		end
	else
		for index, item in stack do
			local primary = item.model.PrimaryPart
			local base = if item.carrySlot then Carry.LogicalPivot(item).Position elseif primary then primary.Position else origin
			Carry.Drop(item, base + right * (index - 1) * Physics.CarryReleaseSpacing, index == #stack)
		end
	end
	if ctx.hasPlayerRecord(player) then
		-- 死亡/离场时只掉落背上可见白膜，未画符溢出退回存放池，已画符溢出退回自动画符输出队列，避免单帧集中克隆卡顿。
		while ctx.getPlayerCarryOverflowCount(player) > 0 do
			ctx.pushPoolOverflow(ctx.popPlayerCarryOverflow(player))
		end
		ctx.clearPlayerCarryOverflow(player)
		local returnedPainted = false
		while ctx.getPlayerCarryPaintedOverflowCount(player) > 0 do
			ctx.pushAutoPaintedOverflow(ctx.popPlayerCarryPaintedOverflow(player))
			returnedPainted = true
		end
		ctx.clearPlayerCarryPaintedOverflow(player)
		if returnedPainted then
			ctx.replenishAutoPaintedVisible(workspace:GetServerTimeNow())
		end
	end
	local overflowRecycleIds: { string } = {}
	for id, item in ctx.items do
		if item.location == "CarryOverflow" and item.carrySlot and item.carrySlot.holderUserId == player.UserId then
			table.insert(overflowRecycleIds, id)
		end
	end
	for _, id in overflowRecycleIds do
		local item = ctx.items[id]
		if item then
			Carry.Detach(item, false)
			ctx.items[id] = nil
			if item.model.Parent ~= nil then
				item.model:Destroy()
			end
		end
	end
	ctx.changed()
end

function CarryThrowController.StepMagnetPickup(ctx: Context, now: number): boolean
	if ctx.isClosing() then
		return false
	end
	local radius = Config.Player.Interaction.Range + Config.PermanentTuning.MagnetExtraRadiusStuds
	local maxPull = Config.PermanentTuning.MagnetMaxPullPerTick
	local changed = false
	for _, player in Players:GetPlayers() do
		if not ctx.isPlayerActive(player) or player:GetAttribute("Perm_PERM04") ~= true then
			continue
		end
		if ctx.getPaintPlayer() == player or ctx.shoulderOccupied(player) or (ctx.isPlayerLocked ~= nil and ctx.isPlayerLocked(player)) then
			continue
		end
		local playerRoot = ctx.root(player)
		if not playerRoot then
			continue
		end
		local carryCount = #ctx.carried(player) + ctx.getPlayerCarryOverflowCount(player) + ctx.getPlayerCarryPaintedOverflowCount(player)
		if not CarryThrowController.HasCarrySpace(ctx, player, carryCount) then
			continue
		end
		local candidates: { { item: Types.Item, dist: number, pos: Vector3 } } = {}
		for _, item in ctx.items do
			if item.kind ~= "Body" or item.holder ~= nil or item.poolToss ~= nil or item.altarToss ~= nil or item.stage == "Mutating" then
				continue
			end
			if item.magnetIgnoreUntil ~= nil and now < item.magnetIgnoreUntil then
				continue
			end
			local loc = item.location
			local eligible = loc == "Ground" or (loc == "Street" and item.hits >= Config.Npc.Street.StunHits)
			if not eligible then
				continue
			end
			local primary = item.model.PrimaryPart
			local torso = item.model:FindFirstChild("UpperTorso")
			local pos = if torso and torso:IsA("BasePart")
				then torso.Position
				elseif primary then primary.Position
				else nil
			if not pos then
				continue
			end
			local dist = (playerRoot.Position - pos).Magnitude
			if dist <= radius then
				table.insert(candidates, { item = item, dist = dist, pos = pos })
			end
		end
		table.sort(candidates, function(a, b): boolean
			return a.dist < b.dist
		end)
		local pulled = 0
		for _, entry in candidates do
			if pulled >= maxPull then
				break
			end
			local currentCarry = #ctx.carried(player) + ctx.getPlayerCarryOverflowCount(player) + ctx.getPlayerCarryPaintedOverflowCount(player)
			if not CarryThrowController.HasCarrySpace(ctx, player, currentCarry) then
				break
			end
			if ctx.takeBody(player, entry.item) then
				pulled += 1
				changed = true
				Net.Broadcast({
					kind = "MagnetPullVfx",
					actor = player.UserId,
					position = entry.pos,
				})
			end
		end
	end
	if changed then
		ctx.changed()
	end
	return changed
end

return CarryThrowController
