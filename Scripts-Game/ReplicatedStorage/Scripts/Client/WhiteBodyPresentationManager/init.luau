-- 按 ItemId 管理白膜可见性、关节控制权、工位兼容控制器与流送重绑。
--!strict
local Bubble = require(script.Parent.NpcSpeechBubble)
local Players = game:GetService("Players")
local RunService = game:GetService("RunService")
local GameConfig = require(script.Parent.Parent.Shared.GameConfig)
local Physics = require(script.Parent.Parent.Shared.PhysicsConfig)
local CageGeometry = require(script.Parent.Parent.Shared.CageGeometry)
local HitRules = require(script.Parent.Parent.Shared.HitFeedbackRules)
local Rotation = require(script.Parent.Parent.Shared.PaintRotation)
local BodyPlacementMarkers = require(script.Parent.Parent.Shared.BodyPlacementMarkers)
local CarryMotion = require(script.CarryMotion)
local CarryLayoutRules = require(script.Parent.Parent.Shared.CarryLayoutRules)
local Types = require(script.Parent.Parent.Shared.GameTypes)
local Adapter = require(script.JointAdapter)
local TableView = require(script.Parent.BodyPresentation)
local HitView = require(script.Parent.HitPresentation)
local Tuning = require(script.Parent.PresentationTuning)
local Contact = require(script.SoftContact)
local Impact = require(script.ImpactReaction)
local Mixer = require(script.PoseMixer)
local Fall = require(script.LocalRagdoll)
local ManualThrow = require(script.ManualThrowPresentation)
local CageLimbSpring = require(script.CageLimbSpring)
local Spring = require(script.Spring)
local CageStackRules = require(script.Parent.Parent.Shared.CageStackRules)
local ThrowArc = require(script.Parent.Parent.Shared.ThrowArc)
local CageImpactView = require(script.CageImpactView)
local Sound = require(script.Parent.Parent.Shared.GameSoundTool)
local Input = game:GetService("UserInputService")
local StreetPositionResponse = 34
local StreetCorrectionSpeed = 26
local StreetTurnSpeed = math.rad(540)
local Manager = {}
Manager.__index = Manager
type AuthorityHandoff = {
	started: number, duration: number, version: number, fromRoot: CFrame, sourceRoot: BasePart,
	altar: boolean,
	parts: {{visual: BasePart, source: BasePart, from: CFrame}},
}
type LocalAltarPart = {
	visual: BasePart,
	source: BasePart,
	fromOffset: CFrame,
	restOffset: CFrame,
	lag: number,
	swingAngle: number,
	joint: Adapter.Joint?,
	depth: number,
	baseColor: Color3,
	baseTransparency: number,
	isPrototype: boolean?,
}
type AltarFKNode = {
	name: string,
	joint: Adapter.Joint,
	parentPart: BasePart,
	spring: Spring.State?,
	restAngles: Vector3,
	waveAmp: Vector3,
	waveFreq: number,
	wavePhase: number,
	dragWeight: number,
	family: string,
}
type LocalAltarToss = {
	started: number,
	flightStarts: number,
	flightEnds: number,
	landEnds: number,
	boilStarted: number,
	convertEnds: number?,
	fromRoot: CFrame,
	restRoot: CFrame,
	mouth: CFrame,
	fromTable: boolean,
	settled: boolean,
	splashFired: boolean,
	liftSplashFired: boolean,
	dropSplashFired: boolean,
	nextStruggleSplashAt: number,
	slotIndex: number?,
	revealAlpha: number,
	layRoll: number,
	baseYaw: number,
	heightJitter: number,
	isOverflow: boolean,
	parts: { LocalAltarPart },
	fkNodes: { AltarFKNode },
	prevRootY: number?,
	nextBubblePokeAt: number,
	phase: number,
	poseBases: { [BasePart]: CFrame },
}
type LocalBruteCarry = {
	carrierId: string,
	carryLevel: number,
	carryLayer: number,
	support: BasePart?,
	scale: Vector3,
	effectiveLevel: number,
	jitter: CFrame,
	baseOffset: CFrame,
	liftFrom: CFrame,
	liftStarted: number,
	liftEnds: number,
	liftDone: boolean,
	dropFrom: Vector3?,
	dropStarted: number?,
	prevSupportPos: Vector3?,
	prevSupportVel: Vector3,
	sway: Vector2,
	impactSway: Vector2?,
	dynamic: boolean,
	proxy: BasePart?,
	resources: Folder?,
	anchor: Attachment?,
	torso: BasePart?,
}
type LocalCageView = {
	cage: "Pool" | "Chute",
	spring: CageLimbSpring.Controller,
	slotCFrame: CFrame,
	floorTopY: number,
	preservePose: boolean,
	poseSeed: number,
	arriveAt: number,
	active: boolean,
	phase: "Flight" | "Drop" | "Rest",
	flightFrom: CFrame,
	flightStarted: number,
	flightDuration: number,
	chuteDropFrom: Vector3?,
	segments: { Types.TossSegment }?,
	dropFrom: CFrame?,
	dropStarted: number,
	dropDuration: number,
	dropSeed: number,
	impactFired: boolean,
	impactAt: number?,
	overflowRecycle: boolean,
	recycleStarted: number?,
	lastTossStarted: number?,
	lastDropStarted: number?,
	prevVel: Vector3,
}
type TunnelVisualPart = {
	part: BasePart,
	baseColor: Color3,
	isBodyMesh: boolean,
	baseCastShadow: boolean,
}
type TunnelVisualBounds = {
	eastMouth: number,
	eastDeep: number,
	westMouth: number,
	westDeep: number,
}
type BodyView = {
	id: string, authorityModel: Model, visualModel: Model?, bindGeneration: number, appliedVersion: number,
	fall: Fall.State?, history: Fall.History?, sampleDt: number?,
	handoff: AuthorityHandoff?,
	altarToss: LocalAltarToss?,
	bruteCarry: LocalBruteCarry?, carryRig: CarryMotion.Rig?,
	cage: LocalCageView?,
	manualToss: ManualThrow.State?,
	manualVisible: boolean?,
	streetLookYaw: number?,
	glanceAt: number?,
	tunnelParts: { TunnelVisualPart }?,
	tunnelFadeDepth: number?,
	offsets: {[string]: CFrame}, modelSince: number, boundAt: number, impacts: Impact.State, finalVersion: number?, mode: string, requested: string, jointMap: Adapter.Map, sourceJoints: Adapter.Map, rootTarget: BasePart?,
	physicsMask: {[string]: boolean}, predictionTokens: {[number]: HitRules.Prediction},
	cleanup: {RBXScriptConnection}, hidden: {[BasePart]: number}, dirty: boolean, retryAt: number, diagnostic: string?,
}
type FaceTransition = {
	currentKey: string,
	currentTexture: string,
	previousTexture: string?,
	startedAt: number,
	duration: number,
	tremorStartedAt: number?,
	tremorDuration: number,
	tremorOffset: CFrame,
}
export type Manager = typeof(setmetatable({} :: {
	bubbles: Bubble.State,
	runtimeScan: number, batch: CarryMotion.Batch, views: {[string]: BodyView}, items: {[string]: Types.ItemView}, enabled: boolean, destroyed: boolean,
	contactEnabled: boolean, impactEnabled: boolean, fallEnabled: boolean, pureModel: boolean, contacts: {[string]: Contact.State},
	retiredAt: {[string]: number}, lastPositions: {[BasePart]: Vector3}, queries: number,
	generation: number, step: number, tableView: TableView.Presentation, hitView: HitView.Presentation,
	onDisplay: (string, Model?) -> (), phases: {RBXScriptConnection}, debugEndpoint: BindableFunction?,
	flyOrigin: { [string]: CFrame }, rootMissingAt: { [string]: number }, rootWarned: { [string]: boolean },
	manualImpacts: { [string]: { started: number, lastPlayed: number, played: boolean, connections: { RBXScriptConnection } } },
	softCageState: { [string]: { prevPos: Vector3, wallCooldowns: { [string]: number } } },
	baffleConnections: { RBXScriptConnection },
	baffleCooldowns: { [string]: number },
	baffleBound: boolean,
	hitFaceUntil: { [string]: number },
	faceTransitions: { [string]: FaceTransition },
	agentsFolder: Folder?,
	altarMouth: Attachment?,
	altarSea: BasePart?,
	onAltarSplash: ((Vector3, number) -> ())?,
	altarSlots: { [number]: string },
	altarVisualStates: { [string]: { brightness: number, transparency: number } },
	resolveBrute: ((string, number) -> BasePart?)?,
}, Manager))
function Manager.new(tableView: TableView.Presentation, hitView: HitView.Presentation, onDisplay: (string, Model?) -> ()): Manager
	local self: Manager = setmetatable({bubbles=Bubble.new(),runtimeScan=0,batch=CarryMotion.new(), views={}, items={}, enabled=true, destroyed=false, generation=0, step=0,
		contacts={}, retiredAt={}, lastPositions={}, queries=0, contactEnabled=true, impactEnabled=true, fallEnabled=true, pureModel=false,
		tableView=tableView, hitView=hitView, onDisplay=onDisplay, phases={}, flyOrigin={}, rootMissingAt={}, rootWarned={},
		manualImpacts={}, softCageState={}, baffleConnections={}, baffleCooldowns={}, baffleBound=false, hitFaceUntil={}, faceTransitions={}, agentsFolder=nil,
		altarMouth=nil, altarSea=nil, onAltarSplash=nil, altarSlots={}, altarVisualStates={}, resolveBrute=nil}, Manager)
	hitView.managed = function(id, source)
		local v = self.views[id]
		return v ~= nil and v.mode == "Street" and v.authorityModel == source
	end
	return self
end
function Manager.SetAltarEnvironment(self: Manager, mouth: Attachment, sea: BasePart?, onSplash: ((Vector3, number) -> ())?): ()
	self.altarMouth = mouth
	self.altarSea = sea
	self.onAltarSplash = onSplash
end
function Manager.GetAltarRuneState(self: Manager, id: string): (number?, number?)
	local state = self.altarVisualStates[id]
	if not state then return nil, nil end
	return state.brightness, state.transparency
end
function Manager.GetAuthorityModel(self: Manager, id: string): Model?
	local item = self.items[id]
	local model = item and item.model
	if model and model:IsDescendantOf(workspace) then return model end
	-- Remote 中尚未复制的实例引用会是 nil，按权威目录恢复，不能误取本地克隆。
	if item and item.carrySlot and os.clock() >= self.runtimeScan then
		self.runtimeScan = os.clock()+0.2
		local runtime = workspace:FindFirstChild("GameRuntime")
		if runtime then
			for _, candidate in runtime:GetChildren() do
				if candidate:IsA("Model") and candidate.Name=="WhiteNPC" then
					local key = candidate:GetAttribute("ItemId")
					local pending = if typeof(key)=="string" then self.items[key] else nil
					if pending and pending.carrySlot then pending.model=candidate end
				end
			end
		end
		if item.model and item.model:IsDescendantOf(workspace) then return item.model end
	end
	return nil
end
function Manager.GetVisualModel(self: Manager, id: string): Model?
	local v = self.views[id]
	return (v and v.visualModel) or self:GetAuthorityModel(id)
end
function Manager.GetVisualPart(self: Manager, id: string, name: string): BasePart?
	local model = self:GetVisualModel(id)
	local part = model and model:FindFirstChild(name)
	return if part and part:IsA("BasePart") then part else nil
end
function Manager.IsInHitReaction(self: Manager, id: string): boolean
	local v = self.views[id]
	if v and v.mode == "Street" then
		return next(v.impacts) ~= nil or v.authorityModel:GetAttribute("MotionState") == "Hit"
	end
	local auth = self:GetAuthorityModel(id)
	return auth ~= nil and auth:GetAttribute("MotionState") == "Hit"
end
function Manager.GetPaintModel(self: Manager, id: string): Model?
	return self:GetVisualModel(id)
end
function Manager.GetAltarModel(self: Manager, id: string): Model?
	local view = self.views[id]
	return if view and view.mode == "Altar" then view.visualModel else nil
end
function Manager.GetAltarBodyVisualPosition(self: Manager, id: string): Vector3?
	local model = self:GetAltarModel(id)
	if not model or model.Parent == nil then return nil end
	local torso = model:FindFirstChild("UpperTorso")
	if torso and torso:IsA("BasePart") then return torso.Position end
	local primary = model.PrimaryPart
	return if primary then primary.Position else nil
end
function Manager.IsAltarTossing(self: Manager, id: string, now: number): boolean
	local view = self.views[id]
	local toss = view and view.altarToss
	if not toss then return false end
	return not toss.settled and now < toss.landEnds
end
local function SetPartVisibility(part: BasePart, modifier: number): ()
	part.LocalTransparencyModifier = modifier
	if part.Name == "FaceShell" then
		for _, decalName in { "FaceDecal", "FaceDecalOverlay" } do
			local decal = part:FindFirstChild(decalName)
			if decal and decal:IsA("Decal") then
				(decal :: any).LocalTransparencyModifier = modifier
			end
		end
	end
end

local cachedTunnelBounds: TunnelVisualBounds? = nil

local function GetTunnelVisualBounds(): TunnelVisualBounds
	if cachedTunnelBounds then
		return cachedTunnelBounds
	end
	local bounds: TunnelVisualBounds = {
		eastMouth = 88.8,
		eastDeep = 96.75,
		westMouth = -85.6,
		westDeep = -93.55,
	}
	local district = workspace:FindFirstChild("NeonContractDistrict")
	local upper = if district then district:FindFirstChild("UpperStreetCompletion") else nil
	local east = if upper then upper:FindFirstChild("EastTunnel") else nil
	local west = if upper then upper:FindFirstChild("WestTunnel") else nil
	if east and west then
		local eastHeader = east:FindFirstChild("EntranceHeader")
		local eastBlocker = east:FindFirstChild("BlackExitBlocker")
		if eastHeader and eastHeader:IsA("BasePart") then
			bounds.eastMouth = eastHeader.Position.X
		end
		if eastBlocker and eastBlocker:IsA("BasePart") then
			bounds.eastDeep = math.max(eastBlocker.Position.X - eastBlocker.Size.X * 0.5 - 2.8, bounds.eastMouth + 1.2)
		end
		local westHeader = west:FindFirstChild("EntranceHeader")
		local westBlocker = west:FindFirstChild("BlackExitBlocker")
		if westHeader and westHeader:IsA("BasePart") then
			bounds.westMouth = westHeader.Position.X
		end
		if westBlocker and westBlocker:IsA("BasePart") then
			bounds.westDeep = math.min(westBlocker.Position.X + westBlocker.Size.X * 0.5 + 2.8, bounds.westMouth - 1.2)
		end
		cachedTunnelBounds = bounds
	end
	return bounds
end

local function Smoothstep(edge0: number, edge1: number, x: number): number
	if edge1 <= edge0 then
		return if x >= edge1 then 1 else 0
	end
	local t = math.clamp((x - edge0) / (edge1 - edge0), 0, 1)
	return t * t * (3 - 2 * t)
end

local function ComputeTunnelDepth(worldX: number): number
	local bounds = GetTunnelVisualBounds()
	local streetCfg = (GameConfig :: any).Npc.Street
	local mouthPad = if type(streetCfg.TunnelFadeMouthPadding) == "number" then streetCfg.TunnelFadeMouthPadding else 2.0
	local deepMargin = if type(streetCfg.TunnelFadeDeepMargin) == "number" then streetCfg.TunnelFadeDeepMargin else 0.6
	local eastStart = bounds.eastMouth - mouthPad
	if worldX > eastStart then
		local eastSpan = math.max(0.5, (bounds.eastDeep - deepMargin) - eastStart)
		return math.clamp((worldX - eastStart) / eastSpan, 0, 1)
	end
	local westStart = bounds.westMouth + mouthPad
	if worldX < westStart then
		local westSpan = math.max(0.5, westStart - (bounds.westDeep + deepMargin))
		return math.clamp((westStart - worldX) / westSpan, 0, 1)
	end
	return 0
end

local function EnsureTunnelParts(v: BodyView): { TunnelVisualPart }?
	if v.tunnelParts then
		return v.tunnelParts
	end
	local visual = v.visualModel
	if not visual then
		return nil
	end
	local list: { TunnelVisualPart } = {}
	for _, desc in visual:GetDescendants() do
		if desc:IsA("BasePart") then
			table.insert(list, {
				part = desc,
				baseColor = desc.Color,
				isBodyMesh = desc.Name ~= "HumanoidRootPart" and desc.Name ~= "FaceShell",
				baseCastShadow = desc.CastShadow,
			})
		end
	end
	v.tunnelParts = list
	return list
end

local function ResetTunnelPresentation(v: BodyView): ()
	if (v.tunnelFadeDepth or 0) <= 0 then
		return
	end
	local parts = v.tunnelParts
	if parts then
		for _, entry in parts do
			if entry.part.Parent then
				if entry.isBodyMesh then
					entry.part.Color = entry.baseColor
				end
				if entry.part.Name ~= "HumanoidRootPart" then
					SetPartVisibility(entry.part, 0)
				end
				entry.part.CastShadow = entry.baseCastShadow
			end
		end
	end
	v.tunnelFadeDepth = 0
end

local function ApplyTunnelPresentation(v: BodyView, worldX: number): ()
	local u = ComputeTunnelDepth(worldX)
	if u <= 0 then
		ResetTunnelPresentation(v)
		return
	end
	local parts = EnsureTunnelParts(v)
	if not parts then
		return
	end
	local streetCfg = (GameConfig :: any).Npc.Street
	local shadowEnd = if type(streetCfg.TunnelShadowEndRatio) == "number" then streetCfg.TunnelShadowEndRatio else 0.58
	local alphaStart = if type(streetCfg.TunnelAlphaStartRatio) == "number" then streetCfg.TunnelAlphaStartRatio else 0.32
	local alphaEnd = if type(streetCfg.TunnelAlphaEndRatio) == "number" then streetCfg.TunnelAlphaEndRatio else 0.94
	local shadowColor = if typeof(streetCfg.TunnelFadeShadowColor) == "Color3" then streetCfg.TunnelFadeShadowColor else Color3.fromRGB(10, 11, 16)
	local shadowAlpha = Smoothstep(0, shadowEnd, u)
	local fadeAlpha = Smoothstep(alphaStart, alphaEnd, u)
	for _, entry in parts do
		local part = entry.part
		if part.Parent then
			if entry.isBodyMesh then
				part.Color = entry.baseColor:Lerp(shadowColor, shadowAlpha)
			end
			if part.Name ~= "HumanoidRootPart" then
				SetPartVisibility(part, fadeAlpha)
			end
			part.CastShadow = entry.baseCastShadow and fadeAlpha <= 0.5
		end
	end
	v.tunnelFadeDepth = u
end

local function SyncFaceShell(model: Model, tremorOffset: CFrame?): ()
	local head = model:FindFirstChild("Head")
	local shell = model:FindFirstChild("FaceShell")
	if not head or not head:IsA("BasePart") or not shell or not shell:IsA("BasePart") then return end
	if not shell.Anchored then return end
	local headRest, shellRest = head:GetAttribute("RestPose"), shell:GetAttribute("RestPose")
	if typeof(headRest) == "CFrame" and typeof(shellRest) == "CFrame" then
		shell.CFrame = head.CFrame * headRest:ToObjectSpace(shellRest) * (tremorOffset or CFrame.identity)
	end
end

local function IsPaintingFaceKey(key: string): boolean
	return key == "Painting" or key == "PaintingPanic" or key == "PaintingNumb"
end

local function MixUint32(value: number): number
	local x = bit32.band(math.floor(value), 0xFFFFFFFF)
	x = bit32.bxor(x, bit32.rshift(x, 16))
	x = bit32.band(x * 65521, 0xFFFFFFFF)
	x = bit32.bxor(x, bit32.lrotate(x, 13))
	x = bit32.band(x * 65497, 0xFFFFFFFF)
	x = bit32.bxor(x, bit32.rshift(x, 15))
	return x
end

local function HashString(text: string): number
	local hash = 2166136261
	for i = 1, #text do
		hash = bit32.bxor(hash, string.byte(text, i))
		hash = bit32.band(hash * 65521, 0xFFFFFFFF)
		hash = bit32.bxor(hash, bit32.lrotate(hash, 7))
	end
	return MixUint32(hash)
end

local function ResolveStreetNormalFaceKey(itemId: string, now: number): string
	local faceCfg = (GameConfig :: any).Npc.Face :: {
		StreetNormalKeys: { string }?,
		StreetSwitchInterval: number?,
		StreetSwitchChance: number?,
	}?
	local keys = if faceCfg then faceCfg.StreetNormalKeys else nil
	if not keys or #keys == 0 then
		return "Normal"
	end
	local idHash = HashString(itemId)
	local count = #keys
	local baseIndex = (MixUint32(idHash) % count) + 1
	local interval = if faceCfg and type(faceCfg.StreetSwitchInterval) == "number" then faceCfg.StreetSwitchInterval else 0
	local chance = if faceCfg and type(faceCfg.StreetSwitchChance) == "number" then faceCfg.StreetSwitchChance else 0
	if count <= 1 or interval <= 0 or chance <= 0 then
		return keys[baseIndex]
	end
	local phaseOffset = ((MixUint32(bit32.bxor(idHash, 0x9E3779B9)) % 1000) / 1000) * interval
	local sliceIndex = math.floor((now + phaseOffset) / interval)
	local sliceSeed = MixUint32(bit32.bxor(idHash, bit32.band(sliceIndex * 65521, 0xFFFFFFFF)))
	if (sliceSeed % 1000) / 1000 >= chance then
		return keys[baseIndex]
	end
	local altOffset = 1 + (MixUint32(bit32.bxor(sliceSeed, 0x85EBCA6B)) % (count - 1))
	return keys[((baseIndex - 1 + altOffset) % count) + 1]
end

local function ResolveTablePaintProgress(self: Manager, item: Types.ItemView): number
	local ownProgress = math.clamp(item.progress or 0, 0, 1)
	if item.location ~= "Table" or item.paintSlot == nil then
		return ownProgress
	end
	for _, other in self.items do
		if other.location == "Table" and other.paintSlot == nil then
			return math.clamp(math.max(ownProgress, other.progress or 0), 0, 1)
		end
	end
	return ownProgress
end

local function ResolveNightMonsterFaceKey(itemId: string): string
	local faceCfg = (GameConfig :: any).Npc.Face :: { NightMonsterKeys: { string }? }?
	local keys = if faceCfg then faceCfg.NightMonsterKeys else nil
	if not keys or #keys == 0 then
		return "Panic"
	end
	local idHash = HashString(itemId)
	return keys[(MixUint32(idHash) % #keys) + 1]
end

local function ResolveFaceKey(item: Types.ItemView, source: Model, hitUntil: number?, now: number, effectiveProgress: number?): string
	if hitUntil ~= nil and now < hitUntil then
		return "Hit"
	end
	if item.location == "Table" or item.location == "AutoRune" then
		local progress = math.clamp(if effectiveProgress ~= nil then effectiveProgress else (item.progress or 0), 0, 1)
		local thresholds = (GameConfig :: any).Npc.Face.PaintingThresholds :: { Panic: number?, Numb: number? }?
		local numbAt = if thresholds and type(thresholds.Numb) == "number" then thresholds.Numb else (2 / 3)
		local panicAt = if thresholds and type(thresholds.Panic) == "number" then thresholds.Panic else (1 / 3)
		if progress >= numbAt then
			return "PaintingNumb"
		elseif progress >= panicAt then
			return "PaintingPanic"
		end
		return "Painting"
	end
	if item.stage == "Painted" or item.stage == "Converting" then
		return "PaintingNumb"
	end
	if item.hits >= GameConfig.Npc.Street.StunHits or source:GetAttribute("MotionState") == "Down" or item.location ~= "Street" then
		return "Stunned"
	end
	local horrorPhase = workspace:GetAttribute("HorrorPhase")
	if horrorPhase == "Night" or horrorPhase == "DawnBlocked" then
		return ResolveNightMonsterFaceKey(item.id)
	end
	if source:GetAttribute("InjuryTier") == "Limping" then return "Hit" end
	if source:GetAttribute("MotionState") == "Fleeing" or source:GetAttribute("StreetAlert") then
		return "Panic"
	end
	local state=source:GetAttribute("BehaviorState")
	local reactionKind = source:GetAttribute("ReactionKind")
	if reactionKind=="Witness" or reactionKind=="Cautious" or reactionKind=="Recognize" or state=="Inspect" or state=="InteractProp" then return "SideEye" end
	if state=="Chat" or state=="BenchChat" or state=="HighFive" or state=="Handshake" or source:GetAttribute("BehaviorVariant")=="SocialWave" then return "Happy" end
	return ResolveStreetNormalFaceKey(item.id, now)
end

local function EnsureOverlayDecal(shell: BasePart, baseDecal: Decal): Decal
	local existing = shell:FindFirstChild("FaceDecalOverlay")
	if existing and existing:IsA("Decal") then
		existing.LocalTransparencyModifier = baseDecal.LocalTransparencyModifier
		return existing
	end
	local overlay = baseDecal:Clone()
	overlay.Name = "FaceDecalOverlay"
	overlay.ZIndex = baseDecal.ZIndex + 1
	overlay.Transparency = 1
	overlay.LocalTransparencyModifier = baseDecal.LocalTransparencyModifier
	overlay.Parent = shell
	return overlay
end

local function ApplyFaceState(model: Model?, state: FaceTransition, now: number): ()
	if not model or not model.Parent then return end
	local shell = model:FindFirstChild("FaceShell")
	if not shell or not shell:IsA("BasePart") then return end
	local baseDecal = shell:FindFirstChild("FaceDecal")
	if not baseDecal or not baseDecal:IsA("Decal") then return end

	local previousTexture = state.previousTexture
	local rawAlpha = if previousTexture and state.duration > 0
		then math.clamp((now - state.startedAt) / state.duration, 0, 1)
		else 1
	if previousTexture ~= nil and rawAlpha < 1 then
		local alpha = rawAlpha * rawAlpha * (3 - 2 * rawAlpha)
		if baseDecal.Texture ~= state.currentTexture then
			baseDecal.Texture = state.currentTexture
		end
		baseDecal.Transparency = 1 - alpha
		local overlay = EnsureOverlayDecal(shell, baseDecal)
		if overlay.Texture ~= previousTexture then
			overlay.Texture = previousTexture
		end
		overlay.Transparency = alpha
	else
		if baseDecal.Texture ~= state.currentTexture then
			baseDecal.Texture = state.currentTexture
		end
		if baseDecal.Transparency ~= 0 then
			baseDecal.Transparency = 0
		end
		local overlay = shell:FindFirstChild("FaceDecalOverlay")
		if overlay and overlay:IsA("Decal") and overlay.Transparency ~= 1 then
			overlay.Transparency = 1
		end
	end
end

local function ComputeFaceShellTremor(itemId: string, state: FaceTransition, now: number): CFrame
	local startedAt = state.tremorStartedAt
	if not startedAt or state.tremorDuration <= 0 then
		return CFrame.identity
	end
	local elapsed = now - startedAt
	if elapsed < 0 or elapsed >= state.tremorDuration then
		return CFrame.identity
	end
	local decay = 1 - elapsed / state.tremorDuration
	local env = decay * decay
	local idHash = HashString(itemId)
	local phaseOffset = ((idHash % 1000) / 1000) * math.pi * 2
	local dirX = if bit32.band(idHash, 1) == 0 then 1 else -1
	local dirRoll = if bit32.band(idHash, 2) == 0 then 1 else -1
	local phase = elapsed * 42 * math.pi * 2 + phaseOffset
	local amp = ((GameConfig :: any).Npc.Face.TremorOffset :: number?) or 0.022
	local rollAmp = ((GameConfig :: any).Npc.Face.TremorRoll :: number?) or 0.08
	return CFrame.new(
		math.sin(phase) * amp * env * dirX,
		math.cos(phase * 1.31) * amp * 0.6 * env,
		0
	) * CFrame.Angles(0, 0, math.sin(phase * 0.93) * rollAmp * env * dirRoll)
end

local function UpdateItemFace(self: Manager, item: Types.ItemView, now: number): ()
	local textures = (GameConfig :: any).Npc.Face.Textures :: { [string]: string }?
	if not textures then return end
	local source = item.model
	if not source or not source:IsDescendantOf(workspace) then return end
	local key = ResolveFaceKey(item, source, self.hitFaceUntil[item.id], now, ResolveTablePaintProgress(self, item))
	local texture = textures[key] or textures.Normal
	if not texture then return end

	local state = self.faceTransitions[item.id]
	if not state then
		state = {
			currentKey = key,
			currentTexture = texture,
			previousTexture = nil,
			startedAt = now,
			duration = 0,
			tremorStartedAt = nil,
			tremorDuration = 0,
			tremorOffset = CFrame.identity,
		}
		self.faceTransitions[item.id] = state
	elseif state.currentKey ~= key then
		if state.currentTexture ~= texture then
			state.previousTexture = state.currentTexture
			state.startedAt = now
			state.duration = math.max(0, ((GameConfig :: any).Npc.Face.TransitionSeconds :: number?) or 0.3)
		end
		if IsPaintingFaceKey(key) or IsPaintingFaceKey(state.currentKey) then
			state.tremorStartedAt = now
			state.tremorDuration = math.max(0, ((GameConfig :: any).Npc.Face.TremorSeconds :: number?) or 0.24)
		end
		state.currentKey = key
		state.currentTexture = texture
	end

	ApplyFaceState(source, state, now)
	local view = self.views[item.id]
	local visual = if view then view.visualModel else nil
	if visual then
		ApplyFaceState(visual, state, now)
	end

	local tremorOffset = ComputeFaceShellTremor(item.id, state, now)
	state.tremorOffset = tremorOffset
	if visual and self.tableView.model == visual then
		self.tableView:SetFaceShellOffset(tremorOffset)
	elseif state.tremorStartedAt ~= nil and not item.carrySlot then
		SyncFaceShell(source, tremorOffset)
		if visual then
			SyncFaceShell(visual, tremorOffset)
		end
	end

	if state.previousTexture ~= nil and (state.duration <= 0 or (now - state.startedAt) >= state.duration) then
		state.previousTexture = nil
	end
	if state.tremorStartedAt ~= nil and (state.tremorDuration <= 0 or (now - state.tremorStartedAt) >= state.tremorDuration) then
		state.tremorStartedAt = nil
	end
end

local function Release(self: Manager, v: BodyView)
	debug.profilebegin("WhiteBody.Release")
	self.views[v.id] = nil
	self.contacts[v.id]=nil
	self.altarVisualStates[v.id] = nil
	for slotIndex, bodyId in self.altarSlots do
		if bodyId == v.id then
			self.altarSlots[slotIndex] = nil
		end
	end
	v.handoff = nil
	v.carryRig = nil
	v.altarToss = nil
	if v.bruteCarry then
		if v.bruteCarry.anchor then
			v.bruteCarry.anchor:Destroy()
			v.bruteCarry.anchor = nil
		end
		if v.bruteCarry.resources then
			v.bruteCarry.resources:Destroy()
			v.bruteCarry.resources = nil
		end
		if v.bruteCarry.proxy then
			v.bruteCarry.proxy:Destroy()
			v.bruteCarry.proxy = nil
		end
		v.bruteCarry = nil
	end
	v.cage = nil
	v.manualToss = nil
	table.clear(v.impacts)
	for part, value in v.hidden do SetPartVisibility(part, value) end
	table.clear(v.hidden)
	for _, connection in v.cleanup do connection:Disconnect() end
	table.clear(v.cleanup)
	self.hitView:Remove(v.id)
	if v.visualModel then
		if self.tableView.model == v.visualModel then self.tableView:Clear() end
		v.visualModel:Destroy()
		v.visualModel = nil
	end
	table.clear(v.jointMap)
	table.clear(v.sourceJoints)
	for _,prediction in v.predictionTokens do
		if prediction.targets then
			prediction.targets[v.id] = nil
			if next(prediction.targets) == nil then
				prediction.resolved = true
				prediction.retired = true
			end
		else
			prediction.resolved = true
			prediction.retired = true
		end
	end
	table.clear(v.predictionTokens)
	debug.profileend()
end
local function ReleaseManualImpact(self: Manager, id: string): ()
	local entry = self.manualImpacts[id]
	if not entry then return end
	self.manualImpacts[id] = nil
	for _, conn in entry.connections do
		conn:Disconnect()
	end
end
function Manager.HasManualImpactPlayed(self: Manager, id: string, started: number?): boolean
	local entry = self.manualImpacts[id]
	return entry ~= nil and entry.played and (started == nil or entry.started == started)
end
function Manager.Unbind(self: Manager, id: string)
	Bubble.Remove(self.bubbles,id)
	local v = self.views[id]
	if self.items[id] and not self.destroyed then self.retiredAt[id]=workspace:GetServerTimeNow() end
	self.items[id] = nil
	self.flyOrigin[id] = nil
	self.rootMissingAt[id] = nil
	self.rootWarned[id] = nil
	self.softCageState[id] = nil
	self.hitFaceUntil[id] = nil
	self.faceTransitions[id] = nil
	ReleaseManualImpact(self, id)
	if v then Release(self,v); self.onDisplay(id,nil) end
end
local function HasPrimaryRoot(model: Model): boolean
	local root = model.PrimaryPart
	return root ~= nil and root.Name == "HumanoidRootPart" and root:IsDescendantOf(model)
end
local function LocalRootPosition(): Vector3?
	local localPlayer = Players.LocalPlayer
	local character = if localPlayer then localPlayer.Character else nil
	local root = if character then character:FindFirstChild("HumanoidRootPart") else nil
	if root and root:IsA("BasePart") then
		return root.Position
	end
	local okCam, camera = pcall(function(): Camera?
		return workspace.CurrentCamera
	end)
	return if okCam and camera then camera.CFrame.Position else nil
end

local function Mode(item: Types.ItemView, source: Model, enabled: boolean): string
	-- 以服务端同一版本的槽位和载体为准，忽略迟到的物理属性。
	if item.carrySlot and (item.location=="Carried" or item.location=="BruteCarried" or item.location=="CarryOverflow") then return "ClientCarry" end
	if item.toss and not item.toss.kinematic then
		return "Authority"
	end
	if enabled and GameConfig.Processing.Storage.KinematicCageEnabled and ((item.toss and item.toss.kinematic) or item.cageState ~= nil or ((item.location == "Pool" or item.location == "Chute") and source:GetAttribute("PhysicsMode") == "CageStatic")) then
		return "Cage"
	end
	if item.toss then return "Authority" end
	if item.location == "Table" then
		local arrival = item.paintArrival
		if arrival and workspace:GetServerTimeNow() < arrival.ends then return "TableArrival" end
		return "Table"
	end
	if item.location == "Altar" then
		return if enabled then "Altar" else "Authority"
	end
	if enabled and item.location == "BruteCarried" and typeof(source:GetAttribute("BruteCarrier")) == "string" then
		return "BruteCarried"
	end
	if item.location == "Carried" or source:GetAttribute("PhysicsMode") == "Carried" or source:GetAttribute("MotionState") == "Carried" then return "Authority" end
	if enabled and item.fall and (item.location=="Ground" or (item.location=="Street" and item.hits>=GameConfig.Npc.Street.StunHits)) then return "Ground" end
	if enabled and item.location=="Street" and item.hits<GameConfig.Npc.Street.StunHits and source:GetAttribute("GroundPresentation")==true then return "Street" end
	if enabled and item.location == "Street" and item.hits < GameConfig.Npc.Street.StunHits
		and (source:GetAttribute("PhysicsMode")==nil or source:GetAttribute("PhysicsMode")=="Walking") and source:GetAttribute("MotionState") ~= "Down" then return "Street" end
	return "Authority"
end

local function StepPaintArrival(model: Model, arrival: Types.PaintArrival, now: number): ()
	local t = math.clamp((now - arrival.started) / (arrival.ends - arrival.started), 0, 1)
	local alpha = t * t * (3 - 2 * t)
	local arc = 4 * alpha * (1 - alpha) * Physics.PaintArrival.ArcHeight
	model:PivotTo(arrival.from:Lerp(arrival.target, alpha) + Vector3.yAxis * arc)
end

local function Sanitize(parent: Instance, clone: Model, anchorAll: boolean, keepSockets: boolean)
	for _, node in parent:GetChildren() do
		if node:IsA("WeldConstraint") and (node.Name == "FaceShellWeld" or node.Name == "PrototypeMeshWeld") then
			continue
		elseif node:IsA("LuaSourceContainer") or node:IsA("Humanoid") or node:IsA("Animator") or node:IsA("AnimationController")
			or node:IsA("ProximityPrompt") or node:IsA("LayerCollector") or node:IsA("BodyMover")
			or node:IsA("WeldConstraint") or (node:IsA("JointInstance") and not node:IsA("Motor6D"))
			or node.Name=="CarryResources" or node.Name=="CarryAnchor" or node.Name=="StaggerAttachment" or node.Name=="WhiteBodyShoulder"
			or (node:IsA("Constraint") and not node:IsA("AnimationConstraint") and not (keepSockets and node:IsA("BallSocketConstraint")))
			or (node:IsA("NoCollisionConstraint") and not keepSockets) then
			node:Destroy()
			continue
		elseif node:IsA("BasePart") then
			local isPrototype = node:GetAttribute("PrototypeMesh") == true
			node.Anchored = not isPrototype and (anchorAll or node == clone.PrimaryPart)
			node.CanCollide, node.CanTouch, node.CanQuery = false, false, false
			node.Massless = true
		end
		Sanitize(node,clone,anchorAll,keepSockets)
	end
end
local function Prepare(self: Manager, v: BodyView, receivedPose: Types.BodyPose?)
	debug.profilebegin("WhiteBody.Prepare")
	local source = v.authorityModel
	debug.profilebegin("WhiteBody.SourceMap")
	local sourceJoints, sourceParts = Adapter.MapWithParts(source)
	v.sourceJoints = sourceJoints
	debug.profileend()
	debug.profilebegin("WhiteBody.Clone")
	local clone = source:Clone()
	debug.profileend()
	assert(clone, "source is not archivable")
	v.visualModel = clone
	local clonedRoot = clone:FindFirstChild("HumanoidRootPart")
	if not HasPrimaryRoot(clone) and clonedRoot and clonedRoot:IsA("BasePart") then clone.PrimaryPart = clonedRoot end
	clone.Name = if v.requested == "Table" then "LocalRuneBody" elseif v.requested == "Altar" then "LocalAltarBody" elseif v.requested == "BruteCarried" then "LocalBruteCarriedBody" elseif v.requested == "Cage" then "LocalCageBody" else "LocalWhiteBody"
	local forTable = v.requested == "Table"
	local forArrival = v.requested == "TableArrival"
	local forAltar = v.requested == "Altar"
	local forManual = v.requested == "ManualToss"
	local forBruteCarry = v.requested == "BruteCarried"
	local forCage = v.requested == "Cage"
	local freezePose = forTable or forArrival or forAltar or forManual or forBruteCarry or forCage or v.requested=="ClientCarry"
	debug.profilebegin("WhiteBody.Sanitize")
	Sanitize(clone,clone,freezePose,forTable or forBruteCarry)
	debug.profileend()
	debug.profilebegin("WhiteBody.CloneMap")
	local cloneJoints, cloneParts = Adapter.MapWithParts(clone)
	v.jointMap = cloneJoints
	debug.profileend()
	v.rootTarget = source.PrimaryPart
	if forTable and not self.items[v.id].paintSlot then
		self.tableView:Attach(source,clone,v.jointMap.Root.drive,receivedPose)
	elseif freezePose or v.requested=="Ground" then
		if freezePose then
			for _, joint in v.jointMap do
				local drive = joint.drive
				if drive:IsA("Motor6D") then
					drive.Enabled = false
				else
					drive.IsKinematic, drive.Enabled = true, false
				end
			end
		end
		-- 复用本次关节映射已校验的唯一部件索引，不跨生命周期持有。
		for name, node in sourceParts do
			local copy = cloneParts[name]
			if copy then copy.CFrame = node.CFrame end
		end
	else
		for name, joint in v.jointMap do
			local original = v.sourceJoints[name]
			assert(Adapter.IsKinematic(original), "authority no longer kinematic at "..name)
			joint.child.CFrame = original.child.CFrame
			Adapter.Write(joint,Adapter.Read(original))
		end
	end
	local root, target = clone.PrimaryPart, v.rootTarget
	assert(root and target, "lost root during bind")
	root.CFrame = target.CFrame
	-- Clone may not copy non-replicated local properties. Transfer each current display value explicitly.
	local overlayOnly = source:GetAttribute("PaintOverlayOnly") == true
	for name, node in sourceParts do
		local copy = cloneParts[name]
		if not copy then error("missing visual part "..name) end
		local modifier = node.LocalTransparencyModifier
		v.hidden[node] = modifier
		if v.requested=="ClientCarry" then modifier=1 end
		if forAltar then
			if not overlayOnly and copy:GetAttribute("PrototypeMesh") ~= true and name ~= "HumanoidRootPart" and name ~= "FaceShell" and copy.Transparency >= 0.99 then
				copy.Transparency = 0
			end
			modifier = 0
		end
		SetPartVisibility(copy, modifier)
	end
	local item = self.items[v.id]
	if item then
		local now = workspace:GetServerTimeNow()
		if forArrival and item.paintArrival then StepPaintArrival(clone, item.paintArrival, now) end
		UpdateItemFace(self, item, now)
	end
	if v.requested == "Street" then
		ApplyTunnelPresentation(v, root.Position.X)
	end
	clone.Parent = workspace
	if v.requested=="ClientCarry" then
		local face = self.faceTransitions[v.id]
		if face then ApplyFaceState(clone,face,workspace:GetServerTimeNow()) end
	end
	for part in v.hidden do SetPartVisibility(part, 1) end
	v.mode = v.requested
	debug.profileend()
	return true
end
-- 街道展示根在本地逐帧收敛，保留本地受击动作和上一帧的位置、朝向。
local function FollowStreetRoot(current: CFrame, target: CFrame, dt: number): CFrame
	local seconds = math.clamp(dt, 0, 0.05)
	local blend = 1 - math.exp(-StreetPositionResponse * seconds)
	local delta = target.Position - current.Position
	local positionRatio = math.min(blend, StreetCorrectionSpeed * seconds / math.max(delta.Magnitude, 1e-6))
	local _, angle = (current.Rotation:Inverse() * target.Rotation):ToAxisAngle()
	local turnRatio = math.min(blend, StreetTurnSpeed * seconds / math.max(angle, 1e-6))
	return CFrame.new(current.Position + delta * positionRatio) * current.Rotation:Lerp(target.Rotation, turnRatio)
end

local function BeginFall(self: Manager,v: BodyView,fall: Types.GroundFall,late: boolean)
	ResetTunnelPresentation(v)
	local cfg=Tuning.GetEffectiveConfig()
	local cap=math.floor(if Input.TouchEnabled then cfg.Fall.MobileBodies else cfg.Fall.DesktopBodies)
	local active=if self.tableView.dynamic then 1 else 0
	for _,other in self.views do if other.fall and other.fall.active then active+=1 end end
	local camera=workspace.CurrentCamera
	local root=assert(assert(v.visualModel).PrimaryPart)
	local dist=if camera then math.min(
		(camera.CFrame.Position-fall.target.Position).Magnitude,
		(camera.CFrame.Position-root.CFrame.Position).Magnitude
	) else math.huge
	local near=dist<=cfg.Fall.NearStuds
	local visible=dist<=math.max(cfg.Fall.NearStuds,cfg.LOD.FarStuds)
	local settled=late or not visible or workspace:GetServerTimeNow()-fall.started>cfg.Fall.PhysicsSeconds
	local state=Fall.Begin(root,v.jointMap,fall,v.history or {},v.sampleDt or 0,cfg,self.fallEnabled and active<cap and near,settled)
	v.fall,v.physicsMask=state,state.mask
	v.history=nil
	v.mode,v.requested="Ground","Ground"
	self.contacts[v.id]=nil
	table.clear(v.impacts)
	table.clear(v.offsets)
	self.hitView:Remove(v.id)
end
local function BeginHandoff(v: BodyView, version: number, duration: number, altar: boolean): boolean
	ResetTunnelPresentation(v)
	local visual = v.visualModel
	local visualRoot = visual and visual.PrimaryPart
	local sourceRoot = v.authorityModel.PrimaryPart
	if not visual or visual.Parent ~= workspace or not visualRoot or not sourceRoot then return false end
	local handoff: AuthorityHandoff = {
		started=workspace:GetServerTimeNow(), duration=duration, version=version, altar=altar,
		fromRoot=visualRoot.CFrame, sourceRoot=sourceRoot, parts={},
	}
	for part in v.hidden do
		if part:GetAttribute("PrototypeMesh") == true then continue end
		local copy = visual:FindFirstChild(part.Name)
		if not copy or not copy:IsA("BasePart") or not part:IsDescendantOf(v.authorityModel) then return false end
		table.insert(handoff.parts, {visual=copy, source=part, from=handoff.fromRoot:ToObjectSpace(copy.CFrame)})
	end
	if v.fall then Fall.StopPhysics(v.fall, v.jointMap) end
	for _, joint in v.jointMap do
		local drive = joint.drive
		if drive:IsA("Motor6D") then
			drive.Enabled = false
		else
			drive.IsKinematic, drive.Enabled = true, false
		end
	end
	for _, part in handoff.parts do
		part.visual.Anchored = true
		part.visual.CanCollide = false
	end
	v.fall, v.history = nil, nil
	v.mode, v.requested = if altar then "AltarHandoff" else "CarryHandoff", "Authority"
	v.handoff = handoff
	return true
end

local function StepHandoff(v: BodyView, handoff: AuthorityHandoff, now: number): boolean
	local duration = handoff.duration
	if now >= handoff.started + duration or handoff.sourceRoot ~= v.authorityModel.PrimaryPart then return false end
	local t = math.clamp((now - handoff.started) / duration, 0, 1)
	local alpha = t * t * (3 - 2 * t)
	local sourceRoot = handoff.sourceRoot.CFrame
	local root = handoff.fromRoot:Lerp(sourceRoot, alpha)
	for _, part in handoff.parts do
		if part.visual.Parent ~= v.visualModel or part.source.Parent ~= v.authorityModel then return false end
		part.visual.CFrame = root * part.from:Lerp(sourceRoot:ToObjectSpace(part.source.CFrame), alpha)
	end
	return true
end

local function SmoothStep(t: number): number
	local clamped = math.clamp(t, 0, 1)
	return clamped * clamped * (3 - 2 * clamped)
end

local function LimbInertia(name: string): (number, number)
	if name == "HumanoidRootPart" or name == "LowerTorso" or name == "UpperTorso" then
		return 0, 0
	elseif name == "Head" or name == "FaceShell" then
		return 0.35, 0.14
	elseif string.find(name, "Upper") then
		return 0.55, 0.22
	elseif string.find(name, "Lower") then
		return 0.80, 0.30
	end
	return 1.0, 0.36
end

local function PartRestOffset(visual: BasePart, source: BasePart, sourceRoot: BasePart): CFrame
	if visual.Name == "HumanoidRootPart" then
		return CFrame.identity
	end
	local rest = visual:GetAttribute("RestPose") or source:GetAttribute("RestPose")
	if typeof(rest) == "CFrame" then
		return rest
	end
	return sourceRoot.CFrame:ToObjectSpace(source.CFrame)
end

local function DisableAltarJointDrives(v: BodyView): ()
	for _, joint in v.jointMap do
		local drive = joint.drive
		if drive:IsA("Motor6D") then
			drive.Enabled = false
		else
			drive.IsKinematic, drive.Enabled = true, false
		end
	end
end

local AltarJointOrder = {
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

local AltarGridAnchors: { Vector2 } = {
	Vector2.new(-0.32, 0.18),
	Vector2.new(0.38, -0.22),
	Vector2.new(-0.55, -0.45),
	Vector2.new(0.55, 0.45),
	Vector2.new(0.0, -0.55),
	Vector2.new(0.0, 0.55),
}

local function AltarHash01(seed: number, salt: number): number
	local x = math.sin(seed * 12.9898 + salt * 78.233) * 43758.5453
	return x - math.floor(x)
end

local function AltarHashSigned(seed: number, salt: number): number
	return AltarHash01(seed, salt) * 2 - 1
end

local function AltarJointFamily(name: string): string
	if name == "Waist" then return "Waist"
	elseif name == "Neck" then return "Neck"
	elseif string.find(name, "Shoulder", 1, true) then return "Shoulder"
	elseif string.find(name, "Elbow", 1, true) then return "Elbow"
	elseif string.find(name, "Wrist", 1, true) then return "Wrist"
	elseif string.find(name, "Hip", 1, true) then return "Hip"
	elseif string.find(name, "Knee", 1, true) then return "Knee"
	elseif string.find(name, "Ankle", 1, true) then return "Ankle"
	end
	return "Shoulder"
end

local function ClampAltarJointAngle(family: string, angle: Vector3): Vector3
	local limit = Physics.Joints[family]
	if not limit then
		return angle
	end
	local cone = math.rad(limit.cone) * 0.95
	return Vector3.new(
		math.clamp(angle.X, -cone, cone),
		math.clamp(angle.Y, math.rad(limit.lower) * 0.95, math.rad(limit.upper) * 0.95),
		math.clamp(angle.Z, -cone, cone)
	)
end

local function AltarJointWaveSpec(family: string, seed: number, index: number): (Vector3, number, number, number)
	local cfg = Physics.AltarToss
	local freq = cfg.BoilLimbSwingSpeed * (0.75 + AltarHash01(seed, 200 + index) * 0.55)
	local phase = AltarHash01(seed, 300 + index) * math.pi * 2
	if family == "Waist" then
		return Vector3.new(0.14, 0.16, 0.14), freq, phase, 0.15
	elseif family == "Neck" then
		return Vector3.new(0.22, 0.24, 0.22), freq, phase, 0.55
	elseif family == "Shoulder" then
		return Vector3.new(0.34, 0.18, 0.30), freq, phase, 0.85
	elseif family == "Elbow" then
		return Vector3.new(0.40, 0.10, 0.20), freq, phase, 1.15
	elseif family == "Wrist" then
		return Vector3.new(0.26, 0.08, 0.20), freq, phase, 0.90
	elseif family == "Hip" then
		return Vector3.new(0.30, 0.16, 0.24), freq, phase, 0.78
	elseif family == "Knee" then
		return Vector3.new(0.42, 0.08, 0.18), freq, phase, 1.10
	end
	return Vector3.new(0.24, 0.08, 0.18), freq, phase, 0.85
end

local function BuildAltarFKNodes(v: BodyView, seed: number): { AltarFKNode }
	local cfg = Physics.AltarToss
	local rawRest: { [string]: Vector3 } = {
		Root = Vector3.zero,
		Waist = Vector3.new(AltarHashSigned(seed, 11) * 0.16, AltarHashSigned(seed, 12) * 0.22, AltarHashSigned(seed, 13) * 0.18),
		Neck = Vector3.new(0.06 + AltarHashSigned(seed, 21) * 0.24, AltarHashSigned(seed, 22) * 0.42, AltarHashSigned(seed, 23) * 0.34),
		LeftShoulder = Vector3.new(AltarHashSigned(seed, 31) * 0.38, AltarHashSigned(seed, 32) * 0.24, -(0.58 + AltarHash01(seed, 33) * 0.56)),
		RightShoulder = Vector3.new(AltarHashSigned(seed, 41) * 0.38, AltarHashSigned(seed, 42) * 0.24, 0.58 + AltarHash01(seed, 43) * 0.56),
		LeftElbow = Vector3.new(0.42 + AltarHash01(seed, 51) * 0.55, 0.08 + AltarHash01(seed, 52) * 0.06, 0),
		RightElbow = Vector3.new(0.42 + AltarHash01(seed, 61) * 0.55, -(0.08 + AltarHash01(seed, 62) * 0.06), 0),
		LeftWrist = Vector3.new(AltarHashSigned(seed, 71) * 0.25, 0, AltarHashSigned(seed, 72) * 0.20),
		RightWrist = Vector3.new(AltarHashSigned(seed, 81) * 0.25, 0, AltarHashSigned(seed, 82) * 0.20),
		LeftHip = Vector3.new(0.10 + AltarHash01(seed, 91) * 0.38, AltarHashSigned(seed, 92) * 0.18, -(0.18 + AltarHash01(seed, 93) * 0.24)),
		RightHip = Vector3.new(0.10 + AltarHash01(seed, 101) * 0.38, AltarHashSigned(seed, 102) * 0.18, 0.18 + AltarHash01(seed, 103) * 0.24),
		LeftKnee = Vector3.new(-(0.28 + AltarHash01(seed, 111) * 0.62), 0, 0),
		RightKnee = Vector3.new(-(0.28 + AltarHash01(seed, 112) * 0.62), 0, 0),
		LeftAnkle = Vector3.new(AltarHashSigned(seed, 121) * 0.28, 0, AltarHashSigned(seed, 122) * 0.15),
		RightAnkle = Vector3.new(AltarHashSigned(seed, 123) * 0.28, 0, AltarHashSigned(seed, 124) * 0.15),
	}

	local nodes: { AltarFKNode } = {}
	for index, name in AltarJointOrder do
		local joint = v.jointMap[name]
		if not joint then continue end
		local family = AltarJointFamily(name)
		local restAngles = if name == "Root"
			then Vector3.zero
			else ClampAltarJointAngle(family, rawRest[name] or Vector3.zero)
		local spring: Spring.State? = nil
		if name ~= "Root" then
			local created = Spring.new(cfg.LimbSpringFrequency, cfg.LimbSpringDamping, 1.45, 16)
			created:Reset(Vector3.zero)
			spring = created
		end
		local waveAmp, waveFreq, wavePhase, dragWeight = AltarJointWaveSpec(family, seed, index)
		table.insert(nodes, {
			name = name,
			joint = joint,
			parentPart = joint.parent,
			spring = spring,
			restAngles = restAngles,
			waveAmp = waveAmp,
			waveFreq = waveFreq,
			wavePhase = wavePhase,
			dragWeight = dragWeight,
			family = family,
		})
	end
	return nodes
end

local function TriggerAltarSplashImpulses(toss: LocalAltarToss, intensity: number): ()
	for _, node in toss.fkNodes do
		if node.spring then
			local jitter = math.sin(toss.phase + node.wavePhase) * 0.65
			node.spring:Impulse(Vector3.new(2.5 * node.dragWeight * intensity, jitter * 0.6, jitter * 0.9))
		end
	end
end

local function ApplyAltarFKPose(
	toss: LocalAltarToss,
	rootCFrame: CFrame,
	now: number,
	dt: number,
	climax: number,
	waterDrag: number,
	blendWeight: number
): ()
	if blendWeight <= 0 then return end
	local cfg = Physics.AltarToss
	if now >= toss.nextBubblePokeAt and #toss.fkNodes > 1 then
		toss.nextBubblePokeAt = now + 0.55 + AltarHash01(math.floor(now * 13), math.floor(toss.phase * 100)) * 0.75
		local pick = 2 + math.floor(AltarHash01(math.floor(now * 17), math.floor(toss.phase * 57)) * (#toss.fkNodes - 1))
		local poked = toss.fkNodes[math.clamp(pick, 2, #toss.fkNodes)]
		if poked and poked.spring then
			local sideSign = if AltarHash01(math.floor(now * 23), pick) > 0.5 then 1 else -1
			poked.spring:Impulse(Vector3.new(1.8 + climax * 1.4, sideSign * 0.7, sideSign * 1.1))
		end
	end

	local waveBoost = cfg.BoilLimbSwingScale * (1 + climax * (cfg.BoilStruggleGain * 0.55))
	local fkWorld: { [BasePart]: CFrame } = {}
	for _, node in toss.fkNodes do
		local joint = node.joint
		local parentCF = if joint.parent == joint.child or node.name == "Root"
			then rootCFrame
			else (fkWorld[node.parentPart] or node.parentPart.CFrame)
		local totalAngles = node.restAngles
		if node.spring then
			local freq = node.waveFreq * (1 + climax * cfg.BoilStruggleGain)
			local wave = Vector3.new(
				math.sin(now * freq + node.wavePhase) * node.waveAmp.X,
				math.cos(now * (freq * 0.73) + node.wavePhase * 1.4) * node.waveAmp.Y,
				math.sin(now * (freq * 0.86) + node.wavePhase * 0.8) * node.waveAmp.Z
			) * waveBoost
			local dragOffset = Vector3.new(waterDrag * node.dragWeight, 0, 0)
			node.spring.Target = wave + dragOffset
			local offset = if dt > 0 then node.spring:Step(dt) else node.spring.Position
			totalAngles = ClampAltarJointAngle(node.family, node.restAngles + offset)
		end
		local totalRot = CFrame.fromEulerAnglesYXZ(totalAngles.X, totalAngles.Y, totalAngles.Z)
		local targetWorld = parentCF * joint.c0 * totalRot * joint.c1:Inverse()
		fkWorld[joint.child] = targetWorld
		if blendWeight >= 0.999 then
			joint.child.CFrame = targetWorld
		else
			local currentLocal = rootCFrame:ToObjectSpace(joint.child.CFrame)
			local targetLocal = rootCFrame:ToObjectSpace(targetWorld)
			joint.child.CFrame = rootCFrame * currentLocal:Lerp(targetLocal, blendWeight)
		end
	end
end

local function GetAltarSurface(self: Manager, fallbackMouth: CFrame): (CFrame, number, number)
	local sea = self.altarSea
	if sea and sea:IsDescendantOf(workspace) then
		local size = sea.Size
		local offset = Vector3.zero
		local mesh = sea:FindFirstChildWhichIsA("SpecialMesh")
		if mesh then
			size *= mesh.Scale
			offset = mesh.Offset
		end
		local surfaceCenter = sea.CFrame * CFrame.new(offset + Vector3.new(0, size.Y * 0.5, 0))
		local safeHalfX = math.max(0.25, size.X * 0.5 - Physics.AltarToss.FloatWallMargin)
		local safeHalfZ = math.max(0.25, size.Z * 0.5 - Physics.AltarToss.FloatWallMargin)
		return surfaceCenter, safeHalfX, safeHalfZ
	end
	return CFrame.new(fallbackMouth.Position - Vector3.yAxis * 0.35), 1.6, 1.6
end

local function SyncAltarSlots(self: Manager): ()
	local maxVisible = math.max(1, Physics.AltarToss.MaxVisibleBodies)
	for slotIndex, bodyId in self.altarSlots do
		if slotIndex < 1 or slotIndex > maxVisible then
			self.altarSlots[slotIndex] = nil
			continue
		end
		local view = self.views[bodyId]
		if not view or view.mode ~= "Altar" or not view.altarToss then
			self.altarSlots[slotIndex] = nil
		end
	end

	local unassigned: { BodyView } = {}
	for _, view in self.views do
		if view.mode ~= "Altar" or not view.altarToss then continue end
		local toss = view.altarToss
		local assignedSlot = toss.slotIndex
		if assignedSlot and assignedSlot >= 1 and assignedSlot <= maxVisible and self.altarSlots[assignedSlot] == view.id then
			toss.isOverflow = false
		else
			toss.slotIndex = nil
			table.insert(unassigned, view)
		end
	end

	if #unassigned == 0 then return end
	table.sort(unassigned, function(a: BodyView, b: BodyView): boolean
		local ta = assert(a.altarToss)
		local tb = assert(b.altarToss)
		if ta.boilStarted ~= tb.boilStarted then
			return ta.boilStarted < tb.boilStarted
		end
		return a.id < b.id
	end)

	local nextFree = 1
	for _, view in unassigned do
		local toss = assert(view.altarToss)
		while nextFree <= maxVisible and self.altarSlots[nextFree] ~= nil do
			nextFree += 1
		end
		if nextFree <= maxVisible then
			self.altarSlots[nextFree] = view.id
			toss.slotIndex = nextFree
			toss.isOverflow = false
			nextFree += 1
		else
			toss.slotIndex = nil
			toss.isOverflow = true
			toss.revealAlpha = 0
		end
	end
end

local AltarPanicFaceTexture = "rbxassetid://1102142750"

local function ComputeBoilSlotCFrame(self: Manager, toss: LocalAltarToss, now: number, remaining: number): (CFrame, number, number)
	local cfg = Physics.AltarToss
	local surfaceCenter, safeHalfX, safeHalfZ = GetAltarSurface(self, toss.mouth)
	local slotIndex = toss.slotIndex or 1
	local anchor = AltarGridAnchors[((slotIndex - 1) % #AltarGridAnchors) + 1]
	if safeHalfX < safeHalfZ then
		anchor = Vector2.new(anchor.Y, anchor.X)
	end

	local extractLead = math.max(cfg.ExtractLeadSeconds, 0.1)
	local pullLead = math.clamp(cfg.SoulPullLeadSeconds, 0.1, extractLead)
	local snapLead = math.clamp(cfg.ThreadSnapLeadSeconds, 0.05, pullLead)

	local isLifting = not toss.isOverflow and remaining <= extractLead and remaining > pullLead
	local isPulling = not toss.isOverflow and remaining <= pullLead and remaining > snapLead
	local isPlummeting = not toss.isOverflow and remaining <= snapLead

	local boilAge = math.max(0, now - toss.boilStarted)
	local driftX = (math.sin(now * cfg.OrbitSpeed + toss.phase) * 0.65
		+ math.cos(now * cfg.OrbitSpeed * 1.63 + toss.phase * 2.1) * 0.35) * cfg.DriftAmplitude
	local driftZ = (math.cos(now * cfg.OrbitSpeed * 0.87 + toss.phase * 1.4) * 0.65
		+ math.sin(now * cfg.OrbitSpeed * 1.49 + toss.phase * 0.7) * 0.35) * cfg.DriftAmplitude

	-- 保持多具白膜在各自锅内槽位水平错落，不挤成一团
	local spreadPull = if isLifting or isPulling then 0.92 else 1
	local localX = if toss.isOverflow
		then 0
		else math.clamp((anchor.X * safeHalfX + driftX * (if isPlummeting then 0.25 else 1)) * spreadPull, -safeHalfX, safeHalfX)
	local localZ = if toss.isOverflow
		then 0
		else math.clamp((anchor.Y * safeHalfZ + driftZ * (if isPlummeting then 0.25 else 1)) * spreadPull, -safeHalfZ, safeHalfZ)

	local bob = math.sin(now * cfg.BobSpeed + toss.phase) * cfg.BobAmplitude
	local splashAge = now - toss.landEnds
	local dip = 0
	if splashAge >= 0 and splashAge < cfg.SplashReboundSeconds then
		local u = splashAge / math.max(cfg.SplashReboundSeconds, 0.001)
		dip = -cfg.SplashDipDepth * math.exp(-u * 3.4) * math.sin(u * math.pi * 1.7)
	end

	local heightOffset = 0
	local archPitch = 0
	local jitterAmp = 0
	local tumbleSpin = 0
	local phaseCode = 0 -- 0=boil, 1=thrash, 2=pull, 3=sink
	if toss.isOverflow then
		heightOffset = -cfg.OverflowSinkDepth
	elseif isLifting then
		-- 留在锅内液面暴沸扑腾，不浮空离水
		phaseCode = 1
		local u = math.clamp((extractLead - remaining) / math.max(extractLead - pullLead, 0.001), 0, 1)
		heightOffset = math.sin(now * 16 + toss.phase) * 0.14 + 0.08 * u
		archPitch = -0.18 * math.sin(now * 12 + toss.phase)
		jitterAmp = cfg.ClimaxJitter * (0.55 + 0.35 * u)
	elseif isPulling then
		-- 贴合液面被向上拉扯震颤，绝不脱离水面
		phaseCode = 2
		local u = math.clamp((pullLead - remaining) / math.max(pullLead - snapLead, 0.001), 0, 1)
		local tug = math.sin(u * math.pi * 6) * 0.10
		heightOffset = 0.08 + tug
		archPitch = -0.22 - 0.12 * math.sin(u * math.pi * 6)
		jitterAmp = cfg.ClimaxJitter * (0.9 + 0.5 * u)
	elseif isPlummeting then
		-- 绷断瞬间直接从液面失魂沉入锅底
		phaseCode = 3
		local u = math.clamp((snapLead - remaining) / math.max(snapLead, 0.001), 0, 1)
		heightOffset = -cfg.ClimaxSinkDepth * (u * u)
		archPitch = 0.24 * u
		tumbleSpin = (if toss.phase > math.pi then 1 else -1) * u * 0.55
		jitterAmp = cfg.ClimaxJitter * 0.2 * (1 - u)
	end

	local jitter = Vector3.new(
		math.sin(now * 33 + toss.phase),
		math.cos(now * 29 + toss.phase * 1.3) * 0.35,
		math.sin(now * 37 + toss.phase * 2.1)
	) * jitterAmp

	local planePos = (surfaceCenter * CFrame.new(localX, 0, localZ)).Position
	local worldPos = planePos
		+ Vector3.new(0, -cfg.FloatSubmergeDepth + toss.heightJitter + bob * (if phaseCode == 0 then 1 else 0.7) + dip + heightOffset, 0)
		+ jitter

	local spinAngle = toss.baseYaw
		+ math.sin(boilAge * cfg.YawSpinSpeed + toss.phase) * (if phaseCode == 0 then 0.55 else 0.28)
		+ tumbleSpin
	local rollScale = if phaseCode == 1 then 1.55 elseif phaseCode == 2 then 1.85 else 1
	local pitchBob = math.sin(now * (cfg.BobSpeed * (if phaseCode == 1 or phaseCode == 2 then 2.4 else 0.85)) + toss.phase * 1.4) * cfg.RollAmplitude * rollScale
	local rollBob = math.cos(now * (cfg.BobSpeed * (if phaseCode == 1 or phaseCode == 2 then 2.1 else 0.72)) + toss.phase * 0.9) * cfg.RollAmplitude * rollScale
	local rotation = CFrame.Angles(0, spinAngle, 0)
		* CFrame.Angles(GameConfig.Paint.Camera.LiePitch + archPitch + pitchBob, 0, toss.layRoll + rollBob)
	return CFrame.new(worldPos) * rotation, surfaceCenter.Position.Y, phaseCode
end

local function MaybeFireAltarSplash(self: Manager, toss: LocalAltarToss, position: Vector3, intensity: number): ()
	if toss.splashFired then return end
	toss.splashFired = true
	if self.onAltarSplash then
		self.onAltarSplash(position, intensity)
	end
end

local function StepAltarBoil(self: Manager, v: BodyView, now: number, dt: number): ()
	local toss = v.altarToss
	local visual = v.visualModel
	local visualRoot = visual and visual.PrimaryPart
	if not toss or not visual or visual.Parent ~= workspace or not visualRoot then return end

	local cfg = Physics.AltarToss
	local altarCfg = GameConfig.Processing.Altar
	local conversionSeconds = math.max(altarCfg.ConversionSeconds, 0.001)
	local dissolveSeconds = math.clamp(cfg.ClimaxDissolveSeconds, 0.1, conversionSeconds)
	local convertEnds = toss.convertEnds or (toss.landEnds + conversionSeconds)
	local remaining = math.max(convertEnds - now, 0)
	local progress = math.clamp(1 - remaining / conversionSeconds, 0, 1)
	local extractLead = math.clamp(cfg.ExtractLeadSeconds, 0.2, conversionSeconds)
	local snapLead = math.clamp(cfg.ThreadSnapLeadSeconds, 0.05, extractLead)

	if toss.isOverflow then
		toss.revealAlpha = 0
	else
		toss.revealAlpha = math.min(1, toss.revealAlpha + dt / math.max(cfg.RevealSeconds, 0.001))
	end

	local frame, surfaceY, phaseCode = ComputeBoilSlotCFrame(self, toss, now, remaining)
	visualRoot.CFrame = frame

	-- 锅内扑腾拍水与脱壳沉没水花
	if not toss.isOverflow and self.onAltarSplash then
		if (phaseCode == 1 or phaseCode == 2) and now >= toss.nextStruggleSplashAt then
			toss.nextStruggleSplashAt = now + 0.36 + AltarHash01(math.floor(now * 17), math.floor(toss.phase * 100)) * 0.22
			self.onAltarSplash(Vector3.new(frame.Position.X, surfaceY, frame.Position.Z), 0.72)
		end
		if phaseCode == 3 and not toss.dropSplashFired then
			toss.dropSplashFired = true
			self.onAltarSplash(Vector3.new(frame.Position.X, surfaceY, frame.Position.Z), 1.15)
		end
	end

	local struggleIntensity = if phaseCode == 1 then 0.65 elseif phaseCode == 2 then 1.0 else 0
	local dissolveProgress = if phaseCode == 3 then math.clamp((snapLead - remaining) / math.max(snapLead, 0.001), 0, 1) else 0
	local dissolveFade = SmoothStep((dissolveProgress - 0.38) / 0.62)
	local alphaVisible = if toss.isOverflow then 0 else toss.revealAlpha * (1 - dissolveFade)

	local verticalVel = 0
	if toss.prevRootY ~= nil and dt > 1e-4 then
		verticalVel = math.clamp((frame.Position.Y - toss.prevRootY) / dt, -22, 22)
	end
	toss.prevRootY = frame.Position.Y
	local waterDrag = -verticalVel * cfg.LimbWaterDragGain

	ApplyAltarFKPose(toss, frame, now, dt, if phaseCode == 3 then 0 else struggleIntensity, waterDrag, 1)

	local charBlend = if phaseCode == 3 then math.clamp(dissolveProgress * 3.8, 0.65, 1) else 0
	local tintAlpha = math.clamp(progress * cfg.CookTintMaxAlpha + struggleIntensity * 0.16, 0, 0.65)
	for _, part in toss.parts do
		local copy = part.visual
		if (not part.isPrototype and copy.Parent ~= visual) or (part.isPrototype and not copy:IsDescendantOf(visual)) then continue end
		if copy.Name ~= "HumanoidRootPart" and copy.Name ~= "FaceShell" then
			local cooked = part.baseColor:Lerp(cfg.CookTintColor, tintAlpha)
			copy.Color = if charBlend > 0 then cooked:Lerp(cfg.CharColor, charBlend) else cooked
		elseif copy.Name == "FaceShell" and (phaseCode == 1 or phaseCode == 2) then
			local decal = copy:FindFirstChild("FaceDecal")
			if decal and decal:IsA("Decal") and decal.Texture ~= AltarPanicFaceTexture then
				decal.Texture = AltarPanicFaceTexture
			end
		end
		SetPartVisibility(copy, part.baseTransparency + (1 - part.baseTransparency) * (1 - alphaVisible))
	end
	SyncFaceShell(visual)

	local climaxFlash = if phaseCode == 1 or phaseCode == 2
		then math.clamp(0.25 + 0.15 * math.sin(now * 16 + toss.phase), 0, 0.45)
		else 0
	self.altarVisualStates[v.id] = {
		brightness = climaxFlash,
		transparency = 1 - alphaVisible,
	}
end

local function TableAltarFrame(toss: LocalAltarToss, floatTarget: CFrame, lift: number, flight: number, landing: number, side: number, tumble: number): CFrame
	local cfg = Physics.AltarToss
	local launch = toss.fromRoot + Vector3.yAxis * cfg.LiftHeight
	local contact = floatTarget.Rotation + (toss.mouth.Position + toss.mouth.UpVector * cfg.MouthClearance)
		+ toss.mouth.RightVector * side * cfg.BatchSpread
	-- 两段在炉口共享竖直速度。修正集中在飞行末尾，入炉后逐渐减速。
	local entryDrop = (contact.Position.Y - floatTarget.Position.Y) * 1.5
	local frame: CFrame
	if lift < 1 then
		frame = toss.fromRoot:Lerp(launch, SmoothStep(lift))
	elseif flight < 1 then
		local alpha = SmoothStep(flight)
		local timeRatio = (toss.flightEnds - toss.flightStarts) / math.max(toss.landEnds - toss.flightEnds, 0.001)
		local arc = 4 * alpha * (1 - alpha) * cfg.ArcHeight
		local approach = entryDrop * timeRatio * flight^8 * (1 - flight)
		frame = launch:Lerp(contact, alpha) + Vector3.yAxis * (arc + approach)
	else
		local descent = entryDrop * landing * (1 - landing)^2
		frame = contact:Lerp(floatTarget, SmoothStep(landing)) - Vector3.yAxis * descent
	end
	local pitch = (math.sin(toss.phase + flight * math.pi * 1.5) * 0.40 + flight * 0.28) * tumble
	-- 接近炉口时收住偏转头脚的翻滚，保留俯仰和关节摆动。
	local bankWeight = 1 - SmoothStep((flight - 0.75) / 0.25)
	local roll = (math.sin(toss.phase) * 0.22 + side * flight) * tumble * bankWeight
	return frame * CFrame.Angles(pitch, side * flight * 0.35 * tumble, roll)
end

local function StepTableAltarToss(self: Manager, v: BodyView, toss: LocalAltarToss, root: BasePart, now: number, dt: number): ()
	local cfg = Physics.AltarToss
	local lift = math.clamp((now - toss.started) / math.max(toss.flightStarts - toss.started, 0.001), 0, 1)
	local flight = math.clamp((now - toss.flightStarts) / math.max(toss.flightEnds - toss.flightStarts, 0.001), 0, 1)
	local landing = math.clamp((now - toss.flightEnds) / math.max(toss.landEnds - toss.flightEnds, 0.001), 0, 1)
	local side = math.cos(toss.phase)
	local tumble = math.sin(lift * (math.pi / 2)) * (1 - SmoothStep(landing))
	local floatTarget, surfaceY = ComputeBoilSlotCFrame(self, toss, now, 0)
	local frame = TableAltarFrame(toss, floatTarget, lift, flight, landing, side, tumble)
	root.CFrame = frame
	toss.prevRootY = frame.Position.Y
	if now >= toss.flightEnds and (frame.Position.Y <= surfaceY + 0.35 or landing >= 0.5) then
		MaybeFireAltarSplash(self, toss, Vector3.new(frame.Position.X, surfaceY, frame.Position.Z), 1.0)
	end
	local restBlend = SmoothStep(lift) * 0.28 + SmoothStep(flight) * 0.42 + SmoothStep(landing) * 0.30
	local overflowFade = if toss.isOverflow then SmoothStep((landing - 0.2) / 0.8) else 0
	local elapsed = math.max(0, now - toss.started)
	local bases = toss.poseBases
	bases[root] = frame
	for _, part in toss.parts do
		local visual = part.visual
		if part.isPrototype then
			local visualModel = v.visualModel
			if visualModel and visual:IsDescendantOf(visualModel) then
				SetPartVisibility(visual, part.baseTransparency + (1 - part.baseTransparency) * overflowFade)
			end
			continue
		end
		if visual.Parent ~= v.visualModel then continue end
		local base = frame * part.fromOffset:Lerp(part.restOffset, restBlend)
		bases[visual] = base
		local joint = part.joint
		local parentBase = joint and bases[joint.parent]
		if joint and parentBase then
			base = joint.parent.CFrame * parentBase:ToObjectSpace(base)
			local lag = part.lag * cfg.LimbLagSeconds
			local swing = math.sin((elapsed - lag) * cfg.LimbSwingSpeed + toss.phase + joint.c0.Position.X)
				* part.swingAngle * tumble
			base = base * joint.c1 * CFrame.Angles(swing, 0, swing * side * 0.45) * joint.c1:Inverse()
		end
		visual.CFrame = base
		SetPartVisibility(visual, part.baseTransparency + (1 - part.baseTransparency) * overflowFade)
	end
	if landing > 0 then
		ApplyAltarFKPose(toss, frame, now, dt, 0, 0.35 * landing, SmoothStep(landing))
	end
	local visualModel = v.visualModel
	if visualModel then SyncFaceShell(visualModel) end
	self.altarVisualStates[v.id] = {
		brightness = 0,
		transparency = overflowFade,
	}
end

local function StepAltarToss(self: Manager, v: BodyView, now: number, dt: number): ()
	local toss = v.altarToss
	local visual = v.visualModel
	local visualRoot = visual and visual.PrimaryPart
	if not toss or toss.settled or not visual or visual.Parent ~= workspace or not visualRoot then return end
	if now >= toss.landEnds then
		local floatTarget, surfaceY = ComputeBoilSlotCFrame(self, toss, now, 0)
		local freshSplash = not toss.splashFired and now - toss.landEnds < 0.5
		if freshSplash then
			MaybeFireAltarSplash(self, toss, Vector3.new(floatTarget.Position.X, surfaceY, floatTarget.Position.Z), if toss.fromTable then 1.0 else 0.85)
		end
		toss.settled = true
		toss.revealAlpha = if toss.isOverflow then 0 else 1
		if freshSplash or now - toss.landEnds < 0.35 then
			TriggerAltarSplashImpulses(toss, if toss.fromTable then 1.0 else 0.85)
		end
		StepAltarBoil(self, v, now, dt)
		return
	end
	if toss.fromTable then
		StepTableAltarToss(self, v, toss, visualRoot, now, dt)
		return
	end
	local altarCfg = Physics.AltarToss
	local launchRoot = toss.fromRoot
	local floatTarget, surfaceY = ComputeBoilSlotCFrame(self, toss, now, 0)
	local dropRoot = floatTarget.Rotation + (toss.mouth.Position + toss.mouth.UpVector * altarCfg.MouthClearance)
	local rootCFrame: CFrame
	local limbProgress = 0
	local limbPitch = 0
	local overflowFade = 0
	local landingBlend = 0
	if now < toss.flightEnds then
		local span = math.max(toss.flightEnds - toss.flightStarts, 0.001)
		local raw = math.clamp((now - toss.flightStarts) / span, 0, 1)
		local alpha = SmoothStep(raw)
		local base = launchRoot:Lerp(dropRoot, alpha)
		local arc = 4 * alpha * (1 - alpha) * altarCfg.ArcHeight
		rootCFrame = base + Vector3.yAxis * arc
		limbProgress = alpha * 0.85
		limbPitch = math.sin(raw * math.pi) * 0.75
	else
		local span = math.max(toss.landEnds - toss.flightEnds, 0.001)
		local raw = math.clamp((now - toss.flightEnds) / span, 0, 1)
		local alpha = SmoothStep(raw)
		rootCFrame = dropRoot:Lerp(floatTarget, alpha)
		if rootCFrame.Position.Y <= surfaceY + 0.35 or raw >= 0.5 then
			MaybeFireAltarSplash(self, toss, Vector3.new(rootCFrame.Position.X, surfaceY, rootCFrame.Position.Z), 0.85)
		end
		overflowFade = if toss.isOverflow then SmoothStep((raw - 0.2) / 0.8) else 0
		limbProgress = 0.85 + alpha * 0.15
		limbPitch = -math.sin(raw * math.pi) * (1 - raw) * 0.65
		landingBlend = alpha
	end
	visualRoot.CFrame = rootCFrame
	toss.prevRootY = rootCFrame.Position.Y
	for _, part in toss.parts do
		if part.isPrototype then
			if part.visual:IsDescendantOf(visual) then
				SetPartVisibility(part.visual, part.baseTransparency + (1 - part.baseTransparency) * overflowFade)
			end
			continue
		end
		if part.visual.Parent ~= visual then continue end
		local delayed = math.clamp((limbProgress - part.lag * 0.12) / math.max(1 - part.lag * 0.12, 0.001), 0, 1)
		local localFrame = part.fromOffset:Lerp(part.restOffset, SmoothStep(delayed))
		if part.swingAngle > 0 and math.abs(limbPitch) > 1e-4 then
			localFrame = localFrame * CFrame.Angles(limbPitch * part.swingAngle, 0, 0)
		end
		part.visual.CFrame = rootCFrame * localFrame
		SetPartVisibility(part.visual, part.baseTransparency + (1 - part.baseTransparency) * overflowFade)
	end
	if landingBlend > 0 then
		ApplyAltarFKPose(toss, rootCFrame, now, dt, 0, 0.35 * landingBlend, landingBlend)
	end
	SyncFaceShell(visual)
	self.altarVisualStates[v.id] = {
		brightness = 0,
		transparency = overflowFade,
	}
end

local function BeginAltarToss(self: Manager, v: BodyView, item: Types.ItemView, fromTable: boolean): boolean
	local visual = v.visualModel
	local visualRoot = visual and visual.PrimaryPart
	local sourceRoot = v.authorityModel.PrimaryPart
	if not visual or visual.Parent ~= workspace or not visualRoot or not sourceRoot then return false end
	local now = workspace:GetServerTimeNow()
	local tossInfo = item.altarToss
	local started = if tossInfo then tossInfo.started else item.altarTossStarted
	local isLateJoin = started == nil
	local conversionSeconds = GameConfig.Processing.Altar.ConversionSeconds
	local effectiveStarted = if started ~= nil
		then started
		else (if item.convertEnds then item.convertEnds - conversionSeconds else now)

	DisableAltarJointDrives(v)
	local visualTorso = visual:FindFirstChild("UpperTorso")
	local sourceTorso = v.authorityModel:FindFirstChild("UpperTorso")
	local fromRoot = visualRoot.CFrame
	if fromTable then
		if visualTorso and visualTorso:IsA("BasePart") and sourceTorso and sourceTorso:IsA("BasePart") then
			local torsoRest = PartRestOffset(visualTorso, sourceTorso, sourceRoot)
			fromRoot = visualTorso.CFrame * torsoRest:Inverse()
			visualRoot.CFrame = fromRoot
		end
	elseif tossInfo then
		fromRoot = tossInfo.from
		visualRoot.CFrame = fromRoot
	end

	local altarCfg = Physics.AltarToss
	local flightStarts = if isLateJoin
		then effectiveStarted
		elseif tossInfo then tossInfo.flightStarts
		else effectiveStarted + (if fromTable then altarCfg.LiftSeconds else 0)
	local flightEnds = if isLateJoin then effectiveStarted else flightStarts + altarCfg.FlightSeconds
	local isTableToss = not isLateJoin and flightStarts > effectiveStarted
	local landSeconds = if isTableToss then altarCfg.TableLandingSeconds else altarCfg.LandSeconds
	local landEnds = if isLateJoin
		then effectiveStarted
		elseif tossInfo and tossInfo.landEnds then tossInfo.landEnds
		else flightEnds + landSeconds
	local fallbackMouth = if self.altarMouth then self.altarMouth.WorldCFrame else sourceRoot.CFrame + Vector3.yAxis * altarCfg.IntakeDepth
	local restRoot = if tossInfo then tossInfo.rest else fallbackMouth
	local parts: { LocalAltarPart } = {}
	local jointsByPart: { [BasePart]: Adapter.Joint } = {}
	for _, joint in v.jointMap do jointsByPart[joint.child] = joint end
	local overlayOnly = v.authorityModel:GetAttribute("PaintOverlayOnly") == true
	for part in v.hidden do
		local copy = visual:FindFirstChild(part.Name, true)
		if not copy or not copy:IsA("BasePart") or not part:IsDescendantOf(v.authorityModel) then return false end
		local isPrototype = copy:GetAttribute("PrototypeMesh") == true
		copy.Anchored = not isPrototype
		copy.CanCollide = false
		copy.CanTouch = false
		copy.CanQuery = false
		copy.AssemblyLinearVelocity = Vector3.zero
		copy.AssemblyAngularVelocity = Vector3.zero
		if not isPrototype and not overlayOnly and copy.Name ~= "HumanoidRootPart" and copy.Name ~= "FaceShell" and copy.Transparency >= 0.99 then
			copy.Transparency = 0
		end
		local baseTransparency = if copy.Name == "HumanoidRootPart" then 1 else 0
		SetPartVisibility(copy, baseTransparency)
		local lag, swingAngle = LimbInertia(copy.Name)
		local fromOffset = if fromTable
			then fromRoot:ToObjectSpace(copy.CFrame)
			else sourceRoot.CFrame:ToObjectSpace(part.CFrame)
		local joint = jointsByPart[copy]
		local depth = 0
		local ancestor = joint
		while ancestor do
			depth += 1
			ancestor = jointsByPart[ancestor.parent]
		end
		table.insert(parts, {
			visual = copy,
			source = part,
			fromOffset = fromOffset,
			restOffset = PartRestOffset(copy, part, sourceRoot),
			lag = lag,
			swingAngle = swingAngle,
			joint = joint,
			depth = depth,
			baseColor = copy.Color,
			baseTransparency = baseTransparency,
			isPrototype = isPrototype,
		})
	end
	table.sort(parts, function(a, b) return a.depth < b.depth end)
	local seed = 0
	for index = 1, #v.id do seed = (seed * 31 + string.byte(v.id, index)) % 997 end
	local rollBucket = (seed % 100) / 100
	local layRoll: number
	if rollBucket < 0.48 then
		layRoll = ((seed % 29) / 28 - 0.5) * 0.44
	elseif rollBucket < 0.74 then
		layRoll = 0.72 + ((seed % 17) / 16) * 0.42
	else
		layRoll = -(0.72 + ((seed % 19) / 18) * 0.42)
	end
	local _, restYaw, _ = restRoot:ToEulerAnglesYXZ()
	local baseYaw = restYaw + ((seed % 37) / 36 - 0.5) * 1.4
	local heightJitter = ((seed % 23) / 22 - 0.5) * 0.16
	local fkNodes = BuildAltarFKNodes(v, seed)

	v.altarToss = {
		started = effectiveStarted,
		flightStarts = flightStarts,
		flightEnds = flightEnds,
		landEnds = landEnds,
		boilStarted = landEnds,
		convertEnds = item.convertEnds,
		fromRoot = fromRoot,
		restRoot = restRoot,
		mouth = if tossInfo then tossInfo.mouth else fallbackMouth,
		fromTable = isTableToss,
		settled = isLateJoin,
		splashFired = isLateJoin,
		liftSplashFired = false,
		dropSplashFired = false,
		nextStruggleSplashAt = now + 0.25,
		slotIndex = nil,
		revealAlpha = 1,
		layRoll = layRoll,
		baseYaw = baseYaw,
		heightJitter = heightJitter,
		isOverflow = false,
		parts = parts,
		fkNodes = fkNodes,
		prevRootY = nil,
		nextBubblePokeAt = now + 0.4 + AltarHash01(seed, 401) * 0.6,
		phase = seed / 997 * 2 * math.pi,
		poseBases = {},
	}
	SyncAltarSlots(self)
	if isLateJoin then
		StepAltarBoil(self, v, now, 1 / 60)
	end
	return true
end

local function SyncAltarToss(self: Manager, v: BodyView, item: Types.ItemView): ()
	local tossInfo = item.altarToss
	local current = v.altarToss
	if not current then
		BeginAltarToss(self, v, item, false)
		return
	end
	if item.convertEnds then
		current.convertEnds = item.convertEnds
		local minStart = item.convertEnds - GameConfig.Processing.Altar.ConversionSeconds
		if current.settled and current.boilStarted > minStart then
			current.boilStarted = minStart
		end
	end
	if tossInfo then
		current.restRoot = tossInfo.rest
		current.mouth = tossInfo.mouth
		current.flightStarts = tossInfo.flightStarts
		current.flightEnds = tossInfo.flightStarts + Physics.AltarToss.FlightSeconds
		current.landEnds = tossInfo.landEnds
		current.boilStarted = tossInfo.landEnds
		current.fromTable = tossInfo.flightStarts > tossInfo.started
	end
end

local function TransitionTableToAltar(self: Manager, v: BodyView, item: Types.ItemView): boolean
	local visual = v.visualModel
	if not visual or visual.Parent ~= workspace or not HasPrimaryRoot(visual) then return false end
	if self.tableView.model == visual then
		self.tableView:Clear()
	end
	BodyPlacementMarkers.RestoreModel(visual)
	visual.Name = "LocalAltarBody"
	DisableAltarJointDrives(v)
	for _, node in visual:GetDescendants() do
		if node:IsA("BasePart") then
			node.Anchored = true
			node.CanCollide, node.CanTouch, node.CanQuery = false, false, false
			node.Massless = true
			node.AssemblyLinearVelocity = Vector3.zero
			node.AssemblyAngularVelocity = Vector3.zero
		end
	end
	v.handoff = nil
	v.fall, v.history = nil, nil
	v.mode, v.requested = "Altar", "Altar"
	v.appliedVersion = item.version
	BeginAltarToss(self, v, item, true)
	return true
end

local BruteRefTorsoSize = Vector3.new(2, 1.6, 1)

local function BruteModelName(carrierId: string): string
	if carrierId == "Brute1" then
		return "HellBrute_1"
	elseif carrierId == "Brute2" then
		return "HellBrute_2"
	end
	return carrierId
end

local function FindAgentsFolder(self: Manager): Folder?
	local cached = self.agentsFolder
	if cached and cached:IsDescendantOf(workspace) then
		return cached
	end
	local found = workspace:FindFirstChild("AutomationAgents", true)
	if found and found:IsA("Folder") then
		self.agentsFolder = found
		return found
	end
	self.agentsFolder = nil
	return nil
end

local function ResolveClientBruteSupport(self: Manager, carrierId: string, carryLevel: number): (BasePart?, Vector3, number)
	local folder = FindAgentsFolder(self)
	if not folder then
		return nil, Vector3.one, 1
	end
	if carryLevel >= 2 then
		local trailRig = folder:FindFirstChild(carrierId .. "_CarryRig")
		if trailRig and trailRig:IsA("Model") and trailRig.PrimaryPart then
			return trailRig.PrimaryPart, Vector3.one, carryLevel
		end
	end
	local bruteModel = folder:FindFirstChild(BruteModelName(carrierId))
	if not bruteModel or not bruteModel:IsA("Model") then
		return nil, Vector3.one, 1
	end
	if carryLevel >= 2 then
		local backRig = bruteModel:FindFirstChild("CarryBackRig")
		if backRig and backRig:IsA("Model") and backRig.PrimaryPart then
			return backRig.PrimaryPart, Vector3.one, carryLevel
		end
	end
	local torso = bruteModel:FindFirstChild("UpperTorso") or bruteModel:FindFirstChild("Torso")
	local root = bruteModel.PrimaryPart or bruteModel:FindFirstChild("HumanoidRootPart")
	local support = if torso and torso:IsA("BasePart")
		then torso
		elseif root and root:IsA("BasePart") then root
		else nil
	if not support then
		return nil, Vector3.one, 1
	end
	if support.Name == "Torso" then
		return support, Vector3.new(support.Size.X / BruteRefTorsoSize.X, 1, support.Size.Z / BruteRefTorsoSize.Z), 1
	end
	return support, support.Size / BruteRefTorsoSize, 1
end

local function DeterministicJitter(id: string, carryLevel: number, layer: number): CFrame
	local seed = 5381 + carryLevel * 131 + layer * 977
	for i = 1, #id do
		seed = (seed * 33 + string.byte(id, i)) % 2147483647
	end
	local vals: { number } = {}
	for i = 1, 6 do
		seed = (seed * 1103515245 + 12345) % 2147483648
		vals[i] = (seed / 2147483648) * 2 - 1
	end
	return CarryLayoutRules.JitterOffset(carryLevel, layer, vals[1], vals[2], vals[3], vals[4], vals[5], vals[6])
end

local function BruteLiftPose(from: CFrame, support: CFrame, base: CFrame, scale: Vector3, t: number): CFrame
	local fromPoint = from.Position
	local destination = support * base
	local flightFraction = 0.80
	if t >= flightFraction then
		local v = math.clamp((t - flightFraction) / (1 - flightFraction), 0, 1)
		local pulse = math.sin(v * math.pi)
		local dip = pulse * (1 - 0.35 * v) * (Physics.CarryStack.SettleDepth * scale.Y)
		local nod = CFrame.Angles(pulse * math.rad(10), 0, 0)
		return CFrame.new(destination.Position - Vector3.yAxis * dip) * destination.Rotation * nod
	end
	local u = math.clamp(t / flightFraction, 0, 1)
	local flat = fromPoint:Lerp(destination.Position, u)
	local peakY = math.max(fromPoint.Y, destination.Position.Y) + 3.2 * scale.Y
	local arcLift = math.max(0, peakY - 0.5 * (fromPoint.Y + destination.Position.Y))
	local y = fromPoint.Y + (destination.Position.Y - fromPoint.Y) * u + 4 * u * (1 - u) * arcLift
	local point = Vector3.new(flat.X, y, flat.Z)
	return CFrame.new(point) * from.Rotation:Lerp(destination.Rotation, SmoothStep(u))
end

local function BruteJointSettings(name: string): Physics.Joint
	local settings = Physics.Joints.Shoulder
	for key, candidate in Physics.Joints do
		if string.find(name, key, 1, true) then
			return candidate
		end
	end
	return settings
end

local function BruteOrientationResponsiveness(carryLevel: number, layer: number): number
	if carryLevel <= 1 then
		return Physics.CarryOrientationResponsiveness
	end
	return math.max(28, Physics.CarryOrientationResponsiveness - math.min(math.max(0, layer), 12) * 1.8)
end

local function SetBruteCarryDynamic(state: LocalBruteCarry, visual: Model, dynamic: boolean): ()
	if state.anchor then
		state.anchor:Destroy()
		state.anchor = nil
	end
	if state.resources then
		state.resources:Destroy()
		state.resources = nil
	end
	if state.proxy then
		state.proxy:Destroy()
		state.proxy = nil
	end
	local torsoInst = visual:FindFirstChild("UpperTorso") or visual.PrimaryPart
	local torso = if torsoInst and torsoInst:IsA("BasePart") then torsoInst else nil
	state.torso = torso
	state.dynamic = dynamic
	if not torso then
		return
	end
	local staleAnchor = torso:FindFirstChild("CarryAnchor")
	if staleAnchor then
		staleAnchor:Destroy()
	end

	for _, desc in visual:GetDescendants() do
		if desc:IsA("Motor6D") then
			local isRoot = desc.Name == "Root" or desc.Name == "RootJoint"
			desc.Enabled = dynamic and isRoot
		elseif desc:IsA("AnimationConstraint") then
			local isRoot = desc.Name == "Root" or desc.Name == "RootJoint"
			desc.Enabled = dynamic
			desc.IsKinematic = isRoot
			desc.MaxTorque = if dynamic and isRoot then 3000 else 0
			desc.MaxForce = 0
			desc.Transform = CFrame.identity
		elseif desc:IsA("BallSocketConstraint") then
			desc.Enabled = dynamic
			if dynamic then
				local settings = BruteJointSettings(desc.Name)
				desc.UpperAngle = settings.cone * Physics.CarrySwingScale
				desc.MaxFrictionTorque = settings.friction * Physics.CarryJointFrictionScale
			end
		elseif desc:IsA("BasePart") then
			desc.CanCollide = false
			desc.CanTouch = false
			desc.CanQuery = false
			desc.Anchored = not dynamic
			desc.Massless = if dynamic then desc ~= torso else true
			desc.AssemblyLinearVelocity = Vector3.zero
			desc.AssemblyAngularVelocity = Vector3.zero
		end
	end

	if not dynamic then
		return
	end

	local proxy = Instance.new("Part")
	proxy.Name = "BruteCarryProxy"
	proxy.Size = Vector3.new(0.2, 0.2, 0.2)
	proxy.Transparency = 1
	proxy.Anchored = true
	proxy.CanCollide = false
	proxy.CanTouch = false
	proxy.CanQuery = false
	proxy.CastShadow = false
	proxy.Massless = true
	proxy.CFrame = torso.CFrame
	proxy.Parent = visual
	state.proxy = proxy

	local target = Instance.new("Attachment")
	target.Name = "WhiteBodyShoulder"
	target.Parent = proxy

	local resources = Instance.new("Folder")
	resources.Name = "BruteCarryResources"
	resources.Parent = visual
	state.resources = resources

	local anchor = Instance.new("Attachment")
	anchor.Name = "CarryAnchor"
	anchor.Parent = torso
	state.anchor = anchor

	local align = Instance.new("AlignPosition")
	align.Attachment0 = anchor
	align.Attachment1 = target
	align.ApplyAtCenterOfMass = true
	align.ReactionForceEnabled = false
	align.RigidityEnabled = false
	align.MaxForce = math.max(torso.AssemblyMass, 1) * Physics.CarryForcePerMass
	align.MaxVelocity = Physics.CarryMaxVelocity
	align.Responsiveness = Physics.CarryResponsiveness
	align.Parent = resources

	local orientation = Instance.new("AlignOrientation")
	orientation.Attachment0 = anchor
	orientation.Attachment1 = target
	orientation.ReactionTorqueEnabled = false
	orientation.RigidityEnabled = false
	orientation.MaxTorque = math.max(torso.AssemblyMass, 1) * Physics.CarryTorquePerMass
	orientation.MaxAngularVelocity = Physics.CarryMaxAngularVelocity
	orientation.Responsiveness = BruteOrientationResponsiveness(state.effectiveLevel, state.carryLayer)
	orientation.Parent = resources
end

local function BeginBruteCarry(self: Manager, v: BodyView, item: Types.ItemView, capturedLiftFrom: CFrame?): ()
	local source = v.authorityModel
	local visual = v.visualModel
	if not visual then
		return
	end
	local carrierAttr = source:GetAttribute("BruteCarrier")
	local carrierId = if typeof(carrierAttr) == "string" then carrierAttr else "Brute1"
	local levelAttr = source:GetAttribute("BruteCarryLevel")
	local carryLevel = if typeof(levelAttr) == "number" then levelAttr else 1
	local layerAttr = source:GetAttribute("BruteCarryLayer")
	local carryLayer = if typeof(layerAttr) == "number" then layerAttr else 0
	local liftStartedAttr = source:GetAttribute("BruteLiftStarted")
	local now = workspace:GetServerTimeNow()
	local liftStarted = if typeof(liftStartedAttr) == "number" then liftStartedAttr else now
	local liftEnds = liftStarted + Physics.Presentation.Carry.LiftSeconds

	local support, scale, effectiveLevel = ResolveClientBruteSupport(self, carrierId, carryLevel)
	local jitter = DeterministicJitter(item.id, effectiveLevel, carryLayer)
	local baseOffset = CarryLayoutRules.SlotOffset(effectiveLevel, carryLayer, scale) * jitter

	local torsoInst = visual:FindFirstChild("UpperTorso") or visual.PrimaryPart
	local fallbackPose = if torsoInst and torsoInst:IsA("BasePart") then torsoInst.CFrame else visual:GetPivot()
	local liftFrom = capturedLiftFrom or fallbackPose

	local localPos = LocalRootPosition()
	local farLimit = Physics.Presentation.LOD.FarStuds
	local dynamic = true
	if localPos and support then
		dynamic = (localPos - support.Position).Magnitude <= farLimit
	end

	local state: LocalBruteCarry = {
		carrierId = carrierId,
		carryLevel = carryLevel,
		carryLayer = carryLayer,
		support = support,
		scale = scale,
		effectiveLevel = effectiveLevel,
		jitter = jitter,
		baseOffset = baseOffset,
		liftFrom = liftFrom,
		liftStarted = liftStarted,
		liftEnds = liftEnds,
		liftDone = now >= liftEnds,
		dropFrom = nil,
		dropStarted = nil,
		prevSupportPos = if support then support.Position else nil,
		prevSupportVel = Vector3.zero,
		sway = Vector2.zero,
		impactSway = nil,
		dynamic = dynamic,
		proxy = nil,
		resources = nil,
		anchor = nil,
		torso = nil,
	}
	v.bruteCarry = state
	SetBruteCarryDynamic(state, visual, dynamic)
	if support then
		local desired = support.CFrame * baseOffset
		if state.proxy then
			state.proxy.CFrame = if state.liftDone then desired else BruteLiftPose(liftFrom, support.CFrame, baseOffset, scale, math.clamp((now - liftStarted) / math.max(liftEnds - liftStarted, 1e-4), 0, 1))
		end
	end
end

local function StepBruteCarry(self: Manager, v: BodyView, now: number, dt: number): ()
	local state = v.bruteCarry
	local visual = v.visualModel
	local source = v.authorityModel
	if not state or not visual or visual.Parent ~= workspace or not source:IsDescendantOf(workspace) then
		return
	end

	local carrierAttr = source:GetAttribute("BruteCarrier")
	local carrierId = if typeof(carrierAttr) == "string" then carrierAttr else state.carrierId
	local levelAttr = source:GetAttribute("BruteCarryLevel")
	local carryLevel = if typeof(levelAttr) == "number" then levelAttr else state.carryLevel
	local layerAttr = source:GetAttribute("BruteCarryLayer")
	local carryLayer = if typeof(layerAttr) == "number" then layerAttr else state.carryLayer

	if carrierId ~= state.carrierId or carryLevel ~= state.carryLevel or carryLayer ~= state.carryLayer
		or not state.support or not state.support:IsDescendantOf(workspace)
	then
		local support, scale, effectiveLevel = ResolveClientBruteSupport(self, carrierId, carryLevel)
		local supportChanged = support ~= state.support
		state.carrierId = carrierId
		state.carryLevel = carryLevel
		state.carryLayer = carryLayer
		state.support = support
		state.scale = scale
		state.effectiveLevel = effectiveLevel
		state.jitter = DeterministicJitter(v.id, effectiveLevel, carryLayer)
		state.baseOffset = CarryLayoutRules.SlotOffset(effectiveLevel, carryLayer, scale) * state.jitter
		if supportChanged then
			state.prevSupportPos = if support then support.Position else nil
			state.prevSupportVel = Vector3.zero
		end
		if state.resources then
			for _, child in state.resources:GetChildren() do
				if child:IsA("AlignOrientation") then
					child.Responsiveness = BruteOrientationResponsiveness(effectiveLevel, carryLayer)
				end
			end
		end
	end

	local support = state.support
	if not support then
		return
	end

	local localPos = LocalRootPosition()
	if localPos then
		local dist = (localPos - support.Position).Magnitude
		local farLimit = Physics.Presentation.LOD.FarStuds
		local wantDynamic = if state.dynamic then dist <= farLimit + 4 else dist <= farLimit - 4
		if wantDynamic ~= state.dynamic then
			SetBruteCarryDynamic(state, visual, wantDynamic)
		end
	end

	local torso = state.torso
	local desiredWorld = support.CFrame * state.baseOffset
	local dropStarted = source:GetAttribute("BruteDropStarted")
	local dropEnds = source:GetAttribute("BruteDropEnds")
	local dropTarget = source:GetAttribute("BruteDropTarget")

	if typeof(dropStarted) == "number" and typeof(dropEnds) == "number" and typeof(dropTarget) == "Vector3" and dropEnds > dropStarted then
		if state.dropStarted ~= dropStarted then
			state.dropStarted = dropStarted
			state.dropFrom = if torso then torso.Position else desiredWorld.Position
		end
		local alpha = math.clamp((now - dropStarted) / (dropEnds - dropStarted), 0, 1)
		local startPos = state.dropFrom or desiredWorld.Position
		local pos = startPos:Lerp(dropTarget, alpha) + Vector3.yAxis * math.sin(alpha * math.pi) * 1.1
		desiredWorld = CFrame.new(pos) * CFrame.Angles(math.pi / 2, 0, 0)
	elseif not state.liftDone then
		local span = math.max(state.liftEnds - state.liftStarted, 1e-4)
		local progress = math.clamp((now - state.liftStarted) / span, 0, 1)
		if progress >= 1 then
			state.liftDone = true
			state.impactSway = Vector2.new(Physics.CarryImpactSwayRadians * 0.78, Physics.CarryImpactSwayRadians * 0.35)
			desiredWorld = support.CFrame * state.baseOffset
		else
			desiredWorld = BruteLiftPose(state.liftFrom, support.CFrame, state.baseOffset, state.scale, progress)
		end
	else
		local safeDt = math.clamp(dt, 1 / 240, 0.2)
		local curPos = support.Position
		local vel = if state.prevSupportPos then (curPos - state.prevSupportPos) / safeDt else Vector3.zero
		if vel.Magnitude > 80 then
			vel = vel.Unit * 80
		end
		local accel = support.CFrame:VectorToObjectSpace((vel - state.prevSupportVel) / safeDt)
		local stack = Physics.CarryStack
		local layerScale = math.min(1 + state.carryLayer * stack.SwayPerLayer, stack.SwayMaximumScale)
		local toolSwayScale = if state.effectiveLevel >= 2 then Physics.CarryToolSwayScale else 1
		local limit = Physics.CarrySwayRadians * layerScale * toolSwayScale
		local amount = Physics.CarrySwayAccelerationScale * layerScale * toolSwayScale
		local desiredSway = Vector2.new(math.clamp(accel.Z * amount, -limit, limit), math.clamp(-accel.X * amount, -limit, limit))
		local sway = state.sway:Lerp(desiredSway, 1 - math.exp(-Physics.CarrySwayResponse * safeDt))
		local impact = state.impactSway
		if impact then
			impact *= math.exp(-Physics.CarryImpactDecay * safeDt)
			if impact.Magnitude < 1e-3 then
				impact = nil
			end
			state.impactSway = impact
		end
		local totalSway = sway + (impact or Vector2.zero)
		desiredWorld = support.CFrame * state.baseOffset * CFrame.Angles(totalSway.X, 0, totalSway.Y)
		state.sway = sway
		state.prevSupportVel = vel
	end
	state.prevSupportPos = support.Position

	if state.dynamic and state.proxy then
		state.proxy.CFrame = desiredWorld
		if torso and (torso.Position - desiredWorld.Position).Magnitude > 10 then
			visual:PivotTo(desiredWorld * torso.CFrame:ToObjectSpace(visual:GetPivot()))
			for _, part in visual:GetDescendants() do
				if part:IsA("BasePart") and not part.Anchored then
					part.AssemblyLinearVelocity = Vector3.zero
					part.AssemblyAngularVelocity = Vector3.zero
				end
			end
		end
	elseif torso then
		visual:PivotTo(desiredWorld * torso.CFrame:ToObjectSpace(visual:GetPivot()))
	else
		visual:PivotTo(desiredWorld)
	end
	SyncFaceShell(visual)
end

local function ResolveCageFloorTopY(cageKind: "Pool" | "Chute", fallbackSlot: CFrame): number
	local district = workspace:FindFirstChild("NeonContractDistrict")
	if district then
		if cageKind == "Pool" then
			local pool = district:FindFirstChild("SoulHoldingPool")
			local floor = if pool then pool:FindFirstChild("PoolFloor") else nil
			if floor and floor:IsA("BasePart") then
				return floor.Position.Y + floor.Size.Y * 0.5
			end
		else
			local autoLine = district:FindFirstChild("AutomationLine")
			local landing = if autoLine then autoLine:FindFirstChild("FastChuteLanding") else nil
			local dropZone = if landing then landing:FindFirstChild("DropZone") else nil
			if dropZone and dropZone:IsA("BasePart") then
				return dropZone.Position.Y + dropZone.Size.Y * 0.5
			end
		end
	end
	return fallbackSlot.Position.Y - Physics.CageStack.CenterOffsetY
end

local function SetupLocalCageState(v: BodyView, item: Types.ItemView, now: number): ()
	local visual = assert(v.visualModel)
	local root = assert(visual.PrimaryPart)
	local cageState = item.cageState
	local toss = item.toss
	local poseSeed = if cageState then cageState.poseSeed elseif toss and toss.poseSeed then toss.poseSeed else 1
	local slotCFrame = if cageState then cageState.slotCFrame elseif toss then toss.target else root.CFrame
	local arriveAt = if cageState then cageState.arriveAt elseif toss and toss.arriveAt then toss.arriveAt else now
	local cageKind: "Pool" | "Chute" = if cageState then cageState.cage elseif item.location == "Chute" then "Chute" else "Pool"
	local floorTopY = if cageState and cageState.floorTopY then cageState.floorTopY else ResolveCageFloorTopY(cageKind, slotCFrame)
	local preservePose = cageState ~= nil and cageState.preservePose == true
	local overflowRecycle = (cageState ~= nil and cageState.overflowRecycle == true) or (toss ~= nil and toss.overflowRecycle == true)
	local spring = CageLimbSpring.Create(root, v.jointMap, poseSeed)

	local phase: "Flight" | "Drop" | "Rest" = "Rest"
	local flightFrom = if toss then toss.from else slotCFrame
	local flightStarted = if toss then toss.started else now
	local flightDuration = if toss then math.max(0.01, (toss.arriveAt or arriveAt) - toss.started) else 0
	local drop = if cageState then cageState.drop else nil
	local active = false
	if toss and toss.kinematic and now < arriveAt then
		preservePose = false
		phase = "Flight"
		active = true
		visual:PivotTo(flightFrom)
		CageLimbSpring.SnapToRest(spring, flightFrom, floorTopY, true)
	elseif drop and now < drop.started + drop.duration then
		preservePose = false
		phase = "Drop"
		active = true
		visual:PivotTo(drop.from)
		CageLimbSpring.SnapToRest(spring, drop.from, floorTopY, false)
	elseif preservePose then
		-- 手动投掷真实布娃娃落地冻结：直接保留由 Prepare 从权威模型复制过来的真实四肢 CFrame，零跳变
		if overflowRecycle then
			active = true
		end
	else
		if overflowRecycle then
			active = true
		end
		visual:PivotTo(slotCFrame)
		CageLimbSpring.SnapToRest(spring, slotCFrame, floorTopY, false)
	end
	SyncFaceShell(visual)
	v.cage = {
		cage = cageKind,
		spring = spring,
		slotCFrame = slotCFrame,
		floorTopY = floorTopY,
		preservePose = preservePose,
		poseSeed = poseSeed,
		arriveAt = arriveAt,
		active = active,
		phase = phase,
		flightFrom = flightFrom,
		flightStarted = flightStarted,
		flightDuration = flightDuration,
		chuteDropFrom = if toss then toss.chuteDropFrom else nil,
		segments = if toss then toss.segments else nil,
		dropFrom = if drop then drop.from else nil,
		dropStarted = if drop then drop.started else 0,
		dropDuration = if drop then drop.duration else 0,
		dropSeed = if drop then drop.seed else poseSeed,
		impactFired = not active,
		impactAt = if not active or preservePose or overflowRecycle then os.clock() else nil,
		overflowRecycle = overflowRecycle,
		recycleStarted = nil,
		lastTossStarted = if toss then toss.started else nil,
		lastDropStarted = if drop then drop.started else nil,
		prevVel = Vector3.zero,
	}
end

local function SyncLocalCageState(v: BodyView, item: Types.ItemView, now: number): ()
	local cage = v.cage
	if not cage then
		SetupLocalCageState(v, item, now)
		return
	end
	local cageState = item.cageState
	local toss = item.toss
	local hadOverflowRecycle = cage.overflowRecycle
	if cageState then
		cage.cage = cageState.cage
		cage.slotCFrame = cageState.slotCFrame
		cage.arriveAt = cageState.arriveAt
		cage.floorTopY = cageState.floorTopY or cage.floorTopY
		cage.overflowRecycle = cageState.overflowRecycle == true
		if cageState.preservePose == false then
			cage.preservePose = false
		end
	elseif toss then
		cage.slotCFrame = toss.target
		cage.arriveAt = toss.arriveAt or (toss.started + (toss.duration or 0))
		cage.overflowRecycle = toss.overflowRecycle == true
	end
	if cage.overflowRecycle and not hadOverflowRecycle and cage.phase == "Rest" then
		cage.impactAt = cage.impactAt or os.clock()
		cage.active = true
	end
	if toss and toss.kinematic and toss.started ~= cage.lastTossStarted then
		cage.lastTossStarted = toss.started
		cage.preservePose = false
		cage.phase = "Flight"
		cage.flightFrom = toss.from
		cage.flightStarted = toss.started
		cage.flightDuration = math.max(0.01, (toss.arriveAt or cage.arriveAt) - toss.started)
		cage.chuteDropFrom = toss.chuteDropFrom
		cage.segments = toss.segments
		cage.impactFired = false
		cage.impactAt = nil
		cage.active = true
	end
	local drop = if cageState then cageState.drop else nil
	if drop and drop.started ~= cage.lastDropStarted then
		cage.lastDropStarted = drop.started
		cage.preservePose = false
		cage.phase = "Drop"
		cage.dropFrom = drop.from
		cage.dropStarted = drop.started
		cage.dropDuration = math.max(0.05, drop.duration)
		cage.dropSeed = drop.seed
		cage.impactFired = false
		cage.impactAt = nil
		cage.active = true
	end
end

local function RippleNearbyCageBodies(self: Manager, originView: BodyView, nowClock: number): ()
	local originCage = originView.cage
	if not originCage then
		return
	end
	local cfg = Physics.CageSpring
	local originPos = originCage.slotCFrame.Position
	local maxDistSq = cfg.NeighborRippleRadius * cfg.NeighborRippleRadius
	local candidates: { { view: BodyView, distSq: number } } = {}
	for _, other in self.views do
		if other ~= originView and other.mode == "Cage" and other.cage and other.cage.cage == originCage.cage and other.cage.phase == "Rest" then
			local delta = other.cage.slotCFrame.Position - originPos
			local distSq = delta.X * delta.X + delta.Z * delta.Z
			if distSq <= maxDistSq and math.abs(delta.Y) <= 2.2 then
				table.insert(candidates, { view = other, distSq = distSq })
			end
		end
	end
	table.sort(candidates, function(a, b): boolean
		return a.distSq < b.distSq
	end)
	local count = math.min(#candidates, cfg.NeighborRippleMax)
	for i = 1, count do
		local neighbor = candidates[i].view
		local nCage = neighbor.cage :: LocalCageView
		if nCage.preservePose then
			continue
		end
		nCage.active = true
		nCage.impactAt = nowClock
		CageLimbSpring.InjectImpact(nCage.spring, cfg.NeighborRippleScale, nCage.poseSeed + math.floor(nowClock * 10), nowClock)
	end
end

local function StepLocalCage(self: Manager, v: BodyView, now: number, nowClock: number, dt: number, lod: number, budgetLeft: boolean): ()
	local cage = v.cage
	local visual = v.visualModel
	if not cage or not visual or not cage.active then
		return
	end
	if cage.preservePose then
		if cage.overflowRecycle then
			local delaySpan = math.max(0.15, Physics.CageStack.OverflowRecycleDelay)
			local startClock = cage.impactAt or nowClock
			cage.impactAt = startClock
			local fadeT = math.clamp((nowClock - startClock) / delaySpan, 0, 1)
			local sink = -Vector3.yAxis * (math.min(dt, 0.05) * (0.85 / delaySpan))
			for _, part in visual:GetDescendants() do
				if part:IsA("BasePart") then
					part.CFrame += sink
				end
			end
			for part, original in v.hidden do
				local copy = visual:FindFirstChild(part.Name, true)
				if copy and copy:IsA("BasePart") then
					SetPartVisibility(copy, original + (1 - original) * fadeT)
				end
			end
			if fadeT >= 1 then
				cage.active = false
			end
		else
			cage.active = false
		end
		return
	end
	local springCfg = Physics.CageSpring
	local rootCFrame = cage.slotCFrame
	local forceWake = false
	local inFlight = false

	if cage.phase == "Flight" then
		local duration = math.max(cage.flightDuration, 0.01)
		local elapsed = math.max(0, now - cage.flightStarted)
		local t = math.clamp(elapsed / duration, 0, 1)
		if t < 1 then
			forceWake = true
			inFlight = true
			if cage.segments and #cage.segments > 0 then
				local pos, vel, accel = ThrowArc.SampleSegments(cage.segments, elapsed, workspace.Gravity)
				local smooth = SmoothStep(t)
				local spin = CFrame.Angles(t * math.pi * 2.2, t * math.pi * 0.9, math.sin(t * math.pi) * 0.45)
				local rot = cage.flightFrom.Rotation:Lerp(cage.slotCFrame.Rotation, smooth) * spin
				rootCFrame = CFrame.new(pos) * rot
				local localAccel = rootCFrame:VectorToObjectSpace(accel)
				local localVel = rootCFrame:VectorToObjectSpace(vel)
				CageLimbSpring.ApplyFlightExcitation(cage.spring, localAccel, localVel, Vector3.new(6, 2, 0))
				cage.prevVel = vel
			elseif cage.chuteDropFrom then
				local pos, vel, stage = CageStackRules.SampleChuteTwoStagePosition(
					cage.flightFrom.Position,
					cage.chuteDropFrom,
					cage.slotCFrame.Position,
					elapsed,
					Physics.PoolTossSeconds,
					duration,
					Physics.PoolTossArcHeight,
					Physics.PoolDropSpeed,
					workspace.Gravity
				)
				local spin = CFrame.Angles(t * math.pi * 2, 0, math.sin(t * math.pi * 2) * 0.35)
				local rot = cage.flightFrom.Rotation:Lerp(cage.slotCFrame.Rotation, SmoothStep(t)) * spin
				rootCFrame = CFrame.new(pos) * rot
				local gravityScale = if stage == 1 then 0.65 else 0.85
				local spinRate = Vector3.new(if stage == 1 then 7.5 else 8.5, 0.8, 1.4)
				CageLimbSpring.ApplyFlightExcitation(cage.spring, Vector3.new(0, -workspace.Gravity * gravityScale, 0), rootCFrame:VectorToObjectSpace(vel), spinRate)
			else
				local fromPos = cage.flightFrom.Position
				local toPos = cage.slotCFrame.Position
				local pos = CageStackRules.SampleTossArc(fromPos, toPos, Physics.PoolTossArcHeight, t)
				local flatDelta = Vector3.new(toPos.X - fromPos.X, 0, toPos.Z - fromPos.Z)
				local tumblePitch = t * math.pi * 2
				local tumbleRoll = math.sin(t * math.pi * 2) * 0.35
				local spin = CFrame.Angles(tumblePitch, 0, tumbleRoll)
				local rot = cage.flightFrom.Rotation:Lerp(cage.slotCFrame.Rotation, SmoothStep(t)) * spin
				rootCFrame = CFrame.new(pos) * rot
				local approxVel = Vector3.new(flatDelta.X, (1 - 2 * t) * Physics.PoolTossArcHeight * 2.5, flatDelta.Z) / math.max(duration, 0.15)
				CageLimbSpring.ApplyFlightExcitation(cage.spring, Vector3.new(0, -workspace.Gravity * 0.75, 0), rootCFrame:VectorToObjectSpace(approxVel), Vector3.new(7.5, 0.8, 1.5))
			end
		else
			cage.phase = "Rest"
			cage.impactAt = nowClock
			if not cage.impactFired then
				cage.impactFired = true
				CageLimbSpring.InjectImpact(cage.spring, 1.0, cage.poseSeed, nowClock)
				RippleNearbyCageBodies(self, v, nowClock)
			end
		end
	elseif cage.phase == "Drop" and cage.dropFrom then
		local t = math.clamp((now - cage.dropStarted) / math.max(cage.dropDuration, 0.05), 0, 1)
		if t < 1 then
			forceWake = true
			local u = t * t
			rootCFrame = cage.dropFrom:Lerp(cage.slotCFrame, u)
			CageLimbSpring.ApplyFlightExcitation(cage.spring, Vector3.new(0, -Physics.CageStack.DropGravity * 0.5, 0), Vector3.new(0, -8 * t, 0), Vector3.zero)
		else
			cage.phase = "Rest"
			cage.impactAt = nowClock
			if not cage.impactFired then
				cage.impactFired = true
				CageLimbSpring.InjectImpact(cage.spring, 0.72, cage.dropSeed, nowClock)
				RippleNearbyCageBodies(self, v, nowClock)
			end
		end
	end

	if cage.phase == "Rest" and cage.impactAt then
		local bounceAge = nowClock - cage.impactAt
		if bounceAge >= 0 and bounceAge < springCfg.ImpactBounceSeconds then
			local bt = bounceAge / springCfg.ImpactBounceSeconds
			local dip = math.sin(bt * math.pi) * (1 - bt) * springCfg.ImpactBounceDepth
			rootCFrame = rootCFrame - Vector3.yAxis * dip
			forceWake = true
		end
		if cage.overflowRecycle then
			local delaySpan = math.max(0.15, Physics.CageStack.OverflowRecycleDelay)
			local fadeT = math.clamp(bounceAge / delaySpan, 0, 1)
			rootCFrame = rootCFrame - Vector3.yAxis * (fadeT * 0.85)
			for part, original in v.hidden do
				local copy = visual:FindFirstChild(part.Name, true)
				if copy and copy:IsA("BasePart") then
					SetPartVisibility(copy, original + (1 - original) * fadeT)
				end
			end
			if fadeT < 1 then
				forceWake = true
			end
		end
	end

	local stillAwake = false
	if budgetLeft then
		stillAwake = CageLimbSpring.Step(cage.spring, rootCFrame, dt, lod, nowClock, cage.floorTopY, inFlight, forceWake)
	else
		CageLimbSpring.SnapToRest(cage.spring, rootCFrame, cage.floorTopY, inFlight)
		stillAwake = forceWake
	end
	SyncFaceShell(visual)
	if not stillAwake and not forceWake then
		cage.active = false
	end
end

local function ManualMode(_self: Manager, _item: Types.ItemView, _source: Model, _view: BodyView?): boolean
	return false
end

local function StepManual(v: BodyView, item: Types.ItemView, now: number): boolean
	local state = v.manualToss
	if not state then return false end
	local keep, show = ManualThrow.Step(state, item, now)
	if keep then
		SyncFaceShell(state.model)
	end
	if keep and show ~= v.manualVisible then
		v.manualVisible = show
		local clone = state.model
		for part, original in v.hidden do
			SetPartVisibility(part, if show then 1 else original)
			local copy = clone:FindFirstChild(part.Name, true)
			if copy and copy:IsA("BasePart") then SetPartVisibility(copy, if show then original else 1) end
		end
	end
	return keep
end

function Manager.Bind(self: Manager, item: Types.ItemView, receivedPose: Types.BodyPose?)
	if self.destroyed then return end
	local id = item.id
	if item.kind ~= "Body" then
		if self.items[id] then self:Unbind(id) end
		return
	end
	local previous = self.items[id]
	if previous and previous.version > item.version then return end
	if previous and item.hits > previous.hits then
		local hitSeconds = ((GameConfig :: any).Npc.Face.HitSeconds :: number?) or 0.6
		self.hitFaceUntil[id] = workspace:GetServerTimeNow() + hitSeconds
	end
	self.items[id] = item
	local source = self:GetAuthorityModel(id)
	local v: BodyView? = self.views[id]
	if not source then
		self.rootMissingAt[id] = nil
		self.rootWarned[id] = nil
		if v then Release(self,v); self.onDisplay(id,source) end
		return
	end
	local mode = if ManualMode(self, item, source, v) then "ManualToss" else Mode(item, source, self.enabled)
	local carried = item.location == "Carried" or item.location == "BruteCarried"
	if v and v.handoff then
		local handoff = v.handoff
		local expected = handoff.version
		-- 物理属性与快照可能先后抵达，只接受本次拾取。
		local matching = if handoff.altar then item.location == "Altar" and item.version == expected
			elseif carried then item.version == expected
			else item.version == expected - 1 and item.version == v.appliedVersion
		if self.enabled and v.authorityModel == source and mode == "Authority" and matching
			and v.visualModel and v.visualModel.Parent == workspace then
			return
		end
		Release(self, v)
		v = nil
	elseif self.enabled and v and (v.mode == "Ground" or v.mode == "Cage") and v.authorityModel == source and mode == "Authority"
		and not item.toss and (carried or (item.version == v.appliedVersion and item.fall)) then
		local version = if carried then item.version else item.version + 1
		if BeginHandoff(v, version, Physics.CarryStack.HandoffSeconds, false) then return end
	end
	if mode ~= "Authority" and not HasPrimaryRoot(source) then
		local since = self.rootMissingAt[id]
		if not since then
			self.rootMissingAt[id] = os.clock()
		elseif not self.rootWarned[id] and os.clock() - since >= 2 then
			self.rootWarned[id] = true
			warn("[WhiteBody]", id, if v then v.bindGeneration else self.generation, "missing HumanoidRootPart primary root")
		end
		return
	end
	self.rootMissingAt[id] = nil
	self.rootWarned[id] = nil
	if v and v.authorityModel == source and v.mode == "Table" and mode == "Altar" and not v.dirty
		and (not v.diagnostic or os.clock() < v.retryAt) and v.visualModel and v.visualModel.Parent == workspace then
		if TransitionTableToAltar(self, v, item) then
			return
		end
	end
	local manual = v and v.manualToss
	local differentThrow = mode == "ManualToss" and item.location == "Thrown" and manual and item.toss
		and (manual.version ~= item.version or manual.toss.started ~= item.toss.started)
	if v and v.authorityModel == source and v.requested == mode and not v.dirty and not differentThrow
		and (not v.diagnostic or os.clock() < v.retryAt) and (not v.visualModel or v.visualModel.Parent == workspace) then
		v.appliedVersion = item.version
		if mode == "Altar" then
			SyncAltarToss(self, v, item)
		elseif mode == "Cage" then
			SyncLocalCageState(v, item, workspace:GetServerTimeNow())
		end
		return
	end
	if mode=="Ground" and item.fall and v and v.mode=="Street" and not v.dirty and v.authorityModel==source and v.visualModel and v.visualModel.Parent==workspace then
		BeginFall(self,v,item.fall,false)
		v.appliedVersion=item.version
		return
	end
	local boundAt=if previous or v then workspace:GetServerTimeNow() else self.retiredAt[id] or -math.huge
	local sameModelTransition=v and not v.dirty and v.authorityModel==source and v.requested~=mode
	local modelSince=if v and sameModelTransition then v.modelSince else boundAt
	local priorDiagnostic = v and v.diagnostic
	local capturedLiftFrom: CFrame? = nil
	if mode == "BruteCarried" and v and v.visualModel and v.visualModel.Parent == workspace then
		local prevTorso = v.visualModel:FindFirstChild("UpperTorso")
		capturedLiftFrom = if prevTorso and prevTorso:IsA("BasePart") then prevTorso.CFrame else v.visualModel:GetPivot()
	end
	if v then Release(self,v) end
	self.generation += 1
	local generation = self.generation
	local view: BodyView = {id=id, authorityModel=source, visualModel=nil, bindGeneration=generation, appliedVersion=item.version,
		offsets={}, modelSince=modelSince, boundAt=boundAt, impacts={}, mode="Authority", requested=mode, jointMap={}, sourceJoints={}, rootTarget=source.PrimaryPart,
		physicsMask={}, predictionTokens={}, cleanup={}, hidden={}, dirty=false, retryAt=0, diagnostic=nil}
	self.views[id] = view
	if mode ~= "Authority" then
		local ok, reason = pcall(function()
			Prepare(self,view,receivedPose)
			if mode=="Ground" and item.fall then
				BeginFall(self,view,item.fall,true)
			elseif mode == "Altar" then
				BeginAltarToss(self, view, item, false)
			elseif mode == "ClientCarry" then
				local rig = CarryMotion.Build(assert(view.visualModel),view.jointMap,generation)
				rig.visible = false
				view.carryRig = rig
			elseif mode == "BruteCarried" then
				BeginBruteCarry(self, view, item, capturedLiftFrom)
			elseif mode == "Cage" then
				SetupLocalCageState(view, item, workspace:GetServerTimeNow())
			elseif mode == "ManualToss" and item.toss then
				view.manualToss = ManualThrow.Begin(assert(view.visualModel), source, view.jointMap, view.sourceJoints, item.toss, item.version)
				view.manualVisible = true
				StepManual(view, item, workspace:GetServerTimeNow())
			end
		end)
		if not ok then
			Release(self,view)
			view.diagnostic = tostring(reason)
			view.retryAt = os.clock() + 2
			if priorDiagnostic ~= view.diagnostic then warn("[WhiteBody]", id, generation, view.diagnostic) end
			self.views[id] = view
		end
		local function OnStructure(node: Instance)
			local current = self.views[id]
			if not current or current.bindGeneration ~= generation then return end
			if node:IsA("BasePart") or node:IsA("Motor6D") or node:IsA("AnimationConstraint") or node:IsA("Attachment") then current.dirty = true end
		end
		table.insert(view.cleanup,source.DescendantAdded:Connect(OnStructure))
		table.insert(view.cleanup,source.DescendantRemoving:Connect(OnStructure))
		table.insert(view.cleanup,source:GetPropertyChangedSignal("PrimaryPart"):Connect(function()
			OnStructure(source.PrimaryPart or view.rootTarget or source)
		end))
	end
	self.onDisplay(id,self:GetPaintModel(id))
	if item.location == "Altar" and item.flyEnds then self:Fly(id, workspace:GetServerTimeNow()) end
end
function Manager.Fly(self: Manager, id: string, now: number): ()
	local item = self.items[id]
	local v = self.views[id]
	local visual = v and v.visualModel
	local landing = v and v.authorityModel:GetPivot()
	if not item or not v or not visual or not visual.Parent or not landing or not item.flyEnds then return end
	if now >= item.flyEnds then
		visual:PivotTo(landing)
		self.flyOrigin[id] = nil
		return
	end
	local origin = self.flyOrigin[id]
	if not origin then
		origin = CFrame.new(landing.Position + Vector3.new(0, GameConfig.Paint.Flip.FlyHeight, 0)) * landing.Rotation
		self.flyOrigin[id] = origin
	end
	local span = math.max(GameConfig.Paint.Flip.FlySeconds, 0.001)
	local alpha = math.clamp(1 - (item.flyEnds - now) / span, 0, 1)
	local smooth = alpha * alpha * (3 - 2 * alpha)
	local posed = origin:Lerp(landing, smooth)
	visual:PivotTo(CFrame.new(posed.Position + Vector3.yAxis * math.sin(smooth * math.pi) * GameConfig.Paint.Flip.FlyHeight) * posed.Rotation)
end
function Manager.UpdateState(self: Manager, items: {[string]: Types.ItemView}, tablePose: Types.BodyPose?)
	-- Release the departing table controller before attaching the next occupant, independent of map order.
	for id, v in self.views do
		local nextItem = items[id]
		if not nextItem then self:Unbind(id)
		else
			if nextItem.location == "Altar" and nextItem.flyEnds and workspace:GetServerTimeNow() < nextItem.flyEnds and not self.flyOrigin[id] and v.visualModel and v.visualModel.Parent then
				self.flyOrigin[id] = v.visualModel:GetPivot()
			end
			if v.mode == "Table" and (nextItem.location ~= "Table" or nextItem.model ~= v.authorityModel) then
				if self.enabled and nextItem.location == "Altar" and nextItem.model == v.authorityModel
					and not v.dirty and v.visualModel and v.visualModel.Parent == workspace then
					self.items[id] = nextItem
					TransitionTableToAltar(self, v, nextItem)
				else
					-- 同一 ItemId 的笔迹保留到新展示模型。
					Release(self,v)
					if not nextItem.model or not nextItem.model:IsDescendantOf(workspace) then self.onDisplay(id,nil) end
				end
			end
		end
	end
	for id in self.items do if not items[id] then self:Unbind(id) end end
	for _, item in items do self:Bind(item,tablePose) end
end
function Manager.TrackPrediction(self: Manager, id: string, sequence: number, prediction: HitRules.Prediction)
	local v = self.views[id]
	if v then
		v.predictionTokens[sequence] = prediction
	elseif prediction.targets == nil then
		prediction.resolved = true
	end
end
function Manager.SetEnabled(self: Manager, enabled: boolean)
	if self.destroyed or self.enabled == enabled then return end
	self.enabled = enabled
	if not enabled then table.clear(self.lastPositions); self.queries=0 end
	SyncAltarSlots(self)
	for _,item in self.items do self:Bind(item) end
end
function Manager.Restore(self: Manager)
	for _,v in self.views do
		if v.mode == "Street" and self.items[v.id].hits<GameConfig.Npc.Street.StunHits-1 then
			for name,joint in v.jointMap do
				if joint.applied then
					if Adapter.IsKinematic(v.sourceJoints[name]) then Adapter.Restore(joint) else joint.applied=nil end
				end
			end
		end
	end
end
local function Key(actor: number, sequence: number): string
	return tostring(actor).."/"..tostring(sequence)
end
function Manager.AcceptNotice(self: Manager, id: string, version: number, hits: number, started: number): boolean
	local v,item=self.views[id],self.items[id]
	if not v or not item or v.dirty or started<v.modelSince or version<v.appliedVersion or v.authorityModel~=item.model then return false end
	if hits>=GameConfig.Npc.Street.StunHits then return item.location=="Street" or item.location=="Ground" end
	return not v.finalVersion and Mode(item,v.authorityModel,true)=="Street"
end
function Manager.Hit(self: Manager, id: string, actor: number, sequence: number?, version: number, hits: number,
	direction: Vector3, position: Vector3, started: number, confirmed: boolean, replay: boolean)
	local v=self.views[id]
	if not v or v.mode~="Street" or not self.impactEnabled then return false end
	if not v.rootTarget or v.dirty or v.finalVersion or version<v.appliedVersion or started<v.boundAt then return true end
	if v.authorityModel:GetAttribute("PhysicsMode")=="Loose" then return true end
	local hitSeconds = ((GameConfig :: any).Npc.Face.HitSeconds :: number?) or 0.6
	self.hitFaceUntil[id] = workspace:GetServerTimeNow() + hitSeconds
	if confirmed and hits>=GameConfig.Npc.Street.StunHits then v.finalVersion=version end
	local key=if sequence then Key(actor,sequence) else "version/"..version
	Impact.Input(v.impacts,key,v.sourceJoints,v.rootTarget.CFrame,position,direction,hits,started,confirmed,replay,(Tuning.GetEffectiveConfig()))
	return true
end
function Manager.Reject(self: Manager, id: string?, actor: number, sequence: number)
	local v=if id then self.views[id] else nil
	if v then Impact.Reject(v.impacts,Key(actor,sequence)) end
end
function Manager.SetLayer(self: Manager, layer: string, enabled: boolean)
	if layer=="SoftContact" then
		if self.contactEnabled==enabled then return end
		self.contactEnabled=enabled
		if not enabled then
			table.clear(self.contacts); table.clear(self.lastPositions); self.queries=0
			for _,v in self.views do table.clear(v.offsets) end
		end
	elseif layer=="LocalRagdoll" then
		self.fallEnabled=enabled
		if not enabled then
			for _,v in self.views do
				if v.fall and v.fall.active then Fall.StopPhysics(v.fall,v.jointMap) end
			end
		end
	elseif layer=="ImpactReaction" then
		if self.impactEnabled==enabled then return end
		self.impactEnabled=enabled
		for id,v in self.views do table.clear(v.impacts); table.clear(v.offsets); self.hitView:Remove(id) end
	end
end
local function UpdateContact(self: Manager, dt: number)
	local cfg=Tuning.GetEffectiveConfig()
	local camera=workspace.CurrentCamera
	if not camera then return end
	local bodies: {Contact.Body}={}
	local actors: {Contact.Actor}={}
	local positions: {[BasePart]: Vector3}={}
	local function Actor(part: BasePart): Vector3
		local previous=self.lastPositions[part] or part.Position
		positions[part]=part.Position
		table.insert(actors,{part=part,previous=previous,radius=math.max(part.Size.X*0.48,part.Size.Z*0.5)})
		return previous
	end
	for _,player in Players:GetPlayers() do
		local character=player.Character
		local torso=character and (character:FindFirstChild("UpperTorso") or character:FindFirstChild("Torso"))
		if torso and torso:IsA("BasePart") then Actor(torso) end
	end
	for id,v in self.views do
		if v.mode~="Street" or not v.rootTarget or v.dirty then continue end
		local torso=v.sourceJoints.Waist.child
		if (torso.Position-camera.CFrame.Position).Magnitude>cfg.LOD.NearStuds then self.contacts[id]=nil; continue end
		table.insert(bodies,{id=id,torso=torso,root=v.rootTarget,previous=Actor(torso)})
	end
	self.queries=Contact.Update(bodies,actors,self.contacts,dt,cfg)
	self.lastPositions=positions
end
local function ArcPosition(from: Vector3, to: Vector3, alpha: number): Vector3
	local mid = (from + to) * 0.5 + Vector3.new(0, Physics.PoolTossArcHeight, 0)
	return from:Lerp(mid, alpha):Lerp(mid:Lerp(to, alpha), alpha)
end
local function IsSoftCageEnabled(container: Instance?): boolean
	return container ~= nil and container:GetAttribute("SoftCageEnabled") == true
end

local function JointSettings(name: string): Physics.Joint
	for key, candidate in Physics.Joints do
		if string.find(name, key, 1, true) then
			return candidate
		end
	end
	return Physics.Joints.Shoulder
end

local function ApplyLocalCageContainment(model: Model, started: number, cageKind: string?): ()
	if cageKind and model:GetAttribute("LocalCageKind") ~= cageKind then
		model:SetAttribute("LocalCageKind", cageKind)
	end
	if model:GetAttribute("LocalCagePreContained") == started then return end
	model:SetAttribute("LocalCagePreContained", started)
	local manual = Physics.ManualThrow
	local groundProps = PhysicalProperties.new(
		manual.GroundDensity,
		manual.GroundFriction,
		manual.GroundElasticity,
		manual.GroundFrictionWeight,
		manual.GroundElasticityWeight
	)
	local damping = Physics.Cage.EntryHorizontalDamping
	local maxHoriz = Physics.Cage.EntryMaxHorizontalSpeed
	local jointScale = manual.GroundJointFrictionScale
	for _, node in model:GetDescendants() do
		if node:IsA("BallSocketConstraint") then
			node.MaxFrictionTorque = JointSettings(node.Name).friction * jointScale
		elseif node:IsA("BasePart") then
			node.CollisionGroup = Physics.CageContainedGroup
			if node.Name ~= "HumanoidRootPart" then
				node.CustomPhysicalProperties = groundProps
			end
			if not node.Anchored then
				local v = node.AssemblyLinearVelocity
				local flat = Vector3.new(v.X, 0, v.Z) * damping
				if flat.Magnitude > maxHoriz then
					flat = flat.Unit * maxHoriz
				end
				node.AssemblyLinearVelocity = Vector3.new(flat.X, v.Y, flat.Z)
			end
		end
	end
end

local function TryLocalCagePreContain(model: Model, started: number): ()
	if model:GetAttribute("LocalCagePreContained") == started then return end
	local contained = model:GetAttribute("CageContained") :: string?
	if contained then
		ApplyLocalCageContainment(model, started, contained)
		return
	end
	local torso = model:FindFirstChild("UpperTorso")
	if not torso or not torso:IsA("BasePart") then return end
	local district = workspace:FindFirstChild("NeonContractDistrict")
	if not district then return end

	local entered: string? = nil
	local pool = district:FindFirstChild("SoulHoldingPool")
	local poolFloor = if pool then pool:FindFirstChild("PoolFloor") else nil
	local poolWalls = if pool then pool:FindFirstChild("AirWalls") else nil
	if poolFloor and poolFloor:IsA("BasePart") and IsSoftCageEnabled(poolWalls)
		and CageGeometry.Contains(poolFloor.CFrame, poolFloor.Size, torso.Position, Physics.Cage.PoolWallInset)
	then
		entered = "Pool"
	end
	if not entered then
		local autoLine = district:FindFirstChild("AutomationLine")
		local landing = if autoLine then autoLine:FindFirstChild("FastChuteLanding") else nil
		local dropZone = if landing then landing:FindFirstChild("DropZone") else nil
		local chuteWalls = if landing then landing:FindFirstChild("AirWalls") else nil
		if dropZone and dropZone:IsA("BasePart") and IsSoftCageEnabled(chuteWalls)
			and CageGeometry.Contains(dropZone.CFrame, dropZone.Size, torso.Position, Physics.Cage.ChuteWallInset)
		then
			entered = "Chute"
		end
	end
	if not entered then return end
	ApplyLocalCageContainment(model, started, entered)
end

local function DrivePoolToss(item: Types.ItemView, now: number): ()
	local toss = item.toss
	local player = Players.LocalPlayer
	local model = item.model
	if not toss or toss.kinematic or toss.kind == "Manual" or not player or toss.owner ~= player.UserId or not model or not model.Parent then return end
	local root = model.PrimaryPart
	if (root and root.Anchored) or model:GetAttribute("MotionState") == "ChutePile" then return end
	local duration = Physics.PoolTossSeconds
	local elapsed = now - toss.started
	if elapsed < duration then
		local alpha = if duration <= 0 then 1 else elapsed / duration
		local position = ArcPosition(toss.from.Position, toss.target.Position, alpha)
		local rotation = toss.from.Rotation:Lerp(toss.target.Rotation, alpha)
		for _, part in model:GetDescendants() do
			if part:IsA("BasePart") and not part.Anchored then
				part.AssemblyLinearVelocity = Vector3.zero
				part.AssemblyAngularVelocity = Vector3.zero
			end
		end
		model:PivotTo(CFrame.new(position) * rotation)
		return
	end
	if toss.kind == "Chute" then
		if model:GetAttribute("PoolTossLaunched") ~= toss.started then
			model:SetAttribute("PoolTossLaunched", toss.started)
			model:PivotTo(toss.target)
			local velocity = Vector3.new(0, -Physics.PoolDropSpeed, 0)
			local limit = Physics.PoolSpin * 0.6
			local spin = Vector3.new((math.random() * 2 - 1) * limit, (math.random() * 2 - 1) * limit, (math.random() * 2 - 1) * limit)
			local manual = Physics.ManualThrow
			local groundProps = PhysicalProperties.new(
				manual.GroundDensity,
				manual.GroundFriction,
				manual.GroundElasticity,
				manual.GroundFrictionWeight,
				manual.GroundElasticityWeight
			)
			for _, part in model:GetDescendants() do
				if part:IsA("BasePart") then
					local isOverlay = part.Name == "FaceShell" or part:GetAttribute("PrototypeMesh") == true
					if part.Name ~= "HumanoidRootPart" and not isOverlay then
						part.CanCollide = true
						part.CanTouch = true
						part.CustomPhysicalProperties = groundProps
					end
					if not part.Anchored then
						part.AssemblyLinearVelocity = velocity
						part.AssemblyAngularVelocity = spin
					end
				end
			end
		end
		TryLocalCagePreContain(model, toss.started)
		return
	end
	if model:GetAttribute("CageContained") then return end
	if model:GetAttribute("PoolTossLaunched") == toss.started then return end
	model:SetAttribute("PoolTossLaunched", toss.started)
	model:PivotTo(toss.target)
	local velocity = Vector3.new(0, -Physics.PoolDropSpeed, 0)
	local limit = Physics.PoolSpin * 0.6
	local spin = Vector3.new((math.random() * 2 - 1) * limit, (math.random() * 2 - 1) * limit, (math.random() * 2 - 1) * limit)
	for _, part in model:GetDescendants() do
		if part:IsA("BasePart") then
			local isOverlay = part.Name == "FaceShell" or part:GetAttribute("PrototypeMesh") == true
			if part.Name ~= "HumanoidRootPart" and not isOverlay then
				part.CanCollide = true
				part.CanTouch = true
			end
			if not part.Anchored then
				part.AssemblyLinearVelocity = velocity
				part.AssemblyAngularVelocity = spin
			end
		end
	end
	ApplyLocalCageContainment(model, toss.started, "Pool")
end

local function BindLocalBaffles(self: Manager): ()
	if self.baffleBound then return end
	local district = workspace:FindFirstChild("NeonContractDistrict")
	local autoLine = if district then district:FindFirstChild("AutomationLine") else nil
	local baffles = if autoLine then autoLine:FindFirstChild("ChuteThrowBaffles") else nil
	if not baffles then return end
	self.baffleBound = true
	for _, wall in baffles:GetChildren() do
		if not wall:IsA("BasePart") then continue end
		local conn = wall.Touched:Connect(function(other: BasePart): ()
			if self.destroyed or not wall.CanCollide or not other.CanCollide then return end
			local body = other:FindFirstAncestorOfClass("Model")
			local id = if body then body:GetAttribute("ItemId") :: string? else nil
			local item = if id then self.items[id] else nil
			if not item or item.kind ~= "Body" or item.model ~= body then return end
			if other.AssemblyLinearVelocity.Magnitude < Physics.Cage.ImpactMinSpeed then return end
			local nowClock = os.clock()
			local key = (id :: string) .. ":" .. wall.Name
			if nowClock < (self.baffleCooldowns[key] or 0) then return end
			local position = wall:GetClosestPointOnSurface(other.Position)
			local rootPos = LocalRootPosition()
			if not rootPos or (rootPos - position).Magnitude > Physics.Cage.ImpactRange then return end
			self.baffleCooldowns[key] = nowClock + Physics.Cage.ImpactCooldown
			CageImpactView.Play(wall, position)
		end)
		table.insert(self.baffleConnections, conn)
	end
end

type CageSpec = { floor: BasePart, inset: number, parent: Instance }

local function ActiveSoftCages(): { [string]: CageSpec }?
	local district = workspace:FindFirstChild("NeonContractDistrict")
	if not district then return nil end
	local result: { [string]: CageSpec } = {}
	local pool = district:FindFirstChild("SoulHoldingPool")
	local poolFloor = if pool then pool:FindFirstChild("PoolFloor") else nil
	local poolWalls = if pool then pool:FindFirstChild("AirWalls") else nil
	if poolFloor and poolFloor:IsA("BasePart") and poolWalls and IsSoftCageEnabled(poolWalls) then
		result.Pool = { floor = poolFloor, inset = Physics.Cage.PoolWallInset, parent = poolWalls }
	end
	local autoLine = district:FindFirstChild("AutomationLine")
	local landing = if autoLine then autoLine:FindFirstChild("FastChuteLanding") else nil
	local dropZone = if landing then landing:FindFirstChild("DropZone") else nil
	local chuteWalls = if landing then landing:FindFirstChild("AirWalls") else nil
	if dropZone and dropZone:IsA("BasePart") and chuteWalls and IsSoftCageEnabled(chuteWalls) then
		result.Chute = { floor = dropZone, inset = Physics.Cage.ChuteWallInset, parent = chuteWalls }
	end
	return if next(result) ~= nil then result else nil
end

local function StepSoftCages(self: Manager, dt: number): ()
	local cages = ActiveSoftCages()
	local localPlayer = Players.LocalPlayer
	local localUserId = if localPlayer then localPlayer.UserId else nil
	local rootPos = LocalRootPosition()
	local nowClock = os.clock()
	for id, item in self.items do
		local model = item.model
		if item.kind ~= "Body" or not model or not model:IsDescendantOf(workspace) then
			self.softCageState[id] = nil
			continue
		end
		if model:GetAttribute("PhysicsMode") == "CageSleep" or model:GetAttribute("PhysicsMode") == "CageStatic" then
			self.softCageState[id] = nil
			continue
		end
		if item.location ~= "Thrown" and item.toss == nil and model:GetAttribute("LocalCageKind") ~= nil then
			model:SetAttribute("LocalCageKind", nil)
		end
		if item.location ~= "Thrown" and item.location ~= "Pool" and item.location ~= "Chute" and item.location ~= "Ground" then
			self.softCageState[id] = nil
			continue
		end
		local cage = (model:GetAttribute("CageContained") :: string?)
			or (if item.location == "Thrown" or item.toss ~= nil then model:GetAttribute("LocalCageKind") :: string? else nil)
		local spec = if cage and cages then cages[cage] else nil
		if not spec then
			self.softCageState[id] = nil
			continue
		end
		local torso = model:FindFirstChild("UpperTorso") or model.PrimaryPart
		if not torso or not torso:IsA("BasePart") or torso.Anchored then
			self.softCageState[id] = nil
			continue
		end
		local state = self.softCageState[id]
		if not state then
			state = { prevPos = torso.Position, wallCooldowns = {} }
			self.softCageState[id] = state
		end
		local ownerAttr = model:GetAttribute("PhysicsOwnerUserId")
		local isOwner = localUserId ~= nil and (
			ownerAttr == localUserId
			or (item.toss ~= nil and item.toss.owner == localUserId)
		)
		if isOwner then
			local result = CageGeometry.ApplySoftBounceToModel(model, spec.floor.CFrame, spec.floor.Size, spec.inset)
			if result and result.hitWall and result.hitPosition and result.hitNormal then
				local wall = result.hitWall
				if nowClock >= (state.wallCooldowns[wall] or 0)
					and rootPos ~= nil
					and (rootPos - result.hitPosition).Magnitude <= Physics.Cage.ImpactRange
				then
					state.wallCooldowns[wall] = nowClock + Physics.Cage.ImpactCooldown
					CageImpactView.PlayAt(result.hitPosition, result.hitNormal, false, spec.parent)
				end
			end
		else
			local impact = CageGeometry.DetectSoftImpact(
				spec.floor.CFrame,
				spec.floor.Size,
				spec.inset,
				state.prevPos,
				torso.Position,
				torso.AssemblyLinearVelocity,
				dt
			)
			if impact and nowClock >= (state.wallCooldowns[impact.wall] or 0)
				and rootPos ~= nil
				and (rootPos - impact.position).Magnitude <= Physics.Cage.ImpactRange
			then
				state.wallCooldowns[impact.wall] = nowClock + Physics.Cage.ImpactCooldown
				CageImpactView.PlayAt(impact.position, impact.normal, false, spec.parent)
			end
		end
		state.prevPos = torso.Position
	end
end

local function DriveManualToss(self: Manager, item: Types.ItemView, now: number): ()
	local toss = item.toss
	local model = item.model
	if item.location ~= "Thrown" or not toss or toss.kinematic or toss.kind ~= "Manual" or not model or not model.Parent then
		if item.location ~= "Thrown" then
			local entry = self.manualImpacts[item.id]
			if entry and #entry.connections > 0 then
				for _, conn in entry.connections do conn:Disconnect() end
				table.clear(entry.connections)
			end
		end
		return
	end
	local ownerPlayer = Players:GetPlayerByUserId(toss.owner)
	local ownerCharacter = ownerPlayer and ownerPlayer.Character
	local existing = self.manualImpacts[item.id]
	if not existing or existing.started ~= toss.started then
		ReleaseManualImpact(self, item.id)
		local entry = {
			started = toss.started,
			lastPlayed = 0,
			played = false,
			connections = {} :: { RBXScriptConnection },
		}
		self.manualImpacts[item.id] = entry
		local manualCfg = Physics.ManualThrow
		for _, partName in { "UpperTorso", "LowerTorso", "Head" } do
			local part = model:FindFirstChild(partName)
			if part and part:IsA("BasePart") then
				local conn = part.Touched:Connect(function(other: BasePart): ()
					if not other.CanCollide or other:IsDescendantOf(model) then return end
					if other.CollisionGroup == Physics.CageWallGroup and not model:GetAttribute("CageContained") then return end
					if ownerCharacter and other:IsDescendantOf(ownerCharacter) then return end
					local speed = part.AssemblyLinearVelocity.Magnitude
					if speed < manualCfg.ImpactSoundMinSpeed then return end
					local current = os.clock()
					if current - entry.lastPlayed < manualCfg.ImpactSoundCooldownSeconds then return end
					entry.lastPlayed = current
					entry.played = true
					Sound.Play("BodyDrop", part.Position)
				end)
				table.insert(entry.connections, conn)
			end
		end
	end
	local player = Players.LocalPlayer
	if not player or toss.owner ~= player.UserId then return end
	local root = model.PrimaryPart
	if root and root.Anchored then return end
	if not model:GetAttribute("CageContained") and model:GetAttribute("ManualTossLaunched") ~= toss.started then
		model:SetAttribute("ManualTossLaunched", toss.started)
		if now - toss.started <= 0.35 then
			local velocity = toss.velocity
			local spin = toss.spin or Vector3.zero
			if velocity then
				for _, part in model:GetDescendants() do
					if part:IsA("BasePart") and not part.Anchored then
						part.AssemblyLinearVelocity = velocity
						part.AssemblyAngularVelocity = spin
					end
				end
			end
		end
	end
	TryLocalCagePreContain(model, toss.started)
end
function Manager.Step(self: Manager, now: number, seconds: number, painting: boolean?, hideCarry: boolean?)
	if self.destroyed then return end
	debug.profilebegin("WhiteBody.Step")
	self.step += 1
	local dt=seconds
	debug.profilebegin("WhiteBody.Bind")
	for id,at in self.retiredAt do if now-at>GameConfig.Combat.HitFeedback.PredictionLifetime then self.retiredAt[id]=nil end end
	SyncAltarSlots(self)
	for id,item in self.items do
		local v = self.views[id]
		if v and v.carryRig and item.carrySlot and v.appliedVersion==item.version and v.authorityModel==item.model
			and not v.dirty and v.visualModel and v.visualModel.Parent==workspace and item.model:IsDescendantOf(workspace) then continue end
		self:Bind(item)
	end
	debug.profileend()
	debug.profilebegin("WhiteBody.Bubble")
	Bubble.Step(self.bubbles,self.items,now)
	debug.profileend()
	debug.profilebegin("WhiteBody.Carry")
	local resolveBrute = self.resolveBrute
	if not resolveBrute then
		resolveBrute = function(id: string, level: number): BasePart?
			local support, _, effective = ResolveClientBruteSupport(self, id, level)
			return if effective == level then support else nil
		end
		self.resolveBrute = resolveBrute
	end
	for id,item in self.items do
		local view = self.views[id]
		if view and view.carryRig and item.carrySlot then
			local face = self.faceTransitions[id]
			CarryMotion.Collect(self.batch,view.carryRig,item,self.step,now,dt,assert(resolveBrute),if face then face.tremorOffset else nil)
		end
	end
	CarryMotion.Flush(self.batch,self.step,now,dt,Input.TouchEnabled,hideCarry==true,SetPartVisibility)
	debug.profileend()
	debug.profilebegin("WhiteBody.Contact")
	if self.enabled and self.contactEnabled then UpdateContact(self,dt) end
	debug.profileend()
	local cfg=Tuning.GetEffectiveConfig()
	local available=math.floor(if Input.TouchEnabled then cfg.Fall.MobileBodies else cfg.Fall.DesktopBodies)-(if painting or self.tableView.dynamic then 1 else 0)
	debug.profilebegin("WhiteBody.AppearanceAndToss")
	SyncAltarSlots(self)
	for _,item in self.items do
		DrivePoolToss(item, now)
		DriveManualToss(self, item, now)
		local face = self.faceTransitions[item.id]
		if item.carrySlot and face and not face.previousTexture and not face.tremorStartedAt then
			local untilTime = self.hitFaceUntil[item.id]
			if not untilTime or untilTime > now then continue end
			self.hitFaceUntil[item.id] = nil
		end
		UpdateItemFace(self, item, now)
	end
	debug.profileend()
	debug.profilebegin("WhiteBody.SoftCages")
	BindLocalBaffles(self)
	StepSoftCages(self, dt)
	debug.profileend()
	debug.profilebegin("WhiteBody.SelectCages")
	local cageBudget = if Input.TouchEnabled then Physics.CageSpring.MobileActiveBudget else Physics.CageSpring.DesktopActiveBudget
	local camPos = LocalRootPosition()
	local nowClock = os.clock()
	local activeCages: { { view: BodyView, distSq: number, priority: number } } = {}
	for _, item in self.items do
		local cv = self.views[item.id]
		if cv and cv.mode == "Cage" and cv.cage and cv.cage.active then
			local visualRoot = if cv.visualModel then cv.visualModel.PrimaryPart else nil
			local refPos = if visualRoot then visualRoot.Position else cv.cage.slotCFrame.Position
			local delta = if camPos then (refPos - camPos) else Vector3.zero
			local priority = if cv.cage.phase == "Rest" then 1 else 0
			table.insert(activeCages, { view = cv, distSq = delta:Dot(delta), priority = priority })
		end
	end
	if #activeCages > cageBudget then
		table.sort(activeCages, function(a, b): boolean
			if a.priority ~= b.priority then
				return a.priority < b.priority
			end
			return a.distSq < b.distSq
		end)
	end
	debug.profileend()
	debug.profilebegin("WhiteBody.LocalCages")
	for index, entry in activeCages do
		local cv = entry.view
		local dist = math.sqrt(entry.distSq)
		local lod = if dist <= Physics.CageSpring.NearLodStuds then 0 elseif dist <= Physics.CageSpring.FarLodStuds then 1 else 2
		StepLocalCage(self, cv, now, nowClock, dt, lod, index <= cageBudget)
	end
	debug.profileend()
	debug.profilebegin("WhiteBody.Pose")
	SyncAltarSlots(self)
	for _,item in self.items do
		local v = self.views[item.id]
		if not v then continue end
		local arrival = item.paintArrival
		if v.mode == "TableArrival" and v.visualModel and arrival then
			StepPaintArrival(v.visualModel, arrival, now)
			continue
		end
		if v.manualToss then
			if not StepManual(v, item, now) then
				Release(self, v)
				self:Bind(item)
			end
			continue
		end
		local handoff = v.handoff
		if handoff then
			if not StepHandoff(v, handoff, now) then
				Release(self, v)
				self:Bind(item)
			end
			continue
		end
		if v.mode == "Altar" and v.altarToss then
			if not v.altarToss.settled then
				StepAltarToss(self, v, now, dt)
			else
				StepAltarBoil(self, v, now, dt)
			end
			continue
		end
		if v.mode == "BruteCarried" and v.bruteCarry then
			StepBruteCarry(self, v, now, dt)
			continue
		end
		for sequence,prediction in v.predictionTokens do
			if now>prediction.expires then v.predictionTokens[sequence]=nil end
		end
		if v.fall then
			if v.fall.sleepPose then continue end
			if v.fall.active then
				local camera=workspace.CurrentCamera
				if available<=0 or not camera or math.min(
					(camera.CFrame.Position-v.fall.target.Position).Magnitude,
					(camera.CFrame.Position-v.fall.root.CFrame.Position).Magnitude
				)>cfg.Fall.NearStuds+4 then
					Fall.StopPhysics(v.fall,v.jointMap)
				else
					available-=1
				end
			end
			debug.profilebegin("WhiteBody.Fall")
			Fall.Step(v.fall,v.jointMap,dt)
			debug.profileend()
			continue
		end
		if v.mode ~= "Street" then continue end
		if v.authorityModel:GetAttribute("GroundPresentation")==true and (v.authorityModel:GetAttribute("PhysicsMode")~="Walking" or (v.rootTarget and v.rootTarget.CFrame.UpVector.Y<.5)) then continue end
		if item.hits>=GameConfig.Npc.Street.StunHits-1 then
			local history=v.history or {}
			Fall.Sample(v.jointMap,history)
			v.history,v.sampleDt=history,dt
		end
		local root = v.visualModel and v.visualModel.PrimaryPart
		if not root or not v.rootTarget then v.dirty = true; continue end
		root.CFrame = FollowStreetRoot(root.CFrame, v.rootTarget.CFrame, dt)
		ApplyTunnelPresentation(v, root.Position.X)
		local source = v.authorityModel
		local motionState = source:GetAttribute("MotionState")
		local hasStaggerAnim = typeof((GameConfig :: any).Assets.Animations.R15.HitStagger) == "string" and (GameConfig :: any).Assets.Animations.R15.HitStagger ~= ""
		local rotations: {[string]: Vector3}?=nil
		local shift=Vector3.zero
		if self.impactEnabled and next(v.impacts) then rotations,shift=Impact.Step(v.impacts,now+dt,cfg,motionState=="Hit",hasStaggerAnim) end
		if source:GetAttribute("BehaviorVariant")=="SurpriseRise" then rotations=nil shift=Vector3.zero end
		local legacy=if self.impactEnabled then nil else function(name: string) return self.hitView:Sample(v.id,name,now) end
		local lookStart = source:GetAttribute("StreetLookStarted")
		local glanceStart = source:GetAttribute("StreetGlanceStarted")
		local yaw = v.streetLookYaw or 0
		if motionState == "LookAround" and typeof(lookStart) == "number" then
			yaw = Mixer.StreetLookYaw(lookStart, now)
		elseif motionState == "Walking" and typeof(glanceStart) == "number" then
			local glanceDuration = (GameConfig :: any).Npc.Movement.TunnelExitGlanceDuration or 1.44
			local age = now - math.abs(glanceStart)
			if age >= 0 and age < glanceDuration then
				local envelope = math.sin(math.clamp(age / glanceDuration, 0, 1) * math.pi)
				yaw = Mixer.StreetLookYaw(glanceStart, now) * 0.55 * envelope
			else
				yaw *= math.exp(-16 * dt)
				if math.abs(yaw) < 0.001 then yaw = 0 end
			end
		else
			yaw *= math.exp(-16 * dt)
			if math.abs(yaw) < 0.001 then yaw = 0 end
		end
		local distance = if camPos then (root.Position-camPos).Magnitude else math.huge
		local direct = motionState == "Fleeing" and source:GetAttribute("ReactionKind") == "Direct"
		if not direct then v.glanceAt = nil end
		if distance <= 50 and motionState ~= "Hit" and not rotations then
			local key = tostring(source:GetAttribute("LookTargetId") or "")
			local other = self.items[key:sub(6)]
			local uid = tonumber(key:match("^Player:(%-?%d+)$"))
			local player = if uid then Players:GetPlayerByUserId(uid) else nil
			local target = if player then player.Character elseif other then other.model else nil
			local head = target and target:FindFirstChild("Head")
			local angle = 0
			if head and head:IsA("BasePart") then
				local point = root.CFrame:PointToObjectSpace(head.Position)
				angle = math.atan2(-point.X,-point.Z)
				yaw = math.clamp(angle,-math.rad(42),math.rad(42)) * (if distance <= 25 then 1 else 0.5)
			end
			if direct and distance <= 25 then
				local injury = GameConfig.Npc.Injury
				local start = v.glanceAt or now + injury.FleeGlanceIntervalMin
				local age = now-start
				v.glanceAt = if age > 0.55 then start + injury.FleeGlanceIntervalMin + math.random()*(injury.FleeGlanceIntervalMax-injury.FleeGlanceIntervalMin) else start
				yaw = math.sin(math.pi*math.clamp(age/0.55,0,1))*math.rad(if angle < 0 then -75 else 75)
			end
		else
			yaw = 0
		end
		local previous = v.streetLookYaw or 0
		yaw = previous + (yaw-previous)*(1-math.exp(-14*dt))
		if math.abs(yaw)<0.001 then yaw=0 end
		v.streetLookYaw = yaw
		local variant=source:GetAttribute("BehaviorVariant")
		local start=source:GetAttribute("BehaviorStartedAt")
		local seatedOverlay = variant == "BenchChat" or variant == "BenchDozeWake" or variant == "VendingTap"
		local fallback=if distance<=80 and typeof(variant)=="string" and variant~="" and (not source:GetAttribute("HasStreetTrack") or seatedOverlay) then variant else nil
		local gaitAttr = if distance <= 80 and motionState == "Walking" then source:GetAttribute("GaitKey") else nil
		local exprAttr = if distance <= 80 and motionState == "Walking" then source:GetAttribute("Expressiveness") else nil
		local postureAttr = if distance <= 80 and motionState ~= "Hit" and motionState ~= "Fleeing" then source:GetAttribute("MemoryPosture") else nil
		local gaitKey = if typeof(gaitAttr) == "string" and gaitAttr ~= "" then gaitAttr else nil
		local exprKey = if typeof(exprAttr) == "string" and exprAttr ~= "" then exprAttr else nil
		local memoryPosture = if typeof(postureAttr) == "string" and postureAttr ~= "" and postureAttr ~= "None" then postureAttr else nil
		Mixer.Commit(v.jointMap,v.sourceJoints,v.physicsMask,root.CFrame,self.contacts[v.id],rotations,shift,legacy,self.step,v.offsets,dt,cfg.Limits.AngularSpeed,yaw, distance <= 80 and motionState=="Fleeing" and source:GetAttribute("InjuryTier")=="Limping" and not source:GetAttribute("LimpTrackActive"),fallback,if typeof(start)=="number" then now-start else 0,gaitKey,exprKey,now,memoryPosture)
	end
	debug.profileend()
	debug.profileend()
end
function Manager.SyncPaintBatch(self: Manager, slotSpecs: { [number]: BodyPlacementMarkers.SlotSpec }?): ()
	local center = self.tableView.model
	if not center then return end
	local primarySpec = if slotSpecs then slotSpecs[1] else nil
	for id, item in self.items do
		local slot = item.paintSlot
		local view = self.views[id]
		local model = if view and view.mode == "Table" then view.visualModel else nil
		if not slot or not model then continue end
		local spec = if slotSpecs then slotSpecs[slot] else nil
		if spec and spec.bodyPose then
			local _, effectivePose = BodyPlacementMarkers.ResolveForModel(model, spec)
			local slotGeo = Rotation.Create(model, effectivePose or spec.bodyPose)
			BodyPlacementMarkers.ApplyToModel(model, spec, self.tableView.orientation, slotGeo, self.tableView.flipLift)
		elseif spec and primarySpec then
			for _, part in model:GetChildren() do
				if not part:IsA("BasePart") then continue end
				local source = center:FindFirstChild(part.Name)
				if source and source:IsA("BasePart") then
					part.CFrame = BodyPlacementMarkers.TransformBatchPart(source.CFrame, primarySpec.pose, spec.pose)
				end
			end
		else
			local offset = Rotation.BatchOffset(slot)
			for _, part in model:GetChildren() do
				if not part:IsA("BasePart") then continue end
				local source = center:FindFirstChild(part.Name)
				if source and source:IsA("BasePart") then
					part.CFrame = source.CFrame + offset
				end
			end
		end
		local faceState = self.faceTransitions[id]
		SyncFaceShell(model, if faceState then faceState.tremorOffset else nil)
	end
end

function Manager.GetDebugStats(self: Manager)
	local views = {}
	local connections = 0
	for _,connection in self.phases do if connection.Connected then connections += 1 end end
	for id,v in self.views do
		local joints = {}
		local map = v.jointMap
		local visual = v.visualModel
		local tableController = visual ~= nil and self.tableView.model == visual
		local streetController = visual ~= nil and (v.mode == "Street" or v.mode=="Ground")
		local altarController = visual ~= nil and v.mode == "Altar"
		local cageController = visual ~= nil and v.mode == "Cage"
		local authorityController = not visual and v.authorityModel:IsDescendantOf(workspace)
		if authorityController and not v.diagnostic then
			-- Bypass has no retained rig/connection cache. Inspect it only for an explicit diagnostics request.
			local ok, authorityMap = pcall(Adapter.Map,v.authorityModel)
			if ok then map=authorityMap end
		end
		for name,joint in map do
			local owner = v.mode
			local submissions = if joint.step == self.step then joint.submissions else 0
			if tableController then
				owner=if self.tableView.dynamic and name ~= "Root" then "Physics" else "Table"
			elseif altarController then
				owner="Altar"
			elseif cageController then
				owner="Cage"
			elseif authorityController then
				local drive=joint.drive
				if not Adapter.IsKinematic(joint) then owner="AuthorityPhysics"
				elseif drive:IsA("Motor6D") and self.hitView.offsets[drive] then owner="LegacyHit"; submissions=1
				else owner="AuthorityAnimation" end
			elseif v.physicsMask[name] then owner="Physics" end
			joints[name] = {owner=owner, submissions=submissions}
		end
		local controllers=(if streetController or v.carryRig or v.handoff or v.manualToss or cageController then 1 else 0)+(if tableController then 1 else 0)+(if altarController then 1 else 0)+(if authorityController then 1 else 0)
		local contact=self.contacts[id]
		local touches,springs,pulses,predictions={},{},{},{}
		for sequence,p in v.predictionTokens do predictions[sequence]={due=p.due,played=p.played,resolved=p.resolved} end
		if contact then
			for part,touch in contact.touches do table.insert(touches,{part=part.Name,actor=if part.Parent then part.Parent.Name else nil,normal=touch.normal,speed=touch.speed,strength=touch.strength,phase=touch.phase}) end
			for name,spring in contact.springs do springs[name]={position=spring.Position,velocity=spring.Velocity} end
		end
		for key,pulse in v.impacts do pulses[key]={point=pulse.point,started=pulse.started,age=pulse.age,confirmed=pulse.confirmed,rejected=pulse.rejected,
			gain=pulse.gain,fade=pulse.fade,releasing=pulse.releasing,releaseAge=pulse.releaseAge} end
		views[id] = {contact=if contact then contact.phase else "Exit",touches=touches,springs=springs,pulses=pulses,predictions=predictions,controllers=controllers, mode=v.mode, physicsMode=v.authorityModel:GetAttribute("PhysicsMode"), generation=v.bindGeneration,
			weights={contact=if contact then 1 else 0,impact=if next(v.impacts) then 1 else 0,base=1},
			fallActive=v.fall and v.fall.active, asleep=v.fall and v.fall.sleepPose~=nil, sockets=v.fall and #v.fall.sockets,
			version=v.appliedVersion, joints=joints, connections=#v.cleanup, diagnostic=v.diagnostic}
	end
	local _,revision=Tuning.GetEffectiveConfig()
	return {carry=table.clone(self.batch.stats),queries=self.queries,revision=revision,contactEnabled=self.contactEnabled,impactEnabled=self.impactEnabled,pureModel=self.pureModel,
		views=views, runServiceConnections=connections, step=self.step}
end
-- Studio 插件与游戏使用独立 require 缓存，以客户端本地函数访问实际运行实例。
function Manager.OpenStudioDebug(self: Manager)
	if not RunService:IsStudio() or not RunService:IsClient() or self.debugEndpoint then return end
	local endpoint = Instance.new("BindableFunction")
	endpoint.Name = "StudioDebug"
	endpoint.OnInvoke = function(command: string, value: unknown, revision: number?)
		if (command=="SoftContact" or command=="ImpactReaction" or command=="LocalRagdoll") and typeof(value)=="boolean" then self:SetLayer(command,value); return true end
		if command=="PureModel" and typeof(value)=="boolean" then self.pureModel=value; self.hitView:ResetCamera(); return true end
		if command == "Stats" then return self:GetDebugStats() end
		if command == "SetEnabled" and typeof(value) == "boolean" then self:SetEnabled(value); return true end
		if command == "ApplyOverrides" and revision then return Tuning.ApplyOverrides(value,revision) end
		if command == "GetEffectiveConfig" then return Tuning.GetEffectiveConfig() end
		if command == "Reset" then Tuning.Reset(); return true end
		return false
	end
	self.debugEndpoint = endpoint
	endpoint.Parent = script
end
function Manager.Destroy(self: Manager)
	if self.destroyed then return end
	self.destroyed = true
	self.resolveBrute = nil
	self.batch = CarryMotion.new()
	table.clear(self.lastPositions)
	table.clear(self.softCageState)
	table.clear(self.baffleCooldowns)
	Bubble.Destroy(self.bubbles)
	table.clear(self.hitFaceUntil)
	table.clear(self.faceTransitions)
	table.clear(self.altarSlots)
	table.clear(self.altarVisualStates)
	for _, conn in self.baffleConnections do conn:Disconnect() end
	table.clear(self.baffleConnections)
	for id in self.items do self:Unbind(id) end
	for id in table.clone(self.manualImpacts) do ReleaseManualImpact(self, id) end
	table.clear(self.retiredAt)
	self.hitView.managed = nil
	for _,connection in self.phases do connection:Disconnect() end
	table.clear(self.phases)
	if self.debugEndpoint then self.debugEndpoint:Destroy(); self.debugEndpoint=nil end
end
return Manager
