-- 统一符文印记视图：图腾笔刷圆点与魔法粒子池、完成 chest 爆发特效及非曲面兜底渲染
--!strict
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local Config = require(ReplicatedStorage.Scripts.Shared.GameConfig)
local Types = require(ReplicatedStorage.Scripts.Shared.GameTypes)
local Surface = require(ReplicatedStorage.Scripts.Shared.PaintSurface)
local Curve = require(ReplicatedStorage.Scripts.Shared.CurvedSurface)
local RuneRules = require(ReplicatedStorage.Scripts.Shared.RuneStampRules)
local MaskData = require(ReplicatedStorage.Scripts.Shared.RuneTotemMaskData)
local TotemConfig = require(ReplicatedStorage.Scripts.Shared.RuneTotemConfig)
local ModelTemplates = require(ReplicatedStorage.Scripts.Shared.ModelTemplates)
local CurvedView = require(script.Parent.CurvedPaintView)
local UIManager = require(script.Parent.UIManager)

local View = {}
View.__index = View

type DotTip = { rx: number, ry: number }
type DotSent = { x: number, y: number }
type FlatTip = { part: string, face: number, point: Vector2, carry: number }
type PulseSlot = {
	attachment: Attachment,
	spark: ParticleEmitter?,
	mote: ParticleEmitter?,
	part: BasePart?,
	localPos: Vector3,
	bornAt: number,
	active: boolean,
}
type WorldTrail = {
	att0: Attachment,
	att1: Attachment,
	trail: Trail,
	lastPos: Vector3?,
	lastTime: number,
}
type BurstSlot = {
	attachment: Attachment,
	gui: BillboardGui,
	ring: Frame,
	core: Frame,
	stroke: UIStroke,
	emitter: ParticleEmitter?,
	part: BasePart?,
	localPos: Vector3,
	bornAt: number,
	active: boolean,
}
type AssistBeacon = {
	highlight: Highlight,
	attachment: Attachment,
	gui: BillboardGui,
	outerRing: Frame,
	outerStroke: UIStroke,
	innerRing: Frame,
	innerStroke: UIStroke,
	coreDot: Frame,
	sparks: ParticleEmitter?,
	part: BasePart?,
	localPos: Vector3,
	color: Color3,
	startedAt: number,
	active: boolean,
}

local PulsePoolSize = 14
local PulseDuration = 0.28
local PulseCooldown = 0.028
local BurstPoolSize = 3
local WorldTrailFadeSeconds = 0.14
local WorldTrailMaxJump = 0.85
local AssistBeaconPulseHz = 1.5
local AssistBeaconLift = Vector3.new(0, 0.06, 0)

local function TryCreateSparkEmitters(attachment: Attachment): (ParticleEmitter?, ParticleEmitter?)
	local spark: ParticleEmitter? = nil
	local mote: ParticleEmitter? = nil
	local okSpark, emitter = pcall(function(): ParticleEmitter
		local p = Instance.new("ParticleEmitter")
		p.Name = "RuneBrushSpark"
		p.Enabled = false
		p.Rate = 0
		p.Lifetime = NumberRange.new(0.20, 0.38)
		p.Speed = NumberRange.new(1.8, 4.2)
		p.SpreadAngle = Vector2.new(85, 85)
		p.Acceleration = Vector3.new(0, 2.6, 0)
		p.Drag = 3.5
		p.RotSpeed = NumberRange.new(-180, 180)
		p.LightEmission = 1
		p.Color = ColorSequence.new(Color3.fromRGB(255, 246, 232), Config.Paint.Rune.GlowColor)
		p.Size = NumberSequence.new({
			NumberSequenceKeypoint.new(0, 0.18),
			NumberSequenceKeypoint.new(0.45, 0.11),
			NumberSequenceKeypoint.new(1, 0),
		})
		p.Transparency = NumberSequence.new({
			NumberSequenceKeypoint.new(0, 0.05),
			NumberSequenceKeypoint.new(1, 1),
		})
		p.Parent = attachment
		return p
	end)
	if okSpark then
		spark = emitter
	end
	local okMote, moteEmitter = pcall(function(): ParticleEmitter
		local p = Instance.new("ParticleEmitter")
		p.Name = "RuneBrushMote"
		p.Enabled = false
		p.Rate = 0
		p.Lifetime = NumberRange.new(0.32, 0.54)
		p.Speed = NumberRange.new(0.55, 1.35)
		p.SpreadAngle = Vector2.new(60, 60)
		p.Acceleration = Vector3.new(0, 1.8, 0)
		p.Drag = 2.5
		p.LightEmission = 0.9
		p.Color = ColorSequence.new(Config.Paint.Rune.GlowColor, Color3.fromRGB(255, 224, 255))
		p.Size = NumberSequence.new({
			NumberSequenceKeypoint.new(0, 0.09),
			NumberSequenceKeypoint.new(0.5, 0.14),
			NumberSequenceKeypoint.new(1, 0),
		})
		p.Transparency = NumberSequence.new({
			NumberSequenceKeypoint.new(0, 0.2),
			NumberSequenceKeypoint.new(1, 1),
		})
		p.Parent = attachment
		return p
	end)
	if okMote then
		mote = moteEmitter
	end
	return spark, mote
end

export type View = typeof(setmetatable({} :: {
	faces: UIManager.PaintFaceManager,
	cells: UIManager.PaintCellManager,
	models: { [string]: Model },
	segments: { [string]: { [string]: Types.VisualSegment } },
	tips: { [string]: FlatTip },
	dirty: { [string]: { [string]: Types.VisualSegment } },
	counts: { [string]: number },
	glyphs: { [string]: number },
	budgetReached: boolean,
	curved: CurvedView.View?,
	totemIds: { [string]: string },
	lastDotTips: { [string]: DotTip },
	lastDotSent: { [string]: DotSent },
	pulsePool: { PulseSlot }?,
	pulseCursor: number,
	lastPulse: number,
	burstPool: { BurstSlot }?,
	burstCursor: number,
	worldTrail: WorldTrail?,
	assistBeacon: AssistBeacon?,
}, View))

function View.new(faces: UIManager.PaintFaceManager?, cells: UIManager.PaintCellManager?): View
	return setmetatable({
		faces = faces or UIManager.GetPaintFaceGuiManager(),
		cells = cells or UIManager.GetPaintCellFrameManager(),
		models = {},
		segments = {},
		tips = {},
		dirty = {},
		counts = {},
		glyphs = {},
		budgetReached = false,
		totemIds = {},
		lastDotTips = {},
		lastDotSent = {},
		pulsePool = nil,
		pulseCursor = 0,
		lastPulse = 0,
		burstPool = nil,
		burstCursor = 0,
		worldTrail = nil,
		assistBeacon = nil,
	}, View)
end

local function EnsureWorldTrail(self: View): WorldTrail?
	if self.worldTrail then
		return self.worldTrail
	end
	local okTerrain, terrain = pcall(function(): Instance?
		return workspace.Terrain
	end)
	if not okTerrain or not terrain then
		return nil
	end
	local okTrail, created = pcall(function(): WorldTrail
		local att0 = Instance.new("Attachment")
		att0.Name = "RuneBrushTrailA"
		att0.Parent = terrain
		local att1 = Instance.new("Attachment")
		att1.Name = "RuneBrushTrailB"
		att1.Parent = terrain
		local trail = Instance.new("Trail")
		trail.Name = "RuneBrushWorldTrail"
		trail.Attachment0 = att0
		trail.Attachment1 = att1
		trail.Enabled = false
		trail.FaceCamera = true
		trail.LightEmission = 1
		trail.Lifetime = 0.24
		trail.MinLength = 0.04
		trail.Color = ColorSequence.new({
			ColorSequenceKeypoint.new(0, Color3.fromRGB(255, 245, 255)),
			ColorSequenceKeypoint.new(0.4, Config.Paint.Rune.GlowColor),
			ColorSequenceKeypoint.new(1, Color3.fromRGB(148, 36, 245)),
		})
		trail.Transparency = NumberSequence.new({
			NumberSequenceKeypoint.new(0, 0.08),
			NumberSequenceKeypoint.new(0.65, 0.42),
			NumberSequenceKeypoint.new(1, 1),
		})
		trail.WidthScale = NumberSequence.new({
			NumberSequenceKeypoint.new(0, 1),
			NumberSequenceKeypoint.new(1, 0),
		})
		trail.Parent = att0
		return {
			att0 = att0,
			att1 = att1,
			trail = trail,
			lastPos = nil,
			lastTime = 0,
		}
	end)
	if not okTrail then
		return nil
	end
	self.worldTrail = created
	return created
end

local function UpdateWorldTrail(self: View, worldPos: Vector3?, normal: Vector3?): ()
	if not worldPos then
		return
	end
	local wt = EnsureWorldTrail(self)
	if not wt then
		return
	end
	local now = os.clock()
	local needClear = not wt.lastPos
		or (worldPos - (wt.lastPos :: Vector3)).Magnitude > WorldTrailMaxJump
		or now - wt.lastTime > WorldTrailFadeSeconds
	if needClear then
		pcall(function()
			wt.trail:Clear()
		end)
	end
	local n = if normal and normal.Magnitude > 1e-4 then normal.Unit else Vector3.yAxis
	local ref = if math.abs(n.Y) < 0.9 then Vector3.yAxis else Vector3.xAxis
	local side = n:Cross(ref).Unit * 0.075
	wt.att0.WorldPosition = worldPos + side
	wt.att1.WorldPosition = worldPos - side
	wt.trail.Enabled = true
	wt.lastPos = worldPos
	wt.lastTime = now
end

local function StepWorldTrail(self: View): ()
	local wt = self.worldTrail
	if not wt or not wt.lastPos then
		return
	end
	if os.clock() - wt.lastTime > WorldTrailFadeSeconds then
		wt.trail.Enabled = false
		wt.lastPos = nil
	end
end

local function EnsureAssistBeacon(self: View): AssistBeacon?
	if self.assistBeacon then
		return self.assistBeacon
	end
	local okTerrain, terrain = pcall(function(): Instance?
		return workspace.Terrain
	end)
	if not okTerrain or not terrain then
		return nil
	end
	local defaultColor = Color3.fromRGB(0, 224, 255)
	local okBeacon, created = pcall(function(): AssistBeacon
		local highlight = Instance.new("Highlight")
		highlight.Name = "RuneAssistHighlight"
		highlight.DepthMode = Enum.HighlightDepthMode.AlwaysOnTop
		highlight.Enabled = false
		highlight.OutlineColor = defaultColor
		highlight.OutlineTransparency = 0
		highlight.FillColor = defaultColor
		highlight.FillTransparency = 0.88
		highlight.Parent = terrain

		local attachment = Instance.new("Attachment")
		attachment.Name = "RuneAssistBeacon"
		attachment.Parent = terrain

		local gui = Instance.new("BillboardGui")
		gui.Name = "RuneAssistBeaconGui"
		gui.AlwaysOnTop = true
		gui.LightInfluence = 0
		gui.MaxDistance = 80
		gui.Size = UDim2.fromScale(0.95, 0.95)
		gui.Enabled = false
		gui.Adornee = attachment
		gui.Parent = attachment

		local outerRing = Instance.new("Frame")
		outerRing.Name = "OuterPulseRing"
		outerRing.AnchorPoint = Vector2.new(0.5, 0.5)
		outerRing.Position = UDim2.fromScale(0.5, 0.5)
		outerRing.Size = UDim2.fromScale(0.5, 0.5)
		outerRing.BackgroundTransparency = 1
		outerRing.BorderSizePixel = 0
		outerRing.Parent = gui
		local outerCorner = Instance.new("UICorner")
		outerCorner.CornerRadius = UDim.new(1, 0)
		outerCorner.Parent = outerRing
		local outerStroke = Instance.new("UIStroke")
		outerStroke.Color = defaultColor
		outerStroke.Thickness = 3.5
		outerStroke.Transparency = 0.1
		outerStroke.Parent = outerRing

		local innerRing = Instance.new("Frame")
		innerRing.Name = "InnerFocusRing"
		innerRing.AnchorPoint = Vector2.new(0.5, 0.5)
		innerRing.Position = UDim2.fromScale(0.5, 0.5)
		innerRing.Size = UDim2.fromScale(0.38, 0.38)
		innerRing.BackgroundColor3 = defaultColor
		innerRing.BackgroundTransparency = 0.72
		innerRing.BorderSizePixel = 0
		innerRing.Parent = gui
		local innerCorner = Instance.new("UICorner")
		innerCorner.CornerRadius = UDim.new(1, 0)
		innerCorner.Parent = innerRing
		local innerStroke = Instance.new("UIStroke")
		innerStroke.Color = defaultColor:Lerp(Color3.new(1, 1, 1), 0.55)
		innerStroke.Thickness = 2.5
		innerStroke.Transparency = 0.1
		innerStroke.Parent = innerRing

		local coreDot = Instance.new("Frame")
		coreDot.Name = "CoreBeaconDot"
		coreDot.AnchorPoint = Vector2.new(0.5, 0.5)
		coreDot.Position = UDim2.fromScale(0.5, 0.5)
		coreDot.Size = UDim2.fromScale(0.14, 0.14)
		coreDot.Rotation = 45
		coreDot.BackgroundColor3 = Color3.fromRGB(255, 255, 255)
		coreDot.BackgroundTransparency = 0.05
		coreDot.BorderSizePixel = 0
		coreDot.Parent = gui

		local sparks: ParticleEmitter? = nil
		local okSparks, emitter = pcall(function(): ParticleEmitter
			local pe = Instance.new("ParticleEmitter")
			pe.Name = "RuneAssistSparks"
			pe.Enabled = false
			pe.Rate = 18
			pe.Lifetime = NumberRange.new(0.35, 0.65)
			pe.Speed = NumberRange.new(1.2, 2.8)
			pe.SpreadAngle = Vector2.new(75, 75)
			pe.Acceleration = Vector3.new(0, 3.2, 0)
			pe.Drag = 2.5
			pe.LightEmission = 1
			pe.RotSpeed = NumberRange.new(-160, 160)
			pe.Color = ColorSequence.new(Color3.fromRGB(255, 255, 255), defaultColor)
			pe.Size = NumberSequence.new({
				NumberSequenceKeypoint.new(0, 0.14),
				NumberSequenceKeypoint.new(0.5, 0.08),
				NumberSequenceKeypoint.new(1, 0),
			})
			pe.Transparency = NumberSequence.new({
				NumberSequenceKeypoint.new(0, 0.05),
				NumberSequenceKeypoint.new(1, 1),
			})
			pe.Parent = attachment
			return pe
		end)
		if okSparks then
			sparks = emitter
		end

		return {
			highlight = highlight,
			attachment = attachment,
			gui = gui,
			outerRing = outerRing,
			outerStroke = outerStroke,
			innerRing = innerRing,
			innerStroke = innerStroke,
			coreDot = coreDot,
			sparks = sparks,
			part = nil,
			localPos = Vector3.zero,
			color = defaultColor,
			startedAt = 0,
			active = false,
		}
	end)
	if not okBeacon then
		return nil
	end
	self.assistBeacon = created
	return created
end

function View.SetAssistEffect(self: View, part: BasePart?, localPosition: Vector3?, color: Color3?): ()
	if not part or not localPosition then
		local existing = self.assistBeacon
		if existing then
			existing.active = false
			existing.part = nil
			existing.highlight.Enabled = false
			existing.highlight.Adornee = nil
			existing.gui.Enabled = false
			if existing.sparks then
				existing.sparks.Enabled = false
			end
		end
		return
	end
	local beacon = EnsureAssistBeacon(self)
	if not beacon then
		return
	end
	local accent = color or Color3.fromRGB(0, 224, 255)
	beacon.part = part
	beacon.localPos = localPosition
	if not beacon.active then
		beacon.startedAt = os.clock()
		beacon.active = true
	end
	if beacon.color ~= accent then
		beacon.color = accent
		beacon.highlight.OutlineColor = accent
		beacon.highlight.FillColor = accent
		beacon.outerStroke.Color = accent
		beacon.innerRing.BackgroundColor3 = accent
		beacon.innerStroke.Color = accent:Lerp(Color3.new(1, 1, 1), 0.55)
		if beacon.sparks then
			beacon.sparks.Color = ColorSequence.new(Color3.fromRGB(255, 255, 255), accent)
		end
	end
	beacon.highlight.Adornee = part
	beacon.highlight.Enabled = true
	beacon.gui.Enabled = true
	if beacon.sparks then
		beacon.sparks.Enabled = true
	end
	beacon.attachment.WorldPosition = part.CFrame:PointToWorldSpace(localPosition) + AssistBeaconLift
end

local function StepAssistBeacon(self: View): ()
	local beacon = self.assistBeacon
	if not beacon or not beacon.active then
		return
	end
	if not beacon.part or not beacon.part.Parent then
		self:SetAssistEffect(nil, nil, nil)
		return
	end
	beacon.attachment.WorldPosition = beacon.part.CFrame:PointToWorldSpace(beacon.localPos) + AssistBeaconLift
	local elapsed = math.max(0, os.clock() - beacon.startedAt)
	local pulse = 0.5 - 0.5 * math.cos(elapsed * math.pi * 2 * AssistBeaconPulseHz)
	beacon.highlight.OutlineTransparency = 0.55 - pulse * 0.55
	beacon.highlight.FillTransparency = 0.94 - pulse * 0.16
	local innerScale = 0.34 + pulse * 0.14
	beacon.innerRing.Size = UDim2.fromScale(innerScale, innerScale)
	beacon.innerRing.BackgroundTransparency = 0.84 - pulse * 0.22
	beacon.innerStroke.Transparency = 0.35 - pulse * 0.35
	local coreScale = 0.12 + pulse * 0.06
	beacon.coreDot.Size = UDim2.fromScale(coreScale, coreScale)
	local wave = (elapsed * AssistBeaconPulseHz) % 1
	local outerScale = 0.32 + wave * 0.68
	beacon.outerRing.Size = UDim2.fromScale(outerScale, outerScale)
	beacon.outerStroke.Transparency = 0.05 + wave * wave * 0.95
end

local function EnsurePulsePool(self: View): { PulseSlot }?
	if self.pulsePool then
		return self.pulsePool
	end
	local okTerrain, terrain = pcall(function(): Instance?
		return workspace.Terrain
	end)
	if not okTerrain or not terrain then
		return nil
	end
	local pool: { PulseSlot } = {}
	for i = 1, PulsePoolSize do
		local okSlot, slot = pcall(function(): PulseSlot
			local attachment = Instance.new("Attachment")
			attachment.Name = "RuneAppearPulse_" .. tostring(i)
			attachment.Parent = terrain
			local spark, mote = TryCreateSparkEmitters(attachment)
			return {
				attachment = attachment,
				spark = spark,
				mote = mote,
				part = nil,
				localPos = Vector3.zero,
				bornAt = 0,
				active = false,
			}
		end)
		if not okSlot then
			for _, created in pool do
				created.attachment:Destroy()
			end
			return nil
		end
		table.insert(pool, slot)
	end
	self.pulsePool = pool
	return pool
end

local function EnsureBurstPool(self: View): { BurstSlot }?
	if self.burstPool then
		return self.burstPool
	end
	local okTerrain, terrain = pcall(function(): Instance?
		return workspace.Terrain
	end)
	if not okTerrain or not terrain then
		return nil
	end
	local pool: { BurstSlot } = {}
	for i = 1, BurstPoolSize do
		local okSlot, slot = pcall(function(): BurstSlot
			local attachment = Instance.new("Attachment")
			attachment.Name = "RuneCompleteBurst_" .. tostring(i)
			attachment.Parent = terrain
			local gui = Instance.new("BillboardGui")
			gui.Name = "RuneCompleteBurstGui"
			gui.AlwaysOnTop = false
			gui.LightInfluence = 0
			gui.MaxDistance = 80
			gui.Size = UDim2.fromScale(0.6, 0.6)
			gui.Enabled = false
			gui.Adornee = attachment
			gui.Parent = attachment
			local ring = Instance.new("Frame")
			ring.Name = "SigilRing"
			ring.AnchorPoint = Vector2.new(0.5, 0.5)
			ring.Position = UDim2.fromScale(0.5, 0.5)
			ring.Size = UDim2.fromScale(1, 1)
			ring.BackgroundColor3 = Config.Paint.Rune.GlowColor
			ring.BackgroundTransparency = 0.45
			ring.BorderSizePixel = 0
			ring.Parent = gui
			local corner = Instance.new("UICorner")
			corner.CornerRadius = UDim.new(1, 0)
			corner.Parent = ring
			local stroke = Instance.new("UIStroke")
			stroke.Color = Color3.fromRGB(255, 245, 230)
			stroke.Thickness = 3
			stroke.Transparency = 0
			stroke.Parent = ring
			local core = Instance.new("Frame")
			core.Name = "SigilCore"
			core.AnchorPoint = Vector2.new(0.5, 0.5)
			core.Position = UDim2.fromScale(0.5, 0.5)
			core.Size = UDim2.fromScale(0.45, 0.45)
			core.Rotation = 45
			core.BackgroundColor3 = Color3.fromRGB(255, 250, 242)
			core.BackgroundTransparency = 0.05
			core.BorderSizePixel = 0
			core.Parent = gui
			local emitter: ParticleEmitter? = nil
			local okEmit, p = pcall(function(): ParticleEmitter
				local pe = Instance.new("ParticleEmitter")
				pe.Name = "CompleteRadialSparks"
				pe.Enabled = false
				pe.Rate = 0
				pe.Lifetime = NumberRange.new(0.36, 0.62)
				pe.Speed = NumberRange.new(3.8, 8.2)
				pe.SpreadAngle = Vector2.new(88, 88)
				pe.Acceleration = Vector3.new(0, 1.5, 0)
				pe.Drag = 3.2
				pe.LightEmission = 1
				pe.Color = ColorSequence.new(Color3.fromRGB(255, 248, 255), Config.Paint.Rune.GlowColor)
				pe.Size = NumberSequence.new({
					NumberSequenceKeypoint.new(0, 0.30),
					NumberSequenceKeypoint.new(0.45, 0.18),
					NumberSequenceKeypoint.new(1, 0),
				})
				pe.Transparency = NumberSequence.new({
					NumberSequenceKeypoint.new(0, 0.05),
					NumberSequenceKeypoint.new(1, 1),
				})
				pe.Parent = attachment
				return pe
			end)
			if okEmit then
				emitter = p
			end
			return {
				attachment = attachment,
				gui = gui,
				ring = ring,
				core = core,
				stroke = stroke,
				emitter = emitter,
				part = nil,
				localPos = Vector3.zero,
				bornAt = 0,
				active = false,
			}
		end)
		if not okSlot then
			for _, created in pool do
				created.attachment:Destroy()
			end
			return nil
		end
		table.insert(pool, slot)
	end
	self.burstPool = pool
	return pool
end

local function SpawnPulse(self: View, part: BasePart, localPosition: Vector3): ()
	local now = os.clock()
	if now - self.lastPulse < PulseCooldown then
		return
	end
	local pool = EnsurePulsePool(self)
	if not pool or #pool == 0 then
		return
	end
	self.lastPulse = now
	self.pulseCursor = (self.pulseCursor % #pool) + 1
	local slot = pool[self.pulseCursor]
	slot.part = part
	slot.localPos = localPosition
	slot.attachment.WorldPosition = part.CFrame:PointToWorldSpace(localPosition)
	slot.bornAt = now
	slot.active = true
	if slot.spark then
		pcall(function()
			(slot.spark :: ParticleEmitter):Emit(5)
		end)
	end
	if slot.mote then
		pcall(function()
			(slot.mote :: ParticleEmitter):Emit(2)
		end)
	end
end

local function StepPulses(self: View): ()
	local pool = self.pulsePool
	if not pool then
		return
	end
	local now = os.clock()
	for _, slot in pool do
		if not slot.active then
			continue
		end
		local part = slot.part
		local alpha = (now - slot.bornAt) / PulseDuration
		if not part or not part.Parent or alpha >= 1 then
			slot.active = false
			slot.part = nil
		else
			slot.attachment.WorldPosition = part.CFrame:PointToWorldSpace(slot.localPos)
		end
	end
end

local function StepBursts(self: View): ()
	local pool = self.burstPool
	if not pool then
		return
	end
	local now = os.clock()
	local duration = math.max(Config.Paint.Rune.CompleteBurstSeconds, 0.1)
	for _, slot in pool do
		if not slot.active then
			continue
		end
		local part = slot.part
		local alpha = (now - slot.bornAt) / duration
		if not part or not part.Parent or alpha >= 1 then
			slot.active = false
			slot.part = nil
			slot.gui.Enabled = false
		else
			slot.attachment.WorldPosition = part.CFrame:PointToWorldSpace(slot.localPos)
			local eased = 1 - (1 - alpha) * (1 - alpha)
			local size = 0.45 + 3.2 * eased
			slot.gui.Size = UDim2.fromScale(size, size)
			slot.ring.BackgroundTransparency = 0.45 + 0.55 * eased
			slot.stroke.Transparency = eased
			slot.core.BackgroundTransparency = 0.05 + 0.95 * eased
			slot.core.Rotation = 45 + 90 * eased
		end
	end
end

local function EnsureCurved(self: View): CurvedView.View
	local curved: CurvedView.View = self.curved or CurvedView.new()
	self.curved = curved
	return curved
end

local function FlatGuiPoint(face: number, u: number, v: number, dimensions: Vector2): Vector2
	local guiU = if face <= 4 then 1 - u else u
	return Vector2.new(guiU * dimensions.X, v * dimensions.Y)
end

local function NextGlyph(self: View, id: string): number
	local current = self.glyphs[id] or 1
	self.glyphs[id] = (current % Config.Paint.Rune.GlyphCount) + 1
	return current
end

function View.SetTotem(self: View, id: string, totemId: string?): ()
	local resolved = totemId or TotemConfig.GetDefaultId()
	self.totemIds[id] = resolved
	EnsureCurved(self):SetTotem(id, resolved)
end

function View.SetAlwaysVisible(self: View, id: string, visible: boolean): ()
	EnsureCurved(self):SetAlwaysVisible(id, visible)
end

function View.ActivateAll(self: View, id: string, withFlash: boolean?): ()
	local model = self.models[id]
	if model and model:GetAttribute("SurfaceVersion") ~= Curve.Version then
		return
	end
	if self.curved or (model and model:GetAttribute("SurfaceVersion") == Curve.Version) then
		EnsureCurved(self):ActivateAll(id, withFlash)
	end
end

function View.SetWaveProgress(self: View, id: string, progress: number): ()
	local model = self.models[id]
	if model and model:GetAttribute("SurfaceVersion") ~= Curve.Version then
		return
	end
	if self.curved or (model and model:GetAttribute("SurfaceVersion") == Curve.Version) then
		EnsureCurved(self):SetWaveProgress(id, progress)
	end
end

function View.PlayCompleteBurst(self: View, id: string, model: Model?): ()
	local targetModel = model or self.models[id]
	if not targetModel or typeof(targetModel) ~= "Instance" then
		return
	end
	local torso = targetModel:FindFirstChild("UpperTorso") or targetModel.PrimaryPart
	if not torso or not torso:IsA("BasePart") then
		return
	end
	local pool = EnsureBurstPool(self)
	if not pool or #pool == 0 then
		return
	end
	self.burstCursor = (self.burstCursor % #pool) + 1
	local slot = pool[self.burstCursor]
	local localPos = Vector3.new(0, 0.1, torso.Size.Z * 0.5 + 0.15)
	slot.part = torso
	slot.localPos = localPos
	slot.attachment.WorldPosition = torso.CFrame:PointToWorldSpace(localPos)
	slot.gui.Size = UDim2.fromScale(0.45, 0.45)
	slot.ring.BackgroundTransparency = 0.45
	slot.stroke.Transparency = 0
	slot.core.BackgroundTransparency = 0.05
	slot.core.Rotation = 45
	slot.gui.Enabled = true
	slot.bornAt = os.clock()
	slot.active = true
	if slot.emitter then
		pcall(function()
			(slot.emitter :: ParticleEmitter):Emit(24)
		end)
	end
end

function View.Render(self: View, id: string, segment: Types.VisualSegment): ()
	local model = self.models[id]
	local part = model and model:FindFirstChild(segment.part)
	if not part or not part:IsA("BasePart") then
		return
	end
	if Curve.IsPart(part) or segment.surfaceVersion == Curve.Version then
		local curved = EnsureCurved(self)
		curved:Bind(id, model :: Model, self.segments[id] or {})
		curved:Apply(id, segment)
		return
	end
	local dimensions = Surface.Dimensions(part.Size, segment.face)
	local faceKey = id .. ":" .. segment.part .. ":" .. tostring(segment.face)
	local gui = self.faces:Acquire(faceKey, id, part, Surface.Faces[segment.face], dimensions * Config.Paint.Texture.SurfacePixels)
	local key = id .. ":" .. segment.key
	local center = FlatGuiPoint(segment.face, segment.u, segment.v, dimensions) * Config.Paint.Texture.SurfacePixels
	local pixels = Config.Paint.Rune.StampSize * segment.scale * Config.Paint.Texture.SurfacePixels
	self.cells:Update(key, id, {
		key = segment.key,
		version = segment.version,
		glyph = segment.glyph,
		position = center,
		size = Vector2.new(pixels, pixels),
		rotation = math.deg(segment.angle),
		parent = gui,
	})
end

function View.Apply(self: View, id: string, segments: { Types.VisualSegment }): ()
	local records = self.segments[id] or {}
	self.segments[id] = records
	for _, segment in segments do
		if segment.totemId and not self.totemIds[id] then
			self:SetTotem(id, segment.totemId)
		end
		local old = records[segment.key]
		if old and old.version >= segment.version then
			continue
		end
		if not old then
			self.counts[id] = (self.counts[id] or 0) + 1
		end
		records[segment.key] = table.clone(segment)
		self:Render(id, segment)
	end
end

function View.DrawLocal(self: View, id: string, session: string, gesture: number, samples: { Types.Sample }, flatSide: number?, brushRadiusOverride: number?): (number, Vector3?)
	local model = self.models[id]
	if not model then
		return 0, nil
	end
	local pathKey = id .. ":" .. session .. ":" .. tostring(gesture)
	local changed = self.dirty[id] or {}
	self.dirty[id] = changed
	local count = self.counts[id] or 0

	if model:GetAttribute("SurfaceVersion") == Curve.Version then
		local curved = EnsureCurved(self)
		curved:Bind(id, model, self.segments[id] or {})
		local totemId = self.totemIds[id] or TotemConfig.GetDefaultId()
		curved:SetTotem(id, totemId)
		local mask = MaskData.Get(totemId)
		local brushRadius = brushRadiusOverride or Config.Paint.Brush.Radius
		local stepLen = math.max(0.04, brushRadius * 0.45)
		local minSendDist = math.max(0.03, brushRadius * 0.40)
		local maxGap = brushRadius * 4.5
		local tip: DotTip? = self.lastDotTips[pathKey]
		local records = self.segments[id] or {}
		self.segments[id] = records
		local totalNewCore = 0
		local lastHitWorld: Vector3? = nil
		local lastSurfaceWorld: Vector3? = nil
		local lastSurfaceNormal: Vector3? = nil
		local texReady = curved:IsReady(id)

		local function EmitDotPoint(part: BasePart, localPoint: Vector3, normal: Vector3, sample: Types.Sample, rx: number, ry: number): ()
			lastSurfaceWorld = part.CFrame:PointToWorldSpace(localPoint + normal * 0.04)
			lastSurfaceNormal = part.CFrame:VectorToWorldSpace(normal)
			local newlyCore = curved:ApplyDot(id, rx, ry, brushRadius, true)
			local validHit = if texReady then newlyCore > 0 else MaskData.HasAnyValidCell(mask, rx, ry, brushRadius)
			totalNewCore += newlyCore
			if not validHit then
				return
			end
			lastHitWorld = lastSurfaceWorld
			SpawnPulse(self, part, localPoint + normal * 0.03)
			local lastSent = self.lastDotSent[id]
			if lastSent then
				local dx = rx - lastSent.x
				local dy = ry - lastSent.y
				if dx * dx + dy * dy < minSendDist * minSendDist then
					return
				end
			end
			if count >= Config.Paint.Network.LocalSegmentBudget then
				self.budgetReached = true
				return
			end
			count += 1
			self.counts[id] = count
			local qx = math.floor(rx * 100 + 0.5) / 100
			local qy = math.floor(ry * 100 + 0.5) / 100
			local qr = math.clamp(math.floor(brushRadius * 100 + 0.5) / 100, 0.04, 1.0)
			self.lastDotSent[id] = { x = qx, y = qy }
			local key = session .. ":" .. tostring(gesture) .. ":" .. tostring(count)
			local segment: Types.VisualSegment = {
				key = key,
				version = 1,
				gesture = gesture,
				part = sample.part,
				face = 1,
				u = math.clamp(sample.u, 0, 1),
				v = math.clamp(sample.v, 0, 1),
				glyph = 1,
				angle = 0,
				scale = 1,
				surfaceVersion = Curve.Version,
				mode = "Dot",
				dotX = qx,
				dotY = qy,
				dotRadius = qr,
				totemId = totemId,
			}
			records[key] = segment
			changed[key] = segment
		end

		for _, sample in samples do
			local part = model:FindFirstChild(sample.part)
			if not part or not part:IsA("BasePart") or not Curve.Valid(part, sample) then
				tip = nil
				continue
			end
			local triIndex = sample.triangle :: number
			local tri = Curve.Geometry(part).triangles[triIndex]
			if not tri or not tri.allowed then
				tip = nil
				continue
			end
			local localPoint = Curve.Point(part, sample)
			local restPoint = Curve.ToModelRest(sample.part, localPoint)
			local rx, ry = restPoint.X, restPoint.Y
			if tip and not sample.breakBefore then
				local dx = rx - tip.rx
				local dy = ry - tip.ry
				local dist = math.sqrt(dx * dx + dy * dy)
				if dist > 1e-4 and dist <= maxGap then
					local steps = math.max(1, math.ceil(dist / stepLen))
					for i = 1, steps do
						local a = i / steps
						EmitDotPoint(part, localPoint, tri.normal, sample, tip.rx + dx * a, tip.ry + dy * a)
					end
					tip = { rx = rx, ry = ry }
					continue
				end
			end
			EmitDotPoint(part, localPoint, tri.normal, sample, rx, ry)
			tip = { rx = rx, ry = ry }
		end

		if tip then
			self.lastDotTips[pathKey] = tip
		else
			self.lastDotTips[pathKey] = nil
		end
		if lastSurfaceWorld then
			UpdateWorldTrail(self, lastSurfaceWorld, lastSurfaceNormal)
		end
		return totalNewCore, lastHitWorld
	end

	local tip: FlatTip? = self.tips[pathKey]
	local batch: { Types.VisualSegment } = {}
	local spacing = Config.Paint.Rune.StampSpacing

	local function EmitFlat(part: BasePart, face: number, u: number, v: number, dimensions: Vector2, angle: number): boolean
		if flatSide ~= nil and face ~= (if flatSide == 1 then 2 else 1) then
			return false
		end
		if count >= Config.Paint.Network.LocalSegmentBudget then
			self.budgetReached = true
			return false
		end
		local scale = RuneRules.FitFlatScale(part, face, u, v, dimensions)
		if not scale then
			return false
		end
		count += 1
		local key = session .. ":" .. tostring(gesture) .. ":" .. tostring(count)
		local segment: Types.VisualSegment = {
			key = key,
			version = 1,
			gesture = gesture,
			part = part.Name,
			face = face,
			u = math.clamp(u, 0, 1),
			v = math.clamp(v, 0, 1),
			glyph = NextGlyph(self, id),
			angle = angle,
			scale = scale,
			side = flatSide,
		}
		table.insert(batch, segment)
		changed[key] = segment
		return true
	end

	for _, sample in samples do
		local part = model:FindFirstChild(sample.part)
		if not part or not part:IsA("BasePart") or not Surface.Allowed(part, sample.face) then
			tip = nil
			continue
		end
		local dimensions = Surface.Dimensions(part.Size, sample.face)
		local guiPoint = FlatGuiPoint(sample.face, sample.u, sample.v, dimensions)
		local sameFace = tip ~= nil and tip.part == sample.part and tip.face == sample.face
		local jump = if sameFace then (guiPoint - (tip :: FlatTip).point).Magnitude else 0
		if not sameFace or sample.breakBefore or jump > spacing * 3 then
			EmitFlat(part, sample.face, sample.u, sample.v, dimensions, 0)
			tip = { part = sample.part, face = sample.face, point = guiPoint, carry = 0 }
			continue
		end
		if jump < 1e-4 then
			continue
		end
		local prevPoint = (tip :: FlatTip).point
		local delta = guiPoint - prevPoint
		local angle = math.atan2(delta.X, -delta.Y)
		local remaining = (tip :: FlatTip).carry + jump
		local cursor = 0
		local carry = (tip :: FlatTip).carry
		while remaining >= spacing - 1e-5 do
			local advance = spacing - carry
			cursor += advance
			local alpha = math.clamp(cursor / jump, 0, 1)
			local interp = prevPoint:Lerp(guiPoint, alpha)
			local rawU = math.clamp(interp.X / dimensions.X, 0, 1)
			local u = if sample.face <= 4 then 1 - rawU else rawU
			local v = math.clamp(interp.Y / dimensions.Y, 0, 1)
			EmitFlat(part, sample.face, u, v, dimensions, angle)
			remaining = math.max(0, remaining - spacing)
			carry = 0
		end
		tip = { part = sample.part, face = sample.face, point = guiPoint, carry = remaining }
	end

	if #batch > 0 then
		self:Apply(id, batch)
	end
	if tip then
		self.tips[pathKey] = tip
	else
		self.tips[pathKey] = nil
	end
	return 0, nil
end

function View.Mirror(self: View, id: string, followers: { string }): ()
	if #followers == 0 then
		return
	end
	local curved = EnsureCurved(self)
	for _, follower in followers do
		curved:SetMirror(follower, id)
	end
	local records = self.segments[id]
	if not records then
		return
	end
	local segments: { Types.VisualSegment } = {}
	for _, segment in records do
		table.insert(segments, segment)
	end
	for _, follower in followers do
		self:Apply(follower, segments)
	end
end

function View.Drain(self: View, id: string): { [string]: Types.VisualSegment }
	local changed = self.dirty[id] or {}
	self.dirty[id] = nil
	return changed
end

function View.Bind(self: View, id: string, model: Model): ()
	if self.models[id] == model then
		return
	end
	self.models[id] = model
	if model:GetAttribute("SurfaceVersion") == Curve.Version then
		local curved = EnsureCurved(self)
		if self.totemIds[id] then
			curved:SetTotem(id, self.totemIds[id])
		end
		curved:Bind(id, model, self.segments[id] or {})
		return
	end
	for _, segment in pairs(self.segments[id] or {}) do
		self:Render(id, segment)
	end
end

-- 流出只释放展示绑定；按 id 保存的符文记录在下一次 Bind 时重建。
function View.Detach(self: View, id: string): ()
	if self.curved then
		self.curved:Remove(id)
	end
	self.cells:Remove(id)
	self.faces:Remove(id)
	self.models[id] = nil
end

function View.Remove(self: View, id: string): ()
	if self.curved then
		self.curved:ReleaseMirrors(id)
		self.curved:Remove(id)
	end
	local prefix = id .. ":"
	self.cells:Remove(id)
	self.faces:Remove(id)
	for key in self.tips do
		if string.sub(key, 1, #prefix) == prefix then
			self.tips[key] = nil
		end
	end
	for key in self.lastDotTips do
		if string.sub(key, 1, #prefix) == prefix then
			self.lastDotTips[key] = nil
		end
	end
	self.models[id], self.segments[id], self.dirty[id], self.counts[id], self.glyphs[id] = nil, nil, nil, nil, nil
	self.lastDotSent[id] = nil
	self.totemIds[id] = nil
end

function View.Update(self: View, active: string?): ()
	StepPulses(self)
	StepBursts(self)
	StepWorldTrail(self)
	StepAssistBeacon(self)
	if self.curved then
		self.curved:Update(active)
	end
end

function View.Warmup(self: View, id: string): ()
	local model = self.models[id]
	if not model or model:GetAttribute("SurfaceVersion") ~= Curve.Version then
		return
	end
	local curved = EnsureCurved(self)
	if self.totemIds[id] then
		curved:SetTotem(id, self.totemIds[id])
	end
	curved:Bind(id, model, self.segments[id] or {})
	curved:Warmup(id)
end

function View.Prewarm(self: View, baseTextureUris: { string }?): ()
	local uris: { string } = {}
	local seen: { [string]: boolean } = {}
	if baseTextureUris then
		for _, uri in baseTextureUris do
			if type(uri) == "string" and uri ~= "" and not seen[uri] then
				seen[uri] = true
				table.insert(uris, uri)
			end
		end
	else
		local ok, characters = pcall(function()
			return ModelTemplates.GetCategory("Characters")
		end)
		if ok and characters then
			for _, child in characters:GetChildren() do
				local baseTex = child:GetAttribute("PaintBaseTexture")
				if type(baseTex) == "string" and baseTex ~= "" and not seen[baseTex] then
					seen[baseTex] = true
					table.insert(uris, baseTex)
				end
			end
		end
	end
	EnsureCurved(self):Prewarm(uris)
	EnsureWorldTrail(self)
	EnsurePulsePool(self)
	EnsureBurstPool(self)
	EnsureAssistBeacon(self)
end

function View.SetSacrifice(self: View, id: string, brightness: number, transparency: number): ()
	self.cells:SetSacrifice(id, brightness, transparency)
	if self.curved then
		self.curved:SetSacrifice(id, brightness)
	end
end

function View.ClearSacrifice(self: View, id: string): ()
	self:SetSacrifice(id, 0, 0)
end

function View.IsReady(self: View, id: string): boolean
	local model: Model? = self.models[id]
	return not self.curved or not model or model:GetAttribute("SurfaceVersion") ~= Curve.Version or self.curved:IsReady(id)
end

function View.Destroy(self: View): ()
	if self.pulsePool then
		for _, slot in self.pulsePool do
			slot.attachment:Destroy()
		end
		self.pulsePool = nil
	end
	if self.burstPool then
		for _, slot in self.burstPool do
			slot.attachment:Destroy()
		end
		self.burstPool = nil
	end
	if self.worldTrail then
		self.worldTrail.att0:Destroy()
		self.worldTrail.att1:Destroy()
		self.worldTrail = nil
	end
	if self.assistBeacon then
		self.assistBeacon.highlight:Destroy()
		self.assistBeacon.attachment:Destroy()
		self.assistBeacon = nil
	end
	if self.curved then
		self.curved:Destroy()
	end
	for id in self.models do
		self:Remove(id)
	end
	for id in self.segments do
		self:Remove(id)
	end
	self.cells:Destroy()
	self.faces:Destroy()
end

return View
