-- 画符过程布偶说话气泡控制器：操作者使用 2D OverlayCanvas 投影气泡防裁切，旁观者沿用 3D BillboardGui
--!strict
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Shared = ReplicatedStorage:WaitForChild("Scripts"):WaitForChild("Shared")
local Config = require(Shared:WaitForChild("GameConfig"))
local Types = require(Shared:WaitForChild("GameTypes"))
local GameTexts = require(Shared:WaitForChild("GameTexts"))
local Sound = require(Shared:WaitForChild("GameSoundTool"))
local ProcessingTextTool = require(script.Parent.ProcessingTextTool)

local PaintSpeechBubble = {}
PaintSpeechBubble.__index = PaintSpeechBubble

export type StageConfig = {
	minProgress: number,
	volumeScale: number,
	playbackSpeed: number,
	baseFade: number,
	silent: boolean,
	textIds: { GameTexts.TextId },
}

type PaintSpeechConfig = {
	Enabled: boolean,
	SoundTemplateName: string,
	BystanderBubbleRange: number,
	BystanderSoundRange: number,
	BubbleWorldOffset: Vector3,
	OperatorBubbleWorldOffset: Vector3?,
	OperatorBubbleScale: number?,
	RepeatCooldownSeconds: number,
	BystanderActiveWindowSeconds: number,
	BubbleHoldSeconds: number,
	SilentBubbleHoldSeconds: number,
	FadeOutSeconds: number,
	PopInSeconds: number,
	Stages: { StageConfig },
}

export type StepContext = {
	now: number,
	paintId: string?,
	localProgress: number,
	drawing: boolean,
	flipping: boolean,
	visualClosing: boolean,
	snapshot: Types.Snapshot?,
	items: { [string]: Types.ItemView },
	resolveModel: (id: string) -> Model?,
}

type BubbleNodes = {
	root: Frame?,
	body: Frame?,
	tail: Frame?,
	line: TextLabel?,
	scale: UIScale?,
	bodyStroke: UIStroke?,
	tailStroke: UIStroke?,
}

export type Controller = typeof(setmetatable(
	{} :: {
		gui: BillboardGui?,
		nodes: BubbleNodes?,
		operatorGui: Frame?,
		operatorNodes: BubbleNodes?,
		operatorOverlay: Frame?,
		operatorScale: UIScale?,
		text: ProcessingTextTool.Controller,
		activeSound: Sound?,
		trackedId: string?,
		lastSpokenStage: number?,
		lastSpokenAt: number,
		lastTextId: GameTexts.TextId?,
		prevObservedId: string?,
		prevObservedProgress: number?,
		bystanderActiveUntil: number,
		silencedByItem: { [string]: boolean },
		activeHead: BasePart?,
		activeBaseFade: number,
		activeSilent: boolean,
		activeIsOperator: boolean,
		startedAt: number,
		holdEndsAt: number,
		fadeOutEndsAt: number,
		rng: Random,
		destroyed: boolean,
	},
	PaintSpeechBubble
))

local function GetConfig(): PaintSpeechConfig?
	return (Config.Npc :: any).PaintSpeech :: PaintSpeechConfig?
end

local function ResolveNodesFromRoot(root: Frame?): BubbleNodes
	local bodyInst = if root then root:FindFirstChild("Body") else nil
	local body = if bodyInst and bodyInst:IsA("Frame") then bodyInst else nil
	local tailInst = if root then root:FindFirstChild("Tail") else nil
	local tail = if tailInst and tailInst:IsA("Frame") then tailInst else nil
	local scaleInst = if root then root:FindFirstChild("BubbleScale") else nil
	local scale = if scaleInst and scaleInst:IsA("UIScale") then scaleInst else nil
	local lineInst = if body then body:FindFirstChild("Line") else nil
	local line = if lineInst and lineInst:IsA("TextLabel") then lineInst else nil
	local bodyStrokeInst = if body then body:FindFirstChildWhichIsA("UIStroke") else nil
	local bodyStroke = if bodyStrokeInst and bodyStrokeInst:IsA("UIStroke") then bodyStrokeInst else nil
	local tailStrokeInst = if tail then tail:FindFirstChildWhichIsA("UIStroke") else nil
	local tailStroke = if tailStrokeInst and tailStrokeInst:IsA("UIStroke") then tailStrokeInst else nil
	return {
		root = root,
		body = body,
		tail = tail,
		line = line,
		scale = scale,
		bodyStroke = bodyStroke,
		tailStroke = tailStroke,
	}
end

local function ResolveNodes(gui: BillboardGui): BubbleNodes
	local rootInst = gui:FindFirstChild("BubbleFrame")
	local root = if rootInst and rootInst:IsA("Frame") then rootInst else nil
	local nodes = ResolveNodesFromRoot(root)
	if not nodes.line then
		local fallbackLine = gui:FindFirstChild("Line")
		if fallbackLine and fallbackLine:IsA("TextLabel") then
			nodes.line = fallbackLine
		end
	end
	return nodes
end

local function DisableInputCapture(nodes: BubbleNodes): ()
	if nodes.root then
		nodes.root.Active = false
		nodes.root.Interactable = false
	end
	if nodes.body then
		nodes.body.Active = false
		nodes.body.Interactable = false
	end
	if nodes.tail then
		nodes.tail.Active = false
		nodes.tail.Interactable = false
	end
	if nodes.line then
		nodes.line.Active = false
		nodes.line.Interactable = false
	end
end

local function ApplyFade(nodes: BubbleNodes, bgFade: number, textFade: number?): ()
	local clampedBg = math.clamp(bgFade, 0, 1)
	local clampedText = math.clamp(if textFade ~= nil then textFade else bgFade, 0, 1)
	if nodes.line then
		nodes.line.TextTransparency = clampedText
	end
	if nodes.body then
		nodes.body.BackgroundTransparency = 0.08 + 0.92 * clampedBg
	elseif nodes.line then
		nodes.line.BackgroundTransparency = 0.12 + 0.88 * clampedBg
	end
	if nodes.tail then
		nodes.tail.BackgroundTransparency = 0.08 + 0.92 * clampedBg
	end
	if nodes.bodyStroke then
		nodes.bodyStroke.Transparency = 0.15 + 0.85 * clampedBg
	end
	if nodes.tailStroke then
		nodes.tailStroke.Transparency = 0.15 + 0.85 * clampedBg
	end
end

-- GuiObject.AbsolutePosition 在 IgnoreGuiInset = true 下仍处于扣除顶栏 GuiInset 后的坐标空间，必须与 WorldToScreenPoint 配对
local function UpdateOperatorOverlayPosition(
	gui: Frame,
	nodes: BubbleNodes,
	overlay: Frame,
	scaleObj: UIScale?,
	head: BasePart,
	camera: Camera
): ()
	local sp, onScreen = camera:WorldToScreenPoint(head.Position)
	if not onScreen or sp.Z <= 0 then
		gui.Visible = false
		return
	end
	local scale = if scaleObj then math.max(scaleObj.Scale, 0.001) else 1
	local headPx = Vector2.new(
		(sp.X - overlay.AbsolutePosition.X) / scale,
		(sp.Y - overlay.AbsolutePosition.Y) / scale
	)
	local edgeSp = camera:WorldToScreenPoint(head.Position + camera.CFrame.RightVector * (head.Size.X * 0.55))
	local headHalfW = math.clamp(math.abs(edgeSp.X - sp.X) / scale, 56, 130)
	local halfW = gui.Size.X.Offset * 0.5
	local side = if headPx.X > 1120 then -1 else 1
	local targetX = math.clamp(headPx.X + side * (headHalfW + 26 + halfW), halfW + 32, 1920 - halfW - 32)
	local targetY = math.clamp(headPx.Y - 12, 230, 900)
	gui.Position = UDim2.fromOffset(targetX, targetY)
	if nodes.tail then
		nodes.tail.Position = if side > 0 then UDim2.new(0, 2, 0.5, 0) else UDim2.new(1, -2, 0.5, 0)
	end
end

local function ResolveStageIndex(stages: { StageConfig }, progress: number): number
	local selected = 1
	for i = #stages, 1, -1 do
		if progress >= stages[i].minProgress then
			selected = i
			break
		end
	end
	return selected
end

local function StopSound(self: Controller): ()
	if self.activeSound then
		Sound.Stop(self.activeSound)
		self.activeSound = nil
	end
end

local function ResolveBubbleOffset(cfg: PaintSpeechConfig, isOperator: boolean): Vector3
	if isOperator and cfg.OperatorBubbleWorldOffset then
		return cfg.OperatorBubbleWorldOffset
	end
	return cfg.BubbleWorldOffset
end

local function HideBystanderGui(self: Controller): ()
	local gui = self.gui
	local nodes = self.nodes
	if nodes then
		if nodes.line then
			self.text:Clear(nodes.line)
		end
		if nodes.scale then
			nodes.scale.Scale = 1
		end
		if nodes.root then
			nodes.root.Visible = false
		end
		ApplyFade(nodes, 0)
	end
	if gui then
		gui.Enabled = false
		(gui :: any).Adornee = nil
	end
end

local function HideOperatorGui(self: Controller): ()
	local opGui = self.operatorGui
	local opNodes = self.operatorNodes
	if opNodes then
		if opNodes.line then
			self.text:Clear(opNodes.line)
		end
		if opNodes.scale then
			opNodes.scale.Scale = 1
		end
		ApplyFade(opNodes, 0)
	end
	if opGui then
		opGui.Visible = false
	end
end

local function HideBubble(self: Controller): ()
	HideBystanderGui(self)
	HideOperatorGui(self)
	self.activeHead = nil
	self.activeSilent = false
	self.activeIsOperator = false
	self.fadeOutEndsAt = 0
	self.holdEndsAt = 0
	self.startedAt = 0
end

local function EnsureOperatorGui(self: Controller): (Frame?, BubbleNodes?, Frame?, UIScale?)
	local localPlayer = Players.LocalPlayer
	local playerGui = if localPlayer then localPlayer:FindFirstChildOfClass("PlayerGui") else nil
	local screenGui = if playerGui then playerGui:FindFirstChild("GameScreenGui") else nil
	local overlayInst = if screenGui and screenGui:IsA("ScreenGui") then screenGui:FindFirstChild("OverlayCanvas") else nil
	local overlay = if overlayInst and overlayInst:IsA("Frame") then overlayInst else nil
	if not overlay then
		return nil, nil, nil, nil
	end
	local scaleObj = overlay:FindFirstChildOfClass("UIScale")

	if self.operatorGui and self.operatorGui.Parent == overlay and self.operatorNodes then
		self.operatorOverlay = overlay
		self.operatorScale = scaleObj
		return self.operatorGui, self.operatorNodes, overlay, scaleObj
	end

	if self.operatorGui then
		self.operatorGui:Destroy()
		self.operatorGui = nil
		self.operatorNodes = nil
	end

	local uiFolder = ReplicatedStorage:FindFirstChild("UI")
	local ritual = if uiFolder then uiFolder:FindFirstChild("PaintRitual") else nil
	local template = if ritual then ritual:FindFirstChild("OperatorSpeechBubble") else nil
	if not template or not template:IsA("Frame") then
		return nil, nil, nil, nil
	end

	local clone = template:Clone()
	clone.Name = "PaintSpeechBubbleOperator2D"
	clone.Visible = false
	local nodes = ResolveNodesFromRoot(clone)
	if not nodes.line then
		clone:Destroy()
		return nil, nil, nil, nil
	end
	DisableInputCapture(nodes)
	clone.Parent = overlay

	self.operatorGui = clone
	self.operatorNodes = nodes
	self.operatorOverlay = overlay
	self.operatorScale = scaleObj
	return clone, nodes, overlay, scaleObj
end

local function EnsureGui(self: Controller): (BillboardGui?, BubbleNodes?)
	if self.gui and self.gui.Parent and self.nodes then
		return self.gui, self.nodes
	end
	if self.gui then
		self.gui:Destroy()
		self.gui = nil
		self.nodes = nil
	end
	local uiFolder = ReplicatedStorage:FindFirstChild("UI")
	local template = if uiFolder then uiFolder:FindFirstChild("NpcSpeechBubble") else nil
	if not template or not template:IsA("BillboardGui") then
		return nil, nil
	end
	local localPlayer = Players.LocalPlayer
	local playerGui = if localPlayer then localPlayer:FindFirstChildOfClass("PlayerGui") else nil
	if not playerGui then
		return nil, nil
	end
	local clone = template:Clone()
	clone.Name = "PaintSpeechBubbleRuntime"
	clone.Enabled = false
	local nodes = ResolveNodes(clone)
	if not nodes.line then
		clone:Destroy()
		return nil, nil
	end
	DisableInputCapture(nodes)
	if nodes.root then
		nodes.root.Visible = false
	end
	clone.Parent = playerGui
	self.gui = clone
	self.nodes = nodes
	return clone, nodes
end

local function PickTextId(self: Controller, textIds: { GameTexts.TextId }): GameTexts.TextId?
	local count = #textIds
	if count == 0 then
		return nil
	end
	if count == 1 then
		return textIds[1]
	end
	local candidateIndex = self.rng:NextInteger(1, count)
	local chosen: GameTexts.TextId = textIds[candidateIndex]
	if chosen == self.lastTextId then
		chosen = textIds[(candidateIndex % count) + 1]
	end
	return chosen
end

local function PlayWhisper(
	self: Controller,
	cfg: PaintSpeechConfig,
	stageCfg: StageConfig,
	head: BasePart,
	isOperator: boolean,
	distance: number
): ()
	StopSound(self)
	if stageCfg.silent or stageCfg.volumeScale <= 0 then
		return
	end
	local distFactor = 1
	local position: Vector3? = nil
	if not isOperator then
		local maxRange = cfg.BystanderSoundRange
		if distance > maxRange then
			return
		end
		distFactor = math.clamp(1 - distance / math.max(maxRange, 0.01), 0.15, 1)
		position = head.Position
	end
	local template = Sound.GetSoundTemplate(cfg.SoundTemplateName)
	if not template then
		return
	end
	local sound = Sound.PlayTemplate(template, position, stageCfg.volumeScale * distFactor, false)
	if sound then
		sound.PlaybackSpeed = template.PlaybackSpeed * stageCfg.playbackSpeed
		sound.Looped = false
		self.activeSound = sound
	end
end

local function TriggerLine(
	self: Controller,
	cfg: PaintSpeechConfig,
	stageIndex: number,
	stageCfg: StageConfig,
	textId: GameTexts.TextId,
	head: BasePart,
	isOperator: boolean,
	distance: number,
	now: number
): ()
	local activeNodes: BubbleNodes
	if isOperator then
		HideBystanderGui(self)
		local opGui, opNodes, overlay, scaleObj = EnsureOperatorGui(self)
		local camera = workspace.CurrentCamera
		if not opGui or not opNodes or not opNodes.line or not overlay or not camera then
			return
		end
		DisableInputCapture(opNodes)
		opNodes.line.AutoLocalize = false
		opNodes.line.TextWrapped = false
		opNodes.line.TextScaled = false
		self.text:Bind(opNodes.line, { textId = textId })
		opGui.Visible = true
		UpdateOperatorOverlayPosition(opGui, opNodes, overlay, scaleObj, head, camera)
		if opNodes.scale then
			opNodes.scale.Scale = 0.85
		end
		activeNodes = opNodes
	else
		HideOperatorGui(self)
		local gui, nodes = EnsureGui(self)
		if not gui or not nodes or not nodes.line then
			return
		end
		local localPlayer = Players.LocalPlayer
		local playerGui = if localPlayer then localPlayer:FindFirstChildOfClass("PlayerGui") else nil
		if not playerGui then
			return
		end
		DisableInputCapture(nodes)
		gui.Adornee = head
		-- 当前引擎构建下 AlwaysOnTop = true 会导致 BillboardGui 不渲染，旁观者气泡保持 false 并设合理 MaxDistance
		gui.AlwaysOnTop = false
		gui.StudsOffset = Vector3.zero
		gui.StudsOffsetWorldSpace = ResolveBubbleOffset(cfg, false)
		gui.MaxDistance = cfg.BystanderBubbleRange + 6
		gui.Parent = playerGui
		gui.Enabled = true

		nodes.line.AutoLocalize = false
		nodes.line.TextWrapped = true
		nodes.line.TextScaled = true
		self.text:Bind(nodes.line, { textId = textId })
		if nodes.root then
			nodes.root.Visible = true
		end
		if nodes.scale then
			nodes.scale.Scale = 0.85
		end
		activeNodes = nodes
	end

	self.activeHead = head
	self.activeBaseFade = stageCfg.baseFade
	self.activeSilent = stageCfg.silent == true
	self.activeIsOperator = isOperator
	self.startedAt = now
	local holdSeconds = if stageCfg.silent then cfg.SilentBubbleHoldSeconds else cfg.BubbleHoldSeconds
	self.holdEndsAt = now + math.max(holdSeconds, 0.2)
	self.fadeOutEndsAt = self.holdEndsAt + math.max(cfg.FadeOutSeconds, 0.05)
	local baseBgFade = if self.activeSilent then math.min(stageCfg.baseFade, 0.24) else stageCfg.baseFade
	local baseTextFade = if self.activeSilent then math.min(stageCfg.baseFade * 0.35, 0.15) else stageCfg.baseFade * 0.75
	ApplyFade(activeNodes, baseBgFade, baseTextFade)

	self.lastSpokenStage = stageIndex
	self.lastSpokenAt = now
	self.lastTextId = textId

	PlayWhisper(self, cfg, stageCfg, head, isOperator, distance)
end

local function PruneSilenced(self: Controller, items: { [string]: Types.ItemView }): ()
	for id in self.silencedByItem do
		local item = items[id]
		if not item or item.location ~= "Table" then
			self.silencedByItem[id] = nil
		end
	end
end

function PaintSpeechBubble.new(): Controller
	return setmetatable({
		gui = nil,
		nodes = nil,
		operatorGui = nil,
		operatorNodes = nil,
		operatorOverlay = nil,
		operatorScale = nil,
		text = ProcessingTextTool.new(),
		activeSound = nil,
		trackedId = nil,
		lastSpokenStage = nil,
		lastSpokenAt = 0,
		lastTextId = nil,
		prevObservedId = nil,
		prevObservedProgress = nil,
		bystanderActiveUntil = 0,
		silencedByItem = {},
		activeHead = nil,
		activeBaseFade = 0,
		activeSilent = false,
		activeIsOperator = false,
		startedAt = 0,
		holdEndsAt = 0,
		fadeOutEndsAt = 0,
		rng = Random.new(),
		destroyed = false,
	}, PaintSpeechBubble)
end

function PaintSpeechBubble.Clear(self: Controller): ()
	StopSound(self)
	HideBubble(self)
	self.trackedId = nil
	self.lastSpokenStage = nil
	self.lastSpokenAt = 0
	self.lastTextId = nil
	self.prevObservedId = nil
	self.prevObservedProgress = nil
	self.bystanderActiveUntil = 0
end

function PaintSpeechBubble.Step(self: Controller, ctx: StepContext): ()
	if self.destroyed then
		return
	end
	local cfg = GetConfig()
	if not cfg or not cfg.Enabled then
		self:Clear()
		return
	end
	local stages = cfg.Stages :: { StageConfig }?
	if not stages or #stages == 0 then
		self:Clear()
		return
	end

	PruneSilenced(self, ctx.items)

	local now = ctx.now
	local targetId: string? = nil
	local isOperator = false
	local progress = 0
	local activelyPainting = false

	if ctx.paintId then
		local item = ctx.items[ctx.paintId]
		if not item or ctx.visualClosing or item.stage == "Painted" then
			self:Clear()
			return
		end
		isOperator = true
		targetId = ctx.paintId
		progress = math.clamp(math.max(item.progress or 0, ctx.localProgress or 0), 0, 1)
		activelyPainting = ctx.drawing and not ctx.flipping and not ctx.visualClosing
		self.prevObservedId = nil
		self.prevObservedProgress = nil
		self.bystanderActiveUntil = 0
	else
		local snapshot = ctx.snapshot
		if not snapshot or not snapshot.tableId or not snapshot.painter then
			self:Clear()
			return
		end
		local candidateId = snapshot.tableId
		local item = ctx.items[candidateId]
		if not item or item.location ~= "Table" or item.paintSlot ~= nil or item.stage == "Painted" then
			self:Clear()
			return
		end
		isOperator = false
		targetId = candidateId
		progress = math.clamp(item.progress or 0, 0, 1)
		if self.prevObservedId ~= candidateId then
			self.prevObservedId = candidateId
			self.prevObservedProgress = progress
			if progress > 0 then
				self.bystanderActiveUntil = now + cfg.BystanderActiveWindowSeconds
			else
				self.bystanderActiveUntil = 0
			end
		elseif progress > (self.prevObservedProgress or 0) + 0.002 then
			self.prevObservedProgress = progress
			self.bystanderActiveUntil = now + cfg.BystanderActiveWindowSeconds
		end
		activelyPainting = now <= self.bystanderActiveUntil
	end

	if not targetId then
		self:Clear()
		return
	end
	local activeTargetId: string = targetId
	local model = ctx.resolveModel(activeTargetId)
	local headInst = if model then model:FindFirstChild("Head") else nil
	local head = if headInst and headInst:IsA("BasePart") and headInst:IsDescendantOf(workspace) then headInst else nil
	local camera = workspace.CurrentCamera
	if not head or not camera then
		HideBubble(self)
		StopSound(self)
		return
	end

	local distance = (head.Position - camera.CFrame.Position).Magnitude
	if not isOperator and distance > cfg.BystanderBubbleRange then
		HideBubble(self)
		StopSound(self)
		return
	end

	if self.trackedId ~= activeTargetId then
		StopSound(self)
		HideBubble(self)
		self.trackedId = activeTargetId
		self.lastSpokenStage = nil
		self.lastSpokenAt = 0
		self.lastTextId = nil
	end

	local stageIndex = ResolveStageIndex(stages, progress)
	local stageCfg: StageConfig = stages[stageIndex]

	if not self.silencedByItem[activeTargetId] then
		local shouldTrigger = false
		if self.lastSpokenStage == nil and activelyPainting then
			shouldTrigger = true
		elseif self.lastSpokenStage ~= nil and stageIndex > self.lastSpokenStage and (activelyPainting or not isOperator) then
			shouldTrigger = true
		elseif
			self.lastSpokenStage == stageIndex
			and not stageCfg.silent
			and activelyPainting
			and (now - self.lastSpokenAt) >= cfg.RepeatCooldownSeconds
		then
			shouldTrigger = true
		end

		if shouldTrigger then
			local textId: GameTexts.TextId? = PickTextId(self, stageCfg.textIds)
			if textId then
				TriggerLine(self, cfg, stageIndex, stageCfg, textId, head, isOperator, distance, now)
				if stageCfg.silent then
					self.silencedByItem[activeTargetId] = true
				end
			end
		end
	end

	local activeNodes: BubbleNodes? = nil
	if self.activeIsOperator then
		if self.operatorGui and self.operatorGui.Visible and self.operatorNodes then
			activeNodes = self.operatorNodes
		end
	else
		if self.gui and self.gui.Enabled and self.nodes then
			activeNodes = self.nodes
		end
	end

	if activeNodes then
		if now >= self.fadeOutEndsAt then
			HideBubble(self)
			StopSound(self)
		else
			self.activeHead = head
			if self.activeIsOperator then
				local opGui = self.operatorGui
				local overlay = self.operatorOverlay
				if opGui and overlay then
					UpdateOperatorOverlayPosition(opGui, activeNodes, overlay, self.operatorScale, head, camera)
				end
			else
				local gui = self.gui
				if gui then
					if gui.Adornee ~= head then
						gui.Adornee = head
					end
					gui.StudsOffset = Vector3.zero
					gui.StudsOffsetWorldSpace = ResolveBubbleOffset(cfg, false)
				end
			end
			local popDuration = math.max(cfg.PopInSeconds, 0.01)
			local popT = math.clamp((now - self.startedAt) / popDuration, 0, 1)
			local easedPop = 1 - (1 - popT) * (1 - popT)
			if activeNodes.scale then
				activeNodes.scale.Scale = 0.85 + 0.15 * easedPop
			end
			local fadeOutAlpha = 0
			if now > self.holdEndsAt then
				fadeOutAlpha = math.clamp((now - self.holdEndsAt) / math.max(self.fadeOutEndsAt - self.holdEndsAt, 0.01), 0, 1)
			end
			local baseBgFade = if self.activeSilent then math.min(self.activeBaseFade, 0.24) else self.activeBaseFade
			local baseTextFade = if self.activeSilent then math.min(self.activeBaseFade * 0.35, 0.15) else self.activeBaseFade * 0.75
			local bgFade = baseBgFade + (1 - baseBgFade) * fadeOutAlpha
			local textFade = baseTextFade + (1 - baseTextFade) * fadeOutAlpha
			ApplyFade(activeNodes, bgFade, textFade)
		end
	end
end

function PaintSpeechBubble.Destroy(self: Controller): ()
	if self.destroyed then
		return
	end
	self.destroyed = true
	self:Clear()
	if self.gui then
		self.gui:Destroy()
		self.gui = nil
		self.nodes = nil
	end
	if self.operatorGui then
		self.operatorGui:Destroy()
		self.operatorGui = nil
		self.operatorNodes = nil
	end
	self.operatorOverlay = nil
	self.operatorScale = nil
	self.text:Destroy()
	table.clear(self.silencedByItem)
end

return PaintSpeechBubble
