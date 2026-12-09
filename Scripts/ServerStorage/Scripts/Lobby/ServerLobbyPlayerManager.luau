-- 大厅玩家角色生命周期管理：监听进服与重生事件并绑定角色死亡离队回调
--!strict
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local LifecycleTool = require(ReplicatedStorage.Scripts.Shared.LifecycleTool)

local Manager = {}
Manager.__index = Manager

export type Manager = typeof(setmetatable({} :: {
	scope: LifecycleTool.Lifecycle?,
	playerScopes: { [Player]: LifecycleTool.Lifecycle },
	onPlayerDied: ((Player) -> ())?,
}, Manager))

function Manager.new(onPlayerDied: ((Player) -> ())?): Manager
	return setmetatable({
		scope = nil,
		playerScopes = {},
		onPlayerDied = onPlayerDied,
	}, Manager)
end

function Manager.Init(self: Manager): ()
	if self.scope then
		return
	end
	self.scope = LifecycleTool.new()
end

local function BindCharacter(self: Manager, player: Player, playerScope: LifecycleTool.Lifecycle, character: Model): ()
	local humanoid = character:FindFirstChildOfClass("Humanoid") or character:WaitForChild("Humanoid", 5)
	if not humanoid or not humanoid:IsA("Humanoid") then
		return
	end
	humanoid.DisplayDistanceType = Enum.HumanoidDisplayDistanceType.None
	playerScope:Connect(humanoid.Died:Connect(function(): ()
		if self.onPlayerDied then
			self.onPlayerDied(player)
		end
	end))
end

function Manager.AddPlayer(self: Manager, player: Player): ()
	self:RemovePlayer(player)
	local playerScope = LifecycleTool.new()
	self.playerScopes[player] = playerScope
	playerScope:Connect(player.CharacterAdded:Connect(function(character: Model): ()
		BindCharacter(self, player, playerScope, character)
	end))
	if player.Character then
		BindCharacter(self, player, playerScope, player.Character)
	elseif self.scope then
		self.scope:Spawn(function(): ()
			if player.Parent and not player.Character then
				pcall(function(): ()
					player:LoadCharacter()
				end)
			end
		end)
	end
end

function Manager.RemovePlayer(self: Manager, player: Player): ()
	local existing = self.playerScopes[player]
	if existing then
		existing:Destroy()
		self.playerScopes[player] = nil
	end
end

function Manager.Destroy(self: Manager): ()
	for player in self.playerScopes do
		self:RemovePlayer(player)
	end
	if self.scope then
		self.scope:Destroy()
		self.scope = nil
	end
end

return Manager
