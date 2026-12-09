-- 游戏场景客户端独占总控：装配局内工具栏、快捷调试、加工玩法、血条与返回大厅/等待横幅交互
--!strict
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local Players = game:GetService("Players")
local RunService = game:GetService("RunService")
local TranslationTool = require(ReplicatedStorage.Core.Scripts.Client.TranslationTool)
local Shared = ReplicatedStorage.Scripts.Shared
local Net = require(Shared.NetMsg)
local QuickCommandNet = require(Shared.QuickCommandNet)
local Config = require(Shared.GameConfig)
local GameTexts = require(Shared.GameTexts)
local Lifecycle = require(Shared.LifecycleTool)
local UIManager = require(script.Parent.UIManager)
local Processing = require(script.Parent.ClientProcessingManager)
local Toolbar = require(script.Parent.ClientToolbar)
local QuickCommandView = require(script.Parent.QuickCommandView)
local PlayerHealthBarView = require(script.Parent.PlayerHealthBarView)

local Manager = {}
Manager.__index = Manager

export type Manager = typeof(setmetatable(
	{} :: {
		scope: Lifecycle.Lifecycle,
		gui: ScreenGui?,
		processing: Processing.Client?,
		toolbar: Toolbar.Controller?,
		quickCommand: QuickCommandView.View,
		healthBars: PlayerHealthBarView.View?,
		quickCommandAllowed: boolean,
	},
	Manager
))

function Manager.new(): Manager
	return setmetatable({
		scope = Lifecycle.new(),
		gui = nil,
		processing = nil,
		toolbar = nil,
		quickCommand = QuickCommandView.new(),
		healthBars = nil,
		quickCommandAllowed = false,
	}, Manager)
end

function Manager.Init(self: Manager): ()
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
end

function Manager.Start(self: Manager, gui: ScreenGui): ()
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

	local center = gui:FindFirstChild("CenterFrame")
	if center then
		local returnButton = center:FindFirstChild("ReturnLobbyButton")
		if returnButton and returnButton:IsA("GuiButton") then
			local lastReturnAt = -math.huge
			self.scope:Connect(returnButton.Activated:Connect(function(): ()
				local now = os.clock()
				if now - lastReturnAt < 2 then
					return
				end
				lastReturnAt = now
				Net.FireRequestReturnToLobby()
				UIManager.GetGameScreenGuiManager():SetText("NoticeText", { textId = "GameReturningToLobby" })
			end))
		end

		local waitingBanner = center:FindFirstChild("WaitingTeamBanner")
		local bannerLabel = if waitingBanner then waitingBanner:FindFirstChild("BannerText", true) else nil
		if waitingBanner and waitingBanner:IsA("GuiObject") then
			local function RefreshWaitingBanner(): ()
				local state = workspace:GetAttribute(Config.GameAttribute.GamePlayState)
				local waiting = state == nil or state == Config.GamePlayState.WaitingForPlayers
				waitingBanner.Visible = waiting
				if waiting and bannerLabel and bannerLabel:IsA("TextLabel") then
					local expected = workspace:GetAttribute("ExpectedStartPlayerCount")
					local expectedCount = if type(expected) == "number" and expected >= 1 then math.floor(expected) else 1
					local currentCount = math.min(#Players:GetPlayers(), expectedCount)
					TranslationTool.CustomAutoLocalizeTextLabel(
						bannerLabel,
						GameTexts.Lobby.GameWaitingForTeam.source,
						GameTexts.Lobby.GameWaitingForTeam.key,
						{ tostring(currentCount), tostring(expectedCount) }
					)
				end
			end
			self.scope:Connect(workspace:GetAttributeChangedSignal(Config.GameAttribute.GamePlayState):Connect(RefreshWaitingBanner))
			self.scope:Connect(workspace:GetAttributeChangedSignal("ExpectedStartPlayerCount"):Connect(RefreshWaitingBanner))
			self.scope:Connect(Players.PlayerAdded:Connect(RefreshWaitingBanner))
			self.scope:Connect(Players.PlayerRemoving:Connect(RefreshWaitingBanner))
			RefreshWaitingBanner()
		end
	end
end

function Manager.Destroy(self: Manager): ()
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
end

return Manager
