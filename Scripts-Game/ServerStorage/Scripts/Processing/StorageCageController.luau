-- 服务端存放池/滑道/自动产出笼位控制器：管理可见队列补位、溢出计数、运动学堆叠与物理休眠
--!strict
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local Shared = ReplicatedStorage.Scripts.Shared
local Config = require(Shared.GameConfig)
local Types = require(Shared.GameTypes)
local Physics = require(Shared.PhysicsConfig)
local CageStackRules = require(Shared.CageStackRules)
local AutoRunePattern = require(Shared.AutoRunePattern)
local RuneTotemConfig = require(Shared.RuneTotemConfig)
local Scene = require(script.Parent.Parent.Scene)
local NPC = require(script.Parent.Parent.NPC)
local Carry = require(script.Parent.Parent.Carry)
local Ragdoll = require(script.Parent.Parent.Ragdoll)

export type Context = {
	items: { [string]: Types.Item },
	players: { [Player]: any }?,
	pool: { string },
	poolStack: { CageStackRules.StackNode },
	chuteVisible: { string },
	chuteStack: { CageStackRules.StackNode },
	pendingCageCollide: { [string]: boolean },
	autoPaintedVisible: { string },
	autoOutputSlides: { [string]: { kind: "Ramp" | "Shift", startedAt: number, origin: CFrame, duration: number } },
	autoOverflowSlides: { { id: string, model: Model, startedAt: number, origin: CFrame, target: CFrame, duration: number } },
	getRoot: (player: Player) -> BasePart?,
	getPoolOverflowCount: () -> number,
	pushPoolOverflow: (quality: number) -> (),
	popPoolOverflow: () -> number,
	pushPoolOverflowFront: (quality: number) -> (),
	getChuteOverflowCount: () -> number,
	pushChuteOverflow: (quality: number) -> (),
	popChuteOverflow: () -> number,
	pushChuteOverflowFront: (quality: number) -> (),
	getAutoPaintedOverflowCount: () -> number,
	pushAutoPaintedOverflow: (quality: number) -> (),
	popAutoPaintedOverflow: () -> number,
	nextPoseSeed: () -> number,
	createStationBody: (location: string, stage: string, pose: CFrame, quality: number?) -> Types.Item?,
	queueAutoRuneSegments: (item: Types.Item, segments: { Types.VisualSegment }) -> (),
}

local StorageCageController = {}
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

local function CageStack(ctx: Context, cage: "Pool" | "Chute"): { CageStackRules.StackNode }
	return if cage == "Pool" then ctx.poolStack else ctx.chuteStack
end

local function PruneCageStack(ctx: Context, cage: "Pool" | "Chute"): ()
	local stack = CageStack(ctx, cage)
	for index = #stack, 1, -1 do
		local node = stack[index]
		local item = ctx.items[node.id]
		if not item or item.model.Parent == nil or (item.location ~= cage and item.location ~= "Thrown") then
			table.remove(stack, index)
		end
	end
end

local function CollectCagePlayerPositions(ctx: Context, cage: "Pool" | "Chute"): { Vector3 }
	local avoidPlayers: { Vector3 } = {}
	if not ctx.players then
		return avoidPlayers
	end
	for player in ctx.players do
		local root = ctx.getRoot(player)
		if root then
			local inside = if cage == "Pool" then Scene.PoolContains(root.Position) else Scene.ChutePileContains(root.Position)
			if inside or Scene.CageRetains(cage, root.Position) then
				table.insert(avoidPlayers, root.Position)
			end
		end
	end
	return avoidPlayers
end

local function IsPlayerOverlappingTorso(ctx: Context, torso: BasePart): boolean
	if not ctx.players then
		return false
	end
	local radiusXZ = Physics.CageStack.PlayerOverlapRadiusXZ
	local halfY = Physics.CageStack.PlayerOverlapHalfY
	local torsoFrame = torso.CFrame
	for player in ctx.players do
		local root = ctx.getRoot(player)
		if root then
			local localPos = torsoFrame:PointToObjectSpace(root.Position)
			if math.abs(localPos.X) <= radiusXZ and math.abs(localPos.Z) <= radiusXZ and math.abs(localPos.Y) <= halfY then
				return true
			end
		end
	end
	return false
end

function StorageCageController.ModelPivot(model: Model): CFrame
	return ModelPivot(model)
end

function StorageCageController.MarkAutoPaintedAppearance(item: Types.Item): ()
	item.model:SetAttribute("AutoPainted", true)
end

function StorageCageController.BodyPosition(item: Types.Item): Vector3?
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

function StorageCageController.CollectCageOccupied(ctx: Context, cage: string): ({ Vector3 }, { Vector3 })
	local occupied: { Vector3 } = {}
	for _, item in ctx.items do
		if item.kind == "Body" and item.model.Parent ~= nil then
			if item.poolToss and (item.poolToss.kind == cage or item.location == cage) then
				table.insert(occupied, item.poolToss.target.Position)
			elseif item.location == cage then
				local pos = StorageCageController.BodyPosition(item)
				if pos then
					table.insert(occupied, pos)
				end
			end
		end
	end
	local avoidPlayers: { Vector3 } = {}
	if ctx.players then
		for player in ctx.players do
			local root = ctx.getRoot(player)
			if root then
				local inside = if cage == "Pool" then Scene.PoolContains(root.Position) else Scene.ChutePileContains(root.Position)
				if inside or Scene.CageRetains(cage, root.Position) then
					table.insert(avoidPlayers, root.Position)
				end
			end
		end
	end
	return occupied, avoidPlayers
end

function StorageCageController.TryEnableCageCollide(ctx: Context, item: Types.Item, now: number): ()
	local cageState = item.cageState
	if not cageState or cageState.overflowRecycle then
		item.pendingCageCollide = nil
		ctx.pendingCageCollide[item.id] = nil
		return
	end
	if now < cageState.arriveAt then
		item.pendingCageCollide = true
		ctx.pendingCageCollide[item.id] = true
		return
	end
	local torso = item.model:FindFirstChild("UpperTorso")
	if not torso or not torso:IsA("BasePart") then
		item.pendingCageCollide = nil
		ctx.pendingCageCollide[item.id] = nil
		return
	end
	if IsPlayerOverlappingTorso(ctx, torso) then
		Ragdoll.SetCageTorsoCollide(item.model, false)
		item.pendingCageCollide = true
		ctx.pendingCageCollide[item.id] = true
		return
	end
	Ragdoll.SetCageTorsoCollide(item.model, true)
	item.pendingCageCollide = nil
	ctx.pendingCageCollide[item.id] = nil
end

function StorageCageController.PlaceIntoCageKinematic(
	ctx: Context,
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
	PruneCageStack(ctx, cage)
	local queue = if cage == "Pool" then ctx.pool else ctx.chuteVisible
	local limit = if cage == "Pool" then Config.Processing.Storage.PoolVisibleLimit else Config.Processing.Storage.ChuteVisibleLimit
	local alreadyQueued = table.find(queue, item.id) ~= nil
	local overflowRecycle = (not alreadyQueued) and (#queue >= limit)
	local stack = CageStack(ctx, cage)
	local poseSeed = ctx.nextPoseSeed()
	local avoidPlayers = CollectCagePlayerPositions(ctx, cage)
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
		StorageCageController.TryEnableCageCollide(ctx, item, workspace:GetServerTimeNow())
	else
		ctx.pendingCageCollide[item.id] = not overflowRecycle
	end
end

function StorageCageController.RemoveFromCageAndCollapse(ctx: Context, cage: "Pool" | "Chute", removedId: string, now: number): ()
	local space = CageSpace(cage)
	if not space then
		return
	end
	ctx.pendingCageCollide[removedId] = nil
	local stack = CageStack(ctx, cage)
	local updates = CageStackRules.RemoveAndCollapse(space, stack, removedId, now)
	PruneCageStack(ctx, cage)
	for _, upd in updates do
		local affected = ctx.items[upd.id]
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
			local poseSeed = if state then state.poseSeed else ctx.nextPoseSeed()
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
			ctx.pendingCageCollide[affected.id] = true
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

function StorageCageController.WakeCageAbove(ctx: Context, cage: string, removedPos: Vector3, now: number): ()
	local radiusSq = Physics.Cage.WakeRadius * Physics.Cage.WakeRadius
	local vertTol = Physics.Cage.WakeVerticalTolerance
	for _, item in ctx.items do
		if item.kind == "Body" and item.location == cage and item.poolToss == nil
			and item.model.Parent ~= nil and item.model:GetAttribute("PhysicsMode") == "CageSleep"
		then
			local pos = StorageCageController.BodyPosition(item)
			if pos then
				local dx, dz = pos.X - removedPos.X, pos.Z - removedPos.Z
				if dx * dx + dz * dz <= radiusSq and pos.Y >= removedPos.Y - vertTol then
					Carry.WakeInCage(item, cage, now)
				end
			end
		end
	end
end

function StorageCageController.StepCageSleep(_ctx: Context, item: Types.Item, cage: string, now: number): boolean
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

function StorageCageController.MarkChuteEntered(item: Types.Item, enterNow: number): ()
	item.chuteEnteredAt = enterNow
	item.chuteSettledSince = nil
	item.chuteRecoverAt = enterNow + Config.Automation.Line.ChuteDwellSeconds
end

function StorageCageController.SpawnPoolBody(ctx: Context, quality: number?): Types.Item?
	if Config.Processing.Storage.KinematicCageEnabled then
		local space = CageSpace("Pool")
		local item = ctx.createStationBody("Pool", "Unpainted", Scene.PoolPose(#ctx.pool + 1), quality)
		if item and space then
			local seed = ctx.nextPoseSeed()
			local node, slot = CageStackRules.PlaceNode(space, ctx.poolStack, item.id, seed, nil, CollectCagePlayerPositions(ctx, "Pool"))
			table.insert(ctx.poolStack, node)
			local floorTopY = space.floorFrame.Position.Y + space.floorSize.Y * 0.5
			Carry.BeginKinematicCageToss(item, "Pool", slot, slot, 0, 0, seed, false, nil, "Pool", false, floorTopY)
			StorageCageController.TryEnableCageCollide(ctx, item, workspace:GetServerTimeNow())
		elseif item then
			Carry.RecoverPool(item)
		end
		return item
	end
	local item = ctx.createStationBody("Pool", "Unpainted", Scene.PoolPose(#ctx.pool + 1), quality)
	if item then
		Carry.RecoverPool(item)
	end
	return item
end

function StorageCageController.ReplenishPoolVisible(ctx: Context, maxPerStep: number?): boolean
	local maxVisible = if Config.Processing.Storage.KinematicCageEnabled then Config.Processing.Storage.PoolVisibleLimit else math.huge
	local spawned = 0
	local limit = maxPerStep or math.huge
	while spawned < limit and ctx.getPoolOverflowCount() > 0 and #ctx.pool < maxVisible do
		local quality = ctx.popPoolOverflow()
		local item = StorageCageController.SpawnPoolBody(ctx, quality)
		if not item then
			ctx.pushPoolOverflowFront(quality)
			break
		end
		table.insert(ctx.pool, item.id)
		spawned += 1
	end
	return spawned > 0
end

function StorageCageController.ReleaseChuteBody(ctx: Context, item: Types.Item, pose: CFrame, restoreTool: boolean?): ()
	if Config.Processing.Storage.KinematicCageEnabled then
		local from = ModelPivot(item.model)
		StorageCageController.PlaceIntoCageKinematic(ctx, item, "Chute", from, Physics.PoolTossSeconds, 0, nil, nil, "Chute", restoreTool)
		return
	end
	local pile = {}
	for _, id in ctx.chuteVisible do
		local other = ctx.items[id]
		if other and other ~= item and other.model.Parent and other.model.PrimaryPart
			and Scene.ChutePileContains(other.model.PrimaryPart.Position)
		then
			table.insert(pile, other.model)
		end
	end
	Carry.ReleaseIntoChute(item, pose, pile, restoreTool)
	StorageCageController.MarkChuteEntered(item, workspace:GetServerTimeNow())
end

function StorageCageController.SpawnChuteBody(ctx: Context, quality: number?): Types.Item?
	local pose = Scene.ChuteDropPose(random)
	local item = ctx.createStationBody("Chute", "Unpainted", pose, quality)
	if item then
		if Config.Processing.Storage.KinematicCageEnabled then
			local space = CageSpace("Chute")
			if space then
				local seed = ctx.nextPoseSeed()
				local node, slot = CageStackRules.PlaceNode(space, ctx.chuteStack, item.id, seed, nil, CollectCagePlayerPositions(ctx, "Chute"))
				table.insert(ctx.chuteStack, node)
				local floorTopY = space.floorFrame.Position.Y + space.floorSize.Y * 0.5
				Carry.BeginKinematicCageToss(item, "Chute", slot, slot, 0, 0, seed, false, nil, "Chute", false, floorTopY)
				StorageCageController.TryEnableCageCollide(ctx, item, workspace:GetServerTimeNow())
				return item
			end
		end
		StorageCageController.ReleaseChuteBody(ctx, item, pose, false)
	end
	return item
end

function StorageCageController.SpawnAutoPaintedBody(ctx: Context, quality: number?): Types.Item?
	local pose = Scene.AutoOutputPose(#ctx.autoPaintedVisible + 1)
	local item = ctx.createStationBody("AutoOutput", "Painted", pose, quality)
	if item then
		item.totemId = item.totemId or RuneTotemConfig.GetDefaultId()
		StorageCageController.MarkAutoPaintedAppearance(item)
		Carry.Static(item, pose, false)
		ctx.queueAutoRuneSegments(item, AutoRunePattern.Build(item.model, item.totemId))
	end
	return item
end

function StorageCageController.ReplenishChuteVisible(ctx: Context, maxPerStep: number?): boolean
	for index = #ctx.chuteVisible, 1, -1 do
		if ctx.items[ctx.chuteVisible[index]] == nil then
			table.remove(ctx.chuteVisible, index)
		end
	end
	local maxVisible = if Config.Processing.Storage.KinematicCageEnabled then Config.Processing.Storage.ChuteVisibleLimit else math.huge
	local spawned = 0
	local limit = maxPerStep or math.huge
	while spawned < limit and ctx.getChuteOverflowCount() > 0 and #ctx.chuteVisible < maxVisible do
		local quality = ctx.popChuteOverflow()
		local item = StorageCageController.SpawnChuteBody(ctx, quality)
		if not item then
			ctx.pushChuteOverflowFront(quality)
			break
		end
		table.insert(ctx.chuteVisible, item.id)
		spawned += 1
	end
	return spawned > 0
end

function StorageCageController.TakeAutoPaintedOverflow(ctx: Context): number
	-- 溢出滑行动画对应最新入队的份额。份额提前被取用时同步移除它的展示实体。
	if ctx.getAutoPaintedOverflowCount() <= #ctx.autoOverflowSlides then
		local slide = table.remove(ctx.autoOverflowSlides, 1)
		if slide then
			ctx.items[slide.id] = nil
			slide.model:Destroy()
		end
	end
	return ctx.popAutoPaintedOverflow()
end

function StorageCageController.ReplenishAutoPaintedVisible(ctx: Context, now: number?): ()
	for index = #ctx.autoPaintedVisible, 1, -1 do
		if ctx.items[ctx.autoPaintedVisible[index]] == nil then
			table.remove(ctx.autoPaintedVisible, index)
		end
	end
	while #ctx.autoPaintedVisible < Config.Automation.Line.QueueVisibleLimit and ctx.getAutoPaintedOverflowCount() > 0 do
		local quality = StorageCageController.TakeAutoPaintedOverflow(ctx)
		local item = StorageCageController.SpawnAutoPaintedBody(ctx, quality)
		if not item then
			ctx.pushAutoPaintedOverflow(quality)
			break
		end
		table.insert(ctx.autoPaintedVisible, item.id)
	end
	for index, id in ctx.autoPaintedVisible do
		local item = ctx.items[id]
		if item then
			local target = Scene.AutoOutputPose(index)
			local slide = ctx.autoOutputSlides[id]
			if slide and slide.kind == "Ramp" then
				continue
			end
			local model = item.model
			local currentPivot = ModelPivot(model)
			if (currentPivot.Position - target.Position).Magnitude > 0.05 then
				if now ~= nil then
					ctx.autoOutputSlides[id] = {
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
				ctx.autoOutputSlides[id] = nil
			end
		end
	end
end

function StorageCageController.PeekChuteItem(ctx: Context): Types.Item?
	while #ctx.chuteVisible > 0 and ctx.items[ctx.chuteVisible[1]] == nil do
		table.remove(ctx.chuteVisible, 1)
	end
	if #ctx.chuteVisible == 0 and ctx.getChuteOverflowCount() > 0 then
		StorageCageController.ReplenishChuteVisible(ctx)
	end
	local id = ctx.chuteVisible[1]
	return if id then ctx.items[id] else nil
end

function StorageCageController.PushChuteItem(ctx: Context, item: Types.Item, restoreTool: boolean?, landing: CFrame?): ()
	if Config.Processing.Storage.KinematicCageEnabled then
		local from = if landing then landing else ModelPivot(item.model)
		local preferred = if landing then landing.Position else nil
		StorageCageController.PlaceIntoCageKinematic(ctx, item, "Chute", from, Physics.PoolTossSeconds + 0.15, 0, preferred, nil, "Chute", restoreTool)
		return
	end
	StorageCageController.ReleaseChuteBody(ctx, item, Scene.ChuteDropPose(random, landing), restoreTool)
	item.location = "Chute"
	item.stage = "Unpainted"
	item.streetSlot = false
	item.version += 1
	table.insert(ctx.chuteVisible, item.id)
end

function StorageCageController.PeekAutoPaintedItem(ctx: Context): Types.Item?
	while #ctx.autoPaintedVisible > 0 and ctx.items[ctx.autoPaintedVisible[1]] == nil do
		table.remove(ctx.autoPaintedVisible, 1)
	end
	if #ctx.autoPaintedVisible == 0 and ctx.getAutoPaintedOverflowCount() > 0 then
		StorageCageController.ReplenishAutoPaintedVisible(ctx)
	end
	local id = ctx.autoPaintedVisible[1]
	return if id then ctx.items[id] else nil
end

function StorageCageController.PushAutoPaintedItem(ctx: Context, item: Types.Item, now: number?, animateFromBed: boolean?): ()
	if #ctx.autoPaintedVisible < Config.Automation.Line.QueueVisibleLimit then
		local slotIndex = #ctx.autoPaintedVisible + 1
		local targetPose = Scene.AutoOutputPose(slotIndex)
		item.location = "AutoOutput"
		item.stage = "Painted"
		item.progress = 1
		item.streetSlot = false
		item.version += 1
		StorageCageController.MarkAutoPaintedAppearance(item)
		if animateFromBed then
			local origin = ModelPivot(item.model)
			Carry.Static(item, origin, false)
			ctx.autoOutputSlides[item.id] = {
				kind = "Ramp",
				startedAt = now or workspace:GetServerTimeNow(),
				origin = origin,
				duration = Config.Automation.Line.RampToOutputSeconds,
			}
		else
			ctx.autoOutputSlides[item.id] = nil
			Carry.Static(item, targetPose, false)
		end
		table.insert(ctx.autoPaintedVisible, item.id)
	else
		local origin = if animateFromBed and item.model.Parent ~= nil then ModelPivot(item.model) else nil
		ctx.autoOutputSlides[item.id] = nil
		ctx.pushAutoPaintedOverflow(item.quality or 1)
		if animateFromBed and origin and item.model.Parent ~= nil then
			item.location = "AutoOverflow"
			item.stage = "Painted"
			item.progress = 1
			item.streetSlot = false
			item.version += 1
			StorageCageController.MarkAutoPaintedAppearance(item)
			Carry.Static(item, origin, false)
			table.insert(ctx.autoOverflowSlides, {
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
			ctx.items[item.id] = nil
			item.model:Destroy()
		end
	end
end

function StorageCageController.FreezeLandedInCage(ctx: Context, item: Types.Item, cage: "Pool" | "Chute", position: Vector3): boolean
	if Config.Processing.Storage.KinematicCageEnabled then
		local space = CageSpace(cage)
		if space then
			PruneCageStack(ctx, cage)
			local queue = if cage == "Pool" then ctx.pool else ctx.chuteVisible
			local limit = if cage == "Pool" then Config.Processing.Storage.PoolVisibleLimit else Config.Processing.Storage.ChuteVisibleLimit
			local alreadyQueued = table.find(queue, item.id) ~= nil
			local overflowRecycle = (not alreadyQueued) and (#queue >= limit)
			local poseSeed = ctx.nextPoseSeed()
			local floorTopY = space.floorFrame.Position.Y + space.floorSize.Y * 0.5
			if not overflowRecycle then
				local stack = CageStack(ctx, cage)
				CageStackRules.RegisterLandedNode(space, stack, item.id, poseSeed, position, ModelPivot(item.model))
				if not alreadyQueued then
					table.insert(queue, item.id)
				end
			end
			Carry.FreezeManualCageBody(item, cage, poseSeed, floorTopY, overflowRecycle)
			local now = workspace:GetServerTimeNow()
			if not overflowRecycle then
				StorageCageController.TryEnableCageCollide(ctx, item, now)
			end
			if cage == "Chute" then
				StorageCageController.MarkChuteEntered(item, now)
			end
			return true
		end
	end
	if cage == "Pool" then
		table.insert(ctx.pool, item.id)
		Carry.FinishPool(item)
	else
		table.insert(ctx.chuteVisible, item.id)
		Carry.FinishChute(item)
		StorageCageController.MarkChuteEntered(item, workspace:GetServerTimeNow())
	end
	return true
end

function StorageCageController.StepKinematicCages(ctx: Context, now: number): boolean
	if not Config.Processing.Storage.KinematicCageEnabled then
		return false
	end
	local changed = false
	local recycleIds: { string } = {}
	for id, item in ctx.items do
		local cageState = item.cageState
		if cageState and cageState.overflowRecycle and cageState.recycleAt and now >= cageState.recycleAt then
			table.insert(recycleIds, id)
		end
	end
	for _, id in recycleIds do
		local item = ctx.items[id]
		if item and item.cageState then
			local cage = item.cageState.cage
			local quality = item.quality or 1
			ctx.pendingCageCollide[id] = nil
			ctx.items[id] = nil
			if item.model.Parent then
				item.model:Destroy()
			end
			if cage == "Pool" then
				ctx.pushPoolOverflow(quality)
			else
				ctx.pushChuteOverflow(quality)
			end
			changed = true
		end
	end
	local pendingIds: { string } = {}
	for id in ctx.pendingCageCollide do
		table.insert(pendingIds, id)
	end
	for _, id in pendingIds do
		local item = ctx.items[id]
		if not item or item.model.Parent == nil or not item.cageState then
			ctx.pendingCageCollide[id] = nil
		else
			StorageCageController.TryEnableCageCollide(ctx, item, now)
		end
	end
	return changed
end

function StorageCageController.StepCageBody(
	ctx: Context,
	item: Types.Item,
	torso: Instance?,
	bodyPos: Vector3?,
	canEnterChute: boolean,
	now: number
): (boolean, boolean)
	if not bodyPos then
		return false, false
	end
	if item.kind == "Body" and item.location == "Pool" and item.poolToss == nil then
		if item.model:GetAttribute("PhysicsMode") == "CageStatic" then
			-- 运动学静态池内白膜不再执行物理越界回拉与睡眠检测
		elseif not Scene.PoolContains(bodyPos) then
			local occupied, avoidPlayers = StorageCageController.CollectCageOccupied(ctx, "Pool")
			Carry.RecoverInCage(item, "Pool", Scene.PoolDropTarget(random, occupied, avoidPlayers), now)
			return true, true
		elseif item.model:GetAttribute("PhysicsMode") == "Loose" then
			StorageCageController.StepCageSleep(ctx, item, "Pool", now)
		end
		return true, false
	elseif item.kind == "Body" and item.location == "Chute" and item.poolToss == nil then
		if item.model:GetAttribute("PhysicsMode") == "CageStatic" then
			-- 运动学静态落料区白膜不再执行物理越界回拉与睡眠检测
		elseif not Scene.ChutePileContains(bodyPos) then
			local occupied, avoidPlayers = StorageCageController.CollectCageOccupied(ctx, "Chute")
			Carry.RecoverInCage(item, "Chute", Scene.ChuteDropTarget(random, occupied, avoidPlayers, false), now)
			return true, true
		elseif item.model:GetAttribute("PhysicsMode") == "Loose" then
			StorageCageController.StepCageSleep(ctx, item, "Chute", now)
		end
		return true, false
	elseif item.kind == "Body" and item.location == "Ground" and item.stage ~= "Painted"
		and item.holder == nil and item.poolToss == nil
		and (item.fall == nil or now >= item.fall.started + Physics.Presentation.Fall.PhysicsSeconds)
		and torso and torso:IsA("BasePart")
	then
		if PartSpeed(torso) <= Physics.ManualThrow.PoolSettleSpeed then
			if Scene.PoolBasinContains(bodyPos) then
				if Config.Processing.Storage.KinematicCageEnabled then
					StorageCageController.PlaceIntoCageKinematic(ctx, item, "Pool", ModelPivot(item.model), 0, 0, bodyPos, nil, "Pool", false)
				else
					if not table.find(ctx.pool, item.id) then
						table.insert(ctx.pool, item.id)
					end
					Carry.FinishPool(item)
				end
				return true, true
			elseif canEnterChute and Scene.ChuteLandingContains(bodyPos) then
				if Config.Processing.Storage.KinematicCageEnabled then
					StorageCageController.PlaceIntoCageKinematic(ctx, item, "Chute", ModelPivot(item.model), 0, 0, bodyPos, nil, "Chute", false)
				else
					if not table.find(ctx.chuteVisible, item.id) then
						table.insert(ctx.chuteVisible, item.id)
					end
					Carry.FinishChute(item)
					StorageCageController.MarkChuteEntered(item, now)
				end
				return true, true
			end
		end
		return true, false
	end
	return false, false
end

return StorageCageController
