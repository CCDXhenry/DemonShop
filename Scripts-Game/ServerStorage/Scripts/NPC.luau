-- NPC 模块：受限街道采样、白膜生成、RVO 群体避让、橱窗驻足、受惊扩散与击晕转换
--!strict
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")
local HttpService = game:GetService("HttpService")
local Config = require(ReplicatedStorage.Scripts.Shared.GameConfig)
local GameData = require(ReplicatedStorage.Scripts.Shared.GameData)
local Surface = require(ReplicatedStorage.Scripts.Shared.PaintSurface)
local Types = require(ReplicatedStorage.Scripts.Shared.GameTypes)
local Ragdoll = require(script.Parent.Ragdoll)
local Scene = require(script.Parent.Scene)
local Physics = require(ReplicatedStorage.Scripts.Shared.PhysicsConfig)
local Ground = require(script.Parent.GroundAuthority)
local PersonalRules = require(ReplicatedStorage.Scripts.Shared.PersonalUpgradeRules)
local ModelTemplates = require(ReplicatedStorage.Scripts.Shared.ModelTemplates)
local BulletPassiveRules = require(ReplicatedStorage.Scripts.Shared.BulletPassiveRules)
local StreetCrowd = require(script.Parent.StreetCrowd)
local NPC = {}
local Life = require(script.Parent.StreetLife)
local Rules = require(ReplicatedStorage.Scripts.Shared.StreetRules)
local random = Random.new()
local RootHeight = 3.2
local WalkCadenceSpeed = 7
local RunCadenceSpeed = 15.5
local ZombieWalkCadence: { [string]: number } = {
	ZombieWalk1 = 2.47,
	ZombieWalk2 = 3.24,
	ZombieWalk3 = 1.80,
}
local RunLoadGrace = 0.25
local RecoveryTolerance = 1
local FleeAngles = { 0, 45, -45, 90, -90, 135, -135, 180 }
local FleeDistances = { 15, 8, 3, 1.5 }
local WaypointRadius = 1.25
local PoiArriveRadius = 1.35
local StuckCheckDistance = 0.8
local YieldSpeedThreshold = 0.6

local TunnelArriveRadius = 1.2

local crowd: StreetCrowd.Crowd? = if StreetCrowd then StreetCrowd.new() else nil
local lastTunnelSpawnZ: { [Scene.TunnelSide]: number } = {}
local onStunnedCallback: ((Types.Item, number?) -> ())? = nil

function NPC.SetOnStunned(callback: ((Types.Item, number?) -> ())?): ()
	onStunnedCallback = callback
end

local function Flat(vector: Vector3): Vector3
	return Vector3.new(vector.X, 0, vector.Z)
end

local function GetStrollSpeed(item: Types.Item): number
	local nightScale = if Life.Night() then Config.Npc.NightMood.WalkSpeedScale else 1
	if Config.Npc.Gait and Config.Npc.Gait.Enabled then
		return Rules.GaitSpeed(item.gait or "Walk", item.gaitPercentile or 0.5) * nightScale
	end
	return Config.Npc.Movement.StrollSpeed * (item.strollSpeedScale or 1) * nightScale
end

local function SetTunnelProtected(item: Types.Item, protected: boolean): ()
	if item.tunnelProtected == protected then
		return
	end
	item.tunnelProtected = protected
	item.model:SetAttribute("TunnelProtected", protected)
end

function NPC.IsTargetable(item: Types.Item?): boolean
	return item ~= nil
		and item.kind == "Body"
		and item.location == "Street"
		and item.hits < Config.Npc.Street.StunHits
		and item.tunnelProtected ~= true
		and item.model.Parent ~= nil
end

local function ApplyFreezeSpeed(item: Types.Item, speed: number, now: number): number
	local freezeUntil = item.freezeUntil
	if freezeUntil == nil then
		return speed
	end
	if now >= freezeUntil then
		item.freezeUntil = nil
		item.freezeFactor = nil
		return speed
	end
	local factor = item.freezeFactor or BulletPassiveRules.GetDefaultFreezeSlowFactor()
	return speed * math.clamp(factor, 0.05, 1)
end

function NPC.ApplyFreeze(item: Types.Item, duration: number, slowFactor: number, now: number): ()
	if item.kind ~= "Body" or item.location ~= "Street" or item.hits >= Config.Npc.Street.StunHits then
		return
	end
	item.freezeUntil = math.max(item.freezeUntil or 0, now + math.max(0, duration))
	item.freezeFactor = math.clamp(slowFactor, 0.05, 1)
end

local function StopTrack(track: AnimationTrack?, fadeSeconds: number?): ()
	if track and track.IsPlaying then track:Stop(fadeSeconds or Config.Npc.Movement.MotionFadeSeconds) end
end

local function PickNightKey(itemId: string, keys: { string }?, salt: number): string?
	if not keys or #keys == 0 then
		return nil
	end
	local hash = bit32.bxor(2166136261, bit32.band(salt, 0xFFFFFFFF))
	for index = 1, #itemId do
		hash = bit32.bxor(hash, string.byte(itemId, index))
		local lo = bit32.band(hash, 0xFFFF)
		local hi = bit32.rshift(hash, 16)
		hash = bit32.band(lo * 403 + bit32.lshift(bit32.band(hi * 403 + lo * 256, 0xFFFF), 16), 0xFFFFFFFF)
	end
	return keys[(hash % #keys) + 1]
end

local function StopNightIdleTracks(item: Types.Item, fadeSeconds: number?): ()
	if not item.tracks then return end
	for key, track in item.tracks do
		if key:sub(1, 10) == "ZombieIdle" then
			StopTrack(track, fadeSeconds)
		end
	end
end

local function StopNightMoveTracks(item: Types.Item, fadeSeconds: number?, exceptTrack: AnimationTrack?): ()
	if not item.tracks then return end
	for key, track in item.tracks do
		if track ~= exceptTrack and (key:sub(1, 10) == "ZombieWalk" or key:sub(1, 9) == "ZombieRun") then
			StopTrack(track, fadeSeconds)
		end
	end
end

local function StopNightTracks(item: Types.Item, fadeSeconds: number?): ()
	if not item.tracks then return end
	for key, track in item.tracks do
		if key:sub(1, 6) == "Zombie" then
			StopTrack(track, fadeSeconds)
		end
	end
end

local function ResolveNightIdleTrack(item: Types.Item): AnimationTrack?
	local nightMood = Config.Npc.NightMood :: any
	local key = PickNightKey(item.id, if nightMood then nightMood.ZombieIdleKeys else nil, 17)
	if not key then
		return nil
	end
	local track = Life.Track(item, key)
	if track and track.Length > 0 then
		return track
	end
	return nil
end

local function SyncIdleTrack(item: Types.Item, night: boolean, fadeSeconds: number?): ()
	local fade = fadeSeconds or Config.Npc.Movement.MotionFadeSeconds
	if night then
		local zombieIdle = ResolveNightIdleTrack(item)
		if zombieIdle then
			StopTrack(item.idleTrack, fade)
			if item.tracks then
				for key, track in item.tracks do
					if key:sub(1, 10) == "ZombieIdle" and track ~= zombieIdle then
						StopTrack(track, fade)
					end
				end
			end
			if not zombieIdle.IsPlaying then
				zombieIdle:Play(fade)
			end
			return
		end
	else
		StopNightIdleTracks(item, fade)
	end
	local idle = item.idleTrack
	if idle and not idle.IsPlaying then
		idle:Play(fade)
	end
end

local function StopRun(item: Types.Item)
	StopTrack(item.runTrack)
	if item.tracks then
		StopTrack(item.tracks.LimpRun)
		for key, track in item.tracks do
			if key:sub(1, 9) == "ZombieRun" then
				StopTrack(track)
			end
		end
	end
	Life.Set(item,"LimpTrackActive",false)
end

local function SetMotion(item: Types.Item, state: string): ()
	local night = Life.Night()
	local stagger = item.staggerTrack
	local staggerFade = Config.Npc.Movement.HitStaggerFade or Config.Npc.Movement.MotionFadeSeconds
	if state == "Hit" then
		if stagger and not stagger.IsPlaying then stagger:Play(staggerFade) end
	else
		StopTrack(stagger, staggerFade)
	end
	if item.motionState == state then
		if state == "Idle" or state == "LookAround" then
			SyncIdleTrack(item, night)
		end
		return
	end
	item.motionState = state
	item.model:SetAttribute("MotionState", state)
	if state ~= "LookAround" then item.model:SetAttribute("StreetLookStarted", nil) end
	if state ~= "Walking" then item.model:SetAttribute("StreetGlanceStarted", nil) end
	if state ~= "Fleeing" then
		StopRun(item)
		item.runRequestedAt = nil
	end
	if state ~= "Walking" and state ~= "Fleeing" then
		StopTrack(item.walkTrack)
		StopTrack(item.gaitTrack)
		StopNightMoveTracks(item)
	end
	if state == "Idle" or state == "LookAround" then
		SyncIdleTrack(item, night)
	else
		StopTrack(item.idleTrack)
		StopNightIdleTracks(item)
	end
end

local function PlayLocomotion(item: Types.Item, speed: number, running: boolean, now: number): ()
	local night = Life.Night()
	local gaitCfg = Config.Npc.Gait
	local fadeSeconds = if gaitCfg then gaitCfg.CrossFadeSeconds else Config.Npc.Movement.MotionFadeSeconds
	if night then
		local nightMood = Config.Npc.NightMood :: any
		local track: AnimationTrack? = nil
		local cadence = 3.5
		if running then
			local runKey = if nightMood then nightMood.ZombieRunKey else nil
			local zRun = if type(runKey) == "string" and runKey ~= "" then Life.Track(item, runKey) else nil
			if zRun and zRun.Length > 0 then
				track = zRun
				cadence = Config.Npc.Movement.FleeSpeed
			elseif item.runTrack and item.runTrack.Length > 0 then
				track = item.runTrack
				cadence = RunCadenceSpeed
			else
				track = item.walkTrack
				cadence = WalkCadenceSpeed
			end
		else
			local walkKey = PickNightKey(item.id, if nightMood then nightMood.ZombieWalkKeys else nil, 23)
			local zWalk = if walkKey then Life.Track(item, walkKey) else nil
			if zWalk and zWalk.Length > 0 then
				track = zWalk
				cadence = (if walkKey then ZombieWalkCadence[walkKey] else nil) or 3.5
			else
				track = item.walkTrack
				cadence = WalkCadenceSpeed
			end
		end
		StopTrack(item.gaitTrack, fadeSeconds)
		if track ~= item.walkTrack then StopTrack(item.walkTrack, fadeSeconds) end
		if track ~= item.runTrack then StopTrack(item.runTrack, fadeSeconds) end
		if item.tracks and item.tracks.LimpRun and track ~= item.tracks.LimpRun then
			StopTrack(item.tracks.LimpRun, fadeSeconds)
		end
		Life.Set(item, "LimpTrackActive", false)
		StopNightMoveTracks(item, fadeSeconds, track)
		if track then
			local minRate = 0.45
			local maxRate = if running then 1.65 else 2.2
			local rate = math.clamp(speed / math.max(cadence, 0.5), minRate, maxRate)
			if track.IsPlaying then
				track:AdjustSpeed(rate)
			else
				track:Play(fadeSeconds, 1, rate)
			end
		end
		return
	end
	StopNightMoveTracks(item, fadeSeconds)
	local track = item.walkTrack
	local cadence = WalkCadenceSpeed
	local usingGait = false
	if not running and gaitCfg and gaitCfg.Enabled then
		local gaitKey = item.gait or "Walk"
		if gaitKey ~= "Walk" then
			local candidate = Life.Track(item, gaitKey)
			if candidate and candidate.Length > 0 then
				if item.gaitTrack and item.gaitTrack ~= candidate then
					StopTrack(item.gaitTrack, fadeSeconds)
				end
				StopTrack(item.walkTrack, fadeSeconds)
				item.gaitTrack = candidate
				item.gaitTrackKey = gaitKey
				track = candidate
				cadence = Rules.GetGaitSpec(gaitKey).cadence
				usingGait = true
			else
				StopTrack(item.gaitTrack, fadeSeconds)
			end
		else
			StopTrack(item.gaitTrack, fadeSeconds)
		end
	else
		StopTrack(item.gaitTrack, fadeSeconds)
	end
	local run = item.runTrack
	if running and item.injury == "Limping" then
		local limp = Life.Track(item,"LimpRun")
		if limp and limp.Length > 0 then
			StopTrack(run)
			run = limp
			Life.Set(item,"LimpTrackActive",true)
		end
	end
	if running and run then
		local requestedAt = item.runRequestedAt or now
		item.runRequestedAt = requestedAt
		if not run.IsPlaying and (run.Length > 0 or now - requestedAt < RunLoadGrace) then
			run:Play(Config.Npc.Movement.MotionFadeSeconds)
		end
		if run.Length > 0 then
			track, cadence = run, if run == item.runTrack then RunCadenceSpeed else Config.Npc.Movement.FleeSpeed
			StopTrack(item.walkTrack)
			usingGait = false
		elseif now - requestedAt >= RunLoadGrace then
			StopTrack(run)
		end
	end
	if track then
		local minRate = if usingGait and gaitCfg then gaitCfg.MinPlaybackRate else 0.15
		local maxRate = if track == item.walkTrack and running
			then 2.5
			elseif usingGait and gaitCfg then gaitCfg.MaxPlaybackRate
			else 1.2
		local rate = math.clamp(speed / math.max(cadence, 0.5), minRate, maxRate)
		if track.IsPlaying then
			track:AdjustSpeed(rate)
		else
			track:Play(if usingGait then fadeSeconds else Config.Npc.Movement.MotionFadeSeconds, 1, rate)
			if usingGait and item.gaitPhase and track.Length > 0 then
				track.TimePosition = math.clamp(item.gaitPhase, 0, 0.99) * track.Length
				item.gaitPhase = nil
			end
		end
	end
end

local function LoadTrack(animator: Animator, asset: string?, priority: Enum.AnimationPriority): AnimationTrack?
	if not asset or asset == "" then return nil end
	local animation = Instance.new("Animation")
	animation.AnimationId = asset
	local ok, track = pcall(function(): AnimationTrack return animator:LoadAnimation(animation) end)
	animation:Destroy()
	if not ok then return nil end
	track.Looped, track.Priority = true, priority
	return track
end

local function ClearPoi(item: Types.Item, now: number?, applyCooldown: boolean?): ()
	if item.poiId then
		Life.Clear(item)
		item.lastPoiId = item.poiId
		item.poiId = nil
	end
	item.poiLookDir = nil
	if crowd then
		crowd:ReleasePoi(item.id, now, applyCooldown)
	end
end

function NPC.ResetCrowd(): ()
	if crowd then
		crowd:Reset()
	end
end

function NPC.RemovePlayerMemory(items: { [string]: Types.Item }, userId: number): ()
	if userId <= 0 then
		return
	end
	for _, item in items do
		Life.RemovePlayerMemory(item, userId)
	end
end

local function IsPlayerHoldingWeapon(player: Player): boolean
	local character = player.Character
	local tool = if character then character:FindFirstChildOfClass("Tool") else nil
	if not tool then
		return false
	end
	return GameData.GetWeaponLevelByModel(tool.Name) ~= nil
end

function NPC.StopMotion(item: Types.Item, keepStagger: boolean?): ()
	if crowd and item.microEventId then
		crowd:ReleaseMicroEvent(item, nil, item.microEventId, item.microEventGen, workspace:GetServerTimeNow(), item.microEventPhase == "Active")
	end
	Life.Clear(item)
	if item.pushConnection then item.pushConnection:Disconnect(); item.pushConnection = nil end
	StopTrack(item.walkTrack)
	StopTrack(item.gaitTrack)
	StopTrack(item.idleTrack)
	StopRun(item)
	StopNightTracks(item)
	if not keepStagger then StopTrack(item.staggerTrack, Config.Npc.Movement.HitStaggerFade or Config.Npc.Movement.MotionFadeSeconds) end
	if item.location ~= "Street" or item.hits >= Config.Npc.Street.StunHits then
		if item.tracks then
			for _,track in item.tracks do track:Destroy() end
			item.tracks=nil
		end
		item.freezeUntil = nil
		item.freezeFactor = nil
		Life.ClearAllPlayerMemory(item)
		SetTunnelProtected(item, false)
	end
	item.staggerEnds = nil
	item.fleeUntil = nil
	item.fleeHeading = nil
	item.panicUntil = nil
	item.panicHeading = nil
	item.walkTarget = nil
	item.tunnelApproachTarget = nil
	item.tunnelTarget = nil
	item.tunnelPhaseStartedAt = nil
	item.stuckAnchor = nil
	item.stuckSince = nil
	item.runRequestedAt = nil
	if crowd then
		crowd:RemoveAgent(item.id)
	end
	item.poiId = nil
	item.poiLookDir = nil
	item.model:SetAttribute("StreetLookStarted", nil)
	item.model:SetAttribute("StreetGlanceStarted", nil)
end

export type SpawnOptions = {
	fromTunnel: boolean?,
	side: Scene.TunnelSide?,
	quality: number?,
	nearPosition: Vector3?,
}

local function IsSpawnOccupied(candidate: Vector3, items: { [string]: Types.Item }, minSpacing: number, overlap: OverlapParams): boolean
	for _, item in items do
		if item.model.PrimaryPart and (item.model.PrimaryPart.Position - candidate).Magnitude < minSpacing then
			return true
		end
	end
	return #workspace:GetPartBoundsInBox(CFrame.new(candidate + Vector3.new(0, 3, 0)), Vector3.new(3, 5.5, 3), overlap) > 0
end

function NPC.Spawn(runtime: Folder, items: { [string]: Types.Item }, options: SpawnOptions?): Types.Item?
	local point: Vector3? = nil
	local entryPortal: Vector3? = nil
	local entrySide: Scene.TunnelSide = if options and options.side then options.side elseif random:NextNumber() < 0.5 then "East" else "West"
	local useTunnel = if options and options.fromTunnel ~= nil then options.fromTunnel else true
	local overlap = OverlapParams.new()
	overlap.FilterType = Enum.RaycastFilterType.Exclude
	overlap.FilterDescendantsInstances = { Scene.Deck, runtime }
	overlap.MaxParts = 1
	overlap.RespectCanCollide = true

	if useTunnel and Scene.HasStreetTunnels() then
		local firstSide: Scene.TunnelSide = entrySide
		local otherSide: Scene.TunnelSide = if firstSide == "East" then "West" else "East"
		for attemptSide = 1, 2 do
			local side: Scene.TunnelSide = if attemptSide == 1 then firstSide else otherSide
			for _ = 1, 8 do
				local spawnPos, portalPos = Scene.SampleTunnelSpawn(side, random, lastTunnelSpawnZ[side])
				if not IsSpawnOccupied(spawnPos, items, 4.5, overlap) then
					point = spawnPos
					entryPortal = portalPos
					entrySide = side
					break
				end
			end
			if point then
				break
			end
		end
		if not point then
			return nil
		end
	else
		if options and options.nearPosition then
			local origin = options.nearPosition
			for _ = 1, 16 do
				local angle = random:NextNumber(0, math.pi * 2)
				local radius = random:NextNumber(5, 16)
				local probe = origin + Vector3.new(math.cos(angle) * radius, 0, math.sin(angle) * radius)
				local clamped = Scene.ClampToStreetWalkZones(probe)
				local candidate = if clamped then Scene.StreetFloor(clamped) else nil
				if candidate and Scene.IsInStreetWalkZones(candidate) and not IsSpawnOccupied(candidate, items, 4, overlap) then
					point = candidate
					break
				end
			end
		end
		if not point then
			local preferredSpacing = Config.Npc.Rvo.TargetMinSpacing or 7
			for attempt = 1, 24 do
				local candidate = Scene.StreetFloor(Scene.StreetPoint(random))
				if not candidate then continue end
				local minSpacing = if attempt <= 16 then preferredSpacing else 5
				if not IsSpawnOccupied(candidate, items, minSpacing, overlap) then
					point = candidate
					break
				end
			end
		end
		if not point then
			return nil
		end
	end

	local spawnPoint = assert(point)
	local exitSide: Scene.TunnelSide = if entrySide == "East" then "West" else "East"
	local fromTunnel = useTunnel and entryPortal ~= nil
	if fromTunnel then
		lastTunnelSpawnZ[entrySide] = spawnPoint.Z
	end
	local bodyConfig = if options and options.quality ~= nil
		then GameData.GetWhiteBodyById(options.quality)
		else GameData.RollWhiteBody(random)
	local model = ModelTemplates.WaitCharacter(bodyConfig.model):Clone()
	local id = HttpService:GenerateGUID(false)
	model.Name = "WhiteNPC"
	model:SetAttribute("ItemId", id)
	model:SetAttribute("Quality", bodyConfig.id)
	model:SetAttribute("GroundPresentation", Physics.GroundRootEnabled)
	if fromTunnel then
		local portalVec = Flat(assert(entryPortal) - spawnPoint)
		local facingDir = if portalVec.Magnitude > 0.01 then portalVec.Unit else Vector3.new(if entrySide == "East" then -1 else 1, 0, 0)
		model:PivotTo(CFrame.lookAlong(spawnPoint + Vector3.yAxis * RootHeight, facingDir))
	else
		model:PivotTo(CFrame.new(spawnPoint + Vector3.yAxis * RootHeight))
	end
	model.Parent = runtime
	Ragdoll.Setup(model)
	Ragdoll.SetMode(model, "Walking")
	local minStops = Config.Npc.Street.StrollStopsMin or 1
	local maxStops = math.max(minStops, Config.Npc.Street.StrollStopsMax or 3)
	local speedVariance = Config.Npc.Movement.StrollSpeedVariance or 0.12
	local speedScale = if speedVariance > 0 then 1 + random:NextNumber(-speedVariance, speedVariance) else 1
	local item: Types.Item = {
		id = id,
		kind = "Body",
		stage = "Unpainted",
		location = "Street",
		version = 1,
		model = model,
		holder = nil,
		quality = bodyConfig.id,
		hits = 0,
		hp = bodyConfig.maxHp,
		maxHp = bodyConfig.maxHp,
		covered = {},
		strokes = {},
		strokePoints = 0,
		area = 0,
		totalArea = Surface.Total(model),
		progress = 0,
		paintSeconds = 0,
		streetSlot = true,
		streetPhase = if fromTunnel then "Entering" else "Strolling",
		entryTunnel = entrySide,
		exitTunnel = exitSide,
		strollStopsRemaining = random:NextInteger(minStops, maxStops),
		tunnelTarget = entryPortal,
		tunnelPhaseStartedAt = if fromTunnel then workspace:GetServerTimeNow() else nil,
		tunnelProtected = fromTunnel,
		strollSpeedScale = speedScale,
		nextWalk = 0,
		streetSafePoint = entryPortal or spawnPoint,
		carryWeld = nil,
		walkTrack = nil,
	}
	Life.Clear(item)
	Life.Set(item,"InjuryTier","Healthy")
	local nowSpawn = workspace:GetServerTimeNow()
	local temper = random:NextInteger(1,6)
	item.temper = temper
	local gaitCfg = Config.Npc.Gait
	local expr = Rules.PickExpressiveness(
		random:NextNumber(),
		if gaitCfg then gaitCfg.NaturalWeight else nil,
		if gaitCfg then gaitCfg.ExpressiveWeight else nil,
		if gaitCfg then gaitCfg.ExaggeratedWeight else nil
	)
	local purpose = Rules.PickTripPurpose(random:NextNumber())
	local gait = Rules.PickGaitForTemper(temper, random:NextNumber(), purpose)
	local gaitPct = random:NextNumber()
	local tripMax = if Config.Npc.Trip then Config.Npc.Trip.MaxDurationSeconds else 55
	item.expressiveness = expr
	item.tripPurpose = purpose
	item.gaitPercentile = gaitPct
	item.gaitPhase = random:NextNumber()
	item.tripDeadline = nowSpawn + tripMax
	item.tripRetries = 0
	item.visitedPois = {}
	item.gait = gait
	Life.Set(item, "StreetTemper", temper)
	Life.Set(item, "GaitKey", gait)
	Life.Set(item, "Expressiveness", expr)
	Life.Set(item, "TripPurpose", purpose)
	model:SetAttribute("TunnelProtected", fromTunnel)
	local humanoid = model:FindFirstChildOfClass("Humanoid")
	assert(humanoid)
	local animator = humanoid:FindFirstChildOfClass("Animator") or Instance.new("Animator")
	if not animator.Parent then animator.Parent = humanoid end
	item.walkTrack = LoadTrack(animator, Config.Assets.Animations.R15.Walk, Enum.AnimationPriority.Movement)
	item.runTrack = LoadTrack(animator, Config.Assets.Animations.R15.Run, Enum.AnimationPriority.Movement)
	item.idleTrack = LoadTrack(animator, Config.Assets.Animations.R15.Idle, Enum.AnimationPriority.Idle)
	item.staggerTrack = LoadTrack(animator, Config.Assets.Animations.R15.HitStagger, Enum.AnimationPriority.Action)
	SetMotion(item, if fromTunnel then "Walking" else "Idle")
	return item
end

local function MoveTo(item: Types.Item, humanoid: Humanoid, target: Vector3): ()
	item.walkTarget = target
	humanoid:MoveTo(target)
end

local function FallbackFleeTarget(position: Vector3, heading: Vector3): (Vector3?, Vector3)
	for _, degrees in FleeAngles do
		local direction = CFrame.Angles(0, math.rad(degrees), 0):VectorToWorldSpace(heading)
		for _, distance in FleeDistances do
			local desired = position + direction * distance - Vector3.yAxis * RootHeight
			local target = Scene.StreetRoute(position, desired)
			if target then return target, direction end
		end
	end
	return nil, heading
end

local function PlanFleeTarget(item: Types.Item, position: Vector3, heading: Vector3, items: { [string]: Types.Item }?): (Vector3?, Vector3)
	if crowd and items then
		return crowd:ChooseFleeTarget(item.id, position, heading, items, random, Scene.StreetRoute)
	end
	return FallbackFleeTarget(position, heading)
end

local function Recover(item: Types.Item, root: BasePart, humanoid: Humanoid, now: number): ()
	local position = root.Position
	local target = Scene.ClampToStreetWalkZones(position) or item.streetSafePoint
	if not target then
		target = Scene.StreetFloor(Scene.StreetPoint(random))
	end
	if not target then
		humanoid:MoveTo(position)
		return
	end
	if Scene.IsInStreetWalkZones(position, RecoveryTolerance) and Scene.StreetRoute(position, target, true) then
		MoveTo(item, humanoid, target)
		return
	end
	humanoid:MoveTo(position)
	item.model:PivotTo(CFrame.new(target + Vector3.yAxis * RootHeight) * root.CFrame.Rotation)
	root.AssemblyLinearVelocity = Vector3.zero
	item.nextWalk = now
	item.walkTarget = nil
	item.stuckAnchor = nil
	item.stuckSince = nil
end

local function FaceDirection(model: Model, root: BasePart, dir: Vector3): ()
	local flat = Flat(dir)
	if flat.Magnitude <= 0.01 then return end
	local targetFrame = CFrame.lookAlong(root.Position, flat.Unit)
	model:PivotTo(targetFrame)
end

local function NearestWalkerDist(item: Types.Item, position: Vector3, items: { [string]: Types.Item }?): number
	if not items then return math.huge end
	local minDist = math.huge
	for otherId, other in items do
		if otherId ~= item.id and other.kind == "Body" and other.location == "Street" and other.hits < Config.Npc.Street.StunHits then
			local otherRoot = other.model.PrimaryPart
			if otherRoot then
				local d = Flat(otherRoot.Position - position).Magnitude
				if d < minDist then minDist = d end
			end
		end
	end
	return minDist
end

local function CheckStuck(item: Types.Item, position: Vector3, now: number): boolean
	if not item.walkTarget then
		item.stuckAnchor = nil
		item.stuckSince = nil
		return false
	end
	local anchor = item.stuckAnchor
	if not anchor or not item.stuckSince then
		item.stuckAnchor = position
		item.stuckSince = now
		return false
	end
	if Flat(position - anchor).Magnitude >= StuckCheckDistance then
		item.blockedCount=0
		item.stuckAnchor = position
		item.stuckSince = now
		return false
	end
	local stuckLimit = Config.Npc.Rvo.StuckSeconds or 1.2
	if now - item.stuckSince >= stuckLimit then
		item.stuckAnchor = position
		item.stuckSince = now
		return true
	end
	return false
end

local function BeginExiting(item: Types.Item, position: Vector3, side: Scene.TunnelSide, now: number): ()
	ClearPoi(item, now, false)
	local approachPos, deepExitPos = Scene.SampleTunnelExit(side, position.Z, random)
	item.streetPhase = "Exiting"
	item.exitTunnel = side
	item.tunnelApproachTarget = approachPos
	item.tunnelTarget = deepExitPos
	item.tunnelPhaseStartedAt = now
	item.walkTarget = approachPos
	item.stuckAnchor = position
	item.stuckSince = now
end

local function DriveTunnelCorridor(
	item: Types.Item,
	humanoid: Humanoid,
	target: Vector3,
	moveSpeed: number,
	actualSpeed: number,
	running: boolean,
	now: number
): ()
	humanoid.WalkSpeed = moveSpeed
	MoveTo(item, humanoid, target)
	SetMotion(item, if running then "Fleeing" else "Walking")
	PlayLocomotion(item, math.max(actualSpeed, moveSpeed * 0.8), running, now)
end

local function hold(item:Types.Item,root:BasePart,humanoid:Humanoid):StreetCrowd.AgentGoal
	humanoid:MoveTo(root.Position)
	humanoid.WalkSpeed=0
	SetMotion(item,"LookAround")
	return {position=root.Position,velocity=Vector3.zero,target=root.Position,desiredSpeed=0,maxSpeed=0,priority=0.25,elevation=root.Position.Y-RootHeight,moving=false}
end

-- 同时验证两条平行路线；只走一段，任何一侧失去净空便解散。
local function WalkTogether(i:Types.Item,peer:Types.Item,now:number):boolean
	local a,b=i.model.PrimaryPart,peer.model.PrimaryPart
	if not a or not b or not Config.Npc.Social.WalkPairEnabled or Life.Night() or random:NextNumber()>=Config.Npc.Social.WalkPairChance then return false end
	local side=Flat(b.Position-a.Position)
	if side.Magnitude<3.6 or side.Magnitude>4.6 then return false end
	local forward=side.Unit:Cross(Vector3.yAxis)*12
	local middle=(a.Position+b.Position)*0.5+forward-Vector3.yAxis*RootHeight
	local ta=Scene.StreetRoute(a.Position,middle-side.Unit*1.9)
	local tb=Scene.StreetRoute(b.Position,middle+side.Unit*1.9)
	if not ta or not tb or Scene.IsInTunnelProtectedZone(ta) or Scene.IsInTunnelProtectedZone(tb) then return false end
	i.pairPoint,peer.pairPoint=ta,tb
	for _,actor in {i,peer} do
		actor.pairUntil=now+6
		actor.walkTarget=nil
		Life.Action(actor,"WalkPair","",now)
	end
	return true
end

local function PlanAgent(item: Types.Item, items: { [string]: Types.Item }?, now: number): (StreetCrowd.AgentGoal?, boolean, boolean)
	if item.location ~= "Street" or item.hits >= Config.Npc.Street.StunHits then
		if item.pair or item.poiId or item.behavior then NPC.StopMotion(item) end
		return nil, false, false
	end
	local root = item.model.PrimaryPart
	local humanoid = item.model:FindFirstChildOfClass("Humanoid")
	if not root or not humanoid or not item.model.Parent then
		NPC.StopMotion(item)
		return nil, false, false
	end
	local action=item.actionTrack
	if action then Life.Set(item,"HasStreetTrack",action.IsPlaying and action.Length>0) end
	if item.staggerEnds then
		if now < item.staggerEnds then return nil, false, false end
		if item.variant=="SurpriseRise" then
			if item.actionTrack then item.actionTrack:Stop(0.05) end
			item.variant,item.behavior,item.actionTrack=nil,nil,nil
			Life.Set(item,"BehaviorVariant","")
		end
		item.staggerEnds = nil
		if item.pushConnection then
			item.pushConnection:Disconnect()
			item.pushConnection = nil
			root.AssemblyLinearVelocity = Vector3.yAxis * root.AssemblyLinearVelocity.Y
		end
	end

	local position = root.Position
	local velocity = Flat(root.AssemblyLinearVelocity)
	local speed = velocity.Magnitude
	SetTunnelProtected(item, Scene.IsInTunnelProtectedZone(position))

	local fleeing = item.fleeUntil ~= nil and now < item.fleeUntil
	if not fleeing and item.fleeUntil then
		item.alertUntil = math.max(item.alertUntil or 0,now+4)
		Life.Clear(item)
		if item.injury=="Limping" and item.strollStopsRemaining and random:NextNumber()<0.5 then item.strollStopsRemaining=math.min(2,item.strollStopsRemaining) end
		item.fleeUntil, item.fleeHeading, item.walkTarget = nil, nil, nil
		item.stuckAnchor, item.stuckSince = nil, nil
		humanoid:MoveTo(position)
		item.nextWalk = 0
	end

	local panicking = not fleeing and item.panicUntil ~= nil and now < item.panicUntil
	if not panicking and item.panicUntil then
		item.alertUntil = math.max(item.alertUntil or 0,now+4)
		Life.Clear(item)
		item.panicUntil, item.panicHeading = nil, nil
		if not fleeing and item.streetPhase ~= "Exiting" then
			item.walkTarget = nil
			item.stuckAnchor, item.stuckSince = nil, nil
			humanoid:MoveTo(position)
			item.nextWalk = 0
		end
	end

	local escaping = fleeing or panicking
	if item.waveUntil and (now>=item.waveUntil or now>=item.nextWalk or (item.walkTarget and Flat(item.walkTarget-position).Magnitude<=WaypointRadius) or item.tunnelProtected or Life.Night()) then Life.Clear(item) end
	local witness=item.witnessId
	if witness then
		local victim=items and items[witness]
		local body=victim and victim.model.PrimaryPart
		local watching=item.behavior=="WitnessDowned"
		local pending=item.reaction=="Witness"
		local close=body and Flat(body.Position-position).Magnitude<=Config.Npc.Reaction.ImmediatePanicDistance
		if not body or not victim or victim.location~="Street" or not body.Parent or now>=(item.witnessUntil or 0) or close or item.tunnelProtected or fleeing then
			Life.Clear(item)
			if watching then item.nextWalk=now end
			if pending or (watching and close and victim and victim.location=="Street") then
				item.reaction="Panic"
				item.panicUntil=item.panicUntil or now+Config.Npc.Rvo.PanicDurationMin
				panicking,escaping=true,true
			elseif watching and body then
				SetMotion(item,"Idle")
				local away=Flat(position-body.Position)
				local target=Scene.StreetRoute(position,position+away.Unit*6-Vector3.yAxis*RootHeight)
				item.walkTarget=target
				item.nextWalk=if target then now+4 else now
			end
		elseif pending or watching then
			if now>=(item.reactAt or 0) then
				if pending and not item.behavior then Life.Action(item,"WitnessDowned","WitnessStepBack",now) end
				Life.Set(item,"ReactionKind","Witness")
				Life.Set(item,"LookTargetId","Item:"..witness)
			end
			return hold(item,root,humanoid),false,false
		end
	end
	Life.Sense(item, root, items, now, escaping, IsPlayerHoldingWeapon)
	if not escaping and item.behavior=="IdleAction" and item.variant=="InspectShop" and now<item.nextWalk then return hold(item,root,humanoid),false,false end
	if not escaping and item.pendingYieldFrom and item.streetPhase == "Strolling" and not item.poiId and not item.pair and not item.microEventId and not item.behavior then
		local yieldFrom = item.pendingYieldFrom
		item.pendingYieldFrom = nil
		local memCfg = Config.Npc.Memory
		local forward = Flat(if item.walkTarget then item.walkTarget - position else root.CFrame.LookVector)
		local toPlayer = Flat(yieldFrom - position)
		if forward.Magnitude > 0.05 and toPlayer.Magnitude > 0.05 then
			local fUnit = forward.Unit
			local side = Rules.EvaluateYieldSide(fUnit.X, fUnit.Z, toPlayer.X, toPlayer.Z)
			local right = Vector3.new(-fUnit.Z, 0, fUnit.X)
			local offset = if memCfg then memCfg.YieldOffset else 2.0
			local candidate = position + fUnit * 3.0 + right * (side * offset) - Vector3.yAxis * RootHeight
			local routed = Scene.StreetRoute(position, candidate)
			if routed then
				item.walkTarget = routed
				item.streetSafePoint = routed
				item.nextWalk = math.max(item.nextWalk, now + 2.5)
			end
		end
	end
	local baseMoveSpeed = if fleeing then Config.Npc.Movement.FleeSpeed * (if item.injury == "Limping" then Config.Npc.Injury.LimpSpeedScale else 1) elseif panicking then (Config.Npc.Rvo.PanicSpeed or 11.0) else GetStrollSpeed(item)
	local desiredMoveSpeed = ApplyFreezeSpeed(item, baseMoveSpeed, now)

	if item.streetPhase == "Entering" then
		if fleeing then
			item.streetPhase = "Strolling"
			item.tunnelApproachTarget = nil
			item.tunnelTarget = nil
			item.tunnelPhaseStartedAt = nil
		else
			item.panicUntil = nil
			item.panicHeading = nil
			local entryTarget = item.tunnelTarget
			local entryTimeout = Config.Npc.Street.TunnelDespawnTimeout or 18.0
			local enteredStreet = Scene.IsInStreetWalkZones(position)
				or not entryTarget
				or Flat(entryTarget - position).Magnitude <= TunnelArriveRadius
				or now - (item.tunnelPhaseStartedAt or now) >= entryTimeout
			if enteredStreet then
				item.streetPhase = "Strolling"
				item.tunnelTarget = nil
				item.tunnelPhaseStartedAt = nil
				item.stuckAnchor = nil
				item.stuckSince = nil
				local forwardDirX = if item.entryTunnel == "East" then -1 else 1
				local forwardDest = Scene.SampleForwardStreetPoint(position, forwardDirX, random)
				if forwardDest then
					item.walkTarget = forwardDest
					item.streetSafePoint = forwardDest
					item.stuckAnchor = position
					item.stuckSince = now
					local travelDist = Flat(forwardDest - position).Magnitude
					local travelBudget = travelDist / math.max(GetStrollSpeed(item), 1) + 4.0
					item.nextWalk = now + math.clamp(travelBudget, 4.0, 32.0)
				else
					item.walkTarget = nil
					item.nextWalk = 0
					item.streetSafePoint = Scene.ClampToStreetWalkZones(position) or position
				end
				if random:NextNumber() < (Config.Npc.Movement.TunnelExitGlanceChance or 0.45) then
					item.model:SetAttribute("StreetGlanceStarted", if random:NextNumber() < 0.5 then -now else now)
				end
			else
				DriveTunnelCorridor(item, humanoid, assert(entryTarget), desiredMoveSpeed, speed, false, now)
				return nil, false, false
			end
		end
	end

	if fleeing then
		if item.streetPhase == "Exiting" then
			item.streetPhase = "Strolling"
			item.strollStopsRemaining = 0
			item.tunnelApproachTarget = nil
			item.tunnelTarget = nil
			item.tunnelPhaseStartedAt = nil
		end
	elseif panicking and item.streetPhase ~= "Exiting" and Scene.HasStreetTunnels() then
		BeginExiting(item, position, Scene.NearestTunnelSide(position), now)
	end

	if not fleeing and item.streetPhase == "Exiting" then
		ClearPoi(item, now, false)
		local approachTarget = item.tunnelApproachTarget
		if approachTarget then
			local distToMouth = Flat(approachTarget - position).Magnitude
			local stuckNearMouth = distToMouth <= 12.0 and CheckStuck(item, position, now)
			local alignedForEntry = item.exitTunnel ~= nil and Scene.IsAlignedForTunnelEntry(item.exitTunnel, position)
			if distToMouth <= 3.5 or not Scene.IsInStreetWalkZones(position) or stuckNearMouth or alignedForEntry then
				item.tunnelApproachTarget = nil
				item.tunnelPhaseStartedAt = now
				item.stuckAnchor = nil
				item.stuckSince = nil
			else
				if CheckStuck(item, position, now) then
					item.stuckAnchor = position
					item.stuckSince = now
				end
				SetMotion(item, if panicking then "Fleeing" else "Walking")
				item.walkTarget = approachTarget
				return {
					position = position,
					velocity = velocity,
					target = approachTarget,
					desiredSpeed = desiredMoveSpeed,
					maxSpeed = desiredMoveSpeed,
					priority = if panicking then 0.70 else 0.55,
					elevation = position.Y - RootHeight,
					moving = true,
				}, panicking, false
			end
		end
		local exitTarget = item.tunnelTarget
		local exitRadius = Config.Npc.Street.TunnelExitArriveRadius or 2.6
		local exitTimeout = Config.Npc.Street.TunnelDespawnTimeout or 18.0
		if not exitTarget
			or Flat(exitTarget - position).Magnitude <= exitRadius
			or now - (item.tunnelPhaseStartedAt or now) >= exitTimeout
		then
			return nil, false, true
		end
		DriveTunnelCorridor(item, humanoid, exitTarget, desiredMoveSpeed, speed, panicking, now)
		return nil, false, false
	end

	if not Scene.IsInStreetWalkZones(position) then
		ClearPoi(item, now, false)
		humanoid.WalkSpeed = desiredMoveSpeed
		SetMotion(item, if escaping then "Fleeing" else "Walking")
		Recover(item, root, humanoid, now)
		PlayLocomotion(item, speed, escaping, now)
		return nil, false, false
	end

	local arriveRadius = if item.poiId then PoiArriveRadius else WaypointRadius
	local target = item.walkTarget
	local arrived = target ~= nil and Flat(target - position).Magnitude <= arriveRadius
	if not arrived and target and not escaping and item.motionState ~= "LookAround" and CheckStuck(item, position, now) then
		arrived = true
		item.tripRetries = (item.tripRetries or 0) + 1
		ClearPoi(item, now, false)
		item.walkTarget = nil
	elseif escaping and target and CheckStuck(item, position, now) then
		if Config.Npc.Injury.CowerEnabled and fleeing and not item.cowered and not item.tunnelProtected and not item.freezeUntil then
			item.blockedCount=(item.blockedCount or 0)+1
			if (item.blockedCount or 0)>=2 and speed<0.25 then
				for _,player in game:GetService("Players"):GetPlayers() do
					local character=player.Character
					local weapon=character and character:FindFirstChildOfClass("Tool")
					local playerRoot=character and character.PrimaryPart
					if playerRoot and (playerRoot.Position-position).Magnitude<=7 and weapon and GameData.GetWeaponLevelByModel(weapon.Name) then
						item.cowered,item.cowerUntil=true,now+0.75
						Life.Action(item,"Cower","CowerLoop",now)
						break
					end
				end
			end
		end
		item.nextWalk = now
	end

	if escaping then
		ClearPoi(item, now, false)
		if item.cowerUntil then
			if now<item.cowerUntil and not item.freezeUntil then return hold(item,root,humanoid),true,false end
			item.cowerUntil=nil
			Life.Action(item,"None","",now)
			item.nextWalk=now
		end
		SetMotion(item, "Fleeing")
		if now >= item.nextWalk or arrived or not item.walkTarget then
			local heading = (if fleeing then item.fleeHeading else item.panicHeading) or Flat(root.CFrame.LookVector)
			if heading.Magnitude <= 0.01 then heading = Vector3.xAxis else heading = heading.Unit end
			local destination, nextHeading = PlanFleeTarget(item, position, heading, items)
			if fleeing then
				item.fleeHeading = nextHeading
			else
				item.panicHeading = nextHeading
			end
			item.nextWalk = now + Config.Npc.Movement.FleeReplanSeconds
			if destination then
				item.walkTarget = destination
				item.streetSafePoint = destination
				if not items then
					MoveTo(item, humanoid, destination)
				end
			else
				item.walkTarget = nil
				humanoid:MoveTo(position)
			end
		end
		if item.walkTarget then
			return {
				position = position,
				velocity = velocity,
				target = item.walkTarget,
				desiredSpeed = desiredMoveSpeed,
				maxSpeed = desiredMoveSpeed,
				priority = if fleeing then 0.85 else 0.70,
				elevation = position.Y - RootHeight,
				moving = true,
			}, true, false
		end
		humanoid.WalkSpeed = desiredMoveSpeed
		if speed > Config.Npc.Movement.WalkExitSpeed then
			PlayLocomotion(item, speed, true, now)
		else
			StopTrack(item.walkTrack)
			StopTrack(item.gaitTrack)
			StopNightMoveTracks(item)
			StopRun(item)
		end
		return nil, false, false
	end

	local isNightNow = Life.Night()
	if isNightNow and (item.microEventId ~= nil or item.pair ~= nil or item.poiId ~= nil
		or (item.behavior == "IdleAction" and item.variant ~= "LookAround")
		or item.behavior == "Inspect" or item.behavior == "Sit"
		or item.behavior == "Lean" or item.behavior == "InteractProp"
		or item.behavior == "Chat") then
		if crowd and item.microEventId then
			crowd:ReleaseMicroEvent(item, items, item.microEventId, item.microEventGen, now, item.microEventPhase == "Active")
		end
		if item.poiId then
			ClearPoi(item, now, false)
		end
		if item.pair or item.behavior then
			Life.Clear(item)
		end
		item.walkTarget = nil
		item.nextWalk = now
		SetMotion(item, "Idle")
	end

	if not escaping and item.microEventId then
		local peerItem = item.pair
		local otherRoot = if peerItem then peerItem.model.PrimaryPart else nil
		if item.microEventPhase == "Reserved" and item.pairPoint then
			if Flat(item.pairPoint - position).Magnitude > 0.35 then
				SetMotion(item, "Walking")
				return {
					position = position,
					velocity = velocity,
					target = item.pairPoint,
					desiredSpeed = desiredMoveSpeed,
					maxSpeed = desiredMoveSpeed,
					priority = 0.5,
					elevation = position.Y - RootHeight,
					moving = true,
				}, false, false
			end
			if otherRoot then
				FaceDirection(item.model, root, Flat(otherRoot.Position - position))
			end
			return hold(item, root, humanoid), false, false
		elseif item.pairKeepPoi and item.poiKind == "Sit" and item.alignFrom and item.poiAlign then
			local blend = (now - (item.alignStart or now)) / 0.4
			root.CFrame = item.alignFrom:Lerp(item.poiAlign, math.clamp(blend, 0, 1))
			if peerItem and otherRoot then
				Life.Set(item, "LookTargetId", "Item:" .. peerItem.id)
			end
			return hold(item, root, humanoid), false, false
		elseif item.pairKeepPoi and item.poiKind == "InteractProp" then
			return hold(item, root, humanoid), false, false
		else
			if otherRoot then
				FaceDirection(item.model, root, Flat(otherRoot.Position - position))
			end
			return hold(item, root, humanoid), false, false
		end
	end
	local peer=item.pair
	if peer then
		if item.behavior=="Chat" and now>=(item.pairUntil or 0) and peer.pair==item and not peer.tunnelProtected and not item.tunnelProtected then
			WalkTogether(item,peer,now)
		end
		local dest,other= item.pairPoint,peer.model.PrimaryPart
		local walking=item.behavior=="WalkPair"
		local split=walking and (not other or not dest or not Rules.PairWalk(Config.Npc.Social.WalkPairEnabled,Life.Night(),
			Flat(other.Position-position).Magnitude,item.tunnelProtected==true,Scene.IsInStreetWalkZones(position,-1.8))
			or Flat(dest-position).Magnitude<1.1)
		if split or not dest or not other or not items or items[peer.id]~=peer or peer.pair~=item or peer.location~="Street" or not peer.model.Parent
			or Life.Night() or item.tunnelProtected or peer.tunnelProtected or now>=(item.pairUntil or 0) then
			Life.Clear(item)
			item.nextWalk=now
		elseif Flat(dest-position).Magnitude>0.35 and item.behavior~="Chat" then
			SetMotion(item,"Walking")
			return {position=position,velocity=velocity,target=dest,desiredSpeed=desiredMoveSpeed,maxSpeed=desiredMoveSpeed,
				priority=0.5,elevation=position.Y-RootHeight,moving=true},false,false
		else
			if not item.behavior and peer.pairPoint and Flat(peer.pairPoint-other.Position).Magnitude<=0.35
				and math.abs(Flat(other.Position-position).Magnitude-4)<=0.2 then
				local ending=now+random:NextNumber(5,8)
				item.pairUntil,peer.pairUntil=ending,ending
				for _,actor in {item,peer} do
					Life.Action(actor,"Chat","SocialChat",now)
					if actor.pairRole=="Lead" then Life.Say(actor,"Chat",now) else actor.replyAt=now+1.2 end
				end
			end
			if item.replyAt and now>=item.replyAt then Life.Say(item,"ChatReply",now) item.replyAt=nil end
			FaceDirection(item.model,root,Flat(other.Position-position))
			return hold(item,root,humanoid),false,false
		end
	end
	local night = Life.Night()
	if night and item.variant=="IdleStretch" then item.nextWalk=now end
	if item.poiId and night and item.poiNight==false and not item.exitAt then
		item.nextWalk=math.min(item.nextWalk,now+(if item.alignFrom then random:NextNumber(0.3,1) else 0))
		if not item.alignFrom then arrived=false end
	end
	if item.alignFrom and item.poiAlign then
		if now>=item.nextWalk and not item.exitAt then
			item.exitAt=now
			item.nextWalk=now+0.4
			Life.Action(item,item.poiKind or "Sit",if item.poiKind=="Sit" then "SitExit" else "",now)
		end
		local blend = if item.exitAt then 1-(now-item.exitAt)/0.4 else (now-(item.alignStart or now))/0.4
		root.CFrame=item.alignFrom:Lerp(item.poiAlign,math.clamp(blend,0,1))
		if blend>=1 and item.variant=="SitEnter" then Life.Action(item,"Sit","SitBench",now) end
	end
	if item.poiId and item.motionState~="LookAround" and (now>=item.nextWalk or (arrived and (not items or not crowd
		or not Rules.Owns(crowd.poiOccupant[item.poiId],item.id,item.poiGeneration,item.generation)
		or not item.walkTarget or not Scene.StreetRoute(position,item.walkTarget)
		or not StreetCrowd.Free(item.walkTarget,item.id,items,item.poiId)
		or (item.poiAlign and not StreetCrowd.Free(item.poiAlign.Position,item.id,items,item.poiId))))) then
		ClearPoi(item,now,false)
		item.walkTarget=nil
		item.nextWalk=now
		arrived=false
	end
	if Config.Npc.Social.ChainEnabled and not night and now>=item.nextWalk and item.behavior=="Inspect" and not item.chained and (item.alertUntil or 0)<=now then
		item.chained=true
		item.nextWalk=now+1.8
		Life.Action(item,"IdleAction","IdleAdjustCoat",now)
	end
	if now >= item.nextWalk or arrived then
		if arrived and item.poiId and item.motionState ~= "LookAround" then
			local lookDir = item.poiLookDir
			item.walkTarget = nil
			item.stuckAnchor, item.stuckSince = nil, nil
			humanoid:MoveTo(position)
			if lookDir then
				FaceDirection(item.model, root, lookDir)
			end
			local poiMin = item.poiMin or Config.Npc.Rvo.PoiDurationMin or 2.5
			local poiMax = item.poiMax or Config.Npc.Rvo.PoiDurationMax or 4.5
			item.nextWalk = now + random:NextNumber(poiMin, poiMax)
			local kind=item.poiKind or "Inspect"
			if item.poiAlign then
				item.alignFrom,item.alignStart=root.CFrame,now
				root.Anchored=true
			end
			Life.Action(item,kind,if kind=="Sit" then "SitEnter" elseif kind=="Lean" then "LeanWall" elseif kind=="InteractProp" then "InteractVending" else "InspectShop",now)
			if kind=="Inspect" and random:NextNumber()<0.35 then Life.Say(item,"Inspect",now) end
			item.model:SetAttribute("StreetLookStarted", if random:NextNumber() < 0.5 then -now else now)
			SetMotion(item, "LookAround")
			return {
				position = position,
				velocity = velocity,
				target = position,
				desiredSpeed = 0,
				maxSpeed = 1.6,
				priority = 0.25,
				elevation = position.Y - RootHeight,
				moving = false,
			}, false, false
		end

		local wasPaused=item.motionState=="LookAround"
		local completedStop = item.motionState == "LookAround" or arrived or (target ~= nil and item.nextWalk > 0)
		if item.motionState == "LookAround" then
			if item.behavior=="InteractProp" then Life.Say(item,"Inspect",now) end
			if item.poiId then
				local visited = item.visitedPois or {}
				item.visitedPois = visited
				if not table.find(visited, item.poiId) then
					table.insert(visited, item.poiId)
				end
			end
			ClearPoi(item, now, true)
			if item.behavior then Life.Clear(item) end
			SetMotion(item, "Idle")
		end
		if completedStop and Config.Npc.Gait and Config.Npc.Gait.Enabled then
			local nextGait = Rules.PickGaitForTemper(item.temper or 1, random:NextNumber(), item.tripPurpose)
			if nextGait ~= item.gait then
				item.gait = nextGait
				Life.Set(item, "GaitKey", nextGait)
			end
		end
		item.walkTarget = nil
		item.stuckAnchor, item.stuckSince = nil, nil

		local nearNeighbor = NearestWalkerDist(item, position, items)
		local canPauseHere = not item.witnessId and not wasPaused and Life.Room(items,1)
			and completedStop
			and nearNeighbor > (Config.Npc.Rvo.Radius or 1.8) * 2.2
			and random:NextNumber() < (if night or (item.alertUntil or 0)>now then Config.Npc.Movement.LookAroundChance else Config.Npc.Behavior.IdleActionChance)
			and now > 0
		if canPauseHere then
			humanoid:MoveTo(position)
			item.nextWalk = now + random:NextNumber(Config.Npc.Movement.LookAroundDurationMin, Config.Npc.Movement.LookAroundDurationMax)
			local variants={"IdleStretch","IdleAdjustCoat","LookAround"}
			local choice=if night or (item.alertUntil or 0)>now then 3 else random:NextInteger(1,3)
			if choice<3 then item.nextWalk=now+({2,1.8})[choice] end
			Life.Action(item,"IdleAction",variants[choice],now)
			item.model:SetAttribute("StreetLookStarted", if random:NextNumber() < 0.5 then -now else now)
			SetMotion(item, "LookAround")
			return {
				position = position,
				velocity = velocity,
				target = position,
				desiredSpeed = 0,
				maxSpeed = 1.6,
				priority = 0.25,
				elevation = position.Y - RootHeight,
				moving = false,
			}, false, false
		end

		if completedStop and item.strollStopsRemaining ~= nil then
			item.strollStopsRemaining = math.max(0, item.strollStopsRemaining - 1)
		end
		local maxTripRetries = if Config.Npc.Trip then Config.Npc.Trip.MaxRetries else 3
		local abandonTrip = Config.Npc.Trip and Config.Npc.Trip.Enabled
			and Rules.ShouldAbandonTrip(now, item.tripDeadline, item.tripRetries or 0, maxTripRetries)
		if ((item.strollStopsRemaining or 1) <= 0 or abandonTrip) and Scene.HasStreetTunnels() then
			local exitSide: Scene.TunnelSide = if item.exitTunnel then item.exitTunnel else Scene.NearestTunnelSide(position)
			BeginExiting(item, position, exitSide, now)
			local exitGoal = item.tunnelApproachTarget
			if exitGoal then
				SetMotion(item, "Walking")
				return {
					position = position,
					velocity = velocity,
					target = exitGoal,
					desiredSpeed = desiredMoveSpeed,
					maxSpeed = desiredMoveSpeed,
					priority = 0.55,
					elevation = position.Y - RootHeight,
					moving = true,
				}, false, false
			end
		end

		local destination: Vector3? = nil
		if not night and not item.witnessId and (item.alertUntil or 0) <= now and Life.Room(items,1) and crowd and items and Scene.GetStreetInterestPoints and random:NextNumber() < (Config.Npc.Rvo.PoiChance or 0.3) * (if item.temper==6 then 1.25 elseif item.temper==5 then 0.65 else 1) then
			local poi = crowd:ReservePoi(item.id, position, item.lastPoiId, Scene.GetStreetInterestPoints(), items, now, random, Scene.StreetRoute)
			if poi then
				local routed = Scene.StreetRoute(position, poi.position)
				if routed then
					item.poiId = poi.id
					item.generation=(item.generation or 0)+1
					item.poiGeneration=item.generation
					item.poiAlign,item.poiKind,item.poiNight=poi.align,poi.kind,poi.night
					item.poiMin,item.poiMax=poi.minimum,poi.maximum
					item.poiLookDir = poi.lookDirection
					destination = routed
				else
					crowd:ReleasePoi(item.id, now, false)
				end
			end
		end

		if not destination then
			if crowd and items then
				destination = crowd:ChooseStrollTarget(item.id, position, items, random, Scene.StreetPoint, Scene.StreetRoute, now)
			else
				for _ = 1, 8 do
					local sample = Scene.StreetPoint(random)
					local offset = Flat(sample - position)
					local goal = if offset.Magnitude > 15
						then position + offset.Unit * 15 - Vector3.yAxis * RootHeight
						else sample
					local candidate = Scene.StreetRoute(position, goal)
					if candidate and Flat(candidate - position).Magnitude > WaypointRadius then
						destination = candidate
						break
					end
				end
			end
		end

		if destination then
			item.walkTarget = destination
			item.streetSafePoint = destination
			item.stuckAnchor = position
			item.stuckSince = now
			local travelDist = Flat(destination - position).Magnitude
			local travelBudget = travelDist / math.max(GetStrollSpeed(item), 1) + 4.0
			item.nextWalk = now + if items then math.clamp(travelBudget, 4.0, 32.0) else random:NextNumber(2, 4)
			if not items then
				MoveTo(item, humanoid, destination)
			end
		else
			item.tripRetries = (item.tripRetries or 0) + 1
			humanoid:MoveTo(position)
			item.nextWalk = now + random:NextNumber(1.5, 3.0)
		end
	end

	if item.motionState == "LookAround" then
		return {
			position = position,
			velocity = velocity,
			target = position,
			desiredSpeed = 0,
			maxSpeed = 1.6,
			priority = 0.25,
			elevation = position.Y - RootHeight,
			moving = false,
		}, false, false
	end

	if item.walkTarget then
		if crowd and items and not item.poiId and not item.witnessId and (item.alertUntil or 0) <= now then
			local overtakeTarget = crowd:TryOvertakeTarget(item.id, position, items, Scene.StreetRoute, now)
			if overtakeTarget then
				item.walkTarget = overtakeTarget
				item.streetSafePoint = overtakeTarget
				item.nextWalk = math.max(item.nextWalk, now + 3.0)
			end
		end
		local strollSpeed = ApplyFreezeSpeed(item, GetStrollSpeed(item), now)
		return {
			position = position,
			velocity = velocity,
			target = item.walkTarget,
			desiredSpeed = strollSpeed,
			maxSpeed = strollSpeed,
			priority = 0.50,
			elevation = position.Y - RootHeight,
			moving = true,
		}, false, false
	end

	humanoid.WalkSpeed = ApplyFreezeSpeed(item, GetStrollSpeed(item), now)
	local walking = if item.motionState == "Walking" then speed > Config.Npc.Movement.WalkExitSpeed else speed > Config.Npc.Movement.WalkEnterSpeed
	SetMotion(item, if walking then "Walking" else "Idle")
	if walking then PlayLocomotion(item, speed, false, now) end
	return nil, false, false
end

function NPC.Update(item: Types.Item, now: number): ()
	local goal, escaping = PlanAgent(item, nil, now)
	if not goal then return end
	local root = item.model.PrimaryPart
	local humanoid = item.model:FindFirstChildOfClass("Humanoid")
	if not root or not humanoid then return end
	local speed = Flat(root.AssemblyLinearVelocity).Magnitude
	if goal.moving then
		humanoid.WalkSpeed = goal.maxSpeed
		MoveTo(item, humanoid, goal.target)
		local walking = if item.motionState == "Walking" then speed > Config.Npc.Movement.WalkExitSpeed else speed > Config.Npc.Movement.WalkEnterSpeed
		if not escaping then
			SetMotion(item, if walking then "Walking" else "Idle")
			if walking then PlayLocomotion(item, speed, false, now) end
		else
			PlayLocomotion(item, speed, true, now)
		end
	else
		humanoid.WalkSpeed = ApplyFreezeSpeed(item, GetStrollSpeed(item), now)
	end
end

function NPC.StepCrowd(
	items: { [string]: Types.Item },
	obstacles: { StreetCrowd.DynamicObstacle },
	now: number,
	dt: number
): { string }
	local despawnedIds: { string } = {}
	if not crowd then
		for _, item in items do
			if item.kind == "Body" then
				NPC.Update(item, now)
			end
		end
		return despawnedIds
	end
	crowd:Schedule(items,now)
	local goals: { [string]: StreetCrowd.AgentGoal } = {}
	local escapingById: { [string]: boolean } = {}
	for id, item in items do
		if item.kind == "Body" then
			local goal, escaping, shouldDespawn = PlanAgent(item, items, now)
			if shouldDespawn then
				table.insert(despawnedIds, id)
			elseif goal then
				goals[id] = goal
				escapingById[id] = escaping
			end
		end
	end
	local velocities = crowd:Step(items, goals, obstacles, now, dt, Scene.StreetBoundaryPush)
	for id, goal in goals do
		local item = items[id]
		if not item then continue end
		local root = item.model.PrimaryPart
		local humanoid = item.model:FindFirstChildOfClass("Humanoid")
		if not root or not humanoid then continue end
		local vel = velocities[id] or Vector3.zero
		local steeredSpeed = vel.Magnitude
		local actualSpeed = Flat(root.AssemblyLinearVelocity).Magnitude
		local escaping = escapingById[id] == true
		if goal.moving then
			if steeredSpeed > 0.2 then
				local horizon = math.clamp(steeredSpeed * 0.45, 2.5, 6.0)
				local toGoal = Flat(goal.target - goal.position)
				local steerTarget: Vector3
				if toGoal.Magnitude <= horizon and vel.Unit:Dot(if toGoal.Magnitude > 0.01 then toGoal.Unit else vel.Unit) > 0.7 then
					steerTarget = goal.target
				else
					steerTarget = goal.position + vel.Unit * horizon - Vector3.yAxis * RootHeight
					if not Scene.IsInStreetWalkZones(steerTarget) then
						steerTarget = Scene.ClampToStreetWalkZones(steerTarget) or goal.target
					end
				end
				humanoid.WalkSpeed = math.clamp(steeredSpeed, 0.5, goal.maxSpeed)
				humanoid:MoveTo(steerTarget)
			else
				humanoid.WalkSpeed = goal.maxSpeed
				humanoid:MoveTo(goal.position)
			end
			if escaping then
				if steeredSpeed > 0.2 or actualSpeed > Config.Npc.Movement.WalkExitSpeed then
					PlayLocomotion(item, math.max(actualSpeed, steeredSpeed), true, now)
				else
					StopTrack(item.walkTrack)
					StopTrack(item.gaitTrack)
					StopNightMoveTracks(item)
					StopRun(item)
				end
			else
				local walking = if item.motionState == "Walking" then actualSpeed > Config.Npc.Movement.WalkExitSpeed else actualSpeed > Config.Npc.Movement.WalkEnterSpeed or steeredSpeed > Config.Npc.Movement.WalkEnterSpeed
				SetMotion(item, if walking then "Walking" else "Idle")
				if walking then
					PlayLocomotion(item, math.max(actualSpeed, steeredSpeed * 0.8), false, now)
				end
			end
		else
			-- LookAround 让位：平时站定不动，有行人近距离逼近时轻微侧让
			if not item.alignFrom and steeredSpeed > YieldSpeedThreshold then
				local stepTarget = goal.position + vel.Unit * 2.0 - Vector3.yAxis * RootHeight
				if not Scene.IsInStreetWalkZones(stepTarget) then
					stepTarget = Scene.ClampToStreetWalkZones(stepTarget) or goal.position
				end
				humanoid.WalkSpeed = math.min(steeredSpeed, 2.0)
				humanoid:MoveTo(stepTarget)
			else
				humanoid.WalkSpeed = 0
				humanoid:MoveTo(goal.position)
			end
			if item.motionState == "Idle" or item.motionState == "LookAround" then
				SyncIdleTrack(item, Life.Night())
			end
		end
	end
	return despawnedIds
end

-- 在短硬直内给权威装配施加衰减的水平速度，碰撞和实际位移由物理解算。
local function Push(item: Types.Item, root: BasePart, direction: Vector3)
	local model = item.model
	local cast = RaycastParams.new()
	cast.FilterType = Enum.RaycastFilterType.Exclude
	cast.FilterDescendantsInstances = { model }
	cast.RespectCanCollide = true
	cast.CollisionGroup = root.CollisionGroup
	local overlap = OverlapParams.new()
	overlap.FilterType = Enum.RaycastFilterType.Exclude
	overlap.FilterDescendantsInstances = { model }
	overlap.RespectCanCollide = true
	overlap.CollisionGroup = root.CollisionGroup
	overlap.MaxParts = 1
	local parts: { BasePart } = {}
	for _, name in { "Head", "UpperTorso", "LowerTorso" } do
		local part = model:FindFirstChild(name)
		if part and part:IsA("BasePart") then table.insert(parts, part) end
	end
	local elapsed = 0
	local duration = Config.Npc.Movement.HitPushSeconds
	local function SetHorizontalVelocity(velocity: Vector3): ()
		root.AssemblyLinearVelocity = velocity + Vector3.yAxis * root.AssemblyLinearVelocity.Y
	end
	local function Finish(stop: boolean): ()
		if item.pushConnection then item.pushConnection:Disconnect(); item.pushConnection = nil end
		if stop then SetHorizontalVelocity(Vector3.zero) end
	end
	item.pushConnection = RunService.PreSimulation:Connect(function(dt: number)
		if item.location ~= "Street" or not model.Parent or root.Parent ~= model or item.hits >= Config.Npc.Street.StunHits then
			Finish(false)
			return
		end
		if dt <= 0 then return end
		local previous = 1 - elapsed / duration
		elapsed = math.min(elapsed + dt, duration)
		local remaining = 1 - elapsed / duration
		local distance = Config.Combat.HitFeedback.PushDistance * (previous ^ 2 - remaining ^ 2)
		if distance <= 0 then Finish(true); return end
		for _, part in parts do
			local size = part.Size * 0.94
			local hit = workspace:Blockcast(part.CFrame, size, direction * distance, cast)
			if hit then distance = math.max(0, hit.Distance - 0.03) end
			if distance <= 0 or #workspace:GetPartBoundsInBox(part.CFrame + direction * distance, size, overlap) > 0 then
				Finish(true)
				return
			end
		end
		if not Scene.IsInStreetWalkZones(root.Position + direction * distance) then Finish(true); return end
		SetHorizontalVelocity(direction * (distance / dt))
	end)
end

function NPC.Hit(
	item: Types.Item,
	direction: Vector3?,
	damage: number?,
	groundTravel: number?,
	attackerPosition: Vector3?,
	items: { [string]: Types.Item }?,
	sourceKind: string?,
	attackerUserId: number?
): ()
	local wasStunned = item.hits >= Config.Npc.Street.StunHits
	if wasStunned then return end
	local maxHp = math.max(1, item.maxHp or GameData.GetWhiteBodyById().maxHp)
	item.maxHp = maxHp
	local hp = PersonalRules.RemainingNpcHp(item.hp, item.hits, damage or GameData.GetBruteWeaponByLevel(1).damage, maxHp)
	item.hp = hp
	local seated = item.behavior=="Sit" and item.variant=="SitBench"
	local surprised = Rules.Surprised(item.behavior,hp)
	local tier: "Down" | "Healthy" | "Hurt" | "Limping" = Rules.Injury(hp,maxHp,Config.Npc.Injury.LimpHpRatio)
	item.injury = tier
	Life.Set(item,"InjuryTier",tier)
	-- 保留已有击晕和表现协议的三档状态，血条读取实际 HP，击晕严格以 HP 归零为准。
	item.hits = if hp <= 0
		then Config.Npc.Street.StunHits
		else math.clamp(math.floor((1 - hp / maxHp) * Config.Npc.Street.StunHits), 0, Config.Npc.Street.StunHits - 1)
	item.version += 1
	local humanoid = item.model:FindFirstChildOfClass("Humanoid")
	local root = item.model.PrimaryPart
	local hitNow = workspace:GetServerTimeNow()
	local incidentPos = if root then root.Position else nil
	local trustedAttackerId = Rules.ResolveTrustedAttacker(sourceKind, attackerUserId)
	if humanoid and root then humanoid:MoveTo(root.Position) end
	NPC.StopMotion(item, item.hits < Config.Npc.Street.StunHits and item.motionState == "Hit")
	if crowd and incidentPos then
		if hp<=0 then item.downEpoch=(item.downEpoch or 0)+1 end
		crowd:NotifyIncident(incidentPos, item.id, items, hitNow, random, hp <= 0, trustedAttackerId)
	end
	if item.hits >= Config.Npc.Street.StunHits then
		item.freezeUntil = nil
		item.freezeFactor = nil
		SetMotion(item, "Down")
		if onStunnedCallback then
			onStunnedCallback(item, trustedAttackerId)
		end
		if Physics.GroundRootEnabled and root then
			local axis = direction or root.CFrame.LookVector
			Ground.Place(item, axis, root.AssemblyLinearVelocity + axis * Config.Npc.Street.StunImpulseSpeed, groundTravel)
			return
		end
		Ragdoll.SetMode(item.model, "Loose")
		local torso = item.model:FindFirstChild("UpperTorso")
		if direction and torso and torso:IsA("BasePart") then
			local horizontal = Flat(direction)
			if horizontal.Magnitude > 0.01 then torso:ApplyImpulse(horizontal.Unit * Config.Npc.Street.StunImpulseSpeed * torso.AssemblyMass) end
		end
	elseif humanoid and root then
		local now = hitNow
		item.reaction = "Direct"
		Life.Say(item,if seated then "HitSeat" elseif tier=="Limping" then "Limp" else "Hit",now,true)
		if trustedAttackerId then
			item.threatId = "Player:" .. trustedAttackerId
			local memCfg = Config.Npc.Memory
			if memCfg and memCfg.Enabled then
				local dur = random:NextNumber(memCfg.DirectHitMinSeconds, memCfg.DirectHitMaxSeconds)
				Life.RememberPlayer(item, trustedAttackerId, "DirectHit", now, dur)
			end
		else
			-- 自动化攻击或缺失来源绝不归责附近玩家。
			item.threatId = nil
		end
		item.alertUntil = math.max(item.alertUntil or 0,now+12)
		Life.Set(item,"ReactionKind","Direct")
		if surprised then
			Life.Action(item,"None","SurpriseRise",now)
			if item.actionTrack then item.actionTrack.Priority=Enum.AnimationPriority.Action2 end
		end
		local push = if direction then Flat(direction) else Vector3.zero
		local away = if attackerPosition then Flat(root.Position - attackerPosition) else push
		if away.Magnitude <= 0.01 then away = if push.Magnitude > 0.01 then push else Flat(root.CFrame.LookVector) end
		item.fleeHeading = if away.Magnitude > 0.01 then away.Unit else Vector3.xAxis
		local staggerEnds = now + Config.Npc.Movement.HitStaggerSeconds + (if surprised then Config.Npc.Injury.SurpriseExtraStaggerSeconds else 0)
		item.staggerEnds, item.nextWalk = staggerEnds, staggerEnds
		item.fleeUntil = staggerEnds + Config.Npc.Movement.FleeDuration
		SetMotion(item, "Hit")
		humanoid.WalkSpeed = 0
		if push.Magnitude > 0.01 then Push(item, root, push.Unit) end
	end
end

return NPC
