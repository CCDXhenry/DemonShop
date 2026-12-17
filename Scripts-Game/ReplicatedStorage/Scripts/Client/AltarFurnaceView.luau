-- 手动祭坛炉口表现：统一驱动岩浆沸腾、蒸汽、炉口灯光、出药光迹与落位闪光。
--!strict
local Config = require(script.Parent.Parent.Shared.GameConfig)
local GameData = require(script.Parent.Parent.Shared.GameData)
local Types = require(script.Parent.Parent.Shared.GameTypes)

local View = {}
View.__index = View

local Cyan = Color3.fromRGB(108, 241, 255)
local Violet = Color3.fromRGB(187, 93, 255)
local TrailCount = 5
local PulseSeconds = 0.36
local FlightSeconds = 0.32
local ImpactSeconds = 0.24
local RecentBodyLimit = 256

local DefaultBubbleCount = 20
local MaximumBubbleCount = 100
local DefaultGrowthSpeed = 1.5
local DefaultRiseSpeed = 0.5
local DefaultSeaSpeed = 1
local SeaAmplitude = 0.5
local MinimumDiameter = 0.55
local MaximumDiameter = 1.15
local MinimumDuration = 0.9
local MaximumDuration = 1.65
local SurfaceMargin = MaximumDiameter * 0.6
local BubbleColor = Color3.fromRGB(255, 99, 78)
local BubbleTransparency = 0.48
local BurstStart = 0.78
local PopTime = 0.9
local SurfaceLift = 0.06
local PortalIdleTransparency = 1 -- 祭坛闲置时 Portal 贴图透明度
local PortalActiveTransparency = 0.6 -- 祭坛炼制时 Portal 贴图目标透明度
local PortalFadeSeconds = 1.0 -- Portal 透明度淡入与淡出各自耗时，秒
local PortalRotationSpeed = 30 -- Portal 缓慢旋转速度，度/秒

type Flight = {
	shelfKey: string,
	targetId: string?,
	count: number,
	color: Color3,
	origin: Vector3,
	head: Vector3,
	started: number,
	parts: { BasePart },
}

type Impact = { part: BasePart, started: number }

type SplashDrop = {
	part: BasePart,
	origin: Vector3,
	velocity: Vector3,
	age: number,
	duration: number,
	size: number,
}

type SplashRipple = {
	part: BasePart,
	age: number,
	duration: number,
	startRadius: number,
	endRadius: number,
}

type BubbleInfo = {
	part: Part,
	age: number,
	duration: number,
	diameter: number,
	x: number,
	z: number,
	riseDistance: number,
}

type SeaState = {
	sea: BasePart,
	mesh: SpecialMesh?,
	texture: Texture?,
	portal: Texture?,
	steam: ParticleEmitter?,
	bubbleFolder: Folder,
	bubbles: { BubbleInfo },
	random: Random,
	connections: { RBXScriptConnection },
	baseSpeed: number,
	waterTransparency: number,
	baseBubbleCount: number,
	baseGrowthSpeed: number,
	baseRiseSpeed: number,
	boilingEnabled: boolean,
	baseSteamRate: number,
	baseSteamSpeed: NumberRange,
	initialOffsetU: number,
	initialOffsetV: number,
	initialTextureTransparency: number,
	initialPortalTransparency: number,
	initialPortalRotation: number,
	portalTransparency: number,
	portalRotation: number,
	seaElapsed: number,
}

export type View = typeof(setmetatable({} :: {
	folder: Folder,
	mouth: Attachment,
	shelfSign: BasePart,
	light: PointLight,
	lightRoot: BasePart,
	seaState: SeaState?,
	freeTrails: { { BasePart } },
	freeImpacts: { BasePart },
	freeSplashDrops: { BasePart },
	freeRipples: { BasePart },
	flights: { Flight },
	impacts: { Impact },
	splashDrops: { SplashDrop },
	ripples: { SplashRipple },
	splashRandom: Random,
	intakes: { [number]: { [string]: boolean } },
	lastIntake: number,
	pulseStarted: number,
	outputStarted: number,
	lastNow: number?,
	recentBodies: { string },
	completed: { [string]: boolean },
	active: boolean,
	onArrive: ((shelfKey: string, count: number, now: number) -> ())?,
}, View))

local function MakePart(folder: Folder, name: string, color: Color3, ball: boolean?): BasePart
	local part = Instance.new("Part")
	part.Name = name
	part.Material = Enum.Material.Neon
	part.Color = color
	part.Transparency = 1
	part.Anchored = true
	part.CanCollide, part.CanTouch, part.CanQuery = false, false, false
	part.CastShadow = false
	part.Size = Vector3.one * 0.1
	if ball then part.Shape = Enum.PartType.Ball end
	part.Parent = folder
	return part
end

local function DrawLine(part: BasePart, from: Vector3, to: Vector3, width: number, transparency: number): ()
	local length = (to - from).Magnitude
	if length < 0.001 then
		part.Transparency = 1
		return
	end
	part.Size = Vector3.new(width, width, length)
	part.CFrame = CFrame.lookAt((from + to) * 0.5, to)
	part.Transparency = transparency
end

local function ReadNumberAttribute(inst: Instance, name: string, defaultValue: number, minimum: number, maximum: number): number
	local raw = inst:GetAttribute(name)
	if typeof(raw) ~= "number" or raw ~= raw then
		return defaultValue
	end
	return math.clamp(raw, minimum, maximum)
end

local function GetSeaSurface(state: SeaState): (Vector3, Vector3)
	local size = state.sea.Size
	local offset = Vector3.zero
	if state.mesh then
		size *= state.mesh.Scale
		offset = state.mesh.Offset
	end
	return size, offset
end

local function ResetBubble(state: SeaState, info: BubbleInfo): ()
	local size = GetSeaSurface(state)
	local halfX = math.max(0, size.X / 2 - SurfaceMargin)
	local halfZ = math.max(0, size.Z / 2 - SurfaceMargin)
	info.age = 0
	info.riseDistance = 0
	info.duration = state.random:NextNumber(MinimumDuration, MaximumDuration)
	info.diameter = state.random:NextNumber(MinimumDiameter, MaximumDiameter)
	info.x = state.random:NextNumber(-halfX, halfX)
	info.z = state.random:NextNumber(-halfZ, halfZ)
end

local function UpdateBubble(state: SeaState, info: BubbleInfo, deltaTime: number, growthRate: number, riseRate: number, visible: boolean): ()
	info.age += deltaTime * growthRate
	info.riseDistance += deltaTime * riseRate
	if info.age >= info.duration then
		ResetBubble(state, info)
	end
	if not visible then
		info.part.Transparency = 1
		return
	end
	local progress = info.age / info.duration
	if progress >= PopTime then
		info.part.Transparency = 1
		return
	end
	local size, offset = GetSeaSurface(state)
	local growth = math.min(progress / BurstStart, 1)
	local diameter = info.diameter * (0.45 + 0.55 * math.sin(growth * math.pi / 2))
	local rise = -diameter * 0.32 + math.min(info.riseDistance, diameter * 0.38)
	info.part.Size = Vector3.new(diameter, diameter, diameter)
	info.part.CFrame = state.sea.CFrame * CFrame.new(offset + Vector3.new(info.x, size.Y / 2 + rise + SurfaceLift, info.z))
	local fadeIn = math.clamp(progress / 0.12, 0, 1)
	info.part.Transparency = 1 - (1 - BubbleTransparency) * fadeIn
end

local function RebuildBubbles(state: SeaState): ()
	state.bubbleFolder:ClearAllChildren()
	table.clear(state.bubbles)
	local count = state.baseBubbleCount
	if count <= 0 then return end
	local safeGrowth = math.max(state.baseGrowthSpeed, 0.001)
	for index = 1, count do
		local part = Instance.new("Part")
		part.Name = string.format("Bubble%02d", index)
		part.Shape = Enum.PartType.Ball
		part.Material = Enum.Material.Ice
		part.Color = BubbleColor
		part.Reflectance = 0.02
		part.Transparency = 1
		part.Anchored = true
		part.CanCollide = false
		part.CanTouch = false
		part.CanQuery = false
		part.CastShadow = false
		part.Parent = state.bubbleFolder
		local info: BubbleInfo = {
			part = part,
			age = 0,
			duration = 1,
			diameter = 1,
			x = 0,
			z = 0,
			riseDistance = 0,
		}
		ResetBubble(state, info)
		info.age = info.duration * (index - 1) / count
		info.riseDistance = info.age / safeGrowth * state.baseRiseSpeed
		UpdateBubble(state, info, 0, state.baseGrowthSpeed, state.baseRiseSpeed, state.boilingEnabled)
		table.insert(state.bubbles, info)
	end
end

local function CreateSeaState(folder: Folder, sea: BasePart): SeaState
	local mesh = sea:FindFirstChildWhichIsA("SpecialMesh")
	local textureNode = sea:FindFirstChild("Texture")
	local texture = if textureNode and textureNode:IsA("Texture") then textureNode else nil
	local portalNode = sea:FindFirstChild("Portal")
	local portal = if portalNode and portalNode:IsA("Texture") then portalNode else nil
	local initialPortalRotation = if portal then ((portal :: any).Rotation :: number? or 0) else 0
	local steamNode = sea:FindFirstChild("Steam")
	local steam = if steamNode and steamNode:IsA("ParticleEmitter") then steamNode else nil
	local settings = sea:FindFirstChild("Settings")
	local speedNode = if settings then settings:FindFirstChild("Speed") else nil
	local speedValue = if speedNode and speedNode:IsA("NumberValue") then speedNode else nil
	local waterNode = if settings then settings:FindFirstChild("WaterTransparency") else nil
	local waterValue = if waterNode and waterNode:IsA("NumberValue") then waterNode else nil

	local bubbleFolder = Instance.new("Folder")
	bubbleFolder.Name = "BoilingSphereModels"
	bubbleFolder.Parent = folder

	local state: SeaState = {
		sea = sea,
		mesh = mesh,
		texture = texture,
		portal = portal,
		steam = steam,
		bubbleFolder = bubbleFolder,
		bubbles = {},
		random = Random.new(),
		connections = {},
		baseSpeed = if speedValue then math.max(speedValue.Value, 0) else DefaultSeaSpeed,
		waterTransparency = if waterValue then math.clamp(waterValue.Value, 0, 1) else 0,
		baseBubbleCount = math.floor(ReadNumberAttribute(sea, "BoilingBubbleCount", DefaultBubbleCount, 0, MaximumBubbleCount)),
		baseGrowthSpeed = ReadNumberAttribute(sea, "BoilingGrowthSpeed", DefaultGrowthSpeed, 0.1, 10),
		baseRiseSpeed = ReadNumberAttribute(sea, "BoilingRiseSpeed", DefaultRiseSpeed, 0, 10),
		boilingEnabled = sea:GetAttribute("BoilingEnabled") ~= false,
		baseSteamRate = if steam then steam.Rate else 0,
		baseSteamSpeed = if steam then steam.Speed else NumberRange.new(0),
		initialOffsetU = if texture then texture.OffsetStudsU else 0,
		initialOffsetV = if texture then texture.OffsetStudsV else 0,
		initialTextureTransparency = if texture then texture.Transparency else 0,
		initialPortalTransparency = if portal then portal.Transparency else PortalIdleTransparency,
		initialPortalRotation = initialPortalRotation,
		portalTransparency = PortalIdleTransparency,
		portalRotation = initialPortalRotation,
		seaElapsed = 0,
	}

	if texture then
		texture.Transparency = state.waterTransparency
	end
	if portal then
		portal.Transparency = PortalIdleTransparency
	end

	local function SyncAttributes(): ()
		local nextCount = math.floor(ReadNumberAttribute(sea, "BoilingBubbleCount", DefaultBubbleCount, 0, MaximumBubbleCount))
		state.baseGrowthSpeed = ReadNumberAttribute(sea, "BoilingGrowthSpeed", DefaultGrowthSpeed, 0.1, 10)
		state.baseRiseSpeed = ReadNumberAttribute(sea, "BoilingRiseSpeed", DefaultRiseSpeed, 0, 10)
		local nextEnabled = sea:GetAttribute("BoilingEnabled") ~= false
		local countChanged = nextCount ~= state.baseBubbleCount
		local enableChanged = nextEnabled ~= state.boilingEnabled
		state.baseBubbleCount = nextCount
		state.boilingEnabled = nextEnabled
		if countChanged or (enableChanged and state.boilingEnabled) then
			RebuildBubbles(state)
		end
		if state.steam then
			state.steam.Enabled = state.boilingEnabled
			if not state.boilingEnabled and enableChanged then
				state.steam:Clear()
			end
		end
		if not state.boilingEnabled then
			for _, info in state.bubbles do
				info.part.Transparency = 1
			end
		end
	end

	table.insert(state.connections, sea.AttributeChanged:Connect(SyncAttributes))
	if speedValue then
		table.insert(state.connections, speedValue.Changed:Connect(function(value: number)
			state.baseSpeed = math.max(value, 0)
		end))
	end
	if waterValue then
		table.insert(state.connections, waterValue.Changed:Connect(function(value: number)
			state.waterTransparency = math.clamp(value, 0, 1)
			if state.texture then
				state.texture.Transparency = state.waterTransparency
			end
		end))
	end

	RebuildBubbles(state)
	if state.steam then
		state.steam.Enabled = state.boilingEnabled
		if not state.boilingEnabled then
			state.steam:Clear()
		end
	end

	return state
end

function View.new(mouth: Attachment, shelfSign: BasePart, sea: BasePart?): View
	local folder = Instance.new("Folder")
	folder.Name = "SoulAltarPresentation"
	folder.Parent = workspace
	local lightRoot = MakePart(folder, "FurnaceLight", Cyan)
	local light = Instance.new("PointLight")
	light.Color = Violet
	light.Range = 9
	light.Brightness = 0
	light.Enabled = false
	light.Parent = lightRoot
	local seaState = if sea then CreateSeaState(folder, sea) else nil
	return setmetatable({
		folder = folder, mouth = mouth, shelfSign = shelfSign,
		light = light, lightRoot = lightRoot, seaState = seaState, freeTrails = {}, freeImpacts = {},
		freeSplashDrops = {}, freeRipples = {},
		flights = {}, impacts = {}, splashDrops = {}, ripples = {}, splashRandom = Random.new(),
		intakes = {}, lastIntake = -math.huge, pulseStarted = -math.huge, outputStarted = -math.huge,
		lastNow = nil, recentBodies = {}, completed = {}, active = false, onArrive = nil,
	}, View)
end

function View.SetArrivalCallback(self: View, callback: ((shelfKey: string, count: number, now: number) -> ())?): ()
	self.onArrive = callback
end

function View.ScheduleIntake(self: View, id: string, ends: number): ()
	if ends <= self.lastIntake then return end
	local bodies = self.intakes[ends]
	if not bodies then
		bodies = {}
		self.intakes[ends] = bodies
	end
	bodies[id] = true
end

local function ConsumeIntakes(self: View, items: { [string]: Types.ItemView }, now: number): boolean
	local pulse = false
	for ends, bodies in self.intakes do
		if now < ends then continue end
		self.intakes[ends] = nil
		if now - ends > PulseSeconds then continue end
		for id in bodies do
			local item = items[id]
			if item and item.location == "Altar" then
				self.lastIntake = math.max(self.lastIntake, ends)
				pulse = true
				break
			end
		end
	end
	if pulse then self.pulseStarted = now end
	return pulse
end

local function ComputeFurnaceState(self: View, earliest: number?, now: number): (number, number, number, number)
	local pulseAge = now - self.pulseStarted
	local pulse = math.clamp(1 - pulseAge / PulseSeconds, 0, 1)
	local flare = math.clamp(1 - (now - self.outputStarted) / PulseSeconds, 0, 1)
	local remaining = if earliest then math.max(earliest - now, 0) else Config.Processing.Altar.ConversionSeconds
	local elapsed = math.clamp(Config.Processing.Altar.ConversionSeconds - remaining, 0, Config.Processing.Altar.ConversionSeconds)
	local charge = math.max(Config.Processing.Altar.ConversionSeconds - Config.Processing.Altar.ClimaxSeconds, 0.001)
	local climax = math.clamp((elapsed - charge) / Config.Processing.Altar.ClimaxSeconds, 0, 1)
	local gathering = climax ^ 1.5
	local activeRatio = if earliest then 0.45 + 0.35 * (elapsed / math.max(Config.Processing.Altar.ConversionSeconds, 0.001)) + 0.55 * gathering else 0
	local intensity = math.clamp(activeRatio + pulse * 0.45 + flare * 0.55, 0, 1.8)
	return pulse, flare, gathering, intensity
end

local function DrawFurnace(self: View, earliest: number?, pulse: number, flare: number, gathering: number): ()
	if not earliest and pulse == 0 and flare == 0 then
		if not self.active then return end
		self.active = false
		self.light.Enabled = false
		return
	end
	self.active = true
	local mouth = self.mouth.WorldCFrame
	local visibility = if earliest then 0.88 - gathering * 0.2 else pulse
	self.lightRoot.CFrame = mouth * CFrame.new(0, 0.55, 0)
	self.light.Enabled = true
	self.light.Brightness = 0.55 * visibility + gathering * 0.95 + pulse * 1.35 + flare * 1.6
end

local function StepSea(self: View, dt: number, intensity: number, brewing: boolean): ()
	local state = self.seaState
	if not state or not state.sea:IsDescendantOf(workspace) then return end

	state.seaElapsed += dt * state.baseSpeed * (0.55 + intensity * 1.05)
	if state.texture then
		local amp = SeaAmplitude * (0.75 + math.min(intensity, 1.5) * 0.35)
		state.texture.OffsetStudsU = math.sin(state.seaElapsed) * amp
		state.texture.OffsetStudsV = math.cos(state.seaElapsed * 0.7) * amp
	end

	if state.portal then
		local portal: any = state.portal
		local targetTransparency = if brewing then PortalActiveTransparency else PortalIdleTransparency
		local fadeStep = (PortalIdleTransparency - PortalActiveTransparency) / PortalFadeSeconds * dt
		if state.portalTransparency > targetTransparency then
			state.portalTransparency = math.max(targetTransparency, state.portalTransparency - fadeStep)
		elseif state.portalTransparency < targetTransparency then
			state.portalTransparency = math.min(targetTransparency, state.portalTransparency + fadeStep)
		end
		state.portal.Transparency = state.portalTransparency
		if brewing or state.portalTransparency < PortalIdleTransparency - 1e-4 then
			state.portalRotation = (state.portalRotation + dt * PortalRotationSpeed) % 360
			portal.Rotation = state.portalRotation
		end
	end

	if state.steam then
		state.steam.Enabled = state.boilingEnabled
		if state.boilingEnabled then
			local rateScale = 0.45 + intensity * 1.15
			local speedScale = 0.7 + intensity * 0.65
			state.steam.Rate = state.baseSteamRate * rateScale
			state.steam.Speed = NumberRange.new(state.baseSteamSpeed.Min * speedScale, state.baseSteamSpeed.Max * speedScale)
		end
	end

	if not state.boilingEnabled then
		for _, info in state.bubbles do
			info.part.Transparency = 1
		end
		return
	end

	local total = #state.bubbles
	local activeCount = math.clamp(math.floor(state.baseBubbleCount * (0.45 + math.min(intensity, 1) * 0.55) + 0.5), 0, total)
	local growthRate = state.baseGrowthSpeed * (0.55 + intensity * 0.95)
	local riseRate = state.baseRiseSpeed * (0.55 + intensity * 0.95)
	for index, info in state.bubbles do
		UpdateBubble(state, info, dt, growthRate, riseRate, index <= activeCount)
	end
end

local function FindTarget(self: View, shelfKey: string, slots: Types.PotionShelfStock): (string?, Vector3)
	local stock = slots[shelfKey]
	if stock then return shelfKey, stock.pose.Position + Vector3.yAxis * 0.4 end
	return nil, self.shelfSign.Position + Vector3.yAxis * 0.55
end

local function ResolveOutputColor(quality: number?): Color3
	if quality and quality > 1 then
		return GameData.GetPotionCrystalColor(quality)
	end
	return Cyan
end

local function AcquireTrail(self: View, baseColor: Color3): { BasePart }
	local cached = table.remove(self.freeTrails)
	if cached then
		for index, part in cached do
			part.Color = baseColor:Lerp(Violet, (index - 1) / TrailCount)
		end
		return cached
	end
	local parts = {}
	for index = 1, TrailCount do
		table.insert(parts, MakePart(self.folder, "PotionLightTrail", baseColor:Lerp(Violet, (index - 1) / TrailCount)))
	end
	return parts
end

function View.PlayOutput(self: View, output: Types.AltarOutput, slots: Types.PotionShelfStock, now: number): number
	local freshCount = 0
	for _, id in output.bodyIds do
		if self.completed[id] then continue end
		freshCount += 1
		self.completed[id] = true
		table.insert(self.recentBodies, id)
		if #self.recentBodies > RecentBodyLimit then
			local oldest = table.remove(self.recentBodies, 1)
			if oldest then self.completed[oldest] = nil end
		end
	end
	if freshCount == 0 then return 0 end

	local targetId = FindTarget(self, output.shelfKey, slots)
	local origin = self.mouth.WorldPosition + self.mouth.WorldCFrame.UpVector * 0.75
	local quality = output.quality or tonumber(output.shelfKey)
	local baseColor = ResolveOutputColor(quality)
	table.insert(self.flights, {
		shelfKey = output.shelfKey, targetId = targetId, count = freshCount, color = baseColor,
		origin = origin, head = origin, started = now, parts = AcquireTrail(self, baseColor),
	})
	self.outputStarted = now
	return freshCount
end

local function TrailPoint(from: Vector3, to: Vector3, t: number): Vector3
	return from:Lerp(to, t) + Vector3.yAxis * (math.sin(t * math.pi) * 1.7)
end

local function FlashSlot(self: View, position: Vector3, now: number, color: Color3): ()
	local part = table.remove(self.freeImpacts) or MakePart(self.folder, "PotionArrivalFlash", color, true)
	part.Color = color
	part.Position = position
	table.insert(self.impacts, { part = part, started = now })
end

local function StepOutput(self: View, slots: Types.PotionShelfStock, now: number): ()
	for index = #self.flights, 1, -1 do
		local flight = self.flights[index]
		local targetId, target = FindTarget(self, flight.shelfKey, slots)
		if flight.targetId ~= targetId then
			flight.targetId = targetId
			flight.origin = flight.head
			flight.started = now
		end
		local t = math.clamp((now - flight.started) / FlightSeconds, 0, 1)
		flight.head = TrailPoint(flight.origin, target, t)
		if t >= 1 then
			FlashSlot(self, target, now, flight.color)
			for _, part in flight.parts do part.Transparency = 1 end
			table.insert(self.freeTrails, flight.parts)
			table.remove(self.flights, index)
			if self.onArrive then
				self.onArrive(flight.shelfKey, flight.count, now)
			end
			continue
		end
		for step, part in flight.parts do
			local head = math.max(0, t - (step - 1) * 0.035)
			local tail = math.max(0, t - step * 0.035)
			DrawLine(part, TrailPoint(flight.origin, target, tail), TrailPoint(flight.origin, target, head),
				0.24 - step * 0.026, (step - 1) * 0.13)
		end
	end
	for index = #self.impacts, 1, -1 do
		local impact = self.impacts[index]
		local t = math.clamp((now - impact.started) / ImpactSeconds, 0, 1)
		impact.part.Size = Vector3.one * (0.27 + t * 1.0)
		impact.part.Transparency = 0.12 + 0.88 * t
		if t >= 1 then
			table.insert(self.freeImpacts, impact.part)
			table.remove(self.impacts, index)
		end
	end
end

local function AcquireSplashDrop(self: View): BasePart
	local cached = table.remove(self.freeSplashDrops)
	if cached then return cached end
	return MakePart(self.folder, "AltarSplashDrop", BubbleColor:Lerp(Cyan, 0.25), true)
end

local function AcquireRipple(self: View): BasePart
	local cached = table.remove(self.freeRipples)
	if cached then return cached end
	local part = MakePart(self.folder, "AltarSplashRipple", BubbleColor:Lerp(Violet, 0.35), false)
	if part:IsA("Part") then
		part.Shape = Enum.PartType.Cylinder
	end
	return part
end

function View.PlaySplash(self: View, position: Vector3, intensity: number?): ()
	local scale = math.clamp(intensity or 1, 0.4, 1.5)
	local surfaceY = position.Y
	if self.seaState and self.seaState.sea:IsDescendantOf(workspace) then
		local size, offset = GetSeaSurface(self.seaState)
		surfaceY = (self.seaState.sea.CFrame * CFrame.new(offset + Vector3.new(0, size.Y * 0.5 + SurfaceLift, 0))).Position.Y
	end
	local ripplePos = Vector3.new(position.X, surfaceY, position.Z)
	if #self.ripples >= 12 then
		local oldest = table.remove(self.ripples, 1)
		if oldest then
			oldest.part.Transparency = 1
			table.insert(self.freeRipples, oldest.part)
		end
	end
	local ripplePart = AcquireRipple(self)
	ripplePart.CFrame = CFrame.new(ripplePos) * CFrame.Angles(0, 0, math.pi * 0.5)
	ripplePart.Size = Vector3.new(0.06, 1.8 * scale, 1.8 * scale)
	ripplePart.Transparency = 0.15
	table.insert(self.ripples, {
		part = ripplePart,
		age = 0,
		duration = 0.56,
		startRadius = 0.9 * scale,
		endRadius = 3.6 * scale,
	})

	local rng = self.splashRandom
	local baseAngle = rng:NextNumber(0, math.pi * 2)
	local dropCount = 8
	for index = 1, dropCount do
		if #self.splashDrops >= 48 then
			local oldest = table.remove(self.splashDrops, 1)
			if oldest then
				oldest.part.Transparency = 1
				table.insert(self.freeSplashDrops, oldest.part)
			end
		end
		local angle = baseAngle + (index - 1) * (math.pi * 2 / dropCount) + rng:NextNumber(-0.35, 0.35)
		local radialSpeed = rng:NextNumber(3.0, 6.2) * scale
		local upSpeed = rng:NextNumber(6.8, 10.5) * scale
		local origin = ripplePos + Vector3.new(math.cos(angle) * 0.4, 0.1, math.sin(angle) * 0.4)
		local dropPart = AcquireSplashDrop(self)
		local dropSize = rng:NextNumber(0.28, 0.48) * scale
		dropPart.Size = Vector3.one * dropSize
		dropPart.Position = origin
		dropPart.Transparency = 0.15
		table.insert(self.splashDrops, {
			part = dropPart,
			origin = origin,
			velocity = Vector3.new(math.cos(angle) * radialSpeed, upSpeed, math.sin(angle) * radialSpeed),
			age = 0,
			duration = rng:NextNumber(0.42, 0.60),
			size = dropSize,
		})
	end
end

local function StepSplash(self: View, dt: number): ()
	for index = #self.ripples, 1, -1 do
		local ripple = self.ripples[index]
		ripple.age += dt
		local t = math.clamp(ripple.age / ripple.duration, 0, 1)
		if t >= 1 then
			ripple.part.Transparency = 1
			table.insert(self.freeRipples, ripple.part)
			table.remove(self.ripples, index)
			continue
		end
		local ease = 1 - (1 - t) * (1 - t)
		local diameter = (ripple.startRadius + (ripple.endRadius - ripple.startRadius) * ease) * 2
		ripple.part.Size = Vector3.new(0.06, diameter, diameter)
		ripple.part.Transparency = 0.15 + 0.85 * t
	end
	for index = #self.splashDrops, 1, -1 do
		local drop = self.splashDrops[index]
		drop.age += dt
		local t = math.clamp(drop.age / drop.duration, 0, 1)
		if t >= 1 then
			drop.part.Transparency = 1
			table.insert(self.freeSplashDrops, drop.part)
			table.remove(self.splashDrops, index)
			continue
		end
		local age = drop.age
		drop.part.Position = drop.origin + drop.velocity * age + Vector3.new(0, -14 * age * age, 0)
		drop.part.Size = Vector3.one * (drop.size * (1 - 0.45 * t))
		drop.part.Transparency = 0.15 + 0.85 * t
	end
end

function View.Step(self: View, items: { [string]: Types.ItemView }, earliest: number?, slots: Types.PotionShelfStock, now: number): boolean
	local dt = if self.lastNow then math.clamp(now - self.lastNow, 0, 0.1) else 1 / 60
	self.lastNow = now
	local pulse = ConsumeIntakes(self, items, now)
	local pulseWeight, flare, gathering, intensity = ComputeFurnaceState(self, earliest, now)
	DrawFurnace(self, earliest, pulseWeight, flare, gathering)
	StepSea(self, dt, intensity, earliest ~= nil)
	StepSplash(self, dt)
	StepOutput(self, slots, now)
	return pulse
end

function View.Destroy(self: View): ()
	local state = self.seaState
	if state then
		for _, connection in state.connections do
			connection:Disconnect()
		end
		table.clear(state.connections)
		if state.steam then
			state.steam.Rate = state.baseSteamRate
			state.steam.Speed = state.baseSteamSpeed
		end
		if state.texture then
			state.texture.OffsetStudsU = state.initialOffsetU
			state.texture.OffsetStudsV = state.initialOffsetV
			state.texture.Transparency = state.initialTextureTransparency
		end
		if state.portal then
			local portal: any = state.portal
			state.portal.Transparency = state.initialPortalTransparency
			portal.Rotation = state.initialPortalRotation
		end
	end
	self.folder:Destroy()
end

return View
