-- 客户端画符控制器：管理画符视口进出、玩家隐藏、笔迹采样、旋转与 3D 笔刷协同
--!strict
local Players = game:GetService("Players")
local GuiService = game:GetService("GuiService")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local UserInputService = game:GetService("UserInputService")
local Shared = ReplicatedStorage:WaitForChild("Scripts"):WaitForChild("Shared")
local Config = require(Shared:WaitForChild("GameConfig"))
local ProfileRules = require(Shared:WaitForChild("PlayerProfileRules"))
local PersonalRules = require(Shared:WaitForChild("PersonalUpgradeRules"))
local Types = require(Shared:WaitForChild("GameTypes"))
local GameTexts = require(Shared.GameTexts)
local Sound = require(Shared:WaitForChild("GameSoundTool"))
local Rotation = require(Shared.PaintRotation)
local Surface = require(Shared.PaintSurface)
local Curve = require(Shared.CurvedSurface)
local MaskData = require(Shared.RuneTotemMaskData)
local TotemConfig = require(Shared.RuneTotemConfig)
local Net = require(Shared:WaitForChild("ProcessingNet"))
local Lifecycle = require(Shared:WaitForChild("LifecycleTool"))
local Physics = require(Shared.PhysicsConfig)
local UIManager = require(script.Parent.Parent.UIManager)
local GameScreenGuiManager = require(script.Parent.Parent.UIManager.GameScreenGuiManager)
local PaintView = require(script.Parent.Parent:WaitForChild("PaintView"))
local Presentation = require(script.Parent.Parent.BodyPresentation)
local WhiteBodies = require(script.Parent.Parent.WhiteBodyPresentationManager)
local PaintCamera = require(script.Parent.Parent.PaintCamera)
local PaintBrush = require(script.Parent.Parent.PaintBrushContact)
local PaintBrush3DView = require(script.Parent.Parent.PaintBrush3DView)
local PaintEffects2D = require(script.Parent.Parent.PaintEffects2D)
local VisualUpload = require(script.Parent.Parent.VisualUpload)
local ClientPreloadManager = require(script.Parent.Parent.ClientPreloadManager)

export type Env = {
	tableModel: Instance?,
	tablePlacement: BasePart,
	furnaceMouth: Attachment,
	tablePose: (slot: number?) -> CFrame,
}

export type Callbacks = {
	setText: (name: string, description: GameTexts.Description?) -> (),
	cancelHitFeedback: () -> (),
	held: () -> Types.ItemView?,
	samplePaint: (now: number) -> Vector2?,
	paint: (now: number, dt: number?) -> Vector2?,
	requestPaintEnd: () -> (),
}

local function ResolveLocalBrushStats(): (Config.PermanentBrushSkinConfig, number, number)
	local localPlayer = Players.LocalPlayer
	local skinId = if localPlayer then localPlayer:GetAttribute("Perm_BrushSkin") else nil
	local rawLevel = if localPlayer then localPlayer:GetAttribute("Upgrade_BrushSpeed") else nil
	local brushSpeedLevel = if typeof(rawLevel) == "number" then rawLevel else 0
	local rawRangeLevel = if localPlayer then localPlayer:GetAttribute("Upgrade_runeRange") else nil
	if typeof(rawRangeLevel) ~= "number" and localPlayer and localPlayer.Character then
		rawRangeLevel = localPlayer.Character:GetAttribute("Upgrade_runeRange")
	end
	local rangeLevel = if typeof(rawRangeLevel) == "number" then rawRangeLevel else 1
	local rangeMult = PersonalRules.GetRuneRangeMultiplier(rangeLevel)
	local cfg = ProfileRules.GetBrushSkinConfig(skinId)
	local radius = ProfileRules.ComputePaintRadius(skinId, rangeMult)
	local speedMult = ProfileRules.ComputePaintSpeedMultiplier(skinId, brushSpeedLevel)
	return cfg, radius, speedMult
end

-- 将原始指针坐标向上偏移一个绘画圆屏幕投影半径，使指针贴合绘画圆最下沿（6 点钟位置）
local function OffsetPointerToBrushCenter(state: PaintState, env: Env, rawPointer: Vector2, brushRadiusOverride: number?): Vector2
	local geometry = state.presentation.geometry
	local referenceWorld = if geometry
		then env.tablePose():PointToWorldSpace(geometry.center)
		else env.tablePlacement.Position
	local resolvedRadius: number
	if brushRadiusOverride then
		resolvedRadius = brushRadiusOverride
	else
		local _, r = ResolveLocalBrushStats()
		resolvedRadius = r
	end
	local radiusPx = PaintEffects2D.ComputeRangeRingScreenRadius(referenceWorld, resolvedRadius)
	return Vector2.new(rawPointer.X, rawPointer.Y - radiusPx)
end

export type PaintState = {
	ui: GameScreenGuiManager.Manager,
	view: PaintView.View,
	presentation: Presentation.Presentation,
	paintCamera: PaintCamera.Controller,
	visualUpload: VisualUpload.Upload,
	visualClosing: boolean,
	paintReadyAt: number?,
	bodies: WhiteBodies.Manager,
	items: { [string]: Types.ItemView },
	paintId: string?,
	paintBatch: { string }?,
	session: string?,
	drawing: boolean,
	finishPaint: boolean,
	touch: InputObject?,
	pointer: Vector2?,
	drawPointer: Vector2?,
	lastDrawStepAt: number?,
	pointerOrigin: Vector2?,
	hardwareOrigin: Vector2?,
	rotationAnchor: Vector2?,
	brushFrame: PaintBrush.Frame?,
	pendingCoverage: Types.Request?,
	paintSamples: { Types.Sample },
	localCovered: { [string]: boolean }?,
	localTotemCovered: { [number]: boolean }?,
	localTotemCoveredCount: number,
	localTotemDesynced: boolean?,
	localProgress: number,
	localArea: number,
	localTotalArea: number,
	paintTotemId: string?,
	paintAssist: Types.PaintAssist?,
	paintAssistChangedAt: number?,
	paintAssistVisible: boolean?,
	paintAssistIndex: number?,
	paintAssistCoverage: number?,
	visualGesture: number,
	orientation: CFrame,
	sentOrientation: CFrame,
	paintFlipped: boolean,
	lastPaint: number,
	paintSequence: number,
	angularSpeed: number,
	nearTable: boolean,
	lastHint: number,
	messageEnds: number,
	lastPaintSound: number,
	touchGuiEnabled: boolean?,
	hiddenPlayerParts: { [Instance]: boolean }?,
	hidePlayersScope: Lifecycle.Lifecycle?,
	ignoreMouseMove: boolean,
	catchHardwareOrigin: boolean,
	completeFlash: { id: string, started: number, batch: { string }?, duration: number, intensity: number }?,
	completeRitualEnds: number?,
	ritualPlayed: boolean?,
	ritualSession: string?,
	sigilFlash: { started: number, duration: number, entries: { { inst: Instance, prop: string, base: any } } }?,
	brush3D: PaintBrush3DView.Controller?,
	remoteBrush3D: PaintBrush3DView.Controller?,
	brushNetSentAt: number,
	brushNetVisible: boolean,
	brushNetPressed: boolean,
	pendingBrushGlow: boolean,
	completedPaintRegions: { [string]: boolean }?,
	completedPaintRegionCount: number?,
	visibleRegionMask: { model: Model, totemId: string, origin: Vector3, byPartId: { [string]: MaskData.PartCells } }?,
}

local PaintRegions: { { id: string, checkParts: { string }, visualParts: { string } } } = {
	{ id = "Torso", checkParts = { "UpperTorso", "LowerTorso" }, visualParts = { "UpperTorso", "LowerTorso" } },
	{ id = "LeftArm", checkParts = { "LeftUpperArm", "LeftLowerArm" }, visualParts = { "LeftUpperArm", "LeftLowerArm", "LeftHand" } },
	{ id = "RightArm", checkParts = { "RightUpperArm", "RightLowerArm" }, visualParts = { "RightUpperArm", "RightLowerArm", "RightHand" } },
	{ id = "LeftLeg", checkParts = { "LeftUpperLeg", "LeftLowerLeg" }, visualParts = { "LeftUpperLeg", "LeftLowerLeg", "LeftFoot" } },
	{ id = "RightLeg", checkParts = { "RightUpperLeg", "RightLowerLeg" }, visualParts = { "RightUpperLeg", "RightLowerLeg", "RightFoot" } },
}

local function CellRestCenter(mask: MaskData.TotemMask, cell: number): (number, number)
	local x = mask.minX + ((cell % mask.gridSize + 0.5) / mask.gridSize) * (mask.maxX - mask.minX)
	local y = mask.maxY - ((math.floor(cell / mask.gridSize) + 0.5) / mask.gridSize) * (mask.maxY - mask.minY)
	return x, y
end

local function ResolveVisibleRegionPartCells(
	state: PaintState,
	model: Model,
	mask: MaskData.TotemMask,
	cameraOrigin: Vector3?
): { [string]: MaskData.PartCells }
	local partCells = mask.partCells
	if not partCells or #partCells == 0 then
		return {}
	end
	if Config.Paint.Flip.RotationEnabled or Config.Paint.Flip.PhysicsEnabled or not cameraOrigin then
		local raw: { [string]: MaskData.PartCells } = {}
		for _, entry in partCells do
			raw[entry.id] = entry
		end
		return raw
	end
	local cached = state.visibleRegionMask
	if cached and cached.model == model and cached.totemId == mask.id and (cached.origin - cameraOrigin).Magnitude <= 0.05 then
		return cached.byPartId
	end
	local mesh = Curve.BodyMesh(model)
	local front = if Curve.FlatSide(model, false) == 1 then 1 else -1
	local byPartId: { [string]: MaskData.PartCells } = {}
	for _, entry in partCells do
		local part = model:FindFirstChild(entry.id)
		if not part or not part:IsA("BasePart") or not Curve.IsPart(part) then
			byPartId[entry.id] = entry
			continue
		end
		local offset = Curve.ToModelRest(part.Name, Vector3.zero)
		local scale = Curve.RestScale(part)
		local visibleCells: { number } = {}
		for _, cell in entry.cells do
			local x, y = CellRestCenter(mask, cell)
			local start = Vector3.new((x - offset.X) / scale.X, (y - offset.Y) / scale.Y, front * part.Size.Z)
			local contact = Curve.Intersect(part, start, -front * Vector3.zAxis, part.Size.Z * 2)
			if contact then
				local ray = part.CFrame:PointToWorldSpace(Curve.Point(part, contact)) - cameraOrigin
				if ray.Magnitude > 0.015 then
					local hit = Curve.FirstHit(mesh, cameraOrigin, ray.Unit, ray.Magnitude - 0.015)
					if hit and hit.part ~= entry.id then
						continue
					end
				end
			end
			table.insert(visibleCells, cell)
		end
		if #visibleCells > 0 then
			byPartId[entry.id] = { id = entry.id, count = #visibleCells, cells = visibleCells }
		else
			byPartId[entry.id] = entry
		end
	end
	state.visibleRegionMask = {
		model = model,
		totemId = mask.id,
		origin = cameraOrigin,
		byPartId = byPartId,
	}
	return byPartId
end

local function CheckAndTriggerRegionCompletions(
	state: PaintState,
	id: string,
	model: Model,
	mask: MaskData.TotemMask,
	totem: Config.RuneTotemEntry,
	rawProgress: number,
	cameraOrigin: Vector3?
): ()
	local regCfg = Config.Paint.Rune.RegionComplete
	local covered = state.localTotemCovered
	if not regCfg.Enabled or not covered or rawProgress >= 1 then
		return
	end
	local byPartId = ResolveVisibleRegionPartCells(state, model, mask, cameraOrigin)
	if next(byPartId) == nil then
		return
	end
	local completed = state.completedPaintRegions or {}
	state.completedPaintRegions = completed
	local completedCount = state.completedPaintRegionCount or 0
	local minRatio = math.clamp(totem.partMinCoverage, 0, 1)
	local viewAny = state.view :: any
	for _, region in PaintRegions do
		if completed[region.id] then
			continue
		end
		local hasValidPart = false
		local allSatisfied = true
		for _, partName in region.checkParts do
			local entry = byPartId[partName]
			if entry and entry.count > 0 then
				hasValidPart = true
				local required = math.max(1, math.ceil(entry.count * minRatio))
				local hits = 0
				for _, idx in entry.cells do
					if covered[idx] then
						hits += 1
					end
				end
				if hits < required then
					allSatisfied = false
					break
				end
			end
		end
		if hasValidPart and allSatisfied then
			completed[region.id] = true
			completedCount += 1
			if viewAny and viewAny.TriggerRegionComplete then
				viewAny:TriggerRegionComplete(id, region.visualParts)
				local body = state.presentation :: any
				if body and body.StartTremor and rawProgress < 0.92 then
					body:StartTremor(0.11, Config.Paint.Rune.CompleteTremorAmplitude * 0.42)
				end
			end
			if regCfg.SoundName ~= "" then
				local handle = Sound.PlayHandle(regCfg.SoundName, nil, regCfg.SoundVolumeMultiplier)
				local setTuning = if handle then handle.SetTuning else nil
				if handle and setTuning then
					local pitch = regCfg.SoundPitchBase + (completedCount - 1) * regCfg.SoundPitchStep
					setTuning(handle, pitch, regCfg.SoundVolumeMultiplier)
				end
			end
		end
	end
	state.completedPaintRegionCount = completedCount
end

local ClientPaintController = {}
local player = Players.LocalPlayer

local function ActivePaintTarget(): number
	local flatTarget: number? = (Config :: any).Paint.Brush.FlatTarget
	return if Config.Paint.Flip.RotationEnabled then Config.Paint.Brush.Target else (flatTarget or Config.Paint.Brush.Target)
end

local function SetHiddenTransparency(instance: Instance, modifier: number): ()
	if instance:IsA("BasePart") or instance:IsA("Decal") then
		local target = instance :: any
		if target.LocalTransparencyModifier ~= modifier then
			target.LocalTransparencyModifier = modifier
		end
	end
end

local function SetCharacterVisibility(character: Model, modifier: number, hidden: { [Instance]: boolean }): ()
	for _, descendant in character:GetDescendants() do
		if descendant:IsA("BasePart") or descendant:IsA("Decal") then
			SetHiddenTransparency(descendant, modifier)
			hidden[descendant] = true
		end
	end
end

local function HideCharacterForPaint(scope: Lifecycle.Lifecycle, character: Model, hidden: { [Instance]: boolean }): ()
	SetCharacterVisibility(character, 1, hidden)
	scope:Connect(character.DescendantAdded:Connect(function(descendant: Instance): ()
		if descendant:IsA("BasePart") or descendant:IsA("Decal") then
			SetHiddenTransparency(descendant, 1)
			hidden[descendant] = true
		end
	end))
end

local function HidePlayersForPaint(state: PaintState): ()
	ClientPaintController.RestoreHiddenPlayers(state)
	if not Players or not Players.GetPlayers then
		return
	end
	local hidden: { [Instance]: boolean } = state.hiddenPlayerParts or {}
	state.hiddenPlayerParts = hidden
	local hideScope = Lifecycle.new()
	state.hidePlayersScope = hideScope

	local function WatchPlayer(targetPlayer: Player): ()
		if targetPlayer.Character then
			HideCharacterForPaint(hideScope, targetPlayer.Character, hidden)
		end
		hideScope:Connect(targetPlayer.CharacterAdded:Connect(function(character: Model): ()
			HideCharacterForPaint(hideScope, character, hidden)
		end))
	end

	for _, targetPlayer in Players:GetPlayers() do
		WatchPlayer(targetPlayer)
	end
	hideScope:Connect(workspace.ChildAdded:Connect(function(child: Instance): ()
		if child:IsA("Model") then
			local addedPlayer = Players:GetPlayerFromCharacter(child)
			if addedPlayer then
				HideCharacterForPaint(hideScope, child, hidden)
			end
		end
	end))
end

local function SetBatchFlash(view: PaintView.View, id: string, batch: { string }?, brightness: number?): ()
	if brightness then
		view:SetSacrifice(id, brightness, 0)
		for _, follower in ipairs(batch or {}) do
			view:SetSacrifice(follower, brightness, 0)
		end
	else
		view:ClearSacrifice(id)
		for _, follower in ipairs(batch or {}) do
			view:ClearSacrifice(follower)
		end
	end
end

local function FlashCompletion(state: PaintState, id: string, batch: { string }?, effect: Config.RuneTotemFlashEffect): ()
	local previous = state.completeFlash
	if previous then
		SetBatchFlash(state.view, previous.id, previous.batch, nil)
	end
	local intensity = math.clamp(effect.intensity, 0, 1)
	state.completeFlash = { id = id, batch = batch, started = os.clock(), duration = math.max(effect.seconds, 0.05), intensity = intensity }
	SetBatchFlash(state.view, id, batch, intensity)
end

local function StartTableSigilFlash(state: PaintState, env: Env): ()
	ClientPaintController.RestoreTableSigilFlash(state)
	local tbl: Instance? = env.tableModel
	if not tbl then
		return
	end
	local entries: { { inst: Instance, prop: string, base: any } } = {}
	local lightPart = tbl:FindFirstChild("WorkAreaLight")
	if lightPart then
		for _, desc in lightPart:GetDescendants() do
			if desc:IsA("PointLight") then
				local base = desc.Brightness
				table.insert(entries, { inst = desc :: Instance, prop = "Brightness", base = base })
				desc.Brightness = math.max(base * 2.8, base + 1.8)
			end
		end
	end
	local visualFolder = tbl:FindFirstChild("Visual")
	if visualFolder then
		for _, desc in visualFolder:GetDescendants() do
			if desc:IsA("BasePart") and desc.Material == Enum.Material.Neon then
				local base = desc.Color
				table.insert(entries, { inst = desc :: Instance, prop = "Color", base = base })
				desc.Color = base:Lerp(Config.Paint.Rune.CoreColor, 0.75)
			end
		end
	end
	if #entries > 0 then
		state.sigilFlash = {
			started = os.clock(),
			duration = math.max(Config.Paint.Rune.CompleteSigilSeconds, 0.1),
			entries = entries,
		}
	end
end

local function FlushLocalBrushHide(state: PaintState): ()
	PaintEffects2D.HideRangeRing("Paint")
	if state.brush3D then
		state.brush3D:Hide()
	end
	if state.brushNetVisible and state.session then
		Net.FireRequest({
			action = "PaintBrush",
			session = state.session,
			brushVisible = false,
		})
	end
	state.brushNetVisible = false
	state.brushNetPressed = false
	state.pendingBrushGlow = false
end

local function ResolveBrushAttachment(state: PaintState, env: Env, pointer: Vector2): (Vector3?, Vector3?, boolean)
	local id = state.paintId
	local camera = workspace.CurrentCamera
	local display = state.presentation
	local model, geometry = display.model, display.geometry
	if not id or not camera or not model or not geometry or state.bodies:GetPaintModel(id) ~= model then
		return nil, nil, false
	end

	local basePose = env.tablePose()
	local resolver = PaintBrush.Resolver(model, camera, basePose, geometry, display.orientation)
	local tipWorld: Vector3? = nil
	local onBody = false
	local frame = state.brushFrame
	if frame and frame.orientation == display.orientation and (frame.pointer - pointer).Magnitude < 1e-3 and frame.contact and frame.contact.worldPoint then
		tipWorld = frame.contact.worldPoint
		onBody = true
	else
		local contact = resolver.cast(display.orientation, pointer)
		if contact and contact.worldPoint then
			tipWorld = contact.worldPoint
			onBody = true
		elseif resolver.ellipsoidPoint then
			local _, clampedWorld = resolver.ellipsoidPoint(display.orientation, pointer)
			tipWorld = clampedWorld
			onBody = false
		end
	end
	if not tipWorld then
		return nil, nil, false
	end

	local camPos = camera.CFrame.Position
	local toCamRaw = camPos - tipWorld
	local toCam = if toCamRaw.Magnitude > 1e-4 then toCamRaw.Unit else Vector3.yAxis

	local rayParams = RaycastParams.new()
	rayParams.FilterType = Enum.RaycastFilterType.Include
	rayParams.FilterDescendantsInstances = { model }
	local hit = workspace:Raycast(tipWorld + toCam * 0.45, -toCam * 0.9, rayParams)
	local normal: Vector3
	if hit and hit.Normal.Magnitude > 1e-4 then
		normal = hit.Normal.Unit
	else
		local pivot = resolver.pivotWorld or model:GetPivot().Position
		local outward = tipWorld - pivot
		normal = if outward.Magnitude > 1e-4 then outward.Unit else toCam
	end
	local camDot = normal:Dot(toCam)
	if camDot < 0.2 then
		normal = (normal + toCam * (0.25 - camDot))
		normal = if normal.Magnitude > 1e-4 then normal.Unit else toCam
	end
	return tipWorld, normal, onBody
end

local function PaintControl(anchor: Vector2, pointer: Vector2, viewport: Vector2): Vector2
	return Rotation.Velocity(pointer - anchor, viewport)
end

-- 松手后笔尖是指针原点。系统光标不能搬到喷口，之后只累加硬件鼠标位移。
local function PointerFromHardware(state: PaintState, hardware: Vector2): Vector2
	local origin, hardwareOrigin = state.pointerOrigin, state.hardwareOrigin
	if origin and hardwareOrigin then
		return origin + (hardware - hardwareOrigin)
	end
	return hardware
end

local function HardwareFromPointer(state: PaintState): Vector2?
	local pointer = state.pointer
	if not pointer then
		return nil
	end
	local origin, hardwareOrigin = state.pointerOrigin, state.hardwareOrigin
	if origin and hardwareOrigin then
		return hardwareOrigin + (pointer - origin)
	end
	return pointer
end

local function SnapPointerToBrush(state: PaintState, hardware: Vector2): ()
	local frame = state.brushFrame
	local tip = if frame then frame.tip else state.pointer
	if not tip then
		return
	end
	state.pointer = tip
	state.pointerOrigin = tip
	state.hardwareOrigin = hardware
end

-- 输入事件里的坐标比 GetMouseLocation 少一个顶栏高度。喷口使用前者。
local function ReadMouse(): Vector2?
	local ok, value = pcall(function(): Vector2
		return UserInputService:GetMouseLocation()
	end)
	if ok and typeof(value) == "Vector2" then
		return value
	end
	return nil
end

local function ReadInset(): Vector2
	local ok, value = pcall(function(): Vector2
		return GuiService:GetGuiInset()
	end)
	if ok and typeof(value) == "Vector2" then
		return value
	end
	return Vector2.zero
end

local function HardwareNow(fallback: Vector2): Vector2
	local mouse = ReadMouse()
	if not mouse then
		return fallback
	end
	return mouse - ReadInset()
end

-- 把系统光标移到喷口。成功时后续输入会从笔尖发出，不再保留拖拽偏移。
local function WarpMouseToTip(state: PaintState, tip: Vector2): boolean
	local target = tip + ReadInset()
	state.ignoreMouseMove = true
	local sent = pcall(function()
		local virtual = UserInputService:CreateVirtualInput()
		if virtual == nil then
			error("VirtualInput unavailable")
		end
		(virtual :: any):SendMousePosition(target)
	end)
	local after = ReadMouse()
	local arrived = sent and after ~= nil and (after - target).Magnitude <= 8
	if arrived then
		return true
	end
	state.ignoreMouseMove = false
	return false
end

-- 在入队上报前按客户端本地已覆盖集合去重，并返回本帧新增覆盖面积供客户端即时推进进度条。
local function FilterNewCoverageSamples(
	state: PaintState,
	model: Model,
	samples: { Types.Sample },
	basePose: CFrame?,
	geometry: Rotation.Geometry?,
	displayedOrientation: CFrame?,
	cameraOrigin: Vector3?,
	flatSide: number?,
	brushRadiusOverride: number?
): ({ Types.Sample }, number)
	if typeof(model) ~= "Instance" then
		return samples, 0
	end
	local brushRadius = brushRadiusOverride or Config.Paint.Brush.Radius
	if model:GetAttribute("SurfaceVersion") == Curve.Version then
		local totemCovered: { [number]: boolean } = state.localTotemCovered or {}
		state.localTotemCovered = totemCovered
		local mask = MaskData.Get(state.paintTotemId)
		local filtered: { Types.Sample } = {}
		local totalAdded = 0
		local lastResentPart: string? = nil
		local lastResentX: number? = nil
		local lastResentY: number? = nil
		local minResentDistSq = (brushRadius * 0.5) ^ 2
		for _, sample in samples do
			local part = model:FindFirstChild(sample.part)
			if not part or not part:IsA("BasePart") or not Surface.IsBody(part) or not Curve.Valid(part, sample) then
				continue
			end
			local tri = Curve.Geometry(part).triangles[sample.triangle :: number]
			if not tri or not tri.allowed then
				continue
			end
			if flatSide ~= nil and Curve.FlatSideDot(tri.normal, flatSide) < Curve.FlatCoverageMinDot then
				continue
			end
			local localPoint = Curve.Point(part, sample)
			local restPoint = Curve.PaintRestPoint(part, localPoint)
			local rx, ry = restPoint.X, restPoint.Y
			local added = MaskData.StampCircle(mask, rx, ry, brushRadius, totemCovered, Curve.RestScale(part), part.Name)
			totalAdded += added
			if added > 0 then
				table.insert(filtered, sample)
				lastResentPart, lastResentX, lastResentY = sample.part, rx, ry
			elseif state.localTotemDesynced == true then
				-- 服务端落后脱节时放行重涂样本上报（按间距节流），但不计入 totalAdded 以免虚增本地进度。
				local allowResend = lastResentPart ~= sample.part or lastResentX == nil or lastResentY == nil
				if not allowResend then
					local dx = rx - (lastResentX :: number)
					local dy = ry - (lastResentY :: number)
					allowResend = dx * dx + dy * dy >= minResentDistSq
				end
				if allowResend then
					table.insert(filtered, sample)
					lastResentPart, lastResentX, lastResentY = sample.part, rx, ry
				end
			end
		end
		return filtered, totalAdded
	end
	local covered: { [string]: boolean } = state.localCovered or {}
	state.localCovered = covered
	local filtered: { Types.Sample } = {}
	local totalAdded = 0
	local previous: Types.Sample? = nil
	local lastQueued: Types.Sample? = nil
	local displayedFrame = if basePose and geometry and displayedOrientation
		then Rotation.Pose(basePose, geometry, displayedOrientation)
		else nil
	local pivotAtDisplayed = if displayedFrame
		then displayedFrame:PointToWorldSpace(if geometry and geometry.center then geometry.center else Vector3.zero)
		else nil
	local cachedSliceOrientation: CFrame? = nil
	local cachedToCamera: Vector3? = nil
	for _, sample in samples do
		if sample.breakBefore then
			previous = nil
		end
		local part = model:FindFirstChild(sample.part)
		if not part or not part:IsA("BasePart") or not Surface.IsBody(part) or not Surface.IsPaintSample(part, sample) then
			table.insert(filtered, sample)
			previous = nil
			lastQueued = sample
			continue
		end
		local curved = Curve.IsPart(part)
		if curved and sample.slice and displayedFrame and pivotAtDisplayed and basePose and geometry and cameraOrigin then
			local sampledOrientation = (sample.orientation or displayedOrientation or CFrame.identity).Rotation
			if sampledOrientation ~= cachedSliceOrientation or not cachedToCamera then
				local sampledFrame = Rotation.Pose(basePose, geometry, sampledOrientation)
				local rayOrigin = displayedFrame:PointToWorldSpace(sampledFrame:PointToObjectSpace(cameraOrigin))
				local toCameraVec = rayOrigin - pivotAtDisplayed
				cachedToCamera = if toCameraVec.Magnitude > 0.001 then toCameraVec.Unit else Vector3.yAxis
				cachedSliceOrientation = sampledOrientation
			end
			local worldPoint = part.CFrame:PointToWorldSpace(Curve.Point(part, sample))
			if (worldPoint - pivotAtDisplayed):Dot(cachedToCamera :: Vector3) < Config.Paint.Brush.SliceHemisphereMinDot then
				previous = nil
				continue
			end
		end
		local ink = sample
		if curved and sample.packedInk then
			ink = table.clone(sample)
			ink.u, ink.v = Curve.InkCenter(sample.u, sample.v)
		end
		local _, added = Surface.Stamp(part, ink, covered, flatSide, brushRadius)
		local sampleDistance: number? = nil
		if previous and not previous.packedInk and not sample.packedInk and previous.part == sample.part and previous.face == sample.face then
			if curved then
				local start = Curve.Point(part, previous)
				local finish = Curve.Point(part, sample)
				local distance = (finish - start).Magnitude
				sampleDistance = distance
				if distance < brushRadius * 3 then
					local steps = math.ceil(distance / (brushRadius * 0.5))
					for index = 1, steps - 1 do
						local intermediate = Curve.ProjectLocal(part, start:Lerp(finish, index / steps))
						local _, segArea = Surface.Stamp(part, intermediate, covered, flatSide, brushRadius)
						added += segArea
					end
				end
			else
				local dimensions = Surface.Dimensions(part.Size, sample.face)
				local distance = Vector2.new((sample.u - previous.u) * dimensions.X, (sample.v - previous.v) * dimensions.Y).Magnitude
				sampleDistance = distance
				if distance < brushRadius * 3 then
					local steps = math.ceil(distance / (brushRadius * 0.5))
					for index = 1, steps - 1 do
						local alpha = index / steps
						local _, segArea = Surface.Stamp(part, {
							part = sample.part,
							face = sample.face,
							u = previous.u + (sample.u - previous.u) * alpha,
							v = previous.v + (sample.v - previous.v) * alpha,
						}, covered, flatSide, brushRadius)
						added += segArea
					end
				end
			end
		end
		if added > 0 then
			totalAdded += added
			if previous and not sample.breakBefore and previous.part == sample.part and previous.face == sample.face and previous ~= lastQueued then
				local skipAnchor = not Config.Paint.Flip.RotationEnabled and sampleDistance ~= nil and sampleDistance < brushRadius * 1.25
				if not skipAnchor then
					local anchor = table.clone(previous)
					anchor.breakBefore = true
					table.insert(filtered, anchor)
				end
			end
			table.insert(filtered, sample)
			lastQueued = sample
		end
		previous = sample
	end
	return filtered, totalAdded
end

local function PlayStrokeEffect(state: PaintState, effect: Config.RuneTotemEffects, now: number): ()
	local sound = effect.strokeSound
	if sound.enabled and now - state.lastPaintSound >= 0.12 then
		state.lastPaintSound = now
		Sound.Play(sound.name)
	end
end

local function MakeUncoveredRuneProbe(state: PaintState, env: Env, camera: Camera, brushRadiusOverride: number?): ((Vector2) -> boolean)?
	local id = state.paintId
	local display = state.presentation
	local model, geometry = display.model, display.geometry
	if not id or not model or not geometry or state.bodies:GetPaintModel(id) ~= model then
		return nil
	end
	local brushRadius = brushRadiusOverride or Config.Paint.Brush.Radius
	local basePose = env.tablePose()
	local orientation = display.orientation
	local resolver = PaintBrush.Resolver(model, camera, basePose, geometry, orientation, brushRadius)
	if typeof(model) == "Instance" and model:GetAttribute("SurfaceVersion") == Curve.Version then
		local mask = MaskData.Get(state.paintTotemId)
		local covered = state.localTotemCovered
		return function(screenPoint: Vector2): boolean
			local hit = resolver.cast(orientation, screenPoint)
			if not hit then
				return false
			end
			local part = model:FindFirstChild(hit.sample.part)
			if not part or not part:IsA("BasePart") or not Surface.IsBody(part) or not Curve.Valid(part, hit.sample) then
				return false
			end
			local tri = Curve.Geometry(part).triangles[hit.sample.triangle :: number]
			if not tri or not tri.allowed then
				return false
			end
			local restPoint = Curve.PaintRestPoint(part, Curve.Point(part, hit.sample))
			return MaskData.HasAnyUncoveredCell(mask, restPoint.X, restPoint.Y, brushRadius, covered, Curve.RestScale(part), part.Name)
		end
	end
	if typeof(model) ~= "Instance" then
		local covered = state.localCovered
		return function(screenPoint: Vector2): boolean
			local hit = resolver.cast(orientation, screenPoint)
			if not hit then
				return false
			end
			if covered then
				local key = string.format("%s:%d:%.3f:%.3f", hit.sample.part, hit.sample.face, hit.sample.u, hit.sample.v)
				if covered[key] then
					return false
				end
			end
			return true
		end
	end
	local covered = state.localCovered
	local flatSide: number? = if Config.Paint.Flip.RotationEnabled then nil else Curve.FlatSide(model, false)
	return function(screenPoint: Vector2): boolean
		local hit = resolver.cast(orientation, screenPoint)
		if not hit then
			return false
		end
		return PaintBrush.HasUncoveredSample(model, hit.sample, flatSide, covered, brushRadius)
	end
end

function ClientPaintController.SyncLocalProgressFromServer(state: PaintState, progress: number, _flipped: boolean?): ()
	local clamped = math.clamp(progress, 0, 1)
	local previous = state.localProgress or 0
	local inFlight = state.pendingCoverage ~= nil or #state.paintSamples > 0
	if not inFlight then
		if clamped < previous - 0.02 then
			state.localTotemDesynced = true
		elseif clamped >= 0.99 or clamped >= previous then
			state.localTotemDesynced = false
		end
		state.localProgress = clamped
		if state.paintAssist and state.paintAssist.coveredCount < (state.localTotemCoveredCount or 0) then
			state.localTotemCoveredCount = state.paintAssist.coveredCount
			state.localTotemDesynced = true
		end
		if (state.localTotalArea or 0) > 0 then
			local targetArea = math.max(state.localTotalArea * ActivePaintTarget(), 0.001)
			state.localArea = if clamped >= 1 then math.max(state.localArea or 0, targetArea) else clamped * targetArea
		end
		return
	end
	if clamped >= 1 then
		state.localProgress = 1
		state.localTotemDesynced = false
	elseif clamped > previous then
		state.localProgress = clamped
	end
	if (state.localTotalArea or 0) > 0 then
		local targetArea = math.max(state.localTotalArea * ActivePaintTarget(), 0.001)
		if clamped >= 1 then
			state.localArea = math.max(state.localArea or 0, targetArea)
		elseif clamped > 0 then
			state.localArea = math.max(state.localArea or 0, clamped * targetArea)
		end
	end
end

function ClientPaintController.RestoreHiddenPlayers(state: PaintState): ()
	if state.hidePlayersScope then
		state.hidePlayersScope:Destroy()
		state.hidePlayersScope = nil
	end
	local hidden = state.hiddenPlayerParts
	if hidden then
		for instance in hidden do
			SetHiddenTransparency(instance, 0)
		end
		table.clear(hidden)
	end
end

function ClientPaintController.SnapshotBatch(items: { [string]: Types.ItemView }): { string }
	local ids = {}
	for id, item in items do
		if item.paintSlot then
			table.insert(ids, id)
		end
	end
	return ids
end

function ClientPaintController.RestoreTableSigilFlash(state: PaintState): ()
	local flash = state.sigilFlash
	if not flash then
		return
	end
	for _, entry in flash.entries do
		pcall(function()
			(entry.inst :: any)[entry.prop] = entry.base
		end)
	end
	state.sigilFlash = nil
end

local function CancelVision(state: PaintState)
	local view = state.view :: any
	if view and view.CancelRitual then view:CancelRitual() end
end

function ClientPaintController.ClearRitualVisuals(state: PaintState): ()
	CancelVision(state)
	if state.completeFlash then
		SetBatchFlash(state.view, state.completeFlash.id, state.completeFlash.batch, nil)
		state.completeFlash = nil
	end
	ClientPaintController.RestoreTableSigilFlash(state)
end

function ClientPaintController.TriggerCompletionRitual(
	state: PaintState,
	env: Env,
	id: string,
	batch: { string }?,
	isOperator: boolean,
	totemId: string?
): ()
	local effects = TotemConfig.Get(totemId).effects
	local full: boolean? = nil
	if isOperator then
		if state.session and state.ritualSession == state.session then return end
		state.ritualSession = state.session
		full = not state.ritualPlayed
		state.ritualPlayed = true
	end
	local flash = TotemConfig.IsFlashEnabled(effects.completionFlash)
	local viewAny = state.view :: any
	if viewAny.ActivateAll then
		-- 完成闪光由下方 FlashCompletion 统一驱动，避免同帧额外记录全图腾 StrokeFlash 造成双重全图上传
		viewAny:ActivateAll(id, false)
		for _, follower in ipairs(batch or {}) do
			viewAny:ActivateAll(follower, false)
		end
	end
	local holdSeconds = Config.Paint.Rune.CompleteTremorSeconds
	if viewAny.PlayCompleteBurst then
		local model = if state.bodies then state.bodies:GetPaintModel(id) else nil
		local ritualHold = viewAny:PlayCompleteBurst(id, model, full)
		if typeof(ritualHold) == "number" and ritualHold > holdSeconds then
			holdSeconds = ritualHold
		end
	end
	if flash then
		FlashCompletion(state, id, batch, effects.completionFlash)
	end
	StartTableSigilFlash(state, env)
	if effects.completionSound.enabled then
		Sound.Play(effects.completionSound.name)
	end
	if isOperator then
		local presAny = state.presentation :: any
		if presAny.StartTremor then
			presAny:StartTremor(Config.Paint.Rune.CompleteTremorSeconds, Config.Paint.Rune.CompleteTremorAmplitude)
		end
		state.completeRitualEnds = os.clock() + holdSeconds
	end
end

function ClientPaintController.FollowAltarBatch(
	state: PaintState,
	env: Env,
	id: string,
	altarIntakeEnds: number,
	batchEnds: number?
): ()
	local ends = (batchEnds or altarIntakeEnds) + Physics.AltarToss.CameraPulseSeconds
	state.paintCamera:FollowToss(ends, function(): Vector3
		local mouth = env.furnaceMouth.WorldPosition
		local torso = state.bodies:GetVisualPart(id, "UpperTorso")
		local now = workspace:GetServerTimeNow()
		if torso and torso:IsDescendantOf(workspace) and now < altarIntakeEnds then
			local blend = math.clamp(1 - (altarIntakeEnds - now) / Physics.AltarToss.TableLandingSeconds, 0, 1)
			return torso.Position:Lerp(mouth, blend)
		end
		return mouth
	end)
end

function ClientPaintController.ExitView(state: PaintState, cb: Callbacks, env: Env, altarIntakeEnds: number?): ()
	local id = state.paintId
	if not id then
		if player:GetAttribute("PaintActive") == true then
			player:SetAttribute("PaintActive", false)
		end
		return
	end
	CancelVision(state)
	PaintEffects2D.HideRangeRing("Paint")
	FlushLocalBrushHide(state)
	state.paintId, state.paintBatch = nil, nil
	state.paintReadyAt = nil
	state.paintTotemId = nil
	state.paintAssist, state.paintAssistChangedAt = nil, nil
	local curved = state.view.curved
	if curved then
		curved:SetAssistPart(id, nil, false)
	end
	state.view:SetAssistEffect(nil, nil, nil)
	state.paintAssistVisible = nil
	state.paintAssistIndex, state.paintAssistCoverage = nil, nil
	state.completeRitualEnds = nil
	state.paintFlipped = false
	state.visualUpload:Clear()
	state.visualClosing = false
	state.session = nil
	state.drawing = false
	state.finishPaint = false
	state.pointer, state.brushFrame = nil, nil
	state.drawPointer, state.lastDrawStepAt = nil, nil
	state.pointerOrigin, state.hardwareOrigin = nil, nil
	state.ignoreMouseMove, state.catchHardwareOrigin = false, false
	table.clear(state.paintSamples)
	if state.localCovered then
		table.clear(state.localCovered)
	end
	if state.localTotemCovered then
		table.clear(state.localTotemCovered)
	end
	state.localTotemCoveredCount = 0
	state.localTotemDesynced = false
	state.completedPaintRegions = {}
	state.completedPaintRegionCount = 0
	state.visibleRegionMask = nil
	state.localProgress, state.localArea, state.localTotalArea = 0, 0, 0
	state.pendingCoverage = nil
	state.touch = nil
	state.rotationAnchor = nil
	state.angularSpeed = 0
	if altarIntakeEnds then
		ClientPaintController.FollowAltarBatch(state, env, id, altarIntakeEnds)
	elseif not state.paintCamera.follow then
		state.paintCamera:Exit()
	end
	if not state.paintCamera.follow then
		ClientPaintController.RestoreHiddenPlayers(state)
	end
	cb.setText("PaintHintText", nil)
	state.lastHint = 0
	local touchGui = player:WaitForChild("PlayerGui"):FindFirstChild("TouchGui")
	if touchGui and touchGui:IsA("ScreenGui") and state.touchGuiEnabled ~= nil then
		touchGui.Enabled = state.touchGuiEnabled
	end
	state.touchGuiEnabled = nil
	state.ui:SetPainting(false)
	UIManager.SetExternalMouseUnlock("Paint", false)
	player:SetAttribute("PaintActive", false)
	Sound.ClearBGMLayer("Paint")
end

function ClientPaintController.EnterView(
	state: PaintState,
	cb: Callbacks,
	env: Env,
	id: string,
	session: string,
	frames: Types.BodyPose?,
	batch: { string }?,
	totemId: string?,
	readyAt: number?
): ()
	if state.session == session then
		return
	end
	CancelVision(state)
	ClientPreloadManager.Promote("Processing")
	local continuing = state.paintId ~= nil and readyAt ~= nil
	if state.paintId and not continuing then
		ClientPaintController.ExitView(state, cb, env)
	end
	local camera = workspace.CurrentCamera
	if not camera then
		return
	end
	cb.cancelHitFeedback()
	local previousId = state.paintId
	if previousId then
		local curved = state.view.curved
		if curved then
			curved:SetAssistPart(previousId, nil, false)
		end
	end
	state.view:SetAssistEffect(nil, nil, nil)
	state.paintAssist, state.paintAssistChangedAt = nil, nil
	state.paintAssistVisible = nil
	state.paintAssistIndex, state.paintAssistCoverage = nil, nil
	local item = state.items[id]
	state.paintId, state.session, state.paintBatch = id, session, batch
	state.paintReadyAt = readyAt
	state.paintTotemId = totemId or (if item then item.totemId else nil) or TotemConfig.GetDefaultId()
	if state.brush3D then
		local brushCfg = ResolveLocalBrushStats()
		state.brush3D:SetTemplateName(brushCfg.effectModelName)
		state.brush3D:SetScaleMultiplier(0.72 * brushCfg.paintRadiusScale)
		state.brush3D:SetStyle(TotemConfig.Get(state.paintTotemId).brush)
	end
	state.completeRitualEnds = nil
	state.visualUpload:Begin(session)
	state.visualClosing = false
	state.pendingCoverage = nil
	table.clear(state.paintSamples)
	state.drawing, state.finishPaint = false, false
	state.pointer, state.brushFrame, state.touch = nil, nil, nil
	state.drawPointer, state.lastDrawStepAt = nil, nil
	state.pointerOrigin, state.hardwareOrigin = nil, nil
	state.rotationAnchor, state.angularSpeed = nil, 0
	state.paintSequence = 0
	state.lastPaint = os.clock()
	state.ignoreMouseMove, state.catchHardwareOrigin = false, false
	if state.localCovered then
		table.clear(state.localCovered)
	else
		state.localCovered = {}
	end
	if state.localTotemCovered then
		table.clear(state.localTotemCovered)
	else
		state.localTotemCovered = {}
	end
	state.localTotemCoveredCount = 0
	state.localTotemDesynced = false
	state.completedPaintRegions = {}
	state.completedPaintRegionCount = 0
	state.visibleRegionMask = nil
	local initialProgress = if item then math.clamp(item.progress, 0, 1) else 0
	local paintModel = state.bodies:GetPaintModel(id)
	local totalArea = 0
	if paintModel and typeof(paintModel) == "Instance" and paintModel:GetAttribute("SurfaceVersion") ~= Curve.Version then
		totalArea = Surface.Total(paintModel)
	end
	state.localTotalArea = totalArea
	state.localProgress = 0
	state.localArea = 0
	ClientPaintController.SyncLocalProgressFromServer(state, initialProgress, false)
	local viewAny = state.view :: any
	if viewAny.SetTotem then
		viewAny:SetTotem(id, state.paintTotemId)
	end
	if viewAny.SetAlwaysVisible then
		viewAny:SetAlwaysVisible(id, true)
	end
	if viewAny.Warmup then
		viewAny:Warmup(id)
	end
	state.paintFlipped = false
	state.orientation, state.sentOrientation = CFrame.identity, CFrame.identity
	if not continuing then
		state.presentation:SetFlipped(false, false)
	end
	if UserInputService.MouseEnabled then
		local inset = GuiService:GetGuiInset()
		state.pointer = UserInputService:GetMouseLocation() - inset
	end
	if frames and state.presentation.model == state.bodies:GetPaintModel(id) then
		state.presentation.targetBodyPose = frames
	end
	if continuing then
		return
	end
	local touchGui = player:WaitForChild("PlayerGui"):FindFirstChild("TouchGui")
	if touchGui and touchGui:IsA("ScreenGui") then
		state.touchGuiEnabled = touchGui.Enabled
		touchGui.Enabled = false
	end
	if env.tableModel then
		state.paintCamera:EnterMarker(env.tableModel, Rotation.CameraPose(env.tablePlacement.Position, 1), 45)
	end
	HidePlayersForPaint(state)
	state.ui:SetPainting(true)
	UIManager.SetExternalMouseUnlock("Paint", true, false)
	player:SetAttribute("PaintActive", true)
	Sound.SetBGMLayer("Paint", Sound.BGMPriority.Paint, Config.System.PaintBGMTemplate, {
		looped = true,
		allowSilent = true,
	})
end

function ClientPaintController.RequestPaintEnd(state: PaintState): ()
	if not state.paintId or state.visualClosing then
		return
	end
	FlushLocalBrushHide(state)
	state.visualClosing = true
	state.visualUpload.closing = true
	-- 退出按钮只触发收尾，待发覆盖点已记录各自的落笔姿态。
	state.finishPaint = state.drawing or state.finishPaint
	state.drawing = false
	state.brushFrame = nil
	state.drawPointer, state.lastDrawStepAt = nil, nil
	state.touch = nil
	state.rotationAnchor = nil
	state.angularSpeed = 0
end

function ClientPaintController.TakeTable(state: PaintState, cb: Callbacks): ()
	if state.paintId or cb.held() or not state.nearTable then
		return
	end
	Net.FireRequest({ action = "TakeTable" })
end

function ClientPaintController.SamplePaint(state: PaintState, env: Env, now: number): Vector2?
	local id, session, pointer = state.paintId, state.session, state.pointer
	local camera = workspace.CurrentCamera
	local display = state.presentation
	local model, geometry = display.model, display.geometry
	if not id or not session or not pointer or not camera or not state.paintCamera.ready
		or not model or not geometry or state.bodies:GetPaintModel(id) ~= model then
		state.brushFrame = nil
		return nil
	end

	local previous = state.brushFrame
	local basePose = env.tablePose()
	local rotationAxis: Vector3? = nil
	if Config.Paint.Flip.RotationEnabled and state.rotationAnchor then
		local target = PaintControl(state.rotationAnchor, pointer, camera.ViewportSize)
		if target.Magnitude > 1e-6 then
			local localAxis = Vector3.new(target.Y, target.X, 0) / target.Magnitude
			local worldAxis = basePose:VectorToWorldSpace(localAxis)
			if worldAxis.Magnitude > 1e-6 then
				rotationAxis = worldAxis.Unit
			end
		end
	end
	local _, brushRadius = ResolveLocalBrushStats()
	local targetPointer = OffsetPointerToBrushCenter(state, env, pointer, brushRadius)
	local activePointer = if not Config.Paint.Flip.RotationEnabled and state.drawing
		then (state.drawPointer or targetPointer)
		else targetPointer
	if previous and previous.orientation == display.orientation and (previous.pointer - activePointer).Magnitude < 1e-4 then
		return previous.tip
	end
	local resolver = PaintBrush.Resolver(model, camera, basePose, geometry, display.orientation, brushRadius)
	local samples, frame = PaintBrush.SamplePath(previous, activePointer, display.orientation, geometry.radius, resolver, camera.ViewportSize, rotationAxis, brushRadius)
	state.brushFrame = frame
	if #samples > 0 then
		local flatSide: number? = if Config.Paint.Flip.RotationEnabled then nil else Curve.FlatSide(model, false)
		local newlyCore: number = (state.view :: any):DrawLocal(id, session, state.visualGesture, samples, flatSide, brushRadius) or 0
		local cameraFrame = camera.CFrame
		local cameraOrigin: Vector3? = if typeof(cameraFrame) == "CFrame" then cameraFrame.Position else nil
		local isCurved = typeof(model) == "Instance" and model:GetAttribute("SurfaceVersion") == Curve.Version
		local queued, addedValue = FilterNewCoverageSamples(state, model, samples, basePose, geometry, display.orientation, cameraOrigin, flatSide, brushRadius)
		local totem = TotemConfig.Get(state.paintTotemId)
		local effects = totem.effects
		if isCurved then
			if addedValue > 0 then
				state.localTotemCoveredCount = (state.localTotemCoveredCount or 0) + addedValue
				local mask = MaskData.Get(totem.id)
				local rawProgress = MaskData.ComputeProgress(
					state.localTotemCoveredCount,
					mask.totalCells,
					totem.completeThreshold,
					mask,
					state.localTotemCovered,
					totem.partMinCoverage
				)
				local predicted = math.min(rawProgress, 0.99)
				state.localProgress = math.max(state.localProgress or 0, predicted)
				CheckAndTriggerRegionCompletions(state, id, model, mask, totem, rawProgress, cameraOrigin)
			end
			for _, sample in queued do
				if not Config.Paint.Flip.RotationEnabled and not sample.orientation then
					sample.orientation = display.orientation
				end
				table.insert(state.paintSamples, sample)
			end
			if newlyCore > 0 then
				if TotemConfig.IsFlashEnabled(effects.strokeFlash) then
					local uiAny = state.ui :: any
					if uiAny and uiAny.TriggerBrushGlow then
						uiAny:TriggerBrushGlow()
					end
					if state.brush3D and state.brush3D:TriggerGlow() then
						state.pendingBrushGlow = true
					end
				end
				PlayStrokeEffect(state, effects, now)
			end
		else
			if addedValue > 0 then
				if (state.localTotalArea or 0) <= 0 and typeof(model) == "Instance" then
					state.localTotalArea = Surface.Total(model)
					local item = state.items[id]
					local baseProgress = if item then math.clamp(item.progress, 0, 1) else 0
					ClientPaintController.SyncLocalProgressFromServer(state, baseProgress, false)
				end
				if (state.localTotalArea or 0) > 0 then
					state.localArea = (state.localArea or 0) + addedValue
					local targetArea = math.max(state.localTotalArea * ActivePaintTarget(), 0.001)
					local predicted = math.min(state.localArea / targetArea, 0.99)
					state.localProgress = math.max(state.localProgress or 0, predicted)
				end
			end
			for _, sample in queued do
				if not Config.Paint.Flip.RotationEnabled and not sample.orientation then
					sample.orientation = display.orientation
				end
				table.insert(state.paintSamples, sample)
			end
			PlayStrokeEffect(state, effects, now)
		end
	end
	return frame.tip
end

local function AdvanceBrush(state: PaintState, env: Env, now: number, dt: number?): ()
	if state.pointer then
		local stepDt = if dt ~= nil then math.max(0, dt) elseif state.lastDrawStepAt then math.max(0, now - state.lastDrawStepAt) else 0
		state.lastDrawStepAt = now
		local camera = workspace.CurrentCamera
		local viewport = if camera then camera.ViewportSize else Vector2.new(1920, 1080)
		local _, brushRadius, paintSpeedMult = ResolveLocalBrushStats()
		local probe = if camera then MakeUncoveredRuneProbe(state, env, camera, brushRadius) else nil
		local targetCenter = OffsetPointerToBrushCenter(state, env, state.pointer, brushRadius)
		state.drawPointer = PaintBrush.StepPointer(state.drawPointer, targetCenter, stepDt, viewport, probe, paintSpeedMult)
	end
end

function ClientPaintController.Paint(state: PaintState, cb: Callbacks, env: Env, now: number, dt: number?): Vector2?
	local session = state.session
	if not state.paintId or not session then
		return nil
	end
	if state.paintReadyAt and workspace:GetServerTimeNow() < state.paintReadyAt then
		return nil
	end
	local flipping = state.presentation:IsFlipping()
	if flipping then
		state.brushFrame = nil
		state.drawPointer, state.lastDrawStepAt = nil, nil
	elseif state.drawing and not Config.Paint.Flip.RotationEnabled and state.pointer then
		AdvanceBrush(state, env, now, dt)
	end
	local tip = if state.drawing and not flipping
		then cb.samplePaint(now)
		else (if state.pointer then OffsetPointerToBrushCenter(state, env, state.pointer) else nil)
	local moved = Rotation.Distance(state.sentOrientation, state.orientation) > 0.001

	local pending = state.pendingCoverage
	if pending then
		-- 有间隔限制的服务端可能因包挤在一起而拒收；保留原序号并按较短重试间隔快速恢复。
		if now - state.lastPaint >= Config.Paint.Network.CoverageRetrySeconds then
			pending.orientation = state.orientation
			local pose = state.presentation:CapturePose()
			if pose then
				pending.bodyPose = pose
			end
			Net.FireRequest(pending)
			state.lastPaint = now
		end
	elseif now - state.lastPaint >= Config.Paint.Network.BatchInterval and (#state.paintSamples > 0 or moved) then
		local count = math.min(#state.paintSamples, Config.Paint.Network.CoverageBatchSize)
		local samples = table.move(state.paintSamples, 1, count, 1, {})
		state.paintSamples = table.move(state.paintSamples, count + 1, #state.paintSamples, 1, {})
		state.lastPaint = now
		state.paintSequence += 1
		local request: Types.Request = {
			action = "Paint",
			session = session,
			sequence = state.paintSequence,
			samples = samples,
			orientation = state.orientation,
			bodyPose = state.presentation:CapturePose(),
			assistIndex = state.paintAssistIndex,
			assistCoverage = state.paintAssistCoverage,
		}
		state.pendingCoverage = request
		state.sentOrientation = state.orientation
		Net.FireRequest(request)
	end
	state.finishPaint = not state.drawing and (#state.paintSamples > 0 or state.pendingCoverage ~= nil or moved)
	return tip
end

function ClientPaintController.StepPaintRotation(state: PaintState, dt: number): ()
	if not Config.Paint.Flip.RotationEnabled then
		state.orientation = CFrame.identity
		state.angularSpeed = 0
		return
	end
	local camera = workspace.CurrentCamera
	local anchor, pointer = state.rotationAnchor, state.pointer
	if not state.drawing or not state.paintCamera.ready or not camera or not anchor or not pointer then
		state.angularSpeed = 0
		return
	end
	local target = PaintControl(anchor, pointer, camera.ViewportSize)
	state.orientation, state.angularSpeed = Rotation.Step(state.orientation, state.angularSpeed, target, dt)
end

function ClientPaintController.StepPaintRender(state: PaintState, cb: Callbacks, env: Env, now: number, dt: number): ()
	local curved = state.view.curved
	local steppedLocalBrush = false
	if state.paintId and curved and curved.failed and not curved.textures[state.paintId] then
		cb.requestPaintEnd()
		warn("Paint surface unavailable; exiting paint view.")
	end
	if state.paintId then
		local item = state.items[state.paintId]
		if item and item.model then
			state.ui:SetProgress(math.max(item.progress, state.localProgress or 0))
		end
		local point = cb.paint(now, dt)
		state.ui:UpdatePointer(point, state.drawing and not state.presentation:IsFlipping())
		local pointerFor3D = point or (if state.pointer then OffsetPointerToBrushCenter(state, env, state.pointer) else nil)
		local camera = workspace.CurrentCamera
		local readyToShow = state.paintCamera.ready
			and not state.presentation:IsFlipping()
			and not state.visualClosing
			and (not state.paintReadyAt or workspace:GetServerTimeNow() >= state.paintReadyAt)
		if state.brush3D and pointerFor3D and camera and readyToShow then
			local brushCfg, brushRadius = ResolveLocalBrushStats()
			state.brush3D:SetTemplateName(brushCfg.effectModelName)
			state.brush3D:SetScaleMultiplier(0.72 * brushCfg.paintRadiusScale)
			state.brush3D:SetRangeRingRadius(brushRadius)
			local tipWorld, surfaceNormal, onBody = ResolveBrushAttachment(state, env, pointerFor3D)
			local pressed = state.drawing and not state.presentation:IsFlipping()
			local camFrame = camera.CFrame
			local accentColor = TotemConfig.Get(state.paintTotemId).brush.color
			state.brush3D:SetLocalState(tipWorld, surfaceNormal, pressed, tipWorld ~= nil, camFrame.RightVector, camFrame.UpVector, true)
			state.brush3D:Step(dt)
			steppedLocalBrush = true
			local ringAnchorWorld = state.brush3D:GetTipWorldPosition() or tipWorld
			PaintEffects2D.UpdateRangeRing(ringAnchorWorld, brushRadius, accentColor, pressed, onBody, ringAnchorWorld ~= nil, "Paint")
			if tipWorld and state.session then
				local stateChanged = not state.brushNetVisible or state.brushNetPressed ~= pressed or state.pendingBrushGlow
				if stateChanged or now - state.brushNetSentAt >= 0.048 then
					Net.FireRequest({
						action = "PaintBrush",
						session = state.session,
						brushTip = tipWorld,
						brushNormal = surfaceNormal,
						brushPressed = pressed,
						brushVisible = true,
						brushGlow = if state.pendingBrushGlow then true else nil,
					})
					state.brushNetSentAt = now
					state.brushNetVisible = true
					state.brushNetPressed = pressed
					state.pendingBrushGlow = false
				end
			else
				FlushLocalBrushHide(state)
			end
		else
			FlushLocalBrushHide(state)
		end
		state.ignoreMouseMove = false
		if state.catchHardwareOrigin and not state.drawing and state.hardwareOrigin then
			state.catchHardwareOrigin = false
			state.hardwareOrigin = HardwareNow(state.hardwareOrigin)
		end
	else
		PaintEffects2D.HideRangeRing("Paint")
		if state.brush3D then
			state.brush3D:Hide()
		end
		state.brushNetVisible = false
		state.brushNetPressed = false
		state.pendingBrushGlow = false
	end
	if state.brush3D and not steppedLocalBrush then
		state.brush3D:Step(dt)
	end
	if state.remoteBrush3D then
		state.remoteBrush3D:Step(dt)
	end
	-- 姿态和当前帧采样完成后再绘制，每帧统一消耗一次栅格化预算。
	state.view:Update(state.paintId)
	local completeFlash = state.completeFlash
	if completeFlash then
		local elapsed = now - completeFlash.started
		local duration = completeFlash.duration
		if elapsed >= duration then
			if state.view and state.view.ClearSacrifice then
				SetBatchFlash(state.view, completeFlash.id, completeFlash.batch, nil)
			end
			state.completeFlash = nil
		else
			local hold = duration * 0.3
			local brightness = if elapsed <= hold then 1 else math.clamp(1 - (elapsed - hold) / (duration - hold), 0, 1)
			if state.view and state.view.SetSacrifice then
				SetBatchFlash(state.view, completeFlash.id, completeFlash.batch, brightness * completeFlash.intensity)
			end
		end
	end
	local sigilFlash = state.sigilFlash
	if sigilFlash then
		local elapsed = now - sigilFlash.started
		if elapsed >= sigilFlash.duration then
			for _, entry in sigilFlash.entries do
				pcall(function()
					(entry.inst :: any)[entry.prop] = entry.base
				end)
			end
			state.sigilFlash = nil
		else
			local fade = 1 - elapsed / sigilFlash.duration
			for _, entry in sigilFlash.entries do
				if entry.prop == "Brightness" then
					local base = entry.base :: number
					(entry.inst :: PointLight).Brightness = base + (math.max(base * 2.8, base + 1.8) - base) * fade
				elseif entry.prop == "Color" then
					local base = entry.base :: Color3
					(entry.inst :: BasePart).Color = base:Lerp(Config.Paint.Rune.CoreColor, 0.75 * fade)
				end
			end
		end
	end
	if state.paintId then
		local dirty = state.view:Drain(state.paintId)
		local followers = state.paintBatch
		if followers and #followers > 0 and next(dirty) then
			local segments = {}
			for _, segment in dirty do
				table.insert(segments, segment)
			end
			for _, id in followers do
				state.view:Apply(id, segments)
			end
		end
		local ritualDone = state.completeRitualEnds == nil or now >= (state.completeRitualEnds :: number)
		local serverNow = workspace:GetServerTimeNow()
		if not state.paintReadyAt or serverNow >= state.paintReadyAt then
			state.visualUpload:Update(dirty, now, serverNow, state.visualClosing or not state.drawing, state.presentation:CapturePose(), not state.finishPaint and ritualDone and state.view:IsReady(state.paintId))
		end
		if state.view.budgetReached then
			warn("Paint segment limit reached.")
			state.view.budgetReached = false
		end
	end
	if not state.paintId and not state.paintCamera.follow and state.hiddenPlayerParts and next(state.hiddenPlayerParts) ~= nil then
		ClientPaintController.RestoreHiddenPlayers(state)
	end
end

function ClientPaintController.StepPaintAssistHint(state: PaintState, cb: Callbacks, now: number): ()
	local paintId = state.paintId
	if not paintId then
		return
	end
	local assist = state.paintAssist
	local camera = workspace.CurrentCamera
	local curvedView = state.view.curved
	local visibleAssist = false
	state.paintAssistIndex, state.paintAssistCoverage = nil, nil
	if assist and assist.samples and #assist.samples > 0 and camera and state.paintCamera.ready and not state.visualClosing
		and (not state.paintReadyAt or workspace:GetServerTimeNow() >= state.paintReadyAt)
		and (assist.sweep or now - (state.paintAssistChangedAt or now) >= Config.Paint.Brush.AssistIdleSeconds) then
		local model = state.bodies:GetPaintModel(paintId)
		local selectedIndex: number? = nil
		local selectedPartName: string? = nil
		local selectedPart: BasePart? = nil
		local selectedLocalPoint: Vector3? = nil
		local fallbackIndex: number? = nil
		local fallbackPartName: string? = nil
		local fallbackPart: BasePart? = nil
		local fallbackLocalPoint: Vector3? = nil
		local anyFallbackIndex: number? = nil
		local anyFallbackPartName: string? = nil
		local anyFallbackPart: BasePart? = nil
		local anyFallbackLocalPoint: Vector3? = nil
		for index, sample in assist.samples do
			local part = model and model:FindFirstChild(sample.part)
			if not part or not part:IsA("BasePart") or not Curve.Valid(part, sample) then
				continue
			end
			local localPoint = Curve.Point(part, sample)
			if not anyFallbackPartName then
				anyFallbackIndex, anyFallbackPartName, anyFallbackPart, anyFallbackLocalPoint = index, sample.part, part, localPoint
			end
			local projected, visible = camera:WorldToScreenPoint(part.CFrame:PointToWorldSpace(localPoint))
			if not visible then
				continue
			end
			if not fallbackPartName then
				fallbackIndex, fallbackPartName, fallbackPart, fallbackLocalPoint = index, sample.part, part, localPoint
			end
			if state.ui:CanShowPaintAssist(Vector2.new(projected.X, projected.Y))
				and (not curvedView or curvedView:SetAssistPart(paintId, sample.part, assist.sweep)) then
				selectedIndex, selectedPartName, selectedPart, selectedLocalPoint = index, sample.part, part, localPoint
				break
			end
		end
		if not selectedPartName then
			local chosenIndex = fallbackIndex or anyFallbackIndex
			local chosenPartName = fallbackPartName or anyFallbackPartName
			local chosenPart = fallbackPart or anyFallbackPart
			local chosenLocalPoint = fallbackLocalPoint or anyFallbackLocalPoint
			if chosenPartName and chosenPart and chosenLocalPoint then
				if curvedView then
					curvedView:SetAssistPart(paintId, chosenPartName, true)
				end
				selectedIndex, selectedPartName, selectedPart, selectedLocalPoint = chosenIndex, chosenPartName, chosenPart, chosenLocalPoint
			end
		end
		if selectedPartName and selectedPart and selectedLocalPoint then
			visibleAssist = true
			local assistColor = if curvedView then curvedView:GetAssistColor(paintId) else nil
			state.view:SetAssistEffect(selectedPart, selectedLocalPoint, assistColor)
			if assist.sweep then
				state.paintAssistIndex, state.paintAssistCoverage = selectedIndex, assist.coveredCount
			end
		end
	end
	if not visibleAssist and state.paintAssistVisible then
		if curvedView then
			curvedView:SetAssistPart(paintId, nil, false)
		end
		state.view:SetAssistEffect(nil, nil, nil)
	end
	state.paintAssistVisible = visibleAssist
	if state.visualClosing then
		cb.setText("PaintHintText", nil)
		return
	end
	local textId: GameTexts.TextId = if Config.Paint.Flip.RotationEnabled then "Painting" else "PaintingFlat"
	if visibleAssist then
		textId = if assist and assist.sweep then "PaintAssistSweep" else "PaintAssistFill"
	elseif state.localProgress >= 0.99 and state.pendingCoverage then
		textId = "PaintAssistConfirm"
	end
	cb.setText("PaintHintText", { textId = textId })
end

function ClientPaintController.HandleInputBegan(state: PaintState, cb: Callbacks, input: InputObject, env: Env?): ()
	if state.paintReadyAt and workspace:GetServerTimeNow() < state.paintReadyAt then
		return
	end
	if state.drawing then
		return
	end
	state.drawing = true
	local hardware = Vector2.new(input.Position.X, input.Position.Y)
	if input.UserInputType == Enum.UserInputType.Touch then
		state.pointer = hardware
		state.touch = input
	else
		state.pointer = PointerFromHardware(state, hardware)
	end
	state.rotationAnchor = if Config.Paint.Flip.RotationEnabled then state.pointer else nil
	state.drawPointer = if env and state.pointer
		then OffsetPointerToBrushCenter(state, env, state.pointer)
		else state.pointer
	state.lastDrawStepAt = os.clock()
	state.brushFrame = nil
	state.visualGesture += 1
	state.finishPaint = false
	cb.samplePaint(os.clock())
end

function ClientPaintController.HandleInputMoved(state: PaintState, input: InputObject): ()
	if state.visualClosing then
		return
	end
	if input ~= state.touch and (state.touch ~= nil or input.UserInputType ~= Enum.UserInputType.MouseMovement) then
		return
	end
	if state.ignoreMouseMove and input ~= state.touch then
		return
	end
	local hardware = Vector2.new(input.Position.X, input.Position.Y)
	state.pointer = if input == state.touch then hardware else PointerFromHardware(state, hardware)
end

function ClientPaintController.HandleInputEnded(state: PaintState, cb: Callbacks, input: InputObject, env: Env): ()
	if state.visualClosing then
		return
	end
	if input == state.touch or (not state.touch and input.UserInputType == Enum.UserInputType.MouseButton1) then
		local hardware = Vector2.new(input.Position.X, input.Position.Y)
		local mouseRelease = input ~= state.touch
		if state.drawing then
			local sampled = if mouseRelease then PointerFromHardware(state, hardware) else hardware
			state.pointer = sampled
			-- 松手仍需结算最后一帧真实经过的时间，复用速度限制和未覆盖探测。
			local now = os.clock()
			if not Config.Paint.Flip.RotationEnabled and state.lastDrawStepAt and not state.presentation:IsFlipping() then
				AdvanceBrush(state, env, now, nil)
			end
			cb.samplePaint(now)
			state.finishPaint = true
			if mouseRelease then
				if Config.Paint.Flip.RotationEnabled then
					SnapPointerToBrush(state, hardware)
					local tip = state.pointer
					if tip and WarpMouseToTip(state, tip) then
						state.pointer = tip
						state.pointerOrigin = tip
						state.hardwareOrigin = tip
					elseif tip then
						state.hardwareOrigin = HardwareNow(hardware)
						state.catchHardwareOrigin = true
					end
				else
					state.pointerOrigin, state.hardwareOrigin = nil, nil
					state.catchHardwareOrigin = false
				end
			end
		end
		state.drawing = false
		state.angularSpeed = 0
		state.rotationAnchor = nil
		state.brushFrame = nil
		state.drawPointer, state.lastDrawStepAt = nil, nil
		if state.touch then
			state.pointer = nil
		end
		state.touch = nil
	end
end

function ClientPaintController.OnPaintInputInterrupted(state: PaintState): ()
	if not state.drawing then
		return
	end
	if state.touch then
		state.pointer = nil
	elseif Config.Paint.Flip.RotationEnabled then
		local hardware = HardwareFromPointer(state)
		if hardware then
			SnapPointerToBrush(state, hardware)
		end
	else
		state.pointerOrigin, state.hardwareOrigin = nil, nil
		state.catchHardwareOrigin = false
	end
	state.drawing, state.finishPaint, state.touch = false, true, nil
	state.brushFrame = nil
	state.drawPointer, state.lastDrawStepAt = nil, nil
	state.rotationAnchor = nil
	state.angularSpeed = 0
end

function ClientPaintController.ResetPaintView(state: PaintState): ()
	if not Config.Paint.Flip.RotationEnabled or state.visualClosing or not state.paintId then
		return
	end
	if state.paintReadyAt and workspace:GetServerTimeNow() < state.paintReadyAt then
		return
	end
	state.drawing = false
	state.finishPaint = #state.paintSamples > 0
	state.brushFrame, state.touch = nil, nil
	state.drawPointer, state.lastDrawStepAt = nil, nil
	state.rotationAnchor = nil
	state.angularSpeed = 0
	state.orientation, state.sentOrientation = CFrame.identity, CFrame.identity
	Net.FireRequest({ action = "ResetView", session = state.session })
end

return ClientPaintController
