-- 第一人称统一世界交互控制器：整机包围盒表面距离、准星优先/身前兜底、单 Highlight 轮廓与跨端 HUD 卡片
--!strict
local GuiService = game:GetService("GuiService")
local Players = game:GetService("Players")
local ProximityPromptService = game:GetService("ProximityPromptService")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")
local TweenService = game:GetService("TweenService")
local UserInputService = game:GetService("UserInputService")

local TranslationTool = require(ReplicatedStorage.Core.Scripts.Client.TranslationTool)
local Shared = ReplicatedStorage.Scripts.Shared
local Config = require(Shared.GameConfig)
local GameSoundTool = require(Shared.GameSoundTool)
local GameTexts = require(Shared.GameTexts)
local Lifecycle = require(Shared.LifecycleTool)
local UIManager = require(script.Parent.UIManager)
local GameScreenGuiManager = require(script.Parent.UIManager.GameScreenGuiManager)

local FirstPersonInteractionController = {}
FirstPersonInteractionController.__index = FirstPersonInteractionController

export type TargetKind = "Station" | "Item" | "Shop" | "Stand" | "Ritual"

export type TargetState = {
	signature: string,
	actionText: string,
	objectText: string,
	holdDuration: number,
	keyCode: Enum.KeyCode?,
	gamepadKeyCode: Enum.KeyCode?,
}

export type TargetEntry = {
	id: string,
	kind: TargetKind,
	targetInstance: Instance,
	anchorPosition: () -> Vector3,
	maxDistance: number,
	fallbackDistance: number?,
	getState: () -> TargetState?,
	onTrigger: () -> (),
	onHoldChanged: ((boolean) -> ())?,
}

export type Options = {
	ui: GameScreenGuiManager.Manager,
	isSuppressed: () -> boolean,
	isGuiVisible: () -> boolean,
	isGuidedTarget: ((id: string, kind: TargetKind, targetInstance: Instance) -> boolean)?,
}

type RegisteredEntry = {
	entry: TargetEntry,
	cachedCF: CFrame?,
	cachedSize: Vector3?,
	cacheTime: number,
}

type FocusInfo = {
	reg: RegisteredEntry,
	state: TargetState,
	score: number,
	isDirectHit: boolean,
}

type HoldInfo = {
	id: string,
	signature: string,
	duration: number,
	startedAt: number,
	entry: TargetEntry,
	source: "Keyboard" | "Gamepad" | "Touch",
	touchInput: InputObject?,
}

export type Controller = typeof(setmetatable(
	{} :: {
		ui: GameScreenGuiManager.Manager,
		isSuppressed: () -> boolean,
		isGuiVisible: () -> boolean,
		isGuidedTarget: ((id: string, kind: TargetKind, targetInstance: Instance) -> boolean)?,
		scope: Lifecycle.Lifecycle,
		promptFrame: Frame?,
		promptScale: UIScale?,
		circleRoot: Frame?,
		circleScale: UIScale?,
		circleStroke: UIStroke?,
		flashOverlay: Frame?,
		guidePulseRing: Frame?,
		guidePulseScale: UIScale?,
		guidePulseStroke: UIStroke?,
		triggerButton: TextButton?,
		keyText: TextLabel?,
		actionText: TextLabel?,
		objectText: TextLabel?,
		ringProgress: Frame?,
		rightRingGradient: UIGradient?,
		leftRingGradient: UIGradient?,
		desktopPosition: UDim2,
		touchPosition: UDim2,
		desktopScale: number,
		touchScale: number,
		highlight: Highlight?,
		highlightTarget: Instance?,
		rayParams: RaycastParams,
		previousPromptsEnabled: boolean,
		lastInputKind: string,
		lastKeyLabel: string,
		lastTouchMode: boolean?,
		lastActionText: string,
		lastObjectText: string,
		lastRingProgress: number,
		feedbackTweens: { Tween },
		feedbackUntil: number,
		pendingVisualHideAt: number,
		guidePulsePhase: number,
		lastStepAt: number,
		lastGuidedState: boolean,
		lastHoldActive: boolean,
		destroyed: boolean,
	},
	FirstPersonInteractionController
))

local RenderStepKey = "DemonShopFirstPersonInteraction"
local FirstPersonZoomThreshold = 1.0
local InputReleaseGraceSeconds = 0.1
local StaticBoundsRefreshSeconds = 2.0
local CloseOmniItemDistance = 2.8
local CIRCLE_BG_IDLE = Color3.fromRGB(28, 18, 44)
local CIRCLE_BG_PRESS = Color3.fromRGB(46, 30, 72)
local CIRCLE_STROKE_IDLE = Color3.fromRGB(255, 214, 112)
local CIRCLE_STROKE_GUIDE = Color3.fromRGB(255, 228, 120)
local CIRCLE_STROKE_IDLE_TRANS = 0.25
local CIRCLE_STROKE_GUIDE_TRANS = 0.05
local GUIDE_PULSE_SPEED = 1.15
local FEEDBACK_COMPLETE_HOLD = 0.24
local FEEDBACK_HIDE_GRACE = 0.18

local KeyDisplayNames: { [Enum.KeyCode]: string } = {
	[Enum.KeyCode.E] = "E",
	[Enum.KeyCode.F] = "F",
	[Enum.KeyCode.Q] = "Q",
	[Enum.KeyCode.R] = "R",
	[Enum.KeyCode.ButtonX] = "X",
	[Enum.KeyCode.ButtonY] = "Y",
	[Enum.KeyCode.ButtonA] = "A",
	[Enum.KeyCode.ButtonB] = "B",
}

local registry: { [string]: RegisteredEntry } = {}
local activeController: Controller? = nil
local currentFocus: FocusInfo? = nil
local currentHold: HoldInfo? = nil
local suppressInputUntil = 0
local focusLockedAt = 0

local localPlayer = Players.LocalPlayer

local function IsFirstPersonActive(): boolean
	local camera = workspace.CurrentCamera
	if not camera or camera.CameraType ~= Enum.CameraType.Custom then
		return false
	end
	if localPlayer and localPlayer.CameraMode == Enum.CameraMode.LockFirstPerson then
		return true
	end
	return (camera.CFrame.Position - camera.Focus.Position).Magnitude < FirstPersonZoomThreshold
end

local function GetBounds(reg: RegisteredEntry, now: number): (CFrame?, Vector3?)
	local target = reg.entry.targetInstance
	if not target or not target.Parent then
		return nil, nil
	end
	if reg.entry.kind ~= "Item" and reg.cachedCF and reg.cachedSize and (now - reg.cacheTime) < StaticBoundsRefreshSeconds then
		return reg.cachedCF, reg.cachedSize
	end
	local cf: CFrame? = nil
	local size: Vector3? = nil
	if target:IsA("BasePart") then
		cf = target.CFrame
		size = target.Size
	elseif target:IsA("Model") then
		local ok, boxCF, boxSize = pcall(function(): (CFrame, Vector3)
			return target:GetBoundingBox()
		end)
		if ok then
			cf = boxCF
			size = boxSize
		end
	end
	if cf and size and reg.entry.kind ~= "Item" then
		reg.cachedCF = cf
		reg.cachedSize = size
		reg.cacheTime = now
	end
	return cf, size
end

local function ClosestPointOnOBB(point: Vector3, boxCF: CFrame, boxSize: Vector3): Vector3
	local localPos = boxCF:PointToObjectSpace(point)
	local half = boxSize * 0.5
	local clamped = Vector3.new(
		math.clamp(localPos.X, -half.X, half.X),
		math.clamp(localPos.Y, -half.Y, half.Y),
		math.clamp(localPos.Z, -half.Z, half.Z)
	)
	return boxCF:PointToWorldSpace(clamped)
end

local function MeasureSurfaceDistance(reg: RegisteredEntry, point: Vector3, now: number): (number, Vector3)
	local anchor = reg.entry.anchorPosition()
	local boxCF, boxSize = GetBounds(reg, now)
	if not boxCF or not boxSize then
		return (point - anchor).Magnitude, anchor
	end
	local closest = ClosestPointOnOBB(point, boxCF, boxSize)
	local surfaceDist = (point - closest).Magnitude
	local anchorDist = (point - anchor).Magnitude
	if anchorDist < surfaceDist then
		return anchorDist, anchor
	end
	return surfaceDist, closest
end

local function FindRegisteredFromHit(hitInstance: Instance): RegisteredEntry?
	local current: Instance? = hitInstance
	while current and current ~= workspace do
		for _, reg in registry do
			local target = reg.entry.targetInstance
			if target == current then
				return reg
			end
		end
		current = current.Parent
	end
	return nil
end

local function HasOtherEnabledHighlight(target: Instance, ownHighlight: Highlight?): boolean
	if target:IsA("Highlight") and target ~= ownHighlight and target.Enabled then
		return true
	end
	for _, desc in target:GetDescendants() do
		if desc:IsA("Highlight") and desc ~= ownHighlight and desc.Enabled then
			return true
		end
	end
	return false
end

local function CancelFeedbackTweens(self: Controller): ()
	for _, tween in self.feedbackTweens do
		tween:Cancel()
	end
	table.clear(self.feedbackTweens)
end

local function TrackFeedbackTween(self: Controller, tween: Tween): ()
	table.insert(self.feedbackTweens, tween)
	tween.Completed:Connect(function(): ()
		local idx = table.find(self.feedbackTweens, tween)
		if idx then
			table.remove(self.feedbackTweens, idx)
		end
	end)
end

local function ApplyIdleCircleVisual(self: Controller): ()
	if self.circleRoot then
		self.circleRoot.BackgroundColor3 = CIRCLE_BG_IDLE
	end
	if self.circleStroke then
		self.circleStroke.Color = CIRCLE_STROKE_IDLE
		self.circleStroke.Transparency = CIRCLE_STROKE_IDLE_TRANS
	end
end

local function PlayPressFeedback(self: Controller): ()
	CancelFeedbackTweens(self)
	if self.circleRoot then
		self.circleRoot.BackgroundColor3 = CIRCLE_BG_PRESS
	end
	if self.circleStroke then
		self.circleStroke.Color = CIRCLE_STROKE_GUIDE
		self.circleStroke.Transparency = 0.02
	end
	if self.circleScale then
		local t = TweenService:Create(
			self.circleScale,
			TweenInfo.new(0.07, Enum.EasingStyle.Quad, Enum.EasingDirection.Out),
			{ Scale = 0.92 }
		)
		TrackFeedbackTween(self, t)
		t:Play()
	end
	GameSoundTool.Play("UIClick", nil, 0.55)
end

local function PlayCancelFeedback(self: Controller): ()
	CancelFeedbackTweens(self)
	if self.circleRoot then
		self.circleRoot.BackgroundColor3 = CIRCLE_BG_IDLE
	end
	if self.circleStroke then
		self.circleStroke.Color = if self.lastGuidedState then CIRCLE_STROKE_GUIDE else CIRCLE_STROKE_IDLE
		self.circleStroke.Transparency = if self.lastGuidedState then CIRCLE_STROKE_GUIDE_TRANS else CIRCLE_STROKE_IDLE_TRANS
	end
	if self.circleScale then
		local t = TweenService:Create(
			self.circleScale,
			TweenInfo.new(0.14, Enum.EasingStyle.Back, Enum.EasingDirection.Out),
			{ Scale = 1.0 }
		)
		TrackFeedbackTween(self, t)
		t:Play()
	end
end

local function PlayCompleteFeedback(self: Controller, isHoldComplete: boolean): ()
	CancelFeedbackTweens(self)
	local now = os.clock()
	self.feedbackUntil = now + FEEDBACK_COMPLETE_HOLD
	self.pendingVisualHideAt = now + FEEDBACK_HIDE_GRACE
	if self.circleRoot then
		self.circleRoot.BackgroundColor3 = CIRCLE_BG_PRESS
	end
	if self.circleStroke then
		self.circleStroke.Color = CIRCLE_STROKE_GUIDE
		self.circleStroke.Transparency = 0
	end
	if self.circleScale then
		self.circleScale.Scale = 1.16
		local scaleTween = TweenService:Create(
			self.circleScale,
			TweenInfo.new(0.22, Enum.EasingStyle.Back, Enum.EasingDirection.Out),
			{ Scale = 1.0 }
		)
		TrackFeedbackTween(self, scaleTween)
		scaleTween:Play()
	end
	if self.flashOverlay then
		self.flashOverlay.BackgroundTransparency = 0.2
		local flashTween = TweenService:Create(
			self.flashOverlay,
			TweenInfo.new(0.22, Enum.EasingStyle.Quad, Enum.EasingDirection.Out),
			{ BackgroundTransparency = 1.0 }
		)
		TrackFeedbackTween(self, flashTween)
		flashTween:Play()
	end
	if isHoldComplete then
		GameSoundTool.Play("UIInteractConfirm", nil, 0.85)
	else
		GameSoundTool.Play("UIClick", nil, 0.7)
	end
end

local function ClearHold(notify: boolean): ()
	local hold = currentHold
	if not hold then
		return
	end
	currentHold = nil
	suppressInputUntil = os.clock() + InputReleaseGraceSeconds
	if notify and hold.entry.onHoldChanged then
		hold.entry.onHoldChanged(false)
	end
	local active = activeController
	if active and not active.destroyed then
		PlayCancelFeedback(active)
	end
end

local function SetHighlightTarget(self: Controller, target: Instance?): ()
	local hl = self.highlight
	if not hl then
		return
	end
	if not target or not target.Parent then
		if self.highlightTarget ~= nil or hl.Enabled then
			hl.Enabled = false
			hl.Adornee = nil
			self.highlightTarget = nil
		end
		return
	end
	if self.highlightTarget == target then
		return
	end
	if HasOtherEnabledHighlight(target, hl) then
		hl.Enabled = false
		hl.Adornee = nil
		self.highlightTarget = target
		return
	end
	hl.Adornee = target
	hl.Enabled = true
	self.highlightTarget = target
end

local function SetRadialProgress(self: Controller, progress: number): ()
	local clamped = math.clamp(progress, 0, 1)
	if self.lastRingProgress == clamped then
		return
	end
	self.lastRingProgress = clamped
	if self.ringProgress then
		self.ringProgress.Visible = clamped > 0.001
	end
	if self.rightRingGradient then
		self.rightRingGradient.Rotation = math.clamp(clamped * 2, 0, 1) * 180
	end
	if self.leftRingGradient then
		self.leftRingGradient.Rotation = math.clamp((clamped - 0.5) * 2, 0, 1) * 180
	end
end

local function HidePromptUI(self: Controller): ()
	CancelFeedbackTweens(self)
	self.pendingVisualHideAt = 0
	self.feedbackUntil = 0
	self.lastGuidedState = false
	self.lastHoldActive = false
	local frame = self.promptFrame
	if frame and frame.Visible then
		frame.Visible = false
	end
	if self.guidePulseRing then
		self.guidePulseRing.Visible = false
	end
	if self.flashOverlay then
		self.flashOverlay.BackgroundTransparency = 1
	end
	if self.circleScale then
		self.circleScale.Scale = 1
	end
	ApplyIdleCircleVisual(self)
	SetRadialProgress(self, 0)
	SetHighlightTarget(self, nil)
end

local function GetKeyDisplayLabel(state: TargetState, preferred: Enum.PreferredInput): string
	if preferred == Enum.PreferredInput.Touch then
		return if state.holdDuration > 0 then "HOLD" else "TAP"
	elseif preferred == Enum.PreferredInput.Gamepad then
		local code = state.gamepadKeyCode or Enum.KeyCode.ButtonX
		return KeyDisplayNames[code] or code.Name
	end
	local code = state.keyCode or Enum.KeyCode.E
	return KeyDisplayNames[code] or code.Name
end

local function SyncPromptLayout(self: Controller, isTouch: boolean): ()
	if self.lastTouchMode == isTouch then
		return
	end
	self.lastTouchMode = isTouch
	local frame = self.promptFrame
	if frame then
		frame.Position = if isTouch then self.touchPosition else self.desktopPosition
	end
	if self.promptScale then
		self.promptScale.Scale = if isTouch then self.touchScale else self.desktopScale
	end
	local btn = self.triggerButton
	if btn then
		btn.Active = isTouch
		btn.Interactable = isTouch
	end
end

local function RenderFocusUI(self: Controller, focus: FocusInfo, now: number, dt: number): ()
	local frame = self.promptFrame
	if not frame then
		return
	end
	self.pendingVisualHideAt = 0
	local preferred = UserInputService.PreferredInput
	local isTouch = preferred == Enum.PreferredInput.Touch
	SyncPromptLayout(self, isTouch)

	if self.keyText then
		if preferred == Enum.PreferredInput.Touch then
			local touchEntry = if focus.state.holdDuration > 0
				then GameTexts.Prompts.PromptTouchHold
				else GameTexts.Prompts.PromptTouchTap
			local touchToken = if focus.state.holdDuration > 0 then "__TOUCH_HOLD__" else "__TOUCH_TAP__"
			if self.lastKeyLabel ~= touchToken then
				self.lastKeyLabel = touchToken
				self.keyText:SetAttribute("DesignTextSize", 44)
				self.keyText.TextSize = 44
				TranslationTool.CustomAutoLocalizeTextLabel(self.keyText, touchEntry.source, touchEntry.key, {})
				UIManager.FitTextLabel(self.keyText)
			end
		else
			local keyLabel = GetKeyDisplayLabel(focus.state, preferred)
			if self.lastKeyLabel ~= keyLabel then
				self.lastKeyLabel = keyLabel
				TranslationTool.RemoveCustomAutoLocalizeGui(self.keyText)
				self.keyText.Text = keyLabel
				local keySize = if #keyLabel <= 1 then 72 elseif #keyLabel <= 2 then 56 else 44
				self.keyText:SetAttribute("DesignTextSize", keySize)
				self.keyText.TextSize = keySize
				UIManager.FitTextLabel(self.keyText)
			end
		end
	end
	if self.actionText and self.lastActionText ~= focus.state.actionText then
		self.lastActionText = focus.state.actionText
		if focus.state.actionText ~= "" then
			TranslationTool.CustomAutoLocalizeTextLabel(self.actionText, focus.state.actionText)
		else
			TranslationTool.RemoveCustomAutoLocalizeGui(self.actionText)
			self.actionText.Text = ""
		end
	end
	if self.objectText and self.lastObjectText ~= focus.state.objectText then
		self.lastObjectText = focus.state.objectText
		if focus.state.objectText ~= "" then
			TranslationTool.CustomAutoLocalizeTextLabel(self.objectText, focus.state.objectText)
		else
			TranslationTool.RemoveCustomAutoLocalizeGui(self.objectText)
			self.objectText.Text = ""
		end
		self.objectText.Visible = focus.state.objectText ~= ""
	end

	local showHold = focus.state.holdDuration > 0
	local holdActive = showHold and currentHold ~= nil and currentHold.id == focus.reg.entry.id and currentHold.signature == focus.state.signature
	local holdProgress = 0
	if holdActive and currentHold then
		holdProgress = math.clamp((now - currentHold.startedAt) / math.max(currentHold.duration, 0.01), 0, 1)
		SetRadialProgress(self, holdProgress)
	else
		SetRadialProgress(self, 0)
	end

	local guided = self.isGuidedTarget ~= nil and self.isGuidedTarget(focus.reg.entry.id, focus.reg.entry.kind, focus.reg.entry.targetInstance)
	self.lastGuidedState = guided
	self.lastHoldActive = holdActive

	if self.guidePulseRing then
		if guided then
			if not self.guidePulseRing.Visible then
				self.guidePulseRing.Visible = true
				self.guidePulsePhase = 0
			end
			self.guidePulsePhase = (self.guidePulsePhase + dt * GUIDE_PULSE_SPEED) % 1
			if self.guidePulseScale then
				self.guidePulseScale.Scale = 1.0 + self.guidePulsePhase * 0.48
			end
			if self.guidePulseStroke then
				self.guidePulseStroke.Transparency = 0.15 + self.guidePulsePhase * 0.85
			end
		else
			if self.guidePulseRing.Visible then
				self.guidePulseRing.Visible = false
			end
			self.guidePulsePhase = 0
		end
	end

	if holdActive then
		if self.circleScale and #self.feedbackTweens == 0 then
			self.circleScale.Scale = 0.92 + holdProgress * 0.12
		end
		if self.circleStroke then
			self.circleStroke.Color = CIRCLE_STROKE_GUIDE
			self.circleStroke.Transparency = 0
		end
		if self.circleRoot then
			self.circleRoot.BackgroundColor3 = CIRCLE_BG_PRESS
		end
	elseif now >= self.feedbackUntil then
		if self.circleScale then
			if guided then
				self.circleScale.Scale = 1.0 + math.sin(now * 5.2) * 0.04 + 0.03
			else
				self.circleScale.Scale = 1.0
			end
		end
		if self.circleRoot then
			self.circleRoot.BackgroundColor3 = CIRCLE_BG_IDLE
		end
		if self.circleStroke then
			self.circleStroke.Color = if guided then CIRCLE_STROKE_GUIDE else CIRCLE_STROKE_IDLE
			self.circleStroke.Transparency = if guided then CIRCLE_STROKE_GUIDE_TRANS else CIRCLE_STROKE_IDLE_TRANS
		end
	end

	if not frame.Visible then
		frame.Visible = true
	end
	SetHighlightTarget(self, focus.reg.entry.targetInstance)
end

local function FireTrigger(entry: TargetEntry, expectedSignature: string): ()
	local latest = entry.getState()
	if not latest or latest.signature ~= expectedSignature then
		return
	end
	suppressInputUntil = os.clock() + InputReleaseGraceSeconds
	entry.onTrigger()
end

local function BeginInteract(source: "Keyboard" | "Gamepad" | "Touch", keyCode: Enum.KeyCode?, touchInput: InputObject?): ()
	local focus = currentFocus
	if not focus then
		return
	end
	local state = focus.reg.entry.getState()
	if not state or state.signature ~= focus.state.signature then
		return
	end
	if source == "Keyboard" then
		local expected = state.keyCode or Enum.KeyCode.E
		if keyCode ~= expected then
			return
		end
	elseif source == "Gamepad" then
		local expected = state.gamepadKeyCode or Enum.KeyCode.ButtonX
		if keyCode ~= expected then
			return
		end
	end
	if state.holdDuration <= 0 then
		FireTrigger(focus.reg.entry, state.signature)
		local active = activeController
		if active and not active.destroyed then
			PlayCompleteFeedback(active, false)
		end
		return
	end
	if currentHold then
		return
	end
	currentHold = {
		id = focus.reg.entry.id,
		signature = state.signature,
		duration = state.holdDuration,
		startedAt = os.clock(),
		entry = focus.reg.entry,
		source = source,
		touchInput = touchInput,
	}
	suppressInputUntil = os.clock() + InputReleaseGraceSeconds
	if focus.reg.entry.onHoldChanged then
		focus.reg.entry.onHoldChanged(true)
	end
	local active = activeController
	if active and not active.destroyed then
		PlayPressFeedback(active)
	end
end

local function ResolveBestFocus(self: Controller, camera: Camera, rootPos: Vector3, now: number): FocusInfo?
	local cfg = Config.Player.Interaction
	local sphereRadius = cfg.RaycastSphereRadius or 0.4
	local fallbackSurfaceRange = cfg.FallbackSurfaceRange or 5.5
	local itemFallbackRange = cfg.ItemFallbackRange or 5.5
	local itemFallbackHeight = cfg.ItemFallbackHeight or 5.5
	local fallbackConeDot = cfg.FallbackConeDot or 0.25
	local hysteresis = cfg.FocusHysteresisSeconds or 0.08

	local camOrigin = camera.CFrame.Position
	local camLook = camera.CFrame.LookVector
	local flatLook = Vector3.new(camLook.X, 0, camLook.Z)
	local hasFlatLook = flatLook.Magnitude > 0.001
	if hasFlatLook then
		flatLook = flatLook.Unit
	end

	local maxRayDist = 0
	for _, reg in registry do
		if reg.entry.targetInstance.Parent then
			if reg.entry.maxDistance > maxRayDist then
				maxRayDist = reg.entry.maxDistance
			end
		end
	end

	-- 阶段 1：准星中心球形射线优先锁定
	local directFocus: FocusInfo? = nil
	if maxRayDist > 0 then
		local filter: { Instance } = {}
		local character = if localPlayer then localPlayer.Character else nil
		if character then
			table.insert(filter, character)
		end
		self.rayParams.FilterDescendantsInstances = filter
		debug.profilebegin("FP.Spherecast")
		local result = workspace:Spherecast(camOrigin, sphereRadius, camLook * (maxRayDist + 6), self.rayParams)
		debug.profileend()
		if result and result.Instance then
			local reg = FindRegisteredFromHit(result.Instance)
			if reg and reg.entry.targetInstance.Parent then
				local state = reg.entry.getState()
				if state then
					local dist = MeasureSurfaceDistance(reg, rootPos, now)
					if dist <= reg.entry.maxDistance then
						directFocus = {
							reg = reg,
							state = state,
							score = 1000 - dist,
							isDirectHit = true,
						}
					end
				end
			end
		end
	end
	if directFocus then
		return directFocus
	end

	-- 阶段 2：身前宽扇区与脚边近距兜底
	local best: FocusInfo? = nil
	for _, reg in registry do
		local entry = reg.entry
		if not entry.targetInstance.Parent then
			continue
		end
		-- 先筛距离和方向。只有能超过当前最佳分数的候选才需要生成交互状态。
		local score: number
		if entry.kind == "Item" then
			local pos = entry.anchorPosition()
			local delta = pos - rootPos
			local horizontalDist = Vector2.new(delta.X, delta.Z).Magnitude
			local verticalDiff = math.abs(delta.Y)
			if horizontalDist > itemFallbackRange or verticalDiff > itemFallbackHeight then
				continue
			end
			local dot = 1.0
			if horizontalDist > CloseOmniItemDistance and hasFlatLook then
				local flatDir = Vector3.new(delta.X, 0, delta.Z).Unit
				dot = flatLook:Dot(flatDir)
				if dot < fallbackConeDot then
					continue
				end
			end
			score = dot * 3.0 + (itemFallbackRange - horizontalDist) * 1.4
		else
			local surfaceDist, closestPoint = MeasureSurfaceDistance(reg, rootPos, now)
			local allowedFallback = entry.fallbackDistance or fallbackSurfaceRange
			if surfaceDist > allowedFallback then
				continue
			end
			local toPoint = closestPoint - camOrigin
			local dot = 1.0
			if toPoint.Magnitude > 0.25 then
				dot = camLook:Dot(toPoint.Unit)
				if surfaceDist > CloseOmniItemDistance and dot < fallbackConeDot then
					continue
				end
			end
			score = dot * 2.5 + (allowedFallback - surfaceDist) * 1.1
		end
		if not best or score > best.score then
			local state = entry.getState()
			if state then
				best = {
					reg = reg,
					state = state,
					score = score,
					isDirectHit = false,
				}
			end
		end
	end

	-- 防抖滞回：短时间内若旧目标仍然有效且未被大幅超越，保留旧目标
	local prev = currentFocus
	if prev and best and prev.reg.entry.id ~= best.reg.entry.id and (now - focusLockedAt) < hysteresis then
		local prevReg = registry[prev.reg.entry.id]
		if prevReg and prevReg.entry.targetInstance.Parent then
			local prevState = prevReg.entry.getState()
			if prevState then
				local dist = MeasureSurfaceDistance(prevReg, rootPos, now)
				local maxAllowed = if prevReg.entry.kind == "Item" then itemFallbackRange else (prevReg.entry.fallbackDistance or fallbackSurfaceRange)
				if dist <= maxAllowed + 0.5 then
					return {
						reg = prevReg,
						state = prevState,
						score = prev.score,
						isDirectHit = false,
					}
				end
			end
		end
	end

	return best
end

local function Step(self: Controller): ()
	if self.destroyed then
		return
	end
	local now = os.clock()
	local dt = math.clamp(now - self.lastStepAt, 0, 0.1)
	self.lastStepAt = now
	local character = if localPlayer then localPlayer.Character else nil
	local humanoid = if character then character:FindFirstChildOfClass("Humanoid") else nil
	local root = if character then character:FindFirstChild("HumanoidRootPart") else nil
	local alive = humanoid ~= nil and humanoid.Health > 0 and humanoid:GetState() ~= Enum.HumanoidStateType.Dead
	local camera = workspace.CurrentCamera
	local suppressed = self.isSuppressed()
		or not self.isGuiVisible()
		or not alive
		or not camera
		or not root
		or not root:IsA("BasePart")
		or not IsFirstPersonActive()
		or UIManager.IsMouseUnlocked()
		or GuiService.MenuIsOpen
		or (localPlayer ~= nil and (localPlayer:GetAttribute("OpeningActive") == true or localPlayer:GetAttribute("CutsceneActive") == true))

	if suppressed then
		if currentHold then
			ClearHold(true)
		end
		currentFocus = nil
		HidePromptUI(self)
		return
	end

	local rootPos = (root :: BasePart).Position
	debug.profilebegin("FP.ResolveFocus")
	local nextFocus = ResolveBestFocus(self, camera :: Camera, rootPos, now)
	debug.profileend()

	local prevFocus = currentFocus
	local focusChanged = (prevFocus == nil) ~= (nextFocus == nil)
		or (prevFocus ~= nil and nextFocus ~= nil and (prevFocus.reg.entry.id ~= nextFocus.reg.entry.id or prevFocus.state.signature ~= nextFocus.state.signature))
	if focusChanged then
		if currentHold then
			ClearHold(true)
		end
		focusLockedAt = now
	end
	currentFocus = nextFocus

	if currentHold and nextFocus then
		if (now - currentHold.startedAt) >= currentHold.duration then
			local completedHold = currentHold
			currentHold = nil
			if completedHold.entry.onHoldChanged then
				completedHold.entry.onHoldChanged(false)
			end
			FireTrigger(completedHold.entry, completedHold.signature)
			PlayCompleteFeedback(self, true)
		end
	end

	debug.profilebegin("FP.FocusUI")
	if nextFocus then
		RenderFocusUI(self, nextFocus, now, dt)
	elseif now < self.pendingVisualHideAt then
		SetRadialProgress(self, 0)
		SetHighlightTarget(self, nil)
		if self.guidePulseRing then
			self.guidePulseRing.Visible = false
		end
	else
		HidePromptUI(self)
	end
	debug.profileend()
end

function FirstPersonInteractionController.RegisterTarget(entry: TargetEntry): () -> ()
	local existing = registry[entry.id]
	local reg: RegisteredEntry = {
		entry = entry,
		cachedCF = nil,
		cachedSize = nil,
		cacheTime = 0,
	}
	registry[entry.id] = reg
	if existing and currentFocus and currentFocus.reg == existing then
		currentFocus = nil
	end
	local removed = false
	return function(): ()
		if removed then
			return
		end
		removed = true
		if registry[entry.id] == reg then
			registry[entry.id] = nil
		end
		if currentHold and currentHold.id == entry.id then
			ClearHold(true)
		end
		if currentFocus and currentFocus.reg == reg then
			currentFocus = nil
		end
	end
end

function FirstPersonInteractionController.IsInputBlocked(): boolean
	if currentHold ~= nil then
		return true
	end
	return os.clock() < suppressInputUntil
end

function FirstPersonInteractionController.new(options: Options): Controller
	if activeController then
		activeController:Destroy()
	end

	local frame = options.ui:GetWorldInteractPromptFrame()
	local scaleNode = if frame then frame:FindFirstChild("PromptScale") else nil
	local btnNode = if frame then frame:FindFirstChild("TriggerButton") else nil
	local circleRootNode = if frame then frame:FindFirstChild("CircleRoot") else nil
	local circleRoot = if circleRootNode and circleRootNode:IsA("Frame") then circleRootNode else nil
	local circleScaleNode = if circleRoot then circleRoot:FindFirstChild("CircleScale") else nil
	local circleStrokeNode = if circleRoot then circleRoot:FindFirstChild("BorderStroke") else nil
	local flashOverlayNode = if circleRoot then circleRoot:FindFirstChild("FlashOverlay") else nil
	local guidePulseNode = if circleRoot then circleRoot:FindFirstChild("GuidePulseRing") else nil
	local guidePulseScaleNode = if guidePulseNode then guidePulseNode:FindFirstChild("PulseScale") else nil
	local guidePulseStrokeNode = if guidePulseNode then guidePulseNode:FindFirstChild("PulseStroke") else nil
	local keyBadge = if frame then frame:FindFirstChild("KeyBadge") else nil
	local keyTextNode = if circleRoot then circleRoot:FindFirstChild("KeyText") elseif keyBadge then keyBadge:FindFirstChild("KeyText") else nil
	local actionTextNode = if frame then frame:FindFirstChild("ActionText") else nil
	local objectTextNode = if frame then frame:FindFirstChild("ObjectText") else nil
	local ringProgressNode = if circleRoot then circleRoot:FindFirstChild("RingProgress") else nil
	local rightHalf = if ringProgressNode then ringProgressNode:FindFirstChild("RightHalf") else nil
	local rightRing = if rightHalf then rightHalf:FindFirstChild("Ring") else nil
	local rightStroke = if rightRing then rightRing:FindFirstChild("RingStroke") else nil
	local rightGradNode = if rightStroke then rightStroke:FindFirstChild("ProgressGradient") else nil
	local leftHalf = if ringProgressNode then ringProgressNode:FindFirstChild("LeftHalf") else nil
	local leftRing = if leftHalf then leftHalf:FindFirstChild("Ring") else nil
	local leftStroke = if leftRing then leftRing:FindFirstChild("RingStroke") else nil
	local leftGradNode = if leftStroke then leftStroke:FindFirstChild("ProgressGradient") else nil

	local rawDesktopPos = if frame then frame:GetAttribute("DesktopPosition") else nil
	local rawTouchPos = if frame then frame:GetAttribute("TouchPosition") else nil
	local rawDesktopScale = if frame then frame:GetAttribute("DesktopScale") else nil
	local rawTouchScale = if frame then frame:GetAttribute("TouchScale") else nil

	local desktopPosition = if typeof(rawDesktopPos) == "UDim2" then rawDesktopPos else UDim2.fromOffset(960, 578)
	local touchPosition = if typeof(rawTouchPos) == "UDim2" then rawTouchPos else UDim2.fromOffset(1280, 560)
	local desktopScale = if typeof(rawDesktopScale) == "number" then rawDesktopScale else 0.75
	local touchScale = if typeof(rawTouchScale) == "number" then rawTouchScale else 1.0

	local highlight: Highlight? = nil
	if localPlayer then
		local playerGui = localPlayer:FindFirstChildOfClass("PlayerGui")
		if playerGui then
			local hl = Instance.new("Highlight")
			hl.Name = "FirstPersonInteractHighlight"
			hl.FillColor = Color3.fromRGB(255, 240, 190)
			hl.FillTransparency = 0.88
			hl.OutlineColor = Color3.fromRGB(255, 245, 210)
			hl.OutlineTransparency = 0.15
			hl.DepthMode = Enum.HighlightDepthMode.Occluded
			hl.Enabled = false
			hl.Parent = playerGui
			highlight = hl
		end
	end

	local rayParams = RaycastParams.new()
	rayParams.FilterType = Enum.RaycastFilterType.Exclude
	rayParams.RespectCanCollide = false
	rayParams.IgnoreWater = true

	local previousPromptsEnabled = ProximityPromptService.Enabled
	ProximityPromptService.Enabled = false

	local self = setmetatable({
		ui = options.ui,
		isSuppressed = options.isSuppressed,
		isGuiVisible = options.isGuiVisible,
		isGuidedTarget = options.isGuidedTarget,
		scope = Lifecycle.new(),
		promptFrame = frame,
		promptScale = if scaleNode and scaleNode:IsA("UIScale") then scaleNode else nil,
		circleRoot = circleRoot,
		circleScale = if circleScaleNode and circleScaleNode:IsA("UIScale") then circleScaleNode else nil,
		circleStroke = if circleStrokeNode and circleStrokeNode:IsA("UIStroke") then circleStrokeNode else nil,
		flashOverlay = if flashOverlayNode and flashOverlayNode:IsA("Frame") then flashOverlayNode else nil,
		guidePulseRing = if guidePulseNode and guidePulseNode:IsA("Frame") then guidePulseNode else nil,
		guidePulseScale = if guidePulseScaleNode and guidePulseScaleNode:IsA("UIScale") then guidePulseScaleNode else nil,
		guidePulseStroke = if guidePulseStrokeNode and guidePulseStrokeNode:IsA("UIStroke") then guidePulseStrokeNode else nil,
		triggerButton = if btnNode and btnNode:IsA("TextButton") then btnNode else nil,
		keyText = if keyTextNode and keyTextNode:IsA("TextLabel") then keyTextNode else nil,
		actionText = if actionTextNode and actionTextNode:IsA("TextLabel") then actionTextNode else nil,
		objectText = if objectTextNode and objectTextNode:IsA("TextLabel") then objectTextNode else nil,
		ringProgress = if ringProgressNode and ringProgressNode:IsA("Frame") then ringProgressNode else nil,
		rightRingGradient = if rightGradNode and rightGradNode:IsA("UIGradient") then rightGradNode else nil,
		leftRingGradient = if leftGradNode and leftGradNode:IsA("UIGradient") then leftGradNode else nil,
		desktopPosition = desktopPosition,
		touchPosition = touchPosition,
		desktopScale = desktopScale,
		touchScale = touchScale,
		highlight = highlight,
		highlightTarget = nil :: Instance?,
		rayParams = rayParams,
		previousPromptsEnabled = previousPromptsEnabled,
		lastInputKind = "",
		lastKeyLabel = "\0",
		lastTouchMode = nil :: boolean?,
		lastActionText = "\0",
		lastObjectText = "\0",
		lastRingProgress = -1,
		feedbackTweens = {} :: { Tween },
		feedbackUntil = 0,
		pendingVisualHideAt = 0,
		guidePulsePhase = 0,
		lastStepAt = os.clock(),
		lastGuidedState = false,
		lastHoldActive = false,
		destroyed = false,
	}, FirstPersonInteractionController)

	activeController = self

	self.scope:Connect(UserInputService.InputBegan:Connect(function(input: InputObject, gameProcessed: boolean): ()
		if gameProcessed or self.destroyed then
			return
		end
		if input.UserInputType == Enum.UserInputType.Keyboard then
			BeginInteract("Keyboard", input.KeyCode, nil)
		elseif input.UserInputType == Enum.UserInputType.Gamepad1 then
			BeginInteract("Gamepad", input.KeyCode, nil)
		end
	end))

	self.scope:Connect(UserInputService.InputEnded:Connect(function(input: InputObject): ()
		local hold = currentHold
		if not hold then
			return
		end
		if hold.source == "Keyboard" and input.UserInputType == Enum.UserInputType.Keyboard then
			local expected = if currentFocus then (currentFocus.state.keyCode or Enum.KeyCode.E) else Enum.KeyCode.E
			if input.KeyCode == expected then
				ClearHold(true)
			end
		elseif hold.source == "Gamepad" and input.UserInputType == Enum.UserInputType.Gamepad1 then
			local expected = if currentFocus then (currentFocus.state.gamepadKeyCode or Enum.KeyCode.ButtonX) else Enum.KeyCode.ButtonX
			if input.KeyCode == expected then
				ClearHold(true)
			end
		elseif hold.source == "Touch" and hold.touchInput ~= nil and input == hold.touchInput then
			ClearHold(true)
		end
	end))

	self.scope:Connect(UserInputService.WindowFocusReleased:Connect(function(): ()
		ClearHold(true)
	end))

	self.scope:Connect(UserInputService:GetPropertyChangedSignal("PreferredInput"):Connect(function(): ()
		self.lastTouchMode = nil
		self.lastKeyLabel = ""
	end))

	local triggerButton = self.triggerButton
	if triggerButton then
		self.scope:Connect(triggerButton.InputBegan:Connect(function(input: InputObject): ()
			if input.UserInputType == Enum.UserInputType.Touch or input.UserInputType == Enum.UserInputType.MouseButton1 then
				BeginInteract("Touch", nil, input)
			end
		end))
		self.scope:Connect(triggerButton.InputEnded:Connect(function(input: InputObject): ()
			if currentHold and currentHold.source == "Touch" and (input == currentHold.touchInput or input.UserInputType == Enum.UserInputType.Touch or input.UserInputType == Enum.UserInputType.MouseButton1) then
				ClearHold(true)
			end
		end))
	end

	RunService:BindToRenderStep(RenderStepKey, Enum.RenderPriority.Camera.Value + 6, function(): ()
		debug.profilebegin("FP.Interaction")
		Step(self)
		debug.profileend()
	end)

	return self
end

function FirstPersonInteractionController.Destroy(self: Controller): ()
	if self.destroyed then
		return
	end
	self.destroyed = true
	pcall(function(): ()
		RunService:UnbindFromRenderStep(RenderStepKey)
	end)
	ClearHold(true)
	currentFocus = nil
	HidePromptUI(self)
	if self.highlight then
		self.highlight:Destroy()
		self.highlight = nil
	end
	self.highlightTarget = nil
	ProximityPromptService.Enabled = self.previousPromptsEnabled
	self.scope:Destroy()
	if activeController == self then
		activeController = nil
	end
end

return FirstPersonInteractionController
