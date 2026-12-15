-- 客户端池内白膜事件驱动二阶阻尼弹簧四肢控制器：世界重力自然下垂、池底防穿模、静止零开销休眠与 LOD 预算
--!strict
local Shared = script.Parent.Parent.Parent.Shared
local Physics = require(Shared.PhysicsConfig)
local CageStackRules = require(Shared.CageStackRules)
local Adapter = require(script.Parent.JointAdapter)
local Spring = require(script.Parent.Spring)

local LimbSpring = {}

local CoreJointOrder = {
	"Root",
	"Waist",
	"Neck",
	"LeftShoulder",
	"LeftElbow",
	"LeftWrist",
	"RightShoulder",
	"RightElbow",
	"RightWrist",
	"LeftHip",
	"LeftKnee",
	"LeftAnkle",
	"RightHip",
	"RightKnee",
	"RightAnkle",
}

local DrivenJoints: { [string]: boolean } = {
	Waist = true,
	Neck = true,
	LeftShoulder = true,
	LeftElbow = true,
	RightShoulder = true,
	RightElbow = true,
	LeftHip = true,
	LeftKnee = true,
	RightHip = true,
	RightKnee = true,
}

local DrapeStrengthByJoint: { [string]: number } = {
	Neck = 0.55,
	LeftShoulder = 0.92,
	LeftElbow = 0.96,
	LeftWrist = 0.85,
	RightShoulder = 0.92,
	RightElbow = 0.96,
	RightWrist = 0.85,
	LeftHip = 0.88,
	LeftKnee = 0.96,
	LeftAnkle = 0.85,
	RightHip = 0.88,
	RightKnee = 0.96,
	RightAnkle = 0.85,
}

local PrimaryLodJoints: { [string]: boolean } = {
	Waist = true,
	Neck = true,
	LeftShoulder = true,
	RightShoulder = true,
	LeftHip = true,
	RightHip = true,
}

local JointChainWeights: { [string]: { gain: number, side: number } } = {
	Waist = { gain = 0.25, side = 0 },
	Neck = { gain = 0.55, side = 0 },
	LeftShoulder = { gain = 0.85, side = -1 },
	LeftElbow = { gain = 1.15, side = -1 },
	RightShoulder = { gain = 0.85, side = 1 },
	RightElbow = { gain = 1.15, side = 1 },
	LeftHip = { gain = 0.72, side = -1 },
	LeftKnee = { gain = 1.05, side = -1 },
	RightHip = { gain = 0.72, side = 1 },
	RightKnee = { gain = 1.05, side = 1 },
}

export type FKNode = {
	name: string,
	joint: Adapter.Joint,
	parentPart: BasePart,
	spring: Spring.State?,
	restAngle: Vector3,
	spreadRot: CFrame,
	family: string,
	isPrimaryLod: boolean,
	drapeStrength: number,
	boneLocalDir: Vector3,
	boneLength: number,
	limbRadius: number,
}

export type Controller = {
	root: BasePart,
	nodes: { FKNode },
	byName: { [string]: FKNode },
	sleeping: boolean,
	wakeUntil: number,
	poseSeed: number,
}

local SpringCfg = Physics.CageSpring

local function ClampAngleToJoint(family: string, angle: Vector3): Vector3
	local limit = Physics.Joints[family]
	if not limit then
		return angle
	end
	local cone = math.rad(limit.cone) * 0.95
	return Vector3.new(
		math.clamp(angle.X, -cone, cone),
		math.clamp(angle.Y, math.rad(limit.lower) * 0.95, math.rad(limit.upper) * 0.95),
		math.clamp(angle.Z, -cone, cone)
	)
end

local function JointFamily(name: string): string
	if name == "Waist" then return "Waist"
	elseif name == "Neck" then return "Neck"
	elseif string.find(name, "Shoulder", 1, true) then return "Shoulder"
	elseif string.find(name, "Elbow", 1, true) then return "Elbow"
	elseif string.find(name, "Wrist", 1, true) then return "Wrist"
	elseif string.find(name, "Hip", 1, true) then return "Hip"
	elseif string.find(name, "Knee", 1, true) then return "Knee"
	elseif string.find(name, "Ankle", 1, true) then return "Ankle"
	end
	return "Shoulder"
end

local function SafeFromRotationBetween(fromVec: Vector3, toVec: Vector3): CFrame
	local dot = fromVec:Dot(toVec)
	if dot >= 0.9999 then
		return CFrame.identity
	end
	if dot <= -0.9999 then
		local ortho = if math.abs(fromVec.X) < 0.9 then Vector3.xAxis else Vector3.zAxis
		local axis = fromVec:Cross(ortho).Unit
		return CFrame.fromAxisAngle(axis, math.pi)
	end
	return CFrame.fromRotationBetweenVectors(fromVec, toVec)
end

local function ClampRotationToCone(rot: CFrame, maxAngle: number): CFrame
	local axis, angle = rot:ToAxisAngle()
	local absAngle = math.abs(angle)
	if absAngle <= maxAngle or axis.Magnitude < 1e-4 then
		return rot
	end
	return CFrame.fromAxisAngle(axis, if angle >= 0 then maxAngle else -maxAngle)
end

local function ComputeDrapeRotation(node: FKNode, parentCF: CFrame, floorTopY: number, allowFloorClamp: boolean): CFrame
	if node.drapeStrength <= 0 then
		return node.spreadRot
	end
	local jointWorld = parentCF * node.joint.c0
	local baseWorldDir = (jointWorld * node.spreadRot):VectorToWorldSpace(node.boneLocalDir)
	local desiredWorldDir = CageStackRules.SolveGravityDrapeDirection(
		baseWorldDir,
		jointWorld.Position.Y,
		floorTopY,
		node.boneLength,
		node.limbRadius,
		node.drapeStrength,
		allowFloorClamp
	)
	local desiredLocalDir = jointWorld:VectorToObjectSpace(desiredWorldDir)
	if desiredLocalDir.Magnitude < 1e-4 then
		return node.spreadRot
	end
	desiredLocalDir = desiredLocalDir.Unit
	local spreadLocalDir = node.spreadRot:VectorToWorldSpace(node.boneLocalDir).Unit
	local drapeRot = SafeFromRotationBetween(spreadLocalDir, desiredLocalDir) * node.spreadRot
	local limit = Physics.Joints[node.family]
	if limit then
		drapeRot = ClampRotationToCone(drapeRot, math.rad(limit.cone) * 0.98)
	end
	return drapeRot
end

local function ApplyFK(
	rootCFrame: CFrame,
	nodes: { FKNode },
	floorTopY: number,
	allowFloorClamp: boolean,
	useSprings: boolean,
	primaryOnly: boolean
): ()
	for _, node in nodes do
		local joint = node.joint
		local parentCF = if joint.parent == joint.child then rootCFrame else node.parentPart.CFrame
		local baseRot = ComputeDrapeRotation(node, parentCF, floorTopY, allowFloorClamp)
		local totalRot = baseRot
		if useSprings and node.spring then
			if not primaryOnly or node.isPrimaryLod then
				local offset = ClampAngleToJoint(node.family, node.spring.Position)
				totalRot = baseRot * CFrame.fromEulerAnglesYXZ(offset.X, offset.Y, offset.Z)
			end
		end
		joint.child.CFrame = parentCF * joint.c0 * totalRot * joint.c1:Inverse()
	end
end

function LimbSpring.Create(root: BasePart, joints: Adapter.Map, poseSeed: number): Controller
	local restAngles = CageStackRules.RestJointAngles(poseSeed)
	local nodes: { FKNode } = {}
	local byName: { [string]: FKNode } = {}

	for _, name in CoreJointOrder do
		local joint = joints[name]
		if not joint then
			continue
		end
		local family = JointFamily(name)
		local rest = restAngles[name] or Vector3.zero
		local spring: Spring.State? = nil
		if DrivenJoints[name] then
			local created = Spring.new(
				SpringCfg.FrequencyHz,
				SpringCfg.DampingRatio,
				SpringCfg.MaximumAngle,
				SpringCfg.MaximumSpeed
			)
			created:Reset(Vector3.zero)
			spring = created
		end

		local boneOffset = -joint.c1.Position
		local boneLocalDir = if boneOffset.Magnitude > 1e-3
			then boneOffset.Unit
			elseif name == "Neck" then Vector3.yAxis
			else -Vector3.yAxis
		local size = joint.child.Size
		local boneLength = math.max(size.Y, boneOffset.Magnitude * 2, 0.35)
		local limbRadius = math.min(size.X, size.Z) * 0.5

		local fkNode: FKNode = {
			name = name,
			joint = joint,
			parentPart = joint.parent,
			spring = spring,
			restAngle = rest,
			spreadRot = CFrame.fromEulerAnglesYXZ(rest.X, rest.Y, rest.Z),
			family = family,
			isPrimaryLod = PrimaryLodJoints[name] == true,
			drapeStrength = DrapeStrengthByJoint[name] or 0,
			boneLocalDir = boneLocalDir,
			boneLength = boneLength,
			limbRadius = limbRadius,
		}
		table.insert(nodes, fkNode)
		byName[name] = fkNode
	end

	return {
		root = root,
		nodes = nodes,
		byName = byName,
		sleeping = true,
		wakeUntil = 0,
		poseSeed = poseSeed,
	}
end

function LimbSpring.ApplyFlightExcitation(ctrl: Controller, localAccel: Vector3, localVel: Vector3, spin: Vector3): ()
	local accelPitch = math.clamp(-localAccel.Z * 0.015 - localVel.Y * 0.018, -0.68, 0.68)
	local accelRoll = math.clamp(localAccel.X * 0.015, -0.52, 0.52)
	local spinPitch = math.clamp(spin.X * 0.065, -0.55, 0.55)
	for _, node in ctrl.nodes do
		local spring = node.spring
		if not spring then
			continue
		end
		local weight = JointChainWeights[node.name]
		if weight then
			local target = ClampAngleToJoint(
				node.family,
				Vector3.new(
					(accelPitch + spinPitch) * weight.gain,
					weight.side * spin.Y * 0.045,
					accelRoll * weight.gain + weight.side * 0.22 * weight.gain
				)
			)
			spring.Target = target
			spring.Sleeping = false
		end
	end
	ctrl.sleeping = false
end

function LimbSpring.InjectImpact(ctrl: Controller, strength: number, seed: number, nowClock: number): ()
	local power = math.clamp(strength, 0.1, 2.0)
	for index, node in ctrl.nodes do
		local spring = node.spring
		if not spring then
			continue
		end
		spring.Target = Vector3.zero
		local weight = JointChainWeights[node.name]
		local gain = if weight then weight.gain else 0.6
		local side = if weight then weight.side else 0
		local rx = CageStackRules.HashUnit(seed, index * 7 + 1)
		local ry = CageStackRules.HashUnit(seed, index * 7 + 2)
		local rz = CageStackRules.HashUnit(seed, index * 7 + 3)
		local impulse = Vector3.new(
			(4.8 + rx * 3.8) * power * gain,
			ry * 2.4 * power * gain,
			(side * 3.2 + rz * 3.0) * power * gain
		)
		spring:Impulse(impulse)
	end
	ctrl.sleeping = false
	ctrl.wakeUntil = nowClock + SpringCfg.MaxWakeSeconds
end

function LimbSpring.SnapToRest(ctrl: Controller, rootCFrame: CFrame, floorTopY: number?, inFlight: boolean?): ()
	ctrl.root.CFrame = rootCFrame
	for _, node in ctrl.nodes do
		local spring = node.spring
		if spring then
			spring:Reset(Vector3.zero)
		end
	end
	local topY = floorTopY or (rootCFrame.Position.Y - 1.5)
	ApplyFK(rootCFrame, ctrl.nodes, topY, inFlight ~= true, false, false)
	ctrl.sleeping = true
end

function LimbSpring.Step(
	ctrl: Controller,
	rootCFrame: CFrame,
	dt: number,
	lod: number,
	nowClock: number,
	floorTopY: number?,
	inFlight: boolean?,
	forceWake: boolean?
): boolean
	ctrl.root.CFrame = rootCFrame
	local topY = floorTopY or (rootCFrame.Position.Y - 1.5)
	if lod >= 2 or (not forceWake and ctrl.wakeUntil > 0 and nowClock >= ctrl.wakeUntil) then
		LimbSpring.SnapToRest(ctrl, rootCFrame, topY, inFlight)
		return false
	end

	local primaryOnly = lod == 1
	local anyAwake = false
	for _, node in ctrl.nodes do
		local spring = node.spring
		if not spring then
			continue
		end
		if primaryOnly and not node.isPrimaryLod then
			spring:Reset(Vector3.zero)
		else
			spring:Step(dt)
			if not spring.Sleeping then
				anyAwake = true
			end
		end
	end

	ApplyFK(rootCFrame, ctrl.nodes, topY, inFlight ~= true, true, primaryOnly)
	ctrl.sleeping = not anyAwake and not forceWake
	return not ctrl.sleeping
end

return LimbSpring
