-- 大厅组队区客户端表现管理器：同步三色指示灯、头顶人数/倒计时/仅好友看板及视口缩放
--!strict
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")

local TranslationTool = require(ReplicatedStorage.Core.Scripts.Client.TranslationTool)
local Shared = ReplicatedStorage.Scripts.Shared
local Config = require(Shared.GameConfig)
local GameTexts = require(Shared.GameTexts)
local LobbyRules = require(Shared.LobbyTeamRules)
local LifecycleTool = require(Shared.LifecycleTool)
local ClientGameInfo = require(script.Parent.Parent.ClientGameInfo)

local attr = Config.LobbyTeamAreaAttribute

local LightVisibleTransparency = 0.2
local LightHiddenTransparency = 1
local EnterableTextColor = Color3.fromRGB(98, 255, 134)
local BlockedTextColor = Color3.fromRGB(255, 92, 92)

type TeamAreaView = {
	index: number,
	model: Model,
	gui: BillboardGui,
	teamFrame: Frame,
	uiScale: UIScale,
	stateText: TextLabel,
	playerCountText: TextLabel,
	friendsOnlyText: TextLabel,
	greenLight: BasePart,
	yellowLight: BasePart,
	redLight: BasePart,
}

local Manager = {}
Manager.__index = Manager

export type Manager = typeof(setmetatable({} :: {
	scope: LifecycleTool.Lifecycle?,
	areas: { TeamAreaView },
}, Manager))

local function GetNumberAttribute(model: Model, name: string): number
	local value = model:GetAttribute(name)
	return if type(value) == "number" then value else 0
end

local function GetBooleanAttribute(model: Model, name: string): boolean
	return model:GetAttribute(name) == true
end

local function IsAreaEnterableForLocalPlayer(area: TeamAreaView): boolean
	local state = GetNumberAttribute(area.model, attr.State)
	local playerCount = GetNumberAttribute(area.model, attr.PlayerCount)
	local playerCountLimit = GetNumberAttribute(area.model, attr.PlayerCountLimit)
	local isCreator = ClientGameInfo.GetCreatingTeamIndex() == area.index
	return LobbyRules.IsTeamAreaEnterable(state, playerCount, playerCountLimit, isCreator)
end

local function RefreshAreaStateText(area: TeamAreaView): ()
	local state = GetNumberAttribute(area.model, attr.State)
	if state == Config.LobbyTeamAreaState.WaitingToCreateTeam then
		TranslationTool.CustomAutoLocalizeTextLabel(area.stateText, GameTexts.Lobby.LobbyWaitingForPlayers.source)
	elseif state == Config.LobbyTeamAreaState.CreatingTeam then
		TranslationTool.CustomAutoLocalizeTextLabel(area.stateText, GameTexts.Lobby.LobbyCreatingTeam.source)
	elseif state == Config.LobbyTeamAreaState.WaitingToStart then
		local countdown = math.max(0, math.ceil(GetNumberAttribute(area.model, attr.Countdown)))
		TranslationTool.CustomAutoLocalizeTextLabel(
			area.stateText,
			GameTexts.Lobby.LobbyStartCountdown.source,
			GameTexts.Lobby.LobbyStartCountdown.key,
			{ tostring(countdown) }
		)
	end
end

local function RefreshAreaEnterableVisuals(area: TeamAreaView): ()
	local state = GetNumberAttribute(area.model, attr.State)
	local playerCount = GetNumberAttribute(area.model, attr.PlayerCount)
	local playerCountLimit = GetNumberAttribute(area.model, attr.PlayerCountLimit)
	local enterable = IsAreaEnterableForLocalPlayer(area)
	area.playerCountText.Text = tostring(playerCount) .. "/" .. tostring(playerCountLimit)
	local textColor = if enterable then EnterableTextColor else BlockedTextColor
	area.stateText.TextColor3 = textColor
	area.playerCountText.TextColor3 = textColor

	local showYellow = state == Config.LobbyTeamAreaState.WaitingToStart and playerCount < playerCountLimit
	if showYellow then
		area.yellowLight.Transparency = LightVisibleTransparency
		area.greenLight.Transparency = LightHiddenTransparency
		area.redLight.Transparency = LightHiddenTransparency
	elseif enterable then
		area.yellowLight.Transparency = LightHiddenTransparency
		area.greenLight.Transparency = LightVisibleTransparency
		area.redLight.Transparency = LightHiddenTransparency
	else
		area.yellowLight.Transparency = LightHiddenTransparency
		area.greenLight.Transparency = LightHiddenTransparency
		area.redLight.Transparency = LightVisibleTransparency
	end
end

local function RefreshAreaFriendsOnly(area: TeamAreaView): ()
	local visible = GetBooleanAttribute(area.model, attr.IsFriendsOnly)
	area.friendsOnlyText.Visible = visible
	if visible then
		TranslationTool.CustomAutoLocalizeTextLabel(area.friendsOnlyText, GameTexts.Lobby.LobbyFriendsOnlyTag.source)
	end
end

local function UpdateAreaBillboardScale(area: TeamAreaView): ()
	local baseW = area.teamFrame.Size.X.Offset
	local baseH = area.teamFrame.Size.Y.Offset
	if baseW <= 0 or baseH <= 0 then
		return
	end
	local abs = area.gui.AbsoluteSize
	if abs.X <= 0 or abs.Y <= 0 then
		return
	end
	area.uiScale.Scale = math.min(abs.X / baseW, abs.Y / baseH)
end

function Manager.new(): Manager
	return setmetatable({
		scope = nil,
		areas = {},
	}, Manager)
end

function Manager.RefreshAll(self: Manager): ()
	for _, area in self.areas do
		RefreshAreaStateText(area)
		RefreshAreaEnterableVisuals(area)
		RefreshAreaFriendsOnly(area)
	end
end

function Manager.Init(self: Manager): ()
	if self.scope then
		return
	end
	assert(Players.LocalPlayer, "ClientLobbyTeamAreaManager requires LocalPlayer")
	local scope = LifecycleTool.new()
	self.scope = scope

	local folder = workspace:WaitForChild("TeamAreas", 10)
	if not folder or not folder:IsA("Folder") then
		warn("[ClientLobbyTeamAreaManager] Workspace.TeamAreas not found")
		return
	end

	for index = 1, Config.LobbyTeam.AreaCount do
		local areaModel = folder:FindFirstChild("TeamArea" .. tostring(index))
		if not areaModel or not areaModel:IsA("Model") then
			continue
		end
		local rangePart = areaModel:FindFirstChild("RangePart")
		local greenLight = areaModel:FindFirstChild("GreenLight")
		local yellowLight = areaModel:FindFirstChild("YellowLight")
		local redLight = areaModel:FindFirstChild("RedLight")
		local attachment = if rangePart then rangePart:FindFirstChild("GuiAttachment") else nil
		local gui = if attachment then attachment:FindFirstChild("BillboardGui") else nil
		local teamFrame = if gui then gui:FindFirstChild("TeamFrame") else nil
		local uiScale = if teamFrame then teamFrame:FindFirstChild("UIScale") else nil
		local stateText = if teamFrame then teamFrame:FindFirstChild("StateText") else nil
		local playerCountText = if teamFrame then teamFrame:FindFirstChild("PlayerCountText") else nil
		local friendsOnlyText = if teamFrame then teamFrame:FindFirstChild("FriendsOnlyText") else nil

		if
			not gui
			or not gui:IsA("BillboardGui")
			or not teamFrame
			or not teamFrame:IsA("Frame")
			or not uiScale
			or not uiScale:IsA("UIScale")
			or not stateText
			or not stateText:IsA("TextLabel")
			or not playerCountText
			or not playerCountText:IsA("TextLabel")
			or not friendsOnlyText
			or not friendsOnlyText:IsA("TextLabel")
			or not greenLight
			or not greenLight:IsA("BasePart")
			or not yellowLight
			or not yellowLight:IsA("BasePart")
			or not redLight
			or not redLight:IsA("BasePart")
		then
			warn("[ClientLobbyTeamAreaManager] Incomplete BillboardGui/lights on", areaModel.Name)
			continue
		end

		local view: TeamAreaView = {
			index = index,
			model = areaModel,
			gui = gui,
			teamFrame = teamFrame,
			uiScale = uiScale,
			stateText = stateText,
			playerCountText = playerCountText,
			friendsOnlyText = friendsOnlyText,
			greenLight = greenLight,
			yellowLight = yellowLight,
			redLight = redLight,
		}
		table.insert(self.areas, view)

		scope:Connect(areaModel:GetAttributeChangedSignal(attr.State):Connect(function(): ()
			RefreshAreaStateText(view)
			RefreshAreaEnterableVisuals(view)
		end))
		scope:Connect(areaModel:GetAttributeChangedSignal(attr.Countdown):Connect(function(): ()
			if GetNumberAttribute(areaModel, attr.State) == Config.LobbyTeamAreaState.WaitingToStart then
				RefreshAreaStateText(view)
			end
		end))
		scope:Connect(areaModel:GetAttributeChangedSignal(attr.PlayerCount):Connect(function(): ()
			RefreshAreaEnterableVisuals(view)
		end))
		scope:Connect(areaModel:GetAttributeChangedSignal(attr.PlayerCountLimit):Connect(function(): ()
			RefreshAreaEnterableVisuals(view)
		end))
		scope:Connect(areaModel:GetAttributeChangedSignal(attr.IsFriendsOnly):Connect(function(): ()
			RefreshAreaFriendsOnly(view)
		end))

		RefreshAreaStateText(view)
		RefreshAreaEnterableVisuals(view)
		RefreshAreaFriendsOnly(view)
		UpdateAreaBillboardScale(view)
	end

	scope:Connect(RunService.RenderStepped:Connect(function(): ()
		for _, view in self.areas do
			UpdateAreaBillboardScale(view)
		end
	end))
end

function Manager.Destroy(self: Manager): ()
	if self.scope then
		self.scope:Destroy()
		self.scope = nil
	end
	table.clear(self.areas)
end

return Manager
