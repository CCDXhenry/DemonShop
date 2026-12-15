-- 游戏开场网络通道：封装 RemoteEvents.RequestFinishOpening 的只读查找与单向解除通知
--!strict
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")

local REMOTE_FOLDER_NAME = "RemoteEvents"
local REMOTE_NAME = "RequestFinishOpening"

local OpeningNet = {}

local cachedRemote: RemoteEvent? = nil

local function FindRemote(): RemoteEvent?
	if cachedRemote and cachedRemote.Parent ~= nil then
		return cachedRemote
	end
	cachedRemote = nil
	local folder = ReplicatedStorage:FindFirstChild(REMOTE_FOLDER_NAME)
	if not folder then
		return nil
	end
	local remote = folder:FindFirstChild(REMOTE_NAME)
	if remote and remote:IsA("RemoteEvent") then
		cachedRemote = remote
		return remote
	end
	return nil
end

local function WaitRemote(timeoutSeconds: number): RemoteEvent?
	local existing = FindRemote()
	if existing then
		return existing
	end
	if RunService:IsServer() then
		return nil
	end
	local folder = ReplicatedStorage:WaitForChild(REMOTE_FOLDER_NAME, timeoutSeconds)
	if not folder then
		return nil
	end
	local remote = folder:WaitForChild(REMOTE_NAME, timeoutSeconds)
	if remote and remote:IsA("RemoteEvent") then
		cachedRemote = remote
		return remote
	end
	return nil
end

function OpeningNet.IsAvailable(): boolean
	return FindRemote() ~= nil
end

function OpeningNet.ConnectFinishOpening(callback: (Player) -> ()): RBXScriptConnection?
	local remote = FindRemote()
	if not remote then
		return nil
	end
	return remote.OnServerEvent:Connect(function(player: Player): ()
		callback(player)
	end)
end

function OpeningNet.FireFinishOpening(): boolean
	local remote = FindRemote() or WaitRemote(5)
	if not remote then
		return false
	end
	remote:FireServer()
	return true
end

return OpeningNet
