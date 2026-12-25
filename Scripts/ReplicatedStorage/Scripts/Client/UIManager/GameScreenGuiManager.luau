-- 主界面管理器：持有主 GUI、控件缓存、文案绑定、双端画符按钮及固定 1920×1080 触控操作区
--!strict
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local TweenService = game:GetService("TweenService")
local NumberExtension = require(ReplicatedStorage.Core.Scripts.Shared.NumberExtension)
local UserInputService = game:GetService("UserInputService")
local GuiService = game:GetService("GuiService")
local Lifecycle = require(script.Parent.Parent.Parent.Shared.LifecycleTool)
local GameTexts = require(script.Parent.Parent.Parent.Shared.GameTexts)
local Types = require(script.Parent.Parent.Parent.Shared.GameTypes)
local ProcessingText = require(script.Parent.Parent.ProcessingTextTool)
local PaintPointer = require(script.Parent.Parent.PaintPointer)
local Manager = {}
Manager.__index = Manager
local DEFAULT_NOTICE_COLOR = Color3.fromRGB(245, 238, 255)
local BLOCKED_NOTICE_COLOR = Color3.fromRGB(255, 77, 79)
local SUCCESS_NOTICE_COLOR = Color3.fromRGB(255, 216, 77)
local NOTICE_SHAKE_OFFSETS = { 10, -8, 5, 0 }
local NOTICE_SHAKE_STEP_SECONDS = 0.05
export type Actions = {
	attack: (() -> ())?,
	setFireHeld: ((held: boolean) -> ())?,
	toggleAutoShoot: (() -> ())?,
	exitPaint: () -> (),
}
export type DisplayState = {
	painting: boolean,
	hasTarget: boolean,
	windowOpen: boolean?,
	canAttack: boolean?,
	canAutoShoot: boolean?,
	canThrow: boolean?,
}
export type Manager = typeof(setmetatable(
	{} :: {
		gui: ScreenGui?,
		root: Frame?,
		owned: boolean,
		texts: ProcessingText.Controller,
		scope: Lifecycle.Lifecycle,
		actionScope: Lifecycle.Lifecycle,
		labels: { [string]: TextLabel },
		buttons: { [string]: GuiButton },
		exitPaintLabel: TextLabel?,
		touchControls: Frame?,
		touchJump: Frame?,
		touchAttack: Frame?,
		touchAutoShoot: Frame?,
		touchSprint: Frame?,
		throwStick: Frame?,
		jumpControlButton: ImageButton?,
		attackButton: ImageButton?,
		autoShootButton: ImageButton?,
		autoShootSelectedImage: ImageLabel?,
		reticleFrame: Frame?,
		hitmarkerFrame: Frame?,
		centerDotFrame: Frame?,
		damagePopupLayer: Frame?,
		worldInteractPromptFrame: Frame?,
		canAttack: boolean,
		canAutoShoot: boolean,
		canThrow: boolean,
		painting: boolean,
		horrorLocked: boolean,
		horrorDead: boolean,
		horrorExitHandler: (() -> ())?,
		windowOpen: boolean,
		brushCursor: boolean,
		reticleActive: boolean,
		firstPersonCursorHidden: boolean,
		windowCursorVisible: boolean,
		savedMouseIcon: boolean?,
		windowSavedMouseIcon: boolean?,
		paintFrame: Frame?,
		fill: Frame?,
		tutorialGuideFrame: Frame?,
		tutorialGuideScale: UIScale?,
		tutorialSweepGradient: UIGradient?,
		directionIndicatorFrame: CanvasGroup?,
		directionIndicatorPivot: Frame?,
		directionIndicatorScale: UIScale?,
		horrorAlertBanner: GuiObject?,
		onFireHeld: ((held: boolean) -> ())?,
		touchFireHeld: boolean,
		noticeBasePosition: UDim2?,
		noticeShakeToken: number,
		noticeShakeTween: Tween?,
		floatingToastBasePosition: UDim2?,
		floatingToastStrokeBaseTransparency: number,
		floatingToastToken: number,
		floatingToastTweens: { Tween },
	},
	Manager
))
function Manager.new(): Manager
	return setmetatable(
		{
			gui = nil,
			root = nil,
			owned = false,
			texts = ProcessingText.new(),
			scope = Lifecycle.new(),
			actionScope = Lifecycle.new(),
			labels = {},
			buttons = {},
			exitPaintLabel = nil,
			touchControls = nil,
			touchJump = nil,
			touchAttack = nil,
			touchAutoShoot = nil,
			touchSprint = nil,
			throwStick = nil,
			jumpControlButton = nil,
			attackButton = nil,
			autoShootButton = nil,
			autoShootSelectedImage = nil,
			reticleFrame = nil,
			hitmarkerFrame = nil,
			centerDotFrame = nil,
			damagePopupLayer = nil,
			worldInteractPromptFrame = nil,
			painting = false,
			horrorLocked = false,
			horrorDead = false,
			horrorExitHandler = nil,
			windowOpen = false,
			canAttack = false,
			canAutoShoot = false,
			canThrow = false,
			brushCursor = false,
			reticleActive = false,
			firstPersonCursorHidden = false,
			windowCursorVisible = false,
			savedMouseIcon = nil,
			windowSavedMouseIcon = nil,
			paintFrame = nil,
			fill = nil,
			tutorialGuideFrame = nil,
			tutorialGuideScale = nil,
			tutorialSweepGradient = nil,
			directionIndicatorFrame = nil,
			directionIndicatorPivot = nil,
			directionIndicatorScale = nil,
			horrorAlertBanner = nil,
			onFireHeld = nil,
			touchFireHeld = false,
			noticeBasePosition = nil,
			noticeShakeToken = 0,
			noticeShakeTween = nil,
			floatingToastBasePosition = nil,
			floatingToastStrokeBaseTransparency = 0,
			floatingToastToken = 0,
			floatingToastTweens = {},
		},
		Manager
	)
end
local FLOATING_TOAST_SHAKE_OFFSETS = { 10, -8, 5, 0 }
local FLOATING_TOAST_SHAKE_STEP_SECONDS = 0.045
local DEFAULT_FLOATING_TOAST_DISTANCE = 72
local DEFAULT_FLOATING_TOAST_FLOAT_SECONDS = 1.2
local DEFAULT_FLOATING_TOAST_HOLD_SECONDS = 0.55
local DEFAULT_FLOATING_TOAST_FADE_SECONDS = 0.65

local function StopNoticeShake(self: Manager, label: TextLabel?): ()
	self.noticeShakeToken += 1
	local activeTween = self.noticeShakeTween
	if activeTween then
		self.noticeShakeTween = nil
		activeTween:Cancel()
	end
	local basePos = self.noticeBasePosition
	if label and typeof(basePos) == "UDim2" then
		label.Position = basePos
	end
end
local function ResolveNoticeColor(label: TextLabel, tone: string): Color3
	if tone == "Blocked" then
		local attr = label:GetAttribute("BlockedColor")
		if typeof(attr) == "Color3" then
			return attr
		end
		return BLOCKED_NOTICE_COLOR
	elseif tone == "Success" then
		local attr = label:GetAttribute("SuccessColor")
		if typeof(attr) == "Color3" then
			return attr
		end
		return SUCCESS_NOTICE_COLOR
	end
	local attr = label:GetAttribute("DefaultColor")
	if typeof(attr) == "Color3" then
		return attr
	end
	return DEFAULT_NOTICE_COLOR
end
local function PlayBlockedShake(self: Manager, label: TextLabel): ()
	StopNoticeShake(self, label)
	local basePos = self.noticeBasePosition
	if typeof(basePos) ~= "UDim2" then
		local currentPos = label.Position
		if typeof(currentPos) ~= "UDim2" then
			return
		end
		basePos = currentPos
		self.noticeBasePosition = currentPos
	end
	local token = self.noticeShakeToken
	local resolvedBase = basePos :: UDim2
	local tweenInfo = TweenInfo.new(NOTICE_SHAKE_STEP_SECONDS, Enum.EasingStyle.Quad, Enum.EasingDirection.Out)
	local function RunStep(stepIndex: number): ()
		if self.noticeShakeToken ~= token then
			return
		end
		local dx = NOTICE_SHAKE_OFFSETS[stepIndex]
		if dx == nil then
			self.noticeShakeTween = nil
			return
		end
		local targetPos = UDim2.new(
			resolvedBase.X.Scale,
			resolvedBase.X.Offset + dx,
			resolvedBase.Y.Scale,
			resolvedBase.Y.Offset
		)
		local tween = TweenService:Create(label, tweenInfo, { Position = targetPos })
		self.noticeShakeTween = tween
		tween.Completed:Connect(function(playbackState: Enum.PlaybackState): ()
			if self.noticeShakeToken ~= token or playbackState ~= Enum.PlaybackState.Completed then
				return
			end
			if stepIndex >= #NOTICE_SHAKE_OFFSETS then
				self.noticeShakeTween = nil
				return
			end
			RunStep(stepIndex + 1)
		end)
		tween:Play()
	end
	RunStep(1)
end
local function ApplyNoticePresentation(self: Manager, label: TextLabel, textId: GameTexts.TextId?): ()
	local tone = GameTexts.GetNoticeTone(textId)
	label.TextColor3 = ResolveNoticeColor(label, tone)
	if tone == "Blocked" then
		PlayBlockedShake(self, label)
	else
		StopNoticeShake(self, label)
	end
end
function Manager.SetText(self: Manager, name: string, description: GameTexts.Description?): ()
	local label = self.labels[name]
	if not label then
		return
	end
	if description then
		self.texts:Bind(label, description)
		if name == "NoticeText" then
			ApplyNoticePresentation(self, label, description.textId)
		end
	else
		self.texts:Clear(label)
		if name == "NoticeText" then
			StopNoticeShake(self, label)
			label.TextColor3 = ResolveNoticeColor(label, "Default")
		end
	end
end
function Manager.ShowNotice(self: Manager, notice: Types.Notice): ()
	local label = self.labels.NoticeText
	if label then
		local resolvedTextId: GameTexts.TextId = "UnknownNotice"
		if notice.textId and GameTexts.GetEntry(notice.textId) then
			resolvedTextId = notice.textId
		elseif notice.text then
			local legacyDesc = GameTexts.ResolveLegacy(notice.text)
			if legacyDesc then
				resolvedTextId = legacyDesc.textId
			end
		end
		self.texts:Notice(label, notice.textId, notice.textArgs, notice.text)
		ApplyNoticePresentation(self, label, resolvedTextId)
	end
end
local function StopFloatingToast(self: Manager, label: TextLabel?): ()
	self.floatingToastToken += 1
	for _, tween in self.floatingToastTweens do
		tween:Cancel()
	end
	table.clear(self.floatingToastTweens)
	if label then
		local basePos = self.floatingToastBasePosition
		if typeof(basePos) == "UDim2" then
			label.Position = basePos
		end
		label.TextTransparency = 0
		local stroke = label:FindFirstChildOfClass("UIStroke")
		if stroke then
			stroke.Transparency = self.floatingToastStrokeBaseTransparency
		end
	end
end
local function ReadToastNumberAttr(label: TextLabel, name: string, fallback: number, minValue: number): number
	local raw = label:GetAttribute(name)
	if typeof(raw) == "number" and raw == raw and raw >= minValue then
		return raw
	end
	return fallback
end
function Manager.ShowFloatingToast(self: Manager, description: GameTexts.Description): ()
	local label = self.labels.FloatingToastText
	if not label then
		return
	end
	StopFloatingToast(self, label)
	local basePos = self.floatingToastBasePosition
	if typeof(basePos) ~= "UDim2" then
		local currentPos = label.Position
		if typeof(currentPos) ~= "UDim2" then
			return
		end
		basePos = currentPos
		self.floatingToastBasePosition = currentPos
	end
	local resolvedBase = basePos :: UDim2
	local stroke = label:FindFirstChildOfClass("UIStroke")
	self.texts:Bind(label, description)
	local tone = GameTexts.GetNoticeTone(description.textId)
	label.TextColor3 = ResolveNoticeColor(label, tone)
	label.TextTransparency = 0
	if stroke then
		stroke.Transparency = self.floatingToastStrokeBaseTransparency
	end
	label.Visible = true

	local token = self.floatingToastToken
	local floatDistance = ReadToastNumberAttr(label, "FloatDistance", DEFAULT_FLOATING_TOAST_DISTANCE, 0)
	local floatSeconds = ReadToastNumberAttr(label, "FloatSeconds", DEFAULT_FLOATING_TOAST_FLOAT_SECONDS, 0.25)
	local holdSeconds = ReadToastNumberAttr(label, "HoldSeconds", DEFAULT_FLOATING_TOAST_HOLD_SECONDS, 0)
	local fadeSeconds = ReadToastNumberAttr(label, "FadeSeconds", DEFAULT_FLOATING_TOAST_FADE_SECONDS, 0.05)

	local stepCount = #FLOATING_TOAST_SHAKE_OFFSETS
	local shakeTotal = stepCount * FLOATING_TOAST_SHAKE_STEP_SECONDS
	local shakeTweenInfo = TweenInfo.new(FLOATING_TOAST_SHAKE_STEP_SECONDS, Enum.EasingStyle.Quad, Enum.EasingDirection.Out)

	local function PlayFloatPhase(): ()
		if self.floatingToastToken ~= token or not label.Parent then
			return
		end
		local remainingFloat = math.max(0.1, floatSeconds - shakeTotal)
		local targetPos = UDim2.new(
			resolvedBase.X.Scale,
			resolvedBase.X.Offset,
			resolvedBase.Y.Scale,
			resolvedBase.Y.Offset - floatDistance
		)
		local floatTween = TweenService:Create(
			label,
			TweenInfo.new(remainingFloat, Enum.EasingStyle.Quad, Enum.EasingDirection.Out),
			{ Position = targetPos }
		)
		table.insert(self.floatingToastTweens, floatTween)
		floatTween:Play()
	end

	local function RunShakeStep(stepIndex: number): ()
		if self.floatingToastToken ~= token or not label.Parent then
			return
		end
		local dx = FLOATING_TOAST_SHAKE_OFFSETS[stepIndex]
		if dx == nil then
			PlayFloatPhase()
			return
		end
		local dy = -floatDistance * 0.25 * (stepIndex / stepCount)
		local targetPos = UDim2.new(
			resolvedBase.X.Scale,
			resolvedBase.X.Offset + dx,
			resolvedBase.Y.Scale,
			resolvedBase.Y.Offset + dy
		)
		local tween = TweenService:Create(label, shakeTweenInfo, { Position = targetPos })
		table.insert(self.floatingToastTweens, tween)
		tween.Completed:Connect(function(playbackState: Enum.PlaybackState): ()
			if self.floatingToastToken ~= token or playbackState ~= Enum.PlaybackState.Completed then
				return
			end
			if stepIndex >= stepCount then
				PlayFloatPhase()
			else
				RunShakeStep(stepIndex + 1)
			end
		end)
		tween:Play()
	end
	RunShakeStep(1)

	task.delay(holdSeconds, function(): ()
		if self.floatingToastToken ~= token or not label.Parent then
			return
		end
		local fadeInfo = TweenInfo.new(fadeSeconds, Enum.EasingStyle.Quad, Enum.EasingDirection.In)
		local textFade = TweenService:Create(label, fadeInfo, { TextTransparency = 1 })
		table.insert(self.floatingToastTweens, textFade)
		if stroke then
			local strokeFade = TweenService:Create(stroke, fadeInfo, { Transparency = 1 })
			table.insert(self.floatingToastTweens, strokeFade)
			strokeFade:Play()
		end
		textFade.Completed:Connect(function(playbackState: Enum.PlaybackState): ()
			if self.floatingToastToken ~= token or playbackState ~= Enum.PlaybackState.Completed then
				return
			end
			label.Visible = false
			StopFloatingToast(self, label)
		end)
		textFade:Play()
	end)
end
local function RefreshExitPaintLabel(self: Manager): ()
	local label = self.exitPaintLabel
	if not label then
		return
	end
	local textId: GameTexts.TextId = if UserInputService.PreferredInput == Enum.PreferredInput.Touch
		then "ExitPaint"
		else "ExitPaintPc"
	self.texts:Bind(label, { textId = textId })
end
function Manager.RefreshTouchVisibility(self: Manager): ()
	local isTouch = UserInputService.PreferredInput == Enum.PreferredInput.Touch
	local show = isTouch and not self.painting and not self.windowOpen and not self.horrorLocked and not self.horrorDead
	RefreshExitPaintLabel(self)
	if self.touchControls then
		self.touchControls.Visible = show
	end
	if self.touchJump then
		self.touchJump.Visible = show
	end
	if self.touchAttack then
		self.touchAttack.Visible = show and self.canAttack
	end
	if self.touchAutoShoot then
		self.touchAutoShoot.Visible = show and self.canAutoShoot
	end
	if (not show or not self.canAttack) and self.touchFireHeld then
		self.touchFireHeld = false
		if self.onFireHeld then
			self.onFireHeld(false)
		end
	end
	if self.throwStick then
		self.throwStick.Visible = show and self.canThrow
	end
	if self.touchSprint then
		self.touchSprint.Visible = show
	end
end
function Manager.Refresh(self: Manager, state: DisplayState): ()
	if not self.gui then
		return
	end
	self.painting = state.painting
	self.windowOpen = state.windowOpen == true
	self.canAttack = state.canAttack == true
	self.canAutoShoot = if state.canAutoShoot ~= nil then state.canAutoShoot else self.canAttack
	self.canThrow = state.canThrow == true
	if not state.painting or GuiService.MenuIsOpen then
		self:ApplyBrushCursor(false)
	end
	if self.buttons.ExitPaintButton then
		self.buttons.ExitPaintButton.Visible = state.painting or self.horrorLocked
	end
	local paintFrame = self.paintFrame
	if paintFrame then
		paintFrame.Visible = state.painting
	end
	local bar = if self.root then self.root:FindFirstChild("BottomButtonsFrame") else nil
	if bar and bar:IsA("GuiObject") then
		bar.Visible = not state.painting and not self.horrorLocked and not self.horrorDead
	end
	self:RefreshTouchVisibility()
end
function Manager.SetHorrorState(self: Manager, locked: boolean, dead: boolean, onExitWallRitual: (() -> ())?): ()
	self.horrorLocked = locked
	self.horrorDead = dead
	if locked and onExitWallRitual then
		self.horrorExitHandler = onExitWallRitual
	elseif not locked then
		self.horrorExitHandler = nil
	end
	if not self.gui then
		return
	end
	if self.buttons.ExitPaintButton then
		self.buttons.ExitPaintButton.Visible = self.painting or locked
	end
	local bar = if self.root then self.root:FindFirstChild("BottomButtonsFrame") else nil
	if bar and bar:IsA("GuiObject") then
		bar.Visible = not self.painting and not locked and not dead
	end
	self:RefreshTouchVisibility()
end
function Manager.SetPainting(self: Manager, painting: boolean): ()
	self:Refresh({ painting = painting, hasTarget = false })
end
function Manager.SetProgress(self: Manager, progress: number): ()
	local label = self.labels.ProgressText
	if label then
		label.Text = NumberExtension.FormatBigNumberAA(math.floor(progress * 100)) .. "%"
	end
	local fill = self.fill
	if fill then
		fill.Size = UDim2.fromScale(progress, 1)
	end
end

function Manager.CanShowPaintAssist(self: Manager, screen: Vector2): boolean
	local root = self.root
	if not root or root.AbsoluteSize.X <= 0 or root.AbsoluteSize.Y <= 0 then
		return false
	end
	local point = screen - root.AbsolutePosition
	local size = root.AbsoluteSize
	if point.X < 0 or point.Y < 0 or point.X > size.X or point.Y > size.Y then
		return false
	end
	for _, name in { "ExitPaintButton" } do
		local button = self.buttons[name]
		if button and button.Visible then
			local offset = screen - button.AbsolutePosition
			if offset.X >= 0 and offset.Y >= 0 and offset.X <= button.AbsoluteSize.X and offset.Y <= button.AbsoluteSize.Y then
				return false
			end
		end
	end
	return true
end
local function SyncMouseIcon(self: Manager): ()
	if self.windowCursorVisible then
		if self.windowSavedMouseIcon == nil then
			self.windowSavedMouseIcon = if self.savedMouseIcon ~= nil
				then self.savedMouseIcon
				else UserInputService.MouseIconEnabled
		end
		UserInputService.MouseIconEnabled = true
		return
	end
	local hide = self.brushCursor or self.reticleActive or self.firstPersonCursorHidden
	if hide then
		if self.savedMouseIcon == nil then
			self.savedMouseIcon = if self.windowSavedMouseIcon ~= nil
				then self.windowSavedMouseIcon
				else UserInputService.MouseIconEnabled
		end
		self.windowSavedMouseIcon = nil
		UserInputService.MouseIconEnabled = false
	elseif self.savedMouseIcon ~= nil then
		UserInputService.MouseIconEnabled = self.savedMouseIcon
		self.savedMouseIcon = nil
		self.windowSavedMouseIcon = nil
	elseif self.windowSavedMouseIcon ~= nil then
		UserInputService.MouseIconEnabled = self.windowSavedMouseIcon
		self.windowSavedMouseIcon = nil
	end
end
function Manager.SetWindowCursorVisible(self: Manager, visible: boolean): ()
	if visible == self.windowCursorVisible then
		return
	end
	self.windowCursorVisible = visible
	SyncMouseIcon(self)
end
function Manager.SetReticleActive(self: Manager, active: boolean): ()
	if active == self.reticleActive then
		return
	end
	self.reticleActive = active
	SyncMouseIcon(self)
end
function Manager.SetFirstPersonCursorHidden(self: Manager, hidden: boolean): ()
	if hidden == self.firstPersonCursorHidden then
		return
	end
	self.firstPersonCursorHidden = hidden
	SyncMouseIcon(self)
end
function Manager.SetCenterDotVisible(self: Manager, visible: boolean): ()
	local dot = self.centerDotFrame
	if dot and dot.Visible ~= visible then
		dot.Visible = visible
	end
end
function Manager.ApplyBrushCursor(self: Manager, show: boolean): ()
	local root = self.root
	local brush = if root then root:FindFirstChild("PaintBrushCursorImage") else nil
	if brush and brush:IsA("GuiObject") then
		brush.Visible = false
	end
	if show == self.brushCursor then
		return
	end
	self.brushCursor = show
	if root then
		PaintPointer.PlaceBrush(root, Vector2.zero, false, false)
	end
	SyncMouseIcon(self)
end
function Manager.UpdatePointer(self: Manager, pointer: Vector2?, drawing: boolean): ()
	local root = self.root
	if not root then
		return
	end
	PaintPointer.HideLegacyCursor(root)
	local show = pointer ~= nil and self.painting and not GuiService.MenuIsOpen
	self:ApplyBrushCursor(show)
	PaintPointer.PlaceBrush(root, pointer or Vector2.zero, show, drawing)
end

function Manager.TriggerBrushGlow(self: Manager): ()
	local root = self.root
	if not root then
		return
	end
	PaintPointer.TriggerTipGlow(root)
end
function Manager.UnbindActions(self: Manager): ()
	self.touchFireHeld = false
	self.onFireHeld = nil
	self.actionScope:Destroy()
	self.actionScope = Lifecycle.new()
end
function Manager.BindActions(self: Manager, actions: Actions): ()
	self:UnbindActions()
	self.onFireHeld = actions.setFireHeld
	local function TriggerExitPaint(): ()
		if self.horrorLocked and self.horrorExitHandler then
			self.horrorExitHandler()
		elseif self.painting then
			actions.exitPaint()
		end
	end
	local callbacks: { [string]: () -> () } = {
		ExitPaintButton = TriggerExitPaint,
	}
	self.actionScope:Connect(UserInputService.InputBegan:Connect(function(input: InputObject, gameProcessedEvent: boolean): ()
		if gameProcessedEvent then
			return
		end
		if input.UserInputType ~= Enum.UserInputType.Keyboard or input.KeyCode ~= Enum.KeyCode.X then
			return
		end
		if GuiService.MenuIsOpen or self.windowOpen then
			return
		end
		local exitButton = self.buttons.ExitPaintButton
		if not exitButton or not exitButton.Visible then
			return
		end
		TriggerExitPaint()
	end))
	local gui = self.gui
	if not gui then
		return
	end
	for _, node in gui:GetDescendants() do
		if node:IsA("GuiButton") then
			local callback = callbacks[node.Name]
			if callback then
				self.actionScope:Connect(node.Activated:Connect(callback))
			end
		end
	end
	local attack = self.attackButton
	if attack then
		local activeFireInput: InputObject? = nil
		self.actionScope:Connect(attack.InputBegan:Connect(function(input: InputObject): ()
			if input.UserInputType == Enum.UserInputType.Touch or input.UserInputType == Enum.UserInputType.MouseButton1 then
				activeFireInput = input
				self.touchFireHeld = true
				if actions.setFireHeld then
					actions.setFireHeld(true)
				end
				if actions.attack then
					actions.attack()
				end
			end
		end))
		self.actionScope:Connect(attack.InputEnded:Connect(function(input: InputObject): ()
			if input == activeFireInput or input.UserInputType == Enum.UserInputType.MouseButton1 or input.UserInputType == Enum.UserInputType.Touch then
				activeFireInput = nil
				self.touchFireHeld = false
				if actions.setFireHeld then
					actions.setFireHeld(false)
				end
			end
		end))
		self.actionScope:Connect(UserInputService.InputEnded:Connect(function(input: InputObject): ()
			if activeFireInput ~= nil and input == activeFireInput then
				activeFireInput = nil
				self.touchFireHeld = false
				if actions.setFireHeld then
					actions.setFireHeld(false)
				end
			end
		end))
	end
	local autoBtn = self.autoShootButton
	if autoBtn and actions.toggleAutoShoot then
		self.actionScope:Connect(autoBtn.Activated:Connect(actions.toggleAutoShoot))
	end
end
function Manager.SetAutoShootActive(self: Manager, active: boolean): ()
	if self.autoShootSelectedImage then
		self.autoShootSelectedImage.Visible = active
	end
end
function Manager.GetReticleElements(self: Manager): (Frame?, Frame?, Frame?)
	return self.reticleFrame, self.hitmarkerFrame, self.root
end
function Manager.GetDamagePopupLayer(self: Manager): Frame?
	return self.damagePopupLayer
end
function Manager.GetWorldInteractPromptFrame(self: Manager): Frame?
	return self.worldInteractPromptFrame
end
function Manager.GetTutorialGuideElements(self: Manager): (Frame?, UIScale?, UIGradient?)
	return self.tutorialGuideFrame, self.tutorialGuideScale, self.tutorialSweepGradient
end
function Manager.GetDirectionIndicatorElements(self: Manager): (CanvasGroup?, Frame?, UIScale?)
	return self.directionIndicatorFrame, self.directionIndicatorPivot, self.directionIndicatorScale
end
function Manager.IsHorrorSuppressed(self: Manager): boolean
	return self.horrorLocked or self.horrorDead
end
function Manager.IsAlertBannerVisible(self: Manager): boolean
	return self.horrorAlertBanner ~= nil and self.horrorAlertBanner.Visible
end
function Manager.Init(self: Manager, gui: ScreenGui, owned: boolean?): ()
	if self.gui == gui then
		return
	end
	self:Destroy()
	self.gui, self.owned = gui, owned == true
	self.scope = Lifecycle.new()
	local root = gui:WaitForChild("CenterFrame") :: Frame
	local overlay = gui:WaitForChild("OverlayCanvas") :: Frame
	self.root = root
	local touchControlsNode = root:FindFirstChild("TouchControlsFrame")
	local touchControls = if touchControlsNode and touchControlsNode:IsA("Frame") then touchControlsNode else nil
	self.touchControls = touchControls
	if touchControls then
		local touchJumpNode = touchControls:FindFirstChild("TouchJumpFrame")
		local touchJump = if touchJumpNode and touchJumpNode:IsA("Frame") then touchJumpNode else nil
		self.touchJump = touchJump
		if touchJump then
			local jumpBtn = touchJump:FindFirstChild("JumpButton")
			self.jumpControlButton = if jumpBtn and jumpBtn:IsA("ImageButton") then jumpBtn else nil
		end
		local touchAttackNode = touchControls:FindFirstChild("TouchAttackFrame")
		local touchAttack = if touchAttackNode and touchAttackNode:IsA("Frame") then touchAttackNode else nil
		self.touchAttack = touchAttack
		if touchAttack then
			local atkBtn = touchAttack:FindFirstChild("AttackButton")
			self.attackButton = if atkBtn and atkBtn:IsA("ImageButton") then atkBtn else nil
		end
		local touchSprintNode = touchControls:FindFirstChild("TouchSprintFrame")
		self.touchSprint = if touchSprintNode and touchSprintNode:IsA("Frame") then touchSprintNode else nil
		local throwStickNode = touchControls:FindFirstChild("ThrowStick")
		self.throwStick = if throwStickNode and throwStickNode:IsA("Frame") then throwStickNode else nil
		local touchAutoShoot = touchControls:FindFirstChild("TouchAutoShootFrame")
		self.touchAutoShoot = if touchAutoShoot and touchAutoShoot:IsA("Frame") then touchAutoShoot else nil
		if self.touchAutoShoot then
			local autoBtn = self.touchAutoShoot:FindFirstChild("AutoShootButton")
			self.autoShootButton = if autoBtn and autoBtn:IsA("ImageButton") then autoBtn else nil
			if self.autoShootButton then
				local visual = self.autoShootButton:FindFirstChild("VisualFrame") or self.autoShootButton
				local selected = visual:FindFirstChild("SelectedImage")
				self.autoShootSelectedImage = if selected and selected:IsA("ImageLabel") then selected else nil
			end
		end
	end
	local reticle = root:FindFirstChild("ReticleFrame")
	self.reticleFrame = if reticle and reticle:IsA("Frame") then reticle else nil
	local hitmarker = root:FindFirstChild("HitmarkerFrame")
	self.hitmarkerFrame = if hitmarker and hitmarker:IsA("Frame") then hitmarker else nil
	local centerDot = root:FindFirstChild("CenterDotFrame")
	self.centerDotFrame = if centerDot and centerDot:IsA("Frame") then centerDot else nil
	local damageLayer = root:FindFirstChild("DamagePopupLayer")
	self.damagePopupLayer = if damageLayer and damageLayer:IsA("Frame") then damageLayer else nil
	local interactPrompt = root:FindFirstChild("WorldInteractPromptFrame")
	self.worldInteractPromptFrame = if interactPrompt and interactPrompt:IsA("Frame") then interactPrompt else nil
	for _, node in gui:GetDescendants() do
		if node:IsA("TextLabel") and node.Name ~= "ShadowText" then
			self.texts:Watch(node)
			if node:IsDescendantOf(root) or node:IsDescendantOf(overlay) then
				self.labels[node.Name] = node
			end
		end
	end
	local noticeLabel = self.labels.NoticeText
	if noticeLabel and typeof(noticeLabel.Position) == "UDim2" then
		self.noticeBasePosition = noticeLabel.Position
	else
		self.noticeBasePosition = nil
	end
	local floatingToastLabel = self.labels.FloatingToastText
	if floatingToastLabel then
		self.floatingToastBasePosition = if typeof(floatingToastLabel.Position) == "UDim2" then floatingToastLabel.Position else nil
		local stroke = floatingToastLabel:FindFirstChildOfClass("UIStroke")
		self.floatingToastStrokeBaseTransparency = if stroke then stroke.Transparency else 0
		floatingToastLabel.Visible = false
	else
		self.floatingToastBasePosition = nil
		self.floatingToastStrokeBaseTransparency = 0
	end
	if self.autoShootButton then
		local visual = self.autoShootButton:FindFirstChild("VisualFrame") or self.autoShootButton
		local actionText = visual:FindFirstChild("ActionText")
		if actionText and actionText:IsA("TextLabel") then
			self.texts:Bind(actionText, { textId = "ShopAutoShoot" })
		end
	end
	local exitBtn = root:FindFirstChild("ExitPaintButton")
	if exitBtn and exitBtn:IsA("GuiButton") then
		self.buttons.ExitPaintButton = exitBtn
		local visual = exitBtn:FindFirstChild("VisualFrame")
		local exitLabelNode = (if visual then visual:FindFirstChild("LabelText") else nil)
			or exitBtn:FindFirstChild("LabelText", true)
		if exitLabelNode and exitLabelNode:IsA("TextLabel") then
			exitLabelNode.AutoLocalize = false
			self.exitPaintLabel = exitLabelNode
		else
			self.exitPaintLabel = nil
		end
	else
		self.exitPaintLabel = nil
	end
	local paintFrame = root:FindFirstChild("PaintFrame")
	self.paintFrame = if paintFrame and paintFrame:IsA("Frame") then paintFrame else nil
	local fill = root:FindFirstChild("FillFrame", true)
	self.fill = if fill and fill:IsA("Frame") then fill else nil
	local guideFrame = root:FindFirstChild("TutorialGuideFrame")
	self.tutorialGuideFrame = if guideFrame and guideFrame:IsA("Frame") then guideFrame else nil
	local guideScale = if self.tutorialGuideFrame then self.tutorialGuideFrame:FindFirstChildOfClass("UIScale") else nil
	self.tutorialGuideScale = guideScale
	local sweepGrad = if self.tutorialGuideFrame then self.tutorialGuideFrame:FindFirstChild("SweepGradient", true) else nil
	self.tutorialSweepGradient = if sweepGrad and sweepGrad:IsA("UIGradient") then sweepGrad else nil
	local dirFrame = root:FindFirstChild("DirectionIndicatorFrame")
	self.directionIndicatorFrame = if dirFrame and dirFrame:IsA("CanvasGroup") then dirFrame else nil
	local dirPivot = if self.directionIndicatorFrame then self.directionIndicatorFrame:FindFirstChild("PivotFrame") else nil
	self.directionIndicatorPivot = if dirPivot and dirPivot:IsA("Frame") then dirPivot else nil
	local dirScale = if self.directionIndicatorFrame then self.directionIndicatorFrame:FindFirstChild("OrbitScale") else nil
	self.directionIndicatorScale = if dirScale and dirScale:IsA("UIScale") then dirScale else nil
	local alertBanner = root:FindFirstChild("HorrorAlertBanner")
	self.horrorAlertBanner = if alertBanner and alertBanner:IsA("GuiObject") then alertBanner else nil
	self.scope:Connect(UserInputService:GetPropertyChangedSignal("PreferredInput"):Connect(function(): ()
		self:RefreshTouchVisibility()
	end))
	self.scope:Connect(gui.Destroying:Connect(function(): ()
		self.owned = false
		self:Destroy()
	end))
	self:RefreshTouchVisibility()
end
function Manager.GetJumpButton(self: Manager): ImageButton
	return assert(self.jumpControlButton, "Touch jump button is not initialized")
end
function Manager.GetSprintButton(self: Manager): ImageButton
	local frame = assert(self.touchSprint, "Touch sprint template is not initialized")
	return frame:WaitForChild("SprintButton") :: ImageButton
end
function Manager.GetThrowStick(self: Manager): Frame?
	return self.throwStick
end
function Manager.Create(self: Manager): ScreenGui
	if self.gui then
		return self.gui
	end
	local player = Players.LocalPlayer
	assert(player, "UI requires a local player")
	local parent = player:WaitForChild("PlayerGui")
	assert(not parent:FindFirstChild("GameScreenGui"), "Duplicate GameScreenGui outside UIManager")
	local template = ReplicatedStorage.UI:WaitForChild("GameScreenGui") :: ScreenGui
	for _, name in { "CenterFrame", "WindowCanvas", "OverlayCanvas", "ModalButton" } do
		local child = template:FindFirstChild(name)
		assert(child and child:IsA(if name == "ModalButton" then "ImageButton" else "Frame"), "Missing UI template node: " .. name)
		if name ~= "ModalButton" then
			assert(child:FindFirstChildOfClass("UIScale"), "Missing canvas UIScale: " .. name)
		end
	end
	local gui = template:Clone()
	self:Init(gui, true)
	gui.Parent = parent
	return gui
end
function Manager.Destroy(self: Manager): ()
	StopNoticeShake(self, self.labels.NoticeText)
	self.noticeBasePosition = nil
	StopFloatingToast(self, self.labels.FloatingToastText)
	self.floatingToastBasePosition = nil
	self.floatingToastStrokeBaseTransparency = 0
	self:ApplyBrushCursor(false)
	self:SetReticleActive(false)
	self:SetFirstPersonCursorHidden(false)
	self:SetWindowCursorVisible(false)
	self:UnbindActions()
	self.scope:Destroy()
	self.texts:Destroy()
	local gui, owned = self.gui, self.owned
	self.gui, self.root, self.paintFrame, self.fill = nil, nil, nil, nil
	self.tutorialGuideFrame, self.tutorialGuideScale, self.tutorialSweepGradient, self.horrorAlertBanner = nil, nil, nil, nil
	self.directionIndicatorFrame, self.directionIndicatorPivot, self.directionIndicatorScale = nil, nil, nil
	self.touchControls, self.touchJump, self.touchAttack, self.touchAutoShoot, self.touchSprint, self.throwStick = nil, nil, nil, nil, nil, nil
	self.jumpControlButton, self.attackButton, self.autoShootButton, self.autoShootSelectedImage = nil, nil, nil, nil
	self.reticleFrame, self.hitmarkerFrame, self.centerDotFrame, self.damagePopupLayer, self.worldInteractPromptFrame = nil, nil, nil, nil, nil
	self.painting, self.windowOpen, self.canAttack, self.canThrow = false, false, false, false
	self.horrorLocked, self.horrorDead, self.horrorExitHandler = false, false, nil
	self.owned = false
	self.exitPaintLabel = nil
	table.clear(self.labels)
	table.clear(self.buttons)
	if gui and owned then
		gui:Destroy()
	end
end
return Manager
