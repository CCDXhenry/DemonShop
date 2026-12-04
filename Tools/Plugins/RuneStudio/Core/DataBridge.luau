-- 插件数据桥接层：Edit 模式沙箱安全读取共享模块、定位画符桌/墙阵实景锚点、读写 ReplicatedStorage.RuneStudioData
--!strict
local ChangeHistoryService = game:GetService("ChangeHistoryService")
local HttpService = game:GetService("HttpService")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local ScriptEditorService = game:GetService("ScriptEditorService")

local Base64 = require(script.Parent.Base64)
local TotemBaker = require(script.Parent.TotemBaker)
local RitualBaker = require(script.Parent.RitualBaker)

local DataBridge = {}

export type TotemDraft = {
	id: string,
	enabled: boolean,
	maskTextureUri: string,
	sourceType: "FrontProjection" | "UVMask",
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
	gridSize: number,
	minX: number,
	maxX: number,
	minY: number,
	maxY: number,
	chestX: number,
	chestY: number,
	maxRadius: number,
	totalCells: number,
	bitsB64: string,
	partCells: { TotemBaker.PartCellsEntry },
	isDirty: boolean,
}

export type RitualDraft = {
	id: string,
	label: string,
	enabled: boolean,
	weight: number,
	textureUri: string,
	glowColor: Color3,
	coreColor: Color3,
	scorchColor: Color3,
	brushRadiusUV: number,
	fullGrowSeconds: number,
	initialLitRatio: number,
	clearToleranceRatio: number,
	seedsUV: { Vector2 },
	gridSize: number,
	totalCells: number,
	seedCellIds: { number },
	cellMapB64: string,
	spreadMapB64: string,
	cells: { RitualBaker.SigilCell },
	microGridSize: number,
	microTotal: number,
	microSeedIds: { number },
	microMapB64: string,
	microCoordsB64: string,
	isDirty: boolean,
}

export type RitualWallInfo = {
	id: string,
	model: Model,
	surface: BasePart,
	cameraMarker: BasePart?,
}

export type PaintTableInfo = {
	tableModel: Model?,
	anchor: BasePart?,
	slotSpec: any?,
	applyToModel: ((Model) -> ())?,
	tablePose: CFrame,
	cameraCFrame: CFrame,
	cameraFov: number,
}

type SandboxModules = {
	gameCfg: any,
	totemCfg: any,
	maskData: any,
	bodyData: any,
	patternData: any,
	paintRotation: any,
	bodyMarkers: any,
}

local function SyncDraftSources(origRoot: Instance, clonedRoot: Instance): ()
	if origRoot:IsA("ModuleScript") and clonedRoot:IsA("ModuleScript") then
		local ok, draft = pcall(function(): string
			return ScriptEditorService:GetEditorSource(origRoot)
		end)
		if ok and typeof(draft) == "string" and clonedRoot.Source ~= draft then
			clonedRoot.Source = draft
		end
	end
	for _, child in origRoot:GetChildren() do
		local clonedChild = clonedRoot:FindFirstChild(child.Name)
		if clonedChild then
			SyncDraftSources(child, clonedChild)
		end
	end
end

-- 在独立临时 Folder 中拷贝并同步 ScriptEditor 草稿后执行 require，避免 Studio Edit 模式缓存脏值导致 nil 报错
local function LoadSandbox(): SandboxModules?
	local scripts = ReplicatedStorage:FindFirstChild("Scripts")
	local shared = if scripts then scripts:FindFirstChild("Shared") else nil
	if not shared then
		return nil
	end

	local bundle = Instance.new("Folder")
	bundle.Name = "__RuneStudioSandbox"
	local clonedByName: { [string]: ModuleScript } = {}
	for _, src in shared:GetChildren() do
		if src:IsA("ModuleScript") then
			local copy = src:Clone()
			SyncDraftSources(src, copy)
			copy.Parent = bundle
			clonedByName[src.Name] = copy
		end
	end

	local ok, result = pcall(function(): SandboxModules?
		local gameCfgMod = clonedByName["GameConfig"]
		local totemCfgMod = clonedByName["RuneTotemConfig"]
		local maskDataMod = clonedByName["RuneTotemMaskData"]
		local bodyDataMod = clonedByName["BodySurfaceData"]
		local patternDataMod = clonedByName["WallRitualPatternData"]
		local rotMod = clonedByName["PaintRotation"]
		local markersMod = clonedByName["BodyPlacementMarkers"]
		if not gameCfgMod or not totemCfgMod or not maskDataMod or not bodyDataMod or not patternDataMod then
			return nil
		end
		return {
			gameCfg = require(gameCfgMod) :: any,
			totemCfg = require(totemCfgMod) :: any,
			maskData = require(maskDataMod) :: any,
			bodyData = require(bodyDataMod) :: any,
			patternData = require(patternDataMod) :: any,
			paintRotation = if rotMod then require(rotMod) :: any else nil,
			bodyMarkers = if markersMod then require(markersMod) :: any else nil,
		}
	end)
	bundle:Destroy()
	if not ok then
		warn("[RuneStudio] 沙箱读取共享模块失败:", result)
		return nil
	end
	return result
end

function DataBridge.GetBodyParts(): { [string]: TotemBaker.PartSource }?
	local sb = LoadSandbox()
	if sb and sb.bodyData and typeof(sb.bodyData.Parts) == "table" then
		return sb.bodyData.Parts
	end
	return nil
end

function DataBridge.GetWhiteR15Template(): Model?
	local models = ReplicatedStorage:FindFirstChild("Models")
	local chars = if models then models:FindFirstChild("Characters") else nil
	if not chars then
		return nil
	end
	local white = chars:FindFirstChild("WhiteR15-People") or chars:FindFirstChild("WhiteR15")
	return if white and white:IsA("Model") then white else nil
end

function DataBridge.GetDefaultBrushRadius(): number
	local sb = LoadSandbox()
	if sb and sb.gameCfg and sb.gameCfg.Paint and sb.gameCfg.Paint.Brush then
		local r = sb.gameCfg.Paint.Brush.Radius
		if typeof(r) == "number" then
			return r
		end
	end
	return 0.42
end

function DataBridge.GetPaintTableInfo(): PaintTableInfo
	local district = workspace:FindFirstChild("NeonContractDistrict")
	local tableModel = if district then district:FindFirstChild("RuneBodyTable") else nil
	local anchor = if tableModel then tableModel:FindFirstChild("BodyPlacementAnchor") else nil
	local camMarker = if tableModel then tableModel:FindFirstChild("CameraMarker") else nil

	local pos = if anchor and anchor:IsA("BasePart") then anchor.Position else Vector3.new(0, 12, 0)
	local tablePose = CFrame.fromMatrix(pos, -Vector3.zAxis, Vector3.xAxis)
	local camCFrame = CFrame.lookAt(pos + Vector3.new(0, 6.2, 2.2), pos)
	local camFov = 45
	local slotSpec: any = nil
	local applyToModel: ((Model) -> ())? = nil

	local sb = LoadSandbox()
	if sb and sb.bodyMarkers and anchor and anchor:IsA("BasePart") then
		local specs = sb.bodyMarkers.ReadSlotSpecs(tableModel, anchor)
		slotSpec = specs[1]
		if slotSpec then
			tablePose = slotSpec.pose
			local markersMod = sb.bodyMarkers
			applyToModel = function(m: Model)
				markersMod.ApplyToModel(m, slotSpec, CFrame.identity, nil, 0)
			end
		end
	elseif sb and sb.paintRotation and typeof(sb.paintRotation.TablePose) == "function" then
		tablePose = sb.paintRotation.TablePose(pos)
	end

	if camMarker and camMarker:IsA("BasePart") then
		camCFrame = camMarker.CFrame
		local attrFov = camMarker:GetAttribute("FOV")
		if typeof(attrFov) == "number" then
			camFov = attrFov
		end
	elseif sb and sb.paintRotation and typeof(sb.paintRotation.CameraPose) == "function" then
		camCFrame = sb.paintRotation.CameraPose(pos, 1)
	end

	return {
		tableModel = if tableModel and tableModel:IsA("Model") then tableModel else nil,
		anchor = if anchor and anchor:IsA("BasePart") then anchor else nil,
		slotSpec = slotSpec,
		applyToModel = applyToModel,
		tablePose = tablePose,
		cameraCFrame = camCFrame,
		cameraFov = camFov,
	}
end

function DataBridge.GetRitualWalls(): { RitualWallInfo }
	local out: { RitualWallInfo } = {}
	local district = workspace:FindFirstChild("NeonContractDistrict")
	local markers = if district then district:FindFirstChild("HorrorMarkers") else nil
	local events = if markers then markers:FindFirstChild("Events") else nil
	local walls = if events then events:FindFirstChild("RitualWalls") else nil
	if not walls then
		return out
	end
	for _, child in walls:GetChildren() do
		if child:IsA("Model") then
			local surf = child:FindFirstChild("WallSurface")
			if surf and surf:IsA("BasePart") then
				local cam = child:FindFirstChild("CameraMarker")
				table.insert(out, {
					id = child.Name,
					model = child,
					surface = surf,
					cameraMarker = if cam and cam:IsA("BasePart") then cam else nil,
				})
			end
		end
	end
	table.sort(out, function(a, b): boolean
		return a.id < b.id
	end)
	return out
end

function DataBridge.LoadTotems(): (boolean, string, { TotemDraft })
	local sb = LoadSandbox()
	if not sb then
		return false, "DemonEye_01", {}
	end
	local totemCfg = sb.totemCfg
	local maskData = sb.maskData
	local gameCfg = sb.gameCfg

	local randomEnabled = if typeof(totemCfg.IsRandomEnabled) == "function"
		then totemCfg.IsRandomEnabled()
		else gameCfg.Paint.Rune.Totems.randomEnabled
	local defaultId = if typeof(totemCfg.GetDefaultId) == "function"
		then totemCfg.GetDefaultId()
		else gameCfg.Paint.Rune.Totems.defaultId
	local list = if typeof(totemCfg.GetAll) == "function"
		then totemCfg.GetAll()
		else gameCfg.Paint.Rune.Totems.entries

	local drafts: { TotemDraft } = {}
	for _, entry in list do
		local mask = maskData.Get(entry.id)
		local bitsB64 = if mask and mask.bits then Base64.Encode(mask.bits) else ""
		local partCells: { TotemBaker.PartCellsEntry } = {}
		if mask and mask.partCells then
			for _, p in mask.partCells do
				table.insert(partCells, {
					id = p.id,
					count = p.count,
					cells = table.clone(p.cells),
				})
			end
		end
		table.insert(drafts, {
			id = entry.id,
			enabled = entry.enabled,
			maskTextureUri = entry.maskTextureUri,
			sourceType = if entry.sourceType == "FrontProjection" then "FrontProjection" else "UVMask",
			completeThreshold = entry.completeThreshold,
			partMinCoverage = entry.partMinCoverage,
			brushColor = entry.brush.color,
			brushPulseIntensity = entry.brush.pulseIntensity,
			brushPulseSeconds = entry.brush.pulseSeconds,
			guideEnabled = entry.effects.guide.enabled,
			guideColor = entry.effects.guide.color,
			guideOpacity = entry.effects.guide.opacity,
			strokeFlashEnabled = entry.effects.strokeFlash.enabled,
			strokeFlashIntensity = entry.effects.strokeFlash.intensity,
			strokeFlashSeconds = entry.effects.strokeFlash.seconds,
			completionFlashEnabled = entry.effects.completionFlash.enabled,
			completionFlashIntensity = entry.effects.completionFlash.intensity,
			completionFlashSeconds = entry.effects.completionFlash.seconds,
			strokeSoundEnabled = entry.effects.strokeSound.enabled,
			strokeSoundName = entry.effects.strokeSound.name,
			completionSoundEnabled = entry.effects.completionSound.enabled,
			completionSoundName = entry.effects.completionSound.name,
			gridSize = if mask then mask.gridSize else 96,
			minX = if mask then mask.minX else -2.679624,
			maxX = if mask then mask.maxX else 2.679624,
			minY = if mask then mask.minY else -3.352837,
			maxY = if mask then mask.maxY else 2.006411,
			chestX = if mask then mask.chestX else 0,
			chestY = if mask then mask.chestY else 0.05,
			maxRadius = if mask then mask.maxRadius else 3.365522,
			totalCells = if mask then mask.totalCells else 0,
			bitsB64 = bitsB64,
			partCells = partCells,
			isDirty = false,
		})
	end
	return randomEnabled, defaultId, drafts
end

function DataBridge.LoadWallRituals(): (string, { RitualDraft })
	local sb = LoadSandbox()
	if not sb then
		return "wall-seal", {}
	end
	local patternData = sb.patternData
	local gameCfg = sb.gameCfg
	local wrCfg = if gameCfg and gameCfg.Horror then gameCfg.Horror.WallRitual else nil
	local defRadius = if wrCfg then wrCfg.BrushRadiusUV else 0.042
	local defGrow = if wrCfg then wrCfg.FullGrowSeconds else 60
	local defInit = if wrCfg then wrCfg.InitialLitRatio else 0.05
	local defTol = if wrCfg then wrCfg.ClearToleranceRatio else 0.015

	local drafts: { RitualDraft } = {}
	local defaultId = "wall-seal"
	local root = ReplicatedStorage:FindFirstChild("RuneStudioData")
	local wrFolder = if root then root:FindFirstChild("WallRituals") else nil
	local defAttr = if wrFolder then wrFolder:GetAttribute("DefaultId") else nil
	if typeof(defAttr) == "string" and defAttr ~= "" then
		defaultId = defAttr
	end

	for _, tpl in patternData.GetTemplates() do
		if not tpl.sigil then
			continue
		end
		local sigil = tpl.sigil
		local cells: { RitualBaker.SigilCell } = {}
		local seedsUV: { Vector2 } = {}
		local cellById: { [number]: { u: number, v: number } } = {}
		for _, c in sigil.Cells do
			table.insert(cells, {
				id = c.id,
				u = c.u,
				v = c.v,
				neighbors = table.clone(c.neighbors),
			})
			cellById[c.id] = { u = c.u, v = c.v }
		end
		for _, sid in sigil.SeedCellIds do
			local c = cellById[sid]
			if c then
				table.insert(seedsUV, Vector2.new(c.u, c.v))
			end
		end
		if #seedsUV == 0 then
			table.insert(seedsUV, Vector2.new(0.5, 0.1))
		end

		local visual = tpl.visual
		local tuning = tpl.tuning
		table.insert(drafts, {
			id = tpl.id,
			label = tpl.label,
			enabled = tpl.enabled ~= false,
			weight = tpl.weight or 10,
			textureUri = sigil.TextureUri,
			glowColor = if visual then visual.glowColor else Color3.fromRGB(232, 14, 18),
			coreColor = if visual then visual.coreColor else Color3.fromRGB(255, 220, 210),
			scorchColor = if visual then visual.scorchColor else Color3.fromRGB(10, 2, 4),
			brushRadiusUV = if tuning and tuning.brushRadiusUV then tuning.brushRadiusUV else defRadius,
			fullGrowSeconds = if tuning and tuning.fullGrowSeconds then tuning.fullGrowSeconds else defGrow,
			initialLitRatio = if tuning and tuning.initialLitRatio then tuning.initialLitRatio else defInit,
			clearToleranceRatio = if tuning and tuning.clearToleranceRatio then tuning.clearToleranceRatio else defTol,
			seedsUV = seedsUV,
			gridSize = sigil.GridSize,
			totalCells = sigil.TotalCells,
			seedCellIds = table.clone(sigil.SeedCellIds),
			cellMapB64 = Base64.Encode(sigil.CellMap),
			spreadMapB64 = Base64.Encode(sigil.SpreadMap),
			cells = cells,
			microGridSize = sigil.MicroGridSize,
			microTotal = sigil.MicroTotal,
			microSeedIds = table.clone(sigil.MicroSeedIds),
			microMapB64 = Base64.Encode(sigil.MicroMap),
			microCoordsB64 = Base64.Encode(sigil.MicroCoords),
			isDirty = false,
		})
	end
	return defaultId, drafts
end

local function EnsureFolder(parent: Instance, name: string): Folder
	local existing = parent:FindFirstChild(name)
	if existing and existing:IsA("Folder") then
		return existing
	end
	local f = Instance.new("Folder")
	f.Name = name
	f.Parent = parent
	return f
end

local function SetStringValue(parent: Instance, name: string, value: string): ()
	local sv = parent:FindFirstChild(name)
	if not sv or not sv:IsA("StringValue") then
		sv = Instance.new("StringValue")
		sv.Name = name
		sv.Parent = parent
	end
	(sv :: StringValue).Value = value
end

function DataBridge.SaveTotems(randomEnabled: boolean, defaultId: string, drafts: { TotemDraft }): ()
	ChangeHistoryService:SetWaypoint("RuneStudio Save Totems")
	local root = EnsureFolder(ReplicatedStorage, "RuneStudioData")
	root:SetAttribute("SchemaVersion", 1)
	local totemsFolder = EnsureFolder(root, "Totems")
	totemsFolder:SetAttribute("RandomEnabled", randomEnabled)
	totemsFolder:SetAttribute("DefaultId", defaultId)

	local keep: { [string]: boolean } = {}
	for _, d in drafts do
		keep[d.id] = true
		local folder = EnsureFolder(totemsFolder, d.id)
		folder:SetAttribute("Id", d.id)
		folder:SetAttribute("Enabled", d.enabled)
		folder:SetAttribute("MaskTextureUri", d.maskTextureUri)
		folder:SetAttribute("SourceType", d.sourceType)
		folder:SetAttribute("CompleteThreshold", d.completeThreshold)
		folder:SetAttribute("PartMinCoverage", d.partMinCoverage)
		folder:SetAttribute("BrushColor", d.brushColor)
		folder:SetAttribute("BrushPulseIntensity", d.brushPulseIntensity)
		folder:SetAttribute("BrushPulseSeconds", d.brushPulseSeconds)
		folder:SetAttribute("GuideEnabled", d.guideEnabled)
		folder:SetAttribute("GuideColor", d.guideColor)
		folder:SetAttribute("GuideOpacity", d.guideOpacity)
		folder:SetAttribute("StrokeFlashEnabled", d.strokeFlashEnabled)
		folder:SetAttribute("StrokeFlashIntensity", d.strokeFlashIntensity)
		folder:SetAttribute("StrokeFlashSeconds", d.strokeFlashSeconds)
		folder:SetAttribute("CompletionFlashEnabled", d.completionFlashEnabled)
		folder:SetAttribute("CompletionFlashIntensity", d.completionFlashIntensity)
		folder:SetAttribute("CompletionFlashSeconds", d.completionFlashSeconds)
		folder:SetAttribute("StrokeSoundEnabled", d.strokeSoundEnabled)
		folder:SetAttribute("StrokeSoundName", d.strokeSoundName)
		folder:SetAttribute("CompletionSoundEnabled", d.completionSoundEnabled)
		folder:SetAttribute("CompletionSoundName", d.completionSoundName)
		folder:SetAttribute("GridSize", d.gridSize)
		folder:SetAttribute("MinX", d.minX)
		folder:SetAttribute("MaxX", d.maxX)
		folder:SetAttribute("MinY", d.minY)
		folder:SetAttribute("MaxY", d.maxY)
		folder:SetAttribute("ChestX", d.chestX)
		folder:SetAttribute("ChestY", d.chestY)
		folder:SetAttribute("MaxRadius", d.maxRadius)
		folder:SetAttribute("TotalCells", d.totalCells)
		SetStringValue(folder, "MaskBitsB64", d.bitsB64)
		SetStringValue(folder, "PartCellsJson", HttpService:JSONEncode(d.partCells))
		d.isDirty = false
	end

	for _, child in totemsFolder:GetChildren() do
		if not keep[child.Name] then
			child:Destroy()
		end
	end
	ChangeHistoryService:SetWaypoint("RuneStudio Save Totems Done")
end

function DataBridge.SaveWallRituals(defaultId: string, drafts: { RitualDraft }): ()
	ChangeHistoryService:SetWaypoint("RuneStudio Save WallRituals")
	local root = EnsureFolder(ReplicatedStorage, "RuneStudioData")
	root:SetAttribute("SchemaVersion", 1)
	local wrFolder = EnsureFolder(root, "WallRituals")
	wrFolder:SetAttribute("DefaultId", defaultId)

	local keep: { [string]: boolean } = {}
	for _, d in drafts do
		keep[d.id] = true
		local folder = EnsureFolder(wrFolder, d.id)
		folder:SetAttribute("Id", d.id)
		folder:SetAttribute("Label", d.label)
		folder:SetAttribute("Enabled", d.enabled)
		folder:SetAttribute("Weight", d.weight)
		folder:SetAttribute("TextureUri", d.textureUri)
		folder:SetAttribute("GlowColor", d.glowColor)
		folder:SetAttribute("CoreColor", d.coreColor)
		folder:SetAttribute("ScorchColor", d.scorchColor)
		folder:SetAttribute("BrushRadiusUV", d.brushRadiusUV)
		folder:SetAttribute("FullGrowSeconds", d.fullGrowSeconds)
		folder:SetAttribute("InitialLitRatio", d.initialLitRatio)
		folder:SetAttribute("ClearToleranceRatio", d.clearToleranceRatio)
		folder:SetAttribute("GridSize", d.gridSize)
		folder:SetAttribute("TotalCells", d.totalCells)
		folder:SetAttribute("MicroGridSize", d.microGridSize)
		folder:SetAttribute("MicroTotal", d.microTotal)
		SetStringValue(folder, "SeedCellIdsJson", HttpService:JSONEncode(d.seedCellIds))
		SetStringValue(folder, "MicroSeedIdsJson", HttpService:JSONEncode(d.microSeedIds))
		SetStringValue(folder, "CellMapB64", d.cellMapB64)
		SetStringValue(folder, "SpreadMapB64", d.spreadMapB64)
		SetStringValue(folder, "CellsJson", HttpService:JSONEncode(d.cells))
		SetStringValue(folder, "MicroMapB64", d.microMapB64)
		SetStringValue(folder, "MicroCoordsB64", d.microCoordsB64)
		d.isDirty = false
	end

	for _, child in wrFolder:GetChildren() do
		if not keep[child.Name] then
			child:Destroy()
		end
	end
	ChangeHistoryService:SetWaypoint("RuneStudio Save WallRituals Done")
end

local function ColorToRgbText(c: Color3): string
	return string.format(
		"Color3.fromRGB(%d, %d, %d)",
		math.round(c.R * 255),
		math.round(c.G * 255),
		math.round(c.B * 255)
	)
end

function DataBridge.ExportTotemSnippet(d: TotemDraft): string
	local lines = {
		"-- GameConfig.Paint.Rune.Totems.entries 条目参考：",
		string.format(
			'MakeRuneTotemEntry("%s", "%s", %s, {',
			d.id,
			d.maskTextureUri,
			ColorToRgbText(d.brushColor)
		),
		string.format("\tenabled = %s,", tostring(d.enabled)),
		string.format('\tsourceType = "%s",', d.sourceType),
		string.format("\tcompleteThreshold = %.2f,", d.completeThreshold),
		string.format("\tpartMinCoverage = %.2f,", d.partMinCoverage),
		string.format("\tpulseIntensity = %.2f,", d.brushPulseIntensity),
		string.format("\tpulseSeconds = %.2f,", d.brushPulseSeconds),
		"})",
		"",
		"-- 完整 JSON 快照：",
		HttpService:JSONEncode({
			id = d.id,
			enabled = d.enabled,
			maskTextureUri = d.maskTextureUri,
			sourceType = d.sourceType,
			completeThreshold = d.completeThreshold,
			partMinCoverage = d.partMinCoverage,
			totalCells = d.totalCells,
			bitsB64 = d.bitsB64,
			partCells = d.partCells,
		}),
	}
	return table.concat(lines, "\n")
end

function DataBridge.ExportRitualSnippet(d: RitualDraft): string
	return HttpService:JSONEncode({
		id = d.id,
		label = d.label,
		enabled = d.enabled,
		weight = d.weight,
		textureUri = d.textureUri,
		brushRadiusUV = d.brushRadiusUV,
		fullGrowSeconds = d.fullGrowSeconds,
		initialLitRatio = d.initialLitRatio,
		clearToleranceRatio = d.clearToleranceRatio,
		gridSize = d.gridSize,
		totalCells = d.totalCells,
		microGridSize = d.microGridSize,
		microTotal = d.microTotal,
		seedCellIds = d.seedCellIds,
		microSeedIds = d.microSeedIds,
	})
end

return DataBridge
