-- 客户端恐怖事件总控：维护全量恐怖状态快照、驱动昼夜光照/HUD/法阵/蛋/怪物视图，并向武器系统提供可击杀目标
--!strict
local Players = game:GetService("Players")
local Debris = game:GetService("Debris")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")
local UserInputService = game:GetService("UserInputService")
local Shared = ReplicatedStorage.Scripts.Shared
local Config = require(Shared.GameConfig)
local ModelTemplates = require(Shared.ModelTemplates)
local Lifecycle = require(Shared.LifecycleTool)
local BulletHitbox = require(Shared.BulletHitbox)
local Sound = require(Shared.GameSoundTool)
local HorrorTypes = require(Shared.HorrorTypes)
local HorrorRules = require(Shared.HorrorRules)
local HorrorNet = require(Shared.HorrorNet)
local SpectatorCamera = require(Shared.SpectatorCamera)
local GameScreenGuiManager = require(script.Parent.Parent.UIManager.GameScreenGuiManager)
local UIManager = require(script.Parent.Parent.UIManager)
local DayNightLightingView = require(script.Parent.DayNightLightingView)
local SummonFogView = require(script.Parent.SummonFogView)
local HorrorHudView = require(script.Parent.HorrorHudView)
local HorrorSpectatorView = require(script.Parent.HorrorSpectatorView)
local WallRitualClient = require(script.Parent.WallRitualClient)
local CorpseEggView = require(script.Parent.CorpseEggView)
local MonsterClientView = require(script.Parent.MonsterClientView)
local Audio = require(script.Parent.HorrorAudio)
local QuickCommandView = require(script.Parent.Parent.QuickCommandView)
local PlayerDamagePresentationView = require(script.Parent.PlayerDamagePresentationView)
local SettlementWindow = require(script.Parent.SettlementWindow)

local NightDirector = require(script.Parent.NightDirector)
local ClientHorrorManager = {}
ClientHorrorManager.__index = ClientHorrorManager

export type Manager = typeof(setmetatable({} :: {
	director: NightDirector.View,
	gui: ScreenGui,
	ui: GameScreenGuiManager.Manager,
	scope: Lifecycle.Lifecycle,
	lighting: DayNightLightingView.View,
	summonFog: SummonFogView.View,
	lastRitualOrigin: Vector3?,
	lastEggOrigin: Vector3?,
	hud: HorrorHudView.View,
	spectatorView: HorrorSpectatorView.View,
	spectator: SpectatorCamera.Controller,
	wallRitual: WallRitualClient.View,
	corpseEgg: CorpseEggView.View,
	monstersView: MonsterClientView.View,
	damageView: PlayerDamagePresentationView.View,
	quickCommand: QuickCommandView.View?,
	dayIndex: number,
	announcedDay: number,
	soulSearchAnnounced: boolean,
	phase: HorrorTypes.PhaseKind,
	phaseEndsAt: number,
	serverOffset: number,
	blockedReasons: { HorrorTypes.BlockReason },
	fogActive: boolean,
	audioReady: boolean,
	ambience: Audio.Loop?,
	fogAudio: Audio.Loop?,
	chaseAudio: Audio.Loop?,
	heartbeatIntensity: number,
	eggEscapePlayed: string?,
	resolvedEggId: string?,
	fogClearedByKill: boolean,
	myFogState: HorrorTypes.FogPlayerState,
	playerFogStates: { [number]: HorrorTypes.FogPlayerState },
	deadUserIds: { [number]: boolean },
	activeEgg: HorrorTypes.CorpseEggSnapshot?,
	respawnEndsAt: number?,
	talismanPendingEndsAt: number?,
	talismanStock: number,
	dead: boolean,
	canUseDebug: boolean,
	lastWarnedStage: HorrorTypes.DangerStage,
	enragedMonsters: { [string]: boolean },
	hasNightGoggles: boolean,
	activeSettlement: HorrorTypes.SettlementSnapshot?,
	victoryFinaleRoundId: number?,
	pendingVictoryOpenRoundId: number?,
	victoryFinaleBound: boolean,
	hasSnapshot: boolean,
	openingFilmCompleted: boolean,
	openingFilmFinishedBound: boolean,
	pendingRoundResetCameraUntil: number,
	onRoundReset: ((wipeState: string) -> ())?,
	onEnterSpectate: (() -> ())?,
	onDamagePopup: ((targetId: string, worldPos: Vector3, damage: number, isHeadshot: boolean, damageSource: string?, actorUserId: number) -> ())?,
}, ClientHorrorManager))

local SAFE_FOG_STATE: HorrorTypes.FogPlayerState = { dangerSeconds = 0, safeHideSeconds = 0, stage = "Safe" :: HorrorTypes.DangerStage }

local function IsRoundEndedPhase(phase: HorrorTypes.PhaseKind): boolean
	return phase == "WipeResetting" or phase == "Settling"
end

local function ResetCameraToLocalCharacter(character: Model?): ()
	local camera = workspace.CurrentCamera
	if not camera then
		return
	end
	camera.CameraType = Enum.CameraType.Custom
	camera.FieldOfView = 70
	local lp = Players.LocalPlayer
	local targetChar = character or (if lp then lp.Character else nil)
	if not targetChar or not targetChar.Parent then
		return
	end
	local hum = targetChar:FindFirstChildOfClass("Humanoid")
	local root = targetChar:FindFirstChild("HumanoidRootPart")
	if hum then
		camera.CameraSubject = hum
	end
	if root and root:IsA("BasePart") then
		local look = root.CFrame.LookVector
		local flatLook = Vector3.new(look.X, 0, look.Z)
		if flatLook.Magnitude < 0.05 then
			flatLook = Vector3.new(0, 0, -1)
		else
			flatLook = flatLook.Unit
		end
		local focus = root.Position + Vector3.new(0, 2, 0)
		local desiredPos = focus - flatLook * 12 + Vector3.new(0, 4.5, 0)
		camera.Focus = CFrame.new(focus)
		camera.CFrame = CFrame.lookAt(desiredPos, focus)
	end
end

local FlushPendingOpeningAnnouncements: (self: Manager) -> ()

local function IsOpeningBannerDeferred(self: Manager): boolean
	local lp = Players.LocalPlayer
	if not lp then
		return false
	end
	if lp:GetAttribute("CutsceneActive") == true or lp:GetAttribute("OpeningFadeActive") == true then
		return true
	end
	if not self.openingFilmCompleted and lp:GetAttribute("OpeningActive") ~= false then
		return true
	end
	return false
end

local function BindOpeningFilmFinished(self: Manager): ()
	if self.openingFilmFinishedBound then
		return
	end
	local ev = self.gui:FindFirstChild("OpeningFilmFinished")
	if ev and ev:IsA("BindableEvent") then
		self.openingFilmFinishedBound = true
		self.scope:Connect(ev.Event:Connect(function(): ()
			self.openingFilmCompleted = true
			FlushPendingOpeningAnnouncements(self)
		end))
	end
end

local function BindVictoryFinaleFinished(self: Manager): ()
	if self.victoryFinaleBound then
		return
	end
	local ev = self.gui:FindFirstChild("VictoryFinaleFinished")
	if ev and ev:IsA("BindableEvent") then
		self.victoryFinaleBound = true
		self.scope:Connect(ev.Event:Connect(function(): ()
			if self.pendingVictoryOpenRoundId
				and self.activeSettlement
				and self.activeSettlement.roundId == self.pendingVictoryOpenRoundId then
				self.pendingVictoryOpenRoundId = nil
				SettlementWindow.PushSnapshot(self.activeSettlement, self.serverOffset)
				if not UIManager.IsWindowShowing(Config.WindowId.Settlement) then
					UIManager.OpenWindow(Config.WindowId.Settlement)
				end
			end
		end))
	end
end

local function HandleSettlementState(self: Manager, snap: HorrorTypes.SettlementSnapshot): ()
	self.activeSettlement = snap
	self.talismanPendingEndsAt = nil
	self.spectator:Exit(false)
	self.spectatorView:Update(false, nil, nil)
	self.hud:SetWipeOverlay(false)
	self.hud:ClearTransientAlerts()
	self.wallRitual:SetLocked(false)
	self.ui:SetHorrorState(false, self.dead, nil)
	SettlementWindow.PushSnapshot(snap, self.serverOffset)

	if snap.outcome == "Victory"
		and self.pendingVictoryOpenRoundId == snap.roundId
		and not UIManager.IsWindowShowing(Config.WindowId.Settlement) then
		return
	end

	if snap.outcome == "Victory"
		and snap.stage == "Waiting"
		and self.victoryFinaleRoundId ~= snap.roundId
		and not UIManager.IsWindowShowing(Config.WindowId.Settlement) then
		self.victoryFinaleRoundId = snap.roundId
		BindVictoryFinaleFinished(self)
		local playEv = self.gui:FindFirstChild("PlayVictoryFinale")
		if playEv and playEv:IsA("BindableEvent") then
			self.pendingVictoryOpenRoundId = snap.roundId
			playEv:Fire()
			return
		end
	end

	self.pendingVictoryOpenRoundId = nil
	if not UIManager.IsWindowShowing(Config.WindowId.Settlement) then
		UIManager.OpenWindow(Config.WindowId.Settlement)
	end
end

local function CloseSettlementWindow(self: Manager): ()
	self.activeSettlement = nil
	self.pendingVictoryOpenRoundId = nil
	self.victoryFinaleRoundId = nil
	SettlementWindow.ClearCachedSnapshot()
	if UIManager.IsWindowShowing(Config.WindowId.Settlement) then
		UIManager.CloseWindow(Config.WindowId.Settlement)
	end
	local closeEv = self.gui:FindFirstChild("CloseVictoryFinale")
	if closeEv and closeEv:IsA("BindableEvent") then
		closeEv:Fire()
	end
end

local function ResolveEffectiveFogState(self: Manager): (HorrorTypes.FogPlayerState, boolean, string?, number?)
	if not self.dead then
		return self.myFogState, false, nil, nil
	end
	local specState = self.spectator:GetState()
	local target = specState.currentTarget
	local isActiveTarget = not IsRoundEndedPhase(self.phase)
		and specState.isSpectating
		and not specState.isDeathHold
		and target ~= nil
	if not isActiveTarget or target == nil then
		return SAFE_FOG_STATE, false, nil, nil
	end
	local fogState = self.playerFogStates[target.id] or SAFE_FOG_STATE
	return fogState, true, target.displayName, target.id
end

local function SyncAmbience(self: Manager, immediate: boolean?): ()
	local lp = Players.LocalPlayer
	local cutsceneActive = lp ~= nil and (lp:GetAttribute("CutsceneActive") == true or lp:GetAttribute("OpeningFadeActive") == true)
	local paintActive = lp ~= nil and lp:GetAttribute("PaintActive") == true
	local enabled = self.audioReady and not IsRoundEndedPhase(self.phase) and not cutsceneActive
	local ambience = if enabled and not paintActive then (if self.phase == "Day" then "DayAmbience" else "NightAmbience") else nil
	if immediate then
		self.ambience = Audio.SyncLoop(self.ambience, ambience)
	else
		self.ambience = Audio.SyncLoopFaded(self.ambience, ambience, nil, 0.18, 0.22)
	end
	self.fogAudio = Audio.SyncLoop(self.fogAudio, if enabled and self.fogActive then "FogAmbience" else nil)
	if not enabled then
		self.heartbeatIntensity = 0
		self.chaseAudio = Audio.SyncLoop(self.chaseAudio, nil)
	end
end

local function PointInBox(part: BasePart, pos: Vector3): boolean
	local lp = part.CFrame:PointToObjectSpace(pos)
	local h = part.Size * 0.5
	return math.abs(lp.X) <= h.X and math.abs(lp.Y) <= h.Y and math.abs(lp.Z) <= h.Z
end

type CachedZoneParts = {
	zonesFolder: Instance?,
	basement: { BasePart },
	stair: { BasePart },
	firstFloorDoor: { BasePart },
	basementBoundsMin: Vector3?,
	basementBoundsMax: Vector3?,
}

local cachedZones: CachedZoneParts = {
	zonesFolder = nil,
	basement = {},
	stair = {},
	firstFloorDoor = {},
	basementBoundsMin = nil,
	basementBoundsMax = nil,
}

local function ComputePartsWorldBounds(parts: { BasePart }): (Vector3?, Vector3?)
	local minX, minY, minZ = math.huge, math.huge, math.huge
	local maxX, maxY, maxZ = -math.huge, -math.huge, -math.huge
	local found = false
	for _, part in parts do
		if part.Parent then
			found = true
			local cf = part.CFrame
			local half = part.Size * 0.5
			local r = cf.RightVector
			local u = cf.UpVector
			local l = cf.LookVector
			local ex = math.abs(r.X) * half.X + math.abs(u.X) * half.Y + math.abs(l.X) * half.Z
			local ey = math.abs(r.Y) * half.X + math.abs(u.Y) * half.Y + math.abs(l.Y) * half.Z
			local ez = math.abs(r.Z) * half.X + math.abs(u.Z) * half.Y + math.abs(l.Z) * half.Z
			local pos = cf.Position
			minX = math.min(minX, pos.X - ex)
			minY = math.min(minY, pos.Y - ey)
			minZ = math.min(minZ, pos.Z - ez)
			maxX = math.max(maxX, pos.X + ex)
			maxY = math.max(maxY, pos.Y + ey)
			maxZ = math.max(maxZ, pos.Z + ez)
		end
	end
	if not found then
		return nil, nil
	end
	return Vector3.new(minX, minY, minZ), Vector3.new(maxX, maxY, maxZ)
end

local function CollectZoneParts(zones: Instance, folderName: string): { BasePart }
	local list: { BasePart } = {}
	local folder = zones:FindFirstChild(folderName)
	if not folder then
		return list
	end
	for _, child in folder:GetChildren() do
		if child:IsA("BasePart") then
			table.insert(list, child)
		end
	end
	return list
end

local function GetCachedZones(): CachedZoneParts?
	local existing = cachedZones.zonesFolder
	if existing and existing.Parent then
		return cachedZones
	end
	local district = workspace:FindFirstChild("NeonContractDistrict")
	local markers = if district then district:FindFirstChild("HorrorMarkers") else nil
	local zones = if markers then markers:FindFirstChild("Zones") else nil
	if not zones then
		return nil
	end
	cachedZones.zonesFolder = zones
	cachedZones.basement = CollectZoneParts(zones, "BasementSafeZone")
	cachedZones.stair = CollectZoneParts(zones, "StairZone")
	cachedZones.firstFloorDoor = CollectZoneParts(zones, "FirstFloorDoorZone")
	local bMin, bMax = ComputePartsWorldBounds(cachedZones.basement)
	cachedZones.basementBoundsMin = bMin
	cachedZones.basementBoundsMax = bMax
	return cachedZones
end

local function IsPointInPartList(parts: { BasePart }, pos: Vector3): boolean
	for _, p in parts do
		if p.Parent and PointInBox(p, pos) then
			return true
		end
	end
	return false
end

local function IsPositionInBasement(pos: Vector3): boolean
	local zones = GetCachedZones()
	if zones then
		if IsPointInPartList(zones.stair, pos) then
			return false
		end
		if IsPointInPartList(zones.firstFloorDoor, pos) then
			return false
		end
		if IsPointInPartList(zones.basement, pos) then
			return true
		end
	end
	return pos.Y <= 11.5
end

local function IsPositionInBasementOrStair(pos: Vector3): boolean
	local zones = GetCachedZones()
	if zones then
		if IsPointInPartList(zones.firstFloorDoor, pos) then
			return false
		end
		if IsPointInPartList(zones.basement, pos) or IsPointInPartList(zones.stair, pos) then
			return true
		end
	end
	return pos.Y <= 16.5
end

local function IsEggBarVisible(inBasementOrStair: boolean): boolean
	return inBasementOrStair or workspace:GetAttribute("NightFilmKind") == "Egg"
end

local function ResolveObservedPosition(self: Manager, isSpectatingTarget: boolean): Vector3?
	if not self.dead then
		local lp = Players.LocalPlayer
		local char = if lp then lp.Character else nil
		local root = if char then char:FindFirstChild("HumanoidRootPart") else nil
		return if root and root:IsA("BasePart") then root.Position else nil
	end
	if isSpectatingTarget then
		local specState = self.spectator:GetState()
		local target = specState.currentTarget
		if target and target.rootPart and target.rootPart.Parent then
			return target.rootPart.Position
		end
	end
	return nil
end

local function ComputeTargetHorrorTension(self: Manager, isSpectatingTarget: boolean): number
	if IsRoundEndedPhase(self.phase) or (self.dead and not isSpectatingTarget) then
		return 0
	end
	local obsPos = ResolveObservedPosition(self, isSpectatingTarget)
	if not obsPos then
		return 0
	end
	local cfg = Config.Horror.FogHunt
	local inBasement = IsPositionInBasement(obsPos)
	local monsterADist, hasBasementMonster = self.monstersView:GetTensionSources(obsPos)
	local ritualProgress = self.wallRitual:GetTensionProgress()
	local eggHatchProgress = 0
	if self.activeEgg ~= nil and self.activeEgg.state == "EggActive" then
		eggHatchProgress = math.clamp(self.activeEgg.hatchElapsed / math.max(0.1, self.activeEgg.hatchDuration), 0, 1)
	end
	local _, curved = HorrorRules.ComputeHorrorTension(
		inBasement,
		monsterADist,
		cfg.MonsterAHeartbeatStartDistance,
		cfg.MonsterAHeartbeatMaxDistance,
		ritualProgress,
		eggHatchProgress,
		hasBasementMonster,
		cfg.HeartbeatCurveExponent
	)
	return curved
end

local function UpdateHorrorHeartbeatAudio(self: Manager, dt: number, targetTension: number): ()
	local cfg = Config.Horror.FogHunt
	local targetIntensity = if self.audioReady and not IsRoundEndedPhase(self.phase)
		then math.clamp(targetTension, 0, 1)
		else 0
	self.heartbeatIntensity = HorrorRules.StepSmoothIntensity(
		self.heartbeatIntensity,
		targetIntensity,
		dt,
		cfg.HeartbeatFadeInSeconds,
		cfg.HeartbeatFadeOutSeconds
	)
	if self.audioReady and not IsRoundEndedPhase(self.phase) and self.heartbeatIntensity > 0.005 then
		self.chaseAudio = Audio.SyncLoop(self.chaseAudio, "ChaseHeartbeat")
		local speed, volume = HorrorRules.ComputeFogHeartbeatTuning(
			self.heartbeatIntensity,
			cfg.HeartbeatMinSpeed,
			cfg.HeartbeatMaxSpeed,
			cfg.HeartbeatMinVolume,
			cfg.HeartbeatMaxVolume
		)
		Audio.SetLoopTuning(self.chaseAudio, speed, volume)
	else
		self.heartbeatIntensity = 0
		self.chaseAudio = Audio.SyncLoop(self.chaseAudio, nil)
	end
end

function ClientHorrorManager.new(
	gui: ScreenGui,
	ui: GameScreenGuiManager.Manager,
	onRoundReset: ((wipeState: string) -> ())?,
	quickCommand: QuickCommandView.View?,
	onEnterSpectate: (() -> ())?
): Manager
	local scope = Lifecycle.new()
	local self: Manager = setmetatable({
		director = NightDirector.new(gui),
		gui = gui,
		ui = ui,
		scope = scope,
		lighting = DayNightLightingView.new(),
		summonFog = SummonFogView.new(),
		lastRitualOrigin = nil :: Vector3?,
		lastEggOrigin = nil :: Vector3?,
		hud = HorrorHudView.new(gui),
		spectatorView = nil :: any,
		spectator = nil :: any,
		wallRitual = WallRitualClient.new(ui),
		corpseEgg = CorpseEggView.new(),
		monstersView = MonsterClientView.new(),
		damageView = PlayerDamagePresentationView.new(gui),
		quickCommand = quickCommand,
		dayIndex = 1,
		announcedDay = 0,
		soulSearchAnnounced = false,
		phase = "Day" :: HorrorTypes.PhaseKind,
		phaseEndsAt = workspace:GetServerTimeNow() + Config.Horror.Cycle.DayDuration,
		serverOffset = 0,
		blockedReasons = {},
		fogActive = false,
		audioReady = false,
		heartbeatIntensity = 0,
		fogClearedByKill = false,
		myFogState = { dangerSeconds = 0, safeHideSeconds = 0, stage = "Safe" :: HorrorTypes.DangerStage },
		playerFogStates = {},
		deadUserIds = {},
		activeEgg = nil :: HorrorTypes.CorpseEggSnapshot?,
		respawnEndsAt = nil :: number?,
		talismanPendingEndsAt = nil :: number?,
		talismanStock = 0,
		dead = false,
		canUseDebug = false,
		lastWarnedStage = "Safe" :: HorrorTypes.DangerStage,
		enragedMonsters = {},
		hasNightGoggles = Players.LocalPlayer ~= nil and Players.LocalPlayer:GetAttribute("Perm_PERM05") == true,
		activeSettlement = nil,
		victoryFinaleRoundId = nil,
		pendingVictoryOpenRoundId = nil,
		victoryFinaleBound = false,
		hasSnapshot = false,
		openingFilmCompleted = false,
		openingFilmFinishedBound = false,
		pendingRoundResetCameraUntil = 0,
		onRoundReset = onRoundReset,
		onEnterSpectate = onEnterSpectate,
	}, ClientHorrorManager) :: Manager

	local localPlayer = Players.LocalPlayer
	if localPlayer then
		scope:Connect(localPlayer:GetAttributeChangedSignal("Perm_PERM05"):Connect(function(): ()
			self.hasNightGoggles = localPlayer:GetAttribute("Perm_PERM05") == true
		end))
		for _, attrName in { "OpeningActive", "CutsceneActive", "OpeningFadeActive" } do
			scope:Connect(localPlayer:GetAttributeChangedSignal(attrName):Connect(function(): ()
				if attrName == "CutsceneActive" and localPlayer:GetAttribute("CutsceneActive") == true then
					if self.hud:IsDawnBannerActive() then
						self.hud:CancelDawnBanner()
						if self.phase == "Day" and self.announcedDay == self.dayIndex then
							self.announcedDay = 0
						end
					end
				end
				FlushPendingOpeningAnnouncements(self)
				SyncAmbience(self)
			end))
		end
		scope:Connect(localPlayer:GetAttributeChangedSignal("PaintActive"):Connect(function(): ()
			SyncAmbience(self)
		end))
		scope:Connect(localPlayer.CharacterAdded:Connect(function(character: Model): ()
			if os.clock() > self.pendingRoundResetCameraUntil then
				return
			end
			self.pendingRoundResetCameraUntil = 0
			scope:Spawn(function(): ()
				local deadline = os.clock() + 3.0
				while os.clock() < deadline do
					if not character.Parent then
						return
					end
					local hum = character:FindFirstChildOfClass("Humanoid")
					local root = character:FindFirstChild("HumanoidRootPart")
					if hum and root and root:IsA("BasePart") then
						break
					end
					task.wait(0.05)
				end
				RunService.RenderStepped:Wait()
				RunService.RenderStepped:Wait()
				if character.Parent and Players.LocalPlayer and Players.LocalPlayer.Character == character then
					ResetCameraToLocalCharacter(character)
				end
			end)
		end))
	end

	self.monstersView:SetOnMonsterBRitualReady(function(): ()
		self.wallRitual:NotifyMonsterBReady()
	end)
	self.hud:SetTalismanCallbacks(function(): ()
		self.talismanPendingEndsAt = nil
		HorrorNet.FireRequest({ action = "ConfirmReviveTalisman" })
	end, function(): ()
		self.talismanPendingEndsAt = nil
		HorrorNet.FireRequest({ action = "DeclineReviveTalisman" })
	end)

	self.spectator = SpectatorCamera.CreateController({
		deathHoldSec = Config.Horror.Spectator.DeathHoldSeconds,
		transitionSec = Config.Horror.Spectator.TransitionSeconds,
		cameraDistanceStuds = Config.Horror.Spectator.CameraDistanceStuds,
		cameraHeightStuds = Config.Horror.Spectator.CameraHeightStuds,
		cameraClearanceStuds = Config.Horror.Spectator.CameraClearanceStuds,
		getTargets = function(): { SpectatorCamera.TargetInfo }
			local localPlayer = Players.LocalPlayer
			local list: { SpectatorCamera.TargetInfo } = {}
			for _, p in Players:GetPlayers() do
				if p ~= localPlayer and not self.deadUserIds[p.UserId] then
					local char = p.Character
					local hum = if char ~= nil then char:FindFirstChildOfClass("Humanoid") else nil
					local root = if char ~= nil then char:FindFirstChild("HumanoidRootPart") else nil
					if char ~= nil and hum ~= nil and hum.Health > 0 and root ~= nil and root:IsA("BasePart") then
						table.insert(list, {
							id = p.UserId,
							displayName = p.DisplayName,
							character = char,
							humanoid = hum,
							rootPart = root,
						})
					end
				end
			end
			return list
		end,
		canControlCamera = function(): boolean
			return not self.wallRitual.locked and not IsRoundEndedPhase(self.phase)
		end,
		onBeforeEnter = function(): ()
			self.wallRitual:SetLocked(false)
			if self.onEnterSpectate then
				self.onEnterSpectate()
			end
		end,
		onStateChanged = function(): ()
			SyncAmbience(self)
		end,
	})
	self.spectatorView = HorrorSpectatorView.new(gui, function(): ()
		self.spectator:SelectPrevious()
	end, function(): ()
		self.spectator:SelectNext()
	end)

	local conn = HorrorNet.ConnectNotify(function(notice: HorrorTypes.HorrorNotify): ()
		self:OnNotify(notice)
	end)
	if conn then
		scope:Connect(conn)
	end
	local poseConn = HorrorNet.ConnectMonsterPoses(function(poses: { HorrorTypes.MonsterPosePacket }): ()
		self.monstersView:ApplyMonsterPoses(poses)
	end)
	if poseConn then
		scope:Connect(poseConn)
	end

	scope:Connect(Players.PlayerRemoving:Connect(function(removed: Player): ()
		self.deadUserIds[removed.UserId] = nil
		self.playerFogStates[removed.UserId] = nil
		if self.dead then
			self.spectator:Refresh()
		end
	end))

	scope:Connect(UserInputService.InputBegan:Connect(function(input: InputObject, processed: boolean): ()
		local localPlayer = Players.LocalPlayer
		if localPlayer and (localPlayer:GetAttribute("OpeningActive") == true or localPlayer:GetAttribute("CutsceneActive") == true) then
			return
		end
		self.wallRitual:OnInputBegan(input, processed)
	end))
	scope:Connect(UserInputService.InputChanged:Connect(function(input: InputObject): ()
		self.wallRitual:OnInputChanged(input)
	end))
	scope:Connect(UserInputService.InputEnded:Connect(function(input: InputObject): ()
		self.wallRitual:OnInputEnded(input)
	end))

	scope:Connect(gui.ChildAdded:Connect(function(child: Instance): ()
		if child.Name == "VictoryFinaleFinished" then
			BindVictoryFinaleFinished(self)
		elseif child.Name == "OpeningFilmFinished" then
			BindOpeningFilmFinished(self)
		end
	end))
	BindVictoryFinaleFinished(self)
	BindOpeningFilmFinished(self)
	HorrorNet.FireRequest({ action = "RequestSnapshot" })

	return self
end

function ClientHorrorManager.IsActionBlocked(self: Manager): boolean
	if self.director.kind then return true end
	return self.wallRitual.locked or self.dead or IsRoundEndedPhase(self.phase)
end

function ClientHorrorManager.IsDawnBannerPendingOrActive(self: Manager): boolean
	if self.hud:IsDawnBannerActive() then
		return true
	end
	if IsOpeningBannerDeferred(self) or not self.hasSnapshot then
		return true
	end
	if self.phase == "Day" and self.announcedDay ~= self.dayIndex and self.activeSettlement == nil and not IsRoundEndedPhase(self.phase) then
		return true
	end
	return false
end

function ClientHorrorManager.SetDamagePopupCallback(
	self: Manager,
	callback: ((targetId: string, worldPos: Vector3, damage: number, isHeadshot: boolean, damageSource: string?, actorUserId: number) -> ())?
): ()
	self.onDamagePopup = callback
end

function ClientHorrorManager.GetCombatTargets(self: Manager): { BulletHitbox.TargetCandidate }
	local raw = self.monstersView:GetCombatTargets(self.activeEgg)
	local out: { BulletHitbox.TargetCandidate } = {}
	for _, entry in raw do
		table.insert(out, {
			id = entry.id,
			position = entry.position,
			radius = entry.radius,
			halfHeight = entry.halfHeight,
			headPosition = entry.headPosition,
			headRadius = entry.headRadius,
			headMinY = entry.headMinY,
			headPart = entry.headPart,
			model = entry.model,
			allowHeadshot = entry.allowHeadshot,
		})
	end
	return out
end

function ClientHorrorManager.GetTargetPosition(self: Manager, id: string): Vector3?
	for _, entry in self.monstersView:GetCombatTargets(self.activeEgg) do
		if entry.id == id then
			return entry.position
		end
	end
	return nil
end

function ClientHorrorManager.GetTargetModel(self: Manager, id: string): Model?
	for _, entry in self.monstersView:GetCombatTargets(self.activeEgg) do
		if entry.id == id then
			return entry.model
		end
	end
	return nil
end

local function ResetClientHorrorState(self: Manager): ()
	table.clear(self.blockedReasons)
	self.fogActive = false
	self.audioReady = false
	self.heartbeatIntensity = 0
	self.eggEscapePlayed = nil
	self.resolvedEggId = nil
	self.fogClearedByKill = false
	self.myFogState = { dangerSeconds = 0, safeHideSeconds = 0, stage = "Safe" :: HorrorTypes.DangerStage }
	table.clear(self.playerFogStates)
	table.clear(self.deadUserIds)
	self.lastWarnedStage = "Safe" :: HorrorTypes.DangerStage
	self.activeEgg = nil
	self.lastRitualOrigin = nil
	self.lastEggOrigin = nil
	table.clear(self.enragedMonsters)
	self.dead = false
	self.soulSearchAnnounced = false
	self.respawnEndsAt = nil
	self.talismanPendingEndsAt = nil
	self.talismanStock = 0
	self.spectator:Exit(false)
	self.spectatorView:Update(false, nil, nil)
	SyncAmbience(self)
	Sound.PlayBGM(false)
	self.wallRitual:ResetForRound()
	self.corpseEgg:ResetForRound()
	self.monstersView:ResetForRound()
	self.damageView:Reset()
	self.hud:ClearTransientAlerts()
	self.summonFog:Reset()
	self.lighting:SetSummonFogOverlay(nil)
	self.lighting:SetState("Day", false, nil, true)
	Sound.StopAllEffects()
end

local function TryAnnounceSoulSearch(self: Manager, waitForDawnBanner: boolean): ()
	if self.soulSearchAnnounced or not HorrorRules.IsSoulSearchActive(self.dayIndex) or IsRoundEndedPhase(self.phase) then
		return
	end
	self.soulSearchAnnounced = true
	local gold = Color3.fromRGB(255, 220, 120)
	local function showAlert(): ()
		if not self.scope.alive or not self.soulSearchAnnounced or IsRoundEndedPhase(self.phase) or not HorrorRules.IsSoulSearchActive(self.dayIndex) then
			return
		end
		self.hud:ShowAlert("HorrorSoulSearchOpen", gold, 5.0)
	end
	if waitForDawnBanner then
		self.scope:Delay(4.2, showAlert)
	else
		showAlert()
	end
end

local function AnnounceDay(self: Manager): ()
	if IsOpeningBannerDeferred(self) then return end
	if self.phase ~= "Day" or self.announcedDay == self.dayIndex then return end
	self.announcedDay = self.dayIndex
	local sound = Audio.Cue("DayStart", Config.Horror.Sounds.DayStart)
	local gold = Color3.fromRGB(255, 215, 110)
	if self.dayIndex <= HorrorRules.SurvivalDays then
		self.hud:ShowDawnSurvivalBanner(self.dayIndex, false, 4, sound)
		TryAnnounceSoulSearch(self, true)
	elseif self.dayIndex == HorrorRules.SurvivalDays + 1 then
		self.hud:ShowDawnSurvivalBanner(HorrorRules.SurvivalDays, true, 6, sound)
	else
		self.hud:ShowAlert("HorrorDawnArrive", gold, 4, sound)
	end
end

FlushPendingOpeningAnnouncements = function(self: Manager): ()
	if IsOpeningBannerDeferred(self) or self.activeSettlement ~= nil or IsRoundEndedPhase(self.phase) then
		return
	end
	if not self.hasSnapshot then
		HorrorNet.FireRequest({ action = "RequestSnapshot" })
		return
	end
	if self.phase == "Day" then
		AnnounceDay(self)
	else
		TryAnnounceSoulSearch(self, false)
	end
end

function ClientHorrorManager.OnNotify(self: Manager, notice: HorrorTypes.HorrorNotify): ()
	local kind = notice.kind
	if kind == "HorrorSnapshot" and notice.snapshot then
		self.hasSnapshot = true
		local snap = notice.snapshot
		self.serverOffset = snap.serverNow - workspace:GetServerTimeNow()
		self.dayIndex = snap.dayIndex
		self.phase = snap.phase
		self.phaseEndsAt = snap.phaseEndsAt
		self.blockedReasons = snap.blockedReasons
		self.fogActive = snap.fogActive
		self.fogClearedByKill = snap.fogClearedByKill
		self.myFogState = snap.myFogState
		table.clear(self.playerFogStates)
		if snap.playerFogStates then
			for uid, st in snap.playerFogStates do
				self.playerFogStates[uid] = st
			end
		end
		table.clear(self.deadUserIds)
		if snap.deadUserIds then
			for _, uid in snap.deadUserIds do
				self.deadUserIds[uid] = true
			end
		end
		self.lastWarnedStage = snap.myFogState.stage
		self.respawnEndsAt = snap.respawnEndsAt
		local localUserId = if Players.LocalPlayer then Players.LocalPlayer.UserId else 0
		self.dead = (self.deadUserIds[localUserId] == true)
		self.canUseDebug = snap.canUseDebug

		self.audioReady = true
		Sound.PlayBGM(snap.phase ~= "Day")
		self.lighting:SetState(snap.phase, snap.fogActive, snap.phaseEndsAt, true)
		self.wallRitual:ApplySnapshot(snap.activeRitual)
		self.lastRitualOrigin = if snap.activeRitual then self.wallRitual:GetSoundPosition() else nil
		self.activeEgg = snap.activeEgg
		self.lastEggOrigin = if snap.activeEgg and snap.activeEgg.state == "EggActive" then snap.activeEgg.position else nil
		self.corpseEgg:ApplyState(snap.activeEgg)
		self.monstersView:ApplyMonstersList(snap.monsters)
		self.monstersView:SyncEggBar(snap.activeEgg, IsEggBarVisible(self:IsObserverInBasementOrStair()))
		if self.quickCommand then
			self.quickCommand:SetEnabled(self.gui, snap.canUseDebug)
			self.quickCommand:UpdateHorrorMonitor(snap.debugPlayers, snap.soloNoWipe)
		end
		self.ui:SetHorrorState(self.wallRitual.locked, self.dead, nil)
		self.spectator:Exit(false)
		if snap.settlement then
			HandleSettlementState(self, snap.settlement)
		else
			CloseSettlementWindow(self)
			AnnounceDay(self)
			if not IsOpeningBannerDeferred(self) then
				TryAnnounceSoulSearch(self, false)
			end
		end
	elseif kind == "DayNightState" then
		self.hasSnapshot = true
		local prevPhase = self.phase
		self.audioReady = not IsRoundEndedPhase(self.phase)
		if notice.serverNow then
			self.serverOffset = notice.serverNow - workspace:GetServerTimeNow()
		end
		if notice.dayIndex then
			self.dayIndex = notice.dayIndex
		end
		if notice.phase then
			self.phase = notice.phase
		end
		if notice.phaseEndsAt then
			self.phaseEndsAt = notice.phaseEndsAt
		end
		if notice.blockedReasons then
			self.blockedReasons = notice.blockedReasons
		end
		local snapClock = notice.reason == "DebugDay"
			or notice.reason == "DebugNight"
			or notice.reason == "DebugTime"
			or notice.reason == "RoundReset"
		if self.phase == "Day" or IsRoundEndedPhase(self.phase) then
			self.lastRitualOrigin = nil
			self.lastEggOrigin = nil
		end
		self.lighting:SetState(self.phase, self.fogActive, self.phaseEndsAt, snapClock)
		if IsRoundEndedPhase(self.phase) then
			Sound.PlayBGM(true)
			self.audioReady = false
			self.spectator:Exit(false)
		elseif self.phase ~= prevPhase then
			self.audioReady = true
			Sound.PlayBGM(self.phase ~= "Day")
		end
		if prevPhase ~= "Night" and self.phase == "Night" then
			self.hud:ShowAlert("HorrorNightBegin", Color3.fromRGB(115, 165, 255), 4.0, Audio.Cue("NightStart", Config.Horror.Sounds.NightStart))
			TryAnnounceSoulSearch(self, false)
		elseif self.phase == "Day" then
			AnnounceDay(self)
		elseif not IsOpeningBannerDeferred(self) then
			TryAnnounceSoulSearch(self, false)
		end
	elseif kind == "FogDangerUpdate" then
		local wasCleared = self.fogClearedByKill
		if notice.fogActive ~= nil then
			self.fogActive = notice.fogActive
		end
		if notice.fogClearedByKill ~= nil then
			self.fogClearedByKill = notice.fogClearedByKill
		end
		local localUserId = if Players.LocalPlayer then Players.LocalPlayer.UserId else 0
		local targetFogUid = notice.fogUserId or localUserId
		local updatedState: HorrorTypes.FogPlayerState = {
			dangerSeconds = notice.dangerSeconds or 0,
			safeHideSeconds = notice.safeHideSeconds or 0,
			stage = notice.stage or "Safe",
		}
		if notice.fogUserId == nil and self.fogActive == false then
			table.clear(self.playerFogStates)
		else
			self.playerFogStates[targetFogUid] = updatedState
		end
		local isLocalUpdate = targetFogUid == localUserId
		local wasHiding = self.myFogState.safeHideSeconds > 0
		if isLocalUpdate then
			self.myFogState = updatedState
		end
		self.lighting:SetState(self.phase, self.fogActive, self.phaseEndsAt, false)
		if self.fogClearedByKill and not wasCleared then
			self.hud:ShowAlert("HorrorFogCleared", Color3.fromRGB(110, 240, 175), 4.0, Audio.Cue("FogCleared", Config.Horror.Sounds.DayStart))
		elseif isLocalUpdate then
			local resumedChase = wasHiding and updatedState.safeHideSeconds == 0 and updatedState.stage == "Chase"
			if updatedState.stage ~= self.lastWarnedStage or resumedChase then
				self.lastWarnedStage = self.myFogState.stage
				if self.myFogState.stage == "Warn" then
					self.hud:ShowAlert("HorrorFogWarn", Color3.fromRGB(255, 195, 85), 3.0, Audio.Cue("FogWarn", Config.Horror.Sounds.WarnCue))
				elseif self.myFogState.stage == "Approach" then
					self.hud:ShowAlert("HorrorFogApproach", Color3.fromRGB(255, 125, 75), 3.5, Audio.Cue("FogApproach", Config.Horror.Sounds.WarnCue))
				elseif self.myFogState.stage == "Chase" then
					self.hud:ShowAlert("HorrorFogChase", Color3.fromRGB(255, 65, 85), 4.0, Audio.Cue("FogChase", Config.Horror.Sounds.WarnCue))
				end
			end
			if notice.visionAlert == true and self.myFogState.stage ~= "Chase" then
				self.hud:ShowAlert("HorrorFogSpotted", Color3.fromRGB(255, 85, 85), 3.0, Audio.Cue("FogSpotted", Config.Horror.Sounds.WarnCue))
			end
		end
	elseif kind == "WallRitualState" then
		local prevRitual = self.wallRitual.ritualId
		local oldPosition = self.wallRitual:GetSoundPosition()
		self.wallRitual:ApplyState(notice)
		if notice.reason == "Reset" or notice.ritualState == "Cleared" then
			self.lastRitualOrigin = nil
		elseif notice.ritualState == "Active" then
			self.lastRitualOrigin = self.wallRitual:GetSoundPosition() or self.lastRitualOrigin
		elseif notice.ritualState == "Summoned" then
			self.lastRitualOrigin = oldPosition or self.wallRitual:GetSoundPosition() or self.lastRitualOrigin
		end
		if notice.reason ~= "Reset" then
			if notice.ritualState == "Active" and prevRitual ~= notice.ritualId then
				Audio.Play("RitualAppear", nil, Config.Horror.Sounds.RitualAppear)
			elseif notice.ritualState == "Cleared" and prevRitual ~= nil then
				self.hud:ShowAlert("HorrorWallCleared", Color3.fromRGB(115, 245, 175), 3.5)
				Audio.Play("RitualComplete", oldPosition, Config.Horror.Sounds.RitualComplete)
			elseif notice.ritualState == "Summoned" and prevRitual ~= nil then
				self.hud:ShowAlert("HorrorWallSummon", Color3.fromRGB(255, 55, 85), 4.5)
			end
		end
	elseif kind == "WallRitualDelta" then
		self.wallRitual:ApplyDelta(notice)
	elseif kind == "WallRitualBrush" then
		self.wallRitual:ApplyRemoteBrush(notice)
	elseif kind == "WallRitualLock" then
		self.wallRitual:SetLocked(notice.locked == true)
	elseif kind == "CorpseEggState" then
		local prevState: string? = if self.activeEgg then self.activeEgg.state else nil
		local prevMutPhase: string? = if self.activeEgg then self.activeEgg.mutatingPhase else nil
		local prevWarn = if self.activeEgg then self.activeEgg.warning else false
		local snap: HorrorTypes.CorpseEggSnapshot = {
			eggId = notice.eggId or "",
			state = (notice.eggState or "Broken") :: any,
			sourceItemId = notice.sourceItemId or "",
			position = notice.position or Vector3.zero,
			hp = notice.hp or 0,
			maxHp = notice.maxHp or 0,
			hatchElapsed = notice.hatchElapsed or 0,
			hatchDuration = notice.hatchDuration or Config.Horror.CorpseEgg.HatchDuration,
			warning = notice.warning == true,
			mutatingPhase = notice.mutatingPhase,
			mutatingProgress = notice.mutatingProgress,
			cocoonDuration = notice.cocoonDuration,
		}
		if self.resolvedEggId == snap.eggId then return end
		if snap.state == "Broken" or snap.state == "Hatched" then
			self.resolvedEggId = snap.eggId
			self.activeEgg = nil
			local silentReset = notice.reason == "Reset"
			if snap.state == "Broken" or silentReset then
				self.lastEggOrigin = nil
			elseif snap.position ~= Vector3.zero then
				self.lastEggOrigin = snap.position
			end
			self.corpseEgg:ApplyState(snap, silentReset)
			self.monstersView:SyncEggBar(nil)
			if not silentReset then
				if snap.state == "Broken" then
					self.hud:ShowAlert("HorrorEggBroken", Color3.fromRGB(120, 245, 175), 3.5)
					Audio.Play("EggBreak", snap.position, Config.Horror.Sounds.EggBreak)
				else
					self.hud:ShowAlert("HorrorEggHatched", Color3.fromRGB(255, 55, 95), 4.5)
					Audio.Play("EggHatch", snap.position, Config.Horror.Sounds.EggHatch)
				end
			end
		else
			self.activeEgg = snap
			if snap.state == "EggActive" then
				self.lastEggOrigin = snap.position
			end
			self.corpseEgg:ApplyState(snap)
			self.monstersView:SyncEggBar(snap, IsEggBarVisible(self:IsObserverInBasementOrStair()))
			local isMutating = snap.state == "Mutating"
			if notice.escapeStarted and self.eggEscapePlayed ~= snap.eggId then
				self.eggEscapePlayed = snap.eggId
				Audio.Play("EggEscape", snap.position)
			end
			local isEggActive = snap.state == "EggActive"
			local wasMutating = prevState == "Mutating"
			local wasEggActive = prevState == "EggActive"
			if isMutating and not wasMutating then
				self.hud:ShowAlert("HorrorEggMutating", Color3.fromRGB(205, 95, 255), 4.0)
				Audio.Play("EggMutate", snap.position, Config.Horror.Sounds.EggMutate)
			elseif isMutating and snap.mutatingPhase == "Cocooning" and prevMutPhase ~= "Cocooning" then
				Audio.Play("EggMutate", snap.position, Config.Horror.Sounds.EggMutate)
			elseif isEggActive and not wasEggActive then
				Audio.Play("EggSpawn", snap.position, Config.Horror.Sounds.EggSpawn)
				self.corpseEgg:OnEggSpawned(snap.position)
			elseif snap.warning and not prevWarn then
				local rem = math.max(1, math.ceil(snap.hatchDuration - snap.hatchElapsed))
				self.hud:ShowAlert("HorrorEggDanger", Color3.fromRGB(255, 65, 85), 4.0, nil, tostring(rem))
				Audio.Play("EggWarn", snap.position, Config.Horror.Sounds.EggWarn)
			end
		end
	elseif kind == "MonsterState" and notice.monsterId and notice.monsterKind then
		local despawned = notice.monsterState == "Despawned"
		if despawned then
			self.enragedMonsters[notice.monsterId] = nil
		elseif notice.monsterKind == "MonsterA" and notice.enraged == true and not self.enragedMonsters[notice.monsterId] then
			self.enragedMonsters[notice.monsterId] = true
			self.hud:ShowAlert("HorrorMonsterAEnraged", Color3.fromRGB(255, 45, 75), 3.5)
		end
		self.monstersView:ApplyMonsterState({
			monsterId = notice.monsterId,
			kind = notice.monsterKind,
			modelName = notice.modelName,
			state = notice.monsterState or "Patrol",
			summonRitual = notice.summonRitual,
			hp = notice.hp or 0,
			maxHp = notice.maxHp or 1,
			cframe = notice.cframe or CFrame.identity,
			targetUserId = notice.targetUserId,
			enraged = notice.enraged,
			attackSeq = notice.attackSeq,
			attackPhase = notice.attackPhase,
			attackAnimSpeed = notice.attackAnimSpeed,
			attackStartedAt = notice.attackStartedAt,
			attackWindupEndsAt = notice.attackWindupEndsAt,
		}, despawned, notice.reason, notice.attackSequence)
	elseif kind == "MonsterPlayerHit" then
		self.monstersView:PlayHitPlayerSound(notice.monsterId, notice.monsterKind, notice.hitPos)
		local lethal = notice.lethal == true
		self.damageView:OnMonsterPlayerHit(notice.targetUserId, lethal, notice.hitPos)
		local localPlayer = Players.LocalPlayer
		if localPlayer and notice.targetUserId == localPlayer.UserId then
			if not lethal then
				local char = localPlayer.Character
				local root = if char then char:FindFirstChild("HumanoidRootPart") else nil
				if root and root:IsA("BasePart") then
					local dir = notice.knockbackDir
					local flat = if dir then Vector3.new(dir.X, 0, dir.Z) else Vector3.zero
					local unitDir = if flat.Magnitude > 0.001 then flat.Unit else -root.CFrame.LookVector
					local curVel = root.AssemblyLinearVelocity
					local nextHoriz = Vector3.new(curVel.X, 0, curVel.Z) + unitDir * 18
					if nextHoriz.Magnitude > 26 then
						nextHoriz = nextHoriz.Unit * 26
					end
					root.AssemblyLinearVelocity = Vector3.new(nextHoriz.X, math.max(curVel.Y, 4), nextHoriz.Z)
				end
			end
		end
	elseif kind == "EggPushback" then
		self.corpseEgg:OnPlayerPushback(notice.knockbackDir, notice.position, notice.pushSpeed)
	elseif kind == "HorrorHit" and notice.targetId then
		self.monstersView:OnHorrorHit(notice.targetId, notice.hp or 0, notice.maxHp or 1, notice.hitPos, notice.killed == true)
		if string.sub(notice.targetId, 1, 10) == "Horror:Egg" and not notice.killed then
			self.corpseEgg:OnEggHit(notice.hp or 0, notice.maxHp or 1, notice.hitPos, notice.attackerPos)
		end
		if self.onDamagePopup and notice.damage and notice.damage > 0 then
			local popupPos = notice.hitPos or self:GetTargetPosition(notice.targetId)
			if popupPos then
				self.onDamagePopup(
					notice.targetId,
					popupPos,
					notice.damage,
					notice.isHeadshot == true,
					notice.damageSource,
					notice.actorUserId or 0
				)
			end
		end
	elseif kind == "TalismanPrompt" then
		self.talismanPendingEndsAt = notice.talismanPendingEndsAt
		self.talismanStock = notice.talismanStock or 0
	elseif kind == "TalismanRevived" then
		local localUserId = if Players.LocalPlayer then Players.LocalPlayer.UserId else 0
		if notice.userId == localUserId then
			self.talismanPendingEndsAt = nil
		end
		if notice.position then
			local tpl = ModelTemplates.FindEffectInstance("ReviveTalismanShatterVfx")
			if tpl then
				local clone = tpl:Clone()
				if clone:IsA("BasePart") then
					clone.CFrame = CFrame.new(notice.position)
				elseif clone:IsA("Model") then
					clone:PivotTo(CFrame.new(notice.position))
				end
				clone.Parent = workspace
				for _, desc in clone:GetDescendants() do
					if desc:IsA("ParticleEmitter") then
						local rawCount = desc:GetAttribute("EmitCount")
						desc:Emit(if typeof(rawCount) == "number" then rawCount else 24)
					end
				end
				Debris:AddItem(clone, 1.8)
			end
		end
	elseif kind == "PlayerRespawnState" then
		if notice.userId ~= nil then
			if notice.dead == true then
				self.deadUserIds[notice.userId] = true
			else
				self.deadUserIds[notice.userId] = nil
			end
		end
		local localUserId = if Players.LocalPlayer then Players.LocalPlayer.UserId else 0
		if notice.userId == localUserId then
			self.dead = notice.dead == true
			self.respawnEndsAt = if self.dead then notice.respawnEndsAt else nil
			if not self.dead or self.respawnEndsAt ~= nil then
				self.talismanPendingEndsAt = nil
			end
			if self.dead then
				self.wallRitual:SetLocked(false)
			end
			self.ui:SetHorrorState(self.wallRitual.locked, self.dead, nil)
			if not self.dead then
				self.spectator:Exit(not IsRoundEndedPhase(self.phase))
			end
		end
	elseif kind == "SettlementState" and notice.settlement then
		if notice.serverNow then
			self.serverOffset = notice.serverNow - workspace:GetServerTimeNow()
		elseif notice.settlement.serverNow then
			self.serverOffset = notice.settlement.serverNow - workspace:GetServerTimeNow()
		end
		HandleSettlementState(self, notice.settlement)
	elseif kind == "SettlementResetReady" then
		self.pendingRoundResetCameraUntil = os.clock() + 3.0
		CloseSettlementWindow(self)
		ResetCameraToLocalCharacter(nil)
	elseif kind == "SettlementResetFailed" then
		if notice.settlement then
			self.activeSettlement = notice.settlement
			self.serverOffset = notice.settlement.serverNow - workspace:GetServerTimeNow()
		end
		SettlementWindow.ShowResetFailed(notice.settlement, self.serverOffset)
	elseif kind == "RoundReset" then
		if notice.wipeState == "WipeBanner" then
			self.announcedDay = 0
			ResetClientHorrorState(self)
			self.hud:SetWipeOverlay(true)
			self.ui:SetHorrorState(false, true, nil)
			if self.onRoundReset then
				self.onRoundReset("WipeBanner")
			end
		elseif notice.wipeState == "Complete" then
			self.announcedDay = 0
			self.pendingRoundResetCameraUntil = os.clock() + 3.0
			CloseSettlementWindow(self)
			ResetClientHorrorState(self)
			ResetCameraToLocalCharacter(nil)
			self.hud:SetWipeOverlay(false)
			self.ui:SetHorrorState(false, false, nil)
			if self.onRoundReset then
				self.onRoundReset("Complete")
			end
		end
	elseif kind == "DebugMonitor" or kind == "DebugState" then
		if self.quickCommand then
			self.quickCommand:UpdateHorrorMonitor(notice.debugPlayers, notice.soloNoWipe)
			if notice.showHitbox ~= nil then
				self.quickCommand:SetToggleStates(nil, notice.showHitbox == true)
			end
		end
		if notice.showHitbox ~= nil then
			self.monstersView:SetDebugHitboxEnabled(notice.showHitbox == true)
		end
	elseif kind == "DebugNotice" and notice.debugMessage then
		if self.quickCommand then
			self.quickCommand:ShowFeedback(notice.debugMessage, true)
		end
	end
	SyncAmbience(self)
end

local function BuildBasementEventsHudState(self: Manager): { HorrorTypes.BasementEventHudState }
	local events: { HorrorTypes.BasementEventHudState } = {}
	if IsRoundEndedPhase(self.phase) then
		return events
	end

	-- 轨道 1：法阵与召唤出的 MonsterB
	local bHp, bMaxHp = self.monstersView:GetAliveMonsterHp("MonsterB")
	if bHp ~= nil and bMaxHp ~= nil then
		local ratio = math.clamp(bHp / math.max(1, bMaxHp), 0, 1)
		local pct = math.clamp(math.round(ratio * 100), 0, 100)
		table.insert(events, {
			kind = "MonsterB",
			ratio = ratio,
			valueText = tostring(pct) .. "%",
			urgent = true,
		})
	else
		local ritualOutcome = self.wallRitual.outcome
		if self.wallRitual.ritualId ~= nil
			and ritualOutcome ~= "Cleared"
			and ritualOutcome ~= "Summoned"
			and not self.wallRitual.locked
		then
			local ratio = math.clamp(self.wallRitual:GetTensionProgress(), 0, 1)
			local pct = math.clamp(math.round(ratio * 100), 0, 100)
			table.insert(events, {
				kind = "WallRitual",
				ratio = ratio,
				valueText = tostring(pct) .. "%",
				urgent = ratio >= 0.75,
			})
		end
	end

	-- 轨道 2：尸体变异、怪物蛋与孵化出的 MonsterC
	local cHp, cMaxHp = self.monstersView:GetAliveMonsterHp("MonsterC")
	if cHp ~= nil and cMaxHp ~= nil then
		local ratio = math.clamp(cHp / math.max(1, cMaxHp), 0, 1)
		local pct = math.clamp(math.round(ratio * 100), 0, 100)
		table.insert(events, {
			kind = "MonsterC",
			ratio = ratio,
			valueText = tostring(pct) .. "%",
			urgent = true,
		})
	else
		local egg = self.activeEgg
		if egg then
			if egg.state == "EggActive" then
				local dur = math.max(0.1, egg.hatchDuration)
				local ratio = math.clamp(egg.hatchElapsed / dur, 0, 1)
				local remSec = math.max(0, math.ceil(dur - egg.hatchElapsed))
				table.insert(events, {
					kind = "MonsterEgg",
					ratio = ratio,
					valueText = tostring(remSec) .. "s",
					urgent = egg.warning or ratio >= 0.75,
				})
			elseif egg.state == "Mutating" then
				if egg.mutatingPhase == "Cocooning" then
					local ratio = math.clamp(egg.mutatingProgress or 0, 0, 1)
					local pct = math.clamp(math.round(ratio * 100), 0, 100)
					table.insert(events, {
						kind = "MutatingCorpse",
						ratio = ratio,
						valueText = tostring(pct) .. "%",
						urgent = ratio >= 0.75,
						mutatingPhase = egg.mutatingPhase,
					})
				else
					table.insert(events, {
						kind = "MutatingCorpse",
						ratio = 1,
						urgent = true,
						mutatingPhase = egg.mutatingPhase,
					})
				end
			end
		end
	end

	-- 轨道兜底：无任何地下怪物事件时，夜间怪物 A 活跃期间全楼层常驻提醒
	if #events == 0 and self.fogActive and not self.fogClearedByKill and (self.phase == "Night" or self.phase == "DawnBlocked") then
		table.insert(events, {
			kind = "MonsterA",
			ratio = 1,
			urgent = false,
		})
	end

	return events
end

function ClientHorrorManager.Update(self: Manager, dt: number): ()
	local serverNow = workspace:GetServerTimeNow() + self.serverOffset
	local talismanVisible = self.hud:UpdateTalismanModal(self.talismanPendingEndsAt, self.talismanStock, serverNow, self.phase, dt)
	local displayFogState, isSpectatingTarget, targetName = ResolveEffectiveFogState(self)
	local targetTension = ComputeTargetHorrorTension(self, isSpectatingTarget)
	UpdateHorrorHeartbeatAudio(self, dt, targetTension)

	local ritualOutcome = self.wallRitual.outcome
	local ritualActive = ritualOutcome == "Summoned"
		or (self.wallRitual.ritualId ~= nil and ritualOutcome ~= "Cleared")
	local monsterBPos = self.monstersView:GetAliveMonsterAnchor("MonsterB")
	local eggActive = self.activeEgg ~= nil and self.activeEgg.state == "EggActive"
	local monsterCPos = self.monstersView:GetAliveMonsterAnchor("MonsterC")

	if not ritualActive and monsterBPos == nil then
		self.lastRitualOrigin = nil
	end
	if not eggActive and monsterCPos == nil then
		self.lastEggOrigin = nil
	end

	local fogTheme: SummonFogView.ThemeKind? = nil
	local fogOrigin: Vector3? = nil
	local fogTargetProgress = 0
	if not IsRoundEndedPhase(self.phase) then
		if ritualActive then
			fogTheme = "Ritual"
			fogOrigin = self.wallRitual:GetSoundPosition() or self.lastRitualOrigin
			if fogOrigin then
				self.lastRitualOrigin = fogOrigin
			end
			fogTargetProgress = if self.wallRitual.outcome == "Summoned" then 1 else self.wallRitual:GetTensionProgress()
		elseif monsterBPos ~= nil then
			fogTheme = "Ritual"
			if self.lastRitualOrigin == nil then
				self.lastRitualOrigin = monsterBPos
			end
			fogOrigin = self.lastRitualOrigin
			fogTargetProgress = 1
		elseif eggActive and self.activeEgg ~= nil then
			fogTheme = "Egg"
			fogOrigin = self.activeEgg.position
			self.lastEggOrigin = fogOrigin
			fogTargetProgress = math.clamp(self.activeEgg.hatchElapsed / math.max(0.1, self.activeEgg.hatchDuration), 0, 1)
		elseif monsterCPos ~= nil then
			fogTheme = "Egg"
			if self.lastEggOrigin == nil then
				self.lastEggOrigin = monsterCPos
			end
			fogOrigin = self.lastEggOrigin
			fogTargetProgress = 1
		end
	end

	local obsPos = ResolveObservedPosition(self, isSpectatingTarget)
	local inBasementOrStair = if obsPos then IsPositionInBasementOrStair(obsPos) else false
	local eggBarVisible = IsEggBarVisible(inBasementOrStair)
	self.monstersView:SetEggBarVisible(eggBarVisible)
	local zones = GetCachedZones()
	local summonFogOverlay = self.summonFog:Update(dt, {
		theme = fogTheme,
		origin = fogOrigin,
		targetProgress = fogTargetProgress,
		lockedErase = self.wallRitual.locked,
		hasNightGoggles = self.hasNightGoggles,
		inBasementOrStair = inBasementOrStair,
		observerPos = obsPos,
		basementBoundsMin = if zones then zones.basementBoundsMin else nil,
		basementBoundsMax = if zones then zones.basementBoundsMax else nil,
	})
	self.lighting:SetSummonFogOverlay(summonFogOverlay)
	self.lighting:Update(dt, serverNow)
	if self.activeEgg and self.activeEgg.state == "EggActive" then
		self.activeEgg.hatchElapsed = math.min(self.activeEgg.hatchDuration, self.activeEgg.hatchElapsed + (if workspace:GetAttribute("NightFilmKind") == "Egg" then 0 else dt))
		self.monstersView:SyncEggBar(self.activeEgg, eggBarVisible)
	end
	local basementEvents = BuildBasementEventsHudState(self)
	local isFirstFloor = obsPos ~= nil and not inBasementOrStair
	local rawPop = workspace:GetAttribute("CityPopulation")
	local rawPopMax = workspace:GetAttribute("CityPopulationMax")
	local defaultPopMax = math.max(1, math.floor(Config.Npc.Street.CityPopulationMax or 10000))
	local cityPop = if typeof(rawPop) == "number" then rawPop else defaultPopMax
	local cityPopMax = if typeof(rawPopMax) == "number" then rawPopMax else defaultPopMax
	self.hud:Update(
		dt,
		serverNow,
		self.dayIndex,
		self.phase,
		self.phaseEndsAt,
		self.blockedReasons,
		displayFogState,
		self.fogActive,
		self.respawnEndsAt,
		isSpectatingTarget or talismanVisible,
		self.wallRitual:GetLockedPressure(),
		targetTension,
		basementEvents,
		isFirstFloor,
		cityPop,
		cityPopMax
	)
	self.spectatorView:Update(false, nil, nil)
	self.wallRitual:Update(dt)
	self.corpseEgg:Update(dt)
	self.monstersView:Update(dt)
	self.damageView:Update(dt)
	local inside = inBasementOrStair or (obsPos ~= nil and zones ~= nil and IsPointInPartList(zones.firstFloorDoor, obsPos))
	self.director:Update(obsPos, inside, obsPos ~= nil and IsPositionInBasement(obsPos), self.dead,
		self.fogActive and not self.fogClearedByKill, self.wallRitual,
		self.activeEgg, self.corpseEgg, self.monstersView, monsterBPos or monsterCPos, IsRoundEndedPhase(self.phase))

	local rem = if self.phase == "DawnBlocked" or IsRoundEndedPhase(self.phase)
		then 0
		else math.max(0, self.phaseEndsAt - serverNow)
	if self.quickCommand then
		self.quickCommand:RefreshHorrorStatus(self.dayIndex, self.phase, rem, self.blockedReasons, #self:GetCombatTargets())
	end
end

function ClientHorrorManager.IsObserverInBasementOrStair(self: Manager): boolean
	local _, isSpectatingTarget = ResolveEffectiveFogState(self)
	local obsPos = ResolveObservedPosition(self, isSpectatingTarget)
	if not obsPos then
		return false
	end
	return IsPositionInBasementOrStair(obsPos)
end

function ClientHorrorManager.Destroy(self: Manager): ()
	self.director:Destroy()
	self.audioReady = false
	CloseSettlementWindow(self)
	self.spectator:Destroy()
	self.spectatorView:Destroy()
	SyncAmbience(self, true)
	Audio.StopAllFading()
	Sound.StopBGM()
	self.scope:Destroy()
	self.summonFog:Destroy()
	self.lighting:Destroy()
	self.hud:Destroy()
	self.wallRitual:Destroy()
	self.corpseEgg:Destroy()
	self.monstersView:Destroy()
	self.damageView:Destroy()
end

return ClientHorrorManager
