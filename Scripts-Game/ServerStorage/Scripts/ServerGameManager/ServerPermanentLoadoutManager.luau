-- 永久道具穿戴外观控制器：跨场景装配角色 3D 挂件（含骨骼比例自适应）、显隐开关响应与夜视护目镜昼夜平滑切换
--!strict
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local TweenService = game:GetService("TweenService")
local Shared = ReplicatedStorage.Scripts.Shared
local Config = require(Shared.GameConfig)
local Lifecycle = require(Shared.LifecycleTool)
local Info = require(script.Parent.Parent.ServerGameInfo)
local ServerMsg = require(script.Parent.Parent.ServerMsg)

local Manager = {}
Manager.__index = Manager

local FOLDER_NAME = "PermanentCosmetics"
local MOUNT_WELD_NAME = "CosmeticMountWeld"
local GOGGLE_TWEEN_SECONDS = 0.35
local MIN_ADAPTIVE_SCALE = 0.72
local MAX_ADAPTIVE_SCALE = 1.35

-- 标准 R15 角色基准部件尺寸，用于按玩家实际 Avatar 体型等比缩放挂件与偏移
local DEFAULT_REF_BODY_SIZES: { [string]: Vector3 } = {
	LowerTorso = Vector3.new(1.774, 0.670, 1.100),
	UpperTorso = Vector3.new(1.951, 2.017, 1.139),
	Head = Vector3.new(1.271, 1.275, 1.272),
	LeftFoot = Vector3.new(1.000, 0.450, 1.050),
	RightFoot = Vector3.new(1.000, 0.450, 1.050),
}

export type Manager = typeof(setmetatable({} :: {
	scope: Lifecycle.Lifecycle?,
	playerScopes: { [Player]: Lifecycle.Lifecycle },
	goggleTweens: { [Player]: Tween },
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

local function ResolveBodyScaleMetrics(template: Model, bodyPart: BasePart, bodyPartName: string): (number, Vector3)
	local attrRef = template:GetAttribute("RefBodyPartSize")
	local refSize: Vector3? = if typeof(attrRef) == "Vector3" and attrRef.X > 0.01 and attrRef.Y > 0.01 and attrRef.Z > 0.01
		then attrRef
		else DEFAULT_REF_BODY_SIZES[bodyPartName]
	if not refSize then
		return 1, Vector3.one
	end
	local rx = math.clamp(bodyPart.Size.X / math.max(refSize.X, 0.05), MIN_ADAPTIVE_SCALE, MAX_ADAPTIVE_SCALE)
	local ry = math.clamp(bodyPart.Size.Y / math.max(refSize.Y, 0.05), MIN_ADAPTIVE_SCALE, MAX_ADAPTIVE_SCALE)
	local rz = math.clamp(bodyPart.Size.Z / math.max(refSize.Z, 0.05), MIN_ADAPTIVE_SCALE, MAX_ADAPTIVE_SCALE)
	local modelScale: number
	if bodyPartName == "LowerTorso" or bodyPartName == "UpperTorso" or bodyPartName == "LeftFoot" or bodyPartName == "RightFoot" then
		modelScale = math.clamp((rx + rz) * 0.5, MIN_ADAPTIVE_SCALE, MAX_ADAPTIVE_SCALE)
	else
		modelScale = math.clamp((rx + ry + rz) / 3, MIN_ADAPTIVE_SCALE, MAX_ADAPTIVE_SCALE)
	end
	return modelScale, Vector3.new(rx, ry, rz)
end

local function ResolveRawMountOffset(template: Model, isNight: boolean): CFrame
	local dayOffset = template:GetAttribute("DayMountOffset")
	local nightOffset = template:GetAttribute("NightMountOffset")
	if isNight and typeof(nightOffset) == "CFrame" then
		return nightOffset
	end
	if typeof(dayOffset) == "CFrame" then
		return dayOffset
	end
	return CFrame.identity
end

local function ScaleMountOffset(rawOffset: CFrame, axisScale: Vector3): CFrame
	local scaledPos = Vector3.new(
		rawOffset.Position.X * axisScale.X,
		rawOffset.Position.Y * axisScale.Y,
		rawOffset.Position.Z * axisScale.Z
	)
	return CFrame.new(scaledPos) * rawOffset.Rotation
end

local function EnsureInternalWelds(clone: Model, primary: BasePart): ()
	local adjacency: { [BasePart]: { BasePart } } = {}
	for _, desc in clone:GetDescendants() do
		if desc:IsA("WeldConstraint") or desc:IsA("Weld") then
			local p0 = desc.Part0
			local p1 = desc.Part1
			if p0 and p1 and p0:IsDescendantOf(clone) and p1:IsDescendantOf(clone) then
				if not adjacency[p0] then
					adjacency[p0] = {}
				end
				if not adjacency[p1] then
					adjacency[p1] = {}
				end
				table.insert(adjacency[p0], p1)
				table.insert(adjacency[p1], p0)
			end
		end
	end

	local connected: { [BasePart]: boolean } = { [primary] = true }
	local queue: { BasePart } = { primary }
	local head = 1
	while head <= #queue do
		local cur = queue[head]
		head += 1
		local neighbors = adjacency[cur]
		if neighbors then
			for _, nextPart in neighbors do
				if not connected[nextPart] then
					connected[nextPart] = true
					table.insert(queue, nextPart)
				end
			end
		end
	end

	for _, desc in clone:GetDescendants() do
		if desc:IsA("BasePart") and not connected[desc] then
			local autoWeld = Instance.new("WeldConstraint")
			autoWeld.Name = "AutoPartWeld"
			autoWeld.Part0 = primary
			autoWeld.Part1 = desc
			autoWeld.Parent = primary
			connected[desc] = true
		end
	end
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

	local modelScale, axisScale = ResolveBodyScaleMetrics(template, bodyPart, bodyPartName)
	local scaledOffset = ScaleMountOffset(ResolveRawMountOffset(template, isNight), axisScale)

	local clone = template:Clone()
	local primary = clone.PrimaryPart :: BasePart
	clone.Name = modelName
	clone.Archivable = false
	if math.abs(modelScale - 1) > 1e-3 then
		clone:ScaleTo(clone:GetScale() * modelScale)
	end
	for _, desc in clone:GetDescendants() do
		if desc:IsA("BasePart") then
			PrepareCosmeticPart(desc)
		end
	end
	EnsureInternalWelds(clone, primary)
	clone:PivotTo(bodyPart.CFrame * scaledOffset)

	local weld = Instance.new("Motor6D")
	weld.Name = MOUNT_WELD_NAME
	weld.Part0 = bodyPart
	weld.Part1 = primary
	weld.C0 = scaledOffset
	weld.C1 = primary.CFrame:ToObjectSpace(clone:GetPivot())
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

local function CancelGoggleTween(self: Manager, player: Player): ()
	local activeTween = self.goggleTweens[player]
	if activeTween then
		self.goggleTweens[player] = nil
		activeTween:Cancel()
		activeTween:Destroy()
	end
end

function Manager.RefreshCharacter(self: Manager, player: Player): ()
	CancelGoggleTween(self, player)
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
				local mountWeld = goggles.PrimaryPart:FindFirstChild(MOUNT_WELD_NAME)
				if head and head:IsA("BasePart") and template and mountWeld and (mountWeld:IsA("Motor6D") or mountWeld:IsA("Weld")) then
					local _, axisScale = ResolveBodyScaleMetrics(template, head, "Head")
					local targetOffset = ScaleMountOffset(ResolveRawMountOffset(template, isNight), axisScale)
					CancelGoggleTween(self, player)
					local tween = TweenService:Create(
						mountWeld,
						TweenInfo.new(GOGGLE_TWEEN_SECONDS, Enum.EasingStyle.Quad, Enum.EasingDirection.Out),
						{ C0 = targetOffset }
					)
					self.goggleTweens[player] = tween
					tween.Completed:Connect(function(): ()
						if self.goggleTweens[player] == tween then
							self.goggleTweens[player] = nil
						end
						tween:Destroy()
					end)
					tween:Play()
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
	CancelGoggleTween(self, player)
	local pScope = Lifecycle.new()
	self.playerScopes[player] = pScope
	pScope:Connect(player.CharacterAdded:Connect(function(character: Model): ()
		BindCharacter(self, player, character, pScope)
	end))
	pScope:Connect(player.CharacterRemoving:Connect(function(): ()
		CancelGoggleTween(self, player)
	end))
	if player.Character then
		BindCharacter(self, player, player.Character, pScope)
	end
end

function Manager.RemovePlayer(self: Manager, player: Player): ()
	CancelGoggleTween(self, player)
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
		goggleTweens = {},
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
	for player in self.goggleTweens do
		CancelGoggleTween(self, player)
	end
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