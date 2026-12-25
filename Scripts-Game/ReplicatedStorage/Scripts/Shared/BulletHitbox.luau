-- 子弹扫掠盒与白膜命中定位模块：适配服务端与客户端视觉白膜
--!strict
local GameConfig = require(script.Parent:FindFirstChild("GameConfig"))

local BulletHitbox = {}

local surfaceHitRaycastParams: RaycastParams = RaycastParams.new()
surfaceHitRaycastParams.FilterType = Enum.RaycastFilterType.Include

export type HitResult = {
	id: string,
	model: Model,
	part: BasePart,
	hitDistance: number,
	hitPosition: Vector3,
}

export type TargetCandidate = {
	id: string,
	position: Vector3,
	radius: number?,
	halfHeight: number?,
	headPosition: Vector3?,
	headRadius: number?,
	headMinY: number?,
	allowHeadshot: boolean?,
}

export type SegmentHitResult = {
	id: string,
	distance: number,
	hitPosition: Vector3,
	hitNormal: Vector3,
	isHeadshot: boolean?,
}

local function GetHorizontalUnit(direction: Vector3): Vector3
	local horizontalDirection = Vector3.new(direction.X, 0, direction.Z)
	if horizontalDirection.Magnitude < 0.0001 then
		return Vector3.new(0, 0, -1)
	end
	return horizontalDirection.Unit
end

function BulletHitbox.ResolveItemModel(part: BasePart): (string?, Model?)
	local current: Instance? = part.Parent
	while current ~= nil and current ~= workspace do
		if current:IsA("Model") then
			local itemId = current:GetAttribute("ItemId")
			if typeof(itemId) == "string" and itemId ~= "" then
				return itemId, current
			end
		end
		current = current.Parent
	end
	return nil, nil
end

function BulletHitbox.BuildSweepCFrame(previousPosition: Vector3, currentPosition: Vector3, bulletRadius: number, hitboxHeight: number?): (CFrame, Vector3)
	local height = hitboxHeight or GameConfig.Combat.Gun.HitboxHeight
	local displacement = currentPosition - previousPosition
	local distance = displacement.Magnitude
	if distance < 0.0001 then
		return CFrame.new(currentPosition), Vector3.new(bulletRadius * 2, height, bulletRadius * 2)
	end
	local direction = displacement.Unit
	local center = previousPosition + direction * (distance * 0.5)
	local size = Vector3.new(bulletRadius * 2, height, distance + bulletRadius * 2)
	return CFrame.lookAt(center, center + direction), size
end

function BulletHitbox.QueryItemHits(
	previousPosition: Vector3,
	currentPosition: Vector3,
	bulletRadius: number,
	overlapParams: OverlapParams,
	isValidTarget: (itemId: string, model: Model, part: BasePart) -> boolean
): { HitResult }
	local sweepCFrame, sweepSize = BulletHitbox.BuildSweepCFrame(previousPosition, currentPosition, bulletRadius)
	local displacement = currentPosition - previousPosition
	local moveDirection = GetHorizontalUnit(displacement)
	local hitResultList: { HitResult } = {}
	local hitIdMap: { [string]: boolean } = {}
	local partList = workspace:GetPartBoundsInBox(sweepCFrame, sweepSize, overlapParams)
	for _, part in partList do
		local itemId, model = BulletHitbox.ResolveItemModel(part)
		if itemId == nil or model == nil or hitIdMap[itemId] then
			continue
		end
		if not isValidTarget(itemId, model, part) then
			continue
		end
		local rootPart = model.PrimaryPart or model:FindFirstChild("HumanoidRootPart")
		local refPos = if rootPart and rootPart:IsA("BasePart") then rootPart.Position else part.Position
		local offset = refPos - previousPosition
		local hitDistance = math.max(0, offset:Dot(moveDirection))
		table.insert(hitResultList, {
			id = itemId,
			model = model,
			part = part,
			hitDistance = hitDistance,
			hitPosition = part.Position,
		})
		hitIdMap[itemId] = true
	end
	table.sort(hitResultList, function(leftResult: HitResult, rightResult: HitResult): boolean
		return leftResult.hitDistance < rightResult.hitDistance
	end)
	return hitResultList
end

function BulletHitbox.ResolveSurfaceHit(previousPosition: Vector3, currentPosition: Vector3, targetModel: Model): (Vector3, Vector3)
	local displacement = currentPosition - previousPosition
	if displacement.Magnitude < 0.0001 then
		local rootPart = targetModel.PrimaryPart
		if rootPart ~= nil then
			return rootPart.Position, Vector3.yAxis
		end
		return currentPosition, Vector3.yAxis
	end
	surfaceHitRaycastParams.FilterDescendantsInstances = { targetModel }
	local raycastResult = workspace:Raycast(previousPosition, displacement, surfaceHitRaycastParams)
	if raycastResult ~= nil then
		return raycastResult.Position, raycastResult.Normal
	end
	local rootPart = targetModel.PrimaryPart
	if rootPart ~= nil then
		return rootPart.Position, Vector3.yAxis
	end
	return currentPosition, Vector3.yAxis
end

function BulletHitbox.QuerySegmentTargets(
	previousPosition: Vector3,
	currentPosition: Vector3,
	bulletRadius: number,
	hitboxHeight: number?,
	candidates: { TargetCandidate }
): { SegmentHitResult }
	local height = hitboxHeight or GameConfig.Combat.Gun.HitboxHeight
	local halfHeight = height * 0.5
	local seg = currentPosition - previousPosition
	local segXZSq = seg.X * seg.X + seg.Z * seg.Z
	local moveHoriz = GetHorizontalUnit(seg)
	local results: { SegmentHitResult } = {}
	for _, candidate in candidates do
		local targetRadius = candidate.radius or 1.6
		local candHalfHeight = candidate.halfHeight or halfHeight
		local maxDist = bulletRadius + targetRadius
		local t = 0
		if segXZSq > 1e-8 then
			local dx = candidate.position.X - previousPosition.X
			local dz = candidate.position.Z - previousPosition.Z
			t = math.clamp((dx * seg.X + dz * seg.Z) / segXZSq, 0, 1)
		end
		local closest = previousPosition + seg * t
		local ox = closest.X - candidate.position.X
		local oz = closest.Z - candidate.position.Z
		local horizDistSq = ox * ox + oz * oz
		if horizDistSq <= maxDist * maxDist and math.abs(closest.Y - candidate.position.Y) <= candHalfHeight then
			local normal: Vector3
			if horizDistSq > 1e-6 then
				normal = Vector3.new(ox, 0, oz).Unit
			else
				normal = -moveHoriz
			end
			local hitPos: Vector3
			if targetRadius > 1.6 then
				hitPos = Vector3.new(
					candidate.position.X + normal.X * targetRadius,
					math.clamp(closest.Y, candidate.position.Y - candHalfHeight, candidate.position.Y + candHalfHeight),
					candidate.position.Z + normal.Z * targetRadius
				)
			else
				hitPos = candidate.position + normal * math.min(targetRadius, 1.0)
			end
			table.insert(results, {
				id = candidate.id,
				distance = t * seg.Magnitude,
				hitPosition = hitPos,
				hitNormal = normal,
			})
		end
	end
	table.sort(results, function(a: SegmentHitResult, b: SegmentHitResult): boolean
		return a.distance < b.distance
	end)
	return results
end

local function PointToSegmentDistanceSq(point: Vector3, segStart: Vector3, segEnd: Vector3): number
	local seg = segEnd - segStart
	local lenSq = seg:Dot(seg)
	if lenSq <= 1e-8 then
		local d = point - segStart
		return d:Dot(d)
	end
	local t = math.clamp((point - segStart):Dot(seg) / lenSq, 0, 1)
	local closest = segStart + seg * t
	local d = point - closest
	return d:Dot(d)
end

function BulletHitbox.IsRayHeadshot(
	rayOrigin: Vector3,
	rayEnd: Vector3,
	hitPos: Vector3,
	bulletRadius: number,
	candidate: TargetCandidate
): boolean
	if candidate.allowHeadshot == false then
		return false
	end
	local extraRadius = math.max(0, bulletRadius)
	local headPos = candidate.headPosition
	local headRadius = candidate.headRadius
	if headPos ~= nil and headRadius ~= nil and headRadius > 0 then
		local effectiveRadius = headRadius + extraRadius
		if PointToSegmentDistanceSq(headPos, rayOrigin, rayEnd) <= effectiveRadius * effectiveRadius then
			return true
		end
		local hitDistSq = (hitPos - headPos):Dot(hitPos - headPos)
		local padded = effectiveRadius + 0.35
		return hitDistSq <= padded * padded
	end
	local headMinY = candidate.headMinY
	if headMinY ~= nil then
		return hitPos.Y >= headMinY
	end
	return false
end

function BulletHitbox.QueryRayTargets3D(
	rayOrigin: Vector3,
	rayEnd: Vector3,
	bulletRadius: number,
	hitboxHeight: number?,
	candidates: { TargetCandidate }
): { SegmentHitResult }
	local height = hitboxHeight or GameConfig.Combat.Gun.HitboxHeight
	local defaultHalfHeight = height * 0.5
	local seg = rayEnd - rayOrigin
	local segLen = seg.Magnitude
	local moveHoriz = GetHorizontalUnit(seg)
	local dx = seg.X
	local dy = seg.Y
	local dz = seg.Z
	local aXZ = dx * dx + dz * dz
	local results: { SegmentHitResult } = {}
	for _, candidate in candidates do
		local targetRadius = (candidate.radius or 1.6) + math.max(0, bulletRadius)
		local halfH = candidate.halfHeight or defaultHalfHeight
		local minY = candidate.position.Y - halfH
		local maxY = candidate.position.Y + halfH

		local tMinY: number
		local tMaxY: number
		local hitTopCap = false
		local hitBottomCap = false
		if math.abs(dy) < 1e-8 then
			if rayOrigin.Y < minY or rayOrigin.Y > maxY then
				continue
			end
			tMinY = 0
			tMaxY = 1
		else
			local ty1 = (minY - rayOrigin.Y) / dy
			local ty2 = (maxY - rayOrigin.Y) / dy
			if ty1 <= ty2 then
				tMinY = ty1
				tMaxY = ty2
				hitBottomCap = true
			else
				tMinY = ty2
				tMaxY = ty1
				hitTopCap = true
			end
		end

		local ox = rayOrigin.X - candidate.position.X
		local oz = rayOrigin.Z - candidate.position.Z
		local rSq = targetRadius * targetRadius
		local tCylMin: number
		local tCylMax: number
		if aXZ < 1e-8 then
			if ox * ox + oz * oz > rSq then
				continue
			end
			tCylMin = 0
			tCylMax = 1
		else
			local bHalf = ox * dx + oz * dz
			local c = ox * ox + oz * oz - rSq
			local disc = bHalf * bHalf - aXZ * c
			if disc < 0 then
				continue
			end
			local sqrtDisc = math.sqrt(disc)
			tCylMin = (-bHalf - sqrtDisc) / aXZ
			tCylMax = (-bHalf + sqrtDisc) / aXZ
		end

		local tEnter = math.max(0, tMinY, tCylMin)
		local tExit = math.min(1, tMaxY, tCylMax)
		if tEnter <= tExit then
			local hitPos = rayOrigin + seg * tEnter
			local normal: Vector3
			if tEnter <= 1e-6 then
				normal = -moveHoriz
			elseif tEnter == tMinY and (hitTopCap or hitBottomCap) then
				normal = if hitTopCap then Vector3.yAxis else -Vector3.yAxis
			else
				local nx = hitPos.X - candidate.position.X
				local nz = hitPos.Z - candidate.position.Z
				local nLenSq = nx * nx + nz * nz
				if nLenSq > 1e-8 then
					local invLen = 1 / math.sqrt(nLenSq)
					normal = Vector3.new(nx * invLen, 0, nz * invLen)
				else
					normal = -moveHoriz
				end
			end
			table.insert(results, {
				id = candidate.id,
				distance = tEnter * segLen,
				hitPosition = hitPos,
				hitNormal = normal,
				isHeadshot = BulletHitbox.IsRayHeadshot(rayOrigin, rayEnd, hitPos, bulletRadius, candidate),
			})
		end
	end
	table.sort(results, function(a: SegmentHitResult, b: SegmentHitResult): boolean
		return a.distance < b.distance
	end)
	return results
end

return BulletHitbox
