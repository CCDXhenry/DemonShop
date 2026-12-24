-- 程序化构建 R6 打手警戒休息动画 BruteRestAlert（站立微喘 + 左右环顾巡视）与 Studio Edit 动态预览
--!strict

local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")
local Workspace = game:GetService("Workspace")

local FPS = 30
local DURATION = 3.0
local DECK_TOP_Y = 0.4
local DECK_SIZE = Vector3.new(6.0, DECK_TOP_Y, 6.0)
local DECK_SPACING = 8.5
local STAGE_CENTER_X = 250.0
local RIG_Z = 48.0
local BACKDROP_Z = RIG_Z + 4.5

-- 标准 R6 Motor6D 默认 C0 / C1（与游戏场景 HellBrute_1 / HellBrute_2 一致）
local STANDARD_R6_MOTORS: { [string]: { c0: CFrame, c1: CFrame } } = {
	RootJoint = {
		c0 = CFrame.new(0, 0, 0, -1, 0, 0, 0, 0, 1, 0, 1, 0),
		c1 = CFrame.new(0, 0, 0, -1, 0, 0, 0, 0, 1, 0, 1, 0),
	},
	Neck = {
		c0 = CFrame.new(0, 1, 0, -1, 0, 0, 0, 0, 1, 0, 1, 0),
		c1 = CFrame.new(0, -0.5, 0, -1, 0, 0, 0, 0, 1, 0, 1, 0),
	},
	["Right Shoulder"] = {
		c0 = CFrame.new(1, 0.5, 0, 0, 0, 1, 0, 1, 0, -1, 0, 0),
		c1 = CFrame.new(-0.5, 0.5, 0, 0, 0, 1, 0, 1, 0, -1, 0, 0),
	},
	["Left Shoulder"] = {
		c0 = CFrame.new(-1, 0.5, 0, 0, 0, -1, 0, 1, 0, 1, 0, 0),
		c1 = CFrame.new(0.5, 0.5, 0, 0, 0, -1, 0, 1, 0, 1, 0, 0),
	},
	["Right Hip"] = {
		c0 = CFrame.new(1, -1, 0, 0, 0, 1, 0, 1, 0, -1, 0, 0),
		c1 = CFrame.new(0.5, 1, 0, 0, 0, 1, 0, 1, 0, -1, 0, 0),
	},
	["Left Hip"] = {
		c0 = CFrame.new(-1, -1, 0, 0, 0, -1, 0, 1, 0, 1, 0, 0),
		c1 = CFrame.new(-0.5, 1, 0, 0, 0, -1, 0, 1, 0, 1, 0, 0),
	},
}

type PoseMap = { [string]: CFrame }

-- 将角色局部空间（+X 右、+Y 上、-Z 前）的增量变换转换为 Motor6D.Transform（即 Pose.CFrame）
local function LocalDeltaToTransform(motorName: string, deltaCF: CFrame): CFrame
	local info = STANDARD_R6_MOTORS[motorName]
	local rot = info.c0.Rotation
	return rot:Inverse() * deltaCF * rot
end

-- 计算精确逆变换，使 R6 双腿在世界空间 100% 锁死不动（零位移、零旋转、零浮沉）
local function LockLegToWorld(motorName: string, torsoDelta: CFrame): CFrame
	local c0 = STANDARD_R6_MOTORS[motorName].c0
	return c0:Inverse() * torsoDelta:Inverse() * c0
end

local function AnglesDeg(rx: number, ry: number, rz: number): CFrame
	return CFrame.Angles(math.rad(rx), math.rad(ry), math.rad(rz))
end

local function SmoothStep(x: number): number
	local t = math.clamp(x, 0, 1)
	return t * t * (3 - 2 * t)
end

-- 计算左右环顾巡视的归一化曲线（+1 为向左看，-1 为向右看，0 为正前方）
local function EvalScanYaw(phase: number): number
	if phase < 0.12 then
		return 0
	elseif phase < 0.36 then
		return SmoothStep((phase - 0.12) / (0.36 - 0.12))
	elseif phase < 0.48 then
		return 1
	elseif phase < 0.76 then
		return 1 - 2 * SmoothStep((phase - 0.48) / (0.76 - 0.48))
	elseif phase < 0.88 then
		return -1
	else
		return -1 + SmoothStep((phase - 0.88) / (1.0 - 0.88))
	end
end

-- 采样 R6 打手警戒休息动画（键为 Part1 名称）
local function SampleBruteRestAlert(phase: number): PoseMap
	-- 双次深呼吸微喘节律（b in [-1, 1]：+1 吸气挺胸，-1 呼气微沉）
	local breathWave = math.sin(phase * math.pi * 4)
	local inhale = math.max(0, breathWave)
	local exhale = math.max(0, -breathWave)

	-- 左右环顾巡视曲线（+1 向左，-1 向右）
	local scan = EvalScanYaw(phase)
	local scanAbs = math.abs(scan)

	-- 重心轻微左右偏移，收紧腰腿接缝避免错位，同时消除木偶感
	local swayX = -0.015 * scan + 0.005 * math.sin(phase * math.pi * 2)

	-- 躯干垂直起伏与俯仰微喘（保留呼吸感并收紧腰腿接缝）
	local torsoY = 0.032 * inhale - 0.045 * exhale
	local torsoPitch = 3.0 * inhale - 4.5 * exhale - 1.0 * scanAbs
	local torsoYaw = 6.5 * scan
	local torsoRoll = -1.5 * scan + 0.5 * math.sin(phase * math.pi * 2)

	local torsoDelta = CFrame.new(swayX, torsoY, 0) * AnglesDeg(torsoPitch, torsoYaw, torsoRoll)

	-- 头部左右扫视（补足 4° 补偿扭腰收紧，维持原总环顾视角）并带轻微警惕倾角与呼吸补偿
	local headYaw = 40.5 * scan
	local headPitch = -2.0 * inhale + 3.2 * exhale + 2.5 * scanAbs
	local headRoll = -4.0 * scan
	local headDelta = AnglesDeg(headPitch, headYaw, headRoll)

	-- 右臂保持放松微戒备（吸气肩微抬、向左巡视时略微收紧前抬）
	local rightArmShiftY = 0.045 * inhale - 0.025 * exhale
	local rightArmPitch = -8.0 - 4.0 * inhale + 3.0 * exhale + 6.5 * math.max(0, scan)
	local rightArmRoll = 7.0 + 3.5 * inhale + 1.5 * scanAbs
	local rightArmYaw = -4.0 * scan
	local rightArmDelta = CFrame.new(0, rightArmShiftY, 0) * AnglesDeg(rightArmPitch, rightArmYaw, rightArmRoll)

	-- 左臂保持自然放松微摆（Lv1 扛人时 BodyCarry Action4 会自动覆盖左臂）
	local leftArmShiftY = 0.04 * inhale - 0.025 * exhale
	local leftArmPitch = -4.0 - 3.5 * inhale + 3.0 * exhale - 4.0 * scan
	local leftArmRoll = -6.5 - 3.5 * inhale
	local leftArmYaw = 3.0 * scan
	local leftArmDelta = CFrame.new(0, leftArmShiftY, 0) * AnglesDeg(leftArmPitch, leftArmYaw, leftArmRoll)

	-- 双腿通过精确逆变换 100% 锁死在地面不动（零滑步、零旋转、零浮沉）
	return {
		Torso = LocalDeltaToTransform("RootJoint", torsoDelta),
		Head = LocalDeltaToTransform("Neck", headDelta),
		["Right Arm"] = LocalDeltaToTransform("Right Shoulder", rightArmDelta),
		["Left Arm"] = LocalDeltaToTransform("Left Shoulder", leftArmDelta),
		["Left Leg"] = LockLegToWorld("Left Hip", torsoDelta),
		["Right Leg"] = LockLegToWorld("Right Hip", torsoDelta),
	}
end

-- 模拟 Lv1 徒手扛人时左臂被 BodyCarry（Action4）覆盖后的姿态，仅用于第二个对比展位
local function LeftCarryArmOverride(): CFrame
	-- 抬高并外展左臂托住肩上白膜
	return LocalDeltaToTransform("Left Shoulder", CFrame.new(0, 0.08, 0) * AnglesDeg(122, -16, -24))
end

local function MakePose(name: string, cf: CFrame, parent: Instance): Pose
	local pose = Instance.new("Pose")
	pose.Name = name
	pose.CFrame = cf
	pose.EasingStyle = Enum.PoseEasingStyle.Linear
	pose.EasingDirection = Enum.PoseEasingDirection.InOut
	pose.Weight = 1
	pose.Parent = parent
	return pose
end

local function BuildKeyframeSequence(): KeyframeSequence
	local seq = Instance.new("KeyframeSequence")
	seq.Name = "BruteRestAlert"
	seq.Loop = true
	seq.Priority = Enum.AnimationPriority.Action

	local totalFrames = math.floor(DURATION * FPS + 0.5)
	local startPoses = SampleBruteRestAlert(0)

	for i = 0, totalFrames do
		local phase = if i == totalFrames then 0 else i / totalFrames
		local t = if i == totalFrames then DURATION else (i / totalFrames) * DURATION
		local poses = if i == totalFrames then startPoses else SampleBruteRestAlert(phase)

		local kf = Instance.new("Keyframe")
		kf.Name = string.format("KF_%03d", i)
		kf.Time = t
		kf.Parent = seq

		local hrpPose = MakePose("HumanoidRootPart", CFrame.identity, kf)
		local torsoPose = MakePose("Torso", poses.Torso, hrpPose)
		MakePose("Head", poses.Head, torsoPose)
		MakePose("Left Arm", poses["Left Arm"], torsoPose)
		MakePose("Right Arm", poses["Right Arm"], torsoPose)
		MakePose("Left Leg", poses["Left Leg"], torsoPose)
		MakePose("Right Leg", poses["Right Leg"], torsoPose)
	end

	return seq
end

local function ResetRigToStandardR6(rig: Model): ()
	-- 清理多余脚本与旧预览引用，确保标准 R6 干净可播
	for _, child in rig:GetChildren() do
		if child:IsA("LuaSourceContainer") or child.Name == "AnimSaves" or child:IsA("Tool") then
			child:Destroy()
		end
	end
	for _, desc in rig:GetDescendants() do
		if desc:IsA("Motor6D") then
			local std = STANDARD_R6_MOTORS[desc.Name]
			if std then
				desc.C0 = std.c0
				desc.C1 = std.c1
			end
			desc.Transform = CFrame.identity
			desc:SetAttribute("BaseC0", desc.C0)
		end
	end
	local hrp = rig:FindFirstChild("HumanoidRootPart")
	if hrp and hrp:IsA("BasePart") then
		rig.PrimaryPart = hrp
	end
	for _, desc in rig:GetDescendants() do
		if desc:IsA("BasePart") then
			desc.Anchored = (desc == rig.PrimaryPart)
			desc.CanCollide = false
			desc.CanTouch = false
		end
	end
end

local function PlaceRigOnDeck(rig: Model, x: number, z: number, deckTopY: number): number
	-- 标准 R6：HRP 在 Torso 中心，腿底距 HRP 中心 3.0 studs
	local rootY = deckTopY + 3.0
	rig:PivotTo(CFrame.new(x, rootY, z)) -- 默认 -Z 朝前，面向相机
	return rootY
end

local function MakeLabel(parent: Instance, text: string, x: number, y: number, z: number, bg: Color3, fg: Color3): Part
	local board = Instance.new("Part")
	board.Name = "Label"
	board.Size = Vector3.new(6.2, 1.5, 0.14)
	board.Position = Vector3.new(x, y, z)
	board.Anchored = true
	board.CanCollide = false
	board.Material = Enum.Material.SmoothPlastic
	board.Color = bg
	board.Parent = parent

	local gui = Instance.new("SurfaceGui")
	gui.Face = Enum.NormalId.Front
	gui.SizingMode = Enum.SurfaceGuiSizingMode.PixelsPerStud
	gui.PixelsPerStud = 60
	gui.LightInfluence = 0
	gui.Parent = board

	local label = Instance.new("TextLabel")
	label.Size = UDim2.fromScale(1, 1)
	label.BackgroundTransparency = 1
	label.Font = Enum.Font.GothamBold
	label.Text = text
	label.TextColor3 = fg
	label.TextScaled = true
	label.Parent = gui
	return board
end

local function MakeBackdrop(parent: Instance, centerX: number, width: number): Part
	local wall = Instance.new("Part")
	wall.Name = "Backdrop"
	wall.Size = Vector3.new(width, 11.5, 0.5)
	wall.Position = Vector3.new(centerX, 5.75, BACKDROP_Z)
	wall.Anchored = true
	wall.CanCollide = false
	wall.Material = Enum.Material.SmoothPlastic
	wall.Color = Color3.fromRGB(28, 32, 42)
	wall.Parent = parent
	return wall
end

local function ApplyPoseToRig(rig: Model, poses: PoseMap): ()
	for _, desc in rig:GetDescendants() do
		if desc:IsA("Motor6D") and desc.Part1 then
			local baseC0 = desc:GetAttribute("BaseC0")
			if typeof(baseC0) ~= "CFrame" then
				baseC0 = desc.C0
				desc:SetAttribute("BaseC0", baseC0)
			end
			local poseCF = poses[desc.Part1.Name] or CFrame.identity
			desc.C0 = (baseC0 :: CFrame) * poseCF
			desc.Transform = CFrame.identity
		end
	end
end

local function StopOldEditPreview(): ()
	local g = _G :: any
	local old = g.__BruteRestEditPreview
	if old and type(old.stop) == "function" then
		pcall(old.stop, true)
	end
	g.__BruteRestEditPreview = nil
end

type MotorEntry = { motor: Motor6D, baseC0: CFrame, partName: string }
type PreviewRigEntry = { rig: Model, withCarryArm: boolean, motors: { MotorEntry } }

local function StartEditPreview(stage: Folder, animatedRigs: { { model: Model, withCarryArm: boolean } }): { eventName: string }
	StopOldEditPreview()
	local g = _G :: any

	local entries: { PreviewRigEntry } = {}
	for _, item in animatedRigs do
		local motors: { MotorEntry } = {}
		for _, desc in item.model:GetDescendants() do
			if desc:IsA("Motor6D") and desc.Part1 then
				local baseC0 = desc:GetAttribute("BaseC0")
				if typeof(baseC0) ~= "CFrame" then
					baseC0 = desc.C0
					desc:SetAttribute("BaseC0", baseC0)
				end
				table.insert(motors, {
					motor = desc,
					baseC0 = baseC0 :: CFrame,
					partName = desc.Part1.Name,
				})
			end
		end
		table.insert(entries, { rig = item.model, withCarryArm = item.withCarryArm, motors = motors })
	end

	local carryLeftArm = LeftCarryArmOverride()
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
			for _, entry in entries do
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
		local phase = (elapsed % DURATION) / DURATION
		local poses = SampleBruteRestAlert(phase)
		for _, entry in entries do
			for _, me in entry.motors do
				if me.motor.Parent then
					local poseCF = if entry.withCarryArm and me.partName == "Left Arm"
						then carryLeftArm
						else (poses[me.partName] or CFrame.identity)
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

	g.__BruteRestEditPreview = { stop = Stop, eventName = eventName }
	return { eventName = eventName }
end

local function BuildAll(): { [string]: any }
	local template = Workspace:FindFirstChild("CarryShoulderR6Preview")
	assert(template and template:IsA("Model"), "Workspace.CarryShoulderR6Preview not found")

	local animFolder = ReplicatedStorage:FindFirstChild("DemonShop_Animations")
	if not animFolder then
		animFolder = Instance.new("Folder")
		animFolder.Name = "DemonShop_Animations"
		animFolder.Parent = ReplicatedStorage
	end

	local oldSeq = animFolder:FindFirstChild("BruteRestAlert")
	if oldSeq then
		oldSeq:Destroy()
	end
	local seq = BuildKeyframeSequence()
	seq.Parent = animFolder

	local oldStage = Workspace:FindFirstChild("BruteRestPreview")
	if oldStage then
		oldStage:Destroy()
	end
	local stage = Instance.new("Folder")
	stage.Name = "BruteRestPreview"
	stage:SetAttribute("EditPreviewPlaying", true)
	stage:SetAttribute("EditPreviewSpeed", 1)

	local x0 = STAGE_CENTER_X - DECK_SPACING
	local x1 = STAGE_CENTER_X
	local x2 = STAGE_CENTER_X + DECK_SPACING

	MakeBackdrop(stage, STAGE_CENTER_X, DECK_SPACING * 2 + 12)

	local animatedRigs: { { model: Model, withCarryArm: boolean } } = {}
	local slotSpecs = {
		{ name = "01_BruteRestAlert", x = x0, title = "01 BruteRestAlert\nBreath + Look Around", bg = Color3.fromRGB(36, 44, 58), fg = Color3.fromRGB(235, 240, 255), withCarry = false, editor = false },
		{ name = "02_BruteRestWithCarry", x = x1, title = "02 With Carry (Lv1)\nLeft Arm Action4", bg = Color3.fromRGB(52, 42, 32), fg = Color3.fromRGB(255, 232, 196), withCarry = true, editor = false },
		{ name = "BruteRestEditorRig", x = x2, title = "03 AnimEditor Rig\n(AnimSaves)", bg = Color3.fromRGB(30, 48, 36), fg = Color3.fromRGB(190, 255, 200), withCarry = false, editor = true },
	}

	local initialPoses = SampleBruteRestAlert(0.25)
	local carryLeft = LeftCarryArmOverride()
	local rigInfo = {}

	for _, spec in slotSpecs do
		local slotFolder = Instance.new("Folder")
		slotFolder.Name = spec.name
		slotFolder.Parent = stage

		local deck = Instance.new("Part")
		deck.Name = "Deck"
		deck.Size = DECK_SIZE
		deck.Position = Vector3.new(spec.x, DECK_TOP_Y * 0.5, RIG_Z)
		deck.Anchored = true
		deck.Material = Enum.Material.Slate
		deck.Color = Color3.fromRGB(48, 52, 62)
		deck.Parent = slotFolder

		MakeLabel(slotFolder, spec.title, spec.x, 7.6, BACKDROP_Z - 0.35, spec.bg, spec.fg)

		local rig = template:Clone()
		rig.Name = spec.name
		ResetRigToStandardR6(rig)
		local rootY = PlaceRigOnDeck(rig, spec.x, RIG_Z, DECK_TOP_Y)
		rig.Parent = slotFolder

		if spec.editor then
			local animSaves = Instance.new("Folder")
			animSaves.Name = "AnimSaves"
			animSaves.Parent = rig
			seq:Clone().Parent = animSaves
		else
			local applyMap = table.clone(initialPoses)
			if spec.withCarry then
				applyMap["Left Arm"] = carryLeft
			end
			ApplyPoseToRig(rig, applyMap)
			table.insert(animatedRigs, { model = rig, withCarryArm = spec.withCarry })
		end

		table.insert(rigInfo, { name = spec.name, x = spec.x, y = rootY, z = RIG_Z })
	end

	stage.Parent = Workspace

	-- 聚焦 Studio Edit 相机到舞台正前方
	local cam = Workspace.CurrentCamera
	if cam then
		cam.CFrame = CFrame.lookAt(Vector3.new(STAGE_CENTER_X, 5.2, RIG_Z - 21.0), Vector3.new(STAGE_CENTER_X, 3.6, RIG_Z))
		cam.Focus = CFrame.new(STAGE_CENTER_X, 3.6, RIG_Z)
	end

	local handle = StartEditPreview(stage, animatedRigs)
	local kfs = seq:GetKeyframes()

	return {
		stagePath = stage:GetFullName(),
		sequencePath = seq:GetFullName(),
		duration = DURATION,
		frameCount = #kfs,
		priority = seq.Priority.Name,
		loop = seq.Loop,
		editPreviewEvent = handle.eventName,
		rigs = rigInfo,
	}
end

return BuildAll()
