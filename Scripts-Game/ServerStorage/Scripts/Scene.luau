-- 场景契约：静态锚点、街道路面采样、工位放置、存放池边界与安全地面回收
--!strict
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local Physics = require(ReplicatedStorage.Scripts.Shared.PhysicsConfig)
local CageGeometry = require(ReplicatedStorage.Scripts.Shared.CageGeometry)
local ThrowArc = require(ReplicatedStorage.Scripts.Shared.ThrowArc)
local Config = require(ReplicatedStorage.Scripts.Shared.GameConfig)
local PaintRotation = require(ReplicatedStorage.Scripts.Shared.PaintRotation)
local BodyPlacementMarkers = require(ReplicatedStorage.Scripts.Shared.BodyPlacementMarkers)
local FixedCamera = require(ReplicatedStorage.Scripts.Shared.FixedCamera)
local StreetZones = require(script.Parent.StreetWalkZones)
local Scene = {}
local district = workspace:WaitForChild("NeonContractDistrict")
local pool = district:WaitForChild("SoulHoldingPool")
local StreetFloorProbeSpacing = 2.5
local PointRowBand = 0.5 -- 同一排点位的高度差上限，studs
local ChuteFallbackLanding = Vector3.new(-58.29, 1.65, -27.19)
local ChuteSpawnSpread = 1.8
local ChuteEdgeClearance = 2.5
local ChuteFallTolerance = 4
local ShelfPivotOffset = -0.125 -- 相对符文托位下调瓶身枢轴（1.5倍大瓶贴合托盘表面），studs
local function Part(root: Instance, name: string): BasePart
	local p = root:WaitForChild(name)
	assert(p:IsA("BasePart"))
	return p
end
local function TopThenLeft(a: BasePart, b: BasePart): boolean
	if math.abs(a.Position.Y - b.Position.Y) > PointRowBand then
		return a.Position.Y > b.Position.Y
	end
	return a.Position.X < b.Position.X
end
Scene.District = district
Scene.Deck = Part(district:WaitForChild("deck"):WaitForChild("Generated"):WaitForChild("Street"):WaitForChild("Raised Street Deck With Stair Void"), "Box_005")
local function ReadStreetWalkZones(): { StreetZones.Zone }
	local zones: { StreetZones.Zone } = {}
	local folder = district:FindFirstChild("StreetWalkZones")
	if folder and folder:IsA("Folder") then
		for _, part in folder:GetChildren() do
			if part:IsA("BasePart") and part.CFrame.UpVector.Y > 0.9999 then
				table.insert(zones, StreetZones.New(part.CFrame, part.Size))
				part.Transparency = 1
				part.CanCollide = false
				part.CanTouch = false
				part.CanQuery = false
			end
		end
	end
	if #zones == 0 then
		local deck = Scene.Deck
		local surface = deck.CFrame * CFrame.new(0, deck.Size.Y / 2, 0)
		local usable = Vector3.new(math.max(0.1, deck.Size.X - 8), deck.Size.Y, math.max(0.1, deck.Size.Z - 8))
		table.insert(zones, StreetZones.New(surface, usable))
	end
	return zones
end
local streetZones = ReadStreetWalkZones()

-- 只用静态街区找路，玩家和其他假人经过时不反复改变巡游方向。
local function CreateStreetCastParams(): RaycastParams
	local params = RaycastParams.new()
	params.FilterType = Enum.RaycastFilterType.Include
	params.FilterDescendantsInstances = { district }
	params.RespectCanCollide = true
	params.CollisionGroup = Physics.WalkingNpcGroup
	return params
end

local streetCastParams = CreateStreetCastParams()

function Scene.StreetFloor(point: Vector3): Vector3?
	local hit = workspace:Raycast(point + Vector3.new(0, 5, 0), Vector3.new(0, -7, 0), streetCastParams)
	if hit and hit.Normal.Y > 0.6 and math.abs(hit.Position.Y - point.Y) <= 1.25 then return hit.Position end
	return nil
end

function Scene.StreetPoint(random: Random): Vector3
	local point = assert(StreetZones.Sample(streetZones, random))
	for _ = 1, 8 do
		local floor = Scene.StreetFloor(point)
		if floor then return floor end
		point = assert(StreetZones.Sample(streetZones, random))
	end
	-- 刷出和移动的调用方会拒绝没有可站立地面的目标。
	return point
end

function Scene.IsInStreetWalkZones(position: Vector3, margin: number?): boolean
	return StreetZones.Contains(streetZones, position, margin)
end

function Scene.ClampToStreetWalkZones(position: Vector3): Vector3?
	local nearest = StreetZones.Closest(streetZones, position, 1.25)
	local floor = nearest and Scene.StreetFloor(nearest)
	if floor then return floor end
	local best: Vector3? = nil
	local distance = math.huge
	for _, zone in streetZones do
		for _, point in { StreetZones.Clamp(zone, position, 1.25), zone.frame.Position } do
			local candidate = Scene.StreetFloor(point)
			if candidate and (candidate - position).Magnitude < distance then
				best, distance = candidate, (candidate - position).Magnitude
			end
		end
	end
	return best
end

function Scene.StreetRoute(from: Vector3, target: Vector3, recovering: boolean?): Vector3?
	local floor = Scene.StreetFloor(target)
	if not floor or not Scene.IsInStreetWalkZones(floor) then return nil end
	if not recovering and not StreetZones.CoversSegment(streetZones, from, floor) then return nil end
	local horizontal = Vector3.new(floor.X - from.X, 0, floor.Z - from.Z)
	local distance = horizontal.Magnitude
	if distance > 0.01 then
		local frame = CFrame.lookAlong(from + Vector3.new(0, 0.15, 0), horizontal)
		if workspace:Blockcast(frame, Vector3.new(2.5, 4.1, 1.2), horizontal, streetCastParams) then return nil end
		local steps = math.ceil(distance / StreetFloorProbeSpacing)
		local startFloor = Vector3.new(from.X, floor.Y, from.Z)
		for step = 1, steps - 1 do
			local support = Scene.StreetFloor(startFloor:Lerp(floor, step / steps))
			if not support or (not recovering and not Scene.IsInStreetWalkZones(support)) then return nil end
		end
	end
	return floor
end

export type InterestPoint = StreetZones.InterestPoint
export type TunnelSide = "East" | "West"

type TunnelSpec = {
	side: TunnelSide,
	sign: number,
	protectX: number,
	spawnX: number,
	portalX: number,
	zMin: number,
	zMax: number,
	floorY: number,
}

local function BuildTunnelSpec(side: TunnelSide, model: Model?): TunnelSpec?
	if not model then
		return nil
	end
	local sign = if side == "East" then 1 else -1
	local header = model:FindFirstChild("EntranceHeader")
	local blocker = model:FindFirstChild("BlackExitBlocker")
	local protectX = if header and header:IsA("BasePart")
		then (if side == "East" then header.Position.X - 1.3 else header.Position.X + 1.1)
		else (if side == "East" then 87.5 else -84.5)
	local spawnX: number
	if blocker and blocker:IsA("BasePart") then
		if side == "East" then
			local innerFace = blocker.Position.X - blocker.Size.X * 0.5
			spawnX = math.max(innerFace - 2.8, protectX + 2.5)
		else
			local innerFace = blocker.Position.X + blocker.Size.X * 0.5
			spawnX = math.min(innerFace + 2.8, protectX - 2.5)
		end
	else
		spawnX = if side == "East" then 96.75 else -93.55
	end
	local portalX = if side == "East" then 78.5 else -78.5
	local zMin = if side == "East" then -82.0 else -72.5
	local zMax = if side == "East" then -53.0 else -61.5
	local margin = math.max(0, (Config.Npc.Street.TunnelSpawnZMargin or 4.0) - 4.0)
	if margin > 0 and zMax - zMin > margin * 2 + 2 then
		zMin += margin
		zMax -= margin
	end
	local floorY = 20.08
	local probe = Scene.StreetFloor(Vector3.new(portalX, floorY, (zMin + zMax) * 0.5))
	if probe then
		floorY = probe.Y
	end
	return {
		side = side,
		sign = sign,
		protectX = protectX,
		spawnX = spawnX,
		portalX = portalX,
		zMin = zMin,
		zMax = zMax,
		floorY = floorY,
	}
end

local upperStreet = district:FindFirstChild("UpperStreetCompletion")
local eastTunnelSpec = BuildTunnelSpec("East", if upperStreet then upperStreet:FindFirstChild("EastTunnel") :: Model? else nil)
local westTunnelSpec = BuildTunnelSpec("West", if upperStreet then upperStreet:FindFirstChild("WestTunnel") :: Model? else nil)

local function GetTunnelSpec(side: TunnelSide): TunnelSpec?
	return if side == "East" then eastTunnelSpec else westTunnelSpec
end

local function SnapTunnelFloor(x: number, y: number, z: number): Vector3
	local raw = Vector3.new(x, y, z)
	return Scene.StreetFloor(raw) or raw
end

function Scene.HasStreetTunnels(): boolean
	return eastTunnelSpec ~= nil and westTunnelSpec ~= nil
end

function Scene.IsInTunnelProtectedZone(position: Vector3): boolean
	if eastTunnelSpec and position.X > eastTunnelSpec.protectX then
		return true
	end
	if westTunnelSpec and position.X < westTunnelSpec.protectX then
		return true
	end
	return false
end

function Scene.NearestTunnelSide(position: Vector3): TunnelSide
	local eastX = if eastTunnelSpec then eastTunnelSpec.protectX else 87.5
	local westX = if westTunnelSpec then westTunnelSpec.protectX else -84.5
	return if math.abs(position.X - eastX) <= math.abs(position.X - westX) then "East" else "West"
end

function Scene.SampleTunnelSpawn(side: TunnelSide, random: Random, avoidZ: number?): (Vector3, Vector3)
	local spec = assert(GetTunnelSpec(side), "Missing tunnel spec")
	local spawnZ = random:NextNumber(spec.zMin, spec.zMax)
	if avoidZ ~= nil and spec.zMax - spec.zMin > 6 then
		for _ = 1, 6 do
			if math.abs(spawnZ - avoidZ) >= 4.5 then
				break
			end
			spawnZ = random:NextNumber(spec.zMin, spec.zMax)
		end
	end
	local portalZ = math.clamp(spawnZ + random:NextNumber(-3.5, 3.5), spec.zMin, spec.zMax)
	local spawnPos = SnapTunnelFloor(spec.spawnX, spec.floorY, spawnZ)
	local portalPos = SnapTunnelFloor(spec.portalX, spec.floorY, portalZ)
	return spawnPos, portalPos
end

function Scene.SampleTunnelExit(side: TunnelSide, currentZ: number, random: Random): (Vector3, Vector3)
	local spec = assert(GetTunnelSpec(side), "Missing tunnel spec")
	local approachZ = math.clamp(currentZ + random:NextNumber(-3.5, 3.5), spec.zMin, spec.zMax)
	local deepZ = math.clamp(approachZ + random:NextNumber(-2.5, 2.5), spec.zMin, spec.zMax)
	local approachPos = SnapTunnelFloor(spec.portalX, spec.floorY, approachZ)
	local deepExitPos = SnapTunnelFloor(spec.spawnX, spec.floorY, deepZ)
	return approachPos, deepExitPos
end

function Scene.IsAlignedForTunnelEntry(side: TunnelSide, position: Vector3): boolean
	local spec = GetTunnelSpec(side)
	if not spec then
		return false
	end
	return position.Z >= spec.zMin - 0.5
		and position.Z <= spec.zMax + 0.5
		and math.abs(position.X - spec.portalX) <= 9.0
end

function Scene.SampleForwardStreetPoint(from: Vector3, dirX: number, random: Random): Vector3?
	for _ = 1, 12 do
		local x = from.X + dirX * random:NextNumber(20, 45)
		local z = math.clamp(from.Z + random:NextNumber(-14, 14), -82, -52)
		local candidate = Scene.StreetRoute(from, Vector3.new(x, from.Y, z))
		if candidate then
			return candidate
		end
	end
	return nil
end

function Scene.StreetBoundaryPush(position: Vector3, margin: number?): Vector3
	return StreetZones.BoundaryPush(streetZones, position, margin or 1.4)
end

Scene.PoolDrop = Part(pool, "DropPointAnchor")
Scene.PoolPickup = Part(pool, "PickupPointAnchor")
Scene.PoolFloor = Part(pool, "PoolFloor")
Scene.PoolAirWalls = pool:FindFirstChild("AirWalls")
local tableModel = district:WaitForChild("RuneBodyTable")
Scene.TableModel = tableModel
Scene.Table = Part(tableModel, "BodyPlacementAnchor")
Scene.TableInteract = Part(tableModel, "TransferStartAnchor")
local tableSlotSpecs = BodyPlacementMarkers.ReadSlotSpecs(tableModel, Scene.Table)
BodyPlacementMarkers.HideAll(tableModel)
FixedCamera.HideAll(district)
Scene.Altar = Part(district:WaitForChild("SoulConversionAltar"), "BodyArrivalAnchor")
local altarRest = Part(district:WaitForChild("SoulConversionAltar"), "BodyRest")
Scene.AltarMouth = altarRest:WaitForChild("FurnaceMouth") :: Attachment
local display = district:WaitForChild("SoulCrystalDisplay")
Scene.Shelf = Part(display, "StockPickupAnchor")
local potionPointFolder = display:WaitForChild("PotionPoints")
local potionPoints: { BasePart } = {}
for _, child in potionPointFolder:GetChildren() do
	if child:IsA("BasePart") then
		table.insert(potionPoints, child)
	end
end
table.sort(potionPoints, TopThenLeft)
assert(#potionPoints > 0, "SoulCrystalDisplay.PotionPoints is empty")
Scene.Spawn = Part(district, "StreetSpawn")
local sigil = Part(district, "SummoningSubmitAnchor")
Scene.SigilPosition = sigil.Position
local function PromptRange(anchor: BasePart): number
	local prompt = anchor:FindFirstChild("WorldInteractionPrompt")
	if prompt and prompt:IsA("ProximityPrompt") and prompt.MaxActivationDistance > 0 then
		return prompt.MaxActivationDistance
	end
	return Config.Player.Interaction.Range
end
local function OptionalPart(root: Instance?, ...: string): BasePart?
	local current: Instance? = root
	for i = 1, select("#", ...) do
		if not current then
			return nil
		end
		local name = select(i, ...)
		current = current:FindFirstChild(name)
	end
	return if current and current:IsA("BasePart") then current else nil
end
local function OptionalModel(root: Instance?, ...: string): Model?
	local current: Instance? = root
	for i = 1, select("#", ...) do
		if not current then
			return nil
		end
		local name = select(i, ...)
		current = current:FindFirstChild(name)
	end
	return if current and current:IsA("Model") then current else nil
end
local autoLine = district:FindFirstChild("AutomationLine")
Scene.AutomationLine = autoLine
Scene.FastChuteCover = OptionalModel(autoLine, "FastChuteCover")
Scene.FastChuteOpening = OptionalPart(autoLine, "FastChuteOpening")
Scene.ChuteBaffles = if autoLine then autoLine:FindFirstChild("ChuteThrowBaffles") else nil
Scene.ChuteTopDrop = OptionalPart(autoLine, "ChuteTopDropAnchor")
Scene.ChutePrompt = OptionalPart(autoLine, "ChutePromptAnchor")
Scene.FastChuteLanding = OptionalModel(autoLine, "FastChuteLanding")
Scene.ChuteAirWalls = if Scene.FastChuteLanding then Scene.FastChuteLanding:FindFirstChild("AirWalls") else nil
Scene.ChuteDropZone = OptionalPart(autoLine, "FastChuteLanding", "DropZone")
Scene.ChuteLanding = OptionalPart(autoLine, "FastChuteLanding", "LandingAnchor")
Scene.ChutePickup = OptionalPart(autoLine, "FastChuteLanding", "ChutePickupAnchor")
Scene.AutoRuneMachine = OptionalModel(autoLine, "AutoRuneMachine")
Scene.AutoIntakeBelt = OptionalPart(autoLine, "AutoRuneMachine", "Colliders", "IntakeBelt")
Scene.AutoIntakeEntry = OptionalPart(autoLine, "AutoRuneMachine", "AutoIntakeEntryAnchor")
Scene.AutoIntakeRampStart = OptionalPart(autoLine, "AutoRuneMachine", "AutoIntakeRampStartAnchor")
Scene.AutoIntakeRampTop = OptionalPart(autoLine, "AutoRuneMachine", "AutoIntakeRampTopAnchor")
Scene.AutoWorkBedCollider = OptionalPart(autoLine, "AutoRuneMachine", "Colliders", "WorkBed")
Scene.AutoRuneWorkBed = OptionalPart(autoLine, "AutoRuneMachine", "WorkBedAnchor")
Scene.AutoOutputBelt = OptionalPart(autoLine, "AutoRuneMachine", "Colliders", "Ramp")
	or OptionalPart(autoLine, "AutoSmelterMachine", "Colliders", "FurnaceBelt")
Scene.AutoRuneOutputPad = OptionalPart(autoLine, "AutoRuneMachine", "OutputPadAnchor")
Scene.AutoRuneOutputPrompt = OptionalPart(autoLine, "AutoRuneMachine", "OutputPromptAnchor")
Scene.AutoSmelterMachine = OptionalModel(autoLine, "AutoSmelterMachine")
Scene.AutoTransferRamp = OptionalPart(autoLine, "AutoRuneMachine", "TransferRampAnchor")
Scene.AutoTransferRampTop = OptionalPart(autoLine, "AutoRuneMachine", "TransferRampTopAnchor")
Scene.AutoTransferPass = OptionalPart(autoLine, "AutoRuneMachine", "TransferPassAnchor")
Scene.AutoSmelterInlet = OptionalPart(autoLine, "AutoSmelterMachine", "FurnaceInletAnchor")
Scene.AutoPotionRack = OptionalModel(Scene.AutoSmelterMachine, "AutoPotionRack")
Scene.AutoSmelterCenter = OptionalPart(autoLine, "AutoSmelterMachine", "MachineCenterAnchor")
Scene.AutoShelfPickup = OptionalPart(Scene.AutoPotionRack, "AutoShelfPickupAnchor")
Scene.BrutePost = OptionalModel(autoLine, "BrutePost")
Scene.Brute1Spawn = OptionalPart(autoLine, "BrutePost", "Brute1SpawnAnchor")
Scene.Brute2Spawn = OptionalPart(autoLine, "BrutePost", "Brute2SpawnAnchor")
Scene.ClerkSpawn = OptionalPart(autoLine, "ClerkSpawnAnchor")
Scene.Noodles = OptionalModel(district, "UpperStreetCompletion", "NewShop_Noodles")
Scene.FastChuteDoor = OptionalModel(Scene.Noodles, "Bldg_E_Bot_15_GarageDoor_a")
Scene.FastChuteDoorRollup = OptionalPart(Scene.FastChuteDoor, "Bldg_A_Bot_15_GarageDoor_a_rollup")
local autoPotionPoints: { BasePart } = {}
local autoPotionFolder = if Scene.AutoPotionRack then Scene.AutoPotionRack:FindFirstChild("PotionPoints") else nil
if autoPotionFolder then
	for _, child in autoPotionFolder:GetChildren() do
		if child:IsA("BasePart") then
			table.insert(autoPotionPoints, child)
		end
	end
	table.sort(autoPotionPoints, TopThenLeft)
end
local unlockPads: { [number]: Model } = {}
local unlockPadsByFacility: { [number]: { Model } } = {}
local allUnlockPads: { Model } = {}
local padsFolder = if autoLine then autoLine:FindFirstChild("UnlockPads") else nil
if padsFolder then
	local padModels: { Model } = {}
	for _, child in padsFolder:GetChildren() do
		if child:IsA("Model") then
			table.insert(padModels, child)
		end
	end
	table.sort(padModels, function(a: Model, b: Model): boolean
		return a.Name < b.Name
	end)
	for _, child in padModels do
		local fid = child:GetAttribute("FacilityId")
		if typeof(fid) == "number" and fid >= 1 and fid % 1 == 0 then
			if not unlockPads[fid] then
				unlockPads[fid] = child
			end
			local list = unlockPadsByFacility[fid]
			if not list then
				list = {}
				unlockPadsByFacility[fid] = list
			end
			table.insert(list, child)
			table.insert(allUnlockPads, child)
		end
	end
end
Scene.UnlockPads = unlockPads
Scene.UnlockPadsByFacility = unlockPadsByFacility
Scene.AllUnlockPads = allUnlockPads
function Scene.GetUnlockPads(facilityId: number): { Model }
	return unlockPadsByFacility[facilityId] or {}
end
local facilityLights: { [number]: Folder } = {}
local lightsFolder = if autoLine then autoLine:FindFirstChild("FacilityLights") else nil
if lightsFolder then
	for _, child in lightsFolder:GetChildren() do
		if child:IsA("Folder") then
			local fid = child:GetAttribute("FacilityId")
			if typeof(fid) == "number" and fid >= 1 and fid % 1 == 0 then
				facilityLights[fid] = child
			end
		end
	end
end
Scene.FacilityLights = facilityLights
local stationRanges: { [string]: number } = {
	Pool = PromptRange(Scene.PoolPickup),
	Table = PromptRange(Scene.TableInteract),
	Altar = PromptRange(Scene.Altar),
	Shelf = PromptRange(Scene.Shelf),
	Sigil = PromptRange(sigil),
	Chute = if Scene.ChutePrompt then PromptRange(Scene.ChutePrompt) else Config.Player.Interaction.Range,
	ChutePickup = if Scene.ChutePickup then PromptRange(Scene.ChutePickup) else Config.Player.Interaction.Range,
	AutoOutput = if Scene.AutoRuneOutputPrompt then PromptRange(Scene.AutoRuneOutputPrompt) else Config.Player.Interaction.Range,
	AutoShelf = if Scene.AutoShelfPickup then PromptRange(Scene.AutoShelfPickup) else Config.Player.Interaction.Range,
}
Scene.StationRanges = stationRanges
local stationAnchors: { [string]: BasePart } = {
	Pool = Scene.PoolPickup,
	Table = Scene.TableInteract,
	Altar = Scene.Altar,
	Shelf = Scene.Shelf,
	Sigil = sigil,
}
if Scene.ChutePrompt then
	stationAnchors.Chute = Scene.ChutePrompt
end
if Scene.AutoRuneOutputPrompt then
	stationAnchors.AutoOutput = Scene.AutoRuneOutputPrompt
end
if Scene.AutoShelfPickup then
	stationAnchors.AutoShelf = Scene.AutoShelfPickup
end
local stationModels: { [string]: Instance } = {
	Pool = pool,
	Table = tableModel,
	Altar = district:WaitForChild("SoulConversionAltar"),
	Shelf = display,
	Sigil = sigil,
}
if Scene.FastChuteCover then
	stationModels.Chute = Scene.FastChuteCover
end
if Scene.AutoRuneMachine then
	stationModels.AutoOutput = Scene.AutoRuneMachine
end
if Scene.AutoPotionRack then
	stationModels.AutoShelf = Scene.AutoPotionRack
elseif Scene.AutoSmelterMachine then
	stationModels.AutoShelf = Scene.AutoSmelterMachine
end
local stationBoxCache: { [string]: { cf: CFrame, size: Vector3 } } = {}
for key, inst in stationModels do
	if inst:IsA("Model") then
		local ok, cf, size = pcall(function(): (CFrame, Vector3)
			return inst:GetBoundingBox()
		end)
		if ok then
			stationBoxCache[key] = { cf = cf, size = size }
		end
	elseif inst:IsA("BasePart") then
		stationBoxCache[key] = { cf = inst.CFrame, size = inst.Size }
	end
end
function Scene.StationDistance(target: string, point: Vector3): number
	local anchor = stationAnchors[target]
	local best = if anchor then (point - anchor.Position).Magnitude else math.huge
	local box = stationBoxCache[target]
	if box then
		local localPos = box.cf:PointToObjectSpace(point)
		local half = box.size * 0.5
		local clamped = Vector3.new(
			math.clamp(localPos.X, -half.X, half.X),
			math.clamp(localPos.Y, -half.Y, half.Y),
			math.clamp(localPos.Z, -half.Z, half.Z)
		)
		local closest = box.cf:PointToWorldSpace(clamped)
		local surfaceDist = (point - closest).Magnitude
		if surfaceDist < best then
			best = surfaceDist
		end
	end
	return best
end
function Scene.StationRange(target: string): number
	local range = Scene.StationRanges[target]
	if typeof(range) == "number" and range > 0 then
		return range
	end
	return Config.Player.Interaction.Range
end
function Scene.TableSlot(slot: number?): BodyPlacementMarkers.SlotSpec
	local index = slot or 1
	return tableSlotSpecs[index] or tableSlotSpecs[1]
end
function Scene.TablePose(slot: number?): CFrame
	local index = slot or 1
	local spec = tableSlotSpecs[index]
	if spec then
		return spec.pose
	end
	return tableSlotSpecs[1].pose + (PaintRotation.BatchOffset(index) or Vector3.zero)
end
function Scene.CameraPose(_count: number?): CFrame
	local markerPose = FixedCamera.GetCFrame(Scene.TableModel)
	if markerPose then
		return markerPose
	end
	return PaintRotation.CameraPose(Scene.Table.Position, 1)
end
function Scene.PoolPose(slot: number): CFrame
	return CFrame.new(Scene.PoolPickup.Position + Vector3.new(((slot - 1) % 4 - 1.5) * 4, 1.7, -5 - math.floor((slot - 1) / 4) * 4))
		* CFrame.Angles(math.pi / 2, 0, 0)
end
local function ScoreDropCandidates(
	frame: CFrame,
	safeX: number,
	safeZ: number,
	floorTopLocalY: number,
	clearance: number,
	maxLocalY: number,
	random: Random,
	occupied: { Vector3 }?,
	avoidPlayers: { Vector3 }?
): (number, number, number)
	local localOccupied: { Vector3 } = {}
	if occupied then
		for _, pos in occupied do
			table.insert(localOccupied, frame:PointToObjectSpace(pos))
		end
	end
	local localPlayers: { Vector3 } = {}
	if avoidPlayers then
		for _, pos in avoidPlayers do
			table.insert(localPlayers, frame:PointToObjectSpace(pos))
		end
	end
	local cfg = Physics.Cage
	local count = cfg.DropCandidateCount
	local bestScore = -math.huge
	local bestX, bestY, bestZ = 0, floorTopLocalY + clearance, 0
	for _ = 1, count do
		local cx = random:NextNumber(-safeX, safeX)
		local cz = random:NextNumber(-safeZ, safeZ)
		local localTopY = floorTopLocalY
		for _, op in localOccupied do
			local dx, dz = op.X - cx, op.Z - cz
			if dx * dx + dz * dz <= cfg.DropLocalHeightRadius * cfg.DropLocalHeightRadius then
				localTopY = math.max(localTopY, op.Y)
			end
		end
		local cy = math.clamp(math.max(floorTopLocalY + clearance, localTopY + cfg.DropLayerStep), floorTopLocalY + clearance, maxLocalY)
		local minBodyDist = cfg.DropMinSpacing * 1.5
		for _, op in localOccupied do
			if math.abs(op.Y - cy) <= cfg.DropLayerStep * 1.5 then
				local dist = math.sqrt((op.X - cx) ^ 2 + (op.Z - cz) ^ 2)
				minBodyDist = math.min(minBodyDist, dist)
			end
		end
		local minPlayerDist = cfg.PlayerAvoidRadius
		for _, pp in localPlayers do
			local dist = math.sqrt((pp.X - cx) ^ 2 + (pp.Z - cz) ^ 2)
			minPlayerDist = math.min(minPlayerDist, dist)
		end
		local score = -(localTopY - floorTopLocalY) * 2.5
			+ math.min(minBodyDist, cfg.DropMinSpacing * 1.5) * 1.8
			- (if minBodyDist < cfg.DropMinSpacing then (cfg.DropMinSpacing - minBodyDist) * 3.0 else 0)
			- (if minPlayerDist < cfg.PlayerAvoidRadius then (cfg.PlayerAvoidRadius - minPlayerDist) * 4.0 else 0)
		if score > bestScore then
			bestScore = score
			bestX, bestY, bestZ = cx, cy, cz
		end
	end
	return bestX, bestY, bestZ
end

local function SampleCageDropPose(
	floor: BasePart,
	inset: number,
	random: Random,
	occupied: { Vector3 }?,
	avoidPlayers: { Vector3 }?,
	clearance: number
): CFrame
	local innerX, innerZ = CageGeometry.InnerHalfSize(floor.Size, inset)
	local margin = Physics.Cage.BodyEdgeMargin
	local safeX = math.max(0.5, innerX - margin)
	local safeZ = math.max(0.5, innerZ - margin)
	local floorTopLocalY = floor.Size.Y * 0.5
	local maxLocalY = math.max(floorTopLocalY + clearance, Physics.Cage.WallHeight - floorTopLocalY - 3)
	local bestX, bestY, bestZ = ScoreDropCandidates(
		floor.CFrame,
		safeX,
		safeZ,
		floorTopLocalY,
		clearance,
		maxLocalY,
		random,
		occupied,
		avoidPlayers
	)
	local yaw = random:NextNumber(-math.pi, math.pi)
	return floor.CFrame
		* CFrame.new(bestX, bestY, bestZ)
		* CFrame.Angles(0, yaw, 0)
		* CFrame.Angles(math.pi / 2 + random:NextNumber(-0.22, 0.22), 0, random:NextNumber(-0.22, 0.22))
end

function Scene.PoolDropTarget(random: Random, occupied: { Vector3 }?, avoidPlayers: { Vector3 }?): CFrame
	return SampleCageDropPose(Scene.PoolFloor, Physics.Cage.PoolWallInset, random, occupied, avoidPlayers, Physics.PoolTossClearance)
end

function Scene.ChuteDropTarget(random: Random, occupied: { Vector3 }?, avoidPlayers: { Vector3 }?, fromOpening: boolean?): CFrame
	local zone = Scene.ChuteDropZone
	if not zone then
		return Scene.ChuteDropPose(random)
	end
	if fromOpening and Scene.FastChuteOpening then
		local opening = Scene.FastChuteOpening
		local margin = Physics.Cage.BodyEdgeMargin + 0.4
		local safeX = math.max(0.5, opening.Size.X * 0.5 - margin)
		local safeZ = math.max(0.5, opening.Size.Z * 0.5 - margin)
		local floorTopLocalY = zone.Size.Y * 0.5
		local maxLocalY = math.max(floorTopLocalY + Physics.PoolTossClearance, Physics.Cage.WallHeight - floorTopLocalY - 3)
		local bestX, _, bestZ = ScoreDropCandidates(
			zone.CFrame,
			safeX,
			safeZ,
			floorTopLocalY,
			Physics.PoolTossClearance,
			maxLocalY,
			random,
			occupied,
			avoidPlayers
		)
		local zoneWorld = zone.CFrame:PointToWorldSpace(Vector3.new(bestX, 0, bestZ))
		local openLocal = opening.CFrame:PointToObjectSpace(zoneWorld)
		local clampedX = math.clamp(openLocal.X, -safeX, safeX)
		local clampedZ = math.clamp(openLocal.Z, -safeZ, safeZ)
		local dropWorld = opening.CFrame:PointToWorldSpace(Vector3.new(clampedX, opening.Size.Y * 0.5 + 0.4, clampedZ))
		local yaw = random:NextNumber(-math.pi, math.pi)
		return CFrame.new(dropWorld)
			* CFrame.Angles(0, yaw, 0)
			* CFrame.Angles(math.pi / 2 + random:NextNumber(-0.22, 0.22), 0, random:NextNumber(-0.22, 0.22))
	end
	return SampleCageDropPose(zone, Physics.Cage.ChuteWallInset, random, occupied, avoidPlayers, Physics.PoolTossClearance)
end
function Scene.CageInset(cage: string): number
	return if cage == "Pool" then Physics.Cage.PoolWallInset else Physics.Cage.ChuteWallInset
end

function Scene.CageFloor(cage: string): BasePart?
	return if cage == "Pool" then Scene.PoolFloor else Scene.ChuteDropZone
end

function Scene.IsSoftCageEnabled(cage: string): boolean
	if cage == "Pool" then
		return Scene.PoolAirWalls ~= nil and Scene.PoolAirWalls:GetAttribute("SoftCageEnabled") ~= false
	end
	return Scene.ChuteAirWalls ~= nil and Scene.ChuteAirWalls:GetAttribute("SoftCageEnabled") == true
end

function Scene.CageAt(position: Vector3, allowChute: boolean): string?
	local floor, chute = Scene.PoolFloor, Scene.ChuteDropZone
	if Scene.IsSoftCageEnabled("Pool") and CageGeometry.Contains(floor.CFrame, floor.Size, position, Physics.Cage.PoolWallInset) then return "Pool" end
	if allowChute and Scene.IsSoftCageEnabled("Chute") and chute and CageGeometry.Contains(chute.CFrame, chute.Size, position, Physics.Cage.ChuteWallInset) then return "Chute" end
	return nil
end

function Scene.CageRetains(cage: string, position: Vector3): boolean
	local floor = Scene.CageFloor(cage)
	return floor ~= nil and CageGeometry.Retains(floor.CFrame, floor.Size, position, Scene.CageInset(cage))
end

function Scene.ClampToCage(cage: string, position: Vector3): Vector3?
	local floor = Scene.CageFloor(cage)
	if not floor then return nil end
	return CageGeometry.ClampInside(floor.CFrame, floor.Size, Scene.CageInset(cage), position)
end

function Scene.SetChuteBarriersEnabled(enabled: boolean): ()
	local airWalls, baffles = Scene.ChuteAirWalls, Scene.ChuteBaffles
	if airWalls then
		airWalls:SetAttribute("SoftCageEnabled", enabled)
		for _, wall in airWalls:GetChildren() do
			if wall:IsA("BasePart") then
				wall.CanCollide = false
				wall.CanQuery = false
				wall.CanTouch = false
			end
		end
	end
	if baffles then
		for _, wall in baffles:GetChildren() do
			if wall:IsA("BasePart") then wall.CanCollide, wall.CanQuery, wall.CanTouch = enabled, enabled, enabled end
		end
	end
end

function Scene.PoolContainsStrict(position: Vector3): boolean
	local floor = Scene.PoolFloor
	return ThrowArc.InsidePoolStrict(floor.CFrame, floor.Size, position, Physics.PoolStackHeight)
end
function Scene.PoolContains(position: Vector3): boolean
	local floor = Scene.PoolFloor
	local localPosition = floor.CFrame:PointToObjectSpace(position)
	local half = floor.Size * 0.5
	local pad = 1.5
	return math.abs(localPosition.X) <= half.X + pad
		and math.abs(localPosition.Z) <= half.Z + pad
		and localPosition.Y >= -2
		and localPosition.Y <= half.Y + Physics.PoolStackHeight + 2
end
function Scene.PoolBasinContains(position: Vector3): boolean
	if not Scene.PoolContainsStrict(position) then
		return false
	end
	local floor = Scene.PoolFloor
	local manual = Physics.ManualThrow
	local localPos = floor.CFrame:PointToObjectSpace(position)
	local half = floor.Size * 0.5
	local inset = math.min(manual.PoolCaptureInset, half.X * 0.5, half.Z * 0.5)
	return math.abs(localPos.X) <= half.X - inset
		and math.abs(localPos.Z) <= half.Z - inset
		and localPos.Y >= -half.Y
		and localPos.Y <= half.Y + Physics.PoolStackHeight
end
function Scene.ShelfPose(quality: number): CFrame
	local point = potionPoints[math.clamp(quality, 1, #potionPoints)]
	return point.CFrame * CFrame.new(0, ShelfPivotOffset, 0)
end
function Scene.ChuteContains(position: Vector3): boolean
	if not Scene.FastChuteOpening or not Scene.ChuteDropZone then
		return false
	end
	return ThrowArc.InsideChute(
		Scene.FastChuteOpening.CFrame,
		Scene.FastChuteOpening.Size,
		Scene.ChuteDropZone.CFrame,
		Scene.ChuteDropZone.Size,
		position,
		Physics.ChuteStackHeight
	)
end
function Scene.ChuteLandingContains(position: Vector3): boolean
	if not Scene.ChuteDropZone then
		return false
	end
	return ThrowArc.InsideChuteLanding(
		Scene.ChuteDropZone.CFrame,
		Scene.ChuteDropZone.Size,
		position,
		Physics.ChuteStackHeight
	)
end
function Scene.ChuteDropPose(random: Random, landing: CFrame?): CFrame
	local base = if Scene.ChuteLanding then Scene.ChuteLanding.Position else ChuteFallbackLanding
	local zone = Scene.ChuteDropZone
	local position = base + Vector3.new(random:NextNumber(-ChuteSpawnSpread, ChuteSpawnSpread), 0, random:NextNumber(-ChuteSpawnSpread, ChuteSpawnSpread))
	local yaw = random:NextNumber(0, 2 * math.pi)
	if landing then
		position = landing.Position
		local direction = landing.LookVector
		if Vector3.new(direction.X, 0, direction.Z).Magnitude < 0.1 then direction = landing.UpVector end
		yaw = math.atan2(-direction.X, -direction.Z)
	end
	if zone then
		local offset = zone.CFrame:PointToObjectSpace(position)
		local halfX = math.max(0, zone.Size.X * 0.5 - ChuteEdgeClearance)
		local halfZ = math.max(0, zone.Size.Z * 0.5 - ChuteEdgeClearance)
		position = zone.CFrame:PointToWorldSpace(Vector3.new(math.clamp(offset.X, -halfX, halfX), 0, math.clamp(offset.Z, -halfZ, halfZ)))
	end
	return CFrame.new(position.X, base.Y, position.Z)
		* CFrame.Angles(0, yaw, 0)
		* CFrame.Angles(math.pi / 2 + random:NextNumber(-0.12, 0.12), 0, random:NextNumber(-0.18, 0.18))
end
function Scene.ChutePileContains(position: Vector3): boolean
	local zone = Scene.ChuteDropZone
	if not zone then
		return position.Y >= ChuteFallbackLanding.Y - ChuteFallTolerance
			and position.Y <= ChuteFallbackLanding.Y + Physics.ChuteStackHeight
	end
	local offset = zone.CFrame:PointToObjectSpace(position)
	return math.abs(offset.X) <= zone.Size.X * 0.5 + 0.45
		and math.abs(offset.Z) <= zone.Size.Z * 0.5 + 0.45
		and offset.Y >= -ChuteFallTolerance
		and offset.Y <= zone.Size.Y * 0.5 + Physics.ChuteStackHeight
end
function Scene.ChuteFloorTopY(): number
	local zone = Scene.ChuteDropZone
	if zone then
		return zone.Position.Y + zone.Size.Y * 0.5
	end
	return if Scene.ChuteLanding then Scene.ChuteLanding.Position.Y else ChuteFallbackLanding.Y
end
local AUTO_BODY_ROT = CFrame.fromMatrix(Vector3.zero, -Vector3.xAxis, -Vector3.zAxis) -- 脚朝玩家(+Z)、头朝后墙(-Z)、胸朝上(+Y)
local AUTO_BODY_HALF_THICKNESS = 0.56 -- WhiteR15 平躺背部至 Pivot 的贴合偏移
local AUTO_OUTPUT_LAYER_STEP = 1.12
local AUTO_INTAKE_SLOT_SPACING = 4.1

local function SurfaceTopY(part: BasePart?, fallbackTopY: number): number
	if part then
		return part.Position.Y + part.Size.Y * 0.5
	end
	return fallbackTopY
end

local function AutoFlatPose(position: Vector3): CFrame
	return CFrame.new(position) * AUTO_BODY_ROT
end

function Scene.AutoIntakeSlotPose(slot: number): CFrame
	local belt = Scene.AutoIntakeBelt
	local centerX = if belt then belt.Position.X elseif Scene.AutoIntakeEntry then Scene.AutoIntakeEntry.Position.X else -41.45
	local centerZ = if belt then belt.Position.Z elseif Scene.AutoIntakeEntry then Scene.AutoIntakeEntry.Position.Z else -26.86
	local y = SurfaceTopY(belt, 1.10) + AUTO_BODY_HALF_THICKNESS
	local index = math.max(1, slot)
	local offsetX = AUTO_INTAKE_SLOT_SPACING * 0.5 - (index - 1) * AUTO_INTAKE_SLOT_SPACING
	return AutoFlatPose(Vector3.new(centerX + offsetX, y, centerZ))
end

function Scene.AutoIntakeEntryPose(t: number, origin: CFrame, target: CFrame): CFrame
	local clamped = math.clamp(t, 0, 1)
	local eased = clamped * clamped * (3 - 2 * clamped)
	return origin:Lerp(target, eased) + Vector3.yAxis * (math.sin(clamped * math.pi) * 0.35)
end

function Scene.AutoOutputPose(slot: number): CFrame
	local index = math.max(0, slot - 1)
	local col = 1 - (index % 3)
	local layer = math.floor(index / 3) % 2
	local base = if Scene.AutoRuneOutputPad then Scene.AutoRuneOutputPad.Position else Vector3.new(-14.07, 4.45, -26.84)
	local baseY = SurfaceTopY(Scene.AutoOutputBelt, 3.89) + AUTO_BODY_HALF_THICKNESS
	return AutoFlatPose(Vector3.new(base.X + col * 2.95, baseY + layer * AUTO_OUTPUT_LAYER_STEP, base.Z))
end

function Scene.AutoRunePose(): CFrame
	local base = if Scene.AutoRuneWorkBed then Scene.AutoRuneWorkBed.Position else Vector3.new(-25.70, 4.55, -26.84)
	local y = SurfaceTopY(Scene.AutoWorkBedCollider, 4.20) + AUTO_BODY_HALF_THICKNESS
	return AutoFlatPose(Vector3.new(base.X, y, base.Z))
end

function Scene.AutoRuneIntakeEntry(): CFrame
	return Scene.AutoIntakeSlotPose(1)
end

function Scene.AutoIntakePose(t: number, origin: CFrame, target: CFrame, fromQueue: boolean?): CFrame
	local clamped = math.clamp(t, 0, 1)
	local entry = Scene.AutoIntakeSlotPose(1)
	local rampStartPart = Scene.AutoIntakeRampStart
	local rampTopPart = Scene.AutoIntakeRampTop
	if not rampStartPart or not rampTopPart then
		local eased = clamped * clamped * (3 - 2 * clamped)
		return origin:Lerp(target, eased)
	end
	local beltTopY = SurfaceTopY(Scene.AutoIntakeBelt, 1.10)
	local bedTopY = SurfaceTopY(Scene.AutoWorkBedCollider, 4.20)
	local rampStartPos = Vector3.new(rampStartPart.Position.X, beltTopY, rampStartPart.Position.Z)
	local rampTopPos = Vector3.new(rampTopPart.Position.X, bedTopY, rampTopPart.Position.Z)
	local slopeDelta = rampTopPos - rampStartPos
	local flatSpan = math.sqrt(slopeDelta.X * slopeDelta.X + slopeDelta.Z * slopeDelta.Z)
	local slopeAngle = if flatSpan > 0.01 then math.atan2(slopeDelta.Y, flatSpan) else 0
	local normal = Vector3.new(-math.sin(slopeAngle), math.cos(slopeAngle), 0)
	local climbRot = CFrame.Angles(0, 0, slopeAngle) * AUTO_BODY_ROT
	local rampStartClimbed = CFrame.new(rampStartPos + normal * AUTO_BODY_HALF_THICKNESS) * climbRot
	local rampTopClimbed = CFrame.new(rampTopPos + normal * AUTO_BODY_HALF_THICKNESS) * climbRot
	if fromQueue then
		if clamped < 0.22 then
			local alpha = clamped / 0.22
			local eased = alpha * alpha * (3 - 2 * alpha)
			return origin:Lerp(rampStartClimbed, eased)
		elseif clamped < 0.72 then
			local alpha = (clamped - 0.22) / 0.50
			return rampStartClimbed:Lerp(rampTopClimbed, alpha)
		else
			local alpha = (clamped - 0.72) / 0.28
			local eased = alpha * alpha * (3 - 2 * alpha)
			return rampTopClimbed:Lerp(target, eased)
		end
	end
	if clamped < 0.36 then
		local alpha = clamped / 0.36
		return Scene.AutoIntakeEntryPose(alpha, origin, entry)
	elseif clamped < 0.56 then
		local alpha = (clamped - 0.36) / 0.20
		local eased = alpha * alpha * (3 - 2 * alpha)
		return entry:Lerp(rampStartClimbed, eased)
	elseif clamped < 0.80 then
		local alpha = (clamped - 0.56) / 0.24
		return rampStartClimbed:Lerp(rampTopClimbed, alpha)
	else
		local alpha = (clamped - 0.80) / 0.20
		local eased = alpha * alpha * (3 - 2 * alpha)
		return rampTopClimbed:Lerp(target, eased)
	end
end

function Scene.AutoSmelterPose(): CFrame
	local base = if Scene.AutoSmelterCenter then Scene.AutoSmelterCenter.Position else Vector3.new(-3.78, 4.45, -26.53)
	local y = SurfaceTopY(Scene.AutoOutputBelt, 3.89) + AUTO_BODY_HALF_THICKNESS
	return AutoFlatPose(Vector3.new(base.X, y, base.Z))
end

function Scene.AutoTransferPoses(): (CFrame, CFrame, CFrame, CFrame)
	local y = SurfaceTopY(Scene.AutoOutputBelt, 3.89) + AUTO_BODY_HALF_THICKNESS
	local ramp = if Scene.AutoTransferRamp then Scene.AutoTransferRamp.Position else Vector3.new(-18.10, y, -26.84)
	local rampTop = if Scene.AutoTransferRampTop then Scene.AutoTransferRampTop.Position else Vector3.new(-15.80, y, -26.84)
	local pass = if Scene.AutoTransferPass then Scene.AutoTransferPass.Position else Vector3.new(-12.60, y, -26.84)
	local inlet = if Scene.AutoSmelterInlet then Scene.AutoSmelterInlet.Position else Vector3.new(-9.90, y, -26.84)
	return AutoFlatPose(ramp), AutoFlatPose(rampTop), AutoFlatPose(pass), AutoFlatPose(inlet)
end

function Scene.AutoRampPose(t: number, origin: CFrame, target: CFrame): CFrame
	local clamped = math.clamp(t, 0, 1)
	local ramp, rampTop = Scene.AutoTransferPoses()
	if clamped < 0.35 then
		local alpha = clamped / 0.35
		local eased = alpha * alpha * (3 - 2 * alpha)
		return origin:Lerp(ramp, eased)
	elseif clamped < 0.72 then
		local alpha = (clamped - 0.35) / 0.37
		return ramp:Lerp(rampTop, alpha)
	else
		local alpha = (clamped - 0.72) / 0.28
		local eased = alpha * alpha * (3 - 2 * alpha)
		return rampTop:Lerp(target, eased)
	end
end
local transferPassLight = if Scene.AutoTransferPass then Scene.AutoTransferPass:FindFirstChild("TransferPassLight") else nil
local transferPassStrip = if Scene.AutoRuneMachine
	then (Scene.AutoRuneMachine:FindFirstChild("TransferPassStrip", true) or (if Scene.AutoSmelterMachine then Scene.AutoSmelterMachine:FindFirstChild("light54", true) else nil))
	elseif Scene.AutoSmelterMachine then Scene.AutoSmelterMachine:FindFirstChild("light54", true)
	else nil
function Scene.SetAutoTransferLight(enabled: boolean): ()
	if transferPassLight and transferPassLight:IsA("Light") then
		if enabled then
			transferPassLight.Brightness = Config.Automation.Line.TransferLightBrightness
			transferPassLight.Color = Config.Automation.Line.TransferLightColor
			if transferPassLight:IsA("PointLight") then
				transferPassLight.Range = Config.Automation.Line.TransferLightRange
			end
		end
		if transferPassLight.Enabled ~= enabled then
			transferPassLight.Enabled = enabled
			if transferPassStrip and transferPassStrip:IsA("BasePart") then
				transferPassStrip.Material = if enabled then Enum.Material.Neon else Enum.Material.SmoothPlastic
				transferPassStrip.Transparency = if enabled then 0 else 0.75
			end
		end
	end
end
function Scene.AutoShelfPose(quality: number?): CFrame
	if #autoPotionPoints == 0 then
		return CFrame.new(9.50, 8.905, -29.50)
	end
	local point = autoPotionPoints[math.clamp(quality or 1, 1, #autoPotionPoints)]
	-- 保留自动架原有瓶底高度偏移。
	return point.CFrame * CFrame.new(0, 0.57, 0)
end
function Scene.SafePose(position: Vector3, fallback: Vector3, ignored: { Instance }): CFrame
	local params = RaycastParams.new()
	params.FilterType = Enum.RaycastFilterType.Exclude
	params.FilterDescendantsInstances = ignored
	local result = workspace:Raycast(position + Vector3.new(0, 4, 0), Vector3.new(0, -25, 0), params)
	if result and result.Normal.Y > 0.6 then
		return CFrame.new(result.Position + Vector3.new(0, 3, 0))
	end
	return CFrame.new(fallback + Vector3.new(0, 3, 0))
end
local function ReadStreetInterestPoints(): { InterestPoint }
	local points: { InterestPoint } = {}
	local folder = district:FindFirstChild("StreetInterestPoints")
	if folder and folder:IsA("Folder") then
		for _, part in folder:GetChildren() do
			if part:IsA("BasePart") then
				part.Transparency = 1
				part.CanCollide = false
				part.CanTouch = false
				part.CanQuery = false
				local kind = part:GetAttribute("PoiType")
				local behavior = Config.Npc.Behavior
				local lo, hi = Config.Npc.Rvo.PoiDurationMin, Config.Npc.Rvo.PoiDurationMax
				if kind == "Sit" then lo,hi = behavior.SitMinSeconds,behavior.SitMaxSeconds
				elseif kind == "Lean" then lo,hi = behavior.LeanMinSeconds,behavior.LeanMaxSeconds
				elseif kind == "InteractProp" then lo,hi = 3.5,6
				elseif kind then kind,lo,hi = "Inspect",3,5.5 end
				local min,max = part:GetAttribute("DurationMin"),part:GetAttribute("DurationMax")
				if typeof(min)=="number" and typeof(max)=="number" and min>0 and max>=min and max<math.huge then lo,hi=min,max end
				local function add(key: string, approach: BasePart, align: BasePart?)
					local pos = Scene.StreetFloor(approach.Position)
					if not pos or not Scene.IsInStreetWalkZones(pos) then return end
					local look = (align or part).CFrame.LookVector * Vector3.new(1,0,1)
					if look.Magnitude < 0.01 then return end
					table.insert(points,{id=key,position=pos,lookDirection=look.Unit,kind=kind or "Inspect",
						align=if align then align.CFrame else nil,minimum=lo,maximum=hi,
						night=kind~="Sit" and part:GetAttribute("AllowedAtNight")~=false,prop=part:GetAttribute("PropTag")})
				end
				if kind=="Sit" or kind=="Lean" then
					for _,slot in part:GetChildren() do
						local approach,align = slot:FindFirstChild("Approach"),slot:FindFirstChild("Align")
						if slot:IsA("Folder") and approach and approach:IsA("BasePart") and align and align:IsA("BasePart") then
							add(part.Name.."/"..slot.Name,approach,align)
						end
					end
				else add(part.Name,part,nil) end
			end
		end
	end
	if #points == 0 then
		local fallback = StreetZones.FallbackInterestPoints(streetZones)
		for _, entry in fallback do
			local pos = Scene.StreetFloor(entry.position) or entry.position
			table.insert(points, {
				id = entry.id,
				position = pos,
				lookDirection = entry.lookDirection,
			})
		end
	end
	return points
end

local streetInterestPoints = ReadStreetInterestPoints()

function Scene.GetStreetInterestPoints(): { InterestPoint }
	return streetInterestPoints
end

return Scene
