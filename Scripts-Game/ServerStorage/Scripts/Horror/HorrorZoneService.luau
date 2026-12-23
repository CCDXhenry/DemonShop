-- 恐怖事件空间区域服务：读取 HorrorMarkers，提供楼层区域判定、楼梯桥接航点、巡逻点与墙面/产蛋锚点
--!strict
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local Shared = ReplicatedStorage.Scripts.Shared
local FixedCamera = require(Shared.FixedCamera)
local HorrorRules = require(Shared.HorrorRules)
local HorrorTypes = require(Shared.HorrorTypes)

local HorrorZoneService = {}

export type WallMarker = {
	id: string,
	model: Instance,
	surface: BasePart,
	cameraPose: BasePart?,
	position: Vector3,
	normal: Vector3,
	isGround: boolean?,
	cframe: CFrame?,
	size: Vector3?,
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

type StairBridge = {
	top: Vector3,
	bottom: Vector3,
	outside: Vector3,
}

local cachedStairBridge: StairBridge? = nil
function HorrorZoneService.GetStairBridge(): StairBridge
	if cachedStairBridge then
		return cachedStairBridge
	end
	local markers = MarkersRoot()
	local nav = if markers then markers:FindFirstChild("Navigation") else nil
	local topPart = if nav then nav:FindFirstChild("StairBridgeTop") else nil
	local botPart = if nav then nav:FindFirstChild("StairBridgeBottom") else nil
	local outPart = if nav then nav:FindFirstChild("StairBridgeOutside") else nil
	local bridge: StairBridge = {
		top = if topPart and topPart:IsA("BasePart") then topPart.Position else Vector3.new(-74.3, 20.3, -31.5),
		bottom = if botPart and botPart:IsA("BasePart") then botPart.Position else Vector3.new(-74.0, 0.4, 11.5),
		outside = if outPart and outPart:IsA("BasePart") then outPart.Position else Vector3.new(-74.3, 20.3, -45.5),
	}
	if markers then
		cachedStairBridge = bridge
	end
	return bridge
end

function HorrorZoneService.ClassifyPosition(pos: Vector3): HorrorTypes.ZoneKind
	local zones = GetZones()
	local bridge = HorrorZoneService.GetStairBridge()
	for _, part in zones.stair do
		if PointInPart(part, pos) and HorrorRules.IsPositionOnStairSlope(pos, bridge.bottom, bridge.top, 1.0) then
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

function HorrorZoneService.GetFogRetreatZones(): { BasePart }
	local markers = MarkersRoot()
	local nav = if markers then markers:FindFirstChild("Navigation") else nil
	if not nav then
		return {}
	end
	local node = nav:FindFirstChild("FogRetreatZones")
	if node then
		if node:IsA("BasePart") then
			return { node }
		end
		return CollectParts(node)
	end
	local single = nav:FindFirstChild("FogRetreatZone")
	if single and single:IsA("BasePart") then
		return { single }
	end
	return {}
end

function HorrorZoneService.SampleFogRetreatPoint(lastPos: Vector3?, minSpacing: number?): Vector3?
	local zones = HorrorZoneService.GetFogRetreatZones()
	if #zones > 0 then
		local totalArea = 0
		for _, z in zones do
			totalArea += math.max(0.01, z.Size.X * z.Size.Z)
		end
		local spacing = minSpacing or 8.0
		local spacingSq = spacing * spacing
		local fallbackCandidate: Vector3? = nil
		for _ = 1, 8 do
			local pick = math.random() * totalArea
			local chosen = zones[#zones]
			for _, z in zones do
				pick -= math.max(0.01, z.Size.X * z.Size.Z)
				if pick <= 0 then
					chosen = z
					break
				end
			end
			local raw = HorrorRules.SamplePointInBox(chosen.CFrame, chosen.Size, 2.0, math.random(), math.random())
			local candidate = raw + Vector3.new(0, 0.2, 0)
			if HorrorZoneService.ClassifyPosition(candidate) == "FirstFloor" then
				fallbackCandidate = candidate
				if lastPos == nil then
					return candidate
				end
				local dx = candidate.X - lastPos.X
				local dz = candidate.Z - lastPos.Z
				if dx * dx + dz * dz >= spacingSq then
					return candidate
				end
			end
		end
		if fallbackCandidate then
			return fallbackCandidate
		end
		return zones[1].Position
	end
	local patrolPts = HorrorZoneService.GetPatrolPoints("Fog")
	local bridge = HorrorZoneService.GetStairBridge()
	local idx = HorrorRules.SelectFarthestPointIndex(patrolPts, bridge.outside)
	if idx then
		return patrolPts[idx]
	end
	return nil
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
			local camPose = FixedCamera.FindMarker(child)
			if surface and surface:IsA("BasePart") then
				local marker: WallMarker = {
					id = child.Name,
					model = child,
					surface = surface,
					cameraPose = camPose,
					position = surface.Position,
					normal = surface.CFrame.LookVector,
					isGround = nil,
					cframe = nil,
					size = nil,
				}
				table.insert(list, marker)
			end
		end
	end
	return list
end

local function GetRitualSpawnZones(): { BasePart }
	local zones: { BasePart } = {}
	local markers = MarkersRoot()
	local events = if markers then markers:FindFirstChild("Events") else nil
	local folder = if events then events:FindFirstChild("RitualSpawnZones") else nil
	if folder then
		local children = folder:GetChildren()
		table.sort(children, function(a: Instance, b: Instance): boolean
			return a.Name < b.Name
		end)
		for _, child in children do
			if child:IsA("BasePart") then
				table.insert(zones, child)
			end
		end
	end
	return zones
end

function HorrorZoneService.FindGroundRitualTemplate(): BasePart?
	local markers = MarkersRoot()
	local events = if markers then markers:FindFirstChild("Events") else nil
	local tpl = if events then events:FindFirstChild("GroundRitualTemplate") else nil
	return if tpl and tpl:IsA("BasePart") then tpl else nil
end

function HorrorZoneService.HideGroundRitualTemplate(): ()
	local tpl = HorrorZoneService.FindGroundRitualTemplate()
	if not tpl then
		return
	end
	tpl.Transparency = 1
	tpl.CanCollide = false
	tpl.CanTouch = false
	tpl.CanQuery = false
	for _, desc in tpl:GetDescendants() do
		if desc:IsA("SurfaceGui") then
			desc.Enabled = false
		end
	end
end

function HorrorZoneService.ResolveGroundRitualSize(fallbackSize: Vector3): Vector3
	local tpl = HorrorZoneService.FindGroundRitualTemplate()
	if not tpl then
		return fallbackSize
	end
	return Vector3.new(
		math.max(1, tpl.Size.X),
		math.max(1, tpl.Size.Y),
		math.max(0.1, tpl.Size.Z)
	)
end

function HorrorZoneService.SampleGroundRitual(size: Vector3, surfaceOffset: number, lastPos: Vector3?): WallMarker?
	local zones = GetRitualSpawnZones()
	if #zones == 0 then
		return nil
	end
	local zone = zones[math.random(1, #zones)]
	local halfX = math.max(0, zone.Size.X * 0.5 - size.X * 0.5)
	local halfZ = math.max(0, zone.Size.Z * 0.5 - size.Y * 0.5)

	local pickedWorld: Vector3? = nil
	for attempt = 1, 6 do
		local rx = if halfX > 0 then (math.random() * 2 - 1) * halfX else 0
		local rz = if halfZ > 0 then (math.random() * 2 - 1) * halfZ else 0
		local candidate = zone.CFrame:PointToWorldSpace(Vector3.new(rx, 0, rz))
		if not lastPos or attempt == 6 then
			pickedWorld = candidate
			break
		end
		local dx = candidate.X - lastPos.X
		local dz = candidate.Z - lastPos.Z
		if dx * dx + dz * dz >= 16 * 16 then
			pickedWorld = candidate
			break
		end
	end
	if not pickedWorld then
		return nil
	end

	local exclude: { Instance } = {}
	for _, z in zones do
		table.insert(exclude, z)
	end
	local runtimeFolder = workspace:FindFirstChild("GameRuntime")
	if runtimeFolder then
		table.insert(exclude, runtimeFolder)
	end
	for _, player in Players:GetPlayers() do
		if player.Character then
			table.insert(exclude, player.Character)
		end
	end
	local rayParams = RaycastParams.new()
	rayParams.FilterType = Enum.RaycastFilterType.Exclude
	rayParams.FilterDescendantsInstances = exclude
	rayParams.IgnoreWater = true

	local rayOrigin = Vector3.new(pickedWorld.X, pickedWorld.Y + zone.Size.Y * 0.5 + 3, pickedWorld.Z)
	local hit = workspace:Raycast(rayOrigin, Vector3.new(0, -24, 0), rayParams)
	local groundY = if hit then hit.Position.Y else (zone.Position.Y - zone.Size.Y * 0.5)

	local centerY = groundY - size.Z * 0.5 + surfaceOffset
	local groundPos = Vector3.new(pickedWorld.X, groundY, pickedWorld.Z)
	local surfaceCFrame = CFrame.lookAlong(Vector3.new(pickedWorld.X, centerY, pickedWorld.Z), Vector3.yAxis, Vector3.new(0, 0, -1))

	local marker: WallMarker = {
		id = "Ground_" .. zone.Name,
		model = zone,
		surface = zone,
		cameraPose = nil,
		position = groundPos,
		normal = Vector3.yAxis,
		isGround = true,
		cframe = surfaceCFrame,
		size = size,
	}
	return marker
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
