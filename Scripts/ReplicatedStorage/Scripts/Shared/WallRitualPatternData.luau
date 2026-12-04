-- 定义可选墙阵模板与多裂隙拓扑，同一组单元格负责纹理映射、生长邻接与擦除命中。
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
}
export type Template = {
	id: string,
	label: string,
	cells: { PatternCell },
	sigil: SigilTopology?,
	neighbors: { [number]: { number } }?,
	seedCellIds: { number }?,
}

local WallRitualPatternData = {}
local PngTemplates = require(script.Parent.WallRitualPngTemplates) :: { Template }
local SigilData = require(script.Parent.WallRitualSigilData)
WallRitualPatternData.AttributeName = "RitualTemplateId"
WallRitualPatternData.GlowColor = Color3.fromRGB(255, 91, 64)

local INACTIVE_COLOR = Color3.fromRGB(82, 37, 47)

local function BuildWallSeal(): Template
	local cells: { PatternCell } = {}
	local neighbors: { [number]: { number } } = {}
	local halfSpan = 0.012
	for _, sc in SigilData.Cells do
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
	return {
		id = "wall-seal",
		label = "绯红召唤阵",
		cells = cells,
		sigil = SigilData,
		neighbors = neighbors,
		seedCellIds = SigilData.SeedCellIds,
	}
end

local templates: { Template } = { BuildWallSeal() }
for _, template in PngTemplates do
	table.insert(templates, template)
end
table.freeze(templates)

function WallRitualPatternData.GetTemplates(): { Template }
	return templates
end

function WallRitualPatternData.GetTemplate(id: unknown): Template
	for _, template in templates do
		if template.id == id then
			return template
		end
	end
	return templates[1]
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
