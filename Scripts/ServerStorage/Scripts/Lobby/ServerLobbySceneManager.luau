-- 大厅场景服务端独占总控：装配好友关系缓存、大厅玩家控制与 4 区组队匹配入场流程
--!strict
local LobbyFolder = script.Parent
local FriendManager = require(LobbyFolder.ServerPlayerFriendManager)
local LobbyPlayerManager = require(LobbyFolder.ServerLobbyPlayerManager)
local LobbyTeamAreaManager = require(LobbyFolder.ServerLobbyTeamAreaManager)

export type ServerSceneHost = {
	IsClosing: () -> boolean,
	IsPlayerRemoving: (player: Player) -> boolean,
	CountReadyPlayers: () -> number,
	SavePlayer: (player: Player) -> (),
}

local Manager = {}
Manager.__index = Manager

export type Manager = typeof(setmetatable(
	{} :: {
		host: ServerSceneHost,
		friendManager: FriendManager.Manager,
		lobbyTeamAreaManager: LobbyTeamAreaManager.Manager,
		lobbyPlayerManager: LobbyPlayerManager.Manager,
	},
	Manager
))

function Manager.new(host: ServerSceneHost): Manager
	local friendManager = FriendManager.new()
	local teamAreaManager = LobbyTeamAreaManager.new(friendManager, function(player: Player): ()
		host.SavePlayer(player)
	end)
	local lobbyPlayerManager = LobbyPlayerManager.new(function(player: Player): ()
		teamAreaManager:HandlePlayerDeadOrRemoving(player, false)
	end)
	return setmetatable({
		host = host,
		friendManager = friendManager,
		lobbyTeamAreaManager = teamAreaManager,
		lobbyPlayerManager = lobbyPlayerManager,
	}, Manager)
end

function Manager.Init(self: Manager): ()
	self.friendManager:Init()
	self.lobbyPlayerManager:Init()
	self.lobbyTeamAreaManager:Init()
end

function Manager.OnPlayerJoinStart(_self: Manager, _player: Player): ()
end

function Manager.AddPlayer(self: Manager, player: Player): ()
	self.friendManager:AddPlayer(player)
	self.lobbyPlayerManager:AddPlayer(player)
end

function Manager.RemovePlayer(self: Manager, player: Player): ()
	self.lobbyTeamAreaManager:HandlePlayerDeadOrRemoving(player, false)
	self.lobbyPlayerManager:RemovePlayer(player)
	self.friendManager:RemovePlayer(player)
end

function Manager.OnSessionExpired(_self: Manager, _player: Player): ()
end

function Manager.Update(self: Manager, seconds: number): ()
	self.lobbyTeamAreaManager:Update(seconds)
end

function Manager.Destroy(self: Manager): ()
	self.lobbyTeamAreaManager:Destroy()
	self.lobbyPlayerManager:Destroy()
	self.friendManager:Destroy()
end

return Manager
