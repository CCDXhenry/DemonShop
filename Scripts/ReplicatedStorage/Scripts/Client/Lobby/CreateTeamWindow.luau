-- 大厅建队弹窗控制器：配置队伍人数上限（1~4人）与仅好友加入开关，同步建队超时倒计时，确认建队或取消退出
--!strict
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local TranslationTool = require(ReplicatedStorage.Core.Scripts.Client.TranslationTool)
local Shared = ReplicatedStorage.Scripts.Shared
local Config = require(Shared.GameConfig)
local GameTexts = require(Shared.GameTexts)
local NetMsg = require(Shared.NetMsg)

local Client = script.Parent.Parent
local ClientGameInfo = require(Client.ClientGameInfo)
local UIManagerDir = Client.UIManager
local TextFitting = require(UIManagerDir.TextFitting)
local WindowBase = require(UIManagerDir.WindowBase)
local UIActions = require(UIManagerDir.UIActions)

type WindowBase = WindowBase.WindowBase
type UIActions = UIActions.UIActions

local StepButtonActiveColor = Color3.fromRGB(118, 68, 204)
local StepButtonDisabledColor = Color3.fromRGB(178, 168, 200)

local CreateTeamWindow = {}
setmetatable(CreateTeamWindow, WindowBase)
CreateTeamWindow.__index = CreateTeamWindow

export type CreateTeamWindow = WindowBase & {
	playerCount: number,
	isFriendsOnly: boolean,
	closeButton: ImageButton,
	createCountdownText: TextLabel?,
	playerCountText: TextLabel,
	addPlayerCountButton: ImageButton,
	addButtonImage: ImageLabel?,
	subtractPlayerCountButton: ImageButton,
	subtractButtonImage: ImageLabel?,
	friendsOnlyButton: ImageButton,
	friendsOnlySelectedImage: ImageLabel,
	createTeamButton: ImageButton,
}

local function RefreshPlayerCountText(self: CreateTeamWindow): ()
	self.playerCountText.Text = tostring(self.playerCount)
	TextFitting.FitTextLabel(self.playerCountText)

	local canSubtract = self.playerCount > Config.LobbyTeam.PlayerCountMin
	local canAdd = self.playerCount < Config.LobbyTeam.PlayerCountLimit
	self.subtractPlayerCountButton.Active = canSubtract
	self.addPlayerCountButton.Active = canAdd
	if self.subtractButtonImage then
		self.subtractButtonImage.BackgroundColor3 = if canSubtract then StepButtonActiveColor else StepButtonDisabledColor
	end
	if self.addButtonImage then
		self.addButtonImage.BackgroundColor3 = if canAdd then StepButtonActiveColor else StepButtonDisabledColor
	end
end

local function RefreshFriendsOnlyVisual(self: CreateTeamWindow): ()
	self.friendsOnlySelectedImage.Visible = self.isFriendsOnly
end

local function RefreshCreateCountdown(self: CreateTeamWindow, teamModel: Model): ()
	if not self.createCountdownText then
		return
	end
	local rawCountdown = teamModel:GetAttribute(Config.LobbyTeamAreaAttribute.Countdown)
	local seconds = if type(rawCountdown) == "number"
		then math.max(0, math.ceil(rawCountdown))
		else math.ceil(Config.LobbyTeam.CreateTeamTimeMax)
	TranslationTool.CustomAutoLocalizeTextLabel(
		self.createCountdownText,
		GameTexts.Lobby.LobbyCreateCountdown.source,
		GameTexts.Lobby.LobbyCreateCountdown.key,
		{ tostring(seconds) }
	)
	TextFitting.FitTextLabel(self.createCountdownText)
end

function CreateTeamWindow.new(frame: Frame, windowId: string, uiActions: UIActions): CreateTeamWindow
	local base = WindowBase.new(frame, windowId, uiActions, WindowBase.OpenAnimation.Scale)
	local self = setmetatable(base :: CreateTeamWindow, CreateTeamWindow)
	self.playerCount = Config.LobbyTeam.PlayerCountLimit
	self.isFriendsOnly = false
	local panel = frame:FindFirstChild("PanelFrame") or frame
	self.closeButton = panel:FindFirstChild("CloseButton", true) :: ImageButton
	local countdownNode = panel:FindFirstChild("CreateCountdownText", true)
	self.createCountdownText = if countdownNode and countdownNode:IsA("TextLabel") then countdownNode else nil
	self.playerCountText = panel:FindFirstChild("PlayerCountText", true) :: TextLabel
	self.addPlayerCountButton = panel:FindFirstChild("AddPlayerCountButton", true) :: ImageButton
	local addImg = self.addPlayerCountButton:FindFirstChild("ButtonImage", true)
	self.addButtonImage = if addImg and addImg:IsA("ImageLabel") then addImg else nil
	self.subtractPlayerCountButton = panel:FindFirstChild("SubtractPlayerCountButton", true) :: ImageButton
	local subImg = self.subtractPlayerCountButton:FindFirstChild("ButtonImage", true)
	self.subtractButtonImage = if subImg and subImg:IsA("ImageLabel") then subImg else nil
	self.friendsOnlyButton = panel:FindFirstChild("FriendsOnlyButton", true) :: ImageButton
	self.friendsOnlySelectedImage = self.friendsOnlyButton:FindFirstChild("SelectedImage", true) :: ImageLabel
	self.createTeamButton = panel:FindFirstChild("CreateTeamButton", true) :: ImageButton
	return self
end

function CreateTeamWindow.OnInit(self: CreateTeamWindow): ()
	WindowBase.OnInit(self)
	TextFitting.FitMarkedRoot(self.frame)
	RefreshPlayerCountText(self)
	RefreshFriendsOnlyVisual(self)

	local creatingIndex = ClientGameInfo.GetCreatingTeamIndex()
	if creatingIndex ~= nil then
		local yard = workspace:FindFirstChild("CyberpunkBackground")
		local teamZones = if yard then yard:FindFirstChild("TeamZones") else nil
		local teamModel = if teamZones then teamZones:FindFirstChild("TeamZone" .. tostring(creatingIndex)) else nil
		if teamModel and teamModel:IsA("Model") then
			RefreshCreateCountdown(self, teamModel)
			self.scope:Connect(teamModel:GetAttributeChangedSignal(Config.LobbyTeamAreaAttribute.Countdown):Connect(function(): ()
				RefreshCreateCountdown(self, teamModel)
			end))
		end
	end

	self.scope:Connect(self.closeButton.Activated:Connect(function(): ()
		self:Close()
	end))

	self.scope:Connect(self.addPlayerCountButton.Activated:Connect(function(): ()
		if self.playerCount < Config.LobbyTeam.PlayerCountLimit then
			self.playerCount += 1
			RefreshPlayerCountText(self)
		end
	end))

	self.scope:Connect(self.subtractPlayerCountButton.Activated:Connect(function(): ()
		if self.playerCount > Config.LobbyTeam.PlayerCountMin then
			self.playerCount -= 1
			RefreshPlayerCountText(self)
		end
	end))

	self.scope:Connect(self.friendsOnlyButton.Activated:Connect(function(): ()
		self.isFriendsOnly = not self.isFriendsOnly
		RefreshFriendsOnlyVisual(self)
	end))

	self.scope:Connect(self.createTeamButton.Activated:Connect(function(): ()
		local teamAreaIndex = ClientGameInfo.GetCreatingTeamIndex()
		if not teamAreaIndex then
			return
		end
		NetMsg.FireRequestCreateTeam(teamAreaIndex, self.playerCount, self.isFriendsOnly)
	end))
end

function CreateTeamWindow.OnClose(self: CreateTeamWindow): ()
	local teamAreaIndex = ClientGameInfo.GetCreatingTeamIndex()
	if teamAreaIndex ~= nil then
		ClientGameInfo.SetCreatingTeamIndex(nil)
		NetMsg.FireRequestCancelTeamCreation(teamAreaIndex)
	end
	WindowBase.OnClose(self)
end

return CreateTeamWindow
