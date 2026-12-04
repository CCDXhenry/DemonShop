-- 恐怖事件空间区域服务：读取 HorrorMarkers，提供楼层区域判定、楼梯桥接航点、巡逻点与墙面/产蛋锚点
--!strict
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local Shared = ReplicatedStorage.Scripts.Shared
local HorrorTypes = require(Shared.HorrorTypes)

local HorrorZoneService = {}

export type WallMarker = {
	id: string,
	model: Model,
	surface: BasePart,
	cameraPose: BasePart?,
	position: Vector3,
	normal: Vector3,
}

type ZoneBoxes = {
	stair: { BasePart },
	door: { BasePart },
	basement: { BasePart },
}

local function PointInPart(part: BasePart, pos: Vector3): boolean
	local localPos = part.CFrame:PointToObjectSpace(pos)
	local half = part.Size * 0.5
	return math.abs(localPos.X) <= half.X
		and math.abs(localPos.Y) <= half.Y
		and math.abs(localPos.Z) <= half.Z
end

local function CollectParts(folder: Instance?): { BasePart }
	local list: { BasePart } = {}
	if not folder then
		return list
	end
	for _, child in folder:GetChildren() do
		if child:IsA("BasePart") then
			table.insert(list, child)
		end
	end
	return list
end

local function CollectPositions(folder: Instance?): { Vector3 }
	local list: { Vector3 } = {}
	if not folder then
		return list
	end
	local children = folder:GetChildren()
	table.sort(children, function(a: Instance, b: Instance): boolean
		return a.Name < b.Name
	end)
	for _, child in children do
		if child:IsA("BasePart") then
			table.insert(list, child.Position)
		end
	end
	return list
end

local function MarkersRoot(): Instance?
	local district = workspace:FindFirstChild("NeonContractDistrict")
	return if district then district:FindFirstChild("HorrorMarkers") else nil
end

local cachedZones: ZoneBoxes? = nil
local function GetZones(): ZoneBoxes
	if cachedZones then
		return cachedZones
	end
	local markers = MarkersRoot()
	local zonesFolder = if markers then markers:FindFirstChild("Zones") else nil
	local boxes: ZoneBoxes = {
		stair = CollectParts(if zonesFolder then zonesFolder:FindFirstChild("StairZone") else nil),
		door = CollectParts(if zonesFolder then zonesFolder:FindFirstChild("FirstFloorDoorZone") else nil),
		basement = CollectParts(if zonesFolder then zonesFolder:FindFirstChild("BasementSafeZone") else nil),
	}
	cachedZones = boxes
	return boxes
end

function HorrorZoneService.ClassifyPosition(pos: Vector3): HorrorTypes.ZoneKind
	local zones = GetZones()
	for _, part in zones.stair do
		if PointInPart(part, pos) then
			return "Stair"
		end
	end
	for _, part in zones.door do
		if PointInPart(part, pos) then
			return "FirstFloorDoor"
		end
	end
	for _, part in zones.basement do
		if PointInPart(part, pos) then
			return "BasementSafe"
		end
	end
	if pos.Y <= 11.5 then
		return "BasementSafe"
	end
	return "FirstFloor"
end

function HorrorZoneService.IsBasementLayer(zone: HorrorTypes.ZoneKind): boolean
	return zone == "BasementSafe"
end

function HorrorZoneService.GetStairBridge(): { top: Vector3, bottom: Vector3, outside: Vector3 }
	local markers = MarkersRoot()
	local nav = if markers then markers:FindFirstChild("Navigation") else nil
	local topPart = if nav then nav:FindFirstChild("StairBridgeTop") else nil
	local botPart = if nav then nav:FindFirstChild("StairBridgeBottom") else nil
	local outPart = if nav then nav:FindFirstChild("StairBridgeOutside") else nil
	return {
		top = if topPart and topPart:IsA("BasePart") then topPart.Position else Vector3.new(-74.3, 20.3, -31.5),
		bottom = if botPart and botPart:IsA("BasePart") then botPart.Position else Vector3.new(-74.0, 0.4, 11.5),
		outside = if outPart and outPart:IsA("BasePart") then outPart.Position else Vector3.new(-74.3, 20.3, -45.5),
	}
end

function HorrorZoneService.GetPatrolPoints(kind: "Fog" | "Basement"): { Vector3 }
	local markers = MarkersRoot()
	local nav = if markers then markers:FindFirstChild("Navigation") else nil
	local folder = if nav
		then nav:FindFirstChild(if kind == "Fog" then "FogPatrolPoints" else "BasementPatrolPoints")
		else nil
	local pts = CollectPositions(folder)
	if #pts > 0 then
		return pts
	end
	if kind == "Fog" then
		return {
			Vector3.new(-64, 20.2, -64),
			Vector3.new(-20, 20.2, -64),
			Vector3.new(25, 20.2, -64),
		}
	end
	return {
		Vector3.new(-60, 0.4, 8),
		Vector3.new(-20, 0.4, 8),
		Vector3.new(25, 0.4, 8),
	}
end

function HorrorZoneService.GetBasementRespawnCFrame(): CFrame
	local markers = MarkersRoot()
	local nav = if markers then markers:FindFirstChild("Navigation") else nil
	local pts = CollectPositions(if nav then nav:FindFirstChild("BasementRespawnPoints") else nil)
	if #pts > 0 then
		local picked = pts[math.random(1, #pts)]
		return CFrame.new(picked + Vector3.new(0, 3.2, 0))
	end
	return CFrame.new(-52, 3.6, 6)
end

function HorrorZoneService.GetRitualWalls(): { WallMarker }
	local list: { WallMarker } = {}
	local markers = MarkersRoot()
	local events = if markers then markers:FindFirstChild("Events") else nil
	local wallsFolder = if events then events:FindFirstChild("RitualWalls") else nil
	if not wallsFolder then
		return list
	end
	local children = wallsFolder:GetChildren()
	table.sort(children, function(a: Instance, b: Instance): boolean
		return a.Name < b.Name
	end)
	for _, child in children do
		if child:IsA("Model") then
			local surface = child:FindFirstChild("WallSurface")
			local camPose = child:FindFirstChild("CameraPose")
			if surface and surface:IsA("BasePart") then
				table.insert(list, {
					id = child.Name,
					model = child,
					surface = surface,
					cameraPose = if camPose and camPose:IsA("BasePart") then camPose else nil,
					position = surface.Position,
					normal = surface.CFrame.LookVector,
				})
			end
		end
	end
	return list
end

function HorrorZoneService.GetCageExitNode(cage: string): Vector3
	local markers = MarkersRoot()
	local events = if markers then markers:FindFirstChild("Events") else nil
	local folder = if events then events:FindFirstChild("CageExitNodes") else nil
	local nodeName = if cage == "Chute" then "ChuteExit" else "PoolExit"
	local part = if folder then folder:FindFirstChild(nodeName) else nil
	if part and part:IsA("BasePart") then
		return part.Position
	end
	return if cage == "Chute" then Vector3.new(-58.3, 0.5, -13.5) else Vector3.new(-53.1, 0.5, 14.5)
end

function HorrorZoneService.GetEggSpawnPoints(): { Vector3 }
	local markers = MarkersRoot()
	local events = if markers then markers:FindFirstChild("Events") else nil
	local pts = CollectPositions(if events then events:FindFirstChild("EggSpawnPoints") else nil)
	if #pts > 0 then
		return pts
	end
	return { Vector3.new(-45.0, 0.5, 9.5), Vector3.new(-20.0, 0.5, 6.0) }
end

return HorrorZoneService
