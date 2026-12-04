-- RuneStudio 运行时数据桥接：安全读取 ReplicatedStorage.RuneStudioData 中的白膜符文与墙面阵法覆盖/扩展配置
--!strict

export type PartCellsData = {
	id: string,
	count: number,
	cells: { number },
}

export type TotemMaskData = {
	id: string,
	gridSize: number,
	minX: number,
	maxX: number,
	minY: number,
	maxY: number,
	chestX: number,
	chestY: number,
	maxRadius: number,
	totalCells: number,
	bits: buffer,
	partCells: { PartCellsData },
}

export type TotemOverride = {
	id: string,
	enabled: boolean,
	maskTextureUri: string,
	sourceType: "UVMask" | "FrontProjection",
	completeThreshold: number,
	partMinCoverage: number,
	brushColor: Color3,
	brushPulseIntensity: number,
	brushPulseSeconds: number,
	guideEnabled: boolean,
	guideColor: Color3,
	guideOpacity: number,
	strokeFlashEnabled: boolean,
	strokeFlashIntensity: number,
	strokeFlashSeconds: number,
	completionFlashEnabled: boolean,
	completionFlashIntensity: number,
	completionFlashSeconds: number,
	strokeSoundEnabled: boolean,
	strokeSoundName: string,
	completionSoundEnabled: boolean,
	completionSoundName: string,
	mask: TotemMaskData?,
}

export type SigilCellData = {
	id: number,
	u: number,
	v: number,
	neighbors: { number },
}

export type WallRitualSigilTopology = {
	TextureUri: string,
	GridSize: number,
	TotalCells: number,
	SeedCellIds: { number },
	CellMap: buffer,
	SpreadMap: buffer,
	Cells: { SigilCellData },
	MicroGridSize: number,
	MicroTotal: number,
	MicroSeedIds: { number },
	MicroMap: buffer,
	MicroCoords: buffer,
}

export type WallRitualOverride = {
	id: string,
	label: string,
	enabled: boolean,
	weight: number,
	sigil: WallRitualSigilTopology,
	glowColor: Color3,
	coreColor: Color3,
	scorchColor: Color3,
	brushRadiusUV: number?,
	fullGrowSeconds: number?,
	initialLitRatio: number?,
	clearToleranceRatio: number?,
}

export type TotemOverrideBundle = {
	randomEnabled: boolean?,
	defaultId: string?,
	entries: { TotemOverride },
}

export type WallRitualOverrideBundle = {
	defaultId: string?,
	entries: { WallRitualOverride },
}

local RuneStudioStore = {}

local ALPHABET = "ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789+/"
local DECODE_MAP: { [number]: number } = {}
for i = 1, #ALPHABET do
	DECODE_MAP[string.byte(ALPHABET, i)] = i - 1
end

function RuneStudioStore.DecodeBase64(text: string, expectedBytes: number): buffer
	local out = buffer.create(expectedBytes)
	local write = 0
	local length = #text
	local i = 1
	while i <= length and write < expectedBytes do
		local c1 = DECODE_MAP[string.byte(text, i)] or 0
		local c2 = DECODE_MAP[string.byte(text, i + 1)] or 0
		local b3 = string.byte(text, i + 2)
		local b4 = string.byte(text, i + 3)
		local c3 = if b3 then DECODE_MAP[b3] else nil
		local c4 = if b4 then DECODE_MAP[b4] else nil
		local n = bit32.bor(bit32.lshift(c1, 18), bit32.lshift(c2, 12), bit32.lshift(c3 or 0, 6), c4 or 0)
		buffer.writeu8(out, write, bit32.band(bit32.rshift(n, 16), 255))
		write += 1
		if c3 ~= nil and write < expectedBytes then
			buffer.writeu8(out, write, bit32.band(bit32.rshift(n, 8), 255))
			write += 1
		end
		if c4 ~= nil and write < expectedBytes then
			buffer.writeu8(out, write, bit32.band(n, 255))
			write += 1
		end
		i += 4
	end
	return out
end

local customRootOverride: Instance? = nil
local customJsonDecoder: ((string) -> unknown)? = nil

function RuneStudioStore.SetTestSource(root: Instance?, jsonDecoder: ((string) -> unknown)?): ()
	customRootOverride = root
	customJsonDecoder = jsonDecoder
end

local function GetDataRoot(): Instance?
	if customRootOverride then
		return customRootOverride
	end
	local ok, rep = pcall(function(): Instance
		return game:GetService("ReplicatedStorage")
	end)
	if not ok or not rep then
		return nil
	end
	return rep:FindFirstChild("RuneStudioData")
end

local function DecodeJson(raw: string): unknown?
	if raw == "" then
		return nil
	end
	if customJsonDecoder then
		local ok, decoded = pcall(customJsonDecoder, raw)
		return if ok then decoded else nil
	end
	local okSvc, http = pcall(function(): HttpService
		return game:GetService("HttpService")
	end)
	if not okSvc or not http then
		return nil
	end
	local okDec, decoded = pcall(function(): unknown
		return http:JSONDecode(raw)
	end)
	return if okDec then decoded else nil
end

local function ReadString(inst: Instance, attrName: string, fallback: string): string
	local v = inst:GetAttribute(attrName)
	return if typeof(v) == "string" then v else fallback
end

local function ReadNumber(inst: Instance, attrName: string, fallback: number): number
	local v = inst:GetAttribute(attrName)
	return if typeof(v) == "number" and v == v then v else fallback
end

local function ReadOptionalNumber(inst: Instance, attrName: string): number?
	local v = inst:GetAttribute(attrName)
	return if typeof(v) == "number" and v == v and v > 0 then v else nil
end

local function ReadBool(inst: Instance, attrName: string, fallback: boolean): boolean
	local v = inst:GetAttribute(attrName)
	return if typeof(v) == "boolean" then v else fallback
end

local function ReadColor3(inst: Instance, attrName: string, fallback: Color3): Color3
	local v = inst:GetAttribute(attrName)
	return if typeof(v) == "Color3" then v else fallback
end

local function ReadStringValue(parent: Instance, childName: string): string?
	local child = parent:FindFirstChild(childName)
	if child and child:IsA("StringValue") then
		return child.Value
	end
	return nil
end

local function ParseNumberArray(raw: string?): { number }
	if not raw then
		return {}
	end
	local decoded = DecodeJson(raw)
	if typeof(decoded) ~= "table" then
		return {}
	end
	local out: { number } = {}
	for _, item in decoded :: { unknown } do
		if typeof(item) == "number" then
			table.insert(out, item)
		end
	end
	return out
end

local function ParsePartCells(raw: string?): { PartCellsData }
	if not raw then
		return {}
	end
	local decoded = DecodeJson(raw)
	if typeof(decoded) ~= "table" then
		return {}
	end
	local out: { PartCellsData } = {}
	for _, entry in decoded :: { unknown } do
		if typeof(entry) == "table" then
			local e = entry :: { [string]: unknown }
			if typeof(e.id) == "string" and typeof(e.cells) == "table" then
				local cells: { number } = {}
				for _, c in e.cells :: { unknown } do
					if typeof(c) == "number" then
						table.insert(cells, c)
					end
				end
				local count = if typeof(e.count) == "number" then e.count else #cells
				table.insert(out, {
					id = e.id,
					count = count,
					cells = cells,
				})
			end
		end
	end
	return out
end

local function ParseSigilCells(raw: string?): { SigilCellData }
	if not raw then
		return {}
	end
	local decoded = DecodeJson(raw)
	if typeof(decoded) ~= "table" then
		return {}
	end
	local out: { SigilCellData } = {}
	for _, entry in decoded :: { unknown } do
		if typeof(entry) == "table" then
			local e = entry :: { [string]: unknown }
			if typeof(e.id) == "number" and typeof(e.u) == "number" and typeof(e.v) == "number" then
				local nbrs: { number } = {}
				if typeof(e.neighbors) == "table" then
					for _, n in e.neighbors :: { unknown } do
						if typeof(n) == "number" then
							table.insert(nbrs, n)
						end
					end
				end
				table.insert(out, {
					id = e.id,
					u = e.u,
					v = e.v,
					neighbors = nbrs,
				})
			end
		end
	end
	return out
end

function RuneStudioStore.ReadTotemOverrides(): TotemOverrideBundle
	local bundle: TotemOverrideBundle = {
		randomEnabled = nil,
		defaultId = nil,
		entries = {},
	}
	local root = GetDataRoot()
	if not root then
		return bundle
	end
	local totemsFolder = root:FindFirstChild("Totems")
	if not totemsFolder then
		return bundle
	end
	local randomAttr = totemsFolder:GetAttribute("RandomEnabled")
	if typeof(randomAttr) == "boolean" then
		bundle.randomEnabled = randomAttr
	end
	local defaultAttr = totemsFolder:GetAttribute("DefaultId")
	if typeof(defaultAttr) == "string" and defaultAttr ~= "" then
		bundle.defaultId = defaultAttr
	end

	for _, child in totemsFolder:GetChildren() do
		if not child:IsA("Folder") then
			continue
		end
		local id = ReadString(child, "Id", child.Name)
		local maskUri = ReadString(child, "MaskTextureUri", "")
		if id == "" or maskUri == "" then
			continue
		end
		local srcTypeAttr = ReadString(child, "SourceType", "FrontProjection")
		local sourceType: "UVMask" | "FrontProjection" = if srcTypeAttr == "UVMask"
			then "UVMask"
			else "FrontProjection"

		local maskData: TotemMaskData? = nil
		local bitsB64 = ReadStringValue(child, "MaskBitsB64")
		local gridSize = math.round(ReadNumber(child, "GridSize", 96))
		local totalCells = math.round(ReadNumber(child, "TotalCells", 0))
		if bitsB64 and bitsB64 ~= "" and gridSize > 0 and totalCells > 0 then
			local expectedBytes = math.ceil((gridSize * gridSize) / 8)
			maskData = {
				id = id,
				gridSize = gridSize,
				minX = ReadNumber(child, "MinX", -2.679624),
				maxX = ReadNumber(child, "MaxX", 2.679624),
				minY = ReadNumber(child, "MinY", -3.352837),
				maxY = ReadNumber(child, "MaxY", 2.006411),
				chestX = ReadNumber(child, "ChestX", 0),
				chestY = ReadNumber(child, "ChestY", 0.05),
				maxRadius = ReadNumber(child, "MaxRadius", 3.365522),
				totalCells = totalCells,
				bits = RuneStudioStore.DecodeBase64(bitsB64, expectedBytes),
				partCells = ParsePartCells(ReadStringValue(child, "PartCellsJson")),
			}
		end

		table.insert(bundle.entries, {
			id = id,
			enabled = ReadBool(child, "Enabled", true),
			maskTextureUri = maskUri,
			sourceType = sourceType,
			completeThreshold = math.clamp(ReadNumber(child, "CompleteThreshold", 0.9), 0.05, 1),
			partMinCoverage = math.clamp(ReadNumber(child, "PartMinCoverage", 0.85), 0, 1),
			brushColor = ReadColor3(child, "BrushColor", Color3.fromRGB(198, 107, 255)),
			brushPulseIntensity = math.max(0, ReadNumber(child, "BrushPulseIntensity", 1)),
			brushPulseSeconds = math.max(0, ReadNumber(child, "BrushPulseSeconds", 0.18)),
			guideEnabled = ReadBool(child, "GuideEnabled", true),
			guideColor = ReadColor3(child, "GuideColor", Color3.fromRGB(226, 192, 243)),
			guideOpacity = math.clamp(ReadNumber(child, "GuideOpacity", 0.40), 0, 1),
			strokeFlashEnabled = ReadBool(child, "StrokeFlashEnabled", true),
			strokeFlashIntensity = math.clamp(ReadNumber(child, "StrokeFlashIntensity", 0.42), 0, 1),
			strokeFlashSeconds = math.max(0, ReadNumber(child, "StrokeFlashSeconds", 0.22)),
			completionFlashEnabled = ReadBool(child, "CompletionFlashEnabled", true),
			completionFlashIntensity = math.clamp(ReadNumber(child, "CompletionFlashIntensity", 1), 0, 1),
			completionFlashSeconds = math.max(0, ReadNumber(child, "CompletionFlashSeconds", 0.35)),
			strokeSoundEnabled = ReadBool(child, "StrokeSoundEnabled", true),
			strokeSoundName = ReadString(child, "StrokeSoundName", "PaintStroke"),
			completionSoundEnabled = ReadBool(child, "CompletionSoundEnabled", true),
			completionSoundName = ReadString(child, "CompletionSoundName", "PaintComplete"),
			mask = maskData,
		})
	end
	return bundle
end

function RuneStudioStore.ReadWallRitualOverrides(): WallRitualOverrideBundle
	local bundle: WallRitualOverrideBundle = {
		defaultId = nil,
		entries = {},
	}
	local root = GetDataRoot()
	if not root then
		return bundle
	end
	local ritualsFolder = root:FindFirstChild("WallRituals")
	if not ritualsFolder then
		return bundle
	end
	local defaultAttr = ritualsFolder:GetAttribute("DefaultId")
	if typeof(defaultAttr) == "string" and defaultAttr ~= "" then
		bundle.defaultId = defaultAttr
	end

	for _, child in ritualsFolder:GetChildren() do
		if not child:IsA("Folder") then
			continue
		end
		local id = ReadString(child, "Id", child.Name)
		local textureUri = ReadString(child, "TextureUri", "")
		local gridSize = math.round(ReadNumber(child, "GridSize", 96))
		local totalCells = math.round(ReadNumber(child, "TotalCells", 0))
		local microGridSize = math.round(ReadNumber(child, "MicroGridSize", 64))
		local microTotal = math.round(ReadNumber(child, "MicroTotal", 0))

		local cellMapB64 = ReadStringValue(child, "CellMapB64")
		local spreadMapB64 = ReadStringValue(child, "SpreadMapB64")
		local microMapB64 = ReadStringValue(child, "MicroMapB64")
		local microCoordsB64 = ReadStringValue(child, "MicroCoordsB64")
		if id == ""
			or not cellMapB64 or cellMapB64 == ""
			or not spreadMapB64 or spreadMapB64 == ""
			or not microMapB64 or microMapB64 == ""
			or not microCoordsB64 or microCoordsB64 == ""
			or gridSize <= 0 or microGridSize <= 0 or microTotal <= 0
		then
			continue
		end

		local seedCellIds = ParseNumberArray(ReadStringValue(child, "SeedCellIdsJson"))
		local microSeedIds = ParseNumberArray(ReadStringValue(child, "MicroSeedIdsJson"))
		local cells = ParseSigilCells(ReadStringValue(child, "CellsJson"))
		if totalCells <= 0 then
			totalCells = #cells
		end

		local sigil: WallRitualSigilTopology = {
			TextureUri = textureUri,
			GridSize = gridSize,
			TotalCells = totalCells,
			SeedCellIds = if #seedCellIds > 0 then seedCellIds else { 1 },
			CellMap = RuneStudioStore.DecodeBase64(cellMapB64, gridSize * gridSize),
			SpreadMap = RuneStudioStore.DecodeBase64(spreadMapB64, gridSize * gridSize),
			Cells = cells,
			MicroGridSize = microGridSize,
			MicroTotal = microTotal,
			MicroSeedIds = if #microSeedIds > 0 then microSeedIds else { 1 },
			MicroMap = RuneStudioStore.DecodeBase64(microMapB64, microGridSize * microGridSize * 2),
			MicroCoords = RuneStudioStore.DecodeBase64(microCoordsB64, microTotal * 2),
		}

		table.insert(bundle.entries, {
			id = id,
			label = ReadString(child, "Label", id),
			enabled = ReadBool(child, "Enabled", true),
			weight = math.max(0, ReadNumber(child, "Weight", 10)),
			sigil = sigil,
			glowColor = ReadColor3(child, "GlowColor", Color3.fromRGB(232, 14, 18)),
			coreColor = ReadColor3(child, "CoreColor", Color3.fromRGB(255, 220, 210)),
			scorchColor = ReadColor3(child, "ScorchColor", Color3.fromRGB(10, 2, 4)),
			brushRadiusUV = ReadOptionalNumber(child, "BrushRadiusUV"),
			fullGrowSeconds = ReadOptionalNumber(child, "FullGrowSeconds"),
			initialLitRatio = ReadOptionalNumber(child, "InitialLitRatio"),
			clearToleranceRatio = ReadOptionalNumber(child, "ClearToleranceRatio"),
		})
	end
	return bundle
end

return RuneStudioStore
