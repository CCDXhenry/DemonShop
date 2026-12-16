-- 大厅组队区客户端表现管理器：同步 CyberpunkBackground.TeamZones.TeamZone1~4 的 CapacityBoard 人数看板、头顶状态/仅好友 BillboardGui 及 VioletLight/QueueOutline 三色信号
--!strict
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local TranslationTool = require(ReplicatedStorage.Core.Scripts.Client.TranslationTool)
local Shared = ReplicatedStorage.Scripts.Shared
local Config = require(Shared.GameConfig)
local GameTexts = require(Shared.GameTexts)
local LobbyRules = require(Shared.LobbyTeamRules)
local LifecycleTool = require(Shared.LifecycleTool)
local ClientGameInfo = require(script.Parent.Parent.ClientGameInfo)

local attr = Config.LobbyTeamAreaAttribute

local EnterableColor = Color3.fromRGB(98, 255, 134)
local WaitingColor = Color3.fromRGB(255, 220, 70)
local BlockedColor = Color3.fromRGB(255, 92, 92)

type TeamAreaView = {
	index: number,
	model: Model,
	stateText: TextLabel,
	friendsOnlyText: TextLabel,
	capacityText: TextLabel,
	violetLight: BasePart?,
	violetPointLight: PointLight?,
	queueOutlines: { BasePart },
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
	area.capacityText.Text = tostring(playerCount) .. " / " .. tostring(playerCountLimit)

	local showYellow = state == Config.LobbyTeamAreaState.WaitingToStart and playerCount < playerCountLimit
	local signalColor = if showYellow then WaitingColor elseif enterable then EnterableColor else BlockedColor
	area.stateText.TextColor3 = signalColor
	area.capacityText.TextColor3 = signalColor

	if area.violetLight then
		area.violetLight.Color = signalColor
	end
	if area.violetPointLight then
		area.violetPointLight.Color = signalColor
	end
	for _, outline in area.queueOutlines do
		outline.Color = signalColor
	end
end

local function RefreshAreaFriendsOnly(area: TeamAreaView): ()
	local visible = GetBooleanAttribute(area.model, attr.IsFriendsOnly)
	area.friendsOnlyText.Visible = visible
	if visible then
		TranslationTool.CustomAutoLocalizeTextLabel(area.friendsOnlyText, GameTexts.Lobby.LobbyFriendsOnlyTag.source)
	end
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

	local yard = workspace:WaitForChild("CyberpunkBackground", 10)
	if not yard or not yard:IsA("Folder") then
		warn("[ClientLobbyTeamAreaManager] Workspace.CyberpunkBackground not found")
		return
	end

	local folder = yard:WaitForChild("TeamZones", 10)
	if not folder or not folder:IsA("Folder") then
		warn("[ClientLobbyTeamAreaManager] Workspace.CyberpunkBackground.TeamZones not found")
		return
	end

	for index = 1, Config.LobbyTeam.AreaCount do
		local areaModel = folder:FindFirstChild("TeamZone" .. tostring(index))
		if not areaModel or not areaModel:IsA("Model") then
			continue
		end
		local queueVolume = areaModel:FindFirstChild("QueueVolume")
		local attachment = if queueVolume then queueVolume:FindFirstChild("GuiAttachment") else nil
		local gui = if attachment then attachment:FindFirstChild("BillboardGui") else nil
		local teamFrame = if gui then gui:FindFirstChild("TeamFrame") else nil
		local stateText = if teamFrame then teamFrame:FindFirstChild("StateText") else nil
		local friendsOnlyText = if teamFrame then teamFrame:FindFirstChild("FriendsOnlyText") else nil
		local capacityBoard = areaModel:FindFirstChild("CapacityBoard")
		local signGui = if capacityBoard then capacityBoard:FindFirstChild("SignGui") else nil
		local capacityText = if signGui then signGui:FindFirstChild("SignText") else nil

		if
			not gui
			or not gui:IsA("BillboardGui")
			or not teamFrame
			or not teamFrame:IsA("Frame")
			or not stateText
			or not stateText:IsA("TextLabel")
			or not friendsOnlyText
			or not friendsOnlyText:IsA("TextLabel")
			or not capacityText
			or not capacityText:IsA("TextLabel")
		then
			warn("[ClientLobbyTeamAreaManager] Incomplete BillboardGui/CapacityBoard on", areaModel.Name)
			continue
		end

		local violetLightInst = areaModel:FindFirstChild("VioletLight")
		local violetLight = if violetLightInst and violetLightInst:IsA("BasePart") then violetLightInst else nil
		local violetPointLight = if violetLight then violetLight:FindFirstChildOfClass("PointLight") else nil
		local queueOutlines: { BasePart } = {}
		for _, child in areaModel:GetChildren() do
			if child.Name == "QueueOutline" and child:IsA("BasePart") then
				table.insert(queueOutlines, child)
			end
		end

		local view: TeamAreaView = {
			index = index,
			model = areaModel,
			stateText = stateText,
			friendsOnlyText = friendsOnlyText,
			capacityText = capacityText,
			violetLight = violetLight,
			violetPointLight = violetPointLight,
			queueOutlines = queueOutlines,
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
	end
end

function Manager.Destroy(self: Manager): ()
	if self.scope then
		self.scope:Destroy()
		self.scope = nil
	end
	table.clear(self.areas)
end

return Manager
