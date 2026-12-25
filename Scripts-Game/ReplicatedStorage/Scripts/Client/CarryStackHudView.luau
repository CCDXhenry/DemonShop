-- 游戏局内左侧扛人平躺布偶堆叠 HUD 控制器（重力砸落、连锁压沉、级联卸货与超载瞬时抖动，平时零帧轮询）
--!strict
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")
local TweenService = game:GetService("TweenService")

local Shared = ReplicatedStorage.Scripts.Shared
local Lifecycle = require(Shared.LifecycleTool)
local PersonalRules = require(Shared.PersonalUpgradeRules)

local Client = script.Parent
local UIManager = require(Client.UIManager)

type RuneState = "Unpainted" | "Painting" | "Painted"

type DollEntry = {
	quality: number,
	runeState: RuneState,
}

type DollSlot = {
	frame: Frame,
	uiScale: UIScale?,
	dollImage: ImageLabel?,
	runeOverlay: ImageLabel?,
	quality: number,
	runeState: RuneState,
	basePos: UDim2,
	baseRot: number,
	dropAnimEnds: number,
	tweens: { [Tween]: boolean },
	animToken: number,
}

export type View = typeof(setmetatable(
	{} :: {
		scope: Lifecycle.Lifecycle,
		root: Frame?,
		rootScale: UIScale?,
		rootOriginPos: UDim2,
		carryBaseFrame: GuiObject?,
		carryBaseOriginPos: UDim2,
		carryCountLabel: TextLabel?,
		container: Frame?,
		template: Frame?,
		overflowBadge: Frame?,
		overflowScale: UIScale?,
		overflowCountText: TextLabel?,
		overflowShadowText: TextLabel?,
		slots: { DollSlot },
		exitingFrames: { [Frame]: boolean },
		activeTweens: { [Tween]: boolean },
		iconNormal: string,
		iconGold: string,
		iconDiamond: string,
		iconRunePainting: string,
		iconRunePainted: string,
		maxVisible: number,
		stepY: number,
		overflowTopMarginY: number,
		lastTotalCount: number,
		lastOverflowCount: number,
		lastWasFull: boolean,
		lastKeys: { string },
		pulseToken: number,
		shakeConn: RBXScriptConnection?,
		overloadShakeStarted: number,
		overloadShakeEnds: number,
		flashTween: Tween?,
		suppressed: boolean,
		initialized: boolean,
	},
	{} :: any
))

local DEFAULT_MAX_VISIBLE = 10
local DEFAULT_STEP_Y = 22
local DEFAULT_OVERFLOW_TOP_MARGIN_Y = 68

local DROP_START_OFFSET_Y = 120
local DROP_START_SCALE = 1.06
local DROP_FADE_DURATION = 0.08
local DROP_FALL_DURATION = 0.16
local DROP_SQUASH_SCALE = 0.86
local DROP_SQUASH_DURATION = 0.06
local DROP_REBOUND_SCALE = 1.04
local DROP_REBOUND_DURATION = 0.08
local DROP_SETTLE_DURATION = 0.10
local MULTI_DROP_STAGGER = 0.05

local RIPPLE_OFFSETS = { 5, 3, 1.5 }
local RIPPLE_DOWN_DURATION = 0.06
local RIPPLE_UP_DURATION = 0.14

local EXIT_RISE_OFFSET_Y = 34
local EXIT_STAGGER = 0.03
local EXIT_DURATION = 0.16

local OVERLOAD_SHAKE_DURATION = 0.36
local OVERLOAD_SHAKE_AMPLITUDE_X = 11.0
local OVERLOAD_FLASH_COLOR = Color3.fromRGB(255, 78, 64)
local DEFAULT_FULL_COLOR = Color3.fromRGB(255, 214, 77)
local DEFAULT_TEXT_COLOR = Color3.fromRGB(255, 255, 255)

local View = {}
View.__index = View

local localPlayer = Players.LocalPlayer
local activeView: View? = nil

local function IsCutsceneActive(): boolean
	if not localPlayer then
		return false
	end
	return localPlayer:GetAttribute("OpeningActive") == true
		or localPlayer:GetAttribute("CutsceneActive") == true
end

local function TrackTween(self: View, tween: Tween): Tween
	self.activeTweens[tween] = true
	tween.Completed:Connect(function(): ()
		self.activeTweens[tween] = nil
	end)
	return tween
end

local function TrackSlotTween(self: View, slot: DollSlot, tween: Tween): Tween
	slot.tweens[tween] = true
	self.activeTweens[tween] = true
	tween.Completed:Connect(function(): ()
		slot.tweens[tween] = nil
		self.activeTweens[tween] = nil
	end)
	return tween
end

local function CancelSlotTweens(self: View, slot: DollSlot): ()
	for tween in slot.tweens do
		self.activeTweens[tween] = nil
		tween:Cancel()
	end
	table.clear(slot.tweens)
end

local function CancelAllTweens(self: View): ()
	if self.flashTween then
		self.flashTween:Cancel()
		self.flashTween = nil
	end
	for _, slot in self.slots do
		table.clear(slot.tweens)
	end
	for tween in self.activeTweens do
		tween:Cancel()
	end
	table.clear(self.activeTweens)
end

local function OffsetUDim2(origin: UDim2, offsetX: number, offsetY: number): UDim2
	return UDim2.new(origin.X.Scale, origin.X.Offset + offsetX, origin.Y.Scale, origin.Y.Offset + offsetY)
end

local function ResetSlotVisualsToRest(slot: DollSlot): ()
	slot.dropAnimEnds = 0
	slot.frame.Position = slot.basePos
	slot.frame.Rotation = slot.baseRot
	if slot.uiScale then
		slot.uiScale.Scale = 1
	end
	if slot.dollImage then
		slot.dollImage.ImageTransparency = 0
	end
	if slot.runeOverlay then
		slot.runeOverlay.ImageTransparency = 0
	end
end

local function RestoreShakeTransforms(self: View): ()
	if self.root then
		self.root.Position = self.rootOriginPos
	end
	if self.carryBaseFrame then
		self.carryBaseFrame.Position = self.carryBaseOriginPos
	end
end

local function StopShakeLoop(self: View): ()
	if self.shakeConn then
		self.shakeConn:Disconnect()
		self.shakeConn = nil
	end
	RestoreShakeTransforms(self)
end

local function ResolveCountRestoreColor(self: View): Color3
	local baseFrame = self.carryBaseFrame
	if self.lastWasFull then
		local attr = if baseFrame then baseFrame:GetAttribute("FullColor") else nil
		return if typeof(attr) == "Color3" then attr else DEFAULT_FULL_COLOR
	end
	local attr = if baseFrame then baseFrame:GetAttribute("DefaultColor") else nil
	return if typeof(attr) == "Color3" then attr else DEFAULT_TEXT_COLOR
end

local function EnsureShakeLoop(self: View): ()
	if self.shakeConn or not self.initialized then
		return
	end
	if os.clock() >= self.overloadShakeEnds then
		return
	end
	self.shakeConn = RunService.RenderStepped:Connect(function(): ()
		if not self.initialized then
			StopShakeLoop(self)
			return
		end
		local stepNow = os.clock()
		if stepNow >= self.overloadShakeEnds then
			StopShakeLoop(self)
			return
		end
		local t = math.clamp((stepNow - self.overloadShakeStarted) / OVERLOAD_SHAKE_DURATION, 0, 1)
		local env = (1 - t) * (1 - t)
		local shakeX = math.round(math.sin(t * math.pi * 7) * OVERLOAD_SHAKE_AMPLITUDE_X * env)

		if self.root then
			self.root.Position = OffsetUDim2(self.rootOriginPos, shakeX, 0)
		end
		if self.carryBaseFrame then
			self.carryBaseFrame.Position = OffsetUDim2(self.carryBaseOriginPos, shakeX, 0)
		end
	end)
end

local function ParseCarryStack(raw: unknown): { DollEntry }
	local entries: { DollEntry } = {}
	if typeof(raw) ~= "string" or raw == "" then
		return entries
	end
	for token in string.gmatch(raw, "[^,]+") do
		local qStr, stageTag = string.match(token, "^(%d+)([ump])$")
		if qStr and stageTag then
			local quality = math.floor(tonumber(qStr) or 1)
			local runeState: RuneState = if stageTag == "p"
				then "Painted"
				elseif stageTag == "m"
				then "Painting"
				else "Unpainted"
			table.insert(entries, {
				quality = quality,
				runeState = runeState,
			})
		end
	end
	return entries
end

local function ResolveIcon(self: View, quality: number): string
	if quality == 2 and self.iconGold ~= "" then
		return self.iconGold
	elseif quality == 3 and self.iconDiamond ~= "" then
		return self.iconDiamond
	end
	return self.iconNormal
end

local function ResolveTiltAngle(layerIndex: number): number
	local sign = if layerIndex % 2 == 0 then 1 else -1
	return sign * (2.0 + ((layerIndex - 1) % 3) * 0.75)
end

local function ResolveTargetPosition(layerIndex: number, stepY: number): UDim2
	local offsetX = if layerIndex % 2 == 0 then 3 else -3
	return UDim2.new(0.5, offsetX, 1, -(layerIndex - 1) * stepY)
end

local function ResolveCapacity(): number
	if not localPlayer then
		return 1
	end
	local attrCapacity = localPlayer:GetAttribute("CarryCapacity")
	if typeof(attrCapacity) == "number" and attrCapacity >= 1 then
		return math.floor(attrCapacity)
	end
	local character = localPlayer.Character
	local rawLevel = if character then character:GetAttribute("Upgrade_carryTool") else nil
	local carryLevel = if typeof(rawLevel) == "number" and rawLevel >= 1 then math.floor(rawLevel) else 1
	return PersonalRules.GetCarryTier(carryLevel).capacity
end

local function CreateSlot(self: View, layerIndex: number): DollSlot?
	local template = self.template
	local container = self.container
	if not template or not container then
		return nil
	end
	local cloned = template:Clone()
	cloned.Name = "DollSlot_" .. tostring(layerIndex)
	cloned.Visible = false
	cloned.Parent = container

	local imageNode = cloned:FindFirstChild("DollImage")
	local overlayNode = cloned:FindFirstChild("RuneOverlay")
	return {
		frame = cloned,
		uiScale = cloned:FindFirstChildOfClass("UIScale"),
		dollImage = if imageNode and imageNode:IsA("ImageLabel") then imageNode else nil,
		runeOverlay = if overlayNode and overlayNode:IsA("ImageLabel") then overlayNode else nil,
		quality = 1,
		runeState = "Unpainted",
		basePos = cloned.Position,
		baseRot = 0,
		dropAnimEnds = 0,
		tweens = {},
		animToken = 0,
	}
end

local function ApplySlotAppearance(self: View, slot: DollSlot, entry: DollEntry, layerIndex: number): ()
	slot.quality = entry.quality
	slot.runeState = entry.runeState
	slot.baseRot = ResolveTiltAngle(layerIndex)
	slot.frame.ZIndex = 12 + layerIndex * 2
	slot.frame.Rotation = slot.baseRot

	if slot.dollImage then
		slot.dollImage.Image = ResolveIcon(self, entry.quality)
		slot.dollImage.ZIndex = 13 + layerIndex * 2
	end
	if slot.runeOverlay then
		slot.runeOverlay.ZIndex = 14 + layerIndex * 2
		if entry.runeState == "Painting" then
			slot.runeOverlay.Image = self.iconRunePainting
			slot.runeOverlay.Visible = self.iconRunePainting ~= ""
		elseif entry.runeState == "Painted" then
			slot.runeOverlay.Image = self.iconRunePainted
			slot.runeOverlay.Visible = self.iconRunePainted ~= ""
		else
			slot.runeOverlay.Visible = false
		end
	end
end

local function TriggerStackRipple(self: View, landedIndex: number): ()
	local now = os.clock()
	for depth, pushPx in RIPPLE_OFFSETS do
		local targetIndex = landedIndex - depth
		if targetIndex < 1 then
			break
		end
		local lowerSlot = self.slots[targetIndex]
		if lowerSlot and lowerSlot.frame.Visible and now >= lowerSlot.dropAnimEnds then
			CancelSlotTweens(self, lowerSlot)
			lowerSlot.animToken += 1
			local token = lowerSlot.animToken
			local restPos = lowerSlot.basePos
			local pressedPos = OffsetUDim2(restPos, 0, pushPx)
			local downTween = TrackSlotTween(
				self,
				lowerSlot,
				TweenService:Create(
					lowerSlot.frame,
					TweenInfo.new(RIPPLE_DOWN_DURATION, Enum.EasingStyle.Quad, Enum.EasingDirection.Out),
					{ Position = pressedPos }
				)
			)
			downTween.Completed:Connect(function(playbackState: Enum.PlaybackState): ()
				if playbackState ~= Enum.PlaybackState.Completed or not self.initialized or lowerSlot.animToken ~= token then
					return
				end
				if not lowerSlot.frame.Parent or not lowerSlot.frame.Visible then
					return
				end
				TrackSlotTween(
					self,
					lowerSlot,
					TweenService:Create(
						lowerSlot.frame,
						TweenInfo.new(RIPPLE_UP_DURATION, Enum.EasingStyle.Back, Enum.EasingDirection.Out),
						{ Position = restPos }
					)
				):Play()
			end)
			downTween:Play()
		end
	end
end

local function StartDropMotion(self: View, slot: DollSlot, layerIndex: number, targetPos: UDim2, token: number): ()
	if not self.initialized or slot.animToken ~= token or not slot.frame.Parent or not slot.frame.Visible then
		return
	end
	local frame = slot.frame
	local uiScale = slot.uiScale
	local dollImage = slot.dollImage
	local runeOverlay = slot.runeOverlay

	if dollImage then
		TrackSlotTween(
			self,
			slot,
			TweenService:Create(
				dollImage,
				TweenInfo.new(DROP_FADE_DURATION, Enum.EasingStyle.Quad, Enum.EasingDirection.Out),
				{ ImageTransparency = 0 }
			)
		):Play()
	end
	if runeOverlay and runeOverlay.Visible then
		TrackSlotTween(
			self,
			slot,
			TweenService:Create(
				runeOverlay,
				TweenInfo.new(DROP_FADE_DURATION, Enum.EasingStyle.Quad, Enum.EasingDirection.Out),
				{ ImageTransparency = 0 }
			)
		):Play()
	end

	local fallTween = TrackSlotTween(
		self,
		slot,
		TweenService:Create(
			frame,
			TweenInfo.new(DROP_FALL_DURATION, Enum.EasingStyle.Quad, Enum.EasingDirection.In),
			{ Position = targetPos }
		)
	)
	fallTween.Completed:Connect(function(playbackState: Enum.PlaybackState): ()
		if playbackState ~= Enum.PlaybackState.Completed or not self.initialized or slot.animToken ~= token then
			return
		end
		if not frame.Parent or not frame.Visible then
			return
		end
		slot.dropAnimEnds = 0
		TriggerStackRipple(self, layerIndex)

		if not uiScale or not uiScale.Parent then
			return
		end
		local squashTween = TrackSlotTween(
			self,
			slot,
			TweenService:Create(
				uiScale,
				TweenInfo.new(DROP_SQUASH_DURATION, Enum.EasingStyle.Quad, Enum.EasingDirection.Out),
				{ Scale = DROP_SQUASH_SCALE }
			)
		)
		squashTween.Completed:Connect(function(squashState: Enum.PlaybackState): ()
			if squashState ~= Enum.PlaybackState.Completed or not self.initialized or slot.animToken ~= token or not uiScale.Parent then
				return
			end
			local reboundTween = TrackSlotTween(
				self,
				slot,
				TweenService:Create(
					uiScale,
					TweenInfo.new(DROP_REBOUND_DURATION, Enum.EasingStyle.Quad, Enum.EasingDirection.Out),
					{ Scale = DROP_REBOUND_SCALE }
				)
			)
			reboundTween.Completed:Connect(function(reboundState: Enum.PlaybackState): ()
				if reboundState ~= Enum.PlaybackState.Completed or not self.initialized or slot.animToken ~= token or not uiScale.Parent then
					return
				end
				TrackSlotTween(
					self,
					slot,
					TweenService:Create(
						uiScale,
						TweenInfo.new(DROP_SETTLE_DURATION, Enum.EasingStyle.Back, Enum.EasingDirection.Out),
						{ Scale = 1 }
					)
				):Play()
			end)
			reboundTween:Play()
		end)
		squashTween:Play()
	end)
	fallTween:Play()
end

local function PlayDropInAnimation(self: View, slot: DollSlot, layerIndex: number, targetPos: UDim2, delaySeconds: number): ()
	CancelSlotTweens(self, slot)
	slot.animToken += 1
	local token = slot.animToken
	local totalDuration = delaySeconds + DROP_FALL_DURATION + DROP_SQUASH_DURATION + DROP_REBOUND_DURATION + DROP_SETTLE_DURATION
	slot.dropAnimEnds = os.clock() + totalDuration

	slot.frame.Position = OffsetUDim2(targetPos, 0, -DROP_START_OFFSET_Y)
	slot.frame.Rotation = slot.baseRot
	if slot.uiScale then
		slot.uiScale.Scale = DROP_START_SCALE
	end
	if slot.dollImage then
		slot.dollImage.ImageTransparency = 1
	end
	if slot.runeOverlay then
		slot.runeOverlay.ImageTransparency = if slot.runeOverlay.Visible then 1 else 0
	end

	if delaySeconds > 0 then
		task.delay(delaySeconds, function(): ()
			StartDropMotion(self, slot, layerIndex, targetPos, token)
		end)
	else
		StartDropMotion(self, slot, layerIndex, targetPos, token)
	end
end

local function PlayExitGhost(self: View, ghost: Frame, startPos: UDim2): ()
	if not self.initialized or not ghost.Parent then
		self.exitingFrames[ghost] = nil
		if ghost.Parent then
			ghost:Destroy()
		end
		return
	end
	ghost.Visible = true
	local targetPos = OffsetUDim2(startPos, 0, -EXIT_RISE_OFFSET_Y)
	local moveTween = TrackTween(
		self,
		TweenService:Create(
			ghost,
			TweenInfo.new(EXIT_DURATION, Enum.EasingStyle.Quad, Enum.EasingDirection.Out),
			{
				Position = targetPos,
				Rotation = ghost.Rotation + 8,
			}
		)
	)
	local ghostScale = ghost:FindFirstChildOfClass("UIScale")
	if ghostScale then
		TrackTween(
			self,
			TweenService:Create(
				ghostScale,
				TweenInfo.new(EXIT_DURATION, Enum.EasingStyle.Quad, Enum.EasingDirection.In),
				{ Scale = 0.72 }
			)
		):Play()
	end
	for _, desc in ghost:GetDescendants() do
		if desc:IsA("ImageLabel") then
			desc.ZIndex = 29
			TrackTween(
				self,
				TweenService:Create(
					desc,
					TweenInfo.new(EXIT_DURATION, Enum.EasingStyle.Quad, Enum.EasingDirection.Out),
					{ ImageTransparency = 1 }
				)
			):Play()
		elseif desc:IsA("Frame") then
			desc.ZIndex = 28
			TrackTween(
				self,
				TweenService:Create(
					desc,
					TweenInfo.new(EXIT_DURATION, Enum.EasingStyle.Quad, Enum.EasingDirection.Out),
					{ BackgroundTransparency = 1 }
				)
			):Play()
		elseif desc:IsA("UIStroke") then
			TrackTween(
				self,
				TweenService:Create(
					desc,
					TweenInfo.new(EXIT_DURATION, Enum.EasingStyle.Quad, Enum.EasingDirection.Out),
					{ Transparency = 1 }
				)
			):Play()
		end
	end
	moveTween.Completed:Connect(function(): ()
		self.exitingFrames[ghost] = nil
		if ghost.Parent then
			ghost:Destroy()
		end
	end)
	moveTween:Play()
end

local function SpawnPopExit(self: View, sourceSlot: DollSlot, startPos: UDim2, delaySeconds: number): ()
	local container = self.container
	if not container then
		return
	end
	local ghost = sourceSlot.frame:Clone()
	ghost.Name = "DollExitGhost"
	ghost.Position = startPos
	ghost.Rotation = sourceSlot.baseRot
	ghost.ZIndex = 28
	local ghostScale = ghost:FindFirstChildOfClass("UIScale")
	if ghostScale then
		ghostScale.Scale = 1
	end
	for _, desc in ghost:GetDescendants() do
		if desc:IsA("ImageLabel") then
			desc.ImageTransparency = 0
			desc.ZIndex = 29
		end
	end
	ghost.Visible = true
	ghost.Parent = container
	self.exitingFrames[ghost] = true

	if delaySeconds > 0 then
		task.delay(delaySeconds, function(): ()
			PlayExitGhost(self, ghost, startPos)
		end)
	else
		PlayExitGhost(self, ghost, startPos)
	end
end

local function PlayOverflowBounce(self: View): ()
	local badgeScale = self.overflowScale
	if not badgeScale then
		return
	end
	badgeScale.Scale = 1.24
	TrackTween(
		self,
		TweenService:Create(badgeScale, TweenInfo.new(0.18, Enum.EasingStyle.Back, Enum.EasingDirection.Out), {
			Scale = 1,
		})
	):Play()
end

local function PlayFullPulse(self: View): ()
	local rootScale = self.rootScale
	if not rootScale then
		return
	end
	self.pulseToken += 1
	local token = self.pulseToken
	rootScale.Scale = 1
	local upTween = TrackTween(
		self,
		TweenService:Create(rootScale, TweenInfo.new(0.11, Enum.EasingStyle.Quad, Enum.EasingDirection.Out), {
			Scale = 1.08,
		})
	)
	upTween.Completed:Connect(function(playbackState: Enum.PlaybackState): ()
		if self.pulseToken ~= token or playbackState ~= Enum.PlaybackState.Completed or not self.initialized or not rootScale.Parent then
			return
		end
		TrackTween(
			self,
			TweenService:Create(rootScale, TweenInfo.new(0.18, Enum.EasingStyle.Back, Enum.EasingDirection.Out), {
				Scale = 1,
			})
		):Play()
	end)
	upTween:Play()
end

local function FlashCarryCountWarning(self: View): ()
	local countLabel = self.carryCountLabel
	if not countLabel then
		return
	end
	if self.flashTween then
		self.flashTween:Cancel()
		self.flashTween = nil
	end
	countLabel.TextColor3 = OVERLOAD_FLASH_COLOR
	local tween = TweenService:Create(
		countLabel,
		TweenInfo.new(0.28, Enum.EasingStyle.Quad, Enum.EasingDirection.Out),
		{ TextColor3 = ResolveCountRestoreColor(self) }
	)
	self.flashTween = tween
	tween.Completed:Connect(function(): ()
		if self.flashTween == tween then
			self.flashTween = nil
		end
	end)
	tween:Play()
end

local function SyncRootVisibility(self: View): ()
	local root = self.root
	if not root then
		return
	end
	local shouldShow = (self.lastTotalCount > 0) and not self.suppressed and not IsCutsceneActive()
	root.Visible = shouldShow
	if os.clock() >= self.overloadShakeEnds then
		StopShakeLoop(self)
	end
end

function View.new(): View
	local instance = setmetatable({
		scope = Lifecycle.new(),
		root = nil,
		rootScale = nil,
		rootOriginPos = UDim2.new(),
		carryBaseFrame = nil,
		carryBaseOriginPos = UDim2.new(),
		carryCountLabel = nil,
		container = nil,
		template = nil,
		overflowBadge = nil,
		overflowScale = nil,
		overflowCountText = nil,
		overflowShadowText = nil,
		slots = {},
		exitingFrames = {},
		activeTweens = {},
		iconNormal = "",
		iconGold = "",
		iconDiamond = "",
		iconRunePainting = "",
		iconRunePainted = "",
		maxVisible = DEFAULT_MAX_VISIBLE,
		stepY = DEFAULT_STEP_Y,
		overflowTopMarginY = DEFAULT_OVERFLOW_TOP_MARGIN_Y,
		lastTotalCount = 0,
		lastOverflowCount = 0,
		lastWasFull = false,
		lastKeys = {},
		pulseToken = 0,
		shakeConn = nil,
		overloadShakeStarted = 0,
		overloadShakeEnds = 0,
		flashTween = nil,
		suppressed = false,
		initialized = false,
	}, View)
	return (instance :: any) :: View
end

function View.TriggerOverloadShake(self: View): ()
	if not self.initialized or self.suppressed or IsCutsceneActive() then
		return
	end
	local now = os.clock()
	self.overloadShakeStarted = now
	self.overloadShakeEnds = now + OVERLOAD_SHAKE_DURATION
	FlashCarryCountWarning(self)
	if self.root and self.root.Visible then
		PlayFullPulse(self)
	end
	EnsureShakeLoop(self)
end

function View.NotifyOverload(): ()
	if activeView then
		activeView:TriggerOverloadShake()
	end
end

function View.Refresh(self: View): ()
	if not self.initialized or not localPlayer then
		return
	end
	local entries = ParseCarryStack(localPlayer:GetAttribute("CarryBodyStack"))
	local totalCount = #entries
	local prevTotal = self.lastTotalCount
	local visibleCount = math.min(totalCount, self.maxVisible)
	local startIdx = totalCount - visibleCount + 1
	local overflowCount = math.max(0, totalCount - visibleCount)

	-- 批量卸货级联飞出：从上到下按 0.03s 错峰弹出所有被移除的可见槽位
	if totalCount < prevTotal and prevTotal > 0 then
		local prevVisible = math.min(prevTotal, self.maxVisible)
		local removedVisible = math.max(1, prevVisible - visibleCount)
		local lowestRemoved = math.max(1, prevVisible - removedVisible + 1)
		local stepIdx = 0
		for slotIdx = prevVisible, lowestRemoved, -1 do
			local removedSlot = self.slots[slotIdx]
			if removedSlot and removedSlot.frame.Visible then
				SpawnPopExit(self, removedSlot, ResolveTargetPosition(slotIdx, self.stepY), stepIdx * EXIT_STAGGER)
				stepIdx += 1
			end
		end
	end

	local addedCount = if totalCount > prevTotal then math.min(totalCount - prevTotal, visibleCount) else 0
	local firstNewIndex = visibleCount - addedCount + 1
	local nextKeys: { string } = table.create(visibleCount)

	for i = 1, visibleCount do
		local entry = entries[startIdx + i - 1]
		local key = string.format("%d%s", entry.quality, entry.runeState)
		nextKeys[i] = key

		local slot: DollSlot? = self.slots[i]
		if not slot then
			slot = CreateSlot(self, i)
			if slot then
				self.slots[i] = slot
			end
		end
		if slot then
			local targetPos = ResolveTargetPosition(i, self.stepY)
			slot.basePos = targetPos
			local isNew = (addedCount > 0) and (i >= firstNewIndex)
			local keyChanged = self.lastKeys[i] ~= key
			ApplySlotAppearance(self, slot, entry, i)
			slot.frame.Visible = true
			if isNew then
				local stagger = (i - firstNewIndex) * MULTI_DROP_STAGGER
				PlayDropInAnimation(self, slot, i, targetPos, stagger)
			else
				CancelSlotTweens(self, slot)
				slot.animToken += 1
				ResetSlotVisualsToRest(slot)
				if keyChanged and totalCount == prevTotal and slot.uiScale then
					slot.uiScale.Scale = 1.08
					TrackSlotTween(
						self,
						slot,
						TweenService:Create(slot.uiScale, TweenInfo.new(0.12, Enum.EasingStyle.Back, Enum.EasingDirection.Out), {
							Scale = 1,
						})
					):Play()
				end
			end
		end
	end

	for i = visibleCount + 1, #self.slots do
		local slot = self.slots[i]
		if slot then
			CancelSlotTweens(self, slot)
			slot.animToken += 1
			ResetSlotVisualsToRest(slot)
			slot.frame.Visible = false
		end
	end

	local overflowBadge = self.overflowBadge
	if overflowBadge then
		if overflowCount > 0 then
			local topOffset = (visibleCount - 1) * self.stepY + self.overflowTopMarginY
			overflowBadge.Position = UDim2.new(0.5, 0, 1, -topOffset)
			overflowBadge.Visible = true
			if self.overflowCountText then
				self.overflowCountText.Text = string.format("+%d", overflowCount)
				UIManager.FitTextWithShadow(self.overflowCountText, self.overflowShadowText)
			end
			if overflowCount ~= self.lastOverflowCount then
				PlayOverflowBounce(self)
			end
		else
			overflowBadge.Visible = false
		end
	end

	local capacity = ResolveCapacity()
	local isFull = totalCount > 0 and totalCount >= capacity
	if isFull and (not self.lastWasFull or totalCount > prevTotal) then
		PlayFullPulse(self)
	end

	self.lastTotalCount = totalCount
	self.lastOverflowCount = overflowCount
	self.lastWasFull = isFull
	self.lastKeys = nextKeys
	SyncRootVisibility(self)
end

function View.SetSuppressed(self: View, suppressed: boolean): ()
	if self.suppressed == suppressed then
		return
	end
	self.suppressed = suppressed
	if suppressed then
		self.overloadShakeEnds = 0
		StopShakeLoop(self)
	end
	SyncRootVisibility(self)
end

function View.Init(self: View, gui: ScreenGui): ()
	if self.initialized then
		return
	end
	local center = gui:FindFirstChild("CenterFrame")
	local rootNode = if center then center:FindFirstChild("CarryStackFrame") else nil
	if not rootNode or not rootNode:IsA("Frame") then
		return
	end
	local containerNode = rootNode:FindFirstChild("StackContainer")
	local tplNode = if containerNode then containerNode:FindFirstChild("DollItemTemplate") else nil
	local overflowNode = rootNode:FindFirstChild("OverflowBadge")
	if not containerNode or not containerNode:IsA("Frame") or not tplNode or not tplNode:IsA("Frame") then
		return
	end

	local carryBaseNode = if center then center:FindFirstChild("CarryFrame") else nil
	local carryCountNode = if carryBaseNode then carryBaseNode:FindFirstChild("CarryCountText") else nil

	local rawNormal = rootNode:GetAttribute("IconNormal")
	local rawGold = rootNode:GetAttribute("IconGold")
	local rawDiamond = rootNode:GetAttribute("IconDiamond")
	local rawRunePainting = rootNode:GetAttribute("IconRunePainting")
	local rawRunePainted = rootNode:GetAttribute("IconRunePainted")
	local rawMax = rootNode:GetAttribute("MaxVisible")
	local rawStepY = rootNode:GetAttribute("StepY")
	local rawOverflowMargin = rootNode:GetAttribute("OverflowTopMarginY")

	self.initialized = true
	self.root = rootNode
	self.rootScale = rootNode:FindFirstChildOfClass("UIScale")
	self.rootOriginPos = rootNode.Position
	self.carryBaseFrame = if carryBaseNode and carryBaseNode:IsA("GuiObject") then carryBaseNode else nil
	self.carryBaseOriginPos = if self.carryBaseFrame then self.carryBaseFrame.Position else UDim2.new()
	self.carryCountLabel = if carryCountNode and carryCountNode:IsA("TextLabel") then carryCountNode else nil
	self.container = containerNode
	self.template = tplNode
	self.overflowBadge = if overflowNode and overflowNode:IsA("Frame") then overflowNode else nil
	if self.overflowBadge then
		self.overflowScale = self.overflowBadge:FindFirstChildOfClass("UIScale")
		local countNode = self.overflowBadge:FindFirstChild("CountText")
		local shadowNode = self.overflowBadge:FindFirstChild("ShadowText")
		self.overflowCountText = if countNode and countNode:IsA("TextLabel") then countNode else nil
		self.overflowShadowText = if shadowNode and shadowNode:IsA("TextLabel") then shadowNode else nil
		self.overflowBadge.Visible = false
	end
	self.iconNormal = if typeof(rawNormal) == "string" then rawNormal else ""
	self.iconGold = if typeof(rawGold) == "string" then rawGold else ""
	self.iconDiamond = if typeof(rawDiamond) == "string" then rawDiamond else ""
	self.iconRunePainting = if typeof(rawRunePainting) == "string" then rawRunePainting else ""
	self.iconRunePainted = if typeof(rawRunePainted) == "string" then rawRunePainted else ""
	self.maxVisible = if typeof(rawMax) == "number" and rawMax >= 1 then math.floor(rawMax) else DEFAULT_MAX_VISIBLE
	self.stepY = if typeof(rawStepY) == "number" and rawStepY > 0 then rawStepY else DEFAULT_STEP_Y
	local fallbackMargin = if tplNode.Size.Y.Offset > 0 then tplNode.Size.Y.Offset + 6 else DEFAULT_OVERFLOW_TOP_MARGIN_Y
	self.overflowTopMarginY = if typeof(rawOverflowMargin) == "number" and rawOverflowMargin > 0
		then rawOverflowMargin
		else fallbackMargin
	tplNode.Visible = false
	activeView = self

	if localPlayer then
		self.scope:Connect(localPlayer:GetAttributeChangedSignal("CarryBodyStack"):Connect(function(): ()
			self:Refresh()
		end))
		self.scope:Connect(localPlayer:GetAttributeChangedSignal("CarryCapacity"):Connect(function(): ()
			self:Refresh()
		end))
		self.scope:Connect(localPlayer:GetAttributeChangedSignal("OpeningActive"):Connect(function(): ()
			SyncRootVisibility(self)
		end))
		self.scope:Connect(localPlayer:GetAttributeChangedSignal("CutsceneActive"):Connect(function(): ()
			SyncRootVisibility(self)
		end))
	end

	self:Refresh()
end

function View.Destroy(self: View): ()
	if activeView == self then
		activeView = nil
	end
	self.initialized = false
	self.pulseToken += 1
	self.overloadShakeEnds = 0
	StopShakeLoop(self)
	CancelAllTweens(self)
	self.scope:Destroy()
	for ghost in self.exitingFrames do
		if ghost.Parent then
			ghost:Destroy()
		end
	end
	table.clear(self.exitingFrames)
	for _, slot in self.slots do
		slot.animToken += 1
		if slot.frame.Parent then
			slot.frame:Destroy()
		end
	end
	table.clear(self.slots)
	table.clear(self.lastKeys)
	if self.rootScale then
		self.rootScale.Scale = 1
	end
	if self.root then
		self.root.Visible = false
	end
	self.root = nil
	self.rootScale = nil
	self.carryBaseFrame = nil
	self.carryCountLabel = nil
	self.container = nil
	self.template = nil
	self.overflowBadge = nil
	self.overflowScale = nil
	self.overflowCountText = nil
	self.overflowShadowText = nil
	self.lastTotalCount = 0
	self.lastOverflowCount = 0
	self.lastWasFull = false
end

return View
