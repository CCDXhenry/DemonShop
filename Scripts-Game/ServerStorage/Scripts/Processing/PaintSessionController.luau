-- 服务端画符会话控制器：负责工作台占用、批量待画尸体装配、笔迹/视觉包校验、笔刷同步与退台结算
--!strict
local HttpService = game:GetService("HttpService")
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local Shared = ReplicatedStorage.Scripts.Shared
local Config = require(Shared.GameConfig)
local GameTexts = require(Shared.GameTexts)
local Types = require(Shared.GameTypes)
local Net = require(Shared.ProcessingNet)
local Physics = require(Shared.PhysicsConfig)
local VisualRules = require(Shared.VisualRules)
local Surface = require(Shared.PaintSurface)
local BodyPose = require(Shared.PaintBodyPose)
local PaintRotation = require(Shared.PaintRotation)
local CurvedSurface = require(Shared.CurvedSurface)
local RuneTotemConfig = require(Shared.RuneTotemConfig)
local PersonalRules = require(Shared.PersonalUpgradeRules)
local BodyPlacementMarkers = require(Shared.BodyPlacementMarkers)
local Scene = require(script.Parent.Parent.Scene)
local Carry = require(script.Parent.Parent.Carry)
local Painting = require(script.Parent.Parent.Painting)
local PersonalMovement = require(script.Parent.Parent.PersonalMovement)

export type Context = {
	items: { [string]: Types.Item },
	pool: { string },
	getPaint: () -> Painting.Session?,
	setPaint: (session: Painting.Session?) -> (),
	getTableId: () -> string?,
	setTableId: (id: string?) -> (),
	getPoolOverflowCount: () -> number,
	popPoolOverflow: () -> number,
	pushPoolOverflowFront: (quality: number) -> (),
	getPlayerCarryOverflowCount: (player: Player) -> number,
	popPlayerCarryOverflow: (player: Player) -> number,
	pushPlayerCarryOverflowFront: (player: Player, quality: number) -> (),
	getPlayerRuneBatchLimit: (player: Player) -> number,
	getPlayerMoveSpeedLevel: (player: Player) -> number,
	getPlayerMovement: (player: Player) -> PersonalMovement.State?,
	root: (player: Player) -> BasePart?,
	carried: (player: Player) -> { Types.Item },
	shoulderOccupied: (player: Player) -> boolean,
	takeBody: (player: Player, item: Types.Item) -> boolean,
	restack: (player: Player) -> (),
	tell: (player: Player, textId: GameTexts.TextId, args: { string }?) -> (),
	changed: () -> (),
	beginPaint: (player: Player, item: Types.Item, arrivalStarts: number?, existingBatch: { Types.Item }?) -> boolean,
	endPaint: (player: Player, allowContinuation: boolean?) -> (),
	launchToAltar: (item: Types.Item, started: number?) -> (),
	onRunePainted: ((player: Player) -> ())?,
	replenishPoolVisible: () -> (),
	spawnPoolBody: (quality: number?) -> Types.Item?,
	createStationBody: (location: string, stage: string, pose: CFrame, quality: number?) -> Types.Item?,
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
	bodyPosition: (item: Types.Item) -> Vector3?,
}

local PaintSessionController = {}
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

local function BatchIds(session: Painting.Session): { string }
	local ids = {}
	for _, body in ipairs(session.batch or {}) do
		table.insert(ids, body.id)
	end
	return ids
end

local function SyncBatchPose(session: Painting.Session, item: Types.Item): ()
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

local function ReturnBatchBody(ctx: Context, body: Types.Item): ()
	BodyPlacementMarkers.RestoreModel(body.model)
	body.paintSlot = nil
	body.visualState = nil
	body.location, body.stage = "Pool", "Unpainted"
	body.version += 1
	if Config.Processing.Storage.KinematicCageEnabled then
		ctx.placeIntoCageKinematic(body, "Pool", ModelPivot(body.model), 0.25, 0, nil, nil, "Pool", false)
		return
	end
	table.insert(ctx.pool, body.id)
	Carry.RecoverPool(body)
end

local function TakePoolBody(ctx: Context, freshOnly: boolean, settledOnly: boolean?, assignedOnly: boolean?): Types.Item?
	if not assignedOnly then ctx.replenishPoolVisible() end
	local index = 1
	while index <= #ctx.pool do
		local item = ctx.items[ctx.pool[index]]
		if not item then
			table.remove(ctx.pool, index)
			if not assignedOnly then ctx.replenishPoolVisible() end
		elseif (not assignedOnly or item.totemId ~= nil)
			and (not settledOnly or item.poolToss == nil)
			and (not freshOnly or (item.progress == 0 and item.visualState == nil and item.stage ~= "Painted")) then
			local removedPos = ctx.bodyPosition(item)
			table.remove(ctx.pool, index)
			if Config.Processing.Storage.KinematicCageEnabled then
				ctx.removeFromCageAndCollapse("Pool", item.id, workspace:GetServerTimeNow())
			elseif removedPos then
				ctx.wakeCageAbove("Pool", removedPos, workspace:GetServerTimeNow())
			end
			if not assignedOnly then ctx.replenishPoolVisible() end
			return item
		else
			index += 1
		end
	end
	local overflow = ctx.getPoolOverflowCount()
	if not assignedOnly and overflow > 0 then
		local quality = ctx.popPoolOverflow()
		local item = ctx.spawnPoolBody(quality)
		if not item then
			ctx.pushPoolOverflowFront(quality)
		end
		return item
	end
	return nil
end

local function TakeCarriedBody(
	ctx: Context,
	player: Player,
	freshOnly: boolean,
	assignedOnly: boolean?
): (Types.Item?, boolean)
	for _, item in ctx.carried(player) do
		if item.stage ~= "Painted"
			and (not assignedOnly or item.totemId ~= nil)
			and (not freshOnly or (item.progress == 0 and item.visualState == nil))
		then
			return item, false
		end
	end
	if not assignedOnly and ctx.getPlayerCarryOverflowCount(player) > 0 then
		local quality = ctx.popPlayerCarryOverflow(player)
		local root = ctx.root(player)
		local originPose = if root then root.CFrame else Scene.TablePose()
		local body = ctx.createStationBody("Table", "Painting", originPose, quality)
		if not body then
			ctx.pushPlayerCarryOverflowFront(player, quality)
			return nil, false
		end
		return body, true
	end
	return nil, false
end

local function SetPaintArrival(body: Types.Item, from: CFrame, started: number): ()
	body.paintArrival = {
		from = from,
		target = ModelPivot(body.model),
		started = started,
		ends = started + Physics.PaintArrival.Seconds,
	}
end

local function FillPaintBatch(
	ctx: Context,
	session: Painting.Session,
	center: Types.Item,
	limit: number,
	arrivalStarts: number?,
	existingBatch: { Types.Item }?
): ()
	local batch = session.batch or {}
	session.batch = batch
	if limit <= 1 and not existingBatch then return end
	local origins: { [Types.Item]: CFrame } = {}
	local function Place(body: Types.Item): ()
		if arrivalStarts then origins[body] = if body.carrySlot then Carry.LogicalPivot(body) else ModelPivot(body.model) end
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
	else
		for _, body in ctx.carried(session.player) do
			if #batch >= limit - 1 then break end
			if body.progress == 0 and body.visualState == nil and body.stage ~= "Painted" then
				Place(body)
			end
		end
		local overflow = ctx.getPlayerCarryOverflowCount(session.player)
		if overflow > 0 then
			local root = ctx.root(session.player)
			local originPose = if root then root.CFrame else Scene.TablePose(#batch + 2)
			while #batch < limit - 1 and overflow > 0 do
				local quality = ctx.popPlayerCarryOverflow(session.player)
				local body = ctx.createStationBody("Table", "Painting", originPose, quality)
				if not body then
					ctx.pushPlayerCarryOverflowFront(session.player, quality)
					break
				end
				overflow -= 1
				Place(body)
			end
		end
	end
	while not existingBatch and #batch < limit - 1 do
		local body = TakePoolBody(ctx, true, arrivalStarts ~= nil)
		if not body then break end
		Place(body)
	end
	SyncBatchPose(session, center)
	if arrivalStarts then
		for body, from in origins do SetPaintArrival(body, from, arrivalStarts) end
	end
end

function PaintSessionController.EndPaint(ctx: Context, player: Player, allowContinuation: boolean?): ()
	local session = ctx.getPaint()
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
	local item: Types.Item? = ctx.items[session.id]
	if item and item.location == "Mutating" then item = nil end
	local altarToss: Types.AltarTossView? = nil
	local altarTossStarted: number? = nil
	if session.releaseAt then
		-- 完成批次已经发射。这里只释放玩家，避免重复发射或结算。
	elseif item and item.progress >= 1 then
		SyncBatchPose(session, item)
		item.stage = "Painted"
		if ctx.onRunePainted then
			ctx.onRunePainted(player)
		end
		local started = workspace:GetServerTimeNow()
		ctx.launchToAltar(item, started)
		local tableClearAt = if item.altarToss then item.altarToss.flightStarts else started
		local batchEnds = if item.altarToss then item.altarToss.landEnds else started
		for index, body in ipairs(session.batch or {}) do
			body.paintSlot = nil
			body.stage, body.progress = "Painted", 1
			body.paintFlipped, body.paintOrientation = item.paintFlipped, item.paintOrientation
			body.totemId, body.totemCovered, body.totemCoveredCount = item.totemId, item.totemCovered, item.totemCoveredCount
			body.visualState = item.visualState
			ctx.launchToAltar(body, started + index * Physics.AltarToss.BatchStaggerSeconds)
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
			local nextBody, fromCarryOverflow = TakeCarriedBody(ctx, player, false, assignedOnly)
			local fromPool = false
			if not nextBody then
				nextBody = TakePoolBody(ctx, false, true, assignedOnly)
				fromPool = nextBody ~= nil
			end
			if nextBody then
				if ctx.beginPaint(player, nextBody, tableClearAt) then return end
				if fromPool then
					table.insert(ctx.pool, 1, nextBody.id)
				elseif fromCarryOverflow then
					local quality = nextBody.quality or 1
					ctx.items[nextBody.id] = nil
					nextBody.model:Destroy()
					ctx.pushPlayerCarryOverflowFront(player, quality)
				end
			elseif altarToss and ctx.root(player) then
				session.releaseAt = batchEnds
				Net.FireNotify(player, {
					kind = "PaintDepart",
					session = session.token,
					id = item.id,
					started = altarTossStarted,
					altarToss = altarToss,
					altarBatchEnds = batchEnds,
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
	if not item and ctx.getTableId() == session.id then ctx.setTableId(nil) end
	if not session.releaseAt and (not item or item.progress < 1) then
		for _, body in ipairs(session.batch or {}) do
			ReturnBatchBody(ctx, body)
		end
	end
	local character = player.Character
	local hum = character and character:FindFirstChildOfClass("Humanoid")
	local root = character and character:FindFirstChild("HumanoidRootPart")
	if hum then
		local movement = ctx.getPlayerMovement(player)
		if movement then
			hum.WalkSpeed = PersonalRules.GetMoveTier(ctx.getPlayerMoveSpeedLevel(player)).walk
			if character then PersonalMovement.Publish(movement, character, hum.WalkSpeed, false) end
		end
		hum.JumpPower = session.jumpPower
		hum.JumpHeight = session.jumpHeight
	end
	if root and root:IsA("BasePart") then
		root.Anchored = false
	end
	if hum and hum.Health > 0 and #ctx.carried(player) == 0 then
		local backpack = player:FindFirstChild("Backpack")
		local weapon = PersonalRules.FindWeapon(backpack)
		if weapon then
			hum:EquipTool(weapon)
		end
	end
	player:SetAttribute("Painting", false)
	ctx.setPaint(nil)
	Net.FireNotify(player, { kind = "EndPaint", session = session.token, id = session.id, started = altarTossStarted, altarToss = altarToss })
end

function PaintSessionController.BeginPaint(
	ctx: Context,
	player: Player,
	item: Types.Item,
	arrivalStarts: number?,
	existingBatch: { Types.Item }?
): boolean
	local previous = ctx.getPaint()
	if previous and ((not arrivalStarts and not existingBatch) or previous.player ~= player) then
		ctx.tell(player, "TableInUse")
		return false
	end
	local character = player.Character
	local root = ctx.root(player)
	local hum = character and character:FindFirstChildOfClass("Humanoid")
	if not character or not root or not hum or hum.Health <= 0 then
		return false
	end
	local previousCenter = if existingBatch and previous then ctx.items[previous.id] else nil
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
				warn("No enabled rune totems configured for random selection.")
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
	local session: Painting.Session = {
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
	ctx.setPaint(session)
	item.paintOrientation = initialOrientation
	item.poseBody = nil
	item.stage, item.location = "Painting", "Table"
	item.streetSlot = false
	item.version += 1
	ctx.setTableId(item.id)
	if not previous then
		hum:UnequipTools()
		hum.WalkSpeed = 0
		local movement = ctx.getPlayerMovement(player)
		if movement then
			movement.wanted = false
			movement.lastPosition = nil
			PersonalMovement.Publish(movement, character, 0, false)
		end
		hum.JumpPower = 0
		hum.JumpHeight = 0
		root.Anchored = true
		player:SetAttribute("Painting", true)
	end
	local arrivalFrom = if arrivalStarts then (if item.carrySlot then Carry.LogicalPivot(item) else ModelPivot(item.model)) else nil
	Carry.Static(item, Scene.TablePose(), false)
	BodyPlacementMarkers.ApplyToModel(item.model, Scene.TableSlot(1))
	local frames = BodyPose.Capture(item.model)
	item.poseBody = frames
	if item.area == 0 then
		item.totalArea = Surface.Total(item.model)
		item.exteriorMeasured = false
	end
	if not item.exteriorMeasured then
		item.totalArea -= CurvedSurface.ExcludeInterior(item.model, item.covered)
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
	FillPaintBatch(ctx, session, item, ctx.getPlayerRuneBatchLimit(player), arrivalStarts, existingBatch)
	if arrivalStarts and arrivalFrom then
		SetPaintArrival(item, arrivalFrom, arrivalStarts)
	end
	ctx.restack(player)
	Painting.UpdateAssist(session, item, Scene.CameraPose(1 + #(session.batch or {})).Position)
	Net.FireNotify(player, {
		kind = "BeginPaint",
		id = item.id,
		session = session.token,
		paintBatch = BatchIds(session),
		bodyPose = frames,
		orientation = initialOrientation,
		flipped = initialFlipped,
		totemId = item.totemId,
		readyAt = session.readyAt,
		paintAssist = {
			samples = session.assistSamples,
			sweep = session.assistSweep == true,
			coveredCount = item.totemCoveredCount or 0,
		},
	})
	if previousCenter and item.progress >= 1 then
		session.finishing = true
		Net.FireNotify(player, { kind = "FinishPaint", session = session.token, id = item.id })
	end
	return true
end

function PaintSessionController.Table(ctx: Context, player: Player): boolean
	if ctx.getPaint() then
		ctx.tell(player, "TableInUse")
		return false
	end
	local stack = ctx.carried(player)
	local occupied = #stack > 0 or ctx.shoulderOccupied(player)
	local tableId = ctx.getTableId()
	if tableId then
		local item = ctx.items[tableId]
		if not item then
			return false
		end
		if item.stage == "Painted" then
			if occupied then
				ctx.tell(player, "TableIsOccupied")
				return false
			end
			if ctx.takeBody(player, item) then
				ctx.setTableId(nil)
				return true
			end
			return false
		else
			return ctx.beginPaint(player, item)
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
		if not assignedOnly then
			ctx.tell(player, "BringUnfinished")
		else
			warn("No enabled rune totems configured.")
		end
		return false
	end
	local character = player.Character
	local hum = character and character:FindFirstChildOfClass("Humanoid")
	if not hum or hum.Health <= 0 or not ctx.root(player) then return false end
	local item = chosen or TakePoolBody(ctx, false, nil, assignedOnly)
	if not item then
		if not assignedOnly then
			ctx.tell(player, "BringStunned")
		else
			warn("No enabled rune totems configured.")
		end
		return false
	end
	return ctx.beginPaint(player, item)
end

function PaintSessionController.Paint(ctx: Context, player: Player, request: Types.Request): ()
	local session = ctx.getPaint()
	if not session or session.player ~= player or request.session ~= session.token then
		return
	end
	local now = workspace:GetServerTimeNow()
	if session.readyAt and now < session.readyAt then return end
	local item = ctx.items[session.id]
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
	Net.Broadcast({
		kind = "PaintPose",
		id = item.id,
		session = session.token,
		sequence = request.sequence,
		orientation = session.orientation,
		flipped = item.paintFlipped == true,
		bodyPose = item.poseBody,
		progress = item.progress,
		totemId = item.totemId,
		started = workspace:GetServerTimeNow(),
		paintAssist = if item.totemId
			then { samples = session.assistSamples, sweep = session.assistSweep == true, coveredCount = item.totemCoveredCount or 0 }
			else nil,
	})
	if result.complete then
		session.finishing = true
		Net.FireNotify(player, { kind = "FinishPaint", session = session.token, id = item.id })
	end
end

function PaintSessionController.PaintVisual(ctx: Context, player: Player, request: Types.Request): ()
	local session = ctx.getPaint()
	if not session or session.player ~= player or request.session ~= session.token then return end
	local now = workspace:GetServerTimeNow()
	if session.releaseAt or (session.readyAt and now < session.readyAt) then return end
	local item = ctx.items[session.id]
	local sequence = request.sequence
	if not item or not sequence or not request.segments then return end
	local previous = session.visualSequence or 0
	if sequence <= previous then
		Net.FireNotify(player, { kind = "VisualDelta", id = item.id, session = session.token, sequence = previous, segments = {} })
		return
	end
	local reason: GameTexts.TextId? = nil
	if now - (session.visualWindow or 0) >= 1 then
		session.visualWindow = now
		session.visualPackets = 0
	end
	if sequence ~= previous + 1 then
		reason = "PaintOutOfSequence"
	elseif (session.visualPackets or 0) >= Config.Paint.Network.VisualPacketsPerSecond then
		reason = "PaintRateExceeded"
	end
	for _, segment in request.segments do
		local part = item.model:FindFirstChild(segment.part)
		if not part or not part:IsA("BasePart") or not part:GetAttribute("Paintable") then
			reason = "InvalidPaintPart"
			break
		end
		if part:GetAttribute("SurfaceVersion") ~= segment.surfaceVersion then
			reason = "PaintVersionMismatch"
			break
		end
	end
	local state = item.visualState or VisualRules.New()
	local accepted: { Types.VisualSegment }? = nil
	if not reason then accepted, reason = VisualRules.Apply(state, request.segments, session.token) end
	if reason or not accepted then
		Net.FireNotify(player, { kind = "VisualRejected", id = item.id, session = session.token, sequence = previous, textId = reason or "PaintRejected" })
		return
	end
	item.visualState = state
	for _, body in ipairs(session.batch or {}) do
		body.visualState = state
	end
	session.visualSequence = sequence
	session.visualPackets = (session.visualPackets or 0) + 1
	if Config.Paint.Flip.PhysicsEnabled and request.bodyPose and BodyPose.Validate(item.model, request.bodyPose) then
		item.poseBody = table.clone(request.bodyPose)
		Painting.SetPose(session, item, Scene.TablePose(), session.orientation, true)
		SyncBatchPose(session, item)
	end
	-- 操作者本地已即时渲染，只回传轻量序号确认；完整符文增量仅同步给其他旁观者。
	Net.FireNotify(player, { kind = "VisualDelta", id = item.id, session = session.token, sequence = sequence, segments = {}, visualRevision = state.revision })
	local observerNotice: Types.Notice = {
		kind = "VisualDelta",
		id = item.id,
		session = session.token,
		paintBatch = BatchIds(session),
		sequence = sequence,
		segments = accepted,
		visualRevision = state.revision,
		bodyPose = item.poseBody,
	}
	for _, other in Players:GetPlayers() do
		if other ~= player then
			Net.FireNotify(other, observerNotice)
		end
	end
end

function PaintSessionController.HandlePaintBrush(ctx: Context, player: Player, request: Types.Request, now: number): ()
	local session = ctx.getPaint()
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
	local item = ctx.items[session.id]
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
end

function PaintSessionController.HandleResetView(ctx: Context, player: Player, request: Types.Request, now: number): ()
	local session = ctx.getPaint()
	local item = session and ctx.items[session.id]
	if Config.Paint.Flip.RotationEnabled
		and session
		and item
		and session.player == player
		and request.session == session.token
		and not session.finishing
		and (not session.readyAt or now >= session.readyAt)
		and session.orientation ~= CFrame.identity then
		Painting.SetPose(session, item, Scene.TablePose(), CFrame.identity)
		SyncBatchPose(session, item)
		Net.Broadcast({ kind = "PaintPose", id = item.id, session = session.token, orientation = CFrame.identity, progress = item.progress, started = now })
	end
end

function PaintSessionController.HandleEndPaint(ctx: Context, player: Player, request: Types.Request): ()
	local session = ctx.getPaint()
	if session and not session.releaseAt and session.player == player and session.token == request.session and (request.sequence or 0) == (session.visualSequence or 0) then
		local complete = session.finishing
		ctx.endPaint(player, complete == true and request.continuePaint == true)
		ctx.changed()
	end
end

function PaintSessionController.RemoveMutatingBodyFromPaint(ctx: Context, item: Types.Item): ()
	if ctx.getTableId() == item.id then
		ctx.setTableId(nil)
	end
end

return PaintSessionController
