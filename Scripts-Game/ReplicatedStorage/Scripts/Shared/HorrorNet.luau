-- 特殊恐怖事件独立网络通道：封装 HorrorRequest / HorrorNotify 校验与可靠收发
--!strict
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")
local Config = require(script.Parent.GameConfig)
local HorrorTypes = require(script.Parent.HorrorTypes)

local HorrorNet = {}

local requestEvent: RemoteEvent? = nil
local notifyEvent: RemoteEvent? = nil
local poseEvent: UnreliableRemoteEvent? = nil
local readyPlayers: { [Player]: boolean } = {}

if RunService:IsServer() then
	Players.PlayerRemoving:Connect(function(player: Player): ()
		readyPlayers[player] = nil
	end)
end

local ALLOWED_DEBUG_CMDS: { [string]: boolean } = {
	day = true,
	night = true,
	time = true,
	ritual = true,
	egg = true,
	progress = true,
	hp = true,
	kill = true,
	despawn = true,
	danger = true,
	solonowipe = true,
	wipe = true,
	victory = true,
	status = true,
	hitbox = true,
}

local function IsFinite(value: unknown): boolean
	return typeof(value) == "number" and value == value and math.abs(value :: number) ~= math.huge
end

local function EnsureRemotes(): (RemoteEvent?, RemoteEvent?)
	if requestEvent and notifyEvent and poseEvent then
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
	local req = folder:FindFirstChild("HorrorRequest")
	if not req then
		if RunService:IsServer() then
			local created = Instance.new("RemoteEvent")
			created.Name = "HorrorRequest"
			created.Parent = folder
			req = created
		else
			req = folder:WaitForChild("HorrorRequest", 10)
		end
	end
	local ntf = folder:FindFirstChild("HorrorNotify")
	if not ntf then
		if RunService:IsServer() then
			local created = Instance.new("RemoteEvent")
			created.Name = "HorrorNotify"
			created.Parent = folder
			ntf = created
		else
			ntf = folder:WaitForChild("HorrorNotify", 10)
		end
	end
	local pose = folder:FindFirstChild("HorrorMonsterPose")
	if not pose then
		if RunService:IsServer() then
			local created = Instance.new("UnreliableRemoteEvent")
			created.Name = "HorrorMonsterPose"
			created.Parent = folder
			pose = created
		else
			pose = folder:WaitForChild("HorrorMonsterPose", 10)
		end
	end
	if req and req:IsA("RemoteEvent") then
		requestEvent = req
	end
	if ntf and ntf:IsA("RemoteEvent") then
		notifyEvent = ntf
	end
	if pose and pose:IsA("UnreliableRemoteEvent") then
		poseEvent = pose
	end
	return requestEvent, notifyEvent
end

local function EnsurePoseRemote(): UnreliableRemoteEvent?
	EnsureRemotes()
	return poseEvent
end

function HorrorNet.ValidateRequest(value: unknown): boolean
	if typeof(value) ~= "table" then
		return false
	end
	local r = value :: { [string]: unknown }
	local action = r.action
	if typeof(action) ~= "string" or #action == 0 or #action > 32 then
		return false
	end
	if action == "EnterWallRitual" or action == "ExitWallRitual" then
		return typeof(r.ritualId) == "string" and #(r.ritualId :: string) >= 1 and #(r.ritualId :: string) <= 40
	elseif action == "WallRitualErase" then
		if typeof(r.ritualId) ~= "string" or #(r.ritualId :: string) < 1 or #(r.ritualId :: string) > 40 then
			return false
		end
		if not IsFinite(r.sequence) or (r.sequence :: number) < 1 or (r.sequence :: number) % 1 ~= 0 then
			return false
		end
		if typeof(r.eraseDots) == "table" then
			local dots = r.eraseDots :: { unknown }
			local maxDots = math.max(48, Config.PermanentTuning.MasterBrushRitualMaxDotsPerPacket)
			if #dots < 1 or #dots > maxDots then
				return false
			end
			local count = 0
			for index, rawDot in dots do
				count += 1
				if count > maxDots or typeof(index) ~= "number" or index < 1 or index > #dots or index % 1 ~= 0 then
					return false
				end
				if typeof(rawDot) ~= "table" then
					return false
				end
				local dot = rawDot :: { [string]: unknown }
				if not IsFinite(dot.u) or not IsFinite(dot.v) then
					return false
				end
				local u, v = dot.u :: number, dot.v :: number
				if u < 0 or u > 1 or v < 0 or v > 1 then
					return false
				end
			end
			return count == #dots
		end
		if typeof(r.cellIds) ~= "table" then
			return false
		end
		local list = r.cellIds :: { unknown }
		if #list < 1 or #list > 32 then
			return false
		end
		local count = 0
		for index, rawId in list do
			count += 1
			if count > 32 or typeof(index) ~= "number" or index < 1 or index > #list or index % 1 ~= 0 then
				return false
			end
			if not IsFinite(rawId) then
				return false
			end
			local id = rawId :: number
			if id < 1 or id > 128 or id % 1 ~= 0 then
				return false
			end
		end
		return count == #list
	elseif action == "WallRitualBrush" then
		if typeof(r.ritualId) ~= "string" or #(r.ritualId :: string) < 1 or #(r.ritualId :: string) > 40 then
			return false
		end
		if typeof(r.pressed) ~= "boolean" then
			return false
		end
		if not IsFinite(r.u) or not IsFinite(r.v) then
			return false
		end
		local u, v = r.u :: number, r.v :: number
		return u >= 0 and u <= 1 and v >= 0 and v <= 1
	elseif action == "DebugCommand" then
		if typeof(r.cmd) ~= "string" or not ALLOWED_DEBUG_CMDS[r.cmd :: string] then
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
	elseif action == "ConfirmReviveTalisman" or action == "DeclineReviveTalisman" or action == "RequestSnapshot" then
		return true
	elseif action == "SettlementVote" then
		return typeof(r.agree) == "boolean"
	end
	return false
end

-- 仅在服务端维护客户端就绪门禁，避免向尚未挂接监听的客户端推送或丢包
function HorrorNet.MarkClientReady(player: Player): ()
	if not RunService:IsServer() then
		return
	end
	if player.Parent == Players then
		readyPlayers[player] = true
	end
end

function HorrorNet.ClearClientReady(player: Player): ()
	if not RunService:IsServer() then
		return
	end
	readyPlayers[player] = nil
end

function HorrorNet.IsClientReady(player: Player): boolean
	if not RunService:IsServer() then
		return false
	end
	return readyPlayers[player] == true and player.Parent == Players
end

function HorrorNet.FireRequest(request: HorrorTypes.HorrorRequest): ()
	local req, _ = EnsureRemotes()
	if req then
		req:FireServer(request)
	end
end

function HorrorNet.ConnectRequest(callback: (Player, HorrorTypes.HorrorRequest) -> ()): RBXScriptConnection?
	local req, _ = EnsureRemotes()
	if not req then
		return nil
	end
	return req.OnServerEvent:Connect(function(player: Player, value: unknown): ()
		if HorrorNet.ValidateRequest(value) then
			HorrorNet.MarkClientReady(player)
			callback(player, value :: HorrorTypes.HorrorRequest)
		end
	end)
end

function HorrorNet.FireNotify(player: Player, notice: HorrorTypes.HorrorNotify): ()
	if not HorrorNet.IsClientReady(player) then
		return
	end
	local _, ntf = EnsureRemotes()
	if ntf then
		ntf:FireClient(player, notice)
	end
end

function HorrorNet.Broadcast(notice: HorrorTypes.HorrorNotify): ()
	local _, ntf = EnsureRemotes()
	if not ntf then
		return
	end
	for player in readyPlayers do
		if player.Parent == Players then
			ntf:FireClient(player, notice)
		else
			readyPlayers[player] = nil
		end
	end
end

function HorrorNet.BroadcastExcept(excluded: Player, notice: HorrorTypes.HorrorNotify): ()
	local _, ntf = EnsureRemotes()
	if not ntf then
		return
	end
	for player in readyPlayers do
		if player.Parent ~= Players then
			readyPlayers[player] = nil
		elseif player ~= excluded then
			ntf:FireClient(player, notice)
		end
	end
end

function HorrorNet.ConnectNotify(callback: (HorrorTypes.HorrorNotify) -> ()): RBXScriptConnection?
	local _, ntf = EnsureRemotes()
	if not ntf then
		return nil
	end
	return ntf.OnClientEvent:Connect(callback)
end

function HorrorNet.BroadcastMonsterPoses(poses: { HorrorTypes.MonsterPosePacket }): ()
	local pose = EnsurePoseRemote()
	if not pose or #poses == 0 then
		return
	end
	for player in readyPlayers do
		if player.Parent == Players then
			pose:FireClient(player, poses)
		else
			readyPlayers[player] = nil
		end
	end
end

function HorrorNet.ConnectMonsterPoses(callback: ({ HorrorTypes.MonsterPosePacket }) -> ()): RBXScriptConnection?
	local pose = EnsurePoseRemote()
	if not pose then
		return nil
	end
	return pose.OnClientEvent:Connect(callback)
end

return HorrorNet
