-- 客户端画符控制器：管理画符视口进出、玩家隐藏、笔迹采样、旋转与 3D 笔刷协同
--!strict
local Players = game:GetService("Players")
local GuiService = game:GetService("GuiService")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local UserInputService = game:GetService("UserInputService")
local Shared = ReplicatedStorage:WaitForChild("Scripts"):WaitForChild("Shared")
local Config = require(Shared:WaitForChild("GameConfig"))
local ProfileRules = require(Shared:WaitForChild("PlayerProfileRules"))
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
local GameScreenGuiManager = require(script.Parent.Parent.UIManager.GameScreenGuiManager)
local PaintView = require(script.Parent.Parent:WaitForChild("PaintView"))
local Presentation = require(script.Parent.Parent.BodyPresentation)
local WhiteBodies = require(script.Parent.Parent.WhiteBodyPresentationManager)
local PaintCamera = require(script.Parent.Parent.PaintCamera)
local PaintBrush = require(script.Parent.Parent.PaintBrushContact)
local PaintBrush3DView = require(script.Parent.Parent.PaintBrush3DView)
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
	local cfg = ProfileRules.GetBrushSkinConfig(skinId)
	local radius = ProfileRules.ComputePaintRadius(skinId)
	local speedMult = ProfileRules.ComputePaintSpeedMultiplier(skinId, brushSpeedLevel)
	return cfg, radius, speedMult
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
	sigilFlash: { started: number, duration: number, entries: { { inst: Instance, prop: string, base: any } } }?,
	brush3D: PaintBrush3DView.Controller?,
	remoteBrush3D: PaintBrush3DView.Controller?,
	brushNetSentAt: number,
	brushNetVisible: boolean,
	brushNetPressed: boolean,
	pendingBrushGlow: boolean,
}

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

local function ResolveBrushAttachment(state: PaintState, env: Env, pointer: Vector2): (Vector3?, Vector3?)
	local id = state.paintId
	local camera = workspace.CurrentCamera
	local display = state.presentation
	local model, geometry = display.model, display.geometry
	if not id or not camera or not model or not geometry or state.bodies:GetPaintModel(id) ~= model then
		return nil, nil
	end

	local basePose = env.tablePose()
	local resolver = PaintBrush.Resolver(model, camera, basePose, geometry, display.orientation)
	local tipWorld: Vector3? = nil
	local frame = state.brushFrame
	if frame and frame.orientation == display.orientation and (frame.pointer - pointer).Magnitude < 1e-3 and frame.contact and frame.contact.worldPoint then
		tipWorld = frame.contact.worldPoint
	else
		local contact = resolver.cast(display.orientation, pointer)
		if contact and contact.worldPoint then
			tipWorld = contact.worldPoint
		elseif resolver.ellipsoidPoint then
			local _, clampedWorld = resolver.ellipsoidPoint(display.orientation, pointer)
			tipWorld = clampedWorld
		end
	end
	if not tipWorld then
		return nil, nil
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
	return tipWorld, normal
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
	local assistTraceRadius = brushRadius * 1.8
	if model:GetAttribute("SurfaceVersion") == Curve.Version then
		local totemCovered: { [number]: boolean } = state.localTotemCovered or {}
		state.localTotemCovered = totemCovered
		local mask = MaskData.Get(state.paintTotemId)
		local maxGap = brushRadius * 3
		local prevX: number? = nil
		local prevY: number? = nil
		local filtered: { Types.Sample } = {}
		local totalAdded = 0
		for _, sample in samples do
			if sample.breakBefore then
				prevX, prevY = nil, nil
			end
			local part = model:FindFirstChild(sample.part)
			if not part or not part:IsA("BasePart") or not Surface.IsBody(part) or not Curve.Valid(part, sample) then
				prevX, prevY = nil, nil
				continue
			end
			local tri = Curve.Geometry(part).triangles[sample.triangle :: number]
			if not tri or not tri.allowed then
				prevX, prevY = nil, nil
				continue
			end
			if flatSide ~= nil and Curve.FlatSideDot(tri.normal, flatSide) < Curve.FlatCoverageMinDot then
				prevX, prevY = nil, nil
				continue
			end
			local localPoint = Curve.Point(part, sample)
			local restPoint = Curve.ToModelRest(sample.part, localPoint)
			local rx, ry = restPoint.X, restPoint.Y
			local added: number
			if prevX and prevY then
				local dx, dy = rx - prevX, ry - prevY
				if dx * dx + dy * dy <= maxGap * maxGap then
					added = MaskData.StampSegment(mask, prevX, prevY, rx, ry, brushRadius, totemCovered)
				else
					added = MaskData.StampCircle(mask, rx, ry, brushRadius, totemCovered)
				end
			else
				added = MaskData.StampCircle(mask, rx, ry, brushRadius, totemCovered)
			end
			local nearAssist = false
			local assists = state.paintAssist and state.paintAssist.samples
			if added == 0 and assists then
				local radiusSq = assistTraceRadius ^ 2
				for _, assist in assists do
					if assist.part == sample.part then
						local offset = Curve.Point(part, assist) - localPoint
						if offset.X * offset.X + offset.Y * offset.Y <= radiusSq then
							nearAssist = true
							break
						end
					else
						local assistPart = model:FindFirstChild(assist.part)
						if assistPart and assistPart:IsA("BasePart") and Curve.IsPart(assistPart) and Curve.Valid(assistPart, assist) then
							local offset = Curve.ToModelRest(assist.part, Curve.Point(assistPart, assist)) - restPoint
							if offset.X * offset.X + offset.Y * offset.Y <= radiusSq then
								nearAssist = true
								break
							end
						end
					end
				end
			end
			totalAdded += added
			if added > 0 or nearAssist then
				table.insert(filtered, sample)
			end
			prevX, prevY = rx, ry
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
			local restPoint = Curve.ToModelRest(hit.sample.part, Curve.Point(part, hit.sample))
			return MaskData.HasAnyUncoveredCell(mask, restPoint.X, restPoint.Y, brushRadius, covered)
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
	if clamped >= 1 then
		state.localProgress = 1
	elseif clamped > (state.localProgress or 0) then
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

function ClientPaintController.ClearRitualVisuals(state: PaintState): ()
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
	local flash = TotemConfig.IsFlashEnabled(effects.completionFlash)
	local viewAny = state.view :: any
	if viewAny.ActivateAll then
		viewAny:ActivateAll(id, flash)
		for _, follower in ipairs(batch or {}) do
			viewAny:ActivateAll(follower, flash)
		end
	end
	if viewAny.PlayCompleteBurst then
		local model = if state.bodies then state.bodies:GetPaintModel(id) else nil
		viewAny:PlayCompleteBurst(id, model)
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
		state.completeRitualEnds = os.clock() + Config.Paint.Rune.CompleteTremorSeconds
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
		return
	end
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
		state.brush3D:SetScaleMultiplier(brushCfg.paintRadiusScale)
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
	local activePointer = if not Config.Paint.Flip.RotationEnabled and state.drawing then (state.drawPointer or pointer) else pointer
	if previous and previous.orientation == display.orientation and (previous.pointer - activePointer).Magnitude < 1e-4 then
		return previous.tip
	end
	local _, brushRadius = ResolveLocalBrushStats()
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
				local predicted = math.min(
					MaskData.ComputeProgress(
						state.localTotemCoveredCount,
						mask.totalCells,
						totem.completeThreshold,
						mask,
						state.localTotemCovered,
						totem.partMinCoverage
					),
					0.99
				)
				state.localProgress = math.max(state.localProgress or 0, predicted)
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
		local stepDt = if dt ~= nil then math.max(0, dt) elseif state.lastDrawStepAt then math.max(0, now - state.lastDrawStepAt) else 0
		state.lastDrawStepAt = now
		local camera = workspace.CurrentCamera
		local viewport = if camera then camera.ViewportSize else Vector2.new(1920, 1080)
		local _, brushRadius, paintSpeedMult = ResolveLocalBrushStats()
		local probe = if camera then MakeUncoveredRuneProbe(state, env, camera, brushRadius) else nil
		state.drawPointer = PaintBrush.StepPointer(state.drawPointer, state.pointer, stepDt, viewport, probe, paintSpeedMult)
	end
	local tip = if state.drawing and not flipping then cb.samplePaint(now) else state.pointer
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
	if state.paintId and curved and curved.failed and not curved.textures[state.paintId] then
		cb.requestPaintEnd()
		warn("Paint surface unavailable; exiting paint view.")
	end
	if state.paintId then
		local item = state.items[state.paintId]
		if item and item.model then
			local predicted = state.localProgress or 0
			if predicted >= 0.99 and not state.pendingCoverage and #state.paintSamples == 0 then
				predicted = item.progress
			end
			state.ui:SetProgress(math.max(item.progress, predicted))
		end
		local point = cb.paint(now, dt)
		state.ui:UpdatePointer(point, state.drawing and not state.presentation:IsFlipping())
		local pointerFor3D = point or state.pointer
		local camera = workspace.CurrentCamera
		local readyToShow = state.paintCamera.ready
			and not state.presentation:IsFlipping()
			and not state.visualClosing
			and (not state.paintReadyAt or workspace:GetServerTimeNow() >= state.paintReadyAt)
		if state.brush3D and pointerFor3D and camera and readyToShow then
			local brushCfg = ResolveLocalBrushStats()
			state.brush3D:SetTemplateName(brushCfg.effectModelName)
			state.brush3D:SetScaleMultiplier(brushCfg.paintRadiusScale)
			local tipWorld, surfaceNormal = ResolveBrushAttachment(state, env, pointerFor3D)
			local pressed = state.drawing and not state.presentation:IsFlipping()
			local camFrame = camera.CFrame
			state.brush3D:SetLocalState(tipWorld, surfaceNormal, pressed, tipWorld ~= nil, camFrame.RightVector, camFrame.UpVector)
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
		if state.brush3D then
			state.brush3D:Hide()
		end
		state.brushNetVisible = false
		state.brushNetPressed = false
		state.pendingBrushGlow = false
	end
	if state.brush3D then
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
	local textId: GameTexts.TextId = if Config.Paint.Flip.RotationEnabled then "Painting" else "PaintingFlat"
	if visibleAssist then
		textId = if assist and assist.sweep then "PaintAssistSweep" else "PaintAssistFill"
	elseif state.localProgress >= 0.99 and state.pendingCoverage then
		textId = "PaintAssistConfirm"
	end
	cb.setText("PaintHintText", { textId = textId })
end

function ClientPaintController.HandleInputBegan(state: PaintState, cb: Callbacks, input: InputObject): ()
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
	state.drawPointer = state.pointer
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

function ClientPaintController.HandleInputEnded(state: PaintState, cb: Callbacks, input: InputObject): ()
	if state.visualClosing then
		return
	end
	if input == state.touch or (not state.touch and input.UserInputType == Enum.UserInputType.MouseButton1) then
		local hardware = Vector2.new(input.Position.X, input.Position.Y)
		local mouseRelease = input ~= state.touch
		if state.drawing then
			local sampled = if mouseRelease then PointerFromHardware(state, hardware) else hardware
			state.pointer = sampled
			cb.samplePaint(os.clock())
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
