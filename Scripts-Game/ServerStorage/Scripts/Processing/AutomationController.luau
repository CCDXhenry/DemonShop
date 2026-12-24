-- 服务端自动化产线控制器：负责设施解锁、底盘世界状态同步、流水线步进与打手代理协调
--!strict
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local HttpService = game:GetService("HttpService")
local TweenService = game:GetService("TweenService")
local Shared = ReplicatedStorage.Scripts.Shared
local Config = require(Shared.GameConfig)
local GameData = require(Shared.GameData)
local Types = require(Shared.GameTypes)
local Net = require(Shared.ProcessingNet)
local Lifecycle = require(Shared.LifecycleTool)
local Physics = require(Shared.PhysicsConfig)
local VisualRules = require(Shared.VisualRules)
local AutomationRules = require(Shared.AutomationRules)
local AutoRunePattern = require(Shared.AutoRunePattern)
local RuneTotemConfig = require(Shared.RuneTotemConfig)
local BruteRules = require(Shared.BruteUpgradeRules)
local Info = require(script.Parent.Parent.ServerGameInfo)
local Scene = require(script.Parent.Parent.Scene)
local NPC = require(script.Parent.Parent.NPC)
local Carry = require(script.Parent.Parent.Carry)
local AutomationAgents = require(script.Parent.Parent.AutomationAgents)

export type PlayerCoinData = {
	IsActive: (Player) -> boolean,
	CanSpendCoins: ((Player, number) -> boolean)?,
	SpendCoins: ((Player, number) -> boolean)?,
	TrySpendCoins: ((Player, number) -> boolean)?,
}

export type Context = {
	data: PlayerCoinData,
	runtime: Folder,
	scope: Lifecycle.Lifecycle,
	items: { [string]: Types.Item },
	players: { [Player]: any }?,
	stationVersions: { [string]: number },
	chuteVisible: { string },
	autoPaintedVisible: { string },
	autoOutputSlides: { [string]: { kind: "Ramp" | "Shift", startedAt: number, origin: CFrame, duration: number } },
	autoOverflowSlides: { { id: string, model: Model, startedAt: number, origin: CFrame, target: CFrame, duration: number } },
	unlockedFacilities: { [number]: boolean },
	unlockLocks: { [number]: boolean },
	hiddenFacilities: { [Model]: { () -> () } },
	dimmedFacilityLights: { [number]: { () -> () } },
	padRestores: { () -> () },
	coverRestores: { () -> () },
	autoIntakeQueue: { string },
	autoIntakeSlides: { [string]: { kind: "Entry" | "Shift", slot: number, startedAt: number, origin: CFrame, duration: number } },
	autoRuneVisualQueue: { { id: string, segments: { Types.VisualSegment }, revision: number } },
	autoShelfCounts: { [number]: number },
	bruteUpgrades: BruteRules.BruteUpgradeState,
	isClosing: () -> boolean,
	getRoot: (player: Player) -> BasePart?,
	getAgents: () -> AutomationAgents.State?,
	setAgents: (state: AutomationAgents.State?) -> (),
	getChuteOverflowCount: () -> number,
	pushChuteOverflow: (quality: number) -> (),
	popChuteOverflow: () -> number,
	getChuteCount: () -> number,
	getAutoPaintedCount: () -> number,
	getAutoPaintedOverflowCount: () -> number,
	pushAutoPaintedOverflow: (quality: number) -> (),
	popAutoPaintedOverflow: () -> number,
	getAutoShelfCount: () -> number,
	incrementAutoShelfTakeSerial: () -> (),
	onAutoPotionProduced: (() -> ())?,
	getAutoRuneItemId: () -> string?,
	setAutoRuneItemId: (id: string?) -> (),
	getAutoRuneVirtualQuality: () -> number?,
	setAutoRuneVirtualQuality: (quality: number?) -> (),
	getAutoRuneEnds: () -> number,
	setAutoRuneEnds: (ends: number) -> (),
	getAutoRuneIntake: () -> { startedAt: number, origin: CFrame, fromQueue: boolean? }?,
	setAutoRuneIntake: (intake: { startedAt: number, origin: CFrame, fromQueue: boolean? }?) -> (),
	getAutoRuneSegments: () -> { Types.VisualSegment }?,
	setAutoRuneSegments: (segments: { Types.VisualSegment }?) -> (),
	getAutoRuneCursor: () -> number,
	setAutoRuneCursor: (cursor: number) -> (),
	getAutoSmelterItemId: () -> string?,
	setAutoSmelterItemId: (id: string?) -> (),
	getAutoSmelterVirtualQuality: () -> number?,
	setAutoSmelterVirtualQuality: (quality: number?) -> (),
	getAutoTransfer: () -> { startedAt: number, origin: CFrame, fromOutput: boolean }?,
	setAutoTransfer: (transfer: { startedAt: number, origin: CFrame, fromOutput: boolean }?) -> (),
	getAutoSmelterEnds: () -> number,
	setAutoSmelterEnds: (ends: number) -> (),
	bodyPosition: (item: Types.Item) -> Vector3?,
	removeFromChuteAndCollapse: (id: string, removedPos: Vector3?, now: number) -> (),
	replenishChuteVisible: () -> (),
	pushChuteItem: (item: Types.Item, restoreTool: boolean?) -> (),
	spawnAutoPaintedBody: (quality: number?) -> Types.Item?,
	peekAutoPaintedItem: () -> Types.Item?,
	pushAutoPaintedItem: (item: Types.Item, now: number?, animateFromBed: boolean?) -> (),
	replenishAutoPaintedVisible: (now: number?) -> (),
	takeAutoPaintedOverflow: () -> number,
	markAutoPaintedAppearance: (item: Types.Item) -> (),
	payPotionSale: (baseValue: number, warnIfBlocked: boolean, sellType: ("Manual" | "Auto")?) -> boolean,
	canPayPotionSale: (baseValue: number) -> boolean,
	isCustomerReady: () -> boolean,
	beginCustomerTrade: (submitterUserId: number?, fromPosition: Vector3, count: number, baseValue: number, warnIfBlocked: boolean, qualities: { number }?, qualityCounts: { [number]: number }?) -> boolean,
	applyBruteGunPassives: ((bruteActorId: number, tier: GameData.WeaponConfig, targetId: string, item: Types.Item?, hitPos: Vector3, now: number) -> ())?,
	onFacilityUnlocked: ((player: Player, facilityId: number, cost: number) -> ())?,
	changed: () -> (),
}

local FacilityId = GameData.FacilityId
local FacilityModels: { [number]: Model? } = {
	[FacilityId.FastChute] = Scene.FastChuteLanding,
	[FacilityId.AutoRune] = Scene.AutoRuneMachine,
	[FacilityId.AutoSmelter] = Scene.AutoSmelterMachine,
}

local AutomationController = {}

local activeFastChuteDoorTween: Tween? = nil
local fastChuteDoorClosedSize: Vector3? = nil
local fastChuteDoorClosedCFrame: CFrame? = nil

local function CancelFastChuteDoorTween(): ()
	if activeFastChuteDoorTween then
		activeFastChuteDoorTween:Cancel()
		activeFastChuteDoorTween = nil
	end
end

local function ComputeFastChuteDoorOpenTarget(closedSize: Vector3, closedCFrame: CFrame): (Vector3, CFrame)
	local remainHeight = math.clamp(Config.Automation.FastChuteDoor.OpenRemainingHeight, 0.1, closedSize.Y)
	local targetSize = Vector3.new(closedSize.X, remainHeight, closedSize.Z)
	local liftOffset = (closedSize.Y - remainHeight) * 0.5
	local targetCFrame = closedCFrame * CFrame.new(0, liftOffset, 0)
	return targetSize, targetCFrame
end

local function ApplyFastChuteDoorOpen(animate: boolean): ()
	local rollup = Scene.FastChuteDoorRollup
	if not rollup then
		return
	end
	CancelFastChuteDoorTween()
	local closedSize = fastChuteDoorClosedSize or rollup.Size
	local closedCFrame = fastChuteDoorClosedCFrame or rollup.CFrame
	local targetSize, targetCFrame = ComputeFastChuteDoorOpenTarget(closedSize, closedCFrame)
	if Scene.FastChuteDoor then
		Scene.FastChuteDoor:SetAttribute("Unlocked", true)
	end
	local duration = Config.Automation.FastChuteDoor.OpenDurationSeconds
	if animate and duration > 0 then
		local tween = TweenService:Create(
			rollup,
			TweenInfo.new(duration, Enum.EasingStyle.Quad, Enum.EasingDirection.InOut),
			{ Size = targetSize, CFrame = targetCFrame }
		)
		activeFastChuteDoorTween = tween
		tween.Completed:Connect(function(): ()
			if activeFastChuteDoorTween == tween then
				activeFastChuteDoorTween = nil
			end
		end)
		tween:Play()
	else
		rollup.Size = targetSize
		rollup.CFrame = targetCFrame
	end
end

local function ModelPivot(model: Model): CFrame
	local ok, pivot = pcall(function(): CFrame
		return model:GetPivot()
	end)
	if ok and typeof(pivot) == "CFrame" then
		return pivot
	end
	local primary = model.PrimaryPart
	return if primary then primary.CFrame else CFrame.identity
end

local function DisableEffectDescendant(descendant: Instance, includeLayerCollector: boolean): (() -> ())?
	if (includeLayerCollector and descendant:IsA("LayerCollector"))
		or descendant:IsA("Light")
		or descendant:IsA("ParticleEmitter")
		or descendant:IsA("Beam")
		or descendant:IsA("Trail")
		or descendant:IsA("Smoke")
		or descendant:IsA("Fire")
		or descendant:IsA("Sparkles")
		or descendant:IsA("Highlight")
	then
		-- 这些实例都具有可写的 Enabled 属性，统一记录和恢复。
		local effect = (descendant :: unknown) :: { Enabled: boolean }
		local enabled = effect.Enabled
		effect.Enabled = false
		return function()
			effect.Enabled = enabled
		end
	end
	return nil
end

local function HideFacilityDescendant(descendant: Instance): (() -> ())?
	if descendant:IsA("BasePart") then
		if descendant.CollisionGroup == Physics.CageWallGroup then
			return nil
		end
		local transparency = descendant.Transparency
		local canCollide = descendant.CanCollide
		local canQuery = descendant.CanQuery
		local canTouch = descendant.CanTouch
		descendant.Transparency = 1
		descendant.CanCollide = false
		descendant.CanQuery = false
		descendant.CanTouch = false
		return function()
			descendant.Transparency = transparency
			descendant.CanQuery = canQuery
			descendant.CanCollide = canCollide
			descendant.CanTouch = canTouch
		end
	elseif descendant:IsA("Decal") then
		local transparency = descendant.Transparency
		descendant.Transparency = 1
		return function()
			descendant.Transparency = transparency
		end
	end
	return DisableEffectDescendant(descendant, true)
end

local function DimFacilityLightDescendant(descendant: Instance): (() -> ())?
	if descendant:IsA("BasePart") and descendant.Material == Enum.Material.Neon then
		local material = descendant.Material
		local color = descendant.Color
		descendant.Material = Enum.Material.SmoothPlastic
		descendant.Color = Color3.fromRGB(48, 48, 54)
		return function()
			descendant.Material = material
			descendant.Color = color
		end
	end
	return DisableEffectDescendant(descendant, false)
end

local function ChutePartSpeed(part: BasePart): number
	local ok, velocity = pcall(function(): Vector3
		return part.AssemblyLinearVelocity
	end)
	return if ok and typeof(velocity) == "Vector3" then velocity.Magnitude else 0
end

local function IsChuteItemReadyForAutoRune(item: Types.Item, now: number): boolean
	if item.model.Parent == nil then
		return false
	end
	local physicsMode = item.model:GetAttribute("PhysicsMode")
	if physicsMode == "CageStatic" then
		if item.poolToss ~= nil then
			return false
		end
		local arriveAt = math.max(item.chuteEnteredAt or 0, if item.cageState then item.cageState.arriveAt else 0)
		return now >= arriveAt + Config.Automation.Line.ChuteDwellSeconds
	end
	local enteredAt = item.chuteEnteredAt or 0
	if now - enteredAt >= Config.Automation.Line.ChuteMaxSettleWaitSeconds then
		return true
	end
	local asleep = physicsMode == "CageSleep"
	local torso = item.model:FindFirstChild("UpperTorso") or item.model.PrimaryPart
	if not torso or not torso:IsA("BasePart") then
		item.chuteSettledSince = item.chuteSettledSince or now
		return now - (item.chuteSettledSince :: number) >= Config.Automation.Line.ChuteDwellSeconds
	end
	local speed = if asleep then 0 else ChutePartSpeed(torso)
	local nearFloor = asleep or torso.Position.Y <= Scene.ChuteFloorTopY() + 4.5
	if speed <= Config.Automation.Line.ChuteSettleSpeed and nearFloor then
		item.chuteSettledSince = item.chuteSettledSince or now
	else
		item.chuteSettledSince = nil
	end
	return item.chuteSettledSince ~= nil and (now - (item.chuteSettledSince :: number)) >= Config.Automation.Line.ChuteDwellSeconds
end

local function AdvanceAutoRuneVisual(ctx: Context, now: number): ()
	local id = ctx.getAutoRuneItemId()
	local item = if id then ctx.items[id] else nil
	local pattern = ctx.getAutoRuneSegments()
	if not item or not pattern then
		return
	end
	local autoRuneEnds = ctx.getAutoRuneEnds()
	local duration = math.max(Config.Automation.Line.RuneSeconds, 1e-3)
	local startedAt = autoRuneEnds - duration
	local intakeDelay = math.min(Config.Automation.Line.RuneIntakeSeconds or 0, duration * 0.5)
	local paintWindow = math.max(duration - intakeDelay, 1e-3)
	local alpha = 1
	if now < autoRuneEnds then
		local paintStart = startedAt + intakeDelay
		if now < paintStart then
			return
		end
		alpha = math.clamp((now - paintStart) / paintWindow, 0, 1)
	end
	local target = if alpha >= 1 then #pattern else math.floor(alpha * #pattern + 1e-6)
	if #pattern == 1 and now < autoRuneEnds then
		return
	end
	local cursor = ctx.getAutoRuneCursor()
	if target <= cursor then
		return
	end
	local slice: { Types.VisualSegment } = {}
	for index = cursor + 1, target do
		table.insert(slice, pattern[index])
	end
	ctx.setAutoRuneCursor(target)
	AutomationController.QueueAutoRuneSegments(ctx, item, slice)
end

local function BeginAutoTransfer(ctx: Context, item: Types.Item?, now: number): ()
	ctx.setAutoSmelterItemId(if item then item.id else HttpService:GenerateGUID(false))
	local fromOutput = item == nil or item.location == "AutoOutput"
	local origin = Scene.AutoOutputPose(1)
	if item then
		ctx.autoOutputSlides[item.id] = nil
		origin = ModelPivot(item.model)
		item.location = "AutoSmelter"
		item.stage = "Painted"
		item.progress = 1
		item.streetSlot = false
		item.version += 1
		ctx.markAutoPaintedAppearance(item)
	end
	ctx.setAutoTransfer({ startedAt = now, origin = origin, fromOutput = fromOutput })
end

local function SyncAutoIntakeSlots(ctx: Context, now: number): boolean
	local changed = false
	for index = #ctx.autoIntakeQueue, 1, -1 do
		local id = ctx.autoIntakeQueue[index]
		local item = ctx.items[id]
		if not item or item.model.Parent == nil or item.location ~= "AutoIntake" then
			table.remove(ctx.autoIntakeQueue, index)
			ctx.autoIntakeSlides[id] = nil
			changed = true
		end
	end
	for index, id in ctx.autoIntakeQueue do
		local item = ctx.items[id]
		if not item then
			continue
		end
		local slide = ctx.autoIntakeSlides[id]
		if slide then
			if slide.kind == "Entry" then
				slide.slot = index
				continue
			elseif slide.kind == "Shift" and slide.slot == index then
				continue
			end
		end
		local target = Scene.AutoIntakeSlotPose(index)
		local currentPivot = ModelPivot(item.model)
		if (currentPivot.Position - target.Position).Magnitude > 0.05 then
			ctx.autoIntakeSlides[id] = {
				kind = "Shift",
				slot = index,
				startedAt = now,
				origin = currentPivot,
				duration = Config.Automation.Line.IntakeShiftSeconds,
			}
		else
			ctx.autoIntakeSlides[id] = nil
		end
	end
	return changed
end

local function FillAutoIntakeQueue(ctx: Context, now: number): boolean
	if not AutomationController.IsFacilityUnlocked(ctx, GameData.FacilityId.AutoRune) then
		return false
	end
	local changed = SyncAutoIntakeSlots(ctx, now)
	while #ctx.autoIntakeQueue < Config.Automation.Line.IntakeQueueLimit and ctx.getChuteCount() > 0 do
		local nextItem = AutomationController.TakeReadyChuteItem(ctx, now)
		if not nextItem then
			break
		end
		local model = nextItem.model
		local origin = ModelPivot(model)
		nextItem.location = "AutoIntake"
		nextItem.stage = "Unpainted"
		nextItem.chuteEnteredAt = nil
		nextItem.chuteSettledSince = nil
		nextItem.version += 1
		Carry.Static(nextItem, origin, false)
		table.insert(ctx.autoIntakeQueue, nextItem.id)
		ctx.autoIntakeSlides[nextItem.id] = {
			kind = "Entry",
			slot = #ctx.autoIntakeQueue,
			startedAt = now,
			origin = origin,
			duration = Config.Automation.Line.IntakeEntrySeconds,
		}
		changed = true
	end
	return changed
end

local function AdvanceAutoIntakeSlides(ctx: Context, now: number): ()
	for index, id in ctx.autoIntakeQueue do
		local slide = ctx.autoIntakeSlides[id]
		if not slide then
			continue
		end
		local item = ctx.items[id]
		if not item or item.model.Parent == nil then
			ctx.autoIntakeSlides[id] = nil
			continue
		end
		local target = Scene.AutoIntakeSlotPose(index)
		local duration = math.max(slide.duration, 1e-3)
		local alpha = math.clamp((now - slide.startedAt) / duration, 0, 1)
		local pose: CFrame
		if alpha >= 1 then
			pose = target
			ctx.autoIntakeSlides[id] = nil
		elseif slide.kind == "Entry" then
			pose = Scene.AutoIntakeEntryPose(alpha, slide.origin, target)
		else
			local eased = alpha * alpha * (3 - 2 * alpha)
			pose = slide.origin:Lerp(target, eased)
		end
		local model = item.model
		model:PivotTo(pose)
	end
end

local function AdvanceAutoRuneIntake(ctx: Context, now: number): ()
	local intake = ctx.getAutoRuneIntake()
	local id = ctx.getAutoRuneItemId()
	local item = if intake and id then ctx.items[id] else nil
	if not intake or not item or item.model.Parent == nil then
		ctx.setAutoRuneIntake(nil)
		return
	end
	local duration = math.max(Config.Automation.Line.RuneIntakeSeconds, 1e-3)
	local alpha = math.clamp((now - intake.startedAt) / duration, 0, 1)
	local bed = Scene.AutoRunePose()
	local pose: CFrame
	if alpha >= 1 then
		pose = bed
		ctx.setAutoRuneIntake(nil)
	else
		pose = Scene.AutoIntakePose(alpha, intake.origin, bed, intake.fromQueue)
	end
	local model = item.model
	model:PivotTo(pose)
end

local function AdvanceAutoOutputSlides(ctx: Context, now: number): boolean
	local changed = false
	for index, id in ctx.autoPaintedVisible do
		local slide = ctx.autoOutputSlides[id]
		if not slide then
			continue
		end
		local item = ctx.items[id]
		if not item or item.model.Parent == nil then
			ctx.autoOutputSlides[id] = nil
			continue
		end
		local target = Scene.AutoOutputPose(index)
		local duration = math.max(slide.duration, 1e-3)
		local alpha = math.clamp((now - slide.startedAt) / duration, 0, 1)
		local pose: CFrame
		if alpha >= 1 then
			pose = target
			ctx.autoOutputSlides[id] = nil
		elseif slide.kind == "Ramp" then
			pose = Scene.AutoRampPose(alpha, slide.origin, target)
		else
			local eased = alpha * alpha * (3 - 2 * alpha)
			pose = slide.origin:Lerp(target, eased)
		end
		local model = item.model
		model:PivotTo(pose)
	end
	for index = #ctx.autoOverflowSlides, 1, -1 do
		local slide = ctx.autoOverflowSlides[index]
		local duration = math.max(slide.duration, 1e-3)
		local alpha = math.clamp((now - slide.startedAt) / duration, 0, 1)
		if alpha >= 1 or slide.model.Parent == nil then
			local item = ctx.items[slide.id]
			if item then
				Carry.Detach(item, false)
				NPC.StopMotion(item)
				ctx.items[slide.id] = nil
			end
			if slide.model.Parent ~= nil then
				slide.model:Destroy()
			end
			table.remove(ctx.autoOverflowSlides, index)
			changed = true
		else
			local model = slide.model
			model:PivotTo(Scene.AutoRampPose(alpha, slide.origin, slide.target))
		end
	end
	return changed
end

local function AdvanceAutoTransfer(ctx: Context, now: number): boolean
	local transfer = ctx.getAutoTransfer()
	if not transfer then
		return false
	end
	local elapsed = math.max(0, now - transfer.startedAt)
	local toPass = if transfer.fromOutput then Config.Automation.Line.TransferAlignSeconds else Config.Automation.Line.TransferToPassSeconds
	local lightEnd = toPass + Config.Automation.Line.TransferLightSeconds
	local arrival = lightEnd + Config.Automation.Line.TransferToFurnaceSeconds
	local _, _, pass, inlet = Scene.AutoTransferPoses()
	local furnace = Scene.AutoSmelterPose()
	local pose = furnace
	if elapsed < toPass then
		local alpha = elapsed / toPass
		if transfer.fromOutput then
			pose = transfer.origin:Lerp(pass, alpha)
		else
			pose = Scene.AutoRampPose(alpha, transfer.origin, pass)
		end
	elseif elapsed < lightEnd then
		pose = pass
	elseif elapsed < arrival then
		local alpha = (elapsed - lightEnd) / Config.Automation.Line.TransferToFurnaceSeconds
		pose = if alpha < 0.8 then pass:Lerp(inlet, alpha / 0.8) else inlet:Lerp(furnace, (alpha - 0.8) / 0.2)
	end
	Scene.SetAutoTransferLight(elapsed >= toPass and elapsed < lightEnd)
	local id = ctx.getAutoSmelterItemId()
	local item = if id then ctx.items[id] else nil
	if item then
		local model = item.model
		model:PivotTo(pose)
	end
	if elapsed < arrival then
		return false
	end
	ctx.setAutoTransfer(nil)
	ctx.setAutoSmelterEnds(transfer.startedAt + arrival + Config.Automation.Line.SmelterSeconds)
	if item then
		item.stage = "Converting"
		item.version += 1
	end
	return true
end

function AutomationController.IsAutomationLocation(location: string): boolean
	return location == "Chute"
		or location == "AutoIntake"
		or location == "AutoOutput"
		or location == "AutoOverflow"
		or location == "AutoRune"
		or location == "AutoSmelter"
		or location == "BruteCarried"
end

function AutomationController.QueueAutoRuneSegments(ctx: Context, item: Types.Item, segments: { Types.VisualSegment }): ()
	if #segments == 0 then
		return
	end
	local state = item.visualState or VisualRules.New()
	item.visualState = state
	local batch: { Types.VisualSegment } = {}
	local function FlushBatch(): ()
		if #batch == 0 then
			return
		end
		state.revision += 1
		local packet = batch
		batch = {}
		table.insert(ctx.autoRuneVisualQueue, { id = item.id, segments = packet, revision = state.revision })
	end
	for _, segment in segments do
		if state.segments[segment.key] == nil then
			local stored = table.clone(segment)
			state.segments[stored.key] = stored
			state.count += 1
			table.insert(batch, stored)
			if #batch >= Config.Paint.Network.VisualBatchSize then
				FlushBatch()
			end
		end
	end
	FlushBatch()
end

function AutomationController.FlushAutoRuneVisuals(ctx: Context): ()
	local queue = ctx.autoRuneVisualQueue
	if #queue == 0 then
		return
	end
	local packets = table.clone(queue)
	table.clear(queue)
	for _, packet in packets do
		if ctx.items[packet.id] then
			Net.Broadcast({
				kind = "VisualDelta",
				id = packet.id,
				segments = packet.segments,
				visualRevision = packet.revision,
			})
		end
	end
end

function AutomationController.IsFacilityUnlocked(ctx: Context, facilityId: number): boolean
	return ctx.unlockedFacilities[facilityId] == true
end

local function SyncBruteShop(ctx: Context): ()
	local line = Scene.AutomationLine
	local shop = if line then line:FindFirstChild("BruteShop") else nil
	if not shop or not shop:IsA("Model") then
		return
	end

	local restores = ctx.hiddenFacilities[shop]
	if AutomationController.IsFacilityUnlocked(ctx, FacilityId.Brute1) or AutomationController.IsFacilityUnlocked(ctx, FacilityId.Brute2) then
		if restores then
			ctx.hiddenFacilities[shop] = nil
			for _, restore in restores do
				restore()
			end
		end
	elseif not restores then
		local restoreDescendants = {}
		for _, descendant in shop:GetDescendants() do
			if descendant:IsA("ProximityPrompt") then
				local enabled = descendant.Enabled
				descendant.Enabled = false
				table.insert(restoreDescendants, function(): ()
					descendant.Enabled = enabled
				end)
			else
				local restore = HideFacilityDescendant(descendant)
				if restore then
					table.insert(restoreDescendants, restore)
				end
			end
		end
		ctx.hiddenFacilities[shop] = restoreDescendants
	end
end

function AutomationController.IsNearPad(ctx: Context, player: Player, facilityId: number): boolean
	local root = ctx.getRoot(player)
	local pads = Scene.GetUnlockPads(facilityId)
	if not root or #pads == 0 then
		return false
	end
	local radiusSq = Config.Automation.UnlockPad.TriggerRadius * Config.Automation.UnlockPad.TriggerRadius
	local heightTol = Config.Automation.UnlockPad.HeightTolerance
	for _, pad in pads do
		local trigger = pad:FindFirstChild("TriggerZone")
		local center = if trigger and trigger:IsA("BasePart") then trigger.Position else pad:GetPivot().Position
		local dx = root.Position.X - center.X
		local dz = root.Position.Z - center.Z
		local dy = math.abs(root.Position.Y - center.Y)
		if (dx * dx + dz * dz) <= radiusSq and dy <= heightTol then
			return true
		end
	end
	return false
end

function AutomationController.InitFacilityWorldState(ctx: Context): ()
	SyncBruteShop(ctx)
	if #ctx.padRestores == 0 then
		for _, pad in Scene.AllUnlockPads do
			local unlockedAttr = pad:GetAttribute("Unlocked")
			local padStateAttr = pad:GetAttribute("PadState")
			table.insert(ctx.padRestores, function(): ()
				pad:SetAttribute("Unlocked", unlockedAttr)
				pad:SetAttribute("PadState", padStateAttr)
			end)
			for _, descendant in pad:GetDescendants() do
				if descendant:IsA("BasePart") then
					local trans = descendant.Transparency
					local touch = descendant.CanTouch
					table.insert(ctx.padRestores, function(): ()
						descendant.Transparency = trans
						descendant.CanTouch = touch
					end)
				elseif descendant:IsA("PointLight") or descendant:IsA("BillboardGui") then
					local enabled = (descendant :: any).Enabled
					table.insert(ctx.padRestores, function(): ()
						(descendant :: any).Enabled = enabled
					end)
				end
			end
		end
	end
	if #ctx.coverRestores == 0 then
		if Scene.FastChuteCover then
			local cover = Scene.FastChuteCover
			local unlockedAttr = cover:GetAttribute("Unlocked")
			table.insert(ctx.coverRestores, function(): ()
				cover:SetAttribute("Unlocked", unlockedAttr)
			end)
			for _, descendant in cover:GetDescendants() do
				if descendant:IsA("BasePart") then
					local trans = descendant.Transparency
					local col = descendant.CanCollide
					local qry = descendant.CanQuery
					local tch = descendant.CanTouch
					table.insert(ctx.coverRestores, function(): ()
						descendant.Transparency = trans
						descendant.CanCollide = col
						descendant.CanQuery = qry
						descendant.CanTouch = tch
					end)
				elseif descendant:IsA("BillboardGui") or descendant:IsA("SurfaceGui") then
					local enabled = (descendant :: any).Enabled
					table.insert(ctx.coverRestores, function(): ()
						(descendant :: any).Enabled = enabled
					end)
				end
			end
		end
		if Scene.FastChuteDoorRollup then
			local rollup = Scene.FastChuteDoorRollup
			local door = Scene.FastChuteDoor
			local closedSize = rollup.Size
			local closedCFrame = rollup.CFrame
			local unlockedAttr = if door then door:GetAttribute("Unlocked") else nil
			fastChuteDoorClosedSize = closedSize
			fastChuteDoorClosedCFrame = closedCFrame
			table.insert(ctx.coverRestores, function(): ()
				CancelFastChuteDoorTween()
				rollup.Size = closedSize
				rollup.CFrame = closedCFrame
				if door then
					door:SetAttribute("Unlocked", unlockedAttr)
				end
			end)
		end
	end
	local fastChuteUnlocked = AutomationController.IsFacilityUnlocked(ctx, FacilityId.FastChute)
	Scene.SetChuteBarriersEnabled(fastChuteUnlocked)
	if fastChuteUnlocked then
		ApplyFastChuteDoorOpen(false)
	end
	for facilityId, model in FacilityModels do
		if model and not AutomationController.IsFacilityUnlocked(ctx, facilityId) then
			local restoreDescendants = {}
			for _, descendant in model:GetDescendants() do
				local restore = HideFacilityDescendant(descendant)
				if restore then
					table.insert(restoreDescendants, restore)
				end
			end
			ctx.hiddenFacilities[model] = restoreDescendants
			model:SetAttribute("Unlocked", false)
		end
	end
	for facilityId, folder in Scene.FacilityLights do
		if AutomationController.IsFacilityUnlocked(ctx, facilityId) then
			folder:SetAttribute("Unlocked", true)
		else
			local restoreDescendants = {}
			for _, descendant in folder:GetDescendants() do
				local restore = DimFacilityLightDescendant(descendant)
				if restore then
					table.insert(restoreDescendants, restore)
				end
			end
			ctx.dimmedFacilityLights[facilityId] = restoreDescendants
			folder:SetAttribute("Unlocked", false)
		end
	end
end

function AutomationController.ApplyFacilityWorldState(ctx: Context, facilityId: number): ()
	if facilityId == FacilityId.Brute1 or facilityId == FacilityId.Brute2 then
		SyncBruteShop(ctx)
	end
	for _, pad in Scene.GetUnlockPads(facilityId) do
		pad:SetAttribute("Unlocked", true)
		pad:SetAttribute("PadState", "Unlocked")
		for _, descendant in pad:GetDescendants() do
			if descendant:IsA("BasePart") then
				descendant.CanTouch = false
				if descendant.Name == "OuterRim" or descendant.Name == "GlowRing" or descendant.Name == "InnerDisc" or descendant.Name == "CenterGlyph" then
					descendant.Transparency = 1
				end
			elseif descendant:IsA("PointLight") then
				descendant.Enabled = false
			elseif descendant:IsA("BillboardGui") then
				descendant.Enabled = false
			end
		end
	end
	local model = FacilityModels[facilityId]
	if model then
		local restoreDescendants = ctx.hiddenFacilities[model]
		if restoreDescendants then
			ctx.hiddenFacilities[model] = nil
			for _, restore in restoreDescendants do
				restore()
			end
		end
		model:SetAttribute("Unlocked", true)
	end
	local lightFolder = Scene.FacilityLights[facilityId]
	if lightFolder then
		local restoreLights = ctx.dimmedFacilityLights[facilityId]
		if restoreLights then
			ctx.dimmedFacilityLights[facilityId] = nil
			for _, restore in restoreLights do
				restore()
			end
		end
		lightFolder:SetAttribute("Unlocked", true)
	end
	if facilityId == FacilityId.FastChute then
		Scene.SetChuteBarriersEnabled(true)
		ApplyFastChuteDoorOpen(true)
		local cover = Scene.FastChuteCover
		if cover then
			cover:SetAttribute("Unlocked", true)
			for _, descendant in cover:GetDescendants() do
				if descendant:IsA("BasePart") then
					descendant.CanCollide = false
					descendant.CanQuery = false
					descendant.CanTouch = false
					descendant.Transparency = 1
				elseif descendant:IsA("BillboardGui") then
					descendant.Enabled = false
				elseif descendant:IsA("SurfaceGui") then
					descendant.Enabled = false
				end
			end
		end
	elseif facilityId == FacilityId.Brute1 or facilityId == FacilityId.Brute2 or facilityId == FacilityId.AutoClerk then
		local state = AutomationController.EnsureAgents(ctx)
		AutomationAgents.SyncUnlocked(state, workspace:GetServerTimeNow())
	end
end

function AutomationController.EnsureAgents(ctx: Context): AutomationAgents.State
	local state = ctx.getAgents()
	if state and not state.destroyed then
		return state
	end
	local created = AutomationAgents.New({
		runtime = ctx.runtime,
		scope = ctx.scope,
		items = ctx.items,
		stationVersions = ctx.stationVersions,
		isUnlocked = function(facilityId: number): boolean
			return AutomationController.IsFacilityUnlocked(ctx, facilityId)
		end,
		getBruteLevels = function(variant: number): { [string]: number }?
			return ctx.bruteUpgrades[variant]
		end,
		getAutoShelfCount = function(): number
			return ctx.getAutoShelfCount()
		end,
		takeAutoShelf = function(): (number, number, { number }, string)
			local totalCount = 0
			local baseValue = 0
			local qualities: { number } = {}
			local visualLimit = math.max(1, Config.Customer.CrystalVisualMax or 8)
			local sortedQualities: { number } = {}
			for quality, count in ctx.autoShelfCounts do
				if count > 0 then
					table.insert(sortedQualities, quality)
				end
			end
			table.sort(sortedQualities)
			for _, quality in sortedQualities do
				local count = ctx.autoShelfCounts[quality] or 0
				if count > 0 then
					totalCount += count
					baseValue += count * GameData.GetPotionSellPrice(quality)
					for _ = 1, count do
						if #qualities >= visualLimit then
							break
						end
						table.insert(qualities, quality)
					end
				end
			end
			if totalCount <= 0 then
				return 0, 0, {}, ""
			end
			-- 背架先为每个实际有货的品质留位，再按轮次补齐，结算品质顺序保持原样。
			local display: { string } = {}
			for row = 1, 6 do
				for _, quality in sortedQualities do
					if #display < 6 and (ctx.autoShelfCounts[quality] or 0) >= row then
						table.insert(display, tostring(quality))
					end
				end
			end
			table.clear(ctx.autoShelfCounts)
			ctx.incrementAutoShelfTakeSerial()
			return totalCount, baseValue, qualities, table.concat(display, ",")
		end,
		payPotionSale = function(baseValue: number, warnIfBlocked: boolean, sellType: ("Manual" | "Auto")?): boolean
			return ctx.payPotionSale(baseValue, warnIfBlocked, sellType or "Auto")
		end,
		canPayPotionSale = function(baseValue: number): boolean
			return ctx.canPayPotionSale(baseValue)
		end,
		isCustomerReady = function(): boolean
			return ctx.isCustomerReady()
		end,
		beginCustomerTrade = function(submitterUserId: number?, fromPosition: Vector3, count: number, baseValue: number, warnIfBlocked: boolean, qualities: { number }?, qualityCounts: { [number]: number }?): boolean
			return ctx.beginCustomerTrade(submitterUserId, fromPosition, count, baseValue, warnIfBlocked, qualities, qualityCounts)
		end,
		pushChuteItem = function(item: Types.Item): ()
			ctx.pushChuteItem(item, false)
		end,
		pushChuteOverflow = function(quality: number): ()
			ctx.pushChuteOverflow(quality)
		end,
		replenishChuteVisible = function(): ()
			ctx.replenishChuteVisible()
		end,
		stepAutomation = function(now: number): boolean
			return AutomationController.StepAutomation(ctx, now)
		end,
		applyBruteGunPassives = ctx.applyBruteGunPassives,
		changed = function(): ()
			ctx.changed()
		end,
	})
	ctx.setAgents(created)
	return created
end

function AutomationController.StepAutomationAgents(ctx: Context, now: number): boolean
	if ctx.getAgents() == nil
		and not (
			AutomationController.IsFacilityUnlocked(ctx, FacilityId.Brute1)
			or AutomationController.IsFacilityUnlocked(ctx, FacilityId.Brute2)
			or AutomationController.IsFacilityUnlocked(ctx, FacilityId.AutoClerk)
		)
	then
		return false
	end
	local state = AutomationController.EnsureAgents(ctx)
	return AutomationAgents.Step(state, now)
end

function AutomationController.TakeReadyChuteItem(ctx: Context, now: number): Types.Item?
	for index = #ctx.chuteVisible, 1, -1 do
		if ctx.items[ctx.chuteVisible[index]] == nil then
			table.remove(ctx.chuteVisible, index)
		end
	end
	if #ctx.chuteVisible == 0 and ctx.getChuteOverflowCount() > 0 then
		ctx.replenishChuteVisible()
	end
	for index, id in ctx.chuteVisible do
		local item = ctx.items[id]
		if item and IsChuteItemReadyForAutoRune(item, now) then
			local removedPos = ctx.bodyPosition(item)
			table.remove(ctx.chuteVisible, index)
			ctx.removeFromChuteAndCollapse(id, removedPos, now)
			ctx.replenishChuteVisible()
			return item
		end
	end
	return nil
end

function AutomationController.StepAutomation(ctx: Context, now: number): boolean
	local changed = false
	AdvanceAutoIntakeSlides(ctx, now)
	AdvanceAutoRuneIntake(ctx, now)
	changed = AdvanceAutoOutputSlides(ctx, now) or changed
	if AutomationController.IsFacilityUnlocked(ctx, GameData.FacilityId.AutoRune) then
		changed = FillAutoIntakeQueue(ctx, now) or changed
		local autoRuneItemId = ctx.getAutoRuneItemId()
		if autoRuneItemId ~= nil and now >= ctx.getAutoRuneEnds() then
			AdvanceAutoRuneVisual(ctx, now)
			local doneId = autoRuneItemId
			local virtualQuality = ctx.getAutoRuneVirtualQuality()
			ctx.setAutoRuneItemId(nil)
			ctx.setAutoRuneVirtualQuality(nil)
			ctx.setAutoRuneIntake(nil)
			ctx.setAutoRuneEnds(0)
			ctx.setAutoRuneSegments(nil)
			ctx.setAutoRuneCursor(0)
			local doneItem = ctx.items[doneId]
			if doneItem and AutomationController.IsFacilityUnlocked(ctx, FacilityId.AutoSmelter)
				and ctx.getAutoSmelterItemId() == nil and ctx.getAutoPaintedCount() == 0
			then
				local bedPose = Scene.AutoRunePose()
				local model = doneItem.model
				model:PivotTo(bedPose)
				BeginAutoTransfer(ctx, doneItem, now)
			elseif doneItem then
				local bedPose = Scene.AutoRunePose()
				local model = doneItem.model
				model:PivotTo(bedPose)
				ctx.pushAutoPaintedItem(doneItem, now, true)
			elseif not doneItem and AutomationController.IsFacilityUnlocked(ctx, FacilityId.AutoSmelter)
				and ctx.getAutoSmelterItemId() == nil and ctx.getAutoPaintedCount() == 0
			then
				ctx.setAutoSmelterVirtualQuality(virtualQuality or 1)
				BeginAutoTransfer(ctx, nil, now)
			elseif #ctx.autoPaintedVisible < Config.Automation.Line.QueueVisibleLimit then
				local created = ctx.spawnAutoPaintedBody(virtualQuality)
				if created then
					table.insert(ctx.autoPaintedVisible, created.id)
				else
					ctx.pushAutoPaintedOverflow(virtualQuality or 1)
				end
			else
				ctx.pushAutoPaintedOverflow(virtualQuality or 1)
			end
			changed = true
		elseif autoRuneItemId ~= nil then
			AdvanceAutoRuneVisual(ctx, now)
		end
		if ctx.getAutoRuneItemId() == nil then
			local frontId = ctx.autoIntakeQueue[1]
			local frontSlide = if frontId then ctx.autoIntakeSlides[frontId] else nil
			local nextItem = if frontId and (not frontSlide or frontSlide.kind ~= "Entry") then ctx.items[frontId] else nil
			if nextItem and nextItem.model.Parent ~= nil then
				table.remove(ctx.autoIntakeQueue, 1)
				ctx.autoIntakeSlides[nextItem.id] = nil
				SyncAutoIntakeSlots(ctx, now)
				FillAutoIntakeQueue(ctx, now)
				local model = nextItem.model
				local origin = ModelPivot(model)
				local bedPose = Scene.AutoRunePose()
				ctx.setAutoRuneItemId(nextItem.id)
				ctx.setAutoRuneEnds(now + Config.Automation.Line.RuneSeconds)
				nextItem.location = "AutoRune"
				nextItem.stage = "Painting"
				nextItem.chuteEnteredAt = nil
				nextItem.chuteSettledSince = nil
				nextItem.version += 1
				nextItem.totemId = nextItem.totemId or RuneTotemConfig.GetDefaultId()
				-- 先以绘画床平躺姿态生成符文落印点位，再恢复起点做滑入过渡。
				Carry.Static(nextItem, bedPose, false)
				ctx.setAutoRuneSegments(AutoRunePattern.Build(model, nextItem.totemId))
				model:PivotTo(origin)
				ctx.setAutoRuneIntake({ startedAt = now, origin = origin, fromQueue = true })
				ctx.setAutoRuneCursor(0)
				AdvanceAutoRuneVisual(ctx, now)
				changed = true
			elseif #ctx.autoIntakeQueue == 0 and #ctx.chuteVisible == 0 and ctx.getChuteOverflowCount() > 0 then
				local quality = ctx.popChuteOverflow()
				ctx.setAutoRuneItemId(HttpService:GenerateGUID(false))
				ctx.setAutoRuneVirtualQuality(quality)
				ctx.setAutoRuneIntake(nil)
				ctx.setAutoRuneEnds(now + Config.Automation.Line.RuneSeconds)
				ctx.setAutoRuneSegments(nil)
				ctx.setAutoRuneCursor(0)
				changed = true
			end
		end
	end
	if AutomationController.IsFacilityUnlocked(ctx, GameData.FacilityId.AutoSmelter) then
		changed = AdvanceAutoTransfer(ctx, now) or changed
		local smelterId = ctx.getAutoSmelterItemId()
		if smelterId ~= nil and ctx.getAutoTransfer() == nil and now >= ctx.getAutoSmelterEnds() then
			ctx.setAutoSmelterItemId(nil)
			ctx.setAutoSmelterEnds(0)
			local doneItem = ctx.items[smelterId]
			local quality = if doneItem then (doneItem.quality or 1) else (ctx.getAutoSmelterVirtualQuality() or 1)
			ctx.setAutoSmelterVirtualQuality(nil)
			if doneItem then
				ctx.items[smelterId] = nil
				doneItem.model:Destroy()
			end
			ctx.autoShelfCounts[quality] = (ctx.autoShelfCounts[quality] or 0) + 1
			if ctx.onAutoPotionProduced then
				ctx.onAutoPotionProduced()
			end
			changed = true
		end
		if ctx.getAutoSmelterItemId() == nil and ctx.getAutoPaintedCount() > 0 then
			local nextItem = ctx.peekAutoPaintedItem()
			if nextItem then
				table.remove(ctx.autoPaintedVisible, 1)
				ctx.replenishAutoPaintedVisible(now)
				ctx.setAutoSmelterVirtualQuality(nil)
				BeginAutoTransfer(ctx, nextItem, now)
				changed = true
			elseif ctx.getAutoPaintedOverflowCount() > 0 then
				local quality = ctx.takeAutoPaintedOverflow()
				ctx.setAutoSmelterVirtualQuality(quality)
				BeginAutoTransfer(ctx, nil, now)
				changed = true
			end
		end
	end
	return changed
end

function AutomationController.TryUnlockFacility(ctx: Context, player: Player, facilityId: number): boolean
	if ctx.isClosing() or ctx.unlockedFacilities[facilityId] or ctx.unlockLocks[facilityId] then
		return false
	end
	local def = GameData.GetFacility(facilityId)
	if not def then
		return false
	end
	local record = if ctx.players then ctx.players[player] else nil
	if not record or record.closing or not ctx.data.IsActive(player) then
		return false
	end
	if not AutomationRules.ArePrerequisitesMet(facilityId, ctx.unlockedFacilities) then
		return false
	end
	if not AutomationController.IsNearPad(ctx, player, facilityId) then
		return false
	end
	ctx.unlockLocks[facilityId] = true
	if ctx.unlockedFacilities[facilityId] then
		ctx.unlockLocks[facilityId] = nil
		return false
	end
	local canSpend = ctx.data.CanSpendCoins
	local hasCoins = if canSpend then canSpend(player, def.cost) else Info.CanSpendCoins(player, def.cost)
	if not hasCoins then
		ctx.unlockLocks[facilityId] = nil
		return false
	end
	local paid = if ctx.data.TrySpendCoins
		then ctx.data.TrySpendCoins(player, def.cost)
		elseif ctx.data.SpendCoins then ctx.data.SpendCoins(player, def.cost)
		else Info.TrySpendCoins(player, def.cost)
	if not paid then
		ctx.unlockLocks[facilityId] = nil
		return false
	end
	ctx.unlockedFacilities[facilityId] = true
	AutomationController.ApplyFacilityWorldState(ctx, facilityId)
	ctx.unlockLocks[facilityId] = nil
	if ctx.onFacilityUnlocked then
		ctx.onFacilityUnlocked(player, facilityId, def.cost)
	end
	local okName, displayName = pcall(function(): string
		return player.DisplayName
	end)
	local actorName = if okName and typeof(displayName) == "string" and displayName ~= "" then displayName else player.Name
	Net.Broadcast({
		kind = "Message",
		textId = "FacilityUnlocked",
		textArgs = { actorName, def.name_t },
	})
	AutomationController.StepAutomation(ctx, workspace:GetServerTimeNow())
	ctx.changed()
	return true
end

function AutomationController.RemoveMutatingBodyFromAutomation(ctx: Context, id: string, now: number): ()
	if ctx.autoIntakeSlides[id] or table.find(ctx.autoIntakeQueue, id) then
		SyncAutoIntakeSlots(ctx, now)
	end
	if ctx.getAutoRuneItemId() == id then
		ctx.setAutoRuneItemId(nil)
		ctx.setAutoRuneVirtualQuality(nil)
		ctx.setAutoRuneEnds(0)
		ctx.setAutoRuneIntake(nil)
		ctx.setAutoRuneSegments(nil)
		ctx.setAutoRuneCursor(0)
		for index = #ctx.autoRuneVisualQueue, 1, -1 do
			if ctx.autoRuneVisualQueue[index].id == id then
				table.remove(ctx.autoRuneVisualQueue, index)
			end
		end
	end
	local outputIndex = table.find(ctx.autoPaintedVisible, id)
	if outputIndex then
		table.remove(ctx.autoPaintedVisible, outputIndex)
		ctx.autoOutputSlides[id] = nil
		ctx.replenishAutoPaintedVisible(now)
	end
	for index, slide in ctx.autoOverflowSlides do
		if slide.id == id then
			table.remove(ctx.autoOverflowSlides, index)
			ctx.popAutoPaintedOverflow()
			break
		end
	end
	if ctx.getAutoSmelterItemId() == id then
		ctx.setAutoSmelterItemId(nil)
		ctx.setAutoSmelterVirtualQuality(nil)
		ctx.setAutoSmelterEnds(0)
		ctx.setAutoTransfer(nil)
		Scene.SetAutoTransferLight(false)
	end
end

function AutomationController.ClearBruteCarryAttributes(model: Model): ()
	AutomationAgents.ClearBruteCarryAttributes(model)
end

function AutomationController.SyncBruteUpgrades(ctx: Context, variant: number, weaponLevel: number, carryLevel: number): ()
	local state = ctx.getAgents()
	if state then
		AutomationAgents.SyncBruteUpgrades(state, variant, weaponLevel, carryLevel)
	end
end

function AutomationController.DestroyAgents(ctx: Context): ()
	local state = ctx.getAgents()
	if state then
		AutomationAgents.Destroy(state)
		ctx.setAgents(nil)
	end
end

function AutomationController.CloseAutomation(ctx: Context): ()
	CancelFastChuteDoorTween()
	Scene.SetAutoTransferLight(false)
	table.clear(ctx.autoIntakeSlides)
	table.clear(ctx.autoIntakeQueue)
	ctx.setAutoRuneIntake(nil)
end

function AutomationController.ResetAutomation(ctx: Context): ()
	AutomationController.DestroyAgents(ctx)
	table.clear(ctx.autoIntakeQueue)
	table.clear(ctx.autoIntakeSlides)
	table.clear(ctx.autoRuneVisualQueue)
	ctx.setAutoRuneItemId(nil)
	ctx.setAutoRuneVirtualQuality(nil)
	ctx.setAutoRuneEnds(0)
	ctx.setAutoRuneIntake(nil)
	ctx.setAutoRuneSegments(nil)
	ctx.setAutoRuneCursor(0)
	ctx.setAutoSmelterItemId(nil)
	ctx.setAutoSmelterVirtualQuality(nil)
	ctx.setAutoTransfer(nil)
	ctx.setAutoSmelterEnds(0)
	Scene.SetAutoTransferLight(false)
	table.clear(ctx.unlockedFacilities)
	table.clear(ctx.unlockLocks)
	for model, restores in ctx.hiddenFacilities do
		for _, restore in restores do
			restore()
		end
		model:SetAttribute("Unlocked", nil)
	end
	table.clear(ctx.hiddenFacilities)
	for _, restores in ctx.dimmedFacilityLights do
		for _, restore in restores do
			restore()
		end
	end
	table.clear(ctx.dimmedFacilityLights)
	for _, restore in ctx.padRestores do
		restore()
	end
	for _, restore in ctx.coverRestores do
		restore()
	end
	AutomationController.InitFacilityWorldState(ctx)
end

return AutomationController
