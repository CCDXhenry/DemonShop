-- 大厅组队区服务端总控：维护 Workspace.CyberpunkBackground.TeamZones.TeamZone1~4 状态机、仅好友与满员校验、倒计时及 ReserveServer 整队传送
--!strict
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")
local ServerStorage = game:GetService("ServerStorage")
local TeleportService = game:GetService("TeleportService")

local Shared = ReplicatedStorage.Scripts.Shared
local Config = require(Shared.GameConfig)
local NetMsg = require(Shared.NetMsg)
local LobbyRules = require(Shared.LobbyTeamRules)
local LifecycleTool = require(Shared.LifecycleTool)
local TeleportTool = require(ServerStorage.Core.Scripts.TeleportTool)
local Analytics = require(script.Parent.Parent.AnalyticsTool)
local ServerFriendManager = require(script.Parent.ServerPlayerFriendManager)

local attr = Config.LobbyTeamAreaAttribute

local Manager = {}
Manager.__index = Manager

export type TeamAreaRecord = {
	index: number,
	model: Model,
	ground: BasePart,
	rangePart: BasePart,
	teleportPart: BasePart,
	creatingTeamPlayerId: number?,
	playerIdList: { number },
	countdown: number,
	teleporting: boolean,
}

export type Manager = typeof(setmetatable({} :: {
	scope: LifecycleTool.Lifecycle?,
	friendManager: ServerFriendManager.Manager,
	onBeforeTeleportSave: ((Player) -> ())?,
	teamAreas: { TeamAreaRecord },
	leaveTeamPart: BasePart?,
	createCooldownUntil: { [number]: number },
	lastJoinFailNotifyAt: { [number]: number },
	lastSyncedCountdown: { [number]: number },
	pendingTeleportUserIds: { [number]: boolean },
}, Manager))

local function GetNumberAttribute(model: Model, name: string): number
	local value = model:GetAttribute(name)
	return if type(value) == "number" then value else 0
end

local function GetBooleanAttribute(model: Model, name: string): boolean
	return model:GetAttribute(name) == true
end

local function SetAreaAttributes(
	self: Manager,
	area: TeamAreaRecord,
	state: number,
	playerCount: number,
	playerCountLimit: number,
	countdown: number,
	isFriendsOnly: boolean
): ()
	area.countdown = countdown
	area.model:SetAttribute(attr.State, state)
	area.model:SetAttribute(attr.PlayerCount, playerCount)
	area.model:SetAttribute(attr.PlayerCountLimit, playerCountLimit)
	area.model:SetAttribute(attr.Countdown, countdown)
	area.model:SetAttribute(attr.IsFriendsOnly, isFriendsOnly)
	self.lastSyncedCountdown[area.index] = math.ceil(countdown)
end

local function ResetTeamArea(self: Manager, area: TeamAreaRecord): ()
	area.creatingTeamPlayerId = nil
	table.clear(area.playerIdList)
	SetAreaAttributes(
		self,
		area,
		Config.LobbyTeamAreaState.WaitingToCreateTeam,
		0,
		Config.LobbyTeam.PlayerCountLimit,
		0,
		false
	)
end

local function TeleportCharacterToCFrame(player: Player, targetCFrame: CFrame): ()
	local character = player.Character
	if not character then
		return
	end
	local humanoid = character:FindFirstChildOfClass("Humanoid")
	local rootPart = character:FindFirstChild("HumanoidRootPart")
	if not humanoid or not rootPart or not rootPart:IsA("BasePart") then
		return
	end
	character:PivotTo(targetCFrame + Vector3.yAxis * (humanoid.HipHeight + rootPart.Size.Y * 0.5))
end

local function PlacePlayerOnAreaGround(player: Player, area: TeamAreaRecord): ()
	local groundTop = area.ground.CFrame + Vector3.yAxis * (area.ground.Size.Y * 0.5)
	TeleportCharacterToCFrame(player, groundTop)
end

local function IsPlayerInAnyTeam(self: Manager, userId: number): boolean
	for _, area in self.teamAreas do
		if area.creatingTeamPlayerId == userId then
			return true
		end
		if table.find(area.playerIdList, userId) ~= nil then
			return true
		end
	end
	return false
end

local function ShortenCountdownIfTeamFull(self: Manager, area: TeamAreaRecord): ()
	local limit = GetNumberAttribute(area.model, attr.PlayerCountLimit)
	local shortened = LobbyRules.ComputeShortenedCountdown(area.countdown, #area.playerIdList, limit)
	if shortened < area.countdown then
		area.countdown = shortened
		area.model:SetAttribute(attr.Countdown, shortened)
		self.lastSyncedCountdown[area.index] = math.ceil(shortened)
	end
end

local function NotifyJoinFailedThrottled(self: Manager, player: Player, reason: number): ()
	local now = os.clock()
	local lastAt = self.lastJoinFailNotifyAt[player.UserId]
	if lastAt and now - lastAt < Config.LobbyTeam.JoinFailNotifyInterval then
		return
	end
	self.lastJoinFailNotifyAt[player.UserId] = now
	NetMsg.FireNotifyPlayerTeamJoinFailed(player, reason)
end

local function EnterWaitingTeam(self: Manager, player: Player, area: TeamAreaRecord): ()
	table.insert(area.playerIdList, player.UserId)
	area.model:SetAttribute(attr.PlayerCount, #area.playerIdList)
	PlacePlayerOnAreaGround(player, area)
	NetMsg.FireNotifyPlayerJoinedTeam(player, area.index)
	ShortenCountdownIfTeamFull(self, area)
end

local function MovePlayerToLeavePart(self: Manager, player: Player): ()
	if not player.Parent or not self.leaveTeamPart then
		return
	end
	local character = player.Character
	local humanoid = if character then character:FindFirstChildOfClass("Humanoid") else nil
	if humanoid and humanoid.Health > 0 then
		TeleportCharacterToCFrame(player, self.leaveTeamPart.CFrame + Vector3.yAxis * (self.leaveTeamPart.Size.Y * 0.5))
	end
end

local function LeaveWaitingTeam(self: Manager, player: Player, area: TeamAreaRecord, playerIndex: number, moveToLeavePart: boolean): ()
	local roomSize = GetNumberAttribute(area.model, attr.PlayerCountLimit)
	local playerNumBefore = #area.playerIdList
	table.remove(area.playerIdList, playerIndex)
	if #area.playerIdList == 0 then
		ResetTeamArea(self, area)
	else
		area.model:SetAttribute(attr.PlayerCount, #area.playerIdList)
	end
	Analytics.AddEvent(player, "RoomLeave", {
		RoomSize = tostring(roomSize),
		PlayerNum = tostring(playerNumBefore),
	})
	if moveToLeavePart then
		MovePlayerToLeavePart(self, player)
	end
	if player.Parent then
		NetMsg.FireNotifyPlayerLeavedTeam(player, false)
	end
end

local function OnRangePartTouched(self: Manager, area: TeamAreaRecord, otherPart: BasePart): ()
	if area.teleporting then
		return
	end
	local character = otherPart.Parent
	if not character or not character:IsA("Model") then
		return
	end
	local player = Players:GetPlayerFromCharacter(character)
	if not player or player:GetAttribute("GameReady") ~= true then
		return
	end
	if TeleportTool.IsPlayerTeleporting(player.UserId) or self.pendingTeleportUserIds[player.UserId] then
		return
	end
	local humanoid = character:FindFirstChildOfClass("Humanoid")
	if not humanoid or humanoid.Health <= 0 or humanoid:GetState() == Enum.HumanoidStateType.Dead then
		return
	end

	local state = GetNumberAttribute(area.model, attr.State)
	if state == Config.LobbyTeamAreaState.WaitingToCreateTeam then
		local cooldownUntil = self.createCooldownUntil[player.UserId]
		if cooldownUntil and os.clock() < cooldownUntil then
			return
		end
		if IsPlayerInAnyTeam(self, player.UserId) then
			return
		end
		area.creatingTeamPlayerId = player.UserId
		SetAreaAttributes(
			self,
			area,
			Config.LobbyTeamAreaState.CreatingTeam,
			0,
			Config.LobbyTeam.PlayerCountLimit,
			Config.LobbyTeam.CreateTeamTimeMax,
			false
		)
		NetMsg.FireNotifyPlayerAllowTeamCreation(player, area.index)
	elseif state == Config.LobbyTeamAreaState.WaitingToStart then
		if IsPlayerInAnyTeam(self, player.UserId) then
			return
		end
		local limit = GetNumberAttribute(area.model, attr.PlayerCountLimit)
		local isFriendsOnly = GetBooleanAttribute(area.model, attr.IsFriendsOnly)
		local leaderId = area.playerIdList[1]
		local isFriendWithLeader = if leaderId then self.friendManager:AreFriends(player.UserId, leaderId) else false
		local canJoin, failReason = LobbyRules.CanJoinWaitingTeam(#area.playerIdList, limit, isFriendsOnly, isFriendWithLeader)
		if not canJoin then
			if failReason then
				NotifyJoinFailedThrottled(self, player, failReason)
			end
			return
		end
		EnterWaitingTeam(self, player, area)
		Analytics.AddEvent(player, "RoomEnter", {
			RoomSize = tostring(limit),
			PlayerNum = tostring(#area.playerIdList),
		})
	end
end

local function LaunchTeamTeleport(self: Manager, area: TeamAreaRecord): ()
	area.teleporting = true
	local roomSize = GetNumberAttribute(area.model, attr.PlayerCountLimit)
	local playerList: { Player } = {}
	local lockedUserIds: { number } = {}
	for _, userId in area.playerIdList do
		local player = Players:GetPlayerByUserId(userId)
		if player and player.Parent then
			self.pendingTeleportUserIds[userId] = true
			table.insert(playerList, player)
			table.insert(lockedUserIds, userId)
			TeleportCharacterToCFrame(player, area.teleportPart.CFrame + Vector3.yAxis * (area.teleportPart.Size.Y * 0.5))
			NetMsg.FireNotifyPlayerLeavedTeam(player, true)
		end
	end

	ResetTeamArea(self, area)

	local function ReleaseAndReturn(returnToLeavePart: boolean): ()
		for _, userId in lockedUserIds do
			self.pendingTeleportUserIds[userId] = nil
		end
		if returnToLeavePart then
			for _, player in playerList do
				if player.Parent then
					MovePlayerToLeavePart(self, player)
				end
			end
		end
		area.teleporting = false
	end

	if #playerList == 0 then
		ReleaseAndReturn(false)
		return
	end

	local scope = self.scope
	local function RunTeleport(): ()
		for _, player in playerList do
			if player.Parent and self.onBeforeTeleportSave then
				self.onBeforeTeleportSave(player)
			end
		end
		if RunService:IsStudio() then
			warn("[ServerLobbyTeamAreaManager] Studio mode skipped ReserveServer teleport; targetGamePlaceId =", Config.GamePlaceId, "players =", #playerList)
			ReleaseAndReturn(true)
			return
		end
		local placeId = Config.GamePlaceId
		if placeId <= 0 then
			warn("[ServerLobbyTeamAreaManager] GamePlaceId is not configured")
			ReleaseAndReturn(true)
			return
		end
		local reserveOk, reserveResult = pcall(function(): string
			return TeleportService:ReserveServerAsync(placeId)
		end)
		if not reserveOk or type(reserveResult) ~= "string" then
			warn("[ServerLobbyTeamAreaManager] ReserveServerAsync failed:", reserveResult)
			ReleaseAndReturn(true)
			return
		end

		-- 存档与 ReserveServerAsync 挂起后重筛仍在线的玩家，避免离线玩家拖垮整队 TeleportAsync
		local activePlayers: { Instance } = {}
		local activeMemberUserIds: { number } = {}
		for _, player in playerList do
			if player.Parent then
				table.insert(activePlayers, player)
				table.insert(activeMemberUserIds, player.UserId)
			end
		end
		if #activePlayers == 0 then
			ReleaseAndReturn(false)
			return
		end

		local teleportData: Config.GameTeleportData = {
			startPlayerCount = #activePlayers,
			teamLeaderUserId = activeMemberUserIds[1],
			teamMemberUserIds = activeMemberUserIds,
		}
		local teleportOptions = Instance.new("TeleportOptions")
		teleportOptions:SetTeleportData(teleportData)
		teleportOptions.ReservedServerAccessCode = reserveResult
		local teleportTargets: { Player } = {}
		for _, p in activePlayers do
			if p:IsA("Player") then
				table.insert(teleportTargets, p)
			end
		end
		local pcallOk, teleportOk, teleportErr = pcall(function(): (boolean, any)
			return TeleportTool.SafeTeleport(placeId, teleportTargets, teleportOptions)
		end)
		teleportOptions:Destroy()
		if not pcallOk or teleportOk == false then
			warn("[ServerLobbyTeamAreaManager] SafeTeleport failed:", teleportErr or teleportOk)
			ReleaseAndReturn(true)
			return
		end
		local rep = activePlayers[1]
		if rep and rep:IsA("Player") then
			Analytics.AddEvent(rep, "RoomStart", {
				RoomSize = tostring(roomSize),
				PlayerNum = tostring(#activePlayers),
			})
		end
		ReleaseAndReturn(false)
	end

	if scope then
		scope:Spawn(RunTeleport)
	else
		task.spawn(RunTeleport)
	end
end

function Manager.new(friendManager: ServerFriendManager.Manager, onBeforeTeleportSave: ((Player) -> ())?): Manager
	return setmetatable({
		scope = nil,
		friendManager = friendManager,
		onBeforeTeleportSave = onBeforeTeleportSave,
		teamAreas = {},
		leaveTeamPart = nil,
		createCooldownUntil = {},
		lastJoinFailNotifyAt = {},
		lastSyncedCountdown = {},
		pendingTeleportUserIds = {},
	}, Manager)
end

function Manager.Init(self: Manager): ()
	if self.scope then
		return
	end
	local scope = LifecycleTool.new()
	self.scope = scope

	local yard = workspace:FindFirstChild("CyberpunkBackground")
	if not yard or not yard:IsA("Folder") then
		warn("[ServerLobbyTeamAreaManager] Workspace.CyberpunkBackground folder not found")
		return
	end

	local leavePart = yard:FindFirstChild("LeaveTeamPart")
	self.leaveTeamPart = if leavePart and leavePart:IsA("BasePart") then leavePart else nil
	if not self.leaveTeamPart then
		warn("[ServerLobbyTeamAreaManager] Workspace.CyberpunkBackground.LeaveTeamPart not found; leave teleport skipped")
	end

	local folder = yard:FindFirstChild("TeamZones")
	if not folder or not folder:IsA("Folder") then
		warn("[ServerLobbyTeamAreaManager] Workspace.CyberpunkBackground.TeamZones folder not found")
		return
	end

	for index = 1, Config.LobbyTeam.AreaCount do
		local areaModel = folder:FindFirstChild("TeamZone" .. tostring(index))
		if not areaModel or not areaModel:IsA("Model") then
			warn("[ServerLobbyTeamAreaManager] Missing TeamZone" .. tostring(index))
			continue
		end
		local ground = areaModel:FindFirstChild("Ground")
		local rangePart = areaModel:FindFirstChild("QueueVolume")
		local teleportPart = areaModel:FindFirstChild("TeleportPart")
		if
			not ground
			or not ground:IsA("BasePart")
			or not rangePart
			or not rangePart:IsA("BasePart")
			or not teleportPart
			or not teleportPart:IsA("BasePart")
		then
			warn("[ServerLobbyTeamAreaManager] Incomplete TeamZone parts on", areaModel.Name)
			continue
		end
		local record: TeamAreaRecord = {
			index = index,
			model = areaModel,
			ground = ground,
			rangePart = rangePart,
			teleportPart = teleportPart,
			creatingTeamPlayerId = nil,
			playerIdList = {},
			countdown = 0,
			teleporting = false,
		}
		table.insert(self.teamAreas, record)
		ResetTeamArea(self, record)
		rangePart.CanTouch = true
		scope:Connect(rangePart.Touched:Connect(function(otherPart: BasePart): ()
			OnRangePartTouched(self, record, otherPart)
		end))
	end

	scope:Connect(NetMsg.ConnectRequestCreateTeam(function(player: Player, teamAreaIndex: number, playerCountLimit: number, isFriendsOnly: boolean): ()
		self:OnRequestCreateTeam(player, teamAreaIndex, playerCountLimit, isFriendsOnly)
	end))
	scope:Connect(NetMsg.ConnectRequestCancelTeamCreation(function(player: Player, teamAreaIndex: number): ()
		self:OnRequestCancelTeamCreation(player, teamAreaIndex)
	end))
	scope:Connect(NetMsg.ConnectRequestLeaveTeam(function(player: Player): ()
		self:OnRequestLeaveTeam(player)
	end))
end

function Manager.OnRequestCreateTeam(self: Manager, player: Player, teamAreaIndex: number, playerCountLimit: number, isFriendsOnly: boolean): ()
	if TeleportTool.IsPlayerTeleporting(player.UserId) or self.pendingTeleportUserIds[player.UserId] then
		return
	end
	local clampedLimit = LobbyRules.ClampPlayerCountLimit(playerCountLimit)
	if not clampedLimit then
		return
	end
	local targetArea: TeamAreaRecord? = nil
	for _, area in self.teamAreas do
		if area.index == teamAreaIndex then
			targetArea = area
			break
		end
	end
	if not targetArea or targetArea.teleporting then
		return
	end
	if GetNumberAttribute(targetArea.model, attr.State) ~= Config.LobbyTeamAreaState.CreatingTeam then
		return
	end
	if targetArea.creatingTeamPlayerId ~= player.UserId then
		return
	end
	targetArea.creatingTeamPlayerId = nil
	SetAreaAttributes(
		self,
		targetArea,
		Config.LobbyTeamAreaState.WaitingToStart,
		0,
		clampedLimit,
		Config.LobbyTeam.TeleportWaitTime,
		isFriendsOnly
	)
	EnterWaitingTeam(self, player, targetArea)
	Analytics.AddEvent(player, "RoomCreate", {
		RoomSize = tostring(clampedLimit),
		IsFriendsOnly = if isFriendsOnly then "1" else "0",
	})
end

function Manager.OnRequestCancelTeamCreation(self: Manager, player: Player, teamAreaIndex: number): ()
	for _, area in self.teamAreas do
		if area.index == teamAreaIndex then
			if
				GetNumberAttribute(area.model, attr.State) == Config.LobbyTeamAreaState.CreatingTeam
				and area.creatingTeamPlayerId == player.UserId
			then
				ResetTeamArea(self, area)
				self.createCooldownUntil[player.UserId] = os.clock() + Config.LobbyTeam.CreateTeamCooldown
				NetMsg.FireNotifyPlayerCancelTeamCreation(player)
			end
			return
		end
	end
end

function Manager.OnRequestLeaveTeam(self: Manager, player: Player): ()
	for _, area in self.teamAreas do
		if GetNumberAttribute(area.model, attr.State) == Config.LobbyTeamAreaState.WaitingToStart then
			local idx = table.find(area.playerIdList, player.UserId)
			if idx then
				LeaveWaitingTeam(self, player, area, idx, true)
				return
			end
		end
	end
end

function Manager.HandlePlayerDeadOrRemoving(self: Manager, player: Player, moveToLeavePart: boolean): ()
	local userId = player.UserId
	self.createCooldownUntil[userId] = nil
	self.lastJoinFailNotifyAt[userId] = nil
	if not player.Parent then
		self.pendingTeleportUserIds[userId] = nil
	end
	for _, area in self.teamAreas do
		local state = GetNumberAttribute(area.model, attr.State)
		if state == Config.LobbyTeamAreaState.CreatingTeam and area.creatingTeamPlayerId == userId then
			ResetTeamArea(self, area)
			if player.Parent then
				NetMsg.FireNotifyPlayerCancelTeamCreation(player)
			end
			return
		elseif state == Config.LobbyTeamAreaState.WaitingToStart then
			local idx = table.find(area.playerIdList, userId)
			if idx then
				LeaveWaitingTeam(self, player, area, idx, moveToLeavePart)
				return
			end
		end
	end
end

function Manager.Update(self: Manager, deltaTime: number): ()
	for _, area in self.teamAreas do
		if area.teleporting then
			continue
		end
		local state = GetNumberAttribute(area.model, attr.State)
		if state == Config.LobbyTeamAreaState.CreatingTeam then
			area.countdown = math.max(0, area.countdown - deltaTime)
			local ceilSec = math.ceil(area.countdown)
			if ceilSec ~= self.lastSyncedCountdown[area.index] or area.countdown <= 0 then
				self.lastSyncedCountdown[area.index] = ceilSec
				area.model:SetAttribute(attr.Countdown, area.countdown)
			end
			if area.countdown <= 0 then
				local creatorId = area.creatingTeamPlayerId
				ResetTeamArea(self, area)
				if creatorId then
					self.createCooldownUntil[creatorId] = os.clock() + Config.LobbyTeam.CreateTeamCooldown
					local creator = Players:GetPlayerByUserId(creatorId)
					if creator then
						NetMsg.FireNotifyPlayerCancelTeamCreation(creator)
					end
				end
			end
		elseif state == Config.LobbyTeamAreaState.WaitingToStart then
			area.countdown = math.max(0, area.countdown - deltaTime)
			local ceilSec = math.ceil(area.countdown)
			if ceilSec ~= self.lastSyncedCountdown[area.index] or area.countdown <= 0 then
				self.lastSyncedCountdown[area.index] = ceilSec
				area.model:SetAttribute(attr.Countdown, area.countdown)
			end
			if area.countdown <= 0 then
				LaunchTeamTeleport(self, area)
			end
		end
	end
end

function Manager.Destroy(self: Manager): ()
	if self.scope then
		self.scope:Destroy()
		self.scope = nil
	end
	table.clear(self.teamAreas)
	table.clear(self.createCooldownUntil)
	table.clear(self.lastJoinFailNotifyAt)
	table.clear(self.lastSyncedCountdown)
	table.clear(self.pendingTeleportUserIds)
end

return Manager
