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

type SummoningMistZone = {
	partName: string,
	emitterName: string,
	prewarmCount: number,
	part: BasePart?,
	emitter: ParticleEmitter?,
	baseTransparency: NumberSequence?,
	isShutdown: boolean,
	prewarmed: boolean,
	lastFade: number,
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
	summoningAnchor: BasePart?,
	summoningMistZones: { SummoningMistZone },
	fogEmitterPart: BasePart?,
	fogParticle: ParticleEmitter?,
	baseFogTransparency: NumberSequence?,
	gogglesFogActive: boolean,
	restoreTunnelAtmosphere: { () -> () },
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

-- 地下室常驻远距深度雾 + 召唤区核心浓雾 + 远景局部球形雾走近淡出参数
local SUMMONING_CHAMBER_FOG = {
	OuterRadius = 46, -- 未找到雾区发射盒时，回退至以锚点为圆心开始收紧雾效的水平距离（studs）
	InnerRadius = 20, -- 未找到雾区发射盒时，回退至以锚点为圆心达到最浓雾效的水平距离（studs）
	OuterSurfaceDistance = 24, -- 距三组雾区最近水平包围盒表面开始向核心浓雾收紧的距离（studs）
	InnerSurfaceDistance = 4, -- 距三组雾区最近水平包围盒表面达到最浓召唤雾的距离（studs）
	MaxBasementY = 14.5, -- 地下室高度上限（防止一楼地面正上方误触发），studs
	EdgeFogStart = 22, -- 上下楼进出边缘时的远距起雾距离（与 Atmosphere 衔接无跳变），studs
	EdgeFogEnd = 135, -- 上下楼进出边缘时的能见度上限，studs
	FarFogStart = 34, -- 地下室远处加工区常驻深度雾起始距离（身边 34 studs 内保持清晰），studs
	FarFogEnd = 115, -- 地下室远处加工区常驻深度雾最大能见度（保留远景左右大片紫雾层次），studs
	FullFogStart = 6, -- 核心区浓稠雾起始距离（远看恶魔头隐于深雾、近看五芒星清晰），studs
	FullFogEnd = 36, -- 核心区浓稠雾最大能见度，studs
	FogColor = Color3.fromRGB(32, 16, 52), -- 低饱和烟暗紫深渊雾色（远看后区整体呈混沌紫雾）
	FadeOutEndThreshold = 122, -- 离开地下室时雾效淡出至该能见度后再恢复 Atmosphere，杜绝瞬跳，studs
	DistantMistFadeStart = 22, -- 各组远景迷雾粒子相对自身包围盒表面开始平滑淡出的距离（studs）
	DistantMistFadeEnd = 10, -- 各组远景迷雾粒子相对自身包围盒表面完全淡出并硬关停的距离（studs，预留 14~18 studs 粒子半宽余量）
	DistantMistReenableDistance = 13, -- 走远后重新开启对应发射器的滞回防抖表面距离（防止边界来回开关），studs
	DistantMistShutdownThreshold = 0.96, -- 淡出比例达到该阈值即执行 Enabled = false + Clear()，近处粒子严格归零
	DistantMistPrewarmCount = 10, -- 中心核心雾重新开启时的预发射数量
	WingMistPrewarmCount = 9, -- 左右侧翼迷雾重新开启时的预发射数量
	MistFadeWriteThreshold = 0.05, -- 透明度变化超过该步长才重建 NumberSequence，减少逐帧属性刷新开销
	LookBackDirection = Vector3.new(-1, 0, 0), -- 回望加工区/出口方向的水平单位向量（地下室西侧 -X）
	LookBackDotStart = 0.05, -- 相机水平视线与回望方向点积开始放宽雾效的起始阈值
	LookBackDotFull = 0.72, -- 相机水平视线与回望方向点积达到最大回望透视的阈值
	LookBackFullFogStart = 18, -- 核心区回头看向加工区时的起雾距离（studs）
	LookBackFullFogEnd = 80, -- 核心区回头看向加工区时的最大能见度（studs，可看清 42~70 studs 加工区灯火与轮廓）
	LookBackFogColor = Color3.fromRGB(48, 28, 72), -- 核心区回头看向加工区时微提亮的柔和暗紫雾色
}

local function PointInBox(part: BasePart, pos: Vector3): boolean
	local lp = part.CFrame:PointToObjectSpace(pos)
	local h = part.Size * 0.5
	return math.abs(lp.X) <= h.X and math.abs(lp.Y) <= h.Y and math.abs(lp.Z) <= h.Z
end

local function DistanceToBoxSurface(part: BasePart, worldPos: Vector3): number
	local lp = part.CFrame:PointToObjectSpace(worldPos)
	local h = part.Size * 0.5
	local dx = math.max(0, math.abs(lp.X) - h.X)
	local dy = math.max(0, math.abs(lp.Y) - h.Y)
	local dz = math.max(0, math.abs(lp.Z) - h.Z)
	return math.sqrt(dx * dx + dy * dy + dz * dz)
end

local function HorizontalDistanceToBoxSurface(part: BasePart, worldPos: Vector3): number
	local lp = part.CFrame:PointToObjectSpace(worldPos)
	local h = part.Size * 0.5
	local dx = math.max(0, math.abs(lp.X) - h.X)
	local dz = math.max(0, math.abs(lp.Z) - h.Z)
	return math.sqrt(dx * dx + dz * dz)
end

local function EnsureSummoningMistZones(self: View): ()
	local district: Instance? = nil
	local fogPart: Instance? = nil
	for _, zone in self.summoningMistZones do
		local emitter = zone.emitter
		local emitterPart = zone.part
		if not emitter or not emitter.Parent or not emitterPart or not emitterPart.Parent then
			if not district then
				district = workspace:FindFirstChild("NeonContractDistrict")
			end
			if district and not fogPart then
				local summoning = district:FindFirstChild("summoning")
				fogPart = if summoning then summoning:FindFirstChild("Fog") else nil
			end
			local mistObj = if fogPart then fogPart:FindFirstChild(zone.partName) else nil
			if mistObj and mistObj:IsA("BasePart") then
				local pe = mistObj:FindFirstChild(zone.emitterName)
				if pe and pe:IsA("ParticleEmitter") then
					zone.part = mistObj
					zone.emitter = pe
					zone.baseTransparency = pe.Transparency
					zone.isShutdown = not pe.Enabled
					zone.lastFade = -1
				end
			end
		end
	end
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

local function SampleSummoningChamberFogOverlay(self: View): SummonFogOverlay?
	local char = Players.LocalPlayer and Players.LocalPlayer.Character
	local root = if char then char:FindFirstChild("HumanoidRootPart") else nil
	if not root or not root:IsA("BasePart") then
		return nil
	end
	local pos = root.Position
	if pos.Y > SUMMONING_CHAMBER_FOG.MaxBasementY then
		return nil
	end

	EnsureSummoningMistZones(self)
	local dist = math.huge
	local outerDist = SUMMONING_CHAMBER_FOG.OuterSurfaceDistance
	local innerDist = SUMMONING_CHAMBER_FOG.InnerSurfaceDistance
	local foundZone = false
	for _, zone in self.summoningMistZones do
		local zonePart = zone.part
		if zonePart and zonePart.Parent then
			foundZone = true
			dist = math.min(dist, HorizontalDistanceToBoxSurface(zonePart, pos))
		end
	end

	if not foundZone then
		local anchor = self.summoningAnchor
		if not anchor or not anchor.Parent then
			local district = workspace:FindFirstChild("NeonContractDistrict")
			if district then
				local submitAnchor = district:FindFirstChild("SummoningSubmitAnchor")
				if submitAnchor and submitAnchor:IsA("BasePart") then
					anchor = submitAnchor
				else
					local summoning = district:FindFirstChild("summoning")
					local fogPart = if summoning then summoning:FindFirstChild("Fog") else nil
					if fogPart and fogPart:IsA("BasePart") then
						anchor = fogPart
					end
				end
			end
			self.summoningAnchor = anchor
		end
		if not anchor then
			return nil
		end

		local anchorPos = anchor.Position
		local dx = pos.X - anchorPos.X
		local dz = pos.Z - anchorPos.Z
		dist = math.sqrt(dx * dx + dz * dz)
		outerDist = SUMMONING_CHAMBER_FOG.OuterRadius
		innerDist = SUMMONING_CHAMBER_FOG.InnerRadius
	end

	if dist >= outerDist then
		return {
			fogStart = SUMMONING_CHAMBER_FOG.FarFogStart,
			fogEnd = SUMMONING_CHAMBER_FOG.FarFogEnd,
			fogColor = SUMMONING_CHAMBER_FOG.FogColor,
		}
	end

	local span = math.max(0.01, outerDist - innerDist)
	local t = math.clamp((outerDist - dist) / span, 0, 1)
	local w = t * t * (3 - 2 * t)

	local lookBackWeight = 0
	local camera = workspace.CurrentCamera
	if camera then
		local look = camera.CFrame.LookVector
		local flatLook = Vector3.new(look.X, 0, look.Z)
		if flatLook.Magnitude > 0.001 then
			local dot = flatLook.Unit:Dot(SUMMONING_CHAMBER_FOG.LookBackDirection)
			local dotSpan = math.max(0.01, SUMMONING_CHAMBER_FOG.LookBackDotFull - SUMMONING_CHAMBER_FOG.LookBackDotStart)
			local b = math.clamp((dot - SUMMONING_CHAMBER_FOG.LookBackDotStart) / dotSpan, 0, 1)
			lookBackWeight = b * b * (3 - 2 * b)
		end
	end

	local coreStart = SUMMONING_CHAMBER_FOG.FullFogStart + (SUMMONING_CHAMBER_FOG.LookBackFullFogStart - SUMMONING_CHAMBER_FOG.FullFogStart) * lookBackWeight
	local coreEnd = SUMMONING_CHAMBER_FOG.FullFogEnd + (SUMMONING_CHAMBER_FOG.LookBackFullFogEnd - SUMMONING_CHAMBER_FOG.FullFogEnd) * lookBackWeight
	local coreColor = SUMMONING_CHAMBER_FOG.FogColor:Lerp(SUMMONING_CHAMBER_FOG.LookBackFogColor, lookBackWeight)

	return {
		fogStart = SUMMONING_CHAMBER_FOG.FarFogStart + (coreStart - SUMMONING_CHAMBER_FOG.FarFogStart) * w,
		fogEnd = SUMMONING_CHAMBER_FOG.FarFogEnd + (coreEnd - SUMMONING_CHAMBER_FOG.FarFogEnd) * w,
		fogColor = SUMMONING_CHAMBER_FOG.FogColor:Lerp(coreColor, w),
	}
end

local function ApplyMistTransparency(emitter: ParticleEmitter, baseSeq: NumberSequence?, fadeFactor: number): ()
	if not baseSeq then
		return
	end
	local shifted: { NumberSequenceKeypoint } = {}
	for _, kp in baseSeq.Keypoints do
		local val = kp.Value + (1 - kp.Value) * fadeFactor
		table.insert(shifted, NumberSequenceKeypoint.new(kp.Time, math.clamp(val, 0, 1), kp.Envelope))
	end
	emitter.Transparency = NumberSequence.new(shifted)
end

local function UpdateSkullDistantMist(self: View): ()
	local char = Players.LocalPlayer and Players.LocalPlayer.Character
	local root = if char then char:FindFirstChild("HumanoidRootPart") else nil
	local rootPos: Vector3? = if root and root:IsA("BasePart") then root.Position else nil
	local cam = workspace.CurrentCamera
	local camPos: Vector3? = if cam then cam.CFrame.Position else nil

	local inBasement = rootPos ~= nil and rootPos.Y <= SUMMONING_CHAMBER_FOG.MaxBasementY
	EnsureSummoningMistZones(self)

	local fadeSpan = math.max(0.01, SUMMONING_CHAMBER_FOG.DistantMistFadeStart - SUMMONING_CHAMBER_FOG.DistantMistFadeEnd)
	for _, zone in self.summoningMistZones do
		local emitter = zone.emitter
		local emitterPart = zone.part
		if emitter and emitter.Parent and emitterPart and emitterPart.Parent then
			local zoneDist = math.huge
			if rootPos then
				zoneDist = math.min(zoneDist, DistanceToBoxSurface(emitterPart, rootPos))
			end
			if camPos then
				zoneDist = math.min(zoneDist, DistanceToBoxSurface(emitterPart, camPos))
			end

			local fadeFactor = 0
			if zoneDist < SUMMONING_CHAMBER_FOG.DistantMistFadeStart then
				local t = math.clamp((SUMMONING_CHAMBER_FOG.DistantMistFadeStart - zoneDist) / fadeSpan, 0, 1)
				fadeFactor = t * t * (3 - 2 * t)
			end

			local shouldShutdown = (not inBasement)
				or (fadeFactor >= SUMMONING_CHAMBER_FOG.DistantMistShutdownThreshold)
				or (zone.isShutdown and zoneDist < SUMMONING_CHAMBER_FOG.DistantMistReenableDistance)
			if shouldShutdown then
				if not zone.isShutdown then
					emitter.Enabled = false
					emitter:Clear()
					zone.isShutdown = true
					zone.lastFade = 1
				end
			else
				local needsReseed = zone.isShutdown or not zone.prewarmed
				if needsReseed or math.abs(fadeFactor - zone.lastFade) >= SUMMONING_CHAMBER_FOG.MistFadeWriteThreshold then
					zone.lastFade = fadeFactor
					ApplyMistTransparency(emitter, zone.baseTransparency, fadeFactor)
				end
				if needsReseed then
					emitter.Enabled = true
					emitter:Emit(zone.prewarmCount)
					zone.isShutdown = false
					zone.prewarmed = true
				end
			end
		end
	end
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

-- 第四层位于白人偶淡出终点之后。只用它遮挡远景，避免多层透明幕覆盖同一片屏幕。
local function ConfigureTunnelAtmosphere(self: View, tunnelName: string): ()
	local path = "NeonContractDistrict/UpperStreetCompletion/" .. tunnelName .. "/TunnelAtmosphere"
	local group = FindDescendantByPath(workspace, path)
	if not group then
		return
	end
	local mist = FindDescendantByPath(group, "TunnelMistEmitter/GroundMist")
	if not mist or not mist:IsA("ParticleEmitter") then
		return
	end
	local curtains: { BasePart } = {}
	local original: { number } = {}
	for i = 1, 4 do
		local part = group:FindFirstChild("TunnelShadowCurtain_" .. i)
		if not part or not part:IsA("BasePart") then
			return
		end
		curtains[i] = part
		original[i] = part.Transparency
	end

	-- 缩小粒子覆盖面积，降低发射率，同时加深单颗雾粒以保留入口雾感。
	local rate, size, transparency = mist.Rate, mist.Size, mist.Transparency
	local sizes, alphas = {}, {}
	for _, key in size.Keypoints do
		table.insert(sizes, NumberSequenceKeypoint.new(key.Time, key.Value * 0.75, key.Envelope * 0.75))
	end
	for _, key in transparency.Keypoints do
		table.insert(alphas, NumberSequenceKeypoint.new(key.Time, key.Value ^ 2, key.Envelope))
	end
	mist.Size = NumberSequence.new(sizes)
	mist.Transparency = NumberSequence.new(alphas)
	mist.Rate = math.min(rate, 6)
	for i, part in curtains do
		part.Transparency = if i == 4 then 0 else 1
	end

	table.insert(self.restoreTunnelAtmosphere, function()
		for i, part in curtains do
			if part.Parent then
				part.Transparency = original[i]
			end
		end
		if mist.Parent then
			mist.Rate, mist.Size, mist.Transparency = rate, size, transparency
		end
	end)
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
		summoningAnchor = nil :: BasePart?,
		summoningMistZones = {
			{
				partName = "SkullMistEmitter",
				emitterName = "SkullDistantFog",
				prewarmCount = SUMMONING_CHAMBER_FOG.DistantMistPrewarmCount,
				part = nil,
				emitter = nil,
				baseTransparency = nil,
				isShutdown = false,
				prewarmed = false,
				lastFade = -1,
			},
			{
				partName = "WideMistLeftEmitter",
				emitterName = "WideMistLeft",
				prewarmCount = SUMMONING_CHAMBER_FOG.WingMistPrewarmCount,
				part = nil,
				emitter = nil,
				baseTransparency = nil,
				isShutdown = false,
				prewarmed = false,
				lastFade = -1,
			},
			{
				partName = "WideMistRightEmitter",
				emitterName = "WideMistRight",
				prewarmCount = SUMMONING_CHAMBER_FOG.WingMistPrewarmCount,
				part = nil,
				emitter = nil,
				baseTransparency = nil,
				isShutdown = false,
				prewarmed = false,
				lastFade = -1,
			},
		},
		fogEmitterPart = nil,
		fogParticle = nil,
		baseFogTransparency = nil,
		gogglesFogActive = false,
		restoreTunnelAtmosphere = {},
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
	ConfigureTunnelAtmosphere(view, "EastTunnel")
	ConfigureTunnelAtmosphere(view, "WestTunnel")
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
	local remaining = if self.phase == "DawnBlocked" or self.phase == "WipeResetting" or self.phase == "Settling"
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

	-- 通关镜头独占本地灯光，继续推进内部昼夜时间，退出后下一帧接管。
	if workspace:FindFirstChild("FinaleLocal") then return end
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

	local activeOverlay = self.summonFogOverlay or SampleSummoningChamberFogOverlay(self)
	-- 过场独立灯光与距离雾覆盖，不受玩家所在楼层或夜视镜影响。
	local filmKind = workspace:GetAttribute("NightFilmKind")
	local start = workspace:GetAttribute("NightFilmStart")
	local filmActive = Players.LocalPlayer ~= nil and Players.LocalPlayer:GetAttribute("NightFilmActive") == true
	local filmTime = if filmActive and typeof(start) == "number" then workspace:GetServerTimeNow() - start else -1
	local reveal = filmKind == "Fog" and filmTime >= 1.5 and filmTime < 7.1
	local sealFilm = filmKind == "Seal" and filmTime >= 0 and filmTime < 10.0
	local eggFilm = filmKind == "Egg" and filmTime >= 0 and filmTime < 10.0
	local filmOverride = reveal or sealFilm or eggFilm
	if reveal then
		local u = math.clamp((filmTime - 2.2) / 3.8, 0, 1)
		activeOverlay = { fogStart = 2 + u * 3, fogEnd = 16 + u * 3, fogColor = Color3.fromRGB(16, 26, 40) }
		Lighting.Brightness = self.currentBrightness * 0.28
		Lighting.Ambient = Color3.fromRGB(22, 33, 51)
		Lighting.OutdoorAmbient = Color3.fromRGB(49, 67, 88)
	elseif sealFilm then
		local enterW = math.clamp(filmTime / 0.8, 0, 1)
		local exitW = math.clamp((10.0 - filmTime) / 0.6, 0, 1)
		local weight = math.min(enterW, exitW)
		local wipeWarm = if filmTime >= 6.15 and filmTime <= 8.6
			then math.sin(((filmTime - 6.15) / 2.45) * math.pi)
			else 0
		local targetBright = self.currentBrightness * (0.42 + 0.14 * wipeWarm)
		local targetAmb = Color3.fromRGB(28, 12, 18):Lerp(Color3.fromRGB(42, 20, 28), wipeWarm)
		local targetOut = Color3.fromRGB(38, 16, 24):Lerp(Color3.fromRGB(52, 26, 36), wipeWarm)
		Lighting.Brightness = self.currentBrightness + (targetBright - self.currentBrightness) * weight
		Lighting.Ambient = self.currentAmbient:Lerp(targetAmb, weight)
		Lighting.OutdoorAmbient = self.currentOutdoor:Lerp(targetOut, weight)
		activeOverlay = {
			fogStart = 12 + 6 * wipeWarm,
			fogEnd = 52 + 16 * wipeWarm,
			fogColor = Color3.fromRGB(42, 8, 14):Lerp(Color3.fromRGB(52, 14, 22), wipeWarm),
		}
	elseif eggFilm then
		local enterW = math.clamp(filmTime / 0.6, 0, 1)
		local exitW = math.clamp((10.0 - filmTime) / 0.6, 0, 1)
		local weight = math.min(enterW, exitW)
		Lighting.Brightness = self.currentBrightness + (self.currentBrightness * 0.50 - self.currentBrightness) * weight
		Lighting.Ambient = self.currentAmbient:Lerp(Color3.fromRGB(24, 14, 38), weight)
		Lighting.OutdoorAmbient = self.currentOutdoor:Lerp(Color3.fromRGB(34, 18, 52), weight)
		activeOverlay = {
			fogStart = 14,
			fogEnd = 58,
			fogColor = Color3.fromRGB(26, 10, 44),
		}
	end
	if activeOverlay then
		if not self.classicFogActive then
			self.classicFogActive = true
			self.currentFogStart = SUMMONING_CHAMBER_FOG.EdgeFogStart
			self.currentFogEnd = SUMMONING_CHAMBER_FOG.EdgeFogEnd
			self.currentFogColor = activeOverlay.fogColor
			if self.atmosphere and self.atmosphere.Parent == Lighting then
				self.atmosphere.Parent = nil
			end
		end
		local classicAlpha = if filmOverride then (if reveal then 1 else 1 - math.exp(-math.min(dt, 0.2) * 8.0)) else 1 - math.exp(-math.min(dt, 0.2) * 5.0)
		self.currentFogStart += (activeOverlay.fogStart - self.currentFogStart) * classicAlpha
		self.currentFogEnd += (activeOverlay.fogEnd - self.currentFogEnd) * classicAlpha
		self.currentFogColor = self.currentFogColor:Lerp(activeOverlay.fogColor, classicAlpha)
		Lighting.FogStart = self.currentFogStart
		Lighting.FogEnd = self.currentFogEnd
		Lighting.FogColor = self.currentFogColor
	else
		if self.classicFogActive then
			local fadeAlpha = 1 - math.exp(-math.min(dt, 0.2) * 4.5)
			self.currentFogStart += (SUMMONING_CHAMBER_FOG.EdgeFogStart - self.currentFogStart) * fadeAlpha
			self.currentFogEnd += (SUMMONING_CHAMBER_FOG.EdgeFogEnd - self.currentFogEnd) * fadeAlpha
			if self.currentFogEnd >= SUMMONING_CHAMBER_FOG.FadeOutEndThreshold then
				self.classicFogActive = false
				Lighting.FogStart = self.baseFogStart
				Lighting.FogEnd = self.baseFogEnd
				Lighting.FogColor = self.baseFogColor
				if self.atmosphere and self.atmosphere.Parent == nil then
					self.atmosphere.Parent = Lighting
				end
			else
				Lighting.FogStart = self.currentFogStart
				Lighting.FogEnd = self.currentFogEnd
				Lighting.FogColor = self.currentFogColor
			end
		end
		if not self.classicFogActive and self.atmosphere then
			self.atmosphere.Density = self.currentDensity
			self.atmosphere.Haze = self.currentHaze
			self.atmosphere.Color = self.currentAtmoColor
			self.atmosphere.Decay = self.currentAtmoDecay
			self.atmosphere.Offset = self.currentAtmoOffset
		end
	end

	ApplyOutdoorLights(self, self.currentClock)
	UpdateSkullDistantMist(self)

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
	for _, restore in self.restoreTunnelAtmosphere do
		restore()
	end
	table.clear(self.restoreTunnelAtmosphere)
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
	for _, zone in self.summoningMistZones do
		if zone.emitter and zone.emitter.Parent then
			zone.emitter.Enabled = true
			if zone.baseTransparency then
				zone.emitter.Transparency = zone.baseTransparency
			end
		end
	end
end

return DayNightLightingView
