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
local AltarProgressView = require(script.Parent.AltarProgressView)
local PotionShelf = require(script.Parent.PotionShelfView)
local OverflowCountView = require(script.Parent.OverflowCountView)
local AutomationLineView = require(script.Parent.AutomationLineView)
local ProcessingText = require(script.Parent.ProcessingTextTool)
local ClientAutomationController = require(script.Parent.Processing.ClientAutomationController)
local ClientPaintController = require(script.Parent.Processing.ClientPaintController)
local ClientCombatController = require(script.Parent.Processing.ClientCombatController)
local ClientHudAndNoticeController = require(script.Parent.Processing.ClientHudAndNoticeController)
local ClientManualTutorialController = require(script.Parent.Processing.ClientManualTutorialController)
local PersonalShop = require(script.Parent.Shops.PersonalShop)
local BruteShop = require(script.Parent.Shops.BruteShop)
local PersonalRules = require(Shared.PersonalUpgradeRules)
local BulletHitbox = require(Shared.BulletHitbox)
local TouchJumpController = require(script.Parent.TouchJumpController)
local ClientGunController = require(script.Parent.ClientGunController)
local ClientGunStrafe = require(script.Parent.ClientGunStrafe)
local DamagePopupView = require(script.Parent.DamagePopupView)
local ClientCarryCart = require(script.Parent.ClientCarryCart)
local FirstPersonController = require(script.Parent.FirstPersonController)
local FirstPersonInteractionController = require(script.Parent.FirstPersonInteractionController)
local PermanentDisplayStandController = require(script.Parent.UIManager.PermanentDisplayStandController)
local CustomerView = require(script.Parent.CustomerView)
local PaintSpeechBubble = require(script.Parent.PaintSpeechBubble)
local ClientHorrorManager = require(script.Parent.Horror.ClientHorrorManager)
local ClientVfxMountManager = require(script.Parent.ClientVfxMountManager)
local QuickCommandView = require(script.Parent.QuickCommandView)
local Client = {}
Client.__index = Client
local player = Players.LocalPlayer
local ShelfVisibilityInterval = 0.10
local function IsCutsceneActive(): boolean
	return player:GetAttribute("OpeningActive") == true or player:GetAttribute("CutsceneActive") == true
end
type HiddenCarriedEntry = {
	model: Model,
	parts: { [BasePart]: number },
	decals: { [Decal]: number },
	textures: { [Texture]: number },
	guis: { [LayerCollector]: boolean },
	effects: { [Instance]: boolean },
	descConn: RBXScriptConnection?,
}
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
		lastAltarExtractSound: number?,
		lastAltarSnapSound: number?,
		onAltarBurstShake: ((position: Vector3, quality: number) -> ())?,
		altarShakeStarted: number?,
		altarShakeScale: number,
		altarShakeCamera: Camera?,
		altarShakeOffset: CFrame,
		altarShakeApplied: CFrame?,
		potionShelf: PotionShelf.View,
		autoPotionShelf: PotionShelf.View?,
		overflowCountView: OverflowCountView.View?,
		altarProgress: AltarProgressView.View?,
		automationView: AutomationLineView.View?,
		customerView: CustomerView.View?,
		paintSpeech: PaintSpeechBubble.Controller,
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
		target: string?,
		nearTable: boolean,
		lastSync: number,
		synced: boolean,
		lastHint: number,
		messageEnds: number,
		touchGuiEnabled: boolean?,
		hiddenPlayerParts: { [Instance]: boolean }?,
		hidePlayersScope: Lifecycle.Lifecycle?,
		hiddenCarriedItems: { [string]: HiddenCarriedEntry },
		padTextsBound: { [Model]: boolean },
		ignoreMouseMove: boolean,
		catchHardwareOrigin: boolean,
		completeFlash: { id: string, started: number, batch: { string }?, duration: number, intensity: number }?,
		completeRitualEnds: number?,
		ritualPlayed: boolean?,
		ritualSession: string?,
		sigilFlash: { started: number, duration: number, entries: { { inst: Instance, prop: string, base: any } } }?,
		initialized: boolean,
		closeCameraHideWatch: (() -> ())?,
		throw: ManualThrow.Controller?,
		touchJump: TouchJumpController.Controller?,
		gun: ClientGunController.Controller?,
		damagePopup: DamagePopupView.View?,
		gunStrafe: ClientGunStrafe.Controller,
		firstPerson: FirstPersonController.Controller?,
		firstPersonInteraction: FirstPersonInteractionController.Controller?,
		horror: ClientHorrorManager.Manager?,
		vfxMount: ClientVfxMountManager.Manager?,
		tutorial: ClientManualTutorialController.Controller?,
		brush3D: PaintBrush3DView.Controller?,
		remoteBrush3D: PaintBrush3DView.Controller?,
		brushNetSentAt: number,
		brushNetVisible: boolean,
		brushNetPressed: boolean,
		pendingBrushGlow: boolean,
		_automationHost: ClientAutomationController.Host?,
		_paintCallbacks: ClientPaintController.Callbacks?,
		_combatCallbacks: ClientCombatController.Callbacks?,
		_hudCallbacks: ClientHudAndNoticeController.Callbacks?,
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
local function FindAltarSea(root: Instance): BasePart?
	local fallback: BasePart? = nil
	for _, descendant in root:GetDescendants() do
		if descendant.Name == "Sea" and descendant:IsA("BasePart") then
			if descendant:FindFirstChild("Portal") or descendant:FindFirstChild("Texture") or descendant:FindFirstChild("Steam") then
				return descendant
			end
			if not fallback then
				fallback = descendant
			end
		end
	end
	return fallback
end
local altarSea: BasePart? = FindAltarSea(altarModel)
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
local interactionModels: {[string]: Instance} = {
	Pool = district:WaitForChild("SoulHoldingPool"),
	Table = tableModel,
	Altar = altarModel,
	Shelf = displayModel,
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
	interactionModels.Chute = OptionalPart(autoLine, "FastChuteCover") or (if autoLine then autoLine:FindFirstChild("FastChuteCover") else nil) or chutePrompt
	positions.Chute = chutePrompt.Position
end
if autoOutputPrompt then
	interactionAnchors.AutoOutput = autoOutputPrompt
	interactionModels.AutoOutput = autoRuneMachine or autoOutputPrompt
	positions.AutoOutput = autoOutputPrompt.Position
end
if autoShelfPickup then
	interactionAnchors.AutoShelf = autoShelfPickup
	local autoRack = if autoSmelterMachine then autoSmelterMachine:FindFirstChild("AutoPotionRack") else nil
	interactionModels.AutoShelf = autoRack or autoSmelterMachine or autoShelfPickup
	positions.AutoShelf = autoShelfPickup.Position
end
local personalShopPositions = PersonalShop.CollectShopPositions()
if #personalShopPositions > 0 then
	positions.PersonalShop = personalShopPositions[1]
end
local function TablePose(slot: number?): CFrame
	local index = slot or 1
	local spec = tableSlotSpecs[index]
	if spec then
		return spec.pose
	end
	return tableSlotSpecs[1].pose + (Rotation.BatchOffset(index) or Vector3.zero)
end
local paintEnv: ClientPaintController.Env = {
	tableModel = tableModel,
	tablePlacement = tablePlacement,
	furnaceMouth = furnaceMouth,
	tablePose = TablePose,
}
local PaintCallbacks: (self: Client) -> ClientPaintController.Callbacks
local CombatCallbacks: (self: Client) -> ClientCombatController.Callbacks
local HudCallbacks: (self: Client) -> ClientHudAndNoticeController.Callbacks
local function AsPaintState(self: Client): ClientPaintController.PaintState
	return self :: any
end
local function AsCombatState(self: Client): ClientCombatController.CombatState
	return self :: any
end
local function AsHudState(self: Client): ClientHudAndNoticeController.HudState
	return self :: any
end
local function GetShelfPickupRange(anchor: BasePart?): number
	local prompt = anchor and anchor:FindFirstChild("WorldInteractionPrompt")
	return if prompt and prompt:IsA("ProximityPrompt") and prompt.MaxActivationDistance > 0
		then prompt.MaxActivationDistance else Config.Player.Interaction.Range
end
local stationRanges: { [string]: number } = {}
for name, anchor in interactionAnchors do
	stationRanges[name] = GetShelfPickupRange(anchor)
end

local function ShouldHideCarriedItems(self: Client): boolean
	return (self.paintId ~= nil)
		or (self.paintCamera.follow ~= nil)
		or (self.horror ~= nil and self.horror.wallRitual.locked == true)
end

local function IsCarriedToggleEffect(inst: Instance): boolean
	return inst:IsA("ParticleEmitter")
		or inst:IsA("Trail")
		or inst:IsA("Beam")
		or inst:IsA("Light")
		or inst:IsA("Highlight")
end

local function HideCarriedDescendant(entry: HiddenCarriedEntry, desc: Instance): ()
	if desc:IsA("BasePart") then
		if entry.parts[desc] == nil then
			entry.parts[desc] = desc.LocalTransparencyModifier
		end
		desc.LocalTransparencyModifier = 1
	elseif desc:IsA("Decal") then
		local decalAny = desc :: any
		if entry.decals[desc] == nil then
			entry.decals[desc] = decalAny.LocalTransparencyModifier
		end
		decalAny.LocalTransparencyModifier = 1
	elseif desc:IsA("Texture") then
		if entry.textures[desc] == nil then
			entry.textures[desc] = desc.Transparency
		end
		desc.Transparency = 1
	elseif desc:IsA("BillboardGui") or desc:IsA("SurfaceGui") then
		local gui: LayerCollector = desc
		if entry.guis[gui] == nil then
			entry.guis[gui] = gui.Enabled
		end
		gui.Enabled = false
	elseif IsCarriedToggleEffect(desc) then
		local fxAny = desc :: any
		if entry.effects[desc] == nil then
			entry.effects[desc] = fxAny.Enabled
		end
		fxAny.Enabled = false
	end
end

local function RestoreCarriedEntry(entry: HiddenCarriedEntry): ()
	if entry.descConn then
		entry.descConn:Disconnect()
		entry.descConn = nil
	end
	for part, old in entry.parts do
		if part.Parent then
			part.LocalTransparencyModifier = old
		end
	end
	table.clear(entry.parts)
	for decal, old in entry.decals do
		if decal.Parent then
			(decal :: any).LocalTransparencyModifier = old
		end
	end
	table.clear(entry.decals)
	for tex, old in entry.textures do
		if tex.Parent then
			tex.Transparency = old
		end
	end
	table.clear(entry.textures)
	for gui, old in entry.guis do
		if gui.Parent then
			gui.Enabled = old
		end
	end
	table.clear(entry.guis)
	for fx, old in entry.effects do
		if fx.Parent then
			(fx :: any).Enabled = old
		end
	end
	table.clear(entry.effects)
end

local function RestoreAllHiddenCarriedItems(self: Client): ()
	for _, entry in self.hiddenCarriedItems do
		RestoreCarriedEntry(entry)
	end
	table.clear(self.hiddenCarriedItems)
end

local function ReleaseNoLongerCarriedItems(self: Client): ()
	if not ShouldHideCarriedItems(self) then
		for id, entry in self.hiddenCarriedItems do
			local item = self.items[id]
			if not item or item.location ~= "Carried" or item.holder ~= player.UserId or item.model ~= entry.model or entry.model.Parent == nil then
				RestoreCarriedEntry(entry)
				self.hiddenCarriedItems[id] = nil
			end
		end
		return
	end
	for id, entry in self.hiddenCarriedItems do
		local item = self.items[id]
		if not item or item.location ~= "Carried" or item.model ~= entry.model or entry.model.Parent == nil then
			RestoreCarriedEntry(entry)
			self.hiddenCarriedItems[id] = nil
		end
	end
end

local function HideCarriedItem(self: Client, id: string, model: Model): ()
	local existing = self.hiddenCarriedItems[id]
	if existing then
		if existing.model == model then
			-- 防止 WhiteBodyPresentationManager.Release 或 ApplyFaceState 在同帧重置 LocalTransparencyModifier
			for part in existing.parts do
				if part.Parent and part.LocalTransparencyModifier ~= 1 then
					part.LocalTransparencyModifier = 1
				end
			end
			for decal in existing.decals do
				if decal.Parent then
					local decalAny = decal :: any
					if decalAny.LocalTransparencyModifier ~= 1 then
						decalAny.LocalTransparencyModifier = 1
					end
				end
			end
			return
		end
		RestoreCarriedEntry(existing)
		self.hiddenCarriedItems[id] = nil
	end
	local entry: HiddenCarriedEntry = {
		model = model,
		parts = {},
		decals = {},
		textures = {},
		guis = {},
		effects = {},
		descConn = nil,
	}
	for _, desc in model:GetDescendants() do
		HideCarriedDescendant(entry, desc)
	end
	entry.descConn = model.DescendantAdded:Connect(function(desc: Instance): ()
		if self.hiddenCarriedItems[id] == entry then
			HideCarriedDescendant(entry, desc)
		end
	end)
	self.hiddenCarriedItems[id] = entry
end

local function SyncHiddenCarriedItems(self: Client): ()
	ReleaseNoLongerCarriedItems(self)
	local hideAll = ShouldHideCarriedItems(self)
	for id, item in self.items do
		if item.location == "Carried" and not item.carrySlot and item.model and item.model.Parent then
			if hideAll or item.holder == player.UserId then
				HideCarriedItem(self, id, item.model)
			end
		end
	end
end

function Client.new(): Client
	local playerGui = player:WaitForChild("PlayerGui") :: PlayerGui
	local defaultBrush = TotemConfig.Get(nil).brush
	local tableView, hitView, paint = Presentation.new(), HitPresentation.new(), PaintView.new()
	local bodies = WhiteBodies.new(tableView, hitView, function(id, model)
		if model then paint:Bind(id,model) else paint:Detach(id) end
	end)
	local altarFx = AltarFurnace.new(furnaceMouth, shelfSign, altarSea)
	bodies:SetAltarEnvironment(furnaceMouth, altarSea, function(position: Vector3, intensity: number)
		altarFx:PlaySplash(position, intensity)
	end)
	local potionShelf = PotionShelf.new(positions.Shelf, playerGui, GetShelfPickupRange(interactionAnchors.Shelf))
	local autoPotionShelf = PotionShelf.new(positions.AutoShelf or Vector3.new(9.50, 2.10, -25.20), playerGui, GetShelfPickupRange(autoShelfPickup), "AutoPotionShelfPresentation")
	local overflowCountView = OverflowCountView.new(playerGui, {
		pool = poolFloor,
		chute = chuteDropZone,
		autoOutput = autoOutputPrompt,
	})
	local smelterCenter = OptionalPart(autoSmelterMachine, "MachineCenterAnchor")
	local altarProgress = AltarProgressView.new(playerGui, furnaceMouth, smelterCenter)
	local automationView = AutomationLineView.new(district, paint)
	local customerView = CustomerView.new(district)
	altarFx:SetArrivalCallback(function(shelfKey: string, count: number)
		potionShelf:ReleaseArrival(shelfKey, count, os.clock())
	end)
	if automationView then
		automationView:SetArrivalCallbacks(function(shelfKey: string, count: number)
			autoPotionShelf:HoldArrival(shelfKey, count)
		end, function(shelfKey: string, count: number)
			autoPotionShelf:ReleaseArrival(shelfKey, count, os.clock())
		end)
	end
	return setmetatable(
		{
			scope = Lifecycle.new(),
			ui = UIManager.GetGameScreenGuiManager(),
			padTexts = ProcessingText.new(),
			view = paint,
			presentation = tableView,
			characterView = CharacterPresentation.new(),
			gunStrafe = ClientGunStrafe.new(),
			damagePopup = nil,
			horror = nil,
			vfxMount = nil,
			tutorial = ClientManualTutorialController.new(UIManager.GetGameScreenGuiManager()),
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
			altarFx = altarFx,
			altarProgress = altarProgress,
			altarLoopSound = nil,
			lastAltarExtractSound = nil,
			lastAltarSnapSound = nil,
			onAltarBurstShake = nil,
			altarShakeStarted = nil,
			altarShakeScale = 1,
			altarShakeCamera = nil,
			altarShakeOffset = CFrame.identity,
			altarShakeApplied = nil,
			potionShelf = potionShelf,
			autoPotionShelf = autoPotionShelf,
			overflowCountView = overflowCountView,
			automationView = automationView,
			customerView = customerView,
			paintSpeech = PaintSpeechBubble.new(),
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
			localTotemDesynced = false,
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
			hiddenCarriedItems = {},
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
			firstPerson = nil,
			_automationHost = nil,
			_paintCallbacks = nil,
			_combatCallbacks = nil,
			_hudCallbacks = nil,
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
	return ClientHudAndNoticeController.Carried(AsHudState(self))
end
function Client.Held(self: Client): Types.ItemView?
	return ClientHudAndNoticeController.Held(AsHudState(self), HudCallbacks(self))
end
function Client.ShoulderOccupied(self: Client): boolean
	return ClientHudAndNoticeController.ShoulderOccupied(AsHudState(self))
end
function Client.Potions(self: Client): Hints.Potions
	return ClientHudAndNoticeController.Potions(AsHudState(self))
end
function Client.ExitView(self: Client, altarIntakeEnds: number?): ()
	ClientPaintController.ExitView(AsPaintState(self), PaintCallbacks(self), paintEnv, altarIntakeEnds)
end
function Client.EnterView(self: Client, id: string, session: string, frames: Types.BodyPose?, batch: { string }?, totemId: string?, readyAt: number?): ()
	ClientPaintController.EnterView(AsPaintState(self), PaintCallbacks(self), paintEnv, id, session, frames, batch, totemId, readyAt)
end
function Client.IsCombatInputAllowed(self: Client): boolean
	if self.horror and self.horror.director.kind then return false end
	return ClientCombatController.IsCombatInputAllowed(AsCombatState(self), CombatCallbacks(self))
end

function Client.CancelHitFeedback(self: Client): ()
	ClientCombatController.CancelHitFeedback(AsCombatState(self))
end

function Client.HitFeedback(self: Client, now: number, final: boolean, upgrade: boolean, headshot: boolean?): ()
	ClientCombatController.HitFeedback(AsCombatState(self), CombatCallbacks(self), now, final, upgrade, headshot)
end

function Client.Attack(self: Client, now: number, tool: Tool, level: number): ()
	ClientCombatController.Attack(AsCombatState(self), now, tool, level)
end

function Client.SetAttackHeld(self: Client, held: boolean): ()
	ClientCombatController.SetAttackHeld(AsCombatState(self), CombatCallbacks(self), held)
end

function Client.UpdateMelee(self: Client, now: number): ()
	ClientCombatController.UpdateMelee(AsCombatState(self), CombatCallbacks(self), now)
end

function Client.OnHit(self: Client, notice: Types.Notice): ()
	ClientCombatController.OnHit(AsCombatState(self), CombatCallbacks(self), notice)
	if self.tutorial and notice.actor == player.UserId and notice.id then
		local item = self.items[notice.id]
		local isStreetBody = (item and item.kind == "Body") or string.sub(notice.id, 1, 7) ~= "Horror:"
		if isStreetBody then
			if (notice.hits or 0) >= Config.Npc.Street.StunHits then
				self.tutorial:OnAction("StunNpc")
			else
				self.tutorial:OnAttackTarget(notice.id)
			end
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
	if notice.kind == "ChainLightning" then
		if self.gun then
			self.gun:OnChainLightning(notice)
		end
		return
	end
	if notice.kind == "StatusEffect" then
		if self.gun then
			self.gun:OnStatusEffect(notice)
		end
		return
	end
	if notice.kind == "AttackResult" then
		ClientCombatController.HandleAttackResult(AsCombatState(self), notice)
		return
	end
	if notice.kind == "Swing" then
		ClientCombatController.HandleSwing(notice)
		return
	end
	if notice.kind == "CustomerTrade" and notice.customerTrade then
		if self.customerView then
			self.customerView:PlayTrade(notice.customerTrade)
		end
		if self.tutorial then
			self.tutorial:OnCustomerTrade(os.clock())
			if notice.customerTrade.submitterUserId == player.UserId then
				self.tutorial:OnAction("SubmitPotion")
			end
		end
		return
	end
	if notice.kind == "PersonalUpgrades" and notice.personalLevels then
		if self.tutorial then
			self.tutorial:OnPersonalUpgrades(notice.personalLevels)
		end
	end
	ClientHudAndNoticeController.HandleNotice(AsHudState(self), HudCallbacks(self), positions, notice)
	if self.tutorial and notice.kind == "FinishPaint" and notice.session == self.session then
		self.tutorial:OnAction("FinishPaint")
	end
end
function Client.RequestPaintEnd(self: Client): ()
	ClientPaintController.RequestPaintEnd(AsPaintState(self))
end
function Client.TakeTable(self: Client): ()
	ClientPaintController.TakeTable(AsPaintState(self), PaintCallbacks(self))
end
function Client.SamplePaint(self: Client, now: number): Vector2?
	return ClientPaintController.SamplePaint(AsPaintState(self), paintEnv, now)
end
function Client.Paint(self: Client, now: number, dt: number?): Vector2?
	return ClientPaintController.Paint(AsPaintState(self), PaintCallbacks(self), paintEnv, now, dt)
end
function Client.StepPaintRotation(self: Client, dt: number): ()
	ClientPaintController.StepPaintRotation(AsPaintState(self), dt)
end

function Client.Update(self: Client, dt: number): ()
	local now = os.clock()
	debug.profilebegin("Processing.Throw")
	if self.throw then
		self.throw:Update(workspace:GetServerTimeNow())
	end
	debug.profileend()
	debug.profilebegin("Processing.WorldInteraction")
	if self.worldInteraction then self.worldInteraction:Refresh() end
	debug.profileend()
	debug.profilebegin("Processing.SyncNotice")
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
	debug.profileend()
	local snapshot = self.snapshot
	if self.horror and self.horror.director.kind then return end
	debug.profilebegin("Processing.Paint")
	ClientPaintController.StepPaintRender(AsPaintState(self), PaintCallbacks(self), paintEnv, now, dt)
	if self.paintSpeech then
		self.paintSpeech:Step({
			now = now,
			paintId = self.paintId,
			localProgress = self.localProgress,
			drawing = self.drawing,
			flipping = self.presentation:IsFlipping(),
			visualClosing = self.visualClosing,
			snapshot = self.snapshot,
			items = self.items,
			resolveModel = function(id: string): Model?
				local paintModel = self.bodies:GetPaintModel(id)
				if paintModel then
					return paintModel
				end
				if self.paintId == id and self.presentation.model then
					return self.presentation.model
				end
				local item = self.items[id]
				return if item then item.model else nil
			end,
		})
	end
	debug.profileend()
	if now - self.lastHint < 0.1 then
		return
	end
	self.lastHint = now
	debug.profilebegin("Processing.CombatHud")
	local hudFrame = ClientHudAndNoticeController.RefreshCombatAndActionHud(AsHudState(self), HudCallbacks(self))
	debug.profileend()
	if self.paintId then
		ClientPaintController.StepPaintAssistHint(AsPaintState(self), PaintCallbacks(self), now)
		return
	end
	if self.paintCamera.follow ~= nil then
		return
	end
	debug.profilebegin("Processing.Hints")
	ClientHudAndNoticeController.RefreshProximityHints(AsHudState(self), HudCallbacks(self), positions, hudFrame, stationRanges)
	debug.profileend()
end
function Client.OnInput(self: Client, input: InputObject, processed: boolean): ()
	if self.visualClosing then return end
	if IsCutsceneActive() then return end
	if processed then
		return
	end
	if self.paintId and (input.UserInputType == Enum.UserInputType.MouseButton1 or input.UserInputType == Enum.UserInputType.Touch) then
		ClientPaintController.HandleInputBegan(AsPaintState(self), PaintCallbacks(self), input, paintEnv)
	elseif input.KeyCode == Enum.KeyCode.Q then
		self:TakeTable()
	elseif input.UserInputType == Enum.UserInputType.MouseButton1 then
		local character = player.Character
		local hasEquippedTool = character ~= nil and character:FindFirstChildOfClass("Tool") ~= nil
		if not hasEquippedTool and self.throw and self.throw:OnMouseBegan(input) then
			return
		end
		self:SetAttackHeld(true)
	end
end
function Client.OnMove(self: Client, input: InputObject): ()
	if self.throw and self.throw:OnInputChanged(input) then
		return
	end
	ClientPaintController.HandleInputMoved(AsPaintState(self), input)
end
function Client.OnRelease(self: Client, input: InputObject): ()
	if input.UserInputType == Enum.UserInputType.MouseButton1 then
		self:SetAttackHeld(false)
	end
	if self.throw and self.throw:OnInputEnded(input) then
		return
	end
	ClientPaintController.HandleInputEnded(AsPaintState(self), PaintCallbacks(self), input, paintEnv)
end
function Client.ResetPaintView(self: Client): ()
	ClientPaintController.ResetPaintView(AsPaintState(self))
end
function Client.PlayAltarOutput(self: Client, output: Types.AltarOutput, slots: Types.PotionShelfStock): number
	return ClientHudAndNoticeController.PlayAltarOutput(AsHudState(self), output, slots)
end

local function IsObserverInBasementOrStair(self: Client): boolean
	if self.horror ~= nil then
		return self.horror:IsObserverInBasementOrStair()
	end
	local character = player.Character
	local root = if character then character:FindFirstChild("HumanoidRootPart") else nil
	return root ~= nil and root:IsA("BasePart") and root.Position.Y <= 16.5
end

function Client.UpdateAltar(self: Client, now: number): ()
	ClientHudAndNoticeController.UpdateAltar(AsHudState(self), now, IsObserverInBasementOrStair(self))
end
local function AutomationHost(self: Client): ClientAutomationController.Host
	if self._automationHost then
		return self._automationHost
	end
	local host: ClientAutomationController.Host = {
		padsFolder = padsFolder,
		autoRuneMachine = autoRuneMachine,
		autoSmelterMachine = autoSmelterMachine,
		getPadTexts = function(): ProcessingText.Controller
			return self.padTexts
		end,
		getPadTextsBound = function(): { [Model]: boolean }
			return self.padTextsBound
		end,
		getScope = function(): Lifecycle.Lifecycle
			return self.scope
		end,
		getCoins = function(): number
			local rawCoins = player:GetAttribute("Coins")
			return if typeof(rawCoins) == "number" then rawCoins else 0
		end,
	}
	self._automationHost = host
	return host
end
function Client.UpdateAutomationViews(self: Client, snapshot: Types.Snapshot?): ()
	ClientAutomationController.UpdateAutomationViews(AutomationHost(self), snapshot)
	if self.customerView then
		self.customerView:ApplySnapshot(snapshot)
	end
	if self.overflowCountView then
		self.overflowCountView:ApplySnapshot(snapshot, os.clock())
	end
end
function Client.BindBruteNameplates(self: Client): ()
	ClientAutomationController.BindBruteNameplates(AutomationHost(self))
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
	self.damagePopup = DamagePopupView.new(self.ui:GetDamagePopupLayer())
	if self.horror then
		self.horror:SetDamagePopupCallback(function(
			targetId: string,
			worldPos: Vector3,
			damage: number,
			isHeadshot: boolean,
			damageSource: string?,
			actorUserId: number
		): ()
			local isLocal = actorUserId == player.UserId
			if self.damagePopup then
				self.damagePopup:Spawn(targetId, worldPos, damage, isHeadshot, damageSource, isLocal)
			end
			if isLocal and isHeadshot and self.gun and damageSource == "Melee" then
				self.gun:ShowHitmarker(true)
			end
		end)
	end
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
	self.closeBruteShop = BruteShop.Init(gui, self.scope, function(textId: GameTexts.TextId): ()
		self:Text("NoticeText", { textId = textId })
		self.messageEnds = os.clock() + 2.5
	end)
	self.worldInteraction = WorldInteractionManager.new(interactionAnchors, function(): WorldInteractionManager.State
		local character = player.Character
		local humanoid = character and character:FindFirstChildOfClass("Humanoid")
		local modal = gui:FindFirstChild("ModalButton") :: GuiButton?
		local rawUnpainted = player:GetAttribute("CarryUnpaintedOverflowCount")
		local rawPainted = player:GetAttribute("CarryPaintedOverflowCount")
		local carryOverflow: WorldInteractionRules.CarryOverflow = {
			unpainted = if typeof(rawUnpainted) == "number" and rawUnpainted > 0 then math.floor(rawUnpainted) else 0,
			painted = if typeof(rawPainted) == "number" and rawPainted > 0 then math.floor(rawPainted) else 0,
		}
		return {snapshot=self.snapshot, items=self.items, held=self:Held(), carried=self:Carried(), carryOverflow=carryOverflow, potions=self:Potions(), enabled=self.initialized and self.synced and not self.paintId and humanoid ~= nil and humanoid.Health > 0 and not (modal and modal.Visible) and not (self.horror and self.horror:IsActionBlocked())}
	end, {
		stationModels = interactionModels,
		stationFallbackUsePromptRange = { Sigil = true },
		registerTarget = function(info: WorldInteractionManager.ExternalTargetInfo): () -> ()
			return FirstPersonInteractionController.RegisterTarget(info)
		end,
		isExternalInputBlocked = function(): boolean
			return FirstPersonInteractionController.IsInputBlocked()
		end,
	})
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
					or (character ~= nil and character:FindFirstChildOfClass("Tool") ~= nil)
					or (self.horror and self.horror:IsActionBlocked())
				then
					return false
				end
				if UIManager.HasShowingWindow() or UIManager.IsMouseUnlocked() then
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
						local headPart = if self.bodies then self.bodies:GetVisualPart(id, "Head") else nil
						if not headPart and item.model then
							local foundHead = item.model:FindFirstChild("Head")
							if foundHead and foundHead:IsA("BasePart") then
								headPart = foundHead
							end
						end
						local headPos = if headPart then headPart.Position else (part.Position + Vector3.new(0, 1.4, 0))
						local headRadius = if headPart
							then math.max(
								Config.Combat.Headshot.MinHeadRadius,
								math.max(headPart.Size.X, headPart.Size.Y, headPart.Size.Z) * Config.Combat.Headshot.HeadRadiusScale
							)
							else 0.7
						local visualModel = (if self.bodies then self.bodies:GetVisualModel(id) else nil) or item.model
						local inHitReact = (if self.bodies then self.bodies:IsInHitReaction(id) else false)
							or (item.model:GetAttribute("MotionState") == "Hit")
						local secondaryHeadPos: Vector3? = nil
						if inHitReact then
							local rootPart = if self.bodies then self.bodies:GetVisualPart(id, "HumanoidRootPart") else nil
							if not rootPart and item.model then
								local primary = item.model.PrimaryPart
								if primary and primary:IsA("BasePart") then
									rootPart = primary
								end
							end
							if rootPart then
								local standingHeadOffsetY = if headPart then math.clamp(headPart.Size.Y * 2.0, 1.9, 2.4) else 2.1
								secondaryHeadPos = Vector3.new(
									rootPart.Position.X,
									rootPart.Position.Y + standingHeadOffsetY,
									rootPart.Position.Z
								)
							end
						end
						table.insert(list, {
							id = id,
							position = part.Position,
							radius = 1.6,
							headPosition = headPos,
							secondaryHeadPosition = secondaryHeadPos,
							headRadius = headRadius,
							headPart = headPart,
							model = visualModel,
							allowHeadshot = true,
						})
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
	self.scope:Connect(UserInputService.WindowFocusReleased:Connect(function(): ()
		ClientPaintController.OnPaintInputInterrupted(AsPaintState(self))
		self:SetAttackHeld(false)
		self:CancelHitFeedback()
		if self.throw then
			self.throw:Cancel()
		end
	end))
	self.scope:Connect(player:GetAttributeChangedSignal("CutsceneActive"):Connect(function(): ()
		if player:GetAttribute("CutsceneActive") ~= true then
			return
		end
		ClientPaintController.OnPaintInputInterrupted(AsPaintState(self))
		self:SetAttackHeld(false)
		self:CancelHitFeedback()
		if self.throw then
			self.throw:Cancel()
		end
	end))
	self.scope:Connect(GuiService.MenuOpened:Connect(function(): ()
		ClientPaintController.OnPaintInputInterrupted(AsPaintState(self))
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
		debug.profilebegin("Processing.PreSimulation")
		Tuning.Commit()
		self.characterView:Apply(workspace:GetServerTimeNow())
		self.gunStrafe:Apply(dt, self.gun ~= nil and self.gun:IsAimActive())
		local now=workspace:GetServerTimeNow()
		self.hitView:Apply(now)
		ReleaseNoLongerCarriedItems(self)
		self.bodies:Step(now,dt,self.paintId~=nil,ShouldHideCarriedItems(self))
		SyncHiddenCarriedItems(self)
		self:UpdateAltar(now)
		if self.presentation.model then
			if self.paintId and not player:GetAttribute("NightFilmActive") then
				self:StepPaintRotation(dt)
				self.presentation.targetOrientation=self.orientation
			end
			self.presentation:Update(TablePose(),math.min(dt,0.1),self.paintId ~= nil)
			self.bodies:SyncPaintBatch(tableSlotSpecs)
		end
		debug.profileend()
	end)
	self.scope:Connect(simulationPhase)
	self.bodies.phases={animationPhase,simulationPhase}
	self.bodies:OpenStudioDebug()
	self.firstPerson = FirstPersonController.new({
		ui = self.ui,
		isSuppressed = function(): boolean
			return self.paintId ~= nil
				or self.paintCamera.follow ~= nil
				or (self.horror ~= nil and self.horror.wallRitual.locked == true)
				or (self.horror ~= nil and self.horror.director.kind ~= nil)
		end,
		isGuiVisible = function(): boolean
			return gui.Enabled
		end,
		isLeftArmHidden = function(): boolean
			return self.characterView:IsCarryingLocal()
		end,
	})
	self.firstPersonInteraction = FirstPersonInteractionController.new({
		ui = self.ui,
		isSuppressed = function(): boolean
			return self.paintId ~= nil
				or self.paintCamera.follow ~= nil
				or (self.horror ~= nil and self.horror.wallRitual.locked == true)
				or (self.horror ~= nil and self.horror.director.kind ~= nil)
				or (modal ~= nil and modal:IsA("GuiObject") and modal.Visible)
		end,
		isGuiVisible = function(): boolean
			return gui.Enabled
		end,
		isGuidedTarget = function(id: string, kind: FirstPersonInteractionController.TargetKind, _targetInstance: Instance): boolean
			if not self.tutorial then
				return false
			end
			local guide = self.tutorial:GetActiveGuideTarget()
			if not guide then
				return false
			end
			local targetKind = guide.targetKind
			if targetKind == "PersonalShop" then
				return kind == "Shop" and string.sub(id, 1, 13) == "PersonalShop_"
			elseif targetKind == "NearestStunnedBody" then
				if kind ~= "Item" then
					return false
				end
				local itemId = string.sub(id, 6)
				if guide.lockedStunnedBodyId then
					return itemId == guide.lockedStunnedBodyId
				end
				local item = self.items[itemId]
				return item ~= nil and item.kind == "Body"
			elseif targetKind == "Pool" then
				if id == "Station_Pool" then
					return true
				end
				if kind == "Item" then
					local itemId = string.sub(id, 6)
					if guide.lockedPoolBodyId and itemId == guide.lockedPoolBodyId then
						return true
					end
					local item = self.items[itemId]
					return item ~= nil and item.kind == "Body" and item.location == "Pool"
				end
				return false
			elseif targetKind == "Table" or targetKind == "Altar" or targetKind == "Shelf" or targetKind == "Sigil" then
				return id == "Station_" .. targetKind
			end
			return false
		end,
	})
	PermanentDisplayStandController.SetExternalPromptRegistrar(function(reg: PermanentDisplayStandController.ExternalStandPromptRegistration): () -> ()
		local standRange = Config.Player.Interaction.StandSurfaceRange or 8.0
		return FirstPersonInteractionController.RegisterTarget({
			id = reg.standId,
			kind = "Stand",
			targetInstance = reg.model,
			anchorPosition = function(): Vector3
				return reg.promptAnchor.Position
			end,
			maxDistance = standRange,
			fallbackDistance = math.min(standRange, Config.Player.Interaction.FallbackSurfaceRange or 5.5),
			getState = function()
				local actionText, objectText = reg.getActionAndObject()
				return {
					signature = reg.standId .. ":" .. actionText .. ":" .. objectText,
					actionText = actionText,
					objectText = objectText,
					holdDuration = 0,
					keyCode = if reg.prompt then reg.prompt.KeyboardKeyCode else Enum.KeyCode.E,
					gamepadKeyCode = if reg.prompt then reg.prompt.GamepadKeyCode else Enum.KeyCode.ButtonX,
				}
			end,
			onTrigger = function(): ()
				reg.onTrigger()
			end,
		})
	end)
	self.onAltarBurstShake = function(position: Vector3, quality: number): ()
		if self.paintId or IsCutsceneActive() then return end
		local character = player.Character
		local root = if character then character:FindFirstChild("HumanoidRootPart") else nil
		if not root or not root:IsA("BasePart") then return end
		if (root.Position - position).Magnitude > Physics.AltarToss.CameraShakeRange then return end
		self.altarShakeStarted = workspace:GetServerTimeNow()
		self.altarShakeScale = if quality >= 3 then 1.25 elseif quality == 2 then 1.1 else 1.0
	end
	RunService:BindToRenderStep("DemonShopHitCameraRestore",Enum.RenderPriority.Camera.Value-1,function(): ()
		local shakeCam = self.altarShakeCamera
		if shakeCam and self.altarShakeApplied and shakeCam.CFrame == self.altarShakeApplied then
			shakeCam.CFrame = shakeCam.CFrame * self.altarShakeOffset:Inverse()
		end
		self.altarShakeCamera, self.altarShakeApplied, self.altarShakeOffset = nil, nil, CFrame.identity
		self.hitView:RestoreCamera()
	end)
	RunService:BindToRenderStep("DemonShopHitCamera",Enum.RenderPriority.Camera.Value+1,function(): ()
		local now=workspace:GetServerTimeNow()
		local character=player.Character
		local humanoid=character and character:FindFirstChildOfClass("Humanoid")
		local enabled=not self.paintId and not self:ShoulderOccupied() and humanoid~=nil and humanoid.Health>0 and character~=nil and PersonalRules.FindWeapon(character)~=nil
		self.hitView:UpdateCamera(now,enabled)
		self.hitView:UpdateEffects(now)
		local shakeStarted = self.altarShakeStarted
		local camera = workspace.CurrentCamera
		if shakeStarted and camera and not self.paintId and not IsCutsceneActive() then
			local duration = Physics.AltarToss.CameraShakeDuration
			local age = now - shakeStarted
			if age < 0 or age >= duration then
				self.altarShakeStarted = nil
			else
				local decay = (1 - age / duration) ^ 2
				local pulse = math.cos(age * 46) * decay * self.altarShakeScale
				local offset = Physics.AltarToss.CameraShakeOffset * pulse
				local angle = Physics.AltarToss.CameraShakeAngle * pulse
				self.altarShakeOffset = CFrame.new(offset, offset * 0.65, 0) * CFrame.Angles(-angle * 0.5, 0, angle)
				self.altarShakeCamera = camera
				camera.CFrame = camera.CFrame * self.altarShakeOffset
				self.altarShakeApplied = camera.CFrame
			end
		elseif shakeStarted then
			self.altarShakeStarted = nil
		end
	end)
	local shelfVisibilityElapsed = ShelfVisibilityInterval
	self.scope:Connect(RunService.Heartbeat:Connect(function(dt: number): ()
		shelfVisibilityElapsed += dt
		if shelfVisibilityElapsed < ShelfVisibilityInterval then return end
		shelfVisibilityElapsed = 0
		local character = player.Character
		local root = character and character:FindFirstChild("HumanoidRootPart")
		local position = if root and root:IsA("BasePart") then root.Position else nil
		self.potionShelf:UpdateVisibility(position)
		if self.autoPotionShelf then
			self.autoPotionShelf:UpdateVisibility(position)
		end
	end))
	self.scope:Connect(RunService.RenderStepped:Connect(function(dt): ()
		debug.profilebegin("Processing.Render")
		debug.profilebegin("Processing.ShelvesAndToss")
		self.paintCamera:StepToss(workspace:GetServerTimeNow(), dt)
		self.potionShelf:Step(os.clock())
		if self.autoPotionShelf then
			self.autoPotionShelf:Step(os.clock())
		end
		if self.overflowCountView then
			self.overflowCountView:Step(os.clock(), self.paintId ~= nil or self.ui:IsHorrorSuppressed())
		end
		debug.profileend()
		debug.profilebegin("Processing.Automation")
		if self.altarProgress then
			self.altarProgress:UpdateAutoSmelter(
				if self.snapshot then self.snapshot.autoSmelterEnds else nil,
				workspace:GetServerTimeNow(),
				self.paintId ~= nil or self.ui:IsHorrorSuppressed() or not IsObserverInBasementOrStair(self)
			)
		end
		if self.automationView then
			self.automationView:Step(self.snapshot, self.items, os.clock(), workspace:GetServerTimeNow())
		end
		debug.profileend()
		debug.profilebegin("Processing.Customer")
		if self.customerView then
			self.customerView:Update(workspace:GetServerTimeNow(), dt)
		end
		debug.profileend()
		debug.profilebegin("Processing.Combat")
		if self.gun then
			self.gun:Update(dt)
		end
		self:UpdateMelee(workspace:GetServerTimeNow())
		debug.profileend()
		debug.profilebegin("Processing.Cart")
		ClientCarryCart.Step(dt)
		debug.profileend()
		debug.profilebegin("Processing.Horror")
		if self.horror then
			self.horror:Update(dt)
		end
		if self.damagePopup then
			self.damagePopup:Step(dt)
		end
		debug.profileend()
		debug.profilebegin("Processing.Visibility")
		SyncHiddenCarriedItems(self)
		debug.profileend()
		debug.profilebegin("Processing.Tutorial")
		if self.tutorial then
			self.tutorial:Step(dt, os.clock(), {
				positions = positions,
				items = self.items,
				snapshot = self.snapshot,
				carried = self:Carried(),
				potions = self:Potions(),
				isPainting = self.paintId ~= nil or self.paintCamera.follow ~= nil,
				guiEnabled = gui.Enabled,
				dawnBannerBlocking = self.horror ~= nil and self.horror:IsDawnBannerPendingOrActive(),
			})
		end
		debug.profileend()
		debug.profilebegin("Processing.Update")
		self:Update(dt)
		debug.profileend()
		debug.profileend()
	end))
	task.defer(function()
		if self.scope.alive and self.view then
			self.view:Prewarm()
		end
	end)
end
function Client.OnHorrorRoundReset(self: Client, wipeState: string): ()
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
	if self.paintSpeech then
		self.paintSpeech:Clear()
	end
	ClientPaintController.RestoreHiddenPlayers(AsPaintState(self))
	RestoreAllHiddenCarriedItems(self)
	ClientPaintController.ClearRitualVisuals(AsPaintState(self))
	self.completeRitualEnds = 0
	if wipeState == "Complete" then
		self.ritualPlayed = false
		self.ritualSession = nil
	end
	if self.tutorial and wipeState == "Complete" then
		self.tutorial:Reset()
	end
	UIManager.CloseAllWindow()
end
function Client.IsWeaponEquipGuideActive(self: Client): boolean
	return self.tutorial ~= nil and self.tutorial:IsWeaponEquipGuideActive()
end

function Client.Destroy(self: Client): ()
	self.meleeHeld, self.meleeTool, self.combatModal = false, nil, nil
	if self.firstPerson then
		self.firstPerson:Destroy()
		self.firstPerson = nil
	end
	if self.horror then
		self.horror:Destroy()
		self.horror = nil
	end
	if self.tutorial then
		self.tutorial:Destroy()
		self.tutorial = nil
	end
	if self.vfxMount then
		self.vfxMount:Destroy()
		self.vfxMount = nil
	end
	if self.gun then
		self.gun:Destroy()
		self.gun = nil
	end
	if self.damagePopup then
		self.damagePopup:Destroy()
		self.damagePopup = nil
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
	if self.paintSpeech then
		self.paintSpeech:Clear()
	end
	ClientPaintController.RestoreHiddenPlayers(AsPaintState(self))
	RestoreAllHiddenCarriedItems(self)
	ClientPaintController.ClearRitualVisuals(AsPaintState(self))
	self.paintCamera:Destroy()
	self.ui:UnbindActions()
	self.padTexts:Destroy()
	UIManager.GetTargetGuiManager():Destroy()
	PermanentDisplayStandController.SetExternalPromptRegistrar(nil)
	if self.firstPersonInteraction then
		self.firstPersonInteraction:Destroy()
		self.firstPersonInteraction = nil
	end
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
	if self.overflowCountView then
		self.overflowCountView:Destroy()
		self.overflowCountView = nil
	end
	if self.automationView then
		self.automationView:Destroy()
		self.automationView = nil
	end
	if self.customerView then
		self.customerView:Destroy()
		self.customerView = nil
	end
	if self.paintSpeech then
		self.paintSpeech:Destroy()
	end
	if self.altarLoopSound then
		Sound.Stop(self.altarLoopSound)
		self.altarLoopSound = nil
	end
	if self.altarProgress then
		self.altarProgress:Destroy()
		self.altarProgress = nil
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
PaintCallbacks = function(self: Client): ClientPaintController.Callbacks
	if self._paintCallbacks then
		return self._paintCallbacks
	end
	local cb: ClientPaintController.Callbacks = {
		setText = function(name: string, description: GameTexts.Description?): ()
			self:Text(name, description)
		end,
		cancelHitFeedback = function(): ()
			self:CancelHitFeedback()
		end,
		held = function(): Types.ItemView?
			return self:Held()
		end,
		samplePaint = function(now: number): Vector2?
			return self:SamplePaint(now)
		end,
		paint = function(now: number, dt: number?): Vector2?
			return self:Paint(now, dt)
		end,
		requestPaintEnd = function(): ()
			self:RequestPaintEnd()
		end,
	}
	self._paintCallbacks = cb
	return cb
end
CombatCallbacks = function(self: Client): ClientCombatController.Callbacks
	if self._combatCallbacks then
		return self._combatCallbacks
	end
	local cb: ClientCombatController.Callbacks = {
		shoulderOccupied = function(): boolean
			return self:ShoulderOccupied()
		end,
		isCombatInputAllowed = function(): boolean
			return self:IsCombatInputAllowed()
		end,
		cancelHitFeedback = function(): ()
			self:CancelHitFeedback()
		end,
		hitFeedback = function(now: number, final: boolean, upgrade: boolean, headshot: boolean?): ()
			self:HitFeedback(now, final, upgrade, headshot)
		end,
		attack = function(now: number, tool: Tool, level: number): ()
			self:Attack(now, tool, level)
		end,
		updateMelee = function(now: number): ()
			self:UpdateMelee(now)
		end,
	}
	self._combatCallbacks = cb
	return cb
end
HudCallbacks = function(self: Client): ClientHudAndNoticeController.Callbacks
	if self._hudCallbacks then
		return self._hudCallbacks
	end
	local cb: ClientHudAndNoticeController.Callbacks = {
		text = function(name: string, description: GameTexts.Description?): ()
			self:Text(name, description)
		end,
		notice = function(notice: Types.Notice): ()
			self:Notice(notice)
		end,
		carried = function(): { Types.ItemView }
			return self:Carried()
		end,
		held = function(): Types.ItemView?
			return self:Held()
		end,
		shoulderOccupied = function(): boolean
			return self:ShoulderOccupied()
		end,
		potions = function(): Hints.Potions
			return self:Potions()
		end,
		onHit = function(notice: Types.Notice): ()
			self:OnHit(notice)
		end,
		playAltarOutput = function(output: Types.AltarOutput, slots: Types.PotionShelfStock): number
			return self:PlayAltarOutput(output, slots)
		end,
		updateAutomationViews = function(snapshot: Types.Snapshot?): ()
			if self.UpdateAutomationViews then
				self:UpdateAutomationViews(snapshot)
			end
		end,
		enterView = function(id: string, session: string, frames: Types.BodyPose?, batch: { string }?, totemId: string?, readyAt: number?): ()
			self:EnterView(id, session, frames, batch, totemId, readyAt)
		end,
		exitView = function(altarIntakeEnds: number?): ()
			self:ExitView(altarIntakeEnds)
		end,
		requestPaintEnd = function(): ()
			self:RequestPaintEnd()
		end,
		syncMachineWorking = function(snapshot: Types.Snapshot?, serverNow: number): ()
			if self._automationHost then
				ClientAutomationController.SyncMachineWorking(self._automationHost, snapshot, serverNow)
			end
		end,
		snapshotBatch = function(items: { [string]: Types.ItemView }): { string }
			return ClientPaintController.SnapshotBatch(items)
		end,
		syncLocalProgressFromServer = function(progress: number, allowFinish: boolean): ()
			ClientPaintController.SyncLocalProgressFromServer(AsPaintState(self), progress, allowFinish)
		end,
		triggerCompletionRitual = function(id: string, batch: { string }?, isOperator: boolean, totemId: string?): ()
			ClientPaintController.TriggerCompletionRitual(AsPaintState(self), paintEnv, id, batch, isOperator, totemId)
		end,
		followAltarBatch = function(id: string, altarLandEnds: number, altarBatchEnds: number?): ()
			ClientPaintController.FollowAltarBatch(AsPaintState(self), paintEnv, id, altarLandEnds, altarBatchEnds)
		end,
	}
	self._hudCallbacks = cb
	return cb
end
return Client
