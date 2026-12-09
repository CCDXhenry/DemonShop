-- 玩家受伤与死亡表现总控：驱动独立 RedScreen 爆闪与残血呼吸灯、角色受击 Highlight、3D 立方体 VFX、受击镜头震动与受击/死亡音效
--!strict
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")
local TweenService = game:GetService("TweenService")
local Workspace = game:GetService("Workspace")

local Config = require(ReplicatedStorage.Scripts.Shared.GameConfig)
local Lifecycle = require(ReplicatedStorage.Scripts.Shared.LifecycleTool)
local Sound = require(ReplicatedStorage.Scripts.Shared.GameSoundTool)
local PlayerDamageVfxView = require(script.Parent.PlayerDamageVfxView)

local PlayerDamagePresentationView = {}
PlayerDamagePresentationView.__index = PlayerDamagePresentationView

local CAM_RESTORE_STEP = "DemonShopPlayerDamageCamRestore"
local CAM_APPLY_STEP = "DemonShopPlayerDamageCamApply"

type HighlightEntry = {
	highlight: Highlight,
	expiresAt: number,
}

type PlayerEntry = {
	player: Player,
	charConn: RBXScriptConnection?,
	charRemovingConn: RBXScriptConnection?,
	character: Model?,
	humanoid: Humanoid?,
	healthConn: RBXScriptConnection?,
	maxHealthConn: RBXScriptConnection?,
	diedConn: RBXScriptConnection?,
	lastHealth: number,
	hasDied: boolean,
}

export type View = typeof(setmetatable({} :: {
	gui: ScreenGui,
	redScreen: ImageLabel?,
	vfx: PlayerDamageVfxView.View,
	scope: Lifecycle.Lifecycle,
	playersMap: { [number]: PlayerEntry },
	activeHighlights: { [Model]: HighlightEntry },
	lastHitPresentedAt: { [Model]: number },
	lastDeathPresentedAt: { [Model]: number },
	activeFlashTween: Tween?,
	breathingTween: Tween?,
	flashToken: number,
	isBreathing: boolean,
	isLowHealth: boolean,
	hasLocalDied: boolean,
	shakeStartedAt: number,
	shakeDuration: number,
	shakeTranslation: number,
	shakeRotationDeg: number,
	shakeSeed: number,
	lastAppliedShake: CFrame?,
	destroyed: boolean,
}, PlayerDamagePresentationView))

local function GetCharacterPosition(character: Model): Vector3?
	local root = character:FindFirstChild("HumanoidRootPart")
	if root and root:IsA("BasePart") then
		return root.Position
	end
	local torso = character:FindFirstChild("UpperTorso") or character:FindFirstChild("Torso")
	if torso and torso:IsA("BasePart") then
		return torso.Position
	end
	return nil
end

local function IsWithinRemoteDistance(pos: Vector3): boolean
	local cam = Workspace.CurrentCamera
	if not cam then
		return true
	end
	return (cam.CFrame.Position - pos).Magnitude <= Config.PlayerDamagePresentation.RemoteMaxDistance
end

local function CancelActiveFlashTween(self: View): ()
	self.flashToken += 1
	if self.activeFlashTween then
		self.activeFlashTween:Cancel()
		self.activeFlashTween = nil
	end
end

local function CancelBreathingTween(self: View): ()
	if self.breathingTween then
		self.breathingTween:Cancel()
		self.breathingTween = nil
	end
end

local function StartBreathingLoop(self: View): ()
	local label = self.redScreen
	if not label or self.isBreathing or self.hasLocalDied or self.destroyed then
		return
	end
	self.isBreathing = true
	label.Visible = true
	if self.activeFlashTween then
		return
	end
	local rsCfg = Config.PlayerDamagePresentation.RedScreen
	label.ImageTransparency = rsCfg.BreathingBaseTransparency
	local tween = TweenService:Create(
		label,
		TweenInfo.new(rsCfg.BreathingHalfCycleSec, Enum.EasingStyle.Sine, Enum.EasingDirection.InOut, -1, true),
		{ ImageTransparency = rsCfg.BreathingPeakTransparency }
	)
	self.breathingTween = tween
	tween:Play()
end

local function StopBreathingLoop(self: View, smoothFadeOut: boolean): ()
	self.isBreathing = false
	CancelBreathingTween(self)
	local label = self.redScreen
	if not label then
		return
	end
	if self.activeFlashTween then
		return
	end
	if smoothFadeOut and label.Visible then
		local rsCfg = Config.PlayerDamagePresentation.RedScreen
		local fadeTween = TweenService:Create(
			label,
			TweenInfo.new(rsCfg.BreathingFadeOutSec, Enum.EasingStyle.Quad, Enum.EasingDirection.Out),
			{ ImageTransparency = 1 }
		)
		self.activeFlashTween = fadeTween
		fadeTween.Completed:Connect(function(playbackState: Enum.PlaybackState)
			if playbackState == Enum.PlaybackState.Completed and self.activeFlashTween == fadeTween then
				self.activeFlashTween = nil
				if not self.isBreathing then
					label.Visible = false
				end
			end
		end)
		fadeTween:Play()
	else
		label.ImageTransparency = 1
		label.Visible = false
	end
end

local function EvaluateLocalLowHealth(self: View): boolean
	if self.hasLocalDied or self.destroyed then
		return false
	end
	local localPlayer = Players.LocalPlayer
	if not localPlayer then
		return false
	end
	local entry = self.playersMap[localPlayer.UserId]
	local hum = if entry then entry.humanoid else nil
	if not hum or hum.Health <= 0 or hum.MaxHealth <= 0 then
		return false
	end
	return (hum.Health / hum.MaxHealth) <= Config.PlayerDamagePresentation.LowHealthRatio
end

local function UpdateLowHealthState(self: View): ()
	if self.hasLocalDied then
		if self.isBreathing then
			StopBreathingLoop(self, false)
		end
		self.isLowHealth = false
		return
	end
	local lowHealth = EvaluateLocalLowHealth(self)
	if lowHealth == self.isLowHealth then
		return
	end
	self.isLowHealth = lowHealth
	if lowHealth then
		StartBreathingLoop(self)
	else
		StopBreathingLoop(self, true)
	end
end

local function TriggerRedFlash(self: View, intensity: number?, fadeOutSec: number?): ()
	local label = self.redScreen
	if not label or self.destroyed then
		return
	end
	CancelActiveFlashTween(self)
	CancelBreathingTween(self)

	local rsCfg = Config.PlayerDamagePresentation.RedScreen
	local targetIntensity = if typeof(intensity) == "number"
		then math.clamp(intensity, 0, 1)
		else (1 - rsCfg.PeakTransparency)
	local peakTransparency = 1 - targetIntensity
	local fadeSec = if typeof(fadeOutSec) == "number" and fadeOutSec > 0 then fadeOutSec else rsCfg.FadeOutSec

	label.Visible = true
	local token = self.flashToken
	local flashInTween = TweenService:Create(
		label,
		TweenInfo.new(rsCfg.FlashInSec, Enum.EasingStyle.Linear, Enum.EasingDirection.Out),
		{ ImageTransparency = peakTransparency }
	)
	self.activeFlashTween = flashInTween
	flashInTween.Completed:Connect(function(playbackState: Enum.PlaybackState)
		if self.destroyed or self.flashToken ~= token or playbackState ~= Enum.PlaybackState.Completed then
			return
		end
		local targetFadeTransparency = if self.isBreathing and not self.hasLocalDied
			then rsCfg.BreathingBaseTransparency
			else 1
		local fadeOutTween = TweenService:Create(
			label,
			TweenInfo.new(fadeSec, Enum.EasingStyle.Quad, Enum.EasingDirection.Out),
			{ ImageTransparency = targetFadeTransparency }
		)
		self.activeFlashTween = fadeOutTween
		fadeOutTween.Completed:Connect(function(outState: Enum.PlaybackState)
			if self.destroyed or self.flashToken ~= token or outState ~= Enum.PlaybackState.Completed then
				return
			end
			if self.activeFlashTween == fadeOutTween then
				self.activeFlashTween = nil
			end
			if self.isBreathing and not self.hasLocalDied then
				if not self.breathingTween then
					label.ImageTransparency = rsCfg.BreathingBaseTransparency
					local created = TweenService:Create(
						label,
						TweenInfo.new(rsCfg.BreathingHalfCycleSec, Enum.EasingStyle.Sine, Enum.EasingDirection.InOut, -1, true),
						{ ImageTransparency = rsCfg.BreathingPeakTransparency }
					)
					self.breathingTween = created
					created:Play()
				end
			else
				label.Visible = false
			end
		end)
		fadeOutTween:Play()
	end)
	flashInTween:Play()
end

local function RemoveCharacterHighlight(self: View, character: Model): ()
	local entry = self.activeHighlights[character]
	if entry then
		entry.highlight:Destroy()
		self.activeHighlights[character] = nil
	end
end

local function TriggerCharacterHighlight(self: View, character: Model): ()
	if self.destroyed or character.Parent == nil then
		return
	end
	local hlCfg = Config.PlayerDamagePresentation.Highlight
	local expiresAt = os.clock() + hlCfg.DurationSec
	local entry = self.activeHighlights[character]
	if entry then
		entry.expiresAt = expiresAt
		entry.highlight.Adornee = character
		entry.highlight.Enabled = true
		return
	end
	local hl = Instance.new("Highlight")
	hl.Name = "PlayerDamageHighlight"
	hl.FillColor = hlCfg.FillColor
	hl.OutlineColor = hlCfg.OutlineColor
	hl.FillTransparency = hlCfg.FillTransparency
	hl.OutlineTransparency = hlCfg.OutlineTransparency
	hl.DepthMode = Enum.HighlightDepthMode.AlwaysOnTop
	hl.Adornee = character
	hl.Enabled = true
	hl.Parent = self.vfx:GetFolder()
	self.activeHighlights[character] = {
		highlight = hl,
		expiresAt = expiresAt,
	}
end

local function TriggerCameraShake(self: View, kind: "Normal" | "Heavy" | "Death"): ()
	if self.destroyed then
		return
	end
	local shakeCfg = Config.PlayerDamagePresentation.CameraShake
	local duration = shakeCfg.NormalDurationSec
	local translation = shakeCfg.NormalTranslation
	local rotationDeg = shakeCfg.NormalRotationDeg
	if kind == "Death" then
		duration = shakeCfg.DeathDurationSec
		translation = shakeCfg.DeathTranslation
		rotationDeg = shakeCfg.DeathRotationDeg
	elseif kind == "Heavy" then
		duration = shakeCfg.HeavyDurationSec
		translation = shakeCfg.HeavyTranslation
		rotationDeg = shakeCfg.HeavyRotationDeg
	end
	self.shakeStartedAt = os.clock()
	self.shakeDuration = duration
	self.shakeTranslation = translation
	self.shakeRotationDeg = rotationDeg
	self.shakeSeed += 1
end

local function RestoreCameraShake(self: View): ()
	local applied = self.lastAppliedShake
	if not applied then
		return
	end
	local camera = Workspace.CurrentCamera
	if camera then
		camera.CFrame = camera.CFrame * applied:Inverse()
	end
	self.lastAppliedShake = nil
end

local function ApplyCameraShake(self: View): ()
	if self.destroyed or self.shakeDuration <= 0 then
		return
	end
	local now = os.clock()
	local elapsed = now - self.shakeStartedAt
	if elapsed < 0 or elapsed >= self.shakeDuration then
		self.shakeDuration = 0
		return
	end
	local camera = Workspace.CurrentCamera
	if not camera then
		return
	end
	local envelope = math.clamp(1 - elapsed / self.shakeDuration, 0, 1)
	local freq = Config.PlayerDamagePresentation.CameraShake.FrequencyHz
	local phase = now * freq * math.pi * 2 + self.shakeSeed * 1.37
	local osc = Vector3.new(
		math.sin(phase),
		math.sin(phase * 1.17 + 1.3),
		math.sin(phase * 0.83 + 2.1)
	)
	local trans = osc * (self.shakeTranslation * envelope)
	local rotDeg = Vector3.new(osc.Y, osc.X, osc.Z) * (self.shakeRotationDeg * envelope)
	local offset = CFrame.new(trans)
		* CFrame.Angles(math.rad(rotDeg.X), math.rad(rotDeg.Y), math.rad(rotDeg.Z))
	camera.CFrame = camera.CFrame * offset
	self.lastAppliedShake = offset
end

local function PlayPlayerSound(player: Player, character: Model, soundName: string, fallbackPos: Vector3?): ()
	local localPlayer = Players.LocalPlayer
	if localPlayer and localPlayer == player then
		Sound.Play(soundName, nil, 1, false)
		return
	end
	local pos = GetCharacterPosition(character) or fallbackPos
	if pos and IsWithinRemoteDistance(pos) then
		Sound.Play(soundName, pos, 1, false)
	end
end

local function ResolveStageFromHumanoid(humanoid: Humanoid?): number
	if not humanoid or humanoid.MaxHealth <= 0 then
		return 1
	end
	if (humanoid.Health / humanoid.MaxHealth) <= Config.PlayerDamagePresentation.LowHealthRatio then
		return 2
	end
	return 1
end

local function TriggerHurtPresentation(self: View, entry: PlayerEntry, stageOverride: number?, hitPos: Vector3?): ()
	local character = entry.character
	if self.destroyed or not character or character.Parent == nil or entry.hasDied then
		return
	end
	local now = os.clock()
	local last = self.lastHitPresentedAt[character]
	if last and now - last < Config.PlayerDamagePresentation.HitDedupeSec then
		return
	end
	self.lastHitPresentedAt[character] = now

	local stage = stageOverride or ResolveStageFromHumanoid(entry.humanoid)
	TriggerCharacterHighlight(self, character)
	self.vfx:PlayHit(character, stage)
	PlayPlayerSound(entry.player, character, Config.PlayerDamagePresentation.Sounds.Hurt, hitPos)

	local localPlayer = Players.LocalPlayer
	if localPlayer and localPlayer == entry.player then
		TriggerRedFlash(self)
		TriggerCameraShake(self, if stage >= 2 then "Heavy" else "Normal")
		UpdateLowHealthState(self)
	end
end

local function TriggerDeathPresentation(self: View, entry: PlayerEntry, hitPos: Vector3?): ()
	local character = entry.character
	if self.destroyed or not character then
		return
	end
	if entry.hasDied then
		return
	end
	local now = os.clock()
	local last = self.lastDeathPresentedAt[character]
	if last and now - last < Config.PlayerDamagePresentation.DeathDedupeSec then
		return
	end
	self.lastDeathPresentedAt[character] = now
	entry.hasDied = true

	RemoveCharacterHighlight(self, character)
	self.vfx:PlayDeath(character)
	PlayPlayerSound(entry.player, character, Config.PlayerDamagePresentation.Sounds.Death, hitPos)

	local localPlayer = Players.LocalPlayer
	if localPlayer and localPlayer == entry.player then
		self.hasLocalDied = true
		self.isLowHealth = false
		StopBreathingLoop(self, false)
		local rsCfg = Config.PlayerDamagePresentation.RedScreen
		TriggerRedFlash(self, rsCfg.DeathIntensity, rsCfg.DeathFadeOutSec)
		TriggerCameraShake(self, "Death")
	end
end

local function UnbindCharacter(self: View, entry: PlayerEntry): ()
	if entry.healthConn then
		entry.healthConn:Disconnect()
		entry.healthConn = nil
	end
	if entry.maxHealthConn then
		entry.maxHealthConn:Disconnect()
		entry.maxHealthConn = nil
	end
	if entry.diedConn then
		entry.diedConn:Disconnect()
		entry.diedConn = nil
	end
	local prevChar = entry.character
	if prevChar then
		RemoveCharacterHighlight(self, prevChar)
		self.vfx:UnbindCharacter(prevChar)
		self.lastHitPresentedAt[prevChar] = nil
		self.lastDeathPresentedAt[prevChar] = nil
	end
	entry.character = nil
	entry.humanoid = nil
end

local function BindCharacter(self: View, entry: PlayerEntry, character: Model): ()
	UnbindCharacter(self, entry)
	entry.character = character
	entry.hasDied = false
	local localPlayer = Players.LocalPlayer
	if localPlayer and localPlayer == entry.player then
		self.hasLocalDied = false
		self.isLowHealth = false
		StopBreathingLoop(self, false)
	end

	local function HookHumanoid(hum: Humanoid)
		if entry.humanoid == hum then
			return
		end
		if entry.healthConn then entry.healthConn:Disconnect() end
		if entry.maxHealthConn then entry.maxHealthConn:Disconnect() end
		if entry.diedConn then entry.diedConn:Disconnect() end

		entry.humanoid = hum
		entry.lastHealth = hum.Health
		if hum.Health <= 0 then
			entry.hasDied = true
			if localPlayer and localPlayer == entry.player then
				self.hasLocalDied = true
			end
		end

		entry.healthConn = hum.HealthChanged:Connect(function(newHealth: number)
			if self.destroyed then
				return
			end
			local prevHealth = entry.lastHealth
			entry.lastHealth = newHealth
			if newHealth <= 0 then
				TriggerDeathPresentation(self, entry, nil)
			else
				if newHealth < prevHealth then
					TriggerHurtPresentation(self, entry, nil, nil)
				end
				if localPlayer and localPlayer == entry.player then
					UpdateLowHealthState(self)
				end
			end
		end)

		entry.diedConn = hum.Died:Connect(function()
			if not self.destroyed then
				TriggerDeathPresentation(self, entry, nil)
			end
		end)

		if localPlayer and localPlayer == entry.player then
			entry.maxHealthConn = hum:GetPropertyChangedSignal("MaxHealth"):Connect(function()
				if not self.destroyed then
					UpdateLowHealthState(self)
				end
			end)
			UpdateLowHealthState(self)
		end
	end

	local existingHum = character:FindFirstChildOfClass("Humanoid")
	if existingHum then
		HookHumanoid(existingHum)
	else
		local childConn: RBXScriptConnection? = nil
		childConn = character.ChildAdded:Connect(function(child: Instance)
			if child:IsA("Humanoid") then
				if childConn then
					childConn:Disconnect()
					childConn = nil
				end
				if entry.character == character and not self.destroyed then
					HookHumanoid(child)
				end
			end
		end)
		if childConn then
			self.scope:Connect(childConn)
		end
	end
end

local function BindPlayer(self: View, player: Player): ()
	if self.playersMap[player.UserId] then
		return
	end
	local entry: PlayerEntry = {
		player = player,
		charConn = nil,
		charRemovingConn = nil,
		character = nil,
		humanoid = nil,
		healthConn = nil,
		maxHealthConn = nil,
		diedConn = nil,
		lastHealth = 100,
		hasDied = false,
	}
	self.playersMap[player.UserId] = entry

	entry.charConn = player.CharacterAdded:Connect(function(character: Model)
		if not self.destroyed then
			BindCharacter(self, entry, character)
		end
	end)
	entry.charRemovingConn = player.CharacterRemoving:Connect(function(character: Model)
		if entry.character == character then
			UnbindCharacter(self, entry)
			local localPlayer = Players.LocalPlayer
			if localPlayer and localPlayer == player then
				self.isLowHealth = false
				StopBreathingLoop(self, false)
			end
		end
	end)

	if player.Character then
		BindCharacter(self, entry, player.Character)
	end
end

local function UnbindPlayer(self: View, userId: number): ()
	local entry = self.playersMap[userId]
	if not entry then
		return
	end
	if entry.charConn then
		entry.charConn:Disconnect()
		entry.charConn = nil
	end
	if entry.charRemovingConn then
		entry.charRemovingConn:Disconnect()
		entry.charRemovingConn = nil
	end
	UnbindCharacter(self, entry)
	self.playersMap[userId] = nil
end

function PlayerDamagePresentationView.new(gui: ScreenGui): View
	local redScreenNode = gui:FindFirstChild("DamageRedScreen")
	local redScreen = if redScreenNode and redScreenNode:IsA("ImageLabel") then redScreenNode else nil
	if redScreen then
		redScreen.ImageTransparency = 1
		redScreen.Visible = false
	end

	local self = setmetatable({
		gui = gui,
		redScreen = redScreen,
		vfx = PlayerDamageVfxView.new(),
		scope = Lifecycle.new(),
		playersMap = {},
		activeHighlights = {},
		lastHitPresentedAt = {},
		lastDeathPresentedAt = {},
		activeFlashTween = nil,
		breathingTween = nil,
		flashToken = 0,
		isBreathing = false,
		isLowHealth = false,
		hasLocalDied = false,
		shakeStartedAt = 0,
		shakeDuration = 0,
		shakeTranslation = 0,
		shakeRotationDeg = 0,
		shakeSeed = 0,
		lastAppliedShake = nil,
		destroyed = false,
	}, PlayerDamagePresentationView)

	for _, player in Players:GetPlayers() do
		BindPlayer(self, player)
	end
	self.scope:Connect(Players.PlayerAdded:Connect(function(player: Player)
		BindPlayer(self, player)
	end))
	self.scope:Connect(Players.PlayerRemoving:Connect(function(player: Player)
		UnbindPlayer(self, player.UserId)
	end))

	RunService:BindToRenderStep(CAM_RESTORE_STEP, Enum.RenderPriority.Camera.Value - 2, function()
		RestoreCameraShake(self)
	end)
	RunService:BindToRenderStep(CAM_APPLY_STEP, Enum.RenderPriority.Last.Value - 1, function()
		ApplyCameraShake(self)
	end)

	return self
end

function PlayerDamagePresentationView.OnMonsterPlayerHit(self: View, targetUserId: number?, lethal: boolean, hitPos: Vector3?): ()
	if self.destroyed or typeof(targetUserId) ~= "number" then
		return
	end
	local entry = self.playersMap[targetUserId]
	if not entry then
		local player = Players:GetPlayerByUserId(targetUserId)
		if player then
			BindPlayer(self, player)
			entry = self.playersMap[targetUserId]
		end
	end
	if not entry or not entry.character then
		return
	end
	if lethal then
		TriggerDeathPresentation(self, entry, hitPos)
	else
		TriggerHurtPresentation(self, entry, ResolveStageFromHumanoid(entry.humanoid), hitPos)
	end
end

function PlayerDamagePresentationView.Update(self: View, _dt: number): ()
	if self.destroyed then
		return
	end
	local nowClock = os.clock()
	self.vfx:Update(nowClock)

	for character, hlEntry in table.clone(self.activeHighlights) do
		if character.Parent == nil or nowClock >= hlEntry.expiresAt then
			hlEntry.highlight:Destroy()
			self.activeHighlights[character] = nil
		end
	end
end

function PlayerDamagePresentationView.Reset(self: View): ()
	if self.destroyed then
		return
	end
	CancelActiveFlashTween(self)
	self.hasLocalDied = false
	self.isLowHealth = false
	StopBreathingLoop(self, false)
	if self.redScreen then
		self.redScreen.ImageTransparency = 1
		self.redScreen.Visible = false
	end

	for character, hlEntry in self.activeHighlights do
		hlEntry.highlight:Destroy()
		self.activeHighlights[character] = nil
	end

	self.shakeDuration = 0
	RestoreCameraShake(self)
	table.clear(self.lastHitPresentedAt)
	table.clear(self.lastDeathPresentedAt)
	UpdateLowHealthState(self)
end

function PlayerDamagePresentationView.Destroy(self: View): ()
	if self.destroyed then
		return
	end
	self.destroyed = true
	pcall(function()
		RunService:UnbindFromRenderStep(CAM_RESTORE_STEP)
	end)
	pcall(function()
		RunService:UnbindFromRenderStep(CAM_APPLY_STEP)
	end)
	RestoreCameraShake(self)

	CancelActiveFlashTween(self)
	CancelBreathingTween(self)
	if self.redScreen then
		self.redScreen.ImageTransparency = 1
		self.redScreen.Visible = false
	end

	local userIds: { number } = {}
	for userId in self.playersMap do
		table.insert(userIds, userId)
	end
	for _, userId in userIds do
		UnbindPlayer(self, userId)
	end

	for character, hlEntry in self.activeHighlights do
		hlEntry.highlight:Destroy()
		self.activeHighlights[character] = nil
	end

	self.scope:Destroy()
	self.vfx:Destroy()
	table.clear(self.lastHitPresentedAt)
	table.clear(self.lastDeathPresentedAt)
end

return PlayerDamagePresentationView
