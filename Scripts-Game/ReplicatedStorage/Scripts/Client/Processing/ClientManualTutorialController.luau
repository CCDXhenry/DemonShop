-- 客户端纯驱动新手引导控制器：管理画符优先引导与击晕拾取必做补做、Tween 流光顶部大字引导、横躺贴地双层流光路线与目标脚下霓虹光环
--!strict
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local TweenService = game:GetService("TweenService")

local Shared = ReplicatedStorage:WaitForChild("Scripts"):WaitForChild("Shared")
local AutomationRules = require(Shared:WaitForChild("AutomationRules"))
local Config = require(Shared:WaitForChild("GameConfig"))
local GameData = require(Shared:WaitForChild("GameData"))
local GameTexts = require(Shared:WaitForChild("GameTexts"))
local Hints = require(Shared:WaitForChild("Hints"))
local Lifecycle = require(Shared:WaitForChild("LifecycleTool"))
local ManualTutorialRules = require(Shared:WaitForChild("ManualTutorialRules"))
local ModelTemplates = require(Shared:WaitForChild("ModelTemplates"))
local PersonalUpgradeRules = require(Shared:WaitForChild("PersonalUpgradeRules"))
local Types = require(Shared:WaitForChild("GameTypes"))

local UIManager = require(script.Parent.Parent.UIManager)
local GameScreenGuiManager = require(script.Parent.Parent.UIManager.GameScreenGuiManager)
local ScreenDirectionIndicator = require(script.Parent.Parent.ScreenDirectionIndicator)
local PersonalShop = require(script.Parent.Parent.Shops.PersonalShop)

local player = Players.LocalPlayer

local PATH_HEIGHT_OFFSET = 0.22
local FLOOR_RING_OFFSET = 0.06
local GUIDE_DEFAULT_Y = 204
local IDLE_PULSE_INTERVAL = 2.4
local SWEEP_SPEED = 0.75
local RING_SPIN_SPEED = 1.1
local PULSE_RING_SPEED = 0.85
local RING_MIN_SIZE = 4.6
local RING_MAX_SIZE = 7.0

local FLOOR_SPLIT_Y = 12.0
local STAIR_LOW_Y = 3.0
local STAIR_HIGH_Y = 17.0
local STAIR_OUTSIDE_Z = -33.0
local DEFAULT_STAIR_BOTTOM = Vector3.new(-74.0, 0.4, 11.5)
local DEFAULT_STAIR_TOP = Vector3.new(-74.3, 20.3, -31.5)
local DEFAULT_STAIR_OUTSIDE = Vector3.new(-74.3, 20.3, -45.5)

local LOCK_MAX_RANGE = 65.0
local NPC_SWITCH_HYSTERESIS = 7.0
local BODY_SWITCH_HYSTERESIS = 6.0
local SHOP_SWITCH_HYSTERESIS = 6.0
local UNLOCK_PAD_SWITCH_HYSTERESIS = 6.0
local SHOP_SCAN_INTERVAL = 1.0
local FADE_MIN_DISTANCE = 1.2
local FADE_MAX_DISTANCE = 4.2

local STATION_OFFSETS: { [string]: Vector3 } = {
	Table = Vector3.new(0, 0, -2.8),
	Shelf = Vector3.new(0, 0, -2.4),
}

type PathNode = {
	part: Part,
	att: Attachment,
	baseBeam: Beam,
	arrowBeam: Beam,
	baseTransparency: NumberSequence,
	arrowTransparency: NumberSequence,
}

type TargetRingInstance = {
	model: Model,
	ringBase: BasePart,
	mainDecal: Decal?,
	pulseRing: BasePart?,
	pulseDecal: Decal?,
	sparkEmitter: ParticleEmitter?,
}

type StairWaypoints = {
	bottom: Vector3,
	top: Vector3,
	outside: Vector3,
}

export type StepInput = {
	positions: { [string]: Vector3 },
	personalShopPositions: { Vector3 }?,
	items: { [string]: Types.ItemView },
	snapshot: Types.Snapshot?,
	carried: { Types.ItemView },
	potions: Hints.Potions,
	isPainting: boolean,
	guiEnabled: boolean?,
	dawnBannerBlocking: boolean?,
}

export type Controller = typeof(setmetatable(
	{} :: {
		ui: GameScreenGuiManager.Manager,
		scope: Lifecycle.Lifecycle,
		currentStep: number,
		progressFlags: ManualTutorialRules.ProgressFlags,
		personalLevels: PersonalUpgradeRules.Levels,
		ownTableBodyId: string?,
		knownBodyLocations: { [string]: string },
		prevCarriedBodyIds: { [string]: boolean },
		lastPotionCount: number,
		lastPoolCount: number,
		lastDebugAttrCompleted: boolean?,
		lockedStreetNpcId: string?,
		lockedStunnedBodyId: string?,
		lockedPoolBodyId: string?,
		lockedShopPos: Vector3?,
		lockedUnlockPadPos: Vector3?,
		lockedUnlockPadFacilityId: number?,
		cachedShopPositions: { Vector3 },
		nextShopScanAt: number,
		stairCache: StairWaypoints?,
		visualFolder: Folder?,
		pathNodes: { PathNode },
		targetRing: TargetRingInstance?,
		directionIndicator: ScreenDirectionIndicator.Controller,
		lastStep: number,
		lastTextId: GameTexts.TextId?,
		activeTargetKind: ManualTutorialRules.TargetKind?,
		wasGuideVisible: boolean,
		guideHidden: boolean,
		guideFullyCleared: boolean,
		weaponEquipGuideActive: boolean,
		weaponEquipGuideTriggered: boolean,
		hasCompletedWeaponEquipGuide: boolean,
		floorRaycastParams: RaycastParams?,
		nextRaycastParamsAt: number,
		nextIdlePulseAt: number,
		activeTweens: { Tween },
		sweepPhase: number,
		destroyed: boolean,
	},
	{} :: { __index: any }
))

local ClientManualTutorialController = {}
ClientManualTutorialController.__index = ClientManualTutorialController

local function CancelActiveTweens(self: Controller): ()
	for _, tween in self.activeTweens do
		tween:Cancel()
	end
	table.clear(self.activeTweens)
end

local function TrackTween(self: Controller, tween: Tween): ()
	table.insert(self.activeTweens, tween)
	tween.Completed:Connect(function(): ()
		local idx = table.find(self.activeTweens, tween)
		if idx then
			table.remove(self.activeTweens, idx)
		end
	end)
end

local function PlayPopTween(self: Controller, guideScale: UIScale): ()
	CancelActiveTweens(self)
	guideScale.Scale = 0.78
	local popTween = TweenService:Create(
		guideScale,
		TweenInfo.new(0.34, Enum.EasingStyle.Back, Enum.EasingDirection.Out),
		{ Scale = 1.0 }
	)
	TrackTween(self, popTween)
	popTween:Play()
end

local function PlayIdleHeartbeatTween(self: Controller, guideScale: UIScale): ()
	if #self.activeTweens > 0 then
		return
	end
	local upTween = TweenService:Create(
		guideScale,
		TweenInfo.new(0.16, Enum.EasingStyle.Quad, Enum.EasingDirection.Out),
		{ Scale = 1.08 }
	)
	TrackTween(self, upTween)
	upTween.Completed:Connect(function(state: Enum.PlaybackState): ()
		if self.destroyed or state ~= Enum.PlaybackState.Completed or not self.wasGuideVisible then
			return
		end
		local downTween = TweenService:Create(
			guideScale,
			TweenInfo.new(0.24, Enum.EasingStyle.Quad, Enum.EasingDirection.InOut),
			{ Scale = 1.0 }
		)
		TrackTween(self, downTween)
		downTween:Play()
	end)
	upTween:Play()
end

local function GetVfxRoot(): Folder?
	local effect = ModelTemplates.FindEffectInstance("TutorialGuideVfx")
	if effect and effect:IsA("Folder") then
		return effect
	end
	local effectsFolder = ReplicatedStorage:FindFirstChild("Models")
	local sub = if effectsFolder then effectsFolder:FindFirstChild("Effects") else nil
	local vfx = if sub then sub:FindFirstChild("TutorialGuideVfx") else nil
	return if vfx and vfx:IsA("Folder") then vfx else nil
end

local function GetStairWaypoints(self: Controller): StairWaypoints
	if self.stairCache then
		return self.stairCache
	end
	local bottom = DEFAULT_STAIR_BOTTOM
	local top = DEFAULT_STAIR_TOP
	local outside = DEFAULT_STAIR_OUTSIDE

	local district = workspace:FindFirstChild("NeonContractDistrict")
	local markers = if district then district:FindFirstChild("HorrorMarkers") else nil
	local nav = if markers then markers:FindFirstChild("Navigation") else nil
	if nav then
		local botPart = nav:FindFirstChild("StairBridgeBottom")
		if botPart and botPart:IsA("BasePart") then
			bottom = botPart.Position
		end
		local topPart = nav:FindFirstChild("StairBridgeTop")
		if topPart and topPart:IsA("BasePart") then
			top = topPart.Position
		end
		local outPart = nav:FindFirstChild("StairBridgeOutside")
		if outPart and outPart:IsA("BasePart") then
			outside = outPart.Position
		end
	end

	local cache: StairWaypoints = {
		bottom = bottom + Vector3.new(0, PATH_HEIGHT_OFFSET, 0),
		top = top + Vector3.new(0, PATH_HEIGHT_OFFSET, 0),
		outside = outside + Vector3.new(0, PATH_HEIGHT_OFFSET, 0),
	}
	self.stairCache = cache
	return cache
end

local function EnsureVisualFolder(self: Controller): Folder
	if self.visualFolder and self.visualFolder.Parent then
		return self.visualFolder
	end
	local existing = workspace:FindFirstChild("LocalManualTutorialVisuals")
	if existing and existing:IsA("Folder") then
		existing:Destroy()
	end
	local folder = Instance.new("Folder")
	folder.Name = "LocalManualTutorialVisuals"
	folder.Parent = workspace
	self.visualFolder = folder
	return folder
end

local function EnsureTargetRing(self: Controller): TargetRingInstance?
	if self.targetRing and self.targetRing.model.Parent then
		return self.targetRing
	end
	local vfxRoot = GetVfxRoot()
	local template = if vfxRoot then vfxRoot:FindFirstChild("TargetRingTemplate") else nil
	if not template or not template:IsA("Model") then
		return nil
	end
	local folder = EnsureVisualFolder(self)
	local clone = template:Clone()
	clone.Name = "ActiveTutorialTargetRing"
	for _, desc in clone:GetDescendants() do
		if desc:IsA("BasePart") then
			desc.Anchored = true
			desc.CanCollide = false
			desc.CanQuery = false
			desc.CanTouch = false
			desc.CastShadow = false
		end
	end
	clone.Parent = folder
	local ringBase = clone.PrimaryPart or clone:FindFirstChild("RingBase")
	if not ringBase or not ringBase:IsA("BasePart") then
		clone:Destroy()
		return nil
	end
	local mainDecal = ringBase:FindFirstChild("MainRingDecal")
	local pulseRing = clone:FindFirstChild("PulseRing")
	local pulseDecal = if pulseRing then pulseRing:FindFirstChild("PulseRingDecal") else nil
	local spark = ringBase:FindFirstChild("SparkEmitter")
	local entry: TargetRingInstance = {
		model = clone,
		ringBase = ringBase,
		mainDecal = if mainDecal and mainDecal:IsA("Decal") then mainDecal else nil,
		pulseRing = if pulseRing and pulseRing:IsA("BasePart") then pulseRing else nil,
		pulseDecal = if pulseDecal and pulseDecal:IsA("Decal") then pulseDecal else nil,
		sparkEmitter = if spark and spark:IsA("ParticleEmitter") then spark else nil,
	}
	self.targetRing = entry
	return entry
end

local function EnsurePathNode(self: Controller, index: number): PathNode?
	local existing = self.pathNodes[index]
	if existing and existing.part.Parent then
		return existing
	end
	local vfxRoot = GetVfxRoot()
	local beamTpl = if vfxRoot then vfxRoot:FindFirstChild("PathBeamTemplate") else nil
	local baseTpl = if beamTpl then beamTpl:FindFirstChild("BaseGlowBeam") else nil
	local arrowTpl = if beamTpl then beamTpl:FindFirstChild("ArrowFlowBeam") else nil
	if not baseTpl or not baseTpl:IsA("Beam") or not arrowTpl or not arrowTpl:IsA("Beam") then
		return nil
	end
	local folder = EnsureVisualFolder(self)
	local part = Instance.new("Part")
	part.Name = "TutorialPathNode_" .. tostring(index)
	part.Size = Vector3.new(0.2, 0.2, 0.2)
	part.Anchored = true
	part.CanCollide = false
	part.CanQuery = false
	part.CanTouch = false
	part.CastShadow = false
	part.Transparency = 1
	part.Parent = folder

	local att = Instance.new("Attachment")
	att.Name = "BeamAttachment"
	att.Parent = part

	local baseBeam = baseTpl:Clone()
	baseBeam.Enabled = false
	baseBeam.Parent = part

	local arrowBeam = arrowTpl:Clone()
	arrowBeam.Enabled = false
	arrowBeam.Parent = part

	local node: PathNode = {
		part = part,
		att = att,
		baseBeam = baseBeam,
		arrowBeam = arrowBeam,
		baseTransparency = baseBeam.Transparency,
		arrowTransparency = arrowBeam.Transparency,
	}
	self.pathNodes[index] = node
	return node
end

local function HideAll3DVisuals(self: Controller): ()
	for _, node in self.pathNodes do
		node.baseBeam.Enabled = false
		node.arrowBeam.Enabled = false
	end
	local ring = self.targetRing
	if ring then
		if ring.mainDecal then
			ring.mainDecal.Transparency = 1
		end
		if ring.pulseDecal then
			ring.pulseDecal.Transparency = 1
		end
		if ring.sparkEmitter then
			ring.sparkEmitter.Enabled = false
		end
	end
end

local function ScaleNumberSequenceTransparency(seq: NumberSequence, fadeAlpha: number): NumberSequence
	if fadeAlpha >= 0.999 then
		return seq
	end
	local keypoints: { NumberSequenceKeypoint } = {}
	for _, kp in seq.Keypoints do
		local nextVal = 1 - (1 - kp.Value) * fadeAlpha
		table.insert(keypoints, NumberSequenceKeypoint.new(kp.Time, math.clamp(nextVal, 0, 1), kp.Envelope))
	end
	return NumberSequence.new(keypoints)
end

local function BuildFloorRaycastParams(self: Controller, now: number): RaycastParams
	local params = self.floorRaycastParams
	if params and now < self.nextRaycastParamsAt then
		return params
	end
	local activeParams: RaycastParams
	if params then
		activeParams = params
	else
		activeParams = RaycastParams.new()
		activeParams.FilterType = Enum.RaycastFilterType.Exclude
		self.floorRaycastParams = activeParams
	end
	self.nextRaycastParamsAt = now + 1.0
	local exclude: { Instance } = {}
	if self.visualFolder then
		table.insert(exclude, self.visualFolder)
	end
	for _, plr in Players:GetPlayers() do
		if plr.Character then
			table.insert(exclude, plr.Character)
		end
	end
	local runtime = workspace:FindFirstChild("GameRuntime")
	if runtime then
		table.insert(exclude, runtime)
	end
	activeParams.FilterDescendantsInstances = exclude
	return activeParams
end

local function SnapToGroundSurface(pos: Vector3, params: RaycastParams): Vector3
	local result = workspace:Raycast(pos + Vector3.new(0, 2.5, 0), Vector3.new(0, -14, 0), params)
	if result then
		return result.Position
	end
	return pos
end

local function ItemWorldPosition(item: Types.ItemView): Vector3?
	local model = item.model
	if not model or not model.Parent then
		return nil
	end
	local torso = model:FindFirstChild("UpperTorso")
	if torso and torso:IsA("BasePart") then
		return torso.Position
	end
	local primary = model.PrimaryPart
	if primary then
		return primary.Position
	end
	return model:GetPivot().Position
end

local function BuildDirectOrStairPath(self: Controller, startGround: Vector3, goalGround: Vector3): { Vector3 }
	local startFloor = startGround + Vector3.new(0, PATH_HEIGHT_OFFSET, 0)
	local goalFloor = goalGround + Vector3.new(0, PATH_HEIGHT_OFFSET, 0)
	local startBasement = startGround.Y < FLOOR_SPLIT_Y
	local goalBasement = goalGround.Y < FLOOR_SPLIT_Y
	if startBasement == goalBasement then
		return { startFloor, goalFloor }
	end

	local stairs = GetStairWaypoints(self)
	if startBasement and not goalBasement then
		-- 地下室 -> 一楼
		if startGround.Y >= STAIR_LOW_Y then
			return { startFloor, stairs.top, stairs.outside, goalFloor }
		end
		return { startFloor, stairs.bottom, stairs.top, stairs.outside, goalFloor }
	else
		-- 一楼 -> 地下室
		if startGround.Z < STAIR_OUTSIDE_Z then
			return { startFloor, stairs.outside, stairs.top, stairs.bottom, goalFloor }
		elseif startGround.Y >= STAIR_HIGH_Y then
			return { startFloor, stairs.top, stairs.bottom, goalFloor }
		end
		return { startFloor, stairs.bottom, goalFloor }
	end
end

local function UpdatePathBeams(self: Controller, points: { Vector3 }): ()
	local count = #points
	if count < 2 then
		for _, node in self.pathNodes do
			node.baseBeam.Enabled = false
			node.arrowBeam.Enabled = false
		end
		return
	end

	local totalLength = 0
	for i = 1, count - 1 do
		totalLength += (points[i + 1] - points[i]).Magnitude
	end
	if totalLength <= FADE_MIN_DISTANCE then
		for _, node in self.pathNodes do
			node.baseBeam.Enabled = false
			node.arrowBeam.Enabled = false
		end
		return
	end

	local fadeAlpha = math.clamp((totalLength - FADE_MIN_DISTANCE) / (FADE_MAX_DISTANCE - FADE_MIN_DISTANCE), 0, 1)

	local nodes: { PathNode? } = {}
	for i = 1, count do
		local node = EnsurePathNode(self, i)
		nodes[i] = node
		if node then
			local pos = points[i]
			local dir: Vector3
			if i < count then
				local delta = points[i + 1] - pos
				dir = if delta.Magnitude > 0.001 then delta.Unit else Vector3.new(0, 0, -1)
			else
				local delta = pos - points[i - 1]
				dir = if delta.Magnitude > 0.001 then delta.Unit else Vector3.new(0, 0, -1)
			end
			-- Beam 宽度轴为 Attachment.WorldSecondaryAxis（局部 Y 轴），切线轴为 WorldAxis（局部 X 轴）
			-- 因此将 X=dir、Y=side，即可让 Beam 100% 横着平贴地面与楼梯
			local side = dir:Cross(Vector3.yAxis)
			if side.Magnitude < 0.001 then
				side = Vector3.xAxis
			else
				side = side.Unit
			end
			node.part.CFrame = CFrame.fromMatrix(pos, dir, side)
			node.att.CFrame = CFrame.identity
		end
	end

	for i = 1, #self.pathNodes do
		local node = self.pathNodes[i]
		local nextNode = if i < count then nodes[i + 1] else nil
		if nextNode then
			local segLen = (points[i + 1] - points[i]).Magnitude
			local active = segLen >= 0.35
			node.baseBeam.Attachment0 = node.att
			node.baseBeam.Attachment1 = nextNode.att
			node.baseBeam.Transparency = ScaleNumberSequenceTransparency(node.baseTransparency, fadeAlpha)
			node.baseBeam.Enabled = active
			node.arrowBeam.Attachment0 = node.att
			node.arrowBeam.Attachment1 = nextNode.att
			node.arrowBeam.Transparency = ScaleNumberSequenceTransparency(node.arrowTransparency, fadeAlpha)
			node.arrowBeam.Enabled = active
		else
			node.baseBeam.Enabled = false
			node.arrowBeam.Enabled = false
		end
	end
end

local function UpdateTargetRing(self: Controller, groundPos: Vector3, now: number): ()
	local ring = EnsureTargetRing(self)
	if not ring then
		return
	end
	local basePos = groundPos + Vector3.new(0, FLOOR_RING_OFFSET, 0)
	ring.ringBase.CFrame = CFrame.new(basePos) * CFrame.Angles(0, now * RING_SPIN_SPEED, 0)
	if ring.mainDecal then
		ring.mainDecal.Transparency = 0.08
	end
	if ring.pulseRing and ring.pulseDecal then
		local t = (now * PULSE_RING_SPEED) % 1
		local size = RING_MIN_SIZE + (RING_MAX_SIZE - RING_MIN_SIZE) * t
		ring.pulseRing.Size = Vector3.new(size, 0.06, size)
		ring.pulseRing.CFrame = CFrame.new(groundPos + Vector3.new(0, FLOOR_RING_OFFSET - 0.02, 0)) * CFrame.Angles(0, -now * 0.7, 0)
		ring.pulseDecal.Transparency = 0.35 + 0.65 * (t * t)
	end
	if ring.sparkEmitter then
		ring.sparkEmitter.Enabled = true
	end
end

local function ResolveTargetAndInput(
	self: Controller,
	input: StepInput,
	playerPos: Vector3
): (ManualTutorialRules.ResolveInput, Vector3?, Vector3?, Vector3?)
	local nearestStreetId: string? = nil
	local nearestStreetPos: Vector3? = nil
	local nearestStreetDist = math.huge
	local lockedStreetItem: Types.ItemView? = nil
	local lockedStreetPos: Vector3? = nil
	local lockedStreetDist = math.huge

	local nearestStunnedId: string? = nil
	local nearestStunnedPos: Vector3? = nil
	local nearestStunnedDist = math.huge
	local lockedStunnedPos: Vector3? = nil
	local lockedStunnedDist = math.huge

	local nearestPoolId: string? = nil
	local nearestPoolPos: Vector3? = nil
	local nearestPoolDist = math.huge
	local lockedPoolPos: Vector3? = nil
	local lockedPoolDist = math.huge

	for id, item in input.items do
		if item.kind ~= "Body" or item.holder ~= nil or item.stage == "Mutating" then
			continue
		end
		if item.location == "Street" and item.hits < Config.Npc.Street.StunHits and not (item.model and item.model:GetAttribute("TunnelProtected") == true) then
			local pos = ItemWorldPosition(item)
			if pos then
				local dist = (pos - playerPos).Magnitude
				if dist < nearestStreetDist then
					nearestStreetDist = dist
					nearestStreetPos = pos
					nearestStreetId = id
				end
				if id == self.lockedStreetNpcId then
					lockedStreetItem = item
					lockedStreetPos = pos
					lockedStreetDist = dist
				end
			end
		elseif item.stage ~= "Painted" and item.location == "Pool" then
			local pos = ItemWorldPosition(item)
			if pos then
				local dist = (pos - playerPos).Magnitude
				if dist < nearestPoolDist then
					nearestPoolDist = dist
					nearestPoolPos = pos
					nearestPoolId = id
				end
				if id == self.lockedPoolBodyId then
					lockedPoolPos = pos
					lockedPoolDist = dist
				end
			end
		elseif
			item.stage ~= "Painted"
			and (
				item.location == "Ground"
				or item.location == "Thrown"
				or item.location == "Chute"
				or (item.location == "Street" and item.hits >= Config.Npc.Street.StunHits)
			)
		then
			local pos = ItemWorldPosition(item)
			if pos then
				local dist = (pos - playerPos).Magnitude
				if dist < nearestStunnedDist then
					nearestStunnedDist = dist
					nearestStunnedPos = pos
					nearestStunnedId = id
				end
				if id == self.lockedStunnedBodyId then
					lockedStunnedPos = pos
					lockedStunnedDist = dist
				end
			end
		end
	end

	-- 追打白膜锁定防抖
	local chosenStreetPos = nearestStreetPos
	if lockedStreetItem and lockedStreetPos and lockedStreetDist <= LOCK_MAX_RANGE then
		if lockedStreetItem.hits > 0 or not nearestStreetPos or nearestStreetDist + NPC_SWITCH_HYSTERESIS >= lockedStreetDist then
			chosenStreetPos = lockedStreetPos
		else
			self.lockedStreetNpcId = nearestStreetId
		end
	else
		self.lockedStreetNpcId = nearestStreetId
	end

	-- 拾取白膜锁定防抖
	local chosenStunnedPos = nearestStunnedPos
	if lockedStunnedPos and lockedStunnedDist <= LOCK_MAX_RANGE then
		if not nearestStunnedPos or nearestStunnedDist + BODY_SWITCH_HYSTERESIS >= lockedStunnedDist then
			chosenStunnedPos = lockedStunnedPos
		else
			self.lockedStunnedBodyId = nearestStunnedId
		end
	else
		self.lockedStunnedBodyId = nearestStunnedId
	end

	-- 存放池白膜锁定防抖
	local chosenPoolBodyPos = nearestPoolPos
	if lockedPoolPos and lockedPoolDist <= LOCK_MAX_RANGE then
		if not nearestPoolPos or nearestPoolDist + BODY_SWITCH_HYSTERESIS >= lockedPoolDist then
			chosenPoolBodyPos = lockedPoolPos
		else
			self.lockedPoolBodyId = nearestPoolId
		end
	else
		self.lockedPoolBodyId = nearestPoolId
	end

	local carryingUnfinished = false
	for _, item in input.carried do
		if item.kind == "Body" and item.stage ~= "Painted" then
			carryingUnfinished = true
			break
		end
	end

	local snapshot = input.snapshot
	local tableHasOwnUnfinished = false
	if snapshot and snapshot.tableId and snapshot.tableId == self.ownTableBodyId then
		local tableItem = input.items[snapshot.tableId]
		if tableItem and tableItem.stage ~= "Painted" then
			tableHasOwnUnfinished = true
		end
	end

	local coins = (player:GetAttribute("Coins") :: number?) or 0
	local character = player.Character
	local backpack = player:FindFirstChildOfClass("Backpack")
	local hasEquippedWeapon = PersonalUpgradeRules.FindWeapon(character) ~= nil
	local hasBackpackWeapon = PersonalUpgradeRules.FindWeapon(backpack) ~= nil
	local unlockedFacilities = if snapshot then snapshot.unlockedFacilities else nil
	local affordableTargetIds: { [string]: boolean } = {}
	for _, spec in ManualTutorialRules.UpgradeTargets do
		if spec.kind == "PersonalUpgrade" and spec.category then
			if not ManualTutorialRules.IsUpgradeTargetCompleted(spec, self.personalLevels, unlockedFacilities) then
				affordableTargetIds[spec.id] = PersonalUpgradeRules.IsAffordable(self.personalLevels, spec.category, coins)
			end
		elseif spec.kind == "AutomationFacility" and spec.facilityId then
			affordableTargetIds[spec.id] = AutomationRules.ComputePadState(spec.facilityId, unlockedFacilities, coins) == "Ready"
		end
	end
	local resolveInput: ManualTutorialRules.ResolveInput = {
		hasStreetNpc = chosenStreetPos ~= nil,
		hasStunnedBody = chosenStunnedPos ~= nil,
		carryingUnfinishedBody = carryingUnfinished,
		tableHasOwnUnfinishedBody = tableHasOwnUnfinished,
		poolCount = math.max(if snapshot then snapshot.pool else 0, if chosenPoolBodyPos ~= nil then 1 else 0),
		altarBusy = snapshot ~= nil and snapshot.altarId ~= nil,
		shelfCount = if snapshot then snapshot.shelf else 0,
		playerPotionCount = input.potions.stored,
		needsEquipWeapon = (not self.hasCompletedWeaponEquipGuide) and (not hasEquippedWeapon) and hasBackpackWeapon,
		personalLevels = self.personalLevels,
		unlockedFacilities = unlockedFacilities,
		affordableTargetIds = affordableTargetIds,
	}
	return resolveInput, chosenStreetPos, chosenStunnedPos, chosenPoolBodyPos
end

local function CollectUnlockPadPositions(facilityId: number): { Vector3 }
	local positions: { Vector3 } = {}
	local district = workspace:FindFirstChild("NeonContractDistrict")
	local autoLine = if district then district:FindFirstChild("AutomationLine") else nil
	local padsFolder = if autoLine then autoLine:FindFirstChild("UnlockPads") else nil
	if not padsFolder then
		return positions
	end
	local facilityDef = GameData.GetFacility(facilityId)
	local targetPadName = if facilityDef then facilityDef.padName else nil
	for _, child in padsFolder:GetChildren() do
		if child:IsA("Model") then
			local attrId = child:GetAttribute("FacilityId")
			if attrId == facilityId or (targetPadName ~= nil and child.Name == targetPadName) then
				local trigger = child:FindFirstChild("TriggerZone")
				if trigger and trigger:IsA("BasePart") then
					table.insert(positions, trigger.Position)
				else
					local inner = child:FindFirstChild("InnerDisc")
					if inner and inner:IsA("BasePart") then
						table.insert(positions, inner.Position)
					elseif child.PrimaryPart then
						table.insert(positions, child.PrimaryPart.Position)
					else
						table.insert(positions, child:GetPivot().Position)
					end
				end
			end
		end
	end
	return positions
end

local function HideGuide(self: Controller, clearText: boolean): ()
	self.weaponEquipGuideActive = false
	self.activeTargetKind = nil
	if self.guideHidden and (not clearText or self.guideFullyCleared) then
		return
	end
	self.wasGuideVisible = false
	self.guideHidden = true
	self.guideFullyCleared = self.guideFullyCleared or clearText
	CancelActiveTweens(self)
	local guideFrame, guideScale = self.ui:GetTutorialGuideElements()
	if guideFrame then
		guideFrame.Visible = false
	end
	if clearText then
		self.ui:SetText("TutorialGuideText", nil)
		self.lastStep = 0
		self.lastTextId = nil
		self.lockedStreetNpcId = nil
		self.lockedStunnedBodyId = nil
		self.lockedPoolBodyId = nil
		self.lockedShopPos = nil
		self.lockedUnlockPadPos = nil
		self.lockedUnlockPadFacilityId = nil
	end
	if guideScale then
		guideScale.Scale = 1
	end
	HideAll3DVisuals(self)
	self.directionIndicator:Hide(clearText)
end

function ClientManualTutorialController.Reset(self: Controller): ()
	if self.destroyed then
		return
	end
	self.currentStep = ManualTutorialRules.Step.GoToTable
	self.progressFlags = ManualTutorialRules.CreateInitialFlags()
	self.personalLevels = PersonalUpgradeRules.New()
	self.ownTableBodyId = nil
	table.clear(self.knownBodyLocations)
	table.clear(self.prevCarriedBodyIds)
	self.lastStep = 0
	self.lastTextId = nil
	self.lastPotionCount = 0
	self.lastPoolCount = 0
	self.lockedStreetNpcId = nil
	self.lockedStunnedBodyId = nil
	self.lockedPoolBodyId = nil
	self.lockedShopPos = nil
	self.lockedUnlockPadPos = nil
	self.lockedUnlockPadFacilityId = nil
	table.clear(self.cachedShopPositions)
	self.nextShopScanAt = 0
	self.weaponEquipGuideActive = false
	self.weaponEquipGuideTriggered = false
	self.hasCompletedWeaponEquipGuide = false
	PersonalShop.SetGuidedUpgradeCategory(nil)
	HideGuide(self, false)
end

function ClientManualTutorialController.Complete(self: Controller): ()
	if self.destroyed then
		return
	end
	self.currentStep = ManualTutorialRules.Step.Completed
	self.ownTableBodyId = nil
	table.clear(self.knownBodyLocations)
	table.clear(self.prevCarriedBodyIds)
	self.lockedShopPos = nil
	self.lockedUnlockPadPos = nil
	self.lockedUnlockPadFacilityId = nil
	table.clear(self.cachedShopPositions)
	self.nextShopScanAt = 0
	self.weaponEquipGuideActive = false
	PersonalShop.SetGuidedUpgradeCategory(nil)
	HideGuide(self, true)
end

function ClientManualTutorialController.new(ui: GameScreenGuiManager.Manager): Controller
	local rawDebugAttr = player:GetAttribute("ManualTutorialCompleted")
	local self: Controller = setmetatable({
		ui = ui,
		scope = Lifecycle.new(),
		currentStep = ManualTutorialRules.Step.GoToTable,
		progressFlags = ManualTutorialRules.CreateInitialFlags(),
		personalLevels = PersonalUpgradeRules.New(),
		ownTableBodyId = nil,
		knownBodyLocations = {},
		prevCarriedBodyIds = {},
		lastPotionCount = 0,
		lastPoolCount = 0,
		lastDebugAttrCompleted = if type(rawDebugAttr) == "boolean" then rawDebugAttr else nil,
		lockedStreetNpcId = nil,
		lockedStunnedBodyId = nil,
		lockedPoolBodyId = nil,
		lockedShopPos = nil,
		lockedUnlockPadPos = nil,
		lockedUnlockPadFacilityId = nil,
		cachedShopPositions = {},
		nextShopScanAt = 0,
		stairCache = nil,
		visualFolder = nil,
		pathNodes = {},
		targetRing = nil,
		directionIndicator = ScreenDirectionIndicator.new(ui),
		lastStep = 0,
		lastTextId = nil,
		activeTargetKind = nil,
		wasGuideVisible = false,
		guideHidden = false,
		guideFullyCleared = false,
		weaponEquipGuideActive = false,
		weaponEquipGuideTriggered = false,
		hasCompletedWeaponEquipGuide = false,
		floorRaycastParams = nil,
		nextRaycastParamsAt = 0,
		nextIdlePulseAt = 0,
		activeTweens = {},
		sweepPhase = 0,
		destroyed = false,
	}, ClientManualTutorialController) :: any

	self.scope:Connect(player:GetAttributeChangedSignal("ManualTutorialCompleted"):Connect(function(): ()
		if self.destroyed then
			return
		end
		local raw = player:GetAttribute("ManualTutorialCompleted")
		local nextVal: boolean? = if type(raw) == "boolean" then raw else nil
		local prev = self.lastDebugAttrCompleted
		self.lastDebugAttrCompleted = nextVal
		-- 仅响应首次存档下发之后的明确变化，避免 /tutorial 调试指令外的首次同步误关本局引导
		if prev ~= nil and nextVal ~= nil and prev ~= nextVal then
			if nextVal then
				self:Complete()
			else
				self:Reset()
			end
		end
	end))

	return self
end

function ClientManualTutorialController.IsWeaponEquipGuideActive(self: Controller): boolean
	return not self.destroyed and self.weaponEquipGuideActive
end

function ClientManualTutorialController.OnCustomerTrade(_self: Controller, _now: number): ()
	-- 已取消钱不够时循环引导赚钱的延迟防抖逻辑，保留接口兼容调用方
end

function ClientManualTutorialController.OnPersonalUpgrades(self: Controller, levels: { [string]: number }): ()
	if self.destroyed then
		return
	end
	self.personalLevels = table.clone(levels)
end

function ClientManualTutorialController.OnAttackTarget(self: Controller, itemId: string): ()
	if self.destroyed or self.currentStep <= ManualTutorialRules.Step.Completed then
		return
	end
	self.lockedStreetNpcId = itemId
end

function ClientManualTutorialController.OnAction(self: Controller, action: ManualTutorialRules.ActionName): ()
	if self.destroyed then
		return
	end
	if self.currentStep <= ManualTutorialRules.Step.Completed then
		return
	end
	local nextStep, nextFlags = ManualTutorialRules.AdvanceStep(self.currentStep, action, self.progressFlags)
	self.progressFlags = nextFlags
	if action == "StunNpc" then
		self.lockedStunnedBodyId = self.lockedStreetNpcId
		self.lockedStreetNpcId = nil
	elseif action == "PickUpBody" or action == "PickUpNonPoolBody" then
		self.lockedStunnedBodyId = nil
		self.lockedPoolBodyId = nil
	end
	if nextStep ~= self.currentStep then
		self.currentStep = nextStep
	end
end

local function ComputePathLength(points: { Vector3 }): number
	local total = 0
	for i = 1, #points - 1 do
		total += (points[i + 1] - points[i]).Magnitude
	end
	return total
end

local function SelectNearestPathTarget(
	self: Controller,
	positions: { Vector3 },
	lockedPos: Vector3?,
	hysteresis: number,
	playerGround: Vector3,
	rayParams: RaycastParams
): (Vector3?, Vector3?, { Vector3 }?)
	local bestPos: Vector3? = nil
	local bestGround: Vector3? = nil
	local bestPoints: { Vector3 }? = nil
	local bestLen = math.huge

	local matchedLockedPos: Vector3? = nil
	local lockedGround: Vector3? = nil
	local lockedPoints: { Vector3 }? = nil
	local lockedLen = math.huge

	for _, pos in positions do
		local candGround = SnapToGroundSurface(pos, rayParams)
		local candPoints = BuildDirectOrStairPath(self, playerGround, candGround)
		local candLen = ComputePathLength(candPoints)
		if candLen < bestLen then
			bestLen = candLen
			bestPos = pos
			bestGround = candGround
			bestPoints = candPoints
		end
		if lockedPos and (pos - lockedPos).Magnitude <= 0.5 then
			matchedLockedPos = lockedPos
			lockedGround = candGround
			lockedPoints = candPoints
			lockedLen = candLen
		end
	end

	if matchedLockedPos and lockedGround and lockedPoints and bestLen + hysteresis >= lockedLen then
		return matchedLockedPos, lockedGround, lockedPoints
	end
	if bestPos and bestGround and bestPoints then
		return bestPos, bestGround, bestPoints
	end
	return nil, nil, nil
end

local function GetPersonalShopPositions(self: Controller, input: StepInput, now: number): { Vector3 }
	if input.personalShopPositions and #input.personalShopPositions > 0 then
		return input.personalShopPositions
	end
	if #self.cachedShopPositions == 0 or now >= self.nextShopScanAt then
		self.cachedShopPositions = PersonalShop.CollectShopPositions()
		self.nextShopScanAt = now + SHOP_SCAN_INTERVAL
	end
	if #self.cachedShopPositions > 0 then
		return self.cachedShopPositions
	end
	local fallbackPos = input.positions.PersonalShop
	if fallbackPos then
		return { fallbackPos }
	end
	return {}
end

function ClientManualTutorialController.Step(self: Controller, dt: number, now: number, input: StepInput): ()
	if self.destroyed then
		return
	end
	local currentPoolCount = if input.snapshot then input.snapshot.pool else 0
	if self.currentStep <= ManualTutorialRules.Step.Completed then
		self.lastPotionCount = input.potions.stored
		self.lastPoolCount = currentPoolCount
		PersonalShop.SetGuidedUpgradeCategory(nil)
		HideGuide(self, true)
		return
	end

	-- 标记画符台上的白膜是否为自己放上去的（或自己正在画）
	local tableId = if input.snapshot then input.snapshot.tableId else nil
	if tableId == nil or (self.ownTableBodyId ~= nil and tableId ~= self.ownTableBodyId) then
		self.ownTableBodyId = nil
	end
	if tableId ~= nil and (input.isPainting or self.prevCarriedBodyIds[tableId] == true) then
		self.ownTableBodyId = tableId
	end

	-- 检测本帧新拾取的白膜并依据上一帧来源区分是否为池外拾取
	local currentCarriedBodyIds: { [string]: boolean } = {}
	for _, item in input.carried do
		if item.kind == "Body" then
			currentCarriedBodyIds[item.id] = true
			if not self.prevCarriedBodyIds[item.id] then
				local prevLoc = self.knownBodyLocations[item.id]
				if prevLoc ~= "Pool" then
					self:OnAction("PickUpNonPoolBody")
				else
					self:OnAction("PickUpBody")
				end
			end
		end
	end
	-- 检测上一帧扛着的白膜是否在本帧放入地底画符台、存放池（含溢出收纳）或快速通道
	local deliveredBodyToBasement = false
	for prevBodyId in self.prevCarriedBodyIds do
		if not currentCarriedBodyIds[prevBodyId] then
			local item = input.items[prevBodyId]
			if
				prevBodyId == tableId
				or (item ~= nil and item.kind == "Body" and (item.location == "Pool" or item.location == "Chute"))
				or (item == nil and currentPoolCount > self.lastPoolCount)
			then
				deliveredBodyToBasement = true
				break
			end
		end
	end
	-- 必须在拾取来源与地底投递判定完成后再刷新帧间位置缓存
	self.prevCarriedBodyIds = currentCarriedBodyIds
	table.clear(self.knownBodyLocations)
	for id, item in input.items do
		if item.kind == "Body" then
			self.knownBodyLocations[id] = item.location
		end
	end

	local character = player.Character
	-- 玩家响应过装备武器引导并实际拿出武器后，本局不再重复提示
	if self.weaponEquipGuideTriggered and PersonalUpgradeRules.FindWeapon(character) ~= nil then
		self.hasCompletedWeaponEquipGuide = true
	end
	local root = if character then character:FindFirstChild("HumanoidRootPart") else nil
	local probePos = if root and root:IsA("BasePart") then root.Position else Vector3.zero
	local resolveInput, nearestStreetPos, nearestStunnedPos, nearestPoolPos = ResolveTargetAndInput(self, input, probePos)

	-- 客户端实时状态驱动里程碑推进（零延迟）
	local guidedCategory: string? = nil
	if self.currentStep == ManualTutorialRules.Step.GoToTable and input.isPainting then
		self:OnAction("BeginPaint")
	elseif self.currentStep == ManualTutorialRules.Step.CollectPotion and input.potions.stored > self.lastPotionCount then
		self:OnAction("CollectPotion")
	elseif self.currentStep == ManualTutorialRules.Step.FinalCarryToTable then
		if input.isPainting or resolveInput.tableHasOwnUnfinishedBody or deliveredBodyToBasement then
			self:OnAction("DeliverBodyToBasement")
		end
	end
	if self.currentStep == ManualTutorialRules.Step.UpgradeTargets then
		local pending = ManualTutorialRules.GetNextPendingUpgradeTarget(self.personalLevels, resolveInput.unlockedFacilities)
		if not pending then
			self:OnAction("CompleteUpgradeTargets")
		elseif pending.kind == "PersonalUpgrade"
			and resolveInput.affordableTargetIds ~= nil
			and resolveInput.affordableTargetIds[pending.id] == true
		then
			guidedCategory = pending.category
		end
	end
	PersonalShop.SetGuidedUpgradeCategory(guidedCategory)
	self.lastPotionCount = input.potions.stored
	self.lastPoolCount = currentPoolCount

	if self.currentStep <= ManualTutorialRules.Step.Completed then
		PersonalShop.SetGuidedUpgradeCategory(nil)
		HideGuide(self, true)
		return
	end

	local windowOpen = UIManager.HasShowingWindow()
	if
		input.guiEnabled == false
		or input.isPainting
		or windowOpen
		or self.ui:IsHorrorSuppressed()
		or player:GetAttribute("CutsceneActive") == true
		or player:GetAttribute("OpeningFadeActive") == true
	then
		HideGuide(self, false)
		return
	end

	local humanoid = if character then character:FindFirstChildOfClass("Humanoid") else nil
	if not humanoid or humanoid.Health <= 0 or not root or not root:IsA("BasePart") then
		HideGuide(self, false)
		return
	end

	local playerPos = root.Position
	local objective = ManualTutorialRules.ResolveObjective(self.currentStep, resolveInput)
	if not objective then
		-- 升级引导阶段钱不够时静默隐藏等待攒钱，其余阶段清理并隐藏
		HideGuide(self, self.currentStep ~= ManualTutorialRules.Step.UpgradeTargets)
		return
	end
	self.weaponEquipGuideActive = (objective.textId == "TutorialStepEquipWeapon")
	self.activeTargetKind = objective.targetKind
	if self.weaponEquipGuideActive then
		self.weaponEquipGuideTriggered = true
	end

	-- 顶部无底框大号高亮引导条与 Tween 丝滑缩放（黎明横幅或常驻危机提醒条显示期间仅隐藏顶部引导文本，保留地面 3D 指引）
	local guideFrame, guideScale, sweepGradient = self.ui:GetTutorialGuideElements()
	if guideFrame then
		local parent = guideFrame.Parent
		local dawnBanner = if parent then parent:FindFirstChild("SurvivalDawnBanner") else nil
		local persistentAlerts = if parent then parent:FindFirstChild("HorrorPersistentAlerts") else nil
		local topBannerBlocking = input.dawnBannerBlocking == true
			or (dawnBanner ~= nil and dawnBanner:IsA("GuiObject") and dawnBanner.Visible)
			or (persistentAlerts ~= nil and persistentAlerts:IsA("GuiObject") and persistentAlerts.Visible)
		if topBannerBlocking then
			self.wasGuideVisible = false
			CancelActiveTweens(self)
			guideFrame.Visible = false
			if guideScale then
				guideScale.Scale = 1
			end
		else
			guideFrame.Position = UDim2.new(0.5, 0, 0, GUIDE_DEFAULT_Y)
			local changed = self.lastTextId ~= objective.textId or self.lastStep ~= objective.step or not self.wasGuideVisible
			if self.lastTextId ~= objective.textId or self.lastStep ~= objective.step then
				self.lastStep = objective.step
				self.lastTextId = objective.textId
				self.ui:SetText("TutorialGuideText", { textId = objective.textId })
			end
			guideFrame.Visible = true
			self.wasGuideVisible = true
			self.guideHidden = false
			self.guideFullyCleared = false
			if changed and guideScale then
				PlayPopTween(self, guideScale)
				self.nextIdlePulseAt = now + IDLE_PULSE_INTERVAL
			elseif guideScale and now >= self.nextIdlePulseAt then
				self.nextIdlePulseAt = now + IDLE_PULSE_INTERVAL
				PlayIdleHeartbeatTween(self, guideScale)
			end
		end
	end

	if sweepGradient then
		self.sweepPhase = (self.sweepPhase + dt * SWEEP_SPEED) % 1
		sweepGradient.Offset = Vector2.new(-1.2 + self.sweepPhase * 2.4, 0)
	end

	-- 目标脚下地面解析与纯数学直连/楼梯中转路径
	local rayParams = BuildFloorRaycastParams(self, now)
	local playerGround = SnapToGroundSurface(playerPos, rayParams)
	local targetGround: Vector3? = nil
	local points: { Vector3 }? = nil

	if objective.targetKind == "PersonalShop" then
		self.lockedUnlockPadPos = nil
		self.lockedUnlockPadFacilityId = nil
		local shopPositions = GetPersonalShopPositions(self, input, now)
		local nextPos, nextGround, nextPoints = SelectNearestPathTarget(
			self,
			shopPositions,
			self.lockedShopPos,
			SHOP_SWITCH_HYSTERESIS,
			playerGround,
			rayParams
		)
		self.lockedShopPos = nextPos
		targetGround = nextGround
		points = nextPoints
	elseif objective.targetKind == "UnlockPad" and objective.facilityId then
		self.lockedShopPos = nil
		if self.lockedUnlockPadFacilityId ~= objective.facilityId then
			self.lockedUnlockPadPos = nil
			self.lockedUnlockPadFacilityId = objective.facilityId
		end
		local padPositions = CollectUnlockPadPositions(objective.facilityId)
		local nextPos, nextGround, nextPoints = SelectNearestPathTarget(
			self,
			padPositions,
			self.lockedUnlockPadPos,
			UNLOCK_PAD_SWITCH_HYSTERESIS,
			playerGround,
			rayParams
		)
		self.lockedUnlockPadPos = nextPos
		targetGround = nextGround
		points = nextPoints
	else
		self.lockedShopPos = nil
		self.lockedUnlockPadPos = nil
		self.lockedUnlockPadFacilityId = nil
		local targetWorldPos: Vector3? = nil
		if objective.targetKind == "NearestStreetNpc" then
			targetWorldPos = nearestStreetPos
		elseif objective.targetKind == "NearestStunnedBody" then
			targetWorldPos = nearestStunnedPos
		elseif objective.targetKind == "Pool" then
			targetWorldPos = nearestPoolPos or input.positions.Pool
		else
			local baseStationPos = input.positions[objective.targetKind]
			if baseStationPos then
				local offset = STATION_OFFSETS[objective.targetKind]
				targetWorldPos = if offset then baseStationPos + offset else baseStationPos
			end
		end
		if targetWorldPos then
			local snapped = SnapToGroundSurface(targetWorldPos, rayParams)
			targetGround = snapped
			points = BuildDirectOrStairPath(self, playerGround, snapped)
		end
	end

	if not targetGround or not points then
		HideAll3DVisuals(self)
		self.directionIndicator:Hide(false)
		return
	end

	self.guideHidden = false
	self.guideFullyCleared = false
	UpdatePathBeams(self, points)
	UpdateTargetRing(self, targetGround, now)

	local nextIdx = 2
	while nextIdx < #points do
		local wp = points[nextIdx]
		local dx = wp.X - playerPos.X
		local dz = wp.Z - playerPos.Z
		if math.sqrt(dx * dx + dz * dz) < 2.5 then
			nextIdx += 1
		else
			break
		end
	end
	local sameFloor = (playerGround.Y < FLOOR_SPLIT_Y) == (targetGround.Y < FLOOR_SPLIT_Y)
	local totalLen = ComputePathLength(points)
	local waypointPos = points[math.min(nextIdx, #points)]
	self.directionIndicator:Update(dt, now, {
		targetPos = waypointPos,
		finalTargetPos = targetGround,
		pathPoints = points,
		sameFloor = sameFloor,
		totalDistance = totalLen,
		minDistance = FADE_MAX_DISTANCE,
	})
end

function ClientManualTutorialController.GetActiveGuideTarget(self: Controller): {
	targetKind: ManualTutorialRules.TargetKind,
	lockedStunnedBodyId: string?,
	lockedPoolBodyId: string?,
}?
	if self.destroyed or self.currentStep <= ManualTutorialRules.Step.Completed or self.activeTargetKind == nil then
		return nil
	end
	return {
		targetKind = self.activeTargetKind,
		lockedStunnedBodyId = self.lockedStunnedBodyId,
		lockedPoolBodyId = self.lockedPoolBodyId,
	}
end

function ClientManualTutorialController.Destroy(self: Controller): ()
	if self.destroyed then
		return
	end
	self.destroyed = true
	self.lockedShopPos = nil
	self.lockedUnlockPadPos = nil
	self.lockedUnlockPadFacilityId = nil
	table.clear(self.cachedShopPositions)
	self.nextShopScanAt = 0
	self.weaponEquipGuideActive = false
	PersonalShop.SetGuidedUpgradeCategory(nil)
	self.scope:Destroy()
	HideGuide(self, true)
	self.directionIndicator:Destroy()
	if self.visualFolder then
		self.visualFolder:Destroy()
		self.visualFolder = nil
	end
	table.clear(self.pathNodes)
	self.targetRing = nil
	self.stairCache = nil
end

return ClientManualTutorialController
