-- 服务端魔药与经济控制器：管理魔药货架、背包/保留区救援与清理、提交售卖及个人/打手升级
--!strict
local HttpService = game:GetService("HttpService")
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local NumberExtension = require(ReplicatedStorage.Core.Scripts.Shared.NumberExtension)
local Shared = ReplicatedStorage.Scripts.Shared
local Config = require(Shared.GameConfig)
local GameData = require(Shared.GameData)
local GameTexts = require(Shared.GameTexts)
local Types = require(Shared.GameTypes)
local Net = require(Shared.ProcessingNet)
local Physics = require(Shared.PhysicsConfig)
local VisualRules = require(Shared.VisualRules)
local PersonalRules = require(Shared.PersonalUpgradeRules)
local BruteRules = require(Shared.BruteUpgradeRules)
local ModelTemplates = require(Shared.ModelTemplates)

export type PlayerEconomyData = {
	IsActive: (Player) -> boolean,
	CanAddCoins: (Player, number) -> boolean,
	AddCoins: (Player, number) -> boolean,
	TrySpendCoins: ((Player, number) -> boolean)?,
}

export type Context = {
	data: PlayerEconomyData,
	items: { [string]: Types.Item },
	shelfCounts: { [number]: number },
	autoShelfCounts: { [number]: number },
	altarOverflowQueue: { { id: string, quality: number, convertEnds: number } },
	bruteUpgrades: BruteRules.BruteUpgradeState,
	stationVersions: { [string]: number },
	getPaintPlayer: () -> Player?,
	getAutoShelfCount: () -> number,
	incrementShelfTakeSerial: () -> (),
	incrementAutoShelfTakeSerial: () -> (),
	nextToolbarOrder: () -> number,
	getPlayerSellBonusLevel: (player: Player) -> number,
	root: (player: Player) -> BasePart?,
	getPlayerCarryPaintedOverflowCount: (player: Player) -> number,
	popPlayerCarryPaintedOverflow: (player: Player) -> number,
	pushPlayerCarryPaintedOverflowFront: (player: Player, quality: number) -> (),
	spawnCarriedPaintedBody: (pose: CFrame, quality: number?) -> Types.Item?,
	enqueueAltarVirtualConversion: (quality: number, convertEnds: number) -> (),
	carried: (player: Player) -> { Types.Item },
	carryCount: (player: Player) -> number,
	restack: (player: Player) -> (),
	tell: (player: Player, textId: GameTexts.TextId, args: { string }?) -> (),
	changed: () -> (),
	launchToAltar: (item: Types.Item, started: number?) -> (),
	shelfCount: () -> number,
	grantStack: (player: Player, quality: number, count: number) -> Tool?,
	ownedPotion: (player: Player, quality: number) -> Types.Item?,
	ownedPotions: (player: Player) -> ({ Types.Item }, number),
	payPotionSale: (baseValue: number, warnIfBlocked: boolean, sellType: ("Manual" | "Auto")?) -> boolean,
	canPayPotionSale: (baseValue: number) -> boolean,
	isCustomerReady: () -> boolean,
	beginCustomerTrade: (submitterUserId: number?, fromPosition: Vector3, count: number, baseValue: number, warnIfBlocked: boolean, qualities: { number }?, qualityCounts: { [number]: number }?) -> boolean,
	giveWeapon: (player: Player, level: number, autoEquip: boolean?) -> (),
	syncPersonal: (player: Player) -> (),
	isFacilityUnlocked: (facilityId: number) -> boolean,
	syncBruteUpgrades: (variant: number, weaponLevel: number, carryToolLevel: number) -> (),
	onCoinsPaid: ((player: Player, sellType: "Manual" | "Auto", amount: number) -> ())?,
	onManualPotionSold: ((player: Player, qualityCounts: { [number]: number }) -> ())?,
	onPersonalUpgraded: ((player: Player, category: string, level: number, cost: number) -> ())?,
	onBruteUpgraded: ((player: Player, category: string, level: number, cost: number) -> ())?,
}

local PotionEconomyController = {}
PotionEconomyController.PotionReserveName = "PotionReserve"
local FacilityId = GameData.FacilityId
local TrailRigPreviewSeconds = 2 -- 成功解锁跟随车后的亮相时长（秒）

local function BindTrailRigVisibility(rig: Model, character: Model, player: Player, bodyCount: number, preview: boolean): ()
	local partTransparency: { [BasePart]: number } = {}
	local decalTransparency: { [Decal]: number } = {}
	for _, descendant in rig:GetDescendants() do
		if descendant:IsA("BasePart") then
			partTransparency[descendant] = descendant.Transparency
		elseif descendant:IsA("Decal") then
			decalTransparency[descendant] = descendant.Transparency
		end
	end

	local visible = true
	local previewTask: thread? = nil
	local function SetVisible(nextVisible: boolean): ()
		if nextVisible == visible then return end
		visible = nextVisible
		for part, transparency in partTransparency do
			part.Transparency = if visible then transparency else 1
		end
		for decal, transparency in decalTransparency do
			decal.Transparency = if visible then transparency else 1
		end
	end

	local function OnCarryBodyCountChanged(): ()
		if rig.Parent ~= character or player.Character ~= character then return end
		local count = (player:GetAttribute("CarryBodyCount") :: number?) or 0
		SetVisible(previewTask ~= nil or count > 0)
	end

	SetVisible(preview or bodyCount > 0)
	if preview then
		previewTask = task.delay(TrailRigPreviewSeconds, function(): ()
			previewTask = nil
			OnCarryBodyCountChanged()
		end)
	end
	local connection = player:GetAttributeChangedSignal("CarryBodyCount"):Connect(OnCarryBodyCountChanged)
	rig.Destroying:Connect(function(): ()
		connection:Disconnect()
		if previewTask then
			task.cancel(previewTask)
			previewTask = nil
		end
	end)
end

local function SyncCarryRig(character: Model, templateName: string, player: Player, carryLevel: number, bodyCount: number, preview: boolean): ()
	local function BindRigOwner(rig: Model, owner: Player?): ()
		if not owner or not rig:IsDescendantOf(workspace) then
			return
		end
		for _, part in rig:GetDescendants() do
			if part:IsA("BasePart") and not part.Anchored then
				pcall(function(): ()
					part:SetNetworkOwner(owner)
				end)
			end
		end
	end
	local mounted = character:FindFirstChild("CarryBackRig")
	if mounted and mounted:IsA("Model") and mounted:GetAttribute("TemplateName") == templateName then
		mounted:SetAttribute("CarryToolLevel", carryLevel)
		if mounted:GetAttribute("CarryMode") == "Trail" then
			BindRigOwner(mounted, player)
		end
		return
	end
	if mounted then mounted:Destroy() end
	local hrp = character:FindFirstChild("HumanoidRootPart")
	if hrp and hrp:IsA("BasePart") then
		local oldFollow = hrp:FindFirstChild("CartFollowTarget")
		if oldFollow then oldFollow:Destroy() end
	end
	if templateName == "" then return end

	local template = ModelTemplates.FindCarryRig(templateName)
	if not template or not template.PrimaryPart then return end

	local mode = template:GetAttribute("CarryMode")
	if mode == "Trail" then
		if not hrp or not hrp:IsA("BasePart") then return end
		local humanoid = character:FindFirstChildOfClass("Humanoid")
		local hipHeight = if humanoid then humanoid.HipHeight else 2.0
		local groundDrop = hipHeight + hrp.Size.Y * 0.5
		local trailDist = (template:GetAttribute("TrailDistance") :: number?) or 4.5
		local groundOffset = (template:GetAttribute("GroundOffset") :: number?) or 0

		local rig = template:Clone()
		local root = rig.PrimaryPart :: BasePart
		rig.Name = "CarryBackRig"
		rig:SetAttribute("TemplateName", templateName)
		rig:SetAttribute("CarryMode", "Trail")
		rig:SetAttribute("CarryToolLevel", carryLevel)
		rig:PivotTo(hrp.CFrame * CFrame.new(0, -groundDrop + groundOffset, trailDist))
		for _, part in rig:GetDescendants() do
			if part:IsA("BasePart") then
				part.Anchored = false
				part.CanCollide = false
				part.CanTouch = false
				part.CanQuery = false
				part.Massless = part ~= root
			end
		end

		local followTarget = Instance.new("Attachment")
		followTarget.Name = "CartFollowTarget"
		followTarget.Position = Vector3.new(0, -groundDrop + groundOffset, trailDist)
		followTarget.Parent = hrp

		local cartAnchor = Instance.new("Attachment")
		cartAnchor.Name = "CartRootAnchor"
		cartAnchor.Parent = root

		local alignPos = Instance.new("AlignPosition")
		alignPos.Name = "CartAlignPosition"
		alignPos.Attachment0 = cartAnchor
		alignPos.Attachment1 = followTarget
		alignPos.ApplyAtCenterOfMass = true
		alignPos.ReactionForceEnabled = false
		alignPos.RigidityEnabled = false
		alignPos.MaxForce = 50000
		alignPos.MaxVelocity = 120
		alignPos.Responsiveness = 22
		alignPos.Parent = root

		local alignOri = Instance.new("AlignOrientation")
		alignOri.Name = "CartAlignOrientation"
		alignOri.Attachment0 = cartAnchor
		alignOri.Attachment1 = followTarget
		alignOri.ReactionTorqueEnabled = false
		alignOri.RigidityEnabled = false
		alignOri.MaxTorque = 50000
		alignOri.MaxAngularVelocity = 24
		alignOri.Responsiveness = 18
		alignOri.Parent = root

		BindTrailRigVisibility(rig, character, player, bodyCount, preview)
		rig.Parent = character
		BindRigOwner(rig, player)
		return
	end

	local torso = character:FindFirstChild("UpperTorso")
	if not torso or not torso:IsA("BasePart") then return end
	local offset = template:GetAttribute("MountOffset")
	if typeof(offset) ~= "CFrame" then return end

	local rig = template:Clone()
	local root = rig.PrimaryPart :: BasePart
	rig.Name = "CarryBackRig"
	rig:SetAttribute("TemplateName", templateName)
	rig:SetAttribute("CarryMode", "Back")
	rig:SetAttribute("CarryToolLevel", carryLevel)
	rig:PivotTo(torso.CFrame * offset)
	for _, part in rig:GetDescendants() do
		if part:IsA("BasePart") then
			part.Anchored = false
			part.CanCollide = false
			part.CanTouch = false
			part.CanQuery = false
			part.Massless = true
		end
	end
	local weld = Instance.new("WeldConstraint")
	weld.Name, weld.Part0, weld.Part1 = "TorsoMount", torso, root
	weld.Parent = root
	rig.Parent = character
end

function PotionEconomyController.AltarSummary(ctx: Context): (string?, number, string, number)
	local now = workspace:GetServerTimeNow()
	local soonestId: string? = nil
	local soonest = math.huge
	local waitingId: string? = nil
	local count = 0
	local parts: { string } = {}
	for _, item in ctx.items do
		if item.kind == "Body" and item.location == "Altar" and item.convertEnds then
			count += 1
			table.insert(parts, item.id .. "@" .. tostring(item.convertEnds))
			if item.convertEnds > now and item.convertEnds < soonest then
				soonestId = item.id
				soonest = item.convertEnds
			elseif now >= item.convertEnds then
				waitingId = waitingId or item.id
			end
		end
	end
	for _, entry in ctx.altarOverflowQueue do
		count += 1
		table.insert(parts, entry.id .. "@" .. tostring(entry.convertEnds))
		if entry.convertEnds > now and entry.convertEnds < soonest then
			soonestId = entry.id
			soonest = entry.convertEnds
		elseif now >= entry.convertEnds then
			waitingId = waitingId or entry.id
		end
	end
	table.sort(parts)
	return soonestId or waitingId, (if soonestId then soonest else 0), table.concat(parts, ","), count
end

function PotionEconomyController.ShelfCount(ctx: Context): number
	local count = 0
	for _, amount in ctx.shelfCounts do
		count += amount
	end
	return count
end

function PotionEconomyController.QualityCount(ctx: Context, quality: number): number
	return ctx.shelfCounts[quality] or 0
end

function PotionEconomyController.ShelfKey(ctx: Context): string
	local qualities: { number } = {}
	for quality, amount in ctx.shelfCounts do
		if amount > 0 then
			table.insert(qualities, quality)
		end
	end
	table.sort(qualities)
	local parts: { string } = {}
	for _, quality in qualities do
		local count = ctx.shelfCounts[quality] or 0
		table.insert(parts, tostring(quality) .. ":" .. tostring(count))
	end
	return table.concat(parts, ";")
end

function PotionEconomyController.SpawnAltarPotion(ctx: Context, item: Types.Item): ()
	local quality = item.quality or GameData.DefaultWhiteBodyId
	item.model:Destroy()
	ctx.items[item.id] = nil
	ctx.shelfCounts[quality] = (ctx.shelfCounts[quality] or 0) + 1
end

function PotionEconomyController.Altar(ctx: Context, player: Player): boolean
	local started = workspace:GetServerTimeNow()
	local maxVisual = Physics.AltarToss.MaxVisualThrows
	local flightToLandSeconds = Physics.AltarToss.FlightSeconds + Physics.AltarToss.LandSeconds
	local count = 0
	local visualCount = 0
	for _, item in ctx.carried(player) do
		if item.stage == "Painted" then
			ctx.launchToAltar(item, started + count * Physics.AltarToss.BatchStaggerSeconds)
			count += 1
			visualCount += 1
		end
	end
	local root = ctx.root(player)
	while ctx.getPlayerCarryPaintedOverflowCount(player) > 0 do
		local quality = ctx.popPlayerCarryPaintedOverflow(player)
		local launchAt = started + count * Physics.AltarToss.BatchStaggerSeconds
		if visualCount < maxVisual and root ~= nil then
			local spawned = ctx.spawnCarriedPaintedBody(root.CFrame, quality)
			if spawned then
				ctx.launchToAltar(spawned, launchAt)
				visualCount += 1
			else
				ctx.enqueueAltarVirtualConversion(quality, launchAt + flightToLandSeconds + Config.Processing.Altar.ConversionSeconds)
			end
		else
			ctx.enqueueAltarVirtualConversion(quality, launchAt + flightToLandSeconds + Config.Processing.Altar.ConversionSeconds)
		end
		count += 1
	end
	if count == 0 then
		ctx.tell(player, "AltarNeedsCompleted")
		return false
	end
	ctx.restack(player)
	return true
end

function PotionEconomyController.OwnedPotion(ctx: Context, player: Player, quality: number): Types.Item?
	local valid: Types.Item? = nil
	local stale: { string } = {}
	for id, item in ctx.items do
		if item.kind == "Potion" and item.owner == player and item.quality == quality and item.location == "Toolbar" then
			if item.model.Parent == nil then
				table.insert(stale, id)
			elseif not valid then
				valid = item
			end
		end
	end
	for _, id in stale do
		ctx.items[id] = nil
	end
	return valid
end

function PotionEconomyController.GrantStack(ctx: Context, player: Player, quality: number, count: number): Tool?
	local backpack = player:FindFirstChildOfClass("Backpack")
	local character = player.Character
	local existing = ctx.ownedPotion(player, quality)
	if existing and existing.model:IsA("Tool") then
		if backpack and existing.model.Parent ~= backpack and existing.model.Parent ~= character then
			local ok = pcall(function(): ()
				existing.model.Parent = backpack
			end)
			if not ok or (existing.model.Parent ~= backpack and existing.model.Parent ~= character) then
				return nil
			end
		end
		local nextCount = (existing.stack or 1) + count
		existing.stack = nextCount
		existing.model:SetAttribute("StackCount", nextCount)
		existing.version += 1
		return existing.model
	end
	local template = ModelTemplates.FindItem("Potion")
	if not template then
		return nil
	end
	local tool = template:Clone()
	VisualRules.ApplyPotionColor(tool, quality)
	local id = HttpService:GenerateGUID(false)
	for _, descendant in tool:GetDescendants() do
		if descendant:IsA("BasePart") then
			descendant.Anchored = false
			descendant.CanCollide = false
			descendant.CanTouch = false
			descendant.Massless = true
		end
	end
	local order = ctx.nextToolbarOrder()
	tool:SetAttribute("ItemId", id)
	tool:SetAttribute("ToolbarOrder", order)
	tool:SetAttribute("OwnerUserId", player.UserId)
	tool:SetAttribute("StackCount", count)
	tool:SetAttribute("Quality", quality)
	if backpack then
		local ok = pcall(function(): ()
			tool.Parent = backpack
		end)
		if not ok or tool.Parent ~= backpack then
			tool:Destroy()
			return nil
		end
	end
	local potion: Types.Item = {
		id = id,
		kind = "Potion",
		stage = "Ready",
		location = "Toolbar",
		version = 1,
		model = tool,
		holder = nil,
		owner = player,
		quality = quality,
		stack = count,
		hits = 0,
		covered = {},
		strokes = {},
		strokePoints = 0,
		area = 0,
		totalArea = 0,
		progress = 0,
		paintSeconds = 0,
		streetSlot = false,
		nextWalk = 0,
		carryWeld = nil,
		walkTrack = nil,
	}
	ctx.items[id] = potion
	return tool
end

function PotionEconomyController.EquippedPotion(ctx: Context, player: Player): Types.Item?
	local character = player.Character
	if not character then
		return nil
	end
	for _, child in character:GetChildren() do
		if child:IsA("Tool") and child.Name == "Potion" then
			local id = child:GetAttribute("ItemId")
			local item = if typeof(id) == "string" then ctx.items[id] else nil
			if item and item.kind == "Potion" and item.owner == player and item.model == child then
				return item
			end
		end
	end
	return nil
end

function PotionEconomyController.RescuePotions(player: Player, character: Model): ()
	local reserve = player:FindFirstChild(PotionEconomyController.PotionReserveName)
	if not reserve then
		local folder = Instance.new("Folder")
		folder.Name = PotionEconomyController.PotionReserveName
		folder.Parent = player
		reserve = folder
	end
	local function MovePotions(container: Instance?): ()
		if not container then
			return
		end
		for _, child in container:GetChildren() do
			if child:IsA("Tool") and child.Name == "Potion" then
				child.Parent = reserve
			end
		end
	end
	MovePotions(character)
	MovePotions(player:FindFirstChildOfClass("Backpack"))
end

function PotionEconomyController.ReleasePotions(ctx: Context, player: Player): ()
	local owned: { Types.Item } = {}
	for _, item in ctx.items do
		if item.kind == "Potion" and item.owner == player then
			table.insert(owned, item)
		end
	end
	for _, item in owned do
		ctx.items[item.id] = nil
		item.stage = "Consumed"
		item.model:Destroy()
	end
	local reserve = player:FindFirstChild(PotionEconomyController.PotionReserveName)
	if reserve then
		reserve:Destroy()
	end
end

function PotionEconomyController.Shelf(ctx: Context, player: Player): boolean
	if ctx.shelfCount() == 0 then
		ctx.tell(player, "PotionsNotReady")
		return false
	end
	local character = player.Character
	local humanoid = character and character:FindFirstChildOfClass("Humanoid")
	local backpack = player:FindFirstChildOfClass("Backpack")
	if ctx.getPaintPlayer() == player or not character or not humanoid or humanoid.Health <= 0 or not backpack then
		return false
	end
	local qualities: { number } = {}
	for quality, count in ctx.shelfCounts do
		if count > 0 then
			table.insert(qualities, quality)
		end
	end
	table.sort(qualities)
	local equip: Tool? = nil
	local granted: { number } = {}
	for _, quality in qualities do
		local count = ctx.shelfCounts[quality] or 0
		local tool = if count > 0 then ctx.grantStack(player, quality, count) else nil
		if tool then
			if tool.Parent ~= backpack and tool.Parent ~= character then
				pcall(function(): ()
					tool.Parent = backpack
				end)
			end
			if tool.Parent == backpack or tool.Parent == character then
				table.insert(granted, quality)
				equip = tool
			end
		end
	end
	if #granted == 0 then
		return false
	end
	for _, quality in granted do
		ctx.shelfCounts[quality] = nil
	end
	ctx.incrementShelfTakeSerial()
	if equip then
		humanoid:EquipTool(equip)
	end
	return true
end

function PotionEconomyController.AutoShelf(ctx: Context, player: Player): boolean
	if ctx.getAutoShelfCount() <= 0 then
		ctx.tell(player, "NoAutoPotion")
		return false
	end
	local character = player.Character
	local humanoid = character and character:FindFirstChildOfClass("Humanoid")
	local backpack = player:FindFirstChildOfClass("Backpack")
	if ctx.getPaintPlayer() == player or not character or not humanoid or humanoid.Health <= 0 or not backpack then
		return false
	end
	local qualities: { number } = {}
	for quality, count in ctx.autoShelfCounts do
		if count > 0 then
			table.insert(qualities, quality)
		end
	end
	table.sort(qualities)
	local equip: Tool? = nil
	local granted: { number } = {}
	for _, quality in qualities do
		local count = ctx.autoShelfCounts[quality] or 0
		local tool = if count > 0 then ctx.grantStack(player, quality, count) else nil
		if tool then
			if tool.Parent ~= backpack and tool.Parent ~= character then
				pcall(function(): ()
					tool.Parent = backpack
				end)
			end
			if tool.Parent == backpack or tool.Parent == character then
				table.insert(granted, quality)
				equip = tool
			end
		end
	end
	if #granted == 0 then
		return false
	end
	for _, quality in granted do
		ctx.autoShelfCounts[quality] = nil
	end
	ctx.incrementAutoShelfTakeSerial()
	if equip then
		humanoid:EquipTool(equip)
	end
	return true
end

function PotionEconomyController.OwnedPotions(ctx: Context, player: Player): ({ Types.Item }, number)
	local list: { Types.Item } = {}
	local seen: { [string]: boolean } = {}
	local totalCount = 0
	local function Scan(container: Instance?): ()
		if not container then
			return
		end
		for _, child in container:GetChildren() do
			if child:IsA("Tool") and child.Name == "Potion" then
				local id = child:GetAttribute("ItemId")
				local item = if typeof(id) == "string" then ctx.items[id] else nil
				if item and not seen[item.id] and item.kind == "Potion" and item.owner == player and item.model == child then
					seen[item.id] = true
					table.insert(list, item)
					totalCount += math.max(1, item.stack or 1)
				end
			end
		end
	end
	Scan(player.Character)
	Scan(player:FindFirstChildOfClass("Backpack"))
	return list, totalCount
end

function PotionEconomyController.CanPayPotionSale(ctx: Context, baseValue: number): boolean
	for _, other in Players:GetPlayers() do
		if ctx.data.IsActive(other) then
			local hasGoldPouch = other:GetAttribute("Perm_PERM02") == true
			local amount = PersonalRules.ComputePlayerPayout(baseValue, ctx.getPlayerSellBonusLevel(other), hasGoldPouch)
			if ctx.data.CanAddCoins(other, amount) then
				return true
			end
		end
	end
	return false
end

function PotionEconomyController.PayPotionSale(ctx: Context, baseValue: number, warnIfBlocked: boolean, sellType: ("Manual" | "Auto")?): boolean
	local paid = false
	local resolvedSellType: "Manual" | "Auto" = sellType or "Manual"
	local blocked: { Player } = {}
	local burstTargets: { Player } = {}
	for _, other in Players:GetPlayers() do
		if ctx.data.IsActive(other) then
			local hasGoldPouch = other:GetAttribute("Perm_PERM02") == true
			local amount = PersonalRules.ComputePlayerPayout(baseValue, ctx.getPlayerSellBonusLevel(other), hasGoldPouch)
			if ctx.data.CanAddCoins(other, amount) and ctx.data.AddCoins(other, amount) then
				if ctx.onCoinsPaid then
					ctx.onCoinsPaid(other, resolvedSellType, amount)
				end
				ctx.tell(other, "CoinsAwarded", { NumberExtension.FormatBigNumberAA(amount) })
				paid = true
				if hasGoldPouch then
					table.insert(burstTargets, other)
				end
			else
				table.insert(blocked, other)
			end
		end
	end
	if #burstTargets > 0 then
		for _, burstPlayer in burstTargets do
			Net.FireNotify(burstPlayer, { kind = "GoldPouchSaleBurst", actor = burstPlayer.UserId })
		end
	end
	if paid or warnIfBlocked then
		for _, other in blocked do
			ctx.tell(other, "CoinLimit")
		end
	end
	return paid
end

function PotionEconomyController.Submit(ctx: Context, player: Player): boolean
	if not ctx.data.IsActive(player) then
		return false
	end
	if not ctx.isCustomerReady() then
		ctx.tell(player, "CustomerNotReady")
		return false
	end
	local potions, totalCount = ctx.ownedPotions(player)
	if totalCount == 0 then
		ctx.tell(player, "BringPotionSigil")
		return false
	end
	local baseValue = 0
	local qualities: { number } = {}
	local qualityCounts: { [number]: number } = {}
	local visualLimit = math.max(1, Config.Customer.CrystalVisualMax or 8)
	for _, potion in potions do
		local quality = potion.quality or GameData.DefaultWhiteBodyId
		local stackCount = math.max(1, potion.stack or 1)
		baseValue += stackCount * GameData.GetPotionSellPrice(quality)
		qualityCounts[quality] = (qualityCounts[quality] or 0) + stackCount
		for _ = 1, stackCount do
			if #qualities >= visualLimit then
				break
			end
			table.insert(qualities, quality)
		end
	end
	if not ctx.canPayPotionSale(baseValue) then
		ctx.tell(player, "CoinLimit")
		return false
	end
	local character = player.Character
	local hrp = if character then character:FindFirstChild("HumanoidRootPart") else nil
	local fromPos = if hrp and hrp:IsA("BasePart") then hrp.Position else Vector3.zero
	if not ctx.beginCustomerTrade(player.UserId, fromPos, totalCount, baseValue, false, qualities, qualityCounts) then
		ctx.tell(player, "CustomerNotReady")
		return false
	end
	for _, potion in potions do
		ctx.items[potion.id] = nil
		potion.stage = "Consumed"
		potion.model:Destroy()
	end
	if ctx.onManualPotionSold then
		ctx.onManualPotionSold(player, qualityCounts)
	end
	ctx.stationVersions.Sigil += 1
	return true
end

function PotionEconomyController.SyncPersonal(ctx: Context, player: Player, levels: PersonalRules.Levels, previewCarryUpgrade: boolean?): ()
	local character = player.Character
	local tier = PersonalRules.GetCarryTier(levels.carryTool)
	if character then
		SyncCarryRig(character, tier.model, player, levels.carryTool, ctx.carryCount(player), previewCarryUpgrade == true)
		for category, level in levels do
			character:SetAttribute("Upgrade_" .. category, level)
		end
	end
	ctx.restack(player)
	player:SetAttribute("Upgrade_runeRange", levels.runeRange or 1)
	player:SetAttribute("CarryCapacity", tier.capacity)
	player:SetAttribute("CarryBodyCount", ctx.carryCount(player))
	Net.FireNotify(player, { kind = "PersonalUpgrades", personalLevels = table.clone(levels) })
end

function PotionEconomyController.TryPersonalUpgrade(ctx: Context, player: Player, levels: PersonalRules.Levels, request: Types.Request): ()
	local category, level = request.category, request.expectedNextLevel
	local cost = PersonalRules.GetPurchaseCost(levels, category, level)
	local spend = ctx.data.TrySpendCoins
	if category == "weapon" and level and cost then
		local template = ModelTemplates.FindWeapon(PersonalRules.GetWeaponTier(level).model)
		if not template then
			ctx.syncPersonal(player)
			return
		end
	end
	if category and level and cost and spend then
		if spend(player, cost) then
			levels[category] = level
			if ctx.onPersonalUpgraded then
				ctx.onPersonalUpgraded(player, category, level, cost)
			end
			if category == "weapon" then ctx.giveWeapon(player, level, true) end
			if category == "carryTool" then
				PotionEconomyController.SyncPersonal(ctx, player, levels, true)
				return
			end
		else
			Net.FireNotify(player, { kind = "Message", textId = "ShopNotEnoughCash" })
		end
	end
	ctx.syncPersonal(player)
end

function PotionEconomyController.TryBruteUpgrade(ctx: Context, player: Player, request: Types.Request): ()
	local variant = request.bruteVariant
	if typeof(variant) ~= "number" or (variant ~= 1 and variant ~= 2) then
		return
	end
	local facilityId = if variant == 1 then FacilityId.Brute1 else FacilityId.Brute2
	if not ctx.isFacilityUnlocked(facilityId) then
		Net.FireNotify(player, { kind = "Message", textId = "BruteShopUnlockFirst" })
		Net.FireNotify(player, { kind = "BruteUpgrades", bruteUpgrades = BruteRules.CloneState(ctx.bruteUpgrades) })
		return
	end
	local levels = ctx.bruteUpgrades[variant]
	local category, level = request.category, request.expectedNextLevel
	local cost = BruteRules.GetPurchaseCost(levels, category, level)
	local spend = ctx.data.TrySpendCoins
	if category == "weapon" and level and cost then
		local template = ModelTemplates.FindWeapon(BruteRules.GetWeaponTier(level).model)
		if not template then
			Net.FireNotify(player, { kind = "BruteUpgrades", bruteUpgrades = BruteRules.CloneState(ctx.bruteUpgrades) })
			return
		end
	end
	if category and level and cost and spend and spend(player, cost) then
		levels[category] = level
		if ctx.onBruteUpgraded then
			ctx.onBruteUpgraded(player, category, level, cost)
		end
		ctx.syncBruteUpgrades(variant, levels.weapon or 1, levels.carryTool or 1)
		Net.Broadcast({ kind = "BruteUpgrades", bruteUpgrades = BruteRules.CloneState(ctx.bruteUpgrades) })
		ctx.changed()
	else
		if category and level and cost then
			Net.FireNotify(player, { kind = "Message", textId = "ShopNotEnoughCash" })
		end
		Net.FireNotify(player, { kind = "BruteUpgrades", bruteUpgrades = BruteRules.CloneState(ctx.bruteUpgrades) })
	end
end

return PotionEconomyController
