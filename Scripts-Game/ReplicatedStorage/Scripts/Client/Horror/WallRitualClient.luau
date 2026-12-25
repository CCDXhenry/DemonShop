-- 客户端墙阵视图：EditableImage 暗黑焦痕与高对比血红法阵、全员角色防遮挡隐藏、白模同款画笔擦拭阻力、心跳脉动与收敛红光
--!strict
local AssetService = game:GetService("AssetService")
local GuiService = game:GetService("GuiService")
local Lighting = game:GetService("Lighting")
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")
local UserInputService = game:GetService("UserInputService")
local Shared = ReplicatedStorage.Scripts.Shared
local Config = require(Shared.GameConfig)
local GameTexts = require(Shared.GameTexts)
local ModelTemplates = require(Shared.ModelTemplates)
local Audio = require(script.Parent.HorrorAudio)
local AbyssalRiftVfx = require(script.Parent.AbyssalRiftVfx)
local MonsterBRitualPose = require(script.Parent.MonsterBRitualPose)
local HorrorTypes = require(Shared.HorrorTypes)
local HorrorRules = require(Shared.HorrorRules)
local HorrorNet = require(Shared.HorrorNet)
local ProfileRules = require(Shared.PlayerProfileRules)
local PersonalRules = require(Shared.PersonalUpgradeRules)
local WallRitualPatternData = require(Shared.WallRitualPatternData)
local WallRitualSigilData = require(Shared.WallRitualSigilData)
local TranslationTool = require(ReplicatedStorage.Core.Scripts.Client.TranslationTool)
local PaintCamera = require(script.Parent.Parent.PaintCamera)
local PaintBrush3DView = require(script.Parent.Parent.PaintBrush3DView)
local PaintBrushContact = require(script.Parent.Parent.PaintBrushContact)
local PaintEffects2D = require(script.Parent.Parent.PaintEffects2D)
local UIManager = require(script.Parent.Parent.UIManager)
local GameScreenGuiManager = require(script.Parent.Parent.UIManager.GameScreenGuiManager)
local FirstPersonInteractionController = require(script.Parent.Parent.FirstPersonInteractionController)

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

type DirtyBox = {
	minX: number,
	minY: number,
	maxX: number,
	maxY: number,
}

type SparkPoolEntry = {
	att: Attachment,
	emitter: ParticleEmitter,
}

type ActivePixelCache = {
	count: number,
	pixelData: buffer,
	cellPixels: { [number]: { number } },
	eyeCells: { number },
	isRealTexture: boolean,
}

type CachedSceneEffect = {
	inst: Instance,
	pos: Vector3,
}

type PreviewPartEntry = {
	part: BasePart,
	origTrans: number,
}

type PreviewDecalEntry = {
	inst: Decal | Texture,
	origTrans: number,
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
	dynamicSurface: BasePart?,
	isGroundRitual: boolean,
	ritualCFrame: CFrame?,
	ritualSize: Vector3?,
	surfaceGui: SurfaceGui?,
	scorchImageLabel: ImageLabel?,
	scorchGlowImageLabel: ImageLabel?,
	baseSigilImageLabel: ImageLabel?,
	sigilImageLabel: ImageLabel?,
	editableImage: EditableImage?,
	reusableSigilEditable: EditableImage?,
	pixelBuffer: buffer?,
	reusablePixelBuffer: buffer?,
	chunkBuffersBySize: { [number]: buffer },
	pixelCache: ActivePixelCache?,
	cacheKey: string?,
	template: WallRitualPatternData.Template?,
	cellFrames: { [number]: { Frame } },
	percentLabel: TextLabel?,
	hudPercentLabel: TextLabel?,
	prompt: ProximityPrompt?,
	unregisterPrompt: (() -> ())?,
	vfxPart: BasePart?,
	glowLight: PointLight?,
	ambientMist: ParticleEmitter?,
	emberRise: ParticleEmitter?,
	dangerPulse: ParticleEmitter?,
	sparkPool: { SparkPoolEntry },
	sparkPoolCursor: number,
	worldTrail: WorldTrail?,
	litCells: { [number]: boolean },
	cellCharge: { number },
	cellPurify: { number },
	lastRenderedCharge: { number },
	lastRenderedPurify: { number },
	dirtyCells: { [number]: boolean },
	dirtyBoxes: { [number]: DirtyBox },
	fullDirty: boolean,
	pixelVisitStamp: buffer?,
	visitEpoch: number,
	lastSigilRenderAt: number,
	lastEyePulseAt: number,
	lastResiduePulseAt: number,
	lastFarLodUpdateAt: number,
	lastMidRiftUpdateAt: number,
	lastRiftUpdateAccumDt: number,
	lastFarLodAccumDt: number,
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
	occludedParts: { [BasePart]: number },
	occludedDecals: { [Decal]: number },
	occludedTextures: { [Texture]: number },
	occludedEffects: { [Instance]: boolean },
	precomputedOccludedParts: { [BasePart]: boolean },
	precomputedOccludedEffects: { [Instance]: boolean },
	targetGroundCamPos: Vector3?,
	sceneEffectsCache: { CachedSceneEffect }?,
	occlusionRayParams: RaycastParams,
	occlusionOverlapParams: OverlapParams,
	nextOcclusionUpdateAt: number,
	lastOcclusionCamCf: CFrame?,
	lastLocalPointerUV: Vector2?,
	smoothedBrushAvoid: number,
	monsterPreviewModel: Model?,
	monsterPreviewTrack: AnimationTrack?,
	monsterPreviewHighlight: Highlight?,
	monsterPreviewParts: { PreviewPartEntry },
	monsterPreviewDecals: { PreviewDecalEntry },
	lastPreviewAppliedTrans: number,
	lastPreviewHlEnabled: boolean,
	lastPreviewHlFill: number,
	lastPreviewHlOutline: number,
	lastPreviewSeekProgress: number,
	demoCells: {[number]: boolean},
	demoErase: number,
	demoPoint: Vector3?,
	demoVisualProgress: number?,
	demoFlatRift: boolean,
	demoOcclude: boolean,
	demoArcStartAngle: number?,
	demoArcEndAngle: number?,
	demoArcRadius: number?,
	demoLastSparkAt: number,
	displayEmergeProgress: number,
	displayPreviewAlpha: number,
	pulseTime: number,
	outcome: ("Cleared" | "Summoned")?,
	outcomeTime: number,
	abyssVfx: AbyssalRiftVfx.Controller?,
	abyssCC: ColorCorrectionEffect?,
	lastAudioStage: number,
	wasLockedAtSummon: boolean,
	summonBurstFired: boolean,
	previewWaitingEntity: boolean,
	previewHandoffDeadline: number,
	abyssBurstStartedAt: number,
	abyssBurstStrength: number,
	nextVocalAt: number,
	lastVocalCue: string?,
	lastRitualAudioAt: number,
	lastProgressForVocal: number,
	erasedRollbackAccum: number,
	lastEraseResistAt: number,
	vocalPulseUntil: number,
	audioLoop: Audio.Loop?,
	shakeRenderKeyRestore: string,
	shakeRenderKeyApply: string,
	lastAppliedShake: CFrame?,
	shakeIntensity: number,
	summonShakeUntil: number,
	destroyed: boolean,
}, WallRitualClient))

local IS_MOBILE_TOUCH = UserInputService.TouchEnabled and not UserInputService.MouseEnabled
local SCORCH_RES = 128
local SCORCH_BYTES = SCORCH_RES * SCORCH_RES * 4
local SCORCH_GLOW_RES = 64
local SCORCH_GLOW_BYTES = SCORCH_GLOW_RES * SCORCH_GLOW_RES * 4
local SIGIL_RES = if IS_MOBILE_TOUCH then 256 else 512
local SIGIL_BYTES = SIGIL_RES * SIGIL_RES * 4
local CANVAS_BASE_RES = 512
local CANVAS_MAX_RES = 768
local PIXEL_RECORD_BYTES = 24
local DIRTY_CHUNK_SIZE = 64
local CHUNK_GRID = SIGIL_RES // DIRTY_CHUNK_SIZE
local SPARK_POOL_SIZE = 6
local EYE_PULSE_INTERVAL = 0.10
local RESIDUE_PULSE_INTERVAL = 0.10
local SIGIL_RENDER_INTERVAL_LOCKED = 1 / 30
local SIGIL_RENDER_INTERVAL_NEAR = 1 / 20
local SIGIL_RENDER_INTERVAL_FAR = 1 / 8
local MID_RIFT_UPDATE_INTERVAL = 1 / 20
local FAR_LOD_UPDATE_INTERVAL = 0.25
local LOD_NEAR_DIST = 65
local LOD_FAR_DIST = 115
local INV_255 = 1 / 255
local INTRO_DURATION = Config.Horror.WallRitual.IntroVisualSeconds
local CLEARED_HOLD_SECONDS = 1.25
local SUMMONED_FLASH_SECONDS = 0.28
local SUMMONED_TOTAL_SECONDS = Config.Horror.WallRitual.MonsterBSummon.TotalVisualSeconds or 2.15
local SPARK_CELLS_PER_DELTA = 4
local WORLD_TRAIL_FADE_SECONDS = 0.14
local WORLD_TRAIL_MAX_JUMP = 1.05
local HIGH_DANGER_SHAKE_RANGE = 42
local EYE_CORE_RADIUS = 0.28
local SCORCH_MAX_RADIUS = 0.96
local OCCLUSION_UPDATE_INTERVAL = 0.5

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

local sharedScorchEditable: EditableImage? = nil
local sharedScorchGlowEditable: EditableImage? = nil
local sharedScorchBakeFailed = false
local realCachesByKey: { [string]: ActivePixelCache } = {}
local fallbackCachesByKey: { [string]: ActivePixelCache } = {}
local sourceLoadStartedByKey: { [string]: boolean } = {}
local sourceLoadFailedAtByKey: { [string]: number } = {}
local instanceSerial = 0

local function SafeWritePixels(img: EditableImage, pos: Vector2, size: Vector2, buf: buffer): ()
	img:WritePixelsBuffer(pos, size, buf)
end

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

local function GetBaseBrushRadiusUV(self: View): number
	local tpl = self.template
	if tpl and tpl.tuning and tpl.tuning.brushRadiusUV then
		return tpl.tuning.brushRadiusUV
	end
	return Config.Horror.WallRitual.BrushRadiusUV
end

local function ResolveBrushSkinIdByUser(uid: number?): string
	if typeof(uid) == "number" then
		local target = Players:GetPlayerByUserId(uid)
		if target then
			local skinId = target:GetAttribute("Perm_BrushSkin")
			if typeof(skinId) == "string" and Config.PermanentBrushSkins[skinId] ~= nil then
				return skinId
			end
		end
	end
	return "Default"
end

local function ResolveBrushConfigByUser(uid: number?): Config.PermanentBrushSkinConfig
	return ProfileRules.GetBrushSkinConfig(ResolveBrushSkinIdByUser(uid))
end

local function GetLocalBrushSpeedLevel(): number
	local lp = Players.LocalPlayer
	if not lp then
		return 0
	end
	local raw = lp:GetAttribute("Upgrade_BrushSpeed")
	return if type(raw) == "number" then raw else 0
end

local function ResolveBrushTemplateByUser(uid: number?): string
	return ResolveBrushConfigByUser(uid).effectModelName
end

local function GetLocalRuneRangeMultiplier(): number
	local lp = Players.LocalPlayer
	if not lp then
		return 1
	end
	local raw = lp:GetAttribute("Upgrade_runeRange")
	if typeof(raw) ~= "number" and lp.Character then
		raw = lp.Character:GetAttribute("Upgrade_runeRange")
	end
	local level = if typeof(raw) == "number" then raw else 1
	return PersonalRules.GetRuneRangeMultiplier(level)
end

local function GetBrushRadiusUV(self: View): number
	local baseRadius = GetBaseBrushRadiusUV(self)
	local localUid = if Players.LocalPlayer then Players.LocalPlayer.UserId else nil
	return baseRadius * ProfileRules.ComputeWallRitualRadiusScale(ResolveBrushSkinIdByUser(localUid), GetLocalRuneRangeMultiplier())
end

-- 将原始屏幕指针向上偏移一个擦除范围圈的屏幕投影半径，使指针贴合绘画圆最下沿
local function OffsetScreenToBrushCenter(self: View, surface: BasePart, rawScreen: Vector2): Vector2
	local ringRadiusStuds = GetBrushRadiusUV(self) * math.min(surface.Size.X, surface.Size.Y)
	local surfaceCenter = surface.Position + surface.CFrame.LookVector * (surface.Size.Z * 0.5)
	local radiusPx = PaintEffects2D.ComputeRangeRingScreenRadius(surfaceCenter, ringRadiusStuds)
	return Vector2.new(rawScreen.X, rawScreen.Y - radiusPx)
end

local function GetGroundVisualScale(self: View): number
	if self.isGroundRitual and self.wallSurface then
		local span = math.min(self.wallSurface.Size.X, self.wallSurface.Size.Y)
		return math.clamp(span / math.max(0.1, Config.Horror.WallRitual.BaseSigilSpan), 0.4, 6.0)
	end
	return 1
end

local function GetBrushVisualScaleForUser(self: View, _uid: number?): number
	return GetGroundVisualScale(self)
end

local function GetDemoBrushDistanceScale(self: View, camPos: Vector3, normal: Vector3): number
	if not self.isGroundRitual or not self.wallSurface then
		return 1
	end
	local normalCamHeight = Config.Horror.WallRitual.BaseCameraDistance * GetGroundVisualScale(self)
	local surfaceTop = self.wallSurface.Position + normal * (self.wallSurface.Size.Z * 0.5)
	local rawCamDist = math.abs((camPos - surfaceTop):Dot(normal))
	-- 按 0.5 stud 量化，防止镜头震动微漂移触发 PaintBrush3DView 反复销毁重建模型
	local snappedDist = math.floor(rawCamDist * 2 + 0.5) * 0.5
	return math.clamp(snappedDist / math.max(1, normalCamHeight), 0.45, 1.0)
end

local function FindWallModel(wallId: string): Model?
	local district = workspace:FindFirstChild("NeonContractDistrict")
	local markers = if district then district:FindFirstChild("HorrorMarkers") else nil
	local events = if markers then markers:FindFirstChild("Events") else nil
	local walls = if events then events:FindFirstChild("RitualWalls") else nil
	local wall = if walls then walls:FindFirstChild(wallId) else nil
	return if wall and wall:IsA("Model") then wall else nil
end

local function EnsureSharedScorchTextures(): (EditableImage?, EditableImage?)
	if sharedScorchEditable and sharedScorchGlowEditable then
		return sharedScorchEditable, sharedScorchGlowEditable
	end
	if sharedScorchBakeFailed then
		return nil, nil
	end

	if not sharedScorchEditable then
		local okImg, scorchImg = pcall(function(): EditableImage
			return AssetService:CreateEditableImage({ Size = Vector2.new(SCORCH_RES, SCORCH_RES) })
		end)
		if not okImg or not scorchImg then
			sharedScorchBakeFailed = true
			return nil, nil
		end
		local buf = buffer.create(SCORCH_BYTES)
		for y = 0, SCORCH_RES - 1 do
			local rowOff = y * SCORCH_RES
			local dy = (y + 0.5) / SCORCH_RES - 0.5
			for x = 0, SCORCH_RES - 1 do
				local dx = (x + 0.5) / SCORCH_RES - 0.5
				local radial = math.sqrt(dx * dx + dy * dy) / 0.5
				if radial <= SCORCH_MAX_RADIUS then
					local ang = math.atan2(dy, dx)
					local organic = 0.88 + 0.12 * math.sin(ang * 7 + radial * 14) * math.cos(ang * 5 - radial * 9)
					local edgeT = math.clamp((SCORCH_MAX_RADIUS - radial) / (SCORCH_MAX_RADIUS - 0.68), 0, 1)
					local feather = edgeT * edgeT * (3 - 2 * edgeT)
					local sAlpha = feather * 0.72 * organic
					if sAlpha > 0.015 then
						local off = (rowOff + x) * 4
						buffer.writeu8(buf, off, 255)
						buffer.writeu8(buf, off + 1, 255)
						buffer.writeu8(buf, off + 2, 255)
						buffer.writeu8(buf, off + 3, math.clamp(math.floor(sAlpha * 255 + 0.5), 0, 255))
					end
				end
			end
		end
		pcall(SafeWritePixels, scorchImg, Vector2.zero, Vector2.new(SCORCH_RES, SCORCH_RES), buf)
		sharedScorchEditable = scorchImg
	end

	if not sharedScorchGlowEditable then
		local okGlow, glowImg = pcall(function(): EditableImage
			return AssetService:CreateEditableImage({ Size = Vector2.new(SCORCH_GLOW_RES, SCORCH_GLOW_RES) })
		end)
		if okGlow and glowImg then
			local gBuf = buffer.create(SCORCH_GLOW_BYTES)
			for y = 0, SCORCH_GLOW_RES - 1 do
				local rowOff = y * SCORCH_GLOW_RES
				local dy = (y + 0.5) / SCORCH_GLOW_RES - 0.5
				for x = 0, SCORCH_GLOW_RES - 1 do
					local dx = (x + 0.5) / SCORCH_GLOW_RES - 0.5
					local radial = math.sqrt(dx * dx + dy * dy) / 0.5
					if radial <= 0.38 then
						local ang = math.atan2(dy, dx)
						local swirl = 0.72 + 0.28 * math.sin(ang * 4 - radial * 18)
						local w = math.clamp((0.38 - radial) / 0.38, 0, 1) * swirl
						if w > 0.01 then
							local off = (rowOff + x) * 4
							buffer.writeu8(gBuf, off, 255)
							buffer.writeu8(gBuf, off + 1, 255)
							buffer.writeu8(gBuf, off + 2, 255)
							buffer.writeu8(gBuf, off + 3, math.clamp(math.floor(w * 255 + 0.5), 0, 255))
						end
					end
				end
			end
			pcall(SafeWritePixels, glowImg, Vector2.zero, Vector2.new(SCORCH_GLOW_RES, SCORCH_GLOW_RES), gBuf)
			sharedScorchGlowEditable = glowImg
		end
	end

	return sharedScorchEditable, sharedScorchGlowEditable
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

	local capacity = 8192
	local pixelData = buffer.create(capacity * PIXEL_RECORD_BYTES)
	local cellPixels: { [number]: { number } } = {}
	local eyeCellSet: { [number]: boolean } = {}
	local count = 0

	for y = 0, SIGIL_RES - 1 do
		local vNorm = (y + 0.5) / SIGIL_RES
		local fy = vNorm * microGridSize - 0.5
		local gy0 = math.clamp(math.floor(fy), 0, microGridSize - 1)
		local gy1 = math.min(microGridSize - 1, gy0 + 1)
		local ty = math.clamp(fy - gy0, 0, 1)
		local gyCenter = math.clamp(math.floor(vNorm * microGridSize), 0, microGridSize - 1)
		local sgy = math.clamp(math.floor(vNorm * spreadGridSize), 0, spreadGridSize - 1)
		local rowOff = y * SIGIL_RES
		local microRow0 = gy0 * microGridSize
		local microRow1 = gy1 * microGridSize
		local spreadRow = sgy * spreadGridSize
		local dy = vNorm - 0.5

		for x = 0, SIGIL_RES - 1 do
			local off = (rowOff + x) * 4
			local a = buffer.readu8(rgbaBuf, off + 3)
			if a > 6 then
				local uNorm = (x + 0.5) / SIGIL_RES
				local fx = uNorm * microGridSize - 0.5
				local gx0 = math.clamp(math.floor(fx), 0, microGridSize - 1)
				local gx1 = math.min(microGridSize - 1, gx0 + 1)
				local tx = math.clamp(fx - gx0, 0, 1)

				local m00 = buffer.readu16(microMap, (microRow0 + gx0) * 2)
				local m10 = buffer.readu16(microMap, (microRow0 + gx1) * 2)
				local m01 = buffer.readu16(microMap, (microRow1 + gx0) * 2)
				local m11 = buffer.readu16(microMap, (microRow1 + gx1) * 2)

				local wt00 = if m00 > 0 then (1 - tx) * (1 - ty) else 0
				local wt10 = if m10 > 0 then tx * (1 - ty) else 0
				local wt01 = if m01 > 0 then (1 - tx) * ty else 0
				local wt11 = if m11 > 0 then tx * ty else 0

				local idA, wA = 0, 0
				local idB, wB = 0, 0
				local idC, wC = 0, 0
				local idD, wD = 0, 0

				local function AddCorner(cid: number, cwVal: number): ()
					if cid <= 0 or cwVal <= 0 then
						return
					end
					if idA == 0 or idA == cid then
						idA = cid
						wA += cwVal
					elseif idB == 0 or idB == cid then
						idB = cid
						wB += cwVal
					elseif idC == 0 or idC == cid then
						idC = cid
						wC += cwVal
					elseif idD == 0 or idD == cid then
						idD = cid
						wD += cwVal
					end
				end

				AddCorner(m00, wt00)
				AddCorner(m10, wt10)
				AddCorner(m01, wt01)
				AddCorner(m11, wt11)

				local wSum = wA + wB + wC + wD
				if wSum <= 1e-6 then
					local gxCenter = math.clamp(math.floor(uNorm * microGridSize), 0, microGridSize - 1)
					local fallbackMid = 0
					for oy = -1, 1 do
						local ny = gyCenter + oy
						if ny >= 0 and ny < microGridSize then
							for ox = -1, 1 do
								local nx = gxCenter + ox
								if nx >= 0 and nx < microGridSize then
									local cand = buffer.readu16(microMap, (ny * microGridSize + nx) * 2)
									if cand > 0 then
										fallbackMid = cand
										break
									end
								end
							end
						end
						if fallbackMid > 0 then
							break
						end
					end
					if fallbackMid > 0 then
						idA, wA = fallbackMid, 1
						wSum = 1
					end
				end

				if wSum > 1e-6 then
					local invW = 1 / wSum
					wA *= invW
					wB *= invW
					wC *= invW
					wD *= invW

					count += 1
					if count > capacity then
						local nextCap = capacity * 2
						local grown = buffer.create(nextCap * PIXEL_RECORD_BYTES)
						buffer.copy(grown, 0, pixelData, 0, capacity * PIXEL_RECORD_BYTES)
						pixelData = grown
						capacity = nextCap
					end

					local dx = uNorm - 0.5
					local radial = math.min(1, math.sqrt(dx * dx + dy * dy) / 0.5)
					local sgx = math.clamp(math.floor(uNorm * spreadGridSize), 0, spreadGridSize - 1)
					local sg = buffer.readu8(rgbaBuf, off + 1)
					local sb = buffer.readu8(rgbaBuf, off + 2)
					local orderByte = buffer.readu8(spreadMap, spreadRow + sgx)
					local coreByte = math.clamp(math.floor((sg + sb) / 420 * 255 + 0.5), 0, 255)
					local radByte = math.clamp(math.floor(radial * 255 + 0.5), 0, 255)

					local base = (count - 1) * PIXEL_RECORD_BYTES
					buffer.writeu32(pixelData, base, off)
					buffer.writeu16(pixelData, base + 4, x)
					buffer.writeu16(pixelData, base + 6, y)
					buffer.writeu16(pixelData, base + 8, idA)
					buffer.writeu16(pixelData, base + 10, idB)
					buffer.writeu16(pixelData, base + 12, idC)
					buffer.writeu16(pixelData, base + 14, idD)
					buffer.writeu8(pixelData, base + 16, math.clamp(math.floor(wA * 255 + 0.5), 0, 255))
					buffer.writeu8(pixelData, base + 17, math.clamp(math.floor(wB * 255 + 0.5), 0, 255))
					buffer.writeu8(pixelData, base + 18, math.clamp(math.floor(wC * 255 + 0.5), 0, 255))
					buffer.writeu8(pixelData, base + 19, math.clamp(math.floor(wD * 255 + 0.5), 0, 255))
					buffer.writeu8(pixelData, base + 20, orderByte)
					buffer.writeu8(pixelData, base + 21, radByte)
					buffer.writeu8(pixelData, base + 22, coreByte)
					buffer.writeu8(pixelData, base + 23, a)

					local isEye = radial <= EYE_CORE_RADIUS
					local function RegisterPixel(cid: number): ()
						if cid <= 0 then
							return
						end
						local list = cellPixels[cid]
						if not list then
							list = {}
							cellPixels[cid] = list
						end
						table.insert(list, count)
						if isEye then
							eyeCellSet[cid] = true
						end
					end
					RegisterPixel(idA)
					RegisterPixel(idB)
					RegisterPixel(idC)
					RegisterPixel(idD)
				end
			end
		end

		if isRealTexture and y % 32 == 31 then
			task.wait()
		end
	end

	local finalData = pixelData
	if count < capacity then
		finalData = buffer.create(count * PIXEL_RECORD_BYTES)
		if count > 0 then
			buffer.copy(finalData, 0, pixelData, 0, count * PIXEL_RECORD_BYTES)
		end
	end

	local eyeCells: { number } = {}
	for cid in eyeCellSet do
		table.insert(eyeCells, cid)
	end

	return {
		count = count,
		pixelData = finalData,
		cellPixels = cellPixels,
		eyeCells = eyeCells,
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
		if dy % 32 == 31 then
			task.wait()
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

-- 教学沿外圈真实发光弧段大幅扫擦（12 扇区滑动窗口取最密集 90° 弧段），带净化火花与画笔发光，不影响真实格子和网络请求。
local function ResolveDemoArc(self: View): (number, number, number)
	if self.demoArcStartAngle and self.demoArcEndAngle and self.demoArcRadius then
		return self.demoArcStartAngle, self.demoArcEndAngle, self.demoArcRadius
	end
	local sigil = GetActiveSigil(self)
	local grid = sigil.MicroGridSize
	local bins = 12
	local binCounts = table.create(bins, 0)
	local binRadSum = table.create(bins, 0)
	local stepRad = (math.pi * 2) / bins
	for id = 1, sigil.MicroTotal do
		if self.litCells[id] then
			local off = (id - 1) * 2
			local px = (buffer.readu8(sigil.MicroCoords, off) + 0.5) / grid
			local py = (buffer.readu8(sigil.MicroCoords, off + 1) + 0.5) / grid
			local dx = px - 0.5
			local dy = py - 0.5
			local r = math.sqrt(dx * dx + dy * dy)
			if r >= 0.34 and r <= 0.47 then
				local ang = math.atan2(dy, dx)
				if ang < 0 then
					ang += math.pi * 2
				end
				local idx = math.clamp(math.floor(ang / stepRad) + 1, 1, bins)
				binCounts[idx] += 1
				binRadSum[idx] += r
			end
		end
	end
	local bestScore = -1
	local bestDistBottom = math.huge
	local bestCenter = math.pi * 0.5
	local bestRadius = 0.41
	for i = 1, bins do
		local iPrev = ((i - 2) % bins) + 1
		local iNext = (i % bins) + 1
		local score = binCounts[iPrev] + binCounts[i] + binCounts[iNext]
		local centerAng = (i - 0.5) * stepRad
		local distBottom = math.abs(math.atan2(math.sin(centerAng - math.pi * 0.5), math.cos(centerAng - math.pi * 0.5)))
		if score > bestScore or (score == bestScore and distBottom < bestDistBottom) then
			bestScore = score
			bestDistBottom = distBottom
			bestCenter = centerAng
			if score > 0 then
				bestRadius = math.clamp((binRadSum[iPrev] + binRadSum[i] + binRadSum[iNext]) / score, 0.36, 0.45)
			end
		end
	end
	local halfSpan = math.rad(46)
	self.demoArcStartAngle = bestCenter - halfSpan
	self.demoArcEndAngle = bestCenter + halfSpan
	self.demoArcRadius = bestRadius
	return bestCenter - halfSpan, bestCenter + halfSpan, bestRadius
end

function WallRitualClient.DemoStroke(self: View, progress: number): Vector3?
	local surface = self.wallSurface
	if not surface then return nil end
	local sigil = GetActiveSigil(self)
	local grid = sigil.MicroGridSize
	local a0, a1, radius = ResolveDemoArc(self)
	local theta = a0 + (a1 - a0) * math.clamp(progress, 0, 1)
	local point = Vector2.new(
		math.clamp(0.5 + math.cos(theta) * radius, 0, 1),
		math.clamp(0.5 + math.sin(theta) * radius, 0, 1)
	)
	local uv = WallRitualPatternData.ToSurfaceUV(point, surface.Size.X, surface.Size.Y)
	local worldPoint, normal = UVToWorld(surface, uv.X, uv.Y)
	local erasedAny = false
	if progress > self.demoErase then
		for _, mid in HorrorRules.FindMicroCellsInRadius(point.X, point.Y, 0.072, grid, sigil.MicroMap) do
			if self.litCells[mid] and not self.demoCells[mid] then
				self.demoCells[mid] = true
				self.cellPurify[mid] = 1
				erasedAny = true
			end
		end
	end
	self.demoErase = progress
	if erasedAny then
		local now = os.clock()
		if now - self.demoLastSparkAt >= 0.06 and #self.sparkPool > 0 then
			self.demoLastSparkAt = now
			self.sparkPoolCursor = (self.sparkPoolCursor % #self.sparkPool) + 1
			local entry = self.sparkPool[self.sparkPoolCursor]
			if entry.att.Parent and entry.emitter.Parent then
				entry.att.WorldPosition = worldPoint + normal * 0.06
				entry.emitter:Emit(6)
			end
		end
		self.localBrush:TriggerGlow()
	end
	return worldPoint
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

local function UpdateWorldTrail(self: View, worldPos: Vector3?, normal: Vector3?, scaleFactor: number?): ()
	if not worldPos then
		return
	end
	local wt = EnsureWorldTrail(self)
	if not wt then
		return
	end
	local scale = GetGroundVisualScale(self)
	local trailScale = GetBrushVisualScaleForUser(self, if Players.LocalPlayer then Players.LocalPlayer.UserId else nil)
	local factor = math.clamp(scaleFactor or 1, 0.25, 2.0)
	local now = os.clock()
	local needClear = not wt.lastPos
		or (worldPos - (wt.lastPos :: Vector3)).Magnitude > WORLD_TRAIL_MAX_JUMP * scale
		or now - wt.lastTime > WORLD_TRAIL_FADE_SECONDS
	if needClear then
		pcall(function(): ()
			wt.trail:Clear()
		end)
	end
	local n = if normal and normal.Magnitude > 1e-4 then normal.Unit else Vector3.zAxis
	local lifted = worldPos + n * (0.06 * scale * factor)
	local ref = if math.abs(n.Y) < 0.9 then Vector3.yAxis else Vector3.xAxis
	local side = n:Cross(ref).Unit * (0.075 * trailScale * factor)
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

local function ResolveHudPercentLabel(self: View): TextLabel?
	local cached = self.hudPercentLabel
	if cached and cached.Parent then
		return cached
	end
	local root = self.ui.root
	local found = if root then root:FindFirstChild("WallRitualPercentText") else nil
	if found and found:IsA("TextLabel") then
		self.hudPercentLabel = found
		return found
	end
	return nil
end

local function ApplyPercentFade(label: TextLabel?, fade: number): ()
	if not label then
		return
	end
	label.TextTransparency = fade
	local stroke = label:FindFirstChildOfClass("UIStroke")
	if stroke then
		stroke.Transparency = fade
	end
end

local function SyncPercentLabelVisibility(self: View): ()
	local showHud = self.locked and (self.ritualId ~= nil or self.outcome ~= nil)
	if self.percentLabel then
		self.percentLabel.Visible = not self.locked
	end
	local hudLbl = ResolveHudPercentLabel(self)
	if hudLbl then
		hudLbl.Visible = showHud
	end
end

local function RefreshPercentText(self: View): ()
	local worldLbl = self.percentLabel
	local hudLbl = ResolveHudPercentLabel(self)
	if not worldLbl and not hudLbl then
		return
	end
	local text: string
	local color: Color3
	if self.outcome == "Cleared" then
		text = "0% ✓"
		color = CLEARED_COLOR
	elseif self.outcome == "Summoned" then
		text = "100% ⚠"
		color = SUMMONED_COLOR
	else
		local p = self.progress
		local pct = math.clamp(math.round(p * 100), 1, 99)
		text = string.format("%d%%", pct)
		local heart = SampleHeartbeat(self.heartbeatPhase)
		if p >= Config.Horror.WallRitual.HighDangerThreshold then
			color = TEXT_MID_COLOR:Lerp(TEXT_HIGH_COLOR, heart * 0.72)
		elseif p >= 0.50 then
			color = TEXT_BASE_COLOR:Lerp(TEXT_MID_COLOR, heart * 0.85)
		else
			color = TEXT_BASE_COLOR
		end
	end
	if worldLbl then
		worldLbl.Text = text
		worldLbl.TextColor3 = color
		if self.outcome == nil then
			ApplyPercentFade(worldLbl, 0.06)
			local stroke = worldLbl:FindFirstChildOfClass("UIStroke")
			if stroke then
				stroke.Transparency = 0
			end
		end
	end
	if hudLbl then
		hudLbl.Text = text
		hudLbl.TextColor3 = color
		if self.outcome == nil then
			ApplyPercentFade(hudLbl, 0.06)
			local stroke = hudLbl:FindFirstChildOfClass("UIStroke")
			if stroke then
				stroke.Transparency = 0
			end
		end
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

	local p = self.demoVisualProgress or self.progress
	local highThreshold = Config.Horror.WallRitual.HighDangerThreshold
	local introScale = math.clamp(self.introTime / INTRO_DURATION, 0, 1)
	local heart = SampleHeartbeat(self.heartbeatPhase)
	local rangeScale = if self.isGroundRitual then math.max(1, GetGroundVisualScale(self) * 0.72) else 1

	if p >= highThreshold then
		local alpha = math.clamp((p - highThreshold) / math.max(0.01, 1 - highThreshold), 0, 1)
		if light then
			light.Color = LIGHT_MID_COLOR:Lerp(LIGHT_HIGH_COLOR, heart * 0.65)
			light.Brightness = (1.75 + alpha * 0.45 + heart * 0.55) * introScale
			light.Range = (13 + alpha * 2 + heart * 1.2) * rangeScale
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
			light.Range = (10.5 + alpha * 2.5 + heart * 0.6) * rangeScale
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
			light.Range = (8 + alpha * 2.5) * rangeScale
		end
		if mist then mist.Rate = (10 + alpha * 8) * introScale end
		if ember then ember.Rate = (8 + alpha * 8) * introScale end
	end
end

local function UpdateNativeLayerEffects(self: View): ()
	local scorchLbl = self.scorchImageLabel
	local scorchGlowLbl = self.scorchGlowImageLabel
	local baseLbl = self.baseSigilImageLabel
	local sigilLbl = self.sigilImageLabel
	local outcome = self.outcome
	local outcomeTime = self.outcomeTime

	if outcome == "Cleared" then
		local waveAlpha = math.clamp(outcomeTime / 0.45, 0, 1)
		local globalFade = math.clamp(1 - math.max(0, outcomeTime - 0.45) / (CLEARED_HOLD_SECONDS - 0.45), 0, 1)
		if scorchLbl then
			scorchLbl.ImageColor3 = Color3.new(1, 1, 1)
			scorchLbl.ImageTransparency = 1 - globalFade
		end
		if scorchGlowLbl then
			scorchGlowLbl.ImageTransparency = 1
		end
		if baseLbl then
			baseLbl.ImageColor3 = Color3.fromRGB(76, 80, 94):Lerp(CLEARED_COLOR, waveAlpha)
			baseLbl.ImageTransparency = 1 - 0.68 * globalFade
		end
		if sigilLbl then
			sigilLbl.ImageColor3 = Color3.new(1, 1, 1):Lerp(CLEARED_COLOR, waveAlpha)
			sigilLbl.ImageTransparency = 1 - globalFade
		end
		return
	elseif outcome == "Summoned" then
		local flashBoost = if outcomeTime <= SUMMONED_FLASH_SECONDS
			then math.sin((outcomeTime / SUMMONED_FLASH_SECONDS) * math.pi)
			else 0
		local fadeOut = if outcomeTime <= SUMMONED_FLASH_SECONDS
			then 1
			else math.clamp(1 - (outcomeTime - SUMMONED_FLASH_SECONDS) / (SUMMONED_TOTAL_SECONDS - SUMMONED_FLASH_SECONDS), 0, 1)
		local flashColor = SUMMONED_COLOR:Lerp(Color3.fromRGB(255, 210, 210), flashBoost * 0.75)
		if scorchLbl then
			scorchLbl.ImageColor3 = Color3.fromRGB(20, 4, 8):Lerp(Color3.fromRGB(255, 110, 110), flashBoost * 0.5)
			scorchLbl.ImageTransparency = 1 - fadeOut
		end
		if scorchGlowLbl then
			scorchGlowLbl.ImageColor3 = Color3.fromRGB(255, 65, 58)
			scorchGlowLbl.ImageTransparency = 1 - fadeOut * (0.45 + 0.50 * flashBoost)
		end
		if baseLbl then
			baseLbl.ImageColor3 = flashColor
			baseLbl.ImageTransparency = 1 - 0.68 * fadeOut
		end
		if sigilLbl then
			sigilLbl.ImageColor3 = flashColor
			sigilLbl.ImageTransparency = 1 - fadeOut
		end
		return
	end

	local introProgress = math.clamp(self.introTime / INTRO_DURATION, 0, 1)
	local p = self.demoVisualProgress or self.progress
	local highThreshold = Config.Horror.WallRitual.HighDangerThreshold
	local highStage = if p >= highThreshold then math.clamp((p - highThreshold) / math.max(0.01, 1 - highThreshold), 0, 1) else 0
	local heart = SampleHeartbeat(self.heartbeatPhase)

	if scorchLbl then
		local visual = if self.template then self.template.visual else nil
		local scorchR = if visual then visual.scorchColor.R else 10 / 255
		local scorchG = if visual then visual.scorchColor.G else 2 / 255
		local scorchB = if visual then visual.scorchColor.B else 4 / 255
		local heatR = math.clamp(scorchR + (10 * p + 12 * highStage * heart) * INV_255, 0, 1)
		scorchLbl.ImageColor3 = Color3.new(heatR, scorchG, scorchB)
		scorchLbl.ImageTransparency = 1 - introProgress * (0.86 + 0.14 * p)
	end
	if scorchGlowLbl then
		local centerAbyssBoost = if p > 0.08 then math.clamp((p - 0.08) / 0.92, 0, 1) * (0.55 + 0.45 * heart) else 0
		if centerAbyssBoost > 0.01 then
			scorchGlowLbl.ImageColor3 = Color3.fromRGB(165, 16, 22)
			scorchGlowLbl.ImageTransparency = math.clamp(1 - centerAbyssBoost * introProgress * 0.72, 0.20, 1)
		else
			scorchGlowLbl.ImageTransparency = 1
		end
	end
	if baseLbl then
		baseLbl.ImageColor3 = Color3.fromRGB(76, 80, 94)
		baseLbl.ImageTransparency = 1 - 0.68 * introProgress
	end
	if sigilLbl then
		local tintBoost = highStage * heart * 0.35
		sigilLbl.ImageColor3 = Color3.new(1, 1, 1):Lerp(Color3.fromRGB(255, 225, 215), tintBoost)
		sigilLbl.ImageTransparency = 1 - introProgress
	end
end

local function EnsureVisitStamp(self: View, count: number): buffer
	local stamp = self.pixelVisitStamp
	local neededBytes = math.max(4, count * 4)
	if not stamp or buffer.len(stamp) < neededBytes then
		local created = buffer.create(neededBytes)
		self.pixelVisitStamp = created
		self.visitEpoch = 0
		return created
	end
	return stamp
end

local function GetReusableChunkBuffer(self: View, byteLen: number): buffer
	local existing = self.chunkBuffersBySize[byteLen]
	if existing then
		return existing
	end
	if byteLen <= 65536 then
		local created = buffer.create(byteLen)
		self.chunkBuffersBySize[byteLen] = created
		return created
	end
	return buffer.create(byteLen)
end

local function ExpandDirtyBox(boxes: { [number]: DirtyBox }, x: number, y: number): ()
	local chunkX = math.floor(x / DIRTY_CHUNK_SIZE)
	local chunkY = math.floor(y / DIRTY_CHUNK_SIZE)
	local chunkKey = chunkY * CHUNK_GRID + chunkX
	local box = boxes[chunkKey]
	if not box then
		local minX = chunkX * DIRTY_CHUNK_SIZE
		local minY = chunkY * DIRTY_CHUNK_SIZE
		boxes[chunkKey] = {
			minX = minX,
			minY = minY,
			maxX = math.min(SIGIL_RES - 1, minX + DIRTY_CHUNK_SIZE - 1),
			maxY = math.min(SIGIL_RES - 1, minY + DIRTY_CHUNK_SIZE - 1),
		}
	end
end

local function RenderSigilPixels(self: View, now: number, allowPulse: boolean): ()
	local img = self.editableImage
	local buf = self.pixelBuffer
	local cache = self.pixelCache
	if not img or not buf or not cache then
		return
	end

	local sigil = GetActiveSigil(self)
	local totalCells = sigil.MicroTotal
	local cellCharge = self.cellCharge
	local cellPurify = self.cellPurify
	local lastCharge = self.lastRenderedCharge
	local lastPurify = self.lastRenderedPurify
	local dirtyCells = self.dirtyCells

	local hasDirtyCell = false
	for cid = 1, totalCells do
		local c = cellCharge[cid] or 0
		local lc = lastCharge[cid] or 0
		local pu = cellPurify[cid] or 0
		local lpu = lastPurify[cid] or 0
		if math.abs(c - lc) > 0.004 or (c == 0 and lc ~= 0) or (c == 1 and lc ~= 1)
			or math.abs(pu - lpu) > 0.004 or (pu == 0 and lpu ~= 0)
		then
			dirtyCells[cid] = true
			lastCharge[cid] = c
			lastPurify[cid] = pu
			hasDirtyCell = true
		end
	end

	local p = self.progress
	local isResidueHint = not self.outcome and p > 0 and p <= Config.Horror.WallRitual.ResidueHintThreshold
	if allowPulse and isResidueHint and now - self.lastResiduePulseAt >= RESIDUE_PULSE_INTERVAL then
		self.lastResiduePulseAt = now
		for cid = 1, totalCells do
			if (cellCharge[cid] or 0) > 0.002 then
				dirtyCells[cid] = true
				hasDirtyCell = true
			end
		end
	end

	if allowPulse and not self.outcome and now - self.lastEyePulseAt >= EYE_PULSE_INTERVAL then
		self.lastEyePulseAt = now
		for _, cid in cache.eyeCells do
			if (cellCharge[cid] or 0) > 0.002 then
				dirtyCells[cid] = true
				hasDirtyCell = true
			end
		end
	end

	if not self.fullDirty and not hasDirtyCell then
		return
	end

	local highThreshold = Config.Horror.WallRitual.HighDangerThreshold
	local midStage = if p >= 0.50 then math.clamp((p - 0.50) / 0.30, 0, 1) else 0
	local highStage = if p >= highThreshold then math.clamp((p - highThreshold) / math.max(0.01, 1 - highThreshold), 0, 1) else 0
	local heart = SampleHeartbeat(self.heartbeatPhase)
	local residueFlash = if isResidueHint then (0.5 + 0.5 * math.sin(self.pulseTime * 14)) else 0

	local visual = if self.template then self.template.visual else nil
	local glowR = if visual then visual.glowColor.R * 255 else 232
	local glowG = if visual then visual.glowColor.G * 255 else 14
	local glowB = if visual then visual.glowColor.B * 255 else 18
	local coreR = if visual then visual.coreColor.R * 255 else 255
	local coreG = if visual then visual.coreColor.G * 255 else 220
	local coreB = if visual then visual.coreColor.B * 255 else 210

	local pixelData = cache.pixelData
	local cellPixels = cache.cellPixels

	local function ShadePixel(pIdx: number): ()
		local base = (pIdx - 1) * PIXEL_RECORD_BYTES
		local c0 = buffer.readu16(pixelData, base + 8)
		local c1 = buffer.readu16(pixelData, base + 10)
		local c2 = buffer.readu16(pixelData, base + 12)
		local c3 = buffer.readu16(pixelData, base + 14)

		local wt0 = buffer.readu8(pixelData, base + 16) * INV_255
		local wt1 = buffer.readu8(pixelData, base + 17) * INV_255
		local wt2 = buffer.readu8(pixelData, base + 18) * INV_255
		local wt3 = buffer.readu8(pixelData, base + 19) * INV_255

		local charge = if c0 > 0 then (cellCharge[c0] or 0) * wt0 else 0
		if c1 > 0 then charge += (cellCharge[c1] or 0) * wt1 end
		if c2 > 0 then charge += (cellCharge[c2] or 0) * wt2 end
		if c3 > 0 then charge += (cellCharge[c3] or 0) * wt3 end

		local purify = if c0 > 0 then (cellPurify[c0] or 0) * wt0 else 0
		if c1 > 0 then purify += (cellPurify[c1] or 0) * wt1 end
		if c2 > 0 then purify += (cellPurify[c2] or 0) * wt2 end
		if c3 > 0 then purify += (cellPurify[c3] or 0) * wt3 end

		local off = buffer.readu32(pixelData, base)
		if charge <= 0.002 and purify <= 0.002 then
			buffer.writeu32(buf, off, 0)
			return
		end

		local order = buffer.readu8(pixelData, base + 20) * INV_255
		local dist = buffer.readu8(pixelData, base + 21) * INV_255
		local cw = buffer.readu8(pixelData, base + 22) * INV_255
		local sa = buffer.readu8(pixelData, base + 23)

		local r, g, b, a = 56 + 34 * cw, 58 + 34 * cw, 68 + 38 * cw, 0

		if charge > 0.002 then
			local litAmt = math.clamp((charge * 1.20 - order) / 0.20, 0, 1)
			local frontGlow = if charge < 0.98
				then math.exp(-((order - charge) / 0.12) ^ 2) * 0.85
				else 0

			local eyeFactor = if dist <= EYE_CORE_RADIUS then (1 - dist / EYE_CORE_RADIUS) else 0
			local eyeBeat = eyeFactor * heart * (0.35 + 0.65 * p)

			local spine = cw * cw
			local litR = glowR + (coreR - glowR) * (0.65 * spine + 0.1 * cw)
			local litG = glowG + (coreG - glowG) * (0.65 * spine) + 32 * midStage * spine + 105 * highStage * heart * spine
			local litB = glowB + (coreB - glowB) * (0.60 * spine) + 26 * midStage * spine + 100 * highStage * heart * spine

			if eyeBeat > 0.01 then
				litR = math.min(255, litR + 25 * eyeBeat)
				litG = math.min(255, litG + 95 * eyeBeat * spine)
				litB = math.min(255, litB + 85 * eyeBeat * spine)
			end

			litR = litR + (math.max(255, coreR) - litR) * frontGlow
			litG = litG + (coreG - litG) * (frontGlow * (0.50 + 0.50 * cw))
			litB = litB + (coreB - litB) * (frontGlow * (0.45 + 0.55 * cw))

			if isResidueHint then
				local boost = 0.35 + 0.65 * residueFlash
				litR = 255
				litG = math.min(255, litG + (248 - litG) * boost)
				litB = math.min(255, litB + (228 - litB) * boost)
			end

			r = r + (litR - r) * litAmt
			g = g + (litG - g) * litAmt
			b = b + (litB - b) * litAmt
			a = sa * litAmt
		end

		if purify > 0.002 then
			local pFactor = purify * 0.88
			r = r + (115 - r) * pFactor
			g = g + (232 - g) * pFactor
			b = b + (255 - b) * pFactor
			a = math.max(a, sa * math.min(1, 0.88 + purify * 0.12))
		end

		buffer.writeu8(buf, off, math.clamp(math.floor(r + 0.5), 0, 255))
		buffer.writeu8(buf, off + 1, math.clamp(math.floor(g + 0.5), 0, 255))
		buffer.writeu8(buf, off + 2, math.clamp(math.floor(b + 0.5), 0, 255))
		buffer.writeu8(buf, off + 3, math.clamp(math.floor(a + 0.5), 0, 255))
	end

	local boxes = self.dirtyBoxes
	table.clear(boxes)

	local stamp = EnsureVisitStamp(self, cache.count)
	if self.visitEpoch >= 1000000000 then
		self.visitEpoch = 0
		buffer.fill(stamp, 0, 0)
	end
	self.visitEpoch += 1
	local epoch = self.visitEpoch

	if self.fullDirty then
		self.fullDirty = false
		table.clear(dirtyCells)
		buffer.fill(buf, 0, 0)
		for cid = 1, totalCells do
			local c = cellCharge[cid] or 0
			local pu = cellPurify[cid] or 0
			lastCharge[cid] = c
			lastPurify[cid] = pu
			if c > 0.002 or pu > 0.002 then
				local pList = cellPixels[cid]
				if pList then
					for _, pIdx in pList do
						local sOff = (pIdx - 1) * 4
						if buffer.readu32(stamp, sOff) ~= epoch then
							buffer.writeu32(stamp, sOff, epoch)
							ShadePixel(pIdx)
						end
					end
				end
			end
		end
		pcall(SafeWritePixels, img, Vector2.zero, Vector2.new(SIGIL_RES, SIGIL_RES), buf)
		return
	end

	for cid in dirtyCells do
		local pList = cellPixels[cid]
		if pList then
			for _, pIdx in pList do
				local sOff = (pIdx - 1) * 4
				if buffer.readu32(stamp, sOff) ~= epoch then
					buffer.writeu32(stamp, sOff, epoch)
					ShadePixel(pIdx)
					local base = (pIdx - 1) * PIXEL_RECORD_BYTES
					ExpandDirtyBox(boxes, buffer.readu16(pixelData, base + 4), buffer.readu16(pixelData, base + 6))
				end
			end
		end
	end
	table.clear(dirtyCells)

	for _, box in boxes do
		local w = box.maxX - box.minX + 1
		local h = box.maxY - box.minY + 1
		local rowBytes = w * 4
		local chunkBuf = GetReusableChunkBuffer(self, rowBytes * h)
		for row = 0, h - 1 do
			local srcOff = ((box.minY + row) * SIGIL_RES + box.minX) * 4
			buffer.copy(chunkBuf, row * rowBytes, buf, srcOff, rowBytes)
		end
		pcall(SafeWritePixels, img, Vector2.new(box.minX, box.minY), Vector2.new(w, h), chunkBuf)
	end
end

local function ReadEffectEnabled(inst: Instance): boolean?
	if inst:IsA("ParticleEmitter") then
		return inst.Enabled
	elseif inst:IsA("Fire") then
		return inst.Enabled
	elseif inst:IsA("Sparkles") then
		return inst.Enabled
	elseif inst:IsA("Beam") then
		return inst.Enabled
	elseif inst:IsA("Trail") then
		return inst.Enabled
	end
	return nil
end

local function SetEffectEnabled(inst: Instance, enabled: boolean, clearParticles: boolean): ()
	if inst:IsA("ParticleEmitter") then
		inst.Enabled = enabled
		if clearParticles then
			inst:Clear()
		end
	elseif inst:IsA("Fire") then
		inst.Enabled = enabled
	elseif inst:IsA("Sparkles") then
		inst.Enabled = enabled
	elseif inst:IsA("Beam") then
		inst.Enabled = enabled
	elseif inst:IsA("Trail") then
		inst.Enabled = enabled
	end
end

local function EnsureSceneEffectsCache(self: View): { CachedSceneEffect }
	if self.sceneEffectsCache then
		return self.sceneEffectsCache
	end
	local list: { CachedSceneEffect } = {}
	local district = workspace:FindFirstChild("NeonContractDistrict")
	local basement = if district then district:FindFirstChild("BasementScene") else nil
	if basement then
		for _, desc in basement:GetDescendants() do
			if ReadEffectEnabled(desc) ~= nil then
				local pos: Vector3? = nil
				local parent = desc.Parent
				if parent and parent:IsA("Attachment") then
					pos = parent.WorldPosition
				else
					local host = desc:FindFirstAncestorWhichIsA("BasePart")
					if host then
						pos = host.Position
					end
				end
				if pos then
					table.insert(list, { inst = desc, pos = pos })
				end
			end
		end
	end
	self.sceneEffectsCache = list
	return list
end

local function RestoreCameraOcclusion(self: View): ()
	for part, old in self.occludedParts do
		if part.Parent then
			part.LocalTransparencyModifier = old
		end
	end
	table.clear(self.occludedParts)

	for decal, old in self.occludedDecals do
		if decal.Parent then
			decal.Transparency = old
		end
	end
	table.clear(self.occludedDecals)

	for tex, old in self.occludedTextures do
		if tex.Parent then
			tex.Transparency = old
		end
	end
	table.clear(self.occludedTextures)

	for fx, oldEnabled in self.occludedEffects do
		if fx.Parent then
			SetEffectEnabled(fx, oldEnabled, false)
		end
	end
	table.clear(self.occludedEffects)
	self.nextOcclusionUpdateAt = 0
	self.lastOcclusionCamCf = nil
end

local function ComputeGroundCameraPose(self: View): (CFrame?, Vector3?, number?)
	local surf = self.wallSurface
	if not self.isGroundRitual or not surf or not surf.Parent then
		return nil, nil, nil
	end
	local camHeight = Config.Horror.WallRitual.BaseCameraDistance * GetGroundVisualScale(self)
	local topCenter = surf.Position + surf.CFrame.LookVector * (surf.Size.Z * 0.5)
	local camPos = topCenter + surf.CFrame.LookVector * camHeight
	local camPose = CFrame.lookAt(camPos, topCenter, surf.CFrame.UpVector)
	return camPose, camPos, camHeight
end

local function BuildOcclusionIgnoreList(self: View, surface: BasePart): { Instance }
	local ignoreList: { Instance } = { surface }
	if self.vfxPart then
		table.insert(ignoreList, self.vfxPart)
	end
	if self.monsterPreviewModel then
		table.insert(ignoreList, self.monsterPreviewModel)
	end
	local brushFolder = workspace:FindFirstChild("PaintBrushVisuals")
	if brushFolder then
		table.insert(ignoreList, brushFolder)
	end
	for _, player in Players:GetPlayers() do
		if player.Character then
			table.insert(ignoreList, player.Character)
		end
	end
	local gameRuntime = workspace:FindFirstChild("GameRuntime")
	if gameRuntime then
		for _, child in gameRuntime:GetChildren() do
			if child:IsA("Model") and child:GetAttribute("MotionState") == "Carried" and child:GetAttribute("BruteCarrier") == nil then
				table.insert(ignoreList, child)
			end
		end
	end
	return ignoreList
end

local function CollectTargetPoints(surface: BasePart): ({ Vector3 }, number)
	local halfX = surface.Size.X * 0.46
	local halfY = surface.Size.Y * 0.46
	local localZ = -surface.Size.Z * 0.5
	local surfaceTopY = surface.Position.Y + surface.Size.Z * 0.5
	local targetPoints: { Vector3 } = {}
	for iy = -1, 1 do
		for ix = -1, 1 do
			local pt = surface.CFrame:PointToWorldSpace(Vector3.new(ix * halfX, iy * halfY, localZ))
			table.insert(targetPoints, pt)
		end
	end
	return targetPoints, surfaceTopY
end

local function CollectOcclusionForCameraPos(
	self: View,
	surface: BasePart,
	refCamPos: Vector3,
	camHeight: number,
	includeCurrentCameraFrustum: boolean,
	ignoreList: { Instance },
	targetPoints: { Vector3 },
	surfaceTopY: number,
	outParts: { [BasePart]: boolean },
	outEffects: { [Instance]: boolean }
): ()
	local cam = workspace.CurrentCamera
	if includeCurrentCameraFrustum and cam then
		local obscureHits = cam:GetPartsObscuringTarget(targetPoints, ignoreList)
		for _, inst in obscureHits do
			if inst:IsA("BasePart") and inst.Transparency < 0.99 then
				local topExtentY = inst.Position.Y + inst.Size.Y * 0.5
				if topExtentY > surfaceTopY + 0.35 then
					outParts[inst] = true
				end
			end
		end
	end

	-- 穿透射线补充捕获多层天花板与斜梁（仅遮蔽高出阵法表面 0.35 studs 以上的实体）
	local rayParams = self.occlusionRayParams
	local perRayExclude: { Instance } = {}

	for _, pt in targetPoints do
		local dir = pt - refCamPos
		local dist = dir.Magnitude
		if dist > 0.2 then
			table.clear(perRayExclude)
			table.move(ignoreList, 1, #ignoreList, 1, perRayExclude)
			for _ = 1, 8 do
				rayParams.FilterDescendantsInstances = perRayExclude
				local hit = workspace:Raycast(refCamPos, dir, rayParams)
				if not hit then
					break
				end
				local hitPart = hit.Instance
				table.insert(perRayExclude, hitPart)
				if hitPart:IsA("BasePart") and hit.Position.Y > surfaceTopY + 0.35 and hitPart.Transparency < 0.99 then
					outParts[hitPart] = true
				end
			end
		end
	end

	-- 依据目标 FOV 与超宽屏比例动态计算上方视锥覆盖盒体，清除吊灯与高层挂件
	local fovRad = math.rad(Config.Horror.WallRitual.GroundCameraFov)
	local halfV = math.max(surface.Size.Y * 0.65, camHeight * math.tan(fovRad * 0.5) * 1.15)
	local halfH = math.max(surface.Size.X * 1.3, halfV * 2.2)
	local boxMinY = surfaceTopY + 7.5
	local boxMaxY = math.max(boxMinY + 2.0, refCamPos.Y + 4.0)
	local boxSize = Vector3.new(halfH * 2, boxMaxY - boxMinY, halfV * 2)
	local boxCenter = Vector3.new(surface.Position.X, (boxMinY + boxMaxY) * 0.5, surface.Position.Z)
	local overlapParams = self.occlusionOverlapParams
	overlapParams.FilterDescendantsInstances = ignoreList
	for _, boxPart in workspace:GetPartBoundsInBox(CFrame.new(boxCenter), boxSize, overlapParams) do
		if boxPart:IsA("BasePart") and boxPart.Transparency < 0.99 then
			outParts[boxPart] = true
		end
	end

	-- 收集上方视锥内(含 CanQuery=false 的 BasementScene.fire 火源)粒子与特效并临时关停
	for _, cached in EnsureSceneEffectsCache(self) do
		if cached.inst.Parent then
			local p = cached.pos
			if p.Y >= boxMinY and p.Y <= boxMaxY
				and math.abs(p.X - boxCenter.X) <= halfH
				and math.abs(p.Z - boxCenter.Z) <= halfV
			then
				outEffects[cached.inst] = true
			end
		end
	end
end

local function PrecomputeGroundOcclusion(self: View): ()
	table.clear(self.precomputedOccludedParts)
	table.clear(self.precomputedOccludedEffects)
	self.targetGroundCamPos = nil
	local surface = self.wallSurface
	if not self.isGroundRitual or not surface or not surface.Parent then
		return
	end
	local _, camPos, camHeight = ComputeGroundCameraPose(self)
	if not camPos or not camHeight then
		return
	end
	self.targetGroundCamPos = camPos
	local ignoreList = BuildOcclusionIgnoreList(self, surface)
	local targetPoints, surfaceTopY = CollectTargetPoints(surface)
	CollectOcclusionForCameraPos(
		self,
		surface,
		camPos,
		camHeight,
		false,
		ignoreList,
		targetPoints,
		surfaceTopY,
		self.precomputedOccludedParts,
		self.precomputedOccludedEffects
	)
end

local function UpdateCameraOcclusion(self: View, force: boolean?, additiveOnly: boolean?): ()
	if not self.locked and not self.demoOcclude then
		if self.camera.saved == nil then
			RestoreCameraOcclusion(self)
		end
		return
	end
	if not self.isGroundRitual or not self.wallSurface or not self.wallSurface.Parent then
		RestoreCameraOcclusion(self)
		return
	end
	local cam = workspace.CurrentCamera
	if not cam then
		return
	end
	if self.demoOcclude then
		if next(self.precomputedOccludedParts) == nil and next(self.precomputedOccludedEffects) == nil then
			PrecomputeGroundOcclusion(self)
		end
		if next(self.occludedParts) == nil and next(self.occludedEffects) == nil then
			force = true
		end
	end
	local isTransitioning = self.locked and not self.camera.ready
	local useAdditive = additiveOnly == true or isTransitioning
	local now = os.clock()
	if not force and not isTransitioning then
		local prevCf = self.lastOcclusionCamCf
		if prevCf then
			local camCf = cam.CFrame
			if (camCf.Position - prevCf.Position).Magnitude < 0.25 and camCf.LookVector:Dot(prevCf.LookVector) > 0.999 then
				return
			end
		end
		if now < self.nextOcclusionUpdateAt then
			return
		end
	end
	if not isTransitioning then
		self.nextOcclusionUpdateAt = now + OCCLUSION_UPDATE_INTERVAL
		self.lastOcclusionCamCf = cam.CFrame
	end

	local surface = self.wallSurface
	local ignoreList = BuildOcclusionIgnoreList(self, surface)
	local targetPoints, surfaceTopY = CollectTargetPoints(surface)
	local camHeight = Config.Horror.WallRitual.BaseCameraDistance * GetGroundVisualScale(self)

	local nextOccluded: { [BasePart]: boolean } = {}
	local nextEffects: { [Instance]: boolean } = {}

	-- 先合并法阵生成时基于目标机位预算的静态遮挡集合
	for part in self.precomputedOccludedParts do
		if part.Parent then
			nextOccluded[part] = true
		end
	end
	for fx in self.precomputedOccludedEffects do
		if fx.Parent then
			nextEffects[fx] = true
		end
	end

	-- 过渡/强制增量模式下保留已有隐藏件，避免飞行途中反复显隐闪烁
	if useAdditive then
		for part in self.occludedParts do
			if part.Parent then
				nextOccluded[part] = true
			end
		end
		for fx in self.occludedEffects do
			if fx.Parent then
				nextEffects[fx] = true
			end
		end
	end

	local curCamPos = cam.CFrame.Position
	CollectOcclusionForCameraPos(
		self,
		surface,
		curCamPos,
		camHeight,
		true,
		ignoreList,
		targetPoints,
		surfaceTopY,
		nextOccluded,
		nextEffects
	)

	-- 首次进入时额外补扫起飞点到目标机位的路径，提前隐藏途中斜梁/吊灯/顶板
	local targetCamPos = self.targetGroundCamPos
	if force and targetCamPos then
		local flightDir = targetCamPos - curCamPos
		if flightDir.Magnitude > 0.5 then
			local rayParams = self.occlusionRayParams
			local flightExclude: { Instance } = {}
			table.move(ignoreList, 1, #ignoreList, 1, flightExclude)
			for _ = 1, 6 do
				rayParams.FilterDescendantsInstances = flightExclude
				local hit = workspace:Raycast(curCamPos, flightDir, rayParams)
				if not hit then
					break
				end
				local hitPart = hit.Instance
				table.insert(flightExclude, hitPart)
				if hitPart:IsA("BasePart") and hit.Position.Y > surfaceTopY + 0.35 and hitPart.Transparency < 0.99 then
					nextOccluded[hitPart] = true
				end
			end
		end
	end

	for part, old in self.occludedParts do
		if not nextOccluded[part] or not part.Parent then
			if part.Parent then
				part.LocalTransparencyModifier = old
				for _, desc in part:GetDescendants() do
					if desc:IsA("Decal") and self.occludedDecals[desc] ~= nil then
						desc.Transparency = self.occludedDecals[desc]
						self.occludedDecals[desc] = nil
					elseif desc:IsA("Texture") and self.occludedTextures[desc] ~= nil then
						desc.Transparency = self.occludedTextures[desc]
						self.occludedTextures[desc] = nil
					end
				end
			end
			self.occludedParts[part] = nil
		end
	end

	for decal in self.occludedDecals do
		if not decal.Parent then
			self.occludedDecals[decal] = nil
		end
	end
	for tex in self.occludedTextures do
		if not tex.Parent then
			self.occludedTextures[tex] = nil
		end
	end

	for part in nextOccluded do
		if self.occludedParts[part] == nil then
			self.occludedParts[part] = part.LocalTransparencyModifier
		end
		part.LocalTransparencyModifier = 1
		for _, desc in part:GetDescendants() do
			if desc:IsA("Decal") then
				if self.occludedDecals[desc] == nil then
					self.occludedDecals[desc] = desc.Transparency
				end
				desc.Transparency = 1
			elseif desc:IsA("Texture") then
				if self.occludedTextures[desc] == nil then
					self.occludedTextures[desc] = desc.Transparency
				end
				desc.Transparency = 1
			elseif ReadEffectEnabled(desc) ~= nil then
				nextEffects[desc] = true
			end
		end
	end

	for fx, oldEnabled in self.occludedEffects do
		if not nextEffects[fx] or not fx.Parent then
			if fx.Parent then
				SetEffectEnabled(fx, oldEnabled, false)
			end
			self.occludedEffects[fx] = nil
		end
	end
	for fx in nextEffects do
		local isNew = self.occludedEffects[fx] == nil
		local prev = ReadEffectEnabled(fx)
		if isNew and prev ~= nil then
			self.occludedEffects[fx] = prev
		end
		if isNew or prev == true then
			SetEffectEnabled(fx, false, true)
		end
	end
end

local function DestroyMonsterPreview(self: View): ()
	if self.monsterPreviewTrack then
		if self.monsterPreviewTrack.IsPlaying then
			self.monsterPreviewTrack:Stop(0)
		end
		self.monsterPreviewTrack:Destroy()
		self.monsterPreviewTrack = nil
	end
	if self.monsterPreviewHighlight then
		self.monsterPreviewHighlight:Destroy()
		self.monsterPreviewHighlight = nil
	end
	if self.monsterPreviewModel then
		self.monsterPreviewModel:Destroy()
		self.monsterPreviewModel = nil
	end
	table.clear(self.monsterPreviewParts)
	table.clear(self.monsterPreviewDecals)
	self.lastPreviewAppliedTrans = -1
	self.lastPreviewHlEnabled = false
	self.lastPreviewHlFill = -1
	self.lastPreviewHlOutline = -1
	self.lastPreviewSeekProgress = -1
	self.displayEmergeProgress = 0
end

local function ResolvePreviewAnimator(model: Model): Animator?
	local hum = model:FindFirstChildOfClass("Humanoid")
	if hum then
		local anim = hum:FindFirstChildOfClass("Animator")
		if anim then
			return anim
		end
	end
	local ac = model:FindFirstChildOfClass("AnimationController")
	if ac then
		local anim = ac:FindFirstChildOfClass("Animator")
		if anim then
			return anim
		end
	end
	return model:FindFirstChildWhichIsA("Animator", true)
end

local function ApplyMonsterPreviewVisual(
	self: View,
	trans: number,
	showHighlight: boolean,
	hlFillTrans: number,
	hlOutlineTrans: number
): ()
	if math.abs(trans - self.lastPreviewAppliedTrans) > 0.005 then
		self.lastPreviewAppliedTrans = trans
		for _, entry in self.monsterPreviewParts do
			if entry.part.Parent then
				entry.part.Transparency = math.clamp(math.max(entry.origTrans, trans), 0, 1)
			end
		end
		for _, entry in self.monsterPreviewDecals do
			local inst: Instance = entry.inst
			if inst.Parent then
				local nextTrans = math.clamp(math.max(entry.origTrans, trans), 0, 1)
				if inst:IsA("Decal") then
					inst.Transparency = nextTrans
				elseif inst:IsA("Texture") then
					inst.Transparency = nextTrans
				end
			end
		end
	end
	local hl = self.monsterPreviewHighlight
	if hl and hl.Parent then
		if showHighlight ~= self.lastPreviewHlEnabled then
			self.lastPreviewHlEnabled = showHighlight
			hl.Enabled = showHighlight
		end
		if showHighlight then
			if math.abs(hlFillTrans - self.lastPreviewHlFill) > 0.005 then
				self.lastPreviewHlFill = hlFillTrans
				hl.FillTransparency = hlFillTrans
			end
			if math.abs(hlOutlineTrans - self.lastPreviewHlOutline) > 0.005 then
				self.lastPreviewHlOutline = hlOutlineTrans
				hl.OutlineTransparency = hlOutlineTrans
			end
		end
	end
end

local function ComputeTargetBrushAvoid(self: View): number
	if not self.locked or not self.lastLocalPointerUV then
		return 0
	end
	local p = math.clamp(self.demoVisualProgress or self.progress, 0, 1)
	local summonCfg = Config.Horror.WallRitual.MonsterBSummon
	local t2 = summonCfg.Stage2Threshold or 0.45
	local t3 = summonCfg.Stage3Threshold or 0.80
	local coreSpan: number
	if p < t2 then
		local u = p / math.max(0.01, t2)
		coreSpan = 0.15 + 0.43 * (u ^ 0.85)
	elseif p < t3 then
		local u = (p - t2) / math.max(0.01, t3 - t2)
		coreSpan = 0.58 + 0.30 * u
	else
		local u = (p - t3) / math.max(0.01, 1 - t3)
		coreSpan = 0.88 + 0.18 * u
	end
	local outerRadius = math.clamp(0.18 + 0.28 * coreSpan, 0.24, 0.48)
	local fadeBand = 0.16
	local centerDist = (self.lastLocalPointerUV - Vector2.new(0.5, 0.5)).Magnitude
	if centerDist < outerRadius then
		return math.clamp((outerRadius - centerDist) / fadeBand, 0, 1)
	end
	return 0
end

local function StepBrushAvoidFactor(self: View, dt: number): number
	local target = ComputeTargetBrushAvoid(self)
	local rate = if target > self.smoothedBrushAvoid then 14 else 8
	local nextVal = self.smoothedBrushAvoid + (target - self.smoothedBrushAvoid) * math.clamp(dt * rate, 0, 1)
	if target == 0 and nextVal < 0.002 then
		nextVal = 0
	end
	self.smoothedBrushAvoid = nextVal
	return nextVal
end

local function GetBrushAvoidFactor(self: View): number
	return self.smoothedBrushAvoid
end

local function ComputeDistanceImpactFactor(self: View): number
	local surface = self.wallSurface
	if not surface or not surface.Parent then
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
	local factor = math.clamp(1 - (dist / HIGH_DANGER_SHAKE_RANGE) ^ 1.5, 0.15, 1)
	if self.wasLockedAtSummon then
		factor *= (Config.Horror.WallRitual.MonsterBSummon.KickedPainterImpactMultiplier or 1.35)
	end
	return factor
end

local function UpdateAbyssColorCorrection(self: View, now: number): ()
	local dur = math.max(0.1, Config.Horror.WallRitual.MonsterBSummon.ScreenVignetteDuration or 1.20)
	local active = self.abyssBurstStartedAt > 0 and self.abyssBurstStrength > 0 and (now - self.abyssBurstStartedAt) < dur
	if not active then
		if self.abyssCC and self.abyssCC.Enabled then
			self.abyssCC.Enabled = false
			self.abyssCC.Saturation = 0
			self.abyssCC.TintColor = Color3.new(1, 1, 1)
		end
		return
	end
	local cc = self.abyssCC
	if not cc or not cc.Parent then
		local existing = Lighting:FindFirstChild("AbyssalSummonCC")
		if existing and existing:IsA("ColorCorrectionEffect") then
			cc = existing
		else
			local created = Instance.new("ColorCorrectionEffect")
			created.Name = "AbyssalSummonCC"
			created.Parent = Lighting
			cc = created
		end
		self.abyssCC = cc
	end
	if cc then
		local u = math.clamp((now - self.abyssBurstStartedAt) / dur, 0, 1)
		local fade = (1 - u) ^ 1.5
		local strength = math.clamp(self.abyssBurstStrength, 0, 1.4) * fade
		cc.Enabled = true
		cc.Saturation = -0.38 * math.min(1.1, strength)
		local gb = math.clamp(1 - 0.16 * strength, 0.72, 1)
		cc.TintColor = Color3.new(1, gb, gb)
		cc.Contrast = 0.08 * strength
	end
end

local function ComputeNextVocalDelay(progress: number): number
	local summonCfg = Config.Horror.WallRitual.MonsterBSummon
	local vocals = summonCfg.RitualVocals
	local t2 = summonCfg.Stage2Threshold or 0.45
	local t3 = summonCfg.Stage3Threshold or 0.80
	local minD: number
	local maxD: number
	if progress >= t3 then
		minD = vocals.Stage3IntervalMin
		maxD = vocals.Stage3IntervalMax
	elseif progress >= t2 then
		minD = vocals.Stage2IntervalMin
		maxD = vocals.Stage2IntervalMax
	else
		minD = vocals.Stage1IntervalMin
		maxD = vocals.Stage1IntervalMax
	end
	return minD + math.random() * math.max(0.1, maxD - minD)
end

local function PickRitualVocalCue(progress: number, isEraseResist: boolean, lastCue: string?): (string, number)
	local summonCfg = Config.Horror.WallRitual.MonsterBSummon
	local vocals = summonCfg.RitualVocals
	local t2 = summonCfg.Stage2Threshold or 0.45
	local t3 = summonCfg.Stage3Threshold or 0.80
	local pool: { string }
	local baseVol: number
	if isEraseResist then
		if progress >= t3 then
			pool = { "RitualHiss", "RitualStruggle" }
			baseVol = vocals.Stage3Volume
		else
			pool = { "RitualStruggle", "RitualHiss" }
			baseVol = math.max(vocals.Stage2Volume, if progress >= t2 then vocals.Stage2Volume else vocals.Stage1Volume + 0.15)
		end
	elseif progress >= t3 then
		pool = { "RitualHiss", "RitualStruggle", "RitualGrowl" }
		baseVol = vocals.Stage3Volume
	elseif progress >= t2 then
		pool = { "RitualStruggle", "RitualGrowl", "RitualHiss" }
		baseVol = vocals.Stage2Volume
	else
		pool = { "RitualGrowl", "RitualStruggle" }
		baseVol = vocals.Stage1Volume
	end
	local filtered: { string } = {}
	for _, cue in pool do
		if cue ~= lastCue then
			table.insert(filtered, cue)
		end
	end
	local choices = if #filtered > 0 then filtered else pool
	return choices[math.random(1, #choices)], baseVol
end

local function TryPlayRitualMonsterVocal(self: View, now: number, position: Vector3?, isEraseResist: boolean): boolean
	local vocals = Config.Horror.WallRitual.MonsterBSummon.RitualVocals
	local mutexSec = vocals.MutualExclusionSeconds or 1.8
	if now - self.lastRitualAudioAt < mutexSec then
		if not isEraseResist then
			self.nextVocalAt = self.lastRitualAudioAt + mutexSec + 0.35
		end
		return false
	end
	local tpl = ModelTemplates.FindCharacter("MonsterB_Ritual")
	if not tpl then
		return false
	end
	local cue, baseVol = PickRitualVocalCue(self.progress, isEraseResist, self.lastVocalCue)
	local resolvedCue = if Audio.ResolveModelSound(tpl, cue) then cue else "Roar"
	local volMul = baseVol * (if self.locked then (vocals.LockedVolumeMultiplier or 1.15) else 1.0)
	local sound = Audio.PlayModelCue(tpl, resolvedCue, position, volMul)
	if sound then
		local jitter = vocals.PitchJitter or 0.07
		sound.PlaybackSpeed = sound.PlaybackSpeed * (1 + (math.random() * 2 - 1) * jitter)
	end
	self.lastVocalCue = cue
	self.lastRitualAudioAt = now
	self.vocalPulseUntil = now + (vocals.VisualPulseSeconds or 0.35)
	return true
end

function WallRitualClient.TriggerDemoVocal(self: View, isResist: boolean): ()
	TryPlayRitualMonsterVocal(self, os.clock(), self:GetSoundPosition(), isResist)
end

function WallRitualClient.ClearDemoEffects(self: View): ()
	self.demoPoint = nil
	self.demoErase = 0
	self.demoVisualProgress = nil
	self.demoFlatRift = false
	self.demoOcclude = false
	self.demoArcStartAngle = nil
	self.demoArcEndAngle = nil
	self.demoArcRadius = nil
	self.demoLastSparkAt = 0
	table.clear(self.demoCells)
	self.localBrush:Hide()
	HideWorldTrail(self)
	if not self.locked then
		RestoreCameraOcclusion(self)
	end
	self.textureNeedsRedraw = true
end

local function UpdateMonsterPreview(self: View, dt: number, vocalPulse: number): ()
	local model = self.monsterPreviewModel
	local surface = self.wallSurface
	if not model or not model.Parent or not surface or not surface.Parent then
		return
	end
	if self.outcome == "Summoned" then
		if not self.previewWaitingEntity or os.clock() >= self.previewHandoffDeadline then
			self.previewWaitingEntity = false
			DestroyMonsterPreview(self)
			return
		end
		local track = self.monsterPreviewTrack
		if track and math.abs(1 - self.lastPreviewSeekProgress) > 0.002 then
			self.lastPreviewSeekProgress = 1
			MonsterBRitualPose.Seek(track, 1)
		end
		local collapseSec = Config.Horror.WallRitual.MonsterBSummon.CollapseSeconds or 0.25
		local u = math.clamp(self.outcomeTime / math.max(0.05, collapseSec), 0, 1)
		local targetTrans = math.clamp(0.45 - 0.30 * u, 0.12, 0.55)
		ApplyMonsterPreviewVisual(self, targetTrans, true, 0.65 - 0.20 * u, 0.10)
		return
	end

	local effProgress = self.demoVisualProgress or self.progress
	if self.demoVisualProgress ~= nil then
		self.displayEmergeProgress += (effProgress - self.displayEmergeProgress) * math.clamp(dt * 10, 0, 1)
	else
		self.displayEmergeProgress = HorrorRules.StepRitualSummonProgress(
			self.displayEmergeProgress, self.progress, dt, self.outcome
		)
	end
	local track = self.monsterPreviewTrack
	if not track then
		return
	end
	if math.abs(self.displayEmergeProgress - self.lastPreviewSeekProgress) > 0.002 then
		if not MonsterBRitualPose.Seek(track, self.displayEmergeProgress) then
			return
		end
		self.lastPreviewSeekProgress = self.displayEmergeProgress
	end

	local emergeCurve = math.clamp(self.displayEmergeProgress ^ 0.85, 0, 1)
	local heart = SampleHeartbeat(self.heartbeatPhase)
	local brushAvoid = GetBrushAvoidFactor(self)

	local targetTrans: number
	if self.demoVisualProgress ~= nil then
		targetTrans = 0.40 - 0.12 * emergeCurve
	elseif self.locked then
		local startT = Config.Horror.WallRitual.MonsterPreviewLockedStartTransparency
		local peakT = Config.Horror.WallRitual.MonsterPreviewLockedPeakTransparency
		targetTrans = startT + (peakT - startT) * emergeCurve
		if brushAvoid > 0 then
			local avoidT = Config.Horror.WallRitual.MonsterPreviewBrushAvoidTransparency
			targetTrans = targetTrans + (avoidT - targetTrans) * brushAvoid
		end
	else
		targetTrans = Config.Horror.WallRitual.MonsterPreviewExteriorTransparency
	end
	if self.displayEmergeProgress < 0.06 then
		local emergeFade = math.clamp(self.displayEmergeProgress / 0.06, 0, 1)
		targetTrans = 1 - (1 - targetTrans) * emergeFade
	end
	self.displayPreviewAlpha += (targetTrans - self.displayPreviewAlpha) * math.clamp(dt * 12, 0, 1)

	local showHighlight = (self.displayEmergeProgress > 0.06) and (self.outcome ~= "Cleared")
	local hlOutline = if self.locked
		then math.clamp(0.75 - 0.55 * emergeCurve - 0.15 * heart + 0.50 * brushAvoid - 0.25 * vocalPulse * (1 - brushAvoid), 0.06, 0.94)
		else math.clamp(0.32 - 0.18 * heart - 0.22 * vocalPulse, 0.04, 0.40)
	local hlFill = if self.locked
		then math.clamp(0.92 - 0.18 * emergeCurve + 0.10 * brushAvoid - 0.12 * vocalPulse * (1 - brushAvoid), 0.64, 0.96)
		else math.clamp(0.65 - 0.20 * vocalPulse, 0.42, 0.72)
	ApplyMonsterPreviewVisual(self, self.displayPreviewAlpha, showHighlight, hlFill, hlOutline)
end

local PREVIEW_STRIP_PARTS: { [string]: boolean } = {
	AttackTriggerRange = true,
	AttackHitRange = true,
}

local PREVIEW_HIDDEN_HELPER_PARTS: { [string]: boolean } = {
	RootPart = true,
	VfxInstance = true,
	HumanoidRootPart = true,
}

local function CreateMonsterPreview(self: View, surface: BasePart): ()
	DestroyMonsterPreview(self)
	local template = ModelTemplates.FindCharacter("MonsterB_Ritual")
	if not template then
		return
	end
	local model = template:Clone()
	model.Name = "GroundRitualMonsterPreview"
	model.Archivable = false

	local root = model.PrimaryPart or model:FindFirstChild("HumanoidRootPart") or model:FindFirstChild("RootPart") or model:FindFirstChildWhichIsA("BasePart")
	if root then
		for _, weldName in { "RootPart_To_AttackTriggerRange", "RootPart_To_AttackHitRange" } do
			local weld = root:FindFirstChild(weldName)
			if weld then
				weld:Destroy()
			end
		end
	end

	local stripParts: { Instance } = {}
	for _, desc in model:GetDescendants() do
		if desc:IsA("BasePart") and PREVIEW_STRIP_PARTS[desc.Name] then
			table.insert(stripParts, desc)
		end
	end
	for _, part in stripParts do
		part:Destroy()
	end

	for _, desc in model:GetDescendants() do
		if desc:IsA("BasePart") then
			desc.Anchored = (desc == root)
			desc.Massless = (desc ~= root)
			desc.CanCollide = false
			desc.CanTouch = false
			desc.CanQuery = false
			desc.CastShadow = false
			if PREVIEW_HIDDEN_HELPER_PARTS[desc.Name] then
				desc.Transparency = 1
			elseif desc.Transparency < 0.99 then
				table.insert(self.monsterPreviewParts, {
					part = desc,
					origTrans = desc.Transparency,
				})
			end
		elseif desc:IsA("Decal") or desc:IsA("Texture") then
			if desc.Transparency < 0.99 then
				table.insert(self.monsterPreviewDecals, {
					inst = desc,
					origTrans = desc.Transparency,
				})
			end
		end
	end

	local hum = model:FindFirstChildOfClass("Humanoid")
	if hum then
		hum.EvaluateStateMachine = false
		hum.PlatformStand = true
		hum.AutoRotate = false
		hum.WalkSpeed = 0
		hum.DisplayDistanceType = Enum.HumanoidDisplayDistanceType.None
	end

	self.displayPreviewAlpha = 1

	local hl = Instance.new("Highlight")
	hl.Name = "RitualEmergeHighlight"
	hl.DepthMode = Enum.HighlightDepthMode.Occluded
	hl.FillColor = Color3.fromRGB(175, 18, 28)
	hl.OutlineColor = Color3.fromRGB(255, 65, 65)
	hl.FillTransparency = 0.68
	hl.OutlineTransparency = 0.30
	hl.Enabled = false
	hl.Adornee = model
	hl.Parent = model
	self.monsterPreviewHighlight = hl

	self.monsterPreviewModel = model
	model:ScaleTo(MonsterBRitualPose.ResolveScale(model:GetScale(), surface.Size))
	model:PivotTo(MonsterBRitualPose.GetGroundPivot(model, surface.CFrame, surface.Size))
	ApplyMonsterPreviewVisual(self, 1, false, 1, 1)
	model.Parent = workspace

	local animator = ResolvePreviewAnimator(model)
	if animator then
		self.monsterPreviewTrack = MonsterBRitualPose.Load(animator)
	end
end

local function ClearWallVisual(self: View): ()
	self.audioLoop = Audio.SyncLoop(self.audioLoop, nil)
	HideWorldTrail(self)
	self.shakeIntensity = 0
	self.summonShakeUntil = 0
	RestoreCameraShake(self)
	self.demoOcclude = false
	RestoreCameraOcclusion(self)
	table.clear(self.precomputedOccludedParts)
	table.clear(self.precomputedOccludedEffects)
	self.targetGroundCamPos = nil
	RestoreAllPlayers(self)
	DestroyMonsterPreview(self)
	if self.abyssVfx then
		self.abyssVfx:Destroy()
		self.abyssVfx = nil
	end
	if self.reusableSigilEditable then
		self.reusableSigilEditable:Destroy()
		self.reusableSigilEditable = nil
	end
	self.reusablePixelBuffer = nil
	table.clear(self.chunkBuffersBySize)
	if self.abyssCC then
		self.abyssCC.Enabled = false
		self.abyssCC.Saturation = 0
		self.abyssCC.TintColor = Color3.new(1, 1, 1)
		self.abyssCC.Contrast = 0
	end
	self.lastAudioStage = 1
	self.wasLockedAtSummon = false
	self.summonBurstFired = false
	self.previewWaitingEntity = false
	self.previewHandoffDeadline = 0
	self.abyssBurstStartedAt = 0
	self.abyssBurstStrength = 0
	self.nextVocalAt = 0
	self.lastVocalCue = nil
	self.lastRitualAudioAt = 0
	self.lastProgressForVocal = 0
	self.erasedRollbackAccum = 0
	self.lastEraseResistAt = 0
	self.vocalPulseUntil = 0
	if self.unregisterPrompt then
		self.unregisterPrompt()
		self.unregisterPrompt = nil
	end
	if self.prompt then
		TranslationTool.RemoveCustomAutoLocalizeGui(self.prompt)
		self.prompt:Destroy()
		self.prompt = nil
	end
	self.editableImage = nil
	self.pixelBuffer = nil
	if self.surfaceGui then
		self.surfaceGui:Destroy()
		self.surfaceGui = nil
	end
	if self.vfxPart then
		self.vfxPart:Destroy()
		self.vfxPart = nil
	end
	table.clear(self.sparkPool)
	self.sparkPoolCursor = 0
	if self.dynamicSurface then
		self.dynamicSurface:Destroy()
		self.dynamicSurface = nil
	end
	self.scorchImageLabel = nil
	self.scorchGlowImageLabel = nil
	self.baseSigilImageLabel = nil
	self.sigilImageLabel = nil
	self.pixelCache = nil
	self.cacheKey = nil
	self.glowLight = nil
	self.ambientMist = nil
	self.emberRise = nil
	self.dangerPulse = nil
	table.clear(self.cellFrames)
	table.clear(self.litCells)
	table.clear(self.pendingEraseDots)
	table.clear(self.dirtyCells)
	table.clear(self.dirtyBoxes)
	if self.pixelVisitStamp then
		buffer.fill(self.pixelVisitStamp, 0, 0)
	end
	self.fullDirty = false
	self.visitEpoch = 0
	self.lastSigilRenderAt = 0
	self.lastEyePulseAt = 0
	self.lastResiduePulseAt = 0
	self.lastFarLodUpdateAt = 0
	self.lastMidRiftUpdateAt = 0
	self.lastRiftUpdateAccumDt = 0
	self.lastFarLodAccumDt = 0
	self.lastQueuedDot = nil
	for i = 1, #self.cellCharge do
		self.cellCharge[i] = 0
		self.cellPurify[i] = 0
		self.lastRenderedCharge[i] = 0
		self.lastRenderedPurify[i] = 0
	end
	for uid, entry in self.remoteBrushes do
		entry.controller:Destroy()
		self.remoteBrushes[uid] = nil
	end
	self.percentLabel = nil
	local hudLbl = ResolveHudPercentLabel(self)
	if hudLbl then
		hudLbl.Visible = false
		hudLbl.TextTransparency = 0.06
		local stroke = hudLbl:FindFirstChildOfClass("UIStroke")
		if stroke then
			stroke.Transparency = 0
		end
	end
	self.template = nil
	self.outcome = nil
	self.outcomeTime = 0
	self.introTime = 0
	self.heartbeatPhase = 0
	self.ritualId = nil
	self.wallId = nil
	self.wallModel = nil
	self.wallSurface = nil
	self.isGroundRitual = false
	self.ritualCFrame = nil
	self.ritualSize = nil
	self.lastLocalPointerUV = nil
	self.smoothedBrushAvoid = 0
	self.sceneEffectsCache = nil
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
	local lastRenderedCharge = table.create(defaultSigil.MicroTotal, 0)
	local lastRenderedPurify = table.create(defaultSigil.MicroTotal, 0)
	local occlusionRayParams = RaycastParams.new()
	occlusionRayParams.FilterType = Enum.RaycastFilterType.Exclude
	occlusionRayParams.IgnoreWater = true
	local occlusionOverlapParams = OverlapParams.new()
	occlusionOverlapParams.FilterType = Enum.RaycastFilterType.Exclude
	local viewHolder: { owner: View? } = { owner = nil }
	local self = setmetatable({
		ui = ui,
		camera = PaintCamera.new(function(): ()
			local owner = viewHolder.owner
			if owner and not owner.locked then
				RestoreCameraOcclusion(owner)
			end
		end),
		localBrush = PaintBrush3DView.new("WallRitualLocalBrush", BRUSH_STYLE_LOCAL),
		remoteBrushes = {},
		ritualId = nil,
		wallId = nil,
		wallModel = nil,
		wallSurface = nil,
		dynamicSurface = nil,
		isGroundRitual = false,
		ritualCFrame = nil,
		ritualSize = nil,
		surfaceGui = nil,
		scorchImageLabel = nil,
		scorchGlowImageLabel = nil,
		baseSigilImageLabel = nil,
		sigilImageLabel = nil,
		editableImage = nil,
		reusableSigilEditable = nil :: EditableImage?,
		pixelBuffer = nil,
		reusablePixelBuffer = nil :: buffer?,
		chunkBuffersBySize = {},
		pixelCache = nil,
		cellFrames = {},
		percentLabel = nil,
		hudPercentLabel = nil,
		prompt = nil,
		vfxPart = nil,
		glowLight = nil,
		ambientMist = nil,
		emberRise = nil,
		dangerPulse = nil,
		sparkPool = {},
		sparkPoolCursor = 0,
		worldTrail = nil,
		litCells = {},
		cellCharge = cellCharge,
		cellPurify = cellPurify,
		lastRenderedCharge = lastRenderedCharge,
		lastRenderedPurify = lastRenderedPurify,
		dirtyCells = {},
		dirtyBoxes = {},
		fullDirty = false,
		pixelVisitStamp = nil,
		visitEpoch = 0,
		lastSigilRenderAt = 0,
		lastEyePulseAt = 0,
		lastResiduePulseAt = 0,
		lastFarLodUpdateAt = 0,
		lastMidRiftUpdateAt = 0,
		lastRiftUpdateAccumDt = 0,
		lastFarLodAccumDt = 0,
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
		occludedParts = {},
		occludedDecals = {},
		occludedTextures = {},
		occludedEffects = {},
		precomputedOccludedParts = {},
		precomputedOccludedEffects = {},
		targetGroundCamPos = nil,
		sceneEffectsCache = nil,
		occlusionRayParams = occlusionRayParams,
		occlusionOverlapParams = occlusionOverlapParams,
		nextOcclusionUpdateAt = 0,
		lastOcclusionCamCf = nil,
		lastLocalPointerUV = nil,
		smoothedBrushAvoid = 0,
		monsterPreviewModel = nil,
		monsterPreviewTrack = nil,
		monsterPreviewHighlight = nil,
		monsterPreviewParts = {},
		monsterPreviewDecals = {},
		lastPreviewAppliedTrans = -1,
		lastPreviewHlEnabled = false,
		lastPreviewHlFill = -1,
		lastPreviewHlOutline = -1,
		lastPreviewSeekProgress = -1,
		demoCells = {},
		demoErase = 0,
		demoVisualProgress = nil,
		demoFlatRift = false,
		demoOcclude = false,
		demoArcStartAngle = nil,
		demoArcEndAngle = nil,
		demoArcRadius = nil,
		demoLastSparkAt = 0,
		displayEmergeProgress = 0,
		displayPreviewAlpha = Config.Horror.WallRitual.MonsterPreviewExteriorTransparency,
		pulseTime = 0,
		outcomeTime = 0,
		abyssVfx = nil,
		abyssCC = nil,
		lastAudioStage = 1,
		wasLockedAtSummon = false,
		summonBurstFired = false,
		previewWaitingEntity = false,
		previewHandoffDeadline = 0,
		abyssBurstStartedAt = 0,
		abyssBurstStrength = 0,
		nextVocalAt = 0,
		lastVocalCue = nil,
		lastRitualAudioAt = 0,
		lastProgressForVocal = 0,
		erasedRollbackAccum = 0,
		lastEraseResistAt = 0,
		vocalPulseUntil = 0,
		shakeRenderKeyRestore = "DemonShopWallRitualCamRestore_" .. tostring(serial),
		shakeRenderKeyApply = "DemonShopWallRitualCamApply_" .. tostring(serial),
		lastAppliedShake = nil,
		shakeIntensity = 0,
		summonShakeUntil = 0,
		destroyed = false,
	}, WallRitualClient)
	viewHolder.owner = self

	RunService:BindToRenderStep(self.shakeRenderKeyRestore, Enum.RenderPriority.Camera.Value - 2, function(): ()
		RestoreCameraShake(self)
	end)
	RunService:BindToRenderStep(self.shakeRenderKeyApply, Enum.RenderPriority.Last.Value - 1, function(): ()
		ApplyCameraShake(self)
	end)

	-- 异步预热静态焦痕贴图与可复用主法阵缓冲，避免首次法阵生成单帧卡顿
	task.defer(function(): ()
		if self.destroyed then
			return
		end
		EnsureSharedScorchTextures()
		if self.destroyed then
			return
		end
		if not self.reusableSigilEditable then
			local okImg, editable = pcall(function(): EditableImage
				return AssetService:CreateEditableImage({ Size = Vector2.new(SIGIL_RES, SIGIL_RES) })
			end)
			if okImg and editable then
				if self.destroyed then
					editable:Destroy()
					return
				end
				self.reusableSigilEditable = editable
			end
		end
		if not self.reusablePixelBuffer then
			self.reusablePixelBuffer = buffer.create(SIGIL_BYTES)
		end
	end)

	return self
end

local function EnsureWallSurface(
	self: View,
	ritualId: string,
	wallId: string,
	templateId: string?,
	ritualCFrame: CFrame?,
	ritualSize: Vector3?,
	ritualStartedAt: number?
): ()
	if self.ritualId == ritualId and self.wallId == wallId and self.surfaceGui then
		return
	end
	ClearWallVisual(self)

	local wallModel: Model? = nil
	local surface: BasePart? = nil
	local isGround = false
	if ritualCFrame then
		local dyn = Instance.new("Part")
		dyn.Name = "GroundRitualSurface"
		dyn.Anchored = true
		dyn.CanCollide = false
		dyn.CanTouch = false
		dyn.CanQuery = false
		dyn.CastShadow = false
		dyn.Transparency = 1
		dyn.Archivable = false
		dyn.Size = ritualSize or Config.Horror.WallRitual.GroundSize
		dyn.CFrame = ritualCFrame
		dyn.Parent = workspace
		self.dynamicSurface = dyn
		surface = dyn
		isGround = true
	else
		wallModel = FindWallModel(wallId)
		if not wallModel then
			return
		end
		local foundSurf = wallModel:FindFirstChild("WallSurface")
		if not foundSurf or not foundSurf:IsA("BasePart") then
			return
		end
		surface = foundSurf
	end
	if not surface then
		return
	end

	self.ritualId = ritualId
	self.wallId = wallId
	self.wallModel = wallModel
	self.wallSurface = surface
	self.isGroundRitual = isGround
	self.ritualCFrame = ritualCFrame
	self.ritualSize = ritualSize
	local localUid = if Players.LocalPlayer then Players.LocalPlayer.UserId else nil
	self.localBrush:SetScaleMultiplier(GetBrushVisualScaleForUser(self, localUid))

	local attrTemplate = if wallModel then wallModel:GetAttribute(WallRitualPatternData.AttributeName) else nil
	local template = WallRitualPatternData.GetTemplate(templateId or attrTemplate)
	self.template = template
	local sigil = GetActiveSigil(self)
	local cacheKey = MakeTemplateCacheKey(template, sigil)
	self.cacheKey = cacheKey
	EnsureSourceTextureRequested(cacheKey, sigil)
	for i = 1, sigil.MicroTotal do
		self.cellCharge[i] = self.cellCharge[i] or 0
		self.cellPurify[i] = self.cellPurify[i] or 0
		self.lastRenderedCharge[i] = 0
		self.lastRenderedPurify[i] = 0
	end

	local uiRoot = ReplicatedStorage:FindFirstChild("UI")
	local sgTemplate = if uiRoot then uiRoot:FindFirstChild("WallRitualSurfaceGui") else nil
	if sgTemplate and sgTemplate:IsA("SurfaceGui") then
		local sg = sgTemplate:Clone()
		local aspect = surface.Size.X / math.max(0.1, surface.Size.Y)
		sg.SizingMode = Enum.SurfaceGuiSizingMode.FixedSize
		if aspect >= 1 then
			sg.CanvasSize = Vector2.new(math.clamp(math.round(CANVAS_BASE_RES * aspect), CANVAS_BASE_RES, CANVAS_MAX_RES), CANVAS_BASE_RES)
		else
			sg.CanvasSize = Vector2.new(CANVAS_BASE_RES, math.clamp(math.round(CANVAS_BASE_RES / aspect), CANVAS_BASE_RES, CANVAS_MAX_RES))
		end
		sg.Adornee = surface
		sg.Parent = Players.LocalPlayer:WaitForChild("PlayerGui")
		self.surfaceGui = sg

		local rootFrame = sg:FindFirstChild("RootFrame")
		local cellsLayer = if rootFrame then rootFrame:FindFirstChild("GlowCellsLayer") else nil
		local scorchImg = if rootFrame then rootFrame:FindFirstChild("ScorchImage") else nil
		local baseSigilImg = if rootFrame then rootFrame:FindFirstChild("BaseSigilImage") else nil
		local sigilImg = if rootFrame then rootFrame:FindFirstChild("SigilImage") else nil
		local pct = if rootFrame then rootFrame:FindFirstChild("PercentText") else nil
		self.percentLabel = if pct and pct:IsA("TextLabel") then pct else nil
		SyncPercentLabelVisibility(self)
		local backdrop = if rootFrame then rootFrame:FindFirstChild("BackdropLayer") else nil
		if backdrop and backdrop:IsA("GuiObject") then
			backdrop.Visible = false
		end

		if scorchImg and scorchImg:IsA("ImageLabel") then
			self.scorchImageLabel = scorchImg
			local scorchTex, scorchGlowTex = EnsureSharedScorchTextures()
			if scorchTex then
				scorchImg.ImageContent = Content.fromObject(scorchTex)
				scorchImg.ImageColor3 = Color3.fromRGB(10, 2, 4)
				scorchImg.ImageTransparency = 1
				scorchImg.Visible = true
				if scorchGlowTex and rootFrame then
					local glowLbl = rootFrame:FindFirstChild("ScorchGlowImage")
					if not glowLbl or not glowLbl:IsA("ImageLabel") then
						local created = Instance.new("ImageLabel")
						created.Name = "ScorchGlowImage"
						created.AnchorPoint = scorchImg.AnchorPoint
						created.Position = scorchImg.Position
						created.Size = scorchImg.Size
						created.BackgroundTransparency = 1
						created.ScaleType = scorchImg.ScaleType
						created.ZIndex = scorchImg.ZIndex
						created.ImageContent = Content.fromObject(scorchGlowTex)
						created.ImageColor3 = Color3.fromRGB(165, 16, 22)
						created.ImageTransparency = 1
						created.Visible = true
						created.Parent = rootFrame
						self.scorchGlowImageLabel = created
					else
						glowLbl.ImageContent = Content.fromObject(scorchGlowTex)
						glowLbl.ImageTransparency = 1
						glowLbl.Visible = true
						self.scorchGlowImageLabel = glowLbl
					end
				end
			else
				scorchImg.Visible = false
			end
		end

		if baseSigilImg and baseSigilImg:IsA("ImageLabel") then
			self.baseSigilImageLabel = baseSigilImg
			if sigil.TextureUri ~= "" then
				baseSigilImg.Image = sigil.TextureUri
				baseSigilImg.ImageColor3 = Color3.fromRGB(76, 80, 94)
				baseSigilImg.ImageTransparency = 1
				baseSigilImg.Visible = true
			else
				baseSigilImg.Visible = false
			end
		end

		if sigilImg and sigilImg:IsA("ImageLabel") then
			self.sigilImageLabel = sigilImg
			if cellsLayer and cellsLayer:IsA("GuiObject") then
				cellsLayer.Visible = false
			end
			local editable = self.reusableSigilEditable
			if not editable then
				local okImg, created = pcall(function(): EditableImage
					return AssetService:CreateEditableImage({ Size = Vector2.new(SIGIL_RES, SIGIL_RES) })
				end)
				if okImg and created then
					editable = created
					self.reusableSigilEditable = created
				end
			end
			if editable then
				self.editableImage = editable
				local pBuf: buffer = if self.reusablePixelBuffer and buffer.len(self.reusablePixelBuffer) == SIGIL_BYTES
					then self.reusablePixelBuffer
					else buffer.create(SIGIL_BYTES)
				self.reusablePixelBuffer = pBuf
				buffer.fill(pBuf, 0, 0)
				self.pixelBuffer = pBuf
				pcall(SafeWritePixels, editable, Vector2.zero, Vector2.new(SIGIL_RES, SIGIL_RES), pBuf)
				local readyCache = realCachesByKey[cacheKey]
				if readyCache then
					self.pixelCache = readyCache
					EnsureVisitStamp(self, readyCache.count)
					self.fullDirty = true
				elseif sigil.TextureUri == "" then
					local fallback = GetFallbackPixelCache(cacheKey, sigil)
					self.pixelCache = fallback
					EnsureVisitStamp(self, fallback.count)
					self.fullDirty = true
				end
				self.visitEpoch = 0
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
	prompt.MaxActivationDistance = if isGround
		then math.max(Config.Horror.WallRitual.InteractRange, math.max(surface.Size.X, surface.Size.Y) * 0.5 + 8)
		else Config.Horror.WallRitual.InteractRange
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
	if self.unregisterPrompt then
		self.unregisterPrompt()
		self.unregisterPrompt = nil
	end
	self.unregisterPrompt = FirstPersonInteractionController.RegisterTarget({
		id = "WallRitual_" .. ritualId,
		kind = "Ritual",
		targetInstance = surface,
		anchorPosition = function(): Vector3
			return surface.Position
		end,
		maxDistance = prompt.MaxActivationDistance,
		fallbackDistance = math.min(prompt.MaxActivationDistance, if isGround then 7.0 else Config.Player.Interaction.FallbackSurfaceRange or 5.5),
		getState = function()
			if self.ritualId ~= ritualId or self.locked or not surface.Parent then
				return nil
			end
			return {
				signature = "WallRitual:" .. ritualId .. ":" .. prompt.ActionText .. ":" .. prompt.ObjectText,
				actionText = prompt.ActionText,
				objectText = prompt.ObjectText,
				holdDuration = 0,
				keyCode = prompt.KeyboardKeyCode,
				gamepadKeyCode = prompt.GamepadKeyCode,
			}
		end,
		onTrigger = function(): ()
			if self.ritualId == ritualId and not self.locked then
				HorrorNet.FireRequest({
					action = "EnterWallRitual",
					ritualId = ritualId,
				})
			end
		end,
	})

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

		-- 预创建固定大小擦除火花对象池，避免每次擦除 Clone / Debris 抖动
		table.clear(self.sparkPool)
		self.sparkPoolCursor = 0
		local sparkSrc = vfx:FindFirstChild("BanishSparks")
		if sparkSrc and sparkSrc:IsA("ParticleEmitter") then
			local sparkColor = ColorSequence.new(Color3.fromRGB(225, 251, 255), Color3.fromRGB(70, 175, 255))
			for i = 1, SPARK_POOL_SIZE do
				local att = Instance.new("Attachment")
				att.Name = "BanishSparkPool_" .. tostring(i)
				att.Parent = vfx
				local em = sparkSrc:Clone()
				em.Color = sparkColor
				em.LightEmission = 0.9
				em.Enabled = false
				em.Parent = att
				table.insert(self.sparkPool, { att = att, emitter = em })
			end
		end
	end

	self.introTime = if ritualStartedAt
		then math.clamp(workspace:GetServerTimeNow() - ritualStartedAt, 0, INTRO_DURATION)
		else INTRO_DURATION
	self.textureNeedsRedraw = true
	self.lastAudioStage = 1
	self.wasLockedAtSummon = false
	self.summonBurstFired = false
	self.previewWaitingEntity = false
	self.previewHandoffDeadline = 0
	self.abyssBurstStartedAt = 0
	self.abyssBurstStrength = 0
	local initNow = os.clock()
	self.lastRitualAudioAt = initNow
	self.nextVocalAt = initNow + ComputeNextVocalDelay(self.progress)
	self.lastProgressForVocal = self.progress
	self.erasedRollbackAccum = 0
	self.lastEraseResistAt = 0
	self.vocalPulseUntil = 0
	self.lastVocalCue = nil
	if isGround then
		self.abyssVfx = AbyssalRiftVfx.new(surface)
		PrecomputeGroundOcclusion(self)
		-- 错峰延后 1 帧创建怪物预览模型，平滑生成瞬间帧耗时
		task.defer(function(): ()
			if self.destroyed or self.ritualId ~= ritualId or self.wallSurface ~= surface or self.outcome ~= nil then
				return
			end
			CreateMonsterPreview(self, surface)
		end)
	end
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
	EnsureWallSurface(
		self, snap.ritualId, snap.wallId, snap.templateId,
		snap.ritualCFrame, snap.ritualSize, snap.ritualStartedAt
	)
	table.clear(self.litCells)
	local sigil = GetActiveSigil(self)
	local total = sigil.MicroTotal
	if snap.litBits then
		local unpacked = HorrorRules.UnpackLitBits(snap.litBits, total)
		for id in unpacked do
			self.litCells[id] = true
			if isNew then
				self.cellCharge[id] = 1
			end
		end
	else
		for _, id in snap.litIndices do
			self.litCells[id] = true
			if isNew then
				self.cellCharge[id] = 1
			end
		end
	end
	self.progress = snap.progress
	if isNew then
		self.displayEmergeProgress = math.clamp(snap.progress, 0, 1)
	end
	self.textureNeedsRedraw = true
	RefreshPercentText(self)
end

function WallRitualClient.NotifyMonsterBReady(self: View): ()
	if self.previewWaitingEntity or self.monsterPreviewModel then
		self.previewWaitingEntity = false
		DestroyMonsterPreview(self)
	end
end

function WallRitualClient.ApplyState(self: View, notice: HorrorTypes.HorrorNotify): ()
	local state = notice.ritualState
	if state == "Cleared" or state == "Summoned" then
		if not self.ritualId or notice.ritualId ~= self.ritualId or self.outcome then
			return
		end
		local wasLocked = self.locked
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
			self.progress = 1
			self.wasLockedAtSummon = wasLocked
			self.summonBurstFired = false
			local summonCfg = Config.Horror.WallRitual.MonsterBSummon
			local handoffTimeout = summonCfg.PreviewHandoffTimeoutSeconds or 0.85
			local collapseSec = summonCfg.CollapseSeconds or 0.25
			local burstSec = summonCfg.BurstSeconds or 0.45
			self.summonShakeUntil = os.clock() + collapseSec + burstSec + 0.15
			if self.monsterPreviewModel then
				self.previewWaitingEntity = true
				self.previewHandoffDeadline = os.clock() + handoffTimeout
			else
				self.previewWaitingEntity = false
			end
			Audio.Play("RitualCollapse", self:GetSoundPosition(), Config.Horror.Sounds.RitualCollapse)
			if self.abyssVfx then
				self.abyssVfx:TriggerCollapse()
			end
		end
		RefreshPercentText(self)
		self.textureNeedsRedraw = true
		return
	elseif state ~= "Active" then
		return
	end
	local isNew = self.ritualId ~= notice.ritualId
	if notice.ritualId and notice.wallId then
		EnsureWallSurface(
			self, notice.ritualId, notice.wallId, notice.templateId,
			notice.ritualCFrame, notice.ritualSize, notice.ritualStartedAt
		)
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
	if isNew then
		for id in self.litCells do
			self.cellCharge[id] = 1
		end
	end
	if notice.progress then
		self.progress = notice.progress
		if isNew then
			self.displayEmergeProgress = math.clamp(notice.progress, 0, 1)
		end
	end
	RefreshPercentText(self)
	self.textureNeedsRedraw = true
end

local function EmitEraseSparksForDots(self: View, dots: { HorrorTypes.WallRitualEraseDot }): ()
	local surface = self.wallSurface
	local pool = self.sparkPool
	local poolSize = #pool
	if not surface or poolSize == 0 then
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
		self.sparkPoolCursor = (self.sparkPoolCursor % poolSize) + 1
		local entry = pool[self.sparkPoolCursor]
		if entry.att.Parent and entry.emitter.Parent then
			entry.att.WorldPosition = position + normal * 0.05
			entry.emitter:Emit(5)
		end
		emitted += 1
	end
end

local function ApplyErasedCell(self: View, id: number): ()
	if self.litCells[id] then
		self.cellPurify[id] = 1
	end
	self.litCells[id] = nil
	if self.introTime < INTRO_DURATION then
		self.cellCharge[id] = 0
	end
end

function WallRitualClient.ApplyDelta(self: View, notice: HorrorTypes.HorrorNotify): ()
	if not notice.ritualId or notice.ritualId ~= self.ritualId then
		return
	end
	if notice.eraseDots and #notice.eraseDots > 0 then
		local baseRadius = GetBaseBrushRadiusUV(self)
		local sigil = GetActiveSigil(self)
		local gridSize = sigil.MicroGridSize
		local microMap = sigil.MicroMap
		for _, dot in notice.eraseDots do
			local dotRadius = baseRadius * math.clamp(dot.radiusScale or 1, 0.5, 3.0)
			local hits = HorrorRules.FindMicroCellsInRadius(dot.u, dot.v, dotRadius, gridSize, microMap)
			for _, mid in hits do
				ApplyErasedCell(self, mid)
			end
		end
		EmitEraseSparksForDots(self, notice.eraseDots)
	elseif notice.erasedCells then
		for _, id in notice.erasedCells do
			ApplyErasedCell(self, id)
		end
	end
	if notice.addedCells then
		for _, id in notice.addedCells do
			self.litCells[id] = true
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
	local brushScale = GetBrushVisualScaleForUser(self, uid)
	if not entry then
		entry = {
			controller = PaintBrush3DView.new("RemoteWallBrush_" .. tostring(uid), BRUSH_STYLE_REMOTE, brushScale, ResolveBrushTemplateByUser(uid)),
			lastSeenAt = os.clock(),
		}
		self.remoteBrushes[uid] = entry
	else
		entry.controller:SetTemplateName(ResolveBrushTemplateByUser(uid))
		entry.controller:SetScaleMultiplier(brushScale)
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
	UIManager.SetExternalMouseUnlock("WallRitual", locked, locked)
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
		if self.isGroundRitual and self.wallSurface then
			local camPose = ComputeGroundCameraPose(self)
			if camPose then
				if next(self.precomputedOccludedParts) == nil then
					PrecomputeGroundOcclusion(self)
				end
				-- 在相机起飞前先执行 0ms 隐藏（self.locked 已置为 true，Enter 内部 Restore 回调不会误恢复）
				UpdateCameraOcclusion(self, true, true)
				self.camera:Enter(camPose, Config.Horror.WallRitual.GroundCameraFov)
			end
		elseif self.wallModel then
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
		PaintEffects2D.HideRangeRing("WallRitual")
		self.ui:SetHorrorState(false, false, nil)
		self.camera:Exit(false)
		if self.camera.saved == nil then
			RestoreCameraOcclusion(self)
		end
		RestoreAllPlayers(self)
		self.localBrush:Hide()
		self.smoothedBrushAvoid = 0
	end
	SyncPercentLabelVisibility(self)
	RefreshPercentText(self)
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
			ApplyErasedCell(self, mid)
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
		local rawPt = UserInputService:GetMouseLocation()
		self.pointerScreen = rawPt
		local aimPt = if self.wallSurface then OffsetScreenToBrushCenter(self, self.wallSurface, rawPt) else rawPt
		self.drawPointer = aimPt
		self.lastQueuedDot = nil
		if self.wallSurface then
			EraseAtScreenPoint(self, self.wallSurface, aimPt)
		end
	elseif input.UserInputType == Enum.UserInputType.Touch then
		self.drawing = true
		self.activeTouch = input
		local rawPt = Vector2.new(input.Position.X, input.Position.Y) + GuiService:GetGuiInset()
		self.pointerScreen = rawPt
		local aimPt = if self.wallSurface then OffsetScreenToBrushCenter(self, self.wallSurface, rawPt) else rawPt
		self.drawPointer = aimPt
		self.lastQueuedDot = nil
		if self.wallSurface then
			EraseAtScreenPoint(self, self.wallSurface, aimPt)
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

function WallRitualClient.GetTensionProgress(self: View): number
	if self.ritualId == nil or self.outcome == "Cleared" then
		return 0
	end
	if self.outcome == "Summoned" then
		return 1
	end
	return math.clamp(self.progress, 0, 1)
end

function WallRitualClient.GetLockedPressure(self: View): number
	local lockedP = if self.locked and self.ritualId and not self.outcome then math.clamp(self.progress, 0, 1) else 0
	local burstP = 0
	if self.abyssBurstStartedAt > 0 and self.abyssBurstStrength > 0 then
		local dur = math.max(0.1, Config.Horror.WallRitual.MonsterBSummon.ScreenVignetteDuration or 1.20)
		local elapsed = os.clock() - self.abyssBurstStartedAt
		if elapsed >= 0 and elapsed < dur then
			local fade = (1 - elapsed / dur) ^ 1.4
			burstP = math.clamp(0.25 + 0.75 * self.abyssBurstStrength * fade, 0, 1)
		end
	end
	return math.max(lockedP, burstP)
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
	local distFactor = ComputeDistanceImpactFactor(self)
	if distFactor <= 0 then
		return 0
	end
	if isSummonBurst then
		local collapseSec = Config.Horror.WallRitual.MonsterBSummon.CollapseSeconds or 0.25
		local phaseMul = if self.outcomeTime < collapseSec then 0.55 else 1.45
		return phaseMul * distFactor
	end
	local dangerFactor = math.clamp((self.progress - Config.Horror.WallRitual.HighDangerThreshold)
		/ math.max(0.01, 1 - Config.Horror.WallRitual.HighDangerThreshold), 0.25, 1)
	return dangerFactor * distFactor
end

function WallRitualClient.Update(self: View, dt: number): ()
	local now = os.clock()
	UpdateAbyssColorCorrection(self, now)

	local position = self:GetSoundPosition()
	local loopName: string? = nil
	if position and self.ritualId and not self.outcome then
		if self.isGroundRitual then
			loopName = Audio.Cue("RitualRiftLoop", Config.Horror.Sounds.RitualRiftLoop)
		else
			loopName = if self.progress >= Config.Horror.WallRitual.HighDangerThreshold then "RitualDanger" else "RitualHum"
		end
	end
	self.audioLoop = Audio.SyncLoop(self.audioLoop, loopName, position)
	if self.audioLoop and self.isGroundRitual and not self.outcome then
		local pClamped = math.clamp(self.progress, 0, 1)
		Audio.SetLoopTuning(self.audioLoop, 0.90 + 0.35 * pClamped, 0.75 + 0.65 * pClamped)
	end

	StepWorldTrail(self)

	local realCache = if self.cacheKey then realCachesByKey[self.cacheKey] else nil
	if realCache and (not self.pixelCache or not self.pixelCache.isRealTexture) then
		self.pixelCache = realCache
		EnsureVisitStamp(self, realCache.count)
		self.visitEpoch = 0
		self.fullDirty = true
		self.textureNeedsRedraw = true
	end

	self.pulseTime += dt
	local heartHz = 1.05 + 1.30 * math.clamp(self.progress, 0, 1)
	self.heartbeatPhase = (self.heartbeatPhase + dt * heartHz) % 1

	if self.outcome then
		self.outcomeTime += dt
		local totalDuration = if self.outcome == "Cleared" then CLEARED_HOLD_SECONDS else SUMMONED_TOTAL_SECONDS
		if self.outcomeTime >= totalDuration then
			ClearWallVisual(self)
			return
		end
		if self.outcome == "Summoned" then
			local summonCfg = Config.Horror.WallRitual.MonsterBSummon
			local collapseSec = summonCfg.CollapseSeconds or 0.25
			local burstSec = summonCfg.BurstSeconds or 0.45
			if not self.summonBurstFired and self.outcomeTime >= collapseSec then
				self.summonBurstFired = true
				Audio.Play("RitualSummon", position, Config.Horror.Sounds.RitualSummon)
				self.abyssBurstStartedAt = now
				self.abyssBurstStrength = ComputeDistanceImpactFactor(self)
				if self.abyssVfx then
					self.abyssVfx:TriggerBurst()
				end
				if self.vfxPart then
					local burst = self.vfxPart:FindFirstChild("SummonBurst")
					if burst and burst:IsA("ParticleEmitter") then
						burst:Emit(28)
					end
					if self.dangerPulse then
						self.dangerPulse:Emit(2)
					end
				end
			end
			if self.abyssVfx then
				self.abyssVfx:UpdateSummoned(dt, self.outcomeTime, collapseSec, burstSec, totalDuration)
			end
		elseif self.abyssVfx then
			self.abyssVfx:UpdateCleared(self.outcomeTime, totalDuration)
		end
		if self.percentLabel or ResolveHudPercentLabel(self) then
			local fadeStart = if self.outcome == "Cleared" then 0.55 else SUMMONED_FLASH_SECONDS
			local fade = math.clamp((self.outcomeTime - fadeStart) / math.max(0.1, totalDuration - fadeStart), 0, 1)
			ApplyPercentFade(self.percentLabel, fade)
			ApplyPercentFade(ResolveHudPercentLabel(self), fade)
		end
		SyncWorldSpaceVfx(self)
		UpdateMonsterPreview(self, dt, 0)
		UpdateNativeLayerEffects(self)
		self.shakeIntensity = ComputeDesiredShake(self)
		return
	end

	if not self.ritualId then
		RestoreCameraOcclusion(self)
		self.shakeIntensity = 0
		return
	end

	UpdateCameraOcclusion(self)

	-- 1. 推进连续入场与格子充能/净化闪光动画
	local animating = true -- 心跳脉动与暗黑呼吸持续进行
	local introActive = self.introTime < INTRO_DURATION
	local sigil = GetActiveSigil(self)
	local totalCells = sigil.MicroTotal
	for i = 1, totalCells do
		local target = if self.litCells[i] and not self.demoCells[i] then 1 else 0
		local cur = self.cellCharge[i] or 0
		if cur ~= target then
			if introActive then
				cur = target
			elseif cur < target then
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
	local steppedLocalBrush = false
	local demoCam = workspace.CurrentCamera
	if self.demoPoint and self.wallSurface and demoCam then
		-- 只驱动画笔模型与拖尾，教学不经过输入采样与联网擦除。
		local uid = if Players.LocalPlayer then Players.LocalPlayer.UserId else nil
		local normal = self.wallSurface.CFrame.LookVector
		local demoScale = GetDemoBrushDistanceScale(self, demoCam.CFrame.Position, normal)
		self.localBrush:SetTemplateName(ResolveBrushTemplateByUser(uid))
		self.localBrush:SetScaleMultiplier(GetBrushVisualScaleForUser(self, uid) * demoScale)
		self.localBrush:SetRangeRingRadius(nil)
		self.localBrush:SetLocalState(self.demoPoint, normal, true, true,
			demoCam.CFrame.RightVector, demoCam.CFrame.UpVector, true)
		UpdateWorldTrail(self, self.demoPoint, normal, demoScale)
	elseif self.locked and self.wallSurface then
		local surface = self.wallSurface
		local screenPt = self.pointerScreen
		if not screenPt and UserInputService.PreferredInput == Enum.PreferredInput.KeyboardAndMouse then
			screenPt = UserInputService:GetMouseLocation()
		end
		local aimScreenPt = if screenPt then OffsetScreenToBrushCenter(self, surface, screenPt) else nil

		local activeScreenPt = aimScreenPt
		if self.drawing and aimScreenPt then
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
			local prevDrawPt = self.drawPointer or aimScreenPt
			local localUid = if Players.LocalPlayer then Players.LocalPlayer.UserId else nil
			local localSkinId = ResolveBrushSkinIdByUser(localUid)
			local brushSpeedMult = ProfileRules.ComputeWallRitualSpeedMultiplier(localSkinId, GetLocalBrushSpeedLevel())
			local speedScale = math.max(0.05, Config.Horror.WallRitual.EraseSpeedScale) * brushSpeedMult
			local nextDrawPt = PaintBrushContact.StepPointer(prevDrawPt, aimScreenPt, dt, viewport, hasLitAt, speedScale)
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
			self.lastLocalPointerUV = Vector2.new(u, v)
			local cam = workspace.CurrentCamera
			local camRight = if cam then cam.CFrame.RightVector else Vector3.xAxis
			local camUp = if cam then cam.CFrame.UpVector else Vector3.yAxis
			local normal = surface.CFrame.LookVector
			local localUid = if Players.LocalPlayer then Players.LocalPlayer.UserId else nil
			local ringRadiusStuds = GetBrushRadiusUV(self) * math.min(surface.Size.X, surface.Size.Y)
			self.localBrush:SetTemplateName(ResolveBrushTemplateByUser(localUid))
			self.localBrush:SetScaleMultiplier(GetBrushVisualScaleForUser(self, localUid))
			self.localBrush:SetRangeRingRadius(ringRadiusStuds)
			self.localBrush:SetLocalState(worldHit, normal, self.drawing, true, camRight, camUp, true)
			self.localBrush:Step(dt)
			steppedLocalBrush = true
			local ringAnchorWorld = self.localBrush:GetTipWorldPosition() or worldHit
			PaintEffects2D.UpdateRangeRing(ringAnchorWorld, ringRadiusStuds, BRUSH_STYLE_LOCAL.color, self.drawing, true, true, "WallRitual")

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
			self.lastLocalPointerUV = nil
			self.localBrush:Hide()
			PaintEffects2D.HideRangeRing("WallRitual")
			HideWorldTrail(self)
		end

		if now - self.lastEraseSentAt >= Config.Horror.WallRitual.EraseBatchInterval and #self.pendingEraseDots > 0 then
			self.lastEraseSentAt = now
			local localUid = if Players.LocalPlayer then Players.LocalPlayer.UserId else nil
			local localSkinId = ResolveBrushSkinIdByUser(localUid)
			local brushCfg = ResolveBrushConfigByUser(localUid)
			local brushSpeedMult = ProfileRules.ComputeWallRitualSpeedMultiplier(localSkinId, GetLocalBrushSpeedLevel())
			local baseBatch = if brushCfg.ritualSpeedScale > 1 then Config.PermanentTuning.MasterBrushRitualMaxDotsPerPacket else 24
			local maxBatch = math.clamp(math.max(baseBatch, math.ceil(24 * brushSpeedMult)), 24, 48)
			local count = math.min(#self.pendingEraseDots, maxBatch)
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
		self.lastLocalPointerUV = nil
		self.localBrush:Hide()
		HideWorldTrail(self)
	end

	-- 3. 距离 LOD + 刷入纹理、世界空间 VFX、深渊立体裂隙、召唤期怪物压迫发声与危险提示
	local distToSurface = math.huge
	if self.wallSurface and self.wallSurface.Parent then
		local lp = Players.LocalPlayer
		local char = if lp then lp.Character else nil
		local root = if char then char:FindFirstChild("HumanoidRootPart") else nil
		local cam = workspace.CurrentCamera
		local refPos = if root and root:IsA("BasePart")
			then root.Position
			elseif cam then cam.CFrame.Position
			else nil
		if refPos then
			distToSurface = (refPos - self.wallSurface.Position).Magnitude
		end
	end
	local isNearLod = self.locked or distToSurface <= LOD_NEAR_DIST
	local isFarLod = not self.locked and workspace:GetAttribute("NightFilmKind") ~= "Seal" and distToSurface > LOD_FAR_DIST

	if introActive then
		self.introTime = math.min(INTRO_DURATION, self.introTime + dt)
	end

	local allowFarStep = true
	local farStepDt = dt
	if isFarLod then
		self.lastFarLodAccumDt += dt
		if now - self.lastFarLodUpdateAt >= FAR_LOD_UPDATE_INTERVAL then
			self.lastFarLodUpdateAt = now
			farStepDt = self.lastFarLodAccumDt
			self.lastFarLodAccumDt = 0
		else
			allowFarStep = false
		end
	else
		self.lastFarLodAccumDt = 0
	end

	if allowFarStep or introActive or self.fullDirty then
		UpdateNativeLayerEffects(self)
		RefreshPercentText(self)
		SyncWorldSpaceVfx(self)
	end

	local sigilInterval = if self.locked
		then SIGIL_RENDER_INTERVAL_LOCKED
		elseif isNearLod then SIGIL_RENDER_INTERVAL_NEAR
		else SIGIL_RENDER_INTERVAL_FAR
	local shouldRenderSigil = self.fullDirty or (not isFarLod and (now - self.lastSigilRenderAt >= sigilInterval))
	if shouldRenderSigil and (animating or self.textureNeedsRedraw or self.fullDirty) then
		self.lastSigilRenderAt = now
		self.textureNeedsRedraw = false
		RenderSigilPixels(self, now, isNearLod)
	end

	local summonCfg = Config.Horror.WallRitual.MonsterBSummon
	local vocalsCfg = summonCfg.RitualVocals
	if self.isGroundRitual then
		if self.progress < self.lastProgressForVocal then
			self.erasedRollbackAccum += (self.lastProgressForVocal - self.progress)
		else
			self.erasedRollbackAccum = math.max(0, self.erasedRollbackAccum - dt * 0.02)
		end
		self.lastProgressForVocal = self.progress

		if self.erasedRollbackAccum >= (vocalsCfg.EraseRollbackThreshold or 0.08)
			and now - self.lastEraseResistAt >= (vocalsCfg.EraseResistCooldown or 5.0)
		then
			if TryPlayRitualMonsterVocal(self, now, position, true) then
				self.erasedRollbackAccum = 0
				self.lastEraseResistAt = now
			end
		elseif now >= self.nextVocalAt then
			if TryPlayRitualMonsterVocal(self, now, position, false) then
				self.nextVocalAt = now + ComputeNextVocalDelay(self.progress)
			end
		end
	end

	local pulseDur = math.max(0.05, vocalsCfg.VisualPulseSeconds or 0.35)
	local vocalPulse = if now < self.vocalPulseUntil
		then math.clamp((self.vocalPulseUntil - now) / pulseDur, 0, 1)
		else 0

	StepBrushAvoidFactor(self, dt)
	if allowFarStep then
		UpdateMonsterPreview(self, farStepDt, vocalPulse)
	end
	if self.abyssVfx then
		local t2 = summonCfg.Stage2Threshold or 0.45
		local t3 = summonCfg.Stage3Threshold or 0.80
		local stage = if self.progress >= t3 then 3 elseif self.progress >= t2 then 2 else 1
		if stage > self.lastAudioStage then
			self.lastAudioStage = stage
			self.lastRitualAudioAt = now
			Audio.Play("RitualTentacleCreep", position, Config.Horror.Sounds.RitualTentacleCreep)
		elseif stage < self.lastAudioStage then
			self.lastAudioStage = stage
		end
		local effProgress = self.demoVisualProgress or self.progress
		local riftLocked = if self.demoVisualProgress ~= nil then self.demoFlatRift else self.locked
		if isNearLod or self.demoVisualProgress ~= nil then
			self.lastRiftUpdateAccumDt = 0
			self.abyssVfx:UpdateActive(dt, effProgress, SampleHeartbeat(self.heartbeatPhase), riftLocked, GetBrushAvoidFactor(self), vocalPulse)
		elseif isFarLod then
			if allowFarStep then
				self.abyssVfx:UpdateActive(farStepDt, effProgress, SampleHeartbeat(self.heartbeatPhase), riftLocked, 0, vocalPulse)
			end
		else
			self.lastRiftUpdateAccumDt += dt
			if now - self.lastMidRiftUpdateAt >= MID_RIFT_UPDATE_INTERVAL then
				self.lastMidRiftUpdateAt = now
				local accumDt = self.lastRiftUpdateAccumDt
				self.lastRiftUpdateAccumDt = 0
				self.abyssVfx:UpdateActive(accumDt, effProgress, SampleHeartbeat(self.heartbeatPhase), riftLocked, 0, vocalPulse)
			end
		end
	end
	self.shakeIntensity = ComputeDesiredShake(self)

	if not steppedLocalBrush then
		self.localBrush:Step(dt)
	end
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
	local hudLbl = ResolveHudPercentLabel(self)
	if hudLbl then
		hudLbl.Visible = false
		hudLbl.TextTransparency = 0.06
		local stroke = hudLbl:FindFirstChildOfClass("UIStroke")
		if stroke then
			stroke.Transparency = 0
		end
	end
	self.hudPercentLabel = nil
	UIManager.SetExternalMouseUnlock("WallRitual", false)
	if self.reusableSigilEditable then
		self.reusableSigilEditable:Destroy()
		self.reusableSigilEditable = nil
	end
	self.reusablePixelBuffer = nil
	table.clear(self.chunkBuffersBySize)
	if self.abyssCC then
		self.abyssCC:Destroy()
		self.abyssCC = nil
	end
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
