-- 存放池与落料区 2.5D 局部支撑高度场堆叠、抽底增量塌落与确定性瘫软姿态纯规则
--!strict
local Physics = require(script.Parent.PhysicsConfig)
local CageGeometry = require(script.Parent.CageGeometry)

local Rules = {}

export type StackNode = {
	id: string,
	localX: number,
	localZ: number,
	baseY: number,
	topY: number,
	radius: number,
	thickness: number,
	yaw: number,
	tiltX: number,
	tiltZ: number,
	poseSeed: number,
	layer: number,
}

export type StackSpace = {
	floorFrame: CFrame,
	floorSize: Vector3,
	inset: number,
	maxStackHeight: number,
}

export type CollapseUpdate = {
	id: string,
	from: CFrame,
	to: CFrame,
	started: number,
	duration: number,
	seed: number,
}

local StackCfg = Physics.CageStack
local CageCfg = Physics.Cage

function Rules.HashUnit(seed: number, salt: number): number
	local x = math.sin(seed * 12.9898 + salt * 78.233) * 43758.5453
	local frac = x - math.floor(x)
	return frac * 2 - 1
end

local function Hash01(seed: number, salt: number): number
	return (Rules.HashUnit(seed, salt) + 1) * 0.5
end

local function SafeHalfExtents(space: StackSpace): (number, number)
	local innerX, innerZ = CageGeometry.InnerHalfSize(space.floorSize, space.inset)
	local margin = CageCfg.BodyEdgeMargin
	return math.max(0.5, innerX - margin), math.max(0.5, innerZ - margin)
end

local function FloorTopLocalY(space: StackSpace): number
	return space.floorSize.Y * 0.5
end

local function MaxBaseLocalY(space: StackSpace): number
	local floorTop = FloorTopLocalY(space)
	return math.max(floorTop, floorTop + math.max(0.5, space.maxStackHeight - StackCfg.BodyThickness))
end

local function ComposeNodeCFrame(space: StackSpace, localX: number, localZ: number, baseY: number, yaw: number, tiltX: number, tiltZ: number, poseSeed: number): CFrame
	local faceDown = Rules.HashUnit(poseSeed, 17) > 0.25
	local basePitch = if faceDown then -math.pi * 0.5 else math.pi * 0.5
	local pos = Vector3.new(localX, baseY + StackCfg.CenterOffsetY, localZ)
	return space.floorFrame * CFrame.new(pos) * CFrame.Angles(0, yaw, 0) * CFrame.Angles(basePitch + tiltX, 0, tiltZ)
end

function Rules.ComposeSlotCFrame(space: StackSpace, localX: number, localZ: number, baseY: number, yaw: number, tiltX: number, tiltZ: number, poseSeed: number): CFrame
	return ComposeNodeCFrame(space, localX, localZ, baseY, yaw, tiltX, tiltZ, poseSeed)
end

function Rules.SupportHeightAndTilt(
	nodes: { StackNode },
	localX: number,
	localZ: number,
	radius: number,
	floorTopY: number,
	maxLocalY: number,
	ignoreSet: { [string]: boolean }?
): (number, number, number, number)
	local bestY = floorTopY
	local bestLayer = 0
	local weightedDX = 0
	local weightedDZ = 0
	local totalWeight = 0

	for _, other in nodes do
		if ignoreSet and ignoreSet[other.id] then
			continue
		end
		local dx = localX - other.localX
		local dz = localZ - other.localZ
		local reach = (radius + other.radius) * StackCfg.OverlapFactor
		local distSq = dx * dx + dz * dz
		if distSq < reach * reach then
			local supportY = other.topY
			if supportY > bestY then
				bestY = supportY
			end
			if other.layer + 1 > bestLayer then
				bestLayer = other.layer + 1
			end
			local dist = math.sqrt(distSq)
			if dist > 1e-3 then
				local weight = (1 - dist / reach) * (other.topY - floorTopY + StackCfg.BodyThickness)
				weightedDX += (dx / dist) * weight
				weightedDZ += (dz / dist) * weight
				totalWeight += weight
			end
		end
	end

	local clampedY = math.clamp(bestY, floorTopY, maxLocalY)
	local tiltX = 0
	local tiltZ = 0
	if clampedY > floorTopY + 0.05 and totalWeight > 1e-4 then
		local maxTilt = StackCfg.MaxTiltRadians
		tiltX = math.clamp((weightedDZ / totalWeight) * maxTilt, -maxTilt, maxTilt)
		tiltZ = math.clamp((-weightedDX / totalWeight) * maxTilt, -maxTilt, maxTilt)
	end
	return clampedY, tiltX, tiltZ, bestLayer
end

function Rules.PlaceNode(
	space: StackSpace,
	nodes: { StackNode },
	id: string,
	poseSeed: number,
	preferredWorldPos: Vector3?,
	avoidPlayersWorld: { Vector3 }?
): (StackNode, CFrame)
	local safeX, safeZ = SafeHalfExtents(space)
	local floorTop = FloorTopLocalY(space)
	local maxLocalY = MaxBaseLocalY(space)
	local radius = StackCfg.BodyRadius
	local thickness = StackCfg.BodyThickness

	local chosenX = 0
	local chosenZ = 0
	local chosenBaseY = floorTop
	local chosenTiltX = 0
	local chosenTiltZ = 0
	local chosenLayer = 0

	if preferredWorldPos then
		local lp = space.floorFrame:PointToObjectSpace(preferredWorldPos)
		chosenX = math.clamp(lp.X, -safeX, safeX)
		chosenZ = math.clamp(lp.Z, -safeZ, safeZ)
		chosenBaseY, chosenTiltX, chosenTiltZ, chosenLayer = Rules.SupportHeightAndTilt(nodes, chosenX, chosenZ, radius, floorTop, maxLocalY, nil)
	else
		local localPlayers: { Vector3 } = {}
		if avoidPlayersWorld then
			for _, pos in avoidPlayersWorld do
				table.insert(localPlayers, space.floorFrame:PointToObjectSpace(pos))
			end
		end
		local candidateCount = CageCfg.DropCandidateCount
		local bestScore = -math.huge
		for i = 1, candidateCount do
			local cx = Rules.HashUnit(poseSeed, i * 13 + 1) * safeX
			local cz = Rules.HashUnit(poseSeed, i * 13 + 2) * safeZ
			local baseY, tX, tZ, layer = Rules.SupportHeightAndTilt(nodes, cx, cz, radius, floorTop, maxLocalY, nil)

			local minBodyDist = CageCfg.DropMinSpacing * 1.5
			for _, other in nodes do
				if math.abs(other.baseY - baseY) <= thickness * 1.25 then
					local d = math.sqrt((other.localX - cx) ^ 2 + (other.localZ - cz) ^ 2)
					minBodyDist = math.min(minBodyDist, d)
				end
			end
			local minPlayerDist = CageCfg.PlayerAvoidRadius
			for _, pp in localPlayers do
				local d = math.sqrt((pp.X - cx) ^ 2 + (pp.Z - cz) ^ 2)
				minPlayerDist = math.min(minPlayerDist, d)
			end
			local score = -(baseY - floorTop) * 2.8
				+ math.min(minBodyDist, CageCfg.DropMinSpacing * 1.5) * 1.8
				- (if minBodyDist < CageCfg.DropMinSpacing then (CageCfg.DropMinSpacing - minBodyDist) * 3.0 else 0)
				- (if minPlayerDist < CageCfg.PlayerAvoidRadius then (CageCfg.PlayerAvoidRadius - minPlayerDist) * 4.0 else 0)
			if score > bestScore then
				bestScore = score
				chosenX, chosenZ = cx, cz
				chosenBaseY, chosenTiltX, chosenTiltZ, chosenLayer = baseY, tX, tZ, layer
			end
		end
	end

	local yaw = Rules.HashUnit(poseSeed, 5) * math.pi
	local microTiltX = if chosenLayer == 0 then 0 else Rules.HashUnit(poseSeed, 7) * math.rad(6)
	local microTiltZ = if chosenLayer == 0 then 0 else Rules.HashUnit(poseSeed, 9) * math.rad(6)
	local finalTiltX = math.clamp(chosenTiltX + microTiltX, -StackCfg.MaxTiltRadians, StackCfg.MaxTiltRadians)
	local finalTiltZ = math.clamp(chosenTiltZ + microTiltZ, -StackCfg.MaxTiltRadians, StackCfg.MaxTiltRadians)

	local node: StackNode = {
		id = id,
		localX = chosenX,
		localZ = chosenZ,
		baseY = chosenBaseY,
		topY = chosenBaseY + thickness,
		radius = radius,
		thickness = thickness,
		yaw = yaw,
		tiltX = finalTiltX,
		tiltZ = finalTiltZ,
		poseSeed = poseSeed,
		layer = chosenLayer,
	}
	local slotCFrame = ComposeNodeCFrame(space, node.localX, node.localZ, node.baseY, node.yaw, node.tiltX, node.tiltZ, node.poseSeed)
	return node, slotCFrame
end

function Rules.NodeCFrame(space: StackSpace, node: StackNode): CFrame
	return ComposeNodeCFrame(space, node.localX, node.localZ, node.baseY, node.yaw, node.tiltX, node.tiltZ, node.poseSeed)
end

function Rules.RegisterLandedNode(
	space: StackSpace,
	nodes: { StackNode },
	id: string,
	poseSeed: number,
	landedWorldPos: Vector3,
	landedCFrame: CFrame
): StackNode
	local safeX, safeZ = SafeHalfExtents(space)
	local floorTop = FloorTopLocalY(space)
	local maxLocalY = MaxBaseLocalY(space)
	local lp = space.floorFrame:PointToObjectSpace(landedWorldPos)
	local localX = math.clamp(lp.X, -safeX, safeX)
	local localZ = math.clamp(lp.Z, -safeZ, safeZ)
	local baseY = math.clamp(lp.Y - StackCfg.CenterOffsetY, floorTop, maxLocalY)
	local radius = StackCfg.BodyRadius
	local thickness = StackCfg.BodyThickness

	local layer = 0
	for _, other in nodes do
		local dx = localX - other.localX
		local dz = localZ - other.localZ
		local reach = (radius + other.radius) * StackCfg.OverlapFactor
		if dx * dx + dz * dz < reach * reach and other.topY <= baseY + 0.35 then
			layer = math.max(layer, other.layer + 1)
		end
	end

	local localLook = space.floorFrame:VectorToObjectSpace(landedCFrame.LookVector)
	local yaw = math.atan2(-localLook.X, -localLook.Z)
	local node: StackNode = {
		id = id,
		localX = localX,
		localZ = localZ,
		baseY = baseY,
		topY = baseY + thickness,
		radius = radius,
		thickness = thickness,
		yaw = yaw,
		tiltX = 0,
		tiltZ = 0,
		poseSeed = poseSeed,
		layer = layer,
	}
	table.insert(nodes, node)
	return node
end

function Rules.RemoveAndCollapse(space: StackSpace, nodes: { StackNode }, removedId: string, now: number): { CollapseUpdate }
	local removed: StackNode? = nil
	for index = #nodes, 1, -1 do
		if nodes[index].id == removedId then
			removed = nodes[index]
			table.remove(nodes, index)
			break
		end
	end
	if not removed then
		return {}
	end

	local floorTop = FloorTopLocalY(space)
	local maxLocalY = MaxBaseLocalY(space)
	local safeX, safeZ = SafeHalfExtents(space)

	local candidates: { StackNode } = {}
	local pendingSet: { [string]: boolean } = {}
	for _, node in nodes do
		if node.baseY >= (removed :: StackNode).baseY - 0.1 then
			table.insert(candidates, node)
			pendingSet[node.id] = true
		end
	end
	table.sort(candidates, function(a: StackNode, b: StackNode): boolean
		return a.baseY < b.baseY
	end)

	local updates: { CollapseUpdate } = {}
	for index, node in candidates do
		local oldBaseY = node.baseY
		local fromCFrame = ComposeNodeCFrame(space, node.localX, node.localZ, node.baseY, node.yaw, node.tiltX, node.tiltZ, node.poseSeed)
		local newBaseY, newTiltX, newTiltZ, newLayer = Rules.SupportHeightAndTilt(nodes, node.localX, node.localZ, node.radius, floorTop, maxLocalY, pendingSet)
		local deltaY = oldBaseY - newBaseY
		if deltaY >= StackCfg.DropMinDeltaY then
			local seed = node.poseSeed + index * 31 + math.floor(now * 10)
			local jitterX = Rules.HashUnit(seed, 3) * StackCfg.DropHorizontalJitter
			local jitterZ = Rules.HashUnit(seed, 11) * StackCfg.DropHorizontalJitter
			local nextX = math.clamp(node.localX + jitterX, -safeX, safeX)
			local nextZ = math.clamp(node.localZ + jitterZ, -safeZ, safeZ)
			local finalBaseY, finalTiltX, finalTiltZ, finalLayer = Rules.SupportHeightAndTilt(nodes, nextX, nextZ, node.radius, floorTop, maxLocalY, pendingSet)
			if finalBaseY < oldBaseY - StackCfg.DropMinDeltaY * 0.5 then
				node.localX = nextX
				node.localZ = nextZ
				newBaseY, newTiltX, newTiltZ, newLayer = finalBaseY, finalTiltX, finalTiltZ, finalLayer
				deltaY = oldBaseY - newBaseY
			end
			node.baseY = newBaseY
			node.topY = newBaseY + node.thickness
			node.tiltX = math.clamp(newTiltX + Rules.HashUnit(seed, 19) * StackCfg.DropTiltJitter, -StackCfg.MaxTiltRadians, StackCfg.MaxTiltRadians)
			node.tiltZ = math.clamp(newTiltZ + Rules.HashUnit(seed, 23) * StackCfg.DropTiltJitter, -StackCfg.MaxTiltRadians, StackCfg.MaxTiltRadians)
			node.layer = newLayer

			local toCFrame = ComposeNodeCFrame(space, node.localX, node.localZ, node.baseY, node.yaw, node.tiltX, node.tiltZ, node.poseSeed)
			local duration = math.clamp(
				math.sqrt(2 * math.max(deltaY, 0.05) / math.max(StackCfg.DropGravity, 1)) + 0.08,
				StackCfg.DropMinDuration,
				StackCfg.DropMaxDuration
			)
			table.insert(updates, {
				id = node.id,
				from = fromCFrame,
				to = toCFrame,
				started = now,
				duration = duration,
				seed = seed,
			})
		end
		pendingSet[node.id] = nil
	end
	return updates
end

local function ClampJointVector(family: string, vec: Vector3): Vector3
	local limit = Physics.Joints[family]
	if not limit then
		return Vector3.zero
	end
	local maxCone = math.rad(limit.cone) * 0.92
	local x = math.clamp(vec.X, -maxCone, maxCone)
	local z = math.clamp(vec.Z, -maxCone, maxCone)
	local y = math.clamp(vec.Y, math.rad(limit.lower) * 0.9, math.rad(limit.upper) * 0.9)
	return Vector3.new(x, y, z)
end

function Rules.SolveGravityDrapeDirection(
	baseWorldDir: Vector3,
	jointWorldY: number,
	floorTopY: number,
	boneLength: number,
	limbRadius: number,
	drapeStrength: number,
	allowFloorClamp: boolean
): Vector3
	local strength = math.clamp(drapeStrength, 0, 1)
	local safeLen = math.max(boneLength, 0.35)
	local flat = Vector3.new(baseWorldDir.X, 0, baseWorldDir.Z)
	local flatMag = flat.Magnitude
	local horizDir = if flatMag > 1e-4 then flat / flatMag else Vector3.zAxis

	local targetY: number
	if allowFloorClamp then
		local clearance = jointWorldY - (floorTopY + limbRadius)
		if clearance > 0.08 then
			local downSin = math.clamp(clearance / safeLen, 0, 0.94) * strength
			targetY = -downSin
		else
			targetY = math.clamp(-clearance / safeLen, -0.12, 0.02)
		end
	else
		targetY = math.clamp(baseWorldDir.Y - 0.55 * strength, -0.92, 0.15)
	end

	local horizScale = math.sqrt(math.max(0, 1 - targetY * targetY))
	return (horizDir * horizScale + Vector3.new(0, targetY, 0)).Unit
end

function Rules.RestJointAngles(poseSeed: number): { [string]: Vector3 }
	local leftBend = Hash01(poseSeed, 101)
	local rightBend = Hash01(poseSeed, 102)
	local armSpreadL = 0.22 + Hash01(poseSeed, 103) * 0.52
	local armSpreadR = 0.22 + Hash01(poseSeed, 104) * 0.52
	local angles: { [string]: Vector3 } = {
		Root = Vector3.zero,
		Waist = ClampJointVector("Waist", Vector3.new(0, Rules.HashUnit(poseSeed, 112) * 0.18, Rules.HashUnit(poseSeed, 113) * 0.12)),
		Neck = ClampJointVector("Neck", Vector3.new(0, Rules.HashUnit(poseSeed, 122) * 0.32, Rules.HashUnit(poseSeed, 123) * 0.22)),
		LeftShoulder = ClampJointVector("Shoulder", Vector3.new(0, Rules.HashUnit(poseSeed, 132) * 0.24, -armSpreadL)),
		RightShoulder = ClampJointVector("Shoulder", Vector3.new(0, Rules.HashUnit(poseSeed, 142) * 0.24, armSpreadR)),
		LeftElbow = ClampJointVector("Elbow", Vector3.new(0, 0.12 + leftBend * 0.35, 0)),
		RightElbow = ClampJointVector("Elbow", Vector3.new(0, -0.12 - rightBend * 0.35, 0)),
		LeftHip = ClampJointVector("Hip", Vector3.new(0, Rules.HashUnit(poseSeed, 162) * 0.14, -0.08 - Hash01(poseSeed, 163) * 0.22)),
		RightHip = ClampJointVector("Hip", Vector3.new(0, Rules.HashUnit(poseSeed, 172) * 0.14, 0.08 + Hash01(poseSeed, 173) * 0.22)),
		LeftKnee = ClampJointVector("Knee", Vector3.new(0, Rules.HashUnit(poseSeed, 181) * 0.12, 0)),
		RightKnee = ClampJointVector("Knee", Vector3.new(0, Rules.HashUnit(poseSeed, 182) * 0.12, 0)),
	}
	return angles
end

function Rules.ComputeChuteOpeningWaypoint(
	openingCFrame: CFrame,
	openingSize: Vector3,
	fromPos: Vector3,
	targetPos: Vector3,
	margin: number
): Vector3?
	if fromPos.Y < openingCFrame.Position.Y - 2.5 then
		return nil
	end
	local safeX = math.max(0.5, openingSize.X * 0.5 - margin)
	local safeZ = math.max(0.5, openingSize.Z * 0.5 - margin)
	local localTarget = openingCFrame:PointToObjectSpace(targetPos)
	local clampedX = math.clamp(localTarget.X, -safeX, safeX)
	local clampedZ = math.clamp(localTarget.Z, -safeZ, safeZ)
	return openingCFrame:PointToWorldSpace(Vector3.new(clampedX, openingSize.Y * 0.5 + 0.4, clampedZ))
end

function Rules.ComputeChuteDropSeconds(
	openingPos: Vector3,
	targetPos: Vector3,
	initialDropSpeed: number,
	gravity: number
): number
	local dropHeight = math.max(0, openingPos.Y - targetPos.Y)
	local g = math.max(gravity, 1)
	local v0 = math.max(initialDropSpeed, 0)
	local dropSeconds = (-v0 + math.sqrt(v0 * v0 + 2 * g * dropHeight)) / g
	return math.clamp(dropSeconds, 0.25, 0.45)
end

local function TossArcControlPoint(fromPos: Vector3, toPos: Vector3, arcHeight: number): Vector3
	return Vector3.new((fromPos.X + toPos.X) * 0.5, math.max(fromPos.Y, toPos.Y) + arcHeight, (fromPos.Z + toPos.Z) * 0.5)
end

function Rules.SampleTossArc(fromPos: Vector3, toPos: Vector3, arcHeight: number, alpha: number): Vector3
	local mid = TossArcControlPoint(fromPos, toPos, arcHeight)
	return fromPos:Lerp(mid, alpha):Lerp(mid:Lerp(toPos, alpha), alpha)
end

function Rules.SampleChuteTwoStagePosition(
	fromPos: Vector3,
	openingPos: Vector3,
	toPos: Vector3,
	elapsed: number,
	arcDuration: number,
	totalDuration: number,
	arcHeight: number,
	initialDropSpeed: number,
	gravity: number
): (Vector3, Vector3, number)
	local arcSpan = math.min(math.max(arcDuration, 0.05), math.max(totalDuration * 0.65, 0.05))
	local dropSpan = math.max(0.05, totalDuration - arcSpan)
	if elapsed < arcSpan then
		local u = math.clamp(elapsed / arcSpan, 0, 1)
		local mid = TossArcControlPoint(fromPos, openingPos, arcHeight)
		local pos = fromPos:Lerp(mid, u):Lerp(mid:Lerp(openingPos, u), u)
		local vel = ((mid - fromPos) * (2 * (1 - u)) + (openingPos - mid) * (2 * u)) / arcSpan
		return pos, vel, 1
	end
	local s = math.clamp((elapsed - arcSpan) / dropSpan, 0, 1)
	local tDrop = s * dropSpan
	local v0 = math.max(initialDropSpeed, 0)
	local g = math.max(gravity, 1)
	local maxFall = v0 * dropSpan + 0.5 * g * dropSpan * dropSpan
	local yAlpha = if maxFall > 1e-4 then (v0 * tDrop + 0.5 * g * tDrop * tDrop) / maxFall else s * s
	local xzAlpha = s * s * (3 - 2 * s)
	local pos = Vector3.new(
		openingPos.X + (toPos.X - openingPos.X) * xzAlpha,
		openingPos.Y + (toPos.Y - openingPos.Y) * yAlpha,
		openingPos.Z + (toPos.Z - openingPos.Z) * xzAlpha
	)
	local vel = Vector3.new(
		(toPos.X - openingPos.X) / dropSpan,
		-(v0 + g * tDrop),
		(toPos.Z - openingPos.Z) / dropSpan
	)
	return pos, vel, 2
end

return Rules
