-- 大厅同服好友关系缓存：玩家进服时异步检查并增量维护双向好友映射，供仅好友队伍校验使用
--!strict
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local LifecycleTool = require(ReplicatedStorage.Scripts.Shared.LifecycleTool)

local Manager = {}
Manager.__index = Manager

export type Manager = typeof(setmetatable({} :: {
	scope: LifecycleTool.Lifecycle?,
	friendMap: { [number]: { [number]: boolean } },
}, Manager))

function Manager.new(): Manager
	return setmetatable({
		scope = nil,
		friendMap = {},
	}, Manager)
end

function Manager.Init(self: Manager): ()
	if self.scope then
		return
	end
	self.scope = LifecycleTool.new()
end

function Manager.AddPlayer(self: Manager, player: Player): ()
	local userId = player.UserId
	local map = self.friendMap[userId]
	if not map then
		map = {}
		self.friendMap[userId] = map
	end
	local scope = self.scope
	if not scope then
		return
	end
	for _, other in Players:GetPlayers() do
		if other == player then
			continue
		end
		local otherId = other.UserId
		scope:Spawn(function(): ()
			if not player.Parent or not other.Parent then
				return
			end
			local ok, isFriend = pcall(function(): boolean
				return player:IsFriendsWith(otherId)
			end)
			if not ok or not isFriend then
				return
			end
			local myMap = self.friendMap[userId]
			if myMap then
				myMap[otherId] = true
			end
			local otherMap = self.friendMap[otherId]
			if otherMap then
				otherMap[userId] = true
			end
		end)
	end
end

function Manager.RemovePlayer(self: Manager, player: Player): ()
	local userId = player.UserId
	self.friendMap[userId] = nil
	for _, otherMap in self.friendMap do
		otherMap[userId] = nil
	end
end

function Manager.AreFriends(self: Manager, userIdA: number, userIdB: number): boolean
	if userIdA == userIdB then
		return true
	end
	local mapA = self.friendMap[userIdA]
	if mapA and mapA[userIdB] then
		return true
	end
	local mapB = self.friendMap[userIdB]
	return mapB ~= nil and mapB[userIdA] == true
end

function Manager.Destroy(self: Manager): ()
	if self.scope then
		self.scope:Destroy()
		self.scope = nil
	end
	table.clear(self.friendMap)
end

return Manager
