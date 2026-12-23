-- 超出视觉上限的 3D 数量牌视图：统一在本地 PlayerGui 维护存放池、落料区、自动出料垫及玩家/打手搬运工具的溢出计数标牌
--!strict
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local Shared = ReplicatedStorage.Scripts.Shared
local Config = require(Shared.GameConfig)
local Types = require(Shared.GameTypes)

local CountPulseSeconds = 0.23
local CountPulseScale = 0.15
local AgentScanInterval = 0.2

local DEFAULT_COLOR = Color3.fromRGB(255, 248, 224)
local FULL_COLOR = Color3.fromRGB(255, 214, 77)

local POOL_OFFSET = Vector3.new(0, 6.2, 0)
local CHUTE_OFFSET = Vector3.new(0, 6.5, 0)
local AUTO_OUTPUT_OFFSET = Vector3.new(0, 3.2, 0)
local PLAYER_RIG_OFFSET = Vector3.new(0, 5.2, 0)
local PLAYER_ROOT_OFFSET = Vector3.new(0, 5.5, 0)
local BRUTE_RIG_OFFSET = Vector3.new(0, 5.2, 0)
local BRUTE_ROOT_OFFSET = Vector3.new(0, 5.8, 0)

export type Anchors = {
	pool: BasePart?,
	chute: BasePart?,
	autoOutput: BasePart?,
}

type CounterEntry = {
	gui: BillboardGui,
	label: TextLabel,
	scale: UIScale,
	count: number,
	capacity: number?,
	visibleLimit: number,
	adornee: BasePart?,
	offset: Vector3,
	pulseStarted: number?,
	isCarry: boolean,
}

local View = {}
View.__index = View

export type View = typeof(setmetatable({} :: {
	playerGui: PlayerGui,
	template: BillboardGui,
	defaultColor: Color3,
	fullColor: Color3,
	anchors: Anchors,
	stationEntries: { [string]: CounterEntry },
	playerEntries: { [number]: CounterEntry },
	bruteEntries: { [string]: CounterEntry },
	cachedAgentsFolder: Instance?,
	lastAgentScanAt: number,
}, View))

local function ReadColorAttr(inst: Instance, attrName: string, fallback: Color3): Color3
	local value = inst:GetAttribute(attrName)
	return if typeof(value) == "Color3" then value else fallback
end

local function CreateEntry(self: View, name: string, adornee: BasePart?, offset: Vector3, visibleLimit: number, isCarry: boolean): CounterEntry
	local gui = self.template:Clone()
	gui.Name = name
	gui.Enabled = false
	if adornee then
		gui.Adornee = adornee
	end
	gui.StudsOffsetWorldSpace = offset
	gui.Parent = self.playerGui
	local frame = gui:FindFirstChild("CountFrame") :: Frame
	local label = frame:FindFirstChild("CountText") :: TextLabel
	local scale = frame:FindFirstChildOfClass("UIScale") :: UIScale
	label.TextColor3 = self.defaultColor
	return {
		gui = gui,
		label = label,
		scale = scale,
		count = 0,
		capacity = nil,
		visibleLimit = visibleLimit,
		adornee = adornee,
		offset = offset,
		pulseStarted = nil,
		isCarry = isCarry,
	}
end

local function DestroyEntry(entry: CounterEntry): ()
	entry.gui:Destroy()
end

local function UpdateEntryValue(self: View, entry: CounterEntry, count: number, capacity: number?, now: number, animate: boolean): ()
	local previousCount = entry.count
	local changed = count ~= previousCount or capacity ~= entry.capacity
	entry.count = count
	entry.capacity = capacity
	if not changed then
		return
	end
	if entry.isCarry then
		local maxCap = capacity or count
		entry.label.Text = string.format("%d/%d", count, maxCap)
		entry.label.TextColor3 = if maxCap > 0 and count >= maxCap then self.fullColor else self.defaultColor
	else
		entry.label.Text = string.format("×%d", count)
		entry.label.TextColor3 = self.defaultColor
	end
	if animate and count > previousCount and count > entry.visibleLimit then
		entry.pulseStarted = now
	elseif count <= entry.visibleLimit then
		entry.pulseStarted = nil
		entry.scale.Scale = 1
	end
end

local function ApplyEntryVisibilityAndPulse(entry: CounterEntry, now: number, suppressed: boolean): ()
	local validAdornee = entry.adornee ~= nil and entry.adornee.Parent ~= nil
	local shouldShow = not suppressed and validAdornee and entry.count > entry.visibleLimit
	if entry.gui.Enabled ~= shouldShow then
		entry.gui.Enabled = shouldShow
	end
	if shouldShow then
		if entry.adornee and entry.gui.Adornee ~= entry.adornee then
			entry.gui.Adornee = entry.adornee
		end
		if entry.gui.StudsOffsetWorldSpace ~= entry.offset then
			entry.gui.StudsOffsetWorldSpace = entry.offset
		end
	end
	local started = entry.pulseStarted
	if started then
		local progress = math.clamp((now - started) / CountPulseSeconds, 0, 1)
		if progress >= 1 then
			entry.scale.Scale = 1
			entry.pulseStarted = nil
		else
			entry.scale.Scale = 1 + math.sin(progress * math.pi) * CountPulseScale
		end
	elseif entry.scale.Scale ~= 1 then
		entry.scale.Scale = 1
	end
end

local function FindAgentsFolder(self: View): Instance?
	local cached = self.cachedAgentsFolder
	if cached and cached.Parent ~= nil then
		return cached
	end
	local found = workspace:FindFirstChild("AutomationAgents", true)
	self.cachedAgentsFolder = found
	return found
end

local function ResolvePlayerAdornee(targetPlayer: Player): (BasePart?, Vector3)
	local character = targetPlayer.Character
	if not character then
		return nil, PLAYER_ROOT_OFFSET
	end
	local rig = character:FindFirstChild("CarryBackRig")
	if rig and rig:IsA("Model") and rig.PrimaryPart then
		return rig.PrimaryPart, PLAYER_RIG_OFFSET
	end
	local root = character:FindFirstChild("HumanoidRootPart")
	if root and root:IsA("BasePart") then
		return root, PLAYER_ROOT_OFFSET
	end
	return nil, PLAYER_ROOT_OFFSET
end

local function ReadNonNegativeIntAttr(inst: Instance, attrName: string): number?
	local raw = inst:GetAttribute(attrName)
	if typeof(raw) == "number" and raw >= 0 then
		return math.floor(raw)
	end
	return nil
end

local function SyncPlayers(self: View, now: number, suppressed: boolean): ()
	local seen: { [number]: boolean } = {}
	local carryLimit = Config.Player.Interaction.CarryVisibleLimit
	for _, targetPlayer in Players:GetPlayers() do
		local userId = targetPlayer.UserId
		seen[userId] = true
		local count = ReadNonNegativeIntAttr(targetPlayer, "CarryBodyCount") or 0
		local capacity = ReadNonNegativeIntAttr(targetPlayer, "CarryCapacity")
		local adornee, offset = ResolvePlayerAdornee(targetPlayer)
		local entry = self.playerEntries[userId]
		if not entry then
			entry = CreateEntry(self, "OverflowCount_Player_" .. tostring(userId), adornee, offset, carryLimit, true)
			self.playerEntries[userId] = entry
		else
			entry.adornee = adornee
			entry.offset = offset
			entry.visibleLimit = carryLimit
		end
		UpdateEntryValue(self, entry, count, capacity, now, true)
		ApplyEntryVisibilityAndPulse(entry, now, suppressed or targetPlayer == Players.LocalPlayer)
	end
	for userId, entry in self.playerEntries do
		if not seen[userId] then
			DestroyEntry(entry)
			self.playerEntries[userId] = nil
		end
	end
end

local function SyncBrutes(self: View, now: number, suppressed: boolean): ()
	local carryLimit = Config.Player.Interaction.CarryVisibleLimit
	local shouldScan = now - self.lastAgentScanAt >= AgentScanInterval
	if shouldScan then
		self.lastAgentScanAt = now
		local folder = FindAgentsFolder(self)
		local bruteModels: { [string]: Model } = {}
		local bruteRigs: { [string]: Model } = {}
		if folder then
			for _, child in folder:GetChildren() do
				if child:IsA("Model") then
					local carryId = child:GetAttribute("BruteCarryId")
					if child:GetAttribute("AgentRole") == "Brute" then
						local key = if typeof(carryId) == "string" and carryId ~= "" then carryId else child.Name
						bruteModels[key] = child
						local backRig = child:FindFirstChild("CarryBackRig")
						if backRig and backRig:IsA("Model") and backRig.PrimaryPart then
							bruteRigs[key] = backRig
						end
					elseif child:GetAttribute("CarryMode") == "Trail" and typeof(carryId) == "string" and carryId ~= "" then
						bruteRigs[carryId] = child
					end
				end
			end
		end

		local seen: { [string]: boolean } = {}
		for key, model in bruteModels do
			seen[key] = true
			local rig = bruteRigs[key]
			local count = ReadNonNegativeIntAttr(model, "CarryBodyCount") or 0
			local capacity = ReadNonNegativeIntAttr(model, "CarryCapacity")
			local adornee: BasePart? = nil
			local offset = BRUTE_ROOT_OFFSET
			if rig and rig.PrimaryPart then
				adornee = rig.PrimaryPart
				offset = BRUTE_RIG_OFFSET
			elseif model.PrimaryPart then
				adornee = model.PrimaryPart
				offset = BRUTE_ROOT_OFFSET
			end
			local entry = self.bruteEntries[key]
			if not entry then
				entry = CreateEntry(self, "OverflowCount_Brute_" .. key, adornee, offset, carryLimit, true)
				self.bruteEntries[key] = entry
			else
				entry.adornee = adornee
				entry.offset = offset
				entry.visibleLimit = carryLimit
			end
			UpdateEntryValue(self, entry, count, capacity, now, true)
		end

		for key, entry in self.bruteEntries do
			if not seen[key] then
				DestroyEntry(entry)
				self.bruteEntries[key] = nil
			end
		end
	end

	for _, entry in self.bruteEntries do
		ApplyEntryVisibilityAndPulse(entry, now, suppressed)
	end
end

function View.new(playerGui: PlayerGui, anchors: Anchors): View
	local template = ReplicatedStorage.UI:WaitForChild("OverflowCountGui") :: BillboardGui
	local defaultColor = ReadColorAttr(template, "DefaultColor", DEFAULT_COLOR)
	local fullColor = ReadColorAttr(template, "FullColor", FULL_COLOR)
	local self = setmetatable({
		playerGui = playerGui,
		template = template,
		defaultColor = defaultColor,
		fullColor = fullColor,
		anchors = anchors,
		stationEntries = {},
		playerEntries = {},
		bruteEntries = {},
		cachedAgentsFolder = nil,
		lastAgentScanAt = 0,
	}, View)
	self.stationEntries.Pool = CreateEntry(self, "OverflowCount_Pool", anchors.pool, POOL_OFFSET, Config.Processing.Storage.PoolVisibleLimit, false)
	self.stationEntries.Chute = CreateEntry(self, "OverflowCount_Chute", anchors.chute, CHUTE_OFFSET, Config.Processing.Storage.ChuteVisibleLimit, false)
	self.stationEntries.AutoOutput = CreateEntry(self, "OverflowCount_AutoOutput", anchors.autoOutput, AUTO_OUTPUT_OFFSET, Config.Automation.Line.QueueVisibleLimit, false)
	return self
end

function View.ApplySnapshot(self: View, snapshot: Types.Snapshot?, now: number): ()
	local poolCount = if snapshot then snapshot.pool else 0
	local chuteCount = if snapshot then (snapshot.chuteQueue or 0) else 0
	local autoOutputCount = if snapshot then (snapshot.autoPaintedQueue or 0) else 0
	local animate = snapshot ~= nil
	UpdateEntryValue(self, self.stationEntries.Pool, poolCount, nil, now, animate)
	UpdateEntryValue(self, self.stationEntries.Chute, chuteCount, nil, now, animate)
	UpdateEntryValue(self, self.stationEntries.AutoOutput, autoOutputCount, nil, now, animate)
end

function View.Step(self: View, now: number, suppressed: boolean): ()
	for _, entry in self.stationEntries do
		ApplyEntryVisibilityAndPulse(entry, now, suppressed)
	end
	SyncPlayers(self, now, suppressed)
	SyncBrutes(self, now, suppressed)
end

function View.Destroy(self: View): ()
	for _, entry in self.stationEntries do
		DestroyEntry(entry)
	end
	for _, entry in self.playerEntries do
		DestroyEntry(entry)
	end
	for _, entry in self.bruteEntries do
		DestroyEntry(entry)
	end
	table.clear(self.stationEntries)
	table.clear(self.playerEntries)
	table.clear(self.bruteEntries)
	self.cachedAgentsFolder = nil
end

return View
