-- 3D 画笔视图控制器：支持 BrushScale 缩放、手腕涂抹摆动、顺笔拖曳与笔尖颜料流动/飞溅特效
--!strict
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local Shared = ReplicatedStorage.Scripts.Shared
local ModelTemplates = require(Shared.ModelTemplates)
local Config = require(Shared.GameConfig)

local PaintBrush3DView = {}
PaintBrush3DView.__index = PaintBrush3DView

local VISUAL_FOLDER_NAME = "PaintBrushVisuals"
local DEFAULT_BRUSH_SCALE = 0.48
local DEFAULT_HOVER_LIFT = 0.22
local DEFAULT_PRESS_OFFSET = 0.02
local DEFAULT_REST_TILT_DEG = 52
local DEFAULT_PRESSED_TILT_DEG = 62
local DEFAULT_SWAY_STRENGTH = 0.65
local DEFAULT_SWAY_FREQUENCY = 15.0
local DEFAULT_SMEAR_ROLL_DEG = 10.0
local MAX_DRAG_RAD = math.rad(14)
local TIP_CORE_YELLOW = Color3.fromRGB(255, 224, 56)

export type Controller = typeof(setmetatable({} :: {
	name: string,
	templateName: string,
	style: Config.RuneTotemBrush,
	scaleMultiplier: number,
	remote: boolean,
	model: Model?,
	tipLocalOffset: CFrame,
	tipLight: PointLight?,
	baseLightBrightness: number,
	baseLightRange: number,
	tipBillboard: BillboardGui?,
	baseBillboardSize: UDim2,
	glowCore: Frame?,
	baseCoreTransparency: number,
	tipSparkles: ParticleEmitter?,
	flowTrail: Trail?,
	inkDrops: ParticleEmitter?,
	visible: boolean,
	pressed: boolean,
	pinContact: boolean?,
	targetTip: Vector3?,
	targetNormal: Vector3?,
	smoothedTip: Vector3?,
	smoothedNormal: Vector3?,
	prevSmoothedTip: Vector3?,
	renderedTipWorld: Vector3?,
	smoothedVel: Vector3,
	viewRight: Vector3?,
	viewUp: Vector3?,
	currentLift: number,
	currentTiltDeg: number,
	currentTwistRad: number,
	swayPhase: number,
	glowStarted: number?,
	rangeRingRadius: number?,
}, PaintBrush3DView))

local function GetVisualFolder(): Folder
	local existing = workspace:FindFirstChild(VISUAL_FOLDER_NAME)
	if existing and existing:IsA("Folder") then
		return existing
	end
	local folder = Instance.new("Folder")
	folder.Name = VISUAL_FOLDER_NAME
	folder.Archivable = false
	folder.Parent = workspace
	return folder
end

local function ReadNumberAttr(inst: Instance, attrName: string, fallback: number): number
	local value = inst:GetAttribute(attrName)
	if typeof(value) == "number" and value == value and math.abs(value) ~= math.huge then
		return value
	end
	return fallback
end

local function SafeUnit(vec: Vector3, fallback: Vector3): Vector3
	if vec.Magnitude > 1e-5 then
		return vec.Unit
	end
	return fallback
end

local function ApplyFlowTrailTuning(trail: Trail, color: Color3, coreColor: Color3): ()
	-- 在运行期轻量化调优画笔自带拖尾并跟随图腾色，不改动共享包资产模板
	trail.Lifetime = 0.09
	trail.LightEmission = 0.45
	trail.Color = ColorSequence.new({
		ColorSequenceKeypoint.new(0, coreColor),
		ColorSequenceKeypoint.new(0.45, color),
		ColorSequenceKeypoint.new(1, color),
	})
	trail.Transparency = NumberSequence.new({
		NumberSequenceKeypoint.new(0, 0.42),
		NumberSequenceKeypoint.new(0.55, 0.72),
		NumberSequenceKeypoint.new(1, 1),
	})
	trail.WidthScale = NumberSequence.new({
		NumberSequenceKeypoint.new(0, 0.65),
		NumberSequenceKeypoint.new(0.6, 0.35),
		NumberSequenceKeypoint.new(1, 0),
	})
end

local function ApplyStyle(self: Controller): ()
	local color = self.style.color
	local coreColor = color:Lerp(Color3.new(1, 1, 1), 0.3)
	local inkColor = ColorSequence.new(color)
	if self.tipLight then self.tipLight.Color = color end
	if self.glowCore then self.glowCore.BackgroundColor3 = TIP_CORE_YELLOW end
	if self.tipSparkles then self.tipSparkles.Color = ColorSequence.new(coreColor, color) end
	if self.flowTrail then ApplyFlowTrailTuning(self.flowTrail, color, coreColor) end
	if self.inkDrops then self.inkDrops.Color = inkColor end
end

local function EnsureModel(self: Controller): Model?
	if self.model then
		return self.model
	end
	local template = ModelTemplates.FindEffect(self.templateName) or ModelTemplates.FindEffect("PaintBrush")
	if not template then
		return nil
	end
	local clone = template:Clone()
	clone.Name = self.name
	clone.Archivable = false
	local brushScale = math.clamp(ReadNumberAttr(clone, "BrushScale", DEFAULT_BRUSH_SCALE) * self.scaleMultiplier, 0.15, 4.0)
	if math.abs(brushScale - 1) > 1e-3 then
		clone:ScaleTo(brushScale)
	end
	for _, desc in clone:GetDescendants() do
		if desc:IsA("BasePart") then
			desc.Anchored = true
			desc.CanCollide = false
			desc.CanQuery = false
			desc.CanTouch = false
			desc.CastShadow = false
		end
	end

	local tipAttachment = clone:FindFirstChild("TipAttachment", true)
	if tipAttachment and tipAttachment:IsA("Attachment") then
		self.tipLocalOffset = clone:GetPivot():ToObjectSpace(tipAttachment.WorldCFrame)
		local light = tipAttachment:FindFirstChild("TipPointLight")
		if light and light:IsA("PointLight") then
			self.tipLight = light
			self.baseLightBrightness = light.Brightness
			self.baseLightRange = light.Range
		end
		local billboard = tipAttachment:FindFirstChild("TipGlowBillboard")
		if billboard and billboard:IsA("BillboardGui") then
			self.tipBillboard = billboard
			self.baseBillboardSize = billboard.Size
			local core = billboard:FindFirstChild("GlowCore")
			if core and core:IsA("Frame") then
				self.glowCore = core
				self.baseCoreTransparency = core.BackgroundTransparency
			end
		end
		local sparkles = tipAttachment:FindFirstChild("TipSparkles")
		if sparkles and sparkles:IsA("ParticleEmitter") then
			sparkles.Enabled = false
			self.tipSparkles = sparkles
		end
		local flowTrail = tipAttachment:FindFirstChild("PaintFlowTrail")
		if flowTrail and flowTrail:IsA("Trail") then
			flowTrail.Enabled = false
			self.flowTrail = flowTrail
		end
		local inkDrops = tipAttachment:FindFirstChild("TipInkDrops")
		if inkDrops and inkDrops:IsA("ParticleEmitter") then
			inkDrops.Enabled = false
			inkDrops.Rate = 0
			self.inkDrops = inkDrops
		end
	else
		self.tipLocalOffset = CFrame.identity
	end

	self.model = clone
	ApplyStyle(self)
	return clone
end

local function SetStrokeFlowEnabled(self: Controller, active: boolean, speed: number): ()
	if self.flowTrail then
		if active then
			if not self.flowTrail.Enabled then
				self.flowTrail:Clear()
				self.flowTrail.Enabled = true
			end
		elseif self.flowTrail.Enabled then
			self.flowTrail.Enabled = false
		end
	end
	if self.inkDrops then
		if active and self.remote then
			self.inkDrops.Enabled = true
			self.inkDrops.Rate = math.clamp(10 + speed * 4.5, 10, 48)
		else
			self.inkDrops.Enabled = false
			self.inkDrops.Rate = 0
		end
	end
end

local function SetVisualAttached(self: Controller, attached: boolean): ()
	local model = self.model
	if not model then
		return
	end
	if attached then
		local folder = GetVisualFolder()
		if model.Parent ~= folder then
			model.Parent = folder
		end
		if self.tipLight then
			self.tipLight.Enabled = true
		end
		if self.tipBillboard then
			self.tipBillboard.Enabled = self.remote or self.rangeRingRadius == nil
		end
	else
		self.renderedTipWorld = nil
		SetStrokeFlowEnabled(self, false, 0)
		if self.flowTrail then
			self.flowTrail:Clear()
		end
		if self.tipLight then
			self.tipLight.Enabled = false
		end
		if self.tipBillboard then
			self.tipBillboard.Enabled = false
		end
		if model.Parent ~= nil then
			model.Parent = nil
		end
	end
end

function PaintBrush3DView.new(name: string, style: Config.RuneTotemBrush, scaleMultiplier: number?, templateName: string?): Controller
	local resolvedScale = math.clamp(scaleMultiplier or 1, 0.25, 4.0)
	local resolvedTemplate = if templateName and templateName ~= "" then templateName else "PaintBrush"
	local self = setmetatable({
		name = name,
		templateName = resolvedTemplate,
		style = style,
		scaleMultiplier = resolvedScale,
		remote = false,
		model = nil,
		tipLocalOffset = CFrame.identity,
		tipLight = nil,
		baseLightBrightness = 0.55,
		baseLightRange = 3.2,
		tipBillboard = nil,
		baseBillboardSize = UDim2.fromScale(0.32, 0.32),
		glowCore = nil,
		baseCoreTransparency = 0.52,
		tipSparkles = nil,
		flowTrail = nil,
		inkDrops = nil,
		visible = false,
		pressed = false,
		targetTip = nil,
		targetNormal = nil,
		smoothedTip = nil,
		smoothedNormal = nil,
		prevSmoothedTip = nil,
		renderedTipWorld = nil,
		smoothedVel = Vector3.zero,
		viewRight = nil,
		viewUp = nil,
		currentLift = DEFAULT_HOVER_LIFT * resolvedScale,
		currentTiltDeg = DEFAULT_REST_TILT_DEG,
		currentTwistRad = 0,
		swayPhase = 0,
		glowStarted = nil,
		rangeRingRadius = nil,
	}, PaintBrush3DView)
	EnsureModel(self)
	return self
end

function PaintBrush3DView.SetRangeRingRadius(self: Controller, radiusStuds: number?): ()
	-- 范围圈已改由 PaintEffects2D 的 2D 屏幕投影模板渲染，此处仅保留接口与半径记录兼容旧调用
	if typeof(radiusStuds) == "number" and radiusStuds > 0 and radiusStuds == radiusStuds and math.abs(radiusStuds) ~= math.huge then
		self.rangeRingRadius = radiusStuds
	else
		self.rangeRingRadius = nil
	end
end

function PaintBrush3DView.SetTemplateName(self: Controller, templateName: string?): ()
	local resolved = if templateName and templateName ~= "" then templateName else "PaintBrush"
	if self.templateName == resolved then
		return
	end
	self.templateName = resolved
	if self.model then
		local wasAttached = self.model.Parent ~= nil
		self.model:Destroy()
		self.model = nil
		self.tipLight = nil
		self.tipBillboard = nil
		self.glowCore = nil
		self.tipSparkles = nil
		self.flowTrail = nil
		self.inkDrops = nil
		EnsureModel(self)
		if not wasAttached and self.model then
			self.model.Parent = nil
		end
	end
end

function PaintBrush3DView.SetScaleMultiplier(self: Controller, scaleMultiplier: number): ()
	local nextScale = math.clamp(scaleMultiplier, 0.25, 4.0)
	if math.abs(self.scaleMultiplier - nextScale) < 1e-3 then
		return
	end
	self.scaleMultiplier = nextScale
	self.currentLift = DEFAULT_HOVER_LIFT * nextScale
	if self.model then
		local wasAttached = self.model.Parent ~= nil
		self.model:Destroy()
		self.model = nil
		self.tipLight = nil
		self.tipBillboard = nil
		self.glowCore = nil
		self.tipSparkles = nil
		self.flowTrail = nil
		self.inkDrops = nil
		EnsureModel(self)
		if not wasAttached and self.model then
			self.model.Parent = nil
		end
	end
end

function PaintBrush3DView.SetStyle(self: Controller, style: Config.RuneTotemBrush): ()
	if self.style == style then return end
	self.style = style
	self.glowStarted = nil
	if self.tipSparkles then self.tipSparkles:Clear() end
	if self.flowTrail then self.flowTrail:Clear() end
	if self.inkDrops then self.inkDrops:Clear() end
	ApplyStyle(self)
end

function PaintBrush3DView.SetLocalState(
	self: Controller,
	tipWorld: Vector3?,
	surfaceNormal: Vector3?,
	pressed: boolean,
	visible: boolean,
	viewRight: Vector3?,
	viewUp: Vector3?,
	pinContact: boolean?
): ()
	self.remote = false
	self.pinContact = pinContact == true and pressed
	self.viewRight = viewRight
	self.viewUp = viewUp
	if not visible or not tipWorld then
		self:Hide()
		return
	end
	local normal = if surfaceNormal then SafeUnit(surfaceNormal, Vector3.yAxis) else Vector3.yAxis
	if not self.visible then
		self.smoothedTip = tipWorld
		self.prevSmoothedTip = tipWorld
		self.smoothedNormal = normal
		self.smoothedVel = Vector3.zero
		self.currentTwistRad = 0
		if self.flowTrail then
			self.flowTrail:Clear()
		end
	end
	self.visible = true
	self.pressed = pressed
	self.targetTip = tipWorld
	self.targetNormal = normal
end

function PaintBrush3DView.SetRemoteState(
	self: Controller,
	tipWorld: Vector3?,
	surfaceNormal: Vector3?,
	pressed: boolean,
	visible: boolean,
	glow: boolean?
): ()
	self.remote = true
	self.pinContact = false
	self.viewRight = nil
	self.viewUp = nil
	if not visible or not tipWorld then
		self:Hide()
		return
	end
	local normal = if surfaceNormal then SafeUnit(surfaceNormal, Vector3.yAxis) else Vector3.yAxis
	if not self.visible then
		self.smoothedTip = tipWorld
		self.prevSmoothedTip = tipWorld
		self.smoothedNormal = normal
		self.smoothedVel = Vector3.zero
		self.currentTwistRad = 0
		if self.flowTrail then
			self.flowTrail:Clear()
		end
	end
	self.visible = true
	self.pressed = pressed
	self.targetTip = tipWorld
	self.targetNormal = normal
	if glow then
		self:TriggerGlow()
	end
end

function PaintBrush3DView.TriggerGlow(self: Controller): boolean
	if self.style.pulseSeconds <= 0 or self.style.pulseIntensity <= 0 then return false end
	self.glowStarted = os.clock()
	if self.visible then
		if self.tipSparkles then
			self.tipSparkles:Emit(if self.remote then 2 else 1)
		end
		if self.remote and self.inkDrops then
			self.inkDrops:Emit(3)
		end
	end
	return true
end

function PaintBrush3DView.Hide(self: Controller): ()
	if not self.visible and (not self.model or self.model.Parent == nil) then
		return
	end
	self.visible = false
	self.pressed = false
	self.targetTip = nil
	self.targetNormal = nil
	self.smoothedTip = nil
	self.smoothedNormal = nil
	self.prevSmoothedTip = nil
	self.renderedTipWorld = nil
	self.smoothedVel = Vector3.zero
	self.currentTwistRad = 0
	self.glowStarted = nil
	SetVisualAttached(self, false)
end

function PaintBrush3DView.GetTipWorldPosition(self: Controller): Vector3?
	if not self.visible then
		return nil
	end
	return self.renderedTipWorld or self.targetTip
end

local function UpdateGlowVisual(self: Controller, now: number): ()
	local started = self.glowStarted
	local pulse = 0
	if started then
		local alpha = (now - started) / self.style.pulseSeconds
		if alpha >= 0 and alpha < 1 then
			pulse = self.style.pulseIntensity * (1 - alpha) ^ 2
		else
			self.glowStarted = nil
		end
	end

	if self.tipLight then
		self.tipLight.Brightness = self.baseLightBrightness + 1.4 * pulse
		self.tipLight.Range = self.baseLightRange + 1.6 * pulse
	end
	if self.tipBillboard then
		local base = self.baseBillboardSize
		local scaleBoost = if self.pinContact then 1 else 1 + 0.75 * pulse
		self.tipBillboard.Size = UDim2.new(
			base.X.Scale * scaleBoost,
			base.X.Offset * scaleBoost,
			base.Y.Scale * scaleBoost,
			base.Y.Offset * scaleBoost
		)
	end
	if self.glowCore then
		self.glowCore.BackgroundTransparency = math.clamp(self.baseCoreTransparency - 0.4 * pulse, 0.05, 1)
	end
end

function PaintBrush3DView.Step(self: Controller, dt: number): ()
	if not self.visible or not self.targetTip or not self.targetNormal then
		SetVisualAttached(self, false)
		return
	end
	local model = EnsureModel(self)
	if not model then
		return
	end
	SetVisualAttached(self, true)

	local safeDt = math.clamp(dt, 1 / 240, 0.1)
	local scaleMult = self.scaleMultiplier
	local hoverLift = ReadNumberAttr(model, "HoverLift", DEFAULT_HOVER_LIFT) * scaleMult
	local pressOffset = ReadNumberAttr(model, "PressOffset", DEFAULT_PRESS_OFFSET) * scaleMult
	local restTiltDeg = math.max(ReadNumberAttr(model, "RestTiltDeg", DEFAULT_REST_TILT_DEG), DEFAULT_REST_TILT_DEG)
	local pressedTiltDeg = math.max(ReadNumberAttr(model, "PressedTiltDeg", DEFAULT_PRESSED_TILT_DEG), DEFAULT_PRESSED_TILT_DEG)
	local swayStrength = math.max(0, ReadNumberAttr(model, "SwayStrength", DEFAULT_SWAY_STRENGTH))
	local swayFrequency = math.max(0, ReadNumberAttr(model, "SwayFrequency", DEFAULT_SWAY_FREQUENCY))
	local smearRollDeg = math.max(0, ReadNumberAttr(model, "SmearRollDeg", DEFAULT_SMEAR_ROLL_DEG))

	local targetTip = self.targetTip
	local targetNormal = self.targetNormal
	local prevTip = self.smoothedTip or targetTip
	local prevNormal = self.smoothedNormal or targetNormal

	if self.remote then
		local remoteAlpha = 1 - math.exp(-safeDt * 18)
		self.smoothedTip = prevTip:Lerp(targetTip, remoteAlpha)
		self.smoothedNormal = SafeUnit(prevNormal:Lerp(targetNormal, remoteAlpha), targetNormal)
	else
		local localRate = if self.pressed then 42 else 26
		local localAlpha = 1 - math.exp(-safeDt * localRate)
		-- 白膜已在输入层限速和平滑，二次追随会让笔尖落后于墨迹。
		self.smoothedTip = if self.pinContact then targetTip else prevTip:Lerp(targetTip, localAlpha)
		self.smoothedNormal = SafeUnit(prevNormal:Lerp(targetNormal, localAlpha), targetNormal)
	end

	local smoothedTip = self.smoothedTip :: Vector3
	local surfaceNormal = self.smoothedNormal :: Vector3

	-- 结合视角朝向与表面法线，避免画笔跨越白膜左右肩时发生大角度左右翻转
	local baseAxis: Vector3
	local leanHint: Vector3
	if self.viewRight and self.viewUp then
		local towardViewer = SafeUnit(self.viewRight:Cross(self.viewUp), surfaceNormal)
		baseAxis = SafeUnit(surfaceNormal * 0.30 + towardViewer * 0.70, surfaceNormal)
		leanHint = self.viewRight * 0.90 + self.viewUp * 0.44
	else
		baseAxis = SafeUnit(surfaceNormal * 0.45 + Vector3.yAxis * 0.55, surfaceNormal)
		local fallbackSide = if math.abs(baseAxis:Dot(Vector3.yAxis)) < 0.92
			then Vector3.yAxis:Cross(baseAxis).Unit
			else Vector3.xAxis
		leanHint = fallbackSide * 0.85 + Vector3.yAxis * 0.45
	end

	local goalLift = if self.pressed then pressOffset else hoverLift
	local goalTilt = if self.pressed then pressedTiltDeg else restTiltDeg
	if self.pinContact then
		goalTilt = math.clamp(goalTilt, 50, 72)
	end
	local poseAlpha = 1 - math.exp(-safeDt * (if self.pinContact then 32 else 20))
	self.currentLift += (goalLift - self.currentLift) * poseAlpha
	self.currentTiltDeg += (goalTilt - self.currentTiltDeg) * poseAlpha

	local previousFrameTip = self.prevSmoothedTip or smoothedTip
	local rawVel = (smoothedTip - previousFrameTip) / safeDt
	self.prevSmoothedTip = smoothedTip
	local tangentVel = rawVel - surfaceNormal * rawVel:Dot(surfaceNormal)
	local velAlpha = 1 - math.exp(-safeDt * 28)
	self.smoothedVel = self.smoothedVel:Lerp(tangentVel, velAlpha)

	local speed = math.min(self.smoothedVel.Magnitude, 18)
	local leanTangent = leanHint - baseAxis * leanHint:Dot(baseAxis)
	if leanTangent.Magnitude < 1e-4 then
		local alt = if math.abs(baseAxis:Dot(Vector3.xAxis)) < 0.9 then Vector3.xAxis else Vector3.zAxis
		leanTangent = (alt - baseAxis * alt:Dot(baseAxis)).Unit
	else
		leanTangent = leanTangent.Unit
	end

	local tiltRad = math.rad(math.clamp(self.currentTiltDeg, 0, 80))
	local tiltedAxis = SafeUnit(baseAxis * math.cos(tiltRad) + leanTangent * math.sin(tiltRad), baseAxis)

	local finalAxis = tiltedAxis
	local pressCadence = 0
	local targetTwist = 0
	if self.pressed and speed > 0.08 and swayStrength > 0 then
		local moveWeight = math.clamp(speed / 5.5, 0, 1)
		self.swayPhase += safeDt * swayFrequency * (0.45 + 0.55 * moveWeight)
		local velDir = self.smoothedVel.Unit
		local perpDir = SafeUnit(baseAxis:Cross(velDir), leanTangent)
		local dragAngle = math.min(MAX_DRAG_RAD, math.rad(speed * 2.0) * swayStrength)
		local sweepWave = math.sin(self.swayPhase)
		local sweepAngle = sweepWave * math.rad(smearRollDeg) * moveWeight * swayStrength
		local swayTangent = -velDir * math.tan(dragAngle) + perpDir * math.tan(sweepAngle)
		finalAxis = SafeUnit(tiltedAxis + swayTangent, tiltedAxis)
		pressCadence = -math.abs(math.cos(self.swayPhase)) * 0.025 * scaleMult * moveWeight
		targetTwist = sweepWave * math.rad(smearRollDeg * 0.75) * moveWeight * swayStrength
	end

	self.currentTwistRad += (targetTwist - self.currentTwistRad) * (1 - math.exp(-safeDt * 18))

	local orthoSide = SafeUnit(baseAxis:Cross(leanTangent), Vector3.zAxis)
	local rightVec = SafeUnit(finalAxis:Cross(orthoSide), leanTangent)
	local lookVec = SafeUnit(rightVec:Cross(finalAxis), orthoSide)
	local liftAxis = surfaceNormal
	if not self.remote then
		local camera = workspace.CurrentCamera
		if camera then
			local towardCam = camera.CFrame.Position - smoothedTip
			if towardCam.Magnitude > 1e-4 then
				liftAxis = towardCam.Unit
			end
		end
	end
	local tipPosition = if self.pinContact then targetTip else smoothedTip + liftAxis * math.max(0, self.currentLift + pressCadence)
	local targetTipCFrame = CFrame.fromMatrix(tipPosition, rightVec, finalAxis, lookVec) * CFrame.Angles(0, self.currentTwistRad, 0)

	model:PivotTo(targetTipCFrame * self.tipLocalOffset:Inverse())
	self.renderedTipWorld = tipPosition
	SetStrokeFlowEnabled(self, self.pressed, speed)
	UpdateGlowVisual(self, os.clock())
end

function PaintBrush3DView.Destroy(self: Controller): ()
	self:Hide()
	if self.model then
		self.model:Destroy()
		self.model = nil
	end
end

return PaintBrush3DView
