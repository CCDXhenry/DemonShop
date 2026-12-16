-- 客户端共享基础总控：资料握手、音效设置、主 UI 框架创建并按场景动态加载大厅或游戏客户端总控
--!strict
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local Players = game:GetService("Players")
local RunService = game:GetService("RunService")
local StarterGui = game:GetService("StarterGui")
local MarketplaceService = game:GetService("MarketplaceService")
local Shared = ReplicatedStorage.Scripts.Shared
local Net = require(Shared.NetMsg)
local Config = require(Shared.GameConfig)
local Sound = require(Shared.GameSoundTool)
local Lifecycle = require(Shared.LifecycleTool)
local Info = require(script.Parent.ClientGameInfo)
local UIManager = require(script.Parent.UIManager)

export type ClientSceneManager = {
	Init: ((self: ClientSceneManager) -> ())?,
	Start: (self: ClientSceneManager, gui: ScreenGui) -> (),
	Destroy: (self: ClientSceneManager) -> (),
}

type ClientSceneModule = {
	new: () -> ClientSceneManager,
}

type CosmeticSpringState = {
	character: Model,
	prevVel: Vector3,
	prevYaw: number,
	stridePhase: number,
	pitch: number,
	pitchVel: number,
	roll: number,
	rollVel: number,
	bounceY: number,
	bounceVelY: number,
	goggleY: number,
	goggleVelY: number,
	gogglePitch: number,
	gogglePitchVel: number,
	sleeping: boolean,
}

local LoadModule: (ModuleScript) -> any = require :: any
local Manager = {}
Manager.__index = Manager
export type Manager = typeof(setmetatable(
	{} :: {
		initialized: boolean,
		started: boolean,
		scope: Lifecycle.Lifecycle,
		gui: ScreenGui?,
		scene: ClientSceneManager?,
		lastSync: number,
		cosmeticSprings: { [Player]: CosmeticSpringState },
	},
	Manager
))

local COSMETIC_FOLDER_NAME = "PermanentCosmetics"
local COSMETIC_JOINT_NAME = "CosmeticMountWeld"
local FAKE_PHYSICS_RANGE = 65
local MAX_POUCH_PITCH_RAD = math.rad(20)
local MAX_POUCH_ROLL_RAD = math.rad(17)
local MAX_POUCH_BOUNCE_STUDS = 0.14
local MAX_GOGGLE_PITCH_RAD = math.rad(5)
local MAX_GOGGLE_BOUNCE_STUDS = 0.05

local function ComputeYawAngle(cf: CFrame): number
	local look = cf.LookVector
	return math.atan2(-look.X, -look.Z)
end

local function WrapAngleDelta(delta: number): number
	while delta > math.pi do
		delta -= math.pi * 2
	end
	while delta < -math.pi do
		delta += math.pi * 2
	end
	return delta
end

local function StepDampedSpring(pos: number, vel: number, target: number, stiffness: number, damping: number, dt: number): (number, number)
	local force = (target - pos) * stiffness - vel * damping
	local nextVel = vel + force * dt
	local nextPos = pos + nextVel * dt
	return nextPos, nextVel
end

local function ResetCosmeticTransforms(character: Model): ()
	local folder = character:FindFirstChild(COSMETIC_FOLDER_NAME)
	if not folder then
		return
	end
	for _, item in folder:GetChildren() do
		if item:IsA("Model") and item.PrimaryPart then
			local joint = item.PrimaryPart:FindFirstChild(COSMETIC_JOINT_NAME)
			if joint and joint:IsA("Motor6D") then
				joint.Transform = CFrame.identity
			end
		end
	end
end

local function StepCosmeticFakePhysics(self: Manager, dt: number): ()
	local safeDt = math.clamp(dt, 1 / 240, 0.05)
	local cam = workspace.CurrentCamera
	local camPos = if cam then cam.CFrame.Position else nil
	local phase = workspace:GetAttribute("HorrorPhase")
	local isNight = phase == "Night" or phase == "DawnBlocked"
	local goggleMult = if isNight then 0.25 else 1.0

	local activePlayers: { [Player]: boolean } = {}
	for _, player in Players:GetPlayers() do
		activePlayers[player] = true
		local character = player.Character
		local folder = if character then character:FindFirstChild(COSMETIC_FOLDER_NAME) else nil
		local hrp = if character then character:FindFirstChild("HumanoidRootPart") else nil
		if not character or not folder or not hrp or not hrp:IsA("BasePart") then
			self.cosmeticSprings[player] = nil
			continue
		end

		local dist = if camPos then (hrp.Position - camPos).Magnitude else 0
		if dist > FAKE_PHYSICS_RANGE then
			local existing = self.cosmeticSprings[player]
			if existing and not existing.sleeping then
				ResetCosmeticTransforms(character)
				existing.sleeping = true
			end
			continue
		end

		local vel = hrp.AssemblyLinearVelocity
		local yaw = ComputeYawAngle(hrp.CFrame)
		local cached = self.cosmeticSprings[player]
		local state: CosmeticSpringState
		if cached and cached.character == character then
			state = cached
		else
			state = {
				character = character,
				prevVel = vel,
				prevYaw = yaw,
				stridePhase = 0,
				pitch = 0,
				pitchVel = 0,
				roll = 0,
				rollVel = 0,
				bounceY = 0,
				bounceVelY = 0,
				goggleY = 0,
				goggleVelY = 0,
				gogglePitch = 0,
				gogglePitchVel = 0,
				sleeping = false,
			}
			self.cosmeticSprings[player] = state
		end
		state.sleeping = false

		local rawAccel = (vel - state.prevVel) / safeDt
		state.prevVel = vel
		local localVel = hrp.CFrame:VectorToObjectSpace(vel)
		local localAccel = hrp.CFrame:VectorToObjectSpace(rawAccel)

		local forwardSpeed = math.clamp(-localVel.Z, -40, 40)
		local rightSpeed = math.clamp(localVel.X, -40, 40)
		local vertSpeed = math.clamp(localVel.Y, -60, 60)
		local forwardAccel = math.clamp(-localAccel.Z, -55, 55)
		local rightAccel = math.clamp(localAccel.X, -55, 55)
		local vertAccel = math.clamp(localAccel.Y, -90, 90)

		local yawDelta = WrapAngleDelta(yaw - state.prevYaw)
		state.prevYaw = yaw
		local yawRate = math.clamp(yawDelta / safeDt, -14, 14)

		local horizSpeed = math.sqrt(forwardSpeed * forwardSpeed + rightSpeed * rightSpeed)
		if horizSpeed > 1.2 and math.abs(vertSpeed) < 3.5 then
			state.stridePhase = (state.stridePhase + safeDt * math.min(horizSpeed, 28) * 0.7) % (math.pi * 200)
		end
		local strideWave = if horizSpeed > 1.2 and math.abs(vertSpeed) < 3.5
			then math.sin(state.stridePhase * 2) * math.clamp(horizSpeed / 18, 0, 1)
			else 0

		-- 挂件前后甩摆、横向离心外甩及上下弹性回弹目标
		local targetPitch = math.clamp(
			-forwardSpeed * 0.011 + forwardAccel * 0.0045 + math.abs(strideWave) * 0.06,
			-MAX_POUCH_PITCH_RAD,
			MAX_POUCH_PITCH_RAD
		)
		local targetRoll = math.clamp(
			yawRate * 0.022 - rightAccel * 0.003 - rightSpeed * 0.004,
			-MAX_POUCH_ROLL_RAD,
			MAX_POUCH_ROLL_RAD
		)
		local targetBounceY = math.clamp(
			-vertSpeed * 0.0022 - vertAccel * 0.0009 + strideWave * 0.048,
			-MAX_POUCH_BOUNCE_STUDS,
			MAX_POUCH_BOUNCE_STUDS
		)

		state.pitch, state.pitchVel = StepDampedSpring(state.pitch, state.pitchVel, targetPitch, 145, 13, safeDt)
		state.roll, state.rollVel = StepDampedSpring(state.roll, state.rollVel, targetRoll, 150, 14, safeDt)
		state.bounceY, state.bounceVelY = StepDampedSpring(state.bounceY, state.bounceVelY, targetBounceY, 185, 15, safeDt)

		local targetGoggleY = math.clamp(targetBounceY * 0.36 * goggleMult, -MAX_GOGGLE_BOUNCE_STUDS, MAX_GOGGLE_BOUNCE_STUDS)
		local targetGogglePitch = math.clamp(targetPitch * 0.24 * goggleMult, -MAX_GOGGLE_PITCH_RAD, MAX_GOGGLE_PITCH_RAD)
		state.goggleY, state.goggleVelY = StepDampedSpring(state.goggleY, state.goggleVelY, targetGoggleY, 210, 17, safeDt)
		state.gogglePitch, state.gogglePitchVel = StepDampedSpring(state.gogglePitch, state.gogglePitchVel, targetGogglePitch, 200, 17, safeDt)

		local goldPouch = folder:FindFirstChild("Permanent_GoldPouch")
		if goldPouch and goldPouch:IsA("Model") and goldPouch.PrimaryPart then
			local joint = goldPouch.PrimaryPart:FindFirstChild(COSMETIC_JOINT_NAME)
			if joint and joint:IsA("Motor6D") then
				local pPitch = math.clamp(state.pitch + strideWave * 0.04, -MAX_POUCH_PITCH_RAD, MAX_POUCH_PITCH_RAD)
				local pRoll = math.clamp(state.roll - math.abs(state.pitch) * 0.14, -MAX_POUCH_ROLL_RAD, MAX_POUCH_ROLL_RAD)
				joint.Transform = CFrame.new(0, state.bounceY, 0) * CFrame.Angles(pPitch, 0, pRoll)
			end
		end

		local miniWallet = folder:FindFirstChild("Permanent_MiniWallet")
		if miniWallet and miniWallet:IsA("Model") and miniWallet.PrimaryPart then
			local joint = miniWallet.PrimaryPart:FindFirstChild(COSMETIC_JOINT_NAME)
			if joint and joint:IsA("Motor6D") then
				local wPitch = math.clamp(state.pitch - strideWave * 0.04, -MAX_POUCH_PITCH_RAD, MAX_POUCH_PITCH_RAD)
				local wRoll = math.clamp(state.roll + math.abs(state.pitch) * 0.14, -MAX_POUCH_ROLL_RAD, MAX_POUCH_ROLL_RAD)
				joint.Transform = CFrame.new(0, state.bounceY * 0.92, 0) * CFrame.Angles(wPitch, 0, wRoll)
			end
		end

		local goggles = folder:FindFirstChild("Permanent_NightGoggles")
		if goggles and goggles:IsA("Model") and goggles.PrimaryPart then
			local joint = goggles.PrimaryPart:FindFirstChild(COSMETIC_JOINT_NAME)
			if joint and joint:IsA("Motor6D") then
				joint.Transform = CFrame.new(0, state.goggleY, 0) * CFrame.Angles(state.gogglePitch, 0, 0)
			end
		end
	end

	for cachedPlayer in self.cosmeticSprings do
		if not activePlayers[cachedPlayer] then
			self.cosmeticSprings[cachedPlayer] = nil
		end
	end
end

local function ResolveSceneModuleScript(): ModuleScript?
	local clientScripts = script.Parent
	if not clientScripts then
		return nil
	end
	local sceneType = Config.GetCurrentSceneType()
	if sceneType == Config.SceneType.Lobby then
		local lobbyFolder = clientScripts:FindFirstChild("Lobby")
		local lobbyScene = if lobbyFolder then lobbyFolder:FindFirstChild("ClientLobbySceneManager") else nil
		return if lobbyScene and lobbyScene:IsA("ModuleScript") then lobbyScene else nil
	elseif sceneType == Config.SceneType.Game then
		local gameScene = clientScripts:FindFirstChild("ClientGameSceneManager")
		return if gameScene and gameScene:IsA("ModuleScript") then gameScene else nil
	end
	-- 本地离线测试或未配置 PlaceId 的 .rbxl 文件按存在性回退探测
	local fallbackGame = clientScripts:FindFirstChild("ClientGameSceneManager")
	if fallbackGame and fallbackGame:IsA("ModuleScript") then
		return fallbackGame
	end
	local fallbackLobbyFolder = clientScripts:FindFirstChild("Lobby")
	local fallbackLobby = if fallbackLobbyFolder then fallbackLobbyFolder:FindFirstChild("ClientLobbySceneManager") else nil
	if fallbackLobby and fallbackLobby:IsA("ModuleScript") then
		return fallbackLobby
	end
	warn(string.format("[ClientGameManager] No client scene module found for placeId=%d", game.PlaceId))
	return nil
end

function Manager.new(): Manager
	local scene: ClientSceneManager? = nil
	local sceneModuleScript = ResolveSceneModuleScript()
	if sceneModuleScript then
		local sceneModule = LoadModule(sceneModuleScript) :: ClientSceneModule
		scene = sceneModule.new()
	end
	return setmetatable({
		initialized = false,
		started = false,
		scope = Lifecycle.new(),
		gui = nil,
		scene = scene,
		lastSync = -math.huge,
		cosmeticSprings = {},
	}, Manager)
end

function Manager.OnPlayerInfo(
	self: Manager,
	value: Config.ClientLocalPlayerSaveInfo,
	others: { [string]: Config.ClientOtherPlayerSyncInfo },
	config: Config.PlayerConfigInfo
): ()
	Info.InitPlayerInfo(value, others, config)
	Sound.SetBGMVolume(value.settingInfo.bgmVolume)
	Sound.SetSoundEffectVolume(value.settingInfo.soundEffectVolume)
	Sound.SetVibrationsOnOffState(value.settingInfo.vibrationOn)
	if self.started then
		return
	end
	self.started = true
	local gui = UIManager.CreateGameScreenGui()
	self.gui = gui
	if self.scene then
		self.scene:Start(gui)
	end
	Players.LocalPlayer:SetAttribute("PreloadHudReady", true)
	Sound.PlayBGM()
end

function Manager.Init(self: Manager): ()
	if self.initialized then
		return
	end
	self.initialized = true
	-- 只在基础初始化阶段设置，资料重发和重生不会重新启用原生工具栏。
	StarterGui:SetCoreGuiEnabled(Enum.CoreGuiType.Backpack, false)
	Sound.Init()
	self.scope:Connect(Net.ConnectNotifyPlayerInfoInit(function(value, others, config): ()
		self:OnPlayerInfo(value, others, config)
	end))
	self.scope:Connect(Net.ConnectNotifyPlayersOtherPlayerInfoInit(function(id, info): ()
		if id ~= Players.LocalPlayer.UserId then
			Info.InitOtherPlayerInfo(id, info)
		end
	end))
	self.scope:Connect(Net.ConnectNotifyPlayerAcquiredGamePass(Info.SetLocalPlayerGamePassAcquired))
	self.scope:Connect(Net.ConnectNotifyPermanentDataUpdated(function(permanentData): ()
		Info.UpdatePermanentData(permanentData)
	end))
	self.scope:Connect(Net.ConnectNotifyDiamondDataUpdated(function(diamondData, resultPayload): ()
		Info.UpdateDiamondData(diamondData, resultPayload)
	end))
	self.scope:Connect(Net.ConnectNotifyGiftPurchaseReady(function(productId: number): ()
		local localPlayer = Players.LocalPlayer
		if localPlayer and productId > 0 then
			pcall(function(): ()
				MarketplaceService:PromptProductPurchase(localPlayer, productId)
			end)
		end
	end))
	self.scope:Connect(Net.ConnectNotifyPlayerLeft(Info.RemoveOtherPlayerInfo))
	local scene = self.scene
	if scene and scene.Init then
		local initFn = scene.Init
		initFn(scene)
	end
	self.scope:Connect(RunService.Heartbeat:Connect(function(): ()
		if not self.started and os.clock() - self.lastSync >= 3 then
			self.lastSync = os.clock()
			Net.FireRequestPlayerInfoInit()
		end
	end))
	-- 必须在 Stepped（Animator 评估之后）写入 Motor6D.Transform，避免被角色动画器每帧重置
	self.scope:Connect(RunService.Stepped:Connect(function(_elapsed: number, dt: number): ()
		StepCosmeticFakePhysics(self, dt)
	end))
	Net.FireRequestPlayerInfoInit()
	self.lastSync = os.clock()
end

function Manager.Destroy(self: Manager): ()
	if not self.initialized then
		return
	end
	Players.LocalPlayer:SetAttribute("PreloadHudReady", nil)
	self.scope:Destroy()
	if self.scene then
		self.scene:Destroy()
	end
	table.clear(self.cosmeticSprings)
	self.gui = nil
	UIManager.Destroy()
	Sound.Destroy()
	Info.Destroy()
	self.initialized = false
	self.started = false
end

export type ClientGameManager = Manager
return Manager
