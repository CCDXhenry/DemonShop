-- 大厅客户端唯一启动入口：引导 ClientGameManager 并预加载大厅基础 UI 与音效
--!strict
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local ContentProvider = game:GetService("ContentProvider")
local ClientScripts = ReplicatedStorage:WaitForChild("Scripts"):WaitForChild("Client")
local ClientGameManager = require(ClientScripts:FindFirstChild("ClientGameManager"))

local manager = ClientGameManager.new()
local destroyed = false

local function PreloadLobbyAssets(): ()
	if destroyed then
		return
	end
	local targets: { Instance } = {}
	local uiFolder = ReplicatedStorage:FindFirstChild("UI")
	if uiFolder then
		for _, name in { "GameScreenGui", "CreateTeamWindow", "LobbyFrame", "PermanentShopWindow" } do
			local node = uiFolder:FindFirstChild(name)
			if node then
				table.insert(targets, node)
			end
		end
	end
	local soundsFolder = ReplicatedStorage:FindFirstChild("Sounds")
	if soundsFolder then
		table.insert(targets, soundsFolder)
	end
	if #targets > 0 then
		pcall(function(): ()
			ContentProvider:PreloadAsync(targets)
		end)
	end
end

local function OnRootDestroying(): ()
	destroyed = true
	manager:Destroy()
end

script.Destroying:Connect(OnRootDestroying)
task.defer(PreloadLobbyAssets)
manager:Init()
