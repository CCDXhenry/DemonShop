-- 大厅建队弹窗控制器：配置队伍人数上限（1~4人）与仅好友加入开关，确认建队或取消退出
--!strict
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local Shared = ReplicatedStorage.Scripts.Shared
local Config = require(Shared.GameConfig)
local NetMsg = require(Shared.NetMsg)

local Client = script.Parent.Parent
local ClientGameInfo = require(Client.ClientGameInfo)
local UIManagerDir = Client.UIManager
local WindowBase = require(UIManagerDir.WindowBase)
local UIActions = require(UIManagerDir.UIActions)

type WindowBase = WindowBase.WindowBase
type UIActions = UIActions.UIActions

local CreateTeamWindow = {}
setmetatable(CreateTeamWindow, WindowBase)
CreateTeamWindow.__index = CreateTeamWindow

export type CreateTeamWindow = WindowBase & {
	playerCount: number,
	isFriendsOnly: boolean,
	closeButton: ImageButton,
	playerCountText: TextLabel,
	addPlayerCountButton: ImageButton,
	subtractPlayerCountButton: ImageButton,
	friendsOnlyButton: ImageButton,
	friendsOnlySelectedImage: ImageLabel,
	createTeamButton: ImageButton,
}

local function RefreshPlayerCountText(self: CreateTeamWindow): ()
	self.playerCountText.Text = tostring(self.playerCount)
end

local function RefreshFriendsOnlyVisual(self: CreateTeamWindow): ()
	self.friendsOnlySelectedImage.Visible = self.isFriendsOnly
end

function CreateTeamWindow.new(frame: Frame, windowId: string, uiActions: UIActions): CreateTeamWindow
	local base = WindowBase.new(frame, windowId, uiActions, WindowBase.OpenAnimation.Scale)
	local self = setmetatable(base :: CreateTeamWindow, CreateTeamWindow)
	self.playerCount = Config.LobbyTeam.PlayerCountLimit
	self.isFriendsOnly = false
	local panel = frame:FindFirstChild("PanelFrame") or frame
	self.closeButton = panel:FindFirstChild("CloseButton", true) :: ImageButton
	self.playerCountText = panel:FindFirstChild("PlayerCountText", true) :: TextLabel
	self.addPlayerCountButton = panel:FindFirstChild("AddPlayerCountButton", true) :: ImageButton
	self.subtractPlayerCountButton = panel:FindFirstChild("SubtractPlayerCountButton", true) :: ImageButton
	self.friendsOnlyButton = panel:FindFirstChild("FriendsOnlyButton", true) :: ImageButton
	self.friendsOnlySelectedImage = self.friendsOnlyButton:FindFirstChild("SelectedImage", true) :: ImageLabel
	self.createTeamButton = panel:FindFirstChild("CreateTeamButton", true) :: ImageButton
	return self
end

function CreateTeamWindow.OnInit(self: CreateTeamWindow): ()
	WindowBase.OnInit(self)
	RefreshPlayerCountText(self)
	RefreshFriendsOnlyVisual(self)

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
