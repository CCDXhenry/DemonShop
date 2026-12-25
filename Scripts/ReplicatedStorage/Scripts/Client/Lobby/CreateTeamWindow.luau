-- 大厅建队弹窗控制器：参考图双章节+仅好友滑动开关+4档人数卡点击即建队+实时玩家头像+底部平滑倒计时条与离开按钮
--!strict
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")
local TweenService = game:GetService("TweenService")
local UserInputService = game:GetService("UserInputService")

local Shared = ReplicatedStorage.Scripts.Shared
local Config = require(Shared.GameConfig)
local NetMsg = require(Shared.NetMsg)

local Client = script.Parent.Parent
local ClientGameInfo = require(Client.ClientGameInfo)
local UIManagerDir = Client.UIManager
local TextFitting = require(UIManagerDir.TextFitting)
local WindowBase = require(UIManagerDir.WindowBase)
local UIActions = require(UIManagerDir.UIActions)

type WindowBase = WindowBase.WindowBase
type UIActions = UIActions.UIActions

local FriendsToggleTweenInfo = TweenInfo.new(0.18, Enum.EasingStyle.Quad, Enum.EasingDirection.Out)
local FriendsOffBgColor = Color3.fromRGB(54, 84, 172)
local FriendsOnBgColor = Color3.fromRGB(48, 152, 255)
local FriendsOffTrackColor = Color3.fromRGB(20, 16, 40)
local FriendsOnTrackColor = Color3.fromRGB(16, 62, 128)
local ToggleKnobOffPos = UDim2.new(0, 5, 0.5, 0)
local ToggleKnobOnPos = UDim2.new(0, 49, 0.5, 0)

local CountdownNormalColor = Color3.fromRGB(255, 188, 48)
local CountdownWarningColor = Color3.fromRGB(245, 68, 86)
local CountdownWarningThreshold = 5

local CreateTeamWindow = {}
setmetatable(CreateTeamWindow, WindowBase)
CreateTeamWindow.__index = CreateTeamWindow

type SizeCardEntry = {
	playerCount: number,
	button: ImageButton,
	avatarImage: ImageLabel?,
}

export type CreateTeamWindow = WindowBase & {
	isFriendsOnly: boolean,
	requestSubmitted: boolean,
	isClosed: boolean,
	friendsOnlyButton: ImageButton,
	friendsOnlyBg: ImageLabel?,
	toggleTrack: Frame?,
	toggleKnob: Frame?,
	friendsToggleTweens: { Tween },
	sizeCards: { SizeCardEntry },
	countdownBarFill: Frame?,
	countdownSyncedValue: number,
	countdownSyncedAt: number,
	countdownMaxTime: number,
	countdownIsWarning: boolean?,
	leaveButton: ImageButton,
}

local function CancelFriendsTweens(self: CreateTeamWindow): ()
	for _, tween in self.friendsToggleTweens do
		tween:Cancel()
	end
	table.clear(self.friendsToggleTweens)
end

local function ApplyFriendsOnlyVisual(self: CreateTeamWindow, animate: boolean): ()
	CancelFriendsTweens(self)
	local targetKnobPos = if self.isFriendsOnly then ToggleKnobOnPos else ToggleKnobOffPos
	local targetBgColor = if self.isFriendsOnly then FriendsOnBgColor else FriendsOffBgColor
	local targetTrackColor = if self.isFriendsOnly then FriendsOnTrackColor else FriendsOffTrackColor

	if not animate then
		if self.toggleKnob then
			self.toggleKnob.Position = targetKnobPos
		end
		if self.friendsOnlyBg then
			self.friendsOnlyBg.BackgroundColor3 = targetBgColor
		end
		if self.toggleTrack then
			self.toggleTrack.BackgroundColor3 = targetTrackColor
		end
		return
	end

	if self.toggleKnob then
		local t = TweenService:Create(self.toggleKnob, FriendsToggleTweenInfo, { Position = targetKnobPos })
		table.insert(self.friendsToggleTweens, t)
		self.scope:Play(t)
	end
	if self.friendsOnlyBg then
		local t = TweenService:Create(self.friendsOnlyBg, FriendsToggleTweenInfo, { BackgroundColor3 = targetBgColor })
		table.insert(self.friendsToggleTweens, t)
		self.scope:Play(t)
	end
	if self.toggleTrack then
		local t = TweenService:Create(self.toggleTrack, FriendsToggleTweenInfo, { BackgroundColor3 = targetTrackColor })
		table.insert(self.friendsToggleTweens, t)
		self.scope:Play(t)
	end
end

local function SyncCountdownFromModel(self: CreateTeamWindow, teamModel: Model): ()
	local rawCountdown = teamModel:GetAttribute(Config.LobbyTeamAreaAttribute.Countdown)
	local seconds = if type(rawCountdown) == "number"
		then math.max(0, rawCountdown)
		else Config.LobbyTeam.CreateTeamTimeMax
	self.countdownSyncedValue = seconds
	self.countdownSyncedAt = os.clock()
end

local function UpdateCountdownBar(self: CreateTeamWindow): ()
	local fill = self.countdownBarFill
	if not fill then
		return
	end
	local elapsed = math.max(0, os.clock() - self.countdownSyncedAt)
	local remaining = math.max(0, self.countdownSyncedValue - elapsed)
	local ratio = math.clamp(remaining / math.max(1, self.countdownMaxTime), 0, 1)
	fill.Size = UDim2.new(ratio, 0, 1, 0)

	local isWarning = remaining <= CountdownWarningThreshold
	if self.countdownIsWarning ~= isWarning then
		self.countdownIsWarning = isWarning
		fill.BackgroundColor3 = if isWarning then CountdownWarningColor else CountdownNormalColor
	end
end

local function LoadLocalPlayerAvatar(self: CreateTeamWindow): ()
	local localPlayer = Players.LocalPlayer
	if not localPlayer then
		return
	end
	self.scope:Spawn(function(): ()
		local ok, content, isReady = pcall(function(): (string, boolean)
			return Players:GetUserThumbnailAsync(
				localPlayer.UserId,
				Enum.ThumbnailType.HeadShot,
				Enum.ThumbnailSize.Size150x150
			)
		end)
		if self.isClosed or not self.frame.Parent then
			return
		end
		if not ok or type(content) ~= "string" or content == "" then
			return
		end
		if not isReady then
			-- Roblox 头像尚未完全就绪时仍赋予返回的 content URL，引擎会自动加载完成
		end
		for _, entry in self.sizeCards do
			if entry.avatarImage and entry.avatarImage.Parent then
				entry.avatarImage.Image = content
			end
		end
	end)
end

function CreateTeamWindow.new(frame: Frame, windowId: string, uiActions: UIActions): CreateTeamWindow
	local base = WindowBase.new(frame, windowId, uiActions, WindowBase.OpenAnimation.Scale)
	local self = setmetatable(base :: CreateTeamWindow, CreateTeamWindow)
	self.isFriendsOnly = false
	self.requestSubmitted = false
	self.isClosed = false
	self.friendsToggleTweens = {}
	self.sizeCards = {}
	self.countdownMaxTime = Config.LobbyTeam.CreateTeamTimeMax
	self.countdownSyncedValue = Config.LobbyTeam.CreateTeamTimeMax
	self.countdownSyncedAt = os.clock()
	self.countdownIsWarning = nil

	local panel = frame:FindFirstChild("PanelFrame") or frame

	local friendsBtn = panel:FindFirstChild("FriendsOnlyButton", true) :: ImageButton
	self.friendsOnlyButton = friendsBtn
	local friendsBg = friendsBtn:FindFirstChild("ButtonImage", true)
	self.friendsOnlyBg = if friendsBg and friendsBg:IsA("ImageLabel") then friendsBg else nil
	local track = friendsBtn:FindFirstChild("ToggleTrack", true)
	self.toggleTrack = if track and track:IsA("Frame") then track else nil
	local knob = friendsBtn:FindFirstChild("ToggleKnob", true)
	self.toggleKnob = if knob and knob:IsA("Frame") then knob else nil

	local sizeRow = panel:FindFirstChild("TeamSizeRow", true)
	if sizeRow then
		for count = Config.LobbyTeam.PlayerCountMin, Config.LobbyTeam.PlayerCountLimit do
			local card = sizeRow:FindFirstChild("SizeCard_" .. tostring(count))
			if card and card:IsA("ImageButton") then
				local attrCount = card:GetAttribute("PlayerCount")
				local resolvedCount = if type(attrCount) == "number" then attrCount else count
				local avatarInst = card:FindFirstChild("AvatarImage", true)
				local avatarImage = if avatarInst and avatarInst:IsA("ImageLabel") then avatarInst else nil
				table.insert(self.sizeCards, {
					playerCount = resolvedCount,
					button = card,
					avatarImage = avatarImage,
				})
			end
		end
	end

	local fillInst = panel:FindFirstChild("CountdownBarFill", true)
	self.countdownBarFill = if fillInst and fillInst:IsA("Frame") then fillInst else nil

	self.leaveButton = frame:FindFirstChild("LeaveButton", true) :: ImageButton
	return self
end

function CreateTeamWindow.OnInit(self: CreateTeamWindow): ()
	WindowBase.OnInit(self)
	TextFitting.FitMarkedRoot(self.frame)
	ApplyFriendsOnlyVisual(self, false)

	local creatingIndex = ClientGameInfo.GetCreatingTeamIndex()
	if creatingIndex ~= nil then
		local yard = workspace:FindFirstChild("CyberpunkBackground")
		local teamZones = if yard then yard:FindFirstChild("TeamZones") else nil
		local teamModel = if teamZones then teamZones:FindFirstChild("TeamZone" .. tostring(creatingIndex)) else nil
		if teamModel and teamModel:IsA("Model") then
			SyncCountdownFromModel(self, teamModel)
			self.scope:Connect(teamModel:GetAttributeChangedSignal(Config.LobbyTeamAreaAttribute.Countdown):Connect(function(): ()
				SyncCountdownFromModel(self, teamModel)
			end))
		end
	end

	UpdateCountdownBar(self)
	self.scope:Connect(RunService.RenderStepped:Connect(function(): ()
		UpdateCountdownBar(self)
	end))

	LoadLocalPlayerAvatar(self)

	self.scope:Connect(self.friendsOnlyButton.Activated:Connect(function(): ()
		self.isFriendsOnly = not self.isFriendsOnly
		ApplyFriendsOnlyVisual(self, true)
	end))

	for _, entry in self.sizeCards do
		self.scope:Connect(entry.button.Activated:Connect(function(): ()
			if self.requestSubmitted then
				return
			end
			local teamAreaIndex = ClientGameInfo.GetCreatingTeamIndex()
			if not teamAreaIndex then
				return
			end
			self.requestSubmitted = true
			NetMsg.FireRequestCreateTeam(teamAreaIndex, entry.playerCount, self.isFriendsOnly)
		end))
	end

	self.scope:Connect(self.leaveButton.Activated:Connect(function(): ()
		self:Close()
	end))

	self.scope:Connect(UserInputService.InputBegan:Connect(function(input: InputObject, gameProcessed: boolean): ()
		if gameProcessed or UserInputService:GetFocusedTextBox() ~= nil then
			return
		end
		if input.KeyCode == Enum.KeyCode.X and not self.isClosed then
			self:Close()
		end
	end))
end

function CreateTeamWindow.OnClose(self: CreateTeamWindow): ()
	self.isClosed = true
	CancelFriendsTweens(self)
	local teamAreaIndex = ClientGameInfo.GetCreatingTeamIndex()
	if teamAreaIndex ~= nil then
		ClientGameInfo.SetCreatingTeamIndex(nil)
		NetMsg.FireRequestCancelTeamCreation(teamAreaIndex)
	end
	WindowBase.OnClose(self)
end

return CreateTeamWindow
