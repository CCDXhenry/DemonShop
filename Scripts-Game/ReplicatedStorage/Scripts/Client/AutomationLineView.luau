-- 自动化产线客户端全链路视觉特效与空间音效：着陆波纹、牵引光束、三头激光、扫描光幕、流光与出药能量轨迹
--!strict
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local Shared = ReplicatedStorage:WaitForChild("Scripts"):WaitForChild("Shared")
local Config = require(Shared:WaitForChild("GameConfig"))
local GameData = require(Shared:WaitForChild("GameData"))
local Types = require(Shared:WaitForChild("GameTypes"))
local AutoRunePattern = require(Shared:WaitForChild("AutoRunePattern"))
local ModelTemplates = require(Shared:WaitForChild("ModelTemplates"))
local Sound = require(Shared:WaitForChild("GameSoundTool"))
local PaintView = require(script.Parent:WaitForChild("PaintView"))

local AutoClerkView = require(script.Parent.AutoClerkView)

local View = {}
View.__index = View

local Cyan = Color3.fromRGB(108, 241, 255)
local Violet = Color3.fromRGB(187, 93, 255)
local Magenta = Color3.fromRGB(255, 68, 214)
local FacilityId = GameData.FacilityId

local RipplePoolSize = 8
local RippleSeconds = 0.45
local LaserCount = 3
local TrailCount = 5
local FlightSeconds = 0.32
local ImpactSeconds = 0.24
local FlashSeconds = 0.34
local ScanSeconds = 0.35
local SoundCooldownSeconds = 0.25
local RuneCompleteVolumeMultiplier = 0.45
local SmelterStartVolumeMultiplier = 0.42
local SmelterCompleteVolumeMultiplier = 0.48
local ChimneyPhantomPoolSize = 2
local ChimneyPhantomSeconds = 0.48
local ChimneyRingSeconds = 0.38

type ChimneyPhantomSlot = {
	model: Model,
	body: BasePart,
	baseSize: Vector3,
	faceFront: Decal?,
	faceBack: Decal?,
	active: boolean,
	origin: Vector3,
	started: number,
	color: Color3,
}
type ChimneyRingSlot = {
	part: BasePart,
	baseSize: Vector3,
	active: boolean,
	origin: Vector3,
	started: number,
	color: Color3,
}

type Ripple = { part: BasePart, origin: Vector3, started: number }
type Flight = { shelfKey: string, count: number, color: Color3, target: Vector3, origin: Vector3, started: number, parts: { BasePart } }
type Impact = { part: BasePart, started: number }
type RuneFlash = { id: string, started: number }
type ChimneySpark = { part: BasePart, phase: number, offsetX: number, offsetZ: number }
type VisualRestore = { part: BasePart, color: Color3, material: Enum.Material, transparency: number }

export type View = typeof(setmetatable(
	{} :: {
		folder: Folder,
		clerk: AutoClerkView.State,
		paintView: PaintView.View,
		autoLine: Instance?,
		workBed: BasePart?,
		passAnchor: BasePart?,
		passLight: Light?,
		inletAnchor: BasePart?,
		smelterCenter: BasePart?,
		furnaceBelt: BasePart?,
		rampPart: BasePart?,
		emitters: { BasePart },
		gantryWest: BasePart?,
		gantryEast: BasePart?,
		gantryTop: BasePart?,
		reactorWindow: BasePart?,
		reactorSideL: BasePart?,
		reactorSideR: BasePart?,
		chimneyPart: BasePart?,
		restores: { VisualRestore },
		restoreMap: { [BasePart]: VisualRestore },
		lasers: { BasePart },
		laserHits: { BasePart },
		scanCurtain: BasePart,
		scanStarted: number,
		prevPassLit: boolean,
		furnaceLightRoot: BasePart,
		furnaceLight: PointLight,
		furnacePulseStarted: number,
		eastFlashStarted: number,
		chimneySparks: { ChimneySpark },
		chimneyPhantoms: { ChimneyPhantomSlot },
		chimneyRings: { ChimneyRingSlot },
		freeRipples: { BasePart },
		ripples: { Ripple },
		freeTrails: { { BasePart } },
		flights: { Flight },
		freeImpacts: { BasePart },
		impacts: { Impact },
		runeFlashes: { [string]: RuneFlash },
		lastSmelterEnds: number,
		lastAutoShelfCounts: { [string]: number },
		hasAutoShelfSnapshot: boolean,
		lastFastChuteUnlocked: boolean?,
		fastChuteDoorPart: BasePart?,
		lastSoundAt: { [string]: number },
		onHoldArrival: ((shelfKey: string, count: number) -> ())?,
		onArrive: ((shelfKey: string, count: number) -> ())?,
	},
	View
))

local function MakePart(folder: Folder, name: string, color: Color3, shape: Enum.PartType?, transparency: number?): BasePart
	local part = Instance.new("Part")
	part.Name = name
	part.Material = Enum.Material.Neon
	part.Color = color
	part.Transparency = transparency or 1
	part.Anchored = true
	part.CanCollide = false
	part.CanTouch = false
	part.CanQuery = false
	part.CastShadow = false
	part.Size = Vector3.one * 0.1
	if shape then
		part.Shape = shape
	end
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

local function FindOptional(root: Instance?, ...: string): Instance?
	local current: Instance? = root
	for i = 1, select("#", ...) do
		if not current then
			return nil
		end
		local childName = select(i, ...)
		current = current:FindFirstChild(childName)
	end
	return current
end

local function FindBasePart(root: Instance?, ...: string): BasePart?
	local found = FindOptional(root, ...)
	return if found and found:IsA("BasePart") then found else nil
end

local function BodyAnchorPos(item: Types.ItemView): Vector3?
	local model = item.model
	if not model or model.Parent == nil then
		return nil
	end
	local torso = model:FindFirstChild("UpperTorso")
	if torso and torso:IsA("BasePart") then
		return torso.Position
	end
	local primary = model.PrimaryPart
	if primary then
		return primary.Position
	end
	return model:GetPivot().Position
end

local function PlayLocalAutoSound(self: View, name: string, pos: Vector3, multiplier: number, now: number): ()
	if not Sound or not Sound.Play then
		return
	end
	local lastAt = self.lastSoundAt[name]
	if lastAt and now - lastAt < SoundCooldownSeconds then
		return
	end
	local localPlayer = Players.LocalPlayer
	local char = if localPlayer then localPlayer.Character else nil
	local root = if char then char:FindFirstChild("HumanoidRootPart") else nil
	if not root or not root:IsA("BasePart") then
		return
	end
	if (root.Position - pos).Magnitude > Config.Automation.Line.SoundMaxDistance then
		return
	end
	self.lastSoundAt[name] = now
	Sound.Play(name, pos, multiplier)
end

local function RecordVisual(restores: { VisualRestore }, restoreMap: { [BasePart]: VisualRestore }, part: BasePart?): BasePart?
	if part then
		local entry: VisualRestore = {
			part = part,
			color = part.Color,
			material = part.Material,
			transparency = part.Transparency,
		}
		table.insert(restores, entry)
		restoreMap[part] = entry
	end
	return part
end

local function RestorePartColor(self: View, part: BasePart?, fallback: Color3): ()
	if not part then
		return
	end
	local entry = self.restoreMap[part]
	part.Color = if entry then entry.color else fallback
end

function View.new(district: Instance, paintView: PaintView.View): View?
	local autoLine = district:FindFirstChild("AutomationLine")
	if not autoLine then
		return nil
	end
	local folder = Instance.new("Folder")
	folder.Name = "AutomationLinePresentation"
	folder.Parent = workspace

	local restores: { VisualRestore } = {}
	local restoreMap: { [BasePart]: VisualRestore } = {}
	local runeMachine = autoLine:FindFirstChild("AutoRuneMachine")
	local smelterMachine = autoLine:FindFirstChild("AutoSmelterMachine")
	local workBed = FindBasePart(runeMachine, "WorkBedAnchor")
	local passAnchor = FindBasePart(runeMachine, "TransferPassAnchor")
	local passLightInst = if passAnchor then passAnchor:FindFirstChild("TransferPassLight") else nil
	local passLight = if passLightInst and passLightInst:IsA("Light") then passLightInst else nil
	local inletAnchor = FindBasePart(smelterMachine, "FurnaceInletAnchor")
	local smelterCenter = FindBasePart(smelterMachine, "MachineCenterAnchor")
	local furnaceBelt = FindBasePart(smelterMachine, "Colliders", "FurnaceBelt")
	local rampPart = FindBasePart(runeMachine, "Colliders", "Ramp")
	local fastChuteDoorPart = FindBasePart(
		district,
		"UpperStreetCompletion",
		"NewShop_Noodles",
		"Bldg_E_Bot_15_GarageDoor_a",
		"Bldg_A_Bot_15_GarageDoor_a_rollup"
	)

	local emitters: { BasePart } = {}
	for _, name in { "LaserEmitter_1", "LaserEmitter_2", "LaserEmitter_3" } do
		local found = if runeMachine then runeMachine:FindFirstChild(name, true) else nil
		if found and found:IsA("BasePart") then
			table.insert(emitters, found)
		end
	end
	if #emitters == 0 and runeMachine then
		for _, name in { "light52", "light51", "light53" } do
			local found = runeMachine:FindFirstChild(name, true)
			if found and found:IsA("BasePart") then
				table.insert(emitters, found)
			end
		end
	end

	local function VisualPart(parent: Instance?, ...: string): BasePart?
		if not parent then
			return nil
		end
		for i = 1, select("#", ...) do
			local name = select(i, ...)
			local found = parent:FindFirstChild(name, true)
			if found and found:IsA("BasePart") then
				return RecordVisual(restores, restoreMap, found)
			end
		end
		return nil
	end

	local lasers: { BasePart } = {}
	local laserHits: { BasePart } = {}
	for i = 1, LaserCount do
		table.insert(lasers, MakePart(folder, "RuneLaser_" .. tostring(i), if i % 2 == 1 then Cyan else Magenta))
		table.insert(laserHits, MakePart(folder, "LaserSpark_" .. tostring(i), Magenta, Enum.PartType.Ball))
	end

	local scanCurtain = MakePart(folder, "TransferScanCurtain", Cyan)
	local furnaceLightRoot = MakePart(folder, "AutoSmelterGlow", Violet)
	local furnaceLight = Instance.new("PointLight")
	furnaceLight.Color = Violet
	furnaceLight.Range = 14
	furnaceLight.Brightness = 0
	furnaceLight.Enabled = false
	furnaceLight.Parent = furnaceLightRoot

	local chimneySparks: { ChimneySpark } = {}
	for i = 1, 6 do
		table.insert(chimneySparks, {
			part = MakePart(folder, "ChimneySpark_" .. tostring(i), if i % 2 == 0 then Cyan else Violet, Enum.PartType.Ball),
			phase = (i - 1) / 6,
			offsetX = ((i % 3) - 1) * 0.65,
			offsetZ = (math.floor((i - 1) / 3) - 0.5) * 0.7,
		})
	end

	local freeRipples: { BasePart } = {}
	for i = 1, RipplePoolSize do
		local ring = MakePart(folder, "ChuteRipple_" .. tostring(i), Cyan, Enum.PartType.Cylinder)
		table.insert(freeRipples, ring)
	end

	local soulTemplate = ModelTemplates.FindEffectInstance("SoulBoilVfx")
	local phantomTplInst = if soulTemplate then soulTemplate:FindFirstChild("SoulPhantom") else nil
	local phantomTpl = if phantomTplInst and phantomTplInst:IsA("Model") then phantomTplInst else nil
	local chimneyPhantoms: { ChimneyPhantomSlot } = {}
	for i = 1, ChimneyPhantomPoolSize do
		local model: Model
		local body: BasePart
		if phantomTpl and phantomTpl.PrimaryPart then
			model = phantomTpl:Clone()
			model.Name = "ChimneySoulPhantom_" .. tostring(i)
			body = model.PrimaryPart :: BasePart
			model.Parent = folder
		else
			model = Instance.new("Model")
			model.Name = "ChimneySoulFallback_" .. tostring(i)
			body = MakePart(folder, "Body", Cyan, Enum.PartType.Ball)
			body.Size = Vector3.new(1.5, 2.4, 0.8)
			body.Parent = model
			model.PrimaryPart = body
			model.Parent = folder
		end
		body.Anchored = true
		body.CanCollide, body.CanTouch, body.CanQuery = false, false, false
		body.CastShadow = false
		body.Massless = true
		body.Transparency = 1
		local ff = body:FindFirstChild("FaceDecal")
		local fb = body:FindFirstChild("FaceDecalBack")
		local faceFront = if ff and ff:IsA("Decal") then ff else nil
		local faceBack = if fb and fb:IsA("Decal") then fb else nil
		if faceFront then faceFront.Transparency = 1 end
		if faceBack then faceBack.Transparency = 1 end
		table.insert(chimneyPhantoms, {
			model = model,
			body = body,
			baseSize = body.Size * 0.55,
			faceFront = faceFront,
			faceBack = faceBack,
			active = false,
			origin = Vector3.zero,
			started = 0,
			color = Cyan,
		})
	end

	local ringTplInst = if soulTemplate then soulTemplate:FindFirstChild("SoulRuneShockRing") else nil
	local ringTpl = if ringTplInst and ringTplInst:IsA("BasePart") then ringTplInst else nil
	local chimneyRings: { ChimneyRingSlot } = {}
	for i = 1, ChimneyPhantomPoolSize do
		local part: BasePart
		local baseSize: Vector3
		if ringTpl then
			part = ringTpl:Clone()
			part.Name = "ChimneySoulRing_" .. tostring(i)
			part.Transparency = 1
			part.Parent = folder
			baseSize = part.Size * 0.45
		else
			part = MakePart(folder, "ChimneySoulRingFallback_" .. tostring(i), Cyan, Enum.PartType.Cylinder)
			if part:IsA("Part") then
				part.Shape = Enum.PartType.Cylinder
			end
			baseSize = Vector3.new(2.2, 0.25, 2.2)
		end
		table.insert(chimneyRings, {
			part = part,
			baseSize = baseSize,
			active = false,
			origin = Vector3.zero,
			started = 0,
			color = Cyan,
		})
	end

	return setmetatable({
		folder = folder,
		clerk = AutoClerkView.new(folder),
		paintView = paintView,
		autoLine = autoLine,
		workBed = workBed,
		passAnchor = passAnchor,
		passLight = passLight,
		inletAnchor = inletAnchor,
		smelterCenter = smelterCenter,
		furnaceBelt = furnaceBelt,
		rampPart = rampPart,
		emitters = emitters,
		gantryWest = VisualPart(runeMachine, "light28", "light48"),
		gantryEast = VisualPart(runeMachine, "light49", "light47"),
		gantryTop = VisualPart(runeMachine, "light36", "Runelaserbar1", "light33"),
		reactorWindow = VisualPart(smelterMachine, "light58"),
		reactorSideL = VisualPart(smelterMachine, "light55"),
		reactorSideR = VisualPart(smelterMachine, "light57"),
		chimneyPart = VisualPart(smelterMachine, "light56"),
		restores = restores,
		restoreMap = restoreMap,
		lasers = lasers,
		laserHits = laserHits,
		scanCurtain = scanCurtain,
		scanStarted = -math.huge,
		prevPassLit = false,
		furnaceLightRoot = furnaceLightRoot,
		furnaceLight = furnaceLight,
		furnacePulseStarted = -math.huge,
		eastFlashStarted = -math.huge,
		chimneySparks = chimneySparks,
		chimneyPhantoms = chimneyPhantoms,
		chimneyRings = chimneyRings,
		freeRipples = freeRipples,
		ripples = {},
		freeTrails = {},
		flights = {},
		freeImpacts = {},
		impacts = {},
		runeFlashes = {},
		lastSmelterEnds = 0,
		lastAutoShelfCounts = {},
		hasAutoShelfSnapshot = false,
		lastFastChuteUnlocked = nil,
		fastChuteDoorPart = fastChuteDoorPart,
		lastSoundAt = {},
		onHoldArrival = nil,
		onArrive = nil,
	}, View)
end

function View.SetArrivalCallbacks(
	self: View,
	onHoldArrival: ((shelfKey: string, count: number) -> ())?,
	onArrive: ((shelfKey: string, count: number) -> ())?
): ()
	self.onHoldArrival = onHoldArrival
	self.onArrive = onArrive
end

local function SpawnRipple(self: View, pos: Vector3, now: number): ()
	local ring = table.remove(self.freeRipples)
	if not ring then
		return
	end
	ring.Position = Vector3.new(pos.X, pos.Y, pos.Z)
	table.insert(self.ripples, { part = ring, origin = Vector3.new(pos.X, pos.Y, pos.Z), started = now })
end

local function ResolveShelfColor(quality: number?): Color3
	if quality and quality > 1 then
		return GameData.GetPotionCrystalColor(quality)
	end
	return Cyan
end

local function AcquireTrail(self: View, baseColor: Color3): { BasePart }
	local cached = table.remove(self.freeTrails)
	if cached then
		for i, part in cached do
			part.Color = baseColor:Lerp(Violet, (i - 1) / TrailCount)
		end
		return cached
	end
	local parts: { BasePart } = {}
	for i = 1, TrailCount do
		table.insert(parts, MakePart(self.folder, "AutoPotionTrail_" .. tostring(i), baseColor:Lerp(Violet, (i - 1) / TrailCount)))
	end
	return parts
end

local function TrailPoint(from: Vector3, to: Vector3, t: number): Vector3
	return from:Lerp(to, t) + Vector3.yAxis * (math.sin(t * math.pi) * 2.1)
end

local function SpawnImpact(self: View, pos: Vector3, now: number, color: Color3): ()
	local part = table.remove(self.freeImpacts) or MakePart(self.folder, "AutoPotionImpact", color, Enum.PartType.Ball)
	part.Color = color
	part.Position = pos
	table.insert(self.impacts, { part = part, started = now })
end

function View.OnSnapshot(
	self: View,
	snapshot: Types.Snapshot,
	prevItems: { [string]: Types.ItemView },
	nextItems: { [string]: Types.ItemView },
	animate: boolean,
	now: number
): ()
	local shelf: Types.PotionShelfStock = snapshot.autoShelfItems or ({} :: Types.PotionShelfStock)
	local prevShelfCounts = table.clone(self.lastAutoShelfCounts)
	local hadSnapshot = self.hasAutoShelfSnapshot
	table.clear(self.lastAutoShelfCounts)
	for key, stock in shelf do
		self.lastAutoShelfCounts[key] = stock.count
		local quality = tonumber(key)
		if quality then AutoClerkView.Remember(self.clerk, quality, stock.pose) end
	end
	self.hasAutoShelfSnapshot = true
	local nextFastChuteUnlocked = (snapshot.unlockedFacilities ~= nil and snapshot.unlockedFacilities[FacilityId.FastChute] == true)
	local prevFastChuteUnlocked = self.lastFastChuteUnlocked
	self.lastFastChuteUnlocked = nextFastChuteUnlocked
	if not animate then
		self.lastSmelterEnds = snapshot.autoSmelterEnds or 0
		for index = #self.flights, 1, -1 do
			local flight = self.flights[index]
			for _, part in flight.parts do
				part.Transparency = 1
			end
			table.insert(self.freeTrails, flight.parts)
			table.remove(self.flights, index)
		end
		return
	end

	if prevFastChuteUnlocked == false and nextFastChuteUnlocked then
		local doorPos = if self.fastChuteDoorPart then self.fastChuteDoorPart.Position else nil
		if doorPos and Sound and Sound.Play then
			local localPlayer = Players.LocalPlayer
			local char = if localPlayer then localPlayer.Character else nil
			local root = if char then char:FindFirstChild("HumanoidRootPart") else nil
			if root and root:IsA("BasePart") and (root.Position - doorPos).Magnitude <= Config.Automation.FastChuteDoor.OpenSoundMaxDistance then
				Sound.Play(
					Config.Automation.FastChuteDoor.OpenSoundName,
					doorPos,
					Config.Automation.FastChuteDoor.OpenSoundVolumeMultiplier
				)
			end
		end
	end

	for id, item in nextItems do
		local prior = prevItems[id]
		if item.location == "Chute" and (not prior or prior.location ~= "Chute") then
			local pos = BodyAnchorPos(item)
			if pos then
				SpawnRipple(self, Vector3.new(pos.X, 1.50, pos.Z), now)
			end
		end
		if prior and prior.location == "AutoRune" and (item.location == "AutoOutput" or item.location == "AutoSmelter" or item.location == "AutoOverflow") then
			self.eastFlashStarted = now
			self.runeFlashes[id] = { id = id, started = now }
			self.paintView:ActivateAll(id, true)
			self.paintView:SetSacrifice(id, 1, 0)
			if self.workBed then
				PlayLocalAutoSound(self, "PaintComplete", self.workBed.Position, RuneCompleteVolumeMultiplier, now)
			end
		end
		if item.location == "AutoSmelter" and item.stage == "Converting" and (not prior or prior.stage ~= "Converting") then
			self.furnacePulseStarted = now
			local soundPos = if self.inletAnchor then self.inletAnchor.Position elseif self.smelterCenter then self.smelterCenter.Position else nil
			if soundPos then
				PlayLocalAutoSound(self, "AltarPlace", soundPos, SmelterStartVolumeMultiplier, now)
			end
		end
	end

	local nextSmelterEnds = snapshot.autoSmelterEnds or 0
	if nextSmelterEnds > 0 and nextSmelterEnds ~= self.lastSmelterEnds then
		self.furnacePulseStarted = now
	end
	self.lastSmelterEnds = nextSmelterEnds

	if hadSnapshot then
		local center = if self.smelterCenter then self.smelterCenter.Position else Vector3.new(-3.78, 4.45, -26.53)
		local origin = center + Vector3.new(5.2, 1.0, -2.8)
		local producedAny = false
		for shelfKey, stock in shelf do
			local prevCount = prevShelfCounts[shelfKey] or 0
			if stock.count > prevCount then
				local delta = stock.count - prevCount
				local baseColor = ResolveShelfColor(tonumber(shelfKey))
				local target = stock.pose.Position + Vector3.yAxis * 0.4
				table.insert(self.flights, {
					shelfKey = shelfKey,
					count = delta,
					color = baseColor,
					target = target,
					origin = origin,
					started = now,
					parts = AcquireTrail(self, baseColor),
				})
				if self.onHoldArrival then
					self.onHoldArrival(shelfKey, delta)
				end
				producedAny = true
			end
		end
		if producedAny then
			PlayLocalAutoSound(self, "AltarComplete", origin, SmelterCompleteVolumeMultiplier, now)
			local chimneyOrigin = if self.chimneyPart then (self.chimneyPart.Position + Vector3.yAxis * 0.8) else (center + Vector3.new(0, 6.8, -3.0))
			local popColor = Cyan
			for shelfKey, stock in shelf do
				if stock.count > (prevShelfCounts[shelfKey] or 0) then
					popColor = ResolveShelfColor(tonumber(shelfKey))
					break
				end
			end
			for _, slot in self.chimneyPhantoms do
				if not slot.active then
					slot.active = true
					slot.origin = chimneyOrigin
					slot.started = now
					slot.color = popColor
					slot.body.Color = popColor
					break
				end
			end
			for _, ringSlot in self.chimneyRings do
				if not ringSlot.active then
					ringSlot.active = true
					ringSlot.origin = chimneyOrigin + Vector3.yAxis * 2.2
					ringSlot.started = now
					ringSlot.color = popColor
					ringSlot.part.Color = popColor
					break
				end
			end
		end
	end
end

local function StepRipples(self: View, now: number): ()
	for index = #self.ripples, 1, -1 do
		local ripple = self.ripples[index]
		local t = math.clamp((now - ripple.started) / RippleSeconds, 0, 1)
		if t >= 1 then
			ripple.part.Transparency = 1
			table.insert(self.freeRipples, ripple.part)
			table.remove(self.ripples, index)
		else
			local diameter = 1.6 + t * 5.2
			ripple.part.Size = Vector3.new(0.08, diameter, diameter)
			ripple.part.CFrame = CFrame.new(ripple.origin) * CFrame.Angles(0, 0, math.pi / 2)
			ripple.part.Color = Cyan:Lerp(Violet, t)
			ripple.part.Transparency = 0.25 + 0.75 * t
		end
	end
end

local function StepRuneFlashes(self: View, now: number): ()
	for id, flash in self.runeFlashes do
		local t = math.clamp((now - flash.started) / FlashSeconds, 0, 1)
		if t >= 1 then
			self.paintView:ClearSacrifice(id)
			self.runeFlashes[id] = nil
		else
			self.paintView:SetSacrifice(id, 1 - t * t, 0)
		end
	end
end

local function StepFlights(self: View, now: number): ()
	for index = #self.flights, 1, -1 do
		local flight = self.flights[index]
		local target = flight.target
		local t = math.clamp((now - flight.started) / FlightSeconds, 0, 1)
		if t >= 1 then
			SpawnImpact(self, target, now, flight.color)
			for _, part in flight.parts do
				part.Transparency = 1
			end
			table.insert(self.freeTrails, flight.parts)
			table.remove(self.flights, index)
			if self.onArrive then
				self.onArrive(flight.shelfKey, flight.count)
			end
			continue
		end
		for step, part in flight.parts do
			local head = math.max(0, t - (step - 1) * 0.035)
			local tail = math.max(0, t - step * 0.035)
			DrawLine(part, TrailPoint(flight.origin, target, tail), TrailPoint(flight.origin, target, head), 0.24 - step * 0.025, (step - 1) * 0.13)
		end
	end
	for index = #self.impacts, 1, -1 do
		local impact = self.impacts[index]
		local t = math.clamp((now - impact.started) / ImpactSeconds, 0, 1)
		if t >= 1 then
			impact.part.Transparency = 1
			table.insert(self.freeImpacts, impact.part)
			table.remove(self.impacts, index)
		else
			impact.part.Size = Vector3.one * (0.3 + t * 1.1)
			impact.part.Transparency = 0.15 + 0.85 * t
		end
	end
end

local function StepChimneyEcho(self: View, now: number): ()
	local cam = workspace.CurrentCamera
	for _, slot in self.chimneyPhantoms do
		if not slot.active then continue end
		local t = math.clamp((now - slot.started) / ChimneyPhantomSeconds, 0, 1)
		if t >= 1 then
			slot.active = false
			slot.body.Transparency = 1
			if slot.faceFront then slot.faceFront.Transparency = 1 end
			if slot.faceBack then slot.faceBack.Transparency = 1 end
			continue
		end
		local ease = 1 - (1 - t) * (1 - t)
		local pos = slot.origin + Vector3.new(math.sin(t * math.pi * 3) * 0.35, ease * 2.8, math.cos(t * math.pi * 2.5) * 0.25)
		local scale = if t < 0.65 then (0.75 + t * 0.65) else math.max(0.18, 1.17 * (1 - (t - 0.65) / 0.35))
		slot.body.Size = Vector3.new(slot.baseSize.X * scale, slot.baseSize.Y * scale * 1.15, slot.baseSize.Z * scale)
		local facePos = if cam then Vector3.new(cam.CFrame.Position.X, pos.Y, cam.CFrame.Position.Z) else (pos + Vector3.zAxis)
		local cf = if (facePos - pos).Magnitude > 0.05 then CFrame.lookAt(pos, facePos) else CFrame.new(pos)
		slot.body.CFrame = cf * CFrame.Angles(0, t * math.pi * 1.8, math.sin(t * math.pi * 4) * 0.25)
		local trans = math.clamp(0.42 + t * 0.58, 0.4, 1)
		slot.body.Transparency = trans
		if slot.faceFront then slot.faceFront.Transparency = math.clamp(trans - 0.25, 0.08, 1) end
		if slot.faceBack then slot.faceBack.Transparency = math.clamp(trans - 0.25, 0.08, 1) end
	end
	for _, ringSlot in self.chimneyRings do
		if not ringSlot.active then continue end
		local t = math.clamp((now - ringSlot.started) / ChimneyRingSeconds, 0, 1)
		if t >= 1 then
			ringSlot.active = false
			ringSlot.part.Transparency = 1
			continue
		end
		local ease = 1 - (1 - t) * (1 - t) * (1 - t)
		local scale = 0.35 + ease * 1.85
		ringSlot.part.Size = Vector3.new(ringSlot.baseSize.X * scale, ringSlot.baseSize.Y * (1 - 0.5 * t), ringSlot.baseSize.Z * scale)
		ringSlot.part.CFrame = CFrame.new(ringSlot.origin) * CFrame.Angles(0, t * 2.8, 0)
		ringSlot.part.Transparency = 0.15 + 0.85 * (t * t)
	end
end

function View.Step(self: View, snapshot: Types.Snapshot?, items: { [string]: Types.ItemView }, now: number, serverNow: number): ()
	AutoClerkView.Step(self.clerk, serverNow)
	StepRipples(self, now)
	StepRuneFlashes(self, now)
	StepFlights(self, now)
	StepChimneyEcho(self, now)

	-- 查找处于 AutoRune 阶段的白膜并判断是在滑入床面还是已经上床画符
	local runeItem: Types.ItemView? = nil
	for _, item in items do
		if item.location == "AutoRune" then
			runeItem = item
			break
		end
	end

	local bedPos = if self.workBed then self.workBed.Position else Vector3.new(-25.70, 4.55, -26.84)
	local runePos = if runeItem then BodyAnchorPos(runeItem) else nil
	local isIntaking = runePos ~= nil and Vector3.new(runePos.X - bedPos.X, 0, runePos.Z - bedPos.Z).Magnitude > 1.25
	local isEngraving = runePos ~= nil and not isIntaking and snapshot ~= nil and (snapshot.autoRuneEnds or 0) > serverNow
	if runeItem and snapshot then
		if runeItem.totemId then
			self.paintView:SetTotem(runeItem.id, runeItem.totemId)
		end
		self.paintView:SetAlwaysVisible(runeItem.id, true)
		if isEngraving then
			local wave = AutoRunePattern.WaveProgress(serverNow, snapshot.autoRuneEnds :: number)
			self.paintView:SetWaveProgress(runeItem.id, wave)
		end
	end

	-- 1. 三头激光扫射 + 落点火花（适配脚朝玩家平躺姿态：X 横向窄、Z 纵向长）
	if isEngraving and runePos then
		for i = 1, LaserCount do
			local emitter = self.emitters[i]
			local startPos = if emitter then emitter.Position else bedPos + Vector3.new((i - 2) * 3.8, 4.6, 1.1)
			local sweepX = math.sin(now * (6.2 + i * 1.1) + i * 1.7) * 0.85
			local sweepZ = math.cos(now * (7.5 + i * 1.3) + i * 2.1) * 1.85
			local targetPos = runePos + Vector3.new(sweepX, 0.45, sweepZ)
			DrawLine(self.lasers[i], startPos, targetPos, 0.085, 0.15)
			local spark = self.laserHits[i]
			spark.Position = targetPos
			spark.Size = Vector3.one * (0.24 + 0.1 * math.sin(now * 28 + i))
			spark.Transparency = 0.08
		end
		if self.gantryTop then
			self.gantryTop.Color = Cyan:Lerp(Magenta, 0.5 + 0.5 * math.sin(now * 14))
		end
	else
		for i = 1, LaserCount do
			self.lasers[i].Transparency = 1
			self.laserHits[i].Transparency = 1
		end
		RestorePartColor(self, self.gantryTop, Cyan)
	end

	if self.gantryEast then
		local eastFlash = math.clamp(1 - (now - self.eastFlashStarted) / FlashSeconds, 0, 1)
		if eastFlash > 0 then
			self.gantryEast.Color = Violet:Lerp(Cyan, eastFlash)
		else
			RestorePartColor(self, self.gantryEast, Violet)
		end
	end

	-- 2. 检测台扫描光幕
	local passLit = self.passLight ~= nil and self.passLight.Enabled
	if passLit and not self.prevPassLit then
		self.scanStarted = now
	end
	self.prevPassLit = passLit
	local scanAlpha = (now - self.scanStarted) / ScanSeconds
	if self.passAnchor and scanAlpha >= 0 and scanAlpha <= 1 then
		local p = self.passAnchor.Position
		local y = p.Y + 2.8 - scanAlpha * 3.2
		self.scanCurtain.Size = Vector3.new(0.14, 0.35, 5.2)
		self.scanCurtain.CFrame = CFrame.new(p.X, y, p.Z)
		self.scanCurtain.Color = Cyan:Lerp(Magenta, scanAlpha)
		self.scanCurtain.Transparency = 0.25 + 0.45 * math.abs(scanAlpha - 0.5) * 2
	else
		self.scanCurtain.Transparency = 1
	end

	-- 3. 炼化炉反应窗呼吸蓄能 + 烟囱魔力火星
	local smelterEnds = if snapshot then (snapshot.autoSmelterEnds or 0) else 0
	local smelting = smelterEnds > serverNow
	local pulse = math.clamp(1 - (now - self.furnacePulseStarted) / FlashSeconds, 0, 1)
	if smelting or pulse > 0 then
		local remaining = if smelting then math.max(0, smelterEnds - serverNow) else 0
		local progress = if smelting then math.clamp(1 - remaining / math.max(Config.Automation.Line.SmelterSeconds, 0.1), 0, 1) else 0
		local breathe = 0.5 + 0.5 * math.sin(now * (5 + progress * 10))
		local centerPos = if self.smelterCenter then self.smelterCenter.Position else Vector3.new(-3.78, 4.45, -26.53)
		self.furnaceLightRoot.Position = centerPos + Vector3.new(0, 1.0, 2.5)
		self.furnaceLight.Enabled = true
		self.furnaceLight.Brightness = 0.6 + progress * 1.4 + breathe * 0.45 + pulse * 1.2
		self.furnaceLight.Color = Violet:Lerp(Magenta, progress * 0.65)
		local glowColor = Violet:Lerp(Magenta, 0.35 * breathe + 0.55 * progress)
		if self.reactorWindow then
			self.reactorWindow.Color = glowColor
		end
		if self.reactorSideL then
			self.reactorSideL.Color = glowColor
		end
		if self.reactorSideR then
			self.reactorSideR.Color = glowColor
		end
		local chimneyBase = if self.chimneyPart then self.chimneyPart.Position else centerPos + Vector3.new(0, 6.5, -3.0)
		for _, spark in self.chimneySparks do
			local p = (now * 0.75 + spark.phase) % 1
			spark.part.Position = chimneyBase + Vector3.new(spark.offsetX * (1 + p * 0.4), 0.3 + p * 3.8, spark.offsetZ * (1 + p * 0.4))
			spark.part.Size = Vector3.one * (0.28 * (1 - p * 0.65))
			spark.part.Transparency = 0.15 + 0.85 * p
		end
	else
		self.furnaceLight.Enabled = false
		RestorePartColor(self, self.reactorWindow, Violet)
		RestorePartColor(self, self.reactorSideL, Violet)
		RestorePartColor(self, self.reactorSideR, Violet)
		for _, spark in self.chimneySparks do
			spark.part.Transparency = 1
		end
	end
end

function View.Destroy(self: View): ()
	AutoClerkView.Destroy(self.clerk)
	for id in self.runeFlashes do
		self.paintView:ClearSacrifice(id)
	end
	table.clear(self.runeFlashes)
	for _, entry in self.restores do
		if entry.part.Parent ~= nil then
			entry.part.Color = entry.color
			entry.part.Material = entry.material
			entry.part.Transparency = entry.transparency
		end
	end
	table.clear(self.restores)
	self.folder:Destroy()
end

return View
