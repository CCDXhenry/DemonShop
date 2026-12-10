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
	},
	Manager
))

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
	local gui = UIManager.CreateGameScreenGui()
	self.gui = gui
	if self.scene then
		self.scene:Start(gui)
	end
	self.started = true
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
	Net.FireRequestPlayerInfoInit()
	self.lastSync = os.clock()
end

function Manager.Destroy(self: Manager): ()
	if not self.initialized then
		return
	end
	self.scope:Destroy()
	if self.scene then
		self.scene:Destroy()
	end
	self.gui = nil
	UIManager.Destroy()
	Sound.Destroy()
	Info.Destroy()
	self.initialized = false
	self.started = false
end

export type ClientGameManager = Manager
return Manager
