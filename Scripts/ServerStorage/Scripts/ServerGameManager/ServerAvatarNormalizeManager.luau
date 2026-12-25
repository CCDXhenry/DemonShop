-- 角色合规检查与圣诞剑士替身，合规玩家保留原虚拟形象。
--!strict
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local Models = require(ReplicatedStorage.Scripts.Shared.ModelTemplates)
local Lifecycle = require(ReplicatedStorage.Scripts.Shared.LifecycleTool)

local Manager = {}
Manager.__index = Manager

local CHECKED_ATTR = "AvatarComplianceChecked"
local NORMALIZING_ATTR = "AvatarNormalizing"
local WARRIOR_APPLIED_ATTR = "ChristmasWarriorAvatarApplied"
local OPENING_ORIG_TRANSPARENCY_ATTR = "OpeningGuardOrigTransparency"
local AVATAR_BASE_HIDDEN_ATTR = "AvatarBaseHidden"
local VISUAL_FOLDER_NAME = "ChristmasWarriorAvatarVisual"
local FALLBACK_DELAY_SECONDS = 3.0
local HUMANOID_WAIT_SECONDS = 5

-- 合规体检阈值（任意一项超标即触发剑士制服替身）
local MIN_HIP_HEIGHT = 1.45
local MAX_HIP_HEIGHT = 2.65
local MIN_TORSO_HEIGHT = 1.15
local MIN_TORSO_WIDTH = 1.00
local MIN_HEAD_AXIS = 0.65
local MAX_HEAD_AXIS = 1.85
local MAX_PART_TRANSPARENCY = 0.80

local R15_BODY_PARTS = {
	"Head", "UpperTorso", "LowerTorso",
	"LeftUpperArm", "LeftLowerArm", "LeftHand",
	"RightUpperArm", "RightLowerArm", "RightHand",
	"LeftUpperLeg", "LeftLowerLeg", "LeftFoot",
	"RightUpperLeg", "RightLowerLeg", "RightFoot",
}

local CORE_VISIBILITY_PARTS = {
	"Head", "UpperTorso", "LowerTorso",
	"LeftUpperArm", "RightUpperArm",
	"LeftUpperLeg", "RightUpperLeg",
}

export type NormalizedCallback = (player: Player, character: Model) -> ()

export type Manager = typeof(setmetatable({} :: {
	scope: Lifecycle.Lifecycle?,
	playerScopes: { [Player]: Lifecycle.Lifecycle },
	inFlight: { [Model]: boolean },
	onNormalized: NormalizedCallback?,
}, Manager))

local function EvaluateAvatarCompliance(character: Model, humanoid: Humanoid): (boolean, string)
	if humanoid.RigType ~= Enum.HumanoidRigType.R15 then
		return false, "NonR15Rig"
	end
	if humanoid.HipHeight < MIN_HIP_HEIGHT or humanoid.HipHeight > MAX_HIP_HEIGHT then
		return false, string.format("HipHeightOutOfRange(%.2f)", humanoid.HipHeight)
	end
	local upperTorso = character:FindFirstChild("UpperTorso")
	if not upperTorso or not upperTorso:IsA("BasePart") then
		return false, "MissingUpperTorso"
	end
	if upperTorso.Size.Y < MIN_TORSO_HEIGHT or upperTorso.Size.X < MIN_TORSO_WIDTH then
		return false, string.format("TorsoTooSmall(%.2fx%.2f)", upperTorso.Size.X, upperTorso.Size.Y)
	end
	local head = character:FindFirstChild("Head")
	if not head or not head:IsA("BasePart") then
		return false, "MissingHead"
	end
	local headMin = math.min(head.Size.X, head.Size.Y, head.Size.Z)
	local headMax = math.max(head.Size.X, head.Size.Y, head.Size.Z)
	if headMin < MIN_HEAD_AXIS or headMax > MAX_HEAD_AXIS then
		return false, string.format("HeadOutOfRange(%.2f..%.2f)", headMin, headMax)
	end
	for _, partName in CORE_VISIBILITY_PARTS do
		local part = character:FindFirstChild(partName)
		if part and part:IsA("BasePart") then
			local origAlpha = part:GetAttribute(OPENING_ORIG_TRANSPARENCY_ATTR)
			local effectiveTransparency = if typeof(origAlpha) == "number" then origAlpha else part.Transparency
			if effectiveTransparency >= MAX_PART_TRANSPARENCY then
				return false, "InvisiblePart(" .. partName .. ")"
			end
		end
	end
	return true, "Compliant"
end

local function ResetToStandardBlockyR15(humanoid: Humanoid, userId: number): boolean
	local okDesc, descResult = pcall(function(): HumanoidDescription
		return humanoid:GetAppliedDescription()
	end)
	if not okDesc or typeof(descResult) ~= "Instance" or not descResult:IsA("HumanoidDescription") then
		warn(string.format("[ServerAvatarNormalizeManager] GetAppliedDescription failed userId=%d: %s", userId, tostring(descResult)))
		return false
	end
	local desc = descResult :: HumanoidDescription
	desc.Head = 0
	desc.Torso = 0
	desc.LeftArm = 0
	desc.RightArm = 0
	desc.LeftLeg = 0
	desc.RightLeg = 0
	desc.HeightScale = 1
	desc.WidthScale = 1
	desc.DepthScale = 1
	desc.HeadScale = 1
	desc.BodyTypeScale = 0
	desc.ProportionScale = 0
	-- Strip player accessories/layered clothing so nothing clips through the hat or scarf
	desc:SetAccessories({}, true)
	desc.Shirt = 0
	desc.Pants = 0
	desc.GraphicTShirt = 0
	local okApply, applyErr = pcall(function()
		humanoid:ApplyDescription(desc)
	end)
	desc:Destroy()
	if not okApply then
		warn(string.format("[ServerAvatarNormalizeManager] ApplyDescription failed userId=%d: %s", userId, tostring(applyErr)))
		return false
	end
	return true
end

local function HideBaseCharacterVisuals(character: Model): ()
	for _, partName in R15_BODY_PARTS do
		local part = character:FindFirstChild(partName)
		if part and part:IsA("BasePart") then
			part:SetAttribute(AVATAR_BASE_HIDDEN_ATTR, true)
			part.Transparency = 1
			for _, child in part:GetChildren() do
				if child:IsA("Decal") then
					child:SetAttribute(AVATAR_BASE_HIDDEN_ATTR, true)
					child.Transparency = 1
				end
			end
		end
	end
	for _, child in character:GetChildren() do
		if child:IsA("Accessory") then
			child:Destroy()
		end
	end
end

local function AttachChristmasWarriorAvatarVisuals(character: Model): boolean
	local template = Models.FindCharacter("ChristmasWarriorAvatar")
	if not template then
		warn("[ServerAvatarNormalizeManager] Missing ReplicatedStorage.Models.Characters.ChristmasWarriorAvatar template")
		return false
	end
	local existing = character:FindFirstChild(VISUAL_FOLDER_NAME)
	if existing then
		existing:Destroy()
	end
	local folder = Instance.new("Folder")
	folder.Name = VISUAL_FOLDER_NAME
	folder.Archivable = false

	local weldedCount = 0
	for _, srcPart in template:GetChildren() do
		if not srcPart:IsA("BasePart") then
			continue
		end
		local boneName = srcPart:GetAttribute("BoneName")
		local mountOffset = srcPart:GetAttribute("MountOffset")
		if typeof(boneName) ~= "string" or typeof(mountOffset) ~= "CFrame" then
			continue
		end
		local bone = character:FindFirstChild(boneName)
		if not bone or not bone:IsA("BasePart") then
			continue
		end
		local clone = srcPart:Clone()
		clone.Anchored = false
		clone.CanCollide = false
		clone.CanTouch = false
		clone.CanQuery = false
		clone.Massless = true
		clone:SetAttribute("BoneName", boneName)

		clone.CFrame = bone.CFrame * mountOffset
		local weld = Instance.new("WeldConstraint")
		weld.Name = "WarriorBoneWeld"
		weld.Part0 = bone
		weld.Part1 = clone
		weld.Parent = clone
		clone.Parent = folder
		weldedCount += 1
	end

	if weldedCount == 0 then
		folder:Destroy()
		return false
	end
	folder.Parent = character
	return true
end

local function EnforceCompliance(
	self: Manager,
	player: Player,
	character: Model,
	pScope: Lifecycle.Lifecycle,
	forceRecheck: boolean,
	isFallback: boolean
): ()
	if not pScope.alive or not player.Parent or player.Character ~= character then
		return
	end
	if self.inFlight[character] then
		return
	end
	if not forceRecheck and character:GetAttribute(CHECKED_ATTR) == true then
		return
	end
	-- Avoid re-checking a character we already converted into the warrior fallback
	if character:GetAttribute(WARRIOR_APPLIED_ATTR) == true then
		return
	end

	self.inFlight[character] = true
	local humanoid = character:FindFirstChildOfClass("Humanoid")
	if not humanoid then
		local waited = character:WaitForChild("Humanoid", HUMANOID_WAIT_SECONDS)
		if waited and waited:IsA("Humanoid") then
			humanoid = waited
		end
	end
	if not humanoid or not pScope.alive or not player.Parent or player.Character ~= character then
		self.inFlight[character] = nil
		return
	end

	if isFallback and not player:HasAppearanceLoaded() then
		local upperTorso = character:FindFirstChild("UpperTorso")
		local head = character:FindFirstChild("Head")
		if humanoid.HipHeight <= 0 or not upperTorso or not head then
			self.inFlight[character] = nil
			return
		end
	end

	local compliant, reason = EvaluateAvatarCompliance(character, humanoid)
	local changed = false
	if compliant then
		character:SetAttribute(WARRIOR_APPLIED_ATTR, false)
		player:SetAttribute(WARRIOR_APPLIED_ATTR, false)
	else
		local equippedTools: { Tool } = {}
		local recordedTools: { [Tool]: boolean } = {}
		local function RecordTool(tool: Tool): ()
			if not recordedTools[tool] then
				recordedTools[tool] = true
				table.insert(equippedTools, tool)
			end
		end
		local function StashCharacterTools(): ()
			humanoid:UnequipTools()
			local backpack = player:FindFirstChildOfClass("Backpack")
			for _, child in character:GetChildren() do
				if child:IsA("Tool") then
					RecordTool(child)
					if backpack then
						child.Parent = backpack
					end
				end
			end
		end
		for _, child in character:GetChildren() do
			if child:IsA("Tool") then
				RecordTool(child)
			end
		end
		character:SetAttribute(NORMALIZING_ATTR, true)
		StashCharacterTools()
		local guardConn: RBXScriptConnection? = character.ChildAdded:Connect(function(child: Instance): ()
			if child:IsA("Tool") then
				RecordTool(child)
				local backpack = player:FindFirstChildOfClass("Backpack")
				if backpack then
					child.Parent = backpack
				end
			end
		end)
		local function ClearGuard(): ()
			if guardConn then
				guardConn:Disconnect()
				guardConn = nil
			end
			if character.Parent ~= nil or character:GetAttribute(NORMALIZING_ATTR) ~= nil then
				character:SetAttribute(NORMALIZING_ATTR, nil)
			end
		end
		local resetOk = ResetToStandardBlockyR15(humanoid, player.UserId)
		if not pScope.alive or not player.Parent or player.Character ~= character then
			ClearGuard()
			self.inFlight[character] = nil
			return
		end
		if resetOk then
			if AttachChristmasWarriorAvatarVisuals(character) then
				HideBaseCharacterVisuals(character)
				character:SetAttribute(WARRIOR_APPLIED_ATTR, true)
				player:SetAttribute(WARRIOR_APPLIED_ATTR, true)
				changed = true
				print(string.format("[ServerAvatarNormalizeManager] Applied ChristmasWarriorAvatar to userId=%d reason=%s", player.UserId, reason))
			end
		end
		ClearGuard()
		if changed then
			local restoreTool = equippedTools[1]
			local backpack = player:FindFirstChildOfClass("Backpack")
			if restoreTool and backpack and restoreTool.Parent == backpack and humanoid.Health > 0 and character:FindFirstChild("RightHand") ~= nil then
				humanoid:EquipTool(restoreTool)
			end
		end
	end

	character:SetAttribute(CHECKED_ATTR, true)
	player:SetAttribute(CHECKED_ATTR, true)
	self.inFlight[character] = nil

	if changed and self.onNormalized then
		local callback = self.onNormalized
		task.defer(function(): ()
			if pScope.alive and player.Parent and player.Character == character then
				callback(player, character)
			end
		end)
	end
end

local function HandleCharacterAdded(self: Manager, player: Player, character: Model, pScope: Lifecycle.Lifecycle): ()
	if player:HasAppearanceLoaded() then
		task.spawn(EnforceCompliance, self, player, character, pScope, false, false)
	else
		task.delay(FALLBACK_DELAY_SECONDS, function(): ()
			if pScope.alive and player.Parent and player.Character == character and character:GetAttribute(CHECKED_ATTR) ~= true then
				EnforceCompliance(self, player, character, pScope, false, true)
			end
		end)
	end
end

local function BindPlayer(self: Manager, player: Player): ()
	local existing = self.playerScopes[player]
	if existing then
		existing:Destroy()
	end
	local pScope = Lifecycle.new()
	self.playerScopes[player] = pScope

	pScope:Connect(player.CharacterAppearanceLoaded:Connect(function(character: Model): ()
		task.spawn(EnforceCompliance, self, player, character, pScope, true, false)
	end))
	pScope:Connect(player.CharacterAdded:Connect(function(character: Model): ()
		HandleCharacterAdded(self, player, character, pScope)
	end))
	pScope:Connect(player.CharacterRemoving:Connect(function(character: Model): ()
		self.inFlight[character] = nil
	end))

	local currentCharacter = player.Character
	if currentCharacter then
		HandleCharacterAdded(self, player, currentCharacter, pScope)
	end
end

local function UnbindPlayer(self: Manager, player: Player): ()
	local pScope = self.playerScopes[player]
	if pScope then
		pScope:Destroy()
		self.playerScopes[player] = nil
	end
	if player.Character then
		self.inFlight[player.Character] = nil
	end
end

function Manager.new(onNormalized: NormalizedCallback?): Manager
	return setmetatable({
		scope = nil,
		playerScopes = {},
		inFlight = setmetatable({}, { __mode = "k" }) :: any,
		onNormalized = onNormalized,
	}, Manager)
end

function Manager.Init(self: Manager): ()
	if self.scope then
		return
	end
	local scope = Lifecycle.new()
	self.scope = scope
	scope:Connect(Players.PlayerAdded:Connect(function(player: Player): ()
		BindPlayer(self, player)
	end))
	scope:Connect(Players.PlayerRemoving:Connect(function(player: Player): ()
		UnbindPlayer(self, player)
	end))
	for _, player in Players:GetPlayers() do
		BindPlayer(self, player)
	end
end

function Manager.Destroy(self: Manager): ()
	for _, pScope in self.playerScopes do
		pScope:Destroy()
	end
	table.clear(self.playerScopes)
	table.clear(self.inFlight)
	if self.scope then
		self.scope:Destroy()
		self.scope = nil
	end
end

export type ServerAvatarNormalizeManager = Manager
return Manager
