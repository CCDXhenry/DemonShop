-- 商店卡片 54px AI 星标图标进度条、刷新防打断与常驻复用升星组合动效
--!strict
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local TweenService = game:GetService("TweenService")
local Config = require(ReplicatedStorage:WaitForChild("Scripts"):WaitForChild("Shared"):WaitForChild("GameConfig"))

local ShopStarBar = {}

local STAR_LIT_IMAGE = Config.Assets.Icons.StarLit
local STAR_EMPTY_IMAGE = Config.Assets.Icons.StarEmpty
local STAR_SPARK_IMAGE = Config.Assets.Icons.StarSpark
local RING_COLOR = Color3.fromRGB(255, 224, 96)

local ICON_TARGET_Y = 82
local ICON_MAX_HEIGHT = 110
local BAR_Y = 194
local BAR_WIDTH = 420
local BAR_HEIGHT = 54
local STAT_MIN_Y = 248
local STAR_SIZE = 54
local STAR_PADDING = 10

local ROOT_Z_OFFSET = 3
local SLOT_Z_OFFSET = 1
local RING_Z_OFFSET = 2
local ICON_Z_OFFSET = 3
local FLASH_Z_OFFSET = 4
local SPARK_Z_OFFSET = 5

local POP_START_SCALE = 0.25
local POP_PEAK_SCALE = 1.85
local POP_DIP_SCALE = 0.92
local POP_START_ROT = -22
local POP_PEAK_ROT = 10
local POP_DIP_ROT = -4
local FLASH_SECONDS = 0.16
local SPARK_COUNT = 6
local SPARK_SIZE = 24
local SPARK_RADIUS = 58
local RING_START_SIZE = 24
local RING_END_SIZE = 112

type SlotNodes = {
	slot: Frame,
	icon: ImageLabel,
	uiScale: UIScale,
	flashOverlay: ImageLabel,
	ring: Frame,
	ringStroke: UIStroke,
	sparks: { ImageLabel },
}

type SlotAnimState = {
	token: number,
	tweens: { Tween },
}

local slotAnimStates: { [Frame]: SlotAnimState } = setmetatable({}, { __mode = "k" }) :: any

local function GetAnimState(slot: Frame): SlotAnimState
	local state = slotAnimStates[slot]
	if not state then
		state = {
			token = 0,
			tweens = {},
		}
		slotAnimStates[slot] = state
	end
	return state
end

local function HideBurstFx(nodes: SlotNodes): ()
	nodes.ring.Visible = false
	nodes.ring.Size = UDim2.fromOffset(RING_START_SIZE, RING_START_SIZE)
	nodes.ringStroke.Transparency = 0
	for _, spark in nodes.sparks do
		spark.Visible = false
		spark.Position = UDim2.fromScale(0.5, 0.5)
		spark.Rotation = 0
		spark.ImageTransparency = 0
	end
	nodes.flashOverlay.Visible = false
	nodes.flashOverlay.ImageTransparency = 1
end

local function StopStarPop(nodes: SlotNodes, lit: boolean): ()
	local state = GetAnimState(nodes.slot)
	state.token += 1
	for _, tween in state.tweens do
		tween:Cancel()
	end
	table.clear(state.tweens)
	HideBurstFx(nodes)
	nodes.uiScale.Scale = 1
	nodes.icon.Rotation = 0
	nodes.icon.Image = if lit then STAR_LIT_IMAGE else STAR_EMPTY_IMAGE
	nodes.icon.ImageColor3 = Color3.new(1, 1, 1)
	nodes.icon.ImageTransparency = 0
end

local function PlayBurstFx(nodes: SlotNodes, state: SlotAnimState, token: number): ()
	-- 复用常驻外扩金色光环
	nodes.ring.Size = UDim2.fromOffset(RING_START_SIZE, RING_START_SIZE)
	nodes.ringStroke.Transparency = 0
	nodes.ring.Visible = true

	local ringSizeTween = TweenService:Create(
		nodes.ring,
		TweenInfo.new(0.36, Enum.EasingStyle.Quad, Enum.EasingDirection.Out),
		{ Size = UDim2.fromOffset(RING_END_SIZE, RING_END_SIZE) }
	)
	local ringFadeTween = TweenService:Create(
		nodes.ringStroke,
		TweenInfo.new(0.36, Enum.EasingStyle.Quad, Enum.EasingDirection.Out),
		{ Transparency = 1 }
	)
	table.insert(state.tweens, ringSizeTween)
	table.insert(state.tweens, ringFadeTween)
	ringSizeTween.Completed:Connect(function(): ()
		if state.token == token then
			nodes.ring.Visible = false
		end
	end)
	ringSizeTween:Play()
	ringFadeTween:Play()

	-- 复用常驻 6 颗 AI 星芒小粒子
	for k, spark in nodes.sparks do
		local angle = (k - 1) * (math.pi / 3) + 0.3
		local targetX = math.round(math.cos(angle) * SPARK_RADIUS)
		local targetY = math.round(math.sin(angle) * SPARK_RADIUS)

		spark.Position = UDim2.fromScale(0.5, 0.5)
		spark.Rotation = 0
		spark.ImageTransparency = 0
		spark.Visible = true

		local sparkTween = TweenService:Create(
			spark,
			TweenInfo.new(0.38, Enum.EasingStyle.Quad, Enum.EasingDirection.Out),
			{
				Position = UDim2.new(0.5, targetX, 0.5, targetY),
				Rotation = 120,
				ImageTransparency = 1,
			}
		)
		table.insert(state.tweens, sparkTween)
		sparkTween.Completed:Connect(function(): ()
			if state.token == token then
				spark.Visible = false
			end
		end)
		sparkTween:Play()
	end
end

local function PlayStarLightUp(nodes: SlotNodes): ()
	StopStarPop(nodes, true)
	local state = GetAnimState(nodes.slot)
	local token = state.token

	-- 瞬间闪白叠层 + 初始缩小倾斜
	nodes.flashOverlay.ImageTransparency = 0.15
	nodes.flashOverlay.Visible = true
	local flashTween = TweenService:Create(
		nodes.flashOverlay,
		TweenInfo.new(FLASH_SECONDS, Enum.EasingStyle.Quad, Enum.EasingDirection.Out),
		{ ImageTransparency = 1 }
	)
	table.insert(state.tweens, flashTween)
	flashTween.Completed:Connect(function(): ()
		if state.token == token then
			nodes.flashOverlay.Visible = false
		end
	end)
	flashTween:Play()

	nodes.uiScale.Scale = POP_START_SCALE
	nodes.icon.Rotation = POP_START_ROT

	-- 播放常驻外扩光环与星芒粒子
	PlayBurstFx(nodes, state, token)

	-- 三段式弹性猛弹 + 旋转回正
	local scale1 = TweenService:Create(
		nodes.uiScale,
		TweenInfo.new(0.14, Enum.EasingStyle.Back, Enum.EasingDirection.Out),
		{ Scale = POP_PEAK_SCALE }
	)
	local rot1 = TweenService:Create(
		nodes.icon,
		TweenInfo.new(0.14, Enum.EasingStyle.Back, Enum.EasingDirection.Out),
		{ Rotation = POP_PEAK_ROT }
	)
	table.insert(state.tweens, scale1)
	table.insert(state.tweens, rot1)

	scale1.Completed:Connect(function(playbackState: Enum.PlaybackState): ()
		if state.token ~= token or playbackState ~= Enum.PlaybackState.Completed or not nodes.uiScale.Parent then
			return
		end
		local scale2 = TweenService:Create(
			nodes.uiScale,
			TweenInfo.new(0.14, Enum.EasingStyle.Quad, Enum.EasingDirection.InOut),
			{ Scale = POP_DIP_SCALE }
		)
		local rot2 = TweenService:Create(
			nodes.icon,
			TweenInfo.new(0.14, Enum.EasingStyle.Quad, Enum.EasingDirection.InOut),
			{ Rotation = POP_DIP_ROT }
		)
		table.insert(state.tweens, scale2)
		table.insert(state.tweens, rot2)

		scale2.Completed:Connect(function(playbackState2: Enum.PlaybackState): ()
			if state.token ~= token or playbackState2 ~= Enum.PlaybackState.Completed or not nodes.uiScale.Parent then
				return
			end
			local scale3 = TweenService:Create(
				nodes.uiScale,
				TweenInfo.new(0.12, Enum.EasingStyle.Quad, Enum.EasingDirection.Out),
				{ Scale = 1 }
			)
			local rot3 = TweenService:Create(
				nodes.icon,
				TweenInfo.new(0.12, Enum.EasingStyle.Quad, Enum.EasingDirection.Out),
				{ Rotation = 0 }
			)
			table.insert(state.tweens, scale3)
			table.insert(state.tweens, rot3)
			scale3:Play()
			rot3:Play()
		end)
		scale2:Play()
		rot2:Play()
	end)

	scale1:Play()
	rot1:Play()
end

local function SyncSlotZIndex(nodes: SlotNodes, rootZ: number): ()
	nodes.slot.ZIndex = rootZ + SLOT_Z_OFFSET
	nodes.ring.ZIndex = rootZ + RING_Z_OFFSET
	nodes.icon.ZIndex = rootZ + ICON_Z_OFFSET
	nodes.flashOverlay.ZIndex = rootZ + FLASH_Z_OFFSET
	for _, spark in nodes.sparks do
		spark.ZIndex = rootZ + SPARK_Z_OFFSET
	end
end

local function SyncBarZIndex(card: ImageLabel, root: Frame): ()
	local rootZ = card.ZIndex + ROOT_Z_OFFSET
	root.ZIndex = rootZ
	for _, child in root:GetChildren() do
		if child:IsA("Frame") and string.sub(child.Name, 1, 5) == "Star_" then
			child.ZIndex = rootZ + SLOT_Z_OFFSET
			local ring = child:FindFirstChild("StarBurstRing")
			if ring and ring:IsA("GuiObject") then
				ring.ZIndex = rootZ + RING_Z_OFFSET
			end
			local icon = child:FindFirstChild("StarIcon")
			if icon and icon:IsA("GuiObject") then
				icon.ZIndex = rootZ + ICON_Z_OFFSET
				local flashOverlay = icon:FindFirstChild("FlashOverlay")
				if flashOverlay and flashOverlay:IsA("GuiObject") then
					flashOverlay.ZIndex = rootZ + FLASH_Z_OFFSET
				end
			end
			for _, sub in child:GetChildren() do
				if sub:IsA("GuiObject") and string.sub(sub.Name, 1, 10) == "StarSpark_" then
					sub.ZIndex = rootZ + SPARK_Z_OFFSET
				end
			end
		end
	end
end

local function EnsureStarSlot(root: Frame, index: number): SlotNodes
	local rootZ = root.ZIndex
	local starName = "Star_" .. tostring(index)
	local existingSlot = root:FindFirstChild(starName)
	local slot: Frame
	if existingSlot and existingSlot:IsA("Frame") then
		slot = existingSlot
	else
		if existingSlot then
			existingSlot:Destroy()
		end
		slot = Instance.new("Frame")
		slot.Name = starName
		slot.LayoutOrder = index
		slot.Size = UDim2.fromOffset(STAR_SIZE, STAR_SIZE)
		slot.BackgroundTransparency = 1
		slot.BorderSizePixel = 0
		slot.ZIndex = rootZ + SLOT_Z_OFFSET
		slot.Parent = root
	end

	-- 清理旧版字体星标节点
	local oldGlyph = slot:FindFirstChild("StarGlyph")
	if oldGlyph then
		oldGlyph:Destroy()
	end

	local existingIcon = slot:FindFirstChild("StarIcon")
	local icon: ImageLabel
	if existingIcon and existingIcon:IsA("ImageLabel") then
		icon = existingIcon
	else
		if existingIcon then
			existingIcon:Destroy()
		end
		icon = Instance.new("ImageLabel")
		icon.Name = "StarIcon"
		icon.AnchorPoint = Vector2.new(0.5, 0.5)
		icon.Position = UDim2.fromScale(0.5, 0.5)
		icon.Size = UDim2.fromScale(1, 1)
		icon.BackgroundTransparency = 1
		icon.BorderSizePixel = 0
		icon.ScaleType = Enum.ScaleType.Fit
		icon.Image = STAR_EMPTY_IMAGE
		icon.ZIndex = rootZ + ICON_Z_OFFSET
		icon.Parent = slot
	end

	local existingScale = icon:FindFirstChildOfClass("UIScale")
	local uiScale: UIScale
	if existingScale then
		uiScale = existingScale
	else
		uiScale = Instance.new("UIScale")
		uiScale.Scale = 1
		uiScale.Parent = icon
	end

	local existingFlash = icon:FindFirstChild("FlashOverlay")
	local flashOverlay: ImageLabel
	if existingFlash and existingFlash:IsA("ImageLabel") then
		flashOverlay = existingFlash
	else
		if existingFlash then
			existingFlash:Destroy()
		end
		flashOverlay = Instance.new("ImageLabel")
		flashOverlay.Name = "FlashOverlay"
		flashOverlay.AnchorPoint = Vector2.new(0.5, 0.5)
		flashOverlay.Position = UDim2.fromScale(0.5, 0.5)
		flashOverlay.Size = UDim2.fromScale(1, 1)
		flashOverlay.BackgroundTransparency = 1
		flashOverlay.BorderSizePixel = 0
		flashOverlay.ScaleType = Enum.ScaleType.Fit
		flashOverlay.Image = STAR_LIT_IMAGE
		flashOverlay.ImageColor3 = Color3.new(1, 1, 1)
		flashOverlay.ImageTransparency = 1
		flashOverlay.Visible = false
		flashOverlay.ZIndex = rootZ + FLASH_Z_OFFSET
		flashOverlay.Parent = icon
	end

	local existingRing = slot:FindFirstChild("StarBurstRing")
	local ring: Frame
	if existingRing and existingRing:IsA("Frame") then
		ring = existingRing
	else
		if existingRing then
			existingRing:Destroy()
		end
		ring = Instance.new("Frame")
		ring.Name = "StarBurstRing"
		ring.AnchorPoint = Vector2.new(0.5, 0.5)
		ring.Position = UDim2.fromScale(0.5, 0.5)
		ring.Size = UDim2.fromOffset(RING_START_SIZE, RING_START_SIZE)
		ring.BackgroundTransparency = 1
		ring.BorderSizePixel = 0
		ring.Visible = false
		ring.ZIndex = rootZ + RING_Z_OFFSET
		ring.Parent = slot

		local corner = Instance.new("UICorner")
		corner.CornerRadius = UDim.new(0.5, 0)
		corner.Parent = ring
	end

	local existingRingStroke = ring:FindFirstChildOfClass("UIStroke")
	local ringStroke: UIStroke
	if existingRingStroke then
		ringStroke = existingRingStroke
	else
		ringStroke = Instance.new("UIStroke")
		ringStroke.ApplyStrokeMode = Enum.ApplyStrokeMode.Border
		ringStroke.StrokeSizingMode = Enum.StrokeSizingMode.ScaledSize
		ringStroke.Thickness = 0.14
		ringStroke.Color = RING_COLOR
		ringStroke.Transparency = 0
		ringStroke.Parent = ring
	end

	local sparks: { ImageLabel } = {}
	for k = 1, SPARK_COUNT do
		local sparkName = "StarSpark_" .. tostring(k)
		local existingSpark = slot:FindFirstChild(sparkName)
		local spark: ImageLabel
		if existingSpark and existingSpark:IsA("ImageLabel") then
			spark = existingSpark
		else
			if existingSpark then
				existingSpark:Destroy()
			end
			spark = Instance.new("ImageLabel")
			spark.Name = sparkName
			spark.AnchorPoint = Vector2.new(0.5, 0.5)
			spark.Position = UDim2.fromScale(0.5, 0.5)
			spark.Size = UDim2.fromOffset(SPARK_SIZE, SPARK_SIZE)
			spark.BackgroundTransparency = 1
			spark.BorderSizePixel = 0
			spark.ScaleType = Enum.ScaleType.Fit
			spark.Image = STAR_SPARK_IMAGE
			spark.ImageTransparency = 0
			spark.Visible = false
			spark.ZIndex = rootZ + SPARK_Z_OFFSET
			spark.Parent = slot
		end
		table.insert(sparks, spark)
	end

	local nodes: SlotNodes = {
		slot = slot,
		icon = icon,
		uiScale = uiScale,
		flashOverlay = flashOverlay,
		ring = ring,
		ringStroke = ringStroke,
		sparks = sparks,
	}
	SyncSlotZIndex(nodes, rootZ)
	return nodes
end

function ShopStarBar.UpdateStarBar(card: ImageLabel, star: number, maxStar: number, groupKey: string?, ownerKey: string?): ()
	local resolvedMax = math.max(1, math.floor(maxStar))
	local resolvedStar = math.clamp(math.floor(star), 0, resolvedMax)
	local resolvedGroup = groupKey or ""
	local resolvedOwner = ownerKey or "default"

	local icon = card:FindFirstChild("IconImage")
	if icon and icon:IsA("ImageLabel") and icon.Size.Y.Offset > ICON_MAX_HEIGHT then
		icon.Position = UDim2.fromOffset(icon.Position.X.Offset, ICON_TARGET_Y)
		icon.Size = UDim2.fromOffset(icon.Size.X.Offset, ICON_MAX_HEIGHT)
	end

	local stat = card:FindFirstChild("CurrentStatText")
	if stat and stat:IsA("TextLabel") and stat.Position.Y.Offset < STAT_MIN_Y then
		stat.Position = UDim2.fromOffset(stat.Position.X.Offset, STAT_MIN_Y)
	end

	local rootNode = card:FindFirstChild("StarProgressFrame")
	local root: Frame
	if rootNode and rootNode:IsA("Frame") then
		root = rootNode
	else
		root = Instance.new("Frame")
		root.Name = "StarProgressFrame"
		root.AnchorPoint = Vector2.new(0.5, 0)
		root.Position = UDim2.new(0.5, 0, 0, BAR_Y)
		root.Size = UDim2.fromOffset(BAR_WIDTH, BAR_HEIGHT)
		root.BackgroundTransparency = 1
		root.BorderSizePixel = 0
		root.ZIndex = card.ZIndex + ROOT_Z_OFFSET
		root.Parent = card

		local layout = Instance.new("UIListLayout")
		layout.FillDirection = Enum.FillDirection.Horizontal
		layout.HorizontalAlignment = Enum.HorizontalAlignment.Center
		layout.VerticalAlignment = Enum.VerticalAlignment.Center
		layout.SortOrder = Enum.SortOrder.LayoutOrder
		layout.Padding = UDim.new(0, STAR_PADDING)
		layout.Parent = root

		local zConn = card:GetPropertyChangedSignal("ZIndex"):Connect(function(): ()
			SyncBarZIndex(card, root)
		end)
		root.Destroying:Once(function(): ()
			zConn:Disconnect()
		end)
	end

	SyncBarZIndex(card, root)

	local prevOwner = root:GetAttribute("LastOwnerKey")
	local prevGroup = root:GetAttribute("LastGroupKey")
	local prevStar = root:GetAttribute("LastStar")

	-- 同归属、同装备、同星级的重复刷新（例如金币同步触发 Refresh）直接跳过，避免打断正在播放的升星动效
	if prevOwner == resolvedOwner and prevGroup == resolvedGroup and prevStar == resolvedStar then
		return
	end

	local isSameGroupUpgrade = prevOwner == resolvedOwner
		and prevGroup == resolvedGroup
		and resolvedGroup ~= ""
		and typeof(prevStar) == "number"
		and resolvedStar > prevStar

	local isBreakthroughUpgrade = prevOwner == resolvedOwner
		and typeof(prevGroup) == "string"
		and prevGroup ~= ""
		and prevGroup ~= resolvedGroup
		and resolvedGroup ~= ""
		and resolvedStar >= 1

	for i = 1, resolvedMax do
		local nodes = EnsureStarSlot(root, i)
		nodes.slot.Visible = true
		local lit = i <= resolvedStar

		local shouldAnimate = (isSameGroupUpgrade and i > (prevStar :: number) and i <= resolvedStar)
			or (isBreakthroughUpgrade and lit)

		if shouldAnimate then
			PlayStarLightUp(nodes)
		else
			StopStarPop(nodes, lit)
		end
	end

	for _, child in root:GetChildren() do
		if child:IsA("Frame") and string.sub(child.Name, 1, 5) == "Star_" then
			local idx = tonumber(string.sub(child.Name, 6))
			if idx and idx > resolvedMax then
				local nodes = EnsureStarSlot(root, idx)
				StopStarPop(nodes, false)
				child.Visible = false
			end
		end
	end

	root:SetAttribute("LastOwnerKey", resolvedOwner)
	root:SetAttribute("LastGroupKey", resolvedGroup)
	root:SetAttribute("LastStar", resolvedStar)
end

return ShopStarBar
