-- 加工客户端：共享状态展示、键鼠触屏交互、工作台俯视镜头及拖画
--!strict
local Players = game:GetService("Players")
local GuiService = game:GetService("GuiService")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local NumberExtension = require(ReplicatedStorage.Core.Scripts.Shared.NumberExtension)
local RunService = game:GetService("RunService")
local UserInputService = game:GetService("UserInputService")
local Shared = ReplicatedStorage:WaitForChild("Scripts"):WaitForChild("Shared")
local Config = require(Shared:WaitForChild("GameConfig"))
local GameData = require(Shared:WaitForChild("GameData"))
local Types = require(Shared:WaitForChild("GameTypes"))
local GameTexts = require(Shared.GameTexts)
local Sound = require(Shared:WaitForChild("GameSoundTool"))
local UIManager = require(script.Parent.UIManager)
local GameScreenGuiManager = require(script.Parent.UIManager.GameScreenGuiManager)
local Hints = require(Shared:WaitForChild("Hints"))
local WorldInteractionRules = require(Shared.WorldInteractionRules)
local Rotation = require(Shared.PaintRotation)
local BodyPlacementMarkers = require(Shared:WaitForChild("BodyPlacementMarkers"))
local Surface = require(Shared.PaintSurface)
local Curve = require(Shared.CurvedSurface)
local MaskData = require(Shared.RuneTotemMaskData)
local TotemConfig = require(Shared.RuneTotemConfig)
local Net = require(Shared:WaitForChild("ProcessingNet"))
local Lifecycle = require(Shared:WaitForChild("LifecycleTool"))
local PaintView = require(script.Parent:WaitForChild("PaintView"))
local Presentation = require(script.Parent.BodyPresentation)
local WhiteBodies = require(script.Parent.WhiteBodyPresentationManager)
local Tuning = require(script.Parent.PresentationTuning)
local CharacterPresentation = require(script.Parent.CharacterPresentation)
local HitPresentation = require(script.Parent.HitPresentation)
local HitRules = require(Shared.HitFeedbackRules)
local MeleeHitbox = require(Shared.MeleeHitbox)
local Physics = require(Shared.PhysicsConfig)
local FixedCamera = require(Shared:WaitForChild("FixedCamera"))
local PaintCamera = require(script.Parent.PaintCamera)
local PaintBrush = require(script.Parent.PaintBrushContact)
local PaintBrush3DView = require(script.Parent.PaintBrush3DView)
local VisualUpload = require(script.Parent.VisualUpload)
local WorldInteractionManager = require(script.Parent.WorldInteractionManager)
local ManualThrow = require(script.Parent.ManualThrowController)
local ThrowArc = require(Shared.ThrowArc)
local AltarFurnace = require(script.Parent.AltarFurnaceView)
local PotionShelf = require(script.Parent.PotionShelfView)
local AutomationLineView = require(script.Parent.AutomationLineView)
local AutomationRules = require(Shared.AutomationRules)
local ProcessingText = require(script.Parent.ProcessingTextTool)
local PersonalShop = require(script.Parent.PersonalShop)
local BruteShop = require(script.Parent.BruteShop)
local PersonalRules = require(Shared.PersonalUpgradeRules)
local BulletHitbox = require(Shared.BulletHitbox)
local TouchJumpController = require(script.Parent.TouchJumpController)
local ClientPreloadManager = require(script.Parent.ClientPreloadManager)
local ClientGunController = require(script.Parent.ClientGunController)
local ClientGunStrafe = require(script.Parent.ClientGunStrafe)
local ClientCarryCart = require(script.Parent.ClientCarryCart)
local ClientHorrorManager = require(script.Parent.Horror.ClientHorrorManager)
local ClientVfxMountManager = require(script.Parent.ClientVfxMountManager)
local QuickCommandView = require(script.Parent.QuickCommandView)
local Client = {}
Client.__index = Client
local player = Players.LocalPlayer
export type Client = typeof(setmetatable(
	{} :: {
		scope: Lifecycle.Lifecycle,
		worldInteraction: WorldInteractionManager.Manager?,
		closePersonalShop: (() -> ())?,
		closeBruteShop: (() -> ())?,
		ui: GameScreenGuiManager.Manager,
		padTexts: ProcessingText.Controller,
		view: PaintView.View,
		presentation: Presentation.Presentation,
		characterView: CharacterPresentation.Presentation,
		paintCamera: PaintCamera.Controller,
		visualUpload: VisualUpload.Upload,
		visualClosing: boolean,
		paintReadyAt: number?,
		hitView: HitPresentation.Presentation,
		hitState: HitRules.State,
		waitingHits: {Types.Notice},
		attackSequence: number,
		meleeHeld: boolean,
		meleeTool: Tool?,
		combatModal: GuiObject?,
		lastAttack: number,
		attackTarget: string?,
		comboEnds: number,
		bodies: WhiteBodies.Manager,
		altarFx: AltarFurnace.View,
		altarLoopSound: Sound?,
		potionShelf: PotionShelf.View,
		autoPotionShelf: PotionShelf.View?,
		automationView: AutomationLineView.View?,
		lastHeldId: string?,
		lastHeldKind: string?,
		lastPoolCount: number?,
		lastChuteCount: number?,
		lastPotionCount: number?,
		lastPaintSound: number,
		snapshot: Types.Snapshot?,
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
		paintSamples: {Types.Sample},
		localCovered: {[string]: boolean}?,
		localTotemCovered: {[number]: boolean}?,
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
		target: string?,
		nearTable: boolean,
		lastSync: number,
		synced: boolean,
		lastHint: number,
		messageEnds: number,
		touchGuiEnabled: boolean?,
		hiddenPlayerParts: { [Instance]: boolean }?,
		hidePlayersScope: Lifecycle.Lifecycle?,
		padTextsBound: { [Model]: boolean },
		ignoreMouseMove: boolean,
		catchHardwareOrigin: boolean,
		completeFlash: { id: string, started: number, batch: { string }?, duration: number, intensity: number }?,
		completeRitualEnds: number?,
		sigilFlash: { started: number, duration: number, entries: { { inst: Instance, prop: string, base: any } } }?,
		initialized: boolean,
		closeCameraHideWatch: (() -> ())?,
		throw: ManualThrow.Controller?,
		touchJump: TouchJumpController.Controller?,
		gun: ClientGunController.Controller?,
		gunStrafe: ClientGunStrafe.Controller,
		horror: ClientHorrorManager.Manager?,
		vfxMount: ClientVfxMountManager.Manager?,
		brush3D: PaintBrush3DView.Controller?,
		remoteBrush3D: PaintBrush3DView.Controller?,
		brushNetSentAt: number,
		brushNetVisible: boolean,
		brushNetPressed: boolean,
		pendingBrushGlow: boolean,
	},
	Client
))
local district = workspace:WaitForChild("NeonContractDistrict")
FixedCamera.HideAll(district)
local tableModel = district:WaitForChild("RuneBodyTable")
local tablePlacement = tableModel:WaitForChild("BodyPlacementAnchor") :: BasePart
local tableInteract = tableModel:WaitForChild("TransferStartAnchor") :: BasePart
local tableSlotSpecs = BodyPlacementMarkers.ReadSlotSpecs(tableModel, tablePlacement)
BodyPlacementMarkers.HideAll(tableModel)
local function Anchor(station: string, name: string): BasePart
	return district:WaitForChild(station):WaitForChild(name) :: BasePart
end
local submitAnchor = district:WaitForChild("SummoningSubmitAnchor") :: BasePart
local altarModel = district:WaitForChild("SoulConversionAltar")
local altarSeaNode = altarModel:FindFirstChild("Sea", true)
local altarSea: BasePart? = if altarSeaNode and altarSeaNode:IsA("BasePart") then altarSeaNode else nil
local furnaceMouth = Anchor("SoulConversionAltar", "BodyRest"):WaitForChild("FurnaceMouth") :: Attachment
local displayModel = district:WaitForChild("SoulCrystalDisplay")
local shelfSign = (displayModel:FindFirstChild("StationPlaque") or displayModel:WaitForChild("StockPickupAnchor")) :: BasePart
local interactionAnchors: {[string]: BasePart} = {
	Pool = Anchor("SoulHoldingPool", "PickupPointAnchor"),
	Table = tableInteract,
	Altar = Anchor("SoulConversionAltar", "BodyArrivalAnchor"),
	Shelf = Anchor("SoulCrystalDisplay", "StockPickupAnchor"),
	Sigil = submitAnchor,
}
local poolFloor = district:WaitForChild("SoulHoldingPool"):WaitForChild("PoolFloor") :: BasePart
local positions: { [string]: Vector3 } = {
	Pool = Anchor("SoulHoldingPool", "PickupPointAnchor").Position,
	Table = tableInteract.Position,
	Altar = Anchor("SoulConversionAltar", "BodyArrivalAnchor").Position,
	Shelf = Anchor("SoulCrystalDisplay", "StockPickupAnchor").Position,
	Sigil = submitAnchor.Position,
}
local function OptionalPart(root: Instance?, ...: string): BasePart?
	local current: Instance? = root
	for i = 1, select("#", ...) do
		if not current then
			return nil
		end
		local name = select(i, ...)
		current = current:FindFirstChild(name)
	end
	return if current and current:IsA("BasePart") then current else nil
end
local autoLine = district:FindFirstChild("AutomationLine")
local chutePrompt = OptionalPart(autoLine, "ChutePromptAnchor")
local chuteDropZone = OptionalPart(autoLine, "FastChuteLanding", "DropZone")
local autoOutputPrompt = OptionalPart(autoLine, "AutoRuneMachine", "OutputPromptAnchor")
local autoShelfPickup = OptionalPart(autoLine, "AutoSmelterMachine", "AutoPotionRack", "AutoShelfPickupAnchor")
local autoRuneMachine = if autoLine then autoLine:FindFirstChild("AutoRuneMachine") else nil
local autoSmelterMachine = if autoLine then autoLine:FindFirstChild("AutoSmelterMachine") else nil
local padsFolder = if autoLine then autoLine:FindFirstChild("UnlockPads") else nil
if chutePrompt then
	interactionAnchors.Chute = chutePrompt
	positions.Chute = chutePrompt.Position
end
if autoOutputPrompt then
	interactionAnchors.AutoOutput = autoOutputPrompt
	positions.AutoOutput = autoOutputPrompt.Position
end
if autoShelfPickup then
	interactionAnchors.AutoShelf = autoShelfPickup
	positions.AutoShelf = autoShelfPickup.Position
end
local function TablePose(slot: number?): CFrame
	local index = slot or 1
	local spec = tableSlotSpecs[index]
	if spec then
		return spec.pose
	end
	return tableSlotSpecs[1].pose + (Rotation.BatchOffset(index) or Vector3.zero)
end
local function ActivePaintTarget(): number
	local flatTarget: number? = (Config :: any).Paint.Brush.FlatTarget
	return if Config.Paint.Flip.RotationEnabled then Config.Paint.Brush.Target else (flatTarget or Config.Paint.Brush.Target)
end
local function SyncLocalProgressFromServer(self: Client, progress: number, _flipped: boolean?): ()
	local clamped = math.clamp(progress, 0, 1)
	if clamped >= 1 then
		self.localProgress = 1
	elseif clamped > (self.localProgress or 0) then
		self.localProgress = clamped
	end
	if (self.localTotalArea or 0) > 0 then
		local targetArea = math.max(self.localTotalArea * ActivePaintTarget(), 0.001)
		if clamped >= 1 then
			self.localArea = math.max(self.localArea or 0, targetArea)
		elseif clamped > 0 then
			self.localArea = math.max(self.localArea or 0, clamped * targetArea)
		end
	end
end
function Client.new(): Client
	local defaultBrush = TotemConfig.Get(nil).brush
	local tableView, hitView, paint = Presentation.new(), HitPresentation.new(), PaintView.new()
	local bodies = WhiteBodies.new(tableView, hitView, function(id, model)
		if model then paint:Bind(id,model) else paint:Detach(id) end
	end)
	return setmetatable(
		{
			scope = Lifecycle.new(),
			ui = UIManager.GetGameScreenGuiManager(),
			padTexts = ProcessingText.new(),
			view = paint,
			presentation = tableView,
			characterView = CharacterPresentation.new(),
			gunStrafe = ClientGunStrafe.new(),
			horror = nil,
			vfxMount = nil,
			paintCamera = PaintCamera.new(),
			visualUpload = VisualUpload.new(),
			visualClosing = false,
			hitView = hitView,
			hitState = HitRules.New(), waitingHits={},
			attackSequence = 0,
			meleeHeld = false,
			meleeTool = nil,
			combatModal = nil,
			lastAttack = 0,
			attackTarget = nil,
			comboEnds = 0,
			bodies = bodies,
			altarFx = AltarFurnace.new(furnaceMouth, shelfSign, altarSea),
			altarLoopSound = nil,
			potionShelf = PotionShelf.new(positions.Shelf),
			autoPotionShelf = PotionShelf.new(positions.AutoShelf or Vector3.new(9.50, 2.10, -25.20), "AutoPotionShelfPresentation"),
			automationView = AutomationLineView.new(district, paint),
			lastHeldId = nil,
			lastHeldKind = nil,
			lastPoolCount = nil,
			lastChuteCount = nil,
			lastPotionCount = nil,
			lastPaintSound = 0,
			snapshot = nil,
			items = {},
			paintId = nil,
			session = nil,
			drawing = false,
			finishPaint = false,
			touch = nil,
			drawPointer = nil,
			lastDrawStepAt = nil,
			rotationAnchor = nil,
			paintSamples = {},
			localCovered = {},
			localTotemCovered = {},
			localTotemCoveredCount = 0,
			localProgress = 0,
			localArea = 0,
			localTotalArea = 0,
			paintTotemId = nil,
			visualGesture = 0,
			orientation = CFrame.identity,
			sentOrientation = CFrame.identity,
			paintFlipped = false,
			lastPaint = 0,
			paintSequence = 0,
			angularSpeed = 0,
			target = nil,
			nearTable = false,
			lastSync = 0,
			synced = false,
			lastHint = 0,
			messageEnds = 0,
			touchGuiEnabled = nil,
			hiddenPlayerParts = {},
			brush3D = PaintBrush3DView.new("LocalPaintBrush3D", defaultBrush),
			remoteBrush3D = PaintBrush3DView.new("RemotePaintBrush3D", defaultBrush),
			brushNetSentAt = 0,
			brushNetVisible = false,
			brushNetPressed = false,
			pendingBrushGlow = false,
			hidePlayersScope = nil,
			padTextsBound = {},
			ignoreMouseMove = false,
			catchHardwareOrigin = false,
			completeFlash = nil,
			completeRitualEnds = nil,
			sigilFlash = nil,
			closeCameraHideWatch = nil,
			initialized = false,
			throw = nil,
			touchJump = nil,
			gun = nil,
		},
		Client
	)
end
function Client.Text(self: Client, name: string, description: GameTexts.Description?): ()
	self.ui:SetText(name, description)
end
function Client.Notice(self: Client, notice: Types.Notice): ()
	self.ui:ShowNotice(notice)
end
function Client.Carried(self: Client): { Types.ItemView }
	local list: { Types.ItemView } = {}
	for _, item in self.items do
		if item.holder == player.UserId and item.kind == "Body" then
			table.insert(list, item)
		end
	end
	table.sort(list, function(a: Types.ItemView, b: Types.ItemView): boolean
		local left, right = a.carryOrder or 0, b.carryOrder or 0
		if left ~= right then
			return left > right
		end
		return a.id < b.id
	end)
	return list
end
function Client.Held(self: Client): Types.ItemView?
	local carried = self:Carried()
	if carried[1] then
		return carried[1]
	end
	for _, item in self.items do
		if item.holder == player.UserId then
			return item
		end
	end
	return nil
end
function Client.ShoulderOccupied(self: Client): boolean
	for _, item in self.items do
		if item.holder == player.UserId and item.kind ~= "Body" then
			return true
		end
	end
	return false
end
local function StackCount(tool: Instance): number
	local count = tool:GetAttribute("StackCount")
	if typeof(count) == "number" and count > 0 then
		return count
	end
	return 1
end
function Client.Potions(self: Client): Hints.Potions
	local stored = 0
	local equipped = false
	local character = player.Character
	local backpack: Instance? = if (player :: any).FindFirstChildOfClass
		then player:FindFirstChildOfClass("Backpack")
		else nil
	local seen: { [Instance]: boolean } = {}
	local function Scan(container: Instance?, isEquipped: boolean): ()
		if not container then
			return
		end
		for _, child in container:GetChildren() do
			if not seen[child] and child:IsA("Tool") and child.Name == "Potion" then
				seen[child] = true
				stored += StackCount(child)
				if isEquipped or (character ~= nil and child.Parent == character) then
					equipped = true
				end
			end
		end
	end
	Scan(backpack, false)
	Scan(character, true)
	local sellLevel = if character then character:GetAttribute("Upgrade_sellBonus") :: number? else nil
	local reward = PersonalRules.ComputePlayerPayout(Config.Player.Economy.PotionReward * stored, sellLevel or 1)
	return { stored = stored, equipped = equipped, reward = reward }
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
local function RestoreHiddenPlayers(self: Client): ()
	if self.hidePlayersScope then
		self.hidePlayersScope:Destroy()
		self.hidePlayersScope = nil
	end
	local hidden = self.hiddenPlayerParts
	if hidden then
		for instance in hidden do
			SetHiddenTransparency(instance, 0)
		end
		table.clear(hidden)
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

local function HidePlayersForPaint(self: Client): ()
	RestoreHiddenPlayers(self)
	if not Players or not Players.GetPlayers then
		return
	end
	local hidden: { [Instance]: boolean } = self.hiddenPlayerParts or {}
	self.hiddenPlayerParts = hidden
	local hideScope = Lifecycle.new()
	self.hidePlayersScope = hideScope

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
		for _, follower in ipairs(batch or {}) do view:SetSacrifice(follower, brightness, 0) end
	else
		view:ClearSacrifice(id)
		for _, follower in ipairs(batch or {}) do view:ClearSacrifice(follower) end
	end
end

local function SnapshotBatch(items: { [string]: Types.ItemView }): { string }
	local ids = {}
	for id, item in items do
		if item.paintSlot then table.insert(ids, id) end
	end
	return ids
end

local function FlashCompletion(self: Client, id: string, batch: { string }?, effect: Config.RuneTotemFlashEffect): ()
	local previous = self.completeFlash
	if previous then SetBatchFlash(self.view, previous.id, previous.batch, nil) end
	local intensity = math.clamp(effect.intensity, 0, 1)
	self.completeFlash = { id = id, batch = batch, started = os.clock(), duration = math.max(effect.seconds, 0.05), intensity = intensity }
	SetBatchFlash(self.view, id, batch, intensity)
end

local function RestoreTableSigilFlash(self: Client): ()
	local flash = self.sigilFlash
	if not flash then
		return
	end
	for _, entry in flash.entries do
		pcall(function()
			(entry.inst :: any)[entry.prop] = entry.base
		end)
	end
	self.sigilFlash = nil
end

local function StartTableSigilFlash(self: Client): ()
	RestoreTableSigilFlash(self)
	local tbl: Instance? = tableModel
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
		self.sigilFlash = {
			started = os.clock(),
			duration = math.max(Config.Paint.Rune.CompleteSigilSeconds, 0.1),
			entries = entries,
		}
	end
end

local function TriggerCompletionRitual(self: Client, id: string, batch: { string }?, isOperator: boolean, totemId: string?): ()
	local effects = TotemConfig.Get(totemId).effects
	local flash = TotemConfig.IsFlashEnabled(effects.completionFlash)
	local viewAny = self.view :: any
	if viewAny.ActivateAll then
		viewAny:ActivateAll(id, flash)
		for _, follower in ipairs(batch or {}) do
			viewAny:ActivateAll(follower, flash)
		end
	end
	if viewAny.PlayCompleteBurst then
		local model = if self.bodies then self.bodies:GetPaintModel(id) else nil
		viewAny:PlayCompleteBurst(id, model)
	end
	if flash then FlashCompletion(self, id, batch, effects.completionFlash) end
	StartTableSigilFlash(self)
	if effects.completionSound.enabled then
		Sound.Play(effects.completionSound.name)
	end
	if isOperator then
		local presAny = self.presentation :: any
		if presAny.StartTremor then
			presAny:StartTremor(Config.Paint.Rune.CompleteTremorSeconds, Config.Paint.Rune.CompleteTremorAmplitude)
		end
		self.completeRitualEnds = os.clock() + Config.Paint.Rune.CompleteTremorSeconds
	end
end

local function FollowAltarBatch(self: Client, id: string, altarIntakeEnds: number, batchEnds: number?): ()
	local ends = (batchEnds or altarIntakeEnds) + Physics.AltarToss.CameraPulseSeconds
	self.paintCamera:FollowToss(ends, function(): Vector3
		local mouth = furnaceMouth.WorldPosition
		local torso = self.bodies:GetVisualPart(id, "UpperTorso")
		local now = workspace:GetServerTimeNow()
		if torso and torso:IsDescendantOf(workspace) and now < altarIntakeEnds then
			local blend = math.clamp(1 - (altarIntakeEnds - now) / Physics.AltarToss.TableLandingSeconds, 0, 1)
			return torso.Position:Lerp(mouth, blend)
		end
		return mouth
	end)
end

local function FlushLocalBrushHide(self: Client): ()
	if self.brush3D then
		self.brush3D:Hide()
	end
	if self.brushNetVisible and self.session then
		Net.FireRequest({
			action = "PaintBrush",
			session = self.session,
			brushVisible = false,
		})
	end
	self.brushNetVisible = false
	self.brushNetPressed = false
	self.pendingBrushGlow = false
end

local function ResolveBrushAttachment(self: Client, pointer: Vector2): (Vector3?, Vector3?)
	local id = self.paintId
	local camera = workspace.CurrentCamera
	local display = self.presentation
	local model, geometry = display.model, display.geometry
	if not id or not camera or not model or not geometry or self.bodies:GetPaintModel(id) ~= model then
		return nil, nil
	end

	local basePose = TablePose()
	local resolver = PaintBrush.Resolver(model, camera, basePose, geometry, display.orientation)
	local tipWorld: Vector3? = nil
	local frame = self.brushFrame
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

function Client.ExitView(self: Client, altarIntakeEnds: number?): ()
	local id = self.paintId
	if not id then
		return
	end
	FlushLocalBrushHide(self)
	self.paintId, self.paintBatch = nil, nil
	self.paintReadyAt = nil
	self.paintTotemId = nil
	self.paintAssist, self.paintAssistChangedAt = nil, nil
	local curved = self.view.curved
	if curved then curved:SetAssistPart(id, nil, false) end
	self.view:SetAssistEffect(nil, nil, nil)
	self.paintAssistVisible = nil
	self.paintAssistIndex, self.paintAssistCoverage = nil, nil
	self.completeRitualEnds = nil
	self.paintFlipped = false
	self.visualUpload:Clear()
	self.visualClosing = false
	self.session = nil
	self.drawing = false
	self.finishPaint = false
	self.pointer, self.brushFrame = nil, nil
	self.drawPointer, self.lastDrawStepAt = nil, nil
	self.pointerOrigin, self.hardwareOrigin = nil, nil
	self.ignoreMouseMove, self.catchHardwareOrigin = false, false
	table.clear(self.paintSamples)
	if self.localCovered then table.clear(self.localCovered) end
	if self.localTotemCovered then table.clear(self.localTotemCovered) end
	self.localTotemCoveredCount = 0
	self.localProgress, self.localArea, self.localTotalArea = 0, 0, 0
	self.pendingCoverage = nil
	self.touch = nil
	self.rotationAnchor = nil
	self.angularSpeed = 0
	if altarIntakeEnds then
		FollowAltarBatch(self, id, altarIntakeEnds)
	elseif not self.paintCamera.follow then
		self.paintCamera:Exit()
	end
	if not self.paintCamera.follow then
		RestoreHiddenPlayers(self)
	end
	self:Text("HintText", nil)
	self.lastHint = 0
	local touchGui = player:WaitForChild("PlayerGui"):FindFirstChild("TouchGui")
	if touchGui and touchGui:IsA("ScreenGui") and self.touchGuiEnabled ~= nil then
		touchGui.Enabled = self.touchGuiEnabled
	end
	self.touchGuiEnabled = nil
	self.ui:SetPainting(false)
end
function Client.EnterView(self: Client, id: string, session: string, frames: Types.BodyPose?, batch: { string }?, totemId: string?, readyAt: number?): ()
	if self.session == session then return end
	ClientPreloadManager.Promote("Processing")
	local continuing = self.paintId ~= nil and readyAt ~= nil
	if self.paintId and not continuing then
		self:ExitView()
	end
	local camera = workspace.CurrentCamera
	if not camera then
		return
	end
	self:CancelHitFeedback()
	local previousId = self.paintId
	if previousId then
		local curved = self.view.curved
		if curved then
			curved:SetAssistPart(previousId, nil, false)
		end
	end
	self.view:SetAssistEffect(nil, nil, nil)
	self.paintAssist, self.paintAssistChangedAt = nil, nil
	self.paintAssistVisible = nil
	self.paintAssistIndex, self.paintAssistCoverage = nil, nil
	local item = self.items[id]
	self.paintId, self.session, self.paintBatch = id, session, batch
	self.paintReadyAt = readyAt
	self.paintTotemId = totemId or (if item then item.totemId else nil) or TotemConfig.GetDefaultId()
	if self.brush3D then self.brush3D:SetStyle(TotemConfig.Get(self.paintTotemId).brush) end
	self.completeRitualEnds = nil
	self.visualUpload:Begin(session)
	self.visualClosing = false
	self.pendingCoverage = nil
	table.clear(self.paintSamples)
	self.drawing, self.finishPaint = false, false
	self.pointer, self.brushFrame, self.touch = nil, nil, nil
	self.drawPointer, self.lastDrawStepAt = nil, nil
	self.pointerOrigin, self.hardwareOrigin = nil, nil
	self.rotationAnchor, self.angularSpeed = nil, 0
	self.paintSequence = 0
	self.lastPaint = os.clock()
	self.ignoreMouseMove, self.catchHardwareOrigin = false, false
	if self.localCovered then table.clear(self.localCovered) else self.localCovered = {} end
	if self.localTotemCovered then table.clear(self.localTotemCovered) else self.localTotemCovered = {} end
	self.localTotemCoveredCount = 0
	local initialProgress = if item then math.clamp(item.progress, 0, 1) else 0
	local paintModel = self.bodies:GetPaintModel(id)
	local totalArea = 0
	if paintModel and typeof(paintModel) == "Instance" and paintModel:GetAttribute("SurfaceVersion") ~= Curve.Version then
		totalArea = Surface.Total(paintModel)
	end
	self.localTotalArea = totalArea
	self.localProgress = 0
	self.localArea = 0
	SyncLocalProgressFromServer(self, initialProgress, false)
	local viewAny = self.view :: any
	if viewAny.SetTotem then
		viewAny:SetTotem(id, self.paintTotemId)
	end
	if viewAny.SetAlwaysVisible then
		viewAny:SetAlwaysVisible(id, true)
	end
	if viewAny.Warmup then
		viewAny:Warmup(id)
	end
	self.paintFlipped = false
	self.orientation, self.sentOrientation = CFrame.identity, CFrame.identity
	if not continuing then self.presentation:SetFlipped(false, false) end
	if UserInputService.MouseEnabled then
		local inset = GuiService:GetGuiInset()
		self.pointer = UserInputService:GetMouseLocation() - inset
	end
	if frames and self.presentation.model == self.bodies:GetPaintModel(id) then
		self.presentation.targetBodyPose = frames
	end
	if continuing then return end
	local touchGui = player:WaitForChild("PlayerGui"):FindFirstChild("TouchGui")
	if touchGui and touchGui:IsA("ScreenGui") then
		self.touchGuiEnabled = touchGui.Enabled
		touchGui.Enabled = false
	end
	self.paintCamera:EnterMarker(tableModel, Rotation.CameraPose(tablePlacement.Position, 1), 45)
	HidePlayersForPaint(self)
	self.ui:SetPainting(true)
end
local function PulseSwingTrail(tool: Tool?): ()
	local trail = tool and tool:FindFirstChild("SwingTrail", true)
	if trail and trail:IsA("Trail") then
		trail.Enabled = true
		task.delay(Config.Combat.Melee.SwingTrailSeconds, function(): ()
			if trail.Parent then trail.Enabled = false end
		end)
	end
end

local function RejectMeleeTarget(self: Client, id: string, sequence: number, prediction: HitRules.Prediction): ()
	self.bodies:Reject(id, player.UserId, sequence)
	if prediction.playedAt then
		self.hitView:RejectPose(id, prediction.playedAt)
	end
end

function Client.IsCombatInputAllowed(self: Client): boolean
	return self.initialized and not self.paintId and not self.visualClosing and not self:ShoulderOccupied()
		and not UIManager.HasShowingWindow() and not GuiService.MenuIsOpen
		and not (self.combatModal and self.combatModal.Visible)
		and not (self.horror and self.horror:IsActionBlocked())
end

function Client.CancelHitFeedback(self: Client): ()
	self.meleeHeld, self.meleeTool = false, nil
	for sequence, prediction in self.hitState.pending do
		if not prediction.resolved then
			if prediction.targets then
				for id in prediction.targets do
					RejectMeleeTarget(self, id, sequence, prediction)
				end
			elseif prediction.target then
				RejectMeleeTarget(self, prediction.target, sequence, prediction)
			end
			prediction.resolved = true
		end
	end
	self.hitView:ResetCamera()
end

function Client.HitFeedback(self: Client, now: number, final: boolean, upgrade: boolean): ()
	if self.paintId or self:ShoulderOccupied() then return end
	local character = player.Character
	local humanoid = character and character:FindFirstChildOfClass("Humanoid")
	local weapon = PersonalRules.FindWeapon(character)
	if not humanoid or humanoid.Health <= 0 or not weapon then return end
	local level = PersonalRules.WeaponLevel(weapon.Name)
	if level and PersonalRules.IsMeleeWeapon(level) then
		if not self:IsCombatInputAllowed() or now - self.lastAttack > Config.Combat.HitFeedback.Window then return end
		self.characterView:HitStop(now, final)
	end
	if not self.bodies.pureModel then self.hitView:Shake(now, final, upgrade) end
	Sound.Play(if final then "BodyStun" else "HitImpact")
end

function Client.Attack(self: Client, now: number, tool: Tool, level: number): ()
	local tier = PersonalRules.GetWeaponTier(level)
	if now < self.lastAttack + tier.fireInterval then return end
	self.lastAttack = now
	self.characterView:Swing(player.UserId, now, Config.Assets.Animations.R15.WeaponSlash)
	PulseSwingTrail(tool)
	Sound.Play("AttackSwing")
	self.attackSequence += 1
	HitRules.Begin(self.hitState, self.attackSequence, nil, now + Config.Combat.Melee.Windup, now + Config.Combat.HitFeedback.PredictionLifetime, true, level)
end

function Client.SetAttackHeld(self: Client, held: boolean): ()
	if not held then
		self.meleeHeld = false
		if self.gun then self.gun:SetFireHeld(false) end
		return
	end
	local tool = PersonalRules.FindWeapon(player.Character)
	local level = if tool then PersonalRules.WeaponLevel(tool.Name) else nil
	if not tool or not level or not self:IsCombatInputAllowed()
		or (self.worldInteraction and self.worldInteraction:IsInputBlocked())
	then
		return
	end
	if self.meleeTool and self.meleeTool ~= tool then self:CancelHitFeedback() end
	if PersonalRules.IsMeleeWeapon(level) then
		if self.gun then self.gun:SetFireHeld(false) end
		self.meleeHeld, self.meleeTool = true, tool
		self:UpdateMelee(workspace:GetServerTimeNow())
	elseif self.gun then
		self.gun:SetFireHeld(true)
	end
end

local function SelectMeleeTargets(self: Client, pose: CFrame, range: number): { {id: string, position: Vector3, distance: number} }
	local matches: { {id: string, position: Vector3, distance: number} } = {}
	for id, item in self.items do
		if item.kind ~= "Body" or item.location ~= "Street" or item.hits >= Config.Npc.Street.StunHits then continue end
		local model = item.model
		if not model or not model.Parent then continue end
		local part = self.bodies:GetVisualPart(id, "UpperTorso")
			or self.bodies:GetVisualPart(id, "HumanoidRootPart") or model.PrimaryPart
		if not part then continue end
		local position = part.Position
		local distance = MeleeHitbox.GetTargetDistance(pose, position, range)
		if distance ~= nil then
			table.insert(matches, { id = id, position = position, distance = distance })
		end
	end
	if self.horror then
		for _, hTarget in self.horror:GetCombatTargets() do
			local distance = MeleeHitbox.GetTargetDistance(pose, hTarget.position, range)
			if distance ~= nil then
				table.insert(matches, { id = hTarget.id, position = hTarget.position, distance = distance })
			end
		end
	end
	table.sort(matches, function(a, b): boolean
		if a.distance == b.distance then return a.id < b.id end
		return a.distance < b.distance
	end)
	return matches
end

function Client.UpdateMelee(self: Client, now: number): ()
	HitRules.Prune(self.hitState, now)
	local tool = self.meleeTool
	if not tool then return end
	local character = player.Character
	local humanoid = character and character:FindFirstChildOfClass("Humanoid")
	local root = character and character:FindFirstChild("HumanoidRootPart")
	local level = PersonalRules.WeaponLevel(tool.Name)
	if not self:IsCombatInputAllowed() or not character or tool.Parent ~= character
		or PersonalRules.FindWeapon(character) ~= tool or not humanoid or humanoid.Health <= 0
		or not root or not root:IsA("BasePart") or not level or not PersonalRules.IsMeleeWeapon(level)
	then
		self:CancelHitFeedback()
		return
	end
	for sequence, prediction in self.hitState.pending do
		if prediction.resolved or not prediction.deferred or prediction.played or now < prediction.due then continue end
		if prediction.weaponLevel ~= level then
			prediction.resolved = true
			continue
		end
		prediction.played, prediction.playedAt = true, now
		local pose = root.CFrame
		local matches = SelectMeleeTargets(self, pose, PersonalRules.GetWeaponTier(level).range)
		local targetIds: { string } = {}
		for index = 1, math.min(#matches, Config.Combat.Melee.MaxTargets) do
			table.insert(targetIds, matches[index].id)
		end
		HitRules.SetTargets(self.hitState, sequence, targetIds)
		for index, id in targetIds do
			local position = matches[index].position
			local delta = position - pose.Position
			local flatDelta = Vector3.new(delta.X, 0, delta.Z)
			local direction = if flatDelta.Magnitude > 0.001 then flatDelta.Unit else pose.LookVector
			if string.sub(id, 1, 7) == "Horror:" then
				if not self.bodies.pureModel then self.hitView:Burst(id, position, direction, false, now) end
				continue
			end
			local item = self.items[id]
			local model = item.model
			if not model then continue end
			local predictedHits = math.min(item.hits + 1, Config.Npc.Street.StunHits - 1)
			self.bodies:TrackPrediction(id, sequence, prediction)
			if not self.bodies:Hit(id, player.UserId, sequence, item.version + 1, predictedHits, direction, position, now, false, true) then
				self.hitView:Play(id, model, predictedHits, direction, now)
			end
			if not self.bodies.pureModel then self.hitView:Burst(id, position, direction, false, now) end
		end
		if #targetIds > 0 then self:HitFeedback(now, false, false) end
		Net.FireRequest({
			action = "Attack", attackSequence = sequence, attackPose = pose,
			target = targetIds[1], targets = if #targetIds > 0 then targetIds else nil,
		})
	end
	if self.meleeHeld then self:Attack(now, tool, level) end
end

function Client.OnHit(self: Client, notice: Types.Notice): ()
	local id,version,hits,started,direction,position=notice.id,notice.version,notice.hits,notice.started,notice.direction,notice.position
	if not id or not version or not hits or not started or not direction or not position then return end
	local item=self.items[id]
	local now=workspace:GetServerTimeNow()
	local age=now-started
	if not item or not item.model or not item.model.Parent then
		if age < Config.Combat.HitFeedback.HealthSeconds and #self.waitingHits<32 then table.insert(self.waitingHits,notice) end
		return
	end
	if age >= 0 and age < Config.Combat.HitFeedback.HealthSeconds and item.location == "Street"
		and item.hits < Config.Npc.Street.StunHits and (item.version <= version or (item.hits == hits and item.hp == notice.hp))
	then
		UIManager.GetTargetGuiManager():ShowHit(id, version, hits, started, self.bodies:GetVisualPart(id, "Head"), notice.hp, notice.maxHp)
	end
	if not self.bodies:AcceptNotice(id,version,hits,started) then return end
	local localActor=notice.actor==player.UserId
	local prediction=if localActor and notice.attackSequence then self.hitState.pending[notice.attackSequence] else nil
	local predictedTarget = prediction ~= nil and HitRules.MatchesTarget(prediction, id)
	if prediction and prediction.retired and predictedTarget and hits<Config.Npc.Street.StunHits then return end
	if prediction and not predictedTarget and not prediction.targets and notice.attackSequence then self.bodies:Reject(prediction.target,player.UserId,notice.attackSequence) end
	local previous= self.hitState.versions[id] or 0
	local replay=HitRules.Confirm(self.hitState,id,version,if localActor then notice.attackSequence else nil)
	if version<=previous then return end
	if Config.System.DebugAttackLog and localActor then
		print(string.format("[Attack][Client] HitConfirm seq=%s id=%s hp=%s/%s hits=%d replay=%s",
			tostring(notice.attackSequence), id, tostring(notice.hp), tostring(notice.maxHp), hits, tostring(replay)))
	end
	-- 正确目标修正现有脉冲；地面交接由含落点的权威 ItemView 启动。
	local final=hits>=Config.Npc.Street.StunHits
	if final then self.hitView:Remove(id) end
	if age<0 or age>Config.Combat.HitFeedback.SecondPoseSeconds then return end
	if item.location=="Street" and item.hits<Config.Npc.Street.StunHits and item.version<=version then
		local managed=self.bodies:Hit(id,notice.actor or 0,notice.attackSequence,version,hits,direction,position,started,true,replay)
		if not managed and replay and not final then self.hitView:Play(id,item.model,hits,direction,started) end
	end
	if replay then
		if not self.bodies.pureModel and age<(if final then Config.Combat.HitFeedback.FinalEffectSeconds else Config.Combat.HitFeedback.EffectSeconds) then self.hitView:Burst(id,position,direction,final,started) end
	end
	if localActor then
		if final and prediction and prediction.deferred then
			if self.meleeTool and not prediction.finalFeedbackPlayed then
				prediction.finalFeedbackPlayed = true
				self:HitFeedback(now, true, false)
			end
		elseif replay then
			self:HitFeedback(now, final, false)
		end
	end
end
function Client.OnNotice(self: Client, notice: Types.Notice): ()
	if notice.kind=="Hit" then self:OnHit(notice); return end
	if notice.kind == "RemoteBulletsFired" then
		if self.gun then
			self.gun:OnRemoteBulletsFired(notice)
		end
		return
	end
	if notice.kind == "BulletExplosion" then
		if self.gun then
			self.gun:OnBulletExplosion(notice)
		end
		return
	end
	if notice.kind == "AttackResult" then
		local sequence = notice.attackSequence
		local prediction = if sequence then self.hitState.pending[sequence] else nil
		if sequence and prediction then
			if notice.hit ~= true or notice.acceptedTargets then
				local accepted: { [string]: boolean } = {}
				if notice.hit and notice.acceptedTargets then
					for _, id in notice.acceptedTargets do accepted[id] = true end
				end
				if prediction.targets then
					for id in prediction.targets do
						if not accepted[id] then RejectMeleeTarget(self, id, sequence, prediction) end
					end
				elseif prediction.target and not accepted[prediction.target] then
					RejectMeleeTarget(self, prediction.target, sequence, prediction)
				end
			end
			if notice.hit == true then prediction.resolved = true end
			HitRules.Result(self.hitState, sequence, notice.hit == true)
		end
		return
	end
	if notice.kind == "Swing" then
		local actor = notice.actor
		if not actor or actor == player.UserId then return end
		if actor <= 0 then
			if notice.position then Sound.Play("AttackSwing", notice.position) end
			return
		end
		local other = Players:GetPlayerByUserId(actor)
		local character = other and other.Character
		PulseSwingTrail(PersonalRules.FindWeapon(character))
		local root = character and character:FindFirstChild("HumanoidRootPart")
		if root and root:IsA("BasePart") then Sound.Play("AttackSwing", root.Position) end
		return
	end
	if (notice.kind == "State" or notice.kind == "Delta") and notice.snapshot then
		local snapshot = notice.snapshot
		if self.snapshot and snapshot.revision < self.snapshot.revision then
			return
		end
		if notice.kind == "Delta" and (not self.snapshot or snapshot.revision > self.snapshot.revision + 1) then
			self.synced=false
			Net.FireRequest({action="Sync"})
			return
		end
		if notice.kind == "Delta" then
			local merged = table.clone(self.items)
			for _, id in ipairs(notice.removed or {}) do merged[id] = nil end
			for _, item in snapshot.items do merged[item.id] = item end
			snapshot.items = {}
			for _, item in merged do table.insert(snapshot.items, item) end
		end
		local prevAutoShelf = if self.snapshot then self.snapshot.autoShelfItems else nil
		self.snapshot = snapshot
		local animate = notice.kind == "Delta" and self.synced
		self.potionShelf:Apply(snapshot.shelfItems, animate, os.clock())
		if animate and notice.altarOutput then
			self:PlayAltarOutput(notice.altarOutput, snapshot.shelfItems)
		end
		if self.autoPotionShelf then
			self.autoPotionShelf:Apply(snapshot.autoShelfItems or {}, notice.kind == "Delta" and self.synced, os.clock())
		end
		if self.UpdateAutomationViews then
			self:UpdateAutomationViews(snapshot)
		end
		if snapshot.bodyPose and (self.paintId == nil or self.paintId == snapshot.tableId) then
			self.presentation.targetBodyPose = snapshot.bodyPose
		end
		local nextItems: { [string]: Types.ItemView } = {}
		for _, item in snapshot.items do
			nextItems[item.id] = item
		end
		local addedFollowers = {}
		for id, prior in self.items do
			local current = nextItems[id]
			if prior.paintSlot and current and current.location == "Pool" then
				self.view:Remove(id)
			end
		end
		for id, current in nextItems do
			local prior = self.items[id]
			local toss = current.altarToss
			if animate and toss and (not prior or not prior.altarToss or prior.altarToss.landEnds ~= toss.landEnds) then
				self.altarFx:ScheduleIntake(id, toss.landEnds)
			end
			if current.paintSlot and (not prior or not prior.paintSlot) then
				table.insert(addedFollowers, id)
			end
		end
		self.bodies:UpdateState(nextItems,snapshot.bodyPose)
		do
			local viewAny = self.view :: any
			for id, current in nextItems do
				if current.totemId and viewAny.SetTotem then
					viewAny:SetTotem(id, current.totemId)
				end
				if (current.location == "Table" or current.location == "AutoRune") and viewAny.SetAlwaysVisible then
					viewAny:SetAlwaysVisible(id, true)
				end
				if (current.stage == "Painted" or (current.progress or 0) >= 1) and viewAny.ActivateAll then
					viewAny:ActivateAll(id, false)
				end
			end
		end
		if snapshot.painter ~= player.UserId then
			if Config.Paint.Flip.RotationEnabled then
				self.presentation.targetOrientation = snapshot.paintOrientation or CFrame.identity
			else
				self.presentation:SetFlipped(false, false)
			end
		elseif not Config.Paint.Flip.RotationEnabled and self.paintId ~= nil and self.paintId == snapshot.tableId then
			self.presentation:SetFlipped(false, false)
		end
		for _,item in nextItems do
			if item.kind ~= "Body" and item.model then self.view:Bind(item.id,item.model) end
		end
		for id in self.items do
			if not nextItems[id] then
				self.view:Remove(id)
				self.hitView:Remove(id)
				self.hitState.versions[id]=nil
			end
		end
		for id,item in nextItems do
			if item.location~="Street" or item.hits>=Config.Npc.Street.StunHits then self.hitView:Remove(id) end
		end
		local previousItems = self.items
		self.items = nextItems
		local paintId = self.paintId
		if paintId and paintId == snapshot.tableId and self.session == snapshot.session then
			self.paintBatch = SnapshotBatch(nextItems)
			local previousCenter, center = previousItems[paintId], nextItems[paintId]
			if previousCenter and previousCenter.paintSlot and center then
				SyncLocalProgressFromServer(self, center.progress, false)
			end
		end
		if self.automationView then
			self.automationView:OnSnapshot(snapshot, previousItems, nextItems, prevAutoShelf, animate, os.clock())
		end
		local currentHeld = self:Held()
		local currentHeldId = currentHeld and currentHeld.id
		local currentHeldKind = currentHeld and currentHeld.kind
		local lastId = self.lastHeldId
		local lastKind = self.lastHeldKind
		local lastPool = self.lastPoolCount or snapshot.pool
		local lastChute = self.lastChuteCount or (snapshot.chuteQueue or 0)
		local currentChute = snapshot.chuteQueue or 0
		if lastId ~= currentHeldId then
			-- 首次快照和重排只更新基线；增减叠放时按持有者迁移反馈一次。
			local priorTop = if currentHeld then previousItems[currentHeld.id] else nil
			local remainingTop = if lastId then nextItems[lastId] else nil
			if animate and currentHeld and (not priorTop or priorTop.holder ~= player.UserId) then
				if currentHeldKind == "Body" then
					if snapshot.pool < lastPool then
						Sound.Play("PoolRetrieve", positions.Pool)
					else
						Sound.Play("BodyPickup")
					end
				end
			elseif animate and lastId and (not remainingTop or remainingTop.holder ~= player.UserId) then
				if lastKind == "Body" then
					local released = nextItems[lastId]
					-- 出手瞬间位置是 Thrown，落地或入池音效等落稳后再播。
					if not released or released.location ~= "Thrown" then
						if snapshot.pool > lastPool then
							Sound.Play("PoolDeposit", positions.Pool)
						elseif currentChute > lastChute then
							Sound.Play("PoolDeposit", positions.Chute or positions.Pool)
						elseif not released or released.location ~= "Altar" then
							Sound.Play("BodyDrop")
						end
					end
				end
			end
			self.lastHeldId = currentHeldId
			self.lastHeldKind = currentHeldKind
		end
		self.lastPoolCount = snapshot.pool
		self.lastChuteCount = currentChute
		for id, item in nextItems do
			local previous = previousItems[id]
			if animate and previous and previous.location == "Thrown" and item.location ~= "Thrown" and item.kind == "Body" then
				if item.location == "Pool" then
					Sound.Play("PoolDeposit", positions.Pool)
				elseif item.location == "Chute" then
					Sound.Play("PoolDeposit", positions.Chute or positions.Pool)
				elseif item.location == "Ground" then
					local started = if previous.toss then previous.toss.started else nil
					if not self.bodies:HasManualImpactPlayed(id, started) then
						local model = item.model
						Sound.Play("BodyDrop", if model then model:GetPivot().Position else nil)
					end
				end
			end
		end
		for id, previous in previousItems do
			if animate and previous.location == "Thrown" and previous.kind == "Body" and not nextItems[id] and currentChute > lastChute then
				Sound.Play("PoolDeposit", positions.Chute or positions.Pool)
				break
			end
		end
		local waiting=self.waitingHits
		self.waitingHits={}
		for _,hit in waiting do self:OnHit(hit) end
		table.clear(self.characterView.carriers)
		for _, item in nextItems do
			if item.holder and item.kind == "Body" then self.characterView.carriers[item.holder] = true end
		end
		if self.paintId and (snapshot.painter ~= player.UserId or snapshot.session ~= self.session) then
			local body = nextItems[self.paintId]
			self:ExitView(if body and body.altarToss then body.altarToss.landEnds else nil)
		end
		if snapshot.painter == nil or snapshot.painter == player.UserId then
			if self.remoteBrush3D then
				self.remoteBrush3D:Hide()
			end
		end
	elseif notice.kind == "PaintBrush" then
		if notice.actor == player.UserId then
			return
		end
		if self.remoteBrush3D then
			if notice.brushVisible then
				local item = if notice.id then self.items[notice.id] else nil
				local totemId = notice.totemId or (if item then item.totemId else nil)
				self.remoteBrush3D:SetStyle(TotemConfig.Get(totemId).brush)
			end
			self.remoteBrush3D:SetRemoteState(
				notice.brushTip,
				notice.brushNormal,
				notice.brushPressed == true,
				notice.brushVisible == true,
				notice.brushGlow == true
			)
		end
	elseif notice.kind == "SyncComplete" then
		self.synced = true
	elseif notice.kind == "PaintPose" and notice.id then
		-- 本地笔迹逐帧保留，确认不擦除；操作者的角度始终由本地输入驱动。
		local snapshot = self.snapshot
		local isOperator = notice.id == self.paintId and notice.session == self.session
		local isCurrentTable = snapshot and notice.id == snapshot.tableId and notice.session == snapshot.session
		if not isOperator and not isCurrentTable then return end
		local item = self.items[notice.id]
		if notice.totemId then
			local viewAny = self.view :: any
			if viewAny.SetTotem then
				viewAny:SetTotem(notice.id, notice.totemId)
			end
		end
		if item then
			local before = item.progress
			item.progress = notice.progress or before
			if not isOperator and before < 1 and item.progress >= 1 then
				TriggerCompletionRitual(self, notice.id, SnapshotBatch(self.items), false, notice.totemId or item.totemId)
			end
			if isOperator then
				SyncLocalProgressFromServer(self, item.progress, false)
			end
		end
		if isOperator and self.pendingCoverage and notice.sequence == self.pendingCoverage.sequence then self.pendingCoverage=nil end
		if isOperator and notice.paintAssist then
			if not self.paintAssist or notice.paintAssist.coveredCount > self.paintAssist.coveredCount then
				self.paintAssistChangedAt = os.clock()
			end
			self.paintAssist = notice.paintAssist
		end
		if not isOperator then
			if Config.Paint.Flip.RotationEnabled then
				self.presentation.targetOrientation = notice.orientation or CFrame.identity
			else
				self.presentation:SetFlipped(false, false)
			end
			if Config.Paint.Flip.PhysicsEnabled and notice.bodyPose then
				self.presentation.targetBodyPose = notice.bodyPose
			end
		end
	elseif notice.kind == "VisualDelta" and notice.id and notice.segments then
		local item = self.items[notice.id]
		if not item then return end
		self.view:Apply(notice.id,notice.segments)
		for _, id in ipairs(notice.paintBatch or {}) do
			self.view:Apply(id, notice.segments)
		end
		if notice.session == self.session and notice.sequence then self.visualUpload:Ack(notice.sequence) end
		local snapshot = self.snapshot
		local isOperator = notice.id == self.paintId and notice.session == self.session
		local isCurrentTable = snapshot and notice.id == snapshot.tableId and notice.session == snapshot.session
		if not isOperator and isCurrentTable and Config.Paint.Flip.PhysicsEnabled and notice.bodyPose then
			self.presentation.targetBodyPose = notice.bodyPose
		end
	elseif notice.kind == "VisualSnapshot" and notice.id and notice.segments then
		local item = self.items[notice.id]
		if not item then return end
		self.view:Apply(notice.id,notice.segments)
	elseif notice.kind == "VisualRejected" and notice.session == self.session then
		self.visualUpload.blocked=true
		self.drawing=false
		self.brushFrame = nil
		self.visualClosing=true
		if notice.id then self.view:Remove(notice.id) end
		Net.FireRequest({action="EndPaint",session=self.session,sequence=notice.sequence or self.visualUpload.acked})
		self.synced=false
		self.lastSync=0
		self:Notice(if notice.textId or notice.text then notice else {kind = "Message", textId = "PaintSyncFailed"})
		self.messageEnds=os.clock()+10
	elseif notice.kind == "FinishPaint" and notice.session == self.session then
		if self.paintId then
			TriggerCompletionRitual(self, self.paintId, self.paintBatch, true, self.paintTotemId)
		end
		self.pendingCoverage=nil
		table.clear(self.paintSamples)
		self.sentOrientation=self.orientation
		if not self.visualClosing then self.visualUpload.continuePaint = true end
		self:RequestPaintEnd()
	elseif notice.kind == "BeginPaint" and notice.id and notice.session then
		self:EnterView(notice.id, notice.session, notice.bodyPose, notice.paintBatch, notice.totemId, notice.readyAt)
		self.paintAssist = notice.paintAssist
		self.paintAssistChangedAt = os.clock()
	elseif (notice.kind == "EndPaint" or notice.kind == "PaintDepart") and notice.session == self.session then
		local id = notice.id or self.paintId
		if id and (notice.altarToss or notice.started) then
			local item = self.items[id]
			if item then
				item.location = "Altar"
				item.stage = "Converting"
				item.altarToss = notice.altarToss or item.altarToss
				if self.synced and notice.altarToss then self.altarFx:ScheduleIntake(id, notice.altarToss.landEnds) end
				item.altarTossStarted = notice.started or (if notice.altarToss then notice.altarToss.started else item.altarTossStarted)
				if self.bodies and self.bodies.Bind then
					self.bodies:Bind(item)
				end
			end
		end
		if notice.kind == "PaintDepart" then
			if id and notice.altarToss then FollowAltarBatch(self, id, notice.altarToss.landEnds, notice.altarBatchEnds) end
		else
			self:ExitView(if notice.altarToss then notice.altarToss.landEnds else nil)
		end
	elseif notice.kind == "Message" and (notice.textId or notice.text) then
		self:Notice(notice)
		self.messageEnds = os.clock() + 3
		if notice.textId == "CoinsAwarded" then
			Sound.Play("CoinReward")
		elseif notice.textId == "FacilityUnlocked" then
			Sound.Play("PaintComplete")
		end
	end
end
function Client.RequestPaintEnd(self: Client): ()
	if not self.paintId or self.visualClosing then return end
	FlushLocalBrushHide(self)
	self.visualClosing=true
	self.visualUpload.closing=true
	-- 退出按钮只触发收尾，待发覆盖点已记录各自的落笔姿态。
	self.finishPaint=self.drawing or self.finishPaint
	self.drawing=false
	self.brushFrame = nil
	self.drawPointer, self.lastDrawStepAt = nil, nil
	self.touch=nil
	self.rotationAnchor=nil
	self.angularSpeed=0
end
function Client.TakeTable(self: Client): ()
	if self.paintId or self:Held() or not self.nearTable then
		return
	end
	Net.FireRequest({ action = "TakeTable" })
end
local function PaintControl(anchor: Vector2, pointer: Vector2, viewport: Vector2): Vector2
	return Rotation.Velocity(pointer - anchor, viewport)
end
-- 松手后笔尖是指针原点。系统光标不能搬到喷口，之后只累加硬件鼠标位移。
local function PointerFromHardware(self: Client, hardware: Vector2): Vector2
	local origin, hardwareOrigin = self.pointerOrigin, self.hardwareOrigin
	if origin and hardwareOrigin then
		return origin + (hardware - hardwareOrigin)
	end
	return hardware
end
local function HardwareFromPointer(self: Client): Vector2?
	local pointer = self.pointer
	if not pointer then
		return nil
	end
	local origin, hardwareOrigin = self.pointerOrigin, self.hardwareOrigin
	if origin and hardwareOrigin then
		return hardwareOrigin + (pointer - origin)
	end
	return pointer
end
local function SnapPointerToBrush(self: Client, hardware: Vector2): ()
	local frame = self.brushFrame
	local tip = if frame then frame.tip else self.pointer
	if not tip then
		return
	end
	self.pointer = tip
	self.pointerOrigin = tip
	self.hardwareOrigin = hardware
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
local function WarpMouseToTip(self: Client, tip: Vector2): boolean
	local target = tip + ReadInset()
	self.ignoreMouseMove = true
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
	self.ignoreMouseMove = false
	return false
end

-- 在入队上报前按客户端本地已覆盖集合去重，并返回本帧新增覆盖面积供客户端即时推进进度条。
local function FilterNewCoverageSamples(
	self: Client,
	model: Model,
	samples: { Types.Sample },
	basePose: CFrame?,
	geometry: Rotation.Geometry?,
	displayedOrientation: CFrame?,
	cameraOrigin: Vector3?,
	flatSide: number?
): ({ Types.Sample }, number)
	if typeof(model) ~= "Instance" then
		return samples, 0
	end
	if model:GetAttribute("SurfaceVersion") == Curve.Version then
		local totemCovered: { [number]: boolean } = self.localTotemCovered or {}
		self.localTotemCovered = totemCovered
		local mask = MaskData.Get(self.paintTotemId)
		local brushRadius = Config.Paint.Brush.Radius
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
			local assists = self.paintAssist and self.paintAssist.samples
			if added == 0 and assists then
				local radiusSq = Config.Paint.Brush.AssistTraceRadius ^ 2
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
	local covered: { [string]: boolean } = self.localCovered or {}
	self.localCovered = covered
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
		local _, added = Surface.Stamp(part, ink, covered, flatSide)
		local sampleDistance: number? = nil
		if previous and not previous.packedInk and not sample.packedInk and previous.part == sample.part and previous.face == sample.face then
			if curved then
				local start = Curve.Point(part, previous)
				local finish = Curve.Point(part, sample)
				local distance = (finish - start).Magnitude
				sampleDistance = distance
				if distance < Config.Paint.Brush.Radius * 3 then
					local steps = math.ceil(distance / (Config.Paint.Brush.Radius * 0.5))
					for index = 1, steps - 1 do
						local intermediate = Curve.ProjectLocal(part, start:Lerp(finish, index / steps))
						local _, segArea = Surface.Stamp(part, intermediate, covered, flatSide)
						added += segArea
					end
				end
			else
				local dimensions = Surface.Dimensions(part.Size, sample.face)
				local distance = Vector2.new((sample.u - previous.u) * dimensions.X, (sample.v - previous.v) * dimensions.Y).Magnitude
				sampleDistance = distance
				if distance < Config.Paint.Brush.Radius * 3 then
					local steps = math.ceil(distance / (Config.Paint.Brush.Radius * 0.5))
					for index = 1, steps - 1 do
						local alpha = index / steps
						local _, segArea = Surface.Stamp(part, {
							part = sample.part,
							face = sample.face,
							u = previous.u + (sample.u - previous.u) * alpha,
							v = previous.v + (sample.v - previous.v) * alpha,
						}, covered, flatSide)
						added += segArea
					end
				end
			end
		end
		if added > 0 then
			totalAdded += added
			if previous and not sample.breakBefore and previous.part == sample.part and previous.face == sample.face and previous ~= lastQueued then
				local skipAnchor = not Config.Paint.Flip.RotationEnabled and sampleDistance ~= nil and sampleDistance < Config.Paint.Brush.Radius * 1.25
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

local function PlayStrokeEffect(self: Client, effect: Config.RuneTotemEffects, now: number): ()
	local sound = effect.strokeSound
	if sound.enabled and now - self.lastPaintSound >= 0.12 then
		self.lastPaintSound = now
		Sound.Play(sound.name)
	end
end

function Client.SamplePaint(self: Client, now: number): Vector2?
	local id, session, pointer = self.paintId, self.session, self.pointer
	local camera = workspace.CurrentCamera
	local display = self.presentation
	local model, geometry = display.model, display.geometry
	if not id or not session or not pointer or not camera or not self.paintCamera.ready
		or not model or not geometry or self.bodies:GetPaintModel(id) ~= model then
		self.brushFrame = nil
		return nil
	end

	local previous = self.brushFrame
	local basePose = TablePose()
	local rotationAxis: Vector3? = nil
	if Config.Paint.Flip.RotationEnabled and self.rotationAnchor then
		local target = PaintControl(self.rotationAnchor, pointer, camera.ViewportSize)
		if target.Magnitude > 1e-6 then
			local localAxis = Vector3.new(target.Y, target.X, 0) / target.Magnitude
			local worldAxis = basePose:VectorToWorldSpace(localAxis)
			if worldAxis.Magnitude > 1e-6 then
				rotationAxis = worldAxis.Unit
			end
		end
	end
	local activePointer = if not Config.Paint.Flip.RotationEnabled and self.drawing then (self.drawPointer or pointer) else pointer
	if previous and previous.orientation == display.orientation and (previous.pointer - activePointer).Magnitude < 1e-4 then
		return previous.tip
	end
	local resolver = PaintBrush.Resolver(model, camera, basePose, geometry, display.orientation)
	local samples, frame = PaintBrush.SamplePath(previous, activePointer, display.orientation, geometry.radius, resolver, camera.ViewportSize, rotationAxis)
	self.brushFrame = frame
	if #samples > 0 then
		local flatSide: number? = if Config.Paint.Flip.RotationEnabled then nil else Curve.FlatSide(model, false)
		local newlyCore: number = (self.view :: any):DrawLocal(id, session, self.visualGesture, samples, flatSide) or 0
		local cameraFrame = camera.CFrame
		local cameraOrigin: Vector3? = if typeof(cameraFrame) == "CFrame" then cameraFrame.Position else nil
		local isCurved = typeof(model) == "Instance" and model:GetAttribute("SurfaceVersion") == Curve.Version
		local queued, addedValue = FilterNewCoverageSamples(self, model, samples, basePose, geometry, display.orientation, cameraOrigin, flatSide)
		local totem = TotemConfig.Get(self.paintTotemId)
		local effects = totem.effects
		if isCurved then
			if addedValue > 0 then
				self.localTotemCoveredCount = (self.localTotemCoveredCount or 0) + addedValue
				local mask = MaskData.Get(totem.id)
				local predicted = math.min(
					MaskData.ComputeProgress(
						self.localTotemCoveredCount,
						mask.totalCells,
						totem.completeThreshold,
						mask,
						self.localTotemCovered,
						totem.partMinCoverage
					),
					0.99
				)
				self.localProgress = math.max(self.localProgress or 0, predicted)
			end
			for _, sample in queued do
				if not Config.Paint.Flip.RotationEnabled and not sample.orientation then
					sample.orientation = display.orientation
				end
				table.insert(self.paintSamples, sample)
			end
			if newlyCore > 0 then
				if TotemConfig.IsFlashEnabled(effects.strokeFlash) then
					local uiAny = self.ui :: any
					if uiAny and uiAny.TriggerBrushGlow then
						uiAny:TriggerBrushGlow()
					end
					if self.brush3D and self.brush3D:TriggerGlow() then
						self.pendingBrushGlow = true
					end
				end
				PlayStrokeEffect(self, effects, now)
			end
		else
			if addedValue > 0 then
				if (self.localTotalArea or 0) <= 0 and typeof(model) == "Instance" then
					self.localTotalArea = Surface.Total(model)
					local item = self.items[id]
					local baseProgress = if item then math.clamp(item.progress, 0, 1) else 0
					SyncLocalProgressFromServer(self, baseProgress, false)
				end
				if (self.localTotalArea or 0) > 0 then
					self.localArea = (self.localArea or 0) + addedValue
					local targetArea = math.max(self.localTotalArea * ActivePaintTarget(), 0.001)
					local predicted = math.min(self.localArea / targetArea, 0.99)
					self.localProgress = math.max(self.localProgress or 0, predicted)
				end
			end
			for _, sample in queued do
				if not Config.Paint.Flip.RotationEnabled and not sample.orientation then
					sample.orientation = display.orientation
				end
				table.insert(self.paintSamples, sample)
			end
			PlayStrokeEffect(self, effects, now)
		end
	end
	return frame.tip
end

local function MakeUncoveredRuneProbe(self: Client, camera: Camera): ((Vector2) -> boolean)?
	local id = self.paintId
	local display = self.presentation
	local model, geometry = display.model, display.geometry
	if not id or not model or not geometry or self.bodies:GetPaintModel(id) ~= model then
		return nil
	end
	local basePose = TablePose()
	local orientation = display.orientation
	local resolver = PaintBrush.Resolver(model, camera, basePose, geometry, orientation)
	if typeof(model) == "Instance" and model:GetAttribute("SurfaceVersion") == Curve.Version then
		local mask = MaskData.Get(self.paintTotemId)
		local covered = self.localTotemCovered
		local brushRadius = Config.Paint.Brush.Radius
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
		local covered = self.localCovered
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
	local covered = self.localCovered
	local flatSide: number? = if Config.Paint.Flip.RotationEnabled then nil else Curve.FlatSide(model, false)
	return function(screenPoint: Vector2): boolean
		local hit = resolver.cast(orientation, screenPoint)
		if not hit then
			return false
		end
		return PaintBrush.HasUncoveredSample(model, hit.sample, flatSide, covered)
	end
end

function Client.Paint(self: Client, now: number, dt: number?): Vector2?
	local session = self.session
	if not self.paintId or not session then return nil end
	if self.paintReadyAt and workspace:GetServerTimeNow() < self.paintReadyAt then return nil end
	local flipping = self.presentation:IsFlipping()
	if flipping then
		self.brushFrame = nil
		self.drawPointer, self.lastDrawStepAt = nil, nil
	elseif self.drawing and not Config.Paint.Flip.RotationEnabled and self.pointer then
		local stepDt = if dt ~= nil then math.max(0, dt) elseif self.lastDrawStepAt then math.max(0, now - self.lastDrawStepAt) else 0
		self.lastDrawStepAt = now
		local camera = workspace.CurrentCamera
		local viewport = if camera then camera.ViewportSize else Vector2.new(1920, 1080)
		local probe = if camera then MakeUncoveredRuneProbe(self, camera) else nil
		self.drawPointer = PaintBrush.StepPointer(self.drawPointer, self.pointer, stepDt, viewport, probe)
	end
	local tip = if self.drawing and not flipping then self:SamplePaint(now) else self.pointer
	local moved = Rotation.Distance(self.sentOrientation, self.orientation) > 0.001

	local pending = self.pendingCoverage
	if pending then
		-- 有间隔限制的服务端可能因包挤在一起而拒收；保留原序号并按较短重试间隔快速恢复。
		if now-self.lastPaint >= Config.Paint.Network.CoverageRetrySeconds then
			pending.orientation = self.orientation
			local pose = self.presentation:CapturePose()
			if pose then pending.bodyPose = pose end
			Net.FireRequest(pending)
			self.lastPaint = now
		end
	elseif now-self.lastPaint >= Config.Paint.Network.BatchInterval and (#self.paintSamples>0 or moved) then
		local count = math.min(#self.paintSamples,Config.Paint.Network.CoverageBatchSize)
		local samples = table.move(self.paintSamples,1,count,1,{})
		self.paintSamples = table.move(self.paintSamples,count+1,#self.paintSamples,1,{})
		self.lastPaint = now
		self.paintSequence += 1
		local request: Types.Request = {action="Paint",session=session,sequence=self.paintSequence,samples=samples,orientation=self.orientation,bodyPose=self.presentation:CapturePose(),
			assistIndex = self.paintAssistIndex, assistCoverage = self.paintAssistCoverage}
		self.pendingCoverage = request
		self.sentOrientation = self.orientation
		Net.FireRequest(request)
	end
	self.finishPaint = not self.drawing and (#self.paintSamples>0 or self.pendingCoverage~=nil or moved)
	return tip
end

function Client.StepPaintRotation(self: Client, dt: number): ()
	if not Config.Paint.Flip.RotationEnabled then
		self.orientation = CFrame.identity
		self.angularSpeed = 0
		return
	end
	local camera = workspace.CurrentCamera
	local anchor, pointer = self.rotationAnchor, self.pointer
	if not self.drawing or not self.paintCamera.ready or not camera or not anchor or not pointer then
		self.angularSpeed = 0
		return
	end
	local target = PaintControl(anchor, pointer, camera.ViewportSize)
	self.orientation, self.angularSpeed = Rotation.Step(self.orientation, self.angularSpeed, target, dt)
end

function Client.Update(self: Client, dt: number): ()
	local now = os.clock()
	if self.throw then
		self.throw:Update(workspace:GetServerTimeNow())
	end
	if self.worldInteraction then self.worldInteraction:Refresh() end
	local missingModel = false
	for _, item in self.items do
		if item.location == "Toolbar" or item.location == "Shelf" then
			continue
		end
		if not item.model or not item.model.Parent then missingModel = true; break end
	end
	if (not self.synced or missingModel) and now - self.lastSync > 3 and player:GetAttribute("GameReady") == true then
		Net.FireRequest({ action = "Sync" })
		self.lastSync = now
	end
	if now > self.messageEnds then
		self:Text("NoticeText", nil)
	end
	local curved=self.view.curved
	if self.paintId and curved and curved.failed and not curved.textures[self.paintId] then
		self:RequestPaintEnd()
		self:Text("NoticeText", {textId = "PaintSurfaceUnavailable"})
		self.messageEnds=now+5
	end
	local snapshot = self.snapshot
	if self.paintId then
		local item = self.items[self.paintId]
		if item and item.model then
			local predicted = self.localProgress or 0
			if predicted >= 0.99 and not self.pendingCoverage and #self.paintSamples == 0 then
				predicted = item.progress
			end
			self.ui:SetProgress(math.max(item.progress, predicted))
		end
		local point = self:Paint(now, dt)
		self.ui:UpdatePointer(point, self.drawing and not self.presentation:IsFlipping())
		local pointerFor3D = point or self.pointer
		local camera = workspace.CurrentCamera
		local readyToShow = self.paintCamera.ready
			and not self.presentation:IsFlipping()
			and not self.visualClosing
			and (not self.paintReadyAt or workspace:GetServerTimeNow() >= self.paintReadyAt)
		if self.brush3D and pointerFor3D and camera and readyToShow then
			local tipWorld, surfaceNormal = ResolveBrushAttachment(self, pointerFor3D)
			local pressed = self.drawing and not self.presentation:IsFlipping()
			local camFrame = camera.CFrame
			self.brush3D:SetLocalState(tipWorld, surfaceNormal, pressed, tipWorld ~= nil, camFrame.RightVector, camFrame.UpVector)
			if tipWorld and self.session then
				local stateChanged = not self.brushNetVisible or self.brushNetPressed ~= pressed or self.pendingBrushGlow
				if stateChanged or now - self.brushNetSentAt >= 0.048 then
					Net.FireRequest({
						action = "PaintBrush",
						session = self.session,
						brushTip = tipWorld,
						brushNormal = surfaceNormal,
						brushPressed = pressed,
						brushVisible = true,
						brushGlow = if self.pendingBrushGlow then true else nil,
					})
					self.brushNetSentAt = now
					self.brushNetVisible = true
					self.brushNetPressed = pressed
					self.pendingBrushGlow = false
				end
			else
				FlushLocalBrushHide(self)
			end
		else
			FlushLocalBrushHide(self)
		end
		self.ignoreMouseMove = false
		if self.catchHardwareOrigin and not self.drawing and self.hardwareOrigin then
			self.catchHardwareOrigin = false
			self.hardwareOrigin = HardwareNow(self.hardwareOrigin)
		end
	else
		if self.brush3D then
			self.brush3D:Hide()
		end
		self.brushNetVisible = false
		self.brushNetPressed = false
		self.pendingBrushGlow = false
	end
	if self.brush3D then
		self.brush3D:Step(dt)
	end
	if self.remoteBrush3D then
		self.remoteBrush3D:Step(dt)
	end
	-- 姿态和当前帧采样完成后再绘制，每帧统一消耗一次栅格化预算。
	self.view:Update(self.paintId)
	local completeFlash = self.completeFlash
	if completeFlash then
		local elapsed = now - completeFlash.started
		local duration = completeFlash.duration
		if elapsed >= duration then
			if self.view and self.view.ClearSacrifice then
				SetBatchFlash(self.view, completeFlash.id, completeFlash.batch, nil)
			end
			self.completeFlash = nil
		else
			local hold = duration * 0.3
			local brightness = if elapsed <= hold then 1 else math.clamp(1 - (elapsed - hold) / (duration - hold), 0, 1)
			if self.view and self.view.SetSacrifice then
				SetBatchFlash(self.view, completeFlash.id, completeFlash.batch, brightness * completeFlash.intensity)
			end
		end
	end
	local sigilFlash = self.sigilFlash
	if sigilFlash then
		local elapsed = now - sigilFlash.started
		if elapsed >= sigilFlash.duration then
			for _, entry in sigilFlash.entries do
				pcall(function()
					(entry.inst :: any)[entry.prop] = entry.base
				end)
			end
			self.sigilFlash = nil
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
	if self.paintId then
		local dirty = self.view:Drain(self.paintId)
		local followers = self.paintBatch
		if followers and #followers > 0 and next(dirty) then
			local segments = {}
			for _, segment in dirty do table.insert(segments, segment) end
			for _, id in followers do self.view:Apply(id, segments) end
		end
		local ritualDone = self.completeRitualEnds == nil or now >= (self.completeRitualEnds :: number)
		local serverNow = workspace:GetServerTimeNow()
		if not self.paintReadyAt or serverNow >= self.paintReadyAt then
			self.visualUpload:Update(dirty,now,serverNow,self.visualClosing or not self.drawing,self.presentation:CapturePose(),not self.finishPaint and ritualDone and self.view:IsReady(self.paintId))
		end
		if self.view.budgetReached then
			self:Text("NoticeText", {textId = "PaintSegmentLimit"})
			self.messageEnds=now+3
			self.view.budgetReached=false
		end
	end
	if not self.paintId and not self.paintCamera.follow and self.hiddenPlayerParts and next(self.hiddenPlayerParts) ~= nil then
		RestoreHiddenPlayers(self)
	end
	if now - self.lastHint < 0.1 then
		return
	end
	self.lastHint = now
	self:Text("CoinsText", {textId = "Coins", args = {NumberExtension.FormatBigNumberAA(player:GetAttribute("Coins") or 0)}})
	local serverNow = workspace:GetServerTimeNow()
	if autoRuneMachine then
		local working = snapshot ~= nil and (snapshot.autoRuneEnds or 0) > serverNow
		if autoRuneMachine:GetAttribute("Working") ~= working then
			autoRuneMachine:SetAttribute("Working", working)
		end
	end
	if autoSmelterMachine then
		local working = snapshot ~= nil and (snapshot.autoSmelterEnds or 0) > serverNow
		if autoSmelterMachine:GetAttribute("Working") ~= working then
			autoSmelterMachine:SetAttribute("Working", working)
		end
	end
	local carried = self:Carried()
	local held = self:Held()
	local character = player.Character
	local humanoid = character and character:FindFirstChildOfClass("Humanoid")
	local alive = humanoid ~= nil and humanoid.Health > 0
	local weaponTool = PersonalRules.FindWeapon(character)
	local weaponLevel = if weaponTool then PersonalRules.WeaponLevel(weaponTool.Name) else nil
	local weaponEquipped = weaponTool ~= nil
	local isMelee = weaponLevel ~= nil and PersonalRules.IsMeleeWeapon(weaponLevel)
	local carryingBody = #carried > 0
	local canAttack = alive and weaponEquipped and not self:ShoulderOccupied()
	local canThrow = alive and carryingBody and not weaponEquipped
	local windowOpen = UIManager.HasShowingWindow()
	local focused = if self.attackTarget then self.items[self.attackTarget] else nil
	local head = focused and self.bodies:GetVisualPart(focused.id,"Head")
	local targetGui = UIManager.GetTargetGuiManager()
	targetGui:RefreshHits(workspace:GetServerTimeNow(), function(id: string): BasePart?
		local item = self.items[id]
		if item and item.location == "Street" and item.hits < Config.Npc.Street.StunHits then
			return self.bodies:GetVisualPart(id, "Head")
		end
		return nil
	end)
	targetGui:Refresh({
		id = focused and focused.id,
		adornee = if head and head:IsA("BasePart") then head else nil,
		visible = not self.paintId and canAttack and focused ~= nil and focused.location == "Street" and focused.hits < Config.Npc.Street.StunHits,
		hits = if focused then focused.hits else 0,
		hp = focused and focused.hp,
		maxHp = focused and focused.maxHp,
		touch = UserInputService.TouchEnabled,
	})
	self.ui:Refresh({painting=self.paintId~=nil,hasTarget=false,windowOpen=windowOpen,canAttack=canAttack,canAutoShoot=canAttack and not isMelee,canThrow=canThrow})
	if self.paintId then
		local assist = self.paintAssist
		local camera = workspace.CurrentCamera
		local curvedView = self.view.curved
		local visibleAssist = false
		self.paintAssistIndex, self.paintAssistCoverage = nil, nil
		if assist and assist.samples and #assist.samples > 0 and camera and self.paintCamera.ready and not self.visualClosing
			and (not self.paintReadyAt or workspace:GetServerTimeNow() >= self.paintReadyAt)
			and (assist.sweep or now - (self.paintAssistChangedAt or now) >= Config.Paint.Brush.AssistIdleSeconds) then
			local model = self.bodies:GetPaintModel(self.paintId)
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
				if not part or not part:IsA("BasePart") or not Curve.Valid(part, sample) then continue end
				local localPoint = Curve.Point(part, sample)
				if not anyFallbackPartName then
					anyFallbackIndex, anyFallbackPartName, anyFallbackPart, anyFallbackLocalPoint = index, sample.part, part, localPoint
				end
				local projected, visible = camera:WorldToScreenPoint(part.CFrame:PointToWorldSpace(localPoint))
				if not visible then continue end
				if not fallbackPartName then
					fallbackIndex, fallbackPartName, fallbackPart, fallbackLocalPoint = index, sample.part, part, localPoint
				end
				if self.ui:CanShowPaintAssist(Vector2.new(projected.X, projected.Y))
					and (not curvedView or curvedView:SetAssistPart(self.paintId, sample.part, assist.sweep)) then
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
						curvedView:SetAssistPart(self.paintId, chosenPartName, true)
					end
					selectedIndex, selectedPartName, selectedPart, selectedLocalPoint = chosenIndex, chosenPartName, chosenPart, chosenLocalPoint
				end
			end
			if selectedPartName and selectedPart and selectedLocalPoint then
				visibleAssist = true
				local assistColor = if curvedView then curvedView:GetAssistColor(self.paintId) else nil
				self.view:SetAssistEffect(selectedPart, selectedLocalPoint, assistColor)
				if assist.sweep then self.paintAssistIndex, self.paintAssistCoverage = selectedIndex, assist.coveredCount end
			end
		end
		if not visibleAssist and self.paintAssistVisible then
			if curvedView then
				curvedView:SetAssistPart(self.paintId, nil, false)
			end
			self.view:SetAssistEffect(nil, nil, nil)
		end
		self.paintAssistVisible = visibleAssist
		local textId: GameTexts.TextId = if Config.Paint.Flip.RotationEnabled then "Painting" else "PaintingFlat"
		if visibleAssist then
			textId = if assist and assist.sweep then "PaintAssistSweep" else "PaintAssistFill"
		elseif self.localProgress >= 0.99 and self.pendingCoverage then
			textId = "PaintAssistConfirm"
		end
		self:Text("HintText", { textId = textId })
		return
	end
	if self.paintCamera.follow ~= nil then
		return
	end
	local hrp = character and character:FindFirstChild("HumanoidRootPart")
	self.target = nil
	self.nearTable = false
	if not hrp or not hrp:IsA("BasePart") then
		return
	end
	-- 最近目标仅用于 HUD 原因提示；实际请求由对应原生提示绑定目标。
	local best = Config.Player.Interaction.Range
	for name, position in positions do
		local distance = (hrp.Position - position).Magnitude
		if name == "Table" and distance < Config.Player.Interaction.Range then
			self.nearTable = true
		end
		if distance < best then
			best = distance
			self.target = name
		end
	end
	if not held or carryingBody then
		for _, item in self.items do
			local model = item.model
			local rootPart = model and model.PrimaryPart
			if rootPart and not item.holder and WorldInteractionRules.IsPickupLocation(item) and (item.kind == "Body" or not carryingBody) then
				local distance = (hrp.Position - rootPart.Position).Magnitude
				if distance < best then
					best = distance
					self.target = item.id
				end
			end
		end
	end
	local target = self.target
	local potions = self:Potions()
	local previousPotions = self.lastPotionCount
	if previousPotions ~= nil and potions.stored > previousPotions then
		Sound.Play("PotionPickup", positions.Shelf)
	end
	self.lastPotionCount = potions.stored
	self:Text("HintText", if target then Hints.Action(target, snapshot, held, player.UserId, potions, carried) else Hints.Next(snapshot, held, potions, carried, weaponEquipped))
	self.ui:Refresh({painting=false,hasTarget=target~=nil,windowOpen=windowOpen,canAttack=canAttack,canThrow=canThrow})
end
function Client.OnInput(self: Client, input: InputObject, processed: boolean): ()
	if self.visualClosing then return end
	if processed then
		return
	end
	if self.paintId and (input.UserInputType == Enum.UserInputType.MouseButton1 or input.UserInputType == Enum.UserInputType.Touch) then
		if self.paintReadyAt and workspace:GetServerTimeNow() < self.paintReadyAt then return end
		if self.drawing then return end
		self.drawing = true
		local hardware = Vector2.new(input.Position.X, input.Position.Y)
		if input.UserInputType == Enum.UserInputType.Touch then
			self.pointer = hardware
			self.touch = input
		else
			self.pointer = PointerFromHardware(self, hardware)
		end
		self.rotationAnchor = if Config.Paint.Flip.RotationEnabled then self.pointer else nil
		self.drawPointer = self.pointer
		self.lastDrawStepAt = os.clock()
		self.brushFrame = nil
		self.visualGesture += 1
		self.finishPaint = false
		self:SamplePaint(os.clock())
	elseif input.KeyCode == Enum.KeyCode.Q then
		self:TakeTable()
	elseif input.UserInputType == Enum.UserInputType.MouseButton1 then
		if not PersonalRules.FindWeapon(player.Character) and self.throw and self.throw:OnMouseBegan(input) then
			return
		end
		self:SetAttackHeld(true)
	end
end
function Client.OnMove(self: Client, input: InputObject): ()
	if self.throw and self.throw:OnInputChanged(input) then
		return
	end
	if self.visualClosing then return end
	if input ~= self.touch and (self.touch ~= nil or input.UserInputType ~= Enum.UserInputType.MouseMovement) then
		return
	end
	if self.ignoreMouseMove and input ~= self.touch then
		return
	end
	local hardware = Vector2.new(input.Position.X, input.Position.Y)
	self.pointer = if input == self.touch then hardware else PointerFromHardware(self, hardware)
end
function Client.OnRelease(self: Client, input: InputObject): ()
	if input.UserInputType == Enum.UserInputType.MouseButton1 then
		self:SetAttackHeld(false)
	end
	if self.throw and self.throw:OnInputEnded(input) then
		return
	end
	if self.visualClosing then return end
	if input == self.touch or (not self.touch and input.UserInputType == Enum.UserInputType.MouseButton1) then
		local hardware = Vector2.new(input.Position.X, input.Position.Y)
		local mouseRelease = input ~= self.touch
		if self.drawing then
			local sampled = if mouseRelease then PointerFromHardware(self, hardware) else hardware
			self.pointer = sampled
			self:SamplePaint(os.clock())
			self.finishPaint = true
			if mouseRelease then
				if Config.Paint.Flip.RotationEnabled then
					SnapPointerToBrush(self, hardware)
					local tip = self.pointer
					if tip and WarpMouseToTip(self, tip) then
						self.pointer = tip
						self.pointerOrigin = tip
						self.hardwareOrigin = tip
					elseif tip then
						self.hardwareOrigin = HardwareNow(hardware)
						self.catchHardwareOrigin = true
					end
				else
					self.pointerOrigin, self.hardwareOrigin = nil, nil
					self.catchHardwareOrigin = false
				end
			end
		end
		self.drawing = false
		self.angularSpeed = 0
		self.rotationAnchor = nil
		self.brushFrame = nil
		self.drawPointer, self.lastDrawStepAt = nil, nil
		if self.touch then self.pointer = nil end
		self.touch = nil
	end
end
function Client.ResetPaintView(self: Client): ()
	if not Config.Paint.Flip.RotationEnabled or self.visualClosing or not self.paintId then return end
	if self.paintReadyAt and workspace:GetServerTimeNow() < self.paintReadyAt then return end
	self.drawing = false
	self.finishPaint = #self.paintSamples > 0
	self.brushFrame, self.touch = nil, nil
	self.drawPointer, self.lastDrawStepAt = nil, nil
	self.rotationAnchor = nil
	self.angularSpeed = 0
	self.orientation,self.sentOrientation=CFrame.identity,CFrame.identity
	Net.FireRequest({action="ResetView",session=self.session})
end
function Client.PlayAltarOutput(self: Client, output: Types.AltarOutput, slots: { [string]: CFrame }): ()
	if self.altarFx:PlayOutput(output, slots, workspace:GetServerTimeNow()) then
		Sound.Play("AltarComplete", self.altarFx.mouth.WorldPosition)
	end
end

function Client.UpdateAltar(self: Client, now: number): ()
	local earliest: number? = nil
	for id, item in self.items do
		if item.kind ~= "Body" or item.location ~= "Altar" then continue end
		local toss = item.altarToss
		local ends = item.convertEnds
		if toss and now >= toss.landEnds then ends = toss.landEnds + Config.Processing.Altar.ConversionSeconds end
		if ends and (not earliest or ends < earliest) then earliest = ends end

		if item.flyEnds then self.bodies:Fly(id, now) end
		local flash = self.completeFlash
		if toss then
			local t = math.clamp(1 - (toss.landEnds - now) / Physics.AltarToss.LandSeconds, 0, 1)
			if t > 0 then
				self.view:SetSacrifice(id, 0, t * t * (3 - 2 * t))
			end
		elseif item.flyEnds and (not flash or (flash.id ~= id and not table.find(flash.batch or {}, id))) then
			self.view:ClearSacrifice(id)
		end
	end

	local fx = self.altarFx
	local slots = if self.snapshot then self.snapshot.shelfItems else {}
	if fx:Step(self.items, earliest, slots, now) then
		Sound.Play("AltarPlace", fx.mouth.WorldPosition)
	end
	if earliest and not self.altarLoopSound then
		self.altarLoopSound = Sound.Play("AltarLoop", fx.mouth.WorldPosition, nil, true)
	elseif not earliest and self.altarLoopSound then
		Sound.Stop(self.altarLoopSound)
		self.altarLoopSound = nil
	end
end
function Client.UpdateAutomationViews(self: Client, snapshot: Types.Snapshot?): ()
	local rawCoins = player:GetAttribute("Coins")
	local coins = if typeof(rawCoins) == "number" then rawCoins else 0
	local unlocked = if snapshot then snapshot.unlockedFacilities else nil
	if padsFolder then
		for _, child in padsFolder:GetChildren() do
			if child:IsA("Model") then
				AutomationRules.SyncPad(child, unlocked, coins)
				if not self.padTextsBound[child] then
					local facilityId = child:GetAttribute("FacilityId")
					if typeof(facilityId) == "number" and facilityId >= 1 and facilityId % 1 == 0 then
						local guiAnchor = child:FindFirstChild("GuiAnchor")
						local bb = if guiAnchor then guiAnchor:FindFirstChild("PadGui") else nil
						if bb and bb:IsA("BillboardGui") then
							bb.AutoLocalize = false
						end
						local card = if bb then bb:FindFirstChild("CardFrame") else nil
						if card then
							local titleLabel = card:FindFirstChild("TitleText")
							local titleSource = AutomationRules.DescribeTitle(facilityId)
							if titleLabel and titleLabel:IsA("TextLabel") and titleSource then
								self.padTexts:BindSource(titleLabel, titleSource)
							end
							local descLabel = card:FindFirstChild("DescText")
							local descSource = AutomationRules.DescribeDesc(facilityId)
							if descLabel and descLabel:IsA("TextLabel") and descSource then
								self.padTexts:BindSource(descLabel, descSource)
							end
							local priceFrame = card:FindFirstChild("PriceFrame")
							local priceLabel = if priceFrame then priceFrame:FindFirstChild("PriceText") else nil
							local priceDesc = AutomationRules.DescribePrice(facilityId)
							if priceLabel and priceLabel:IsA("TextLabel") and priceDesc then
								self.padTexts:Bind(priceLabel, priceDesc)
							end
							self.padTextsBound[child] = true
						end
					end
				end
			end
		end
	end
	local serverNow = workspace:GetServerTimeNow()
	if autoRuneMachine then
		local working = snapshot ~= nil and (snapshot.autoRuneEnds or 0) > serverNow
		if autoRuneMachine:GetAttribute("Working") ~= working then
			autoRuneMachine:SetAttribute("Working", working)
		end
	end
	if autoSmelterMachine then
		local working = snapshot ~= nil and (snapshot.autoSmelterEnds or 0) > serverNow
		if autoSmelterMachine:GetAttribute("Working") ~= working then
			autoSmelterMachine:SetAttribute("Working", working)
		end
	end
end
function Client.BindBruteNameplates(self: Client): ()
	local playerGui = player:WaitForChild("PlayerGui")
	local ui = ReplicatedStorage:WaitForChild("UI")
	local bindings: { [BasePart]: { gui: BillboardGui, label: TextLabel } } = {}
	local function OnAdded(instance: Instance): ()
		if instance.Name ~= "Head" or not instance:IsA("BasePart") or bindings[instance] then return end
		local agent = instance.Parent
		if not agent or not agent:IsA("Model") or agent:GetAttribute("AgentRole") ~= "Brute" then return end
		local agentId = agent:GetAttribute("AgentId")
		local facilityId: number? =
			if agentId == "HellBrute_1" then GameData.FacilityId.Brute1 elseif agentId == "HellBrute_2" then GameData.FacilityId.Brute2 else nil
		local facility = if facilityId then GameData.GetFacility(facilityId) else nil
		if not facility then return end
		local template = ui:FindFirstChild("BruteNameGui")
		if not template or not template:IsA("BillboardGui") then return end
		local nameplate = template:Clone()
		local label = nameplate.ContentFrame.NameText :: TextLabel
		nameplate.Adornee = instance
		nameplate.Parent = playerGui
		bindings[instance] = { gui = nameplate, label = label }
		self.scope:Own(nameplate)
		self.padTexts:BindSource(label, facility.name_t)
	end
	local function OnRemoving(instance: Instance): ()
		if not instance:IsA("BasePart") then return end
		local binding = bindings[instance]
		if binding then
			bindings[instance] = nil
			self.padTexts:Clear(binding.label)
			binding.gui:Destroy()
		end
	end
	self.scope:Connect(workspace.DescendantAdded:Connect(OnAdded))
	self.scope:Connect(workspace.DescendantRemoving:Connect(OnRemoving))
	local runtime = workspace:FindFirstChild("GameRuntime")
	local agents = runtime and runtime:FindFirstChild("AutomationAgents")
	if agents then
		for _, instance in agents:GetDescendants() do OnAdded(instance) end
	end
end
function Client.Init(self: Client, gui: ScreenGui, quickCommand: QuickCommandView.View?): ()
	if self.initialized then
		return
	end
	self.initialized = true
	if not self.scope.alive then self.scope=Lifecycle.new() end
	if self.closeCameraHideWatch then
		self.closeCameraHideWatch()
	end
	self.closeCameraHideWatch = FixedCamera.WatchAndHide(district)
	self.ui:Init(gui)
	if not self.vfxMount then
		self.vfxMount = ClientVfxMountManager.New()
	end
	self.horror = ClientHorrorManager.new(gui, self.ui, function(wipeState: string): ()
		self:OnHorrorRoundReset(wipeState)
	end, quickCommand, function(): ()
		self:ExitView()
		self.paintCamera:Exit(true)
	end)
	local modal = gui:FindFirstChild("ModalButton")
	self.combatModal = if modal and modal:IsA("GuiObject") then modal else nil
	self.touchJump = TouchJumpController.new(self.ui:GetJumpButton(), function(): boolean
		if not self.initialized or self.paintId ~= nil or UIManager.HasShowingWindow() or GuiService.MenuIsOpen
			or (self.horror and self.horror:IsActionBlocked())
		then
			return false
		end
		if modal and modal:IsA("GuiObject") and modal.Visible then
			return false
		end
		return true
	end)
	self.closePersonalShop = PersonalShop.Init(gui, self.ui:GetSprintButton(), self.scope)
	self.closeBruteShop = BruteShop.Init(gui, self.scope)
	self.worldInteraction = WorldInteractionManager.new(interactionAnchors, function(): WorldInteractionManager.State
		local character = player.Character
		local humanoid = character and character:FindFirstChildOfClass("Humanoid")
		local modal = gui:FindFirstChild("ModalButton") :: GuiButton?
		return {snapshot=self.snapshot, items=self.items, held=self:Held(), carried=self:Carried(), potions=self:Potions(), enabled=self.initialized and self.synced and not self.paintId and humanoid ~= nil and humanoid.Health > 0 and not (modal and modal.Visible) and not (self.horror and self.horror:IsActionBlocked())}
	end)
	UIManager.GetTargetGuiManager():Init()
	self:BindBruteNameplates()
	local stick = self.ui:GetThrowStick()
	if stick then
		self.throw = ManualThrow.new(stick, {
			TopBody = function(): Types.ItemView?
				return self:Carried()[1]
			end,
			CanAim = function(): boolean
				local character = player.Character
				local humanoid = character and character:FindFirstChildOfClass("Humanoid")
				if not self.initialized or self.paintId ~= nil or not humanoid or humanoid.Health <= 0
					or PersonalRules.FindWeapon(character)
					or (self.horror and self.horror:IsActionBlocked())
				then
					return false
				end
				if UIManager.HasShowingWindow() then
					return false
				end
				local modal = gui:FindFirstChild("ModalButton")
				if modal and modal:IsA("GuiObject") and modal.Visible then
					return false
				end
				if self.worldInteraction and self.worldInteraction:IsInputBlocked() then
					return false
				end
				return true
			end,
			CanStore = function(position: Vector3, _normal: Vector3?, _hitBaffle: boolean?, hitCageKind: string?): boolean
				local top = self:Carried()[1]
				local snapshot = self.snapshot
				if not top or top.stage == "Painted" or not snapshot then
					return false
				end
				local unlockedA00 = snapshot.unlockedFacilities ~= nil and snapshot.unlockedFacilities[GameData.FacilityId.FastChute] == true
				if hitCageKind == "Pool" or (unlockedA00 and hitCageKind == "Chute") then
					return true
				end
				local inPool = ThrowArc.InsidePoolStrict(poolFloor.CFrame, poolFloor.Size, position, Physics.PoolStackHeight)
				local inChute = if chuteDropZone
					then ThrowArc.InsideChuteLanding(chuteDropZone.CFrame, chuteDropZone.Size, position, Physics.ChuteStackHeight)
					else false
				local kind = ThrowArc.CanStoreThrow(unlockedA00, inPool, inChute, false, snapshot.pool, nil)
				return kind == "Pool" or kind == "Chute"
			end,
			ChuteBaffles = function(): Instance?
				local snapshot = self.snapshot
				if not snapshot or not snapshot.unlockedFacilities or not snapshot.unlockedFacilities[GameData.FacilityId.FastChute] then return nil end
				return if autoLine then autoLine:FindFirstChild("ChuteThrowBaffles") else nil
			end,
			CageTargets = function()
				local list = {
					{ kind = "Pool", frame = poolFloor.CFrame, size = poolFloor.Size, inset = Physics.Cage.PoolWallInset },
				}
				local snapshot = self.snapshot
				local unlockedA00 = snapshot ~= nil and snapshot.unlockedFacilities ~= nil and snapshot.unlockedFacilities[GameData.FacilityId.FastChute] == true
				if unlockedA00 and chuteDropZone then
					table.insert(list, { kind = "Chute", frame = chuteDropZone.CFrame, size = chuteDropZone.Size, inset = Physics.Cage.ChuteWallInset })
				end
				return list
			end,
			Ignored = function(): { Instance }
				local list: { Instance } = {}
				local character = player.Character
				if character then
					table.insert(list, character)
				end
				for _, item in self:Carried() do
					if item.model then
						table.insert(list, item.model)
					end
				end
				return list
			end,
		})
	end
	self.gun = ClientGunController.new({
		ui = self.ui,
		getStreetTargets = function(): { BulletHitbox.TargetCandidate }
			local list: { BulletHitbox.TargetCandidate } = {}
			for id, item in self.items do
				if item.kind == "Body" and item.location == "Street" and item.hits < Config.Npc.Street.StunHits then
					local part = if self.bodies then (self.bodies:GetVisualPart(id, "UpperTorso") or self.bodies:GetVisualPart(id, "HumanoidRootPart")) else nil
					if not part and item.model then
						local found = item.model:FindFirstChild("UpperTorso") or item.model.PrimaryPart
						if found and found:IsA("BasePart") then
							part = found
						end
					end
					if part then
						table.insert(list, { id = id, position = part.Position, radius = 1.6 })
					end
				end
			end
			if self.horror then
				for _, hTarget in self.horror:GetCombatTargets() do
					table.insert(list, hTarget)
				end
			end
			return list
		end,
		getTargetPosition = function(id: string): Vector3?
			local item = self.items[id]
			if not item then
				return if self.horror then self.horror:GetTargetPosition(id) else nil
			end
			local part = if self.bodies then (self.bodies:GetVisualPart(id, "UpperTorso") or self.bodies:GetVisualPart(id, "HumanoidRootPart")) else nil
			if part then
				return part.Position
			end
			local primary = if item.model then item.model.PrimaryPart else nil
			return if primary then primary.Position else nil
		end,
		getTargetModel = function(id: string): Model?
			local item = self.items[id]
			if not item then
				return if self.horror then self.horror:GetTargetModel(id) else nil
			end
			return if self.bodies then self.bodies:GetVisualModel(id) else item.model
		end,
		isAimAllowed = function(): boolean
			return self:IsCombatInputAllowed()
		end,
	})
	self.ui:BindActions({
		setFireHeld=function(held: boolean): () self:SetAttackHeld(held) end,
		toggleAutoShoot=function(): ()
			if self.gun then
				self.gun:ToggleAutoShoot()
			end
		end,
		exitPaint=function(): () self:RequestPaintEnd() end,
	})
	self.scope:Connect(Net.ConnectNotify(function(notice: Types.Notice): ()
		self:OnNotice(notice)
	end))
	self.scope:Connect(player:GetAttributeChangedSignal("Coins"):Connect(function(): ()
		if self.UpdateAutomationViews then
			self:UpdateAutomationViews(self.snapshot)
		end
	end))
	if self.UpdateAutomationViews then
		self:UpdateAutomationViews(self.snapshot)
	end
	self.scope:Connect(UserInputService.InputBegan:Connect(function(input: InputObject, processed: boolean): ()
		self:OnInput(input, processed)
	end))
	self.scope:Connect(UserInputService.InputChanged:Connect(function(input: InputObject): ()
		self:OnMove(input)
	end))
	self.scope:Connect(UserInputService.InputEnded:Connect(function(input: InputObject): ()
		self:OnRelease(input)
	end))
	local function OnPaintInputInterrupted(): ()
		if not self.drawing then return end
		if self.touch then
			self.pointer = nil
		elseif Config.Paint.Flip.RotationEnabled then
			local hardware = HardwareFromPointer(self)
			if hardware then
				SnapPointerToBrush(self, hardware)
			end
		else
			self.pointerOrigin, self.hardwareOrigin = nil, nil
			self.catchHardwareOrigin = false
		end
		self.drawing, self.finishPaint, self.touch = false, true, nil
		self.brushFrame = nil
		self.drawPointer, self.lastDrawStepAt = nil, nil
		self.rotationAnchor = nil
		self.angularSpeed = 0
	end
	self.scope:Connect(UserInputService.WindowFocusReleased:Connect(function(): ()
		OnPaintInputInterrupted()
		self:SetAttackHeld(false)
		self:CancelHitFeedback()
		if self.throw then
			self.throw:Cancel()
		end
	end))
	self.scope:Connect(GuiService.MenuOpened:Connect(function(): ()
		OnPaintInputInterrupted()
		self:SetAttackHeld(false)
		self:CancelHitFeedback()
	end))
	self.scope:Connect(player.CharacterAdded:Connect(function(): ()
		self:CancelHitFeedback()
		self:ExitView()
		self.paintCamera:Exit(true)
		self:SetAttackHeld(false)
		if self.throw then
			self.throw:Cancel()
		end
	end))
	local animationPhase = RunService.PreAnimation:Connect(function(): ()
		self.bodies:Restore()
		self.gunStrafe:Restore()
		self.characterView:Restore()
		self.hitView:Restore()
	end)
	self.scope:Connect(animationPhase)
	local simulationPhase = RunService.PreSimulation:Connect(function(dt): ()
		Tuning.Commit()
		self.characterView:Apply(workspace:GetServerTimeNow())
		self.gunStrafe:Apply(dt, self.gun ~= nil and self.gun:IsAimActive())
		local now=workspace:GetServerTimeNow()
		self.hitView:Apply(now)
		self.bodies:Step(now,dt,self.paintId~=nil)
		self:UpdateAltar(now)
		if self.presentation.model then
			if self.paintId then
				self:StepPaintRotation(dt)
				self.presentation.targetOrientation=self.orientation
			end
			self.presentation:Update(TablePose(),math.min(dt,0.1),self.paintId ~= nil)
			self.bodies:SyncPaintBatch(tableSlotSpecs)
		end
	end)
	self.scope:Connect(simulationPhase)
	self.bodies.phases={animationPhase,simulationPhase}
	self.bodies:OpenStudioDebug()
	RunService:BindToRenderStep("DemonShopHitCameraRestore",Enum.RenderPriority.Camera.Value-1,function(): ()
		self.hitView:RestoreCamera()
	end)
	RunService:BindToRenderStep("DemonShopHitCamera",Enum.RenderPriority.Camera.Value+1,function(): ()
		local now=workspace:GetServerTimeNow()
		local character=player.Character
		local humanoid=character and character:FindFirstChildOfClass("Humanoid")
		local enabled=not self.paintId and not self:ShoulderOccupied() and humanoid~=nil and humanoid.Health>0 and character~=nil and PersonalRules.FindWeapon(character)~=nil
		self.hitView:UpdateCamera(now,enabled)
		self.hitView:UpdateEffects(now)
	end)
	self.scope:Connect(RunService.RenderStepped:Connect(function(dt): ()
		self.paintCamera:StepToss(workspace:GetServerTimeNow(), dt)
		self.potionShelf:Step(os.clock())
		if self.autoPotionShelf then
			self.autoPotionShelf:Step(os.clock())
		end
		if self.automationView then
			self.automationView:Step(self.snapshot, self.items, os.clock(), workspace:GetServerTimeNow())
		end
		if self.gun then
			self.gun:Update(dt)
		end
		self:UpdateMelee(workspace:GetServerTimeNow())
		ClientCarryCart.Step(dt)
		if self.horror then
			self.horror:Update(dt)
		end
		self:Update(dt)
	end))
	task.defer(function()
		if self.scope.alive and self.view then
			self.view:Prewarm()
		end
	end)
end
function Client.OnHorrorRoundReset(self: Client, _wipeState: string): ()
	if self.altarLoopSound then
		Sound.Stop(self.altarLoopSound)
		self.altarLoopSound = nil
	end
	Sound.StopAllEffects()
	self.meleeHeld = false
	if self.gun then
		self.gun:StopAll()
	end
	if self.throw then
		self.throw:Cancel()
	end
	if self.touchJump then
		self.touchJump:Stop()
	end
	self.hitView:Clear()
	self.hitState = HitRules.New()
	self:ExitView()
	RestoreHiddenPlayers(self)
	if self.completeFlash then
		SetBatchFlash(self.view, self.completeFlash.id, self.completeFlash.batch, nil)
		self.completeFlash = nil
	end
	RestoreTableSigilFlash(self)
	self.completeRitualEnds = 0
	UIManager.CloseAllWindow()
end
function Client.Destroy(self: Client): ()
	self.meleeHeld, self.meleeTool, self.combatModal = false, nil, nil
	if self.horror then
		self.horror:Destroy()
		self.horror = nil
	end
	if self.vfxMount then
		self.vfxMount:Destroy()
		self.vfxMount = nil
	end
	if self.gun then
		self.gun:Destroy()
		self.gun = nil
	end
	if self.touchJump then
		self.touchJump:Destroy()
		self.touchJump = nil
	end
	if self.throw then
		self.throw:Destroy()
		self.throw = nil
	end
	RunService:UnbindFromRenderStep("DemonShopHitCameraRestore")
	RunService:UnbindFromRenderStep("DemonShopHitCamera")
	self.hitView:Clear()
	self.hitState=HitRules.New()
	self:ExitView()
	RestoreHiddenPlayers(self)
	if self.completeFlash then
		SetBatchFlash(self.view, self.completeFlash.id, self.completeFlash.batch, nil)
		self.completeFlash = nil
	end
	RestoreTableSigilFlash(self)
	self.paintCamera:Destroy()
	self.ui:UnbindActions()
	self.padTexts:Destroy()
	UIManager.GetTargetGuiManager():Destroy()
	if self.worldInteraction then self.worldInteraction:Destroy(); self.worldInteraction = nil end
	if self.closePersonalShop then
		self.closePersonalShop()
		self.closePersonalShop = nil
	end
	if self.closeBruteShop then
		self.closeBruteShop()
		self.closeBruteShop = nil
	end
	if self.closeCameraHideWatch then
		self.closeCameraHideWatch()
		self.closeCameraHideWatch = nil
	end
	self.scope:Destroy()
	self.potionShelf:Destroy()
	if self.autoPotionShelf then
		self.autoPotionShelf:Destroy()
	end
	if self.automationView then
		self.automationView:Destroy()
		self.automationView = nil
	end
	if self.altarLoopSound then
		Sound.Stop(self.altarLoopSound)
		self.altarLoopSound = nil
	end
	self.altarFx:Destroy()
	if self.brush3D then
		self.brush3D:Destroy()
	end
	if self.remoteBrush3D then
		self.remoteBrush3D:Destroy()
	end
	self.ignoreMouseMove, self.catchHardwareOrigin = false, false
	self.bodies:Destroy()
	self.view:Destroy()
	self.presentation:Clear()
	self.gunStrafe:Destroy()
	self.characterView:Destroy()
	self.initialized = false
end
return Client
