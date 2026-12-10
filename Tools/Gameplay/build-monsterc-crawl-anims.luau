-- 程序化构建怪物 C（A1_Demogorgon）仰面反弓蜘蛛爬 5 套 KeyframeSequence 与 Studio 姿势预览
--!strict

local FPS = 30
local FLOOR_Y = -6.876
local RIG_PATH_PARENT = "CthulhuMonsterPreview"
local RIG_NAME = "A1_Demogorgon"

type MotorInfo = {
	name: string,
	part0: string,
	part1: string,
	c0: CFrame,
	c1: CFrame,
}

type FrameLimbTargets = {
	lowerPos: Vector3,
	lowerRot: CFrame,
	waistRot: CFrame,
	neckRot: CFrame,
	lhPos: Vector3,
	lhPole: Vector3,
	lhRot: CFrame,
	rhPos: Vector3,
	rhPole: Vector3,
	rhRot: CFrame,
	lfPos: Vector3,
	lfPole: Vector3,
	lfRot: CFrame,
	rfPos: Vector3,
	rfPole: Vector3,
	rfRot: CFrame,
}

local function BuildOrthonormalRot(primaryLocal: Vector3, secondaryLocal: Vector3, primaryWorld: Vector3, secondaryWorld: Vector3): CFrame
	local a1 = primaryLocal.Unit
	local b1 = (secondaryLocal - a1 * secondaryLocal:Dot(a1))
	if b1.Magnitude < 1e-4 then
		b1 = Vector3.new(0, 0, 1):Cross(a1)
		if b1.Magnitude < 1e-4 then
			b1 = Vector3.new(1, 0, 0):Cross(a1)
		end
	end
	b1 = b1.Unit
	local c1 = a1:Cross(b1).Unit

	local a2 = primaryWorld.Unit
	local b2 = (secondaryWorld - a2 * secondaryWorld:Dot(a2))
	if b2.Magnitude < 1e-4 then
		b2 = Vector3.new(0, 0, 1):Cross(a2)
		if b2.Magnitude < 1e-4 then
			b2 = Vector3.new(1, 0, 0):Cross(a2)
		end
	end
	b2 = b2.Unit
	local c2 = a2:Cross(b2).Unit

	local mLocal = CFrame.fromMatrix(Vector3.zero, a1, b1, c1)
	local mWorld = CFrame.fromMatrix(Vector3.zero, a2, b2, c2)
	return mWorld * mLocal:Inverse()
end

local function SmoothStep(t: number): number
	local x = math.clamp(t, 0, 1)
	return x * x * (3 - 2 * x)
end

local function ReadMotors(rig: Model): { [string]: MotorInfo }
	local map: { [string]: MotorInfo } = {}
	for _, desc in rig:GetDescendants() do
		if desc:IsA("Motor6D") and desc.Part0 and desc.Part1 then
			map[desc.Name] = {
				name = desc.Name,
				part0 = desc.Part0.Name,
				part1 = desc.Part1.Name,
				c0 = desc.C0,
				c1 = desc.C1,
			}
		end
	end
	return map
end

-- 计算 2-Bone IK，返回 UpperTransform, LowerTransform, EndTransform
local function SolveTwoBoneLimb(
	parentCF: CFrame,
	jUpper: MotorInfo,
	jLower: MotorInfo,
	jEnd: MotorInfo,
	targetEndPivotWorld: Vector3,
	poleDirWorld: Vector3,
	upperBendLocal: Vector3,
	endTargetRotWorld: CFrame
): (CFrame, CFrame, CFrame)
	local v1Local = jLower.c0.Position - jUpper.c1.Position
	local v2Local = jEnd.c0.Position - jLower.c1.Position
	local len1 = v1Local.Magnitude
	local len2 = v2Local.Magnitude

	local p0 = (parentCF * jUpper.c0).Position
	local rawVec = targetEndPivotWorld - p0
	local minReach = math.abs(len1 - len2) + 0.08
	local maxReach = len1 + len2 - 0.06
	local dist = math.clamp(rawVec.Magnitude, minReach, maxReach)
	local dir = if rawVec.Magnitude > 1e-4 then rawVec.Unit else Vector3.new(0, -1, 0)
	local p2 = p0 + dir * dist

	local bend = poleDirWorld - dir * poleDirWorld:Dot(dir)
	if bend.Magnitude < 1e-4 then
		bend = Vector3.new(0, 1, 0) - dir * dir.Y
		if bend.Magnitude < 1e-4 then
			bend = Vector3.new(1, 0, 0)
		end
	end
	bend = bend.Unit

	local cosA = math.clamp((len1 * len1 + dist * dist - len2 * len2) / (2 * len1 * dist), -1, 1)
	local sinA = math.sqrt(math.max(0, 1 - cosA * cosA))
	local p1 = p0 + dir * (len1 * cosA) + bend * (len1 * sinA)

	local u1 = (p1 - p0).Unit
	local u2 = (p2 - p1).Unit

	local upperWorldRot = BuildOrthonormalRot(v1Local, upperBendLocal, u1, bend)
	local upperTransform = parentCF.Rotation:Inverse() * upperWorldRot
	local upperCF = parentCF * jUpper.c0 * upperTransform * jUpper.c1:Inverse()

	local lowerBendWorld = -bend
	local lowerWorldRot = BuildOrthonormalRot(v2Local, upperBendLocal, u2, lowerBendWorld)
	local lowerTransform = upperCF.Rotation:Inverse() * lowerWorldRot
	local lowerCF = upperCF * jLower.c0 * lowerTransform * jLower.c1:Inverse()

	local endTransform = lowerCF.Rotation:Inverse() * endTargetRotWorld
	return upperTransform, lowerTransform, endTransform
end

-- 将一帧的目标姿势解算成完整的 Motor6D Transform 字典（键为 Part1 名称）
local function EvaluateFrameTransforms(motors: { [string]: MotorInfo }, t: FrameLimbTargets): { [string]: CFrame }
	local out: { [string]: CFrame } = {}

	local rootMotor = motors.Root
	local waistMotor = motors.Waist
	local neckMotor = motors.Neck

	-- HRP 空间中 LowerTorso 目标 CFrame = CFrame.new(lowerPos) * lowerRot
	-- 又 LowerTorso = HRP * Root.C0 * RootTransform * Root.C1:Inverse()
	-- 故 RootTransform = Root.C0:Inverse() * (CFrame.new(lowerPos) * lowerRot) * Root.C1
	local lowerTargetCF = CFrame.new(t.lowerPos) * t.lowerRot
	local rootTransform = rootMotor.c0:Inverse() * lowerTargetCF * rootMotor.c1
	out.LowerTorso = rootTransform

	local lowerCF = rootMotor.c0 * rootTransform * rootMotor.c1:Inverse()
	out.UpperTorso = t.waistRot
	local upperCF = lowerCF * waistMotor.c0 * t.waistRot * waistMotor.c1:Inverse()

	out.Head = t.neckRot
	local _ = neckMotor

	-- 注意：躯干采用 Ry(180)*Rx(+90) 仰面朝前(-Z)，因此角色自身的 Left 在世界 +X，Right 在世界 -X
	local lu, ll, lh = SolveTwoBoneLimb(
		upperCF,
		motors.LeftShoulder,
		motors.LeftElbow,
		motors.LeftWrist,
		t.lhPos,
		t.lhPole,
		Vector3.new(0, 0, -1),
		t.lhRot
	)
	out.LeftUpperArm = lu
	out.LeftLowerArm = ll
	out.LeftHand = lh

	local ru, rl, rh = SolveTwoBoneLimb(
		upperCF,
		motors.RightShoulder,
		motors.RightElbow,
		motors.RightWrist,
		t.rhPos,
		t.rhPole,
		Vector3.new(0, 0, -1),
		t.rhRot
	)
	out.RightUpperArm = ru
	out.RightLowerArm = rl
	out.RightHand = rh

	local llu, lll, lf = SolveTwoBoneLimb(
		lowerCF,
		motors.LeftHip,
		motors.LeftKnee,
		motors.LeftAnkle,
		t.lfPos,
		t.lfPole,
		Vector3.new(0, 0, -1),
		t.lfRot
	)
	out.LeftUpperLeg = llu
	out.LeftLowerLeg = lll
	out.LeftFoot = lf

	local rlu, rll, rf = SolveTwoBoneLimb(
		lowerCF,
		motors.RightHip,
		motors.RightKnee,
		motors.RightAnkle,
		t.rfPos,
		t.rfPole,
		Vector3.new(0, 0, -1),
		t.rfRot
	)
	out.RightUpperLeg = rlu
	out.RightLowerLeg = rll
	out.RightFoot = rf

	return out
end

-- 手掌平贴地面旋转：使指尖(-Y_local)指向前外侧微下压，掌心(±X_local)正向下压地
local function MakeHandFloorRot(sideSign: number, yawOutDeg: number, pitchDownDeg: number): CFrame
	local fingerDirWorld = (CFrame.Angles(0, -sideSign * math.rad(yawOutDeg), 0) * CFrame.Angles(-math.rad(pitchDownDeg), 0, 0)):VectorToWorldSpace(Vector3.new(0, 0, -1))
	local palmNormalWorld = Vector3.new(0, -1, 0)
	return BuildOrthonormalRot(
		Vector3.new(0, -1, 0),
		Vector3.new(sideSign, 0, 0),
		fingerDirWorld,
		palmNormalWorld
	)
end

local function MakeFootFloorRot(sideSign: number, yawBias: number, pitchBias: number): CFrame
	-- 仰面后，脚跟靠内、脚尖微朝外后(+Z)贴地
	return CFrame.Angles(0, math.pi + yawBias, 0) * CFrame.Angles(pitchBias, 0, -sideSign * math.rad(8))
end

-- 基础仰面反弓基准躯干姿态
local function BaseExorcistFrame(): FrameLimbTargets
	-- LowerTorso 位于离地 ~3.15 studs，局部仰角 Ry(180)*Rx(+66 deg) 使肚子朝上，头朝 -Z
	local baseLowerRot = CFrame.Angles(0, math.pi, 0) * CFrame.Angles(math.rad(66), 0, 0)
	-- Waist 再向后反弓 +24 deg，形成高拱桥式弧度且花瓣头明显离地
	local baseWaistRot = CFrame.Angles(math.rad(24), 0, 0)
	-- Neck 后仰 +70 deg，使下巴向上、面部倒看前方 -Z
	local baseNeckRot = CFrame.Angles(math.rad(70), 0, 0)

	local wristY = FLOOR_Y + 0.88
	local ankleY = FLOOR_Y + 1.09

	return {
		lowerPos = Vector3.new(0, FLOOR_Y + 3.20, 0.72),
		lowerRot = baseLowerRot,
		waistRot = baseWaistRot,
		neckRot = baseNeckRot,
		-- 角色 Left 在 +X（高肘外展，前臂斜向下撑地，手掌平压地面）
		lhPos = Vector3.new(2.05, wristY, -2.05),
		lhPole = Vector3.new(0.60, 2.10, 0.25),
		lhRot = MakeHandFloorRot(1, 24, 10),
		-- 角色 Right 在 -X（高肘外展，前臂斜向下撑地，手掌平压地面）
		rhPos = Vector3.new(-2.05, wristY, -2.05),
		rhPole = Vector3.new(-0.60, 2.10, 0.25),
		rhRot = MakeHandFloorRot(-1, 24, 10),
		-- 后脚 Left 在 +X，Right 在 -X
		lfPos = Vector3.new(1.75, ankleY, 2.55),
		lfPole = Vector3.new(0.85, 1.0, -0.15),
		lfRot = MakeFootFloorRot(1, math.rad(-16), math.rad(12)),
		rfPos = Vector3.new(-1.75, ankleY, 2.55),
		rfPole = Vector3.new(-0.85, 1.0, -0.15),
		rfRot = MakeFootFloorRot(-1, math.rad(16), math.rad(12)),
	}
end

local function SampleIdleFrame(u: number): FrameLimbTargets
	local f = BaseExorcistFrame()
	local twoPi = math.pi * 2
	local breath = math.sin(u * twoPi)
	local sway = math.sin(u * twoPi * 0.5)
	-- 周期性神经抽搐脉冲（在 u ≈ 0.62 附近快速抖一下头部和肩部）
	local twitch = 0
	if u > 0.58 and u < 0.72 then
		local tu = (u - 0.58) / 0.14
		twitch = math.sin(tu * math.pi * 3) * (1 - tu)
	end

	f.lowerPos = f.lowerPos + Vector3.new(sway * 0.14, breath * 0.13, math.cos(u * twoPi) * 0.08)
	f.lowerRot = f.lowerRot * CFrame.Angles(math.rad(breath * 3.5), 0, math.rad(sway * 4.0))
	f.waistRot = CFrame.Angles(math.rad(24 + breath * 5.0), math.rad(sway * 5.0), math.rad(twitch * 8.0))
	f.neckRot = CFrame.Angles(math.rad(70 - breath * 4.0), math.rad(sway * 10.0), math.rad(12 + twitch * 26.0))
	return f
end

-- 四足对角步态辅助：phaseA 控制 LeftHand + RightFoot，phaseB = (phaseA + 0.5) % 1 控制 RightHand + LeftFoot
local function EvalStepOffset(phase: number, strideZ: number, liftY: number, flareX: number): Vector3
	local p = phase % 1
	if p < 0.5 then
		-- 支撑相：从前向后蹬推（-strideZ*0.5 -> +strideZ*0.5）
		local s = p / 0.5
		return Vector3.new(0, 0, -strideZ * 0.5 + strideZ * s)
	else
		-- 摆动相：抬爪向前迈步（+strideZ*0.5 -> -strideZ*0.5）
		local s = (p - 0.5) / 0.5
		local smoothS = SmoothStep(s)
		local arcY = math.sin(s * math.pi) * liftY
		local outX = math.sin(s * math.pi) * flareX
		return Vector3.new(outX, arcY, strideZ * 0.5 - strideZ * smoothS)
	end
end

local function SampleCrawlFrame(u: number, isChase: boolean): FrameLimbTargets
	local f = BaseExorcistFrame()
	local twoPi = math.pi * 2
	local pA = u
	local pB = (u + 0.5) % 1

	local handStride = if isChase then 2.35 else 1.55
	local footStride = if isChase then 2.45 else 1.60
	local handLift = if isChase then 1.35 else 0.78
	local footLift = if isChase then 1.25 else 0.72
	local flare = if isChase then 0.55 else 0.30

	local lhOff = EvalStepOffset(pA, handStride, handLift, flare)
	local rfOff = EvalStepOffset(pA, footStride, footLift, -flare * 0.85)
	local rhOff = EvalStepOffset(pB, handStride, handLift, -flare)
	local lfOff = EvalStepOffset(pB, footStride, footLift, flare * 0.85)

	-- 疾爬时身体整体压得更低、步宽更张开、反弓扭动更大
	local bodyDrop = if isChase then -0.22 else -0.05
	local widthBoost = if isChase then 0.25 else 0.08
	local bob = math.sin(u * twoPi * 2) * (if isChase then 0.16 else 0.08)
	local twist = math.sin(u * twoPi)

	f.lowerPos = f.lowerPos + Vector3.new(twist * (if isChase then 0.24 else 0.14), bodyDrop + bob, 0)
	f.lowerRot = f.lowerRot * CFrame.Angles(math.rad(if isChase then -4 else 0), math.rad(twist * (if isChase then 11 else 6)), math.rad(twist * 7))
	f.waistRot = CFrame.Angles(math.rad(if isChase then 28 else 24), math.rad(-twist * (if isChase then 16 else 9)), math.rad(twist * 8))
	f.neckRot = CFrame.Angles(math.rad(if isChase then 74 else 68), math.rad(-twist * 10), math.rad(twist * 12))

	f.lhPos = f.lhPos + Vector3.new(widthBoost, 0, -0.15) + lhOff
	f.rhPos = f.rhPos + Vector3.new(-widthBoost, 0, -0.15) + rhOff
	f.lfPos = f.lfPos + Vector3.new(widthBoost, 0, 0.05) + lfOff
	f.rfPos = f.rfPos + Vector3.new(-widthBoost, 0, 0.05) + rfOff

	if isChase then
		f.lhPole = Vector3.new(0.70, 2.10, 0.20)
		f.rhPole = Vector3.new(-0.70, 2.10, 0.20)
		f.lfPole = Vector3.new(1.0, 1.0, -0.15)
		f.rfPole = Vector3.new(-1.0, 1.0, -0.15)
	end
	return f
end

-- Attack: 总时长 0.83s (0.00-0.48s 蓄力后缩, 0.48-0.61s 双腿蹬地爆发前扑+双爪交叉猛挥, 0.61-0.83s 双手拍地回落爬姿)
local function SampleAttackFrame(u: number): FrameLimbTargets
	local f = BaseExorcistFrame()
	local tSec = u * 0.83

	if tSec <= 0.48 then
		-- 前摇蓄力后缩：压低重心后移、双爪抬离地面蓄势外张、反弓蓄满
		local s = SmoothStep(tSec / 0.48)
		f.lowerPos = f.lowerPos + Vector3.new(0, -0.45 * s, 1.15 * s)
		f.lowerRot = f.lowerRot * CFrame.Angles(math.rad(-14 * s), 0, 0)
		f.waistRot = CFrame.Angles(math.rad(24 + 14 * s), 0, 0)
		f.neckRot = CFrame.Angles(math.rad(70 + 12 * s), 0, math.rad(10 * math.sin(s * math.pi)))

		-- 双爪收起悬空准备扑挥
		f.lhPos = f.lhPos:Lerp(Vector3.new(2.25, FLOOR_Y + 2.85, -0.65), s)
		f.rhPos = f.rhPos:Lerp(Vector3.new(-2.25, FLOOR_Y + 2.85, -0.65), s)
		f.lhRot = MakeHandFloorRot(1, 35, -35)
		f.rhRot = MakeHandFloorRot(-1, 35, -35)

		-- 双脚死死蹬住地面向后蓄力
		f.lfPos = f.lfPos + Vector3.new(0.15 * s, 0, 0.35 * s)
		f.rfPos = f.rfPos + Vector3.new(-0.15 * s, 0, 0.35 * s)
	elseif tSec <= 0.61 then
		-- 判定窗（0.48-0.61s）：双腿蹬地爆发前扑，双爪向前交叉猛挥撕咬
		local s = SmoothStep((tSec - 0.48) / 0.13)
		f.lowerPos = f.lowerPos + Vector3.new(0, -0.45 + 1.05 * s, 1.15 - 2.95 * s)
		f.lowerRot = f.lowerRot * CFrame.Angles(math.rad(-14 + 26 * s), 0, 0)
		f.waistRot = CFrame.Angles(math.rad(38 - 34 * s), 0, 0)
		f.neckRot = CFrame.Angles(math.rad(82 - 20 * s), 0, 0)

		-- 双爪前扑交叉挥砍至目标面前
		f.lhPos = Vector3.new(2.25, FLOOR_Y + 2.85, -0.65):Lerp(Vector3.new(-0.65, FLOOR_Y + 2.75, -3.55), s)
		f.rhPos = Vector3.new(-2.25, FLOOR_Y + 2.85, -0.65):Lerp(Vector3.new(0.65, FLOOR_Y + 2.45, -3.65), s)
		f.lhPole = Vector3.new(0.75, 1.55, 0.40)
		f.rhPole = Vector3.new(-0.75, 1.55, 0.40)
		f.lhRot = MakeHandFloorRot(1, -25, 25)
		f.rhRot = MakeHandFloorRot(-1, -25, 25)

		-- 双脚爆发蹬伸后略微离地拖行
		f.lfPos = f.lfPos + Vector3.new(0.15 * (1 - s), 0.35 * s, 0.35 - 1.2 * s)
		f.rfPos = f.rfPos + Vector3.new(-0.15 * (1 - s), 0.35 * s, 0.35 - 1.2 * s)
	else
		-- 后摇（0.61-0.83s）：双手重拍地面回落并复位到标准反弓爬姿
		local s = SmoothStep((tSec - 0.61) / 0.22)
		local slamBounce = math.sin(s * math.pi) * 0.18
		f.lowerPos = (f.lowerPos + Vector3.new(0, 0.60, -1.80)):Lerp(f.lowerPos - Vector3.new(0, slamBounce, 0), s)
		f.lowerRot = (f.lowerRot * CFrame.Angles(math.rad(12), 0, 0)):Lerp(f.lowerRot, s)
		f.waistRot = CFrame.Angles(math.rad(4 + 20 * s), 0, 0)
		f.neckRot = CFrame.Angles(math.rad(62 + 8 * s), 0, 0)

		f.lhPos = Vector3.new(-0.65, FLOOR_Y + 2.75, -3.55):Lerp(f.lhPos, s)
		f.rhPos = Vector3.new(0.65, FLOOR_Y + 2.45, -3.65):Lerp(f.rhPos, s)
		f.lfPos = (f.lfPos + Vector3.new(0, 0.35, -0.85)):Lerp(f.lfPos, s)
		f.rfPos = (f.rfPos + Vector3.new(0, 0.35, -0.85)):Lerp(f.rfPos, s)
	end
	return f
end

-- Emerge: 总时长 1.20s (0.00-0.25s 蜷缩破壳, 0.25-0.78s 抽搐折腰反弓撑起, 0.78-1.20s 四肢拍地倒仰咆哮锁定)
local function SampleEmergeFrame(u: number): FrameLimbTargets
	local f = BaseExorcistFrame()
	local tSec = u * 1.20

	if tSec <= 0.25 then
		-- 刚从卵壳滑出：躯干贴近地面低矮蜷缩，头歪垂，四肢内收
		local s = SmoothStep(tSec / 0.25)
		f.lowerPos = Vector3.new(0, FLOOR_Y + 1.65, 0.90)
		f.lowerRot = CFrame.Angles(0, math.pi, 0) * CFrame.Angles(math.rad(82), 0, math.rad(-14 * (1 - s)))
		f.waistRot = CFrame.Angles(math.rad(-14 + 12 * s), 0, math.rad(10 * math.sin(s * math.pi * 2)))
		f.neckRot = CFrame.Angles(math.rad(18 + 16 * s), math.rad(-25), math.rad(28))

		f.lhPos = Vector3.new(1.25, FLOOR_Y + 0.88, -1.25)
		f.rhPos = Vector3.new(-1.25, FLOOR_Y + 0.88, -1.25)
		f.lfPos = Vector3.new(1.25, FLOOR_Y + 1.12, 1.75)
		f.rfPos = Vector3.new(-1.25, FLOOR_Y + 1.12, 1.75)
	elseif tSec <= 0.78 then
		-- 折腰反弓痉挛撑起：抽搐着把肚子顶向空中、四肢向两侧张开拍实地面
		local s = SmoothStep((tSec - 0.25) / 0.53)
		local spasm = math.sin(s * math.pi * 4) * (1 - s * 0.5)
		local archBoost = math.sin(s * math.pi) * 0.45

		f.lowerPos = Vector3.new(spasm * 0.12, FLOOR_Y + 1.65 + 1.55 * s + archBoost, 0.90 - 0.18 * s)
		f.lowerRot = CFrame.Angles(0, math.pi, 0) * CFrame.Angles(math.rad(82 - 16 * s), math.rad(spasm * 8), math.rad(-14 * (1 - s) + spasm * 10))
		f.waistRot = CFrame.Angles(math.rad(-2 + 32 * s), math.rad(-spasm * 10), math.rad(spasm * 12))
		f.neckRot = CFrame.Angles(math.rad(34 + 48 * s), math.rad(-25 * (1 - s)), math.rad(28 * (1 - s) + spasm * 18))

		f.lhPos = Vector3.new(1.25, FLOOR_Y + 0.88, -1.25):Lerp(f.lhPos, s)
		f.rhPos = Vector3.new(-1.25, FLOOR_Y + 0.88, -1.25):Lerp(f.rhPos, s)
		f.lfPos = Vector3.new(1.25, FLOOR_Y + 1.12, 1.75):Lerp(f.lfPos, s)
		f.rfPos = Vector3.new(-1.25, FLOOR_Y + 1.12, 1.75):Lerp(f.rfPos, s)
	else
		-- 0.78-1.20s：倒仰咆哮定格，胸口高频震颤后稳稳落回标准 Crawl Idle 起始架势
		local s = SmoothStep((tSec - 0.78) / 0.42)
		local roarVib = math.sin(s * math.pi * 6) * (1 - s)
		f.lowerPos = f.lowerPos + Vector3.new(0, 0.20 * (1 - s) + roarVib * 0.06, 0)
		f.waistRot = CFrame.Angles(math.rad(30 - 6 * s), 0, math.rad(roarVib * 5))
		f.neckRot = CFrame.Angles(math.rad(82 - 12 * s), 0, math.rad(12 * s + roarVib * 10))
	end
	return f
end

local PART_PARENT_TREE: { { name: string, children: { any } } } = {
	{
		name = "HumanoidRootPart",
		children = {
			{
				name = "LowerTorso",
				children = {
					{
						name = "UpperTorso",
						children = {
							{ name = "Head", children = {} },
							{
								name = "LeftUpperArm",
								children = {
									{
										name = "LeftLowerArm",
										children = {
											{ name = "LeftHand", children = {} },
										},
									},
								},
							},
							{
								name = "RightUpperArm",
								children = {
									{
										name = "RightLowerArm",
										children = {
											{ name = "RightHand", children = {} },
										},
									},
								},
							},
						},
					},
					{
						name = "LeftUpperLeg",
						children = {
							{
								name = "LeftLowerLeg",
								children = {
									{ name = "LeftFoot", children = {} },
								},
							},
						},
					},
					{
						name = "RightUpperLeg",
						children = {
							{
								name = "RightLowerLeg",
								children = {
									{ name = "RightFoot", children = {} },
								},
							},
						},
					},
				},
			},
		},
	},
}

local function BuildPoseNode(node: { name: string, children: { any } }, transforms: { [string]: CFrame }): Pose
	local pose = Instance.new("Pose")
	pose.Name = node.name
	if node.name == "HumanoidRootPart" then
		pose.Weight = 0
		pose.CFrame = CFrame.identity
	else
		pose.Weight = 1
		pose.CFrame = transforms[node.name] or CFrame.identity
	end
	pose.EasingStyle = Enum.PoseEasingStyle.Linear
	pose.EasingDirection = Enum.PoseEasingDirection.InOut
	for _, childNode in node.children do
		local childPose = BuildPoseNode(childNode, transforms)
		childPose.Parent = pose
	end
	return pose
end

local function BuildSequenceFromTransforms(
	name: string,
	duration: number,
	looped: boolean,
	priority: Enum.AnimationPriority,
	transformsSampler: (number) -> { [string]: CFrame }
): (KeyframeSequence, { [string]: CFrame })
	local seq = Instance.new("KeyframeSequence")
	seq.Name = name
	seq.Loop = looped
	seq.Priority = priority

	local numFrames = math.max(2, math.round(duration * FPS))
	local midTransforms: { [string]: CFrame } = {}
	local captureIdx = math.floor(numFrames * 0.5)

	for i = 0, numFrames do
		local u = i / numFrames
		local timeVal = u * duration
		local transforms = transformsSampler(if looped and i == numFrames then 0 else u)
		if i == captureIdx then
			midTransforms = transforms
		end

		local kf = Instance.new("Keyframe")
		kf.Name = string.format("KF_%02d", i)
		kf.Time = timeVal
		local rootPose = BuildPoseNode(PART_PARENT_TREE[1], transforms)
		rootPose.Parent = kf
		kf.Parent = seq
	end

	return seq, midTransforms
end

local function CreateSequence(
	name: string,
	duration: number,
	looped: boolean,
	priority: Enum.AnimationPriority,
	motors: { [string]: MotorInfo },
	sampler: (number) -> FrameLimbTargets
): (KeyframeSequence, { [string]: CFrame })
	return BuildSequenceFromTransforms(name, duration, looped, priority, function(u: number): { [string]: CFrame }
		return EvaluateFrameTransforms(motors, sampler(u))
	end)
end

-- 基于 Emerge 首帧构造蛋内紧缩蜷缩基础姿势，供 MonsterC_Hatch 呼吸循环使用
local function BuildTuckedCurlTransforms(motors: { [string]: MotorInfo }): { [string]: CFrame }
	local motorsByPart1: { [string]: MotorInfo } = {}
	for _, info in motors do
		motorsByPart1[info.part1] = info
	end

	local tuckedCurl = table.clone(EvaluateFrameTransforms(motors, SampleEmergeFrame(0)))
	tuckedCurl.UpperTorso = CFrame.Angles(math.rad(-49), math.rad(5), math.rad(-5))
	tuckedCurl.Head = CFrame.Angles(math.rad(-37), math.rad(-8), math.rad(9))

	local function jointFrame(partName: string): CFrame
		if partName == "HumanoidRootPart" then
			return CFrame.identity
		end
		local m = motorsByPart1[partName]
		return jointFrame(m.part0) * m.c0 * tuckedCurl[partName] * m.c1:Inverse()
	end

	local function aimJoint(partName: string, nextPartName: string, target: Vector3): ()
		local m = motorsByPart1[partName]
		local base = jointFrame(m.part0) * m.c0
		local nextMotor = motorsByPart1[nextPartName]
		local bone = m.c1:Inverse() * nextMotor.c0.Position
		local rotation = tuckedCurl[partName].Rotation
		local from = (rotation * bone).Unit
		local to = base:VectorToObjectSpace(target - base.Position).Unit
		local axis = from:Cross(to)
		if axis.Magnitude > 0.00001 then
			local delta = CFrame.fromAxisAngle(axis.Unit, math.acos(math.clamp(from:Dot(to), -1, 1)))
			tuckedCurl[partName] = CFrame.new(tuckedCurl[partName].Position) * delta * rotation
		end
	end

	local function aimTip(partName: string, localDirection: Vector3, worldDirection: Vector3): ()
		local m = motorsByPart1[partName]
		local joint = jointFrame(m.part0) * m.c0
		local current = tuckedCurl[partName].Rotation
		local direction = joint:VectorToObjectSpace(worldDirection.Unit)
		local vector = (current * m.c1.Rotation:Inverse() * localDirection).Unit
		local axis = vector:Cross(direction)
		if axis.Magnitude > 0.00001 then
			tuckedCurl[partName] = CFrame.fromAxisAngle(axis.Unit, math.acos(math.clamp(vector:Dot(direction), -1, 1))) * current
		end
	end

	for _, side in { "Left", "Right" } do
		local sign = if side == "Left" then 1 else -1
		local hip = motorsByPart1[side .. "UpperLeg"]
		local hipPos = (jointFrame(hip.part0) * hip.c0).Position
		local kneeAim = hipPos + Vector3.new(sign * 0.17, 1.18, -1.91)
		aimJoint(side .. "UpperLeg", side .. "LowerLeg", kneeAim)
		local knee = motorsByPart1[side .. "LowerLeg"]
		local kneePos = (jointFrame(knee.part0) * knee.c0).Position
		aimJoint(side .. "LowerLeg", side .. "Foot", hipPos + Vector3.new(sign * 0.14, 0.66, 0.08))
		aimTip(side .. "Foot", Vector3.new(0, 0, -1), Vector3.new(-sign * 0.15, 0.14, -1))
		local shoulder = motorsByPart1[side .. "UpperArm"]
		local shoulderPos = (jointFrame(shoulder.part0) * shoulder.c0).Position
		aimJoint(side .. "UpperArm", side .. "LowerArm", shoulderPos + Vector3.new(sign * 0.34, -0.28, 1.44))
		aimJoint(side .. "LowerArm", side .. "Hand", kneePos + Vector3.new(sign * 0.30, 0.10, 0.32))
		local wrist = motorsByPart1[side .. "Hand"]
		local wristPos = (jointFrame(wrist.part0) * wrist.c0).Position
		aimTip(side .. "Hand", Vector3.new(0, -1, 0), kneePos - wristPos + Vector3.new(-sign * 0.31, -0.25, -0.22))
	end

	return tuckedCurl
end

local HATCH_BREATH_DEGREES: { [string]: number } = {
	UpperTorso = 1.35,
	Head = 0.90,
	LeftUpperArm = 0.85,
	RightUpperArm = 0.85,
}

local function SampleHatchTransforms(tuckedCurl: { [string]: CFrame }, u: number): { [string]: CFrame }
	local breath = math.sin(u * math.pi * 2)
	local poses = table.clone(tuckedCurl)
	for partName, degree in HATCH_BREATH_DEGREES do
		local basePose = poses[partName]
		if basePose then
			poses[partName] = basePose * CFrame.Angles(math.rad(breath * degree), 0, 0)
		end
	end
	return poses
end

local function ComputePartMinY(part: BasePart): number
	local minY = math.huge
	local half = part.Size * 0.5
	local cf = part.CFrame
	for _, sx in { -1, 1 } do
		for _, sy in { -1, 1 } do
			for _, sz in { -1, 1 } do
				local worldPt = cf:PointToWorldSpace(Vector3.new(half.X * sx, half.Y * sy, half.Z * sz))
				if worldPt.Y < minY then
					minY = worldPt.Y
				end
			end
		end
	end
	return minY
end

local function InspectPoseGeometry(clone: Model): string
	local hrp = clone:FindFirstChild("HumanoidRootPart") :: BasePart
	local floorWorldY = hrp.CFrame.Position.Y + FLOOR_Y
	local ut = clone:FindFirstChild("UpperTorso") :: BasePart
	local lt = clone:FindFirstChild("LowerTorso") :: BasePart
	local hd = clone:FindFirstChild("Head") :: BasePart
	local lla = clone:FindFirstChild("LeftLowerArm") :: BasePart
	local rla = clone:FindFirstChild("RightLowerArm") :: BasePart
	local lh = clone:FindFirstChild("LeftHand") :: BasePart
	local rh = clone:FindFirstChild("RightHand") :: BasePart
	local lf = clone:FindFirstChild("LeftFoot") :: BasePart
	local rf = clone:FindFirstChild("RightFoot") :: BasePart

	local bellyUpDot = ut.CFrame.LookVector.Y
	local headLookDot = hd.CFrame.LookVector:Dot(hrp.CFrame.LookVector)
	local lPalmDown = -lh.CFrame.RightVector.Y
	local rPalmDown = rh.CFrame.RightVector.Y
	local lElbowLift = lla.Position.Y - lh.Position.Y
	local rElbowLift = rla.Position.Y - rh.Position.Y
	local ltClear = ComputePartMinY(lt) - floorWorldY
	local utClear = ComputePartMinY(ut) - floorWorldY
	local hdClear = ComputePartMinY(hd) - floorWorldY
	local lhDelta = ComputePartMinY(lh) - floorWorldY
	local rhDelta = ComputePartMinY(rh) - floorWorldY
	local lfDelta = ComputePartMinY(lf) - floorWorldY
	local rfDelta = ComputePartMinY(rf) - floorWorldY

	return string.format(
		"bellyUp=%.3f headFwd=%.3f palmDown=(%.3f,%.3f) elbowLift=(%.2f,%.2f) | clear(LT=%.3f UT=%.3f HD=%.3f) | end(LH=%.3f RH=%.3f LF=%.3f RF=%.3f)",
		bellyUpDot,
		headLookDot,
		lPalmDown,
		rPalmDown,
		lElbowLift,
		rElbowLift,
		ltClear,
		utClear,
		hdClear,
		lhDelta,
		rhDelta,
		lfDelta,
		rfDelta
	)
end

-- 将一组 Motor6D Transform 正向运动学直接写入模型各 BasePart CFrame（仅用于 Edit 静态预览模型）
local function ApplyTransformsToCloneEdit(clone: Model, motors: { [string]: MotorInfo }, transforms: { [string]: CFrame }): (number, number)
	local hrp = clone:FindFirstChild("HumanoidRootPart") :: BasePart
	hrp.Anchored = true
	for _, desc in clone:GetDescendants() do
		if desc:IsA("BasePart") then
			desc.Anchored = true
		elseif desc:IsA("Motor6D") then
			desc.Enabled = false
		end
	end
	local hrpCF = hrp.CFrame

	local partCFs: { [string]: CFrame } = {
		HumanoidRootPart = hrpCF,
	}

	local order = {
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

	for _, motorName in order do
		local info = motors[motorName]
		local p0CF = partCFs[info.part0]
		local tf = transforms[info.part1] or CFrame.identity
		local p1CF = p0CF * info.c0 * tf * info.c1:Inverse()
		partCFs[info.part1] = p1CF
		local partInst = clone:FindFirstChild(info.part1)
		if partInst and partInst:IsA("BasePart") then
			partInst.CFrame = p1CF
		end
	end

	-- 计算手脚末端最低点相对预览基准地面 Y 的误差
	local floorWorldY = hrpCF.Position.Y + FLOOR_Y
	local minExtremityY = math.huge
	for _, endName in { "LeftHand", "RightHand", "LeftFoot", "RightFoot" } do
		local p = clone:FindFirstChild(endName)
		if p and p:IsA("BasePart") then
			local minY = ComputePartMinY(p)
			if minY < minExtremityY then
				minExtremityY = minY
			end
		end
	end

	return minExtremityY, minExtremityY - floorWorldY
end

local function CreatePreviewLabel(part: BasePart, text: string): ()
	local bb = Instance.new("BillboardGui")
	bb.Name = "PoseLabel"
	bb.Size = UDim2.fromOffset(180, 42)
	bb.StudsOffsetWorldSpace = Vector3.new(0, -1.2, 0)
	bb.AlwaysOnTop = true
	bb.Adornee = part
	bb.Parent = part

	local lbl = Instance.new("TextLabel")
	lbl.Size = UDim2.fromScale(1, 1)
	lbl.BackgroundColor3 = Color3.fromRGB(16, 12, 24)
	lbl.BackgroundTransparency = 0.25
	lbl.TextColor3 = Color3.fromRGB(255, 225, 160)
	lbl.Font = Enum.Font.GothamBold
	lbl.TextScaled = true
	lbl.Text = text
	lbl.Parent = bb
end

local function RunInStudio(): string
	local previewFolder = workspace:FindFirstChild(RIG_PATH_PARENT)
	assert(previewFolder and previewFolder:IsA("Folder"), "Missing Workspace." .. RIG_PATH_PARENT)
	local rig = previewFolder:FindFirstChild(RIG_NAME)
	assert(rig and rig:IsA("Model"), "Missing rig " .. RIG_NAME)

	-- 确保主骨骼仅根部件锚定且所有 Motor6D 启用，否则 Animation Editor 会拒绝加载动画
	local rigRoot = rig:FindFirstChild("HumanoidRootPart")
	for _, desc in rig:GetDescendants() do
		if desc:IsA("BasePart") then
			desc.Anchored = (desc == rigRoot)
		elseif desc:IsA("Motor6D") then
			desc.Enabled = true
		end
	end

	local motors = ReadMotors(rig)

	local animOutFolder = previewFolder:FindFirstChild("MonsterC_CrawlAnims")
	if animOutFolder then
		animOutFolder:Destroy()
	end
	animOutFolder = Instance.new("Folder")
	animOutFolder.Name = "MonsterC_CrawlAnims"
	animOutFolder.Parent = previewFolder

	local animSaves = rig:FindFirstChild("AnimSaves")
	if animSaves then
		animSaves:Destroy()
	end
	animSaves = Instance.new("Folder")
	animSaves.Name = "AnimSaves"
	animSaves.Parent = rig

	local posePreviewFolder = previewFolder:FindFirstChild("MonsterC_PosePreview")
	if posePreviewFolder then
		posePreviewFolder:Destroy()
	end
	posePreviewFolder = Instance.new("Folder")
	posePreviewFolder.Name = "MonsterC_PosePreview"
	posePreviewFolder.Parent = previewFolder

	local tuckedCurl = BuildTuckedCurlTransforms(motors)

	local specs: {
		{
			name: string,
			duration: number,
			looped: boolean,
			priority: Enum.AnimationPriority,
			sampler: ((number) -> FrameLimbTargets)?,
			transformsSampler: ((number) -> { [string]: CFrame })?,
			previewU: number,
			label: string,
		}
	} = {
		{
			name = "MonsterC_Idle",
			duration = 2.00,
			looped = true,
			priority = Enum.AnimationPriority.Idle,
			sampler = SampleIdleFrame,
			previewU = 0.25,
			label = "Idle (2.00s)",
		},
		{
			name = "MonsterC_Walk",
			duration = 1.10,
			looped = true,
			priority = Enum.AnimationPriority.Movement,
			sampler = function(u: number): FrameLimbTargets
				return SampleCrawlFrame(u, false)
			end,
			previewU = 0.25,
			label = "Walk (1.10s)",
		},
		{
			name = "MonsterC_Chase",
			duration = 0.58,
			looped = true,
			priority = Enum.AnimationPriority.Movement,
			sampler = function(u: number): FrameLimbTargets
				return SampleCrawlFrame(u, true)
			end,
			previewU = 0.22,
			label = "Chase (0.58s)",
		},
		{
			name = "MonsterC_Attack",
			duration = 0.83,
			looped = false,
			priority = Enum.AnimationPriority.Action,
			sampler = SampleAttackFrame,
			previewU = 0.56 / 0.83,
			label = "Attack Peak (0.56s/0.83s)",
		},
		{
			name = "MonsterC_Emerge",
			duration = 1.20,
			looped = false,
			priority = Enum.AnimationPriority.Action,
			sampler = SampleEmergeFrame,
			previewU = 0.62 / 1.20,
			label = "Emerge Arch (0.62s/1.20s)",
		},
		{
			name = "MonsterC_Hatch",
			duration = 2.00,
			looped = true,
			priority = Enum.AnimationPriority.Idle,
			transformsSampler = function(u: number): { [string]: CFrame }
				return SampleHatchTransforms(tuckedCurl, u)
			end,
			previewU = 0.25,
			label = "Hatch (2.00s)",
		},
	}

	local basePivot = rig:GetPivot()
	local logs: { string } = {}

	-- 在原始模型前方 z + 14 排布静态预览模型 + 地面参考板
	local floorBoard = Instance.new("Part")
	floorBoard.Name = "CrawlPreviewFloor"
	floorBoard.Anchored = true
	floorBoard.Size = Vector3.new(52, 0.4, 14)
	floorBoard.Color = Color3.fromRGB(48, 52, 62)
	floorBoard.Material = Enum.Material.SmoothPlastic
	floorBoard.CFrame = CFrame.new(basePivot.Position.X + 20, basePivot.Position.Y + FLOOR_Y - 0.2, basePivot.Position.Z + 14)
	floorBoard.Parent = posePreviewFolder

	for idx, spec in ipairs(specs) do
		local seq: KeyframeSequence
		local previewTransforms: { [string]: CFrame }
		if spec.transformsSampler then
			local tSampler = spec.transformsSampler
			seq = BuildSequenceFromTransforms(spec.name, spec.duration, spec.looped, spec.priority, tSampler)
			previewTransforms = tSampler(spec.previewU)
		else
			local fSampler = spec.sampler :: (number) -> FrameLimbTargets
			seq = CreateSequence(spec.name, spec.duration, spec.looped, spec.priority, motors, fSampler)
			previewTransforms = EvaluateFrameTransforms(motors, fSampler(spec.previewU))
		end
		seq.Parent = animOutFolder
		local cloneSeq = seq:Clone()
		cloneSeq.Parent = animSaves

		local previewModel = rig:Clone()
		previewModel.Name = "Preview_" .. spec.name
		local existingAnimSaves = previewModel:FindFirstChild("AnimSaves")
		if existingAnimSaves then
			existingAnimSaves:Destroy()
		end
		local xOffset = (idx - 1) * 8
		local targetPivot = CFrame.new(basePivot.Position.X + xOffset, basePivot.Position.Y, basePivot.Position.Z + 14) * basePivot.Rotation
		previewModel:PivotTo(targetPivot)
		previewModel.Parent = posePreviewFolder

		local minY, deltaFloor = ApplyTransformsToCloneEdit(previewModel, motors, previewTransforms)
		local geomReport = InspectPoseGeometry(previewModel)
		local hrp = previewModel:FindFirstChild("HumanoidRootPart")
		if hrp and hrp:IsA("BasePart") then
			CreatePreviewLabel(hrp, spec.label)
		end

		table.insert(logs, string.format(
			"%s: frames=%d dur=%.2fs looped=%s | minEndY=%.3f (floorDelta=%.3f) | %s",
			spec.name,
			#seq:GetKeyframes(),
			spec.duration,
			tostring(spec.looped),
			minY,
			deltaFloor,
			geomReport
		))
	end

	return table.concat(logs, "\n")
end

return RunInStudio()
