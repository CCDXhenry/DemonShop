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
local Info = require(script.Parent.ClientGameInfo)
local ClientMsg = require(script.Parent.ClientMsg)
local UIManager = require(script.Parent.UIManager)
local PermanentShopWindow = require(script.Parent.UIManager.PermanentShopWindow)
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
	UIManager.RegisterWindow(Config.WindowId.PermanentShop, {
		frameName = "PermanentShopWindow",
		isModal = true,
		modalContentRegions = { "PanelFrame" },
		openAnimation = "Scale",
		newWindow = function(frame: Frame, windowId: string, uiActions: any, launchParams: any)
			return PermanentShopWindow.new(frame, windowId, uiActions, launchParams)
		end,
	})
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
		local permBtn = center:FindFirstChild("PermanentShopButton")
		if permBtn and permBtn:IsA("GuiButton") then
			UIManager.FitMarkedRoot(permBtn)
			self.scope:Connect(permBtn.Activated:Connect(function(): ()
				UIManager.OpenWindow(Config.WindowId.PermanentShop)
			end))
		end
		local badgesFrame = center:FindFirstChild("ActivePermanentBadges")
		if badgesFrame then
			local function RefreshBadges(): ()
				local perm = Info.GetPermanentData()
				for _, itemId in Config.PermanentItemOrder do
					local badgeName = string.format("Badge_PERM%02d", itemId)
					local pill = badgesFrame:FindFirstChild(badgeName)
					if pill and pill:IsA("GuiObject") then
						local owned = Info.HasPermanentItem(itemId)
						pill.Visible = owned
						if owned and itemId == Config.PermanentItemId.StarterGearBox then
							local txt = pill:FindFirstChild("BadgeText")
							if txt and txt:IsA("TextLabel") then
								txt.Text = "T" .. tostring(perm.reviveTalismanStock)
							end
						end
						if owned then
							UIManager.FitMarkedRoot(pill)
						end
					end
				end
			end
			self.scope:Connect(ClientMsg.ConnectLocalPermanentDataChanged(RefreshBadges))
			RefreshBadges()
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
	self.quickCommand:Destroy()
	self.gui = nil
	self.quickCommandAllowed = false
end

return Manager
