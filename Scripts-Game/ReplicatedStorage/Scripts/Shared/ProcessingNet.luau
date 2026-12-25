-- 加工网络封装：可靠动作请求、状态通知及边界类型校验
--!strict
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")
local Types = require(script.Parent.GameTypes)
local Surface = require(script.Parent.PaintSurface)
local VisualRules = require(script.Parent.VisualRules)
local Config = require(script.Parent.GameConfig)
local GameData = require(script.Parent.GameData)
local Curve = require(script.Parent.CurvedSurface)
local BodyPose = require(script.Parent.PaintBodyPose)
local folder = ReplicatedStorage:WaitForChild("RemoteEvents")
local requestEvent = folder:WaitForChild("GameRequest") :: RemoteEvent
local notifyEvent = folder:WaitForChild("GameNotify") :: RemoteEvent
local Net = {}
local readyPlayers: { [Player]: boolean } = {}

if RunService:IsServer() then
	Players.PlayerRemoving:Connect(function(player: Player): ()
		readyPlayers[player] = nil
	end)
end

-- 仅在服务端维护客户端就绪门禁，避免向尚未挂接监听的客户端推送或积压
function Net.MarkClientReady(player: Player): ()
	if not RunService:IsServer() then
		return
	end
	if player.Parent == Players then
		readyPlayers[player] = true
	end
end

function Net.ClearClientReady(player: Player): ()
	if not RunService:IsServer() then
		return
	end
	readyPlayers[player] = nil
end

function Net.IsClientReady(player: Player): boolean
	if not RunService:IsServer() then
		return false
	end
	return readyPlayers[player] == true and player.Parent == Players
end
local function ValidOrientation(value: unknown): boolean
	if value == nil then return true end
	if typeof(value) ~= "CFrame" or value.Position.Magnitude > 0.00001 then return false end
	return BodyPose.IsFiniteFrame(value)
end
local function ValidWorldVector3(value: unknown, maxMagnitude: number): boolean
	if typeof(value) ~= "Vector3" then
		return false
	end
	local vec = value :: Vector3
	if vec.X ~= vec.X or vec.Y ~= vec.Y or vec.Z ~= vec.Z then
		return false
	end
	if math.abs(vec.X) == math.huge or math.abs(vec.Y) == math.huge or math.abs(vec.Z) == math.huge then
		return false
	end
	return vec.Magnitude <= maxMagnitude
end
local function ValidWorldCFrame(value: unknown): boolean
	if value == nil then return true end
	if typeof(value) ~= "CFrame" then return false end
	local frame = value :: CFrame
	for _, n in { frame:GetComponents() } do
		if n ~= n or math.abs(n) == math.huge then return false end
	end
	if frame.Position.Magnitude > 100000 then return false end
	local x, y, z = frame.XVector, frame.YVector, frame.ZVector
	return math.abs(x.Magnitude - 1) < 0.01 and math.abs(y.Magnitude - 1) < 0.01 and math.abs(z.Magnitude - 1) < 0.01
end
function Net.Validate(value: unknown): boolean
	if typeof(value) ~= "table" then
		return false
	end
	local r = value :: { [string]: unknown }
	if r.attackSequence ~= nil and (not Surface.IsFinite(r.attackSequence) or (r.attackSequence :: number) < 1 or (r.attackSequence :: number) % 1 ~= 0 or (r.attackSequence :: number) > 9007199254740991) then return false end
	if not ValidWorldCFrame(r.attackPose) then return false end
	if r.targets ~= nil then
		if typeof(r.targets) ~= "table" then return false end
		local list = r.targets :: { unknown }
		if #list > Config.Combat.Melee.MaxTargets then return false end
		local count = 0
		for index, entry in list do
			count += 1
			if count > Config.Combat.Melee.MaxTargets or typeof(index) ~= "number" or index % 1 ~= 0 or index < 1 or index > #list then return false end
			if typeof(entry) ~= "string" or #entry == 0 or #entry > 80 then return false end
		end
		if count ~= #list then return false end
	end
	if r.headshotTargets ~= nil then
		if typeof(r.headshotTargets) ~= "table" then return false end
		local list = r.headshotTargets :: { unknown }
		if #list > Config.Combat.Melee.MaxTargets then return false end
		local count = 0
		for index, entry in list do
			count += 1
			if count > Config.Combat.Melee.MaxTargets or typeof(index) ~= "number" or index % 1 ~= 0 or index < 1 or index > #list then return false end
			if typeof(entry) ~= "string" or #entry == 0 or #entry > 80 then return false end
		end
		if count ~= #list then return false end
	end
	if r.hitPositions ~= nil then
		if typeof(r.hitPositions) ~= "table" then return false end
		local map = r.hitPositions :: { [unknown]: unknown }
		local count = 0
		for key, val in map do
			count += 1
			if count > Config.Combat.Melee.MaxTargets then return false end
			if typeof(key) ~= "string" or #key == 0 or #key > 80 then return false end
			if not ValidWorldVector3(val, 100000) then return false end
		end
	end
	if r.bodyPose~=nil and not BodyPose.ValidateWire(r.bodyPose) then return false end
	if typeof(r.action) ~= "string" or #r.action > 24 then
		return false
	end
	if r.action == "PersonalUpgrade" then
		if typeof(r.category) ~= "string" then return false end
		local maxLevel = GameData.GetMaxUpgradeLevel(r.category)
		return maxLevel >= 2
			and Surface.IsFinite(r.expectedNextLevel) and (r.expectedNextLevel :: number) % 1 == 0
			and (r.expectedNextLevel :: number) >= 2 and (r.expectedNextLevel :: number) <= maxLevel
	end
	if r.action == "BruteUpgrade" then
		if (r.bruteVariant ~= 1 and r.bruteVariant ~= 2) or typeof(r.category) ~= "string" then
			return false
		end
		local maxLevel = GameData.GetBruteMaxUpgradeLevel(r.category)
		return maxLevel >= 2
			and Surface.IsFinite(r.expectedNextLevel) and (r.expectedNextLevel :: number) % 1 == 0
			and (r.expectedNextLevel :: number) >= 2 and (r.expectedNextLevel :: number) <= maxLevel
	end
	if r.action == "Sprint" then
		return typeof(r.sprint) == "boolean"
	end
	if r.facilityId ~= nil and (not Surface.IsFinite(r.facilityId) or (r.facilityId :: number) < 1 or (r.facilityId :: number) % 1 ~= 0) then
		return false
	end
	if r.target ~= nil and (typeof(r.target) ~= "string" or #r.target > 80) then
		return false
	end
	if r.session ~= nil and (typeof(r.session) ~= "string" or #r.session > 80) then
		return false
	end
	if r.version ~= nil and (not Surface.IsFinite(r.version) or (r.version :: number) % 1 ~= 0) then
		return false
	end
	if r.action == "PaintVisual" then
		if not Surface.IsFinite(r.sequence) or (r.sequence :: number) < 1 or (r.sequence :: number) % 1 ~= 0 or not Surface.IsFinite(r.started) then return false end
		if typeof(r.segments) ~= "table" then return false end
		local segments = r.segments :: {unknown}
		if #segments > Config.Paint.Network.VisualBatchSize then return false end
		local count=0
		for index,segment in segments do
			count+=1
			if count>Config.Paint.Network.VisualBatchSize or typeof(index)~="number" or index%1~=0 or index<1 or index>#segments or not VisualRules.Validate(segment) then return false end
		end
		if count~=#segments then return false end
	end
	if r.action == "PaintBrush" then
		if typeof(r.session) ~= "string" or #r.session == 0 or #r.session > 80 then
			return false
		end
		if typeof(r.brushVisible) ~= "boolean" then
			return false
		end
		if r.brushVisible == true then
			if not ValidWorldVector3(r.brushTip, 100000) then
				return false
			end
			if r.brushNormal ~= nil and not ValidWorldVector3(r.brushNormal, 4) then
				return false
			end
			if typeof(r.brushPressed) ~= "boolean" then
				return false
			end
			if r.brushGlow ~= nil and typeof(r.brushGlow) ~= "boolean" then
				return false
			end
		end
		return true
	end
	if r.action == "EndPaint" and r.sequence ~= nil and (not Surface.IsFinite(r.sequence) or (r.sequence :: number) < 0 or (r.sequence :: number) % 1 ~= 0) then return false end
	if r.action == "EndPaint" and r.continuePaint ~= nil and typeof(r.continuePaint) ~= "boolean" then return false end
	if r.action == "ShootingState" then
		return typeof(r.shooting) == "boolean"
	end
	if r.action == "FireBullets" then
		if typeof(r.bullets) ~= "table" then
			return false
		end
		local list = r.bullets :: { unknown }
		if #list < 1 or #list > 9 then
			return false
		end
		local count = 0
		for index, rawBullet in list do
			count += 1
			if count > 9 or typeof(index) ~= "number" or index % 1 ~= 0 or index < 1 or index > #list then
				return false
			end
			if typeof(rawBullet) ~= "table" then
				return false
			end
			local bullet = rawBullet :: { [string]: unknown }
			if not Surface.IsFinite(bullet.bulletId) or (bullet.bulletId :: number) < 1 or (bullet.bulletId :: number) % 1 ~= 0 then
				return false
			end
			if not Surface.IsFinite(bullet.scatterIndex) or (bullet.scatterIndex :: number) < 0 or (bullet.scatterIndex :: number) > 8 or (bullet.scatterIndex :: number) % 1 ~= 0 then
				return false
			end
			if not ValidWorldVector3(bullet.origin, 100000) or not ValidWorldVector3(bullet.direction, 4) then
				return false
			end
			if (bullet.direction :: Vector3).Magnitude < 0.0001 then
				return false
			end
			if bullet.endPosition ~= nil and not ValidWorldVector3(bullet.endPosition, 100000) then
				return false
			end
			if bullet.hits ~= nil then
				if typeof(bullet.hits) ~= "table" then
					return false
				end
				local hitList = bullet.hits :: { unknown }
				if #hitList < 1 or #hitList > Config.Combat.Melee.MaxTargets then
					return false
				end
				local hitCount = 0
				for hitIndex, rawHit in hitList do
					hitCount += 1
					if hitCount > Config.Combat.Melee.MaxTargets or typeof(hitIndex) ~= "number" or hitIndex % 1 ~= 0 or hitIndex < 1 or hitIndex > #hitList then
						return false
					end
					if typeof(rawHit) ~= "table" then
						return false
					end
					local hitEntry = rawHit :: { [string]: unknown }
					if typeof(hitEntry.target) ~= "string" or #hitEntry.target == 0 or #hitEntry.target > 80 then
						return false
					end
					if hitEntry.hitPosition ~= nil and not ValidWorldVector3(hitEntry.hitPosition, 100000) then
						return false
					end
					if hitEntry.isHeadshot ~= nil and typeof(hitEntry.isHeadshot) ~= "boolean" then
						return false
					end
				end
				if hitCount ~= #hitList then
					return false
				end
			end
		end
		return count == #list
	end
	if r.action == "BulletHit" then
		if not Surface.IsFinite(r.bulletId) or (r.bulletId :: number) < 1 or (r.bulletId :: number) % 1 ~= 0 then
			return false
		end
		if typeof(r.target) ~= "string" or #r.target == 0 or #r.target > 80 then
			return false
		end
		if r.hitPosition ~= nil and not ValidWorldVector3(r.hitPosition, 100000) then
			return false
		end
		if r.isHeadshot ~= nil and typeof(r.isHeadshot) ~= "boolean" then
			return false
		end
		return true
	end
	if r.action == "BulletExplode" then
		if not Surface.IsFinite(r.bulletId) or (r.bulletId :: number) < 1 or (r.bulletId :: number) % 1 ~= 0 then
			return false
		end
		if r.hitPosition == nil or not ValidWorldVector3(r.hitPosition, 100000) then
			return false
		end
		return true
	end
	if r.action == "Throw" then
		if typeof(r.target) ~= "string" or not Surface.IsFinite(r.version) or (r.version :: number) % 1 ~= 0 then return false end
		if typeof(r.direction) ~= "Vector3" then return false end
		local direction = r.direction :: Vector3
		if direction.X ~= direction.X or direction.Y ~= direction.Y or direction.Z ~= direction.Z then return false end
		if math.abs(direction.X) > 4 or math.abs(direction.Y) > 4 or math.abs(direction.Z) > 4 then return false end
	end
	if r.action == "Paint" then
		if not ValidOrientation(r.orientation) then return false end
		if not Surface.IsFinite(r.sequence) or (r.sequence :: number) % 1 ~= 0 or (r.sequence :: number) < 1 then return false end
		if r.assistIndex ~= nil or r.assistCoverage ~= nil then
			if not Surface.IsFinite(r.assistIndex) or (r.assistIndex :: number) % 1 ~= 0
				or (r.assistIndex :: number) < 1 or (r.assistIndex :: number) > 4 then return false end
			if not Surface.IsFinite(r.assistCoverage) or (r.assistCoverage :: number) % 1 ~= 0
				or (r.assistCoverage :: number) < 0 then return false end
		end
		local samples = r.samples
		if typeof(samples) ~= "table" then
			return false
		end
		local list = samples :: { unknown }
		if #list > Config.Paint.Network.CoverageBatchSize then
			return false
		end
		local count = 0
		for index, raw in list do
			count += 1
			if count > Config.Paint.Network.CoverageBatchSize or typeof(index) ~= "number" or index % 1 ~= 0 or index < 1 or index > #list then return false end
			if typeof(raw) ~= "table" then
				return false
			end
			local s = raw :: { [string]: unknown }
			if not ValidOrientation(s.orientation) then return false end
			if s.packedInk~=nil and (typeof(s.packedInk)~="boolean" or s.triangle==nil) then return false end
			if s.slice ~= nil and typeof(s.slice) ~= "boolean" then return false end
			if s.breakBefore ~= nil and typeof(s.breakBefore) ~= "boolean" then return false end
			if typeof(s.part) ~= "string" or #s.part > 32 then
				return false
			end
			if not Surface.IsFinite(s.face) or not Surface.IsFinite(s.u) or not Surface.IsFinite(s.v) then
				return false
			end
			local face, u, v = s.face :: number, s.u :: number, s.v :: number
			if s.triangle~=nil then
				if not Surface.IsFinite(s.triangle) or s.surfaceVersion~=Curve.Version then return false end
				local triangle=s.triangle :: number
				if triangle<1 or triangle>960 or triangle%1~=0 or u+v>1.00001 then return false end
			elseif s.surfaceVersion~=nil then return false end
			if face < 1 or face > 6 or face % 1 ~= 0 or u < 0 or u > 1 or v < 0 or v > 1 then
				return false
			end
		end
		if count ~= #list then return false end
	end
	return true
end
function Net.FireRequest(request: Types.Request): ()
	requestEvent:FireServer(request)
end
function Net.RequestPersonalUpgrade(category: string, expectedNextLevel: number): ()
	Net.FireRequest({ action = "PersonalUpgrade", category = category, expectedNextLevel = expectedNextLevel })
end
function Net.RequestBruteUpgrade(variant: number, category: string, expectedNextLevel: number): ()
	Net.FireRequest({ action = "BruteUpgrade", bruteVariant = variant, category = category, expectedNextLevel = expectedNextLevel })
end
function Net.RequestSprint(sprint: boolean): ()
	Net.FireRequest({ action = "Sprint", sprint = sprint })
end
function Net.RequestShootingState(shooting: boolean): ()
	Net.FireRequest({ action = "ShootingState", shooting = shooting })
end
function Net.FireBullets(bullets: { Types.FireBulletNetInfo }): ()
	Net.FireRequest({ action = "FireBullets", bullets = bullets })
end
function Net.FireBulletHit(bulletId: number, targetId: string, hitPosition: Vector3?, isHeadshot: boolean?): ()
	Net.FireRequest({ action = "BulletHit", bulletId = bulletId, target = targetId, hitPosition = hitPosition, isHeadshot = isHeadshot })
end
function Net.FireBulletExplode(bulletId: number, hitPosition: Vector3): ()
	Net.FireRequest({ action = "BulletExplode", bulletId = bulletId, hitPosition = hitPosition })
end
function Net.ConnectRequest(callback: (Player, Types.Request) -> ()): RBXScriptConnection
	return requestEvent.OnServerEvent:Connect(function(player: Player, value: unknown): ()
		if Net.Validate(value) then
			Net.MarkClientReady(player)
			callback(player, value :: Types.Request)
		end
	end)
end
function Net.FireNotify(player: Player, notice: Types.Notice): ()
	if not Net.IsClientReady(player) then
		return
	end
	notifyEvent:FireClient(player, notice)
end
function Net.Broadcast(notice: Types.Notice): ()
	for player in readyPlayers do
		if player.Parent == Players then
			notifyEvent:FireClient(player, notice)
		else
			readyPlayers[player] = nil
		end
	end
end
function Net.ConnectNotify(callback: (Types.Notice) -> ()): RBXScriptConnection
	return notifyEvent.OnClientEvent:Connect(callback)
end
return Net
