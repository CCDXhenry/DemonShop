-- 布娃娃物理样板参数：关节范围、阻尼、速度保护与可缩放肩部锚点
--!strict
export type Joint = { cone: number, lower: number, upper: number, friction: number }
local Presentation = table.freeze({
	-- 角度以度配置，弹簧内部使用弧度。进入/退出余量以 stud 表示。
	Contact = table.freeze({WaistDegrees=13, StrongDegrees=23, FrequencyHz=5.2, DampingRatio=0.88, DelaySeconds=0.028, EnterPad=0.32, ExitPad=0.52}),
	-- 频率 Hz，阻尼为临界阻尼比，传播延时单位为秒。
	Hit = table.freeze({FrequencyHz=3.5, DampingRatio=0.82, FirstDegrees=22, SecondDegrees=36, DelaySeconds=0.045}),
	Fall = table.freeze({PhysicsSeconds=0.65, TipSeconds=0.49, HoldSeconds=0.16, NearStuds=100, DesktopBodies=4, MobileBodies=2, JointLimit=6}),
	Carry = table.freeze({LiftSeconds = 0.40}),
	LOD = table.freeze({NearStuds = 40, FarStuds = 100}),
	-- 合成层角速度上限（rad/s）。长帧的线性权重不超过一次受控过渡。
	Limits = table.freeze({MaxStepSeconds = 1/30, AngularSpeed = 22}),
})
export type Presentation = typeof(Presentation)
local Config = {
	Presentation = Presentation,
	BodyGroup = "RagdollBodies",
	ReleaseGroup = "RagdollRelease",
	WalkingNpcGroup = "WalkingStreetBodies",
	TunnelBarrierGroup = "TunnelPlayerBarriers",
	CageContainedGroup = "CageContainedBodies",
	CageWallGroup = "CageAirWalls",
	ChuteBaffleGroup = "ChuteBaffleWalls",
	HorrorMonsterGroup = "HorrorMonster",
	HorrorEscapeGroup = "HorrorEscape",
	Cage = table.freeze({
		WallHeight = 16,
		WallThickness = 2,
		PoolWallInset = 1.65,
		ChuteWallInset = 1.15,
		EntryInset = 0.35,
		EntryHorizontalDamping = 0.45,
		EntryMaxHorizontalSpeed = 14,
		ImpactMinSpeed = 3.5,
		ImpactCooldown = 0.25,
		ImpactDuration = 0.3,
		ImpactRange = 100,
		SoftBounceRestitution = 0.30,
		SoftBounceMinPush = 2.0,
		SoftBounceMaxPush = 9.0,
		SoftBounceTangentDamping = 0.55,
		SoftBounceAngularDamping = 0.45,
		SoftBounceClearance = 0.08,
		SoftBouncePreemptMargin = 0.15,
		SoftBounceObserverMargin = 0.65,
		SoftBounceSettleGrace = 1.5,
		BaffleThickness = 1.2,
		BaffleContactInset = 0.06,
		BaffleFloorOverlap = 0.5,
		SoftBounceRestThreshold = 1.2,
		SoftBounceMaxShiftPerStep = 0.75,
		BodyEdgeMargin = 1.6,
		DropMinSpacing = 2.6,
		DropCandidateCount = 16,
		DropLocalHeightRadius = 2.8,
		DropLayerStep = 1.35,
		PlayerAvoidRadius = 3.0,
		SleepMinActiveSeconds = 0.45,
		SleepLinearSpeed = 1.4,
		SleepAngularSpeed = 1.6,
		SleepStableSeconds = 0.45,
		SleepMaxActiveSeconds = 2.8,
		WakeRadius = 4.2,
		WakeVerticalTolerance = 0.6,
	}),
	CageStack = table.freeze({
		BodyRadius = 1.55,
		OverlapFactor = 0.88,
		BodyThickness = 1.02,
		CenterOffsetY = 0.54,
		MaxTiltRadians = math.rad(18),
		DropMinDeltaY = 0.08,
		DropHorizontalJitter = 0.25,
		DropTiltJitter = math.rad(7),
		DropGravity = 68,
		DropMinDuration = 0.16,
		DropMaxDuration = 0.42,
		OverflowRecycleDelay = 0.35,
		PlayerOverlapRadiusXZ = 1.85,
		PlayerOverlapHalfY = 2.8,
		BounceNormalRestitution = 0.38,
		BounceTangentRetention = 0.72,
		MaxBounces = 2,
	}),
	CageSpring = table.freeze({
		FrequencyHz = 4.6,
		DampingRatio = 0.62,
		MaximumAngle = math.rad(85),
		MaximumSpeed = 28,
		NeighborRippleRadius = 3.2,
		NeighborRippleMax = 3,
		NeighborRippleScale = 0.45,
		DesktopActiveBudget = 10,
		MobileActiveBudget = 5,
		NearLodStuds = 40,
		FarLodStuds = 100,
		ImpactBounceSeconds = 0.24,
		ImpactBounceDepth = 0.22,
		MaxWakeSeconds = 1.4,
	}),
	GroundRootEnabled = true,
	GroundTravel = 1.35,
	FallGroup = "LocalFallLimbs",
	SceneryGroup = "FallStaticScenery",
	MaximumLinearSpeed = 40,
	MaximumAngularSpeed = 9,
	CarrySwingScale = 0.95,
	CarryJointFrictionScale = 0.28,
	TableJointFrictionScale = 0.25,
	TableSpinThreshold = 0.25,
	TableSpinResetAngle = 1.4,
	TableSpinFrictionScale = 0.03,
	TableRecoverFrictionScale = 0.35,
	TableCentrifugalBoost = 0.85,
	TableMaxCentrifugalAccel = 140,
	TableSpinAlignTorquePerMass = 8,
	TableSpinAlignResponsiveness = 5,
	TableRecoverTorquePerMass = 95,
	TableRecoverResponsiveness = 18,
	TableRecoverMaxAngularVelocity = 16,
	TableNeckAngle = 45,
	TableJointPositionTolerance = 0.22,
	TableJointAngleTolerance = math.rad(12),
	TableObserverResponse = 18,
	-- 锚点以玩家 UpperTorso 局部坐标表达；身体 UpperTorso 对齐该点（左肩 -X）。
	ShoulderOffset = Vector3.new(-0.65, 0.85, 0.65),
	-- 白模搬运客户端表现与六个载体共享的预算。
	ClientCarry = table.freeze({
		Enabled = true, -- 服务端每局加载一次，关闭后新局恢复玩家约束和打手旧表现。
		MobileFine = 8, -- 触屏全载体共用的独立弹簧具数上限。
		MobileShared = 24, -- 触屏共享晃动具数上限，不含精细档。
		DesktopFine = 16, -- 桌面全载体独立弹簧具数上限。
		DesktopShared = 48, -- 桌面共享晃动具数上限，不含精细档。
		Near = 42, -- 允许精细档的相机距离，单位 stud。
		Far = 95, -- 允许共享档的相机距离，单位 stud。
		Margin = 6, -- 已入档载体退出距离的回差，单位 stud。
		Promotions = 1, -- 每帧最多新增的精细档白模数。
		Stride = 4, -- 低频档分摊的帧数，最小为一。
	}),
	-- 肩位及入肩路径的距离均为未缩放的 studs。
	CarryStack = table.freeze({
		SecondGap = 1.15, ThirdGap = 0.95, NextGap = 0.72, GapDecay = 0.84,
		SideOffset = 0.20, Yaw = math.rad(8), BackStep = 0.07, BackLimit = 0.42,
		OutsideClearance = 1.25, ArcClearance = 0.35, LiftStartClearance = 0.50, SettleDepth = 0.26,
		RaiseFraction = 0.35, LandFraction = 0.75, DipFraction = 0.90,
		RestackSeconds = 0.22, HandoffSeconds = 0.12,
		SwayPerLayer = 0.12, SwayMaximumScale = 2.2,
	}),
	CarryReleaseSpacing = 2,
	CarryResponsiveness = 200,
	CarryOrientationResponsiveness = 52,
	CarryMaxVelocity = 150,
	CarryMaxAngularVelocity = 30,
	CarryForcePerMass = 50000,
	CarryTorquePerMass = 50000,
	CarrySwayRadians = math.rad(16),
	CarrySwayAccelerationScale = 0.0045,
	CarrySwayResponse = 7.5,
	CarryToolSwayScale = 0.85,
	CarryImpactSwayRadians = math.rad(14),
	CarryImpactDecay = 6.5,
	CarryRecoveryDistance = 3,
	CarryRecoveryGraceSeconds = 0.35,
	DropMaximumSpeed = 12,
	ReleaseGraceSeconds = 0.45,
	-- 存放池抛掷不读取玩家朝向。时长为秒，高度、边距和速度为 studs。
	PoolTossSeconds = 0.4,
	PoolTossArcHeight = 3,
	PoolTossClearance = 4,
	PoolDropSpeed = 12,
	PoolSpin = 3,
	PoolInset = 3,
	PoolWallHeight = 10,
	PoolStackHeight = 16,
	ChuteWallHeight = 6,
	ChuteStackHeight = 14,
	PoolRecoverSeconds = 0.6,
	PoolSettleSeconds = 2,
	PoolAsleepDelay = 0.35,
	BatchDepositInterval = 0.09,
	BatchDepositMaxSeconds = 2.4,
	-- 手动丢置：固定水平距离与仰角，落点由体积扫掠决定。时长为秒，长度为 studs。
	ManualThrow = table.freeze({
		AimPreviewEnabled = false,
		RangeStuds = 18,
		AngleDegrees = 35,
		CooldownSeconds = 0.35,
		ForwardStuds = 2.2,
		HeightStuds = 1.0,
		PreviewStepSeconds = 1 / 40,
		PreviewDurationSeconds = 1.5,
		MaxArcStuds = 48,
		SweepSize = Vector3.new(2, 1.2, 2),
		WallClearanceStuds = 1.6,
		WallFloorProbeStuds = 32,
		ChuteWallCatchHeight = 15,
		ChuteDropInsetStuds = 1.25,
		GroundGapStuds = 0.35,
		SettleDropSpeed = 8,
		LandingClearanceStuds = 3,
		BeamWidthStuds = 0.12,
		DashCount = 8,
		DashFraction = 0.6,
		BeamTransparency = 0.15,
		BeamSegments = 32,
		RefreshIntervalSeconds = 1 / 30,
		StickDeadzone = 0.18,
		RingLiftStuds = 0.06,
		LegalColor = Color3.fromRGB(102, 235, 172),
		WarningColor = Color3.fromRGB(255, 196, 64),
		FlightFrictionScale = 0.28,
		FlightDensity = 0.7,
		FlightFriction = 0.45,
		FlightElasticity = 0.42,
		FlightFrictionWeight = 1.0,
		FlightElasticityWeight = 2.0,
		GroundDensity = 0.7,
		GroundFriction = 0.9,
		GroundElasticity = 0.0,
		GroundFrictionWeight = 1.0,
		GroundElasticityWeight = 10.0,
		GroundJointFrictionScale = 1.35,
		PitchSpinMin = 5.5,
		PitchSpinMax = 8.0,
		SideSpinMax = 2.5,
		MaxFlightLinearSpeed = 160,
		MaxFlightAngularSpeed = 16,
		MinGroundCheckSeconds = 0.15,
		GroundProbeStuds = 2.6,
		GroundSlowSpeed = 4.5,
		GroundPickupDelaySeconds = 0.4,
		MaxFlightSeconds = 2.6,
		PoolCaptureHeight = 2.6,
		PoolCaptureInset = 0.8,
		PoolSettleSpeed = 5.0,
		PoolStableSeconds = 0.16,
		ImpactSoundMinSpeed = 10,
		ImpactSoundCooldownSeconds = 0.22,
	}),
	PaintArrival = {
		Seconds = 0.8,
		ArcHeight = 3.5,
	},
	AltarToss = {
		LiftSeconds = 0.25,
		BatchStaggerSeconds = 0.10,
		TableLandingSeconds = 0.52,
		BatchSpread = 0.8,
		LimbSwingSpeed = 13,
		LiftHeight = 0.85,
		FlightSeconds = 0.95,
		ArcHeight = 2.0,
		MouthClearance = 1.6,
		IntakeDepth = 2.2,
		LandSeconds = 0.32,
		LimbLagSeconds = 0.08,
		SettleSeconds = 2,
		StableSeconds = 0.16,
		StableSpeed = 1.2,
		EdgeTolerance = 0.75,
		BelowSurfaceTolerance = 0.7,
		SupportHeight = 1.25,
		RecoverySeconds = 0.35,
		CameraPulseSeconds = 0.14,
		MaxVisibleBodies = 6, -- 锅内同时可见漂浮白膜上限
		MaxVisualThrows = 8, -- 单次祭坛批量投入的最大可见抛掷实体数，超出部分走无模型逻辑转化
		FloatSubmergeDepth = 0.02, -- 白膜半浸漂浮时相对液面的下沉深度，studs
		FloatWallMargin = 2.65, -- 漂浮槽位距锅壁内缘的安全边距（需容纳半身长），studs
		SplashDipDepth = 1.35, -- 入水瞬间最大下潜深度，studs
		SplashReboundSeconds = 0.95, -- 入水下潜回弹至稳定漂浮的时长，秒
		BobAmplitude = 0.20, -- 平时液面上下浮沉振幅，studs
		BobSpeed = 2.2, -- 平时液面浮沉角频率，rad/s
		RollAmplitude = 0.22, -- 平时前后左右摇晃弧度上限
		YawSpinSpeed = 0.14, -- 平时轻柔摇曳偏航角速度，rad/s
		OrbitSpeed = 0.36, -- 锅内热对流有机漂移频率，rad/s
		DriftAmplitude = 0.55, -- 锅内热对流有机水平漂移幅度，studs
		BoilLimbSwingSpeed = 2.4, -- 锅中四肢随波摆动角频率，rad/s
		BoilLimbSwingScale = 1.0, -- 锅中四肢摆动幅度倍率
		LimbSpringFrequency = 1.85, -- 锅中四肢浮力弹簧固有频率，Hz
		LimbSpringDamping = 0.36, -- 锅中四肢浮力弹簧阻尼比（偏软带水波余振）
		LimbWaterDragGain = 0.14, -- 躯干升降速度耦合到四肢水阻滞后甩动的增益
		OverflowSinkDepth = 2.0, -- 超出可见上限时沉底隐藏深度，studs
		RevealSeconds = 0.45, -- 空位腾出后隐藏白膜浮出补位的过渡时长，秒
		ExtractLeadSeconds = 2.40, -- 煮沸高潮总前导时长：第 1 拍破水升空弓背，秒
		SoulPullLeadSeconds = 1.65, -- 第 2 拍开始克隆 R15 灵魂分身并拉锯撕扯的提前时长，秒
		ThreadSnapLeadSeconds = 0.85, -- 第 3 拍顿挫绷断：灵魂弹射滞空、肉体焦黑坠锅的提前时长，秒
		ImplodeLeadSeconds = 0.35, -- 第 4 拍挤压坍缩为高亮光核的提前时长，秒
		LiftAboveSurface = 0, -- 白膜始终留在锅内液面半浸表现，不浮空离水（studs）
		CharColor = Color3.fromRGB(58, 56, 66), -- 第 3 拍脱壳瞬间肉体失魂发灰/焦黑目标色
		ClimaxDissolveSeconds = 0.85, -- 绷断坠锅后的肉体下沉淡出时长，秒
		ClimaxSinkDepth = 1.80, -- 最后聚能坠锅下沉深度，studs
		ClimaxJitter = 0.24, -- 聚能阶段剧烈抽搐抖动幅度，studs
		ClimaxSpinMultiplier = 4.8, -- 聚能阶段自转加速倍率
		BoilStruggleGain = 2.4, -- 煮沸后半段四肢挣扎加速倍率
		CookTintColor = Color3.fromRGB(255, 118, 96), -- 蒸煮渐进染红/暖色目标
		CookTintMaxAlpha = 0.46, -- 蒸煮最高染色权重
		CameraShakeRange = 12, -- 祭坛爆发触发近距离镜头微震的最大距离，studs
		CameraShakeDuration = 0.24, -- 祭坛爆发近距离镜头微震时长，秒
		CameraShakeAngle = 0.012, -- 祭坛爆发近距离镜头微震角度峰值，弧度
		CameraShakeOffset = 0.14, -- 祭坛爆发近距离镜头微震位移峰值，studs
	},
	ShoulderRotation = CFrame.Angles(0, 0, math.pi / 2),
	Joints = {
		Neck = { cone = 28, lower = -35, upper = 35, friction = 18 },
		Waist = { cone = 28, lower = -20, upper = 20, friction = 45 },
		Shoulder = { cone = 75, lower = -55, upper = 55, friction = 20 },
		Elbow = { cone = 55, lower = -8, upper = 8, friction = 12 },
		Wrist = { cone = 20, lower = -15, upper = 15, friction = 8 },
		Hip = { cone = 45, lower = -25, upper = 25, friction = 35 },
		Knee = { cone = 50, lower = -6, upper = 6, friction = 18 },
		Ankle = { cone = 28, lower = -12, upper = 12, friction = 10 },
	} :: { [string]: Joint },
}
return table.freeze(Config)
