-- 自动化 AI 代理：A01/A02 地狱打手巡逻互锁搬运与 A05 自动售货员全额结算
--!strict
local Players = game:GetService("Players")
local PathfindingService = game:GetService("PathfindingService")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local Shared = ReplicatedStorage.Scripts.Shared
local Config = require(Shared.GameConfig)
local GameData = require(Shared.GameData)
local Types = require(Shared.GameTypes)
local Net = require(Shared.ProcessingNet)
local Lifecycle = require(Shared.LifecycleTool)
local ModelTemplates = require(Shared.ModelTemplates)
local Physics = require(Shared.PhysicsConfig)
local PersonalRules = require(Shared.PersonalUpgradeRules)
local BruteRules = require(Shared.BruteUpgradeRules)
local BulletPassiveRules = require(Shared.BulletPassiveRules)
local MeleeHitbox = require(Shared.MeleeHitbox)
local CarryLayoutRules = require(Shared.CarryLayoutRules)
local NPC = require(script.Parent.NPC)
local Carry = require(script.Parent.Carry)
local Scene = require(script.Parent.Scene)
local KinematicMover = require(script.Parent.KinematicMover)

local AutomationAgents = {}

export type Host = {
	runtime: Folder,
	scope: Lifecycle.Lifecycle,
	items: { [string]: Types.Item },
	stationVersions: { [string]: number },
	isUnlocked: (facilityId: number) -> boolean,
	getBruteLevels: ((variant: number) -> { [string]: number }?)?,
	getAutoShelfCount: () -> number,
	takeAutoShelf: () -> (number, number, { number }, string),
	payPotionSale: (baseValue: number, warnIfBlocked: boolean) -> boolean,
	canPayPotionSale: (baseValue: number) -> boolean,
	isCustomerReady: () -> boolean,
	beginCustomerTrade: (submitterUserId: number?, fromPosition: Vector3, count: number, baseValue: number, warnIfBlocked: boolean, qualities: { number }?, qualityCounts: { [number]: number }?) -> boolean,
	pushChuteItem: (item: Types.Item) -> (),
	pushChuteOverflow: (quality: number) -> (),
	replenishChuteVisible: () -> (),
	stepAutomation: (now: number) -> boolean,
	applyBruteGunPassives: ((bruteActorId: number, tier: GameData.WeaponConfig, targetId: string, item: Types.Item?, hitPos: Vector3, now: number) -> ())?,
	changed: () -> (),
}

type BrutePhase = "IdleAtPost" | "ExitShop" | "SeekTarget" | "LiftBody" | "PostPickupCooldown" | "CarryToChute" | "DropInChute" | "ReturnToPost"
type ClerkPhase = "IdleAtStation" | "GoToAutoShelf" | "GoToSigil" | "ReturnToStation"

type Tracks = {
	idle: AnimationTrack?,
	walk: AnimationTrack?,
	carry: AnimationTrack?,
	slash: AnimationTrack?,
	rest: AnimationTrack?,
}

type NavState = {
	routeKey: string?,
	waypoints: { Vector3 },
	waypointIndex: number,
	computing: boolean,
	token: number,
	failCount: number,
	nextRetryAt: number,
	lastRequestAt: number,
	lastRequestedGoal: Vector3?,
	fallbackDirect: boolean,
}

export type BruteAgent = {
	id: string,
	facilityId: number,
	variant: number,
	model: Model,
	root: BasePart,
	mover: KinematicMover.Mover,
	tracks: Tracks,
	motionState: string,
	floorPos: Vector3,
	facing: Vector3,
	state: BrutePhase,
	targetId: string?,
	carryingIds: { string },
	carryingOverflowQualities: { number },
	liftingId: string?,
	nextHitAt: number,
	pickupReadyAt: number,
	lift: { from: CFrame, started: number }?,
	stateEndsAt: number,
	dropStartPoses: { [string]: Vector3 },
	waypoints: { Vector3 },
	waypointIndex: number,
	nav: NavState,
	unreachableTargets: { [string]: number },
	streetGoalActive: boolean,
	isShootingTarget: boolean,
	shootLockUntil: number,
	retargetAt: number,
	weaponLevel: number,
	carryLevel: number,
	weaponModel: Model?,
	weaponMuzzle: Attachment?,
	weaponIdleTrack: AnimationTrack?,
	weaponShootTrack: AnimationTrack?,
	swingTrailSeq: number,
	carryRig: Model?,
	carryRigMode: string?,
	carryRigMover: KinematicMover.Mover?,
	cartLook: Vector3,
}

export type ClerkAgent = {
	id: string,
	model: Model,
	root: BasePart,
	mover: KinematicMover.Mover,
	hoverHeight: number,
	floorPos: Vector3,
	facing: Vector3,
	state: ClerkPhase,
	carryingPotions: number,
	carryingBaseValue: number,
	carryingQualities: { number },
	carryingQualityCounts: { [number]: number },
	retryAt: number,
	warnedLimit: boolean,
	nav: NavState,
}

export type State = {
	host: Host,
	folder: Folder,
	destroyed: boolean,
	lastTick: number?,
	destroyingConn: RBXScriptConnection?,
	brutes: { [string]: BruteAgent },
	clerk: ClerkAgent?,
	targetLocks: { [string]: string },
	rayParams: RaycastParams,
	rayExcluded: { Instance },
	rayFilterDirty: boolean,
	clerkPathCache: { [string]: { Vector3 } },
	unlockedMask: number,
}


local DEFAULT_CHUTE_TOP = Vector3.new(-58.8, 21.797, -37.25)
local SHOP_FLOOR_Y = 21.397
local SIDEWALK_Y = 20.345
local STREET_DECK_Y = 20.08
local POST_DECK_Y = SIDEWALK_Y
local CLERK_DECK_Y = 0.0
local BASEMENT_FLOOR_Y = 0.0

local WAYPOINT_STREET_LANE = Vector3.new(-58.8, STREET_DECK_Y, -51.0)
local WAYPOINT_DOOR_OUTSIDE = Vector3.new(-59.025, SIDEWALK_Y, -44.5)
local WAYPOINT_DOOR_INSIDE = Vector3.new(-59.025, SHOP_FLOOR_Y, -38.4)

local BRUTE_WALK_TURN_RATE = 10
local BRUTE_AIM_TURN_RATE = 18
local BRUTE_FLOOR_Y_RATE = 12
local BRUTE_ENGAGE_ENTER_RATIO = 0.75
local BRUTE_ENGAGE_EXIT_RATIO = 0.95
local BRUTE_SHOOT_RECOVERY_SECONDS = 0.26
local BRUTE_AIM_ALIGN_DOT = 0.94
local BRUTE_RETARGET_INTERVAL = 0.45
local BRUTE_RETARGET_ADVANTAGE = 6.0


local function FlatVector(v: Vector3): Vector3
	return Vector3.new(v.X, 0, v.Z)
end

local function FlatDistance(a: Vector3, b: Vector3): number
	return Vector3.new(a.X - b.X, 0, a.Z - b.Z).Magnitude
end

local function FlatUnit(delta: Vector3, fallback: Vector3): Vector3
	local flat = FlatVector(delta)
	if flat.Magnitude > 0.001 then
		return flat.Unit
	end
	local fb = FlatVector(fallback)
	return if fb.Magnitude > 0.001 then fb.Unit else -Vector3.zAxis
end

local function FacingFrame(position: Vector3, direction: Vector3): CFrame
	local dir = FlatUnit(direction, -Vector3.zAxis)
	local yaw = math.atan2(-dir.X, -dir.Z)
	return CFrame.new(position) * CFrame.Angles(0, yaw, 0)
end

local function SmoothFloorY(currentY: number, targetY: number, dt: number): number
	if dt <= 0 then
		return currentY
	end
	if math.abs(targetY - currentY) <= 0.01 then
		return targetY
	end
	local alpha = 1 - math.exp(-BRUTE_FLOOR_Y_RATE * dt)
	return currentY + (targetY - currentY) * alpha
end

local function SmoothFacing(current: Vector3, desired: Vector3, dt: number, turnRate: number): Vector3
	local cur = FlatUnit(current, -Vector3.zAxis)
	local tgt = FlatUnit(desired, cur)
	if dt <= 0 or turnRate <= 0 then
		return cur
	end
	local curYaw = math.atan2(-cur.X, -cur.Z)
	local tgtYaw = math.atan2(-tgt.X, -tgt.Z)
	local delta = (tgtYaw - curYaw + math.pi) % (math.pi * 2) - math.pi
	local maxStep = turnRate * dt
	if math.abs(delta) <= maxStep then
		return tgt
	end
	local nextYaw = curYaw + (if delta >= 0 then maxStep else -maxStep)
	return Vector3.new(-math.sin(nextYaw), 0, -math.cos(nextYaw)).Unit
end

local function StopBruteShootTrack(agent: BruteAgent): ()
	local shoot = agent.weaponShootTrack
	if shoot and shoot.IsPlaying then
		pcall(function(): ()
			shoot:Stop(Config.Npc.Movement.MotionFadeSeconds)
		end)
	end
end

local function RootPosFromFloor(floorPos: Vector3): Vector3
	return Vector3.new(floorPos.X, floorPos.Y + Config.Automation.AgentRootHeight, floorPos.Z)
end

local function ChuteTopPos(): Vector3
	return if Scene.ChuteTopDrop then Scene.ChuteTopDrop.Position else DEFAULT_CHUTE_TOP
end

local function IsStandardChuteLayout(): boolean
	local top = ChuteTopPos()
	return math.abs(top.X - DEFAULT_CHUTE_TOP.X) < 4 and math.abs(top.Z - DEFAULT_CHUTE_TOP.Z) < 4
end

local function ChuteStandPos(): Vector3
	local top = ChuteTopPos()
	local floorY = if IsStandardChuteLayout() then SHOP_FLOOR_Y else math.max(0, top.Y - 0.4)
	return Vector3.new(top.X, floorY, top.Z)
end

local function ChuteDropPos(): Vector3
	local top = ChuteTopPos()
	local opening = Scene.FastChuteOpening
	if opening then
		local entry = opening.CFrame * Vector3.new(0, 0, -opening.Size.Z * 0.5 + 2)
		return Vector3.new(entry.X, top.Y, entry.Z)
	end
	return top
end

local function BruteSpawnFloor(variant: number): Vector3
	local anchor = if variant == 1 then Scene.Brute1Spawn else Scene.Brute2Spawn
	if anchor then
		return Vector3.new(anchor.Position.X, math.max(0, anchor.Position.Y - 0.1), anchor.Position.Z)
	end
	return Vector3.new(if variant == 1 then -54.0 else -50.2, POST_DECK_Y, -41.0)
end

local function ClerkSpawnFloor(): Vector3
	local anchor = Scene.ClerkSpawn
	if anchor then
		return Vector3.new(anchor.Position.X, math.max(0, anchor.Position.Y - 0.15), anchor.Position.Z)
	end
	return Vector3.new(22.0, CLERK_DECK_Y, -27.25)
end

local function AutoShelfPickupFloor(): Vector3
	local anchor = Scene.AutoShelfPickup
	if anchor then
		return Vector3.new(anchor.Position.X, BASEMENT_FLOOR_Y, anchor.Position.Z)
	end
	return Vector3.new(10.0, BASEMENT_FLOOR_Y, -27.2)
end

local function SigilFloor(): Vector3
	local pos = Scene.SigilPosition
	return Vector3.new(pos.X, BASEMENT_FLOOR_Y, pos.Z)
end

local function GetSharedRayParams(host: Host, state: State): RaycastParams
	if state.rayFilterDirty then
		table.clear(state.rayExcluded)
		table.insert(state.rayExcluded, host.runtime)
		table.insert(state.rayExcluded, state.folder)
		for _, player in Players:GetPlayers() do
			if player.Character then
				table.insert(state.rayExcluded, player.Character)
			end
		end
		state.rayParams.FilterDescendantsInstances = state.rayExcluded
		state.rayFilterDirty = false
	end
	return state.rayParams
end

local function SampleFloorY(host: Host, state: State, x: number, z: number, fallbackY: number): number
	local params = GetSharedRayParams(host, state)
	local hit = workspace:Raycast(Vector3.new(x, fallbackY + 4, z), Vector3.new(0, -10, 0), params)
	if hit and hit.Normal.Y > 0.6 and math.abs(hit.Position.Y - fallbackY) <= 2.5 then
		return hit.Position.Y
	end
	return fallbackY
end


local function LoadTrack(animator: Animator, animId: string, looped: boolean, priority: Enum.AnimationPriority): AnimationTrack?
	local anim = Instance.new("Animation")
	anim.AnimationId = animId
	local ok, result = pcall(function(): AnimationTrack
		return animator:LoadAnimation(anim)
	end)
	anim:Destroy()
	if ok and result then
		result.Looped = looped
		result.Priority = priority
		return result
	end
	return nil
end

local function LoadAgentTracks(model: Model): Tracks
	local humanoid = model:FindFirstChildOfClass("Humanoid")
	if not humanoid then
		return {}
	end
	local animator = humanoid:FindFirstChildOfClass("Animator")
	if not animator then
		local created = Instance.new("Animator")
		created.Parent = humanoid
		animator = created
	end
	local actualAnimator = animator :: Animator
	if humanoid.RigType == Enum.HumanoidRigType.R6 then
		local idleAnim = if Config.Assets.Animations.R6.RestAlert ~= ""
			then Config.Assets.Animations.R6.RestAlert
			else Config.Assets.Animations.R6.Idle
		return {
			idle = LoadTrack(actualAnimator, idleAnim, true, Enum.AnimationPriority.Idle),
			walk = LoadTrack(actualAnimator, Config.Assets.Animations.R6.Walk, true, Enum.AnimationPriority.Movement),
			carry = if Config.Assets.Animations.R6.BodyCarry ~= ""
				then LoadTrack(actualAnimator, Config.Assets.Animations.R6.BodyCarry, true, Enum.AnimationPriority.Action4)
				else nil,
			slash = LoadTrack(actualAnimator, Config.Assets.Animations.R6.ToolSlash, false, Enum.AnimationPriority.Action3),
			rest = if Config.Assets.Animations.R6.BruteRest ~= ""
				then LoadTrack(actualAnimator, Config.Assets.Animations.R6.BruteRest, true, Enum.AnimationPriority.Action)
				else nil,
		}
	end
	return {
		idle = LoadTrack(actualAnimator, Config.Assets.Animations.R15.Idle, true, Enum.AnimationPriority.Idle),
		walk = LoadTrack(actualAnimator, Config.Assets.Animations.R15.Walk, true, Enum.AnimationPriority.Movement),
		carry = LoadTrack(actualAnimator, Config.Assets.Animations.R15.BodyCarry, true, Enum.AnimationPriority.Action4),
		slash = LoadTrack(actualAnimator, Config.Assets.Animations.R15.WeaponSlash, false, Enum.AnimationPriority.Action3),
		rest = if Config.Assets.Animations.R15.BruteRest ~= ""
			then LoadTrack(actualAnimator, Config.Assets.Animations.R15.BruteRest, true, Enum.AnimationPriority.Action)
			else nil,
	}
end

local function StopAndDestroyTracks(tracks: Tracks): ()
	for _, track in { tracks.idle, tracks.walk, tracks.carry, tracks.slash, tracks.rest } do
		if track then
			pcall(function(): ()
				track:Stop(0)
				track:Destroy()
			end)
		end
	end
	tracks.idle = nil
	tracks.walk = nil
	tracks.carry = nil
	tracks.slash = nil
	tracks.rest = nil
end

local function SetAgentMotion(tracks: Tracks, current: string, nextState: string): string
	if current == nextState then
		return current
	end
	if nextState == "CarryRest" then
		if tracks.walk and tracks.walk.IsPlaying then
			tracks.walk:Stop(Config.Npc.Movement.MotionFadeSeconds)
		end
		if tracks.rest then
			if tracks.idle and tracks.idle.IsPlaying then
				tracks.idle:Stop(Config.Npc.Movement.MotionFadeSeconds)
			end
			if not tracks.rest.IsPlaying then
				tracks.rest:Play(Config.Npc.Movement.MotionFadeSeconds)
			end
		elseif tracks.idle and not tracks.idle.IsPlaying then
			tracks.idle:Play(Config.Npc.Movement.MotionFadeSeconds)
		end
		if tracks.carry and not tracks.carry.IsPlaying then
			tracks.carry:Play(Config.Player.Interaction.CarryAnimationFade)
		end
	elseif nextState == "Rest" then
		if tracks.carry and tracks.carry.IsPlaying then
			tracks.carry:Stop(Config.Player.Interaction.CarryAnimationFade)
		end
		if tracks.walk and tracks.walk.IsPlaying then
			tracks.walk:Stop(Config.Npc.Movement.MotionFadeSeconds)
		end
		if tracks.rest then
			if tracks.idle and tracks.idle.IsPlaying then
				tracks.idle:Stop(Config.Npc.Movement.MotionFadeSeconds)
			end
			if not tracks.rest.IsPlaying then
				tracks.rest:Play(Config.Npc.Movement.MotionFadeSeconds)
			end
		elseif tracks.idle and not tracks.idle.IsPlaying then
			tracks.idle:Play(Config.Npc.Movement.MotionFadeSeconds)
		end
	elseif nextState == "Carry" or nextState == "Lift" then
		if tracks.rest and tracks.rest.IsPlaying then
			tracks.rest:Stop(Config.Npc.Movement.MotionFadeSeconds)
		end
		if tracks.idle and tracks.idle.IsPlaying then
			tracks.idle:Stop(Config.Npc.Movement.MotionFadeSeconds)
		end
		if tracks.walk then
			if nextState == "Carry" and not tracks.walk.IsPlaying then
				tracks.walk:Play(Config.Npc.Movement.MotionFadeSeconds)
			elseif nextState == "Lift" and tracks.walk.IsPlaying then
				tracks.walk:Stop(Config.Npc.Movement.MotionFadeSeconds)
			end
		end
		if tracks.carry and not tracks.carry.IsPlaying then
			tracks.carry:Play(Config.Player.Interaction.CarryAnimationFade)
		end
	elseif nextState == "Walk" then
		if tracks.rest and tracks.rest.IsPlaying then
			tracks.rest:Stop(Config.Npc.Movement.MotionFadeSeconds)
		end
		if tracks.carry and tracks.carry.IsPlaying then
			tracks.carry:Stop(Config.Player.Interaction.CarryAnimationFade)
		end
		if tracks.idle and tracks.idle.IsPlaying then
			tracks.idle:Stop(Config.Npc.Movement.MotionFadeSeconds)
		end
		if tracks.walk and not tracks.walk.IsPlaying then
			tracks.walk:Play(Config.Npc.Movement.MotionFadeSeconds)
		end
	else
		if tracks.rest and tracks.rest.IsPlaying then
			tracks.rest:Stop(Config.Npc.Movement.MotionFadeSeconds)
		end
		if tracks.carry and tracks.carry.IsPlaying then
			tracks.carry:Stop(Config.Player.Interaction.CarryAnimationFade)
		end
		if tracks.walk and tracks.walk.IsPlaying then
			tracks.walk:Stop(Config.Npc.Movement.MotionFadeSeconds)
		end
		if tracks.idle and not tracks.idle.IsPlaying then
			tracks.idle:Play(Config.Npc.Movement.MotionFadeSeconds)
		end
	end
	return nextState
end


local function SetModelPose(model: Model, pose: CFrame): ()
	model:PivotTo(pose)
end

local function ShoulderPose(agent: BruteAgent): CFrame
	local rootPos = RootPosFromFloor(agent.floorPos)
	local torsoCf = FacingFrame(rootPos + Vector3.new(0, 0.2, 0), agent.facing)
	return torsoCf * CFrame.new(Physics.ShoulderOffset) * Physics.ShoulderRotation
end

local function BuildInwardWaypoints(fromPos: Vector3): { Vector3 }
	local stand = ChuteStandPos()
	if not IsStandardChuteLayout() then
		return { stand }
	end
	if fromPos.Z <= -49.0 then
		return { WAYPOINT_STREET_LANE, WAYPOINT_DOOR_OUTSIDE, WAYPOINT_DOOR_INSIDE, stand }
	elseif fromPos.Z <= -39.5 then
		return { WAYPOINT_DOOR_OUTSIDE, WAYPOINT_DOOR_INSIDE, stand }
	end
	return { stand }
end

local function BuildOutwardWaypoints(): { Vector3 }
	if not IsStandardChuteLayout() then
		return {}
	end
	return { WAYPOINT_DOOR_INSIDE, WAYPOINT_DOOR_OUTSIDE, WAYPOINT_STREET_LANE }
end

local function BuildReturnPostWaypoints(fromPos: Vector3, variant: number): { Vector3 }
	local spawnFloor = BruteSpawnFloor(variant)
	if not IsStandardChuteLayout() then
		return { spawnFloor }
	end
	local approach = Vector3.new(spawnFloor.X, SIDEWALK_Y, -45.5)
	if fromPos.Z <= -49.0 then
		return { Vector3.new(WAYPOINT_STREET_LANE.X, STREET_DECK_Y, -51.0), approach, spawnFloor }
	end
	return { approach, spawnFloor }
end

local function AdvanceTowards(
	host: Host,
	state: State,
	floorPos: Vector3,
	facing: Vector3,
	goal: Vector3,
	speed: number,
	dt: number
): (Vector3, Vector3, boolean)
	local delta = FlatVector(goal - floorPos)
	local dist = delta.Magnitude
	local step = speed * dt
	if dist <= 0.01 then
		local targetY = SampleFloorY(host, state, goal.X, goal.Z, goal.Y)
		local ny = SmoothFloorY(floorPos.Y, targetY, dt)
		return Vector3.new(goal.X, ny, goal.Z), FlatUnit(delta, facing), true
	end
	if step <= 0 then
		return floorPos, facing, false
	end
	local dir = delta / dist
	if step >= dist then
		local targetY = SampleFloorY(host, state, goal.X, goal.Z, goal.Y)
		local ny = SmoothFloorY(floorPos.Y, targetY, dt)
		return Vector3.new(goal.X, ny, goal.Z), dir, true
	end
	local alpha = step / dist
	local nx = floorPos.X + delta.X * alpha
	local nz = floorPos.Z + delta.Z * alpha
	local approxY = floorPos.Y + (goal.Y - floorPos.Y) * alpha
	local targetY = SampleFloorY(host, state, nx, nz, approxY)
	local ny = SmoothFloorY(floorPos.Y, targetY, dt)
	return Vector3.new(nx, ny, nz), dir, false
end

local function CreateNavState(): NavState
	return {
		routeKey = nil,
		waypoints = {},
		waypointIndex = 1,
		computing = false,
		token = 0,
		failCount = 0,
		nextRetryAt = 0,
		lastRequestAt = -math.huge,
		lastRequestedGoal = nil,
		fallbackDirect = false,
	}
end

local function ResetNav(nav: NavState): ()
	nav.token += 1
	nav.routeKey = nil
	table.clear(nav.waypoints)
	nav.waypointIndex = 1
	nav.computing = false
	nav.failCount = 0
	nav.nextRetryAt = 0
	nav.lastRequestedGoal = nil
	nav.fallbackDirect = false
end

local function CloneWaypoints(source: { Vector3 }): { Vector3 }
	local copy = table.create(#source)
	for i, pos in source do
		copy[i] = pos
	end
	return copy
end

local function ComputeUnlockedMask(isUnlocked: (facilityId: number) -> boolean): number
	local mask = 0
	for _, facilityId in GameData.GetFacilityOrder() do
		if isUnlocked(facilityId) then
			mask = bit32.bor(mask, bit32.lshift(1, facilityId - 1))
		end
	end
	return mask
end

local function HasClearWalkPath(
	host: Host,
	state: State,
	fromFloor: Vector3,
	toFloor: Vector3,
	radius: number,
	stopRange: number
): boolean
	local delta = FlatVector(toFloor - fromFloor)
	local dist = delta.Magnitude
	if dist <= math.max(stopRange, 0.25) then
		return true
	end
	local checkDist = math.max(0, dist - math.max(0, stopRange * 0.5))
	if checkDist <= 0.05 then
		return true
	end
	local checkHeight = Config.Automation.Navigation.LosCheckHeight
	local origin = Vector3.new(fromFloor.X, fromFloor.Y + checkHeight, fromFloor.Z)
	local dir = delta / dist
	local castRadius = math.max(0.5, radius * 0.85)
	local params = GetSharedRayParams(host, state)
	local hit = workspace:Spherecast(origin, castRadius, dir * checkDist, params)
	return hit == nil
end

local function RequestNavPathAsync(
	state: State,
	nav: NavState,
	fromFloor: Vector3,
	toFloor: Vector3,
	radius: number,
	height: number,
	acceptRange: number,
	now: number,
	onSuccess: ((waypoints: { Vector3 }) -> ())?,
	onFail: (() -> ())?
): ()
	nav.computing = true
	nav.token += 1
	nav.lastRequestAt = now
	nav.lastRequestedGoal = toFloor
	local token = nav.token
	local startPos = Vector3.new(fromFloor.X, fromFloor.Y + 0.5, fromFloor.Z)
	local endPos = Vector3.new(toFloor.X, toFloor.Y + 0.5, toFloor.Z)
	local spacing = Config.Automation.Navigation.WaypointSpacing
	local retryInterval = Config.Automation.Navigation.RetryIntervalSeconds
	local floorY = fromFloor.Y

	task.spawn(function(): ()
		local path = PathfindingService:CreatePath({
			AgentRadius = radius,
			AgentHeight = height,
			AgentCanJump = false,
			WaypointSpacing = spacing,
		})
		local ok = pcall(function(): ()
			path:ComputeAsync(startPos, endPos)
		end)
		if state.destroyed or nav.token ~= token then
			return
		end
		nav.computing = false
		if ok then
			local status = path.Status
			local raw = path:GetWaypoints()
			local accepted = false
			if status == Enum.PathStatus.Success then
				accepted = true
			elseif status == Enum.PathStatus.ClosestNoPath and #raw >= 1 then
				if FlatDistance(raw[#raw].Position, toFloor) <= math.max(acceptRange, 2.0) then
					accepted = true
				end
			end
			if accepted then
				local out: { Vector3 } = {}
				if #raw >= 2 then
					for i = 2, #raw do
						local wp = raw[i].Position
						table.insert(out, Vector3.new(wp.X, wp.Y, wp.Z))
					end
				elseif #raw == 1 then
					local wp = raw[1].Position
					table.insert(out, Vector3.new(wp.X, floorY, wp.Z))
				else
					table.insert(out, toFloor)
				end
				nav.failCount = 0
				nav.fallbackDirect = false
				nav.waypoints = out
				nav.waypointIndex = 1
				if onSuccess then
					onSuccess(out)
				end
				return
			end
		end
		nav.failCount += 1
		nav.nextRetryAt = now + retryInterval
		if onFail then
			onFail()
		end
	end)
end

local function AdvanceWaypoints(
	host: Host,
	state: State,
	agent: BruteAgent,
	speed: number,
	dt: number
): boolean
	local budget = speed * dt
	while agent.waypointIndex <= #agent.waypoints and budget > 0 do
		local wp = agent.waypoints[agent.waypointIndex]
		local dist = FlatDistance(agent.floorPos, wp)
		if dist <= 0.05 then
			local targetY = SampleFloorY(host, state, wp.X, wp.Z, wp.Y)
			local ny = SmoothFloorY(agent.floorPos.Y, targetY, budget / math.max(speed, 0.001))
			agent.floorPos = Vector3.new(wp.X, ny, wp.Z)
			agent.waypointIndex += 1
		else
			local travel = math.min(dist, budget)
			local stepDt = travel / math.max(speed, 0.001)
			local nextPos, nextFacing, reached = AdvanceTowards(host, state, agent.floorPos, agent.facing, wp, speed, stepDt)
			agent.floorPos = nextPos
			agent.facing = SmoothFacing(agent.facing, nextFacing, stepDt, BRUTE_WALK_TURN_RATE)
			budget -= travel
			if reached then
				agent.waypointIndex += 1
			end
		end
	end
	return agent.waypointIndex > #agent.waypoints
end

local function AdvanceNavWaypoints(
	host: Host,
	state: State,
	floorPos: Vector3,
	facing: Vector3,
	nav: NavState,
	speed: number,
	dt: number,
	turnRate: number
): (Vector3, Vector3, boolean)
	local budget = speed * dt
	local reachDist = Config.Automation.Navigation.WaypointReachDistance
	while nav.waypointIndex <= #nav.waypoints and budget > 0 do
		local wp = nav.waypoints[nav.waypointIndex]
		local isLast = nav.waypointIndex == #nav.waypoints
		local dist = FlatDistance(floorPos, wp)
		local threshold = if isLast then 0.05 else reachDist
		if dist <= threshold then
			local targetY = SampleFloorY(host, state, wp.X, wp.Z, wp.Y)
			local ny = SmoothFloorY(floorPos.Y, targetY, budget / math.max(speed, 0.001))
			floorPos = Vector3.new(wp.X, ny, wp.Z)
			nav.waypointIndex += 1
		else
			local travel = math.min(dist, budget)
			local stepDt = travel / math.max(speed, 0.001)
			local nextPos, nextFacing, reached = AdvanceTowards(host, state, floorPos, facing, wp, speed, stepDt)
			floorPos = nextPos
			facing = SmoothFacing(facing, nextFacing, stepDt, turnRate)
			budget -= travel
			if reached or (not isLast and FlatDistance(floorPos, wp) <= reachDist) then
				nav.waypointIndex += 1
			end
		end
	end
	return floorPos, facing, nav.waypointIndex > #nav.waypoints
end

local function IsTargetClaimable(host: Host, state: State, agentId: string, item: Types.Item?): boolean
	if not item or item.kind ~= "Body" or item.location ~= "Street" or item.tunnelProtected == true then
		return false
	end
	if item.holder ~= nil or item.poolToss ~= nil or item.altarToss ~= nil then
		return false
	end
	if item.model.Parent == nil or item.model.PrimaryPart == nil then
		return false
	end
	local lockedBy = state.targetLocks[item.id]
	return lockedBy == nil or lockedBy == agentId
end

local function ReleaseTargetLock(state: State, agent: BruteAgent): ()
	if agent.targetId and state.targetLocks[agent.targetId] == agent.id then
		state.targetLocks[agent.targetId] = nil
	end
	agent.targetId = nil
end

local function CleanStaleLocks(host: Host, state: State): ()
	for itemId, agentId in state.targetLocks do
		local agent = state.brutes[agentId]
		local item = host.items[itemId]
		local isCarried = false
		if agent then
			for _, cid in agent.carryingIds do
				if cid == itemId then
					isCarried = true
					break
				end
			end
		end
		if not agent or not item then
			state.targetLocks[itemId] = nil
		elseif isCarried then
			if item.location ~= "BruteCarried" or item.model.Parent == nil then
				state.targetLocks[itemId] = nil
				for idx, cid in agent.carryingIds do
					if cid == itemId then
						table.remove(agent.carryingIds, idx)
						break
					end
				end
				if agent.liftingId == itemId then
					agent.liftingId = nil
					agent.lift = nil
				end
			end
		elseif agent.targetId == itemId then
			if not IsTargetClaimable(host, state, agentId, item) then
				state.targetLocks[itemId] = nil
				agent.targetId = nil
			end
		else
			state.targetLocks[itemId] = nil
		end
	end
end

local function IsTargetUnreachable(agent: BruteAgent, itemId: string, now: number): boolean
	local untilAt = agent.unreachableTargets[itemId]
	if untilAt == nil then
		return false
	end
	if untilAt > now then
		return true
	end
	agent.unreachableTargets[itemId] = nil
	return false
end

local function AcquireNearestTarget(host: Host, state: State, agent: BruteAgent, now: number): Types.Item?
	if not host.isUnlocked(GameData.FacilityId.FastChute) then
		return nil
	end
	local bestItem: Types.Item? = nil
	local bestDist = math.huge
	for _, item in host.items do
		if IsTargetClaimable(host, state, agent.id, item) and not IsTargetUnreachable(agent, item.id, now) then
			local root = item.model.PrimaryPart
			if root then
				local dist = FlatDistance(agent.floorPos, root.Position)
				if dist < bestDist or (math.abs(dist - bestDist) < 1e-4 and (bestItem == nil or item.id < bestItem.id)) then
					bestDist = dist
					bestItem = item
				end
			end
		end
	end
	if bestItem then
		ReleaseTargetLock(state, agent)
		state.targetLocks[bestItem.id] = agent.id
		agent.targetId = bestItem.id
	end
	return bestItem
end

local function EnterSeekTarget(agent: BruteAgent): ()
	agent.state = "SeekTarget"
	agent.waypoints = {}
	agent.waypointIndex = 1
	agent.streetGoalActive = false
	ResetNav(agent.nav)
	if IsStandardChuteLayout() and agent.floorPos.Z > -49.0 then
		table.insert(agent.waypoints, Vector3.new(agent.floorPos.X, STREET_DECK_Y, -51.0))
	end
end

local function EnterCarryToChute(agent: BruteAgent): ()
	agent.state = "CarryToChute"
	agent.waypoints = BuildInwardWaypoints(agent.floorPos)
	agent.waypointIndex = 1
	agent.streetGoalActive = IsStandardChuteLayout() and agent.floorPos.Z <= -49.0
	ResetNav(agent.nav)
end

local function EnterReturnToPost(agent: BruteAgent): ()
	agent.state = "ReturnToPost"
	local spawnFloor = BruteSpawnFloor(agent.variant)
	if IsStandardChuteLayout() and agent.floorPos.Z <= -49.0 then
		agent.waypoints = { Vector3.new(spawnFloor.X, SIDEWALK_Y, -45.5), spawnFloor }
		agent.streetGoalActive = true
	else
		agent.waypoints = BuildReturnPostWaypoints(agent.floorPos, agent.variant)
		agent.streetGoalActive = false
	end
	agent.waypointIndex = 1
	ResetNav(agent.nav)
end

local REFERENCE_TORSO_SIZE = Vector3.new(2, 1.6, 1)

local function ResolveBruteCarrySupport(agent: BruteAgent): (BasePart?, Vector3, number)
	if agent.carryLevel >= 2 and agent.carryRig and agent.carryRig.Parent and agent.carryRig.PrimaryPart then
		return agent.carryRig.PrimaryPart, Vector3.one, agent.carryLevel
	end
	local torso = agent.model:FindFirstChild("UpperTorso") or agent.model:FindFirstChild("Torso")
	local support = if torso and torso:IsA("BasePart") then torso else agent.root
	if support.Name == "Torso" then
		return support, Vector3.new(support.Size.X / REFERENCE_TORSO_SIZE.X, 1, support.Size.Z / REFERENCE_TORSO_SIZE.Z), 1
	end
	return support, support.Size / REFERENCE_TORSO_SIZE, 1
end

local function BruteCarrySlotPose(agent: BruteAgent, slotIndex: number): CFrame
	local support, scale, effectiveLevel = ResolveBruteCarrySupport(agent)
	if support then
		return support.CFrame * CarryLayoutRules.SlotOffset(effectiveLevel, slotIndex - 1, scale)
	end
	if slotIndex <= 1 then
		return ShoulderPose(agent)
	end
	local rootPos = RootPosFromFloor(agent.floorPos)
	local torsoCf = FacingFrame(rootPos + Vector3.new(0, 0.2, 0), agent.facing)
	return torsoCf * CarryLayoutRules.SlotOffset(1, slotIndex - 1, Vector3.one)
end

local function SyncCarriedBodyPoses(host: Host, agent: BruteAgent): ()
	if Physics.ClientCarry.Enabled then return end
	for index, itemId in agent.carryingIds do
		if itemId ~= agent.liftingId then
			local item = host.items[itemId]
			if item and item.model.Parent ~= nil then
				SetModelPose(item.model, BruteCarrySlotPose(agent, index))
			end
		end
	end
end

function AutomationAgents.ClearBruteCarryAttributes(model: Model): ()
	model:SetAttribute("BruteCarrier", nil)
	model:SetAttribute("BruteCarryLevel", nil)
	model:SetAttribute("BruteCarryLayer", nil)
	model:SetAttribute("BruteLiftStarted", nil)
	model:SetAttribute("BruteDropStarted", nil)
	model:SetAttribute("BruteDropEnds", nil)
	model:SetAttribute("BruteDropTarget", nil)
end

local function DestroyWeaponExtras(agent: BruteAgent): ()
	for _, track in { agent.weaponIdleTrack, agent.weaponShootTrack } do
		if track then
			pcall(function(): ()
				track:Stop(0)
				track:Destroy()
			end)
		end
	end
	agent.weaponIdleTrack = nil
	agent.weaponShootTrack = nil
	agent.weaponMuzzle = nil
	if agent.weaponModel then
		agent.weaponModel:Destroy()
		agent.weaponModel = nil
	end
end

local function SyncBruteWeapon(agent: BruteAgent, weaponLevel: number): ()
	DestroyWeaponExtras(agent)
	agent.weaponLevel = weaponLevel
	local tier = BruteRules.GetWeaponTier(weaponLevel)
	local template = ModelTemplates.FindWeapon(tier.model)
	if not template then
		return
	end
	local cloned = template:Clone()
	local grip = if cloned:IsA("Tool") then cloned.Grip else CFrame.identity
	local container = Instance.new("Model")
	container.Name = "EquippedWeapon"
	for _, desc in cloned:GetDescendants() do
		if desc:IsA("LuaSourceContainer") then
			desc:Destroy()
		end
	end
	for _, child in cloned:GetChildren() do
		child.Parent = container
	end
	cloned:Destroy()

	local handle = container:FindFirstChild("Handle")
	if not handle or not handle:IsA("BasePart") then
		container:Destroy()
		return
	end
	container.PrimaryPart = handle
	for _, desc in container:GetDescendants() do
		if desc:IsA("BasePart") then
			desc.Anchored = false
			desc.CanCollide = false
			desc.CanTouch = false
			desc.CanQuery = false
			desc.Massless = true
			desc.CollisionGroup = "Default"
		end
	end

	local hand = agent.model:FindFirstChild("RightHand")
		or agent.model:FindFirstChild("Right Arm")
		or agent.model:FindFirstChild("RightLowerArm")
		or agent.model:FindFirstChild("UpperTorso")
		or agent.model:FindFirstChild("Torso")
	if not hand or not hand:IsA("BasePart") then
		container:Destroy()
		return
	end
	local gripAtt = hand:FindFirstChild("RightGripAttachment")
	local c0 = if gripAtt and gripAtt:IsA("Attachment")
		then gripAtt.CFrame
		elseif hand.Name == "Right Arm" then CFrame.new(0, -1, 0) * CFrame.Angles(-math.pi / 2, 0, 0)
		else CFrame.new(0, -hand.Size.Y * 0.4, 0)
	container:PivotTo(hand.CFrame * c0 * grip:Inverse())
	local weld = Instance.new("Weld")
	weld.Name = "BruteWeaponGrip"
	weld.Part0 = hand
	weld.Part1 = handle
	weld.C0 = c0
	weld.C1 = grip
	weld.Parent = handle
	container.Parent = agent.model
	agent.weaponModel = container

	local muzzle = container:FindFirstChild("MuzzleAttachment", true)
	if muzzle and muzzle:IsA("Attachment") then
		agent.weaponMuzzle = muzzle
	end

	local humanoid = agent.model:FindFirstChildOfClass("Humanoid")
	local animator = if humanoid then humanoid:FindFirstChildOfClass("Animator") else nil
	if humanoid and animator and animator:IsA("Animator") then
		if humanoid.RigType == Enum.HumanoidRigType.R6 then
			agent.weaponIdleTrack = LoadTrack(animator, Config.Assets.Animations.R6.ToolHold, true, Enum.AnimationPriority.Action2)
		else
			if tier.idleAnim ~= "" then
				agent.weaponIdleTrack = LoadTrack(animator, tier.idleAnim, true, Enum.AnimationPriority.Action2)
			end
			if tier.shootAnim ~= "" then
				agent.weaponShootTrack = LoadTrack(animator, tier.shootAnim, false, Enum.AnimationPriority.Action3)
			end
		end
	end
	if agent.mover then
		agent.mover:RefreshGravity()
	end
end

local function ComputeBruteCarryRigPose(agent: BruteAgent, rig: Model, dt: number): CFrame
	local targetLook = FlatUnit(agent.facing, agent.cartLook)
	local baseLook = agent.cartLook
	if baseLook:Dot(targetLook) < -0.98 then
		local side = Vector3.new(-targetLook.Z, 0, targetLook.X)
		baseLook = FlatUnit(baseLook + side * 0.1, targetLook)
	end
	local alpha = if dt > 0 then 1 - math.exp(-10 * dt) else 1
	agent.cartLook = FlatUnit(baseLook:Lerp(targetLook, alpha), targetLook)
	local trailDist = (rig:GetAttribute("TrailDistance") :: number?) or 4.5
	local groundOffset = (rig:GetAttribute("GroundOffset") :: number?) or 0
	local desiredPos = Vector3.new(agent.floorPos.X, agent.floorPos.Y + groundOffset, agent.floorPos.Z) - agent.cartLook * trailDist
	return CFrame.lookAt(desiredPos, desiredPos + agent.cartLook, Vector3.yAxis)
end

local function UpdateBruteCarryRig(agent: BruteAgent, dt: number): ()
	local rig = agent.carryRig
	if not rig or rig.Parent == nil or agent.carryRigMode ~= "Trail" then
		return
	end
	local desiredCf = ComputeBruteCarryRigPose(agent, rig, dt)
	if agent.carryRigMover then
		agent.carryRigMover:SetTarget(desiredCf)
	else
		rig:PivotTo(desiredCf)
	end
end

local function BruteCarryCount(agent: BruteAgent): number
	return #agent.carryingIds + #agent.carryingOverflowQualities
end

local function AdvanceAfterPickupCooldown(host: Host, state: State, agent: BruteAgent, now: number): ()
	if BruteCarryCount(agent) == 0 then
		if AcquireNearestTarget(host, state, agent, now) then
			EnterSeekTarget(agent)
		else
			EnterReturnToPost(agent)
		end
		return
	end
	local capacity = BruteRules.GetCarryTier(agent.carryLevel).capacity
	if BruteCarryCount(agent) < capacity and AcquireNearestTarget(host, state, agent, now) then
		EnterSeekTarget(agent)
	else
		EnterCarryToChute(agent)
	end
end

local function EnterAfterPickup(host: Host, state: State, agent: BruteAgent, now: number): ()
	ReleaseTargetLock(state, agent)
	agent.isShootingTarget = false
	agent.streetGoalActive = false
	ResetNav(agent.nav)
	local cooldown = Config.Automation.Brute.PickupCooldownSeconds
	if cooldown > 0 then
		agent.state = "PostPickupCooldown"
		agent.stateEndsAt = now + cooldown
		agent.waypoints = {}
		agent.waypointIndex = 1
		return
	end
	AdvanceAfterPickupCooldown(host, state, agent, now)
end

local function SyncBruteCarryAttributes(agent: BruteAgent): ()
	local count = BruteCarryCount(agent)
	local capacity = BruteRules.GetCarryTier(agent.carryLevel).capacity
	agent.model:SetAttribute("BruteCarryId", agent.id)
	agent.model:SetAttribute("CarryBodyCount", count)
	agent.model:SetAttribute("CarryCapacity", capacity)
	if agent.carryRig and agent.carryRig.Parent ~= nil then
		agent.carryRig:SetAttribute("BruteCarryId", agent.id)
		agent.carryRig:SetAttribute("CarryBodyCount", count)
		agent.carryRig:SetAttribute("CarryCapacity", capacity)
	end
end

local function SyncBruteCarryRig(state: State, agent: BruteAgent, carryLevel: number): ()
	if agent.carryRigMover then
		agent.carryRigMover:Destroy()
		agent.carryRigMover = nil
	end
	if agent.carryRig then
		agent.carryRig:Destroy()
		agent.carryRig = nil
	end
	agent.carryRigMode = nil
	agent.carryLevel = carryLevel
	local tier = BruteRules.GetCarryTier(carryLevel)
	if tier.model == "" then
		SyncBruteCarryAttributes(agent)
		if agent.mover then
			agent.mover:RefreshGravity()
		end
		return
	end
	local template = ModelTemplates.FindCarryRig(tier.model)
	if not template or not template.PrimaryPart then
		SyncBruteCarryAttributes(agent)
		if agent.mover then
			agent.mover:RefreshGravity()
		end
		return
	end
	local mode = template:GetAttribute("CarryMode")
	if mode == "Trail" then
		local rig = template:Clone()
		rig.Name = agent.id .. "_CarryRig"
		rig:SetAttribute("CarryMode", "Trail")
		local rootPart = rig.PrimaryPart :: BasePart
		for _, desc in rig:GetDescendants() do
			if desc:IsA("BasePart") then
				desc.Anchored = false
				desc.CanCollide = false
				desc.CanTouch = false
				desc.CanQuery = false
				desc.Massless = (desc ~= rootPart)
				desc.CollisionGroup = "Default"
			end
		end
		rig.Parent = state.folder
		agent.carryRig = rig
		agent.carryRigMode = "Trail"
		agent.cartLook = FlatUnit(agent.facing, -Vector3.zAxis)
		local initialCf = ComputeBruteCarryRigPose(agent, rig, 0)
		agent.carryRigMover = KinematicMover.Attach(rig, rootPart, initialCf)
	else
		local torso = agent.model:FindFirstChild("UpperTorso") or agent.model:FindFirstChild("Torso")
		local offset = template:GetAttribute("MountOffset")
		if not torso or not torso:IsA("BasePart") or typeof(offset) ~= "CFrame" then
			SyncBruteCarryAttributes(agent)
			if agent.mover then
				agent.mover:RefreshGravity()
			end
			return
		end
		local rig = template:Clone()
		local root = rig.PrimaryPart :: BasePart
		rig.Name = "CarryBackRig"
		rig:SetAttribute("CarryMode", "Back")
		rig:PivotTo(torso.CFrame * offset)
		for _, desc in rig:GetDescendants() do
			if desc:IsA("BasePart") then
				desc.Anchored = false
				desc.CanCollide = false
				desc.CanTouch = false
				desc.CanQuery = false
				desc.Massless = true
				desc.CollisionGroup = "Default"
			end
		end
		local weld = Instance.new("WeldConstraint")
		weld.Name, weld.Part0, weld.Part1 = "TorsoMount", torso, root
		weld.Parent = root
		rig.Parent = agent.model
		agent.carryRig = rig
		agent.carryRigMode = "Back"
	end
	SyncBruteCarryAttributes(agent)
	if agent.mover then
		agent.mover:RefreshGravity()
	end
end

local function BrutePickupBody(state: State, agent: BruteAgent, item: Types.Item, now: number): ()
	if #agent.carryingIds >= Config.Player.Interaction.CarryVisibleLimit then
		local host = state.host
		local quality = item.quality or 1
		table.insert(agent.carryingOverflowQualities, quality)
		AutomationAgents.ClearBruteCarryAttributes(item.model)
		if state.targetLocks[item.id] == agent.id then
			state.targetLocks[item.id] = nil
		end
		local support, scale, effectiveLevel = ResolveBruteCarrySupport(agent)
		if Physics.ClientCarry.Enabled and support then
			Carry.BeginOverflowPickup(item, support, scale, effectiveLevel, #agent.carryingIds, now, nil, agent.id)
		else
			Carry.Detach(item, false)
			NPC.StopMotion(item)
			host.items[item.id] = nil
			if item.model.Parent ~= nil then
				item.model:Destroy()
			end
		end
		agent.targetId = nil
		agent.liftingId = nil
		agent.lift = nil
		local slash = agent.tracks.slash
		if slash and slash.IsPlaying then slash:Stop(Config.Npc.Movement.MotionFadeSeconds) end
		StopBruteShootTrack(agent)
		SyncBruteCarryAttributes(agent)
		host.changed()
		EnterAfterPickup(host, state, agent, now)
		return
	end
	local from = item.model:GetPivot()
	Carry.Detach(item, false)
	NPC.StopMotion(item)
	local support, scale, effectiveLevel = ResolveBruteCarrySupport(agent)
	local layer = #agent.carryingIds
	if Physics.ClientCarry.Enabled then
		Carry.SetSlot(item, assert(support), scale, effectiveLevel, layer, now, agent.id)
	else
		for _, part in item.model:GetDescendants() do
			if part:IsA("BasePart") then
				part.Anchored = true
				part.CanCollide = false
				part.CanTouch = false
				part.CanQuery = false
				part.AssemblyLinearVelocity = Vector3.zero
				part.AssemblyAngularVelocity = Vector3.zero
			end
		end
	end
	item.location = "BruteCarried"
	item.motionState = "Carried"
	item.streetSlot = false
	item.version += 1
	if not item.carrySlot then item.model:SetAttribute("PhysicsMode", "Carried") end
	item.model:SetAttribute("MotionState", "Carried")
	item.model:SetAttribute("BruteCarrier", agent.id)
	item.model:SetAttribute("BruteCarryLevel", effectiveLevel)
	item.model:SetAttribute("BruteCarryLayer", layer)
	item.model:SetAttribute("BruteLiftStarted", now)
	item.model:SetAttribute("BruteDropStarted", nil)
	item.model:SetAttribute("BruteDropEnds", nil)
	item.model:SetAttribute("BruteDropTarget", nil)
	state.targetLocks[item.id] = agent.id
	agent.targetId = nil
	table.insert(agent.carryingIds, item.id)
	agent.liftingId = item.id
	agent.state = "LiftBody"
	agent.lift = { from = from, started = now }
	local slash = agent.tracks.slash
	if slash and slash.IsPlaying then slash:Stop(Config.Npc.Movement.MotionFadeSeconds) end
	StopBruteShootTrack(agent)
	SyncBruteCarryAttributes(agent)
end

local BruteReachFraction = 0.30
local BruteReachDepth = 0.32
local BruteReachLean = math.rad(16)
local BruteLiftArc = 0.42

local function SmoothStep(t: number): number
	return t * t * (3 - 2 * t)
end

local function BruteDepositAllBodies(host: Host, state: State, agent: BruteAgent, now: number): boolean
	if BruteCarryCount(agent) == 0 then
		return false
	end
	local ids = table.clone(agent.carryingIds)
	table.clear(agent.carryingIds)
	local overflowQualities = table.clone(agent.carryingOverflowQualities)
	table.clear(agent.carryingOverflowQualities)
	agent.liftingId = nil
	agent.lift = nil
	table.clear(agent.dropStartPoses)
	local fastChuteUnlocked = host.isUnlocked(GameData.FacilityId.FastChute)
	local deposited = false
	for _, itemId in ids do
		if state.targetLocks[itemId] == agent.id then
			state.targetLocks[itemId] = nil
		end
		if agent.targetId == itemId then
			agent.targetId = nil
		end
		local item = host.items[itemId]
		if item and item.location == "BruteCarried" and item.model.Parent ~= nil then
			if item.carrySlot then Carry.Detach(item, false) end
			AutomationAgents.ClearBruteCarryAttributes(item.model)
			item.model:SetAttribute("PhysicsMode", nil)
			item.model:SetAttribute("MotionState", "Static")
			for _, part in item.model:GetDescendants() do
				if part:IsA("BasePart") then
					part.CanQuery = part.Name ~= "HumanoidRootPart" and part:GetAttribute("Paintable") == true
				end
			end
			if fastChuteUnlocked then
				host.pushChuteItem(item)
			else
				Carry.Drop(item, agent.floorPos, false)
			end
			deposited = true
		end
	end
	if fastChuteUnlocked then
		for _, quality in overflowQualities do
			host.pushChuteOverflow(quality)
			deposited = true
		end
	end
	SyncBruteCarryAttributes(agent)
	if deposited and fastChuteUnlocked then
		host.replenishChuteVisible()
		host.stepAutomation(now)
	end
	return deposited
end

local missingBruteTemplate: { [string]: boolean } = {}
local missingClerkTemplate = false

local function PrepareClonedAgent(model: Model, agentId: string, role: string): BasePart
	model.Name = agentId
	model:SetAttribute("AgentId", agentId)
	model:SetAttribute("AgentRole", role)
	model:SetAttribute("Paintable", nil)
	model:SetAttribute("SurfaceVersion", nil)
	model:SetAttribute("GroundPresentation", nil)

	local root = model.PrimaryPart or model:FindFirstChild("HumanoidRootPart")
	assert(root and root:IsA("BasePart"), "Agent rig requires HumanoidRootPart")
	model.PrimaryPart = root

	for _, desc in model:GetDescendants() do
		if desc:IsA("LuaSourceContainer") then
			desc:Destroy()
		elseif desc:IsA("BasePart") then
			desc:SetAttribute("Paintable", nil)
			desc:SetAttribute("SurfaceVersion", nil)
			desc.Anchored = false
			desc.CanCollide = false
			desc.CanTouch = false
			desc.CanQuery = false
			desc.Massless = (desc ~= root)
			desc.CollisionGroup = "Default"
			if desc == root then
				desc.Transparency = 1
			end
		end
	end

	local humanoid = model:FindFirstChildOfClass("Humanoid")
	if humanoid then
		humanoid.DisplayDistanceType = Enum.HumanoidDisplayDistanceType.None
		humanoid.HealthDisplayType = Enum.HumanoidHealthDisplayType.AlwaysOff
		humanoid.EvaluateStateMachine = false
		humanoid.PlatformStand = true
		humanoid.AutoRotate = false
		humanoid.BreakJointsOnDeath = false
		humanoid.WalkSpeed = 0
	end

	return root
end

local function SpawnBrute(state: State, variant: number, now: number): ()
	local agentId = "Brute" .. tostring(variant)
	local templateName = if variant == 1 then "HellBrute_1" else "HellBrute_2"
	local template = ModelTemplates.FindCharacter(templateName)
	if not template then
		if not missingBruteTemplate[templateName] then
			missingBruteTemplate[templateName] = true
			warn(string.format("[AutomationAgents] Missing ReplicatedStorage.Models.Characters.%s", templateName))
		end
		return
	end
	local model = template:Clone()
	local root = PrepareClonedAgent(model, templateName, "Brute")
	local floorPos = BruteSpawnFloor(variant)
	local facing = -Vector3.zAxis
	local initialPose = FacingFrame(RootPosFromFloor(floorPos), facing)
	model.Parent = state.folder
	local mover = KinematicMover.Attach(model, root, initialPose)
	local tracks = LoadAgentTracks(model)
	local levels = if state.host.getBruteLevels then state.host.getBruteLevels(variant) else nil
	local weaponLevel = if levels and levels.weapon then levels.weapon else 1
	local carryLevel = if levels and levels.carryTool then levels.carryTool else 1
	local agent: BruteAgent = {
		id = agentId,
		facilityId = if variant == 1 then GameData.FacilityId.Brute1 else GameData.FacilityId.Brute2,
		variant = variant,
		model = model,
		root = root,
		mover = mover,
		tracks = tracks,
		motionState = "",
		floorPos = floorPos,
		facing = facing,
		state = "IdleAtPost",
		targetId = nil,
		carryingIds = {},
		carryingOverflowQualities = {},
		liftingId = nil,
		nextHitAt = now,
		pickupReadyAt = 0,
		stateEndsAt = 0,
		dropStartPoses = {},
		waypoints = {},
		waypointIndex = 1,
		nav = CreateNavState(),
		unreachableTargets = {},
		streetGoalActive = false,
		isShootingTarget = false,
		shootLockUntil = 0,
		retargetAt = 0,
		weaponLevel = weaponLevel,
		carryLevel = carryLevel,
		weaponModel = nil,
		weaponMuzzle = nil,
		weaponIdleTrack = nil,
		weaponShootTrack = nil,
		swingTrailSeq = 0,
		carryRig = nil,
		carryRigMode = nil,
		carryRigMover = nil,
		cartLook = facing,
	}
	SyncBruteWeapon(agent, weaponLevel)
	SyncBruteCarryRig(state, agent, carryLevel)
	agent.motionState = SetAgentMotion(tracks, agent.motionState, "Idle")
	if agent.weaponIdleTrack then
		pcall(function(): ()
			(agent.weaponIdleTrack :: AnimationTrack):Play(Config.Npc.Movement.MotionFadeSeconds)
		end)
	end
	state.brutes[agentId] = agent
end

local function SpawnClerk(state: State): ()
	local template = ModelTemplates.FindCharacter("AutoClerk")
	if not template then
		if not missingClerkTemplate then
			missingClerkTemplate = true
			warn("[AutomationAgents] Missing ReplicatedStorage.Models.Characters.AutoClerk")
		end
		return
	end
	local cloned = template:Clone()
	if not cloned:IsA("Model") then
		cloned:Destroy()
		return
	end
	local model = cloned
	-- 只复制定位与批次，避免客户端在服务器移动的关节上叠加数十 studs 的取货偏移。
	for _, child in model:GetChildren() do
		if child ~= model.PrimaryPart then
			child:Destroy()
		end
	end
	local root = PrepareClonedAgent(model, "AutoClerk", "Clerk")
	local floorPos = ClerkSpawnFloor()
	local facing = Vector3.zAxis
	local height = model:GetAttribute("HoverHeight")
	local hoverHeight = if typeof(height) == "number" then height else 1.2
	local initialPose = FacingFrame(floorPos + Vector3.yAxis * hoverHeight, facing)
	model:SetAttribute("ClerkPhase", "IdleAtStation")
	model.Parent = state.folder
	local mover = KinematicMover.Attach(model, root, initialPose)
	local clerk: ClerkAgent = {
		id = "AutoClerk",
		model = model,
		root = root,
		mover = mover,
		hoverHeight = hoverHeight,
		floorPos = floorPos,
		facing = facing,
		state = "IdleAtStation",
		carryingPotions = 0,
		carryingBaseValue = 0,
		carryingQualities = {},
		carryingQualityCounts = {},
		retryAt = 0,
		warnedLimit = false,
		nav = CreateNavState(),
	}
	state.clerk = clerk
end

-- 创建并绑定自动化 AI 状态容器（随宿主生命周期或作用域销毁自动释放）
function AutomationAgents.New(host: Host): State
	local folder = Instance.new("Folder")
	folder.Name = "AutomationAgents"
	folder.Parent = host.runtime
	local rayParams = RaycastParams.new()
	rayParams.FilterType = Enum.RaycastFilterType.Exclude
	rayParams.RespectCanCollide = true
	local state: State = {
		host = host,
		folder = folder,
		destroyed = false,
		lastTick = nil,
		destroyingConn = nil,
		brutes = {},
		clerk = nil,
		targetLocks = {},
		rayParams = rayParams,
		rayExcluded = {},
		rayFilterDirty = true,
		clerkPathCache = {},
		unlockedMask = 0,
	}
	local hasDestroying, destroyingSignal = pcall(function(): RBXScriptSignal
		return folder.Destroying
	end)
	if hasDestroying and destroyingSignal then
		host.scope:Own(folder)
		state.destroyingConn = destroyingSignal:Once(function(): ()
			AutomationAgents.Destroy(state)
		end)
	elseif host.scope.alive then
		host.scope.instances[folder] = true
	end
	return state
end

-- 根据当前已解锁的 A01/A02/A05 设施按需生成对应 AI 代理模型
function AutomationAgents.SyncUnlocked(state: State, now: number): ()
	if state.destroyed then
		return
	end
	if state.lastTick == nil then
		state.lastTick = now
	end
	local isUnlocked = state.host.isUnlocked
	local mask = ComputeUnlockedMask(isUnlocked)
	if mask ~= state.unlockedMask then
		state.unlockedMask = mask
		table.clear(state.clerkPathCache)
		if state.clerk then
			ResetNav(state.clerk.nav)
		end
	end
	if isUnlocked(GameData.FacilityId.Brute1) and not state.brutes.Brute1 then
		SpawnBrute(state, 1, now)
	end
	if isUnlocked(GameData.FacilityId.Brute2) and not state.brutes.Brute2 then
		SpawnBrute(state, 2, now)
	end
	if isUnlocked(GameData.FacilityId.AutoClerk) and not state.clerk then
		SpawnClerk(state)
	end
end

local nextBruteBulletId = 0

local function TargetPosition(item: Types.Item): Vector3?
	local torso = item.model:FindFirstChild("UpperTorso")
	if torso and torso:IsA("BasePart") then
		return torso.Position
	end
	local primary = item.model.PrimaryPart
	return if primary then primary.Position else nil
end

local function HasClearLineOfSight(host: Host, state: State, origin: Vector3, targetPos: Vector3): boolean
	local delta = targetPos - origin
	local dist = delta.Magnitude
	if dist <= 1.5 then
		return true
	end
	local params = GetSharedRayParams(host, state)
	local hit = workspace:Raycast(origin, delta, params)
	if not hit then
		return true
	end
	return hit.Distance >= dist - 1.5
end

local function ApplyBruteBulletHit(
	host: Host,
	item: Types.Item,
	direction: Vector3?,
	damage: number,
	attackerPos: Vector3,
	now: number
): ()
	local hitPos = TargetPosition(item) or attackerPos
	local pushDir = if direction then FlatUnit(direction, -Vector3.zAxis) else nil
	NPC.Hit(item, pushDir, damage, nil, attackerPos, host.items, "Automation", nil)
	Net.Broadcast({
		kind = "Hit",
		actor = 0,
		id = item.id,
		version = item.version,
		hits = item.hits,
		hp = item.hp,
		maxHp = item.maxHp,
		damage = damage,
		isHeadshot = false,
		damageSource = "Direct",
		started = now,
		direction = pushDir or Vector3.zAxis,
		position = hitPos,
	})
end

local function CollectRayTargets(
	host: Host,
	state: State,
	origin: Vector3,
	rayDir: Vector3,
	maxRange: number,
	maxCount: number,
	radiusBonus: number,
	preferredPrimary: Types.Item?
): { { item: Types.Item, pos: Vector3, proj: number } }
	local band = 2.5 + radiusBonus
	local hits: { { item: Types.Item, pos: Vector3, proj: number } } = {}
	for _, candidate in host.items do
		if candidate.kind == "Body" and candidate.location == "Street" and candidate.hits < Config.Npc.Street.StunHits and candidate.tunnelProtected ~= true then
			local pos = TargetPosition(candidate)
			if pos then
				local toCandidate = pos - origin
				local proj = toCandidate:Dot(rayDir)
				if proj > 0 and proj <= maxRange then
					local perpDist = (toCandidate - rayDir * proj).Magnitude
					if perpDist <= band and HasClearLineOfSight(host, state, origin, pos) then
						table.insert(hits, { item = candidate, pos = pos, proj = proj })
					end
				end
			end
		end
	end
	table.sort(hits, function(a, b): boolean
		if a.item == preferredPrimary and b.item ~= preferredPrimary then
			return true
		end
		if b.item == preferredPrimary and a.item ~= preferredPrimary then
			return false
		end
		return a.proj < b.proj
	end)
	if maxCount >= 0 and #hits > maxCount then
		for i = #hits, maxCount + 1, -1 do
			table.remove(hits, i)
		end
	end
	return hits
end

local function BruteMuzzlePosition(agent: BruteAgent): Vector3
	local muzzle = agent.weaponMuzzle
	if muzzle and muzzle:IsDescendantOf(agent.model) then
		local ok, worldPos = pcall(function(): Vector3
			return muzzle.WorldPosition
		end)
		if ok and typeof(worldPos) == "Vector3" then
			return worldPos
		end
	end
	return RootPosFromFloor(agent.floorPos) + Vector3.new(0, 1.5, 0) + agent.facing * 1.2
end

local function FireBruteWeapon(
	host: Host,
	state: State,
	agent: BruteAgent,
	targetItem: Types.Item,
	targetPos: Vector3,
	now: number
): ()
	local tier = BruteRules.GetWeaponTier(agent.weaponLevel)
	local muzzlePos = BruteMuzzlePosition(agent)
	local aimVec = targetPos - muzzlePos
	local baseDir = if aimVec.Magnitude > 0.001 then aimVec.Unit else agent.facing
	agent.nextHitAt = now + BulletPassiveRules.GetEffectiveFireInterval(tier)

	if BruteRules.IsMeleeWeapon(agent.weaponLevel) then
		if agent.tracks.slash then
			pcall(function(): ()
				(agent.tracks.slash :: AnimationTrack):Play(Config.Combat.Melee.AnimationFade)
			end)
		end
		local weaponModel = agent.weaponModel
		local swingAnchor = if weaponModel then weaponModel:FindFirstChild("SwingTrailAnchor", true) else nil
		if swingAnchor then
			agent.swingTrailSeq += 1
			local seq = agent.swingTrailSeq
			swingAnchor:SetAttribute("VfxActive", true)
			task.delay(Config.Combat.Melee.SwingTrailSeconds, function(): ()
				if swingAnchor.Parent and agent.swingTrailSeq == seq then
					swingAnchor:SetAttribute("VfxActive", false)
				end
			end)
		end
		Net.Broadcast({
			kind = "Swing",
			actor = -agent.variant,
			weaponLevel = agent.weaponLevel,
			bruteWeapon = true,
			started = now,
			position = agent.floorPos,
		})
		local pose = FacingFrame(RootPosFromFloor(agent.floorPos), agent.facing)
		local sweepOrigin = pose.Position + Vector3.new(0, 1.5, 0)
		local hitTargets: { { item: Types.Item, dir: Vector3 } } = {}
		for _, candidate in host.items do
			if candidate.kind ~= "Body" or candidate.location ~= "Street" or candidate.hits >= Config.Npc.Street.StunHits or candidate.tunnelProtected == true then continue end
			local candPos = if candidate == targetItem then targetPos else TargetPosition(candidate)
			local rayOrigin = if candidate == targetItem then muzzlePos else sweepOrigin
			if not candPos or MeleeHitbox.GetTargetDistance(pose, candPos, tier.range) == nil
				or not HasClearLineOfSight(host, state, rayOrigin, candPos)
			then
				continue
			end
			local entry = { item = candidate, dir = FlatUnit(candPos - pose.Position, agent.facing) }
			if candidate == targetItem then
				table.insert(hitTargets, 1, entry)
			else
				table.insert(hitTargets, entry)
			end
		end
		for _, entry in hitTargets do
			local willStun = PersonalRules.RemainingNpcHp(entry.item.hp, entry.item.hits, tier.damage, entry.item.maxHp) <= 0
			local knockDir: Vector3? = if tier.knockback > 0 or willStun then entry.dir else nil
			ApplyBruteBulletHit(host, entry.item, knockDir, tier.damage, agent.floorPos, now)
		end
		if targetItem.hits >= Config.Npc.Street.StunHits then
			agent.pickupReadyAt = now + 0.12
		end
		return
	end

	if agent.weaponShootTrack then
		pcall(function(): ()
			(agent.weaponShootTrack :: AnimationTrack):Play(Config.Combat.Melee.AnimationFade)
		end)
	end

	local halfCount = math.max(0, tier.pelletHalfCount)
	local spreadRadians = math.rad(tier.spreadAngle)
	local pierceCount = BulletPassiveRules.GetPierceCount(tier)
	local maxHitsPerRay = if pierceCount < 0 then -1 else (1 + pierceCount)
	local radiusBonus = BulletPassiveRules.GetBulletRadiusBonus(tier)
	local isHitscan = BruteRules.IsHitscanWeapon(agent.weaponLevel)
	local rayParams = if isHitscan then GetSharedRayParams(host, state) else nil
	local bullets: { Types.FireBulletNetInfo } = {}
	local scatterIndex = 0
	for offset = -halfCount, halfCount do
		nextBruteBulletId += 1
		local dir = if offset == 0 then baseDir else PersonalRules.RotateDirectionYaw(baseDir, offset * spreadRadians)
		local preferred = if offset == 0 then targetItem else nil
		local rayHits = CollectRayTargets(host, state, muzzlePos, dir, tier.range, maxHitsPerRay, radiusBonus, preferred)
		local endPos: Vector3? = nil
		if isHitscan then
			local wallHit = if rayParams then workspace:Raycast(muzzlePos, dir * tier.range, rayParams) else nil
			local maxEnd = if wallHit then wallHit.Position else muzzlePos + dir * tier.range
			if pierceCount >= 0 and #rayHits > pierceCount then
				endPos = rayHits[#rayHits].pos
			else
				endPos = maxEnd
			end
		end
		table.insert(bullets, {
			bulletId = nextBruteBulletId,
			origin = muzzlePos,
			direction = dir,
			scatterIndex = scatterIndex,
			endPosition = endPos,
		})
		for hitIdx, entry in rayHits do
			local hitTarget = entry.item
			local damage = BulletPassiveRules.GetBulletHitDamage(tier, scatterIndex, hitIdx - 1)
			local willStun = PersonalRules.RemainingNpcHp(hitTarget.hp, hitTarget.hits, damage, hitTarget.maxHp) <= 0
			local knockDir: Vector3? = if tier.knockback > 0 or willStun then dir else nil
			ApplyBruteBulletHit(host, hitTarget, knockDir, damage, agent.floorPos, now)
			if host.applyBruteGunPassives then
				host.applyBruteGunPassives(-agent.variant, tier, hitTarget.id, hitTarget, entry.pos, now)
			end
		end
		scatterIndex += 1
	end

	Net.Broadcast({
		kind = "RemoteBulletsFired",
		actor = -agent.variant,
		weaponLevel = agent.weaponLevel,
		bruteWeapon = true,
		started = now,
		bullets = bullets,
	})

	if tier.explosionRadius > 0 then
		Net.Broadcast({
			kind = "BulletExplosion",
			actor = -agent.variant,
			position = targetPos,
			explosionRadius = tier.explosionRadius,
		})
		local radiusSq = tier.explosionRadius * tier.explosionRadius
		local aoeTargets: { Types.Item } = {}
		for _, candidate in host.items do
			if candidate ~= targetItem and candidate.kind == "Body" and candidate.location == "Street" and candidate.hits < Config.Npc.Street.StunHits and candidate.tunnelProtected ~= true then
				local candidatePos = TargetPosition(candidate)
				if candidatePos then
					local dx = candidatePos.X - targetPos.X
					local dz = candidatePos.Z - targetPos.Z
					if dx * dx + dz * dz <= radiusSq and math.abs(candidatePos.Y - targetPos.Y) <= Config.Combat.Gun.HitboxHeight then
						if HasClearLineOfSight(host, state, targetPos + Vector3.new(0, 0.5, 0), candidatePos) then
							table.insert(aoeTargets, candidate)
						end
					end
				end
			end
		end
		for _, aoeItem in aoeTargets do
			local aoePos = TargetPosition(aoeItem) or targetPos
			ApplyBruteBulletHit(host, aoeItem, aoePos - targetPos, tier.damage, targetPos, now)
		end
	end

	if targetItem.hits >= Config.Npc.Street.StunHits then
		agent.pickupReadyAt = now + 0.12
	end
end

local function ValidateCarryingIds(host: Host, state: State, agent: BruteAgent): boolean
	local changed = false
	local kept: { string } = {}
	for _, itemId in agent.carryingIds do
		local item = host.items[itemId]
		if item and item.location == "BruteCarried" and item.model.Parent ~= nil and item.model.PrimaryPart then
			local slot = item.carrySlot
			if slot and not slot.drop and (slot.layer ~= #kept or not item.carrySupport or not item.carrySupport.Parent) then
				local support, scale, level = ResolveBruteCarrySupport(agent)
				if support and Carry.SetSlot(item, support, scale, level, #kept, workspace:GetServerTimeNow(), agent.id) then
					item.model:SetAttribute("BruteCarryLayer", #kept)
					changed = true
				end
			end
			table.insert(kept, itemId)
		else
			if state.targetLocks[itemId] == agent.id then
				state.targetLocks[itemId] = nil
			end
			if agent.liftingId == itemId then
				agent.liftingId = nil
				agent.lift = nil
			end
		end
	end
	local removedAny = #kept ~= #agent.carryingIds
	agent.carryingIds = kept
	if removedAny then
		SyncBruteCarryAttributes(agent)
		changed = true
	end
	return changed
end

local function SyncBruteWeaponIdle(agent: BruteAgent, _wantMotion: string): ()
	local track = agent.weaponIdleTrack
	if not track then
		return
	end
	if not track.IsPlaying then
		pcall(function(): ()
			track:Play(Config.Npc.Movement.MotionFadeSeconds)
		end)
	end
end

local function AdvanceBruteStreetGoal(
	host: Host,
	state: State,
	agent: BruteAgent,
	speed: number,
	now: number,
	dt: number
): boolean
	if agent.streetGoalActive and agent.waypointIndex <= #agent.waypoints then
		local navCfg = Config.Automation.Navigation
		local goal = agent.waypoints[agent.waypointIndex]
		if FlatDistance(agent.floorPos, goal) <= 0.15 then
			agent.waypointIndex += 1
			agent.streetGoalActive = false
			ResetNav(agent.nav)
		elseif HasClearWalkPath(host, state, agent.floorPos, goal, navCfg.BruteAgentRadius, 0.5) then
			ResetNav(agent.nav)
			local nextPos, nextFacing, reached = AdvanceTowards(host, state, agent.floorPos, agent.facing, goal, speed, dt)
			agent.floorPos = nextPos
			agent.facing = SmoothFacing(agent.facing, nextFacing, dt, BRUTE_WALK_TURN_RATE)
			if reached then
				agent.waypointIndex += 1
				agent.streetGoalActive = false
			end
			return agent.waypointIndex > #agent.waypoints
		else
			if agent.nav.routeKey ~= agent.state then
				ResetNav(agent.nav)
				agent.nav.routeKey = agent.state
			end
			if agent.nav.waypointIndex <= #agent.nav.waypoints then
				local nextPos, nextFacing, finished = AdvanceNavWaypoints(
					host,
					state,
					agent.floorPos,
					agent.facing,
					agent.nav,
					speed,
					dt,
					BRUTE_WALK_TURN_RATE
				)
				agent.floorPos = nextPos
				agent.facing = nextFacing
				if finished and FlatDistance(agent.floorPos, goal) <= 0.8 then
					agent.waypointIndex += 1
					agent.streetGoalActive = false
					ResetNav(agent.nav)
				end
			elseif agent.nav.fallbackDirect or agent.nav.failCount >= navCfg.FallbackDirectAfterFailures then
				agent.nav.fallbackDirect = true
				local nextPos, nextFacing, reached = AdvanceTowards(host, state, agent.floorPos, agent.facing, goal, speed, dt)
				agent.floorPos = nextPos
				agent.facing = SmoothFacing(agent.facing, nextFacing, dt, BRUTE_WALK_TURN_RATE)
				if reached then
					agent.waypointIndex += 1
					agent.streetGoalActive = false
					ResetNav(agent.nav)
				end
			elseif not agent.nav.computing and now >= agent.nav.nextRetryAt then
				RequestNavPathAsync(
					state,
					agent.nav,
					agent.floorPos,
					goal,
					navCfg.BruteAgentRadius,
					navCfg.BruteAgentHeight,
					0.8,
					now,
					nil,
					nil
				)
			end
			return agent.waypointIndex > #agent.waypoints
		end
	end
	return AdvanceWaypoints(host, state, agent, speed, dt)
end

local function StepBruteSeekMove(
	host: Host,
	state: State,
	agent: BruteAgent,
	targetItem: Types.Item,
	targetFloor: Vector3,
	losStopRange: number,
	acceptRange: number,
	speed: number,
	now: number,
	dt: number
): ()
	local navCfg = Config.Automation.Navigation
	if HasClearWalkPath(host, state, agent.floorPos, targetFloor, navCfg.BruteAgentRadius, losStopRange) then
		ResetNav(agent.nav)
		local nextPos, nextFacing = AdvanceTowards(host, state, agent.floorPos, agent.facing, targetFloor, speed, dt)
		agent.floorPos = nextPos
		agent.facing = SmoothFacing(agent.facing, nextFacing, dt, BRUTE_WALK_TURN_RATE)
		return
	end

	local nav = agent.nav
	local needNewRoute = nav.routeKey ~= targetItem.id
	local shiftedFar = nav.lastRequestedGoal == nil
		or FlatDistance(nav.lastRequestedGoal, targetFloor) >= navCfg.BruteRepathTargetShift
	local hasWaypoints = nav.waypointIndex <= #nav.waypoints
	if not nav.computing then
		if needNewRoute or (not hasWaypoints and now >= nav.nextRetryAt) or (now - nav.lastRequestAt >= navCfg.BruteRepathInterval and shiftedFar) then
			if needNewRoute then
				ResetNav(nav)
				nav.routeKey = targetItem.id
			end
			local failedItemId = targetItem.id
			RequestNavPathAsync(
				state,
				nav,
				agent.floorPos,
				targetFloor,
				navCfg.BruteAgentRadius,
				navCfg.BruteAgentHeight,
				acceptRange,
				now,
				nil,
				function(): ()
					agent.unreachableTargets[failedItemId] = now + navCfg.BruteUnreachableCooldown
					if agent.targetId == failedItemId then
						ReleaseTargetLock(state, agent)
						ResetNav(agent.nav)
					end
				end
			)
		end
	end

	if nav.waypointIndex <= #nav.waypoints then
		local nextPos, nextFacing = AdvanceNavWaypoints(
			host,
			state,
			agent.floorPos,
			agent.facing,
			nav,
			speed,
			dt,
			BRUTE_WALK_TURN_RATE
		)
		agent.floorPos = nextPos
		agent.facing = nextFacing
	end
end

local function StepBrute(host: Host, state: State, agent: BruteAgent, now: number, dt: number): boolean
	local changed = false
	local speed = Config.Automation.Brute.WalkSpeed
	local wantMotion = "Idle"
	local liftBend = 0

	if agent.state == "DropInChute" then
		agent.isShootingTarget = false
		local topPos = ChuteDropPos()
		local duration = math.max(Config.Automation.Brute.DropDuration, 0.01)
		local remaining = math.max(0, agent.stateEndsAt - now)
		local alpha = math.clamp(1 - remaining / duration, 0, 1)
		for index, itemId in agent.carryingIds do
			local item = host.items[itemId]
			if item and not item.carrySlot and item.model.Parent ~= nil then
				local startPos = agent.dropStartPoses[itemId] or BruteCarrySlotPose(agent, index).Position
				local pos = startPos:Lerp(topPos, alpha) + Vector3.yAxis * math.sin(alpha * math.pi) * 1.1
				SetModelPose(item.model, CFrame.new(pos) * CFrame.Angles(math.pi / 2, 0, 0))
			end
		end
		if now >= agent.stateEndsAt then
			if BruteDepositAllBodies(host, state, agent, now) then
				changed = true
			end
			agent.state = "ExitShop"
			agent.waypoints = BuildOutwardWaypoints()
			agent.waypointIndex = 1
			agent.streetGoalActive = false
			ResetNav(agent.nav)
		end
	elseif agent.state == "LiftBody" or agent.state == "CarryToChute" then
		agent.isShootingTarget = false
		if ValidateCarryingIds(host, state, agent) then changed = true end
		if BruteCarryCount(agent) == 0 then
			agent.targetId = nil
			agent.liftingId = nil
			agent.lift = nil
			agent.state = "ExitShop"
			agent.waypoints = BuildOutwardWaypoints()
			agent.waypointIndex = 1
			agent.streetGoalActive = false
			ResetNav(agent.nav)
		elseif agent.lift and agent.liftingId then
			local liftingItem = host.items[agent.liftingId]
			if not liftingItem then
				agent.liftingId = nil
				agent.lift = nil
			else
				local lift = agent.lift
				local slotIndex = #agent.carryingIds
				local liftDuration = Physics.Presentation.Carry.LiftSeconds
				local progress = math.clamp((now - lift.started) / liftDuration, 0, 1)
				local blend = SmoothStep(math.clamp((progress - BruteReachFraction) / (1 - BruteReachFraction), 0, 1))
				liftBend = if progress < BruteReachFraction then SmoothStep(progress / BruteReachFraction) else 1 - blend
				if progress >= BruteReachFraction then
					wantMotion = if agent.carryLevel <= 1 then "Lift" else "Idle"
					if not liftingItem.carrySlot then
						local pose = lift.from:Lerp(BruteCarrySlotPose(agent, slotIndex), blend)
						SetModelPose(liftingItem.model, pose + Vector3.yAxis * (4 * BruteLiftArc * blend * (1 - blend)))
					end
				end
				if progress >= 1 then
					agent.lift = nil
					agent.liftingId = nil
					EnterAfterPickup(host, state, agent, now)
				end
			end
		else
			wantMotion = if agent.carryLevel <= 1 then "Carry" else "Walk"
			local arrived = AdvanceBruteStreetGoal(host, state, agent, speed, now, dt)
			if arrived then
				agent.facing = SmoothFacing(agent.facing, ChuteDropPos() - agent.floorPos, dt, BRUTE_WALK_TURN_RATE)
				local dropTop = ChuteDropPos()
				local dropEnds = now + Config.Automation.Brute.DropDuration
				table.clear(agent.dropStartPoses)
				for index, itemId in agent.carryingIds do
					local carried = host.items[itemId]
					if carried and carried.model.Parent ~= nil then
						if carried.carrySlot then
							local support, scale, level = ResolveBruteCarrySupport(agent)
							Carry.SetSlot(carried, assert(support), scale, level, index - 1, now, agent.id, dropTop, dropEnds - now)
							changed = true
						else
							agent.dropStartPoses[itemId] = carried.model:GetPivot().Position
						end
						carried.model:SetAttribute("BruteDropStarted", now)
						carried.model:SetAttribute("BruteDropEnds", dropEnds)
						carried.model:SetAttribute("BruteDropTarget", dropTop)
					else
						agent.dropStartPoses[itemId] = BruteCarrySlotPose(agent, index).Position
					end
				end
				agent.state = "DropInChute"
				agent.stateEndsAt = dropEnds
				agent.streetGoalActive = false
				ResetNav(agent.nav)
				wantMotion = "Idle"
			end
		end
	elseif agent.state == "PostPickupCooldown" then
		agent.isShootingTarget = false
		if ValidateCarryingIds(host, state, agent) then changed = true end
		wantMotion = if agent.carryLevel <= 1 and #agent.carryingIds > 0 then "CarryRest" else "Rest"
		if now >= agent.stateEndsAt then
			AdvanceAfterPickupCooldown(host, state, agent, now)
		end
	elseif agent.state == "ExitShop" then
		agent.isShootingTarget = false
		wantMotion = "Walk"
		local exited = AdvanceWaypoints(host, state, agent, speed, dt)
		if exited then
			local nextTarget = AcquireNearestTarget(host, state, agent, now)
			if nextTarget then
				EnterSeekTarget(agent)
			else
				EnterReturnToPost(agent)
			end
		end
	elseif agent.state == "IdleAtPost" then
		agent.isShootingTarget = false
		local nextTarget = AcquireNearestTarget(host, state, agent, now)
		if nextTarget then
			EnterSeekTarget(agent)
		else
			agent.facing = SmoothFacing(agent.facing, -Vector3.zAxis, dt, BRUTE_WALK_TURN_RATE)
		end
	elseif agent.state == "ReturnToPost" then
		agent.isShootingTarget = false
		local nextTarget = AcquireNearestTarget(host, state, agent, now)
		if nextTarget then
			EnterSeekTarget(agent)
		else
			wantMotion = "Walk"
			if AdvanceBruteStreetGoal(host, state, agent, speed, now, dt) then
				agent.state = "IdleAtPost"
				agent.streetGoalActive = false
				ResetNav(agent.nav)
				agent.facing = SmoothFacing(agent.facing, -Vector3.zAxis, dt, BRUTE_WALK_TURN_RATE)
				wantMotion = "Idle"
			end
		end
	end

	if agent.state == "SeekTarget" then
		if ValidateCarryingIds(host, state, agent) then changed = true end
		local targetItem = if agent.targetId then host.items[agent.targetId] else nil
		if not IsTargetClaimable(host, state, agent.id, targetItem) then
			agent.isShootingTarget = false
			ReleaseTargetLock(state, agent)
			targetItem = AcquireNearestTarget(host, state, agent, now)
			if not targetItem then
				if BruteCarryCount(agent) > 0 then
					EnterCarryToChute(agent)
				else
					EnterReturnToPost(agent)
				end
			else
				EnterSeekTarget(agent)
			end
		end
		if agent.state == "SeekTarget" and targetItem then
			local targetRoot = targetItem.model.PrimaryPart
			if targetRoot then
				if agent.waypointIndex <= #agent.waypoints then
					agent.isShootingTarget = false
					wantMotion = "Walk"
					AdvanceWaypoints(host, state, agent, speed, dt)
				else
					local approxTargetY = if math.abs(targetRoot.Position.Y - 23.0) < 5
						then STREET_DECK_Y
						else math.max(0, targetRoot.Position.Y - Config.Automation.AgentRootHeight)
					local targetFloor = Vector3.new(targetRoot.Position.X, approxTargetY, targetRoot.Position.Z)
					local dist = FlatDistance(agent.floorPos, targetFloor)
					if targetItem.hits >= Config.Npc.Street.StunHits then
						if now < agent.shootLockUntil then
							wantMotion = "Idle"
							agent.facing = SmoothFacing(agent.facing, targetFloor - agent.floorPos, dt, BRUTE_AIM_TURN_RATE)
						else
							agent.isShootingTarget = false
							if dist > Config.Automation.Brute.PickupRange then
								wantMotion = "Walk"
								StepBruteSeekMove(
									host,
									state,
									agent,
									targetItem,
									targetFloor,
									Config.Automation.Brute.PickupRange,
									Config.Automation.Brute.PickupRange,
									speed,
									now,
									dt
								)
								dist = FlatDistance(agent.floorPos, targetFloor)
							else
								ResetNav(agent.nav)
								agent.facing = SmoothFacing(agent.facing, targetFloor - agent.floorPos, dt, BRUTE_WALK_TURN_RATE)
							end
							local fall = targetItem.fall
							local readyAt = if fall then math.max(agent.pickupReadyAt, fall.started + Physics.Presentation.Fall.PhysicsSeconds) else agent.pickupReadyAt
							if dist <= Config.Automation.Brute.PickupRange and now >= readyAt then
								BrutePickupBody(state, agent, targetItem, now)
								StopBruteShootTrack(agent)
								wantMotion = "Idle"
								changed = true
							end
						end
					else
						local tier = BruteRules.GetWeaponTier(agent.weaponLevel)
						local isMelee = BruteRules.IsMeleeWeapon(agent.weaponLevel)
						local enterRange = if isMelee then math.min(tier.range, math.max(5.5, tier.range * 0.85)) else math.max(8, tier.range * BRUTE_ENGAGE_ENTER_RATIO)
						local exitRange = if isMelee then tier.range else math.max(enterRange + 1.5, tier.range * BRUTE_ENGAGE_EXIT_RATIO)
						local targetPos = TargetPosition(targetItem)
						local muzzlePos = BruteMuzzlePosition(agent)
						local hasLos = targetPos ~= nil and HasClearLineOfSight(host, state, muzzlePos, targetPos)
						local attackDistance: number? = dist
						if isMelee then
							attackDistance = if targetPos
								then MeleeHitbox.GetReachDistance(targetPos - RootPosFromFloor(agent.floorPos), tier.range)
								else nil
						end
						local inShootZone = hasLos and attackDistance ~= nil and attackDistance <= (if agent.isShootingTarget then exitRange else enterRange)
						if now < agent.shootLockUntil and attackDistance ~= nil then
							wantMotion = "Idle"
							agent.facing = SmoothFacing(agent.facing, targetFloor - agent.floorPos, dt, BRUTE_AIM_TURN_RATE)
						elseif inShootZone then
							agent.isShootingTarget = true
							wantMotion = "Idle"
							local aimPos = if isMelee and targetPos then targetPos else targetFloor
							local desiredDir = FlatUnit(aimPos - agent.floorPos, agent.facing)
							agent.facing = SmoothFacing(agent.facing, desiredDir, dt, BRUTE_AIM_TURN_RATE)
							if agent.facing:Dot(desiredDir) >= BRUTE_AIM_ALIGN_DOT and now >= agent.nextHitAt and targetPos then
								FireBruteWeapon(host, state, agent, targetItem, targetPos, now)
								agent.shootLockUntil = now + math.min(BRUTE_SHOOT_RECOVERY_SECONDS, tier.fireInterval * 0.75)
								changed = true
							end
						else
							agent.isShootingTarget = false
							if now >= agent.retargetAt and (attackDistance == nil or attackDistance > enterRange) then
								agent.retargetAt = now + BRUTE_RETARGET_INTERVAL
								local bestBetter: Types.Item? = nil
								local bestBetterDist = dist - BRUTE_RETARGET_ADVANTAGE
								for _, candidate in host.items do
									if candidate ~= targetItem and IsTargetClaimable(host, state, agent.id, candidate) and not IsTargetUnreachable(agent, candidate.id, now) then
										local candRoot = candidate.model.PrimaryPart
										if candRoot then
											local candDist = FlatDistance(agent.floorPos, candRoot.Position)
											if candDist < bestBetterDist or (math.abs(candDist - bestBetterDist) < 1e-4 and (bestBetter == nil or candidate.id < bestBetter.id)) then
												bestBetterDist = candDist
												bestBetter = candidate
											end
										end
									end
								end
								if bestBetter and bestBetter.model.PrimaryPart then
									ReleaseTargetLock(state, agent)
									ResetNav(agent.nav)
									state.targetLocks[bestBetter.id] = agent.id
									agent.targetId = bestBetter.id
									targetItem = bestBetter
									targetRoot = bestBetter.model.PrimaryPart :: BasePart
									local nextApproxY = if math.abs(targetRoot.Position.Y - 23.0) < 5
										then STREET_DECK_Y
										else math.max(0, targetRoot.Position.Y - Config.Automation.AgentRootHeight)
									targetFloor = Vector3.new(targetRoot.Position.X, nextApproxY, targetRoot.Position.Z)
								end
							end
							wantMotion = "Walk"
							local losStopRange = if hasLos then enterRange else 1.0
							local acceptRange = if hasLos then enterRange else 2.0
							StepBruteSeekMove(host, state, agent, targetItem, targetFloor, losStopRange, acceptRange, speed, now, dt)
						end
					end
				end
			end
		end
	end

	local rootPose = FacingFrame(RootPosFromFloor(agent.floorPos), agent.facing)
	if liftBend > 0 then
		rootPose *= CFrame.new(0, -BruteReachDepth * liftBend, 0) * CFrame.Angles(-BruteReachLean * liftBend, 0, 0)
	end
	agent.mover:SetTarget(rootPose)
	agent.motionState = SetAgentMotion(agent.tracks, agent.motionState, wantMotion)
	SyncBruteWeaponIdle(agent, wantMotion)
	if wantMotion ~= "Idle" then
		StopBruteShootTrack(agent)
	end
	UpdateBruteCarryRig(agent, dt)
	if agent.state ~= "DropInChute" then
		SyncCarriedBodyPoses(host, agent)
	end
	return changed
end

local function TrySubmitClerkPotions(host: Host, agent: ClerkAgent): (boolean, boolean)
	local count = agent.carryingPotions
	local baseValue = agent.carryingBaseValue
	if count <= 0 then
		return false, true
	end
	if not host.isCustomerReady() then
		return false, false
	end
	if not host.canPayPotionSale(baseValue) then
		if not agent.warnedLimit then
			host.payPotionSale(baseValue, true)
			agent.warnedLimit = true
		end
		return false, false
	end
	if not host.beginCustomerTrade(nil, agent.floorPos + Vector3.new(0, 3, 0), count, baseValue, not agent.warnedLimit, agent.carryingQualities, agent.carryingQualityCounts) then
		return false, false
	end
	agent.carryingPotions = 0
	agent.carryingBaseValue = 0
	agent.carryingQualities = {}
	agent.carryingQualityCounts = {}
	agent.warnedLimit = false
	agent.model:SetAttribute("ClerkCargo", nil)
	host.stationVersions.Sigil += 1
	return true, true
end

local function StepClerkMoveTo(
	host: Host,
	state: State,
	agent: ClerkAgent,
	routeKey: string,
	standardStart: Vector3,
	goalPos: Vector3,
	stopRange: number,
	speed: number,
	now: number,
	dt: number
): boolean
	if FlatDistance(agent.floorPos, goalPos) <= stopRange then
		ResetNav(agent.nav)
		return true
	end
	local nav = agent.nav
	local navCfg = Config.Automation.Navigation
	if nav.routeKey ~= routeKey then
		ResetNav(nav)
		nav.routeKey = routeKey
		local cached = state.clerkPathCache[routeKey]
		if cached and #cached > 0 and (FlatDistance(agent.floorPos, standardStart) <= 8.0 or FlatDistance(agent.floorPos, cached[1]) <= 8.0) then
			nav.waypoints = CloneWaypoints(cached)
			nav.waypointIndex = 1
		elseif HasClearWalkPath(host, state, agent.floorPos, goalPos, navCfg.ClerkAgentRadius, stopRange) then
			nav.waypoints = { goalPos }
			nav.waypointIndex = 1
		else
			local startAtRequest = agent.floorPos
			local shouldCache = FlatDistance(startAtRequest, standardStart) <= 6.0
			RequestNavPathAsync(
				state,
				nav,
				startAtRequest,
				goalPos,
				navCfg.ClerkAgentRadius,
				navCfg.ClerkAgentHeight,
				stopRange,
				now,
				if shouldCache
					then function(waypoints: { Vector3 }): ()
						state.clerkPathCache[routeKey] = CloneWaypoints(waypoints)
					end
					else nil,
				nil
			)
		end
	end

	if nav.waypointIndex <= #nav.waypoints then
		local nextPos, nextFacing = AdvanceNavWaypoints(
			host,
			state,
			agent.floorPos,
			agent.facing,
			nav,
			speed,
			dt,
			BRUTE_WALK_TURN_RATE
		)
		agent.floorPos = nextPos
		agent.facing = nextFacing
	elseif nav.computing then
		return false
	elseif nav.fallbackDirect or nav.failCount >= navCfg.FallbackDirectAfterFailures then
		nav.fallbackDirect = true
		local nextPos, nextFacing = AdvanceTowards(host, state, agent.floorPos, agent.facing, goalPos, speed, dt)
		agent.floorPos = nextPos
		agent.facing = SmoothFacing(agent.facing, nextFacing, dt, BRUTE_WALK_TURN_RATE)
	elseif now >= nav.nextRetryAt then
		if HasClearWalkPath(host, state, agent.floorPos, goalPos, navCfg.ClerkAgentRadius, stopRange) then
			nav.waypoints = { goalPos }
			nav.waypointIndex = 1
		else
			local startAtRequest = agent.floorPos
			local shouldCache = FlatDistance(startAtRequest, standardStart) <= 6.0
			RequestNavPathAsync(
				state,
				nav,
				startAtRequest,
				goalPos,
				navCfg.ClerkAgentRadius,
				navCfg.ClerkAgentHeight,
				stopRange,
				now,
				if shouldCache
					then function(waypoints: { Vector3 }): ()
						state.clerkPathCache[routeKey] = CloneWaypoints(waypoints)
					end
					else nil,
				nil
			)
		end
	end

	if FlatDistance(agent.floorPos, goalPos) <= stopRange then
		ResetNav(agent.nav)
		return true
	end
	return false
end

local function StepClerk(host: Host, state: State, agent: ClerkAgent, now: number, dt: number): boolean
	local changed = false
	local previous = agent.state
	local speed = Config.Automation.Clerk.WalkSpeed

	if agent.state == "IdleAtStation" then
		ResetNav(agent.nav)
		agent.facing = SmoothFacing(agent.facing, Vector3.zAxis, dt, BRUTE_WALK_TURN_RATE)
		if host.isCustomerReady() then
			if host.getAutoShelfCount() > 0 then
				agent.state = "GoToAutoShelf"
			elseif agent.carryingPotions > 0 then
				agent.state = "GoToSigil"
				agent.retryAt = 0
			end
		end
	elseif agent.state == "GoToAutoShelf" then
		if host.getAutoShelfCount() <= 0 then
			if agent.carryingPotions > 0 and host.isCustomerReady() then
				agent.state = "GoToSigil"
				agent.retryAt = 0
			else
				agent.state = "ReturnToStation"
			end
		else
			local pickupPos = AutoShelfPickupFloor()
			local arrived = StepClerkMoveTo(
				host,
				state,
				agent,
				"ToAutoShelf",
				ClerkSpawnFloor(),
				pickupPos,
				Config.Automation.Clerk.PickupRange,
				speed,
				now,
				dt
			)
			if arrived then
				local count, baseValue, qualities, display = host.takeAutoShelf()
				if count > 0 then
					agent.carryingPotions += count
					agent.carryingBaseValue += baseValue
					local visualLimit = math.max(1, Config.Customer.CrystalVisualMax or 8)
					for _, q in qualities do
						agent.carryingQualityCounts[q] = (agent.carryingQualityCounts[q] or 0) + 1
						if #agent.carryingQualities < visualLimit then
							table.insert(agent.carryingQualities, q)
						end
					end
					agent.warnedLimit = false
					-- 同一属性原子发布取货时间、全量计数和六位展示品质，重试期间保留。
					agent.model:SetAttribute("ClerkCargo", string.format("%.3f:%d:%s", workspace:GetServerTimeNow(), agent.carryingPotions, display))
					changed = true
					if host.isCustomerReady() then
						agent.facing = SmoothFacing(agent.facing, -Vector3.zAxis, dt, BRUTE_WALK_TURN_RATE)
						agent.state = "GoToSigil"
						agent.retryAt = 0
					else
						agent.state = "ReturnToStation"
					end
				elseif agent.carryingPotions > 0 and host.isCustomerReady() then
					agent.state = "GoToSigil"
					agent.retryAt = 0
				else
					agent.state = "ReturnToStation"
				end
			end
		end
	elseif agent.state == "GoToSigil" then
		if not host.isCustomerReady() then
			agent.state = "ReturnToStation"
		else
			local sigilPos = SigilFloor()
			local arrived = StepClerkMoveTo(
				host,
				state,
				agent,
				"ToSigil",
				AutoShelfPickupFloor(),
				sigilPos,
				Config.Automation.Clerk.SubmitRange,
				speed,
				now,
				dt
			)
			if arrived then
				agent.facing = SmoothFacing(agent.facing, sigilPos - agent.floorPos, dt, BRUTE_WALK_TURN_RATE)
				if now >= agent.retryAt then
					local paid, done = TrySubmitClerkPotions(host, agent)
					if paid then
						changed = true
					end
					if done then
						agent.state = "ReturnToStation"
					elseif not host.isCustomerReady() then
						agent.state = "ReturnToStation"
					else
						agent.retryAt = now + 1.0
					end
				end
			end
		end
	elseif agent.state == "ReturnToStation" then
		local homePos = ClerkSpawnFloor()
		local arrived = StepClerkMoveTo(
			host,
			state,
			agent,
			"ToStation",
			SigilFloor(),
			homePos,
			0.15,
			speed,
			now,
			dt
		)
		if arrived then
			agent.floorPos = homePos
			agent.state = "IdleAtStation"
			agent.facing = SmoothFacing(agent.facing, Vector3.zAxis, dt, BRUTE_WALK_TURN_RATE)
		end
	end

	agent.mover:SetTarget(FacingFrame(agent.floorPos + Vector3.yAxis * agent.hoverHeight, agent.facing))
	if agent.state ~= previous then
		agent.model:SetAttribute("ClerkPhase", agent.state)
	end
	return changed
end

-- 推进全部已解锁 AI 代理状态机与路径移动；有库存或命中状态变更时返回 true
function AutomationAgents.Step(state: State, now: number): boolean
	if state.destroyed then
		return false
	end
	state.rayFilterDirty = true
	AutomationAgents.SyncUnlocked(state, now)
	local host = state.host
	local lastTick = state.lastTick
	state.lastTick = now
	local rawDt = if lastTick then math.clamp(now - lastTick, 0, 0.5) else 0
	local simNow = if lastTick then now - rawDt else now
	local remaining = rawDt
	local changed = false
	local firstPass = true
	while firstPass or remaining > 1e-6 do
		firstPass = false
		local stepDt = math.min(remaining, 0.1)
		remaining -= stepDt
		simNow += stepDt
		CleanStaleLocks(host, state)
		for _, id in { "Brute1", "Brute2" } do
			local brute = state.brutes[id]
			if brute and StepBrute(host, state, brute, simNow, stepDt) then
				changed = true
			end
		end
		if state.clerk and StepClerk(host, state, state.clerk, simNow, stepDt) then
			changed = true
		end
	end
	return changed
end

-- 实时同步指定打手的武器与搬运工具外观和属性
function AutomationAgents.SyncBruteUpgrades(state: State, variant: number, weaponLevel: number, carryLevel: number): ()
	if state.destroyed then
		return
	end
	local agent = state.brutes["Brute" .. tostring(variant)]
	if not agent then
		return
	end
	if agent.weaponLevel ~= weaponLevel then
		SyncBruteWeapon(agent, weaponLevel)
		SyncBruteWeaponIdle(agent, agent.motionState)
	end
	if agent.carryLevel ~= carryLevel then
		SyncBruteCarryRig(state, agent, carryLevel)
		local _, _, effectiveLevel = ResolveBruteCarrySupport(agent)
		for index, itemId in agent.carryingIds do
			local item = state.host.items[itemId]
			if item and item.model.Parent ~= nil then
				item.model:SetAttribute("BruteCarryLevel", effectiveLevel)
				item.model:SetAttribute("BruteCarryLayer", index - 1)
				if item.carrySlot then
					local support, scale = ResolveBruteCarrySupport(agent)
					Carry.SetSlot(item, assert(support), scale, effectiveLevel, index-1, workspace:GetServerTimeNow(), agent.id)
				end
			end
		end
		SyncCarriedBodyPoses(state.host, agent)
	end
end

-- 彻底释放全部 AI 模型、动画轨道、事件连接与目标互锁状态
function AutomationAgents.Destroy(state: State): ()
	if state.destroyed then
		return
	end
	state.destroyed = true
	if state.destroyingConn then
		state.destroyingConn:Disconnect()
		state.destroyingConn = nil
	end
	for _, brute in state.brutes do
		StopAndDestroyTracks(brute.tracks)
		DestroyWeaponExtras(brute)
		for _, itemId in brute.carryingIds do
			local item = state.host.items[itemId]
			if item and item.model.Parent ~= nil then
				if item.carrySlot then Carry.Drop(item, brute.floorPos, false) end
				AutomationAgents.ClearBruteCarryAttributes(item.model)
			end
		end
		if brute.carryRigMover then
			brute.carryRigMover:Destroy()
			brute.carryRigMover = nil
		end
		if brute.carryRig then
			brute.carryRig:Destroy()
			brute.carryRig = nil
		end
		brute.mover:Destroy()
		table.clear(brute.carryingIds)
		table.clear(brute.carryingOverflowQualities)
		SyncBruteCarryAttributes(brute)
		if brute.model.Parent ~= nil then
			brute.model:Destroy()
		end
	end
	table.clear(state.brutes)
	if state.clerk then
		state.clerk.mover:Destroy()
		if state.clerk.model.Parent ~= nil then
			state.clerk.model:Destroy()
		end
		state.clerk = nil
	end
	local overflowRecycleIds: { string } = {}
	for id, item in state.host.items do
		if item.location == "CarryOverflow" and item.carrySlot and item.carrySlot.brute ~= nil then
			table.insert(overflowRecycleIds, id)
		end
	end
	for _, id in overflowRecycleIds do
		local item = state.host.items[id]
		if item then
			Carry.Detach(item, false)
			state.host.items[id] = nil
			if item.model.Parent ~= nil then
				item.model:Destroy()
			end
		end
	end
	table.clear(state.targetLocks)
	if state.folder.Parent ~= nil then
		state.folder:Destroy()
	end
end

return AutomationAgents
