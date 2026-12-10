-- 客户端恐怖事件总控：维护全量恐怖状态快照、驱动昼夜光照/HUD/法阵/蛋/怪物视图，并向武器系统提供可击杀目标
--!strict
local Players = game:GetService("Players")
local Debris = game:GetService("Debris")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local UserInputService = game:GetService("UserInputService")
local Shared = ReplicatedStorage.Scripts.Shared
local Config = require(Shared.GameConfig)
local ModelTemplates = require(Shared.ModelTemplates)
local Lifecycle = require(Shared.LifecycleTool)
local BulletHitbox = require(Shared.BulletHitbox)
local Sound = require(Shared.GameSoundTool)
local HorrorTypes = require(Shared.HorrorTypes)
local HorrorNet = require(Shared.HorrorNet)
local SpectatorCamera = require(Shared.SpectatorCamera)
local GameScreenGuiManager = require(script.Parent.Parent.UIManager.GameScreenGuiManager)
local DayNightLightingView = require(script.Parent.DayNightLightingView)
local HorrorHudView = require(script.Parent.HorrorHudView)
local HorrorSpectatorView = require(script.Parent.HorrorSpectatorView)
local WallRitualClient = require(script.Parent.WallRitualClient)
local CorpseEggView = require(script.Parent.CorpseEggView)
local MonsterClientView = require(script.Parent.MonsterClientView)
local Audio = require(script.Parent.HorrorAudio)
local QuickCommandView = require(script.Parent.Parent.QuickCommandView)
local PlayerDamagePresentationView = require(script.Parent.Parent.PlayerDamagePresentationView)

local ClientHorrorManager = {}
ClientHorrorManager.__index = ClientHorrorManager

export type Manager = typeof(setmetatable({} :: {
	gui: ScreenGui,
	ui: GameScreenGuiManager.Manager,
	scope: Lifecycle.Lifecycle,
	lighting: DayNightLightingView.View,
	hud: HorrorHudView.View,
	spectatorView: HorrorSpectatorView.View,
	spectator: SpectatorCamera.Controller,
	wallRitual: WallRitualClient.View,
	corpseEgg: CorpseEggView.View,
	monstersView: MonsterClientView.View,
	damageView: PlayerDamagePresentationView.View,
	quickCommand: QuickCommandView.View?,
	dayIndex: number,
	phase: HorrorTypes.PhaseKind,
	phaseEndsAt: number,
	serverOffset: number,
	blockedReasons: { HorrorTypes.BlockReason },
	fogActive: boolean,
	audioReady: boolean,
	ambience: Audio.Loop?,
	fogAudio: Audio.Loop?,
	chaseAudio: Audio.Loop?,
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
	onRoundReset: ((wipeState: string) -> ())?,
	onEnterSpectate: (() -> ())?,
}, ClientHorrorManager))

local SAFE_FOG_STATE: HorrorTypes.FogPlayerState = { dangerSeconds = 0, safeHideSeconds = 0, stage = "Safe" :: HorrorTypes.DangerStage }

local function ResolveEffectiveFogState(self: Manager): (HorrorTypes.FogPlayerState, boolean, string?, number?)
	if not self.dead then
		return self.myFogState, false, nil, nil
	end
	local specState = self.spectator:GetState()
	local target = specState.currentTarget
	local isActiveTarget = self.phase ~= "WipeResetting"
		and specState.isSpectating
		and not specState.isDeathHold
		and target ~= nil
	if not isActiveTarget or target == nil then
		return SAFE_FOG_STATE, false, nil, nil
	end
	local fogState = self.playerFogStates[target.id] or SAFE_FOG_STATE
	return fogState, true, target.displayName, target.id
end

local function SyncAmbience(self: Manager): ()
	local enabled = self.audioReady and self.phase ~= "WipeResetting"
	local ambience = if enabled then (if self.phase == "Day" then "DayAmbience" else "NightAmbience") else nil
	self.ambience = Audio.SyncLoop(self.ambience, ambience)
	self.fogAudio = Audio.SyncLoop(self.fogAudio, if enabled and self.fogActive then "FogAmbience" else nil)
	local effectiveFog, isSpectatingTarget = ResolveEffectiveFogState(self)
	local chaseActive = enabled and self.fogActive and effectiveFog.stage == "Chase" and (not self.dead or isSpectatingTarget)
	self.chaseAudio = Audio.SyncLoop(self.chaseAudio, if chaseActive then "ChaseHeartbeat" else nil)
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
		gui = gui,
		ui = ui,
		scope = scope,
		lighting = DayNightLightingView.new(),
		hud = HorrorHudView.new(gui),
		spectatorView = nil :: any,
		spectator = nil :: any,
		wallRitual = WallRitualClient.new(ui),
		corpseEgg = CorpseEggView.new(),
		monstersView = MonsterClientView.new(),
		damageView = PlayerDamagePresentationView.new(gui),
		quickCommand = quickCommand,
		dayIndex = 1,
		phase = "Day" :: HorrorTypes.PhaseKind,
		phaseEndsAt = workspace:GetServerTimeNow() + Config.Horror.Cycle.DayDuration,
		serverOffset = 0,
		blockedReasons = {},
		fogActive = false,
		audioReady = false,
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
		onRoundReset = onRoundReset,
		onEnterSpectate = onEnterSpectate,
	}, ClientHorrorManager) :: Manager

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
			return not self.wallRitual.locked and self.phase ~= "WipeResetting"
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
		self.wallRitual:OnInputBegan(input, processed)
	end))
	scope:Connect(UserInputService.InputChanged:Connect(function(input: InputObject): ()
		self.wallRitual:OnInputChanged(input)
	end))
	scope:Connect(UserInputService.InputEnded:Connect(function(input: InputObject): ()
		self.wallRitual:OnInputEnded(input)
	end))

	return self
end

function ClientHorrorManager.IsActionBlocked(self: Manager): boolean
	return self.wallRitual.locked or self.dead or self.phase == "WipeResetting"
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
	self.eggEscapePlayed = nil
	self.resolvedEggId = nil
	self.fogClearedByKill = false
	self.myFogState = { dangerSeconds = 0, safeHideSeconds = 0, stage = "Safe" :: HorrorTypes.DangerStage }
	table.clear(self.playerFogStates)
	table.clear(self.deadUserIds)
	self.lastWarnedStage = "Safe" :: HorrorTypes.DangerStage
	self.activeEgg = nil
	table.clear(self.enragedMonsters)
	self.dead = false
	self.respawnEndsAt = nil
	self.talismanPendingEndsAt = nil
	self.talismanStock = 0
	self.spectator:Exit(false)
	self.spectatorView:Update(false, nil, nil)
	SyncAmbience(self)
	Sound.StopBGM()
	self.wallRitual:ResetForRound()
	self.corpseEgg:ResetForRound()
	self.monstersView:ResetForRound()
	self.damageView:Reset()
	self.hud:ClearTransientAlerts()
	self.lighting:SetState("Day", false, nil, true)
	Sound.StopAllEffects()
end

function ClientHorrorManager.OnNotify(self: Manager, notice: HorrorTypes.HorrorNotify): ()
	local kind = notice.kind
	if kind == "HorrorSnapshot" and notice.snapshot then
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
		self.dead = snap.respawnEndsAt ~= nil
		self.canUseDebug = snap.canUseDebug

		self.audioReady = true
		if snap.phase == "WipeResetting" then Sound.StopBGM() else Sound.PlayBGM(snap.phase ~= "Day") end
		self.lighting:SetState(snap.phase, snap.fogActive, snap.phaseEndsAt, true)
		self.wallRitual:ApplySnapshot(snap.activeRitual)
		self.activeEgg = snap.activeEgg
		self.corpseEgg:ApplyState(snap.activeEgg)
		self.monstersView:ApplyMonstersList(snap.monsters)
		self.monstersView:SyncEggBar(snap.activeEgg)
		if self.quickCommand then
			self.quickCommand:SetEnabled(self.gui, snap.canUseDebug)
			self.quickCommand:UpdateHorrorMonitor(snap.debugPlayers, snap.soloNoWipe)
		end
		self.ui:SetHorrorState(self.wallRitual.locked, self.dead, nil)
		if self.dead and self.phase ~= "WipeResetting" then
			self.spectator:Enter(false)
		else
			self.spectator:Exit(false)
		end
	elseif kind == "DayNightState" then
		local prevPhase = self.phase
		self.audioReady = self.phase ~= "WipeResetting"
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
		self.lighting:SetState(self.phase, self.fogActive, self.phaseEndsAt, snapClock)
		if self.phase == "WipeResetting" then
			Sound.StopBGM()
		elseif self.phase ~= prevPhase then
			self.audioReady = true
			Sound.PlayBGM(self.phase ~= "Day")
		end
		if prevPhase ~= "Night" and self.phase == "Night" then
			self.hud:ShowAlert("HorrorNightBegin", Color3.fromRGB(115, 165, 255), 4.0, Audio.Cue("NightStart", Config.Horror.Sounds.NightStart))
		elseif prevPhase ~= "Day" and self.phase == "Day" and notice.reason ~= "RoundReset" then
			self.hud:ShowAlert("HorrorDawnArrive", Color3.fromRGB(255, 215, 110), 4.0, Audio.Cue("DayStart", Config.Horror.Sounds.DayStart))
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
		if isLocalUpdate then
			self.myFogState = updatedState
		end
		self.lighting:SetState(self.phase, self.fogActive, self.phaseEndsAt, false)
		if self.fogClearedByKill and not wasCleared then
			self.hud:ShowAlert("HorrorFogCleared", Color3.fromRGB(110, 240, 175), 4.0, Audio.Cue("FogCleared", Config.Horror.Sounds.DayStart))
		elseif isLocalUpdate then
			if self.myFogState.stage ~= self.lastWarnedStage then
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
		if notice.reason ~= "Reset" then
			if notice.ritualState == "Active" and prevRitual ~= notice.ritualId then
				self.hud:ShowAlert("HorrorWallPromptObject", Color3.fromRGB(255, 100, 155), 3.5)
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
			self.corpseEgg:ApplyState(snap)
			self.monstersView:SyncEggBar(snap)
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
				self.hud:ShowAlert("HorrorEggSpawned", Color3.fromRGB(255, 110, 195), 4.5)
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
			local wasDead = self.dead
			self.dead = notice.dead == true
			self.respawnEndsAt = if self.dead then notice.respawnEndsAt else nil
			if not self.dead or self.respawnEndsAt ~= nil then
				self.talismanPendingEndsAt = nil
			end
			if self.dead then
				self.wallRitual:SetLocked(false)
			end
			self.ui:SetHorrorState(self.wallRitual.locked, self.dead, nil)
			if self.dead then
				if self.phase ~= "WipeResetting" then
					if not wasDead then
						self.spectator:Enter(true)
					else
						self.spectator:Refresh()
					end
				end
			else
				self.spectator:Exit(self.phase ~= "WipeResetting")
			end
		elseif self.dead then
			self.spectator:Refresh()
		end
	elseif kind == "RoundReset" then
		if notice.wipeState == "WipeBanner" then
			ResetClientHorrorState(self)
			self.hud:SetWipeOverlay(true)
			self.ui:SetHorrorState(false, true, nil)
			if self.onRoundReset then
				self.onRoundReset("WipeBanner")
			end
		elseif notice.wipeState == "Complete" then
			ResetClientHorrorState(self)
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

function ClientHorrorManager.Update(self: Manager, dt: number): ()
	local serverNow = workspace:GetServerTimeNow() + self.serverOffset
	local talismanVisible = self.hud:UpdateTalismanModal(self.talismanPendingEndsAt, self.talismanStock, serverNow, self.phase)
	local displayFogState, isSpectatingTarget, targetName = ResolveEffectiveFogState(self)
	self.lighting:Update(dt, serverNow)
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
		self.wallRitual:GetLockedPressure()
	)
	local respawnRem = if self.respawnEndsAt ~= nil then math.max(0, self.respawnEndsAt - serverNow) else nil
	self.spectatorView:Update(isSpectatingTarget, targetName, respawnRem)
	self.wallRitual:Update(dt)
	self.corpseEgg:Update(dt)
	if self.activeEgg and self.activeEgg.state == "EggActive" then
		self.activeEgg.hatchElapsed = math.min(self.activeEgg.hatchDuration, self.activeEgg.hatchElapsed + dt)
		self.monstersView:SyncEggBar(self.activeEgg)
	end
	self.monstersView:Update(dt)
	self.damageView:Update(dt)

	local rem = if self.phase == "DawnBlocked" or self.phase == "WipeResetting"
		then 0
		else math.max(0, self.phaseEndsAt - serverNow)
	if self.quickCommand then
		self.quickCommand:RefreshHorrorStatus(self.dayIndex, self.phase, rem, self.blockedReasons, #self:GetCombatTargets())
	end
end

function ClientHorrorManager.Destroy(self: Manager): ()
	self.audioReady = false
	self.spectator:Destroy()
	self.spectatorView:Destroy()
	SyncAmbience(self)
	Sound.StopBGM()
	self.scope:Destroy()
	self.lighting:Destroy()
	self.hud:Destroy()
	self.wallRitual:Destroy()
	self.corpseEgg:Destroy()
	self.monstersView:Destroy()
	self.damageView:Destroy()
end

return ClientHorrorManager
