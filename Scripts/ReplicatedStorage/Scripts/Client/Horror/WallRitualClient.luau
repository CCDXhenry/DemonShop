-- 客户端墙阵视图：EditableImage 暗黑焦痕与高对比血红法阵、全员角色防遮挡隐藏、白模同款画笔擦拭阻力、心跳脉动与收敛红光
--!strict
local AssetService = game:GetService("AssetService")
local Debris = game:GetService("Debris")
local GuiService = game:GetService("GuiService")
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")
local UserInputService = game:GetService("UserInputService")
local Shared = ReplicatedStorage.Scripts.Shared
local Config = require(Shared.GameConfig)
local GameTexts = require(Shared.GameTexts)
local ModelTemplates = require(Shared.ModelTemplates)
local Audio = require(script.Parent.HorrorAudio)
local HorrorTypes = require(Shared.HorrorTypes)
local HorrorRules = require(Shared.HorrorRules)
local HorrorNet = require(Shared.HorrorNet)
local WallRitualPatternData = require(Shared.WallRitualPatternData)
local WallRitualSigilData = require(Shared.WallRitualSigilData)
local TranslationTool = require(ReplicatedStorage.Core.Scripts.Client.TranslationTool)
local PaintCamera = require(script.Parent.Parent.PaintCamera)
local PaintBrush3DView = require(script.Parent.Parent.PaintBrush3DView)
local PaintBrushContact = require(script.Parent.Parent.PaintBrushContact)
local GameScreenGuiManager = require(script.Parent.Parent.UIManager.GameScreenGuiManager)

local WallRitualClient = {}
WallRitualClient.__index = WallRitualClient

type RemoteBrushEntry = {
	controller: PaintBrush3DView.Controller,
	lastSeenAt: number,
}

type WorldTrail = {
	att0: Attachment,
	att1: Attachment,
	trail: Trail,
	lastPos: Vector3?,
	lastTime: number,
}

type ActivePixelCache = {
	count: number,
	offsets: { number },
	cellIds: { number },
	localOrders: { number },
	radialDists: { number },
	coreWeights: { number },
	srcA: { number },
	scorchCount: number,
	scorchOffsets: { number },
	scorchAlphas: { number },
	isRealTexture: boolean,
}

export type View = typeof(setmetatable({} :: {
	ui: GameScreenGuiManager.Manager,
	camera: PaintCamera.Controller,
	localBrush: PaintBrush3DView.Controller,
	remoteBrushes: { [number]: RemoteBrushEntry },
	ritualId: string?,
	wallId: string?,
	wallModel: Model?,
	wallSurface: BasePart?,
	surfaceGui: SurfaceGui?,
	sigilImageLabel: ImageLabel?,
	editableImage: EditableImage?,
	pixelBuffer: buffer?,
	pixelCache: ActivePixelCache?,
	cacheKey: string?,
	template: WallRitualPatternData.Template?,
	cellFrames: { [number]: { Frame } },
	percentLabel: TextLabel?,
	prompt: ProximityPrompt?,
	vfxPart: BasePart?,
	glowLight: PointLight?,
	ambientMist: ParticleEmitter?,
	emberRise: ParticleEmitter?,
	dangerPulse: ParticleEmitter?,
	worldTrail: WorldTrail?,
	litCells: { [number]: boolean },
	cellCharge: { number },
	cellPurify: { number },
	progress: number,
	introTime: number,
	heartbeatPhase: number,
	lastPulseBurstAt: number,
	textureNeedsRedraw: boolean,
	locked: boolean,
	drawing: boolean,
	activeTouch: InputObject?,
	pointerScreen: Vector2?,
	drawPointer: Vector2?,
	sequence: number,
	pendingEraseDots: { HorrorTypes.WallRitualEraseDot },
	lastQueuedDot: Vector2?,
	lastEraseSentAt: number,
	lastBrushSentAt: number,
	hiddenParts: { [BasePart]: number },
	hiddenDecals: { [Decal]: number },
	hiddenTextures: { [Texture]: number },
	hiddenGuis: { [LayerCollector]: boolean },
	hidePlayerConns: { RBXScriptConnection },
	pulseTime: number,
	outcome: ("Cleared" | "Summoned")?,
	outcomeTime: number,
	audioLoop: Audio.Loop?,
	shakeRenderKeyRestore: string,
	shakeRenderKeyApply: string,
	lastAppliedShake: CFrame?,
	shakeIntensity: number,
	summonShakeUntil: number,
	destroyed: boolean,
}, WallRitualClient))

local SIGIL_RES = 256
local SIGIL_BYTES = SIGIL_RES * SIGIL_RES * 4
local INTRO_DURATION = 0.85
local CLEARED_HOLD_SECONDS = 1.25
local SUMMONED_FLASH_SECONDS = 0.28
local SUMMONED_TOTAL_SECONDS = 1.25
local SPARK_CELLS_PER_DELTA = 4
local WORLD_TRAIL_FADE_SECONDS = 0.14
local WORLD_TRAIL_MAX_JUMP = 1.05
local HIGH_DANGER_SHAKE_RANGE = 42
local EYE_CORE_RADIUS = 0.28
local SCORCH_MAX_RADIUS = 0.96

local LIGHT_LOW_COLOR = Color3.fromRGB(165, 16, 22)
local LIGHT_MID_COLOR = Color3.fromRGB(205, 22, 28)
local LIGHT_HIGH_COLOR = Color3.fromRGB(235, 36, 36)
local TEXT_BASE_COLOR = Color3.fromRGB(220, 42, 46)
local TEXT_MID_COLOR = Color3.fromRGB(248, 62, 62)
local TEXT_HIGH_COLOR = Color3.fromRGB(255, 215, 210)
local CLEARED_COLOR = Color3.fromRGB(130, 240, 255)
local SUMMONED_COLOR = Color3.fromRGB(255, 58, 56)

local BRUSH_STYLE_LOCAL: Config.RuneTotemBrush = {
	color = Color3.fromRGB(115, 225, 255),
	pulseIntensity = 1.15,
	pulseSeconds = 0.16,
}

local BRUSH_STYLE_REMOTE: Config.RuneTotemBrush = {
	color = Color3.fromRGB(255, 195, 95),
	pulseIntensity = 0.9,
	pulseSeconds = 0.16,
}

local realCachesByKey: { [string]: ActivePixelCache } = {}
local fallbackCachesByKey: { [string]: ActivePixelCache } = {}
local sourceLoadStartedByKey: { [string]: boolean } = {}
local sourceLoadFailedAtByKey: { [string]: number } = {}
local instanceSerial = 0

local function GetActiveSigil(self: View): WallRitualPatternData.SigilTopology
	local tpl = self.template
	if tpl and tpl.sigil then
		return tpl.sigil
	end
	return WallRitualSigilData
end

local function MakeTemplateCacheKey(template: WallRitualPatternData.Template, sigil: WallRitualPatternData.SigilTopology): string
	return template.id .. "|" .. sigil.TextureUri
end

local function GetBrushRadiusUV(self: View): number
	local tpl = self.template
	if tpl and tpl.tuning and tpl.tuning.brushRadiusUV then
		return tpl.tuning.brushRadiusUV
	end
	return Config.Horror.WallRitual.BrushRadiusUV
end

local function FindWallModel(wallId: string): Model?
	local district = workspace:FindFirstChild("NeonContractDistrict")
	local markers = if district then district:FindFirstChild("HorrorMarkers") else nil
	local events = if markers then markers:FindFirstChild("Events") else nil
	local walls = if events then events:FindFirstChild("RitualWalls") else nil
	local wall = if walls then walls:FindFirstChild(wallId) else nil
	return if wall and wall:IsA("Model") then wall else nil
end

local function BuildPixelCacheFromBuffer(
	rgbaBuf: buffer,
	isRealTexture: boolean,
	sigil: WallRitualPatternData.SigilTopology
): ActivePixelCache
	local spreadGridSize = sigil.GridSize
	local spreadMap = sigil.SpreadMap
	local microGridSize = sigil.MicroGridSize
	local microMap = sigil.MicroMap

	local offsets: { number } = {}
	local cellIds: { number } = {}
	local localOrders: { number } = {}
	local radialDists: { number } = {}
	local coreWeights: { number } = {}
	local srcA: { number } = {}
	local count = 0

	local scorchOffsets: { number } = {}
	local scorchAlphas: { number } = {}
	local scorchCount = 0

	for y = 0, SIGIL_RES - 1 do
		local gy = math.clamp(math.floor((y + 0.5) * microGridSize / SIGIL_RES), 0, microGridSize - 1)
		local sgy = math.clamp(math.floor((y + 0.5) * spreadGridSize / SIGIL_RES), 0, spreadGridSize - 1)
		local rowOff = y * SIGIL_RES
		local microRow = gy * microGridSize
		local spreadRow = sgy * spreadGridSize
		local dy = (y + 0.5) / SIGIL_RES - 0.5
		for x = 0, SIGIL_RES - 1 do
			local off = (rowOff + x) * 4
			local dx = (x + 0.5) / SIGIL_RES - 0.5
			local radial = math.clamp(math.sqrt(dx * dx + dy * dy) / 0.5, 0, 1.5)
			local a = buffer.readu8(rgbaBuf, off + 3)

			local mid = 0
			if a > 6 then
				local gx = math.clamp(math.floor((x + 0.5) * microGridSize / SIGIL_RES), 0, microGridSize - 1)
				mid = buffer.readu16(microMap, (microRow + gx) * 2)
				if mid == 0 then
					for oy = -1, 1 do
						local ny = gy + oy
						if ny >= 0 and ny < microGridSize then
							for ox = -1, 1 do
								local nx = gx + ox
								if nx >= 0 and nx < microGridSize then
									local neighborMid = buffer.readu16(microMap, (ny * microGridSize + nx) * 2)
									if neighborMid > 0 then
										mid = neighborMid
										break
									end
								end
							end
						end
						if mid > 0 then
							break
						end
					end
				end
				if mid > 0 then
					count += 1
					local sgx = math.clamp(math.floor((x + 0.5) * spreadGridSize / SIGIL_RES), 0, spreadGridSize - 1)
					local sg = buffer.readu8(rgbaBuf, off + 1)
					local sb = buffer.readu8(rgbaBuf, off + 2)
					offsets[count] = off
					cellIds[count] = mid
					localOrders[count] = buffer.readu8(spreadMap, spreadRow + sgx) / 255
					radialDists[count] = math.min(1, radial)
					coreWeights[count] = math.clamp((sg + sb) / 420, 0, 1)
					srcA[count] = a
				end
			end

			if mid == 0 and radial <= SCORCH_MAX_RADIUS then
				local ang = math.atan2(dy, dx)
				local organic = 0.88 + 0.12 * math.sin(ang * 7 + radial * 14) * math.cos(ang * 5 - radial * 9)
				local edgeT = math.clamp((SCORCH_MAX_RADIUS - radial) / (SCORCH_MAX_RADIUS - 0.68), 0, 1)
				local feather = edgeT * edgeT * (3 - 2 * edgeT)
				local sAlpha = feather * 0.72 * organic
				if sAlpha > 0.015 then
					scorchCount += 1
					scorchOffsets[scorchCount] = off
					scorchAlphas[scorchCount] = sAlpha
				end
			end
		end
	end

	return {
		count = count,
		offsets = offsets,
		cellIds = cellIds,
		localOrders = localOrders,
		radialDists = radialDists,
		coreWeights = coreWeights,
		srcA = srcA,
		scorchCount = scorchCount,
		scorchOffsets = scorchOffsets,
		scorchAlphas = scorchAlphas,
		isRealTexture = isRealTexture,
	}
end

local function GetFallbackPixelCache(
	cacheKey: string,
	sigil: WallRitualPatternData.SigilTopology
): ActivePixelCache
	local cached = fallbackCachesByKey[cacheKey]
	if cached then
		return cached
	end
	local buf = buffer.create(SIGIL_BYTES)
	local microGridSize = sigil.MicroGridSize
	local microMap = sigil.MicroMap
	for y = 0, SIGIL_RES - 1 do
		local gy = math.clamp(math.floor((y + 0.5) * microGridSize / SIGIL_RES), 0, microGridSize - 1)
		local rowOff = y * SIGIL_RES
		local gridRow = gy * microGridSize
		for x = 0, SIGIL_RES - 1 do
			local gx = math.clamp(math.floor((x + 0.5) * microGridSize / SIGIL_RES), 0, microGridSize - 1)
			local mid = buffer.readu16(microMap, (gridRow + gx) * 2)
			if mid > 0 then
				local off = (rowOff + x) * 4
				buffer.writeu8(buf, off, 235)
				buffer.writeu8(buf, off + 1, 36)
				buffer.writeu8(buf, off + 2, 36)
				buffer.writeu8(buf, off + 3, 225)
			end
		end
	end
	local built = BuildPixelCacheFromBuffer(buf, false, sigil)
	fallbackCachesByKey[cacheKey] = built
	return built
end

local function DownsampleRGBA(raw: buffer, srcW: number, srcH: number, dstSize: number): buffer
	if srcW == dstSize and srcH == dstSize then
		return raw
	end
	local out = buffer.create(dstSize * dstSize * 4)
	for dy = 0, dstSize - 1 do
		local sy0 = math.floor(dy * srcH / dstSize)
		local sy1 = math.max(sy0 + 1, math.floor((dy + 1) * srcH / dstSize))
		for dx = 0, dstSize - 1 do
			local sx0 = math.floor(dx * srcW / dstSize)
			local sx1 = math.max(sx0 + 1, math.floor((dx + 1) * srcW / dstSize))
			local sumR, sumG, sumB, sumA = 0, 0, 0, 0
			local weightSum = 0
			local totalSamples = 0
			for sy = sy0, sy1 - 1 do
				local row = sy * srcW
				for sx = sx0, sx1 - 1 do
					local off = (row + sx) * 4
					local a = buffer.readu8(raw, off + 3)
					sumA += a
					if a > 0 then
						sumR += buffer.readu8(raw, off) * a
						sumG += buffer.readu8(raw, off + 1) * a
						sumB += buffer.readu8(raw, off + 2) * a
						weightSum += a
					end
					totalSamples += 1
				end
			end
			local outOff = (dy * dstSize + dx) * 4
			local avgA = math.clamp(math.floor(sumA / math.max(1, totalSamples) + 0.5), 0, 255)
			if avgA > 0 and weightSum > 0 then
				buffer.writeu8(out, outOff, math.clamp(math.floor(sumR / weightSum + 0.5), 0, 255))
				buffer.writeu8(out, outOff + 1, math.clamp(math.floor(sumG / weightSum + 0.5), 0, 255))
				buffer.writeu8(out, outOff + 2, math.clamp(math.floor(sumB / weightSum + 0.5), 0, 255))
			else
				buffer.writeu8(out, outOff, 0)
				buffer.writeu8(out, outOff + 1, 0)
				buffer.writeu8(out, outOff + 2, 0)
			end
			buffer.writeu8(out, outOff + 3, avgA)
		end
	end
	return out
end

local function EnsureSourceTextureRequested(
	cacheKey: string,
	sigil: WallRitualPatternData.SigilTopology
): ()
	if realCachesByKey[cacheKey] or sourceLoadStartedByKey[cacheKey] then
		return
	end
	if os.clock() < (sourceLoadFailedAtByKey[cacheKey] or 0) then
		return
	end
	local uri = sigil.TextureUri
	if uri == "" then
		return
	end
	sourceLoadStartedByKey[cacheKey] = true
	task.spawn(function(): ()
		local ok, img = pcall(function(): EditableImage
			return AssetService:CreateEditableImageAsync(Content.fromUri(uri))
		end)
		if ok and img then
			local raw = img:ReadPixelsBuffer(Vector2.zero, img.Size)
			local w, h = img.Size.X, img.Size.Y
			img:Destroy()
			local scaled = DownsampleRGBA(raw, w, h, SIGIL_RES)
			realCachesByKey[cacheKey] = BuildPixelCacheFromBuffer(scaled, true, sigil)
		else
			sourceLoadFailedAtByKey[cacheKey] = os.clock() + 4
		end
		sourceLoadStartedByKey[cacheKey] = nil
	end)
end

local function HideDescendant(self: View, desc: Instance): ()
	if desc:IsA("BasePart") then
		if self.hiddenParts[desc] == nil then
			self.hiddenParts[desc] = desc.LocalTransparencyModifier
		end
		desc.LocalTransparencyModifier = 1
	elseif desc:IsA("Decal") then
		if self.hiddenDecals[desc] == nil then
			self.hiddenDecals[desc] = desc.Transparency
		end
		desc.Transparency = 1
	elseif desc:IsA("Texture") then
		if self.hiddenTextures[desc] == nil then
			self.hiddenTextures[desc] = desc.Transparency
		end
		desc.Transparency = 1
	elseif desc:IsA("BillboardGui") or desc:IsA("SurfaceGui") then
		local gui: LayerCollector = desc
		if self.hiddenGuis[gui] == nil then
			self.hiddenGuis[gui] = gui.Enabled
		end
		gui.Enabled = false
	end
end

local function HideCharacterModel(self: View, char: Model): ()
	for _, desc in char:GetDescendants() do
		HideDescendant(self, desc)
	end
	if self.locked then
		table.insert(self.hidePlayerConns, char.DescendantAdded:Connect(function(desc: Instance): ()
			if self.locked then
				HideDescendant(self, desc)
			end
		end))
	end
end

local function WatchAndHidePlayer(self: View, player: Player): ()
	if player.Character then
		HideCharacterModel(self, player.Character)
	end
	table.insert(self.hidePlayerConns, player.CharacterAdded:Connect(function(char: Model): ()
		if self.locked then
			HideCharacterModel(self, char)
		end
	end))
end

local function HideAllPlayers(self: View): ()
	for _, conn in self.hidePlayerConns do
		conn:Disconnect()
	end
	table.clear(self.hidePlayerConns)

	for _, player in Players:GetPlayers() do
		WatchAndHidePlayer(self, player)
	end
	table.insert(self.hidePlayerConns, Players.PlayerAdded:Connect(function(player: Player): ()
		if self.locked then
			WatchAndHidePlayer(self, player)
		end
	end))
end

local function RestoreAllPlayers(self: View): ()
	for _, conn in self.hidePlayerConns do
		conn:Disconnect()
	end
	table.clear(self.hidePlayerConns)

	for part, old in self.hiddenParts do
		if part.Parent then
			part.LocalTransparencyModifier = old
		end
	end
	table.clear(self.hiddenParts)

	for decal, old in self.hiddenDecals do
		if decal.Parent then
			decal.Transparency = old
		end
	end
	table.clear(self.hiddenDecals)

	for tex, old in self.hiddenTextures do
		if tex.Parent then
			tex.Transparency = old
		end
	end
	table.clear(self.hiddenTextures)

	for gui, old in self.hiddenGuis do
		if gui.Parent then
			gui.Enabled = old
		end
	end
	table.clear(self.hiddenGuis)
end

local function UVToWorld(surface: BasePart, u: number, v: number): (Vector3, Vector3)
	local localX = (0.5 - u) * surface.Size.X
	local localY = (0.5 - v) * surface.Size.Y
	local localZ = -surface.Size.Z * 0.5
	local worldPos = surface.CFrame:PointToWorldSpace(Vector3.new(localX, localY, localZ))
	return worldPos, surface.CFrame.LookVector
end

local function ScreenToSurfaceUV(surface: BasePart, screenPos: Vector2): (number?, number?, Vector3?)
	local cam = workspace.CurrentCamera
	if not cam then
		return nil, nil, nil
	end
	local ray = cam:ViewportPointToRay(screenPos.X, screenPos.Y)
	-- 与平面求交，避免远端物体遮挡墙面投影
	local normal = surface.CFrame.LookVector
	local denom = ray.Direction:Dot(normal)
	if math.abs(denom) < 1e-4 then
		return nil, nil, nil
	end
	local planePoint = surface.Position + normal * (surface.Size.Z * 0.5)
	local t = (planePoint - ray.Origin):Dot(normal) / denom
	if t <= 0 or t > 60 then
		return nil, nil, nil
	end
	local hitPos = ray.Origin + ray.Direction * t
	local localPt = surface.CFrame:PointToObjectSpace(hitPos)
	local u = 0.5 - (localPt.X / math.max(0.01, surface.Size.X))
	local v = 0.5 - (localPt.Y / math.max(0.01, surface.Size.Y))
	if u < 0 or u > 1 or v < 0 or v > 1 then
		return nil, nil, nil
	end
	return u, v, hitPos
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
		att0.Name = "WallRitualBrushTrailA"
		att0.Parent = terrain
		local att1 = Instance.new("Attachment")
		att1.Name = "WallRitualBrushTrailB"
		att1.Parent = terrain
		local trail = Instance.new("Trail")
		trail.Name = "WallRitualBrushWorldTrail"
		trail.Attachment0 = att0
		trail.Attachment1 = att1
		trail.Enabled = false
		trail.FaceCamera = true
		trail.LightEmission = 1
		trail.Lifetime = 0.24
		trail.MinLength = 0.04
		trail.Color = ColorSequence.new({
			ColorSequenceKeypoint.new(0, Color3.fromRGB(235, 252, 255)),
			ColorSequenceKeypoint.new(0.45, Color3.fromRGB(95, 215, 255)),
			ColorSequenceKeypoint.new(1, Color3.fromRGB(45, 130, 255)),
		})
		trail.Transparency = NumberSequence.new({
			NumberSequenceKeypoint.new(0, 0.06),
			NumberSequenceKeypoint.new(0.65, 0.45),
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

local function HideWorldTrail(self: View): ()
	local wt = self.worldTrail
	if wt then
		wt.trail.Enabled = false
		wt.lastPos = nil
	end
end

local function DestroyWorldTrail(self: View): ()
	local wt = self.worldTrail
	if wt then
		self.worldTrail = nil
		wt.trail:Destroy()
		wt.att0:Destroy()
		wt.att1:Destroy()
	end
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
		or (worldPos - (wt.lastPos :: Vector3)).Magnitude > WORLD_TRAIL_MAX_JUMP
		or now - wt.lastTime > WORLD_TRAIL_FADE_SECONDS
	if needClear then
		pcall(function(): ()
			wt.trail:Clear()
		end)
	end
	local n = if normal and normal.Magnitude > 1e-4 then normal.Unit else Vector3.zAxis
	local lifted = worldPos + n * 0.06
	local ref = if math.abs(n.Y) < 0.9 then Vector3.yAxis else Vector3.xAxis
	local side = n:Cross(ref).Unit * 0.075
	wt.att0.WorldPosition = lifted + side
	wt.att1.WorldPosition = lifted - side
	wt.trail.Enabled = true
	wt.lastPos = worldPos
	wt.lastTime = now
end

local function StepWorldTrail(self: View): ()
	local wt = self.worldTrail
	if not wt or not wt.lastPos then
		return
	end
	if os.clock() - wt.lastTime > WORLD_TRAIL_FADE_SECONDS then
		wt.trail.Enabled = false
		wt.lastPos = nil
	end
end

local function RestoreCameraShake(self: View): ()
	local applied = self.lastAppliedShake
	if not applied then
		return
	end
	local cam = workspace.CurrentCamera
	if cam then
		cam.CFrame = cam.CFrame * applied:Inverse()
	end
	self.lastAppliedShake = nil
end

local function ApplyCameraShake(self: View): ()
	if self.destroyed then
		return
	end
	local intensity = self.shakeIntensity
	if intensity <= 1e-4 then
		return
	end
	local cam = workspace.CurrentCamera
	if not cam then
		return
	end
	local t = os.clock()
	local dx = math.sin(t * 47.3) * 0.6 + math.cos(t * 73.1) * 0.4
	local dy = math.cos(t * 53.7) * 0.6 + math.sin(t * 68.9) * 0.4
	local rz = math.sin(t * 41.2) * 0.45
	local amp = if self.locked then 0.03 else 0.085
	local rotAmp = if self.locked then 0.16 else 0.42
	local offset = CFrame.new(dx * amp * intensity, dy * amp * intensity, 0)
		* CFrame.Angles(0, 0, math.rad(rz * rotAmp * intensity))
	cam.CFrame = cam.CFrame * offset
	self.lastAppliedShake = offset
end

-- 双峰心跳波形：主搏 + 紧随次搏 + 短暂静息，营造心脏逼近搏动感
local function SampleHeartbeat(phase: number): number
	local f = phase % 1
	local b1 = math.exp(-((f - 0.14) / 0.065) ^ 2)
	local b2 = math.exp(-((f - 0.32) / 0.075) ^ 2) * 0.68
	return math.clamp(math.max(b1, b2), 0, 1)
end

local function RefreshPercentText(self: View): ()
	if not self.percentLabel then
		return
	end
	if self.outcome == "Cleared" then
		self.percentLabel.Text = "0% ✓"
		self.percentLabel.TextColor3 = CLEARED_COLOR
		return
	elseif self.outcome == "Summoned" then
		self.percentLabel.Text = "100% ⚠"
		self.percentLabel.TextColor3 = SUMMONED_COLOR
		return
	end
	local p = self.progress
	local pct = math.clamp(math.round(p * 100), 1, 99)
	self.percentLabel.Text = string.format("%d%%", pct)
	local heart = SampleHeartbeat(self.heartbeatPhase)
	if p >= Config.Horror.WallRitual.HighDangerThreshold then
		self.percentLabel.TextColor3 = TEXT_MID_COLOR:Lerp(TEXT_HIGH_COLOR, heart * 0.72)
	elseif p >= 0.50 then
		self.percentLabel.TextColor3 = TEXT_BASE_COLOR:Lerp(TEXT_MID_COLOR, heart * 0.85)
	else
		self.percentLabel.TextColor3 = TEXT_BASE_COLOR
	end
end

local function SyncWorldSpaceVfx(self: View): ()
	local light = self.glowLight
	local mist = self.ambientMist
	local ember = self.emberRise
	local pulse = self.dangerPulse

	if self.outcome == "Cleared" then
		local fade = math.clamp(1 - self.outcomeTime / CLEARED_HOLD_SECONDS, 0, 1)
		if light then
			light.Color = CLEARED_COLOR
			light.Brightness = 1.8 * fade
			light.Range = 11 * fade + 3
		end
		if mist then mist.Rate = 0 end
		if ember then ember.Rate = 0 end
		return
	elseif self.outcome == "Summoned" then
		local flash = if self.outcomeTime <= SUMMONED_FLASH_SECONDS
			then 1
			else math.clamp(1 - (self.outcomeTime - SUMMONED_FLASH_SECONDS) / (SUMMONED_TOTAL_SECONDS - SUMMONED_FLASH_SECONDS), 0, 1)
		if light then
			light.Color = if self.outcomeTime <= SUMMONED_FLASH_SECONDS
				then Color3.fromRGB(255, 195, 190)
				else SUMMONED_COLOR
			light.Brightness = 3.6 * flash
			light.Range = 18 * flash + 4
		end
		if mist then mist.Rate = 32 * flash end
		if ember then ember.Rate = 48 * flash end
		return
	end

	local p = self.progress
	local highThreshold = Config.Horror.WallRitual.HighDangerThreshold
	local introScale = math.clamp(self.introTime / INTRO_DURATION, 0, 1)
	local heart = SampleHeartbeat(self.heartbeatPhase)

	if p >= highThreshold then
		local alpha = math.clamp((p - highThreshold) / math.max(0.01, 1 - highThreshold), 0, 1)
		if light then
			light.Color = LIGHT_MID_COLOR:Lerp(LIGHT_HIGH_COLOR, heart * 0.65)
			light.Brightness = (1.75 + alpha * 0.45 + heart * 0.55) * introScale
			light.Range = 13 + alpha * 2 + heart * 1.2
		end
		if mist then mist.Rate = 28 + alpha * 14 end
		if ember then ember.Rate = 28 + alpha * 20 end
		if pulse and os.clock() - self.lastPulseBurstAt >= 0.65 then
			self.lastPulseBurstAt = os.clock()
			pulse:Emit(1)
		end
	elseif p >= 0.50 then
		local alpha = math.clamp((p - 0.50) / math.max(0.01, highThreshold - 0.50), 0, 1)
		if light then
			light.Color = LIGHT_LOW_COLOR:Lerp(LIGHT_MID_COLOR, alpha * 0.65 + heart * 0.25)
			light.Brightness = (1.15 + alpha * 0.60 + heart * 0.30) * introScale
			light.Range = 10.5 + alpha * 2.5 + heart * 0.6
		end
		if mist then mist.Rate = 18 + alpha * 10 end
		if ember then ember.Rate = 16 + alpha * 12 end
		if pulse and os.clock() - self.lastPulseBurstAt >= 1.60 then
			self.lastPulseBurstAt = os.clock()
			pulse:Emit(1)
		end
	else
		local alpha = math.clamp(p / 0.50, 0, 1)
		if light then
			light.Color = LIGHT_LOW_COLOR
			light.Brightness = (0.70 + alpha * 0.45 + heart * 0.12) * introScale
			light.Range = 8 + alpha * 2.5
		end
		if mist then mist.Rate = (10 + alpha * 8) * introScale end
		if ember then ember.Rate = (8 + alpha * 8) * introScale end
	end
end

local function RenderSigilPixels(self: View): ()
	local img = self.editableImage
	local buf = self.pixelBuffer
	local cache = self.pixelCache
	if not img or not buf or not cache then
		return
	end

	local count = cache.count
	local offsets = cache.offsets
	local cellIds = cache.cellIds
	local localOrders = cache.localOrders
	local radialDists = cache.radialDists
	local coreWeights = cache.coreWeights
	local srcA = cache.srcA

	local scorchCount = cache.scorchCount
	local scorchOffsets = cache.scorchOffsets
	local scorchAlphas = cache.scorchAlphas

	local introProgress = math.clamp(self.introTime / INTRO_DURATION, 0, 1)
	local p = self.progress
	local highThreshold = Config.Horror.WallRitual.HighDangerThreshold
	local midStage = if p >= 0.50 then math.clamp((p - 0.50) / 0.30, 0, 1) else 0
	local highStage = if p >= highThreshold then math.clamp((p - highThreshold) / math.max(0.01, 1 - highThreshold), 0, 1) else 0
	local heart = SampleHeartbeat(self.heartbeatPhase)

	local outcome = self.outcome
	local outcomeTime = self.outcomeTime
	local cellCharge = self.cellCharge
	local cellPurify = self.cellPurify
	local isResidueHint = not outcome and p > 0 and p <= Config.Horror.WallRitual.ResidueHintThreshold
	local residueFlash = if isResidueHint then (0.5 + 0.5 * math.sin(self.pulseTime * 14)) else 0

	local visual = if self.template then self.template.visual else nil
	local glowR = if visual then visual.glowColor.R * 255 else 232
	local glowG = if visual then visual.glowColor.G * 255 else 14
	local glowB = if visual then visual.glowColor.B * 255 else 18
	local coreR = if visual then visual.coreColor.R * 255 else 255
	local coreG = if visual then visual.coreColor.G * 255 else 220
	local coreB = if visual then visual.coreColor.B * 255 else 210
	local scorchR = if visual then visual.scorchColor.R * 255 else 10
	local scorchG = if visual then visual.scorchColor.G * 255 else 2
	local scorchB = if visual then visual.scorchColor.B * 255 else 4

	if outcome == "Cleared" then
		local waveR = math.clamp(outcomeTime / 0.72, 0, 1.25)
		local globalFade = math.clamp(1 - math.max(0, outcomeTime - 0.45) / (CLEARED_HOLD_SECONDS - 0.45), 0, 1)
		for i = 1, scorchCount do
			local off = scorchOffsets[i]
			buffer.writeu8(buf, off, math.clamp(math.floor(scorchR + 0.5), 0, 255))
			buffer.writeu8(buf, off + 1, math.clamp(math.floor(scorchG + 2 + 0.5), 0, 255))
			buffer.writeu8(buf, off + 2, math.clamp(math.floor(scorchB + 4 + 0.5), 0, 255))
			buffer.writeu8(buf, off + 3, math.clamp(math.floor(scorchAlphas[i] * 255 * globalFade + 0.5), 0, 255))
		end
		for i = 1, count do
			local off = offsets[i]
			local dist = radialDists[i]
			local aBase = srcA[i]
			local swept = math.clamp((waveR - dist) / 0.16, 0, 1)
			local ring = math.exp(-((dist - waveR) / 0.085) ^ 2)
			local cw = coreWeights[i]
			local r0 = 195 + 60 * cw
			local g0 = 28 + 110 * (cw * cw)
			local b0 = 28 + 95 * (cw * cw)
			local r = r0 + (115 - r0) * swept + 140 * ring
			local g = g0 + (235 - g0) * swept + 245 * ring
			local b = b0 + (255 - b0) * swept + 255 * ring
			local outA = aBase * globalFade * (1 - swept * 0.45 + ring * 0.5)
			buffer.writeu8(buf, off, math.clamp(math.floor(r + 0.5), 0, 255))
			buffer.writeu8(buf, off + 1, math.clamp(math.floor(g + 0.5), 0, 255))
			buffer.writeu8(buf, off + 2, math.clamp(math.floor(b + 0.5), 0, 255))
			buffer.writeu8(buf, off + 3, math.clamp(math.floor(outA + 0.5), 0, 255))
		end
	elseif outcome == "Summoned" then
		local flashBoost = if outcomeTime <= SUMMONED_FLASH_SECONDS
			then math.sin((outcomeTime / SUMMONED_FLASH_SECONDS) * math.pi)
			else 0
		local fadeOut = if outcomeTime <= SUMMONED_FLASH_SECONDS
			then 1
			else math.clamp(1 - (outcomeTime - SUMMONED_FLASH_SECONDS) / (SUMMONED_TOTAL_SECONDS - SUMMONED_FLASH_SECONDS), 0, 1)
		for i = 1, scorchCount do
			local off = scorchOffsets[i]
			buffer.writeu8(buf, off, math.floor(14 + 48 * flashBoost))
			buffer.writeu8(buf, off + 1, 2)
			buffer.writeu8(buf, off + 2, 4)
			buffer.writeu8(buf, off + 3, math.clamp(math.floor(scorchAlphas[i] * 255 * fadeOut + 0.5), 0, 255))
		end
		for i = 1, count do
			local off = offsets[i]
			local cw = coreWeights[i]
			local a0 = srcA[i]
			local r = 255
			local g = math.min(255, 22 + 95 * cw + 175 * flashBoost)
			local b = math.min(255, 24 + 85 * cw + 170 * flashBoost)
			local a = a0 * fadeOut
			buffer.writeu8(buf, off, math.clamp(math.floor(r + 0.5), 0, 255))
			buffer.writeu8(buf, off + 1, math.clamp(math.floor(g + 0.5), 0, 255))
			buffer.writeu8(buf, off + 2, math.clamp(math.floor(b + 0.5), 0, 255))
			buffer.writeu8(buf, off + 3, math.clamp(math.floor(a + 0.5), 0, 255))
		end
	else
		-- 1. 暗黑烧灼焦痕底衬：压暗背后红砖与反光纸片，让法阵轮廓清晰立体
		local scorchHeatR = math.clamp(math.floor(scorchR + 10 * p + 12 * highStage * heart + 0.5), 0, 255)
		local scorchHeatG = math.clamp(math.floor(scorchG + 0.5), 0, 255)
		local scorchHeatB = math.clamp(math.floor(scorchB + 0.5), 0, 255)
		local scorchAlphaMul = introProgress * (0.86 + 0.14 * p) * 255
		for i = 1, scorchCount do
			local off = scorchOffsets[i]
			buffer.writeu8(buf, off, scorchHeatR)
			buffer.writeu8(buf, off + 1, scorchHeatG)
			buffer.writeu8(buf, off + 2, scorchHeatB)
			buffer.writeu8(buf, off + 3, math.clamp(math.floor(scorchAlphas[i] * scorchAlphaMul + 0.5), 0, 255))
		end

		-- 2. 主纹路：血黑高对比 + 多裂隙平滑充能 + 中央恶魔之眼心跳脉动
		for i = 1, count do
			local off = offsets[i]
			local cid = cellIds[i]
			local order = localOrders[i]
			local dist = radialDists[i]
			local cw = coreWeights[i]

			local introMask = if introProgress >= 1
				then 1
				else math.clamp((introProgress * 1.25 - dist * 0.72) / 0.28, 0, 1)

			local sa = srcA[i]
			local charge = cellCharge[cid] or 0
			local purify = cellPurify[cid] or 0

			-- 未点亮底纹：低饱和静止冷暗灰石刻暗痕（滤掉外发光晕，完全不红、不发光，轮廓清晰）
			local coreMask = math.clamp((sa - 105) / 110, 0, 1)
			local baseR = 56 + 34 * cw
			local baseG = 58 + 34 * cw
			local baseB = 68 + 38 * cw
			local baseA = coreMask * 165

			local r, g, b, a = baseR, baseG, baseB, baseA

			if charge > 0.002 then
				local litAmt = math.clamp((charge * 1.20 - order) / 0.20, 0, 1)
				local frontGlow = if charge < 0.98
					then math.exp(-((order - charge) / 0.12) ^ 2) * 0.85
					else 0

				-- 中央恶魔之眼与核心裂隙心跳脉动权重（仅作用在已点亮区域）
				local eyeFactor = if dist <= EYE_CORE_RADIUS then (1 - dist / EYE_CORE_RADIUS) else 0
				local eyeBeat = eyeFactor * heart * (0.35 + 0.65 * p)

				-- 已点亮腐化：释放完整外发光晕，高饱和主干 + 明亮炽白中心线脊
				local spine = cw * cw
				local litR = glowR + (coreR - glowR) * (0.65 * spine + 0.1 * cw)
				local litG = glowG + (coreG - glowG) * (0.65 * spine) + 32 * midStage * spine + 105 * highStage * heart * spine
				local litB = glowB + (coreB - glowB) * (0.60 * spine) + 26 * midStage * spine + 100 * highStage * heart * spine

				if eyeBeat > 0.01 then
					litR = math.min(255, litR + 25 * eyeBeat)
					litG = math.min(255, litG + 95 * eyeBeat * spine)
					litB = math.min(255, litB + 85 * eyeBeat * spine)
				end

				-- 燃烧前沿炽亮光头
				litR = litR + (math.max(255, coreR) - litR) * frontGlow
				litG = litG + (coreG - litG) * (frontGlow * (0.50 + 0.50 * cw))
				litB = litB + (coreB - litB) * (frontGlow * (0.45 + 0.55 * cw))

				-- 尾段残留亮点引导（<= 5%）：剩余极少腐化微格高频耀眼闪烁，方便定位最后残余
				if isResidueHint then
					local boost = 0.35 + 0.65 * residueFlash
					litR = 255
					litG = math.min(255, litG + (248 - litG) * boost)
					litB = math.min(255, litB + (228 - litB) * boost)
				end

				r = baseR + (litR - baseR) * litAmt
				g = baseG + (litG - baseG) * litAmt
				b = baseB + (litB - baseB) * litAmt
				a = baseA + (sa - baseA) * litAmt
			end

			if purify > 0.002 then
				local pFactor = purify * 0.88
				r = r + (115 - r) * pFactor
				g = g + (232 - g) * pFactor
				b = b + (255 - b) * pFactor
				a = math.max(a, sa * math.min(1, 0.88 + purify * 0.12))
			end

			a *= introMask
			buffer.writeu8(buf, off, math.clamp(math.floor(r + 0.5), 0, 255))
			buffer.writeu8(buf, off + 1, math.clamp(math.floor(g + 0.5), 0, 255))
			buffer.writeu8(buf, off + 2, math.clamp(math.floor(b + 0.5), 0, 255))
			buffer.writeu8(buf, off + 3, math.clamp(math.floor(a + 0.5), 0, 255))
		end
	end

	pcall(function(): ()
		img:WritePixelsBuffer(Vector2.zero, Vector2.new(SIGIL_RES, SIGIL_RES), buf)
	end)
end

local function ClearWallVisual(self: View): ()
	self.audioLoop = Audio.SyncLoop(self.audioLoop, nil)
	HideWorldTrail(self)
	self.shakeIntensity = 0
	self.summonShakeUntil = 0
	RestoreCameraShake(self)
	RestoreAllPlayers(self)
	if self.prompt then
		TranslationTool.RemoveCustomAutoLocalizeGui(self.prompt)
		self.prompt:Destroy()
		self.prompt = nil
	end
	if self.editableImage then
		self.editableImage:Destroy()
		self.editableImage = nil
	end
	if self.surfaceGui then
		self.surfaceGui:Destroy()
		self.surfaceGui = nil
	end
	if self.vfxPart then
		self.vfxPart:Destroy()
		self.vfxPart = nil
	end
	self.sigilImageLabel = nil
	self.pixelBuffer = nil
	self.pixelCache = nil
	self.cacheKey = nil
	self.glowLight = nil
	self.ambientMist = nil
	self.emberRise = nil
	self.dangerPulse = nil
	table.clear(self.cellFrames)
	table.clear(self.litCells)
	table.clear(self.pendingEraseDots)
	self.lastQueuedDot = nil
	for i = 1, #self.cellCharge do
		self.cellCharge[i] = 0
		self.cellPurify[i] = 0
	end
	for uid, entry in self.remoteBrushes do
		entry.controller:Destroy()
		self.remoteBrushes[uid] = nil
	end
	self.percentLabel = nil
	self.template = nil
	self.outcome = nil
	self.outcomeTime = 0
	self.introTime = 0
	self.heartbeatPhase = 0
	self.ritualId = nil
	self.wallId = nil
	self.wallModel = nil
	self.wallSurface = nil
	self.progress = 0
	self.textureNeedsRedraw = false
end

function WallRitualClient.new(ui: GameScreenGuiManager.Manager): View
	local defaultTpl = WallRitualPatternData.GetTemplate(nil)
	local defaultSigil = defaultTpl.sigil or WallRitualSigilData
	EnsureSourceTextureRequested(MakeTemplateCacheKey(defaultTpl, defaultSigil), defaultSigil)
	instanceSerial += 1
	local serial = instanceSerial
	local cellCharge = table.create(defaultSigil.MicroTotal, 0)
	local cellPurify = table.create(defaultSigil.MicroTotal, 0)
	local self = setmetatable({
		ui = ui,
		camera = PaintCamera.new(),
		localBrush = PaintBrush3DView.new("WallRitualLocalBrush", BRUSH_STYLE_LOCAL),
		remoteBrushes = {},
		ritualId = nil,
		wallId = nil,
		wallModel = nil,
		wallSurface = nil,
		surfaceGui = nil,
		sigilImageLabel = nil,
		editableImage = nil,
		pixelBuffer = nil,
		pixelCache = nil,
		cellFrames = {},
		percentLabel = nil,
		prompt = nil,
		vfxPart = nil,
		glowLight = nil,
		ambientMist = nil,
		emberRise = nil,
		dangerPulse = nil,
		worldTrail = nil,
		litCells = {},
		cellCharge = cellCharge,
		cellPurify = cellPurify,
		progress = 0,
		introTime = 0,
		heartbeatPhase = 0,
		lastPulseBurstAt = 0,
		textureNeedsRedraw = false,
		locked = false,
		drawing = false,
		activeTouch = nil,
		pointerScreen = nil,
		drawPointer = nil,
		sequence = 0,
		pendingEraseDots = {},
		lastQueuedDot = nil,
		lastEraseSentAt = 0,
		lastBrushSentAt = 0,
		hiddenParts = {},
		hiddenDecals = {},
		hiddenTextures = {},
		hiddenGuis = {},
		hidePlayerConns = {},
		pulseTime = 0,
		outcomeTime = 0,
		shakeRenderKeyRestore = "DemonShopWallRitualCamRestore_" .. tostring(serial),
		shakeRenderKeyApply = "DemonShopWallRitualCamApply_" .. tostring(serial),
		lastAppliedShake = nil,
		shakeIntensity = 0,
		summonShakeUntil = 0,
		destroyed = false,
	}, WallRitualClient)

	RunService:BindToRenderStep(self.shakeRenderKeyRestore, Enum.RenderPriority.Camera.Value - 2, function(): ()
		RestoreCameraShake(self)
	end)
	RunService:BindToRenderStep(self.shakeRenderKeyApply, Enum.RenderPriority.Last.Value - 1, function(): ()
		ApplyCameraShake(self)
	end)

	return self
end

local function EnsureWallSurface(self: View, ritualId: string, wallId: string, templateId: string?): ()
	if self.ritualId == ritualId and self.wallId == wallId and self.surfaceGui then
		return
	end
	ClearWallVisual(self)

	local wallModel = FindWallModel(wallId)
	if not wallModel then
		return
	end
	local surface = wallModel:FindFirstChild("WallSurface")
	if not surface or not surface:IsA("BasePart") then
		return
	end
	self.ritualId = ritualId
	self.wallId = wallId
	self.wallModel = wallModel
	self.wallSurface = surface
	local template = WallRitualPatternData.GetTemplate(templateId or wallModel:GetAttribute(WallRitualPatternData.AttributeName))
	self.template = template
	local sigil = GetActiveSigil(self)
	local cacheKey = MakeTemplateCacheKey(template, sigil)
	self.cacheKey = cacheKey
	EnsureSourceTextureRequested(cacheKey, sigil)
	for i = 1, sigil.MicroTotal do
		self.cellCharge[i] = self.cellCharge[i] or 0
		self.cellPurify[i] = self.cellPurify[i] or 0
	end

	local uiRoot = ReplicatedStorage:FindFirstChild("UI")
	local sgTemplate = if uiRoot then uiRoot:FindFirstChild("WallRitualSurfaceGui") else nil
	if sgTemplate and sgTemplate:IsA("SurfaceGui") then
		local sg = sgTemplate:Clone()
		sg.Adornee = surface
		sg.Parent = Players.LocalPlayer:WaitForChild("PlayerGui")
		self.surfaceGui = sg

		local rootFrame = sg:FindFirstChild("RootFrame")
		local cellsLayer = if rootFrame then rootFrame:FindFirstChild("GlowCellsLayer") else nil
		local sigilImg = if rootFrame then rootFrame:FindFirstChild("SigilImage") else nil
		local pct = if rootFrame then rootFrame:FindFirstChild("PercentText") else nil
		self.percentLabel = if pct and pct:IsA("TextLabel") then pct else nil
		local backdrop = if rootFrame then rootFrame:FindFirstChild("BackdropLayer") else nil
		if backdrop and backdrop:IsA("GuiObject") then
			backdrop.Visible = false
		end

		if sigilImg and sigilImg:IsA("ImageLabel") then
			self.sigilImageLabel = sigilImg
			if cellsLayer and cellsLayer:IsA("GuiObject") then
				cellsLayer.Visible = false
			end
			local okImg, editable = pcall(function(): EditableImage
				return AssetService:CreateEditableImage({ Size = Vector2.new(SIGIL_RES, SIGIL_RES) })
			end)
			if okImg and editable then
				self.editableImage = editable
				self.pixelBuffer = buffer.create(SIGIL_BYTES)
				self.pixelCache = realCachesByKey[cacheKey] or GetFallbackPixelCache(cacheKey, sigil)
				sigilImg.ImageContent = Content.fromObject(editable)
				sigilImg.Visible = true
			elseif sigil.TextureUri ~= "" then
				sigilImg.Image = sigil.TextureUri
				sigilImg.Visible = true
			end
		elseif cellsLayer then
			self.cellFrames = WallRitualPatternData.Render(cellsLayer, surface, template)
		end
	end

	local promptTpl = if uiRoot then uiRoot:FindFirstChild("WorldInteractionPrompt") else nil
	local prompt: ProximityPrompt = if promptTpl and promptTpl:IsA("ProximityPrompt")
		then promptTpl:Clone()
		else Instance.new("ProximityPrompt")
	prompt.Name = "WallRitualPrompt"
	prompt.AutoLocalize = false
	local actionEntry = GameTexts.Horror.HorrorWallPromptAction
	local objectEntry = GameTexts.Horror.HorrorWallPromptObject
	TranslationTool.CustomAutoLocalizeProximityPrompt(
		prompt,
		actionEntry.source,
		actionEntry.key,
		{},
		objectEntry.source,
		objectEntry.key,
		{}
	)
	prompt.HoldDuration = 0
	prompt.MaxActivationDistance = Config.Horror.WallRitual.InteractRange
	prompt.RequiresLineOfSight = false
	prompt.KeyboardKeyCode = Enum.KeyCode.E
	prompt.Enabled = not self.locked
	prompt.Parent = surface
	prompt.Triggered:Connect(function(): ()
		if self.ritualId == ritualId and not self.locked then
			HorrorNet.FireRequest({
				action = "EnterWallRitual",
				ritualId = ritualId,
			})
		end
	end)
	self.prompt = prompt

	local vfxTpl = ModelTemplates.FindEffectInstance("WallRitualVfx")
	if vfxTpl and vfxTpl:IsA("BasePart") then
		local vfx = vfxTpl:Clone()
		vfx.Name = "WallRitualVfxActive"
		vfx.CFrame = surface.CFrame * CFrame.new(0, 0, -0.4)
		vfx.Parent = workspace
		self.vfxPart = vfx

		local light = vfx:FindFirstChild("WallGlowLight")
		self.glowLight = if light and light:IsA("PointLight") then light else nil
		local mist = vfx:FindFirstChild("AmbientMist")
		self.ambientMist = if mist and mist:IsA("ParticleEmitter") then mist else nil
		local ember = vfx:FindFirstChild("EmberRise")
		self.emberRise = if ember and ember:IsA("ParticleEmitter") then ember else nil
		local pulse = vfx:FindFirstChild("DangerPulse")
		self.dangerPulse = if pulse and pulse:IsA("ParticleEmitter") then pulse else nil
	end

	self.introTime = 0
	self.textureNeedsRedraw = true
end

function WallRitualClient.ApplySnapshot(self: View, snap: HorrorTypes.WallRitualSnapshot?): ()
	if not snap or snap.state ~= "Active" then
		self:SetLocked(false)
		if not self.outcome then
			ClearWallVisual(self)
		end
		return
	end
	local isNew = self.ritualId ~= snap.ritualId
	EnsureWallSurface(self, snap.ritualId, snap.wallId, snap.templateId)
	table.clear(self.litCells)
	local sigil = GetActiveSigil(self)
	local total = sigil.MicroTotal
	local litCount = 0
	if snap.litBits then
		local unpacked = HorrorRules.UnpackLitBits(snap.litBits, total)
		for id in unpacked do
			self.litCells[id] = true
			litCount += 1
			if isNew then
				self.cellCharge[id] = 1
			end
		end
	else
		for _, id in snap.litIndices do
			self.litCells[id] = true
			litCount += 1
			if isNew then
				self.cellCharge[id] = 1
			end
		end
	end
	if isNew then
		local initThreshold = math.round(total * Config.Horror.WallRitual.InitialLitRatio) + 8
		if litCount > initThreshold then
			self.introTime = INTRO_DURATION
		end
	end
	self.progress = snap.progress
	self.textureNeedsRedraw = true
	RefreshPercentText(self)
end

function WallRitualClient.ApplyState(self: View, notice: HorrorTypes.HorrorNotify): ()
	local state = notice.ritualState
	if state == "Cleared" or state == "Summoned" then
		if not self.ritualId or notice.ritualId ~= self.ritualId or self.outcome then
			return
		end
		self:SetLocked(false)
		if notice.reason == "Reset" then
			ClearWallVisual(self)
			return
		end
		self.outcome = state
		self.outcomeTime = 0
		self.ritualId = nil
		if self.prompt then
			self.prompt.Enabled = false
		end
		for uid, entry in self.remoteBrushes do
			entry.controller:Destroy()
			self.remoteBrushes[uid] = nil
		end
		if state == "Summoned" then
			self.summonShakeUntil = os.clock() + 0.42
		end
		if self.vfxPart then
			local burst = self.vfxPart:FindFirstChild("SummonBurst")
			if burst and burst:IsA("ParticleEmitter") and state == "Summoned" then
				burst:Emit(28)
			end
			local pulse = self.dangerPulse
			if pulse and state == "Summoned" then
				pulse:Emit(2)
			end
		end
		RefreshPercentText(self)
		self.textureNeedsRedraw = true
		return
	elseif state ~= "Active" then
		return
	end
	if notice.ritualId and notice.wallId then
		EnsureWallSurface(self, notice.ritualId, notice.wallId, notice.templateId)
	end
	if notice.litBits then
		table.clear(self.litCells)
		local unpacked = HorrorRules.UnpackLitBits(notice.litBits, GetActiveSigil(self).MicroTotal)
		for id in unpacked do
			self.litCells[id] = true
		end
	elseif notice.litIndices then
		table.clear(self.litCells)
		for _, id in notice.litIndices do
			self.litCells[id] = true
		end
	end
	if notice.progress then
		self.progress = notice.progress
	end
	RefreshPercentText(self)
	self.textureNeedsRedraw = true
end

local function EmitEraseSparksForDots(self: View, dots: { HorrorTypes.WallRitualEraseDot }): ()
	local holder, surface = self.vfxPart, self.wallSurface
	local source = if holder then holder:FindFirstChild("BanishSparks") else nil
	if not holder or not surface or not source or not source:IsA("ParticleEmitter") then
		return
	end
	local step = math.max(1, math.floor(#dots / SPARK_CELLS_PER_DELTA))
	local emitted = 0
	for i = 1, #dots, step do
		if emitted >= SPARK_CELLS_PER_DELTA then
			break
		end
		local dot = dots[i]
		local uv = WallRitualPatternData.ToSurfaceUV(Vector2.new(dot.u, dot.v), surface.Size.X, surface.Size.Y)
		local position, normal = UVToWorld(surface, uv.X, uv.Y)
		local attachment = Instance.new("Attachment")
		attachment.Parent = holder
		attachment.WorldPosition = position + normal * 0.05
		local sparks = source:Clone()
		sparks.Color = ColorSequence.new(Color3.fromRGB(225, 251, 255), Color3.fromRGB(70, 175, 255))
		sparks.LightEmission = 0.9
		sparks.Parent = attachment
		sparks:Emit(5)
		Debris:AddItem(attachment, sparks.Lifetime.Max + 0.1)
		emitted += 1
	end
end

function WallRitualClient.ApplyDelta(self: View, notice: HorrorTypes.HorrorNotify): ()
	if not notice.ritualId or notice.ritualId ~= self.ritualId then
		return
	end
	if notice.addedCells then
		for _, id in notice.addedCells do
			self.litCells[id] = true
		end
	end
	if notice.eraseDots and #notice.eraseDots > 0 then
		local radius = GetBrushRadiusUV(self)
		local sigil = GetActiveSigil(self)
		local gridSize = sigil.MicroGridSize
		local microMap = sigil.MicroMap
		for _, dot in notice.eraseDots do
			local hits = HorrorRules.FindMicroCellsInRadius(dot.u, dot.v, radius, gridSize, microMap)
			for _, mid in hits do
				if self.litCells[mid] then
					self.cellPurify[mid] = 1
				end
				self.litCells[mid] = nil
			end
		end
		EmitEraseSparksForDots(self, notice.eraseDots)
	elseif notice.erasedCells then
		for _, id in notice.erasedCells do
			if self.litCells[id] then
				self.cellPurify[id] = 1
			end
			self.litCells[id] = nil
		end
	end
	if notice.progress then
		self.progress = notice.progress
	end
	RefreshPercentText(self)
	self.textureNeedsRedraw = true
end

function WallRitualClient.ApplyRemoteBrush(self: View, notice: HorrorTypes.HorrorNotify): ()
	local uid = notice.actorUserId
	if not uid or not self.wallSurface or not notice.ritualId or notice.ritualId ~= self.ritualId then
		return
	end
	if Players.LocalPlayer and uid == Players.LocalPlayer.UserId then
		return
	end
	local entry = self.remoteBrushes[uid]
	if not entry then
		entry = {
			controller = PaintBrush3DView.new("RemoteWallBrush_" .. tostring(uid), BRUSH_STYLE_REMOTE),
			lastSeenAt = os.clock(),
		}
		self.remoteBrushes[uid] = entry
	end
	entry.lastSeenAt = os.clock()
	if notice.u and notice.v then
		local worldPos, normal = UVToWorld(self.wallSurface, notice.u, notice.v)
		entry.controller:SetRemoteState(worldPos, normal, notice.pressed == true, true, notice.pressed == true)
	end
end

function WallRitualClient.SetLocked(self: View, locked: boolean): ()
	if self.locked == locked then
		return
	end
	self.locked = locked
	self.drawing = false
	self.activeTouch = nil
	self.pointerScreen = nil
	self.drawPointer = nil
	self.lastQueuedDot = nil
	table.clear(self.pendingEraseDots)

	if self.prompt then
		self.prompt.Enabled = not locked
	end

	if locked then
		HideAllPlayers(self)
		if self.wallModel then
			self.camera:EnterMarker(self.wallModel, nil, 54)
		end
		local activeRitualId = self.ritualId
		self.ui:SetHorrorState(true, false, function(): ()
			if activeRitualId then
				HorrorNet.FireRequest({
					action = "ExitWallRitual",
					ritualId = activeRitualId,
				})
			end
		end)
	else
		HideWorldTrail(self)
		self.ui:SetHorrorState(false, false, nil)
		self.camera:Exit(false)
		RestoreAllPlayers(self)
		self.localBrush:Hide()
	end
end

local function EraseAtScreenPoint(self: View, surface: BasePart, pt: Vector2): boolean
	local u, v = ScreenToSurfaceUV(surface, pt)
	if not u or not v then
		return false
	end
	local size = surface.Size
	local point = WallRitualPatternData.FromSurfaceUV(u, v, size.X, size.Y)
	local radius = GetBrushRadiusUV(self)
	local sigil = GetActiveSigil(self)
	local hits = HorrorRules.FindMicroCellsInRadius(
		point.X,
		point.Y,
		radius,
		sigil.MicroGridSize,
		sigil.MicroMap
	)
	local hitAny = false
	for _, mid in hits do
		if self.litCells[mid] then
			-- 本地即时触发精确熄灭与冰蓝净化闪光，服务端仍然按圆点原子裁决
			self.litCells[mid] = nil
			self.cellPurify[mid] = 1
			hitAny = true
		end
	end
	if hitAny then
		local minStep = radius * 0.25
		local prev = self.lastQueuedDot
		if not prev or (point - prev).Magnitude >= minStep then
			self.lastQueuedDot = point
			table.insert(self.pendingEraseDots, { u = point.X, v = point.Y })
		end
	end
	return hitAny
end

function WallRitualClient.OnInputBegan(self: View, input: InputObject, processed: boolean): ()
	if not self.locked or processed or GuiService.MenuIsOpen then
		return
	end
	if input.UserInputType == Enum.UserInputType.MouseButton1 then
		self.drawing = true
		self.pointerScreen = UserInputService:GetMouseLocation()
		self.drawPointer = self.pointerScreen
		self.lastQueuedDot = nil
		if self.wallSurface and self.pointerScreen then
			EraseAtScreenPoint(self, self.wallSurface, self.pointerScreen)
		end
	elseif input.UserInputType == Enum.UserInputType.Touch then
		self.drawing = true
		self.activeTouch = input
		self.pointerScreen = Vector2.new(input.Position.X, input.Position.Y) + GuiService:GetGuiInset()
		self.drawPointer = self.pointerScreen
		self.lastQueuedDot = nil
		if self.wallSurface and self.pointerScreen then
			EraseAtScreenPoint(self, self.wallSurface, self.pointerScreen)
		end
	end
end

function WallRitualClient.OnInputChanged(self: View, input: InputObject): ()
	if not self.locked then
		return
	end
	if input.UserInputType == Enum.UserInputType.MouseMovement then
		self.pointerScreen = UserInputService:GetMouseLocation()
	elseif input.UserInputType == Enum.UserInputType.Touch and input == self.activeTouch then
		self.pointerScreen = Vector2.new(input.Position.X, input.Position.Y) + GuiService:GetGuiInset()
	end
end

function WallRitualClient.OnInputEnded(self: View, input: InputObject): ()
	if input.UserInputType == Enum.UserInputType.MouseButton1 then
		self.drawing = false
		self.drawPointer = nil
		self.lastQueuedDot = nil
		HideWorldTrail(self)
	elseif input.UserInputType == Enum.UserInputType.Touch and input == self.activeTouch then
		self.drawing = false
		self.activeTouch = nil
		self.drawPointer = nil
		self.lastQueuedDot = nil
		HideWorldTrail(self)
	end
end

function WallRitualClient.GetSoundPosition(self: View): Vector3?
	local surface = self.wallSurface
	return if surface and surface.Parent then surface.Position else nil
end

local function ComputeDesiredShake(self: View): number
	local surface = self.wallSurface
	if not surface or not surface.Parent then
		return 0
	end
	local now = os.clock()
	local isSummonBurst = self.outcome == "Summoned" and now < self.summonShakeUntil
	local isHighDanger = not self.outcome and self.ritualId ~= nil and self.progress >= Config.Horror.WallRitual.HighDangerThreshold
	if not isSummonBurst and not isHighDanger then
		return 0
	end
	local cam = workspace.CurrentCamera
	local lp = Players.LocalPlayer
	local char = if lp then lp.Character else nil
	local root = if char then char:FindFirstChild("HumanoidRootPart") else nil
	local refPos = if root and root:IsA("BasePart")
		then root.Position
		elseif cam then cam.CFrame.Position
		else nil
	if not refPos then
		return 0
	end
	local dist = (refPos - surface.Position).Magnitude
	if dist > HIGH_DANGER_SHAKE_RANGE then
		return 0
	end
	local distFactor = math.clamp(1 - (dist / HIGH_DANGER_SHAKE_RANGE) ^ 1.5, 0.15, 1)
	if isSummonBurst then
		return 1.35 * distFactor
	end
	local dangerFactor = math.clamp((self.progress - Config.Horror.WallRitual.HighDangerThreshold)
		/ math.max(0.01, 1 - Config.Horror.WallRitual.HighDangerThreshold), 0.25, 1)
	return dangerFactor * distFactor
end

function WallRitualClient.Update(self: View, dt: number): ()
	local position = self:GetSoundPosition()
	local loopName = if position and self.ritualId then
		(if self.progress >= Config.Horror.WallRitual.HighDangerThreshold then "RitualDanger" else "RitualHum") else nil
	self.audioLoop = Audio.SyncLoop(self.audioLoop, loopName, position)

	StepWorldTrail(self)

	local realCache = if self.cacheKey then realCachesByKey[self.cacheKey] else nil
	if realCache and self.pixelCache and not self.pixelCache.isRealTexture then
		self.pixelCache = realCache
		self.textureNeedsRedraw = true
	end

	self.pulseTime += dt
	local heartHz = 1.05 + 1.30 * math.clamp(self.progress, 0, 1)
	self.heartbeatPhase = (self.heartbeatPhase + dt * heartHz) % 1
	local now = os.clock()

	if self.outcome then
		self.outcomeTime += dt
		local totalDuration = if self.outcome == "Cleared" then CLEARED_HOLD_SECONDS else SUMMONED_TOTAL_SECONDS
		if self.outcomeTime >= totalDuration then
			ClearWallVisual(self)
			return
		end
		if self.percentLabel then
			local fadeStart = if self.outcome == "Cleared" then 0.55 else SUMMONED_FLASH_SECONDS
			local fade = math.clamp((self.outcomeTime - fadeStart) / math.max(0.1, totalDuration - fadeStart), 0, 1)
			self.percentLabel.TextTransparency = fade
			local stroke = self.percentLabel:FindFirstChildOfClass("UIStroke")
			if stroke then
				stroke.Transparency = fade
			end
		end
		SyncWorldSpaceVfx(self)
		RenderSigilPixels(self)
		self.shakeIntensity = ComputeDesiredShake(self)
		return
	end

	if not self.ritualId then
		self.shakeIntensity = 0
		return
	end

	-- 1. 推进连续入场与格子充能/净化闪光动画
	local animating = true -- 心跳脉动与暗黑呼吸持续进行
	if self.introTime < INTRO_DURATION then
		self.introTime = math.min(INTRO_DURATION, self.introTime + dt)
	end
	local sigil = GetActiveSigil(self)
	local totalCells = sigil.MicroTotal
	for i = 1, totalCells do
		local target = if self.litCells[i] then 1 else 0
		local cur = self.cellCharge[i] or 0
		if cur ~= target then
			if cur < target then
				cur = math.min(target, cur + dt * 2.2)
			else
				cur = math.max(target, cur - dt * 3.8)
			end
			self.cellCharge[i] = cur
		end
		local pVal = self.cellPurify[i]
		if pVal > 0 then
			self.cellPurify[i] = math.max(0, pVal - dt * 2.8)
		end
	end

	-- 2. 驱动本地画符输入（复用白模 StepPointer 减速阻力）与世界拖尾
	if self.locked and self.wallSurface then
		local surface = self.wallSurface
		local screenPt = self.pointerScreen
		if not screenPt and UserInputService.PreferredInput == Enum.PreferredInput.KeyboardAndMouse then
			screenPt = UserInputService:GetMouseLocation()
		end

		local activeScreenPt = screenPt
		if self.drawing and screenPt then
			local cam = workspace.CurrentCamera
			local viewport = if cam then cam.ViewportSize else Vector2.new(1920, 1080)
			local size = surface.Size
			local hasLitAt = function(pt: Vector2): boolean
				local pu, pv = ScreenToSurfaceUV(surface, pt)
				if not pu or not pv then
					return false
				end
				local point = WallRitualPatternData.FromSurfaceUV(pu, pv, size.X, size.Y)
				local hits = HorrorRules.FindMicroCellsInRadius(
					point.X,
					point.Y,
					GetBrushRadiusUV(self),
					sigil.MicroGridSize,
					sigil.MicroMap
				)
				for _, mid in hits do
					if self.litCells[mid] then
						return true
					end
				end
				return false
			end
			local prevDrawPt = self.drawPointer or screenPt
			local speedScale = math.max(0.05, Config.Horror.WallRitual.EraseSpeedScale)
			local nextDrawPt = PaintBrushContact.StepPointer(prevDrawPt, screenPt, dt * speedScale, viewport, hasLitAt)
			self.drawPointer = nextDrawPt
			activeScreenPt = nextDrawPt

			local moveDist = (nextDrawPt - prevDrawPt).Magnitude
			local steps = math.clamp(math.ceil(moveDist / 10), 1, 12)
			for i = 1, steps do
				local samplePt = prevDrawPt:Lerp(nextDrawPt, i / steps)
				EraseAtScreenPoint(self, surface, samplePt)
			end
		else
			self.drawPointer = nil
		end

		local u: number?, v: number?, worldHit: Vector3? = nil, nil, nil
		if activeScreenPt then
			u, v, worldHit = ScreenToSurfaceUV(surface, activeScreenPt)
		end
		if u and v and worldHit then
			local cam = workspace.CurrentCamera
			local camRight = if cam then cam.CFrame.RightVector else Vector3.xAxis
			local camUp = if cam then cam.CFrame.UpVector else Vector3.yAxis
			local normal = surface.CFrame.LookVector
			self.localBrush:SetLocalState(worldHit, normal, self.drawing, true, camRight, camUp)

			if self.drawing then
				UpdateWorldTrail(self, worldHit, normal)
			else
				HideWorldTrail(self)
			end

			if now - self.lastBrushSentAt >= Config.Horror.WallRitual.BrushSyncInterval then
				self.lastBrushSentAt = now
				HorrorNet.FireRequest({
					action = "WallRitualBrush",
					ritualId = self.ritualId,
					u = u,
					v = v,
					pressed = self.drawing,
				})
			end
		else
			self.localBrush:Hide()
			HideWorldTrail(self)
		end

		if now - self.lastEraseSentAt >= Config.Horror.WallRitual.EraseBatchInterval and #self.pendingEraseDots > 0 then
			self.lastEraseSentAt = now
			local count = math.min(#self.pendingEraseDots, 24)
			local batch: { HorrorTypes.WallRitualEraseDot } = table.move(self.pendingEraseDots, 1, count, 1, {})
			self.pendingEraseDots = table.move(self.pendingEraseDots, count + 1, #self.pendingEraseDots, 1, {})
			if #batch > 0 then
				self.sequence += 1
				Audio.Play("RitualErase", self:GetSoundPosition(), Config.Horror.Sounds.RitualErase)
				self.localBrush:TriggerGlow()
				HorrorNet.FireRequest({
					action = "WallRitualErase",
					ritualId = self.ritualId,
					eraseDots = batch,
					sequence = self.sequence,
				})
			end
		end
	else
		self.localBrush:Hide()
	end

	-- 3. 刷入纹理、世界空间 VFX 与危险提示
	if animating or self.textureNeedsRedraw then
		self.textureNeedsRedraw = false
		RenderSigilPixels(self)
	end
	RefreshPercentText(self)
	SyncWorldSpaceVfx(self)
	self.shakeIntensity = ComputeDesiredShake(self)

	self.localBrush:Step(dt)
	for uid, entry in self.remoteBrushes do
		if now - entry.lastSeenAt > 1.5 then
			entry.controller:Destroy()
			self.remoteBrushes[uid] = nil
		else
			entry.controller:Step(dt)
		end
	end
end

function WallRitualClient.ResetForRound(self: View): ()
	self:SetLocked(false)
	ClearWallVisual(self)
end

function WallRitualClient.Destroy(self: View): ()
	self.destroyed = true
	self:ResetForRound()
	DestroyWorldTrail(self)
	pcall(function(): ()
		RunService:UnbindFromRenderStep(self.shakeRenderKeyRestore)
	end)
	pcall(function(): ()
		RunService:UnbindFromRenderStep(self.shakeRenderKeyApply)
	end)
	RestoreCameraShake(self)
	self.camera:Destroy()
	self.localBrush:Destroy()
end

return WallRitualClient
