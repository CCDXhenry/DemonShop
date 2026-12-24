-- 程序化构建夜间僵尸 R15 动作 KeyframeSequence（5 套）并在预览场景搭建 NightZombiePreview 展台
--!strict

local ReplicatedStorage = game:GetService("ReplicatedStorage")
local Workspace = game:GetService("Workspace")

local FPS = 30
local STAGE_CENTER_X = 256
local BACKDROP_Z = -24
local RIG_Z = -28
local DECK_SPACING = 8.4
local DECK_SIZE = Vector3.new(5.4, 0.5, 5.4)
local DECK_TOP_Y = 0.5

local MONSTER_FACE_TEXTURES: { string } = {
	"rbxassetid://991219543",  -- 991219580 zombie face
	"rbxassetid://9266180131", -- 9266180374 Void Zombie Face
	"rbxassetid://4925827421", -- 4925827430 zombie face
}

type PoseMap = { [string]: CFrame }

type AnimSpec = {
	name: string,
	caption: string,
	duration: number,
	priority: Enum.AnimationPriority,
	previewTime: number,
	faceIndex: number,
	sample: (phase: number, t: number, duration: number) -> PoseMap,
}

local function AnglesDeg(x: number, y: number, z: number): CFrame
	return CFrame.Angles(math.rad(x), math.rad(y), math.rad(z))
end

local function SmoothPulse(phase: number, center: number, width: number): number
	local d = math.abs((phase - center + 0.5) % 1.0 - 0.5)
	if d >= width then
		return 0
	end
	local u = 1 - d / width
	return u * u * (3 - 2 * u)
end

-- 构建 R15 层级 Pose 节点并挂接到父 Pose
local function MakePose(parent: Instance, name: string, cf: CFrame): Pose
	local pose = Instance.new("Pose")
	pose.Name = name
	pose.CFrame = cf
	pose.EasingStyle = Enum.PoseEasingStyle.Linear
	pose.EasingDirection = Enum.PoseEasingDirection.InOut
	pose.Weight = 1
	pose.Parent = parent
	return pose
end

local function WriteKeyframe(seq: KeyframeSequence, t: number, poses: PoseMap): ()
	local kf = Instance.new("Keyframe")
	kf.Time = t
	kf.Name = string.format("KF_%03d", math.floor(t * FPS + 0.5))

	local hrp = MakePose(kf, "HumanoidRootPart", CFrame.identity)
	local lower = MakePose(hrp, "LowerTorso", poses.LowerTorso or CFrame.identity)
	local upper = MakePose(lower, "UpperTorso", poses.UpperTorso or CFrame.identity)

	MakePose(upper, "Head", poses.Head or CFrame.identity)

	local lua = MakePose(upper, "LeftUpperArm", poses.LeftUpperArm or CFrame.identity)
	local lla = MakePose(lua, "LeftLowerArm", poses.LeftLowerArm or CFrame.identity)
	MakePose(lla, "LeftHand", poses.LeftHand or CFrame.identity)

	local rua = MakePose(upper, "RightUpperArm", poses.RightUpperArm or CFrame.identity)
	local rla = MakePose(rua, "RightLowerArm", poses.RightLowerArm or CFrame.identity)
	MakePose(rla, "RightHand", poses.RightHand or CFrame.identity)

	local lul = MakePose(lower, "LeftUpperLeg", poses.LeftUpperLeg or CFrame.identity)
	local lll = MakePose(lul, "LeftLowerLeg", poses.LeftLowerLeg or CFrame.identity)
	MakePose(lll, "LeftFoot", poses.LeftFoot or CFrame.identity)

	local rul = MakePose(lower, "RightUpperLeg", poses.RightUpperLeg or CFrame.identity)
	local rll = MakePose(rul, "RightLowerLeg", poses.RightLowerLeg or CFrame.identity)
	MakePose(rll, "RightFoot", poses.RightFoot or CFrame.identity)

	kf.Parent = seq
end

-- 1. ZombieIdle1: 经典驼背歪头喘息待机（2.4s 循环）
local function SampleZombieIdle1(phase: number, _t: number, _duration: number): PoseMap
	local w = phase * math.pi * 2
	local breath = math.sin(w)
	local sway = math.sin(w - 0.6)
	local twitch = SmoothPulse(phase, 0.62, 0.08) * math.sin(phase * math.pi * 18)

	local hipDrop = 0.02 + 0.025 * breath
	return {
		LowerTorso = CFrame.new(0.05 * sway, hipDrop, 0) * AnglesDeg(-4 + 2 * breath, -6 + 3 * sway, -3 + 2.5 * sway),
		UpperTorso = AnglesDeg(-22 + 3.5 * breath + twitch * 2.5, 4 - 4 * sway, 3 + 2.5 * sway + twitch * 3),
		Head = AnglesDeg(14 - 3.5 * breath + twitch * 5, 10 + 5 * sway - twitch * 9, -18 + 3 * sway + twitch * 6),

		LeftUpperArm = AnglesDeg(26 + 4 * breath, 6, -11 - 2.5 * sway),
		LeftLowerArm = AnglesDeg(30 + 5 * breath, 0, 0),
		LeftHand = AnglesDeg(-16 + 4 * breath, 0, 6),

		RightUpperArm = AnglesDeg(38 - 3 * breath + twitch * 4, -8, 13 + 2.5 * sway),
		RightLowerArm = AnglesDeg(38 + 4 * breath, 0, 0),
		RightHand = AnglesDeg(-22 - 4 * breath, 0, -8),

		LeftUpperLeg = AnglesDeg(16 - 2 * breath, 4, -4),
		LeftLowerLeg = AnglesDeg(-22 + 3 * breath, 0, 0),
		LeftFoot = AnglesDeg(10 - breath, 0, 2),

		RightUpperLeg = AnglesDeg(6 + 2 * breath, -6, 5),
		RightLowerLeg = AnglesDeg(-16 - 2 * breath, 0, 0),
		RightFoot = AnglesDeg(10, 0, -2),
	}
end

-- 2. ZombieIdle2: 抽搐警戒待机（2.8s 循环，左爪半抬、右臂低垂）
local function SampleZombieIdle2(phase: number, _t: number, _duration: number): PoseMap
	local w = phase * math.pi * 2
	local breath = math.sin(w)
	local slowSway = math.cos(w)
	local lookPulse = SmoothPulse(phase, 0.42, 0.14) - SmoothPulse(phase, 0.72, 0.14)
	local spasm = SmoothPulse(phase, 0.56, 0.065) * math.sin(phase * math.pi * 26)

	local hipDrop = -0.01 + 0.025 * breath
	return {
		LowerTorso = CFrame.new(-0.04 * slowSway, hipDrop, 0) * AnglesDeg(-6 + 2 * breath, 9 + 3 * slowSway, 3.5 * slowSway),
		UpperTorso = AnglesDeg(-26 + 4 * breath + spasm * 3, 7 - 5 * lookPulse, 4.5 + 2 * slowSway - spasm * 3),
		Head = AnglesDeg(20 - 4 * breath + spasm * 6, -12 + 20 * lookPulse + spasm * 8, 13 - 8 * lookPulse + spasm * 7),

		LeftUpperArm = AnglesDeg(66 + 6 * breath + spasm * 8, 14, -14 - 3 * slowSway),
		LeftLowerArm = AnglesDeg(36 + 5 * breath - spasm * 7, 0, 0),
		LeftHand = AnglesDeg(-28 + 6 * breath, 0, 8),

		RightUpperArm = AnglesDeg(18 + 3 * breath + spasm * 5, -5, 16 + 3 * slowSway),
		RightLowerArm = AnglesDeg(26 + 4 * breath, 0, 0),
		RightHand = AnglesDeg(-14 - 3 * breath, 0, -10),

		LeftUpperLeg = AnglesDeg(10 + 2 * breath, 6, -5),
		LeftLowerLeg = AnglesDeg(-18 - 2 * breath, 0, 0),
		LeftFoot = AnglesDeg(10, 0, 2),

		RightUpperLeg = AnglesDeg(22 - 2 * breath, -5, 4),
		RightLowerLeg = AnglesDeg(-28 + 3 * breath, 0, 0),
		RightFoot = AnglesDeg(12 - breath, 0, -2),
	}
end

-- 3. ZombieWalk1: 经典双臂前伸僵尸拖步（1.5s 循环）
local function SampleZombieWalk1(phase: number, _t: number, _duration: number): PoseMap
	local w = phase * math.pi * 2
	local s = math.sin(w)
	local c = math.cos(w)
	local dbl = math.cos(w * 2)

	-- 迈步抬腿与落脚屈膝
	local lSwing = s
	local rSwing = -s
	local lLift = math.max(0, c)
	local rLift = math.max(0, -c)

	local hipDrop = 0.03 - 0.09 * (1 - dbl) * 0.5
	return {
		LowerTorso = CFrame.new(0.11 * s, hipDrop, 0) * AnglesDeg(-4, -9 * s, 6.5 * s),
		UpperTorso = AnglesDeg(-21 - 3 * dbl, 12 * s, -8.5 * s),
		Head = AnglesDeg(14 + 4 * dbl, -6 * s, 9 * s + 6),

		-- 双臂错落前伸，微晃如僵尸探抓
		LeftUpperArm = AnglesDeg(82 + 7 * s, 10, -10 - 3 * c),
		LeftLowerArm = AnglesDeg(28 + 8 * c, 0, 0),
		LeftHand = AnglesDeg(-26 + 6 * s, 0, 6),

		RightUpperArm = AnglesDeg(68 - 8 * s, -12, 13 + 3 * c),
		RightLowerArm = AnglesDeg(36 - 8 * c, 0, 0),
		RightHand = AnglesDeg(-24 - 6 * s, 0, -8),

		LeftUpperLeg = AnglesDeg(28 * lSwing + 6, 3, -3),
		LeftLowerLeg = AnglesDeg(-12 - 30 * lLift - math.max(0, -lSwing) * 8, 0, 0),
		LeftFoot = AnglesDeg(6 + 16 * lLift - 8 * lSwing, 0, 0),

		RightUpperLeg = AnglesDeg(28 * rSwing + 6, -3, 3),
		RightLowerLeg = AnglesDeg(-12 - 30 * rLift - math.max(0, -rSwing) * 8, 0, 0),
		RightFoot = AnglesDeg(6 + 16 * rLift - 8 * rSwing, 0, 0),
	}
end

-- 4. ZombieWalk2: 瘸腿跛行僵尸步态（1.15s 循环，严格交替支撑 + 患侧顿挫下沉，消除滑步）
local function LerpNum(a: number, b: number, t: number): number
	return a + (b - a) * t
end

local function ConstSpeedAngleDeg(startDeg: number, endDeg: number, u: number): number
	local s0 = math.sin(math.rad(startDeg))
	local s1 = math.sin(math.rad(endDeg))
	return math.deg(math.asin(math.clamp(LerpNum(s0, s1, math.clamp(u, 0, 1)), -0.99, 0.99)))
end

local function SampleZombieWalk2(phase: number, _t: number, _duration: number): PoseMap
	local p = phase % 1.0

	-- 健康左腿：0.00~0.56 匀速后蹬支撑相，0.56~1.00 高抬膝大步前摆
	local lHipX, lKneeX, lFootX: number
	if p <= 0.56 then
		local u = p / 0.56
		lHipX = ConstSpeedAngleDeg(38, -26, u)
		lKneeX = -16 + 6 * math.sin(u * math.pi) - 8 * (u * u)
		local roll = LerpNum(8, -12, u)
		lFootX = math.clamp(-(lHipX + lKneeX) * 0.55 + roll, -24, 24)
	else
		local u = (p - 0.56) / 0.44
		local s = 0.5 - 0.5 * math.cos(u * math.pi)
		lHipX = LerpNum(-26, 38, s)
		lKneeX = LerpNum(-24, -16, u) - 34 * math.sin(u * math.pi)
		lFootX = -12 + 20 * math.sin(u * math.pi) + 20 * s
	end

	-- 患侧右腿：0.50~0.98 匀速后蹬支撑相（短暂双支撑衔接），其余僵硬微外展抬腿前跟（不低于支撑脚）
	local rHipX, rHipZ, rKneeX, rFootX: number
	if p >= 0.50 and p <= 0.98 then
		local u = (p - 0.50) / 0.48
		rHipX = ConstSpeedAngleDeg(28, -24, u)
		rHipZ = 8
		rKneeX = -18 - 4 * math.sin(u * math.pi) + 4 * u
		local roll = LerpNum(5, -10, u)
		rFootX = math.clamp(-(rHipX + rKneeX) * 0.55 + roll, -22, 22)
	else
		local u = if p > 0.98 then (p - 0.98) / 0.52 else (p + 0.02) / 0.52
		local s = 0.5 - 0.5 * math.cos(u * math.pi)
		rHipX = LerpNum(-24, 28, s)
		rHipZ = 9 + 11 * math.sin(u * math.pi)
		rKneeX = -16 - 26 * math.sin(u * math.pi) - 2 * s
		rFootX = -6 + 18 * math.sin(u * math.pi) + 12 * s
	end

	-- 支撑承重包络：右腿承重时明显向右下方顿挫下沉，左腿推进时撑起回正
	local rightLoad = if p >= 0.50 and p <= 0.98 then math.sin(((p - 0.50) / 0.48) * math.pi) else 0
	local leftDrive = if p <= 0.56 then math.sin((p / 0.56) * math.pi) else 0
	local netLoad = rightLoad - leftDrive

	-- 按当前支撑脚几何高度贴地估算骨盆高度（消除腾空与踩地穿模）
	local hipDrop = 0.03 - 0.04 * rightLoad + 0.02 * leftDrive
	return {
		LowerTorso = CFrame.new(0.10 * rightLoad - 0.05 * leftDrive, hipDrop, 0)
			* AnglesDeg(-4 - 3 * rightLoad, -8 * netLoad, 6.5 * rightLoad - 3.5 * leftDrive),
		UpperTorso = AnglesDeg(-17 - 6 * rightLoad, 8 * netLoad, 9 * rightLoad - 4 * leftDrive),
		Head = AnglesDeg(12 + 6 * rightLoad, -5 * netLoad, -8 * rightLoad + 5 * leftDrive + 4),

		-- 右臂蜷曲护胸，左臂低垂随步态反相大幅平衡甩动
		RightUpperArm = AnglesDeg(44 + 6 * rightLoad, -16, 14 + 3 * rightLoad),
		RightLowerArm = AnglesDeg(62 + 8 * rightLoad, 0, 0),
		RightHand = AnglesDeg(-18, 0, -8),

		LeftUpperArm = AnglesDeg(32 + 24 * netLoad, 6, -11 - 2 * rightLoad),
		LeftLowerArm = AnglesDeg(24 + 12 * math.max(0, netLoad), 0, 0),
		LeftHand = AnglesDeg(-16 + 5 * netLoad, 0, 4),

		LeftUpperLeg = AnglesDeg(lHipX, 3, -3),
		LeftLowerLeg = AnglesDeg(lKneeX, 0, 0),
		LeftFoot = AnglesDeg(lFootX, 0, 1),

		RightUpperLeg = AnglesDeg(rHipX, -6, rHipZ),
		RightLowerLeg = AnglesDeg(rKneeX, 0, 0),
		RightFoot = AnglesDeg(rFootX, 0, -3),
	}
end

-- 5. ZombieRun1: 前倾疯跑（0.76s 循环，深前倾扑抓狂奔）
local function SampleZombieRun1(phase: number, _t: number, _duration: number): PoseMap
	local w = phase * math.pi * 2
	local s = math.sin(w)
	local c = math.cos(w)
	local bounce = math.abs(c)

	local lSwing = s
	local rSwing = -s
	local lLift = math.max(0, c)
	local rLift = math.max(0, -c)

	local hipDrop = -0.10 + 0.16 * (1 - bounce)
	return {
		LowerTorso = CFrame.new(0.08 * s, hipDrop, 0) * AnglesDeg(-10, -14 * s, 5 * s),
		UpperTorso = AnglesDeg(-33 - 5 * bounce, 18 * s, -6 * s),
		-- 头部相对躯干后仰，保持双眼直视猎物
		Head = AnglesDeg(28 + 4 * bounce, -10 * s, 6 * s),

		-- 双臂大幅度向前扑抓挥舞
		LeftUpperArm = AnglesDeg(82 + 24 * rSwing, 8, -14),
		LeftLowerArm = AnglesDeg(34 + 22 * math.max(0, rSwing), 0, 0),
		LeftHand = AnglesDeg(-22, 0, 6),

		RightUpperArm = AnglesDeg(82 + 24 * lSwing, -8, 14),
		RightLowerArm = AnglesDeg(34 + 22 * math.max(0, lSwing), 0, 0),
		RightHand = AnglesDeg(-22, 0, -6),

		-- 大跨步高屈膝狂奔
		LeftUpperLeg = AnglesDeg(48 * lSwing + 6, 2, -2),
		LeftLowerLeg = AnglesDeg(-16 - 58 * lLift - math.max(0, -lSwing) * 14, 0, 0),
		LeftFoot = AnglesDeg(8 + 20 * lLift - 12 * lSwing, 0, 0),

		RightUpperLeg = AnglesDeg(48 * rSwing + 6, -2, 2),
		RightLowerLeg = AnglesDeg(-16 - 58 * rLift - math.max(0, -rSwing) * 14, 0, 0),
		RightFoot = AnglesDeg(8 + 20 * rLift - 12 * rSwing, 0, 0),
	}
end

-- 循环分段平滑插值（余弦缓动，首尾严格闭合）
type CyclicStop = { t: number, poses: PoseMap }

local function LerpPoseMap(a: PoseMap, b: PoseMap, alpha: number): PoseMap
	local out: PoseMap = {}
	for k, cfA in a do
		local cfB = b[k]
		out[k] = if cfB then cfA:Lerp(cfB, alpha) else cfA
	end
	for k, cfB in b do
		if not out[k] then
			out[k] = CFrame.identity:Lerp(cfB, alpha)
		end
	end
	return out
end

local function EvalCyclicKeyframes(phase: number, stops: { CyclicStop }): PoseMap
	local p = phase % 1.0
	local count = #stops
	if count == 0 then
		return {}
	end
	if count == 1 then
		return stops[1].poses
	end
	for i = 1, count - 1 do
		local s0 = stops[i]
		local s1 = stops[i + 1]
		if p >= s0.t and p <= s1.t then
			local span = s1.t - s0.t
			local u = if span > 1e-6 then math.clamp((p - s0.t) / span, 0, 1) else 0
			local eased = 0.5 - 0.5 * math.cos(u * math.pi)
			return LerpPoseMap(s0.poses, s1.poses, eased)
		end
	end
	local sLast = stops[count]
	local sFirst = stops[1]
	local span = (1.0 - sLast.t) + sFirst.t
	local dist = if p >= sLast.t then (p - sLast.t) else (1.0 - sLast.t + p)
	local u = if span > 1e-6 then math.clamp(dist / span, 0, 1) else 0
	local eased = 0.5 - 0.5 * math.cos(u * math.pi)
	return LerpPoseMap(sLast.poses, sFirst.poses, eased)
end

-- 6. ZombieIdle3: 参考 PixPin_2026-12-23_14-47-54.mp4 的 5.6s 写实松弛待机
local ZOMBIE_IDLE3_STOPS: { CyclicStop } = {
	-- 0.0s: 左脚微前、右脚微后的错步站姿，微驼背、歪头凝视、双臂死沉下垂
	{
		t = 0.0,
		poses = {
			LowerTorso = CFrame.new(0.02, 0.03, 0.04) * AnglesDeg(-2, -16, 2),
			UpperTorso = AnglesDeg(-10, -8, 2),
			Head = AnglesDeg(2, -10, 14),
			LeftUpperArm = AnglesDeg(8, 2, -6),
			LeftLowerArm = AnglesDeg(18, 0, 0),
			LeftHand = AnglesDeg(-10, 0, 4),
			RightUpperArm = AnglesDeg(12, -4, 7),
			RightLowerArm = AnglesDeg(24, 0, 0),
			RightHand = AnglesDeg(-12, 0, -4),
			LeftUpperLeg = AnglesDeg(18, 6, -4),
			LeftLowerLeg = AnglesDeg(-16, 0, 0),
			LeftFoot = AnglesDeg(0, 0, 2),
			RightUpperLeg = AnglesDeg(-16, -6, 4),
			RightLowerLeg = AnglesDeg(-12, 0, 0),
			RightFoot = AnglesDeg(28, 0, -2),
		},
	},
	-- 1.1s (0.20): 重心缓慢向左后移，躯干微开面向前方，头明显向左侧歪斜呆滞
	{
		t = 0.20,
		poses = {
			LowerTorso = CFrame.new(-0.08, 0.02, 0.14) * AnglesDeg(-1, 6, -4),
			UpperTorso = AnglesDeg(-8, 12, -5),
			Head = AnglesDeg(4, 6, 23),
			LeftUpperArm = AnglesDeg(10, 8, -11),
			LeftLowerArm = AnglesDeg(22, 0, 0),
			LeftHand = AnglesDeg(-14, 0, 6),
			RightUpperArm = AnglesDeg(20, -14, 5),
			RightLowerArm = AnglesDeg(36, 0, 0),
			RightHand = AnglesDeg(-16, 0, -6),
			LeftUpperLeg = AnglesDeg(22, 8, -5),
			LeftLowerLeg = AnglesDeg(-14, 0, 0),
			LeftFoot = AnglesDeg(-6, 0, 3),
			RightUpperLeg = AnglesDeg(-14, -8, 6),
			RightLowerLeg = AnglesDeg(-16, 0, 0),
			RightFoot = AnglesDeg(30, 0, -3),
		},
	},
	-- 2.0s (0.36): 维持歪头凝视，轻微后倾与呼吸沉降
	{
		t = 0.36,
		poses = {
			LowerTorso = CFrame.new(-0.06, 0.00, 0.12) * AnglesDeg(-2, 4, -3),
			UpperTorso = AnglesDeg(-9, 9, -4),
			Head = AnglesDeg(6, 4, 21),
			LeftUpperArm = AnglesDeg(12, 6, -9),
			LeftLowerArm = AnglesDeg(24, 0, 0),
			LeftHand = AnglesDeg(-12, 0, 5),
			RightUpperArm = AnglesDeg(18, -10, 6),
			RightLowerArm = AnglesDeg(32, 0, 0),
			RightHand = AnglesDeg(-14, 0, -5),
			LeftUpperLeg = AnglesDeg(20, 7, -4),
			LeftLowerLeg = AnglesDeg(-16, 0, 0),
			LeftFoot = AnglesDeg(-3, 0, 2),
			RightUpperLeg = AnglesDeg(-15, -7, 5),
			RightLowerLeg = AnglesDeg(-14, 0, 0),
			RightFoot = AnglesDeg(29, 0, -2),
		},
	},
	-- 2.9s (0.52): 重心压向左前脚，躯干前俯微转侧身，左臂自然前飘
	{
		t = 0.52,
		poses = {
			LowerTorso = CFrame.new(0.06, 0.02, -0.06) * AnglesDeg(-4, -18, 3),
			UpperTorso = AnglesDeg(-14, -14, 4),
			Head = AnglesDeg(0, -14, 10),
			LeftUpperArm = AnglesDeg(22, 4, -8),
			LeftLowerArm = AnglesDeg(22, 0, 0),
			LeftHand = AnglesDeg(-14, 0, 4),
			RightUpperArm = AnglesDeg(4, -2, 8),
			RightLowerArm = AnglesDeg(18, 0, 0),
			RightHand = AnglesDeg(-10, 0, -4),
			LeftUpperLeg = AnglesDeg(14, 5, -3),
			LeftLowerLeg = AnglesDeg(-20, 0, 0),
			LeftFoot = AnglesDeg(6, 0, 1),
			RightUpperLeg = AnglesDeg(-20, -6, 4),
			RightLowerLeg = AnglesDeg(-10, 0, 0),
			RightFoot = AnglesDeg(30, 0, -2),
		},
	},
	-- 3.8s (0.68): 右转慢扫，头部略微仰起水平前视，右臂死沉向后垂落
	{
		t = 0.68,
		poses = {
			LowerTorso = CFrame.new(0.04, 0.04, -0.02) * AnglesDeg(-1, -24, 2),
			UpperTorso = AnglesDeg(-7, -18, 2),
			Head = AnglesDeg(12, -20, 4),
			LeftUpperArm = AnglesDeg(14, 2, -6),
			LeftLowerArm = AnglesDeg(16, 0, 0),
			LeftHand = AnglesDeg(-8, 0, 3),
			RightUpperArm = AnglesDeg(-6, -4, 9),
			RightLowerArm = AnglesDeg(16, 0, 0),
			RightHand = AnglesDeg(-8, 0, -4),
			LeftUpperLeg = AnglesDeg(16, 5, -3),
			LeftLowerLeg = AnglesDeg(-14, 0, 0),
			LeftFoot = AnglesDeg(-2, 0, 2),
			RightUpperLeg = AnglesDeg(-18, -6, 4),
			RightLowerLeg = AnglesDeg(-12, 0, 0),
			RightFoot = AnglesDeg(30, 0, -2),
		},
	},
	-- 4.55s (0.81): 重心短暂回中微开，头部重新微歪带出松弛感
	{
		t = 0.81,
		poses = {
			LowerTorso = CFrame.new(-0.04, 0.02, 0.08) * AnglesDeg(-2, -2, -2),
			UpperTorso = AnglesDeg(-9, 2, -3),
			Head = AnglesDeg(2, 2, 16),
			LeftUpperArm = AnglesDeg(18, 6, -9),
			LeftLowerArm = AnglesDeg(20, 0, 0),
			LeftHand = AnglesDeg(-12, 0, 5),
			RightUpperArm = AnglesDeg(10, -6, 8),
			RightLowerArm = AnglesDeg(22, 0, 0),
			RightHand = AnglesDeg(-12, 0, -4),
			LeftUpperLeg = AnglesDeg(20, 6, -4),
			LeftLowerLeg = AnglesDeg(-16, 0, 0),
			LeftFoot = AnglesDeg(-3, 0, 2),
			RightUpperLeg = AnglesDeg(-15, -6, 5),
			RightLowerLeg = AnglesDeg(-14, 0, 0),
			RightFoot = AnglesDeg(29, 0, -2),
		},
	},
	-- 5.1s (0.91): 垂头沉肩缓冲过渡回起始错步态
	{
		t = 0.91,
		poses = {
			LowerTorso = CFrame.new(0.01, 0.02, 0.04) * AnglesDeg(-3, -12, 1),
			UpperTorso = AnglesDeg(-12, -6, 2),
			Head = AnglesDeg(-2, -6, 15),
			LeftUpperArm = AnglesDeg(12, 4, -7),
			LeftLowerArm = AnglesDeg(20, 0, 0),
			LeftHand = AnglesDeg(-12, 0, 4),
			RightUpperArm = AnglesDeg(10, -4, 7),
			RightLowerArm = AnglesDeg(22, 0, 0),
			RightHand = AnglesDeg(-12, 0, -4),
			LeftUpperLeg = AnglesDeg(18, 6, -4),
			LeftLowerLeg = AnglesDeg(-17, 0, 0),
			LeftFoot = AnglesDeg(1, 0, 2),
			RightUpperLeg = AnglesDeg(-16, -6, 4),
			RightLowerLeg = AnglesDeg(-12, 0, 0),
			RightFoot = AnglesDeg(28, 0, -2),
		},
	},
}

local function SampleZombieIdle3(phase: number, _t: number, _duration: number): PoseMap
	local base = EvalCyclicKeyframes(phase, ZOMBIE_IDLE3_STOPS)
	local breath = math.sin(phase * math.pi * 4)
	-- 叠加极轻的呼吸起伏，增加活体死沉质感
	local out = table.clone(base)
	out.UpperTorso = base.UpperTorso * AnglesDeg(1.5 * breath, 0, 0)
	out.Head = base.Head * AnglesDeg(-1.8 * breath, 0, 1.2 * breath)
	return out
end

-- 7. ZombieWalk3: 写实沉重拖步（1.65s 循环，双臂死沉下垂惯性甩动、微驼背歪头）
local function SampleZombieWalk3(phase: number, _t: number, _duration: number): PoseMap
	local w = phase * math.pi * 2
	local s = math.sin(w)
	local c = math.cos(w)
	-- 滞后相位的双臂死沉摆动（模拟无力惯性）
	local armLag = math.sin(w - 0.55)
	local dbl = math.cos(w * 2)

	local lSwing = s
	local rSwing = -s
	local lLift = math.max(0, c)
	local rLift = math.max(0, -c)

	local hipDrop = 0.04 - 0.08 * (1 - dbl) * 0.5
	return {
		LowerTorso = CFrame.new(0.10 * s, hipDrop, 0) * AnglesDeg(-3, -7.5 * s, 5.5 * s),
		UpperTorso = AnglesDeg(-12 - 2.5 * dbl, 9 * s, -6.5 * s),
		Head = AnglesDeg(10 + 3 * dbl, -5 * s, 11 + 5 * s),

		-- 双臂自然死沉下垂，随躯干扭转小幅滞后晃动，不平举
		LeftUpperArm = AnglesDeg(13 - 10 * armLag, 3, -7 - 2 * c),
		LeftLowerArm = AnglesDeg(22 + 6 * math.max(0, -armLag), 0, 0),
		LeftHand = AnglesDeg(-12 + 4 * armLag, 0, 4),

		RightUpperArm = AnglesDeg(15 + 10 * armLag, -4, 8 + 2 * c),
		RightLowerArm = AnglesDeg(24 + 6 * math.max(0, armLag), 0, 0),
		RightHand = AnglesDeg(-12 - 4 * armLag, 0, -4),

		-- 低抬脚沉重拖步
		LeftUpperLeg = AnglesDeg(22 * lSwing + 4, 3, -2),
		LeftLowerLeg = AnglesDeg(-10 - 20 * lLift - math.max(0, -lSwing) * 6, 0, 0),
		LeftFoot = AnglesDeg(6 + 10 * lLift - 12 * lSwing, 0, 0),

		RightUpperLeg = AnglesDeg(22 * rSwing + 4, -3, 2),
		RightLowerLeg = AnglesDeg(-10 - 20 * rLift - math.max(0, -rSwing) * 6, 0, 0),
		RightFoot = AnglesDeg(6 + 10 * rLift - 12 * rSwing, 0, 0),
	}
end

local ANIM_SPECS: { AnimSpec } = {
	{
		name = "ZombieIdle1",
		caption = "01 ZombieIdle1\nHunch Breath",
		duration = 2.4,
		priority = Enum.AnimationPriority.Idle,
		previewTime = 0.6,
		faceIndex = 1,
		sample = SampleZombieIdle1,
	},
	{
		name = "ZombieIdle2",
		caption = "02 ZombieIdle2\nTwitch Claw",
		duration = 2.8,
		priority = Enum.AnimationPriority.Idle,
		previewTime = 1.15,
		faceIndex = 2,
		sample = SampleZombieIdle2,
	},
	{
		name = "ZombieWalk1",
		caption = "03 ZombieWalk1\nArms Shamble",
		duration = 1.5,
		priority = Enum.AnimationPriority.Movement,
		previewTime = 0.36,
		faceIndex = 3,
		sample = SampleZombieWalk1,
	},
	{
		name = "ZombieWalk2",
		caption = "04 ZombieWalk2\nLimp Drag",
		duration = 1.15,
		priority = Enum.AnimationPriority.Movement,
		previewTime = 0.28,
		faceIndex = 1,
		sample = SampleZombieWalk2,
	},
	{
		name = "ZombieRun1",
		caption = "05 ZombieRun1\nFrenzy Lunge",
		duration = 0.76,
		priority = Enum.AnimationPriority.Movement,
		previewTime = 0.19,
		faceIndex = 2,
		sample = SampleZombieRun1,
	},
	{
		name = "ZombieIdle3",
		caption = "06 ZombieIdle3\nRef Loose Idle",
		duration = 5.6,
		priority = Enum.AnimationPriority.Idle,
		previewTime = 1.1,
		faceIndex = 3,
		sample = SampleZombieIdle3,
	},
	{
		name = "ZombieWalk3",
		caption = "07 ZombieWalk3\nRef Heavy Walk",
		duration = 1.65,
		priority = Enum.AnimationPriority.Movement,
		previewTime = 0.42,
		faceIndex = 1,
		sample = SampleZombieWalk3,
	},
}

local function BuildSequence(spec: AnimSpec): KeyframeSequence
	local seq = Instance.new("KeyframeSequence")
	seq.Name = spec.name
	seq.Loop = true
	seq.Priority = spec.priority

	local totalFrames = math.max(2, math.floor(spec.duration * FPS + 0.5))
	local startPoses = spec.sample(0, 0, spec.duration)
	for i = 0, totalFrames do
		local phase = if i == totalFrames then 0 else i / totalFrames
		local t = if i == totalFrames then spec.duration else (i / totalFrames) * spec.duration
		local poses = if i == totalFrames then startPoses else spec.sample(phase, t, spec.duration)
		WriteKeyframe(seq, t, poses)
	end
	return seq
end

local function ApplyFaceTexture(rig: Model, textureUri: string): ()
	local shell = rig:FindFirstChild("FaceShell")
	if not shell or not shell:IsA("BasePart") then
		return
	end
	local decal = shell:FindFirstChild("FaceDecal")
	if decal and decal:IsA("Decal") then
		decal.Texture = textureUri
		decal.Transparency = 0
	end
end

local function ApplyStaticPose(rig: Model, poses: PoseMap): ()
	local motorByPart1: { [string]: Motor6D } = {}
	for _, desc in rig:GetDescendants() do
		if desc:IsA("Motor6D") and desc.Part1 then
			motorByPart1[desc.Part1.Name] = desc
			if desc:GetAttribute("BaseC0") == nil then
				desc:SetAttribute("BaseC0", desc.C0)
			end
		end
	end
	for partName, cf in poses do
		local motor = motorByPart1[partName]
		if motor then
			local baseC0 = motor:GetAttribute("BaseC0")
			if typeof(baseC0) == "CFrame" then
				motor.C0 = baseC0 * cf
			end
			motor.Transform = CFrame.identity
		end
	end
end

local function PlaceRigOnDeck(rig: Model, x: number, z: number, deckTopY: number): number
	local hrp = rig:FindFirstChild("HumanoidRootPart")
	assert(hrp and hrp:IsA("BasePart"), "Missing HumanoidRootPart on WhiteR15-People")

	-- 先摆放到参考高度，计算脚底与 HRP 的垂直距离，避免写死偏移
	rig:PivotTo(CFrame.new(x, deckTopY + 5, z))
	local lowestY = math.huge
	for _, desc in rig:GetDescendants() do
		if desc:IsA("BasePart") and desc.Name ~= "HumanoidRootPart" and desc.Name ~= "FaceShell" then
			local bottom = desc.Position.Y - desc.Size.Y * 0.5
			if bottom < lowestY then
				lowestY = bottom
			end
		end
	end
	local footOffset = hrp.Position.Y - lowestY
	local targetRootY = deckTopY + footOffset
	rig:PivotTo(CFrame.new(x, targetRootY, z))
	return targetRootY
end

local function MakeCaptionPart(parent: Instance, text: string, x: number, y: number, z: number): Part
	local part = Instance.new("Part")
	part.Name = "Caption"
	part.Size = Vector3.new(5.4, 1.4, 0.12)
	part.Position = Vector3.new(x, y, z)
	part.Anchored = true
	part.CanCollide = false
	part.CanQuery = false
	part.CanTouch = false
	part.Material = Enum.Material.SmoothPlastic
	part.Color = Color3.fromRGB(22, 24, 34)
	part.Parent = parent

	local gui = Instance.new("SurfaceGui")
	gui.Face = Enum.NormalId.Front
	gui.SizingMode = Enum.SurfaceGuiSizingMode.PixelsPerStud
	gui.PixelsPerStud = 60
	gui.AlwaysOnTop = false
	gui.LightInfluence = 0
	gui.Parent = part

	local label = Instance.new("TextLabel")
	label.Size = UDim2.fromScale(1, 1)
	label.BackgroundTransparency = 1
	label.Font = Enum.Font.GothamBold
	label.Text = text
	label.TextColor3 = Color3.fromRGB(235, 242, 255)
	label.TextScaled = true
	label.Parent = gui

	local pad = Instance.new("UIPadding")
	pad.PaddingTop = UDim.new(0.12, 0)
	pad.PaddingBottom = UDim.new(0.12, 0)
	pad.PaddingLeft = UDim.new(0.08, 0)
	pad.PaddingRight = UDim.new(0.08, 0)
	pad.Parent = label

	return part
end

local function MakePreviewPlayerScript(): Script
	local scriptInst = Instance.new("Script")
	scriptInst.Name = "PlayNightZombiePreview"
	scriptInst.RunContext = Enum.RunContext.Client
	scriptInst.Source = [[-- 运行态循环播放夜间僵尸动作预览
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local KeyframeSequenceProvider = game:GetService("KeyframeSequenceProvider")
local animFolder = ReplicatedStorage:WaitForChild("DemonShop_Animations")
local stage = script.Parent

for _, child in stage:GetChildren() do
	if child:IsA("Folder") then
		local rig = child:FindFirstChildWhichIsA("Model")
		if rig then
			for _, desc in rig:GetDescendants() do
				if desc:IsA("Motor6D") then
					local baseC0 = desc:GetAttribute("BaseC0")
					if typeof(baseC0) == "CFrame" then
						desc.C0 = baseC0
					end
				end
			end
		end
		local animName = rig and rig:GetAttribute("PreviewZombieAnim")
		local hum = rig and rig:FindFirstChildOfClass("Humanoid")
		local animator = hum and (hum:FindFirstChildOfClass("Animator") or Instance.new("Animator", hum))
		local seq = if typeof(animName) == "string" then animFolder:FindFirstChild(animName) else nil
		if animator and seq and seq:IsA("KeyframeSequence") then
			local uri = KeyframeSequenceProvider:RegisterKeyframeSequence(seq)
			local anim = Instance.new("Animation")
			anim.AnimationId = uri
			local track = animator:LoadAnimation(anim)
			track.Looped = true
			track.Priority = seq.Priority
			track:Play(0.1)
		end
	end
end
]]
	return scriptInst
end

local function StartEditPreview(stage: Folder, animFolder: Instance): { stop: (restore: boolean?) -> (), eventName: string }
	local RunService = game:GetService("RunService")
	local g: any = _G
	local prev = g.__NightZombieEditPreview
	if prev and type(prev.stop) == "function" then
		pcall(prev.stop, true)
		g.__NightZombieEditPreview = nil
	end

	stage:SetAttribute("EditPreviewPlaying", true)
	if stage:GetAttribute("EditPreviewSpeed") == nil then
		stage:SetAttribute("EditPreviewSpeed", 1)
	end

	type FrameData = { t: number, poses: { [string]: CFrame } }
	type MotorEntry = { motor: Motor6D, baseC0: CFrame, partName: string }
	type RigEntry = { rig: Model, duration: number, frames: { FrameData }, motors: { MotorEntry } }

	local rigs: { RigEntry } = {}
	for _, child in stage:GetChildren() do
		if child:IsA("Folder") then
			local rig = child:FindFirstChildWhichIsA("Model")
			local animName = rig and rig:GetAttribute("PreviewZombieAnim")
			local seq = if typeof(animName) == "string" then animFolder:FindFirstChild(animName) else nil
			if rig and seq and seq:IsA("KeyframeSequence") then
				local kfs = seq:GetKeyframes() :: { any }
				table.sort(kfs, function(a: Keyframe, b: Keyframe): boolean
					return a.Time < b.Time
				end)
				local frames: { FrameData } = {}
				for _, kf in kfs do
					if (kf :: Instance):IsA("Keyframe") then
						local poses: { [string]: CFrame } = {}
						local function collect(inst: Instance): ()
							if inst:IsA("Pose") then
								poses[inst.Name] = inst.CFrame
							end
							for _, c in inst:GetChildren() do
								collect(c)
							end
						end
						collect(kf)
						table.insert(frames, { t = (kf :: Keyframe).Time, poses = poses })
					end
				end
				local duration = if #frames > 0 then math.max(0.05, frames[#frames].t) else 1
				local motors: { MotorEntry } = {}
				for _, desc in rig:GetDescendants() do
					if desc:IsA("Motor6D") and desc.Part1 then
						local baseC0 = desc:GetAttribute("BaseC0")
						if typeof(baseC0) ~= "CFrame" then
							baseC0 = desc.C0
							desc:SetAttribute("BaseC0", baseC0)
						end
						table.insert(motors, { motor = desc, baseC0 = baseC0 :: CFrame, partName = desc.Part1.Name })
					end
				end
				table.insert(rigs, { rig = rig, duration = duration, frames = frames, motors = motors })
			end
		end
	end

	local function SampleFrames(frames: { FrameData }, targetT: number): ({ [string]: CFrame }, { [string]: CFrame }, number)
		local count = #frames
		if count == 0 then
			return {}, {}, 0
		end
		if count == 1 or targetT <= frames[1].t then
			return frames[1].poses, frames[1].poses, 0
		end
		if targetT >= frames[count].t then
			return frames[count].poses, frames[count].poses, 0
		end
		local lo, hi = 1, count
		while hi - lo > 1 do
			local mid = (lo + hi) // 2
			if frames[mid].t <= targetT then
				lo = mid
			else
				hi = mid
			end
		end
		local f0, f1 = frames[lo], frames[hi]
		local span = f1.t - f0.t
		local alpha = if span > 1e-6 then math.clamp((targetT - f0.t) / span, 0, 1) else 0
		return f0.poses, f1.poses, alpha
	end

	local elapsed = 0
	local conn: RBXScriptConnection? = nil
	local stopped = false

	local function Stop(restore: boolean?): ()
		if stopped then
			return
		end
		stopped = true
		if conn then
			conn:Disconnect()
			conn = nil
		end
		if restore then
			for _, entry in rigs do
				for _, me in entry.motors do
					if me.motor.Parent then
						me.motor.C0 = me.baseC0
						me.motor.Transform = CFrame.identity
					end
				end
			end
		end
	end

	local function Step(dt: number): ()
		if stopped then
			return
		end
		if not stage.Parent or RunService:IsRunning() then
			Stop(true)
			return
		end
		if stage:GetAttribute("EditPreviewPlaying") == false then
			return
		end
		local speedAttr = stage:GetAttribute("EditPreviewSpeed")
		local speed = if type(speedAttr) == "number" then math.clamp(speedAttr, 0, 5) else 1
		elapsed += math.clamp(dt, 0, 0.1) * speed
		for _, entry in rigs do
			local p0, p1, alpha = SampleFrames(entry.frames, elapsed % entry.duration)
			for _, me in entry.motors do
				if me.motor.Parent then
					local c0 = p0[me.partName] or CFrame.identity
					local c1 = p1[me.partName] or c0
					local poseCF = if alpha > 0 then c0:Lerp(c1, alpha) else c0
					me.motor.C0 = me.baseC0 * poseCF
					me.motor.Transform = CFrame.identity
				end
			end
		end
	end

	local eventName = "Heartbeat"
	local okRender, renderConn = pcall(function(): RBXScriptConnection
		return RunService.RenderStepped:Connect(Step)
	end)
	if okRender and renderConn then
		conn = renderConn
		eventName = "RenderStepped"
	else
		conn = RunService.Heartbeat:Connect(Step)
	end

	local handle = { stop = Stop, eventName = eventName }
	g.__NightZombieEditPreview = handle
	return handle
end

local function BuildAll(): { [string]: any }
	local template = Workspace:FindFirstChild("WhiteR15-People")
	assert(template and template:IsA("Model"), "Workspace.WhiteR15-People not found")

	local animFolder = ReplicatedStorage:FindFirstChild("DemonShop_Animations")
	if not animFolder then
		animFolder = Instance.new("Folder")
		animFolder.Name = "DemonShop_Animations"
		animFolder.Parent = ReplicatedStorage
	end

	local builtSeqs: { [string]: KeyframeSequence } = {}
	local summaryAnims: { any } = {}
	for _, spec in ANIM_SPECS do
		local old = animFolder:FindFirstChild(spec.name)
		if old then
			old:Destroy()
		end
		local seq = BuildSequence(spec)
		seq.Parent = animFolder
		builtSeqs[spec.name] = seq

		local kfs = seq:GetKeyframes() :: { any }
		table.sort(kfs, function(a: Keyframe, b: Keyframe): boolean
			return a.Time < b.Time
		end)
		table.insert(summaryAnims, {
			name = spec.name,
			duration = spec.duration,
			frameCount = #kfs,
			loop = seq.Loop,
			priority = seq.Priority.Name,
		})
	end

	-- 幂等重建 NightZombiePreview
	local oldStage = Workspace:FindFirstChild("NightZombiePreview")
	if oldStage then
		oldStage:Destroy()
	end
	local stage = Instance.new("Folder")
	stage.Name = "NightZombiePreview"

	local totalSpan = (#ANIM_SPECS - 1) * DECK_SPACING
	local startX = STAGE_CENTER_X - totalSpan * 0.5
	local editorX = startX + #ANIM_SPECS * DECK_SPACING + 2.5

	-- 深色夜间氛围背板
	local backdrop = Instance.new("Part")
	backdrop.Name = "Backdrop"
	backdrop.Size = Vector3.new((editorX - startX) + 14, 14, 0.5)
	backdrop.Position = Vector3.new((startX + editorX) * 0.5, 7, BACKDROP_Z)
	backdrop.Anchored = true
	backdrop.CanCollide = false
	backdrop.Material = Enum.Material.SmoothPlastic
	backdrop.Color = Color3.fromRGB(16, 18, 28)
	backdrop.Parent = stage

	local rigSummaries: { any } = {}
	for index, spec in ANIM_SPECS do
		local slotFolder = Instance.new("Folder")
		slotFolder.Name = string.format("%02d_%s", index, spec.name)
		slotFolder.Parent = stage

		local x = startX + (index - 1) * DECK_SPACING

		local deck = Instance.new("Part")
		deck.Name = "Deck"
		deck.Size = DECK_SIZE
		deck.Position = Vector3.new(x, DECK_TOP_Y * 0.5, RIG_Z)
		deck.Anchored = true
		deck.Material = Enum.Material.Slate
		deck.Color = Color3.fromRGB(36, 40, 52)
		deck.Parent = slotFolder

		MakeCaptionPart(slotFolder, spec.caption, x, 7.6, BACKDROP_Z - 1.1)

		local rig = template:Clone()
		rig.Name = "Preview_" .. spec.name
		rig:SetAttribute("PreviewZombieAnim", spec.name)
		local faceTex = MONSTER_FACE_TEXTURES[spec.faceIndex]
		ApplyFaceTexture(rig, faceTex)
		local rootY = PlaceRigOnDeck(rig, x, RIG_Z, DECK_TOP_Y)

		for _, desc in rig:GetDescendants() do
			if desc:IsA("BasePart") then
				desc.Anchored = (desc.Name == "HumanoidRootPart")
			end
		end

		local previewPhase = (spec.previewTime / spec.duration) % 1.0
		ApplyStaticPose(rig, spec.sample(previewPhase, spec.previewTime, spec.duration))
		rig.Parent = slotFolder

		table.insert(rigSummaries, {
			name = rig.Name,
			x = math.round(x * 100) / 100,
			z = RIG_Z,
			rootY = math.round(rootY * 1000) / 1000,
			faceTexture = faceTex,
			anim = spec.name,
		})
	end

	-- Animation Editor 专用 Rig（挂 AnimSaves 含全部 5 套 KeyframeSequence）
	local editorRig = template:Clone()
	editorRig.Name = "NightZombieEditorRig"
	ApplyFaceTexture(editorRig, MONSTER_FACE_TEXTURES[3])
	PlaceRigOnDeck(editorRig, editorX, RIG_Z, 0)
	for _, desc in editorRig:GetDescendants() do
		if desc:IsA("BasePart") then
			desc.Anchored = (desc.Name == "HumanoidRootPart")
		end
	end
	local animSaves = Instance.new("Folder")
	animSaves.Name = "AnimSaves"
	animSaves.Parent = editorRig
	for _, spec in ANIM_SPECS do
		local copy = builtSeqs[spec.name]:Clone()
		copy.Parent = animSaves
	end
	editorRig.Parent = stage

	local editorDeck = Instance.new("Part")
	editorDeck.Name = "EditorRigLabel"
	editorDeck.Size = Vector3.new(4.8, 1.3, 0.12)
	editorDeck.Position = Vector3.new(editorX, 7.6, BACKDROP_Z - 1.1)
	editorDeck.Anchored = true
	editorDeck.CanCollide = false
	editorDeck.Material = Enum.Material.SmoothPlastic
	editorDeck.Color = Color3.fromRGB(32, 46, 36)
	editorDeck.Parent = stage

	local edGui = Instance.new("SurfaceGui")
	edGui.Face = Enum.NormalId.Front
	edGui.SizingMode = Enum.SurfaceGuiSizingMode.PixelsPerStud
	edGui.PixelsPerStud = 60
	edGui.LightInfluence = 0
	edGui.Parent = editorDeck
	local edLabel = Instance.new("TextLabel")
	edLabel.Size = UDim2.fromScale(1, 1)
	edLabel.BackgroundTransparency = 1
	edLabel.Font = Enum.Font.GothamBold
	edLabel.Text = "AnimEditor Rig\n(5 AnimSaves)"
	edLabel.TextColor3 = Color3.fromRGB(190, 255, 200)
	edLabel.TextScaled = true
	edLabel.Parent = edGui

	MakePreviewPlayerScript().Parent = stage
	stage.Parent = Workspace

	local editHandle = StartEditPreview(stage, animFolder)

	return {
		stagePath = stage:GetFullName(),
		center = { STAGE_CENTER_X, 0, RIG_Z },
		backdropZ = BACKDROP_Z,
		editPreviewEvent = editHandle.eventName,
		animations = summaryAnims,
		rigs = rigSummaries,
		editorRig = {
			name = editorRig.Name,
			x = math.round(editorX * 100) / 100,
			z = RIG_Z,
			faceTexture = MONSTER_FACE_TEXTURES[3],
		},
	}
end

return BuildAll()
