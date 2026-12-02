-- 手动丢置弹道：斜抛初速、采样、体积扫掠时刻与 Beam 曲线拟合
--!strict
local Physics = require(script.Parent.PhysicsConfig)
local Types = require(script.Parent.GameTypes)
local Config = Physics.ManualThrow
local Arc = {}
export type Cast = (CFrame, Vector3, Vector3) -> RaycastResult?

function Arc.IsFinite(value: number): boolean
	return value == value and math.abs(value) < math.huge
end

function Arc.IsFiniteVector(value: Vector3): boolean
	return Arc.IsFinite(value.X) and Arc.IsFinite(value.Y) and Arc.IsFinite(value.Z)
end

function Arc.Horizontal(direction: Vector3, fallback: Vector3): Vector3
	local flat = Vector3.new(direction.X, 0, direction.Z)
	if Arc.IsFiniteVector(flat) and flat.Magnitude > 0.001 then
		return flat.Unit
	end
	local safe = Vector3.new(fallback.X, 0, fallback.Z)
	return if safe.Magnitude > 0.001 then safe.Unit else Vector3.zAxis
end

-- 以平地落回出手高度为基准，由水平距离和仰角求初速度。实际落点另由扫掠决定。
function Arc.LaunchVelocity(direction: Vector3, gravity: number): Vector3
	local horizontal = Arc.Horizontal(direction, Vector3.zAxis)
	local angle = math.rad(Config.AngleDegrees)
	local sine = math.sin(angle * 2)
	local speed = if sine > 0.001 and gravity > 0 then math.sqrt(Config.RangeStuds * gravity / sine) else 0
	return horizontal * (speed * math.cos(angle)) + Vector3.yAxis * (speed * math.sin(angle))
end

function Arc.Origin(shoulder: CFrame, direction: Vector3): Vector3
	local horizontal = Arc.Horizontal(direction, shoulder.LookVector)
	return shoulder.Position + horizontal * Config.ForwardStuds + Vector3.yAxis * Config.HeightStuds
end

function Arc.Position(origin: Vector3, velocity: Vector3, gravity: number, time: number): Vector3
	return origin + velocity * time - Vector3.yAxis * gravity * time * time / 2
end

function Arc.Velocity(velocity: Vector3, gravity: number, time: number): Vector3
	return velocity - Vector3.yAxis * gravity * time
end

function Arc.VisualFlight(progress: number, duration: number): (number, number)
	local t = math.clamp(progress, 0, 1)
	local phase = math.sin(math.pi * t) * math.clamp(duration / 0.24, 0, 1)
	local roll = math.clamp((t - 0.10) / 0.66, 0, 1)
	local angle = if duration >= 0.24 then 2 * math.pi * roll * roll * (3 - 2 * roll)
		else math.rad(30) * phase * math.sin(2 * math.pi * t)
	return phase, angle
end

Arc.VisualBounceSeconds = 0.25

function Arc.VisualBounce(elapsed: number): number
	local t = math.clamp(elapsed / Arc.VisualBounceSeconds, 0, 1)
	if t == 1 then return 0 end
	return math.sin(math.pi * t) * (1 - t) * 0.22
end

-- 圆柱轴向为局部 X。把轴向对准表面法线后，落点圈贴在真实命中面上。
function Arc.RingCFrame(position: Vector3, normal: Vector3): CFrame
	local axis = if normal.Magnitude > 0.001 then normal.Unit else Vector3.yAxis
	local reference = if math.abs(axis:Dot(Vector3.yAxis)) < 0.999 then Vector3.yAxis else Vector3.xAxis
	local yVector = axis:Cross(reference).Unit
	local zVector = axis:Cross(yVector).Unit
	return CFrame.fromMatrix(position + axis * Config.RingLiftStuds, axis, yVector, zVector)
end

-- 交出物理前削掉朝地面的速度，避免刚体速度把白膜打穿地板。
function Arc.LimitDrop(velocity: Vector3): Vector3
	local drop = Config.SettleDropSpeed
	if velocity.Y >= -drop then
		return velocity
	end
	return Vector3.new(velocity.X, -drop, velocity.Z)
end

function Arc.FirstHit(solid: RaycastResult?, baffle: RaycastResult?): RaycastResult?
	if baffle and (not solid or baffle.Distance < solid.Distance) then
		return baffle
	end
	return solid
end

-- 忽略斜坡和门头底面。竖直墙命中后从扫掠中心向墙外退让，再找下方地面。
function Arc.WallLanding(center: Vector3, normal: Vector3, castFloor: (Vector3, Vector3) -> RaycastResult?): (Vector3, Vector3?)
	if math.abs(normal.Y) > 0.2 then return center, nil end
	local away = Vector3.new(normal.X, 0, normal.Z).Unit
	local offset = center + away * Config.WallClearanceStuds
	local floor = castFloor(offset, -Vector3.yAxis * Config.WallFloorProbeStuds)
	if floor and floor.Normal.Y > 0.5 then
		return floor.Position + Vector3.yAxis * (Config.SweepSize.Y * 0.5 + Config.GroundGapStuds), floor.Position
	end
	return offset, nil
end

-- 返回扫掠中心、命中表面的位置、法线及实例。弧长或时长用尽时没有命中信息。
function Arc.Sweep(origin: Vector3, velocity: Vector3, gravity: number, step: number, limit: number, size: Vector3, cast: Cast, maxLength: number?): (number, Vector3, Vector3?, Vector3?, Instance?)
	local cap = if maxLength and maxLength > 0 then maxLength else Config.MaxArcStuds
	local last = origin
	local elapsed = 0
	local traveled = 0
	local stride = math.max(step, 1 / 240)
	while elapsed < limit - 1e-5 and traveled < cap - 1e-4 do
		local time = math.min(elapsed + stride, limit)
		local point = Arc.Position(origin, velocity, gravity, time)
		local delta = point - last
		local segment = delta.Magnitude
		if segment > 1e-5 then
			local remain = cap - traveled
			local used = math.min(segment, remain)
			local probe = if used < segment - 1e-5 then delta.Unit * used else delta
			local hit = cast(CFrame.new(last), size, probe)
			if hit then
				local alpha = math.clamp(hit.Distance / used, 0, 1)
				local axis = hit.Normal
				local lift = if axis.Magnitude > 0.001 then axis.Unit else Vector3.yAxis
				local portion = used / segment
				return elapsed + (time - elapsed) * portion * alpha, last + probe * alpha + lift * Config.GroundGapStuds, hit.Position, lift, hit.Instance
			end
			traveled += used
			if used < segment - 1e-5 then
				return elapsed + (time - elapsed) * (used / segment), last + probe, nil
			end
		end
		last = point
		elapsed = time
	end
	return elapsed, last, nil
end

function Arc.SweepBounce(
	origin: Vector3,
	velocity: Vector3,
	gravity: number,
	step: number,
	limit: number,
	size: Vector3,
	cast: Cast,
	maxBounces: number?,
	isChuteWall: ((Vector3, Vector3) -> boolean)?,
	chuteDropStart: ((Vector3) -> Vector3)?
): ({ Types.TossSegment }, number, Vector3, Vector3?, Instance?, boolean)
	local segments: { Types.TossSegment } = {}
	local curOrigin = origin
	local curVel = velocity
	local elapsedTotal = 0
	local remainTime = math.max(limit, 0.05)
	local bouncesLeft = math.max(0, maxBounces or Physics.CageStack.MaxBounces or 2)
	local lastNormal: Vector3? = nil
	local lastInstance: Instance? = nil
	local hitChuteWall = false
	local finalPos = origin

	for _ = 0, bouncesLeft do
		if remainTime <= 1e-4 then
			break
		end
		local segDuration, landing, hitPos, hitNormal, hitInstance = Arc.Sweep(curOrigin, curVel, gravity, step, remainTime, size, cast)
		table.insert(segments, {
			from = curOrigin,
			velocity = curVel,
			started = elapsedTotal,
			duration = segDuration,
		})
		elapsedTotal += segDuration
		remainTime -= segDuration
		finalPos = landing
		lastNormal = hitNormal
		lastInstance = hitInstance

		if not hitNormal or not hitPos then
			break
		end
		if isChuteWall and isChuteWall(hitPos, hitNormal) then
			hitChuteWall = true
			if chuteDropStart then
				finalPos = chuteDropStart(landing)
			end
			break
		end
		if math.abs(hitNormal.Y) > 0.35 or bouncesLeft == 0 then
			break
		end
		local n = hitNormal.Unit
		local hitVel = Arc.Velocity(curVel, gravity, segDuration)
		local vn = n * hitVel:Dot(n)
		local vt = hitVel - vn
		local bounced = vt * Physics.CageStack.BounceTangentRetention - vn * Physics.CageStack.BounceNormalRestitution
		if bounced.Y > 8 then
			bounced = Vector3.new(bounced.X, 8, bounced.Z)
		end
		curOrigin = landing + n * 0.15
		curVel = bounced
		if curVel.Magnitude < 2.0 then
			break
		end
		bouncesLeft -= 1
	end

	return segments, elapsedTotal, finalPos, lastNormal, lastInstance, hitChuteWall
end

function Arc.SampleSegments(segments: { Types.TossSegment }, elapsed: number, gravity: number): (Vector3, Vector3, Vector3)
	local count = #segments
	if count == 0 then
		return Vector3.zero, Vector3.zero, Vector3.zero
	end
	local t = math.max(0, elapsed)
	for i = 1, count do
		local seg = segments[i]
		local segEnd = seg.started + seg.duration
		if t <= segEnd or i == count then
			local localT = math.clamp(t - seg.started, 0, seg.duration)
			local pos = Arc.Position(seg.from, seg.velocity, gravity, localT)
			local vel = Arc.Velocity(seg.velocity, gravity, localT)
			return pos, vel, Vector3.new(0, -gravity, 0)
		end
	end
	local last = segments[count]
	return Arc.Position(last.from, last.velocity, gravity, last.duration), Vector3.zero, Vector3.zero
end

-- 屏幕上方为镜头水平前方。死区内返回空，由调用方决定轻点或取消。
function Arc.StickDirection(vector: Vector2, forward: Vector3): Vector3?
	if vector.Magnitude <= Config.StickDeadzone then
		return nil
	end
	local look = Arc.Horizontal(forward, Vector3.zAxis)
	return (look * vector.Y + look:Cross(Vector3.yAxis) * vector.X).Unit
end

local function TangentFrame(position: Vector3, tangent: Vector3): CFrame
	local right = if tangent.Magnitude > 0 then tangent.Unit else Vector3.xAxis
	local up = if math.abs(right:Dot(Vector3.yAxis)) > 0.999 then Vector3.zAxis else Vector3.yAxis
	local back = right:Cross(up).Unit
	return CFrame.fromMatrix(position, right, back:Cross(right).Unit, back)
end

function Arc.BeamCurve(origin: Vector3, velocity: Vector3, gravity: number, duration: number): (CFrame, CFrame, number, number)
	local span = math.max(duration, 0)
	local finish = origin + velocity * span - Vector3.yAxis * gravity * span * span / 2
	local endVelocity = velocity - Vector3.yAxis * gravity * span
	return TangentFrame(origin, velocity), TangentFrame(finish, endVelocity), velocity.Magnitude * span / 3, endVelocity.Magnitude * span / 3
end

-- 存放池水平范围不含外扩边距，高度只到围墙顶。
function Arc.InsidePoolStrict(floor: CFrame, floorSize: Vector3, position: Vector3, wallHeight: number): boolean
	local localPosition = floor:PointToObjectSpace(position)
	local half = floorSize * 0.5
	return math.abs(localPosition.X) <= half.X
		and math.abs(localPosition.Z) <= half.Z
		and localPosition.Y >= -half.Y
		and localPosition.Y <= half.Y + wallHeight
end

-- 第二个返回值表示需要向抛掷者提示池已满。
function Arc.Landing(inStrict: boolean, painted: boolean, count: number, capacity: number?): (string, boolean)
	if inStrict and not painted and (capacity == nil or capacity <= 0 or count < capacity) then
		return "Pool", false
	end
	if inStrict and not painted then
		return "Ground", true
	end
	return "Ground", false
end

-- 只接收井口三面向内的墙面。门所在的负 Z 边是站立区。
function Arc.IsChuteWall(opening: CFrame, size: Vector3, point: Vector3, normal: Vector3): boolean
	local p = opening:PointToObjectSpace(point)
	local n = opening:VectorToObjectSpace(normal)
	local half = size * 0.5
	local tolerance = 0.8
	if p.Y < -half.Y or p.Y > Config.ChuteWallCatchHeight or math.abs(n.Y) > 0.2 then
		return false
	end
	local side = math.abs(p.Z) <= half.Z + tolerance
		and ((n.X > 0.8 and math.abs(p.X + half.X) <= tolerance) or (n.X < -0.8 and math.abs(p.X - half.X) <= tolerance))
	local back = n.Z < -0.8 and math.abs(p.Z - half.Z) <= tolerance and math.abs(p.X) <= half.X + tolerance
	return side or back
end

function Arc.ChuteDropStart(opening: CFrame, size: Vector3, position: Vector3): Vector3
	local point = opening:PointToObjectSpace(position)
	local limitX = math.max(0, size.X * 0.5 - Config.ChuteDropInsetStuds)
	local limitZ = math.max(0, size.Z * 0.5 - Config.ChuteDropInsetStuds)
	return opening:PointToWorldSpace(Vector3.new(math.clamp(point.X, -limitX, limitX), point.Y, math.clamp(point.Z, -limitZ, limitZ)))
end

function Arc.DropDuration(from: Vector3, target: Vector3, gravity: number): number
	if gravity <= 0 then return 0 end
	return math.sqrt(2 * math.max(0, from.Y - target.Y) / gravity)
end

function Arc.DropPosition(from: Vector3, target: Vector3, gravity: number, elapsed: number): Vector3
	if gravity <= 0 then return target end
	return Vector3.new(from.X, math.max(target.Y, from.Y - gravity * math.max(0, elapsed) ^ 2 / 2), from.Z)
end

-- 判定落点是否位于地下 FastChuteLanding 缓冲垫及堆叠高度范围内。
function Arc.InsideChuteLanding(landing: CFrame, landingSize: Vector3, position: Vector3, stackHeight: number?): boolean
	local landLocal = landing:PointToObjectSpace(position)
	local landHalf = landingSize * 0.5
	return math.abs(landLocal.X) <= landHalf.X + 0.45
		and math.abs(landLocal.Z) <= landHalf.Z + 0.45
		and landLocal.Y >= -landHalf.Y - 0.5
		and landLocal.Y <= landHalf.Y + (stackHeight or Physics.ChuteStackHeight)
end

-- 判定落点是否位于 NewShop_Noodles 井口竖井或地下 FastChuteLanding 缓冲垫内。
function Arc.InsideChute(opening: CFrame, openingSize: Vector3, landing: CFrame, landingSize: Vector3, position: Vector3, wallHeight: number?): boolean
	local openLocal = opening:PointToObjectSpace(position)
	local openHalf = openingSize * 0.5
	local relLandingY = opening:PointToObjectSpace(landing.Position).Y
	local shaftBottom = math.clamp(relLandingY - landingSize.Y * 0.5 - 0.5, -30, -2)
	if math.abs(openLocal.X) <= openHalf.X + 0.35
		and math.abs(openLocal.Z) <= openHalf.Z + 0.35
		and openLocal.Y >= shaftBottom
		and openLocal.Y <= openHalf.Y + 3.5
	then
		return true
	end
	return Arc.InsideChuteLanding(landing, landingSize, position, wallHeight)
end

-- 统一斜抛落点分类：Pool（手动池） / Chute（A00 快速通道） / Ground。
function Arc.CanStoreThrow(unlockedA00: boolean, inPool: boolean, inChute: boolean, painted: boolean, poolCount: number, poolCapacity: number?): (string, boolean)
	if painted then
		return "Ground", false
	end
	if inPool then
		return Arc.Landing(true, false, poolCount, poolCapacity)
	end
	if unlockedA00 and inChute then
		return "Chute", false
	end
	return "Ground", false
end

return Arc
