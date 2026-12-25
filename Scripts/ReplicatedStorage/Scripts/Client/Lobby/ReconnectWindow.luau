-- 大厅断线重连模态弹窗控制器：暗紫赛博霓虹风格、三枚信息胶囊实时倒计时、查表失败兜底 Retry、X 与 No, thanks 等价放弃及超时自动清理
--!strict
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")

local NumberExtension = require(ReplicatedStorage.Core.Scripts.Shared.NumberExtension)
local TranslationTool = require(ReplicatedStorage.Core.Scripts.Client.TranslationTool)
local Shared = ReplicatedStorage.Scripts.Shared
local Config = require(Shared.GameConfig)
local GameTexts = require(Shared.GameTexts)
local NetMsg = require(Shared.NetMsg)
local ReconnectRules = require(Shared.ReconnectRules)

local Client = script.Parent.Parent
local UIManagerDir = Client.UIManager
local TextFitting = require(UIManagerDir.TextFitting)
local WindowBase = require(UIManagerDir.WindowBase)
local UIActions = require(UIManagerDir.UIActions)

type WindowBase = WindowBase.WindowBase
type UIActions = UIActions.UIActions

local TimerRefreshInterval = 0.25
local UrgentTimerThresholdSeconds = 60
local ShimmerPeriodSeconds = 3.2

local DefaultTimerBgColor = Color3.fromRGB(54, 30, 72)
local DefaultTimerStrokeColor = Color3.fromRGB(255, 184, 78)
local DefaultTimerTitleColor = Color3.fromRGB(255, 206, 134)
local DefaultTimerValueColor = Color3.fromRGB(255, 232, 168)

local UrgentTimerBgColor = Color3.fromRGB(92, 22, 38)
local UrgentTimerStrokeColor = Color3.fromRGB(255, 76, 104)
local UrgentTimerTitleColor = Color3.fromRGB(255, 148, 168)
local UrgentTimerValueColor = Color3.fromRGB(255, 224, 228)

local ReconnectWindow = {}
setmetatable(ReconnectWindow, WindowBase)
ReconnectWindow.__index = ReconnectWindow

local abandonSubmittingHandler: ((originAbsolutePos: Vector2?) -> ())? = nil

function ReconnectWindow.SetAbandonSubmittingHandler(handler: ((originAbsolutePos: Vector2?) -> ())?): ()
	abandonSubmittingHandler = handler
end

export type ReconnectWindow = WindowBase & {
	offer: Config.ReconnectOfferPayload?,
	busy: boolean,
	expireSent: boolean,
	isClosed: boolean,
	allowExternalClose: boolean,
	lastTimerRefreshAt: number,
	lastTimerText: string,
	isUrgentTimer: boolean,
	animStartClock: number,
	closeButton: GuiButton?,
	dayValueLabel: TextLabel?,
	coinsValueLabel: TextLabel?,
	timerValueLabel: TextLabel?,
	timerChip: Frame?,
	timerStroke: UIStroke?,
	timerTitleLabel: TextLabel?,
	panelFrame: GuiObject?,
	rejoinShimmer: UIGradient?,
	statusLabel: TextLabel?,
	rejoinButton: GuiButton?,
	rejoinButtonLabel: TextLabel?,
	abandonButton: GuiButton?,
}

local function ApplyTimerUrgentStyle(self: ReconnectWindow, urgent: boolean): ()
	if self.isUrgentTimer == urgent then
		return
	end
	self.isUrgentTimer = urgent
	if self.timerChip then
		self.timerChip.BackgroundColor3 = if urgent then UrgentTimerBgColor else DefaultTimerBgColor
	end
	if self.timerStroke then
		self.timerStroke.Color = if urgent then UrgentTimerStrokeColor else DefaultTimerStrokeColor
		if not urgent then
			self.timerStroke.Transparency = 0
		end
	end
	if self.timerTitleLabel then
		self.timerTitleLabel.TextColor3 = if urgent then UrgentTimerTitleColor else DefaultTimerTitleColor
	end
	if self.timerValueLabel then
		self.timerValueLabel.TextColor3 = if urgent then UrgentTimerValueColor else DefaultTimerValueColor
	end
end

local function SetButtonsInteractable(self: ReconnectWindow, enabled: boolean): ()
	if self.rejoinButton then
		self.rejoinButton.Interactable = enabled
		self.rejoinButton.Active = enabled
	end
	if self.abandonButton then
		self.abandonButton.Interactable = enabled
		self.abandonButton.Active = enabled
	end
	if self.closeButton then
		self.closeButton.Interactable = enabled
		self.closeButton.Active = enabled
	end
end

local function NotifyAbandonOrigin(self: ReconnectWindow): ()
	local handler = abandonSubmittingHandler
	if not handler then
		return
	end
	local originObj: GuiObject? = self.panelFrame
	local originPos: Vector2? = nil
	if originObj then
		originPos = originObj.AbsolutePosition + originObj.AbsoluteSize * 0.5
	end
	handler(originPos)
end

local function RefreshTimer(self: ReconnectWindow): ()
	local offer = self.offer
	if not offer or self.isClosed then
		return
	end
	local remaining = offer.expiresAt - os.time()
	if remaining <= 0 then
		ApplyTimerUrgentStyle(self, true)
		if self.timerValueLabel then
			local zeroText = ReconnectRules.FormatCountdown(0)
			if zeroText ~= self.lastTimerText then
				self.lastTimerText = zeroText
				local entry = GameTexts.Lobby.ReconnectTimerTag
				TranslationTool.CustomAutoLocalizeTextLabel(self.timerValueLabel, entry.source, entry.key, { zeroText })
				TextFitting.FitTextLabel(self.timerValueLabel)
			end
		end
		if not self.expireSent and not self.busy then
			self.expireSent = true
			self.busy = true
			SetButtonsInteractable(self, false)
			NotifyAbandonOrigin(self)
			NetMsg.FireRequestAbandonReconnect(offer.matchId, true)
		end
		return
	end
	ApplyTimerUrgentStyle(self, remaining < UrgentTimerThresholdSeconds)
	local formatted = ReconnectRules.FormatCountdown(remaining)
	if formatted ~= self.lastTimerText and self.timerValueLabel then
		self.lastTimerText = formatted
		local entry = GameTexts.Lobby.ReconnectTimerTag
		TranslationTool.CustomAutoLocalizeTextLabel(self.timerValueLabel, entry.source, entry.key, { formatted })
		TextFitting.FitTextLabel(self.timerValueLabel)
	end
end

local function ShowStatus(self: ReconnectWindow, entry: GameTexts.Entry?): ()
	local label = self.statusLabel
	if not label then
		return
	end
	if not entry then
		label.Text = ""
		label.Visible = false
		return
	end
	label.Visible = true
	TranslationTool.CustomAutoLocalizeTextLabel(label, entry.source, entry.key)
	TextFitting.FitTextLabel(label)
end

local function ApplyOfferToView(self: ReconnectWindow, offer: Config.ReconnectOfferPayload): ()
	self.offer = offer
	self.expireSent = false
	self.lastTimerText = ""
	if self.dayValueLabel then
		local entry = GameTexts.Lobby.ReconnectDayTag
		TranslationTool.CustomAutoLocalizeTextLabel(self.dayValueLabel, entry.source, entry.key, { tostring(math.max(1, math.floor(offer.dayIndex))) })
		TextFitting.FitTextLabel(self.dayValueLabel)
	end
	if self.coinsValueLabel then
		local entry = GameTexts.Lobby.ReconnectCoinsTag
		local formattedCoins = NumberExtension.FormatBigNumberAA(math.max(0, math.floor(offer.coins)))
		TranslationTool.CustomAutoLocalizeTextLabel(self.coinsValueLabel, entry.source, entry.key, { formattedCoins })
		TextFitting.FitTextLabel(self.coinsValueLabel)
	end
	if self.rejoinButtonLabel then
		local btnEntry = if offer.lookupFailed
			then GameTexts.Lobby.ReconnectRetryButton
			else GameTexts.Lobby.ReconnectRejoinButton
		TranslationTool.CustomAutoLocalizeTextLabel(self.rejoinButtonLabel, btnEntry.source, btnEntry.key)
		TextFitting.FitTextLabel(self.rejoinButtonLabel)
	end
	if offer.lookupFailed then
		ShowStatus(self, GameTexts.Lobby.ReconnectLookupFailed)
	else
		ShowStatus(self, nil)
	end
	RefreshTimer(self)
end

local function ForceClose(self: ReconnectWindow): ()
	self.allowExternalClose = true
	self:Close()
end

local function SubmitAbandon(self: ReconnectWindow): ()
	local offer = self.offer
	if not offer or self.busy or self.isClosed then
		return
	end
	self.busy = true
	SetButtonsInteractable(self, false)
	NotifyAbandonOrigin(self)
	NetMsg.FireRequestAbandonReconnect(offer.matchId, false)
end

local function SubmitAccept(self: ReconnectWindow): ()
	local offer = self.offer
	if not offer or self.busy or self.isClosed then
		return
	end
	self.busy = true
	SetButtonsInteractable(self, false)
	ShowStatus(self, GameTexts.Lobby.ReconnectJoining)
	NetMsg.FireRequestAcceptReconnect(offer.matchId)
end

function ReconnectWindow.new(
	frame: Frame,
	windowId: string,
	uiActions: UIActions,
	initialOffer: Config.ReconnectOfferPayload?
): ReconnectWindow
	local base = WindowBase.new(frame, windowId, uiActions, WindowBase.OpenAnimation.Scale)
	local self = setmetatable(base :: ReconnectWindow, ReconnectWindow)
	self.offer = initialOffer
	self.busy = false
	self.expireSent = false
	self.isClosed = false
	self.allowExternalClose = false
	self.lastTimerRefreshAt = 0
	self.lastTimerText = ""
	self.isUrgentTimer = false
	self.animStartClock = os.clock()

	local panel = frame:FindFirstChild("PanelFrame") or frame
	self.panelFrame = if panel:IsA("GuiObject") then panel else nil
	local closeInst = frame:FindFirstChild("CloseButton", true)
	self.closeButton = if closeInst and closeInst:IsA("GuiButton") then closeInst else nil
	local dayInst = panel:FindFirstChild("DayValueLabel", true)
	self.dayValueLabel = if dayInst and dayInst:IsA("TextLabel") then dayInst else nil
	local coinsInst = panel:FindFirstChild("CoinsValueLabel", true)
	self.coinsValueLabel = if coinsInst and coinsInst:IsA("TextLabel") then coinsInst else nil
	local timerInst = panel:FindFirstChild("TimerValueLabel", true)
	self.timerValueLabel = if timerInst and timerInst:IsA("TextLabel") then timerInst else nil
	local timerChipInst = panel:FindFirstChild("TimerChip", true)
	self.timerChip = if timerChipInst and timerChipInst:IsA("Frame") then timerChipInst else nil
	local timerStrokeInst = if self.timerChip then self.timerChip:FindFirstChildOfClass("UIStroke") else nil
	self.timerStroke = if timerStrokeInst and timerStrokeInst:IsA("UIStroke") then timerStrokeInst else nil
	local timerTitleInst = if self.timerChip then self.timerChip:FindFirstChild("TimerTitleLabel", true) else nil
	self.timerTitleLabel = if timerTitleInst and timerTitleInst:IsA("TextLabel") then timerTitleInst else nil
	local rejoinShimmerInst = panel:FindFirstChild("RejoinShimmerGradient", true)
	self.rejoinShimmer = if rejoinShimmerInst and rejoinShimmerInst:IsA("UIGradient") then rejoinShimmerInst else nil
	local statusInst = panel:FindFirstChild("StatusLabel", true)
	self.statusLabel = if statusInst and statusInst:IsA("TextLabel") then statusInst else nil
	local rejoinInst = panel:FindFirstChild("RejoinButton", true)
	self.rejoinButton = if rejoinInst and rejoinInst:IsA("GuiButton") then rejoinInst else nil
	local rejoinLabelInst = if rejoinInst then rejoinInst:FindFirstChild("ButtonLabel", true) else nil
	self.rejoinButtonLabel = if rejoinLabelInst and rejoinLabelInst:IsA("TextLabel") then rejoinLabelInst else nil
	local abandonInst = panel:FindFirstChild("AbandonButton", true)
	self.abandonButton = if abandonInst and abandonInst:IsA("GuiButton") then abandonInst else nil

	return self
end

function ReconnectWindow.OnInit(self: ReconnectWindow): ()
	WindowBase.OnInit(self)
	TextFitting.FitMarkedRoot(self.frame)

	if self.offer then
		ApplyOfferToView(self, self.offer)
	end

	if self.rejoinButton then
		self.scope:Connect(self.rejoinButton.Activated:Connect(function(): ()
			SubmitAccept(self)
		end))
	end
	if self.abandonButton then
		self.scope:Connect(self.abandonButton.Activated:Connect(function(): ()
			SubmitAbandon(self)
		end))
	end
	-- 右上角 X 与底部 No, thanks 行为完全等价：均发送放弃本局请求
	if self.closeButton then
		self.scope:Connect(self.closeButton.Activated:Connect(function(): ()
			SubmitAbandon(self)
		end))
	end

	self.scope:Connect(NetMsg.ConnectNotifyReconnectOffer(function(updatedOffer: Config.ReconnectOfferPayload): ()
		if self.isClosed then
			return
		end
		ApplyOfferToView(self, updatedOffer)
		if not self.busy then
			SetButtonsInteractable(self, true)
		end
	end))

	self.scope:Connect(NetMsg.ConnectNotifyReconnectResult(function(result: Config.ReconnectResultPayload): ()
		if self.isClosed then
			return
		end
		if result.closeWindow then
			ForceClose(self)
			return
		end
		if result.action == "Accept" and result.ok then
			ShowStatus(self, GameTexts.Lobby.ReconnectJoining)
			return
		end
		self.busy = false
		SetButtonsInteractable(self, true)
		if result.errorCode == "LookupFailed" then
			ShowStatus(self, GameTexts.Lobby.ReconnectLookupFailed)
		elseif result.errorCode == "TeleportFailed" or result.errorCode == "StudioSkipped" then
			ShowStatus(self, GameTexts.Lobby.ReconnectTeleportFailed)
		end
	end))

	self.scope:Connect(RunService.Heartbeat:Connect(function(): ()
		if self.isClosed then
			return
		end
		local now = os.clock()
		local elapsed = now - self.animStartClock
		-- 周期扫光微动效：主按钮柔和扫过
		if self.rejoinShimmer then
			local phase = ((elapsed + ShimmerPeriodSeconds * 0.5) % ShimmerPeriodSeconds) / ShimmerPeriodSeconds
			local sweep = if phase < 0.40 then -1.2 + (phase / 0.40) * 2.4 else 1.2
			self.rejoinShimmer.Offset = Vector2.new(sweep, 0)
		end
		-- 倒计时 <60s 紧急态柔和边框脉冲警示
		if self.isUrgentTimer and self.timerStroke then
			self.timerStroke.Transparency = 0.225 - 0.225 * math.cos(elapsed * math.pi * 2.6)
		end
		if now - self.lastTimerRefreshAt < TimerRefreshInterval then
			return
		end
		self.lastTimerRefreshAt = now
		RefreshTimer(self)
	end))
end

function ReconnectWindow.OnClose(self: ReconnectWindow): ()
	self.isClosed = true
	WindowBase.OnClose(self)
end

return ReconnectWindow
