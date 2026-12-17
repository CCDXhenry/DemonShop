-- 公共快捷命令独立网络通道：封装 QuickCommandRequest / QuickCommandNotify 校验与收发
--!strict
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")

export type QuickCommandRequest = {
	command: string?,
	args: { string }?,
	rawText: string?,
}

export type QuickCommandNotify = {
	kind: string,
	enabled: boolean?,
	ok: boolean?,
	message: string?,
	command: string?,
	healthLocked: boolean?,
}

local QuickCommandNet = {}

local requestEvent: RemoteEvent? = nil
local notifyEvent: RemoteEvent? = nil

local ALLOWED_COMMANDS: { [string]: boolean } = {
	addcoins = true,
	carrybody = true,
	spawnbody = true,
	customer = true,
	horror = true,
	lockhp = true,
	tutorial = true,
}

local function EnsureRemotes(): (RemoteEvent?, RemoteEvent?)
	if requestEvent and notifyEvent then
		return requestEvent, notifyEvent
	end
	local folder = ReplicatedStorage:FindFirstChild("RemoteEvents")
	if not folder then
		if RunService:IsServer() then
			local created = Instance.new("Folder")
			created.Name = "RemoteEvents"
			created.Parent = ReplicatedStorage
			folder = created
		else
			folder = ReplicatedStorage:WaitForChild("RemoteEvents", 10)
		end
	end
	if not folder then
		return nil, nil
	end
	local req = folder:FindFirstChild("QuickCommandRequest")
	if not req then
		if RunService:IsServer() then
			local created = Instance.new("RemoteEvent")
			created.Name = "QuickCommandRequest"
			created.Parent = folder
			req = created
		else
			req = folder:WaitForChild("QuickCommandRequest", 10)
		end
	end
	local ntf = folder:FindFirstChild("QuickCommandNotify")
	if not ntf then
		if RunService:IsServer() then
			local created = Instance.new("RemoteEvent")
			created.Name = "QuickCommandNotify"
			created.Parent = folder
			ntf = created
		else
			ntf = folder:WaitForChild("QuickCommandNotify", 10)
		end
	end
	if req and req:IsA("RemoteEvent") then
		requestEvent = req
	end
	if ntf and ntf:IsA("RemoteEvent") then
		notifyEvent = ntf
	end
	return requestEvent, notifyEvent
end

function QuickCommandNet.ValidateRequest(value: unknown): boolean
	if typeof(value) ~= "table" then
		return false
	end
	local r = value :: { [string]: unknown }
	if r.rawText ~= nil then
		if typeof(r.rawText) ~= "string" then
			return false
		end
		local text = r.rawText :: string
		return #text >= 1 and #text <= 128
	end
	if typeof(r.command) ~= "string" or not ALLOWED_COMMANDS[r.command :: string] then
		return false
	end
	if r.args ~= nil then
		if typeof(r.args) ~= "table" then
			return false
		end
		local list = r.args :: { unknown }
		if #list > 8 then
			return false
		end
		local count = 0
		for index, arg in list do
			count += 1
			if count > 8 or typeof(index) ~= "number" or index < 1 or index > #list or index % 1 ~= 0 then
				return false
			end
			if typeof(arg) ~= "string" or #(arg :: string) > 48 then
				return false
			end
		end
		return count == #list
	end
	return true
end

function QuickCommandNet.FireRequest(request: QuickCommandRequest): ()
	local req, _ = EnsureRemotes()
	if req then
		req:FireServer(request)
	end
end

function QuickCommandNet.ConnectRequest(callback: (Player, QuickCommandRequest) -> ()): RBXScriptConnection?
	local req, _ = EnsureRemotes()
	if not req then
		return nil
	end
	return req.OnServerEvent:Connect(function(player: Player, value: unknown): ()
		if QuickCommandNet.ValidateRequest(value) then
			callback(player, value :: QuickCommandRequest)
		end
	end)
end

function QuickCommandNet.FireNotify(player: Player, notice: QuickCommandNotify): ()
	local _, ntf = EnsureRemotes()
	if ntf then
		ntf:FireClient(player, notice)
	end
end

function QuickCommandNet.ConnectNotify(callback: (QuickCommandNotify) -> ()): RBXScriptConnection?
	local _, ntf = EnsureRemotes()
	if not ntf then
		return nil
	end
	return ntf.OnClientEvent:Connect(callback)
end

return QuickCommandNet
