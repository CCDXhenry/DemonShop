-- 纯 Luau 墙阵法阵烘焙器：透明 PNG 墨迹探测、自动/手动裂隙源头、多源 BFS 96×96 拓扑与 64×64 微格拓扑生成
--!strict
local Base64 = require(script.Parent.Base64)

local RitualBaker = {}

export type SigilCell = {
	id: number,
	u: number,
	v: number,
	neighbors: { number },
}

export type BakedSigilResult = {
	gridSize: number,
	totalCells: number,
	seedCellIds: { number },
	cellMap: buffer,
	spreadMap: buffer,
	cellMapB64: string,
	spreadMapB64: string,
	cells: { SigilCell },
	microGridSize: number,
	microTotal: number,
	microSeedIds: { number },
	microMap: buffer,
	microCoords: buffer,
	microMapB64: string,
	microCoordsB64: string,
	seedsUV: { Vector2 },
	previewSize: number,
	previewPixels: buffer,
}

local GRID_SIZE = 96
local MICRO_GRID_SIZE = 64
local ALPHA_THRESHOLD = 42
local MAX_MACRO_CELLS = 96
local DEFAULT_SEED_COUNT = 4

local DIR_8: { { number } } = {
	{ -1, 0 }, { 1, 0 }, { 0, -1 }, { 0, 1 },
	{ -1, -1 }, { 1, -1 }, { -1, 1 }, { 1, 1 },
}

local function DownsampleRgba(raw: buffer, srcW: number, srcH: number, dstSize: number): buffer
	local out = buffer.create(dstSize * dstSize * 4)
	for dy = 0, dstSize - 1 do
		local sy0 = math.floor(dy * srcH / dstSize)
		local sy1 = math.max(sy0 + 1, math.floor((dy + 1) * srcH / dstSize))
		for dx = 0, dstSize - 1 do
			local sx0 = math.floor(dx * srcW / dstSize)
			local sx1 = math.max(sx0 + 1, math.floor((dx + 1) * srcW / dstSize))
			local sumR, sumG, sumB, sumA, wSum, count = 0, 0, 0, 0, 0, 0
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
						wSum += a
					end
					count += 1
				end
			end
			local outOff = (dy * dstSize + dx) * 4
			local avgA = math.clamp(math.floor(sumA / math.max(1, count) + 0.5), 0, 255)
			if avgA > 0 and wSum > 0 then
				buffer.writeu8(out, outOff, math.clamp(math.floor(sumR / wSum + 0.5), 0, 255))
				buffer.writeu8(out, outOff + 1, math.clamp(math.floor(sumG / wSum + 0.5), 0, 255))
				buffer.writeu8(out, outOff + 2, math.clamp(math.floor(sumB / wSum + 0.5), 0, 255))
			end
			buffer.writeu8(out, outOff + 3, avgA)
		end
	end
	return out
end

local function ExtractInkPoints(rgba: buffer, gridSize: number): ({ { x: number, y: number } }, buffer)
	local mask = buffer.create(gridSize * gridSize)
	local pts: { { x: number, y: number } } = {}
	for y = 0, gridSize - 1 do
		local row = y * gridSize
		for x = 0, gridSize - 1 do
			local a = buffer.readu8(rgba, (row + x) * 4 + 3)
			if a >= ALPHA_THRESHOLD then
				buffer.writeu8(mask, row + x, 1)
				table.insert(pts, { x = x, y = y })
			end
		end
	end
	return pts, mask
end

-- 最远点采样自动探测裂隙源头（外围优先），返回 UV 坐标数组
function RitualBaker.AutoDetectSeeds(rawPixels: buffer, rawW: number, rawH: number, desiredCount: number?): { Vector2 }
	local count = math.clamp(desiredCount or DEFAULT_SEED_COUNT, 1, 8)
	local rgba = DownsampleRgba(rawPixels, rawW, rawH, MICRO_GRID_SIZE)
	local pts = ExtractInkPoints(rgba, MICRO_GRID_SIZE)
	if #pts == 0 then
		return {
			Vector2.new(0.5, 0.1),
			Vector2.new(0.86, 0.7),
			Vector2.new(0.14, 0.7),
			Vector2.new(0.5, 0.9),
		}
	end

	-- 第一个点取离图像中心最远的墨迹点
	local first = pts[1]
	local bestDist = -1
	local center = (MICRO_GRID_SIZE - 1) * 0.5
	for _, p in pts do
		local d = (p.x - center) * (p.x - center) + (p.y - center) * (p.y - center)
		if d > bestDist then
			bestDist = d
			first = p
		end
	end

	local chosen: { { x: number, y: number } } = { first }
	while #chosen < count and #chosen < #pts do
		local nextPt = pts[1]
		local maxMinDist = -1
		for _, p in pts do
			local minD = math.huge
			for _, s in chosen do
				local d = (p.x - s.x) * (p.x - s.x) + (p.y - s.y) * (p.y - s.y)
				if d < minD then
					minD = d
				end
			end
			if minD > maxMinDist then
				maxMinDist = minD
				nextPt = p
			end
		end
		if maxMinDist <= 0 then
			break
		end
		table.insert(chosen, nextPt)
	end

	local out: { Vector2 } = {}
	for _, p in chosen do
		table.insert(out, Vector2.new((p.x + 0.5) / MICRO_GRID_SIZE, (p.y + 0.5) / MICRO_GRID_SIZE))
	end
	return out
end

local function SnapSeedsToMask(seedsUV: { Vector2 }, pts: { { x: number, y: number } }, gridSize: number): { { x: number, y: number } }
	local out: { { x: number, y: number } } = {}
	if #pts == 0 then
		return out
	end
	local seen: { [number]: boolean } = {}
	for _, uv in seedsUV do
		local tx = math.clamp(uv.X, 0, 1) * gridSize - 0.5
		local ty = math.clamp(uv.Y, 0, 1) * gridSize - 0.5
		local best = pts[1]
		local bestD = math.huge
		for _, p in pts do
			local d = (p.x - tx) * (p.x - tx) + (p.y - ty) * (p.y - ty)
			if d < bestD then
				bestD = d
				best = p
			end
		end
		local key = best.y * gridSize + best.x
		if not seen[key] then
			seen[key] = true
			table.insert(out, best)
		end
	end
	if #out == 0 then
		table.insert(out, pts[1])
	end
	return out
end

local function MultiSourceBFS(
	mask: buffer,
	pts: { { x: number, y: number } },
	seeds: { { x: number, y: number } },
	gridSize: number
): ({ [number]: number }, { [number]: number }, number)
	local distByKey: { [number]: number } = {}
	local seedIdxByKey: { [number]: number } = {}
	local queue: { number } = {}
	local head = 1

	for sIdx, s in seeds do
		local key = s.y * gridSize + s.x
		distByKey[key] = 0
		seedIdxByKey[key] = sIdx
		table.insert(queue, key)
	end

	local maxDist = 0
	while head <= #queue do
		local cur = queue[head]
		head += 1
		local cy = math.floor(cur / gridSize)
		local cx = cur - cy * gridSize
		local cd = distByKey[cur]
		local cs = seedIdxByKey[cur]
		for _, dir in DIR_8 do
			local nx = cx + dir[1]
			local ny = cy + dir[2]
			if nx >= 0 and nx < gridSize and ny >= 0 and ny < gridSize then
				local nKey = ny * gridSize + nx
				if buffer.readu8(mask, nKey) == 1 and distByKey[nKey] == nil then
					local nd = cd + 1
					distByKey[nKey] = nd
					seedIdxByKey[nKey] = cs
					if nd > maxDist then
						maxDist = nd
					end
					table.insert(queue, nKey)
				end
			end
		end
	end

	-- 未连通的孤岛按到最近种子的欧氏距离补齐，确保 100% 墨迹可生长与可擦除
	for _, p in pts do
		local key = p.y * gridSize + p.x
		if distByKey[key] == nil then
			local bestD = math.huge
			local bestSeed = 1
			for sIdx, s in seeds do
				local dx, dy = p.x - s.x, p.y - s.y
				local d = math.sqrt(dx * dx + dy * dy)
				if d < bestD then
					bestD = d
					bestSeed = sIdx
				end
			end
			local nd = math.max(1, math.round(bestD))
			distByKey[key] = nd
			seedIdxByKey[key] = bestSeed
			if nd > maxDist then
				maxDist = nd
			end
		end
	end

	return distByKey, seedIdxByKey, math.max(1, maxDist)
end

function RitualBaker.Bake(
	rawPixels: buffer,
	rawW: number,
	rawH: number,
	customSeedsUV: { Vector2 }?,
	previewSize: number?
): BakedSigilResult
	local prevRes = previewSize or 256
	local previewPixels = DownsampleRgba(rawPixels, rawW, rawH, prevRes)
	local seedsUV = if customSeedsUV and #customSeedsUV > 0
		then customSeedsUV
		else RitualBaker.AutoDetectSeeds(rawPixels, rawW, rawH, DEFAULT_SEED_COUNT)

	-- 1. 烘焙 96×96 扩散场与宏观拓扑
	local macroRgba = DownsampleRgba(rawPixels, rawW, rawH, GRID_SIZE)
	local macroPts, macroMask = ExtractInkPoints(macroRgba, GRID_SIZE)
	local macroSeeds = SnapSeedsToMask(seedsUV, macroPts, GRID_SIZE)
	local mDist, mSeed, mMaxDist = MultiSourceBFS(macroMask, macroPts, macroSeeds, GRID_SIZE)

	local cellMap = buffer.create(GRID_SIZE * GRID_SIZE)
	local spreadMap = buffer.create(GRID_SIZE * GRID_SIZE)
	local layersCount = math.max(1, math.floor(MAX_MACRO_CELLS / math.max(1, #macroSeeds)))
	local bucketList: { { id: number, sumX: number, sumY: number, count: number, seedIdx: number, layer: number } } = {}
	local bucketByKey: { [number]: number } = {}

	for _, p in macroPts do
		local key = p.y * GRID_SIZE + p.x
		local d = mDist[key] or 0
		local sIdx = mSeed[key] or 1
		local spreadByte = math.clamp(math.floor((d / mMaxDist) * 255 + 0.5), 0, 255)
		buffer.writeu8(spreadMap, key, spreadByte)

		local layer = math.clamp(math.floor((d / (mMaxDist + 1e-4)) * layersCount), 0, layersCount - 1)
		local bKey = layer * 16 + sIdx
		local cid = bucketByKey[bKey]
		if not cid then
			table.insert(bucketList, {
				id = #bucketList + 1,
				sumX = 0,
				sumY = 0,
				count = 0,
				seedIdx = sIdx,
				layer = layer,
			})
			cid = #bucketList
			bucketByKey[bKey] = cid
		end
		local b = bucketList[cid]
		b.sumX += (p.x + 0.5) / GRID_SIZE
		b.sumY += (p.y + 0.5) / GRID_SIZE
		b.count += 1
		buffer.writeu8(cellMap, key, math.clamp(cid, 1, 255))
	end

	-- 按 (layer, seedIdx) 重排宏观格 ID，确保 seedCellIds 对应最小层
	table.sort(bucketList, function(a, b): boolean
		if a.layer ~= b.layer then
			return a.layer < b.layer
		end
		return a.seedIdx < b.seedIdx
	end)
	local remap: { [number]: number } = {}
	for newId, b in bucketList do
		remap[b.id] = newId
		b.id = newId
	end
	for _, p in macroPts do
		local key = p.y * GRID_SIZE + p.x
		local oldId = buffer.readu8(cellMap, key)
		buffer.writeu8(cellMap, key, remap[oldId] or oldId)
	end

	local neighborSets: { [number]: { [number]: boolean } } = {}
	for i = 1, #bucketList do
		neighborSets[i] = {}
	end
	for _, p in macroPts do
		local key = p.y * GRID_SIZE + p.x
		local cid = buffer.readu8(cellMap, key)
		if cid > 0 then
			for _, dir in DIR_8 do
				local nx, ny = p.x + dir[1], p.y + dir[2]
				if nx >= 0 and nx < GRID_SIZE and ny >= 0 and ny < GRID_SIZE then
					local nCid = buffer.readu8(cellMap, ny * GRID_SIZE + nx)
					if nCid > 0 and nCid ~= cid then
						neighborSets[cid][nCid] = true
					end
				end
			end
		end
	end

	local cells: { SigilCell } = {}
	for _, b in bucketList do
		local nbrs: { number } = {}
		for nId in neighborSets[b.id] do
			table.insert(nbrs, nId)
		end
		table.sort(nbrs)
		table.insert(cells, {
			id = b.id,
			u = b.sumX / math.max(1, b.count),
			v = b.sumY / math.max(1, b.count),
			neighbors = nbrs,
		})
	end

	local seedCellIds: { number } = {}
	local seenSeedCell: { [number]: boolean } = {}
	for _, s in macroSeeds do
		local cid = buffer.readu8(cellMap, s.y * GRID_SIZE + s.x)
		if cid > 0 and not seenSeedCell[cid] then
			seenSeedCell[cid] = true
			table.insert(seedCellIds, cid)
		end
	end
	if #seedCellIds == 0 and #cells > 0 then
		table.insert(seedCellIds, 1)
	end

	-- 2. 烘焙 64×64 微格拓扑
	local microRgba = DownsampleRgba(rawPixels, rawW, rawH, MICRO_GRID_SIZE)
	local microPts, microMask = ExtractInkPoints(microRgba, MICRO_GRID_SIZE)
	local microSeeds = SnapSeedsToMask(seedsUV, microPts, MICRO_GRID_SIZE)
	local uDist, uSeed = MultiSourceBFS(microMask, microPts, microSeeds, MICRO_GRID_SIZE)

	local microSortable: { { x: number, y: number, dist: number, seed: number } } = {}
	for _, p in microPts do
		local key = p.y * MICRO_GRID_SIZE + p.x
		table.insert(microSortable, {
			x = p.x,
			y = p.y,
			dist = uDist[key] or 0,
			seed = uSeed[key] or 1,
		})
	end
	table.sort(microSortable, function(a, b): boolean
		if a.dist ~= b.dist then
			return a.dist < b.dist
		end
		if a.seed ~= b.seed then
			return a.seed < b.seed
		end
		if a.y ~= b.y then
			return a.y < b.y
		end
		return a.x < b.x
	end)

	local microTotal = #microSortable
	local microMap = buffer.create(MICRO_GRID_SIZE * MICRO_GRID_SIZE * 2)
	local microCoords = buffer.create(math.max(1, microTotal) * 2)
	local microSeedIds: { number } = {}
	local seedLookup: { [number]: boolean } = {}
	for _, s in microSeeds do
		seedLookup[s.y * MICRO_GRID_SIZE + s.x] = true
	end
	for idx, entry in microSortable do
		buffer.writeu16(microMap, (entry.y * MICRO_GRID_SIZE + entry.x) * 2, idx)
		local cOff = (idx - 1) * 2
		buffer.writeu8(microCoords, cOff, entry.x)
		buffer.writeu8(microCoords, cOff + 1, entry.y)
		if seedLookup[entry.y * MICRO_GRID_SIZE + entry.x] then
			table.insert(microSeedIds, idx)
		end
	end
	if #microSeedIds == 0 and microTotal > 0 then
		table.insert(microSeedIds, 1)
	end

	local finalSeedsUV: { Vector2 } = {}
	for _, s in microSeeds do
		table.insert(finalSeedsUV, Vector2.new((s.x + 0.5) / MICRO_GRID_SIZE, (s.y + 0.5) / MICRO_GRID_SIZE))
	end

	return {
		gridSize = GRID_SIZE,
		totalCells = #cells,
		seedCellIds = seedCellIds,
		cellMap = cellMap,
		spreadMap = spreadMap,
		cellMapB64 = Base64.Encode(cellMap),
		spreadMapB64 = Base64.Encode(spreadMap),
		cells = cells,
		microGridSize = MICRO_GRID_SIZE,
		microTotal = microTotal,
		microSeedIds = microSeedIds,
		microMap = microMap,
		microCoords = microCoords,
		microMapB64 = Base64.Encode(microMap),
		microCoordsB64 = Base64.Encode(microCoords),
		seedsUV = finalSeedsUV,
		previewSize = prevRes,
		previewPixels = previewPixels,
	}
end

return RitualBaker
