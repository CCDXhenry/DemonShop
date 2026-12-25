-- 第一人称本地控制器：隐藏自身背架/拖车、第一人称显手（零延迟原生骨骼，兼容 ChristmasWarriorAvatar 剑士替身）、PC 按住 Alt 解锁鼠标与常态中心准星驱动
--!strict
local GuiService = game:GetService("GuiService")
local Players = game:GetService("Players")
local RunService = game:GetService("RunService")
local UserInputService = game:GetService("UserInputService")

local Lifecycle = require(script.Parent.Parent.Shared.LifecycleTool)
local UIManager = require(script.Parent.UIManager)
local GameScreenGuiManager = require(script.Parent.UIManager.GameScreenGuiManager)

local FirstPersonController = {}
FirstPersonController.__index = FirstPersonController

local RenderStepKey = "DemonShopFirstPersonView"
local AltUnlockKey = "AltHold"
local FirstPersonZoomThreshold = 1.0
local WarriorVisualFolderName = "ChristmasWarriorAvatarVisual"

local LeftArmPartNames: { [string]: boolean } = {
	LeftUpperArm = true,
	LeftLowerArm = true,
	LeftHand = true,
	["Left Arm"] = true,
}

local RightArmPartNames: { [string]: boolean } = {
	RightUpperArm = true,
	RightLowerArm = true,
	RightHand = true,
	["Right Arm"] = true,
}

type HiddenRigCache = {
	model: Model,
	parts: { [BasePart]: boolean },
	decals: { [Decal]: boolean },
	textures: { [Texture]: number },
	guis: { [LayerCollector]: boolean },
	effects: { [Instance]: boolean },
	shadows: { [BasePart]: boolean },
	conn: RBXScriptConnection?,
}

export type Options = {
	ui: GameScreenGuiManager.Manager,
	isSuppressed: () -> boolean,
	isGuiVisible: () -> boolean,
	isLeftArmHidden: (() -> boolean)?,
}

export type Controller = typeof(setmetatable(
	{} :: {
		ui: GameScreenGuiManager.Manager,
		isSuppressed: () -> boolean,
		isGuiVisible: () -> boolean,
		isLeftArmHidden: (() -> boolean)?,
		scope: Lifecycle.Lifecycle,
		charScope: Lifecycle.Lifecycle,
		character: Model?,
		leftArmParts: { BasePart },
		leftArmDecals: { Decal },
		rightArmParts: { BasePart },
		rightArmDecals: { Decal },
		warriorLeftArmParts: { BasePart },
		warriorRightArmParts: { BasePart },
		warriorVisualFolder: Folder?,
		hiddenRig: HiddenRigCache?,
		leftAltHeld: boolean,
		rightAltHeld: boolean,
		destroyed: boolean,
	},
	FirstPersonController
))

local localPlayer = Players.LocalPlayer

local function IsFirstPersonActive(): boolean
	local camera = workspace.CurrentCamera
	if not camera or camera.CameraType ~= Enum.CameraType.Custom then
		return false
	end
	if localPlayer.CameraMode == Enum.CameraMode.LockFirstPerson then
		return true
	end
	return (camera.CFrame.Position - camera.Focus.Position).Magnitude < FirstPersonZoomThreshold
end

local function IsKeyboardAndMousePreferred(): boolean
	return UserInputService.PreferredInput == Enum.PreferredInput.KeyboardAndMouse
end

local function IsToggleEffect(inst: Instance): boolean
	return inst:IsA("ParticleEmitter")
		or inst:IsA("Trail")
		or inst:IsA("Beam")
		or inst:IsA("Light")
		or inst:IsA("Highlight")
end

local function RegisterRigDescendant(cache: HiddenRigCache, desc: Instance): ()
	if desc:IsA("BasePart") then
		if cache.parts[desc] == nil then
			cache.parts[desc] = true
			cache.shadows[desc] = desc.CastShadow
		end
		desc.LocalTransparencyModifier = 1
		desc.CastShadow = false
	elseif desc:IsA("Decal") then
		if cache.decals[desc] == nil then
			cache.decals[desc] = true
		end
		(desc :: any).LocalTransparencyModifier = 1
	elseif desc:IsA("Texture") then
		if cache.textures[desc] == nil then
			cache.textures[desc] = desc.Transparency
		end
		desc.Transparency = 1
	elseif desc:IsA("BillboardGui") or desc:IsA("SurfaceGui") then
		local layer: LayerCollector = desc
		if cache.guis[layer] == nil then
			cache.guis[layer] = layer.Enabled
		end
		layer.Enabled = false
	elseif IsToggleEffect(desc) then
		local fxAny = desc :: any
		if cache.effects[desc] == nil then
			cache.effects[desc] = fxAny.Enabled
		end
		fxAny.Enabled = false
	end
end

local function RestoreHiddenRig(self: Controller): ()
	local cache = self.hiddenRig
	if not cache then
		return
	end
	self.hiddenRig = nil
	if cache.conn then
		cache.conn:Disconnect()
		cache.conn = nil
	end
	for part in cache.parts do
		if part.Parent then
			part.LocalTransparencyModifier = 0
		end
	end
	for part, oldShadow in cache.shadows do
		if part.Parent then
			part.CastShadow = oldShadow
		end
	end
	for decal in cache.decals do
		if decal.Parent then
			(decal :: any).LocalTransparencyModifier = 0
		end
	end
	for tex, oldTrans in cache.textures do
		if tex.Parent then
			tex.Transparency = oldTrans
		end
	end
	for layer, oldEnabled in cache.guis do
		if layer.Parent then
			layer.Enabled = oldEnabled
		end
	end
	for fx, oldEnabled in cache.effects do
		if fx.Parent then
			(fx :: any).Enabled = oldEnabled
		end
	end
end

local function BindHiddenRig(self: Controller, model: Model): ()
	if self.hiddenRig and self.hiddenRig.model == model then
		return
	end
	RestoreHiddenRig(self)
	local cache: HiddenRigCache = {
		model = model,
		parts = {},
		decals = {},
		textures = {},
		guis = {},
		effects = {},
		shadows = {},
		conn = nil,
	}
	self.hiddenRig = cache
	for _, desc in model:GetDescendants() do
		RegisterRigDescendant(cache, desc)
	end
	cache.conn = model.DescendantAdded:Connect(function(desc: Instance): ()
		if self.hiddenRig == cache then
			RegisterRigDescendant(cache, desc)
		end
	end)
end

local function EnforceHiddenRig(self: Controller): ()
	local character = self.character
	if not character then
		RestoreHiddenRig(self)
		return
	end
	local rig = character:FindFirstChild("CarryBackRig")
	if not rig or not rig:IsA("Model") then
		RestoreHiddenRig(self)
		return
	end
	if not self.hiddenRig or self.hiddenRig.model ~= rig then
		BindHiddenRig(self, rig)
	end
	local cache = self.hiddenRig
	if not cache then
		return
	end
	for part in cache.parts do
		if part.Parent then
			if part.LocalTransparencyModifier ~= 1 then
				part.LocalTransparencyModifier = 1
			end
			if part.CastShadow then
				part.CastShadow = false
			end
		end
	end
	for decal in cache.decals do
		if decal.Parent then
			local decalAny = decal :: any
			if decalAny.LocalTransparencyModifier ~= 1 then
				decalAny.LocalTransparencyModifier = 1
			end
		end
	end
end

local function AddArmPart(parts: { BasePart }, decals: { Decal }, part: BasePart): ()
	if not table.find(parts, part) then
		table.insert(parts, part)
	end
	for _, child in part:GetChildren() do
		if child:IsA("Decal") and not table.find(decals, child) then
			table.insert(decals, child)
		end
	end
end

local function IndexArmDescendant(self: Controller, inst: Instance): ()
	if inst:IsA("BasePart") then
		if LeftArmPartNames[inst.Name] then
			AddArmPart(self.leftArmParts, self.leftArmDecals, inst)
		elseif RightArmPartNames[inst.Name] then
			AddArmPart(self.rightArmParts, self.rightArmDecals, inst)
		end
	elseif inst:IsA("Decal") then
		local parent = inst.Parent
		if parent and parent:IsA("BasePart") then
			if LeftArmPartNames[parent.Name] then
				if not table.find(self.leftArmDecals, inst) then
					table.insert(self.leftArmDecals, inst)
				end
			elseif RightArmPartNames[parent.Name] then
				if not table.find(self.rightArmDecals, inst) then
					table.insert(self.rightArmDecals, inst)
				end
			end
		end
	end
end

local function IndexWarriorArmPart(self: Controller, inst: Instance): ()
	if not inst:IsA("BasePart") then
		return
	end
	local boneName = inst:GetAttribute("BoneName")
	if typeof(boneName) ~= "string" then
		return
	end
	if LeftArmPartNames[boneName] then
		if not table.find(self.warriorLeftArmParts, inst) then
			table.insert(self.warriorLeftArmParts, inst)
		end
	elseif RightArmPartNames[boneName] then
		if not table.find(self.warriorRightArmParts, inst) then
			table.insert(self.warriorRightArmParts, inst)
		end
	end
end

local function BindWarriorVisualFolder(self: Controller, folder: Folder?): ()
	table.clear(self.warriorLeftArmParts)
	table.clear(self.warriorRightArmParts)
	self.warriorVisualFolder = folder
	if not folder then
		return
	end
	for _, child in folder:GetChildren() do
		IndexWarriorArmPart(self, child)
	end
	self.charScope:Connect(folder.ChildAdded:Connect(function(child: Instance): ()
		IndexWarriorArmPart(self, child)
	end))
end

local function ApplyArmTransparency(parts: { BasePart }, decals: { Decal }?, target: number): ()
	for i = #parts, 1, -1 do
		local part = parts[i]
		if part.Parent then
			if part.LocalTransparencyModifier ~= target then
				part.LocalTransparencyModifier = target
			end
		else
			table.remove(parts, i)
		end
	end
	if decals then
		for i = #decals, 1, -1 do
			local decal = decals[i]
			if decal.Parent then
				local decalAny = decal :: any
				if decalAny.LocalTransparencyModifier ~= target then
					decalAny.LocalTransparencyModifier = target
				end
			else
				table.remove(decals, i)
			end
		end
	end
end

local function SyncAltUnlock(self: Controller): ()
	local held = (self.leftAltHeld or self.rightAltHeld) and IsKeyboardAndMousePreferred()
	UIManager.SetExternalMouseUnlock(AltUnlockKey, held, true)
end

local function ClearAltUnlock(self: Controller): ()
	if self.leftAltHeld or self.rightAltHeld then
		self.leftAltHeld = false
		self.rightAltHeld = false
		SyncAltUnlock(self)
	else
		UIManager.SetExternalMouseUnlock(AltUnlockKey, false)
	end
end

local function BindCharacter(self: Controller, character: Model?): ()
	self.charScope:Destroy()
	self.charScope = Lifecycle.new()
	RestoreHiddenRig(self)
	table.clear(self.leftArmParts)
	table.clear(self.leftArmDecals)
	table.clear(self.rightArmParts)
	table.clear(self.rightArmDecals)
	table.clear(self.warriorLeftArmParts)
	table.clear(self.warriorRightArmParts)
	self.warriorVisualFolder = nil
	self.character = character
	if not character then
		return
	end
	for _, desc in character:GetDescendants() do
		if desc:IsA("BasePart") and (LeftArmPartNames[desc.Name] or RightArmPartNames[desc.Name]) then
			IndexArmDescendant(self, desc)
		end
	end
	local existingRig = character:FindFirstChild("CarryBackRig")
	if existingRig and existingRig:IsA("Model") then
		BindHiddenRig(self, existingRig)
	end
	local existingWarrior = character:FindFirstChild(WarriorVisualFolderName)
	if existingWarrior and existingWarrior:IsA("Folder") then
		BindWarriorVisualFolder(self, existingWarrior)
	end
	self.charScope:Connect(character.ChildAdded:Connect(function(child: Instance): ()
		if child.Name == "CarryBackRig" and child:IsA("Model") then
			BindHiddenRig(self, child)
		elseif child.Name == WarriorVisualFolderName and child:IsA("Folder") then
			BindWarriorVisualFolder(self, child)
		end
		IndexArmDescendant(self, child)
	end))
	self.charScope:Connect(character.ChildRemoved:Connect(function(child: Instance): ()
		if self.hiddenRig and self.hiddenRig.model == child then
			RestoreHiddenRig(self)
		elseif self.warriorVisualFolder == child then
			BindWarriorVisualFolder(self, nil)
		end
	end))
	self.charScope:Connect(character.DescendantAdded:Connect(function(desc: Instance): ()
		if desc:IsA("Decal") then
			IndexArmDescendant(self, desc)
		end
	end))
end

local function StepRender(self: Controller): ()
	if self.destroyed then
		return
	end
	EnforceHiddenRig(self)

	local character = self.character
	local humanoid = if character then character:FindFirstChildOfClass("Humanoid") else nil
	local alive = humanoid ~= nil and humanoid.Health > 0 and humanoid:GetState() ~= Enum.HumanoidStateType.Dead
	local suppressed = self.isSuppressed()
		or localPlayer:GetAttribute("OpeningActive") == true
		or localPlayer:GetAttribute("CutsceneActive") == true
	local firstPerson = IsFirstPersonActive()

	if firstPerson and alive and not suppressed then
		local leftTarget = if self.isLeftArmHidden and self.isLeftArmHidden() then 1 else 0
		if self.warriorVisualFolder and self.warriorVisualFolder.Parent then
			-- Warrior fallback avatar: welded MeshParts follow bones natively with ZERO lag
			ApplyArmTransparency(self.warriorRightArmParts, nil, 0)
			ApplyArmTransparency(self.warriorLeftArmParts, nil, leftTarget)
		else
			-- Compliant player avatar: show native Roblox arms directly with ZERO lag
			ApplyArmTransparency(self.rightArmParts, self.rightArmDecals, 0)
			ApplyArmTransparency(self.leftArmParts, self.leftArmDecals, leftTarget)
		end
	end

	local hideCursor = firstPerson and not UIManager.IsMouseUnlocked() and not GuiService.MenuIsOpen
	self.ui:SetFirstPersonCursorHidden(hideCursor)

	local showCenterDot = firstPerson
		and alive
		and not suppressed
		and self.isGuiVisible()
		and not self.ui.reticleActive
		and not UIManager.IsMouseUnlocked()
		and not GuiService.MenuIsOpen
	self.ui:SetCenterDotVisible(showCenterDot)
end

function FirstPersonController.new(options: Options): Controller
	local self = setmetatable({
		ui = options.ui,
		isSuppressed = options.isSuppressed,
		isGuiVisible = options.isGuiVisible,
		isLeftArmHidden = options.isLeftArmHidden,
		scope = Lifecycle.new(),
		charScope = Lifecycle.new(),
		character = nil :: Model?,
		leftArmParts = {} :: { BasePart },
		leftArmDecals = {} :: { Decal },
		rightArmParts = {} :: { BasePart },
		rightArmDecals = {} :: { Decal },
		warriorLeftArmParts = {} :: { BasePart },
		warriorRightArmParts = {} :: { BasePart },
		warriorVisualFolder = nil :: Folder?,
		hiddenRig = nil :: HiddenRigCache?,
		leftAltHeld = false,
		rightAltHeld = false,
		destroyed = false,
	}, FirstPersonController)

	BindCharacter(self, localPlayer.Character)
	self.scope:Connect(localPlayer.CharacterAdded:Connect(function(character: Model): ()
		BindCharacter(self, character)
	end))
	self.scope:Connect(localPlayer.CharacterRemoving:Connect(function(): ()
		BindCharacter(self, nil)
	end))

	self.scope:Connect(UserInputService.InputBegan:Connect(function(input: InputObject, _processed: boolean): ()
		if input.KeyCode == Enum.KeyCode.LeftAlt then
			self.leftAltHeld = true
			SyncAltUnlock(self)
		elseif input.KeyCode == Enum.KeyCode.RightAlt then
			self.rightAltHeld = true
			SyncAltUnlock(self)
		end
	end))
	self.scope:Connect(UserInputService.InputEnded:Connect(function(input: InputObject): ()
		if input.KeyCode == Enum.KeyCode.LeftAlt then
			self.leftAltHeld = false
			SyncAltUnlock(self)
		elseif input.KeyCode == Enum.KeyCode.RightAlt then
			self.rightAltHeld = false
			SyncAltUnlock(self)
		end
	end))
	self.scope:Connect(UserInputService.WindowFocusReleased:Connect(function(): ()
		ClearAltUnlock(self)
	end))
	self.scope:Connect(UserInputService:GetPropertyChangedSignal("PreferredInput"):Connect(function(): ()
		if not IsKeyboardAndMousePreferred() then
			ClearAltUnlock(self)
		end
	end))

	RunService:BindToRenderStep(RenderStepKey, Enum.RenderPriority.Camera.Value + 5, function(): ()
		debug.profilebegin("FP.Camera")
		StepRender(self)
		debug.profileend()
	end)

	return self
end

function FirstPersonController.Destroy(self: Controller): ()
	if self.destroyed then
		return
	end
	self.destroyed = true
	pcall(function(): ()
		RunService:UnbindFromRenderStep(RenderStepKey)
	end)
	ClearAltUnlock(self)
	self.ui:SetFirstPersonCursorHidden(false)
	self.ui:SetCenterDotVisible(false)
	self.charScope:Destroy()
	self.scope:Destroy()
	RestoreHiddenRig(self)
	table.clear(self.leftArmParts)
	table.clear(self.leftArmDecals)
	table.clear(self.rightArmParts)
	table.clear(self.rightArmDecals)
	table.clear(self.warriorLeftArmParts)
	table.clear(self.warriorRightArmParts)
	self.warriorVisualFolder = nil
	self.character = nil
end

return FirstPersonController
