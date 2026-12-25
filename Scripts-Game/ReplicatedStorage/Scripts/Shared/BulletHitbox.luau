-- 子弹扫掠盒与白膜命中定位模块：适配服务端与客户端视觉白膜
--!strict
local GameConfig = require(script.Parent:FindFirstChild("GameConfig"))

local BulletHitbox = {}

local surfaceHitRaycastParams: RaycastParams = RaycastParams.new()
surfaceHitRaycastParams.FilterType = Enum.RaycastFilterType.Include

local headPartRaycastParams: RaycastParams = RaycastParams.new()
headPartRaycastParams.FilterType = Enum.RaycastFilterType.Include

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
	secondaryHeadPosition: Vector3?,
	headRadius: number?,
	headMinY: number?,
	headPart: BasePart?,
	model: Model?,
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

local function ClosestPointOnSegment(point: Vector3, segStart: Vector3, segEnd: Vector3): Vector3
	local seg = segEnd - segStart
	local lenSq = seg:Dot(seg)
	if lenSq <= 1e-8 then
		return segStart
	end
	local t = math.clamp((point - segStart):Dot(seg) / lenSq, 0, 1)
	return segStart + seg * t
end

-- 计算两条线段 (a0,a1) 与 (b0,b1) 的最短平方距离及各自最近点，用于受击期头部胶囊检测
local function SegmentToSegmentClosestPoints(a0: Vector3, a1: Vector3, b0: Vector3, b1: Vector3): (number, Vector3, Vector3)
	local d1 = a1 - a0
	local d2 = b1 - b0
	local r = a0 - b0
	local a = d1:Dot(d1)
	local e = d2:Dot(d2)
	local f = d2:Dot(r)
	local s = 0
	local t = 0
	if a <= 1e-8 and e <= 1e-8 then
		return r:Dot(r), a0, b0
	end
	if a <= 1e-8 then
		s = 0
		t = math.clamp(f / e, 0, 1)
	else
		local c = d1:Dot(r)
		if e <= 1e-8 then
			t = 0
			s = math.clamp(-c / a, 0, 1)
		else
			local b = d1:Dot(d2)
			local denom = a * e - b * b
			if denom > 1e-8 then
				s = math.clamp((b * f - c * e) / denom, 0, 1)
			else
				s = 0
			end
			t = (b * s + f) / e
			if t < 0 then
				t = 0
				s = math.clamp(-c / a, 0, 1)
			elseif t > 1 then
				t = 1
				s = math.clamp((b - c) / a, 0, 1)
			end
		end
	end
	local c1 = a0 + d1 * s
	local c2 = b0 + d2 * t
	local diff = c1 - c2
	return diff:Dot(diff), c1, c2
end

-- 在部件局部空间执行射线-OBB Slab 相交测试，兼容 CanQuery=false 的视觉白膜头部
local function IntersectRayOBB(rayOrigin: Vector3, seg: Vector3, partCFrame: CFrame, partSize: Vector3): (number?, Vector3?, Vector3?)
	local segLen = seg.Magnitude
	if segLen <= 1e-6 then
		return nil, nil, nil
	end
	local localOrigin = partCFrame:PointToObjectSpace(rayOrigin)
	local localSeg = partCFrame:VectorToObjectSpace(seg)
	local half = partSize * 0.5
	local tMin = 0
	local tMax = 1
	local hitNormalLocal = Vector3.zero

	local ox, oy, oz = localOrigin.X, localOrigin.Y, localOrigin.Z
	local dx, dy, dz = localSeg.X, localSeg.Y, localSeg.Z
	local hx, hy, hz = half.X, half.Y, half.Z

	local function TestSlab(o: number, d: number, h: number, axisNormal: Vector3): boolean
		if math.abs(d) < 1e-8 then
			return o >= -h and o <= h
		end
		local invD = 1 / d
		local t1 = (-h - o) * invD
		local t2 = (h - o) * invD
		local nSign = -1
		if t1 > t2 then
			t1, t2 = t2, t1
			nSign = 1
		end
		if t1 > tMin then
			tMin = t1
			hitNormalLocal = axisNormal * nSign
		end
		if t2 < tMax then
			tMax = t2
		end
		return tMin <= tMax
	end

	if not TestSlab(ox, dx, hx, Vector3.xAxis) then
		return nil, nil, nil
	end
	if not TestSlab(oy, dy, hy, Vector3.yAxis) then
		return nil, nil, nil
	end
	if not TestSlab(oz, dz, hz, Vector3.zAxis) then
		return nil, nil, nil
	end
	if tMin < 0 or tMin > 1 then
		return nil, nil, nil
	end
	local worldHit = rayOrigin + seg * tMin
	local worldNormal = if hitNormalLocal.Magnitude > 1e-4
		then partCFrame:VectorToWorldSpace(hitNormalLocal).Unit
		else -seg.Unit
	return tMin * segLen, worldHit, worldNormal
end

local function ComputeHeadDistanceSq(rayOrigin: Vector3, rayEnd: Vector3, candidate: TargetCandidate): (number, Vector3, Vector3)
	local headPos = candidate.headPosition :: Vector3
	local secondary = candidate.secondaryHeadPosition
	if secondary ~= nil then
		return SegmentToSegmentClosestPoints(rayOrigin, rayEnd, headPos, secondary)
	end
	local closestRay = ClosestPointOnSegment(headPos, rayOrigin, rayEnd)
	local diff = closestRay - headPos
	return diff:Dot(diff), closestRay, headPos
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
	local headPos = candidate.headPosition
	local headRadius = candidate.headRadius
	if headPos ~= nil and headRadius ~= nil and headRadius > 0 then
		local edgeBuffer = GameConfig.Combat.Headshot.ClientHeadEdgeBuffer or 0.28
		local bulletBonus = math.min(math.max(0, bulletRadius), 0.15)
		local effectiveRadius = headRadius + edgeBuffer + bulletBonus
		local distSq = ComputeHeadDistanceSq(rayOrigin, rayEnd, candidate)
		return distSq <= effectiveRadius * effectiveRadius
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
	local edgeBuffer = GameConfig.Combat.Headshot.ClientHeadEdgeBuffer or 0.28
	local bulletBonus = math.min(math.max(0, bulletRadius), 0.15)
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
		local headRadiusVal = candidate.headRadius or 0.75
		if candidate.headPosition ~= nil then
			local hp = candidate.headPosition
			local headTop = hp.Y + headRadiusVal + edgeBuffer + 0.5
			if headTop > maxY then
				maxY = headTop
			end
			local hxOff = hp.X - candidate.position.X
			local hzOff = hp.Z - candidate.position.Z
			local headHorizReach = math.sqrt(hxOff * hxOff + hzOff * hzOff) + headRadiusVal + edgeBuffer + 0.2
			if headHorizReach > targetRadius then
				targetRadius = headHorizReach
			end
		end
		if candidate.secondaryHeadPosition ~= nil then
			local sp = candidate.secondaryHeadPosition
			local secTop = sp.Y + headRadiusVal + edgeBuffer + 0.5
			if secTop > maxY then
				maxY = secTop
			end
			local sxOff = sp.X - candidate.position.X
			local szOff = sp.Z - candidate.position.Z
			local secHorizReach = math.sqrt(sxOff * sxOff + szOff * szOff) + headRadiusVal + edgeBuffer + 0.2
			if secHorizReach > targetRadius then
				targetRadius = secHorizReach
			end
		end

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
			local hitDist = tEnter * segLen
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
			local isHeadshot = false
			local resolved = false
			if segLen > 1e-6 then
				-- Priority 1: 真实 Head 部件命中（CanQuery=true 用 Raycast，CanQuery=false 用局部空间 Ray-OBB）
				local headPart = candidate.headPart
				if candidate.allowHeadshot ~= false and headPart ~= nil and headPart.Parent ~= nil then
					if headPart.CanQuery then
						headPartRaycastParams.FilterDescendantsInstances = { headPart }
						local partHit = workspace:Raycast(rayOrigin, seg, headPartRaycastParams)
						if partHit ~= nil then
							hitPos = partHit.Position
							normal = partHit.Normal
							hitDist = partHit.Distance
							isHeadshot = true
							resolved = true
						end
					else
						local obbDist, obbPos, obbNormal = IntersectRayOBB(rayOrigin, seg, headPart.CFrame, headPart.Size)
						if obbDist ~= nil and obbPos ~= nil and obbNormal ~= nil then
							hitPos = obbPos
							normal = obbNormal
							hitDist = obbDist
							isHeadshot = true
							resolved = true
						end
					end
				end
				-- Priority 1.5: 紧凑头球 / 受击头部胶囊（优先于躯干与受击抬手，防止抬手挡掉爆头）
				if not resolved and candidate.allowHeadshot ~= false and candidate.headPosition ~= nil and candidate.headRadius ~= nil and candidate.headRadius > 0 then
					local effectiveRadius = candidate.headRadius + edgeBuffer + bulletBonus
					local distSq, closestRay, closestCap = ComputeHeadDistanceSq(rayOrigin, rayEnd, candidate)
					if distSq <= effectiveRadius * effectiveRadius then
						hitPos = closestRay
						hitDist = (closestRay - rayOrigin).Magnitude
						local capNormal = closestRay - closestCap
						if capNormal.Magnitude > 1e-4 then
							normal = capNormal.Unit
						else
							normal = -moveHoriz
						end
						isHeadshot = true
						resolved = true
					end
				end
				-- Priority 2: 模型躯干/四肢 Raycast（未命中头部/受击胶囊时判定身体部位）
				if not resolved then
					local model = candidate.model
					if model ~= nil and model.Parent ~= nil then
						headPartRaycastParams.FilterDescendantsInstances = { model }
						local modelHit = workspace:Raycast(rayOrigin, seg, headPartRaycastParams)
						if modelHit ~= nil then
							hitPos = modelHit.Position
							normal = modelHit.Normal
							hitDist = modelHit.Distance
							resolved = true
							if candidate.allowHeadshot ~= false then
								if modelHit.Instance.Name == "Head" then
									isHeadshot = true
								elseif candidate.headPosition == nil and candidate.headMinY ~= nil then
									isHeadshot = modelHit.Position.Y >= candidate.headMinY
								else
									isHeadshot = false
								end
							end
						end
					end
				end
			end
			-- Priority 3: 圆柱兜底（仅无 headPosition 且有 headMinY 时按高度判定）
			if not resolved then
				if candidate.allowHeadshot ~= false and candidate.headPosition == nil and candidate.headMinY ~= nil then
					isHeadshot = hitPos.Y >= candidate.headMinY
				else
					isHeadshot = false
				end
			end
			table.insert(results, {
				id = candidate.id,
				distance = hitDist,
				hitPosition = hitPos,
				hitNormal = normal,
				isHeadshot = isHeadshot,
			})
		end
	end
	table.sort(results, function(a: SegmentHitResult, b: SegmentHitResult): boolean
		return a.distance < b.distance
	end)
	return results
end

return BulletHitbox
