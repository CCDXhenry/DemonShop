-- 怪物 B 暗影深渊裂隙立体特效控制器：驱动三段式裂隙/触须/锁链生长、双视角避让及破阵坍缩撕裂爆发
--!strict
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local Shared = ReplicatedStorage.Scripts.Shared
local Config = require(Shared.GameConfig)
local ModelTemplates = require(Shared.ModelTemplates)

local AbyssalRiftVfx = {}
AbyssalRiftVfx.__index = AbyssalRiftVfx

type MeshEntry = {
	part: MeshPart,
	baseSize: Vector3,
	localCf: CFrame,
	baseAngleRad: number,
	cosBase: number,
	sinBase: number,
	baseRadius: number,
	baseColor: Color3,
	baseTrans: number,
	lastSize: Vector3,
	lastTrans: number,
	lastColor: Color3,
	seed: number,
}

export type Controller = typeof(setmetatable({} :: {
	model: Model,
	rootCf: CFrame,
	worldScale: number,
	riftCore: MeshEntry?,
	riftRim: MeshEntry?,
	shockwaveRing: MeshEntry?,
	tentacles: { MeshEntry },
	chains: { MeshEntry },
	moveParts: { BasePart },
	moveCFrames: { CFrame },
	emitterPart: BasePart?,
	viscousMist: ParticleEmitter?,
	collapseVortex: ParticleEmitter?,
	riftBurstWave: ParticleEmitter?,
	abyssDebris: ParticleEmitter?,
	abyssLight: PointLight?,
	timeAccum: number,
	mistRateAccum: number,
	destroyed: boolean,
}, AbyssalRiftVfx))

local CORE_LOW_COLOR = Color3.fromRGB(5, 3, 7)
local RIM_BASE_COLOR = Color3.fromRGB(92, 5, 12)
local RIM_HIGH_COLOR = Color3.fromRGB(155, 10, 20)
local RIM_COLLAPSE_COLOR = Color3.fromRGB(205, 22, 32)

local function SetPartSizeIfChanged(entry: MeshEntry, targetSize: Vector3): ()
	if (targetSize - entry.lastSize).Magnitude > 0.015 then
		entry.lastSize = targetSize
		entry.part.Size = targetSize
	end
end

local function SetPartTransIfChanged(entry: MeshEntry, targetTrans: number): ()
	if math.abs(targetTrans - entry.lastTrans) > 0.005 then
		entry.lastTrans = targetTrans
		entry.part.Transparency = targetTrans
	end
end

local function SetPartColorIfChanged(entry: MeshEntry, targetColor: Color3): ()
	local lc = entry.lastColor
	if math.abs(targetColor.R - lc.R) + math.abs(targetColor.G - lc.G) + math.abs(targetColor.B - lc.B) > 0.008 then
		entry.lastColor = targetColor
		entry.part.Color = targetColor
	end
end

local function QueuePartMove(parts: { BasePart }, cframes: { CFrame }, part: BasePart, cf: CFrame): ()
	local n = #parts + 1
	parts[n] = part
	cframes[n] = cf
end

local function CaptureMeshEntry(inst: Instance?, seed: number): MeshEntry?
	if not inst or not inst:IsA("MeshPart") then
		return nil
	end
	local attrSize = inst:GetAttribute("BaseSize")
	local attrCf = inst:GetAttribute("LocalCFrame")
	local attrAng = inst:GetAttribute("BaseAngleRad")
	local attrRad = inst:GetAttribute("BaseRadius")
	local baseAngleRad = if typeof(attrAng) == "number" then attrAng else 0
	return {
		part = inst,
		baseSize = if typeof(attrSize) == "Vector3" then attrSize else inst.Size,
		localCf = if typeof(attrCf) == "CFrame" then attrCf else CFrame.identity,
		baseAngleRad = baseAngleRad,
		cosBase = math.cos(baseAngleRad),
		sinBase = math.sin(baseAngleRad),
		baseRadius = if typeof(attrRad) == "number" then attrRad else 3.8,
		baseColor = inst.Color,
		baseTrans = inst.Transparency,
		lastSize = inst.Size,
		lastTrans = inst.Transparency,
		lastColor = inst.Color,
		seed = seed,
	}
end

local function SetParticlesEnabled(self: Controller, mistRate: number, locked: boolean): ()
	local mist = self.viscousMist
	if mist and mist.Parent then
		-- 锁定俯拍模式下大幅降低黑雾上升遮挡，改由外围低贴地氛围衬托
		mist.Rate = if locked then mistRate * 0.30 else mistRate
	end
end

function AbyssalRiftVfx.new(surface: BasePart): Controller?
	local template = ModelTemplates.FindEffect("MonsterB_AbyssalRift")
	if not template then
		return nil
	end
	local clone = template:Clone()
	clone.Name = "MonsterB_AbyssalRift_Active"
	clone.Archivable = false

	local span = math.min(surface.Size.X, surface.Size.Y)
	local baseSpanAttr = clone:GetAttribute("BaseSpan")
	local baseSpan = if typeof(baseSpanAttr) == "number" and baseSpanAttr > 0 then baseSpanAttr else 15.0
	local worldScale = math.clamp(span / baseSpan, 0.45, 3.0)

	local topPos = surface.CFrame.Position + Vector3.yAxis * (surface.Size.Z * 0.5 - Config.Horror.WallRitual.GroundSurfaceOffset + 0.01)
	local rootCf = CFrame.new(topPos)

	for _, desc in clone:GetDescendants() do
		if desc:IsA("BasePart") then
			desc.Anchored = true
			desc.CanCollide = false
			desc.CanTouch = false
			desc.CanQuery = false
			desc.CastShadow = false
			desc.Massless = true
		end
	end

	local tentacles: { MeshEntry } = {}
	local tentFolder = clone:FindFirstChild("Tentacles")
	if tentFolder then
		for idx, child in tentFolder:GetChildren() do
			local entry = CaptureMeshEntry(child, idx * 1.73)
			if entry then
				SetPartTransIfChanged(entry, 1)
				table.insert(tentacles, entry)
			end
		end
	end

	local chains: { MeshEntry } = {}
	local chainFolder = clone:FindFirstChild("Chains")
	if chainFolder then
		for idx, child in chainFolder:GetChildren() do
			local entry = CaptureMeshEntry(child, idx * 2.41 + 0.9)
			if entry then
				SetPartTransIfChanged(entry, 1)
				table.insert(chains, entry)
			end
		end
	end

	local riftCore = CaptureMeshEntry(clone:FindFirstChild("RiftCore"), 0.1)
	local riftRim = CaptureMeshEntry(clone:FindFirstChild("RiftRim"), 0.2)
	local shockwaveRing = CaptureMeshEntry(clone:FindFirstChild("ShockwaveRing"), 0.3)

	if riftCore then
		SetPartSizeIfChanged(riftCore, riftCore.baseSize * Vector3.new(0.15 * worldScale, worldScale, 0.15 * worldScale))
		riftCore.part.CFrame = rootCf * CFrame.new(0, riftCore.lastSize.Y * 0.35, 0)
	end
	if riftRim then
		SetPartSizeIfChanged(riftRim, riftRim.baseSize * Vector3.new(0.16 * worldScale, worldScale, 0.16 * worldScale))
		riftRim.part.CFrame = rootCf * CFrame.new(0, riftRim.lastSize.Y * 0.45 + 0.02, 0)
	end
	if shockwaveRing then
		SetPartTransIfChanged(shockwaveRing, 1)
		shockwaveRing.part.CFrame = rootCf
	end

	local emitterPartInst = clone:FindFirstChild("VfxEmitterPart")
	local emitterPart = if emitterPartInst and emitterPartInst:IsA("BasePart") then emitterPartInst else nil
	local viscousMist: ParticleEmitter? = nil
	local collapseVortex: ParticleEmitter? = nil
	local riftBurstWave: ParticleEmitter? = nil
	local abyssDebris: ParticleEmitter? = nil
	local abyssLight: PointLight? = nil

	if emitterPart then
		emitterPart.Size = Vector3.new(6.8 * worldScale, 0.3, 6.8 * worldScale)
		emitterPart.CFrame = rootCf * CFrame.new(0, 0.22 * worldScale, 0)
		local vm = emitterPart:FindFirstChild("ViscousMist")
		viscousMist = if vm and vm:IsA("ParticleEmitter") then vm else nil
		local cv = emitterPart:FindFirstChild("CollapseVortex")
		collapseVortex = if cv and cv:IsA("ParticleEmitter") then cv else nil
		local rw = emitterPart:FindFirstChild("RiftBurstWave")
		riftBurstWave = if rw and rw:IsA("ParticleEmitter") then rw else nil
		local ad = emitterPart:FindFirstChild("AbyssDebris")
		abyssDebris = if ad and ad:IsA("ParticleEmitter") then ad else nil
		local al = emitterPart:FindFirstChild("AbyssLight")
		abyssLight = if al and al:IsA("PointLight") then al else nil
	end

	clone:PivotTo(rootCf)
	clone.Parent = workspace

	return setmetatable({
		model = clone,
		rootCf = rootCf,
		worldScale = worldScale,
		riftCore = riftCore,
		riftRim = riftRim,
		shockwaveRing = shockwaveRing,
		tentacles = tentacles,
		chains = chains,
		moveParts = {},
		moveCFrames = {},
		emitterPart = emitterPart,
		viscousMist = viscousMist,
		collapseVortex = collapseVortex,
		riftBurstWave = riftBurstWave,
		abyssDebris = abyssDebris,
		abyssLight = abyssLight,
		timeAccum = 0,
		mistRateAccum = 0,
		destroyed = false,
	}, AbyssalRiftVfx)
end

function AbyssalRiftVfx.UpdateActive(
	self: Controller,
	dt: number,
	progress: number,
	heartbeat: number,
	locked: boolean,
	brushAvoid: number,
	vocalPulse: number?
): ()
	if self.destroyed or not self.model.Parent then
		return
	end
	self.timeAccum += dt
	local p = math.clamp(progress, 0, 1)
	local vPulse = if vocalPulse then math.clamp(vocalPulse, 0, 1) else 0
	local summonCfg = Config.Horror.WallRitual.MonsterBSummon
	local t2 = summonCfg.Stage2Threshold or 0.45
	local t3 = summonCfg.Stage3Threshold or 0.80
	local ws = self.worldScale

	-- 三段式裂隙张开幅度：0-45% (0.15->0.58)，45-80% (0.58->0.88)，80-100% (0.88->1.06)
	local coreSpan: number
	if p < t2 then
		local u = p / math.max(0.01, t2)
		coreSpan = 0.15 + 0.43 * (u ^ 0.85)
	elseif p < t3 then
		local u = (p - t2) / math.max(0.01, t3 - t2)
		coreSpan = 0.58 + 0.30 * u
	else
		local u = (p - t3) / math.max(0.01, 1 - t3)
		coreSpan = 0.88 + 0.18 * u + 0.04 * heartbeat
	end

	local moveParts = self.moveParts
	local moveCFrames = self.moveCFrames
	table.clear(moveParts)
	table.clear(moveCFrames)

	-- 锁定俯拍时保持完整裂隙尺寸与常态质感，画笔靠近时平滑淡化避免遮挡纹路
	local avoid = math.clamp(brushAvoid, 0, 1)
	local coreTrans = if locked then (0.22 + (0.90 - 0.22) * avoid) else 0.02
	if self.riftCore then
		local rc = self.riftCore
		local targetSize = rc.baseSize * Vector3.new(coreSpan * ws, ws * (0.7 + 0.35 * p), coreSpan * ws)
		SetPartSizeIfChanged(rc, targetSize)
		QueuePartMove(moveParts, moveCFrames, rc.part, self.rootCf * CFrame.new(0, targetSize.Y * 0.40, 0))
		SetPartColorIfChanged(rc, CORE_LOW_COLOR)
		SetPartTransIfChanged(rc, coreTrans)
	end

	if self.riftRim then
		local rr = self.riftRim
		local rimSpan = coreSpan * (1.02 + 0.03 * heartbeat)
		local targetSize = rr.baseSize * Vector3.new(rimSpan * ws, ws * (0.8 + 0.4 * p), rimSpan * ws)
		SetPartSizeIfChanged(rr, targetSize)
		QueuePartMove(moveParts, moveCFrames, rr.part, self.rootCf * CFrame.new(0, targetSize.Y * 0.50 + 0.03, 0))
		local baseRimTrans: number
		if p >= t3 then
			SetPartColorIfChanged(rr, RIM_BASE_COLOR:Lerp(RIM_HIGH_COLOR, math.min(1, 0.45 + 0.55 * heartbeat + 0.25 * vPulse)))
			baseRimTrans = math.clamp(0.08 + 0.18 * (1 - heartbeat) - 0.06 * vPulse, 0.04, 0.65)
		else
			SetPartColorIfChanged(rr, RIM_BASE_COLOR:Lerp(RIM_HIGH_COLOR, math.min(1, p * 0.45 + 0.32 * vPulse)))
			baseRimTrans = math.clamp(0.32 - 0.16 * p - 0.08 * vPulse, 0.06, 0.70)
		end
		local rimTrans = if locked then (baseRimTrans + (0.92 - baseRimTrans) * avoid) else baseRimTrans
		SetPartTransIfChanged(rr, math.clamp(rimTrans, 0.04, 0.94))
	end

	-- 阶段二/三：触须与暗影锁链从裂隙边缘探出并随进度增幅抽搐
	local tentGrowth = if p <= t2 then 0 else math.clamp((p - t2) / math.max(0.01, 1 - t2), 0, 1)
	local dangerFactor = if p >= t3 then math.clamp((p - t3) / math.max(0.01, 1 - t3), 0, 1) else 0
	for _, entry in self.tentacles do
		if tentGrowth <= 0.01 then
			SetPartTransIfChanged(entry, 1)
		else
			local swayFreq = 2.4 + dangerFactor * 5.2
			local swayAmp = math.rad(6 + dangerFactor * 9)
			local twitchAmp = math.rad(7.5 * vPulse * (if locked then 0.5 else 1.0))
			local twitch = if vPulse > 0.01 then math.sin(self.timeAccum * 28 + entry.seed) * twitchAmp else 0
			local sway = math.sin(self.timeAccum * swayFreq + entry.seed) * swayAmp + twitch
			local rollSway = math.cos(self.timeAccum * (swayFreq * 0.8) + entry.seed) * swayAmp * 0.6 + twitch * 0.6
			-- 锁定视角向外俯压，防止立起挡住俯拍画符线
			local lockLeanDeg = if locked then 34 else 12
			local scaleXZ = (0.35 + 0.65 * tentGrowth) * ws
			local scaleY = (0.18 + 0.85 * (tentGrowth ^ 0.8)) * (if locked then 0.72 else 1.0) * ws
			local targetSize = entry.baseSize * Vector3.new(scaleXZ, scaleY, scaleXZ)
			SetPartSizeIfChanged(entry, targetSize)

			local rad = entry.baseRadius * (0.65 + 0.35 * coreSpan) * ws + (if locked then 0.85 * ws else 0)
			local ang = entry.baseAngleRad + sway * 0.25
			local cosA = math.cos(ang)
			local sinA = math.sin(ang)
			local basePos = Vector3.new(cosA * rad, -0.15 * (1 - tentGrowth) * ws, sinA * rad)
			local lookOut = CFrame.lookAt(basePos, basePos + Vector3.new(cosA, 0, sinA))
			local localCf = lookOut
				* CFrame.Angles(math.rad(-lockLeanDeg) + sway, 0, rollSway)
				* CFrame.new(0, targetSize.Y * 0.44, 0)
			QueuePartMove(moveParts, moveCFrames, entry.part, self.rootCf * localCf)
			local targetTrans = 0.08 + (1 - tentGrowth) * 0.45 + (if locked then 0.32 + 0.38 * brushAvoid else 0)
			SetPartTransIfChanged(entry, math.clamp(targetTrans, 0.05, 0.94))
		end
	end

	for _, entry in self.chains do
		if tentGrowth <= 0.05 then
			SetPartTransIfChanged(entry, 1)
		else
			local jitter = dangerFactor * 0.06 * math.sin(self.timeAccum * 34 + entry.seed)
			local rad = entry.baseRadius * (0.72 + 0.28 * coreSpan) * ws
			local basePos = Vector3.new(entry.cosBase * rad, (-0.35 * (1 - tentGrowth) + jitter) * ws, entry.sinBase * rad)
			local lookIn = CFrame.lookAt(basePos, Vector3.new(0, basePos.Y, 0))
			local chainScale = (0.40 + 0.60 * tentGrowth) * ws
			local targetSize = entry.baseSize * Vector3.new(chainScale, chainScale * (if locked then 0.68 else 1.0), chainScale)
			SetPartSizeIfChanged(entry, targetSize)
			QueuePartMove(moveParts, moveCFrames, entry.part, self.rootCf * (lookIn * CFrame.new(0, targetSize.Y * 0.38, -targetSize.Z * 0.38)))
			local targetTrans = 0.14 + (1 - tentGrowth) * 0.45 + (if locked then 0.38 + 0.32 * brushAvoid else 0)
			SetPartTransIfChanged(entry, math.clamp(targetTrans, 0.08, 0.94))
		end
	end

	if #moveParts > 0 then
		workspace:BulkMoveTo(moveParts, moveCFrames, Enum.BulkMoveMode.FireCFrameChanged)
	end

	if self.shockwaveRing then
		SetPartTransIfChanged(self.shockwaveRing, 1)
	end

	local mistRate = 3 + p * 7 + dangerFactor * 4
	SetParticlesEnabled(self, mistRate, locked)

	if self.abyssLight then
		self.abyssLight.Color = RIM_BASE_COLOR:Lerp(RIM_HIGH_COLOR, p)
		self.abyssLight.Brightness = (0.45 + p * 1.35 + dangerFactor * heartbeat * 0.9)
		self.abyssLight.Range = (10 + p * 8) * math.max(1, ws * 0.85)
	end
end

function AbyssalRiftVfx.TriggerCollapse(self: Controller): ()
	if self.destroyed then
		return
	end
	SetParticlesEnabled(self, 0, false)
	if self.collapseVortex then
		self.collapseVortex:Emit(6)
	end
end

function AbyssalRiftVfx.TriggerBurst(self: Controller): ()
	if self.destroyed then
		return
	end
	if self.riftBurstWave then
		self.riftBurstWave:Emit(4)
	end
	if self.abyssDebris then
		self.abyssDebris:Emit(36)
	end
	if self.viscousMist then
		self.viscousMist:Emit(10)
	end
end

function AbyssalRiftVfx.UpdateSummoned(
	self: Controller,
	dt: number,
	elapsed: number,
	collapseSec: number,
	burstSec: number,
	totalSec: number
): ()
	if self.destroyed or not self.model.Parent then
		return
	end
	self.timeAccum += dt
	local ws = self.worldScale
	local burstEnd = collapseSec + burstSec

	local moveParts = self.moveParts
	local moveCFrames = self.moveCFrames
	table.clear(moveParts)
	table.clear(moveCFrames)

	if elapsed < collapseSec then
		-- 0.00s~0.25s 吸光坍缩：裂隙与触须向中心紧缩聚拢，边缘极暗红高亮
		local u = math.clamp(elapsed / math.max(0.01, collapseSec), 0, 1)
		local ease = u * u
		local shrink = 1.04 - 0.58 * ease
		if self.riftCore then
			local rc = self.riftCore
			local targetSize = rc.baseSize * Vector3.new(shrink * ws, ws, shrink * ws)
			SetPartSizeIfChanged(rc, targetSize)
			QueuePartMove(moveParts, moveCFrames, rc.part, self.rootCf * CFrame.new(0, targetSize.Y * 0.40, 0))
			SetPartTransIfChanged(rc, 0)
		end
		if self.riftRim then
			local rr = self.riftRim
			local targetSize = rr.baseSize * Vector3.new(shrink * 1.02 * ws, ws * (1 + 0.6 * ease), shrink * 1.02 * ws)
			SetPartSizeIfChanged(rr, targetSize)
			QueuePartMove(moveParts, moveCFrames, rr.part, self.rootCf * CFrame.new(0, targetSize.Y * 0.50 + 0.04, 0))
			SetPartColorIfChanged(rr, RIM_HIGH_COLOR:Lerp(RIM_COLLAPSE_COLOR, ease))
			SetPartTransIfChanged(rr, 0.05)
		end
		for _, entry in self.tentacles do
			local rad = entry.baseRadius * (1 - 0.35 * ease) * ws
			local pos = Vector3.new(entry.cosBase * rad, 0, entry.sinBase * rad)
			local lookOut = CFrame.lookAt(pos, pos + Vector3.new(entry.cosBase, 0, entry.sinBase))
			local targetSize = entry.baseSize * Vector3.new(ws, ws * 1.05, ws)
			SetPartSizeIfChanged(entry, targetSize)
			QueuePartMove(moveParts, moveCFrames, entry.part, self.rootCf * (lookOut * CFrame.Angles(math.rad(-4), 0, 0) * CFrame.new(0, targetSize.Y * 0.44, 0)))
			SetPartTransIfChanged(entry, 0.08)
		end
		for _, entry in self.chains do
			local rad = entry.baseRadius * (1 - 0.25 * ease) * ws
			local pos = Vector3.new(entry.cosBase * rad, 0, entry.sinBase * rad)
			local lookIn = CFrame.lookAt(pos, Vector3.new(0, pos.Y, 0))
			local targetSize = entry.baseSize * ws
			SetPartSizeIfChanged(entry, targetSize)
			QueuePartMove(moveParts, moveCFrames, entry.part, self.rootCf * (lookIn * CFrame.new(0, targetSize.Y * 0.40, -targetSize.Z * 0.38)))
			SetPartTransIfChanged(entry, 0.10)
		end
		if #moveParts > 0 then
			workspace:BulkMoveTo(moveParts, moveCFrames, Enum.BulkMoveMode.FireCFrameChanged)
		end
		if self.abyssLight then
			self.abyssLight.Color = RIM_COLLAPSE_COLOR
			self.abyssLight.Brightness = 2.8 + 2.2 * ease
			self.abyssLight.Range = 18 * ws
		end
	elseif elapsed < burstEnd then
		-- 0.25s~0.70s 裂隙撕裂爆发：冲击波横扫、触须与锁链崩断向外甩飞
		local u = math.clamp((elapsed - collapseSec) / math.max(0.01, burstSec), 0, 1)
		local pop = 1 - (1 - u) ^ 3

		if self.riftCore then
			local rc = self.riftCore
			local s = 0.55 + 0.72 * pop
			local targetSize = rc.baseSize * Vector3.new(s * ws, ws * 1.15, s * ws)
			SetPartSizeIfChanged(rc, targetSize)
			QueuePartMove(moveParts, moveCFrames, rc.part, self.rootCf * CFrame.new(0, targetSize.Y * 0.40, 0))
			SetPartTransIfChanged(rc, 0.05 + 0.15 * u)
		end
		if self.riftRim then
			local rr = self.riftRim
			local s = 0.58 + 0.78 * pop
			local targetSize = rr.baseSize * Vector3.new(s * ws, ws * (1.4 - 0.5 * u), s * ws)
			SetPartSizeIfChanged(rr, targetSize)
			QueuePartMove(moveParts, moveCFrames, rr.part, self.rootCf * CFrame.new(0, targetSize.Y * 0.50 + 0.04, 0))
			SetPartColorIfChanged(rr, RIM_COLLAPSE_COLOR:Lerp(RIM_BASE_COLOR, u))
			SetPartTransIfChanged(rr, 0.05 + 0.35 * u)
		end
		if self.shockwaveRing then
			local sr = self.shockwaveRing
			local ringScale = (0.45 + 1.85 * pop) * ws
			local targetSize = sr.baseSize * Vector3.new(ringScale, (1.35 - 0.8 * u) * ws, ringScale)
			SetPartSizeIfChanged(sr, targetSize)
			QueuePartMove(moveParts, moveCFrames, sr.part, self.rootCf * CFrame.Angles(0, u * 0.9, 0) * CFrame.new(0, targetSize.Y * 0.45, 0))
			SetPartColorIfChanged(sr, RIM_HIGH_COLOR:Lerp(CORE_LOW_COLOR, u * 0.65))
			SetPartTransIfChanged(sr, math.clamp(0.08 + 0.92 * (u ^ 1.3), 0, 1))
		end
		for _, entry in self.tentacles do
			local fling = pop * 3.8 * ws
			local rad = (entry.baseRadius * 0.85 + fling) * ws
			local pos = Vector3.new(entry.cosBase * rad, pop * 1.2 * ws, entry.sinBase * rad)
			local lookOut = CFrame.lookAt(pos, pos + Vector3.new(entry.cosBase, 0, entry.sinBase))
			local targetSize = entry.baseSize * Vector3.new((1 - 0.3 * u) * ws, (1 - 0.2 * u) * ws, (1 - 0.3 * u) * ws)
			SetPartSizeIfChanged(entry, targetSize)
			QueuePartMove(moveParts, moveCFrames, entry.part, self.rootCf * (lookOut * CFrame.Angles(math.rad(-10 - 65 * pop), 0, 0) * CFrame.new(0, targetSize.Y * 0.42, 0)))
			SetPartTransIfChanged(entry, math.clamp(0.12 + 0.88 * (u ^ 1.4), 0, 1))
		end
		for _, entry in self.chains do
			local fling = pop * 4.5 * ws
			local rad = (entry.baseRadius + fling) * ws
			local pos = Vector3.new(entry.cosBase * rad, pop * 1.8 * ws, entry.sinBase * rad)
			local lookIn = CFrame.lookAt(pos, Vector3.new(0, pos.Y, 0))
			local targetSize = entry.baseSize * (1 - 0.35 * u) * ws
			SetPartSizeIfChanged(entry, targetSize)
			QueuePartMove(moveParts, moveCFrames, entry.part, self.rootCf * (lookIn * CFrame.Angles(math.rad(48 * pop), 0, math.rad(25 * pop)) * CFrame.new(0, targetSize.Y * 0.35, 0)))
			SetPartTransIfChanged(entry, math.clamp(0.15 + 0.85 * (u ^ 1.2), 0, 1))
		end
		if #moveParts > 0 then
			workspace:BulkMoveTo(moveParts, moveCFrames, Enum.BulkMoveMode.FireCFrameChanged)
		end
		if self.abyssLight then
			self.abyssLight.Color = RIM_HIGH_COLOR
			self.abyssLight.Brightness = 5.5 * (1 - 0.55 * u)
			self.abyssLight.Range = 22 * ws
		end
	else
		-- 0.70s~2.15s 残骸平缓消散褪去
		local remDur = math.max(0.1, totalSec - burstEnd)
		local u = math.clamp((elapsed - burstEnd) / remDur, 0, 1)
		local fade = u * u
		if self.riftCore then
			SetPartTransIfChanged(self.riftCore, math.clamp(0.20 + 0.80 * fade, 0, 1))
		end
		if self.riftRim then
			SetPartTransIfChanged(self.riftRim, math.clamp(0.40 + 0.60 * fade, 0, 1))
		end
		if self.shockwaveRing then
			SetPartTransIfChanged(self.shockwaveRing, 1)
		end
		for _, entry in self.tentacles do
			SetPartTransIfChanged(entry, 1)
		end
		for _, entry in self.chains do
			SetPartTransIfChanged(entry, 1)
		end
		if self.abyssLight then
			self.abyssLight.Brightness = 2.4 * (1 - u)
		end
	end
end

function AbyssalRiftVfx.UpdateCleared(self: Controller, elapsed: number, totalSec: number): ()
	if self.destroyed or not self.model.Parent then
		return
	end
	SetParticlesEnabled(self, 0, false)
	local u = math.clamp(elapsed / math.max(0.05, totalSec), 0, 1)
	if self.riftCore then
		SetPartTransIfChanged(self.riftCore, math.clamp(0.15 + 0.85 * u, 0, 1))
	end
	if self.riftRim then
		SetPartTransIfChanged(self.riftRim, math.clamp(0.30 + 0.70 * u, 0, 1))
	end
	for _, entry in self.tentacles do
		SetPartTransIfChanged(entry, math.clamp(entry.lastTrans + u * 0.85, 0, 1))
	end
	for _, entry in self.chains do
		SetPartTransIfChanged(entry, math.clamp(entry.lastTrans + u * 0.85, 0, 1))
	end
	if self.abyssLight then
		self.abyssLight.Brightness = 0
	end
end

function AbyssalRiftVfx.Destroy(self: Controller): ()
	if self.destroyed then
		return
	end
	self.destroyed = true
	if self.model.Parent then
		self.model:Destroy()
	end
end

return AbyssalRiftVfx
