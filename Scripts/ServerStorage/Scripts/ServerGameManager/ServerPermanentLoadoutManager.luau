-- 永久道具穿戴外观控制器：跨场景装配角色 3D 挂件、显隐开关响应与夜视护目镜昼夜姿态切换
--!strict
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local Shared = ReplicatedStorage.Scripts.Shared
local Config = require(Shared.GameConfig)
local Lifecycle = require(Shared.LifecycleTool)
local Info = require(script.Parent.Parent.ServerGameInfo)
local ServerMsg = require(script.Parent.Parent.ServerMsg)

local Manager = {}
Manager.__index = Manager

local FOLDER_NAME = "PermanentCosmetics"

export type Manager = typeof(setmetatable({} :: {
	scope: Lifecycle.Lifecycle?,
	playerScopes: { [Player]: Lifecycle.Lifecycle },
	isNight: boolean,
}, Manager))

local function GetPreviewTemplate(modelName: string): Model?
	local models = ReplicatedStorage:FindFirstChild("Models")
	local previews = if models then models:FindFirstChild("Previews") else nil
	local node = if previews then previews:FindFirstChild(modelName) else nil
	return if node and node:IsA("Model") and node.PrimaryPart then node else nil
end

local function IsNightPhase(rawPhase: unknown): boolean
	return rawPhase == "Night" or rawPhase == "DawnBlocked"
end

local function ShouldShowItemCosmetic(perm: Config.PermanentSaveData?, itemCfg: Config.PermanentItemConfig): boolean
	if not perm then
		return false
	end
	if not table.find(perm.ownedItemIds, itemCfg.id) and not table.find(perm.giftedItemIds, itemCfg.id) then
		return false
	end
	local toggleKey = itemCfg.toggleSettingKey
	if not toggleKey then
		return true
	end
	local loadout = (perm.loadoutSettings :: unknown) :: { [string]: unknown }
	return loadout[toggleKey] ~= false
end

local function PrepareCosmeticPart(part: BasePart): ()
	part.Anchored = false
	part.CanCollide = false
	part.CanTouch = false
	part.CanQuery = false
	part.Massless = true
	part.CastShadow = false
end

local function AttachCosmeticModel(folder: Folder, character: Model, modelName: string, isNight: boolean): ()
	local template = GetPreviewTemplate(modelName)
	if not template then
		return
	end
	local bodyPartName = template:GetAttribute("MountBodyPart")
	if type(bodyPartName) ~= "string" or bodyPartName == "" then
		return
	end
	local bodyPart = character:FindFirstChild(bodyPartName)
	if not bodyPart or not bodyPart:IsA("BasePart") then
		return
	end
	local dayOffset = template:GetAttribute("DayMountOffset")
	local nightOffset = template:GetAttribute("NightMountOffset")
	local offset = if isNight and typeof(nightOffset) == "CFrame"
		then nightOffset
		elseif typeof(dayOffset) == "CFrame" then dayOffset
		else CFrame.identity

	local clone = template:Clone()
	local primary = clone.PrimaryPart :: BasePart
	clone.Name = modelName
	clone.Archivable = false
	for _, desc in clone:GetDescendants() do
		if desc:IsA("BasePart") then
			PrepareCosmeticPart(desc)
		end
	end
	clone:PivotTo(bodyPart.CFrame * offset)

	local weld = Instance.new("WeldConstraint")
	weld.Name = "CosmeticMountWeld"
	weld.Part0 = bodyPart
	weld.Part1 = primary
	weld.Parent = primary

	clone.Parent = folder
end

local function UpdateTurboBootFlames(character: Model): ()
	local cosmetics = character:FindFirstChild(FOLDER_NAME)
	if not cosmetics then
		return
	end
	local sprinting = character:GetAttribute("PersonalSprinting") == true
	for _, bootName in { "Permanent_TurboBootL", "Permanent_TurboBootR" } do
		local boot = cosmetics:FindFirstChild(bootName)
		if boot then
			local emitter = boot:FindFirstChild("TurboFlameEmitter", true)
			if emitter and emitter:IsA("ParticleEmitter") then
				emitter.Enabled = sprinting
			end
		end
	end
end

function Manager.RefreshCharacter(self: Manager, player: Player): ()
	local character = player.Character
	local info = Info.GetPlayerInfo(player)
	if not character or not character.Parent or not info then
		return
	end
	local existing = character:FindFirstChild(FOLDER_NAME)
	if existing then
		existing:Destroy()
	end
	local folder = Instance.new("Folder")
	folder.Name = FOLDER_NAME
	folder.Archivable = false
	folder.Parent = character

	local perm = info.permanentData
	for _, itemId in Config.PermanentItemOrder do
		local cfg = Config.PermanentItems[itemId]
		if cfg and ShouldShowItemCosmetic(perm, cfg) then
			for _, modelName in cfg.cosmeticModels do
				AttachCosmeticModel(folder, character, modelName, self.isNight)
			end
		end
	end
	UpdateTurboBootFlames(character)
end

function Manager.UpdateGogglesPose(self: Manager, isNight: boolean): ()
	self.isNight = isNight
	for player in self.playerScopes do
		if player.Parent and player.Character then
			local cosmetics = player.Character:FindFirstChild(FOLDER_NAME)
			local goggles = if cosmetics then cosmetics:FindFirstChild("Permanent_NightGoggles") else nil
			if goggles and goggles:IsA("Model") and goggles.PrimaryPart then
				local head = player.Character:FindFirstChild("Head")
				local template = GetPreviewTemplate("Permanent_NightGoggles")
				if head and head:IsA("BasePart") and template then
					local dayOffset = template:GetAttribute("DayMountOffset")
					local nightOffset = template:GetAttribute("NightMountOffset")
					local offset = if isNight and typeof(nightOffset) == "CFrame"
						then nightOffset
						elseif typeof(dayOffset) == "CFrame" then dayOffset
						else CFrame.identity
					local oldWeld = goggles.PrimaryPart:FindFirstChild("CosmeticMountWeld")
					if oldWeld then
						oldWeld:Destroy()
					end
					goggles:PivotTo(head.CFrame * offset)
					local weld = Instance.new("WeldConstraint")
					weld.Name = "CosmeticMountWeld"
					weld.Part0 = head
					weld.Part1 = goggles.PrimaryPart
					weld.Parent = goggles.PrimaryPart
				end
			end
		end
	end
end

local function BindCharacter(self: Manager, player: Player, character: Model, pScope: Lifecycle.Lifecycle): ()
	task.defer(function(): ()
		if pScope.alive and player.Character == character then
			self:RefreshCharacter(player)
		end
	end)
	pScope:Connect(character:GetAttributeChangedSignal("PersonalSprinting"):Connect(function(): ()
		UpdateTurboBootFlames(character)
	end))
end

function Manager.AddPlayer(self: Manager, player: Player): ()
	if self.playerScopes[player] then
		self.playerScopes[player]:Destroy()
	end
	local pScope = Lifecycle.new()
	self.playerScopes[player] = pScope
	pScope:Connect(player.CharacterAdded:Connect(function(character: Model): ()
		BindCharacter(self, player, character, pScope)
	end))
	if player.Character then
		BindCharacter(self, player, player.Character, pScope)
	end
end

function Manager.RemovePlayer(self: Manager, player: Player): ()
	local pScope = self.playerScopes[player]
	if pScope then
		pScope:Destroy()
		self.playerScopes[player] = nil
	end
end

function Manager.new(): Manager
	return setmetatable({
		scope = nil,
		playerScopes = {},
		isNight = IsNightPhase(workspace:GetAttribute("HorrorPhase")),
	}, Manager)
end

function Manager.Init(self: Manager): ()
	if self.scope then
		return
	end
	local scope = Lifecycle.new()
	self.scope = scope
	self.isNight = IsNightPhase(workspace:GetAttribute("HorrorPhase"))
	scope:Connect(ServerMsg.ConnectPlayerPermanentDataChanged(function(player: Player): ()
		self:RefreshCharacter(player)
	end))
	scope:Connect(workspace:GetAttributeChangedSignal("HorrorPhase"):Connect(function(): ()
		local nextNight = IsNightPhase(workspace:GetAttribute("HorrorPhase"))
		if nextNight ~= self.isNight then
			self:UpdateGogglesPose(nextNight)
		end
	end))
end

function Manager.Destroy(self: Manager): ()
	for _, pScope in self.playerScopes do
		pScope:Destroy()
	end
	table.clear(self.playerScopes)
	if self.scope then
		self.scope:Destroy()
		self.scope = nil
	end
end

export type ServerPermanentLoadoutManager = Manager
return Manager