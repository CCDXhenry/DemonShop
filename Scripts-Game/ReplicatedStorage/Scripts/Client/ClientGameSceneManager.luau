-- 游戏场景客户端独占总控：装配局内工具栏、快捷调试、加工玩法、血条与等待队友横幅
--!strict
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local Players = game:GetService("Players")
local RunService = game:GetService("RunService")
local TranslationTool = require(ReplicatedStorage.Core.Scripts.Client.TranslationTool)
local Shared = ReplicatedStorage.Scripts.Shared
local QuickCommandNet = require(Shared.QuickCommandNet)
local OpeningNet = require(Shared.OpeningNet)
local Config = require(Shared.GameConfig)
local GameTexts = require(Shared.GameTexts)
local Lifecycle = require(Shared.LifecycleTool)
local Processing = require(script.Parent.ClientProcessingManager)
local Toolbar = require(script.Parent.ClientToolbar)
local QuickCommandView = require(script.Parent.QuickCommandView)
local PlayerHealthBarView = require(script.Parent.PlayerHealthBarView)
local PassiveBuffHudView = require(script.Parent.PassiveBuffHudView)
local CarryStackHudView = require(script.Parent.CarryStackHudView)
local UIManager = require(script.Parent.UIManager)
local PermanentDisplayStandController = require(script.Parent.UIManager.PermanentDisplayStandController)
local SettlementWindow = require(script.Parent.Horror.SettlementWindow)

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
		passiveBuffs: PassiveBuffHudView.View?,
		carryStack: CarryStackHudView.View?,
		displayStands: PermanentDisplayStandController.Controller?,
		quickCommandAllowed: boolean,
		stopOpening: (() -> ())?,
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
		passiveBuffs = nil,
		carryStack = nil,
		displayStands = nil,
		quickCommandAllowed = false,
		stopOpening = nil,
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
	if self.gui ~= nil then
		return
	end
	self.gui = gui
	UIManager.RegisterWindow(Config.WindowId.Settlement, {
		frameName = "SettlementWindow",
		isModal = true,
		containsModalPoint = function(): boolean
			return true
		end,
		openAnimation = "Scale",
		newWindow = function(frame: Frame, windowId: string, uiActions: any)
			return SettlementWindow.new(frame, windowId, uiActions)
		end,
	})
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
	local passiveBuffs = PassiveBuffHudView.new()
	self.passiveBuffs = passiveBuffs
	passiveBuffs:Init(gui)
	local carryStack = CarryStackHudView.new()
	self.carryStack = carryStack
	carryStack:Init(gui)
	local displayStands = PermanentDisplayStandController.new()
	self.displayStands = displayStands
	displayStands:Init()
	self.scope:Connect(RunService.Heartbeat:Connect(function(dt: number): ()
		local activeProcessing = self.processing
		if self.toolbar then
			self.toolbar:SetWeaponGuideActive(activeProcessing ~= nil and activeProcessing:IsWeaponEquipGuideActive())
		end
		local isLocalPainting = activeProcessing ~= nil and activeProcessing.paintId ~= nil
		local isWallRitualActive = activeProcessing ~= nil
			and activeProcessing.horror ~= nil
			and activeProcessing.horror.wallRitual.locked
		local isHorrorSuppressed = activeProcessing ~= nil and activeProcessing.ui:IsHorrorSuppressed()
		local activePassiveBuffs = self.passiveBuffs
		if activePassiveBuffs then
			activePassiveBuffs:SetSuppressed(isLocalPainting or isHorrorSuppressed)
		end
		local activeCarryStack = self.carryStack
		if activeCarryStack then
			activeCarryStack:SetSuppressed(isLocalPainting or isHorrorSuppressed)
		end
		local activeBars = self.healthBars
		if not activeBars then
			return
		end
		activeBars:Update(dt, isLocalPainting or isWallRitualActive)
	end))

	local ok, result = pcall(function()
		return (require(script.Parent.OpeningFilm) :: (ScreenGui) -> () -> ())(gui)
	end)
	if ok then
		self.stopOpening = result
	else
		warn("[Opening] startup", result)
		OpeningNet.FireFinishOpening()
	end
	local center = gui:FindFirstChild("CenterFrame")
	if center then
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
	if self.stopOpening then self.stopOpening() end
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
	if self.passiveBuffs then
		self.passiveBuffs:Destroy()
		self.passiveBuffs = nil
	end
	if self.carryStack then
		self.carryStack:Destroy()
		self.carryStack = nil
	end
	if self.displayStands then
		self.displayStands:Destroy()
		self.displayStands = nil
	end
	self.quickCommand:Destroy()
	self.gui = nil
	self.quickCommandAllowed = false
end

return Manager
