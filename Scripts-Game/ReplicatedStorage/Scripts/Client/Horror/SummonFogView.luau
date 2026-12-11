-- 怪物召唤进度雾效视图：采用 Roblox 原生精准距离雾（FogStart/FogEnd/FogColor）配合召唤点柔和脉动点光源，零过绘、零翻面且近处锐利清晰
--!strict
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local Shared = ReplicatedStorage.Scripts.Shared
local Config = require(Shared.GameConfig)
local HorrorRules = require(Shared.HorrorRules)

local SummonFogView = {}
SummonFogView.__index = SummonFogView

export type ThemeKind = "Ritual" | "Egg"

export type UpdateInput = {
	theme: ThemeKind?,
	origin: Vector3?,
	targetProgress: number,
	lockedErase: boolean,
	hasNightGoggles: boolean,
	inBasementOrStair: boolean,
	observerPos: Vector3?,
	basementBoundsMin: Vector3?,
	basementBoundsMax: Vector3?,
}

export type AtmosphereOverlay = {
	fogStart: number,
	fogEnd: number,
	fogColor: Color3,
}

export type View = typeof(setmetatable({} :: {
	lightPart: BasePart?,
	originLight: PointLight?,
	currentProgress: number,
	timeAccum: number,
	activeTheme: ThemeKind?,
	activeOrigin: Vector3?,
	appliedLightOrigin: Vector3?,
	appliedLightTheme: ThemeKind?,
	overlayScratch: AtmosphereOverlay,
}, SummonFogView))

local function DisableOriginLight(self: View): ()
	if self.originLight and self.originLight.Enabled then
		self.originLight.Enabled = false
	end
end

local function EnsureOriginLight(self: View): (BasePart, PointLight)
	if self.lightPart and self.lightPart.Parent and self.originLight and self.originLight.Parent then
		return self.lightPart, self.originLight
	end
	if self.lightPart then
		self.lightPart:Destroy()
		self.lightPart = nil
		self.originLight = nil
	end
	self.appliedLightOrigin = nil
	self.appliedLightTheme = nil

	local part = Instance.new("Part")
	part.Name = "ClientSummonFogOriginLight"
	part.Anchored = true
	part.CanCollide = false
	part.CanTouch = false
	part.CanQuery = false
	part.CastShadow = false
	part.Massless = true
	part.Transparency = 1
	part.Size = Vector3.new(0.5, 0.5, 0.5)
	part.Archivable = false

	local light = Instance.new("PointLight")
	light.Name = "SummonOriginLight"
	light.Shadows = false
	light.Enabled = false
	light.Brightness = 0
	light.Range = Config.Horror.SummonFog.OriginLightMinRange
	light.Parent = part

	part.Parent = workspace
	self.lightPart = part
	self.originLight = light
	return part, light
end

function SummonFogView.new(): View
	return setmetatable({
		lightPart = nil,
		originLight = nil,
		currentProgress = 0,
		timeAccum = 0,
		activeTheme = nil,
		activeOrigin = nil,
		appliedLightOrigin = nil,
		appliedLightTheme = nil,
		overlayScratch = {
			fogStart = Config.Horror.SummonFog.ClearFogStart,
			fogEnd = Config.Horror.SummonFog.ClearFogEnd,
			fogColor = Config.Horror.SummonFog.RitualTheme.FogColor,
		},
	}, SummonFogView)
end

function SummonFogView.Update(self: View, dt: number, input: UpdateInput): AtmosphereOverlay?
	local cfg = Config.Horror.SummonFog
	self.timeAccum += math.min(dt, 0.1)

	local clampedTarget = math.clamp(input.targetProgress, 0, 1)
	if input.theme ~= nil and input.origin ~= nil and clampedTarget > 0 then
		self.activeTheme = input.theme
		self.activeOrigin = input.origin
	end

	self.currentProgress = HorrorRules.StepSmoothIntensity(
		self.currentProgress,
		clampedTarget,
		dt,
		cfg.FadeInSeconds,
		cfg.FadeOutSeconds
	)

	local activeOrigin = self.activeOrigin
	local activeTheme = self.activeTheme
	if self.currentProgress <= 0.002 or activeOrigin == nil or activeTheme == nil then
		DisableOriginLight(self)
		if clampedTarget <= 0 then
			self.activeTheme = nil
			self.activeOrigin = nil
		end
		return nil
	end

	-- 玩家在一楼时关闭地下室召唤点光与距离雾覆盖，恢复一楼氛围
	if not input.inBasementOrStair then
		DisableOriginLight(self)
		return nil
	end

	local isRitual = activeTheme == "Ritual"
	local resolvedTheme: ThemeKind = if isRitual then "Ritual" else "Egg"
	local themeCfg = if isRitual then cfg.RitualTheme else cfg.EggTheme

	local lightPart, originLight = EnsureOriginLight(self)
	if self.appliedLightOrigin == nil or (activeOrigin - self.appliedLightOrigin).Magnitude >= 0.08 then
		lightPart.CFrame = CFrame.new(activeOrigin.X, activeOrigin.Y + cfg.OriginLightYOffset, activeOrigin.Z)
		self.appliedLightOrigin = activeOrigin
	end
	if self.appliedLightTheme ~= resolvedTheme then
		originLight.Color = themeCfg.OriginLightColor
		self.appliedLightTheme = resolvedTheme
	end

	local baseBrightness = cfg.OriginLightMinBrightness
		+ (cfg.OriginLightMaxBrightness - cfg.OriginLightMinBrightness) * self.currentProgress
	local pulseWave = 1 + cfg.OriginLightPulseAmplitude * math.sin(self.timeAccum * 2 * math.pi * cfg.OriginLightPulseHz)
	originLight.Brightness = math.max(0.05, baseBrightness * pulseWave)
	originLight.Range = cfg.OriginLightMinRange + (cfg.OriginLightMaxRange - cfg.OriginLightMinRange) * self.currentProgress
	if not originLight.Enabled then
		originLight.Enabled = true
	end

	local obsPos = input.observerPos
	if obsPos == nil then
		return nil
	end

	local radius, rawDensity = HorrorRules.ComputeSummonFogMetrics(
		self.currentProgress,
		cfg.MinRadius,
		cfg.MaxRadius,
		cfg.RadiusCurveExponent,
		cfg.DensityCurveExponent
	)
	if radius <= 0.001 then
		return nil
	end

	local globalFloor = HorrorRules.ComputeSummonFogGlobalFloor(
		self.currentProgress,
		cfg.GlobalBasementFloorStartProgress,
		cfg.GlobalBasementFloorMaxWeight
	)
	local distWeight = HorrorRules.ComputeSummonFogDistanceWeight(
		obsPos,
		activeOrigin,
		radius,
		cfg.AtmosphereOuterFalloffRatio,
		cfg.VerticalInfluenceTolerance,
		globalFloor
	)

	local fogStrength = math.clamp((cfg.FogFloorIntensity + (1 - cfg.FogFloorIntensity) * rawDensity) * distWeight, 0, 1)
	if fogStrength <= 0.002 then
		return nil
	end

	local targetFogStart = cfg.ClearFogStart + (cfg.FullFogStart - cfg.ClearFogStart) * fogStrength
	local endRatio = math.max(1, cfg.FullFogEnd) / math.max(1, cfg.ClearFogEnd)
	local targetFogEnd = cfg.ClearFogEnd * (endRatio ^ fogStrength)

	if input.hasNightGoggles then
		targetFogEnd *= cfg.NightGogglesFogEndMultiplier
	end
	if input.lockedErase then
		targetFogStart += cfg.LockedEraseFogStartBonus
		targetFogEnd += cfg.LockedEraseFogEndBonus
	end

	local out = self.overlayScratch
	out.fogStart = targetFogStart
	out.fogEnd = math.max(targetFogStart + 2, targetFogEnd)
	out.fogColor = themeCfg.FogColor
	return out
end

function SummonFogView.Reset(self: View): ()
	self.currentProgress = 0
	self.activeTheme = nil
	self.activeOrigin = nil
	self.appliedLightOrigin = nil
	self.appliedLightTheme = nil
	DisableOriginLight(self)
end

function SummonFogView.Destroy(self: View): ()
	self:Reset()
	if self.lightPart then
		self.lightPart:Destroy()
		self.lightPart = nil
		self.originLight = nil
	end
end

return SummonFogView