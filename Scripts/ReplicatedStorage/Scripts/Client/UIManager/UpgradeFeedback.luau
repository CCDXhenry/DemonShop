-- 升级反馈共享模块：封装双焦点 ParticleEmitter2D 粒子爆发、弹性缩放、扫光、阻尼抖动与音效
--!strict
local TweenService = game:GetService("TweenService")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Shared = ReplicatedStorage:WaitForChild("Scripts"):WaitForChild("Shared")
local GameSoundTool = require(Shared:WaitForChild("GameSoundTool"))
local LifecycleTool = require(Shared:WaitForChild("LifecycleTool"))

export type FeedbackTier = "Normal" | "Max"
export type FeedbackTheme = "Coin" | "Diamond" | "MaxGold"

export type SuccessOptions = {
	tier: FeedbackTier?,
	theme: FeedbackTheme?,
	level: number?,
	maxLevel: number?,
	button: GuiObject?,
	focus: GuiObject?,
	card: GuiObject?,
	scope: LifecycleTool.Lifecycle?,
}

export type FailOptions = {
	button: GuiObject?,
	scope: LifecycleTool.Lifecycle?,
}

type ThemePalette = {
	primary: Color3,
	highlight: Color3,
}

type PoolEntry = {
	anchor: Frame,
	emitters: { any },
	busyUntil: number,
}

local UpgradeFeedback = {}

local SPARK_TEXTURE_URI = "rbxasset://textures/particles/sparkles_main.dds"
local GLOW_TEXTURE_URI = "rbxassetid://138956535013725"

local SHAKE_OFFSETS = { 8, -7, 4, -2, 0 }
local SHAKE_STEP_SECONDS = 0.04

-- GameScreenGui 使用 Global ZIndexBehavior，子节点必须显式设置高于弹窗（200+）且低于恐怖层（980）的全局 ZIndex
local FEEDBACK_CANVAS_ZINDEX = 950
local ANCHOR_ZINDEX = 950
local CORE_FLASH_ZINDEX = 951
local PULSE_RING_ZINDEX = 952
local RISING_DUST_ZINDEX = 955
local SPARK_BURST_ZINDEX = 960

local THEMES: { [FeedbackTheme]: ThemePalette } = {
	Coin = {
		primary = Color3.fromRGB(255, 196, 62),
		highlight = Color3.fromRGB(255, 248, 200),
	},
	Diamond = {
		primary = Color3.fromRGB(112, 224, 255),
		highlight = Color3.fromRGB(216, 178, 255),
	},
	MaxGold = {
		primary = Color3.fromRGB(255, 218, 72),
		highlight = Color3.fromRGB(255, 255, 232),
	},
}

-- 运行时一次性探测引擎是否支持 ParticleEmitter2D，避免旧端/关闭 Beta 时报错
local supportsParticle2D: boolean = (function(): boolean
	local ok, probe = pcall(Instance.new, "ParticleEmitter2D")
	if ok and probe then
		probe:Destroy()
		return true
	end
	return false
end)()

local feedbackCanvas: Frame? = nil
local cachedOverlayScale: UIScale? = nil
local sparkPool: { PoolEntry } = {}
local focusPool: { PoolEntry } = {}
local activeTweens: { [Tween]: boolean } = {}
local activeTempInstances: { [Instance]: boolean } = {}
local shakeStates: { [GuiObject]: { basePosition: UDim2, token: number, tween: Tween? } } = {}
local bounceStates: { [GuiObject]: { token: number, tween: Tween? } } = {}
local generation = 0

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

local function EnsureCanvas(gui: ScreenGui): (Frame?, UIScale?)
	local overlay = gui:FindFirstChild("OverlayCanvas")
	local parentContainer: Instance = if overlay and overlay:IsA("Frame") then overlay else gui
	local scaleObj: UIScale? = nil
	if overlay and overlay:IsA("Frame") then
		local foundScale = overlay:FindFirstChildOfClass("UIScale")
		if foundScale then
			scaleObj = foundScale
		end
	end

	if feedbackCanvas and feedbackCanvas.Parent == parentContainer then
		cachedOverlayScale = scaleObj
		return feedbackCanvas, scaleObj
	end

	if feedbackCanvas and feedbackCanvas.Parent then
		feedbackCanvas:Destroy()
	end
	table.clear(sparkPool)
	table.clear(focusPool)

	local canvas = Instance.new("Frame")
	canvas.Name = "UpgradeFeedbackCanvas"
	canvas.Size = UDim2.fromScale(1, 1)
	canvas.Position = UDim2.fromScale(0, 0)
	canvas.BackgroundTransparency = 1
	canvas.BorderSizePixel = 0
	canvas.ClipsDescendants = false
	canvas.Active = false
	canvas.Interactable = false
	canvas.ZIndex = FEEDBACK_CANVAS_ZINDEX
	canvas.Parent = parentContainer

	feedbackCanvas = canvas
	cachedOverlayScale = scaleObj
	return canvas, scaleObj
end

local function ToCanvasOffset(canvas: Frame, scaleObj: UIScale?, target: GuiObject): Vector2
	local scale = if scaleObj then math.max(scaleObj.Scale, 0.001) else 1
	local targetCenter = target.AbsolutePosition + target.AbsoluteSize * 0.5
	local rel = targetCenter - canvas.AbsolutePosition
	return Vector2.new(rel.X / scale, rel.Y / scale)
end

local function CreateAnchor(canvas: Frame, name: string): Frame
	local anchor = Instance.new("Frame")
	anchor.Name = name
	anchor.AnchorPoint = Vector2.new(0.5, 0.5)
	anchor.Size = UDim2.fromOffset(0, 0)
	anchor.BackgroundTransparency = 1
	anchor.BorderSizePixel = 0
	anchor.ClipsDescendants = false
	anchor.Active = false
	anchor.Interactable = false
	anchor.ZIndex = ANCHOR_ZINDEX
	anchor.Parent = canvas
	return anchor
end

local function ConfigureEmitterBase(emitter: any, textureUri: string, zIndex: number): ()
	emitter.Enabled = false
	emitter.LockedToParent = false
	emitter.Rate = 0
	emitter.ZIndex = zIndex
	emitter.Blend = 1
	pcall(function(): ()
		emitter.TextureContent = Content.fromUri(textureUri)
	end)
end

local function AcquireSparkEntry(canvas: Frame): PoolEntry?
	if not supportsParticle2D then
		return nil
	end
	local now = os.clock()
	for _, entry in sparkPool do
		if entry.anchor.Parent == canvas and now >= entry.busyUntil then
			return entry
		end
	end
	if #sparkPool >= 8 then
		local reused = sparkPool[1]
		for _, emitter in reused.emitters do
			pcall(function(): () emitter:Clear() end)
		end
		return reused
	end

	local anchor = CreateAnchor(canvas, "SparkBurstAnchor")
	local ok, sparkInst = pcall(Instance.new, "ParticleEmitter2D")
	if not ok or not sparkInst then
		anchor:Destroy()
		return nil
	end
	local spark: any = sparkInst
	spark.Name = "SparkBurst"
	ConfigureEmitterBase(spark, SPARK_TEXTURE_URI, SPARK_BURST_ZINDEX)
	spark.EmissionAngle = 0
	spark.SpreadAngle = 360
	spark.Rotation = NumberRange.new(0, 360)
	spark.RotSpeed = NumberRange.new(-180, 180)
	spark.Drag = 4.5
	spark.Acceleration = Vector2.new(0, 260)
	spark.Transparency = NumberSequence.new({
		NumberSequenceKeypoint.new(0, 0),
		NumberSequenceKeypoint.new(0.7, 0.15),
		NumberSequenceKeypoint.new(1, 1),
	})
	spark.Squash = NumberSequence.new({
		NumberSequenceKeypoint.new(0, 0.45),
		NumberSequenceKeypoint.new(1, 0.1),
	})
	spark.Parent = anchor

	local entry: PoolEntry = {
		anchor = anchor,
		emitters = { spark },
		busyUntil = 0,
	}
	table.insert(sparkPool, entry)
	return entry
end

local function AcquireFocusEntry(canvas: Frame): PoolEntry?
	if not supportsParticle2D then
		return nil
	end
	local now = os.clock()
	for _, entry in focusPool do
		if entry.anchor.Parent == canvas and now >= entry.busyUntil then
			return entry
		end
	end
	if #focusPool >= 8 then
		local reused = focusPool[1]
		for _, emitter in reused.emitters do
			pcall(function(): () emitter:Clear() end)
		end
		return reused
	end

	local anchor = CreateAnchor(canvas, "FocusBurstAnchor")
	local okFlash, flashInst = pcall(Instance.new, "ParticleEmitter2D")
	local okDust, dustInst = pcall(Instance.new, "ParticleEmitter2D")
	if not okFlash or not flashInst or not okDust or not dustInst then
		if okFlash and flashInst then flashInst:Destroy() end
		if okDust and dustInst then dustInst:Destroy() end
		anchor:Destroy()
		return nil
	end

	local flash: any = flashInst
	flash.Name = "CoreFlash"
	ConfigureEmitterBase(flash, GLOW_TEXTURE_URI, CORE_FLASH_ZINDEX)
	flash.EmissionAngle = 0
	flash.SpreadAngle = 360
	flash.Rotation = NumberRange.new(0, 0)
	flash.RotSpeed = NumberRange.new(0, 0)
	flash.Speed = NumberRange.new(0, 18)
	flash.Drag = 1.0
	flash.Acceleration = Vector2.zero
	flash.Squash = NumberSequence.new(0)
	flash.Transparency = NumberSequence.new({
		NumberSequenceKeypoint.new(0, 0.15),
		NumberSequenceKeypoint.new(0.35, 0.35),
		NumberSequenceKeypoint.new(1, 1),
	})
	flash.Parent = anchor

	local dust: any = dustInst
	dust.Name = "RisingDust"
	ConfigureEmitterBase(dust, GLOW_TEXTURE_URI, RISING_DUST_ZINDEX)
	dust.EmissionAngle = -90
	dust.SpreadAngle = 140
	dust.Rotation = NumberRange.new(0, 360)
	dust.RotSpeed = NumberRange.new(-60, 60)
	dust.Speed = NumberRange.new(40, 130)
	dust.Drag = 1.8
	dust.Acceleration = Vector2.new(0, -180)
	dust.Squash = NumberSequence.new(0)
	dust.Size = NumberSequence.new({
		NumberSequenceKeypoint.new(0, 6),
		NumberSequenceKeypoint.new(0.4, 11),
		NumberSequenceKeypoint.new(1, 0),
	})
	dust.Transparency = NumberSequence.new({
		NumberSequenceKeypoint.new(0, 0.1),
		NumberSequenceKeypoint.new(0.65, 0.3),
		NumberSequenceKeypoint.new(1, 1),
	})
	dust.Parent = anchor

	local entry: PoolEntry = {
		anchor = anchor,
		emitters = { flash, dust },
		busyUntil = 0,
	}
	table.insert(focusPool, entry)
	return entry
end

local function EmitSparks(canvas: Frame, scaleObj: UIScale?, target: GuiObject, palette: ThemePalette, isMax: boolean): ()
	local entry = AcquireSparkEntry(canvas)
	if not entry then
		return
	end
	local offset = ToCanvasOffset(canvas, scaleObj, target)
	entry.anchor.Position = UDim2.fromOffset(offset.X, offset.Y)
	local spark: any = entry.emitters[1]
	local peakSize = if isMax then 22 else 18
	spark.Color = ColorSequence.new(palette.highlight, palette.primary)
	spark.Speed = if isMax then NumberRange.new(340, 680) else NumberRange.new(260, 520)
	spark.Lifetime = NumberRange.new(0.32, 0.55)
	spark.Size = NumberSequence.new({
		NumberSequenceKeypoint.new(0, 14),
		NumberSequenceKeypoint.new(0.3, peakSize),
		NumberSequenceKeypoint.new(1, 0),
	})
	entry.busyUntil = os.clock() + 0.65
	pcall(function(): ()
		spark:Emit(if isMax then 26 else 14)
	end)
end

local function EmitFocus(canvas: Frame, scaleObj: UIScale?, target: GuiObject, palette: ThemePalette, isMax: boolean): ()
	local entry = AcquireFocusEntry(canvas)
	if not entry then
		return
	end
	local offset = ToCanvasOffset(canvas, scaleObj, target)
	entry.anchor.Position = UDim2.fromOffset(offset.X, offset.Y)
	local flash: any = entry.emitters[1]
	local dust: any = entry.emitters[2]
	local colorSeq = ColorSequence.new(palette.highlight, palette.primary)

	flash.Color = colorSeq
	flash.Lifetime = if isMax then NumberRange.new(0.50, 0.65) else NumberRange.new(0.35, 0.48)
	flash.Size = NumberSequence.new({
		NumberSequenceKeypoint.new(0, 14),
		NumberSequenceKeypoint.new(0.5, if isMax then 86 else 64),
		NumberSequenceKeypoint.new(1, if isMax then 132 else 96),
	})

	dust.Color = colorSeq
	dust.Lifetime = NumberRange.new(0.65, 1.05)

	entry.busyUntil = os.clock() + 1.15
	pcall(function(): ()
		flash:Emit(if isMax then 5 else 3)
		dust:Emit(if isMax then 20 else 10)
	end)
end

-- 外扩脉冲圆环（同时作为无 ParticleEmitter2D 时的核心视觉兜底）
local function PlayPulseRing(canvas: Frame, scaleObj: UIScale?, target: GuiObject, palette: ThemePalette, isMax: boolean): ()
	local offset = ToCanvasOffset(canvas, scaleObj, target)
	local ring = Instance.new("Frame")
	ring.Name = "UpgradePulseRing"
	ring.AnchorPoint = Vector2.new(0.5, 0.5)
	ring.Position = UDim2.fromOffset(offset.X, offset.Y)
	ring.Size = UDim2.fromOffset(24, 24)
	ring.BackgroundTransparency = 1
	ring.BorderSizePixel = 0
	ring.Active = false
	ring.Interactable = false
	ring.ZIndex = PULSE_RING_ZINDEX
	ring.Parent = canvas

	local corner = Instance.new("UICorner")
	corner.CornerRadius = UDim.new(1, 0)
	corner.Parent = ring

	local stroke = Instance.new("UIStroke")
	stroke.ApplyStrokeMode = Enum.ApplyStrokeMode.Border
	stroke.Color = palette.primary
	stroke.Thickness = if isMax then 6 else 4
	stroke.Transparency = 0.05
	stroke.Parent = ring

	TrackTemp(ring)

	local targetDiameter = if isMax then 210 else 148
	local duration = if isMax then 0.52 else 0.36
	local info = TweenInfo.new(duration, Enum.EasingStyle.Quad, Enum.EasingDirection.Out)
	local sizeTween = TrackTween(TweenService:Create(ring, info, {
		Size = UDim2.fromOffset(targetDiameter, targetDiameter),
	}))
	local strokeTween = TrackTween(TweenService:Create(stroke, info, {
		Thickness = 1,
		Transparency = 1,
	}))

	local currentGen = generation
	sizeTween.Completed:Once(function(): ()
		if generation == currentGen then
			DestroyTemp(ring)
		end
	end)
	sizeTween:Play()
	strokeTween:Play()
end

local function PlayBounce(target: GuiObject, peakScale: number, totalDuration: number): ()
	local scaleObj = target:FindFirstChild("UpgradeFeedbackScale")
	local uiScale: UIScale
	if scaleObj and scaleObj:IsA("UIScale") then
		uiScale = scaleObj
	else
		uiScale = Instance.new("UIScale")
		uiScale.Name = "UpgradeFeedbackScale"
		uiScale.Scale = 1
		uiScale.Parent = target
	end

	local state = bounceStates[target]
	if state then
		state.token += 1
		if state.tween then
			state.tween:Cancel()
			state.tween = nil
		end
	else
		state = { token = 1, tween = nil }
		bounceStates[target] = state
	end
	local token = state.token

	local upTween = TrackTween(TweenService:Create(
		uiScale,
		TweenInfo.new(totalDuration * 0.36, Enum.EasingStyle.Quad, Enum.EasingDirection.Out),
		{ Scale = peakScale }
	))
	state.tween = upTween
	upTween.Completed:Once(function(playbackState: Enum.PlaybackState): ()
		local current = bounceStates[target]
		if not current or current.token ~= token or playbackState ~= Enum.PlaybackState.Completed or not uiScale.Parent then
			return
		end
		local downTween = TrackTween(TweenService:Create(
			uiScale,
			TweenInfo.new(totalDuration * 0.64, Enum.EasingStyle.Back, Enum.EasingDirection.Out),
			{ Scale = 1 }
		))
		current.tween = downTween
		downTween.Completed:Once(function(): ()
			local latest = bounceStates[target]
			if latest and latest.token == token then
				latest.tween = nil
			end
		end)
		downTween:Play()
	end)
	upTween:Play()
end

local function PlayCardSweep(card: GuiObject): ()
	local overlay = Instance.new("Frame")
	overlay.Name = "UpgradeSweepOverlay"
	overlay.Size = UDim2.fromScale(1, 1)
	overlay.Position = UDim2.fromScale(0, 0)
	overlay.BackgroundColor3 = Color3.new(1, 1, 1)
	overlay.BackgroundTransparency = 0.25
	overlay.BorderSizePixel = 0
	overlay.ClipsDescendants = true
	overlay.Active = false
	overlay.Interactable = false
	overlay.ZIndex = card.ZIndex + 10
	overlay.Parent = card

	local corner = card:FindFirstChildOfClass("UICorner")
	if corner then
		corner:Clone().Parent = overlay
	end

	local gradient = Instance.new("UIGradient")
	gradient.Rotation = 25
	gradient.Transparency = NumberSequence.new({
		NumberSequenceKeypoint.new(0, 1),
		NumberSequenceKeypoint.new(0.42, 1),
		NumberSequenceKeypoint.new(0.5, 0.2),
		NumberSequenceKeypoint.new(0.58, 1),
		NumberSequenceKeypoint.new(1, 1),
	})
	gradient.Offset = Vector2.new(-1.2, 0)
	gradient.Parent = overlay

	TrackTemp(overlay)
	local currentGen = generation
	local tween = TrackTween(TweenService:Create(
		gradient,
		TweenInfo.new(0.55, Enum.EasingStyle.Quad, Enum.EasingDirection.InOut),
		{ Offset = Vector2.new(1.2, 0) }
	))
	tween.Completed:Once(function(): ()
		if generation == currentGen then
			DestroyTemp(overlay)
		end
	end)
	tween:Play()
end

local function PlayUpgradeSound(isMax: boolean, level: number?, maxLevel: number?): ()
	if isMax then
		GameSoundTool.Play("UIUpgradeMax")
		return
	end
	local sound = GameSoundTool.Play("UIUpgradeSuccess")
	if sound and level and maxLevel and maxLevel > 1 then
		local ratio = math.clamp((level - 1) / (maxLevel - 1), 0, 1)
		sound.PlaybackSpeed = sound.PlaybackSpeed * (1 + ratio * 0.18)
	end
end

function UpgradeFeedback.PlaySuccess(gui: ScreenGui?, options: SuccessOptions): ()
	local isMax = options.tier == "Max"
	local themeKey: FeedbackTheme = if isMax then "MaxGold" else (options.theme or "Coin")
	local palette = THEMES[themeKey]

	PlayUpgradeSound(isMax, options.level, options.maxLevel)

	-- 仅当调用方显式传入焦点控件时才在焦点处播放粒子、脉冲圆环与弹跳，不回退到卡片或按钮
	local focusTarget = options.focus
	if options.card and options.card.Parent then
		PlayBounce(options.card, if isMax then 1.11 else 1.06, if isMax then 0.34 else 0.24)
		if isMax then
			PlayCardSweep(options.card)
		end
	end
	if options.focus and options.focus ~= options.card and options.focus.Parent then
		PlayBounce(options.focus, if isMax then 1.18 else 1.12, if isMax then 0.34 else 0.24)
	end

	if not gui or not gui.Parent then
		return
	end
	local canvas, scaleObj = EnsureCanvas(gui)
	if not canvas then
		return
	end

	if options.button and options.button.Parent then
		EmitSparks(canvas, scaleObj, options.button, palette, isMax)
	end
	if focusTarget and focusTarget.Parent then
		EmitFocus(canvas, scaleObj, focusTarget, palette, isMax)
		PlayPulseRing(canvas, scaleObj, focusTarget, palette, isMax)
	end
end

function UpgradeFeedback.PlayFail(options: FailOptions): ()
	GameSoundTool.Play("UIUpgradeFail")
	local target = options.button
	if not target or not target.Parent then
		return
	end

	local state = shakeStates[target]
	if state then
		state.token += 1
		if state.tween then
			state.tween:Cancel()
			state.tween = nil
		end
		target.Position = state.basePosition
	else
		state = { basePosition = target.Position, token = 1, tween = nil }
		shakeStates[target] = state
	end
	local token = state.token
	local basePos = state.basePosition

	local function RunStep(stepIndex: number): ()
		local current = shakeStates[target]
		if not current or current.token ~= token or not target.Parent then
			return
		end
		if stepIndex > #SHAKE_OFFSETS then
			target.Position = basePos
			current.tween = nil
			return
		end
		local dx = SHAKE_OFFSETS[stepIndex]
		local goalPos = UDim2.new(basePos.X.Scale, basePos.X.Offset + dx, basePos.Y.Scale, basePos.Y.Offset)
		local tween = TrackTween(TweenService:Create(
			target,
			TweenInfo.new(SHAKE_STEP_SECONDS, Enum.EasingStyle.Quad, Enum.EasingDirection.Out),
			{ Position = goalPos }
		))
		current.tween = tween
		tween.Completed:Once(function(playbackState: Enum.PlaybackState): ()
			if playbackState == Enum.PlaybackState.Completed then
				RunStep(stepIndex + 1)
			end
		end)
		tween:Play()
	end

	RunStep(1)
end

function UpgradeFeedback.Clear(): ()
	generation += 1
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

	for _, entry in sparkPool do
		for _, emitter in entry.emitters do
			pcall(function(): () emitter:Clear() end)
		end
		entry.busyUntil = 0
	end
	for _, entry in focusPool do
		for _, emitter in entry.emitters do
			pcall(function(): () emitter:Clear() end)
		end
		entry.busyUntil = 0
	end

	for target, state in shakeStates do
		if state.tween then
			state.tween:Cancel()
		end
		if target.Parent then
			target.Position = state.basePosition
		end
	end
	table.clear(shakeStates)

	for target, state in bounceStates do
		if state.tween then
			state.tween:Cancel()
		end
		local scaleObj = target.Parent and target:FindFirstChild("UpgradeFeedbackScale")
		if scaleObj and scaleObj:IsA("UIScale") then
			scaleObj.Scale = 1
		end
	end
	table.clear(bounceStates)
end

return UpgradeFeedback
