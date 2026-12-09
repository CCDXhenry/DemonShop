-- 客户端基础入口：资料握手、音效设置、UI 框架与加工子系统的幂等装配
--!strict
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local Players = game:GetService("Players")
local RunService = game:GetService("RunService")
local StarterGui = game:GetService("StarterGui")
local Shared = ReplicatedStorage.Scripts.Shared
local Net = require(Shared.NetMsg)
local QuickCommandNet = require(Shared.QuickCommandNet)
local Config = require(Shared.GameConfig)
local Sound = require(Shared.GameSoundTool)
local Lifecycle = require(Shared.LifecycleTool)
local Info = require(script.Parent.ClientGameInfo)
local UIManager = require(script.Parent.UIManager)
local Processing = require(script.Parent.ClientProcessingManager)
local Toolbar = require(script.Parent.ClientToolbar)
local QuickCommandView = require(script.Parent.QuickCommandView)
local PlayerHealthBarView = require(script.Parent.PlayerHealthBarView)
local Manager = {}
Manager.__index = Manager
export type Manager = typeof(setmetatable(
	{} :: {
		initialized: boolean,
		started: boolean,
		scope: Lifecycle.Lifecycle,
		gui: ScreenGui?,
		processing: Processing.Client?,
		toolbar: Toolbar.Controller?,
		quickCommand: QuickCommandView.View,
		healthBars: PlayerHealthBarView.View?,
		quickCommandAllowed: boolean,
		lastSync: number,
	},
	Manager
))
function Manager.new(): Manager
	return setmetatable({
		initialized = false,
		started = false,
		scope = Lifecycle.new(),
		gui = nil,
		processing = nil,
		toolbar = nil,
		quickCommand = QuickCommandView.new(),
		healthBars = nil,
		quickCommandAllowed = false,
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
	local toolbar = Toolbar.new()
	self.toolbar = toolbar
	toolbar:Init(gui)
	if self.quickCommandAllowed then
		self.quickCommand:SetEnabled(gui, true)
	end
	local processing = Processing.new()
	self.processing = processing
	processing:Init(gui, self.quickCommand)
	local healthBars = PlayerHealthBarView.new()
	self.healthBars = healthBars
	self.scope:Connect(RunService.Heartbeat:Connect(function(dt: number): ()
		local activeBars = self.healthBars
		if not activeBars then
			return
		end
		local activeProcessing = self.processing
		local isLocalPainting = activeProcessing ~= nil and activeProcessing.paintId ~= nil
		local isWallRitualActive = activeProcessing ~= nil
			and activeProcessing.horror ~= nil
			and activeProcessing.horror.wallRitual.locked
		activeBars:Update(dt, isLocalPainting or isWallRitualActive)
	end))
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
	self.scope:Connect(Net.ConnectNotifyPlayerLeft(Info.RemoveOtherPlayerInfo))
	local quickConn = QuickCommandNet.ConnectNotify(function(notice: QuickCommandNet.QuickCommandNotify): ()
		if notice.healthLocked ~= nil then
			self.quickCommand:SetHealthLocked(notice.healthLocked)
		end
		if notice.kind == "Permission" then
			self.quickCommandAllowed = notice.enabled == true
			if self.gui then
				self.quickCommand:SetEnabled(self.gui, self.quickCommandAllowed)
			end
		elseif notice.kind == "Result" and notice.message then
			self.quickCommand:ShowFeedback(notice.message, notice.ok == true)
		end
	end)
	if quickConn then
		self.scope:Connect(quickConn)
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
	if self.processing then
		self.processing:Destroy()
		self.processing = nil
	end
	if self.toolbar then
		self.toolbar:Destroy()
		self.toolbar = nil
	end
	if self.healthBars then
		self.healthBars:Destroy()
		self.healthBars = nil
	end
	self.quickCommand:Destroy()
	self.gui = nil
	self.quickCommandAllowed = false
	UIManager.Destroy()
	Sound.Destroy()
	Info.Destroy()
	self.initialized = false
	self.started = false
end
export type ClientGameManager = Manager
return Manager
