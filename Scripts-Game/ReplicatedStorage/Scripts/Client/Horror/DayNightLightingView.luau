-- 客户端昼夜光照与楼层感知浓雾表现：驱动 24 小时世界时钟流逝、关键帧光照渐变、室外街道/商铺灯光联动与一楼雾效粒子
--!strict
local Lighting = game:GetService("Lighting")
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local Shared = ReplicatedStorage.Scripts.Shared
local Config = require(Shared.GameConfig)
local ModelTemplates = require(Shared.ModelTemplates)
local HorrorTypes = require(Shared.HorrorTypes)
local HorrorRules = require(Shared.HorrorRules)

local DayNightLightingView = {}
DayNightLightingView.__index = DayNightLightingView

type OutdoorLightEntry = {
	light: Light,
	baseBrightness: number,
	baseEnabled: boolean,
}

type LightingKeyframe = {
	ClockTime: number,
	Brightness: number,
	Ambient: Color3,
	OutdoorAmbient: Color3,
	AtmosphereDensity: number,
	AtmosphereHaze: number,
}

export type SummonFogOverlay = {
	fogStart: number,
	fogEnd: number,
	fogColor: Color3,
}

export type View = typeof(setmetatable({} :: {
	phase: HorrorTypes.PhaseKind,
	phaseEndsAt: number,
	fogActive: boolean,
	needsSnap: boolean,
	atmosphere: Atmosphere?,
	capturedBaseAtmo: boolean,
	baseAtmoColor: Color3,
	baseAtmoDecay: Color3,
	baseAtmoOffset: number,
	currentAtmoColor: Color3,
	currentAtmoDecay: Color3,
	currentAtmoOffset: number,
	baseFogStart: number,
	baseFogEnd: number,
	baseFogColor: Color3,
	classicFogActive: boolean,
	currentFogStart: number,
	currentFogEnd: number,
	currentFogColor: Color3,
	summonFogOverlay: SummonFogOverlay?,
	fogEmitterPart: BasePart?,
	fogParticle: ParticleEmitter?,
	baseFogTransparency: NumberSequence?,
	gogglesFogActive: boolean,
	outdoorLights: { OutdoorLightEntry },
	outdoorLightsCollected: boolean,
	currentClock: number,
	currentBrightness: number,
	currentAmbient: Color3,
	currentOutdoor: Color3,
	currentDensity: number,
	currentHaze: number,
}, DayNightLightingView))

local DEFAULT_ATMO_COLOR = Color3.fromRGB(199, 170, 107)
local DEFAULT_ATMO_DECAY = Color3.fromRGB(92, 60, 13)

local function PointInBox(part: BasePart, pos: Vector3): boolean
	local lp = part.CFrame:PointToObjectSpace(pos)
	local h = part.Size * 0.5
	return math.abs(lp.X) <= h.X and math.abs(lp.Y) <= h.Y and math.abs(lp.Z) <= h.Z
end

local function IsLocalPlayerBasementSafe(): boolean
	local char = Players.LocalPlayer and Players.LocalPlayer.Character
	local root = if char then char:FindFirstChild("HumanoidRootPart") else nil
	if not root or not root:IsA("BasePart") then
		return false
	end
	local pos = root.Position
	local district = workspace:FindFirstChild("NeonContractDistrict")
	local markers = if district then district:FindFirstChild("HorrorMarkers") else nil
	local zones = if markers then markers:FindFirstChild("Zones") else nil
	if zones then
		local stair = zones:FindFirstChild("StairZone")
		if stair then
			for _, p in stair:GetChildren() do
				if p:IsA("BasePart") and PointInBox(p, pos) then
					return false
				end
			end
		end
		local door = zones:FindFirstChild("FirstFloorDoorZone")
		if door then
			for _, p in door:GetChildren() do
				if p:IsA("BasePart") and PointInBox(p, pos) then
					return false
				end
			end
		end
		local base = zones:FindFirstChild("BasementSafeZone")
		if base then
			for _, p in base:GetChildren() do
				if p:IsA("BasePart") and PointInBox(p, pos) then
					return true
				end
			end
		end
	end
	return pos.Y <= 11.5
end

local function EnsureFogEmitter(self: View): ()
	if self.fogEmitterPart and self.fogEmitterPart.Parent then
		return
	end
	local tpl = ModelTemplates.FindEffectInstance("FogOverlayEmitter")
	if tpl and tpl:IsA("BasePart") then
		local clone = tpl:Clone()
		clone.Name = "ClientFogOverlay"
		clone.Archivable = false
		clone.Position = Vector3.new(0, 22.5, -60)
		clone.Parent = workspace
		self.fogEmitterPart = clone
		local pe = clone:FindFirstChildWhichIsA("ParticleEmitter")
		self.fogParticle = pe
		self.baseFogTransparency = if pe then pe.Transparency else nil
		self.gogglesFogActive = false
	end
end

local function FindDescendantByPath(root: Instance, relativePath: string): Instance?
	local cur: Instance? = root
	for segment in string.gmatch(relativePath, "[^/]+") do
		if not cur then
			return nil
		end
		cur = cur:FindFirstChild(segment)
	end
	return cur
end

local function CollectOutdoorLights(self: View): ()
	if self.outdoorLightsCollected then
		return
	end
	local district = workspace:FindFirstChild("NeonContractDistrict")
	if not district then
		return
	end
	local seen: { [Light]: boolean } = {}
	local function addLight(inst: Instance): ()
		if inst:IsA("Light") and not seen[inst] then
			seen[inst] = true
			table.insert(self.outdoorLights, {
				light = inst,
				baseBrightness = inst.Brightness,
				baseEnabled = inst.Enabled,
			})
		end
	end

	for _, relPath in Config.Horror.Lighting.OutdoorLights.ContainerPaths do
		local container = FindDescendantByPath(district, relPath)
		if container then
			addLight(container)
			for _, desc in container:GetDescendants() do
				addLight(desc)
			end
		end
	end
	self.outdoorLightsCollected = true
end

local function SampleLightingKeyframes(clockTime: number): (number, Color3, Color3, number, number)
	local frames: { LightingKeyframe } = Config.Horror.Lighting.Keyframes :: any
	local count = #frames
	if count == 0 then
		local fallback = Config.Horror.Lighting.Day
		return fallback.Brightness, fallback.Ambient, fallback.OutdoorAmbient, fallback.AtmosphereDensity, fallback.AtmosphereHaze
	end
	if count == 1 then
		local only = frames[1]
		return only.Brightness, only.Ambient, only.OutdoorAmbient, only.AtmosphereDensity, only.AtmosphereHaze
	end

	local t = HorrorRules.WrapClockTime(clockTime)
	local a: LightingKeyframe = frames[count]
	local b: LightingKeyframe = frames[1]
	for i = 1, count - 1 do
		local cur = frames[i]
		local nxt = frames[i + 1]
		if t >= cur.ClockTime and t < nxt.ClockTime then
			a = cur
			b = nxt
			break
		end
	end

	local span = (b.ClockTime - a.ClockTime) % 24
	local alpha = if span > 0.0001 then math.clamp(((t - a.ClockTime) % 24) / span, 0, 1) else 0
	return a.Brightness + (b.Brightness - a.Brightness) * alpha,
		a.Ambient:Lerp(b.Ambient, alpha),
		a.OutdoorAmbient:Lerp(b.OutdoorAmbient, alpha),
		a.AtmosphereDensity + (b.AtmosphereDensity - a.AtmosphereDensity) * alpha,
		a.AtmosphereHaze + (b.AtmosphereHaze - a.AtmosphereHaze) * alpha
end

local function ApplyOutdoorLights(self: View, clockTime: number): ()
	if not self.outdoorLightsCollected then
		CollectOutdoorLights(self)
	end
	if #self.outdoorLights == 0 then
		return
	end
	local factor = HorrorRules.ComputeOutdoorLightFactor(clockTime, Config.Horror.Lighting.OutdoorLights)
	local off = factor <= 0.005
	for _, entry in self.outdoorLights do
		local light = entry.light
		if light.Parent then
			if off then
				if light.Enabled then
					light.Enabled = false
				end
				if light.Brightness ~= 0 then
					light.Brightness = 0
				end
			else
				local targetEnabled = entry.baseEnabled
				local targetBrightness = entry.baseBrightness * factor
				if light.Enabled ~= targetEnabled then
					light.Enabled = targetEnabled
				end
				if math.abs(light.Brightness - targetBrightness) > 0.002 then
					light.Brightness = targetBrightness
				end
			end
		end
	end
end

function DayNightLightingView.new(): View
	local atmo = Lighting:FindFirstChildOfClass("Atmosphere")
	local cycle = Config.Horror.Cycle
	local initPhase: HorrorTypes.PhaseKind = if cycle.InitialPhase == "Night" then "Night" else "Day"
	local initDur = if initPhase == "Night" then cycle.NightDuration else cycle.DayDuration
	local initClock = HorrorRules.ComputeWorldClockTime(initPhase, initDur, cycle.DayDuration, cycle.NightDuration, cycle)
	local b, amb, outAmb, den, haze = SampleLightingKeyframes(initClock)

	local staleCC = Lighting:FindFirstChild("SummonFogColorCorrection")
	if staleCC then
		staleCC:Destroy()
	end

	local baseAtmoColor = if atmo then atmo.Color else DEFAULT_ATMO_COLOR
	local baseAtmoDecay = if atmo then atmo.Decay else DEFAULT_ATMO_DECAY
	local baseAtmoOffset = if atmo then atmo.Offset else 0.25
	local baseFogStart = Lighting.FogStart
	local baseFogEnd = Lighting.FogEnd
	local baseFogColor = Lighting.FogColor

	local view = setmetatable({
		phase = initPhase,
		phaseEndsAt = workspace:GetServerTimeNow() + initDur,
		fogActive = false,
		needsSnap = true,
		atmosphere = atmo,
		capturedBaseAtmo = atmo ~= nil,
		baseAtmoColor = baseAtmoColor,
		baseAtmoDecay = baseAtmoDecay,
		baseAtmoOffset = baseAtmoOffset,
		currentAtmoColor = baseAtmoColor,
		currentAtmoDecay = baseAtmoDecay,
		currentAtmoOffset = baseAtmoOffset,
		baseFogStart = baseFogStart,
		baseFogEnd = baseFogEnd,
		baseFogColor = baseFogColor,
		classicFogActive = false,
		currentFogStart = baseFogStart,
		currentFogEnd = baseFogEnd,
		currentFogColor = baseFogColor,
		summonFogOverlay = nil :: SummonFogOverlay?,
		fogEmitterPart = nil,
		fogParticle = nil,
		baseFogTransparency = nil,
		gogglesFogActive = false,
		outdoorLights = {},
		outdoorLightsCollected = false,
		currentClock = initClock,
		currentBrightness = b,
		currentAmbient = amb,
		currentOutdoor = outAmb,
		currentDensity = if atmo then atmo.Density else den,
		currentHaze = if atmo then atmo.Haze else haze,
	}, DayNightLightingView)
	EnsureFogEmitter(view)
	CollectOutdoorLights(view)
	return view
end

function DayNightLightingView.SetState(
	self: View,
	phase: HorrorTypes.PhaseKind,
	fogActive: boolean,
	phaseEndsAt: number?,
	snapClock: boolean?
): ()
	self.phase = phase
	self.fogActive = fogActive
	if phaseEndsAt ~= nil then
		self.phaseEndsAt = phaseEndsAt
	end
	if snapClock then
		self.needsSnap = true
	end
end

function DayNightLightingView.SetSummonFogOverlay(self: View, overlay: SummonFogOverlay?): ()
	self.summonFogOverlay = overlay
end

function DayNightLightingView.Update(self: View, dt: number, serverNow: number?): ()
	local now = serverNow or workspace:GetServerTimeNow()
	local cycle = Config.Horror.Cycle
	local remaining = if self.phase == "DawnBlocked" or self.phase == "WipeResetting"
		then 0
		else math.max(0, self.phaseEndsAt - now)
	local targetClock = HorrorRules.ComputeWorldClockTime(
		self.phase,
		remaining,
		cycle.DayDuration,
		cycle.NightDuration,
		cycle
	)

	-- 跨零点最短环形差值，大幅跳变直接对齐，小幅跨度（如 05:45 -> 06:00）平滑推进
	local diff = ((targetClock - self.currentClock + 12) % 24) - 12
	local snapped = self.needsSnap or math.abs(diff) > 1.5
	if snapped then
		self.currentClock = targetClock
		self.needsSnap = false
	else
		local smoothSec = math.max(0.15, cycle.ClockSmoothSeconds)
		local clockAlpha = 1 - math.exp(-math.min(dt, 0.2) * (4.5 / smoothSec))
		self.currentClock = HorrorRules.WrapClockTime(self.currentClock + diff * clockAlpha)
	end

	local targetBrightness, targetAmbient, targetOutdoor, targetDensity, targetHaze = SampleLightingKeyframes(self.currentClock)
	local isNight = self.phase == "Night" or self.phase == "DawnBlocked"
	local hasNightGoggles = Players.LocalPlayer ~= nil and Players.LocalPlayer:GetAttribute("Perm_PERM05") == true
	local gogglesActiveHere = false
	if isNight and self.fogActive then
		if IsLocalPlayerBasementSafe() then
			targetDensity = Config.Horror.FogHunt.BasementAtmosphereDensity
			targetHaze = Config.Horror.FogHunt.BasementAtmosphereHaze
		elseif hasNightGoggles then
			gogglesActiveHere = true
			targetDensity = Config.PermanentTuning.NightGogglesAtmosphereDensity
			targetHaze = Config.PermanentTuning.NightGogglesAtmosphereHaze
		else
			targetDensity = Config.Horror.FogHunt.FirstFloorAtmosphereDensity
			targetHaze = Config.Horror.FogHunt.FirstFloorAtmosphereHaze
		end
	end

	local transSec = math.max(0.25, cycle.LightingTransitionSeconds)
	local alpha = if snapped then 1 else 1 - math.exp(-math.min(dt, 0.2) * (3.5 / transSec) * 2.5)
	local fogAlpha = 1 - math.exp(-math.min(dt, 0.2) * 3.2)

	self.currentBrightness += (targetBrightness - self.currentBrightness) * alpha
	self.currentAmbient = self.currentAmbient:Lerp(targetAmbient, alpha)
	self.currentOutdoor = self.currentOutdoor:Lerp(targetOutdoor, alpha)
	self.currentDensity += (targetDensity - self.currentDensity) * fogAlpha
	self.currentHaze += (targetHaze - self.currentHaze) * fogAlpha
	self.currentAtmoColor = self.currentAtmoColor:Lerp(self.baseAtmoColor, fogAlpha)
	self.currentAtmoDecay = self.currentAtmoDecay:Lerp(self.baseAtmoDecay, fogAlpha)
	self.currentAtmoOffset += (self.baseAtmoOffset - self.currentAtmoOffset) * fogAlpha

	Lighting.ClockTime = self.currentClock
	Lighting.Brightness = self.currentBrightness
	Lighting.Ambient = self.currentAmbient
	Lighting.OutdoorAmbient = self.currentOutdoor

	if not self.classicFogActive and (not self.atmosphere or not self.atmosphere.Parent) then
		self.atmosphere = Lighting:FindFirstChildOfClass("Atmosphere")
		if self.atmosphere and not self.capturedBaseAtmo then
			self.capturedBaseAtmo = true
			self.baseAtmoColor = self.atmosphere.Color
			self.baseAtmoDecay = self.atmosphere.Decay
			self.baseAtmoOffset = self.atmosphere.Offset
			self.currentAtmoColor = self.baseAtmoColor
			self.currentAtmoDecay = self.baseAtmoDecay
			self.currentAtmoOffset = self.baseAtmoOffset
		end
	end

	local summonOverlay = self.summonFogOverlay
	if summonOverlay then
		if not self.classicFogActive then
			self.classicFogActive = true
			self.currentFogStart = Config.Horror.SummonFog.ClearFogStart
			self.currentFogEnd = Config.Horror.SummonFog.ClearFogEnd
			self.currentFogColor = summonOverlay.fogColor
			if self.atmosphere and self.atmosphere.Parent == Lighting then
				self.atmosphere.Parent = nil
			end
		end
		local classicAlpha = 1 - math.exp(-math.min(dt, 0.2) * 5.0)
		self.currentFogStart += (summonOverlay.fogStart - self.currentFogStart) * classicAlpha
		self.currentFogEnd += (summonOverlay.fogEnd - self.currentFogEnd) * classicAlpha
		self.currentFogColor = self.currentFogColor:Lerp(summonOverlay.fogColor, classicAlpha)
		Lighting.FogStart = self.currentFogStart
		Lighting.FogEnd = self.currentFogEnd
		Lighting.FogColor = self.currentFogColor
	else
		if self.classicFogActive then
			self.classicFogActive = false
			Lighting.FogStart = self.baseFogStart
			Lighting.FogEnd = self.baseFogEnd
			Lighting.FogColor = self.baseFogColor
			if self.atmosphere and self.atmosphere.Parent == nil then
				self.atmosphere.Parent = Lighting
			end
		end
		if self.atmosphere then
			self.atmosphere.Density = self.currentDensity
			self.atmosphere.Haze = self.currentHaze
			self.atmosphere.Color = self.currentAtmoColor
			self.atmosphere.Decay = self.currentAtmoDecay
			self.atmosphere.Offset = self.currentAtmoOffset
		end
	end

	ApplyOutdoorLights(self, self.currentClock)

	if self.fogParticle then
		self.fogParticle.Enabled = isNight and self.fogActive
		if self.gogglesFogActive ~= gogglesActiveHere and self.baseFogTransparency then
			self.gogglesFogActive = gogglesActiveHere
			if gogglesActiveHere then
				local offset = Config.PermanentTuning.NightGogglesFogParticleAlphaOffset
				local shifted: { NumberSequenceKeypoint } = {}
				for _, kp in self.baseFogTransparency.Keypoints do
					table.insert(shifted, NumberSequenceKeypoint.new(kp.Time, math.clamp(kp.Value + offset, 0, 1), kp.Envelope))
				end
				self.fogParticle.Transparency = NumberSequence.new(shifted)
			else
				self.fogParticle.Transparency = self.baseFogTransparency
			end
		end
	end
end

function DayNightLightingView.Destroy(self: View): ()
	local day = Config.Horror.Lighting.Day
	Lighting.ClockTime = day.ClockTime
	Lighting.Brightness = day.Brightness
	Lighting.Ambient = day.Ambient
	Lighting.OutdoorAmbient = day.OutdoorAmbient
	Lighting.FogStart = self.baseFogStart
	Lighting.FogEnd = self.baseFogEnd
	Lighting.FogColor = self.baseFogColor
	self.classicFogActive = false
	if self.atmosphere then
		if self.atmosphere.Parent == nil then
			self.atmosphere.Parent = Lighting
		end
		self.atmosphere.Density = day.AtmosphereDensity
		self.atmosphere.Haze = day.AtmosphereHaze
		self.atmosphere.Color = self.baseAtmoColor
		self.atmosphere.Decay = self.baseAtmoDecay
		self.atmosphere.Offset = self.baseAtmoOffset
	end
	local staleCC = Lighting:FindFirstChild("SummonFogColorCorrection")
	if staleCC then
		staleCC:Destroy()
	end
	for _, entry in self.outdoorLights do
		if entry.light.Parent then
			entry.light.Enabled = entry.baseEnabled
			entry.light.Brightness = entry.baseBrightness
		end
	end
	if self.fogEmitterPart then
		self.fogEmitterPart:Destroy()
		self.fogEmitterPart = nil
		self.fogParticle = nil
	end
end

return DayNightLightingView
