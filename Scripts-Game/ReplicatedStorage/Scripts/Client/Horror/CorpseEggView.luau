-- 客户端尸体变异与怪物蛋表现视图：R15 畸变苏醒/结茧、双轨脉动与受击反馈、弹道碎壳及破壳冲击波演出
--!strict
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local Shared = ReplicatedStorage.Scripts.Shared
local Config = require(Shared.GameConfig)
local ModelTemplates = require(Shared.ModelTemplates)
local HorrorTypes = require(Shared.HorrorTypes)
local Audio = require(script.Parent.HorrorAudio)

local CorpseEggView = {}
CorpseEggView.__index = CorpseEggView

local FLOOR_Y = 0.4
local BASE_EGG_HEIGHT = 5.05
local BASE_SHELL_SIZE = Vector3.new(7.82219, 10.10, 7.05421)
local HATCH_END_SCALE_AT_BASE_SHELL = 1.7829
local HATCH_START_SCALE_RATIO = 0.34
local HATCH_SCALE_EPSILON = 0.015
local HATCH_SCALE_MIN_INTERVAL = 0.08
-- 蛋内卵液悬浮微浮动参数（单位：stud / 秒 / 度）
local HATCH_FLOAT_AMPLITUDE = 0.28
local HATCH_FLOAT_PERIOD = 2.8
local HATCH_SWAY_MAX_DEG = 3.5
local DEFAULT_OUTLINE_FILL_COLOR = Color3.fromRGB(210, 40, 60)
local DEFAULT_OUTLINE_FILL_TRANSPARENCY = 0.88
local DEFAULT_OUTLINE_COLOR = Color3.fromRGB(235, 55, 75)
local DEFAULT_OUTLINE_TRANSPARENCY = 0.25

local function GetEggTemplateMetrics(): (Vector3, number)
	local tpl = ModelTemplates.FindEffect("MonsterEgg")
	if tpl and tpl:IsA("Model") then
		local shell = tpl:FindFirstChild("ShellMesh") or tpl.PrimaryPart
		if shell and shell:IsA("BasePart") then
			local sz = shell.Size
			return sz, math.max(1.0, sz.Y / BASE_EGG_HEIGHT)
		end
	end
	local fallback = Vector3.new(7.8, 10.1, 7.1)
	return fallback, fallback.Y / BASE_EGG_HEIGHT
end

type ShardParticle = {
	part: BasePart,
	pos: Vector3,
	vel: Vector3,
	rot: CFrame,
	angVel: Vector3,
	bounces: number,
	settledAt: number?,
	holdSeconds: number,
	fadeSeconds: number,
	baseSize: Vector3,
	shrinkOnFade: boolean,
	age: number,
	maxAge: number?,
}

type ShockwaveEffect = {
	part: Part,
	stroke: UIStroke,
	frame: Frame,
	age: number,
	duration: number,
	startSize: number,
	endSize: number,
	color: Color3,
}

type FadingModel = {
	model: Model,
	age: number,
	holdSeconds: number,
	fadeSeconds: number,
}

type FadingFlash = {
	part: Part,
	age: number,
	duration: number,
	startSize: Vector3,
	endSize: Vector3,
	startTrans: number,
}

type PendingShatter = {
	pos: Vector3,
	flashPart: Part,
	baseSize: Vector3,
	elapsed: number,
	delaySeconds: number,
}

export type View = typeof(setmetatable({} :: {
	eggSnapshot: HorrorTypes.CorpseEggSnapshot?,
	auraPart: BasePart?,
	mutatingItemId: string?,
	mutatingModel: Model?,
	mutatingAnimTime: number,
	cachedRigModel: Model?,
	cachedMotors: { [string]: { motor: Motor6D, baseC0: CFrame } },
	cocoonPreview: Model?,
	cocoonBaseParts: { [BasePart]: { cf: CFrame, size: Vector3, transparency: number } },
	baseShellSize: Vector3?,
	baseShellCF: CFrame?,
	baseShellPart: BasePart?,
	baseShellTransparency: number?,
	incubatingMonster: Model?,
	incubatingRootPart: BasePart?,
	incubatingVisualParts: { BasePart },
	incubatingTrack: AnimationTrack?,
	incubatingLastScale: number,
	incubatingLastScaleAt: number,
	hiddenEmbryoPart: BasePart?,
	hiddenEmbryoTransparency: number?,
	baseEmbryoSize: Vector3?,
	baseEmbryoCF: CFrame?,
	baseRingSize: Vector3?,
	baseRingCF: CFrame?,
	hitSquashUntil: number,
	hitSquashStart: number,
	hitDir: Vector3,
	hitFlashUntil: number,
	hitHighlight: Highlight?,
	imminentHighlight: Highlight?,
	mutatingOutlineHighlight: Highlight?,
	eggOutlineHighlight: Highlight?,
	crackFlashStage: number,
	crackFlashUntil: number,
	lastCrackCount: number,
	embryoBumpUntil: number,
	pulsePhase: number,
	localHatchElapsed: number,
	heartbeat: Audio.Loop?,
	cameraShakeUntil: number,
	cameraShakeStart: number,
	cameraShakeAmp: number,
	lastShakeOffset: Vector3,
	shards: { ShardParticle },
	shockwaves: { ShockwaveEffect },
	fadingModels: { FadingModel },
	fadingFlashes: { FadingFlash },
	pendingShatter: PendingShatter?,
	tempHosts: { { inst: Instance, expiresAt: number } },
}, CorpseEggView))

local function ResetCameraShake(self: View): ()
	if self.lastShakeOffset == Vector3.zero then
		return
	end
	local player = Players.LocalPlayer
	local char = if player then player.Character else nil
	local hum = if char then char:FindFirstChildOfClass("Humanoid") else nil
	if hum then
		hum.CameraOffset = hum.CameraOffset - self.lastShakeOffset
	end
	self.lastShakeOffset = Vector3.zero
end

local function TriggerCameraShake(self: View, origin: Vector3, maxDist: number, amp: number, dur: number): ()
	local player = Players.LocalPlayer
	local char = if player then player.Character else nil
	local root = if char then char:FindFirstChild("HumanoidRootPart") else nil
	if not root or not root:IsA("BasePart") then
		return
	end
	local dist = (root.Position - origin).Magnitude
	if dist > maxDist then
		return
	end
	local falloff = 1 - math.clamp(dist / maxDist, 0, 1) * 0.65
	local now = os.clock()
	self.cameraShakeStart = now
	self.cameraShakeUntil = now + dur
	self.cameraShakeAmp = math.max(self.cameraShakeAmp, amp * falloff)
end

local function ClearMutatingRig(self: View, restorePose: boolean): ()
	if restorePose and self.cachedRigModel and self.cachedRigModel.Parent then
		for _, entry in self.cachedMotors do
			if entry.motor.Parent then
				entry.motor.C0 = entry.baseC0
			end
		end
	end
	table.clear(self.cachedMotors)
	self.cachedRigModel = nil
	if self.cocoonPreview then
		self.cocoonPreview:Destroy()
		self.cocoonPreview = nil
	end
	table.clear(self.cocoonBaseParts)
end

local function HasPassiveStatusHighlight(model: Model): boolean
	local burn = model:FindFirstChild("PassiveStatusHighlight_Burn")
	if burn and burn:IsA("Highlight") then
		return true
	end
	local freeze = model:FindFirstChild("PassiveStatusHighlight_Freeze")
	if freeze and freeze:IsA("Highlight") then
		return true
	end
	return false
end

local function ApplyDefaultOutline(hl: Highlight, model: Model, enabled: boolean): ()
	hl.DepthMode = Enum.HighlightDepthMode.Occluded
	hl.FillColor = DEFAULT_OUTLINE_FILL_COLOR
	hl.FillTransparency = DEFAULT_OUTLINE_FILL_TRANSPARENCY
	hl.OutlineColor = DEFAULT_OUTLINE_COLOR
	hl.OutlineTransparency = DEFAULT_OUTLINE_TRANSPARENCY
	hl.Adornee = model
	hl.Enabled = enabled
end

local function ClearAura(self: View): ()
	if self.auraPart then
		self.auraPart:Destroy()
		self.auraPart = nil
	end
	if self.mutatingOutlineHighlight then
		self.mutatingOutlineHighlight:Destroy()
		self.mutatingOutlineHighlight = nil
	end
	self.mutatingItemId = nil
	self.mutatingModel = nil
	ClearMutatingRig(self, false)
end

local function ComputeVisualCenterInRoot(root: BasePart, parts: { BasePart }): Vector3
	local rootInv = root.CFrame:Inverse()
	local minV = Vector3.new(math.huge, math.huge, math.huge)
	local maxV = Vector3.new(-math.huge, -math.huge, -math.huge)
	local hasPart = false
	for _, part in parts do
		if part.Parent and part.Transparency < 1 then
			hasPart = true
			local localCF = rootInv * part.CFrame
			local half = part.Size * 0.5
			local right = localCF.RightVector
			local up = localCF.UpVector
			local look = localCF.LookVector
			local ex = math.abs(right.X) * half.X + math.abs(up.X) * half.Y + math.abs(look.X) * half.Z
			local ey = math.abs(right.Y) * half.X + math.abs(up.Y) * half.Y + math.abs(look.Y) * half.Z
			local ez = math.abs(right.Z) * half.X + math.abs(up.Z) * half.Y + math.abs(look.Z) * half.Z
			local p = localCF.Position
			minV = minV:Min(Vector3.new(p.X - ex, p.Y - ey, p.Z - ez))
			maxV = maxV:Max(Vector3.new(p.X + ex, p.Y + ey, p.Z + ez))
		end
	end
	if not hasPart then
		return Vector3.zero
	end
	return (minV + maxV) * 0.5
end

local function ClearIncubatingMonster(self: View): ()
	local track = self.incubatingTrack
	if track then
		pcall(function(): ()
			track:Stop(0)
			track:Destroy()
		end)
		self.incubatingTrack = nil
	end
	local monster = self.incubatingMonster
	if monster then
		monster:Destroy()
		self.incubatingMonster = nil
	end
	self.incubatingRootPart = nil
	table.clear(self.incubatingVisualParts)
	self.incubatingLastScale = 0
	self.incubatingLastScaleAt = 0
	local embryo = self.hiddenEmbryoPart
	local embryoTransparency = self.hiddenEmbryoTransparency
	if embryo and embryo.Parent and embryoTransparency ~= nil then
		embryo.Transparency = embryoTransparency
	end
	self.hiddenEmbryoPart = nil
	self.hiddenEmbryoTransparency = nil
end

local function SpawnIncubatingMonster(self: View, eggModel: Model): Model?
	local template = ModelTemplates.FindCharacter("MonsterC_Hatch")
	if not template or not template:IsA("Model") then
		return nil
	end

	local clone = template:Clone()
	clone.Name = "ClientIncubatingMonster"
	clone.Archivable = false

	-- 移除非外观辅助节点，避免 RootPart 偏置与调试碰撞盒干扰蛋内定位
	for _, unusedName in { "RootPart", "VfxInstance", "AttackTriggerRange", "AttackHitRange" } do
		local unused = clone:FindFirstChild(unusedName)
		if unused then
			unused:Destroy()
		end
	end

	local hrpInst = clone:FindFirstChild("HumanoidRootPart")
	local hrp: BasePart? = if hrpInst and hrpInst:IsA("BasePart") then hrpInst else nil
	if hrp then
		clone.PrimaryPart = hrp
	end

	table.clear(self.incubatingVisualParts)
	for _, desc in clone:GetDescendants() do
		if desc:IsA("BasePart") then
			local isRoot = (desc == hrp)
			-- 仅根部件锚定，其余肢体保持非锚定以确保 Animator 骨骼动画正常驱动
			desc.Anchored = isRoot
			desc.Massless = not isRoot
			desc.CanCollide = false
			desc.CanTouch = false
			desc.CanQuery = false
			if isRoot then
				desc.Transparency = 1
			elseif desc.Transparency < 1 then
				table.insert(self.incubatingVisualParts, desc)
			end
		elseif desc:IsA("ParticleEmitter") then
			desc.Enabled = false
		elseif desc:IsA("Beam") then
			desc.Enabled = false
		elseif desc:IsA("Trail") then
			desc.Enabled = false
		elseif desc:IsA("Light") then
			desc.Enabled = false
		elseif desc:IsA("BillboardGui") then
			desc.Enabled = false
		end
	end

	local hum = clone:FindFirstChildOfClass("Humanoid")
	if hum then
		hum.EvaluateStateMachine = false
		hum.PlatformStand = true
		hum.AutoRotate = false
		hum.WalkSpeed = 0
	end

	clone.Parent = eggModel
	self.incubatingMonster = clone
	self.incubatingRootPart = hrp
	self.incubatingLastScale = 0
	self.incubatingLastScaleAt = 0

	local animator: Animator? = if hum then hum:FindFirstChildOfClass("Animator") else nil
	if not animator then
		local ac = clone:FindFirstChildOfClass("AnimationController")
		if ac then
			animator = ac:FindFirstChildOfClass("Animator")
		end
	end
	if not animator then
		local foundAnim = clone:FindFirstChildWhichIsA("Animator", true)
		if foundAnim and foundAnim:IsA("Animator") then
			animator = foundAnim
		end
	end
	local animFolder = clone:FindFirstChild("Animations")
	local hatchAnim = if animFolder then animFolder:FindFirstChild("Hatch") else nil
	if animator and hatchAnim and hatchAnim:IsA("Animation") and hatchAnim.AnimationId ~= "" then
		local targetAnimator = animator
		local targetAnim = hatchAnim
		local ok, loaded = pcall(function(): AnimationTrack
			return targetAnimator:LoadAnimation(targetAnim)
		end)
		if ok and loaded then
			loaded.Looped = true
			loaded.Priority = Enum.AnimationPriority.Idle
			loaded:Play(0)
			self.incubatingTrack = loaded
		end
	end
	return clone
end

local function ClearEggVisualCache(self: View): ()
	local shell = self.baseShellPart
	local transparency = self.baseShellTransparency
	if shell and shell.Parent and transparency then
		shell.Transparency = transparency
	end
	self.baseShellPart = nil
	self.baseShellTransparency = nil
	ClearIncubatingMonster(self)
	self.baseShellSize = nil
	self.baseShellCF = nil
	self.baseEmbryoSize = nil
	self.baseEmbryoCF = nil
	self.baseRingSize = nil
	self.baseRingCF = nil
	self.hitSquashUntil = 0
	self.hitFlashUntil = 0
	self.crackFlashStage = 0
	self.crackFlashUntil = 0
	self.lastCrackCount = 0
	self.embryoBumpUntil = 0
	if self.hitHighlight then
		self.hitHighlight:Destroy()
		self.hitHighlight = nil
	end
	if self.imminentHighlight then
		self.imminentHighlight:Destroy()
		self.imminentHighlight = nil
	end
	if self.eggOutlineHighlight then
		self.eggOutlineHighlight:Destroy()
		self.eggOutlineHighlight = nil
	end
end

local function ClearAllEffects(self: View): ()
	for _, s in self.shards do
		if s.part.Parent then
			s.part:Destroy()
		end
	end
	table.clear(self.shards)

	for _, w in self.shockwaves do
		if w.part.Parent then
			w.part:Destroy()
		end
	end
	table.clear(self.shockwaves)

	for _, fm in self.fadingModels do
		if fm.model.Parent then
			fm.model:Destroy()
		end
	end
	table.clear(self.fadingModels)

	for _, ff in self.fadingFlashes do
		if ff.part.Parent then
			ff.part:Destroy()
		end
	end
	table.clear(self.fadingFlashes)

	if self.pendingShatter then
		if self.pendingShatter.flashPart.Parent then
			self.pendingShatter.flashPart:Destroy()
		end
		self.pendingShatter = nil
	end

	for _, t in self.tempHosts do
		if t.inst.Parent then
			t.inst:Destroy()
		end
	end
	table.clear(self.tempHosts)
end

local function ResolveMutatingModel(self: View, itemId: string): Model?
	if itemId == "" then
		return nil
	end
	if self.mutatingItemId == itemId and self.mutatingModel and self.mutatingModel.Parent then
		return self.mutatingModel
	end
	local runtime = workspace:FindFirstChild("GameRuntime")
	if not runtime then
		return nil
	end
	for _, desc in runtime:GetDescendants() do
		if desc:IsA("Model") and desc:GetAttribute("ItemId") == itemId then
			self.mutatingItemId = itemId
			self.mutatingModel = desc
			return desc
		end
	end
	return nil
end

local function EnsureMutatingMotors(self: View, model: Model): ()
	if self.cachedRigModel == model then
		return
	end
	table.clear(self.cachedMotors)
	self.cachedRigModel = model
	for _, desc in model:GetDescendants() do
		if desc:IsA("Motor6D") then
			self.cachedMotors[desc.Name] = {
				motor = desc,
				baseC0 = desc.C0,
			}
		end
	end
end

local function ApplyJointOffset(self: View, name: string, offset: CFrame): ()
	local entry = self.cachedMotors[name]
	if entry and entry.motor.Parent then
		entry.motor.C0 = entry.baseC0 * offset
	end
end

local function UpdateMutatingRigPose(self: View, model: Model, phase: HorrorTypes.MutatingPhaseKind, progress: number, t: number): ()
	EnsureMutatingMotors(self, model)
	if phase == "Awakening" then
		local rise = math.clamp(progress, 0, 1)
		local ease = 1 - (1 - rise) * (1 - rise)
		local twitch = math.sin(t * 34) * 0.14 + math.sin(t * 53) * 0.08
		local pitchBack = -0.95 * (1 - ease) - 0.22 * ease
		ApplyJointOffset(self, "Waist", CFrame.Angles(pitchBack, math.sin(t * 11) * 0.16, twitch * 0.7))
		ApplyJointOffset(self, "Neck", CFrame.Angles(0.35 * (1 - ease) + math.sin(t * 27) * 0.18, twitch * 1.4, 0.42 * ease + math.cos(t * 21) * 0.15))
		ApplyJointOffset(self, "LeftShoulder", CFrame.Angles(0.65 * ease + twitch, 0, -0.35 - math.abs(twitch) * 0.8))
		ApplyJointOffset(self, "RightShoulder", CFrame.Angles(0.55 * ease - twitch, 0, 0.35 + math.abs(twitch) * 0.8))
		ApplyJointOffset(self, "LeftElbow", CFrame.Angles(-0.55, 0, 0))
		ApplyJointOffset(self, "RightElbow", CFrame.Angles(-0.65, 0, 0))
		ApplyJointOffset(self, "LeftHip", CFrame.Angles(0.3 * (1 - ease), 0, -0.12))
		ApplyJointOffset(self, "RightHip", CFrame.Angles(0.25 * (1 - ease), 0, 0.12))
	elseif phase == "Escaping" then
		local stride = t * 8.5
		local sway = math.sin(stride)
		local limp = math.sin(stride * 0.5)
		local snap = if (t % 1.4) < 0.14 then math.sin(t * 58) * 0.32 else 0
		ApplyJointOffset(self, "Waist", CFrame.Angles(-0.34 + math.abs(sway) * 0.08, limp * 0.18, sway * 0.14))
		ApplyJointOffset(self, "Neck", CFrame.Angles(0.18 + math.sin(t * 14) * 0.1, snap, 0.48 + math.cos(t * 9) * 0.12))
		ApplyJointOffset(self, "LeftShoulder", CFrame.Angles(0.85 - sway * 0.42, 0, -0.22))
		ApplyJointOffset(self, "RightShoulder", CFrame.Angles(0.75 + sway * 0.48, 0, 0.25))
		ApplyJointOffset(self, "LeftElbow", CFrame.Angles(-0.75, 0, 0))
		ApplyJointOffset(self, "RightElbow", CFrame.Angles(-0.65, 0, 0))
		ApplyJointOffset(self, "LeftHip", CFrame.Angles(sway * 0.58, 0, -0.06))
		ApplyJointOffset(self, "RightHip", CFrame.Angles(-sway * 0.46, 0, 0.06))
		ApplyJointOffset(self, "LeftKnee", CFrame.Angles(-math.max(0, -sway) * 0.7 - 0.12, 0, 0))
		ApplyJointOffset(self, "RightKnee", CFrame.Angles(-math.max(0, sway) * 0.6 - 0.18, 0, 0))
	elseif phase == "Cocooning" then
		local curl = math.clamp(progress, 0, 1)
		local spasm = math.sin(t * 42) * (0.12 + 0.14 * curl)
		ApplyJointOffset(self, "Waist", CFrame.Angles(0.2 + curl * 0.65, spasm * 0.6, math.cos(t * 31) * 0.14))
		ApplyJointOffset(self, "Neck", CFrame.Angles(0.55 * curl + spasm, spasm, 0.35))
		ApplyJointOffset(self, "LeftShoulder", CFrame.Angles(0.95 + curl * 0.4, 0, 0.35 * curl))
		ApplyJointOffset(self, "RightShoulder", CFrame.Angles(0.95 + curl * 0.4, 0, -0.35 * curl))
		ApplyJointOffset(self, "LeftHip", CFrame.Angles(0.75 * curl, 0, -0.15))
		ApplyJointOffset(self, "RightHip", CFrame.Angles(0.75 * curl, 0, 0.15))
		ApplyJointOffset(self, "LeftKnee", CFrame.Angles(-1.1 * curl, 0, 0))
		ApplyJointOffset(self, "RightKnee", CFrame.Angles(-1.1 * curl, 0, 0))
	end
end

local function UpdateCocoonPreview(self: View, targetPos: Vector3, progress: number): ()
	if not self.cocoonPreview or not self.cocoonPreview.Parent then
		local tpl = ModelTemplates.FindEffect("MonsterEgg")
		if not tpl or not tpl:IsA("Model") then
			return
		end
		local clone = tpl:Clone()
		clone.Name = "ClientCocoonPreview"
		clone.Archivable = false
		table.clear(self.cocoonBaseParts)
		for _, desc in clone:GetDescendants() do
			if desc:IsA("BasePart") then
				desc.Anchored = true
				desc.CanCollide = false
				desc.CanQuery = false
				desc.CanTouch = false
				if string.sub(desc.Name, 1, 10) == "CrackStage" or desc.Name == "GroundDangerRing" then
					desc.Transparency = 1
					if desc.Name == "GroundDangerRing" then
						local gui = desc:FindFirstChild("RingGui")
						if gui and gui:IsA("SurfaceGui") then
							gui.Enabled = false
						end
					end
				end
				self.cocoonBaseParts[desc] = {
					cf = desc.CFrame,
					size = desc.Size,
					transparency = desc.Transparency,
				}
			elseif desc:IsA("ParticleEmitter") then
				if desc.Name == "CocoonAura" then
					desc.Enabled = true
					desc.Rate = 48
				end
			end
		end
		local basePivot = clone:GetPivot()
		local goalPivot = CFrame.new(targetPos.X, FLOOR_Y, targetPos.Z)
		local delta = goalPivot * basePivot:Inverse()
		for part, info in self.cocoonBaseParts do
			info.cf = delta * info.cf
			part.CFrame = info.cf
		end
		clone.Parent = workspace
		self.cocoonPreview = clone
	end

	local p = math.clamp(progress, 0, 1)
	local rootFrac = math.clamp(p / 0.45, 0, 1)
	local shellFrac = math.clamp((p - 0.12) / 0.88, 0.04, 1)
	local easeShell = 1 - (1 - shellFrac) * (1 - shellFrac) * (1 - shellFrac)
	local pulse = 1 + 0.04 * math.sin(os.clock() * 18) * p

	for part, info in self.cocoonBaseParts do
		if not part.Parent then
			continue
		end
		if part.Name == "RootBase" then
			local sinkY = (1 - rootFrac) * -(info.size.Y * 0.86)
			local rad = 0.3 + 0.7 * rootFrac
			part.Size = Vector3.new(info.size.X * rad, info.size.Y * math.max(0.2, rootFrac), info.size.Z * rad)
			part.CFrame = info.cf + Vector3.new(0, sinkY, 0)
		elseif part.Name == "ShellMesh" or part.Name == "InnerEmbryo" or part.Name == "InnerSilhouette" then
			local sx = (0.18 + 0.82 * easeShell) * pulse
			local sy = (0.12 + 0.88 * easeShell) * (2 - pulse)
			part.Size = Vector3.new(info.size.X * sx, info.size.Y * sy, info.size.Z * sx)
			local bottomShift = -(1 - sy) * info.size.Y * 0.42
			part.CFrame = info.cf + Vector3.new(0, bottomShift, 0)
			if part.Name == "ShellMesh" then
				part.Transparency = 0.78 - 0.54 * easeShell
			else
				part.Transparency = 0.9 - 0.76 * easeShell
			end
		end
	end
end

local function SpawnShockwave(self: View, pos: Vector3, startSize: number, endSize: number, duration: number, color: Color3): ()
	local part = Instance.new("Part")
	part.Name = "ClientEggShockwave"
	part.Archivable = false
	part.Anchored = true
	part.CanCollide = false
	part.CanQuery = false
	part.CanTouch = false
	part.Transparency = 1
	part.Size = Vector3.new(startSize, 0.05, startSize)
	part.Position = Vector3.new(pos.X, FLOOR_Y + 0.05, pos.Z)

	local gui = Instance.new("SurfaceGui")
	gui.Face = Enum.NormalId.Top
	gui.LightInfluence = 0
	gui.SizingMode = Enum.SurfaceGuiSizingMode.PixelsPerStud
	gui.PixelsPerStud = 48
	gui.Parent = part

	local frame = Instance.new("Frame")
	frame.Size = UDim2.fromScale(0.92, 0.92)
	frame.Position = UDim2.fromScale(0.04, 0.04)
	frame.BackgroundColor3 = color
	frame.BackgroundTransparency = 0.72
	frame.Parent = gui

	local corner = Instance.new("UICorner")
	corner.CornerRadius = UDim.new(1, 0)
	corner.Parent = frame

	local stroke = Instance.new("UIStroke")
	stroke.Color = color
	stroke.Thickness = 16
	stroke.Transparency = 0.1
	stroke.Parent = frame

	part.Parent = workspace
	table.insert(self.shockwaves, {
		part = part,
		stroke = stroke,
		frame = frame,
		age = 0,
		duration = duration,
		startSize = startSize,
		endSize = endSize,
		color = color,
	})
end

local function SpawnHitChipShards(self: View, hitPos: Vector3, awayDir: Vector3, count: number): ()
	local brokenTpl = ModelTemplates.FindEffect("EggDebris_Broken")
	if not brokenTpl or not brokenTpl:IsA("Model") then
		return
	end
	local candidates: { BasePart } = {}
	for _, child in brokenTpl:GetChildren() do
		if child:IsA("BasePart") and string.sub(child.Name, 1, 6) == "Shard_" then
			table.insert(candidates, child)
		end
	end
	if #candidates == 0 then
		return
	end
	local flatAway = Vector3.new(awayDir.X, 0, awayDir.Z)
	local baseDir = if flatAway.Magnitude > 0.01 then flatAway.Unit else Vector3.zAxis
	for _ = 1, count do
		local src = candidates[math.random(1, #candidates)]
		local chip = src:Clone()
		chip.Name = "ClientEggHitChip"
		chip.Archivable = false
		chip.Anchored = true
		chip.CanCollide = false
		chip.CanQuery = false
		chip.CanTouch = false
		local scaledSize = src.Size * 0.36
		chip.Size = scaledSize
		local spread = Vector3.new((math.random() - 0.5) * 1.4, 0, (math.random() - 0.5) * 1.4)
		local launchDir = (baseDir + spread).Unit
		local speed = 6 + math.random() * 8
		local vel = Vector3.new(launchDir.X * speed, 8 + math.random() * 7, launchDir.Z * speed)
		local rot = CFrame.Angles(math.random() * 6, math.random() * 6, math.random() * 6)
		chip.CFrame = CFrame.new(hitPos) * rot
		chip.Parent = workspace
		table.insert(self.shards, {
			part = chip,
			pos = hitPos,
			vel = vel,
			rot = rot,
			angVel = Vector3.new((math.random() - 0.5) * 14, (math.random() - 0.5) * 14, (math.random() - 0.5) * 14),
			bounces = 1,
			settledAt = nil,
			holdSeconds = 0.25,
			fadeSeconds = 0.35,
			baseSize = scaledSize,
			shrinkOnFade = true,
			age = 0,
			maxAge = 0.72,
		})
	end
end

local function ExecuteBrokenExplosion(self: View, pos: Vector3): ()
	local floorCenter = Vector3.new(pos.X, FLOOR_Y, pos.Z)
	local shellSize, eggScale = GetEggTemplateMetrics()
	local velScale = math.sqrt(math.max(1, eggScale))
	local brokenTpl = ModelTemplates.FindEffect("EggDebris_Broken")
	if brokenTpl and brokenTpl:IsA("Model") then
		local hold = Config.Horror.CorpseEgg.DebrisLifetimeSeconds
		local basePivot = brokenTpl:GetPivot()
		local worldOffset = floorCenter - basePivot.Position
		for _, child in brokenTpl:GetChildren() do
			if child:IsA("BasePart") and string.sub(child.Name, 1, 6) == "Shard_" then
				local shard = child:Clone()
				shard.Name = "ClientEggBrokenShard"
				shard.Archivable = false
				shard.Anchored = true
				shard.CanCollide = false
				shard.CanQuery = false
				shard.CanTouch = false
				local startPos = child.Position + worldOffset
				local radial = Vector3.new(startPos.X - floorCenter.X, 0, startPos.Z - floorCenter.Z)
				local dir = if radial.Magnitude > 0.05 then radial.Unit else Vector3.new(math.cos(math.random() * 6.28), 0, math.sin(math.random() * 6.28))
				local horizSpeed = (9 + math.random() * 11) * velScale
				local upSpeed = (11 + math.random() * 12) * velScale
				local rot = child.CFrame - child.Position
				shard.CFrame = CFrame.new(startPos) * rot
				shard.Parent = workspace
				table.insert(self.shards, {
					part = shard,
					pos = startPos,
					vel = Vector3.new(dir.X * horizSpeed, upSpeed, dir.Z * horizSpeed),
					rot = rot,
					angVel = Vector3.new((math.random() - 0.5) * 11, (math.random() - 0.5) * 11, (math.random() - 0.5) * 11),
					bounces = 0,
					settledAt = nil,
					holdSeconds = hold,
					fadeSeconds = 0.65,
					baseSize = shard.Size,
					shrinkOnFade = false,
					age = 0,
					maxAge = nil,
				})
			end
		end

		local centerPart = brokenTpl:FindFirstChild("Center")
		if centerPart and centerPart:IsA("BasePart") then
			local host = centerPart:Clone()
			host.Name = "ClientEggBrokenBurstHost"
			host.Archivable = false
			host.Position = floorCenter + Vector3.new(0, shellSize.Y * 0.36, 0)
			host.Parent = workspace
			local burst = host:FindFirstChild("ShatterBurst")
			if burst and burst:IsA("ParticleEmitter") then
				burst:Emit(32)
			end
			table.insert(self.tempHosts, { inst = host :: Instance, expiresAt = os.clock() + 1.4 })
		end
	end

	SpawnShockwave(self, floorCenter, 3.5 * eggScale, 13.5 * eggScale, 0.45, Color3.fromRGB(215, 115, 255))
	TriggerCameraShake(self, floorCenter, 26 * math.max(1, eggScale * 0.65), 0.42, 0.28)
end

local function SpawnBrokenWithPreShatter(self: View, pos: Vector3): ()
	local shellSize = GetEggTemplateMetrics()
	local flash = Instance.new("Part")
	flash.Name = "ClientEggPreShatterFlash"
	flash.Archivable = false
	flash.Shape = Enum.PartType.Ball
	flash.Material = Enum.Material.Neon
	flash.Color = Color3.fromRGB(245, 195, 255)
	flash.Transparency = 0.2
	flash.Anchored = true
	flash.CanCollide = false
	flash.CanQuery = false
	flash.CanTouch = false
	flash.Size = shellSize
	flash.Position = Vector3.new(pos.X, FLOOR_Y + shellSize.Y * 0.5, pos.Z)
	flash.Parent = workspace

	if self.pendingShatter and self.pendingShatter.flashPart.Parent then
		self.pendingShatter.flashPart:Destroy()
	end
	self.pendingShatter = {
		pos = pos,
		flashPart = flash,
		baseSize = shellSize,
		elapsed = 0,
		delaySeconds = 0.08,
	}
end

local function SpawnBurstShards(self: View, originPos: Vector3, count: number, horizMin: number, horizMax: number, upMin: number, upMax: number, sizeScale: number): ()
	local brokenTpl = ModelTemplates.FindEffect("EggDebris_Broken")
	if not brokenTpl or not brokenTpl:IsA("Model") then
		return
	end
	local candidates: { BasePart } = {}
	for _, child in brokenTpl:GetChildren() do
		if child:IsA("BasePart") and string.sub(child.Name, 1, 6) == "Shard_" then
			table.insert(candidates, child)
		end
	end
	if #candidates == 0 then
		return
	end
	local hold = Config.Horror.CorpseEgg.DebrisLifetimeSeconds
	for i = 1, count do
		local src = candidates[((i - 1) % #candidates) + 1]
		local shard = src:Clone()
		shard.Name = "ClientEggHatchBurstShard"
		shard.Archivable = false
		shard.Anchored = true
		shard.CanCollide = false
		shard.CanQuery = false
		shard.CanTouch = false
		local scaledSize = src.Size * sizeScale
		shard.Size = scaledSize
		local angle = (i / count) * math.pi * 2 + (math.random() - 0.5) * 0.45
		local dir = Vector3.new(math.cos(angle), 0, math.sin(angle))
		local horizSpeed = horizMin + math.random() * math.max(0.1, horizMax - horizMin)
		local upSpeed = upMin + math.random() * math.max(0.1, upMax - upMin)
		local startPos = originPos + dir * (0.4 + math.random() * 1.1)
		local rot = CFrame.Angles(math.random() * 6, math.random() * 6, math.random() * 6)
		shard.CFrame = CFrame.new(startPos) * rot
		shard.Parent = workspace
		table.insert(self.shards, {
			part = shard,
			pos = startPos,
			vel = Vector3.new(dir.X * horizSpeed, upSpeed, dir.Z * horizSpeed),
			rot = rot,
			angVel = Vector3.new((math.random() - 0.5) * 14, (math.random() - 0.5) * 14, (math.random() - 0.5) * 14),
			bounces = 0,
			settledAt = nil,
			holdSeconds = hold,
			fadeSeconds = 0.65,
			baseSize = scaledSize,
			shrinkOnFade = false,
			age = 0,
			maxAge = nil,
		})
	end
end

local function SpawnHatchedEnding(self: View, pos: Vector3): ()
	local floorCenter = Vector3.new(pos.X, FLOOR_Y, pos.Z)
	local shellSize, eggScale = GetEggTemplateMetrics()
	local tpl = ModelTemplates.FindEffect("EggDebris_Hatched")
	if tpl and tpl:IsA("Model") then
		local clone = tpl:Clone()
		clone.Name = "EggDebris_Hatched_ClientDebris"
		clone.Archivable = false
		clone:PivotTo(CFrame.new(floorCenter))
		clone.Parent = workspace
		local hBase = clone:FindFirstChild("HatchedShellBase")
		local mist = if hBase then hBase:FindFirstChild("HatchMist") else nil
		if mist and mist:IsA("ParticleEmitter") then
			mist:Emit(48)
		end
		table.insert(self.fadingModels, {
			model = clone,
			age = 0,
			holdSeconds = Config.Horror.CorpseEgg.DebrisLifetimeSeconds + 1.0,
			fadeSeconds = 0.75,
		})
	end

	local flash = Instance.new("Part")
	flash.Name = "ClientEggHatchFlash"
	flash.Archivable = false
	flash.Shape = Enum.PartType.Ball
	flash.Material = Enum.Material.Neon
	flash.Color = Color3.fromRGB(255, 110, 175)
	flash.Transparency = 0.15
	flash.Anchored = true
	flash.CanCollide = false
	flash.CanQuery = false
	flash.CanTouch = false
	local startFlashSize = shellSize * 0.85
	flash.Size = startFlashSize
	flash.Position = floorCenter + Vector3.new(0, shellSize.Y * 0.52, 0)
	flash.Parent = workspace
	table.insert(self.fadingFlashes, {
		part = flash,
		age = 0,
		duration = 0.18,
		startSize = startFlashSize,
		endSize = shellSize * 1.45,
		startTrans = 0.15,
	})

	SpawnBurstShards(self, floorCenter + Vector3.new(0, shellSize.Y * 0.55, 0), 12, 8, 16, 16, 26, 0.52)
	SpawnHitChipShards(self, floorCenter + Vector3.new(0, shellSize.Y * 0.44, 0), Vector3.zAxis, 8)
	SpawnShockwave(self, floorCenter, 3.8 * eggScale, 18.0 * eggScale, 0.58, Color3.fromRGB(255, 65, 110))
	SpawnShockwave(self, floorCenter, 2.2 * eggScale, 11.0 * eggScale, 0.36, Color3.fromRGB(255, 195, 235))
	TriggerCameraShake(self, floorCenter, 34 * math.max(1, eggScale * 0.65), 0.68, 0.40)
end

function CorpseEggView.new(): View
	return setmetatable({
		eggSnapshot = nil,
		auraPart = nil,
		mutatingItemId = nil,
		mutatingModel = nil,
		mutatingAnimTime = 0,
		cachedRigModel = nil,
		cachedMotors = {},
		cocoonPreview = nil,
		cocoonBaseParts = {},
		baseShellSize = nil,
		baseShellCF = nil,
		baseShellPart = nil,
		baseShellTransparency = nil,
		incubatingMonster = nil,
		incubatingRootPart = nil,
		incubatingVisualParts = {},
		incubatingTrack = nil,
		incubatingLastScale = 0,
		incubatingLastScaleAt = 0,
		hiddenEmbryoPart = nil,
		hiddenEmbryoTransparency = nil,
		baseEmbryoSize = nil,
		baseEmbryoCF = nil,
		baseRingSize = nil,
		baseRingCF = nil,
		hitSquashUntil = 0,
		hitSquashStart = 0,
		hitDir = Vector3.zAxis,
		hitFlashUntil = 0,
		hitHighlight = nil,
		imminentHighlight = nil,
		mutatingOutlineHighlight = nil,
		eggOutlineHighlight = nil,
		crackFlashStage = 0,
		crackFlashUntil = 0,
		lastCrackCount = 0,
		embryoBumpUntil = 0,
		pulsePhase = 0,
		localHatchElapsed = 0,
		heartbeat = nil,
		cameraShakeUntil = 0,
		cameraShakeStart = 0,
		cameraShakeAmp = 0,
		lastShakeOffset = Vector3.zero,
		shards = {},
		shockwaves = {},
		fadingModels = {},
		fadingFlashes = {},
		pendingShatter = nil,
		tempHosts = {},
	}, CorpseEggView)
end

function CorpseEggView.ApplyState(self: View, snap: HorrorTypes.CorpseEggSnapshot?, silent: boolean?): ()
	if not snap then
		self.heartbeat = Audio.SyncLoop(self.heartbeat, nil)
		self.eggSnapshot = nil
		ClearAura(self)
		ClearEggVisualCache(self)
		return
	end
	if snap.state == "Broken" or snap.state == "Hatched" then
		self.heartbeat = Audio.SyncLoop(self.heartbeat, nil)
		ClearAura(self)
		ClearEggVisualCache(self)
		if not silent then
			if snap.state == "Broken" then
				SpawnBrokenWithPreShatter(self, snap.position)
			else
				SpawnHatchedEnding(self, snap.position)
			end
		end
		self.eggSnapshot = nil
		return
	end

	local isNewEgg = not self.eggSnapshot or self.eggSnapshot.eggId ~= snap.eggId
	if isNewEgg then
		self.pulsePhase = 0
		self.localHatchElapsed = snap.hatchElapsed
		ClearEggVisualCache(self)
	elseif snap.state == "EggActive" then
		self.localHatchElapsed = math.max(self.localHatchElapsed, snap.hatchElapsed)
	end

	local prevState = if self.eggSnapshot then self.eggSnapshot.state else nil
	self.eggSnapshot = snap
	self.heartbeat = Audio.SyncLoop(self.heartbeat, if snap.state == "EggActive" then "EggHeartbeat" else nil, snap.position)
	if snap.state == "Mutating" then
		if not self.auraPart or not self.auraPart.Parent then
			local tpl = ModelTemplates.FindEffectInstance("MutatingAura")
			if tpl and tpl:IsA("BasePart") then
				local clone = tpl:Clone()
				clone.Name = "ClientMutatingAura"
				clone.Archivable = false
				clone.Parent = workspace
				self.auraPart = clone
			end
		end
		if self.auraPart then
			self.auraPart.Position = snap.position
		end
	else
		if prevState == "Mutating" then
			ClearEggVisualCache(self)
		end
		ClearAura(self)
	end
end

function CorpseEggView.OnEggHit(
	self: View,
	hp: number,
	maxHp: number,
	hitPos: Vector3?,
	attackerPos: Vector3?
): ()
	local now = os.clock()
	self.hitSquashStart = now
	self.hitSquashUntil = now + 0.24
	self.hitFlashUntil = now + 0.09

	local eggPos = if self.eggSnapshot then self.eggSnapshot.position else Vector3.zero
	if attackerPos then
		local d = Vector3.new(eggPos.X - attackerPos.X, 0, eggPos.Z - attackerPos.Z)
		self.hitDir = if d.Magnitude > 0.01 then d.Unit else Vector3.zAxis
	else
		self.hitDir = Vector3.zAxis
	end

	if self.eggSnapshot then
		self.eggSnapshot.hp = hp
		self.eggSnapshot.maxHp = maxHp
	end

	local hpRatio = if maxHp > 0 then math.clamp(hp / maxHp, 0, 1) else 1
	local crackCount = if hpRatio <= 0.25 then 4 elseif hpRatio <= 0.50 then 3 elseif hpRatio <= 0.75 then 2 elseif hpRatio < 0.99 then 1 else 0
	if crackCount > self.lastCrackCount then
		self.crackFlashStage = crackCount
		self.crackFlashUntil = now + 0.24
	end
	self.lastCrackCount = crackCount

	local soundPos = hitPos or eggPos
	Audio.PlayTuned("EggHit", soundPos, Config.Horror.Sounds.EggHit, 0.92 + math.random() * 0.16, 1.0)

	local runtime = workspace:FindFirstChild("GameRuntime")
	local resolvedHitPos = hitPos or (eggPos + Vector3.new(0, 2.2, 0))
	if runtime then
		for _, child in runtime:GetChildren() do
			if child:IsA("Model") and string.sub(child.Name, 1, 11) == "MonsterEgg_" then
				local shell = child:FindFirstChild("ShellMesh")
				if shell and shell:IsA("BasePart") then
					resolvedHitPos = hitPos or shell.Position
					local att = shell:FindFirstChild("HitSparkAttachment")
					if att then
						local sparks = att:FindFirstChild("HitSparks")
						if sparks and sparks:IsA("ParticleEmitter") then
							sparks:Emit(if crackCount > 0 then 14 else 10)
						end
						local slime = att:FindFirstChild("SlimeSplash")
						if slime and slime:IsA("ParticleEmitter") then
							slime:Emit(10)
						end
						local ring = att:FindFirstChild("ShockRing")
						if ring and ring:IsA("ParticleEmitter") then
							ring:Emit(1)
						end
					end
				end
				break
			end
		end
	end

	SpawnHitChipShards(self, resolvedHitPos, -self.hitDir, math.random(2, 4))
	TriggerCameraShake(self, eggPos, 18, 0.28, 0.20)
end

local function StepActiveEffects(self: View, dt: number): ()
	local now = os.clock()

	-- Pre-shatter 0.08s burst anticipation
	if self.pendingShatter then
		local ps = self.pendingShatter
		ps.elapsed += dt
		local frac = math.clamp(ps.elapsed / ps.delaySeconds, 0, 1)
		if ps.flashPart.Parent then
			local scale = 1 - 0.35 * frac
			ps.flashPart.Size = ps.baseSize * scale
			ps.flashPart.Transparency = 0.2 - 0.18 * frac
		end
		if ps.elapsed >= ps.delaySeconds then
			local burstPos = ps.pos
			if ps.flashPart.Parent then
				ps.flashPart:Destroy()
			end
			self.pendingShatter = nil
			ExecuteBrokenExplosion(self, burstPos)
		end
	end

	-- Ballistic debris shards
	for i = #self.shards, 1, -1 do
		local s = self.shards[i]
		if not s.part.Parent then
			table.remove(self.shards, i)
			continue
		end
		s.age += dt
		if s.maxAge and s.age >= s.maxAge then
			s.part:Destroy()
			table.remove(self.shards, i)
			continue
		end
		if s.settledAt == nil then
			s.vel = s.vel + Vector3.new(0, -44 * dt, 0)
			local nextPos = s.pos + s.vel * dt
			s.rot = s.rot * CFrame.Angles(s.angVel.X * dt, s.angVel.Y * dt, s.angVel.Z * dt)
			local groundY = FLOOR_Y + math.min(0.35, s.baseSize.Y * 0.25)
			if nextPos.Y <= groundY then
				nextPos = Vector3.new(nextPos.X, groundY, nextPos.Z)
				if s.bounces < 2 and math.abs(s.vel.Y) > 4.0 then
					s.bounces += 1
					s.vel = Vector3.new(s.vel.X * 0.55, math.abs(s.vel.Y) * 0.36, s.vel.Z * 0.55)
					s.angVel = s.angVel * 0.5
				else
					s.vel = Vector3.zero
					s.angVel = Vector3.zero
					s.settledAt = s.age
				end
			end
			s.pos = nextPos
			s.part.CFrame = CFrame.new(s.pos) * s.rot
		else
			local restElapsed = s.age - s.settledAt
			if restElapsed >= s.holdSeconds then
				local fadeFrac = math.clamp((restElapsed - s.holdSeconds) / s.fadeSeconds, 0, 1)
				s.part.Transparency = fadeFrac
				if s.shrinkOnFade then
					s.part.Size = s.baseSize * math.max(0.05, 1 - fadeFrac)
				end
				if fadeFrac >= 1 then
					s.part:Destroy()
					table.remove(self.shards, i)
				end
			end
		end
	end

	-- Expanding ground shockwaves
	for i = #self.shockwaves, 1, -1 do
		local w = self.shockwaves[i]
		if not w.part.Parent then
			table.remove(self.shockwaves, i)
			continue
		end
		w.age += dt
		local frac = math.clamp(w.age / w.duration, 0, 1)
		local ease = 1 - (1 - frac) * (1 - frac)
		local sz = w.startSize + (w.endSize - w.startSize) * ease
		w.part.Size = Vector3.new(sz, 0.05, sz)
		w.stroke.Transparency = 0.1 + 0.9 * frac
		w.frame.BackgroundTransparency = 0.72 + 0.28 * frac
		if frac >= 1 then
			w.part:Destroy()
			table.remove(self.shockwaves, i)
		end
	end

	-- Fading hatched debris models
	for i = #self.fadingModels, 1, -1 do
		local fm = self.fadingModels[i]
		if not fm.model.Parent then
			table.remove(self.fadingModels, i)
			continue
		end
		fm.age += dt
		if fm.age >= fm.holdSeconds then
			local fadeFrac = math.clamp((fm.age - fm.holdSeconds) / fm.fadeSeconds, 0, 1)
			for _, desc in fm.model:GetDescendants() do
				if desc:IsA("BasePart") then
					desc.Transparency = math.max(desc.Transparency, fadeFrac)
				end
			end
			if fadeFrac >= 1 then
				fm.model:Destroy()
				table.remove(self.fadingModels, i)
			end
		end
	end

	-- Fading hatch flashes
	for i = #self.fadingFlashes, 1, -1 do
		local ff = self.fadingFlashes[i]
		if not ff.part.Parent then
			table.remove(self.fadingFlashes, i)
			continue
		end
		ff.age += dt
		local frac = math.clamp(ff.age / math.max(0.02, ff.duration), 0, 1)
		local ease = 1 - (1 - frac) * (1 - frac)
		ff.part.Size = ff.startSize:Lerp(ff.endSize, ease)
		ff.part.Transparency = ff.startTrans + (1 - ff.startTrans) * frac
		if frac >= 1 then
			ff.part:Destroy()
			table.remove(self.fadingFlashes, i)
		end
	end

	-- Temporary emitter hosts cleanup
	for i = #self.tempHosts, 1, -1 do
		local t = self.tempHosts[i]
		if now >= t.expiresAt then
			if t.inst.Parent then
				t.inst:Destroy()
			end
			table.remove(self.tempHosts, i)
		end
	end

	-- Camera shake via CameraOffset
	if self.cameraShakeUntil > 0 then
		ResetCameraShake(self)
		if now < self.cameraShakeUntil then
			local dur = math.max(0.05, self.cameraShakeUntil - self.cameraShakeStart)
			local remainFrac = math.clamp((self.cameraShakeUntil - now) / dur, 0, 1)
			local amp = self.cameraShakeAmp * remainFrac
			local offset = Vector3.new(
				math.sin(now * 67) * amp,
				math.cos(now * 83) * amp * 0.7,
				math.sin(now * 51) * amp * 0.4
			)
			local player = Players.LocalPlayer
			local char = if player then player.Character else nil
			local hum = if char then char:FindFirstChildOfClass("Humanoid") else nil
			if hum then
				hum.CameraOffset = hum.CameraOffset + offset
				self.lastShakeOffset = offset
			end
		else
			self.cameraShakeUntil = 0
			self.cameraShakeAmp = 0
		end
	end
end

function CorpseEggView.Update(self: View, dt: number): ()
	StepActiveEffects(self, dt)

	local snap = self.eggSnapshot
	if not snap then
		return
	end
	if snap.state == "Mutating" then
		self.mutatingAnimTime += dt
		local model = ResolveMutatingModel(self, snap.sourceItemId)
		local phase: HorrorTypes.MutatingPhaseKind = snap.mutatingPhase or "Escaping"
		local progress = snap.mutatingProgress or 0
		if model then
			UpdateMutatingRigPose(self, model, phase, progress, self.mutatingAnimTime)
			if not self.mutatingOutlineHighlight or self.mutatingOutlineHighlight.Parent ~= model then
				if self.mutatingOutlineHighlight then
					self.mutatingOutlineHighlight:Destroy()
				end
				local hl = Instance.new("Highlight")
				hl.Name = "MutatingCorpseOutlineHighlight"
				hl.Parent = model
				self.mutatingOutlineHighlight = hl
			end
			ApplyDefaultOutline(self.mutatingOutlineHighlight :: Highlight, model, not HasPassiveStatusHighlight(model))
		elseif self.mutatingOutlineHighlight then
			self.mutatingOutlineHighlight:Destroy()
			self.mutatingOutlineHighlight = nil
		end
		if phase == "Cocooning" then
			UpdateCocoonPreview(self, snap.position, progress)
		elseif self.cocoonPreview then
			self.cocoonPreview:Destroy()
			self.cocoonPreview = nil
			table.clear(self.cocoonBaseParts)
		end
		if self.auraPart and self.auraPart.Parent then
			local bodyPart = if model
				then (model:FindFirstChild("UpperTorso") or model.PrimaryPart or model:FindFirstChild("HumanoidRootPart"))
				else nil
			if bodyPart and bodyPart:IsA("BasePart") then
				self.auraPart.Position = bodyPart.Position
			else
				self.auraPart.Position = snap.position
			end
		end
		return
	end
	if snap.state ~= "EggActive" then
		return
	end

	local runtime = workspace:FindFirstChild("GameRuntime")
	if not runtime then
		return
	end
	local eggModel: Model? = nil
	for _, child in runtime:GetChildren() do
		if child:IsA("Model") and string.sub(child.Name, 1, 11) == "MonsterEgg_" then
			eggModel = child
			break
		end
	end
	if not eggModel then
		return
	end

	local now = os.clock()

	-- 轨道 A（耐久 -> 4 档贴壳发光裂纹 + 受击高亮爆闪）
	local hpRatio = if snap.maxHp > 0 then math.clamp(snap.hp / snap.maxHp, 0, 1) else 1
	local crackCount = if hpRatio <= 0.25 then 4 elseif hpRatio <= 0.50 then 3 elseif hpRatio <= 0.75 then 2 elseif hpRatio < 0.99 then 1 else 0
	for stage = 1, 4 do
		local crack = eggModel:FindFirstChild("CrackStage" .. stage)
		if crack and crack:IsA("BasePart") then
			if stage <= crackCount then
				local isFlashing = stage == self.crackFlashStage and now < self.crackFlashUntil
				crack.Transparency = if isFlashing then 0 else 0.06
				crack.Color = if isFlashing
					then Color3.fromRGB(255, 245, 195)
					else Color3.fromRGB(255, 175 - stage * 18, 55)
			else
				crack.Transparency = 1
			end
		end
	end

	-- 受击高亮闪白/紫光
	if now < self.hitFlashUntil then
		if not self.hitHighlight or self.hitHighlight.Parent ~= eggModel then
			if self.hitHighlight then
				self.hitHighlight:Destroy()
			end
			local hl = Instance.new("Highlight")
			hl.Name = "EggHitFlashHighlight"
			hl.Adornee = eggModel
			hl.FillColor = Color3.fromRGB(255, 215, 255)
			hl.OutlineColor = Color3.fromRGB(255, 130, 255)
			hl.FillTransparency = 0.25
			hl.OutlineTransparency = 0.05
			hl.Parent = eggModel
			self.hitHighlight = hl
		end
	elseif self.hitHighlight then
		self.hitHighlight:Destroy()
		self.hitHighlight = nil
	end

	-- 轨道 B（孵化进度 -> 动态加速心跳脉动、内部胚胎顶撞与最后 3 秒临近破壳前兆）
	self.localHatchElapsed = math.min(snap.hatchDuration, math.max(self.localHatchElapsed + (if workspace:GetAttribute("NightFilmKind") == "Egg" then 0 else dt), snap.hatchElapsed))
	local hatchRatio = if snap.hatchDuration > 0 then math.clamp(self.localHatchElapsed / snap.hatchDuration, 0, 1) else 0
	local remaining = math.max(0, snap.hatchDuration - self.localHatchElapsed)
	local imminentWindow = Config.Horror.CorpseEgg.PreHatchImminentSeconds or 3.0
	local imminentT = math.clamp((imminentWindow - remaining) / math.max(0.1, imminentWindow), 0, 1)
	local imminentSq = imminentT * imminentT

	Audio.SetLoopTuning(self.heartbeat, 1.0 + hatchRatio * 0.48 + imminentT * 0.18, 1.0 + hatchRatio * 0.65 + imminentT * 0.2)

	local previousCycle = math.floor(self.pulsePhase / (2 * math.pi))
	self.pulsePhase += dt * (3.2 + hatchRatio * 9.5 + imminentT * 10.0)
	if math.floor(self.pulsePhase / (2 * math.pi)) > previousCycle then
		Audio.PlayTuned("EggShellKnock", snap.position, nil, 0.94 + hatchRatio * 0.26 + imminentT * 0.16, 0.9 + hatchRatio * 0.3)
		self.embryoBumpUntil = now + 0.16
	end
	local pulse = 0.5 + 0.5 * math.sin(self.pulsePhase)
	local rapidFlash = 0.5 + 0.5 * math.sin(now * (26 + imminentT * 28))

	-- 临近破壳紫红脉动光效（受击闪白时优先显示受击 Highlight）
	if imminentT > 0 and not self.hitHighlight then
		if not self.imminentHighlight or self.imminentHighlight.Parent ~= eggModel then
			if self.imminentHighlight then
				self.imminentHighlight:Destroy()
			end
			local hl = Instance.new("Highlight")
			hl.Name = "EggImminentHighlight"
			hl.DepthMode = Enum.HighlightDepthMode.Occluded
			hl.Adornee = eggModel
			hl.Parent = eggModel
			self.imminentHighlight = hl
		end
		local hl = self.imminentHighlight :: Highlight
		hl.FillColor = Color3.fromRGB(220, 45, 165):Lerp(Color3.fromRGB(255, 195, 225), rapidFlash * imminentT * 0.65)
		hl.OutlineColor = Color3.fromRGB(255, 70, 145):Lerp(Color3.fromRGB(255, 240, 250), rapidFlash * imminentT * 0.7)
		hl.FillTransparency = 0.86 - 0.52 * imminentT * (0.4 + 0.6 * rapidFlash)
		hl.OutlineTransparency = 0.55 - 0.48 * imminentT * (0.4 + 0.6 * rapidFlash)
		hl.Enabled = true
	elseif self.imminentHighlight then
		if self.hitHighlight then
			self.imminentHighlight.Enabled = false
		else
			self.imminentHighlight:Destroy()
			self.imminentHighlight = nil
		end
	end

	local showDefaultEggOutline = (self.hitHighlight == nil)
		and not (self.imminentHighlight ~= nil and self.imminentHighlight.Enabled)
		and not HasPassiveStatusHighlight(eggModel)
	if not self.eggOutlineHighlight or self.eggOutlineHighlight.Parent ~= eggModel then
		if self.eggOutlineHighlight then
			self.eggOutlineHighlight:Destroy()
		end
		local hl = Instance.new("Highlight")
		hl.Name = "EggOutlineHighlight"
		hl.Parent = eggModel
		self.eggOutlineHighlight = hl
	end
	ApplyDefaultOutline(self.eggOutlineHighlight :: Highlight, eggModel, showDefaultEggOutline)

	-- 受击挤压回弹 (Squash & Stretch)
	local squashS = 0
	if now < self.hitSquashUntil then
		local elapsed = now - self.hitSquashStart
		squashS = math.sin(elapsed * 32) * math.exp(-elapsed * 11) * 0.14
	end

	local shell = eggModel:FindFirstChild("ShellMesh")
	if shell and shell:IsA("BasePart") then
		if self.baseShellPart ~= shell then
			self.baseShellPart = shell
			self.baseShellSize = shell.Size
			self.baseShellCF = shell.CFrame
			self.baseShellTransparency = shell.Transparency
		end
		local growth = hatchRatio * hatchRatio * (3 - 2 * hatchRatio)
		local ceCfg = Config.Horror.CorpseEgg
		local startTransparency = math.clamp(ceCfg.ShellHatchStartTransparency, 0, 1)
		local endTransparency = math.clamp(ceCfg.ShellHatchEndTransparency, 0, 1)
		shell.Transparency = startTransparency + (endTransparency - startTransparency) * growth
		local baseS = self.baseShellSize :: Vector3
		local baseCF = self.baseShellCF :: CFrame
		local swell = 1 + pulse * (0.025 + hatchRatio * 0.095 + imminentT * 0.065)
		local sx = swell + squashS * 0.9
		local sy = (1 + (swell - 1) * 0.55) - squashS * 1.15
		local sz = swell + squashS * 0.9
		shell.Size = Vector3.new(baseS.X * sx, baseS.Y * sy, baseS.Z * sz)
		local tremorOffset = if imminentT > 0
			then Vector3.new(
				math.sin(now * 58) * 0.26 * imminentSq,
				math.abs(math.cos(now * 71)) * 0.12 * imminentSq,
				math.cos(now * 53) * 0.26 * imminentSq
			)
			else Vector3.zero
		local tiltRot = if imminentT > 0
			then CFrame.Angles(
				math.sin(now * 37) * math.rad(7) * imminentSq,
				0,
				math.cos(now * 43) * math.rad(7) * imminentSq
			)
			else CFrame.identity
		shell.CFrame = (baseCF + self.hitDir * (squashS * 1.1) + tremorOffset) * tiltRot

		local light = shell:FindFirstChild("PulseLight")
		if light and light:IsA("PointLight") then
			light.Brightness = 1.4 + hatchRatio * 2.8 + pulse * 1.4 + imminentT * (2.6 + 2.4 * rapidFlash)
			light.Range = 12 + hatchRatio * 12 + imminentT * 8
			local baseLightCol = Color3.fromRGB(210, 65, 255):Lerp(Color3.fromRGB(255, 60, 85), hatchRatio)
			light.Color = if imminentT > 0
				then baseLightCol:Lerp(Color3.fromRGB(255, 225, 240), rapidFlash * imminentT * 0.65)
				else baseLightCol
		end
	end

	local inner = eggModel:FindFirstChild("InnerEmbryo") or eggModel:FindFirstChild("InnerSilhouette")
	if shell and shell:IsA("BasePart") then
		if not self.incubatingMonster or not self.incubatingMonster.Parent then
			if self.incubatingMonster then
				ClearIncubatingMonster(self)
			end
			SpawnIncubatingMonster(self, eggModel)
		end
	end

	local incubatingMonster = self.incubatingMonster
	if incubatingMonster and incubatingMonster.Parent and shell and shell:IsA("BasePart") then
		if inner and inner:IsA("BasePart") then
			if self.hiddenEmbryoPart ~= inner then
				if self.hiddenEmbryoPart and self.hiddenEmbryoPart.Parent and self.hiddenEmbryoTransparency ~= nil then
					self.hiddenEmbryoPart.Transparency = self.hiddenEmbryoTransparency
				end
				self.hiddenEmbryoPart = inner
				self.hiddenEmbryoTransparency = inner.Transparency
			end
			inner.Transparency = 1
		end
		local baseS = self.baseShellSize :: Vector3
		local baseCF = self.baseShellCF :: CFrame
		local growth = hatchRatio * hatchRatio * (3 - 2 * hatchRatio)
		local shellFitRatio = math.min(baseS.X / BASE_SHELL_SIZE.X, baseS.Y / BASE_SHELL_SIZE.Y, baseS.Z / BASE_SHELL_SIZE.Z)
		local targetScale = math.max(
			0.05,
			HATCH_END_SCALE_AT_BASE_SHELL * shellFitRatio * (HATCH_START_SCALE_RATIO + (1 - HATCH_START_SCALE_RATIO) * growth)
		)
		local scaleDelta = math.abs(targetScale - self.incubatingLastScale)
		local shouldRescale = self.incubatingLastScale <= 0
			or (hatchRatio >= 0.999 and scaleDelta > 1e-3)
			or (scaleDelta >= HATCH_SCALE_EPSILON and now - self.incubatingLastScaleAt >= HATCH_SCALE_MIN_INTERVAL)
		if shouldRescale then
			incubatingMonster:ScaleTo(targetScale)
			self.incubatingLastScale = targetScale
			self.incubatingLastScaleAt = now
		end
		local floatDamp = 1 - 0.55 * growth
		local floatPhase = now * (math.pi * 2 / HATCH_FLOAT_PERIOD)
		local floatY = math.sin(floatPhase) * HATCH_FLOAT_AMPLITUDE * (baseS.Y / BASE_SHELL_SIZE.Y) * floatDamp
		local swayRad = math.rad(HATCH_SWAY_MAX_DEG) * floatDamp
		local swayRot = CFrame.Angles(
			math.sin(floatPhase * 0.73) * swayRad,
			math.sin(floatPhase * 0.47) * swayRad * 1.1,
			math.cos(floatPhase * 0.61) * swayRad
		)
		local eggCenter = baseCF.Position + Vector3.new(0, floatY, 0)
		local rootPart = self.incubatingRootPart
		local centerInRoot = if rootPart and rootPart.Parent
			then ComputeVisualCenterInRoot(rootPart, self.incubatingVisualParts)
			else Vector3.zero
		incubatingMonster:PivotTo(CFrame.new(eggCenter) * baseCF.Rotation * swayRot * CFrame.new(-centerInRoot))
	elseif inner and inner:IsA("BasePart") and shell and shell:IsA("BasePart") then
		if not self.baseEmbryoSize then
			self.baseEmbryoSize = inner.Size
			self.baseEmbryoCF = inner.CFrame
		end
		local baseCF = self.baseEmbryoCF :: CFrame
		local bumpMul = (if now < self.embryoBumpUntil then 1.9 else 1.0) * (1 + 2.2 * imminentT)
		local jitterX = (0.05 + hatchRatio * 0.30) * math.sin(self.pulsePhase * 2.4) * bumpMul
		local jitterZ = (0.04 + hatchRatio * 0.24) * math.cos(self.pulsePhase * 1.9) * bumpMul
		local jitterY = (0.03 + hatchRatio * 0.16) * math.abs(math.sin(self.pulsePhase * 2.1)) * (1 + 1.1 * imminentT)
		local yaw = math.sin(self.pulsePhase * 1.1) * (0.12 + hatchRatio * 0.45 + imminentT * 0.35)
		inner.CFrame = (baseCF + Vector3.new(jitterX, jitterY, jitterZ)) * CFrame.Angles(0, yaw, 0)
	end

	local ringPart = eggModel:FindFirstChild("GroundDangerRing")
	if ringPart and ringPart:IsA("BasePart") then
		if not self.baseRingSize then
			self.baseRingSize = ringPart.Size
			self.baseRingCF = ringPart.CFrame
		end
		local baseS = self.baseRingSize :: Vector3
		local ringScale = 0.88 + hatchRatio * 0.45 + pulse * (0.04 + hatchRatio * 0.08) + imminentT * 0.12 * rapidFlash
		ringPart.Size = Vector3.new(baseS.X * ringScale, baseS.Y, baseS.Z * ringScale)
		local ringGui = ringPart:FindFirstChild("RingGui")
		local ringFrame = if ringGui then ringGui:FindFirstChild("RingFrame") else nil
		local ringStroke = if ringFrame then ringFrame:FindFirstChild("RingStroke") else nil
		local ringColor = Color3.fromRGB(195, 65, 255):Lerp(Color3.fromRGB(255, 55, 70), hatchRatio)
		if imminentT > 0 then
			ringColor = ringColor:Lerp(Color3.fromRGB(255, 190, 210), rapidFlash * imminentT * 0.5)
		end
		if ringFrame and ringFrame:IsA("Frame") then
			ringFrame.BackgroundColor3 = ringColor
			ringFrame.BackgroundTransparency = math.clamp(0.90 - hatchRatio * 0.14 - pulse * 0.06 - imminentT * (0.12 + 0.14 * rapidFlash), 0.2, 0.95)
		end
		if ringStroke and ringStroke:IsA("UIStroke") then
			ringStroke.Color = ringColor
			ringStroke.Transparency = math.clamp(0.35 - hatchRatio * 0.25 - pulse * 0.08 - imminentT * 0.12 * rapidFlash, 0.02, 0.9)
		end
	end
end

function CorpseEggView.OnEggSpawned(self: View, pos: Vector3): ()
	local floorCenter = Vector3.new(pos.X, FLOOR_Y, pos.Z)
	local _, eggScale = GetEggTemplateMetrics()
	SpawnShockwave(self, floorCenter, 2.5 * eggScale, 7.5 * eggScale, 0.38, Color3.fromRGB(205, 110, 255))
	TriggerCameraShake(self, floorCenter, 22 * math.max(1, eggScale * 0.65), 0.24, 0.22)
end

function CorpseEggView.OnPlayerPushback(self: View, dir: Vector3?, eggPos: Vector3?, speed: number?): ()
	local player = Players.LocalPlayer
	local char = if player then player.Character else nil
	local root = if char then char:FindFirstChild("HumanoidRootPart") else nil
	if root and root:IsA("BasePart") then
		local fallbackOrigin = eggPos or root.Position
		local baseDir = if dir then Vector3.new(dir.X, 0, dir.Z) else Vector3.new(root.Position.X - fallbackOrigin.X, 0, root.Position.Z - fallbackOrigin.Z)
		local flatDir = if baseDir.Magnitude > 0.01 then baseDir.Unit else -root.CFrame.LookVector
		local pushSpeed = speed or Config.Horror.CorpseEgg.SpawnPushbackSpeed
		local curVel = root.AssemblyLinearVelocity
		root.AssemblyLinearVelocity = Vector3.new(flatDir.X * pushSpeed, curVel.Y, flatDir.Z * pushSpeed)
		TriggerCameraShake(self, fallbackOrigin, 36, 0.26, 0.22)
	end
end

function CorpseEggView.ResetForRound(self: View): ()
	self.heartbeat = Audio.SyncLoop(self.heartbeat, nil)
	ResetCameraShake(self)
	self.cameraShakeUntil = 0
	self.cameraShakeAmp = 0
	ClearAura(self)
	ClearEggVisualCache(self)
	ClearAllEffects(self)
	self.eggSnapshot = nil
	self.mutatingAnimTime = 0
	self.localHatchElapsed = 0
end

function CorpseEggView.Destroy(self: View): ()
	self:ResetForRound()
end

return CorpseEggView
