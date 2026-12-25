-- 手动祭坛炉口表现：驱动岩浆沸腾、锅口聚能环与暗部烟雾、R15 真身灵魂出窍四拍动画、合流坍缩、四层爆点、冲击波环与彗星出药光迹。
--!strict
local Config = require(script.Parent.Parent.Shared.GameConfig)
local GameData = require(script.Parent.Parent.Shared.GameData)
local ModelTemplates = require(script.Parent.Parent.Shared.ModelTemplates)
local Physics = require(script.Parent.Parent.Shared.PhysicsConfig)
local Types = require(script.Parent.Parent.Shared.GameTypes)

local View = {}
View.__index = View

export type CueKind = "Extract" | "ThreadBreak" | "Burst"
export type CueCallback = (kind: CueKind, position: Vector3, quality: number) -> ()
export type BodyPositionResolver = (id: string) -> Vector3?

type QualityPalette = {
	core: Color3,
	primary: Color3,
	secondary: Color3,
	scale: number,
	rings: number,
	sparkCount: number,
}

local Cyan = Color3.fromRGB(108, 241, 255)
local Violet = Color3.fromRGB(187, 93, 255)
local DarkSmokeTexture = "rbxassetid://139738951664564"
local PanicFaceTexture = "rbxassetid://1102142750"
local TrailCount = 7
local PulseSeconds = 0.38
local FlightSeconds = 0.34
local ImpactSeconds = 0.30
local RecentBodyLimit = 256
local MaxPhantoms = 6
local ShockRingPoolSize = 4
local BurstPoolSize = 4
local ConvergenceHeight = 3.8
local ShockRingDuration = 0.44
local BurstRecycleSeconds = 0.72
local BurstLightDuration = 0.28
local SnapHoldSeconds = 0.08

local DefaultBubbleCount = 20
local MaximumBubbleCount = 100
local DefaultGrowthSpeed = 1.5
local DefaultRiseSpeed = 0.5
local DefaultSeaSpeed = 1
local SeaAmplitude = 0.5
local MinimumDiameter = 0.55
local MaximumDiameter = 1.15
local MinimumDuration = 0.9
local MaximumDuration = 1.65
local SurfaceMargin = MaximumDiameter * 0.6
local BubbleColor = Color3.fromRGB(255, 99, 78)
local BubbleTransparency = 0.48
local BurstStart = 0.78
local PopTime = 0.9
local SurfaceLift = 0.06
local PortalIdleTransparency = 1 -- 祭坛闲置时 Portal 贴图透明度
local PortalActiveTransparency = 0.6 -- 祭坛炼制时 Portal 贴图目标透明度
local PortalFadeSeconds = 1.0 -- Portal 透明度淡入与淡出各自耗时，秒
local PortalRotationSpeed = 30 -- Portal 缓慢旋转速度，度/秒

type Flight = {
	shelfKey: string,
	targetId: string?,
	count: number,
	color: Color3,
	origin: Vector3,
	head: Vector3,
	started: number,
	headPart: BasePart,
	parts: { BasePart },
}

type Impact = { part: BasePart, started: number }

type SplashDrop = {
	part: BasePart,
	origin: Vector3,
	velocity: Vector3,
	age: number,
	duration: number,
	size: number,
}

type SplashRipple = {
	part: BasePart,
	age: number,
	duration: number,
	startRadius: number,
	endRadius: number,
}

type BubbleInfo = {
	part: Part,
	age: number,
	duration: number,
	diameter: number,
	x: number,
	z: number,
	riseDistance: number,
}

type RigJoint = {
	name: string,
	parentPart: BasePart,
	childPart: BasePart,
	c0: CFrame,
	c1: CFrame,
}

type RigPartInfo = {
	part: BasePart,
	baseSize: Vector3,
}

type PhantomSlot = {
	model: Model,
	hrp: BasePart,
	upperTorso: BasePart,
	head: BasePart?,
	faceShell: BasePart?,
	faceDecal: Decal?,
	faceOffset: CFrame,
	soulCore: BasePart,
	coreBaseSize: Vector3,
	parts: { RigPartInfo },
	joints: { RigJoint },
	trail: Trail?,
	spark: ParticleEmitter?,
	light: PointLight?,
	bodyAnchorPart: BasePart,
	bodyAttach: Attachment,
	soulAttach: Attachment,
	threadA: Beam,
	threadB: Beam,
	bodyRing: BasePart,
	bodyRingBaseSize: Vector3,
	bodyRingSpin: number,
	assignedId: string?,
	quality: number,
	groupIndex: number,
	phaseSeed: number,
	snapFired: boolean,
	snapOrigin: Vector3,
	implodeOrigin: Vector3,
	implodeCaptured: boolean,
}

type ActiveShockRing = {
	part: BasePart,
	baseSize: Vector3,
	started: number,
	duration: number,
	startScale: number,
	endScale: number,
	spinSpeed: number,
	delay: number,
	position: Vector3,
	yaw: number,
}

type ActiveBurst = {
	part: BasePart,
	flash: ParticleEmitter?,
	flipbook: ParticleEmitter?,
	sparks: ParticleEmitter?,
	darkSmoke: ParticleEmitter?,
	endsAt: number,
}

type SeaState = {
	sea: BasePart,
	mesh: SpecialMesh?,
	texture: Texture?,
	portal: Texture?,
	steam: ParticleEmitter?,
	bubbleFolder: Folder,
	bubbles: { BubbleInfo },
	random: Random,
	connections: { RBXScriptConnection },
	baseSpeed: number,
	waterTransparency: number,
	baseBubbleCount: number,
	baseGrowthSpeed: number,
	baseRiseSpeed: number,
	boilingEnabled: boolean,
	baseSteamRate: number,
	baseSteamSpeed: NumberRange,
	initialOffsetU: number,
	initialOffsetV: number,
	initialTextureTransparency: number,
	initialPortalTransparency: number,
	initialPortalRotation: number,
	portalTransparency: number,
	portalRotation: number,
	seaElapsed: number,
}

export type View = typeof(setmetatable({} :: {
	folder: Folder,
	mouth: Attachment,
	shelfSign: BasePart,
	light: PointLight,
	lightRoot: BasePart,
	burstLightRoot: BasePart,
	burstLight: PointLight,
	burstLightStarted: number,
	burstLightColor: Color3,
	darkSmokeRoot: BasePart,
	darkSmokeEmitter: ParticleEmitter,
	soulGroups: { [number]: Folder },
	phantomSlots: { PhantomSlot },
	phantomMap: { [string]: PhantomSlot },
	extractFired: { [string]: boolean },
	freeRings: { BasePart },
	ringBaseSize: Vector3,
	activeRings: { ActiveShockRing },
	freeBursts: { ActiveBurst },
	activeBursts: { ActiveBurst },
	seaState: SeaState?,
	freeTrails: { { parts: { BasePart }, headPart: BasePart } },
	freeImpacts: { BasePart },
	freeSplashDrops: { BasePart },
	freeRipples: { BasePart },
	flights: { Flight },
	impacts: { Impact },
	splashDrops: { SplashDrop },
	ripples: { SplashRipple },
	splashRandom: Random,
	intakes: { [number]: { [string]: boolean } },
	lastIntake: number,
	pulseStarted: number,
	outputStarted: number,
	lastNow: number?,
	recentBodies: { string },
	completed: { [string]: boolean },
	active: boolean,
	onArrive: ((shelfKey: string, count: number, now: number) -> ())?,
	onCue: CueCallback?,
}, View))

local function ResolveQualityPalette(quality: number?): QualityPalette
	local q = quality or 1
	if q >= 3 then
		return {
			core = Color3.fromRGB(255, 255, 255),
			primary = Color3.fromRGB(115, 245, 255),
			secondary = Color3.fromRGB(255, 108, 248),
			scale = 1.18,
			rings = 2,
			sparkCount = 34,
		}
	elseif q == 2 then
		return {
			core = Color3.fromRGB(255, 250, 222),
			primary = Color3.fromRGB(255, 208, 66),
			secondary = Color3.fromRGB(255, 126, 36),
			scale = 1.08,
			rings = 1,
			sparkCount = 30,
		}
	elseif q > 1 then
		local base = GameData.GetPotionCrystalColor(q)
		return {
			core = Color3.new(1, 1, 1),
			primary = base,
			secondary = Violet,
			scale = 1.05,
			rings = 1,
			sparkCount = 24,
		}
	end
	return {
		core = Color3.fromRGB(232, 252, 255),
		primary = Cyan,
		secondary = Violet,
		scale = 1.0,
		rings = 1,
		sparkCount = 22,
	}
end

local function QualityGroupIndex(quality: number): number
	if quality >= 3 then return 3 end
	if quality == 2 then return 2 end
	return 1
end

local function ComputeOutBack(t: number): number
	local c1 = 1.70158
	local c3 = c1 + 1
	local u = math.clamp(t, 0, 1) - 1
	return 1 + c3 * u * u * u + c1 * u * u
end

local function MakePart(folder: Folder, name: string, color: Color3, ball: boolean?): BasePart
	local part = Instance.new("Part")
	part.Name = name
	part.Material = Enum.Material.Neon
	part.Color = color
	part.Transparency = 1
	part.Anchored = true
	part.CanCollide, part.CanTouch, part.CanQuery = false, false, false
	part.CastShadow = false
	part.Size = Vector3.one * 0.1
	if ball then part.Shape = Enum.PartType.Ball end
	part.Parent = folder
	return part
end

local function DrawLine(part: BasePart, from: Vector3, to: Vector3, width: number, transparency: number): ()
	local length = (to - from).Magnitude
	if length < 0.001 then
		part.Transparency = 1
		return
	end
	part.Size = Vector3.new(width, width, length)
	part.CFrame = CFrame.lookAt((from + to) * 0.5, to)
	part.Transparency = transparency
end

local function ReadNumberAttribute(inst: Instance, name: string, defaultValue: number, minimum: number, maximum: number): number
	local raw = inst:GetAttribute(name)
	if typeof(raw) ~= "number" or raw ~= raw then
		return defaultValue
	end
	return math.clamp(raw, minimum, maximum)
end

local function MakeSoulBeam(parent: Instance, name: string, a0: Attachment, a1: Attachment, texture: string, width: number): Beam
	local beam = Instance.new("Beam")
	beam.Name = name
	beam.Attachment0 = a0
	beam.Attachment1 = a1
	beam.FaceCamera = true
	beam.Width0 = width
	beam.Width1 = width * 0.45
	beam.Texture = texture
	beam.TextureMode = Enum.TextureMode.Stretch
	beam.TextureLength = 1.0
	beam.TextureSpeed = -3.2
	beam.LightEmission = 1
	beam.LightInfluence = 0
	beam.Segments = 14
	beam.Color = ColorSequence.new(Cyan, Violet)
	beam.Transparency = NumberSequence.new({
		NumberSequenceKeypoint.new(0, 0.12),
		NumberSequenceKeypoint.new(0.55, 0.08),
		NumberSequenceKeypoint.new(1, 0.35),
	})
	beam.Enabled = false
	beam.Parent = parent
	return beam
end

local function HidePhantomSlot(slot: PhantomSlot, idleParent: Instance): ()
	for _, info in slot.parts do
		info.part.Transparency = 1
	end
	if slot.faceDecal then slot.faceDecal.Transparency = 1 end
	slot.soulCore.Transparency = 1
	if slot.trail then slot.trail.Enabled = false end
	if slot.light then slot.light.Enabled = false; slot.light.Brightness = 0 end
	slot.threadA.Enabled = false
	slot.threadB.Enabled = false
	slot.bodyRing.Transparency = 1
	slot.assignedId = nil
	slot.snapFired = false
	slot.implodeCaptured = false
	if slot.model.Parent ~= idleParent then
		slot.model.Parent = idleParent
	end
end

local function BuildSoulGroups(folder: Folder): { [number]: Folder }
	local groups: { [number]: Folder } = {}
	for groupIndex = 1, 3 do
		local palette = ResolveQualityPalette(groupIndex)
		local group = Instance.new("Folder")
		group.Name = "SoulGroup_" .. tostring(groupIndex)
		group.Parent = folder
		-- 每个品质分组只共享 1 个 Highlight，全场景最多占 3 个 Highlight 槽位
		local hl = Instance.new("Highlight")
		hl.Name = "SoulHighlight"
		hl.DepthMode = Enum.HighlightDepthMode.Occluded
		hl.FillColor = palette.primary
		hl.FillTransparency = 0.62
		hl.OutlineColor = palette.core:Lerp(palette.primary, 0.45)
		hl.OutlineTransparency = 0.05
		hl.Adornee = group
		hl.Enabled = true
		hl.Parent = group
		groups[groupIndex] = group
	end
	return groups
end

local JointOrder = {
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

local function BuildPhantomPool(folder: Folder, templateFolder: Instance?): { PhantomSlot }
	local slots: { PhantomSlot } = {}
	local charTemplate = ModelTemplates.FindCharacter("WhiteR15-People")
	local beamTextureRaw = if templateFolder then templateFolder:GetAttribute("BeamTexture") else nil
	local beamTexture = if typeof(beamTextureRaw) == "string" then beamTextureRaw else ""
	local sparkTexture = "rbxassetid://123934621416416"

	for i = 1, MaxPhantoms do
		local model: Model
		if charTemplate then
			model = charTemplate:Clone()
			model.Name = string.format("R15SoulPhantom_%02d", i)
		else
			model = Instance.new("Model")
			model.Name = string.format("R15SoulFallback_%02d", i)
			local hrpFallback = Instance.new("Part")
			hrpFallback.Name = "HumanoidRootPart"
			hrpFallback.Size = Vector3.new(2, 2, 1)
			hrpFallback.Transparency = 1
			hrpFallback.Parent = model
			local torsoFallback = Instance.new("Part")
			torsoFallback.Name = "UpperTorso"
			torsoFallback.Size = Vector3.new(2, 1.6, 1)
			torsoFallback.Parent = model
			model.PrimaryPart = hrpFallback
		end

		-- 提取 Motor6D 关系以供纯 CFrame FK 驱动
		local jointMap: { [string]: RigJoint } = {}
		for _, desc in model:GetDescendants() do
			if desc:IsA("Motor6D") and desc.Part0 and desc.Part1 then
				jointMap[desc.Name] = {
					name = desc.Name,
					parentPart = desc.Part0,
					childPart = desc.Part1,
					c0 = desc.C0,
					c1 = desc.C1,
				}
			end
		end

		local hrpInst = model:FindFirstChild("HumanoidRootPart")
		local torsoInst = model:FindFirstChild("UpperTorso")
		local headInst = model:FindFirstChild("Head")
		local faceInst = model:FindFirstChild("FaceShell")
		local hrp = (if hrpInst and hrpInst:IsA("BasePart") then hrpInst else model.PrimaryPart) :: BasePart
		local upperTorso = (if torsoInst and torsoInst:IsA("BasePart") then torsoInst else hrp) :: BasePart
		local head = if headInst and headInst:IsA("BasePart") then headInst else nil
		local faceShell = if faceInst and faceInst:IsA("BasePart") then faceInst else nil

		local faceOffset = CFrame.new(0, 0, -0.52)
		if head and faceShell then
			faceOffset = head.CFrame:ToObjectSpace(faceShell.CFrame)
		end

		-- 清理所有物理/脚本/UI 实例，保留纯净 R15 几何与 FaceDecal
		for _, desc in model:GetDescendants() do
			if desc:IsA("Motor6D") or desc:IsA("Weld") or desc:IsA("WeldConstraint")
				or desc:IsA("Constraint") or desc:IsA("Humanoid") or desc:IsA("BaseScript")
				or desc:IsA("SurfaceGui") or desc:IsA("BillboardGui") or desc:IsA("Animator")
			then
				desc:Destroy()
			end
		end

		local parts: { RigPartInfo } = {}
		local faceDecal: Decal? = nil
		for _, desc in model:GetDescendants() do
			if desc:IsA("BasePart") then
				desc.Anchored = true
				desc.CanCollide = false
				desc.CanTouch = false
				desc.CanQuery = false
				desc.CastShadow = false
				desc.Massless = true
				if desc.Name == "HumanoidRootPart" or desc.Name == "FaceShell" then
					desc.Transparency = 1
					if desc.Name == "FaceShell" then
						local decalInst = desc:FindFirstChild("FaceDecal")
						if decalInst and decalInst:IsA("Decal") then
							decalInst.Texture = PanicFaceTexture
							decalInst.Transparency = 1
							faceDecal = decalInst
						end
					end
				else
					-- 使用 SmoothPlastic 半透明配合外圈共享 Highlight，绝不用 Neon 糊掉脸部表情
					desc.Material = Enum.Material.SmoothPlastic
					desc.Color = Cyan
					desc.Transparency = 1
					table.insert(parts, { part = desc, baseSize = desc.Size })
				end
			end
		end

		local joints: { RigJoint } = {}
		for _, jointName in JointOrder do
			local j = jointMap[jointName]
			if j then
				table.insert(joints, j)
			end
		end

		-- 胸口内置柔和发光灵魂核 + 点光源 + 拖尾
		local soulCore = Instance.new("Part")
		soulCore.Name = "SoulCore"
		soulCore.Shape = Enum.PartType.Ball
		soulCore.Size = Vector3.one * 0.72
		soulCore.Material = Enum.Material.Neon
		soulCore.Color = Color3.new(1, 1, 1)
		soulCore.Transparency = 1
		soulCore.Anchored = true
		soulCore.CanCollide = false
		soulCore.CanTouch = false
		soulCore.CanQuery = false
		soulCore.CastShadow = false
		soulCore.Massless = true
		soulCore.Parent = model

		local topAtt = Instance.new("Attachment")
		topAtt.Name = "TopAttach"
		topAtt.Position = Vector3.new(0, 0.75, 0)
		topAtt.Parent = upperTorso

		local botAtt = Instance.new("Attachment")
		botAtt.Name = "BotAttach"
		botAtt.Position = Vector3.new(0, -0.75, 0)
		botAtt.Parent = upperTorso

		local soulAttach = Instance.new("Attachment")
		soulAttach.Name = "SoulAttach"
		soulAttach.Position = Vector3.new(0, -0.25, 0)
		soulAttach.Parent = upperTorso

		local trail = Instance.new("Trail")
		trail.Name = "SoulTrail"
		trail.Attachment0 = topAtt
		trail.Attachment1 = botAtt
		trail.Lifetime = 0.34
		trail.MinLength = 0.08
		trail.LightEmission = 1
		trail.LightInfluence = 0
		trail.FaceCamera = true
		trail.WidthScale = NumberSequence.new(0.85, 0.05)
		trail.Color = ColorSequence.new(Color3.new(1, 1, 1), Violet)
		trail.Transparency = NumberSequence.new({
			NumberSequenceKeypoint.new(0, 0.35),
			NumberSequenceKeypoint.new(0.65, 0.7),
			NumberSequenceKeypoint.new(1, 1),
		})
		trail.Enabled = false
		trail.Parent = upperTorso

		local spark = Instance.new("ParticleEmitter")
		spark.Name = "SoulSpark"
		spark.Texture = sparkTexture
		spark.Color = ColorSequence.new(Color3.new(1, 1, 1), Cyan)
		spark.Size = NumberSequence.new({
			NumberSequenceKeypoint.new(0, 0.24),
			NumberSequenceKeypoint.new(1, 0.02),
		})
		spark.Transparency = NumberSequence.new({
			NumberSequenceKeypoint.new(0, 0.15),
			NumberSequenceKeypoint.new(1, 1),
		})
		spark.LightEmission = 1
		spark.LightInfluence = 0
		spark.Rate = 0
		spark.Lifetime = NumberRange.new(0.28, 0.5)
		spark.Speed = NumberRange.new(2.0, 5.5)
		spark.SpreadAngle = Vector2.new(180, 180)
		spark.Parent = soulAttach

		local light = Instance.new("PointLight")
		light.Name = "SoulLight"
		light.Color = Cyan
		light.Range = 8
		light.Brightness = 0
		light.Shadows = false
		light.Enabled = false
		light.Parent = soulCore

		local bodyAnchorPart = MakePart(folder, string.format("SoulAnchor_%02d", i), Cyan)
		local bodyAttach = Instance.new("Attachment")
		bodyAttach.Name = "BodyAttach"
		bodyAttach.Parent = bodyAnchorPart

		local threadA = MakeSoulBeam(upperTorso, "SoulThreadA", bodyAttach, soulAttach, beamTexture, 0.14)
		local threadB = MakeSoulBeam(upperTorso, "SoulThreadB", bodyAttach, soulAttach, beamTexture, 0.09)

		-- 每具高潮 NPC 独立预热的液面聚能环（紧贴各自液面与水平躯干位置）
		local ringInst = if templateFolder then templateFolder:FindFirstChild("SoulRuneShockRing") else nil
		local bodyRing: BasePart
		local bodyRingBaseSize = Vector3.new(4.8, 0.45, 4.8)
		if ringInst and ringInst:IsA("BasePart") then
			bodyRing = ringInst:Clone()
			bodyRing.Name = string.format("SoulBodyRing_%02d", i)
			bodyRing.Transparency = 1
			bodyRing.Parent = folder
			bodyRingBaseSize = bodyRing.Size
		else
			bodyRing = MakePart(folder, string.format("SoulBodyRingFallback_%02d", i), Cyan, false)
			if bodyRing:IsA("Part") then
				bodyRing.Shape = Enum.PartType.Cylinder
			end
			bodyRing.Size = bodyRingBaseSize
		end

		model.Parent = folder
		local slot: PhantomSlot = {
			model = model,
			hrp = hrp,
			upperTorso = upperTorso,
			head = head,
			faceShell = faceShell,
			faceDecal = faceDecal,
			faceOffset = faceOffset,
			soulCore = soulCore,
			coreBaseSize = soulCore.Size,
			parts = parts,
			joints = joints,
			trail = trail,
			spark = spark,
			light = light,
			bodyAnchorPart = bodyAnchorPart,
			bodyAttach = bodyAttach,
			soulAttach = soulAttach,
			threadA = threadA,
			threadB = threadB,
			bodyRing = bodyRing,
			bodyRingBaseSize = bodyRingBaseSize,
			bodyRingSpin = 0,
			assignedId = nil,
			quality = 1,
			groupIndex = 1,
			phaseSeed = i * 1.71,
			snapFired = false,
			snapOrigin = Vector3.zero,
			implodeOrigin = Vector3.zero,
			implodeCaptured = false,
		}
		HidePhantomSlot(slot, folder)
		table.insert(slots, slot)
	end
	return slots
end

local function ApplySoulFK(slot: PhantomSlot, rootCFrame: CFrame, scale: number, poseFn: (jointName: string) -> Vector3): ()
	local worldMap: { [BasePart]: CFrame } = {
		[slot.hrp] = rootCFrame,
	}
	slot.hrp.CFrame = rootCFrame
	for _, info in slot.parts do
		info.part.Size = info.baseSize * scale
	end
	for _, joint in slot.joints do
		local parentCf = worldMap[joint.parentPart] or rootCFrame
		local euler = poseFn(joint.name)
		local c0Scaled = CFrame.new(joint.c0.Position * scale) * joint.c0.Rotation
		local c1Scaled = CFrame.new(joint.c1.Position * scale) * joint.c1.Rotation
		local rot = CFrame.fromEulerAnglesYXZ(euler.X, euler.Y, euler.Z)
		local childCf = parentCf * c0Scaled * rot * c1Scaled:Inverse()
		worldMap[joint.childPart] = childCf
		joint.childPart.CFrame = childCf
	end
	if slot.head and slot.faceShell then
		local scaledOffset = CFrame.new(slot.faceOffset.Position * scale) * slot.faceOffset.Rotation
		slot.faceShell.Size = Vector3.new(1.15 * scale, 1.15 * scale, 0.25 * scale)
		slot.faceShell.CFrame = slot.head.CFrame * scaledOffset
	end
	slot.soulCore.Size = slot.coreBaseSize * (scale * 0.92)
	slot.soulCore.CFrame = slot.upperTorso.CFrame
end

local function BuildBurstPool(folder: Folder, templateFolder: Instance?): { ActiveBurst }
	local pool: { ActiveBurst } = {}
	local templateInst = if templateFolder then templateFolder:FindFirstChild("BurstCore") else nil
	local templatePart = if templateInst and templateInst:IsA("BasePart") then templateInst else nil
	for i = 1, BurstPoolSize do
		local part: BasePart
		if templatePart then
			part = templatePart:Clone()
			part.Name = string.format("SoulBurstCore_%02d", i)
			part.Transparency = 1
			part.Parent = folder
		else
			part = MakePart(folder, string.format("SoulBurstFallback_%02d", i), Cyan, true)
		end
		local att = part:FindFirstChild("BurstAttach")
		local function FindEmitter(name: string): ParticleEmitter?
			if not att then return nil end
			local inst = att:FindFirstChild(name)
			return if inst and inst:IsA("ParticleEmitter") then inst else nil
		end
		local flash = FindEmitter("BurstFlash")
		local flipbook = FindEmitter("BurstFlipbook")
		local sparks = FindEmitter("BurstSparks")
		local darkSmoke = FindEmitter("BurstDarkSmoke")
		for _, em in { flash, flipbook, sparks, darkSmoke } do
			if em then em.Rate = 0 end
		end
		table.insert(pool, {
			part = part,
			flash = flash,
			flipbook = flipbook,
			sparks = sparks,
			darkSmoke = darkSmoke,
			endsAt = 0,
		})
	end
	return pool
end

local function BuildRingPool(folder: Folder, templateFolder: Instance?): ({ BasePart }, Vector3)
	local pool: { BasePart } = {}
	local templateInst = if templateFolder then templateFolder:FindFirstChild("SoulRuneShockRing") else nil
	local templatePart = if templateInst and templateInst:IsA("BasePart") then templateInst else nil
	local baseSize = if templatePart then templatePart.Size else Vector3.new(4.8, 0.45, 4.8)
	for i = 1, ShockRingPoolSize do
		local part: BasePart
		if templatePart then
			part = templatePart:Clone()
			part.Name = string.format("SoulShockRing_%02d", i)
			part.Transparency = 1
			part.Parent = folder
		else
			part = MakePart(folder, string.format("SoulShockRingFallback_%02d", i), Cyan, false)
			if part:IsA("Part") then
				part.Shape = Enum.PartType.Cylinder
			end
			part.Size = baseSize
		end
		table.insert(pool, part)
	end
	return pool, baseSize
end

local function GetSeaSurface(state: SeaState): (Vector3, Vector3)
	local size = state.sea.Size
	local offset = Vector3.zero
	if state.mesh then
		size *= state.mesh.Scale
		offset = state.mesh.Offset
	end
	return size, offset
end

local function ResetBubble(state: SeaState, info: BubbleInfo): ()
	local size = GetSeaSurface(state)
	local halfX = math.max(0, size.X / 2 - SurfaceMargin)
	local halfZ = math.max(0, size.Z / 2 - SurfaceMargin)
	info.age = 0
	info.riseDistance = 0
	info.duration = state.random:NextNumber(MinimumDuration, MaximumDuration)
	info.diameter = state.random:NextNumber(MinimumDiameter, MaximumDiameter)
	info.x = state.random:NextNumber(-halfX, halfX)
	info.z = state.random:NextNumber(-halfZ, halfZ)
end

local function UpdateBubble(state: SeaState, info: BubbleInfo, deltaTime: number, growthRate: number, riseRate: number, visible: boolean): ()
	info.age += deltaTime * growthRate
	info.riseDistance += deltaTime * riseRate
	if info.age >= info.duration then
		ResetBubble(state, info)
	end
	if not visible then
		info.part.Transparency = 1
		return
	end
	local progress = info.age / info.duration
	if progress >= PopTime then
		info.part.Transparency = 1
		return
	end
	local size, offset = GetSeaSurface(state)
	local growth = math.min(progress / BurstStart, 1)
	local diameter = info.diameter * (0.45 + 0.55 * math.sin(growth * math.pi / 2))
	local rise = -diameter * 0.32 + math.min(info.riseDistance, diameter * 0.38)
	info.part.Size = Vector3.new(diameter, diameter, diameter)
	info.part.CFrame = state.sea.CFrame * CFrame.new(offset + Vector3.new(info.x, size.Y / 2 + rise + SurfaceLift, info.z))
	local fadeIn = math.clamp(progress / 0.12, 0, 1)
	info.part.Transparency = 1 - (1 - BubbleTransparency) * fadeIn
end

local function RebuildBubbles(state: SeaState): ()
	state.bubbleFolder:ClearAllChildren()
	table.clear(state.bubbles)
	local count = state.baseBubbleCount
	if count <= 0 then return end
	local safeGrowth = math.max(state.baseGrowthSpeed, 0.001)
	for index = 1, count do
		local part = Instance.new("Part")
		part.Name = string.format("Bubble%02d", index)
		part.Shape = Enum.PartType.Ball
		part.Material = Enum.Material.Ice
		part.Color = BubbleColor
		part.Reflectance = 0.02
		part.Transparency = 1
		part.Anchored = true
		part.CanCollide = false
		part.CanTouch = false
		part.CanQuery = false
		part.CastShadow = false
		part.Parent = state.bubbleFolder
		local info: BubbleInfo = {
			part = part,
			age = 0,
			duration = 1,
			diameter = 1,
			x = 0,
			z = 0,
			riseDistance = 0,
		}
		ResetBubble(state, info)
		info.age = info.duration * (index - 1) / count
		info.riseDistance = info.age / safeGrowth * state.baseRiseSpeed
		UpdateBubble(state, info, 0, state.baseGrowthSpeed, state.baseRiseSpeed, state.boilingEnabled)
		table.insert(state.bubbles, info)
	end
end

local function CreateSeaState(folder: Folder, sea: BasePart): SeaState
	local mesh = sea:FindFirstChildWhichIsA("SpecialMesh")
	local textureNode = sea:FindFirstChild("Texture")
	local texture = if textureNode and textureNode:IsA("Texture") then textureNode else nil
	local portalNode = sea:FindFirstChild("Portal")
	local portal = if portalNode and portalNode:IsA("Texture") then portalNode else nil
	local initialPortalRotation = if portal then ((portal :: any).Rotation :: number? or 0) else 0
	local steamNode = sea:FindFirstChild("Steam")
	local steam = if steamNode and steamNode:IsA("ParticleEmitter") then steamNode else nil
	local settings = sea:FindFirstChild("Settings")
	local speedNode = if settings then settings:FindFirstChild("Speed") else nil
	local speedValue = if speedNode and speedNode:IsA("NumberValue") then speedNode else nil
	local waterNode = if settings then settings:FindFirstChild("WaterTransparency") else nil
	local waterValue = if waterNode and waterNode:IsA("NumberValue") then waterNode else nil

	local bubbleFolder = Instance.new("Folder")
	bubbleFolder.Name = "BoilingSphereModels"
	bubbleFolder.Parent = folder

	local state: SeaState = {
		sea = sea,
		mesh = mesh,
		texture = texture,
		portal = portal,
		steam = steam,
		bubbleFolder = bubbleFolder,
		bubbles = {},
		random = Random.new(),
		connections = {},
		baseSpeed = if speedValue then math.max(speedValue.Value, 0) else DefaultSeaSpeed,
		waterTransparency = if waterValue then math.clamp(waterValue.Value, 0, 1) else 0,
		baseBubbleCount = math.floor(ReadNumberAttribute(sea, "BoilingBubbleCount", DefaultBubbleCount, 0, MaximumBubbleCount)),
		baseGrowthSpeed = ReadNumberAttribute(sea, "BoilingGrowthSpeed", DefaultGrowthSpeed, 0.1, 10),
		baseRiseSpeed = ReadNumberAttribute(sea, "BoilingRiseSpeed", DefaultRiseSpeed, 0, 10),
		boilingEnabled = sea:GetAttribute("BoilingEnabled") ~= false,
		baseSteamRate = if steam then steam.Rate else 0,
		baseSteamSpeed = if steam then steam.Speed else NumberRange.new(0),
		initialOffsetU = if texture then texture.OffsetStudsU else 0,
		initialOffsetV = if texture then texture.OffsetStudsV else 0,
		initialTextureTransparency = if texture then texture.Transparency else 0,
		initialPortalTransparency = if portal then portal.Transparency else PortalIdleTransparency,
		initialPortalRotation = initialPortalRotation,
		portalTransparency = PortalIdleTransparency,
		portalRotation = initialPortalRotation,
		seaElapsed = 0,
	}

	if texture then
		texture.Transparency = state.waterTransparency
	end
	if portal then
		portal.Transparency = PortalIdleTransparency
	end

	local function SyncAttributes(): ()
		local nextCount = math.floor(ReadNumberAttribute(sea, "BoilingBubbleCount", DefaultBubbleCount, 0, MaximumBubbleCount))
		state.baseGrowthSpeed = ReadNumberAttribute(sea, "BoilingGrowthSpeed", DefaultGrowthSpeed, 0.1, 10)
		state.baseRiseSpeed = ReadNumberAttribute(sea, "BoilingRiseSpeed", DefaultRiseSpeed, 0, 10)
		local nextEnabled = sea:GetAttribute("BoilingEnabled") ~= false
		local countChanged = nextCount ~= state.baseBubbleCount
		local enableChanged = nextEnabled ~= state.boilingEnabled
		state.baseBubbleCount = nextCount
		state.boilingEnabled = nextEnabled
		if countChanged or (enableChanged and state.boilingEnabled) then
			RebuildBubbles(state)
		end
		if state.steam then
			state.steam.Enabled = state.boilingEnabled
			if not state.boilingEnabled and enableChanged then
				state.steam:Clear()
			end
		end
		if not state.boilingEnabled then
			for _, info in state.bubbles do
				info.part.Transparency = 1
			end
		end
	end

	table.insert(state.connections, sea.AttributeChanged:Connect(SyncAttributes))
	if speedValue then
		table.insert(state.connections, speedValue.Changed:Connect(function(value: number)
			state.baseSpeed = math.max(value, 0)
		end))
	end
	if waterValue then
		table.insert(state.connections, waterValue.Changed:Connect(function(value: number)
			state.waterTransparency = math.clamp(value, 0, 1)
			if state.texture then
				state.texture.Transparency = state.waterTransparency
			end
		end))
	end

	RebuildBubbles(state)
	if state.steam then
		state.steam.Enabled = state.boilingEnabled
		if not state.boilingEnabled then
			state.steam:Clear()
		end
	end

	return state
end

function View.new(mouth: Attachment, shelfSign: BasePart, sea: BasePart?): View
	local folder = Instance.new("Folder")
	folder.Name = "SoulAltarPresentation"
	folder.Parent = workspace

	local lightRoot = MakePart(folder, "FurnaceLight", Cyan)
	local light = Instance.new("PointLight")
	light.Color = Violet
	light.Range = 12
	light.Brightness = 0
	light.Enabled = false
	light.Parent = lightRoot

	local burstLightRoot = MakePart(folder, "BurstLightRoot", Cyan)
	local burstLight = Instance.new("PointLight")
	burstLight.Color = Cyan
	burstLight.Range = 20
	burstLight.Brightness = 0
	burstLight.Shadows = false
	burstLight.Enabled = false
	burstLight.Parent = burstLightRoot

	local templateFolder = ModelTemplates.FindEffectInstance("SoulBoilVfx")

	-- 锅口低空暗部衬底烟雾（防止 Bloom 过曝，衬托亮色灵魂）
	local darkSmokeRoot = MakePart(folder, "CauldronDarkSmokeRoot", Color3.fromRGB(20, 12, 30))
	darkSmokeRoot.Size = Vector3.new(6.5, 0.2, 6.5)
	local darkSmokeEmitter = Instance.new("ParticleEmitter")
	darkSmokeEmitter.Name = "CauldronDarkSmoke"
	darkSmokeEmitter.Texture = DarkSmokeTexture
	darkSmokeEmitter.FlipbookLayout = Enum.ParticleFlipbookLayout.Grid4x4
	darkSmokeEmitter.FlipbookMode = Enum.ParticleFlipbookMode.OneShot
	darkSmokeEmitter.Color = ColorSequence.new(Color3.fromRGB(24, 12, 36), Color3.fromRGB(10, 6, 18))
	darkSmokeEmitter.Size = NumberSequence.new({
		NumberSequenceKeypoint.new(0, 1.8),
		NumberSequenceKeypoint.new(0.55, 4.4),
		NumberSequenceKeypoint.new(1, 5.8),
	})
	darkSmokeEmitter.Transparency = NumberSequence.new({
		NumberSequenceKeypoint.new(0, 0.72),
		NumberSequenceKeypoint.new(0.45, 0.48),
		NumberSequenceKeypoint.new(1, 1),
	})
	darkSmokeEmitter.LightEmission = 0
	darkSmokeEmitter.LightInfluence = 0.2
	darkSmokeEmitter.Rate = 0
	darkSmokeEmitter.Lifetime = NumberRange.new(0.85, 1.35)
	darkSmokeEmitter.Speed = NumberRange.new(1.8, 3.6)
	darkSmokeEmitter.SpreadAngle = Vector2.new(35, 35)
	darkSmokeEmitter.EmissionDirection = Enum.NormalId.Top
	darkSmokeEmitter.Rotation = NumberRange.new(0, 360)
	darkSmokeEmitter.ZOffset = -0.4
	darkSmokeEmitter.Parent = darkSmokeRoot

	local soulGroups = BuildSoulGroups(folder)
	local phantomSlots = BuildPhantomPool(folder, templateFolder)
	local freeRings, ringBaseSize = BuildRingPool(folder, templateFolder)
	local freeBursts = BuildBurstPool(folder, templateFolder)
	local seaState = if sea then CreateSeaState(folder, sea) else nil

	return setmetatable({
		folder = folder,
		mouth = mouth,
		shelfSign = shelfSign,
		light = light,
		lightRoot = lightRoot,
		burstLightRoot = burstLightRoot,
		burstLight = burstLight,
		burstLightStarted = -math.huge,
		burstLightColor = Cyan,
		darkSmokeRoot = darkSmokeRoot,
		darkSmokeEmitter = darkSmokeEmitter,
		soulGroups = soulGroups,
		phantomSlots = phantomSlots,
		phantomMap = {},
		extractFired = {},
		freeRings = freeRings,
		ringBaseSize = ringBaseSize,
		activeRings = {},
		freeBursts = freeBursts,
		activeBursts = {},
		seaState = seaState,
		freeTrails = {},
		freeImpacts = {},
		freeSplashDrops = {},
		freeRipples = {},
		flights = {},
		impacts = {},
		splashDrops = {},
		ripples = {},
		splashRandom = Random.new(),
		intakes = {},
		lastIntake = -math.huge,
		pulseStarted = -math.huge,
		outputStarted = -math.huge,
		lastNow = nil,
		recentBodies = {},
		completed = {},
		active = false,
		onArrive = nil,
		onCue = nil,
	}, View)
end

function View.SetArrivalCallback(self: View, callback: ((shelfKey: string, count: number, now: number) -> ())?): ()
	self.onArrive = callback
end

function View.SetCueCallback(self: View, callback: CueCallback?): ()
	self.onCue = callback
end

function View.ScheduleIntake(self: View, id: string, ends: number): ()
	if ends <= self.lastIntake then return end
	local bodies = self.intakes[ends]
	if not bodies then
		bodies = {}
		self.intakes[ends] = bodies
	end
	bodies[id] = true
end

local function ConsumeIntakes(self: View, items: { [string]: Types.ItemView }, now: number): boolean
	local pulse = false
	for ends, bodies in self.intakes do
		if now < ends then continue end
		self.intakes[ends] = nil
		if now - ends > PulseSeconds then continue end
		for id in bodies do
			local item = items[id]
			if item and item.location == "Altar" then
				self.lastIntake = math.max(self.lastIntake, ends)
				pulse = true
				break
			end
		end
	end
	if pulse then self.pulseStarted = now end
	return pulse
end

local function ComputeFurnaceState(self: View, earliest: number?, now: number): (number, number, number, number)
	local pulseAge = now - self.pulseStarted
	local pulse = math.clamp(1 - pulseAge / PulseSeconds, 0, 1)
	local flare = math.clamp(1 - (now - self.outputStarted) / PulseSeconds, 0, 1)
	local conversion = math.max(Config.Processing.Altar.ConversionSeconds, 0.001)
	local extractLead = Physics.AltarToss.ExtractLeadSeconds or 2.4
	local remaining = if earliest then math.max(earliest - now, 0) else conversion
	local elapsed = math.clamp(conversion - remaining, 0, conversion)
	local climax = math.clamp((extractLead - remaining) / math.max(extractLead, 0.001), 0, 1)
	local gathering = climax ^ 1.35
	local activeRatio = if earliest then 0.45 + 0.32 * (elapsed / conversion) + 0.65 * gathering else 0
	local intensity = math.clamp(activeRatio + pulse * 0.45 + flare * 0.65, 0, 1.85)
	return pulse, flare, gathering, intensity
end

local function GetLiquidSurfaceY(self: View, fallbackY: number): number
	if self.seaState and self.seaState.sea:IsDescendantOf(workspace) then
		local size, offset = GetSeaSurface(self.seaState)
		return (self.seaState.sea.CFrame * CFrame.new(offset + Vector3.new(0, size.Y * 0.5 + SurfaceLift, 0))).Position.Y
	end
	return fallbackY
end

local function DrawFurnace(self: View, earliest: number?, pulse: number, flare: number, gathering: number, _dt: number, now: number, peakQuality: number): ()
	if not earliest and pulse == 0 and flare == 0 then
		if self.active then
			self.active = false
			self.light.Enabled = false
			self.darkSmokeEmitter.Rate = 0
		end
		return
	end
	self.active = true
	local palette = ResolveQualityPalette(peakQuality)
	local mouthPos = self.mouth.WorldPosition
	local surfaceY = GetLiquidSurfaceY(self, mouthPos.Y)
	local visibility = if earliest then 0.85 - gathering * 0.1 else pulse
	self.lightRoot.CFrame = CFrame.new(mouthPos + Vector3.yAxis * 1.2)
	self.light.Enabled = true
	self.light.Color = palette.primary:Lerp(palette.secondary, 0.5 + 0.5 * math.sin(now * 8))
	self.light.Brightness = 0.55 * visibility + gathering * 1.15 + pulse * 1.2 + flare * 2.0

	-- 锅口低空暗部衬底烟雾（贴合真实液面高度，防止 Bloom 过曝）
	local smokeWeight = math.max(gathering, flare * 0.8)
	self.darkSmokeRoot.Position = Vector3.new(mouthPos.X, surfaceY + 0.15, mouthPos.Z)
	self.darkSmokeEmitter.Rate = if smokeWeight > 0.05 then (4 + smokeWeight * 9) else (if earliest then 2 else 0)
end

local function StepSea(self: View, dt: number, intensity: number, brewing: boolean): ()
	local state = self.seaState
	if not state or not state.sea:IsDescendantOf(workspace) then return end

	state.seaElapsed += dt * state.baseSpeed * (0.55 + intensity * 1.15)
	if state.texture then
		local amp = SeaAmplitude * (0.75 + math.min(intensity, 1.8) * 0.42)
		state.texture.OffsetStudsU = math.sin(state.seaElapsed) * amp
		state.texture.OffsetStudsV = math.cos(state.seaElapsed * 0.7) * amp
	end

	if state.portal then
		local portal: any = state.portal
		local targetTransparency = if brewing then PortalActiveTransparency else PortalIdleTransparency
		local fadeStep = (PortalIdleTransparency - PortalActiveTransparency) / PortalFadeSeconds * dt
		if state.portalTransparency > targetTransparency then
			state.portalTransparency = math.max(targetTransparency, state.portalTransparency - fadeStep)
		elseif state.portalTransparency < targetTransparency then
			state.portalTransparency = math.min(targetTransparency, state.portalTransparency + fadeStep)
		end
		state.portal.Transparency = state.portalTransparency
		if brewing or state.portalTransparency < PortalIdleTransparency - 1e-4 then
			state.portalRotation = (state.portalRotation + dt * PortalRotationSpeed * (1 + intensity * 1.2)) % 360
			portal.Rotation = state.portalRotation
		end
	end

	if state.steam then
		state.steam.Enabled = state.boilingEnabled
		if state.boilingEnabled then
			local rateScale = 0.45 + intensity * 1.25
			local speedScale = 0.7 + intensity * 0.70
			state.steam.Rate = state.baseSteamRate * rateScale
			state.steam.Speed = NumberRange.new(state.baseSteamSpeed.Min * speedScale, state.baseSteamSpeed.Max * speedScale)
		end
	end

	if not state.boilingEnabled then
		for _, info in state.bubbles do
			info.part.Transparency = 1
		end
		return
	end

	local total = #state.bubbles
	local activeCount = math.clamp(math.floor(state.baseBubbleCount * (0.45 + math.min(intensity, 1.2) * 0.55) + 0.5), 0, total)
	local growthRate = state.baseGrowthSpeed * (0.55 + intensity * 1.1)
	local riseRate = state.baseRiseSpeed * (0.55 + intensity * 1.1)
	for index, info in state.bubbles do
		UpdateBubble(state, info, dt, growthRate, riseRate, index <= activeCount)
	end
end

local function AcquirePhantomSlot(self: View, id: string, quality: number): PhantomSlot?
	local groupIndex = QualityGroupIndex(quality)
	local existing = self.phantomMap[id]
	if existing then
		existing.quality = quality
		if existing.groupIndex ~= groupIndex then
			existing.groupIndex = groupIndex
			existing.model.Parent = self.soulGroups[groupIndex]
		end
		return existing
	end
	for _, slot in self.phantomSlots do
		if slot.assignedId == nil then
			slot.assignedId = id
			slot.quality = quality
			slot.groupIndex = groupIndex
			slot.snapFired = false
			slot.implodeCaptured = false
			slot.model.Parent = self.soulGroups[groupIndex]
			self.phantomMap[id] = slot
			return slot
		end
	end
	return nil
end

local function ReleasePhantomSlot(self: View, id: string): ()
	local slot = self.phantomMap[id]
	if slot then
		HidePhantomSlot(slot, self.folder)
		self.phantomMap[id] = nil
	end
end

local function HidePhantomBody(slot: PhantomSlot): ()
	for _, info in slot.parts do
		info.part.Transparency = 1
	end
	if slot.faceDecal then slot.faceDecal.Transparency = 1 end
	slot.soulCore.Transparency = 1
	if slot.trail then slot.trail.Enabled = false end
	if slot.light then slot.light.Enabled = false; slot.light.Brightness = 0 end
	slot.threadA.Enabled = false
	slot.threadB.Enabled = false
end

local function StepPhantoms(self: View, items: { [string]: Types.ItemView }, now: number, dt: number, resolveBodyPos: BodyPositionResolver?): number
	local cfg = Physics.AltarToss
	local extractLead = cfg.ExtractLeadSeconds or 2.4
	local pullLead = cfg.SoulPullLeadSeconds or 1.65
	local snapLead = cfg.ThreadSnapLeadSeconds or 0.85
	local implodeLead = cfg.ImplodeLeadSeconds or 0.35
	local conversion = math.max(Config.Processing.Altar.ConversionSeconds, 0.001)
	local mouthPos = self.mouth.WorldPosition
	local surfaceY = GetLiquidSurfaceY(self, mouthPos.Y)
	local convergencePos = mouthPos + Vector3.yAxis * ConvergenceHeight
	local activeIds: { [string]: boolean } = {}
	local peakQuality = 1

	for id, item in items do
		if item.kind ~= "Body" or item.location ~= "Altar" then
			self.extractFired[id] = nil
			continue
		end
		local toss = item.altarToss
		local ends = item.convertEnds
		if toss and now >= toss.landEnds then
			ends = toss.landEnds + conversion
		end
		if not ends then continue end
		local remaining = ends - now
		local quality = item.quality or 1
		if remaining <= extractLead and quality > peakQuality then
			peakQuality = quality
		end
		-- 高潮前（remaining > extractLead）：释放槽位与聚能环
		if remaining > extractLead or remaining < -0.25 then
			if remaining > extractLead then
				self.extractFired[id] = nil
			end
			continue
		end

		activeIds[id] = true
		local slot = AcquirePhantomSlot(self, id, quality)
		if not slot then continue end
		local palette = ResolveQualityPalette(quality)
		local bodyPos = (if resolveBodyPos then resolveBodyPos(id) else nil)
			or Vector3.new(mouthPos.X + math.cos(slot.phaseSeed) * 1.4, surfaceY, mouthPos.Z + math.sin(slot.phaseSeed) * 1.4)

		-- 更新贴合当前 NPC 自身液面位置的聚能环
		local ringPos = Vector3.new(bodyPos.X, surfaceY + 0.08, bodyPos.Z)
		if remaining > pullLead then
			local u = math.clamp((extractLead - remaining) / math.max(extractLead - pullLead, 0.001), 0, 1)
			local s = 0.85 * palette.scale
			slot.bodyRingSpin += dt * (2.2 + u * 2.4)
			slot.bodyRing.Size = Vector3.new(slot.bodyRingBaseSize.X * s, slot.bodyRingBaseSize.Y * 0.75, slot.bodyRingBaseSize.Z * s)
			slot.bodyRing.CFrame = CFrame.new(ringPos) * CFrame.Angles(0, slot.bodyRingSpin, 0)
			slot.bodyRing.Color = palette.secondary:Lerp(palette.primary, u * 0.5)
			slot.bodyRing.Transparency = 0.85 - u * 0.43
			-- 第 1 拍：R15 灵魂分身保持隐藏，仅亮起当前 NPC 的液面聚能环
			HidePhantomBody(slot)
			continue
		elseif remaining > snapLead then
			local u = math.clamp((pullLead - remaining) / math.max(pullLead - snapLead, 0.001), 0, 1)
			local s = (0.85 - u * 0.23) * palette.scale
			slot.bodyRingSpin += dt * (4.6 + u * 3.8)
			slot.bodyRing.Size = Vector3.new(slot.bodyRingBaseSize.X * s, slot.bodyRingBaseSize.Y * 0.85, slot.bodyRingBaseSize.Z * s)
			slot.bodyRing.CFrame = CFrame.new(ringPos) * CFrame.Angles(0, slot.bodyRingSpin, 0)
			slot.bodyRing.Color = palette.secondary:Lerp(palette.primary, 0.5 + u * 0.4)
			slot.bodyRing.Transparency = 0.42 - u * 0.22
		elseif remaining > implodeLead then
			local u = math.clamp((snapLead - remaining) / math.max(snapLead - implodeLead, 0.001), 0, 1)
			local s = (0.62 + u * 0.66) * palette.scale
			slot.bodyRingSpin += dt * 5.2
			slot.bodyRing.Size = Vector3.new(slot.bodyRingBaseSize.X * s, slot.bodyRingBaseSize.Y * (0.85 - u * 0.45), slot.bodyRingBaseSize.Z * s)
			slot.bodyRing.CFrame = CFrame.new(ringPos) * CFrame.Angles(0, slot.bodyRingSpin, 0)
			slot.bodyRing.Color = palette.primary:Lerp(palette.core, u * 0.3)
			slot.bodyRing.Transparency = 0.20 + u * 0.80
		else
			slot.bodyRing.Transparency = 1
		end

		if not self.extractFired[id] then
			self.extractFired[id] = true
			if slot.spark then
				slot.spark.Color = ColorSequence.new(palette.core, palette.primary)
				slot.spark:Emit(10)
			end
			if self.onCue then
				self.onCue("Extract", mouthPos, quality)
			end
		end

		for _, info in slot.parts do
			info.part.Color = palette.primary:Lerp(palette.core, 0.32)
		end
		slot.soulCore.Color = palette.core
		if slot.trail then
			slot.trail.Color = ColorSequence.new(palette.core, palette.secondary)
		end
		if slot.light then
			slot.light.Enabled = true
			slot.light.Color = palette.primary
		end

		local cam = workspace.CurrentCamera
		local facePos = if cam then cam.CFrame.Position else (mouthPos + Vector3.new(0, 4, 14))

		if remaining > snapLead then
			-- 第 2 拍：从锅内液面下白膜胸口破水钻出并拉锯撕扯（约 0.2 -> 2.1 studs）
			local dur = math.max(pullLead - snapLead, 0.001)
			local u = math.clamp((pullLead - remaining) / dur, 0, 1)
			local tug = u + 0.08 * math.sin(u * math.pi * 6) * (1 - u * 0.25)
			local swayX = math.sin(now * 16 + slot.phaseSeed) * 0.20 * (0.4 + u)
			local swayZ = math.cos(now * 14 + slot.phaseSeed * 1.3) * 0.14 * (0.4 + u)
			local soulPos = bodyPos + Vector3.new(swayX, 0.2 + tug * 1.9, swayZ)

			local lookFlat = Vector3.new(facePos.X, soulPos.Y, facePos.Z)
			local baseCf = if (lookFlat - soulPos).Magnitude > 0.05 then CFrame.lookAt(soulPos, lookFlat) else CFrame.new(soulPos)
			local tiltX = 0.28 + math.sin(now * 20 + slot.phaseSeed) * 0.12
			local tiltZ = math.cos(now * 18 + slot.phaseSeed) * 0.18
			local rootCf = baseCf * CFrame.Angles(tiltX, 0, tiltZ)

			local bodyScale = (0.94 + u * 0.08) * palette.scale
			local flail = math.sin(now * 22 + slot.phaseSeed)
			local flailAlt = math.cos(now * 19 + slot.phaseSeed)
			ApplySoulFK(slot, rootCf, bodyScale, function(jointName: string): Vector3
				if jointName == "LeftShoulder" then
					return Vector3.new(-1.35 + flail * 0.55, 0, -0.55 - flailAlt * 0.35)
				elseif jointName == "RightShoulder" then
					return Vector3.new(-1.35 - flail * 0.55, 0, 0.55 + flailAlt * 0.35)
				elseif jointName == "LeftHip" then
					return Vector3.new(0.45 + flailAlt * 0.55, 0, -0.18)
				elseif jointName == "RightHip" then
					return Vector3.new(0.45 - flailAlt * 0.55, 0, 0.18)
				elseif jointName == "Neck" then
					return Vector3.new(-0.22 + flail * 0.18, flailAlt * 0.35, 0)
				elseif jointName == "Waist" then
					return Vector3.new(-0.20, flail * 0.12, flailAlt * 0.12)
				end
				return Vector3.zero
			end)

			local partTrans = math.clamp(0.56 - u * 0.18, 0.36, 0.62)
			for _, info in slot.parts do info.part.Transparency = partTrans end
			if slot.faceDecal then slot.faceDecal.Transparency = 0.06 end
			slot.soulCore.Transparency = 0.18
			if slot.trail then slot.trail.Enabled = false end
			if slot.light then slot.light.Brightness = 0.75 + u * 0.85 end

			-- 纤细高张力灵魂丝
			slot.bodyAnchorPart.Position = bodyPos
			local strain = math.sin(now * 34 + slot.phaseSeed) * (0.35 + u * 0.65)
			local seq = ColorSequence.new(palette.core, palette.primary:Lerp(palette.secondary, u))
			slot.threadA.Enabled = true
			slot.threadB.Enabled = true
			slot.threadA.Color = seq
			slot.threadB.Color = seq
			slot.threadA.CurveSize0 = 0.28 + strain
			slot.threadA.CurveSize1 = -0.25 - strain * 0.75
			slot.threadB.CurveSize0 = -0.32 - strain * 0.8
			slot.threadB.CurveSize1 = 0.26 + strain * 0.7
			slot.threadA.Width0 = 0.14 * (1 - u * 0.3)
			slot.threadB.Width0 = 0.09 * (1 - u * 0.35)
			slot.snapOrigin = soulPos
			slot.implodeCaptured = false
		elseif remaining > implodeLead then
			-- 第 3 拍：顿挫绷断 → 弹弓蹿高滞空大字型打转（让玩家看清本人惊恐脸）
			local elapsed = snapLead - remaining
			if elapsed >= SnapHoldSeconds and not slot.snapFired then
				slot.snapFired = true
				slot.snapOrigin = slot.hrp.Position
				if slot.spark then
					slot.spark.Color = ColorSequence.new(palette.core, palette.secondary)
					slot.spark:Emit(16)
				end
				if self.onCue then
					self.onCue("ThreadBreak", mouthPos, quality)
				end
			end
			local popT = math.clamp((elapsed - SnapHoldSeconds) / math.max(snapLead - implodeLead - SnapHoldSeconds, 0.001), 0, 1)
			local popEase = if elapsed < SnapHoldSeconds then -0.12 else ComputeOutBack(popT)
			local soulPos = slot.snapOrigin + Vector3.new(math.sin(popT * math.pi * 2 + slot.phaseSeed) * 0.24, popEase * 1.45, math.cos(popT * math.pi * 2 + slot.phaseSeed) * 0.18)

			slot.threadA.Enabled = elapsed < SnapHoldSeconds
			slot.threadB.Enabled = elapsed < SnapHoldSeconds
			if slot.trail then slot.trail.Enabled = elapsed >= SnapHoldSeconds end

			local lookFlat = Vector3.new(facePos.X, soulPos.Y, facePos.Z)
			local baseCf = if (lookFlat - soulPos).Magnitude > 0.05 then CFrame.lookAt(soulPos, lookFlat) else CFrame.new(soulPos)
			local spinY = math.sin(popT * math.pi * 2) * 0.45
			local tiltZ = math.sin(now * 24 + slot.phaseSeed) * 0.32
			local rootCf = baseCf * CFrame.Angles(-0.18, spinY, tiltZ)

			local bodyScale = (1.02 + 0.08 * math.sin(popT * math.pi)) * palette.scale
			local wild = math.sin(now * 28 + slot.phaseSeed)
			local wildAlt = math.cos(now * 24 + slot.phaseSeed)
			ApplySoulFK(slot, rootCf, bodyScale, function(jointName: string): Vector3
				if jointName == "LeftShoulder" then
					return Vector3.new(-2.15 + wild * 0.45, 0, -0.95 - wildAlt * 0.3)
				elseif jointName == "RightShoulder" then
					return Vector3.new(-2.15 - wild * 0.45, 0, 0.95 + wildAlt * 0.3)
				elseif jointName == "LeftHip" then
					return Vector3.new(-0.35 + wildAlt * 0.65, 0, -0.55)
				elseif jointName == "RightHip" then
					return Vector3.new(-0.35 - wildAlt * 0.65, 0, 0.55)
				elseif jointName == "Neck" then
					return Vector3.new(-0.15 + wild * 0.2, wildAlt * 0.45, wild * 0.25)
				elseif jointName == "Waist" then
					return Vector3.new(-0.15, wild * 0.2, wildAlt * 0.2)
				end
				return Vector3.zero
			end)

			for _, info in slot.parts do info.part.Transparency = 0.36 end
			if slot.faceDecal then slot.faceDecal.Transparency = 0.04 end
			slot.soulCore.Transparency = 0.12
			if slot.light then slot.light.Brightness = 1.4 end
			slot.implodeOrigin = soulPos
			slot.implodeCaptured = false
		else
			-- 第 4 拍：先微膨胀蓄力（前 25%），再四次方加速螺旋拧缩至合流中心点
			if not slot.implodeCaptured then
				slot.implodeCaptured = true
				slot.implodeOrigin = slot.hrp.Position
			end
			slot.threadA.Enabled = false
			slot.threadB.Enabled = false
			if slot.trail then slot.trail.Enabled = true end

			local c = math.clamp((implodeLead - remaining) / math.max(implodeLead, 0.001), 0, 1)
			local bodyScale: number
			local soulPos: Vector3
			local swirlAngle = 0
			local curl = 0
			if c < 0.25 then
				local p = c / 0.25
				bodyScale = (1.02 + 0.16 * math.sin(p * math.pi * 0.5)) * palette.scale
				soulPos = slot.implodeOrigin + Vector3.yAxis * (p * 0.25)
				curl = p * 0.3
			else
				local s = (c - 0.25) / 0.75
				local accel = s * s * s
				swirlAngle = slot.phaseSeed + s * math.pi * 5.2
				local radius = (1 - accel) * 1.15
				local basePos = slot.implodeOrigin:Lerp(convergencePos, accel)
				soulPos = basePos + Vector3.new(math.cos(swirlAngle) * radius, 0, math.sin(swirlAngle) * radius)
				bodyScale = math.max(0.16, 1.18 * (1 - accel * 0.86)) * palette.scale
				curl = 0.3 + accel * 1.2
			end

			local rootCf = CFrame.new(soulPos) * CFrame.Angles(curl * 0.5, swirlAngle, math.sin(now * 32) * 0.35)
			ApplySoulFK(slot, rootCf, bodyScale, function(jointName: string): Vector3
				if jointName == "LeftShoulder" then
					return Vector3.new(-1.1 - curl * 0.4, 0, 0.45 * curl)
				elseif jointName == "RightShoulder" then
					return Vector3.new(-1.1 - curl * 0.4, 0, -0.45 * curl)
				elseif jointName == "LeftHip" or jointName == "RightHip" then
					return Vector3.new(-0.9 * curl, 0, 0)
				end
				return Vector3.zero
			end)

			for _, info in slot.parts do info.part.Transparency = math.clamp(0.36 + c * 0.42, 0.3, 0.85) end
			if slot.faceDecal then slot.faceDecal.Transparency = math.clamp(0.05 + c * 0.85, 0.05, 0.95) end
			slot.soulCore.Transparency = 0.02
			slot.soulCore.Size = slot.coreBaseSize * (0.9 + c * 0.9)
			if slot.light then slot.light.Brightness = 1.6 + c * 2.4 end
		end
	end

	for id in self.phantomMap do
		if not activeIds[id] then
			ReleasePhantomSlot(self, id)
		end
	end
	return peakQuality
end

local function TriggerShockRing(self: View, position: Vector3, color: Color3, startScale: number, endScale: number, delay: number, spinSpeed: number): ()
	local part = table.remove(self.freeRings)
	if not part then
		local oldest = table.remove(self.activeRings, 1)
		if oldest then
			part = oldest.part
		end
	end
	if not part then return end
	part.Color = color
	part.Transparency = 1
	table.insert(self.activeRings, {
		part = part,
		baseSize = self.ringBaseSize,
		started = os.clock(),
		duration = ShockRingDuration,
		startScale = startScale,
		endScale = endScale,
		spinSpeed = spinSpeed,
		delay = delay,
		position = position,
		yaw = self.splashRandom:NextNumber(0, math.pi * 2),
	})
end

local function StepShockRings(self: View): ()
	local now = os.clock()
	for i = #self.activeRings, 1, -1 do
		local ring = self.activeRings[i]
		local elapsed = now - ring.started - ring.delay
		if elapsed < 0 then
			ring.part.Transparency = 1
			continue
		end
		local t = math.clamp(elapsed / ring.duration, 0, 1)
		if t >= 1 then
			ring.part.Transparency = 1
			table.insert(self.freeRings, ring.part)
			table.remove(self.activeRings, i)
			continue
		end
		local expo = 1 - (1 - t) * (1 - t) * (1 - t)
		local s = ring.startScale + (ring.endScale - ring.startScale) * expo
		ring.part.Size = Vector3.new(ring.baseSize.X * s, ring.baseSize.Y * (1.2 - 0.55 * t), ring.baseSize.Z * s)
		ring.part.CFrame = CFrame.new(ring.position) * CFrame.Angles(0, ring.yaw + elapsed * ring.spinSpeed, 0)
		ring.part.Transparency = 0.08 + 0.92 * (t * t)
	end
end

local function TriggerBurst(self: View, position: Vector3, palette: QualityPalette): ()
	local now = os.clock()
	local burst = table.remove(self.freeBursts)
	if not burst then
		local oldest = table.remove(self.activeBursts, 1)
		if oldest then burst = oldest end
	end
	if not burst then return end
	burst.part.Position = position
	burst.endsAt = now + BurstRecycleSeconds
	if burst.flash then
		burst.flash.Color = ColorSequence.new(palette.core, palette.primary)
		burst.flash:Emit(1)
	end
	if burst.flipbook then
		burst.flipbook.Color = ColorSequence.new({
			ColorSequenceKeypoint.new(0, palette.core),
			ColorSequenceKeypoint.new(0.45, palette.primary),
			ColorSequenceKeypoint.new(1, palette.secondary),
		})
		burst.flipbook:Emit(3)
	end
	if burst.sparks then
		burst.sparks.Color = ColorSequence.new(palette.core, palette.secondary)
		burst.sparks:Emit(palette.sparkCount)
	end
	if burst.darkSmoke then
		burst.darkSmoke:Emit(6)
	end
	table.insert(self.activeBursts, burst)

	self.burstLightRoot.Position = position
	self.burstLightColor = palette.primary
	self.burstLightStarted = now
	self.burstLight.Color = palette.primary
	self.burstLight.Enabled = true
	self.burstLight.Brightness = 4.0 * palette.scale
end

local function StepBursts(self: View): ()
	local now = os.clock()
	for i = #self.activeBursts, 1, -1 do
		local burst = self.activeBursts[i]
		if now >= burst.endsAt then
			table.insert(self.freeBursts, burst)
			table.remove(self.activeBursts, i)
		end
	end
	local lightAge = now - self.burstLightStarted
	if lightAge >= 0 and lightAge < BurstLightDuration then
		local k = 1 - lightAge / BurstLightDuration
		self.burstLight.Brightness = 4.0 * (k * k)
	elseif self.burstLight.Enabled then
		self.burstLight.Enabled = false
		self.burstLight.Brightness = 0
	end
end

local function FindTarget(self: View, shelfKey: string, slots: Types.PotionShelfStock): (string?, Vector3)
	local stock = slots[shelfKey]
	if stock then return shelfKey, stock.pose.Position + Vector3.yAxis * 0.4 end
	return nil, self.shelfSign.Position + Vector3.yAxis * 0.55
end

local function AcquireTrail(self: View, palette: QualityPalette): ({ BasePart }, BasePart)
	local cached = table.remove(self.freeTrails)
	if cached then
		cached.headPart.Color = palette.core
		for index, part in cached.parts do
			part.Color = palette.primary:Lerp(palette.secondary, (index - 1) / TrailCount)
		end
		return cached.parts, cached.headPart
	end
	local parts = {}
	for index = 1, TrailCount do
		table.insert(parts, MakePart(self.folder, "PotionLightTrail", palette.primary:Lerp(palette.secondary, (index - 1) / TrailCount)))
	end
	local headPart = MakePart(self.folder, "PotionCometHead", palette.core, true)
	return parts, headPart
end

function View.PlayOutput(self: View, output: Types.AltarOutput, slots: Types.PotionShelfStock, now: number): number
	local freshCount = 0
	for _, id in output.bodyIds do
		if self.completed[id] then continue end
		freshCount += 1
		self.completed[id] = true
		ReleasePhantomSlot(self, id)
		self.extractFired[id] = nil
		table.insert(self.recentBodies, id)
		if #self.recentBodies > RecentBodyLimit then
			local oldest = table.remove(self.recentBodies, 1)
			if oldest then self.completed[oldest] = nil end
		end
	end
	if freshCount == 0 then return 0 end

	local targetId = FindTarget(self, output.shelfKey, slots)
	local convergencePos = self.mouth.WorldPosition + Vector3.yAxis * ConvergenceHeight
	local quality = output.quality or tonumber(output.shelfKey) or 1
	local palette = ResolveQualityPalette(quality)

	local burstScale = palette.scale * math.min(1.35, 1 + (freshCount - 1) * 0.08)
	TriggerBurst(self, convergencePos, {
		core = palette.core,
		primary = palette.primary,
		secondary = palette.secondary,
		scale = burstScale,
		rings = palette.rings,
		sparkCount = palette.sparkCount + math.min(14, (freshCount - 1) * 4),
	})
	TriggerShockRing(self, convergencePos, palette.primary, 0.35 * burstScale, 2.35 * burstScale, 0, 3.6)
	if palette.rings >= 2 then
		TriggerShockRing(self, convergencePos, palette.secondary, 0.25 * burstScale, 2.95 * burstScale, 0.08, -4.4)
	end
	if self.onCue then
		self.onCue("Burst", self.mouth.WorldPosition, quality)
	end

	local parts, headPart = AcquireTrail(self, palette)
	table.insert(self.flights, {
		shelfKey = output.shelfKey,
		targetId = targetId,
		count = freshCount,
		color = palette.primary,
		origin = convergencePos,
		head = convergencePos,
		started = now,
		headPart = headPart,
		parts = parts,
	})
	self.outputStarted = now
	return freshCount
end

local function TrailPoint(from: Vector3, to: Vector3, t: number): Vector3
	return from:Lerp(to, t) + Vector3.yAxis * (math.sin(t * math.pi) * 2.4)
end

local function FlashSlot(self: View, position: Vector3, now: number, color: Color3): ()
	local part = table.remove(self.freeImpacts) or MakePart(self.folder, "PotionArrivalFlash", color, true)
	part.Color = color
	part.Position = position
	table.insert(self.impacts, { part = part, started = now })
end

local function StepOutput(self: View, slots: Types.PotionShelfStock, now: number): ()
	for index = #self.flights, 1, -1 do
		local flight = self.flights[index]
		local targetId, target = FindTarget(self, flight.shelfKey, slots)
		if flight.targetId ~= targetId then
			flight.targetId = targetId
			flight.origin = flight.head
			flight.started = now
		end
		local t = math.clamp((now - flight.started) / FlightSeconds, 0, 1)
		flight.head = TrailPoint(flight.origin, target, t)
		if t >= 1 then
			FlashSlot(self, target, now, flight.color)
			flight.headPart.Transparency = 1
			for _, part in flight.parts do part.Transparency = 1 end
			table.insert(self.freeTrails, { parts = flight.parts, headPart = flight.headPart })
			table.remove(self.flights, index)
			if self.onArrive then
				self.onArrive(flight.shelfKey, flight.count, now)
			end
			continue
		end
		flight.headPart.Position = flight.head
		flight.headPart.Size = Vector3.one * (0.62 - 0.16 * t)
		flight.headPart.Transparency = 0.05
		for step, part in flight.parts do
			local head = math.max(0, t - (step - 1) * 0.038)
			local tail = math.max(0, t - step * 0.038)
			DrawLine(
				part,
				TrailPoint(flight.origin, target, tail),
				TrailPoint(flight.origin, target, head),
				math.max(0.06, 0.44 - step * 0.052),
				(step - 1) * 0.11
			)
		end
	end
	for index = #self.impacts, 1, -1 do
		local impact = self.impacts[index]
		local t = math.clamp((now - impact.started) / ImpactSeconds, 0, 1)
		impact.part.Size = Vector3.one * (0.45 + t * 1.9)
		impact.part.Transparency = 0.08 + 0.92 * t
		if t >= 1 then
			table.insert(self.freeImpacts, impact.part)
			table.remove(self.impacts, index)
		end
	end
end

local function AcquireSplashDrop(self: View): BasePart
	local cached = table.remove(self.freeSplashDrops)
	if cached then return cached end
	return MakePart(self.folder, "AltarSplashDrop", BubbleColor:Lerp(Cyan, 0.25), true)
end

local function AcquireRipple(self: View): BasePart
	local cached = table.remove(self.freeRipples)
	if cached then return cached end
	local part = MakePart(self.folder, "AltarSplashRipple", BubbleColor:Lerp(Violet, 0.35), false)
	if part:IsA("Part") then
		part.Shape = Enum.PartType.Cylinder
	end
	return part
end

function View.PlaySplash(self: View, position: Vector3, intensity: number?): ()
	local scale = math.clamp(intensity or 1, 0.4, 1.5)
	local surfaceY = position.Y
	if self.seaState and self.seaState.sea:IsDescendantOf(workspace) then
		local size, offset = GetSeaSurface(self.seaState)
		surfaceY = (self.seaState.sea.CFrame * CFrame.new(offset + Vector3.new(0, size.Y * 0.5 + SurfaceLift, 0))).Position.Y
	end
	local ripplePos = Vector3.new(position.X, surfaceY, position.Z)
	if #self.ripples >= 12 then
		local oldest = table.remove(self.ripples, 1)
		if oldest then
			oldest.part.Transparency = 1
			table.insert(self.freeRipples, oldest.part)
		end
	end
	local ripplePart = AcquireRipple(self)
	ripplePart.CFrame = CFrame.new(ripplePos) * CFrame.Angles(0, 0, math.pi * 0.5)
	ripplePart.Size = Vector3.new(0.06, 1.8 * scale, 1.8 * scale)
	ripplePart.Transparency = 0.15
	table.insert(self.ripples, {
		part = ripplePart,
		age = 0,
		duration = 0.56,
		startRadius = 0.9 * scale,
		endRadius = 3.6 * scale,
	})

	local rng = self.splashRandom
	local baseAngle = rng:NextNumber(0, math.pi * 2)
	local dropCount = 8
	for index = 1, dropCount do
		if #self.splashDrops >= 48 then
			local oldest = table.remove(self.splashDrops, 1)
			if oldest then
				oldest.part.Transparency = 1
				table.insert(self.freeSplashDrops, oldest.part)
			end
		end
		local angle = baseAngle + (index - 1) * (math.pi * 2 / dropCount) + rng:NextNumber(-0.35, 0.35)
		local radialSpeed = rng:NextNumber(3.0, 6.2) * scale
		local upSpeed = rng:NextNumber(6.8, 10.5) * scale
		local origin = ripplePos + Vector3.new(math.cos(angle) * 0.4, 0.1, math.sin(angle) * 0.4)
		local dropPart = AcquireSplashDrop(self)
		local dropSize = rng:NextNumber(0.28, 0.48) * scale
		dropPart.Size = Vector3.one * dropSize
		dropPart.Position = origin
		dropPart.Transparency = 0.15
		table.insert(self.splashDrops, {
			part = dropPart,
			origin = origin,
			velocity = Vector3.new(math.cos(angle) * radialSpeed, upSpeed, math.sin(angle) * radialSpeed),
			age = 0,
			duration = rng:NextNumber(0.42, 0.60),
			size = dropSize,
		})
	end
end

local function StepSplash(self: View, dt: number): ()
	for index = #self.ripples, 1, -1 do
		local ripple = self.ripples[index]
		ripple.age += dt
		local t = math.clamp(ripple.age / ripple.duration, 0, 1)
		if t >= 1 then
			ripple.part.Transparency = 1
			table.insert(self.freeRipples, ripple.part)
			table.remove(self.ripples, index)
			continue
		end
		local ease = 1 - (1 - t) * (1 - t)
		local diameter = (ripple.startRadius + (ripple.endRadius - ripple.startRadius) * ease) * 2
		ripple.part.Size = Vector3.new(0.06, diameter, diameter)
		ripple.part.Transparency = 0.15 + 0.85 * t
	end
	for index = #self.splashDrops, 1, -1 do
		local drop = self.splashDrops[index]
		drop.age += dt
		local t = math.clamp(drop.age / drop.duration, 0, 1)
		if t >= 1 then
			drop.part.Transparency = 1
			table.insert(self.freeSplashDrops, drop.part)
			table.remove(self.splashDrops, index)
			continue
		end
		local age = drop.age
		drop.part.Position = drop.origin + drop.velocity * age + Vector3.new(0, -14 * age * age, 0)
		drop.part.Size = Vector3.one * (drop.size * (1 - 0.45 * t))
		drop.part.Transparency = 0.15 + 0.85 * t
	end
end

function View.Step(
	self: View,
	items: { [string]: Types.ItemView },
	earliest: number?,
	slots: Types.PotionShelfStock,
	now: number,
	resolveBodyPos: BodyPositionResolver?,
	onCue: CueCallback?
): boolean
	if onCue then self.onCue = onCue end
	local dt = if self.lastNow then math.clamp(now - self.lastNow, 0, 0.1) else 1 / 60
	self.lastNow = now
	local pulse = ConsumeIntakes(self, items, now)
	local peakQuality = StepPhantoms(self, items, now, dt, resolveBodyPos)
	local pulseWeight, flare, gathering, intensity = ComputeFurnaceState(self, earliest, now)
	DrawFurnace(self, earliest, pulseWeight, flare, gathering, dt, now, peakQuality)
	StepSea(self, dt, intensity, earliest ~= nil)
	StepSplash(self, dt)
	StepShockRings(self)
	StepBursts(self)
	StepOutput(self, slots, now)
	return pulse
end

function View.Destroy(self: View): ()
	local state = self.seaState
	if state then
		for _, connection in state.connections do
			connection:Disconnect()
		end
		table.clear(state.connections)
		if state.steam then
			state.steam.Rate = state.baseSteamRate
			state.steam.Speed = state.baseSteamSpeed
		end
		if state.texture then
			state.texture.OffsetStudsU = state.initialOffsetU
			state.texture.OffsetStudsV = state.initialOffsetV
			state.texture.Transparency = state.initialTextureTransparency
		end
		if state.portal then
			local portal: any = state.portal
			state.portal.Transparency = state.initialPortalTransparency
			portal.Rotation = state.initialPortalRotation
		end
	end
	table.clear(self.phantomMap)
	table.clear(self.phantomSlots)
	table.clear(self.extractFired)
	table.clear(self.activeRings)
	table.clear(self.freeRings)
	table.clear(self.activeBursts)
	table.clear(self.freeBursts)
	self.folder:Destroy()
end

return View
