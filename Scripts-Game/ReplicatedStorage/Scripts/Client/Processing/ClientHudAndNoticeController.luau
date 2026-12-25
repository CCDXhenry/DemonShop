-- 客户端 HUD、背包药水与通知控制器：管理搬运/药水查询、快照同步与音效触发、10Hz 目标与提示刷新及祭坛动画步进
--!strict
local Players = game:GetService("Players")
local Debris = game:GetService("Debris")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local TweenService = game:GetService("TweenService")
local UserInputService = game:GetService("UserInputService")
local NumberExtension = require(ReplicatedStorage.Core.Scripts.Shared.NumberExtension)
local Shared = ReplicatedStorage:WaitForChild("Scripts"):WaitForChild("Shared")
local Config = require(Shared:WaitForChild("GameConfig"))
local ProfileRules = require(Shared:WaitForChild("PlayerProfileRules"))
local GameData = require(Shared:WaitForChild("GameData"))
local ModelTemplates = require(Shared.ModelTemplates)
local Types = require(Shared:WaitForChild("GameTypes"))
local GameTexts = require(Shared.GameTexts)
local Hints = require(Shared:WaitForChild("Hints"))
local WorldInteractionRules = require(Shared.WorldInteractionRules)
local PersonalRules = require(Shared.PersonalUpgradeRules)
local TotemConfig = require(Shared.RuneTotemConfig)
local Physics = require(Shared.PhysicsConfig)
local Net = require(Shared:WaitForChild("ProcessingNet"))
local Sound = require(Shared:WaitForChild("GameSoundTool"))
local HitRules = require(Shared.HitFeedbackRules)
local UIManager = require(script.Parent.Parent.UIManager)
local GameScreenGuiManager = require(script.Parent.Parent.UIManager.GameScreenGuiManager)
local PaintView = require(script.Parent.Parent:WaitForChild("PaintView"))
local Presentation = require(script.Parent.Parent.BodyPresentation)
local CarryStackHudView = require(script.Parent.Parent.CarryStackHudView)
local WhiteBodies = require(script.Parent.Parent.WhiteBodyPresentationManager)
local CharacterPresentation = require(script.Parent.Parent.CharacterPresentation)
local HitPresentation = require(script.Parent.Parent.HitPresentation)
local PaintCamera = require(script.Parent.Parent.PaintCamera)
local PaintBrush = require(script.Parent.Parent.PaintBrushContact)
local PaintBrush3DView = require(script.Parent.Parent.PaintBrush3DView)
local VisualUpload = require(script.Parent.Parent.VisualUpload)
local AltarFurnace = require(script.Parent.Parent.AltarFurnaceView)
local AltarProgressView = require(script.Parent.Parent.AltarProgressView)
local PotionShelf = require(script.Parent.Parent.PotionShelfView)
local AutomationLineView = require(script.Parent.Parent.AutomationLineView)

export type Callbacks = {
	text: (name: string, description: GameTexts.Description?) -> (),
	notice: (notice: Types.Notice) -> (),
	carried: () -> { Types.ItemView },
	held: () -> Types.ItemView?,
	shoulderOccupied: () -> boolean,
	potions: () -> Hints.Potions,
	onHit: (notice: Types.Notice) -> (),
	playAltarOutput: (output: Types.AltarOutput, slots: Types.PotionShelfStock) -> number,
	updateAutomationViews: (snapshot: Types.Snapshot?) -> (),
	enterView: (id: string, session: string, frames: Types.BodyPose?, batch: { string }?, totemId: string?, readyAt: number?) -> (),
	exitView: (altarIntakeEnds: number?) -> (),
	requestPaintEnd: () -> (),
	syncMachineWorking: (snapshot: Types.Snapshot?, serverNow: number) -> (),
	snapshotBatch: (items: { [string]: Types.ItemView }) -> { string },
	syncLocalProgressFromServer: (progress: number, allowFinish: boolean) -> (),
	triggerCompletionRitual: (id: string, batch: { string }?, isOperator: boolean, totemId: string?) -> (),
	followAltarBatch: (id: string, altarLandEnds: number, altarBatchEnds: number?) -> (),
}

export type HudFrameState = {
	carried: { Types.ItemView },
	held: Types.ItemView?,
	weaponEquipped: boolean,
	canAttack: boolean,
	canThrow: boolean,
	windowOpen: boolean,
}

local function ResolveBrushConfigByUserId(userId: number?): Config.PermanentBrushSkinConfig
	local skinId: unknown = nil
	if typeof(userId) == "number" then
		local targetPlayer = Players:GetPlayerByUserId(userId)
		if targetPlayer then
			skinId = targetPlayer:GetAttribute("Perm_BrushSkin")
		end
	end
	return ProfileRules.GetBrushSkinConfig(skinId)
end

export type HudState = {
	ui: GameScreenGuiManager.Manager,
	view: PaintView.View,
	presentation: Presentation.Presentation,
	characterView: CharacterPresentation.Presentation,
	paintCamera: PaintCamera.Controller,
	visualUpload: VisualUpload.Upload,
	visualClosing: boolean,
	hitView: HitPresentation.Presentation,
	hitState: HitRules.State,
	waitingHits: { Types.Notice },
	attackTarget: string?,
	bodies: WhiteBodies.Manager,
	altarFx: AltarFurnace.View,
	altarProgress: AltarProgressView.View?,
	altarLoopSound: Sound?,
	lastAltarExtractSound: number?,
	lastAltarSnapSound: number?,
	onAltarBurstShake: ((position: Vector3, quality: number) -> ())?,
	potionShelf: PotionShelf.View,
	autoPotionShelf: PotionShelf.View?,
	automationView: AutomationLineView.View?,
	lastHeldId: string?,
	lastHeldKind: string?,
	lastPoolCount: number?,
	lastChuteCount: number?,
	lastPotionCount: number?,
	snapshot: Types.Snapshot?,
	items: { [string]: Types.ItemView },
	paintId: string?,
	paintBatch: { string }?,
	session: string?,
	drawing: boolean,
	brushFrame: PaintBrush.Frame?,
	pendingCoverage: Types.Request?,
	paintSamples: { Types.Sample },
	paintTotemId: string?,
	paintAssist: Types.PaintAssist?,
	paintAssistChangedAt: number?,
	orientation: CFrame,
	sentOrientation: CFrame,
	target: string?,
	nearTable: boolean,
	lastSync: number,
	synced: boolean,
	messageEnds: number,
	completeFlash: { id: string, started: number, batch: { string }?, duration: number, intensity: number }?,
	remoteBrush3D: PaintBrush3DView.Controller?,
}

local ClientHudAndNoticeController = {}
local player = Players.LocalPlayer

local DEFAULT_CARRY_COLOR = Color3.fromRGB(255, 255, 255)
local FULL_CARRY_COLOR = Color3.fromRGB(255, 214, 77)
local DEFAULT_CARRY_PUNCH_SCALE = 1.14
local DEFAULT_CARRY_PUNCH_UP_SECONDS = 0.08
local DEFAULT_CARRY_PUNCH_DOWN_SECONDS = 0.16

local lastCarryFrame: GuiObject? = nil
local lastCarryCount: number? = nil
local lastCarryCapacity: number? = nil
local lastCarryIcon: string? = nil
local carryPunchTween: Tween? = nil
local carryPunchToken = 0

local function StopCarryPunch(uiScale: UIScale?): ()
	carryPunchToken += 1
	local activeTween = carryPunchTween
	if activeTween then
		carryPunchTween = nil
		activeTween:Cancel()
	end
	if uiScale then
		uiScale.Scale = 1
	end
end

local function PlayCarryPunch(frame: GuiObject): ()
	local uiScale = frame:FindFirstChildOfClass("UIScale")
	if not uiScale then
		return
	end
	StopCarryPunch(uiScale)
	local token = carryPunchToken
	local rawScale = frame:GetAttribute("PunchScale")
	local punchScale = if typeof(rawScale) == "number" and rawScale > 0 then rawScale else DEFAULT_CARRY_PUNCH_SCALE
	local rawUp = frame:GetAttribute("PunchUpSeconds")
	local upSeconds = if typeof(rawUp) == "number" and rawUp > 0 then rawUp else DEFAULT_CARRY_PUNCH_UP_SECONDS
	local rawDown = frame:GetAttribute("PunchDownSeconds")
	local downSeconds = if typeof(rawDown) == "number" and rawDown > 0 then rawDown else DEFAULT_CARRY_PUNCH_DOWN_SECONDS

	local upTween = TweenService:Create(
		uiScale,
		TweenInfo.new(upSeconds, Enum.EasingStyle.Quad, Enum.EasingDirection.Out),
		{ Scale = punchScale }
	)
	carryPunchTween = upTween
	upTween.Completed:Connect(function(playbackState: Enum.PlaybackState): ()
		if carryPunchToken ~= token or playbackState ~= Enum.PlaybackState.Completed or not uiScale.Parent then
			return
		end
		local downTween = TweenService:Create(
			uiScale,
			TweenInfo.new(downSeconds, Enum.EasingStyle.Back, Enum.EasingDirection.Out),
			{ Scale = 1 }
		)
		carryPunchTween = downTween
		downTween.Completed:Connect(function(downState: Enum.PlaybackState): ()
			if carryPunchToken == token and downState == Enum.PlaybackState.Completed then
				carryPunchTween = nil
			end
		end)
		downTween:Play()
	end)
	upTween:Play()
end

local function ResolveCarryColor(frame: GuiObject, attrName: string, fallback: Color3): Color3
	local attr = frame:GetAttribute(attrName)
	if typeof(attr) == "Color3" then
		return attr
	end
	return fallback
end

local function RefreshCarryHud(state: HudState, carriedCount: number): ()
	local root = state.ui.root
	local carryNode = if root then root:FindFirstChild("CarryFrame") else nil
	if not carryNode or not carryNode:IsA("GuiObject") then
		if lastCarryFrame ~= nil then
			StopCarryPunch(nil)
			lastCarryFrame = nil
			lastCarryCount = nil
			lastCarryCapacity = nil
			lastCarryIcon = nil
		end
		return
	end
	local carryFrame: GuiObject = carryNode
	if lastCarryFrame ~= carryFrame then
		StopCarryPunch(carryFrame:FindFirstChildOfClass("UIScale"))
		lastCarryFrame = carryFrame
		lastCarryCount = nil
		lastCarryCapacity = nil
		lastCarryIcon = nil
	end

	local isCutscene = player:GetAttribute("OpeningActive") == true or player:GetAttribute("CutsceneActive") == true
	carryFrame.Visible = (state.paintId == nil) and not state.ui:IsHorrorSuppressed() and not isCutscene

	local character = player.Character
	local rawLevel = if character then character:GetAttribute("Upgrade_carryTool") else nil
	local carryLevel = if typeof(rawLevel) == "number" and rawLevel >= 1 then math.floor(rawLevel) else 1
	local tier = PersonalRules.GetCarryTier(carryLevel)
	local attrCapacity = player:GetAttribute("CarryCapacity")
	local capacity = if typeof(attrCapacity) == "number" and attrCapacity >= 1
		then math.floor(attrCapacity)
		else tier.capacity

	local iconNode = carryFrame:FindFirstChild("CarryIcon")
	if iconNode and iconNode:IsA("ImageLabel") and tier.icon ~= "" and tier.icon ~= lastCarryIcon then
		iconNode.Image = tier.icon
		lastCarryIcon = tier.icon
	end

	local countNode = carryFrame:FindFirstChild("CarryCountText")
	local shadowNode = carryFrame:FindFirstChild("ShadowText")
	if countNode and countNode:IsA("TextLabel") then
		if carriedCount ~= lastCarryCount or capacity ~= lastCarryCapacity then
			local formatted = string.format("%d/%d", carriedCount, capacity)
			countNode.Text = formatted
			UIManager.FitTextWithShadow(countNode, shadowNode)
			local isFull = carriedCount >= capacity
			countNode.TextColor3 = if isFull
				then ResolveCarryColor(carryFrame, "FullColor", FULL_CARRY_COLOR)
				else ResolveCarryColor(carryFrame, "DefaultColor", DEFAULT_CARRY_COLOR)
			if lastCarryCount ~= nil then
				PlayCarryPunch(carryFrame)
			end
			lastCarryCount = carriedCount
			lastCarryCapacity = capacity
		end
	end
end

local function StackCount(tool: Instance): number
	local count = tool:GetAttribute("StackCount")
	if typeof(count) == "number" and count > 0 then
		return count
	end
	return 1
end

function ClientHudAndNoticeController.Carried(state: HudState): { Types.ItemView }
	local list: { Types.ItemView } = {}
	for _, item in state.items do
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

function ClientHudAndNoticeController.Held(state: HudState, callbacks: Callbacks): Types.ItemView?
	local carried = callbacks.carried()
	if carried[1] then
		return carried[1]
	end
	for _, item in state.items do
		if item.holder == player.UserId then
			return item
		end
	end
	return nil
end

function ClientHudAndNoticeController.ShoulderOccupied(state: HudState): boolean
	for _, item in state.items do
		if item.holder == player.UserId and item.kind ~= "Body" then
			return true
		end
	end
	return false
end

function ClientHudAndNoticeController.Potions(_state: HudState): Hints.Potions
	local stored = 0
	local baseValue = 0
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
				local count = StackCount(child)
				local rawQuality = child:GetAttribute("Quality")
				local quality = if typeof(rawQuality) == "number" then rawQuality else GameData.DefaultWhiteBodyId
				stored += count
				baseValue += count * GameData.GetPotionSellPrice(quality)
				if isEquipped or (character ~= nil and child.Parent == character) then
					equipped = true
				end
			end
		end
	end
	Scan(backpack, false)
	Scan(character, true)
	local sellLevel = if character then character:GetAttribute("Upgrade_sellBonus") :: number? else nil
	local reward = PersonalRules.ComputePlayerPayout(baseValue, sellLevel or 1)
	return { stored = stored, equipped = equipped, reward = reward }
end

function ClientHudAndNoticeController.HandleNotice(
	state: HudState,
	callbacks: Callbacks,
	positions: { [string]: Vector3 },
	notice: Types.Notice
): ()
	if (notice.kind == "State" or notice.kind == "Delta") and notice.snapshot then
		local snapshot = notice.snapshot
		if state.snapshot and snapshot.revision < state.snapshot.revision then
			return
		end
		if notice.kind == "Delta" and (not state.snapshot or snapshot.revision > state.snapshot.revision + 1) then
			state.synced = false
			Net.FireRequest({ action = "Sync" })
			return
		end
		if notice.kind == "Delta" then
			local merged = table.clone(state.items)
			for _, id in ipairs(notice.removed or {}) do merged[id] = nil end
			for _, item in snapshot.items do merged[item.id] = item end
			snapshot.items = {}
			for _, item in merged do table.insert(snapshot.items, item) end
		end
		state.snapshot = snapshot
		local animate = notice.kind == "Delta" and state.synced
		if animate and notice.altarOutput then
			local freshCount = callbacks.playAltarOutput(notice.altarOutput, snapshot.shelfItems)
			if freshCount > 0 then
				state.potionShelf:HoldArrival(notice.altarOutput.shelfKey, freshCount)
			end
		end
		state.potionShelf:Apply(snapshot.shelfItems, animate, os.clock())
		callbacks.updateAutomationViews(snapshot)
		if snapshot.bodyPose and (state.paintId == nil or state.paintId == snapshot.tableId) then
			state.presentation.targetBodyPose = snapshot.bodyPose
		end
		local nextItems: { [string]: Types.ItemView } = {}
		for _, item in snapshot.items do
			nextItems[item.id] = item
		end
		local addedFollowers = {}
		for id, prior in state.items do
			local current = nextItems[id]
			if prior.paintSlot and current and current.location == "Pool" then
				state.view:Remove(id)
			end
		end
		for id, current in nextItems do
			local prior = state.items[id]
			local toss = current.altarToss
			if animate and toss and (not prior or not prior.altarToss or prior.altarToss.landEnds ~= toss.landEnds) then
				state.altarFx:ScheduleIntake(id, toss.landEnds)
			end
			if current.paintSlot and (not prior or not prior.paintSlot) then
				table.insert(addedFollowers, id)
			end
		end
		state.bodies:UpdateState(nextItems, snapshot.bodyPose)
		do
			local viewAny = state.view :: any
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
				state.presentation.targetOrientation = snapshot.paintOrientation or CFrame.identity
			else
				state.presentation:SetFlipped(false, false)
			end
		elseif not Config.Paint.Flip.RotationEnabled and state.paintId ~= nil and state.paintId == snapshot.tableId then
			state.presentation:SetFlipped(false, false)
		end
		for _, item in nextItems do
			if item.kind ~= "Body" and item.model then state.view:Bind(item.id, item.model) end
		end
		for id in state.items do
			if not nextItems[id] then
				state.view:Remove(id)
				state.hitView:Remove(id)
				state.hitState.versions[id] = nil
			end
		end
		for id, item in nextItems do
			if item.location ~= "Street" or item.hits >= Config.Npc.Street.StunHits then state.hitView:Remove(id) end
		end
		local previousItems = state.items
		state.items = nextItems
		local paintId = state.paintId
		if paintId and paintId == snapshot.tableId and state.session == snapshot.session then
			state.paintBatch = callbacks.snapshotBatch(nextItems)
			local previousCenter, center = previousItems[paintId], nextItems[paintId]
			if previousCenter and previousCenter.paintSlot and center then
				callbacks.syncLocalProgressFromServer(center.progress, false)
			end
		end
		if state.automationView then
			state.automationView:OnSnapshot(snapshot, previousItems, nextItems, animate, os.clock())
		end
		if state.autoPotionShelf then
			state.autoPotionShelf:Apply(snapshot.autoShelfItems or {}, animate, os.clock())
		end
		local currentHeld = callbacks.held()
		local currentHeldId = currentHeld and currentHeld.id
		local currentHeldKind = currentHeld and currentHeld.kind
		local lastId = state.lastHeldId
		local lastKind = state.lastHeldKind
		local lastPool = state.lastPoolCount or snapshot.pool
		local lastChute = state.lastChuteCount or (snapshot.chuteQueue or 0)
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
			state.lastHeldId = currentHeldId
			state.lastHeldKind = currentHeldKind
		end
		state.lastPoolCount = snapshot.pool
		state.lastChuteCount = currentChute
		for id, item in nextItems do
			local previous = previousItems[id]
			if animate and previous and previous.location == "Thrown" and item.location ~= "Thrown" and item.kind == "Body" then
				if item.location == "Pool" then
					Sound.Play("PoolDeposit", positions.Pool)
				elseif item.location == "Chute" then
					Sound.Play("PoolDeposit", positions.Chute or positions.Pool)
				elseif item.location == "Ground" then
					local started = if previous.toss then previous.toss.started else nil
					if not state.bodies:HasManualImpactPlayed(id, started) then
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
		local waiting = state.waitingHits
		state.waitingHits = {}
		for _, hit in waiting do callbacks.onHit(hit) end
		table.clear(state.characterView.carriers)
		for _, item in nextItems do
			if item.holder and item.kind == "Body" then state.characterView.carriers[item.holder] = true end
		end
		if state.paintId and (snapshot.painter ~= player.UserId or snapshot.session ~= state.session) then
			local body = nextItems[state.paintId]
			callbacks.exitView(if body and body.altarToss then body.altarToss.landEnds else nil)
		end
		if snapshot.painter == nil or snapshot.painter == player.UserId then
			if state.remoteBrush3D then
				state.remoteBrush3D:Hide()
			end
		end
	elseif notice.kind == "PaintBrush" then
		if notice.actor == player.UserId then
			return
		end
		if state.remoteBrush3D then
			if notice.brushVisible then
				local brushCfg = ResolveBrushConfigByUserId(notice.actor)
				state.remoteBrush3D:SetTemplateName(brushCfg.effectModelName)
				state.remoteBrush3D:SetScaleMultiplier(0.72 * brushCfg.paintRadiusScale)
				local item = if notice.id then state.items[notice.id] else nil
				local totemId = notice.totemId or (if item then item.totemId else nil)
				state.remoteBrush3D:SetStyle(TotemConfig.Get(totemId).brush)
			end
			state.remoteBrush3D:SetRemoteState(
				notice.brushTip,
				notice.brushNormal,
				notice.brushPressed == true,
				notice.brushVisible == true,
				notice.brushGlow == true
			)
		end
	elseif notice.kind == "SyncComplete" then
		state.synced = true
	elseif notice.kind == "PaintPose" and notice.id then
		-- 本地笔迹逐帧保留，确认不擦除；操作者的角度始终由本地输入驱动。
		local snapshot = state.snapshot
		local isOperator = notice.id == state.paintId and notice.session == state.session
		local isCurrentTable = snapshot and notice.id == snapshot.tableId and notice.session == snapshot.session
		if not isOperator and not isCurrentTable then return end
		local item = state.items[notice.id]
		if notice.totemId then
			local viewAny = state.view :: any
			if viewAny.SetTotem then
				viewAny:SetTotem(notice.id, notice.totemId)
			end
		end
		if isOperator and state.pendingCoverage and notice.sequence == state.pendingCoverage.sequence then state.pendingCoverage = nil end
		if isOperator and notice.paintAssist then
			if not state.paintAssist or notice.paintAssist.coveredCount > state.paintAssist.coveredCount then
				state.paintAssistChangedAt = os.clock()
			end
			state.paintAssist = notice.paintAssist
		end
		if item then
			local before = item.progress
			item.progress = notice.progress or before
			if not isOperator and before < 1 and item.progress >= 1 then
				callbacks.triggerCompletionRitual(notice.id, callbacks.snapshotBatch(state.items), false, notice.totemId or item.totemId)
			end
			if isOperator then
				callbacks.syncLocalProgressFromServer(item.progress, false)
			end
		end
		if not isOperator then
			if Config.Paint.Flip.RotationEnabled then
				state.presentation.targetOrientation = notice.orientation or CFrame.identity
			else
				state.presentation:SetFlipped(false, false)
			end
			if Config.Paint.Flip.PhysicsEnabled and notice.bodyPose then
				state.presentation.targetBodyPose = notice.bodyPose
			end
		end
	elseif notice.kind == "VisualDelta" and notice.id and notice.segments then
		local item = state.items[notice.id]
		if not item then return end
		state.view:Apply(notice.id, notice.segments)
		for _, id in ipairs(notice.paintBatch or {}) do
			state.view:Apply(id, notice.segments)
		end
		if notice.session == state.session and notice.sequence then state.visualUpload:Ack(notice.sequence) end
		local snapshot = state.snapshot
		local isOperator = notice.id == state.paintId and notice.session == state.session
		local isCurrentTable = snapshot and notice.id == snapshot.tableId and notice.session == snapshot.session
		if not isOperator and isCurrentTable and Config.Paint.Flip.PhysicsEnabled and notice.bodyPose then
			state.presentation.targetBodyPose = notice.bodyPose
		end
	elseif notice.kind == "VisualSnapshot" and notice.id and notice.segments then
		local item = state.items[notice.id]
		if not item then return end
		state.view:Apply(notice.id, notice.segments)
	elseif notice.kind == "VisualRejected" and notice.session == state.session then
		state.visualUpload.blocked = true
		state.drawing = false
		state.brushFrame = nil
		state.visualClosing = true
		if notice.id then state.view:Remove(notice.id) end
		Net.FireRequest({ action = "EndPaint", session = state.session, sequence = notice.sequence or state.visualUpload.acked })
		state.synced = false
		state.lastSync = 0
		warn("VisualRejected:", notice.textId or "PaintSyncFailed", notice.text or "")
	elseif notice.kind == "FinishPaint" and notice.session == state.session then
		if state.paintId then
			callbacks.triggerCompletionRitual(state.paintId, state.paintBatch, true, state.paintTotemId)
		end
		state.pendingCoverage = nil
		table.clear(state.paintSamples)
		state.sentOrientation = state.orientation
		if not state.visualClosing then state.visualUpload.continuePaint = true end
		callbacks.requestPaintEnd()
	elseif notice.kind == "BeginPaint" and notice.id and notice.session then
		callbacks.enterView(notice.id, notice.session, notice.bodyPose, notice.paintBatch, notice.totemId, notice.readyAt)
		state.paintAssist = notice.paintAssist
		state.paintAssistChangedAt = os.clock()
	elseif (notice.kind == "EndPaint" or notice.kind == "PaintDepart") and notice.session == state.session then
		local id = notice.id or state.paintId
		if id and (notice.altarToss or notice.started) then
			local item = state.items[id]
			if item then
				item.location = "Altar"
				item.stage = "Converting"
				item.altarToss = notice.altarToss or item.altarToss
				if state.synced and notice.altarToss then state.altarFx:ScheduleIntake(id, notice.altarToss.landEnds) end
				item.altarTossStarted = notice.started or (if notice.altarToss then notice.altarToss.started else item.altarTossStarted)
				if state.bodies and state.bodies.Bind then
					state.bodies:Bind(item)
				end
			end
		end
		if notice.kind == "PaintDepart" then
			if id and notice.altarToss then callbacks.followAltarBatch(id, notice.altarToss.landEnds, notice.altarBatchEnds) end
		else
			callbacks.exitView(if notice.altarToss then notice.altarToss.landEnds else nil)
		end
	elseif notice.kind == "Message" and (notice.textId or notice.text) then
		if notice.textId == "ShopNotEnoughCash" or (notice.textId == "BruteShopUnlockFirst" and UIManager.HasShowingWindow()) then
			UIManager.ShowFloatingToast({
				textId = notice.textId :: GameTexts.TextId,
				args = notice.textArgs,
			})
			return
		end
		callbacks.notice(notice)
		state.messageEnds = os.clock() + 3
		if notice.textId == "CoinsAwarded" then
			Sound.Play("CoinReward")
		elseif notice.textId == "FacilityUnlocked" then
			Sound.Play("PaintComplete")
		elseif notice.textId == "CarryLimitUpgrade" or notice.textId == "HandsFull" then
			CarryStackHudView.NotifyOverload()
		end
	elseif notice.kind == "MagnetPullVfx" and notice.actor and notice.position then
		local targetPlayer = Players:GetPlayerByUserId(notice.actor)
		local char = if targetPlayer then targetPlayer.Character else nil
		local root = if char then char:FindFirstChild("HumanoidRootPart") else nil
		if root and root:IsA("BasePart") then
			local tpl = ModelTemplates.FindEffectInstance("MagnetPullBeamVfx")
			if tpl then
				local clone = tpl:Clone()
				local originPart = clone:FindFirstChild("OriginPart", true)
				local targetPart = clone:FindFirstChild("TargetPart", true)
				if originPart and originPart:IsA("BasePart") then
					originPart.Anchored = true
					originPart.CanCollide = false
					originPart.CFrame = CFrame.new(notice.position)
				end
				if targetPart and targetPart:IsA("BasePart") then
					targetPart.Anchored = true
					targetPart.CanCollide = false
					targetPart.CFrame = CFrame.new(root.Position)
				end
				local startAtt = clone:FindFirstChild("StartAttachment", true)
				if startAtt and startAtt:IsA("Attachment") then
					startAtt.WorldPosition = notice.position
				end
				local endAtt = clone:FindFirstChild("EndAttachment", true)
				if endAtt and endAtt:IsA("Attachment") then
					endAtt.WorldPosition = root.Position
				end
				clone.Parent = workspace
				Debris:AddItem(clone, 0.35)
			end
		end
	elseif notice.kind == "GoldPouchSaleBurst" and notice.actor then
		local targetPlayer = Players:GetPlayerByUserId(notice.actor)
		local char = if targetPlayer then targetPlayer.Character else nil
		local root = if char then char:FindFirstChild("HumanoidRootPart") else nil
		if root and root:IsA("BasePart") then
			local tpl = ModelTemplates.FindEffectInstance("GoldPouchBurstVfx")
			if tpl then
				local clone = tpl:Clone()
				if clone:IsA("BasePart") then
					clone.CFrame = root.CFrame
				elseif clone:IsA("Model") then
					clone:PivotTo(root.CFrame)
				end
				clone.Parent = workspace
				for _, desc in clone:GetDescendants() do
					if desc:IsA("ParticleEmitter") then
						local rawCount = desc:GetAttribute("EmitCount")
						desc:Emit(if typeof(rawCount) == "number" then rawCount else 18)
					end
				end
				Debris:AddItem(clone, 1.4)
			end
		end
	end
end

function ClientHudAndNoticeController.RefreshCombatAndActionHud(state: HudState, callbacks: Callbacks): HudFrameState
	local snapshot = state.snapshot
	callbacks.text("CoinsText", { textId = "Coins", args = { NumberExtension.FormatBigNumberAA(player:GetAttribute("Coins") or 0) } })
	callbacks.syncMachineWorking(snapshot, workspace:GetServerTimeNow())
	local carried = callbacks.carried()
	local held = callbacks.held()
	local character = player.Character
	local humanoid = character and character:FindFirstChildOfClass("Humanoid")
	local alive = humanoid ~= nil and humanoid.Health > 0
	local weaponTool = PersonalRules.FindWeapon(character)
	local weaponEquipped = weaponTool ~= nil
	local equippedTool = if character then character:FindFirstChildOfClass("Tool") else nil
	local carryingBody = #carried > 0
	local canAttack = alive and weaponEquipped and not callbacks.shoulderOccupied()
	local canThrow = alive and carryingBody and equippedTool == nil
	local windowOpen = UIManager.HasShowingWindow()
	local focused = if state.attackTarget then state.items[state.attackTarget] else nil
	local head = focused and state.bodies:GetVisualPart(focused.id, "Head")
	local targetGui = UIManager.GetTargetGuiManager()
	targetGui:RefreshHits(workspace:GetServerTimeNow(), function(id: string): BasePart?
		local item = state.items[id]
		if item and item.location == "Street" and item.hits < Config.Npc.Street.StunHits then
			return state.bodies:GetVisualPart(id, "Head")
		end
		return nil
	end)
	targetGui:Refresh({
		id = focused and focused.id,
		adornee = if head and head:IsA("BasePart") then head else nil,
		visible = not state.paintId and canAttack and focused ~= nil and focused.location == "Street" and focused.hits < Config.Npc.Street.StunHits,
		hits = if focused then focused.hits else 0,
		hp = focused and focused.hp,
		maxHp = focused and focused.maxHp,
		touch = UserInputService.TouchEnabled,
	})
	state.ui:Refresh({ painting = state.paintId ~= nil and not state.visualClosing, hasTarget = false, windowOpen = windowOpen, canAttack = canAttack, canAutoShoot = canAttack, canThrow = canThrow })
	local rawCarryCount = player:GetAttribute("CarryBodyCount")
	local actualCarryCount = if typeof(rawCarryCount) == "number" and rawCarryCount >= 0
		then math.floor(rawCarryCount)
		else #carried
	RefreshCarryHud(state, actualCarryCount)
	return {
		carried = carried,
		held = held,
		weaponEquipped = weaponEquipped,
		canAttack = canAttack,
		canThrow = canThrow,
		windowOpen = windowOpen,
	}
end

function ClientHudAndNoticeController.RefreshProximityHints(
	state: HudState,
	callbacks: Callbacks,
	positions: { [string]: Vector3 },
	frame: HudFrameState,
	stationRanges: { [string]: number }?
): ()
	local character = player.Character
	local hrp = character and character:FindFirstChild("HumanoidRootPart")
	state.target = nil
	state.nearTable = false
	if not hrp or not hrp:IsA("BasePart") then
		return
	end
	local held = frame.held
	local holdingOther = held ~= nil and held.kind ~= "Body"
	-- 最近目标仅用于 HUD 原因提示；实际请求由对应原生提示绑定目标。
	local defaultRange = Config.Player.Interaction.Range
	local best = math.huge
	for name, position in positions do
		local distance = (hrp.Position - position).Magnitude
		local stationRange = if stationRanges and stationRanges[name] then stationRanges[name] else defaultRange
		if name == "Table" and distance <= stationRange then
			state.nearTable = true
		end
		if distance <= stationRange and distance < best then
			best = distance
			state.target = name
		end
	end
	if not holdingOther then
		for _, item in state.items do
			local model = item.model
			local rootPart = model and model.PrimaryPart
			if rootPart and not item.holder and WorldInteractionRules.IsPickupLocation(item) then
				local distance = (hrp.Position - rootPart.Position).Magnitude
				if distance <= defaultRange and distance < best then
					best = distance
					state.target = item.id
				end
			end
		end
	end
	local target = state.target
	local potions = callbacks.potions()
	local previousPotions = state.lastPotionCount
	if previousPotions ~= nil and potions.stored > previousPotions then
		Sound.Play("PotionPickup", positions.Shelf)
	end
	state.lastPotionCount = potions.stored
	state.ui:Refresh({ painting = false, hasTarget = target ~= nil, windowOpen = frame.windowOpen, canAttack = frame.canAttack, canThrow = frame.canThrow })
end

function ClientHudAndNoticeController.PlayAltarOutput(state: HudState, output: Types.AltarOutput, slots: Types.PotionShelfStock): number
	local freshCount = state.altarFx:PlayOutput(output, slots, workspace:GetServerTimeNow())
	if freshCount > 0 then
		Sound.Play("AltarComplete", state.altarFx.mouth.WorldPosition)
	end
	return freshCount
end

function ClientHudAndNoticeController.UpdateAltar(state: HudState, now: number, inBasementOrStair: boolean?): ()
	local earliest: number? = nil
	local localCount = 0
	for id, item in state.items do
		if item.kind ~= "Body" or item.location ~= "Altar" then continue end
		local toss = item.altarToss
		local ends = item.convertEnds
		if toss and now >= toss.landEnds then ends = toss.landEnds + Config.Processing.Altar.ConversionSeconds end
		if ends then
			if ends > now then
				localCount += 1
			end
			if not earliest or ends < earliest then earliest = ends end
		end

		if item.flyEnds then state.bodies:Fly(id, now) end
		local flash = state.completeFlash
		local inFlash = flash ~= nil and (flash.id == id or table.find(flash.batch or {}, id) ~= nil)
		local brightness, transparency = state.bodies:GetAltarRuneState(id)
		if brightness ~= nil and transparency ~= nil then
			if not inFlash then
				state.view:SetSacrifice(id, brightness, transparency)
			end
		elseif toss then
			local t = math.clamp(1 - (toss.landEnds - now) / Physics.AltarToss.LandSeconds, 0, 1)
			if t > 0 then
				state.view:SetSacrifice(id, 0, t * t * (3 - 2 * t))
			end
		elseif item.flyEnds and not inFlash then
			state.view:ClearSacrifice(id)
		end
	end

	local snapshot = state.snapshot
	local progressEarliest = earliest
	local totalCount = localCount
	if snapshot then
		if snapshot.altarEnds > now and (not progressEarliest or snapshot.altarEnds < progressEarliest) then
			progressEarliest = snapshot.altarEnds
		end
		if snapshot.altarCount and snapshot.altarCount > totalCount then
			totalCount = snapshot.altarCount
		end
	end
	if state.altarProgress then
		state.altarProgress:UpdateManual(
			progressEarliest,
			totalCount,
			now,
			state.paintId ~= nil or state.ui:IsHorrorSuppressed() or (inBasementOrStair == false)
		)
	end

	local fx = state.altarFx
	local slots = if snapshot then snapshot.shelfItems else {}
	local resolveBodyPos = function(id: string): Vector3?
		return state.bodies:GetAltarBodyVisualPosition(id)
	end
	local onCue = function(kind: AltarFurnace.CueKind, position: Vector3, quality: number): ()
		if kind == "Extract" then
			local lastAt = state.lastAltarExtractSound or -math.huge
			if now - lastAt >= 0.28 then
				state.lastAltarExtractSound = now
				Sound.Play("OpeningSoulExtract", position, 0.55)
			end
		elseif kind == "ThreadBreak" then
			local lastAt = state.lastAltarSnapSound or -math.huge
			if now - lastAt >= 0.22 then
				state.lastAltarSnapSound = now
				Sound.Play("OpeningSoulThreadBreak", position, 0.60)
			end
		elseif kind == "Burst" then
			if state.onAltarBurstShake then
				state.onAltarBurstShake(position, quality)
			end
		end
	end
	if fx:Step(state.items, earliest, slots, now, resolveBodyPos, onCue) then
		Sound.Play("AltarPlace", fx.mouth.WorldPosition)
	end
	if earliest and not state.altarLoopSound then
		state.altarLoopSound = Sound.Play("AltarLoop", fx.mouth.WorldPosition, nil, true)
	elseif not earliest and state.altarLoopSound then
		state.altarLoopSound.PlaybackSpeed = 1
		Sound.Stop(state.altarLoopSound)
		state.altarLoopSound = nil
	end
	if earliest and state.altarLoopSound then
		local extractLead = math.max(Physics.AltarToss.ExtractLeadSeconds or 2.2, 0.001)
		local remaining = math.max(earliest - now, 0)
		local climax = math.clamp((extractLead - remaining) / extractLead, 0, 1)
		state.altarLoopSound.PlaybackSpeed = 1 + climax * 0.38
	end
end

return ClientHudAndNoticeController
