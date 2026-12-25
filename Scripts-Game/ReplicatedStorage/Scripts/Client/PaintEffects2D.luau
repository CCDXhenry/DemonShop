-- 画符专属 2D 特效模块：基于 ReplicatedStorage.UI.PaintRitual 模板驱动预热 2D 帧驱动精灵粒子池、空心扩散环与 2D 屏幕投影范围圈
--!strict
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")
local TweenService = game:GetService("TweenService")

type RangeRingNodes = {
	root: Frame,
	ringStroke: UIStroke?,
	glowStroke: UIStroke?,
}

type SpriteTextures = {
	spark: string,
	mote: string,
	burstSpark: string,
	dust: string,
	ember: string,
}

type SpriteParticle = {
	node: ImageLabel,
	active: boolean,
	age: number,
	lifetime: number,
	pos: Vector2,
	vel: Vector2,
	accel: Vector2,
	drag: number,
	startSize: number,
	peakSize: number,
	endSize: number,
	rot: number,
	rotSpeed: number,
	startColor: Color3,
	midColor: Color3,
	endColor: Color3,
	startAlpha: number,
}

local PaintEffects2D = {}

local CANVAS_NAME = "PaintEffects2DCanvas"
local CANVAS_ZINDEX = 920
local CORE_FLASH_ZINDEX = 921
local PULSE_RING_ZINDEX = 922

local SPRITE_POOL_LIMIT = 56
local LIGHT_POOL_LIMIT = 12

local WARM_GOLD_CORE = Color3.fromRGB(255, 232, 165)
local DEEP_INK_CONTRAST = Color3.fromRGB(48, 8, 24)
local RANGE_RING_COLOR = Color3.fromRGB(255, 224, 56)
local RANGE_RING_GLOW_COLOR = Color3.fromRGB(255, 198, 28)

local rng = Random.new()

local effectsCanvas: Frame? = nil
local cachedOverlayScale: UIScale? = nil
local spriteTextures: SpriteTextures? = nil
local spritePool: { SpriteParticle } = {}
local activeParticleCount = 0
local particleStepConn: RBXScriptConnection? = nil
local activeTweens: { [Tween]: boolean } = {}
local activeTempInstances: { [Instance]: boolean } = {}
local lights: { ImageLabel } = {}
local lightTweens: { [number]: Tween } = {}
local rangeRing: RangeRingNodes? = nil
local rangeRingOwner: string? = nil
local cursor = 0
local generation = 0

local function GetRitualFolder(): Instance?
	local ui = ReplicatedStorage:FindFirstChild("UI")
	return if ui then ui:FindFirstChild("PaintRitual") else nil
end

local function ReadChildTexture(root: Instance?, folderName: string, childName: string, fallback: string): string
	if not root then
		return fallback
	end
	local folder = root:FindFirstChild(folderName)
	local child = if folder then folder:FindFirstChild(childName) else nil
	if child then
		local okContent, content = pcall(function(): any
			return (child :: any).TextureContent
		end)
		if okContent and typeof(content) == "Content" and type(content.Uri) == "string" and content.Uri ~= "" then
			return content.Uri
		end
		for _, propName in { "Texture", "Image" } do
			local ok, value = pcall(function(): any
				return (child :: any)[propName]
			end)
			if ok and typeof(value) == "string" and value ~= "" then
				return value
			end
		end
	end
	return fallback
end

local function ResolveSpriteTextures(): SpriteTextures
	if spriteTextures then
		return spriteTextures
	end
	local ritual = GetRitualFolder()
	local emberFallback = ""
	local emberInst = if ritual then ritual:FindFirstChild("Ember") else nil
	if emberInst and emberInst:IsA("ImageLabel") then
		emberFallback = emberInst.Image
	end
	local resolved: SpriteTextures = {
		spark = ReadChildTexture(ritual, "StrokeAnchor", "StrokeSpark", emberFallback),
		mote = ReadChildTexture(ritual, "StrokeAnchor", "StrokeMote", emberFallback),
		burstSpark = ReadChildTexture(ritual, "BurstAnchor", "SparkBurst", emberFallback),
		dust = ReadChildTexture(ritual, "BurstAnchor", "RisingDust", emberFallback),
		ember = emberFallback,
	}
	spriteTextures = resolved
	return resolved
end

local function DisconnectParticleLoop(): ()
	if particleStepConn then
		particleStepConn:Disconnect()
		particleStepConn = nil
	end
end

local function TrackTween(tween: Tween): Tween
	activeTweens[tween] = true
	tween.Completed:Once(function(): ()
		activeTweens[tween] = nil
	end)
	return tween
end

local function TrackTemp(inst: Instance): ()
	activeTempInstances[inst] = true
end

local function DestroyTemp(inst: Instance): ()
	activeTempInstances[inst] = nil
	if inst.Parent then
		inst:Destroy()
	end
end

local function EnsureCanvas(): (Frame?, UIScale?)
	local localPlayer = Players.LocalPlayer
	local playerGui = if localPlayer then localPlayer:FindFirstChildOfClass("PlayerGui") else nil
	local gui = if playerGui then playerGui:FindFirstChild("GameScreenGui") else nil
	if not gui or not gui:IsA("ScreenGui") then
		return nil, nil
	end

	local overlay = gui:FindFirstChild("OverlayCanvas")
	local parentContainer: Instance = if overlay and overlay:IsA("Frame") then overlay else gui
	local scaleObj: UIScale? = nil
	if overlay and overlay:IsA("Frame") then
		local foundScale = overlay:FindFirstChildOfClass("UIScale")
		if foundScale then
			scaleObj = foundScale
		end
	end

	if effectsCanvas and effectsCanvas.Parent == parentContainer then
		cachedOverlayScale = scaleObj
		return effectsCanvas, scaleObj
	end

	DisconnectParticleLoop()
	if effectsCanvas and effectsCanvas.Parent then
		effectsCanvas:Destroy()
	end
	table.clear(spritePool)
	activeParticleCount = 0
	spriteTextures = nil
	table.clear(lights)
	table.clear(lightTweens)
	rangeRing = nil
	rangeRingOwner = nil
	cursor = 0

	local ritual = GetRitualFolder()
	local canvasTpl = if ritual then ritual:FindFirstChild("EffectsCanvas") else nil
	if not canvasTpl or not canvasTpl:IsA("Frame") then
		return nil, nil
	end

	local canvas = canvasTpl:Clone()
	canvas.Name = CANVAS_NAME
	canvas.ZIndex = CANVAS_ZINDEX
	canvas.Parent = parentContainer

	effectsCanvas = canvas
	cachedOverlayScale = scaleObj
	return canvas, scaleObj
end

-- GuiObject.AbsolutePosition 在 IgnoreGuiInset = true 下仍处于扣除顶栏 GuiInset 后的坐标空间，必须与 WorldToScreenPoint 配对
local function WorldToCanvasOffset(canvas: Frame, scaleObj: UIScale?, worldPos: Vector3): Vector2?
	local camera = workspace.CurrentCamera
	if not camera then
		return nil
	end
	local screenPos, onScreen = camera:WorldToScreenPoint(worldPos)
	if not onScreen or screenPos.Z <= 0 then
		return nil
	end
	local scale = if scaleObj then math.max(scaleObj.Scale, 0.001) else 1
	local rel = Vector2.new(screenPos.X, screenPos.Y) - canvas.AbsolutePosition
	return Vector2.new(rel.X / scale, rel.Y / scale)
end

local function ApplyParticleVisual(p: SpriteParticle): ()
	local t = math.clamp(p.age / math.max(p.lifetime, 0.001), 0, 1)
	local size: number
	if t < 0.28 then
		size = p.startSize + (p.peakSize - p.startSize) * (t / 0.28)
	else
		size = p.peakSize + (p.endSize - p.peakSize) * ((t - 0.28) / 0.72)
	end
	local color: Color3
	if t < 0.35 then
		color = p.startColor:Lerp(p.midColor, t / 0.35)
	else
		color = p.midColor:Lerp(p.endColor, (t - 0.35) / 0.65)
	end
	local fade = (1 - t) * (1 - t * 0.35)
	local node = p.node
	node.Position = UDim2.fromOffset(p.pos.X, p.pos.Y)
	node.Size = UDim2.fromOffset(size, size)
	node.Rotation = p.rot
	node.ImageColor3 = color
	node.ImageTransparency = math.clamp(1 - p.startAlpha * fade, 0, 1)
end

local function EnsureParticleLoop(): ()
	if particleStepConn or activeParticleCount <= 0 then
		return
	end
	particleStepConn = RunService.RenderStepped:Connect(function(dt: number): ()
		local safeDt = math.clamp(dt, 1 / 240, 0.05)
		local alive = 0
		for _, p in spritePool do
			if not p.active then
				continue
			end
			p.age += safeDt
			if p.age >= p.lifetime or not p.node.Parent then
				p.active = false
				p.node.Visible = false
				continue
			end
			if p.drag > 0 then
				local damping = math.exp(-p.drag * safeDt)
				p.vel = p.vel * damping
			end
			p.vel = p.vel + p.accel * safeDt
			p.pos = p.pos + p.vel * safeDt
			p.rot += p.rotSpeed * safeDt
			ApplyParticleVisual(p)
			alive += 1
		end
		activeParticleCount = alive
		if alive <= 0 then
			DisconnectParticleLoop()
		end
	end)
end

local function EnsureSpritePool(canvas: Frame): boolean
	if #spritePool > 0 and spritePool[1].node.Parent == canvas then
		return true
	end
	DisconnectParticleLoop()
	table.clear(spritePool)
	activeParticleCount = 0

	local ritual = GetRitualFolder()
	local emberInst = if ritual then ritual:FindFirstChild("Ember") else nil
	if not emberInst or not emberInst:IsA("ImageLabel") then
		return false
	end

	ResolveSpriteTextures()
	for _ = 1, SPRITE_POOL_LIMIT do
		local node = emberInst:Clone()
		node.AnchorPoint = Vector2.new(0.5, 0.5)
		node.ZIndex = CORE_FLASH_ZINDEX
		node.Visible = false
		node.Parent = canvas
		table.insert(spritePool, {
			node = node,
			active = false,
			age = 0,
			lifetime = 0.25,
			pos = Vector2.zero,
			vel = Vector2.zero,
			accel = Vector2.zero,
			drag = 0,
			startSize = 16,
			peakSize = 22,
			endSize = 0,
			rot = 0,
			rotSpeed = 0,
			startColor = WARM_GOLD_CORE,
			midColor = WARM_GOLD_CORE,
			endColor = DEEP_INK_CONTRAST,
			startAlpha = 1,
		})
	end
	return true
end

local function AllocateSpriteParticle(canvas: Frame): SpriteParticle?
	if not EnsureSpritePool(canvas) then
		return nil
	end
	local oldest: SpriteParticle = spritePool[1]
	local oldestRatio = -1
	for _, p in spritePool do
		if not p.active then
			p.active = true
			activeParticleCount += 1
			return p
		end
		local ratio = p.age / math.max(p.lifetime, 0.001)
		if ratio > oldestRatio then
			oldestRatio = ratio
			oldest = p
		end
	end
	-- 池满时仅替换生命周期最久的粒子，避免强清整批导致闪断
	return oldest
end

local function SpawnSprite(
	canvas: Frame,
	textureUri: string,
	pos: Vector2,
	vel: Vector2,
	accel: Vector2,
	drag: number,
	lifetime: number,
	startSize: number,
	peakSize: number,
	endSize: number,
	rot: number,
	rotSpeed: number,
	accentColor: Color3,
	startAlpha: number
): ()
	local p = AllocateSpriteParticle(canvas)
	if not p then
		return
	end
	p.age = 0
	p.lifetime = math.max(lifetime, 0.05)
	p.pos = pos
	p.vel = vel
	p.accel = accel
	p.drag = math.max(drag, 0)
	p.startSize = startSize
	p.peakSize = peakSize
	p.endSize = endSize
	p.rot = rot
	p.rotSpeed = rotSpeed
	p.startColor = WARM_GOLD_CORE
	p.midColor = accentColor
	p.endColor = accentColor:Lerp(DEEP_INK_CONTRAST, 0.35)
	p.startAlpha = math.clamp(startAlpha, 0, 1)
	if textureUri ~= "" then
		p.node.Image = textureUri
	end
	ApplyParticleVisual(p)
	p.node.Visible = true
	EnsureParticleLoop()
end

local function EnsureRangeRing(canvas: Frame): RangeRingNodes?
	if rangeRing and rangeRing.root.Parent == canvas then
		return rangeRing
	end
	if rangeRing and rangeRing.root.Parent then
		rangeRing.root:Destroy()
	end
	rangeRing = nil

	local ritual = GetRitualFolder()
	local tpl = if ritual then ritual:FindFirstChild("RangeRing") else nil
	if not tpl or not tpl:IsA("Frame") then
		return nil
	end
	local clone = tpl:Clone()
	clone.Name = "PaintRangeRing2D"
	clone.Visible = false
	clone.Parent = canvas

	local ringStrokeInst = clone:FindFirstChild("RingStroke")
	local outerGlow = clone:FindFirstChild("OuterGlow")
	local glowStrokeInst = if outerGlow then outerGlow:FindFirstChild("GlowStroke") else nil

	local nodes: RangeRingNodes = {
		root = clone,
		ringStroke = if ringStrokeInst and ringStrokeInst:IsA("UIStroke") then ringStrokeInst else nil,
		glowStroke = if glowStrokeInst and glowStrokeInst:IsA("UIStroke") then glowStrokeInst else nil,
	}
	rangeRing = nodes
	return nodes
end

-- 纯空心细描边 2D 扩散环（克隆自 PaintRitual.HollowPulseRing，UIStroke 使用 ScaledSize）
local function PlayHollowPulseRing(canvas: Frame, offset: Vector2, accentColor: Color3, isFullComplete: boolean): ()
	local ritual = GetRitualFolder()
	local ringTpl = if ritual then ritual:FindFirstChild("HollowPulseRing") else nil
	if not ringTpl or not ringTpl:IsA("Frame") then
		return
	end
	local startDiameter = if isFullComplete then 36 else 28
	local targetDiameter = if isFullComplete then 260 else 182
	local duration = if isFullComplete then 0.56 else 0.46
	local startThickness = if isFullComplete then 0.09 else 0.07

	local ring = ringTpl:Clone()
	ring.Name = "PaintHollowPulseRing"
	ring.Position = UDim2.fromOffset(offset.X, offset.Y)
	ring.Size = UDim2.fromOffset(startDiameter, startDiameter)
	ring.ZIndex = PULSE_RING_ZINDEX

	local strokeInst = ring:FindFirstChild("RingStroke")
	local stroke = if strokeInst and strokeInst:IsA("UIStroke") then strokeInst else nil
	if stroke then
		stroke.Color = accentColor:Lerp(WARM_GOLD_CORE, 0.35)
		stroke.Thickness = startThickness
		stroke.Transparency = 0.04
	end
	ring.Parent = canvas

	TrackTemp(ring)

	local info = TweenInfo.new(duration, Enum.EasingStyle.Quad, Enum.EasingDirection.Out)
	local sizeTween = TrackTween(TweenService:Create(ring, info, {
		Size = UDim2.fromOffset(targetDiameter, targetDiameter),
	}))
	local strokeTween: Tween? = nil
	if stroke then
		strokeTween = TrackTween(TweenService:Create(stroke, info, {
			Thickness = 0.012,
			Transparency = 1,
		}))
	end

	local currentGen = generation
	sizeTween.Completed:Once(function(): ()
		if generation == currentGen then
			DestroyTemp(ring)
		end
	end)
	sizeTween:Play()
	if strokeTween then
		strokeTween:Play()
	end
end

function PaintEffects2D.Canvas(): Frame?
	local canvas = EnsureCanvas()
	return canvas
end

-- 复用短寿命瞬时亮芯，紧贴笔尖提供利落的落笔高光反馈。
local function Pulse(canvas: Frame, offset: Vector2, color: Color3, diameter: number): ()
	local ritual = GetRitualFolder()
	if not ritual then
		return
	end
	local emberInst = ritual:FindFirstChild("Ember")
	if not emberInst or not emberInst:IsA("ImageLabel") then
		return
	end
	cursor = cursor % LIGHT_POOL_LIMIT + 1
	local slot = cursor
	local prevTween = lightTweens[slot]
	if prevTween then
		prevTween:Cancel()
		lightTweens[slot] = nil
	end
	local existing: ImageLabel? = lights[slot]
	local image: ImageLabel
	if not existing or existing.Parent ~= canvas then
		local cloned = emberInst:Clone()
		cloned.ZIndex = CORE_FLASH_ZINDEX
		cloned.Parent = canvas
		lights[slot] = cloned
		image = cloned
	else
		image = existing
	end
	image.Position = UDim2.fromOffset(offset.X, offset.Y)
	image.Size = UDim2.fromOffset(diameter, diameter)
	image.ImageColor3 = WARM_GOLD_CORE
	image.ImageTransparency = 0.04
	local tween = TweenService:Create(image, TweenInfo.new(0.18, Enum.EasingStyle.Quad), {
		ImageTransparency = 1,
		ImageColor3 = color,
		Size = UDim2.fromOffset(diameter * 0.28, diameter * 0.28),
	})
	lightTweens[slot] = tween
	tween.Completed:Once(function(): ()
		if lightTweens[slot] == tween then
			lightTweens[slot] = nil
		end
	end)
	TrackTween(tween):Play()
end

function PaintEffects2D.Prewarm(): ()
	local canvas = EnsureCanvas()
	if not canvas then
		return
	end
	EnsureRangeRing(canvas)
	EnsureSpritePool(canvas)
end

local function ComputeDesignDiameter(camera: Camera, scale: number, worldPos: Vector3, radiusStuds: number): number
	local depth = (worldPos - camera.CFrame.Position):Dot(camera.CFrame.LookVector)
	local designVpH = camera.ViewportSize.Y / scale
	local worldSpanY = 2 * math.max(depth, 0.1) * math.tan(math.rad(camera.FieldOfView * 0.5))
	return math.clamp((radiusStuds * 2) * (designVpH / math.max(worldSpanY, 0.001)), 20, 360)
end

-- 返回范围圈在真实屏幕像素坐标系下的半径，供指针上偏计算与视觉圆圈 1:1 对齐
function PaintEffects2D.ComputeRangeRingScreenRadius(referenceWorld: Vector3, radiusStuds: number): number
	if not radiusStuds or radiusStuds <= 0 then
		return 0
	end
	local camera = workspace.CurrentCamera
	if not camera then
		return 0
	end
	local _, scaleObj = EnsureCanvas()
	local scale = if scaleObj then math.max(scaleObj.Scale, 0.001) else 1
	local designDiameter = ComputeDesignDiameter(camera, scale, referenceWorld, radiusStuds)
	return (designDiameter * scale) * 0.5
end

function PaintEffects2D.UpdateRangeRing(
	tipWorld: Vector3?,
	radiusStuds: number?,
	_accentColor: Color3,
	pressed: boolean,
	onBody: boolean,
	visible: boolean,
	owner: string?
): ()
	if not visible or not tipWorld or not radiusStuds or radiusStuds <= 0 then
		PaintEffects2D.HideRangeRing(owner)
		return
	end
	local canvas, scaleObj = EnsureCanvas()
	local camera = workspace.CurrentCamera
	if not canvas or not camera then
		PaintEffects2D.HideRangeRing(owner)
		return
	end
	local offset = WorldToCanvasOffset(canvas, scaleObj, tipWorld)
	if not offset then
		PaintEffects2D.HideRangeRing(owner)
		return
	end
	local nodes = EnsureRangeRing(canvas)
	if not nodes then
		return
	end

	local scale = if scaleObj then math.max(scaleObj.Scale, 0.001) else 1
	local baseDiameter = ComputeDesignDiameter(camera, scale, tipWorld, radiusStuds)

	local diameterScale = 1
	local ringColor: Color3
	local glowColor: Color3
	local fillColor: Color3
	local ringTrans: number
	local glowTrans: number
	local bgTrans: number

	if not onBody then
		diameterScale = 0.92
		ringColor = RANGE_RING_COLOR
		glowColor = RANGE_RING_GLOW_COLOR
		fillColor = RANGE_RING_COLOR
		ringTrans = 0.58
		glowTrans = 0.85
		bgTrans = 0.85
	elseif pressed then
		diameterScale = 1 + 0.04 * math.sin(os.clock() * 14)
		ringColor = RANGE_RING_COLOR:Lerp(WARM_GOLD_CORE, 0.15)
		glowColor = RANGE_RING_GLOW_COLOR
		fillColor = RANGE_RING_COLOR
		ringTrans = 0.04
		glowTrans = 0.36
		bgTrans = 0.58
	else
		ringColor = RANGE_RING_COLOR
		glowColor = RANGE_RING_GLOW_COLOR
		fillColor = RANGE_RING_COLOR
		ringTrans = 0.22
		glowTrans = 0.62
		bgTrans = 0.72
	end

	local diameter = baseDiameter * diameterScale
	nodes.root.Position = UDim2.fromOffset(offset.X, offset.Y)
	nodes.root.Size = UDim2.fromOffset(diameter, diameter)
	nodes.root.BackgroundColor3 = fillColor
	nodes.root.BackgroundTransparency = bgTrans
	if nodes.ringStroke then
		nodes.ringStroke.Color = ringColor
		nodes.ringStroke.Transparency = ringTrans
	end
	if nodes.glowStroke then
		nodes.glowStroke.Color = glowColor
		nodes.glowStroke.Transparency = glowTrans
	end
	nodes.root.Visible = true
	rangeRingOwner = owner
end

function PaintEffects2D.HideRangeRing(owner: string?): ()
	if owner ~= nil and rangeRingOwner ~= nil and rangeRingOwner ~= owner then
		return
	end
	if rangeRing and rangeRing.root.Parent then
		rangeRing.root.Visible = false
	end
	rangeRingOwner = nil
end

-- 沿当前帧笔尖轨迹线段均匀插值并当帧 0ms 瞬发星芒与微尘，消除快速扫过时的滞后成团。
function PaintEffects2D.EmitStrokeSegment(
	fromWorld: Vector3,
	toWorld: Vector3,
	accentColor: Color3,
	sparkCount: number?,
	moteCount: number?
): ()
	local canvas, scaleObj = EnsureCanvas()
	if not canvas then
		return
	end
	local p1 = WorldToCanvasOffset(canvas, scaleObj, toWorld)
	if not p1 then
		return
	end
	local p0 = WorldToCanvasOffset(canvas, scaleObj, fromWorld) or p1
	Pulse(canvas, p1, accentColor, 56)

	local textures = ResolveSpriteTextures()
	local delta = p1 - p0
	local segLen = delta.Magnitude
	local tangent = if segLen > 1e-3 then delta / segLen else Vector2.new(rng:NextNumber(-1, 1), rng:NextNumber(-1, 1)).Unit
	local normal = Vector2.new(-tangent.Y, tangent.X)

	local sparks = math.max(0, math.floor(sparkCount or 3))
	for i = 1, sparks do
		local t = if sparks == 1 then 1 else (i / sparks)
		local spawnPos = p0:Lerp(p1, t) + Vector2.new(rng:NextNumber(-5, 5), rng:NextNumber(-5, 5))
		local sideSign = if rng:NextNumber() < 0.5 then -1 else 1
		local alongSpeed = rng:NextNumber(25, 110) * (if segLen > 2 then 1 else rng:NextNumber(-1, 1))
		local lateralSpeed = rng:NextNumber(85, 220) * sideSign
		local vel = tangent * alongSpeed + normal * lateralSpeed + Vector2.new(0, rng:NextNumber(-55, -10))
		local startSize = rng:NextNumber(20, 28)
		SpawnSprite(
			canvas,
			textures.spark,
			spawnPos,
			vel,
			Vector2.new(0, -40),
			5.2,
			rng:NextNumber(0.24, 0.38),
			startSize,
			startSize * 1.45,
			2,
			rng:NextNumber(0, 360),
			rng:NextNumber(-260, 260),
			accentColor,
			1.0
		)
	end

	local motes = math.max(0, math.floor(moteCount or 1))
	for i = 1, motes do
		local t = if motes == 1 then 0.85 else (i / motes)
		local spawnPos = p0:Lerp(p1, t) + Vector2.new(rng:NextNumber(-7, 7), rng:NextNumber(-7, 7))
		local vel = Vector2.new(rng:NextNumber(-42, 42), rng:NextNumber(-95, -35))
		local startSize = rng:NextNumber(18, 26)
		SpawnSprite(
			canvas,
			textures.mote,
			spawnPos,
			vel,
			Vector2.new(0, -35),
			3.2,
			rng:NextNumber(0.32, 0.48),
			startSize,
			startSize * 1.35,
			4,
			rng:NextNumber(0, 360),
			rng:NextNumber(-90, 90),
			accentColor,
			0.80
		)
	end
end

function PaintEffects2D.EmitStrokeSpark(
	worldPos: Vector3,
	accentColor: Color3,
	sparkCount: number?,
	moteCount: number?
): ()
	PaintEffects2D.EmitStrokeSegment(worldPos, worldPos, accentColor, sparkCount, moteCount)
end

function PaintEffects2D.EmitFlowMote(worldPos: Vector3, accentColor: Color3): ()
	local canvas, scaleObj = EnsureCanvas()
	if not canvas then
		return
	end
	local offset = WorldToCanvasOffset(canvas, scaleObj, worldPos)
	if not offset then
		return
	end
	local textures = ResolveSpriteTextures()
	local vel = Vector2.new(rng:NextNumber(-24, 24), rng:NextNumber(-72, -32))
	local startSize = rng:NextNumber(18, 26)
	SpawnSprite(
		canvas,
		textures.mote,
		offset + Vector2.new(rng:NextNumber(-6, 6), rng:NextNumber(-6, 6)),
		vel,
		Vector2.new(0, -28),
		1.8,
		rng:NextNumber(0.45, 0.65),
		startSize,
		startSize * 1.35,
		4,
		rng:NextNumber(0, 360),
		rng:NextNumber(-70, 70),
		accentColor,
		0.76
	)
end

function PaintEffects2D.PlayRegionBurst(worldPos: Vector3, accentColor: Color3, isFullComplete: boolean): ()
	local canvas, scaleObj = EnsureCanvas()
	if not canvas then
		return
	end
	local offset = WorldToCanvasOffset(canvas, scaleObj, worldPos)
	if not offset then
		return
	end
	PaintEffects2D.BurstAt(canvas, offset, accentColor, isFullComplete)
end

function PaintEffects2D.BurstAt(canvas: Frame, offset: Vector2, accentColor: Color3, isFullComplete: boolean)
	Pulse(canvas, offset, accentColor, if isFullComplete then 240 else 108)
	PlayHollowPulseRing(canvas, offset, accentColor, isFullComplete)

	local textures = ResolveSpriteTextures()
	local sparkCount = if isFullComplete then 22 else 14
	for i = 1, sparkCount do
		local angle = (i / sparkCount) * math.pi * 2 + rng:NextNumber(-0.18, 0.18)
		local speed = if isFullComplete then rng:NextNumber(260, 560) else rng:NextNumber(180, 400)
		local dir = Vector2.new(math.cos(angle), math.sin(angle))
		local startSize = if isFullComplete then rng:NextNumber(24, 38) else rng:NextNumber(18, 30)
		SpawnSprite(
			canvas,
			textures.burstSpark,
			offset + dir * rng:NextNumber(4, 14),
			dir * speed,
			Vector2.new(0, -30),
			4.6,
			if isFullComplete then rng:NextNumber(0.32, 0.54) else rng:NextNumber(0.24, 0.42),
			startSize,
			startSize * 1.4,
			2,
			math.deg(angle),
			rng:NextNumber(-200, 200),
			accentColor,
			0.98
		)
	end

	local dustCount = if isFullComplete then 12 else 8
	for _ = 1, dustCount do
		local angle = rng:NextNumber(0, math.pi * 2)
		local speed = if isFullComplete then rng:NextNumber(60, 170) else rng:NextNumber(45, 130)
		local dir = Vector2.new(math.cos(angle), math.sin(angle))
		local startSize = if isFullComplete then rng:NextNumber(22, 36) else rng:NextNumber(16, 26)
		SpawnSprite(
			canvas,
			textures.dust,
			offset + dir * rng:NextNumber(4, 22),
			dir * speed + Vector2.new(0, -55),
			Vector2.new(0, -45),
			2.6,
			if isFullComplete then rng:NextNumber(0.45, 0.72) else rng:NextNumber(0.36, 0.58),
			startSize,
			startSize * 1.3,
			startSize * 0.3,
			rng:NextNumber(0, 360),
			rng:NextNumber(-90, 90),
			accentColor,
			0.72
		)
	end
end

function PaintEffects2D.Destroy(): ()
	generation += 1
	DisconnectParticleLoop()
	for tween in activeTweens do
		tween:Cancel()
	end
	table.clear(activeTweens)
	for inst in activeTempInstances do
		if inst.Parent then
			inst:Destroy()
		end
	end
	table.clear(activeTempInstances)
	table.clear(spritePool)
	activeParticleCount = 0
	spriteTextures = nil
	table.clear(lights)
	table.clear(lightTweens)
	rangeRing = nil
	rangeRingOwner = nil
	cursor = 0
	if effectsCanvas then
		if effectsCanvas.Parent then
			effectsCanvas:Destroy()
		end
		effectsCanvas = nil
	end
	cachedOverlayScale = nil
end

return PaintEffects2D
