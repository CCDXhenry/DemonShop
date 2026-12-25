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
local Ritual = require(script.Parent.PaintRitualDirector)
local PaintEffects2D = require(script.Parent.PaintEffects2D)
local UIManager = require(script.Parent.UIManager)

local View = {}
View.__index = View

type DotSent = { x: number, y: number, part: string }
type FlatTip = { part: string, face: number, point: Vector2, carry: number }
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

local PulseCooldown = 0.022
local AssistBeaconPulseHz = 1.5
local AssistBeaconLift = Vector3.new(0, 0.06, 0)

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
	lastDotSent: { [string]: DotSent },
	lastPulse: number,
	assistBeacon: AssistBeacon?,
	lastFlowMoteAt: number,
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
		lastDotSent = {},
		lastPulse = 0,
		assistBeacon = nil,
		lastFlowMoteAt = 0,
	}, View)
end

local function StepFlowMotes(self: View, active: string?): ()
	if not active or not self.curved then
		return
	end
	local flowCfg = Config.Paint.Rune.FlowGlow
	if not flowCfg.Enabled or not flowCfg.MotesEnabled then
		return
	end
	local now = os.clock()
	if now - self.lastFlowMoteAt < math.max(flowCfg.MoteIntervalSeconds, 0.05) then
		return
	end
	local part, localPos = self.curved:SampleFlowPeakPoint(active)
	if not part or not localPos then
		return
	end
	self.lastFlowMoteAt = now
	local brushColor = TotemConfig.Get(self.totemIds[active] or TotemConfig.GetDefaultId()).brush.color
	local worldPos = part.CFrame:PointToWorldSpace(localPos)
	PaintEffects2D.EmitFlowMote(worldPos, brushColor)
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
	local accent = color or Color3.fromRGB(255, 166, 63)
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
	beacon.highlight.Enabled = false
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
	local innerScale = 0.15 + pulse * 0.08
	beacon.innerRing.Size = UDim2.fromScale(innerScale, innerScale)
	beacon.innerRing.BackgroundTransparency = 0.84 - pulse * 0.22
	beacon.innerStroke.Transparency = 0.35 - pulse * 0.35
	local coreScale = 0.12 + pulse * 0.06
	beacon.coreDot.Size = UDim2.fromScale(coreScale, coreScale)
	local wave = (elapsed * AssistBeaconPulseHz) % 1
	local outerScale = 0.54 - wave * 0.36
	beacon.outerRing.Size = UDim2.fromScale(outerScale, outerScale)
	beacon.outerStroke.Transparency = 0.55 + wave * wave * 0.45
end

local function SpawnStrokePulse(self: View, fromWorld: Vector3, toWorld: Vector3, accentColor: Color3?): ()
	local now = os.clock()
	if now - self.lastPulse < PulseCooldown then
		return
	end
	self.lastPulse = now
	local strokeCfg = Config.Paint.Rune.StrokeGlow
	local color = accentColor or Config.Paint.Rune.GlowColor
	PaintEffects2D.EmitStrokeSegment(fromWorld, toWorld, color, strokeCfg.SparkCount, strokeCfg.MoteCount)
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

function View.CancelRitual(_self: View)
	Ritual.Cancel()
end

function View.PlayCompleteBurst(self: View, id: string, model: Model?, full: boolean?): number?
	local targetModel = model or self.models[id]
	if not targetModel or typeof(targetModel) ~= "Instance" then
		return nil
	end
	local brushColor = TotemConfig.Get(self.totemIds[id] or TotemConfig.GetDefaultId()).brush.color
	if full ~= nil then
		local ritualDuration = Ritual.Play(targetModel, full, brushColor)
		if typeof(ritualDuration) == "number" then
			return ritualDuration
		end
	end
	local torso = targetModel:FindFirstChild("UpperTorso") or targetModel.PrimaryPart
	if not torso or not torso:IsA("BasePart") then
		return nil
	end
	local front = if Curve.FlatSide(targetModel, false) == 1 then 1 else -1
	local worldPos = torso.CFrame:PointToWorldSpace(Vector3.new(0, 0.1, front * (torso.Size.Z * 0.5 + 0.08)))
	PaintEffects2D.PlayRegionBurst(worldPos, brushColor, true)
	return nil
end

function View.TriggerRegionComplete(self: View, id: string, partNames: { string }): ()
	if self.curved then
		self.curved:CompleteRegionParts(id, partNames)
	end
	local regCfg = Config.Paint.Rune.RegionComplete
	if not regCfg.Enabled then
		return
	end
	local model = self.models[id]
	if not model or not model.Parent then
		return
	end
	local brushColor = TotemConfig.Get(self.totemIds[id] or TotemConfig.GetDefaultId()).brush.color
	local sumPos = Vector3.zero
	local count = 0
	local front = if Curve.FlatSide(model, false) == 1 then 1 else -1
	for _, name in partNames do
		local inst = model:FindFirstChild(name)
		if inst and inst:IsA("BasePart") then
			sumPos += inst.CFrame:PointToWorldSpace(Vector3.new(0, 0, front * (inst.Size.Z * 0.5 + 0.06)))
			count += 1
		end
	end
	if count == 0 then
		return
	end
	PaintEffects2D.PlayRegionBurst(sumPos / count, brushColor, false)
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
		local minSendDist = math.max(0.03, brushRadius * 0.40)
		local records = self.segments[id] or {}
		self.segments[id] = records
		local totalNewCore = 0
		local lastHitWorld: Vector3? = nil
		local firstSparkWorld: Vector3? = nil
		local lastSparkWorld: Vector3? = nil
		local texReady = curved:IsReady(id)

		local function EmitDotPoint(part: BasePart, localPoint: Vector3, normal: Vector3, sample: Types.Sample, rx: number, ry: number): ()
			local surfaceWorld = part.CFrame:PointToWorldSpace(localPoint + normal * 0.04)
			local newlyCore = curved:ApplyDot(id, rx, ry, brushRadius, true, part.Name)
			local validHit = if texReady then newlyCore > 0 else MaskData.HasAnyValidCell(mask, rx, ry, brushRadius, Curve.RestScale(part), part.Name)
			totalNewCore += newlyCore
			if not validHit then
				return
			end
			lastHitWorld = surfaceWorld
			if newlyCore > 0 then
				local sparkWorld = part.CFrame:PointToWorldSpace(localPoint + normal * 0.03)
				if not firstSparkWorld then
					firstSparkWorld = sparkWorld
				end
				lastSparkWorld = sparkWorld
			end
			local lastSent = self.lastDotSent[id]
			if lastSent and lastSent.part == part.Name then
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
			self.lastDotSent[id] = { x = qx, y = qy, part = part.Name }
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
				continue
			end
			local triIndex = sample.triangle :: number
			local tri = Curve.Geometry(part).triangles[triIndex]
			if not tri or not tri.allowed then
				continue
			end
			local localPoint = Curve.Point(part, sample)
			local restPoint = Curve.PaintRestPoint(part, localPoint)
			local rx, ry = restPoint.X, restPoint.Y
			if flatSide ~= nil and Curve.FlatSideDot(tri.normal, flatSide) < Curve.FlatCoverageMinDot then
				continue
			end
			-- SamplePath 已沿屏幕轨迹逐点求交，禁止在展开图上再次连线。
			EmitDotPoint(part, localPoint, tri.normal, sample, rx, ry)
		end
		if totalNewCore > 0 and lastSparkWorld then
			SpawnStrokePulse(self, firstSparkWorld or lastSparkWorld, lastSparkWorld, TotemConfig.Get(totemId).brush.color)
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
	self.models[id], self.segments[id], self.dirty[id], self.counts[id], self.glyphs[id] = nil, nil, nil, nil, nil
	self.lastDotSent[id] = nil
	self.totemIds[id] = nil
end

function View.Update(self: View, active: string?): ()
	StepAssistBeacon(self)
	if self.curved then
		self.curved:Update(active)
	end
	StepFlowMotes(self, active)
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
	EnsureAssistBeacon(self)
	PaintEffects2D.Prewarm()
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
	Ritual.Cancel()
	if self.assistBeacon then
		self.assistBeacon.highlight:Destroy()
		self.assistBeacon.attachment:Destroy()
		self.assistBeacon = nil
	end
	PaintEffects2D.Destroy()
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
