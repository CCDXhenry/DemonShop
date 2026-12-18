-- Studio Edit 模式 3D 实景调试舞台：将白膜置于真实画符桌、将阵法挂到真实地下室墙面，支持 3D 射线试画/试擦/点选源头与相机还原
--!strict
local AssetService = game:GetService("AssetService")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Base64 = require(script.Parent.Parent.Core.Base64)
local DataBridge = require(script.Parent.Parent.Core.DataBridge)
local TotemBaker = require(script.Parent.Parent.Core.TotemBaker)
local RitualBaker = require(script.Parent.Parent.Core.RitualBaker)

local Stage3D = {}
Stage3D.__index = Stage3D

local STAGE_NAME = "__RuneStudioPreview"
local TOTEM_SIZE = 512
local RITUAL_SIZE = 256
local FRONT_NORMAL_MIN_Z = 0.08

export type PartReport = {
	id: string,
	pct: number,
	ok: boolean,
}

type SavedCam = {
	cframe: CFrame,
	focus: CFrame,
	fov: number,
	cameraType: Enum.CameraType,
}

export type Controller = typeof(setmetatable({} :: {
	folder: Folder?,
	savedCam: SavedCam?,
	hiddenParts: { [BasePart]: number },
	-- 白膜实景状态
	totemModel: Model?,
	totemImage: EditableImage?,
	totemPixels: buffer?,
	totemBasePixels: buffer?,
	totemBaseUriLoaded: string?,
	totemUvPixels: buffer?,
	totemWaveDist: buffer?,
	totemRxBuf: buffer?,
	totemRyBuf: buffer?,
	totemHasPos: buffer?,
	totemPartIdBuf: buffer?,
	totemPartNames: { string },
	totemActivated: buffer?,
	totemCoveredBits: { [number]: boolean },
	totemCoveredCount: number,
	totemDraft: DataBridge.TotemDraft?,
	totemPartsData: { [string]: TotemBaker.PartSource }?,
	totemBounds: TotemBaker.ProjectionBounds?,
	totemModeProgress: number,
	totemFlashRatio: number,
	totemHighlightPart: string?,
	-- 墙阵实景状态
	wallInfo: DataBridge.RitualWallInfo?,
	wallGui: SurfaceGui?,
	wallImage: EditableImage?,
	wallPixels: buffer?,
	wallLightPart: BasePart?,
	wallLight: PointLight?,
	wallPinsFolder: Folder?,
	wallBaked: RitualBaker.BakedSigilResult?,
	wallSrcPixels: buffer?,
	wallDraft: DataBridge.RitualDraft?,
	wallMode: "Preview" | "Erase",
	wallProgress: number,
	wallLitCells: { [number]: boolean },
	wallLitCount: number,
	wallPurify: { number },
	wallCleared: boolean,
	wallShowSeeds: boolean,
}, Stage3D))

function Stage3D.new(): Controller
	return setmetatable({
		folder = nil,
		savedCam = nil,
		hiddenParts = {},
		totemModel = nil,
		totemImage = nil,
		totemPixels = nil,
		totemBasePixels = nil,
		totemBaseUriLoaded = nil,
		totemUvPixels = nil,
		totemWaveDist = nil,
		totemRxBuf = nil,
		totemRyBuf = nil,
		totemHasPos = nil,
		totemPartIdBuf = nil,
		totemPartNames = {},
		totemActivated = nil,
		totemCoveredBits = {},
		totemCoveredCount = 0,
		totemDraft = nil,
		totemPartsData = nil,
		totemBounds = nil,
		totemModeProgress = 0.5,
		totemFlashRatio = 0,
		totemHighlightPart = nil,
		wallInfo = nil,
		wallGui = nil,
		wallImage = nil,
		wallPixels = nil,
		wallLightPart = nil,
		wallLight = nil,
		wallPinsFolder = nil,
		wallBaked = nil,
		wallSrcPixels = nil,
		wallDraft = nil,
		wallMode = "Preview" :: "Preview" | "Erase",
		wallProgress = 0.5,
		wallLitCells = {},
		wallLitCount = 0,
		wallPurify = {},
		wallCleared = false,
		wallShowSeeds = true,
	}, Stage3D)
end

local function EnsureFolder(self: Controller): Folder
	if self.folder and self.folder.Parent then
		return self.folder
	end
	local existing = workspace:FindFirstChild(STAGE_NAME)
	if existing then
		existing:Destroy()
	end
	local f = Instance.new("Folder")
	f.Name = STAGE_NAME
	f.Archivable = false
	f.Parent = workspace
	self.folder = f
	return f
end

function Stage3D.SaveCamera(self: Controller): ()
	if self.savedCam then
		return
	end
	local cam = workspace.CurrentCamera
	if cam then
		self.savedCam = {
			cframe = cam.CFrame,
			focus = cam.Focus,
			fov = cam.FieldOfView,
			cameraType = cam.CameraType,
		}
	end
end

function Stage3D.RestoreCamera(self: Controller): ()
	local saved = self.savedCam
	if not saved then
		return
	end
	self.savedCam = nil
	local cam = workspace.CurrentCamera
	if cam then
		cam.CameraType = saved.cameraType
		cam.FieldOfView = saved.fov
		cam.Focus = saved.focus
		cam.CFrame = saved.cframe
	end
end

local function ClearTotemPreview(self: Controller): ()
	if self.totemImage then
		self.totemImage:Destroy()
		self.totemImage = nil
	end
	if self.totemModel then
		self.totemModel:Destroy()
		self.totemModel = nil
	end
	self.totemPixels = nil
	self.totemUvPixels = nil
	self.totemActivated = nil
	table.clear(self.totemCoveredBits)
	self.totemCoveredCount = 0
	self.totemHighlightPart = nil
end

local function ClearWallPreview(self: Controller): ()
	if self.wallImage then
		self.wallImage:Destroy()
		self.wallImage = nil
	end
	if self.wallGui then
		self.wallGui:Destroy()
		self.wallGui = nil
	end
	if self.wallLightPart then
		self.wallLightPart:Destroy()
		self.wallLightPart = nil
	end
	if self.wallPinsFolder then
		self.wallPinsFolder:Destroy()
		self.wallPinsFolder = nil
	end
	self.wallLight = nil
	self.wallPixels = nil
end

local function RestoreHiddenMarkers(self: Controller): ()
	for part, oldMod in self.hiddenParts do
		if part.Parent then
			part.LocalTransparencyModifier = oldMod
		end
	end
	table.clear(self.hiddenParts)
end

local function HideMarkerLocal(self: Controller, root: Instance?): ()
	if not root then
		return
	end
	if root:IsA("BasePart") and self.hiddenParts[root] == nil then
		self.hiddenParts[root] = root.LocalTransparencyModifier
		root.LocalTransparencyModifier = 1
	end
	for _, desc in root:GetDescendants() do
		if desc:IsA("BasePart") and self.hiddenParts[desc] == nil then
			self.hiddenParts[desc] = desc.LocalTransparencyModifier
			desc.LocalTransparencyModifier = 1
		end
	end
end

function Stage3D.Clear(self: Controller): ()
	RestoreHiddenMarkers(self)
	ClearTotemPreview(self)
	ClearWallPreview(self)
	if self.folder then
		self.folder:Destroy()
		self.folder = nil
	end
	local orphan = workspace:FindFirstChild(STAGE_NAME)
	if orphan then
		orphan:Destroy()
	end
end

local function EnsureTotemUvMapping(
	self: Controller,
	parts: { [string]: TotemBaker.PartSource },
	bounds: TotemBaker.ProjectionBounds
): ()
	if self.totemRxBuf and self.totemRyBuf and self.totemHasPos and self.totemWaveDist then
		return
	end
	local totalPixels = TOTEM_SIZE * TOTEM_SIZE
	local rxBuf = buffer.create(totalPixels * 4)
	local ryBuf = buffer.create(totalPixels * 4)
	local hasPos = buffer.create(totalPixels)
	local partIdBuf = buffer.create(totalPixels)
	local waveDist = buffer.create(totalPixels)
	buffer.fill(waveDist, 0, 255)
	local partNames: { string } = {}
	local maxR = math.max(bounds.maxRadius, 1e-4)

	for partName, part in parts do
		table.insert(partNames, partName)
		local pid = #partNames
		local size = part.size
		local rest = part.restOffset
		local verts = part.vertices
		local uvs = part.uvs
		for _, tri in part.triangles do
			local v0, v1, v2 = verts[tri[1]], verts[tri[2]], verts[tri[3]]
			local pax, pay, paz = v0.X * size.X + rest.X, v0.Y * size.Y + rest.Y, v0.Z * size.Z + rest.Z
			local pbx, pby, pbz = v1.X * size.X + rest.X, v1.Y * size.Y + rest.Y, v1.Z * size.Z + rest.Z
			local pcx, pcy, pcz = v2.X * size.X + rest.X, v2.Y * size.Y + rest.Y, v2.Z * size.Z + rest.Z
			local ab3x, ab3y, ab3z = pbx - pax, pby - pay, pbz - paz
			local ac3x, ac3y, ac3z = pcx - pax, pcy - pay, pcz - paz
			local nx = ab3y * ac3z - ab3z * ac3y
			local ny = ab3z * ac3x - ab3x * ac3z
			local nz = ab3x * ac3y - ab3y * ac3x
			local nLen = math.sqrt(nx * nx + ny * ny + nz * nz)
			if nLen <= 1e-8 or nz / nLen < FRONT_NORMAL_MIN_Z then
				continue
			end
			local uva, uvb, uvc = uvs[tri[1]], uvs[tri[2]], uvs[tri[3]]
			local ax, ay = uva.X * TOTEM_SIZE, (1 - uva.Y) * TOTEM_SIZE
			local bx, by = uvb.X * TOTEM_SIZE, (1 - uvb.Y) * TOTEM_SIZE
			local cx, cy = uvc.X * TOTEM_SIZE, (1 - uvc.Y) * TOTEM_SIZE
			local abx, aby = bx - ax, by - ay
			local acx, acy = cx - ax, cy - ay
			local det = abx * acy - aby * acx
			if math.abs(det) < 1e-8 then
				continue
			end
			local x0 = math.max(0, math.floor(math.min(ax, bx, cx)))
			local x1 = math.min(TOTEM_SIZE - 1, math.ceil(math.max(ax, bx, cx)))
			local y0 = math.max(0, math.floor(math.min(ay, by, cy)))
			local y1 = math.min(TOTEM_SIZE - 1, math.ceil(math.max(ay, by, cy)))
			for py = y0, y1 do
				local dy = py + 0.5 - ay
				local row = py * TOTEM_SIZE
				for px = x0, x1 do
					local dx = px + 0.5 - ax
					local u = (dx * acy - dy * acx) / det
					local v = (abx * dy - aby * dx) / det
					if u >= -0.005 and v >= -0.005 and u + v <= 1.005 then
						local cu = math.clamp(u, 0, 1)
						local cv = math.clamp(v, 0, 1 - cu)
						local cw = 1 - cu - cv
						local idx = row + px
						local rx = cw * pax + cu * pbx + cv * pcx
						local ry = cw * pay + cu * pby + cv * pcy
						buffer.writeu8(hasPos, idx, 1)
						buffer.writef32(rxBuf, idx * 4, rx)
						buffer.writef32(ryBuf, idx * 4, ry)
						buffer.writeu8(partIdBuf, idx, pid)
						local dxr, dyr = rx - bounds.chestX, ry - bounds.chestY
						local d = math.sqrt(dxr * dxr + dyr * dyr)
						buffer.writeu8(waveDist, idx, math.clamp(math.floor((d / maxR) * 255 + 0.5), 0, 255))
					end
				end
			end
		end
	end
	self.totemRxBuf = rxBuf
	self.totemRyBuf = ryBuf
	self.totemHasPos = hasPos
	self.totemPartIdBuf = partIdBuf
	self.totemPartNames = partNames
	self.totemWaveDist = waveDist
end

local function ScaleBaseRgba(raw: buffer, srcW: number, srcH: number, dst: number): buffer
	local out = buffer.create(dst * dst * 4)
	for dy = 0, dst - 1 do
		local sy = math.clamp(math.floor((dy + 0.5) * srcH / dst), 0, srcH - 1)
		local row = dy * dst
		for dx = 0, dst - 1 do
			local sx = math.clamp(math.floor((dx + 0.5) * srcW / dst), 0, srcW - 1)
			buffer.writeu32(out, (row + dx) * 4, buffer.readu32(raw, (sy * srcW + sx) * 4))
		end
	end
	return out
end

local function EnsureBaseAtlas(self: Controller, model: Model): ()
	local baseAttr = model:GetAttribute("PaintBaseTexture")
	if typeof(baseAttr) ~= "string" or baseAttr == "" or self.totemBaseUriLoaded == baseAttr then
		return
	end
	self.totemBaseUriLoaded = baseAttr
	task.spawn(function()
		local ok, img = pcall(function(): EditableImage
			return AssetService:CreateEditableImageAsync(Content.fromUri(baseAttr))
		end)
		if ok and img then
			local raw = img:ReadPixelsBuffer(Vector2.zero, img.Size)
			local w, h = img.Size.X, img.Size.Y
			img:Destroy()
			self.totemBasePixels = ScaleBaseRgba(raw, w, h, TOTEM_SIZE)
			if self.totemImage then
				self:RenderTotem()
			end
		end
	end)
end

function Stage3D.RenderTotem(self: Controller): ()
	local img = self.totemImage
	local pixels = self.totemPixels
	local uvPixels = self.totemUvPixels
	local draft = self.totemDraft
	if not img or not pixels or not uvPixels or not draft then
		return
	end

	local basePixels = self.totemBasePixels
	local actBuf = self.totemActivated
	local partIdBuf = self.totemPartIdBuf
	local hlPartId = 0
	if self.totemHighlightPart and partIdBuf then
		for pid, pName in self.totemPartNames do
			if pName == self.totemHighlightPart then
				hlPartId = pid
				break
			end
		end
	end

	local gR = draft.guideColor.R * 255
	local gG = draft.guideColor.G * 255
	local gB = draft.guideColor.B * 255
	local gOpacity = if draft.guideEnabled then draft.guideOpacity else 0
	local flash = math.clamp(self.totemFlashRatio, 0, 1) * (if draft.strokeFlashEnabled then draft.strokeFlashIntensity else 0)

	local total = TOTEM_SIZE * TOTEM_SIZE
	for idx = 0, total - 1 do
		local off = idx * 4
		local baseR = if basePixels then buffer.readu8(basePixels, off) else 245
		local baseG = if basePixels then buffer.readu8(basePixels, off + 1) else 245
		local baseB = if basePixels then buffer.readu8(basePixels, off + 2) else 245
		local alpha = buffer.readu8(uvPixels, off + 3)

		if alpha == 0 then
			buffer.writeu8(pixels, off, baseR)
			buffer.writeu8(pixels, off + 1, baseG)
			buffer.writeu8(pixels, off + 2, baseB)
			buffer.writeu8(pixels, off + 3, 255)
		else
			local isAct = actBuf ~= nil and buffer.readu8(actBuf, idx) > 0
			if isAct then
				local a = alpha / 255
				local r = baseR + (buffer.readu8(uvPixels, off) - baseR) * a
				local g = baseG + (buffer.readu8(uvPixels, off + 1) - baseG) * a
				local b = baseB + (buffer.readu8(uvPixels, off + 2) - baseB) * a
				if flash > 0 then
					local boost = a * flash
					r = r + (255 - r) * boost
					g = g + (255 - g) * boost
					b = b + (255 - b) * boost
				end
				buffer.writeu8(pixels, off, math.clamp(math.floor(r + 0.5), 0, 255))
				buffer.writeu8(pixels, off + 1, math.clamp(math.floor(g + 0.5), 0, 255))
				buffer.writeu8(pixels, off + 2, math.clamp(math.floor(b + 0.5), 0, 255))
				buffer.writeu8(pixels, off + 3, 255)
			elseif hlPartId > 0 and partIdBuf and buffer.readu8(partIdBuf, idx) == hlPartId then
				local a = alpha / 255
				local r = baseR + (0 - baseR) * a
				local g = baseG + (224 - baseG) * a
				local b = baseB + (255 - baseB) * a
				buffer.writeu8(pixels, off, math.clamp(math.floor(r + 0.5), 0, 255))
				buffer.writeu8(pixels, off + 1, math.clamp(math.floor(g + 0.5), 0, 255))
				buffer.writeu8(pixels, off + 2, math.clamp(math.floor(b + 0.5), 0, 255))
				buffer.writeu8(pixels, off + 3, 255)
			elseif gOpacity > 0 then
				local ga = (alpha / 255) * gOpacity
				local r = baseR + (gR - baseR) * ga
				local g = baseG + (gG - baseG) * ga
				local b = baseB + (gB - baseB) * ga
				buffer.writeu8(pixels, off, math.clamp(math.floor(r + 0.5), 0, 255))
				buffer.writeu8(pixels, off + 1, math.clamp(math.floor(g + 0.5), 0, 255))
				buffer.writeu8(pixels, off + 2, math.clamp(math.floor(b + 0.5), 0, 255))
				buffer.writeu8(pixels, off + 3, 255)
			else
				buffer.writeu8(pixels, off, baseR)
				buffer.writeu8(pixels, off + 1, baseG)
				buffer.writeu8(pixels, off + 2, baseB)
				buffer.writeu8(pixels, off + 3, 255)
			end
		end
	end
	pcall(function()
		img:WritePixelsBuffer(Vector2.zero, Vector2.new(TOTEM_SIZE, TOTEM_SIZE), pixels)
	end)
end

function Stage3D.ApplyTotemWave(self: Controller, progress01: number, flashRatio: number?): ()
	self.totemModeProgress = progress01
	self.totemFlashRatio = flashRatio or 0
	local actBuf = self.totemActivated
	local waveBuf = self.totemWaveDist
	local uvPixels = self.totemUvPixels
	if actBuf and waveBuf and uvPixels then
		local threshold = math.floor(math.clamp(progress01, 0, 1) * 255 + 0.5)
		local total = TOTEM_SIZE * TOTEM_SIZE
		for idx = 0, total - 1 do
			local active = buffer.readu8(uvPixels, idx * 4 + 3) > 0
				and (progress01 >= 0.999 or (progress01 > 0 and buffer.readu8(waveBuf, idx) <= threshold))
			buffer.writeu8(actBuf, idx, if active then 255 else 0)
		end
	end
	self:RenderTotem()
end

function Stage3D.ResetTotemStroke(self: Controller): ()
	if self.totemActivated then
		buffer.fill(self.totemActivated, 0, 0)
	end
	table.clear(self.totemCoveredBits)
	self.totemCoveredCount = 0
	self.totemFlashRatio = 0
	self:RenderTotem()
end

function Stage3D.ShowTotem(
	self: Controller,
	uvPixels: buffer,
	parts: { [string]: TotemBaker.PartSource }?,
	bounds: TotemBaker.ProjectionBounds?,
	draft: DataBridge.TotemDraft,
	progress01: number,
	flashRatio: number?
): (boolean, string?)
	ClearWallPreview(self)
	local folder = EnsureFolder(self)

	if not self.totemModel or not self.totemModel.Parent then
		local tpl = DataBridge.GetWhiteR15Template()
		if not tpl then
			return false, "未找到 ReplicatedStorage.Models.Characters.WhiteR15-People 模板"
		end
		local tableInfo = DataBridge.GetPaintTableInfo()
		if tableInfo.tableModel then
			HideMarkerLocal(self, tableInfo.tableModel:FindFirstChild("BodyPlacementMarkers"))
			HideMarkerLocal(self, tableInfo.tableModel:FindFirstChild("CameraMarker"))
			HideMarkerLocal(self, tableInfo.tableModel:FindFirstChild("BodyPlacementAnchor"))
		end
		local clone = tpl:Clone()
		clone.Name = "PreviewWhiteBody"
		clone.Archivable = false
		for _, desc in clone:GetDescendants() do
			if desc:IsA("BasePart") then
				desc.Anchored = true
				desc.CanCollide = false
				desc.CanQuery = true
			elseif desc:IsA("Attachment") then
				desc.Visible = false
			end
		end
		if tableInfo.applyToModel then
			tableInfo.applyToModel(clone)
		else
			clone:PivotTo(tableInfo.tablePose)
		end
		local torso = clone:FindFirstChild("UpperTorso")
		if torso and torso:IsA("BasePart") then
			local frontAtt = torso:FindFirstChild("BodyFrontAttachment")
			local isFaceDown = if frontAtt and frontAtt:IsA("Attachment")
				then frontAtt.WorldPosition.Y < torso.Position.Y
				else (clone:GetAttribute("SurfaceVersion") == 3 and torso.CFrame.ZVector.Y < 0)
			if isFaceDown then
				local flipAroundUp = CFrame.new(torso.Position)
					* CFrame.fromAxisAngle(torso.CFrame.YVector, math.pi)
					* CFrame.new(-torso.Position)
				for _, part in clone:GetChildren() do
					if part:IsA("BasePart") then
						part.CFrame = flipAroundUp * part.CFrame
					end
				end
			end
		end
		for _, desc in clone:GetDescendants() do
			if desc:IsA("Attachment") or desc:IsA("Motor6D") or desc:IsA("WeldConstraint") or desc:IsA("Constraint") then
				desc:Destroy()
			end
		end
		clone.Parent = folder
		self.totemModel = clone
		EnsureBaseAtlas(self, clone)
	end

	if not self.totemImage then
		local ok, img = pcall(function(): EditableImage
			return AssetService:CreateEditableImage({ Size = Vector2.new(TOTEM_SIZE, TOTEM_SIZE) })
		end)
		if not ok or not img then
			return false, "EditableImage 创建失败"
		end
		self.totemImage = img
		self.totemPixels = buffer.create(TOTEM_SIZE * TOTEM_SIZE * 4)
		self.totemActivated = buffer.create(TOTEM_SIZE * TOTEM_SIZE)
		local content = Content.fromObject(img)
		for _, part in (self.totemModel :: Model):GetChildren() do
			if part:IsA("MeshPart") then
				part.TextureContent = content
			end
		end
	end

	self.totemPartsData = parts
	self.totemBounds = bounds
	if parts and bounds then
		EnsureTotemUvMapping(self, parts, bounds)
	end
	self.totemUvPixels = uvPixels
	self.totemDraft = draft
	self:ApplyTotemWave(progress01, flashRatio)
	return true, nil
end

function Stage3D.UpdateTotemDraft(self: Controller, draft: DataBridge.TotemDraft, highlightPart: string?): ()
	self.totemDraft = draft
	self.totemHighlightPart = highlightPart
	self:RenderTotem()
end

function Stage3D.ComputeTotemStats(self: Controller): (number, { PartReport }, boolean, string?)
	local draft = self.totemDraft
	if not draft or draft.totalCells <= 0 then
		return 0, {}, false, nil
	end
	local target = math.max(1, math.floor(draft.totalCells * draft.completeThreshold))
	local overall = math.min(1, self.totemCoveredCount / target)
	local reports: { PartReport } = {}
	local allOk = true
	local worstPart: string? = nil
	local worstPct = math.huge
	for _, p in draft.partCells do
		local hits = 0
		for _, cIdx in p.cells do
			if self.totemCoveredBits[cIdx] then
				hits += 1
			end
		end
		local pct = if p.count > 0 then hits / p.count else 1
		local ok = pct >= draft.partMinCoverage
		if not ok then
			allOk = false
			if pct < worstPct then
				worstPct = pct
				worstPart = p.id
			end
		end
		table.insert(reports, { id = p.id, pct = pct, ok = ok })
	end
	local completed = overall >= 1 and allOk
	if overall >= 1 and not allOk then
		overall = 0.99
	end
	return overall, reports, completed, worstPart
end

function Stage3D.PaintTotemAtRay(
	self: Controller,
	rayOrigin: Vector3,
	rayDir: Vector3,
	brushRadius: number
): boolean
	local model = self.totemModel
	local parts = self.totemPartsData
	local draft = self.totemDraft
	local rxBuf, ryBuf, hasPos = self.totemRxBuf, self.totemRyBuf, self.totemHasPos
	local actBuf = self.totemActivated
	local uvPixels = self.totemUvPixels
	if not model or not parts or not draft or not rxBuf or not ryBuf or not hasPos or not actBuf or not uvPixels then
		return false
	end

	local params = RaycastParams.new()
	params.FilterType = Enum.RaycastFilterType.Include
	params.FilterDescendantsInstances = { model }
	local hit = workspace:Raycast(rayOrigin, rayDir * 200, params)
	if not hit or not hit.Instance or not hit.Instance:IsA("BasePart") then
		return false
	end

	local partData = parts[hit.Instance.Name]
	if not partData then
		return false
	end
	local localPos = hit.Instance.CFrame:PointToObjectSpace(hit.Position)
	local rx = localPos.X + partData.restOffset.X
	local ry = localPos.Y + partData.restOffset.Y
	local rSq = brushRadius * brushRadius

	-- 1. 涂抹 96×96 权威校验位图
	local spanX = math.max(draft.maxX - draft.minX, 1e-4)
	local spanY = math.max(draft.maxY - draft.minY, 1e-4)
	local n = draft.gridSize
	if draft.bitsB64 ~= "" and draft.totalCells > 0 then
		local bitsBuf = Base64.Decode(draft.bitsB64, math.ceil((n * n) / 8))
		local gxMin = math.max(0, math.floor(((rx - brushRadius - draft.minX) / spanX) * n))
		local gxMax = math.min(n - 1, math.floor(((rx + brushRadius - draft.minX) / spanX) * n))
		local gyMin = math.max(0, math.floor(((draft.maxY - (ry + brushRadius)) / spanY) * n))
		local gyMax = math.min(n - 1, math.floor(((draft.maxY - (ry - brushRadius)) / spanY) * n))
		for gy = gyMin, gyMax do
			local cy = draft.maxY - ((gy + 0.5) / n) * spanY
			local dy = cy - ry
			local rowBase = gy * n
			for gx = gxMin, gxMax do
				local cx = draft.minX + ((gx + 0.5) / n) * spanX
				local dx = cx - rx
				if dx * dx + dy * dy <= rSq then
					local idx = rowBase + gx
					local b = buffer.readu8(bitsBuf, math.floor(idx / 8))
					if bit32.btest(b, bit32.lshift(1, idx % 8)) and not self.totemCoveredBits[idx] then
						self.totemCoveredBits[idx] = true
						self.totemCoveredCount += 1
					end
				end
			end
		end
	end

	-- 2. 涂抹 512×512 UV 纹理像素
	local changed = false
	local total = TOTEM_SIZE * TOTEM_SIZE
	for idx = 0, total - 1 do
		if buffer.readu8(hasPos, idx) == 1 and buffer.readu8(actBuf, idx) == 0 and buffer.readu8(uvPixels, idx * 4 + 3) > 0 then
			local dx = buffer.readf32(rxBuf, idx * 4) - rx
			local dy = buffer.readf32(ryBuf, idx * 4) - ry
			if dx * dx + dy * dy <= rSq then
				buffer.writeu8(actBuf, idx, 255)
				changed = true
			end
		end
	end

	if changed then
		self:RenderTotem()
	end
	return true
end

function Stage3D.FocusTableCamera(self: Controller): ()
	self:SaveCamera()
	local info = DataBridge.GetPaintTableInfo()
	local cam = workspace.CurrentCamera
	if cam then
		cam.CameraType = Enum.CameraType.Fixed
		cam.FieldOfView = info.cameraFov
		cam.Focus = CFrame.new(info.tablePose.Position)
		cam.CFrame = info.cameraCFrame
	end
end

-- === 墙阵 3D 实景 ===

local function SigilUVToSurfaceUV(u: number, v: number, width: number, height: number): Vector2
	local size = math.min(width, height)
	return Vector2.new(0.5 + (u - 0.5) * size / width, 0.5 + (v - 0.5) * size / height)
end

local function SurfaceUVToSigilUV(u: number, v: number, width: number, height: number): Vector2
	local size = math.min(width, height)
	return Vector2.new(0.5 + (u - 0.5) * width / size, 0.5 + (v - 0.5) * height / size)
end

local function RefreshWallSeedPins(self: Controller): ()
	if self.wallPinsFolder then
		self.wallPinsFolder:Destroy()
		self.wallPinsFolder = nil
	end
	local info = self.wallInfo
	local draft = self.wallDraft
	if not info or not draft or not self.wallShowSeeds then
		return
	end
	local folder = EnsureFolder(self)
	local pins = Instance.new("Folder")
	pins.Name = "WallSeedPins"
	pins.Archivable = false
	pins.Parent = folder
	self.wallPinsFolder = pins

	local surface = info.surface
	local normal = surface.CFrame.LookVector
	for idx, uv in draft.seedsUV do
		local surfUv = SigilUVToSurfaceUV(uv.X, uv.Y, surface.Size.X, surface.Size.Y)
		local localX = (0.5 - surfUv.X) * surface.Size.X
		local localY = (0.5 - surfUv.Y) * surface.Size.Y
		local localZ = -surface.Size.Z * 0.5
		local worldPos = surface.CFrame:PointToWorldSpace(Vector3.new(localX, localY, localZ)) + normal * 0.10

		local pin = Instance.new("Part")
		pin.Name = "SeedPin_" .. tostring(idx)
		pin.Shape = Enum.PartType.Ball
		pin.Size = Vector3.new(0.32, 0.32, 0.32)
		pin.Material = Enum.Material.Neon
		pin.Color = Color3.fromRGB(255, 215, 64)
		pin.Anchored = true
		pin.CanCollide = false
		pin.CanQuery = false
		pin.Archivable = false
		pin.CFrame = CFrame.new(worldPos)
		pin.Parent = pins

		local bb = Instance.new("BillboardGui")
		bb.Size = UDim2.fromOffset(26, 26)
		bb.AlwaysOnTop = true
		bb.Adornee = pin
		bb.Parent = pin
		local lbl = Instance.new("TextLabel")
		lbl.Size = UDim2.fromScale(1, 1)
		lbl.BackgroundTransparency = 1
		lbl.Font = Enum.Font.GothamBold
		lbl.TextSize = 14
		lbl.TextColor3 = Color3.new(1, 1, 1)
		lbl.TextStrokeTransparency = 0
		lbl.Text = tostring(idx)
		lbl.Parent = bb
	end
end

function Stage3D.RenderWall(self: Controller): ()
	local img = self.wallImage
	local pixels = self.wallPixels
	local src = self.wallSrcPixels
	local baked = self.wallBaked
	local draft = self.wallDraft
	if not img or not pixels or not src or not baked or not draft then
		return
	end

	local spreadMap = baked.spreadMap
	local spreadSize = baked.gridSize
	local microMap = baked.microMap
	local microGrid = baked.microGridSize
	local glowR, glowG, glowB = draft.glowColor.R * 255, draft.glowColor.G * 255, draft.glowColor.B * 255
	local coreR, coreG, coreB = draft.coreColor.R * 255, draft.coreColor.G * 255, draft.coreColor.B * 255
	local scorchR, scorchG, scorchB = draft.scorchColor.R * 255, draft.scorchColor.G * 255, draft.scorchColor.B * 255

	local p = if self.wallMode == "Erase"
		then self.wallLitCount / math.max(1, baked.microTotal)
		else math.clamp(self.wallProgress, 0, 1)

	for y = 0, RITUAL_SIZE - 1 do
		local sgy = math.clamp(math.floor((y + 0.5) * spreadSize / RITUAL_SIZE), 0, spreadSize - 1)
		local mgy = math.clamp(math.floor((y + 0.5) * microGrid / RITUAL_SIZE), 0, microGrid - 1)
		local spreadRow = sgy * spreadSize
		local microRow = mgy * microGrid
		local dy = (y + 0.5) / RITUAL_SIZE - 0.5
		local rowOff = y * RITUAL_SIZE
		for x = 0, RITUAL_SIZE - 1 do
			local off = (rowOff + x) * 4
			local sa = buffer.readu8(src, off + 3)
			local dx = (x + 0.5) / RITUAL_SIZE - 0.5
			local radial = math.sqrt(dx * dx + dy * dy) / 0.5

			if sa > 6 then
				local sgx = math.clamp(math.floor((x + 0.5) * spreadSize / RITUAL_SIZE), 0, spreadSize - 1)
				local mgx = math.clamp(math.floor((x + 0.5) * microGrid / RITUAL_SIZE), 0, microGrid - 1)
				local order = buffer.readu8(spreadMap, spreadRow + sgx) / 255
				local mid = buffer.readu16(microMap, (microRow + mgx) * 2)
				local cw = math.clamp((buffer.readu8(src, off + 1) + buffer.readu8(src, off + 2)) / 420, 0, 1)
				local baseA = math.clamp((sa - 105) / 110, 0, 1) * 165
				local baseR, baseG, baseB = 56 + 34 * cw, 58 + 34 * cw, 68 + 38 * cw

				local litAmt = 0
				local frontGlow = 0
				if self.wallMode == "Erase" then
					if mid > 0 and self.wallLitCells[mid] then
						litAmt = 1
					end
				else
					litAmt = if p <= 0.001
						then 0
						elseif p >= 0.999 then 1
						else math.clamp((p * 1.20 - order) / 0.20, 0, 1)
					frontGlow = if p > 0.001 and p < 0.98
						then math.exp(-((order - p) / 0.12) ^ 2) * 0.85
						else 0
				end

				local spine = cw * cw
				local litR = glowR + (coreR - glowR) * (0.65 * spine + 0.1 * cw)
				local litG = glowG + (coreG - glowG) * (0.65 * spine)
				local litB = glowB + (coreB - glowB) * (0.60 * spine)
				litR = litR + (math.max(255, coreR) - litR) * frontGlow
				litG = litG + (coreG - litG) * (frontGlow * (0.50 + 0.50 * cw))
				litB = litB + (coreB - litB) * (frontGlow * (0.45 + 0.55 * cw))

				local r = baseR + (litR - baseR) * litAmt
				local g = baseG + (litG - baseG) * litAmt
				local b = baseB + (litB - baseB) * litAmt
				local a = baseA + (sa - baseA) * litAmt

				if self.wallMode == "Erase" and mid > 0 and (self.wallPurify[mid] or 0) > 0.01 then
					local pf = self.wallPurify[mid] * 0.88
					r = r + (115 - r) * pf
					g = g + (232 - g) * pf
					b = b + (255 - b) * pf
					a = math.max(a, sa * 0.9)
				end

				buffer.writeu8(pixels, off, math.clamp(math.floor(r + 0.5), 0, 255))
				buffer.writeu8(pixels, off + 1, math.clamp(math.floor(g + 0.5), 0, 255))
				buffer.writeu8(pixels, off + 2, math.clamp(math.floor(b + 0.5), 0, 255))
				buffer.writeu8(pixels, off + 3, math.clamp(math.floor(a + 0.5), 0, 255))
			elseif radial <= 0.96 then
				local edgeT = math.clamp((0.96 - radial) / (0.96 - 0.68), 0, 1)
				local feather = edgeT * edgeT * (3 - 2 * edgeT)
				buffer.writeu8(pixels, off, math.clamp(math.floor(scorchR + 10 * p + 0.5), 0, 255))
				buffer.writeu8(pixels, off + 1, math.clamp(math.floor(scorchG + 0.5), 0, 255))
				buffer.writeu8(pixels, off + 2, math.clamp(math.floor(scorchB + 0.5), 0, 255))
				buffer.writeu8(pixels, off + 3, math.clamp(math.floor(feather * 0.72 * (0.86 + 0.14 * p) * 255 + 0.5), 0, 255))
			else
				buffer.writeu32(pixels, off, 0)
			end
		end
	end
	pcall(function()
		img:WritePixelsBuffer(Vector2.zero, Vector2.new(RITUAL_SIZE, RITUAL_SIZE), pixels)
	end)

	if self.wallLight then
		self.wallLight.Color = draft.glowColor
		self.wallLight.Brightness = 0.6 + p * 1.8
		self.wallLight.Range = 8 + p * 7
	end
end

function Stage3D.ShowWallRitual(
	self: Controller,
	wallInfo: DataBridge.RitualWallInfo?,
	srcPreviewPixels: buffer,
	baked: RitualBaker.BakedSigilResult,
	draft: DataBridge.RitualDraft,
	progress01: number,
	showSeeds: boolean
): (boolean, string?)
	ClearTotemPreview(self)
	if not wallInfo then
		return false, "场景中未找到 NeonContractDistrict.HorrorMarkers.Events.RitualWalls 墙面"
	end

	local folder = EnsureFolder(self)
	local needRebuild = self.wallInfo == nil or self.wallInfo.surface ~= wallInfo.surface or self.wallGui == nil
	self.wallInfo = wallInfo

	if needRebuild then
		ClearWallPreview(self)
		local surface = wallInfo.surface
		HideMarkerLocal(self, wallInfo.cameraMarker)

		local uiRoot = ReplicatedStorage:FindFirstChild("UI")
		local tpl = if uiRoot then uiRoot:FindFirstChild("WallRitualSurfaceGui") else nil
		local sg: SurfaceGui
		if tpl and tpl:IsA("SurfaceGui") then
			sg = tpl:Clone()
		else
			sg = Instance.new("SurfaceGui")
			sg.Face = Enum.NormalId.Front
			sg.SizingMode = Enum.SurfaceGuiSizingMode.PixelsPerStud
			sg.PixelsPerStud = 64
			sg.LightInfluence = 0
			sg.Brightness = 1.65
		end
		sg.Name = "PreviewWallRitualGui"
		sg.Archivable = false
		sg.Adornee = surface
		sg.Parent = folder
		self.wallGui = sg

		local rootFrame = sg:FindFirstChild("RootFrame")
		local glowLayer = if rootFrame then rootFrame:FindFirstChild("GlowCellsLayer") else nil
		if glowLayer and glowLayer:IsA("GuiObject") then
			glowLayer.Visible = false
		end
		local backdrop = if rootFrame then rootFrame:FindFirstChild("BackdropLayer") else nil
		if backdrop and backdrop:IsA("GuiObject") then
			backdrop.Visible = false
		end
		local pctLbl = if rootFrame then rootFrame:FindFirstChild("PercentText") else nil
		if pctLbl and pctLbl:IsA("TextLabel") then
			pctLbl.Visible = false
		end

		local sigilImg = if rootFrame then rootFrame:FindFirstChild("SigilImage") else nil
		local imgLbl: ImageLabel
		if sigilImg and sigilImg:IsA("ImageLabel") then
			imgLbl = sigilImg
		else
			imgLbl = Instance.new("ImageLabel")
			imgLbl.Size = UDim2.fromScale(1, 1)
			imgLbl.BackgroundTransparency = 1
			imgLbl.ScaleType = Enum.ScaleType.Fit
			imgLbl.Parent = sg
		end

		local lightPart = Instance.new("Part")
		lightPart.Name = "PreviewWallLight"
		lightPart.Size = Vector3.new(0.2, 0.2, 0.2)
		lightPart.Transparency = 1
		lightPart.Anchored = true
		lightPart.CanCollide = false
		lightPart.CanQuery = false
		lightPart.Archivable = false
		lightPart.CFrame = surface.CFrame * CFrame.new(0, 0, -0.5)
		lightPart.Parent = folder
		local light = Instance.new("PointLight")
		light.Color = draft.glowColor
		light.Brightness = 1.4
		light.Range = 12
		light.Parent = lightPart
		self.wallLightPart = lightPart
		self.wallLight = light

		local ok, img = pcall(function(): EditableImage
			return AssetService:CreateEditableImage({ Size = Vector2.new(RITUAL_SIZE, RITUAL_SIZE) })
		end)
		if not ok or not img then
			return false, "EditableImage 创建失败"
		end
		self.wallImage = img
		self.wallPixels = buffer.create(RITUAL_SIZE * RITUAL_SIZE * 4)
		imgLbl.ImageContent = Content.fromObject(img)
		imgLbl.Visible = true
	end

	self.wallSrcPixels = srcPreviewPixels
	self.wallBaked = baked
	self.wallDraft = draft
	self.wallProgress = progress01
	self.wallShowSeeds = showSeeds
	self:RenderWall()
	RefreshWallSeedPins(self)
	return true, nil
end

function Stage3D.ResetWallErase(self: Controller, ratio: number): (number, boolean, boolean)
	local baked = self.wallBaked
	local draft = self.wallDraft
	if not baked or not draft then
		return 0, false, false
	end
	table.clear(self.wallLitCells)
	table.clear(self.wallPurify)
	local target = math.clamp(math.round(baked.microTotal * ratio), 1, math.max(1, baked.microTotal))
	for i = 1, target do
		self.wallLitCells[i] = true
	end
	self.wallLitCount = target
	self.wallCleared = false
	self:RenderWall()
	local pct = self.wallLitCount / math.max(1, baked.microTotal)
	return pct, false, pct <= 0.05
end

function Stage3D.SetWallMode(self: Controller, mode: "Preview" | "Erase", showSeeds: boolean): ()
	self.wallMode = mode
	self.wallShowSeeds = showSeeds
	if mode == "Erase" and self.wallLitCount == 0 and not self.wallCleared then
		self:ResetWallErase(0.6)
	else
		self:RenderWall()
	end
	RefreshWallSeedPins(self)
end

function Stage3D.RaycastWallSigilUV(self: Controller, rayOrigin: Vector3, rayDir: Vector3): Vector2?
	local info = self.wallInfo
	if not info then
		return nil
	end
	local surface = info.surface
	local params = RaycastParams.new()
	params.FilterType = Enum.RaycastFilterType.Include
	params.FilterDescendantsInstances = { surface }
	local hit = workspace:Raycast(rayOrigin, rayDir * 200, params)
	if not hit then
		return nil
	end
	local localHit = surface.CFrame:PointToObjectSpace(hit.Position)
	local surfU = 0.5 - localHit.X / surface.Size.X
	local surfV = 0.5 - localHit.Y / surface.Size.Y
	local pt = SurfaceUVToSigilUV(surfU, surfV, surface.Size.X, surface.Size.Y)
	if pt.X < 0 or pt.X > 1 or pt.Y < 0 or pt.Y > 1 then
		return nil
	end
	return pt
end

function Stage3D.EraseWallAtRay(self: Controller, rayOrigin: Vector3, rayDir: Vector3): (boolean, number, boolean, boolean)
	local pt = self:RaycastWallSigilUV(rayOrigin, rayDir)
	local baked = self.wallBaked
	local draft = self.wallDraft
	if not pt or not baked or not draft then
		return false, 0, self.wallCleared, false
	end
	local microGrid = baked.microGridSize
	local microMap = baked.microMap
	local radius = draft.brushRadiusUV
	local rSq = radius * radius
	local pad = radius + 0.5 / microGrid
	local x0 = math.clamp(math.floor((pt.X - pad) * microGrid), 0, microGrid - 1)
	local x1 = math.clamp(math.ceil((pt.X + pad) * microGrid) - 1, 0, microGrid - 1)
	local y0 = math.clamp(math.floor((pt.Y - pad) * microGrid), 0, microGrid - 1)
	local y1 = math.clamp(math.ceil((pt.Y + pad) * microGrid) - 1, 0, microGrid - 1)

	local erased = 0
	for gy = y0, y1 do
		local top = gy / microGrid
		local bot = (gy + 1) / microGrid
		local dy = if pt.Y < top then top - pt.Y elseif pt.Y > bot then pt.Y - bot else 0
		local row = gy * microGrid
		for gx = x0, x1 do
			local left = gx / microGrid
			local right = (gx + 1) / microGrid
			local dx = if pt.X < left then left - pt.X elseif pt.X > right then pt.X - right else 0
			if dx * dx + dy * dy <= rSq then
				local mid = buffer.readu16(microMap, (row + gx) * 2)
				if mid > 0 and self.wallLitCells[mid] then
					self.wallLitCells[mid] = nil
					self.wallPurify[mid] = 1
					self.wallLitCount = math.max(0, self.wallLitCount - 1)
					erased += 1
				end
			end
		end
	end

	local pct = self.wallLitCount / math.max(1, baked.microTotal)
	if self.wallLitCount == 0 or (erased > 0 and pct <= draft.clearToleranceRatio) then
		table.clear(self.wallLitCells)
		self.wallLitCount = 0
		self.wallCleared = true
		pct = 0
	end
	if erased > 0 then
		self:RenderWall()
	end
	return erased > 0, pct, self.wallCleared, not self.wallCleared and self.wallLitCount > 0 and pct <= 0.05
end

function Stage3D.FocusWallCamera(self: Controller, wallInfo: DataBridge.RitualWallInfo?): ()
	if not wallInfo then
		return
	end
	self:SaveCamera()
	local surface = wallInfo.surface
	local cam = workspace.CurrentCamera
	if cam then
		cam.CameraType = Enum.CameraType.Fixed
		cam.FieldOfView = 54
		cam.Focus = CFrame.new(surface.Position)
		if wallInfo.cameraMarker then
			cam.CFrame = wallInfo.cameraMarker.CFrame
		else
			local pos = surface.Position
			cam.CFrame = CFrame.lookAt(pos + surface.CFrame.LookVector * 8.5, pos)
		end
	end
end

return Stage3D
