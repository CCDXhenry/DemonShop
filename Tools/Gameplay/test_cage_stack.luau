-- 存放池与落料区 2.5D 高度场堆叠、抽底塌落与分段反弹弹道离线测试
--!strict
local R = require("@lune/roblox")
local Vector3, CFrame = R.Vector3, R.CFrame
local Physics = require("./PhysicsConfig")
local CageGeometry = require("./CageGeometry")
local Rules = require("./CageStackRules")
local ThrowArc = require("./ThrowArc")

local space: Rules.StackSpace = {
	floorFrame = CFrame.new(10, 0, -20),
	floorSize = Vector3.new(18, 2, 14),
	inset = Physics.Cage.PoolWallInset,
	maxStackHeight = Physics.PoolStackHeight,
}

local nodes: { Rules.StackNode } = {}
local innerX, innerZ = CageGeometry.InnerHalfSize(space.floorSize, space.inset)
local floorTop = space.floorSize.Y * 0.5

-- 1) 连续放入 30 具白膜：校验边界安全、堆高限制与分层堆叠
for i = 1, 30 do
	local id = "body-" .. tostring(i)
	local node, cf = Rules.PlaceNode(space, nodes, id, i * 17 + 3, nil, { Vector3.new(10, 1.5, -20) })
	table.insert(nodes, node)
	assert(math.abs(node.localX) <= innerX - Physics.Cage.BodyEdgeMargin + 1e-4, "node X outside safe bounds")
	assert(math.abs(node.localZ) <= innerZ - Physics.Cage.BodyEdgeMargin + 1e-4, "node Z outside safe bounds")
	assert(node.baseY >= floorTop - 1e-4, "node baseY below floor")
	assert(node.topY <= floorTop + space.maxStackHeight + 1.5, "node topY exceeded stack cap")
	assert(cf.Position.Y > space.floorFrame.Position.Y, "world slot above floor")
	if node.layer == 0 then
		assert(node.tiltX == 0 and node.tiltZ == 0, "floor-layer node must lie flat without random tilt")
	end
end

-- 1b) 世界重力 -Y 自然下垂与防穿地求解校验 + RegisterLandedNode 登记抽底塌落校验
local floorWorldY = space.floorFrame.Position.Y + floorTop
local flatLimbDir = Rules.SolveGravityDrapeDirection(Vector3.new(0.4, 0.7, 0.8), floorWorldY + 0.3, floorWorldY, 1.0, 0.3, 0.92, true)
assert(flatLimbDir.Y <= 0.05 and flatLimbDir.Y >= -0.15, "floor limb direction must lie flat along ground and never point skyward")
local raisedLimbDir = Rules.SolveGravityDrapeDirection(Vector3.new(0.4, 0.6, 0.8), floorWorldY + 2.5, floorWorldY, 1.0, 0.3, 0.92, true)
assert(raisedLimbDir.Y < -0.5, "elevated limb must drape strongly downward along -Y gravity")
local flightLimbDir = Rules.SolveGravityDrapeDirection(Vector3.new(0, 0.1, 1), floorWorldY + 6.0, floorWorldY, 1.0, 0.3, 0.9, false)
assert(flightLimbDir.Y < -0.3, "in-flight limb must trail downward under gravity")

local landedNodes: { Rules.StackNode } = {}
local baseLanded, _ = Rules.PlaceNode(space, landedNodes, "landed-base", 201, space.floorFrame:PointToWorldSpace(Vector3.new(0, 2, 0)))
table.insert(landedNodes, baseLanded)
local manualWorldPos = space.floorFrame:PointToWorldSpace(Vector3.new(0.1, baseLanded.topY + Physics.CageStack.CenterOffsetY + 0.1, 0.1))
local landedTop = Rules.RegisterLandedNode(space, landedNodes, "manual-top", 202, manualWorldPos, CFrame.new(manualWorldPos))
assert(landedTop.layer >= 1 and landedTop.baseY > baseLanded.baseY, "RegisterLandedNode captures elevated layer for manual ragdoll")
local landedUpdates = Rules.RemoveAndCollapse(space, landedNodes, "landed-base", 50)
assert(#landedUpdates == 1 and landedUpdates[1].id == "manual-top" and landedUpdates[1].to.Position.Y < landedUpdates[1].from.Position.Y, "removing support under landed manual body triggers collapse")

-- 2) 指定局部区域叠高 3 层并抽走最底层中心节点，验证上方重合节点塌落而远端节点不动
local towerNodes: { Rules.StackNode } = {}
local baseNode, _ = Rules.PlaceNode(space, towerNodes, "bottom", 101, space.floorFrame:PointToWorldSpace(Vector3.new(0, 2, 0)))
table.insert(towerNodes, baseNode)
local midNode, _ = Rules.PlaceNode(space, towerNodes, "middle", 102, space.floorFrame:PointToWorldSpace(Vector3.new(0.2, 4, 0.1)))
table.insert(towerNodes, midNode)
local topNode, _ = Rules.PlaceNode(space, towerNodes, "top", 103, space.floorFrame:PointToWorldSpace(Vector3.new(-0.1, 6, -0.1)))
table.insert(towerNodes, topNode)
local farNode, _ = Rules.PlaceNode(space, towerNodes, "far", 104, space.floorFrame:PointToWorldSpace(Vector3.new(4.5, 2, 3.0)))
table.insert(towerNodes, farNode)

assert(midNode.baseY > baseNode.baseY + 0.5, "middle node stacked above bottom")
assert(topNode.baseY > midNode.baseY + 0.5, "top node stacked above middle")
assert(math.abs(farNode.baseY - floorTop) < 1e-4, "far node rests on floor")

local updates = Rules.RemoveAndCollapse(space, towerNodes, "bottom", 100)
local updatedMap: { [string]: Rules.CollapseUpdate } = {}
for _, upd in updates do
	updatedMap[upd.id] = upd
end
assert(updatedMap["middle"] ~= nil, "middle node must collapse after bottom removed")
assert(updatedMap["top"] ~= nil, "top node must collapse after middle collapses")
assert(updatedMap["far"] == nil, "unrelated far node must not move")
assert(updatedMap["middle"].to.Position.Y < updatedMap["middle"].from.Position.Y, "middle collapsed downward")
assert(updatedMap["top"].to.Position.Y < updatedMap["top"].from.Position.Y, "top collapsed downward")

-- 3) 确定性瘫软姿态种子校验：同种子一致、不同种子存在差异且全部在 Joint 限位内
local poseA1 = Rules.RestJointAngles(42)
local poseA2 = Rules.RestJointAngles(42)
local poseB = Rules.RestJointAngles(999)
local diffCount = 0
for name, vecA in poseA1 do
	local vecA2 = poseA2[name]
	local vecB = poseB[name]
	assert(vecA2 == vecA, "same seed must yield identical pose at " .. name)
	if (vecA - vecB).Magnitude > 1e-3 then
		diffCount += 1
	end
end
assert(diffCount >= 4, "different seeds should produce distinct limb poses")

-- 4) 分段解析反弹扫掠与采样连续性校验
local castCount = 0
local function MockWallAndFloorCast(frame: CFrame, _size: Vector3, delta: Vector3): RaycastResult?
	castCount += 1
	local p0 = frame.Position
	local p1 = p0 + delta
	if p0.Z < 10 and p1.Z >= 10 then
		local alpha = (10 - p0.Z) / math.max(delta.Z, 1e-5)
		return ({
			Position = p0 + delta * alpha,
			Normal = Vector3.new(0, 0, -1),
			Distance = delta.Magnitude * alpha,
			Instance = nil,
		} :: any) :: RaycastResult
	end
	if p0.Y > 0 and p1.Y <= 0 then
		local alpha = p0.Y / math.max(-delta.Y, 1e-5)
		return ({
			Position = p0 + delta * alpha,
			Normal = Vector3.new(0, 1, 0),
			Distance = delta.Magnitude * alpha,
			Instance = nil,
		} :: any) :: RaycastResult
	end
	return nil
end

local segs, totalDur, finalPos, finalNorm = ThrowArc.SweepBounce(
	Vector3.new(0, 4, 4),
	Vector3.new(0, 8, 18),
	35,
	1 / 40,
	2.0,
	Vector3.new(2, 1.2, 2),
	MockWallAndFloorCast,
	2
)
assert(#segs >= 2, "must record bounce segment off vertical wall")
assert(finalNorm ~= nil and finalNorm.Y > 0.9, "must settle on floor after wall bounce")
assert(finalPos.Z < 10, "reflected landing must stay in front of wall")
local pMid, vMid = ThrowArc.SampleSegments(segs, totalDur * 0.5, 35)
assert(ThrowArc.IsFiniteVector(pMid) and ThrowArc.IsFiniteVector(vMid), "sampled segment state must be finite")

-- 5) 快速通道跨层两段式抛掷轨迹校验（楼上入洞口 + 竖井下坠）
local openingCF = CFrame.new(-58.8, 21.4, -28.75)
local openingSize = Vector3.new(18, 1, 13.5)
local downTarget = Vector3.new(-58.8, 2.2, -28.5)
local margin = Physics.Cage.BodyEdgeMargin + 0.4
assert(Rules.ComputeChuteOpeningWaypoint(openingCF, openingSize, Vector3.new(-58.8, 3.0, -30.0), downTarget, margin) == nil, "lower-floor origin skips upstairs chute waypoint")
local waypoint = Rules.ComputeChuteOpeningWaypoint(openingCF, openingSize, Vector3.new(-53.6, 23.5, -37.25), downTarget, margin)
assert(waypoint ~= nil, "upstairs origin computes chute opening waypoint")
local openPos = waypoint :: Vector3
assert(math.abs(openPos.Y - (openingCF.Position.Y + openingSize.Y * 0.5 + 0.4)) < 1e-4, "waypoint sits right above opening")
local dropSeconds = Rules.ComputeChuteDropSeconds(openPos, downTarget, Physics.PoolDropSpeed, 196.2)
local totalChuteDur = Physics.PoolTossSeconds + dropSeconds
local arcMidPos, _, stage1Mid = Rules.SampleChuteTwoStagePosition(
	Vector3.new(-53.6, 23.5, -37.25),
	openPos,
	downTarget,
	Physics.PoolTossSeconds * 0.5,
	Physics.PoolTossSeconds,
	totalChuteDur,
	Physics.PoolTossArcHeight,
	Physics.PoolDropSpeed,
	196.2
)
assert(stage1Mid == 1 and arcMidPos.Y > openPos.Y + 1.5, "stage 1 arc must stay well above upstairs floor and opening")
local atOpeningPos, _, stage2Start = Rules.SampleChuteTwoStagePosition(
	Vector3.new(-53.6, 23.5, -37.25),
	openPos,
	downTarget,
	Physics.PoolTossSeconds,
	Physics.PoolTossSeconds,
	totalChuteDur,
	Physics.PoolTossArcHeight,
	Physics.PoolDropSpeed,
	196.2
)
assert(stage2Start == 2 and (atOpeningPos - openPos).Magnitude < 1e-3, "stage 2 begins directly at opening waypoint")
local finalChutePos, dropVel, stage2End = Rules.SampleChuteTwoStagePosition(
	Vector3.new(-53.6, 23.5, -37.25),
	openPos,
	downTarget,
	totalChuteDur,
	Physics.PoolTossSeconds,
	totalChuteDur,
	Physics.PoolTossArcHeight,
	Physics.PoolDropSpeed,
	196.2
)
assert(stage2End == 2 and (finalChutePos - downTarget).Magnitude < 1e-3 and dropVel.Y < -Physics.PoolDropSpeed, "stage 2 reaches landing slot vertically")

print("PASS: 2.5D cage stack, local collapse, deterministic limb poses, and bounce sweep")
