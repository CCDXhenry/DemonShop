-- 底部工具栏：武器和药水各占槽位，最多显示 9 个，点击和数字键装备或放回
--!strict
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")
local NumberExtension = require(ReplicatedStorage.Core.Scripts.Shared.NumberExtension)
local UserInputService = game:GetService("UserInputService")
local GuiService = game:GetService("GuiService")
local Shared = ReplicatedStorage:WaitForChild("Scripts"):WaitForChild("Shared")
local Lifecycle = require(Shared:WaitForChild("LifecycleTool"))
local Config = require(Shared:WaitForChild("GameConfig"))
local GameData = require(Shared:WaitForChild("GameData"))
local GameSoundTool = require(Shared:WaitForChild("GameSoundTool"))
local ProcessingTextTool = require(script.Parent.ProcessingTextTool)
local UIManager = require(script.Parent.UIManager)
local Toolbar = {}
Toolbar.__index = Toolbar
local player = Players.LocalPlayer
local PersonalRules = require(Shared:WaitForChild("PersonalUpgradeRules"))
local KeyCodes: { Enum.KeyCode } = {
	Enum.KeyCode.One,
	Enum.KeyCode.Two,
	Enum.KeyCode.Three,
	Enum.KeyCode.Four,
	Enum.KeyCode.Five,
	Enum.KeyCode.Six,
	Enum.KeyCode.Seven,
	Enum.KeyCode.Eight,
	Enum.KeyCode.Nine,
}
local SlotLimit = math.min(Config.Player.Interaction.ToolbarSlotLimit, #KeyCodes)
local WEAPON_GUIDE_CYCLE = 1.3 -- 单拍弹性脉冲+扫光+光环周期（秒）
local WEAPON_GUIDE_SCALE_AMPLITUDE = 0.08 -- 单拍弹起最大缩放增幅
local WEAPON_GUIDE_HALO_COLOR = Color3.fromRGB(255, 218, 72) -- 外扩光环亮金色
local WEAPON_GUIDE_SWEEP_COLOR = Color3.fromRGB(255, 250, 224) -- 表面高光扫光暖白色
type WeaponSlotGuide = {
	SetActive: (active: boolean) -> (),
	Destroy: () -> (),
}
type Slot = {
	tool: Tool,
	button: ImageButton,
	scope: Lifecycle.Lifecycle,
}
export type Controller = typeof(setmetatable({} :: {
	scope: Lifecycle.Lifecycle,
	texts: ProcessingTextTool.Controller,
	characterScope: Lifecycle.Lifecycle?,
	autoEquipCharacter: Model?,
	backpackScope: Lifecycle.Lifecycle?,
	bar: Frame?,
	template: ImageButton?,
	slots: { [Tool]: Slot },
	ordered: { Tool },
	weaponGuideActive: boolean,
	weaponGuideButton: ImageButton?,
	weaponGuide: WeaponSlotGuide?,
	ready: boolean,
	refreshQueued: boolean,
	refreshing: boolean,
	refreshAgain: boolean,
	closed: boolean,
}, Toolbar))

local function CreateWeaponSlotGuide(button: ImageButton): WeaponSlotGuide
	local visual = UIManager.GetButtonVisual(button)
	local visualCorner = visual:FindFirstChildOfClass("UICorner")
	local cornerRadius = if visualCorner then visualCorner.CornerRadius else UDim.new(0.18, 0)

	-- 挂在按钮根节点下，避免干扰 VisualFrame 内 UIManager 悬停/按下 UIScale
	local pulseScale = Instance.new("UIScale")
	pulseScale.Name = "WeaponGuidePulseScale"
	pulseScale.Scale = 1
	pulseScale.Parent = button

	local halo = Instance.new("Frame")
	halo.Name = "WeaponGuideHalo"
	halo.AnchorPoint = Vector2.new(0.5, 0.5)
	halo.Position = UDim2.fromScale(0.5, 0.5)
	halo.Size = UDim2.fromScale(1, 1)
	halo.BackgroundTransparency = 1
	halo.Interactable = false
	halo.Visible = false
	halo.ZIndex = math.max(1, visual.ZIndex - 1)
	halo.Parent = visual

	local haloCorner = Instance.new("UICorner")
	haloCorner.CornerRadius = cornerRadius
	haloCorner.Parent = halo

	local haloStroke = Instance.new("UIStroke")
	haloStroke.Color = WEAPON_GUIDE_HALO_COLOR
	haloStroke.Thickness = 5
	haloStroke.Transparency = 1
	haloStroke.ApplyStrokeMode = Enum.ApplyStrokeMode.Border
	haloStroke.Parent = halo

	local sweepFrame = Instance.new("Frame")
	sweepFrame.Name = "WeaponGuideSweep"
	sweepFrame.AnchorPoint = Vector2.new(0.5, 0.5)
	sweepFrame.Position = UDim2.fromScale(0.5, 0.5)
	sweepFrame.Size = UDim2.new(1, -6, 1, -6)
	sweepFrame.BackgroundColor3 = WEAPON_GUIDE_SWEEP_COLOR
	sweepFrame.BackgroundTransparency = 0.25
	sweepFrame.BorderSizePixel = 0
	sweepFrame.Interactable = false
	sweepFrame.Visible = false
	sweepFrame.ZIndex = visual.ZIndex + 1
	sweepFrame.Parent = visual

	local sweepCorner = Instance.new("UICorner")
	sweepCorner.CornerRadius = cornerRadius
	sweepCorner.Parent = sweepFrame

	local sweepGradient = Instance.new("UIGradient")
	sweepGradient.Rotation = 25
	sweepGradient.Offset = Vector2.new(-1.05, 0)
	sweepGradient.Transparency = NumberSequence.new({
		NumberSequenceKeypoint.new(0, 1),
		NumberSequenceKeypoint.new(0.36, 1),
		NumberSequenceKeypoint.new(0.46, 0.15),
		NumberSequenceKeypoint.new(0.5, 0),
		NumberSequenceKeypoint.new(0.54, 0.15),
		NumberSequenceKeypoint.new(0.64, 1),
		NumberSequenceKeypoint.new(1, 1),
	})
	sweepGradient.Parent = sweepFrame

	local guideScope = Lifecycle.new()
	local active = false
	local destroyed = false
	local elapsed = 0
	local isHovered = false
	local isPressed = false
	local renderConnection: RBXScriptConnection? = nil
	local pressStateConnection: RBXScriptConnection? = nil

	local function SyncLayer(): ()
		halo.ZIndex = math.max(1, visual.ZIndex - 1)
		sweepFrame.ZIndex = visual.ZIndex + 1
	end

	local function DisconnectRender(): ()
		if renderConnection then
			renderConnection:Disconnect()
			renderConnection = nil
		end
	end

	local function ClearPressState(): ()
		if pressStateConnection then
			pressStateConnection:Disconnect()
			pressStateConnection = nil
		end
		isPressed = false
	end

	local function ResetVisuals(): ()
		pulseScale.Scale = 1
		halo.Size = UDim2.fromScale(1, 1)
		haloStroke.Transparency = 1
		halo.Visible = false
		sweepFrame.Visible = false
		sweepGradient.Offset = Vector2.new(-1.05, 0)
	end

	guideScope:Connect(visual:GetPropertyChangedSignal("ZIndex"):Connect(SyncLayer))
	guideScope:Connect(button.MouseEnter:Connect(function(): ()
		isHovered = true
	end))
	guideScope:Connect(button.MouseLeave:Connect(function(): ()
		isHovered = false
	end))
	guideScope:Connect(button.InputBegan:Connect(function(input: InputObject): ()
		local inputType = input.UserInputType
		if inputType ~= Enum.UserInputType.MouseButton1 and inputType ~= Enum.UserInputType.Touch then
			return
		end
		if input.UserInputState ~= Enum.UserInputState.Begin then
			return
		end
		ClearPressState()
		isPressed = true
		pressStateConnection = input:GetPropertyChangedSignal("UserInputState"):Connect(function(): ()
			local state = input.UserInputState
			if state == Enum.UserInputState.End or state == Enum.UserInputState.Cancel then
				ClearPressState()
			end
		end)
	end))
	guideScope:Connect(button.InputEnded:Connect(function(input: InputObject): ()
		local inputType = input.UserInputType
		if inputType == Enum.UserInputType.MouseButton1 or inputType == Enum.UserInputType.Touch then
			ClearPressState()
		end
	end))

	local function StepAnimation(dt: number): ()
		if not active or destroyed then
			return
		end
		elapsed = (elapsed + dt) % WEAPON_GUIDE_CYCLE
		local phase = elapsed / WEAPON_GUIDE_CYCLE

		if isHovered or isPressed then
			pulseScale.Scale = 1
		elseif phase < 0.14 then
			local t = phase / 0.14
			pulseScale.Scale = 1 + WEAPON_GUIDE_SCALE_AMPLITUDE * math.sin(t * math.pi * 0.5)
		elseif phase < 0.30 then
			local t = (phase - 0.14) / 0.16
			local s = t * t * (3 - 2 * t)
			pulseScale.Scale = 1 + WEAPON_GUIDE_SCALE_AMPLITUDE - (WEAPON_GUIDE_SCALE_AMPLITUDE + 0.015) * s
		elseif phase < 0.44 then
			local t = (phase - 0.30) / 0.14
			local s = t * t * (3 - 2 * t)
			pulseScale.Scale = 1 - 0.015 * (1 - s)
		else
			pulseScale.Scale = 1
		end

		if phase < 0.62 then
			local t = phase / 0.62
			local eased = 1 - (1 - t) ^ 2.2
			-- 工具栏槽位接近正方形，使用等比外扩光环
			halo.Size = UDim2.fromScale(1 + 0.28 * eased, 1 + 0.28 * eased)
			if t < 0.25 then
				haloStroke.Transparency = 0.08
			else
				local fade = (t - 0.25) / 0.75
				haloStroke.Transparency = 0.08 + 0.92 * (fade ^ 1.3)
			end
		else
			haloStroke.Transparency = 1
		end

		if phase < 0.48 then
			local t = phase / 0.48
			sweepFrame.Visible = true
			sweepGradient.Offset = Vector2.new(-1.05 + 2.1 * t, 0)
		else
			sweepFrame.Visible = false
		end
	end

	local function SetActive(nextActive: boolean): ()
		if destroyed then
			return
		end
		if nextActive then
			if active then
				return
			end
			active = true
			elapsed = 0
			SyncLayer()
			halo.Visible = true
			sweepFrame.Visible = true
			StepAnimation(0)
			DisconnectRender()
			renderConnection = RunService.RenderStepped:Connect(StepAnimation)
		else
			if not active then
				return
			end
			active = false
			DisconnectRender()
			ResetVisuals()
		end
	end

	local function Destroy(): ()
		if destroyed then
			return
		end
		destroyed = true
		active = false
		DisconnectRender()
		ClearPressState()
		guideScope:Destroy()
		ResetVisuals()
		pulseScale:Destroy()
		halo:Destroy()
		sweepFrame:Destroy()
	end

	return {
		SetActive = SetActive,
		Destroy = Destroy,
	}
end
local function StackCount(tool: Tool): number
	local count = tool:GetAttribute("StackCount")
	if typeof(count) == "number" and count > 0 then
		return math.floor(count)
	end
	return 1
end
local function WeaponSource(tool: Tool): string
	local level = GameData.GetWeaponLevelByModel(tool.Name)
	if level then
		return GameData.GetWeaponByLevel(level).name_t
	end
	return string.gsub(string.gsub(tool.Name, "^W%d%d_", ""), "(%l)(%u)", "%1 %2")
end
local function PotionQualityOf(tool: Tool): number
	local value = tool:GetAttribute("Quality")
	if typeof(value) == "number" then
		return value
	end
	return GameData.DefaultWhiteBodyId
end
local function ApplyToolName(texts: ProcessingTextTool.Controller, button: ImageButton, tool: Tool): ()
	local nameLabel = UIManager.GetButtonVisual(button):FindFirstChild("ToolNameText")
	if nameLabel and nameLabel:IsA("TextLabel") then
		if tool.Name == "Potion" then
			local quality = PotionQualityOf(tool)
			local nameSource = GameData.GetPotionName(quality)
			texts:Bind(nameLabel, {
				textId = "ToolbarPotion",
				args = { nameSource, NumberExtension.FormatBigNumberAA(StackCount(tool)) },
				argSources = { [1] = nameSource },
			})
		elseif tool.Name == "ReviveTalisman" then
			texts:Bind(nameLabel, {
				textId = "ToolbarReviveTalisman",
				args = { NumberExtension.FormatBigNumberAA(StackCount(tool)) },
			})
		else
			texts:BindSource(nameLabel, WeaponSource(tool))
		end
	end
end
local function ToolbarOrderOf(tool: Tool): number
	local value = tool:GetAttribute("ToolbarOrder")
	if typeof(value) == "number" then
		return value
	end
	return 0
end
local function CollectTools(): { Tool }
	local weapon: Tool? = nil
	local talisman: Tool? = nil
	local potions: { Tool } = {}
	local seen: { [Tool]: boolean } = {}
	local function Take(container: Instance?): ()
		if not container then
			return
		end
		for _, child in container:GetChildren() do
			if child:IsA("Tool") and not seen[child] then
				seen[child] = true
				if child.Name == "Potion" then
					table.insert(potions, child)
				elseif child.Name == "ReviveTalisman" then
					if not talisman then
						talisman = child
					end
				elseif PersonalRules.WeaponLevel(child.Name) then
					weapon = child
				end
			end
		end
	end
	Take(player:FindFirstChildOfClass("Backpack"))
	Take(player.Character)
	local list: { Tool } = {}
	if weapon then table.insert(list, weapon) end
	if talisman and #list < SlotLimit then table.insert(list, talisman) end
	table.sort(potions, function(a: Tool, b: Tool): boolean
		local qa = PotionQualityOf(a)
		local qb = PotionQualityOf(b)
		if qa ~= qb then
			return qa < qb
		end
		return ToolbarOrderOf(a) < ToolbarOrderOf(b)
	end)
	local character = player.Character
	local equipped: Tool? = nil
	for _, tool in potions do
		if character ~= nil and tool.Parent == character then
			equipped = tool
			break
		end
	end
	local room = math.max(0, SlotLimit - #list)
	local visible: { Tool } = {}
	for _, tool in potions do
		if #visible >= room then
			break
		end
		table.insert(visible, tool)
	end
	if equipped and room > 0 then
		local shown = false
		for _, tool in visible do
			if tool == equipped then
				shown = true
				break
			end
		end
		if not shown then
			visible[math.max(#visible, 1)] = equipped
		end
	end
	for _, tool in visible do
		table.insert(list, tool)
	end
	return list
end
local function SetToolIcon(button: ImageButton, tool: Tool): ()
	local icon = UIManager.GetButtonVisual(button):WaitForChild("IconImage") :: ImageLabel
	local level = PersonalRules.WeaponLevel(tool.Name)
	if tool.Name == "Potion" then
		icon.Image = Config.Assets.Icons.Potion
		icon.ImageColor3 = GameData.GetPotionCrystalColor(PotionQualityOf(tool))
	elseif tool.Name == "ReviveTalisman" then
		icon.Image = Config.Assets.Icons.ReviveTalisman
		icon.ImageColor3 = Color3.new(1, 1, 1)
	else
		icon.Image = if level then GameData.GetWeaponByLevel(level).icon else ""
		icon.ImageColor3 = Color3.new(1, 1, 1)
	end
end

local function SetEquipped(button: ImageButton, tool: Tool): ()
	local image = UIManager.GetButtonVisual(button):WaitForChild("EquippedImage")
	if image:IsA("GuiObject") then
		local character = player.Character
		image.Visible = character ~= nil and tool.Parent == character
	end
end
function Toolbar.new(): Controller
	return setmetatable({
		scope = Lifecycle.new(),
		texts = ProcessingTextTool.new(),
		slots = {},
		ordered = {},
		weaponGuideActive = false,
		weaponGuideButton = nil,
		weaponGuide = nil,
		ready = false,
		refreshQueued = false,
		refreshing = false,
		refreshAgain = false,
		closed = false,
	}, Toolbar)
end

function Toolbar.SyncWeaponGuide(self: Controller): ()
	if self.closed or not self.scope.alive then
		return
	end
	local targetButton: ImageButton? = nil
	if self.weaponGuideActive then
		for _, tool in self.ordered do
			if PersonalRules.WeaponLevel(tool.Name) then
				local slot = self.slots[tool]
				if slot and slot.button.Parent then
					targetButton = slot.button
					break
				end
			end
		end
	end
	if self.weaponGuideButton ~= targetButton then
		if self.weaponGuide then
			self.weaponGuide.Destroy()
			self.weaponGuide = nil
		end
		self.weaponGuideButton = targetButton
	end
	if targetButton then
		local guide: WeaponSlotGuide = self.weaponGuide or CreateWeaponSlotGuide(targetButton)
		self.weaponGuide = guide
		guide.SetActive(true)
	elseif self.weaponGuide then
		self.weaponGuide.SetActive(false)
	end
end

function Toolbar.SetWeaponGuideActive(self: Controller, active: boolean): ()
	if self.closed or not self.scope.alive then
		return
	end
	if self.weaponGuideActive == active then
		return
	end
	self.weaponGuideActive = active
	self:SyncWeaponGuide()
end
function Toolbar.ScheduleRefresh(self: Controller): ()
	if self.refreshQueued or not self.scope.alive then
		return
	end
	-- 工具在背包和角色之间移动时会连续触发移除和添加，延后到下一帧再重排。
	self.refreshQueued = true
	self.scope:Delay(0, function(): ()
		self.refreshQueued = false
		self:Refresh()
	end)
end
function Toolbar.Select(self: Controller, tool: Tool, silent: boolean?): ()
	if not self.scope.alive or tool.Parent == nil then
		return
	end
	if UIManager.HasShowingWindow() or GuiService.MenuIsOpen or UserInputService:GetFocusedTextBox() ~= nil then
		return
	end
	-- 画符时不能切换工具，工具栏只反映装备状态。
	if player:GetAttribute("Painting") == true then
		return
	end
	local character = player.Character
	local humanoid = character and character:FindFirstChildOfClass("Humanoid")
	if not humanoid or humanoid.Health <= 0 then
		return
	end
	if tool.Parent == character then
		humanoid:UnequipTools()
		if not silent then
			GameSoundTool.Play("ToolUnequip", nil, 0.75)
		end
	else
		humanoid:EquipTool(tool)
		if not silent then
			GameSoundTool.Play("ToolEquip", nil, 0.75)
		end
	end
end
function Toolbar.EquipSpawnWeapon(self: Controller, tool: Tool?): ()
	local character = player.Character
	local scope = self.characterScope
	local backpack = player:FindFirstChildOfClass("Backpack")
	if not tool or not character or not scope or not backpack
		or self.autoEquipCharacter == character or not character:IsDescendantOf(workspace)
		or tool.Parent ~= backpack or tool:GetAttribute("AutoEquipOnSpawn") ~= true
	then
		return
	end

	self.autoEquipCharacter = character
	scope:Spawn(function(): ()
		local humanoid = character:WaitForChild("Humanoid", 10)
		if not humanoid or not humanoid:IsA("Humanoid") then
			return
		end
		local gripPartName = if humanoid.RigType == Enum.HumanoidRigType.R15 then "RightHand" else "Right Arm"
		if not character:WaitForChild(gripPartName, 10) then
			return
		end
		if tool.RequiresHandle and not tool:WaitForChild("Handle", 10) then
			return
		end
		if scope.alive and player.Character == character and character:IsDescendantOf(workspace)
			and backpack.Parent == player and tool.Parent == backpack
			and not character:FindFirstChildOfClass("Tool")
		then
			self:Select(tool, true)
		end
	end)
end
function Toolbar.Create(self: Controller, tool: Tool): Slot
	local template = self.template
	local bar = self.bar
	assert(template and bar, "Toolbar template is missing")
	local button = template:Clone()
	button.Visible = true
	button.Parent = bar
	local slotScope = Lifecycle.new()
	ApplyToolName(self.texts, button, tool)
	SetToolIcon(button, tool)
	slotScope:Connect(tool:GetAttributeChangedSignal("StackCount"):Connect(function(): ()
		ApplyToolName(self.texts, button, tool)
	end))
	slotScope:Connect(tool:GetAttributeChangedSignal("Quality"):Connect(function(): ()
		ApplyToolName(self.texts, button, tool)
		SetToolIcon(button, tool)
		self:ScheduleRefresh()
	end))
	slotScope:Connect(button.Activated:Connect(function(): ()
		self:Select(tool)
	end))
	return { tool = tool, button = button, scope = slotScope }
end
function Toolbar.FinishRefresh(self: Controller): ()
	self.refreshing = false
	if self.closed or not self.scope.alive then
		return
	end
	if self.refreshAgain then
		self.refreshAgain = false
		self:Refresh()
	end
end
function Toolbar.Refresh(self: Controller): ()
	if self.closed or not self.scope.alive or not self.bar or not self.template then
		return
	end
	if self.refreshing then
		self.refreshAgain = true
		return
	end
	self.refreshing = true
	local tools = CollectTools()
	local seen: { [Tool]: boolean } = {}
	self.ordered = tools
	for index, tool in tools do
		if self.closed then
			self:FinishRefresh()
			return
		end
		seen[tool] = true
		local slot = self.slots[tool]
		if not slot then
			local created = self:Create(tool)
			self.slots[tool] = created
			slot = created
		end
		ApplyToolName(self.texts, slot.button, tool)
		if self.closed or self.slots[tool] ~= slot then
			self:FinishRefresh()
			return
		end
		local current = self.slots[tool]
		assert(current)
		current.button.LayoutOrder = index
		current.button.Visible = true
		local key = UIManager.GetButtonVisual(current.button):FindFirstChild("KeyCodeText")
			or current.button:FindFirstChild("KeyCodeText")
		local keyText = tostring(index)
		if key and key:IsA("TextLabel") then
			key.AutoLocalize = false
			if key.Text ~= keyText then
				key.Text = keyText
				UIManager.FitTextLabel(key)
			end
		end
		if self.closed or self.slots[tool] ~= current then
			self:FinishRefresh()
			return
		end
		SetEquipped(current.button, tool)
	end
	local remove: { Tool } = {}
	for tool in self.slots do
		if not seen[tool] then
			table.insert(remove, tool)
		end
	end
	for _, tool in remove do
		local slot = self.slots[tool]
		self.slots[tool] = nil
		if slot then
			local nameLabel = UIManager.GetButtonVisual(slot.button):FindFirstChild("ToolNameText")
			if nameLabel and nameLabel:IsA("TextLabel") then
				self.texts:Clear(nameLabel)
			end
			slot.scope:Destroy()
			slot.button:Destroy()
		end
	end
	self:EquipSpawnWeapon(tools[1])
	self:SyncWeaponGuide()
	self:FinishRefresh()
end
function Toolbar.WatchContainer(self: Controller, container: Instance, kind: "character" | "backpack"): ()
	local previous = if kind == "character" then self.characterScope else self.backpackScope
	if previous then
		previous:Destroy()
	end
	local scope = Lifecycle.new()
	if kind == "character" then
		self.characterScope = scope
		scope:Connect(container.AncestryChanged:Connect(function(): ()
			self:ScheduleRefresh()
		end))
	else
		self.backpackScope = scope
	end
	local function Queue(child: Instance): ()
		if child:IsA("Tool") then
			self:ScheduleRefresh()
		end
	end
	scope:Connect(container.ChildAdded:Connect(Queue))
	scope:Connect(container.ChildRemoved:Connect(Queue))
end
function Toolbar.Init(self: Controller, gui: ScreenGui): ()
	if self.ready then
		return
	end
	self.ready = true
	local center = gui:WaitForChild("CenterFrame")
	local bar = center:WaitForChild("BottomButtonsFrame")
	local template = bar:WaitForChild("ToolButton")
	assert(bar:IsA("Frame") and template:IsA("ImageButton"), "Missing toolbar template")
	self.bar = bar
	self.template = template
	self.scope:Connect(UserInputService.InputBegan:Connect(function(input: InputObject, processed: boolean): ()
		if processed or input.UserInputType ~= Enum.UserInputType.Keyboard then
			return
		end
		if player:GetAttribute("OpeningActive") == true or player:GetAttribute("CutsceneActive") == true then
			return
		end
		for index, code in KeyCodes do
			if input.KeyCode == code then
				local tool = self.ordered[index]
				if tool then
					self:Select(tool)
				end
				return
			end
		end
	end))
	self.scope:Connect(player.CharacterAdded:Connect(function(character: Model): ()
		self:WatchContainer(character, "character")
		self:ScheduleRefresh()
	end))
	self.scope:Connect(player.ChildAdded:Connect(function(child: Instance): ()
		if child:IsA("Backpack") then
			self:WatchContainer(child, "backpack")
			self:ScheduleRefresh()
		end
	end))
	local backpack = player:FindFirstChildOfClass("Backpack")
	if backpack then
		self:WatchContainer(backpack, "backpack")
	end
	local character = player.Character
	if character then
		self:WatchContainer(character, "character")
	end
	self:ScheduleRefresh()
end
function Toolbar.Destroy(self: Controller): ()
	if self.closed then
		return
	end
	self.closed = true
	self.weaponGuideActive = false
	self.weaponGuideButton = nil
	if self.weaponGuide then
		self.weaponGuide.Destroy()
		self.weaponGuide = nil
	end
	self.autoEquipCharacter = nil
	self.ready = false
	self.refreshQueued = false
	self.refreshAgain = false
	self.texts:Destroy()
	for _, slot in self.slots do
		slot.scope:Destroy()
		slot.button:Destroy()
	end
	table.clear(self.slots)
	table.clear(self.ordered)
	if self.characterScope then
		self.characterScope:Destroy()
		self.characterScope = nil
	end
	if self.backpackScope then
		self.backpackScope:Destroy()
		self.backpackScope = nil
	end
	self.scope:Destroy()
	self.bar = nil
	self.template = nil
end
return Toolbar
