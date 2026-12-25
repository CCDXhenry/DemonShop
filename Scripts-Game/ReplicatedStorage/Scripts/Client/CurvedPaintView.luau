-- 曲面图腾遮罩画层：RGBA 彩色图腾原图合成、淡暗紫底色填充引导、温和落笔提亮、64×64 脏块提交与同批镜像共享
--!strict
local AssetService = game:GetService("AssetService")
local Curve = require(script.Parent.Parent.Shared.CurvedSurface)
local Data = require(script.Parent.Parent.Shared.BodySurfaceData)
local Config = require(script.Parent.Parent.Shared.GameConfig)
local Types = require(script.Parent.Parent.Shared.GameTypes)
local TotemConfig = require(script.Parent.Parent.Shared.RuneTotemConfig)
local MaskData = require(script.Parent.Parent.Shared.RuneTotemMaskData)

local View = {}
View.__index = View

type DirtyBox = { minX: number, minY: number, maxX: number, maxY: number }
type FlashBatch = { pixels: { number }, bornAt: number, lastStep: number, duration: number?, intensity: number?, attackSeconds: number?, holdSeconds: number? }
type QueuedOp = {
	mode: string,
	dotX: number?,
	dotY: number?,
	dotRadius: number?,
	partName: string?,
	waveProgress: number?,
	flash: boolean?,
}
type TotemLookup = {
	size: number,
	maskPixels: buffer,
	rxBuf: buffer,
	ryBuf: buffer,
	hasPos: buffer,
	totemIndices: { number },
	coreIndices: { number },
	waveBuckets: { [number]: { number } },
	flowWaveBuckets: { [number]: { number } },
	grid: { [number]: { number } },
	partPixels: { [string]: { number } },
	partIds: buffer,
	partNames: { string },
	minX: number,
	maxX: number,
	minY: number,
	maxY: number,
}
type AssistHighlight = {
	partName: string,
	sweep: boolean,
	gapColor: Color3,
}
type Texture = {
	image: EditableImage,
	overlayOnly: boolean,
	baseUri: string?,
	basePixels: buffer?,
	totem: TotemLookup,
	totemId: string,
	effects: Config.RuneTotemEffects,
	activated: buffer,
	pixels: buffer,
	size: number,
	chunkGrid: number,
	model: Model,
	dirty: boolean,
	fullDirty: boolean,
	dirtyBoxes: { [number]: DirtyBox },
	flashes: { FlashBatch },
	used: number,
	rebuilding: boolean,
	waveCursor: number,
	flowTailR: number,
	flowTailG: number,
	flowTailB: number,
	flowCoreR: number,
	flowCoreG: number,
	flowCoreB: number,
	flowBuckets: { [number]: boolean },
	flowPeakBucket: number?,
	flowLastTick: number,
	unlockedFlowPartIds: { [number]: boolean },
	unlockedFlowCount: number,
	hasActivated: boolean,
	assistHighlight: AssistHighlight?,
	overlayAppearance: SurfaceAppearance?,
	overlayLoading: boolean?,
}
type Diagnostics = { submitted: number, completed: number, scanned: number, commits: number, commitSeconds: number }

local DirtyChunkSize = 64
local MaxSeparateDirtyCommits = 24
local GridN = 64
local FlashSteps = 32
local MaxActiveFlashBatches = 24
local FlashCoalesceWindow = 0.02
local SacrificeSteps = 10
local FrontNormalMinZ = 0.08
local OpsPerBudgetSlice = 32
local AssistDefaultGapColor = Color3.fromRGB(255, 166, 63)
local AssistWarmGapColor = Color3.fromRGB(255, 196, 24)

export type View = typeof(setmetatable({} :: {
	textures: { [string]: Texture },
	mirrors: { [string]: string },
	models: { [string]: Model },
	records: { [string]: { [string]: Types.VisualSegment } },
	queue: { [string]: { QueuedOp } },
	heads: { [string]: number },
	totemIds: { [string]: string },
	alwaysShow: { [string]: boolean },
	activatedAll: { [string]: boolean },
	waveTargets: { [string]: number },
	retryAfter: { [string]: number },
	active: string?,
	failed: boolean,
	diagnostics: Diagnostics?,
	sacrifice: { [string]: number? },
	sacrificeStep: { [string]: number },
	baseAtlases: { [string]: { [number]: buffer } },
	baseAtlasRetry: { [string]: number },
	totemAssets: { [string]: { [number]: TotemLookup } },
	totemAssetRetry: { [string]: number },
	guideAtlases: { [string]: buffer },
	prewarmBaseUris: { [string]: boolean },
	prewarmRequested: boolean,
	gpuWarmed: boolean,
}, View))

local PrerenderReadyGuides: (self: View) -> ()

function View.new(): View
	return setmetatable({
		textures = {},
		mirrors = {},
		models = {},
		records = {},
		queue = {},
		heads = {},
		totemIds = {},
		alwaysShow = {},
		activatedAll = {},
		waveTargets = {},
		retryAfter = {},
		active = nil,
		failed = false,
		sacrifice = {},
		sacrificeStep = {},
		baseAtlases = {},
		baseAtlasRetry = {},
		totemAssets = {},
		totemAssetRetry = {},
		guideAtlases = {},
		prewarmBaseUris = {},
		prewarmRequested = false,
		gpuWarmed = false,
	}, View)
end

local function SetModelTexture(model: Model, image: EditableImage?, overlayTemplate: SurfaceAppearance?): ()
	if model:GetAttribute("PaintOverlayOnly") == true then
		local show = image ~= nil and overlayTemplate ~= nil
		local transparency = if show then 0 else 1
		for _, part in model:GetChildren() do
			if part:IsA("MeshPart") and Curve.IsPart(part) then
				part.Transparency = transparency
				part.TextureContent = Content.none
				local existing = part:FindFirstChild("RuneOverlayAppearance")
				if existing and existing:IsA("SurfaceAppearance") then
					existing:Destroy()
				end
				if show and overlayTemplate then
					local clone = overlayTemplate:Clone()
					clone.Name = "RuneOverlayAppearance"
					clone.AlphaMode = Enum.AlphaMode.Transparency
					clone.Parent = part
				end
			end
		end
		return
	end
	local baseAtlas = model:GetAttribute("PaintBaseTexture")
	local content = if image then Content.fromObject(image)
		elseif type(baseAtlas) == "string" then Content.fromUri(baseAtlas) else Content.none
	for _, part in model:GetChildren() do
		if part:IsA("MeshPart") and Curve.IsPart(part) then
			part.TextureContent = content
		end
	end
end

local function SetTexture(self: View, id: string, model: Model, image: EditableImage?, overlayTemplate: SurfaceAppearance?): ()
	SetModelTexture(model, image, overlayTemplate)
	for mirror, source in self.mirrors do
		local follower = self.models[mirror]
		if source == id and follower then
			SetModelTexture(follower, image, overlayTemplate)
		end
	end
end

local function EnsureOverlayAppearance(self: View, id: string, texture: Texture): ()
	if not texture.overlayOnly or texture.overlayAppearance or texture.overlayLoading then
		return
	end
	texture.overlayLoading = true
	local image = texture.image
	task.spawn(function()
		local ok, created = pcall(function(): SurfaceAppearance?
			return (AssetService :: any):CreateSurfaceAppearanceAsync({
				ColorMap = Content.fromObject(image),
			})
		end)
		texture.overlayLoading = false
		if not ok or not created or typeof(created) ~= "Instance" or not created:IsA("SurfaceAppearance") then
			warn("[Paint] CreateSurfaceAppearanceAsync failed:", created)
			return
		end
		if self.textures[id] ~= texture then
			created:Destroy()
			return
		end
		created.Name = "RuneOverlayAppearance"
		created.AlphaMode = Enum.AlphaMode.Transparency
		texture.overlayAppearance = created
		if not texture.rebuilding then
			SetTexture(self, id, texture.model, texture.image, created)
		end
	end)
end

local function SampleFrontProjectionPixel(
	rawPixels: buffer,
	rawWidth: number,
	rawHeight: number,
	u: number,
	v: number
): (number, number, number, number)
	local fx = math.clamp(u, 0, 1) * (rawWidth - 1)
	local fy = math.clamp(v, 0, 1) * (rawHeight - 1)
	local x0 = math.floor(fx)
	local y0 = math.floor(fy)
	local x1 = math.min(rawWidth - 1, x0 + 1)
	local y1 = math.min(rawHeight - 1, y0 + 1)
	local tx = fx - x0
	local ty = fy - y0

	local w00 = (1 - tx) * (1 - ty)
	local w10 = tx * (1 - ty)
	local w01 = (1 - tx) * ty
	local w11 = tx * ty

	local o00 = (y0 * rawWidth + x0) * 4
	local o10 = (y0 * rawWidth + x1) * 4
	local o01 = (y1 * rawWidth + x0) * 4
	local o11 = (y1 * rawWidth + x1) * 4

	local a00 = buffer.readu8(rawPixels, o00 + 3)
	local a10 = buffer.readu8(rawPixels, o10 + 3)
	local a01 = buffer.readu8(rawPixels, o01 + 3)
	local a11 = buffer.readu8(rawPixels, o11 + 3)

	local alpha = a00 * w00 + a10 * w10 + a01 * w01 + a11 * w11
	if alpha <= 0.5 then
		return 0, 0, 0, 0
	end
	local wt00, wt10, wt01, wt11 = a00 * w00, a10 * w10, a01 * w01, a11 * w11
	local wSum = wt00 + wt10 + wt01 + wt11
	if wSum <= 1e-4 then
		return 0, 0, 0, 0
	end
	local r = (buffer.readu8(rawPixels, o00) * wt00 + buffer.readu8(rawPixels, o10) * wt10 + buffer.readu8(rawPixels, o01) * wt01 + buffer.readu8(rawPixels, o11) * wt11) / wSum
	local g = (buffer.readu8(rawPixels, o00 + 1) * wt00 + buffer.readu8(rawPixels, o10 + 1) * wt10 + buffer.readu8(rawPixels, o01 + 1) * wt01 + buffer.readu8(rawPixels, o11 + 1) * wt11) / wSum
	local b = (buffer.readu8(rawPixels, o00 + 2) * wt00 + buffer.readu8(rawPixels, o10 + 2) * wt10 + buffer.readu8(rawPixels, o01 + 2) * wt01 + buffer.readu8(rawPixels, o11 + 2) * wt11) / wSum
	return math.clamp(math.floor(r + 0.5), 0, 255),
		math.clamp(math.floor(g + 0.5), 0, 255),
		math.clamp(math.floor(b + 0.5), 0, 255),
		math.clamp(math.floor(alpha + 0.5), 0, 255)
end

local function ScalePixels(pixels: buffer, width: number, height: number, target: number): buffer
	if target == width and target == height then
		return pixels
	end
	local scaled = buffer.create(target * target * 4)
	if width == target * 2 and height == target * 2 then
		for y = 0, target - 1 do
			local sy = y * 2
			local row0 = sy * width
			local row1 = (sy + 1) * width
			local dstRow = y * target
			for x = 0, target - 1 do
				local sx = x * 2
				local o00 = (row0 + sx) * 4
				local o10 = o00 + 4
				local o01 = (row1 + sx) * 4
				local o11 = o01 + 4
				local a00 = buffer.readu8(pixels, o00 + 3)
				local a10 = buffer.readu8(pixels, o10 + 3)
				local a01 = buffer.readu8(pixels, o01 + 3)
				local a11 = buffer.readu8(pixels, o11 + 3)
				local aSum = a00 + a10 + a01 + a11
				local dstOff = (dstRow + x) * 4
				if aSum <= 0 then
					buffer.writeu32(scaled, dstOff, 0)
				else
					local r = (buffer.readu8(pixels, o00) * a00 + buffer.readu8(pixels, o10) * a10 + buffer.readu8(pixels, o01) * a01 + buffer.readu8(pixels, o11) * a11) / aSum
					local g = (buffer.readu8(pixels, o00 + 1) * a00 + buffer.readu8(pixels, o10 + 1) * a10 + buffer.readu8(pixels, o01 + 1) * a01 + buffer.readu8(pixels, o11 + 1) * a11) / aSum
					local b = (buffer.readu8(pixels, o00 + 2) * a00 + buffer.readu8(pixels, o10 + 2) * a10 + buffer.readu8(pixels, o01 + 2) * a01 + buffer.readu8(pixels, o11 + 2) * a11) / aSum
					buffer.writeu8(scaled, dstOff, math.clamp(math.floor(r + 0.5), 0, 255))
					buffer.writeu8(scaled, dstOff + 1, math.clamp(math.floor(g + 0.5), 0, 255))
					buffer.writeu8(scaled, dstOff + 2, math.clamp(math.floor(b + 0.5), 0, 255))
					buffer.writeu8(scaled, dstOff + 3, math.clamp(math.floor(aSum * 0.25 + 0.5), 0, 255))
				end
			end
		end
		return scaled
	end
	for y = 0, target - 1 do
		local v = (y + 0.5) / target
		local dstRow = y * target
		for x = 0, target - 1 do
			local r, g, b, a = SampleFrontProjectionPixel(pixels, width, height, (x + 0.5) / target, v)
			local dstOff = (dstRow + x) * 4
			buffer.writeu8(scaled, dstOff, r)
			buffer.writeu8(scaled, dstOff + 1, g)
			buffer.writeu8(scaled, dstOff + 2, b)
			buffer.writeu8(scaled, dstOff + 3, a)
		end
	end
	return scaled
end

local function GetBasePixels(self: View, uri: string, size: number): buffer?
	local cached = self.baseAtlases[uri]
	if cached then
		return cached[size]
	end
	if os.clock() < (self.baseAtlasRetry[uri] or 0) then
		return nil
	end
	self.baseAtlasRetry[uri] = math.huge
	task.spawn(function()
		local ok, source = pcall(function()
			return AssetService:CreateEditableImageAsync(Content.fromUri(uri))
		end)
		if not ok or not source then
			self.baseAtlasRetry[uri] = os.clock() + 3
			return
		end
		local width, height = source.Size.X, source.Size.Y
		local pixels = source:ReadPixelsBuffer(Vector2.zero, source.Size)
		source:Destroy()
		local atlas: { [number]: buffer } = {}
		for _, target in { Config.Paint.Texture.ActiveSize, Config.Paint.Texture.ObserverSize } do
			atlas[target] = ScalePixels(pixels, width, height, target)
		end
		self.baseAtlases[uri] = atlas
		self.baseAtlasRetry[uri] = nil
		if self.prewarmRequested then
			PrerenderReadyGuides(self)
		end
	end)
	local ready = self.baseAtlases[uri]
	return if ready then ready[size] else nil
end

local function BuildTotemLookup(
	rawPixels: buffer,
	rawWidth: number,
	rawHeight: number,
	size: number,
	maskMeta: MaskData.TotemMask,
	sourceType: string?
): TotemLookup
	local totalPixels = size * size
	local rxBuf = buffer.create(totalPixels * 4)
	local ryBuf = buffer.create(totalPixels * 4)
	local hasPos = buffer.create(totalPixels)
	local partIdBuf = buffer.create(totalPixels)
	local partNames: { string } = {}
	local isFrontProj = sourceType == "FrontProjection"
	local maskPixels = if isFrontProj
		then buffer.create(totalPixels * 4)
		else ScalePixels(rawPixels, rawWidth, rawHeight, size)

	for partName, source in Data.Parts do
		table.insert(partNames, partName)
		local partId = #partNames
		local sx, sy, sz = source.size.X, source.size.Y, source.size.Z
		local ox, oy = source.restOffset.X, source.restOffset.Y
		local verts = source.vertices
		local uvs = source.uvs
		for _, face in source.triangles do
			local va, vb, vc = verts[face[1]], verts[face[2]], verts[face[3]]
			local pax, pay, paz = va.X * sx + ox, va.Y * sy + oy, va.Z * sz
			local pbx, pby, pbz = vb.X * sx + ox, vb.Y * sy + oy, vb.Z * sz
			local pcx, pcy, pcz = vc.X * sx + ox, vc.Y * sy + oy, vc.Z * sz
			local ab3x, ab3y, ab3z = pbx - pax, pby - pay, pbz - paz
			local ac3x, ac3y, ac3z = pcx - pax, pcy - pay, pcz - paz
			local nx = ab3y * ac3z - ab3z * ac3y
			local ny = ab3z * ac3x - ab3x * ac3z
			local nz = ab3x * ac3y - ab3y * ac3x
			local nLen = math.sqrt(nx * nx + ny * ny + nz * nz)
			if nLen <= 1e-8 or nz / nLen < FrontNormalMinZ then
				continue
			end

			local uva, uvb, uvc = uvs[face[1]], uvs[face[2]], uvs[face[3]]
			local ax, ay = uva.X * size, (1 - uva.Y) * size
			local bx, by = uvb.X * size, (1 - uvb.Y) * size
			local cx, cy = uvc.X * size, (1 - uvc.Y) * size
			local abx, aby = bx - ax, by - ay
			local acx, acy = cx - ax, cy - ay
			local det = abx * acy - aby * acx
			if math.abs(det) < 1e-8 then
				continue
			end

			local x0 = math.max(0, math.floor(math.min(ax, bx, cx)))
			local x1 = math.min(size - 1, math.ceil(math.max(ax, bx, cx)))
			local y0 = math.max(0, math.floor(math.min(ay, by, cy)))
			local y1 = math.min(size - 1, math.ceil(math.max(ay, by, cy)))
			for py = y0, y1 do
				local dy = py + 0.5 - ay
				local rowBase = py * size
				for px = x0, x1 do
					local dx = px + 0.5 - ax
					local u = (dx * acy - dy * acx) / det
					local v = (abx * dy - aby * dx) / det
					if u >= -0.005 and v >= -0.005 and u + v <= 1.005 then
						local cu = math.clamp(u, 0, 1)
						local cv = math.clamp(v, 0, 1 - cu)
						local cw = 1 - cu - cv
						local idx = rowBase + px
						buffer.writef32(rxBuf, idx * 4, cw * pax + cu * pbx + cv * pcx)
						buffer.writef32(ryBuf, idx * 4, cw * pay + cu * pby + cv * pcy)
						buffer.writeu8(hasPos, idx, 1)
						buffer.writeu8(partIdBuf, idx, partId)
					end
				end
			end
		end
	end

	local spanX = math.max(maskMeta.maxX - maskMeta.minX, 1e-4)
	local spanY = math.max(maskMeta.maxY - maskMeta.minY, 1e-4)

	if isFrontProj then
		for idx = 0, totalPixels - 1 do
			if buffer.readu8(hasPos, idx) == 1 then
				local rx = buffer.readf32(rxBuf, idx * 4)
				local ry = buffer.readf32(ryBuf, idx * 4)
				local fu = (rx - maskMeta.minX) / spanX
				local fv = (maskMeta.maxY - ry) / spanY
				if fu >= 0 and fu <= 1 and fv >= 0 and fv <= 1 then
					local r, g, b, a = SampleFrontProjectionPixel(rawPixels, rawWidth, rawHeight, fu, fv)
					if a > 0 then
						local off = idx * 4
						buffer.writeu8(maskPixels, off, r)
						buffer.writeu8(maskPixels, off + 1, g)
						buffer.writeu8(maskPixels, off + 2, b)
						buffer.writeu8(maskPixels, off + 3, a)
					end
				end
			end
		end
	end

	-- 对 UV 岛边缘做 2 像素坐标外扩，匹配烘焙时的 2px Dilate 防止采样边缘丢失落点坐标。
	for _ = 1, 2 do
		local pendingIdx: { number } = {}
		local pendingRx: { number } = {}
		local pendingRy: { number } = {}
		local pendingPartId: { number } = {}
		local pendingSrc: { number } = {}
		for idx = 0, totalPixels - 1 do
			if buffer.readu8(hasPos, idx) == 0 then
				local off = idx * 4
				if isFrontProj or buffer.readu8(maskPixels, off + 3) > 0 then
					local y = math.floor(idx / size)
					local x = idx - y * size
					local nIdx: number? = nil
					local function IsValidNeighbor(cand: number): boolean
						if buffer.readu8(hasPos, cand) ~= 1 then
							return false
						end
						return not isFrontProj or buffer.readu8(maskPixels, cand * 4 + 3) > 0
					end
					if x > 0 and IsValidNeighbor(idx - 1) then
						nIdx = idx - 1
					elseif x < size - 1 and IsValidNeighbor(idx + 1) then
						nIdx = idx + 1
					elseif y > 0 and IsValidNeighbor(idx - size) then
						nIdx = idx - size
					elseif y < size - 1 and IsValidNeighbor(idx + size) then
						nIdx = idx + size
					end
					if nIdx then
						table.insert(pendingIdx, idx)
						table.insert(pendingRx, buffer.readf32(rxBuf, nIdx * 4))
						table.insert(pendingRy, buffer.readf32(ryBuf, nIdx * 4))
						table.insert(pendingPartId, buffer.readu8(partIdBuf, nIdx))
						table.insert(pendingSrc, nIdx)
					end
				end
			end
		end
		for i = 1, #pendingIdx do
			local idx = pendingIdx[i]
			buffer.writeu8(hasPos, idx, 1)
			buffer.writef32(rxBuf, idx * 4, pendingRx[i])
			buffer.writef32(ryBuf, idx * 4, pendingRy[i])
			buffer.writeu8(partIdBuf, idx, pendingPartId[i])
			if isFrontProj then
				local srcOff = pendingSrc[i] * 4
				local dstOff = idx * 4
				buffer.writeu32(maskPixels, dstOff, buffer.readu32(maskPixels, srcOff))
			end
		end
		if #pendingIdx == 0 then
			break
		end
	end

	local totemIndices: { number } = {}
	local coreIndices: { number } = {}
	local waveBuckets: { [number]: { number } } = {}
	local flowWaveBuckets: { [number]: { number } } = {}
	local grid: { [number]: { number } } = {}
	local partPixels: { [string]: { number } } = {}
	local chestX, chestY = maskMeta.chestX, maskMeta.chestY
	local maxRadius = math.max(maskMeta.maxRadius, 1e-4)

	for idx = 0, totalPixels - 1 do
		local off = idx * 4
		local alpha = buffer.readu8(maskPixels, off + 3)
		if alpha > 0 then
			table.insert(totemIndices, idx)
			table.insert(coreIndices, idx)
			local partId = buffer.readu8(partIdBuf, idx)
			if partId > 0 then
				local pName = partNames[partId]
				local list = partPixels[pName]
				if not list then
					list = {}
					partPixels[pName] = list
				end
				table.insert(list, idx)
			end
			local wave = 255
			if buffer.readu8(hasPos, idx) == 1 then
				local rx = buffer.readf32(rxBuf, off)
				local ry = buffer.readf32(ryBuf, off)
				local dx = rx - chestX
				local dy = ry - chestY
				wave = math.clamp(math.floor((math.sqrt(dx * dx + dy * dy) / maxRadius) * 255 + 0.5), 0, 255)
				local gx = math.clamp(math.floor(((rx - maskMeta.minX) / spanX) * GridN), 0, GridN - 1)
				local gy = math.clamp(math.floor(((maskMeta.maxY - ry) / spanY) * GridN), 0, GridN - 1)
				local key = gy * GridN + gx
				local bucket = grid[key]
				if not bucket then
					bucket = {}
					grid[key] = bucket
				end
				table.insert(bucket, idx)
			end
			local wBucket = waveBuckets[wave]
			if not wBucket then
				wBucket = {}
				waveBuckets[wave] = wBucket
			end
			table.insert(wBucket, idx)
			local mr = buffer.readu8(maskPixels, off)
			local mg = buffer.readu8(maskPixels, off + 1)
			local mb = buffer.readu8(maskPixels, off + 2)
			local maxC = math.max(mr, mg, mb)
			local minC = math.min(mr, mg, mb)
			local chroma = maxC - minC
			if maxC >= 68 and (chroma >= 26 or maxC >= 160) then
				local fBucket = flowWaveBuckets[wave]
				if not fBucket then
					fBucket = {}
					flowWaveBuckets[wave] = fBucket
				end
				table.insert(fBucket, idx)
			end
		end
	end

	return {
		size = size,
		maskPixels = maskPixels,
		rxBuf = rxBuf,
		ryBuf = ryBuf,
		hasPos = hasPos,
		totemIndices = totemIndices,
		coreIndices = coreIndices,
		waveBuckets = waveBuckets,
		flowWaveBuckets = flowWaveBuckets,
		grid = grid,
		partPixels = partPixels,
		partIds = partIdBuf,
		partNames = partNames,
		minX = maskMeta.minX,
		maxX = maskMeta.maxX,
		minY = maskMeta.minY,
		maxY = maskMeta.maxY,
	}
end

local function MakeTotemAssetKey(cfg: Config.RuneTotemEntry): string
	if cfg.sourceType == "FrontProjection" then
		return cfg.id .. "|" .. cfg.maskTextureUri .. "|FrontProjection"
	end
	return cfg.maskTextureUri
end

local function GetTotemLookup(self: View, totemId: string, size: number): TotemLookup?
	local cfg = TotemConfig.Get(totemId)
	local uri = cfg.maskTextureUri
	local assetKey = MakeTotemAssetKey(cfg)
	local cached = self.totemAssets[assetKey]
	if cached then
		return cached[size]
	end
	if os.clock() < (self.totemAssetRetry[assetKey] or 0) then
		return nil
	end
	self.totemAssetRetry[assetKey] = math.huge
	task.spawn(function()
		local ok, source = pcall(function()
			return AssetService:CreateEditableImageAsync(Content.fromUri(uri))
		end)
		if not ok or not source then
			self.totemAssetRetry[assetKey] = os.clock() + 3
			return
		end
		local width, height = source.Size.X, source.Size.Y
		local rawPixels = source:ReadPixelsBuffer(Vector2.zero, source.Size)
		source:Destroy()
		local maskMeta = MaskData.Get(cfg.id)
		local bySize: { [number]: TotemLookup } = {}
		for _, target in { Config.Paint.Texture.ActiveSize, Config.Paint.Texture.ObserverSize } do
			bySize[target] = BuildTotemLookup(rawPixels, width, height, target, maskMeta, cfg.sourceType)
		end
		self.totemAssets[assetKey] = bySize
		self.totemAssetRetry[assetKey] = nil
		if self.prewarmRequested then
			PrerenderReadyGuides(self)
		end
	end)
	local ready = self.totemAssets[assetKey]
	return if ready then ready[size] else nil
end

local function ExpandBox(boxes: { [number]: DirtyBox }, chunkKey: number, minX: number, minY: number, maxX: number, maxY: number): ()
	local box = boxes[chunkKey]
	if box then
		if minX < box.minX then box.minX = minX end
		if minY < box.minY then box.minY = minY end
		if maxX > box.maxX then box.maxX = maxX end
		if maxY > box.maxY then box.maxY = maxY end
	else
		boxes[chunkKey] = { minX = minX, minY = minY, maxX = maxX, maxY = maxY }
	end
end

local function MarkDirtyPixel(texture: Texture, x: number, y: number): ()
	texture.dirty = true
	if texture.fullDirty then
		return
	end
	local chunkKey = math.floor(y / DirtyChunkSize) * texture.chunkGrid + math.floor(x / DirtyChunkSize)
	ExpandBox(texture.dirtyBoxes, chunkKey, x, y, x, y)
end

local function CompositePixel(
	pixels: buffer,
	basePixels: buffer?,
	maskPixels: buffer,
	effects: Config.RuneTotemEffects,
	pixelIndex: number,
	act: number,
	flashRatio: number,
	pulseBrightness: number,
	overlayOnly: boolean,
	flowCore: number?,
	flowTail: number?,
	tailR: number?,
	tailG: number?,
	tailB: number?,
	coreR: number?,
	coreG: number?,
	coreB: number?
): ()
	local off = pixelIndex * 4
	local alpha = buffer.readu8(maskPixels, off + 3)

	if overlayOnly then
		if alpha == 0 then
			buffer.writeu8(pixels, off, 0)
			buffer.writeu8(pixels, off + 1, 0)
			buffer.writeu8(pixels, off + 2, 0)
			buffer.writeu8(pixels, off + 3, 0)
			return
		end

		if act <= 0 then
			local guide = effects.guide
			if guide.enabled and guide.opacity > 0 then
				local color = guide.color
				buffer.writeu8(pixels, off, math.clamp(math.floor(color.R * 255 + 0.5), 0, 255))
				buffer.writeu8(pixels, off + 1, math.clamp(math.floor(color.G * 255 + 0.5), 0, 255))
				buffer.writeu8(pixels, off + 2, math.clamp(math.floor(color.B * 255 + 0.5), 0, 255))
				buffer.writeu8(pixels, off + 3, math.clamp(math.floor(alpha * guide.opacity + 0.5), 0, 255))
				return
			end
			buffer.writeu8(pixels, off, 0)
			buffer.writeu8(pixels, off + 1, 0)
			buffer.writeu8(pixels, off + 2, 0)
			buffer.writeu8(pixels, off + 3, 0)
			return
		end

		local r = buffer.readu8(maskPixels, off)
		local g = buffer.readu8(maskPixels, off + 1)
		local b = buffer.readu8(maskPixels, off + 2)
		local hasFlowPalette = tailR ~= nil and tailG ~= nil and tailB ~= nil and coreR ~= nil and coreG ~= nil and coreB ~= nil
		local flashBoost = math.clamp(flashRatio * effects.strokeFlash.intensity, 0, 1)
		local effTail = if hasFlowPalette then math.max(flowTail or 0, math.min(1, flashBoost * 2.1)) else (flowTail or 0)
		local effCore = if hasFlowPalette then math.max(flowCore or 0, math.min(1, flashBoost * flashBoost * 2.2)) else (flowCore or 0)
		if effTail > 0 or effCore > 0 then
			local maxC = math.max(r, g, b)
			local minC = math.min(r, g, b)
			local lum = maxC / 255
			local sat = (maxC - minC) / 255
			local inkMask = math.clamp((lum - 0.10) * 2.8, 0, 1) * math.clamp(sat * 2.5 + math.max(0, lum - 0.55) * 2.0, 0, 1)
			if inkMask > 0 then
				if effTail > 0 and tailR and tailG and tailB then
					local sTail = effTail * inkMask
					r = r + (tailR - r) * sTail
					g = g + (tailG - g) * sTail
					b = b + (tailB - b) * sTail
				end
				if effCore > 0 and coreR and coreG and coreB then
					local sCore = effCore * inkMask
					r = r + (coreR - r) * sCore
					g = g + (coreG - g) * sCore
					b = b + (coreB - b) * sCore
				end
			end
		end
		local boost = math.clamp(if hasFlowPalette then pulseBrightness * 0.72 else math.max(flashBoost, pulseBrightness * 0.72), 0, 1)
		if boost > 0 then
			r = r + (255 - r) * boost
			g = g + (255 - g) * boost
			b = b + (255 - b) * boost
		end

		buffer.writeu8(pixels, off, math.clamp(math.floor(r + 0.5), 0, 255))
		buffer.writeu8(pixels, off + 1, math.clamp(math.floor(g + 0.5), 0, 255))
		buffer.writeu8(pixels, off + 2, math.clamp(math.floor(b + 0.5), 0, 255))
		buffer.writeu8(pixels, off + 3, alpha)
		return
	end

	local baseR = if basePixels then buffer.readu8(basePixels, off) else 255
	local baseG = if basePixels then buffer.readu8(basePixels, off + 1) else 255
	local baseB = if basePixels then buffer.readu8(basePixels, off + 2) else 255

	if alpha == 0 then
		buffer.writeu8(pixels, off, baseR)
		buffer.writeu8(pixels, off + 1, baseG)
		buffer.writeu8(pixels, off + 2, baseB)
		return
	end

	if act <= 0 then
		local guide = effects.guide
		if guide.enabled and guide.opacity > 0 then
			local guideAlpha = (alpha / 255) * guide.opacity
			local color = guide.color
			local r = baseR + (color.R * 255 - baseR) * guideAlpha
			local g = baseG + (color.G * 255 - baseG) * guideAlpha
			local b = baseB + (color.B * 255 - baseB) * guideAlpha
			buffer.writeu8(pixels, off, math.clamp(math.floor(r + 0.5), 0, 255))
			buffer.writeu8(pixels, off + 1, math.clamp(math.floor(g + 0.5), 0, 255))
			buffer.writeu8(pixels, off + 2, math.clamp(math.floor(b + 0.5), 0, 255))
			return
		end
		buffer.writeu8(pixels, off, baseR)
		buffer.writeu8(pixels, off + 1, baseG)
		buffer.writeu8(pixels, off + 2, baseB)
		return
	end

	local maskR = buffer.readu8(maskPixels, off)
	local maskG = buffer.readu8(maskPixels, off + 1)
	local maskB = buffer.readu8(maskPixels, off + 2)
	local a = alpha / 255
	local r = baseR + (maskR - baseR) * a
	local g = baseG + (maskG - baseG) * a
	local b = baseB + (maskB - baseB) * a

	local hasFlowPalette = tailR ~= nil and tailG ~= nil and tailB ~= nil and coreR ~= nil and coreG ~= nil and coreB ~= nil
	local flashBoost = math.clamp(flashRatio * effects.strokeFlash.intensity, 0, 1)
	local effTail = if hasFlowPalette then math.max(flowTail or 0, math.min(1, flashBoost * 2.1)) else (flowTail or 0)
	local effCore = if hasFlowPalette then math.max(flowCore or 0, math.min(1, flashBoost * flashBoost * 2.2)) else (flowCore or 0)
	if effTail > 0 or effCore > 0 then
		local maxC = math.max(maskR, maskG, maskB)
		local minC = math.min(maskR, maskG, maskB)
		local lum = maxC / 255
		local sat = (maxC - minC) / 255
		local inkMask = math.clamp((lum - 0.10) * 2.8, 0, 1) * math.clamp(sat * 2.5 + math.max(0, lum - 0.55) * 2.0, 0, 1)
		if inkMask > 0 then
			if effTail > 0 and tailR and tailG and tailB then
				local tailStrength = a * effTail * inkMask
				r = r + (tailR - r) * tailStrength
				g = g + (tailG - g) * tailStrength
				b = b + (tailB - b) * tailStrength
			end
			if effCore > 0 and coreR and coreG and coreB then
				local coreStrength = a * effCore * inkMask
				r = r + (coreR - r) * coreStrength
				g = g + (coreG - g) * coreStrength
				b = b + (coreB - b) * coreStrength
			end
		end
	end
	local boost = math.clamp(if hasFlowPalette then pulseBrightness * 0.72 else math.max(flashBoost, pulseBrightness * 0.72), 0, 1)
	if boost > 0 then
		local strength = a * boost
		r = r + (255 - r) * strength
		g = g + (255 - g) * strength
		b = b + (255 - b) * strength
	end

	buffer.writeu8(pixels, off, math.clamp(math.floor(r + 0.5), 0, 255))
	buffer.writeu8(pixels, off + 1, math.clamp(math.floor(g + 0.5), 0, 255))
	buffer.writeu8(pixels, off + 2, math.clamp(math.floor(b + 0.5), 0, 255))
end

local function ResolveAssistGapColor(totemId: string): Color3
	local brushColor = TotemConfig.Get(totemId).brush.color
	local h, s = brushColor:ToHSV()
	if s > 0.25 and h >= 0.42 and h <= 0.70 then
		return AssistWarmGapColor
	end
	return AssistDefaultGapColor
end

local function RenderAssistHighlight(texture: Texture, highlight: AssistHighlight): ()
	local indices = texture.totem.partPixels[highlight.partName]
	if not indices then
		return
	end
	local size = texture.size
	local pixels = texture.pixels
	local basePixels = texture.basePixels
	local maskPixels = texture.totem.maskPixels
	local actBuf = texture.activated
	local gapColor = highlight.gapColor
	local gR = gapColor.R * 255
	local gG = gapColor.G * 255
	local gB = gapColor.B * 255

	local overlayOnly = texture.overlayOnly
	for _, pixelIndex in indices do
		if buffer.readu8(actBuf, pixelIndex) > 0 then
			continue
		end
		local off = pixelIndex * 4
		local alpha = buffer.readu8(maskPixels, off + 3)
		if overlayOnly then
			if alpha == 0 then
				buffer.writeu8(pixels, off, 0)
				buffer.writeu8(pixels, off + 1, 0)
				buffer.writeu8(pixels, off + 2, 0)
				buffer.writeu8(pixels, off + 3, 0)
			else
				buffer.writeu8(pixels, off, math.clamp(math.floor(gR + 0.5), 0, 255))
				buffer.writeu8(pixels, off + 1, math.clamp(math.floor(gG + 0.5), 0, 255))
				buffer.writeu8(pixels, off + 2, math.clamp(math.floor(gB + 0.5), 0, 255))
				buffer.writeu8(pixels, off + 3, alpha)
			end
		else
			local baseR = if basePixels then buffer.readu8(basePixels, off) else 255
			local baseG = if basePixels then buffer.readu8(basePixels, off + 1) else 255
			local baseB = if basePixels then buffer.readu8(basePixels, off + 2) else 255
			local strength = alpha / 255
			local r = baseR + (gR - baseR) * strength
			local g = baseG + (gG - baseG) * strength
			local b = baseB + (gB - baseB) * strength
			buffer.writeu8(pixels, off, math.clamp(math.floor(r + 0.5), 0, 255))
			buffer.writeu8(pixels, off + 1, math.clamp(math.floor(g + 0.5), 0, 255))
			buffer.writeu8(pixels, off + 2, math.clamp(math.floor(b + 0.5), 0, 255))
		end
		MarkDirtyPixel(texture, pixelIndex % size, math.floor(pixelIndex / size))
	end
end

local function ClearAssistHighlight(texture: Texture): ()
	local previous = texture.assistHighlight
	if not previous then
		return
	end
	texture.assistHighlight = nil
	local indices = texture.totem.partPixels[previous.partName]
	if not indices then
		return
	end
	local size = texture.size
	for _, pixelIndex in indices do
		if buffer.readu8(texture.activated, pixelIndex) == 0 then
			CompositePixel(texture.pixels, texture.basePixels, texture.totem.maskPixels, texture.effects, pixelIndex, 0, 0, 0, texture.overlayOnly)
			MarkDirtyPixel(texture, pixelIndex % size, math.floor(pixelIndex / size))
		end
	end
end

function View.SetAssistPart(self: View, id: string, partName: string?, sweep: boolean): boolean
	local texture = self.textures[id]
	if not texture then
		return false
	end
	local previous = texture.assistHighlight
	if not partName then
		ClearAssistHighlight(texture)
		return false
	end
	if texture.rebuilding or self.active ~= id then
		return false
	end
	local indices = texture.totem.partPixels[partName]
	if not indices or #indices == 0 then
		return false
	end
	if not sweep then
		local hasUnpainted = false
		local actBuf = texture.activated
		for _, pixelIndex in indices do
			if buffer.readu8(actBuf, pixelIndex) == 0 then
				hasUnpainted = true
				break
			end
		end
		if not hasUnpainted then
			return false
		end
	end
	if previous and previous.partName == partName and previous.sweep == sweep then
		return true
	end
	ClearAssistHighlight(texture)
	local highlight: AssistHighlight = {
		partName = partName,
		sweep = sweep,
		gapColor = ResolveAssistGapColor(texture.totemId),
	}
	texture.assistHighlight = highlight
	RenderAssistHighlight(texture, highlight)
	return true
end

function View.GetAssistColor(self: View, id: string): Color3
	local texture = self.textures[id]
	if texture and texture.assistHighlight then
		return texture.assistHighlight.gapColor
	end
	return ResolveAssistGapColor(self.totemIds[id] or TotemConfig.GetDefaultId())
end

local function MakeGuideKey(totemId: string, baseUri: string?, size: number, overlayOnly: boolean): string
	return totemId .. "|" .. (baseUri or "") .. "|" .. tostring(size) .. (if overlayOnly then "|overlay" else "")
end

local function GetOrBuildGuideBuffer(
	self: View,
	totemId: string,
	totem: TotemLookup,
	baseUri: string?,
	basePixels: buffer?,
	size: number,
	overlayOnly: boolean
): buffer
	local key = MakeGuideKey(totemId, baseUri, size, overlayOnly)
	local cached = self.guideAtlases[key]
	if cached then
		return cached
	end
	local buf = buffer.create(size * size * 4)
	if overlayOnly then
		buffer.fill(buf, 0, 0)
	elseif basePixels then
		buffer.copy(buf, 0, basePixels)
	else
		buffer.fill(buf, 0, 255)
	end
	local effects = TotemConfig.Get(totemId).effects
	if effects.guide.enabled and effects.guide.opacity > 0 then
		local maskPixels = totem.maskPixels
		for _, idx in totem.coreIndices do
			CompositePixel(buf, basePixels, maskPixels, effects, idx, 0, 0, 0, overlayOnly)
		end
	end
	self.guideAtlases[key] = buf
	return buf
end

local function ApplyGuideBase(self: View, texture: Texture): ()
	local guideBuf = GetOrBuildGuideBuffer(
		self,
		texture.totemId,
		texture.totem,
		texture.baseUri,
		texture.basePixels,
		texture.size,
		texture.overlayOnly
	)
	buffer.copy(texture.pixels, 0, guideBuf)
	texture.fullDirty = true
	texture.dirty = true
end

PrerenderReadyGuides = function(self: View): ()
	local sizes = { Config.Paint.Texture.ActiveSize, Config.Paint.Texture.ObserverSize }
	for _, entry in TotemConfig.GetAll() do
		local bySize = self.totemAssets[MakeTotemAssetKey(entry)]
		if bySize then
			for _, size in sizes do
				local totem = bySize[size]
				if totem then
					GetOrBuildGuideBuffer(self, entry.id, totem, nil, nil, size, false)
					for baseUri in self.prewarmBaseUris do
						local baseBySize = self.baseAtlases[baseUri]
						local basePixels = if baseBySize then baseBySize[size] else nil
						if basePixels then
							GetOrBuildGuideBuffer(self, entry.id, totem, baseUri, basePixels, size, false)
						end
					end
				end
			end
		end
	end
	if not self.gpuWarmed then
		local activeSize = Config.Paint.Texture.ActiveSize
		local defaultCfg = TotemConfig.Get(TotemConfig.GetDefaultId())
		local defaultBySize = self.totemAssets[MakeTotemAssetKey(defaultCfg)]
		local defaultTotem = if defaultBySize then defaultBySize[activeSize] else nil
		if defaultTotem then
			local warmBuf: buffer? = nil
			for baseUri in self.prewarmBaseUris do
				local baseBySize = self.baseAtlases[baseUri]
				if baseBySize and baseBySize[activeSize] then
					warmBuf = self.guideAtlases[MakeGuideKey(defaultCfg.id, baseUri, activeSize, false)]
					if warmBuf then
						break
					end
				end
			end
			if not warmBuf then
				warmBuf = self.guideAtlases[MakeGuideKey(defaultCfg.id, nil, activeSize, false)]
			end
			if warmBuf then
				local ok, img = pcall(function(): EditableImage?
					return AssetService:CreateEditableImage({ Size = Vector2.new(activeSize, activeSize) })
				end)
				if ok and img then
					pcall(function()
						img:WritePixelsBuffer(Vector2.zero, Vector2.new(activeSize, activeSize), warmBuf)
					end)
					img:Destroy()
					self.gpuWarmed = true
				end
			end
		end
	end
end

local function ResolveStrokeFlashParams(effects: Config.RuneTotemEffects): (number, number)
	local strokeCfg = Config.Paint.Rune.StrokeGlow
	return math.max(effects.strokeFlash.intensity, strokeCfg.MinIntensity),
		math.max(0.35, effects.strokeFlash.seconds, strokeCfg.MinSeconds)
end

local function EvaluateFlashEnvelope(elapsed: number, duration: number, attack: number?, hold: number?): number
	if elapsed >= duration then
		return 0
	end
	if attack == nil and hold == nil then
		local t = math.clamp((elapsed - 0.075) / math.max(0.001, duration - 0.075), 0, 1)
		return 1 - t * t * (3 - 2 * t)
	end
	local atk = math.max(attack or 0, 0)
	local hld = math.max(hold or 0, 0)
	if atk > 0 and elapsed < atk then
		return math.clamp(elapsed / atk, 0, 1)
	end
	if elapsed < atk + hld then
		return 1
	end
	local release = math.max(duration - atk - hld, 0.05)
	return math.clamp(1 - (elapsed - atk - hld) / release, 0, 1)
end

local function RecordFlash(
	texture: Texture,
	flashPixels: { number },
	customDuration: number?,
	customIntensity: number?,
	attackSeconds: number?,
	holdSeconds: number?
): ()
	if #flashPixels == 0 then
		return
	end
	local nowClock = os.clock()
	if customDuration == nil and customIntensity == nil and attackSeconds == nil and holdSeconds == nil then
		local latest = texture.flashes[#texture.flashes]
		if latest and latest.duration == nil and latest.intensity == nil and latest.attackSeconds == nil and latest.lastStep == FlashSteps and nowClock - latest.bornAt <= FlashCoalesceWindow then
			table.move(flashPixels, 1, #flashPixels, #latest.pixels + 1, latest.pixels)
			return
		end
	end
	if #texture.flashes >= MaxActiveFlashBatches then
		local oldest = table.remove(texture.flashes, 1)
		if oldest then
			local size = texture.size
			local maskPixels = texture.totem.maskPixels
			local actBuf = texture.activated
			local pixels = texture.pixels
			local basePixels = texture.basePixels
			for _, pixelIndex in oldest.pixels do
				local act = buffer.readu8(actBuf, pixelIndex)
				CompositePixel(pixels, basePixels, maskPixels, texture.effects, pixelIndex, act, 0, 0, texture.overlayOnly, 0, 0, texture.flowTailR, texture.flowTailG, texture.flowTailB, texture.flowCoreR, texture.flowCoreG, texture.flowCoreB)
				local y = math.floor(pixelIndex / size)
				MarkDirtyPixel(texture, pixelIndex - y * size, y)
			end
		end
	end
	local initialStep = if attackSeconds ~= nil and attackSeconds > 0 then 0 else FlashSteps
	table.insert(texture.flashes, {
		pixels = flashPixels,
		bornAt = nowClock,
		lastStep = initialStep,
		duration = customDuration,
		intensity = customIntensity,
		attackSeconds = attackSeconds,
		holdSeconds = holdSeconds,
	})
end

local function StepFlashes(texture: Texture, now: number): boolean
	local flashes = texture.flashes
	if texture.rebuilding or #flashes == 0 then
		return false
	end
	local defaultIntensity, defaultDuration = ResolveStrokeFlashParams(texture.effects)
	local baseIntensity = math.max(texture.effects.strokeFlash.intensity, 0.01)
	local size = texture.size
	local maskPixels = texture.totem.maskPixels
	local actBuf = texture.activated
	local pixels = texture.pixels
	local basePixels = texture.basePixels
	local tailR, tailG, tailB = texture.flowTailR, texture.flowTailG, texture.flowTailB
	local coreR, coreG, coreB = texture.flowCoreR, texture.flowCoreG, texture.flowCoreB
	local changed = false
	for index = #flashes, 1, -1 do
		local batch = flashes[index]
		local elapsed = now - batch.bornAt
		local duration = math.max(batch.duration or defaultDuration, 0.05)
		local targetIntensity = batch.intensity or defaultIntensity
		local scale = targetIntensity / baseIntensity
		local ratio = EvaluateFlashEnvelope(elapsed, duration, batch.attackSeconds, batch.holdSeconds)
		local step = math.floor(ratio * FlashSteps + 0.5)
		if step ~= batch.lastStep then
			local flashRatio = (step / FlashSteps) * scale
			for _, pixelIndex in batch.pixels do
				local act = buffer.readu8(actBuf, pixelIndex)
				if act > 0 then
					CompositePixel(pixels, basePixels, maskPixels, texture.effects, pixelIndex, act, flashRatio, 0, texture.overlayOnly, 0, 0, tailR, tailG, tailB, coreR, coreG, coreB)
					local y = math.floor(pixelIndex / size)
					MarkDirtyPixel(texture, pixelIndex - y * size, y)
					changed = true
				end
			end
			batch.lastStep = step
		end
		if elapsed >= duration then
			table.remove(flashes, index)
		end
	end
	return changed
end

local function DeriveFlowColors(brushColor: Color3): (number, number, number, number, number, number)
	local h = brushColor:ToHSV()
	local tailColor: Color3
	local coreColor: Color3
	if h <= 0.10 or h >= 0.80 then
		tailColor = Color3.fromRGB(255, 48, 27)
		coreColor = Color3.fromRGB(255, 220, 142)
	elseif h <= 0.19 then
		tailColor = Color3.fromHSV(0.04, 0.98, 1.0)
		coreColor = Color3.fromHSV(0.10, 0.80, 1.0)
	else
		local hTail = if h >= 0.68 then 0.86 else (h + 0.08) % 1
		tailColor = Color3.fromHSV(hTail, 0.96, 1.0)
		coreColor = Color3.fromHSV(0.11, 0.78, 1.0)
	end
	return math.clamp(math.floor(coreColor.R * 255 + 0.5), 0, 255),
		math.clamp(math.floor(coreColor.G * 255 + 0.5), 0, 255),
		math.clamp(math.floor(coreColor.B * 255 + 0.5), 0, 255),
		math.clamp(math.floor(tailColor.R * 255 + 0.5), 0, 255),
		math.clamp(math.floor(tailColor.G * 255 + 0.5), 0, 255),
		math.clamp(math.floor(tailColor.B * 255 + 0.5), 0, 255)
end

local function EvaluateFlowBand(
	bucket: number,
	head: number,
	width: number,
	coreRatio: number,
	coreIntensity: number,
	tailIntensity: number
): (number, number)
	local pos = bucket / 255
	local dist = head - pos
	if dist < 0 or dist > width then
		return 0, 0
	end
	local u = dist / width
	local peakU = coreRatio * 0.35

	local coreRaw = 0
	if peakU > 0 and u <= peakU then
		coreRaw = u / peakU
	elseif coreRatio > peakU and u <= coreRatio then
		coreRaw = (coreRatio - u) / (coreRatio - peakU)
	end
	coreRaw = math.clamp(coreRaw, 0, 1)
	local flowCore = coreRaw * coreRaw * (3 - 2 * coreRaw) * coreIntensity

	local tailRaw = 0
	if peakU > 0 and u <= peakU then
		tailRaw = u / peakU
	elseif 1 > peakU then
		tailRaw = (1 - u) / (1 - peakU)
	end
	tailRaw = math.clamp(tailRaw, 0, 1)
	local flowTail = tailRaw * tailRaw * tailIntensity

	return flowCore, flowTail
end

local function ClearFlowGlow(texture: Texture): ()
	texture.flowPeakBucket = nil
	if next(texture.flowBuckets) == nil then
		return
	end
	local size = texture.size
	local maskPixels = texture.totem.maskPixels
	local actBuf = texture.activated
	local pixels = texture.pixels
	local basePixels = texture.basePixels
	local buckets = texture.totem.flowWaveBuckets
	local overlayOnly = texture.overlayOnly
	for b in texture.flowBuckets do
		local list = buckets[b]
		if list then
			for _, pixelIndex in list do
				local act = buffer.readu8(actBuf, pixelIndex)
				if act > 0 then
					CompositePixel(pixels, basePixels, maskPixels, texture.effects, pixelIndex, act, 0, 0, overlayOnly)
					local y = math.floor(pixelIndex / size)
					MarkDirtyPixel(texture, pixelIndex - y * size, y)
				end
			end
		end
	end
	table.clear(texture.flowBuckets)
end

local function StepFlowGlow(texture: Texture, now: number, forceRefresh: boolean?): ()
	local flowCfg = Config.Paint.Rune.FlowGlow
	if not flowCfg.Enabled or texture.rebuilding or not texture.hasActivated or texture.unlockedFlowCount <= 0 then
		ClearFlowGlow(texture)
		return
	end
	local interval = 1 / math.max(flowCfg.Fps, 1)
	if not forceRefresh and now - texture.flowLastTick < interval then
		return
	end
	if not forceRefresh then
		texture.flowLastTick = now
	end

	local sweep = math.max(flowCfg.SweepSeconds, 0.3)
	local pause = math.max(flowCfg.PauseSeconds, 0)
	local totalCycle = sweep + pause
	local cycleTime = now % totalCycle
	if cycleTime >= sweep then
		ClearFlowGlow(texture)
		return
	end
	local width = math.clamp(flowCfg.BandWidth, 0.02, 0.5)
	local coreRatio = math.clamp(flowCfg.CoreRatio, 0.05, 0.9)
	local coreIntensity = math.clamp(flowCfg.CoreIntensity, 0, 1)
	local tailIntensity = math.clamp(flowCfg.TailIntensity, 0, 1)
	local phase = cycleTime / sweep
	local head = phase * (1 + width)
	local bMin = math.max(0, math.floor((head - width) * 255))
	local bMax = math.min(255, math.ceil(head * 255))

	local size = texture.size
	local maskPixels = texture.totem.maskPixels
	local actBuf = texture.activated
	local pixels = texture.pixels
	local basePixels = texture.basePixels
	local buckets = texture.totem.flowWaveBuckets
	local overlayOnly = texture.overlayOnly
	local flowBuckets = texture.flowBuckets

	local staleBuckets: { number }? = nil
	for b in flowBuckets do
		if b < bMin or b > bMax then
			local stale = staleBuckets or {}
			staleBuckets = stale
			table.insert(stale, b)
		end
	end
	if staleBuckets then
		for _, b in staleBuckets do
			local list = buckets[b]
			if list then
				for _, pixelIndex in list do
					local act = buffer.readu8(actBuf, pixelIndex)
					if act > 0 then
						CompositePixel(pixels, basePixels, maskPixels, texture.effects, pixelIndex, act, 0, 0, overlayOnly)
						local y = math.floor(pixelIndex / size)
						MarkDirtyPixel(texture, pixelIndex - y * size, y)
					end
				end
			end
			flowBuckets[b] = nil
		end
	end

	local tailR, tailG, tailB = texture.flowTailR, texture.flowTailG, texture.flowTailB
	local coreR, coreG, coreB = texture.flowCoreR, texture.flowCoreG, texture.flowCoreB
	local partIds = texture.totem.partIds
	local unlockedParts = texture.unlockedFlowPartIds
	local bestBucket: number? = nil
	local bestWeight = -1
	for b = bMin, bMax do
		local list = buckets[b]
		if not list then
			continue
		end
		local flowCore, flowTail = EvaluateFlowBand(b, head, width, coreRatio, coreIntensity, tailIntensity)
		local touched = false
		for _, pixelIndex in list do
			if not unlockedParts[buffer.readu8(partIds, pixelIndex)] then
				continue
			end
			local act = buffer.readu8(actBuf, pixelIndex)
			if act > 0 then
				CompositePixel(pixels, basePixels, maskPixels, texture.effects, pixelIndex, act, 0, 0, overlayOnly, flowCore, flowTail, tailR, tailG, tailB, coreR, coreG, coreB)
				local y = math.floor(pixelIndex / size)
				MarkDirtyPixel(texture, pixelIndex - y * size, y)
				touched = true
			end
		end
		if touched then
			flowBuckets[b] = true
			local weight = flowCore + flowTail
			if weight > bestWeight then
				bestWeight = weight
				bestBucket = b
			end
		end
	end
	texture.flowPeakBucket = bestBucket
end

local function ActivateDotOnTexture(
	texture: Texture,
	restX: number,
	restY: number,
	radius: number,
	withFlash: boolean,
	partName: string?
): number
	local totem = texture.totem
	local part = if partName then texture.model:FindFirstChild(partName) else nil
	local scale = if part and part:IsA("BasePart") and Data.Parts[part.Name] then Curve.RestScale(part) else Vector3.one
	local rx, ry = radius * scale.X, radius * scale.Y
	local spanX = math.max(totem.maxX - totem.minX, 1e-4)
	local spanY = math.max(totem.maxY - totem.minY, 1e-4)
	local gxMin = math.max(0, math.floor(((restX - rx - totem.minX) / spanX) * GridN))
	local gxMax = math.min(GridN - 1, math.floor(((restX + rx - totem.minX) / spanX) * GridN))
	local gyMin = math.max(0, math.floor(((totem.maxY - (restY + ry)) / spanY) * GridN))
	local gyMax = math.min(GridN - 1, math.floor(((totem.maxY - (restY - ry)) / spanY) * GridN))
	if gxMin > gxMax or gyMin > gyMax then
		return 0
	end

	local radiusSq = radius * radius
	local size = texture.size
	local actBuf = texture.activated
	local pixels = texture.pixels
	local basePixels = texture.basePixels
	local maskPixels = totem.maskPixels
	local rxBuf = totem.rxBuf
	local ryBuf = totem.ryBuf
	local grid = totem.grid
	local useFlash = withFlash and not texture.rebuilding and TotemConfig.IsFlashEnabled(texture.effects.strokeFlash)
	local defaultIntensity = ResolveStrokeFlashParams(texture.effects)
	local flashRatio = if useFlash and texture.effects.strokeFlash.intensity > 0
		then defaultIntensity / texture.effects.strokeFlash.intensity
		else (if useFlash then 1 else 0)
	local flashPixels: { number }? = if useFlash then {} else nil
	local newlyActivatedCore = 0

	for gy = gyMin, gyMax do
		local rowBase = gy * GridN
		for gx = gxMin, gxMax do
			local bucket = grid[rowBase + gx]
			if not bucket then
				continue
			end
			for _, pixelIndex in bucket do
				if buffer.readu8(actBuf, pixelIndex) >= 255 then
					continue
				end
				local off = pixelIndex * 4
				if partName and totem.partNames[buffer.readu8(totem.partIds, pixelIndex)] ~= partName then continue end
				local dx = (buffer.readf32(rxBuf, off) - restX) / scale.X
				local dy = (buffer.readf32(ryBuf, off) - restY) / scale.Y
				if dx * dx + dy * dy <= radiusSq then
					buffer.writeu8(actBuf, pixelIndex, 255)
					texture.hasActivated = true
					CompositePixel(pixels, basePixels, maskPixels, texture.effects, pixelIndex, 255, flashRatio, 0, texture.overlayOnly, 0, 0, texture.flowTailR, texture.flowTailG, texture.flowTailB, texture.flowCoreR, texture.flowCoreG, texture.flowCoreB)
					local py = math.floor(pixelIndex / size)
					MarkDirtyPixel(texture, pixelIndex - py * size, py)
					if buffer.readu8(maskPixels, off + 3) > 0 then
						if flashPixels then
							table.insert(flashPixels, pixelIndex)
						end
						newlyActivatedCore += 1
					end
				end
			end
		end
	end

	if flashPixels and #flashPixels > 0 then
		RecordFlash(texture, flashPixels)
	end
	return newlyActivatedCore
end

local function ActivateAllOnTexture(texture: Texture, withFlash: boolean): number
	ClearAssistHighlight(texture)
	local size = texture.size
	local actBuf = texture.activated
	local pixels = texture.pixels
	local basePixels = texture.basePixels
	local maskPixels = texture.totem.maskPixels
	local useFlash = withFlash and not texture.rebuilding and TotemConfig.IsFlashEnabled(texture.effects.strokeFlash)
	local defaultIntensity = ResolveStrokeFlashParams(texture.effects)
	local flashRatio = if useFlash and texture.effects.strokeFlash.intensity > 0
		then defaultIntensity / texture.effects.strokeFlash.intensity
		else (if useFlash then 1 else 0)
	local flashPixels: { number }? = if useFlash then {} else nil
	local newlyActivatedCore = 0

	for _, pixelIndex in texture.totem.totemIndices do
		if buffer.readu8(actBuf, pixelIndex) < 255 then
			buffer.writeu8(actBuf, pixelIndex, 255)
			texture.hasActivated = true
			CompositePixel(pixels, basePixels, maskPixels, texture.effects, pixelIndex, 255, flashRatio, 0, texture.overlayOnly, 0, 0, texture.flowTailR, texture.flowTailG, texture.flowTailB, texture.flowCoreR, texture.flowCoreG, texture.flowCoreB)
			local py = math.floor(pixelIndex / size)
			MarkDirtyPixel(texture, pixelIndex - py * size, py)
			if buffer.readu8(maskPixels, pixelIndex * 4 + 3) > 0 then
				if flashPixels then
					table.insert(flashPixels, pixelIndex)
				end
				newlyActivatedCore += 1
			end
		end
	end
	texture.waveCursor = 255
	if flashPixels and #flashPixels > 0 then
		RecordFlash(texture, flashPixels)
	end
	return newlyActivatedCore
end

local function ApplyWaveOnTexture(texture: Texture, progress: number, withFlash: boolean): ()
	ClearAssistHighlight(texture)
	local targetBucket = math.clamp(math.floor(math.clamp(progress, 0, 1) * 255 + 0.5), 0, 255)
	if targetBucket <= texture.waveCursor then
		return
	end
	local size = texture.size
	local actBuf = texture.activated
	local pixels = texture.pixels
	local basePixels = texture.basePixels
	local maskPixels = texture.totem.maskPixels
	local buckets = texture.totem.waveBuckets
	local useFlash = withFlash and not texture.rebuilding and TotemConfig.IsFlashEnabled(texture.effects.strokeFlash)
	local defaultIntensity = ResolveStrokeFlashParams(texture.effects)
	local flashRatio = if useFlash and texture.effects.strokeFlash.intensity > 0
		then defaultIntensity / texture.effects.strokeFlash.intensity
		else (if useFlash then 1 else 0)
	local flashPixels: { number }? = if useFlash then {} else nil

	for b = texture.waveCursor + 1, targetBucket do
		local list = buckets[b]
		if not list then
			continue
		end
		for _, pixelIndex in list do
			if buffer.readu8(actBuf, pixelIndex) < 255 then
				buffer.writeu8(actBuf, pixelIndex, 255)
				texture.hasActivated = true
				CompositePixel(pixels, basePixels, maskPixels, texture.effects, pixelIndex, 255, flashRatio, 0, texture.overlayOnly, 0, 0, texture.flowTailR, texture.flowTailG, texture.flowTailB, texture.flowCoreR, texture.flowCoreG, texture.flowCoreB)
				local py = math.floor(pixelIndex / size)
				MarkDirtyPixel(texture, pixelIndex - py * size, py)
				if flashPixels and buffer.readu8(maskPixels, pixelIndex * 4 + 3) > 0 then
					table.insert(flashPixels, pixelIndex)
				end
			end
		end
	end
	texture.waveCursor = targetBucket
	if flashPixels and #flashPixels > 0 then
		RecordFlash(texture, flashPixels)
	end
end

local function CopyDirtyRegion(source: buffer, size: number, box: DirtyBox): (number, number, buffer)
	local width = box.maxX - box.minX + 1
	local height = box.maxY - box.minY + 1
	local rowBytes = width * 4
	local pixels = buffer.create(rowBytes * height)
	for row = 0, height - 1 do
		buffer.copy(pixels, row * rowBytes, source, ((box.minY + row) * size + box.minX) * 4, rowBytes)
	end
	return width, height, pixels
end

local function Commit(texture: Texture): ()
	local size = texture.size
	local source = texture.pixels
	if texture.fullDirty then
		texture.image:WritePixelsBuffer(Vector2.zero, Vector2.new(size, size), source)
		texture.fullDirty = false
		table.clear(texture.dirtyBoxes)
		texture.dirty = false
		return
	end
	local boxCount = 0
	local dirtyArea = 0
	local allMinX, allMinY, allMaxX, allMaxY = size, size, -1, -1
	for _, box in texture.dirtyBoxes do
		boxCount += 1
		dirtyArea += (box.maxX - box.minX + 1) * (box.maxY - box.minY + 1)
		if box.minX < allMinX then allMinX = box.minX end
		if box.minY < allMinY then allMinY = box.minY end
		if box.maxX > allMaxX then allMaxX = box.maxX end
		if box.maxY > allMaxY then allMaxY = box.maxY end
	end
	local spanW = allMaxX - allMinX + 1
	local spanH = allMaxY - allMinY + 1
	local mergedSpanArea = if allMaxX >= allMinX and allMaxY >= allMinY then spanW * spanH else 0
	if dirtyArea > size * size * 0.55 then
		texture.image:WritePixelsBuffer(Vector2.zero, Vector2.new(size, size), source)
	elseif boxCount > MaxSeparateDirtyCommits and mergedSpanArea > 0 and mergedSpanArea <= dirtyArea * 1.6 then
		if mergedSpanArea > size * size * 0.7 then
			texture.image:WritePixelsBuffer(Vector2.zero, Vector2.new(size, size), source)
		else
			local merged: DirtyBox = { minX = allMinX, minY = allMinY, maxX = allMaxX, maxY = allMaxY }
			local width, height, pixels = CopyDirtyRegion(source, size, merged)
			texture.image:WritePixelsBuffer(Vector2.new(allMinX, allMinY), Vector2.new(width, height), pixels)
		end
	else
		for _, box in texture.dirtyBoxes do
			local width, height, pixels = CopyDirtyRegion(source, size, box)
			texture.image:WritePixelsBuffer(Vector2.new(box.minX, box.minY), Vector2.new(width, height), pixels)
		end
	end
	table.clear(texture.dirtyBoxes)
	texture.dirty = false
end

local function UploadTint(texture: Texture, brightness: number): ()
	if #texture.flashes > 0 then
		table.clear(texture.flashes)
	end
	local maskPixels = texture.totem.maskPixels
	local actBuf = texture.activated
	local basePixels = texture.basePixels
	local pixels = texture.pixels
	local effects = texture.effects
	local overlayOnly = texture.overlayOnly
	for _, pixelIndex in texture.totem.totemIndices do
		local act = buffer.readu8(actBuf, pixelIndex)
		if act > 0 then
			CompositePixel(pixels, basePixels, maskPixels, effects, pixelIndex, act, 0, brightness, overlayOnly)
		end
	end
	texture.fullDirty = true
	texture.dirty = true
	Commit(texture)
end

function View.RemoveTexture(self: View, id: string): ()
	self.sacrificeStep[id] = nil
	local texture: Texture? = self.textures[id]
	if not texture then
		return
	end
	SetTexture(self, id, texture.model, nil, nil)
	if texture.overlayAppearance then
		texture.overlayAppearance:Destroy()
		texture.overlayAppearance = nil
	end
	table.clear(texture.dirtyBoxes)
	table.clear(texture.flashes)
	table.clear(texture.flowBuckets)
	table.clear(texture.unlockedFlowPartIds)
	texture.unlockedFlowCount = 0
	texture.image:Destroy()
	self.textures[id] = nil
end

function View.SetMirror(self: View, id: string, source: string?): ()
	if self.mirrors[id] == source then
		return
	end
	self:RemoveTexture(id)
	if source then
		self.mirrors[id] = source
	else
		self.mirrors[id] = nil
	end
	self.queue[id], self.heads[id] = nil, nil
	local model = self.models[id]
	if model then
		local texture = if source then self.textures[source] else nil
		SetModelTexture(
			model,
			if texture and not texture.rebuilding then texture.image else nil,
			if texture and not texture.rebuilding then texture.overlayAppearance else nil
		)
	end
end

function View.ReleaseMirrors(self: View, id: string): ()
	self:SetMirror(id, nil)
	for mirror, source in self.mirrors do
		if source == id then
			self:SetMirror(mirror, nil)
		end
	end
end

function View.SetTotem(self: View, id: string, totemId: string?): ()
	local resolved = if totemId and totemId ~= "" then totemId else TotemConfig.GetDefaultId()
	if self.totemIds[id] == resolved then
		return
	end
	self.totemIds[id] = resolved
	if self.textures[id] then
		self:RemoveTexture(id)
	end
end

function View.SetAlwaysVisible(self: View, id: string, visible: boolean): ()
	if visible then
		self.alwaysShow[id] = true
	else
		self.alwaysShow[id] = nil
	end
end

local function SegmentToOp(segment: Types.VisualSegment): QueuedOp?
	if segment.mode == "Wave" then
		return { mode = "Wave", waveProgress = segment.waveProgress or 1, flash = false }
	end
	if segment.mode == "Dot" and segment.dotX ~= nil and segment.dotY ~= nil then
		return {
			mode = "Dot",
			partName = segment.part,
			dotX = segment.dotX,
			dotY = segment.dotY,
			dotRadius = segment.dotRadius or Config.Paint.Brush.Radius,
			flash = false,
		}
	end
	return nil
end

function View.Ensure(self: View, id: string): Texture?
	if os.clock() < (self.retryAfter[id] or 0) then
		return nil
	end
	local model = self.models[id]
	if not model or not model.Parent then
		return nil
	end
	local size = if self.active == id then Config.Paint.Texture.ActiveSize else Config.Paint.Texture.ObserverSize
	local totemId = self.totemIds[id] or TotemConfig.GetDefaultId()
	local texture: Texture? = self.textures[id]
	-- 已有高分辨率图集继续驻留，避免降采样重画；仅在需要升级分辨率或切换图腾时重建。
	if texture and (texture.size < size or texture.totemId ~= totemId) then
		self:RemoveTexture(id)
		texture = nil
	end
	if not texture then
		local totem = GetTotemLookup(self, totemId, size)
		if not totem then
			return nil
		end
		local overlayOnly = model:GetAttribute("PaintOverlayOnly") == true
		local uri = if overlayOnly then nil else model:GetAttribute("PaintBaseTexture")
		local basePixels: buffer? = nil
		if type(uri) == "string" then
			basePixels = GetBasePixels(self, uri, size)
			if not basePixels then
				return nil
			end
		end
		local count = 0
		local oldest: string? = nil
		for key, entry in self.textures do
			count += 1
			if key ~= self.active and (not oldest or entry.used < (self.textures[oldest] :: Texture).used) then
				oldest = key
			end
		end
		if count >= Config.Paint.Texture.ResidentLimit and oldest then
			self:RemoveTexture(oldest)
		end
		local ok, image = pcall(function(): EditableImage?
			return AssetService:CreateEditableImage({ Size = Vector2.new(size, size) })
		end)
		if not ok or not image then
			if not self.failed then
				warn("[Paint] EditableImage unavailable; curved painting requires Mesh / Image APIs and client memory.")
			end
			self.failed = true
			self.retryAfter[id] = os.clock() + 3
			return nil
		end
		local pixels = buffer.create(size * size * 4)
		local activated = buffer.create(size * size)
		local initialQueue: { QueuedOp } = {}
		for _, segment in pairs(self.records[id] or {}) do
			if segment.totemId and segment.totemId ~= "" then
				totemId = segment.totemId
				self.totemIds[id] = totemId
			end
			local op = SegmentToOp(segment)
			if op then
				table.insert(initialQueue, op)
			end
		end
		if self.activatedAll[id] then
			table.insert(initialQueue, { mode = "All", flash = false })
		elseif self.waveTargets[id] ~= nil then
			table.insert(initialQueue, { mode = "Wave", waveProgress = self.waveTargets[id], flash = false })
		end
		local totemCfg = TotemConfig.Get(totemId)
		local brushColor = totemCfg.brush.color
		local coreR, coreG, coreB, tailR, tailG, tailB = DeriveFlowColors(brushColor)
		local created: Texture = {
			image = image,
			overlayOnly = overlayOnly,
			baseUri = if type(uri) == "string" then uri else nil,
			basePixels = basePixels,
			totem = totem,
			totemId = totemId,
			effects = totemCfg.effects,
			activated = activated,
			pixels = pixels,
			size = size,
			chunkGrid = math.ceil(size / DirtyChunkSize),
			model = model,
			dirty = true,
			fullDirty = true,
			dirtyBoxes = {},
			flashes = {},
			used = os.clock(),
			rebuilding = true,
			waveCursor = -1,
			flowTailR = tailR,
			flowTailG = tailG,
			flowTailB = tailB,
			flowCoreR = coreR,
			flowCoreG = coreG,
			flowCoreB = coreB,
			flowBuckets = {},
			flowPeakBucket = nil,
			flowLastTick = 0,
			unlockedFlowPartIds = {},
			unlockedFlowCount = 0,
			hasActivated = false,
		}
		ApplyGuideBase(self, created)
		texture = created
		self.textures[id] = created
		if created.overlayOnly then
			EnsureOverlayAppearance(self, id, created)
		end
		self.failed = false
		self.queue[id] = initialQueue
		self.heads[id] = 1
	end
	if not texture then
		return nil
	end
	texture.model, texture.used = model, os.clock()
	return texture
end

function View.Bind(self: View, id: string, model: Model, records: { [string]: Types.VisualSegment }): ()
	if self.models[id] == model then
		self.records[id] = records
		return
	end
	self.models[id], self.records[id] = model, records
	local source = self.mirrors[id]
	if source then
		local texture = self.textures[source]
		if texture and not texture.rebuilding then
			SetModelTexture(model, texture.image, texture.overlayAppearance)
		end
		return
	end
	local texture = self.textures[id]
	if texture then
		texture.model = model
		if not texture.rebuilding then
			SetTexture(self, id, model, texture.image, texture.overlayAppearance)
		end
	end
end

function View.ApplyDot(self: View, id: string, restX: number, restY: number, radius: number, recordFlash: boolean?, partName: string?): number
	if self.mirrors[id] then
		return 0
	end
	local flash = recordFlash ~= false
	local texture = self.textures[id]
	if texture and not texture.rebuilding then
		local newlyCore = ActivateDotOnTexture(texture, restX, restY, radius, flash, partName)
		if self.diagnostics then
			self.diagnostics.submitted += 1
			self.diagnostics.completed += 1
		end
		return newlyCore
	end
	local queue = self.queue[id] or {}
	self.queue[id] = queue
	table.insert(queue, { mode = "Dot", partName = partName, dotX = restX, dotY = restY, dotRadius = radius, flash = flash })
	if self.diagnostics then
		self.diagnostics.submitted += 1
	end
	return 0
end

function View.ActivateAll(self: View, id: string, withFlash: boolean?): number
	if self.mirrors[id] then
		return 0
	end
	self.activatedAll[id] = true
	local flash = withFlash == true
	local texture = self.textures[id]
	if texture and not texture.rebuilding then
		return ActivateAllOnTexture(texture, flash)
	end
	local queue = self.queue[id] or {}
	self.queue[id] = queue
	table.insert(queue, { mode = "All", flash = flash })
	return 0
end

function View.SetWaveProgress(self: View, id: string, progress: number): ()
	if self.mirrors[id] then
		return
	end
	local clamped = math.clamp(progress, 0, 1)
	self.waveTargets[id] = clamped
	self.alwaysShow[id] = true
	local texture = self.textures[id]
	if texture and not texture.rebuilding then
		ApplyWaveOnTexture(texture, clamped, true)
		return
	end
	local queue = self.queue[id] or {}
	self.queue[id] = queue
	table.insert(queue, { mode = "Wave", waveProgress = clamped, flash = true })
end

function View.Apply(self: View, id: string, segment: Types.VisualSegment): ()
	if self.mirrors[id] then
		return
	end
	if segment.totemId and segment.totemId ~= "" then
		self:SetTotem(id, segment.totemId)
	end
	local op = SegmentToOp(segment)
	if not op then
		return
	end
	if op.mode == "Wave" and (op.waveProgress or 0) >= 1 then
		self:ActivateAll(id, false)
		return
	end
	local queue = self.queue[id] or {}
	self.queue[id] = queue
	table.insert(queue, op)
	if self.diagnostics then
		self.diagnostics.submitted += 1
	end
end

function View.IsReady(self: View, id: string): boolean
	local texture = self.textures[id]
	if not texture then
		return self.failed
	end
	return not texture.rebuilding and not texture.dirty and (self.heads[id] or 1) > #(self.queue[id] or {})
end

function View.Warmup(self: View, id: string): ()
	self.alwaysShow[id] = true
	self:Update(id)
end

function View.Prewarm(self: View, baseTextureUris: { string }?): ()
	self.prewarmRequested = true
	if baseTextureUris then
		for _, uri in baseTextureUris do
			if type(uri) == "string" and uri ~= "" then
				self.prewarmBaseUris[uri] = true
			end
		end
	end
	for _, entry in TotemConfig.GetAll() do
		GetTotemLookup(self, entry.id, Config.Paint.Texture.ActiveSize)
	end
	for baseUri in self.prewarmBaseUris do
		GetBasePixels(self, baseUri, Config.Paint.Texture.ActiveSize)
	end
	PrerenderReadyGuides(self)
end

local function ProcessOps(self: View, id: string, texture: Texture, deadline: number): ()
	local queue = self.queue[id] or {}
	local head = self.heads[id] or 1
	local processed = 0
	while head <= #queue do
		local op = queue[head]
		head += 1
		if op.mode == "All" then
			ActivateAllOnTexture(texture, op.flash == true)
		elseif op.mode == "Wave" then
			ApplyWaveOnTexture(texture, op.waveProgress or 1, op.flash == true)
		elseif op.mode == "Dot" and op.dotX ~= nil and op.dotY ~= nil then
			ActivateDotOnTexture(texture, op.dotX, op.dotY, op.dotRadius or Config.Paint.Brush.Radius, op.flash == true, op.partName)
			if self.diagnostics then
				self.diagnostics.completed += 1
			end
		end
		processed += 1
		if processed % OpsPerBudgetSlice == 0 and os.clock() >= deadline then
			break
		end
	end
	self.heads[id] = head
	if head > #queue then
		self.queue[id] = {}
		self.heads[id] = 1
	end
end

function View.Update(self: View, active: string?): ()
	local previousActive = self.active
	if previousActive and previousActive ~= active then
		self:SetAssistPart(previousActive, nil, false)
		local prevTexture = self.textures[previousActive]
		if prevTexture then
			ClearFlowGlow(prevTexture)
			if prevTexture.dirty and not prevTexture.rebuilding then
				Commit(prevTexture)
			end
		end
	end
	self.active = active
	local camera = workspace.CurrentCamera
	local visible: { { id: string, distance: number } } = {}
	for id, records in self.records do
		local model = self.models[id]
		if self.mirrors[id] or not model or not model.Parent then
			continue
		end
		local hasPending = next(records) ~= nil
			or self.alwaysShow[id] == true
			or self.activatedAll[id] == true
			or self.waveTargets[id] ~= nil
			or (self.queue[id] ~= nil and #(self.queue[id]) > 0)
		if not hasPending and id ~= active then
			continue
		end
		local distance = if camera then (model:GetPivot().Position - camera.CFrame.Position).Magnitude else 0
		if distance > Config.Paint.Texture.ViewDistance and id ~= active then
			self:RemoveTexture(id)
			continue
		end
		table.insert(visible, { id = id, distance = if id == active then -1 else distance })
	end
	table.sort(visible, function(a, b)
		return a.distance < b.distance
	end)

	local resident: { [string]: boolean } = {}
	for index, entry in visible do
		if index <= Config.Paint.Texture.ResidentLimit then
			resident[entry.id] = true
		end
	end
	for id in self.textures do
		if not resident[id] then
			self:RemoveTexture(id)
		end
	end

	local now = os.clock()
	for index, entry in visible do
		if index > Config.Paint.Texture.ResidentLimit then
			break
		end
		local id = entry.id
		local texture = self:Ensure(id)
		if not texture then
			continue
		end
		local isActive = id == active
		local budget = if isActive then Config.Paint.Texture.ActiveRasterBudgetSeconds else Config.Paint.Texture.RasterBudgetSeconds
		local deadline = os.clock() + budget
		ProcessOps(self, id, texture, deadline)
		local complete = (self.heads[id] or 1) > #(self.queue[id] or {})
		if texture.rebuilding and complete then
			if texture.dirty then
				local before = if self.diagnostics then os.clock() else 0
				Commit(texture)
				if self.diagnostics then
					self.diagnostics.commits += 1
					self.diagnostics.commitSeconds += os.clock() - before
				end
			end
			texture.rebuilding = false
			SetTexture(self, id, texture.model, texture.image, texture.overlayAppearance)
		end
		local flashChanged = StepFlashes(texture, now)
		local hasSacrifice = self.sacrifice[id] ~= nil and (self.sacrifice[id] :: number) > 0
		if isActive and not hasSacrifice then
			StepFlowGlow(texture, now, flashChanged)
		elseif next(texture.flowBuckets) ~= nil then
			ClearFlowGlow(texture)
		end
		local wasDirty = texture.dirty
		if texture.dirty and not texture.rebuilding then
			local before = if self.diagnostics then os.clock() else 0
			Commit(texture)
			if self.diagnostics then
				self.diagnostics.commits += 1
				self.diagnostics.commitSeconds += os.clock() - before
			end
		end
		local brightness = self.sacrifice[id]
		if brightness and brightness > 0 and not texture.rebuilding then
			local step = math.floor(brightness * SacrificeSteps + 0.5)
			if wasDirty or self.sacrificeStep[id] ~= step then
				self.sacrificeStep[id] = step
				UploadTint(texture, brightness)
			end
		end
	end
end

function View.SampleFlowPeakPoint(self: View, id: string): (BasePart?, Vector3?, Color3?)
	local texture = self.textures[id]
	if not texture or texture.rebuilding or not texture.hasActivated then
		return nil, nil, nil
	end
	local peakBucket = texture.flowPeakBucket
	if not peakBucket then
		return nil, nil, nil
	end
	local totem = texture.totem
	local buckets = totem.flowWaveBuckets
	local actBuf = texture.activated
	local partIds = totem.partIds
	local partNames = totem.partNames
	local rxBuf = totem.rxBuf
	local ryBuf = totem.ryBuf
	local model = texture.model
	local seed = math.floor(os.clock() * 997)
	for offset = 0, 2 do
		local candidates: { number } = if offset == 0 then { peakBucket } else { peakBucket - offset, peakBucket + offset }
		for _, b in candidates do
			if b < 0 or b > 255 then
				continue
			end
			local list = buckets[b]
			if not list or #list == 0 then
				continue
			end
			local count = #list
			local startIdx = (seed % count) + 1
			local stride = if count > 1 then 17 else 1
			local attempts = math.min(count, 24)
			for step = 0, attempts - 1 do
				local pick = ((startIdx - 1 + step * stride) % count) + 1
				local pixelIndex = list[pick]
				if buffer.readu8(actBuf, pixelIndex) > 0 then
					local partId = buffer.readu8(partIds, pixelIndex)
					if not texture.unlockedFlowPartIds[partId] then
						continue
					end
					local partName = if partId > 0 then partNames[partId] else nil
					if partName then
						local source = Data.Parts[partName]
						local inst = model:FindFirstChild(partName)
						if source and inst and inst:IsA("BasePart") then
							local off = pixelIndex * 4
							local rx = buffer.readf32(rxBuf, off)
							local ry = buffer.readf32(ryBuf, off)
							local localX = math.clamp((rx - source.restOffset.X) * (inst.Size.X / math.max(source.size.X, 1e-4)), -inst.Size.X * 0.46, inst.Size.X * 0.46)
							local localY = math.clamp((ry - source.restOffset.Y) * (inst.Size.Y / math.max(source.size.Y, 1e-4)), -inst.Size.Y * 0.46, inst.Size.Y * 0.46)
							local localZ = inst.Size.Z * 0.5 + 0.05
							return inst, Vector3.new(localX, localY, localZ), Color3.fromRGB(texture.flowCoreR, texture.flowCoreG, texture.flowCoreB)
						end
					end
				end
			end
		end
	end
	return nil, nil, nil
end

function View.CompleteRegionParts(self: View, id: string, partNames: { string }): ()
	if self.mirrors[id] then
		return
	end
	local texture = self.textures[id]
	if not texture or texture.rebuilding then
		return
	end
	local totem = texture.totem
	local wanted: { [string]: boolean } = {}
	for _, name in partNames do
		wanted[name] = true
	end
	for partId, name in totem.partNames do
		if wanted[name] and not texture.unlockedFlowPartIds[partId] then
			texture.unlockedFlowPartIds[partId] = true
			texture.unlockedFlowCount += 1
		end
	end
	local regCfg = Config.Paint.Rune.RegionComplete
	local size = texture.size
	local actBuf = texture.activated
	local pixels = texture.pixels
	local basePixels = texture.basePixels
	local maskPixels = totem.maskPixels
	local tailR, tailG, tailB = texture.flowTailR, texture.flowTailG, texture.flowTailB
	local coreR, coreG, coreB = texture.flowCoreR, texture.flowCoreG, texture.flowCoreB
	local baseIntensity = texture.effects.strokeFlash.intensity
	local pulseIntensity = math.clamp(regCfg.PulseIntensity, 0, 1)
	local attackSeconds = math.max(regCfg.PulseAttackSeconds or 0, 0)
	local holdSeconds = math.max(regCfg.PulseHoldSeconds or 0, 0)
	local initialRatio = if attackSeconds > 0 then 0 elseif pulseIntensity > 0 and baseIntensity > 0 then pulseIntensity / baseIntensity else 0
	local pulsePixels: { number } = {}
	for _, name in partNames do
		local indices = totem.partPixels[name]
		if not indices then
			continue
		end
		for _, pixelIndex in indices do
			if buffer.readu8(actBuf, pixelIndex) < 255 then
				buffer.writeu8(actBuf, pixelIndex, 255)
				texture.hasActivated = true
			end
			if buffer.readu8(maskPixels, pixelIndex * 4 + 3) > 0 then
				CompositePixel(pixels, basePixels, maskPixels, texture.effects, pixelIndex, 255, initialRatio, 0, texture.overlayOnly, 0, 0, tailR, tailG, tailB, coreR, coreG, coreB)
				local py = math.floor(pixelIndex / size)
				MarkDirtyPixel(texture, pixelIndex - py * size, py)
				table.insert(pulsePixels, pixelIndex)
			end
		end
	end
	if #pulsePixels > 0 and regCfg.PulseSeconds > 0 and pulseIntensity > 0 then
		RecordFlash(texture, pulsePixels, regCfg.PulseSeconds, pulseIntensity, attackSeconds, holdSeconds)
	end
end

function View.SetSacrifice(self: View, id: string, brightness: number): ()
	if self.mirrors[id] then
		return
	end
	local step = math.floor(math.clamp(brightness, 0, 1) * SacrificeSteps + 0.5)
	local shown = step / SacrificeSteps
	if step == 0 then
		self.sacrifice[id] = nil
	else
		self.sacrifice[id] = shown
	end
	local texture = self.textures[id]
	if not texture or texture.rebuilding then
		return
	end
	if (self.sacrificeStep[id] or 0) == step then
		return
	end
	self.sacrificeStep[id] = step
	UploadTint(texture, shown)
end

function View.Remove(self: View, id: string): ()
	self:RemoveTexture(id)
	self.models[id], self.records[id], self.queue[id], self.retryAfter[id], self.heads[id], self.sacrifice[id], self.sacrificeStep[id] =
		nil, nil, nil, nil, nil, nil, nil
	self.totemIds[id], self.alwaysShow[id], self.activatedAll[id], self.waveTargets[id] = nil, nil, nil, nil
end

function View.Destroy(self: View): ()
	for id in self.models do
		self:Remove(id)
	end
	table.clear(self.mirrors)
end

return View
