-- 游戏局内左下角内购被动道具 Buff 显示与点击提示气泡控制器
--!strict
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local TweenService = game:GetService("TweenService")
local UserInputService = game:GetService("UserInputService")

local TranslationTool = require(ReplicatedStorage.Core.Scripts.Client.TranslationTool)
local Shared = ReplicatedStorage.Scripts.Shared
local Config = require(Shared.GameConfig)
local Lifecycle = require(Shared.LifecycleTool)

local Client = script.Parent
local ClientGameInfo = require(Client.ClientGameInfo)
local ClientMsg = require(Client.ClientMsg)
local TextFitting = require(Client.UIManager.TextFitting)

export type BuffSpec = {
	itemId: number,
	icon: string,
	badgeText: string,
	themeColor: Color3,
	layoutOrder: number,
}

type BuffSlot = {
	spec: BuffSpec,
	button: ImageButton,
	uiScale: UIScale?,
	badgeText: TextLabel?,
}

export type View = typeof(setmetatable(
	{} :: {
		scope: Lifecycle.Lifecycle,
		root: Frame?,
		buffListFrame: Frame?,
		buffTemplate: ImageButton?,
		tooltipFrame: Frame?,
		tooltipStroke: UIStroke?,
		tooltipScale: UIScale?,
		titleText: TextLabel?,
		descText: TextLabel?,
		slots: { [number]: BuffSlot },
		visibleOrder: { number },
		activeTooltipItemId: number?,
		tooltipToken: number,
		tooltipTween: Tween?,
		suppressed: boolean,
		initialized: boolean,
	},
	{} :: any
))

local PASSIVE_BUFF_SPECS: { BuffSpec } = {
	{
		itemId = Config.PermanentItemId.GoldenGreedPouch,
		icon = "rbxassetid://138072742205915",
		badgeText = "2x",
		themeColor = Color3.fromRGB(246, 198, 38),
		layoutOrder = 1,
	},
	{
		itemId = Config.PermanentItemId.StarterGearBox,
		icon = "rbxassetid://88813927619308",
		badgeText = "+60",
		themeColor = Color3.fromRGB(255, 140, 36),
		layoutOrder = 2,
	},
}

local TOOLTIP_AUTO_HIDE_SECONDS = 4
local BUFF_SLOT_STEP_PX = 84
local TOOLTIP_OFFSET_Y = -16

local View = {}
View.__index = View

local localPlayer = Players.LocalPlayer

local function IsCutsceneActive(): boolean
	if not localPlayer then
		return false
	end
	return localPlayer:GetAttribute("OpeningActive") == true
		or localPlayer:GetAttribute("CutsceneActive") == true
end

local function IsPointInGuiObject(guiObject: GuiObject, screenPosition: Vector2): boolean
	if not guiObject.Visible then
		return false
	end
	local pos = guiObject.AbsolutePosition
	local size = guiObject.AbsoluteSize
	return screenPosition.X >= pos.X
		and screenPosition.X <= pos.X + size.X
		and screenPosition.Y >= pos.Y
		and screenPosition.Y <= pos.Y + size.Y
end

local function CancelTooltipTween(self: View): ()
	local activeTween = self.tooltipTween
	if activeTween then
		self.tooltipTween = nil
		activeTween:Cancel()
	end
end

local function SyncRootVisibility(self: View): ()
	local root = self.root
	if not root then
		return
	end
	local shouldShow = (#self.visibleOrder > 0) and not self.suppressed and not IsCutsceneActive()
	root.Visible = shouldShow
	if not shouldShow then
		self:CloseTooltip()
	end
end

function View.new(): View
	local instance = setmetatable({
		scope = Lifecycle.new(),
		root = nil,
		buffListFrame = nil,
		buffTemplate = nil,
		tooltipFrame = nil,
		tooltipStroke = nil,
		tooltipScale = nil,
		titleText = nil,
		descText = nil,
		slots = {},
		visibleOrder = {},
		activeTooltipItemId = nil,
		tooltipToken = 0,
		tooltipTween = nil,
		suppressed = false,
		initialized = false,
	}, View)
	return (instance :: any) :: View
end

function View.CloseTooltip(self: View): ()
	self.tooltipToken += 1
	CancelTooltipTween(self)
	self.activeTooltipItemId = nil
	if self.tooltipFrame then
		self.tooltipFrame.Visible = false
	end
	if self.tooltipScale then
		self.tooltipScale.Scale = 1
	end
end

function View.OpenTooltip(self: View, spec: BuffSpec): ()
	local tooltip = self.tooltipFrame
	if not tooltip then
		return
	end
	local itemCfg = Config.PermanentItems[spec.itemId]
	if not itemCfg then
		return
	end
	local visibleIndex = table.find(self.visibleOrder, spec.itemId)
	if not visibleIndex then
		return
	end

	self.tooltipToken += 1
	local token = self.tooltipToken
	CancelTooltipTween(self)

	self.activeTooltipItemId = spec.itemId
	tooltip.Position = UDim2.fromOffset((visibleIndex - 1) * BUFF_SLOT_STEP_PX, TOOLTIP_OFFSET_Y)

	if self.tooltipStroke then
		self.tooltipStroke.Color = spec.themeColor
	end
	if self.titleText then
		self.titleText.TextColor3 = spec.themeColor
		TranslationTool.CustomAutoLocalizeTextLabel(self.titleText, itemCfg.name_t)
		TextFitting.FitTextLabel(self.titleText)
	end
	if self.descText then
		self.descText.TextWrapped = true
		self.descText.TextScaled = false
		TranslationTool.CustomAutoLocalizeTextLabel(self.descText, itemCfg.desc_t)
	end

	tooltip.Visible = true
	if self.tooltipScale then
		self.tooltipScale.Scale = 0.92
		local tween = TweenService:Create(
			self.tooltipScale,
			TweenInfo.new(0.14, Enum.EasingStyle.Back, Enum.EasingDirection.Out),
			{ Scale = 1 }
		)
		self.tooltipTween = tween
		tween.Completed:Connect(function(): ()
			if self.tooltipTween == tween then
				self.tooltipTween = nil
			end
		end)
		tween:Play()
	end

	task.delay(TOOLTIP_AUTO_HIDE_SECONDS, function(): ()
		if self.initialized and self.tooltipToken == token then
			self:CloseTooltip()
		end
	end)
end

local function PlayButtonTapFeedback(slot: BuffSlot): ()
	local uiScale = slot.uiScale
	if not uiScale then
		return
	end
	uiScale.Scale = 0.9
	TweenService:Create(
		uiScale,
		TweenInfo.new(0.12, Enum.EasingStyle.Back, Enum.EasingDirection.Out),
		{ Scale = 1 }
	):Play()
end

local function CreateSlot(self: View, spec: BuffSpec): BuffSlot?
	local template = self.buffTemplate
	local listFrame = self.buffListFrame
	if not template or not listFrame then
		return nil
	end
	local cloned = template:Clone()
	cloned.Name = "BuffItem_" .. tostring(spec.itemId)
	cloned.BackgroundColor3 = spec.themeColor
	cloned.LayoutOrder = spec.layoutOrder
	cloned.Visible = false
	cloned.Parent = listFrame

	local iconNode = cloned:FindFirstChild("IconImage")
	if iconNode and iconNode:IsA("ImageLabel") then
		iconNode.Image = spec.icon
	end

	local badgeFrame = cloned:FindFirstChild("BadgeFrame")
	local badgeText: TextLabel? = nil
	if badgeFrame then
		local badgeStroke = badgeFrame:FindFirstChild("BadgeStroke")
		if badgeStroke and badgeStroke:IsA("UIStroke") then
			badgeStroke.Color = spec.themeColor
		end
		local labelNode = badgeFrame:FindFirstChild("BadgeText")
		if labelNode and labelNode:IsA("TextLabel") then
			badgeText = labelNode
			labelNode.Text = spec.badgeText
			TextFitting.FitTextLabel(labelNode)
		end
	end

	local slot: BuffSlot = {
		spec = spec,
		button = cloned,
		uiScale = cloned:FindFirstChildOfClass("UIScale"),
		badgeText = badgeText,
	}

	self.scope:Connect(cloned.Activated:Connect(function(): ()
		PlayButtonTapFeedback(slot)
		if self.activeTooltipItemId == spec.itemId and self.tooltipFrame and self.tooltipFrame.Visible then
			self:CloseTooltip()
		else
			self:OpenTooltip(spec)
		end
	end))

	self.slots[spec.itemId] = slot
	return slot
end

function View.RefreshOwnedBuffs(self: View): ()
	if not self.initialized then
		return
	end
	table.clear(self.visibleOrder)

	for _, spec in PASSIVE_BUFF_SPECS do
		local owned = ClientGameInfo.HasPermanentItem(spec.itemId)
		local existingSlot = self.slots[spec.itemId]
		if owned then
			local activeSlot: BuffSlot? = if existingSlot then existingSlot else CreateSlot(self, spec)
			if activeSlot then
				activeSlot.button.Visible = true
				if activeSlot.badgeText then
					activeSlot.badgeText.Text = spec.badgeText
					TextFitting.FitTextLabel(activeSlot.badgeText)
				end
				table.insert(self.visibleOrder, spec.itemId)
			end
		elseif existingSlot then
			existingSlot.button.Visible = false
		end
	end

	if self.activeTooltipItemId ~= nil and not table.find(self.visibleOrder, self.activeTooltipItemId) then
		self:CloseTooltip()
	end
	SyncRootVisibility(self)
end

function View.SetSuppressed(self: View, suppressed: boolean): ()
	if self.suppressed == suppressed then
		return
	end
	self.suppressed = suppressed
	SyncRootVisibility(self)
end

function View.Init(self: View, gui: ScreenGui): ()
	if self.initialized then
		return
	end
	local center = gui:FindFirstChild("CenterFrame")
	local rootNode = if center then center:FindFirstChild("PassiveBuffsFrame") else nil
	if not rootNode or not rootNode:IsA("Frame") then
		return
	end
	local listNode = rootNode:FindFirstChild("BuffListFrame")
	local tplNode = if listNode then listNode:FindFirstChild("BuffItemTemplate") else nil
	local tipNode = rootNode:FindFirstChild("TooltipFrame")
	if not listNode or not listNode:IsA("Frame") or not tplNode or not tplNode:IsA("ImageButton") or not tipNode or not tipNode:IsA("Frame") then
		return
	end

	self.initialized = true
	self.root = rootNode
	self.buffListFrame = listNode
	self.buffTemplate = tplNode
	tplNode.Visible = false
	tipNode.Visible = false

	-- 运行态克隆气泡实例，脱离 GameScreenGuiManager 对静态模板 TextLabel 的全局单行拟合监听
	local activeTip = tipNode:Clone()
	activeTip.Name = "ActiveTooltipFrame"
	activeTip.Visible = false
	activeTip.Parent = rootNode
	self.tooltipFrame = activeTip

	local strokeNode = activeTip:FindFirstChild("TooltipStroke")
	self.tooltipStroke = if strokeNode and strokeNode:IsA("UIStroke") then strokeNode else nil
	self.tooltipScale = activeTip:FindFirstChildOfClass("UIScale")
	local titleNode = activeTip:FindFirstChild("TitleText")
	self.titleText = if titleNode and titleNode:IsA("TextLabel") then titleNode else nil
	local descNode = activeTip:FindFirstChild("DescText")
	self.descText = if descNode and descNode:IsA("TextLabel") then descNode else nil

	self.scope:Connect(ClientMsg.ConnectLocalPlayerInfoInit(function(): ()
		self:RefreshOwnedBuffs()
	end))
	self.scope:Connect(ClientMsg.ConnectLocalPermanentDataChanged(function(): ()
		self:RefreshOwnedBuffs()
	end))
	self.scope:Connect(ClientMsg.ConnectOpenWindow(function(): ()
		self:CloseTooltip()
	end))

	if localPlayer then
		self.scope:Connect(localPlayer:GetAttributeChangedSignal("OpeningActive"):Connect(function(): ()
			SyncRootVisibility(self)
		end))
		self.scope:Connect(localPlayer:GetAttributeChangedSignal("CutsceneActive"):Connect(function(): ()
			SyncRootVisibility(self)
		end))
	end

	self.scope:Connect(UserInputService.InputBegan:Connect(function(input: InputObject): ()
		if input.UserInputType ~= Enum.UserInputType.MouseButton1 and input.UserInputType ~= Enum.UserInputType.Touch then
			return
		end
		local activeTooltip = self.tooltipFrame
		if not activeTooltip or not activeTooltip.Visible then
			return
		end
		local pointerPos = Vector2.new(input.Position.X, input.Position.Y)
		if IsPointInGuiObject(activeTooltip, pointerPos) then
			return
		end
		for _, slot in self.slots do
			if IsPointInGuiObject(slot.button, pointerPos) then
				return
			end
		end
		self:CloseTooltip()
	end))

	self:RefreshOwnedBuffs()
end

function View.Destroy(self: View): ()
	self.initialized = false
	self:CloseTooltip()
	self.scope:Destroy()
	for _, slot in self.slots do
		slot.button:Destroy()
	end
	table.clear(self.slots)
	table.clear(self.visibleOrder)
	if self.tooltipFrame then
		self.tooltipFrame:Destroy()
	end
	self.root = nil
	self.buffListFrame = nil
	self.buffTemplate = nil
	self.tooltipFrame = nil
	self.tooltipStroke = nil
	self.tooltipScale = nil
	self.titleText = nil
	self.descText = nil
end

return View
