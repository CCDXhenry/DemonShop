-- 纯 Luau 白膜图腾烘焙器：计算正面投影包围盒、96×96 权威校验位图、部位格表与实时 UV 预览缓冲
--!strict
local Base64 = require(script.Parent.Base64)

local TotemBaker = {}

export type PartSource = {
	size: Vector3,
	restOffset: Vector3,
	vertices: { Vector3 },
	uvs: { Vector2 },
	triangles: { { number } },
}

export type FrontTri = {
	part: string,
	ax: number,
	ay: number,
	bx: number,
	by: number,
	cx: number,
	cy: number,
	nz: number,
	uva: Vector2,
	uvb: Vector2,
	uvc: Vector2,
}

export type ProjectionBounds = {
	minX: number,
	maxX: number,
	minY: number,
	maxY: number,
	chestX: number,
	chestY: number,
	maxRadius: number,
	frontTris: { FrontTri },
}

export type PartCellsEntry = {
	id: string,
	count: number,
	cells: { number },
}

export type BakeResult = {
	gridSize: number,
	minX: number,
	maxX: number,
	minY: number,
	maxY: number,
	chestX: number,
	chestY: number,
	maxRadius: number,
	totalCells: number,
	bitsBuffer: buffer,
	bitsB64: string,
	partCells: { PartCellsEntry },
	previewUvSize: number,
	previewUvPixels: buffer,
}

local GRID_SIZE = 96
local CORE_ALPHA_THRESHOLD = 32
local FRONT_NORMAL_MIN_Z_BAKE = 0.10
local FRONT_NORMAL_MIN_Z_GRID = 0.24
local FRONT_NORMAL_MIN_Z_UV = 0.08
local CHEST_X = 0
local CHEST_Y = 0.05
local EXCLUDED_PARTS: { [string]: boolean } = {
	LeftHand = true,
	RightHand = true,
	LeftFoot = true,
	RightFoot = true,
}

function TotemBaker.ComputeBounds(parts: { [string]: PartSource }): ProjectionBounds
	local minX, maxX = math.huge, -math.huge
	local minY, maxY = math.huge, -math.huge
	local frontTris: { FrontTri } = {}

	for partName, part in parts do
		local size = part.size
		local rest = part.restOffset
		local verts = part.vertices
		local uvs = part.uvs
		for _, tri in part.triangles do
			local i0, i1, i2 = tri[1], tri[2], tri[3]
			local v0, v1, v2 = verts[i0], verts[i1], verts[i2]
			local ax = v0.X * size.X + rest.X
			local ay = v0.Y * size.Y + rest.Y
			local az = v0.Z * size.Z + rest.Z
			local bx = v1.X * size.X + rest.X
			local by = v1.Y * size.Y + rest.Y
			local bz = v1.Z * size.Z + rest.Z
			local cx = v2.X * size.X + rest.X
			local cy = v2.Y * size.Y + rest.Y
			local cz = v2.Z * size.Z + rest.Z

			local abx, aby, abz = bx - ax, by - ay, bz - az
			local acx, acy, acz = cx - ax, cy - ay, cz - az
			local nx = aby * acz - abz * acy
			local ny = abz * acx - abx * acz
			local nz = abx * acy - aby * acx
			local nLen = math.sqrt(nx * nx + ny * ny + nz * nz)
			if nLen <= 1e-9 then
				continue
			end
			local normalZ = nz / nLen
			if normalZ < FRONT_NORMAL_MIN_Z_BAKE then
				continue
			end
			minX = math.min(minX, ax, bx, cx)
			maxX = math.max(maxX, ax, bx, cx)
			minY = math.min(minY, ay, by, cy)
			maxY = math.max(maxY, ay, by, cy)
			table.insert(frontTris, {
				part = partName,
				ax = ax,
				ay = ay,
				bx = bx,
				by = by,
				cx = cx,
				cy = cy,
				nz = normalZ,
				uva = uvs[i0],
				uvb = uvs[i1],
				uvc = uvs[i2],
			})
		end
	end

	local cx = (minX + maxX) * 0.5
	local cy = (minY + maxY) * 0.5
	local span = math.max(maxX - minX, maxY - minY) * 1.06
	local half = span * 0.5
	local projMinX, projMaxX = cx - half, cx + half
	local projMinY, projMaxY = cy - half, cy + half

	local maxRadius = 0
	for _, t in frontTris do
		local dx1, dy1 = t.ax - CHEST_X, t.ay - CHEST_Y
		local dx2, dy2 = t.bx - CHEST_X, t.by - CHEST_Y
		local dx3, dy3 = t.cx - CHEST_X, t.cy - CHEST_Y
		local d1 = math.sqrt(dx1 * dx1 + dy1 * dy1)
		local d2 = math.sqrt(dx2 * dx2 + dy2 * dy2)
		local d3 = math.sqrt(dx3 * dx3 + dy3 * dy3)
		maxRadius = math.max(maxRadius, d1, d2, d3)
	end

	return {
		minX = projMinX,
		maxX = projMaxX,
		minY = projMinY,
		maxY = projMaxY,
		chestX = CHEST_X,
		chestY = CHEST_Y,
		maxRadius = maxRadius,
		frontTris = frontTris,
	}
end

local function SampleRGBA(raw: buffer, rawW: number, rawH: number, u: number, v: number): (number, number, number, number)
	local fx = math.clamp(u, 0, 1) * (rawW - 1)
	local fy = math.clamp(v, 0, 1) * (rawH - 1)
	local x0 = math.floor(fx)
	local y0 = math.floor(fy)
	local x1 = math.min(rawW - 1, x0 + 1)
	local y1 = math.min(rawH - 1, y0 + 1)
	local tx = fx - x0
	local ty = fy - y0

	local w00 = (1 - tx) * (1 - ty)
	local w10 = tx * (1 - ty)
	local w01 = (1 - tx) * ty
	local w11 = tx * ty

	local o00 = (y0 * rawW + x0) * 4
	local o10 = (y0 * rawW + x1) * 4
	local o01 = (y1 * rawW + x0) * 4
	local o11 = (y1 * rawW + x1) * 4

	local a00 = buffer.readu8(raw, o00 + 3)
	local a10 = buffer.readu8(raw, o10 + 3)
	local a01 = buffer.readu8(raw, o01 + 3)
	local a11 = buffer.readu8(raw, o11 + 3)
	local alpha = a00 * w00 + a10 * w10 + a01 * w01 + a11 * w11
	if alpha <= 0.5 then
		return 0, 0, 0, 0
	end
	local wt00, wt10, wt01, wt11 = a00 * w00, a10 * w10, a01 * w01, a11 * w11
	local wSum = wt00 + wt10 + wt01 + wt11
	if wSum <= 1e-4 then
		return 0, 0, 0, 0
	end
	local r = (buffer.readu8(raw, o00) * wt00 + buffer.readu8(raw, o10) * wt10 + buffer.readu8(raw, o01) * wt01 + buffer.readu8(raw, o11) * wt11) / wSum
	local g = (buffer.readu8(raw, o00 + 1) * wt00 + buffer.readu8(raw, o10 + 1) * wt10 + buffer.readu8(raw, o01 + 1) * wt01 + buffer.readu8(raw, o11 + 1) * wt11) / wSum
	local b = (buffer.readu8(raw, o00 + 2) * wt00 + buffer.readu8(raw, o10 + 2) * wt10 + buffer.readu8(raw, o01 + 2) * wt01 + buffer.readu8(raw, o11 + 2) * wt11) / wSum
	return math.clamp(math.floor(r + 0.5), 0, 255),
		math.clamp(math.floor(g + 0.5), 0, 255),
		math.clamp(math.floor(b + 0.5), 0, 255),
		math.clamp(math.floor(alpha + 0.5), 0, 255)
end

-- 生成 2D 试画画布底图的人体正面剪影（RGBA buffer）
function TotemBaker.BuildSilhouetteBuffer(bounds: ProjectionBounds, size: number): buffer
	local buf = buffer.create(size * size * 4)
	local spanX = math.max(bounds.maxX - bounds.minX, 1e-4)
	local spanY = math.max(bounds.maxY - bounds.minY, 1e-4)
	local partGrid = buffer.create(size * size)
	local partIds: { [string]: number } = {}
	local nextId = 0

	for _, tri in bounds.frontTris do
		if tri.nz < FRONT_NORMAL_MIN_Z_GRID then
			continue
		end
		local pid = partIds[tri.part]
		if not pid then
			nextId += 1
			pid = nextId
			partIds[tri.part] = pid
		end
		local ax = ((tri.ax - bounds.minX) / spanX) * size
		local ay = ((bounds.maxY - tri.ay) / spanY) * size
		local bx = ((tri.bx - bounds.minX) / spanX) * size
		local by = ((bounds.maxY - tri.by) / spanY) * size
		local cx = ((tri.cx - bounds.minX) / spanX) * size
		local cy = ((bounds.maxY - tri.cy) / spanY) * size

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
			local row = py * size
			for px = x0, x1 do
				local dx = px + 0.5 - ax
				local u = (dx * acy - dy * acx) / det
				local v = (abx * dy - aby * dx) / det
				if u >= -1e-4 and v >= -1e-4 and u + v <= 1.0002 then
					buffer.writeu8(partGrid, row + px, pid)
				end
			end
		end
	end

	for y = 0, size - 1 do
		local row = y * size
		for x = 0, size - 1 do
			local pid = buffer.readu8(partGrid, row + x)
			local off = (row + x) * 4
			if pid > 0 then
				local isEdge = (x == 0 or buffer.readu8(partGrid, row + x - 1) ~= pid)
					or (x == size - 1 or buffer.readu8(partGrid, row + x + 1) ~= pid)
					or (y == 0 or buffer.readu8(partGrid, (y - 1) * size + x) ~= pid)
					or (y == size - 1 or buffer.readu8(partGrid, (y + 1) * size + x) ~= pid)
				if isEdge then
					buffer.writeu8(buf, off, 85)
					buffer.writeu8(buf, off + 1, 95)
					buffer.writeu8(buf, off + 2, 120)
					buffer.writeu8(buf, off + 3, 255)
				else
					buffer.writeu8(buf, off, 46)
					buffer.writeu8(buf, off + 1, 50)
					buffer.writeu8(buf, off + 2, 62)
					buffer.writeu8(buf, off + 3, 255)
				end
			else
				buffer.writeu8(buf, off, 24)
				buffer.writeu8(buf, off + 1, 26)
				buffer.writeu8(buf, off + 2, 32)
				buffer.writeu8(buf, off + 3, 255)
			end
		end
	end
	return buf
end

function TotemBaker.Bake(
	rawPixels: buffer,
	rawW: number,
	rawH: number,
	sourceType: "FrontProjection" | "UVMask",
	parts: { [string]: PartSource },
	bounds: ProjectionBounds,
	previewUvSize: number?
): BakeResult
	local uvSize = previewUvSize or 512
	local spanX = math.max(bounds.maxX - bounds.minX, 1e-4)
	local spanY = math.max(bounds.maxY - bounds.minY, 1e-4)

	-- 1. 光栅化 96×96 正面身体部位归属格（剔除手脚）
	local gridPartNames: { string } = {}
	local gridPartIdByName: { [string]: number } = {}
	local gridPartBuf = buffer.create(GRID_SIZE * GRID_SIZE)
	for _, tri in bounds.frontTris do
		if tri.nz < FRONT_NORMAL_MIN_Z_GRID or EXCLUDED_PARTS[tri.part] then
			continue
		end
		local pid = gridPartIdByName[tri.part]
		if not pid then
			table.insert(gridPartNames, tri.part)
			pid = #gridPartNames
			gridPartIdByName[tri.part] = pid
		end
		local ax = ((tri.ax - bounds.minX) / spanX) * GRID_SIZE
		local ay = ((bounds.maxY - tri.ay) / spanY) * GRID_SIZE
		local bx = ((tri.bx - bounds.minX) / spanX) * GRID_SIZE
		local by = ((bounds.maxY - tri.by) / spanY) * GRID_SIZE
		local cx = ((tri.cx - bounds.minX) / spanX) * GRID_SIZE
		local cy = ((bounds.maxY - tri.cy) / spanY) * GRID_SIZE
		local abx, aby = bx - ax, by - ay
		local acx, acy = cx - ax, cy - ay
		local det = abx * acy - aby * acx
		if math.abs(det) < 1e-8 then
			continue
		end
		local x0 = math.max(0, math.floor(math.min(ax, bx, cx)))
		local x1 = math.min(GRID_SIZE - 1, math.ceil(math.max(ax, bx, cx)))
		local y0 = math.max(0, math.floor(math.min(ay, by, cy)))
		local y1 = math.min(GRID_SIZE - 1, math.ceil(math.max(ay, by, cy)))
		for gy = y0, y1 do
			local dy = gy + 0.5 - ay
			local row = gy * GRID_SIZE
			for gx = x0, x1 do
				local dx = gx + 0.5 - ax
				local u = (dx * acy - dy * acx) / det
				local v = (abx * dy - aby * dx) / det
				if u >= -1e-4 and v >= -1e-4 and u + v <= 1.0002 then
					buffer.writeu8(gridPartBuf, row + gx, pid)
				end
			end
		end
	end

	-- 2. 生成 UV 预览图并统计 96×96 校验位图
	local totalUv = uvSize * uvSize
	local uvPixels = buffer.create(totalUv * 4)
	local hasPos = buffer.create(totalUv)
	local rxBuf = buffer.create(totalUv * 4)
	local ryBuf = buffer.create(totalUv * 4)

	for partName, part in parts do
		if EXCLUDED_PARTS[partName] then
			continue
		end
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
			if nLen <= 1e-8 or nz / nLen < FRONT_NORMAL_MIN_Z_UV then
				continue
			end
			local uva, uvb, uvc = uvs[tri[1]], uvs[tri[2]], uvs[tri[3]]
			local ax, ay = uva.X * uvSize, (1 - uva.Y) * uvSize
			local bx, by = uvb.X * uvSize, (1 - uvb.Y) * uvSize
			local cx, cy = uvc.X * uvSize, (1 - uvc.Y) * uvSize
			local abx, aby = bx - ax, by - ay
			local acx, acy = cx - ax, cy - ay
			local det = abx * acy - aby * acx
			if math.abs(det) < 1e-8 then
				continue
			end
			local x0 = math.max(0, math.floor(math.min(ax, bx, cx)))
			local x1 = math.min(uvSize - 1, math.ceil(math.max(ax, bx, cx)))
			local y0 = math.max(0, math.floor(math.min(ay, by, cy)))
			local y1 = math.min(uvSize - 1, math.ceil(math.max(ay, by, cy)))
			for py = y0, y1 do
				local dy = py + 0.5 - ay
				local rowBase = py * uvSize
				for px = x0, x1 do
					local dx = px + 0.5 - ax
					local u = (dx * acy - dy * acx) / det
					local v = (abx * dy - aby * dx) / det
					if u >= -0.005 and v >= -0.005 and u + v <= 1.005 then
						local cu = math.clamp(u, 0, 1)
						local cv = math.clamp(v, 0, 1 - cu)
						local cw = 1 - cu - cv
						local idx = rowBase + px
						buffer.writeu8(hasPos, idx, 1)
						buffer.writef32(rxBuf, idx * 4, cw * pax + cu * pbx + cv * pcx)
						buffer.writef32(ryBuf, idx * 4, cw * pay + cu * pby + cv * pcy)
					end
				end
			end
		end
	end

	local validGrid = buffer.create(GRID_SIZE * GRID_SIZE)
	if sourceType == "FrontProjection" then
		-- UV 预览图从正面图投射并做 2px 外扩
		for idx = 0, totalUv - 1 do
			if buffer.readu8(hasPos, idx) == 1 then
				local rx = buffer.readf32(rxBuf, idx * 4)
				local ry = buffer.readf32(ryBuf, idx * 4)
				local fu = (rx - bounds.minX) / spanX
				local fv = (bounds.maxY - ry) / spanY
				if fu >= 0 and fu <= 1 and fv >= 0 and fv <= 1 then
					local r, g, b, a = SampleRGBA(rawPixels, rawW, rawH, fu, fv)
					if a > 0 then
						local off = idx * 4
						buffer.writeu8(uvPixels, off, r)
						buffer.writeu8(uvPixels, off + 1, g)
						buffer.writeu8(uvPixels, off + 2, b)
						buffer.writeu8(uvPixels, off + 3, a)
					end
				end
			end
		end
		for _ = 1, 2 do
			local toWriteIdx: { number } = {}
			local toWriteColor: { number } = {}
			for idx = 0, totalUv - 1 do
				if buffer.readu8(hasPos, idx) == 0 then
					local y = math.floor(idx / uvSize)
					local x = idx - y * uvSize
					local src: number? = nil
					if x > 0 and buffer.readu8(hasPos, idx - 1) == 1 and buffer.readu8(uvPixels, (idx - 1) * 4 + 3) > 0 then
						src = idx - 1
					elseif x < uvSize - 1 and buffer.readu8(hasPos, idx + 1) == 1 and buffer.readu8(uvPixels, (idx + 1) * 4 + 3) > 0 then
						src = idx + 1
					elseif y > 0 and buffer.readu8(hasPos, idx - uvSize) == 1 and buffer.readu8(uvPixels, (idx - uvSize) * 4 + 3) > 0 then
						src = idx - uvSize
					elseif y < uvSize - 1 and buffer.readu8(hasPos, idx + uvSize) == 1 and buffer.readu8(uvPixels, (idx + uvSize) * 4 + 3) > 0 then
						src = idx + uvSize
					end
					if src then
						table.insert(toWriteIdx, idx)
						table.insert(toWriteColor, buffer.readu32(uvPixels, src * 4))
					end
				end
			end
			for i = 1, #toWriteIdx do
				local idx = toWriteIdx[i]
				buffer.writeu8(hasPos, idx, 1)
				buffer.writeu32(uvPixels, idx * 4, toWriteColor[i])
			end
			if #toWriteIdx == 0 then
				break
			end
		end
		-- 96×96 校验位图直接采样正面图 + 身体部位归属门控
		for gy = 0, GRID_SIZE - 1 do
			local fv = (gy + 0.5) / GRID_SIZE
			local row = gy * GRID_SIZE
			for gx = 0, GRID_SIZE - 1 do
				local pid = buffer.readu8(gridPartBuf, row + gx)
				if pid > 0 then
					local fu = (gx + 0.5) / GRID_SIZE
					local _, _, _, a = SampleRGBA(rawPixels, rawW, rawH, fu, fv)
					if a >= CORE_ALPHA_THRESHOLD then
						buffer.writeu8(validGrid, row + gx, 1)
					end
				end
			end
		end
	else
		-- UVMask 模式：直接缩放源 UV 图，并从有效 UV 像素投影到 96×96 校验格
		for py = 0, uvSize - 1 do
			local fv = (py + 0.5) / uvSize
			local row = py * uvSize
			for px = 0, uvSize - 1 do
				local fu = (px + 0.5) / uvSize
				local r, g, b, a = SampleRGBA(rawPixels, rawW, rawH, fu, fv)
				local off = (row + px) * 4
				buffer.writeu8(uvPixels, off, r)
				buffer.writeu8(uvPixels, off + 1, g)
				buffer.writeu8(uvPixels, off + 2, b)
				buffer.writeu8(uvPixels, off + 3, a)
				if a >= CORE_ALPHA_THRESHOLD and buffer.readu8(hasPos, row + px) == 1 then
					local rx = buffer.readf32(rxBuf, off)
					local ry = buffer.readf32(ryBuf, off)
					local gx = math.clamp(math.floor(((rx - bounds.minX) / spanX) * GRID_SIZE), 0, GRID_SIZE - 1)
					local gy = math.clamp(math.floor(((bounds.maxY - ry) / spanY) * GRID_SIZE), 0, GRID_SIZE - 1)
					local gIdx = gy * GRID_SIZE + gx
					if buffer.readu8(gridPartBuf, gIdx) > 0 then
						buffer.writeu8(validGrid, gIdx, 1)
					end
				end
			end
		end
	end

	-- 3. 打包 bits 与各部位 cells（索引规则与 MaskData 一致：0-based cellKey）
	local bitBytes = math.ceil((GRID_SIZE * GRID_SIZE) / 8)
	local bitsBuffer = buffer.create(bitBytes)
	local totalCells = 0
	local partBuckets: { [string]: { number } } = {}

	for gy = 0, GRID_SIZE - 1 do
		local row = gy * GRID_SIZE
		for gx = 0, GRID_SIZE - 1 do
			local idx = row + gx
			if buffer.readu8(validGrid, idx) == 1 then
				totalCells += 1
				local byteIdx = math.floor(idx / 8)
				local bitMask = bit32.lshift(1, idx % 8)
				buffer.writeu8(bitsBuffer, byteIdx, bit32.bor(buffer.readu8(bitsBuffer, byteIdx), bitMask))
				local pid = buffer.readu8(gridPartBuf, idx)
				if pid > 0 then
					local pName = gridPartNames[pid]
					local bucket = partBuckets[pName]
					if not bucket then
						bucket = {}
						partBuckets[pName] = bucket
					end
					table.insert(bucket, idx)
				end
			end
		end
	end

	local partNamesSorted: { string } = {}
	for pName in partBuckets do
		table.insert(partNamesSorted, pName)
	end
	table.sort(partNamesSorted)

	local partCells: { PartCellsEntry } = {}
	for _, pName in partNamesSorted do
		local list = partBuckets[pName]
		table.insert(partCells, {
			id = pName,
			count = #list,
			cells = list,
		})
	end

	return {
		gridSize = GRID_SIZE,
		minX = bounds.minX,
		maxX = bounds.maxX,
		minY = bounds.minY,
		maxY = bounds.maxY,
		chestX = bounds.chestX,
		chestY = bounds.chestY,
		maxRadius = bounds.maxRadius,
		totalCells = totalCells,
		bitsBuffer = bitsBuffer,
		bitsB64 = Base64.Encode(bitsBuffer),
		partCells = partCells,
		previewUvSize = uvSize,
		previewUvPixels = uvPixels,
	}
end

return TotemBaker
