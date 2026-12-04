-- 定义可选墙阵模板与多裂隙拓扑，合并 RuneStudioData 动态高清阵法目录，同一组单元格负责纹理映射、生长邻接与擦除命中。
--!strict

export type Segment = { from: Vector2, to: Vector2, width: number, rectHeight: number? }
export type PatternCell = { id: number, u: number, v: number, segments: { Segment } }
export type SigilTopology = {
	TextureUri: string,
	GridSize: number,
	TotalCells: number,
	SeedCellIds: { number },
	CellMap: buffer,
	SpreadMap: buffer,
	Cells: { { id: number, u: number, v: number, neighbors: { number } } },
	MicroGridSize: number,
	MicroTotal: number,
	MicroSeedIds: { number },
	MicroMap: buffer,
	MicroCoords: buffer,
}
export type VisualPalette = {
	glowColor: Color3,
	coreColor: Color3,
	scorchColor: Color3,
}
export type TuningParams = {
	brushRadiusUV: number?,
	fullGrowSeconds: number?,
	initialLitRatio: number?,
	clearToleranceRatio: number?,
}
export type Template = {
	id: string,
	label: string,
	enabled: boolean?,
	weight: number?,
	cells: { PatternCell },
	sigil: SigilTopology?,
	neighbors: { [number]: { number } }?,
	seedCellIds: { number }?,
	visual: VisualPalette?,
	tuning: TuningParams?,
}

local WallRitualPatternData = {}
local PngTemplates = require(script.Parent.WallRitualPngTemplates) :: { Template }
local SigilData = require(script.Parent.WallRitualSigilData)
local RuneStudioStore = require(script.Parent.RuneStudioStore)
WallRitualPatternData.AttributeName = "RitualTemplateId"
WallRitualPatternData.GlowColor = Color3.fromRGB(255, 91, 64)

local INACTIVE_COLOR = Color3.fromRGB(82, 37, 47)

local function BuildCellsFromSigil(sigil: SigilTopology): ({ PatternCell }, { [number]: { number } })
	local cells: { PatternCell } = {}
	local neighbors: { [number]: { number } } = {}
	local halfSpan = 0.012
	for _, sc in sigil.Cells do
		local center = Vector2.new(sc.u, sc.v)
		local segments: { Segment } = {
			{
				from = Vector2.new(center.X - halfSpan, center.Y),
				to = Vector2.new(center.X + halfSpan, center.Y),
				width = halfSpan * 2,
				rectHeight = halfSpan * 2,
			},
		}
		table.insert(cells, { id = sc.id, u = sc.u, v = sc.v, segments = segments })
		neighbors[sc.id] = sc.neighbors
	end
	return cells, neighbors
end

local function BuildWallSeal(): Template
	local cells, neighbors = BuildCellsFromSigil(SigilData)
	return {
		id = "wall-seal",
		label = "绯红召唤阵",
		enabled = true,
		weight = 10,
		cells = cells,
		sigil = SigilData,
		neighbors = neighbors,
		seedCellIds = SigilData.SeedCellIds,
	}
end

local templates: { Template } = {}
local defaultTemplateId: string? = nil

function WallRitualPatternData.Reload(): ()
	table.clear(templates)
	defaultTemplateId = nil
	table.insert(templates, BuildWallSeal())
	for _, template in PngTemplates do
		table.insert(templates, template)
	end

	local bundle = RuneStudioStore.ReadWallRitualOverrides()
	if bundle.defaultId and bundle.defaultId ~= "" then
		defaultTemplateId = bundle.defaultId
	end
	for _, ov in bundle.entries do
		local cells, neighbors = BuildCellsFromSigil(ov.sigil)
		local merged: Template = {
			id = ov.id,
			label = ov.label,
			enabled = ov.enabled,
			weight = ov.weight,
			cells = cells,
			sigil = ov.sigil,
			neighbors = neighbors,
			seedCellIds = ov.sigil.SeedCellIds,
			visual = {
				glowColor = ov.glowColor,
				coreColor = ov.coreColor,
				scorchColor = ov.scorchColor,
			},
			tuning = {
				brushRadiusUV = ov.brushRadiusUV,
				fullGrowSeconds = ov.fullGrowSeconds,
				initialLitRatio = ov.initialLitRatio,
				clearToleranceRatio = ov.clearToleranceRatio,
			},
		}
		local replaced = false
		for i, item in templates do
			if item.id == merged.id then
				templates[i] = merged
				replaced = true
				break
			end
		end
		if not replaced then
			table.insert(templates, merged)
		end
	end
end

WallRitualPatternData.Reload()

function WallRitualPatternData.GetTemplates(): { Template }
	return templates
end

function WallRitualPatternData.GetTemplate(id: unknown): Template
	if typeof(id) == "string" and id ~= "" then
		for _, template in templates do
			if template.id == id then
				return template
			end
		end
	end
	if defaultTemplateId then
		for _, template in templates do
			if template.id == defaultTemplateId then
				return template
			end
		end
	end
	return templates[1]
end

function WallRitualPatternData.PickRandom(rng: Random?): Template
	local pool: { Template } = {}
	local totalWeight = 0
	for _, template in templates do
		if template.sigil and template.enabled ~= false then
			local w = math.max(0, template.weight or 10)
			if w > 0 then
				table.insert(pool, template)
				totalWeight += w
			end
		end
	end
	if #pool == 0 then
		return WallRitualPatternData.GetTemplate(defaultTemplateId)
	end
	if #pool == 1 then
		return pool[1]
	end
	local roll = if rng then rng:NextNumber() else math.random()
	local target = roll * totalWeight
	local acc = 0
	for _, template in pool do
		acc += math.max(0, template.weight or 10)
		if target <= acc then
			return template
		end
	end
	return pool[#pool]
end

function WallRitualPatternData.GetCells(): { PatternCell }
	return templates[1].cells
end

function WallRitualPatternData.GetTotalCount(): number
	return #templates[1].cells
end

function WallRitualPatternData.ToSurfaceUV(point: Vector2, width: number, height: number): Vector2
	local size = math.min(width, height)
	return Vector2.new(0.5 + (point.X - 0.5) * size / width, 0.5 + (point.Y - 0.5) * size / height)
end

function WallRitualPatternData.FromSurfaceUV(u: number, v: number, width: number, height: number): Vector2
	local size = math.min(width, height)
	return Vector2.new(0.5 + (u - 0.5) * width / size, 0.5 + (v - 0.5) * height / size)
end

function WallRitualPatternData.FindCellsInRadius(u: number, v: number, radius: number, template: Template?): { number }
	local resolved = template or templates[1]
	local sigil = resolved.sigil
	if sigil then
		local gridSize = sigil.GridSize
		local cellMap = sigil.CellMap
		local hitSet: { [number]: boolean } = {}
		local hit: { number } = {}
		local rSq = radius * radius
		local x0 = math.clamp(math.floor((u - radius) * gridSize), 0, gridSize - 1)
		local x1 = math.clamp(math.ceil((u + radius) * gridSize) - 1, 0, gridSize - 1)
		local y0 = math.clamp(math.floor((v - radius) * gridSize), 0, gridSize - 1)
		local y1 = math.clamp(math.ceil((v + radius) * gridSize) - 1, 0, gridSize - 1)
		for gy = y0, y1 do
			local py = (gy + 0.5) / gridSize
			local dy = py - v
			local rowOffset = gy * gridSize
			for gx = x0, x1 do
				local px = (gx + 0.5) / gridSize
				local dx = px - u
				if dx * dx + dy * dy <= rSq then
					local cid = buffer.readu8(cellMap, rowOffset + gx)
					if cid > 0 and not hitSet[cid] then
						hitSet[cid] = true
						table.insert(hit, cid)
					end
				end
			end
		end
		return hit
	end
	local point = Vector2.new(u, v)
	local hit: { number } = {}
	for _, cell in resolved.cells do
		for _, segment in cell.segments do
			local delta = segment.to - segment.from
			local hitSegment: boolean
			if segment.rectHeight then
				local offset = point - (segment.from + segment.to) / 2
				local dx = math.max(0, math.abs(offset.X) - delta.X / 2)
				local dy = math.max(0, math.abs(offset.Y) - segment.rectHeight / 2)
				hitSegment = dx * dx + dy * dy <= radius * radius
			else
				local t = math.clamp((point - segment.from):Dot(delta) / delta:Dot(delta), 0, 1)
				hitSegment = (point - segment.from - delta * t).Magnitude <= radius + segment.width / 2
			end
			if hitSegment then
				table.insert(hit, cell.id)
				break
			end
		end
	end
	return hit
end

function WallRitualPatternData.Render(layer: Instance, surface: BasePart, template: Template): { [number]: { Frame } }
	local frames: { [number]: { Frame } } = {}
	local width, height = surface.Size.X, surface.Size.Y
	local size = math.min(width, height)
	for _, cell in template.cells do
		local strokes: { Frame } = {}
		for _, segment in cell.segments do
			local center = WallRitualPatternData.ToSurfaceUV(segment.from:Lerp(segment.to, 0.5), width, height)
			local delta = segment.to - segment.from
			local line = Instance.new("Frame")
			line.Name = "RuneStroke"
			line.AnchorPoint = Vector2.new(0.5, 0.5)
			line.Position = UDim2.fromScale(center.X, center.Y)
			local length = delta.Magnitude + (if segment.rectHeight then 0 else segment.width)
			local thickness = segment.rectHeight or segment.width
			line.Size = UDim2.fromScale(length * size / width, thickness * size / height)
			line.Rotation = math.deg(math.atan2(delta.Y, delta.X))
			line.BorderSizePixel = 0
			line.BackgroundColor3 = INACTIVE_COLOR
			line.BackgroundTransparency = 0.82
			line.Parent = layer
			table.insert(strokes, line)
		end
		frames[cell.id] = strokes
	end
	return frames
end

function WallRitualPatternData.StyleCell(strokes: { Frame }, color: Color3?, fade: number?): ()
	local transparency = if color then 0.04 else 0.82
	for _, stroke in strokes do
		stroke.BackgroundColor3 = color or INACTIVE_COLOR
		stroke.BackgroundTransparency = transparency + (1 - transparency) * (fade or 0)
		stroke.ZIndex = if color then 3 else 2
	end
end

return WallRitualPatternData
