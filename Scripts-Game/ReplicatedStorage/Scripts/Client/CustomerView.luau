-- 客户端客人模型、龙头演出隔离及提交晶石/抛出钞票表现控制器
--!strict
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local Shared = ReplicatedStorage:WaitForChild("Scripts"):WaitForChild("Shared")
local Config = require(Shared:WaitForChild("GameConfig"))
local Types = require(Shared:WaitForChild("GameTypes"))
local ModelTemplates = require(Shared:WaitForChild("ModelTemplates"))
local VisualRules = require(Shared:WaitForChild("VisualRules"))
local GameSoundTool = require(Shared:WaitForChild("GameSoundTool"))

local CustomerView = {}
CustomerView.__index = CustomerView

local rng = Random.new()

type DragonPartEntry = {
	part: BasePart,
	baseLocal: number,
	baseCanCollide: boolean,
	baseCanTouch: boolean,
	baseCanQuery: boolean,
	baseCastShadow: boolean,
}

type DragonToggleEntry = {
	inst: Instance,
	baseEnabled: boolean,
}

type ActiveCustomerModel = {
	templateName: string,
	model: Model,
	primary: BasePart,
	groundHalfHeight: number,
	topOffsetY: number,
	partLocals: { { part: BasePart, baseLocal: number } },
	walkTrack: AnimationTrack?,
	idleTrack: AnimationTrack?,
	isMoving: boolean,
	isHiddenAtSky: boolean?,
	lastAppliedFadeAlpha: number?,
	lastPivotCFrame: CFrame?,
}

type CrystalFlight = {
	model: Model,
	fromPos: Vector3,
	toOffset: Vector3,
	startAt: number,
	duration: number,
	spinAxis: Vector3,
	spawned: boolean,
}

type CashFlight = {
	model: Model,
	core: BasePart,
	trail: Trail?,
	emitter: ParticleEmitter?,
	light: PointLight?,
	visualParts: { BasePart },
	fromPos: Vector3,
	scatterOffset: Vector3,
	flutterDir: Vector3,
	flutterPhase: number,
	targetPlayer: Player?,
	lastTargetPos: Vector3,
	startAt: number,
	duration: number,
	spinPhase: number,
	spawned: boolean,
	burstAt: number?,
}

type PendingSpeech = {
	soundName: string,
	text: string,
	duration: number,
	startAt: number,
}

type BubbleNodes = {
	root: Frame?,
	scale: UIScale?,
	body: Frame?,
	bodyBaseTrans: number,
	tail: Frame?,
	tailBaseTrans: number,
	line: TextLabel?,
	strokes: { { inst: UIStroke, baseTrans: number } },
}

type ActiveSpeech = {
	soundHandle: GameSoundTool.SoundHandle?,
	gui: BillboardGui?,
	nodes: BubbleNodes?,
	startedAt: number,
	holdEndsAt: number,
	fadeOutEndsAt: number,
}

export type View = typeof(setmetatable(
	{} :: {
		container: Folder,
		standFloorPos: Vector3,
		hiddenFloorPos: Vector3,
		dragonParts: { DragonPartEntry },
		dragonToggles: { DragonToggleEntry },
		dragonVisible: boolean?,
		cutsceneActive: boolean,
		cutsceneConn: RBXScriptConnection?,
		state: Types.CustomerState?,
		activeModel: ActiveCustomerModel?,
		crystalFlights: { CrystalFlight },
		cashFlights: { CashFlight },
		pendingSpeech: PendingSpeech?,
		activeSpeech: ActiveSpeech?,
		destroyed: boolean,
	},
	CustomerView
))

local function SetToggleEnabled(inst: Instance, enabled: boolean): ()
	if inst:IsA("Highlight") then
		inst.Enabled = enabled
	elseif inst:IsA("Light") then
		inst.Enabled = enabled
	elseif inst:IsA("ParticleEmitter") then
		inst.Enabled = enabled
	elseif inst:IsA("Beam") then
		inst.Enabled = enabled
	end
end

local function GetToggleEnabled(inst: Instance): boolean?
	if inst:IsA("Highlight") then
		return inst.Enabled
	elseif inst:IsA("Light") then
		return inst.Enabled
	elseif inst:IsA("ParticleEmitter") then
		return inst.Enabled
	elseif inst:IsA("Beam") then
		return inst.Enabled
	end
	return nil
end

local function ResolveStandFloor(district: Instance): Vector3
	local submitAnchor = district:FindFirstChild("SummoningSubmitAnchor")
	local summoning = district:FindFirstChild("summoning")
	local fogPart = if summoning then summoning:FindFirstChild("Fog") else nil
	local refPos = if submitAnchor and submitAnchor:IsA("BasePart")
		then submitAnchor.Position
		elseif fogPart and fogPart:IsA("BasePart") then fogPart.Position
		else Vector3.new(65.2, 1.5, 12.6)

	local params = RaycastParams.new()
	params.FilterType = Enum.RaycastFilterType.Exclude
	local exclude: { Instance } = {}
	if summoning then
		table.insert(exclude, summoning)
	end
	if submitAnchor then
		table.insert(exclude, submitAnchor)
	end
	params.FilterDescendantsInstances = exclude
	local hit = workspace:Raycast(Vector3.new(refPos.X, refPos.Y + 12, refPos.Z), Vector3.new(0, -32, 0), params)
	local floorY = if hit then hit.Position.Y else 0.1
	return Vector3.new(refPos.X, floorY, refPos.Z) + Config.Customer.StandOffset
end

local function CollectDragonEntries(district: Instance): ({ DragonPartEntry }, { DragonToggleEntry })
	local parts: { DragonPartEntry } = {}
	local toggles: { DragonToggleEntry } = {}
	local summoning = district:FindFirstChild("summoning")
	local generated = if summoning then summoning:FindFirstChild("Generated") else nil
	local circle = if generated then generated:FindFirstChild("SummoningCircle") else nil
	if not circle then
		return parts, toggles
	end
	for _, desc in circle:GetDescendants() do
		if desc:IsA("BasePart") then
			table.insert(parts, {
				part = desc,
				baseLocal = desc.LocalTransparencyModifier,
				baseCanCollide = desc.CanCollide,
				baseCanTouch = desc.CanTouch,
				baseCanQuery = desc.CanQuery,
				baseCastShadow = desc.CastShadow,
			})
		else
			local enabled = GetToggleEnabled(desc)
			if enabled ~= nil then
				table.insert(toggles, {
					inst = desc,
					baseEnabled = enabled,
				})
			end
		end
	end
	return parts, toggles
end

local function LoadAnimTrack(animator: Animator, animId: string, looped: boolean): AnimationTrack?
	if animId == "" then
		return nil
	end
	local anim = Instance.new("Animation")
	anim.AnimationId = animId
	local ok, track = pcall(function(): AnimationTrack
		return animator:LoadAnimation(anim)
	end)
	anim:Destroy()
	if ok and track then
		track.Looped = looped
		return track
	end
	return nil
end

local function BuildCustomerModel(container: Folder, templateName: string): ActiveCustomerModel?
	local template = ModelTemplates.FindCharacter(templateName)
	if not template then
		return nil
	end
	local model = template:Clone()
	local partLocals: { { part: BasePart, baseLocal: number } } = {}
	local primary = model.PrimaryPart
	if not primary then
		local hrp = model:FindFirstChild("HumanoidRootPart", true)
		if hrp and hrp:IsA("BasePart") then
			primary = hrp
			model.PrimaryPart = hrp
		end
	end
	if not primary then
		for _, desc in model:GetDescendants() do
			if desc:IsA("BasePart") then
				primary = desc
				model.PrimaryPart = desc
				break
			end
		end
	end
	if not primary then
		model:Destroy()
		return nil
	end

	local hum = model:FindFirstChildOfClass("Humanoid")
	if hum then
		hum.DisplayDistanceType = Enum.HumanoidDisplayDistanceType.None
		hum.HealthDisplayType = Enum.HumanoidHealthDisplayType.AlwaysOff
		hum.EvaluateStateMachine = false
	end

	for _, desc in model:GetDescendants() do
		if desc:IsA("BasePart") then
			desc.CanCollide = false
			desc.CanTouch = false
			desc.CanQuery = false
			desc.Anchored = if hum then desc == primary else true
			table.insert(partLocals, {
				part = desc,
				baseLocal = desc.LocalTransparencyModifier,
			})
		elseif desc:IsA("LuaSourceContainer") or desc:IsA("Sound") then
			desc:Destroy()
		end
	end

	local cf, size = model:GetBoundingBox()
	local topOffsetY = math.max(1.0, (cf.Position.Y + size.Y * 0.5) - primary.Position.Y)
	local halfHeightAttr = model:GetAttribute("GroundHalfHeight")
	local groundHalfHeight: number
	if typeof(halfHeightAttr) == "number" and halfHeightAttr > 0 then
		groundHalfHeight = halfHeightAttr
	else
		groundHalfHeight = primary.Position.Y - (cf.Position.Y - size.Y * 0.5)
	end

	model:PivotTo(CFrame.new(0, 200, 0))
	model.Parent = container

	local walkTrack: AnimationTrack? = nil
	local idleTrack: AnimationTrack? = nil
	if hum then
		local animator = hum:FindFirstChildOfClass("Animator") or Instance.new("Animator", hum)
		local animSet = if hum.RigType == Enum.HumanoidRigType.R15
			then Config.Assets.Animations.R15
			else Config.Assets.Animations.R6
		walkTrack = LoadAnimTrack(animator, animSet.Walk, true)
		idleTrack = LoadAnimTrack(animator, animSet.Idle, true)
		if idleTrack then
			idleTrack:Play(0.1)
		end
	end

	return {
		templateName = templateName,
		model = model,
		primary = primary,
		groundHalfHeight = groundHalfHeight,
		topOffsetY = topOffsetY,
		partLocals = partLocals,
		walkTrack = walkTrack,
		idleTrack = idleTrack,
		isMoving = false,
	}
end

local function DestroyCustomerModel(active: ActiveCustomerModel?): ()
	if not active then
		return
	end
	if active.walkTrack then
		pcall(function()
			active.walkTrack:Stop(0)
			active.walkTrack:Destroy()
		end)
	end
	if active.idleTrack then
		pcall(function()
			active.idleTrack:Stop(0)
			active.idleTrack:Destroy()
		end)
	end
	if active.model.Parent then
		active.model:Destroy()
	end
end

local function CreateCrystalVisual(container: Folder, quality: number?): Model?
	local template = ModelTemplates.FindItem("Potion")
	if not template then
		return nil
	end
	local clone = template:Clone()
	VisualRules.ApplyPotionColor(clone, quality)
	local model = Instance.new("Model")
	model.Name = "CustomerCrystalVfx"
	for _, child in clone:GetChildren() do
		child.Parent = model
	end
	clone:Destroy()

	local primary: BasePart? = nil
	for _, desc in model:GetDescendants() do
		if desc:IsA("LuaSourceContainer") or desc:IsA("TouchTransmitter") or desc:IsA("Sound") then
			desc:Destroy()
		elseif desc:IsA("BasePart") then
			desc.Anchored = true
			desc.CanCollide = false
			desc.CanTouch = false
			desc.CanQuery = false
			desc.CastShadow = false
			if not primary or desc.Name == "Handle" then
				primary = desc
			end
		end
	end
	if not primary then
		model:Destroy()
		return nil
	end
	model.PrimaryPart = primary
	model:PivotTo(CFrame.new(0, 200, 0))
	model.Parent = container
	return model
end

local function CreateCashVisual(container: Folder): (Model?, BasePart?, Trail?, ParticleEmitter?, PointLight?, { BasePart })
	local template = ModelTemplates.FindEffect("CustomerCash")
	if not template then
		return nil, nil, nil, nil, nil, {}
	end
	local clone = template:Clone()
	local core = clone.PrimaryPart or clone:FindFirstChild("CashCore")
	if not core or not core:IsA("BasePart") then
		clone:Destroy()
		return nil, nil, nil, nil, nil, {}
	end
	clone.PrimaryPart = core
	local visualParts: { BasePart } = {}
	for _, desc in clone:GetDescendants() do
		if desc:IsA("BasePart") then
			desc.CanCollide = false
			desc.CanTouch = false
			desc.CanQuery = false
			desc.CastShadow = false
			desc.Anchored = (desc == core)
			if desc ~= core and desc.Transparency < 1 then
				table.insert(visualParts, desc)
			end
		end
	end
	local trail = clone:FindFirstChildWhichIsA("Trail", true)
	if trail then
		trail.Enabled = false
	end
	local emitter = clone:FindFirstChildWhichIsA("ParticleEmitter", true)
	if emitter then
		emitter.Enabled = false
	end
	local light = clone:FindFirstChildWhichIsA("PointLight", true)
	clone:PivotTo(CFrame.new(0, 200, 0))
	clone.Parent = container
	return clone, core, trail, emitter, light, visualParts
end

local function ResolveTargetChestPosition(player: Player?, fallback: Vector3): Vector3
	if player and player.Parent == Players then
		local char = player.Character
		local hrp = if char then char:FindFirstChild("HumanoidRootPart") else nil
		if hrp and hrp:IsA("BasePart") then
			return hrp.Position + Vector3.new(0, 0.5, 0)
		end
	end
	return fallback
end

local function CollectBubbleNodes(gui: BillboardGui): BubbleNodes
	local rootInst = gui:FindFirstChild("BubbleFrame")
	local root = if rootInst and rootInst:IsA("Frame") then rootInst else nil
	local scaleInst = if root then root:FindFirstChild("BubbleScale") else nil
	local scale = if scaleInst and scaleInst:IsA("UIScale") then scaleInst else nil
	local bodyInst = if root then root:FindFirstChild("Body") else nil
	local body = if bodyInst and bodyInst:IsA("Frame") then bodyInst else nil
	local tailInst = if root then root:FindFirstChild("Tail") else nil
	local tail = if tailInst and tailInst:IsA("Frame") then tailInst else nil
	local lineInst = if body then body:FindFirstChild("Line") else gui:FindFirstChild("Line", true)
	local line = if lineInst and lineInst:IsA("TextLabel") then lineInst else nil
	local strokes: { { inst: UIStroke, baseTrans: number } } = {}
	for _, desc in gui:GetDescendants() do
		if desc:IsA("UIStroke") then
			table.insert(strokes, { inst = desc, baseTrans = desc.Transparency })
		end
	end
	return {
		root = root,
		scale = scale,
		body = body,
		bodyBaseTrans = if body then body.BackgroundTransparency else 0.06,
		tail = tail,
		tailBaseTrans = if tail then tail.BackgroundTransparency else 0.06,
		line = line,
		strokes = strokes,
	}
end

local function ApplyBubbleVisual(nodes: BubbleNodes, alpha: number, popScale: number): ()
	local clamped = math.clamp(alpha, 0, 1)
	if nodes.scale then
		nodes.scale.Scale = popScale
	end
	if nodes.body then
		nodes.body.BackgroundTransparency = math.clamp(nodes.bodyBaseTrans + (1 - nodes.bodyBaseTrans) * (1 - clamped), 0, 1)
	end
	if nodes.tail then
		nodes.tail.BackgroundTransparency = math.clamp(nodes.tailBaseTrans + (1 - nodes.tailBaseTrans) * (1 - clamped), 0, 1)
	end
	if nodes.line then
		nodes.line.TextTransparency = 1 - clamped
	end
	for _, entry in nodes.strokes do
		entry.inst.Transparency = math.clamp(entry.baseTrans + (1 - entry.baseTrans) * (1 - clamped), 0, 1)
	end
end

local function ClearActiveSpeech(self: View): ()
	local speech = self.activeSpeech
	if not speech then
		return
	end
	self.activeSpeech = nil
	if speech.soundHandle then
		speech.soundHandle:Stop()
	end
	if speech.gui and speech.gui.Parent then
		speech.gui:Destroy()
	end
end

local function StartSpeech(self: View, pending: PendingSpeech, now: number): ()
	ClearActiveSpeech(self)
	local active = self.activeModel
	local speechPos = self:GetChestPosition()
	local soundHandle = GameSoundTool.PlayHandle(pending.soundName, speechPos)

	local gui: BillboardGui? = nil
	local nodes: BubbleNodes? = nil
	local uiFolder = ReplicatedStorage:FindFirstChild("UI")
	local templateName = Config.Customer.BubbleTemplateName or "CustomerSpeechBubble"
	local template = if uiFolder then (uiFolder:FindFirstChild(templateName) or uiFolder:FindFirstChild("NpcSpeechBubble")) else nil
	local localPlayer = Players.LocalPlayer
	local playerGui = if localPlayer then localPlayer:FindFirstChildOfClass("PlayerGui") else nil
	if template and template:IsA("BillboardGui") and playerGui and active and active.primary.Parent then
		local clone = template:Clone()
		local clearance = Config.Customer.BubbleHeadClearance or 1.6
		clone.Adornee = active.primary
		clone.StudsOffset = Vector3.zero
		clone.StudsOffsetWorldSpace = Vector3.new(0, active.topOffsetY + clearance, 0)
		local collected = CollectBubbleNodes(clone)
		if collected.line then
			collected.line.AutoLocalize = false
			collected.line.TextWrapped = true
			collected.line.TextScaled = true
			collected.line.Text = pending.text
		end
		if collected.root then
			collected.root.Visible = true
		end
		ApplyBubbleVisual(collected, 0, 0.82)
		clone.Enabled = true
		clone.Parent = playerGui
		gui = clone
		nodes = collected
	end

	local duration = math.max(0.5, pending.duration)
	local fadeOut = math.max(0.05, Config.Customer.BubbleFadeOutSeconds or 0.35)
	self.activeSpeech = {
		soundHandle = soundHandle,
		gui = gui,
		nodes = nodes,
		startedAt = now,
		holdEndsAt = now + duration,
		fadeOutEndsAt = now + duration + fadeOut,
	}
end

function CustomerView.new(district: Instance): View
	local localPlayer = Players.LocalPlayer
	local container = Instance.new("Folder")
	container.Name = "CustomerViewRuntime"
	container.Parent = workspace

	local standFloorPos = ResolveStandFloor(district)
	local hiddenFloorPos = standFloorPos + Vector3.new(Config.Customer.WalkDistance, 0, 0)
	local dragonParts, dragonToggles = CollectDragonEntries(district)
	local cutsceneActive = localPlayer:GetAttribute("CutsceneActive") == true

	local self = setmetatable({
		container = container,
		standFloorPos = standFloorPos,
		hiddenFloorPos = hiddenFloorPos,
		dragonParts = dragonParts,
		dragonToggles = dragonToggles,
		dragonVisible = nil :: boolean?,
		cutsceneActive = cutsceneActive,
		cutsceneConn = nil :: RBXScriptConnection?,
		state = nil :: Types.CustomerState?,
		activeModel = nil :: ActiveCustomerModel?,
		crystalFlights = {},
		cashFlights = {},
		pendingSpeech = nil :: PendingSpeech?,
		activeSpeech = nil :: ActiveSpeech?,
		destroyed = false,
	}, CustomerView)

	self:SetDragonVisible(cutsceneActive)
	self.cutsceneConn = localPlayer:GetAttributeChangedSignal("CutsceneActive"):Connect(function(): ()
		if self.destroyed then
			return
		end
		local active = localPlayer:GetAttribute("CutsceneActive") == true
		self.cutsceneActive = active
		self:SetDragonVisible(active)
		if active then
			self.pendingSpeech = nil
			ClearActiveSpeech(self)
		end
	end)

	return self
end

function CustomerView.SetDragonVisible(self: View, visible: boolean): ()
	if self.dragonVisible == visible then
		return
	end
	self.dragonVisible = visible
	for _, entry in self.dragonParts do
		if entry.part.Parent then
			entry.part.LocalTransparencyModifier = if visible then entry.baseLocal else 1
			entry.part.CanCollide = if visible then entry.baseCanCollide else false
			entry.part.CanTouch = if visible then entry.baseCanTouch else false
			entry.part.CanQuery = if visible then entry.baseCanQuery else false
			entry.part.CastShadow = if visible then entry.baseCastShadow else false
		end
	end
	for _, entry in self.dragonToggles do
		if entry.inst.Parent then
			SetToggleEnabled(entry.inst, if visible then entry.baseEnabled else false)
		end
	end
end

function CustomerView.ApplySnapshot(self: View, snapshot: Types.Snapshot?): ()
	if self.destroyed or not snapshot then
		return
	end
	self.state = snapshot.customer
end

function CustomerView.GetChestPosition(self: View): Vector3
	local active = self.activeModel
	if active and active.primary.Parent and not self.cutsceneActive then
		return active.primary.Position + Vector3.new(0, 0.8, 0)
	end
	return self.standFloorPos + Vector3.new(0, 4.0, 0)
end

function CustomerView.PlayTrade(self: View, trade: Types.CustomerTrade): ()
	if self.destroyed or self.cutsceneActive then
		return
	end
	local now = workspace:GetServerTimeNow()
	local count = math.max(1, trade.potionCount)
	self.pendingSpeech = nil
	ClearActiveSpeech(self)
	if trade.voiceSoundName and trade.voiceSoundName ~= "" and trade.voiceText and trade.voiceText ~= "" then
		local voiceDelay = math.max(0, Config.Customer.VoiceDelaySeconds or Config.Customer.CoinTossDelaySeconds or 0.45)
		local voiceDuration = math.max(0.5, trade.voiceDuration or 2.0)
		self.pendingSpeech = {
			soundName = trade.voiceSoundName,
			text = trade.voiceText,
			duration = voiceDuration,
			startAt = now + voiceDelay,
		}
	end
	local crystalCount = math.clamp(count, 1, Config.Customer.CrystalVisualMax)
	for i = 1, crystalCount do
		local quality = if trade.qualities and #trade.qualities > 0
			then (trade.qualities[((i - 1) % #trade.qualities) + 1] or 1)
			else 1
		local model = CreateCrystalVisual(self.container, quality)
		if model then
			local offset = Vector3.new(rng:NextNumber(-0.7, 0.7), rng:NextNumber(1.3, 2.1), rng:NextNumber(-0.7, 0.7))
			table.insert(self.crystalFlights, {
				model = model,
				fromPos = trade.fromPosition + offset,
				toOffset = Vector3.new(rng:NextNumber(-0.35, 0.35), rng:NextNumber(-0.25, 0.35), rng:NextNumber(-0.35, 0.35)),
				startAt = now + (i - 1) * Config.Customer.CrystalStaggerSeconds,
				duration = math.max(0.1, Config.Customer.CrystalFlySeconds),
				spinAxis = Vector3.new(rng:NextNumber(-1, 1), rng:NextNumber(-1, 1), rng:NextNumber(-1, 1)).Unit,
				spawned = false,
			})
		end
	end

	local targets: { Player } = {}
	if trade.submitterUserId then
		local target = Players:GetPlayerByUserId(trade.submitterUserId)
		if target then
			table.insert(targets, target)
		end
	end
	if #targets == 0 then
		for _, p in Players:GetPlayers() do
			table.insert(targets, p)
		end
	end

	local cashCount = math.clamp(count + 2, Config.Customer.CoinVisualMin, Config.Customer.CoinVisualMax)
	local origin = self:GetChestPosition()
	for i = 1, cashCount do
		local model, core, trail, emitter, light, visualParts = CreateCashVisual(self.container)
		if model and core then
			local targetPlayer = if #targets > 0 then targets[((i - 1) % #targets) + 1] else nil
			local flutterAngle = rng:NextNumber(0, math.pi * 2)
			table.insert(self.cashFlights, {
				model = model,
				core = core,
				trail = trail,
				emitter = emitter,
				light = light,
				visualParts = visualParts,
				fromPos = origin,
				scatterOffset = Vector3.new(rng:NextNumber(-2.4, 2.4), rng:NextNumber(1.2, 3.4), rng:NextNumber(-2.4, 2.4)),
				flutterDir = Vector3.new(math.cos(flutterAngle), rng:NextNumber(-0.25, 0.25), math.sin(flutterAngle)).Unit,
				flutterPhase = rng:NextNumber(0, math.pi * 2),
				targetPlayer = targetPlayer,
				lastTargetPos = ResolveTargetChestPosition(targetPlayer, trade.fromPosition + Vector3.new(0, 1.5, 0)),
				startAt = now + Config.Customer.CoinTossDelaySeconds + (i - 1) * Config.Customer.CoinStaggerSeconds,
				duration = math.max(0.1, Config.Customer.CoinFlySeconds),
				spinPhase = rng:NextNumber(0, math.pi * 2),
				spawned = false,
				burstAt = nil,
			})
		end
	end
end

function CustomerView.Update(self: View, now: number, _dt: number): ()
	if self.destroyed then
		return
	end

	-- 1. 更新当前客人模型与进出动画
	local state = self.state
	local shouldShow = state ~= nil and state.phase ~= "Waiting" and not self.cutsceneActive
	if state and shouldShow then
		if not self.activeModel or self.activeModel.templateName ~= state.templateName then
			DestroyCustomerModel(self.activeModel)
			self.activeModel = BuildCustomerModel(self.container, state.templateName)
		end
	elseif self.cutsceneActive and self.activeModel then
		local active = self.activeModel
		if not active.isHiddenAtSky then
			for _, entry in active.partLocals do
				if entry.part.Parent then
					entry.part.LocalTransparencyModifier = 1
				end
			end
			active.model:PivotTo(CFrame.new(0, 200, 0))
			active.isHiddenAtSky = true
			active.lastAppliedFadeAlpha = 1
			active.lastPivotCFrame = nil
		end
	end

	local active = self.activeModel
	if active and state and shouldShow then
		active.isHiddenAtSky = false
		local floorPos = self.standFloorPos
		local facing = -Vector3.xAxis
		local moving = false
		local fadeAlpha = 0

		if state.phase == "Entering" then
			local span = math.max(0.01, state.phaseEnds - state.phaseStarted)
			local u = math.clamp((now - state.phaseStarted) / span, 0, 1)
			floorPos = self.hiddenFloorPos:Lerp(self.standFloorPos, u)
			facing = -Vector3.xAxis
			moving = u < 1
			fadeAlpha = 1 - math.clamp(u / 0.35, 0, 1)
		elseif state.phase == "Leaving" then
			local span = math.max(0.01, state.phaseEnds - state.phaseStarted)
			local u = math.clamp((now - state.phaseStarted) / span, 0, 1)
			floorPos = self.standFloorPos:Lerp(self.hiddenFloorPos, u)
			facing = Vector3.xAxis
			moving = u < 1
			fadeAlpha = math.clamp((u - 0.65) / 0.35, 0, 1)
		end

		if active.isMoving ~= moving then
			active.isMoving = moving
			if moving then
				if active.idleTrack then
					pcall(function()
						active.idleTrack:Stop(0.15)
					end)
				end
				if active.walkTrack then
					pcall(function()
						active.walkTrack:Play(0.15)
					end)
				end
			else
				if active.walkTrack then
					pcall(function()
						active.walkTrack:Stop(0.15)
					end)
				end
				if active.idleTrack then
					pcall(function()
						active.idleTrack:Play(0.15)
					end)
				end
			end
		end

		local bob = if moving and not active.walkTrack then math.abs(math.sin(now * 9)) * 0.25 else 0
		local rootPos = floorPos + Vector3.new(0, active.groundHalfHeight + bob, 0)
		local targetCf = CFrame.lookAt(rootPos, rootPos + facing)
		local prevCf = active.lastPivotCFrame
		if moving or not prevCf or (prevCf.Position - targetCf.Position).Magnitude > 1e-4 or prevCf.LookVector:Dot(targetCf.LookVector) < 0.99999 then
			active.model:PivotTo(targetCf)
			active.lastPivotCFrame = targetCf
		end

		if active.lastAppliedFadeAlpha == nil or math.abs(fadeAlpha - active.lastAppliedFadeAlpha) > 1e-3 then
			active.lastAppliedFadeAlpha = fadeAlpha
			for _, entry in active.partLocals do
				if entry.part.Parent then
					entry.part.LocalTransparencyModifier = math.clamp(entry.baseLocal + (1 - entry.baseLocal) * fadeAlpha, 0, 1)
				end
			end
		end
	elseif active and (not state or state.phase == "Waiting") then
		if active.isMoving then
			active.isMoving = false
			if active.walkTrack then
				pcall(function()
					active.walkTrack:Stop(0)
				end)
			end
		end
		if not active.isHiddenAtSky then
			for _, entry in active.partLocals do
				if entry.part.Parent then
					entry.part.LocalTransparencyModifier = 1
				end
			end
			active.model:PivotTo(CFrame.new(0, 200, 0))
			active.isHiddenAtSky = true
			active.lastAppliedFadeAlpha = 1
			active.lastPivotCFrame = nil
		end
	end

	-- 2. 更新晶石飞向客人演出
	local chestPos = self:GetChestPosition()
	for i = #self.crystalFlights, 1, -1 do
		local flight = self.crystalFlights[i]
		if now < flight.startAt then
			continue
		end
		local u = math.clamp((now - flight.startAt) / flight.duration, 0, 1)
		if u >= 1 then
			if flight.model.Parent then
				flight.model:Destroy()
			end
			table.remove(self.crystalFlights, i)
			continue
		end
		flight.spawned = true
		local targetPos = chestPos + flight.toOffset
		local arcHeight = 2.6 * math.sin(u * math.pi)
		local pos = flight.fromPos:Lerp(targetPos, u) + Vector3.new(0, arcHeight, 0)
		local rot = CFrame.fromAxisAngle(flight.spinAxis, u * 10)
		flight.model:PivotTo(CFrame.new(pos) * rot)
	end

	-- 3. 更新客人抛出钞票飘逸飞向玩家演出
	for i = #self.cashFlights, 1, -1 do
		local flight = self.cashFlights[i]
		if flight.burstAt then
			if now - flight.burstAt >= 0.45 then
				if flight.model.Parent then
					flight.model:Destroy()
				end
				table.remove(self.cashFlights, i)
			end
			continue
		end
		if now < flight.startAt then
			continue
		end
		if not flight.spawned then
			flight.spawned = true
			flight.fromPos = self:GetChestPosition()
			flight.model:PivotTo(CFrame.new(flight.fromPos))
			if flight.trail then
				flight.trail:Clear()
				flight.trail.Enabled = true
			end
		end
		local targetPos = ResolveTargetChestPosition(flight.targetPlayer, flight.lastTargetPos)
		flight.lastTargetPos = targetPos
		local u = math.clamp((now - flight.startAt) / flight.duration, 0, 1)
		if u >= 1 then
			flight.model:PivotTo(CFrame.new(targetPos))
			if flight.trail then
				flight.trail.Enabled = false
			end
			if flight.light then
				flight.light.Enabled = false
			end
			for _, part in flight.visualParts do
				part.Transparency = 1
			end
			if flight.emitter then
				local rawCount = flight.emitter:GetAttribute("EmitCount")
				flight.emitter:Emit(if typeof(rawCount) == "number" then rawCount else 14)
			end
			flight.burstAt = now
			continue
		end
		local p0 = flight.fromPos
		local p2 = targetPos
		local p1 = p0:Lerp(p2, 0.42) + Vector3.new(0, 4.2, 0) + flight.scatterOffset
		local inv = 1 - u
		local basePos = p0 * (inv * inv) + p1 * (2 * inv * u) + p2 * (u * u)
		local flutterAmp = math.sin(u * math.pi) * 0.45
		local flutterWave = math.sin(u * math.pi * 2.2 + flight.flutterPhase)
		local pos = basePos + flight.flutterDir * (flutterAmp * flutterWave)
		local spin = CFrame.Angles(
			math.sin(u * math.pi * 2.5 + flight.flutterPhase) * 0.55 + u * 3.2,
			flight.spinPhase + u * 6.5,
			math.cos(u * math.pi * 2.0 + flight.flutterPhase) * 0.45
		)
		flight.model:PivotTo(CFrame.new(pos) * spin)
	end

	-- 4. 更新客人成交语音与暗色头顶气泡
	if self.cutsceneActive or not state or state.phase == "Waiting" then
		self.pendingSpeech = nil
		ClearActiveSpeech(self)
		return
	end
	local pending = self.pendingSpeech
	if pending and now >= pending.startAt then
		self.pendingSpeech = nil
		StartSpeech(self, pending, now)
	end
	local speech = self.activeSpeech
	if speech then
		if speech.soundHandle and speech.soundHandle:IsPlaying() then
			speech.soundHandle:SetPosition(self:GetChestPosition())
		end
		local activeModel = self.activeModel
		if speech.gui and activeModel and activeModel.primary.Parent and speech.gui.Adornee ~= activeModel.primary then
			local clearance = Config.Customer.BubbleHeadClearance or 1.6
			speech.gui.Adornee = activeModel.primary
			speech.gui.StudsOffsetWorldSpace = Vector3.new(0, activeModel.topOffsetY + clearance, 0)
		end
		if speech.nodes then
			local fadeIn = math.max(0.01, Config.Customer.BubbleFadeInSeconds or 0.14)
			local fadeOut = math.max(0.01, Config.Customer.BubbleFadeOutSeconds or 0.35)
			if now < speech.startedAt + fadeIn then
				local u = math.clamp((now - speech.startedAt) / fadeIn, 0, 1)
				local eased = 1 - (1 - u) * (1 - u)
				ApplyBubbleVisual(speech.nodes, eased, 0.82 + 0.18 * eased)
			elseif now <= speech.holdEndsAt then
				ApplyBubbleVisual(speech.nodes, 1, 1)
			elseif now < speech.fadeOutEndsAt then
				local u = math.clamp((now - speech.holdEndsAt) / fadeOut, 0, 1)
				ApplyBubbleVisual(speech.nodes, 1 - u, 1)
			else
				ClearActiveSpeech(self)
			end
		elseif now >= speech.fadeOutEndsAt and (not speech.soundHandle or not speech.soundHandle:IsPlaying()) then
			ClearActiveSpeech(self)
		end
	end
end

function CustomerView.Destroy(self: View): ()
	if self.destroyed then
		return
	end
	self.destroyed = true
	self.pendingSpeech = nil
	ClearActiveSpeech(self)
	if self.cutsceneConn then
		self.cutsceneConn:Disconnect()
		self.cutsceneConn = nil
	end
	self:SetDragonVisible(true)
	DestroyCustomerModel(self.activeModel)
	self.activeModel = nil
	for _, flight in self.crystalFlights do
		if flight.model.Parent then
			flight.model:Destroy()
		end
	end
	table.clear(self.crystalFlights)
	for _, flight in self.cashFlights do
		if flight.model.Parent then
			flight.model:Destroy()
		end
	end
	table.clear(self.cashFlights)
	if self.container.Parent then
		self.container:Destroy()
	end
end

return CustomerView
