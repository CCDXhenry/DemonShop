-- 客户端枪械控制器：管理持枪动画/音效、瞄准准星、辅助瞄准、连发实弹步进与爆炸特效
--!strict
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local SoundService = game:GetService("SoundService")
local TweenService = game:GetService("TweenService")
local UserInputService = game:GetService("UserInputService")
local GuiService = game:GetService("GuiService")
local Debris = game:GetService("Debris")

local ParticleExtension = require(ReplicatedStorage.Core.Scripts.Client.ParticleExtension)
local Vector3Extension = require(ReplicatedStorage.Core.Scripts.Shared.Vector3Extension)
local Shared = ReplicatedStorage:WaitForChild("Scripts"):WaitForChild("Shared")
local Config = require(Shared:WaitForChild("GameConfig"))
local GameData = require(Shared:WaitForChild("GameData"))
local Types = require(Shared:WaitForChild("GameTypes"))
local Net = require(Shared:WaitForChild("ProcessingNet"))
local Sound = require(Shared:WaitForChild("GameSoundTool"))
local Lifecycle = require(Shared:WaitForChild("LifecycleTool"))
local PersonalRules = require(Shared:WaitForChild("PersonalUpgradeRules"))
local BruteRules = require(Shared:WaitForChild("BruteUpgradeRules"))
local BulletPassiveRules = require(Shared:WaitForChild("BulletPassiveRules"))
local ModelTemplates = require(Shared:WaitForChild("ModelTemplates"))
local BulletHitbox = require(Shared:WaitForChild("BulletHitbox"))
local UIManager = require(script.Parent.UIManager)
local GameScreenGuiManager = require(script.Parent.UIManager.GameScreenGuiManager)

local ClientGunController = {}
ClientGunController.__index = ClientGunController

local localPlayer = Players.LocalPlayer

local AimDirectionEpsilon = 0.0001
local HitmarkerStartScale = 2
local HitmarkerScaleTweenInfo = TweenInfo.new(0.2, Enum.EasingStyle.Back, Enum.EasingDirection.Out)
local HitmarkerTransparencyTweenInfo = TweenInfo.new(0.3, Enum.EasingStyle.Quad, Enum.EasingDirection.In)
local CenterPosition = UDim2.fromScale(0.5, 0.5)

type WeaponToolState = {
	tool: Tool,
	player: Player,
	idleTrack: AnimationTrack?,
	shootTrack: AnimationTrack?,
	soundsAttachment: Attachment?,
	equipSound: Sound?,
	shootSounds: { Sound },
	shootSoundIndex: number,
	shootInitVolume: number,
	playingLoopedSound: Sound?,
	barrelRotateSounds: { Sound },
	playingBarrelSounds: { Sound },
	isShootingLocal: boolean,
	connections: { RBXScriptConnection },
	destroyed: boolean,
}

type BulletState = {
	model: Model,
	bulletId: number,
	velocity: Vector3,
	remainingLife: number,
	isRemote: boolean,
	previousPosition: Vector3,
	radius: number,
	weaponLevel: number,
	pierceRemaining: number,
	hitTargets: { [string]: boolean },
	isVisualOnly: boolean?,
	endPosition: Vector3?,
	remainingDistance: number?,
}

type ReticleTintEntry = {
	inst: Instance,
	prop: string,
	baseColor: Color3,
}

type GunAimResult = {
	aimDirection: Vector3,
	facingDir: Vector3,
	lockedTargetId: string?,
	lockedHitPos: Vector3?,
	lockedHitNormal: Vector3?,
	lockedIsHeadshot: boolean?,
	aimPoint: Vector3?,
	cameraRayOrigin: Vector3?,
	cameraRayDir: Vector3?,
	cameraRayEnd: Vector3?,
}

type StatusHighlightEntry = {
	highlight: Highlight,
	expiresAt: number,
}

export type Host = {
	ui: GameScreenGuiManager.Manager,
	getStreetTargets: () -> { BulletHitbox.TargetCandidate },
	getTargetPosition: (id: string) -> Vector3?,
	getTargetModel: (id: string) -> Model?,
	isAimAllowed: () -> boolean,
}

export type Controller = typeof(setmetatable({} :: {
	host: Host,
	scope: Lifecycle.Lifecycle,
	weaponStates: { [Tool]: WeaponToolState },
	playerConnections: { [Player]: { RBXScriptConnection } },
	bulletsFolder: Folder,
	envRayParams: RaycastParams,
	envRayExcluded: { Instance },
	bulletStates: { BulletState },
	bulletRadiusCache: { [string]: number },
	nextBulletId: number,
	nextFireTime: number,
	fireHeld: boolean,
	pendingClickFire: boolean,
	autoShootOn: boolean,
	aimDirX: number,
	aimDirZ: number,
	lastSentShooting: boolean,
	lastSentTool: Tool?,
	aimWasActive: boolean,
	cameraOffsetApplied: boolean,
	hitmarkerScaleOrigin: number,
	hitmarkerBaseColor: Color3,
	hitmarkerScaleTween: Tween?,
	hitmarkerAlphaTween: Tween?,
	hitmarkerImage: ImageLabel?,
	hitmarkerUIScale: UIScale?,
	reticleFrame: Frame?,
	reticleTints: { ReticleTintEntry },
	reticleLocked: boolean,
	frameGunAim: GunAimResult?,
	hitmarkerFrame: Frame?,
	centerFrame: Frame?,
	overloadEffect: Model?,
	overloadExpiresAt: number,
	statusHighlights: { [string]: StatusHighlightEntry },
	destroyed: boolean,
}, ClientGunController))

local function IsTouchPreferred(): boolean
	return UserInputService.PreferredInput == Enum.PreferredInput.Touch
end

local function IsKeyboardAndMousePreferred(): boolean
	return UserInputService.PreferredInput == Enum.PreferredInput.KeyboardAndMouse
end

local function IsFirstPersonLocked(): boolean
	if UIManager.IsMouseUnlocked() then
		return false
	end
	return UserInputService.MouseBehavior == Enum.MouseBehavior.LockCenter
		or localPlayer.CameraMode == Enum.CameraMode.LockFirstPerson
end

local function IsFinite(value: number): boolean
	return value == value and value ~= math.huge and value ~= -math.huge
end

local function GetHorizontalDirection(x: number, z: number): Vector3
	local dir = Vector3.new(x, 0, z)
	if dir.Magnitude < AimDirectionEpsilon then
		return Vector3.new(0, 0, -1)
	end
	return dir.Unit
end

local function GetAimDirectionFromViewport(camera: Camera, viewportPos: Vector2, character: Model): Vector3
	local unitRay = camera:ViewportPointToRay(viewportPos.X, viewportPos.Y)
	local rootPart = character:FindFirstChild("HumanoidRootPart")
	local humanoid = character:FindFirstChildOfClass("Humanoid")
	local planeY = if rootPart and rootPart:IsA("BasePart") and humanoid
		then rootPart.Position.Y - rootPart.Size.Y * 0.5 - humanoid.HipHeight
		else 0
	local direction = unitRay.Direction
	if math.abs(direction.Y) < AimDirectionEpsilon then
		return GetHorizontalDirection(direction.X, direction.Z)
	end
	local t = (planeY - unitRay.Origin.Y) / direction.Y
	if not IsFinite(t) or t <= 0 then
		return GetHorizontalDirection(direction.X, direction.Z)
	end
	local hitPosition = unitRay.Origin + direction * t
	local originPos = if rootPart and rootPart:IsA("BasePart") then rootPart.Position else hitPosition
	local delta = hitPosition - originPos
	return GetHorizontalDirection(delta.X, delta.Z)
end

local function GetAimDirectionFromCamera(camera: Camera, fallbackX: number, fallbackZ: number): Vector3
	local look = camera.CFrame.LookVector
	local horiz = Vector3.new(look.X, 0, look.Z)
	if horiz.Magnitude < AimDirectionEpsilon then
		return GetHorizontalDirection(fallbackX, fallbackZ)
	end
	return horiz.Unit
end

local function IsInAimAssistRange(playerPos: Vector3, aimDir: Vector3, targetPos: Vector3, fanCosHalfAngle: number): boolean
	local distSq = Vector3Extension.GetHorizontalSqrMagnitude(playerPos, targetPos)
	local around = Config.Combat.Gun.AimAssistAroundRadius
	if distSq <= around * around then
		return true
	end
	local dist = math.sqrt(distSq)
	if dist < AimDirectionEpsilon then
		return true
	end
	local dot = ((targetPos.X - playerPos.X) * aimDir.X + (targetPos.Z - playerPos.Z) * aimDir.Z) / dist
	return dot >= fanCosHalfAngle
end

local function HasClearClientLOS(origin: Vector3, targetPos: Vector3, rayParams: RaycastParams): boolean
	local delta = targetPos - origin
	local dist = delta.Magnitude
	if dist <= 1.5 then
		return true
	end
	local hit = workspace:Raycast(origin, delta, rayParams)
	if not hit then
		return true
	end
	return hit.Distance >= dist - 1.5
end

local function ResolveSafeRayStart(root: BasePart, tool: Tool, fallbackDir: Vector3, rayParams: RaycastParams): (Vector3, Vector3)
	local chestOrigin = root.Position + Vector3.new(0, 1.5, 0)
	local muzzle = tool:FindFirstChild("MuzzleAttachment", true)
	local muzzleOrigin = if muzzle and muzzle:IsA("Attachment")
		then muzzle.WorldPosition
		else root.Position + GetHorizontalDirection(fallbackDir.X, fallbackDir.Z) * 2
	local delta = muzzleOrigin - chestOrigin
	if delta.Magnitude > 0.05 then
		local blocked = workspace:Raycast(chestOrigin, delta, rayParams)
		if blocked then
			return chestOrigin, muzzleOrigin
		end
	end
	return muzzleOrigin, muzzleOrigin
end

local function CollectReticleTints(reticleFrame: Frame?): { ReticleTintEntry }
	local tints: { ReticleTintEntry } = {}
	if typeof(reticleFrame) ~= "Instance" then
		return tints
	end
	local function PushTint(inst: Instance, prop: string, baseColor: Color3): ()
		table.insert(tints, { inst = inst, prop = prop, baseColor = baseColor })
	end
	local function Inspect(inst: Instance): ()
		if inst:IsA("ImageLabel") or inst:IsA("ImageButton") then
			PushTint(inst, "ImageColor3", inst.ImageColor3)
			if inst.BackgroundTransparency < 1 then
				PushTint(inst, "BackgroundColor3", inst.BackgroundColor3)
			end
		elseif inst:IsA("Frame") then
			if inst.BackgroundTransparency < 1 then
				PushTint(inst, "BackgroundColor3", inst.BackgroundColor3)
			end
		elseif inst:IsA("UIStroke") then
			PushTint(inst, "Color", inst.Color)
		end
	end
	Inspect(reticleFrame)
	for _, desc in reticleFrame:GetDescendants() do
		Inspect(desc)
	end
	return tints
end

local function ResolveGunAim(
	self: Controller,
	camera: Camera,
	character: Model,
	root: BasePart,
	tool: Tool,
	tier: GameData.WeaponConfig,
	candidates: { BulletHitbox.TargetCandidate },
	rayParams: RaycastParams
): GunAimResult
	local isTouch = IsTouchPreferred()
	local isKbm = IsKeyboardAndMousePreferred()
	local fpLocked = IsFirstPersonLocked()
	local fallbackFacing = GetHorizontalDirection(self.aimDirX, self.aimDirZ)
	local rayStart = ResolveSafeRayStart(root, tool, fallbackFacing, rayParams)
	local viewportPos = if isKbm and not fpLocked
		then UserInputService:GetMouseLocation()
		else camera.ViewportSize * 0.5
	local unitRay = camera:ViewportPointToRay(viewportPos.X, viewportPos.Y)
	local camMaxDist = math.min(600, (root.Position - unitRay.Origin).Magnitude + tier.range + 40)
	local camEnvHit = workspace:Raycast(unitRay.Origin, unitRay.Direction * camMaxDist, rayParams)
	local camEnd = if camEnvHit then camEnvHit.Position else unitRay.Origin + unitRay.Direction * camMaxDist
	local flatCamLook = GetHorizontalDirection(camera.CFrame.LookVector.X, camera.CFrame.LookVector.Z)

	local candidateMap: { [string]: BulletHitbox.TargetCandidate } = {}
	for _, cand in candidates do
		candidateMap[cand.id] = cand
	end

	local rayHits = BulletHitbox.QueryRayTargets3D(unitRay.Origin, camEnd, 0, Config.Combat.Gun.HitboxHeight, candidates)
	for _, hit in rayHits do
		local cand = candidateMap[hit.id]
		if not cand then
			continue
		end
		if not isKbm then
			local rel = hit.hitPosition - root.Position
			if rel.X * flatCamLook.X + rel.Z * flatCamLook.Z < -1.0 then
				continue
			end
		end
		local candRadius = cand.radius or 0
		if math.max(0, (cand.position - rayStart).Magnitude - candRadius) > tier.range then
			continue
		end
		if HasClearClientLOS(rayStart, hit.hitPosition, rayParams) or HasClearClientLOS(rayStart, cand.position, rayParams) then
			local aimVec = hit.hitPosition - rayStart
			local aimDir = if aimVec.Magnitude > AimDirectionEpsilon then aimVec.Unit else fallbackFacing
			local flatDelta = Vector3.new(hit.hitPosition.X - root.Position.X, 0, hit.hitPosition.Z - root.Position.Z)
			local facingDir = if flatDelta.Magnitude >= 0.5 then flatDelta.Unit else fallbackFacing
			return {
				aimDirection = aimDir,
				facingDir = facingDir,
				lockedTargetId = hit.id,
				lockedHitPos = hit.hitPosition,
				lockedHitNormal = hit.hitNormal,
				lockedIsHeadshot = hit.isHeadshot == true,
				aimPoint = hit.hitPosition,
				cameraRayOrigin = unitRay.Origin,
				cameraRayDir = unitRay.Direction,
				cameraRayEnd = camEnd,
			}
		end
	end

	if isTouch then
		local cosHalf = math.cos(math.rad(Config.Combat.Gun.AimAssistFanHalfAngleDegrees))
		local bestCand: BulletHitbox.TargetCandidate? = nil
		local bestSq = math.huge
		for _, cand in candidates do
			if IsInAimAssistRange(root.Position, flatCamLook, cand.position, cosHalf) then
				local candRadius = cand.radius or 0
				if math.max(0, (cand.position - rayStart).Magnitude - candRadius) <= tier.range then
					if HasClearClientLOS(rayStart, cand.position, rayParams) then
						local distSq = Vector3Extension.GetHorizontalSqrMagnitude(root.Position, cand.position)
						if distSq < bestSq then
							bestSq = distSq
							bestCand = cand
						end
					end
				end
			end
		end
		if bestCand then
			local aimVec = bestCand.position - rayStart
			local aimDir = if aimVec.Magnitude > AimDirectionEpsilon then aimVec.Unit else flatCamLook
			local flatDelta = Vector3.new(bestCand.position.X - root.Position.X, 0, bestCand.position.Z - root.Position.Z)
			local facingDir = if flatDelta.Magnitude >= 0.5 then flatDelta.Unit else flatCamLook
			return {
				aimDirection = aimDir,
				facingDir = facingDir,
				lockedTargetId = bestCand.id,
				lockedHitPos = bestCand.position,
				lockedHitNormal = -GetHorizontalDirection(aimDir.X, aimDir.Z),
				lockedIsHeadshot = false,
				aimPoint = bestCand.position,
				cameraRayOrigin = unitRay.Origin,
				cameraRayDir = unitRay.Direction,
				cameraRayEnd = camEnd,
			}
		end
	end

	if camEnvHit then
		local envPos = camEnvHit.Position
		local envAhead = true
		if not isKbm then
			local rel = envPos - root.Position
			envAhead = rel.X * flatCamLook.X + rel.Z * flatCamLook.Z >= 0.5
		end
		if envAhead then
			local aimVec = envPos - rayStart
			local aimDir = if aimVec.Magnitude > AimDirectionEpsilon then aimVec.Unit else fallbackFacing
			local flatDelta = Vector3.new(envPos.X - root.Position.X, 0, envPos.Z - root.Position.Z)
			local facingDir = if flatDelta.Magnitude >= 0.5 then flatDelta.Unit else fallbackFacing
			return {
				aimDirection = aimDir,
				facingDir = facingDir,
				lockedTargetId = nil,
				lockedHitPos = nil,
				lockedHitNormal = nil,
				aimPoint = envPos,
				cameraRayOrigin = unitRay.Origin,
				cameraRayDir = unitRay.Direction,
				cameraRayEnd = camEnd,
			}
		end
	end

	local fallbackDir = if isKbm and not fpLocked
		then GetAimDirectionFromViewport(camera, viewportPos, character)
		else GetAimDirectionFromCamera(camera, self.aimDirX, self.aimDirZ)
	return {
		aimDirection = fallbackDir,
		facingDir = fallbackDir,
		lockedTargetId = nil,
		lockedHitPos = nil,
		lockedHitNormal = nil,
		aimPoint = nil,
		cameraRayOrigin = unitRay.Origin,
		cameraRayDir = unitRay.Direction,
		cameraRayEnd = camEnd,
	}
end

local function GetCachedBulletRadius(self: Controller, bulletModelName: string): number
	local cached = self.bulletRadiusCache[bulletModelName]
	if cached then
		return cached
	end
	local radius = 0.3
	local template = ModelTemplates.FindEffect(bulletModelName)
	if template then
		local rootPart = template:FindFirstChild("RootPart")
		if rootPart and rootPart:IsA("BasePart") then
			radius = math.max(0.15, rootPart.Size.X * 0.5)
		end
	end
	self.bulletRadiusCache[bulletModelName] = radius
	return radius
end

local function SetupBulletModel(bulletModel: Model): number
	local radius = 0.3
	local rootPart = bulletModel:FindFirstChild("RootPart")
	if rootPart and rootPart:IsA("BasePart") then
		radius = math.max(0.15, rootPart.Size.X * 0.5)
	end
	for _, descendant in bulletModel:GetDescendants() do
		if descendant:IsA("BasePart") then
			descendant.Anchored = true
			descendant.CanCollide = false
			descendant.CanQuery = false
			descendant.CanTouch = false
		end
	end
	return radius
end

local function SetBulletPosition(bulletModel: Model, position: Vector3, velocity: Vector3): ()
	if velocity.Magnitude < AimDirectionEpsilon then
		bulletModel:PivotTo(CFrame.new(position))
		return
	end
	bulletModel:PivotTo(CFrame.lookAlong(position, velocity))
end

local function StopLoopedSounds(state: WeaponToolState): ()
	if state.playingLoopedSound then
		Sound.Stop(state.playingLoopedSound)
		state.playingLoopedSound.Volume = state.shootInitVolume
		state.playingLoopedSound = nil
	end
	local first = state.shootSounds[1]
	if first and first.Looped then
		if first.IsPlaying then
			first:Stop()
		end
		first.Volume = state.shootInitVolume
	end
	for _, s in state.playingBarrelSounds do
		Sound.Stop(s)
	end
	table.clear(state.playingBarrelSounds)
end

local function StopAnimations(state: WeaponToolState): ()
	if state.idleTrack and state.idleTrack.IsPlaying then
		state.idleTrack:Stop()
	end
	if state.shootTrack and state.shootTrack.IsPlaying then
		state.shootTrack:Stop()
	end
end

local function LoadWeaponSounds(tool: Tool): (Attachment?, Sound?, { Sound }, number, { Sound })
	local handle = tool:FindFirstChild("Handle")
	local soundsAtt = if handle then handle:FindFirstChild("SoundsAttachment") else nil
	if not soundsAtt or not soundsAtt:IsA("Attachment") then
		return nil, nil, {}, 0, {}
	end
	local equipInst = soundsAtt:FindFirstChild("EquipSound")
	local equipSound = if equipInst and equipInst:IsA("Sound") then equipInst else nil
	local shootSounds: { Sound } = {}
	local countAttr = tool:GetAttribute("ShootSoundCount")
	local count = if typeof(countAttr) == "number" and countAttr >= 1 then countAttr else 4
	for i = 1, count do
		local s = soundsAtt:FindFirstChild("ShootSound" .. tostring(i))
		if s and s:IsA("Sound") then
			table.insert(shootSounds, s)
		elseif typeof(countAttr) ~= "number" then
			break
		end
	end
	local barrelSounds: { Sound } = {}
	for i = 1, 2 do
		local b = soundsAtt:FindFirstChild("BurrelRotateSound" .. tostring(i))
		if b and b:IsA("Sound") then
			table.insert(barrelSounds, b)
		end
	end
	local initVol = if #shootSounds > 0 then shootSounds[1].Volume else 0
	return soundsAtt, equipSound, shootSounds, initVol, barrelSounds
end

local function LoadLocalAnimations(state: WeaponToolState): ()
	if state.idleTrack and state.shootTrack then
		return
	end
	local character = localPlayer.Character
	local humanoid = if character then character:FindFirstChildOfClass("Humanoid") else nil
	local animator = if humanoid then humanoid:FindFirstChildOfClass("Animator") else nil
	local animFolder = state.tool:FindFirstChild("Animations")
	if not animator or not animFolder then
		return
	end
	if not state.idleTrack then
		local idle = animFolder:FindFirstChild("Idle")
		if idle and idle:IsA("Animation") and idle.AnimationId ~= "" then
			local ok, track = pcall(function(): AnimationTrack
				return animator:LoadAnimation(idle)
			end)
			if ok then
				track.Priority = Enum.AnimationPriority.Action2
				track.Looped = true
				state.idleTrack = track
			end
		end
	end
	if not state.shootTrack then
		local shoot = animFolder:FindFirstChild("Shoot")
		if shoot and shoot:IsA("Animation") and shoot.AnimationId ~= "" then
			local ok, track = pcall(function(): AnimationTrack
				return animator:LoadAnimation(shoot)
			end)
			if ok then
				track.Priority = Enum.AnimationPriority.Action3
				track.Looped = false
				state.shootTrack = track
			end
		end
	end
end

local function PlayWeaponShootSound(state: WeaponToolState, isLocal: boolean): ()
	if #state.shootSounds == 0 then
		return
	end
	local first = state.shootSounds[1]
	if first.Looped then
		return
	end
	local current = state.shootSounds[state.shootSoundIndex + 1] or first
	if isLocal then
		Sound.PlayGlobal(current, false)
	elseif state.soundsAttachment then
		Sound.PlayLocal(current, state.soundsAttachment.WorldPosition, false)
	end
	state.shootSoundIndex = (state.shootSoundIndex + 1) % #state.shootSounds
end

local function UpdateLoopedSounds(state: WeaponToolState, isShooting: boolean, dt: number, isLocal: boolean): ()
	local first = state.shootSounds[1]
	if first and first.Looped then
		local activeSound: Sound? = if isLocal then state.playingLoopedSound else first
		if isShooting then
			if isLocal and not activeSound then
				local created = Sound.PlayGlobal(first, true)
				if created then
					created.Volume = state.shootInitVolume
					state.playingLoopedSound = created
				end
			elseif activeSound then
				if activeSound.Volume < state.shootInitVolume then
					activeSound.Volume = state.shootInitVolume
					activeSound.TimePosition = 0
				end
				if not activeSound.IsPlaying then
					activeSound:Play()
				end
			end
		elseif activeSound and activeSound.IsPlaying then
			activeSound.Volume = math.max(activeSound.Volume - state.shootInitVolume * Config.Combat.Gun.SoundFadeOutSpeed * dt, 0)
			if activeSound.Volume == 0 then
				if isLocal then
					Sound.Stop(activeSound)
					activeSound.Volume = state.shootInitVolume
					state.playingLoopedSound = nil
				else
					activeSound:Stop()
				end
			end
		end
	end
	if isLocal and #state.barrelRotateSounds > 0 then
		if isShooting and #state.playingBarrelSounds == 0 then
			for _, template in state.barrelRotateSounds do
				local played = Sound.PlayGlobal(template, true)
				if played then
					table.insert(state.playingBarrelSounds, played)
				end
			end
		elseif not isShooting and #state.playingBarrelSounds > 0 then
			for _, played in state.playingBarrelSounds do
				Sound.Stop(played)
			end
			table.clear(state.playingBarrelSounds)
		end
	end
end

local function GetEnvironmentRayParams(self: Controller): RaycastParams
	local excluded = self.envRayExcluded
	table.clear(excluded)
	table.insert(excluded, self.bulletsFolder)
	local runtime = workspace:FindFirstChild("GameRuntime")
	if runtime then
		table.insert(excluded, runtime)
	end
	for _, p in Players:GetPlayers() do
		if p.Character then
			table.insert(excluded, p.Character)
		end
	end
	self.envRayParams.FilterDescendantsInstances = excluded
	return self.envRayParams
end

function ClientGunController.new(host: Host): Controller
	local bulletsFolder = Instance.new("Folder")
	bulletsFolder.Name = "LocalBullets"
	bulletsFolder.Parent = workspace

	local envRayParams = RaycastParams.new()
	envRayParams.FilterType = Enum.RaycastFilterType.Exclude
	envRayParams.RespectCanCollide = true

	local reticleFrame, hitmarkerFrame, centerFrame = host.ui:GetReticleElements()
	local hitmarkerImage = if hitmarkerFrame then hitmarkerFrame:FindFirstChild("HitmarkerImage") :: ImageLabel? else nil
	local hitmarkerScale = if hitmarkerFrame then hitmarkerFrame:FindFirstChildOfClass("UIScale") else nil
	local scaleOrigin = if hitmarkerScale then hitmarkerScale.Scale else 1
	local baseColor = if hitmarkerImage then hitmarkerImage.ImageColor3 else Color3.fromRGB(255, 255, 255)
	local scaleTween: Tween? = nil
	local alphaTween: Tween? = nil
	if hitmarkerScale and hitmarkerImage then
		hitmarkerImage.ImageTransparency = 1
		scaleTween = TweenService:Create(hitmarkerScale, HitmarkerScaleTweenInfo, { Scale = scaleOrigin })
		alphaTween = TweenService:Create(hitmarkerImage, HitmarkerTransparencyTweenInfo, { ImageTransparency = 1 })
	end

	local self = setmetatable({
		host = host,
		scope = Lifecycle.new(),
		weaponStates = {},
		playerConnections = {},
		bulletsFolder = bulletsFolder,
		envRayParams = envRayParams,
		envRayExcluded = {},
		bulletStates = {},
		bulletRadiusCache = {},
		nextBulletId = 1,
		nextFireTime = 0,
		fireHeld = false,
		pendingClickFire = false,
		autoShootOn = false,
		aimDirX = 0,
		aimDirZ = -1,
		lastSentShooting = false,
		lastSentTool = nil,
		aimWasActive = false,
		cameraOffsetApplied = false,
		hitmarkerScaleOrigin = scaleOrigin,
		hitmarkerBaseColor = baseColor,
		hitmarkerScaleTween = scaleTween,
		hitmarkerAlphaTween = alphaTween,
		hitmarkerImage = hitmarkerImage,
		hitmarkerUIScale = hitmarkerScale,
		reticleFrame = reticleFrame,
		reticleTints = CollectReticleTints(reticleFrame),
		reticleLocked = false,
		frameGunAim = nil,
		hitmarkerFrame = hitmarkerFrame,
		centerFrame = centerFrame,
		overloadEffect = nil,
		overloadExpiresAt = 0,
		statusHighlights = {},
		destroyed = false,
	}, ClientGunController)

	for _, p in Players:GetPlayers() do
		self:WatchPlayer(p)
	end
	self.scope:Connect(Players.PlayerAdded:Connect(function(p: Player): ()
		self:WatchPlayer(p)
	end))
	self.scope:Connect(Players.PlayerRemoving:Connect(function(p: Player): ()
		self:UnwatchPlayer(p)
	end))

	return self
end

function ClientGunController.ReleaseWeaponTool(self: Controller, tool: Tool): ()
	local state = self.weaponStates[tool]
	if not state or state.destroyed then
		return
	end
	state.destroyed = true
	self.weaponStates[tool] = nil
	for _, conn in state.connections do
		conn:Disconnect()
	end
	table.clear(state.connections)
	StopLoopedSounds(state)
	if state.idleTrack then
		if state.idleTrack.IsPlaying then
			state.idleTrack:Stop()
		end
		state.idleTrack:Destroy()
		state.idleTrack = nil
	end
	if state.shootTrack then
		if state.shootTrack.IsPlaying then
			state.shootTrack:Stop()
		end
		state.shootTrack:Destroy()
		state.shootTrack = nil
	end
end

function ClientGunController.InitWeaponTool(self: Controller, targetPlayer: Player, tool: Tool): ()
	if self.destroyed or not PersonalRules.WeaponLevel(tool.Name) or self.weaponStates[tool] then
		return
	end
	local soundsAtt, equipSound, shootSounds, initVol, barrelSounds = LoadWeaponSounds(tool)
	local state: WeaponToolState = {
		tool = tool,
		player = targetPlayer,
		idleTrack = nil,
		shootTrack = nil,
		soundsAttachment = soundsAtt,
		equipSound = equipSound,
		shootSounds = shootSounds,
		shootSoundIndex = 0,
		shootInitVolume = initVol,
		playingLoopedSound = nil,
		barrelRotateSounds = barrelSounds,
		playingBarrelSounds = {},
		isShootingLocal = false,
		connections = {},
		destroyed = false,
	}
	self.weaponStates[tool] = state

	if targetPlayer == localPlayer then
		LoadLocalAnimations(state)
	end

	local function OnParentChanged(): ()
		if state.destroyed then
			return
		end
		local parent = tool.Parent
		local backpack = targetPlayer:FindFirstChildOfClass("Backpack")
		if parent ~= targetPlayer.Character and parent ~= backpack then
			self:ReleaseWeaponTool(tool)
			return
		end
		if targetPlayer == localPlayer then
			if parent == targetPlayer.Character then
				if not state.idleTrack or not state.shootTrack then
					LoadLocalAnimations(state)
				end
				if state.idleTrack and not state.idleTrack.IsPlaying then
					state.idleTrack:Play()
				end
				if state.equipSound then
					Sound.PlayGlobal(state.equipSound, false)
				end
			else
				state.isShootingLocal = false
				StopLoopedSounds(state)
				StopAnimations(state)
			end
		elseif parent ~= targetPlayer.Character then
			StopLoopedSounds(state)
		end
	end

	table.insert(state.connections, tool.AncestryChanged:Connect(function(child: Instance): ()
		if child == tool then
			OnParentChanged()
		end
	end))
	table.insert(state.connections, tool.Destroying:Connect(function(): ()
		self:ReleaseWeaponTool(tool)
	end))

	if tool.Parent == targetPlayer.Character then
		if targetPlayer == localPlayer then
			if not state.idleTrack or not state.shootTrack then
				LoadLocalAnimations(state)
			end
			if state.idleTrack and not state.idleTrack.IsPlaying then
				state.idleTrack:Play()
			end
			if state.equipSound then
				Sound.PlayGlobal(state.equipSound, false)
			end
		end
	end
end

function ClientGunController.WatchPlayer(self: Controller, targetPlayer: Player): ()
	if self.playerConnections[targetPlayer] then
		return
	end
	local conns: { RBXScriptConnection } = {}
	self.playerConnections[targetPlayer] = conns

	local function Scan(container: Instance?): ()
		if not container then
			return
		end
		for _, child in container:GetChildren() do
			if child:IsA("Tool") then
				self:InitWeaponTool(targetPlayer, child)
			end
		end
		table.insert(conns, container.ChildAdded:Connect(function(child: Instance): ()
			if child:IsA("Tool") then
				self:InitWeaponTool(targetPlayer, child)
			end
		end))
	end

	table.insert(conns, targetPlayer.CharacterAdded:Connect(function(character: Model): ()
		Scan(character)
	end))
	table.insert(conns, targetPlayer.ChildAdded:Connect(function(child: Instance): ()
		if child:IsA("Backpack") then
			Scan(child)
		end
	end))
	if targetPlayer.Character then
		Scan(targetPlayer.Character)
	end
	local backpack = targetPlayer:FindFirstChildOfClass("Backpack")
	if backpack then
		Scan(backpack)
	end
end

function ClientGunController.UnwatchPlayer(self: Controller, targetPlayer: Player): ()
	local conns = self.playerConnections[targetPlayer]
	if conns then
		for _, conn in conns do
			conn:Disconnect()
		end
		self.playerConnections[targetPlayer] = nil
	end
	for tool, state in self.weaponStates do
		if state.player == targetPlayer then
			self:ReleaseWeaponTool(tool)
		end
	end
end

function ClientGunController.SetFireHeld(self: Controller, held: boolean): ()
	if held then
		self.pendingClickFire = true
	end
	self.fireHeld = held
end

local function ClearOverloadEffect(self: Controller): ()
	if self.overloadEffect then
		if self.overloadEffect.Parent then
			self.overloadEffect:Destroy()
		end
		self.overloadEffect = nil
	end
	self.overloadExpiresAt = 0
end

local function TriggerOverloadEffect(self: Controller, character: Model, root: BasePart, now: number): ()
	local duration = BulletPassiveRules.GetOverloadEffectDuration()
	self.overloadExpiresAt = now + duration
	local existing = self.overloadEffect
	if existing and existing.Parent == character then
		return
	end
	ClearOverloadEffect(self)
	self.overloadExpiresAt = now + duration
	local template = ModelTemplates.FindEffect("PlayerOverloadEffect")
	if not template then
		return
	end
	local clone = template:Clone()
	clone:PivotTo(root.CFrame)
	for _, desc in clone:GetDescendants() do
		if desc:IsA("WeldConstraint") then
			desc.Part1 = root
		elseif desc:IsA("ParticleEmitter") then
			desc.Enabled = true
		end
	end
	clone.Parent = character
	self.overloadEffect = clone
end

function ClientGunController.StopAll(self: Controller): ()
	if self.destroyed then
		return
	end
	self.fireHeld = false
	self.pendingClickFire = false
	self.frameGunAim = nil
	self:SyncShootingState(nil, false)
	self:UpdateReticle(false, false)
	ClearOverloadEffect(self)
	local character = localPlayer.Character
	local humanoid = if character then character:FindFirstChildOfClass("Humanoid") else nil
	if humanoid then
		if self.aimWasActive then
			humanoid.AutoRotate = true
		end
		if self.cameraOffsetApplied then
			humanoid.CameraOffset = Vector3.zero
		end
	end
	self.aimWasActive = false
	self.cameraOffsetApplied = false
	for _, state in self.weaponStates do
		state.isShootingLocal = false
		StopLoopedSounds(state)
		StopAnimations(state)
	end
end

function ClientGunController.ToggleAutoShoot(self: Controller): ()
	self.autoShootOn = not self.autoShootOn
	self.host.ui:SetAutoShootActive(self.autoShootOn)
end

function ClientGunController.IsAutoShootOn(self: Controller): boolean
	return self.autoShootOn
end

function ClientGunController.IsAimActive(self: Controller): boolean
	return self.aimWasActive
end

function ClientGunController.PlayHeadshotSound(_self: Controller): ()
	local template = Sound.GetSoundTemplate("HitImpact")
	if not template then
		return
	end
	local clone = template:Clone()
	clone.Looped = false
	clone.PlaybackSpeed = Config.Combat.Headshot.SoundPitch
	clone.Volume = math.min(2, template.Volume * 1.15)
	clone.Parent = SoundService
	clone:Play()
	Debris:AddItem(clone, math.max(0.5, clone.TimeLength / math.max(0.25, clone.PlaybackSpeed) + 0.1))
end

function ClientGunController.ShowHitmarker(self: Controller, isHeadshot: boolean?): ()
	if not self.hitmarkerImage or not self.hitmarkerUIScale then
		return
	end
	if self.hitmarkerScaleTween and self.hitmarkerScaleTween.PlaybackState == Enum.PlaybackState.Playing then
		self.hitmarkerScaleTween:Cancel()
	end
	if self.hitmarkerAlphaTween and self.hitmarkerAlphaTween.PlaybackState == Enum.PlaybackState.Playing then
		self.hitmarkerAlphaTween:Cancel()
	end
	local headshot = isHeadshot == true
	self.hitmarkerImage.ImageColor3 = if headshot then Config.Combat.Headshot.HitmarkerColor else self.hitmarkerBaseColor
	self.hitmarkerImage.ImageTransparency = 0
	local startScale = if headshot then Config.Combat.Headshot.HitmarkerStartScale else HitmarkerStartScale
	self.hitmarkerUIScale.Scale = startScale * self.hitmarkerScaleOrigin
	if self.hitmarkerScaleTween then
		self.hitmarkerScaleTween:Play()
	end
	if self.hitmarkerAlphaTween then
		self.hitmarkerAlphaTween:Play()
	end
end

function ClientGunController.SyncShootingState(self: Controller, tool: Tool?, isShooting: boolean): ()
	if tool then
		local state = self.weaponStates[tool]
		if state then
			state.isShootingLocal = isShooting
		end
	end
	if isShooting == self.lastSentShooting and tool == self.lastSentTool then
		return
	end
	self.lastSentShooting = isShooting
	self.lastSentTool = tool
	Net.RequestShootingState(isShooting)
end

function ClientGunController.SpawnBulletVisual(
	self: Controller,
	origin: Vector3,
	direction: Vector3,
	bulletId: number,
	remainingLife: number,
	isRemote: boolean,
	bulletModelName: string,
	weaponLevel: number,
	pierceRemaining: number?,
	radiusBonus: number?
): BulletState?
	local template = ModelTemplates.FindEffect(bulletModelName)
	if not template then
		return nil
	end
	local bulletModel = template:Clone()
	local radius = SetupBulletModel(bulletModel) + (radiusBonus or 0)
	bulletModel.Name = string.format("Bullet_%d", bulletId)
	local unitDir = if direction.Magnitude > AimDirectionEpsilon then direction.Unit else Vector3.new(0, 0, -1)
	local velocity = unitDir * Config.Combat.Gun.BulletSpeed
	SetBulletPosition(bulletModel, origin, velocity)
	bulletModel.Parent = self.bulletsFolder
	local state: BulletState = {
		model = bulletModel,
		bulletId = bulletId,
		velocity = velocity,
		remainingLife = remainingLife,
		isRemote = isRemote,
		previousPosition = origin,
		radius = radius,
		weaponLevel = weaponLevel,
		pierceRemaining = pierceRemaining or 0,
		hitTargets = {},
	}
	table.insert(self.bulletStates, state)
	return state
end

function ClientGunController.SpawnHitscanVisualBullet(
	self: Controller,
	origin: Vector3,
	endPosition: Vector3,
	bulletId: number,
	bulletModelName: string,
	weaponLevel: number
): BulletState?
	local delta = endPosition - origin
	local distance = delta.Magnitude
	if distance < 0.1 then
		return nil
	end
	local template = ModelTemplates.FindEffect(bulletModelName)
	if not template then
		return nil
	end
	local bulletModel = template:Clone()
	local radius = SetupBulletModel(bulletModel)
	bulletModel.Name = string.format("Bullet_%d", bulletId)
	local unitDir = delta / distance
	local minDuration = math.max(0.01, Config.Combat.Gun.HitscanVisualMinDuration)
	local speed = math.min(Config.Combat.Gun.HitscanVisualSpeed, distance / minDuration)
	local velocity = unitDir * speed
	SetBulletPosition(bulletModel, origin, velocity)
	bulletModel.Parent = self.bulletsFolder
	local state: BulletState = {
		model = bulletModel,
		bulletId = bulletId,
		velocity = velocity,
		remainingLife = distance / math.max(speed, 1) + 0.05,
		isRemote = true,
		previousPosition = origin,
		radius = radius,
		weaponLevel = weaponLevel,
		pierceRemaining = 0,
		hitTargets = {},
		isVisualOnly = true,
		endPosition = endPosition,
		remainingDistance = distance,
	}
	table.insert(self.bulletStates, state)
	return state
end

function ClientGunController.SetReticleTargetLocked(self: Controller, locked: boolean): ()
	if locked == self.reticleLocked then
		return
	end
	self.reticleLocked = locked
	local tints = self.reticleTints
	if not tints then
		return
	end
	local highlightColor = Config.Combat.Gun.ReticleTargetColor
	for _, entry in tints do
		if entry.inst.Parent then
			(entry.inst :: any)[entry.prop] = if locked then highlightColor else entry.baseColor
		end
	end
end

function ClientGunController.PlaySurfaceImpact(self: Controller, templateName: string, position: Vector3, normal: Vector3): ()
	local template = ModelTemplates.FindEffectInstance(templateName)
	if not template or not (template:IsA("Model") or template:IsA("BasePart")) then
		return
	end
	local safeNormal = if normal.Magnitude > 0.01 then normal.Unit else Vector3.yAxis
	ParticleExtension.PlayParticleEffect(template :: PVInstance, CFrame.lookAt(position, position + safeNormal))
end

function ClientGunController.TryFire(self: Controller, character: Model, tool: Tool, level: number, now: number): ()
	if now < self.nextFireTime then
		return
	end
	local root = character:FindFirstChild("HumanoidRootPart")
	if not root or not root:IsA("BasePart") then
		return
	end
	local tier = PersonalRules.GetWeaponTier(level)
	local effectiveInterval = BulletPassiveRules.GetEffectiveFireInterval(tier)
	self.nextFireTime = now + effectiveInterval

	if tier.passiveOverload > 0 then
		TriggerOverloadEffect(self, character, root, now)
	end

	local weaponState = self.weaponStates[tool]
	if weaponState then
		if not weaponState.idleTrack or not weaponState.shootTrack then
			LoadLocalAnimations(weaponState)
		end
		if weaponState.shootTrack then
			local speed = math.max(weaponState.shootTrack.Length / effectiveInterval, 1)
			weaponState.shootTrack:Play(0, 1, speed)
		end
		PlayWeaponShootSound(weaponState, true)
	end

	local bulletModelName = BulletPassiveRules.ResolveBulletModel(tier)
	local pierceCount = BulletPassiveRules.GetPierceCount(tier)
	local radiusBonus = BulletPassiveRules.GetBulletRadiusBonus(tier)
	local candidates = self.host.getStreetTargets()

	if PersonalRules.IsHitscanWeapon(level) then
		local rayParams = GetEnvironmentRayParams(self)
		local fallbackFacing = GetHorizontalDirection(self.aimDirX, self.aimDirZ)
		local rayStart = ResolveSafeRayStart(root, tool, fallbackFacing, rayParams)
		local resolvedAim: GunAimResult
		if self.frameGunAim then
			resolvedAim = self.frameGunAim
		else
			local camera = workspace.CurrentCamera
			if camera then
				resolvedAim = ResolveGunAim(self, camera, character, root, tool, tier, candidates, rayParams)
			else
				resolvedAim = {
					aimDirection = fallbackFacing,
					facingDir = fallbackFacing,
					lockedTargetId = nil,
					lockedHitPos = nil,
					lockedHitNormal = nil,
					aimPoint = nil,
				}
			end
		end
		local useCamRay = resolvedAim.cameraRayOrigin ~= nil and resolvedAim.cameraRayDir ~= nil
		local baseDir = if useCamRay then resolvedAim.cameraRayDir :: Vector3 else resolvedAim.aimDirection
		local camera = workspace.CurrentCamera
		local flatCamLook = if camera
			then GetHorizontalDirection(camera.CFrame.LookVector.X, camera.CFrame.LookVector.Z)
			else fallbackFacing
		local isKbm = IsKeyboardAndMousePreferred()
		local candidateMap: { [string]: BulletHitbox.TargetCandidate } = {}
		for _, cand in candidates do
			candidateMap[cand.id] = cand
		end
		local rayRadius = if useCamRay then radiusBonus else (GetCachedBulletRadius(self, bulletModelName) + radiusBonus)
		local maxHitsPerBullet = if pierceCount < 0 then Config.Combat.Melee.MaxTargets else (1 + pierceCount)
		local netBullets: { Types.FireBulletNetInfo } = {}
		local anyHit = false
		local anyHeadshot = false

		local function FireOneHitscan(dir: Vector3, scatterIndex: number): ()
			local bulletId = self.nextBulletId
			self.nextBulletId += 1
			local acceptedHits: { BulletHitbox.SegmentHitResult } = {}
			local seenTargets: { [string]: boolean } = {}
			local wallHit: RaycastResult? = nil
			local rayEnd: Vector3
			local unitDir: Vector3
			local stoppedByTarget = false

			if useCamRay then
				local camOrigin = resolvedAim.cameraRayOrigin :: Vector3
				local camDir = if dir.Magnitude > AimDirectionEpsilon then dir.Unit else baseDir.Unit
				local camMaxDist = math.min(600, (root.Position - camOrigin).Magnitude + tier.range + 40)
				local camWallHit = workspace:Raycast(camOrigin, camDir * camMaxDist, rayParams)
				local camRayEnd = if camWallHit then camWallHit.Position else camOrigin + camDir * camMaxDist
				local rawHits = BulletHitbox.QueryRayTargets3D(camOrigin, camRayEnd, rayRadius, Config.Combat.Gun.HitboxHeight, candidates)
				for _, hit in rawHits do
					if seenTargets[hit.id] then
						continue
					end
					local cand = candidateMap[hit.id]
					if not cand then
						continue
					end
					if not isKbm then
						local rel = hit.hitPosition - root.Position
						if rel.X * flatCamLook.X + rel.Z * flatCamLook.Z < -1.0 then
							continue
						end
					end
					local candRadius = cand.radius or 0
					if math.max(0, (cand.position - rayStart).Magnitude - candRadius) > tier.range then
						continue
					end
					if not (HasClearClientLOS(rayStart, hit.hitPosition, rayParams) or HasClearClientLOS(rayStart, cand.position, rayParams)) then
						continue
					end
					seenTargets[hit.id] = true
					table.insert(acceptedHits, hit)
					if #acceptedHits >= maxHitsPerBullet then
						break
					end
				end
				if camWallHit and (camWallHit.Position - rayStart).Magnitude <= tier.range then
					wallHit = camWallHit
					rayEnd = camWallHit.Position
				else
					local toCamEnd = camRayEnd - rayStart
					local clampedDir = if toCamEnd.Magnitude > AimDirectionEpsilon then toCamEnd.Unit else fallbackFacing
					rayEnd = rayStart + clampedDir * tier.range
				end
			else
				local fallbackUnitDir = if dir.Magnitude > AimDirectionEpsilon then dir.Unit else fallbackFacing
				wallHit = workspace:Raycast(rayStart, fallbackUnitDir * tier.range, rayParams)
				rayEnd = if wallHit then wallHit.Position else rayStart + fallbackUnitDir * tier.range
				local rawHits = BulletHitbox.QueryRayTargets3D(rayStart, rayEnd, rayRadius, Config.Combat.Gun.HitboxHeight, candidates)
				for _, hit in rawHits do
					if not seenTargets[hit.id] then
						seenTargets[hit.id] = true
						table.insert(acceptedHits, hit)
						if #acceptedHits >= maxHitsPerBullet then
							break
						end
					end
				end
			end

			local lockedId = resolvedAim.lockedTargetId
			if scatterIndex == 0 and lockedId ~= nil and not seenTargets[lockedId] then
				local lockedPos = resolvedAim.lockedHitPos or rayEnd
				local lockedNormal = resolvedAim.lockedHitNormal or -GetHorizontalDirection(lockedPos.X - rayStart.X, lockedPos.Z - rayStart.Z)
				local fallbackHit: BulletHitbox.SegmentHitResult = {
					id = lockedId,
					distance = (lockedPos - rayStart).Magnitude,
					hitPosition = lockedPos,
					hitNormal = lockedNormal,
					isHeadshot = resolvedAim.lockedIsHeadshot == true,
				}
				table.insert(acceptedHits, 1, fallbackHit)
				if #acceptedHits > maxHitsPerBullet then
					table.remove(acceptedHits)
				end
			end

			stoppedByTarget = pierceCount >= 0 and #acceptedHits > pierceCount
			local finalEndPos = if stoppedByTarget then acceptedHits[#acceptedHits].hitPosition else rayEnd
			local finalDelta = finalEndPos - rayStart
			unitDir = if finalDelta.Magnitude > AimDirectionEpsilon then finalDelta.Unit else fallbackFacing
			local netHits: { Types.FireBulletHitNetInfo }? = nil
			if #acceptedHits > 0 then
				anyHit = true
				local list: { Types.FireBulletHitNetInfo } = {}
				for _, hit in acceptedHits do
					self:PlaySurfaceImpact("LivingOrganismImpact", hit.hitPosition, hit.hitNormal)
					local hitIsHeadshot = hit.isHeadshot == true
					if hitIsHeadshot then
						anyHeadshot = true
					end
					table.insert(list, {
						target = hit.id,
						hitPosition = hit.hitPosition,
						isHeadshot = hitIsHeadshot,
					})
				end
				netHits = list
			end
			if not stoppedByTarget and wallHit then
				self:PlaySurfaceImpact("NonLivingThingImpact", wallHit.Position, wallHit.Normal)
			end
			self:SpawnHitscanVisualBullet(rayStart, finalEndPos, bulletId, bulletModelName, level)
			table.insert(netBullets, {
				bulletId = bulletId,
				origin = rayStart,
				direction = unitDir,
				scatterIndex = scatterIndex,
				endPosition = finalEndPos,
				hits = netHits,
			})
		end

		FireOneHitscan(baseDir, 0)
		if tier.pelletHalfCount > 0 then
			local step = math.rad(tier.spreadAngle)
			for i = 1, tier.pelletHalfCount do
				FireOneHitscan(PersonalRules.RotateDirectionYaw(baseDir, -step * i), i * 2 - 1)
				FireOneHitscan(PersonalRules.RotateDirectionYaw(baseDir, step * i), i * 2)
			end
		end
		if anyHit then
			self:ShowHitmarker(anyHeadshot)
			if anyHeadshot then
				self:PlayHeadshotSound()
			end
		end
		Net.FireBullets(netBullets)
		return
	end

	local rayParams = GetEnvironmentRayParams(self)
	local fallbackFacing = GetHorizontalDirection(self.aimDirX, self.aimDirZ)
	local origin = ResolveSafeRayStart(root, tool, fallbackFacing, rayParams)
	local resolvedAim: GunAimResult
	if self.frameGunAim then
		resolvedAim = self.frameGunAim
	else
		local camera = workspace.CurrentCamera
		if camera then
			resolvedAim = ResolveGunAim(self, camera, character, root, tool, tier, candidates, rayParams)
		else
			resolvedAim = {
				aimDirection = fallbackFacing,
				facingDir = fallbackFacing,
				lockedTargetId = nil,
				lockedHitPos = nil,
				lockedHitNormal = nil,
				aimPoint = nil,
			}
		end
	end
	local direction = if resolvedAim.aimDirection.Magnitude > AimDirectionEpsilon
		then resolvedAim.aimDirection.Unit
		else fallbackFacing

	local life = PersonalRules.GetBulletLifetime(level)
	local netBullets: { Types.FireBulletNetInfo } = {}
	local function EmitOne(dir: Vector3, scatterIndex: number): ()
		local bulletId = self.nextBulletId
		self.nextBulletId += 1
		self:SpawnBulletVisual(origin, dir, bulletId, life, false, bulletModelName, level, pierceCount, radiusBonus)
		table.insert(netBullets, {
			bulletId = bulletId,
			origin = origin,
			direction = dir,
			scatterIndex = scatterIndex,
		})
	end

	EmitOne(direction, 0)
	if tier.pelletHalfCount > 0 then
		local step = math.rad(tier.spreadAngle)
		for i = 1, tier.pelletHalfCount do
			EmitOne(PersonalRules.RotateDirectionYaw(direction, -step * i), i * 2 - 1)
			EmitOne(PersonalRules.RotateDirectionYaw(direction, step * i), i * 2)
		end
	end
	Net.FireBullets(netBullets)
end

function ClientGunController.UpdateReticle(self: Controller, aimActive: boolean, targetLocked: boolean?): ()
	local reticle = self.reticleFrame
	if reticle then
		reticle.Visible = aimActive
		if aimActive then
			local pos = CenterPosition
			if IsKeyboardAndMousePreferred() and not IsFirstPersonLocked() and self.centerFrame then
				local absSize = self.centerFrame.AbsoluteSize
				if absSize.X > 0 and absSize.Y > 0 then
					local mouse = UserInputService:GetMouseLocation()
					local relative = mouse - GuiService:GetGuiInset() - self.centerFrame.AbsolutePosition
					pos = UDim2.fromScale(relative.X / absSize.X, relative.Y / absSize.Y)
				end
			end
			reticle.Position = pos
			if self.hitmarkerFrame then
				self.hitmarkerFrame.Position = pos
			end
		end
	end
	if self.SetReticleTargetLocked then
		self:SetReticleTargetLocked(aimActive and targetLocked == true)
	end
	self.host.ui:SetReticleActive(aimActive and IsKeyboardAndMousePreferred())
end

function ClientGunController.UpdateBullets(self: Controller, dt: number): ()
	if #self.bulletStates == 0 then
		return
	end
	local candidates = self.host.getStreetTargets()
	local rayParams = GetEnvironmentRayParams(self)
	local idx = #self.bulletStates
	while idx > 0 do
		local bullet = self.bulletStates[idx]
		if bullet.isVisualOnly then
			bullet.remainingLife -= dt
			local speed = bullet.velocity.Magnitude
			local stepDist = speed * dt
			local remDist = bullet.remainingDistance or 0
			local keep = bullet.remainingLife > 0 and remDist > stepDist
			if keep then
				local nextPos = bullet.previousPosition + bullet.velocity * dt
				SetBulletPosition(bullet.model, nextPos, bullet.velocity)
				bullet.previousPosition = nextPos
				bullet.remainingDistance = remDist - stepDist
			else
				if bullet.model.Parent then
					bullet.model:Destroy()
				end
				table.remove(self.bulletStates, idx)
			end
			idx -= 1
			continue
		end
		bullet.remainingLife -= dt
		local keep = bullet.remainingLife > 0
		if keep then
			local prevPos = bullet.previousPosition
			local nextPos = prevPos + bullet.velocity * dt
			local stepVec = nextPos - prevPos
			local wallHit = if stepVec.Magnitude > 0.0001 then workspace:Raycast(prevPos, stepVec, rayParams) else nil
			local stepEnd = if wallHit then wallHit.Position else nextPos

			if not bullet.isRemote then
				local hits = BulletHitbox.QueryRayTargets3D(prevPos, stepEnd, bullet.radius, Config.Combat.Gun.HitboxHeight, candidates)
				for _, hit in hits do
					if not bullet.hitTargets[hit.id] then
						bullet.hitTargets[hit.id] = true
						local isHeadshot = hit.isHeadshot == true
						self:PlaySurfaceImpact("LivingOrganismImpact", hit.hitPosition, hit.hitNormal)
						self:ShowHitmarker(isHeadshot)
						if isHeadshot then
							self:PlayHeadshotSound()
						end
						Net.FireBulletHit(bullet.bulletId, hit.id, hit.hitPosition, isHeadshot)
						if bullet.pierceRemaining == 0 then
							keep = false
							break
						elseif bullet.pierceRemaining > 0 then
							bullet.pierceRemaining -= 1
						end
					end
				end
				if keep and wallHit then
					local tier = PersonalRules.GetWeaponTier(bullet.weaponLevel)
					if tier.explosionRadius > 0 then
						local explodePos = wallHit.Position + wallHit.Normal * 0.25
						Net.FireBulletExplode(bullet.bulletId, explodePos)
					else
						self:PlaySurfaceImpact("NonLivingThingImpact", wallHit.Position, wallHit.Normal)
					end
					keep = false
				end
			elseif wallHit then
				keep = false
			end

			if keep then
				SetBulletPosition(bullet.model, nextPos, bullet.velocity)
				bullet.previousPosition = nextPos
			end
		end
		if not keep then
			if bullet.model.Parent then
				bullet.model:Destroy()
			end
			table.remove(self.bulletStates, idx)
		end
		idx -= 1
	end
end

function ClientGunController.Update(self: Controller, dt: number): ()
	if self.destroyed then
		return
	end
	local now = os.clock()
	local character = localPlayer.Character
	local humanoid = if character then character:FindFirstChildOfClass("Humanoid") else nil
	local root = if character then character:FindFirstChild("HumanoidRootPart") else nil
	local tool = PersonalRules.FindWeapon(character)
	local level = PersonalRules.ResolveWeaponLevel(tool, character)
	local alive = humanoid ~= nil and humanoid.Health > 0 and humanoid:GetState() ~= Enum.HumanoidStateType.Dead
	local weaponActive = alive and tool ~= nil and level ~= nil and self.host.isAimAllowed()
	local isMelee = level ~= nil and PersonalRules.IsMeleeWeapon(level)
	local gunAimActive = weaponActive and not isMelee
	local targetLocked = false
	self.frameGunAim = nil

	if not gunAimActive then
		self.fireHeld = false
		self.pendingClickFire = false
	end
	if gunAimActive and character and humanoid and root and root:IsA("BasePart") then
		local fpLocked = IsFirstPersonLocked()
		if fpLocked then
			if not humanoid.AutoRotate then
				humanoid.AutoRotate = true
			end
		elseif humanoid.AutoRotate then
			humanoid.AutoRotate = false
		end
		self.aimWasActive = true
		if IsTouchPreferred() and not fpLocked then
			humanoid.CameraOffset = Config.Combat.Gun.TouchCameraOffset
			self.cameraOffsetApplied = true
		elseif self.cameraOffsetApplied then
			humanoid.CameraOffset = Vector3.zero
			self.cameraOffsetApplied = false
		end
		local camera = workspace.CurrentCamera
		if camera then
			if level and self.host.getStreetTargets then
				local tier = PersonalRules.GetWeaponTier(level)
				local aimResult = ResolveGunAim(
					self,
					camera,
					character,
					root,
					tool :: Tool,
					tier,
					self.host.getStreetTargets(),
					GetEnvironmentRayParams(self)
				)
				self.frameGunAim = aimResult
				targetLocked = aimResult.lockedTargetId ~= nil
				self.aimDirX = aimResult.facingDir.X
				self.aimDirZ = aimResult.facingDir.Z
				if not fpLocked then
					root.CFrame = CFrame.lookAlong(root.Position, aimResult.facingDir)
				end
			else
				local aimDir: Vector3
				if IsKeyboardAndMousePreferred() and not fpLocked then
					aimDir = GetAimDirectionFromViewport(camera, UserInputService:GetMouseLocation(), character)
				else
					aimDir = GetAimDirectionFromCamera(camera, self.aimDirX, self.aimDirZ)
				end
				self.aimDirX = aimDir.X
				self.aimDirZ = aimDir.Z
				if not fpLocked then
					root.CFrame = CFrame.lookAlong(root.Position, GetHorizontalDirection(aimDir.X, aimDir.Z))
				end
			end
		end
	elseif self.aimWasActive or self.cameraOffsetApplied then
		self.aimWasActive = false
		if humanoid then
			humanoid.AutoRotate = true
			if self.cameraOffsetApplied then
				humanoid.CameraOffset = Vector3.zero
			end
		end
		self.cameraOffsetApplied = false
	end

	self:UpdateReticle(gunAimActive, targetLocked)

	local effectiveGunFire = gunAimActive and (self.fireHeld or self.pendingClickFire or (self.autoShootOn and IsTouchPreferred()))
	self:SyncShootingState(if gunAimActive then tool else nil, effectiveGunFire)
	if effectiveGunFire and character and tool and level then
		self:TryFire(character, tool, level, now)
		self.pendingClickFire = false
	end
	self.frameGunAim = nil

	for _, p in Players:GetPlayers() do
		local pChar = p.Character
		local pTool = if pChar then PersonalRules.FindWeapon(pChar) else nil
		if pTool then
			local state = self.weaponStates[pTool]
			if state then
				local isLocal = p == localPlayer
				local shooting = if isLocal then state.isShootingLocal else (pTool:GetAttribute("IsShooting") == true)
				UpdateLoopedSounds(state, shooting, dt, isLocal)
			end
		end
	end

	self:UpdateBullets(dt)
	if self.StepPassiveEffects then
		self:StepPassiveEffects(now)
	end
end

function ClientGunController.OnRemoteBulletsFired(self: Controller, notice: Types.Notice): ()
	if self.destroyed or not notice.actor or notice.actor == localPlayer.UserId or not notice.bullets or not notice.weaponLevel then
		return
	end
	local isBrute = notice.bruteWeapon == true
	local isHitscan = if isBrute then BruteRules.IsHitscanWeapon(notice.weaponLevel) else PersonalRules.IsHitscanWeapon(notice.weaponLevel)
	local now = workspace:GetServerTimeNow()
	local elapsed = math.max(0, now - (notice.started or now))
	local tier = if isBrute then BruteRules.GetWeaponTier(notice.weaponLevel) else PersonalRules.GetWeaponTier(notice.weaponLevel)
	local bulletModelName = BulletPassiveRules.ResolveBulletModel(tier)

	if isHitscan then
		if elapsed > 0.5 then
			return
		end
		if notice.actor <= 0 then
			if #tier.shootSounds > 0 and #notice.bullets > 0 then
				local soundId = tier.shootSounds[math.random(1, #tier.shootSounds)]
				Sound.PlaySoundId(soundId, notice.bullets[1].origin, nil, nil, false)
			end
		else
			local shooter = Players:GetPlayerByUserId(notice.actor)
			local sChar = if shooter then shooter.Character else nil
			local sTool = if sChar then PersonalRules.FindWeapon(sChar) else nil
			if sTool and self.weaponStates[sTool] then
				PlayWeaponShootSound(self.weaponStates[sTool], false)
			end
		end
		for _, info in notice.bullets do
			local dir = if info.direction.Magnitude > AimDirectionEpsilon then info.direction.Unit else Vector3.new(0, 0, -1)
			local endPos = info.endPosition or (info.origin + dir * tier.range)
			self:SpawnHitscanVisualBullet(info.origin, endPos, info.bulletId, bulletModelName, notice.weaponLevel)
		end
		return
	end

	local lifetime = if isBrute then BruteRules.GetBulletLifetime(notice.weaponLevel) else PersonalRules.GetBulletLifetime(notice.weaponLevel)
	local remaining = lifetime - elapsed
	if remaining <= 0 then
		return
	end
	if notice.actor <= 0 then
		if #tier.shootSounds > 0 and #notice.bullets > 0 then
			local soundId = tier.shootSounds[math.random(1, #tier.shootSounds)]
			Sound.PlaySoundId(soundId, notice.bullets[1].origin, nil, nil, false)
		end
	else
		local shooter = Players:GetPlayerByUserId(notice.actor)
		local sChar = if shooter then shooter.Character else nil
		local sTool = if sChar then PersonalRules.FindWeapon(sChar) else nil
		if sTool and self.weaponStates[sTool] then
			PlayWeaponShootSound(self.weaponStates[sTool], false)
		end
	end
	local pierceCount = BulletPassiveRules.GetPierceCount(tier)
	local radiusBonus = BulletPassiveRules.GetBulletRadiusBonus(tier)
	for _, info in notice.bullets do
		local dir = if info.direction.Magnitude > AimDirectionEpsilon then info.direction.Unit else Vector3.new(0, 0, -1)
		local spawnPos = info.origin + dir * Config.Combat.Gun.BulletSpeed * elapsed
		self:SpawnBulletVisual(spawnPos, dir, info.bulletId, remaining, true, bulletModelName, notice.weaponLevel, pierceCount, radiusBonus)
	end
end

function ClientGunController.OnBulletExplosion(self: Controller, notice: Types.Notice): ()
	if self.destroyed or not notice.position then
		return
	end
	local position = notice.position
	Sound.Play("ExplosionSound", position)
	local template = ModelTemplates.FindEffect("ExplosionEffect")
	if not template then
		return
	end
	local clone = template:Clone()
	local radius = notice.explosionRadius or 10
	local scale = math.max(0.1, radius / Config.Combat.Gun.ExplosionEffectScaleDivisor)
	pcall(function(): ()
		clone:ScaleTo(scale)
	end)
	for _, d in clone:GetDescendants() do
		if d:IsA("BasePart") then
			d.Anchored = true
			d.CanCollide = false
			d.CanQuery = false
			d.CanTouch = false
		end
	end
	clone:PivotTo(CFrame.new(position))
	clone.Parent = workspace
	local maxLife = 0.5
	for _, d in clone:GetDescendants() do
		if d:IsA("ParticleEmitter") then
			local emitCount = d:GetAttribute("EmitCount")
			d:Emit(if typeof(emitCount) == "number" then emitCount else 16)
			if d.Lifetime.Max > maxLife then
				maxLife = d.Lifetime.Max
			end
		end
	end
	Debris:AddItem(clone, maxLife)
end

function ClientGunController.StepPassiveEffects(self: Controller, now: number): ()
	if self.overloadEffect then
		local char = localPlayer.Character
		if now >= self.overloadExpiresAt or not char or self.overloadEffect.Parent ~= char then
			ClearOverloadEffect(self)
		end
	end
	local expiredKeys: { string } = {}
	for key, entry in self.statusHighlights do
		if now >= entry.expiresAt or not entry.highlight.Parent then
			table.insert(expiredKeys, key)
		end
	end
	for _, key in expiredKeys do
		local entry = self.statusHighlights[key]
		if entry and entry.highlight.Parent then
			entry.highlight:Destroy()
		end
		self.statusHighlights[key] = nil
	end
end

function ClientGunController.OnChainLightning(self: Controller, notice: Types.Notice): ()
	if self.destroyed or not notice.chainPoints or #notice.chainPoints < 2 then
		return
	end
	local points = notice.chainPoints
	local level = math.clamp(math.floor(notice.chainLevel or 1), 1, 3)
	local template = ModelTemplates.FindEffectInstance("ChainLightning" .. tostring(level))
	if not template or not template:IsA("BasePart") then
		return
	end
	local duration = BulletPassiveRules.GetChainBeamDuration()
	for i = 1, #points - 1 do
		local clone = template:Clone()
		clone.Parent = workspace
		local att1 = clone:FindFirstChild("Attachment1")
		local att2 = clone:FindFirstChild("Attachment2")
		if att1 and att1:IsA("Attachment") then
			att1.WorldPosition = points[i]
		end
		if att2 and att2:IsA("Attachment") then
			att2.WorldPosition = points[i + 1]
		end
		Debris:AddItem(clone, duration)
	end
end

function ClientGunController.OnStatusEffect(self: Controller, notice: Types.Notice): ()
	if self.destroyed or not notice.targetId or not notice.statusKind then
		return
	end
	local model = self.host.getTargetModel(notice.targetId)
	if not model or not model.Parent then
		return
	end
	local key = notice.targetId .. ":" .. notice.statusKind
	local duration = notice.statusDuration or 2.0
	local expiresAt = os.clock() + duration
	local existing = self.statusHighlights[key]
	if existing and existing.highlight.Parent == model then
		existing.expiresAt = math.max(existing.expiresAt, expiresAt)
		return
	end
	if existing and existing.highlight.Parent then
		existing.highlight:Destroy()
	end
	local highlight = Instance.new("Highlight")
	highlight.Name = "PassiveStatusHighlight_" .. notice.statusKind
	highlight.DepthMode = Enum.HighlightDepthMode.Occluded
	highlight.FillTransparency = 0.6
	highlight.OutlineTransparency = 0.15
	if notice.statusKind == "Burn" then
		highlight.FillColor = Color3.fromRGB(255, 110, 30)
		highlight.OutlineColor = Color3.fromRGB(255, 200, 60)
	else
		highlight.FillColor = Color3.fromRGB(80, 200, 255)
		highlight.OutlineColor = Color3.fromRGB(180, 240, 255)
	end
	highlight.Adornee = model
	highlight.Parent = model
	self.statusHighlights[key] = {
		highlight = highlight,
		expiresAt = expiresAt,
	}
end

function ClientGunController.Destroy(self: Controller): ()
	if self.destroyed then
		return
	end
	self.destroyed = true
	self.fireHeld = false
	self.pendingClickFire = false
	self.frameGunAim = nil
	self:SyncShootingState(nil, false)
	self:UpdateReticle(false, false)
	ClearOverloadEffect(self)
	for _, entry in self.statusHighlights do
		if entry.highlight.Parent then
			entry.highlight:Destroy()
		end
	end
	table.clear(self.statusHighlights)
	local character = localPlayer.Character
	local humanoid = if character then character:FindFirstChildOfClass("Humanoid") else nil
	if humanoid then
		if self.aimWasActive then
			humanoid.AutoRotate = true
		end
		if self.cameraOffsetApplied then
			humanoid.CameraOffset = Vector3.zero
		end
	end
	self.aimWasActive = false
	self.cameraOffsetApplied = false
	for tool in table.clone(self.weaponStates) do
		self:ReleaseWeaponTool(tool)
	end
	for p in table.clone(self.playerConnections) do
		self:UnwatchPlayer(p)
	end
	for _, bullet in self.bulletStates do
		if bullet.model.Parent then
			bullet.model:Destroy()
		end
	end
	table.clear(self.bulletStates)
	if self.bulletsFolder.Parent then
		self.bulletsFolder:Destroy()
	end
	self.scope:Destroy()
end

return ClientGunController
