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

local BARRIER_FOLDER_NAME = "LobbyTeamZoneLocalBarrier" -- 本地组队锁区空气墙与光幕容器名
local BARRIER_WALL_THICKNESS = 1.0 -- 物理空气墙与封顶厚度（studs）
local BARRIER_VISUAL_HEIGHT = 6.0 -- 半透明能量光幕高度（studs），保持矮护栏感
local BARRIER_VISUAL_THICKNESS = 0.15 -- 半透明能量光幕厚度（studs）
local BARRIER_VISUAL_TRANSPARENCY = 0.82 -- 能量光幕透明度
local LOCAL_PUSH_INNER_MARGIN = 1.5 -- 本地建墙前水平内缩安全距离（studs）

type TeamAreaView = {
	index: number,
	model: Model,
	queueVolume: BasePart,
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
	lockedAreaIndex: number?,
	barrierFolder: Folder?,
	barrierVisualParts: { BasePart },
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

local function ComputeAreaSignalColor(area: TeamAreaView): Color3
	local state = GetNumberAttribute(area.model, attr.State)
	local playerCount = GetNumberAttribute(area.model, attr.PlayerCount)
	local playerCountLimit = GetNumberAttribute(area.model, attr.PlayerCountLimit)
	local enterable = IsAreaEnterableForLocalPlayer(area)
	local showYellow = state == Config.LobbyTeamAreaState.WaitingToStart and playerCount < playerCountLimit
	return if showYellow then WaitingColor elseif enterable then EnterableColor else BlockedColor
end

local function SyncBarrierVisualColor(self: Manager, areaIndex: number, signalColor: Color3): ()
	if self.lockedAreaIndex ~= areaIndex then
		return
	end
	for _, part in self.barrierVisualParts do
		part.Color = signalColor
	end
end

local function RefreshAreaEnterableVisuals(self: Manager, area: TeamAreaView): ()
	local playerCount = GetNumberAttribute(area.model, attr.PlayerCount)
	local playerCountLimit = GetNumberAttribute(area.model, attr.PlayerCountLimit)
	area.capacityText.Text = tostring(playerCount) .. " / " .. tostring(playerCountLimit)

	local signalColor = ComputeAreaSignalColor(area)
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
	SyncBarrierVisualColor(self, area.index, signalColor)
end

local function PushLocalCharacterInsideIfNeeded(queueVolume: BasePart): ()
	local localPlayer = Players.LocalPlayer
	local character = if localPlayer then localPlayer.Character else nil
	if not character then
		return
	end
	local humanoid = character:FindFirstChildOfClass("Humanoid")
	local rootPart = character:FindFirstChild("HumanoidRootPart")
	if not humanoid or humanoid.Health <= 0 or not rootPart or not rootPart:IsA("BasePart") then
		return
	end
	local qvCFrame = queueVolume.CFrame
	local halfSize = queueVolume.Size * 0.5
	local localPos = qvCFrame:PointToObjectSpace(rootPart.Position)
	local maxX = math.max(0.5, halfSize.X - LOCAL_PUSH_INNER_MARGIN)
	local maxZ = math.max(0.5, halfSize.Z - LOCAL_PUSH_INNER_MARGIN)
	if math.abs(localPos.X) <= maxX and math.abs(localPos.Z) <= maxZ then
		return
	end
	local clampedX = math.clamp(localPos.X, -maxX, maxX)
	local clampedZ = math.clamp(localPos.Z, -maxZ, maxZ)
	local targetWorldPos = qvCFrame:PointToWorldSpace(Vector3.new(clampedX, localPos.Y, clampedZ))
	local targetCFrame = CFrame.new(targetWorldPos.X, rootPart.Position.Y, targetWorldPos.Z) * rootPart.CFrame.Rotation
	character:PivotTo(targetCFrame)
	rootPart.AssemblyLinearVelocity = Vector3.zero
end

local function CreateBarrierPart(
	name: string,
	size: Vector3,
	cframe: CFrame,
	canCollide: boolean,
	transparency: number,
	material: Enum.Material,
	color: Color3?
): Part
	local part = Instance.new("Part")
	part.Name = name
	part.Size = size
	part.CFrame = cframe
	part.Anchored = true
	part.CanCollide = canCollide
	part.CanTouch = false
	part.CanQuery = false
	part.CastShadow = false
	part.Transparency = transparency
	part.Material = material
	if color then
		part.Color = color
	end
	return part
end

local function ClearLocalBarrier(self: Manager): ()
	if self.barrierFolder then
		self.barrierFolder:Destroy()
		self.barrierFolder = nil
	end
	table.clear(self.barrierVisualParts)
	self.lockedAreaIndex = nil
end

local function BuildLocalBarrier(self: Manager, area: TeamAreaView): ()
	ClearLocalBarrier(self)
	PushLocalCharacterInsideIfNeeded(area.queueVolume)

	local qv = area.queueVolume
	local qvCFrame = qv.CFrame
	local size = qv.Size
	local halfX = size.X * 0.5
	local halfY = size.Y * 0.5
	local halfZ = size.Z * 0.5
	local t = BARRIER_WALL_THICKNESS

	local folder = Instance.new("Folder")
	folder.Name = BARRIER_FOLDER_NAME

	-- 四面不可见物理空气墙（完整覆盖 QueueVolume 高度）与顶部封顶
	local wallDefs = {
		{ name = "WallPosX", size = Vector3.new(t, size.Y, size.Z + t * 2), offset = Vector3.new(halfX + t * 0.5, 0, 0) },
		{ name = "WallNegX", size = Vector3.new(t, size.Y, size.Z + t * 2), offset = Vector3.new(-(halfX + t * 0.5), 0, 0) },
		{ name = "WallPosZ", size = Vector3.new(size.X, size.Y, t), offset = Vector3.new(0, 0, halfZ + t * 0.5) },
		{ name = "WallNegZ", size = Vector3.new(size.X, size.Y, t), offset = Vector3.new(0, 0, -(halfZ + t * 0.5)) },
		{ name = "Ceiling", size = Vector3.new(size.X + t * 2, t, size.Z + t * 2), offset = Vector3.new(0, halfY + t * 0.5, 0) },
	}
	for _, def in wallDefs do
		local wall = CreateBarrierPart(
			def.name,
			def.size,
			qvCFrame * CFrame.new(def.offset),
			true,
			1,
			Enum.Material.SmoothPlastic,
			nil
		)
		wall.Parent = folder
	end

	-- 四面半透明能量光幕（保持 6 studs 矮护栏高度，颜色跟随当前区域信号色）
	local visualHeight = math.min(BARRIER_VISUAL_HEIGHT, size.Y)
	local visualCenterY = -halfY + visualHeight * 0.5
	local vt = BARRIER_VISUAL_THICKNESS
	local signalColor = ComputeAreaSignalColor(area)
	local visualDefs = {
		{ name = "CurtainPosX", size = Vector3.new(vt, visualHeight, size.Z), offset = Vector3.new(halfX, visualCenterY, 0) },
		{ name = "CurtainNegX", size = Vector3.new(vt, visualHeight, size.Z), offset = Vector3.new(-halfX, visualCenterY, 0) },
		{ name = "CurtainPosZ", size = Vector3.new(size.X, visualHeight, vt), offset = Vector3.new(0, visualCenterY, halfZ) },
		{ name = "CurtainNegZ", size = Vector3.new(size.X, visualHeight, vt), offset = Vector3.new(0, visualCenterY, -halfZ) },
	}
	for _, def in visualDefs do
		local curtain = CreateBarrierPart(
			def.name,
			def.size,
			qvCFrame * CFrame.new(def.offset),
			false,
			BARRIER_VISUAL_TRANSPARENCY,
			Enum.Material.Neon,
			signalColor
		)
		curtain.Parent = folder
		table.insert(self.barrierVisualParts, curtain)
	end

	folder.Parent = workspace
	self.barrierFolder = folder
	self.lockedAreaIndex = area.index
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
		lockedAreaIndex = nil,
		barrierFolder = nil,
		barrierVisualParts = {},
	}, Manager)
end

function Manager.SetLockedArea(self: Manager, teamAreaIndex: number?): ()
	if teamAreaIndex == nil then
		ClearLocalBarrier(self)
		return
	end
	for _, area in self.areas do
		if area.index == teamAreaIndex then
			if self.lockedAreaIndex == teamAreaIndex and self.barrierFolder and self.barrierFolder.Parent then
				SyncBarrierVisualColor(self, area.index, ComputeAreaSignalColor(area))
				return
			end
			BuildLocalBarrier(self, area)
			return
		end
	end
	ClearLocalBarrier(self)
end

function Manager.RefreshAll(self: Manager): ()
	for _, area in self.areas do
		RefreshAreaStateText(area)
		RefreshAreaEnterableVisuals(self, area)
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
			not queueVolume
			or not queueVolume:IsA("BasePart")
			or not gui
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
			queueVolume = queueVolume,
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
			RefreshAreaEnterableVisuals(self, view)
		end))
		scope:Connect(areaModel:GetAttributeChangedSignal(attr.Countdown):Connect(function(): ()
			if GetNumberAttribute(areaModel, attr.State) == Config.LobbyTeamAreaState.WaitingToStart then
				RefreshAreaStateText(view)
			end
		end))
		scope:Connect(areaModel:GetAttributeChangedSignal(attr.PlayerCount):Connect(function(): ()
			RefreshAreaEnterableVisuals(self, view)
		end))
		scope:Connect(areaModel:GetAttributeChangedSignal(attr.PlayerCountLimit):Connect(function(): ()
			RefreshAreaEnterableVisuals(self, view)
		end))
		scope:Connect(areaModel:GetAttributeChangedSignal(attr.IsFriendsOnly):Connect(function(): ()
			RefreshAreaFriendsOnly(view)
		end))

		RefreshAreaStateText(view)
		RefreshAreaEnterableVisuals(self, view)
		RefreshAreaFriendsOnly(view)
	end
end

function Manager.Destroy(self: Manager): ()
	ClearLocalBarrier(self)
	if self.scope then
		self.scope:Destroy()
		self.scope = nil
	end
	table.clear(self.areas)
end

return Manager
