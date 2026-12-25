-- 权威画符服务：会话序号、可见表面校验、正面图腾位图覆盖与可见区域收尾判定
--!strict
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local Shared = ReplicatedStorage.Scripts.Shared
local Config = require(Shared.GameConfig)
local ProfileRules = require(Shared.PlayerProfileRules)
local PersonalRules = require(Shared.PersonalUpgradeRules)
local Types = require(Shared.GameTypes)
local Surface = require(Shared.PaintSurface)
local Curve = require(Shared.CurvedSurface)
local Rotation = require(Shared.PaintRotation)
local BodyPose = require(Shared.PaintBodyPose)
local TotemConfig = require(Shared.RuneTotemConfig)
local MaskData = require(Shared.RuneTotemMaskData)

local Painting = {}
type VisibleGoal = {
	model: Model, source: MaskData.TotemMask, mask: MaskData.TotemMask,
	hidden: { number }, origin: Vector3,
}
export type Session = {
	batch: { Types.Item }?,
	player: Player, id: string, token: string, last: number, sequence: number,
	orientation: CFrame, jumpPower: number, jumpHeight: number,
	geometry: Rotation.Geometry?,
	bodyMesh: Curve.BodyMesh?, bodyMeshModel: Model?,
	visibleGoal: VisibleGoal?,
	visualSequence: number?, visualWindow: number?, visualPackets: number?, finishing: boolean?,
	coverageWindow: number?, coveragePackets: number?,
	readyAt: number?, releaseAt: number?,
	lastBrushBroadcast: number?,
	lastBrushVisible: boolean?,
	assistSamples: { Types.Sample }?, assistCount: number?, assistSweep: boolean?,
}
export type Result = { stroke: Types.Stroke?, complete: boolean }
local CoveragePacketsPerSecond = 30
local AssistProbeOffsets = {
	{ 0, 0 },
	{ 0, -0.08 },
	{ 0, 0.08 },
	{ -0.08, 0 },
	{ 0.08, 0 },
	{ 0, -0.14 },
	{ 0, 0.14 },
	{ -0.14, 0 },
	{ 0.14, 0 },
	{ -0.10, -0.10 },
	{ 0.10, -0.10 },
	{ -0.10, 0.10 },
	{ 0.10, 0.10 },
}

local function GetSessionBrushRadius(session: Session): number
	local player = session.player
	if typeof(player) == "Instance" or (type(player) == "table" and type((player :: any).GetAttribute) == "function") then
		local skinId = (player :: any):GetAttribute("Perm_BrushSkin")
		local rawLevel = (player :: any):GetAttribute("Upgrade_runeRange")
		local level = if typeof(rawLevel) == "number" then rawLevel else 1
		local rangeMult = PersonalRules.GetRuneRangeMultiplier(level)
		return ProfileRules.ComputePaintRadius(skinId, rangeMult)
	end
	return Config.Paint.Brush.Radius
end

local function CellRestCenter(mask: MaskData.TotemMask, cell: number): (number, number)
	local x = mask.minX + ((cell % mask.gridSize + 0.5) / mask.gridSize) * (mask.maxX - mask.minX)
	local y = mask.maxY - ((math.floor(cell / mask.gridSize) + 0.5) / mask.gridSize) * (mask.maxY - mask.minY)
	return x, y
end

local function IsAssistSpaced(selected: { Vector2 }, center: Vector2, brushRadius: number?): boolean
	local minSpacing = (brushRadius or Config.Paint.Brush.Radius) * 1.5
	for _, used in selected do
		if (used - center).Magnitude < minSpacing then
			return false
		end
	end
	return true
end

local function IsValidFrontHit(model: Model, hit: Types.Sample?, side: number): (BasePart?, Types.Sample?)
	if not hit then
		return nil, nil
	end
	local hitPart = model:FindFirstChild(hit.part)
	if not hitPart or not hitPart:IsA("BasePart") or not Curve.IsPart(hitPart) or not Curve.Valid(hitPart, hit) then
		return nil, nil
	end
	local tri = hit.triangle and Curve.Geometry(hitPart).triangles[hit.triangle]
	if not tri or not tri.allowed or Curve.FlatSideDot(tri.normal, side) < Curve.FlatCoverageMinDot then
		return nil, nil
	end
	return hitPart, hit
end

-- 固定镜头下，缩放后的大腿等可能完全挡住另一部位的符文格。
-- 只从完成目标和提示中剔除经射线证实被遮挡的格，不写入笔迹或修改共享遮罩。
local function VisibleProgressGoal(session: Session, item: Types.Item, origin: Vector3, source: MaskData.TotemMask, threshold: number): (MaskData.TotemMask, number)
	local count = item.totemCoveredCount or 0
	local covered = item.totemCovered
	if not covered or Config.Paint.Flip.RotationEnabled or Config.Paint.Flip.PhysicsEnabled
		or count < math.ceil(source.totalCells * threshold) * Config.Paint.Brush.AssistProgress then
		return source, count
	end
	local model = item.model
	local goal = session.visibleGoal
	if not goal or goal.model ~= model or goal.source ~= source or (goal.origin - origin).Magnitude > 0.01 then
		local mesh = Curve.BodyMesh(model)
		local front = if Curve.FlatSide(model, false) == 1 then 1 else -1
		local mask = table.clone(source)
		mask.partCells = {}
		local hidden: { number } = {}
		for _, entry in source.partCells do
			local part = model:FindFirstChild(entry.id)
			if not part or not part:IsA("BasePart") or not Curve.IsPart(part) then
				table.insert(mask.partCells, entry)
				continue
			end
			local offset = Curve.ToModelRest(part.Name, Vector3.zero)
			local scale = Curve.RestScale(part)
			local cells: { number } = {}
			for _, cell in entry.cells do
				local x, y = CellRestCenter(source, cell)
				local start = Vector3.new((x - offset.X) / scale.X, (y - offset.Y) / scale.Y, front * part.Size.Z)
				local contact = Curve.Intersect(part, start, -front * Vector3.zAxis, part.Size.Z * 2)
				if contact then
					local ray = part.CFrame:PointToWorldSpace(Curve.Point(part, contact)) - origin
					if ray.Magnitude > 0.015 then
						local hit = Curve.FirstHit(mesh, origin, ray.Unit, ray.Magnitude - 0.015)
						if hit and hit.part ~= entry.id then
							table.insert(hidden, cell)
							continue
						end
					end
				end
				table.insert(cells, cell)
			end
			table.insert(mask.partCells, { id = entry.id, count = #cells, cells = cells })
		end
		mask.totalCells = source.totalCells - #hidden
		goal = { model = model, source = source, mask = mask, hidden = hidden, origin = origin }
		session.visibleGoal = goal
	end
	local resolved = assert(goal)
	for _, cell in resolved.hidden do
		if covered[cell] then count -= 1 end
	end
	return resolved.mask, count
end

function Painting.UpdateAssist(session: Session, item: Types.Item, origin: Vector3): ()
	local covered, count, totemId = item.totemCovered, item.totemCoveredCount, item.totemId
	if Config.Paint.Flip.RotationEnabled or not covered or not count or not totemId or item.progress >= 1 then
		session.assistSamples, session.assistCount, session.assistSweep = nil, nil, nil
		return
	end
	local cfg = TotemConfig.Get(totemId)
	local mask, visibleCount = VisibleProgressGoal(session, item, origin, MaskData.Get(totemId), cfg.completeThreshold)
	local target = math.max(1, math.ceil(mask.totalCells * cfg.completeThreshold))
	if count < target * Config.Paint.Brush.AssistProgress then
		session.assistSamples, session.assistCount, session.assistSweep = nil, nil, nil
		return
	end
	if count == session.assistCount and session.assistSamples and #session.assistSamples > 0 then
		return
	end
	local samples: { Types.Sample } = {}
	session.assistSamples, session.assistCount, session.assistSweep = samples, count, false
	local mesh = if session.bodyMesh and (session.bodyMeshModel == nil or session.bodyMeshModel == item.model)
		then session.bodyMesh
		else Curve.BodyMesh(item.model)
	local side = Curve.FlatSide(item.model, false)
	local front = if side == 1 then 1 else -1
	local ranked: { { id: string, ratio: number, cells: { number } } } = {}
	for _, entry in mask.partCells do
		if entry.count <= 0 then continue end
		local hits = 0
		for _, cell in entry.cells do
			if covered[cell] then hits += 1 end
		end
		-- 达到总覆盖后，提示只选还会阻挡完成的部位，门槛与 ArePartsCovered 对齐。
		if visibleCount < target or hits < math.max(1, math.ceil(entry.count * cfg.partMinCoverage)) then
			table.insert(ranked, { id = entry.id, ratio = hits / entry.count, cells = entry.cells })
		end
	end
	table.sort(ranked, function(a, b) return a.ratio < b.ratio end)

	local brushRadius = GetSessionBrushRadius(session)
	-- Tier 1：优先从阻挡部位自身正面无遮挡的未覆盖格选点，保持原有提示定位。
	for _, entry in ranked do
		local part = item.model:FindFirstChild(entry.id)
		if not part or not part:IsA("BasePart") or not Curve.IsPart(part) then continue end
		local offset = Curve.ToModelRest(part.Name, Vector3.zero)
		local scale = Curve.RestScale(part)
		local radius = part.Size.Z
		local geometry = Curve.Geometry(part)
		local selected: { Vector2 } = {}
		for _, cell in entry.cells do
			if covered[cell] then continue end
			local x, y = CellRestCenter(mask, cell)
			local center = Vector2.new(x, y)
			if not IsAssistSpaced(selected, center, brushRadius) then continue end
			local start = Vector3.new((x - offset.X) / scale.X, (y - offset.Y) / scale.Y, front * radius)
			local sample = Curve.Intersect(part, start, -front * Vector3.zAxis, radius * 2)
			local triangle = sample and sample.triangle and geometry.triangles[sample.triangle]
			if not sample or not triangle or Curve.FlatSideDot(triangle.normal, side) < Curve.FlatCoverageMinDot then continue end
			local point = part.CFrame:PointToWorldSpace(Curve.Point(part, sample))
			local direction = point - origin
			if direction.Magnitude < 0.001 then continue end
			local hit, depth = Curve.FirstHit(mesh, origin, direction.Unit, direction.Magnitude + 0.015)
			if hit and hit.part == part.Name and math.abs(depth - direction.Magnitude) <= 0.015 then
				table.insert(samples, sample)
				table.insert(selected, center)
				if #samples >= 4 then return end
			end
		end
	end
	if #samples > 0 then return end

	-- Tier 2/3：仅剩被前景肢体遮挡或边缘超出包围盒的格时，在笔刷半径内多探针查找可落笔覆盖该格的可见正面落点。
	local brushRadiusSq = brushRadius ^ 2
	for _, entry in ranked do
		local part = item.model:FindFirstChild(entry.id)
		if not part or not part:IsA("BasePart") or not Curve.IsPart(part) then continue end
		local offset = Curve.ToModelRest(part.Name, Vector3.zero)
		local scale = Curve.RestScale(part)
		local radius = part.Size.Z
		local selected: { Vector2 } = {}
		for _, cell in entry.cells do
			if covered[cell] then continue end
			local x, y = CellRestCenter(mask, cell)
			local center = Vector2.new(x, y)
			if not IsAssistSpaced(selected, center, brushRadius) then continue end
			for _, probe in AssistProbeOffsets do
				local px, py = x + probe[1] * scale.X, y + probe[2] * scale.Y
				local localStart = Vector3.new((px - offset.X) / scale.X, (py - offset.Y) / scale.Y, front * radius)
				local localSample = Curve.Intersect(part, localStart, -front * Vector3.zAxis, radius * 2)
				local worldTarget = if localSample
					then part.CFrame:PointToWorldSpace(Curve.Point(part, localSample))
					else part.CFrame:PointToWorldSpace(Vector3.new((px - offset.X) / scale.X, (py - offset.Y) / scale.Y, front * radius * 0.5))
				local direction = worldTarget - origin
				if direction.Magnitude < 0.001 then continue end
				local hit = Curve.FirstHit(mesh, origin, direction.Unit, direction.Magnitude + radius * 2)
				local hitPart, validHit = IsValidFrontHit(item.model, hit, side)
				if hitPart and validHit and hitPart == part then
					local hitRest = Curve.PaintRestPoint(hitPart, Curve.Point(hitPart, validHit))
					local hitScale = Curve.RestScale(hitPart)
					local dx, dy = (hitRest.X - x) / hitScale.X, (hitRest.Y - y) / hitScale.Y
					if dx * dx + dy * dy <= brushRadiusSq then
						table.insert(samples, validHit)
						table.insert(selected, center)
						if #samples >= 4 then return end
						break
					end
				end
			end
		end
	end
	if #samples > 0 then return end

	-- Tier 4：极端几何下仍无直接覆盖格点时，从距离首个未覆盖格最近的可见正面点兜底引导，绝不输出空提示。
	for _, entry in ranked do
		local part = item.model:FindFirstChild(entry.id)
		if not part or not part:IsA("BasePart") or not Curve.IsPart(part) then continue end
		local offset = Curve.ToModelRest(part.Name, Vector3.zero)
		local scale = Curve.RestScale(part)
		local radius = part.Size.Z
		local anchorX, anchorY = offset.X, offset.Y
		for _, cell in entry.cells do
			if not covered[cell] then
				anchorX, anchorY = CellRestCenter(mask, cell)
				break
			end
		end
		local candidates: { { x: number, y: number, distSq: number } } = {}
		for _, cell in entry.cells do
			local x, y = CellRestCenter(mask, cell)
			local dx, dy = x - anchorX, y - anchorY
			table.insert(candidates, { x = x, y = y, distSq = dx * dx + dy * dy })
		end
		table.sort(candidates, function(a, b) return a.distSq < b.distSq end)
		table.insert(candidates, { x = offset.X, y = offset.Y, distSq = math.huge })
		for _, cand in candidates do
			local localStart = Vector3.new((cand.x - offset.X) / scale.X, (cand.y - offset.Y) / scale.Y, front * radius)
			local localSample = Curve.Intersect(part, localStart, -front * Vector3.zAxis, radius * 2)
			local worldTarget = if localSample
				then part.CFrame:PointToWorldSpace(Curve.Point(part, localSample))
				else part.CFrame:PointToWorldSpace(Vector3.new((cand.x - offset.X) / scale.X, (cand.y - offset.Y) / scale.Y, front * radius * 0.5))
			local direction = worldTarget - origin
			if direction.Magnitude < 0.001 then continue end
			local hit = Curve.FirstHit(mesh, origin, direction.Unit, direction.Magnitude + radius * 2)
			local _, validHit = IsValidFrontHit(item.model, hit, side)
			if validHit and validHit.part == entry.id then
				table.insert(samples, validHit)
				return
			end
		end
	end
end

local function SyncBodyMesh(session: Session, model: Model): ()
	local mesh = session.bodyMesh
	if not mesh then
		return
	end
	if session.bodyMeshModel ~= model then
		session.bodyMesh = nil
		session.bodyMeshModel = nil
		return
	end
	for _, entry in mesh do
		entry.frame = entry.part.CFrame
	end
end

function Painting.SetPose(session: Session, item: Types.Item, base: CFrame, orientation: CFrame, forceApply: boolean?): ()
	if orientation ~= session.orientation or forceApply then
		local rotated = Rotation.Pose(base, session.geometry, orientation)
		if item.poseBody then
			BodyPose.Apply(item.model, rotated, item.poseBody)
		else
			item.model:PivotTo(rotated)
		end
		SyncBodyMesh(session, item.model)
	end
	session.orientation = orientation
	item.paintOrientation = orientation
end

local function IsCurvedTotemModel(model: Model): boolean
	if typeof(model) ~= "Instance" and type((model :: any).FindFirstChild) ~= "function" then
		return false
	end
	for _, name in { "UpperTorso", "LeftUpperArm", "LeftLowerArm", "Head" } do
		local part = model:FindFirstChild(name)
		if part and part:IsA("BasePart") and Curve.IsPart(part) then
			return true
		end
	end
	return false
end

function Painting.Apply(session: Session, item: Types.Item, request: Types.Request, pose: CFrame, origin: Vector3, now: number): Result?
	local sequence = request.sequence
	if not sequence or sequence <= session.sequence then return nil end
	local elapsed = now - session.last
	if elapsed < Config.Paint.Network.BatchInterval * 0.2 then return nil end
	if now - (session.coverageWindow or 0) >= 1 then
		session.coverageWindow = now
		session.coveragePackets = 0
	end
	if (session.coveragePackets or 0) >= CoveragePacketsPerSecond then
		return nil
	end
	session.coveragePackets = (session.coveragePackets or 0) + 1
	session.sequence = sequence
	session.last = now

	local poseChanged = false
	if Config.Paint.Flip.PhysicsEnabled and request.bodyPose and BodyPose.Validate(item.model, request.bodyPose) then
		item.poseBody = table.clone(request.bodyPose)
		poseChanged = true
	end

	item.paintFlipped = false
	local orientation = if Config.Paint.Flip.RotationEnabled
		then (request.orientation or session.orientation).Rotation
		else CFrame.identity
	local current = Rotation.Pose(pose, session.geometry, session.orientation)
	if poseChanged and item.poseBody then
		BodyPose.Apply(item.model, current, item.poseBody)
		SyncBodyMesh(session, item.model)
	end
	if session.bodyMeshModel ~= item.model then
		session.bodyMesh = nil
		session.bodyMeshModel = nil
	end
	local pivotAtCurrent = current:PointToWorldSpace(if session.geometry then session.geometry.center else Vector3.zero)
	local params = RaycastParams.new()
	params.FilterType = Enum.RaycastFilterType.Include
	params.FilterDescendantsInstances = { item.model }

	local useTotem = item.totemId ~= nil or (not Config.Paint.Flip.RotationEnabled and IsCurvedTotemModel(item.model))
	local totemCfg = TotemConfig.Get(item.totemId)
	local totemMask = MaskData.Get(totemCfg.id)
	if useTotem then
		item.totemId = totemCfg.id
		if not item.totemCovered then
			item.totemCovered = {}
		end
		item.totemCoveredCount = item.totemCoveredCount or 0
	end

	local brushRadius = GetSessionBrushRadius(session)
	local accepted: { Types.Sample } = {}
	local previous: Types.Sample? = nil
	local rayOrigin = origin
	local rayOrientation = session.orientation

	for _, sample in ipairs(request.samples or {}) do
		if sample.breakBefore then
			previous = nil
		end
		local part = item.model:FindFirstChild(sample.part)
		if not part or not part:IsA("BasePart") or not Surface.IsBody(part) or not Surface.IsPaintSample(part, sample) then
			previous = nil
			continue
		end
		local curved = Curve.IsPart(part)
		local sampledOrientation = if Config.Paint.Flip.RotationEnabled
			then (sample.orientation or orientation).Rotation
			else CFrame.identity
		local sampleSide: number? = if Config.Paint.Flip.RotationEnabled then nil else Curve.FlatSide(item.model, false)

		if sampledOrientation ~= rayOrientation then
			local sampled = Rotation.Pose(pose, session.geometry, sampledOrientation)
			rayOrigin = current:PointToWorldSpace(sampled:PointToObjectSpace(origin))
			rayOrientation = sampledOrientation
		end

		local localPoint = if curved then Curve.Point(part, sample) else Surface.Point(part.Size, sample.face, sample.u, sample.v)
		local point = part.CFrame:PointToWorldSpace(localPoint)
		local direction = point - rayOrigin
		if direction.Magnitude < 0.001 then
			previous = nil
			continue
		end

		if curved then
			if sample.slice and Config.Paint.Flip.RotationEnabled then
				local toCameraVec = rayOrigin - pivotAtCurrent
				local toCamera = if toCameraVec.Magnitude > 0.001 then toCameraVec.Unit else Vector3.yAxis
				if (point - pivotAtCurrent):Dot(toCamera) < Config.Paint.Brush.SliceHemisphereMinDot then
					previous = nil
					continue
				end
			else
				local cached = session.bodyMesh
				local parts: Curve.BodyMesh
				if cached and session.bodyMeshModel == item.model then
					parts = cached
				else
					parts = Curve.BodyMesh(item.model)
					session.bodyMesh = parts
					session.bodyMeshModel = item.model
				end
				local visible, depth = Curve.FirstHit(parts, rayOrigin, direction.Unit, direction.Magnitude + 0.015)
				if not visible or visible.part ~= sample.part or math.abs(depth - direction.Magnitude) > 0.015 then
					previous = nil
					continue
				end
			end
			if sampleSide ~= nil then
				local tri = Curve.Geometry(part).triangles[sample.triangle :: number]
				if not tri or Curve.FlatSideDot(tri.normal, sampleSide) < Curve.FlatCoverageMinDot then
					previous = nil
					continue
				end
			end
		else
			local hit = workspace:Raycast(rayOrigin, direction.Unit * (direction.Magnitude + 0.1), params)
			if not hit or hit.Instance ~= part or (hit.Position - point).Magnitude > 0.45 or Surface.Project(part, hit.Position, hit.Normal).face ~= sample.face then
				previous = nil
				continue
			end
		end

		if useTotem and curved then
			local restPoint = Curve.PaintRestPoint(part, localPoint)
			local covered = item.totemCovered :: { [number]: boolean }
			local addedCells = MaskData.StampCircle(totemMask, restPoint.X, restPoint.Y, brushRadius, covered, Curve.RestScale(part), part.Name)
			item.totemCoveredCount = (item.totemCoveredCount or 0) + addedCells
		else
			local ink = sample
			if curved and sample.packedInk then
				ink = table.clone(sample)
				ink.u, ink.v = Curve.InkCenter(sample.u, sample.v)
			end
			local _, area = Surface.Stamp(part, ink, item.covered, sampleSide, brushRadius)
			local addedTotal = area
			if previous and not previous.packedInk and not sample.packedInk and previous.part == sample.part and previous.face == sample.face then
				if curved then
					local start = Curve.Point(part, previous)
					local finish = Curve.Point(part, sample)
					local distance = (finish - start).Magnitude
					if distance < brushRadius * 3 then
						local steps = math.ceil(distance / (brushRadius * 0.5))
						for index = 1, steps - 1 do
							local intermediate = Curve.ProjectLocal(part, start:Lerp(finish, index / steps))
							local _, added = Surface.Stamp(part, intermediate, item.covered, sampleSide, brushRadius)
							addedTotal += added
						end
					end
				else
					local dimensions = Surface.Dimensions(part.Size, sample.face)
					local distance = Vector2.new((sample.u - previous.u) * dimensions.X, (sample.v - previous.v) * dimensions.Y).Magnitude
					if distance < brushRadius * 3 then
						local steps = math.ceil(distance / (brushRadius * 0.5))
						for index = 1, steps - 1 do
							local alpha = index / steps
							local _, addedArea = Surface.Stamp(part, {
								part = sample.part,
								face = sample.face,
								u = previous.u + (sample.u - previous.u) * alpha,
								v = previous.v + (sample.v - previous.v) * alpha,
							}, item.covered, sampleSide, brushRadius)
							addedTotal += addedArea
						end
					end
				end
			end
			item.area += addedTotal
		end

		table.insert(accepted, sample)
		previous = sample
	end

	if #accepted > 0 then
		item.paintSeconds += math.min(elapsed, 0.15)
	end

	if useTotem then
		local goalMask, visibleCount = VisibleProgressGoal(session, item, origin, totemMask, totemCfg.completeThreshold)
		item.progress = MaskData.ComputeProgress(
			visibleCount,
			goalMask.totalCells,
			totemCfg.completeThreshold,
			goalMask,
			item.totemCovered,
			totemCfg.partMinCoverage
		)
	else
		local targetRatio = if Config.Paint.Flip.RotationEnabled then Config.Paint.Brush.Target else (Config.Paint.Brush.FlatTarget or Config.Paint.Brush.Target)
		local targetArea = math.max(item.totalArea * targetRatio, 0.001)
		item.progress = math.min(item.area / targetArea, 1)
	end

	Painting.SetPose(session, item, pose, orientation)
	if useTotem then Painting.UpdateAssist(session, item, origin) end
	local stroke: Types.Stroke? = nil
	if #accepted > 0 and item.strokePoints + #accepted <= Config.Paint.Network.StrokePointBudget then
		local recorded: Types.Stroke = { key = session.token .. ":" .. tostring(sequence), samples = accepted }
		stroke = recorded
		table.insert(item.strokes, recorded)
		item.strokePoints += #accepted
	end
	return { stroke = stroke, complete = item.progress >= 1 }
end

return Painting
